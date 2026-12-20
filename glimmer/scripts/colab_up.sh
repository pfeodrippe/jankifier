#!/usr/bin/env bash
# Bootstrapper for running the in-process jank + CUDA NVFP4 Glimmer engine
# on a Linux x86-64 GPU host (Google Colab G4/H100/A100/L4/T4).
#
# What this script does on the remote GPU machine:
#   1. Verifies CUDA GPU & VRAM.
#   2. Installs Linux x86-64 jank (from official jank PPA / release tarball) if absent.
#   3. Builds libglimmer.so (CUDA fatbin for sm_75/80/89/90/120, pure C-ABI boundary) + bin/glimmer.
#   4. Optionally starts Tailscale userspace-networking + `tailscale serve --tcp=7888` if TS_AUTHKEY is set.
#   5. Downloads & converts meta-models/Muse-Glimmer-1.5-30B-NVFP4 -> .glim (unless --skip-model or --synthetic).
#   6. Launches jank's built-in nREPL server (`jank.nrepl.server.core`) on port 7888 with `libglimmer.so` in-process.
set -euo pipefail
export LC_ALL=C.UTF-8
export LANG=C.UTF-8

GLIMMER_DIR="${GLIMMER_DIR:-/content/glimmer}"
MODEL_REPO="${MODEL_REPO:-meta-models/Muse-Glimmer-1.5-30B-NVFP4}"
MODEL_DIR="${MODEL_DIR:-/content/hf-muse-glimmer}"
GLIM_PATH="${GLIM_PATH:-/content/muse-glimmer-30b-nvfp4.glim}"
NREPL_PORT="${NREPL_PORT:-7888}"
CONTEXT_LEN="${CONTEXT_LEN:-16384}"
SKIP_MODEL="${SKIP_MODEL:-0}"

echo "=== 1. GPU Check ==="
nvidia-smi --query-gpu=name,memory.total,memory.free,driver_version --format=csv
nvcc --version | tail -n 2

echo "=== 2. Install jank (Ubuntu x86-64) if missing ==="
if ! command -v jank >/dev/null 2>&1; then
  echo "Installing jank from official jank PPA..."
  apt-get update -qq
  apt-get install -y -qq curl gnupg ca-certificates software-properties-common lsb-release
  if ! grep -Rq "jank-lang" /etc/apt/sources.list* 2>/dev/null; then
    curl -fsSL "https://ppa.jank-lang.org/KEY.gpg" | gpg --dearmor -o /etc/apt/trusted.gpg.d/jank.gpg
    CODENAME="$(lsb_release -cs)"
    echo "deb [signed-by=/etc/apt/trusted.gpg.d/jank.gpg] https://ppa.jank-lang.org ${CODENAME} main" > /etc/apt/sources.list.d/jank.list
    apt-get update -qq
  fi
  apt-get install -y -qq jank || {
    echo "WARN: apt jank install failed on ${CODENAME}; trying noble fallback..."
    echo "deb [signed-by=/etc/apt/trusted.gpg.d/jank.gpg] https://ppa.jank-lang.org noble main" > /etc/apt/sources.list.d/jank.list
    apt-get update -qq && apt-get install -y -qq jank
  }
fi
jank print-binary-version

echo "=== 3. Build libglimmer.so (CUDA + jank clang++ ABI) & bin/glimmer ==="
cd "$GLIMMER_DIR"
make clean
make CUDA=1 USE_JANK_CXX=1 -j"$(nproc)"
ls -lh lib/libglimmer.so bin/glimmer

echo "=== 4. Optional Tailscale userspace-networking ==="
if [ -n "${TS_AUTHKEY:-}" ]; then
  if ! command -v tailscale >/dev/null 2>&1; then
    curl -fsSL https://tailscale.com/install.sh | sh
  fi
  mkdir -p /var/run/tailscale /var/lib/tailscale
  if ! pgrep -x tailscaled >/dev/null 2>&1; then
    nohup tailscaled --tun=userspace-networking --socks5-server=localhost:1055 \
      --state=/var/lib/tailscale/tailscaled.state --socket=/var/run/tailscale/tailscaled.sock \
      >/tmp/tailscaled.log 2>&1 &
    sleep 2
  fi
  tailscale up --auth-key="$TS_AUTHKEY" --hostname="${TS_HOSTNAME:-glimmer-colab}" --accept-routes=false
  echo "Tailscale IP: $(tailscale ip -4)"
  tailscale serve --bg --tcp="$NREPL_PORT" "tcp://127.0.0.1:$NREPL_PORT" || true
fi

if [ "$SKIP_MODEL" = "0" ]; then
  echo "=== 5. Download & Convert $MODEL_REPO -> $GLIM_PATH ==="
  if [ ! -f "$GLIM_PATH" ]; then
    pip install -q huggingface_hub hf_transfer
    HF_HUB_ENABLE_HF_TRANSFER=1 python3 -c "
from huggingface_hub import snapshot_download
snapshot_download(
    repo_id='$MODEL_REPO',
    local_dir='$MODEL_DIR',
    allow_patterns=['*.json', '*.jinja', '*.safetensors'],
)
"
    ./bin/glimmer convert "$MODEL_DIR" "$GLIM_PATH"
    # Free raw safetensors once .glim is verified so Colab disk stays roomy
    rm -rf "$MODEL_DIR"
  fi
  ./bin/glimmer info "$GLIM_PATH"
  echo "=== 6. Launch built-in jank nREPL server on port $NREPL_PORT (with libglimmer.so in-process) ==="
  export LD_LIBRARY_PATH="$GLIMMER_DIR/lib:/usr/lib64-nvidia:${LD_LIBRARY_PATH:-}"
  MOD_PATH="$GLIMMER_DIR/src"
  INC_ARGS=(-I "$GLIMMER_DIR/include")
  [ -d "$GLIMMER_DIR/../llm/src" ] && MOD_PATH="$GLIMMER_DIR/../llm/src:$MOD_PATH"
  [ -d "$GLIMMER_DIR/../src" ] && MOD_PATH="$GLIMMER_DIR/../src:$MOD_PATH"
  [ -d "$GLIMMER_DIR/../harness/src" ] && MOD_PATH="$GLIMMER_DIR/../harness/src:$MOD_PATH"
  [ -d "$GLIMMER_DIR/../harness/include" ] && INC_ARGS+=(-I "$GLIMMER_DIR/../harness/include")
  exec jank run-main \
    --module-path "$MOD_PATH" \
    "${INC_ARGS[@]}" \
    -L "$GLIMMER_DIR/lib" \
    -l glimmer \
    -p "$NREPL_PORT" \
    jank.nrepl.server.core
else
  echo "=== SKIP_MODEL=1: build complete, ready for tests ==="
fi
