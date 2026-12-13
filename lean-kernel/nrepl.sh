#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

LEAN="${LEAN:-/Users/pfeodrippe/dev/lean4/build/release/stage1/bin/lean}"
export LEAN_PATH="$PWD${LEAN_PATH:+:$LEAN_PATH}"

exec "$LEAN" --load-dynlib="$PWD/libjank_embed.dylib" --run JankNRepl.lean "$@"
