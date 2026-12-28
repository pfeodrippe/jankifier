# PROOFS.md — Engineering Guide to Proving Real Code in `jankifier`

A living technical handbook for writing Lean 4 proofs over real jank programs (`jank2lean`), informed by what our proofs and deterministic simulators actually caught. Keep this concise and update it whenever we close a seam or discover a new failure class.

---

## 1. The Core Verification Loop

Never treat proofs and simulation as separate worlds:

1. **Simulate under heavy chaos** (`raft-simulator`, `db-simulator`, live multi-process chaos) with small limits, asymmetric partitions, power losses, and multi-hour virtual runs.
2. **Surface a real failure or unproved seam** (deadlock, data loss, resource leak, stale state).
3. **Write a general, universally quantified theorem** over the real jank functions — for *all* states, terms, logs, worlds, and limits, never pinned to one seed or concrete value.
4. **Falsify with `l/defmutant` (`:noticed-by [...]`)** — mutate the function back to the buggy code and verify Lean rejects it (`:caught`). A theorem that still passes on buggy code is vacuous or missing a seam.
5. **Fix the code, prove with standard axioms only** (`propext`, `Classical.choice`, `Quot.sound`), and re-verify the failing seed + full chaos sweep.

---

## 2. What to Prove (and What Matters Most)

Prioritize invariants whose violation causes silent corruption, data loss, security holes, or permanent deadlocks:

- **End-to-end safety properties:** Election safety, Log Matching, Leader Completeness, State Machine Safety, strict serializability (including read-only transactions), crash-recovery durability.
- **Boundary & seam invariants (where real bugs hide):**
  - *Cross-layer assumptions:* e.g. Raft's learner promotion checks log `match-index`, while `db` *also* needs the learner's copied database rows (`db.requests/peer-has-rows?`). Neither layer's isolated proof catches a missing cross-layer gate until you state the seam invariant.
  - *Dynamic membership & liveness guards:* e.g. `raft.protocol/pre-vote-grant-condition?` rejecting joining nodes with `:peers []` (deadlocked cluster after faults healed, caught by seed `258`).
  - *Resource & connection lifecycles:* e.g. `SSL_CTX` leak on partial TLS init failure (`raft.proof.links`), stale TCP link reuse after client timeout (`db.client/ask-once!`), client redirect livelock (`db.client/turn-to!`).
  - *Read-confirmation sequence isolation:* e.g. `db.requests/begin!` / `check-leader!` + `raft.rpc/add-read-ack` rejecting acks from earlier `:seq` rounds.
  - *Defensive numeric bounds:* clamping injected limits (`copy-part-size`, `kept-entries`, `most-kept`) so small test/prod configs cannot break arithmetic invariants.

---

## 3. Architecture for Provable + DST-Ready Code

The exact same design makes code both formally provable and fast to deterministically simulate:

- **Explicit typed I/O boundaries (`defcprotocol` + `defcstruct`), zero `with-redefs`:** Pass `Disk`, `DbDisk`, `Links`, `Observer`, `PeerWire`, clock, and limits explicitly in opts/records. Production binds POSIX/OpenSSL structs; simulators inject deterministic in-memory C++ `SimFs`/`SimLinks` structs; proofs model the protocol via `l/model-cprotocols!`.
- **Keep pure decision functions crisp and separate from I/O wrappers:** Functions like `pre-vote-grant-condition?`, `peer-has-rows?`, `has-all-rows?`, `next-address`, `add-read-ack`, and `with-part!` are trivial to prove universally and reuse directly inside imperative wrappers.
- **Resolve limits once at construction:** Avoid reading dynamic/env globals inside hot loops; store validated limits as struct/map fields so proofs quantify universally over arbitrary valid limits.

### 3.1 Model Refinement Obligations & Coverage Scope

Multi-node distributed cluster theorems (`raft.proof.{crash,servers,entries,logmatch,commit,client,membership,node,system,reads}-safety`) are proved over the real `raft.core`, `raft.protocol`, `raft.ops`, `raft.cluster`, `raft.sm`, and `raft.server` code — **including real translated `raft.server/{reset-deadline!,room,owes-answer?,answer-ms,note-asked!,note-answer!}`** — conditional on **ONLY 2 genuine I/O boundary `l/defmodel`s in `raft.proof.world`** (plus `l/model-cprotocols!` handle dispatch models for `Disk`, `Links`, `PeerWire`, and `Observer`), and **0 `l/defmodel`s in `db/`**. Both remaining `l/defmodel`s are formally refined directly against the real translated implementation:

| Abstract `l/defmodel` (`raft.proof.world`) | What It Abstracts | Formal Refinement + Un-Mocked Real Code Proved In |
| --- | --- | --- |
| `raft.server/persist!` → `persist-model` | Logs persisted `RaftState` snapshot onto abstract world disk | **`raft.proof.world-refinement`** (`real-persist-refines-world-persist`, `real-persist-then-send-refines-world-durable-order` + caught mutant `persist-skips-restarted`) + `raft.proof.disk` (`a-node-that-starts-has-what-it-saved` over real `raft.storage` + `raft.durable` + `raft.bin`) |
| `raft.server/send!` → `send-model` | Logs sent messages onto abstract world network (normalizes `:round` to `default-round`) | **`raft.proof.world-refinement`** (`real-memory-send-refines-world-send`, `real-wire-send-roundtrips-to-world-message` + caught mutants `send-skips-transport`, `memory-send-ignores-partition`) + `raft.proof.cut-off` & `raft.proof.limited-sends` (CheckQuorum `:round` tagging) + `raft.proof.peer-links` |

**Static reachability vs. behavioral completeness:** `raft/` enforces a `100.0%` Lean function-coverage gate (every reachable production function reached by proved theorems). That guarantees zero dead/unproved functions, **not** automatically that every timing or operational property is formalized — behavioral completeness relies on paired `l/defmutant` non-vacuity checks and live chaos testing. (The previously disclosed `:expect :missed` mutant `a-node-that-connects-as-a-client` in [full_coverage_cli_safety.jank](raft/proofs/raft/proof/full_coverage_cli_safety.jank) was closed in Phase J.3 by `fcc-real-cli-run-node-nonblocking-peer-dial` and is now `:caught`, leaving **0 missed mutants** across all of `raft`.)

### 3.2 End-to-End Refinement Playbook (`jank` → I/O → C++ → IR/ISA)

Follow this five-step checklist on every new module or system so no seam between high-level specs and executed bytes goes unproved:

1. **Minimize `l/defmodel` strictly to true I/O boundaries:** Never replace pure or in-memory jank logic (`reset-deadline!`, `room`, `note-asked!`, `note-answer!`, timers, state machines) with `l/defmodel` — translate the real `defn` directly with `l/defschema`. Only abstract the side-effecting I/O leaf (disk write, socket send).
2. **Prove forward simulation + non-interference (framing) for every `l/defmodel`:** For each remaining abstract I/O model, write a refinement suite (like `raft.proof.world-refinement`) with **zero `l/defmodel`s** proving that:
   - *Simulation:* running the real stack (`server/persist!` → `storage/save!` → `bin/encode-frame` → `durable`, or `server/send!` → `transport/send!` → `bin/encode-frame`/`decode-frame`) produces concrete bytes/queues whose decoded state matches the abstract model's event/state.
   - *Framing (non-interference):* concrete storage writes leave in-memory server state and network queues untouched, and concrete sends leave disk and server state untouched.
   - *Composition:* executing `persist!` then `send!` preserves the abstract durability ordering (`durable-from?`) on the real stack.
3. **Extract C++ bounds/arithmetic & state-machine logic into pure `struct` methods for mechanical `libclang` translation:** Never leave signed/unsigned arithmetic, `errno` classifiers, or buffer bounds inline inside unproved `extern "C"` glue. Put them in pure C++ `struct`s inside `cpp/raw` (called directly by the `extern "C"` wrapper — e.g. `raft_cpp::{SliceBounds,TcpTimeout,DiskSpaceGuard,Lz4Bounds,TlsResultClassifier,TcpIoClassifier,PosixWriteClassifier,Crc32ByteStep}` and `db_cpp::{ReadPartBounds,PreadStep}`), translate them mechanically via `jank2lean`'s `libclang` bridge (supporting bounded `for` loops and exact 64-bit wrapping/bitwise semantics), and prove universally ($\forall$) that they refine the pure mathematical/jank spec with zero overflow/wraparound — including `jank::runtime` persistent collection kernels (`raft.proof.runtime-collections-refinement`).
4. **Certify hot compiled kernels down through IR, LLVM, and ISA + differential trace checking:**
   - Attach automated Deep-IR certificates (`jank2lean.d2-cert/def-auto-d2-cert`) from live jank Analyzer IR covering both scalar and non-scalar maps/vectors/folds/atoms (`raft.proof.d2-raft-certs`, `db.proof.lower-refinement`).
   - Validate `clang -O2` LLVM IR and live Mach-O/ELF ARM64/x86-64 machine-code bytes for critical bit-level kernels (`tools/verify-live-binary-ingest.sh`, `llvm_validation_test`, `binary_ingest_test`, `isa_full_test`).
   - Run automated Lean-vs-compiled-jank differential trace checks (`raft.proof.diff-conformance-test`, `db.proof.diff-trace-run`) so any silent semantic divergence between live compiled execution and the Lean model fails CI immediately.
5. **Gate every single layer with `l/defmutant` + formal OS/hardware fault models:** Inject bugs directly into the real production jank/C++ code at *every* refinement boundary (skipping `core/restarted`, ignoring partitions, removing an overflow guard, loosening a bound) and assert Lean rejects the proof (`:caught` / `:error`). Formalize adversarial POSIX/NVMe crash-reordering and Linux kernel TCP buffer/timeout mechanics directly in isolated shards (`raft.proof.posix-nvme-faults`, `raft.proof.kernel-tcp-faults`), and pair the full refinement stack with multi-hour full-VM **Determinismo HVF** chaos campaigns to cross-validate against the real Linux kernel and hardware floor.

### 3.3 Built-In OS / POSIX Fault Proofs (`jank2lean.posix`)

For standalone projects or subsystems calling POSIX syscalls directly (either in jank via `cpp/fsync`, `cpp/close`, `cpp/rename`, etc., or in `cpp/raw` free C/C++ functions translated automatically by `libclang`), require `[jank2lean.posix :as os]` — **no per-project `l/defcpp-model` and no `l/deref-in` needed**:

- **Zero-ceremony fault-aware `:world`:** Quantifying `[[w :world] ...]` universally covers every adversarial combination of `-errno` failures, partial writes, power loss + unsynced file/directory reverts (`os/crash`), multi-host isolation (`os/with-host`, `os/crash-host`), adversarial network drops/dups/reordering (`os/in-flight`), and `CLOCK_MONOTONIC` stalls vs. `CLOCK_REALTIME` backward NTP jumps (`os/mono-ns`, `os/wall-ns`). Loaded lazily (0 ms overhead for pure proofs).
- **Layer 1 — 1-line automatic proofs (`os/posix-auto`):** For straight-line POSIX chains (atomic temp+write+fsync+rename+dir-fsync, append-only WAL writes + fsync, monotonic clocks), use `{:proof [(os/posix-auto my/fn!)]}`. It symbolically walks the function's live AST (including mutated bodies under `l/defmutant`) using kernel-proved `∀ p` `posix-*-elim` lemmas in `O(N)` linear branches with standard Lean axioms only.
- **Layer 2 — Composable manual steppers (`os/step-*`):** For custom loops, retries, or multi-file protocols, compose `os/step-open-trunc!`, `os/step-open-append!`, `os/step-open-dir!`, `os/step-write!`, `os/step-write-append!`, `os/step-fsync!`, `os/step-fsync-append!`, `os/step-fsync-dir!`, `os/step-rename!`, `os/step-close!`, and `os/step-errno!`.
- **Arbitrary interleavings & orders:** Prove a 1-step postcondition lemma with 1-line `(os/posix-auto ...)` (e.g. `save-config-cpp-step`) and lift it via `l/induction` over `∀ events [:vec Event]` (`cpp-arbitrary-save-and-crash-sequence-safe` in `jank2lean/test/posix_faults_test.jank`). Always pair positive proofs with `l/defmutant` (`:caught`) or constructive bug witnesses. See [examples/misc](examples/misc/proofs/misc/proof/core.jank) and [posix_faults_test.jank](jank2lean/test/posix_faults_test.jank) for runnable templates.

---

## 4. Practical `jank2lean` Patterns & Gotchas

Lessons learned directly while proving `raft` and `db`:

- **Zero `.lean` files:** Write everything in `.jank`. Register new proof suites in `tools/manifest.txt` and `tools/shards.json` (`@check ns` / `@test ns`), and write runtime tests in `test/` using standard `clojure.test` (`lein test`).
- **Minimal, explicit `l/defmodel` boundary (and refinement obligations):** Never stub core consensus/storage logic. Only stub thin C++/POSIX FFI boundaries with `l/defcpp-model` and protocol-dispatch / abstract-world I/O boundaries with `l/defmodel` (see **§3.1 Model Refinement Obligations** below). Always translate real jank functions via `l/defschema`.
- **Protocol handles in Lean:** Use `(l/model-cprotocols! Handle [Proto] [Impl1 Impl2 ...])`. Single-unit-impl handles dispatch directly; multi-impl handles generate a Lean inductive (`l/cases` over constructors).
- **Avoid `(or opt fallback)` inside specs/theorems:** Inside `l/defspec`/`l/defprop`/proofs, `or` parses as Lean `Prop` `Or`, not `Option.getD`. Put `(defn opts-disk [opts] (or (:raft.io/disk opts) durable/os-disk))` in production jank with `l/defschema` so `jank2lean` emits `Option.getD` cleanly.
- **Prove general `opts` lemmas, specialize 1-arity in 1 line:** Prove `opening-with-opts` for any `Opts` struct; the default-opts theorem follows by definitional equality (`{}` = `default`).
- **Case-split imperative calls with `l/returns?`:** To prove post-conditions of a wrapper like `ask-once!` or `write-part!` without unfolding deep inner loops, split on `(l/if [ok (l/returns? w (inner ...))] [(l/obtain [v after-it is _] := (l/returned ok)) ...] [(l/obtain [thrown after-it is] := (l/threw ok)) ...])`.
- **Bounded recursion & loops:** Use `(l/defrecursion-fuel fn-name expr)` for recursive `defn`s with `recur` or self-calls; use `{:effects #{:partial :throw :uncaught :try}}` when proving partial-correctness post-conditions ("if it returns `v`, then `P` holds").
- **Division / integer lemmas:** Import Lean lemmas directly via `(l/deflean quot-nonneg "Int.tdiv_nonneg")` instead of hand-proving arithmetic facts.
- **Atom heap updates:** After `(reset! atom-ref val)`, `l/simp` followed by `l/grind` closes `List.set`/`getElem?` goals cleanly. Remember `(l/in-world? w atom-ref)` when proving a `reset!`/`swap!` wrote a non-default value into a heap-allocated atom (so `List.set` is in bounds).
- **`Option` narrowing & `JankVal` unwrapping:** `jank2lean` narrows `[:maybe T]` inside `if (some? x)` / `if-let` (prefer `(if (some? x) ... nil)` over `when-let` when building struct fields); to unwrap a `JankVal` field into a typed value like `:i64`, pass it to a typed helper with `l/defschema` so `ir-value->lean` emits the structural `JankVal` match automatically.
- **Never shadow Lean constructors:** Avoid local hypothesis names like `none` or `some` in proofs that also reference `Option.none`/`Option.some` (`no-file`, `closed`, etc. avoid subtle clashes).
- **Avoid `"unsupported"` inside `ex-info` error strings:** `jank2lean`'s diagnostic classifier maps any Lean error message containing the substring `"unsupported"` to `:unsupported`, which prevents `l/defmutant` from classifying a failing proof goal as `:caught` if that `ex-info` literal appears in the goal. Prefer `"unknown format version"` over `"unsupported format version"`.
- **Map lookups returning `[:maybe T]`:** When a function returns `[:maybe V]` from a typed `[:map K V]` (where `V` is not `[:maybe ...]`), check `(contains? m k)` before `(get m k)` so `jank2lean` wraps the result cleanly in `Option.some` / `Option.none`.
- **Never name a proved `defn` `add`:** `(add a b)` is translated as Lean `+` (`HAdd`); name insert/append helpers `put`, `insert`, or `add-item` instead (caught when adding `db.bloom/put`).
- **Avoid unnecessary `:i64` range guards when instantiating with struct fields:** Bare scalar `:i64` parameters in `defthm`/`deflemma`/`defprop` emit `-2^63 <= x <= 2^63-1`, whereas `:i64` fields inside a `defstruct-model` (e.g. `(:id run)`) translate as unbounded Lean `Int`. Quantify struct-indexed invariants directly over the struct (`[run Run]`) or expose a raw helper taking `[:pair :i64 :bool]` so downstream callers never need spurious range obligations.
- **REPL-first iteration:** Use `lein prove path/to/file.jank '@check ns.name'` (or `lein repl` + `l/explain`) to iterate in seconds; run `../jank2lean/tools/prove-all.sh --jobs 6` to verify full-suite green (`unexpected=0`) and coverage gates.

---

## 5. Real Bugs Caught & Turned into Proofs

| Bug | Found By | Fix | General Proof + Mutant |
| --- | --- | --- | --- |
| `SSL_CTX` leak when `client-ctx` fails after `server-ctx` succeeds | Lean (`raft.proof.links`) | Free `server-ctx` before throwing in `raft.links/certificates!` | `certificates-that-cant-be-used-leave-nothing` |
| Joining node (`:peers []`) permanently rejects PreVotes → cluster deadlock | DST (`raft` seed `258`) | Remove membership check in `raft.protocol/pre-vote-grant-condition?` (Ongaro §4.2.3/§9.6) | `raft-prevote-joining-node-grants` + `prevote-deadlocks-joining-nodes` |
| Learner promoted before `db.copy` finishes + old nodes removed → total data loss | 1h DST (`db` seed `1007`) | Report `has-rows-up-to`; gate `add-node!`, `remove-node!`, `hand-over!` on `peer-has-rows?` / `has-all-rows?` | `db.proof.requests` (promotion/removal row-preservation theorems + mutants) |
| Client `turn-to!` livelock on stale off-list leader hint (`A → dead → A`) | Code audit during `db` seed `1007` | Round-robin cursor in `db.client/next-address` & `turn-to!` | `db.proof.client` (`next-address-breaks-stale-and-self-hints`, `turn-to-hangs-up-and-advances-cursor` + mutants) |
| PreVote term-gap deadlock (`R-D1`), stale PreVote (`R-D2`), removed leader never steps down (`R-D3`), live CheckQuorum commit rollback (`R-D7`), un-tagged CheckQuorum round (`R-D8`), removed-peer ReadIndex poison (`R-D5`/`DB-D9`), uncontacted transfer target (`R-D9A`), premature admin RPC `:ok` (`R-D4`), `:client-id 0` dedup bypass (`R-D6`) | Specular Lite TLA+ + code audit (`raft/.specular-lite/report.md`) | `step-up-from-pre-vote-reject`, `next-term == (inc current-term)`, `should-step-down-removed?`, `step-down-live`, CheckQuorum `:round` tagging, `member-acks`, `can-transfer-to?`, `wait-for-config!`, `start-put!` `>= 0` & `rid < 0` check | `raft.proof.{prod-features-safety,cut-off,limited-sends,ops-safety,prod-rpc-safety}` (universal theorems + caught mutants for all 9) |
| Volatile `has-rows-up-to` + latching `max` (`DB-D1`), compacted/unauthenticated `:node-addr` (`DB-D2`), HTTP boot seq reset (`DB-D3`), paginated watch splitting atomic versions (`DB-D4`), off-by-one watch retention (`DB-D5`), cross-source incremental backup SST reuse (`DB-D6`), `ttl=1` lease DOA (`DB-D7`), split-packet HTTP POST -> DELETE (`DB-D8b`), empty-merge orphan `.rows` leak (`DB-D11`) | Specular Lite TLA+ + code audit (`db/.specular-lite/report.md`) | Always-flushed `has-rows-up-to` + overwrite `record-applied!`, persisted `"a<id>"` rows + `node-addr-committed?`, `:http-boot` UUID prefix, `take-whole-versions`, `version-too-old?`, `backup.source` `:of` check, `grant/renew-expiry-for-tx`, `frame-http-body`, delete empty merged `.rows` | `db.proof.{requests,ergonomics,copying,merging}` (universal theorems + caught mutants for all 9) |
| Non-monotonic wall clock (`jank.runtime.current_time` = `CLOCK_REALTIME` on Linux libstdc++) used in `raft.server/default-clock` and `raft.transport/{record-backoff!,backoff-ready?}` | Determinismo HVF audit | Switch all consensus/backoff timers to monotonic `raft.tcp/now-ms` (`CLOCK_MONOTONIC`) | `raft.proof.refinement-safety` (`monotonic-clock-immune-to-wall-skew` + 3 caught mutants modeling independent wall & monotonic clocks) |
| Missing `TCP_USER_TIMEOUT` (RFC 5482) on TCP/TLS peer sockets — `SO_KEEPALIVE` never fires while `tx_queue > 0`, stalling clogged/grey-failed peer links for 36.5s+ until `SO_SNDBUF` fills (`TCPSpuriousRtxHostQueues`) | Determinismo HVF (`Run #4` branch `518`, 24 cluster-h) | Set `TCP_USER_TIMEOUT = 5000 ms` (Linux) / `TCP_RXT_CONNDROPTIME = 5 s` (macOS) in `raft_tcp_keep_alive` and `raft.tcp/bound-tx-timeout!` on `dial!`, `accept!`, and `connect!` | `raft.proof.refinement-safety` (`peer-sockets-bound-unacked-tx-timeout` + 3 caught mutants) |
| 64-bit integer overflows in C++ FFI glue: `uint64_t * uint64_t` wraparound in `raft_free_disk_bytes` (`raft.durable`) and unguarded `at + n` signed 64-bit `off_t` overflow in `db_read_part` (`db.disk`) | Lean C++ refinement audit (Phase H.3 `libclang` translation) | Extract & call overflow-checked `raft_cpp::DiskSpaceGuard::clamp_free_bytes` (`bavail > INT64_MAX / frsize`) and `db_cpp::ReadPartBounds::can_read` (`n <= INT64_MAX - at`) | `raft.proof.cpp-refinement` (`cpp-disk-space-guard-refines-spec` + mutant) and `db.proof.lower-refinement` (`cpp-read-part-bounds-refines-spec` + 2 mutants) |

---

## 5.1 Lessons from Specular Lite: Why 18 Bugs Slipped Past Earlier Proofs & DST

Across 100M+ TLC states and adversarial code audits (`raft/.specular-lite/report.md` and `db/.specular-lite/report.md`), **0 core Raft or DB/OCC safety violations** occurred—every one of the 18 bugs fell into **five recurring specification blind spots** to actively guard against when writing future theorems:

1. **Safety proofs do not catch liveness or availability stalls:** Proving `election-safety` and `state-machine-safety` never rejects a cluster that permanently stops electing leaders (`R-D1` PreVote term-gap deadlock, `R-D3` self-removed leader staying leader forever, `R-D5`/`DB-D9` removed peer poisoning in-flight ReadIndex). *Rule:* Pair every safety theorem with a concrete liveness/progress or post-transition availability theorem (`removed-leader-must-step-down`, `prevote-reject-higher-term-steps-up`, `confirm-read-index-ignores-removed-peer-ack`).
2. **Outer wrappers quietly bypass already-proved inner invariants:** `raft.core` already deduplicated `:client-id 0` and waited for commits, yet outer `raft.rpc` bypassed both (`R-D4` immediate `:ok` on admin RPCs, `R-D6` `(pos? cid)` skipping `0`); `raft.server/step-aside!` reused cold-restart `core/restarted` on a live server (`R-D7`); `db.backup/incremental-backup!` skipped `copy/with-files`'s `:of` check (`DB-D6`); `db.client/put-leased!` anchored expiry to `(:version tx)` instead of commit version `(inc (:version tx))` (`DB-D7`). *Rule:* Whenever adding a client, RPC, HTTP, or CLI wrapper around a proved core, prove the wrapper's contract end-to-end—never assume the inner theorem protects the outer caller.
3. **Volatile vs. durable state mismatches hide across crashes and log compaction:** Storing peer addresses only in Raft log entries + RAM (`DB-D2`), reporting in-memory `applied` instead of durable `flushed` (`DB-D1`), or resetting an in-memory HTTP counter to `0` on restart (`DB-D3`) all look valid in single-boot runs and only fail after compaction, restart, or `db.copy`. *Rule:* State durability invariants explicitly as *"every state relied on after reboot or copy is backed by a persisted engine/WAL record, never volatile RAM alone."*
4. **Pointwise happy-path specs miss relational continuation and boundary invariants:** Proving each page of `watch/changes-since` contains valid events missed that resuming from `:next-version` dropped sibling keys of a split multi-key transaction (`DB-D4`), and missed that `(< from-version (dec oldest))` disagreed by 1 with `rows/deleted-by?` (`DB-D5`); proving `kv-route-kind` on complete HTTP strings missed TCP chunking (`DB-D8b`). *Rule:* Prove **relational** properties across calls (`a ∈ page ∧ b ∈ ordered ∧ ver(b) ≤ ver(a) ⇒ b ∈ page`), tie retention checks directly to the exact GC predicate (`rows/deleted-by?`), and model incomplete/partial wire frames.
5. **Simulator drivers have coverage blind spots that adversarial TLA+ model checking exposes:** Our 108-hour DST ran high-churn traffic, yet never synthesized a bare empty-log leadership transfer (`R-D9A`), a multi-window delayed CheckQuorum reply (`R-D8`), a split-TCP HTTP POST (`DB-D8b`), or an empty-merge compaction (`DB-D11`). *Rule:* Combine Lean proofs (universal over all inputs), DST (long multi-hour chaos with real C++/POSIX/disk code), and TLA+/TLC + adversarial code audits (exhaustive corner-case interleavings & protocol-edge seams).
6. **Negative-only safety guards do not catch a silently broken persisted reader:** `db.backup/read-saved-source` accidentally looked up `(:value dec)` instead of `(:val dec)` on `raft.bin/decode-frame`, returning `nil` on every call. Our `DB-D6` safety theorem (`saved-of = nil ∨ saved-of ≠ of ⇒ existing-run-bytes = {}`) passed vacuously because `nil` always takes the safe reject path (silently breaking incremental SST reuse, caught by `run-phase-c-verify.sh`). *Rule:* Never prove only the reject-on-`nil` safety half of a persisted guard — always also prove the **positive encode→decode round-trip** (`read(write(x)) = some x`) with a mutant on the reader key!
7. **Single-clock FFI mocks hide `CLOCK_REALTIME` vs `CLOCK_MONOTONIC` timer bugs:** Mocking `jank.runtime.current_time` as a single monotonic atom hid that `std::chrono::high_resolution_clock` is `CLOCK_REALTIME` on Linux libstdc++, leaving `raft.server/default-clock` and `raft.transport/{record-backoff!,backoff-ready?}` vulnerable to backward NTP / `clock_skew` jumps freezing elections and peer reconnects. *Rule:* Model wall-clock (`jank.runtime.current_time`) and monotonic-clock (`raft_tcp_now_ms`) as **independent** OS clocks where wall time can jump arbitrarily backward, and prove consensus/backoff timers depend solely on the monotonic clock (with `l/defmutant`s reverting to wall time).
8. **Userspace send-queue timeouts do not bound kernel `SO_SNDBUF` / `tx_queue` stalls (`SO_KEEPALIVE` ≠ `TCP_USER_TIMEOUT`):** Proving `raft.tcp/link-stalled?` over userspace `:out` left kernel `tx_queue` unbounded on Linux because `SO_KEEPALIVE` only fires on idle sockets (`tx_queue == 0`). Under a jammed/clogged peer link (`TCPSpuriousRtxHostQueues`), `send()` succeeded into kernel `SO_SNDBUF` (200 KB) and stalled elections for 36.5s after faults cleared (Determinismo Run `#4` branch `518`). *Rule:* Always pair `SO_KEEPALIVE` with `TCP_USER_TIMEOUT` (Linux) / `TCP_RXT_CONNDROPTIME` (macOS) via a proved jank wrapper (`bound-tx-timeout!`) on every dialed/accepted socket, with `l/defmutant`s catching omission.

---

## 6. Open Seams & Future Proof Targets

Update this list as seams move from "tested only" to "proved":

- [x] `db.client/ask-once!`, `ask-after!`, `hang-up!`, `next-address`, `turn-to!`, `request-timeout-ms`, `retry-backoff-ms`, `retryable-error?`, `told!`, `moved?`/`same-node?` (`db.proof.client`: 9 theorems, 8 mutants)
- [x] `db.requests/begin!`, `check-leader!` + `raft.rpc/send-read-check!` universal peer broadcast, `raft.rpc/add-read-ack` `:seq` isolation, `add-node!`/`remove-node!` row-preservation gates (`db.proof.requests`: 6 theorems, 8 mutants)
- [x] `db.copy/reply-for-copy?`, `with-reply!`, `new-dir!`, `copy-all!` (`db.proof.copying`: 11 theorems, 9 mutants)
- [x] `db.backup/restore-guards!` & `prepare-restore!` orchestration seam (`db.proof.restoring`: 4 theorems, 6 mutants)
- [x] C++ POSIX/OpenSSL wrapper safety net: ASan+UBSan live chaos (`tools/build-asan.sh`, `raft-asan` + `db-asan`) and differential tests (`db/tools/run-cpp-diff-tests.sh`)
- [x] Partial-synchrony GST bounded-time liveness (`raft.proof.partial-synchrony-liveness`: PreVote quorum, Vote quorum → leader election from arbitrary state, strictly decreasing backfill gap + 3 mutants)

---

## 7. Related Technical Analyses

- [docs/raft-comparison.md](docs/raft-comparison.md) — Cross-implementation audit comparing `jankifier` (`raft/` + `db/`) against `etcd-io/raft`, `hashicorp/raft`, `tikv/raft-rs`, `databendlabs/openraft`, and `baidu/braft` (unintentional seam bugs vs. deliberate production tradeoffs).
- [docs/proved-performance.md](docs/proved-performance.md) — Catalog of proved worst-case space, WAL, RTT, and Bloom-filter bounds over real `.jank` code plus an evaluation of where lower-level modelling (`d2_raft_certs`, `llvm_validation_test`, `mem_safety_test`, `isa_full_test`) is and isn't needed.
