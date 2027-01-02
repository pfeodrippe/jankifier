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
def nativeTrustAxioms : List Name := [`Lean.ofReduceBool, `Lean.trustCompiler]

def isNativeDecideAxiom (env : Environment) (thm : Name) (a : Name) : Bool :=
  let s := toString a
  let parts := s.splitOn "._native.native_decide.ax_"
  if parts.length != 2 then false
  else
    let pfx := parts[0]!
    let suffix := parts[1]!
    let thmStr := toString thm
    if suffix.isEmpty || !(suffix.all Char.isDigit) then false
    else if pfx != thmStr && !(pfx.startsWith (thmStr ++ ".")) && !(pfx.startsWith "JankModel.") then false
    else
      match env.find? a with
      | some (.axiomInfo info) =>
        match info.type.getAppFnArgs with
        | (``Eq, #[ty, _, rhs]) =>
          (ty.isConstOf ``Bool || ty.isConstOf `Bool) &&
          (rhs.isConstOf ``Bool.true || rhs.isConstOf `Bool.true)
        | _ => false
      | _ => false

def isAllowedAxiom (env : Environment) (thm : Name) (trustNative : Bool) (a : Name) : Bool :=
  allowedAxioms.contains a ||
    (trustNative &&
      (nativeTrustAxioms.contains a || isNativeDecideAxiom env thm a))

instance : MonadEnv (StateM Environment) where
  getEnv := get
  modifyEnv f := modify f

/-- Axioms reachable from `n` in `env`. -/
def axiomsOf (env : Environment) (n : Name) : Array Name :=
  let r : CollectedAxioms := (collectAxiomsCore n : StateM Environment CollectedAxioms).run' env
  r.axioms

/-- The largest value of a machine integer type, and whether it has negative ones. -/
def machineIntMax : Name → Option (Nat × Bool)
  | ``Int8 => some (2^7 - 1, true)
  | ``Int16 => some (2^15 - 1, true)
  | ``Int32 => some (2^31 - 1, true)
  | ``Int64 => some (2^63 - 1, true)
  | ``UInt8 => some (2^8 - 1, false)
  | ``UInt16 => some (2^16 - 1, false)
  | ``UInt32 => some (2^32 - 1, false)
  | ``UInt64 => some (2^64 - 1, false)
  | _ => none

/-- `(type, n)` when `e` is the number `n` written at a machine integer type. -/
def machineNumeral? (e : Expr) : Option (Name × Nat) :=
  if e.isAppOfArity ``OfNat.ofNat 3 then
    match e.appFn!.appFn!.appArg!, e.appFn!.appArg! with
    | .const t _, .lit (.natVal n) => if (machineIntMax t).isSome then some (t, n) else none
    | _, _ => none
  else none

/-- Whether `e` is a number that its type can't hold, which Lean wraps without a word:
`4294967296 : Int32` is 0. The smallest value of a signed type is `-(max + 1)`. -/
def wrappedNumber? (e : Expr) : Option (Name × Nat) :=
  if e.isAppOfArity ``Neg.neg 3 then
    match machineNumeral? e.appArg! with
    | some (t, n) => match machineIntMax t with
      | some (_, false) => if n > 0 then some (t, n) else none
      | _ => none
    | none => none
  else match machineNumeral? e with
    | some (t, n) => match machineIntMax t with
      | some (max, _) => if n > max then some (t, n) else none
      | none => none
    | none => none

/-- `e` without the smallest value of each signed type, `-(max + 1)`. -/
def withoutSmallest (e : Expr) : Expr :=
  e.replace fun x =>
    if x.isAppOfArity ``Neg.neg 3 then
      match machineNumeral? x.appArg! with
      | some (t, n) => match machineIntMax t with
        | some (max, true) => if n == max + 1 then some (.const t []) else none
        | _ => none
      | none => none
    else none

/-- A number that doesn't fit its type, in the statement of `thm` or in a definition that
the statement calls: the definition, the type and the number. What a proof writes is not
looked at: the kernel checks that. -/
def wrappedNumberOf (env : Environment) (thm : Name) : Option (Name × Name × Nat) := Id.run do
  let mut seen : NameSet := {}
  let mut todo := #[thm]
  while !todo.isEmpty do
    let n := todo.back!
    todo := todo.pop
    if seen.contains n then continue
    seen := seen.insert n
    -- Lean's own library says what it means.
    if (env.getModuleIdxFor? n).isSome then continue
    let some info := env.find? n | continue
    let parts := match info with
      | .defnInfo d => #[d.type, d.value]
      | .opaqueInfo o => #[o.type, o.value]
      | i => #[i.type]
    for e in parts do
      if (e.find? fun x => (wrappedNumber? x).isSome).isSome then
        if let some x := (withoutSmallest e).find? fun x => (wrappedNumber? x).isSome then
          if let some (t, k) := wrappedNumber? x then return some (n, t, k)
      todo := todo ++ e.getUsedConstants
  return none

/-- The checked theorem of a generated source: `<namespace>.jank_proved`, where
the source starts with `namespace <name>`. -/
def checkTheoremName (source : String) : Option Name :=
  match source.splitOn "\n" with
  | first :: _ =>
    match first.splitOn " " with
    | ["namespace", ns] => some (ns ++ ".jank_proved").toName
    | _ => none
  | [] => none

/-- Raw Lean in proofs/contexts must not switch off kernel checking or spoof
Lean's internal `native_decide` axiom naming. -/
def usesKernelSkip (source : String) : Bool :=
  (source.splitOn "skipKernelTC").length > 1

def usesNativeSpoof (source : String) : Bool :=
  (source.splitOn "_native.native_decide.ax_").length > 1

initialize baseEnvCache : IO.Ref (Std.HashMap String Environment) ← IO.mkRef {}
/-- Root `JankCheck*` namespaces declared in imported user modules, keyed by `importsKey`. -/
initialize baseCheckPrefixesCache : IO.Ref (Std.HashMap String (Std.HashSet String)) ← IO.mkRef {}
/-- Environments with a shared prelude elaborated once, keyed by exact (imports, prelude text).
Checks elaborate on top of these and are never added back, so every check sees the same
environment, whatever ran before it. -/
initialize sharedEnvCache : IO.Ref (Std.HashMap (String × String) Environment) ← IO.mkRef {}
initialize hostLock : Std.Mutex Unit ← Std.Mutex.new ()

def importsKey (imports : Array String) : String :=
  String.intercalate "," imports.toList

def isStdlibModule (n : Name) : Bool :=
  let root := n.getRoot.toString
  root == "Init" || root == "Std" || root == "Lean"

def collectCheckPrefixes (env : Environment) : Std.HashSet String := Id.run do
  let mut out : Std.HashSet String := {}
  let modNames := env.header.moduleNames
  let modData := env.header.moduleData
  for h : i in [0:modData.size] do
    let isStd := if h2 : i < modNames.size then isStdlibModule modNames[i] else false
    if !isStd then
      for c in modData[i].constNames do
        let root := c.getRoot.toString
        if root.startsWith "JankCheck" then
          out := out.insert root
  return out

unsafe def baseEnvFor (imports : Array String) : IO Environment := do
  hostLock.atomically do
    let key := importsKey imports
    let cache ← baseEnvCache.get
    match cache.get? key with
    | some env => return env
    | none =>
      -- Every import switches this off again.
      Lean.enableInitializersExecution
      let mods := #[{ module := `Init }, { module := `Init, isMeta := true },
                     { module := `Init.Omega }]
        ++ imports.map (fun s => { module := s.toName })
      let opts : Options := Elab.async.set {} false
      let env ← Lean.importModules mods opts 0 #[] false true
      baseEnvCache.modify (·.insert key env)
      if !imports.isEmpty then
        baseCheckPrefixesCache.modify (·.insert key (collectCheckPrefixes env))
      return env

unsafe def checkPrefixesFor (imports : Array String) : IO (Std.HashSet String) := do
  if imports.isEmpty then return {}
  let key := importsKey imports
  match (← baseCheckPrefixesCache.get).get? key with
  | some s => return s
  | none =>
    let _ ← baseEnvFor imports
    return (← baseCheckPrefixesCache.get).getD key {}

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
  let key : String × String := (importsK, shared)
  match (← sharedEnvCache.get).get? key with
  | some env => return .ok env
  | none =>
    let opts : Options := Elab.async.set {} true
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

/-! On-disk content-addressed check cache.
Each check is keyed by exact byte equality of:
  (cache version, Lean.versionString, imported .olean fingerprints,
   what of the shared prelude can matter to the check (`sharedForCheck`),
   all non-final blocks, canonicalized check block).
The session-specific namespace `JankCheck<N>` is normalized to `JankCheck` only
on the outer `namespace`/`end` wrapper; if the check body itself mentions
`JankCheck` (e.g. isolation tests), disk caching is skipped. Both `.key` and
`.edn` are written atomically via temp-file rename, and every hit verifies
exact equality (`storedKey == canonicalKey`) so hash collisions are impossible.
Set `JANK2LEAN_NO_DISK_CACHE=1` to bypass disk caching completely. -/

def diskCacheVersion : String := "jankhost-disk-cache-v4"
def nsPlaceholder : String := "__JANK_CHECK_NS__"

/-! What of the shared prelude can matter to a check.

Most of the prelude is lemmas that a proof has only when it names them. A change of one, or a
new one, says nothing about a check that doesn't. So the key of a check has of the prelude
  * all that can matter unnamed: definitions, instances, notation, macros, and the lemmas with an
    attribute, which `simp` or `grind` use by themselves, and
  * of the plain lemmas those that are named, in the check, in the part above, or in one of them.
A definition is always in the key, so a result that is kept is about the same functions. -/

/-- The prelude in two parts. -/
structure SharedParts where
  /-- What matters to every check. -/
  always : String
  /-- The plain lemmas: the last part of the name, and the text. -/
  plain : Array (String × String)
  /-- Which of them a name stands for. -/
  places : Std.HashMap String (Array Nat)
  deriving Inhabited

/-- The names in `text`, each part of one that has dots by itself. -/
def namesIn (text : String) : Std.HashSet String := Id.run do
  let mut names : Std.HashSet String := {}
  let mut name := ""
  for c in text.toList do
    if Lean.isIdRest c then
      name := name.push c
    else if !name.isEmpty then
      names := names.insert name
      name := ""
  return if name.isEmpty then names else names.insert name

/-- A line that starts at the margin starts a part; what is indented belongs to it. -/
def topLevelParts (text : String) : Array String := Id.run do
  let mut parts : Array (List String) := #[]
  for line in text.splitOn "\n" do
    let inside := line.isEmpty || line.startsWith " "
    if inside && !parts.isEmpty then
      parts := parts.modify (parts.size - 1) (line :: ·)
    else
      parts := parts.push [line]
  return parts.map fun lines => "\n".intercalate lines.reverse

/-- Whether `part` is only attributes, for what comes next. -/
def onlyAttributes (part : String) : Bool :=
  part.startsWith "@[" &&
    !["theorem", "def", "abbrev", "instance", "opaque", "inductive", "structure", "class"].any (namesIn part).contains

def sharedParts (shared : String) : SharedParts := Id.run do
  let mut always : List String := []
  let mut plain : Array (String × String) := #[]
  let mut places : Std.HashMap String (Array Nat) := {}
  let mut attributeBefore := false
  for part in topLevelParts shared do
    let name := (((part.drop "theorem ".length).takeWhile Lean.isIdRest).toString)
    if part.startsWith "theorem " && !attributeBefore && !name.isEmpty then
      places := places.insert name ((places.getD name #[]).push plain.size)
      plain := plain.push (name, part)
    else
      always := part :: always
    attributeBefore := onlyAttributes part
  return { always := "\n".intercalate always.reverse, plain, places }

/-- These look at every lemma there is. -/
def looksEverywhere (names : Std.HashSet String) : Bool :=
  ["exact?", "apply?", "rw?", "try?", "suggestions"].any names.contains

/-- Of the plain lemmas those that `names` have, and those that these name in turn. -/
partial def plainNamed (parts : SharedParts) (names : Std.HashSet String)
    (found : Std.HashSet Nat) : Std.HashSet Nat := Id.run do
  let mut found := found
  for name in names do
    for place in parts.places.getD name #[] do
      if !found.contains place then
        found := plainNamed parts (namesIn parts.plain[place]!.2) (found.insert place)
  return found

/-- What of `parts` can matter to a check that consists of `texts`. -/
def sharedForCheck (parts : SharedParts) (alwaysFound : Std.HashSet Nat) (texts : List String) :
    List String :=
  let named := texts.map namesIn
  let all := named.any looksEverywhere
  let found := named.foldl (fun found names => plainNamed parts names found) alwaysFound
  [parts.always,
   "\n".intercalate ((List.range parts.plain.size).filterMap fun place =>
     if all || found.contains place then some parts.plain[place]!.2 else none)]

section
private def before := "def f := 1\n@[simp] theorem auto : f = 1 := rfl\ntheorem a : f = 1 :=\n  rfl\ntheorem b : f = 1 := a"
private def keyOf (shared check : String) : List String :=
  let parts := sharedParts shared
  sharedForCheck parts (plainNamed parts (namesIn parts.always) {}) [check]

-- A new plain lemma is nothing to a check that doesn't name it, wherever it is,
#guard keyOf before "exact a" == keyOf (before ++ "\ntheorem c : 2 = 2 := rfl") "exact a"
#guard keyOf before "exact a" == keyOf ("theorem c : 2 = 2 := rfl\n" ++ before) "exact a"
#guard keyOf (before ++ "\n@[simp] theorem d : f = 1 := by\n  rw [f]") "exact a"
    == keyOf (before ++ "\n@[simp] theorem d : f = 1 := by\n  rw [f]\ntheorem c : 2 = 2 := rfl") "exact a"
-- and nor is a changed one.
#guard keyOf before "exact a" == keyOf (before.replace "theorem b : f = 1" "theorem b : 1 = f") "exact a"
-- To one that names it, it is, also through another lemma, a dot, or a search for any lemma.
#guard keyOf before "exact c" != keyOf (before ++ "\ntheorem c : 2 = 2 := rfl") "exact c"
#guard keyOf before "exact b" != keyOf (before.replace "theorem a : f = 1" "theorem a : 1 = f") "exact b"
#guard keyOf before "exact X.a.symm" != keyOf (before.replace "  rfl" "  by rfl") "exact X.a.symm"
#guard keyOf before "exact?" != keyOf (before ++ "\ntheorem c : 2 = 2 := rfl") "exact?"
-- What matters unnamed is always there: definitions, and lemmas with an attribute, also later on.
#guard keyOf before "simp" != keyOf (before.replace "f := 1" "f := 2") "simp"
#guard keyOf before "simp" != keyOf (before.replace "auto : f = 1" "auto : 1 = f") "simp"
#guard keyOf before "simp" != keyOf (before ++ "\n@[simp]\ntheorem c : 2 = 2 := rfl") "simp"
#guard keyOf before "simp" != keyOf (before ++ "\nattribute [simp] a") "simp"
#guard keyOf (before ++ "\nattribute [simp] a") "simp"
    != keyOf (before.replace "theorem a : f = 1" "theorem a : 1 = f" ++ "\nattribute [simp] a") "simp"
end

/-- The parts of a prelude are found once. -/
initialize sharedPartsCache : IO.Ref (Std.HashMap String (SharedParts × Std.HashSet Nat)) ← IO.mkRef {}

def sharedPartsFor (shared : String) : IO (SharedParts × Std.HashSet Nat) := do
  if let some known := (← sharedPartsCache.get).get? shared then
    return known
  let parts := sharedParts shared
  let result := (parts, plainNamed parts (namesIn parts.always) {})
  sharedPartsCache.modify (·.insert shared result)
  return result

def encodeCacheKey (parts : List String) : String :=
  s!"count={parts.length}\n" ++
    String.join (parts.map fun s => s!"{s.utf8ByteSize}:{s}\n")

initialize diskCacheHits : IO.Ref Nat ← IO.mkRef 0
initialize diskCacheMisses : IO.Ref Nat ← IO.mkRef 0
initialize diskWriteSeq : IO.Ref Nat ← IO.mkRef 0
initialize diskDirReady : IO.Ref Bool ← IO.mkRef false

def diskCacheStats : IO (Nat × Nat) := do
  return (← diskCacheHits.get, ← diskCacheMisses.get)

def diskCacheEnabled : IO Bool := do
  match ← IO.getEnv "JANK2LEAN_NO_DISK_CACHE" with
  | some "1" | some "true" => return false
  | _ => return true

def diskCacheDir : IO System.FilePath := do
  let base := match ← IO.getEnv "JANK2LEAN_CACHE_DIR" with
    | some d => if d.isEmpty then "target/lean-cache" else d
    | none => "target/lean-cache"
  return System.FilePath.mk base / "checks"

def hasSubstr (s pat : String) : Bool :=
  (s.splitOn pat).length > 1

def canonicalizeCheck (check : String) : Option (String × String) :=
  if check.startsWith "#check " && !hasSubstr check "JankCheck" then
    some ("", check)
  else
  let lines := check.splitOn "\n"
  match lines with
  | [] => none
  | first :: rest =>
    match first.splitOn " " with
    | ["namespace", nsName] =>
      if !nsName.startsWith "JankCheck" then none
      else
        let arr := rest.toArray
        -- Find last non-empty line, which must be `end <nsName>`.
        let rec findLast : Nat → Option Nat
          | 0 => none
          | idx + 1 =>
            if (arr[idx]!).all (fun c => c == ' ' || c == '\r' || c == '\t') then findLast idx else some idx
        match findLast arr.size with
        | none => none
        | some endIdx =>
          if arr[endIdx]! != "end " ++ nsName then none
          else
            let mid := arr.extract 0 endIdx
            if mid.any (fun l => hasSubstr l "JankCheck") then none
            else
              let tail := arr.extract (endIdx + 1) arr.size
              let canonLines := #["namespace JankCheck"] ++ mid ++ #["end JankCheck"] ++ tail
              some (nsName, "\n".intercalate canonLines.toList)
    | _ => none

def importFingerprints (imports : Array String) : IO (Option String) := do
  if imports.isEmpty then return some ""
  let mut visited : Std.HashSet Name := {}
  let mut queue : Array Name := imports.map (·.toName)
  let mut parts : Array String := #[]
  while !queue.isEmpty do
    let modName := queue.back!
    queue := queue.pop
    if visited.contains modName then continue
    visited := visited.insert modName
    try
      let p ← Lean.findOLean modName
      let md ← p.metadata
      parts := parts.push s!"{modName}={p}:{md.byteSize}:{md.modified.sec}.{md.modified.nsec}"
      let (modData, _) ← Lean.readModuleData p
      for imp in modData.imports do
        if !visited.contains imp.module && !isStdlibModule imp.module then
          queue := queue.push imp.module
    catch _ =>
      return none
  let sorted := parts.qsort (· < ·)
  return some ("\n".intercalate sorted.toList)

def diskCachePaths (dir : System.FilePath) (key : String) : System.FilePath × System.FilePath :=
  let h1 := hash key
  let h2 := hash (key ++ "\n#jankhost-v1")
  let len := key.utf8ByteSize
  let stem := s!"{h1}_{h2}_{len}"
  (dir / (stem ++ ".key"), dir / (stem ++ ".edn"))

def writeFileAtomic (path : System.FilePath) (content : String) : IO Unit := do
  let pid ← IO.Process.getPID
  let seq ← hostLock.atomically (diskWriteSeq.modifyGet fun n => (n, n + 1))
  let tmp := System.FilePath.mk s!"{path}.tmp.{pid}.{seq}"
  IO.FS.writeFile tmp content
  IO.FS.rename tmp path

def diskCacheLookup (key : String) (nsName : String) : IO (Option String) := do
  try
    let dir ← diskCacheDir
    let (keyPath, ednPath) := diskCachePaths dir key
    if !(← ednPath.pathExists) || !(← keyPath.pathExists) then
      return none
    let storedKey ← IO.FS.readFile keyPath
    if storedKey != key then
      return none
    let storedEdn ← IO.FS.readFile ednPath
    return some (if nsName.isEmpty then storedEdn else storedEdn.replace nsPlaceholder nsName)
  catch _ =>
    return none

def diskCacheStore (key : String) (nsName : String) (response : String) : IO Unit := do
  try
    let dir ← diskCacheDir
    if !(← diskDirReady.get) then
      IO.FS.createDirAll dir
      hostLock.atomically (diskDirReady.set true)
    let (keyPath, ednPath) := diskCachePaths dir key
    let normEdn := if nsName.isEmpty then response else response.replace nsName nsPlaceholder
    -- Write .key before .edn so any reader observing .edn always finds .key.
    writeFileAtomic keyPath key
    writeFileAtomic ednPath normEdn
  catch _ =>
    pure ()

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

/-- The last command of a text before its end. The end is a command too, one that waits
for every proof. -/
partial def lastCommand (s : Language.Lean.CommandParsedSnapshot) :
    Language.Lean.CommandParsedSnapshot :=
  match s.nextCmdSnap? with
  | some next => if Parser.isTerminalCommand next.task.get.stx then s else lastCommand next.task.get
  | none => s

/-- A block whose proofs may still be running. -/
structure StartedBlock where
  /-- What the block cache keeps it under. -/
  key : Nat × String
  id : Nat
  /-- The line of the check where the block starts. -/
  start : Nat
  env : Environment
  first : Language.Lean.CommandParsedSnapshot

/-- Starts a block: it returns as soon as every statement in it is known. Its proofs go on
in other threads, so the next block can start. -/
def startBlock (key : Nat × String) (start : Nat) (env : Environment) : IO StartedBlock := do
  let input := Parser.mkInputContext key.2 "<jank-generated>"
  let state := Command.mkState env {} (Elab.async.set {} true)
  let first := (← Language.Lean.processCommands input {} state none).get
  return { key, start, first, id := ← nextBlockId
           env := (lastCommand first).elabSnap.resultSnap.get.cmdState.env }

/-- What Lean says of a block, once all its proofs are done. -/
def StartedBlock.messages (b : StartedBlock) : MessageLog :=
  (Language.toSnapshotTree b.first).getAll.foldl (init := {}) fun log s =>
    log ++ s.diagnostics.msgLog

/-- What the check of a request is elaborated in: the environment after the
prelude and every block before it, each kept or elaborated once, and the
diagnostics of those blocks. An error if one of them has one. -/
unsafe def envBeforeCheck (imports : Array String) (sharedOpt : Option String)
    (blocks : Array (Nat × String)) :
    IO (Except String (Environment × Array JankDiagnostic)) := do
  let mut env ← baseEnvFor imports
  let mut rootKey := importsKey imports
  if let some shared := sharedOpt then
    match ← sharedEnvFor (importsKey imports) env shared with
    | .ok e =>
      env := e
      rootKey := rootKey ++ "\n" ++ shared
    | .error msg => return .error (errorResponse msg)
  let mut chain ← chainRootFor rootKey
  let mut started : Array StartedBlock := #[]
  for (start, text) in blocks do
    match (← blockCache.get).get? (chain, text) with
    | some (id, e) =>
      chain := id
      env := e
    | none =>
      let block ← startBlock (chain, text) start env
      started := started.push block
      chain := block.id
      env := block.env
  -- In their order: the first block with an error is the answer, and those behind it stop.
  let mut blockDiags : Array JankDiagnostic := #[]
  for h : i in [0:started.size] do
    let block := started[i]
    let ds ← blockDiagnostics block.messages block.start
    blockDiags := blockDiags ++ ds
    if ds.any (fun d => d.severity == "error") then
      for later in started[i+1:] do
        for task in (Language.toSnapshotTree later.first).children do task.cancelRec
      return .error (responseToEdn { status := "error", diagnostics := blockDiags })
    hostLock.atomically do
      if (← blockCache.get).size ≥ blockCacheLimit then blockCache.set {}
      blockCache.modify (·.insert block.key (block.id, block.env))
  return .ok (env, blockDiags)

unsafe def jankElabHost (request : String) : IO String := do
  let some (imports, worker, rawSource) := parseRequest request
    | return errorResponse "invalid check request"
  let trustNative := hasSubstr worker "trust=native"
  let trustTag := if trustNative then "trust=native" else "trust=std"
  let (sharedOpt, checkSource) :=
    match splitShared rawSource with
    | some (s, c) => (some s, c)
    | none => (none, rawSource)
  let blocks := splitBlocks checkSource
  let some (checkStart, check) := blocks.back? | return errorResponse "empty check"
  -- Tier 1: exact content-addressed on-disk check cache.
  let diskEnabled ← diskCacheEnabled
  let mut diskEntry : Option (String × String) := none
  if diskEnabled then
    if let some (nsName, canonCheck) := canonicalizeCheck check then
      let collidingNs ←
        if nsName.isEmpty || imports.isEmpty then pure false
        else do
          let pfxs ← checkPrefixesFor imports
          pure (pfxs.contains nsName)
      if !collidingNs then
        if let some impFp ← importFingerprints imports then
          let preBlocks := blocks.pop.map (·.2)
          let (sharedParts, alwaysFound) ← sharedPartsFor (sharedOpt.getD "")
          let texts := preBlocks.toList ++ [canonCheck]
          let key := encodeCacheKey
            ([diskCacheVersion, Lean.versionString, trustTag, impFp]
              ++ sharedForCheck sharedParts alwaysFound texts ++ texts)
          if let some hit ← diskCacheLookup key nsName then
            hostLock.atomically (diskCacheHits.modify (· + 1))
            return hit
          diskEntry := some (key, nsName)
  if diskEnabled then
    hostLock.atomically (diskCacheMisses.modify (· + 1))
  let (env, blockDiags) ← match ← envBeforeCheck imports sharedOpt blocks.pop with
    | .ok r => pure r
    | .error resp =>
      if let some (key, nsName) := diskEntry then
        diskCacheStore key nsName resp
      return resp
  let opts : Options := Elab.async.set {} false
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
        let bad := axioms.filter fun a => !isAllowedAxiom newEnv thm trustNative a
        let skip := if usesKernelSkip rawSource then
            #[{ severity := "error",
                message := "soundness audit: kernel type checking must not be disabled" }]
          else #[]
        let spoof := if usesNativeSpoof rawSource then
            #[{ severity := "error",
                message := "soundness audit: source must not declare or reference internal native_decide axioms" }]
          else #[]
        let badDiag := if bad.isEmpty then #[] else
            #[{ severity := "error",
                message := s!"soundness audit: {thm} depends on disallowed axioms {bad.toList}" }]
        let wrapped : Array JankDiagnostic := match wrappedNumberOf newEnv thm with
          | none => #[]
          | some (d, t, n) =>
            #[{ severity := "error",
                message := s!"soundness audit: the number {n} does not fit {t}, in {d}" }]
        (skip ++ spoof ++ badDiag ++ wrapped, axioms)
  let (auditDiags, axioms) := audit
  let diagnostics := diagnostics ++ auditDiags
  let failed := hasError || !auditDiags.isEmpty
  let resp := responseToEdn { status := if failed then "error" else "ok",
                              diagnostics := diagnostics,
                              axioms := axioms.map toString }
  if let some (key, nsName) := diskEntry then
    diskCacheStore key nsName resp
  return resp

/-! ## The goals of a proof, step by step

For someone who reads why a check failed. Lean notes the goals before and after
every tactic while it elaborates; `jankElabHost` doesn't ask for that. -/

/-- A goal that a tactic was given: all of it, what it asks for without the
hypotheses, and the same with the bodies of the model's functions `filling` in
their place. -/
structure JankGoal where
  goal : String
  asks : String
  filled : String
  filling : Array String
deriving BEq

/-- A tactic of a proof, from where to where it is written, the goals it was given
and those it left. -/
structure JankStep where
  line : Nat
  column : Nat
  endLine : Nat
  endColumn : Nat
  before : Array JankGoal := #[]
  after : Array String := #[]
deriving BEq

/-- Whether `b` is written inside `a`, and is not all of it. -/
def JankStep.holds (a b : JankStep) : Bool :=
  let key (s : JankStep) := (s.line, s.column, s.endLine, s.endColumn)
  let le (l c l' c' : Nat) : Bool := l < l' || (l == l' && c ≤ c')
  key a != key b && le a.line a.column b.line b.column
    && le b.endLine b.endColumn a.endLine a.endColumn

/-- `e` with each function of the model that it calls replaced by its body, once,
and nothing else simplified, and the names of those functions. -/
def fillIn (env : Environment) (e : Expr) : MetaM (Expr × Array Name) := do
  let ofModel (n : Name) : MetaM Bool := do
    let some (.defnInfo _) := env.find? n | return false
    return (`JankModel).isPrefixOf n && !n.isInternalDetail && !env.isProjectionFn n
      && !(← Meta.isInstance n)
  let mut out := e
  let mut names := #[]
  for n in ← e.getUsedConstants.filterM ofModel do
    if let some r ← observing? (Meta.unfold out n) then
      out := r.expr
      names := names.push (n.replacePrefix `JankModel .anonymous)
  return (← Core.betaReduce (← Meta.zetaReduce (← instantiateMVars out)), names)

/-- The steps of the proofs in `tree`, in the order they ran: the innermost ones,
each once for every goal it was run on. -/
def stepsIn (map : FileMap) (start : Nat) (tree : InfoTree) : IO (Array JankStep) := do
  let tactics := tree.foldInfo (init := #[]) fun ctx i acc =>
    match i with
    | .ofTacticInfo ti => acc.push (ctx, ti)
    | _ => acc
  let mut steps : Array JankStep := #[]
  let mut infos := #[]
  for (ctx, ti) in tactics do
    -- `by` and `·` are noted too, with all that comes after them.
    if ti.stx.isAtom then continue
    let (some a, some b) := (ti.stx.getPos?, ti.stx.getTailPos?) | continue
    let (a, b) := (map.toPosition a, map.toPosition b)
    let step : JankStep := {
      line := a.line + start - 1, column := a.column
      endLine := b.line + start - 1, endColumn := b.column }
    infos := infos.push (ctx, ti, step)
  for (ctx, ti, at_) in infos do
    if infos.any fun (_, _, other) => at_.holds other then continue
    let given (g : MVarId) : IO JankGoal :=
      ctx.runMetaM {} (Meta.withMCtx ti.mctxBefore (g.withContext do
        let asks ← instantiateMVars (← g.getType)
        let (filled, filling) ← fillIn ctx.env asks
        return { goal := toString (← Meta.ppGoal g), asks := toString (← Meta.ppExpr asks)
                 filled := toString (← Meta.ppExpr filled), filling := filling.map toString }))
    let left (g : MVarId) : IO String :=
      ctx.runMetaM {} (Meta.withMCtx ti.mctxAfter do return toString (← Meta.ppGoal g))
    let step := { at_ with
      before := ← ti.goalsBefore.toArray.mapM given
      after := ← ti.goalsAfter.toArray.mapM left }
    unless steps.contains step do steps := steps.push step
  return steps

def stepToEdn (s : JankStep) : String :=
  let text (x : String) : String := "\"" ++ escapeEdnString x ++ "\""
  let vec (xs : Array String) : String := "[" ++ String.intercalate " " xs.toList ++ "]"
  let goal (g : JankGoal) : String :=
    "{:goal " ++ text g.goal ++ " :asks " ++ text g.asks ++ " :filled " ++ text g.filled
      ++ " :filling " ++ vec (g.filling.map text) ++ "}"
  "{:line " ++ toString s.line ++ " :column " ++ toString s.column
    ++ " :end-line " ++ toString s.endLine ++ " :end-column " ++ toString s.endColumn
    ++ " :before " ++ vec (s.before.map goal) ++ " :after " ++ vec (s.after.map text) ++ "}"

/-- The steps of the check of `request`, which is what `jankElabHost` takes. It
proves nothing, and nothing of it is kept. -/
unsafe def jankStepsHost (request : String) : IO String := do
  let some (imports, _, rawSource) := parseRequest request | return "[]"
  let (sharedOpt, checkSource) :=
    match splitShared rawSource with
    | some (s, c) => (some s, c)
    | none => (none, rawSource)
  let blocks := splitBlocks checkSource
  let some (start, check) := blocks.back? | return "[]"
  match ← envBeforeCheck imports sharedOpt blocks.pop with
  | .error _ => return "[]"
  | .ok (env, _) =>
    let input := Parser.mkInputContext check "<jank-generated>"
    let state := Command.mkState env {} (Elab.async.set {} false)
    let done ← IO.processCommands input {} { state with infoState.enabled := true }
    let mut steps := #[]
    for tree in done.commandState.infoState.trees do
      steps := steps ++ (← stepsIn input.fileMap start tree)
    return "[" ++ String.intercalate "\n" (steps.toList.map stepToEdn) ++ "]"

/-! ## Interactive in-process tactic stepping (for `jank2lean.prover`)

Reuses `envBeforeCheck` (so `JankPrelude` and `JankModel` blocks are already
cached in memory) and keeps open tactic states inside `tacticStates`, returning
EDN directly to jank — zero external Lean processes or pipes. -/

structure TacticSessionState where
  env           : Environment
  mctx          : MetavarContext
  goals         : List MVarId
  ngen          : NameGenerator := {}
  currNamespace : Name := .anonymous
  openDecls     : List OpenDecl := []

initialize tacticStates : IO.Ref (Array TacticSessionState) ← IO.mkRef #[]

private def ppTacticGoals (st : TacticSessionState) : IO (List String) := do
  let coreCtx : Core.Context := {
    fileName := "<tactic>",
    fileMap := FileMap.ofString "",
    currNamespace := st.currNamespace,
    openDecls := st.openDecls
  }
  let coreState : Core.State := { env := st.env, ngen := st.ngen }
  let metaCtx : Meta.Context := {}
  let metaState : Meta.State := { mctx := st.mctx }
  let ((res, _), _) ← ((do
    let mut out : List String := []
    for g in st.goals do
      try
        let fmt ← Meta.ppGoal g
        out := out ++ [toString fmt]
      catch _ =>
        out := out ++ ["(unprintable goal)"]
    return out
  ).run metaCtx metaState).toIO coreCtx coreState
  return res

private def tacticEdnOk (stateId : Nat) (solved : Bool) (goals : List String) : String :=
  let gs := "[" ++ String.intercalate " " (goals.map fun s => "\"" ++ escapeEdnString s ++ "\"") ++ "]"
  "{:ok true :state " ++ toString stateId ++ " :solved " ++ (if solved then "true" else "false")
    ++ " :goals " ++ gs ++ "}"

private def tacticEdnErr (msg : String) : String :=
  "{:ok false :err \"" ++ escapeEdnString msg ++ "\"}"

private partial def visitLastTacticGoal (ctx? : Option ContextInfo) (t : InfoTree)
    (ref : IO.Ref (Option TacticSessionState)) : IO Unit := do
  match t with
  | .context p t' => visitLastTacticGoal (p.mergeIntoOuter? ctx?) t' ref
  | .node info children =>
    match info, ctx? with
    | .ofTacticInfo ti, some ctx =>
      if !ti.goalsBefore.isEmpty then
        ref.set (some {
          env := ctx.env,
          mctx := ti.mctxBefore,
          goals := ti.goalsBefore,
          currNamespace := ctx.currNamespace,
          openDecls := ctx.openDecls
        })
    | _, _ => pure ()
    for c in children do
      visitLastTacticGoal ctx? c ref
  | .hole _ => pure ()

/-- Loads a `jankElabHost`-format request whose final `check` block ends with
`sorry` (or has its proof replaced by `sorry`), captures the initial goal state
as state 0 in `tacticStates`, and returns EDN `{:ok true :state 0 :solved false :goals [...]}`. -/
unsafe def jankTacticLoadHost (request : String) : IO String := do
  let some (imports, _, rawSource) := parseRequest request
    | return tacticEdnErr "invalid tactic load request"
  let (sharedOpt, checkSource) :=
    match splitShared rawSource with
    | some (s, c) => (some s, c)
    | none => (none, rawSource)
  let blocks := splitBlocks checkSource
  let some (_, check) := blocks.back? | return tacticEdnErr "empty check"
  match ← envBeforeCheck imports sharedOpt blocks.pop with
  | .error resp => return tacticEdnErr resp
  | .ok (env, _) =>
    let input := Parser.mkInputContext check "<jank-tactic>"
    let state : Command.State := {
      (Command.mkState env {} (Elab.async.set {} false)) with
      maxRecDepth := 10000,
      infoState := { enabled := true }
    }
    let done ← IO.processCommands input {} state
    let ref ← IO.mkRef (none : Option TacticSessionState)
    for tree in done.commandState.infoState.trees do
      visitLastTacticGoal none tree ref
    match ← ref.get with
    | none =>
      let mut errs := ""
      for m in done.commandState.messages.toList do
        if m.severity == .error then
          errs := errs ++ (← m.toString) ++ " "
      return tacticEdnErr (if errs.isEmpty then "no initial goal found" else errs.trimAscii.toString)
    | some st0 =>
      let st := { st0 with ngen := done.commandState.ngen }
      tacticStates.set #[st]
      let gs ← ppTacticGoals st
      return tacticEdnOk 0 st.goals.isEmpty gs

/-- Applies one Lean 4 tactic string to the first open goal of `stateId` inside
`tacticStates`, rejecting `sorry`/`admit` and any elaboration error. -/
unsafe def jankTacticStepHost (stateId : Nat) (tacStr : String) : IO String := do
  let states ← tacticStates.get
  let some st := states[stateId]? | return tacticEdnErr s!"invalid state id {stateId}"
  match st.goals with
  | [] => return tacticEdnErr "no open goals"
  | g0 :: rest =>
    let tTrim := tacStr.trimAscii.toString
    if tTrim.isEmpty then return tacticEdnErr "empty tactic"
    if tTrim == "sorry" || tTrim == "admit" || hasSubstr tTrim "sorry" || hasSubstr tTrim "admit" then
      return tacticEdnErr "sorry/admit is forbidden"
    match Parser.runParserCategory st.env `tactic tacStr "<tactic>" with
    | .error err => return tacticEdnErr s!"parse error: {err}"
    | .ok stx =>
      let coreCtx : Core.Context := {
        fileName := "<tactic>",
        fileMap := FileMap.ofString tacStr,
        maxHeartbeats := 400000,
        currNamespace := st.currNamespace,
        openDecls := st.openDecls,
        options := Options.empty
          |>.setBool `linter.unusedVariables false
          |>.setBool `linter.unusedSimpArgs false
      }
      let coreState : Core.State := { env := st.env, ngen := st.ngen }
      let metaCtx : Meta.Context := {}
      let metaState : Meta.State := { mctx := st.mctx }
      try
        let ((newGoals, newMeta), newCore) ← ((do
          let termCtx : Term.Context := { declName? := some `jank_proved }
          let (gs, _) ← (Elab.Tactic.run g0 (Elab.Tactic.evalTactic stx)).run termCtx {}
          return gs
        ).run metaCtx metaState).toIO coreCtx coreState
        if newCore.messages.hasErrors then
          let mut errs := ""
          for m in newCore.messages.toList do
            if m.severity == .error then
              errs := errs ++ (← m.toString) ++ " "
          return tacticEdnErr errs.trimAscii.toString
        let st' : TacticSessionState := {
          env := newCore.env,
          mctx := newMeta.mctx,
          goals := newGoals ++ rest,
          ngen := newCore.ngen,
          currNamespace := st.currNamespace,
          openDecls := st.openDecls
        }
        let newId ← tacticStates.modifyGet fun arr => (arr.size, arr.push st')
        let gs ← ppTacticGoals st'
        return tacticEdnOk newId st'.goals.isEmpty gs
      catch e =>
        return tacticEdnErr (toString e)

/-! ## Entry points for the jank bridge

`JankHost.lean` is compiled to native code and linked into the bridge library
(`build-bridge.sh`), which jank loads. `kernel.cpp` declares and calls these. -/

/-- Run once, after the module initializers: where Lean finds `.olean` files
(the toolchain's, then `LEAN_PATH`'s). -/
@[export jank2lean_init]
unsafe def jankBridgeInit (sysroot : String) : IO Unit := do
  Lean.initSearchPath sysroot

@[export jank2lean_error_string]
def jankBridgeErrorString (e : IO.Error) : String := toString e

@[export jank2lean_elab]
unsafe def jankBridgeElab (request : String) : IO String := jankElabHost request

@[export jank2lean_steps]
unsafe def jankBridgeSteps (request : String) : IO String := jankStepsHost request

@[export jank2lean_tactic_load]
unsafe def jankBridgeTacticLoad (request : String) : IO String := jankTacticLoadHost request

@[export jank2lean_tactic_step]
unsafe def jankBridgeTacticStep (stateId : UInt64) (tactic : String) : IO String :=
  jankTacticStepHost stateId.toNat tactic

@[export jank2lean_tactic_clear]
def jankBridgeTacticClear : IO String := do
  tacticStates.set #[]
  return "ok"

/-- This process's on-disk cache use, as `hits=N misses=N`. -/
@[export jank2lean_cache_stats]
def jankBridgeCacheStats : IO String := do
  let (hits, misses) ← diskCacheStats
  return s!"hits={hits} misses={misses}"

partial def collectKernelAxioms (kenv : Kernel.Environment) (n : Name)
    (visited : Std.HashSet Name) (axs : Array Name) : Std.HashSet Name × Array Name :=
  if visited.contains n then (visited, axs)
  else
    let visited := visited.insert n
    match kenv.find? n with
    | none => (visited, axs)
    | some (.axiomInfo _) => (visited, axs.push n)
    | some (.thmInfo v) =>
      let deps := v.type.getUsedConstants ++ v.value.getUsedConstants
      deps.foldl (fun (vis, a) d => collectKernelAxioms kenv d vis a) (visited, axs)
    | some (.defnInfo v) =>
      let deps := v.type.getUsedConstants ++ v.value.getUsedConstants
      deps.foldl (fun (vis, a) d => collectKernelAxioms kenv d vis a) (visited, axs)
    | some (.opaqueInfo v) =>
      let deps := v.type.getUsedConstants ++ v.value.getUsedConstants
      deps.foldl (fun (vis, a) d => collectKernelAxioms kenv d vis a) (visited, axs)
    | some info =>
      info.type.getUsedConstants.foldl (fun (vis, a) d => collectKernelAxioms kenv d vis a) (visited, axs)

/-- Kernel-check a hand-built term `proof : type` (see `proofs.jank`) against
`Init`, auditing all transitive axioms (rejecting `sorryAx` and non-standard axioms).
The checked declaration is not kept. -/
@[export jank2lean_add_theorem]
unsafe def jankBridgeAddTheorem (name : String) (type proof : Expr) : IO String := do
  let env ← baseEnvFor #[]
  let thmName := Name.mkSimple name
  let decl := Declaration.thmDecl { name := thmName, levelParams := [], type, value := proof }
  match env.toKernelEnv.addDecl {} decl with
  | .ok kenv =>
    let (_, axioms) := collectKernelAxioms kenv thmName {} #[]
    let bad := axioms.filter fun a => !allowedAxioms.contains a
    if !bad.isEmpty then
      return s!"error: soundness audit: {name} depends on disallowed axioms {bad.toList}"
    return "ok"
  | .error e => return "error: " ++ (← (e.toMessageData {}).toString)
