# jank2lean support matrix

This file tracks what the kernel actually models, what is partial or
assumption-based, what is intentionally out of scope, and what remains on the
roadmap. “Supported” means the analyzer IR (or explicit model) is translated
and kernel-checked by Lean 4 using only standard axioms (`propext`,
`Classical.choice`, `Quot.sound`), unless `{:trust #{:native}}` is explicitly
opted into and recorded in `:assumptions`.

## Legend

- **Supported** — modeled and kernel-checked by Lean 4.
- **Partial / assumption** — modeled under an explicit boundary recorded in
  `:assumptions`; not an exact proof of all runtime behavior.
- **Out of scope (by design)** — intentionally outside the proof kernel and
  explicitly rejected rather than silently approximated.
- **Roadmap** — planned, not implemented yet.

## Trusted Base (A5)

When `jank2lean` reports `:status :ok`, soundness rests on these components:

1. **Lean 4 kernel & `JankHost.lean` soundness audit.** Every theorem is
   elaborated in an isolated Lean 4 environment (`JankHost.lean`), verified to
   exist in the resulting environment, audited against `skipKernelTC`, and
   restricted to `[propext, Classical.choice, Quot.sound]`. `sorryAx` and user
   `axiom`s always fail. `native_decide`/`bv_decide` fail by default with
   `:reason :axiom-violation` and succeed only under explicit
   `{:trust #{:native}}` (recorded in `:assumptions`).
2. **jank analyzer & `jank2lean` translator.** Translation operates on live
   jank analyzer IR (`:model-source :analyzer-ir`). Faithfulness is checked by:
   - runtime differential conformance suites (`test/int_conformance_run.jank`,
     `../raft/proofs/raft/proof/diff_conformance_run.jank`, `../raft/proofs/diff_corpus_run.jank`),
   - pure-jank deep IR reference semantics (`src/jank2lean/ir.jank`) with
     CakeML-style shallow-to-deep translation certificates over real
     `raft.core` functions (`../raft/proofs/deep_semantics_run.jank`), and
   - language/runtime boundary theorems (`test/jank_lang_safety.jank`,
     `UPSTREAM.md`).
3. **Explicit external boundaries.** Unmodeled side effects, C++ `cpp/raw`
   blocks, and OS/network/disk primitives are rejected unless given an explicit
   boundary (`defcpp-raw`, `prove-with-effects!`, or environment abstraction
   `raft.proof.env`). Production framing, big-endian codecs, atomic durability
   guards, TCP buffering/send-budget/lifecycle, and TLS mTLS guards run in
   pure hot-reloadable jank proved directly by `jank2lean`, while the remaining
   C++ IEEE 802.3 CRC32 inner loop (`raft_cpp::Crc32BitStep`) is verified via
   clang-extracted C++ AST (`../raft/proofs/raft/proof/cpp_safety.jank`), alongside live
   chaos/soak/multiprocess suites.
4. **Visible assumptions.** Every check returns `:assumptions` listing every
   active boundary (integer width rules, nil defaults if any, `:trust #{:native}`
   if enabled, or C++ boundary models).

## Language and IR

| Area | Status | Notes / evidence |
|---|---|---|
| Analyzer-IR definitions and dependencies | Supported | `test/analyzer_run.jank` |
| Deep IR reference semantics & auto-generated shallow-to-deep D2 certificates | Supported | Pure-jank `src/jank2lean/ir.jank` + `../raft/proofs/deep_semantics_run.jank` (D1 fuel monotonicity + D2 certificates) AND 100% project-agnostic 3-tier flat SSA live Analyzer-IR D2 certificate generator (`src/jank2lean/d2_cert.jank` [`13` lemmas] + standalone `test/d2_cert_generic_run.jank` [`23` checks], zero `l/raw-tactic`): scalars, `:char`, strings (`subs`, `str`, `count`, `compare`), `[:maybe T]` options, persistent vectors/seqs (`take`, `drop`, `subvec`, `concat`, `nth`, `first`, `second`, `last`, `rest`, `reverse`, `conj`), maps/structs (`get`, `assoc`, `dissoc`, `update`, `contains?`), closure-capturing `filter`/`filterv`/`map`/`mapv`/`reduce`, `loop`/`recur`, `try`/`catch`/`throw` (`Except`), multi-atom `deref`/`reset!`/`swap!`, and public extension hooks (`register-type-encoder!`, `register-reduce-sim!`, `register-ir-lowerer!`); plus `../raft/proofs/d2_cert_run.jank` (`9` checks), `../raft/proofs/raft/proof/d2_raft_certs.jank` (`39` checks), and `../db/proofs/db/proof/lower_refinement.jank` (`39` checks) |
| Source fallback | Partial | `:model-source :source`; narrower than analyzer IR (`0` fallbacks in full manifest) |
| `do`, `if`, `let`, `case`, `cond` | Supported | `test/ir_control_run.jank`, `test/kw_case_run.jank` |
| Named recursion & mutual recursion | Supported | `test/multi_run.jank`, `test/recursion_measure_run.jank` |
| Multi-arity functions | Supported | `test/multi_run.jank` |
| Macros | Supported | expansion in the definition namespace; `test/macro_run.jank` |
| Simple `fn` lambdas, `letfn`, capturing closures | Supported | `test/collection_run.jank`, `test/lang_coverage_run.jank` |
| Recursive `letfn` over `Nat` parameters | Supported | structural recursion with `termination_by`/`decreasing_by`; `test/collection_run.jank` |
| Function-typed parameters (`[:fn A B]`), calls of a function that a record holds or a function gives (`((:apply m) x)`) | Supported | `test/collection_run.jank`, `test/d3_models_run.jank`, `test/function_values.jank`; a call of a map (`({1 5} 1)`) is refused |
| A function of which nothing is known (`l/defunknown`): what is proved holds for each one | Supported | `test/function_values.jank` |
| Nilable / optional values (`[:maybe T]` → `Option T`) | Supported | exact `nil`/`some`/`nil?`/`some?`/`(or opt default)` + `Option Struct` `get`/`assoc`/flow-narrowing with zero nil-default assumptions; `(get m k default)` of a map that may be `nil`; non-Option `nil?` still rejected; `test/maybe_option_run.jank`, `../raft/proofs/raft/proof/imperative_stack_safety.jank` |
| Vector & map destructuring (`& rest`, `{:keys ...}`) | Supported | `test/collection_run.jank` |
| Lazy sequence finite-prefix semantics (`take`/`drop`) | Supported | `test/d3_models_run.jank`, `test/lang_coverage_run.jank` |
| `pr-str`, `ex-message` | Partial / assumption | the text of a number, a boolean or a keyword is the one that jank writes; that of a string or a collection, and the message of a caught error, are texts that Lean knows nothing about: a theorem holds whatever they are; `test/names_and_bytes.jank` |
| Protocols / multimethods / records / `reify` (`l/defprotocol`, `l/extend-protocol`, `l/defmulti`, `l/defmethod`, `l/defrecord`, `l/reify`) | Supported | closed-dispatch Lean translation + live jank execution (D3.2); `test/dispatch_run.jank` |
| C++ aggregates via `defcstruct`, `cpp/raw`, or `defstruct-model` | Supported | clang-extracted fields/methods and explicit models; `test/cpp_struct_run.jank`, `test/raw_cstruct_run.jank`, `../raft/proofs/raft/proof/cpp_safety.jank` |
| Dynamic vars (`defdynamic`, `binding`) | Supported | sequential dynamic environment threaded through calls; `test/dynamic_run.jank` |
| Values of any type (`:any`): what they are (`int?`, `string?`, `map?`, `vector?`, ...), and taken as a type once that is known | Supported | `int?` is false beyond 64 bits, as in jank; the entries of a map that is read from an `:any` go through `(into {} m)`, so each key is there once; `test/any_values.jank` |
| Runtime namespace manipulation | Out of scope (by design) | intentionally outside the kernel model |
| Vectors and seqs (`count`, `nth`, `conj`, `into`, `first`, `rest`, `peek`, `reverse`, `empty?`, `take`, `drop`, `subvec`, `concat`) | Supported | both are a Lean `List`; which one it is comes from the code and the schemas, so `conj` and `into` add at the end of a vector and at the front of a seq. Refused where it can be either, where a seq reaches a parameter that is added to, `contains?` on a vector (jank asks it for an index), and `vector?` of a seq; `test/which_collection.jank` |
| More of clojure.core (`keep`, `mapcat`, `cons`, `keys`, `vals`, `sort`, `range`, `compare`, `min`, `max`, `boolean`, `when-let`, `if-let`, `take-while`, `starts-with?`, `ends-with?`, `includes?`) | Supported | `range` without a step; `sort` of numbers, texts and characters; `test/function_values.jank`, `test/loops_with_state.jank`, `test/names_and_bytes.jank`, `test/ranges.jank`, `test/soundness.jank` |
| `(apply + xs)`, `(apply * xs)`, `(apply concat xss)`, `(apply str xs)` | Supported | as the `reduce`, `mapcat` or `str/join` that does the same; `test/statement_words.jank` |
| A function that a `let` binds, a field that is asked about (`(if (some? (:note r)) (count (:note r)) 0)`, also in an `and`) | Supported | the function has the types of each place where it is used, and the field isn't nil there; `test/local_functions.jank` |
| Clojure's words in statements (`every?`, `some`, `not-any?`, `boolean`, `nth` with a default, `let` and `fn` that take values apart) | Supported | README, "What a statement can say"; what isn't translated is refused with its name; `test/statement_words.jank` |
| Layer-2 `jank2lean.core-stdlib`: direct verbatim `clojure/core.jank` ingestion (`select-keys`, `frequencies`, `group-by`, `update-vals`, `update-keys`, `drop-last`) + universally refined specs (`merge`, `merge-with`, `zipmap`, `butlast`, `drop-while`, `take-last`, `dedupe`, `interpose`, `interleave`, `partition`, `partition-all`, `map-indexed`, `abs`, and literal-path `get-in`) | Supported | Tier-1 functions are sliced verbatim from the installed `clojure/core.jank` via `lean_kernel::core_module_source_path` (`module_loader.find("clojure.core", origin::source)`) and checked by a linear-transient soundness verifier (`transient`, `assoc!`, `conj!`, `dissoc!`, `persistent!`, `find`, `reduce-kv`, `with-meta`, refusing aliased/discarded/un-persisted transients and bare `meta` reads). Tier-2 `loop*`/`lazy-seq`/C++ functions are universally proved in Lean 4 to refine real `clojure/core.jank` + `libclang`-translated `jank::runtime::abs` (`test/core_jank_refinement.jank`, `test/core_stdlib_run.jank`, `test/same_as_jank.jank`) |
| The value is the one jank gives | Checked | `test/same_as_jank.jank`: jank computes each of its small calls, and Lean proves that the model gives the same, in code and in statements |
| Not translated yet | Roadmap | `cycle`, `iterate`, `vector` as a function (`[a b]` is fine), dynamic-path `get-in`, `trim`, `apply` of other functions, `range` with a step, `sort` with an order, `split` by more than one character or with a limit; the message names the function, or says which arguments the model doesn't know |
| Maps (`get`, `count`, `assoc`, `dissoc`, `update`, `assoc-in`, `update-in`, `into`) | Supported | association-list model, in the order the keys were added, which every result says with its `:assumptions`: jank keeps that order up to 8 entries, and goes by hash beyond, so don't rely on it (sort, or show that any order does); `assoc` and `dissoc` also with several keys; `assoc-in` and `update-in` for a field of a struct that a map holds (`[k :field]`); `test/collection_run.jank`, `../raft/proofs/diff_corpus_run.jank` |
| Sets (`contains?`, `count`, `empty?`, `conj`) | Supported | a Lean `List` that `conj` adds a new item to once. Everything that shows an order is refused (`first`, `map`, `reduce`, `into`, `=`); `test/which_collection.jank` |
| Higher-order collection ops (`map`, `filter`, `reduce`, `mapv`, `filterv`, `l/fold`, `some`, `every?`) | Supported | also with a keyword as the function (`(map :id nodes)`) or one that was passed in; `test/function_values.jank`, `test/collection_run.jank`, `test/lang_coverage_run.jank` |
| Arbitrary-depth collection schemas (`[:vec T]`, `[:set T]`, `[:map K V]`, `[:maybe T]`) | Supported | `test/collection_run.jank`, `test/maybe_option_run.jank` |
| Language & runtime soundness theorems (J1–J10) | Supported | 25 kernel-checked theorems + 4 live repros covering `int64` wrap, `quot`/`rem`, `mod`, `nth`/`subvec`, nil/truthiness, C++ FFI boundaries; `test/jank_lang_safety.jank`, `UPSTREAM.md` |

## Loops and termination

| Area | Status | Notes |
|---|---|---|
| Canonical ascending/descending counter loops | Supported | `test/try_control_run.jank`, `../raft/proofs/diff_corpus_run.jank` |
| Loop translation from analyzer IR (`if`/`do`/`let`/`case` recur paths, nested loops) | Supported | `test/ir_control_run.jank`, `test/loop_measure_run.jank` |
| Explicit affine `with-measure` & proof-carrying `with-measure-proof` | Supported | per-path Lean decrease obligations; `test/loop_measure_run.jank` |
| Explicit `with-fuel` & stateful fueled loops (`jank_fuel_loop` / `l/state-loop-succ`) | Supported | linear-time tail-recursive `Sum α β` encoding (`jank_state_loop` reducible for `decide`, `jank_fuel_loop` irreducible with explicit 1-step `l/state-loop-succ` unfolding); `../raft/proofs/raft/proof/imperative_stack_safety.jank` |
| Unannotated loops in normal proving | Partial | 64 steps; past them the result is unknown and nothing can be proved of it; `test/soundness.jank` |
| Going through a collection with state (`doseq`, `mapv`, `some`, `not-any?` whose function reads or changes atoms) | Supported | one rule each instead of an induction: `l/doseq-keeps` (something stays true), `l/doseq-each` (the first `i` items are done), `l/doseq-fold`, `l/mapv-map`, `l/mapv-keeps`, `l/some-keeps`, `l/not-any-keeps`; `(doc l/doseq-each)` says how; `test/loops_with_state.jank` |
| Conditions: only `nil` and `false` are false | Supported | tested lookups are `Option`s; a bare collection as a condition is refused; `test/soundness.jank` |
| A lookup that finds nothing, passed on without a test | Supported | `nil` in a type that has one (`[:maybe T]`, `:any`), else a value of the type that nothing is known of, so no proof can take it for `0`; it is one of the type's values, so what holds of all of them holds of it; in a statement, `(= (get m k) nil)`, `(some? (first xs))` and `(= (get m k) (l/some-val v))` are about whether it is there; `test/nothing_found.jank`, `test/function_values.jank`. A `subs` out of range is cut to the string, listed under `nil_defaults` |
| `prove-partial!` whole-slice partial mode | Supported | all functions `Except`-valued; `test/partial_loop_run.jank` |
| General recursion termination | Partial / assumption | structural/measure heuristics plus explicit fuel |
| `recur` through `try` or non-tail positions | Out of scope (by design) | jank itself rejects these |

## Types and arithmetic

| Area | Status | Notes |
|---|---|---|
| Default untyped integer | Supported | `Int32` semantics; `test/int32_run.jank` |
| Detached `defschema` (`[[name type] ...]`) | Supported | `:i8`..`:u64`, `:f32`, `:f64`, `:bool`, `:char`, `:nat`, `:keyword`, `:any` (`JankVal`), `[:pair A B]`, `[:vec T]`, `[:map K V]`, `[:set T]`, `[:maybe T]`, `[:fn A B]`, `[:sfn A... R]`, `[:sefn A... R]` |
| `:nat` mathematical model | Supported | induction and Recursor proofs |
| `+'`, `-'`, `*'`, and `+`, `-`, `*` passed as functions | Supported | the first ones never wrap, a passed `+` wraps as a called one; `test/function_values.jank`, `test/any_values.jank` |
| Integers of two widths together (`(min an-i64 an-i32)`) | Supported | the narrow one is widened, as jank does; `test/soundness.jank` |
| Machine-width integers & return-range obligations (T6) | Supported | width schemas follow jank's real integer rules (32-bit wrap when both operands fit `Int32`, else 64-bit), `l/add-of-fits`/`sub-of-fits`/`mul-of-fits` lemmas, `l/check-return-range!` obligation checker, 48-case runtime conformance suite; `test/int_width_run.jank`, `test/int_conformance_run.jank`, `test/maybe_option_run.jank` |
| Floating-point proofs (`:f64`, IEEE 754 binary64) | Supported | native Lean `Float` + `l/f64-nan?`/`f64-inf?`/`f64-finite?`/`f64-abs` + universal 64-bit IEEE 754 classification/involution/clamp proofs & live `double` conformance; `test/float_safety_run.jank` |
| Arbitrary user-defined recursive Lean datatypes (`l/defdata` / `l/defadt` / `l/match`) | Supported | compiles to Lean `inductive` + `Inhabited`/`DecidableEq`/`Repr` with structural recursion, total `match`, and `l/induction`; `test/adt_run.jank` |
| Heap identity, aliasing, pointer provenance | Partial / assumption | `JankPtr` address/value/alive model; no mutable heap provenance |

## Effects, state, and concurrency

| Area | Status | Notes |
|---|---|---|
| Print-like output & filesystem read/write boundaries | Supported | modeled explicitly at boundary; `test/effect_boundary_run.jank`, `test/read_boundary_run.jank`, `test/fsdb_run.jank` |
| Local and top-level atoms (`swap!`, `reset!`, `deref`) | Supported | state threaded through calls, branches, loops; `test/global_atom_run.jank`, `test/atom_ref_run.jank` |
| `try`/`catch`/`finally` & escaping exceptions | Supported | tagged `Except`, `JankError`, stateful `Except (JankError × JankState)`; `src/try_*_run.jank`, `test/exception_result_run.jank` |
| Pluggable fault/network/disk environments (`raft.proof.env`) | Supported | composable fault profiles (`:no-faults`, `:drop-dup`, `:crash-restart`, `:full-faults`); `../raft/proofs/raft/proof/env.jank`, `../raft/proofs/raft/proof/env_demo.jank` |
| Time & randomness as explicit oracles (D3.6) | Supported | universally quantified over arbitrary `clock` and `rng` oracles; `test/d3_models_run.jank` |
| Concurrency interleaving scheduler oracle (D3.7) | Supported | atomic `swap!` safety proved across all schedules + non-atomic race counterexample proved; `test/d3_models_run.jank` |
| Network/IO traces | Supported | ordered send/persist event trace model (`raft.proof.world`, `raft.proof.servers`) |
| Dynamic `eval`/`require` | Out of scope (by design) | intentionally outside the kernel model |
| Arbitrary unmodeled FFI | Out of scope (by design) | requires an explicit `defcpp-raw` or effect boundary |

## C++

| Area | Status | Notes |
|---|---|---|
| Arithmetic, bitwise, shift, conversions, compound assignment | Supported | `(cpp/uint8_t x)` and the like convert as C++ does; the operators (`cpp/+`) only on `int` and, without bits, `double`; on other types they are refused; `test/cpp_numbers.jank`, `test/bit_run.jank`, `test/cpp_builtin_run.jank`, `test/cpp_compound_run.jank` |
| Member access/calls & `defstruct-model` / `defcstruct` | Supported | `test/cpp_member_ir_run.jank`, `test/cpp_struct_run.jank` |
| `cpp/raw` + libclang AST extraction, `defcpp-raw` & `l/defcpp-model` | Supported (boundary assumption) | unmodeled `cpp/raw` is rejected; `l/defcpp-model` models thin `cpp/*` syscall boundaries (recorded in `:assumptions`) so real imperative jank functions translate directly from Analyzer IR (`../raft/proofs/raft/proof/imperative_stack_safety.jank`, `../raft/proofs/raft/proof/cpp_safety.jank`) |
| Methods of `cpp/raw` structs | Supported | `return`, `if`, `?:`, variables, sums, bits, comparisons, and compile-time bounded `for (T i = start; i < end; ++i / i += step)` loops (`<= 64` trips, with pure local SSA reassignment and early `return` inside loops), using Clang's own C++20 types and conversions; dynamic/unbounded loops, `while`, top-level assignments, field mutations, and unmodeled calls are refused with `:why`; undefined behaviour (an `int32_t` that overflows) isn't noticed. The methods of a `defcstruct` are jank code and have jank's rules; `test/cpp_methods.jank`, `../raft/proofs/raft/proof/cpp_refinement.jank`, `../raft/proofs/raft/proof/runtime_collections_refinement.jank` |
| Templates & inheritance / virtual dispatch | Supported | concrete type-parameter instantiations and closed variant dispatch; `test/raw_template_run.jank`, `test/raw_virtual_run.jank` |
| `cpp_new`/`cpp_delete`, pointer ownership, C++ RAII/exceptions | Partial / assumption | `JankPtr` ownership flags + destructor/throw metadata (`test/raw_pointer_run.jank`, `test/raw_raii_run.jank`); automatic RAII unwind not modeled |

## Proof DSL and tooling (Track F)

| Area | Status | Notes |
|---|---|---|
| Canonical DSL (`defthm`, `deflemma`, `defprop`, `defspec`, `defclaim`, `l/given`) | Supported | strict inputs-only vector-pair binders `[[x T] ...]` (hypotheses inside `[[...]]` refused!) + lexical `(l/given [h1 (pred1 x) _ (pred2 x)] concl {:proof [...]})` + optional `{:proof [...] :by ... :uses [...] :trust ...}` map + ergonomic map-body named `l/defprop` structures (pure-`Prop` `structure ... : Prop` and `:exists` witness-bearing `Nonempty` structures) with `{:keys [...]}`/`{local :field}`/`:as` in `l/obtain`, direct `(:field h)` projection, and `{:field v}` construction; flat sigs, hyp-in-sig, and flattened keyword options all refused; `test/lemma_run.jank`, `test/api_run.jank`, `test/named_prop_run.jank` |
| Statement helpers (`l/prefix?`, `l/subset?`, `l/unique?`, `l/sorted?`) | Supported | with `@[simp]` lemmas; `test/track_f_run.jank` |
| Proof tactics (`l/auto`, `l/grind`, `l/omega`, `l/simp`, `l/simp*`, `l/if`, `l/when`, `l/rw`, `l/induction`, `l/cases`, `l/cases-on`, `l/obtain`, `l/have`, `l/given`, `l/raw-tactic`) | Supported | audited by `JankHost.lean`; `test/track_f_run.jank`, `src/jank2lean/stdlib.jank`, `../raft/proofs/raft/proof/refinement_safety.jank` |
| REPL/agent inspection & human audit (`l/goals`, `l/explain`, `l/model`, `l/lean`, `l/deps`, `l/users`, `l/stale`, `l/status`, `l/proved-vars`, `l/audit`, `l/audit-fn`, `l/audit-coverage`, `l/audit-tcb`, `l/print-audit`, `l/audit-markdown`) | Supported | structured `:reason`/`:hint` failure taxonomy, machine-verified `[lean-coverage]` gate (`100.0%`), and auto-generated proof-free `AUDIT_REPORT.md`; `test/inspect_run.jank`, `test/track_f_run.jank`, `test/audit_run.jank` |
| Lean-side counterexample search (`l/search!`) | Supported | evaluates translated model in Lean before proving; `../raft/proofs/raft/proof/servers_safety.jank` |
| Content-addressed on-disk + in-memory check cache | Supported | exact-key `.key`/`.edn` cache in `target/lean-cache` (of the prelude a key has the definitions, the lemmas with an attribute, and the plain lemmas that the check names: `sharedForCheck` in `JankHost.lean`) + parallel shard runner (`./tools/prove-all.sh --jobs 6`) |
| Opt-in native computation (`{:trust #{:native}}`) | Supported | `native_decide` rejected by default (`:axiom-violation`), allowed only with explicit opt-in recorded in `:assumptions`; `test/track_f_run.jank` |
| Mutation / non-vacuity checking | Supported | live-vs-mutant pairs across Raft core, cluster, C++, aux, and concurrency (`mutation_run.jank`, `cpp_safety.jank`, `aux_safety.jank`, `d3_models_run.jank`) |
| Hot reload, nREPL workflow & `@check`/`@eval` runner | Supported | `lein repl` (`src/jank2lean/repl.jank`, `nrepl.jank`), `@check <ns>` / `@eval <form>` in `tools/manifest.txt` & `./tools/prove.sh` |

## Workloads

| Workload | Status | Notes / evidence |
|---|---|---|
| fsdb append/log/store/recovery | Supported | `test/fsdb_run.jank`, `test/fsdb_store_run.jank`, `../raft/proofs/diff_corpus_run.jank` |
| Elle rw-register histories | Supported | `test/elle_run.jank` |
| Raft core, server, cluster, & binary wire/WAL runtime | Supported | binary TLV + CRC32 framing (`../raft/src/raft/bin.jank`), nonblocking TCP & mutual TLS (`../raft/src/raft/tcp.jank`, `../raft/src/raft/tls.jank`), every state on the disk before it is told to others (`../raft/src/raft/storage.jank`, `../raft/src/raft/durable.jank`, `../raft/src/raft/server.jank`) |
| Raft snapshots, compaction & `InstallSnapshot` | Supported | repeated compaction, snapshot config/client-result propagation, `InstallSnapshot` RPC; proved in `commit_safety.jank`, `client_safety.jank` |
| Raft dynamic membership (§4.1 single-server) | Supported | 6 dynamic safety theorems (`membership_safety.jank`) + 2 bounded liveness theorems (`membership_liveness.jank`) |
| Raft production features (PreVote, ReadIndex, LeaderTransfer, Learners, pipelining, batching, WAL rotation) | Supported | proved in `prod_features_safety.jank`, `ops_safety.jank`, `perf_bounds.jank`, `storage_safety.jank`, `transport_safety.jank` |
| Raft vote-counting & quorum intersection | Supported | duplicate-free quorum intersection (`quorum.jank`) and vote dedup bridge (`votes.jank`); one leader per term over the whole cluster is `node_safety.jank` |
| Raft real imperative stack & end-to-end refinement proofs (`durable`, `bin`, `tcp`, `tls`, `transport`, `server`, `metrics`, `cli`, `wal`, `storage`, `linearizable`, `cluster`, `client`, `disk_store`, `rpc`, `reactor`, `http_obs`) | Supported | 16 whole-stack checks (`imperative_stack_safety.jank`) + 11 refinement checks (`refinement_safety.jank`) + 22 full-coverage whole-stack/process checks & mutants (`full_coverage_safety.jank`, `full_coverage_stack_safety.jank`, `full_coverage_node_safety.jank`, `full_coverage_cli_safety.jank`) + 24 production-hardening checks & mutants (`prod_storage_safety.jank`, `prod_rpc_safety.jank`, `prod_ops_net_safety.jank`) + 15 full-stack D2 deep-IR certificates (`d2_raft_certs.jank`); zero `defmodel` on jank code, CI `[lean-coverage]` gate **`100.0%` (`556/556`, `0` uncovered)** |
| Raft unified production entrypoint, storage, client RPC, reactor, live `SIGHUP` mTLS hot-reload & HTTP observability | Supported | Single unified `raft.cli/run-node!` (`../raft/src/raft/cli.jank`, `packages/raft/README.md`) wiring `F_FULLFSYNC` segmented WAL + CRC32 `pread`-streamed snapshots (`../raft/src/raft/disk_store.jank`, `../raft/src/raft/durable.jank`), binary TLV client/admin RPC with live `NotLeader` redirect + proposal backpressure + bounded TTL/capacity session GC (`../raft/src/raft/rpc.jank`), OS `kqueue`/`epoll` reactor (`../raft/src/raft/reactor.jank`), live `SIGHUP` zero-downtime mTLS cert hot-reload (`../raft/src/raft/tls.jank`, `../raft/src/raft/transport.jank`), and HTTP/1.1 `/metrics`/`/healthz`/`/readyz` (`../raft/src/raft/http_obs.jank`); verified live on 3 OS `raft.cli/run-node!` processes in `tools/raft-prod-chaos.sh` |
| Raft I/O/codec/TLS/TCP, cross-module seams, whole-system & differential conformance | Supported | 30 pure-jank + C++ CRC32 checks (`cpp_safety.jank`), 11 server-extension/seam checks (`server_ext_safety.jank`), 7 whole-system end-to-end checks (`system_safety.jank`), 12 aux checks (`aux_safety.jank`), 51+15 runtime-vs-Lean differential checks (`diff_conformance_run.jank`, `diff_corpus_run.jank`) |
| Raft chaos, linearizability, soak, benchmark & multi-process crash tests | Supported | `raft_chaos_run.jank`, `raft_linearizable_run.jank`, `raft_soak_run.jank`, `raft_prod_soak.jank`, `raft_bench.jank`, `tools/raft-multiprocess-chaos.sh` |
| Lower-level LLVM `.ll` / Mach-O ARM64 / ELF64 x86-64 binary ingestion, generic built-in `jank2lean.bin-verify`, byte-slice memory, full Sail/SDM ISA & ABI proofs | Supported | 100% project-agnostic pure-jank decoders & live binary/IR verifier (`llvm_ir.jank`, `mem.jank`, `isa.jank`, `bin_ingest.jank`, `bin_verify.jank` + `lean_kernel::cpp_raw_struct_sources()` via `libclang` cursor extents, standalone `test/bin_verify_run.jank` + `verify-aot-binary!`/`verify-cpp-kernel!`/`verify-cpp-struct-compiled!`) proved & live-verified against REAL `clang++ -O2` Mach-O64 ARM64 & ELF64 x86-64 binaries, LLVM `.ll` IR, all 4 AOT workspace binaries, and all 11 live `libclang`-extracted `raft_cpp`/`db_cpp` structs (`llvm_validation_run.jank`, `mem_safety_run.jank`, `isa_kernel_run.jank`, `binary_ingest_run.jank`, `isa_full_run.jank`, `tools/verify_workspace_binaries.jank`) |
| Raft consensus, linearizability, reconfiguration & crash-recovery safety | Supported | 13 general consensus/linearizability/crash theorems + 4 non-vacuity mutants (`../raft/proofs/raft/proof/consensus_safety.jank`: Figure 8 no indirect commit, no uncommitted SM reads, deposed-leader ReadIndex exclusion, cross-leader RYW, out-of-order `AppendEntriesResponse` monotonicity, idempotent `AppendEntries`, uncommitted config rollback, removed-node isolation, `InstallSnapshot` livelock/dedup, `PreVote`, `TimeoutNow`, torn WAL atomic vote recovery) + 4 production Raft bugs fixed (#37–#40) |
| *Hitchhiker's Guide to Logical Verification* (2025) tutorial (`../hitchhikers-guide/`) | Supported | Standalone 14-chapter idiomatic jank tutorial (`92` `defthm`s + `2` `deflemma`s, pp. 3–198, zero `.lean` files, zero `sorry`, standard Lean axioms only); verified via `../hitchhikers-guide/run-all.sh` |

## Raft safety and liveness properties

Scope of the cluster theorems: nodes run the translated `raft.server`
handlers (`handle!`, `tick-at!`, `submit!`, `submit-client!`). Their I/O is
modeled by `raft.proof.world` (`send!` and `persist!` as an ordered event log,
with real TCP/TLS and `fsync` verified separately by C++ AST proofs and
multiprocess chaos tests). The network drops, duplicates, and reorders
arbitrarily; nodes may crash after any I/O prefix and restart from disk. All
theorems use only Lean's standard three axioms (`propext`, `Classical.choice`,
`Quot.sound`).

| Property | Status | Evidence |
|---|---|---|
| Election safety (static & dynamic) | Supported | `cluster-election-safety`, `cluster-election-safety-history` (`servers_safety.jank`), `dyn-cluster-election-safety` (`membership_safety.jank`); send-first mutant broken & found by `l/search!` |
| Leader append-only | Supported | `cluster-leader-append-only` (`entries_safety.jank`) + node-level `proofs.jank` |
| Log matching (static & dynamic) | Supported | `cluster-log-matching`, `cluster-unique-entries` (`logmatch_safety.jank`), `dyn-cluster-log-matching` (`membership_safety.jank`) |
| Leader completeness (static & dynamic) | Supported | `cluster-leader-completeness` (`commit_safety.jank`), `dyn-cluster-leader-completeness` (`membership_safety.jank`) |
| State-machine safety (static & dynamic) | Supported | `cluster-state-machine-safety` (`commit_safety.jank`), `dyn-cluster-state-machine-safety`, `dyn-cluster-commands-safety` (`membership_safety.jank`) |
| Client deduplication & result agreement | Supported | `cluster-client-dedup`, `cluster-client-results-safety` (`client_safety.jank`) |
| Bounded liveness | Supported | static election/commit/all-commit (`liveness.jank`), dynamic add/remove peer (`membership_liveness.jank`) |
| Binary codec, WAL, CRC32 & TCP/TLS framing safety | Supported | `storage_safety.jank`, `transport_safety.jank`, `cpp_safety.jank` |
| Whole-system end-to-end safety (wire auth + server + ops + protocol + torn WAL + dynamic membership + KV SM) | Supported | `raft-whole-system-election-safety`, `raft-whole-system-kv-state-machine-safety`, `raft-whole-system-handle-stale-term-timer`, `raft-whole-system-wal-client-dedup`, `raft-whole-system-dynamic-wire-safety` + 2 mutants (`system_safety.jank`) |
| PreVote & ReadIndex write nothing | Supported | `perf_bounds.jank` |

## Current evidence

Every theorem of the four projects, on 2026-12-25 (`../jank2lean/tools/prove-all.sh` in the folder of each):

| Project | Theorems | Not as expected |
|---|---|---|
| `jank2lean` | 406 | 0 |
| `raft` | 425, which reach all 458 functions of `raft/src` | 0 |
| `db` | 121 | 0 |
| `hitchhikers-guide` | 92 | 0 |

A theorem that is meant to fail (a mutant, a refusal) says so with `:expect`, and counts as
expected only when it fails for that reason. Raft's theorems are listed in
`../raft/AUDIT_REPORT.md`; real processes under faults are run by
`../raft/tools/raft-multiprocess-chaos.sh` and `../raft/tools/raft-prod-chaos.sh`.
