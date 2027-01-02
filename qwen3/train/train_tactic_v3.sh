#!/usr/bin/env bash
set -euo pipefail

ROOT="/Users/pfeodrippe/dev/jankifier/qwen3"
BASE_MODEL="${BASE_MODEL:-$ROOT/models/hf-goedel-prover-v2-8b}"
ADAPTER_DIR="${ADAPTER_DIR:-$ROOT/train/adapters/goedel-8b-tactic-v3}"
FUSED_DIR="${FUSED_DIR:-$ROOT/train/fused/goedel-8b-tactic-v3}"
OUT_QWEN3="${OUT_QWEN3:-$ROOT/models/goedel-prover-v2-8b-tactic-v3-q4.qwen3}"

echo "=== [1/3] Training Iteration 4 Lean 4 tactic + error-repair LoRA (warm-started from Iter 3) ==="
rm -rf "$ADAPTER_DIR"
uv run --with mlx-lm python3 -m mlx_lm lora -c "$ROOT/train/lora_tactic_v3.yaml"

echo "=== [2/3] Fusing LoRA adapter into BF16 weights ==="
rm -rf "$FUSED_DIR"
uv run --with mlx-lm python3 -m mlx_lm fuse \
  --model "$BASE_MODEL" \
  --adapter-path "$ADAPTER_DIR" \
  --save-path "$FUSED_DIR"

echo "=== [3/3] Converting fused BF16 weights to zero-copy Q4_64 .qwen3 ==="
"$ROOT/bin/qwen3" convert "$FUSED_DIR" "$OUT_QWEN3" 2>&1 | grep -v "dyld\["

echo "=== Cleaning up intermediate fused BF16 weights ==="
rm -rf "$FUSED_DIR"

ls -lh "$OUT_QWEN3"
