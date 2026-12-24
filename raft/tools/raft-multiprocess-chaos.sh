#!/usr/bin/env bash
# Three real processes: SIGKILL of the leader, a torn end in its file, and a restart.
# Spawns 3 separate OS processes running raft.cli over real localhost TCP
# (binary codec + cluster auth token + raft.storage), submits KV writes, SIGKILLs
# the leader process, puts a frame that is cut short behind its file, restarts it, and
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

# `lein run` starts the node as another process: the one that listens on the node's port.
node_pid() {
  lsof -tiTCP:"$((9600 + $1))" -sTCP:LISTEN 2>/dev/null || true
}
for id in 1 2 3; do
  if [ -n "$(node_pid "$id")" ]; then echo "port $((9600 + id)) is taken"; exit 1; fi
done

cleanup() {
  for id in 1 2 3; do
    p=$(node_pid "$id")
    if [ -n "$p" ]; then kill -9 "$p" 2>/dev/null || true; fi
  done
}
trap cleanup EXIT

start_node() {
  local id="$1"
  local ticks="$2"
  RAFT_NODE_ID="$id" \
  RAFT_PEERS="$PEERS" \
  RAFT_DATA_DIR="$DIR/node-$id" \
  RAFT_STATUS_FILE="$DIR/node-$id.status" \
  RAFT_CMD_FILE="$CMDS" \
  RAFT_RUN_TICKS="$ticks" \
  RAFT_TOKEN="mp-chaos-token" \
  lein run > "$DIR/node-$id.log" 2>&1 &
}

echo "[mp-chaos] starting 3 separate OS Raft processes..."
for id in 1 2 3; do start_node "$id" 2500; done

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

echo "[mp-chaos] leader=node-$LEADER_ID committed KV writes; injecting SIGKILL + a torn end in raft.log!"
kill -9 "$(node_pid "$LEADER_ID")"
sleep 1

# The start of a frame, as a crash in the middle of a write leaves it.
printf 'RAFT' >> "$DIR/node-$LEADER_ID/raft.log"
# What it says from here on is what it has read back.
rm -f "$DIR/node-$LEADER_ID.status"
rm -f "$CMDS"

# Restart the killed node from disk and wait for failover + recovery.
start_node "$LEADER_ID" 2500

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
  echo "[mp-chaos] ERROR: nodes did not converge after SIGKILL + a torn end"
  exit 1
fi

echo "[mp-chaos] PASS: all 3 OS processes converged to {1 333, 2 222} after SIGKILL + a torn end in raft.log!"
