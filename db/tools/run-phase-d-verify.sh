#!/usr/bin/env bash
# Live Phase D end-to-end verification:
#   D.1 Bounded, paginated, reverse & keys-only scans
#   D.2 Deterministic version-driven Leases/TTL + renewal + expiry + client idempotency GC
#   D.3 Resumable prefix changefeeds (watches)
#   D.4 Ordered Tuple & Subspace encoding (negative/positive i64, strings with NULs, ranges)
#   D.5 CLI CRUD (`put`/`get`/`delete`/`scan`/`watch`) + HTTP/JSON KV gateway (`curl`)
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -x ./target/db ]; then
  echo "[phase-d] target/db missing; run 'lein compile' first"
  exit 1
fi

DIR=$(mktemp -d /tmp/jank-phase-d-XXXXXX)
PIDS=()
cleanup() {
  for p in "${PIDS[@]}"; do
    kill -9 "$p" 2>/dev/null || true
  done
  rm -rf "$DIR"
}
trap cleanup EXIT

node_spec() { echo "$1:127.0.0.1:$((19830 + $1)):$((19930 + $1))"; }
NODES_3="$(node_spec 1),$(node_spec 2),$(node_spec 3)"
for n in 1 2 3; do
  DB_NODE=$n DB_NODES="$NODES_3" DB_DIR="$DIR/node-$n" ./target/db new
done
for n in 1 2 3; do
  env DB_NODE=$n DB_NODES="$NODES_3" DB_DIR="$DIR/node-$n" \
      DB_HTTP_PORT="$((19950 + n))" DB_ELECTION_TIMEOUT_MS="$((1000 + n * 250))" \
      ./target/db >> "$DIR/node-$n.log" 2>&1 &
  PIDS+=($!)
done

LEADER=""
for _ in $(seq 80); do
  for n in 1 2 3; do
    if curl -sf "http://127.0.0.1:$((19950 + n))/metrics" 2>/dev/null | grep -q 'raft_role{.* 2$'; then
      LEADER="$n"
      break 2
    fi
  done
  sleep 0.1
done
if [ -z "$LEADER" ]; then
  echo "[phase-d] FAIL: no leader elected"
  exit 1
fi
LEADER_HTTP="http://127.0.0.1:$((19950 + LEADER))"
echo "[phase-d] Leader elected: node-$LEADER ($LEADER_HTTP)"

echo "[phase-d] 1. Testing D.1/D.2/D.3/D.4 via db.client (scans, leases, watches, tuples)..."
cat > "$DIR/check_phase_d_client.jank" <<'JANK'
(ns phase-d-client
  (:require [db.client :as client]
            [db.lease :as lease]
            [db.tuple :as tuple]))

(defn assert-eq [label e a]
  (when (not= e a)
    (throw (ex-info (str "FAIL [" label "]: expected " (pr-str e) " got " (pr-str a)) {}))))

(let [conn (client/connect [["127.0.0.1" 19931] ["127.0.0.1" 19932] ["127.0.0.1" 19933]] {:timeout 10000})
      v0 (:version (client/begin! conn))]
  ;; --- D.1 Bounded, paginated, reverse & keys-only scans ---
  (client/transact! conn
    (fn [tx]
      (doseq [k ["item/a" "item/b" "item/c" "item/d" "item/e"]]
        (client/put! tx k (str "val-" k)))))
  (client/transact! conn
    (fn [tx]
      (let [p1 (client/scan-page tx "item/" "item0" {:limit 2})
            p2 (client/scan-page tx (:next p1) "item0" {:limit 2})
            p3 (client/scan-page tx (:next p2) "item0" {:limit 2})
            rev (client/scan tx "item/" "item0" {:limit 2 :reverse? true})
            ko  (client/scan tx "item/" "item0" {:limit 3 :keys-only? true})]
        (assert-eq "p1-keys" [["item/a" "val-item/a"] ["item/b" "val-item/b"]] (:found p1))
        (assert-eq "p1-next" "item/c" (:next p1))
        (assert-eq "p2-keys" [["item/c" "val-item/c"] ["item/d" "val-item/d"]] (:found p2))
        (assert-eq "p2-next" "item/e" (:next p2))
        (assert-eq "p3-keys" [["item/e" "val-item/e"]] (:found p3))
        (assert-eq "p3-next" nil (:next p3))
        (assert-eq "rev-2" [["item/e" "val-item/e"] ["item/d" "val-item/d"]] rev)
        (assert-eq "keys-only-3" [["item/a" ""] ["item/b" ""] ["item/c" ""]] ko))))
  (println "[phase-d] PASS D.1: paginated, reverse & keys-only scans")

  ;; --- D.2 Deterministic version-driven Leases/TTL + renewal + expiry + client GC ---
  (let [exp1 (client/transact! conn
               (fn [tx] (client/put-leased! tx "lock/leader" "worker-1" 2)))]
    (assert-eq "lease-alive-immediately"
               "worker-1"
               (client/transact! conn (fn [tx] (client/get-leased tx "lock/leader"))))
    ;; Advance 3 committed versions -> lease deterministically expires on ALL replicas!
    (doseq [i (range 3)]
      (client/transact! conn (fn [tx] (client/put! tx (str "tick/" i) (str i)))))
    (assert-eq "lease-expired-after-ttl"
               nil
               (client/transact! conn (fn [tx] (client/get-leased tx "lock/leader"))))
    ;; Re-grant with TTL 2, renew to +5, advance 2 commits -> still alive!
    (client/transact! conn (fn [tx] (client/put-leased! tx "lock/leader" "worker-2" 2)))
    (let [renewed (client/transact! conn (fn [tx] (client/renew-leased! tx "lock/leader" 5)))]
      (when (nil? renewed) (throw (ex-info "Expected renewal to succeed" {})))
      (doseq [i (range 2)]
        (client/transact! conn (fn [tx] (client/put! tx (str "tick/r" i) (str i)))))
      (assert-eq "renewed-lease-still-alive"
                 "worker-2"
                 (client/transact! conn (fn [tx] (client/get-leased tx "lock/leader"))))
      ;; Verify deterministic client idempotency GC selection
      (assert-eq "client-gc-expired"
                 ["old-c1"]
                 (lease/expired-client-ids [["old-c1" 10] ["fresh-c2" 995]] 1000 500 500))))
  (println "[phase-d] PASS D.2: deterministic version-based leases, renewal, expiry & client GC")

  ;; --- D.3 Resumable prefix changefeeds (watches, whole-version atomic DB-D4) ---
  (let [w1 (client/watch! conn v0 {:prefix "item/" :limit 3})]
    ;; All 5 item/a..e keys were committed in one atomic transaction; DB-D4 never splits a version.
    (assert-eq "watch-p1-atomic-count" 5 (count (:events w1)))
    (assert-eq "watch-p1-no-more" false (:has-more? w1))
    (assert-eq "watch-prefix-only" true (every? (fn [e] (clojure.string/starts-with? (:key e) "item/")) (:events w1)))
    ;; Commit two more separate transactions and verify version-boundary paging + resume
    (let [cur-v (:version (client/begin! conn))]
      (client/transact! conn (fn [tx] (client/put! tx "item/f" "val-f")))
      (client/transact! conn (fn [tx] (client/put! tx "item/g" "val-g")))
      (let [w2 (client/watch! conn cur-v {:prefix "item/" :limit 1})
            w3 (client/watch! conn (:next-version w2) {:prefix "item/" :limit 10})]
        (assert-eq "watch-paged-count" 1 (count (:events w2)))
        (assert-eq "watch-paged-more" true (:has-more? w2))
        (assert-eq "watch-resumed-key-1" "item/f" (:key (first (:events w2))))
        (assert-eq "watch-resumed-val-1" "val-f" (:value (first (:events w2))))
        (assert-eq "watch-resumed-key-2" "item/g" (:key (first (:events w3))))
        (assert-eq "watch-resumed-val-2" "val-g" (:value (first (:events w3)))))))
  (println "[phase-d] PASS D.3: resumable atomic prefix changefeeds / watches")

  ;; --- D.4 Ordered Tuple & Subspace layer ---
  (let [sub (tuple/subspace ["scores" 2026])
        nums [(- -9223372036854775807 1) -1000000 -1 0 1 42 1000000 9223372036854775807]
        ;; Round-trip strings with embedded NULs & booleans & nil
        mixed [nil false true -999 0 999 "hello\u0000world" "z"]]
    (assert-eq "tuple-roundtrip-mixed" mixed (tuple/unpack (tuple/pack mixed)))
    (client/transact! conn
      (fn [tx]
        (doseq [n (reverse nums)]
          (client/put! tx (tuple/subspace-pack sub [n (str "u-" n)]) (str n)))))
    (let [[s-from s-end] (tuple/subspace-range sub)
          scanned (client/transact! conn (fn [tx] (client/scan tx s-from s-end)))
          unpacked-nums (mapv (fn [[k _]] (first (tuple/subspace-unpack sub k))) scanned)]
      (assert-eq "tuple-signed-i64-order" nums unpacked-nums)))
  (println "[phase-d] PASS D.4: ordered tuple & subspace signed-i64 + NUL-string round-trip")
  (client/close! conn))
JANK
lein prove "$DIR/check_phase_d_client.jank"

echo "[phase-d] 2. Testing D.5 CLI CRUD (put/get/delete/scan/watch)..."
DB_NODES="$NODES_3" ./target/db put cli/greeting "hello-world" | grep -q ':ok'
DB_NODES="$NODES_3" ./target/db get cli/greeting | grep -q '"hello-world"'
DB_NODES="$NODES_3" ./target/db scan cli/ cli0 5 | grep -q 'cli/greeting'
DB_NODES="$NODES_3" ./target/db watch 0 cli/ 5 | grep -q 'cli/greeting'
DB_NODES="$NODES_3" ./target/db delete cli/greeting | grep -q ':ok'
DB_NODES="$NODES_3" ./target/db get cli/greeting | grep -q 'nil'
echo "[phase-d] PASS D.5a: CLI put/get/scan/watch/delete"

echo "[phase-d] 3. Testing D.5 HTTP/JSON KV gateway via curl..."
POST_RESP=$(curl -sf -X POST --data-binary 'json-val-1' "$LEADER_HTTP/kv?key=http/k1")
echo "[phase-d] POST /kv => $POST_RESP"
echo "$POST_RESP" | grep -q '"committed":true'

GET_RESP=$(curl -sf "$LEADER_HTTP/kv?key=http/k1")
echo "[phase-d] GET /kv => $GET_RESP"
echo "$GET_RESP" | grep -q '"value":"json-val-1"'

SCAN_RESP=$(curl -sf "$LEADER_HTTP/scan?from=http/&end=http0&limit=5")
echo "[phase-d] GET /scan => $SCAN_RESP"
echo "$SCAN_RESP" | grep -q '"http/k1"'

WATCH_RESP=$(curl -sf "$LEADER_HTTP/watch?from_version=0&prefix=http/&limit=5")
echo "[phase-d] GET /watch => $WATCH_RESP"
echo "$WATCH_RESP" | grep -q '"http/k1"'

DEL_RESP=$(curl -sf -X DELETE "$LEADER_HTTP/kv?key=http/k1")
echo "[phase-d] DELETE /kv => $DEL_RESP"
echo "$DEL_RESP" | grep -q '"committed":true'

HTTP_404=$(curl -s -o /dev/null -w '%{http_code}' "$LEADER_HTTP/kv?key=http/k1")
if [ "$HTTP_404" != "404" ]; then
  echo "[phase-d] FAIL: expected 404 after DELETE /kv, got $HTTP_404"
  exit 1
fi
curl -sf "$LEADER_HTTP/metrics" | grep -q 'db_applied_version'
echo "[phase-d] PASS D.5b: HTTP/JSON KV gateway (POST/GET/scan/watch/DELETE + /metrics)"
echo "[phase-d] ALL PHASE D LIVE VERIFICATION CHECKS PASSED!"
