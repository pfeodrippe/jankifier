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
  let _ ← jankEvalFile "src/effect_boundary_run.jank"
  let _ ← jankEvalFile "src/stateful_boundary_run.jank"
  let _ ← jankEvalFile "src/read_boundary_run.jank"
  let _ ← jankEvalFile "src/bit_run.jank"
  let _ ← jankEvalFile "src/cpp_builtin_run.jank"
  let _ ← jankEvalFile "src/cpp_assign_run.jank"
  let _ ← jankEvalFile "src/cpp_member_ir_run.jank"
  let _ ← jankEvalFile "src/cpp_struct_run.jank"
  let _ ← jankEvalFile "src/raw_cstruct_run.jank"
  let _ ← jankEvalFile "src/raw_template_run.jank"
  let _ ← jankEvalFile "src/raw_virtual_run.jank"
  let _ ← jankEvalFile "src/raw_pointer_run.jank"
  let _ ← jankEvalFile "src/raw_raii_run.jank"
  let _ ← jankEvalFile "src/recursion_measure_run.jank"
  let _ ← jankEvalFile "src/raft/cluster.jank"
  let _ ← jankEvalFile "src/raft_smoke_run.jank"
  let _ ← jankEvalFile "src/raft_runtime_smoke.jank"
  let _ ← jankEvalFile "src/raft_tcp_smoke.jank"
  let _ ← jankEvalFile "src/raft_client_run.jank"
  let _ ← jankEvalFile "src/raft_chaos_run.jank"
  let _ ← jankEvalFile "src/raft_auth_run.jank"
  let _ ← jankEvalFile "src/raft_tls_smoke.jank"
  let _ ← jankEvalFile "src/raft_linearizable_run.jank"
  let _ ← jankEvalFile "src/raft_soak_run.jank"
  let _ ← jankEvalFile "src/raft_durable_run.jank"
  let _ ← jankEvalFile "src/dynamic_run.jank"
  let _ ← jankEvalFile "src/raft/core.jank"
  let _ ← jankEvalFile "src/raft/proof/proofs.jank"
  let _ ← jankEvalFile "src/raft/proof/mutation_run.jank"
  let _ ← jankEvalFile "src/raft_vote_run.jank"
  let _ ← jankEvalFile "src/cpp_alloc_run.jank"
  let _ ← jankEvalFile "src/cpp_compound_run.jank"
  let _ ← jankEvalFile "src/try_finally_run.jank"
  let _ ← jankEvalFile "src/atom_boundary_run.jank"
  let _ ← jankEvalFile "src/reset_boundary_run.jank"
  let _ ← jankEvalFile "src/global_atom_run.jank"
  let _ ← jankEvalFile "src/cpp_raw_run.jank"
  let _ ← jankEvalFile "src/try_policy_run.jank"
  let _ ← jankEvalFile "src/catch_ir_run.jank"
  let _ ← jankEvalFile "src/throw_boundary_run.jank"
  let _ ← jankEvalFile "src/try_boundary_run.jank"
  let _ ← jankEvalFile "src/try_unwind_run.jank"
  let _ ← jankEvalFile "src/try_catch_types_run.jank"
  let _ ← jankEvalFile "src/try_control_run.jank"
  let _ ← jankEvalFile "src/loop_measure_run.jank"
  let _ ← jankEvalFile "src/try_top_boundary_run.jank"
  let _ ← jankEvalFile "src/exception_result_run.jank"
  let _ ← jankEvalFile "src/partial_loop_run.jank"
  let _ ← jankEvalFile "src/int_width_run.jank"
  let _ ← jankEvalFile "src/lean_kernel/real/fsdb/log.jank"
  let _ ← jankEvalFile "src/lean_kernel/real/fsdb/store.jank"
  let _ ← jankEvalFile "src/fsdb_run.jank"
  let _ ← jankEvalFile "src/fsdb_store_run.jank"
  let _ ← jankEvalFile "src/multi_run.jank"
  let _ ← jankEvalFile "src/source_multi_run.jank"
  let _ ← jankEvalFile "src/mutation_run.jank"
  let _ ← jankEvalFile "src/elle_run.jank"
  let _ ← jankEvalFile "src/ir_control_run.jank"
  let _ ← jankEvalFile "src/collection_run.jank"
  let _ ← jankEvalFile "src/soundness_run.jank"
  let result ← jankEvalFile "src/runtime_run.jank"
  IO.println s!"jank result: {result}"
