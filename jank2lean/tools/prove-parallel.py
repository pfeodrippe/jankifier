#!/usr/bin/env python3
"""Prove a project's suite in parallel. Run in the project's folder.

tools/manifest.txt lists what to prove: files, `@check ns` (every theorem and search,
each saying itself what it expects), `@test ns` (its clojure.test suite), and `@eval form`.
tools/shards.json, if any:

  shards    [{name, needs, runs}]: entries proved together in one process, after the
            files they need. What needs print is left out, so a check counts once.
            Entries in no shard are dealt into a few more.
  coverage  {dir, prefix, program}: every function of the files in dir must be in some proof.
            `program` is the function that runs the program: the report says which it can call.
  clean     what the suite leaves in /tmp, as globs.

Shards share the on-disk cache in target/lean-cache.
"""
import argparse
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import time
from glob import glob
from concurrent.futures import ThreadPoolExecutor, as_completed
from generate_audit_report import write_audit_report

TOOLS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.getcwd()
# Into how many shards the entries that tools/shards.json doesn't name are dealt.
REST_SHARDS = 4


def parse_config():
    path = os.path.join(ROOT, "tools", "shards.json")
    if not os.path.exists(path):
        return {}
    with open(path) as f:
        return json.load(f)


def parse_manifest():
    with open(os.path.join(ROOT, "tools", "manifest.txt")) as f:
        lines = f.readlines()
    out = []
    for raw in lines:
        p = raw.strip()
        if p and not p.startswith("#"):
            out.append(p)
    return out


def extract_owned_output(raw, first_owned):
    marker = f"[file] {first_owned}"
    idx = raw.find(marker)
    if idx < 0:
        return raw
    return raw[idx:]


def jank_command():
    """The jank command `lein run` makes of project.clj, up to the program's
    arguments. Asked for once: this also builds what the project needs, which
    shards starting at the same time would do over each other."""
    cmd = ["lein", "run", "-v"]
    if os.environ.get("JANK_DISABLE_SANDBOX"):
        cmd.append("--disable-sandbox")
    cmd += ["-m", "jank2lean.main", "--"]
    out = subprocess.run(cmd, cwd=ROOT,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    for line in out.stdout.splitlines():
        if line.startswith("> jank "):
            words = shlex.split(line[2:])
            return words[:words.index("--") + 1]
    sys.exit("prove-parallel: lein run didn't start jank:\n" + out.stdout)


def run_shard(command, name, prefix, owned, vars_prefix, env, shard_timeout=1800):
    t0 = time.time()
    files = list(prefix) + list(owned) + [
        f'@eval (println "[proved-vars]" (pr-str (jank2lean/proved-vars "{vars_prefix}")))',
        '@eval (println "[audit-json]" (jank2lean/audit-export-json))',
    ]
    try:
        proc = subprocess.run(command + files, cwd=ROOT, env=env,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              text=True, timeout=shard_timeout)
        dt = time.time() - t0
        owned_out = extract_owned_output(proc.stdout, owned[0]) if owned else proc.stdout
        return name, proc.returncode, dt, proc.stdout, owned_out
    except subprocess.TimeoutExpired as exc:
        dt = time.time() - t0
        partial = exc.stdout or ""
        if isinstance(partial, bytes):
            partial = partial.decode("utf-8", errors="replace")
        msg = f"{partial}\njank error in shard {name}: TIMEOUT after {dt:.1f}s (limit={shard_timeout}s)\n"
        return name, 124, dt, msg, msg


def count_defs(folder):
    """Every top-level defn/defn- of the .jank files in `folder`."""
    directory = os.path.join(ROOT, folder)
    defs = set()
    for fname in sorted(os.listdir(directory)):
        if not fname.endswith(".jank"):
            continue
        with open(os.path.join(directory, fname)) as f:
            src = f.read()
        ns_m = re.search(r"\(ns\s+([^\s\)]+)", src)
        if not ns_m:
            continue
        ns = ns_m.group(1)
        for m in re.finditer(r"^\(defn-?\s+([^\s\[\(]+)", src, re.M):
            defs.add(f"{ns}/{m.group(1)}")
    return defs


def verify_log_self_checking(log_path, shard_results):
    """Judge a prove-all log directly from self-checking `@check` and `@test` lines
    (no tools/expected-status.txt needed)."""
    with open(log_path, errors="replace") as f:
        text = f.read()
    failures = []
    named = re.findall(r"^\[check\] (\S+) (\S+) (.*)$", text, re.M)
    for name, status, verdict in named:
        if verdict != "as expected":
            failures.append(f"UNEXPECTED {name}: {status}, {verdict}")
    tested = re.findall(r"^\[test\] (\S+) (\S+) (.*)$", text, re.M)
    for ns, status, summary in tested:
        if status != ":ok":
            failures.append(f"TEST_FAIL {ns}: {summary}")
    failures.extend(re.findall(r"^jank error in .*$", text, re.M))
    for name, (rc, _, full_out, _) in shard_results.items():
        if "jank result: done" not in full_out:
            failures.append(f"INCOMPLETE shard {name}: no `jank result: done` (rc={rc})")
    for fl in failures:
        print(fl)
    proved = sum(1 for _, s, _ in named if s == ":ok")
    tests_ok = sum(1 for _, s, _ in tested if s == ":ok")
    print(f"theorems={len(named)} proved={proved} test-suites={len(tested)} tests-ok={tests_ok} unexpected={len(failures)}")
    return 1 if failures else 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--jobs", type=int, default=6)
    ap.add_argument("--no-cache", action="store_true")
    ap.add_argument("--min-coverage", type=float, default=100.0)
    ap.add_argument("--shard-timeout", type=int, default=1800,
                    help="Per-shard timeout in seconds (default 1800s, with room for slow CI machines; kills hung shards cleanly).")
    args = ap.parse_args()

    manifest = parse_manifest()
    manifest_set = set(manifest)

    config = parse_config()
    shards = [(s["name"], s["needs"], s["runs"]) for s in config.get("shards", [])]
    covered = {f for s in shards for f in s[2]}
    unknown = sorted(covered - manifest_set)
    if unknown:
        sys.exit("tools/shards.json has what tools/manifest.txt hasn't: " + ", ".join(unknown))
    rest = [f for f in manifest if f not in covered]
    # Groups of neighbours: a file may use the ones before it, and what is run after a file
    # (`@check`, `@eval`) needs it.
    size = max(1, -(-len(rest) // REST_SHARDS))
    groups = [[]]
    for entry in rest:
        if len(groups[-1]) >= size and not entry.startswith("@"):
            groups.append([])
        groups[-1].append(entry)
    for k, group in enumerate(groups):
        if group:
            shards.append((f"rest-{k + 1}", [], group))
    coverage = config.get("coverage")
    program = coverage.get("program") if coverage else None
    if program:
        shards.append(("program", [], [f"@eval (println \"[program]\" (pr-str (jank2lean/reached-from '{program})))"]))

    env = os.environ.copy()
    env["JANK2LEAN_ALLOW_CLI_CHECK"] = "1"
    if args.no_cache:
        env["JANK2LEAN_NO_DISK_CACHE"] = "1"

    command = jank_command()

    t0 = time.time()
    results = {}
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        futs = {pool.submit(run_shard, command, name, pre, ow, coverage["prefix"] if coverage else "", env, args.shard_timeout): name for name, pre, ow in shards}
        for fut in as_completed(futs):
            name, rc, dt, full_out, owned_out = fut.result()
            results[name] = (rc, dt, full_out, owned_out)
            print(f"[shard {name}] exit={rc} seconds={dt:.1f}", flush=True)
            if rc != 0:
                lines = full_out.splitlines()
                fail_blocks = []
                i = 0
                while i < len(lines):
                    if (lines[i].startswith("FAIL in ")
                        or lines[i].startswith("ERROR in ")
                        or "JIT session error" in lines[i]
                        or lines[i].startswith("jank error ")
                        or ":error but expected" in lines[i]):
                        j = i + 1
                        while j < len(lines) and (j - i) < 120:
                            if lines[j].lstrip().startswith("actual:"):
                                j += 1
                                break
                            if (lines[j].startswith("[check] ")
                                or lines[j].startswith("[file] ")
                                or lines[j].startswith("[jank-time] ")):
                                break
                            j += 1
                        fail_blocks.extend(lines[i:j])
                        fail_blocks.append("---")
                        i = j
                    else:
                        i += 1
                if fail_blocks:
                    print(f"--- [shard {name}] failures (exit={rc}) ---", flush=True)
                    for line in fail_blocks[:200]:
                        print(f"  {line}", flush=True)
                    print(f"--- end [shard {name}] failures ---", flush=True)
                tail = lines[-40:]
                print(f"--- [shard {name}] tail (exit={rc}) ---", flush=True)
                for line in tail:
                    print(f"  {line}", flush=True)
                print(f"--- end [shard {name}] tail ---", flush=True)

    wall = time.time() - t0
    os.makedirs(os.path.join(ROOT, "target"), exist_ok=True)
    log_path = os.path.join(ROOT, "target", "jankprove-parallel.log")
    total_hits = 0
    total_misses = 0
    proved_vars = set()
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
                    proved_vars.add(tok)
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

    print(f"[disk-cache-sum] hits={total_hits} misses={total_misses}")
    cov_fail = False
    if coverage:
        defs = count_defs(coverage["dir"])
        proved_defs = proved_vars & defs
        program_defs = {tok for m in re.finditer(r"\[program\]\s+\[(.*?)\]", results["program"][2])
                        for tok in re.findall(r'"([^"]+)"', m.group(1))} & defs if program else set()
        proved_program_defs = proved_defs & program_defs
        proved_not_program = sorted(proved_defs - program_defs) if program else []
        cov_pct = (100.0 * len(proved_defs) / len(defs)) if defs else 0.0
        prog_cov_pct = (100.0 * len(proved_program_defs) / len(program_defs)) if program_defs else 100.0
        cov_fail = (cov_pct < args.min_coverage) or (bool(program) and prog_cov_pct < args.min_coverage)
        print(f"[lean-coverage] fns={len(proved_defs)}/{len(defs)} ({cov_pct:.1f}%) min_gate={args.min_coverage:.1f}% status={'FAIL' if cov_fail else 'PASS'}")
        if program:
            print(f"[program-coverage] runtime-reachable={len(proved_program_defs)}/{len(program_defs)} ({prog_cov_pct:.1f}%) of {len(defs)} total (proved-not-program={len(proved_not_program)})")
        for d in sorted(defs - proved_defs):
            print(f"  in no proof: {d}")
        with open(os.path.join(ROOT, "target", "audit-data.json"), "w") as adf:
            json.dump({
                "audit_by_name": audit_by_name,
                "prod_defs": sorted(defs),
                "proved_defs": sorted(proved_defs),
                "cov_pct": cov_pct,
                "min_gate": args.min_coverage,
                "program_defs": sorted(program_defs),
                "proved_program_defs": sorted(proved_program_defs),
                "proved_not_program": proved_not_program,
                "program_cov_pct": prog_cov_pct,
            }, adf, indent=2)
        report_path, n_ok_audit, n_err_audit = write_audit_report(
            audit_by_name, defs, proved_defs, cov_pct, args.min_coverage, program_defs=program_defs
        )
        if program:
            print(f"[program] {program} can call {len(program_defs)}/{len(defs)} functions")
        print(f"[audit-report] wrote {os.path.relpath(report_path, ROOT)} (proved_defthms={n_ok_audit}, mutants={n_err_audit})")

    chk_rc = verify_log_self_checking(log_path, results)
    for pattern in config.get("clean", []):
        for path in glob(pattern):
            shutil.rmtree(path, ignore_errors=True) if os.path.isdir(path) else os.remove(path)
    failed = any_fail or cov_fail or chk_rc != 0
    print(f"prove-parallel exit={1 if failed else 0} wall_seconds={wall:.1f} shards={len(shards)} jobs={args.jobs}")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
