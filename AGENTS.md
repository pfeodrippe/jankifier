# Agent Guidelines for `jankifier`

When working in this repository, read and follow the conventions for the area you touch:

- **`jank2lean/` (the prover), `raft/` (the library and its proofs), `db/` (a replicated database on it) and `hitchhikers-guide/`:**
  Read [jank2lean/CONVENTIONS.md](jank2lean/CONVENTIONS.md) before editing code or writing proofs.
  Key highlights:
  - Write models, interpreters, specs, and proofs in `.jank` using `jank2lean` — do **not** add new `.lean` files or edit `.lean` files to register suites (use the project's `tools/manifest.txt`).
  - Write idiomatic Clojure/jank (`cond`, `case`, `let`) — never deeply nested `if` pyramids; improve the translator instead of contorting code.
  - Enforce the single canonical DSL syntax (`[[x T] [h (pred x)]]` signatures + optional trailing `{:proof [...] :uses [...]}` map), zero fallbacks, standard Lean axioms only, and mutation tests for non-vacuity.
  - **Mandatory nREPL-driven workflow for development & proof fixing (HARD RULE):** **NEVER** run one-shot `lein prove` commands to iterate on jank code or fix failing proofs, and **NEVER** write inline Python bencode boilerplate. Start a persistent `lein repl :headless` daemon (`IsDaemon: true`) in the active subproject and evaluate forms via `python3 jank2lean/tools/nrepl-eval.py --port <PORT> <<'EOF'` (using `(require 'ns :reload)` + targeted `(l/check! 'ns/thm)` / `(l/explain 'ns/thm)` on the single failing theorem/lemma). Reserve `lein prove` / `prove-parallel.py` strictly for final whole-suite verification once nREPL checks pass; only restart the REPL for non-hot-reloadable C++/host changes.
- **`specs/` (Veil models & conformance harnesses):**
  Read [specs/AGENTS.md](specs/AGENTS.md).
