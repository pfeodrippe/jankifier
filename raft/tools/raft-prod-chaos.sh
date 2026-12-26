#!/usr/bin/env bash
# Section 31 live multi-process OS production chaos & hardening test:
#   Part A: Live OpenSSL mTLS zero-downtime cert hot-reload (v1 -> rejected bad PEM -> v2)
#           with real mTLS handshakes + framed messages across every transition.
#   Part B: 3 separate OS processes running the REAL production entrypoint
#           `lein run` (`raft.cli/run-node!`) directly with:
#           - OpenSSL mTLS peer transport + live `kill -HUP` mTLS cert hot-reload
#           - raft.storage (F_FULLFSYNC) + crash recovery
#           - Live HTTP/1.1 /metrics, /healthz, /readyz verified via curl
#           - Separate 4th OS client process using binary TLV RPC with NotLeader
#             auto-redirect starting at a FOLLOWER port + each write done once
#           - SIGKILL of the leader + a frame that is cut short behind its raft.log
#           - New leader election + 2nd client RPC write via redirect
#           - Restart of the killed leader from that file + 3-node KV convergence.
set -euo pipefail
cd "$(dirname "$0")/.."
# Leiningen's build step, once: nodes that start together would each do it, in one folder.
lein prove > /dev/null

TS=$(date +%s)
DIR="/tmp/raft-prod-chaos-$TS-$$"
mkdir -p "$DIR/certs"

# `lein run` starts the node as another process: the one that listens on the node's port.
node_pid() {
  lsof -tiTCP:"$((9700 + $1))" -sTCP:LISTEN 2>/dev/null || true
}
for id in 1 2 3; do
  if [ -n "$(node_pid "$id")" ]; then echo "port $((9700 + id)) is taken"; exit 1; fi
done

cleanup() {
  for id in 1 2 3; do
    p=$(node_pid "$id")
    if [ -n "$p" ]; then kill -9 "$p" 2>/dev/null || true; fi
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

CHAOS_CERT_DIR="$DIR/certs" lein prove "$DIR/mtls_reload_test.jank" > "$DIR/mtls.log" 2>&1
if ! grep -q "mtls-hot-reload-ok: true" "$DIR/mtls.log"; then
  echo "[prod-chaos] ERROR: Part A mTLS hot-reload failed!"
  cat "$DIR/mtls.log"
  exit 1
fi
echo "[prod-chaos] Part A PASS: live mTLS cert hot-reload (v1 -> bad-PEM rejected/live preserved -> v2 swapped)!"

# =============================================================================
# Part B: 3-process OS cluster running REAL `raft.cli/run-node!` directly
# =============================================================================
mkdir -p "$DIR/node-certs"
for id in 1 2 3; do
  cp "$DIR/certs/v1.crt" "$DIR/node-certs/node-$id.crt"
  cp "$DIR/certs/v1.key" "$DIR/node-certs/node-$id.key"
done

cat > "$DIR/rpc_client.jank" <<'EOF'
(ns prod-chaos-client
  (:require [raft.links :as links]
            [raft.rpc :as rpc]
            [raft.sm :as sm]
            [raft.cli :as cli]))

(let [start-id (read-string (cli/env-str "CLIENT_START_ID" "1"))
      ops (read-string (cli/env-str "CLIENT_OPS" "[[1 111 101 1]]"))
      dir (cli/env-str "CHAOS_CERT_DIR" "")
      tls (links/certificates! {:cert (str dir "/v1.crt") :key (str dir "/v1.key") :ca (str dir "/ca.crt")})
      rpc-addrs {1 ["127.0.0.1" 9711]
                 2 ["127.0.0.1" 9712]
                 3 ["127.0.0.1" 9713]}
      results (mapv (fn [[k v cid rid]]
                      (let [req {:op :kv-put :cmd (sm/encode-put k v) :client-id cid :request-id rid}
                            r1 (rpc/rpc-call-with-redirect! tls rpc-addrs start-id req 6 8000)
                            r2 (rpc/rpc-call-with-redirect! tls rpc-addrs start-id req 6 8000)]
                        {:ok (and (:ok r1) (:ok r2) (= (:value r1) (:value r2)))
                         :r1 r1 :r2 r2}))
                    ops)
      all-ok (every? :ok results)]
  (println "client-rpc-ok:" all-ok "results:" results))
EOF

start_prod_node() {
  local id="$1"
  RAFT_NODE_ID="$id" \
  RAFT_PEERS="1:127.0.0.1:9701,2:127.0.0.1:9702,3:127.0.0.1:9703" \
  RAFT_DATA_DIR="$DIR/node-$id" \
  RAFT_CLIENT_PORT="$((9710 + id))" \
  RAFT_HTTP_PORT="$((9720 + id))" \
  RAFT_TLS_CERT="$DIR/node-certs/node-$id.crt" \
  RAFT_TLS_KEY="$DIR/node-certs/node-$id.key" \
  RAFT_TLS_CA="$DIR/certs/ca.crt" \
  RAFT_ELECTION_TIMEOUT_MS="2500" \
  RAFT_TOKEN="prod-chaos-tok" \
  RAFT_STATUS_FILE="$DIR/node-$id.status" \
  $(if [ -n "${RAFT_BIN:-}" ]; then echo "$RAFT_BIN"; elif [ -x ./target/raft ]; then echo "./target/raft"; else echo "lein run"; fi) > "$DIR/node-$id.log" 2>&1 &
}

echo "[prod-chaos] Part B: starting 3 separate OS processes running REAL raft.cli/run-node! (mTLS + raft.storage + RPC + HTTP)..."
for id in 1 2 3; do start_prod_node "$id"; done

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

# Test live SIGHUP mTLS cert hot-reload on a running raft.cli/run-node! OS process!
cp "$DIR/certs/v2.crt" "$DIR/node-certs/node-$LEADER1.crt.tmp"
cp "$DIR/certs/v2.key" "$DIR/node-certs/node-$LEADER1.key.tmp"
mv "$DIR/node-certs/node-$LEADER1.crt.tmp" "$DIR/node-certs/node-$LEADER1.crt"
mv "$DIR/node-certs/node-$LEADER1.key.tmp" "$DIR/node-certs/node-$LEADER1.key"
kill -HUP "$(node_pid "$LEADER1")"
RELOAD_OK=0
for _ in $(seq 1 20); do
  if grep -q '"event":"tls-reload","fields":"{:ok true, :clients true}"' "$DIR/node-$LEADER1.log" 2>/dev/null; then
    RELOAD_OK=1
    break
  fi
  sleep 0.5
done
if [ "$RELOAD_OK" -ne 1 ]; then
  echo "[prod-chaos] ERROR: SIGHUP mTLS cert hot-reload failed on live raft.cli/run-node! node-$LEADER1"
  tail -n 20 "$DIR/node-$LEADER1.log" 2>/dev/null || true
  exit 1
fi
echo "[prod-chaos] live SIGHUP mTLS cert hot-reload verified on running raft.cli/run-node! node-$LEADER1!"

# Pick a FOLLOWER id as starting point for client RPC NotLeader redirect test!
FOLLOWER1=$(( (LEADER1 % 3) + 1 ))
echo "[prod-chaos] sending client RPC writes starting at FOLLOWER node-$FOLLOWER1 (testing NotLeader redirect + dedup)..."
CHAOS_CERT_DIR="$DIR/certs" CLIENT_START_ID="$FOLLOWER1" CLIENT_OPS="[[1 111 101 1] [2 222 101 2]]" \
  lein prove "$DIR/rpc_client.jank" > "$DIR/client1.log" 2>&1 || true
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

# SIGKILL the leader, and leave the start of a frame, as a crash in the middle of a write does.
echo "[prod-chaos] SIGKILLing leader node-$LEADER1 + a torn end in its raft.log"
kill -9 "$(node_pid "$LEADER1")"
sleep 1

printf 'RAFT' >> "$DIR/node-$LEADER1/raft.log"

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
CHAOS_CERT_DIR="$DIR/certs" CLIENT_START_ID="$SURV_FOLLOWER" CLIENT_OPS="[[1 333 101 3]]" \
  lein prove "$DIR/rpc_client.jank" > "$DIR/client3.log" 2>&1 || true
grep -q "client-rpc-ok: true" "$DIR/client3.log" || { echo "[prod-chaos] ERROR: client3 failed"; cat "$DIR/client3.log"; exit 1; }

# Restart the killed leader from its torn file.
echo "[prod-chaos] restarting killed node-$LEADER1 from its torn file..."
rm -f "$DIR/node-$LEADER1.status"
start_prod_node "$LEADER1"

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
  echo "[prod-chaos] ERROR: nodes did not converge after SIGKILL + a torn end + restart"
  for id in 1 2 3; do echo "--- node $id log ---"; tail -n 15 "$DIR/node-$id.log" 2>/dev/null || true; done
  exit 1
fi

# Verify recovered node's HTTP /readyz and /metrics via curl
hp=$((9720 + LEADER1))
curl -sf --max-time 5 "http://127.0.0.1:$hp/readyz" | grep -q '"ready":true' || { echo "[prod-chaos] ERROR: restarted node /readyz failed"; exit 1; }
curl -sf --max-time 5 "http://127.0.0.1:$hp/metrics" | grep -q 'raft_term' || { echo "[prod-chaos] ERROR: restarted node /metrics failed"; exit 1; }

echo "[prod-chaos] PASS: mTLS hot-reload + 3-process OS cluster (raft.storage F_FULLFSYNC + HTTP curl + RPC NotLeader redirect/dedup + SIGKILL + torn tail recovery) ALL PASSED!"
