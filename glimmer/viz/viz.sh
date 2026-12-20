#!/usr/bin/env bash
# Launches the macOS cards window for Muse Glimmer 1.5 30B.
# Writes its built-in jank nREPL port to .nrepl-port; connect from the remote
# GPU jank REPL via `(llm.cards-bridge/connect! "<mac-tailscale-ip>" <port>)`.
set -euo pipefail
cd "$(dirname "$0")"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}
export CXXFLAGS=${CXXFLAGS:--std=c++17}
rm -f .nrepl-port
lein=(lein)
if [ -n "${VIZ_OFFLINE:-}" ]; then
  lein+=(-o)
fi
exec "${lein[@]}" run --disable-sandbox -- "$@"
