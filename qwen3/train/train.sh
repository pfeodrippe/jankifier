#!/usr/bin/env bash
set -euo pipefail

# End-to-end local Apple Silicon training pipeline for jank2lean Lean 4 proving:
#   1. Exports verified (goal -> proof) pairs from raw exports + lean-cache
#   2. Trains a rank-16 BF16 LoRA adapter on Goedel-Prover-V2-8B via MLX Metal
#   3. Fuses the adapter back into BF16 safetensors
#   4. Converts fused BF16 weights into zero-copy Q4_64 `.qwen3` for in-process jank!

ROOT="/Users/pfeodrippe/dev/jankifier/qwen3"
BASE_MODEL="${BASE_MODEL:-$ROOT/models/hf-goedel-prover-v2-8b}"
ADAPTER_DIR="${ADAPTER_DIR:-$ROOT/train/adapters/goedel-8b-jank2lean}"
FUSED_DIR="${FUSED_DIR:-$ROOT/train/fused/goedel-8b-jank2lean}"
OUT_QWEN3="${OUT_QWEN3:-$ROOT/models/goedel-prover-v2-8b-jank2lean-q4.qwen3}"

echo "=== [1/4] Exporting jank2lean SFT dataset (exact BPE token filtering) ==="
uv run --with "tokenizers==0.21.4" python3 "$ROOT/train/export_dataset.py"

echo "=== [2/4] Training BF16 LoRA on Apple Metal via mlx-lm ==="
rm -rf "$ADAPTER_DIR"
uv run --with mlx-lm python3 -m mlx_lm lora -c "$ROOT/train/lora_config.yaml"

echo "=== [3/4] Fusing LoRA adapter into BF16 weights ==="
rm -rf "$FUSED_DIR"
uv run --with mlx-lm python3 -m mlx_lm fuse \
  --model "$BASE_MODEL" \
  --adapter-path "$ADAPTER_DIR" \
  --save-path "$FUSED_DIR"

echo "=== [4/4] Converting fused BF16 weights to zero-copy Q4_64 .qwen3 ==="
"$ROOT/bin/qwen3" convert "$FUSED_DIR" "$OUT_QWEN3" 2>&1 | grep -v "dyld\["

echo "=== Cleaning up intermediate fused BF16 weights (adapter kept at $ADAPTER_DIR) ==="
rm -rf "$FUSED_DIR"

echo "DONE! Ready to load in-process from jank via:"
echo "  (llm/open \"$OUT_QWEN3\")"
ls -lh "$OUT_QWEN3"
