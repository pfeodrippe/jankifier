#!/usr/bin/env bash
# The REPL of the project this is run in, with the cards window: `../jank2lean/tools/cards.sh`.
# Connect your editor to the port in .nrepl-port, then `(require '[jank2lean.cards :as lc])`
# and `(lc/replay! some-theorem)`. Arguments go to the window (`--hidden`, `--scale 2`).
# The first start compiles Dear ImGui: as C++17, by the Command Line Tools, and outside
# jank-build's sandbox (its build asks Homebrew where GLFW is).
set -euo pipefail
viz="$(cd "$(dirname "$0")/../viz" && pwd)"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}
export CXXFLAGS=${CXXFLAGS:--std=c++17}
rm -f .nrepl-port
exec lein update-in :source-paths conj "\"$viz\"" \
  -- update-in :dependencies conj '[io.github.pfeodrippe/cards "0.1.0-SNAPSHOT"]' \
  -- run --disable-sandbox -m jank2lean.cards -- "$@"
