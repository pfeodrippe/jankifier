# Bugs Found by Lean Proofs

Every theorem in `lean-kernel` translates the real `raft.core` / `raft.cluster` / `raft.server` code directly to Lean 4 (`jank2lean`). When a proof goal fails to close, the remaining Lean goal points at the exact branch where the implementation breaks an invariant. Below are real bugs found and fixed during proof development.

## 1. Persist-after-send on vote replies (Election Safety / R1)
- **Where:** `raft.server/handle!` (`:request-vote` branch).
- **Bug:** The server originally sent the `RequestVoteResponse` before calling `persist!`. If it crashed between `send!` and `persist!`, restart loaded the old disk state (`:voted-for -1`) and allowed a second vote in the same term.
- **How Lean caught it:** `vote-reply-is-durable` / `crash-vote-safety` could not close `vote-at?` on the post-send crash prefix; `l/search!` immediately produced a 3-node counterexample (`search-send-first`) electing two leaders in term 1.
- **Fix:** Persist state to disk before sending any reply or broadcast across every handler in `src/raft/server.jank`.

## 2. Missing follower backoff on AppendEntries rejection (Catch-up / Liveness)
- **Where:** `raft.core/append-response-state` and `raft.server/handle!` (`:append-entries-response`).
- **Bug:** On a rejected `AppendEntries`, `:next` for the peer stayed fixed instead of backing off, so a lagging follower behind a new leader could never catch up.
- **How Lean caught it:** Bounded catch-up search (`proofs/raft/proof/catchup.jank`) and replication proofs could not advance `match-index` past the conflict point.
- **Fix:** Back off `:next` on rejection using `(max 1 (min (dec (next-index s from)) (inc match-index)))` and re-send via `replicate-msg`.

## 3. Unconditional log truncation on AppendEntries (State Machine Safety)
- **Where:** `raft.core/append-entries-state` (`merge-log` / `merge-entry`).
- **Bug:** The follower truncated everything past `:prev-log-index` before appending, so a stale or reordered `AppendEntries` carrying a shorter prefix erased already-replicated or committed entries.
- **How Lean caught it:** `logmatch_safety.jank` / `commit_safety.jank` failed to preserve `kept?` and committed prefixes under reordered deliveries.
- **Fix:** Delete existing entries only on an index/term conflict (`core/merge-entry`), per Raft §5.3.

## 4. Single-node cluster could never commit (Bounded Liveness)
- **Where:** `raft.core/append-command` and `raft.core/append-client-entry`.
- **Bug:** Neither function updated the leader's own `:match` entry or called `advance-commit`. Multi-node clusters hid this because follower `AppendEntriesResponse` messages later called `advance-commit`; a 1-node cluster has no followers, so `:commit-index` stayed `0` forever.
- **How Lean caught it:** While proving `cluster-commit-liveness` for all cluster sizes $N \ge 1$ (`proofs/raft/proof/liveness.jank`), the $N = 1$ branch reduced to `0 >= 1`.
- **Fix:** Update the leader's own `:match` index and invoke `advance-commit` inside both `append-command` and `append-client-entry`.

## 5. Repeated compaction dropped snapshot commands and client dedup state (Snapshot & Client Safety)
- **Where:** `raft.core/compact!` and `raft.core/install-snapshot-state`.
- **Bug:**
  1. `compact!` rebuilt `:snapshot-commands` from only the currently retained `:log`, so a second compaction dropped all commands compacted during the first compaction.
  2. Compacted entries were discarded without preserving their `(client-id, request-id) -> command` results in the snapshot, allowing a retried client request to re-execute after compaction or `InstallSnapshot`.
- **How Lean caught it:** `mv-snaps` in `proofs/raft/proof/commit_safety.jank` failed to match `:snapshot-commands` against the uncompacted ghost log `L` on a second compaction, and `new-request-not-in-full` in `proofs/raft/proof/client_safety.jank` failed completeness for compacted entries.
- **Fix:** Append only newly compacted commands (`old-snap < index <= new-snap`) onto `:snapshot-commands`, record `:snapshot-client-results` during compaction, and transmit + merge them in `InstallSnapshot` (`raft.core` / `raft.cluster`).

## 6. Non-member server broadcasting RequestVotes without voting (Crash Safety)
- **Where:** `raft.server/start-election!`.
- **Bug:** After guarding `core/start-election` so a removed or unconfigured joining node (`id ∉ peers`) stays a follower without voting, `server/start-election!` still fell through to `broadcast-vote!` whenever `role != :leader`, sending `RequestVote` messages while `:voted-for` remained `-1`.
- **Fix:** Gate `server/start-election!` on `(core/member? (:peers s) (:id s))` before mutating, persisting, or broadcasting.

### Walkthrough from the nREPL (Bug #6)
1. **Change the real code** (`src/raft/core.jank`): guard `core/start-election` so non-members do not start elections:
   ```clojure
   (defn start-election [state]
     (if (member? (:peers state) (:id state))
       (let [s (become-candidate state)]
         (if (majority? (:peers s) (:votes s)) (become-leader s) s))
       state))
   ```
2. **Re-check the theorem live in the nREPL** (`clj-nrepl-eval -p 7888`):
   ```clojure
   (jank2lean/load! "proofs/raft/proof/crash_safety.jank")
   (jank2lean/explain (jank2lean/check! raft.proof.crash-safety/crash-vote-safety))
   ```
   Output (`jank2lean` maps Lean error lines back to the failing `.jank` lemma, exact tactic step line/col, and referenced real-code `.jank` functions):
   ```text
   [check-time] JankCheck5 raft.proof.crash-safety 1467 error 143697
   error in raft.proof.crash-safety/start-election-spec (lemma)
     at .../src/raft/proof/crash_safety.jank:582:6
     step: l/rfl
     lean: line 939, col 4
     real code:
       raft.core/member? (.../src/raft/core.jank:82)
       raft.core/start-election (.../src/raft/core.jank:286)
     message:
       unsolved goals
       case isFalse
       st : RaftState
       h : ¬member? st.peers st.id = true
       ⊢ False
   ```
   (Each entry in `(:diagnostics r)` also carries `:jank-file`, `:jank-name`, `:jank-kind`, `:jank-line`, `:jank-col`, `:jank-step`, and `:jank-refs` alongside the raw Lean `:line`/`:column`/`:message`.)
3. **Trace the stuck goal to the code:**
   `start-election-spec` (`proofs/raft/proof/crash_safety.jank`) is used by `elect-ok` to prove `server/start-election!` only broadcasts `RequestVote` after voting for itself. With `¬member? st.peers st.id = true`, `core/start-election` (`src/raft/core.jank:286`) returns `st` unchanged (`:role :follower`, `:voted-for -1`), yet `server/start-election!` in `src/raft/server.jank` still executed:
   ```clojure
   (if (= (:role (deref (:state server))) :leader)
     (broadcast-append! server)
     (broadcast-vote! server))
   ```
   So a removed or joining follower with `:voted-for -1` would broadcast `RequestVote` messages on every timeout.
4. **Fix the real server** (`src/raft/server.jank`) and update `elect-ok` to handle the no-op branch:
   ```clojure
   (defn start-election! [server now]
     (let [s (deref (:state server))]
       (when (core/member? (:peers s) (:id s))
         (swap! (:state server) core/start-election)
         ...)))
   ```
5. **Reload only the changed forms and re-check in the nREPL:**
   ```clojure
   (jank2lean/load! "src/raft/server.jank")
   (jank2lean/reload-forms! "proofs/raft/proof/crash_safety.jank" '[start-election-spec add-peer-ok remove-peer-ok])
   (let [r (jank2lean/check! raft.proof.crash-safety/crash-vote-safety)]
     (println "status:" (:status r) "axioms:" (:axioms r)))
   ```
   Output:
   ```text
   [check-time] JankCheck9 raft.proof.crash-safety 2948 ok 152393
   status: :ok axioms: [propext Classical.choice Quot.sound]
   ```

## 7. Non-member votes/acks and unguarded single-server membership changes (Dynamic Membership)
- **Where:** `raft.core/vote-response-state`, `raft.core/append-response-state`, `raft.server/add-peer!`, `raft.server/remove-peer!`.
- **Bug:**
  1. `server/add-peer!` and `server/remove-peer!` mutated `:peers` locally without log replication, allowing disjoint quorums and split-brain.
  2. `vote-response-state` and `append-response-state` accepted votes and `match-index` updates from peers outside `(:peers state)`, letting removed servers contribute to a new configuration's quorum.
  3. Even with log-replicated one-at-a-time membership changes (Ongaro PhD §4.1), omitting the 2015 current-term-commit requirement lets a 4-node cluster split into disjoint quorums (`{1, 2}` and `{3, 4}`) and elect two leaders in term 3.
- **How Lean caught it:** Constructing the dynamic quorum intersection invariant requires filtering votes/matches to active `:peers` and requiring a committed entry in the leader's current term before appending any config change (`can-change-config?`); both split-brain failure modes are also witnessed directly via Lean-side `l/search!`.
- **Fix:** Filter votes and append responses to active `:peers`, replicate single-server config entries through the log with rollback on conflict (`active-config`) and snapshot config propagation (`:snapshot-config`), and enforce `can-change-config?` in `raft.core` / `raft.server`.

## 8. `advance-commit` could commit an entry before an uncommitted configuration entry
- **Where:** `raft.core/advance-commit`.
- **Bug:** `commit-candidate` computes a quorum over the leader's current `(:peers state)`. If a leader appended a configuration entry at index `c_cfg` (switching `:peers` to the new configuration `C_new`) while `commit-index < c_cfg`, `advance-commit` could advance `commit-index` to a position `c < c_cfg` using only a majority of `C_new` rather than the active configuration at `c` (`C_old`).
- **How Lean caught it:** While proving `mv-dyn-commits` (`raft.proof.membership-safety`), `dyn-quorum-committed` needed the committing quorum at index `c` to be a majority of `cfg-at L c` (the configuration in effect at `c`). For `c < latest-config-index`, `(:peers state)` was already `C_new` instead of `C_old`, leaving the goal `C_new = cfg-at L c` unprovable.
- **Fix:** Guard `advance-commit` so when `latest-config-index > commit-index`, a candidate `c` is accepted only if `c >= latest-config-index` (committing the new configuration itself under `C_new`, which overlaps with `C_old` under single-server changes).

## 9. `compact!` wiped `:snapshot-config` when compacting a log with no config entries
- **Where:** `raft.core/compact!`.
- **Bug:** `compact!` computed the compacted configuration via `(active-config log [] ...)` with an empty fallback instead of preserving `(:peers state)` / `(:snapshot-config state)`. When a node compacted before any config entry had been appended, `:snapshot-config` stayed `[]`, causing a subsequent `InstallSnapshot` sent to a peer (or recovery from that snapshot) to deliver an empty configuration instead of the cluster's active `:peers`.
- **How Lean caught it:** While proving `dyn-inv?` preservation on compaction (`raft.proof.membership-safety`), `valid-cfg? (:snapshot-config s)` failed when no config entry existed before the compaction point.
- **Fix:** Initialize `active-config` with `(if (empty? (:snapshot-config state)) (:peers state) (:snapshot-config state))`.

## 10. Wrong `active-config` arity in WAL snapshot replay
- **Where:** `raft.wal/apply-record` (`:snapshot` branch).
- **Bug:** WAL snapshot recovery called `(core/active-config new-log base-cfg (:peers state))` with 3 arguments instead of `core/active-config`'s real 2-argument `(active-config base log)` signature.
- **How Lean caught it:** Immediately during `jank2lean` translation of `raft.proof.storage-safety` (`no arity 3 for raft.core/active-config`), before running a single runtime test.
- **Fix:** Pass `(core/active-config base-cfg new-log)`.

## 11. 32-bit `Int32` overflow in WAL checksum mixing
- **Where:** `raft.wal/mix-nat`.
- **Bug:** `mix-nat` originally computed `(+ (* h 131) v)` without modular reduction. Because jank's small integers wrap at 32-bit signed `Int32`, mixing multiple fields wrapped negative at runtime while Lean's mathematical `:nat` model stayed positive.
- **How Lean caught it:** Lean-side `l/search!` in `storage_safety.jank` rejected the negative wrapped literal emitted from jank (`failed to synthesize instance Neg Nat`), exposing the exact 32-bit vs `Nat` divergence.
- **Fix:** Reduce modulo `65521` (`(mod (+ (* h 31) v) 65521)`) so every intermediate product fits strictly inside `[0, 2^31 - 1]` and runtime jank matches Lean `Nat` bit-for-bit.

## 12. Real OS-level clock unit & TCP `poll()` starvation bugs (Multi-Process Chaos)
These two bugs lived in the thin OS/C++ FFI boundary outside the Lean model and were caught immediately by the real 3-OS-process `SIGKILL` chaos test (`tools/raft-multiprocess-chaos.sh`):
1. **Nanosecond vs millisecond clock (`raft.server/default-clock`, `raft.transport/backoff`):** `cpp/jank.runtime.current_time` returns nanoseconds, while election timeouts (`150..249`) and backoff delays (`10..500`) were in milliseconds — causing 600 election timeouts in 600 ticks under real wall-clock time. Fixed by converting via `(quot (cpp/jank.runtime.current_time) 1000000)`.
2. **`poll()` vs user-space read buffer (`raft.tcp/raft_tcp_poll_ready`, `raft.transport/poll!`):** When multiple binary frames arrived in a single `recv()`, `raft_tcp_recv` buffered the remaining frame in user-space `raft_tcp_buffers[fd]`, so subsequent kernel `poll()` returned 0 while unread frames sat in user space. Fixed by treating buffered FDs as ready in `raft_tcp_poll_ready` and draining all complete frames per ready FD.

## 13. C++ layer audit bugs fixed & proved directly via libclang -> Lean 4 (`raft.proof.cpp-safety`)
Auditing the real C++ code in `bin.jank`, `tcp.jank`, `durable.jank`, and `tls.jank` to bring them under direct Lean 4 verification exposed four more real C++ bugs, all now fixed and proved over compiled `raft_cpp::*` structs (with broken C++ mutants verified to fail):
1. **Writer handle leak on throw (`raft.bin/encode-frame`):** If `write-val!` threw (depth > 32 or unsupported type), `raft_bin_writers[bw]` was never erased. Fixed with `raft_bw_abort` in a `catch` block, plus non-inserting `.find()` lookups and overflow-safe `BinReaderBounds::can_read` (`n <= size - pos`) in `raft_br_*`.
2. **TCP `FIN` drops buffered frame, pipelined-frame buffer cap kill, and partial-header `poll()` spin (`raft.tcp/raft_tcp_recv`, `raft_tcp_poll_ready`):** On `recv() == 0` (peer `FIN`), `raft_tcp_recv` immediately erased `raft_tcp_buffers[fd]` even when a complete valid frame had just been read into `buf`; pipelined frames could also trip the single-frame `buf.size() > MAX_FRAME + 4` cap; and `raft_tcp_poll_ready` returned `1` on a partial 4+ byte header. Fixed via `raft_cpp::TcpFramer` (stop reading once a complete frame is buffered, deliver buffered complete frames before closing on `FIN`, wake `poll_ready` only on complete buffered frames or kernel `revents`).
3. **TLS `SSL_free` double-free and `SSL_CTX*` error-path leaks (`raft.tls/raft_tls_close`, `raft_tls_*_ctx`):** `raft_tls_close` called `SSL_free((SSL*)ssl_)` outside the `if(it != raft_tls_conns.end())` guard (double-free if closed twice), and `raft_tls_*_ctx` returned `-2..-5` on cert/key/CA load failures without calling `SSL_CTX_free(ctx)`. Fixed and guarded by `raft_cpp::TlsConnGuard::should_free_ssl`.

## 14. The client port said ok to writes that weren't committed, and to stale reads (`raft.rpc`)
Found by reading `raft.rpc/handle-rpc-request!` against its proofs, and seen on three real processes: with both followers killed, the leader still answered ok to `:kv-put` and to `:read-index`; after a failover the acknowledged write was gone.
- **Bug:** `:kv-put` replied as soon as the leader had appended the entry, and `:read-index` confirmed itself with the peer list (or with acks the client sent), not with answers from the peers.
- **Why the proofs missed it:** `raft-deposed-leader-readindex-exclusion` assumes the acks come from nodes that know no newer term. Nothing proved that the caller's did.
- **Fix:** a write or a read index waits (`:waits`, `raft.rpc/finish-waits!`). The leader asks its peers with `:read-check` and counts only the answers to that very check. The client hears `ok` once the entry is committed, or the read confirmed, in the same term; `unknown-outcome` when the leader was deposed first; `timeout` after 5 s.
- **Proved:** `raft-rpc-write-ok-only-when-committed`, `raft-rpc-read-ack-counts-for-its-own-check`, `raft-read-ack-vouches-for-its-term` and `raft-confirmed-read-has-no-newer-leader`, which meets the assumption above. The mutants that answer at append, or count every peer, fail.

## 15. A restarted node could come back as a leader (`raft.storage`)
Found by the determinismo workload (power losses and restarts under load), then confirmed in the files of the timeline.
- **Bug:** a snapshot is the whole state of the node that saved it, role included. A node that saved one as a leader, voted for somebody in a later term and restarted, came back as leader of that later term: two leaders in one term, and two different commands committed at the same place.
- **Why the proofs missed it:** the states that the storage proofs use left `:role`, `:leader` and `:votes` out, so no theorem could speak of them.
- **Fix:** what is read back goes through `raft.core/restarted`: a follower that knows no leader and has no votes.
- **Proved:** `crash-ends-the-role`: whatever a node was doing when it crashed, it is back as a follower that knows no leader and counts no votes.

## 16. A follower that had compacted further than its leader was stuck for good (`raft.core`)
Found by the same workload: once the faults stopped, one node never reached the others' commit index.
- **Bug:** after a rejection the leader never went past what it knew the follower had. A follower whose snapshot was later than that rejected every message, and the leader sent the same one again, for ever.
- **Fix:** `raft.core/next-after-reject` goes back while there is room, then on from the last entry that the follower says it has.
- **Proved:** `raft-a-rejection-changes-what-is-sent`: the message after a rejection is never the one rejected. The mutant that only goes back fails.
- **The other half,** found by the next run: a late rejection could put the next index back below a snapshot that the follower already had. Its answers said nothing new, so the leader changed nothing and sent that snapshot for ever. Now every answer moves the next index past what the follower has.
- **Proved:** `raft-a-leader-never-sends-what-a-follower-has`. The mutant that ignores such answers fails.

## 17. What the disk holds after a crash (`raft.durable`, `raft.bin`, `raft.storage`, `raft.cli`)
Found by the same workload: power losses, twice in a row, with clients writing. Three bugs, each of which could lose a write that a client had been told is done.
- **A torn append hid every later record.** A power loss in the middle of an append leaves a record half written, or zeros where it should be (ext4 does that, and so does plain Linux without the simulator). The node read up to there, and then appended after it: at the next restart nothing it had written since could be read.
  - **Fix:** `durable/load!` cuts the torn end off before anything is appended. Only the end can be torn, so any other damage stops the node with "raft: PATH is damaged at byte N of M" instead of being skipped. A file that is there but can't be read stops it too: before, that counted as no file.
- **The old log was replayed over a newer snapshot.** Records from before the snapshot took the node back to an earlier term, vote or commit index.
  - **Fix:** a snapshot starts a new segment and says which one (`:from-seg`); a restart reads the log from there on.
- **A snapshot sent by the leader was saved in part.** The client request ids it carried were forgotten at a restart, so a retried request could be done twice.
  - **Fix:** the node saves its whole state whenever its snapshot moves, its own or one it was sent.
- **Since then:** the segments, their manifest and the separate snapshot files are gone. One file, `raft.log`, holds a whole state and what changed since (`raft.storage`).
- **Proved** (`raft.proof.disk`): `a-node-that-starts-has-what-it-saved`, for every way an append or a replacement of the file can be cut by a crash, and crashes one after another. The mutants that leave a torn end in the file, skip a sync, skip the directory's sync, or trust a change without looking fail it.

## 18. One machine that is gone stopped the whole cluster (`raft.tcp`, `raft.transport`)
Found by the same workload: one node stayed down, and the two others, both healthy, had no leader for a minute.
- **Bug:** a node has one thread, and opening a connection waited up to 2 s for an answer. A machine that is gone doesn't refuse, it says nothing: every try kept the node from its other peer for longer than an election timeout, so each election started another one.
- **Why the proofs missed it:** they model the sockets, and in the model a connection takes no time.
- **Fix:** nothing a node does with another node waits. `tcp/dial!` starts a connection, `tcp/post!` queues what it doesn't take yet, `tcp/flush!` goes on with it at every turn and gives up a link on which nothing moves for 2 s. The backoff ends when the peer has answered, not when the connection was started.
- **Proved** (`raft.proof.peer-links`, where the model counts the waits): `a-peer-never-makes-a-node-wait`, `every-byte-goes-out-once-and-in-order` however the connection cuts it, `a-silent-peer-is-given-up-after-two-seconds` and not before, `a-refused-link-fails-at-once`. The old way of connecting fails the first one.
- **Tested:** `proofs/silent_peer_run.jank`, over real sockets. The old transport never elects a leader there; now a turn takes 2 ms.
- **Not covered:** a TLS link that is never answered doesn't make the node wait either, but it isn't given up in a set time.

## 19. What the prover itself had missed (`jank2lean`)
Not bugs in Raft: every claim below is still proved. But jank2lean accepted some false claims, so these proofs said less than they seemed to.
- **An error stopped too little.** A function that calls one that throws went on in the model as if nothing had happened. A theorem about a node that starts from its disk therefore said nothing of a disk that can't be read. Such a theorem now says "if the node starts at all" (`l/returns?`).
- **Records were cut off.** The proofs of the log on disk and of `cli/run-node!` with its whole stack read and wrote records at most 2 or 3 levels deep. Real ones go deeper, and the rest was silently dropped. What is past a limit can't be proved now, and `raft.proof.bytes` proves reading and writing for values of any depth that the code allows.
- **An empty collection counted as false, and a lookup that finds nothing as 0.** In jank only `nil` and `false` are false.
- **`conj` always added at the end.** In jank it adds at the front of a list or a lazy seq. `raft.core/run`, which no node called, gave back a log with its entries in the wrong order (`[3 2 0 1]` for `[0 1 2 3]`), and its theorem said it was fine. It is deleted, and jank2lean now tells vectors, seqs and sets apart, or refuses. The same fix covers a set that got an item twice, `contains?` on a vector, and `conj` with several values.
- **Checked:** `../jank2lean/test/soundness.jank` and `../jank2lean/test/which_collection.jank` hold the false claims that used to be accepted.

## 20. A crash between a snapshot and the shortened log took a node back (`raft.storage`)
Found by reading the code to prove it.
- **Bug:** a snapshot was written first and the log emptied after it. A power loss between the two left the new snapshot with the old log, and a restart replayed the old records over it: an earlier term, or a vote given back.
- **Fix:** the new storage has one file, so there is nothing between the two: the whole state replaces the file in one rename.
- **Proved:** by `a-node-that-starts-has-what-it-saved`, as above.

## 21. Every node with a peer died at its first message (`raft.tcp`, `raft.tls`)
Found by running three real nodes, not by a proof, before it was committed.
- **Bug:** the new byte code replaced some C++ functions, and `raft.tcp` still called one of them. jank compiles such a call only when it is first made, so everything loaded, and every proof passed.
- **Why the proofs missed it:** a proof models each C++ function that the code calls, and the model was still there when the function wasn't.
- **Fix:** both use `raft.bin/u32-bytes` now, which is proved.

## 22. A learner could never become a member (`raft.core`)
Found by an example run, when learners were put into the cluster theorem (`raft.proof.node/search-learner-joins`).
- **Bug:** a leader ignored every answer that didn't come from a member. A learner that lacked an entry said so, and the leader never sent the earlier ones. The leader never saw it caught up either, so `promote-learner!` always said no once anything was committed.
- **Why the proofs missed it:** they were about safety, and a learner that never joins breaks nothing. The cluster theorem didn't mention learners at all.
- **Fix:** a learner's answers move its `:match` and `:next` like a member's, and the commit rule asks the members alone (`core/match-values`).
- **Proved:** every cluster theorem of `raft.proof.node-safety`, now with learners and `promote-learner!` in it, and `outsider-never-counts`: an answer of a node that isn't a member never changes what may be committed.
- **The mistake to avoid:** counting the learners' answers too. `raft.proof.node/counts-learners` puts it into the real function, and one server then commits 42 while the two others commit 43 in the same place.

## 23. A confirmed learner could be lost (`raft.server`, `raft.ops`, `raft.core`)
Found by an audit of the learners' own messages, with a TLA+ model of them, and then shown with the real server.
- **Bug:** the learners had a file, messages and version numbers of their own, beside the log. After the client had heard `:ok`:
  - a promotion took the learner off the list of every node before its log entry was committed. When the leader crashed then, the new one had it neither as a learner nor as a voter;
  - `add-peer!` wrote the two files one after the other, and a crash in between lost the learner, too;
  - a list in the file's older format was ignored by a new leader, and the next change wrote over it.

  And a cluster of one node that started again with learners could never confirm a change of its members.
- **Why the proofs missed it:** they had a model of that second protocol in which a change of the voters reached every node at once, so the runs that lose a learner weren't in it.
- **Fix:** a change of the learners is an entry of the Raft log (`core/learner-change`), and the snapshot has them. The file, the two messages and the versions are gone. The reply of each membership request waits for the commit.
- **Proved:** `raft.proof.members-safety/a-confirmed-change-of-members-lasts`, for voters and learners alike, in any run of the real code: once a node knows that the change is committed, each node that committed as much and each later leader goes by it, until a later change. `raft.proof.prod-rpc-safety/an-added-learner-is-confirmed-by-its-commit` is the reply's part.
- **The mistakes to avoid:** looking for learners only in what is left of the log, leaving them out of the snapshot, and replying before the commit. Each is a mutant that fails.

## 24. A late promise threw a healthy leader out (`raft.server`, `raft.protocol`)
Found by an audit of the proofs' own limits, and then shown with the real server (`test/raft/vote_test.jank`).
- **Bug:** a node asks before an election whether the others would vote for it (PreVote), and whoever hears a leader says no. But a yes that was true once could arrive much later, when a majority heard a leader again. The node counted it, took the others to a new term, and their leader had to go. Four things let it happen:
  - a promise counted however long ago the node had asked;
  - a leader whose own timer had run out said yes to others, as nobody sends a leader entries;
  - a node that started again numbered its questions from 0, so a promise from before counted for the new ones;
  - a node that had just won kept its old timer, so it was willing to promise its vote at once.
- **Why the proofs missed it:** they had no clock that goes on for a whole cluster. That a node refuses while it hears a leader was proved, for one node and one moment.
- **Fix:** a promise counts for one election timeout. A leader hears itself. A node that starts again begins its numbers with the time (`protocol/first-pre-vote`), and a new leader waits its whole timeout.
- **Proved:** `raft.proof.elections-safety/a-leader-that-is-heard-is-left-alone`, with a clock, in any run of the real code: when a node asks for votes and no leader told it to, each majority of its members has one that heard no leader less than an election timeout before. `raft.proof.server-disk/a-server-that-starts-waits-for-a-leader` is the part of the real `new-server`.
- **The mistakes to avoid:** each of the first three above, a question that keeps its number, a promise counted for any question, and entries that don't make a node wait. Each is a mutant that fails.

## 25. A server hung up on somebody else (`raft.tcp`, `raft.tls`, `raft.rpc`, `raft.http-obs`)
Found by an audit, and then shown over real sockets (`test/raft/doors_test.jank`).
- **Bug:** the system gives the number of a closed connection to whatever the process opens next. Three lists kept such numbers after the connection was closed, and closed them once more later. By then the number could be a file, a link to another node, or another server's client:
  - the metrics server kept everybody who ever got an answer, until it was closed itself;
  - whoever was closed while it still waited for the rest of an answer stayed on the list of those who leave;
  - an RPC server could be closed without its state, and then the requests that waited in it kept their connections' numbers.

  The other way round, a client that had a part of its answer when the server was closed stayed connected, and never heard the end.
- **Why the proofs missed it:** each was about one connection. None had a system that uses a number again.
- **Fix:** one record of who came through which door (`guests/who-came-through`), and one way to close a door (`tcp/close-door!`, `tls/close-door!`). Closing takes a number off every list.
- **Proved** (`raft.proof.doors`), with a system that may give any free number at any time, for whatever happens and in whichever order: `nobody-else-is-hung-up-on`, and `whoever-is-connected-came-through-an-open-door`: a server that is stopped leaves nobody behind. `raft.proof.tls-links` has the same for closing one link and one door with TLS.
- **The mistakes to avoid:** a closed number that stays on the list of those who leave, or of those inside, and closing only the listener. Each is a mutant that fails.

## 26. One byte now and then kept everybody out (`raft.guests`)
Found by the same audit.
- **Bug:** at most 256 who said nothing valid yet may be at a door, each for ten seconds without a word. But any byte started the ten seconds again, so 256 connections that sent one byte now and then kept every client out for good.
- **Fix:** at a full door, whoever hasn't said anything valid after two seconds has to go, however much it said (`guests/overstays?`).
- **Proved:** `raft.proof.guests/talking-keeps-no-place`, for any number of words at any times.

## 27. An interrupted write counted as a broken disk (`raft.durable`)
Found by an audit of what the theorems assume.
- **Bug:** a signal can interrupt a write before anything is written. The code asked once more, and when that was interrupted too, it gave up as if the disk had failed. The theorem said that a write is whole or fails, and never why it may fail.
- **Fix:** an interruption is no answer, and the write goes on for as long as it takes.
- **Proved:** `raft.proof.posix-durable-safety/only-the-disk-stops-a-write`, however often it is interrupted.

## Typical Workflow
1. Write or edit the real Raft code in `src/raft/*.jank`.
2. Run a targeted Lean-side `l/search!` against the broken variant to verify the failure mode produces a concrete counterexample, and `:none-found` on the fix.
3. Prove the invariant in `src/raft/proof/*.jank` interactively via the nREPL (`jank2lean/reload-forms!` + `jank2lean/check!`). Any uncloseable goal identifies either a missing invariant clause or a bug in the real code.
4. Confirm zero `sorry`, only Lean's standard three axioms (`propext`, `Classical.choice`, `Quot.sound`), and a clean `./tools/prove-all.sh` run.
