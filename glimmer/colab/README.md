# Colab G4 Evaluation Suite — Muse Glimmer 1.5 Native Blackwell NVFP4 (QAD) + DFlash-2

Benchmarks **Muse Glimmer 1.5 NVFP4 (QAD)** (`meta-models/Muse-Glimmer-1.5-30B-NVFP4` + `DFlash-2` drafter `meta-models/Muse-Glimmer-1.5-30B-assistant`) on Google Colab **G4 (NVIDIA RTX PRO 6000 Blackwell, 96 GB)** against:
1. **Fast single-turn suite (`tasks.json` + `eval_runner.py`)**: 10 verifiable tasks across `jank2lean` DSL, Lean 4 proofs (with live local Lean 4 typechecking), false-theorem counterexample detection, systems/DST debugging, and strict JSON strategy generation — recording TTFT, decode tok/s, reasoning/completion tokens, and peak VRAM.
2. **Full agentic graded jank + Veil/Lean trials (`~/dev/jankifier/harness-private/drive.py`)**: drives the remote Colab model from your Mac using `harness.api` with real local `eval`, `verify`, Veil/Lean model-checking, and `graders.jank` on `lru`, `kv`, and `queue` (plain + verified modes) inside macOS filesystem confinement.

## Option A — Terminal via `google-colab-cli`
```bash
uv tool install google-colab-cli
colab new --gpu G4
colab exec -f ~/dev/ai/colab-eval/serve_colab_vllm.sh -- --mode tunnel --variant glimmer15-nvfp4-dflash
```

## Option B — Browser Colab
1. Open [colab_eval.ipynb](colab_eval.ipynb) in Google Colab and choose **G4 (RTX PRO 6000 Blackwell, 96 GB)**.
2. Run both cells — copy the printed `API URL` and `API KEY`.

## Running the Evaluations from Your Mac
### 1. Fast jank / Lean 4 / systems benchmark (with local Lean 4 compiler check)
```bash
python3 ~/dev/ai/colab-eval/eval_runner.py \
  --api-url "https://<tunnel>.trycloudflare.com/v1" \
  --api-key "<API_KEY>" \
  --model "meta-models/Muse-Glimmer-1.5-30B-NVFP4" \
  --label glimmer15-nvfp4-dflash \
  --reasoning-effort high \
  --out ~/dev/ai/colab-eval/results/glimmer15-nvfp4-dflash.json
```

### 2. Full graded agentic jank + Veil/Lean trials (`jankifier` harness)
```bash
TRIALS_OUT=~/dev/jankifier/trials-out/glimmer15-nvfp4-dflash \
python3 ~/dev/jankifier/harness-private/drive.py lru,kv,queue 1,2,3 plain,verified \
  --api-url "https://<tunnel>.trycloudflare.com/v1" \
  --api-model "meta-models/Muse-Glimmer-1.5-30B-NVFP4" \
  --api-key "<API_KEY>" \
  --reasoning-effort high
```

### 3. Compare results side-by-side (e.g., vs local `inkling-2-mini` or another effort level)
```bash
python3 ~/dev/ai/colab-eval/compare_results.py \
  ~/dev/ai/colab-eval/results/*.json \
  --edn ~/dev/jankifier/trials-out/*/results.edn \
  --out ~/dev/ai/colab-eval/results/comparison.md
```
