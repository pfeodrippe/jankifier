#!/usr/bin/env bash
# End-to-end external consumer smoke test for io.github.pfeodrippe/{jankifier,jank2lean,raft,db}.
#
# Creates a completely standalone Leiningen jank project in a temporary directory outside
# this repository (with zero relative paths back to jankifier) and verifies:
#   1. Production execution without :dev (no jank2lean on classpath) using db.client (OpenSSL
#      via raft/db jank-build.bb), db.tuple, db.rows, and db.txn.
#   2. CLI Lean 4 proofs (`jank2lean.main`) over both user `src/` and `db` loaded from its JAR,
#      plus a negative proof check (`:expect :error`) to verify non-vacuity.
#   3. CIDER-compatible `lein repl` (`jank2lean.repl` + `jankifier.nrepl`) live nREPL eval,
#      in-process Lean proof checking (`l/check!`, `l/check-ns!`), and CIDER completions.
#
# Usage:
#   ./tools/verify-consumer-smoke.sh [--from-local | --from-clojars] [--version VERSION]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="--from-local"
VERSION="0.1.0-SNAPSHOT"

while [ $# -gt 0 ]; do
  case "$1" in
    --from-local|--from-clojars) MODE="$1"; shift ;;
    --version) VERSION="${2:?--version requires a value}"; shift 2 ;;
    *) echo "Usage: $0 [--from-local | --from-clojars] [--version VERSION]" >&2; exit 2 ;;
  esac
done

SANDBOX_FLAGS=()
if [ -n "${JANK_DISABLE_SANDBOX:-}" ]; then
  SANDBOX_FLAGS+=(--disable-sandbox)
fi

if [ "$MODE" = "--from-local" ]; then
  echo "=== [consumer-smoke] Installing local JARs ($VERSION) into ~/.m2 ==="
  for p in . jank2lean raft db; do
    (cd "$ROOT/$p" && lein install)
  done
else
  echo "=== [consumer-smoke] Clearing local ~/.m2 copies for $VERSION so Maven resolves from Clojars ==="
  for a in jankifier jank2lean raft db; do
    rm -rf "$HOME/.m2/repository/io/github/pfeodrippe/$a/$VERSION"
  done
fi

APP="$(mktemp -d /tmp/jank-consumer-smoke-XXXXXX)"
REPL_PID=""
cleanup() {
  exec 3>&- 2>/dev/null || true
  if [ -n "$REPL_PID" ]; then
    kill "$REPL_PID" 2>/dev/null || true
    wait "$REPL_PID" 2>/dev/null || true
  fi
  rm -rf "$APP"
}
trap cleanup EXIT

mkdir -p "$APP/src/my_app" "$APP/proofs/my_app/proof"

cat > "$APP/project.clj" <<EOF
(defproject my-app "0.1.0-SNAPSHOT"
  :description "Standalone external consumer of io.github.pfeodrippe/{jankifier,db,jank2lean}."
  :dependencies [[io.github.pfeodrippe/jankifier "$VERSION"]
                 [io.github.pfeodrippe/db "$VERSION"]]
  :plugins [[org.jank-lang/lein-jank "2026.11-1"]]
  :middleware [leiningen.jank/middleware]
  :source-paths ["src"]
  :main my-app.core
  :jank {:optimization-level 0
         :static? false}
  :profiles {:dev {:dependencies [[io.github.pfeodrippe/jank2lean "$VERSION"]]
                   :source-paths ["proofs"]}}
  :aliases {"repl"  ["run" "-m" "jank2lean.repl" "--"]
            "prove" ["run" "-m" "jank2lean.main" "--"]})
EOF

cat > "$APP/src/my_app/core.jank" <<'EOF'
(ns my-app.core
  (:require [db.client :as client]
            [db.tuple :as tuple]
            [db.rows :as rows]
            [db.txn :as txn]))

(cpp/raw "
#include <ctime>
extern \"C\" long consumer_mono_ns() {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return ts.tv_sec * 1000000000L + ts.tv_nsec;
}
")

(defn mono-ns
  "Reads real POSIX CLOCK_MONOTONIC via C++ — proved via jank2lean.posix with zero defcpp-model."
  []
  (cpp/consumer_mono_ns))

(defn make-user-key
  "Builds an ordered tuple key for a user record in the DB."
  [user-id]
  (tuple/pack ["users" user-id]))

(defn next-counter
  "Simple pure function proved in Lean 4 via jank2lean."
  [n]
  (inc n))

(defn -main [& _args]
  (let [k (make-user-key 42)
        decoded (tuple/unpack k)
        row (rows/newest [{:key k :version 2 :value "alice"}
                          {:key k :version 1 :value "old"}]
                         k 2)
        noop (txn/nothing)]
    (println "my-app.core OK:"
             {:decoded decoded
              :value (:value row)
              :noop-req (:request noop)
              :client-fn? (fn? client/connect)
              :next (next-counter 41)})))
EOF

cat > "$APP/proofs/my_app/proof/core_proof.jank" <<'EOF'
(ns my-app.proof.core-proof
  (:require [jank2lean :as l]
            [jank2lean.posix :as os]
            [my-app.core :as app]
            [db.tuple :as tuple]))

(l/defschema my-app.core/next-counter [[n :i64]] :i64)
(l/defschema my-app.core/mono-ns [] :i64)
(l/defschema db.tuple/flip-sign-u32 [[u :i64]] :i64)

(l/defthm next-counter-gt
  [[n :i64]]
  (< n (app/next-counter n))
  {:proof [(l/simp [app/next-counter]) l/omega]})

(l/defthm mono-ns-nondecreasing
  [[w :world]]
  (>= (l/result w (app/mono-ns)) (os/mono-ns w))
  {:proof [(os/posix-auto app/mono-ns)]})

(l/defthm flip-sign-involutive
  [[u :i64]]
  (l/given [_ [(<= 0 u) "unsigned 32-bit input is non-negative"]
            _ [(< u 4294967296) "unsigned 32-bit input fits below 2^32"]]
    (= (tuple/flip-sign-u32 (tuple/flip-sign-u32 u)) u))
  {:proof [(l/simp [tuple/flip-sign-u32]) l/omega]})

(l/defthm next-counter-not-less-negative
  [[n :i64]]
  (< (app/next-counter n) n)
  {:proof [(l/simp [app/next-counter]) l/omega]
   :expect :error})
EOF

if [ "$MODE" = "--from-clojars" ]; then
  echo "=== [consumer-smoke] Resolving $VERSION from live Clojars (with propagation retries) ==="
  resolved=0
  for attempt in $(seq 1 10); do
    if (cd "$APP" && lein with-profile +dev deps); then
      resolved=1
      break
    fi
    echo "Attempt $attempt/10: waiting 15s for Clojars artifacts ($VERSION) to propagate..."
    sleep 15
  done
  if [ "$resolved" -ne 1 ]; then
    echo "ERROR: could not resolve io.github.pfeodrippe/{jankifier,jank2lean,raft,db} $VERSION from Clojars" >&2
    exit 1
  fi
fi

echo "=== [1/3] Production run without :dev (no jank2lean, exercises db.client + OpenSSL) ==="
PROD_OUT="$(cd "$APP" && lein with-profile -dev run ${SANDBOX_FLAGS[@]+"${SANDBOX_FLAGS[@]}"})"
echo "$PROD_OUT"
echo "$PROD_OUT" | grep -Fq 'my-app.core OK: {:decoded [users 42], :value alice, :noop-req -1, :client-fn? true, :next 42}'

echo "=== [2/3] CLI Lean 4 proofs over src/ AND db JAR (+ negative mutant) ==="
mkdir -p "$APP/tools"
cat > "$APP/tools/manifest.txt" <<'EOF'
proofs/my_app/proof/core_proof.jank
@check my-app.proof.core-proof
EOF
PROVE_OUT="$(cd "$APP" && lein run ${SANDBOX_FLAGS[@]+"${SANDBOX_FLAGS[@]}"} -m jank2lean.main -- --manifest tools/manifest.txt)"
echo "$PROVE_OUT"
echo "$PROVE_OUT" | grep -Fq '[check] my-app.proof.core-proof/next-counter-gt :ok as expected'
echo "$PROVE_OUT" | grep -Fq '[check] my-app.proof.core-proof/mono-ns-nondecreasing :ok as expected'
echo "$PROVE_OUT" | grep -Fq '[check] my-app.proof.core-proof/flip-sign-involutive :ok as expected'
echo "$PROVE_OUT" | grep -Fq '[check] my-app.proof.core-proof/next-counter-not-less-negative :error as expected'

echo "=== [3/3] CIDER jack-in / lein repl + live nREPL eval ==="
mkfifo "$APP/repl.fifo"
(cd "$APP" && exec lein run ${SANDBOX_FLAGS[@]+"${SANDBOX_FLAGS[@]}"} -m jank2lean.repl -- < "$APP/repl.fifo" > "$APP/repl.log" 2>&1) &
REPL_PID=$!
exec 3>"$APP/repl.fifo"

for _ in $(seq 1 120); do
  if [ -s "$APP/.nrepl-port" ]; then
    break
  fi
  if ! kill -0 "$REPL_PID" 2>/dev/null; then
    echo "ERROR: REPL exited before writing .nrepl-port:" >&2
    cat "$APP/repl.log" >&2
    exit 1
  fi
  sleep 0.5
done

if [ ! -s "$APP/.nrepl-port" ]; then
  echo "ERROR: Timed out waiting for .nrepl-port:" >&2
  cat "$APP/repl.log" >&2
  exit 1
fi

PORT="$(cat "$APP/.nrepl-port")"
echo "nREPL listening on port $PORT"
sleep 0.5

nrepl() {
  python3 "$ROOT/jank2lean/tools/nrepl-eval.py" --port "$PORT" "$@"
}

nrepl '(require (quote [my-app.core :as app]) (quote [db.tuple :as tuple]))'
APP_RES="$(nrepl '{:key (tuple/unpack (app/make-user-key 42)) :next (app/next-counter 41)}')"
echo "nREPL app eval: $APP_RES"
echo "$APP_RES" | grep -Fq '{:key ["users" 42], :next 42}'

nrepl '(require (quote [jank2lean :as l]) (quote [my-app.proof.core-proof :as p]))'
CHK_RES="$(nrepl '(:status (l/check! p/flip-sign-involutive))')"
echo "nREPL l/check!: $CHK_RES"
echo "$CHK_RES" | grep -Fq ':ok'

NS_RES="$(nrepl '(mapv (juxt :name :status) (l/check-ns! (quote my-app.proof.core-proof)))')"
echo "nREPL l/check-ns!: $NS_RES"
echo "$NS_RES" | grep -Fq '[my-app.proof.core-proof/next-counter-gt :ok]'
echo "$NS_RES" | grep -Fq '[my-app.proof.core-proof/flip-sign-involutive :ok]'

nrepl '(require (quote [jankifier.nrepl :as jn]))'
COMP_RES="$(nrepl '(mapv :candidate (jn/completions (the-ns (quote my-app.core)) "make-"))')"
echo "nREPL CIDER completions: $COMP_RES"
echo "$COMP_RES" | grep -Fq '"make-user-key"'

echo "=== CONSUMER_SMOKE_PASS ($MODE $VERSION) ==="
