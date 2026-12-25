# Raft library

This is a runnable, deterministic Raft implementation plus a proof slice.

## Modules

- `core.jank` — pure state machine: terms, votes, log matching, append entries,
  commit advancement.
- `cluster.jank` — deterministic in-memory cluster and message delivery.
- `transport.jank` — pluggable send/receive transport: deterministic in-memory
  and nonblocking length-prefixed TCP.
- `server.jank` — event-driven node loop with a clock, election timeouts,
  heartbeats, messages, and state/persistence callbacks.
- `storage.jank` — durable append log integration (fsync through
  `durable.jank`).
- `client.jank` — submit/read/leader helpers.
- `proofs.jank` — jank2lean theorems over the live vote-counting functions in
  `core.jank`; the library design does not depend on these proofs.

## Smoke coverage

`proofs/raft_smoke_run.jank` and `proofs/raft_runtime_smoke.jank` check:

- leader election in a three-node cluster
- log replication to all followers
- committed command propagation
- failover to a new leader after the old leader is marked down
- log retention across failover
- snapshot save/load round trip
- timeout-driven election through `server.jank` and `transport.jank`
- event-loop command submission, commit propagation, and durable persistence
- failover after stopping the leader, including post-failover commit
- real TCP transport with a three-node cluster
- fsync'd durable append/recovery
- snapshot compaction to the committed index
- one-at-a-time membership add/remove and quorum changes
- a request of a client done once, however often it is sent, also after a snapshot
- chaos tests for drops/duplicates, leader partition, and restart recovery
- shared-token authentication over memory/TCP; forged frames are dropped
- nonblocking mutual-TLS transport with CA/client certificate verification
- exhaustive register-model linearizability checker for concurrent histories
- 25-round soak with concurrent writes/read, drops/duplicates, and repeated
  leader partitions

## Fixed safety bugs

- **Double vote (R1).** The server sent a vote reply, or a candidate's vote
  requests, *before* persisting the vote. A crash between the two restarted the
  node with no record of its vote, so it could vote again in the same term and
  elect two leaders. The server now persists every state change before sending
  anything that depends on it.
- **Lost committed entry.** A follower truncated its log after `prev-log-index`
  on every AppendEntries, so a stale or reordered heartbeat erased entries it did
  not mention, including committed ones. It now deletes entries only on a term
  conflict (Raft §5.3). Its reply's `match-index` and its commit index stop at
  the last entry the message verified.

Both would fail a proof today: the cluster theorems go through the server's own
message handler, with crashes, restarts, and messages lost, repeated or late.

## Proof coverage

Kernel-checked, directly against `core.jank`:

- `quorum` is 2 for 3 peers and 3 for 5 peers
- `member?` finds present voters and rejects absent ones
- `add-vote` is idempotent and appends only new voters
- `distinct-votes` removes duplicates
- `majority?` accepts a distinct quorum and rejects duplicate-only vote lists
  for both 3-node and 5-node clusters
- `majority?` is equivalent to `quorum peers <= count (distinct-votes votes)`
- `become-candidate` raises the term and votes for itself
- `vote-next-term` never lowers the term; `vote-advance-state` preserves the log
- `request-vote-state`, `append-entries-state`, `vote-response-state`,
  `append-response-state` and `step` never lower the term
- `commit-index-next` and `advance-commit-to` never lower the commit index
- appending a command does not change the term
- `step` enforces term monotonicity at the dispatcher boundary; the
  per-transition proofs show the guard is redundant for the verified paths
- general leader append-only over the live `step`: a leader that stays leader
  in the same term only appends to its log (jl-native kernel proof)
- Raft messages use canonical `vote-request`/`reply-vote`/`append-request`/`reply-append` constructors with explicit `from`/`to` and payload fields
- `ClusterState` node lookup is typed over `RaftState`; `new-cluster`, `node`, and `set-node` have concrete kernel proofs
- the live message queue is typed over `Message`; `enqueue`/`enqueue-all` queue invariants are kernel-proved
- live `deliver-one` processes a typed RequestVote and grants/updates the target node
- a 3-node election trace of 20 live `deliver-one` steps elects exactly one leader
- 13 mutation checks: each live proof is `:ok` and the corresponding broken
  function is `:error` (`proofs/raft/proof/mutation_run.jank`)

The duplicate-vote case was a real election-safety bug: the previous
`majority?` counted list length, so three copies of one peer's vote elected a
leader in a 5-node cluster. `proofs/raft_vote_run.jank` keeps the runtime
regression: duplicate responses leave the node a candidate, and only a third
distinct voter elects it.

Global state-machine proofs over arbitrary cluster traces are not yet modeled;
the concrete trace and typed `deliver-one` proofs are in `proofs.jank`.

## Gaps

- TCP messages are length-prefixed binary frames; TLS and bearer-token auth are available
- election timeouts are clock-jittered, but the caller must drive `tick!`
- a snapshot is one message with the whole contents of the store: a store must fit in memory and in a frame
- membership changes are one-at-a-time, without joint consensus
- that every node has the store of one history of commands, each done once, is proved
  (`raft.proof.client-safety/cluster-does-every-command-once`); that a client sees them in
  that order is checked exhaustively for small histories
- mutual TLS is verified for the three-node runtime test
- bearer-token auth remains available for non-TLS TCP
