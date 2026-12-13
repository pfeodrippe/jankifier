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
;; => {:status :ok, :diagnostics [], :goals [], :dependencies ["demo/f"], ...}

(jl/status ...)
;; => :ok
```

`prove!` returns a structured result map:

```clojure
{:status :ok
 :diagnostics []          ; severity, message, line, column
 :goals []                ; unsolved-goal diagnostics on failure
 :dependencies ["lean-kernel.medium/fact" "lean-kernel.medium/spec-fact"]
 :assumptions ["untyped numbers use the mathematical Nat model; defschema ..." ...]
 :model-source :analyzer-ir
 :namespace "JankCheck22"
 :theorem "JankCheck22.jank_proved"
 :cached false
 :elapsed-ms 121}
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
;; => structured result map

(jl/status (lean-kernel.medium/fact-correct))
;; => :ok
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

## Caching and persistent Lean environments

Checks are content-addressed. Re-running the same theorem with the same model, proof,
imports, and context returns the previous result with `:cached true` and no Lean work.
Changing a definition changes the generated model, so the cache key changes automatically.

The Lean host keeps one persistent session environment per `(imports, worker)` pair.
Generated declarations live in unique `JankCheckN` namespaces, so a later proof can use
earlier theorems by their full names without redeclaration conflicts. The result includes
`:namespace` and `:theorem` for that reason.

The first check in a process pays the initial import cost (seconds for `Init.Omega`).
After that, small proofs typically take single-digit to low-hundreds of milliseconds;
cache hits report `:elapsed-ms 0`. Every result carries its own `:elapsed-ms`.

## Watch mode

```clojure
(jl/watch!)
```

After this, changing a captured definition re-runs every registered theorem whose
dependency slice intersects the changed var. Results are stored in
`(jl/statuses)`.

For example, redefining `gcd` with a base case of `200` produces a status entry:

```clojure
{:status :error
 :goals [{:severity "error"
          :message "unsolved goals\ncase case1\n... ⊢ 200 = a" ...}]}
```

Restoring the correct `gcd` re-runs the proof and returns to `:ok`.

Use `(jl/check-affected! keys)` to re-run affected theorems explicitly and
`(jl/unwatch!)` to turn automatic checking off.

## Parallel checks

`jl/check-many!` runs independent jobs as jank futures. Each job is
`[imports context theorem proof ctx]`:

```clojure
(jl/check-many!
  [[[] "" theorem1 proof1 "my.ns"]
   [[] "" theorem2 proof2 "my.ns"]])
```

Each worker gets a separate Lean session environment, so independent theorem slices can
be checked concurrently. Shared caches/status registries are atoms.

## Real workload: fsdb

`fsdb` is a filesystem-backed append-only store used as the first real program,
not a library namesake.

- `src/lean_kernel/real/fsdb/log.jank` — pure log encoding/lookup. Appends use
  jank's auto-promoting `+'`/`*'`, so the log does not wrap at 32 bits; the Lean
  model maps them to `Nat` arithmetic.
- `src/lean_kernel/real/fsdb/store.jank` — effect boundary. Each line is
  `<log>,<checksum>`; recovery takes the last checksum-valid line and ignores a
  torn tail.
- `src/lean_kernel/real/fsdb/main.jank` — CLI (`put`, `get`, `recover`).

Proved from analyzer IR:

```text
runtime-fsdb-append: {:status :ok, :diagnostics []}
runtime-fsdb-other: {:status :ok, :diagnostics []}
runtime-fsdb-latest: {:status :ok, :diagnostics []}
runtime-fsdb-value: {:status :ok, :diagnostics []}
runtime-fsdb-missing: :ok
```

Store behavior:

```text
runtime-fsdb-store-recover: true
runtime-fsdb-store-newest: true
runtime-fsdb-store-other: true
runtime-fsdb-store-missing: true
runtime-fsdb-store-compact-log: true
runtime-fsdb-store-compact-get: true
runtime-fsdb-store-compact-drops-other: true
```

`determinismo-model/FsdbDisk.lean` models the same checksummed record and
recovery with determinismo's `Determinismo.Disk`; `lake build` proves
`recover_empty`, `recover_singleton`, and `crash_before_sync_empty`, and evaluates:

```text
some { log := 42, checksum := 42 }   -- after a successful sync
none                                 -- power loss before the sync
```

`determinismo-model/FsdbNode.lean` adds the `NodeM` handlers (`Node.append`,
`Node.sync`, `Node.readFile`, `Node.reply`, `Node.halt`) and runs
`Search.exhaust` with power losses, torn writes, and failed syncs:

```text
correct, failed syncs:     complete: 4919 timelines, none broke
ackBeforeSync:             found after 224 timelines: not linearizable
correct, no failed syncs:  complete: 629 timelines, none broke
```

`PLAN.md` tracks the rest: full snapshot/index replay, multi-node forwarding,
and shrunken tapes replayed against the jank store.

`src/elle_run.jank` emits an Elle rw-register history from the fsdb log;
`elle-model/FsdbElle.lean` checks the same shape with the Elle Lean replica:

```text
linear: valid
stale: invalid
```

## Semantics assumptions

Every result includes an `:assumptions` vector, currently:

- untyped numbers use the mathematical `Nat` model; detached `defschema`
  annotations (`:i32`, `:u32`, ...) pin exact machine types where needed;
- effects and FFI are outside the model and are rejected when they appear in a
  pure slice;
- definitions and dependency edges now come from jank analyzer IR
  (`:model-source :analyzer-ir`) when the slice is supported; unsupported slices fall back
  to the source translator and report `:model-source :source`.

The IR serializer preserves source forms, local bindings, qualified var references, and
C++ operator identity (`cpp/jank.runtime.add`, `lte`, `is_zero`, etc.). This is the
default model path for the examples.

### Types: detached jankifier schemas

Type information is jankifier's, not Lean's. The same keywords `defcstruct` and
`defcfn` take (`:i8`..`:i64`, `:u8`..`:u64`, `:f32`, `:f64`, `:bool`, `:char`,
`:isize`, `:usize`) select the model type. `jank2lean.schema` maps them to Lean
(`:i32` to `Int32`, `:u32` to `UInt32`, and so on).

The schema is defined separately, referring to the var:

```clojure
(defn add32 [x] (+ x 1))
(jl/defschema add32 [x :u32] :u32)
```

The definition stays unannotated; the schema produces:

```lean
def add32 (x : UInt32) : UInt32 := x + 1
```

and wrapping is checked by the kernel:

```text
runtime-int32: :ok
runtime-int32-wrap: :ok   ; add32 4294967295 = 0
runtime-int32-i32-wrap: :ok
runtime-int64-i64-wrap: :ok
```

Functions without a schema use the mathematical `Nat` model, which keeps the
induction-heavy `fact`, `gcd`, and fsdb proofs simple. A schema pins the machine
type where that matters.

Effects are classified from the analyzer IR. A definition whose slice calls
`println` and friends is rejected with `:status :error` and a structured
`:effects` entry instead of being silently modeled as pure.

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
;; => {:status :ok, ...}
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
- `JankHost.lean` — persistent Lean check host: imports, session environments, diagnostics.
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
- `src/jank2lean/schema.jank` — jankifier type vocabulary mapped to Lean model types,
  plus the `defschema` registry.
- `src/jank2lean/runtime.jank` — dependency slicing, model generation, proof translation,
  elaboration bridge.
- `src/lean_kernel/simple.jank`, `medium.jank`, `complex.jank` — ordinary jank definitions,
  specs, and callable theorem functions.
- `src/lean_kernel/examples.jank` — the `:main` namespace; requires the three examples.
- `src/runtime_run.jank` — scripted runtime proofs used by `JankProve.lean`.
- `src/collision_run.jank` — same short name in two namespaces.
- `src/macro_run.jank` — a macro used by a definition in its own namespace.
- `src/unsupported_run.jank` — unsupported constructs are rejected.
- `src/analyzer_run.jank` — exposes jank’s analyzed IR as jank data.
- `src/int32_run.jank` — detached schemas and `UInt32`/`Int32` wrapping tests.
- `src/lean_kernel/real/fsdb/log.jank` — pure fsdb log and its proofs.
- `src/lean_kernel/real/fsdb/store.jank` — checksummed file store boundary.
- `src/lean_kernel/real/fsdb/main.jank` — fsdb command-line entry point.
- `src/fsdb_run.jank`, `src/fsdb_store_run.jank` — fsdb proofs and store checks.
- `determinismo-model/FsdbDisk.lean` — determinismo `Determinismo.Disk` model of
  the same checksummed recovery.
- `determinismo-model/FsdbNode.lean` — `NodeM` WAL handlers and exhaustive
  fault searches (separate Lake project).
- `src/effect_run.jank` — effect classification rejects effectful slices.
- `src/ir_control_run.jank` — `case` and `loop`/`recur` translated from analyzer IR.
- `src/multi_run.jank` — multi-arity, cross-arity, and mutual recursion.
- `src/mutation_run.jank` — parameterized mutation checks built from jank theorem
  and proof data.
- `src/elle_run.jank` — Elle rw-register history emitted from fsdb.
- `elle-model/FsdbElle.lean` — Elle Lean checker for the linear and stale
  histories (separate Lake project).
- `PLAN.md` — the real-program roadmap (filesystem DB, determinismo SDK, Elle).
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
;; => {:status :ok, ...}

(complex/gcd-correct)
;; => {:status :ok, ...}

(jl/status (medium/fact-correct))
;; => :ok

(ns lean-kernel.medium)
(fact-correct)
;; => {:status :ok, ...}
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
{:status :error :diagnostics [{:severity "error" :message "theorem proving requires ..."}]}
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
LEAN_PATH="$PWD" lean --load-dynlib="$PWD/libjank_embed.dylib" --run JankProve.lean

# hot reload
LEAN_PATH="$PWD" lean --load-dynlib="$PWD/libjank_embed.dylib" --run JankHot.lean

# interactive theorem REPL
./repl.sh

# scripted REPL session
./repl.sh < demo.in

# external Lean library
lean -o LeanLibDemo.olean LeanLibDemo.lean
LEAN_PATH="$PWD" lean --load-dynlib="$PWD/libjank_embed.dylib" --run JankLeanLib.lean
```

`JankProve.lean` output is structured. Representative lines:

```text
runtime-unsupported: {:status :error, :diagnostics [{:severity error, :message "unsupported vector literal" ...}], ...}
runtime-analyzer: def
runtime-int32: :ok
runtime-int32-wrap: :ok
runtime-int32-i32-wrap: :ok
runtime-int64-i64-wrap: :ok
runtime-int32-model: namespace JankCheck10 ... def add32 (x : UInt32) : UInt32 := x + 1 ...
runtime-effect: :error
runtime-effect-class: [[:effect println]]
runtime-ir-case: {:status :ok, :diagnostics []}
runtime-ir-loop: {:status :ok, :diagnostics []}
runtime-multi-1: {:status :ok, :diagnostics []}
runtime-multi-2: {:status :ok, :diagnostics []}
runtime-multi-cross: {:status :ok, :diagnostics []}
runtime-mutual-even: {:status :ok, :diagnostics []}
runtime-mutual-odd: {:status :ok, :diagnostics []}
runtime-mutation-append-ok: {:status :ok, :diagnostics []}
runtime-mutation-append-buggy: {:status :error, ...}
runtime-mutation-lookup-buggy: {:status :error, ...}
runtime-mutation-int32-ok: {:status :ok, :diagnostics []}
runtime-mutation-int32-buggy: {:status :error, ...}
runtime-elle-linear-history: [...]
runtime-elle-stale-history: [...]
runtime-arrow: {:status :ok, ..., :cached true, :elapsed-ms 0}
runtime-fact-correct: {:status :ok, :dependencies ["lean-kernel.medium/fact" "lean-kernel.medium/spec-fact"], :namespace "JankCheck22", ...}
runtime-cache: true
runtime-cumulative: :ok
runtime-parallel: [:ok :ok]
runtime-fact-value: :ok
runtime-gcd-value: :ok
```

`runtime-unsupported`, `runtime-effect`, and `runtime-int32-model` are expected.
The first two verify rejection (unsupported vector, effectful slice);
`runtime-int32-model` is a deliberately failing check used to print the generated
`UInt32` model source. All model-building checks in this run report
`:model-source :analyzer-ir` (24 results, 0 source fallbacks).
`runtime-cumulative` proves a second theorem by referencing the first theorem’s full
`JankCheckN` name, demonstrating the persistent Lean environment. `runtime-fact-value`
and `runtime-gcd-value` check that the Lean model computes the same concrete results as
jank for small values.

## Current scope

- Definitions and dependency edges are translated from jank analyzer IR when supported;
  otherwise the source translator is used and the result says `:model-source :source`.
  Macros are expanded in the definition’s namespace.
- The IR serializer covers functions, do/if/let, `case`, canonical `loop`/`recur`,
  calls, local/var references, literals, C++ calls/conversions, and named recursion.
  Other kinds are rejected or fall back.
- Jank names are mangled for Lean by replacing punctuation with `_`.
- Multi-arity functions get `<name>__<arity>` definitions; calls choose by argument
  count. Mutually recursive groups are emitted in a Lean `mutual` block.
- The source fallback still handles only single-arity definitions; the analyzer-IR
  path is the one with multi-arity and mutual recursion.
- Recursive termination uses a `dec`/`mod`/`quot`/`- 1` decreasing-argument heuristic.
- Untyped arithmetic uses Lean `Nat`; a detached jankifier schema (`:i32`, `:u32`, ...)
  selects the exact machine model (`Int32`, `UInt32`, ...). Effects are classified and
  rejected.
- A file is captured before evaluation, so it can define and prove in one pass. Redefining
  the same name several times *within one file* and proving between the definitions is not
  distinguished; the REPL capture path distinguishes each redefinition.
- The Lean host now retains a persistent session environment per `(imports, worker)`;
  declarations from successful checks can be reused by full name.
- Unsupported jank constructs return `{:status :error ...}` instead of being modeled.
