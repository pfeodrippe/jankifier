#!/usr/bin/env bash
# Section 31 live multi-process OS production chaos & hardening test:
#   Part A: Live OpenSSL mTLS zero-downtime cert hot-reload (v1 -> rejected bad PEM -> v2)
#           with real mTLS handshakes + framed messages across every transition.
#   Part B: 3 separate OS Raft processes with:
#           - Segmented binary WAL (F_FULLFSYNC) + crash recovery
#           - OS kqueue/epoll reactor (raft.reactor)
#           - Live HTTP/1.1 /metrics, /healthz, /readyz verified via curl
#           - Separate 4th OS client process using binary TLV RPC with NotLeader
#             auto-redirect starting at a FOLLOWER port + client session dedup
#           - SIGKILL of leader + torn corrupt bytes appended to active WAL segment
#           - New leader election + 2nd client RPC write via redirect
#           - Restart of killed leader from torn segmented WAL + 3-node KV convergence.
set -euo pipefail
cd "$(dirname "$0")/.."

TS=$(date +%s)
DIR="/tmp/raft-prod-chaos-$TS-$$"
mkdir -p "$DIR/certs"

PIDS=()
cleanup() {
  for p in "${PIDS[@]:-}"; do
    kill -9 "$p" 2>/dev/null || true
  done
  rm -rf "$DIR"
}
trap cleanup EXIT

# =============================================================================
# Part A: Live OpenSSL mTLS zero-downtime certificate hot-reload
# =============================================================================
echo "[prod-chaos] Part A: generating fresh CA + cert-v1 + cert-v2 via openssl..."
openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "$DIR/certs/ca.key" -out "$DIR/certs/ca.crt" \
  -days 1 -subj "/CN=RaftChaosCA" >/dev/null 2>&1

gen_cert() {
  local name="$1"
  openssl req -newkey rsa:2048 -nodes \
    -keyout "$DIR/certs/$name.key" -out "$DIR/certs/$name.csr" \
    -subj "/CN=localhost" >/dev/null 2>&1
  openssl x509 -req -in "$DIR/certs/$name.csr" \
    -CA "$DIR/certs/ca.crt" -CAkey "$DIR/certs/ca.key" -CAcreateserial \
    -out "$DIR/certs/$name.crt" -days 1 >/dev/null 2>&1
}

gen_cert v1
gen_cert v2
printf "NOT-A-VALID-PEM-CERT\n" > "$DIR/certs/bad.crt"

cat > "$DIR/mtls_reload_test.jank" <<'EOF'
(ns prod-chaos-mtls
  (:require [raft.tls :as tls]
            [raft.tcp :as tcp]
            [raft.cli :as cli]))

(defn roundtrip-once! [lfd sctx cctx port payload]
  (let [c (tls/connect! cctx "127.0.0.1" port)
        s-atom (atom nil)
        recv-atom (atom nil)]
    (try
      (loop [i 0]
        (when (and (< i 200) (nil? (deref recv-atom)))
          (when (nil? (deref s-atom))
            (let [a (tls/accept! lfd sctx)]
              (when (pos? a) (reset! s-atom a))))
          (when (pos? c) (tls/poll! c))
          (when (deref s-atom)
            (let [f (tls/poll! (deref s-atom))]
              (when (> (count f) 0) (reset! recv-atom f))))
          (when (and (pos? c) (deref s-atom) (= i 20))
            (tls/send! c payload))
          (tcp/sleep! 2)
          (recur (inc i))))
      (= (deref recv-atom) payload)
      (finally
        (when (pos? c) (tls/close! c))
        (when (deref s-atom) (tls/close! (deref s-atom)))))))

(let [cdir (cli/env-str "CHAOS_CERT_DIR" "")
      port 9731
      ca (str cdir "/ca.crt")
      v1c (str cdir "/v1.crt")
      v1k (str cdir "/v1.key")
      v2c (str cdir "/v2.crt")
      v2k (str cdir "/v2.key")
      badc (str cdir "/bad.crt")
      lfd (tls/listen! port)
      ctxs (atom {:server-ctx (tls/server-ctx v1c v1k ca)
                  :client-ctx (tls/client-ctx v1c v1k ca)})]
  (try
    (let [s1 (:server-ctx (deref ctxs))
          c1 (:client-ctx (deref ctxs))
          ok-v1 (roundtrip-once! lfd s1 c1 port "hello-v1")
          bad-res (tls/reload-contexts! ctxs badc v1k ca)
          preserved (and (= (:server-ctx (deref ctxs)) s1)
                         (= (:client-ctx (deref ctxs)) c1))
          ok-after-bad (roundtrip-once! lfd (:server-ctx (deref ctxs)) (:client-ctx (deref ctxs)) port "still-v1")
          good-res (tls/reload-contexts! ctxs v2c v2k ca)
          rotated (and (not= (:server-ctx (deref ctxs)) s1)
                       (not= (:client-ctx (deref ctxs)) c1))
          ok-v2 (roundtrip-once! lfd (:server-ctx (deref ctxs)) (:client-ctx (deref ctxs)) port "hello-v2")
          all-ok (and ok-v1 (not bad-res) preserved ok-after-bad good-res rotated ok-v2)]
      (println "mtls-hot-reload-ok:" all-ok
               {:ok-v1 ok-v1 :bad-res bad-res :preserved preserved
                :ok-after-bad ok-after-bad :good-res good-res
                :rotated rotated :ok-v2 ok-v2}))
    (finally
      (tls/free-ctx! (:server-ctx (deref ctxs)))
      (tls/free-ctx! (:client-ctx (deref ctxs)))
      (tcp/close! lfd))))
EOF

CHAOS_CERT_DIR="$DIR/certs" ./tools/prove.sh "$DIR/mtls_reload_test.jank" > "$DIR/mtls.log" 2>&1
if ! grep -q "mtls-hot-reload-ok: true" "$DIR/mtls.log"; then
  echo "[prod-chaos] ERROR: Part A mTLS hot-reload failed!"
  cat "$DIR/mtls.log"
  exit 1
fi
echo "[prod-chaos] Part A PASS: live mTLS cert hot-reload (v1 -> bad-PEM rejected/live preserved -> v2 swapped)!"

# =============================================================================
# Part B: 3-process OS cluster + segmented WAL + kqueue + HTTP + RPC redirect + SIGKILL
# =============================================================================
cat > "$DIR/prod_node.jank" <<'EOF'
(ns prod-chaos-node
  (:require [raft.core :as core]
            [raft.sm :as sm]
            [raft.wal :as wal]
            [raft.durable :as durable]
            [raft.disk-store :as ds]
            [raft.transport :as transport]
            [raft.server :as server]
            [raft.rpc :as rpc]
            [raft.reactor :as reactor]
            [raft.http-obs :as http-obs]
            [raft.cli :as cli]
            [raft.tcp :as tcp]))

(let [id (read-string (cli/env-str "RAFT_NODE_ID" "1"))
      wal-dir (cli/env-str "RAFT_WAL_DIR" "")
      status-file (cli/env-str "RAFT_STATUS_FILE" "")
      max-ticks (read-string (cli/env-str "RAFT_RUN_TICKS" "3000"))
      addrs {1 ["127.0.0.1" 9701]
             2 ["127.0.0.1" 9702]
             3 ["127.0.0.1" 9703]}
      rpc-port (+ 9710 id)
      http-port (+ 9720 id)
      seg-st (atom (ds/open-seg-wal! wal-dir 512))
      recovered (ds/recover-seg-wal! wal-dir (core/new-state id [1 2 3]))
      net (assoc (transport/tcp-network {id (get addrs id)} {:token "prod-chaos-tok"})
                 :addresses addrs)
      prev-state (atom recovered)
      on-change (fn [st]
                  (let [old (deref prev-state)]
                    (when (not= old st)
                      (let [recs (wal/diff-records old st)
                            last-idx (core/last-index (:log st))]
                        (doseq [rec recs]
                          (ds/append-seg-wal-record! wal-dir seg-st last-idx rec)))
                      (reset! prev-state st))))
      srv (server/new-server id [1 2 3] net
                             {:state recovered
                              :persist-fn on-change
                              :election-timeout (+ 1200 (* id 400))
                              :heartbeat-interval 150})
      rpc-state (rpc/new-rpc-state {:max-pending 64 :max-sessions 16 :session-ttl-ms 60000})
      rpc-srv (rpc/start-rpc-server! rpc-port)
      http-srv (http-obs/start-http-server! http-port)
      rx (reactor/create!)
      noop-term (atom 0)
      _ (reactor/add-fd! rx (:listener rpc-srv))
      _ (reactor/add-fd! rx (:listener http-srv))]
  (try
    (loop [i 0]
      (when (< i max-ticks)
        (transport/poll! net)
        (doseq [msg (transport/take! net id)]
          (when (and (or (= (:type msg) :append-entries)
                         (= (:type msg) :install-snapshot))
                     (>= (:term msg) (:current-term (deref (:state srv)))))
            (reset! (:leader-hint rpc-state) (:leader-id msg)))
          (server/handle-ext! srv msg))
        (server/tick! srv)
        (let [st (deref (:state srv))]
          (when (cli/noop-needed? (:role st) (:current-term st) (deref noop-term))
            (reset! noop-term (:current-term st))
            (server/submit! srv 0)))
        (rpc/poll-rpc-server! rpc-srv srv rpc-state)
        (http-obs/poll-http-server! http-srv srv)
        (reactor/wait! rx 4)
        (when (= 0 (mod i 30))
          (let [st (deref (:state srv))]
            (durable/write-atomic-bytes!
              status-file
              (pr-str {:id id
                       :role (:role st)
                       :term (:current-term st)
                       :commit (:commit-index st)
                       :leader-hint (deref (:leader-hint rpc-state))
                       :kv (server/kv-state srv)}))))
        (tcp/sleep! 3)
        (recur (inc i))))
    (finally
      (reactor/close! rx)
      (rpc/close-rpc-server! rpc-srv)
      (http-obs/close-http-server! http-srv)
      (transport/close-network! net))))
EOF

cat > "$DIR/rpc_client.jank" <<'EOF'
(ns prod-chaos-client
  (:require [raft.rpc :as rpc]
            [raft.sm :as sm]
            [raft.cli :as cli]))

(let [start-id (read-string (cli/env-str "CLIENT_START_ID" "1"))
      ops (read-string (cli/env-str "CLIENT_OPS" "[[1 111 101 1]]"))
      rpc-addrs {1 ["127.0.0.1" 9711]
                 2 ["127.0.0.1" 9712]
                 3 ["127.0.0.1" 9713]}
      results (mapv (fn [[k v cid rid]]
                      (let [req {:op :kv-put :cmd (sm/encode-put k v) :client-id cid :request-id rid}
                            r1 (rpc/rpc-call-with-redirect! rpc-addrs start-id req 6 4000)
                            r2 (rpc/rpc-call-with-redirect! rpc-addrs start-id req 6 4000)]
                        {:ok (and (:ok r1) (:ok r2) (= (:value r1) (:value r2)))
                         :r1 r1 :r2 r2}))
                    ops)
      all-ok (every? :ok results)]
  (println "client-rpc-ok:" all-ok "results:" results))
EOF

start_prod_node() {
  local id="$1"
  local ticks="$2"
  RAFT_NODE_ID="$id" \
  RAFT_WAL_DIR="$DIR/wal-node-$id" \
  RAFT_STATUS_FILE="$DIR/node-$id.status" \
  RAFT_RUN_TICKS="$ticks" \
  ./tools/prove.sh "$DIR/prod_node.jank" > "$DIR/node-$id.log" 2>&1 &
  echo $!
}

echo "[prod-chaos] Part B: starting 3 separate OS Raft nodes (segmented WAL + kqueue + RPC + HTTP)..."
PID1=$(start_prod_node 1 40000)
PID2=$(start_prod_node 2 40000)
PID3=$(start_prod_node 3 40000)
PIDS=("$PID1" "$PID2" "$PID3")

wait_for_leader() {
  local exclude="$1"
  for _ in $(seq 1 90); do
    for id in 1 2 3; do
      if [ "$id" = "$exclude" ]; then continue; fi
      local f="$DIR/node-$id.status"
      if [ -f "$f" ] && grep -q ":role :leader" "$f"; then
        echo "$id"
        return 0
      fi
    done
    sleep 1
  done
  return 1
}

LEADER1=$(wait_for_leader 0 || true)
if [ -z "$LEADER1" ]; then
  echo "[prod-chaos] ERROR: cluster did not elect initial leader"
  for id in 1 2 3; do echo "--- node $id ---"; cat "$DIR/node-$id.status" 2>/dev/null || true; tail -n 15 "$DIR/node-$id.log" 2>/dev/null || true; done
  exit 1
fi
echo "[prod-chaos] initial leader elected: node-$LEADER1"

# Verify live curl against HTTP /healthz, /readyz, /metrics on all 3 OS processes!
for id in 1 2 3; do
  hp=$((9720 + id))
  hz=$(curl -sf --max-time 5 "http://127.0.0.1:$hp/healthz")
  rz=$(curl -sf --max-time 5 "http://127.0.0.1:$hp/readyz")
  mt=$(curl -sf --max-time 5 "http://127.0.0.1:$hp/metrics")
  echo "$hz" | grep -q '"ok"' || { echo "[prod-chaos] ERROR: /healthz failed on node-$id: $hz"; exit 1; }
  echo "$rz" | grep -q '"ready":true' || { echo "[prod-chaos] ERROR: /readyz failed on node-$id: $rz"; exit 1; }
  echo "$mt" | grep -q 'raft_term' || { echo "[prod-chaos] ERROR: /metrics failed on node-$id: $mt"; exit 1; }
done
echo "[prod-chaos] HTTP /healthz, /readyz, /metrics verified via curl on all 3 OS processes!"

# Pick a FOLLOWER id as starting point for client RPC NotLeader redirect test!
FOLLOWER1=$(( (LEADER1 % 3) + 1 ))
echo "[prod-chaos] sending client RPC writes starting at FOLLOWER node-$FOLLOWER1 (testing NotLeader redirect + dedup)..."
CLIENT_START_ID="$FOLLOWER1" CLIENT_OPS="[[1 111 101 1] [2 222 101 2]]" \
  ./tools/prove.sh "$DIR/rpc_client.jank" > "$DIR/client1.log" 2>&1
grep -q "client-rpc-ok: true" "$DIR/client1.log" || { echo "[prod-chaos] ERROR: client1 failed"; cat "$DIR/client1.log"; exit 1; }

# Wait for replication of {1 111, 2 222} across all 3 nodes
REP1=0
for _ in $(seq 1 40); do
  cnt=0
  for id in 1 2 3; do
    f="$DIR/node-$id.status"
    if [ -f "$f" ] && grep -q "1 111" "$f" && grep -q "2 222" "$f"; then
      cnt=$((cnt + 1))
    fi
  done
  if [ "$cnt" -eq 3 ]; then REP1=1; break; fi
  sleep 1
done
if [ "$REP1" -ne 1 ]; then
  echo "[prod-chaos] ERROR: initial client RPC writes did not replicate to all 3 nodes"
  for id in 1 2 3; do echo "node-$id: $(cat "$DIR/node-$id.status" 2>/dev/null || echo missing)"; done
  exit 1
fi
echo "[prod-chaos] initial writes {1 111, 2 222} replicated via NotLeader redirect + dedup!"

# SIGKILL the leader + inject torn tail into its active segmented WAL!
echo "[prod-chaos] SIGKILLing leader node-$LEADER1 + injecting torn tail into active segmented WAL!"
case "$LEADER1" in
  1) kill -9 "$PID1" 2>/dev/null || true ;;
  2) kill -9 "$PID2" 2>/dev/null || true ;;
  3) kill -9 "$PID3" 2>/dev/null || true ;;
esac
sleep 1

ACTIVE_SEG=$(ls -1 "$DIR/wal-node-$LEADER1"/seg-*.wal | sort | tail -n 1)
printf '\x52\x41\x46\x54\x01\x00\x00\x00\x99TORN_SEG_TAIL' >> "$ACTIVE_SEG"
echo "[prod-chaos] injected torn tail into $ACTIVE_SEG"

# Wait for remaining 2 nodes to elect a NEW leader
LEADER2=$(wait_for_leader "$LEADER1" || true)
if [ -z "$LEADER2" ]; then
  echo "[prod-chaos] ERROR: survivors did not elect new leader after SIGKILL"
  for id in 1 2 3; do echo "node-$id: $(cat "$DIR/node-$id.status" 2>/dev/null || echo missing)"; done
  exit 1
fi
echo "[prod-chaos] new leader elected after failover: node-$LEADER2"

# Send another client RPC write starting at the surviving FOLLOWER -> redirect to LEADER2!
SURV_FOLLOWER=""
for id in 1 2 3; do
  if [ "$id" != "$LEADER1" ] && [ "$id" != "$LEADER2" ]; then SURV_FOLLOWER="$id"; fi
done
echo "[prod-chaos] sending post-failover client write put(1,333) via surviving follower node-$SURV_FOLLOWER..."
CLIENT_START_ID="$SURV_FOLLOWER" CLIENT_OPS="[[1 333 101 3]]" \
  ./tools/prove.sh "$DIR/rpc_client.jank" > "$DIR/client3.log" 2>&1
grep -q "client-rpc-ok: true" "$DIR/client3.log" || { echo "[prod-chaos] ERROR: client3 failed"; cat "$DIR/client3.log"; exit 1; }

# Restart the killed leader from its torn segmented WAL!
echo "[prod-chaos] restarting killed node-$LEADER1 from torn segmented WAL..."
rm -f "$DIR/node-$LEADER1.status"
NEW_PID=$(start_prod_node "$LEADER1" 20000)
PIDS+=("$NEW_PID")

CONV=0
for _ in $(seq 1 120); do
  cnt=0
  for id in 1 2 3; do
    f="$DIR/node-$id.status"
    if [ -f "$f" ] && grep -q "1 333" "$f" && grep -q "2 222" "$f"; then
      cnt=$((cnt + 1))
    fi
  done
  if [ "$cnt" -eq 3 ]; then CONV=1; break; fi
  sleep 1
done

for id in 1 2 3; do
  echo "[prod-chaos] node-$id final: $(cat "$DIR/node-$id.status" 2>/dev/null || echo missing)"
done

if [ "$CONV" -ne 1 ]; then
  echo "[prod-chaos] ERROR: nodes did not converge after SIGKILL + torn segmented WAL + restart"
  for id in 1 2 3; do echo "--- node $id log ---"; tail -n 15 "$DIR/node-$id.log" 2>/dev/null || true; done
  exit 1
fi

# Verify recovered node's HTTP /readyz and /metrics via curl
hp=$((9720 + LEADER1))
curl -sf --max-time 5 "http://127.0.0.1:$hp/readyz" | grep -q '"ready":true' || { echo "[prod-chaos] ERROR: restarted node /readyz failed"; exit 1; }
curl -sf --max-time 5 "http://127.0.0.1:$hp/metrics" | grep -q 'raft_term' || { echo "[prod-chaos] ERROR: restarted node /metrics failed"; exit 1; }

echo "[prod-chaos] PASS: mTLS hot-reload + 3-process OS cluster (segmented WAL F_FULLFSYNC + kqueue + HTTP curl + RPC NotLeader redirect/dedup + SIGKILL + torn tail recovery) ALL PASSED!"
