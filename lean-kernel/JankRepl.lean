import Lean
import JankHost
open Lean Elab Command

@[extern "l_jankEval"]
opaque jankEval (code : String) : IO String

@[extern "l_jankEvalFile"]
opaque jankEvalFile (path : String) : IO String

@[extern "l_jankSetEnv"]
opaque jankSetEnv (env : @& Lean.Kernel.Environment) : IO Unit

@[extern "l_jankSetHostEnv"]
opaque jankSetHostEnv (env : @& Environment) : IO Unit

elab "#jank_set_host_env" : command => do
  liftIO <| jankSetHostEnv (← getEnv)

#jank_set_host_env

partial def repl : IO Unit := do
  let line ← (← IO.getStdin).getLine
  if line.isEmpty || line.startsWith ":quit" then
    return
  else if line.startsWith ":load " then
    let result ← jankEvalFile ((line.drop 6).trim).toString
    IO.println result
    repl
  else
    let result ← jankEval line
    IO.println result
    repl

unsafe def main : IO Unit := do
  let env ← Lean.importModules #[{ module := `Init }, { module := `Init, isMeta := true }] {} 0
  jankSetEnv env.toKernelEnv
  let _ ← jankEvalFile "src/jank2lean/runtime.jank"
  let _ ← jankEvalFile "src/jank2lean/host.jank"
  let _ ← jankEvalFile "src/jank2lean.jank"
  let _ ← jankEvalFile "src/lean_kernel/simple.jank"
  let _ ← jankEvalFile "src/lean_kernel/medium.jank"
  let _ ← jankEvalFile "src/lean_kernel/complex.jank"
  let _ ← jankEvalFile "src/lean_kernel/real/fsdb/log.jank"
  let _ ← jankEvalFile "src/lean_kernel/real/fsdb/store.jank"
  let _ ← jankEvalFile "src/lean_kernel/examples.jank"
  IO.println "Lean-hosted jank REPL; aliases: jl, simple, medium, complex, fsdb; :quit to exit"
  repl
