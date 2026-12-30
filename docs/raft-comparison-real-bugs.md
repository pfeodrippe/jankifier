# Raft bugs worth reporting upstream

This is the short version of [raft-comparison.md](raft-comparison.md): the findings that still stood
after each one was checked again, with corrected severities. Where the two files disagree, this one
is right.

- **Checked again:** the 30 findings marked CRITICAL or HIGH. Eleven are worth filing (below, with
  two that are the same bug in two projects under one number), eight are real but minor (at the end),
  and eleven were dropped. Findings marked MEDIUM-HIGH or lower were not checked again and are not
  here.
- **How they were found:** by reading upstream code with a checklist taken from our proofs. No
  theorem was run against upstream code, so call it "an audit guided by our proofs", not "found by
  our proofs".
- **Upstream on 2026-12-30:** none of these is fixed. etcd and openraft have moved since the audit,
  but the code in question has not changed. Searches found no existing report of these, apart from
  the related issues named below.
- **Status:** nothing has been filed yet.

| # | Project | What goes wrong | Severity |
| --- | --- | --- | --- |
| [1](#1-raft-wal-refuses-every-write-after-a-restart) | hashicorp/raft-wal | After a restart at the wrong moment, the log refuses every write, for good | **High** |
| [2](#2-raft-wal-returns-entries-nobody-wrote) | hashicorp/raft-wal | After two power losses, the log returns corrupt entries with no error | **High**, rare |
| [3](#3-raft-rs-a-removed-leader-answers-reads-with-old-data) | tikv/raft-rs | A removed leader answers "safe" reads with old data | **High**, not in TiKV by default |
| [4](#4-raft-rs-two-nodes-apply-different-entries-after-a-crash-in-a-membership-change) | tikv/raft-rs | A crash during a membership change makes two nodes apply different entries | **High**, rare |
| [5](#5-hashicorpraft-aborted-writes-are-applied-anyway) | hashicorp/raft | After a failed restore, writes reported as aborted are applied anyway | Medium |
| [6](#6-hashicorpraft-shutdown-hangs) | hashicorp/raft | `Shutdown()` hangs with more than 64 `VerifyLeader` calls pending | Medium |
| [7](#7-openraft-reads-hang-when-the-cluster-shrinks-to-one-voter) | openraft | Queued reads hang when the cluster shrinks to one voter | Medium |
| [8](#8-etcdraft-and-raft-rs-an-old-prevote-reply-starts-an-election) | etcd-io/raft, raft-rs | A late PreVote reply starts an election that PreVote should prevent | Low |
| [9](#9-etcd-a-leftover-0tmp-can-stop-a-member-from-starting) | etcd | A leftover `0.tmp` can stop a member from starting | Low, narrow |
| [10](#10-braft-report-privately) | braft | Reported privately first | - |

Test files are in [raft-comparison-repros](raft-comparison-repros/README.md), which says where to copy
each one and how to run it.

## 1. raft-wal refuses every write after a restart

**Report this one first.** It needs no crash and is the easiest to hit.

When an append fills a segment, raft-wal seals it, then rotates to a new one in the background. If
the process stops in between, `WAL.Open()` takes the sealed segment as the current one and never
checks that it is sealed. Every `StoreLog` from then on returns `segment is sealed`, however many
times the process restarts.

- **Where:** `wal.go:138-172` (`Open`), `wal.go:580-608` (`runRotate`), at `8f01f25`.
- **How likely:** a clean `Close()` right after the append that fills the segment broke 150 of 150
  logs through the public API.
- **Reproduce:** `TestAudit_WAL1_OpenSealedTailBricksWAL`. With random power losses instead, the
  [determinismo workload](raft-comparison-repros/determinismo/README.md) hits it in about half of its
  timelines with 64 KiB segments.
- **Related:** PR #76 touches the same area but does not fix this.

## 2. raft-wal returns entries nobody wrote

After a torn write, `recoverTail()` moves the end of the log back but leaves the torn frames in the
file. If a second, shorter write is also torn, on top of them, recovery finds an old frame after the
new commit frame. It takes that as proof that the commit is good and skips its checksum. The log then
returns corrupt entries with a nil error.

- **Where:** `segment/writer.go:187-237`, at `8f01f25`.
- **How likely:** rare. It needs two power losses, and the second write's end must line up with a
  frame boundary of the first. Random batch sizes never hit it (0 of 136 timelines); a workload that
  picks the sizes does, in under a minute.
- **Reproduce:** this is the hard one to reproduce, so it has a
  [determinismo workload](raft-comparison-repros/determinismo/README.md): the real library on ext4,
  with real power losses, and a recorded failure that replays exactly. There is also a unit test,
  `TestAudit_WAL2_DoubleCrashCRCBypass`.
- **Fix tried:** always checking the last commit's checksum
  ([patch](raft-comparison-repros/determinismo/raft-wal/patches/verify-crc.patch)). With it the
  workload finds nothing (0 of 67 and 0 of 61 timelines) and upstream's `segment` tests pass. The unit
  test also shows a second path, where recovery falls back to the previous commit without checking it;
  the patch does not cover that one.

## 3. raft-rs: a removed leader answers reads with old data

`ReadOnlyOption::Safe` skips the quorum check when the cluster has one voter, without checking that
the voter is this node. In a two-node cluster, a leader that was removed or demoted to learner still
answers reads at once, while the other node has become leader and committed newer writes.

- **Where:** `src/quorum/joint.rs:75-79`, `src/raft.rs:1004-1011`, at `b7a2521`.
- **How likely:** it needs a two-node cluster that removes or demotes its leader. TiKV blocks that by
  default.
- **Reproduce:** `repro_bug1a_…` and `repro_bug1b_…` in `raft-rs/audit_reproducers.rs`.
- **Related:** the same bug as etcd-io/raft#534, fixed there by #536. Cite both.

## 4. raft-rs: two nodes apply different entries after a crash in a membership change

A follower saves the entries that enter and leave a joint configuration, then crashes before saving
the new commit index. After the restart it still uses the old configuration, and nothing stops it from
starting an election there. It can win with the old majority and commit a different entry at an index
the new configuration already committed.

- **Where:** `src/raft.rs:1638-1650` (`hup`), `src/raw_node.rs:514-519`, at `b7a2521`.
- **How likely:** rare: a crash at that exact point, then an election won in the old configuration.
- **Reproduce:** `repro_bug2_joint_consensus_crash_split_brain`.
- **Related:** the same bug as etcd-io/raft#558, still open, with a proposed fix in #561. Cite it.
  determinismo's own `etcd-raft-joint` example shows the etcd version in a running cluster. On a Mac it
  needs the `macos-holds-and-bundles` branch, where it failed in 4 of 4 timelines with the crash and 0
  of 4 without it.

## 5. hashicorp/raft: "aborted" writes are applied anyway

`Restore()` first fails all pending `Apply` calls with `ErrAbortedByRestore`, and only then writes and
checks the snapshot. If that step fails, the aborted entries are still in the log. They are replicated
and applied, although the caller was told they were not.

- **Where:** `raft.go:1124-1165` (`restoreUserSnapshot`), at `dd4346d`. `api.go:50-53` documents the
  error.
- **How likely:** it needs a user restore that fails while writes are pending.
- **Reproduce:** `TestAudit_RAFT3_FailedRestoreStillCommitsAbortedApply`.

## 6. hashicorp/raft: `Shutdown()` hangs

`VerifyLeader` results go through a channel that holds 64. On shutdown the only reader stops, and the
replication goroutines block forever trying to send. `Shutdown().Error()` waits for those goroutines
and never returns.

- **Where:** `future.go:274-293`, `replication.go:139,431`, at `dd4346d`.
- **How likely:** it needs more than 64 `VerifyLeader` calls pending at shutdown.
- **Reproduce:** `TestAudit_RAFT2_VerifyLeaderShutdownDeadlock`.

## 7. openraft: reads hang when the cluster shrinks to one voter

A linearizable read waits in a queue for a quorum to answer. If the cluster shrinks from two voters to
one while it waits, the leader alone is the quorum, but nothing checks the queue against that. The
read waits until its timeout, or forever without one, while new reads work.

- **Where:** `openraft/src/core/raft_core.rs`, `process_pending_reads` (1179-1207 at `d6fef49`; the
  same logic is still there at `b47dda5`).
- **Reproduce:** `repro_pending_reads_stranded_on_self_quorum_transition`.

## 8. etcd/raft and raft-rs: an old PreVote reply starts an election

A granted PreVote reply carries the next term. A node that is asking for pre-votes also accepts a late
reply from an earlier round, which carries the current term, and counts it. It then starts a real
election against a healthy leader. No data is at risk: the cost is one unnecessary election, which is
what PreVote exists to prevent.

- **Where:** `raft.go:1097-1133` and `raft.go:1688-1703` in etcd-io/raft at `2acdff9`;
  `src/raft.rs:1469-1499` and `src/raft.rs:2432-2446` in raft-rs at `b7a2521`.
- **Reproduce:** `TestAuditStalePreVoteRespDisruptsLeader` and
  `repro_bug5_stale_prevote_response_disrupts_cluster`.

## 9. etcd: a leftover `0.tmp` can stop a member from starting

`cut()` prepares the next WAL segment in `0.tmp`, then renames it. After a crash between the two, etcd
reuses the old `0.tmp` without emptying it, so old bytes can follow the new ones.

**The original document calls this critical; it is not.** With realistic hard states, 335 of 432 cases
opened normally, and etcd's own startup repair fixed the other 97 with nothing lost. A member fails to
start only when all of this happens:

1. A follower crashes in the middle of `cut()`.
2. It restarts in the same term, and its first save has entries but no new hard state. That save cuts
   again, over the leftover.
3. It stops again before saving anything else.

- **Where:** `server/storage/wal/file_pipeline.go:78`, the same at `f85a0b3` and `ebc7944`.
- **Reproduce:** `TestAuditTmpLeftover`, which has the harmless cases and the failing one. The older
  `TestAuditFilePipelineMissingOTruncCorruptsWAL` uses hard states that a member doesn't write.
- **Fix tried:** pass `true` instead of `false` to `createNewWALFile` on that line, which adds
  `O_TRUNC`. The test and the rest of the package's tests then pass.

## 10. braft: report privately

One braft finding is a memory-safety problem that network input can reach. It should go to the
maintainers privately first, so it is not described here.

## Real, but minor

Section numbers are those of [raft-comparison.md](raft-comparison.md#4-confirmed-unknown-unfiled-bugs-found-in-upstream-production-implementations).

| Section | Project | What goes wrong |
| --- | --- | --- |
| 4.1 #3, 4.3 #6 | etcd-io/raft, raft-rs | After a dropped membership proposal, a retry can silently become an empty entry |
| 4.2 #3 | hashicorp/raft-wal | After a restart before the first write, a new segment's directory entry is never fsynced |
| 4.2 #4 | hashicorp/raft-wal | A write waiting for a rotation hangs if `Close()` runs at that moment |
| 4.2 #6 | hashicorp/raft | A candidate that receives a snapshot in its own term stays a candidate; the next heartbeat fixes it if it is still a member |
| 4.3 #3 | raft-rs | With async persistence, an entry can count as saved before it is |
| 4.5 #3 | braft | A leader that removes itself counts its lease quorum one short |
| 4.5 #7 | braft | An empty new configuration is accepted, and nodes then crash on it |

The two braft rows come from reading the code and, for 4.5 #3, from a test that runs a **copy** of
braft's logic. Braft itself was never run.
