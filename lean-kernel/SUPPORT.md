# jank2lean support matrix

This file tracks what the kernel actually models, what is partial or
assumption-based, and what is rejected. “Supported” means the analyzer or source
model is translated and the result is checked by Lean's kernel. It does not mean
that arbitrary jank or C++ has exact semantics.

Legend:

- **Supported** — modeled and kernel-checked.
- **Partial / assumption** — modeled under an explicit boundary; not an exact
  proof of all runtime behavior.
- **Rejected** — returns `:status :error` or falls back to the source translator
  instead of silently approximating.
- **Roadmap** — not implemented yet.

## Language and IR

| Area | Status | Notes / evidence |
|---|---|---|
| Analyzer-IR definitions and dependencies | Supported | `src/analyzer_run.jank`, `JankProve.lean` |
| Source fallback | Partial | `:model-source :source`; fewer forms than analyzer IR |
| `do`, `if`, `let`, `case` | Supported | `src/ir_control_run.jank` |
| Named recursion | Supported | factorial/gcd demos |
| Multi-arity functions | Supported | `src/multi_run.jank` |
| Mutual recursion | Supported | `src/multi_run.jank` |
| Macros | Supported | expansion in the definition namespace; `src/macro_run.jank` |
| Simple `fn` lambdas in collection operations | Supported | used by `map`/`filter`; `src/collection_run.jank` |
| Non-recursive `letfn` and capturing closures | Supported | `src/collection_run.jank` |
| Recursive `letfn` over `Nat` parameters | Supported | structural recursion with `termination_by`/`decreasing_by`; `src/collection_run.jank` |
| Function-typed parameters | Supported | schema syntax `[:fn A B]` becomes `A → B`; `src/collection_run.jank` |
| Vector destructuring (let, params, `& rest`) | Supported | analyzer IR desugars to `nth`/`seq`/`next`; empty positions use the type default instead of nil; `src/collection_run.jank` |
| Map destructuring (`{:keys ...}`) | Supported | analyzer normalization recognized as identity on the `List (K × V)` map model; `src/collection_run.jank` |
| Protocols / multimethods / dynamic dispatch | Roadmap | generic jank construct; belongs in jankifier, not `jl`; no `jl/defprotocol` |
| C++ aggregates via `defcstruct` metadata | Supported | fields and methods auto-derived from `:jankifier/struct` on `defschema`; `src/cpp_struct_run.jank` |
| C++ aggregates via `cpp/raw` | Supported | schema type `[:* cpp/ns.Type]`, clang-extracted fields and simple return-expression methods; `src/raw_cstruct_run.jank` |
| C++ aggregates via explicit `defstruct-model` | Supported | explicit fallback for types not auto-extracted; `src/cpp_struct_run.jank` |
| `defrecord` / `deftype` / `reify` | Rejected / roadmap | generic jank constructs; belong in jankifier, not `jl`; model C++ aggregates with `defstruct-model` instead |
| Dynamic vars, runtime namespace manipulation | Rejected | outside the model |
| Vector literals and expression constructors | Supported | `src/collection_run.jank` |
| `count`, `nth`, `conj`, `first`, `rest` on vectors | Supported | `src/collection_run.jank` |
| `empty?` on vectors | Supported | `src/collection_run.jank` |
| Map literals, `get`, `count`, `assoc`, `dissoc`, `update`, `assoc-in`, `update-in` | Supported | association-list model; `src/collection_run.jank` |
| Set literals, `contains?`, `count` | Supported | list model; `src/collection_run.jank` |
| `map`, `filter`, `reduce`, `mapv`, `filterv`, `fold` over vectors | Supported | known functions and simple `fn` lambdas; `src/collection_run.jank` |
| Nested map/vector values | Supported | `:map-vec`, `:map-set`, `:map-map`, `:vec-vec`, `:set-vec`; `src/collection_run.jank` |
| Collection equality/induction-style laws | Supported | list-quantified map/count/id laws plus map/assoc laws; `src/collection_run.jank` |
| Collection schema keywords and vector type syntax | Supported | flat keywords plus `[:vec T]`, `[:set T]`, `[:map K V]` |
| Arbitrary-depth collection schemas | Supported | vector syntax `[:map :keyword [:map ...]]`; `src/collection_run.jank` |

## Loops and termination

| Area | Status | Notes |
|---|---|---|
| Canonical ascending/descending counter loops | Supported | `src/try_control_run.jank` |
| Loop translation from analyzer IR | Supported | `src/ir_control_run.jank` |
| `if`/`do`/`let`/`case` recur paths | Supported | `src/loop_measure_run.jank` |
| Nested loops | Supported | inner `recur` is isolated from the outer measure |
| Explicit affine `with-measure` | Supported | non-negative, affine decrease |
| Proof-carrying non-affine `with-measure-proof` | Supported | per-path Lean decrease obligations |
| Explicit `with-fuel` | Supported | exhaustion takes the exit branch |
| Unannotated loops in normal proving | Partial | partial `Except`; default fuel 64; exhaustion returns `"jank2lean nontermination"` |
| `prove-partial!` whole-slice partial mode | Supported | all functions `Except`-valued |
| General recursion termination | Partial | `dec`/`mod`/`quot`/`-1` heuristic for named recursion |
| `recur` through `try` or non-tail positions | Rejected | jank itself rejects these |

## Types and arithmetic

| Area | Status | Notes |
|---|---|---|
| Default untyped integer | Supported | `Int32` semantics |
| Detached `defschema` | Supported | canonical `[[name type] ...]` parameters; `:i8`..`:u64`, `:f32`, `:f64`, `:bool`, `:char`, `:nat` |
| `:nat` mathematical model | Supported | induction and Recursor proofs |
| Machine-width wrapping | Supported | `src/int_width_run.jank` |
| Floating-point proofs | Partial / roadmap | type mapping exists; proof coverage is limited |
| Arbitrary user-defined Lean datatypes | Roadmap | only C++ struct models and schemas today |
| Heap identity, aliasing, pointer provenance | Partial | `JankPtr` address/value/alive model; no heap mutation or provenance tracking |

## Effects and state

| Area | Status | Notes |
|---|---|---|
| Print-like output | Supported boundary | modeled as unit; `src/effect_boundary_run.jank` |
| Filesystem read/write | Supported boundary | `src/read_boundary_run.jank`, fsdb tests |
| Local atoms and top-level atom state | Supported | state threaded through calls, branches, loops |
| `swap!`, `reset!`, `deref` | Supported | `src/global_atom_run.jank` |
| `try`/`catch`/`finally` | Supported | tagged `Except`, `JankError.str`/`.num` |
| Typed catches and mixed payloads | Supported | `src/try_catch_types_run.jank` |
| Top-level escaping exceptions | Supported | `:uncaught` and `prove-except!` preserve `Except` |
| Stateful exception results | Supported | `Except (JankError × JankState)` |
| Concurrency: futures/threads/agents/refs/STM | Rejected / roadmap | no scheduler or interleaving model |
| Network, sockets, HTTP | Rejected / roadmap | no trace or protocol model |
| Time, randomness, env/process access | Rejected / roadmap | no semantic model |
| Dynamic `eval`/`require` | Rejected | outside the kernel |
| Arbitrary FFI | Rejected | needs an explicit model |

## C++

| Area | Status | Notes |
|---|---|---|
| Arithmetic, bitwise, shift operators | Supported | `src/bit_run.jank`, `src/cpp_builtin_run.jank` |
| Conversions | Supported | C++ conversion IR |
| Member access and member calls | Supported | `src/cpp_member_ir_run.jank` |
| `defstruct-model` structures | Supported | `src/cpp_struct_run.jank` |
| `cpp_new` / `cpp_delete` | Partial | value semantics; no heap identity |
| Compound assignment | Supported | `src/cpp_compound_run.jank` |
| `cpp_raw` | Model-required | `defcpp-raw` registration; unmodeled is rejected |
| Simple C++ template instantiations | Supported | type-parameter `using` instantiations with concrete field/method types; `src/raw_template_run.jank` |
| Inheritance and virtual dispatch | Supported | `[:* cpp/ns.Base]` schemas, clang-extracted hierarchy, closed Lean variant dispatch; `src/raw_virtual_run.jank` |
| Pointer fields and ownership flags | Partial | `JankPtr` fields plus `ptr-new`/`ptr-delete` ownership flags; no heap mutation or double-free prevention; `src/raw_pointer_run.jank` |
| C++ exceptions/RAII | Partial | clang-extracted destructor/throw metadata; catch/finally ownership cleanup tests; automatic destructor execution is not modeled; `src/raw_raii_run.jank` |
| Exact C++ semantics for `defcpp-raw` models | Assumption | the model-to-raw correspondence is user-supplied |

## Proof and tooling

| Area | Status | Notes |
|---|---|---|
| Universal/existential/equality lemmas | Supported | theorem DSL |
| `intro`, `rfl`, `omega`, `simp`, `rw`, `induction`, `cases` | Supported | `JankProve.lean` |
| Lean library imports | Supported | `prove-with-imports!`, `src/leanlib_run.jank` |
| Multi-arity/source fallback | Supported for covered forms | source fallback is narrower |
| Arbitrary Lean tactic scripts | Partial | raw context/proof escape hatch, not a general tactic UI |
| SMT/nonlinear arithmetic automation | Roadmap | only available Lean tactics |
| Mutation/regression checking | Supported | `src/mutation_run.jank` |
| Hot reload and persistent environment | Supported | `JankHot.lean`, `JankLeanLib.lean` |

## Workloads

| Workload | Status |
|---|---|
| fsdb append/log/store/recovery | Supported |
| Determinismo disk/node timelines | Supported |
| Elle rw-register histories | Supported |
| Arbitrary real projects | Roadmap; depends on covered jank/C++/effect surface |

## Roadmap to “everything”

“Everything” has to be built in layers. The practical order is:

1. **Collections and data structures**
   - ✅ vector literals, expression constructors, `count`, `nth`, `conj`,
     `first`, `rest`, `empty?`
   - ✅ map literals, `get`, `count`, `assoc`, `dissoc`, `update`
   - ✅ set literals, `contains?`, `count`
   - ✅ basic and nested collection schema keywords
   - ✅ `map`, `filter`, `reduce`, `mapv`, `filterv`, `fold`
   - ✅ arbitrary-depth collection schemas
   - ✅ collection equality/induction-style laws over `List` binders
   - ✅ `assoc-in`/`update-in`
   - ✅ non-recursive `letfn` and capturing closures
   - ✅ recursive `letfn` over `Nat` parameters
   - ✅ function-typed parameters via `[:fn A B]`
   - ✅ vector destructuring in `let`, parameters, and `& rest`
   - ✅ map destructuring with `{:keys [...]}`
   - ✅ C++ aggregates auto-modeled from `defcstruct` metadata
   - ✅ `cpp/raw` fields and simple methods extracted with clang
   - next: general first-class function values, richer collection
     induction principles
2. **Higher-order language**
   - ✅ local functions/`letfn` and capturing closures
   - ✅ function-typed parameters
   - general function values outside schemas
   - protocols/multimethods in jankifier (not `jl`)
3. **Effect and concurrency models**
   - traces for IO
   - scheduler/interleaving model for futures/threads/agents/refs/STM
   - time/randomness as explicit oracles
4. **Broader C++**
   - ✅ inheritance/virtual calls
   - ✅ simple type-parameter template instantiations
   - full template metaprogramming / dependent expressions
   - ✅ pointer fields and ownership-flag aliasing model
   - heap mutation/double-free prevention
   - ✅ exception/catch cleanup and destructor/throw extraction
   - automatic destructor execution
   - verified or checked `cpp_raw` models
5. **General termination and refinement**
   - user-supplied termination measures for named recursion
   - refinement/representation invariants for stateful and collection code
6. **Tooling**
   - better goal display and proof feedback
   - project-scale build/import integration

The invariant while expanding: unsupported constructs remain explicit errors or
documented assumptions. Nothing is approximated silently.

## Current evidence

```text
JankProve:   ok-statuses=179, analyzer-ir=25, source-fallback=0
JankHot:     0
JankLeanLib: 0
CTest jank:  Passed
Determinismo: 4919/629 timelines complete, ackBeforeSync found
Elle:        linear valid, stale invalid
```
