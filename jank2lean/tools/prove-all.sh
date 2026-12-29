#!/usr/bin/env bash
# Prove everything in the tools/manifest.txt of the project this is run in
# (`@check ns` Lean proofs and `@test ns` clojure.test suites) for CI and
# final full-suite verification. For interactive proof iteration, use
# `lein repl` with `(l/check! ...)` / `(l/explain ...)`.
#   `../jank2lean/tools/prove-all.sh --jobs 6`
#   --jobs N      processes at a time (6)
#   --no-cache    without the checks cached in target/lean-cache
exec python3 "$(dirname "$0")/prove-parallel.py" "$@"
