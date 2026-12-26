# RAFT_COMPARISON.md — Cross-Implementation Raft Audit

A technical comparison of `jankifier` (`raft/` + `db/`, see [PROOFS.md](PROOFS.md) and [raft/BUGS_FOUND_BY_LEAN.md](raft/BUGS_FOUND_BY_LEAN.md)) against five widely deployed production Raft implementations:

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
| **1. PreVote joining-node deadlock** | Membership check removed in `raft.protocol/pre-vote-grant-condition?` (`raft-prevote-joining-node-grants`, DST seed `258`). | Explicitly lets learners/lagging peers cast votes (`raft/raft.go`); `inLease` + `checkQuorum` guards (`etcd#8498`, `#8499`). | Added in PR `#530` (v1.7.0); hit voter-set mismatch bug **`raft#762`**. | Ported `etcd/raft` learner-can-vote + `in_lease` rejection. | Historically omitted PreVote (used `Vote` + lease); added optional `enable_pre_vote` in PR **`#868`**. | `handle_pre_vote_request` omits `_conf.contains` (`braft#303`); hit lease/reboot issues `braft#154`, `#365`. |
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
  - **`databendlabs/openraft`**: Deliberately omitted PreVote for years (relying on `Vote` + `LeaderLease`) before adding optional `Config::enable_pre_vote` in PR **`#868`**.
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

1. **Unintentional bugs cluster at the exact seams formal proofs & DST expose:** Every major seam `jankifier` formally closed—`:seq`-isolated ReadIndex (`etcd/raft#392`, `raft-rs#600`), applied-before-read-return (`hashicorp/raft#764`), synced double-crash torn-tail repair (`etcd#22709`), directory `fsync` on snapshot/log rename (`hashicorp/raft#229/#745`), PreVote receiver-side membership independence (`etcd/raft`, `braft#303`, `hashicorp/raft#762`), cross-layer storage-copy promotion barriers (`tikv#11475/#11746`), and redirect-livelock round-robin fallback (`etcd#8828`, `client-go#1169`)—has caused real production incidents in battle-tested Go, Rust, and C++ Raft implementations.
2. **Conscious production relaxations have explicit, nameable assumptions:** Where production Raft engines intentionally differ from `jankifier`'s strictest proved invariants, they do so for four concrete reasons—**LeaseRead** (0-RTT reads assuming bounded clock drift), **async/optional WAL flush** (higher IOPS assuming replication or backend flush callbacks), **decoupled async snapshot apply** (non-blocking heartbeats requiring an explicit cross-layer barrier), and **Joint Consensus** (atomic multi-node rebalancing at higher proof/state complexity). Documenting and proving the exact preconditions of those relaxations—rather than letting them creep in implicitly—is what turns a fast Raft engine into a trustworthy one.
