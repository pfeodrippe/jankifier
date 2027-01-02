#!/usr/bin/env bash
set -euo pipefail

# Upload a fine-tuned jank2lean Q4_64 .qwen3 model + MLX LoRA adapter + model card to Hugging Face.
# Usage:
#   HF_REPO=pfeodrippe/goedel-prover-v2-8b-jank2lean bash qwen3/train/upload_hf.sh

ROOT="/Users/pfeodrippe/dev/jankifier/qwen3"
HF_REPO="${HF_REPO:-pfeodrippe/goedel-prover-v2-8b-jank2lean}"
MODEL_QWEN3="${MODEL_QWEN3:-$ROOT/models/goedel-prover-v2-8b-tactic-v2-q4.qwen3}"
ADAPTER_DIR="${ADAPTER_DIR:-$ROOT/train/adapters/goedel-8b-tactic-v2}"
MODEL_CARD="${MODEL_CARD:-$ROOT/train/HF_MODEL_CARD.md}"
COMMIT_MSG="${COMMIT_MSG:-Upload fine-tuned jank2lean Q4_64 weights, MLX LoRA adapter, and model card}"

STAGE="$(mktemp -d /tmp/hf_upload_jank2lean.XXXXXX)"
trap 'rm -rf "$STAGE"' EXIT

mkdir -p "$STAGE/adapter"
cp "$MODEL_CARD" "$STAGE/README.md"
ln "$MODEL_QWEN3" "$STAGE/goedel-prover-v2-8b-jank2lean-q4.qwen3"
ln "$ADAPTER_DIR/adapters.safetensors" "$STAGE/adapter/adapters.safetensors"
ln "$ADAPTER_DIR/adapter_config.json" "$STAGE/adapter/adapter_config.json"

uvx --from huggingface_hub hf repos create "$HF_REPO" --type model --exist-ok
uvx --from huggingface_hub hf upload "$HF_REPO" "$STAGE" . \
  --repo-type model \
  --commit-message "$COMMIT_MSG"
