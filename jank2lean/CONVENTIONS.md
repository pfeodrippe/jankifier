# Conventions of jank2lean, raft and hitchhikers-guide

Hard-won rules for writing jank code, proofs, and translator changes in `jank2lean/`, `raft/` and `hitchhikers-guide/`.
Follow these strictly on every change.

## 1. Use `jank2lean`, NOT new `.lean` files

- **Never add new `.lean` files** for models, interpreters, specifications, or proofs.
  Write them in `.jank` and prove them with `jank2lean` (`l/defthm`, `l/deflemma`, `l/defprop`).
- Existing `.lean` files exist **only** at the FFI boundary:
  - `JankHost.lean` — in-process Lean 4 elaborator, axiom auditor, and content-addressed disk cache.
  - `LeanLibDemo.lean` — minimal fixture testing external `.olean` imports (`test/leanlib_run.jank`).
- **Never edit `.lean` files to add a new `.jank` suite.** Add new proof suites to `tools/manifest.txt` (`@check ns` / `@test ns`), and put runtime tests in `test/` using standard `clojure.test` (`lein test`).
- **Avoid `l/raw-tactic`** unless explicitly testing the escape hatch itself (`test/track_f_test.jank`). If a proof needs a Lean tactic or library lemma that `jank2lean` doesn't expose yet, add it properly to `src/lean/*.jank` or `src/jank2lean/runtime.jank`.

## 2. Write idiomatic Clojure/jank — never overfit code to Lean

- **Use `cond` and `case`**, never deeply nested `(if ... (if ... (if ...)))` pyramids.
  `jank2lean` translates `cond` and keyword/integer `case` directly from analyzer IR (see `test/kw_case_test.jank`, `src/jank2lean/ir.jank`).
- **Improve the translator instead of contorting user code.** When idiomatic jank fails to translate cleanly, fix `src/jank2lean/runtime.jank` / `schema.jank` rather than rewriting application code in unnatural ways.
- **Minimize `cpp/raw` to thin OS/C-library syscall wrappers only.** Never bury framing, codec, buffer-management, lifecycle, guard, or retry/atomic-write state machines in non-hot-reloadable `cpp/raw` blocks. Write that logic in pure, hot-reloadable jank so it can be iterated in `lein repl` and proved directly by `jank2lean` without mirror C++ structs.
- **Use Mathlib / Lean core lemmas via `deflean` (`src/lean/*.jank`)** instead of re-proving standard library facts.
- **A name says what the thing is, to somebody who doesn't know Lean.** Look at how it reads where it is used: a name that needs explaining is changed before the proof is finished. That holds for theorems, helpers, hypotheses and facts taken from Lean: `List/first-is-in`, with `mem-cons-self` as its `:alias`. Proofs here use the readable name.
- **Never use quoted list-building (`(list 'jank2lean/forall ...)`)** to build theorem statements — use `l/defclaim`, `l/defprop`, `l/deflemma`, and `l/defthm` directly.

## 3. One canonical DSL syntax — zero fallbacks

- **Signatures are ALWAYS vector pairs:** `[[x :nat] [xs [:vec :i32]]]` in `defschema`, `defthm`, `deflemma`, `defprop`, `defspec`, `defclaim`, and `try-prove`.
  - Keep the input vector strictly for typed inputs `[[x T] ...]` (plus polymorphic `[T :type]` / `[P :prop]` binders in `defprop`/`defspec`/`forall`; note `l/in-world?` requires concrete atom types because `JankState` uses monomorphized per-type heap fields) — hypothesis/proposition pairs `[h (pred x)]` inside `[[...]]` are **refused** by `validate-sig`. Put preconditions in a lexical `(l/given [h1 [pred1 "why needed"] h2 (my-documented-prop x)] concl {:proof [...]})` block wrapping both conclusion and `:proof` (normal `let`-style bindings, `_` when unnamed, zero symbols coming from nowhere, zero top-level `l/intro`; use `l/simp*` and 1-arg `(l/by-cases pred)` to avoid manual hypothesis boilerplate).
  - Flat signatures (`[x :nat]`) and hypothesis pairs inside `[[...]]` are both **refused**.
  - Inner expression binders (`l/forall`, `l/exists`, `l/obtain`, `l/given`, `let`, `loop`) stay flat like Clojure's `let`.
- **Options are ALWAYS one optional trailing map:** `{:proof [...] :by ... :uses [...] :trust ...}` (omitted when `l/auto` closes the goal).
  - Flattened keyword options (`:proof [...]` outside a map) and `:given`/`:when`/`:pre` keyword syntax are **refused**.
- **A proof by cases is written like the code:** `(l/if [name test] yes no)`, `(l/when [name test] yes)`, and pairs as in `case` for `l/induction` and `l/cases`: `[]` and `[x & more]`, `0` and `(inc n)`, `true` and `false`, `:leaf` and `(:node l r)`. `:ih` names what an induction knows of the rest. Each proof is one step or a vector of steps.
- **No duplicate aliases or silent fallbacks.** Do not add compatibility fallbacks that accept rejected syntax.
- **Every proof has a name, and its result is data.** A theorem is an `l/defthm`, a lemma an `l/deflemma`, a search an `l/defsearch`: loading them runs nothing in Lean, `(l/check! name)` and `(l/check-ns!)` return maps.
  - **No `println`, no `run-checks!`, no anonymous `l/prove!`** in proof files. `@check ns` in `tools/manifest.txt` finds every theorem and search of the namespace by itself, so none can be forgotten.
  - **What must fail says so where it is defined:** `{:expect :error}` for a mutant, `{:expect :counterexample}` for a search. Runtime checks use standard `clojure.test` (`deftest`/`is`, run via `lein test` or `@test ns`).
  - `:expect :error` means that the proof was tried and the goal doesn't follow. A statement Lean can't read, a wrong type or a timeout isn't that, and fails the suite.
- **Follow a REPL-driven development workflow (`lein repl`, port in `.nrepl-port`):** when iterating on jank code, schemas, specs, or proofs, stay inside a running session, re-evaluate individual forms, and use `(l/explain t)` / `(l/goals t)` to see what is left to prove, instead of restarting a cold process on every edit. Only restart when changing layers that cannot be hot-reloaded (C++ `cpp/raw` structs/functions, `kernel.cpp`, `JankHost.lean`) — and prefer making layers hot-reloadable whenever feasible. Use `./tools/prove-all.sh --jobs 6` for final full-suite verification.

## 4. Soundness, axioms, and non-vacuity

- **NEVER narrow a theorem's hypothesis or weaken its postcondition to appease a buggy implementation.** If a proof will not close for arbitrary valid inputs (e.g., node IDs `> 70`, concurrent commit versions `> read-v + 1`, arbitrary plain strings including magic prefixes, same-path DB recreation), **fix the implementation** — never add artificial domain restrictions or drop conjuncts so Lean passes. Every clause promised in a theorem's docstring MUST appear in its conclusion, and validators/guards MUST be proved in both directions (accept AND reject).
- **Zero-loophole precondition auditability (enforced at macro-expansion time across ALL forms):**
  - Every `l/given` precondition in EVERY form (`defthm`, `deflemma`, `defsearch`, `defclaim`, nested `l/given`, `prove!`, `try-prove`, `defprop`) MUST explain why it is needed: either inline as `[h [pred "the reason"]]` (for 1–2 one-off uses) or by calling a documented `l/defprop` (`[h (my-documented-prop x)]`) whose docstring is automatically surfaced in `:givens` and audit output.
  - **The text is the reason, never the condition again in words.** It states one plain fact about the system, from which a reader sees what goes wrong when the condition doesn't hold. No filler ("without it", "needed because", "otherwise", "ensures"). When no reason can be found, the precondition isn't needed: take it away and prove the theorem without it.

    | condition | a repeat (wrong) | the reason (right) |
    |---|---|---|
    | `(<= 0 done)` | "done is non-negative" | "an application begins with 0 entries done" |
    | `(l/in? m (s/network nodes))` | "m is present in the network" | "a message that no node sent can say anything" |
    | `(not= other to)` | "other is a distinct peer" | "the peer that it is for gets the message" |
    | `(= (:term m1) (:term m2))` | "m1.term equals m2.term" | "each term can have another leader" |
    | `(l/nodup? peers)` | "peers has no duplicate elements" | "a node that is there twice would be counted twice" |
  - Every `l/defprop` MUST include a non-blank docstring at definition time.
  - Bare top-level `(l/=> P Q)` / `(l/implies P Q)` is **refused** on `defthm`/`deflemma`/`defsearch`/`defclaim`/`try-prove` (peeling outer `let`/`l/given`/`l/forall`); inner `(l/=> ...)` inside `(and ...)` for total case-split specifications remains allowed.
  - **When the same precondition (or bundle) recurs 3+ times, abstract it into a reusable, documented `l/defprop`** instead of duplicating inline strings. Add `{:transparent true}` on lightweight precondition `l/defprop`s (`distinct-ids?`, `fits-i32-len?`, `next-id-fits?`, etc.) so `l/omega`, `l/simp`, `l/rw`, and `l/grind` see through the abstraction automatically while `:givens` and `l/explain` preserve the readable predicate name and docstring.
- **Standard Lean axioms only** (`[propext, Classical.choice, Quot.sound]`, zero `sorry`) by default.
  - `native_decide` / `bv_decide` are rejected by default (`:reason :axiom-violation`) and allowed only under explicit `{:trust #{:native}}`, which is recorded in `:assumptions`.
- **Every major proof suite must include mutation / negative tests** (`:error` on buggy mutants or counterexample witnesses) to prove theorems are non-vacuous.
- **A change of what the translator makes is checked by everyone who uses it:** the suites of `jank2lean/`, `raft/`, `db/` *and* `hitchhikers-guide/`. What didn't change comes from the cache, so the small ones cost little. The guide's chapters 9 and 10 once stopped being provable and nobody saw it, because only the other three were run.
- **A theorem's steps call what the program calls.** Not a function written for the proof that does the same, and not another one in `src/` that the program never calls: `(l/reached-from 'raft.cli/run-node!)` says which it can. A restart written by hand hid that a crashed leader still led, and the "whole system" theorems checked tokens with a function that no node calls. Only what has no jank code (network, clock, disk, C calls) may be a model, and the docstring says which.
- **Put a known mistake into the real function with `l/defmutant`**, next to the theorem that must notice it, not into a copy of the function: a copy says nothing of what the real one's theorems notice. After fixing a bug, add the bug as a mutant. One that nothing notices yet is `:expect :missed`, and its docstring says why.
- **Prove cross-module seams and expand the model whenever a bug sits outside it.** Whenever a bug is discovered outside existing proofs (e.g. an RPC constructor rejected by a wire filter, a constant mismatch across files, a C++/jank resource ownership bug, a server-wiring gap, or an OS/socket option flag like `SO_NOSIGPIPE`), expand the model to cover that boundary and add a **cross-module or C++ theorem + negative mutant** so that bug class can never recur.
- **Watch jank's integer semantics (`UPSTREAM.md` #1):** `(+ i32 i32)` wraps at 32 bits (`small_integer`); use `(inc x)` or explicit width schemas (`:u32`/`:u64`/`:nat`) and verify with `l/check-return-range!` and differential conformance tests (`diff_conformance_test.jank`, `diff_corpus_test.jank`).
- **The model's numbers are jank's, and a test says so.** `test/numbers_as_in_jank.jank` runs each operation in jank on the edges of every mix of number types (`:i32`, `:i64`, `:nat`) and proves that the model gives the same. Add an operation there before you rely on it. Where they differ (the list `differs` in that file) a proof says so under `:assumptions` as `int: …`: read those lines before you believe a theorem about large numbers. Two differences come from jank itself: `quot` rounds from 2^53 on, and `-'` wraps at 64 bits.
- **A program that jank compiles ahead of time ends a string literal at a NUL byte, and reads `-9223372036854775808` as another number.** The prover refuses both: make the byte with `(bin/byte-str 0)`, and write `math/i64-min`.
- **Say which collection it is.** Vectors, seqs and sets are one type in Lean. jank2lean reads which one it is from the code and the schemas, and refuses what depends on a guess: put `vec` around a `filter` or `rest` that is stored or added to, and declare a set as `[:set T]`.
- **Use `[:maybe T]` (`Option T`) for genuinely nilable values** — a lookup that finds nothing in another type gives a value nothing is known of, so what depends on it can't be proved; `nil?`/`some?` on non-`Option` types is rejected with `:reason :soundness`.

## 5. Practical Lean 4 / `jank2lean` gotchas

- **The Lean version is the one in `lean-toolchain`**, and elan installs it. `build-bridge.sh` rebuilds the bridge by itself when Lean, jank, `kernel.cpp` or `JankHost.lean` changes.
- **Run `../jank2lean/tools/prove-all.sh --jobs 6` in the project** (in all three after changing `jank2lean/src`) for full verification (uses the content-addressed on-disk check cache in `target/lean-cache`, where a check depends on the definitions and automatic lemmas of the prelude and on the plain lemmas that it names, so a new plain lemma rechecks nothing, and cleans `/tmp/raft-*` automatically).
- **Never leak `/tmp/raft-*` scratch directories** or leave large build caches around; check disk space if builds fail.
- **Never file upstream issues to `jank-lang/jank`** — document jank compiler/runtime findings in `jank2lean/UPSTREAM.md` only.
- **Push only to `origin/lean-kernel/sound-fast-general`** unless explicitly instructed otherwise.
