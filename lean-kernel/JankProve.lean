import Lean
import JankHost
open Lean Elab Command

@[extern "l_jankEvalFile"]
opaque jankEvalFile (path : String) : IO String

@[extern "l_jankSetEnv"]
opaque jankSetEnv (env : @& Lean.Kernel.Environment) : IO Unit

@[extern "l_jankSetHostEnv"]
opaque jankSetHostEnv (env : @& Environment) : IO Unit

elab "#jank_set_host_env" : command => do
  liftIO <| jankSetHostEnv (← getEnv)

#jank_set_host_env

def main : IO Unit := do
  let env ← Lean.importModules #[{ module := `Init }, { module := `Init, isMeta := true }] {} 0
  jankSetEnv env.toKernelEnv
  let _ ← jankEvalFile "src/jank2lean/runtime.jank"
  let _ ← jankEvalFile "src/jank2lean/host.jank"
  let _ ← jankEvalFile "src/jank2lean.jank"
  let _ ← jankEvalFile "src/lean_kernel/simple.jank"
  let _ ← jankEvalFile "src/lean_kernel/medium.jank"
  let _ ← jankEvalFile "src/lean_kernel/complex.jank"
  let _ ← jankEvalFile "src/collision_run.jank"
  let _ ← jankEvalFile "src/macro_run.jank"
  let _ ← jankEvalFile "src/unsupported_run.jank"
  let _ ← jankEvalFile "src/analyzer_run.jank"
  let _ ← jankEvalFile "src/int32_run.jank"
  let _ ← jankEvalFile "src/effect_run.jank"
  let _ ← jankEvalFile "src/lean_kernel/real/fsdb/log.jank"
  let _ ← jankEvalFile "src/lean_kernel/real/fsdb/store.jank"
  let _ ← jankEvalFile "src/fsdb_run.jank"
  let _ ← jankEvalFile "src/fsdb_store_run.jank"
  let _ ← jankEvalFile "src/multi_run.jank"
  let _ ← jankEvalFile "src/mutation_run.jank"
  let _ ← jankEvalFile "src/elle_run.jank"
  let _ ← jankEvalFile "src/ir_control_run.jank"
  let result ← jankEvalFile "src/runtime_run.jank"
  IO.println s!"jank result: {result}"
