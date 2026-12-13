import Lean
open Lean Elab Command

@[extern "l_jankEval"]
opaque jankEval (code : String) : IO String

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

unsafe def readPort : IO String := do
  let mut last := "?"
  for _ in [0:20] do
    try
      let s ← IO.FS.readFile ".nrepl-port"
      if !s.isEmpty then
        return s
    catch _ => pure ()
    IO.sleep 200
  pure last

unsafe def main : IO Unit := do
  let env ← Lean.importModules #[{ module := `Init }, { module := `Init, isMeta := true }] {} 0
  jankSetEnv env.toKernelEnv
  let _ ← jankEvalFile "src/jank2lean/runtime.jank"
  let _ ← jankEvalFile "src/jank2lean/host.jank"
  let _ ← jankEvalFile "src/jank2lean.jank"
  let _ ← jankEvalFile "src/lean_kernel/simple.jank"
  let _ ← jankEvalFile "src/lean_kernel/medium.jank"
  let _ ← jankEvalFile "src/lean_kernel/complex.jank"
  let _ ← jankEvalFile "src/lean_kernel/examples.jank"
  let _ ← jankEval "(require 'jank2lean.nrepl)"
  let _ ← jankEval "(jank2lean.nrepl/start!)"
  let port ← readPort
  IO.println s!"nREPL server on port {port}; connect from CIDER to 127.0.0.1:{port}"
  let rec loop : IO Unit := do
    IO.sleep 1000
    loop
  loop
