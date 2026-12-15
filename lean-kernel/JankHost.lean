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
  if let some (shared, check) := splitShared source then
    match ← sharedEnvFor (importsKey imports) base shared with
    | .ok e =>
      env := e
      source := check
    | .error msg => return errorResponse msg
  let opts : Options := Elab.async.set {} false
  let (newEnv, messages) ← Lean.Elab.process source env opts (some "<jank-generated>")
  let diagnostics : Array JankDiagnostic ← messages.toArray.mapM fun m => do
    let d : JankDiagnostic := {
      severity := m.severity.toString,
      message := ← m.data.toString,
      line := m.pos.line,
      column := m.pos.column
    }
    return d
  let hasError := diagnostics.any fun d => d.severity == "error"
  -- Soundness audit: a check is `ok` only when the generated theorem exists,
  -- was not elaborated with kernel checking disabled, and depends on no axiom
  -- outside the standard three. `sorry` (sorryAx) and user `axiom`s fail here.
  let audit : Array JankDiagnostic × Array Name :=
    if hasError then (#[], #[]) else
    match checkTheoremName source with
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
