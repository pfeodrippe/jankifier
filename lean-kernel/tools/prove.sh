#!/usr/bin/env bash
# Evaluate jank files inside Lean: ./tools/prove.sh dep1.jank ... probe.jank
# Every file is loaded in order after the jank2lean runtime.
set -euo pipefail
cd "$(dirname "$0")/.."
LEAN="${LEAN:-/Users/pfeodrippe/dev/lean4/build/release/stage1/bin/lean}"
LEAN_PATH="$PWD" exec "$LEAN" --load-dynlib="$PWD/libjank_embed.dylib" --run tools/JankTry.lean "$@"
