# Raft

Raft consensus library written in **jank** with **zero runtime Lean dependency**. The proofs are about the jank code itself, translated from live jank Analyzer IR and checked by Lean 4 using only standard axioms (`propext`, `Classical.choice`, `Quot.sound`).

Every function of `src/raft` is reached by at least one proof (the suite fails otherwise). That doesn't mean that everything about it is proved: the C++ socket/OpenSSL/POSIX wrappers and end-to-end liveness are tested rather than proved. [The report](AUDIT_REPORT.md) has the theorems, the known mistakes that no theorem notices yet, and which functions the running node can call. [STATE_MACHINE_SAFETY.md](STATE_MACHINE_SAFETY.md) explains the main theorem from scratch.

## Capabilities

- **Consensus & Membership:** Leader election, PreVote (§9.6: a node asks the others first, so one that was stopped or cut off for a while doesn't depose a leader that they hear, however late an answer to its questions comes (only a leader that hands over, `TimeoutNow`, has a node ask for votes without them) — proved in `raft.proof.elections-safety/a-leader-that-is-heard-is-left-alone`; while joining nodes with empty initial peers still grant valid PreVotes per §4.2.3/§9.6 — proved in `raft.proof.consensus-safety/raft-prevote-joining-node-grants`), a leader that no majority answers steps down within two election timeouts (§6.2), Log Matching, Leader Completeness, State Machine Safety, ReadIndex linearizable reads (§6.4), Leader Transfer (`TimeoutNow`, §3.10), single-server dynamic membership (§4.1), non-voting Learners (an entry of the log like any other, so a confirmed change of voters or learners lasts — proved in `raft.proof.members-safety/a-confirmed-change-of-members-lasts`), and pipelined/batched `AppendEntries`.
- **Explicit Typed I/O Boundaries (`defcprotocol`):** Storage (`raft.durable/Disk`), client links (`raft.links/Links`), peer wire (`raft.transport/PeerWire`), and observability (`raft.metrics/Observer`) are strictly-typed C++ protocols injected explicitly via opts — zero `with-redefs` in production or simulation.
- **Disk (`raft.storage`, `raft.durable`, `raft.bin`):**
  - One file per node, `raft.log` in `RAFT_DATA_DIR`: a whole state, then what each save changed. When it gets long, the next file is written beside it, 64 KiB or more with each save, and renamed over it once it has everything. So no save writes the whole state at once.
  - `raft.storage/save!` returns when the change is on the disk: `fcntl(fd, F_FULLFSYNC)` on macOS, `fsync` on Linux, and the directory's `fsync` after a rename.
  - Every record carries its length and a CRC32. A record cut short by a crash is taken off the end; any other damage stops the node.
  - **Proved** from this code (`raft.proof.disk/a-node-that-starts-has-what-it-saved`): after any sequence of starts, saves and crashes, also in the middle of a write, a node that starts has the last state whose `save!` returned, or a later one whose `save!` failed. The model of the disk: what wasn't synced can be lost, all of it or from some byte on; what was synced stays.
- **Networking, Security (`raft.tcp`, `raft.tls`, `raft.transport`):**
  - Non-blocking TCP and mutual TLS (OpenSSL) peer transport with cluster auth tokens, 2 MiB frame bounds, and reconnect backoff.
  - Zero-downtime mTLS certificate hot-reload via `SIGHUP` (`raft.transport/reload-tls!`): validates both replacement `SSL_CTX` handles before swapping and preserves live contexts untouched on bad/missing PEM files.
  - Non-blocking sockets: a node waits in one `poll` for its peers and its clients, and wakes up when one says something.
- **Client/Admin Binary RPC (`raft.rpc`, over `raft.links`):**
  - Plain links, or encrypted ones on which both sides show a certificate.
  - Binary TLV RPC server (`:kv-put`, `:kv-get`, `:read-index`, `:add-peer`, `:remove-peer`, `:add-learner`, `:promote-learner`, `:transfer-leadership`, `:status`).
  - Structured `{:ok false :error :not-leader :leader-hint <id> :term <t>}` replies with bounded auto-redirecting client (`raft.rpc/rpc-call-with-redirect!`).
  - Proposal backpressure (`:overloaded`).
  - A client's write is done once, however often it is sent: the store has the last request of each client. A client asks one thing at a time, with request ids that go up.
- **Observability (`raft.http-obs`, `raft.metrics`):**
  - Non-blocking HTTP/1.1 server exposing `GET /metrics` (Prometheus exposition format), `GET /healthz` (200/503), and `GET /readyz` (200/503), plus structured JSON lifecycle logs.

## Limits

| What | How much | Beyond it |
| --- | --- | --- |
| One command | 1 MiB | The client gets an error; nothing is written. |
| The state that Raft keeps itself (`raft.sm`), with the last answer to each client | 2,000,000 bytes, as it goes to another node in one message | No snapshot is taken, so the log grows. The node logs `no-snapshot`. |
| Entries in one message | 512 KiB and one entry more | The rest goes with the next message. |
| The log that a node keeps | It looks after each 16 MiB that it wrote | Starting takes longer with a longer file: about 4 s for 16 MiB of small entries, and 11 s for 64 MiB (measured on a Mac). |

A larger state belongs in files of your own, with Raft's log as the order of the changes to it.
[The database](../db/README.md) next to this project does that.

The format of `raft.log` changed on 2026-12-26. A node stops with an error when its file is an older one. Don't empty the directory of such a node and start it again: it would have forgotten whom it voted for. Remove it from the cluster, and add a node with a new number.

Other limits: single Raft group (every node holds the full state and all writes go through one leader), CA-only certificate verification (no hostname/SAN matching), and no rolling wire/log format migration.

## Running a 3-Node mTLS Cluster (`raft.cli/run-node!`)

```bash
# Node 1 (repeat with RAFT_NODE_ID=2,3 and ports 9712/9722, 9713/9723)
RAFT_NODE_ID=1 \
RAFT_PEERS="1:127.0.0.1:9701,2:127.0.0.1:9702,3:127.0.0.1:9703" \
RAFT_DATA_DIR="/var/lib/raft/node-1" \
RAFT_CLIENT_PORT=9711 \
RAFT_HTTP_PORT=9721 \
RAFT_TOKEN="cluster-shared-secret" \
RAFT_TLS_CERT="/etc/raft/tls/node.crt" \
RAFT_TLS_KEY="/etc/raft/tls/node.key" \
RAFT_TLS_CA="/etc/raft/tls/ca.crt" \
RAFT_TLS_CLIENT_CA="/etc/raft/tls/clients-ca.crt" \
RAFT_SNAPSHOT_THRESHOLD=512 \
RAFT_ELECTION_TIMEOUT_MS=1000 \
  lein run
```

`lein compile` makes a program of its own, `target/raft`, that takes the same variables.

With the certificates, the links between nodes and those to clients (`RAFT_CLIENT_PORT`) are encrypted, and everybody has to show a certificate. Give nodes and clients an authority each: without `RAFT_TLS_CLIENT_CA`, clients show one that `RAFT_TLS_CA` signed, and then a client can pass for a node. A name in a certificate isn't compared with the host. The HTTP port (`/metrics` and the like) is never encrypted.

### Operational Endpoints & Signals

- **Metrics:** `curl -sf http://127.0.0.1:9721/metrics`
- **Liveness:** `curl -sf http://127.0.0.1:9721/healthz`
- **Readiness:** `curl -sf http://127.0.0.1:9721/readyz`
- **Zero-downtime mTLS cert rotation:** Atomically replace cert/key PEM files on disk, then send `kill -HUP <pid>`.
- **Graceful shutdown:** Send `SIGINT` or `SIGTERM`; `finally` cleanly closes RPC/HTTP listeners, peer sockets, and OpenSSL `SSL_CTX` handles.

### Client Binary RPC Example

```clojure
(require '[raft.rpc :as rpc]
         '[raft.sm :as sm])

(def rpc-addrs {1 ["127.0.0.1" 9711]
                2 ["127.0.0.1" 9712]
                3 ["127.0.0.1" 9713]})

;; Automatically follows NotLeader(leader-hint) redirects up to 6 hops:
(rpc/rpc-call-with-redirect!
  rpc-addrs 1
  {:op :kv-put :cmd (sm/encode-put 1 42) :client-id 1001 :request-id 1}
  6 4000)

;; When the nodes have certificates, the client needs its own, and who signed those of the nodes:
(require '[raft.links :as links])
(def certificates
  (links/certificates! {:cert "client.crt" :key "client.key" :ca "nodes-ca.crt"}))
(rpc/rpc-call-with-redirect! certificates rpc-addrs 1 {:op :status} 6 4000)
```

What a reply means:

| Reply | Meaning |
| --- | --- |
| `:ok true` | A write is committed by a majority. A `:read-index` was confirmed by a majority: any node that has applied up to that index gives a linearizable read. |
| `:error :not-leader` | Nothing was done; `:leader-hint` says who to ask. |
| `:error :overloaded` | Nothing was done: too many writes wait for their majority. |
| `:error :connect-failed` | Nothing was done: the request didn't go out whole. |
| `:error :unknown-outcome` | The leader was deposed first. The write may still be applied. |
| `:error :timeout` | No majority answered within 5 s. The write may still be applied. |

After the last two, or a connection that ended without a reply (`:eof`), send the same `:client-id` and `:request-id` again: Raft applies it once.

## The REPL

You need [jank](https://jank-lang.org), Leiningen, [Babashka](https://babashka.org), OpenSSL
and, for the proofs, [elan](https://github.com/leanprover/elan)
([on Linux, two more](../jank2lean/README.md#quickstart)). Jack in from your editor
(`cider-jack-in`, or "Jack-in" with Leiningen in Calva), or run `lein repl` in this folder:

```clojure
(require '[raft.proof.crash-safety :as crash] '[jank2lean :as l])
(l/explain crash/crash-vote-safety)
```

Proofs use [jank2lean](../jank2lean/README.md), the project next to this one. A program that
uses Raft needs only `src`.

## Proofs and tests

- Interactive / one suite: `lein repl` (then `(require 'raft.proof.crash-safety :reload)` and `(jank2lean/check-ns! 'raft.proof.crash-safety)`)
- Everything: `../jank2lean/tools/prove-all.sh --jobs 6` (writes [AUDIT_REPORT.md](AUDIT_REPORT.md))
- Deterministic fault simulator (`raft.sim`, zero `with-redefs`, in-memory C++ `SimFs` + discrete-event scheduler, ~54× real time single-core / ~77× across 6 cores): `lein compile-simulator`, then:
  - `./target/raft-simulator 1 200 5000` (200 seeded runs of 5 s simulated time each, under packet loss/duplication/delay, single-node & `:split` partitions, crashes, power loss with torn writes and POSIX `rename(2)` unsynced-name reversion, long freezes, disk errors, clock skew, and membership changes)
  - `./target/raft-simulator 42` (replay seed 42 aloud)
  - `./target/raft-simulator mistakes` and `./target/raft-simulator mistake 1 1 300 5000` (whether these runs notice a mistake that was made on purpose: 300 runs notice 8 of the 12. The others, numbers 2, 3, 10 and 12, need a rarer order of events; each is also made in the proofs, which notice it)
- Real processes crashed and restarted: `./tools/raft-prod-chaos.sh` and `./tools/raft-multiprocess-chaos.sh`
- One proof explained from scratch: [STATE_MACHINE_SAFETY.md](STATE_MACHINE_SAFETY.md)
- Proof engineering handbook: [../PROOFS.md](../PROOFS.md)
- What the proofs found: [BUGS_FOUND_BY_LEAN.md](BUGS_FOUND_BY_LEAN.md)
