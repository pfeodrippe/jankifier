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
| Dynamic vars | Supported | `defdynamic` defaults, native `binding`, and a dynamic environment threaded through function definitions and calls; sequential model only; `src/dynamic_run.jank` |
| Runtime namespace manipulation | Rejected | outside the model |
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
| Machine-width integers | Yes: width schemas use jank's own integer rules (32-bit wrap when both operands fit Int32, else 64-bit) plus an input range; 41-case runtime conformance test. Int32 `inc`/`dec`/`quot`/shift overflow edges are flagged `int: …` (T6) | `src/int_width_run.jank`, `src/int_conformance_run.jank` |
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
| Parameterized claim definitions | Supported | `l/defclaim` builds first-class claim values with flat `l/=>` implications and `:bool` auto-lifting (reusable across `l/defthm`, `l/search!`, `l/prove-theorem!`, and `l/have-theorem`); `src/raft/proof/servers.jank`, `src/raft/proof/membership.jank` |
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
| Raft core: election, replication, failover, persistence smoke | Supported | `src/raft/`, `src/raft_smoke_run.jank` |
| Raft runtime server: timeouts, transport, persistence, failover | Supported | `src/raft/server.jank`, `src/raft/transport.jank`, `src/raft_runtime_smoke.jank` |
| Raft TCP transport | Supported | nonblocking, length-prefixed EDN frames; `src/raft/tcp.jank`, `src/raft_tcp_smoke.jank` |
| Raft durable append log | Supported | fsync append and recovery of term/vote/entry/state records; `src/raft/durable.jank` |
| Raft snapshots and log compaction | Supported | repeated compaction to committed index, snapshot term/commands/`:snapshot-client-results`, Raft §7 `InstallSnapshot` RPC (Step 6 suffix preservation and log replacement), and full cluster safety proofs across compaction & snapshots (`raft-servers-snapshot-safety`, `raft-servers-state-machine-safety`, `raft-servers-leader-completeness`, `raft-servers-client-dedup`, `raft-servers-client-results-safety`); `src/raft_smoke_run.jank`, `src/raft/proof/commit_safety.jank`, `src/raft/proof/client_safety.jank` |
| Raft membership changes | Supported | Ongaro PhD §4.1 single-server add/remove with 2015 current-term-commit guard, log-replicated config entries, conflict rollback, and snapshot config propagation; 6 dynamic safety theorems (`raft-dyn-election-safety`, `raft-dyn-one-sender`, `raft-dyn-log-matching`, `raft-dyn-leader-completeness`, `raft-dyn-state-machine-safety`, `raft-dyn-commands-safety`) and 2 bounded liveness theorems (`raft-dyn-add-peer-liveness`, `raft-dyn-remove-peer-liveness`); `src/raft/proof/membership.jank`, `membership_safety.jank`, `membership_liveness.jank` |
| Raft client request IDs and deduplication | Supported | per-client request IDs deduplicate retries; results replicated through commit; `src/raft_client_run.jank` |
| Raft linearizability testing | Supported | exhaustive register-model checker over concurrent histories; Raft concurrent write/read history verified; `src/raft_linearizable_run.jank` |
| Raft chaos/fault injection | Supported | deterministic message drops/duplicates, leader partition, restart recovery; `src/raft_chaos_run.jank` |
| Raft authentication | Supported | mutual TLS with client-certificate verification plus bearer-token auth over TCP; forged frames are dropped; `src/raft_auth_run.jank`, `src/raft_tls_smoke.jank` |
| Raft TLS transport | Supported | nonblocking mutual TLS, CA and client-certificate verification; `src/raft_tls_smoke.jank` |
| Raft soak/fault testing | Supported | 25 rounds, 5 concurrent writes plus read per round, drops/duplicates, repeated leader partitions; `src/raft_soak_run.jank` |
| Production Raft hardening | Roadmap | multi-hour/nightly soak runs and adversarial history generation |
| Raft vote-counting proofs | Supported | kernel-checked proofs of live `raft.core/quorum`, `member?`, `add-vote`, `distinct-votes`, `majority?`; duplicate-only votes are rejected for 3- and 5-node quorums; `src/raft/proof/proofs.jank` |
| Raft duplicate-vote election regression | Supported | 5-node runtime: duplicate responses from one peer leave the node a candidate; a third distinct voter elects it; `src/raft_vote_run.jank` |
| Raft state-transition proofs | Supported | live `append-entries-state`, `advance-commit`, `vote-response-state`, `append-response-state`, `step`, `run`, plus vote/log helpers; term/commit/log projections and committed-prefix preservation; `src/raft/proof/proofs.jank` |
| Raft proof mutation checks | Supported | 14 live-vs-mutant pairs; live proofs `:ok`, mutants `:error`; `src/raft/proof/mutation_run.jank` |
| Raft quorum intersection | Supported | general theorem over arbitrary duplicate-free peer lists: two majorities cannot be disjoint; jl-native proof using `List.Nodup.length_le_of_subset`; mutation check; `src/raft/proof/quorum.jank` |
| Raft vote dedup bridge | Supported | `add-vote`, its fold, and `distinct-votes` preserve `List.Nodup`; fold and `distinct-votes` subset proofs; `src/raft/proof/votes.jank` |
| Raft majority intersection | Supported | live `majority?` bound to `quorum`; `distinct-votes` subset/Nodup; general quorum theorem corollary; `src/raft/proof/votes.jank` |
| Raft leader vote evidence | Supported | live `become-leader` preserves the electing vote set; a candidate that becomes leader via `vote-response-state` has a `majority?` vote set; `src/raft/proof/election.jank` |
| Raft vote log | Supported | ghost log records granted `(term, voter, candidate)`; grant appends, enqueue/vote-response preserve, `vote-for?` new records and is monotone under log growth, granted reply predicate, `messages-logged?` nil/append/enqueue, response-logged monotonicity, fold bridge, false-fold, accumulator identity, fold cons, tail, general append, monotonicity under vote-log growth, `events ++ messages` enqueue invariant, head-move preservation, vote-log-growth preservation, set-node/enqueue-all/broadcast/deliver-append/deliver-append-response/deliver-vote-response preservation, record-vote preservation, request-vote reply logging, deliver-one preservation, granted-state facts, one-grant-per-(term,voter) unicity, node-map lookup lemmas, candidate self-vote logging, `vote-response-state` membership/term/role/evidence preservation, cluster-level votes-evidence through set-node/enqueue/enqueue-all/record-vote all non-voting handlers, handler id preservation, node-id invariant for new-cluster and map lookup, nodes-ids preservation for set-node/enqueue/record-vote, state-to-key evidence conversion, cluster start-election evidence, vote-response eligibility facts, conditional evidence, granted-logged replies and per-message vote-response evidence, cluster-level deliver-vote-response preservation, all four deliver-* evidence branches (append, append-response via the named `append-response-advance?` predicate, request-vote) key-transport, node-list projection/enqueue-all lemmas and nodes-ids preservation for all four deliver handlers, plus split/product binder bridges and all eight per-message deliver-one step lemmas, both deliver-one dispatches (nodes and votes evidence), both run-fuel recursion equations, nodes-ids preservation through run-fuel, the logged-head lemma, votes-evidence preservation through run-fuel, the run/run-fuel equation, become-leader majority preservation, the vote-grant lock, the vote-log append characterization, the log-faithful invariant statement, preservation of log-unicity under record-vote, log-faithful preservation through set-node, record-vote, enqueue/enqueue-all, request-vote state, start-election, and deliver-request-vote, and the set-node/record-vote commutation; `src/raft/proof/election.jank` |
| Raft message representation | Supported | canonical `Message` struct and constructors with explicit `from`/`to`/payload fields, used by `core.jank`, `cluster.jank`, and `server.jank`; `src/raft/proof/model.jank` |
| Raft cluster node state | Supported | typed `ClusterState`/node lookup over the live cluster functions; concrete `new-cluster`/`node`/`set-node` kernel proofs plus general same-key and non-matching lookup lemmas; `src/raft/proof/model.jank` and `src/raft/proof/proofs.jank` |
| Raft cluster queue state | Supported | typed `Message` queue; live `send`/`send-all` and queue-count/node-preservation proofs; `src/raft/proof/proofs.jank` |
| Raft cluster delivery transition | Supported | live `deliver-one` over the typed `Message` queue; RequestVote grant/update kernel proof and mutation check; `src/raft/proof/proofs.jank` |
| Raft concrete cluster run | Supported | live 3-node election trace through 20 `deliver-one` steps; exactly one leader proved; kernel checked; `src/raft/proof/proofs.jank` |
| nREPL development workflow | Supported | nREPL `load-file` of core/cluster/model and nREPL `eval` of a proof; embedded jank module path set before jank init; verified `NREPL-PROOF {:status :ok}` |
| Raft cluster safety proofs | Supported | Raft's five safety properties for the real `raft.server`, in jank (`src/raft/proof/servers.jank` and the `*_safety.jank` files); see the next table |
| Arbitrary real projects | Roadmap; depends on covered jank/C++/effect surface |

## Raft safety and liveness properties

Target properties from the Raft paper/TLA+ specification, tracked separately
from the implementation slices above.

Scope of the cluster theorems: nodes run the translated `raft.server`
handlers (`handle!`, `tick-at!`, `submit!`, `submit-client!`). Only their I/O is
modeled (`raft.proof.world`): `send!` and `persist!` are one ordered event
log, and the real transport and fsync are the trusted boundary. The network
holds every message ever sent and delivers any of them to its addressee, in
any order, any number of times or never. A node may crash after any prefix
of a handler's I/O and restart from its disk. Ids are distinct and not -1
(`ids-ok?`). The log properties are for runs shorter than i32max actions,
since indexes are `:i32`. Every result lists its modeling assumptions
(`:assumptions`), and its axioms are only `propext`, `Classical.choice` and
`Quot.sound`.

| Property | Status | Evidence / gap |
|---|---|---|
| Election safety | Supported | `raft-servers-election-safety` and `raft-servers-election-safety-history` (`src/raft/proof/servers_safety.jank`): two leaders of one term are one node, at one point of a run and across time. The send-first mutant breaks it and `l/search!` finds the run. Earlier node-level work (quorum intersection, vote dedup, the `-1` sentinel and `from = candidate-id` fixes) is in `proofs.jank`, `votes.jank` and `election.jank`. |
| Leader append-only | Supported | cluster theorem `raft-servers-leader-append-only` (`src/raft/proof/entries_safety.jank`): a node that leads one term at two points of a run holds, at the later one, every entry it had at the first. Also the node-level live `step` theorem and mutation pair in `proofs.jank`. |
| Log matching | Supported | `raft-servers-log-matching` (`src/raft/proof/logmatch_safety.jank`): two nodes' logs that hold an entry with the same index and term hold the same entries up to it. An entry is fixed by its term and index (`raft-servers-unique-entries`). The send-first mutant breaks it. |
| Committed-prefix preservation | Supported | `run` restores the initial committed prefix; kernel proof of the general `entry-at` prefix/append lemma and mutation check |
| Vote stability | Supported | `run` enforces the same-term vote invariant at the dispatcher boundary; kernel proof and mutation check; per-transition derivation still pending |
| Leader completeness | Supported | `raft-servers-leader-completeness` (`src/raft/proof/commit_safety.jank`): a leader holds every node's log up to its commit index, for each node of its term or an earlier one. On the proof's ghost of leader logs, a committed position of one term is in every later term's leader log (`complete?`). The send-first mutant breaks it. |
| State-machine safety | Supported | `raft-servers-state-machine-safety` (`src/raft/proof/commit_safety.jank`): every two nodes hold the same entries up to the smaller of their commit indexes. The send-first mutant breaks it (two leaders of term 1 commit different commands at index 1). The runtime linearizability checker (`src/raft_linearizable_run.jank`) still tests histories of the running library. |
| Client deduplication & result agreement | Supported | `raft-servers-client-dedup` and `raft-servers-client-results-safety` (`src/raft/proof/client_safety.jank`): no node's log holds two distinct indices for the same `(client-id, request-id)`, and any two nodes with a cached `:client-results` entry for `[client-id request-id]` agree on the command. The send-first mutant breaks client-result agreement. |
| Bounded liveness (election, leader commit, full-cluster commit) | Supported | `raft-servers-election-liveness`, `raft-servers-commit-liveness`, `raft-servers-all-commit-liveness` (`src/raft/proof/liveness.jank`): for any non-empty cluster of `N >= 1` distinct real ids (excluding `-1` and `0`) and any command `cmd`, crash-free schedules of at most `N + 1`, `2N + 2`, and `3N + 2` actions elect a leader, commit `cmd` on the leader, and commit `cmd` on every node. Eventual liveness under fairness oracles remains roadmap. |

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
JankProve:   ok-statuses=372, analyzer-ir=26, source-fallback=0
JankHot:     0
JankLeanLib: 0
CTest jank:  Passed
Determinismo: 4919/629 timelines complete, ackBeforeSync found
Elle:        linear valid, stale invalid
```
