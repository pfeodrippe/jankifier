#!/usr/bin/env bash
# Multi-process real-hardware OS soak script for AOT `raft/target/raft` and `db/target/db`.
# Exercises real kernel TCP/mTLS, SIGHUP cert reload, SIGKILL/SIGSTOP crashes, torn WALs,
# Elle strict-serializability checking, dynamic membership, live backup/restore, disk-full
# guardrail, and HTTP/JSON KV + Prometheus endpoints.
#
# Defaults to a compact full-coverage run (`SOAK_SECONDS=45`); set `SOAK_SECONDS=86400`
# (or `259200` for 72h) for overnight multi-day runs.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SOAK_SECONDS="${SOAK_SECONDS:-45}"
CLIENTS="${CLIENTS:-6}"

echo "[soak-os] Ensuring AOT target/raft and target/db exist..."
if [ ! -x "$ROOT/raft/target/raft" ]; then
  (cd "$ROOT/raft" && lein compile)
fi
if [ ! -x "$ROOT/db/target/db" ]; then
  (cd "$ROOT/db" && lein compile)
fi

echo "[soak-os] 1/7: Raft live multi-process production chaos (mTLS + SIGHUP + SIGKILL + torn WAL)..."
(cd "$ROOT/raft" && ./tools/raft-prod-chaos.sh)

echo "[soak-os] 2/7: DB live multi-process fault soak (${SOAK_SECONDS}s, ${CLIENTS} clients) + Elle..."
(cd "$ROOT/db" && ./tools/run-under-faults.sh "$SOAK_SECONDS" "$CLIENTS")

echo "[soak-os] 3/7: DB live dynamic membership add/remove under traffic..."
(cd "$ROOT/db" && ./tools/run-with-new-nodes.sh)

echo "[soak-os] 4/7: DB live online backup & restore into new cluster..."
(cd "$ROOT/db" && ./tools/run-with-a-backup.sh)

echo "[soak-os] 5/7: Differential C++ wrapper verification (POSIX/OpenSSL/statvfs/SAN)..."
(cd "$ROOT/db" && ./tools/run-cpp-diff-tests.sh)

echo "[soak-os] 6/7: Phase B/C/D live verification suites (handoff, HTTP metrics, Bloom/LZ4, follower reads, HTTP/JSON KV, CLI)..."
(cd "$ROOT/db" && ./tools/run-phase-b-verify.sh)
(cd "$ROOT/db" && ./tools/run-phase-c-verify.sh)
(cd "$ROOT/db" && ./tools/run-phase-d-verify.sh)

echo "[soak-os] 7/8: Live CI Mach-O/ELF64/LLVM .ll binary ingestion verification..."
"$ROOT/tools/verify-live-binary-ingest.sh"

echo "[soak-os] 8/8: ALL REAL-HARDWARE OS SOAK CHECKS PASSED!"
