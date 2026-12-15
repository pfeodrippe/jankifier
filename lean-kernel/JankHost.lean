import Lean
import Std.Data.HashMap
import Std.Sync.Mutex
open Lean Elab Command

structure JankDiagnostic where
  severity : String
  message : String
  line : Nat := 0
  column : Nat := 0
deriving FromJson, ToJson

structure JankResponse where
  status : String
  diagnostics : Array JankDiagnostic := #[]
  axioms : Array String := #[]
deriving FromJson, ToJson

/-- Axioms a kernel-checked jank theorem may depend on. Anything else, in
particular `sorryAx`, user `axiom`s and `Lean.ofReduceBool` (from
`native_decide`/`bv_decide`), makes the check fail. -/
def allowedAxioms : List Name := [``propext, ``Classical.choice, ``Quot.sound]

instance : MonadEnv (StateM Environment) where
  getEnv := get
  modifyEnv f := modify f

/-- Axioms reachable from `n` in `env`. -/
def axiomsOf (env : Environment) (n : Name) : Array Name :=
  let r : CollectedAxioms := (collectAxiomsCore n : StateM Environment CollectedAxioms).run' env
  r.axioms

/-- The checked theorem of a generated source: `<namespace>.jank_proved`, where
the source starts with `namespace <name>`. -/
def checkTheoremName (source : String) : Option Name :=
  match source.splitOn "\n" with
  | first :: _ =>
    match first.splitOn " " with
    | ["namespace", ns] => some (ns ++ ".jank_proved").toName
    | _ => none
  | [] => none

/-- Raw Lean in proofs/contexts must not switch off kernel checking. -/
def usesKernelSkip (source : String) : Bool :=
  (source.splitOn "skipKernelTC").length > 1

initialize baseEnvCache : IO.Ref (Std.HashMap String Environment) ← IO.mkRef {}
/-- Environments with a shared prelude elaborated once, keyed by imports and
the prelude's hash. Checks elaborate on top of these and are never added
back, so every check sees the same environment, whatever ran before it. -/
initialize sharedEnvCache : IO.Ref (Std.HashMap String Environment) ← IO.mkRef {}
initialize initDone : IO.Ref Bool ← IO.mkRef false
initialize hostLock : Std.Mutex Unit ← Std.Mutex.new ()

def importsKey (imports : Array String) : String :=
  String.intercalate "," imports.toList

unsafe def baseEnvFor (imports : Array String) : IO Environment := do
  hostLock.atomically do
    let key := importsKey imports
    let cache ← baseEnvCache.get
    match cache.get? key with
    | some env => return env
    | none =>
      if !(← initDone.get) then
        Lean.enableInitializersExecution
        initDone.set true
      let mods := #[{ module := `Init }, { module := `Init, isMeta := true },
                     { module := `Init.Omega }]
        ++ imports.map (fun s => { module := s.toName })
      let opts : Options := Elab.async.set {} false
      let env ← Lean.importModules mods opts 0 #[] false true
      baseEnvCache.modify (·.insert key env)
      return env

/-- A request source may start with a shared block that is the same for every
check (the jank2lean prelude):

    -- jank-shared
    <shared declarations>
    -- jank-check
    <the check>

Returns the shared block and the check. -/
def splitShared (source : String) : Option (String × String) :=
  if source.startsWith "-- jank-shared\n" then
    match source.splitOn "\n-- jank-check\n" with
    | [shared, check] => some (shared, check)
    | _ => none
  else none

/-- The environment `base` plus the shared block, elaborated once per
(imports, block). -/
unsafe def sharedEnvFor (importsK : String) (base : Environment) (shared : String) :
    IO (Except String Environment) := do
  let key := importsK ++ "|" ++ toString (hash shared)
  match (← sharedEnvCache.get).get? key with
  | some env => return .ok env
  | none =>
    let opts : Options := Elab.async.set {} false
    let (env, messages) ← Lean.Elab.process shared base opts (some "<jank-prelude>")
    let errs ← messages.toArray.filterMapM fun m => do
      if m.severity == .error then return some (← m.data.toString) else return none
    if !errs.isEmpty then
      return .error ("jank prelude failed to elaborate: " ++ String.intercalate "; " errs.toList)
    hostLock.atomically (sharedEnvCache.modify (·.insert key env))
    return .ok env

/-! Blocks. A check may be a sequence of blocks, each started by a line
`-- jank-block`: the model, then each spec and lemma, then the check itself
(the last block). The environment after each block is kept, keyed by the
environment it was elaborated on and the block's exact text, so a block is
elaborated once and every later check that starts the same way reuses it:
editing a lemma re-elaborates that lemma and what follows it, nothing before.
Each chain starts from the shared prelude environment, so a check sees only
its own blocks, whatever ran before it. -/

/-- Chain roots: one id per (imports, shared prelude), compared by exact text. -/
initialize chainRoots : IO.Ref (Std.HashMap String Nat) ← IO.mkRef {}
/-- (environment id, block text) ↦ (id, environment after the block). -/
initialize blockCache : IO.Ref (Std.HashMap (Nat × String) (Nat × Environment)) ← IO.mkRef {}
initialize blockCounter : IO.Ref Nat ← IO.mkRef 0

/-- Kept environments share most of their data; past this many the cache
starts over (every block is then elaborated again once). -/
def blockCacheLimit : Nat := 4096

def nextBlockId : IO Nat := blockCounter.modifyGet fun n => (n + 1, n + 1)

def chainRootFor (key : String) : IO Nat := do
  match (← chainRoots.get).get? key with
  | some id => return id
  | none =>
    let id ← nextBlockId
    hostLock.atomically (chainRoots.modify (·.insert key id))
    return id

/-- The blocks of a check, as (line of its first line in the check, text).
A check without `-- jank-block` lines is one block. -/
def splitBlocks (source : String) : Array (Nat × String) := Id.run do
  let mut out : Array (Nat × String) := #[]
  let mut cur : Array String := #[]
  let mut start := 1
  let mut i := 1
  for l in source.splitOn "\n" do
    if l == "-- jank-block" then
      if !cur.isEmpty then out := out.push (start, "\n".intercalate cur.toList)
      cur := #[]
      start := i + 1
    else
      cur := cur.push l
    i := i + 1
  if !cur.isEmpty then out := out.push (start, "\n".intercalate cur.toList)
  return out

/-- Diagnostics of a block, with lines counted in the whole check. -/
def blockDiagnostics (messages : MessageLog) (start : Nat) : IO (Array JankDiagnostic) :=
  messages.toArray.mapM fun m => do
    let d : JankDiagnostic := {
      severity := m.severity.toString,
      message := ← m.data.toString,
      line := m.pos.line + start - 1,
      column := m.pos.column
    }
    return d

def escapeEdnString (s : String) : String :=
  s.toList.foldl (fun acc c =>
    acc ++ match c with
      | '"' => "\\\""
      | '\\' => "\\\\"
      | '\n' => "\\n"
      | '\r' => "\\r"
      | '\t' => "\\t"
      | _ => c.toString) ""

def diagnosticToEdn (d : JankDiagnostic) : String :=
  "{:severity \"" ++ d.severity ++ "\" :message \"" ++ escapeEdnString d.message
    ++ "\" :line " ++ toString d.line ++ " :column " ++ toString d.column ++ "}"

def responseToEdn (r : JankResponse) : String :=
  let ds := r.diagnostics.toList.map diagnosticToEdn
  let axs := r.axioms.toList.map fun a => "\"" ++ escapeEdnString a ++ "\""
  "{:status :" ++ r.status ++ " :diagnostics [" ++ String.intercalate ", " ds ++ "]"
    ++ " :axioms [" ++ String.intercalate " " axs ++ "]}"

def errorResponse (message : String) : String :=
  responseToEdn { status := "error",
                  diagnostics := #[{ severity := "error", message := message }] }

def parseRequest (input : String) : Option (Array String × String × String) :=
  match input.splitOn "\n" with
  | [] => none
  | importsLine :: workerLine :: rest =>
    let imports := if importsLine.isEmpty then #[] else importsLine.splitOn "," |>.toArray
    some (imports, if workerLine.isEmpty then "0" else workerLine,
          String.intercalate "\n" rest)
  | [importsLine] =>
    let imports := if importsLine.isEmpty then #[] else importsLine.splitOn "," |>.toArray
    some (imports, "0", "")

unsafe def jankElabHost (request : String) : IO String := do
  let some (imports, _worker, source) := parseRequest request
    | return errorResponse "invalid check request"
  let base ← baseEnvFor imports
  let mut env := base
  let mut source := source
  let mut rootKey := importsKey imports
  if let some (shared, check) := splitShared source then
    match ← sharedEnvFor (importsKey imports) base shared with
    | .ok e =>
      env := e
      source := check
      rootKey := rootKey ++ "\n" ++ shared
    | .error msg => return errorResponse msg
  let opts : Options := Elab.async.set {} false
  let blocks := splitBlocks source
  let some (checkStart, check) := blocks.back? | return errorResponse "empty check"
  -- Every block before the check: the kept environment, or elaborate it once.
  let mut chain ← chainRootFor rootKey
  let mut blockDiags : Array JankDiagnostic := #[]
  for (start, text) in blocks.pop do
    match (← blockCache.get).get? (chain, text) with
    | some (id, e) =>
      chain := id
      env := e
    | none =>
      let (e, messages) ← Lean.Elab.process text env opts (some "<jank-generated>")
      let ds ← blockDiagnostics messages start
      blockDiags := blockDiags ++ ds
      if ds.any (fun d => d.severity == "error") then
        return responseToEdn { status := "error", diagnostics := blockDiags }
      let id ← nextBlockId
      hostLock.atomically do
        if (← blockCache.get).size ≥ blockCacheLimit then blockCache.set {}
        blockCache.modify (·.insert (chain, text) (id, e))
      chain := id
      env := e
  let (newEnv, messages) ← Lean.Elab.process check env opts (some "<jank-generated>")
  let diagnostics := blockDiags ++ (← blockDiagnostics messages checkStart)
  let hasError := diagnostics.any fun d => d.severity == "error"
  -- Soundness audit: a check is `ok` only when the generated theorem exists,
  -- was not elaborated with kernel checking disabled, and depends on no axiom
  -- outside the standard three. `sorry` (sorryAx) and user `axiom`s fail here.
  let audit : Array JankDiagnostic × Array Name :=
    if hasError then (#[], #[]) else
    match checkTheoremName check with
    | none => (#[{ severity := "error",
                   message := "soundness audit: generated source has no check namespace" }], #[])
    | some thm =>
      if !(newEnv.contains thm) then
        (#[{ severity := "error",
             message := s!"soundness audit: {thm} was not added to the environment" }], #[])
      else
        let axioms := axiomsOf newEnv thm
        let bad := axioms.filter fun a => !allowedAxioms.contains a
        let skip := if usesKernelSkip source then
            #[{ severity := "error",
                message := "soundness audit: kernel type checking must not be disabled" }]
          else #[]
        let badDiag := if bad.isEmpty then #[] else
            #[{ severity := "error",
                message := s!"soundness audit: {thm} depends on disallowed axioms {bad.toList}" }]
        (skip ++ badDiag, axioms)
  let (auditDiags, axioms) := audit
  let diagnostics := diagnostics ++ auditDiags
  let failed := hasError || !auditDiags.isEmpty
  return responseToEdn { status := if failed then "error" else "ok",
                         diagnostics := diagnostics,
                         axioms := axioms.map toString }
