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

---

## 4. Practical `jank2lean` Patterns & Gotchas

Lessons learned directly while proving `raft` and `db`:

- **Zero `.lean` files:** Write everything in `.jank`. Register new proof suites in `tools/manifest.txt` and `tools/shards.json` (and `tools/expected-status.txt` only for `@eval` outputs).
- **Zero `l/defmodel` over jank code:** Only stub thin C++/POSIX FFI boundaries with `l/defcpp-model`. Always translate real jank functions via `l/defschema`.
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

- [RAFT_COMPARISON.md](RAFT_COMPARISON.md) — Cross-implementation audit comparing `jankifier` (`raft/` + `db/`) against `etcd-io/raft`, `hashicorp/raft`, `tikv/raft-rs`, `databendlabs/openraft`, and `baidu/braft` (unintentional seam bugs vs. deliberate production tradeoffs).
- [PROVED_PERFORMANCE.md](PROVED_PERFORMANCE.md) — Catalog of proved worst-case space, WAL, RTT, and Bloom-filter bounds over real `.jank` code plus an evaluation of where lower-level modelling (`d2_raft_certs`, `llvm_validation_run`, `mem_safety_run`, `isa_full_run`) is and isn't needed.
