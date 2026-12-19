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

/-- Evaluate one jank file and record how long it took (B0: measure first). -/
def timedEval (path : String) : IO String := do
  let t0 ← IO.monoMsNow
  let r ← jankEvalFile path
  let t1 ← IO.monoMsNow
  IO.println s!"[jank-time] {path} {t1 - t0}"
  pure r

def main : IO Unit := do
  let env ← Lean.importModules #[{ module := `Init }, { module := `Init, isMeta := true }] {} 0
  jankSetEnv env.toKernelEnv
  let _ ← timedEval "src/jank2lean/runtime.jank"
  let _ ← timedEval "src/jank2lean/host.jank"
  let _ ← timedEval "src/jank2lean.jank"
  let _ ← timedEval "src/lean_kernel/simple.jank"
  let _ ← timedEval "src/lean_kernel/medium.jank"
  let _ ← timedEval "src/lean_kernel/complex.jank"
  let _ ← timedEval "src/collision_run.jank"
  let _ ← timedEval "src/macro_run.jank"
  let _ ← timedEval "src/unsupported_run.jank"
  let _ ← timedEval "src/names_run.jank"
  let _ ← timedEval "src/analyzer_run.jank"
  let _ ← timedEval "src/int32_run.jank"
  let _ ← timedEval "src/effect_run.jank"
  let _ ← timedEval "src/effect_boundary_run.jank"
  let _ ← timedEval "src/stateful_boundary_run.jank"
  let _ ← timedEval "src/read_boundary_run.jank"
  let _ ← timedEval "src/bit_run.jank"
  let _ ← timedEval "src/cpp_builtin_run.jank"
  let _ ← timedEval "src/cpp_assign_run.jank"
  let _ ← timedEval "src/cpp_member_ir_run.jank"
  let _ ← timedEval "src/cpp_struct_run.jank"
  let _ ← timedEval "src/raw_cstruct_run.jank"
  let _ ← timedEval "src/raw_template_run.jank"
  let _ ← timedEval "src/raw_virtual_run.jank"
  let _ ← timedEval "src/raw_pointer_run.jank"
  let _ ← timedEval "src/raw_raii_run.jank"
  let _ ← timedEval "src/recursion_measure_run.jank"
  let _ ← timedEval "src/raft/cluster.jank"
  let _ ← timedEval "src/raft_smoke_run.jank"
  let _ ← timedEval "src/raft_runtime_smoke.jank"
  let _ ← timedEval "src/raft_tcp_smoke.jank"
  let _ ← timedEval "src/raft_client_run.jank"
  let _ ← timedEval "src/raft_chaos_run.jank"
  let _ ← timedEval "src/raft_auth_run.jank"
  let _ ← timedEval "src/raft_tls_smoke.jank"
  let _ ← timedEval "src/raft_linearizable_run.jank"
  let _ ← timedEval "src/raft_soak_run.jank"
  let _ ← timedEval "src/raft_durable_run.jank"
  let _ ← timedEval "src/dynamic_run.jank"
  let _ ← timedEval "src/raft/core.jank"
  let _ ← timedEval "src/raft/proof/proofs.jank"
  let _ ← timedEval "src/raft/proof/mutation_run.jank"
  let _ ← timedEval "src/raft_vote_run.jank"
  let _ ← timedEval "src/raft/server.jank"
  let _ ← timedEval "src/raft/proof/world.jank"
  let _ ← timedEval "src/raft/proof/server_safety.jank"
  let _ ← timedEval "src/raft/proof/server_proofs.jank"
  let _ ← timedEval "src/raft/proof/log_proofs.jank"
  let _ ← timedEval "src/raft/proof/log_safety.jank"
  let _ ← timedEval "src/raft/proof/crash.jank"
  let _ ← timedEval "src/raft/proof/crash_safety.jank"
  let _ ← timedEval "src/raft/proof/servers.jank"
  let _ ← timedEval "src/raft/proof/servers_safety.jank"
  let _ ← timedEval "src/raft/proof/entries_safety.jank"
  let _ ← timedEval "src/raft/proof/logmatch_safety.jank"
  let _ ← timedEval "src/raft/proof/commit_safety.jank"
  let _ ← timedEval "src/raft/proof/client_safety.jank"
  let _ ← timedEval "src/raft/proof/liveness.jank"
  let _ ← timedEval "src/raft/proof/catchup.jank"
  let _ ← timedEval "src/raft/proof/membership.jank"
  let _ ← timedEval "src/raft/proof/membership_safety.jank"
  let _ ← timedEval "src/raft/proof/membership_liveness.jank"
  let _ ← timedEval "src/raft/wal.jank"
  let _ ← timedEval "src/raft/proof/storage_safety.jank"
  let _ ← timedEval "src/raft/wire.jank"
  let _ ← timedEval "src/raft/proof/transport_safety.jank"
  let _ ← timedEval "src/raft/protocol.jank"
  let _ ← timedEval "src/raft/sm.jank"
  let _ ← timedEval "src/raft/proof/prod_features_safety.jank"
  let _ ← timedEval "src/jank2lean/env.jank"
  let _ ← timedEval "src/raft/proof/env_demo.jank"
  let _ ← timedEval "src/raft/codec.jank"
  let _ ← timedEval "src/raft/proof/codec_safety.jank"
  let _ ← timedEval "src/jank2lean/stdlib.jank"
  let _ ← timedEval "src/raft/fast.jank"
  let _ ← timedEval "src/raft/proof/perf_bounds.jank"
  let _ ← timedEval "src/raft_prod_soak.jank"
  let _ ← timedEval "src/cpp_alloc_run.jank"
  let _ ← timedEval "src/cpp_compound_run.jank"
  let _ ← timedEval "src/try_finally_run.jank"
  let _ ← timedEval "src/atom_boundary_run.jank"
  let _ ← timedEval "src/reset_boundary_run.jank"
  let _ ← timedEval "src/global_atom_run.jank"
  let _ ← timedEval "src/cpp_raw_run.jank"
  let _ ← timedEval "src/try_policy_run.jank"
  let _ ← timedEval "src/catch_ir_run.jank"
  let _ ← timedEval "src/throw_boundary_run.jank"
  let _ ← timedEval "src/try_boundary_run.jank"
  let _ ← timedEval "src/try_unwind_run.jank"
  let _ ← timedEval "src/try_catch_types_run.jank"
  let _ ← timedEval "src/try_control_run.jank"
  let _ ← timedEval "src/loop_measure_run.jank"
  let _ ← timedEval "src/try_top_boundary_run.jank"
  let _ ← timedEval "src/exception_result_run.jank"
  let _ ← timedEval "src/partial_loop_run.jank"
  let _ ← timedEval "src/int_width_run.jank"
  let _ ← timedEval "src/lean_kernel/real/fsdb/log.jank"
  let _ ← timedEval "src/lean_kernel/real/fsdb/store.jank"
  let _ ← timedEval "src/fsdb_run.jank"
  let _ ← timedEval "src/fsdb_store_run.jank"
  let _ ← timedEval "src/multi_run.jank"
  let _ ← timedEval "src/source_multi_run.jank"
  let _ ← timedEval "src/mutation_run.jank"
  let _ ← timedEval "src/elle_run.jank"
  let _ ← timedEval "src/ir_control_run.jank"
  let _ ← timedEval "src/collection_run.jank"
  let _ ← timedEval "src/soundness_run.jank"
  let _ ← timedEval "src/lemma_run.jank"
  let _ ← timedEval "src/api_run.jank"
  let _ ← timedEval "src/int_conformance_run.jank"
  let _ ← timedEval "src/inspect_run.jank"
  let _ ← timedEval "src/var_model_run.jank"
  let _ ← timedEval "src/atom_ref_run.jank"
  let _ ← timedEval "src/doseq_state_run.jank"
  let _ ← timedEval "src/kw_case_run.jank"
  let result ← timedEval "src/runtime_run.jank"
  let (hits, misses) ← diskCacheStats
  IO.println s!"[disk-cache] hits={hits} misses={misses}"
  IO.println s!"jank result: {result}"
