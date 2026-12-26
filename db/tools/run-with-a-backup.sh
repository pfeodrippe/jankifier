#!/usr/bin/env bash
# run-with-a-backup.sh SECONDS CLIENTS: a backup is made while clients write. A new database of
# three nodes begins with it, and has to have what the old one had at that version. Then clients
# use the new one. Elle judges what the clients of both saw (it needs `clojure`). With
# ENCRYPTED=yes all links are encrypted.
set -euo pipefail
cd "$(dirname "$0")/.."
SECONDS_LONG=${1:-40}; CLIENTS=${2:-4}
ALL=$(mktemp -d /tmp/db-backup-XXXXXX); echo "in $ALL"
DIR=$ALL; source tools/start-clients.sh; trap built EXIT; build

# The nodes 1, 2 and 3 of the old database, and those of the new one, have their own ports.
nodes_from() { for n in 1 2 3; do echo -n "${2:-}$n:127.0.0.1:$((18600 + $1 + n)):$((18700 + $1 + n))"; set -- "$1" ,; done; }
node_pid() { lsof -tiTCP:"$((18700 + $1 + $2))" -sTCP:LISTEN 2>/dev/null || true; }
start_node() { DB_NODES=$(nodes_from "$1") DB_NODE=$2 DB_DIR=$DIR/node-$2 env $NODE_TLS target/db >> "$DIR/node-$2.log" 2>&1 & disown; }
leader() { sed -n 's/.*"ts":\([0-9]*\).*"node":\([0-9]*\).*"event":"leads".*/\1 \2/p' "$DIR"/node-*.log | sort | tail -1 | cut -d' ' -f2; }
cleanup() {
  built
  for from in 60 70; do for n in 1 2 3; do p=$(node_pid $from $n); if [ -n "$p" ]; then kill -KILL "$p"; fi; done; done
  jobs -p | xargs kill 2>/dev/null || true
}
for from in 60 70; do for n in 1 2 3; do if [ -n "$(node_pid $from $n)" ]; then echo "port $((18700 + from + n)) is taken"; exit 1; fi; done; done
trap cleanup EXIT
use() { DIR=$ALL/$1; mkdir -p "$DIR"; export DB_NODES="$(nodes_from "$2")"; CLIENT_PIDS=(); ADDRESSES=""; for n in 1 2 3; do ADDRESSES+=" 127.0.0.1:$((18700 + $2 + n))"; done; }
wait_for_leader() { for _ in $(seq 100); do [ -n "$(leader)" ] && return; sleep 0.1; done; echo "nobody leads: see $DIR"; exit 1; }
judge() { (cd "$DIR"; clojure -Sdeps '{:deps {elle/elle {:mvn/version "0.2.8"} spootnik/unilog {:mvn/version "0.7.31"}}}' -M "$OLDPWD/tools/check_history.clj" "$DIR/elle" "$DIR"/client-*.edn); }

use old 60
for n in 1 2 3; do DB_NODE=$n DB_DIR=$DIR/node-$n target/db new; start_node 60 $n; done
wait_for_leader
start_clients
sleep $((SECONDS_LONG / 2))
FROM=$(( $(leader) % 3 + 1 ))
SAID=$(target/db backup $FROM "$ALL/backup"); VERSION=${SAID##* }; echo "the backup of node $FROM $SAID, $(du -sh "$ALL/backup" | cut -f1)"
wait_for_clients
judge
OLD_LEADER=127.0.0.1:$((18760 + $(leader)))

use new 70
DB_NODE=1 DB_DIR=$DIR/node-1 target/db restore "$ALL/backup"; start_node 70 1; wait_for_leader
for n in 2 3; do DB_NODE=$n DB_DIR=$DIR/node-$n target/db join; start_node 70 $n; echo "$n is added, nodes are $(target/db add $n)"; done
SAME=$(lein run -m db-same "$VERSION" "$OLD_LEADER" "127.0.0.1:$((18770 + $(leader)))"); echo "$SAME"
case $SAME in *"the same"*) ;; *) exit 1;; esac
SECONDS_LONG=$((SECONDS_LONG / 2)); start_clients; wait_for_clients
judge
