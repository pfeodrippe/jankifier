# Lean-hosted jank with REPL theorem construction

jank runs inside the Lean process through `libjank_embed.dylib` (no `lean-sys`, no
jank-hosted Lean). The public API is the ordinary library namespace `jank2lean`, which
users alias or refer. `prove!` receives the theorem form and the proof form, resolves the
jank vars mentioned by the theorem, builds a Lean model of their live dependency slice,
and has Lean's frontend elaborate and kernel-check the theorem in the same process.

Normal theorem code is jank data: specs are ordinary `defn`s, and proofs are macros such
as `tactics`, `intro`, `induction`, `have`, `simp`, `rw`, and `omega`. No `clojure.core`
changes are made, and no theorem call takes a file path.

## REPL

```clojure
(ns demo (:require [jank2lean :as jl]))
(defn f [n] (+ n 1))

(jl/prove!
  (jl/forall [n Nat] (jl/eq (f n) (+ n 1)))
  (jl/tactics
    (jl/intro n)
    (jl/rfl)))
;; => ok
```

Redefining `f` in the same REPL changes the model used by the next `prove!`.

## Where the theorems are

Theorems live with the code they are about, as callable zero-argument jank functions:

- `src/lean_kernel/simple.jank` — `(lean-kernel.simple/add1-correct)`
- `src/lean_kernel/medium.jank` — `(lean-kernel.medium/fact-correct)`;
  `spec-fact` is an ordinary jank function included in the model.
- `src/lean_kernel/complex.jank` — `(lean-kernel.complex/gcd-correct)`

From the REPL:

```clojure
(lean-kernel.medium/fact-correct)
;; or
(ns lean-kernel.medium)
(fact-correct)
```

The namespace requirements refer `prove!`, `forall`, `eq`, and the proof macros used by
those files, so a new theorem can also be written directly in that namespace.

## Proof forms

The proof macros are real macros in `jank2lean`, with docstrings. They evaluate to jank
data consumed by the model builder:

| Form | Meaning |
| --- | --- |
| `(tactics f1 f2 ...)` | sequence a proof |
| `(intro x y ...)` | introduce binders |
| `(rfl)` | reflexivity |
| `(omega)` | linear arithmetic |
| `(decide)` | decide a decidable goal |
| `(simp a b ...)` | simplify with lemmas/locals |
| `(simp-only a b ...)` | simplify with only those lemmas |
| `(rw t1 t2 ...)` | rewrite left-to-right |
| `(unfold f g ...)` | unfold definitions |
| `(have h type proof)` | local hypothesis |
| `(rcases h [p1 p2 ...])` | destruct a hypothesis |
| `(induction vars fname case ...)` | use `fname.induct` |
| `(induction-case case1 [x hx] body...)` | one induction case |
| `(exact term)` | close with a term |
| `(constructor)` | apply the goal constructor |
| `(or-left)` / `(or-right)` | choose a disjunct |
| `(all-goals f1 f2 ...)` | apply forms to every goal |

The public logic vars, proof macros, and theorem functions have docstrings:

```clojure
(:doc (meta (var jank2lean/tactics)))
;; => "Sequence proof forms. ..."
(:doc (meta (var lean-kernel.medium/fact-correct)))
;; => "Prove that the recursive fact computes the spec-fact specification."
```

Example, `fact-correct`:

```clojure
(defn fact-correct []
  (prove!
    (forall [n Nat]
      (eq (fact n) (spec-fact n)))
    (tactics
      (intro n)
      (induction n fact
        (induction-case case1 [x hx]
          (have h (or (eq x 0) (eq x 1)) (omega))
          (rcases h [rfl rfl])
          (all-goals (simp fact spec-fact)))
        (induction-case case2 [x hx ih]
          (rw spec-fact)
          (simp-only hx ite_false)
          (rw fact)
          (simp-only hx ite_false)
          (rw ih))))))
```

## Using Lean libraries

Yes. `prove-with-imports!` takes a jank collection of Lean module names:

```clojure
(ns leanlib-run (:require [jank2lean :as jl]))

(jl/prove-with-imports!
  ["LeanLibDemo"]
  ""
  (jl/forall [n Nat] (jl/eq (double n) (+ n n)))
  (jl/tactics
    (jl/intro n)
    (jl/exact (double_eq n))))
;; => ok
```

`LeanLibDemo.lean` defines `double` and `double_eq`; its olean is found through
`LEAN_PATH`. The same mechanism works for Mathlib or any other Lean library whose oleans
match the Lean toolchain; use `["Mathlib"]` (and the appropriate `LEAN_PATH`) instead of
`["LeanLibDemo"]`.

`prove-with!` remains as a low-level escape hatch for a raw Lean context string.
`proof` may also be a raw Lean string when explicitly needed, but the normal API is the
jank proof forms above.

## How it works

1. `JankRepl.lean` imports `Init`, hands the kernel environment to the dylib, loads
   `runtime.jank`, the host backend `jank2lean/host.jank`, the public `jank2lean.jank`
   library, then the example namespaces.
2. `jank_embed.cpp` evaluates jank forms. Every top-level `def`/`defn` is captured as
   source in a registry keyed by `ns/name`. REPL captures happen after evaluation; file
   captures happen before, so a file can define and prove in one pass.
3. `prove!` quotes the theorem and evaluates the proof macros into jank data. At runtime
   `jank2lean.runtime/prove-runtime!`:
   - resolves the theorem’s free symbols and fetches their captured definitions;
   - walks dependencies and emits only that slice;
   - translates the definitions, theorem, and proof forms to Lean;
   - calls `jankElabHost`, which runs `Lean.Elab.runFrontend` and therefore the kernel.
4. The result is `ok` or an error string. Unsupported constructs are rejected instead of
   being silently modeled as something else.

## Files

- `project.clj` — the jank project definition; `:main` is `lean-kernel.examples`.
- `repl.sh` — starts the Lean-hosted theorem REPL with the project sources.
- `nrepl.sh` — starts the Lean-hosted jank nREPL server (port 7888).
- `JankNRepl.lean` — headless nREPL host; loads the project and jank's nREPL server.
- `JankRepl.lean` — the Lean-hosted jank REPL; starts in `lean-kernel.examples`.
- `JankProve.lean` — batch runtime tests: same-file define+prove, slicing, constants,
  theorem shapes, cross-namespace definitions, hot reload building blocks, and real
  `fact`/`gcd` correctness proofs.
- `JankHot.lean` — define, prove, redefine, prove, and prove-that-the-old-theorem-fails.
- `JankLeanLib.lean` — external Lean library import test.
- `JankRun.lean` — load a jank file in-process.
- `src/jank2lean.jank` — public library: logic vars, `prove!`, proof macros, all
  documented.
- `src/jank2lean/host.jank` — installs the Lean C++ backend; loaded only by the
  Lean-hosted REPL.
- `src/jank2lean/nrepl.jank` — installs the nREPL eval capture hook and starts jank's
  nREPL server.
- `src/jank2lean/runtime.jank` — dependency slicing, model generation, proof translation,
  elaboration bridge.
- `src/lean_kernel/simple.jank`, `medium.jank`, `complex.jank` — ordinary jank definitions,
  specs, and callable theorem functions.
- `src/lean_kernel/examples.jank` — the `:main` namespace; requires the three examples.
- `src/runtime_run.jank` — scripted runtime proofs used by `JankProve.lean`.
- `src/collision_run.jank` — same short name in two namespaces.
- `src/macro_run.jank` — a macro used by a definition in its own namespace.
- `src/unsupported_run.jank` — unsupported constructs are rejected.
- `src/leanlib_run.jank` — external Lean import.
- `LeanLibDemo.lean` — the small external Lean library used by that test.
- `jank_kernel.hpp` / `kernel.cpp` — direct kernel bridge and definition registry.
- `jank_embed.cpp` — jank initialization, GC integration, eval, definition capture.
- `proofs.jank` — low-level direct kernel-term smoke test.
- `reload.jank` — plain jank hot-reload demo.

## Jank project / module resolution

The jank sources are a normal project:

```text
project.clj
src/jank2lean.jank
src/jank2lean/runtime.jank
src/lean_kernel/simple.jank
src/lean_kernel/medium.jank
src/lean_kernel/complex.jank
src/lean_kernel/examples.jank
```

`project.clj` sets `:main lean-kernel.examples`, which requires the three example
namespaces. The Leiningen plugin passes the project classpath as the jank module path,
so `jank2lean`, `lean-kernel.simple`, etc. resolve without hardcoded paths.

The theorem REPL is the Lean-hosted one:

```sh
./repl.sh
```

Then:

```clojure
(medium/fact-correct)
;; => ok

(complex/gcd-correct)
;; => ok

(ns lean-kernel.medium)
(fact-correct)
;; => ok
```

`./repl.sh` loads the project sources into the Lean process and starts in
`lean-kernel.examples`. The embedded jank runtime is configured with `src` on its module
path, so `(require '[lean-kernel.medium])` also works from the REPL.

The plain jank project REPL also resolves the modules:

```sh
lein jank repl
;; or:
jank --module-path src repl
jank --module-path src run src/lean_kernel/simple.jank
```

But standalone jank has no Lean backend, so a theorem call there returns:

```text
"error: theorem proving requires the Lean-hosted REPL (JankRepl.lean)"
```

Without `--module-path src` (or a project), `(:require [jank2lean ...])` cannot find
the module. That is the `runtime/module-not-found` error.

## CIDER / nREPL

Jank's own nREPL server runs inside the Lean process. Start it with:

```sh
./nrepl.sh
```

It listens on `127.0.0.1:7888` and writes `.nrepl-port`. In Emacs:

```text
M-x cider-connect-clj RET 127.0.0.1 RET 7888 RET
```

Open `src/lean_kernel/medium.jank` and evaluate `(fact-correct)`, or use the examples
namespace and evaluate `(medium/fact-correct)`. The nREPL eval hook captures definitions
before each eval, so `defn` in CIDER followed by `prove!` works in the same session.
Standalone `lein jank repl` uses the same nREPL protocol but does **not** have the Lean
backend; use `./nrepl.sh` for theorem checking.

## Build and run

```sh
./build-dylib.sh

# batch runtime proofs
lean --load-dynlib="$PWD/libjank_embed.dylib" --run JankProve.lean

# hot reload
lean --load-dynlib="$PWD/libjank_embed.dylib" --run JankHot.lean

# interactive theorem REPL
./repl.sh

# scripted REPL session
lean --load-dynlib="$PWD/libjank_embed.dylib" --run JankRepl.lean < demo.in

# external Lean library
lean -o LeanLibDemo.olean LeanLibDemo.lean
LEAN_PATH="$PWD" lean --load-dynlib="$PWD/libjank_embed.dylib" --run JankLeanLib.lean
```

`JankProve.lean` ends with:

```
runtime-collision: ok
runtime-macro: ok
runtime-unsupported: error: unsupported vector literal
runtime-twice: ok
runtime-slice: ok
runtime-def-fn: ok
runtime-const: ok
runtime-implies: ok
runtime-arrow: ok
runtime-and: ok
runtime-or: ok
runtime-exists: ok
runtime-iff: ok
runtime-not: ok
runtime-neq: ok
runtime-nested-binders: ok
runtime-hyphen: ok
runtime-let: ok
runtime-minmax: ok
runtime-pred: ok
runtime-add1: ok
runtime-fact: ok
runtime-gcd: ok
runtime-fact-correct: ok
runtime-gcd-correct: ok
```

`runtime-unsupported: error: ...` is expected; it verifies rejection.

## Current scope

- Source-level translation from expanded `def`/`defn` forms captured at eval time, not
  analyzer IR yet. Macros are expanded in the definition’s namespace.
- Jank names are mangled for Lean by replacing `-` with `_`.
- Single-arity functions; multi-arity and mutual recursion are not modeled yet.
- Recursive termination uses a `dec`/`mod`/`- 1` decreasing-argument heuristic.
- Arithmetic is modeled over `Nat`; jank integers are 32-bit, so large/negative values are
  outside the current model.
- A file is captured before evaluation, so it can define and prove in one pass. Redefining
  the same name several times *within one file* and proving between the definitions is not
  distinguished; the REPL capture path distinguishes each redefinition.
- The nested Lean frontend runs in the same process but declarations are not retained in
  the host environment after a proof.
- Unsupported jank constructs return an `error: unsupported ...` result.
