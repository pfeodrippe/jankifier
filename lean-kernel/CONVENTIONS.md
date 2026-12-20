# jank2lean & lean-kernel Conventions

Hard-won rules for writing jank code, proofs, and translator changes in `lean-kernel/`.
Follow these strictly on every change.

## 1. Use `jank2lean`, NOT new `.lean` files

- **Never add new `.lean` files** for models, interpreters, specifications, or proofs.
  Write them in `.jank` and prove them with `jank2lean` (`l/defthm`, `l/deflemma`, `l/defprop`).
- Existing `.lean` files exist **only** where Lean must host the process or FFI boundary:
  - `JankHost.lean` — in-process Lean 4 elaborator, axiom auditor, and content-addressed disk cache.
  - `JankProve.lean`, `tools/JankTry.lean`, `JankRepl.lean`, `JankNRepl.lean`, `JankHot.lean`, `JankRun.lean` — thin Lean entry points that load `libjank_embed.dylib` and evaluate `.jank` files.
  - `LeanLibDemo.lean` / `JankLeanLib.lean` — minimal fixture testing external `.olean` imports.
- **Never edit `.lean` files to add a new `.jank` suite.** Add new suites to `tools/manifest.txt` (shared by `JankProve.lean` and `tools/prove-parallel.py`) and `tools/expected-status.txt`.
- **Avoid `l/raw-tactic`** unless explicitly testing the escape hatch itself (`src/track_f_run.jank`). If a proof needs a Lean tactic or library lemma that `jank2lean` doesn't expose yet, add it properly to `src/lean/*.jank` or `src/jank2lean/runtime.jank`.

## 2. Write idiomatic Clojure/jank — never overfit code to Lean

- **Use `cond` and `case`**, never deeply nested `(if ... (if ... (if ...)))` pyramids.
  `jank2lean` translates `cond` and keyword/integer `case` directly from analyzer IR (see `src/kw_case_run.jank`, `src/jank2lean/ir.jank`).
- **Improve the translator instead of contorting user code.** When idiomatic jank fails to translate cleanly, fix `src/jank2lean/runtime.jank` / `schema.jank` rather than rewriting application code in unnatural ways.
- **Minimize `cpp/raw` to thin OS/C-library syscall wrappers only.** Never bury framing, codec, buffer-management, lifecycle, guard, or retry/atomic-write state machines in non-hot-reloadable `cpp/raw` blocks. Write that logic in pure, hot-reloadable jank so it can be iterated in `./nrepl.sh` and proved directly by `jank2lean` without mirror C++ structs.
- **Use Mathlib / Lean core lemmas via `deflean` (`src/lean/*.jank`)** instead of re-proving standard library facts.
- **Never use quoted list-building (`(list 'jank2lean/forall ...)`)** to build theorem statements — use `l/defclaim`, `l/defprop`, `l/deflemma`, and `l/defthm` directly.

## 3. One canonical DSL syntax — zero fallbacks

- **Signatures are ALWAYS vector pairs:** `[[x :nat] [xs [:vec :i32]]]` in `defschema`, `defthm`, `deflemma`, `defprop`, `defspec`, `defclaim`, and `try-prove`.
  - Keep the input vector strictly for typed inputs `[[x T] ...]` — hypothesis/proposition pairs `[h (pred x)]` inside `[[...]]` are **refused** by `validate-sig`. Put preconditions in a lexical `(l/given [h1 (pred1 x) _ (pred2 x)] concl {:proof [...]})` block wrapping both conclusion and `:proof` (normal `let`-style bindings, `_` when unnamed, zero symbols coming from nowhere, zero top-level `l/intro`; use `l/simp*` and 1-arg `(l/by-cases pred)` to avoid manual hypothesis boilerplate).
  - Flat signatures (`[x :nat]`) and hypothesis pairs inside `[[...]]` are both **refused**.
  - Inner expression binders (`l/forall`, `l/exists`, `l/obtain`, `l/given`, `let`, `loop`) stay flat like Clojure's `let`.
- **Options are ALWAYS one optional trailing map:** `{:proof [...] :by ... :uses [...] :trust ...}` (omitted when `l/auto` closes the goal).
  - Flattened keyword options (`:proof [...]` outside a map) and `:given`/`:when`/`:pre` keyword syntax are **refused**.
- **No duplicate aliases or silent fallbacks.** Do not add compatibility fallbacks that accept rejected syntax.
- **Proof namespaces must be REPL-friendly and side-effect free on load:** `defthm` / `deflemma` define inspectable values without executing Lean on load; expose a `(defn run-checks! [] ...)` function and invoke it via `@run <ns>` in `tools/manifest.txt` and `./tools/prove.sh` — **never** create 4-line boilerplate `*_run.jank` shim files just to call `(run-checks!)`.
- **Follow a REPL-driven development workflow (`./nrepl.sh`):** when iterating on jank code, schemas, specs, or proofs, start and stay inside a running nREPL session (`./nrepl.sh`, port `7888`) and hot-reload/re-evaluate individual forms and `(l/check! ...)` calls in-process instead of restarting a cold process on every edit. Only restart the process when changing non-hot-reloadable layers (e.g. C++ `cpp/raw` structs/functions, `JankHost.lean`, or `libjank_embed.dylib`) that cannot be hot-reloaded — and prefer making layers hot-reloadable whenever feasible. Use `./tools/prove-all.sh --jobs 6` for final full-suite verification.

## 4. Soundness, axioms, and non-vacuity

- **Standard Lean axioms only** (`[propext, Classical.choice, Quot.sound]`, zero `sorry`) by default.
  - `native_decide` / `bv_decide` are rejected by default (`:reason :axiom-violation`) and allowed only under explicit `{:trust #{:native}}`, which is recorded in `:assumptions`.
- **Every major proof suite must include mutation / negative tests** (`:error` on buggy mutants or counterexample witnesses) to prove theorems are non-vacuous.
- **Prove cross-module seams and expand the model whenever a bug sits outside it.** Whenever a bug is discovered outside existing proofs (e.g. an RPC constructor rejected by a wire filter, a constant mismatch across files, a C++/jank resource ownership bug, a server-wiring gap, or an OS/socket option flag like `SO_NOSIGPIPE`), expand the model to cover that boundary and add a **cross-module or C++ theorem + negative mutant** so that bug class can never recur.
- **Watch jank's integer semantics (`UPSTREAM.md` #1):** `(+ i32 i32)` wraps at 32 bits (`small_integer`); use `(inc x)` or explicit width schemas (`:u32`/`:u64`/`:nat`) and verify with `l/check-return-range!` and differential conformance tests (`diff_conformance_run.jank`, `diff_corpus_run.jank`).
- **Use `[:maybe T]` (`Option T`) for genuinely nilable values** instead of relying on nil-defaulting; `nil?`/`some?` on non-`Option` types is rejected with `:reason :soundness`.

## 5. Practical Lean 4 / `jank2lean` gotchas

- **Always use the project's stage1 Lean binary** (`/Users/pfeodrippe/dev/lean4/build/release/stage1/bin/lean`), not a different `lean` on `$PATH`, when rebuilding `JankHost.olean` or running `./tools/prove.sh` / `./tools/prove-all.sh`.
- **Run `./tools/prove-all.sh --jobs 6`** for full verification (uses the content-addressed on-disk check cache in `target/lean-cache` and cleans `/tmp/raft-*` automatically).
- **Never leak `/tmp/raft-*` scratch directories** or leave large build caches around; check disk space if builds fail.
- **Never file upstream issues to `jank-lang/jank`** — document jank compiler/runtime findings in `lean-kernel/UPSTREAM.md` only.
- **Push only to `origin/lean-kernel/sound-fast-general`** unless explicitly instructed otherwise.
