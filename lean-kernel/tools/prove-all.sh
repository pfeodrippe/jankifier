#!/usr/bin/env bash
# Run the full proof manifest and check every result against
# tools/expected-status.txt. Exit status is non-zero on any unexpected result.
# Pass --no-cache to bypass the on-disk content-addressed check cache.
set -uo pipefail
cd "$(dirname "$0")/.."
for arg in "$@"; do
  case "$arg" in
    --no-cache) export JANK2LEAN_NO_DISK_CACHE=1 ;;
  esac
done
LEAN="${LEAN:-/Users/pfeodrippe/dev/lean4/build/release/stage1/bin/lean}"
if [ ! -f JankHost.olean ] || [ JankHost.lean -nt JankHost.olean ]; then
  LEAN_PATH="$PWD" "$LEAN" -o "$PWD/JankHost.olean" "$PWD/JankHost.lean" || exit 1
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
[ "$code" -eq 0 ] && [ "$check" -eq 0 ]
