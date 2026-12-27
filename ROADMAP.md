# ROADMAP.md — Production Hardening, Performance & Ergonomics (`raft` & `db`)

A living engineering roadmap for `raft` and `db`. Every item follows the same discipline as [PROOFS.md](PROOFS.md): **explicit typed I/O (`defcprotocol`), universal Lean 4 proofs + `l/defmutant` non-vacuity checks, deterministic chaos verification (`raft-simulator` / `db-simulator`), and live OS chaos verification.**

---

## Phase A — Remaining Proof Seams & C++ Safety Net

- [x] **Close `db.requests/check-leader!` seam:** Proved universally across arbitrary peer lists in `db.proof.requests` (`check-leader-is-noop-without-matching-waiter`, `check-leader-advances-seq-and-broadcasts` + 3 mutants `check-leader-skips-seq-bump`, `check-leader-sends-without-waiters`, `send-read-check-includes-self`).
- [x] **Close `db.backup/restore!` seam:** Proved `backup/restore-guards!` and `backup/prepare-restore!` in `db.proof.restoring` (`restore-guards-refuse-existing-node-and-unfinished-backup`, `prepare-restore-initializes-raft-strictly-after-backup` + 4 mutants), bridging `db.proof.copying` → `db.proof.restoring`.
- [x] **Close `db.client/ask!` & `attempt!` seam:** Proved `ask-after!`, `request-timeout-ms`, `retry-backoff-ms`, `retryable-error?`, and `told!` in `db.proof.client` (9 theorems, 8 mutants).
- [x] **ASan/UBSan live chaos:** Built `tools/build-asan.sh` compiling AOT `raft/target/raft-asan` and `db/target/db-asan` with `-fsanitize=address,undefined` and passed both `raft/tools/raft-prod-chaos.sh` (36s, mTLS + SIGHUP + SIGKILL + torn WAL) and `db/tools/run-under-faults.sh 30 4` (3,961/3,961 Elle `{:valid? true}`, zero sanitizer findings).
- [x] **Differential C++ wrapper tests:** Added `db/tools/run-cpp-diff-tests.sh` (`db/tools/cpp_wrapper_diff_test.jank`) verifying `raft.durable`, `db.disk`, `raft.tcp`, and `raft.tls` against their `defcpp-model`s (binary NULs, multi-MiB partial writes, torn `cut-file!`, unwritable error paths, `EAGAIN` framing, EOF drain, mTLS `WANT_READ`/`WANT_WRITE`, rogue-CA rejection, `ZERO_RETURN` drain, cert reload).

---

## Phase B — Production Reliability & Zero-Downtime Operations

- [x] **Graceful `SIGTERM` leadership handoff:** Added `ops/pick-transfer-target`, `ops/graceful-handoff-step?`, `raft.cli/hand-off-before-stop!`, and `db.node/hand-off-before-stop!`; proved universally in `raft.proof.ops-safety` (+ 2 mutants) and `raft.proof.full-coverage-cli-safety`; verified live via `db/tools/run-phase-b-verify.sh` (**82 ms** leader failover vs 2000 ms election timeout).
- [x] **`db` HTTP observability:** Extended `raft.http-obs` (`render-http-response-with`, `poll-http-server-with!`, proved in `raft.proof.prod-ops-net-safety` + mutant) and wired `DB_HTTP_PORT` into `db.node` / `db.cli` exposing `/healthz`, `/readyz`, and `/metrics` (`db_applied_version`, `db_flushed_version`, `db_oldest_version`, `db_sst_files`, `db_copying`, `db_waiting_commits`, `db_disk_free_bytes`, `db_disk_low` + all `raft_*` gauges), verified live via `curl`.
- [x] **Client deadline & conflict-retry hardening (`db.client`):**
  - Capped `wait-for-reply!` timeout by remaining `:timeout` deadline (`request-timeout-ms`, `[1, 6000]` ms) instead of hardcoded `6000 ms`.
  - Added jittered exponential backoff (`retry-backoff-ms`, `[1, 250]` ms) and optional `:max-retries` cap in `transact!`.
  - Proved deadline-cap & backoff bounds universally in `db.proof.client` (`request-timeout-respects-deadline`, `retry-backoff-is-bounded` + mutants).
- [x] **Zero-restart dynamic membership:** Added dynamic peer-address registry (`raft.transport/peer-address`, `set-peer-address!`, proved in `raft.proof.full-coverage-stack-safety` + mutant), replicated `{:sys :node-addr}` log entries + `:app :node-addr` gossip in `db.requests` / `db.node` (`valid-node-addr?` proved in `db.proof.requests` + mutant), and `db add <id> <host:peer-port:client-port>` in `db.client` / `db.cli`; verified live adding node 4 to `[1 2 3 4]` with zero restarts of nodes 1–3.
- [x] **mTLS SAN / hostname verification:** Added OpenSSL `X509_VERIFY_PARAM_set1_host` / `X509_VERIFY_PARAM_set1_ip_asc` via `raft.tls/connect-verified!` & `verify-host-flag` (`RAFT_TLS_VERIFY_HOST=1` / `DB_TLS_VERIFY_HOST=1`, preserving optional CA-only mode); proved in `raft.proof.tls-links` (+ mutant) and verified live in `db/tools/run-cpp-diff-tests.sh` (matching SAN succeeds, wrong SAN on valid CA fails handshake with zero app bytes).
- [x] **Versioned wire, WAL & SST headers:** Added `:format 1` + `supported-format?` guards to `raft.storage` (`whole` / `read-back!`) and `db.engine` (`told` / `read-files!`) alongside `raft.bin` frame version `3`; proved universally in `raft.proof.bytes`, `raft.proof.disk`, and `db.proof.opening` (+ mutants).
- [x] **Disk-space guardrail:** Added `statvfs`-backed `raft.durable/os-free-bytes` & `has-disk-room?` and `db.requests/disk-full?` (`DB_MIN_FREE_BYTES`, default 64 MiB in `db.cli`), rejecting writes cleanly with `:disk-full` before `ENOSPC`; proved universally in `raft.proof.disk` & `db.proof.requests` (+ mutants) and verified live in `run-cpp-diff-tests.sh` & `run-phase-b-verify.sh`.

---

## Phase C — Storage Performance & Smarter Backups

- [x] **LRU block cache + per-SST Bloom filters (`db.bloom` / `db.engine`):** Built pure-jank 3-hash double-hashing per-SST Bloom filters (`db.bloom`) stored inside `db.engine`'s generational LRU `:blocks` cache atom (`warm-blooms!` + O(1) `may-contain-in?` short-circuit in `row-in-run!`). Proved zero false negatives universally in `db.proof.bloom` (5 theorems + 3 mutants) and end-to-end equivalence with uncached disk reads in `db.proof.reading` → `strictly-serializable` (all 27/27 `db` shards green, `unexpected=0`). Live benchmark (`db/tools/phase_c_bench.jank`): 1,000 absent lookups across 6 SSTs dropped from **470 ms → 133 ms (3.5x speedup)** loading only 6 blocks; 2,400 hot-cache reads took **119 ms** (~50 µs/read).
- [x] **Optional block, WAL & snapshot compression (`raft.lz4` / `db.file`):** Added native `liblz4` compression (`dlopen` of `liblz4.dylib`, zero linker-flag breakage) with 9-byte self-describing envelope (`LZ4!` magic, compression flag, original length, anti-expansion guard `should-compress?`, 64 MiB anti-zip-bomb guard `valid-uncompressed-len?`, legacy raw passthrough) for Raft frames and SST blocks (`block-bytes-compressed` / `read-block-compressed!`). Proved universally in `raft.proof.lz4-safety` (3 theorems + 3 mutants; full `raft` suite **563/563 = 100.0% coverage PASS**). Live benchmark: **12,401 B raw → 1,750 B LZ4 (14% of original size)**.
- [x] **Follower read routing (`db.client`):** Added `:read-from` (`:leader` / `:follower` / `:any`), `:stale-ok` bounded-staleness mode, dedicated `:read-link`, and automatic leader fallback on `:too-new`/error (`pick-read-address`, `ask-read-peer!`, `ask-read!`). Proved routing & single-node fallback in `db.proof.client` (+ mutant) and verified live on a 3-node cluster (`db/tools/run-phase-c-verify.sh`).
- [x] **Incremental backups & verification (`db.backup` / `db.cli`):** Added `incremental-backup!` (`backup-inc` CLI) seeding `db.copy`'s `:have` map from intact immutable `.rows` SSTs already on disk plus `verify-backup!` (`verify-backup` CLI) decoding and CRC32-verifying every block of every SST. Proved complete-run skip & partial-run resume in `db.proof.copying` (`incremental-backup-skips-complete-runs` + mutant) and verified live SST reuse + 1-byte corruption rejection (`db/tools/run-phase-c-verify.sh`).

---

## Phase D — Developer Ergonomics & App-Ready Primitives

- [x] **Bounded, paginated, key-only & reverse scans (`db.ranges` / `db.requests` / `db.client`):** Added `ranges/shape-scan-page` + `ranges/scan-all!`, server-side `{:limit :reverse? :keys-only?}` options in `db.requests/scan!`, and `db.client/scan-page` + 4-arity `db.client/scan` preserving strict serializability read-range recording. Proved order, bounds, cursor non-overlap, and keys-only projection universally in `db.proof.ergonomics` (+ 2 mutants).
- [x] **Deterministic Leases / TTL + client idempotency GC (`db.lease` / `db.client`):**
  - Added version-driven `db.lease` (self-describing `L1:` + 8-byte `i64` expiration envelope, zero wall clocks so every replica agrees deterministically) plus transactional `put-leased!`, `get-leased`, `renew-leased!`, `revoke-leased!`, and bounded `expired-client-ids` / `safe-retention` client idempotency GC.
  - Proved codec round-trip, strict expiry boundary (`version < expires-at` vs `>=`), monotonic renewal, and retention-window GC safety universally in `db.proof.ergonomics` (+ 3 mutants); verified live on a 3-node cluster.
- [x] **Watches / prefix changefeeds (`db.watch` / `db.requests` / `db.client`):** Added `db.watch/changes-since` & `watch!` over committed MVCC rows (`{:ask :watch :from-version v :prefix p :limit n}` + `db.client/watch!`) returning sorted events with resumable `:next-version` cursor. Proved strict `version > from-version`, prefix filtering, limit bound, and cursor monotonicity in `db.proof.ergonomics` (+ 2 mutants).
- [x] **Tuple & Subspace layer (`db.tuple`):** Added pure-jank 7-bit-ASCII order-preserving FoundationDB-style tuple & subspace codec (`nil`, `bool`, signed `i64` across `INT64_MIN..INT64_MAX` via sign-flipped 10-byte base-125 encoding, NUL-escaped strings, `pack`/`unpack`, `subspace-pack`/`subspace-unpack`/`subspace-range`). Proved signed `i64` bijectivity + strict lexicographic order preservation and 5-byte base-125 round-trip in `db.proof.ergonomics` (+ mutant).
- [x] **CLI & external client access (`db.cli` / `db.http-kv` / `db.node`):** Added `get`, `put`, `delete`, `scan`, `watch`, `backup-inc`, and `verify-backup` subcommands to `db.cli` plus a non-blocking HTTP/1.1 + JSON KV gateway (`db.http-kv`: `GET/POST/PUT/DELETE /kv`, `GET /scan`, `GET /watch` alongside `/metrics`, `/healthz`, `/readyz`). Proved HTTP route classification in `db.proof.ergonomics` (+ mutant); verified live via `db/tools/run-phase-d-verify.sh` (`curl` + CLI + client; all 28/28 `db` shards green, `theorems=219 proved=115 unexpected=0`).

---

## Phase E — Deep Soak & Overnight Chaos Verification

- [x] **FDB-style `SOMETIMES` reachability counters + multi-core DST soak (`tools/soak-dst.sh`):** Instrumented `raft.sim`, `raft.simulate`, and `db.simulate` with `sim/sometimes!` counters across rare failure/feature paths (snapshots, multi-term elections, membership add/remove, linearized reads, SST flush/Bloom warm, conflict refusal, unknown-outcome resolution, `:read-from :follower` routing, backup/restore, duplicate/delayed messages). Verified **108.15 simulated hours across 1,900 seeds** (`raft`: 900 seeds / 50.06 h / 516,047 writes / 502,196 reads; `db`: 1,000 seeds / 58.10 h / 20,557 commits / 19,332 read-only; 158,007 power losses, 154,328 kills, 297,757 network cutoffs, 101,520 freezes, 8,533 disk failures, 1,012 lost renames) — **0 violations**, every `SOMETIMES` assertion reached.
- [x] **Multi-process real-hardware OS soak (`tools/soak-os.sh`):** Added configurable multi-stage OS soak harness (`SOAK_SECONDS` scalable to 24–72 h on dedicated hardware) and verified all 7/7 live OS stages (`raft-prod-chaos.sh` mTLS + SIGHUP + SIGKILL + torn WAL; 45s 6-client live fault soak with **5,277/5,277 Elle `{:valid? true}`**; live `[1 2 3] → [4 5 6]` dynamic membership replacement with **9,153/9,153 Elle `{:valid? true}`**; online backup/restore; C++ wrapper diff tests; Phase B/C/D live verifiers).
- [x] **Liveness under partial synchrony (`raft.proof.partial-synchrony-liveness`):** Proved 3 post-GST universal bounded-time progress theorems from arbitrary post-chaos cluster states (`gst-prevote-quorum-succeeds-from-arbitrary-state`, `gst-vote-quorum-elects-leader-from-arbitrary-state`, `gst-leader-backfill-strictly-decreases-gap`) + 3 caught `l/defmutant` checks; full 33-shard `raft` suite green (`563/563 = 100.0%` function coverage PASS, `theorems=535 proved=334 unexpected=0`).
- [ ] **Multi-Raft sharding + 2PC/Percolator *(optional future scaling track beyond single-group scope)*:** Layer horizontal key-range shards on top of the proved single-group Raft & MVCC engine if scaling past single-group throughput/storage limits.

---

## Phase F — Specular & Determinismo Runs (`raft` & `db`)

- [ ] **Specular run (both `raft` and `db`):** Run Specular verification via subagents (same workflow used for the `specular-*` projects).
- [ ] **Determinismo run (both `raft` and `db`):** Run full `determinismo` deterministic fault-injection verification against both `raft` and `db`.

---

## Phase G — Research & Future Directions

- [x] **Cross-implementation Raft audit ([docs/raft-comparison.md](docs/raft-comparison.md)):** Compared `jankifier` (`raft/` + `db/`) against `etcd-io/raft` (`etcd`), `hashicorp/raft` (`consul`/`raft-wal`/`raft-boltdb`), `tikv/raft-rs` (`TiKV`/`raft-engine`/`client-go`), `databendlabs/openraft`, and `baidu/braft` (`brpc`) across all 7 bug/invariant classes, mapping real-world incidents (`etcd-io/raft#392/#397`, `tikv/raft-rs#600`, `etcd#22709`, `hashicorp/raft#229/#725/#745/#762/#763/#764`, `tikv#11475/#11746/#15035`, `client-go#1169/#1207`) vs. deliberate production tradeoffs (LeaseRead, async WAL flush, decoupled async snapshots, Joint Consensus).
- [x] **Proved performance ([docs/proved-performance.md](docs/proved-performance.md)):** Cataloged and extended formally proved resource-complexity bounds over real production `.jank` code (`raft.proof.perf-bounds`: zero-WAL PreVote/ReadIndex, `lz4-envelope-space-bound` `<= raw-len + 9` bytes, `rpc-redirect-hops-strictly-bounded` `<= max-hops` RTTs + 2 mutants; `db.proof.bloom`: `bloom-bit-pos-in-bounds` `[0, max(1, m))`, `bloom-put-bounded-space` `<= +3`, `bloom-from-rows-bounded-space` `<= 3 * |rows|` + mutant; plus `sizes`, `limited-sends`, `log-size`, `partial-synchrony-liveness`).
  - [x] **Lower-level modelling evaluation ([docs/proved-performance.md](docs/proved-performance.md#3-where-lower-level-modelling-is-needed-and-what-jankifier-already-built)):** Evaluated where lower-level modelling IS vs. IS NOT needed grounded directly in `jankifier`'s working `d2_raft_certs`, `llvm_validation_run`, `mem_safety_run`, and `isa_full_run` layers (not needed for I/O/space/RTT/write-amp bounds; targeted value for closing compiler/LLVM TCB and zero-GC `defcstruct` hot paths rather than whole-program CPU-cycle WCET).
