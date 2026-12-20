# Glimmer (`jankifier/glimmer`)

In-process C++/CUDA inference engine for Meta's **Muse Glimmer 1.5 30B (Native Blackwell NVFP4 QAD)**, plugged into `jankifier`'s unified **`llm.core`** engine dispatch and **`harness`** agent/benchmark suite:

- **One unified API (`llm.core`):** call `(llm/open "/path/to/model.glim")` (or `.ink`) and use the exact same `llm/*` functions (`session`, `eval!`, `top`, `sample`, `generate!`, `trace!`, `trace`, `steer!`, `ablate!`, `check-gpu`, `plan`, `tensors`, `tensor-values`, `config`), `harness.core` agent & tools, `harness.bench`, and `cards` views across Inkling, Glimmer, and any future model.
- **Built-in `jank` nREPL + optional `cards` bridge:** run `jank`'s built-in nREPL server directly on the remote Linux GPU host (no custom server), connect CIDER/Calva/Conjure over Tailscale or `ssh -o ProxyCommand=...`, and optionally call `(llm.cards-bridge/connect! "<mac-host>" <cards-port>)` to stream `(tap> ...)` values, evaluations, and the live session header bar to a local macOS `cards` window.
- **Exact NVFP4 QAD math:** verified against official `docs/modeling_muse_glimmer.py` (weightless embedding RMSNorm, centered `1 + w` layer norms with `1e-5`/`1e-8`, weightless QK-RMSNorm × `3.87`, 3:1 sliding-window 2048 RoPE `500k` vs global NoPE, sigmoid attention gating, SwiGLU, plain `x * w` final RMSNorm, `20 * tanh(logits * 0.19611613513818404 / 20)` softcap, and ModelOpt NVFP4 E2M1 + FP8 E4M3FN + `weight_scale_2`).

## Quick Start

### 1. Local CPU build & synthetic parity test (macOS or Linux)
```bash
cd glimmer
make
uv run --with numpy python3 test/test_synthetic.py
```

### 2. Provision & launch on Google Colab GPU (Blackwell G4 / H100 / A100 / L4)
```bash
# On Colab GPU runtime:
bash glimmer/scripts/colab_up.sh
```
Optionally set `TS_AUTHKEY=tskey-auth-...` to expose port `7888` on your private Tailnet (`tailscale serve --bg --tcp=7888 tcp://127.0.0.1:7888`), or forward over OpenSSH via `colab ssh --proxy-mode`:
```bash
ssh -o ProxyCommand="colab ssh --proxy-mode -s glimmer-g4" -L 7888:127.0.0.1:7888 -N root@colab
```

### 3. Connect directly to the remote GPU `jank` nREPL (CIDER / Calva / Conjure)
Connect to `<tailscale-ip>:7888` (or `127.0.0.1:7888`) and use **`llm.core`** + **`harness.core`** directly:
```clojure
(require '[llm.core :as llm]
         '[harness.core :as h]
         '[harness.tools :as tools]
         '[harness.bench :as bench])

(def m (llm/open "/content/muse-glimmer-30b-nvfp4.glim"))
(def s (llm/session m 16384))

(llm/config m)
(llm/plan m)
(llm/eval! s "<|begin_of_text|>The capital of France is")
(llm/top s 10)
(llm/trace! s true)
(llm/eval! s " Paris")
(llm/trace s "l51.attn.weights")
(llm/steer! s "/content/direction.f32" {:attn 0.3 :ffn 0.2})
(llm/check-gpu s "The capital of France is")

;; Full harness agent + tools + benchmark suite on Muse Glimmer 1.5 30B NVFP4:
(def a (h/agent m {:tools (tools/defaults) :system tools/situation}))
(h/ask! a "Write a Lean 4 proof that addition on Nat is commutative.")
(h/answer a)

(bench/run! m {:only ["write-exact"]})

;; Build, stack, and live-tweak steering directions + layer ablations:
(require '[llm.steer :as st])
(st/build-direction! m st/no-rust-pro-jank-pairs "/content/no-rust-pro-jank.steer")
(st/build-direction! m st/sarcastic-pairs        "/content/sarcastic.steer")
(llm/steer! s "/content/no-rust-pro-jank.steer" {:ffn -2.0})
(llm/add-steering! s "/content/sarcastic.steer" {:ffn -1.5})
(llm/scale-steering! s 0.75)           ;; tweak live mid-session
(llm/ablate! m 25 #{:ffn})             ;; combine with live layer ablation
```

### 4. Optional: stream cards to your local macOS `cards` window
On macOS:
```bash
cd glimmer/viz
./viz.sh          # writes its built-in jank nREPL port to glimmer/viz/.nrepl-port
```
In your remote GPU `jank` REPL:
```clojure
(require '[llm.cards-bridge :as cb])
(cb/connect! "<mac-tailscale-ip>" <cards-port>)
(tap> (llm/top s 10))
(cb/show! "l51 attn" (llm/trace s "l51.attn.weights"))
(cb/sync-session! s)
```
(If `jankifier.nrepl` is required in the remote GPU REPL before `cb/connect!`, every evaluation automatically renders as a card and updates the session header bar.)
