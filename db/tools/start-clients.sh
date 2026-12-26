# start-clients.sh: for the scripts here that run a database with clients. They build and start
# their programs in one folder, so only one script does that at a time.
# They set DIR, CLIENTS, SECONDS_LONG and ADDRESSES.
BUILDING=target/building; MINE=""; CLIENT_PIDS=()

# With ENCRYPTED=yes all links are encrypted: a node runs with `env $NODE_TLS`, and what is
# exported here is for clients.
NODE_TLS=""
if [ "${ENCRYPTED:-}" = yes ]; then
  tools/make-certificates.sh "$DIR/certificates"
  export DB_TLS_CERT=$DIR/certificates/client.crt DB_TLS_KEY=$DIR/certificates/client.key DB_TLS_CA=$DIR/certificates/nodes-ca.crt
  NODE_TLS="DB_TLS_CERT=$DIR/certificates/node.crt DB_TLS_KEY=$DIR/certificates/node.key DB_TLS_CLIENT_CA=$DIR/certificates/clients-ca.crt"
fi

build() {
  for _ in $(seq 1500); do mkdir "$BUILDING" 2>/dev/null && MINE=yes && break; sleep 0.2; done
  if [ -z "$MINE" ]; then echo "db/$BUILDING is in the way: delete it if nothing is being built"; exit 1; fi
  if [ "${DB_BIN:-target/db}" = "target/db" ]; then
    if [ ! -x target/db ] || [ -n "$(find src ../raft/src -newer target/db -name '*.jank' | head -1)" ]; then lein compile; fi
  fi
  # Leiningen's build step, once: clients that start together would each do it.
  lein prove > /dev/null
}
built() { if [ -n "$MINE" ]; then rmdir "$BUILDING"; MINE=""; fi; }

# Start the clients. Each waits until the one before has done something: Leiningen's build step
# deletes a folder, always the same, and fails when two do it at once.
start_clients() {
  for c in $(seq "$CLIENTS"); do
    # shellcheck disable=SC2086
    lein run -m db-history "$c" "$((SECONDS_LONG * 1000))" $ADDRESSES > "$DIR/client-$c.edn" 2> "$DIR/client-$c.log" & CLIENT_PIDS+=($!)
    for _ in $(seq 300); do grep -q ':ok' "$DIR/client-$c.edn" && continue 2; sleep 0.2; done
    built; echo "client $c doesn't get on: see $DIR"; exit 1
  done
  built
}
wait_for_clients() {
  for p in "${CLIENT_PIDS[@]}"; do wait "$p" || { echo "a client failed: see $DIR"; exit 1; }; done
}
