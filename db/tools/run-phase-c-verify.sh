#!/usr/bin/env bash
# Live Phase C verification & benchmarks:
#   C.1 Per-SST Bloom filter + generational LRU block cache benchmark
#   C.2 Native liblz4 SST block & Raft frame compression round-trip + corruption check
#   C.3 Live 3-node follower read routing (`:read-from :follower` & `:stale-ok true`),
#       incremental backups (`backup-inc` reusing immutable `.rows`), and `verify-backup`!
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -x ./target/db ]; then
  echo "[phase-c] target/db missing; run 'lein compile' first"
  exit 1
fi

DIR=$(mktemp -d /tmp/jank-phase-c-XXXXXX)
PIDS=()
cleanup() {
  for p in "${PIDS[@]}"; do
    kill -9 "$p" 2>/dev/null || true
  done
  rm -rf "$DIR"
}
trap cleanup EXIT

echo "[phase-c] 1. Running Bloom filter + block cache + native liblz4 benchmarks..."
PHASE_C_DIR="$DIR/bench" lein prove tools/phase_c_bench.jank

echo "[phase-c] 2. Starting 3-node live cluster for follower read routing & incremental backups..."
node_spec() { echo "$1:127.0.0.1:$((19630 + $1)):$((19730 + $1))"; }
NODES_3="$(node_spec 1),$(node_spec 2),$(node_spec 3)"
for n in 1 2 3; do
  DB_NODE=$n DB_NODES="$NODES_3" DB_DIR="$DIR/node-$n" ./target/db new
done
for n in 1 2 3; do
  env DB_NODE=$n DB_NODES="$NODES_3" DB_DIR="$DIR/node-$n" \
      DB_HTTP_PORT="$((19750 + n))" DB_ELECTION_TIMEOUT_MS="$((1000 + n * 250))" \
      ./target/db >> "$DIR/node-$n.log" 2>&1 &
  PIDS+=($!)
done

LEADER=""
for _ in $(seq 80); do
  for n in 1 2 3; do
    if curl -sf "http://127.0.0.1:$((19750 + n))/metrics" 2>/dev/null | grep -q 'raft_role{.* 2$'; then
      LEADER="$n"
      break 2
    fi
  done
  sleep 0.1
done
if [ -z "$LEADER" ]; then
  echo "[phase-c] FAIL: no leader elected"
  exit 1
fi
echo "[phase-c] Leader elected: node-$LEADER"

# Run live follower-read routing + stale-ok + write/flush + incremental backup check
cat > "$DIR/check_phase_c_live.jank" <<'JANK'
(ns phase-c-live
  (:require [db.backup :as backup]
            [db.client :as client]
            [db.disk :as disk]
            [raft.durable :as durable]))

(defn assert-eq [label e a]
  (when (not= e a)
    (throw (ex-info (str "FAIL [" label "]: expected " (pr-str e) " got " (pr-str a)) {}))))

(let [addrs [["127.0.0.1" 19731] ["127.0.0.1" 19732] ["127.0.0.1" 19733]]
      writer (client/connect addrs {:timeout 10000})
      follower-reader (client/connect addrs {:timeout 10000 :read-from :follower})
      stale-reader (client/connect addrs {:timeout 10000 :read-from :follower :stale-ok true})
      bkp-dir (cpp/getenv "PHASE_C_BKP")]
  ;; Write batch 1
  (client/transact! writer
    (fn [tx]
      (doseq [i (range 40)]
        (client/put! tx (str "k-" i) (str "v1-" i)))))
  ;; Verify strictly-serializable follower-routed read & scan
  (let [got (client/transact! follower-reader
              (fn [tx]
                [(client/get tx "k-0")
                 (client/get tx "k-39")
                 (count (client/scan tx "k-" "k-z"))]))]
    (assert-eq "follower-read-0" "v1-0" (nth got 0))
    (assert-eq "follower-read-39" "v1-39" (nth got 1))
    (assert-eq "follower-scan-cnt" 40 (nth got 2)))
  ;; Verify bounded-staleness read-only query succeeds without leader :begin
  (let [stale-res (client/transact! stale-reader
                    (fn [tx] (client/get tx "k-15")))]
    (println "[phase-c-live] stale-ok follower read k-15 =" (pr-str stale-res)))
  ;; Full backup into bkp-dir
  (let [v1 (:version (client/begin! writer))
        b1 (backup/backup! writer v1 bkp-dir)
        chk1 (backup/verify-backup! bkp-dir)]
    (assert-eq "verify-b1-ok" true (:ok chk1))
    (println "[phase-c-live] Full backup verified:" (pr-str chk1))
    ;; Write batch 2 and take incremental backup into the SAME bkp-dir!
    (client/transact! writer
      (fn [tx]
        (doseq [i (range 40 60)]
          (client/put! tx (str "k-" i) (str "v2-" i)))))
    (let [v2 (:version (client/begin! writer))
          inc-res (backup/incremental-backup! writer v2 bkp-dir)
          chk2 (backup/verify-backup! bkp-dir)]
      (println "[phase-c-live] Incremental backup result:" (pr-str inc-res))
      (println "[phase-c-live] Incremental backup verified:" (pr-str chk2))
      (assert-eq "verify-b2-ok" true (:ok chk2))
      (when-not (>= (:reused-files inc-res) 1)
        (throw (ex-info "Expected incremental backup to reuse >= 1 immutable SST file!" inc-res)))
      ;; Corrupt 1 byte of the first .rows file and confirm verify-backup! rejects it!
      (let [first-rows (first (map (fn [f] (str bkp-dir "/" f))
                                   (filter (fn [f] (clojure.string/ends-with? f ".rows"))
                                           (clojure.string/split-lines (disk/names-in disk/os-disk bkp-dir)))))
            raw (durable/read-file disk/os-disk first-rows)
            corrupt (str (subs raw 0 10) (if (= (subs raw 10 11) "A") "B" "A") (subs raw 11))]
        (durable/write-to! disk/os-disk first-rows false corrupt)
        (let [caught? (try (backup/verify-backup! bkp-dir) false (catch cpp/jank.runtime.object_ref _ true))]
          (assert-eq "verify-catches-corrupt" true caught?)))))
  (client/close! writer)
  (client/close! follower-reader)
  (client/close! stale-reader)
  (println "[phase-c-live] PASS C.3: follower read routing, stale-ok reads, incremental backup reuse & verify-backup corruption detection!"))
JANK
PHASE_C_BKP="$DIR/bkp" lein prove "$DIR/check_phase_c_live.jank"
echo "[phase-c] ALL PHASE C LIVE VERIFICATION CHECKS PASSED!"
