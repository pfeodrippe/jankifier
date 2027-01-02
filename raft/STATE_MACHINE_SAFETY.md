# Two servers never disagree on what was committed

This file explains one theorem, `raft.proof.node-safety/state-machine-safety`, from scratch. You don't need
to know Raft or Lean. If you can read Clojure, you can read this.

- [The promise](#the-promise)
- [Raft in five minutes](#raft-in-five-minutes)
- [What goes wrong without it](#what-goes-wrong-without-it)
- [What the theorem says](#what-the-theorem-says)
- [What is real and what is modeled](#what-is-real-and-what-is-modeled)
- [How you prove something about any sequence of events](#how-you-prove-something-about-any-sequence-of-events)
- [Why Raft keeps the promise](#why-raft-keeps-the-promise)
- [How the proof is built](#how-the-proof-is-built)
- [Check it yourself](#check-it-yourself)
- [What it doesn't say](#what-it-doesnt-say)
- [Words used here](#words-used-here)

## The promise

You keep the same data on several servers, so that losing one doesn't lose the data. A client sends
a command, the servers agree on it, and the client is told "done".

The promise is:

> If two servers both say that a position of the list is final, they have the same command there.

It has to hold when servers crash in the middle of their work, when messages arrive late, twice or
never, and while servers are being added and removed.

Tests try some of those cases. The theorem covers all of them, for any number of servers and any
sequence of events.

## Raft in five minutes

Each server keeps a **log**, a list of commands in order. Raft's job is to make the logs agree.

- One server is the **leader**. It takes the commands and sends them to the others, the **followers**.
- Time is split into numbered **terms**. A term has at most one leader.
- A follower that hears nothing for a while becomes a **candidate**: it goes to the next term and asks
  for votes. With votes from a majority, it's the new leader.
- When an entry is on a majority of the servers, the leader marks it as **committed**. That means final:
  now it can be applied, and the client can be told.

This is a run of the real server code with three servers. Each log is shown as `[term command]`:

| Event | Server 1 | Server 2 | Server 3 |
|---|---|---|---|
| 1's timer fires, 2 says that it would vote for 1, and 1 asks for votes | candidate, term 1 | | |
| 2 gets the request and votes yes | | follower, term 1 | |
| 1 gets the vote: 2 of 3 is a majority | **leader**, term 1 | | |
| A client sends 42 to server 1 | `[1 42]` | | |
| 2 gets the entry and saves it | `[1 42]` | `[1 42]` | |
| 1 gets 2's answer | `[1 42]` **committed** | `[1 42]` | |

Server 3 got nothing at all, and that's fine: two of three is enough.

## What goes wrong without it

Raft is a small set of rules, and it isn't obvious that you need each of them. So I took one rule at a
time out of a copy of the server and ran it. Each time, two servers committed different things.

### 1. Vote only for someone whose log is as new as yours

| Event, with the rule missing | Server 1 | Server 2 | Server 3 |
|---|---|---|---|
| 1 leads term 1. It commits 42 with 2's help | `[1 42]` committed | `[1 42]` | empty |
| 3 never got 42. It asks for votes in term 2, and 2 says yes | `[1 42]` committed | `[1 42]` | empty, **leader** |
| 3 takes command 7 and sends it to 2 | `[1 42]` committed | `[2 7]` | `[2 7]` committed |

Position 1 is now 42 on one server and 7 on another, and both say it's final. The real server 2 refuses
to vote, because 3's log is older than its own, and 3 never leads.

### 2. Count copies only for entries of your own term

| Event, with the rule missing | Server 1 | Server 2 | Server 3 |
|---|---|---|---|
| 1 leads term 1 and takes 42, but nobody gets it | `[1 42]` | empty | empty |
| 3 leads term 2 with 2's vote and takes 7, but nobody gets it | `[1 42]` | empty | `[2 7]` |
| 1 leads term 3. It sends 42 to 2 and calls it committed | `[1 42]` committed | `[1 42]` | `[2 7]` |
| 3 leads term 4, because its last entry is newer. It takes 8 and sends both | `[1 42]` committed | `[2 7] [4 8]` | `[2 7] [4 8]` committed |

42 was on a majority, but it was an entry of an old term, and a server without it could still win. The
real server 1 doesn't call 42 committed here. It waits for an entry of its own term.

### 3. Change the members only after committing something in your own term

This one was missed for real. One-at-a-time member changes were published in 2014 in Raft's own
thesis, and the hole was found in 2015. With four servers and the rule missing:

- Server 1 leads term 1 and removes 4, but nobody else hears of it. For 1, the members are `[1 2 3]`.
- Server 4 leads term 2 and removes 1, then 2. For 3 and 4, the members are now `[3 4]`.
- In term 3, server 1 wins with 1 and 2, a majority of `[1 2 3]`. Server 3 wins with 3 and 4, a majority of
  `[3 4]`. **Two leaders in one term.**
- 1 takes 99 and commits it with 2. 3 takes 77 and commits it with 4.

One client was told that 99 is done, another that 77 is done, and the servers can't both be right. On the
real server the same events end with no leader and nothing committed.

## What the theorem says

This is the whole statement, from [node.jank](proofs/raft/proof/node.jank):

```clojure
(l/defclaim state-machine-safety []
  (l/forall [universe [:vec :i32] init [:vec :i32] actions [:vec DynAction]]
    (l/=> (m/dyn-ids-ok? universe init)
          (< (count actions) 2147483647)
          (s/commits-agree? (run-cluster universe init actions)))))
```

Piece by piece:

- **`l/forall`**: for every value of these three. Not for some examples, for all of them.
- **`universe`**: the ids of all the servers that will ever exist.
- **`init`**: the ones that are members at the start. The others wait to be added.
- **`actions`**: what happens, in order. Any list.
- **`l/=>`**: "if these hold, then". The ids must be sensible (different from each other, not 0 or -1, at least one
  member), and there are fewer than 2,147,483,647 actions, because the server counts with 32-bit numbers.
- **`run-cluster`**: starts the servers and does the actions one by one.
- **`commits-agree?`**: every two servers have the same entries up to the smaller of their commit positions.

An action is one of these:

| Action | What happens |
|---|---|
| `:deliver` | A message arrives, any of those ever sent |
| `:tick` | A server's timer fires: a leader sends a heartbeat, anyone else asks the others whether they would vote for it (PreVote), and starts an election when a majority says so |
| `:submit`, `:submit-client` | A client sends a command |
| `:compact` | A server throws away the start of its log and keeps a snapshot |
| `:add-peer`, `:remove-peer` | Someone asks to change the members |
| `:transfer` | A leader hands its place to another server, with a TimeoutNow message |

Any of them can also **crash** the server after any number of its disk writes and messages.

`run-cluster` never decides that an action is unlikely. The list can deliver the same message ten times,
fire all timers at once, or crash a server on each step.

## What is real and what is modeled

jank2lean translates the server's jank code to Lean, and the theorem is about that translation. Nobody
rewrote Raft for the proof.

| Real server code | Stand-in |
|---|---|
| `server/handle-ext!`, which takes every message, as in the node's own loop | Sending: the message goes to a list of all messages ever sent |
| `server/tick-at!`, `submit!`, `submit-client!` | Saving: the state goes to a list of disk writes |
| `server/compact!`, `add-peer!`, `remove-peer!` | The clock: any timer can fire at any moment |
| `server/transfer-leadership!` | |
| Everything they call in `raft.core`, `raft.cluster` and `raft.ops` | |

Commands are plain numbers in the model. The server only stores them and gives them back, so what's inside doesn't
matter.

A server in the model has three parts, from [crash.jank](proofs/raft/proof/crash.jank):

```clojure
(l/defstruct-model Node
  [[:mem RaftState]          ; the server's memory
   [:disk RaftState]         ; its last persisted state
   [:sent [:vec Message]]])  ; every message that left it
```

This makes the hard cases simple to describe:

- **A lost message** is one that `actions` never delivers.
- **A late or repeated message** is one that it delivers later, or again. Messages are never deleted.
- **A crash** keeps only the first few disk writes and messages of the step. The server then starts again from its
  disk with the real `core/restarted`: a follower with the term, vote and log it had saved.

## How you prove something about any sequence of events

You can't try all sequences, because there's no end to them. There's a standard way around it, and it's easier to
see on something smaller: money moving between two accounts.

```clojure
(l/defstruct-model Accounts [[:a :nat] [:b :nat]])

(defn transfer [accounts n]
  (if (<= n (:a accounts))
    {:a (- (:a accounts) n) :b (+ (:b accounts) n)}
    accounts))
(l/defschema transfer [[accounts Accounts] [n :nat]] Accounts)

(defn run-transfers [accounts amounts]
  (reduce transfer accounts amounts))
(l/defschema run-transfers [[accounts Accounts] [amounts [:vec :nat]]] Accounts)

(defn total [accounts] (+ (:a accounts) (:b accounts)))
(l/defschema total [[accounts Accounts]] :nat)
```

First prove that **one** transfer keeps the total, whatever the accounts and the amount are:

```clojure
(l/deflemma one-transfer-keeps-the-total
  [[accounts Accounts] [n :nat]]
  (= (total (transfer accounts n)) (total accounts))
  {:proof [(l/unfold total transfer) l/split [(l/simp) l/omega] [l/rfl]]})
```

Then **any list** of transfers keeps it, because each one starts from what the last one left:

```clojure
(l/defthm any-transfers-keep-the-total
  [[amounts [:vec :nat]] [accounts Accounts]]
  (= (total (run-transfers accounts amounts)) (total accounts))
  {:uses [one-transfer-keeps-the-total]
   :proof
   [(l/unfold run-transfers)
    (l/induction amounts :generalizing [accounts] :ih ih
      []         l/rfl
      [n & more] [(l/simp)
                  (l/rw [(ih (transfer accounts n))])
                  (l/exact (one-transfer-keeps-the-total accounts n))])]})
```

This is called **induction**. `[]` is the empty list. `[n & more]` is one more transfer, where `ih` says that the rest
already works. The thing that never changes is called the **invariant**.

Raft's proof has exactly this shape:

| Accounts | Raft |
|---|---|
| Two accounts | All the servers, and all messages ever sent |
| `transfer` | `cluster-step`: one action |
| The total stays the same | `dyn-inv?`: 17 facts stay true |
| `one-transfer-keeps-the-total` | `cluster-step-inv` |
| `any-transfers-keep-the-total` | `run-cluster-inv` |

The difference is the size of the invariant. "Two servers never disagree" isn't enough by itself: knowing only that,
you can't show that it's still true after the next message. You have to find everything else that is always
true and that the next step depends on. Finding those 17 facts is the hard part of this proof.

## Why Raft keeps the promise

The idea fits in five steps.

**1. Any two majorities share a server.** Two groups that are each more than half of the servers can't be
separate:

```clojure
(l/defthm two-majorities-overlap
  [[n :nat] [a :nat] [b :nat]]
  (l/given [ha [(> a (quot n 2)) "two halves need not meet"]
            hb [(> b (quot n 2)) "two halves need not meet"]]
    (> (+ a b) n)
    {:proof [l/omega]}))
```

**2. So a new leader heard from someone who has the committed entry.** The entry is on a majority, and the leader got
votes from a majority. At least one server is in both.

**3. That server only votes for a log as new as its own.** So the new leader has the entry too. This is rule 1
above, and rule 2 makes sure that "committed" is only said when this argument works.

**4. Followers copy the leader.** A follower takes an entry only if the one before it matches, so its log is the
same as the leader's up to there.

**5. So everything committed is the start of every later leader's log.** Two servers that both committed a position
got it from two leaders, and the later leader already had what the earlier one committed.

**Changing the members** puts step 1 at risk, because now the two majorities can be of different groups. Two rules
save it:

- **Only one server changes at a time.** A majority of `[1 2 3 4]` and a majority of `[1 2 4]` still share a server. A
  majority of `[1 2 3]` and one of `[3 4]` might not.
- **The leader first commits something in its own term.** Then no older leader with an unfinished change can
  still win. This is rule 3 above.

## How the proof is built

The end is in [node_safety.jank](proofs/raft/proof/node_safety.jank), and most of the work is in
[membership_safety.jank](proofs/raft/proof/membership_safety.jank). The numbers, with everything they use:

| | |
|---|---|
| Lemmas (small theorems it's built from) | 371 |
| Lines, with their statements | about 12,300 |
| Half of the lemmas have at most | 19 lines |
| The longest, `mv-dyn-peers` | 371 lines |

### The end is short

```clojure
(l/defthm state-machine-safety
  "No two nodes commit different entries at the same index, whatever happens to
  them."
  (n/state-machine-safety)
  {:proof
   [(l/intro universe init actions ok short)
    (l/obtain [_ inv] := (run-cluster-inv _ universe init actions ok (by (l/simp :using short))))
    (l/exact (commits-agree-of universe init _ _ inv))]})
```

It reads:

1. Take any servers, members and actions.
2. After all the actions, the 17 facts are true (`run-cluster-inv`).
3. When the 17 facts are true, no two servers disagree (`commits-agree-of`).

### Three things that exist only in the proof

The servers forget things. They compact their logs, and an old leader's log gets overwritten. The proof can't
forget them, so it keeps three notes of its own. They aren't in the server, and people call them **ghosts**:

| Name | What it remembers |
|---|---|
| `L` | Each server's full log, as if it had never been compacted |
| `G` | The log of each term's leader |
| `lid` | Who led each term |

### The 17 facts

They're together in `dyn-inv?`. You don't need to learn them, but this is what each says:

| Fact | In words |
|---|---|
| **About each server** | |
| `dyn-base-inv?` | What it has in memory is on its disk, and so are the votes it sent |
| `dyn-snaps-ok?` | What it compacted is the start of its full log |
| `dyn-peers-ok?` | The members it uses are those of the last change in its log |
| `dyn-terms-ok?` | It never sent a message of a term that it hasn't reached |
| **About leaders** | |
| `dyn-ghost-led?` | Each term's leader got votes from a majority, and no voter voted for someone else too |
| `dyn-leaders-ghost?` | A leader's log is the one noted for its term |
| `dyn-ghost-ok?` | Each change of members is by one server, and comes after a committed entry of the same term |
| `dyn-matches-ok?` | When a leader counts copies, each one is backed by a real answer |
| **About messages** | |
| `dyn-sent-ok?` | Entries on the network are a true piece of their leader's log |
| `dyn-snap-sent-ok?` | So are the snapshots |
| `dyn-acks-ok?` | A "got it" is about a position that the leader really has |
| `asked-ok?` | A request for votes tells the truth about the candidate's log |
| **About what lasts** | |
| `dyn-chains?` | Each log is the same as its leaders' logs, up to every entry |
| `dyn-kept?` | A server still has everything it said "got it" to |
| `dyn-granted-ok?` | Whoever gets a vote has everything that the voter said "got it" to |
| `dyn-complete?` | Each leader has every entry of the leaders before it |
| `dyn-commits-ok?` | Whatever a server calls committed is really on a majority |

The facts about what lasts have an exception, "unless that entry can never be committed". Entries that were never
committed can be lost, and that's allowed. The proof calls those entries **blocked**.

### Where the work is

Each kind of action has to keep all 17 facts. There's a lemma for most of the facts, with a name that starts with
`mv-dyn-`: `mv-dyn-kept`, `mv-dyn-complete` and so on. `dyn-mv-inv` puts them together, and it's the best place to start
reading.

A restart is a step of its own, and one lemma, `restart-dyn-inv`, keeps all 17 facts through it. It's short because the
facts are about what is on disk and what was sent, and a restart changes neither. What needs care is a leader that
crashes and comes back as a follower in the same term. It must not vote for someone else in that term, and it doesn't,
because its vote for itself is on its disk.

PreVote needed no new facts either. What starts an election is any server's timer in the smaller model, which can fire at
any moment, so it doesn't matter who agreed to it. The questions and answers change nothing. That a server does ask first has
its own theorem, `a-node-asks-before-an-election`. That a promise which comes late takes no leader away needs a clock, which
this proof leaves out: that is `raft.proof.elections-safety/a-leader-that-is-heard-is-left-alone`.

Handing over the leadership needed no new facts. The server that gets a TimeoutNow starts an election in the
term after the sender's. It ends up exactly like a server whose timer fired once for each term it was behind, and
that crashed each time after saving but before asking anyone for a vote, and whose timer then fires once more. All
of that was already covered, so `accepted-step` shows that the two are the same, and the 17 facts stay true.

The two lemmas with the ideas from [above](#why-raft-keeps-the-promise) are:

- `quorums-meet-one-diff`: majorities of two member lists that differ by one server share a server.
- `winner-complete`: whoever wins an election has every committed entry.

The rest is mostly careful bookkeeping: positions in lists, 32-bit numbers, and which branch of the code ran.

### It found real bugs

The proof couldn't be finished until these were fixed in the server
([BUGS_FOUND_BY_LEAN.md](BUGS_FOUND_BY_LEAN.md)):

- **Bug 7:** votes from removed servers were still counted, and members could change without telling the others.
- **Bug 8:** a leader could commit an entry with a majority of the new members when it needed one of the old.
- **Bug 9:** compacting the log could lose the list of members.

## Check it yourself

From the `raft` folder, start a REPL (`lein repl`, or your editor) and check the namespace:

```clojure
(require '[jank2lean :as l] '[raft.proof.node-safety :as ns])
(l/check-ns! 'raft.proof.node-safety)
```

Or verify the full project manifest (`../jank2lean/tools/prove-all.sh --jobs 6` or `lein prove --manifest tools/manifest.txt`). Each theorem prints a line like this one:

```
[check] raft.proof.node-safety/state-machine-safety :ok as expected
```

You can also inspect any single theorem interactively:

```clojure
(require '[jank2lean :as l]
         '[raft.proof.membership :as m]
         '[raft.proof.node :as n]
         '[raft.proof.node-safety :as ns])

(l/check! ns/state-machine-safety)   ; :status :ok

;; Rule 3 taken out: Lean runs those events and finds the two leaders.
(l/check! m/search-ongaro-2015-bug)  ; :status :counterexample
```

### Break it

Take a rule out of [core.jank](src/raft/core.jank) and check again. All six theorems fail each time. This is what
happened with the three rules above:

| Rule taken out | In the function | First step that fails |
|---|---|---|
| 1. Vote only for a log as new as yours | `vote-grant-condition?` | In `grant-spec`, a step that takes the condition apart |
| 2. Count copies only for your own term | `commit-index-next` | In `dyn-advance-commit-cases`, which says that the entry is of the leader's term |
| 3. Commit in your term before a change | `can-change-config?` | In `mv-dyn-ghost-ok`, where it looks for that committed entry |

A failed proof doesn't always mean that the code is wrong. In the first row the step fails only because the condition has a
different shape. So for each rule there is also a list of events where servers disagree when the rule is gone, and don't in the
real code. You don't have to edit anything to see it. This takes the rule out of the real function while it checks:

```clojure
(l/check! n/votes-for-an-older-log)          ; rule 1, :status :caught
(l/check! n/commits-an-older-term-by-count)  ; rule 2, :status :caught
(l/check! n/changes-members-too-early)       ; rule 3, :status :caught
(l/check! n/leads-without-asking)            ; a hand-over without votes, :status :caught
```

They are at the end of [node.jank](proofs/raft/proof/node.jank), and `:checks` in the result has the events.
[The report](AUDIT_REPORT.md#4-negative-non-vacuity-mutants) lists every known mistake that is tried like this, and the ones
that no theorem notices yet.

## What it doesn't say

It's a strong theorem, but it isn't about everything:

- **It doesn't say that anything gets done.** Servers that never commit also never disagree. Other
  theorems are about that, such as `cluster-commit-liveness`, with fixed members.
- **It trusts the disk.** After a crash, a server reads back exactly what it last saved. That the code does so
  has its own theorems, in `raft.proof.disk`.
- **It compares servers at one moment.** That what is committed now is still there later is
  `raft.proof.system-safety/one-history`.
- **It leaves out who belongs to the cluster.** That a confirmed change of the voters or the learners
  lasts is `raft.proof.members-safety/a-confirmed-change-of-members-lasts`.
- **It compares only what is still in the logs.** `same-store`, right after it in the file, compares what the
  committed commands made of the store, including the compacted ones. And `cluster-does-every-command-once`
  says that each command was done once, with fixed members.
- **It trusts the translation.** If jank2lean translated some jank code wrongly, the theorem would be about
  something else.

For what the theorem leaves out, such as disks, sockets and slow networks, the tests on real processes are the ones that find
the bugs. Bugs 15 to 18 were found that way.

## Words used here

| Word | Meaning |
|---|---|
| Log | A server's list of commands, in order |
| Entry | One item of the log: a term and a command, or a change of members |
| Term | A numbered period with at most one leader |
| Majority | More than half of the members |
| Committed | Final. It can be applied, and the client can be told |
| Commit index | The position up to which a server knows that its log is committed |
| Compact | Replace the start of the log with a snapshot, to save space |
| Lemma | A small theorem, used to prove a bigger one |
| Invariant | Something that is true at the start and stays true after every step |
| Induction | Proving it for the start and for one more step, so it holds for any number of steps |
| Ghost | Something that only the proof keeps track of |
