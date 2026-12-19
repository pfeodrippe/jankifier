# io.github.jankifier/raft

A production Raft consensus library written in jank whose real implementation is mechanically proved in Lean 4 via `jank2lean` (standard axioms `propext`, `Classical.choice`, `Quot.sound` only, zero `sorry`), with **zero Lean dependency at runtime**.

## Coordinates (Clojars)

```clojure
;; deps.edn
{:deps {io.github.jankifier/raft {:mvn/version "0.1.0"}}}
```

## Features (All Proved in Lean 4)
- **Core Consensus & Dynamic Membership (§4.1 + 2015 erratum):** Election Safety, One Sender per Term, Log Matching, Leader Append-Only, Leader Completeness, State Machine Safety, Snapshot Safety, Client Deduplication, single-server add/remove peer safety & bounded liveness, and unbounded weak-fairness liveness.
- **Zero-EDN Binary Codec (`raft.bin`, `raft.codec`):** Big-endian binary TLV + IEEE CRC32 framing on both wire and WAL, proved byte-level round-trip, malformed rejection, exact byte bounds, and single-pass $O(L)$ decode progress.
- **Durable Storage (`raft.wal`, `raft.durable`, `raft.storage`):** Incremental checksummed WAL + atomic `write`→`fsync`→`rename`→`fsync(dir)` snapshots with POSIX disk crash proofs.
- **Hardened Transport (`raft.tcp`, `raft.tls`, `raft.transport`, `raft.wire`):** Batched `poll()`, bounded timeouts, 4 MiB frame caps, mTLS + cluster token auth, reconnect backoff.
- **Production Extensions (`raft.protocol`, `raft.ops`, `raft.fast`, `raft.sm`, `raft.metrics`, `raft.cli`):** PreVote (§9.6), ReadIndex (§6.4), chunked `InstallSnapshot`, `TimeoutNow` (§3.10), non-voting learners, batched appends & pipelining, $O(1)$ indexed log lookup, deterministic KV state machine with Elle linearizability, Prometheus metrics, and standalone OS-process node CLI.

## Building the Clojars Artifacts

```bash
./build-package.sh
# Produces target/raft-0.1.0.jar and target/raft-proofs-0.1.0.jar
```
