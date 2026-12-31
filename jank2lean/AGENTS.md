# Working on `jank2lean`, `raft` and `hitchhikers-guide`

Read and follow [CONVENTIONS.md](CONVENTIONS.md) before changing jank2lean, Raft or any proof.

In the folder of the project you work on:

- Interactive / single-suite iteration (mandatory): `lein repl :headless` + `python3 ../jank2lean/tools/nrepl-eval.py --port <PORT>` with `(require 'its.namespace :reload)` and `(l/check! its.namespace/thm)` / `(l/explain its.namespace/thm)` / `(l/goals its.namespace/thm)`.
- The whole project (final verification): `../jank2lean/tools/prove-all.sh --jobs 6` (or `lein prove --manifest tools/manifest.txt`).

A change in `jank2lean/src` can change any project's proofs: run all three.
