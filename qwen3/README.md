# `qwen3` — In-Process Qwen3 Metal Engine & Local `jank2lean` Prover Training

Native Apple Silicon Metal Q4_64 inference engine for Qwen3-family models (`Goedel-Prover-V2-8B`, `Kimina-Prover-RL`, `Qwen3-0.6B/1.7B/8B`), registered into [`llm.core`](../llm/src/llm/core.jank).

## 1. Build the Native Engine

```bash
cd qwen3
make
```

This builds `qwen3/lib/libqwen3.dylib` (Metal kernels + C++ host) and `qwen3/bin/qwen3` (BF16 safetensors → zero-copy Q4_64 converter).

## 2. Quickstart: Proving Live `jank2lean` Theorems from a REPL

The prover architecture is strictly decoupled:
- **`jank2lean.prover`** (`jank2lean/src/jank2lean/prover.jank`) — **zero LLM dependencies**. Runs Lean 4.38 best-first tactic search 100% in-process on `jank2lean`'s embedded Lean host (`JankHost.lean`) and takes any pluggable `{:propose fn :repair fn}` (or none for pure deterministic search).
- **`llm.prover`** (`llm/src/llm/prover.jank`) — wraps **any** `llm.core` model (`qwen3`, `glimmer`, `inkling`, ...) into a ready-to-pass `{:propose :repair}` map.

### A. Zero-LLM deterministic search
```clojure
(require '[jank2lean.prover :as prover])

(prover/prove! my.ns/my-thm)
```

### B. Local model in 3 lines (auto-downloads [`pfeodrippe/goedel-prover-v2-8b-jank2lean`](https://huggingface.co/pfeodrippe/goedel-prover-v2-8b-jank2lean))
```clojure
(require '[jank2lean.prover :as prover]
         '[llm.prover :as lp])

;; Opens an existing local `.qwen3` file, or downloads the default from Hugging Face:
(def p (lp/setup!))
;; Or pass any explicit `.qwen3` / `.glim` / `.ink` path:
;; (def p (lp/setup! "qwen3/models/goedel-prover-v2-8b-jank2lean-q4.qwen3"))

(prover/prove! p my.ns/my-thm)
;; => {:name "..." :solved true :proof "  intro\n  ..." :axioms [...] :expansions 3 :sec 9.4}

;; With optional search params:
;; (prover/prove! p my.ns/my-thm {:max-expansions 30 :branch-k 8})

;; Clean up when finished:
(lp/close! p)
```

### C. Plugging in your own proposer (e.g. cloud API or custom heuristic)
Pass any plain function (or `{:propose fn :repair fn}`) as `p`:
```clojure
(prover/prove!
  (fn [{:keys [decls context goal unfolded k expansion]}]
    ;; call any cloud API or custom solver
    [{:tactic "unfold my_fn" :avg-lp -0.1}
     {:tactic "simp [my_lemma]" :avg-lp -0.2}])
  my.ns/my-thm
  {:max-expansions 30 :branch-k 8})
```

## 3. Training Your Own Model on Your `jank2lean` Proofs

Everything in `train/` is standard ChatML `{"messages": [...]}` JSONL — only the final `qwen3 convert` step is Qwen3-specific.

1. **Trace verified proofs into `(goal ⊢ → tactic)` steps** (uses `jank2lean/tools/TraceTactics.lean` in parallel):
   ```bash
   uv run --with "tokenizers==0.21.4" python3 qwen3/train/build_tactic_dataset.py \
     --workers 8 --high-signal \
     --out-dir qwen3/train/data_tactic_v2
   ```
2. **Train BF16 LoRA on Apple Metal, fuse, and convert to Q4_64 `.qwen3`:**
   ```bash
   bash qwen3/train/train_tactic_v2.sh
   ```
3. **Upload weights + MLX LoRA adapter + model card to Hugging Face:**
   ```bash
   uvx --from huggingface_hub hf auth login
   HF_REPO=<your-user>/goedel-prover-v2-8b-jank2lean bash qwen3/train/upload_hf.sh
   ```

## 4. Direct `llm.core` Usage

```clojure
(require '[llm.core :as llm]
         '[qwen3.core :as qwen3])

(def m (llm/open "qwen3/models/goedel-prover-v2-8b-jank2lean-q4.qwen3"))
(def s (llm/session m 8192))
(llm/eval! s (qwen3/chat-prompt nil "Prove 1 + 1 = 2 in Lean 4" false))
(llm/detokenize m (llm/generate! s 64 {:temperature 0.0}))
```
