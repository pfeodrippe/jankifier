import Lean
open Lean Elab Command

@[extern "l_jankEvalFile"]
opaque jankEvalFile (path : String) : IO String

@[extern "l_jankSetEnv"]
opaque jankSetEnv (env : @& Lean.Kernel.Environment) : IO Unit

@[extern "l_jankSetHostEnv"]
opaque jankSetHostEnv (env : @& Environment) : IO Unit

unsafe def jankElabHost (code : String) : IO String := do
  Lean.enableInitializersExecution
  let opts : Options := Elab.async.set {} false
  let env? ← Elab.runFrontend code opts "<jank-generated>" `JankGenerated
  match env? with
  | some _ => pure "ok"
  | none => pure "error"

elab "#jank_set_host_env" : command => do
  liftIO <| jankSetHostEnv (← getEnv)

#jank_set_host_env

unsafe def main : IO Unit := do
  let env ← Lean.importModules #[{ module := `Init }, { module := `Init, isMeta := true }] {} 0
  jankSetEnv env.toKernelEnv
  let _ ← jankEvalFile "src/jank2lean/runtime.jank"
  let _ ← jankEvalFile "src/jank2lean/host.jank"
  let _ ← jankEvalFile "src/jank2lean.jank"
  let result ← jankEvalFile "src/leanlib_run.jank"
  IO.println s!"jank result: {result}"
