# `examples/misc`

Standalone jank project pulling `jankifier`, `db`, and `jank2lean` directly from
Clojars (`2026.12.28-3f7eb1f`), with production code in `src/` (zero runtime Lean
dependency) and Lean 4 proofs in `proofs/` under `:profiles {:dev ...}`.

## Prerequisites

- [jank](https://jank-lang.org)
- [Leiningen](https://leiningen.org) (`lein`)
- [Babashka](https://babashka.org) (`bb`)
- [elan](https://github.com/leanprover/elan) (for running Lean 4 proofs)
- On Linux: `sudo apt install bubblewrap libclang1 libssl-dev`

## Quickstart

```sh
cd examples/misc

# 1. Run the app (production only — no jank2lean / Lean loaded)
lein with-profile -dev run

# 2. Run all 22 Lean 4 proofs (positive invariants + negative bug-catchers)
lein prove proofs/misc/proof/core.jank '@check misc.proof.core'

# 3. Interactive REPL (or CIDER / Calva jack-in with Leiningen)
lein repl
```

Inside the REPL:

```clojure
(require 'misc.proof.core)
(jank2lean/check! misc.proof.core/fs-atomic-crash-safe)
(jank2lean/explain misc.proof.core/cpp-unsafe-add-overflow-caught)
(jank2lean/check-ns! (find-ns 'misc.proof.core))
```
