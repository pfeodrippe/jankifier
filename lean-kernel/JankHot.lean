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

unsafe def main : IO Unit := do
  let env ← Lean.importModules #[{ module := `Init }, { module := `Init, isMeta := true }] {} 0
  jankSetEnv env.toKernelEnv
  let _ ← jankEvalFile "src/jank2lean/runtime.jank"
  let _ ← jankEvalFile "src/jank2lean/host.jank"
  let _ ← jankEvalFile "src/jank2lean.jank"
  let step (label code : String) : IO Unit := do
    IO.println s!"\n[{label}] {code}"
    let result ← jankEval code
    IO.println s!"[{label}] => {result}"
  step "ns" "(ns hot (:require [jank2lean :as jl]))"
  step "def f = n + 1" "(defn f [n] (+ n 1))"
  step "prove f = n + 1"
    "(jl/prove! (jl/forall [n Nat] (jl/eq (f n) (+ n 1))) (jl/tactics (jl/intro n) (jl/rfl)))"
  step "def answer" "(def answer 42)"
  step "prove answer = 42"
    "(jl/prove! (jl/eq answer 42) (jl/tactics (jl/rfl)))"
  step "redefine f = n + 2" "(defn f [n] (+ n 2))"
  step "prove f = n + 2"
    "(jl/prove! (jl/forall [n Nat] (jl/eq (f n) (+ n 2))) (jl/tactics (jl/intro n) (jl/rfl)))"
  step "old theorem must fail"
    "(jl/prove! (jl/forall [n Nat] (jl/eq (f n) (+ n 1))) (jl/tactics (jl/intro n) (jl/rfl)))"
