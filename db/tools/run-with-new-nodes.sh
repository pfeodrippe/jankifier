#!/usr/bin/env bash
# run-with-new-nodes.sh SECONDS CLIENTS: every node of a database is replaced while clients use
# it. The first is removed as it runs, though it leads; the others lose their disks first. Then
# Elle judges what the clients saw (it needs `clojure`).
set -euo pipefail
cd "$(dirname "$0")/.."
SECONDS_LONG=${1:-60}; CLIENTS=${2:-6}
DIR=$(mktemp -d /tmp/db-new-nodes-XXXXXX); echo "in $DIR"
if [ ! -x target/db ] || [ -n "$(find src ../raft/src -newer target/db -name '*.jank' | head -1)" ]; then lein compile; fi
lein prove > /dev/null

node_at() { echo "$1:127.0.0.1:$((18640 + $1)):$((18740 + $1))"; }
export DB_NODES="$(node_at 1),$(node_at 2),$(node_at 3)"
for n in 1 2 3; do DB_NODE=$n DB_DIR=$DIR/node-$n target/db new; done
export DB_NODES="$DB_NODES,$(node_at 4),$(node_at 5),$(node_at 6)"
ADDRESSES=""; for n in 1 2 3 4 5 6; do ADDRESSES+=" 127.0.0.1:$((18740 + n))"; done

node_pid() { lsof -tiTCP:"$((18740 + $1))" -sTCP:LISTEN 2>/dev/null || true; }
start_node() { DB_NODE=$1 DB_DIR=$DIR/node-$1 target/db >> "$DIR/node-$1.log" 2>&1 & disown; }
stop_node() { local p; p=$(node_pid "$2"); if [ -n "$p" ]; then kill "-$1" "$p"; fi; }
leader() { sed -n 's/.*"ts":\([0-9]*\).*"node":\([0-9]*\).*"event":"leads".*/\1 \2/p' "$DIR"/node-*.log | sort | tail -1 | cut -d' ' -f2; }
cleanup() { for n in 1 2 3 4 5 6; do stop_node KILL $n; done; jobs -p | xargs kill 2>/dev/null || true; }
for n in 1 2 3 4 5 6; do if [ -n "$(node_pid $n)" ]; then echo "port $((18740 + n)) is taken"; exit 1; fi; done
trap cleanup EXIT

for n in 1 2 3; do start_node $n; done
for _ in $(seq 100); do [ -n "$(leader)" ] && break; sleep 0.1; done
CLIENT_PIDS=()
for c in $(seq "$CLIENTS"); do
  # shellcheck disable=SC2086
  lein run -m db-history "$c" "$((SECONDS_LONG * 1000))" $ADDRESSES > "$DIR/client-$c.edn" 2> "$DIR/client-$c.log" & CLIENT_PIDS+=($!)
done
for _ in $(seq 200); do grep -q ':ok' "$DIR"/client-*.edn && break; sleep 0.5; done
PAUSE=$((SECONDS_LONG / 8)); sleep $PAUSE

FIRST=$(leader); OLD=($FIRST); for n in 1 2 3; do [ $n = "$FIRST" ] || OLD+=($n); done
for i in 0 1 2; do
  old=${OLD[$i]}; new=$((i + 4)); began=$SECONDS
  if [ $i != 0 ]; then stop_node KILL "$old"; rm -r "$DIR/node-$old"; sleep 2; fi
  DB_NODE=$new DB_DIR=$DIR/node-$new target/db join
  start_node $new
  echo "$new is added, nodes are $(target/db add $new)"
  echo "$old is removed, nodes are $(target/db remove "$old"), after $((SECONDS - began)) s"
  stop_node TERM "$old"
  sleep $PAUSE
done
for p in "${CLIENT_PIDS[@]}"; do wait "$p" || echo "a client failed: see $DIR"; done
target/db status
cd "$DIR" # Elle leaves files where it runs
clojure -Sdeps '{:deps {elle/elle {:mvn/version "0.2.8"} spootnik/unilog {:mvn/version "0.7.31"}}}' -M "$OLDPWD/tools/check_history.clj" "$DIR/elle" "$DIR"/client-*.edn
