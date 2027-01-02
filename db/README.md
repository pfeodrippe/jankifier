# db

A small replicated database for jank programs: an ordered key-value store with transactions
over any keys, on [our Raft](../raft/README.md). Its code is jank, and what it promises is
proved in Lean from that same code.

- **Strictly serializable** transactions: each is as if it had been alone, and comes after all
  that were done before it began.
- **Every node has all data**, and most of them have to work: 2 of 3, 3 of 5.
- **On disk before it is told.** A transaction is synced on a majority of the nodes before
  anybody hears that it is committed.
- **Reads don't block writes.** A transaction reads one version of the whole database. The
  last 10,000 versions are kept.

## Use it

```clojure
(require '[db.client :as db])

(def conn (db/connect [["10.0.0.1" 9701] ["10.0.0.2" 9701] ["10.0.0.3" 9701]] {}))

(db/transact! conn
  (fn [tx]
    (let [a (parse-long (or (db/get tx "account/a") "0"))
          b (parse-long (or (db/get tx "account/b") "0"))]
      (db/put! tx "account/a" (str (- a 10)))
      (db/put! tx "account/b" (str (+ b 10))))))

(db/transact! conn (fn [tx] (db/scan tx "account/" "account0")))
;; => [["account/a" "-10"] ["account/b" "10"]]
```

Keys and values are strings, and `""` is no value. The function may be called several times:
when somebody else wrote what it had read, it reads again. So it must do nothing but use `tx`.
`transact!` finds the leader itself, and asks until `:timeout` (30 s) has passed. Asking again
is safe: a request is done once at most. A connection is for one thread.

## Run it

```bash
# Node 1. The others have DB_NODE=2 and 3, and the same DB_NODES.
export DB_NODE=1 DB_DIR=/var/lib/db/1 DB_TOKEN=a-secret
export DB_NODES=1:10.0.0.1:9601:9701,2:10.0.0.2:9601:9701,3:10.0.0.3:9601:9701
lein run new     # once: makes DB_DIR
lein run
```

`lein compile` makes a program of its own, `target/db`, which takes the same commands, starts
at once and is much faster. Use that one for anything but trying it out.

`target/db status` says what each node says of itself. A node that is killed goes on from its
disk. One that was away for long copies the files of another.

### Replace a node

A node that has lost its `DB_DIR` has forgotten what it promised to the others, so it can't come
back, and won't start. Another one takes its place, with a new number:

```bash
# 1. Give all nodes a DB_NODES that has the new one too, and start them again one by one.
# 2. On the new node:
export DB_NODE=4 DB_DIR=/var/lib/db/4
target/db join
target/db
# 3. Anywhere, with that DB_NODES:
target/db add 4      # returns when the node has all data, and a vote
target/db remove 3
```

The new node needs the whole `DB_NODES` too, and not only the address of one of the others: any
of them may lead, and a node doesn't listen to one that it doesn't know.

A program can do it with `db.client/add-node!` and `remove-node!`. Clients go on meanwhile.

### Back up and restore

```bash
target/db backup 2 /backups/today      # the data of node 2, which goes on meanwhile
```

The directory has the database as it was at one version: each transaction up to it, and none
after. It has at least all that was committed when the command began. It is read once more at the
end, and a damaged one gives an error.

A new database begins with one node, and the others join it. Give it another `DB_TOKEN`, and
don't start the nodes of the old one with it: they would take each other for one database.

```bash
export DB_NODE=1 DB_DIR=/var/lib/new-db/1
target/db restore /backups/today       # nothing may be in DB_DIR yet
target/db
# On the others, with their own DB_NODE and DB_DIR:
target/db join
target/db
# Anywhere:
target/db add 2
target/db add 3
```

A program can do it with `db.backup/backup!` and `restore!`.

### Encrypted links

With these four files all links are encrypted (TLS), between nodes and to clients, and
everybody has to show a certificate:

```bash
# A node: its certificate, its key, who signed those of the nodes, and who those of the clients.
export DB_TLS_CERT=node.crt DB_TLS_KEY=node.key DB_TLS_CA=nodes-ca.crt DB_TLS_CLIENT_CA=clients-ca.crt
# A client on the command line has its own certificate and key, and DB_TLS_CA=nodes-ca.crt.
```

```clojure
(db/connect nodes {:tls {:cert "client.crt" :key "client.key" :ca "nodes-ca.crt"}})
```

- Give nodes and clients an authority each. If the same one signs both, a client can pass for a
  node.
- A name in a certificate isn't compared with the host. Whoever has a certificate of the nodes'
  authority is a node, so sign nothing else with it.
- For new certificates, replace the files and send the node SIGHUP. Open links stay. If the new
  files can't be used, the old certificates stay, and the log says so.
- `tools/make-certificates.sh DIR` makes some to try it out.

### Over HTTP

With `DB_HTTP_PORT` a node also talks HTTP and JSON there. When the nodes have a `DB_TOKEN`, whoever
asks about data has to say it; `/healthz`, `/readyz` and `/metrics` are for everybody.

```bash
AUTH='Authorization: Bearer a-secret'
curl -H "$AUTH" -X POST --data-binary 'a value' 'http://10.0.0.1:9801/kv?key=a'
curl -H "$AUTH" 'http://10.0.0.1:9801/kv?key=a'                    # 404 when there is none
curl -H "$AUTH" -X DELETE 'http://10.0.0.1:9801/kv?key=a'
curl -H "$AUTH" 'http://10.0.0.1:9801/scan?from=a&end=b&limit=100'  # also reverse=true, keys_only=true
curl -H "$AUTH" 'http://10.0.0.1:9801/watch?from_version=0&prefix=a'
```

- A `scan` gives a page: `limit` is how many keys it has at most. It may have fewer, even none, and
  there can still be more: go on with its `next` as the next `from` (with `reverse=true`, as the
  next `end`) until that is `null`.
- Only the leader writes. Another node says `not-leader`, and where the leader is. Any node reads,
  at the version that it has, which can be behind the newest one.
- A value that isn't UTF-8 comes as `{"hex":"00ff"}`.
- This port is never encrypted, also not when the other links are.

## How it works

| File | What it does |
| --- | --- |
| `db.client` | what a program calls |
| `db.requests` | what a node answers to clients |
| `db.txn` | what a transaction does, the same on every node |
| `db.node` | does the committed entries of Raft's log, in their order |
| `db.engine`, `db.file`, `db.blocks`, `db.rows` | the rows of one node: new ones in memory, the others in sorted files, which are merged |
| `db.copy` | the files of another node, for one that missed too much |
| `db.backup` | a copy of one node's files, and a new database that begins with it |

A transaction reads at the version that the leader had when it began (after a majority said
that it still leads), keeps its writes to itself, and at the end sends both to the leader: what
it read, and what it wants to write. That is one command in Raft's log. Every node comes to the
same verdict on it, from what the log has before it: committed when nothing that it read was
written since, else refused. Raft's log is the database's only log. A leader keeps up to 10,000
entries of it, and about 16 MiB, for a node that lags behind; one that missed more copies the
files of another.

## What is proved

The proofs are in [`proofs/db/proof`](proofs/db/proof), about the functions that a node runs.

| Theorem | It says |
| --- | --- |
| `clients/strictly-serializable` | For any run of the cluster (any messages lost, late or twice, any nodes stopped, started, added or removed): the committed transactions have no cycle in Adya's graph, as [Elle](https://github.com/jepsen-io/elle)'s Lean twin defines it, with each client's order and real time in it. |
| `reads/strictly-serializable-with-reads` | The same with the transactions that only read. They aren't in the log: they read at the version that a leader gives them, after a majority told it that it still leads. |
| `reads/the-newest-version-is-the-commit-index` | A node gives that version only when it has done all that it knows to be committed. |
| `clients/what-any-node-answers-is-true` | A node that says that a transaction was committed or refused says what is so in the one history of the cluster. |
| `serializable/each-request-is-done-once` | However often a client asks again. |
| `cluster/a-nodes-whole-life` | From an empty directory on, or one with a restored backup, through crashes at any moment, each node has done a beginning of that history, and nothing that wasn't committed: also one that copied the files of another. |
| `copying/a-copy-has-what-the-other-node-had` | A copy has the same rows in files as the other node had at some moment, though that one goes on while its files are read, flushes, merges, or starts anew. All up to the version that was asked for is in it. A backup is such a copy. |
| `restoring/a-new-database-has-what-the-backup-had` | When the first entry of a new database is done, its first node has all that the backup has, and nothing else, also after a power loss. |
| `restoring/the-new-cluster-goes-on-from-the-backup` | Whatever the new cluster does, all its nodes keep to one history, which begins with the transactions of the backup. |
| `cluster/all-nodes-read-the-same`, `all-nodes-scan-the-same` | At a version that both have, any two nodes give the same. |
| `shortening/what-is-forgotten-is-in-files` | Raft's log is shortened from time to time. What a node forgets of it is in the node's files by then, synced. |
| `raft.proof.links/nobody-is-heard-before-their-certificate-is-checked` | On an encrypted link nothing is read, or sent, before OpenSSL says that the other side's certificate is right. |
| `requests/a-node-hears-each-client` | A node that waits wakes up for each of its clients, on plain links and on encrypted ones. |
| `requests/a-new-version-waits-for-the-next-question`, `earlier-read-ack-never-counts` | `requests/begin!` registers a `:read-index` wait with `:seq = (inc (deref (:read-seq rpc)))`, strictly newer than every read-check already sent, and `raft.rpc/add-read-ack` ignores every ack from an earlier `:seq` or different `:term`. |
| `requests/behind-node-cannot-be-promoted-or-remove-peers` | Learners behind `:snapshot-index` never pass `peer-has-rows?` (never promoted or handed leadership before `db.copy` completes), leaders behind `:snapshot-index` never pass `has-all-rows?` (never remove peers while behind), and `node/has-rows-up-to` reports only `flushed` while behind. |
| `copying/only-the-asked-peer-can-update-copy`, `stale-or-foreign-part-is-ignored`, `a-new-dir-is-never-the-current-one`, `copy-all-keeps-files-when-complete` | Copy replies are accepted only from the asked peer (`reply-for-copy?`), duplicate/reordered/foreign `:part` replies return `nil` without touching disk, `new-dir!` always allocates `(inc n)` instead of overwriting active rows, and `copy-all!` finishes by calling `keep-files!`. |
| `client/a-timed-out-request-closes-the-link`, `hanging-up-clears-the-link`, `next-address-breaks-stale-and-self-hints`, `turn-to-hangs-up-and-advances-cursor`, `retry-classification-is-sound` | `db.client/ask-once!` always hangs up and clears `:link` when a request returns `nil` (preventing stale replies from corrupting subsequent requests), `turn-to!` advances its round-robin cursor past dead off-list or self-referential leader hints, and `moved?`/`same-node?` force a node switch on `nil`, `:not-leader`, `:unknown`, `:behind`, and `:too-new`. |
| `opening/what-is-told-is-real`, `history/after-a-crash` | What was flushed is there after a power loss, whatever the disk did to the rest. |
| `reading/…`, `merging/…`, `ranges/…` | A read gives the newest value at its version, in memory or in files, before and after a merge. |

What these rest on, besides Lean itself:

- The disk may lose, for each file, any end of what wasn't synced, and may fail at any call. It
  doesn't change what it has synced. (That is determinismo's model of a disk.)
- jank2lean's translation of jank to Lean, and the models of the few C++ calls.

What isn't proved, only tested:

- End-to-end `:read-check` transmission from `requests/check-leader!` through peer transport, and the full multi-step `db.backup/restore!` orchestration loop.
- The outer `db.client/ask!` / `transact!` retry loops, the C++ POSIX/OpenSSL wrappers, and end-to-end liveness: no theorem says that a call returns.

See [../PROOFS.md](../PROOFS.md) for the full proof methodology and living seam checklist.

## Tests

- Interactive / one theorem or suite: `lein repl` (then `(require 'db.proof.cluster :reload)` and `(jank2lean/check-ns! 'db.proof.cluster)`)
- All of them: `../jank2lean/tools/prove-all.sh --jobs 6` (or `lein prove --manifest tools/manifest.txt`)
- Deterministic fault simulator (real nodes and `db.client` in one process, zero `with-redefs`, strictly-typed `defcprotocol` `SimDbDisk`/`SimLinks`/`SimObserver`/`SimWire`, ~40× real time single-core / ~190× across 6 cores): `lein compile-simulator`, then:
  - `./target/db-simulator 1 200 5000` (200 seeded runs of 5 s simulated time each, checking strict serializability, convergence, and backup/restore at the end of every run)
  - `./target/db-simulator 42` (replay seed 42 aloud)
  - `./target/db-simulator mistakes` and `./target/db-simulator mistake 1 1 300 5000` (whether these runs notice a mistake that was made on purpose: 300 runs notice 10 of the 14. The others, numbers 2, 4, 5 and 9, need a rarer order of events; each is also made in the proofs, which notice it)
- Every node replaced by a new one while clients use them: `./tools/run-with-new-nodes.sh 60`
- A backup is taken while clients write, and a new database begins with it, gets its other nodes,
  and has the same rows: `./tools/run-with-a-backup.sh 40 4`
- Real processes, killed, frozen and cut off from each other while clients use them, with Elle
  as the judge of what the clients saw: `./tools/run-under-faults.sh 120` (needs `clojure`).
  All three scripts encrypt all links with `ENCRYPTED=yes` before them.
  To see that it can notice a mistake, let `db.requests/begin!` answer without asking the
  other nodes: Elle then finds clients that read an old state from a leader that was cut off.

## Limits

- All data is on every node, and all writes go through one leader.
- A transaction, with what it says that it has read, may have up to 1,000,000 bytes. The
  client gets `:too-large` for a larger one.
- A reply that has no room in a message, or on the link, comes as `:reply-too-large`.
- One that takes so long that 10,000 others are committed meanwhile starts again.
- Without certificates nothing is encrypted: the token keeps out mistakes, not somebody who
  listens.
