#!/usr/bin/env bash
# Run the full proof manifest and check every result against
# tools/expected-status.txt. Exit status is non-zero on any unexpected result.
set -uo pipefail
cd "$(dirname "$0")/.."
LEAN="${LEAN:-/Users/pfeodrippe/dev/lean4/build/release/stage1/bin/lean}"
mkdir -p target
LOG=target/jankprove.log
start=$(date +%s)
LEAN_PATH="$PWD" "$LEAN" --load-dynlib="$PWD/libjank_embed.dylib" --run JankProve.lean > "$LOG" 2>&1
code=$?
echo "JankProve exit=$code seconds=$(( $(date +%s) - start ))"
python3 tools/timing.py "$LOG" target/file-times.csv
python3 tools/check_results.py "$LOG" tools/expected-status.txt
check=$?
[ "$code" -eq 0 ] && [ "$check" -eq 0 ]
