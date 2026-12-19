#!/usr/bin/env bash
# Run the full proof manifest and check every result against
# tools/expected-status.txt. Exit status is non-zero on any unexpected result.
# Flags:
#   --no-cache       Bypass the on-disk content-addressed check cache.
#   --jobs N / -j N  Run manifest shards in parallel across N workers.
set -uo pipefail
cd "$(dirname "$0")/.."
JOBS=1
EXTRA_ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --no-cache)
      export JANK2LEAN_NO_DISK_CACHE=1
      EXTRA_ARGS+=("--no-cache")
      shift ;;
    --jobs|-j)
      JOBS="${2:-6}"
      shift 2 ;;
    *) shift ;;
  esac
done
LEAN="${LEAN:-/Users/pfeodrippe/dev/lean4/build/release/stage1/bin/lean}"
if [ ! -f JankHost.olean ] || [ JankHost.lean -nt JankHost.olean ]; then
  LEAN_PATH="$PWD" "$LEAN" -o "$PWD/JankHost.olean" "$PWD/JankHost.lean" || exit 1
fi
if [ "$JOBS" -gt 1 ]; then
  if [ "${#EXTRA_ARGS[@]}" -gt 0 ]; then
    exec python3 tools/prove-parallel.py --jobs "$JOBS" "${EXTRA_ARGS[@]}"
  else
    exec python3 tools/prove-parallel.py --jobs "$JOBS"
  fi
fi
mkdir -p target
LOG=target/jankprove.log
start=$(date +%s)
LEAN_PATH="$PWD" "$LEAN" --load-dynlib="$PWD/libjank_embed.dylib" --run JankProve.lean > "$LOG" 2>&1
code=$?
echo "JankProve exit=$code seconds=$(( $(date +%s) - start ))"
grep '^\[disk-cache\]' "$LOG" | tail -1 || true
python3 tools/timing.py "$LOG" target
python3 tools/check_results.py "$LOG" tools/expected-status.txt
check=$?
rm -rf /tmp/raft-smoke-* /tmp/raft-durable-* /tmp/raft-tls-* /tmp/raft-tcp-* /tmp/raft-soak-* /tmp/raft-prod-soak-* /tmp/raft-chaos-* /tmp/raft-auth-* /tmp/raft-client-* /tmp/raft-lin-* /tmp/raft-runtime-* /tmp/raft-bench-* /tmp/raft-server-*.edn /tmp/raft-wal-fault-* 2>/dev/null || true
[ "$code" -eq 0 ] && [ "$check" -eq 0 ]
