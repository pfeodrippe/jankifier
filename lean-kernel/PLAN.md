# Plan: real jank programs with kernel-checked models

This plan starts after the Lean-hosted jank theorem pipeline is green. It is deliberately
about *real* programs: no placeholder namespace is named after a library. `lean-kernel`
checks models of jank code; the examples below are programs a user could run.

## Already done (the base)

- jank runs in-process inside Lean; `prove!` takes a theorem form and a proof form from
  the jank REPL/nREPL, never a file path.
- Models are built from jank analyzer IR by default (`:model-source :analyzer-ir`).
- `case`, canonical `loop`/`recur`, C++ operators, named recursion, multi-arity
  functions, mutual recursion, and multi-definition dependency slices are translated.
- Effects are classified from IR. An effectful slice is rejected with a structured
  `:effects` value instead of being silently modeled as pure.
- Types use jankifier's vocabulary, not a Lean-only annotation:
  - detached: `(defn f [x] ...)` followed by `(jl/defschema f [x :i32] :i32)`.
  Definitions stay unannotated.
  `jank2lean.schema` maps `:i8`..`:u64`, `:f32`, `:f64`, `:bool`, `:char`, `:isize`,
  `:usize` to their Lean counterparts. No schema means the mathematical `Nat` model.
- Persistent Lean environments, content caching, dependency watch, and parallel checks
  are in place.
- Mutation checks are parameterized jank code: `src/mutation_run.jank` builds the
  theorem and proof as data and runs the same harness on a correct definition and
  a mutant (`:ok` vs `:error`).

## Workload 1: fsdb, a real filesystem-backed store (implemented)

`fsdb` is now running code, not a sketch:

- `src/lean_kernel/real/fsdb/log.jank`: the pure append-only log. A record is
  `key * base + value + 1`; a log is a sequence of records in base
  `radix = base * base + 1`. Appends use jank's auto-promoting `+'`/`*'`, so the
  on-disk log is arbitrary precision, not a 32-bit wrap; the Lean model maps
  those operations to `Nat` arithmetic, which is exact for this non-negative
  encoding.
- `src/lean_kernel/real/fsdb/store.jank`: the effect boundary. Each line is
  `<log>,<checksum>`; `recover` takes the last checksum-valid line, so a torn or
  garbage tail is ignored. `append!`, `lookup!`, `compact!`, and `reset!` are
  runnable.
- `src/lean_kernel/real/fsdb/main.jank`: CLI (`put`, `get`, `recover`).
- `src/fsdb_run.jank` and `src/fsdb_store_run.jank`: batch checks and store tests.

Proved through `prove!`/`defschema` from analyzer IR:

1. `lookup-append-correct`: appending a record makes that key read back as its
   value.
2. `latest-write-wins`: a later append for the same key shadows the earlier one.
3. `lookup-append-other-correct`: appending a record does not change another
   key.
4. Concrete write/read and missing-key checks by reduction.

The store test covers newest-write-wins, other-key preservation, checksum
rejection of a torn tail, recovery, and single-key compaction.

Still open for workload 1: a full snapshot/index layer that preserves all keys,
and replay of a multi-record history as a first-class pure function.

## Workload 2: determinismo's SDK for the disk boundary (implemented)

`determinismo-model/` is a separate Lake project pinned to Lean v4.36.0. It
depends on the SDK at `determinismo-examples/determinismo/sdk/lean` (GitHub:
`determinismo-dst/determinismo-examples`, `determinismo/sdk/lean`).

- `FsdbDisk.lean`: checksummed `Record`, `recover` over `Determinismo.File`
  using `readAt`/`corrupt`, `recover_empty`, `recover_singleton`,
  `crash_before_sync_empty`.
- `FsdbNode.lean`: a one-node register on the same checksummed WAL, written
  with `Node.append`, `Node.sync`, `Node.readFile`, `Node.reply`, and
  `Node.halt`. Two variants: `correct` (sync before replying) and
  `ackBeforeSync` (reply first). `properties.final` is linearizability of the
  client history.

`Search.exhaust` on a small world with power losses (`crash := true`), torn
writes (`torn := true`), and failed syncs:

```text
correct, failed syncs:        complete: 4919 timelines, none broke
ackBeforeSync:                found after 224 timelines: not linearizable
correct, no failed syncs:     complete: 629 timelines, none broke
```

This is the bridge: the jank store is the implementation, the determinismo
model is the fault specification, and the counterexample history is the
witness.

Still open for workload 2: multiple nodes/forwarding, `Search.shrink` tapes
replayed against the jank store, and directory/rename compaction semantics.

## Workload 3: Elle rw-register histories (started)

- `src/elle_run.jank` emits an Elle-shaped rw-register history from the fsdb
  log. Its first operation uses `fsdb/log-lookup` to obtain the written value.
- `elle-model/FsdbElle.lean` is a Lake project depending on the Elle Lean
  replica at `determinismo-workloads/workloads/elle/lean`. It checks the same
  histories with `Elle.RwRegister.check`.

```text
linear: valid
stale: invalid
```

The stale history is a write of 1 followed by a read of the initial `nil`.

Still open for workload 3: parse the jank-emitted EDN directly, add
list-append histories, and compare Elle's verdict with determinismo's
linearizability checker.

## Order

1. Regression pass: `JankProve.lean`, `JankHot.lean`, `JankLeanLib.lean`, `./repl.sh`,
   nREPL/CIDER, and CTest `jank` are green.
2. `fsdb` pure core, checksummed store, CLI, proofs, and store checks: done.
3. Determinismo `Determinismo.Disk` recovery, `NodeM` WAL handlers, and
   `Search.exhaust` over power losses/torn writes/failed syncs: done. Next are
   multi-node forwarding and shrink/tape replay.
4. Elle rw-register emitter + Lean checker: started (linear valid, stale invalid).
5. Extend the IR/effect coverage further (broader C++ operations, modelling effects
   instead of rejecting them).

## Verification commands

```sh
# Lean-hosted batch (structured results)
LEAN_PATH="$PWD" lean --load-dynlib="$PWD/libjank_embed.dylib" --run JankProve.lean

# REPL / nREPL
./repl.sh
./nrepl.sh

# jank backend tests in the Lean tree
make -C /Users/pfeodrippe/dev/lean4/build/release test ARGS="-R jank"

# determinismo SDK
cd determinismo-examples/determinismo/sdk/lean && lake build

# Elle Lean replica
cd determinismo-workloads/workloads/elle/lean && lake build
```
