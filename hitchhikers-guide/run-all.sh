#!/usr/bin/env bash
set -euo pipefail

# Runs and machine-checks all 14 chapters of The Hitchhiker's Guide to Logical
# Verification (2025 Desktop Edition) in idiomatic jank2lean against Lean 4.
# Exits non-zero if ANY live execution check or Lean 4 proof fails.

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
LK="$ROOT/lean-kernel"
LEAN="${LEAN:-/Users/pfeodrippe/dev/lean4/build/release/stage1/bin/lean}"
JOBS="${JOBS:-4}"

export LEAN_PATH="$LK"

run_batch() {
  local label="$1"
  shift
  echo "=== Running $label ==="
  (cd "$LK" && "$LEAN" --load-dynlib="$LK/libjank_embed.dylib" --run tools/JankTry.lean "$@")
}

# Batch 1: Part I (Basics — Chapters 1–4)
run_batch "Part I (Ch 01-04)" \
  "$SCRIPT_DIR/src/hitchhikers/ch01_types_and_terms.jank" "@run hitchhikers.ch01-types-and-terms" \
  "$SCRIPT_DIR/src/hitchhikers/ch02_programs_and_theorems.jank" "@run hitchhikers.ch02-programs-and-theorems" \
  "$SCRIPT_DIR/src/hitchhikers/ch03_backward_proofs.jank" "@run hitchhikers.ch03-backward-proofs" \
  "$SCRIPT_DIR/src/hitchhikers/ch04_forward_proofs.jank" "@run hitchhikers.ch04-forward-proofs" &
pid1=$!

# Batch 2: Part II (Functional-Logic Programming — Chapters 5–8)
run_batch "Part II (Ch 05-08)" \
  "$SCRIPT_DIR/src/hitchhikers/ch05_functional_programming.jank" "@run hitchhikers.ch05-functional-programming" \
  "$SCRIPT_DIR/src/hitchhikers/ch06_inductive_predicates.jank" "@run hitchhikers.ch06-inductive-predicates" \
  "$SCRIPT_DIR/src/hitchhikers/ch07_effectful_programming.jank" "@run hitchhikers.ch07-effectful-programming" \
  "$SCRIPT_DIR/src/hitchhikers/ch08_metaprogramming.jank" "@run hitchhikers.ch08-metaprogramming" &
pid2=$!

# Batch 3: Part III (Program Semantics — Chapters 9–11)
run_batch "Part III (Ch 09-11)" \
  "$SCRIPT_DIR/src/hitchhikers/ch09_operational_semantics.jank" "@run hitchhikers.ch09-operational-semantics" \
  "$SCRIPT_DIR/src/hitchhikers/ch10_hoare_logic.jank" "@run hitchhikers.ch10-hoare-logic" \
  "$SCRIPT_DIR/src/hitchhikers/ch11_denotational_semantics.jank" "@run hitchhikers.ch11-denotational-semantics" &
pid3=$!

# Batch 4: Part IV (Mathematics — Chapters 12–14)
run_batch "Part IV (Ch 12-14)" \
  "$SCRIPT_DIR/src/hitchhikers/ch12_logical_foundations.jank" "@run hitchhikers.ch12-logical-foundations" \
  "$SCRIPT_DIR/src/hitchhikers/ch13_mathematical_structures.jank" "@run hitchhikers.ch13-mathematical-structures" \
  "$SCRIPT_DIR/src/hitchhikers/ch14_rational_and_real_numbers.jank" "@run hitchhikers.ch14-rational-and-real-numbers" &
pid4=$!

rc=0
wait $pid1 || rc=1
wait $pid2 || rc=1
wait $pid3 || rc=1
wait $pid4 || rc=1

if [ "$rc" -ne 0 ]; then
  echo "HITCHHIKERS-GUIDE: FAILED"
  exit 1
fi
echo "HITCHHIKERS-GUIDE: ALL 14 CHAPTERS VERIFIED GREEN (standard Lean axioms only, zero sorry)"
