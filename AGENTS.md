# Agent Guidelines for `jankifier`

When working in this repository, read and follow the conventions for the area you touch:

- **`jank2lean/` (the prover), `raft/` (the library and its proofs), `db/` (a replicated database on it) and `hitchhikers-guide/`:**
  Read [jank2lean/CONVENTIONS.md](jank2lean/CONVENTIONS.md) before editing code or writing proofs.
  Key highlights:
  - Write models, interpreters, specs, and proofs in `.jank` using `jank2lean` — do **not** add new `.lean` files or edit `.lean` files to register suites (use the project's `tools/manifest.txt`).
  - Write idiomatic Clojure/jank (`cond`, `case`, `let`) — never deeply nested `if` pyramids; improve the translator instead of contorting code.
  - Enforce the single canonical DSL syntax (`[[x T] [h (pred x)]]` signatures + optional trailing `{:proof [...] :uses [...]}` map), zero fallbacks, standard Lean axioms only, and mutation tests for non-vacuity.
  - Follow a REPL-driven workflow (`lein repl` + in-process hot-reload & `l/explain`) when iterating on jank code and proofs; only restart for non-hot-reloadable C++/host changes.
- **`specs/` (Veil models & conformance harnesses):**
  Read [specs/AGENTS.md](specs/AGENTS.md).
