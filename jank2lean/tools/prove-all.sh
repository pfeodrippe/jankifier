#!/usr/bin/env bash
# Prove everything in the tools/manifest.txt of the project this is run in
# (`@check ns` Lean proofs and `@test ns` clojure.test suites):
#   `../jank2lean/tools/prove-all.sh --jobs 6`
#   --jobs N      processes at a time (6)
#   --only A,B    just these shards, comparing nothing
#   --no-cache    without the checks cached in target/lean-cache
exec python3 "$(dirname "$0")/prove-parallel.py" "$@"
