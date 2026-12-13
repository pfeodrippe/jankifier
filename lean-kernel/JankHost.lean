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
deriving FromJson, ToJson

initialize baseEnvCache : IO.Ref (Std.HashMap String Environment) ← IO.mkRef {}
initialize sessionEnvCache : IO.Ref (Std.HashMap String Environment) ← IO.mkRef {}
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
  "{:status :" ++ r.status ++ " :diagnostics [" ++ String.intercalate ", " ds ++ "]}"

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
  let some (imports, worker, source) := parseRequest request
    | return errorResponse "invalid check request"
  let key := importsKey imports ++ "|" ++ worker
  let base ← baseEnvFor imports
  let env ← hostLock.atomically do
    let session ← sessionEnvCache.get
    pure (session.getD key base)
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
  if !hasError then
    hostLock.atomically do
      sessionEnvCache.modify (·.insert key newEnv)
      pure ()
  return responseToEdn { status := if hasError then "error" else "ok",
                         diagnostics := diagnostics }
