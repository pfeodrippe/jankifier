# llm (`jankifier/llm`)

Unified in-process LLM engine interface, directional steering builder, and optional remote `cards` bridge for `jankifier`.

One API works across every native engine (`glimmer` on Apple Silicon Metal & NVIDIA CUDA, `inkling` on Apple Silicon Metal, and future backends):

- **`llm.core`** (`llm/src/llm/core.jank`): auto-detects `.glim` / `.ink` checkpoints on `(llm/open path)`, dispatches `session`, `eval!`, `top`, `sample`, `generate!`, `trace!`, `trace`, `steer!`, `add-steering!`, `scale-steering!`, `set-steering-scales!`, `clear-steering!`, `ablate!`, `check-gpu`, `plan`, `tensors`, `tensor-values`, and `config`. Models from different backends can coexist in the same REPL.
- **`llm.steer`** (`llm/src/llm/steer.jank`): builds `[2][visits][hidden]` f32 `.steer` direction files directly in-process from system-prompt contrast specs (`no-rust-pro-jank-spec`, `pro-jank-spec`, `sarcastic-spec`) or contrastive prefix pairs, plus semantic-layer helpers `band-scales`, `steer-band!`, and `add-steering-band!`.
- **`llm.cards-bridge`** (`llm/src/llm/cards_bridge.jank`): streams `(tap> ...)`, `(cb/show! ...)`, and live session headers from a remote GPU `jank` built-in nREPL into a local macOS `cards` window.

See [tutorial.jank](tutorial.jank) for a complete, form-by-form walkthrough with real measured outputs from `Muse-Glimmer-1.5-30B-NVFP4`.
