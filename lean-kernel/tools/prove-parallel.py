#!/usr/bin/env python3
"""Parallel proof manifest runner for lean-kernel.

Reads the exact file list from tools/manifest.txt (single source of truth shared
with JankProve.lean), partitions files into dependency-preserving shards
`(name, prefix, owned)`, runs them concurrently across `--jobs N` workers
sharing the atomic on-disk check cache, extracts only each shard's owned output
(zero duplicate labels), and checks every result against
tools/expected-status.txt.
"""
import argparse
import json
import os
import re
import subprocess
import sys
import time
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor, as_completed

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LEAN = os.environ.get("LEAN", "/Users/pfeodrippe/dev/lean4/build/release/stage1/bin/lean")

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
      "src/raft/proof/cpp_safety.jank"],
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
      "src/raft/durable.jank", "src/raft/storage.jank", "src/raft/tcp.jank",
      "src/raft/tls.jank", "src/raft/transport.jank", "src/raft/server.jank",
      "src/raft/cli.jank", "src/raft/proof/model.jank"],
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
      "src/raft/storage.jank", "src/raft/tcp.jank", "src/raft/tls.jank",
      "src/raft/transport.jank", "src/raft/metrics.jank", "src/raft/server.jank",
      "src/raft/client.jank", "src/raft/linearizable.jank", "src/raft/cli.jank"],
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
      "src/raft/storage.jank", "src/raft/tcp.jank", "src/raft/tls.jank",
      "src/raft/transport.jank", "src/raft/metrics.jank", "src/raft/server.jank",
      "src/raft/client.jank", "src/raft/cli.jank"],
     ["src/raft/proof/full_coverage_cli_safety.jank",
      "@run raft.proof.full-coverage-cli-safety"]),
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


def run_shard(name, prefix, owned, env):
    t0 = time.time()
    files = list(prefix) + list(owned) + [
        '@eval (println "[proved-vars]" (pr-str (jank2lean/proved-vars "raft.")))',
        '@eval (println "[audit-json]" (jank2lean/audit-export-json))',
    ]
    cmd = [LEAN, f"--load-dynlib={ROOT}/libjank_embed.dylib", "--run", "tools/JankTry.lean"] + files
    proc = subprocess.run(cmd, cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    dt = time.time() - t0
    owned_out = extract_owned_output(proc.stdout, owned[0]) if owned else proc.stdout
    return name, proc.returncode, dt, proc.stdout, owned_out


def write_audit_report(audit_by_name, prod_defs, proved_defs, cov_pct, min_gate):
    """Synthesize human-readable, proof-free lean-kernel/AUDIT_REPORT.md."""
    records = [audit_by_name[k] for k in sorted(audit_by_name.keys())]
    ok_recs = [r for r in records if r.get("status") == "ok"]
    err_recs = [r for r in records if r.get("status") == "error"]

    all_axioms = sorted({ax for r in ok_recs for ax in r.get("axioms", [])})
    all_cpp_models = sorted({c for r in ok_recs for c in r.get("cpp_models", [])})
    all_var_models = sorted({v for r in ok_recs for v in r.get("var_models", [])})
    raft_ok_recs = [r for r in ok_recs if r.get("ns", "").startswith("raft.")]
    raft_cpp_models = sorted({c for r in raft_ok_recs for c in r.get("cpp_models", [])})
    raft_var_models = sorted({v for r in raft_ok_recs for v in r.get("var_models", [])})
    native_thms = sorted(r["name"] for r in ok_recs if r.get("trust_native"))

    fn_to_thms = defaultdict(list)
    for r in ok_recs:
        for dep in r.get("prod_deps", []):
            fn_to_thms[dep].append(r["name"])

    lines = [
        "# jank2lean Human-Auditable Verification Report (`AUDIT_REPORT.md`)",
        "",
        "> Auto-generated by `tools/prove-parallel.py` directly from Lean 4 kernel-checked results.",
        "> **Proof-free by design:** shows every theorem statement, typed inputs, `l/given` preconditions,",
        "> conclusion, transitive real production functions exercised, and active assumptions/TCB —",
        "> without proof script noise — so humans can audit *what* is proved and *what* is trusted.",
        "",
        "## 1. Executive Summary & Trusted Computing Base (TCB)",
        "",
        "| Metric | Value |",
        "|---|---|",
        f"| Real production `raft.*` functions verified by Lean 4 | **{len(proved_defs)}/{len(prod_defs)} ({cov_pct:.1f}%)** (gate: `{min_gate:.1f}%`) |",
        f"| Uncovered production `raft.*` functions | **{len(prod_defs - proved_defs)}** |",
        f"| Named `defthm` theorems proved (`:ok`) | **{len(ok_recs)}** (`{len(raft_ok_recs)}` in `raft.*`) |",
        f"| Negative non-vacuity mutants confirmed failing (`:error`) | **{len(err_recs)}** |",
        f"| Lean axioms used across all `:ok` `defthm`s | `{', '.join(all_axioms) if all_axioms else 'none'}` |",
        f"| Active `l/defcpp-model` C++/OS syscall stubs in `raft.*` | **{len(raft_cpp_models)}** |",
        f"| Active `l/defmodel` var models in `raft.*` `defthm`s | **{len(raft_var_models)}** |",
        f"| Theorems opting into `{':trust #{:native}'}` | `{', '.join(native_thms) if native_thms else 'none'}` |",
        "",
        "### Active `l/defcpp-model` C++/OS Syscall Boundary Stubs (`raft.*`)",
        "",
    ]
    if raft_cpp_models:
        for c in raft_cpp_models:
            lines.append(f"- `{c}`")
    else:
        lines.append("- None")
    lines.append("")
    lines.append("### Active `l/defmodel` Var Models (`raft.*`)")
    lines.append("")
    if raft_var_models:
        for v in raft_var_models:
            lines.append(f"- `{v}`")
    else:
        lines.append("- None")

    lines.extend([
        "",
        "## 2. Production Raft Function Coverage Matrix (`src/raft/*.jank`)",
        "",
        "Every top-level `defn`/`defn-` across `src/raft/*.jank` and the Lean-proved `:ok` theorems that transitively exercise it:",
        "",
    ])
    by_mod = defaultdict(list)
    for fn in sorted(prod_defs):
        mod = fn.split("/", 1)[0]
        by_mod[mod].append(fn)
    for mod in sorted(by_mod.keys()):
        fns = by_mod[mod]
        cov_mod = sum(1 for f in fns if f in proved_defs)
        lines.append(f"### `{mod}` ({cov_mod}/{len(fns)} verified)")
        lines.append("")
        lines.append("| Function | Status | Proving `defthm`s (transitive) |")
        lines.append("|---|---|---|")
        for fn in fns:
            st = "VERIFIED" if fn in proved_defs else "UNCOVERED"
            thms = sorted(set(fn_to_thms.get(fn, [])))
            if thms:
                shown = ", ".join(f"`{t.split('/', 1)[-1]}`" for t in thms[:4])
                if len(thms) > 4:
                    shown += f" (+{len(thms) - 4} more)"
            elif fn in proved_defs:
                shown = "_verified via `l/prove!` suite_"
            else:
                shown = "_none_"
            lines.append(f"| `{fn}` | {st} | {shown} |")
        lines.append("")

    lines.extend([
        "## 3. Proof-Free Theorem Catalog (Grouped by Namespace)",
        "",
        "Each entry lists the theorem's docstring, typed inputs, `l/given` preconditions, conclusion,",
        "real production functions transitively exercised, and active assumptions/axioms (zero proof tactics).",
        "",
    ])
    by_ns = defaultdict(list)
    for r in ok_recs:
        by_ns[r.get("ns", "unknown")].append(r)
    for ns in sorted(by_ns.keys()):
        ns_recs = by_ns[ns]
        lines.append(f"### Namespace `{ns}` ({len(ns_recs)} proved)")
        lines.append("")
        for r in ns_recs:
            short = r["name"].split("/", 1)[-1]
            lines.append(f"#### `{short}` (`:ok`, {r.get('elapsed_ms', 0)}ms)")
            doc = (r.get("doc") or "").strip()
            if doc:
                first_line = " ".join(line.strip() for line in doc.splitlines())
                lines.append(f"> {first_line}")
                lines.append("")
            ins = r.get("inputs", "[]")
            givs = r.get("givens", "[]")
            concl = r.get("conclusion", "")
            if ins and ins != "[]":
                lines.append(f"- **Inputs:** `{ins}`")
            if givs and givs != "[]":
                lines.append(f"- **Preconditions (`l/given`):** `{givs}`")
            lines.append(f"- **Conclusion:** `{concl}`")
            pdeps = r.get("prod_deps", [])
            if pdeps:
                shown_deps = ", ".join(f"`{d}`" for d in pdeps[:12])
                if len(pdeps) > 12:
                    shown_deps += f" _(+{len(pdeps) - 12} more real fns)_"
                lines.append(f"- **Real production functions ({len(pdeps)}):** {shown_deps}")
            axs = r.get("axioms", [])
            lines.append(f"- **Axioms:** `{', '.join(axs) if axs else 'none'}`")
            cmods = r.get("cpp_models", [])
            if cmods:
                lines.append(f"- **C++/OS stubs (`defcpp-model`, {len(cmods)}):** {', '.join(f'`{c}`' for c in cmods[:8])}{' ...' if len(cmods) > 8 else ''}")
            vmods = r.get("var_models", [])
            if vmods:
                lines.append(f"- **Var models (`defmodel`):** {', '.join(f'`{v}`' for v in vmods)}")
            lines.append("")

    lines.extend([
        "## 4. Negative Non-Vacuity Mutants Catalog",
        "",
        "Every mutant below intentionally injects a bug (or asserts an impossible property) and is confirmed",
        "to FAIL Lean kernel verification (`:error`), proving our invariants are non-vacuous:",
        "",
        "| Mutant Theorem | Namespace | Description |",
        "|---|---|---|",
    ])
    for r in err_recs:
        doc = " ".join((r.get("doc") or "").strip().splitlines()).replace("|", "\\|")
        lines.append(f"| `{r['name']}` | `{r.get('ns', '')}` | {doc} |")
    lines.append("")

    report_path = os.path.join(ROOT, "AUDIT_REPORT.md")
    with open(report_path, "w") as rf:
        rf.write("\n".join(lines))
    return report_path, len(ok_recs), len(err_recs)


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
    env["LEAN_PATH"] = ROOT
    if args.no_cache:
        env["JANK2LEAN_NO_DISK_CACHE"] = "1"

    t0 = time.time()
    results = {}
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        futs = {pool.submit(run_shard, name, pre, ow, env): name for name, pre, ow in shards}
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

    prod_defs = count_prod_raft_defs()
    proved_defs = proved_raft & prod_defs
    uncovered_defs = sorted(prod_defs - proved_defs)
    cov_pct = (100.0 * len(proved_defs) / len(prod_defs)) if prod_defs else 0.0
    cov_fail = cov_pct < args.min_raft_coverage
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
    subprocess.run(["bash", "-c", "rm -rf /tmp/raft-smoke-* /tmp/raft-durable-* /tmp/raft-tls-* /tmp/raft-tcp-* /tmp/raft-soak-* /tmp/raft-prod-soak-* /tmp/raft-chaos-* /tmp/raft-auth-* /tmp/raft-client-* /tmp/raft-lin-* /tmp/raft-runtime-* /tmp/raft-bench-* /tmp/raft-server-*.edn /tmp/raft-wal-fault-*"], check=False)
    sys.exit(1 if (any_fail or cov_fail or chk.returncode != 0) else 0)


if __name__ == "__main__":
    main()
