# Working on `jank2lean`, `raft` and `hitchhikers-guide`

Read and follow [CONVENTIONS.md](CONVENTIONS.md) before changing jank2lean, Raft or any proof.

In the folder of the project you work on:

- The REPL: `lein repl`, then `(l/explain theorem)` and `(l/goals theorem)`.
- One suite: `lein prove path/to/suite.jank '@check its.namespace'`
- The whole project: `../jank2lean/tools/prove-all.sh --jobs 6`

A change in `jank2lean/src` can change any project's proofs: run all three.
