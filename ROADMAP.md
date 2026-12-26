# ROADMAP.md — Production Hardening, Performance & Ergonomics (`raft` & `db`)

A living engineering roadmap for `raft` and `db`. Every item follows the same discipline as [PROOFS.md](PROOFS.md): **explicit typed I/O (`defcprotocol`), universal Lean 4 proofs + `l/defmutant` non-vacuity checks, deterministic chaos verification (`raft-simulator` / `db-simulator`), and live OS chaos verification.**

---

## Phase A — Remaining Proof Seams & C++ Safety Net

- [ ] **Close `db.requests/check-leader!` seam:** Prove `:read-seq` advances to `next` and broadcasts `:read-check` (`:seq = next`) to every peer (except self) iff a wait has `:seq = next` + mutant.
- [ ] **Close `db.backup/restore!` seam:** Prove multi-step `restore!` copies/verifies files up to `version` and initializes Raft strictly after `version` (`inc version`), bridging `db.proof.copying` → `db.proof.restoring` + mutant.
- [ ] **Close `db.client/ask!` & `attempt!` seam:** Prove every retry iteration hangs up before switching targets, respects `:timeout`, and `attempt!` retries only on `:too-old` + mutants.
- [ ] **ASan/UBSan live chaos:** Compile AOT `target/raft` and `target/db` with AddressSanitizer + UndefinedBehaviorSanitizer and pass `raft-prod-chaos.sh` and `db/tools/run-under-faults.sh`.
- [ ] **Differential C++ wrapper tests:** Verify `raft.tcp`, `raft.tls`, `raft.durable`, and `db.disk` against their `defcpp-model`s on partial writes, `EINTR`/`EAGAIN`, `SSL_ERROR_WANT_READ`/`WRITE`, torn `ftruncate`, and `ENOSPC`.

---

## Phase B — Production Reliability & Zero-Downtime Operations

- [ ] **Graceful `SIGTERM` leadership handoff:** Call `transfer-leadership!` before exit on `SIGTERM` in `raft.cli` and `db.cli` + live rolling-restart test (< 50 ms failover).
- [ ] **`db` HTTP observability:** Reuse proved `raft.http-obs` in `db.node` / `db.cli` to expose `/metrics` (Prometheus: commits, aborts, applied/flushed/oldest versions, SST count, merge/copy active, leader state), `/healthz`, and `/readyz`.
- [ ] **Client deadline & conflict-retry hardening (`db.client`):**
  - Cap `wait-for-reply!` timeout by remaining `:timeout` deadline instead of hardcoded `6000 ms`.
  - Add jittered exponential backoff (and bounded retry cap option) on conflict retries in `transact!`.
  - Prove deadline-cap & backoff bounds in `db.proof.client` + mutants.
- [ ] **Zero-restart dynamic membership:** Store `[id host peer-port client-port]` inside Raft membership config entries so `add-node!` / `remove-node!` require zero restarts of existing nodes + Lean proof & `run-with-new-nodes.sh` check.
- [ ] **mTLS SAN / hostname verification:** Optional `X509_VERIFY_PARAM_set1_host` in `raft.tls` (preserving optional CA-only mode) + proof that mismatched hostnames fail handshake.
- [ ] **Versioned wire, WAL & SST headers:** Add format/protocol version headers to `raft.bin`, `raft.storage`, and `db.engine` to support future rolling upgrades.
- [ ] **Disk-space guardrail:** Check available disk space before writes/compaction and transition cleanly to read-only / reject writes before `ENOSPC`.

---

## Phase C — Storage Performance & Smarter Backups

- [ ] **LRU block cache + per-SST Bloom filters (`db.engine` / `db.file`):** Prove cache & Bloom-filter lookups return the exact same result as uncached disk reads (zero false negatives on Bloom filters) + before/after point-read benchmarks.
- [ ] **Optional block, WAL & snapshot compression:** Add optional `lz4`/`zstd` frame flag in `raft.bin` / `db.file` + round-trip proofs/tests.
- [ ] **Follower read routing (`db.client`):** Route read-only queries to any caught-up follower after leader `:begin` (plus optional bounded-staleness read mode).
- [ ] **Incremental backups:** Skip immutable SST files already present in target backup directory (verified by file ID/checksum) + backup verification command.

---

## Phase D — Developer Ergonomics & App-Ready Primitives

- [ ] **Bounded, paginated, key-only & reverse scans:** Add `:limit`, continuation cursor, key-only, and reverse scan options to `db.requests` & `db.client`, proved equivalent to slicing the full sorted range.
- [ ] **Deterministic Leases / TTL + client idempotency GC:**
  - Lease expiration driven purely by committed Raft log version / leader-proposed monotonic logical time (zero wall-clock replica divergence).
  - Enables distributed locks, service discovery, sessions, **and** bounded garbage collection of `"c<uuid>"` client idempotency rows in `db.txn`.
  - Proved deterministic & strictly serializable in Lean 4 + verified under DST & Elle.
- [ ] **Watches / prefix changefeeds:** Resumable event stream from any committed `:version` for key/prefix changes.
- [ ] **Tuple & Subspace layer:** Thin pure-jank FoundationDB-style ordered tuple encoding + subspace/secondary-index helpers on top of ordered string KV.
- [ ] **CLI & external client access:** Add `get`, `put`, `delete`, `scan`, and `verify-backup` subcommands to `db.cli`, plus an optional thin HTTP/JSON or RESP gateway for non-jank clients.

---

## Phase E — Deep Soak & Overnight Chaos Verification

- [ ] **FDB-style `SOMETIMES` reachability counters + overnight DST runner:** Track rare-state reachability across `raft-simulator` / `db-simulator` and add a multi-core soak script (`100+` simulated hours per run).
- [ ] **24–72 h real-hardware OS soak:** Run AOT `target/raft` and `target/db` under real kernel packet loss/delay, `SIGKILL`/`SIGSTOP`, `ENOSPC` loopback disk, and periodic Elle + backup/restore checks.
- [ ] **Liveness under partial synchrony (optional deep proof):** Prove bounded-time election & commit progress once GST holds.
- [ ] **Multi-Raft sharding + 2PC/Percolator (only if scaling past single-group limits):** Layer horizontal key-range shards on top of the proved single-group Raft & MVCC engine.

---

## Phase F — Specular & Determinismo Runs (`raft` & `db`)

- [ ] **Specular run (both `raft` and `db`):** Run Specular verification via subagents (same workflow used for the `specular-*` projects).
- [ ] **Determinismo run (both `raft` and `db`):** Run full `determinismo` deterministic fault-injection verification against both `raft` and `db`.

---

## Phase G — Research & Future Directions (To Consider)

- [ ] **Cross-implementation Raft audit:** Have we learnt something about Raft that other implementations should also take into account and usually don't? Check widely used real-world Raft implementations (e.g., `etcd/raft`, `hashicorp/raft`, `tikv/raft-rs`, `openraft`, `braft`) to see whether they had the same issues we found or don't respect theorems we proved for our own — and if so, whether there is a good reason/tradeoff for it.
- [ ] **Proved performance:** Explore formally proving worst-case / amortized performance bounds (time, memory, frame/log bounds, write amplification) over the same jank code.
  - [ ] Evaluate whether lower-level modelling (e.g., LLVM IR / assembly / memory & cache model) is needed for proved performance or closing compiler/runtime TCB gaps.
