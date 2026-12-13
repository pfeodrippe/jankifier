import Lean

@[extern "l_jankEvalFile"]
opaque jankEvalFile (path : String) : IO String

@[extern "l_jankSetEnv"]
opaque jankSetEnv (env : @& Lean.Kernel.Environment) : IO Unit

def main (args : List String) : IO Unit := do
  let env ← Lean.importModules #[{ module := `Init }, { module := `Init, isMeta := true }] {} 0
  jankSetEnv env.toKernelEnv
  let path := args.head?.getD "proofs.jank"
  let result ← jankEvalFile path
  IO.println s!"jank result: {result}"
