#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Launch Muse Glimmer 1.5 Native Blackwell NVFP4 (QAD) + DFlash-2 on Google Colab G4 (RTX PRO 6000 96GB)
# in two modes:
#   --mode tunnel  (default): start vLLM + authenticated Cloudflare quick-tunnel for jankifier/harness-private/drive.py
#   --mode bench:             run the local colab-eval benchmark suite (NVFP4 + DFlash-2, optionally vs Inkling-2-Mini)
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
MODE="tunnel"
VARIANTS="glimmer15-nvfp4-dflash"
EFFORT="high"
PORT="${VLLM_PORT:-8000}"
API_KEY="${COLAB_API_KEY:-$(python3 -c 'import secrets; print("colab-" + secrets.token_urlsafe(18))')}"
GPU_UTIL="${GPU_UTIL:-0.85}"
MAX_MODEL_LEN="${MAX_MODEL_LEN:-262144}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode) MODE="$2"; shift 2 ;;
    --variant|--variants) VARIANTS="$2"; shift 2 ;;
    --effort) EFFORT="$2"; shift 2 ;;
    --port) PORT="$2"; shift 2 ;;
    --api-key) API_KEY="$2"; shift 2 ;;
    --max-model-len) MAX_MODEL_LEN="$2"; shift 2 ;;
    -h|--help)
      sed -n '2,10p' "$0"
      echo "Variants: glimmer15-nvfp4-dflash (default), glimmer15-nvfp4, inkling2-mini"
      exit 0 ;;
    *) echo "Unknown arg: $1" >&2; exit 2 ;;
  esac
done

ensure_deps() {
  nvidia-smi --query-gpu=name,memory.total --format=csv,noheader || true
  if ! command -v vllm >/dev/null 2>&1; then
    echo "[setup] Installing vLLM (with muse_glimmer + NVFP4 Blackwell support)..."
    pip install -q --upgrade vllm huggingface_hub
  fi
  if [[ "$MODE" == "tunnel" ]] && ! command -v cloudflared >/dev/null 2>&1; then
    echo "[setup] Installing cloudflared for HTTPS tunnel..."
    curl -fsSL -o /usr/local/bin/cloudflared \
      https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64
    chmod +x /usr/local/bin/cloudflared
  fi
}

vllm_args_for() {
  local variant="$1"
  case "$variant" in
    glimmer15-nvfp4-dflash)
      MODEL_ID="meta-models/Muse-Glimmer-1.5-30B-NVFP4"
      VLLM_EXTRA=(
        --generation-config auto
        --max-model-len "$MAX_MODEL_LEN"
        --tensor-parallel-size 1
        --gpu-memory-utilization "$GPU_UTIL"
        --enable-auto-tool-choice
        --tool-call-parser muse_glimmer
        --reasoning-parser muse_glimmer
        --max-num-seqs 32
        --speculative-config '{"method":"dflash","model":"meta-models/Muse-Glimmer-1.5-30B-assistant","num_speculative_tokens":15}'
      )
      ;;
    glimmer15-nvfp4)
      MODEL_ID="meta-models/Muse-Glimmer-1.5-30B-NVFP4"
      VLLM_EXTRA=(
        --generation-config auto
        --max-model-len "$MAX_MODEL_LEN"
        --tensor-parallel-size 1
        --gpu-memory-utilization "$GPU_UTIL"
        --enable-auto-tool-choice
        --tool-call-parser muse_glimmer
        --reasoning-parser muse_glimmer
        --max-num-seqs 32
      )
      ;;
    inkling2-mini)
      MODEL_ID="thinkingmachines/Inkling-2-Mini"
      VLLM_EXTRA=(
        --max-model-len "$MAX_MODEL_LEN"
        --tensor-parallel-size 1
        --gpu-memory-utilization "$GPU_UTIL"
        --enable-auto-tool-choice
      )
      ;;
    *)
      echo "Unknown variant: $variant" >&2
      exit 2 ;;
  esac
}

VLLM_PID=""
TUNNEL_PID=""
cleanup() {
  [[ -n "$TUNNEL_PID" ]] && kill "$TUNNEL_PID" 2>/dev/null || true
  [[ -n "$VLLM_PID" ]] && kill "$VLLM_PID" 2>/dev/null || true
}
trap cleanup EXIT

start_vllm() {
  local variant="$1"
  local log="/tmp/vllm-${variant}.log"
  vllm_args_for "$variant"
  echo "[vllm] Starting $variant ($MODEL_ID) on 127.0.0.1:$PORT ..."
  local t0
  t0="$(python3 -c 'import time; print(time.time())')"
  vllm serve "$MODEL_ID" \
    --host 127.0.0.1 \
    --port "$PORT" \
    --api-key "$API_KEY" \
    "${VLLM_EXTRA[@]}" >"$log" 2>&1 &
  VLLM_PID=$!

  local deadline=$((SECONDS + 900))
  while (( SECONDS < deadline )); do
    if ! kill -0 "$VLLM_PID" 2>/dev/null; then
      echo "[vllm] Server exited early! Tail of $log:" >&2
      tail -n 60 "$log" >&2
      exit 1
    fi
    if curl -fsS -H "Authorization: Bearer $API_KEY" "http://127.0.0.1:${PORT}/v1/models" >/dev/null 2>&1; then
      COLD_LOAD_S="$(python3 -c "import time; print(round(time.time() - ${t0}, 1))")"
      echo "[vllm] Ready in ${COLD_LOAD_S}s (log: $log)"
      nvidia-smi --query-gpu=name,memory.used,memory.total --format=csv,noheader || true
      return 0
    fi
    sleep 2
  done
  echo "[vllm] Timed out waiting for server. Tail of $log:" >&2
  tail -n 60 "$log" >&2
  exit 1
}

stop_vllm() {
  if [[ -n "$VLLM_PID" ]]; then
    kill "$VLLM_PID" 2>/dev/null || true
    wait "$VLLM_PID" 2>/dev/null || true
    VLLM_PID=""
    sleep 3
  fi
}

ensure_deps

if [[ "$MODE" == "bench" ]]; then
  mkdir -p "$DIR/results"
  IFS=',' read -ra LIST <<< "$VARIANTS"
  for v in "${LIST[@]}"; do
    start_vllm "$v"
    python3 "$DIR/eval_runner.py" \
      --api-url "http://127.0.0.1:${PORT}/v1" \
      --api-key "$API_KEY" \
      --model "$MODEL_ID" \
      --label "$v" \
      --reasoning-effort "$EFFORT" \
      --cold-load-s "$COLD_LOAD_S" \
      --out "$DIR/results/${v}.json"
    stop_vllm
  done
  python3 "$DIR/compare_results.py" "$DIR/results"/*.json --out "$DIR/results/comparison.md"
elif [[ "$MODE" == "tunnel" ]]; then
  start_vllm "$VARIANTS"
  TUNNEL_LOG="/tmp/cloudflared.log"
  cloudflared tunnel --url "http://127.0.0.1:${PORT}" --no-autoupdate >"$TUNNEL_LOG" 2>&1 &
  TUNNEL_PID=$!
  TUNNEL_URL=""
  for _ in $(seq 1 30); do
    TUNNEL_URL="$(grep -Eo 'https://[a-zA-Z0-9-]+\.trycloudflare\.com' "$TUNNEL_LOG" | head -n 1 || true)"
    [[ -n "$TUNNEL_URL" ]] && break
    sleep 1
  done
  if [[ -z "$TUNNEL_URL" ]]; then
    echo "[tunnel] Failed to obtain trycloudflare URL. Log:" >&2
    cat "$TUNNEL_LOG" >&2
    exit 1
  fi
  cat <<EOF

====================================================================
Muse Glimmer 1.5 NVFP4 (QAD) READY on Colab G4!
  API URL : ${TUNNEL_URL}/v1
  Model   : ${MODEL_ID}
  API Key : ${API_KEY}

Run full graded jankifier trials from your Mac:
  TRIALS_OUT=~/dev/jankifier/trials-out/${VARIANTS} \\
  python3 ~/dev/jankifier/harness-private/drive.py lru,kv,queue 1,2,3 plain,verified \\
    --api-url "${TUNNEL_URL}/v1" \\
    --api-model "${MODEL_ID}" \\
    --api-key "${API_KEY}" \\
    --reasoning-effort "${EFFORT}"

Or run the fast single-turn eval from your Mac (with local Lean 4 typechecking!):
  python3 ~/dev/ai/colab-eval/eval_runner.py \\
    --api-url "${TUNNEL_URL}/v1" \\
    --api-key "${API_KEY}" \\
    --model "${MODEL_ID}" \\
    --label "${VARIANTS}" \\
    --reasoning-effort "${EFFORT}" \\
    --out ~/dev/ai/colab-eval/results/${VARIANTS}.json
====================================================================
EOF
  wait "$VLLM_PID"
else
  echo "Unknown --mode: $MODE (expected 'tunnel' or 'bench')" >&2
  exit 2
fi
