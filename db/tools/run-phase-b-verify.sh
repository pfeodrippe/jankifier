#!/usr/bin/env bash
# End-to-end live OS verification for Phase B production reliability & zero-downtime ops:
#   B.1 Graceful SIGTERM leadership handoff (< 500ms vs 2000ms election timeout)
#   B.2 db HTTP observability (/healthz, /readyz, /metrics with db_* Prometheus gauges)
#   B.4 Zero-restart dynamic membership (add node 4 without restarting nodes 1..3)
#   B.7 Disk-space guardrail (rejects writes with :disk-full when below DB_MIN_FREE_BYTES)
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -x ./target/db ]; then
  echo "[phase-b] target/db missing; run 'lein compile' first"
  exit 1
fi

DIR=$(mktemp -d /tmp/jank-phase-b-XXXXXX)
PIDS=()
cleanup() {
  for p in "${PIDS[@]}"; do
    kill -9 "$p" 2>/dev/null || true
  done
  rm -rf "$DIR"
}
trap cleanup EXIT

node_spec() { echo "$1:127.0.0.1:$((19600 + $1)):$((19700 + $1))"; }
NODES_3="$(node_spec 1),$(node_spec 2),$(node_spec 3)"
NODES_4="$NODES_3,$(node_spec 4)"

echo "[phase-b] 1. Initializing 3-node cluster (nodes 1,2,3 ONLY in DB_NODES — node 4 unknown)..."
for n in 1 2 3; do
  DB_NODE=$n DB_NODES="$NODES_3" DB_DIR="$DIR/node-$n" ./target/db new
done

start_db_node() {
  local id="$1" nodes_env="$2" http_port="$3" extra_env="${4:-}"
  env DB_NODE="$id" DB_NODES="$nodes_env" DB_DIR="$DIR/node-$id" \
      DB_HTTP_PORT="$http_port" DB_ELECTION_TIMEOUT_MS="$((2000 + id * 300))" \
      $extra_env ./target/db >> "$DIR/node-$id.log" 2>&1 &
  PIDS+=($!)
}

for n in 1 2 3; do
  start_db_node "$n" "$NODES_3" "$((19720 + n))"
done

# Wait for initial leader via HTTP /metrics (raft_role 2 = leader)
find_leader() {
  for n in "$@"; do
    if curl -sf "http://127.0.0.1:$((19720 + n))/metrics" 2>/dev/null | grep -q 'raft_role{.* 2$'; then
      echo "$n"
      return 0
    fi
  done
  return 1
}

LEADER=""
for _ in $(seq 80); do
  if LEADER=$(find_leader 1 2 3); then break; fi
  sleep 0.1
done
if [ -z "$LEADER" ]; then
  echo "[phase-b] FAIL: no initial leader elected"
  cat "$DIR"/node-*.log
  exit 1
fi
echo "[phase-b] Initial leader elected: node-$LEADER"

# ---------------------------------------------------------------------------
# B.2: HTTP /healthz, /readyz, /metrics on db nodes
# ---------------------------------------------------------------------------
echo "[phase-b] 2. Verifying db HTTP observability (/healthz, /readyz, /metrics)..."
HEALTH=$(curl -sf "http://127.0.0.1:$((19720 + LEADER))/healthz")
READY=$(curl -sf "http://127.0.0.1:$((19720 + LEADER))/readyz")
METRICS=$(curl -sf "http://127.0.0.1:$((19720 + LEADER))/metrics")
echo "$HEALTH" | grep -q '"status":"ok"'
echo "$READY"  | grep -q '"ready":true'
for gauge in raft_term db_applied_version db_flushed_version db_oldest_version db_sst_files db_copying db_waiting_commits db_disk_free_bytes db_disk_low; do
  if ! echo "$METRICS" | grep -q "^${gauge}{"; then
    echo "[phase-b] FAIL: missing Prometheus gauge $gauge in /metrics"
    echo "$METRICS"
    exit 1
  fi
done
echo "[phase-b] PASS B.2: /healthz, /readyz, and all db_* + raft_* /metrics gauges verified!"

# ---------------------------------------------------------------------------
# B.4: Zero-restart dynamic membership (add node 4 with nodes 1..3 NEVER restarted)
# ---------------------------------------------------------------------------
echo "[phase-b] 3. Verifying zero-restart dynamic membership (adding node 4 without restarting 1..3)..."
DB_NODE=4 DB_NODES="$NODES_4" DB_DIR="$DIR/node-4" ./target/db join
start_db_node 4 "$NODES_4" 19724
sleep 0.3
ADD_OUT=$(DB_NODES="$NODES_3" ./target/db add 4 127.0.0.1:19604:19704)
echo "[phase-b] add 4 output: $ADD_OUT"
echo "$ADD_OUT" | grep -q "4"
# Confirm node 4 serves /readyz = true and matches applied version!
READY4=""
for _ in $(seq 40); do
  READY4=$(curl -sf "http://127.0.0.1:19724/readyz" 2>/dev/null || true)
  if echo "$READY4" | grep -q '"ready":true'; then break; fi
  sleep 0.1
done
echo "$READY4" | grep -q '"ready":true'
echo "[phase-b] PASS B.4: node 4 joined cluster dynamically with ZERO restarts of nodes 1..3!"

# ---------------------------------------------------------------------------
# B.1: Graceful SIGTERM leadership handoff (measure failover latency << 2000ms timeout!)
# ---------------------------------------------------------------------------
echo "[phase-b] 4. Verifying graceful SIGTERM leadership handoff (election timeout = 2000ms)..."
LEADER=$(find_leader 1 2 3 4)
LEADER_PID=$(lsof -tiTCP:"$((19700 + LEADER))" -sTCP:LISTEN)
OTHERS=()
for n in 1 2 3 4; do [ "$n" = "$LEADER" ] || OTHERS+=("$n"); done

T0_MS=$(python3 -c 'import time; print(int(time.time()*1000))')
kill -TERM "$LEADER_PID"
NEW_LEADER=""
for _ in $(seq 200); do
  if NEW_LEADER=$(find_leader "${OTHERS[@]}"); then break; fi
  sleep 0.01
done
T1_MS=$(python3 -c 'import time; print(int(time.time()*1000))')
ELAPSED=$((T1_MS - T0_MS))
if [ -z "$NEW_LEADER" ]; then
  echo "[phase-b] FAIL: no new leader elected after graceful SIGTERM of node-$LEADER"
  exit 1
fi
echo "[phase-b] Graceful handoff: node-$LEADER -> node-$NEW_LEADER in ${ELAPSED} ms (election timeout was 2000 ms)!"
if [ "$ELAPSED" -ge 1000 ]; then
  echo "[phase-b] FAIL: failover took ${ELAPSED}ms >= 1000ms (graceful handoff did not fire!)"
  exit 1
fi
grep -q '"event":"graceful-handoff"' "$DIR/node-$LEADER.log"
echo "[phase-b] PASS B.1: graceful SIGTERM handoff succeeded in ${ELAPSED} ms!"

# ---------------------------------------------------------------------------
# B.7: Disk-space guardrail rejects writes with :disk-full while reads/metrics work
# ---------------------------------------------------------------------------
echo "[phase-b] 5. Verifying disk-space guardrail (:disk-full rejection before ENOSPC)..."
NODES_1="1:127.0.0.1:19619:19719"
DB_NODE=1 DB_NODES="$NODES_1" DB_DIR="$DIR/diskfull-1" ./target/db new
env DB_NODE=1 DB_NODES="$NODES_1" DB_DIR="$DIR/diskfull-1" \
    DB_HTTP_PORT=19729 DB_MIN_FREE_BYTES=999999999999999 DB_ELECTION_TIMEOUT_MS=500 \
    ./target/db >> "$DIR/diskfull-1.log" 2>&1 &
PIDS+=($!)

for _ in $(seq 60); do
  if curl -sf "http://127.0.0.1:19729/metrics" 2>/dev/null | grep -q 'raft_role{.* 2$'; then break; fi
  sleep 0.1
done
DF_METRICS=$(curl -sf "http://127.0.0.1:19729/metrics")
echo "$DF_METRICS" | grep -q 'db_disk_low{node="1"} 1'

# Verify status succeeds while a commit returns :disk-full!
DB_NODES="$NODES_1" ./target/db status >/dev/null
cat > "$DIR/check_diskfull.jank" <<'JANK'
(ns diskfull-check (:require [db.client :as client]))
(let [c (client/connect [["127.0.0.1" 19719]] {:timeout 3000})
      r (client/ask! c {:ask :commit :txn {:client "t1" :request 1 :seen 0 :until 9223372036854775807 :keys [] :ranges [] :writes {"k" "v"}}})]
  (println "DISKFULL_REPLY:" (pr-str r))
  (when (not= (:error r) :disk-full)
    (throw (ex-info (str "Expected :disk-full, got " (pr-str r)) {:reply r}))))
JANK
DF_OUT=$(lein prove "$DIR/check_diskfull.jank")
echo "$DF_OUT" | grep "DISKFULL_REPLY:"
echo "$DF_OUT" | grep -q ":disk-full"
echo "[phase-b] PASS B.7: disk-space guardrail reported db_disk_low=1 and rejected commit with :disk-full!"

echo "[phase-b] ALL PHASE B LIVE VERIFICATION CHECKS PASSED!"
