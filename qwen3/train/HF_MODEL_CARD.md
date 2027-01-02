---
license: apache-2.0
base_model: Goedel-LM/Goedel-Prover-V2-8B
tags:
  - lean4
  - theorem-proving
  - formal-verification
  - jank2lean
  - qwen3
  - mlx
  - lora
language:
  - en
library_name: mlx
---

# Goedel-Prover-V2-8B-jank2lean

A step-level Lean 4.38 tactic prover fine-tuned from [`Goedel-LM/Goedel-Prover-V2-8B`](https://huggingface.co/Goedel-LM/Goedel-Prover-V2-8B) (Qwen3-8B architecture) for **pure Lean 4 core + `JankPrelude`** (`jank2lean` — **zero Mathlib**).

Given a compact relevance-ranked summary of available `JankModel` definitions & `jank_lemma_*` signatures plus the current Lean 4 goal state (`⊢`), the model predicts the exact next single atomic Lean 4 tactic for interactive best-first tree search.

## What's Included

| Path | Size | Description |
|---|---|---|
| `goedel-prover-v2-8b-jank2lean-q4.qwen3` | 4.30 GB | Fused BF16 → zero-copy affine Q4 (group-64) weights for `jankifier`'s in-process Apple Silicon Metal `qwen3` engine (`~65–75 tok/s` single-stream, `~298 tok/s` at `B=8` on M3 Max). |
| `adapter/adapters.safetensors` + `adapter/adapter_config.json` | 175 MB | MLX LoRA adapter (`rank=16`, all 36 layers) on top of `Goedel-LM/Goedel-Prover-V2-8B` — ready to fuse into BF16/GGUF or continue training with `mlx-lm`. |

## Training Summary

- **Corpus:** Traced 1,389 unique verified `.lean` proofs from `jankifier`'s `raft/`, `db/`, and `hitchhikers-guide/` verification suites via Lean 4.38 `InfoTree` (`132,607` raw tactic steps, strictly excluding all held-out benchmark theorems at both top-level `jank_proved` and embedded `jank_lemma_*` levels).
- **Stage 1 (450 iters, MLX BF16 LoRA, rank 16, all 36 layers, `mask_prompt: true`):** 20,512 deduplicated train / 1,080 file-grouped valid tactic steps. Unseen file-grouped `val_loss`: **`4.154 → 0.884`** (perplexity **`63.7 → 2.42`**).
- **Stage 2 (warm-started +500 iters, high-signal filtered v2 dataset):** Dropped 21,958 trivial `intro`/core-closer steps handled deterministically by the Lean REPL search, rewrote bare `have h : T` into valid pure Lean 4.38 core `(have h : T := ?_; rotate_left)`, prioritized `jank_lemma_*` + dotted def names, and upsampled rare structural/lemma tactics (`19,907` train / `820` unseen valid steps). Unseen high-signal `val_loss`: **`0.861 → 0.636`** (perplexity **`1.89`**).

## Zero-Leakage Benchmark Results (Pure `JankPrelude`, Zero Mathlib, Zero `sorry`)

All proofs verified standalone with `lean +leanprover/lean4:v4.38.0-rc2` + `#print axioms` (standard Lean axioms only: `propext`, `Classical.choice`, `Quot.sound`).

### 5-Tier Held-Out Real Raft Suite
| Model / Method | `#1 Easy` (Figure 8) | `#2 Medium` (Uncommitted Read) | `#3 Hard` (`found_result` 20-line `List.foldl` induction) | `#4 VHard` (Quorum 24-line) | `#5 VHard` (OOO RPC 19-line) | Score |
|---|---|---|---|---|---|---|
| Base `Goedel-Prover-V2-8B` (one-shot) | FAIL | FAIL | FAIL | FAIL | FAIL | **0 / 5** |
| Whole-proof SFT (519 proofs, one-shot) | **2.0s** | FAIL | FAIL | FAIL | FAIL | **1 / 5** |
| **This model + Lean 4 REPL tree search** | **8.7s** (`exp=2`) | **9.5s** (`exp=3`) | **14.8s** (`exp=12`, 10-line proof) | FAIL | FAIL | **3 / 5** |

### Cross-Project Unseen `db/` + `raft/` Suite
- `db.proof.bloom/bit-set-is-true`: **SOLVED in 6.8s** (`exp=1`)
- `db.proof.bloom/bit-set-preserves-true`: **SOLVED in 2.4s** (`exp=1`)
- `d2-cert-test/d2-composed-quorum-strict-majority` (108 decls): **SOLVED in 203s** (`exp=24`)
- **Sweet spot:** Modular 2–10 line proofs (state-machine unfolding, Bloom/map invariants, `List.foldl` induction + case splits, single-lemma rewrites) solve reliably in **2–15s** locally at \$0 API cost. Monolithic 15–24 line multi-lemma chains benefit from splitting into smaller helper lemmas or pairing with a cloud fallback.

## Quickstart in `jankifier` (3 lines from any REPL)

```clojure
(require '[jank2lean.prover :as prover]
         '[llm.prover :as lp])

;; Auto-downloads `goedel-prover-v2-8b-jank2lean-q4.qwen3` on first run:
(def p (lp/setup!))
(prover/prove! p my.ns/my-thm)

(lp/close! p)
```

Or download directly via CLI:
```bash
uvx --from huggingface_hub hf download pfeodrippe/goedel-prover-v2-8b-jank2lean \
  goedel-prover-v2-8b-jank2lean-q4.qwen3 --local-dir qwen3/models
```

## Prompt Format

Standard Qwen3 ChatML (non-thinking step mode):

```text
<|im_start|>user
Given the available jank2lean defs/lemmas and the current Lean 4 goal state, output the exact next single Lean 4 tactic (core Lean 4 + JankPrelude, NO Mathlib, NO sorry).

Available defs/lemmas:
```lean4
<relevance-ranked JankModel defs and jank_lemma_* signatures>
```

Current Lean 4 goal:
```
<Lean 4 Meta.ppGoal output>
```

Next tactic:<|im_end|>
<|im_start|>assistant
<think>
</think>
<single atomic Lean 4 tactic><|im_end|>
```

## Fusing / Retraining from the MLX Adapter

```bash
uv run --with mlx-lm python3 -m mlx_lm fuse \
  --model Goedel-LM/Goedel-Prover-V2-8B \
  --adapter-path ./adapter \
  --save-path ./fused-bf16
```

## Attribution & License

- Base model: [`Goedel-LM/Goedel-Prover-V2-8B`](https://huggingface.co/Goedel-LM/Goedel-Prover-V2-8B) (Apache-2.0), based on Qwen3-8B (Apache-2.0).
- Fine-tuned weights and adapter released under **Apache-2.0**.
