#!/usr/bin/env bash
# run-under-faults.sh SECONDS CLIENTS: three nodes as real processes, which are killed, frozen
# and cut off from the others at random while clients use them. Then Elle judges what the
# clients saw (it needs `clojure`).
set -euo pipefail
cd "$(dirname "$0")/.."
SECONDS_LONG=${1:-60}; CLIENTS=${2:-6}
DIR=$(mktemp -d /tmp/db-faults-XXXXXX); echo "in $DIR"
if [ ! -x target/db ] || [ -n "$(find src ../raft/src -newer target/db -name '*.jank' | head -1)" ]; then lein compile; fi
# Leiningen's build step, once: clients that start together would each do it, in one folder.
lein prove > /dev/null

# What the node 1 says to 2 goes through the port 18812, and so on: `nodes_for 1` are the
# addresses that it knows.
nodes_for() {
  local all=""
  for n in 1 2 3; do
    if [ "$n" = "$1" ]; then all+=",$n:127.0.0.1:$((18600 + n))"; else all+=",$n:127.0.0.1:188$1$n"; fi
    all+=":$((18700 + n))"
  done
  echo "${all:1}"
}
ADDRESSES="127.0.0.1:18701 127.0.0.1:18702 127.0.0.1:18703"
node_pid() { lsof -tiTCP:"$((18700 + $1))" -sTCP:LISTEN 2>/dev/null || true; }
start_node() { DB_NODES=$(nodes_for "$1") DB_NODE=$1 DB_DIR=$DIR/node-$1 target/db >> "$DIR/node-$1.log" 2>&1 & disown; }
hit() { local p; p=$(node_pid "$2"); if [ -n "$p" ]; then kill "-$1" "$p"; fi; }
leader() { sed -n 's/.*"ts":\([0-9]*\).*"node":\([0-9]*\).*"event":"leads".*/\1 \2/p' "$DIR"/node-*.log | sort | tail -1 | cut -d' ' -f2; }
# The links between the nodes $1 and $2 are one process. `links SIGNAL 1` is for both of 1.
start_links() { lein run -m db-links "$((SECONDS_LONG * 1000 + 300000))" "188$1$2:1860$2" "188$2$1:1860$1" > "$DIR/links-$1$2.log" 2>&1 & }
links_pid() { lsof -tiTCP:"188$1" -sTCP:LISTEN 2>/dev/null || true; }
links() { for pair in 12 13 23; do case $pair in *$2*) kill "-$1" $(links_pid $pair);; esac; done; }
cleanup() {
  for n in 1 2 3; do hit KILL $n; done
  for pair in 12 13 23; do p=$(links_pid $pair); if [ -n "$p" ]; then kill -KILL "$p"; fi; done
  jobs -p | xargs kill 2>/dev/null || true
}
for n in 1 2 3; do if [ -n "$(node_pid $n)" ]; then echo "port $((18700 + n)) is taken"; exit 1; fi; done
trap cleanup EXIT

# One after another: Leiningen makes a temporary file for each, sometimes the same.
for pair in 12 13 23; do
  start_links ${pair:0:1} ${pair:1:1}
  for _ in $(seq 200); do [ -n "$(links_pid $pair)" ] && continue 2; sleep 0.2; done
  tail "$DIR/links-$pair.log"; exit 1
done
for n in 1 2 3; do DB_NODES=$(nodes_for $n) DB_NODE=$n DB_DIR=$DIR/node-$n target/db new; start_node $n; done
for n in 1 2 3; do for _ in $(seq 100); do [ -n "$(node_pid $n)" ] && break; sleep 0.2; done; done
CLIENT_PIDS=()
for c in $(seq "$CLIENTS"); do
  lein run -m db-history "$c" "$((SECONDS_LONG * 1000))" $ADDRESSES > "$DIR/client-$c.edn" 2> "$DIR/client-$c.log" & CLIENT_PIDS+=($!)
done
for _ in $(seq 200); do grep -q ':ok' "$DIR"/client-*.edn && break; sleep 0.5; done

END=$((SECONDS + SECONDS_LONG - 5)); KILLED=0; FROZEN=0; CUT=0
while [ $SECONDS -lt $END ]; do
  n=$((RANDOM % 3 + 1))
  kind=$((RANDOM % 3))
  if [ $kind = 0 ]; then
    hit KILL $n; KILLED=$((KILLED + 1)); sleep "0.$((RANDOM % 9))"; start_node $n
  elif [ $kind = 1 ]; then # longer than an election takes: it goes on with what it believed
    hit STOP $n; FROZEN=$((FROZEN + 1)); sleep $((RANDOM % 3 + 1)); hit CONT $n
  else # the leader, so long that clients that write have gone to another node
    n=$(leader); links STOP $n; CUT=$((CUT + 1)); sleep $((RANDOM % 5 + 7)); links CONT $n
  fi
  sleep $((RANDOM % 3 + 1))
done
for p in "${CLIENT_PIDS[@]}"; do wait "$p" || echo "a client failed: see $DIR"; done
echo "nodes killed $KILLED times, frozen $FROZEN times, cut off $CUT times"
cd "$DIR" # Elle leaves files where it runs
clojure -Sdeps '{:deps {elle/elle {:mvn/version "0.2.8"} spootnik/unilog {:mvn/version "0.7.31"}}}' -M "$OLDPWD/tools/check_history.clj" "$DIR/elle" "$DIR"/client-*.edn
