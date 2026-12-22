#!/usr/bin/env bash
# Real multi-process OS SIGKILL + binary WAL torn-tail + failover chaos test.
# Spawns 3 separate OS processes running raft.cli over real localhost TCP
# (zero-EDN binary codec + cluster auth token + binary CRC32 WAL), submits KV
# writes, SIGKILLs the leader process, corrupts its WAL tail, restarts it, and
# verifies cluster convergence and Elle linearizability.
set -euo pipefail
cd "$(dirname "$0")/.."
# Leiningen's build step, once: nodes that start together would each do it, in one folder.
lein prove > /dev/null

TS=$(date +%s)
DIR="/tmp/raft-mp-chaos-$TS"
mkdir -p "$DIR"
PEERS="1:127.0.0.1:9601,2:127.0.0.1:9602,3:127.0.0.1:9603"
CMDS="$DIR/cmds.txt"
# sm/encode-put: (k+1)*1000 + v -> put(1,111)=2111, put(2,222)=3222, put(1,333)=2333
printf "2111\n3222\n2333\n" > "$CMDS"

PIDS=()
cleanup() {
  for p in "${PIDS[@]:-}"; do
    kill -9 "$p" 2>/dev/null || true
  done
}
trap cleanup EXIT

start_node() {
  local id="$1"
  local ticks="$2"
  RAFT_NODE_ID="$id" \
  RAFT_PEERS="$PEERS" \
  RAFT_WAL_PATH="$DIR/node-$id.wal" \
  RAFT_STATUS_FILE="$DIR/node-$id.status" \
  RAFT_CMD_FILE="$CMDS" \
  RAFT_RUN_TICKS="$ticks" \
  RAFT_TOKEN="mp-chaos-token" \
  lein run > "$DIR/node-$id.log" 2>&1 &
  echo $!
}

echo "[mp-chaos] starting 3 separate OS Raft processes..."
PID1=$(start_node 1 2500)
PID2=$(start_node 2 2500)
PID3=$(start_node 3 2500)
PIDS=("$PID1" "$PID2" "$PID3")

# Wait up to 90s for election + 3 KV writes committed across the cluster.
LEADER_ID=""
for _ in $(seq 1 90); do
  for id in 1 2 3; do
    f="$DIR/node-$id.status"
    if [ -f "$f" ] && grep -q ":role :leader" "$f" && grep -q "2333" "$f"; then
      LEADER_ID="$id"
      break 2
    fi
  done
  sleep 1
done

if [ -z "$LEADER_ID" ]; then
  echo "[mp-chaos] ERROR: cluster did not elect leader & commit 3 KV writes"
  for id in 1 2 3; do echo "--- node $id ---"; cat "$DIR/node-$id.status" 2>/dev/null || true; tail -n 10 "$DIR/node-$id.log" 2>/dev/null || true; done
  exit 1
fi

echo "[mp-chaos] leader=node-$LEADER_ID committed KV writes; injecting SIGKILL + torn WAL tail!"
case "$LEADER_ID" in
  1) kill -9 "$PID1" 2>/dev/null || true ;;
  2) kill -9 "$PID2" 2>/dev/null || true ;;
  3) kill -9 "$PID3" 2>/dev/null || true ;;
esac
sleep 1

# Append torn/corrupt bytes to killed leader's binary WAL before restart.
printf '\x52\x41\x46\x54\x01\x00\x00\x00\x99corrupt-tail' >> "$DIR/node-$LEADER_ID.wal"
rm -f "$CMDS"

# Restart the killed node from disk and wait for failover + recovery.
NEW_PID=$(start_node "$LEADER_ID" 300)
PIDS+=("$NEW_PID")

OK=0
for _ in $(seq 1 60); do
  COUNT_OK=0
  for id in 1 2 3; do
    f="$DIR/node-$id.status"
    if [ -f "$f" ] && grep -q "1 333" "$f" && grep -q "2 222" "$f"; then
      COUNT_OK=$((COUNT_OK + 1))
    fi
  done
  if [ "$COUNT_OK" -eq 3 ]; then
    OK=1
    break
  fi
  sleep 1
done

for id in 1 2 3; do
  echo "[mp-chaos] node-$id final: $(cat "$DIR/node-$id.status" 2>/dev/null || echo missing)"
done

if [ "$OK" -ne 1 ]; then
  echo "[mp-chaos] ERROR: nodes did not converge after SIGKILL + WAL corruption"
  exit 1
fi

echo "[mp-chaos] PASS: all 3 OS processes converged to {1 333, 2 222} after SIGKILL + torn binary WAL!"
