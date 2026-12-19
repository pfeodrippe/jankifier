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

def evalEntry (arg : String) : IO String :=
  if arg.startsWith "@eval " then
    jankEval (arg.drop 6).toString
  else if arg.startsWith "@run " then
    let ns := (arg.drop 5).trimAscii.toString
    jankEval s!"({ns}/run-checks!)"
  else
    jankEvalFile arg

def main (args : List String) : IO Unit := do
  let env ← Lean.importModules #[{ module := `Init }, { module := `Init, isMeta := true }] {} 0
  jankSetEnv env.toKernelEnv
  let _ ← jankEvalFile "src/jank2lean/runtime.jank"
  let _ ← jankEvalFile "src/jank2lean/host.jank"
  let _ ← jankEvalFile "src/jank2lean.jank"
  for f in args.dropLast do
    let _ ← evalEntry f
  let result ← evalEntry ((args.getLast?).getD "src/raft/proofs.jank")
  let (hits, misses) ← diskCacheStats
  IO.println s!"[disk-cache] hits={hits} misses={misses}"
  IO.println s!"jank result: {result}"
