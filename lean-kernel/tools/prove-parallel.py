#!/usr/bin/env python3
"""Parallel proof manifest runner for lean-kernel.

Reads the exact file list from tools/manifest.txt (single source of truth shared
with jank2lean.main), partitions files into dependency-preserving shards
`(name, prefix, owned)`, runs them concurrently across `--jobs N` workers
sharing the atomic on-disk check cache, extracts only each shard's owned output
(zero duplicate labels), and checks every result against
tools/expected-status.txt.
"""
import argparse
import json
import os
import re
import shlex
import subprocess
import sys
import time
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor, as_completed
from generate_audit_report import write_audit_report

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# Explicit Raft proof shards: (name, prefix_prereqs, owned_files).
# Prefix prereqs are evaluated so jank2lean has every transitive source file
# registered; their stdout lines are discarded so every check is reported once.
RAFT_SHARDS = [
    ("raft-dyn-liveness",
     ["src/raft/cluster.jank", "src/raft/core.jank", "src/raft/server.jank",
      "src/raft/proof/world.jank", "src/raft/proof/crash.jank",
      "src/raft/proof/crash_safety.jank",
      "src/raft/proof/servers.jank", "src/raft/proof/servers_safety.jank",
      "src/raft/proof/entries_safety.jank", "src/raft/proof/logmatch_safety.jank",
      "src/raft/proof/commit_safety.jank", "src/raft/proof/liveness.jank",
      "src/raft/proof/membership.jank", "src/raft/proof/membership_safety.jank"],
     ["src/raft/proof/membership_liveness.jank", "@run raft.proof.membership-liveness"]),
    ("raft-dyn-safety",
     ["src/raft/cluster.jank", "src/raft/core.jank", "src/raft/server.jank",
      "src/raft/proof/world.jank", "src/raft/proof/crash.jank",
      "src/raft/proof/crash_safety.jank",
      "src/raft/proof/servers.jank", "src/raft/proof/servers_safety.jank",
      "src/raft/proof/entries_safety.jank", "src/raft/proof/logmatch_safety.jank",
      "src/raft/proof/commit_safety.jank"],
     ["src/raft/proof/membership.jank", "src/raft/proof/membership_safety.jank",
      "@run raft.proof.membership", "@run raft.proof.membership-safety"]),
    ("raft-liveness",
     ["src/raft/cluster.jank", "src/raft/core.jank", "src/raft/server.jank",
      "src/raft/proof/world.jank", "src/raft/proof/crash.jank",
      "src/raft/proof/crash_safety.jank",
      "src/raft/proof/servers.jank", "src/raft/proof/servers_safety.jank",
      "src/raft/proof/entries_safety.jank", "src/raft/proof/logmatch_safety.jank",
      "src/raft/proof/commit_safety.jank"],
     ["src/raft/proof/liveness.jank", "@run raft.proof.liveness"]),
    ("raft-commit-client",
     ["src/raft/cluster.jank", "src/raft/core.jank", "src/raft/server.jank",
      "src/raft/proof/world.jank", "src/raft/proof/crash.jank",
      "src/raft/proof/crash_safety.jank",
      "src/raft/proof/servers.jank", "src/raft/proof/servers_safety.jank",
      "src/raft/proof/entries_safety.jank", "src/raft/proof/logmatch_safety.jank"],
     ["src/raft/proof/commit_safety.jank", "src/raft/proof/client_safety.jank",
      "src/raft/proof/commit_client_run.jank"]),
    ("raft-logmatch",
     ["src/raft/cluster.jank", "src/raft/core.jank", "src/raft/server.jank",
      "src/raft/proof/world.jank", "src/raft/proof/crash.jank",
      "src/raft/proof/crash_safety.jank"],
     ["src/raft/proof/servers.jank", "src/raft/proof/servers_safety.jank",
      "src/raft/proof/entries_safety.jank", "src/raft/proof/logmatch_safety.jank",
      "src/raft/proof/catchup.jank", "src/raft/proof/logmatch_run.jank"]),
    ("raft-proofs",
     ["src/raft/cluster.jank", "src/raft/core.jank"],
     ["src/raft/proof/proofs.jank", "src/raft/proof/proofs_run.jank",
      "src/raft/proof/mutation_run.jank", "src/raft_vote_run.jank"]),
    ("raft-crash",
     ["src/raft/cluster.jank", "src/raft/core.jank", "src/raft/server.jank"],
     ["src/raft/proof/world.jank", "src/raft/proof/server_safety.jank",
      "src/raft/proof/server_proofs.jank", "src/raft/proof/log_proofs.jank",
      "src/raft/proof/log_safety.jank", "src/raft/proof/crash.jank",
      "src/raft/proof/crash_safety.jank", "src/raft/proof/crash_run.jank"]),
    ("raft-prod-stack",
     ["src/raft/cluster.jank", "src/raft/core.jank", "src/raft/server.jank"],
     ["src/raft/wal.jank", "src/raft/proof/storage_safety.jank",
      "src/raft/wire.jank", "src/raft/proof/transport_safety.jank",
      "src/raft/protocol.jank", "src/raft/sm.jank", "src/raft/proof/prod_features_safety.jank",
      "src/jank2lean/env.jank", "src/raft/proof/env_demo.jank",
      "src/raft/codec.jank", "src/raft/proof/codec_safety.jank",
      "src/jank2lean/stdlib.jank", "src/raft/fast.jank", "src/raft/proof/perf_bounds.jank",
      "src/raft/ops.jank", "src/raft/proof/ops_safety.jank",
      "src/raft/proof/fairness_liveness.jank", "src/raft/proof/prod_stack_run.jank",
      "src/raft/bin.jank", "src/raft/tcp.jank", "src/raft/durable.jank", "src/raft/tls.jank",
      "src/raft/proof/cpp_safety.jank", "@run raft.proof.cpp-safety",
      "src/raft/transport.jank",
      "src/raft/proof/server_ext_safety.jank", "@run raft.proof.server-ext-safety"]),
    ("raft-aux-diff",
     ["src/raft/core.jank", "src/raft/cluster.jank", "src/raft/server.jank",
      "src/raft/codec.jank", "src/raft/wal.jank", "src/raft/wire.jank",
      "src/raft/ops.jank", "src/raft/protocol.jank", "src/raft/sm.jank",
      "src/raft/fast.jank", "src/raft/bin.jank", "src/raft/durable.jank",
      "src/raft/tcp.jank", "src/raft/tls.jank", "src/raft/transport.jank",
      "src/raft/proof/model.jank",
      "src/raft/proof/codec_safety.jank", "src/raft/proof/storage_safety.jank",
      "src/raft/proof/transport_safety.jank",
      "src/raft/proof/ops_safety.jank", "src/raft/proof/prod_features_safety.jank",
      "src/raft/proof/perf_bounds.jank", "src/raft/proof/server_ext_safety.jank",
      "src/raft/proof/cpp_safety.jank",
      "src/raft/disk_store.jank", "src/raft/rpc.jank",
      "src/raft/reactor.jank", "src/raft/http_obs.jank"],
     ["src/raft/linearizable.jank", "src/raft/metrics.jank",
      "src/raft/storage.jank", "src/raft/cli.jank", "src/raft/client.jank",
      "src/raft/proof/aux_safety.jank", "@run raft.proof.aux-safety",
      "src/raft/proof/diff_conformance_run.jank"]),
    ("raft-whole-system",
     ["src/raft/cluster.jank", "src/raft/core.jank", "src/raft/server.jank",
      "src/raft/wal.jank", "src/raft/wire.jank", "src/raft/protocol.jank",
      "src/raft/ops.jank", "src/raft/sm.jank",
      "src/raft/proof/world.jank", "src/raft/proof/crash.jank",
      "src/raft/proof/crash_safety.jank", "src/raft/proof/servers.jank",
      "src/raft/proof/servers_safety.jank", "src/raft/proof/entries_safety.jank",
      "src/raft/proof/logmatch_safety.jank", "src/raft/proof/commit_safety.jank",
      "src/raft/proof/membership.jank", "src/raft/proof/membership_safety.jank",
      "src/raft/proof/storage_safety.jank", "src/raft/proof/transport_safety.jank",
      "src/raft/proof/prod_features_safety.jank", "src/raft/proof/ops_safety.jank"],
     ["src/raft/proof/system_safety.jank", "@run raft.proof.system-safety"]),
    ("raft-imperative-stack",
     ["src/raft/core.jank", "src/raft/wal.jank", "src/raft/wire.jank",
      "src/raft/protocol.jank", "src/raft/ops.jank", "src/raft/sm.jank",
      "src/raft/cluster.jank", "src/raft/metrics.jank", "src/raft/bin.jank",
      "src/raft/durable.jank", "src/raft/storage.jank", "src/raft/disk_store.jank",
      "src/raft/tcp.jank", "src/raft/tls.jank", "src/raft/transport.jank",
      "src/raft/server.jank", "src/raft/rpc.jank", "src/raft/reactor.jank",
      "src/raft/http_obs.jank", "src/raft/cli.jank", "src/raft/proof/model.jank"],
     ["src/raft/proof/imperative_stack_safety.jank",
      "@run raft.proof.imperative-stack-safety"]),
    ("raft-refinement",
     ["src/raft/core.jank", "src/raft/cluster.jank", "src/raft/codec.jank",
      "src/raft/wal.jank", "src/raft/wire.jank", "src/raft/protocol.jank",
      "src/raft/ops.jank", "src/raft/sm.jank", "src/raft/bin.jank",
      "src/raft/durable.jank", "src/raft/storage.jank", "src/raft/tcp.jank",
      "src/raft/tls.jank", "src/raft/transport.jank", "src/raft/metrics.jank",
      "src/raft/server.jank", "src/raft/client.jank", "src/raft/linearizable.jank",
      "src/raft/proof/model.jank", "src/raft/proof/world.jank",
      "src/raft/proof/crash.jank", "src/raft/proof/crash_safety.jank",
      "src/raft/proof/servers.jank", "src/raft/proof/servers_safety.jank",
      "src/raft/proof/entries_safety.jank", "src/raft/proof/logmatch_safety.jank",
      "src/raft/proof/commit_safety.jank", "src/raft/proof/membership.jank",
      "src/raft/proof/membership_safety.jank", "src/raft/proof/storage_safety.jank",
      "src/raft/proof/transport_safety.jank", "src/raft/proof/codec_safety.jank",
      "src/raft/proof/prod_features_safety.jank", "src/raft/proof/ops_safety.jank",
      "src/raft/proof/system_safety.jank"],
     ["src/raft/proof/refinement_safety.jank",
      "@run raft.proof.refinement-safety"]),
    ("raft-full-coverage",
     ["src/raft/core.jank", "src/raft/cluster.jank", "src/raft/wal.jank",
      "src/raft/wire.jank", "src/raft/protocol.jank", "src/raft/ops.jank",
      "src/raft/sm.jank", "src/raft/bin.jank", "src/raft/durable.jank",
      "src/raft/storage.jank", "src/raft/disk_store.jank", "src/raft/tcp.jank",
      "src/raft/tls.jank", "src/raft/transport.jank", "src/raft/metrics.jank",
      "src/raft/server.jank", "src/raft/rpc.jank", "src/raft/reactor.jank",
      "src/raft/http_obs.jank", "src/raft/client.jank", "src/raft/linearizable.jank",
      "src/raft/cli.jank"],
     ["src/raft/proof/full_coverage_safety.jank",
      "@run raft.proof.full-coverage-safety"]),
    ("raft-full-coverage-stack",
     ["src/raft/core.jank", "src/raft/cluster.jank", "src/raft/wal.jank",
      "src/raft/wire.jank", "src/raft/protocol.jank", "src/raft/ops.jank",
      "src/raft/sm.jank", "src/raft/bin.jank", "src/raft/durable.jank",
      "src/raft/storage.jank", "src/raft/tcp.jank", "src/raft/tls.jank",
      "src/raft/transport.jank", "src/raft/metrics.jank"],
     ["src/raft/proof/full_coverage_stack_safety.jank",
      "@run raft.proof.full-coverage-stack-safety"]),
    ("raft-full-coverage-node",
     ["src/raft/core.jank", "src/raft/cluster.jank", "src/raft/wal.jank",
      "src/raft/wire.jank", "src/raft/protocol.jank", "src/raft/ops.jank",
      "src/raft/sm.jank", "src/raft/bin.jank", "src/raft/durable.jank",
      "src/raft/storage.jank", "src/raft/tcp.jank", "src/raft/tls.jank",
      "src/raft/transport.jank", "src/raft/metrics.jank", "src/raft/server.jank",
      "src/raft/client.jank"],
     ["src/raft/proof/full_coverage_node_safety.jank",
      "@run raft.proof.full-coverage-node-safety"]),
    ("raft-full-coverage-cli",
     ["src/raft/core.jank", "src/raft/cluster.jank", "src/raft/wal.jank",
      "src/raft/wire.jank", "src/raft/protocol.jank", "src/raft/ops.jank",
      "src/raft/sm.jank", "src/raft/bin.jank", "src/raft/durable.jank",
      "src/raft/storage.jank", "src/raft/disk_store.jank",
      "src/raft/tcp.jank", "src/raft/tls.jank",
      "src/raft/transport.jank", "src/raft/metrics.jank", "src/raft/server.jank",
      "src/raft/rpc.jank", "src/raft/reactor.jank", "src/raft/http_obs.jank",
      "src/raft/client.jank", "src/raft/cli.jank"],
     ["src/raft/proof/full_coverage_cli_safety.jank",
      "@run raft.proof.full-coverage-cli-safety"]),
    ("raft-consensus-safety",
     ["src/raft/core.jank", "src/raft/cluster.jank", "src/raft/wal.jank",
      "src/raft/protocol.jank", "src/raft/ops.jank", "src/raft/sm.jank",
      "src/jank2lean/env.jank", "src/raft/proof/model.jank",
      "src/raft/proof/storage_safety.jank", "src/raft/proof/prod_features_safety.jank",
      "src/raft/proof/env_demo.jank", "src/raft/proof/ops_safety.jank"],
     ["src/raft/proof/consensus_safety.jank",
      "@run raft.proof.consensus-safety"]),
    ("raft-prod-storage",
     ["src/raft/core.jank", "src/raft/bin.jank", "src/raft/wal.jank",
      "src/raft/durable.jank"],
     ["src/raft/disk_store.jank",
      "src/raft/proof/prod_storage_safety.jank",
      "@run raft.proof.prod-storage-safety"]),
    ("raft-prod-rpc",
     ["src/raft/core.jank", "src/raft/bin.jank", "src/raft/wire.jank",
      "src/raft/wal.jank", "src/raft/durable.jank", "src/raft/storage.jank",
      "src/raft/tcp.jank", "src/raft/tls.jank", "src/raft/sm.jank",
      "src/raft/cluster.jank", "src/raft/protocol.jank", "src/raft/ops.jank",
      "src/raft/metrics.jank", "src/raft/transport.jank", "src/raft/server.jank"],
     ["src/raft/rpc.jank",
      "src/raft/proof/prod_rpc_safety.jank",
      "@run raft.proof.prod-rpc-safety"]),
    ("raft-prod-ops-net",
     ["src/raft/core.jank", "src/raft/bin.jank", "src/raft/wire.jank",
      "src/raft/wal.jank", "src/raft/durable.jank", "src/raft/storage.jank",
      "src/raft/tcp.jank", "src/raft/tls.jank", "src/raft/sm.jank",
      "src/raft/cluster.jank", "src/raft/protocol.jank", "src/raft/ops.jank",
      "src/raft/metrics.jank", "src/raft/transport.jank", "src/raft/server.jank"],
     ["src/raft/reactor.jank",
      "src/raft/http_obs.jank",
      "src/raft/proof/prod_ops_net_safety.jank",
      "@run raft.proof.prod-ops-net-safety"]),
    ("jank-lang",
     [],
     ["src/jank_lang_safety.jank", "@run jank-lang-safety"]),
    ("plan-tracks",
     ["src/raft/core.jank", "src/raft/proof/model.jank"],
     ["src/maybe_option_run.jank", "src/track_f_run.jank",
      "src/jank2lean/ir.jank", "src/deep_semantics_run.jank",
      "src/d3_models_run.jank"]),
    ("diff-corpus",
     ["src/raft/core.jank", "src/raft/cluster.jank", "src/raft/proof/model.jank",
      "src/lean_kernel/real/fsdb/log.jank"],
     ["src/diff_corpus_run.jank"]),
    ("lower-level",
     ["src/raft/core.jank", "src/raft/bin.jank", "src/raft/tcp.jank",
      "src/raft/durable.jank", "src/raft/tls.jank", "src/raft/proof/cpp_safety.jank"],
     ["src/jank2lean/llvm_ir.jank", "src/llvm_validation_run.jank", "@run llvm-validation-run",
      "src/jank2lean/mem.jank", "src/mem_safety_run.jank", "@run mem-safety-run",
      "src/jank2lean/isa.jank", "src/isa_kernel_run.jank", "@run isa-kernel-run"]),
    ("section30-lower-tcb",
     ["src/raft/core.jank", "src/raft/bin.jank", "src/raft/tcp.jank",
      "src/raft/durable.jank", "src/raft/tls.jank", "src/raft/proof/cpp_safety.jank",
      "src/jank2lean/llvm_ir.jank", "src/llvm_validation_run.jank",
      "src/jank2lean/mem.jank"],
     ["src/jank2lean/bin_ingest.jank", "src/binary_ingest_run.jank", "@run binary-ingest-run",
      "src/jank2lean/isa_full.jank", "src/isa_full_run.jank", "@run isa-full-run",
      "src/jank2lean/d2_cert.jank", "src/d2_cert_run.jank", "@run d2-cert-run"]),
    ("raft-d2-certs",
     ["src/raft/core.jank", "src/raft/cluster.jank", "src/raft/wal.jank",
      "src/raft/wire.jank", "src/raft/protocol.jank", "src/raft/ops.jank",
      "src/raft/sm.jank", "src/raft/bin.jank", "src/raft/durable.jank",
      "src/raft/storage.jank", "src/raft/disk_store.jank", "src/raft/tcp.jank",
      "src/raft/tls.jank", "src/raft/transport.jank", "src/raft/metrics.jank",
      "src/raft/server.jank", "src/raft/rpc.jank", "src/raft/reactor.jank",
      "src/raft/http_obs.jank", "src/raft/client.jank", "src/raft/cli.jank",
      "src/jank2lean/d2_cert.jank"],
     ["src/raft/proof/d2_raft_certs.jank", "@run raft.proof.d2-raft-certs"]),
]


def parse_manifest():
    with open(os.path.join(ROOT, "tools", "manifest.txt")) as f:
        lines = f.readlines()
    boot = {"src/jank2lean/runtime.jank", "src/jank2lean/host.jank", "src/jank2lean.jank"}
    out = []
    for raw in lines:
        p = raw.strip()
        if p and not p.startswith("#") and p not in boot:
            out.append(p)
    return out


def extract_owned_output(raw, first_owned):
    marker = f"jank_eval_file_c {first_owned}"
    idx = raw.find(marker)
    if idx < 0:
        return raw
    return raw[idx:]


def jank_command():
    """The jank command `lein run` makes of project.clj, up to the program's
    arguments. Asked for once: this also builds what the project needs, which
    shards starting at the same time would do over each other."""
    out = subprocess.run(["lein", "run", "-v", "-m", "jank2lean.main", "--"], cwd=ROOT,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    for line in out.stdout.splitlines():
        if line.startswith("> jank "):
            words = shlex.split(line[2:])
            return words[:words.index("--") + 1]
    sys.exit("prove-parallel: lein run didn't start jank:\n" + out.stdout)


def run_shard(command, name, prefix, owned, env):
    t0 = time.time()
    files = list(prefix) + list(owned) + [
        '@eval (println "[proved-vars]" (pr-str (jank2lean/proved-vars "raft.")))',
        '@eval (println "[audit-json]" (jank2lean/audit-export-json))',
    ]
    proc = subprocess.run(command + files, cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    dt = time.time() - t0
    owned_out = extract_owned_output(proc.stdout, owned[0]) if owned else proc.stdout
    return name, proc.returncode, dt, proc.stdout, owned_out


def count_prod_raft_defs():
    """Count all top-level defn/defn- definitions across src/raft/*.jank."""
    raft_dir = os.path.join(ROOT, "src", "raft")
    defs = set()
    for fname in sorted(os.listdir(raft_dir)):
        if not fname.endswith(".jank"):
            continue
        with open(os.path.join(raft_dir, fname)) as f:
            src = f.read()
        ns_m = re.search(r"\(ns\s+([^\s\)]+)", src)
        if not ns_m:
            continue
        ns = ns_m.group(1)
        for m in re.finditer(r"^\(defn-?\s+([^\s\[\(]+)", src, re.M):
            defs.add(f"{ns}/{m.group(1)}")
    return defs


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--jobs", type=int, default=6)
    ap.add_argument("--no-cache", action="store_true")
    ap.add_argument("--only", help="run only these shards (comma separated), and check nothing")
    ap.add_argument("--min-raft-coverage", type=float, default=100.0)
    args = ap.parse_args()

    manifest = parse_manifest()
    manifest_set = set(manifest)

    covered = {"src/raft/cluster.jank", "src/raft/core.jank", "src/raft/server.jank"}
    shards = []

    for name, prefix, owned in RAFT_SHARDS:
        ow = [f for f in owned if f in manifest_set]
        if ow:
            shards.append((name, prefix, ow))
            covered.update(ow)

    # Keep localhost-port TCP/TLS/soak/bench/runtime tests sequential in one shard.
    net_smokes = [f for f in manifest if f not in covered and f.startswith("src/raft_")]
    if net_smokes:
        shards.append(("raft-runtime", [], net_smokes))
        covered.update(net_smokes)

    rest = [f for f in manifest if f not in covered]
    fsdb_group = [f for f in rest if "fsdb" in f or "elle" in f]
    if fsdb_group:
        shards.append(("fsdb-elle", [], fsdb_group))
        covered.update(fsdb_group)

    other = [f for f in manifest if f not in covered]
    # Keep simple/medium/complex as prefix for the second half so cross-file tests resolve cleanly.
    base_core = [f for f in ["src/lean_kernel/simple.jank", "src/lean_kernel/medium.jank", "src/lean_kernel/complex.jank"] if f in other]
    tail_core = [f for f in other if f not in set(base_core)]
    mid = len(tail_core) // 2
    shards.append(("core-a", [], base_core + tail_core[:mid]))
    if tail_core[mid:]:
        shards.append(("core-b", base_core, tail_core[mid:]))

    env = os.environ.copy()
    if args.no_cache:
        env["JANK2LEAN_NO_DISK_CACHE"] = "1"

    if args.only:
        shards = [s for s in shards if s[0] in args.only.split(",")]
    command = jank_command()

    t0 = time.time()
    results = {}
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        futs = {pool.submit(run_shard, command, name, pre, ow, env): name for name, pre, ow in shards}
        for fut in as_completed(futs):
            name, rc, dt, full_out, owned_out = fut.result()
            results[name] = (rc, dt, full_out, owned_out)
            print(f"[shard {name}] exit={rc} seconds={dt:.1f}", flush=True)

    wall = time.time() - t0
    os.makedirs(os.path.join(ROOT, "target"), exist_ok=True)
    log_path = os.path.join(ROOT, "target", "jankprove-parallel.log")
    total_hits = 0
    total_misses = 0
    proved_raft = set()
    audit_by_name = {}
    any_fail = False
    with open(log_path, "w") as out_f:
        for name, _, _ in shards:
            rc, dt, full_out, owned_out = results[name]
            if rc != 0:
                any_fail = True
            for m in re.finditer(r"\[disk-cache\] hits=(\d+) misses=(\d+)", full_out):
                total_hits += int(m.group(1))
                total_misses += int(m.group(2))
            for m in re.finditer(r"\[proved-vars\]\s+\[(.*?)\]", full_out):
                for tok in re.findall(r'"([^"]+)"', m.group(1)):
                    if not tok.startswith("raft.proof."):
                        proved_raft.add(tok)
            for m in re.finditer(r"\[audit-json\]\s+(\[.*\])", full_out):
                try:
                    for rec in json.loads(m.group(1)):
                        nm = rec.get("name")
                        if nm and (nm not in audit_by_name or rec.get("status") == "ok"):
                            audit_by_name[nm] = rec
                except Exception:
                    pass
            out_f.write(f"=== shard {name} (exit={rc}, {dt:.1f}s) ===\n")
            out_f.write(owned_out)
            out_f.write("\n")

    if args.only:
        print(f"[log] {os.path.relpath(log_path, ROOT)}")
        sys.exit(1 if any_fail else 0)

    prod_defs = count_prod_raft_defs()
    proved_defs = proved_raft & prod_defs
    uncovered_defs = sorted(prod_defs - proved_defs)
    cov_pct = (100.0 * len(proved_defs) / len(prod_defs)) if prod_defs else 0.0
    cov_fail = cov_pct < args.min_raft_coverage
    audit_data_path = os.path.join(ROOT, "target", "audit-data.json")
    with open(audit_data_path, "w") as adf:
        json.dump({
            "audit_by_name": audit_by_name,
            "prod_defs": sorted(prod_defs),
            "proved_defs": sorted(proved_defs),
            "cov_pct": cov_pct,
            "min_gate": args.min_raft_coverage,
        }, adf, indent=2)
    report_path, n_ok_audit, n_err_audit = write_audit_report(
        audit_by_name, prod_defs, proved_defs, cov_pct, args.min_raft_coverage
    )
    print(f"ParallelJankProve exit={1 if any_fail else 0} wall_seconds={wall:.1f} shards={len(shards)} jobs={args.jobs}")
    print(f"[disk-cache-sum] hits={total_hits} misses={total_misses}")
    print(f"[lean-coverage] raft_prod_fns={len(proved_defs)}/{len(prod_defs)} ({cov_pct:.1f}%) total_proved_raft_vars={len(proved_raft)} uncovered={len(uncovered_defs)} min_gate={args.min_raft_coverage:.1f}% status={'FAIL' if cov_fail else 'PASS'}")
    print(f"[audit-report] wrote {os.path.relpath(report_path, ROOT)} (proved_defthms={n_ok_audit}, mutants={n_err_audit})")

    chk = subprocess.run(
        [sys.executable, os.path.join(ROOT, "tools", "check_results.py"),
         log_path, os.path.join(ROOT, "tools", "expected-status.txt")],
        cwd=ROOT,
    )
    # Clean ephemeral Raft test directories under /tmp so repeated runs never leak disk.
    subprocess.run(["bash", "-c", "rm -rf /tmp/raft-smoke-* /tmp/raft-durable-* /tmp/raft-tls-* /tmp/raft-tcp-* /tmp/raft-soak-* /tmp/raft-prod-soak-* /tmp/raft-chaos-* /tmp/raft-auth-* /tmp/raft-client-* /tmp/raft-lin-* /tmp/raft-runtime-* /tmp/raft-bench-* /tmp/raft-server-*.edn /tmp/raft-wal-fault-* /tmp/raft-s31-*"], check=False)
    sys.exit(1 if (any_fail or cov_fail or chk.returncode != 0) else 0)


if __name__ == "__main__":
    main()
