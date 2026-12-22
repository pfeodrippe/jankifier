#!/usr/bin/env bash
# Evaluate jank files and prove what they check: ./tools/prove.sh dep1.jank ... probe.jank
# Entries run in order, in one process: a .jank file, `@run ns` (its run-checks!) or
# `@eval form`.
set -euo pipefail
cd "$(dirname "$0")/.."
exec lein run -m jank2lean.main -- "$@"
