# RAFT_COMPARISON.md — Cross-Implementation Raft Audit

A technical comparison of `jankifier` (`raft/` + `db/`, see [PROOFS.md](../PROOFS.md) and [raft/BUGS_FOUND_BY_LEAN.md](../raft/BUGS_FOUND_BY_LEAN.md)) against five widely deployed production Raft implementations:

- **`etcd-io/raft`** (`etcd`, Go)
- **`hashicorp/raft`** (`consul`, `vault`, `nomad`, `raft-wal` / `raft-boltdb`, Go)
- **`tikv/raft-rs`** (`TiKV`, `raft-engine`, `tikv/client-go`, Rust / Go)
- **`databendlabs/openraft`** (Rust)
- **`baidu/braft`** (`apache/brpc`, C++)

The goal is twofold:
1. Identify which bugs and invariants discovered by our deterministic simulators and Lean 4 proofs also hit widely deployed production Raft systems.
2. Distinguish **unintentional safety/liveness bugs** from **conscious engineering tradeoffs** where production systems deliberately relax a strict invariant for latency, throughput, or multi-node operational flexibility.

---

## 1. Executive Matrix

| Bug Class / Invariant | `jankifier` (Proved) | `etcd-io/raft` / `etcd` | `hashicorp/raft` | `tikv/raft-rs` / `TiKV` | `databendlabs/openraft` | `baidu/braft` (`brpc`) |
| --- | --- | --- | --- | --- | --- | --- |
| **1. PreVote joining-node deadlock** | Membership check removed in `raft.protocol/pre-vote-grant-condition?` (`raft-prevote-joining-node-grants`, DST seed `258`). | Explicitly lets learners/lagging peers cast votes (`raft/raft.go`); `inLease` + `checkQuorum` guards (`etcd#8498`, `#8499`). | Added in PR `#530` (v1.7.0); hit voter-set mismatch bug **`raft#762`**. | Ported `etcd/raft` learner-can-vote + `in_lease` rejection. | Historically omitted PreVote (used `Vote` + lease); added optional PreVote in PR **`#1785`**. | `handle_pre_vote_request` omits `_conf.contains` (`braft#303`); hit lease/reboot issues `braft#154`, `#365`. |
| **2. Learner promotion vs. external snapshot copy** | `db.requests/peer-has-rows?` + `has-all-rows?` + `node/has-rows-up-to` gate `add-node!`/`remove-node!`/`hand-over!` (DST seed `1007`). | Sync bbolt snapshot in Raft apply loop; `MemberPromote` gates on `matchIndex` (`etcd#15528`, `#19216`). | Sync `FSM.Restore` before `InstallSnapshot` replies; blocks FSM/replication. | Decoupled async RocksDB `apply_snapshot` (`PeerState::Applying`); real seam bugs **`tikv#11475`**, **`#10225`**, **`#10813`**, **`#11746`**, **`#9918`**. | `add_learner(blocking=true)` + `install_full_snapshot` completes on SM before replication index advances. | `ConfigurationCtx::STAGE_CATCHING_UP` + `SnapshotExecutor` (`on_snapshot_load`) before `STAGE_JOINT`. |
| **3. ReadIndex `:seq` isolation / deposed leader / LeaseRead** | Pure heartbeat ReadIndex (`raft.rpc/add-read-ack` `:term`+`:seq`, `raft-deposed-leader-readindex-exclusion`, §6.2 `cut-off?`); no clock lease. | `ReadOnlySafe` (default) vs `LeaseBased`; **reused ctx stale-read bug `raft#392`**, fixed with monotonic seq IDs in **`#397`**. | `VerifyLeader()` + `LeaderLeaseTimeout`; **3 real linearizability bugs: `#725`, `#763`, `#764`**. | Defaults to LeaseRead in TiKV (`tikv#15035` invalid lease); **Verus found reused-ctx ReadIndex bug `raft-rs#600`**; also `tikv#20000`, `#12109`, `raft-rs#595`. | `ReadPolicy::ReadIndex` vs `LeaseRead`; **`#1267` / PR `#2317`** relaxes wait from `commit_index` to `noop_log_id`. | Historically LeaseRead-first (`LeaderLease`/`FollowerLease`); `ReadIndex` requested in **`braft#247`** over clock drift. |
| **4. Torn WAL tail / unsynced rename / partial write** | Single-file `raft.log` CRC-32 frames + `cut-file!` (`ftruncate`+`F_FULLFSYNC`/`fsync`) + `sync-dir!` on load & rename (`a-node-that-starts-has-what-it-saved`). | `wal.Repair` on `ErrUnexpectedEOF`, `Fdatasync` + `SyncDir`; **double-crash bug `etcd#22709`** (`ZeroToEnd` unsynced!), decoder **`#23028`**. | `raft-boltdb` (`NoSync`/`NoFreelistSync` tradeoffs) → `raft-wal` (CRC32, 1 `fsync`); **dir fsync bugs `raft#229`, `#745`**, `#714`. | `raft-engine` tail-only truncation + batched `fdatasync` (PR `#395`/`#400`); mid-log corruption requires manual repair. | Storage-agnostic async `RaftLogStorage::append` + `IOFlushed` callback; delegates CRC/fsync to backend. | `Segment::load` truncates tail (`ftruncate_uninterrupted`); `Segment::truncate` renames closed→open first; optional `raft_sync`. |
| **5. Raft §8 leader no-op** | Immediate no-op `0` via `cli/noop-needed?` / `begin-term!` (once/term). | Immediate empty `pb.Entry{Data: nil}` in `becomeLeader()`. | Immediate `raft.LogNoop` in `leaderLoop()`. | Immediate empty entry in `become_leader()`. | Immediate `EntryPayload::Blank`; doubles as membership & relaxed-read barrier. | `become_leader()` calls `_conf_ctx.flush(...)` writing **`ENTRY_TYPE_CONFIGURATION`** as first current-term entry. |
| **6. Client stale-link & redirect livelock** | Raw TCP: `ask-once!` hangs up on timeout; `next-address`/`turn-to!` breaks self/stale hints (`db.proof.client`). | gRPC/HTTP2 streams avoid desync; balancer pinning/hang livelocks **`etcd#8828`, `#8711`, `#9106`, `#9212`, `#10816`**. | Consul: pooled yamux RPC forwarding (`agent/pool/pool.go`); stale-pool/leader gaps (`consul#3514`, `#3893`, `#5546`). | `client-go`: gRPC/HTTP2 + `RegionCache`; **`NotLeader` hint/proxy loops `client-go#1167`, `#1169`, `#1207`, `#1164`, `#1175`**. | Library-only (`ForwardToLeader` error); client retry/teardown left to embedding app. | `brpc` multiplexed channels (correlation IDs) + `RouteTable` refresh on redirect. |
| **7. Single-server vs. Joint Consensus** | Single-server (§4.1 + 2015 erratum + `advance-commit` guard, `membership_safety.jank`). | Joint Consensus (`ConfChangeV2`, `EnterJoint`, `AutoLeave`); real bugs **`raft#558`, `#456`**, `etcd#11284`, `#12133`, `#12359`. | **Single-server** (§4.1, one uncommitted config at a time). | Joint Consensus (`ConfChangeV2`, ported from `etcd/raft`). | Joint Consensus (`next_coherent`, `#2169`) with quorum-intersection shortcut skipping joint phase when safe. | Joint Consensus (`ConfigurationCtx`: `STAGE_CATCHING_UP` → `STAGE_JOINT` → `STAGE_STABLE`). |

---

## 2. Detailed Cross-Implementation Analysis

### 2.1 PreVote Joining-Node Deadlock (Ongaro §4.2.3 / §9.6)

- **`jankifier`**: DST seed `258` deadlocked a cluster after partitions healed because a joining node (`:peers []`) rejected PreVotes on a receiver-side membership check. Removing that check from `raft.protocol/pre-vote-grant-condition?` and proving `raft-prevote-joining-node-grants` (+ mutant `prevote-deadlocks-joining-nodes` in `raft/proofs/raft/proof/consensus_safety.jank`) closed the class permanently.
- **Real-world parallels**:
  - **`etcd-io/raft` & `tikv/raft-rs`**: Independently hit the exact same subtlety. `raft/raft.go` explicitly comments: *"Note: it turns out that learners must be allowed to cast votes. This seems counter-intuitive but is necessary in the situation in which a learner has been promoted (i.e. is now a voter) but has not learned about this yet."* Both engines also pair `PreVote` with `inLease` (`checkQuorum && lead != None && electionElapsed < electionTimeout`) to suppress disruptive elections, with CheckQuorum/PreVote edge cases tracked in `etcd-io/etcd#8498` and `#8499`.
  - **`hashicorp/raft`**: Added PreVote in PR `#530` (v1.7.0), yet dynamic membership still interacted subtly with PreVote tallying in **`hashicorp/raft#762`** (*"A candidate counts its votes against the voters it had before its pre-vote, and can win with a minority of the voters it asks"*).
  - **`baidu/braft`**: `NodeImpl::handle_pre_vote_request()` (`src/braft/node.cpp`) omits `_conf.contains(peer)` (`baidu/braft#303`), avoiding the joining-node deadlock, while still encountering PreVote + lease/reboot interactions in **`braft#154`** and **`#365`**.
  - **`databendlabs/openraft`**: Deliberately omitted PreVote for years (relying on `Vote` + `LeaderLease`) before adding optional PreVote in PR **`#1785`**.
- **Lesson for other Raft implementations**: Receiver-side `PreVote` (and `RequestVote`) grant checks must **never** require the voter's local configuration to already contain the sender or list itself as a voter; membership transitions are asynchronous and the candidate—not the voter—decides quorum over its own configuration.

---

### 2.2 Cross-Layer Learner Promotion vs. External Snapshot Copy

- **`jankifier`**: 1-hour DST `db` seed `1007` surfaced total data loss when Raft's `match-index` showed a learner caught up to `:snapshot-index` while `db.copy` had not finished copying external SST rows, allowing promotion followed by removal of old nodes. Fixed via `db.node/has-rows-up-to` + `db.requests/peer-has-rows?` / `has-all-rows?` gating `add-node!`, `remove-node!`, and `hand-over!` (proved in `db/proofs/db/proof/requests.jank`).
- **Two production architectures**:
  1. **Synchronous Raft-coupled snapshot restore (`etcd`, `hashicorp/raft`, `openraft`, `braft`)**: `FSM.Restore` / bbolt snapshot install / `install_full_snapshot` / `SnapshotExecutor::on_snapshot_load` completes synchronously before replication index or promotion advances. This eliminates the cross-layer split by construction, at the cost of stalling Raft apply/heartbeats on multi-GB snapshot installs (with remaining `MemberPromote` race flakes in `etcd#15528`, `#19216`).
  2. **Decoupled async external KV snapshot ingestion (`TiKV`, `CockroachDB`, `jankifier/db`)**: Keeps consensus threads responsive during large RocksDB/SST transfers, but introduces an exact cross-layer state machine (`PeerState::Applying` in TiKV's `peer_storage.rs`; `peer-has-rows?` in `jankifier/db`). Without formal cross-layer invariants, TiKV hit repeated production bugs at this exact seam: **`tikv/tikv#11475`** (region merge + ConfChange + snapshot panic), **`#10225`** (apply term mismatch on snapshot + membership churn), **`#10813` & `#11746`** (snapshot files GC'd while `PeerState::Applying`), and **`#9918`** (learner snapshot catch-up starved by Raft log GC).
- **Lesson**: Whenever storage snapshots are copied outside the Raft log, Raft's `match-index` is **necessary but not sufficient** for voter promotion, old-voter removal, or leadership transfer. The consensus layer must enforce an explicit, monotonic storage-completeness barrier.

---

### 2.3 ReadIndex `:seq` Isolation, Deposed Leaders, and LeaseRead

- **`jankifier`**: Strictly clock-independent ReadIndex (`raft.protocol/read-index-ready?` requires a current-term commit; `db.requests/begin!` mints a monotonic `:seq`; `raft.rpc/add-read-ack` matches both `:term` and `:seq`; `db.requests/newest-version` requires `applied >= commit-index`). Proved in `raft-deposed-leader-readindex-exclusion`, `raft-rpc-read-ack-counts-for-its-own-check`, and `db.proof.requests`.
- **Direct 1-to-1 bug matches across production Raft engines**:
  - **`etcd-io/raft#392` → fixed in `#397`**: *"With retries/duplicates, read-only index can be stale (non-linearizable)."* Duplicate/reused heartbeat contexts in `read_only.go` flushed pending reads early; fixed by switching heartbeat contexts to per-leader monotonic sequence numbers—the exact invariant enforced by our `raft.rpc/add-read-ack` `:seq` check.
  - **`tikv/raft-rs#600`**: *"read_only: a reused read context lets a late heartbeat echo confirm reads at a deposed leader (stale read)."* Independently uncovered by Verus formal verification on `raft-rs` before `etcd-io/raft#397` was ported! TiKV also hit ReadIndex/follower-read bugs **`tikv/tikv#20000`**, **`#12109`**, and **`tikv/raft-rs#595`**.
  - **`hashicorp/raft#725`, `#763`, `#764`**: Three distinct `VerifyLeader()` linearizability bugs: counting non-voters toward verification quorum (`#725`), succeeding on a self-removed deposed leader (`#763`), and returning before the leader's FSM applied all committed entries (`#764` — the exact condition enforced by our `db.requests/newest-version` `applied >= commit-index` check).
- **Conscious production tradeoffs**:
  - **LeaseRead** (`TiKV` default `LeaseBased`, `braft` default `LeaderLease`, optional in `etcd` and `openraft`): Eliminates 1 heartbeat RTT per read by assuming bounded clock drift and enforcing lease delays across restarts. This is a deliberate throughput/latency tradeoff, though still fragile when isolation + restart interact (**`tikv/tikv#15035`** *"Leader holds an invalid lease if one node is isolated and one node restarts"*, and **`baidu/braft#247`** requesting `ReadIndex` specifically to escape clock-drift exposure).
  - **OpenRaft relaxed ReadIndex (`#1267` / PR `#2317`)**: Waits for `applied >= noop_log_id` rather than `applied >= commit_index`, trading immediate visibility of concurrent leader writes for lower tail latency while remaining linearizable under relaxed ordering.

---

### 2.4 Torn WAL Tail, Unsynced Rename, and Double-Crash Durability

- **`jankifier`**: Single-file `raft.log` (`raft.storage`) with header+payload CRC-32 frames (`raft.bin`); `.new` rewrite finalized by `rename` + `fsync(parent-dir)` (`raft.durable/put-in-place!`, `F_FULLFSYNC` on macOS / `fsync` on Linux); on boot, `durable/load!` rejects mid-file corruption and truncates any torn tail via `cut-file!` (`ftruncate` + `F_FULLFSYNC`/`fsync`) + `sync-dir!` before appending. Proved across consecutive crashes in `raft.proof.disk/a-node-that-starts-has-what-it-saved`.
- **Direct real-world double-crash and directory-`fsync` bugs**:
  - **`etcd-io/etcd#22709`** (exact match!): *"ReadAll's ZeroToEnd is not fsynced, so a second crash can resurrect torn-write residue and leave a WAL that fails to open with an unrepairable CRC mismatch."* This is the exact consecutive-crash hazard prevented by `durable/load!` syncing both `ftruncate` and parent directory before resuming appends. (See also WAL decoder padding bug **`etcd#23028`**.)
  - **`hashicorp/raft#229` & `#745`**: `FileSnapshotSink.Close()` omitted parent-directory `fsync` around atomic rename, risking empty or missing snapshots after power loss (plus FD/temp-dir leak on `ENOSPC` in **`#714`**).
  - **`tikv/raft-engine`**: Tail-only truncation with batched `fdatasync` (explicitly fixed to actually `fsync` the active log in PR **`#395`/`#400`**); mid-file corruption is refused rather than silently truncated.
  - **`baidu/braft`**: `Segment::load()` truncates torn tails via `ftruncate_uninterrupted`; `Segment::truncate()` explicitly renames closed `log_FIRST_LAST` back to `log_inprogress_FIRST` *before* truncating so a crash mid-truncate cannot leave a filename lying about `last_index`.
- **Conscious production tradeoffs**: `raft-boltdb` `NoSync` / `NoFreelistSync`, `braft` `raft_sync=false`, and `openraft`'s async `RaftLogStorage::append` + `IOFlushed` pipeline deliberately trade synchronous per-commit `fsync` simplicity for higher IOPS or lower write amplification (either assuming replication-only durability or delegating durability barriers to the storage backend).

---

### 2.5 Raft §8 No-Op on Leader Election

- **4 of 5 + `jankifier`** append a blank/no-op entry immediately upon becoming leader (`jankifier` `cli/noop-needed?` + `begin-term!`, `etcd-io/raft` `becomeLeader()`, `hashicorp/raft` `leaderLoop()`, `tikv/raft-rs` `become_leader()`, `openraft` `EntryPayload::Blank`).
- **Notable variant — `baidu/braft`**: Instead of `ENTRY_TYPE_NO_OP`, `NodeImpl::become_leader()` calls `_conf_ctx.flush(_conf.conf, _conf.old_conf)`, writing an **`ENTRY_TYPE_CONFIGURATION`** entry as the first current-term entry while locking `_conf_ctx`. This satisfies Raft §5.4.2/§8 *and* resolves/blocks concurrent config transitions in one entry.
- **Why none defer it in strict mode**: Deferring the no-op saves one WAL write on idle failovers, but stalls both ReadIndex (§6.4 requires a current-term commit) and dynamic membership changes (Ongaro 2015 erratum) indefinitely when the cluster is write-idle.

---

### 2.6 Client Stale-Link Reuse & Redirect Livelock

- **`jankifier`**: Uses a minimal single-inflight-request raw TCP protocol (`db.client`), so `db.proof.client` explicitly proves: (1) `ask-once!` always closes the socket on timeout/`nil` so delayed replies cannot desync subsequent requests, and (2) `next-address`/`turn-to!` advances a round-robin `:round` cursor whenever `:leader` hint is `nil` or repeats `:to`, preventing stale off-list leader hint livelocks (`A → dead → A`).
- **Real-world parallels**:
  - **Framing desync** is solved structurally in `etcd` (`clientv3` gRPC/HTTP2), `TiKV` (`client-go` gRPC/HTTP2), `braft` (`brpc` multiplexed call IDs), and `Consul` (`yamux` pooled RPC) via per-call stream/correlation IDs (`RST_STREAM` cancels one RPC without tearing down the TCP connection).
  - **Redirect / stale-endpoint livelocks STILL hit production clients**:
    - **`etcd` (`clientv3`)**: Pinning/blackhole/stale-stream loops in **`etcd#8828`**, **`#8711`**, **`#9212`**, **`#10816`**, triggering the health-balancer rewrite in **`#9106`**.
    - **`TiKV` (`tikv/client-go`)**: `RegionCache` `NotLeader` stale-hint & proxy-forwarding loops in **`client-go#1167`**, **`#1169`**, **`#1207`**, **`#1164`**, **`#1175`**.
    - **HashiCorp Consul**: Stale pooled sockets during leader step-downs (`consul#3514`, `#3893`, `#5546`).

---

### 2.7 Single-Server Membership Change (§4.1) vs. Joint Consensus (§4.3)

- **Single-server (`jankifier`, `hashicorp/raft`)**: Enforces Ongaro §4.1 + 2015 erratum (prior config committed + current-term entry committed) + `jankifier`'s `advance-commit` guard (`c >= latest-config-index` while a config is uncommitted, proved in `raft.proof.membership-safety`). Dramatically smaller state space and simpler proofs, at the cost that replacing a node in a 3-node cluster (`{A,B,C} → {A,B,D}`) passes temporarily through a 4-node even-quorum state (or a 2-node zero-fault-tolerance state) and cannot atomically swap whole datacenters.
- **Joint Consensus (`etcd-io/raft`, `tikv/raft-rs`, `openraft`, `braft`)**: Supports atomic multi-node rebalancing without fault-tolerance dips (essential for multi-range TiKV/CockroachDB fleets); `openraft` additionally skips the joint entry when `C_old` and `C_new` already satisfy quorum intersection (`next_coherent`, `#2169`).
- **Cost / bug surface**: Substantially harder persistence and liveness corner cases — evidenced by **`etcd-io/raft#558`** (*"A follower crash during a joint membership change can elect a leader missing committed entries"*), **`etcd-io/raft#456`** (TLA+ spec split-brain bug), and **`etcd#11284`**, **`#12133`**, **`#12359`**.

---

## 3. Synthesis: What Other Implementations Should Take Away

1. **Unintentional bugs cluster at the exact seams formal proofs & DST expose:** Every major seam `jankifier` formally closed—`:seq`-isolated ReadIndex (`etcd/raft#392` fixed `#397`; `raft-rs#600` still open), applied-before-read-return (`hashicorp/raft#764` still open), synced double-crash torn-tail repair (`etcd#22709` still open), directory `fsync` on snapshot/log rename (`hashicorp/raft#229/#745` still open), PreVote receiver-side membership independence (`etcd/raft`, `braft#303`, `hashicorp/raft#762` still open), cross-layer storage-copy promotion barriers (`tikv#11475/#11746`), and redirect-livelock round-robin fallback (`etcd#8828`, `client-go#1169`)—has caused real production incidents in battle-tested Go, Rust, and C++ Raft implementations. (Of the 13 recent major issues verified against live GitHub status on `2026-12-26`, 11 remain open.)
2. **Conscious production relaxations have explicit, nameable assumptions:** Where production Raft engines intentionally differ from `jankifier`'s strictest proved invariants, they do so for four concrete reasons—**LeaseRead** (0-RTT reads assuming bounded clock drift), **async/optional WAL flush** (higher IOPS assuming replication or backend flush callbacks), **decoupled async snapshot apply** (non-blocking heartbeats requiring an explicit cross-layer barrier), and **Joint Consensus** (atomic multi-node rebalancing at higher proof/state complexity). Documenting and proving the exact preconditions of those relaxations—rather than letting them creep in implicitly—is what turns a fast Raft engine into a trustworthy one.

---

## 4. Confirmed Unknown (Unfiled) Bugs Found in Upstream Production Implementations

Using the exact seam checklist surfaced by `jankifier`'s Lean 4 proofs, DST chaos campaigns, and Specular Lite TLA+ audits, we audited current upstream `HEAD` source code across all five production Raft implementations (7 repositories). **Only genuinely unknown (unfiled) bugs** are listed below: every entry was (1) verified verbatim against exact `HEAD` commit SHA and `file:line`, (2) deduplicated against **both open and closed** GitHub issues and PRs (via `gh search issues`/`gh search prs` plus full REST issue/PR exports for `hashicorp/raft`, `hashicorp/raft-wal`, `tikv/raft-rs`, and `baidu/braft`), and (3) confirmed with an execution reproducer (`go test`, `cargo test`, or standalone C++ harness) wherever runnable, or a complete line-by-line control-flow/lock proof. All runnable reproducer test files live right alongside this document in [raft-comparison-repros/](raft-comparison-repros/README.md).

| Project | Repository | Audited `HEAD` Commit | Confirmed Unfiled Bugs |
| --- | --- | --- | --- |
| **etcd** | `etcd-io/etcd` | `f85a0b355cd1fc7a80dd6bc58e0ecde7e41262c1` | **2** (+1 cross-repo crash via `raft`) |
| **etcd/raft** | `etcd-io/raft` | `2acdff9d79e3242acdf7ed1e9a556e1f7f5024e8` | **6** (incl. 1 cross-repo `etcd` crash) |
| **HashiCorp** | `hashicorp/raft-wal` | `8f01f259f80b98ba50efdd802798ed220ff7870e` | **5** |
| **HashiCorp** | `hashicorp/raft` | `dd4346dbb127604c840301273c1441db09728bad` | **6** |
| **TiKV** | `tikv/raft-rs` | `b7a2521ac2fb5a68fab382eb62145f29ae1f4163` | **10** |
| **OpenRaft** | `databendlabs/openraft` | `d6fef4968a6a1be1109643f4c64d179659f3e149` | **6** |
| **braft** | `baidu/braft` | `ab0017f0b98d429138d83a04d3ed351197d671a9` | **12** |

---

### 4.1 `etcd-io/raft` & `etcd-io/etcd`

*Audited commits: `etcd-io/etcd` `f85a0b355cd1fc7a80dd6bc58e0ecde7e41262c1`, `etcd-io/raft` `2acdff9d79e3242acdf7ed1e9a556e1f7f5024e8`. Already-filed issues (`etcd#22709`, `#23028`, `#22498`, `#22924/#22925`, `raft#392/#397`, `#534/#536`, `#551/#552`, `#558/#561`, etc.) were explicitly excluded.*

1. **[CRITICAL] `etcd-io/etcd` — `filePipeline.alloc()` reopens leftover `0.tmp`/`1.tmp` without `os.O_TRUNC`, permanently corrupting WAL with unrepairable `ErrCRCMismatch` after a crash during `wal.cut()`**
   - **Location:** `server/storage/wal/file_pipeline.go:75-88`, `server/storage/wal/wal.go:246-258` (`createNewWALFile`), `wal.go:500-607` (`ReadAll`), `wal.go:805-850` (`cut`).
   - **Cause & trigger:** `filePipeline.alloc()` calls `createNewWALFile(fpath, false)`, opening `0.tmp`/`1.tmp` with `O_WRONLY|O_CREATE` (no `O_TRUNC`). If the node crashes after `w.sync()` in `wal.cut()` but before `os.Rename("0.tmp", fpath)`, `wal.Open` leaves `0.tmp` on disk and `filePipeline` restarts with `fp.count = 0`. `fileutil.Preallocate` preserves existing blocks; the next `wal.cut()` writing a shorter `HardState` (or empty `w.state`) leaves stale synced bytes immediately after offset `M` and renames `0.tmp` into a `.wal` segment. On the next restart, `wal.ReadAll()` fails with `walpb.ErrCRCMismatch` and `wal.Repair()` returns `false`.
   - **Confirmation:** Reproduced via `go test` ([`TestAuditFilePipelineMissingOTruncCorruptsWAL`](raft-comparison-repros/etcd/etcd_wal_audit_tmp_trunc_test.go#L16)): `walpb: crc mismatch` at position 56, `Repair() == false`. Verified 0 matching open/closed issues or PRs in `etcd-io/etcd`.
2. **[HIGH] `etcd-io/etcd` — `wal.Create()` fsyncs `filepath.Dir(w.dir)` but never fsyncs `w.dir` (`w.dirFile` / `tmpdirpath`)**
   - **Location:** `server/storage/wal/wal.go:179-240` (`Create`), `wal.go:295-315` (`renameWAL`).
   - **Cause & trigger:** `Create()` writes `0000000000000000-0000000000000000.wal` into `tmpdirpath`, renames `tmpdirpath -> w.dir`, and fsyncs only the parent directory `pdir` — never `tmpdirpath` or `w.dirFile`. Subsequent `w.Save()` calls only `fdatasync(file)`; `w.dirFile` is not synced until the first 64 MB `wal.cut()`. Power loss before the first `cut()` can lose the initial segment directory entry, erasing persisted `(Term, Vote)` and committed entries. (Open PR `#22925` also omits syncing `w.dirFile`.)
   - **Confirmation:** Confirmed via source inspection + `gh` open/closed search (`0` matches).
3. **[HIGH] `etcd-io/raft` — `stepLeader` (`MsgProp`) mutates `r.pendingConfIndex` before `appendEntry()` enforces `MaxUncommittedEntriesSize`, and checks `len(Changes) == 0` instead of `LeaveJoint()`**
   - **Location:** `raft.go:1325-1353`, `raftpb/confchange.go:84-114`.
   - **Cause & trigger:** (a) When `appendEntry()` returns `false` (`ErrProposalDropped`), `r.pendingConfIndex` stays set to `lastIndex + i + 1 > applied`, silently turning subsequent valid `ConfChange` retries into empty `EntryNormal` no-ops even after `uncommittedSize` drains to `0`; (b) `wantsLeaveJoint := len(cc.AsV2().Changes) == 0` accepts `ConfChangeV2{Transition: JointExplicit, Changes: nil}` while already joint, which then fails `ApplyConfChange` on every replica with `"configuration is already joint"`.
   - **Confirmation:** Reproduced via `go test` ([`TestAuditPendingConfIndexCorruptedOnDroppedProposal`](raft-comparison-repros/etcd/etcd_raft_audit_repro_test.go#L11)): retried `ConfChange` silently became `EntryNormal dataLen=0`. Verified unfiled.
4. **[HIGH] `etcd-io/raft` — `MsgTransferLeader` unconditionally resets `r.electionElapsed = 0`, starving `MsgCheckQuorum` and serving stale `ReadOnlyLeaseBased` reads indefinitely**
   - **Location:** `raft.go:1649-1658`, `raft.go:824-840` (`tickHeartbeat`).
   - **Cause & trigger:** `tickHeartbeat()` shares `r.electionElapsed` for both transfer timeout and CheckQuorum. A single `MsgTransferLeader` near `electionTimeout` delays CheckQuorum by a full extra timeout; alternating transfer targets every `< electionTimeout` ticks prevents `MsgCheckQuorum` from ever firing, letting an isolated leader serve stale `ReadOnlyLeaseBased` reads forever.
   - **Confirmation:** Reproduced via `go test` ([`TestAuditMsgTransferLeaderStarvesCheckQuorum`](raft-comparison-repros/etcd/etcd_raft_audit_repro_test.go#L127)): isolated leader stayed `StateLeader` for 9 × `ElectionTick` answering stale index `1`. Verified unfiled.
5. **[HIGH] `etcd-io/raft` — `sendMsgReadIndexResponse` lets a self-removed leader answer `ReadOnlyLeaseBased` reads with a stale commit index (missed by PR `#536`)**
   - **Location:** `raft.go:2138-2165`.
   - **Cause & trigger:** PR `#536` guarded only the `IsSingleton()` fast path; when `StepDownOnRemoval = false` (default) and a leader commits its own removal (`IsVoter(r.id) == false`), `case ReadOnlyLeaseBased:` still answers immediately with stale `r.raftLog.committed` after the new leader has committed writes.
   - **Confirmation:** Reproduced via `go test` ([`TestAuditReadOnlyLeaseBasedForRemovedLeader`](raft-comparison-repros/etcd/etcd_raft_audit_repro_test.go#L179)): removed leader answered stale index `2` while new leader had committed index `4`. Verified unfiled.
6. **[HIGH] `etcd-io/raft` — `stepCandidate` accepts stale granted `MsgPreVoteResp` with `m.Term == r.Term`, defeating PreVote and disrupting a healthy leader**
   - **Location:** `raft.go:1097-1133` (`Step`), `raft.go:1688-1703` (`stepCandidate`).
   - **Cause & trigger:** A valid granted `MsgPreVoteResp` for a `StatePreCandidate` at term `T` always carries `m.Term == T + 1`. A delayed Term-2 grant from an earlier Term-1 pre-election arrives after Node `2` advanced to Term 2 and started a new Term-3 PreVote: because `m.Term == r.Term (2)`, `Step()` does not drop it and `stepCandidate` counts it as a Term-3 pre-vote grant, launching a disruptive Term-3 election (exact parallel of `jankifier` Specular `R-D2`).
   - **Confirmation:** Reproduced via `go test` ([`TestAuditStalePreVoteRespDisruptsLeader`](raft-comparison-repros/etcd/etcd_raft_audit_repro_test.go#L252)): stale Term-2 `MsgPreVoteResp` transitioned Term-2 `PreCandidate` to Term-3 `Candidate`. Verified unfiled.
7. **[MEDIUM] `etcd-io/raft` — `raft.reset(term)` omits clearing `r.pendingReadIndexMessages`**
   - **Location:** `raft.go:780-810`, `raft.go:1357-1360`, `raft.go:2130-2136`.
   - **Cause & trigger:** Reads queued before committing a term's no-op survive `reset()` across term transitions, leaking memory and replaying stale `MsgReadIndexResp` (even to removed peers) if the node later becomes leader again.
   - **Confirmation:** Reproduced via `go test` ([`TestAuditPendingReadIndexMessagesNotClearedOnReset`](raft-comparison-repros/etcd/etcd_raft_audit_repro_test.go#L74)). Verified unfiled.
8. **[MEDIUM-HIGH] `etcd-io/raft` + `etcd-io/etcd` — `isMsgInArray` lacks `i >= 0` bounds check on signed `int32` `pb.MessageType`, panicking `Node.Step`/`RawNode.Step` (crashing `etcd` over `rafthttp`)**
   - **Location:** `etcd-io/raft/util.go:54-65`, `node.go:462`, `rawnode.go:114,117`; `etcd-io/etcd/server/etcdserver/api/rafthttp/{stream.go:492,msg_codec.go:68,peer.go:196}`.
   - **Cause & trigger:** `proto.Unmarshal` accepts negative signed `int32` `MessageType` values (e.g. `-1`); `i < len(arr) && arr[i]` panics with `index out of range [-1]` on an unrecovered `rafthttp` goroutine.
   - **Confirmation:** Reproduced via `go test` ([`TestAuditNegativeMessageTypePanics`](raft-comparison-repros/etcd/etcd_raft_audit_repro_test.go#L239)): `runtime error: index out of range [-1]`. Verified unfiled.

---

### 4.2 `hashicorp/raft` & `hashicorp/raft-wal`

*Audited commits: `hashicorp/raft-wal` `8f01f259f80b98ba50efdd802798ed220ff7870e`, `hashicorp/raft` `dd4346dbb127604c840301273c1441db09728bad`. Deduplicated against full REST exports of all 771 `hashicorp/raft` and all 76 `hashicorp/raft-wal` issues/PRs. All 11 bugs reproduced via `go test`.*

1. **[CRITICAL] `hashicorp/raft-wal` — `WAL.Open()` fails to rotate an already-sealed recovered tail segment, permanently bricking the WAL with `ErrSealed`**
   - **Location:** `wal.go:138-172` (`Open`), `wal.go:580-608` (`runRotate`), `segment/writer.go:251-258`.
   - **Cause & trigger:** If a process crashes or calls `Close()` after `Writer.Append` seals the tail (`indexStart > 0`, synced) but before async `runRotate` updates `metaDB`, `WAL.Open()` recovers the sealed segment as `newState.tail` without checking `sw.Sealed()`. Every subsequent `StoreLog` returns `types.ErrSealed` across all future restarts. (Open PR `#76` only clears uncommitted `indexStart`.)
   - **Confirmation:** Reproduced via `go test` ([`TestAudit_WAL1_OpenSealedTailBricksWAL`](raft-comparison-repros/hashicorp/raft_wal_audit_repro_test.go#L37)): `StoreLog` returned `segment is sealed` across consecutive restarts.
2. **[CRITICAL] `hashicorp/raft-wal` — Double-crash CRC verification bypass in `segment.Writer.recoverTail()` silently commits torn/corrupt entries**
   - **Location:** `segment/writer.go:187-237`.
   - **Cause & trigger:** `recoverTail()` rewinds `writeOffset` without zeroing/truncating discarded frames. After a second crash: (a) if a shorter torn write + bad-CRC commit leaves an older leftover frame beyond it, `finalCommit.offsetsLen < len(offsets)` skips CRC verification completely; (b) if `finalCommit` fails CRC, line 231 blindly rewinds to `prevCommit` without verifying `prevCommit`'s CRC. Both paths commit corrupt payloads.
   - **Confirmation:** Reproduced via `go test ./segment` ([`TestAudit_WAL2_DoubleCrashCRCBypass`](raft-comparison-repros/hashicorp/raft_wal_segment_audit_repro_test.go#L12)): both paths accepted corrupted Entry 2 payloads with invalid CRCs.
3. **[CRITICAL] `hashicorp/raft-wal` — `fs.FS.OpenWriter()` drops the `*fs.File` `syncDir` wrapper after restart on a fresh empty segment, risking silent loss of committed logs on power loss**
   - **Location:** `fs/fs.go:68-88, 113-115`, `fs/file.go:30-40`, `wal.go:145-156`.
   - **Cause & trigger:** `fs.Create()` defers `syncDir(dir)` to the first `File.Sync()`. Restarting before the first write causes `wal.Open()` -> `OpenWriter()` to return a raw `*os.File`, so `syncDir(dir)` never runs for up to 64 MiB of committed logs; power loss drops the segment entry and `wal.go:146-156` silently recreates an empty segment on `os.ErrNotExist`.
   - **Confirmation:** Reproduced via `go test ./fs` ([`TestAudit_WAL3_OpenWriterDropsDirSyncWrapper`](raft-comparison-repros/hashicorp/raft_wal_fs_audit_repro_test.go#L11)): `Create` returned `*fs.File`, `OpenWriter` returned raw `*os.File`.
4. **[HIGH] `hashicorp/raft-wal` — Permanent deadlock in `WAL.awaitRotationLocked()` when `Close()` races with rotation**
   - **Location:** `wal.go:450-459, 589-593, 909-924`.
   - **Cause & trigger:** Waiter captures `awaitCh := w.awaitRotate` and blocks on `<-awaitCh`; `Close()` sets `w.awaitRotate = nil` without closing it and sets `w.closed = 1`, causing `runRotate()` to return without closing `awaitCh`.
   - **Confirmation:** Reproduced via `go test` ([`TestAudit_WAL4_CloseDeadlocksAwaitRotation`](raft-comparison-repros/hashicorp/raft_wal_audit_repro_test.go#L115)): deadlocked immediately.
5. **[MEDIUM-HIGH] `hashicorp/raft-wal` — `verifier.LogStore.DeleteRange()` fails to invalidate running checksum on suffix truncation, causing false-positive `ErrChecksumMismatch`**
   - **Location:** `verifier/store.go:226-229`.
   - **Cause & trigger:** Conflicting uncommitted entries truncated via `DeleteRange` remain hashed into `s.checksum`, triggering false corruption errors at the next checkpoint (or poisoning followers if promoted to leader).
   - **Confirmation:** Reproduced via `go test ./verifier` ([`TestAudit_WAL5_VerifierFalsePositiveOnTailTruncation`](raft-comparison-repros/hashicorp/raft_wal_verifier_audit_repro_test.go#L13)).
6. **[HIGH] `hashicorp/raft` — `installSnapshot()` fails to transition `Candidate` to `Follower` on same-term `InstallSnapshot` (violates Raft §5.2; removed/demoted candidate loops in `runCandidate()` forever)**
   - **Location:** `raft.go:1857-1875` (contrasted with `appendEntries` at `raft.go:1480-1485`).
   - **Cause & trigger:** `installSnapshot()` checks `if req.Term > r.getCurrentTerm()` rather than `req.Term > currentTerm || state != Follower`. A `Candidate` receiving a same-term `InstallSnapshot` installs it while remaining `Candidate`, and if removed/demoted by the snapshot loops in `runCandidate()` indefinitely bumping its term (`runCandidate()` never checks `hasVote`).
   - **Confirmation:** Reproduced via `go test` ([`TestAudit_RAFT1_InstallSnapshotSameTermLeavesCandidateInCandidateState`](raft-comparison-repros/hashicorp/raft_audit_repro_test.go#L141)): removed candidate stayed `Candidate` and bumped term `2 -> 4`.
7. **[HIGH] `hashicorp/raft` — `verifyFuture.vote()` blocks forever on full `r.verifyCh` during `Shutdown()`, deadlocking `Shutdown().Error()`**
   - **Location:** `future.go:274-293`, `api.go:652`, `replication.go:139,431`.
   - **Cause & trigger:** With >64 pending `VerifyLeader()` futures, `leaderLoop` (sole reader of `verifyCh`) exits on `Shutdown()`, while in-flight replication goroutines tracked by `routinesGroup` block permanently on `v.notifyCh <- v` with no `select` on `shutdownCh`.
   - **Confirmation:** Reproduced via `go test` ([`TestAudit_RAFT2_VerifyLeaderShutdownDeadlock`](raft-comparison-repros/hashicorp/raft_audit_repro_test.go#L236)): `leader.Shutdown().Error()` hung permanently.
8. **[HIGH] `hashicorp/raft` — `restoreUserSnapshot()` aborts in-flight `Apply` futures with `ErrAbortedByRestore` before writing/validating the snapshot**
   - **Location:** `raft.go:1124-1165`, `api.go:50-53`.
   - **Cause & trigger:** If `snapshots.Create`, `io.Copy`, size verification, or `sink.Close` fails, already-aborted `Apply` entries remain in `r.logs`, replicate, commit, and apply to followers (and later the leader) despite returning `ErrAbortedByRestore`.
   - **Confirmation:** Reproduced via `go test` ([`TestAudit_RAFT3_FailedRestoreStillCommitsAbortedApply`](raft-comparison-repros/hashicorp/raft_audit_repro_test.go#L370)): both follower and leader FSMs applied `"ghost-write"` after `ErrAbortedByRestore`.
9. **[MEDIUM-HIGH] `hashicorp/raft` — `pipelineDecode()` ignores `ready.Error()` and calls `s.setLastContact()` on failed/timed-out pipeline RPCs, falsely extending the leader lease**
   - **Location:** `replication.go:539-562`, `net_transport.go:836-855`.
   - **Cause & trigger:** On partition/EOF/timeout, `ready.Response()` is zeroed (`Term: 0, Success: false`); `pipelineDecode()` never checks `ready.Error()` and executes `s.setLastContact()` before checking `!resp.Success`.
   - **Confirmation:** Reproduced via `go test` ([`TestAudit_RAFT4_PipelineDecodeUpdatesLastContactOnRPCError`](raft-comparison-repros/hashicorp/raft_audit_repro_test.go#L502)): `lastContact` jumped `+5.12s` on `EOF`.
10. **[MEDIUM] `hashicorp/raft` — `inmemPipeline.decodeResponses()` panics with nil-interface type assertion on RPC error responses**
    - **Location:** `inmem_transport.go:283-286`, `raft.go:1395`.
    - **Confirmation:** Reproduced via `go test` ([`TestAudit_RAFT5_InmemPipelineNilResponsePanic`](raft-comparison-repros/hashicorp/raft_audit_repro_test.go#L689)).
11. **[MEDIUM] `hashicorp/raft` — `LeadershipTransfer` + `pipelineReplicate` spins tightly flooding empty pipelined `AppendEntries` RPCs**
    - **Location:** `raft.go:1000-1014`, `replication.go:484-491`.
    - **Confirmation:** Reproduced via `go test` ([`TestAudit_RAFT6_LeadershipTransferPipelineTightSpin`](raft-comparison-repros/hashicorp/raft_audit_repro_test.go#L588)): 16 empty pipelined RPCs during a single 40 ms follower write.

---

### 4.3 `tikv/raft-rs`

*Audited commit: `b7a2521ac2fb5a68fab382eb62145f29ae1f4163`. Deduplicated against full REST export of all 597 open+closed issues/PRs on `tikv/raft-rs`. All 10 bugs reproduced via `cargo test`.*

1. **[CRITICAL] `ReadOnlyOption::Safe` serves stale reads without quorum on a removed or demoted-to-learner leader via `is_singleton()`** *(Fixed in `etcd-io/raft#534`, never filed or fixed in `tikv/raft-rs`.)*
   - **Location:** `src/quorum/joint.rs:75-79`, `src/tracker.rs:243-247`, `src/raft.rs:980, 1004-1011`.
   - **Cause & trigger:** `is_singleton()` checks `outgoing.is_empty() && incoming.len() == 1` without checking whether `self.id ∈ incoming`. After `RemoveNode(self)` or `AddLearnerNode(self)` in a 2-node cluster, the still-`Leader` node answers `ReadOnlyOption::Safe` immediately with stale `committed` and zero heartbeats after the remaining voter elected itself and committed newer entries.
   - **Confirmation:** Reproduced via `cargo test` ([`repro_bug1a`](raft-comparison-repros/raft-rs/audit_reproducers.rs#L106), [`repro_bug1b`](raft-comparison-repros/raft-rs/audit_reproducers.rs#L170)) for both removed and demoted-to-learner leaders.
2. **[CRITICAL] Joint-consensus follower crash between persisting entries and `HardState.commit` allows election in `C_old` and divergent commits (State-Machine Safety violation)** *(Filed on `etcd-io/raft#558`, unfiled and live on `tikv/raft-rs` HEAD.)*
   - **Location:** `src/raft.rs:1638-1650` (`Raft::hup`), `src/lib.rs:334-362`, `src/raw_node.rs:514-519`.
   - **Cause & trigger:** `hup()` scans for unapplied conf changes only in `[applied + 1, committed + 1)`. A follower that persisted `[enter_joint, leave_joint, data]` and crashed before persisting `HardState.commit` (`must_sync` is `false` on commit-only updates) restarts in `C_old` with empty `[applied+1, committed+1)`, wins an election in `C_old`, and commits a divergent entry at the same index already committed in `C_new`.
   - **Confirmation:** Reproduced via `cargo test` ([`repro_bug2_joint_consensus_crash_split_brain`](raft-comparison-repros/raft-rs/audit_reproducers.rs#L229)): divergent committed entries at index 5.
3. **[HIGH] `RaftLog::maybe_persist` + `RawNode::advance_append_async` falsely advances `persisted` past an unpersisted truncating `Ready`**
   - **Location:** `src/raft_log.rs:555-568`, `src/raw_node.rs:626-652, 706-708`.
   - **Cause & trigger:** Across three pipelined async Readies (`rd1` -> truncating `rd2` -> `rd3` matching `rd1`'s term at index 3), `on_persist_ready(1)` reads `rd3`'s in-memory `store.term(3)` and advances `persisted = 3` before `rd2`/`rd3` are durable.
   - **Confirmation:** Reproduced via `cargo test` ([`repro_bug3_async_ready_maybe_persist_premature_advance`](raft-comparison-repros/raft-rs/audit_reproducers.rs#L389)).
4. **[HIGH] `handle_transfer_leader` resets `self.election_elapsed = 0`, bypassing `check_quorum` and serving stale `ReadOnlyOption::LeaseBased` reads**
   - **Location:** `src/raft.rs:2046-2049, 1200-1215`.
   - **Confirmation:** Reproduced via `cargo test` ([`repro_bug4_transfer_leader_resets_election_elapsed_breaks_lease_read`](raft-comparison-repros/raft-rs/audit_reproducers.rs#L499)).
5. **[HIGH] `PreCandidate` accepts stale granted `MsgRequestPreVoteResponse` with `m.term == self.term`, defeating PreVote and disrupting a healthy leader**
   - **Location:** `src/raft.rs:1469-1499, 2432-2446`.
   - **Confirmation:** Reproduced via `cargo test` ([`repro_bug5_stale_prevote_response_disrupts_cluster`](raft-comparison-repros/raft-rs/audit_reproducers.rs#L589)).
6. **[HIGH] `step_leader` (`MsgPropose`) leaks `pending_conf_index` on `ProposalDropped` AND checks `cc.changes.is_empty()` instead of `cc.leave_joint()`**
   - **Location:** `src/raft.rs:2186-2224`, `proto/src/confchange.rs:134-150`.
   - **Confirmation:** Reproduced via `cargo test` ([`repro_bug6a`](raft-comparison-repros/raft-rs/audit_reproducers.rs#L696), [`repro_bug6b`](raft-comparison-repros/raft-rs/audit_reproducers.rs#L767)).
7. **[MEDIUM-HIGH] `RawNode::advance()` / `advance_apply()` immediately panics on the first `Ready` after restarting with `config.applied > committed`**
   - **Location:** `src/raft.rs:395-399`, `src/raw_node.rs:663-668, 712-714`, `src/raft_log.rs:328-336`.
   - **Cause & trigger:** PR `#537` permitted startup with `applied > committed`, but `advance()`/`advance_apply()` unconditionally calls `applied_to(commit_since_index)` which panics (`fatal!`) whenever `applied > committed`.
   - **Confirmation:** Reproduced via `cargo test` ([`repro_bug7_restart_with_applied_gt_committed_panics_on_first_advance`](raft-comparison-repros/raft-rs/audit_reproducers.rs#L828)).
8. **[MEDIUM-HIGH] `Raft::become_leader()` panics (`assert_eq!(last_index, self.raft_log.persisted)`) on a dynamically-formed singleton voter with an unpersisted entry**
   - **Location:** `src/raft.rs:1321-1328`, `src/raw_node.rs:500-508`.
   - **Confirmation:** Reproduced via `cargo test` ([`repro_bug8_become_leader_panics_on_singleton_with_unpersisted_entry`](raft-comparison-repros/raft-rs/audit_reproducers.rs#L885)).
9. **[MEDIUM] `RaftLog::applied_index_upper_bound()` overflows on `max_apply_unpersisted_log_limit = NO_LIMIT` (`u64::MAX`)**
   - **Location:** `src/raft_log.rs:460-465` (`self.persisted + self.max_apply_unpersisted_log_limit`).
   - **Cause & trigger:** Panics in debug builds; wraps to `persisted - 1` in `--release` builds, permanently stalling `next_entries()` once `persisted >= 1`.
   - **Confirmation:** Reproduced in both debug and `--release` via `cargo test` ([`repro_bug9_max_apply_unpersisted_log_limit_no_limit_overflow`](raft-comparison-repros/raft-rs/audit_reproducers.rs#L983)).
10. **[MEDIUM] `MemStorageCore::compact()` rewinds `first_index`/`last_index` on `compact(last_index + 1)` and breaks `Storage::term(first_index - 1)` contract, crashing `Raft` and `MemStorage::snapshot()`**
    - **Location:** `src/storage.rs:223-235, 261-285, 294-312, 478-493`.
    - **Confirmation:** Reproduced via `cargo test` ([`repro_bug10a`](raft-comparison-repros/raft-rs/audit_reproducers.rs#L1032), [`repro_bug10b`](raft-comparison-repros/raft-rs/audit_reproducers.rs#L1059)).

---

### 4.4 `databendlabs/openraft`

*Audited commit: `d6fef4968a6a1be1109643f4c64d179659f3e149`. Core consensus seams (persist-before-send, PreVote/Vote/Lease, relaxed ReadIndex, leadership transfer, joint consensus `QuorumIntersection`, snapshot streaming v2) were verified clean on HEAD; 6 confirmed unfiled bugs remain across linearizer/timer/storage-example/legacy seams, all reproduced via `cargo test`.*

1. **[HIGH] Queued linearizable reads hang forever (`Duration::MAX`) or fail with contradictory `QuorumNotEnough { cluster: "[{0}]", got: {0} }` when membership shrinks to self-quorum**
   - **Location:** `openraft/src/core/raft_core.rs:522-525, 1179-1207` (`process_pending_reads`), `openraft/src/proposer/leader.rs:320-340`.
   - **Cause & trigger:** Reads queued in `pending_reads` while peer `1` is slow/unreachable wait on `last_quorum_acked_stamp() >= min_quorum_acked_at`. Shrinking `{0, 1} -> {0}` sets `self_quorum = true` and closes peer `1`'s stream so `update_clock()` never runs again; `process_pending_reads()` never checks `lh.leader.is_self_quorum()`, stranding `Duration::MAX` reads forever even while new reads succeed immediately.
   - **Confirmation:** Reproduced via `cargo test` on both `TokioRuntime` and `SimRuntime` ([`repro_pending_reads_stranded_on_self_quorum_transition`](raft-comparison-repros/openraft/audit_reproducers.rs#L12)).
2. **[HIGH] `RaftCore::handle_get_linearizer` panics on unchecked `now - max_quorum_ack_age` (`Instant` underflow), crashing `RaftCore`**
   - **Location:** `openraft/src/core/raft_core.rs:540-541` (contrasted with `now.checked_add(wait_timeout)` at line 559).
   - **Cause & trigger:** Calling `get_read_linearizer(ReadPolicy::LeaseRead)` with large `election_timeout_max` (permitted by `Config::validate()`) or shortly after boot on 0-epoch clocks (Windows/WASM/Sim) underflows `Instant` and returns `Err(RaftError::Fatal(Fatal::Panicked))`.
   - **Confirmation:** Reproduced via `cargo test --features rt-sim` ([`repro_lease_read_instant_underflow_crashes_raft_core`](raft-comparison-repros/openraft/audit_reproducers.rs#L85), plus overflow checks [`repro_lease_read_state_instant_overflow_panics`](raft-comparison-repros/openraft/audit_reproducers.rs#L154) & [`repro_leader_is_lease_valid_instant_overflow_panics`](raft-comparison-repros/openraft/audit_reproducers.rs#L180)).
3. **[MEDIUM] `Wait::metrics()` panics on `Instant` overflow for `Some(Duration::MAX)` across all platforms (including default `TokioRuntime`)**
   - **Location:** `openraft/src/metrics/wait.rs:59-63` (`C::now() + timeout`, reachable via `Linearizer::try_await_ready(_, Some(Duration::MAX))`).
   - **Confirmation:** Reproduced via `cargo test` on both `TokioRuntime` and `SimRuntime` ([`repro_wait_metrics_duration_max_panics`](raft-comparison-repros/openraft/audit_reproducers.rs#L136)).
4. **[MEDIUM] `examples/log-fjall`: `truncate_after(u64::MAX)` wraps `u64::MAX + 1` to `0` in `--release`, wiping the entire Raft log (`purge` also overflows and overwrites `LastPurged` backwards)**
   - **Location:** `examples/log-fjall/src/lib.rs:218-255`.
   - **Confirmation:** Reproduced in both debug and `--release` via `cargo test` ([`repro_truncate_after_u64_max_overflow_or_wipes_log`](raft-comparison-repros/openraft/audit_reproducers.rs#L212), [`repro_purge_u64_max_and_backwards_overwrite`](raft-comparison-repros/openraft/audit_reproducers.rs#L237)): release build wiped all log entries.
5. **[MEDIUM] `openraft-legacy`: `ChunkedSnapshotReceiver::install_snapshot` overwrites active snapshot transfer without checking `req.vote >= local_vote`**
   - **Location:** `legacy/src/network_v1/receiver/chunked_snapshot_receiver.rs:120-178`.
   - **Cause & trigger:** A delayed chunk 0 (`offset: 0, done: false`) from a deposed lower-term leader resets `*streaming`, aborting the current leader's in-flight snapshot with `SnapshotMismatch`.
   - **Confirmation:** Reproduced via `cargo test -p openraft-legacy` ([`repro_stale_vote_offset_zero_destroys_active_snapshot_transfer`](raft-comparison-repros/openraft/audit_reproducers.rs#L263)).
6. **[LOW] `openraft-membership`: `ThresholdMembershipFields` omits `#[serde(rename = "ThresholdMembership")]`, breaking RON `struct_names(true)` deserialization**
   - **Location:** `membership/src/threshold/threshold_membership.rs:277-288`.
   - **Confirmation:** Reproduced via `cargo test -p openraft-membership` ([`repro_threshold_membership_ron_struct_names_fails`](raft-comparison-repros/openraft/audit_reproducers.rs#L378)).

---

### 4.5 `baidu/braft`

*Audited commit: `ab0017f0b98d429138d83a04d3ed351197d671a9`. Deduplicated against full REST exports of all 523 open+closed issues/PRs and 1,052 comments plus open PR diffs (`#371`, `#386`, `#447`, `#522`). Self-contained bugs verified via standalone C++ reproducers.*

1. **[CRITICAL] `LogManager::set_disk_id()` refuses to lower `_disk_id`, and `ResetClosure`/`TruncatePrefixClosure` never update `_disk_id` — Election Safety violation & premature eviction of unflushed entries**
   - **Location:** `src/braft/log_manager.cpp:192-211, 551, 576-619, 801-821`.
   - **Cause & trigger:** After suffix truncation (`(5, 2) -> (1, 1)`), `if (disk_id < _disk_id) return;` leaves `_disk_id` permanently stuck at phantom `(5, 2)`. Election handlers query `last_log_id(true)` returning `(5, 2)`, letting the follower win votes over peers with newer committed logs (violating Raft §5.4.1), while `set_applied_id` computes `min(_disk_id, _applied_id)` and prematurely evicts unflushed entries from `_logs_in_memory`.
   - **Confirmation:** Reproduced via standalone C++ harness ([`verify_bugs.cpp` Repro 1](raft-comparison-repros/braft/verify_bugs.cpp#L143)).
2. **[CRITICAL] `NodeImpl::get_leader_lease_status()` + `LeaderLease::renew()` + `Replicator::start()` TOCTOU flips `LeaderLease` directly from `LEASE_NOT_READY` to `LEASE_VALID` before commit/apply (Linearizability violation)**
   - **Location:** `src/braft/node.cpp:3432-3476`, `src/braft/lease.cpp:33-83`, `src/braft/replicator.cpp:147`.
   - **Cause & trigger:** A reader preempted after seeing `LEASE_SUSPECT` resumes after a step-down and re-election where `Replicator::start()` pre-initialized `last_rpc_send_timestamp = now`; calling `_leader_lease.renew(now)` transitions `NOT_READY` -> `LEASE_VALID` before the new term commits or applies prior entries, serving stale reads.
   - **Confirmation:** Reproduced via standalone C++ harness ([`verify_bugs.cpp` Repro 2](raft-comparison-repros/braft/verify_bugs.cpp#L158)).
3. **[CRITICAL] `NodeImpl::last_leader_active_timestamp()` assumes `_server_id ∈ conf` (`peers.size() / 2`), computing quorum − 1 when leader removes itself (simultaneous dual valid `LeaderLease`s)**
   - **Location:** `src/braft/node.cpp:3624-3648`.
   - **Cause & trigger:** Excluding self from `peers` without adjusting quorum target makes `N=1` (`C_new = {B}`) return `monotonic_time_ms()` even if `B` is dead, `N=2` return 1-of-2, and `N=3` return 1-of-3 — allowing a removed leader and the newly elected leader to hold valid leases simultaneously.
   - **Confirmation:** Reproduced via standalone C++ harness ([`verify_bugs.cpp` Repro 3](raft-comparison-repros/braft/verify_bugs.cpp#L180)): `N=1/2/3` all returned live timestamps with minority/zero acks.
4. **[CRITICAL] `NodeImpl::elect_self()` omits `_state == STATE_CANDIDATE` ABA check after unlock/lock AND broadcasts `RequestVote` before persisting `set_term_and_votedfor` without stepping down on failure**
   - **Location:** `src/braft/node.cpp:1705-1750` (and analogous shutdown ABA in `handle_request_vote_request`, `node.cpp:2213-2260`).
   - **Cause & trigger:** Same-term state change during `lck->unlock()` triggers `CHECK(_state == STATE_CANDIDATE)` `SIGABRT`; persistence failure after `request_peers_to_vote` leaves the node `STATE_CANDIDATE` with live `RequestVote(T+1)` RPCs in flight and empty `_voted_id`, enabling double-voting in term `T+1`.
5. **[CRITICAL] Four unfiled WAL & `RaftMeta` power-loss durability gaps (`Segment::truncate`, `Segment::unlink`, `ProtoBufFile::save`, `Segment::close`, `Segment::load`)** *(Distinct from `#254`, PR `#371`, PR `#543`.)*
   - **Locations:** `src/braft/log.cpp:290, 310-316, 369, 553-557, 591-623, 649-664`; `src/braft/protobuf_file.cpp:71-85`.
   - **Gaps:** (a) `Segment::truncate`/`unlink` omit both parent-dir `fsync` after `rename` and `raft_fsync(_fd)` after `ftruncate`; (b) `ProtoBufFile::save` (backing `raft_meta` `(term, votedFor)`) omits parent-dir `fsync` after `rename`; (c) `Segment::close` guards `fsync` with strict `_last_index > _first_index`, skipping fsync on single-entry `>= 8 MB` segments; (d) `Segment::load` skips `data_checksum` on `ENTRY_TYPE_DATA`, silently drops corrupt `ENTRY_TYPE_CONFIGURATION` entries even when `raft_recover_log_from_corrupt == false`, and omits `fsync` after tail `ftruncate`.
6. **[HIGH] Follower log compaction past leader `_next_index` (or concurrent snapshot truncation) triggers permanent `LOG(FATAL)` crash loop / infinite livelock — even in default non-pipelined mode and even with PR `#447`**
   - **Location:** `src/braft/log_manager.cpp:309-313, 356-386`, `src/braft/replicator.cpp:444-465`.
   - **Cause & trigger:** Exact analog of `jankifier` Bug #16: when a follower compacts past the leader's probe index, the leader backs off to `1` and resends `[1..65]`; `check_and_resolve_conflict` sees `unsafe_get_term(1) == 0 != 1` and calls `unsafe_truncate_suffix(0)` (`LOG(FATAL)` crash loop).
7. **[HIGH] `change_peers()` / `remove_peer()` / `CliServiceImpl::change_peers()` fail to reject empty `new_conf`, causing persistent WAL `CHECK` crash loop / bricked cluster**
   - **Location:** `src/braft/node.cpp:885-890`, `src/braft/cli_service.cpp:290-325`, `src/braft/replicator.cpp:620-622`.
8. **[HIGH] `SegmentLogStorage::list_segments()` performs unsigned `size_t` underflow OOB read before `dirent::d_name` on every startup (`"."` and `".."`)**
   - **Location:** `src/braft/log.cpp:1008-1013` (`strlen(".") - strlen(".tmp")` underflows to `SIZE_MAX - 2`).
   - **Confirmation:** Reproduced via standalone C++ harness ([`check_list_segments_underflow`](raft-comparison-repros/braft/verify_bugs.cpp#L110)): `ptr - d_name = -3`.
9. **[HIGH] `PeerId::parse()` has an unbounded `sscanf("%[^:]", ip_str)` stack buffer overflow on untrusted RPC fields (and accepts negative `role`)**
   - **Location:** `src/braft/configuration.h:74-86` (`char ip_str[64]`).
   - **Confirmation:** Reproduced via standalone C++ harness ([`check_peerid_parse_overflow`](raft-comparison-repros/braft/verify_bugs.cpp#L125)): `__stack_chk_fail` `SIGABRT`.
10. **[MEDIUM-HIGH] `change_readonly_config()` uses `&&` instead of `||`, and `check_majority_nodes_readonly()` overwrites `_conf.conf` result with `_conf.old_conf`**
    - **Location:** `src/braft/node.cpp:3386-3424`.
11. **[MEDIUM-HIGH] `transfer_leadership_to()` / `handle_timeout_now_request()` allow transferring leadership to a `WITNESS` when `FLAGS_raft_enable_witness_to_leader == false`**
    - **Location:** `src/braft/node.cpp:544-552, 1092-1140, 1189-1235`, `src/braft/replicator.cpp:633`.
12. **[MEDIUM] Three additional confirmed unfiled bugs in `baidu/braft`**
    - **`AppendEntriesCache` ignores constructor `version` (`src/braft/node.h:412-414`):** hardcodes `_cache_version(0)`, defeating the timer ABA guard at `node.cpp:3048`.
    - **`LocalDirReader::read_file_with_meta()` leaks `_is_reading = true` on `size() < 0` (`src/braft/file_reader.cpp:104-107`):** causes infinite `EAGAIN` retry loop in `RemoteFileCopier`.
    - **`SnapshotExecutor::do_snapshot()` underflows `_running_jobs` to `-1` on `on_snapshot_save()` failure (`src/braft/snapshot_executor.cpp:178-186`):** unfixed even in open PR `#522`.
