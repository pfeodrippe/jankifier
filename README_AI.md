# Jankifier: reference

This file is written and kept up to date by an AI assistant, as a reference for
the repository, all libraries published from it to Clojars, and how to use
them. [README.md](README.md) is the author's own.

This repository hosts a family of [jank](https://jank-lang.org) libraries
published to Clojars under `io.github.pfeodrippe/*`:

- **[`jankifier`](https://clojars.org/io.github.pfeodrippe/jankifier)**: C++ interop
  macros (`defcprotocol`, `defcstruct`, `defcstructs`, `defcfn`, `cpp-type`,
  `cpp-cast`, `cpp-fn`), `jankifier.nrepl` CIDER/Calva ops, and clj-kondo hooks.
- **[`jank2lean`](https://clojars.org/io.github.pfeodrippe/jank2lean)**: in-process
  Lean 4 theorem prover over real jank and C/C++ (`cpp/raw`) code, with built-in
  lazy POSIX/OS fault primitives (`jank2lean.posix`), Deep-IR certification
  (`jank2lean.d2-cert`), binary/IR verification (`jank2lean.bin-verify`), and
  REPL-driven proving. See also [jank2lean/README.md](jank2lean/README.md) and
  [PROOFS.md](PROOFS.md).
- **[`raft`](https://clojars.org/io.github.pfeodrippe/raft)**: formally verified
  Raft consensus library in jank with zero runtime Lean dependency
  ([raft/README.md](raft/README.md)).
- **[`db`](https://clojars.org/io.github.pfeodrippe/db)**: strictly serializable,
  MVCC replicated ordered key-value database built on `raft` with zero runtime
  Lean dependency ([db/README.md](db/README.md)).
- **[`cards`](https://clojars.org/io.github.pfeodrippe/cards)**: in-process Dear
  ImGui card window following a jank REPL ([cards/README.md](cards/README.md)).
- **[`supercollider-sys`](https://clojars.org/io.github.pfeodrippe/supercollider-sys)**,
  **[`bomsom`](https://clojars.org/io.github.pfeodrippe/bomsom)**, and
  **[`bomsom-viz`](https://clojars.org/io.github.pfeodrippe/bomsom-viz)**:
  embedded SuperCollider (`libscsynth` + `sclang`), REPL-driven sound synthesis,
  and live audio UI cards ([supercollider-sys/README.md](supercollider-sys/README.md),
  [bomsom/README.md](bomsom/README.md)).

## Contents

- [Libraries in this repository](#libraries-in-this-repository)
  - [jankifier](#lib-jankifier)
  - [jank2lean](#lib-jank2lean)
  - [raft](#lib-raft)
  - [db](#lib-db)
  - [cards](#lib-cards)
  - [supercollider-sys, bomsom and bomsom-viz](#lib-audio)
  - [Examples and companion directories](#examples-and-companion-directories)
- [Installing](#installing)
- [A first example](#a-first-example)
- [Types](#types)
- [defcprotocol](#defcprotocol)
- [defcstruct](#defcstruct)
- [defcstructs](#defcstructs)
- [defcfn](#defcfn)
- [cpp-type, cpp-cast and cpp-fn](#cpp-type-cpp-cast-and-cpp-fn)
- [REPL support: jankifier.nrepl](#repl-support-jankifiernrepl)
- [clj-kondo](#clj-kondo)
- [Developing jankifier](#developing-jankifier)
- [Limitations](#limitations)

## Libraries in this repository

Every push to `main` touching library code publishes an immutable release
version `YYYY.MM.DD-<sha7>` (for example `2026.12.28-3f7eb1f`) to Clojars and
verifies installation, production execution, Lean 4 proofs, and CIDER nREPL
jack-in from live Clojars on both Linux x86-64 and macOS ARM64.

| Artifact | Clojars | Role | Docs |
|---|---|---|---|
| `io.github.pfeodrippe/jankifier` | [Clojars](https://clojars.org/io.github.pfeodrippe/jankifier) | C++ interop macros, CIDER nREPL ops, clj-kondo hooks | This file, [README.md](README.md) |
| `io.github.pfeodrippe/jank2lean` | [Clojars](https://clojars.org/io.github.pfeodrippe/jank2lean) | In-process Lean 4 formal prover for jank & C/C++ (`:dev` dep) | [jank2lean/README.md](jank2lean/README.md), [PROOFS.md](PROOFS.md) |
| `io.github.pfeodrippe/raft` | [Clojars](https://clojars.org/io.github.pfeodrippe/raft) | Formally verified Raft consensus library (zero Lean runtime dep) | [raft/README.md](raft/README.md) |
| `io.github.pfeodrippe/db` | [Clojars](https://clojars.org/io.github.pfeodrippe/db) | Strictly serializable MVCC replicated ordered KV database | [db/README.md](db/README.md) |
| `io.github.pfeodrippe/cards` | [Clojars](https://clojars.org/io.github.pfeodrippe/cards) | In-process Dear ImGui card window following a jank REPL | [cards/README.md](cards/README.md) |
| `io.github.pfeodrippe/supercollider-sys` | [Clojars](https://clojars.org/io.github.pfeodrippe/supercollider-sys) | Embedded SuperCollider `libscsynth`, UGens, C API, and `sclang` | [supercollider-sys/README.md](supercollider-sys/README.md) |
| `io.github.pfeodrippe/bomsom` | [Clojars](https://clojars.org/io.github.pfeodrippe/bomsom) | REPL-driven audio synthesis on in-process SuperCollider | [bomsom/README.md](bomsom/README.md) |
| `io.github.pfeodrippe/bomsom-viz` | [Clojars](https://clojars.org/io.github.pfeodrippe/bomsom-viz) | Real-time `cards` widgets for `bomsom` (levels, scope, spectrum, sliders) | [bomsom/README.md](bomsom/README.md) |

### <a id="lib-jankifier"></a>`io.github.pfeodrippe/jankifier`

Core C++ interop macros and developer tooling for jank (documented in full in
the sections below):

- `jankifier.core`: `defcprotocol`, `defcstruct`, `defcstructs`, `defcfn`,
  `cpp-type`, `cpp-cast`, `cpp-fn` — define C++ structs, vtable protocols, and
  functions in idiomatic jank with zero-copy map conversion and compile-time
  checks.
- `jankifier.nrepl`: adds CIDER / Calva nREPL ops (`complete`, `info`, `eldoc`,
  `lookup`, `test`, `test-var-query`, `test-all`, `retest`, `test-stacktrace`)
  and fixes `eval-error` completion framing.
- `jankifier.cpp`: data-to-C++ codegen helpers.
- Ships exported `clj-kondo` hooks in the JAR.

### <a id="lib-jank2lean"></a>`io.github.pfeodrippe/jank2lean`

In-process Lean 4 formal verification library for real jank and C/C++ code
(normally added under `:profiles {:dev ...}` with proofs in `proofs/` so
production builds carry zero Lean dependency):

- **Direct jank → Lean 4 translation (`jank2lean`):** translates live jank
  Analyzer IR (pure functions, persistent collections, `atom`s, `try`/`catch`,
  `loop`/`recur`, records/ADTs/protocols/multimethods, fixed-width integers,
  IEEE 754 `:f64`, and `libclang`-parsed C++ structs & free functions) into
  Lean 4 and kernel-checks theorems using only standard Lean axioms
  (`propext`, `Classical.choice`, `Quot.sound`).
- **Proof & mutation testing DSL:** `l/defthm`, `l/deflemma`, `l/defprop`,
  `l/defspec`, `l/defmutant` (verifies proofs fail when bugs are injected),
  `l/search!` (bounded counterexample search before proving), `l/explain`,
  `l/goals`, `l/check!`, `l/check-ns!`, and `l/audit`.
- **Built-in lazy POSIX / OS fault models & proof automation (`jank2lean.posix`):**
  real jank or `cpp/raw` C/C++ code calling standard POSIX syscalls (`open`,
  `write`, `pwrite`, `read`, `fsync`, `fdatasync`, `fcntl`, `ftruncate`,
  `close`, `rename`, `unlink`, `mkdir`, `access`, `socket`, `connect`, `send`,
  `sendto`, `recv`, `clock_gettime`, `errno`) translates automatically onto
  multi-host fault-aware OS models (partial writes, `-errno` failures, unsynced
  file & directory-entry power-loss recovery via 1-arity `os/crash`, adversarial
  packet drops/dups/reordering, and `CLOCK_MONOTONIC` vs. `CLOCK_REALTIME` NTP
  jumps) with zero per-project `l/defcpp-model` boilerplate and zero overhead
  for pure proofs. Ships two layers of POSIX proof automation backed by
  universally-quantified `∀ p` `posix-*-elim` lemmas (zero new axioms):
  - **1-line automatic proofs (`os/posix-auto`):** `[(os/posix-auto my/fn!)]`
    symbolically steps straight-line POSIX chains (atomic temp+fsync+rename+dir-fsync,
    append-only WAL writes + fsync, monotonic clocks, direct jank or `cpp/raw`)
    with full mutant detection.
  - **Composable manual steppers (`os/step-*`):** `os/step-open-trunc!`,
    `os/step-open-append!`, `os/step-open-dir!`, `os/step-write!`,
    `os/step-write-append!`, `os/step-fsync!`, `os/step-fsync-append!`,
    `os/step-fsync-dir!`, `os/step-rename!`, `os/step-close!`, `os/step-errno!`
    for custom loops, retries, or multi-file protocols.
- **Deep-IR certification & binary verification:** `jank2lean.d2-cert`
  auto-certifies translated functions against an independent SSA Analyzer-IR
  interpreter (shrinking the translator TCB); `jank2lean.bin-verify` parses and
  cross-checks compiled Mach-O64 / ELF64 / LLVM `.ll` binaries and `clang++ -O2`
  C++ structs.
- **REPL & CLI runners:** `jank2lean.repl` (`lein repl` / CIDER jack-in) and
  `jank2lean.main` (`lein prove`).

### <a id="lib-raft"></a>`io.github.pfeodrippe/raft`

Production-oriented Raft consensus library written in jank with **zero runtime
Lean dependency** and 100% function-level proof coverage (659 theorems, 70
mutants across 36 shards in `raft/proofs/`):

- **Consensus:** leader election, PreVote (§9.6), CheckQuorum leader step-down
  (§6.2), Log Matching, Leader Completeness, State Machine Safety, ReadIndex
  linearizable reads (§6.4), leader transfer (`TimeoutNow`), single-server
  dynamic membership (`add-peer`, `remove-peer`), non-voting learners, and
  batched/pipelined `AppendEntries`.
- **Durability (`raft.storage`, `raft.durable`, `raft.bin`):** CRC32-framed
  WAL (`raft.log`) with `F_FULLFSYNC`/`fsync` + parent-directory `fsync`,
  incremental non-blocking compaction, and proved crash recovery.
- **Networking, security & observability:** non-blocking `poll` TCP + mutual
  TLS (OpenSSL) with zero-downtime `SIGHUP` certificate hot-reload, binary TLV
  client/admin RPC (`raft.rpc`) with auto-redirecting client and linearizable
  client dedup, and HTTP/1.1 `/metrics` (Prometheus), `/healthz`, `/readyz`
  (`raft.http-obs`).
- **Explicit typed I/O (`defcprotocol`):** `Disk`, `Links`, `PeerWire`, and
  `Observer` are injected explicitly for deterministic simulation and proving.

### <a id="lib-db"></a>`io.github.pfeodrippe/db`

Strictly serializable, multi-version (MVCC) replicated ordered key-value
database built on `io.github.pfeodrippe/raft` with **zero runtime Lean
dependency** (287 theorems across 30 shards in `db/proofs/`):

- **Transactions (`db.client`):** multi-key optimistic serializable
  transactions via `(db/transact! conn (fn [tx] ...))` with `db/get`,
  `db/put!`, `db/delete!`, and range `db/scan`, automatic leader discovery,
  retries, and at-most-once execution.
- **MVCC & storage engine:** non-blocking snapshot reads over up to 10,000
  versions, order-preserving binary tuple keys (`db.tuple/pack`,
  `db.tuple/unpack`), LSM-style SSTables with bloom filters, background
  flushing/compaction, key watches, and snapshot restore.

### <a id="lib-cards"></a>`io.github.pfeodrippe/cards`

In-process Dear ImGui card window following a jank REPL (inspired by Portal,
but running inside the same process with zero serialization):

- Displays values sent via `(tap> value)` and optionally every REPL evaluation.
- Supports custom card renderers and pinned cards bound to atoms that redraw
  live program memory (audio buses, tensors, state) every frame and mutate it
  directly from ImGui widgets.
- Serves jank's nREPL server enhanced with `jankifier.nrepl` ops.

### <a id="lib-audio"></a>`supercollider-sys`, `bomsom` and `bomsom-viz`

- **`io.github.pfeodrippe/supercollider-sys`:** embeds SuperCollider 3.14.1's
  audio server (`libscsynth`), 26 UGen plugins, C headers, and headless
  `sclang` directly in jank via `jank-build.bb`.
- **`io.github.pfeodrippe/bomsom`:** drives the in-process SuperCollider server
  from the jank REPL with OSC encoding/decoding, `World_SendPacket`, and
  SynthDefs (`bomsom.core`).
- **`io.github.pfeodrippe/bomsom-viz`:** real-time `cards` UI widgets for
  `bomsom` (server stats/CPU, level meters, oscilloscope, spectrum analyzer,
  and interactive synth control sliders).

### Examples and companion directories

- [examples/misc](examples/misc/project.clj): standalone Leiningen jank project
  consuming `jankifier`, `db`, and `jank2lean` directly from Clojars, with
  examples and proofs covering DB tuple keys, nested functions, C++ overflow
  catching, functional combinators, atoms, real POSIX crash-safe file writes,
  monotonic vs. realtime clocks, fencing tokens, and combined faults.
- [hitchhikers-guide](hitchhikers-guide/README.md): Lean 4 / `jank2lean`
  learning proofs (92 theorems).
- [specs](specs/README.md): Veil/TLA+ models and conformance harnesses.

## Installing

All libraries are published to Clojars under `io.github.pfeodrippe/*` as
immutable `YYYY.MM.DD-<sha7>` releases (check the Clojars links above for the
latest version; e.g. `2026.12.28-3f7eb1f`).

### From Clojars (recommended)

Put runtime libraries in `:dependencies`, and keep `jank2lean` in `:profiles
{:dev ...}` with proofs in `proofs/` so production builds have zero Lean
dependency:

```clojure
(defproject my-app "0.1.0-SNAPSHOT"
  :dependencies [[io.github.pfeodrippe/jankifier "2026.12.28-3f7eb1f"]
                 [io.github.pfeodrippe/db "2026.12.28-3f7eb1f"]]
  :plugins [[org.jank-lang/lein-jank "2026.11-1"]]
  :middleware [leiningen.jank/middleware]
  :source-paths ["src"]
  :main my-app.core
  :jank {:optimization-level 0
         :static? false}
  :profiles {:dev {:dependencies [[io.github.pfeodrippe/jank2lean "2026.12.28-3f7eb1f"]]
                   :source-paths ["proofs"]}}
  :aliases {"repl"  ["run" "-m" "jank2lean.repl" "--"]
            "prove" ["run" "-m" "jank2lean.main" "--"]})
```

Then run:

```sh
# Production run (no jank2lean / Lean on classpath)
lein with-profile -dev run

# Run the project's Lean 4 manifest from the CLI
lein prove --manifest tools/manifest.txt

# Start REPL / CIDER jack-in with jank2lean + jankifier.nrepl loaded (use for iterative checks)
lein repl
```

See [examples/misc](examples/misc/project.clj) for a complete runnable
consumer project.

**System prerequisites:**
- `jank`, Leiningen, and Babashka (`bb`)
- OpenSSL (`libssl-dev` on Linux, `openssl@3` via Homebrew on macOS) if using
  `raft` or `db`
- `elan` (Lean 4) and `libclang` (`libclang-dev` on Linux, Xcode CLT / LLVM on
  macOS) when using `jank2lean` in `:dev` (the first `:dev` run compiles the
  Lean bridge and AOT module cache once into `~/.cache/jank2lean`)

### From a git submodule / local checkout

You can also add this repository as a git submodule and put `src` (and
optionally `jank2lean/src`, `raft/src`, `db/src`) on `:source-paths`:

```clojure
(defproject my-app "0.1.0"
  :plugins [[org.jank-lang/lein-jank "2026.11-1"]]
  :middleware [leiningen.jank/middleware]
  :source-paths ["src" "lib/jankifier/src"])
```

On macOS, if `xcode-select -p` points to `/Applications/Xcode.app`, builds
which run in lein-jank's sandbox (such as `-sys` packages using CMake) need
`DEVELOPER_DIR=/Library/Developer/CommandLineTools`.

## A first example

```clojure
(ns my.app
  (:require [jankifier.core :refer [cpp-fn defcfn defcstruct]]))

(defcstruct Vec2
  "A 2D vector."
  [[:x :f64]
   [:y {:default 0.0} :f64]
   (fn length-squared :f64 [] (+ (* x x) (* y y)))])

(defcfn move :void
  "Moves p by v."
  [[p [:& Vec2]]
   [v [:& [:const Vec2]]]]
  (cpp/= (.-x p) (+ (.-x p) (.-x v)))
  (cpp/= (.-y p) (+ (.-y p) (.-y v))))

(defn -main [& args]
  (let [p (Vec2 {:x 3.0 :y 4.0})]
    (move p (Vec2 {:x 1.0}))
    (println (.length_squared p))))   ; 32.0
```

`Vec2` is the real C++ struct `my::app::Vec2`, and `move` is the real C++
function `my::app::move(Vec2 &, Vec2 const &)`, whose body is jank. C++ code
can use both, e.g. a C++ API taking a callback can be given `(cpp-fn move)`.

[README.md](README.md#example) has a bigger example, the same
[flecs](https://github.com/SanderMertens/flecs) program in C++, in jank with
`cpp/raw`, and in jank with jankifier.

## Types

The macros take types as data:

| Type | C++ |
|---|---|
| `:void` `:bool` `:char` | `void` `bool` `char` |
| `:i8` `:i16` `:i32` `:i64` | `int8_t` … `int64_t` |
| `:u8` `:u16` `:u32` `:u64` | `uint8_t` … `uint64_t` |
| `:f32` `:f64` | `float` `double` |
| `:isize` `:usize` | `ptrdiff_t` `size_t` |
| `:string` | `std::string_view` / binary-safe zero-copy jank string |
| `[:fn ret [arg ...]]` | C++ function pointer `ret (*)(arg...)` |
| `Vec2`, a symbol naming a `defcstruct` | its C++ name, e.g. `my::app::Vec2` |
| a string or another symbol, e.g. `"ecs_iter_t"` | that C++ type, as written |
| `[:* t]` | a pointer to `t` |
| `[:& t]` | a reference to `t` |
| `[:const t]` | `t const` |

`cpp-type` and `cpp-cast` also take template instantiations, see below.

Values cross between C++ and jank by value for keyword types, which jank
converts. Structs and other named C++ types cross by pointer or reference
(`[:* T]`, `[:& T]`) and arrive in jank as pointers, so `(.-x p)` reads a field
and `(cpp/= (.-x p) 1.0)` writes it.

Names are turned into C++ ones by replacing `-` with `_`, so `max-mp` is
`max_mp`. Names which aren't valid C++ identifiers (`alive?`) or are C++
keywords (`new`) are errors.

## defcprotocol

```clojure
(defcprotocol Disk
  "Strictly-typed durable file operations."
  (file-exists? :bool   [[this Disk] [path :string]])
  (write-to!    :void   [[this Disk] [path :string] [add? :bool] [data :string]])
  (read-file    :string [[this Disk] [path :string]]))
```

Defines a strictly-typed C++ protocol with runtime-checked vtable dispatch
(`Disk?` predicate + one dispatch function per method) and zero `object_ref`
untyped defaults. Any `defcstruct` can implement one or more protocols inline
using Clojure `defrecord`-style blocks (no `fn` keyword inside protocol blocks):

```clojure
(defcstruct OsDisk
  "POSIX implementation of Disk."
  []
  Disk
  (file-exists? :bool [[this OsDisk] [path :string]]
    (os-file-exists? path))
  (write-to! :void [[this OsDisk] [path :string] [add? :bool] [data :string]]
    (write-os-file! path add? data))
  (read-file :string [[this OsDisk] [path :string]]
    (bin/read-file path)))
```

`defcstruct` instances implementing protocols store an uncollectable static
vtable descriptor alongside GC-managed fields, enabling zero-`with-redefs`
explicit I/O injection across production code, deterministic simulators, and
`jank2lean` proofs (`l/model-cprotocols!`).

## defcstruct

```clojure
(defcstruct Name doc? {attrs}? [members])
```

Defines a C++ struct in the C++ namespace of the jank namespace (`my.app` →
`my::app`), and the macro `Name`, which builds one from a literal map of its
fields:

```clojure
(defcstruct Vec2
  "A 2D vector."
  {:layout :packed}
  [[:x :f64]
   [:y {:doc "Vertical component" :default 0.0} :f64]
   [:dims {:const 2} :i32]
   [:created {:var 0} :i32]
   (fn scaled :f64 "Squared length times k." [[k :f64]] (* k (+ (* x x) (* y y))))])

(Vec2 {:x 3.0 :y 4.0})   ; my::app::Vec2{3.0, 4.0}
(Vec2 [3.0 4.0])         ; the same, with the values in field order
(Vec2 {:x 3.0})          ; :y takes its default
(Vec2 [3.0])             ; the same: trailing fields with defaults can be left out
(Vec2)                   ; only if every field has a default
```

Leaving out a field without a default, giving an unknown one, or giving more
values than there are fields, is an error when the call expands. Integer
values work for float fields (`(Vec2 [4 1])`).

### Structs as jank maps

Each struct also gets a `jank::runtime::convert` specialization, which jank
uses when a struct value is given where a jank value is expected. The struct
becomes a map of its instance fields with keyword or struct types, keyed by
their names, so at runtime:

```clojure
(let [v (Vec2 [3 4])]
  (:x v)          ; 3.0
  (get v :y)      ; 4.0
  (keys v)        ; (:x :y)
  (= {:x 3.0 :y 4.0} (into {} v)))   ; true

(Vec2 [3 4])      ; in a REPL: {:x 3.0, :y 4.0}
```

Nested struct fields become nested maps. The map is a copy: changing it
doesn't change the struct, so write fields with `(cpp/= (.-x v) 1.0)`.
Static members and fields with other C++ types (pointers, strings with a C++
type) aren't in the map.

It works the other way too: a jank map given where C++ expects the struct,
e.g. to a C++ function taking a `Vec2`, becomes the struct. Fields left out
take their default value, or zero.

`(:x v)` and `(get v :x)` don't build the map: jank compiles them to a call
to `jank::runtime::get`, and each struct gets `get` overloads which C++ picks
by the static type of `v`, a struct or a pointer to one (so `(:x p)` works on
`defcfn` pointer arguments too). They read the field and box it, which costs
about the same as `(:x m)` on a jank map, around 5× a `(.-x v)` read, which
stays unboxed. Use `.-x` in hot code, and to write fields: the overloads
return `object_ref const`, so `(cpp/= (:x p) 1.0)` is a compile error rather
than a write to a temporary which silently does nothing (as it is for jank
maps).

Attributes:

- `:layout` is `:normal` (the default), `:packed` (`__attribute__((packed))`)
  or `:extern`, which currently generates the same struct as `:normal`.

Members, all in one vector:

- `[name type]` or `[name {props} type]`: an instance field. Props are
  `:default` (its default value, also a C++ default member initializer) and
  `:doc` (a C++ comment).
- `[name {:const value} type]`: a `static constexpr` member.
- `[name {:var value} type]`: a `static inline` member.
- `(fn name ret doc? [[arg type] ...] body...)`: a method, written in jank.
  - Its body sees the struct's instance fields with keyword types as locals,
    as copies, and its arguments.
  - Fields typed as another struct or as raw C++ aren't visible, since jank
    can't convert them.
  - `ret` is a keyword type or `:void`.
  - It becomes the private jank function `Name-method` (`Vec2-scaled`), which
    the C++ method calls, so `(.scaled v 2.0)` works from jank and C++.
  - Its body can't use the struct's own type, since it's defined together with
    the struct.

Default, `:const` and `:var` values are numbers, booleans, strings or nil.

The var `Name` keeps the struct's description in its metadata, under
`:jankifier/struct`, which is how other macros resolve `Name` to its C++ name.

## defcstructs

```clojure
(defcstructs [[Health [[:hp :i32]
                       (fn dead :bool [] (<= hp 0))]]
              [Mana [[:mp :i32] [:max-mp :i32]]]])

(def specs '[[Armor [[:defense :i32]]]])
(defcstructs specs)
```

Defines several structs, as `defcstruct` does, from a vector of
`[Name & declaration]`, or from a symbol naming a var which holds one, so
structs can be described as plain data.

## defcfn

```clojure
(defcfn name ret doc? [[arg type] ...] body...)
```

Defines a C++ function in the C++ namespace of the jank namespace, whose body
is jank:

```clojure
(defcfn move :void
  "Moves p by v."
  [[p [:& Vec2]]
   [v [:& [:const Vec2]]]]
  (cpp/= (.-x p) (+ (.-x p) (.-x v)))
  (cpp/= (.-y p) (+ (.-y p) (.-y v))))
```

- The C++ function is `my::app::move(Vec2 &p, Vec2 const &v)`. It converts
  its arguments and calls the private jank function `move*`, then converts the
  result back to `ret`, a keyword type or `:void`.
- `(move p v)` calls it from jank, and `(cpp-fn move)` (or
  `cpp/my.app.move`) is the C++ function, e.g. for a C++ API which takes a
  callback.
- The var `move` keeps the function's description in its metadata, under
  `:jankifier/fn`.

## cpp-type, cpp-cast and cpp-fn

jank's C++ interop names things by their C++ names (`cpp/my.app.Vec2`, or
`#cpp (flecs.component my.app.Vec2)` for a template). These macros take the
jank names and the types above instead, so structs can be named as in jank.

```clojure
;; flecs::system_builder<Position, Velocity const>(world, "Move").each(move)
(-> ((cpp-type (flecs.system_builder Position [:const Velocity])) w-ptr "Move")
    (.each (cpp-fn move)))

;; static_cast<Position *>(ecs_get_mut_id(world, entity, id))
(->> (cpp/ecs_get_mut_id w-ptr (.id bob) position-comp)
     (cpp-cast [:* Position])
     cpp/*)
```

- `(cpp-type t)` is the C++ type `t` as a `#cpp` value. Call it to construct
  one. Besides the types above, `t` can be a template instantiation
  `(template arg ...)`, whose template is a C++ name and whose arguments are
  types or integers, e.g. `(std.array Vec2 4)`.
- `(cpp-cast t x)` is `(cpp/cast t x)` with `t` written as for `cpp-type`.
  It exists because jank doesn't expand macros where it expects a type as an
  argument, so `(cpp/cast (cpp-type t) x)` can't work. It takes its value last,
  so it fits `->>`.
- `(cpp-fn name)` is the C++ function a `defcfn` defined.
- `jankifier.core/dsl-form` is the function which turns types into jank's C++
  DSL syntax, e.g. `[:* [:const Vec2]]` into `(:* (:const my.app.Vec2))`.

Calling a C++ member function template with explicit template arguments, like
`world.system<Position, Velocity const>("Move")`, isn't possible from jank
today. As above, construct what it returns instead.

## REPL support: jankifier.nrepl

jank's built-in nREPL server only has the core ops (`clone`, `describe`,
`eval`, `load-file`, `lookup` and `completions`), so CIDER can't complete
`alias/` prefixes, show docs or run tests. Requiring `jankifier.nrepl` in a
running REPL adds these ops, under their bare names and their `cider/` names,
which newer CIDER versions use:

| Op | What it does |
|---|---|
| `complete` | Completion, including `alias/` and `full.ns/` prefixes, namespace names and special forms like `cpp/raw`. |
| `info`, `eldoc` | Docs, arglists, and source locations (jank's own namespaces point at its installed sources). |
| `lookup` | Like jank's, but also for qualified symbols. |
| `test`, `test-var-query`, `test-all`, `retest` | Run `clojure.test` tests, with fixtures, fail-fast, selectors, test output, and per-namespace and per-var times. `test-var-query` is what Calva uses. |
| `test-stacktrace` | The error of a failing test, with jank's stack frames. |

They're added to `describe` too.

It also makes `eval` and `load-file` send their final `done` in a message of
its own, as Clojure's nREPL does. jank's server sends it together with
`eval-error`, and CIDER 2.1 then fails while handling the error (in
`nrepl--mark-id-completed`, run from another buffer), so an evaluation which
throws never finishes: its progress spinner stays, one more for every failing
evaluation.

It's a development tool, which uses jank's
internal `jank.nrepl.server.*` namespaces, so only require it in a REPL, never
from code which ends up in a compiled program.

### With CIDER

CIDER reads the server's ops once, when it connects, so the plugin has to be
loaded right after connecting, and the ops read again. This hook does both,
for jank servers only:

```elisp
(defun my/jank-load-cider-ops ()
  (when (nrepl-dict-get nrepl-versions "jank")
    (let ((resp (cider-nrepl-sync-request:eval "(require 'jankifier.nrepl)")))
      (if (nrepl-dict-get resp "err")
          (message "jankifier.nrepl not loaded: %s" (nrepl-dict-get resp "err"))
        (nrepl--init-capabilities (current-buffer))))))
(add-hook 'cider-connected-hook #'my/jank-load-cider-ops)
```

jankifier has to be on the REPL's module path. Tested with CIDER 2.1:
completion, docs and source locations (what `M-.` uses), eldoc, and running a
namespace's tests (`C-c C-t n`) with the test report.

Recent `clojure-mode` versions (5.24 was tested) have a `jank-mode` for `.jank`
files, which CIDER works in.

### Other clients

Calva uses the same cider-nrepl ops, but it's untested: like CIDER, it reads
the ops when it connects, so `(require 'jankifier.nrepl)` has to run before
that, or Calva has to reconnect after it.

## clj-kondo

The jar ships hooks for `defcstruct`, `defcstructs`, `defcfn`, `cpp-type`,
`cpp-cast` and `cpp-fn` under clj-kondo's convention,
`resources/clj-kondo.exports/io.github.pfeodrippe/jankifier/`. Import them into
your project (which needs a `.clj-kondo` directory) with clj-kondo's usual
command, pointing it at the jar or at jankifier's `resources` directory:

```sh
# From Clojars, through your classpath.
clj-kondo --lint "$(lein classpath)" --dependencies --copy-configs --skip-lint

# From a git submodule, whose resources aren't on your classpath.
clj-kondo --lint lib/jankifier/resources --dependencies --copy-configs --skip-lint
```

Either copies them to `.clj-kondo/imports/io.github.pfeodrippe/jankifier/`,
where clj-kondo loads them from.

clj-kondo doesn't lint `.jank` files on its own, so give it the language:

```sh
clj-kondo --lang clj --filename src/my/app.jank --lint - < src/my/app.jank
```

With the hooks, clj-kondo knows what the macros define and which locals their
bodies see, so it reports e.g. unknown struct types, a struct-typed field used
in a method, unused arguments, typos, and calling a struct's macro with the
wrong number of arguments.

Not covered:

- `(defcstructs some-var)`: clj-kondo can't evaluate the var, so those
  structs show as unresolved.
- In `cpp-type` and `cpp-cast`, a bare C++ type without a dot, like `int`, is
  reported as unresolved. Use keyword types (`:i32`) there.
- jank-wide things which aren't about jankifier: `cpp/...` forms are an
  unresolved namespace, `(:include ...)` is an unknown ns option, and jank's
  `format` uses `{}` placeholders rather than `%`.

## Developing jankifier

```
src/jankifier/core.jank       the macros
src/jankifier/cpp.jank        C++ source helpers
src/jankifier/nrepl.jank      the nREPL plugin
test/jankifier/*_test.jank    tests
resources/clj-kondo.exports/  the exported clj-kondo hooks
.clj-kondo/config.edn         points at them, to lint jankifier itself
```

Run the tests with:

```sh
DEVELOPER_DIR=/Library/Developer/CommandLineTools lein test
```

The `jankifier.nrepl` tests run its ops directly, without a server. They build
a namespace with a passing, a failing and an erroring test at runtime, so
`lein test` doesn't run those.

`lein test` overwrites `.nrepl-port` with a port nothing listens on. If a REPL
is connected through it, write the REPL's port back afterwards.

## Limitations

- The C++ is generated into `cpp/raw` forms, so it works in AOT compiled
  programs, but, as with any `cpp/raw`, a struct or function can only be used
  by later top level forms, and can't be redefined in a running process.
- A macro error ends up as a C++ compile error about generated code.
- `defcfn` and method results are keyword types or `:void`, not pointers or
  structs.
- Pointers and references must be to a struct or a named C++ type, not to a
  keyword type.
- Calls between C++ and jank, and structs as maps, use jank runtime internals
  (`find_var`, `convert`, `opaque_box`, `persistent_array_map`), which may change between jank releases.
- jank issues found while building this, which jankifier works around, are
  listed in [todo.md](todo.md).
