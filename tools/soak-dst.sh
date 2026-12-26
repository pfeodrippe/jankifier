#!/usr/bin/env bash
# Multi-core Deterministic Simulation Testing (DST) soak runner with FDB-style SOMETIMES
# reachability assertions across BOTH `raft-simulator` and `db-simulator`.
#
# Defaults: 60 simulated hours of Raft + 60 simulated hours of DB = 120+ simulated hours!
# Override via env vars:
#   JOBS=8 RAFT_SEEDS=600 RAFT_MS=360000 DB_SEEDS=400 DB_MS=540000 ./tools/soak-dst.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
JOBS="${JOBS:-14}"
RAFT_SEED_BASE="${RAFT_SEED_BASE:-10000}"
RAFT_SEEDS="${RAFT_SEEDS:-900}"
RAFT_MS="${RAFT_MS:-200000}"    # 900 * 200s = 180,000s = 50.0+ simulated hours
DB_SEED_BASE="${DB_SEED_BASE:-20000}"
DB_SEEDS="${DB_SEEDS:-1000}"
DB_MS="${DB_MS:-200000}"        # 1000 * 200s = 200,000s = 55.6+ simulated hours (total >105h!)

LOG_DIR="${LOG_DIR:-$(mktemp -d /tmp/jank-dst-soak-XXXXXX)}"
echo "[soak-dst] Logs: $LOG_DIR | JOBS=$JOBS"

if [ "${SKIP_COMPILE:-0}" != "1" ]; then
  echo "[soak-dst] Compiling AOT raft-simulator and db-simulator..."
  (cd "$ROOT/raft" && lein compile-simulator) &
  P1=$!
  (cd "$ROOT/db" && lein compile-simulator) &
  P2=$!
  wait "$P1"
  wait "$P2"
fi

run_sweep() {
  local name="$1"
  local bin="$2"
  local base="$3"
  local count="$4"
  local ms="$5"
  local out="$LOG_DIR/$name.log"
  : > "$out"
  local chunk=$(( (count + JOBS - 1) / JOBS ))
  local pids=()
  echo "[soak-dst] Running $name: $count seeds x ${ms}ms across $JOBS cores (~$(( count * ms / 3600000 )) sim hours)..."
  local start_ts
  start_ts=$(date +%s)
  for ((j = 0; j < JOBS; j++)); do
    local s_from=$(( base + j * chunk ))
    local rem=$(( count - j * chunk ))
    if [ "$rem" -le 0 ]; then break; fi
    local s_cnt=$(( rem < chunk ? rem : chunk ))
    "$bin" "$s_from" "$s_cnt" "$ms" > "$LOG_DIR/${name}-w${j}.log" 2>&1 &
    pids+=($!)
  done
  local failed=0
  for p in "${pids[@]}"; do
    if ! wait "$p"; then failed=1; fi
  done
  cat "$LOG_DIR/${name}-w"*.log > "$out"
  local end_ts
  end_ts=$(date +%s)
  echo "[soak-dst] $name finished in $((end_ts - start_ts))s wall time (failed=$failed)"
  if [ "$failed" -ne 0 ] || grep -q "WRONG:" "$out"; then
    echo "[soak-dst] FAILURE in $name:"
    grep -m 10 "WRONG:" "$out" || tail -n 30 "$out"
    exit 1
  fi
}

run_sweep "raft" "$ROOT/raft/target/raft-simulator" "$RAFT_SEED_BASE" "$RAFT_SEEDS" "$RAFT_MS"
run_sweep "db"   "$ROOT/db/target/db-simulator"     "$DB_SEED_BASE"   "$DB_SEEDS"   "$DB_MS"

python3 - "$LOG_DIR/raft.log" "$LOG_DIR/db.log" <<'PY'
import re, sys
from collections import Counter

def parse_log(path):
    seeds = 0
    totals = Counter()
    with open(path) as f:
        for line in f:
            if " ok {" not in line:
                continue
            seeds += 1
            body = line.split(" ok {", 1)[1].rsplit("}", 1)[0]
            for k, v in re.findall(r'(:[a-zA-Z0-9_/-]+)\s+(-?\d+)', body):
                totals[k] += int(v)
    return seeds, totals

raft_seeds, raft_c = parse_log(sys.argv[1])
db_seeds, db_c = parse_log(sys.argv[2])

raft_hrs = raft_c[":ms"] / 3600000.0
db_hrs = db_c[":ms"] / 3600000.0
total_hrs = raft_hrs + db_hrs

print(f"\n=== DST SOAK SUMMARY ===")
print(f"raft-simulator: {raft_seeds} seeds, {raft_hrs:.2f} simulated hours ({raft_c[':ms']} ms), writes={raft_c[':written']}, reads={raft_c[':read']}")
print(f"db-simulator:   {db_seeds} seeds, {db_hrs:.2f} simulated hours ({db_c[':ms']} ms), committed={db_c[':committed']}, read-only={db_c[':read-only']}, refused={db_c[':refused']}")
print(f"TOTAL SIMULATED TIME: {total_hrs:.2f} hours ({raft_seeds + db_seeds} seeds, 0 safety/liveness failures)")

required_raft = [
    ":sometimes/snapshot-compacted",
    ":sometimes/multi-term-election",
    ":sometimes/member-added",
    ":sometimes/member-removed",
    ":sometimes/linearized-read",
    ":sometimes/confirmed-write",
    ":sometimes/duplicate-msg",
    ":sometimes/delayed-msg",
    ":cut-off",
    ":killed",
    ":power-loss",
    ":frozen",
    ":disk-failed",
    ":rename-lost",
]

required_db = [
    ":sometimes/sst-flushed",
    ":sometimes/sst-bloom-warmed",
    ":sometimes/conflict-refused",
    ":sometimes/unknown-resolved",
    ":sometimes/follower-routed-conn",
    ":sometimes/backup-restored",
    ":sometimes/member-added",
    ":sometimes/member-removed",
    ":sometimes/duplicate-msg",
    ":sometimes/delayed-msg",
    ":cut-off",
    ":killed",
    ":power-loss",
    ":frozen",
    ":disk-failed",
    ":rename-lost",
]

missing = []
print("\n--- RAFT SOMETIMES REACHABILITY ---")
for k in required_raft:
    v = raft_c[k]
    print(f"  {k:34s} = {v}")
    if v <= 0:
        missing.append(("raft", k))

print("\n--- DB SOMETIMES REACHABILITY ---")
for k in required_db:
    v = db_c[k]
    print(f"  {k:34s} = {v}")
    if v <= 0:
        missing.append(("db", k))

if missing:
    print(f"\nFAIL: Unreached SOMETIMES rare states: {missing}")
    sys.exit(1)

if total_hrs < 100.0:
    print(f"\nFAIL: Expected >= 100.0 simulated hours, got {total_hrs:.2f}")
    sys.exit(1)

print("\nALL SOMETIMES REACHABILITY ASSERTIONS PASSED (>100 SIMULATED HOURS, 0 VIOLATIONS)!")
PY
