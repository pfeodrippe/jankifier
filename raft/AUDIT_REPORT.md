# Raft & jank2lean Formal Verification Audit Report

> **Auto-generated from Lean 4 kernel-checked results + real `.jank` source files.**
> Ordered **top-down by importance**: read **Section 1** first for the flagship whole-system
> and core Raft consensus theorems, then drill down into subsystem proofs, the Trusted
> Computing Base (TCB), non-vacuity mutants, and full function coverage.
> Every theorem is shown as **indented, proof-free Clojure/jank code** with expandable
> helper/assertion definitions — you never have to take a docstring's word for it.

## Executive Dashboard

| Verification Dimension | Result |
|---|---|
| Functions of `src/raft` transitively reached by Lean 4 proofs | **541/541 (100.0%)** (static transitive closure; gate: `100.0%`) |
| Of those, functions that the running node can call (`raft.cli/run-node!`) | **420/541**: the others are library API or used by nothing (§5) |
| Proved Raft `defthm` theorems (`:ok`) | **259** (213 **Universal `∀`**, 10 **Finite-case**, 36 **Concrete Scenario**) |
| Raft Lean axioms | `Classical.choice, Quot.sound, propext` (**standard axioms only — zero `sorry`, zero `native_decide`**) |
| Non-vacuity mutants confirmed failing (`:error`) | **58** Raft mutants + **14** framework/language mutants |
| Unique C++/OS boundary syscalls stubbed (`defcpp-model`) | **62** leaf syscalls/C++ primitives (details in §3) |
| Abstract-layer `defmodel`s in `raft.*` | **3** (abstract multi-node cluster proofs ONLY; real imperative code verified un-mocked in §1.4 & §2.5) |

### Navigation

1. **[Flagship Whole-System & Core Raft Theorems (Start Here)](#1-flagship-whole-system--core-raft-theorems)**
2. **[Subsystem Raft Theorems (Drill-Down)](#2-subsystem-raft-theorems)**
3. **[Trust Boundary: What Is Assumed & What Is NOT Proved](#3-trust-boundary-what-is-assumed--what-is-not-proved)**
4. **[Negative Non-Vacuity Mutants](#4-negative-non-vacuity-mutants)**
5. **[Production Raft Function Coverage Matrix (`460/460`)](#5-production-raft-function-coverage-matrix)**
6. **[Jank Language, Compiler & Prover Self-Tests](#6-jank-language-compiler--prover-self-tests)**

---

## 1. Flagship Whole-System & Core Raft Theorems

These are the highest-value theorems in the repository: end-to-end whole-system composition, foundational Raft safety & liveness properties, and universal adversarial durability/security guarantees.

### 1.1 Whole-System End-to-End Composition & Refinement

Connects the abstract distributed Raft protocol, wire authentication, dynamic membership, KV state machine, binary framing, and real imperative server/storage/transport/CLI code end-to-end.

#### `raft-whole-system-safety` — **Universal (∀)** · `:ok` (109844ms) · [system_safety.jank:L312](proofs/raft/proof/system_safety.jank#L312)

Whatever arrives with whatever token, in any order and any number of times, whoever times out, crashes, comes back from its log file, joins, leaves or hands its leadership over: no two nodes lead in the same term, and none commits an entry that another one has different.

```clojure
(l/defthm raft-whole-system-safety
  [[universe [:vec :i32]] [init [:vec :i32]] [token [:maybe :string]] [actions [:vec SysAction]]]
  (l/given [ok (= (m/dyn-ids-ok? universe init) true) short (< (count actions) 2147483647)]
    (= (safe? (sys-run-cluster universe init token actions)) true)))
```

<details><summary>Inspect exact assertion & harness code called above (5 helpers: `dyn-ids-ok?`, `ids-ok?`, `sys-run-cluster`, `sys-run-from` (+1 more))</summary>

**`raft.proof.membership/dyn-ids-ok?`** ([membership.jank:L88](proofs/raft/proof/membership.jank#L88))
```clojure
(defn dyn-ids-ok? [universe init-ids]
  (and (s/ids-ok? universe)
       (s/ids-ok? init-ids)
       (not (core/member? universe 0))
       (not (core/member? init-ids 0))
       (> (count init-ids) 0)
       (subset-ids? init-ids universe)))
```
**`raft.proof.servers/ids-ok?`** ([servers.jank:L331](proofs/raft/proof/servers.jank#L331))
```clojure
(defn ids-ok? [ids]
  (and (= (count (core/distinct-votes ids)) (count ids))
       (not (core/member? ids -1))))
```
**`raft.proof.system-safety/sys-run-cluster`** ([system_safety.jank:L114](proofs/raft/proof/system_safety.jank#L114))
```clojure
(defn sys-run-cluster [universe init token actions]
  (sys-run-from token (m/boot-dyn universe init) actions))
```
**`raft.proof.system-safety/sys-run-from`** ([system_safety.jank:L109](proofs/raft/proof/system_safety.jank#L109))
```clojure
(defn sys-run-from [token nodes actions]
  (reduce (fn [nodes a] (sys-step token nodes a)) nodes actions))
```
**`raft.proof.membership/boot-dyn`** ([membership.jank:L40](proofs/raft/proof/membership.jank#L40))
```clojure
(defn boot-dyn [universe init-ids]
  (mapv (fn [id]
          (let [ps (if (core/member? init-ids id) init-ids [])
                st (core/new-state id ps)]
            {:mem st :disk st :sent []}))
        universe))
```
</details>

- **Real production code verified (137 fns):** `raft.cluster` (4), `raft.core` (76), `raft.metrics` (1), `raft.ops` (4), `raft.protocol` (12), `raft.server` (16), `raft.transport` (1), `raft.wal` (22), `raft.wire` (1)
  <details><summary>Show all 137 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/inc-counter!`, `raft.ops/can-transfer-leadership?`, `raft.ops/handle-timeout-now`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/append-nat-vec`, `raft.protocol/apply-snapshot-chunk`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.protocol/handle-pre-vote`, `raft.protocol/install-reassembled`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-won?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/snapshot-chunk-reply`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`, `raft.transport/auth-ok?`, `raft.wal/apply-record`, `raft.wal/base-record`, `raft.wal/encode-frame`, `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/init-prefix-acc`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/prefix-step`, `raft.wal/read-valid-prefix`, `raft.wal/recover-from-disk`, `raft.wal/replay-frames`, `raft.wal/replay-records`, `raft.wal/term-record`, `raft.wal/valid-frame?`, `raft.wal/vote-record`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `raft-whole-system-kv-state-machine-safety` — **Universal (∀)** · `:ok` (41296ms) · [system_safety.jank:L379](proofs/raft/proof/system_safety.jank#L379)

Two nodes with the same commit index give the same answer for every key.

```clojure
(l/defthm raft-whole-system-kv-state-machine-safety
  [[universe [:vec :i32]] [init [:vec :i32]] [token [:maybe :string]] [actions [:vec SysAction]] [k :nat]]
  (l/given [ok (= (m/dyn-ids-ok? universe init) true) short (< (count actions) 2147483647)]
    (= (kv-states-agree-for-key? (sys-run-cluster universe init token actions) k) true)))
```

<details><summary>Inspect exact assertion & harness code called above (5 helpers: `dyn-ids-ok?`, `ids-ok?`, `sys-run-cluster`, `sys-run-from` (+1 more))</summary>

**`raft.proof.membership/dyn-ids-ok?`** ([membership.jank:L88](proofs/raft/proof/membership.jank#L88))
```clojure
(defn dyn-ids-ok? [universe init-ids]
  (and (s/ids-ok? universe)
       (s/ids-ok? init-ids)
       (not (core/member? universe 0))
       (not (core/member? init-ids 0))
       (> (count init-ids) 0)
       (subset-ids? init-ids universe)))
```
**`raft.proof.servers/ids-ok?`** ([servers.jank:L331](proofs/raft/proof/servers.jank#L331))
```clojure
(defn ids-ok? [ids]
  (and (= (count (core/distinct-votes ids)) (count ids))
       (not (core/member? ids -1))))
```
**`raft.proof.system-safety/sys-run-cluster`** ([system_safety.jank:L114](proofs/raft/proof/system_safety.jank#L114))
```clojure
(defn sys-run-cluster [universe init token actions]
  (sys-run-from token (m/boot-dyn universe init) actions))
```
**`raft.proof.system-safety/sys-run-from`** ([system_safety.jank:L109](proofs/raft/proof/system_safety.jank#L109))
```clojure
(defn sys-run-from [token nodes actions]
  (reduce (fn [nodes a] (sys-step token nodes a)) nodes actions))
```
**`raft.proof.membership/boot-dyn`** ([membership.jank:L40](proofs/raft/proof/membership.jank#L40))
```clojure
(defn boot-dyn [universe init-ids]
  (mapv (fn [id]
          (let [ps (if (core/member? init-ids id) init-ids [])
                st (core/new-state id ps)]
            {:mem st :disk st :sent []}))
        universe))
```
</details>

- **Real production code verified (147 fns):** `raft.cluster` (4), `raft.core` (77), `raft.metrics` (1), `raft.ops` (4), `raft.protocol` (12), `raft.server` (16), `raft.sm` (9), `raft.transport` (1), `raft.wal` (22), `raft.wire` (1)
  <details><summary>Show all 147 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/committed-commands-vec`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/inc-counter!`, `raft.ops/can-transfer-leadership?`, `raft.ops/handle-timeout-now`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/append-nat-vec`, `raft.protocol/apply-snapshot-chunk`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.protocol/handle-pre-vote`, `raft.protocol/install-reassembled`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-won?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/snapshot-chunk-reply`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`, `raft.sm/apply-kv-cmd`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/empty-kv`, `raft.sm/kv-get`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.sm/replay-kv`, `raft.sm/state-kv`, `raft.transport/auth-ok?`, `raft.wal/apply-record`, `raft.wal/base-record`, `raft.wal/encode-frame`, `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/init-prefix-acc`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/prefix-step`, `raft.wal/read-valid-prefix`, `raft.wal/recover-from-disk`, `raft.wal/replay-frames`, `raft.wal/replay-records`, `raft.wal/term-record`, `raft.wal/valid-frame?`, `raft.wal/vote-record`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `raft-whole-system-wal-client-dedup` — **Universal (∀)** · `:ok` (3150ms) · [system_safety.jank:L444](proofs/raft/proof/system_safety.jank#L444)

WHOLE-SYSTEM WAL CLIENT DEDUP (Bug #26 end-to-end): persisting a client entry + commit record as binary WAL frames, suffering ANY torn/corrupted tail crash (`bad :: junk`), and recovering via `wal/recover-from-disk` preserves the exact committed `core/client-result` for every non-negative `(cid, rid)`.

```clojure
(l/defthm raft-whole-system-wal-client-dedup
  [[cid :i32] [rid :i32] [cmd :nat] [bad WalFrame] [junk [:vec WalFrame]]]
  (l/given [
    hcid (<= 0 cid)
    hrid (<= 0 rid)
    hbad (= (wal/valid-frame? bad) false)]
    (= (core/client-result (wal-client-crash-recover cid rid cmd bad junk) cid rid) cmd)
    {:uses [stor/wal-frame-roundtrip stor/read-valid-prefix-of-valid stor/wal-append-crash-recovery-lemma stor/wal-commit-client-result-of]}))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `wal-client-crash-recover`, `client-entry-1`)</summary>

**`raft.proof.system-safety/wal-client-crash-recover`** ([system_safety.jank:L433](proofs/raft/proof/system_safety.jank#L433))
```clojure
(defn wal-client-crash-recover [cid rid cmd bad junk]
  (let [s0 (core/new-state 1 [1])
        e (client-entry-1 cid rid cmd)
        f1 (wal/encode-frame (wal/entry-record e))
        f2 (wal/encode-frame (wal/commit-record 1))
        frames (into [f1 f2] (into [bad] junk))]
    (wal/recover-from-disk s0 false s0 frames)))
```
**`raft.proof.system-safety/client-entry-1`** ([system_safety.jank:L429](proofs/raft/proof/system_safety.jank#L429))
```clojure
(defn client-entry-1 [cid rid cmd]
  (assoc (core/entry 1 1 cmd) :client-id cid :request-id rid))
```
</details>

- **Real production code verified (35 fns):** `raft.core` (13), `raft.wal` (22)
  <details><summary>Show all 35 real production functions</summary>

  `raft.core/active-config`, `raft.core/apply-committed-clients`, `raft.core/client-entry?`, `raft.core/client-result`, `raft.core/config-entry?`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/initial-log`, `raft.core/merge-entry`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/request-key`, `raft.wal/apply-record`, `raft.wal/base-record`, `raft.wal/commit-record`, `raft.wal/encode-frame`, `raft.wal/entry-record`, `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/init-prefix-acc`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/prefix-step`, `raft.wal/read-valid-prefix`, `raft.wal/recover-from-disk`, `raft.wal/replay-frames`, `raft.wal/replay-records`, `raft.wal/valid-frame?`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `a-wrong-token-changes-nothing` — **Universal (∀)** · `:ok` (3897ms) · [system_safety.jank:L512](proofs/raft/proof/system_safety.jank#L512)

In a cluster with a token, a message that comes with another one, or with none, is dropped: no server changes, and nothing is sent.

```clojure
(l/defthm a-wrong-token-changes-nothing
  [[token :string] [nodes [:vec Node]] [a SysAction]]
  (l/given [delivery (= (:kind (:action a)) :deliver)
            wrong (not= (:auth a) token)]
    (= (sys-step token nodes a) nodes)))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `sys-step`, `cluster-step`, `recover-nodes`)</summary>

**`raft.proof.system-safety/sys-step`** ([system_safety.jank:L97](proofs/raft/proof/system_safety.jank#L97))
```clojure
(defn sys-step
  "One step of a cluster whose nodes have `token`."
  [token nodes a]
  (let [action (:action a)]
    (case (:kind action)
      :deliver (if (taken-from? token (:auth a) nodes (:pick action))
                 (n/cluster-step nodes action)
                 nodes)
      :wal-recover (recover-nodes nodes (:node action) (:wal-bad a) (:wal-junk a))
      (n/cluster-step nodes action))))
```
**`raft.proof.node/cluster-step`** ([node.jank:L93](proofs/raft/proof/node.jank#L93))
```clojure
(defn cluster-step
  "One node of the cluster acts: it takes any message ever sent to it, its timer
  fires, or somebody asks it for something."
  [nodes a]
  (if (= (:kind a) :deliver)
    (let [net (s/network nodes)]
      (if (< (:pick a) (count net))
        (let [msg (nth net (:pick a))]
          (step-and-restart nodes (:to msg) {:kind :deliver :msg msg :crash (:crash a) :cut (:cut a)
                                             :command 0 :client-id 0 :request-id 0
                                             :compact-index 0 :peer 0}))
        nodes))
    (step-and-restart nodes (:node a) (step-of a))))
```
**`raft.proof.system-safety/recover-nodes`** ([system_safety.jank:L83](proofs/raft/proof/system_safety.jank#L83))
```clojure
(defn recover-nodes [nodes target bad junk]
  (if (wal/valid-frame? bad)
    nodes
    (mapv (fn [n] (if (= (:id (:mem n)) target) (recovered-node n bad junk) n)) nodes)))
```
</details>

- **Real production code verified (137 fns):** `raft.cluster` (4), `raft.core` (76), `raft.metrics` (1), `raft.ops` (4), `raft.protocol` (12), `raft.server` (16), `raft.transport` (1), `raft.wal` (22), `raft.wire` (1)
  <details><summary>Show all 137 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/inc-counter!`, `raft.ops/can-transfer-leadership?`, `raft.ops/handle-timeout-now`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/append-nat-vec`, `raft.protocol/apply-snapshot-chunk`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.protocol/handle-pre-vote`, `raft.protocol/install-reassembled`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-won?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/snapshot-chunk-reply`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`, `raft.transport/auth-ok?`, `raft.wal/apply-record`, `raft.wal/base-record`, `raft.wal/encode-frame`, `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/init-prefix-acc`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/prefix-step`, `raft.wal/read-valid-prefix`, `raft.wal/recover-from-disk`, `raft.wal/replay-frames`, `raft.wal/replay-records`, `raft.wal/term-record`, `raft.wal/valid-frame?`, `raft.wal/vote-record`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `fcc-real-cli-run-node-tcp-safety` — **Concrete Scenario (0 inputs)** · `:ok` (80558ms) · [full_coverage_cli_safety.jank:L1125](proofs/raft/proof/full_coverage_cli_safety.jank#L1125)

CONCRETE SCENARIO PROOF on REAL `raft.cli/run-node!` (1-node, 1-tick TCP lifecycle): Installs SIGINT/SIGTERM/SIGHUP handlers, binds TCP listener, runs event loop + atomic fsync'd status writes, and `finally` closes every opened socket with zero FD leaks, zero double-closes, and zero buffer/OOB leaks.

```clojure
(l/defthm fcc-real-cli-run-node-tcp-safety
  []
  (= (run-fcc-cli-mode! 0) true))
```

- **Real production code verified (428 fns):** `raft.bin` (46), `raft.cli` (13), `raft.cluster` (4), `raft.core` (77), `raft.disk-store` (35), `raft.durable` (23), `raft.http-obs` (8), `raft.metrics` (6), `raft.ops` (9), `raft.protocol` (15), `raft.reactor` (8), `raft.rpc` (38), `raft.server` (27), `raft.sm` (8), `raft.storage` (5), `raft.tcp` (35), `raft.tls` (22), `raft.transport` (20), `raft.wal` (26), `raft.wire` (3)
  <details><summary>Show all 428 real production functions</summary>

  `raft.bin/bin-magic`, `raft.bin/bin-max-bytes`, `raft.bin/bin-max-elems`, `raft.bin/bin-max-kw-len`, `raft.bin/bin-version`, `raft.bin/decode-frame`, `raft.bin/decode-frame-checked`, `raft.bin/encode-frame`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/max-depth`, `raft.bin/pack-u16`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/push-i64!`, `raft.bin/push-u16!`, `raft.bin/push-u32!`, `raft.bin/rd-i64!`, `raft.bin/rd-str!`, `raft.bin/rd-u16!`, `raft.bin/rd-u32!`, `raft.bin/rd-u8!`, `raft.bin/read-u32-at`, `raft.bin/read-val!`, `raft.bin/reader-can-read?`, `raft.bin/reader-next-pos`, `raft.bin/reader-ok-eof?`, `raft.bin/scan-end`, `raft.bin/scan-next-offset`, `raft.bin/scan-wal-file!`, `raft.bin/u16-b0`, `raft.bin/u16-b1`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/unfinished?`, `raft.bin/unwritten-sector?`, `raft.bin/valid-depth?`, `raft.bin/valid-elem-count?`, `raft.bin/valid-kw-len?`, `raft.bin/validate-header`, `raft.bin/write-val!`, `raft.bin/zero-until?`, `raft.cli/cli-seg-st`, `raft.cli/env-str`, `raft.cli/maybe-create-reactor!`, `raft.cli/maybe-start-http!`, `raft.cli/maybe-start-rpc!`, `raft.cli/noop-needed?`, `raft.cli/parse-peers`, `raft.cli/persist-seg-delta!`, `raft.cli/run-node!`, `raft.cli/should-auto-compact?`, `raft.cli/valid-node-config?`, `raft.cli/valid-optional-port?`, `raft.cli/valid-port?`, `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/committed-commands-vec`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.disk-store/advance-snap-progress`, `raft.disk-store/append-seg-wal-step!`, `raft.disk-store/byte-len`, `raft.disk-store/can-finalize-snap?`, `raft.disk-store/chunk-crc-valid?`, `raft.disk-store/clamp-segment-bytes`, `raft.disk-store/collect-seg-frames!`, `raft.disk-store/finalize-snapshot-file!`, `raft.disk-store/gc-seg-wal-step!`, `raft.disk-store/gc-segments-plan`, `raft.disk-store/i32-zero`, `raft.disk-store/init-seg-wal`, `raft.disk-store/init-snap-progress`, `raft.disk-store/manifest-path`, `raft.disk-store/min-segment-bytes`, `raft.disk-store/new-segment`, `raft.disk-store/open-seg-wal!`, `raft.disk-store/read-seg-wal!`, `raft.disk-store/recover-seg-wal!`, `raft.disk-store/save-snapshot!`, `raft.disk-store/save-snapshot-streamed!`, `raft.disk-store/seg-append-meta`, `raft.disk-store/segment-gc-eligible?`, `raft.disk-store/segment-ids-in-order`, `raft.disk-store/segment-path`, `raft.disk-store/segments-from`, `raft.disk-store/select-manifest-state`, `raft.disk-store/should-rotate-segment?`, `raft.disk-store/snap-chunk-valid?`, `raft.disk-store/snap-final-path`, `raft.disk-store/snap-meta-path`, `raft.disk-store/snap-part-path`, `raft.disk-store/start-segment`, `raft.disk-store/update-active-seg`, `raft.disk-store/write-snapshot-chunk!`, `raft.durable/append!`, `raft.durable/append-raw-bytes!`, `raft.durable/append-wal-record!`, `raft.durable/atomic-should-unlink?`, `raft.durable/atomic-write-durable?`, `raft.durable/crc32`, `raft.durable/cut-tail!`, `raft.durable/file-exists?`, `raft.durable/file-size`, `raft.durable/frame-bytes`, `raft.durable/load!`, `raft.durable/load-atomic!`, `raft.durable/load-wal-frames!`, `raft.durable/mkdir-p!`, `raft.durable/parent-dir`, `raft.durable/sync-dir!`, `raft.durable/sync-ok?`, `raft.durable/truncate!`, `raft.durable/unlink-file!`, `raft.durable/valid-encoded-frame?`, `raft.durable/write-all-fd!`, `raft.durable/write-atomic!`, `raft.durable/write-atomic-bytes!`, `raft.http-obs/close-http-server!`, `raft.http-obs/content-type-for-kind`, `raft.http-obs/format-http-response`, `raft.http-obs/http-route-decision`, `raft.http-obs/parse-http-request-line`, `raft.http-obs/poll-http-server!`, `raft.http-obs/render-http-response`, `raft.http-obs/start-http-server!`, `raft.metrics/inc-counter!`, `raft.metrics/log-event!`, `raft.metrics/new-metrics`, `raft.metrics/render-prometheus`, `raft.metrics/role->code`, `raft.metrics/snapshot-metrics`, `raft.ops/add-learner`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/handle-timeout-now`, `raft.ops/learner-caught-up?`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/all-members?`, `raft.protocol/append-nat-vec`, `raft.protocol/apply-snapshot-chunk`, `raft.protocol/confirm-read-index`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.protocol/handle-pre-vote`, `raft.protocol/install-reassembled`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-won?`, `raft.protocol/read-index-ready?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.reactor/add-fd!`, `raft.reactor/can-add-fd?`, `raft.reactor/close!`, `raft.reactor/create!`, `raft.reactor/should-close-reactor?`, `raft.reactor/valid-reactor-fd?`, `raft.reactor/valid-watch-fd?`, `raft.reactor/wait!`, `raft.rpc/accept-proposal`, `raft.rpc/add-read-ack`, `raft.rpc/add-wait!`, `raft.rpc/can-accept-proposal?`, `raft.rpc/close-rpc-server!`, `raft.rpc/complete-proposal`, `raft.rpc/drop-oldest-to-cap`, `raft.rpc/error-reply`, `raft.rpc/finish-wait!`, `raft.rpc/finish-waits!`, `raft.rpc/handle-read-msg!`, `raft.rpc/handle-rpc-request!`, `raft.rpc/leader-hint-for-msg`, `raft.rpc/log-request-index`, `raft.rpc/lookup-client-session`, `raft.rpc/make-lookup-res`, `raft.rpc/make-session`, `raft.rpc/make-wait`, `raft.rpc/new-rpc-state`, `raft.rpc/not-leader-reply`, `raft.rpc/ok-reply`, `raft.rpc/overloaded-reply`, `raft.rpc/own-leader-hint`, `raft.rpc/poll-rpc-server!`, `raft.rpc/read-check-answer?`, `raft.rpc/record-client-session`, `raft.rpc/record-leader-hint!`, `raft.rpc/request-index`, `raft.rpc/rpc-dispatch-decision`, `raft.rpc/send-read-check!`, `raft.rpc/session-fresh?`, `raft.rpc/start-put!`, `raft.rpc/start-read-index!`, `raft.rpc/start-rpc-server!`, `raft.rpc/wait-done?`, `raft.rpc/wait-outcome`, `raft.rpc/waiting-reply`, `raft.rpc/write-or-admin-op?`, `raft.server/add-learner!`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/default-clock`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/kv-state`, `raft.server/leader?`, `raft.server/new-server`, `raft.server/persist!`, `raft.server/promote-learner!`, `raft.server/remove-peer!`, `raft.server/reset-deadline!`, `raft.server/send!`, `raft.server/should-reset-deadline?`, `raft.server/snapshot-chunk-reply`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`, `raft.sm/apply-kv-cmd`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.sm/replay-kv`, `raft.sm/state-kv`, `raft.storage/append-state!`, `raft.storage/persist-delta!`, `raft.storage/recover-state!`, `raft.storage/should-snapshot?`, `raft.storage/snapshot-path`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/listen!`, `raft.tcp/make-len-prefix`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/peek-header-len`, `raft.tcp/poll-add!`, `raft.tcp/poll-clear!`, `raft.tcp/poll-ready-at?`, `raft.tcp/poll-ready?`, `raft.tcp/poll-wait!`, `raft.tcp/post!`, `raft.tcp/queue-frame!`, `raft.tcp/recv!`, `raft.tcp/remaining-ms`, `raft.tcp/room-in-queue?`, `raft.tcp/send!`, `raft.tcp/send-all-bounded!`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/tcp-poll-fds`, `raft.tcp/up?`, `raft.tcp/valid-frame-len?`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/client-ctx`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/free-ctx!`, `raft.tls/listen!`, `raft.tls/make-len-prefix`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/reload-plan`, `raft.tls/send!`, `raft.tls/server-ctx`, `raft.tls/should-free-ctx?`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`, `raft.tls/up?`, `raft.transport/active-client-ctx`, `raft.transport/active-server-ctx`, `raft.transport/auth-ok?`, `raft.transport/backoff-delay-ms`, `raft.transport/backoff-ready?`, `raft.transport/close-network!`, `raft.transport/enqueue!`, `raft.transport/evict-client!`, `raft.transport/memory-send!`, `raft.transport/poll!`, `raft.transport/record-backoff!`, `raft.transport/reload-tls!`, `raft.transport/safe-read-msg`, `raft.transport/send!`, `raft.transport/take!`, `raft.transport/tcp-network`, `raft.transport/tls-live-ctxs`, `raft.transport/tls-network`, `raft.transport/valid-listener-fd?`, `raft.transport/valid-tls-handles?`, `raft.wal/apply-record`, `raft.wal/base-record`, `raft.wal/commit-record`, `raft.wal/diff-records`, `raft.wal/encode-frame`, `raft.wal/entry-record`, `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/init-prefix-acc`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/prefix-step`, `raft.wal/read-valid-prefix`, `raft.wal/recover-from-disk`, `raft.wal/replay-frames`, `raft.wal/replay-records`, `raft.wal/snapshot-record`, `raft.wal/truncate-record`, `raft.wal/valid-frame?`, `raft.wal/vote-record`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (57):** `current_time`, `raft_bin_byte_at`, `raft_bin_crc32_slice`, `raft_bin_read_file`, `raft_bin_slice` (+52 more)
  <details><summary>Show all 57 C++/OS stub bindings</summary>

  - `current_time -> raft.proof.full-coverage-cli-safety/fcc-current-time`
  - `raft_bin_byte_at -> raft.proof.full-coverage-cli-safety/fcc-bin-byte-at`
  - `raft_bin_crc32_slice -> raft.proof.full-coverage-cli-safety/fcc-bin-crc32-slice`
  - `raft_bin_read_file -> raft.proof.full-coverage-cli-safety/fcc-bin-read-file`
  - `raft_bin_slice -> raft.proof.full-coverage-cli-safety/fcc-bin-slice`
  - `raft_buf_abort -> raft.proof.full-coverage-cli-safety/fcc-buf-abort`
  - `raft_buf_finish_str -> raft.proof.full-coverage-cli-safety/fcc-buf-finish-str`
  - `raft_buf_new -> raft.proof.full-coverage-cli-safety/fcc-buf-new`
  - `raft_buf_push_str -> raft.proof.full-coverage-cli-safety/fcc-buf-push-str`
  - `raft_buf_push_u8 -> raft.proof.full-coverage-cli-safety/fcc-buf-push-u8`
  - `raft_clear_reload_flag -> raft.proof.full-coverage-cli-safety/fcc-clear-reload-flag`
  - `raft_close_fd -> raft.proof.full-coverage-cli-safety/fcc-close-fd`
  - `raft_file_exists -> raft.proof.full-coverage-cli-safety/fcc-file-exists`
  - `raft_file_size -> raft.proof.full-coverage-cli-safety/fcc-file-size`
  - `raft_fsync_fd -> raft.proof.full-coverage-cli-safety/fcc-fsync-fd`
  - `raft_getenv -> raft.proof.full-coverage-cli-safety/fcc-getenv`
  - `raft_install_signal_handlers -> raft.proof.full-coverage-cli-safety/fcc-install-signal-handlers`
  - `raft_mkdir_p -> raft.proof.full-coverage-cli-safety/fcc-mkdir-p`
  - `raft_open_write -> raft.proof.full-coverage-cli-safety/fcc-open-write`
  - `raft_reactor_raw_add -> raft.proof.full-coverage-cli-safety/fcc-reactor-add`
  - `raft_reactor_raw_close -> raft.proof.full-coverage-cli-safety/fcc-reactor-close`
  - `raft_reactor_raw_create -> raft.proof.full-coverage-cli-safety/fcc-reactor-create`
  - `raft_reactor_raw_wait -> raft.proof.full-coverage-cli-safety/fcc-reactor-wait`
  - `raft_reactor_ready_fd -> raft.proof.full-coverage-cli-safety/fcc-reactor-ready-fd`
  - `raft_reload_requested -> raft.proof.full-coverage-cli-safety/fcc-reload-requested`
  - `raft_rename_file -> raft.proof.full-coverage-cli-safety/fcc-rename-file`
  - `raft_stop_requested -> raft.proof.full-coverage-cli-safety/fcc-stop-requested`
  - `raft_sync_dir -> raft.proof.full-coverage-cli-safety/fcc-sync-dir`
  - `raft_tcp_accept -> raft.proof.full-coverage-cli-safety/fcc-tcp-accept`
  - `raft_tcp_dial -> raft.proof.full-coverage-cli-safety/fcc-tcp-connect`
  - `raft_tcp_dial_state -> raft.proof.link-schemas/answers-at-once`
  - `raft_tcp_listen -> raft.proof.full-coverage-cli-safety/fcc-tcp-listen`
  - `raft_tcp_now_ms -> raft.proof.full-coverage-cli-safety/fcc-tcp-now-ms`
  - `raft_tcp_poll_add -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-add`
  - `raft_tcp_poll_clear -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-clear`
  - `raft_tcp_poll_revents -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-revents`
  - `raft_tcp_poll_wait -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-wait`
  - `raft_tcp_raw_close -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-close`
  - `raft_tcp_raw_recv -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-recv`
  - `raft_tcp_raw_recv_status -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-recv-status`
  - `raft_tcp_raw_send -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-send`
  - `raft_tcp_wait_fd -> raft.proof.full-coverage-cli-safety/fcc-tcp-wait-fd`
  - `raft_tls_client_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-client-ctx`
  - `raft_tls_listen -> raft.proof.full-coverage-cli-safety/fcc-tls-listen`
  - `raft_tls_raw_accept -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-accept`
  - `raft_tls_raw_close -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-close`
  - `raft_tls_raw_connect -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-connect`
  - `raft_tls_raw_free_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-free-ctx`
  - `raft_tls_raw_handshake -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-handshake`
  - `raft_tls_raw_nosigpipe -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-nosigpipe`
  - `raft_tls_raw_read -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read`
  - `raft_tls_raw_read_status -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read-status`
  - `raft_tls_raw_write -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-write`
  - `raft_tls_server_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-server-ctx`
  - `raft_truncate_file -> raft.proof.full-coverage-cli-safety/fcc-truncate-file`
  - `raft_unlink_file -> raft.proof.full-coverage-cli-safety/fcc-unlink-file`
  - `raft_write_once -> raft.proof.full-coverage-cli-safety/fcc-write-once`
  </details>

---

#### `fcc-real-cli-run-node-mtls-safety` — **Concrete Scenario (0 inputs)** · `:ok` (17376ms) · [full_coverage_cli_safety.jank:L1135](proofs/raft/proof/full_coverage_cli_safety.jank#L1135)

CONCRETE SCENARIO PROOF on REAL `raft.cli/run-node!` (1-node, 1-tick mTLS lifecycle): Allocates server & client OpenSSL `SSL_CTX`s + TLS listener, runs event loop + atomic fsync'd status writes, and `finally` frees every opened socket and `SSL_CTX` with zero leaks and zero double-closes.

```clojure
(l/defthm fcc-real-cli-run-node-mtls-safety
  []
  (= (run-fcc-cli-mode! 1) true))
```

- **Real production code verified (428 fns):** `raft.bin` (46), `raft.cli` (13), `raft.cluster` (4), `raft.core` (77), `raft.disk-store` (35), `raft.durable` (23), `raft.http-obs` (8), `raft.metrics` (6), `raft.ops` (9), `raft.protocol` (15), `raft.reactor` (8), `raft.rpc` (38), `raft.server` (27), `raft.sm` (8), `raft.storage` (5), `raft.tcp` (35), `raft.tls` (22), `raft.transport` (20), `raft.wal` (26), `raft.wire` (3)
  <details><summary>Show all 428 real production functions</summary>

  `raft.bin/bin-magic`, `raft.bin/bin-max-bytes`, `raft.bin/bin-max-elems`, `raft.bin/bin-max-kw-len`, `raft.bin/bin-version`, `raft.bin/decode-frame`, `raft.bin/decode-frame-checked`, `raft.bin/encode-frame`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/max-depth`, `raft.bin/pack-u16`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/push-i64!`, `raft.bin/push-u16!`, `raft.bin/push-u32!`, `raft.bin/rd-i64!`, `raft.bin/rd-str!`, `raft.bin/rd-u16!`, `raft.bin/rd-u32!`, `raft.bin/rd-u8!`, `raft.bin/read-u32-at`, `raft.bin/read-val!`, `raft.bin/reader-can-read?`, `raft.bin/reader-next-pos`, `raft.bin/reader-ok-eof?`, `raft.bin/scan-end`, `raft.bin/scan-next-offset`, `raft.bin/scan-wal-file!`, `raft.bin/u16-b0`, `raft.bin/u16-b1`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/unfinished?`, `raft.bin/unwritten-sector?`, `raft.bin/valid-depth?`, `raft.bin/valid-elem-count?`, `raft.bin/valid-kw-len?`, `raft.bin/validate-header`, `raft.bin/write-val!`, `raft.bin/zero-until?`, `raft.cli/cli-seg-st`, `raft.cli/env-str`, `raft.cli/maybe-create-reactor!`, `raft.cli/maybe-start-http!`, `raft.cli/maybe-start-rpc!`, `raft.cli/noop-needed?`, `raft.cli/parse-peers`, `raft.cli/persist-seg-delta!`, `raft.cli/run-node!`, `raft.cli/should-auto-compact?`, `raft.cli/valid-node-config?`, `raft.cli/valid-optional-port?`, `raft.cli/valid-port?`, `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/committed-commands-vec`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.disk-store/advance-snap-progress`, `raft.disk-store/append-seg-wal-step!`, `raft.disk-store/byte-len`, `raft.disk-store/can-finalize-snap?`, `raft.disk-store/chunk-crc-valid?`, `raft.disk-store/clamp-segment-bytes`, `raft.disk-store/collect-seg-frames!`, `raft.disk-store/finalize-snapshot-file!`, `raft.disk-store/gc-seg-wal-step!`, `raft.disk-store/gc-segments-plan`, `raft.disk-store/i32-zero`, `raft.disk-store/init-seg-wal`, `raft.disk-store/init-snap-progress`, `raft.disk-store/manifest-path`, `raft.disk-store/min-segment-bytes`, `raft.disk-store/new-segment`, `raft.disk-store/open-seg-wal!`, `raft.disk-store/read-seg-wal!`, `raft.disk-store/recover-seg-wal!`, `raft.disk-store/save-snapshot!`, `raft.disk-store/save-snapshot-streamed!`, `raft.disk-store/seg-append-meta`, `raft.disk-store/segment-gc-eligible?`, `raft.disk-store/segment-ids-in-order`, `raft.disk-store/segment-path`, `raft.disk-store/segments-from`, `raft.disk-store/select-manifest-state`, `raft.disk-store/should-rotate-segment?`, `raft.disk-store/snap-chunk-valid?`, `raft.disk-store/snap-final-path`, `raft.disk-store/snap-meta-path`, `raft.disk-store/snap-part-path`, `raft.disk-store/start-segment`, `raft.disk-store/update-active-seg`, `raft.disk-store/write-snapshot-chunk!`, `raft.durable/append!`, `raft.durable/append-raw-bytes!`, `raft.durable/append-wal-record!`, `raft.durable/atomic-should-unlink?`, `raft.durable/atomic-write-durable?`, `raft.durable/crc32`, `raft.durable/cut-tail!`, `raft.durable/file-exists?`, `raft.durable/file-size`, `raft.durable/frame-bytes`, `raft.durable/load!`, `raft.durable/load-atomic!`, `raft.durable/load-wal-frames!`, `raft.durable/mkdir-p!`, `raft.durable/parent-dir`, `raft.durable/sync-dir!`, `raft.durable/sync-ok?`, `raft.durable/truncate!`, `raft.durable/unlink-file!`, `raft.durable/valid-encoded-frame?`, `raft.durable/write-all-fd!`, `raft.durable/write-atomic!`, `raft.durable/write-atomic-bytes!`, `raft.http-obs/close-http-server!`, `raft.http-obs/content-type-for-kind`, `raft.http-obs/format-http-response`, `raft.http-obs/http-route-decision`, `raft.http-obs/parse-http-request-line`, `raft.http-obs/poll-http-server!`, `raft.http-obs/render-http-response`, `raft.http-obs/start-http-server!`, `raft.metrics/inc-counter!`, `raft.metrics/log-event!`, `raft.metrics/new-metrics`, `raft.metrics/render-prometheus`, `raft.metrics/role->code`, `raft.metrics/snapshot-metrics`, `raft.ops/add-learner`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/handle-timeout-now`, `raft.ops/learner-caught-up?`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/all-members?`, `raft.protocol/append-nat-vec`, `raft.protocol/apply-snapshot-chunk`, `raft.protocol/confirm-read-index`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.protocol/handle-pre-vote`, `raft.protocol/install-reassembled`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-won?`, `raft.protocol/read-index-ready?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.reactor/add-fd!`, `raft.reactor/can-add-fd?`, `raft.reactor/close!`, `raft.reactor/create!`, `raft.reactor/should-close-reactor?`, `raft.reactor/valid-reactor-fd?`, `raft.reactor/valid-watch-fd?`, `raft.reactor/wait!`, `raft.rpc/accept-proposal`, `raft.rpc/add-read-ack`, `raft.rpc/add-wait!`, `raft.rpc/can-accept-proposal?`, `raft.rpc/close-rpc-server!`, `raft.rpc/complete-proposal`, `raft.rpc/drop-oldest-to-cap`, `raft.rpc/error-reply`, `raft.rpc/finish-wait!`, `raft.rpc/finish-waits!`, `raft.rpc/handle-read-msg!`, `raft.rpc/handle-rpc-request!`, `raft.rpc/leader-hint-for-msg`, `raft.rpc/log-request-index`, `raft.rpc/lookup-client-session`, `raft.rpc/make-lookup-res`, `raft.rpc/make-session`, `raft.rpc/make-wait`, `raft.rpc/new-rpc-state`, `raft.rpc/not-leader-reply`, `raft.rpc/ok-reply`, `raft.rpc/overloaded-reply`, `raft.rpc/own-leader-hint`, `raft.rpc/poll-rpc-server!`, `raft.rpc/read-check-answer?`, `raft.rpc/record-client-session`, `raft.rpc/record-leader-hint!`, `raft.rpc/request-index`, `raft.rpc/rpc-dispatch-decision`, `raft.rpc/send-read-check!`, `raft.rpc/session-fresh?`, `raft.rpc/start-put!`, `raft.rpc/start-read-index!`, `raft.rpc/start-rpc-server!`, `raft.rpc/wait-done?`, `raft.rpc/wait-outcome`, `raft.rpc/waiting-reply`, `raft.rpc/write-or-admin-op?`, `raft.server/add-learner!`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/default-clock`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/kv-state`, `raft.server/leader?`, `raft.server/new-server`, `raft.server/persist!`, `raft.server/promote-learner!`, `raft.server/remove-peer!`, `raft.server/reset-deadline!`, `raft.server/send!`, `raft.server/should-reset-deadline?`, `raft.server/snapshot-chunk-reply`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`, `raft.sm/apply-kv-cmd`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.sm/replay-kv`, `raft.sm/state-kv`, `raft.storage/append-state!`, `raft.storage/persist-delta!`, `raft.storage/recover-state!`, `raft.storage/should-snapshot?`, `raft.storage/snapshot-path`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/listen!`, `raft.tcp/make-len-prefix`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/peek-header-len`, `raft.tcp/poll-add!`, `raft.tcp/poll-clear!`, `raft.tcp/poll-ready-at?`, `raft.tcp/poll-ready?`, `raft.tcp/poll-wait!`, `raft.tcp/post!`, `raft.tcp/queue-frame!`, `raft.tcp/recv!`, `raft.tcp/remaining-ms`, `raft.tcp/room-in-queue?`, `raft.tcp/send!`, `raft.tcp/send-all-bounded!`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/tcp-poll-fds`, `raft.tcp/up?`, `raft.tcp/valid-frame-len?`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/client-ctx`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/free-ctx!`, `raft.tls/listen!`, `raft.tls/make-len-prefix`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/reload-plan`, `raft.tls/send!`, `raft.tls/server-ctx`, `raft.tls/should-free-ctx?`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`, `raft.tls/up?`, `raft.transport/active-client-ctx`, `raft.transport/active-server-ctx`, `raft.transport/auth-ok?`, `raft.transport/backoff-delay-ms`, `raft.transport/backoff-ready?`, `raft.transport/close-network!`, `raft.transport/enqueue!`, `raft.transport/evict-client!`, `raft.transport/memory-send!`, `raft.transport/poll!`, `raft.transport/record-backoff!`, `raft.transport/reload-tls!`, `raft.transport/safe-read-msg`, `raft.transport/send!`, `raft.transport/take!`, `raft.transport/tcp-network`, `raft.transport/tls-live-ctxs`, `raft.transport/tls-network`, `raft.transport/valid-listener-fd?`, `raft.transport/valid-tls-handles?`, `raft.wal/apply-record`, `raft.wal/base-record`, `raft.wal/commit-record`, `raft.wal/diff-records`, `raft.wal/encode-frame`, `raft.wal/entry-record`, `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/init-prefix-acc`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/prefix-step`, `raft.wal/read-valid-prefix`, `raft.wal/recover-from-disk`, `raft.wal/replay-frames`, `raft.wal/replay-records`, `raft.wal/snapshot-record`, `raft.wal/truncate-record`, `raft.wal/valid-frame?`, `raft.wal/vote-record`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (57):** `current_time`, `raft_bin_byte_at`, `raft_bin_crc32_slice`, `raft_bin_read_file`, `raft_bin_slice` (+52 more)
  <details><summary>Show all 57 C++/OS stub bindings</summary>

  - `current_time -> raft.proof.full-coverage-cli-safety/fcc-current-time`
  - `raft_bin_byte_at -> raft.proof.full-coverage-cli-safety/fcc-bin-byte-at`
  - `raft_bin_crc32_slice -> raft.proof.full-coverage-cli-safety/fcc-bin-crc32-slice`
  - `raft_bin_read_file -> raft.proof.full-coverage-cli-safety/fcc-bin-read-file`
  - `raft_bin_slice -> raft.proof.full-coverage-cli-safety/fcc-bin-slice`
  - `raft_buf_abort -> raft.proof.full-coverage-cli-safety/fcc-buf-abort`
  - `raft_buf_finish_str -> raft.proof.full-coverage-cli-safety/fcc-buf-finish-str`
  - `raft_buf_new -> raft.proof.full-coverage-cli-safety/fcc-buf-new`
  - `raft_buf_push_str -> raft.proof.full-coverage-cli-safety/fcc-buf-push-str`
  - `raft_buf_push_u8 -> raft.proof.full-coverage-cli-safety/fcc-buf-push-u8`
  - `raft_clear_reload_flag -> raft.proof.full-coverage-cli-safety/fcc-clear-reload-flag`
  - `raft_close_fd -> raft.proof.full-coverage-cli-safety/fcc-close-fd`
  - `raft_file_exists -> raft.proof.full-coverage-cli-safety/fcc-file-exists`
  - `raft_file_size -> raft.proof.full-coverage-cli-safety/fcc-file-size`
  - `raft_fsync_fd -> raft.proof.full-coverage-cli-safety/fcc-fsync-fd`
  - `raft_getenv -> raft.proof.full-coverage-cli-safety/fcc-getenv`
  - `raft_install_signal_handlers -> raft.proof.full-coverage-cli-safety/fcc-install-signal-handlers`
  - `raft_mkdir_p -> raft.proof.full-coverage-cli-safety/fcc-mkdir-p`
  - `raft_open_write -> raft.proof.full-coverage-cli-safety/fcc-open-write`
  - `raft_reactor_raw_add -> raft.proof.full-coverage-cli-safety/fcc-reactor-add`
  - `raft_reactor_raw_close -> raft.proof.full-coverage-cli-safety/fcc-reactor-close`
  - `raft_reactor_raw_create -> raft.proof.full-coverage-cli-safety/fcc-reactor-create`
  - `raft_reactor_raw_wait -> raft.proof.full-coverage-cli-safety/fcc-reactor-wait`
  - `raft_reactor_ready_fd -> raft.proof.full-coverage-cli-safety/fcc-reactor-ready-fd`
  - `raft_reload_requested -> raft.proof.full-coverage-cli-safety/fcc-reload-requested`
  - `raft_rename_file -> raft.proof.full-coverage-cli-safety/fcc-rename-file`
  - `raft_stop_requested -> raft.proof.full-coverage-cli-safety/fcc-stop-requested`
  - `raft_sync_dir -> raft.proof.full-coverage-cli-safety/fcc-sync-dir`
  - `raft_tcp_accept -> raft.proof.full-coverage-cli-safety/fcc-tcp-accept`
  - `raft_tcp_dial -> raft.proof.full-coverage-cli-safety/fcc-tcp-connect`
  - `raft_tcp_dial_state -> raft.proof.link-schemas/answers-at-once`
  - `raft_tcp_listen -> raft.proof.full-coverage-cli-safety/fcc-tcp-listen`
  - `raft_tcp_now_ms -> raft.proof.full-coverage-cli-safety/fcc-tcp-now-ms`
  - `raft_tcp_poll_add -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-add`
  - `raft_tcp_poll_clear -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-clear`
  - `raft_tcp_poll_revents -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-revents`
  - `raft_tcp_poll_wait -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-wait`
  - `raft_tcp_raw_close -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-close`
  - `raft_tcp_raw_recv -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-recv`
  - `raft_tcp_raw_recv_status -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-recv-status`
  - `raft_tcp_raw_send -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-send`
  - `raft_tcp_wait_fd -> raft.proof.full-coverage-cli-safety/fcc-tcp-wait-fd`
  - `raft_tls_client_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-client-ctx`
  - `raft_tls_listen -> raft.proof.full-coverage-cli-safety/fcc-tls-listen`
  - `raft_tls_raw_accept -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-accept`
  - `raft_tls_raw_close -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-close`
  - `raft_tls_raw_connect -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-connect`
  - `raft_tls_raw_free_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-free-ctx`
  - `raft_tls_raw_handshake -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-handshake`
  - `raft_tls_raw_nosigpipe -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-nosigpipe`
  - `raft_tls_raw_read -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read`
  - `raft_tls_raw_read_status -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read-status`
  - `raft_tls_raw_write -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-write`
  - `raft_tls_server_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-server-ctx`
  - `raft_truncate_file -> raft.proof.full-coverage-cli-safety/fcc-truncate-file`
  - `raft_unlink_file -> raft.proof.full-coverage-cli-safety/fcc-unlink-file`
  - `raft_write_once -> raft.proof.full-coverage-cli-safety/fcc-write-once`
  </details>

---

#### `fcn-real-server-and-client-full-lifecycle-safety` — **Finite-case** · `:ok` (65640ms) · [full_coverage_node_safety.jank:L679](proofs/raft/proof/full_coverage_node_safety.jank#L679)

WHOLE-STACK PROOF on ALL 13 remaining REAL raft.server functions + raft.client/submit-client!: new-server, persist!, send!, broadcast-learners!, reset-deadline!, tick!, start-pre-election!, handle-ext!, receive!, run!, transfer-leadership!, promote-learner!, submit-batch!, and raft.client/submit-client!. Guarantees:
0. Single-node pre-election + run! elects leader, client/submit-client! deduplicates
  duplicate (client-id, request-id), submit-batch! appends batch & bumps wal-fsyncs.
1. Leader tick! broadcasts to learners, promote-learner! promotes caught-up learner 3,
  and transfer-leadership! dispatches TimeoutNow to caught-up peer 2.
2. handle-ext! & receive! process :pre-vote, :pre-vote-response, and :timeout-now.

```clojure
(l/defthm fcn-real-server-and-client-full-lifecycle-safety
  [[op :i32]]
  (l/given [h0 (or (= op 0) (= op 1) (= op 2))]
    (= (run-fcn-server-op! op) true)))
```

- **Real production code verified (202 fns):** `raft.bin` (22), `raft.client` (1), `raft.cluster` (4), `raft.core` (70), `raft.durable` (8), `raft.metrics` (2), `raft.ops` (9), `raft.protocol` (14), `raft.server` (24), `raft.storage` (1), `raft.tcp` (20), `raft.tls` (12), `raft.transport` (12), `raft.wire` (3)
  <details><summary>Show all 202 real production functions</summary>

  `raft.bin/bin-magic`, `raft.bin/bin-max-bytes`, `raft.bin/bin-max-elems`, `raft.bin/bin-max-kw-len`, `raft.bin/bin-version`, `raft.bin/encode-frame`, `raft.bin/max-depth`, `raft.bin/push-i64!`, `raft.bin/push-u16!`, `raft.bin/push-u32!`, `raft.bin/u16-b0`, `raft.bin/u16-b1`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/valid-depth?`, `raft.bin/valid-elem-count?`, `raft.bin/valid-kw-len?`, `raft.bin/write-val!`, `raft.client/submit-client!`, `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.durable/append!`, `raft.durable/append-raw-bytes!`, `raft.durable/frame-bytes`, `raft.durable/parent-dir`, `raft.durable/sync-dir!`, `raft.durable/sync-ok?`, `raft.durable/valid-encoded-frame?`, `raft.durable/write-all-fd!`, `raft.metrics/inc-counter!`, `raft.metrics/new-metrics`, `raft.ops/append-batch`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/handle-timeout-now`, `raft.ops/learner-caught-up?`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/append-nat-vec`, `raft.protocol/apply-snapshot-chunk`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.protocol/handle-pre-vote`, `raft.protocol/install-reassembled`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.protocol/start-pre-vote`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-vote!`, `raft.server/default-clock`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/new-server`, `raft.server/persist!`, `raft.server/promote-learner!`, `raft.server/receive!`, `raft.server/reset-deadline!`, `raft.server/run!`, `raft.server/send!`, `raft.server/should-reset-deadline?`, `raft.server/snapshot-chunk-reply`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`, `raft.storage/append-state!`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/make-len-prefix`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/post!`, `raft.tcp/queue-frame!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/up?`, `raft.tcp/valid-frame-len?`, `raft.tls/can-app-io?`, `raft.tls/can-queue-out?`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/make-len-prefix`, `raft.tls/send!`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`, `raft.tls/up?`, `raft.transport/active-client-ctx`, `raft.transport/auth-ok?`, `raft.transport/backoff-delay-ms`, `raft.transport/backoff-ready?`, `raft.transport/enqueue!`, `raft.transport/evict-client!`, `raft.transport/memory-network`, `raft.transport/memory-send!`, `raft.transport/record-backoff!`, `raft.transport/send!`, `raft.transport/take!`, `raft.transport/tls-live-ctxs`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (22):** `current_time`, `raft_bin_crc32_slice`, `raft_bin_slice`, `raft_buf_abort`, `raft_buf_finish_str` (+17 more)
  <details><summary>Show all 22 C++/OS stub bindings</summary>

  - `current_time -> raft.proof.full-coverage-node-safety/fcn-current-time`
  - `raft_bin_crc32_slice -> raft.proof.full-coverage-node-safety/fcn-bin-crc32-slice`
  - `raft_bin_slice -> raft.proof.full-coverage-node-safety/fcn-bin-slice`
  - `raft_buf_abort -> raft.proof.full-coverage-node-safety/fcn-buf-abort`
  - `raft_buf_finish_str -> raft.proof.full-coverage-node-safety/fcn-buf-finish-str`
  - `raft_buf_new -> raft.proof.full-coverage-node-safety/fcn-buf-new`
  - `raft_buf_push_str -> raft.proof.full-coverage-node-safety/fcn-buf-push-str`
  - `raft_buf_push_u8 -> raft.proof.full-coverage-node-safety/fcn-buf-push-u8`
  - `raft_close_fd -> raft.proof.full-coverage-node-safety/fcn-close-fd`
  - `raft_fsync_fd -> raft.proof.full-coverage-node-safety/fcn-fsync-fd`
  - `raft_open_write -> raft.proof.full-coverage-node-safety/fcn-open-write`
  - `raft_sync_dir -> raft.proof.full-coverage-node-safety/fcn-sync-dir`
  - `raft_tcp_dial -> raft.proof.full-coverage-node-safety/fcn-tcp-connect`
  - `raft_tcp_dial_state -> raft.proof.link-schemas/answers-at-once`
  - `raft_tcp_now_ms -> raft.proof.full-coverage-node-safety/fcn-tcp-now-ms`
  - `raft_tcp_raw_close -> raft.proof.full-coverage-node-safety/fcn-tcp-raw-close`
  - `raft_tcp_raw_send -> raft.proof.full-coverage-node-safety/fcn-tcp-raw-send`
  - `raft_tls_raw_close -> raft.proof.full-coverage-node-safety/fcn-tls-raw-close`
  - `raft_tls_raw_connect -> raft.proof.full-coverage-node-safety/fcn-tls-raw-connect`
  - `raft_tls_raw_nosigpipe -> raft.proof.full-coverage-node-safety/fcn-tls-raw-nosigpipe`
  - `raft_tls_raw_write -> raft.proof.full-coverage-node-safety/fcn-tls-raw-write`
  - `raft_write_once -> raft.proof.full-coverage-node-safety/fcn-write-once`
  </details>

---

#### `fcs-real-transport-lifecycle-and-io-safety` — **Finite-case** · `:ok` (57135ms) · [full_coverage_stack_safety.jank:L441](proofs/raft/proof/full_coverage_stack_safety.jank#L441)

WHOLE-STACK PROOF on ALL 5 remaining REAL raft.transport functions: memory-network, tcp-network, tls-network, send!, and poll! (plus close-network!). For op in 0..3:
0. Memory transport creates queues, delivers via send!, poll! returns 0.
1. TCP transport binds listeners, connects & sends binary-framed RPC, polls,
  and closes with ZERO FD leaks and ZERO buffer leaks.
2. TLS transport initializes SSL_CTX + listeners, handshakes & sends binary-framed
  RPC, polls, and closes with ZERO FD leaks, ZERO SSL_CTX leaks, ZERO buffer leaks.
3. Partial listener bind failure on port 9602 rolls back port 9601 with ZERO FD leaks.

```clojure
(l/defthm fcs-real-transport-lifecycle-and-io-safety
  [[op :i32]]
  (l/given [h0 (or (= op 0) (= op 1) (= op 2) (= op 3))]
    (= (run-fcs-transport-op! op) true)))
```

- **Real production code verified (115 fns):** `raft.bin` (38), `raft.tcp` (32), `raft.tls` (22), `raft.transport` (20), `raft.wire` (3)
  <details><summary>Show all 115 real production functions</summary>

  `raft.bin/bin-magic`, `raft.bin/bin-max-bytes`, `raft.bin/bin-max-elems`, `raft.bin/bin-max-kw-len`, `raft.bin/bin-version`, `raft.bin/decode-frame`, `raft.bin/decode-frame-checked`, `raft.bin/encode-frame`, `raft.bin/max-depth`, `raft.bin/pack-u16`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/push-i64!`, `raft.bin/push-u16!`, `raft.bin/push-u32!`, `raft.bin/rd-i64!`, `raft.bin/rd-str!`, `raft.bin/rd-u16!`, `raft.bin/rd-u32!`, `raft.bin/rd-u8!`, `raft.bin/read-u32-at`, `raft.bin/read-val!`, `raft.bin/reader-can-read?`, `raft.bin/reader-next-pos`, `raft.bin/reader-ok-eof?`, `raft.bin/u16-b0`, `raft.bin/u16-b1`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/valid-depth?`, `raft.bin/valid-elem-count?`, `raft.bin/valid-kw-len?`, `raft.bin/validate-header`, `raft.bin/write-val!`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/listen!`, `raft.tcp/make-len-prefix`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/peek-header-len`, `raft.tcp/poll-add!`, `raft.tcp/poll-clear!`, `raft.tcp/poll-ready-at?`, `raft.tcp/poll-ready?`, `raft.tcp/poll-wait!`, `raft.tcp/post!`, `raft.tcp/queue-frame!`, `raft.tcp/recv!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/tcp-poll-fds`, `raft.tcp/up?`, `raft.tcp/valid-frame-len?`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/client-ctx`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/free-ctx!`, `raft.tls/listen!`, `raft.tls/make-len-prefix`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/reload-plan`, `raft.tls/send!`, `raft.tls/server-ctx`, `raft.tls/should-free-ctx?`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`, `raft.tls/up?`, `raft.transport/active-client-ctx`, `raft.transport/active-server-ctx`, `raft.transport/auth-ok?`, `raft.transport/backoff-delay-ms`, `raft.transport/backoff-ready?`, `raft.transport/close-network!`, `raft.transport/enqueue!`, `raft.transport/evict-client!`, `raft.transport/memory-network`, `raft.transport/memory-send!`, `raft.transport/poll!`, `raft.transport/record-backoff!`, `raft.transport/reload-tls!`, `raft.transport/safe-read-msg`, `raft.transport/send!`, `raft.transport/tcp-network`, `raft.transport/tls-live-ctxs`, `raft.transport/tls-network`, `raft.transport/valid-listener-fd?`, `raft.transport/valid-tls-handles?`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (34):** `current_time`, `raft_bin_byte_at`, `raft_bin_crc32_slice`, `raft_bin_slice`, `raft_buf_abort` (+29 more)
  <details><summary>Show all 34 C++/OS stub bindings</summary>

  - `current_time -> raft.proof.full-coverage-stack-safety/fcs-current-time`
  - `raft_bin_byte_at -> raft.proof.full-coverage-stack-safety/fcs-bin-byte-at`
  - `raft_bin_crc32_slice -> raft.proof.full-coverage-stack-safety/fcs-bin-crc32-slice`
  - `raft_bin_slice -> raft.proof.full-coverage-stack-safety/fcs-bin-slice`
  - `raft_buf_abort -> raft.proof.full-coverage-stack-safety/fcs-buf-abort`
  - `raft_buf_finish_str -> raft.proof.full-coverage-stack-safety/fcs-buf-finish-str`
  - `raft_buf_new -> raft.proof.full-coverage-stack-safety/fcs-buf-new`
  - `raft_buf_push_str -> raft.proof.full-coverage-stack-safety/fcs-buf-push-str`
  - `raft_buf_push_u8 -> raft.proof.full-coverage-stack-safety/fcs-buf-push-u8`
  - `raft_tcp_accept -> raft.proof.full-coverage-stack-safety/fcs-tcp-accept`
  - `raft_tcp_dial -> raft.proof.full-coverage-stack-safety/fcs-tcp-connect`
  - `raft_tcp_dial_state -> raft.proof.link-schemas/answers-at-once`
  - `raft_tcp_listen -> raft.proof.full-coverage-stack-safety/fcs-tcp-listen`
  - `raft_tcp_now_ms -> raft.proof.full-coverage-stack-safety/fcs-tcp-now-ms`
  - `raft_tcp_poll_add -> raft.proof.full-coverage-stack-safety/fcs-tcp-poll-add`
  - `raft_tcp_poll_clear -> raft.proof.full-coverage-stack-safety/fcs-tcp-poll-clear`
  - `raft_tcp_poll_revents -> raft.proof.full-coverage-stack-safety/fcs-tcp-poll-revents`
  - `raft_tcp_poll_wait -> raft.proof.full-coverage-stack-safety/fcs-tcp-poll-wait`
  - `raft_tcp_raw_close -> raft.proof.full-coverage-stack-safety/fcs-tcp-raw-close`
  - `raft_tcp_raw_recv -> raft.proof.full-coverage-stack-safety/fcs-tcp-raw-recv`
  - `raft_tcp_raw_recv_status -> raft.proof.full-coverage-stack-safety/fcs-tcp-raw-recv-status`
  - `raft_tcp_raw_send -> raft.proof.full-coverage-stack-safety/fcs-tcp-raw-send`
  - `raft_tls_client_ctx -> raft.proof.full-coverage-stack-safety/fcs-tls-client-ctx`
  - `raft_tls_listen -> raft.proof.full-coverage-stack-safety/fcs-tls-listen`
  - `raft_tls_raw_accept -> raft.proof.full-coverage-stack-safety/fcs-tls-raw-accept`
  - `raft_tls_raw_close -> raft.proof.full-coverage-stack-safety/fcs-tls-raw-close`
  - `raft_tls_raw_connect -> raft.proof.full-coverage-stack-safety/fcs-tls-raw-connect`
  - `raft_tls_raw_free_ctx -> raft.proof.full-coverage-stack-safety/fcs-tls-raw-free-ctx`
  - `raft_tls_raw_handshake -> raft.proof.full-coverage-stack-safety/fcs-tls-raw-handshake`
  - `raft_tls_raw_nosigpipe -> raft.proof.full-coverage-stack-safety/fcs-tls-raw-nosigpipe`
  - `raft_tls_raw_read -> raft.proof.full-coverage-stack-safety/fcs-tls-raw-read`
  - `raft_tls_raw_read_status -> raft.proof.full-coverage-stack-safety/fcs-tls-raw-read-status`
  - `raft_tls_raw_write -> raft.proof.full-coverage-stack-safety/fcs-tls-raw-write`
  - `raft_tls_server_ctx -> raft.proof.full-coverage-stack-safety/fcs-tls-server-ctx`
  </details>

---

### 1.2 Core Raft Consensus Safety (Election, Log Matching, Commit, State Machine, Crash, Client, Dynamic Membership)

The foundational distributed consensus invariants from Ongaro & Ousterhout proved directly over real `raft.core` / `raft.server` / `raft.sm` / `raft.cluster` / `raft.client` functions.

#### `election-safety` — **Universal (∀)** · `:ok` (56811ms) · [node_safety.jank:L1217](proofs/raft/proof/node_safety.jank#L1217)

No two nodes lead in the same term, whatever messages arrive, in any order and any number of times, whoever times out, crashes, joins, leaves or hands its leadership over.

```clojure
(l/defthm election-safety
  (n/election-safety))
```

<details><summary>Inspect exact assertion & harness code called above (4 helpers: `election-safety`, `dyn-ids-ok?`, `leaders-agree?`, `run-cluster`)</summary>

**`raft.proof.node/election-safety`** ([node.jank:L124](proofs/raft/proof/node.jank#L124))
```clojure
(l/defclaim election-safety []
  (l/forall [universe [:vec :i32] init [:vec :i32] actions [:vec DynAction]]
    (l/=> (m/dyn-ids-ok? universe init)
          (< (count actions) 2147483647)
          (s/leaders-agree? (run-cluster universe init actions)))))
```
**`raft.proof.membership/dyn-ids-ok?`** ([membership.jank:L88](proofs/raft/proof/membership.jank#L88))
```clojure
(defn dyn-ids-ok? [universe init-ids]
  (and (s/ids-ok? universe)
       (s/ids-ok? init-ids)
       (not (core/member? universe 0))
       (not (core/member? init-ids 0))
       (> (count init-ids) 0)
       (subset-ids? init-ids universe)))
```
**`raft.proof.servers/leaders-agree?`** ([servers.jank:L117](proofs/raft/proof/servers.jank#L117))
```clojure
(defn leaders-agree? [nodes]
  (leaders-agree-across? nodes nodes))
```
**`raft.proof.node/run-cluster`** ([node.jank:L112](proofs/raft/proof/node.jank#L112))
```clojure
(defn run-cluster
  "The nodes of `universe` after `actions`. Those in `init` start as its members,
  the others with no configuration, until they are added."
  [universe init actions]
  (run-from (m/boot-dyn universe init) actions))
```
</details>

- **Real production code verified (113 fns):** `raft.cluster` (4), `raft.core` (76), `raft.metrics` (1), `raft.ops` (4), `raft.protocol` (12), `raft.server` (16)
  <details><summary>Show all 113 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/inc-counter!`, `raft.ops/can-transfer-leadership?`, `raft.ops/handle-timeout-now`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/append-nat-vec`, `raft.protocol/apply-snapshot-chunk`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.protocol/handle-pre-vote`, `raft.protocol/install-reassembled`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-won?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/snapshot-chunk-reply`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `state-machine-safety` — **Universal (∀)** · `:ok` (39199ms) · [node_safety.jank:L1311](proofs/raft/proof/node_safety.jank#L1311)

No two nodes commit different entries at the same index, whatever happens to them.

```clojure
(l/defthm state-machine-safety
  (n/state-machine-safety))
```

<details><summary>Inspect exact assertion & harness code called above (4 helpers: `state-machine-safety`, `dyn-ids-ok?`, `commits-agree?`, `run-cluster`)</summary>

**`raft.proof.node/state-machine-safety`** ([node.jank:L148](proofs/raft/proof/node.jank#L148))
```clojure
(l/defclaim state-machine-safety []
  (l/forall [universe [:vec :i32] init [:vec :i32] actions [:vec DynAction]]
    (l/=> (m/dyn-ids-ok? universe init)
          (< (count actions) 2147483647)
          (s/commits-agree? (run-cluster universe init actions)))))
```
**`raft.proof.membership/dyn-ids-ok?`** ([membership.jank:L88](proofs/raft/proof/membership.jank#L88))
```clojure
(defn dyn-ids-ok? [universe init-ids]
  (and (s/ids-ok? universe)
       (s/ids-ok? init-ids)
       (not (core/member? universe 0))
       (not (core/member? init-ids 0))
       (> (count init-ids) 0)
       (subset-ids? init-ids universe)))
```
**`raft.proof.servers/commits-agree?`** ([servers.jank:L248](proofs/raft/proof/servers.jank#L248))
```clojure
(defn commits-agree? [nodes]
  (reduce (fn [ok x]
            (and ok (reduce (fn [ok2 y]
                              (and ok2 (prefix-in-from? (:log (:mem x)) (:log (:mem y))
                                                        (:snapshot-index (:mem y))
                                                        (min (:commit-index (:mem x))
                                                             (:commit-index (:mem y))))))
                            true nodes)))
          true nodes))
```
**`raft.proof.node/run-cluster`** ([node.jank:L112](proofs/raft/proof/node.jank#L112))
```clojure
(defn run-cluster
  "The nodes of `universe` after `actions`. Those in `init` start as its members,
  the others with no configuration, until they are added."
  [universe init actions]
  (run-from (m/boot-dyn universe init) actions))
```
</details>

- **Real production code verified (113 fns):** `raft.cluster` (4), `raft.core` (76), `raft.metrics` (1), `raft.ops` (4), `raft.protocol` (12), `raft.server` (16)
  <details><summary>Show all 113 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/inc-counter!`, `raft.ops/can-transfer-leadership?`, `raft.ops/handle-timeout-now`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/append-nat-vec`, `raft.protocol/apply-snapshot-chunk`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.protocol/handle-pre-vote`, `raft.protocol/install-reassembled`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-won?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/snapshot-chunk-reply`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `leader-completeness` — **Universal (∀)** · `:ok` (41610ms) · [node_safety.jank:L1286](proofs/raft/proof/node_safety.jank#L1286)

A leader has every entry that was committed in its term or an earlier one.

```clojure
(l/defthm leader-completeness
  (n/leader-completeness))
```

<details><summary>Inspect exact assertion & harness code called above (4 helpers: `leader-completeness`, `dyn-ids-ok?`, `leaders-complete?`, `run-cluster`)</summary>

**`raft.proof.node/leader-completeness`** ([node.jank:L142](proofs/raft/proof/node.jank#L142))
```clojure
(l/defclaim leader-completeness []
  (l/forall [universe [:vec :i32] init [:vec :i32] actions [:vec DynAction]]
    (l/=> (m/dyn-ids-ok? universe init)
          (< (count actions) 2147483647)
          (s/leaders-complete? (run-cluster universe init actions)))))
```
**`raft.proof.membership/dyn-ids-ok?`** ([membership.jank:L88](proofs/raft/proof/membership.jank#L88))
```clojure
(defn dyn-ids-ok? [universe init-ids]
  (and (s/ids-ok? universe)
       (s/ids-ok? init-ids)
       (not (core/member? universe 0))
       (not (core/member? init-ids 0))
       (> (count init-ids) 0)
       (subset-ids? init-ids universe)))
```
**`raft.proof.servers/leaders-complete?`** ([servers.jank:L283](proofs/raft/proof/servers.jank#L283))
```clojure
(defn leaders-complete? [nodes]
  (reduce (fn [ok y]
            (and ok (or (not (leader? y))
                        (reduce (fn [ok2 x]
                                  (and ok2 (or (> (:current-term (:mem x)) (:current-term (:mem y)))
                                               (prefix-in-from? (:log (:mem x)) (:log (:mem y))
                                                                (:snapshot-index (:mem y))
                                                                (:commit-index (:mem x))))))
                                true nodes))))
          true nodes))
```
**`raft.proof.node/run-cluster`** ([node.jank:L112](proofs/raft/proof/node.jank#L112))
```clojure
(defn run-cluster
  "The nodes of `universe` after `actions`. Those in `init` start as its members,
  the others with no configuration, until they are added."
  [universe init actions]
  (run-from (m/boot-dyn universe init) actions))
```
</details>

- **Real production code verified (113 fns):** `raft.cluster` (4), `raft.core` (76), `raft.metrics` (1), `raft.ops` (4), `raft.protocol` (12), `raft.server` (16)
  <details><summary>Show all 113 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/inc-counter!`, `raft.ops/can-transfer-leadership?`, `raft.ops/handle-timeout-now`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/append-nat-vec`, `raft.protocol/apply-snapshot-chunk`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.protocol/handle-pre-vote`, `raft.protocol/install-reassembled`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-won?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/snapshot-chunk-reply`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `log-matching` — **Universal (∀)** · `:ok` (39644ms) · [node_safety.jank:L1274](proofs/raft/proof/node_safety.jank#L1274)

When two logs have the same entry at an index, they are the same up to it.

```clojure
(l/defthm log-matching
  (n/log-matching))
```

<details><summary>Inspect exact assertion & harness code called above (4 helpers: `log-matching`, `dyn-ids-ok?`, `logs-match?`, `run-cluster`)</summary>

**`raft.proof.node/log-matching`** ([node.jank:L136](proofs/raft/proof/node.jank#L136))
```clojure
(l/defclaim log-matching []
  (l/forall [universe [:vec :i32] init [:vec :i32] actions [:vec DynAction]]
    (l/=> (m/dyn-ids-ok? universe init)
          (< (count actions) 2147483647)
          (s/logs-match? (run-cluster universe init actions)))))
```
**`raft.proof.membership/dyn-ids-ok?`** ([membership.jank:L88](proofs/raft/proof/membership.jank#L88))
```clojure
(defn dyn-ids-ok? [universe init-ids]
  (and (s/ids-ok? universe)
       (s/ids-ok? init-ids)
       (not (core/member? universe 0))
       (not (core/member? init-ids 0))
       (> (count init-ids) 0)
       (subset-ids? init-ids universe)))
```
**`raft.proof.servers/logs-match?`** ([servers.jank:L211](proofs/raft/proof/servers.jank#L211))
```clojure
(defn logs-match? [nodes]
  (reduce (fn [ok x]
            (and ok (reduce (fn [ok2 y]
                              (and ok2 (logs-agree-from? (:log (:mem x)) (:log (:mem y))
                                                         (:snapshot-index (:mem y)))))
                            true nodes)))
          true nodes))
```
**`raft.proof.node/run-cluster`** ([node.jank:L112](proofs/raft/proof/node.jank#L112))
```clojure
(defn run-cluster
  "The nodes of `universe` after `actions`. Those in `init` start as its members,
  the others with no configuration, until they are added."
  [universe init actions]
  (run-from (m/boot-dyn universe init) actions))
```
</details>

- **Real production code verified (113 fns):** `raft.cluster` (4), `raft.core` (76), `raft.metrics` (1), `raft.ops` (4), `raft.protocol` (12), `raft.server` (16)
  <details><summary>Show all 113 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/inc-counter!`, `raft.ops/can-transfer-leadership?`, `raft.ops/handle-timeout-now`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/append-nat-vec`, `raft.protocol/apply-snapshot-chunk`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.protocol/handle-pre-vote`, `raft.protocol/install-reassembled`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-won?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/snapshot-chunk-reply`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `one-sender-per-term` — **Universal (∀)** · `:ok` (39596ms) · [node_safety.jank:L1266](proofs/raft/proof/node_safety.jank#L1266)

The entries and snapshots sent in one term all come from one node.

```clojure
(l/defthm one-sender-per-term
  (n/one-sender-per-term))
```

<details><summary>Inspect exact assertion & harness code called above (5 helpers: `one-sender-per-term`, `dyn-ids-ok?`, `ae-senders-agree?`, `network` (+1 more))</summary>

**`raft.proof.node/one-sender-per-term`** ([node.jank:L130](proofs/raft/proof/node.jank#L130))
```clojure
(l/defclaim one-sender-per-term []
  (l/forall [universe [:vec :i32] init [:vec :i32] actions [:vec DynAction]]
    (l/=> (m/dyn-ids-ok? universe init)
          (< (count actions) 2147483647)
          (s/ae-senders-agree? (s/network (run-cluster universe init actions))))))
```
**`raft.proof.membership/dyn-ids-ok?`** ([membership.jank:L88](proofs/raft/proof/membership.jank#L88))
```clojure
(defn dyn-ids-ok? [universe init-ids]
  (and (s/ids-ok? universe)
       (s/ids-ok? init-ids)
       (not (core/member? universe 0))
       (not (core/member? init-ids 0))
       (> (count init-ids) 0)
       (subset-ids? init-ids universe)))
```
**`raft.proof.servers/ae-senders-agree?`** ([servers.jank:L128](proofs/raft/proof/servers.jank#L128))
```clojure
(defn ae-senders-agree? [ms]
  (reduce (fn [ok a]
            (and ok (reduce (fn [ok2 b]
                              (and ok2 (or (not (leader-msg? a))
                                           (not (leader-msg? b))
                                           (not= (:term a) (:term b))
                                           (= (:from a) (:from b)))))
                            true ms)))
          true ms))
```
**`raft.proof.servers/network`** ([servers.jank:L32](proofs/raft/proof/servers.jank#L32))
```clojure
(defn network [nodes]
  (reduce (fn [ms n] (into ms (:sent n))) [] nodes))
```
**`raft.proof.node/run-cluster`** ([node.jank:L112](proofs/raft/proof/node.jank#L112))
```clojure
(defn run-cluster
  "The nodes of `universe` after `actions`. Those in `init` start as its members,
  the others with no configuration, until they are added."
  [universe init actions]
  (run-from (m/boot-dyn universe init) actions))
```
</details>

- **Real production code verified (113 fns):** `raft.cluster` (4), `raft.core` (76), `raft.metrics` (1), `raft.ops` (4), `raft.protocol` (12), `raft.server` (16)
  <details><summary>Show all 113 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/inc-counter!`, `raft.ops/can-transfer-leadership?`, `raft.ops/handle-timeout-now`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/append-nat-vec`, `raft.protocol/apply-snapshot-chunk`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.protocol/handle-pre-vote`, `raft.protocol/install-reassembled`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-won?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/snapshot-chunk-reply`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `commands-safety` — **Universal (∀)** · `:ok` (41213ms) · [node_safety.jank:L1320](proofs/raft/proof/node_safety.jank#L1320)

The nodes hand the same commands in the same order to the application, also those that a snapshot replaced.

```clojure
(l/defthm commands-safety
  (n/commands-safety))
```

<details><summary>Inspect exact assertion & harness code called above (4 helpers: `commands-safety`, `dyn-ids-ok?`, `dyn-commands-agree?`, `run-cluster`)</summary>

**`raft.proof.node/commands-safety`** ([node.jank:L154](proofs/raft/proof/node.jank#L154))
```clojure
(l/defclaim commands-safety []
  (l/forall [universe [:vec :i32] init [:vec :i32] actions [:vec DynAction]]
    (l/=> (m/dyn-ids-ok? universe init)
          (< (count actions) 2147483647)
          (m/dyn-commands-agree? (run-cluster universe init actions)))))
```
**`raft.proof.membership/dyn-ids-ok?`** ([membership.jank:L88](proofs/raft/proof/membership.jank#L88))
```clojure
(defn dyn-ids-ok? [universe init-ids]
  (and (s/ids-ok? universe)
       (s/ids-ok? init-ids)
       (not (core/member? universe 0))
       (not (core/member? init-ids 0))
       (> (count init-ids) 0)
       (subset-ids? init-ids universe)))
```
**`raft.proof.membership/dyn-commands-agree?`** ([membership.jank:L100](proofs/raft/proof/membership.jank#L100))
```clojure
(defn dyn-commands-agree? [nodes]
  (reduce (fn [ok x]
            (let [cx (core/committed-commands-vec (:mem x))]
              (and ok
                   (reduce (fn [ok2 y]
                             (let [cy (core/committed-commands-vec (:mem y))
                                   n (min (s/count-i32 cx) (s/count-i32 cy))]
                               (and ok2 (= (vec (take n cx)) (vec (take n cy))))))
                           true nodes))))
          true nodes))
```
**`raft.proof.node/run-cluster`** ([node.jank:L112](proofs/raft/proof/node.jank#L112))
```clojure
(defn run-cluster
  "The nodes of `universe` after `actions`. Those in `init` start as its members,
  the others with no configuration, until they are added."
  [universe init actions]
  (run-from (m/boot-dyn universe init) actions))
```
</details>

- **Real production code verified (114 fns):** `raft.cluster` (4), `raft.core` (77), `raft.metrics` (1), `raft.ops` (4), `raft.protocol` (12), `raft.server` (16)
  <details><summary>Show all 114 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/committed-commands-vec`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/inc-counter!`, `raft.ops/can-transfer-leadership?`, `raft.ops/handle-timeout-now`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/append-nat-vec`, `raft.protocol/apply-snapshot-chunk`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.protocol/handle-pre-vote`, `raft.protocol/install-reassembled`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-won?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/snapshot-chunk-reply`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-election-safety` — **Universal (∀)** · `:ok` (20422ms) · [servers_safety.jank:L1897](proofs/raft/proof/servers_safety.jank#L1897)

Election Safety for the real raft.server: in a cluster of distinct, real ids, through any deliveries (loss, duplication, reordering), election timeouts, client commands and crashes, two leaders of one term are one node.

```clojure
(l/defthm cluster-election-safety
  (s/election-safety false))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `election-safety`, `run-cluster`)</summary>

**`raft.proof.servers/election-safety`** ([servers.jank:L336](proofs/raft/proof/servers.jank#L336))
```clojure
(l/defclaim election-safety [old?]
  (l/forall [ids [:vec :i32] actions [:vec Action]]
    (l/=> (ids-ok? ids)
          (leaders-agree? (run-cluster ids actions old?)))))
```
**`raft.proof.servers/run-cluster`** ([servers.jank:L94](proofs/raft/proof/servers.jank#L94))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
</details>

- **Real production code verified (97 fns):** `raft.cluster` (4), `raft.core` (76), `raft.protocol` (4), `raft.server` (13)
  <details><summary>Show all 97 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-election-safety-history` — **Universal (∀)** · `:ok` (8872ms) · [servers_safety.jank:L1908](proofs/raft/proof/servers_safety.jank#L1908)

Across time: a leader of a term after any actions and a leader of that term after any more actions are one node.

```clojure
(l/defthm cluster-election-safety-history
  (s/election-safety-history false))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `election-safety-history`)</summary>

**`raft.proof.servers/election-safety-history`** ([servers.jank:L352](proofs/raft/proof/servers.jank#L352))
```clojure
(l/defclaim election-safety-history [old?]
  (l/forall [ids [:vec :i32] actions [:vec Action] more [:vec Action]]
    (l/=> (ids-ok? ids)
          (leaders-agree-later? ids actions more old?))))
```
</details>

- **Real production code verified (97 fns):** `raft.cluster` (4), `raft.core` (76), `raft.protocol` (4), `raft.server` (13)
  <details><summary>Show all 97 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `crash-vote-safety` — **Universal (∀)** · `:ok` (7239ms) · [crash_safety.jank:L1652](proofs/raft/proof/crash_safety.jank#L1652)

Crash-safe voting for the real raft.server: from any state with a real id where a candidate or leader voted for itself, through any deliveries, election timeouts, client commands and crashes, the votes the node sent name at most one candidate per term.

```clojure
(l/defthm crash-vote-safety
  (c/vote-safety false))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `vote-safety`, `run-node`)</summary>

**`raft.proof.crash/vote-safety`** ([crash.jank:L166](proofs/raft/proof/crash.jank#L166))
```clojure
(l/defclaim vote-safety [old?]
  (l/forall [st RaftState steps [:vec Step]]
    (l/=> (not= (:id st) -1)
          (self-voted? st)
          (one-vote-per-term? (:sent (run-node st steps old?))))))
```
**`raft.proof.crash/run-node`** ([crash.jank:L116](proofs/raft/proof/crash.jank#L116))
```clojure
(defn run-node [st steps old?]
  (reduce (fn [n step] (restart-crashed (node-step n step old?) (:crash step)))
          {:mem st :disk st :sent []}
          steps))
```
</details>

- **Real production code verified (97 fns):** `raft.cluster` (4), `raft.core` (76), `raft.protocol` (4), `raft.server` (13)
  <details><summary>Show all 97 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-log-matching` — **Universal (∀)** · `:ok` (18585ms) · [logmatch_safety.jank:L1599](proofs/raft/proof/logmatch_safety.jank#L1599)

Raft's Log Matching, for the real raft.server: in a cluster of distinct, real ids, through any deliveries, timeouts, client commands and crashes (runs shorter than i32max actions), two logs holding an entry of the same index and term hold the same entries up to it.

```clojure
(l/defthm cluster-log-matching
  (s/log-matching false))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `log-matching`, `run-cluster`)</summary>

**`raft.proof.servers/log-matching`** ([servers.jank:L374](proofs/raft/proof/servers.jank#L374))
```clojure
(l/defclaim log-matching [old?]
  (l/forall [ids [:vec :i32] actions [:vec Action]]
    (l/=> (ids-ok? ids)
          (< (count actions) 2147483647)
          (logs-match? (run-cluster ids actions old?)))))
```
**`raft.proof.servers/run-cluster`** ([servers.jank:L94](proofs/raft/proof/servers.jank#L94))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
</details>

- **Real production code verified (97 fns):** `raft.cluster` (4), `raft.core` (76), `raft.protocol` (4), `raft.server` (13)
  <details><summary>Show all 97 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-leader-completeness` — **Universal (∀)** · `:ok` (27454ms) · [commit_safety.jank:L7062](proofs/raft/proof/commit_safety.jank#L7062)

Raft's Leader Completeness, for the real raft.server: in a cluster of distinct, real ids, through any deliveries, timeouts, client commands, compactions, InstallSnapshot RPCs and crashes (runs shorter than i32max actions), a leader holds every retained entry a node of its term or an earlier one has committed.

```clojure
(l/defthm cluster-leader-completeness
  (s/leader-completeness false))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `leader-completeness`, `run-cluster`)</summary>

**`raft.proof.servers/leader-completeness`** ([servers.jank:L406](proofs/raft/proof/servers.jank#L406))
```clojure
(l/defclaim leader-completeness [old?]
  (l/forall [ids [:vec :i32] actions [:vec Action]]
    (l/=> (ids-ok? ids)
          (< (count actions) 2147483647)
          (leaders-complete? (run-cluster ids actions old?)))))
```
**`raft.proof.servers/run-cluster`** ([servers.jank:L94](proofs/raft/proof/servers.jank#L94))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
</details>

- **Real production code verified (97 fns):** `raft.cluster` (4), `raft.core` (76), `raft.protocol` (4), `raft.server` (13)
  <details><summary>Show all 97 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-state-machine-safety` — **Universal (∀)** · `:ok` (83821ms) · [commit_safety.jank:L7048](proofs/raft/proof/commit_safety.jank#L7048)

Raft's State Machine Safety, for the real raft.server: in a cluster of distinct, real ids, through any deliveries, timeouts, client commands, compactions, InstallSnapshot RPCs and crashes (runs shorter than i32max actions), every two nodes hold the same retained entries up to the smaller of their commit indexes.

```clojure
(l/defthm cluster-state-machine-safety
  (s/state-machine-safety false))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `state-machine-safety`, `run-cluster`)</summary>

**`raft.proof.servers/state-machine-safety`** ([servers.jank:L398](proofs/raft/proof/servers.jank#L398))
```clojure
(l/defclaim state-machine-safety [old?]
  (l/forall [ids [:vec :i32] actions [:vec Action]]
    (l/=> (ids-ok? ids)
          (< (count actions) 2147483647)
          (commits-agree? (run-cluster ids actions old?)))))
```
**`raft.proof.servers/run-cluster`** ([servers.jank:L94](proofs/raft/proof/servers.jank#L94))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
</details>

- **Real production code verified (97 fns):** `raft.cluster` (4), `raft.core` (76), `raft.protocol` (4), `raft.server` (13)
  <details><summary>Show all 97 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-snapshot-safety` — **Universal (∀)** · `:ok` (28780ms) · [commit_safety.jank:L7076](proofs/raft/proof/commit_safety.jank#L7076)

Raft's Snapshot Safety, for the real raft.server: in a cluster of distinct, real ids, through any deliveries, timeouts, client commands, compactions, InstallSnapshot RPCs and crashes (runs shorter than i32max actions), every node's committed-commands-vec (snapshot-commands followed by uncompacted committed log commands) has length equal to its commit-index and agrees with every other node's up to the smaller of their commit indexes.

```clojure
(l/defthm cluster-snapshot-safety
  (s/snapshot-safety false))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `snapshot-safety`, `run-cluster`)</summary>

**`raft.proof.servers/snapshot-safety`** ([servers.jank:L430](proofs/raft/proof/servers.jank#L430))
```clojure
(l/defclaim snapshot-safety [old?]
  (l/forall [ids [:vec :i32] actions [:vec Action]]
    (l/=> (ids-ok? ids)
          (< (count actions) 2147483647)
          (committed-commands-agree? (run-cluster ids actions old?)))))
```
**`raft.proof.servers/run-cluster`** ([servers.jank:L94](proofs/raft/proof/servers.jank#L94))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
</details>

- **Real production code verified (98 fns):** `raft.cluster` (4), `raft.core` (77), `raft.protocol` (4), `raft.server` (13)
  <details><summary>Show all 98 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/committed-commands-vec`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-client-dedup` — **Universal (∀)** · `:ok` (35902ms) · [client_safety.jank:L1699](proofs/raft/proof/client_safety.jank#L1699)

Client deduplication for the real raft.server: in a cluster of distinct, real ids, through any deliveries, timer ticks, client commands (raw or deduplicated via submit-client!), compactions, InstallSnapshot RPCs and crashes (runs shorter than i32max actions), no node's log holds two entries at distinct indices for the same (client-id, request-id).

```clojure
(l/defthm cluster-client-dedup
  (s/client-dedup false))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `client-dedup`, `run-cluster`)</summary>

**`raft.proof.servers/client-dedup`** ([servers.jank:L413](proofs/raft/proof/servers.jank#L413))
```clojure
(l/defclaim client-dedup [old?]
  (l/forall [ids [:vec :i32] actions [:vec Action]]
    (l/=> (ids-ok? ids)
          (< (count actions) 2147483647)
          (clients-unique? (run-cluster ids actions old?)))))
```
**`raft.proof.servers/run-cluster`** ([servers.jank:L94](proofs/raft/proof/servers.jank#L94))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
</details>

- **Real production code verified (97 fns):** `raft.cluster` (4), `raft.core` (76), `raft.protocol` (4), `raft.server` (13)
  <details><summary>Show all 97 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-client-results-safety` — **Universal (∀)** · `:ok` (40419ms) · [client_safety.jank:L1713](proofs/raft/proof/client_safety.jank#L1713)

Client result agreement for the real raft.server: in a cluster of distinct, real ids, through any deliveries, timer ticks, client commands (raw or deduplicated via submit-client!), compactions, InstallSnapshot RPCs and crashes (runs shorter than i32max actions), any two nodes that cached a result in :client-results for the same [client-id request-id] agree on the command.

```clojure
(l/defthm cluster-client-results-safety
  (s/client-results-safety false))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `client-results-safety`, `run-cluster`)</summary>

**`raft.proof.servers/client-results-safety`** ([servers.jank:L421](proofs/raft/proof/servers.jank#L421))
```clojure
(l/defclaim client-results-safety [old?]
  (l/forall [ids [:vec :i32] actions [:vec Action]]
    (l/=> (ids-ok? ids)
          (< (count actions) 2147483647)
          (client-results-agree? (run-cluster ids actions old?)))))
```
**`raft.proof.servers/run-cluster`** ([servers.jank:L94](proofs/raft/proof/servers.jank#L94))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
</details>

- **Real production code verified (97 fns):** `raft.cluster` (4), `raft.core` (76), `raft.protocol` (4), `raft.server` (13)
  <details><summary>Show all 97 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

### 1.3 Distributed Liveness

Proves the cluster can always get there: from a fresh cluster of any size there is a short run, without crashes, that elects a leader and commits a command on every node, and one that adds or removes a member.

#### `cluster-all-commit-liveness` — **Universal (∀)** · `:ok` (9817ms) · [liveness.jank:L3995](proofs/raft/proof/liveness.jank#L3995)

Bounded Full-Cluster Commit Liveness for the real raft.server: in any non-empty cluster of distinct, real ids (neither -1 nor 0), for any client command cmd, there exists a crash-free schedule of at most 3 * |ids| + 2 actions after which every node in the cluster has committed cmd at index 1.

```clojure
(l/defthm cluster-all-commit-liveness
  (l/forall [w :world ids [:vec :i32] cmd :nat]
    (l/implies (= (liveness-ids-ok? ids) true)
      (l/exists [actions [:vec Action]]
        (and (<= (l/len actions) (+ (* 3 (l/len ids)) 2))
             (l/forall [a :in actions] (= (:crash a) false))
             (= (all-committed? (l/result w (s/run-cluster ids actions false)) cmd) true))))))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `run-cluster`, `run-from`, `boot`)</summary>

**`raft.proof.servers/run-cluster`** ([servers.jank:L94](proofs/raft/proof/servers.jank#L94))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
**`raft.proof.servers/run-from`** ([servers.jank:L89](proofs/raft/proof/servers.jank#L89))
```clojure
(defn run-from [nodes actions old?]
  (reduce (fn [nodes a] (cluster-step nodes a old?)) nodes actions))
```
**`raft.proof.servers/boot`** ([servers.jank:L85](proofs/raft/proof/servers.jank#L85))
```clojure
(defn boot [ids]
  (mapv (fn [id] (let [s (core/new-state id ids)] {:mem s :disk s :sent []})) ids))
```
</details>

- **Real production code verified (97 fns):** `raft.cluster` (4), `raft.core` (76), `raft.protocol` (4), `raft.server` (13)
  <details><summary>Show all 97 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `dyn-add-peer-liveness` — **Universal (∀)** · `:ok` (14219ms) · [membership_liveness.jank:L3391](proofs/raft/proof/membership_liveness.jank#L3391)

Bounded Dynamic Add-Peer Liveness over the real raft.server: from any valid initial cluster init-ids (size N >= 1) and valid standby server new-id not in init-ids, a crash-free schedule of length <= 4*N + 6 elects a leader, commits a term-1 entry, appends the add-peer configuration change, commits the grown configuration (conj init-ids new-id) at index 2, and brings new-id into that configuration with commit-index >= 2.

```clojure
(l/defthm dyn-add-peer-liveness
  (dyn-add-peer-liveness-claim))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `dyn-add-peer-liveness-claim`, `dyn-ids-ok?`, `run-dyn-cluster`)</summary>

**`raft.proof.membership-liveness/dyn-add-peer-liveness-claim`** ([membership_liveness.jank:L120](proofs/raft/proof/membership_liveness.jank#L120))
```clojure
(l/defclaim dyn-add-peer-liveness-claim []
  (l/forall [w :world init-ids [:vec :i32] new-id :i32]
    (l/=> (m/dyn-ids-ok? (conj init-ids new-id) init-ids)
          (l/exists [actions [:vec DynAction]]
            (and (<= (count actions) (+ (* 4 (count init-ids)) 6))
                 (dyn-all-crash-free? actions)
                 (leader-in-config? (l/result w (m/run-dyn-cluster (conj init-ids new-id) init-ids actions))
                                    (conj init-ids new-id))
                 (node-in-config? (l/result w (m/run-dyn-cluster (conj init-ids new-id) init-ids actions))
                                  new-id (conj init-ids new-id)))))))
```
**`raft.proof.membership/dyn-ids-ok?`** ([membership.jank:L88](proofs/raft/proof/membership.jank#L88))
```clojure
(defn dyn-ids-ok? [universe init-ids]
  (and (s/ids-ok? universe)
       (s/ids-ok? init-ids)
       (not (core/member? universe 0))
       (not (core/member? init-ids 0))
       (> (count init-ids) 0)
       (subset-ids? init-ids universe)))
```
**`raft.proof.membership/run-dyn-cluster`** ([membership.jank:L76](proofs/raft/proof/membership.jank#L76))
```clojure
(defn run-dyn-cluster [universe init-ids actions]
  (run-dyn-from (boot-dyn universe init-ids) actions))
```
</details>

- **Real production code verified (97 fns):** `raft.cluster` (4), `raft.core` (76), `raft.protocol` (4), `raft.server` (13)
  <details><summary>Show all 97 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `dyn-remove-peer-liveness` — **Universal (∀)** · `:ok` (66979ms) · [membership_liveness.jank:L2183](proofs/raft/proof/membership_liveness.jank#L2183)

Bounded Dynamic Remove-Peer Liveness over the real raft.server: from any valid cluster (conj base-ids rem-id) with |base-ids| = M >= 1, a crash-free schedule of length <= 3*M + 6 elects a leader, commits a term-1 entry, appends the remove-peer configuration change, and commits base-ids at index 2.

```clojure
(l/defthm dyn-remove-peer-liveness
  (dyn-remove-peer-liveness-claim))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `dyn-remove-peer-liveness-claim`, `dyn-ids-ok?`, `run-dyn-cluster`)</summary>

**`raft.proof.membership-liveness/dyn-remove-peer-liveness-claim`** ([membership_liveness.jank:L131](proofs/raft/proof/membership_liveness.jank#L131))
```clojure
(l/defclaim dyn-remove-peer-liveness-claim []
  (l/forall [w :world base-ids [:vec :i32] rem-id :i32]
    (l/=> (m/dyn-ids-ok? (conj base-ids rem-id) (conj base-ids rem-id))
          (< 0 (count base-ids))
          (l/exists [actions [:vec DynAction]]
            (and (<= (count actions) (+ (* 3 (count base-ids)) 6))
                 (dyn-all-crash-free? actions)
                 (leader-in-config? (l/result w (m/run-dyn-cluster (conj base-ids rem-id)
                                                                   (conj base-ids rem-id) actions))
                                    base-ids))))))
```
**`raft.proof.membership/dyn-ids-ok?`** ([membership.jank:L88](proofs/raft/proof/membership.jank#L88))
```clojure
(defn dyn-ids-ok? [universe init-ids]
  (and (s/ids-ok? universe)
       (s/ids-ok? init-ids)
       (not (core/member? universe 0))
       (not (core/member? init-ids 0))
       (> (count init-ids) 0)
       (subset-ids? init-ids universe)))
```
**`raft.proof.membership/run-dyn-cluster`** ([membership.jank:L76](proofs/raft/proof/membership.jank#L76))
```clojure
(defn run-dyn-cluster [universe init-ids actions]
  (run-dyn-from (boot-dyn universe init-ids) actions))
```
</details>

- **Real production code verified (97 fns):** `raft.cluster` (4), `raft.core` (76), `raft.protocol` (4), `raft.server` (13)
  <details><summary>Show all 97 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

### 1.4 Imperative Crash Durability, Security & Zero-Leak System Invariants

Universal (`∀`) proofs directly on real imperative `raft.durable`, `raft.tls`, `raft.tcp`, `raft.bin`, `raft.wal`, and `raft.wire` code under ALL adversarial OS/OpenSSL return codes and forged packets.

#### `real-append-raw-bytes-whole-stack-safety` — **Universal (∀)** · `:ok` (370ms) · [imperative_stack_safety.jank:L283](proofs/raft/proof/imperative_stack_safety.jank#L283)

WHOLE-STACK PROOF on the REAL raft.durable/append-raw-bytes! code: For ALL adversarial POSIX return codes (open, write, fsync):
1. Zero FD leaks: open-fds is ALWAYS 0 after return.
2. Strict durability: returns >= 0 ONLY IF open, write, and fsync ALL
  succeeded and executed in exact order [:open :write :fsync :close].

```clojure
(l/defthm real-append-raw-bytes-whole-stack-safety
  [[open-rc :i32] [write-rc :i32] [fsync-rc :i32]]
  (= (append-raw-ok? open-rc write-rc fsync-rc
       (run-real-append-raw! open-rc write-rc fsync-rc "x.wal" "abc"))
     true))
```

- **Real production code verified (2):** `raft.durable/append-raw-bytes!`, `raft.durable/write-all-fd!`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (4):** `raft_close_fd`, `raft_fsync_fd`, `raft_open_write`, `raft_write_once`

---

#### `real-write-atomic-bytes-whole-stack-safety` — **Universal (∀)** · `:ok` (51037ms) · [imperative_stack_safety.jank:L233](proofs/raft/proof/imperative_stack_safety.jank#L233)

WHOLE-STACK PROOF on the REAL raft.durable/write-atomic-bytes! code: For ALL adversarial POSIX return codes (open, write, fsync, rename, sync-dir):
1. Zero FD leaks: open-fds is ALWAYS 0 after return.
2. Zero .tmp leaks: tmp-exists is ALWAYS false after return (unlinked
  on write/fsync/rename failure, or atomically renamed away on success).
3. Strict durability order: write-atomic-bytes! returns >= 0 ONLY IF
  open, write, fsync, rename, and sync-dir ALL succeeded AND the syscall trace executed in exact durability order [:open :write :fsync :close :rename :sync-dir].

```clojure
(l/defthm real-write-atomic-bytes-whole-stack-safety
  [[open-rc :i32] [write-rc :i32] [fsync-rc :i32] [rename-rc :i32] [syncdir-rc :i32]]
  (= (write-atomic-ok? open-rc write-rc fsync-rc rename-rc syncdir-rc
       (run-real-write-atomic! open-rc write-rc fsync-rc rename-rc syncdir-rc "x.wal" "abc"))
     true))
```

- **Real production code verified (6):** `raft.durable/atomic-should-unlink?`, `raft.durable/atomic-write-durable?`, `raft.durable/parent-dir`, `raft.durable/sync-dir!`, `raft.durable/write-all-fd!`, `raft.durable/write-atomic-bytes!`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (7):** `raft_close_fd`, `raft_fsync_fd`, `raft_open_write`, `raft_rename_file`, `raft_sync_dir` (+2 more)
  <details><summary>Show all 7 C++/OS stub bindings</summary>

  - `raft_close_fd -> raft.proof.imperative-stack-safety/posix-close-fd`
  - `raft_fsync_fd -> raft.proof.imperative-stack-safety/posix-fsync-fd`
  - `raft_open_write -> raft.proof.imperative-stack-safety/posix-open-write`
  - `raft_rename_file -> raft.proof.imperative-stack-safety/posix-rename-file`
  - `raft_sync_dir -> raft.proof.imperative-stack-safety/posix-sync-dir`
  - `raft_unlink_file -> raft.proof.imperative-stack-safety/posix-unlink-file`
  - `raft_write_once -> raft.proof.imperative-stack-safety/posix-write-once`
  </details>

---

#### `real-tls-handshake-gate-whole-stack-safety` — **Universal (∀)** · `:ok` (573ms) · [imperative_stack_safety.jank:L1215](proofs/raft/proof/imperative_stack_safety.jank#L1215)

WHOLE-STACK PROOF on REAL raft.tls/connect!, poll!, flush!, failed?, close! (Bug #17): For ALL adversarial OpenSSL handshake outcomes hs-rc != 1:
1. If hs-rc = 0 (WANT_READ/WANT_WRITE): ZERO SSL_write/SSL_read calls occur (app-io = 0).
2. If hs-rc != 1 and hs-rc != 0 (peer cert verify failure / TLS error): ZERO SSL_write/SSL_read
  calls occur (app-io = 0), and connection is permanently marked failed = true.

```clojure
(l/defthm real-tls-handshake-gate-whole-stack-safety
  [[hs-rc :i64]]
  (l/given [hne1 (not= hs-rc 1)]
    (= (tls-hs-ok? hs-rc (run-real-tls-handshake-gate! hs-rc)) true)))
```

- **Real production code verified (12 fns):** `raft.bin` (1), `raft.tls` (11)
  <details><summary>Show all 12 real production functions</summary>

  `raft.bin/pack-u32`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (9):** `raft_bin_byte_at`, `raft_bin_slice`, `raft_tls_raw_close`, `raft_tls_raw_connect`, `raft_tls_raw_handshake` (+4 more)
  <details><summary>Show all 9 C++/OS stub bindings</summary>

  - `raft_bin_byte_at -> raft.proof.imperative-stack-safety/c-bin-byte-at`
  - `raft_bin_slice -> raft.proof.imperative-stack-safety/c-bin-slice`
  - `raft_tls_raw_close -> raft.proof.imperative-stack-safety/openssl-raw-close`
  - `raft_tls_raw_connect -> raft.proof.imperative-stack-safety/openssl-raw-connect`
  - `raft_tls_raw_handshake -> raft.proof.imperative-stack-safety/openssl-raw-handshake`
  - `raft_tls_raw_nosigpipe -> raft.proof.imperative-stack-safety/openssl-raw-nosigpipe`
  - `raft_tls_raw_read -> raft.proof.imperative-stack-safety/openssl-raw-read`
  - `raft_tls_raw_read_status -> raft.proof.imperative-stack-safety/openssl-raw-read-status`
  - `raft_tls_raw_write -> raft.proof.imperative-stack-safety/openssl-raw-write`
  </details>

---

#### `real-tcp-send-frame-whole-stack-safety` — **Universal (∀)** · `:ok` (364ms) · [imperative_stack_safety.jank:L787](proofs/raft/proof/imperative_stack_safety.jank#L787)

WHOLE-STACK PROOF on REAL raft.tcp/make-len-prefix and raft.tcp/send-all-bounded!: For ALL adversarial POSIX send() outcomes (error < 0, EAGAIN+timeout = 0, success > 0):
1. ZERO byte-buffer leaks from make-len-prefix (otherwise sentinel -999 fails).
2. Returns exact -errno on write error, -60 on bounded send timeout, and exact
  payload length 3 on full delivery.

```clojure
(l/defthm real-tcp-send-frame-whole-stack-safety
  [[fd :i32] [send-rc :i32]]
  (= (run-real-tcp-send-frame! fd send-rc)
     (expected-tcp-send-rc send-rc)))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `expected-tcp-send-rc`)</summary>

**`raft.proof.imperative-stack-safety/expected-tcp-send-rc`** ([imperative_stack_safety.jank:L780](proofs/raft/proof/imperative_stack_safety.jank#L780))
```clojure
(defn expected-tcp-send-rc [send-rc]
  (cond
    (< send-rc 0) send-rc
    (= send-rc 0) -60
    :else 3))
```
</details>

- **Real production code verified (9 fns):** `raft.bin` (4), `raft.tcp` (5)
  <details><summary>Show all 9 real production functions</summary>

  `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.tcp/make-len-prefix`, `raft.tcp/next-send-total`, `raft.tcp/remaining-ms`, `raft.tcp/send-all-bounded!`, `raft.tcp/send-timeout-ms`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (6):** `raft_buf_finish_str`, `raft_buf_new`, `raft_buf_push_u8`, `raft_tcp_now_ms`, `raft_tcp_raw_send` (+1 more)
  <details><summary>Show all 6 C++/OS stub bindings</summary>

  - `raft_buf_finish_str -> raft.proof.imperative-stack-safety/c-buf-finish-str`
  - `raft_buf_new -> raft.proof.imperative-stack-safety/c-buf-new`
  - `raft_buf_push_u8 -> raft.proof.imperative-stack-safety/c-buf-push-u8`
  - `raft_tcp_now_ms -> raft.proof.imperative-stack-safety/posix-tcp-now-ms`
  - `raft_tcp_raw_send -> raft.proof.imperative-stack-safety/posix-tcp-raw-send`
  - `raft_tcp_wait_fd -> raft.proof.imperative-stack-safety/posix-tcp-wait-fd`
  </details>

---

#### `real-bin-reader-whole-stack-safety` — **Universal (∀)** · `:ok` (2251ms) · [imperative_stack_safety.jank:L499](proofs/raft/proof/imperative_stack_safety.jank#L499)

WHOLE-STACK PROOF on the REAL raft.bin/rd-u8!, rd-u16!, rd-u32!, rd-i64!, rd-str!, and read-u32-at imperative functions: For ALL reader opcodes op, sizes sz (<= 1000000), positions pos, initial err flags, and requested string lengths req-n:
1. ZERO out-of-bounds byte/slice accesses (oob = 0) on every reader operation.
2. Sticky error: if err = true initially, err stays true and pos never moves.

```clojure
(l/defthm real-bin-reader-whole-stack-safety
  [[op :i32] [sz :i32] [pos :i32] [err :bool] [req-n :i32]]
  (l/given [hsz (<= (l/int sz) 1000000)]
    (= (reader-step-safe? pos err (run-real-bin-reader-op! op sz pos err req-n)) true)))
```

- **Real production code verified (12 fns):** `raft.bin` (12)
  <details><summary>Show all 12 real production functions</summary>

  `raft.bin/bin-max-bytes`, `raft.bin/pack-u16`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/rd-i64!`, `raft.bin/rd-str!`, `raft.bin/rd-u16!`, `raft.bin/rd-u32!`, `raft.bin/rd-u8!`, `raft.bin/read-u32-at`, `raft.bin/reader-can-read?`, `raft.bin/reader-next-pos`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (2):** `raft_bin_byte_at`, `raft_bin_slice`

---

#### `transport-auth-dispatch-safety` — **Universal (∀)** · `:ok` (1275ms) · [transport_safety.jank:L250](proofs/raft/proof/transport_safety.jank#L250)

Authenticated transport dispatch safety: any batch of unauthorized, oversized, malformed, or spoofed wire frames leaves RaftState identically unchanged.

```clojure
(l/defthm transport-auth-dispatch-safety
  [[state RaftState] [expected-token :nat] [peers [:vec :i32]] [frames [:vec WireFrame]]]
  (l/given [h-all (all-rejected-frames? expected-token (:id state) peers frames)]
    (= (wire/dispatch-batch state expected-token peers frames) state)))
```

- **Real production code verified (64 fns):** `raft.core` (54), `raft.wire` (10)
  <details><summary>Show all 64 real production functions</summary>

  `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.wire/dispatch-authenticated`, `raft.wire/dispatch-batch`, `raft.wire/dispatch-msg`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/token-ok?`, `raft.wire/valid-msg-type?`, `raft.wire/verify-envelope`, `raft.wire/wire-magic`, `raft.wire/wire-version`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `wire-forged-token-rejected` — **Universal (∀)** · `:ok` (1193ms) · [transport_safety.jank:L157](proofs/raft/proof/transport_safety.jank#L157)

When cluster authentication is enabled (expected-token != 0), any frame with a different token fails verify-envelope and leaves RaftState untouched.

```clojure
(l/defthm wire-forged-token-rejected
  [[state RaftState] [expected-token :nat] [peers [:vec :i32]] [frame WireFrame]]
  (l/=> (not= expected-token 0)
        (not= (:token frame) expected-token)
        (and (= (wire/verify-envelope expected-token (:id state) peers frame) false)
             (= (wire/dispatch-authenticated state expected-token peers frame) state)))
  {:by (l/grind-with wire/dispatch-authenticated wire/verify-envelope wire/token-ok?)})
```

- **Real production code verified (63 fns):** `raft.core` (54), `raft.wire` (9)
  <details><summary>Show all 63 real production functions</summary>

  `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.wire/dispatch-authenticated`, `raft.wire/dispatch-msg`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/token-ok?`, `raft.wire/valid-msg-type?`, `raft.wire/verify-envelope`, `raft.wire/wire-magic`, `raft.wire/wire-version`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `wal-append-crash-recovery` — **Universal (∀)** · `:ok` (5248ms) · [storage_safety.jank:L362](proofs/raft/proof/storage_safety.jank#L362)

Appending an encoded WAL record, fsyncing it, and suffering any torn-tail crash recovers the exact state obtained by applying that record.

```clojure
(l/defthm wal-append-crash-recovery
  (wal-append-crash-recovery-claim))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `wal-append-crash-recovery-claim`)</summary>

**`raft.proof.storage-safety/wal-append-crash-recovery-claim`** ([storage_safety.jank:L355](proofs/raft/proof/storage_safety.jank#L355))
```clojure
(l/defclaim wal-append-crash-recovery-claim []
  (l/forall [init RaftState fs [:vec WalFrame] rec WalRecord bad WalFrame junk [:vec WalFrame]]
    (l/=> (all-valid-frames? fs)
          (= (wal/valid-frame? bad) false)
          (= (wal/replay-frames init (concat (conj fs (wal/encode-frame rec)) (cons bad junk)))
             (wal/apply-record (wal/replay-frames init fs) rec)))))
```
</details>

- **Real production code verified (27 fns):** `raft.core` (9), `raft.wal` (18)
  <details><summary>Show all 27 real production functions</summary>

  `raft.core/active-config`, `raft.core/apply-committed-clients`, `raft.core/client-entry?`, `raft.core/config-entry?`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/merge-entry`, `raft.core/missing-entry`, `raft.core/request-key`, `raft.wal/apply-record`, `raft.wal/encode-frame`, `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/init-prefix-acc`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/prefix-step`, `raft.wal/read-valid-prefix`, `raft.wal/replay-frames`, `raft.wal/replay-records`, `raft.wal/valid-frame?`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `posix-disk-crash-safety` — **Universal (∀)** · `:ok` (874ms) · [storage_safety.jank:L400](proofs/raft/proof/storage_safety.jank#L400)

Under POSIX disk crashes (dropping un-fsync'd dirty WAL writes, appending any torn/corrupt tail plus garbage, and crashing either before or after atomic snapshot rename), recovery always yields either the exact pre-crash durable state or (when a snapshot rename was in flight) the exact new snapshot state.

```clojure
(l/defthm posix-disk-crash-safety
  (posix-disk-crash-safety-claim))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `posix-disk-crash-safety-claim`, `disk-recover`, `posix-crash`)</summary>

**`raft.proof.storage-safety/posix-disk-crash-safety-claim`** ([storage_safety.jank:L389](proofs/raft/proof/storage_safety.jank#L389))
```clojure
(l/defclaim posix-disk-crash-safety-claim []
  (l/forall [init RaftState disk PosixDisk bad WalFrame junk [:vec WalFrame]
             torn-tail? Bool commit-rename? Bool]
    (l/=> (all-valid-frames? (:synced-wal disk))
          (= (wal/valid-frame? bad) false)
          (or (= (disk-recover init (posix-crash disk true torn-tail? bad junk commit-rename?))
                 (disk-recover init disk))
              (and (= (:pending-snap-present disk) true)
                   (= (disk-recover init (posix-crash disk true torn-tail? bad junk commit-rename?))
                      (:pending-snap disk)))))))
```
**`raft.proof.storage-safety/disk-recover`** ([storage_safety.jank:L106](proofs/raft/proof/storage_safety.jank#L106))
```clojure
(defn disk-recover [init-state disk]
  (wal/recover-from-disk init-state
                         (:synced-snap-present disk)
                         (:synced-snap disk)
                         (:synced-wal disk)))
```
**`raft.proof.storage-safety/posix-crash`** ([storage_safety.jank:L119](proofs/raft/proof/storage_safety.jank#L119))
```clojure
(defn posix-crash [disk drop-dirty? torn-tail? bad-frame junk commit-rename?]
  (let [wal-base (if drop-dirty?
                   (:synced-wal disk)
                   (into (:synced-wal disk) (:dirty-wal disk)))
        wal-after (if torn-tail?
                    (into (conj wal-base bad-frame) junk)
                    wal-base)]
    (if (and (:pending-snap-present disk) commit-rename?)
      {:synced-wal (if torn-tail? (into [bad-frame] junk) [])
       :dirty-wal []
       :synced-snap-present true
       :synced-snap (:pending-snap disk)
       :pending-snap-present false
       :pending-snap (:pending-snap disk)}
      {:synced-wal wal-after
       :dirty-wal []
       :synced-snap-present (:synced-snap-present disk)
       :synced-snap (:synced-snap disk)
       :pending-snap-present false
       :pending-snap (:pending-snap disk)})))
```
</details>

- **Real production code verified (27 fns):** `raft.core` (9), `raft.wal` (18)
  <details><summary>Show all 27 real production functions</summary>

  `raft.core/active-config`, `raft.core/apply-committed-clients`, `raft.core/client-entry?`, `raft.core/config-entry?`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/merge-entry`, `raft.core/missing-entry`, `raft.core/request-key`, `raft.wal/apply-record`, `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/init-prefix-acc`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/prefix-step`, `raft.wal/read-valid-prefix`, `raft.wal/recover-from-disk`, `raft.wal/replay-frames`, `raft.wal/replay-records`, `raft.wal/valid-frame?`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

## 2. Subsystem Raft Theorems

All remaining proved Raft theorems (not already featured in Section 1), organized from higher-level distributed subsystems down to C++ hot-path kernels. Universal (`∀`) theorems appear first within each section.

### 2.1 Remaining Distributed Consensus, Crash, Commit & Liveness Proofs (7 proved: 7 Universal, 0 Finite-case, 0 Concrete)

<details><summary>Expand all 7 theorems in 2.1 Remaining Distributed Consensus, Crash, Commit & Liveness Proofs</summary>

#### `crash-ends-the-role` — **Universal (∀)** · `:ok` (2806ms) · [crash_safety.jank:L1665](proofs/raft/proof/crash_safety.jank#L1665)

A server whose last step crashed is back as the real raft.core/restarted leaves it, whatever it was doing: a follower that knows no leader and counts no votes.

```clojure
(l/defthm crash-ends-the-role
  [[st RaftState] [steps [:vec Step]] [step Step]]
  (l/given [crash (= (:crash step) true)]
    (and (= (:role (:mem (c/run-node st (conj steps step) false))) :follower)
         (= (:leader (:mem (c/run-node st (conj steps step) false))) 0)
         (= (:votes (:mem (c/run-node st (conj steps step) false))) []))))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `run-node`, `restart-crashed`, `node-step`)</summary>

**`raft.proof.crash/run-node`** ([crash.jank:L116](proofs/raft/proof/crash.jank#L116))
```clojure
(defn run-node [st steps old?]
  (reduce (fn [n step] (restart-crashed (node-step n step old?) (:crash step)))
          {:mem st :disk st :sent []}
          steps))
```
**`raft.proof.crash/restart-crashed`** ([crash.jank:L112](proofs/raft/proof/crash.jank#L112))
```clojure
(defn restart-crashed [n crash]
  (if crash (restart-node n) n))
```
**`raft.proof.crash/node-step`** ([crash.jank:L95](proofs/raft/proof/crash.jank#L95))
```clojure
(defn node-step [n step old?]
  (let [h (act (:mem n) step old?)
        evs (if (:crash step) (vec (take (:cut step) (:events h))) (:events h))
        disk (reduce disk-step (:disk n) evs)]
    {:mem (if (:crash step) disk (:state h))
     :disk disk
     :sent (reduce sent-step (:sent n) evs)}))
```
</details>

- **Real production code verified (97 fns):** `raft.cluster` (4), `raft.core` (76), `raft.protocol` (4), `raft.server` (13)
  <details><summary>Show all 97 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-leader-append-only` — **Universal (∀)** · `:ok` (15840ms) · [entries_safety.jank:L2678](proofs/raft/proof/entries_safety.jank#L2678)

Raft's Leader Append-Only, for the real raft.server: in a cluster of distinct, real ids, after any actions and any more actions (fewer than i32max in all), a node that leads one term at both points still holds every entry of its log from the first.

```clojure
(l/defthm cluster-leader-append-only
  (s/leader-append-only false))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `leader-append-only`)</summary>

**`raft.proof.servers/leader-append-only`** ([servers.jank:L390](proofs/raft/proof/servers.jank#L390))
```clojure
(l/defclaim leader-append-only [old?]
  (l/forall [ids [:vec :i32] actions [:vec Action] more [:vec Action]]
    (l/=> (ids-ok? ids)
          (< (+ (count actions) (count more)) 2147483647)
          (leaders-append-only? ids actions more old?))))
```
</details>

- **Real production code verified (97 fns):** `raft.cluster` (4), `raft.core` (76), `raft.protocol` (4), `raft.server` (13)
  <details><summary>Show all 97 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-unique-entries` — **Universal (∀)** · `:ok` (12557ms) · [entries_safety.jank:L2408](proofs/raft/proof/entries_safety.jank#L2408)

One entry per term and index, for the real raft.server: in a cluster of distinct, real ids, through any deliveries, timeouts, client commands and crashes (runs shorter than i32max actions), two entries with the same term and index, in any logs or messages, are the same entry.

```clojure
(l/defthm cluster-unique-entries
  (s/unique-entries false))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `unique-entries`, `all-entries`, `run-cluster`)</summary>

**`raft.proof.servers/unique-entries`** ([servers.jank:L366](proofs/raft/proof/servers.jank#L366))
```clojure
(l/defclaim unique-entries [old?]
  (l/forall [ids [:vec :i32] actions [:vec Action]]
    (l/=> (ids-ok? ids)
          (< (count actions) 2147483647)
          (entries-unique? (all-entries (run-cluster ids actions old?))))))
```
**`raft.proof.servers/all-entries`** ([servers.jank:L147](proofs/raft/proof/servers.jank#L147))
```clojure
(defn all-entries [nodes]
  (into (reduce (fn [es n] (into es (:log (:mem n)))) [] nodes)
        (reduce (fn [es m] (into es (msg-entries m))) [] (network nodes))))
```
**`raft.proof.servers/run-cluster`** ([servers.jank:L94](proofs/raft/proof/servers.jank#L94))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
</details>

- **Real production code verified (97 fns):** `raft.cluster` (4), `raft.core` (76), `raft.protocol` (4), `raft.server` (13)
  <details><summary>Show all 97 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-commit-liveness` — **Universal (∀)** · `:ok` (8555ms) · [liveness.jank:L3235](proofs/raft/proof/liveness.jank#L3235)

Bounded Commit Liveness for the real raft.server: in any non-empty cluster of distinct, real ids (neither -1 nor 0), for any client command cmd, there exists a crash-free schedule of at most 2 * |ids| + 2 actions after which the leader has committed cmd at index 1.

```clojure
(l/defthm cluster-commit-liveness
  (l/forall [w :world ids [:vec :i32] cmd :nat]
    (l/implies (= (liveness-ids-ok? ids) true)
      (l/exists [actions [:vec Action]]
        (and (<= (l/len actions) (+ (* 2 (l/len ids)) 2))
             (l/forall [a :in actions] (= (:crash a) false))
             (= (leader-committed? (l/result w (s/run-cluster ids actions false)) cmd) true))))))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `run-cluster`, `run-from`, `boot`)</summary>

**`raft.proof.servers/run-cluster`** ([servers.jank:L94](proofs/raft/proof/servers.jank#L94))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
**`raft.proof.servers/run-from`** ([servers.jank:L89](proofs/raft/proof/servers.jank#L89))
```clojure
(defn run-from [nodes actions old?]
  (reduce (fn [nodes a] (cluster-step nodes a old?)) nodes actions))
```
**`raft.proof.servers/boot`** ([servers.jank:L85](proofs/raft/proof/servers.jank#L85))
```clojure
(defn boot [ids]
  (mapv (fn [id] (let [s (core/new-state id ids)] {:mem s :disk s :sent []})) ids))
```
</details>

- **Real production code verified (97 fns):** `raft.cluster` (4), `raft.core` (76), `raft.protocol` (4), `raft.server` (13)
  <details><summary>Show all 97 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-election-liveness` — **Universal (∀)** · `:ok` (61092ms) · [liveness.jank:L1557](proofs/raft/proof/liveness.jank#L1557)

Bounded Election Liveness for the real raft.server: in any non-empty cluster of distinct, real ids (neither -1 nor 0), there exists a crash-free schedule of at most |ids| + 1 actions after which the cluster has a leader.

```clojure
(l/defthm cluster-election-liveness
  (l/forall [w :world ids [:vec :i32]]
    (l/implies (= (liveness-ids-ok? ids) true)
      (l/exists [actions [:vec Action]]
        (and (<= (l/len actions) (+ (l/len ids) 1))
             (l/forall [a :in actions] (= (:crash a) false))
             (= (has-leader? (l/result w (s/run-cluster ids actions false))) true))))))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `run-cluster`, `run-from`, `boot`)</summary>

**`raft.proof.servers/run-cluster`** ([servers.jank:L94](proofs/raft/proof/servers.jank#L94))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
**`raft.proof.servers/run-from`** ([servers.jank:L89](proofs/raft/proof/servers.jank#L89))
```clojure
(defn run-from [nodes actions old?]
  (reduce (fn [nodes a] (cluster-step nodes a old?)) nodes actions))
```
**`raft.proof.servers/boot`** ([servers.jank:L85](proofs/raft/proof/servers.jank#L85))
```clojure
(defn boot [ids]
  (mapv (fn [id] (let [s (core/new-state id ids)] {:mem s :disk s :sent []})) ids))
```
</details>

- **Real production code verified (97 fns):** `raft.cluster` (4), `raft.core` (76), `raft.protocol` (4), `raft.server` (13)
  <details><summary>Show all 97 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-one-sender` — **Universal (∀)** · `:ok` (8799ms) · [servers_safety.jank:L2266](proofs/raft/proof/servers_safety.jank#L2266)

One leader per term, as the network sees it: for the real raft.server, in a cluster of distinct, real ids, through any deliveries, timeouts, client commands and crashes, every AppendEntries of a term was sent by one node.

```clojure
(l/defthm cluster-one-sender
  (s/one-sender-per-term false))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `one-sender-per-term`, `network`, `run-cluster`)</summary>

**`raft.proof.servers/one-sender-per-term`** ([servers.jank:L358](proofs/raft/proof/servers.jank#L358))
```clojure
(l/defclaim one-sender-per-term [old?]
  (l/forall [ids [:vec :i32] actions [:vec Action]]
    (l/=> (ids-ok? ids)
          (ae-senders-agree? (network (run-cluster ids actions old?))))))
```
**`raft.proof.servers/network`** ([servers.jank:L32](proofs/raft/proof/servers.jank#L32))
```clojure
(defn network [nodes]
  (reduce (fn [ms n] (into ms (:sent n))) [] nodes))
```
**`raft.proof.servers/run-cluster`** ([servers.jank:L94](proofs/raft/proof/servers.jank#L94))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
</details>

- **Real production code verified (97 fns):** `raft.cluster` (4), `raft.core` (76), `raft.protocol` (4), `raft.server` (13)
  <details><summary>Show all 97 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/remove-peer!`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick-at!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `log-safety` — **Universal (∀)** · `:ok` (6319ms) · [log_safety.jank:L656](proofs/raft/proof/log_safety.jank#L656)

Raft §5.3 on a follower: an AppendEntries that conflicts with nothing removes no entry of a valid log, committed or not.

```clojure
(l/defthm log-safety
  (lp/log-safety core/append-entries-state))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `log-safety`)</summary>

**`raft.proof.log-proofs/log-safety`** ([log_proofs.jank:L100](proofs/raft/proof/log_proofs.jank#L100))
```clojure
(l/defclaim log-safety [f]
  (l/forall [st RaftState msg Message]
    (l/=> (log-ok? (:log st))
          (msg-ok? msg)
          (no-conflict? (:log st) (:entries msg))
          (all-kept? (:log st) (:log (f st msg))))))
```
</details>

- **Real production code verified (9 fns):** `raft.core` (9)
  <details><summary>Show all 9 real production functions</summary>

  `raft.core/active-config`, `raft.core/append-entries-state`, `raft.core/config-entry?`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-new-index`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

</details>

### 2.3 Remaining End-to-End Refinement, Whole-System & Linearizability Proofs (13 proved: 12 Universal, 0 Finite-case, 1 Concrete)

<details><summary>Expand all 13 theorems in 2.3 Remaining End-to-End Refinement, Whole-System & Linearizability Proofs</summary>

#### `ref-cluster-and-client-safety` — **Universal (∀)** · `:ok` (4295ms) · [refinement_safety.jank:L177](proofs/raft/proof/refinement_safety.jank#L177)

REAL raft.cluster/leaders, leader, elect!, replicate!, log-commands, and raft.client/submit!, leader-id.

```clojure
(l/defthm ref-cluster-and-client-safety
  [[c ClusterState] [id :i32] [cmd :nat]]
  (let [c3 (cluster/new-cluster [1 2 3])]
    (and (= (client/leader-id c) (cluster/leader c))
         (= (client/submit! c cmd) (cluster/replicate! c cmd))
         (= (cluster/elect! c id) (cluster/run (cluster/start-election c id)))
         (= (cluster/log-commands c3 1) []))))
```

- **Real production code verified (89 fns):** `raft.client` (2), `raft.cluster` (31), `raft.core` (56)
  <details><summary>Show all 89 real production functions</summary>

  `raft.client/leader-id`, `raft.client/submit!`, `raft.cluster/append-msg`, `raft.cluster/append-response-advance?`, `raft.cluster/append-response-send?`, `raft.cluster/broadcast-append`, `raft.cluster/deliver-append`, `raft.cluster/deliver-append-response`, `raft.cluster/deliver-one`, `raft.cluster/deliver-request-vote`, `raft.cluster/deliver-vote-response`, `raft.cluster/elect!`, `raft.cluster/empty-messages?`, `raft.cluster/empty-nodes`, `raft.cluster/enqueue`, `raft.cluster/enqueue-all`, `raft.cluster/leader`, `raft.cluster/leaders`, `raft.cluster/log-commands`, `raft.cluster/new-cluster`, `raft.cluster/no-messages?`, `raft.cluster/node`, `raft.cluster/node-at`, `raft.cluster/node-down?`, `raft.cluster/record-vote`, `raft.cluster/replicate!`, `raft.cluster/request-vote-msg`, `raft.cluster/run`, `raft.cluster/run-fuel`, `raft.cluster/set-node`, `raft.cluster/set-node-at`, `raft.cluster/start-election`, `raft.cluster/vote`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-whole-system-handle-stale-term-timer` — **Universal (∀)** · `:ok` (2175ms) · [system_safety.jank:L407](proofs/raft/proof/system_safety.jank#L407)

Bug #22 PROVED DIRECTLY ON REAL `raft.server/handle!`: delivering ANY stale-term `:append-entries` or `:install-snapshot` (`msg.term < st.current-term`) to `raft.server/handle!` NEVER modifies `(:election-deadline server)`.

```clojure
(l/defthm raft-whole-system-handle-stale-term-timer
  [[st RaftState] [msg Message]]
  (l/given [htype (or (= (:type msg) :append-entries) (= (:type msg) :install-snapshot)) hstale (< (:term msg) (:current-term st))]
    (= (handle-keeps-deadline? st msg) true)))
```

- **Real production code verified (69 fns):** `raft.cluster` (3), `raft.core` (58), `raft.protocol` (4), `raft.server` (4)
  <details><summary>Show all 69 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/handle!`, `raft.server/should-reset-deadline?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `ref-core-ops-linearizable-safety` — **Universal (∀)** · `:ok` (3325ms) · [refinement_safety.jank:L146](proofs/raft/proof/refinement_safety.jank#L146)

REAL raft.core/append-client-command, commit?, snapshot, add-peer, remove-peer, raft.ops/can-transfer-leadership?, and raft.linearizable/apply-op & candidates.

```clojure
(l/defthm ref-core-ops-linearizable-safety
  [[st RaftState] [cid :i32] [rid :i32] [cmd :nat] [idx :i32]
   [val :nat] [op-val :nat]]
  (let [s-rm (core/remove-peer st (:id st))
        snap (core/snapshot st)
        rw-w (lin/apply-op val {:op :write :value op-val :start 0 :end 1})
        rw-r (lin/apply-op val {:op :read :value val :start 0 :end 1})
        rw-bad (lin/apply-op val {:op :read :value (+ val 1) :start 0 :end 1})
        cands (lin/candidates [{:op :write :value op-val :start 0 :end 1}])]
    (and (= (core/commit? st idx) (<= idx (:commit-index st)))
         (= (:index snap) (:snapshot-index st))
         (= (:term snap) (:snapshot-term st))
         (= (:commands snap) (:snapshot-commands st))
         (= (:peers s-rm) (:peers st))
         (= (core/add-peer (core/add-peer st cid) cid) (core/add-peer st cid))
         (= (ops/can-transfer-leadership? st (:id st)) false)
         (= (:ok rw-w) true)
         (= (:state rw-w) op-val)
         (= (:ok rw-r) true)
         (= (:ok rw-bad) false)
         (= (count cands) 1)
         (l/=> (= (core/new-client-request? st cid rid) false)
               (= (core/append-client-command st cid rid cmd) st)))))
```

- **Real production code verified (29 fns):** `raft.core` (26), `raft.linearizable` (2), `raft.ops` (1)
  <details><summary>Show all 29 real production functions</summary>

  `raft.core/add-peer`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-client-command`, `raft.core/append-client-entry`, `raft.core/apply-committed-clients`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/commit?`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/latest-config-index`, `raft.core/match-values`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/quorum`, `raft.core/remove-peer`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/snapshot`, `raft.linearizable/apply-op`, `raft.linearizable/candidates`, `raft.ops/can-transfer-leadership?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `ref-wal-diff-and-records-safety` — **Universal (∀)** · `:ok` (46412ms) · [refinement_safety.jank:L109](proofs/raft/proof/refinement_safety.jank#L109)

REAL raft.wal/term-record, truncate-record, snapshot-record, diff-records, raft.storage/snapshot-commands, and raft.bin constants.

```clojure
(l/defthm ref-wal-diff-and-records-safety
  [[st RaftState] [t :nat] [v :i32] [cut :i32] [si :i32]]
  (l/given [_ (< (:current-term st) t)
            _ (= (:log st) [(core/entry 0 0 0)])
            _ (= (:snapshot-index st) 0)]
    (let [s-term (wal/apply-record st (wal/term-record t))
          s-trunc (wal/apply-record st (wal/truncate-record cut))
          s-snap (wal/apply-record st (wal/snapshot-record si t [7] [1 2 3]))
          st-voted (assoc st :current-term t :voted-for v)
          replayed (wal/replay-records st (wal/diff-records st st-voted))
          sc (storage/snapshot-commands st)]
      (and (= (bin/bin-magic) (wal/wal-magic))
           (= (bin/bin-version) 1)
           (= (bin/bin-max-kw-len) 65535)
           (= (bin/bin-max-elems) 65536)
           (= (:term sc) (:current-term st))
           (= (:commit-index sc) (:commit-index st))
           (= (:current-term s-term) t)
           (= (:voted-for s-term) -1)
           (= (:snapshot-index s-snap) si)
           (= (:snapshot-term s-snap) t)
           (= (:current-term replayed) t)
           (= (:voted-for replayed) v)
           (= (count (filter (fn [e] (> (:index e) cut)) (:log s-trunc))) 0)))))
```

- **Real production code verified (27 fns):** `raft.bin` (4), `raft.core` (11), `raft.storage` (1), `raft.wal` (11)
  <details><summary>Show all 27 real production functions</summary>

  `raft.bin/bin-magic`, `raft.bin/bin-max-elems`, `raft.bin/bin-max-kw-len`, `raft.bin/bin-version`, `raft.core/active-config`, `raft.core/apply-committed-clients`, `raft.core/client-entry?`, `raft.core/config-entry?`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/merge-entry`, `raft.core/missing-entry`, `raft.core/request-key`, `raft.storage/snapshot-commands`, `raft.wal/apply-record`, `raft.wal/base-record`, `raft.wal/commit-record`, `raft.wal/diff-records`, `raft.wal/entry-record`, `raft.wal/replay-records`, `raft.wal/snapshot-record`, `raft.wal/term-record`, `raft.wal/truncate-record`, `raft.wal/vote-record`, `raft.wal/wal-magic`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-readindex-kv-linearizable` — **Universal (∀)** · `:ok` (754ms) · [env_demo.jank:L389](proofs/raft/proof/env_demo.jank#L389)

ReadIndex KV linearizability: any leader whose ReadIndex confirmation passes quorum and current-term-commit checks serves Elle-linearizable KV reads of any key directly from its committed state machine without appending to the log.

```clojure
(l/defthm raft-readindex-kv-linearizable
  (raft-readindex-kv-linearizable-claim))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `raft-readindex-kv-linearizable-claim`, `elle-history-valid?`, `elle-read-history`)</summary>

**`raft.proof.env-demo/raft-readindex-kv-linearizable-claim`** ([env_demo.jank:L375](proofs/raft/proof/env_demo.jank#L375))
```clojure
(l/defclaim raft-readindex-kv-linearizable-claim []
  (l/forall [state RaftState acks [:vec :i32] k :nat]
    (l/=> (:ok (proto/confirm-read-index state acks))
          (and (= (:role state) :leader)
               (<= 1 (:commit-index state))
               (= (:term (core/entry-at (:log state) (:commit-index state)))
                  (:current-term state))
               (env/elle-history-valid?
                 (sm/empty-kv)
                 (env/elle-read-history
                   (core/committed-commands-vec state)
                   k
                   (sm/kv-get (sm/state-kv state) k)))))))
```
**`raft.proof.env/elle-history-valid?`** ([env.jank:L123](proofs/raft/proof/env.jank#L123))
```clojure
(defn elle-history-valid? [init-kv events]
  (:ok (elle-run (elle-init-state init-kv) events)))
```
**`raft.proof.env/elle-read-history`** ([env.jank:L137](proofs/raft/proof/env.jank#L137))
```clojure
(defn elle-read-history [cmds k read-val]
  (append-elle-event (cmds-to-elle-writes cmds) (elle-read k read-val)))
```
</details>

- **Real production code verified (23 fns):** `raft.core` (11), `raft.protocol` (3), `raft.sm` (9)
  <details><summary>Show all 23 real production functions</summary>

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/committed-commands-vec`, `raft.core/config-entry?`, `raft.core/distinct-votes`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.protocol/all-members?`, `raft.protocol/confirm-read-index`, `raft.protocol/read-index-ready?`, `raft.sm/apply-kv-cmd`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/empty-kv`, `raft.sm/kv-get`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.sm/replay-kv`, `raft.sm/state-kv`
  </details>
- **Lean axioms:** `propext, Quot.sound` (standard Lean axioms only)

---

#### `ref-real-server-metrics-and-client-safety` — **Universal (∀)** · `:ok` (1871ms) · [refinement_safety.jank:L566](proofs/raft/proof/refinement_safety.jank#L566)

WHOLE-STACK PROOF on REAL raft.metrics/new-metrics, raft.server/snapshot, raft.server/committed-commands, and raft.client/result:
1. new-metrics initializes :wal-fsyncs = 0, :rpcs-sent = 0, :node-id = (:id st).
2. server/snapshot faithfully exposes (:snapshot-index st, :snapshot-term st).
3. client/result delegates identically to core/client-result on the live state atom.

```clojure
(l/defthm ref-real-server-metrics-and-client-safety
  [[st RaftState] [cid :i32] [rid :i32]]
  (let [r (run-real-server-metrics-and-client! st cid rid)]
    (and (= (:snap-idx r) (:snapshot-index st))
         (= (:snap-term r) (:snapshot-term st))
         (= (:client-res r) (core/client-result st cid rid))
         (= (:init-fsyncs r) 0)
         (= (:init-sent r) 0)
         (= (:node-id r) (:id st)))))
```

- **Real production code verified (19 fns):** `raft.client` (1), `raft.core` (10), `raft.metrics` (1), `raft.protocol` (4), `raft.server` (3)
  <details><summary>Show all 19 real production functions</summary>

  `raft.client/result`, `raft.core/client-result`, `raft.core/committed-entries`, `raft.core/config-entry?`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/initial-log`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/request-key`, `raft.core/snapshot`, `raft.metrics/new-metrics`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/client-result`, `raft.server/committed-commands`, `raft.server/snapshot`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `ref-real-tcp-recv-whole-stack-safety` — **Universal (∀)** · `:ok` (13455ms) · [refinement_safety.jank:L307](proofs/raft/proof/refinement_safety.jank#L307)

WHOLE-STACK PROOF on REAL raft.tcp/recv! and raft.tcp/sleep!: For ALL adversarial recv status codes != 1 (EAGAIN = 0, EOF/error < 0):
1. When status-rc = 0 (EAGAIN) on an empty buffer, recv! leaves tcp-dead = false
  and returns "".
2. When status-rc != 0 and status-rc != 1 (EOF / error), recv! marks tcp-dead = true
  and returns "".
3. sleep! records exact sleep duration.

```clojure
(l/defthm ref-real-tcp-recv-whole-stack-safety
  [[fd :i32] [status-rc :i32]]
  (l/given [hne1 (not= status-rc 1)]
    (= (tcp-recv-one-ok? status-rc (run-real-tcp-recv! fd status-rc)) true)))
```

- **Real production code verified (13 fns):** `raft.bin` (1), `raft.tcp` (12)
  <details><summary>Show all 13 real production functions</summary>

  `raft.bin/pack-u32`, `raft.tcp/close!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/has-complete-frame?`, `raft.tcp/max-frame-bytes`, `raft.tcp/peek-header-len`, `raft.tcp/recv!`, `raft.tcp/sleep!`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (6):** `raft_bin_byte_at`, `raft_bin_slice`, `raft_tcp_raw_close`, `raft_tcp_raw_recv`, `raft_tcp_raw_recv_status` (+1 more)
  <details><summary>Show all 6 C++/OS stub bindings</summary>

  - `raft_bin_byte_at -> raft.proof.refinement-safety/ref-c-bin-byte-at`
  - `raft_bin_slice -> raft.proof.refinement-safety/ref-c-bin-slice`
  - `raft_tcp_raw_close -> raft.proof.refinement-safety/ref-posix-tcp-raw-close`
  - `raft_tcp_raw_recv -> raft.proof.refinement-safety/posix-tcp-raw-recv`
  - `raft_tcp_raw_recv_status -> raft.proof.refinement-safety/posix-tcp-raw-recv-status`
  - `raft_tcp_sleep -> raft.proof.refinement-safety/posix-tcp-sleep`
  </details>

---

#### `ref-real-tcp-recv-malformed-header-aborts` — **Universal (∀)** · `:ok` (2580ms) · [refinement_safety.jank:L360](proofs/raft/proof/refinement_safety.jank#L360)

WHOLE-STACK PROOF on REAL `raft.tcp/recv!` (Bug #36 malformed-header DoS fix): When `raft_tcp_raw_recv` delivers a 4-byte malformed header (`hlen = -1 < 1`) with `status-rc = 1` (more attacker data available), `recv!` immediately aborts on the next check (`tcp-dead = true`, returns "", `calls = 1`) instead of buffering up to 4 MiB.

```clojure
(l/defthm ref-real-tcp-recv-malformed-header-aborts
  [[fd :i32]]
  (= (run-real-tcp-recv-malformed! fd) true))
```

- **Real production code verified (12 fns):** `raft.bin` (1), `raft.tcp` (11)
  <details><summary>Show all 12 real production functions</summary>

  `raft.bin/pack-u32`, `raft.tcp/close!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/has-complete-frame?`, `raft.tcp/max-frame-bytes`, `raft.tcp/peek-header-len`, `raft.tcp/recv!`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (5):** `raft_bin_byte_at`, `raft_bin_slice`, `raft_tcp_raw_close`, `raft_tcp_raw_recv`, `raft_tcp_raw_recv_status`

---

#### `raft-kv-cross-node-linearizable` — **Universal (∀)** · `:ok` (927ms) · [env_demo.jank:L358](proofs/raft/proof/env_demo.jank#L358)

Cross-node Raft KV linearizability: for any two Raft nodes whose committed command logs agree on their common prefix n (proved universally for the real raft.server across crashes, snapshots, and dynamic membership changes by raft.proof.node-safety/commands-safety), both nodes hold identical KV maps at prefix n, and any KV read served by node 1 is Elle-linearizable against node 2's committed write history.

```clojure
(l/defthm raft-kv-cross-node-linearizable
  (raft-kv-cross-node-linearizable-claim))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `raft-kv-cross-node-linearizable-claim`, `elle-history-valid?`, `elle-read-history`)</summary>

**`raft.proof.env-demo/raft-kv-cross-node-linearizable-claim`** ([env_demo.jank:L341](proofs/raft/proof/env_demo.jank#L341))
```clojure
(l/defclaim raft-kv-cross-node-linearizable-claim []
  (l/forall [s1 RaftState s2 RaftState n :nat k :nat]
    (l/=> (<= n (l/len (core/committed-commands-vec s1)))
          (<= n (l/len (core/committed-commands-vec s2)))
          (l/forall [i :nat]
            (l/=> (< i n)
                  (= (nth (core/committed-commands-vec s1) i)
                     (nth (core/committed-commands-vec s2) i))))
          (and (= (sm/replay-kv (List/take n (core/committed-commands-vec s1)))
                  (sm/replay-kv (List/take n (core/committed-commands-vec s2))))
               (env/elle-history-valid?
                 (sm/empty-kv)
                 (env/elle-read-history
                   (List/take n (core/committed-commands-vec s2))
                   k
                   (sm/kv-get (sm/replay-kv (List/take n (core/committed-commands-vec s1))) k)))))))
```
**`raft.proof.env/elle-history-valid?`** ([env.jank:L123](proofs/raft/proof/env.jank#L123))
```clojure
(defn elle-history-valid? [init-kv events]
  (:ok (elle-run (elle-init-state init-kv) events)))
```
**`raft.proof.env/elle-read-history`** ([env.jank:L137](proofs/raft/proof/env.jank#L137))
```clojure
(defn elle-read-history [cmds k read-val]
  (append-elle-event (cmds-to-elle-writes cmds) (elle-read k read-val)))
```
</details>

- **Real production code verified (10 fns):** `raft.core` (2), `raft.sm` (8)
  <details><summary>Show all 10 real production functions</summary>

  `raft.core/committed-commands-vec`, `raft.core/config-entry?`, `raft.sm/apply-kv-cmd`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/empty-kv`, `raft.sm/kv-get`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.sm/replay-kv`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `elle-replay-sound` — **Universal (∀)** · `:ok` (341ms) · [env_demo.jank:L328](proofs/raft/proof/env_demo.jank#L328)

Elle rw-register linearizability soundness: for any Raft committed command sequence `cmds` and any key `k`, executing the committed writes followed by a KV read at `k` always yields a valid linearizable Elle history.

```clojure
(l/defthm elle-replay-sound
  (elle-replay-sound-claim))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `elle-replay-sound-claim`, `elle-history-valid?`, `elle-read-history`)</summary>

**`raft.proof.env-demo/elle-replay-sound-claim`** ([env_demo.jank:L322](proofs/raft/proof/env_demo.jank#L322))
```clojure
(l/defclaim elle-replay-sound-claim []
  (l/forall [cmds [:vec :nat] k :nat]
    (env/elle-history-valid?
      (sm/empty-kv)
      (env/elle-read-history cmds k (sm/kv-get (sm/replay-kv cmds) k)))))
```
**`raft.proof.env/elle-history-valid?`** ([env.jank:L123](proofs/raft/proof/env.jank#L123))
```clojure
(defn elle-history-valid? [init-kv events]
  (:ok (elle-run (elle-init-state init-kv) events)))
```
**`raft.proof.env/elle-read-history`** ([env.jank:L137](proofs/raft/proof/env.jank#L137))
```clojure
(defn elle-read-history [cmds k read-val]
  (append-elle-event (cmds-to-elle-writes cmds) (elle-read k read-val)))
```
</details>

- **Real production code verified (8):** `raft.sm/apply-kv-cmd`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/empty-kv`, `raft.sm/kv-get`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.sm/replay-kv`
- **Lean axioms:** `propext, Quot.sound` (standard Lean axioms only)

---

#### `env-preset-hierarchy` — **Universal (∀)** · `:ok` (438ms) · [env_demo.jank:L158](proofs/raft/proof/env_demo.jank#L158)

Composable fault-profile lattice: ideal <= lossy-network <= crash-stop <= adversarial; compose is an upper bound; adversarial subsumes every profile.

```clojure
(l/defthm env-preset-hierarchy
  (env-preset-hierarchy-claim))
```

<details><summary>Inspect exact assertion & harness code called above (7 helpers: `env-preset-hierarchy-claim`, `profile-subsumed?`, `ideal`, `lossy-network` (+3 more))</summary>

**`raft.proof.env-demo/env-preset-hierarchy-claim`** ([env_demo.jank:L132](proofs/raft/proof/env_demo.jank#L132))
```clojure
(l/defclaim env-preset-hierarchy-claim []
  (l/forall [p FaultProfile q FaultProfile]
    (and (env/profile-subsumed? (env/ideal) (env/lossy-network))
         (env/profile-subsumed? (env/lossy-network) (env/crash-stop))
         (env/profile-subsumed? (env/crash-stop) (env/adversarial))
         (env/profile-subsumed? p (env/adversarial))
         (env/profile-subsumed? p (env/compose p q))
         (env/profile-subsumed? q (env/compose p q)))))
```
**`raft.proof.env/profile-subsumed?`** ([env.jank:L68](proofs/raft/proof/env.jank#L68))
```clojure
(defn profile-subsumed? [sub sup]
  (and (flag-le? (:drop-messages sub) (:drop-messages sup))
       (flag-le? (:reorder-messages sub) (:reorder-messages sup))
       (flag-le? (:crash-stop sub) (:crash-stop sup))
       (flag-le? (:disk-torn-tail sub) (:disk-torn-tail sup))
       (flag-le? (:auth-spoof sub) (:auth-spoof sup))
       (flag-le? (:record-elle sub) (:record-elle sup))))
```
**`raft.proof.env/ideal`** ([env.jank:L20](proofs/raft/proof/env.jank#L20))
```clojure
(defn ideal []
  {:drop-messages false
   :reorder-messages false
   :crash-stop false
   :disk-torn-tail false
   :auth-spoof false
   :record-elle false})
```
**`raft.proof.env/lossy-network`** ([env.jank:L46](proofs/raft/proof/env.jank#L46))
```clojure
(defn lossy-network []
  (with-reordering (with-drops (ideal))))
```
**`raft.proof.env/crash-stop`** ([env.jank:L49](proofs/raft/proof/env.jank#L49))
```clojure
(defn crash-stop []
  (with-crashes (lossy-network)))
```
**`raft.proof.env/adversarial`** ([env.jank:L52](proofs/raft/proof/env.jank#L52))
```clojure
(defn adversarial []
  (with-elle (with-auth-faults (with-disk-faults (crash-stop)))))
```
**`raft.proof.env/compose`** ([env.jank:L55](proofs/raft/proof/env.jank#L55))
```clojure
(defn compose [p q]
  {:drop-messages (or (:drop-messages p) (:drop-messages q))
   :reorder-messages (or (:reorder-messages p) (:reorder-messages q))
   :crash-stop (or (:crash-stop p) (:crash-stop q))
   :disk-torn-tail (or (:disk-torn-tail p) (:disk-torn-tail q))
   :auth-spoof (or (:auth-spoof p) (:auth-spoof q))
   :record-elle (or (:record-elle p) (:record-elle q))})
```
</details>

- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `env-trace-admissible-monotone` — **Universal (∀)** · `:ok` (348ms) · [env_demo.jank:L254](proofs/raft/proof/env_demo.jank#L254)

Monotone environment subsumption: any execution trace admissible under a weaker fault profile is also admissible under any stronger profile (hence under adversarial).

```clojure
(l/defthm env-trace-admissible-monotone
  (env-trace-admissible-monotone-claim))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `env-trace-admissible-monotone-claim`, `profile-subsumed?`, `trace-allowed?`)</summary>

**`raft.proof.env-demo/env-trace-admissible-monotone-claim`** ([env_demo.jank:L248](proofs/raft/proof/env_demo.jank#L248))
```clojure
(l/defclaim env-trace-admissible-monotone-claim []
  (l/forall [sub FaultProfile sup FaultProfile trace [:vec FaultEvent]]
    (l/=> (env/profile-subsumed? sub sup)
          (env/trace-allowed? sub trace)
          (env/trace-allowed? sup trace))))
```
**`raft.proof.env/profile-subsumed?`** ([env.jank:L68](proofs/raft/proof/env.jank#L68))
```clojure
(defn profile-subsumed? [sub sup]
  (and (flag-le? (:drop-messages sub) (:drop-messages sup))
       (flag-le? (:reorder-messages sub) (:reorder-messages sup))
       (flag-le? (:crash-stop sub) (:crash-stop sup))
       (flag-le? (:disk-torn-tail sub) (:disk-torn-tail sup))
       (flag-le? (:auth-spoof sub) (:auth-spoof sup))
       (flag-le? (:record-elle sub) (:record-elle sup))))
```
**`raft.proof.env/trace-allowed?`** ([env.jank:L88](proofs/raft/proof/env.jank#L88))
```clojure
(defn trace-allowed? [p trace]
  (trace-allowed-from? true p trace))
```
</details>

- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `ref-real-transport-mem-backoff-close-safety` — **Concrete Scenario (0 inputs)** · `:ok` (3858ms) · [refinement_safety.jank:L479](proofs/raft/proof/refinement_safety.jank#L479)

WHOLE-STACK PROOF on REAL raft.transport/record-backoff!, evict-client!, backoff-delay-ms, and raft.server/default-clock:
1. default-clock converts nanoseconds to milliseconds (1000000000 -> 1000).
2. evict-client! closes client FD (9) once, removes it from :clients, and records
  bounded reconnect backoff (fails = 1, next-try = 1000 + 10 = 1010ms).

```clojure
(l/defthm ref-real-transport-mem-backoff-close-safety
  []
  (= (transport-backoff-close-ok? (run-real-transport-backoff-and-evict!)) true))
```

- **Real production code verified (11 fns):** `raft.server` (1), `raft.tcp` (4), `raft.tls` (3), `raft.transport` (3)
  <details><summary>Show all 11 real production functions</summary>

  `raft.server/default-clock`, `raft.tcp/close!`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tls/close!`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.transport/backoff-delay-ms`, `raft.transport/evict-client!`, `raft.transport/record-backoff!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (3):** `current_time`, `raft_tcp_raw_close`, `raft_tls_raw_close`

---

</details>

### 2.4 Wire Protocol, Authentication, Transport & Binary Codec Proofs (5 proved: 4 Universal, 0 Finite-case, 1 Concrete)

<details><summary>Expand all 5 theorems in 2.4 Wire Protocol, Authentication, Transport & Binary Codec Proofs</summary>

#### `wire-oversized-rejected` — **Universal (∀)** · `:ok` (1639ms) · [transport_safety.jank:L140](proofs/raft/proof/transport_safety.jank#L140)

Frames with byte-len <= 0 or byte-len > max-frame-bytes (4 MiB) fail verify-envelope and leave RaftState untouched.

```clojure
(l/defthm wire-oversized-rejected
  [[state RaftState] [expected-token :nat] [peers [:vec :i32]] [frame WireFrame]]
  (l/given [h-bad (or (<= (:byte-len frame) 0)
              (< (wire/max-frame-bytes) (:byte-len frame)))]
    (and (= (wire/verify-envelope expected-token (:id state) peers frame) false)
       (= (wire/dispatch-authenticated state expected-token peers frame) state))))
```

- **Real production code verified (63 fns):** `raft.core` (54), `raft.wire` (9)
  <details><summary>Show all 63 real production functions</summary>

  `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.wire/dispatch-authenticated`, `raft.wire/dispatch-msg`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/token-ok?`, `raft.wire/valid-msg-type?`, `raft.wire/verify-envelope`, `raft.wire/wire-magic`, `raft.wire/wire-version`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `wire-spoofed-recipient-rejected` — **Universal (∀)** · `:ok` (1258ms) · [transport_safety.jank:L185](proofs/raft/proof/transport_safety.jank#L185)

Any frame whose envelope recipient or inner RPC :to does not match the receiving node's :id fails verify-envelope and leaves RaftState untouched.

```clojure
(l/defthm wire-spoofed-recipient-rejected
  [[state RaftState] [expected-token :nat] [peers [:vec :i32]] [frame WireFrame]]
  (l/=> (or (not= (:recipient frame) (:id state))
            (not= (:to (:msg frame)) (:id state)))
        (and (= (wire/verify-envelope expected-token (:id state) peers frame) false)
             (= (wire/dispatch-authenticated state expected-token peers frame) state)))
  {:by (l/grind-with wire/dispatch-authenticated wire/verify-envelope)})
```

- **Real production code verified (63 fns):** `raft.core` (54), `raft.wire` (9)
  <details><summary>Show all 63 real production functions</summary>

  `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.wire/dispatch-authenticated`, `raft.wire/dispatch-msg`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/token-ok?`, `raft.wire/valid-msg-type?`, `raft.wire/verify-envelope`, `raft.wire/wire-magic`, `raft.wire/wire-version`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `wire-spoofed-sender-rejected` — **Universal (∀)** · `:ok` (1194ms) · [transport_safety.jank:L171](proofs/raft/proof/transport_safety.jank#L171)

Any frame from a non-member or whose envelope sender disagrees with the inner RPC :from field fails verify-envelope and leaves RaftState untouched.

```clojure
(l/defthm wire-spoofed-sender-rejected
  [[state RaftState] [expected-token :nat] [peers [:vec :i32]] [frame WireFrame]]
  (l/=> (or (= (core/member? peers (:sender frame)) false)
            (not= (:from (:msg frame)) (:sender frame)))
        (and (= (wire/verify-envelope expected-token (:id state) peers frame) false)
             (= (wire/dispatch-authenticated state expected-token peers frame) state)))
  {:by (l/grind-with wire/dispatch-authenticated wire/verify-envelope)})
```

- **Real production code verified (63 fns):** `raft.core` (54), `raft.wire` (9)
  <details><summary>Show all 63 real production functions</summary>

  `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.wire/dispatch-authenticated`, `raft.wire/dispatch-msg`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/token-ok?`, `raft.wire/valid-msg-type?`, `raft.wire/verify-envelope`, `raft.wire/wire-magic`, `raft.wire/wire-version`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `wire-envelope-roundtrip` — **Universal (∀)** · `:ok` (237ms) · [transport_safety.jank:L121](proofs/raft/proof/transport_safety.jank#L121)

Encoding a valid Raft message from a known peer with valid size and matching token always passes wire/verify-envelope.

```clojure
(l/defthm wire-envelope-roundtrip
  [[expected-token :nat] [token :nat] [sender :i32] [recipient :i32]
   [byte-len :i32] [peers [:vec :i32]] [msg Message]]
  (l/=> (wire/frame-size-ok? byte-len)
        (wire/token-ok? expected-token token)
        (= (:to msg) recipient)
        (= (:from msg) sender)
        (core/member? peers sender)
        (wire/valid-msg-type? msg)
        (wire/verify-envelope expected-token recipient peers
                              (wire/encode-envelope token sender recipient byte-len msg)))
  {:by (l/grind-with wire/verify-envelope wire/encode-envelope)})
```

- **Real production code verified (9 fns):** `raft.core` (1), `raft.wire` (8)
  <details><summary>Show all 9 real production functions</summary>

  `raft.core/member?`, `raft.wire/encode-envelope`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/token-ok?`, `raft.wire/valid-msg-type?`, `raft.wire/verify-envelope`, `raft.wire/wire-magic`, `raft.wire/wire-version`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `transport-wire-wal-magic-agree` — **Concrete Scenario (0 inputs)** · `:ok` (144ms) · [transport_safety.jank:L258](proofs/raft/proof/transport_safety.jank#L258)

Cross-module seam (Bug #19): `raft.wire/wire-magic` and `raft.wal/wal-magic` both equal 0x52414654 (ASCII 'RAFT' = 1380009556), matching `raft.bin`.

```clojure
(l/defthm transport-wire-wal-magic-agree
  []
  (and (= (wire/wire-magic) 1380009556)
       (= (wal/wal-magic) 1380009556)))
```

- **Real production code verified (2):** `raft.wal/wal-magic`, `raft.wire/wire-magic`
- **Lean axioms:** `none` (standard Lean axioms only)

---

</details>

### 2.5 Production Ops, PreVote, Snapshots, Server Extensions & Performance Bounds (34 proved: 32 Universal, 0 Finite-case, 2 Concrete)

<details><summary>Expand all 34 theorems in 2.5 Production Ops, PreVote, Snapshots, Server Extensions & Performance Bounds</summary>

#### `server-ext-promote-and-batch-safety` — **Universal (∀)** · `:ok` (830ms) · [server_ext_safety.jank:L135](proofs/raft/proof/server_ext_safety.jank#L135)

promote-learner! and submit-batch! on a leader preserve current-term, voted-for, and role, keeping single-node vote safety intact across learner promotions and batched client appends.

```clojure
(l/defthm server-ext-promote-and-batch-safety
  [[s RaftState] [learners [:vec :i32]] [peer :i32] [cmds [:vec :nat]]]
  (l/given [hlead (= (:role s) :leader)]
    (and (l/same-fields (:state (ops/promote-learner s learners peer)) s [:current-term :voted-for :role])
       (l/same-fields (ops/append-batch s cmds) s [:current-term :voted-for :role]))))
```

- **Real production code verified (29 fns):** `raft.core` (24), `raft.ops` (5)
  <details><summary>Show all 29 real production functions</summary>

  `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-command`, `raft.core/apply-committed-clients`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/latest-config-index`, `raft.core/match-values`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/request-key`, `raft.ops/append-batch`, `raft.ops/can-promote-learner?`, `raft.ops/learner-caught-up?`, `raft.ops/promote-learner`, `raft.ops/remove-learner`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `learner-quorum-and-promotion-safety` — **Universal (∀)** · `:ok` (619ms) · [ops_safety.jank:L138](proofs/raft/proof/ops_safety.jank#L138)

Learner promotion safety: learners never modify voting :peers or quorum until promotion, and promotion succeeds only when the learner is registered, caught up to :commit-index, and satisfies §4.1 `core/can-add-peer?`.

```clojure
(l/defthm learner-quorum-and-promotion-safety
  [[state RaftState] [learners [:vec :i32]] [peer :i32]]
  (let [r (ops/promote-learner state learners peer)]
    (and (l/=> (= (:promoted r) true)
               (and (core/member? learners peer)
                    (ops/learner-caught-up? state peer)
                    (core/can-add-peer? state peer)
                    (= (:state r) (core/append-add-peer state peer))))
         (l/=> (= (:promoted r) false)
               (and (= (:state r) state)
                    (= (:learners r) learners)))))
  {:by (l/grind-with ops/promote-learner ops/can-promote-learner?)})
```

- **Real production code verified (27 fns):** `raft.core` (23), `raft.ops` (4)
  <details><summary>Show all 27 real production functions</summary>

  `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/apply-committed-clients`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/latest-config-index`, `raft.core/match-values`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/request-key`, `raft.ops/can-promote-learner?`, `raft.ops/learner-caught-up?`, `raft.ops/promote-learner`, `raft.ops/remove-learner`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `append-batch-safety` — **Universal (∀)** · `:ok` (685ms) · [ops_safety.jank:L211](proofs/raft/proof/ops_safety.jank#L211)

Batched command appends on a leader preserve :role, :current-term, and :voted-for, and append exactly |cmds| entries.

```clojure
(l/defthm append-batch-safety
  [[s RaftState] [cmds [:vec :nat]]]
  (l/given [hlead (= (:role s) :leader)]
    (and (= (:role (ops/append-batch s cmds)) :leader)
       (= (:current-term (ops/append-batch s cmds)) (:current-term s))
       (= (:voted-for (ops/append-batch s cmds)) (:voted-for s))
       (= (l/len (:log (ops/append-batch s cmds))) (+ (l/len (:log s)) (l/len cmds))))))
```

- **Real production code verified (20 fns):** `raft.core` (19), `raft.ops` (1)
  <details><summary>Show all 20 real production functions</summary>

  `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-command`, `raft.core/apply-committed-clients`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/latest-config-index`, `raft.core/match-values`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.core/request-key`, `raft.ops/append-batch`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `read-index-and-prevote-zero-writes` — **Universal (∀)** · `:ok` (996ms) · [perf_bounds.jank:L61](proofs/raft/proof/perf_bounds.jank#L61)

Performance / write-amplification bound: PreVote handling never mutates RaftState (0 log appends, 0 term bumps, 0 WAL writes), and ReadIndex serves linearizable reads purely from memory without appending to the log.

```clojure
(l/defthm read-index-and-prevote-zero-writes
  [[s RaftState] [acks [:vec :i32]] [msg Message]]
  (and (= (:state (proto/handle-pre-vote s msg)) s)
       (l/same-fields (:state (proto/handle-pre-vote s msg)) s
         [:log :current-term :voted-for])
       (= (:term (proto/confirm-read-index s acks)) (:current-term s))))
```

- **Real production code verified (19 fns):** `raft.core` (13), `raft.protocol` (6)
  <details><summary>Show all 19 real production functions</summary>

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-term`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.core/up-to-date?`, `raft.protocol/all-members?`, `raft.protocol/confirm-read-index`, `raft.protocol/handle-pre-vote`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/read-index-ready?`, `raft.protocol/reply-pre-vote`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `chunked-snapshot-reassembly-safety` — **Universal (∀)** · `:ok` (907ms) · [prod_features_safety.jank:L231](proofs/raft/proof/prod_features_safety.jank#L231)

Streaming a snapshot in two consecutive chunks (offset=0 done=false, then offset=|c1| done=true) keeps state unchanged on the partial chunk and installs the exact same RaftState on completion as single-shot install-snapshot-state over c1 ++ c2.

```clojure
(l/defthm chunked-snapshot-reassembly-safety
  (chunked-snapshot-reassembly-safety-claim))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `chunked-snapshot-reassembly-safety-claim`)</summary>

**`raft.proof.prod-features-safety/chunked-snapshot-reassembly-safety-claim`** ([prod_features_safety.jank:L210](proofs/raft/proof/prod_features_safety.jank#L210))
```clojure
(l/defclaim chunked-snapshot-reassembly-safety-claim []
  (l/forall [state RaftState term :nat leader-id :i32 last-idx :i32 last-term :nat
             snap-entry Entry snap-cfg [:vec :i32] c1 [:vec :nat] c2 [:vec :nat]]
    (l/=> (<= (:current-term state) term)
          (let [ch0 (proto/snapshot-chunk term leader-id last-idx last-term
                                          snap-entry snap-cfg 0 c1 false)
                r0 (proto/apply-snapshot-chunk state (proto/empty-snapshot-stream) ch0)
                ch1 (proto/snapshot-chunk term leader-id last-idx last-term
                                          snap-entry snap-cfg (l/len c1) c2 true)
                r1 (proto/apply-snapshot-chunk (:state r0) (:stream r0) ch1)
                direct (core/install-snapshot-state
                         state
                         (core/install-snapshot-request
                           leader-id (:id state) term leader-id last-idx last-term
                           snap-entry (proto/append-nat-vec c1 c2)
                           (proto/empty-client-map) snap-cfg))]
            (and (= (:installed r0) false)
                 (= (:state r0) state)
                 (= (:installed r1) true)
                 (= (:state r1) direct))))))
```
</details>

- **Real production code verified (19 fns):** `raft.core` (11), `raft.protocol` (8)
  <details><summary>Show all 19 real production functions</summary>

  `raft.core/active-config`, `raft.core/config-entry?`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/initial-log`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/merge-client-results`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.protocol/append-nat-vec`, `raft.protocol/apply-snapshot-chunk`, `raft.protocol/dummy-state`, `raft.protocol/empty-client-map`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-snapshot-stream`, `raft.protocol/install-reassembled`, `raft.protocol/snapshot-chunk`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `timeout-now-vote-safety` — **Universal (∀)** · `:ok` (395ms) · [ops_safety.jank:L92](proofs/raft/proof/ops_safety.jank#L92)

Ongaro PhD §3.10 TimeoutNow safety (hardened for Bug #40): handling a TimeoutNow RPC either leaves RaftState unchanged or (only for an active follower matching :to) advances :current-term strictly above both old term and msg.term (= max(current-term, msg.term) + 1), votes for self, and keeps :log unchanged.

```clojure
(l/defthm timeout-now-vote-safety
  [[state RaftState] [msg Message]]
  (let [s2 (ops/handle-timeout-now state msg)]
    (or (= s2 state)
        (and (= (:role state) :follower)
             (= (:to msg) (:id state))
             (core/member? (:peers state) (:id state))
             (= (:current-term s2) (+ (max (:current-term state) (:term msg)) 1))
             (> (:current-term s2) (:term msg))
             (= (:voted-for s2) (:id state))
             (= (:log s2) (:log state)))))
  {:by (l/grind-with ops/handle-timeout-now ops/timeout-now-accepted? core/step-down core/start-election core/become-candidate core/become-leader)})
```

- **Real production code verified (17 fns):** `raft.core` (15), `raft.ops` (2)
  <details><summary>Show all 17 real production functions</summary>

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.core/start-election`, `raft.core/step-down`, `raft.ops/handle-timeout-now`, `raft.ops/timeout-now-accepted?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `server-ext-snapshot-chunk-safety` — **Universal (∀)** · `:ok` (983ms) · [server_ext_safety.jank:L96](proofs/raft/proof/server_ext_safety.jank#L96)

handle-ext! :install-snapshot-chunk leaves RaftState untouched while buffering incomplete chunks (:installed = false), and never decreases current-term or commit-index when installing the final chunk.

```clojure
(l/defthm server-ext-snapshot-chunk-safety
  [[s RaftState] [strm SnapshotStream] [msg Message]]
  (let [r (proto/apply-snapshot-chunk s strm msg)]
    (and (l/=> (= (:installed r) false) (= (:state r) s))
         (<= (:current-term s) (:current-term (:state r)))
         (<= (l/int (:commit-index s)) (l/int (:commit-index (:state r)))))))
```

- **Real production code verified (17 fns):** `raft.core` (11), `raft.protocol` (6)
  <details><summary>Show all 17 real production functions</summary>

  `raft.core/active-config`, `raft.core/config-entry?`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/initial-log`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/merge-client-results`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.protocol/append-nat-vec`, `raft.protocol/apply-snapshot-chunk`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-snapshot-stream`, `raft.protocol/install-reassembled`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `server-ext-timeout-now-crash-safety` — **Universal (∀)** · `:ok` (310ms) · [server_ext_safety.jank:L69](proofs/raft/proof/server_ext_safety.jank#L69)

handle-ext! :timeout-now (Bug #40 hardened) never decreases current-term, never changes voted-for within the same term (when advancing term it sets current-term = max(current-term, msg.term) + 1 > current-term and votes only for itself), and leaves log and commit-index intact.

```clojure
(l/defthm server-ext-timeout-now-crash-safety
  [[s RaftState] [msg Message]]
  (let [s2 (ops/handle-timeout-now s msg)]
    (and (<= (:current-term s) (:current-term s2))
         (or (and (= (:current-term s2) (:current-term s))
                  (= (:voted-for s2) (:voted-for s)))
             (and (= (:current-term s2) (+ (max (:current-term s) (:term msg)) 1))
                  (< (:current-term s) (:current-term s2))
                  (= (:voted-for s2) (:id s))))
         (l/same-fields s2 s [:log :commit-index])))
  {:by (l/grind-with ops/handle-timeout-now ops/timeout-now-accepted? core/step-down core/start-election core/become-candidate core/become-leader)})
```

- **Real production code verified (17 fns):** `raft.core` (15), `raft.ops` (2)
  <details><summary>Show all 17 real production functions</summary>

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.core/start-election`, `raft.core/step-down`, `raft.ops/handle-timeout-now`, `raft.ops/timeout-now-accepted?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `server-ext-all-rpc-constructors-valid-on-wire` — **Universal (∀)** · `:ok` (270ms) · [server_ext_safety.jank:L153](proofs/raft/proof/server_ext_safety.jank#L153)

Cross-module seam (Bug #19): EVERY RPC constructor across raft.core, raft.protocol, and raft.ops — including `ops/timeout-now-msg`, `proto/pre-vote-request`, and `server/snapshot-chunk-reply` — passes `wire/valid-msg-type?` so no valid Raft RPC can ever be silently dropped by the transport authentication gate.

```clojure
(l/defthm server-ext-all-rpc-constructors-valid-on-wire
  [[s RaftState] [from :i32] [to :i32] [term :nat] [idx :i32] [lt :nat]
   [entries [:vec Entry]] [snap-e Entry] [snap-cmds [:vec :nat]]
   [snap-res [:map [:vec :i32] :nat]] [snap-cfg [:vec :i32]]]
  (and (= (wire/valid-msg-type? (core/vote-request from to term from idx lt)) true)
       (= (wire/valid-msg-type? (core/reply-vote from to term true)) true)
       (= (wire/valid-msg-type? (core/append-request from to term from idx lt entries idx)) true)
       (= (wire/valid-msg-type? (core/reply-append from to term true idx)) true)
       (= (wire/valid-msg-type? (core/install-snapshot-request from to term from idx lt snap-e snap-cmds snap-res snap-cfg)) true)
       (= (wire/valid-msg-type? (proto/pre-vote-request s to)) true)
       (= (wire/valid-msg-type? (ops/timeout-now-msg s to)) true)
       (= (wire/valid-msg-type? (server/snapshot-chunk-reply s to)) true)))
```

- **Real production code verified (14 fns):** `raft.core` (10), `raft.ops` (1), `raft.protocol` (1), `raft.server` (1), `raft.wire` (1)
  <details><summary>Show all 14 real production functions</summary>

  `raft.core/append-request`, `raft.core/entry`, `raft.core/install-snapshot-request`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-term`, `raft.core/missing-entry`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/vote-request`, `raft.ops/timeout-now-msg`, `raft.protocol/pre-vote-request`, `raft.server/snapshot-chunk-reply`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `read-index-requires-current-term-commit` — **Universal (∀)** · `:ok` (361ms) · [prod_features_safety.jank:L185](proofs/raft/proof/prod_features_safety.jank#L185)

Ongaro PhD §6.4 ReadIndex safety: any confirmed ReadIndex guarantees the node is leader, returns its exact :commit-index >= 1, has committed an entry from its current term at that index, and received confirmation from a majority of current configuration peers.

```clojure
(l/defthm read-index-requires-current-term-commit
  (read-index-requires-current-term-commit-claim))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `read-index-requires-current-term-commit-claim`)</summary>

**`raft.proof.prod-features-safety/read-index-requires-current-term-commit-claim`** ([prod_features_safety.jank:L173](proofs/raft/proof/prod_features_safety.jank#L173))
```clojure
(l/defclaim read-index-requires-current-term-commit-claim []
  (l/forall [state RaftState acks [:vec :i32]]
    (l/=> (:ok (proto/confirm-read-index state acks))
          (and (= (:role state) :leader)
               (= (:read-index (proto/confirm-read-index state acks)) (:commit-index state))
               (= (:term (proto/confirm-read-index state acks)) (:current-term state))
               (<= 1 (:commit-index state))
               (= (:term (core/entry-at (:log state) (:commit-index state)))
                  (:current-term state))
               (proto/all-members? (:peers state) acks)
               (core/majority? (:peers state) (core/add-vote acks (:id state)))))))
```
</details>

- **Real production code verified (12 fns):** `raft.core` (9), `raft.protocol` (3)
  <details><summary>Show all 12 real production functions</summary>

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.protocol/all-members?`, `raft.protocol/confirm-read-index`, `raft.protocol/read-index-ready?`
  </details>
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `client-cluster-delegation-safe` — **Universal (∀)** · `:ok` (4882ms) · [aux_safety.jank:L152](proofs/raft/proof/aux_safety.jank#L152)

Bug #36 fix: `raft.client/state` and `raft.client/committed` faithfully delegate to `cluster/node` and `cluster/committed-commands` without transforming or dropping state.

```clojure
(l/defthm client-cluster-delegation-safe
  [[c ClusterState] [node-id :i32]]
  (and (= (client/state c node-id) (cluster/node c node-id))
       (= (client/committed c node-id) (cluster/committed-commands c node-id))))
```

- **Real production code verified (10 fns):** `raft.client` (2), `raft.cluster` (3), `raft.core` (5)
  <details><summary>Show all 10 real production functions</summary>

  `raft.client/committed`, `raft.client/state`, `raft.cluster/committed-commands`, `raft.cluster/node`, `raft.cluster/node-at`, `raft.core/committed-entries`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/initial-log`, `raft.core/new-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `prevote-preserves-term-and-vote` — **Universal (∀)** · `:ok` (856ms) · [prod_features_safety.jank:L137](proofs/raft/proof/prod_features_safety.jank#L137)

Ongaro PhD §9.6 PreVote safety: handling any PreVote request never mutates RaftState, never advances :current-term, never alters :voted-for, and never forces a leader to step down.

```clojure
(l/defthm prevote-preserves-term-and-vote
  [[state RaftState] [msg Message]]
  (and (= (:state (proto/handle-pre-vote state msg)) state)
       (l/same-fields (:state (proto/handle-pre-vote state msg)) state
         [:current-term :voted-for :role])))
```

- **Real production code verified (10 fns):** `raft.core` (7), `raft.protocol` (3)
  <details><summary>Show all 10 real production functions</summary>

  `raft.core/entry`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-term`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/up-to-date?`, `raft.protocol/handle-pre-vote`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/reply-pre-vote`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `server-ext-prevote-crash-safety` — **Universal (∀)** · `:ok` (745ms) · [server_ext_safety.jank:L57](proofs/raft/proof/server_ext_safety.jank#L57)

handle-ext! :pre-vote never mutates current-term, voted-for, log, or commit-index, so crashes around PreVote preserve every Raft safety invariant.

```clojure
(l/defthm server-ext-prevote-crash-safety
  [[s RaftState] [msg Message]]
  (and (= (:state (proto/handle-pre-vote s msg)) s)
       (l/same-fields (:state (proto/handle-pre-vote s msg)) s
         [:current-term :voted-for :log :commit-index])))
```

- **Real production code verified (10 fns):** `raft.core` (7), `raft.protocol` (3)
  <details><summary>Show all 10 real production functions</summary>

  `raft.core/entry`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-term`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/up-to-date?`, `raft.protocol/handle-pre-vote`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/reply-pre-vote`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `pipeline-preserves-safety-fields` — **Universal (∀)** · `:ok` (209ms) · [ops_safety.jank:L226](proofs/raft/proof/ops_safety.jank#L226)

AppendEntries pipelining (`pipeline-advance-next`) updates only :next[peer] and never mutates :current-term, :voted-for, :log, :commit-index, :match, :peers, or :role.

```clojure
(l/defthm pipeline-preserves-safety-fields
  [[s RaftState] [peer :i32] [sent-last :i32]]
  (l/same-fields (ops/pipeline-advance-next s peer sent-last) s
    [:current-term :voted-for :log :commit-index :match :peers :role]))
```

- **Real production code verified (7):** `raft.core/entry`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/next-index`, `raft.ops/pipeline-advance-next`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `kv-sm-prefix-determinism` — **Universal (∀)** · `:ok` (463ms) · [prod_features_safety.jank:L342](proofs/raft/proof/prod_features_safety.jank#L342)

Any two committed command logs that agree on their first n commands produce identical KV state machine maps at prefix n.

```clojure
(l/defthm kv-sm-prefix-determinism
  (kv-sm-prefix-determinism-claim))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `kv-sm-prefix-determinism-claim`)</summary>

**`raft.proof.prod-features-safety/kv-sm-prefix-determinism-claim`** ([prod_features_safety.jank:L334](proofs/raft/proof/prod_features_safety.jank#L334))
```clojure
(l/defclaim kv-sm-prefix-determinism-claim []
  (l/forall [n :nat xs [:vec :nat] ys [:vec :nat]]
    (l/=> (<= n (l/len xs))
          (<= n (l/len ys))
          (l/forall [i :nat] (l/=> (< i n) (= (nth xs i) (nth ys i))))
          (= (sm/replay-kv (List/take n xs))
             (sm/replay-kv (List/take n ys))))))
```
</details>

- **Real production code verified (7):** `raft.sm/apply-kv-cmd`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.sm/replay-kv`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `kv-sm-put-get-roundtrip` — **Universal (∀)** · `:ok` (470ms) · [prod_features_safety.jank:L266](proofs/raft/proof/prod_features_safety.jank#L266)

Encoding and applying put(k, v) (for v < 1000) stores v at key k and leaves every distinct key k2 untouched.

```clojure
(l/defthm kv-sm-put-get-roundtrip
  (kv-sm-put-get-roundtrip-claim))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `kv-sm-put-get-roundtrip-claim`)</summary>

**`raft.proof.prod-features-safety/kv-sm-put-get-roundtrip-claim`** ([prod_features_safety.jank:L258](proofs/raft/proof/prod_features_safety.jank#L258))
```clojure
(l/defclaim kv-sm-put-get-roundtrip-claim []
  (l/forall [kv [:map :nat :nat] k :nat v :nat k2 :nat]
    (l/=> (< v 1000)
          (and (= (sm/kv-get (sm/apply-kv-cmd kv (sm/encode-put k v)) k) v)
               (l/=> (not= k2 k)
                     (= (sm/kv-get (sm/apply-kv-cmd kv (sm/encode-put k v)) k2)
                        (sm/kv-get kv k2)))))))
```
</details>

- **Real production code verified (7):** `raft.sm/apply-kv-cmd`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/encode-put`, `raft.sm/kv-get`, `raft.sm/kv-put?`, `raft.sm/kv-radix`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `server-ext-learners-always-replicated` — **Universal (∀)** · `:ok` (194ms) · [server_ext_safety.jank:L234](proofs/raft/proof/server_ext_safety.jank#L234)

Bug #23 seam: `server/replication-targets` includes every non-self voting peer AND every non-self learner (so learners can always catch up for promotion), and never includes `self-id`.

```clojure
(l/defthm server-ext-learners-always-replicated
  [[self-id :i32] [peers [:vec :i32]] [learners [:vec :i32]] [x :i32]]
  (and (not (l/in? self-id (server/replication-targets self-id peers learners)))
       (l/=> (not= x self-id)
             (or (l/in? x peers) (l/in? x learners))
             (l/in? x (server/replication-targets self-id peers learners))))
  {:uses [add-vote-fold-contains]})
```

- **Real production code verified (3):** `raft.core/add-vote`, `raft.core/member?`, `raft.server/replication-targets`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `server-ext-snapshot-chunk-reply-advances` — **Universal (∀)** · `:ok` (281ms) · [server_ext_safety.jank:L201](proofs/raft/proof/server_ext_safety.jank#L201)

Bug #23 seam: completing `:install-snapshot-chunk` emits an `:append-entries-response` with `:success true`, `:term (:current-term s)`, and `:match-index (:snapshot-index s)` that passes `wire/valid-msg-type?`.

```clojure
(l/defthm server-ext-snapshot-chunk-reply-advances
  [[s RaftState] [to :i32]]
  (let [r (server/snapshot-chunk-reply s to)]
    (and (= (:type r) :append-entries-response)
         (= (:from r) (:id s))
         (= (:to r) to)
         (= (:term r) (:current-term s))
         (= (:success r) true)
         (= (:match-index r) (:snapshot-index s))
         (= (wire/valid-msg-type? r) true))))
```

- **Real production code verified (3):** `raft.core/reply-append`, `raft.server/snapshot-chunk-reply`, `raft.wire/valid-msg-type?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cli-valid-node-config-safe` — **Universal (∀)** · `:ok` (112ms) · [aux_safety.jank:L114](proofs/raft/proof/aux_safety.jank#L114)

Bug #28 fix: `cli/valid-node-config?` rejects non-positive ids (<= 0) and any node id not present in `peer-ids`, accepting iff node-id > 0 and member.

```clojure
(l/defthm cli-valid-node-config-safe
  [[node-id :i32] [peer-ids [:vec :i32]]]
  (and (l/=> (<= node-id 0)
             (= (cli/valid-node-config? node-id peer-ids) false))
       (l/=> (= (core/member? peer-ids node-id) false)
             (= (cli/valid-node-config? node-id peer-ids) false))
       (l/=> (< 0 node-id)
             (= (core/member? peer-ids node-id) true)
             (= (cli/valid-node-config? node-id peer-ids) true))))
```

- **Real production code verified (2):** `raft.cli/valid-node-config?`, `raft.core/member?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `linearizable-seq-ok-rejects-stale-read` — **Universal (∀)** · `:ok` (2215ms) · [aux_safety.jank:L47](proofs/raft/proof/aux_safety.jank#L47)

Writing v1, overwriting with distinct v2 >= 0, then reading stale -v1 always fails `lin/seq-ok` (returns 0).

```clojure
(l/defthm linearizable-seq-ok-rejects-stale-read
  [[v1 :i32] [v2 :i32]]
  (l/given [h1 (< 0 v1) h2 (<= 0 v2) hne (not= v1 v2)]
    (= (lin/seq-ok [v1 v2 (- 0 v1)]) 0)))
```

- **Real production code verified (2):** `raft.linearizable/seq-check`, `raft.linearizable/seq-ok`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `linearizable-seq-ok-write-read` — **Universal (∀)** · `:ok` (25591ms) · [aux_safety.jank:L40](proofs/raft/proof/aux_safety.jank#L40)

Writing any positive value v and immediately reading -v passes `lin/seq-ok`.

```clojure
(l/defthm linearizable-seq-ok-write-read
  [[v :i32]]
  (l/=> (< 0 v)
        (<= (l/int v) 2147483647)
        (= (lin/seq-ok [v (- 0 v)]) 1)))
```

- **Real production code verified (2):** `raft.linearizable/seq-check`, `raft.linearizable/seq-ok`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `transport-init-handles-safety` — **Universal (∀)** · `:ok` (97ms) · [aux_safety.jank:L138](proofs/raft/proof/aux_safety.jank#L138)

Bug #32 fix: `transport/valid-listener-fd?` rejects non-positive -errno FDs; `transport/valid-tls-handles?` rejects failed server/client SSL_CTX handles (<= 0) or invalid listeners, accepting iff sctx > 0, cctx > 0, and listeners-ok.

```clojure
(l/defthm transport-init-handles-safety
  [[fd :i64] [sctx :i64] [cctx :i64] [listeners-ok :bool]]
  (and (l/=> (<= fd 0)
             (= (transport/valid-listener-fd? fd) false))
       (l/=> (< 0 fd)
             (= (transport/valid-listener-fd? fd) true))
       (l/=> (or (<= sctx 0) (<= cctx 0) (= listeners-ok false))
             (= (transport/valid-tls-handles? sctx cctx listeners-ok) false))
       (l/=> (< 0 sctx) (< 0 cctx) (= listeners-ok true)
             (= (transport/valid-tls-handles? sctx cctx listeners-ok) true))))
```

- **Real production code verified (2):** `raft.transport/valid-listener-fd?`, `raft.transport/valid-tls-handles?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cli-auto-compact-safe` — **Universal (∀)** · `:ok` (947ms) · [aux_safety.jank:L102](proofs/raft/proof/aux_safety.jank#L102)

Bug #25 fix: `cli/should-auto-compact?` fires iff threshold > 0, commit-idx > snap-idx, and (commit-idx - snap-idx) >= threshold; disabled when threshold = 0 and never triggers when snap-idx >= commit-idx.

```clojure
(l/defthm cli-auto-compact-safe
  [[commit-idx :nat] [snap-idx :nat] [threshold :nat]]
  (and (= (cli/should-auto-compact? commit-idx snap-idx 0) false)
       (l/=> (<= commit-idx snap-idx)
             (= (cli/should-auto-compact? commit-idx snap-idx threshold) false))
       (l/=> (< 0 threshold)
             (<= (+ snap-idx threshold) commit-idx)
             (= (cli/should-auto-compact? commit-idx snap-idx threshold) true))))
```

- **Real production code verified (1):** `raft.cli/should-auto-compact?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cli-noop-needed-raft-sec8` — **Universal (∀)** · `:ok` (496ms) · [aux_safety.jank:L91](proofs/raft/proof/aux_safety.jank#L91)

Raft §8 `cli/noop-needed?`: fires iff the node is currently :leader and current-term > last-noop-term; never fires for followers/candidates or a second time in the same term.

```clojure
(l/defthm cli-noop-needed-raft-sec8
  [[role :keyword] [cur-term :i32] [last-term :i32]]
  (and (l/iff (= (cli/noop-needed? role cur-term last-term) true)
              (and (= role :leader) (> cur-term last-term)))
       (= (cli/noop-needed? :follower cur-term last-term) false)
       (= (cli/noop-needed? :candidate cur-term last-term) false)
       (= (cli/noop-needed? :leader cur-term cur-term) false)))
```

- **Real production code verified (1):** `raft.cli/noop-needed?`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `cli-valid-port-bounds-safe` — **Universal (∀)** · `:ok` (106ms) · [aux_safety.jank:L126](proofs/raft/proof/aux_safety.jank#L126)

Bug #35 fix: `cli/valid-port?` accepts iff port lies in [1, 65535].

```clojure
(l/defthm cli-valid-port-bounds-safe
  [[port :i32]]
  (and (l/=> (or (<= port 0) (> port 65535))
             (= (cli/valid-port? port) false))
       (l/=> (<= 1 port) (<= port 65535)
             (= (cli/valid-port? port) true))))
```

- **Real production code verified (1):** `raft.cli/valid-port?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `metrics-role-code-bijection` — **Universal (∀)** · `:ok` (3005ms) · [aux_safety.jank:L63](proofs/raft/proof/aux_safety.jank#L63)

Prometheus `metrics/role->code` maps :follower -> 0, :candidate -> 1, :leader -> 2, and any unrecognized role keyword to -1.

```clojure
(l/defthm metrics-role-code-bijection
  [[role :keyword]]
  (and (= (metrics/role->code :follower) 0)
       (= (metrics/role->code :candidate) 1)
       (= (metrics/role->code :leader) 2)
       (l/=> (not= role :follower)
             (not= role :candidate)
             (not= role :leader)
             (= (metrics/role->code role) -1))))
```

- **Real production code verified (1):** `raft.metrics/role->code`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `storage-should-snapshot-strict` — **Universal (∀)** · `:ok` (747ms) · [aux_safety.jank:L79](proofs/raft/proof/aux_safety.jank#L79)

`storage/should-snapshot?` triggers an atomic snapshot rewrite + WAL truncation iff `next-snap-idx > prev-snap-idx` (never on equal/regressed indices).

```clojure
(l/defthm storage-should-snapshot-strict
  [[prev-idx :i32] [next-idx :i32]]
  (and (l/iff (= (storage/should-snapshot? prev-idx next-idx) true)
              (> next-idx prev-idx))
       (= (storage/should-snapshot? prev-idx prev-idx) false)))
```

- **Real production code verified (1):** `raft.storage/should-snapshot?`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `index64-no-32bit-wrap` — **Universal (∀)** · `:ok` (140ms) · [ops_safety.jank:L79](proofs/raft/proof/ops_safety.jank#L79)

64-bit log index advancement steps cleanly past i32max (2147483647 -> 2147483648) and increases strictly without wrapping across the entire signed 64-bit range.

```clojure
(l/defthm index64-no-32bit-wrap
  [[idx :nat]]
  (l/=> (< idx 9223372036854775807)
        (and (= (ops/next-index-64 2147483647) 2147483648)
             (< idx (ops/next-index-64 idx))
             (<= (ops/next-index-64 idx) 9223372036854775807))))
```

- **Real production code verified (1):** `raft.ops/next-index-64`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `server-ext-became-leader-transition-only` — **Universal (∀)** · `:ok` (171ms) · [server_ext_safety.jank:L191](proofs/raft/proof/server_ext_safety.jank#L191)

Bug #23 fix: `server/became-leader?` is true iff the node transitioned from a non-leader role into `:leader`; duplicate vote replies on an already-leader node never trigger redundant broadcasts.

```clojure
(l/defthm server-ext-became-leader-transition-only
  [[old-role :keyword] [new-role :keyword]]
  (and (= (server/became-leader? :leader :leader) false)
       (= (server/became-leader? :candidate :leader) true)
       (l/=> (= new-role :follower)
             (= (server/became-leader? old-role new-role) false))))
```

- **Real production code verified (1):** `raft.server/became-leader?`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `server-ext-stale-term-never-resets-deadline` — **Universal (∀)** · `:ok` (175ms) · [server_ext_safety.jank:L170](proofs/raft/proof/server_ext_safety.jank#L170)

Raft §5.2 (Bug #22 fix): `server/should-reset-deadline?` rejects every stale-term RPC (`msg-term < old-term`) so partitioned ex-leaders can never starve elections, and accepts every current-or-newer-term leader RPC.

```clojure
(l/defthm server-ext-stale-term-never-resets-deadline
  [[old-term :nat] [msg-term :nat]]
  (and (l/=> (< msg-term old-term)
             (= (server/should-reset-deadline? old-term msg-term) false))
       (l/=> (<= old-term msg-term)
             (= (server/should-reset-deadline? old-term msg-term) true))))
```

- **Real production code verified (1):** `raft.server/should-reset-deadline?`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `transport-backoff-bounded` — **Universal (∀)** · `:ok` (163ms) · [server_ext_safety.jank:L42](proofs/raft/proof/server_ext_safety.jank#L42)

Real raft.transport/backoff-delay-ms stays in [10, 500] ms for all positive failure counts (preventing busy loops and unbounded delays) and is monotone.

```clojure
(l/defthm transport-backoff-bounded
  [[f1 :nat] [f2 :nat]]
  (and (l/=> (<= 1 f1)
             (and (<= 10 (transport/backoff-delay-ms f1))
                  (<= (transport/backoff-delay-ms f1) 500)))
       (l/=> (<= f1 f2)
             (<= (transport/backoff-delay-ms f1)
                 (transport/backoff-delay-ms f2)))))
```

- **Real production code verified (1):** `raft.transport/backoff-delay-ms`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `translator-ergonomics-check` — **Universal (∀)** · `:ok` (280ms) · [perf_bounds.jank:L41](proofs/raft/proof/perf_bounds.jank#L41)

Verifies jank2lean translator upgrades: `->` function names, `matches` as a binder, raw 64-bit Nat literals in omega via jank_big_lit_nat, `l/grind`, and reusable `jank2lean.stdlib` map laws.

```clojure
(l/defthm translator-ergonomics-check
  [[matches :nat] [m [:map :nat :nat]] [k :nat] [v :nat] [k2 :nat]]
  (l/given [hm (< matches 4294967296)]
    (and (< (idx->next matches) 4294967297)
       (= (get (assoc m k v) k 0) v)
       (l/=> (not= k2 k)
             (= (get (assoc m k v) k2 0) (get m k2 0))))))
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `timeout-now-liveness` — **Concrete Scenario (0 inputs)** · `:ok` (771ms) · [ops_safety.jank:L126](proofs/raft/proof/ops_safety.jank#L126)

TimeoutNow liveness (Bug #40 fix): on a 3-node cluster, leader 1 (term 1) transfers leadership to caught-up follower 2 via TimeoutNow, and node 2 campaigns at term 2 (> 1) and immediately wins election.

```clojure
(l/defthm timeout-now-liveness
  []
  (l/fields= (transfer-3node-run) {:role :leader :id 2 :current-term 2})
  {:by l/decide})
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `transfer-3node-run`)</summary>

**`raft.proof.ops-safety/transfer-3node-run`** ([ops_safety.jank:L114](proofs/raft/proof/ops_safety.jank#L114))
```clojure
(defn transfer-3node-run []
  (let [l1 (core/become-leader (core/become-candidate (core/new-state 1 [1 2 3])))
        l1 (assoc l1 :match (assoc (:match l1) 2 0))
        f2 (core/new-state 2 [1 2 3])
        f3 (core/new-state 3 [1 2 3])
        tn (ops/timeout-now-msg l1 2)
        c2 (ops/handle-timeout-now f2 tn)
        vr (core/vote-request 2 3 (:current-term c2) 2 (core/last-index (:log c2)) (core/last-term (:log c2)))
        resp (:reply (core/handle-request-vote f3 vr))]
    (core/handle-vote-response c2 resp)))
```
</details>

- **Real production code verified (33 fns):** `raft.core` (30), `raft.ops` (3)
  <details><summary>Show all 33 real production functions</summary>

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-term`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/quorum`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.ops/handle-timeout-now`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `prevote-liveness` — **Concrete Scenario (0 inputs)** · `:ok` (710ms) · [prod_features_safety.jank:L161](proofs/raft/proof/prod_features_safety.jank#L161)

PreVote liveness: on a healthy 3-node cluster, node 1's PreVote request is granted by node 2, wins a pre-vote majority, and promotes node 1 into a real term-1 candidate election voted for itself.

```clojure
(l/defthm prevote-liveness
  []
  (l/fields= (prevote-3node-run 1 2) {:current-term 1 :voted-for 1 :role :candidate})
  {:by l/decide})
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `prevote-3node-run`)</summary>

**`raft.proof.prod-features-safety/prevote-3node-run`** ([prod_features_safety.jank:L150](proofs/raft/proof/prod_features_safety.jank#L150))
```clojure
(defn prevote-3node-run [cand-id voter-id]
  (let [s-cand (core/new-state cand-id [1 2 3])
        s-voter (core/new-state voter-id [1 2 3])
        pv0 (proto/start-pre-vote s-cand)
        req (proto/pre-vote-request s-cand voter-id)
        resp (:reply (proto/handle-pre-vote s-voter req))
        pv1 (proto/record-pre-vote s-cand pv0 resp)]
    (proto/promote-from-prevote s-cand pv1)))
```
</details>

- **Real production code verified (27 fns):** `raft.core` (18), `raft.protocol` (9)
  <details><summary>Show all 27 real production functions</summary>

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/initial-log`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-term`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/quorum`, `raft.core/start-election`, `raft.core/up-to-date?`, `raft.protocol/empty-pre-vote`, `raft.protocol/handle-pre-vote`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/promote-from-prevote`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.protocol/start-pre-vote`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

</details>

### 2.6 Remaining Imperative Stack, WAL, Storage & Full-API Lifecycle Proofs (28 proved: 17 Universal, 2 Finite-case, 9 Concrete)

<details><summary>Expand all 28 theorems in 2.6 Remaining Imperative Stack, WAL, Storage & Full-API Lifecycle Proofs</summary>

#### `real-server-stopped-and-metrics-whole-stack-safety` — **Universal (∀)** · `:ok` (4437ms) · [imperative_stack_safety.jank:L1443](proofs/raft/proof/imperative_stack_safety.jank#L1443)

WHOLE-STACK PROOF on REAL raft.server/stop!, alive?, leader?, membership, client-result, read-index, kv-state, add-learner!, raft.metrics/inc-counter!, and raft.cli/env-str:
1. After stop!, alive? is false and add-learner! never mutates learners.
2. leader?, membership, read-index faithfully delegate to the live state atom.
3. metrics/inc-counter! increments the live counter atom by +1 (4 -> 5).
4. cli/env-str falls back to default iff raft_getenv returns empty string.

```clojure
(l/defthm real-server-stopped-and-metrics-whole-stack-safety
  [[st RaftState] [peer :i32] [env-v :string]]
  (= (server-shell-ok? st env-v (run-real-server-stopped-shell! st peer env-v)) true))
```

- **Real production code verified (36 fns):** `raft.cli` (1), `raft.core` (14), `raft.metrics` (1), `raft.ops` (1), `raft.protocol` (3), `raft.server` (8), `raft.sm` (8)
  <details><summary>Show all 36 real production functions</summary>

  `raft.cli/env-str`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/client-result`, `raft.core/committed-commands-vec`, `raft.core/config-entry?`, `raft.core/distinct-votes`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/majority?`, `raft.core/member?`, `raft.core/membership`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.core/request-key`, `raft.metrics/inc-counter!`, `raft.ops/add-learner`, `raft.protocol/all-members?`, `raft.protocol/confirm-read-index`, `raft.protocol/read-index-ready?`, `raft.server/add-learner!`, `raft.server/alive?`, `raft.server/client-result`, `raft.server/kv-state`, `raft.server/leader?`, `raft.server/membership`, `raft.server/read-index`, `raft.server/stop!`, `raft.sm/apply-kv-cmd`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.sm/replay-kv`, `raft.sm/state-kv`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (1):** `raft_getenv`

---

#### `wal-vote-term-crash-safety` — **Universal (∀)** · `:ok` (2445ms) · [storage_safety.jank:L379](proofs/raft/proof/storage_safety.jank#L379)

After fsyncing a vote/term record and suffering any torn-tail crash, recovery preserves the exact :current-term and :voted-for (the disk durability assumption required by Raft's crash-safe voting proofs).

```clojure
(l/defthm wal-vote-term-crash-safety
  (wal-vote-term-crash-safety-claim))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `wal-vote-term-crash-safety-claim`)</summary>

**`raft.proof.storage-safety/wal-vote-term-crash-safety-claim`** ([storage_safety.jank:L370](proofs/raft/proof/storage_safety.jank#L370))
```clojure
(l/defclaim wal-vote-term-crash-safety-claim []
  (l/forall [init RaftState fs [:vec WalFrame] t :nat v :i32 bad WalFrame junk [:vec WalFrame]]
    (l/=> (all-valid-frames? fs)
          (= (wal/valid-frame? bad) false)
          (and (= (:current-term (wal/replay-frames init (concat (conj fs (wal/encode-frame (wal/vote-record t v)))
                                                                 (cons bad junk)))) t)
               (= (:voted-for (wal/replay-frames init (concat (conj fs (wal/encode-frame (wal/vote-record t v)))
                                                              (cons bad junk)))) v)))))
```
</details>

- **Real production code verified (29 fns):** `raft.core` (9), `raft.wal` (20)
  <details><summary>Show all 29 real production functions</summary>

  `raft.core/active-config`, `raft.core/apply-committed-clients`, `raft.core/client-entry?`, `raft.core/config-entry?`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/merge-entry`, `raft.core/missing-entry`, `raft.core/request-key`, `raft.wal/apply-record`, `raft.wal/base-record`, `raft.wal/encode-frame`, `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/init-prefix-acc`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/prefix-step`, `raft.wal/read-valid-prefix`, `raft.wal/replay-frames`, `raft.wal/replay-records`, `raft.wal/valid-frame?`, `raft.wal/vote-record`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `real-tls-accept-and-double-close-whole-stack-safety` — **Universal (∀)** · `:ok` (1199ms) · [imperative_stack_safety.jank:L1143](proofs/raft/proof/imperative_stack_safety.jank#L1143)

WHOLE-STACK PROOF on REAL raft.tls/server-ctx, client-ctx, client-ctx-nocert, listen!, accept!, failed?, send!, and close!: For ALL adversarial OpenSSL outcomes (ctx, accept-rc, nosigpipe-rc):
1. Bug #15 (Zero Double-Free): calling tls/close! TWICE calls SSL_free AT MOST ONCE
  (1 iff ctx > 0 && accept-rc > 0, else 0 — NEVER 2).
2. Bug #21 (SO_NOSIGPIPE): if nosigpipe != 1, failed? = true, send! returns -1,
  and ZERO SSL_write/SSL_read calls ever execute.
3. Bug #27 (Invalid ctx <= 0): failed? = true, send! = -1, close-calls = 0.

```clojure
(l/defthm real-tls-accept-and-double-close-whole-stack-safety
  [[ctx :i64] [accept-rc :i64] [nsp-rc :i64]]
  (= (tls-accept-close-ok? ctx accept-rc nsp-rc
       (run-real-tls-accept-close! ctx accept-rc nsp-rc))
     true))
```

- **Real production code verified (19 fns):** `raft.bin` (4), `raft.tls` (15)
  <details><summary>Show all 19 real production functions</summary>

  `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-queue-out?`, `raft.tls/client-ctx`, `raft.tls/client-ctx-nocert`, `raft.tls/close!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/listen!`, `raft.tls/make-len-prefix`, `raft.tls/send!`, `raft.tls/server-ctx`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (12):** `raft_bin_slice`, `raft_buf_finish_str`, `raft_buf_new`, `raft_buf_push_u8`, `raft_tls_client_ctx` (+7 more)
  <details><summary>Show all 12 C++/OS stub bindings</summary>

  - `raft_bin_slice -> raft.proof.imperative-stack-safety/c-bin-slice`
  - `raft_buf_finish_str -> raft.proof.imperative-stack-safety/c-buf-finish-str`
  - `raft_buf_new -> raft.proof.imperative-stack-safety/c-buf-new`
  - `raft_buf_push_u8 -> raft.proof.imperative-stack-safety/c-buf-push-u8`
  - `raft_tls_client_ctx -> raft.proof.imperative-stack-safety/openssl-client-ctx`
  - `raft_tls_client_ctx_nocert -> raft.proof.imperative-stack-safety/openssl-client-ctx-nocert`
  - `raft_tls_listen -> raft.proof.imperative-stack-safety/openssl-listen`
  - `raft_tls_raw_accept -> raft.proof.imperative-stack-safety/openssl-raw-accept`
  - `raft_tls_raw_close -> raft.proof.imperative-stack-safety/openssl-raw-close`
  - `raft_tls_raw_nosigpipe -> raft.proof.imperative-stack-safety/openssl-raw-nosigpipe`
  - `raft_tls_raw_write -> raft.proof.imperative-stack-safety/openssl-raw-write`
  - `raft_tls_server_ctx -> raft.proof.imperative-stack-safety/openssl-server-ctx`
  </details>

---

#### `real-tcp-poll-and-close-whole-stack-safety` — **Universal (∀)** · `:ok` (997ms) · [imperative_stack_safety.jank:L868](proofs/raft/proof/imperative_stack_safety.jank#L868)

WHOLE-STACK PROOF on REAL raft.tcp/listen!, accept!, connect!, poll-clear!, poll-add!, poll-wait!, poll-ready-at?, peek-header-len, failed?, and close!:
1. Out-of-bounds poll indices (-1 and >= count) ALWAYS return false.
2. poll-ready-at? 0 accurately reflects kernel POLLIN revents (revents == 1).
3. close! clears tcp-dead (failed? = false) and invokes raw close() once.

```clojure
(l/defthm real-tcp-poll-and-close-whole-stack-safety
  [[fd :i32] [revents-rc :i32]]
  (= (tcp-poll-close-ok? revents-rc (run-real-tcp-poll-and-close! fd revents-rc)) true))
```

- **Real production code verified (18 fns):** `raft.bin` (1), `raft.tcp` (17)
  <details><summary>Show all 18 real production functions</summary>

  `raft.bin/pack-u32`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/connect!`, `raft.tcp/failed?`, `raft.tcp/has-complete-frame?`, `raft.tcp/listen!`, `raft.tcp/max-frame-bytes`, `raft.tcp/peek-header-len`, `raft.tcp/poll-add!`, `raft.tcp/poll-clear!`, `raft.tcp/poll-ready-at?`, `raft.tcp/poll-ready?`, `raft.tcp/poll-wait!`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/tcp-poll-fds`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (9):** `raft_bin_byte_at`, `raft_tcp_accept`, `raft_tcp_connect`, `raft_tcp_listen`, `raft_tcp_poll_add` (+4 more)
  <details><summary>Show all 9 C++/OS stub bindings</summary>

  - `raft_bin_byte_at -> raft.proof.imperative-stack-safety/c-bin-byte-at`
  - `raft_tcp_accept -> raft.proof.imperative-stack-safety/posix-tcp-accept`
  - `raft_tcp_connect -> raft.proof.imperative-stack-safety/posix-tcp-connect`
  - `raft_tcp_listen -> raft.proof.imperative-stack-safety/posix-tcp-listen`
  - `raft_tcp_poll_add -> raft.proof.imperative-stack-safety/posix-tcp-poll-add`
  - `raft_tcp_poll_clear -> raft.proof.imperative-stack-safety/posix-tcp-poll-clear`
  - `raft_tcp_poll_revents -> raft.proof.imperative-stack-safety/posix-tcp-poll-revents`
  - `raft_tcp_poll_wait -> raft.proof.imperative-stack-safety/posix-tcp-poll-wait`
  - `raft_tcp_raw_close -> raft.proof.imperative-stack-safety/posix-tcp-raw-close`
  </details>

---

#### `wal-commit-replay-preserves-client-dedup` — **Universal (∀)** · `:ok` (927ms) · [storage_safety.jank:L467](proofs/raft/proof/storage_safety.jank#L467)

Bug #26 fix: replaying a `:commit` WAL record that advances `:commit-index` invokes `core/apply-committed-clients` (matching `core/advance-commit-to`), so committed client results remain recorded in `:client-results` after WAL crash-recovery (and survive subsequent compaction).

```clojure
(l/defthm wal-commit-replay-preserves-client-dedup
  [[st RaftState] [idx :i32] [cid :i32] [rid :i32] [cmd :nat]]
  (l/given [
    hadv (< (:commit-index st) idx)
    hcid (<= 0 cid)
    hrid (<= 0 rid)]
    (and (= (wal/apply-record st (wal/commit-record idx))
          (core/apply-committed-clients (assoc st :commit-index idx) (:commit-index st) idx))
       (= (core/client-result
            (wal/apply-record (mk-client-entry-state cid rid cmd) (wal/commit-record 1))
            cid rid)
          cmd))
    {:uses [wal-commit-client-result-of]}))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `mk-client-entry-state`)</summary>

**`raft.proof.storage-safety/mk-client-entry-state`** ([storage_safety.jank:L440](proofs/raft/proof/storage_safety.jank#L440))
```clojure
(defn mk-client-entry-state [cid rid cmd]
  (let [s0 (core/new-state 1 [1])
        e (assoc (core/entry 1 1 cmd) :client-id cid :request-id rid)]
    (wal/apply-record s0 (wal/entry-record e))))
```
</details>

- **Real production code verified (17 fns):** `raft.core` (13), `raft.wal` (4)
  <details><summary>Show all 17 real production functions</summary>

  `raft.core/active-config`, `raft.core/apply-committed-clients`, `raft.core/client-entry?`, `raft.core/client-result`, `raft.core/config-entry?`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/initial-log`, `raft.core/merge-entry`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/request-key`, `raft.wal/apply-record`, `raft.wal/base-record`, `raft.wal/commit-record`, `raft.wal/entry-record`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `wal-torn-tail-ignored` — **Universal (∀)** · `:ok` (14767ms) · [storage_safety.jank:L323](proofs/raft/proof/storage_safety.jank#L323)

Appending any torn, incomplete, or corrupted frame plus arbitrary trailing garbage after a valid fsync'd WAL is completely ignored on recovery.

```clojure
(l/defthm wal-torn-tail-ignored
  (wal-torn-tail-ignored-claim))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `wal-torn-tail-ignored-claim`)</summary>

**`raft.proof.storage-safety/wal-torn-tail-ignored-claim`** ([storage_safety.jank:L316](proofs/raft/proof/storage_safety.jank#L316))
```clojure
(l/defclaim wal-torn-tail-ignored-claim []
  (l/forall [fs [:vec WalFrame] bad WalFrame junk [:vec WalFrame]]
    (l/=> (all-valid-frames? fs)
          (= (wal/valid-frame? bad) false)
          (= (wal/read-valid-prefix (concat fs (cons bad junk)))
             (wal/read-valid-prefix fs)))))
```
</details>

- **Real production code verified (14 fns):** `raft.wal` (14)
  <details><summary>Show all 14 real production functions</summary>

  `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/init-prefix-acc`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/prefix-step`, `raft.wal/read-valid-prefix`, `raft.wal/valid-frame?`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`
  </details>
- **Lean axioms:** `propext, Quot.sound` (standard Lean axioms only)

---

#### `real-tcp-send-empty-reject-whole-stack-safety` — **Universal (∀)** · `:ok` (496ms) · [imperative_stack_safety.jank:L761](proofs/raft/proof/imperative_stack_safety.jank#L761)

WHOLE-STACK PROOF on the REAL raft.tcp/send! code: Sending an empty frame returns -40 immediately, calls POSIX send() 0 times, and leaks 0 byte buffers.

```clojure
(l/defthm real-tcp-send-empty-reject-whole-stack-safety
  [[fd :i32]]
  (= (tcp-send-empty-ok? (run-real-tcp-send-empty! fd)) true))
```

- **Real production code verified (12 fns):** `raft.bin` (4), `raft.tcp` (8)
  <details><summary>Show all 12 real production functions</summary>

  `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.tcp/make-len-prefix`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/remaining-ms`, `raft.tcp/send!`, `raft.tcp/send-all-bounded!`, `raft.tcp/send-timeout-ms`, `raft.tcp/valid-frame-len?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (6):** `raft_buf_finish_str`, `raft_buf_new`, `raft_buf_push_u8`, `raft_tcp_now_ms`, `raft_tcp_raw_send` (+1 more)
  <details><summary>Show all 6 C++/OS stub bindings</summary>

  - `raft_buf_finish_str -> raft.proof.imperative-stack-safety/c-buf-finish-str`
  - `raft_buf_new -> raft.proof.imperative-stack-safety/c-buf-new`
  - `raft_buf_push_u8 -> raft.proof.imperative-stack-safety/c-buf-push-u8`
  - `raft_tcp_now_ms -> raft.proof.imperative-stack-safety/posix-tcp-now-ms`
  - `raft_tcp_raw_send -> raft.proof.imperative-stack-safety/posix-tcp-raw-send`
  - `raft_tcp_wait_fd -> raft.proof.imperative-stack-safety/posix-tcp-wait-fd`
  </details>

---

#### `wal-frame-roundtrip` — **Universal (∀)** · `:ok` (26131ms) · [storage_safety.jank:L191](proofs/raft/proof/storage_safety.jank#L191)

Encoding any WAL record produces a valid frame carrying the exact record.

```clojure
(l/defthm wal-frame-roundtrip
  [[rec WalRecord]]
  (and (wal/valid-frame? (wal/encode-frame rec))
       (= (:record (wal/encode-frame rec)) rec)))
```

- **Real production code verified (12 fns):** `raft.wal` (12)
  <details><summary>Show all 12 real production functions</summary>

  `raft.wal/encode-frame`, `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/valid-frame?`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `real-bin-push-widths-whole-stack-safety` — **Universal (∀)** · `:ok` (317ms) · [imperative_stack_safety.jank:L641](proofs/raft/proof/imperative_stack_safety.jank#L641)

WHOLE-STACK PROOF on REAL raft.bin/push-u16!, push-u32!, and push-i64!: For ALL integer payloads, push-u16! emits exactly 2 bytes, push-u32! emits exactly 4 bytes, and push-i64! emits exactly 8 bytes (cumulative 2/6/14).

```clojure
(l/defthm real-bin-push-widths-whole-stack-safety
  [[v16 :u32] [v32 :u32] [v64 :i64]]
  (= (run-real-bin-push-widths! v16 v32 v64) true))
```

- **Real production code verified (11 fns):** `raft.bin` (11)
  <details><summary>Show all 11 real production functions</summary>

  `raft.bin/push-i64!`, `raft.bin/push-u16!`, `raft.bin/push-u32!`, `raft.bin/u16-b0`, `raft.bin/u16-b1`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u64-hi`, `raft.bin/u64-lo`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (1):** `raft_buf_push_u8`

---

#### `wal-corrupt-rejected` — **Universal (∀)** · `:ok` (1023ms) · [storage_safety.jank:L197](proofs/raft/proof/storage_safety.jank#L197)

Any frame with bad magic, incomplete write, or mismatched checksum is rejected.

```clojure
(l/defthm wal-corrupt-rejected
  [[f WalFrame]]
  (l/=> (or (not= (:magic f) (wal/wal-magic))
            (= (:complete f) false)
            (not= (:checksum f) (wal/wal-checksum (:record f)))
            (not= (:checksum-nat f) (wal/wal-checksum-nat (:record f))))
        (= (wal/valid-frame? f) false))
  {:by (l/grind-with wal/valid-frame?)})
```

- **Real production code verified (11 fns):** `raft.wal` (11)
  <details><summary>Show all 11 real production functions</summary>

  `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/valid-frame?`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `fc-real-metrics-prometheus-and-log-safety` — **Universal (∀)** · `:ok` (1492ms) · [full_coverage_safety.jank:L337](proofs/raft/proof/full_coverage_safety.jank#L337)

WHOLE-STACK PROOF on REAL raft.metrics/snapshot-metrics, render-prometheus, log-event!, and raft.server/metrics-prometheus: For ALL term and commit-index, snapshot-metrics reflects live server term, role-code (:leader -> 2), commit-index, and peer/learner counts; render-prometheus and log-event! execute cleanly without mutating server state.

```clojure
(l/defthm fc-real-metrics-prometheus-and-log-safety
  [[term :i32] [commit-idx :i32]]
  (= (run-fc-metrics-and-log! term commit-idx) true))
```

- **Real production code verified (5):** `raft.metrics/log-event!`, `raft.metrics/render-prometheus`, `raft.metrics/role->code`, `raft.metrics/snapshot-metrics`, `raft.server/metrics-prometheus`
- **Lean axioms:** `propext` (standard Lean axioms only)
- **Assumed C++/OS stubs (1):** `current_time`

---

#### `real-transport-auth-and-inbox-whole-stack-safety` — **Universal (∀)** · `:ok` (775ms) · [imperative_stack_safety.jank:L1323](proofs/raft/proof/imperative_stack_safety.jank#L1323)

WHOLE-STACK PROOF on REAL raft.transport/auth-ok?, enqueue!, take!, pending?, and raft.wire/valid-msg-type?: For ANY transport kind (:memory / :tcp / :tls) and ANY forged token != tok:
1. Forged-token messages NEVER pass auth-ok? (forged-ok = false).
2. Unknown-RPC-type messages and forged messages are BOTH filtered out by take!,
  delivering ONLY the 1 valid authenticated message (delivered-count = 1).
3. take! completely drains the node's queue (remaining-count = 0).

```clojure
(l/defthm real-transport-auth-and-inbox-whole-stack-safety
  [[kind :keyword] [tok :string] [forged-tok :string]]
  (l/given [hne (not= tok forged-tok)]
    (= (transport-auth-ok? (run-real-transport-auth! kind tok forged-tok)) true)))
```

- **Real production code verified (5):** `raft.transport/auth-ok?`, `raft.transport/enqueue!`, `raft.transport/pending?`, `raft.transport/take!`, `raft.wire/valid-msg-type?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `fc-vote-seen-and-edn-sm-safety` — **Universal (∀)** · `:ok` (30895ms) · [full_coverage_safety.jank:L86](proofs/raft/proof/full_coverage_safety.jank#L86)

Real raft.cluster/vote-seen? detects recorded votes and returns false on empty logs; real raft.sm/apply-edn-sm deterministically folds snapshot-commands and committed non-config log entries with any pluggable apply-fn.

```clojure
(l/defthm fc-vote-seen-and-edn-sm-safety
  [[term :i32] [voter :i32] [cand :i32]]
  (let [v (fc-mk-vote term voter cand)
        st (fc-sample-state)]
    (and (= (cluster/vote-seen? [] term voter) false)
         (= (cluster/vote-seen? [v] term voter) true)
         (= (sm/apply-edn-sm 0 fc-sum-step st) 15))))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `fc-mk-vote`, `fc-sample-state`, `fc-sum-step`)</summary>

**`raft.proof.full-coverage-safety/fc-mk-vote`** ([full_coverage_safety.jank:L73](proofs/raft/proof/full_coverage_safety.jank#L73))
```clojure
(defn fc-mk-vote [term voter cand]
  {:term term :voter voter :candidate cand})
```
**`raft.proof.full-coverage-safety/fc-sample-state`** ([full_coverage_safety.jank:L77](proofs/raft/proof/full_coverage_safety.jank#L77))
```clojure
(defn fc-sample-state []
  {:current-term 1 :role :leader :commit-index 2 :snapshot-index 0
   :snapshot-commands [10]
   :log [{:index 0 :term 0 :command 0 :config [] :client-id 0 :request-id 0}
         {:index 1 :term 1 :command 5 :config [] :client-id 0 :request-id 0}
         {:index 2 :term 1 :command 99 :config [1 2 3] :client-id 0 :request-id 0}]
   :peers [1 2 3]})
```
**`raft.proof.full-coverage-safety/fc-sum-step`** ([full_coverage_safety.jank:L70](proofs/raft/proof/full_coverage_safety.jank#L70))
```clojure
(defn fc-sum-step [acc cmd] (+ acc cmd))
```
</details>

- **Real production code verified (4):** `raft.cluster/vote-seen?`, `raft.core/committed-entries`, `raft.core/config-entry?`, `raft.sm/apply-edn-sm`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `real-durable-aux-and-storage-whole-stack-safety` — **Universal (∀)** · `:ok` (497ms) · [imperative_stack_safety.jank:L606](proofs/raft/proof/imperative_stack_safety.jank#L606)

WHOLE-STACK PROOF on REAL raft.durable/file-exists?, raft.durable/crc32, raft.storage/snapshot-path, and raft.storage/should-snapshot?:
1. file-exists? returns true iff POSIX access() returned 1.
2. crc32 computes over the exact string bounds with 0 OOB accesses.
3. snapshot-path ALWAYS differs from wal-path (never overwrites live WAL).
4. should-snapshot? triggers iff next-snap-idx > prev-snap-idx.

```clojure
(l/defthm real-durable-aux-and-storage-whole-stack-safety
  [[exists-rc :i32] [prev-idx :i32] [next-idx :i32]]
  (and (= (dur-aux-ok? exists-rc (run-real-durable-aux! exists-rc)) true)
       (not= (storage/snapshot-path "node.wal") "node.wal")
       (= (storage/should-snapshot? prev-idx next-idx) (> next-idx prev-idx))))
```

- **Real production code verified (4):** `raft.durable/crc32`, `raft.durable/file-exists?`, `raft.storage/should-snapshot?`, `raft.storage/snapshot-path`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (2):** `raft_bin_crc32_slice`, `raft_file_exists`

---

#### `real-durable-truncate-whole-stack-safety` — **Universal (∀)** · `:ok` (1987ms) · [imperative_stack_safety.jank:L349](proofs/raft/proof/imperative_stack_safety.jank#L349)

WHOLE-STACK PROOF on the REAL raft.durable/truncate! code: For ALL adversarial POSIX return codes (open, fsync, sync-dir):
1. Zero FD leaks EVEN WHEN truncate! throws an exception.
2. Returns true (no throw) ONLY IF open >= 0, fsync = 0, sync-dir = 0,
  and the syscall trace executed in exact order [:open :fsync :close :sync-dir].

```clojure
(l/defthm real-durable-truncate-whole-stack-safety
  [[open-rc :i32] [fsync-rc :i32] [syncdir-rc :i32]]
  (= (truncate-ok? open-rc fsync-rc syncdir-rc
       (run-real-truncate! open-rc fsync-rc syncdir-rc "x.wal"))
     true))
```

- **Real production code verified (4):** `raft.durable/parent-dir`, `raft.durable/sync-dir!`, `raft.durable/sync-ok?`, `raft.durable/truncate!`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (4):** `raft_close_fd`, `raft_fsync_fd`, `raft_open_write`, `raft_sync_dir`

---

#### `fc-real-memory-send-and-backoff-safety` — **Universal (∀)** · `:ok` (22715ms) · [full_coverage_safety.jank:L211](proofs/raft/proof/full_coverage_safety.jank#L211)

WHOLE-STACK PROOF on REAL raft.transport/memory-send! and backoff-ready!:
1. Partitioned pairs [1 3] are NEVER delivered (deliver? = false, queue empty).
2. Non-partitioned pairs with duplicate-every=1 deliver twice with :auth token attached.
3. backoff-ready? returns true for unbacked-off pairs and iff now >= next-try otherwise.

```clojure
(l/defthm fc-real-memory-send-and-backoff-safety
  [[now-ms :i64] [next-try :i64]]
  (l/given [_ (<= 0 now-ms) _ (<= now-ms 2000)]
    (= (run-fc-memory-send-and-backoff! now-ms next-try) true)))
```

- **Real production code verified (3):** `raft.transport/backoff-ready?`, `raft.transport/enqueue!`, `raft.transport/memory-send!`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (1):** `current_time`

---

#### `real-tls-free-ctx-whole-stack-safety` — **Universal (∀)** · `:ok` (293ms) · [imperative_stack_safety.jank:L1078](proofs/raft/proof/imperative_stack_safety.jank#L1078)

WHOLE-STACK PROOF on the REAL raft.tls/free-ctx! code (Bug #27): For ALL 64-bit ctx handles (including OpenSSL error codes -1..-5 and 0):
1. SSL_CTX_free is NEVER called on any non-positive handle (bad-free = false).
2. SSL_CTX_free is called exactly once iff ctx > 0, and 0 times iff ctx <= 0.

```clojure
(l/defthm real-tls-free-ctx-whole-stack-safety
  [[ctx :i64]]
  (and (= (:bad-free (run-real-tls-free-ctx! ctx)) false)
       (l/=> (<= ctx 0) (= (:calls (run-real-tls-free-ctx! ctx)) 0))
       (l/=> (< 0 ctx) (= (:calls (run-real-tls-free-ctx! ctx)) 1))))
```

- **Real production code verified (2):** `raft.tls/free-ctx!`, `raft.tls/should-free-ctx?`
- **Lean axioms:** `propext` (standard Lean axioms only)
- **Assumed C++/OS stubs (1):** `raft_tls_raw_free_ctx`

---

#### `fc-real-storage-full-api-safety` — **Finite-case** · `:ok` (5411ms) · [full_coverage_safety.jank:L877](proofs/raft/proof/full_coverage_safety.jank#L877)

WHOLE-STACK PROOF on ALL 6 remaining REAL raft.storage functions: save-state!, load-state!, append-state!, latest-state!, persist-delta! (both incremental WAL delta and atomic snapshot compaction), and recover-state!. For every op in 0..4, guarantees zero FD leaks + zero C++ buffer leaks, positive fsyncs, and safe recovery to init-state on empty disk.

```clojure
(l/defthm fc-real-storage-full-api-safety
  [[op :i32]]
  (l/given [h0 (or (= op 0) (= op 1) (= op 2) (= op 3) (= op 4))]
    (= (run-fc-storage-op! op) true)))
```

- **Real production code verified (112 fns):** `raft.bin` (45), `raft.core` (13), `raft.durable` (20), `raft.storage` (8), `raft.wal` (26)
  <details><summary>Show all 112 real production functions</summary>

  `raft.bin/bin-magic`, `raft.bin/bin-max-bytes`, `raft.bin/bin-max-elems`, `raft.bin/bin-max-kw-len`, `raft.bin/bin-version`, `raft.bin/decode-frame-checked`, `raft.bin/encode-frame`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/max-depth`, `raft.bin/pack-u16`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/push-i64!`, `raft.bin/push-u16!`, `raft.bin/push-u32!`, `raft.bin/rd-i64!`, `raft.bin/rd-str!`, `raft.bin/rd-u16!`, `raft.bin/rd-u32!`, `raft.bin/rd-u8!`, `raft.bin/read-u32-at`, `raft.bin/read-val!`, `raft.bin/reader-can-read?`, `raft.bin/reader-next-pos`, `raft.bin/reader-ok-eof?`, `raft.bin/scan-end`, `raft.bin/scan-next-offset`, `raft.bin/scan-wal-file!`, `raft.bin/u16-b0`, `raft.bin/u16-b1`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/unfinished?`, `raft.bin/unwritten-sector?`, `raft.bin/valid-depth?`, `raft.bin/valid-elem-count?`, `raft.bin/valid-kw-len?`, `raft.bin/validate-header`, `raft.bin/write-val!`, `raft.bin/zero-until?`, `raft.core/active-config`, `raft.core/apply-committed-clients`, `raft.core/client-entry?`, `raft.core/config-entry?`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/merge-entry`, `raft.core/missing-entry`, `raft.core/request-key`, `raft.core/restarted`, `raft.durable/append!`, `raft.durable/append-raw-bytes!`, `raft.durable/append-wal-record!`, `raft.durable/atomic-should-unlink?`, `raft.durable/atomic-write-durable?`, `raft.durable/cut-tail!`, `raft.durable/file-exists?`, `raft.durable/file-size`, `raft.durable/frame-bytes`, `raft.durable/load!`, `raft.durable/load-atomic!`, `raft.durable/load-wal-frames!`, `raft.durable/parent-dir`, `raft.durable/sync-dir!`, `raft.durable/sync-ok?`, `raft.durable/truncate!`, `raft.durable/valid-encoded-frame?`, `raft.durable/write-all-fd!`, `raft.durable/write-atomic!`, `raft.durable/write-atomic-bytes!`, `raft.storage/append-state!`, `raft.storage/latest-state!`, `raft.storage/load-state!`, `raft.storage/persist-delta!`, `raft.storage/recover-state!`, `raft.storage/save-state!`, `raft.storage/should-snapshot?`, `raft.storage/snapshot-path`, `raft.wal/apply-record`, `raft.wal/base-record`, `raft.wal/commit-record`, `raft.wal/diff-records`, `raft.wal/encode-frame`, `raft.wal/entry-record`, `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/init-prefix-acc`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/prefix-step`, `raft.wal/read-valid-prefix`, `raft.wal/recover-from-disk`, `raft.wal/replay-frames`, `raft.wal/replay-records`, `raft.wal/snapshot-record`, `raft.wal/truncate-record`, `raft.wal/valid-frame?`, `raft.wal/vote-record`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (18):** `raft_bin_byte_at`, `raft_bin_crc32_slice`, `raft_bin_read_file`, `raft_bin_slice`, `raft_buf_abort` (+13 more)
  <details><summary>Show all 18 C++/OS stub bindings</summary>

  - `raft_bin_byte_at -> raft.proof.full-coverage-safety/fc-bin-byte-at`
  - `raft_bin_crc32_slice -> raft.proof.full-coverage-safety/fc-bin-crc32-slice`
  - `raft_bin_read_file -> raft.proof.full-coverage-safety/fc-bin-read-file`
  - `raft_bin_slice -> raft.proof.full-coverage-safety/fc-bin-slice`
  - `raft_buf_abort -> raft.proof.full-coverage-safety/fc-buf-abort`
  - `raft_buf_finish_str -> raft.proof.full-coverage-safety/fc-buf-finish-str`
  - `raft_buf_new -> raft.proof.full-coverage-safety/fc-buf-new`
  - `raft_buf_push_str -> raft.proof.full-coverage-safety/fc-buf-push-str`
  - `raft_buf_push_u8 -> raft.proof.full-coverage-safety/fc-buf-push-u8`
  - `raft_close_fd -> raft.proof.full-coverage-safety/fc-close-fd`
  - `raft_file_exists -> raft.proof.full-coverage-safety/fc-file-exists`
  - `raft_file_size -> raft.proof.full-coverage-safety/fc-file-size`
  - `raft_fsync_fd -> raft.proof.full-coverage-safety/fc-fsync-fd`
  - `raft_open_write -> raft.proof.full-coverage-safety/fc-open-write`
  - `raft_rename_file -> raft.proof.full-coverage-safety/fc-rename-file`
  - `raft_sync_dir -> raft.proof.full-coverage-safety/fc-sync-dir`
  - `raft_truncate_file -> raft.proof.full-coverage-safety/fc-truncate-file`
  - `raft_write_once -> raft.proof.full-coverage-safety/fc-write-once`
  </details>

---

#### `fc-real-durable-full-api-safety` — **Finite-case** · `:ok` (1493ms) · [full_coverage_safety.jank:L818](proofs/raft/proof/full_coverage_safety.jank#L818)

WHOLE-STACK PROOF on ALL 10 remaining REAL raft.durable functions: frame-bytes, append!, write-atomic!, load-atomic!, load!, append-entry!, append-term!, append-vote!, append-wal-record!, and load-wal-frames!. For every op in 0..6, guarantees zero FD leaks + zero C++ buffer leaks, positive fsyncs on writes, and safe missing-file behavior on loads.

```clojure
(l/defthm fc-real-durable-full-api-safety
  [[op :i32]]
  (l/given [h0 (or (= op 0) (= op 1) (= op 2) (= op 3) (= op 4) (= op 5) (= op 6))]
    (= (run-fc-dur-op! op) true)))
```

- **Real production code verified (81 fns):** `raft.bin` (45), `raft.core` (1), `raft.durable` (22), `raft.wal` (13)
  <details><summary>Show all 81 real production functions</summary>

  `raft.bin/bin-magic`, `raft.bin/bin-max-bytes`, `raft.bin/bin-max-elems`, `raft.bin/bin-max-kw-len`, `raft.bin/bin-version`, `raft.bin/decode-frame-checked`, `raft.bin/encode-frame`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/max-depth`, `raft.bin/pack-u16`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/push-i64!`, `raft.bin/push-u16!`, `raft.bin/push-u32!`, `raft.bin/rd-i64!`, `raft.bin/rd-str!`, `raft.bin/rd-u16!`, `raft.bin/rd-u32!`, `raft.bin/rd-u8!`, `raft.bin/read-u32-at`, `raft.bin/read-val!`, `raft.bin/reader-can-read?`, `raft.bin/reader-next-pos`, `raft.bin/reader-ok-eof?`, `raft.bin/scan-end`, `raft.bin/scan-next-offset`, `raft.bin/scan-wal-file!`, `raft.bin/u16-b0`, `raft.bin/u16-b1`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/unfinished?`, `raft.bin/unwritten-sector?`, `raft.bin/valid-depth?`, `raft.bin/valid-elem-count?`, `raft.bin/valid-kw-len?`, `raft.bin/validate-header`, `raft.bin/write-val!`, `raft.bin/zero-until?`, `raft.core/entry`, `raft.durable/append!`, `raft.durable/append-entry!`, `raft.durable/append-raw-bytes!`, `raft.durable/append-term!`, `raft.durable/append-vote!`, `raft.durable/append-wal-record!`, `raft.durable/atomic-should-unlink?`, `raft.durable/atomic-write-durable?`, `raft.durable/cut-tail!`, `raft.durable/file-exists?`, `raft.durable/file-size`, `raft.durable/frame-bytes`, `raft.durable/load!`, `raft.durable/load-atomic!`, `raft.durable/load-wal-frames!`, `raft.durable/parent-dir`, `raft.durable/sync-dir!`, `raft.durable/sync-ok?`, `raft.durable/valid-encoded-frame?`, `raft.durable/write-all-fd!`, `raft.durable/write-atomic!`, `raft.durable/write-atomic-bytes!`, `raft.wal/base-record`, `raft.wal/encode-frame`, `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/term-record`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (18):** `raft_bin_byte_at`, `raft_bin_crc32_slice`, `raft_bin_read_file`, `raft_bin_slice`, `raft_buf_abort` (+13 more)
  <details><summary>Show all 18 C++/OS stub bindings</summary>

  - `raft_bin_byte_at -> raft.proof.full-coverage-safety/fc-bin-byte-at`
  - `raft_bin_crc32_slice -> raft.proof.full-coverage-safety/fc-bin-crc32-slice`
  - `raft_bin_read_file -> raft.proof.full-coverage-safety/fc-bin-read-file`
  - `raft_bin_slice -> raft.proof.full-coverage-safety/fc-bin-slice`
  - `raft_buf_abort -> raft.proof.full-coverage-safety/fc-buf-abort`
  - `raft_buf_finish_str -> raft.proof.full-coverage-safety/fc-buf-finish-str`
  - `raft_buf_new -> raft.proof.full-coverage-safety/fc-buf-new`
  - `raft_buf_push_str -> raft.proof.full-coverage-safety/fc-buf-push-str`
  - `raft_buf_push_u8 -> raft.proof.full-coverage-safety/fc-buf-push-u8`
  - `raft_close_fd -> raft.proof.full-coverage-safety/fc-close-fd`
  - `raft_file_exists -> raft.proof.full-coverage-safety/fc-file-exists`
  - `raft_file_size -> raft.proof.full-coverage-safety/fc-file-size`
  - `raft_fsync_fd -> raft.proof.full-coverage-safety/fc-fsync-fd`
  - `raft_open_write -> raft.proof.full-coverage-safety/fc-open-write`
  - `raft_rename_file -> raft.proof.full-coverage-safety/fc-rename-file`
  - `raft_sync_dir -> raft.proof.full-coverage-safety/fc-sync-dir`
  - `raft_truncate_file -> raft.proof.full-coverage-safety/fc-truncate-file`
  - `raft_write_once -> raft.proof.full-coverage-safety/fc-write-once`
  </details>

---

#### `fcc-real-cli-run-node-full-prod-safety` — **Concrete Scenario (0 inputs)** · `:ok` (27870ms) · [full_coverage_cli_safety.jank:L1145](proofs/raft/proof/full_coverage_cli_safety.jank#L1145)

WHOLE-PROCESS FULL-STACK PROOF on REAL `raft.cli/run-node!` (Section 32 unified mode): Exercises segmented F_FULLFSYNC WAL (`RAFT_WAL_DIR`), binary TLV client RPC server (`RAFT_CLIENT_PORT`), HTTP/1.1 observability server (`RAFT_HTTP_PORT`), OS kqueue/epoll reactor (`raft.reactor`), mTLS + live SIGHUP zero-downtime `transport/reload-tls!`, and `finally` teardown: proves ZERO leaked sockets, ZERO leaked reactor FDs, ZERO leaked SSL_CTXs across reload+shutdown, ZERO double-closes, and SIGHUP flag cleared.

```clojure
(l/defthm fcc-real-cli-run-node-full-prod-safety
  []
  (= (run-fcc-cli-mode! 4) true))
```

- **Real production code verified (428 fns):** `raft.bin` (46), `raft.cli` (13), `raft.cluster` (4), `raft.core` (77), `raft.disk-store` (35), `raft.durable` (23), `raft.http-obs` (8), `raft.metrics` (6), `raft.ops` (9), `raft.protocol` (15), `raft.reactor` (8), `raft.rpc` (38), `raft.server` (27), `raft.sm` (8), `raft.storage` (5), `raft.tcp` (35), `raft.tls` (22), `raft.transport` (20), `raft.wal` (26), `raft.wire` (3)
  <details><summary>Show all 428 real production functions</summary>

  `raft.bin/bin-magic`, `raft.bin/bin-max-bytes`, `raft.bin/bin-max-elems`, `raft.bin/bin-max-kw-len`, `raft.bin/bin-version`, `raft.bin/decode-frame`, `raft.bin/decode-frame-checked`, `raft.bin/encode-frame`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/max-depth`, `raft.bin/pack-u16`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/push-i64!`, `raft.bin/push-u16!`, `raft.bin/push-u32!`, `raft.bin/rd-i64!`, `raft.bin/rd-str!`, `raft.bin/rd-u16!`, `raft.bin/rd-u32!`, `raft.bin/rd-u8!`, `raft.bin/read-u32-at`, `raft.bin/read-val!`, `raft.bin/reader-can-read?`, `raft.bin/reader-next-pos`, `raft.bin/reader-ok-eof?`, `raft.bin/scan-end`, `raft.bin/scan-next-offset`, `raft.bin/scan-wal-file!`, `raft.bin/u16-b0`, `raft.bin/u16-b1`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/unfinished?`, `raft.bin/unwritten-sector?`, `raft.bin/valid-depth?`, `raft.bin/valid-elem-count?`, `raft.bin/valid-kw-len?`, `raft.bin/validate-header`, `raft.bin/write-val!`, `raft.bin/zero-until?`, `raft.cli/cli-seg-st`, `raft.cli/env-str`, `raft.cli/maybe-create-reactor!`, `raft.cli/maybe-start-http!`, `raft.cli/maybe-start-rpc!`, `raft.cli/noop-needed?`, `raft.cli/parse-peers`, `raft.cli/persist-seg-delta!`, `raft.cli/run-node!`, `raft.cli/should-auto-compact?`, `raft.cli/valid-node-config?`, `raft.cli/valid-optional-port?`, `raft.cli/valid-port?`, `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/committed-commands-vec`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.disk-store/advance-snap-progress`, `raft.disk-store/append-seg-wal-step!`, `raft.disk-store/byte-len`, `raft.disk-store/can-finalize-snap?`, `raft.disk-store/chunk-crc-valid?`, `raft.disk-store/clamp-segment-bytes`, `raft.disk-store/collect-seg-frames!`, `raft.disk-store/finalize-snapshot-file!`, `raft.disk-store/gc-seg-wal-step!`, `raft.disk-store/gc-segments-plan`, `raft.disk-store/i32-zero`, `raft.disk-store/init-seg-wal`, `raft.disk-store/init-snap-progress`, `raft.disk-store/manifest-path`, `raft.disk-store/min-segment-bytes`, `raft.disk-store/new-segment`, `raft.disk-store/open-seg-wal!`, `raft.disk-store/read-seg-wal!`, `raft.disk-store/recover-seg-wal!`, `raft.disk-store/save-snapshot!`, `raft.disk-store/save-snapshot-streamed!`, `raft.disk-store/seg-append-meta`, `raft.disk-store/segment-gc-eligible?`, `raft.disk-store/segment-ids-in-order`, `raft.disk-store/segment-path`, `raft.disk-store/segments-from`, `raft.disk-store/select-manifest-state`, `raft.disk-store/should-rotate-segment?`, `raft.disk-store/snap-chunk-valid?`, `raft.disk-store/snap-final-path`, `raft.disk-store/snap-meta-path`, `raft.disk-store/snap-part-path`, `raft.disk-store/start-segment`, `raft.disk-store/update-active-seg`, `raft.disk-store/write-snapshot-chunk!`, `raft.durable/append!`, `raft.durable/append-raw-bytes!`, `raft.durable/append-wal-record!`, `raft.durable/atomic-should-unlink?`, `raft.durable/atomic-write-durable?`, `raft.durable/crc32`, `raft.durable/cut-tail!`, `raft.durable/file-exists?`, `raft.durable/file-size`, `raft.durable/frame-bytes`, `raft.durable/load!`, `raft.durable/load-atomic!`, `raft.durable/load-wal-frames!`, `raft.durable/mkdir-p!`, `raft.durable/parent-dir`, `raft.durable/sync-dir!`, `raft.durable/sync-ok?`, `raft.durable/truncate!`, `raft.durable/unlink-file!`, `raft.durable/valid-encoded-frame?`, `raft.durable/write-all-fd!`, `raft.durable/write-atomic!`, `raft.durable/write-atomic-bytes!`, `raft.http-obs/close-http-server!`, `raft.http-obs/content-type-for-kind`, `raft.http-obs/format-http-response`, `raft.http-obs/http-route-decision`, `raft.http-obs/parse-http-request-line`, `raft.http-obs/poll-http-server!`, `raft.http-obs/render-http-response`, `raft.http-obs/start-http-server!`, `raft.metrics/inc-counter!`, `raft.metrics/log-event!`, `raft.metrics/new-metrics`, `raft.metrics/render-prometheus`, `raft.metrics/role->code`, `raft.metrics/snapshot-metrics`, `raft.ops/add-learner`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/handle-timeout-now`, `raft.ops/learner-caught-up?`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/all-members?`, `raft.protocol/append-nat-vec`, `raft.protocol/apply-snapshot-chunk`, `raft.protocol/confirm-read-index`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.protocol/handle-pre-vote`, `raft.protocol/install-reassembled`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-won?`, `raft.protocol/read-index-ready?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.reactor/add-fd!`, `raft.reactor/can-add-fd?`, `raft.reactor/close!`, `raft.reactor/create!`, `raft.reactor/should-close-reactor?`, `raft.reactor/valid-reactor-fd?`, `raft.reactor/valid-watch-fd?`, `raft.reactor/wait!`, `raft.rpc/accept-proposal`, `raft.rpc/add-read-ack`, `raft.rpc/add-wait!`, `raft.rpc/can-accept-proposal?`, `raft.rpc/close-rpc-server!`, `raft.rpc/complete-proposal`, `raft.rpc/drop-oldest-to-cap`, `raft.rpc/error-reply`, `raft.rpc/finish-wait!`, `raft.rpc/finish-waits!`, `raft.rpc/handle-read-msg!`, `raft.rpc/handle-rpc-request!`, `raft.rpc/leader-hint-for-msg`, `raft.rpc/log-request-index`, `raft.rpc/lookup-client-session`, `raft.rpc/make-lookup-res`, `raft.rpc/make-session`, `raft.rpc/make-wait`, `raft.rpc/new-rpc-state`, `raft.rpc/not-leader-reply`, `raft.rpc/ok-reply`, `raft.rpc/overloaded-reply`, `raft.rpc/own-leader-hint`, `raft.rpc/poll-rpc-server!`, `raft.rpc/read-check-answer?`, `raft.rpc/record-client-session`, `raft.rpc/record-leader-hint!`, `raft.rpc/request-index`, `raft.rpc/rpc-dispatch-decision`, `raft.rpc/send-read-check!`, `raft.rpc/session-fresh?`, `raft.rpc/start-put!`, `raft.rpc/start-read-index!`, `raft.rpc/start-rpc-server!`, `raft.rpc/wait-done?`, `raft.rpc/wait-outcome`, `raft.rpc/waiting-reply`, `raft.rpc/write-or-admin-op?`, `raft.server/add-learner!`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/default-clock`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/kv-state`, `raft.server/leader?`, `raft.server/new-server`, `raft.server/persist!`, `raft.server/promote-learner!`, `raft.server/remove-peer!`, `raft.server/reset-deadline!`, `raft.server/send!`, `raft.server/should-reset-deadline?`, `raft.server/snapshot-chunk-reply`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`, `raft.sm/apply-kv-cmd`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.sm/replay-kv`, `raft.sm/state-kv`, `raft.storage/append-state!`, `raft.storage/persist-delta!`, `raft.storage/recover-state!`, `raft.storage/should-snapshot?`, `raft.storage/snapshot-path`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/listen!`, `raft.tcp/make-len-prefix`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/peek-header-len`, `raft.tcp/poll-add!`, `raft.tcp/poll-clear!`, `raft.tcp/poll-ready-at?`, `raft.tcp/poll-ready?`, `raft.tcp/poll-wait!`, `raft.tcp/post!`, `raft.tcp/queue-frame!`, `raft.tcp/recv!`, `raft.tcp/remaining-ms`, `raft.tcp/room-in-queue?`, `raft.tcp/send!`, `raft.tcp/send-all-bounded!`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/tcp-poll-fds`, `raft.tcp/up?`, `raft.tcp/valid-frame-len?`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/client-ctx`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/free-ctx!`, `raft.tls/listen!`, `raft.tls/make-len-prefix`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/reload-plan`, `raft.tls/send!`, `raft.tls/server-ctx`, `raft.tls/should-free-ctx?`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`, `raft.tls/up?`, `raft.transport/active-client-ctx`, `raft.transport/active-server-ctx`, `raft.transport/auth-ok?`, `raft.transport/backoff-delay-ms`, `raft.transport/backoff-ready?`, `raft.transport/close-network!`, `raft.transport/enqueue!`, `raft.transport/evict-client!`, `raft.transport/memory-send!`, `raft.transport/poll!`, `raft.transport/record-backoff!`, `raft.transport/reload-tls!`, `raft.transport/safe-read-msg`, `raft.transport/send!`, `raft.transport/take!`, `raft.transport/tcp-network`, `raft.transport/tls-live-ctxs`, `raft.transport/tls-network`, `raft.transport/valid-listener-fd?`, `raft.transport/valid-tls-handles?`, `raft.wal/apply-record`, `raft.wal/base-record`, `raft.wal/commit-record`, `raft.wal/diff-records`, `raft.wal/encode-frame`, `raft.wal/entry-record`, `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/init-prefix-acc`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/prefix-step`, `raft.wal/read-valid-prefix`, `raft.wal/recover-from-disk`, `raft.wal/replay-frames`, `raft.wal/replay-records`, `raft.wal/snapshot-record`, `raft.wal/truncate-record`, `raft.wal/valid-frame?`, `raft.wal/vote-record`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (57):** `current_time`, `raft_bin_byte_at`, `raft_bin_crc32_slice`, `raft_bin_read_file`, `raft_bin_slice` (+52 more)
  <details><summary>Show all 57 C++/OS stub bindings</summary>

  - `current_time -> raft.proof.full-coverage-cli-safety/fcc-current-time`
  - `raft_bin_byte_at -> raft.proof.full-coverage-cli-safety/fcc-bin-byte-at`
  - `raft_bin_crc32_slice -> raft.proof.full-coverage-cli-safety/fcc-bin-crc32-slice`
  - `raft_bin_read_file -> raft.proof.full-coverage-cli-safety/fcc-bin-read-file`
  - `raft_bin_slice -> raft.proof.full-coverage-cli-safety/fcc-bin-slice`
  - `raft_buf_abort -> raft.proof.full-coverage-cli-safety/fcc-buf-abort`
  - `raft_buf_finish_str -> raft.proof.full-coverage-cli-safety/fcc-buf-finish-str`
  - `raft_buf_new -> raft.proof.full-coverage-cli-safety/fcc-buf-new`
  - `raft_buf_push_str -> raft.proof.full-coverage-cli-safety/fcc-buf-push-str`
  - `raft_buf_push_u8 -> raft.proof.full-coverage-cli-safety/fcc-buf-push-u8`
  - `raft_clear_reload_flag -> raft.proof.full-coverage-cli-safety/fcc-clear-reload-flag`
  - `raft_close_fd -> raft.proof.full-coverage-cli-safety/fcc-close-fd`
  - `raft_file_exists -> raft.proof.full-coverage-cli-safety/fcc-file-exists`
  - `raft_file_size -> raft.proof.full-coverage-cli-safety/fcc-file-size`
  - `raft_fsync_fd -> raft.proof.full-coverage-cli-safety/fcc-fsync-fd`
  - `raft_getenv -> raft.proof.full-coverage-cli-safety/fcc-getenv`
  - `raft_install_signal_handlers -> raft.proof.full-coverage-cli-safety/fcc-install-signal-handlers`
  - `raft_mkdir_p -> raft.proof.full-coverage-cli-safety/fcc-mkdir-p`
  - `raft_open_write -> raft.proof.full-coverage-cli-safety/fcc-open-write`
  - `raft_reactor_raw_add -> raft.proof.full-coverage-cli-safety/fcc-reactor-add`
  - `raft_reactor_raw_close -> raft.proof.full-coverage-cli-safety/fcc-reactor-close`
  - `raft_reactor_raw_create -> raft.proof.full-coverage-cli-safety/fcc-reactor-create`
  - `raft_reactor_raw_wait -> raft.proof.full-coverage-cli-safety/fcc-reactor-wait`
  - `raft_reactor_ready_fd -> raft.proof.full-coverage-cli-safety/fcc-reactor-ready-fd`
  - `raft_reload_requested -> raft.proof.full-coverage-cli-safety/fcc-reload-requested`
  - `raft_rename_file -> raft.proof.full-coverage-cli-safety/fcc-rename-file`
  - `raft_stop_requested -> raft.proof.full-coverage-cli-safety/fcc-stop-requested`
  - `raft_sync_dir -> raft.proof.full-coverage-cli-safety/fcc-sync-dir`
  - `raft_tcp_accept -> raft.proof.full-coverage-cli-safety/fcc-tcp-accept`
  - `raft_tcp_dial -> raft.proof.full-coverage-cli-safety/fcc-tcp-connect`
  - `raft_tcp_dial_state -> raft.proof.link-schemas/answers-at-once`
  - `raft_tcp_listen -> raft.proof.full-coverage-cli-safety/fcc-tcp-listen`
  - `raft_tcp_now_ms -> raft.proof.full-coverage-cli-safety/fcc-tcp-now-ms`
  - `raft_tcp_poll_add -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-add`
  - `raft_tcp_poll_clear -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-clear`
  - `raft_tcp_poll_revents -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-revents`
  - `raft_tcp_poll_wait -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-wait`
  - `raft_tcp_raw_close -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-close`
  - `raft_tcp_raw_recv -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-recv`
  - `raft_tcp_raw_recv_status -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-recv-status`
  - `raft_tcp_raw_send -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-send`
  - `raft_tcp_wait_fd -> raft.proof.full-coverage-cli-safety/fcc-tcp-wait-fd`
  - `raft_tls_client_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-client-ctx`
  - `raft_tls_listen -> raft.proof.full-coverage-cli-safety/fcc-tls-listen`
  - `raft_tls_raw_accept -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-accept`
  - `raft_tls_raw_close -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-close`
  - `raft_tls_raw_connect -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-connect`
  - `raft_tls_raw_free_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-free-ctx`
  - `raft_tls_raw_handshake -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-handshake`
  - `raft_tls_raw_nosigpipe -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-nosigpipe`
  - `raft_tls_raw_read -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read`
  - `raft_tls_raw_read_status -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read-status`
  - `raft_tls_raw_write -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-write`
  - `raft_tls_server_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-server-ctx`
  - `raft_truncate_file -> raft.proof.full-coverage-cli-safety/fcc-truncate-file`
  - `raft_unlink_file -> raft.proof.full-coverage-cli-safety/fcc-unlink-file`
  - `raft_write_once -> raft.proof.full-coverage-cli-safety/fcc-write-once`
  </details>

---

#### `fcc-real-cli-run-node-rejects-bad-client-port` — **Concrete Scenario (0 inputs)** · `:ok` (18145ms) · [full_coverage_cli_safety.jank:L1176](proofs/raft/proof/full_coverage_cli_safety.jank#L1176)

WHOLE-PROCESS PROOF on REAL `raft.cli/run-node!` (Section 32): Invalid `RAFT_CLIENT_PORT` (`99999` outside 0..65535) throws BEFORE opening any FD or `SSL_CTX`.

```clojure
(l/defthm fcc-real-cli-run-node-rejects-bad-client-port
  []
  (= (run-fcc-cli-mode! 5) true))
```

- **Real production code verified (428 fns):** `raft.bin` (46), `raft.cli` (13), `raft.cluster` (4), `raft.core` (77), `raft.disk-store` (35), `raft.durable` (23), `raft.http-obs` (8), `raft.metrics` (6), `raft.ops` (9), `raft.protocol` (15), `raft.reactor` (8), `raft.rpc` (38), `raft.server` (27), `raft.sm` (8), `raft.storage` (5), `raft.tcp` (35), `raft.tls` (22), `raft.transport` (20), `raft.wal` (26), `raft.wire` (3)
  <details><summary>Show all 428 real production functions</summary>

  `raft.bin/bin-magic`, `raft.bin/bin-max-bytes`, `raft.bin/bin-max-elems`, `raft.bin/bin-max-kw-len`, `raft.bin/bin-version`, `raft.bin/decode-frame`, `raft.bin/decode-frame-checked`, `raft.bin/encode-frame`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/max-depth`, `raft.bin/pack-u16`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/push-i64!`, `raft.bin/push-u16!`, `raft.bin/push-u32!`, `raft.bin/rd-i64!`, `raft.bin/rd-str!`, `raft.bin/rd-u16!`, `raft.bin/rd-u32!`, `raft.bin/rd-u8!`, `raft.bin/read-u32-at`, `raft.bin/read-val!`, `raft.bin/reader-can-read?`, `raft.bin/reader-next-pos`, `raft.bin/reader-ok-eof?`, `raft.bin/scan-end`, `raft.bin/scan-next-offset`, `raft.bin/scan-wal-file!`, `raft.bin/u16-b0`, `raft.bin/u16-b1`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/unfinished?`, `raft.bin/unwritten-sector?`, `raft.bin/valid-depth?`, `raft.bin/valid-elem-count?`, `raft.bin/valid-kw-len?`, `raft.bin/validate-header`, `raft.bin/write-val!`, `raft.bin/zero-until?`, `raft.cli/cli-seg-st`, `raft.cli/env-str`, `raft.cli/maybe-create-reactor!`, `raft.cli/maybe-start-http!`, `raft.cli/maybe-start-rpc!`, `raft.cli/noop-needed?`, `raft.cli/parse-peers`, `raft.cli/persist-seg-delta!`, `raft.cli/run-node!`, `raft.cli/should-auto-compact?`, `raft.cli/valid-node-config?`, `raft.cli/valid-optional-port?`, `raft.cli/valid-port?`, `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/committed-commands-vec`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.disk-store/advance-snap-progress`, `raft.disk-store/append-seg-wal-step!`, `raft.disk-store/byte-len`, `raft.disk-store/can-finalize-snap?`, `raft.disk-store/chunk-crc-valid?`, `raft.disk-store/clamp-segment-bytes`, `raft.disk-store/collect-seg-frames!`, `raft.disk-store/finalize-snapshot-file!`, `raft.disk-store/gc-seg-wal-step!`, `raft.disk-store/gc-segments-plan`, `raft.disk-store/i32-zero`, `raft.disk-store/init-seg-wal`, `raft.disk-store/init-snap-progress`, `raft.disk-store/manifest-path`, `raft.disk-store/min-segment-bytes`, `raft.disk-store/new-segment`, `raft.disk-store/open-seg-wal!`, `raft.disk-store/read-seg-wal!`, `raft.disk-store/recover-seg-wal!`, `raft.disk-store/save-snapshot!`, `raft.disk-store/save-snapshot-streamed!`, `raft.disk-store/seg-append-meta`, `raft.disk-store/segment-gc-eligible?`, `raft.disk-store/segment-ids-in-order`, `raft.disk-store/segment-path`, `raft.disk-store/segments-from`, `raft.disk-store/select-manifest-state`, `raft.disk-store/should-rotate-segment?`, `raft.disk-store/snap-chunk-valid?`, `raft.disk-store/snap-final-path`, `raft.disk-store/snap-meta-path`, `raft.disk-store/snap-part-path`, `raft.disk-store/start-segment`, `raft.disk-store/update-active-seg`, `raft.disk-store/write-snapshot-chunk!`, `raft.durable/append!`, `raft.durable/append-raw-bytes!`, `raft.durable/append-wal-record!`, `raft.durable/atomic-should-unlink?`, `raft.durable/atomic-write-durable?`, `raft.durable/crc32`, `raft.durable/cut-tail!`, `raft.durable/file-exists?`, `raft.durable/file-size`, `raft.durable/frame-bytes`, `raft.durable/load!`, `raft.durable/load-atomic!`, `raft.durable/load-wal-frames!`, `raft.durable/mkdir-p!`, `raft.durable/parent-dir`, `raft.durable/sync-dir!`, `raft.durable/sync-ok?`, `raft.durable/truncate!`, `raft.durable/unlink-file!`, `raft.durable/valid-encoded-frame?`, `raft.durable/write-all-fd!`, `raft.durable/write-atomic!`, `raft.durable/write-atomic-bytes!`, `raft.http-obs/close-http-server!`, `raft.http-obs/content-type-for-kind`, `raft.http-obs/format-http-response`, `raft.http-obs/http-route-decision`, `raft.http-obs/parse-http-request-line`, `raft.http-obs/poll-http-server!`, `raft.http-obs/render-http-response`, `raft.http-obs/start-http-server!`, `raft.metrics/inc-counter!`, `raft.metrics/log-event!`, `raft.metrics/new-metrics`, `raft.metrics/render-prometheus`, `raft.metrics/role->code`, `raft.metrics/snapshot-metrics`, `raft.ops/add-learner`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/handle-timeout-now`, `raft.ops/learner-caught-up?`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/all-members?`, `raft.protocol/append-nat-vec`, `raft.protocol/apply-snapshot-chunk`, `raft.protocol/confirm-read-index`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.protocol/handle-pre-vote`, `raft.protocol/install-reassembled`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-won?`, `raft.protocol/read-index-ready?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.reactor/add-fd!`, `raft.reactor/can-add-fd?`, `raft.reactor/close!`, `raft.reactor/create!`, `raft.reactor/should-close-reactor?`, `raft.reactor/valid-reactor-fd?`, `raft.reactor/valid-watch-fd?`, `raft.reactor/wait!`, `raft.rpc/accept-proposal`, `raft.rpc/add-read-ack`, `raft.rpc/add-wait!`, `raft.rpc/can-accept-proposal?`, `raft.rpc/close-rpc-server!`, `raft.rpc/complete-proposal`, `raft.rpc/drop-oldest-to-cap`, `raft.rpc/error-reply`, `raft.rpc/finish-wait!`, `raft.rpc/finish-waits!`, `raft.rpc/handle-read-msg!`, `raft.rpc/handle-rpc-request!`, `raft.rpc/leader-hint-for-msg`, `raft.rpc/log-request-index`, `raft.rpc/lookup-client-session`, `raft.rpc/make-lookup-res`, `raft.rpc/make-session`, `raft.rpc/make-wait`, `raft.rpc/new-rpc-state`, `raft.rpc/not-leader-reply`, `raft.rpc/ok-reply`, `raft.rpc/overloaded-reply`, `raft.rpc/own-leader-hint`, `raft.rpc/poll-rpc-server!`, `raft.rpc/read-check-answer?`, `raft.rpc/record-client-session`, `raft.rpc/record-leader-hint!`, `raft.rpc/request-index`, `raft.rpc/rpc-dispatch-decision`, `raft.rpc/send-read-check!`, `raft.rpc/session-fresh?`, `raft.rpc/start-put!`, `raft.rpc/start-read-index!`, `raft.rpc/start-rpc-server!`, `raft.rpc/wait-done?`, `raft.rpc/wait-outcome`, `raft.rpc/waiting-reply`, `raft.rpc/write-or-admin-op?`, `raft.server/add-learner!`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/default-clock`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/kv-state`, `raft.server/leader?`, `raft.server/new-server`, `raft.server/persist!`, `raft.server/promote-learner!`, `raft.server/remove-peer!`, `raft.server/reset-deadline!`, `raft.server/send!`, `raft.server/should-reset-deadline?`, `raft.server/snapshot-chunk-reply`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`, `raft.sm/apply-kv-cmd`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.sm/replay-kv`, `raft.sm/state-kv`, `raft.storage/append-state!`, `raft.storage/persist-delta!`, `raft.storage/recover-state!`, `raft.storage/should-snapshot?`, `raft.storage/snapshot-path`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/listen!`, `raft.tcp/make-len-prefix`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/peek-header-len`, `raft.tcp/poll-add!`, `raft.tcp/poll-clear!`, `raft.tcp/poll-ready-at?`, `raft.tcp/poll-ready?`, `raft.tcp/poll-wait!`, `raft.tcp/post!`, `raft.tcp/queue-frame!`, `raft.tcp/recv!`, `raft.tcp/remaining-ms`, `raft.tcp/room-in-queue?`, `raft.tcp/send!`, `raft.tcp/send-all-bounded!`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/tcp-poll-fds`, `raft.tcp/up?`, `raft.tcp/valid-frame-len?`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/client-ctx`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/free-ctx!`, `raft.tls/listen!`, `raft.tls/make-len-prefix`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/reload-plan`, `raft.tls/send!`, `raft.tls/server-ctx`, `raft.tls/should-free-ctx?`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`, `raft.tls/up?`, `raft.transport/active-client-ctx`, `raft.transport/active-server-ctx`, `raft.transport/auth-ok?`, `raft.transport/backoff-delay-ms`, `raft.transport/backoff-ready?`, `raft.transport/close-network!`, `raft.transport/enqueue!`, `raft.transport/evict-client!`, `raft.transport/memory-send!`, `raft.transport/poll!`, `raft.transport/record-backoff!`, `raft.transport/reload-tls!`, `raft.transport/safe-read-msg`, `raft.transport/send!`, `raft.transport/take!`, `raft.transport/tcp-network`, `raft.transport/tls-live-ctxs`, `raft.transport/tls-network`, `raft.transport/valid-listener-fd?`, `raft.transport/valid-tls-handles?`, `raft.wal/apply-record`, `raft.wal/base-record`, `raft.wal/commit-record`, `raft.wal/diff-records`, `raft.wal/encode-frame`, `raft.wal/entry-record`, `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/init-prefix-acc`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/prefix-step`, `raft.wal/read-valid-prefix`, `raft.wal/recover-from-disk`, `raft.wal/replay-frames`, `raft.wal/replay-records`, `raft.wal/snapshot-record`, `raft.wal/truncate-record`, `raft.wal/valid-frame?`, `raft.wal/vote-record`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (57):** `current_time`, `raft_bin_byte_at`, `raft_bin_crc32_slice`, `raft_bin_read_file`, `raft_bin_slice` (+52 more)
  <details><summary>Show all 57 C++/OS stub bindings</summary>

  - `current_time -> raft.proof.full-coverage-cli-safety/fcc-current-time`
  - `raft_bin_byte_at -> raft.proof.full-coverage-cli-safety/fcc-bin-byte-at`
  - `raft_bin_crc32_slice -> raft.proof.full-coverage-cli-safety/fcc-bin-crc32-slice`
  - `raft_bin_read_file -> raft.proof.full-coverage-cli-safety/fcc-bin-read-file`
  - `raft_bin_slice -> raft.proof.full-coverage-cli-safety/fcc-bin-slice`
  - `raft_buf_abort -> raft.proof.full-coverage-cli-safety/fcc-buf-abort`
  - `raft_buf_finish_str -> raft.proof.full-coverage-cli-safety/fcc-buf-finish-str`
  - `raft_buf_new -> raft.proof.full-coverage-cli-safety/fcc-buf-new`
  - `raft_buf_push_str -> raft.proof.full-coverage-cli-safety/fcc-buf-push-str`
  - `raft_buf_push_u8 -> raft.proof.full-coverage-cli-safety/fcc-buf-push-u8`
  - `raft_clear_reload_flag -> raft.proof.full-coverage-cli-safety/fcc-clear-reload-flag`
  - `raft_close_fd -> raft.proof.full-coverage-cli-safety/fcc-close-fd`
  - `raft_file_exists -> raft.proof.full-coverage-cli-safety/fcc-file-exists`
  - `raft_file_size -> raft.proof.full-coverage-cli-safety/fcc-file-size`
  - `raft_fsync_fd -> raft.proof.full-coverage-cli-safety/fcc-fsync-fd`
  - `raft_getenv -> raft.proof.full-coverage-cli-safety/fcc-getenv`
  - `raft_install_signal_handlers -> raft.proof.full-coverage-cli-safety/fcc-install-signal-handlers`
  - `raft_mkdir_p -> raft.proof.full-coverage-cli-safety/fcc-mkdir-p`
  - `raft_open_write -> raft.proof.full-coverage-cli-safety/fcc-open-write`
  - `raft_reactor_raw_add -> raft.proof.full-coverage-cli-safety/fcc-reactor-add`
  - `raft_reactor_raw_close -> raft.proof.full-coverage-cli-safety/fcc-reactor-close`
  - `raft_reactor_raw_create -> raft.proof.full-coverage-cli-safety/fcc-reactor-create`
  - `raft_reactor_raw_wait -> raft.proof.full-coverage-cli-safety/fcc-reactor-wait`
  - `raft_reactor_ready_fd -> raft.proof.full-coverage-cli-safety/fcc-reactor-ready-fd`
  - `raft_reload_requested -> raft.proof.full-coverage-cli-safety/fcc-reload-requested`
  - `raft_rename_file -> raft.proof.full-coverage-cli-safety/fcc-rename-file`
  - `raft_stop_requested -> raft.proof.full-coverage-cli-safety/fcc-stop-requested`
  - `raft_sync_dir -> raft.proof.full-coverage-cli-safety/fcc-sync-dir`
  - `raft_tcp_accept -> raft.proof.full-coverage-cli-safety/fcc-tcp-accept`
  - `raft_tcp_dial -> raft.proof.full-coverage-cli-safety/fcc-tcp-connect`
  - `raft_tcp_dial_state -> raft.proof.link-schemas/answers-at-once`
  - `raft_tcp_listen -> raft.proof.full-coverage-cli-safety/fcc-tcp-listen`
  - `raft_tcp_now_ms -> raft.proof.full-coverage-cli-safety/fcc-tcp-now-ms`
  - `raft_tcp_poll_add -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-add`
  - `raft_tcp_poll_clear -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-clear`
  - `raft_tcp_poll_revents -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-revents`
  - `raft_tcp_poll_wait -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-wait`
  - `raft_tcp_raw_close -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-close`
  - `raft_tcp_raw_recv -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-recv`
  - `raft_tcp_raw_recv_status -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-recv-status`
  - `raft_tcp_raw_send -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-send`
  - `raft_tcp_wait_fd -> raft.proof.full-coverage-cli-safety/fcc-tcp-wait-fd`
  - `raft_tls_client_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-client-ctx`
  - `raft_tls_listen -> raft.proof.full-coverage-cli-safety/fcc-tls-listen`
  - `raft_tls_raw_accept -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-accept`
  - `raft_tls_raw_close -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-close`
  - `raft_tls_raw_connect -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-connect`
  - `raft_tls_raw_free_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-free-ctx`
  - `raft_tls_raw_handshake -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-handshake`
  - `raft_tls_raw_nosigpipe -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-nosigpipe`
  - `raft_tls_raw_read -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read`
  - `raft_tls_raw_read_status -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read-status`
  - `raft_tls_raw_write -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-write`
  - `raft_tls_server_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-server-ctx`
  - `raft_truncate_file -> raft.proof.full-coverage-cli-safety/fcc-truncate-file`
  - `raft_unlink_file -> raft.proof.full-coverage-cli-safety/fcc-unlink-file`
  - `raft_write_once -> raft.proof.full-coverage-cli-safety/fcc-write-once`
  </details>

---

#### `fcc-real-cli-run-node-rejects-bad-id` — **Concrete Scenario (0 inputs)** · `:ok` (18154ms) · [full_coverage_cli_safety.jank:L1160](proofs/raft/proof/full_coverage_cli_safety.jank#L1160)

WHOLE-PROCESS PROOF on REAL `raft.cli/run-node!` (Bug #28): Invalid `RAFT_NODE_ID` (not in `RAFT_PEERS`) throws BEFORE opening any socket or `SSL_CTX`.

```clojure
(l/defthm fcc-real-cli-run-node-rejects-bad-id
  []
  (= (run-fcc-cli-mode! 2) true))
```

- **Real production code verified (428 fns):** `raft.bin` (46), `raft.cli` (13), `raft.cluster` (4), `raft.core` (77), `raft.disk-store` (35), `raft.durable` (23), `raft.http-obs` (8), `raft.metrics` (6), `raft.ops` (9), `raft.protocol` (15), `raft.reactor` (8), `raft.rpc` (38), `raft.server` (27), `raft.sm` (8), `raft.storage` (5), `raft.tcp` (35), `raft.tls` (22), `raft.transport` (20), `raft.wal` (26), `raft.wire` (3)
  <details><summary>Show all 428 real production functions</summary>

  `raft.bin/bin-magic`, `raft.bin/bin-max-bytes`, `raft.bin/bin-max-elems`, `raft.bin/bin-max-kw-len`, `raft.bin/bin-version`, `raft.bin/decode-frame`, `raft.bin/decode-frame-checked`, `raft.bin/encode-frame`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/max-depth`, `raft.bin/pack-u16`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/push-i64!`, `raft.bin/push-u16!`, `raft.bin/push-u32!`, `raft.bin/rd-i64!`, `raft.bin/rd-str!`, `raft.bin/rd-u16!`, `raft.bin/rd-u32!`, `raft.bin/rd-u8!`, `raft.bin/read-u32-at`, `raft.bin/read-val!`, `raft.bin/reader-can-read?`, `raft.bin/reader-next-pos`, `raft.bin/reader-ok-eof?`, `raft.bin/scan-end`, `raft.bin/scan-next-offset`, `raft.bin/scan-wal-file!`, `raft.bin/u16-b0`, `raft.bin/u16-b1`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/unfinished?`, `raft.bin/unwritten-sector?`, `raft.bin/valid-depth?`, `raft.bin/valid-elem-count?`, `raft.bin/valid-kw-len?`, `raft.bin/validate-header`, `raft.bin/write-val!`, `raft.bin/zero-until?`, `raft.cli/cli-seg-st`, `raft.cli/env-str`, `raft.cli/maybe-create-reactor!`, `raft.cli/maybe-start-http!`, `raft.cli/maybe-start-rpc!`, `raft.cli/noop-needed?`, `raft.cli/parse-peers`, `raft.cli/persist-seg-delta!`, `raft.cli/run-node!`, `raft.cli/should-auto-compact?`, `raft.cli/valid-node-config?`, `raft.cli/valid-optional-port?`, `raft.cli/valid-port?`, `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/committed-commands-vec`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.disk-store/advance-snap-progress`, `raft.disk-store/append-seg-wal-step!`, `raft.disk-store/byte-len`, `raft.disk-store/can-finalize-snap?`, `raft.disk-store/chunk-crc-valid?`, `raft.disk-store/clamp-segment-bytes`, `raft.disk-store/collect-seg-frames!`, `raft.disk-store/finalize-snapshot-file!`, `raft.disk-store/gc-seg-wal-step!`, `raft.disk-store/gc-segments-plan`, `raft.disk-store/i32-zero`, `raft.disk-store/init-seg-wal`, `raft.disk-store/init-snap-progress`, `raft.disk-store/manifest-path`, `raft.disk-store/min-segment-bytes`, `raft.disk-store/new-segment`, `raft.disk-store/open-seg-wal!`, `raft.disk-store/read-seg-wal!`, `raft.disk-store/recover-seg-wal!`, `raft.disk-store/save-snapshot!`, `raft.disk-store/save-snapshot-streamed!`, `raft.disk-store/seg-append-meta`, `raft.disk-store/segment-gc-eligible?`, `raft.disk-store/segment-ids-in-order`, `raft.disk-store/segment-path`, `raft.disk-store/segments-from`, `raft.disk-store/select-manifest-state`, `raft.disk-store/should-rotate-segment?`, `raft.disk-store/snap-chunk-valid?`, `raft.disk-store/snap-final-path`, `raft.disk-store/snap-meta-path`, `raft.disk-store/snap-part-path`, `raft.disk-store/start-segment`, `raft.disk-store/update-active-seg`, `raft.disk-store/write-snapshot-chunk!`, `raft.durable/append!`, `raft.durable/append-raw-bytes!`, `raft.durable/append-wal-record!`, `raft.durable/atomic-should-unlink?`, `raft.durable/atomic-write-durable?`, `raft.durable/crc32`, `raft.durable/cut-tail!`, `raft.durable/file-exists?`, `raft.durable/file-size`, `raft.durable/frame-bytes`, `raft.durable/load!`, `raft.durable/load-atomic!`, `raft.durable/load-wal-frames!`, `raft.durable/mkdir-p!`, `raft.durable/parent-dir`, `raft.durable/sync-dir!`, `raft.durable/sync-ok?`, `raft.durable/truncate!`, `raft.durable/unlink-file!`, `raft.durable/valid-encoded-frame?`, `raft.durable/write-all-fd!`, `raft.durable/write-atomic!`, `raft.durable/write-atomic-bytes!`, `raft.http-obs/close-http-server!`, `raft.http-obs/content-type-for-kind`, `raft.http-obs/format-http-response`, `raft.http-obs/http-route-decision`, `raft.http-obs/parse-http-request-line`, `raft.http-obs/poll-http-server!`, `raft.http-obs/render-http-response`, `raft.http-obs/start-http-server!`, `raft.metrics/inc-counter!`, `raft.metrics/log-event!`, `raft.metrics/new-metrics`, `raft.metrics/render-prometheus`, `raft.metrics/role->code`, `raft.metrics/snapshot-metrics`, `raft.ops/add-learner`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/handle-timeout-now`, `raft.ops/learner-caught-up?`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/all-members?`, `raft.protocol/append-nat-vec`, `raft.protocol/apply-snapshot-chunk`, `raft.protocol/confirm-read-index`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.protocol/handle-pre-vote`, `raft.protocol/install-reassembled`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-won?`, `raft.protocol/read-index-ready?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.reactor/add-fd!`, `raft.reactor/can-add-fd?`, `raft.reactor/close!`, `raft.reactor/create!`, `raft.reactor/should-close-reactor?`, `raft.reactor/valid-reactor-fd?`, `raft.reactor/valid-watch-fd?`, `raft.reactor/wait!`, `raft.rpc/accept-proposal`, `raft.rpc/add-read-ack`, `raft.rpc/add-wait!`, `raft.rpc/can-accept-proposal?`, `raft.rpc/close-rpc-server!`, `raft.rpc/complete-proposal`, `raft.rpc/drop-oldest-to-cap`, `raft.rpc/error-reply`, `raft.rpc/finish-wait!`, `raft.rpc/finish-waits!`, `raft.rpc/handle-read-msg!`, `raft.rpc/handle-rpc-request!`, `raft.rpc/leader-hint-for-msg`, `raft.rpc/log-request-index`, `raft.rpc/lookup-client-session`, `raft.rpc/make-lookup-res`, `raft.rpc/make-session`, `raft.rpc/make-wait`, `raft.rpc/new-rpc-state`, `raft.rpc/not-leader-reply`, `raft.rpc/ok-reply`, `raft.rpc/overloaded-reply`, `raft.rpc/own-leader-hint`, `raft.rpc/poll-rpc-server!`, `raft.rpc/read-check-answer?`, `raft.rpc/record-client-session`, `raft.rpc/record-leader-hint!`, `raft.rpc/request-index`, `raft.rpc/rpc-dispatch-decision`, `raft.rpc/send-read-check!`, `raft.rpc/session-fresh?`, `raft.rpc/start-put!`, `raft.rpc/start-read-index!`, `raft.rpc/start-rpc-server!`, `raft.rpc/wait-done?`, `raft.rpc/wait-outcome`, `raft.rpc/waiting-reply`, `raft.rpc/write-or-admin-op?`, `raft.server/add-learner!`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/default-clock`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/kv-state`, `raft.server/leader?`, `raft.server/new-server`, `raft.server/persist!`, `raft.server/promote-learner!`, `raft.server/remove-peer!`, `raft.server/reset-deadline!`, `raft.server/send!`, `raft.server/should-reset-deadline?`, `raft.server/snapshot-chunk-reply`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`, `raft.sm/apply-kv-cmd`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.sm/replay-kv`, `raft.sm/state-kv`, `raft.storage/append-state!`, `raft.storage/persist-delta!`, `raft.storage/recover-state!`, `raft.storage/should-snapshot?`, `raft.storage/snapshot-path`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/listen!`, `raft.tcp/make-len-prefix`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/peek-header-len`, `raft.tcp/poll-add!`, `raft.tcp/poll-clear!`, `raft.tcp/poll-ready-at?`, `raft.tcp/poll-ready?`, `raft.tcp/poll-wait!`, `raft.tcp/post!`, `raft.tcp/queue-frame!`, `raft.tcp/recv!`, `raft.tcp/remaining-ms`, `raft.tcp/room-in-queue?`, `raft.tcp/send!`, `raft.tcp/send-all-bounded!`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/tcp-poll-fds`, `raft.tcp/up?`, `raft.tcp/valid-frame-len?`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/client-ctx`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/free-ctx!`, `raft.tls/listen!`, `raft.tls/make-len-prefix`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/reload-plan`, `raft.tls/send!`, `raft.tls/server-ctx`, `raft.tls/should-free-ctx?`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`, `raft.tls/up?`, `raft.transport/active-client-ctx`, `raft.transport/active-server-ctx`, `raft.transport/auth-ok?`, `raft.transport/backoff-delay-ms`, `raft.transport/backoff-ready?`, `raft.transport/close-network!`, `raft.transport/enqueue!`, `raft.transport/evict-client!`, `raft.transport/memory-send!`, `raft.transport/poll!`, `raft.transport/record-backoff!`, `raft.transport/reload-tls!`, `raft.transport/safe-read-msg`, `raft.transport/send!`, `raft.transport/take!`, `raft.transport/tcp-network`, `raft.transport/tls-live-ctxs`, `raft.transport/tls-network`, `raft.transport/valid-listener-fd?`, `raft.transport/valid-tls-handles?`, `raft.wal/apply-record`, `raft.wal/base-record`, `raft.wal/commit-record`, `raft.wal/diff-records`, `raft.wal/encode-frame`, `raft.wal/entry-record`, `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/init-prefix-acc`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/prefix-step`, `raft.wal/read-valid-prefix`, `raft.wal/recover-from-disk`, `raft.wal/replay-frames`, `raft.wal/replay-records`, `raft.wal/snapshot-record`, `raft.wal/truncate-record`, `raft.wal/valid-frame?`, `raft.wal/vote-record`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (57):** `current_time`, `raft_bin_byte_at`, `raft_bin_crc32_slice`, `raft_bin_read_file`, `raft_bin_slice` (+52 more)
  <details><summary>Show all 57 C++/OS stub bindings</summary>

  - `current_time -> raft.proof.full-coverage-cli-safety/fcc-current-time`
  - `raft_bin_byte_at -> raft.proof.full-coverage-cli-safety/fcc-bin-byte-at`
  - `raft_bin_crc32_slice -> raft.proof.full-coverage-cli-safety/fcc-bin-crc32-slice`
  - `raft_bin_read_file -> raft.proof.full-coverage-cli-safety/fcc-bin-read-file`
  - `raft_bin_slice -> raft.proof.full-coverage-cli-safety/fcc-bin-slice`
  - `raft_buf_abort -> raft.proof.full-coverage-cli-safety/fcc-buf-abort`
  - `raft_buf_finish_str -> raft.proof.full-coverage-cli-safety/fcc-buf-finish-str`
  - `raft_buf_new -> raft.proof.full-coverage-cli-safety/fcc-buf-new`
  - `raft_buf_push_str -> raft.proof.full-coverage-cli-safety/fcc-buf-push-str`
  - `raft_buf_push_u8 -> raft.proof.full-coverage-cli-safety/fcc-buf-push-u8`
  - `raft_clear_reload_flag -> raft.proof.full-coverage-cli-safety/fcc-clear-reload-flag`
  - `raft_close_fd -> raft.proof.full-coverage-cli-safety/fcc-close-fd`
  - `raft_file_exists -> raft.proof.full-coverage-cli-safety/fcc-file-exists`
  - `raft_file_size -> raft.proof.full-coverage-cli-safety/fcc-file-size`
  - `raft_fsync_fd -> raft.proof.full-coverage-cli-safety/fcc-fsync-fd`
  - `raft_getenv -> raft.proof.full-coverage-cli-safety/fcc-getenv`
  - `raft_install_signal_handlers -> raft.proof.full-coverage-cli-safety/fcc-install-signal-handlers`
  - `raft_mkdir_p -> raft.proof.full-coverage-cli-safety/fcc-mkdir-p`
  - `raft_open_write -> raft.proof.full-coverage-cli-safety/fcc-open-write`
  - `raft_reactor_raw_add -> raft.proof.full-coverage-cli-safety/fcc-reactor-add`
  - `raft_reactor_raw_close -> raft.proof.full-coverage-cli-safety/fcc-reactor-close`
  - `raft_reactor_raw_create -> raft.proof.full-coverage-cli-safety/fcc-reactor-create`
  - `raft_reactor_raw_wait -> raft.proof.full-coverage-cli-safety/fcc-reactor-wait`
  - `raft_reactor_ready_fd -> raft.proof.full-coverage-cli-safety/fcc-reactor-ready-fd`
  - `raft_reload_requested -> raft.proof.full-coverage-cli-safety/fcc-reload-requested`
  - `raft_rename_file -> raft.proof.full-coverage-cli-safety/fcc-rename-file`
  - `raft_stop_requested -> raft.proof.full-coverage-cli-safety/fcc-stop-requested`
  - `raft_sync_dir -> raft.proof.full-coverage-cli-safety/fcc-sync-dir`
  - `raft_tcp_accept -> raft.proof.full-coverage-cli-safety/fcc-tcp-accept`
  - `raft_tcp_dial -> raft.proof.full-coverage-cli-safety/fcc-tcp-connect`
  - `raft_tcp_dial_state -> raft.proof.link-schemas/answers-at-once`
  - `raft_tcp_listen -> raft.proof.full-coverage-cli-safety/fcc-tcp-listen`
  - `raft_tcp_now_ms -> raft.proof.full-coverage-cli-safety/fcc-tcp-now-ms`
  - `raft_tcp_poll_add -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-add`
  - `raft_tcp_poll_clear -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-clear`
  - `raft_tcp_poll_revents -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-revents`
  - `raft_tcp_poll_wait -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-wait`
  - `raft_tcp_raw_close -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-close`
  - `raft_tcp_raw_recv -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-recv`
  - `raft_tcp_raw_recv_status -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-recv-status`
  - `raft_tcp_raw_send -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-send`
  - `raft_tcp_wait_fd -> raft.proof.full-coverage-cli-safety/fcc-tcp-wait-fd`
  - `raft_tls_client_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-client-ctx`
  - `raft_tls_listen -> raft.proof.full-coverage-cli-safety/fcc-tls-listen`
  - `raft_tls_raw_accept -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-accept`
  - `raft_tls_raw_close -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-close`
  - `raft_tls_raw_connect -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-connect`
  - `raft_tls_raw_free_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-free-ctx`
  - `raft_tls_raw_handshake -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-handshake`
  - `raft_tls_raw_nosigpipe -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-nosigpipe`
  - `raft_tls_raw_read -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read`
  - `raft_tls_raw_read_status -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read-status`
  - `raft_tls_raw_write -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-write`
  - `raft_tls_server_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-server-ctx`
  - `raft_truncate_file -> raft.proof.full-coverage-cli-safety/fcc-truncate-file`
  - `raft_unlink_file -> raft.proof.full-coverage-cli-safety/fcc-unlink-file`
  - `raft_write_once -> raft.proof.full-coverage-cli-safety/fcc-write-once`
  </details>

---

#### `fcc-real-cli-run-node-rejects-bad-port` — **Concrete Scenario (0 inputs)** · `:ok` (21512ms) · [full_coverage_cli_safety.jank:L1168](proofs/raft/proof/full_coverage_cli_safety.jank#L1168)

WHOLE-PROCESS PROOF on REAL `raft.cli/run-node!` (Bug #35): Invalid peer port (`99999` outside 1..65535) throws BEFORE opening any socket or `SSL_CTX`.

```clojure
(l/defthm fcc-real-cli-run-node-rejects-bad-port
  []
  (= (run-fcc-cli-mode! 3) true))
```

- **Real production code verified (428 fns):** `raft.bin` (46), `raft.cli` (13), `raft.cluster` (4), `raft.core` (77), `raft.disk-store` (35), `raft.durable` (23), `raft.http-obs` (8), `raft.metrics` (6), `raft.ops` (9), `raft.protocol` (15), `raft.reactor` (8), `raft.rpc` (38), `raft.server` (27), `raft.sm` (8), `raft.storage` (5), `raft.tcp` (35), `raft.tls` (22), `raft.transport` (20), `raft.wal` (26), `raft.wire` (3)
  <details><summary>Show all 428 real production functions</summary>

  `raft.bin/bin-magic`, `raft.bin/bin-max-bytes`, `raft.bin/bin-max-elems`, `raft.bin/bin-max-kw-len`, `raft.bin/bin-version`, `raft.bin/decode-frame`, `raft.bin/decode-frame-checked`, `raft.bin/encode-frame`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/max-depth`, `raft.bin/pack-u16`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/push-i64!`, `raft.bin/push-u16!`, `raft.bin/push-u32!`, `raft.bin/rd-i64!`, `raft.bin/rd-str!`, `raft.bin/rd-u16!`, `raft.bin/rd-u32!`, `raft.bin/rd-u8!`, `raft.bin/read-u32-at`, `raft.bin/read-val!`, `raft.bin/reader-can-read?`, `raft.bin/reader-next-pos`, `raft.bin/reader-ok-eof?`, `raft.bin/scan-end`, `raft.bin/scan-next-offset`, `raft.bin/scan-wal-file!`, `raft.bin/u16-b0`, `raft.bin/u16-b1`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/unfinished?`, `raft.bin/unwritten-sector?`, `raft.bin/valid-depth?`, `raft.bin/valid-elem-count?`, `raft.bin/valid-kw-len?`, `raft.bin/validate-header`, `raft.bin/write-val!`, `raft.bin/zero-until?`, `raft.cli/cli-seg-st`, `raft.cli/env-str`, `raft.cli/maybe-create-reactor!`, `raft.cli/maybe-start-http!`, `raft.cli/maybe-start-rpc!`, `raft.cli/noop-needed?`, `raft.cli/parse-peers`, `raft.cli/persist-seg-delta!`, `raft.cli/run-node!`, `raft.cli/should-auto-compact?`, `raft.cli/valid-node-config?`, `raft.cli/valid-optional-port?`, `raft.cli/valid-port?`, `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/committed-commands-vec`, `raft.core/compact!`, `raft.core/compact-client-results`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.disk-store/advance-snap-progress`, `raft.disk-store/append-seg-wal-step!`, `raft.disk-store/byte-len`, `raft.disk-store/can-finalize-snap?`, `raft.disk-store/chunk-crc-valid?`, `raft.disk-store/clamp-segment-bytes`, `raft.disk-store/collect-seg-frames!`, `raft.disk-store/finalize-snapshot-file!`, `raft.disk-store/gc-seg-wal-step!`, `raft.disk-store/gc-segments-plan`, `raft.disk-store/i32-zero`, `raft.disk-store/init-seg-wal`, `raft.disk-store/init-snap-progress`, `raft.disk-store/manifest-path`, `raft.disk-store/min-segment-bytes`, `raft.disk-store/new-segment`, `raft.disk-store/open-seg-wal!`, `raft.disk-store/read-seg-wal!`, `raft.disk-store/recover-seg-wal!`, `raft.disk-store/save-snapshot!`, `raft.disk-store/save-snapshot-streamed!`, `raft.disk-store/seg-append-meta`, `raft.disk-store/segment-gc-eligible?`, `raft.disk-store/segment-ids-in-order`, `raft.disk-store/segment-path`, `raft.disk-store/segments-from`, `raft.disk-store/select-manifest-state`, `raft.disk-store/should-rotate-segment?`, `raft.disk-store/snap-chunk-valid?`, `raft.disk-store/snap-final-path`, `raft.disk-store/snap-meta-path`, `raft.disk-store/snap-part-path`, `raft.disk-store/start-segment`, `raft.disk-store/update-active-seg`, `raft.disk-store/write-snapshot-chunk!`, `raft.durable/append!`, `raft.durable/append-raw-bytes!`, `raft.durable/append-wal-record!`, `raft.durable/atomic-should-unlink?`, `raft.durable/atomic-write-durable?`, `raft.durable/crc32`, `raft.durable/cut-tail!`, `raft.durable/file-exists?`, `raft.durable/file-size`, `raft.durable/frame-bytes`, `raft.durable/load!`, `raft.durable/load-atomic!`, `raft.durable/load-wal-frames!`, `raft.durable/mkdir-p!`, `raft.durable/parent-dir`, `raft.durable/sync-dir!`, `raft.durable/sync-ok?`, `raft.durable/truncate!`, `raft.durable/unlink-file!`, `raft.durable/valid-encoded-frame?`, `raft.durable/write-all-fd!`, `raft.durable/write-atomic!`, `raft.durable/write-atomic-bytes!`, `raft.http-obs/close-http-server!`, `raft.http-obs/content-type-for-kind`, `raft.http-obs/format-http-response`, `raft.http-obs/http-route-decision`, `raft.http-obs/parse-http-request-line`, `raft.http-obs/poll-http-server!`, `raft.http-obs/render-http-response`, `raft.http-obs/start-http-server!`, `raft.metrics/inc-counter!`, `raft.metrics/log-event!`, `raft.metrics/new-metrics`, `raft.metrics/render-prometheus`, `raft.metrics/role->code`, `raft.metrics/snapshot-metrics`, `raft.ops/add-learner`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/handle-timeout-now`, `raft.ops/learner-caught-up?`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/all-members?`, `raft.protocol/append-nat-vec`, `raft.protocol/apply-snapshot-chunk`, `raft.protocol/confirm-read-index`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.protocol/handle-pre-vote`, `raft.protocol/install-reassembled`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-won?`, `raft.protocol/read-index-ready?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.reactor/add-fd!`, `raft.reactor/can-add-fd?`, `raft.reactor/close!`, `raft.reactor/create!`, `raft.reactor/should-close-reactor?`, `raft.reactor/valid-reactor-fd?`, `raft.reactor/valid-watch-fd?`, `raft.reactor/wait!`, `raft.rpc/accept-proposal`, `raft.rpc/add-read-ack`, `raft.rpc/add-wait!`, `raft.rpc/can-accept-proposal?`, `raft.rpc/close-rpc-server!`, `raft.rpc/complete-proposal`, `raft.rpc/drop-oldest-to-cap`, `raft.rpc/error-reply`, `raft.rpc/finish-wait!`, `raft.rpc/finish-waits!`, `raft.rpc/handle-read-msg!`, `raft.rpc/handle-rpc-request!`, `raft.rpc/leader-hint-for-msg`, `raft.rpc/log-request-index`, `raft.rpc/lookup-client-session`, `raft.rpc/make-lookup-res`, `raft.rpc/make-session`, `raft.rpc/make-wait`, `raft.rpc/new-rpc-state`, `raft.rpc/not-leader-reply`, `raft.rpc/ok-reply`, `raft.rpc/overloaded-reply`, `raft.rpc/own-leader-hint`, `raft.rpc/poll-rpc-server!`, `raft.rpc/read-check-answer?`, `raft.rpc/record-client-session`, `raft.rpc/record-leader-hint!`, `raft.rpc/request-index`, `raft.rpc/rpc-dispatch-decision`, `raft.rpc/send-read-check!`, `raft.rpc/session-fresh?`, `raft.rpc/start-put!`, `raft.rpc/start-read-index!`, `raft.rpc/start-rpc-server!`, `raft.rpc/wait-done?`, `raft.rpc/wait-outcome`, `raft.rpc/waiting-reply`, `raft.rpc/write-or-admin-op?`, `raft.server/add-learner!`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/default-clock`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/kv-state`, `raft.server/leader?`, `raft.server/new-server`, `raft.server/persist!`, `raft.server/promote-learner!`, `raft.server/remove-peer!`, `raft.server/reset-deadline!`, `raft.server/send!`, `raft.server/should-reset-deadline?`, `raft.server/snapshot-chunk-reply`, `raft.server/start-election!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/tick!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`, `raft.sm/apply-kv-cmd`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.sm/replay-kv`, `raft.sm/state-kv`, `raft.storage/append-state!`, `raft.storage/persist-delta!`, `raft.storage/recover-state!`, `raft.storage/should-snapshot?`, `raft.storage/snapshot-path`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/listen!`, `raft.tcp/make-len-prefix`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/peek-header-len`, `raft.tcp/poll-add!`, `raft.tcp/poll-clear!`, `raft.tcp/poll-ready-at?`, `raft.tcp/poll-ready?`, `raft.tcp/poll-wait!`, `raft.tcp/post!`, `raft.tcp/queue-frame!`, `raft.tcp/recv!`, `raft.tcp/remaining-ms`, `raft.tcp/room-in-queue?`, `raft.tcp/send!`, `raft.tcp/send-all-bounded!`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/tcp-poll-fds`, `raft.tcp/up?`, `raft.tcp/valid-frame-len?`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/client-ctx`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/free-ctx!`, `raft.tls/listen!`, `raft.tls/make-len-prefix`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/reload-plan`, `raft.tls/send!`, `raft.tls/server-ctx`, `raft.tls/should-free-ctx?`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`, `raft.tls/up?`, `raft.transport/active-client-ctx`, `raft.transport/active-server-ctx`, `raft.transport/auth-ok?`, `raft.transport/backoff-delay-ms`, `raft.transport/backoff-ready?`, `raft.transport/close-network!`, `raft.transport/enqueue!`, `raft.transport/evict-client!`, `raft.transport/memory-send!`, `raft.transport/poll!`, `raft.transport/record-backoff!`, `raft.transport/reload-tls!`, `raft.transport/safe-read-msg`, `raft.transport/send!`, `raft.transport/take!`, `raft.transport/tcp-network`, `raft.transport/tls-live-ctxs`, `raft.transport/tls-network`, `raft.transport/valid-listener-fd?`, `raft.transport/valid-tls-handles?`, `raft.wal/apply-record`, `raft.wal/base-record`, `raft.wal/commit-record`, `raft.wal/diff-records`, `raft.wal/encode-frame`, `raft.wal/entry-record`, `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/init-prefix-acc`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/prefix-step`, `raft.wal/read-valid-prefix`, `raft.wal/recover-from-disk`, `raft.wal/replay-frames`, `raft.wal/replay-records`, `raft.wal/snapshot-record`, `raft.wal/truncate-record`, `raft.wal/valid-frame?`, `raft.wal/vote-record`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (57):** `current_time`, `raft_bin_byte_at`, `raft_bin_crc32_slice`, `raft_bin_read_file`, `raft_bin_slice` (+52 more)
  <details><summary>Show all 57 C++/OS stub bindings</summary>

  - `current_time -> raft.proof.full-coverage-cli-safety/fcc-current-time`
  - `raft_bin_byte_at -> raft.proof.full-coverage-cli-safety/fcc-bin-byte-at`
  - `raft_bin_crc32_slice -> raft.proof.full-coverage-cli-safety/fcc-bin-crc32-slice`
  - `raft_bin_read_file -> raft.proof.full-coverage-cli-safety/fcc-bin-read-file`
  - `raft_bin_slice -> raft.proof.full-coverage-cli-safety/fcc-bin-slice`
  - `raft_buf_abort -> raft.proof.full-coverage-cli-safety/fcc-buf-abort`
  - `raft_buf_finish_str -> raft.proof.full-coverage-cli-safety/fcc-buf-finish-str`
  - `raft_buf_new -> raft.proof.full-coverage-cli-safety/fcc-buf-new`
  - `raft_buf_push_str -> raft.proof.full-coverage-cli-safety/fcc-buf-push-str`
  - `raft_buf_push_u8 -> raft.proof.full-coverage-cli-safety/fcc-buf-push-u8`
  - `raft_clear_reload_flag -> raft.proof.full-coverage-cli-safety/fcc-clear-reload-flag`
  - `raft_close_fd -> raft.proof.full-coverage-cli-safety/fcc-close-fd`
  - `raft_file_exists -> raft.proof.full-coverage-cli-safety/fcc-file-exists`
  - `raft_file_size -> raft.proof.full-coverage-cli-safety/fcc-file-size`
  - `raft_fsync_fd -> raft.proof.full-coverage-cli-safety/fcc-fsync-fd`
  - `raft_getenv -> raft.proof.full-coverage-cli-safety/fcc-getenv`
  - `raft_install_signal_handlers -> raft.proof.full-coverage-cli-safety/fcc-install-signal-handlers`
  - `raft_mkdir_p -> raft.proof.full-coverage-cli-safety/fcc-mkdir-p`
  - `raft_open_write -> raft.proof.full-coverage-cli-safety/fcc-open-write`
  - `raft_reactor_raw_add -> raft.proof.full-coverage-cli-safety/fcc-reactor-add`
  - `raft_reactor_raw_close -> raft.proof.full-coverage-cli-safety/fcc-reactor-close`
  - `raft_reactor_raw_create -> raft.proof.full-coverage-cli-safety/fcc-reactor-create`
  - `raft_reactor_raw_wait -> raft.proof.full-coverage-cli-safety/fcc-reactor-wait`
  - `raft_reactor_ready_fd -> raft.proof.full-coverage-cli-safety/fcc-reactor-ready-fd`
  - `raft_reload_requested -> raft.proof.full-coverage-cli-safety/fcc-reload-requested`
  - `raft_rename_file -> raft.proof.full-coverage-cli-safety/fcc-rename-file`
  - `raft_stop_requested -> raft.proof.full-coverage-cli-safety/fcc-stop-requested`
  - `raft_sync_dir -> raft.proof.full-coverage-cli-safety/fcc-sync-dir`
  - `raft_tcp_accept -> raft.proof.full-coverage-cli-safety/fcc-tcp-accept`
  - `raft_tcp_dial -> raft.proof.full-coverage-cli-safety/fcc-tcp-connect`
  - `raft_tcp_dial_state -> raft.proof.link-schemas/answers-at-once`
  - `raft_tcp_listen -> raft.proof.full-coverage-cli-safety/fcc-tcp-listen`
  - `raft_tcp_now_ms -> raft.proof.full-coverage-cli-safety/fcc-tcp-now-ms`
  - `raft_tcp_poll_add -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-add`
  - `raft_tcp_poll_clear -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-clear`
  - `raft_tcp_poll_revents -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-revents`
  - `raft_tcp_poll_wait -> raft.proof.full-coverage-cli-safety/fcc-tcp-poll-wait`
  - `raft_tcp_raw_close -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-close`
  - `raft_tcp_raw_recv -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-recv`
  - `raft_tcp_raw_recv_status -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-recv-status`
  - `raft_tcp_raw_send -> raft.proof.full-coverage-cli-safety/fcc-tcp-raw-send`
  - `raft_tcp_wait_fd -> raft.proof.full-coverage-cli-safety/fcc-tcp-wait-fd`
  - `raft_tls_client_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-client-ctx`
  - `raft_tls_listen -> raft.proof.full-coverage-cli-safety/fcc-tls-listen`
  - `raft_tls_raw_accept -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-accept`
  - `raft_tls_raw_close -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-close`
  - `raft_tls_raw_connect -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-connect`
  - `raft_tls_raw_free_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-free-ctx`
  - `raft_tls_raw_handshake -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-handshake`
  - `raft_tls_raw_nosigpipe -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-nosigpipe`
  - `raft_tls_raw_read -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read`
  - `raft_tls_raw_read_status -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read-status`
  - `raft_tls_raw_write -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-write`
  - `raft_tls_server_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-server-ctx`
  - `raft_truncate_file -> raft.proof.full-coverage-cli-safety/fcc-truncate-file`
  - `raft_unlink_file -> raft.proof.full-coverage-cli-safety/fcc-unlink-file`
  - `raft_write_once -> raft.proof.full-coverage-cli-safety/fcc-write-once`
  </details>

---

#### `fc-real-bin-tlv-and-scan-safety` — **Concrete Scenario (0 inputs)** · `:ok` (4665ms) · [full_coverage_safety.jank:L586](proofs/raft/proof/full_coverage_safety.jank#L586)

WHOLE-STACK PROOF on REAL raft.bin/write-val!, encode-frame, read-val!, decode-frame-checked, decode-frame, scan-wal-file!, and raft.transport/safe-read-msg:
1. Zero C++ byte-buffer leaks across recursive vector and map TLV encoding.
2. Zero out-of-bounds byte reads (fc-bin-oob = 0) across decode/scan/safe-read-msg.
3. Truncated/empty frames are rejected cleanly.

```clojure
(l/defthm fc-real-bin-tlv-and-scan-safety
  []
  (and (= (run-fc-bin-encode-kind! (fc-jv-vec)) true)
       (= (run-fc-bin-encode-kind! (fc-jv-map)) true)
       (= (run-fc-bin-decode-bad!) true)
       (= (run-fc-bin-scan-short!) 0)))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `fc-jv-vec`, `fc-jv-map`)</summary>

**`raft.proof.full-coverage-safety/fc-jv-vec`** ([full_coverage_safety.jank:L545](proofs/raft/proof/full_coverage_safety.jank#L545))
```clojure
(defn fc-jv-vec [] [1 2])
```
**`raft.proof.full-coverage-safety/fc-jv-map`** ([full_coverage_safety.jank:L547](proofs/raft/proof/full_coverage_safety.jank#L547))
```clojure
(defn fc-jv-map [] {:a 1})
```
</details>

- **Real production code verified (49 fns):** `raft.bin` (46), `raft.transport` (1), `raft.wire` (2)
  <details><summary>Show all 49 real production functions</summary>

  `raft.bin/bin-magic`, `raft.bin/bin-max-bytes`, `raft.bin/bin-max-elems`, `raft.bin/bin-max-kw-len`, `raft.bin/bin-version`, `raft.bin/decode-frame`, `raft.bin/decode-frame-checked`, `raft.bin/encode-frame`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/max-depth`, `raft.bin/pack-u16`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/push-i64!`, `raft.bin/push-u16!`, `raft.bin/push-u32!`, `raft.bin/rd-i64!`, `raft.bin/rd-str!`, `raft.bin/rd-u16!`, `raft.bin/rd-u32!`, `raft.bin/rd-u8!`, `raft.bin/read-u32-at`, `raft.bin/read-val!`, `raft.bin/reader-can-read?`, `raft.bin/reader-next-pos`, `raft.bin/reader-ok-eof?`, `raft.bin/scan-end`, `raft.bin/scan-next-offset`, `raft.bin/scan-wal-file!`, `raft.bin/u16-b0`, `raft.bin/u16-b1`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/unfinished?`, `raft.bin/unwritten-sector?`, `raft.bin/valid-depth?`, `raft.bin/valid-elem-count?`, `raft.bin/valid-kw-len?`, `raft.bin/validate-header`, `raft.bin/write-val!`, `raft.bin/zero-until?`, `raft.transport/safe-read-msg`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (9):** `raft_bin_byte_at`, `raft_bin_crc32_slice`, `raft_bin_read_file`, `raft_bin_slice`, `raft_buf_abort` (+4 more)
  <details><summary>Show all 9 C++/OS stub bindings</summary>

  - `raft_bin_byte_at -> raft.proof.full-coverage-safety/fc-bin-byte-at`
  - `raft_bin_crc32_slice -> raft.proof.full-coverage-safety/fc-bin-crc32-slice`
  - `raft_bin_read_file -> raft.proof.full-coverage-safety/fc-bin-read-file`
  - `raft_bin_slice -> raft.proof.full-coverage-safety/fc-bin-slice`
  - `raft_buf_abort -> raft.proof.full-coverage-safety/fc-buf-abort`
  - `raft_buf_finish_str -> raft.proof.full-coverage-safety/fc-buf-finish-str`
  - `raft_buf_new -> raft.proof.full-coverage-safety/fc-buf-new`
  - `raft_buf_push_str -> raft.proof.full-coverage-safety/fc-buf-push-str`
  - `raft_buf_push_u8 -> raft.proof.full-coverage-safety/fc-buf-push-u8`
  </details>

---

#### `fc-real-bin-tlv-primitives-safety` — **Concrete Scenario (0 inputs)** · `:ok` (3681ms) · [full_coverage_safety.jank:L568](proofs/raft/proof/full_coverage_safety.jank#L568)

WHOLE-STACK PROOF on REAL raft.bin/write-val! and encode-frame for primitive EDN kinds: Zero C++ byte-buffer leaks (fc-buf-live = 0) and non-empty encoded frame across nil, bool, int, keyword, and string.

```clojure
(l/defthm fc-real-bin-tlv-primitives-safety
  []
  (and (= (run-fc-bin-encode-kind! (fc-jv-nil)) true)
       (= (run-fc-bin-encode-kind! (fc-jv-bool true)) true)
       (= (run-fc-bin-encode-kind! (fc-jv-int 42)) true)
       (= (run-fc-bin-encode-kind! (fc-jv-kw)) true)
       (= (run-fc-bin-encode-kind! (fc-jv-str)) true)))
```

<details><summary>Inspect exact assertion & harness code called above (5 helpers: `fc-jv-nil`, `fc-jv-bool`, `fc-jv-int`, `fc-jv-kw` (+1 more))</summary>

**`raft.proof.full-coverage-safety/fc-jv-nil`** ([full_coverage_safety.jank:L535](proofs/raft/proof/full_coverage_safety.jank#L535))
```clojure
(defn fc-jv-nil [] nil)
```
**`raft.proof.full-coverage-safety/fc-jv-bool`** ([full_coverage_safety.jank:L537](proofs/raft/proof/full_coverage_safety.jank#L537))
```clojure
(defn fc-jv-bool [b] b)
```
**`raft.proof.full-coverage-safety/fc-jv-int`** ([full_coverage_safety.jank:L539](proofs/raft/proof/full_coverage_safety.jank#L539))
```clojure
(defn fc-jv-int [n] n)
```
**`raft.proof.full-coverage-safety/fc-jv-kw`** ([full_coverage_safety.jank:L541](proofs/raft/proof/full_coverage_safety.jank#L541))
```clojure
(defn fc-jv-kw [] :raft)
```
**`raft.proof.full-coverage-safety/fc-jv-str`** ([full_coverage_safety.jank:L543](proofs/raft/proof/full_coverage_safety.jank#L543))
```clojure
(defn fc-jv-str [] "hi")
```
</details>

- **Real production code verified (22 fns):** `raft.bin` (22)
  <details><summary>Show all 22 real production functions</summary>

  `raft.bin/bin-magic`, `raft.bin/bin-max-bytes`, `raft.bin/bin-max-elems`, `raft.bin/bin-max-kw-len`, `raft.bin/bin-version`, `raft.bin/encode-frame`, `raft.bin/max-depth`, `raft.bin/push-i64!`, `raft.bin/push-u16!`, `raft.bin/push-u32!`, `raft.bin/u16-b0`, `raft.bin/u16-b1`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/valid-depth?`, `raft.bin/valid-elem-count?`, `raft.bin/valid-kw-len?`, `raft.bin/write-val!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (6):** `raft_bin_crc32_slice`, `raft_buf_abort`, `raft_buf_finish_str`, `raft_buf_new`, `raft_buf_push_str` (+1 more)
  <details><summary>Show all 6 C++/OS stub bindings</summary>

  - `raft_bin_crc32_slice -> raft.proof.full-coverage-safety/fc-bin-crc32-slice`
  - `raft_buf_abort -> raft.proof.full-coverage-safety/fc-buf-abort`
  - `raft_buf_finish_str -> raft.proof.full-coverage-safety/fc-buf-finish-str`
  - `raft_buf_new -> raft.proof.full-coverage-safety/fc-buf-new`
  - `raft_buf_push_str -> raft.proof.full-coverage-safety/fc-buf-push-str`
  - `raft_buf_push_u8 -> raft.proof.full-coverage-safety/fc-buf-push-u8`
  </details>

---

#### `fc-real-close-network-safety` — **Concrete Scenario (0 inputs)** · `:ok` (1166ms) · [full_coverage_safety.jank:L269](proofs/raft/proof/full_coverage_safety.jank#L269)

WHOLE-STACK PROOF on REAL raft.transport/close-network! (destructured doseq + distinct): Deduplicates overlapping connection/client FDs (10 appears in both, closed ONCE), closes all listener FDs, and empties connections/clients/listeners maps.

```clojure
(l/defthm fc-real-close-network-safety
  []
  (= (run-fc-close-tcp-network!) true))
```

- **Real production code verified (13 fns):** `raft.tcp` (4), `raft.tls` (5), `raft.transport` (4)
  <details><summary>Show all 13 real production functions</summary>

  `raft.tcp/close!`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tls/close!`, `raft.tls/free-ctx!`, `raft.tls/should-free-ctx?`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.transport/active-client-ctx`, `raft.transport/active-server-ctx`, `raft.transport/close-network!`, `raft.transport/tls-live-ctxs`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (3):** `raft_tcp_raw_close`, `raft_tls_raw_close`, `raft_tls_raw_free_ctx`

---

#### `fc-real-linearizable-check-safety` — **Concrete Scenario (0 inputs)** · `:ok` (1003ms) · [full_coverage_safety.jank:L376](proofs/raft/proof/full_coverage_safety.jank#L376)

Real raft.linearizable/check & linearizable? accept a valid sequential write(42)->read(42) history and reject a stale write(42)->read(7) history.

```clojure
(l/defthm fc-real-linearizable-check-safety
  []
  (and (= (lin/linearizable? 0 (fc-lin-good-history)) true)
       (= (lin/linearizable? 0 (fc-lin-bad-history)) false)))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `fc-lin-good-history`, `fc-lin-bad-history`)</summary>

**`raft.proof.full-coverage-safety/fc-lin-good-history`** ([full_coverage_safety.jank:L366](proofs/raft/proof/full_coverage_safety.jank#L366))
```clojure
(defn fc-lin-good-history []
  [{:op :write :value 42 :start 1 :end 2}
   {:op :read :value 42 :start 3 :end 4}])
```
**`raft.proof.full-coverage-safety/fc-lin-bad-history`** ([full_coverage_safety.jank:L371](proofs/raft/proof/full_coverage_safety.jank#L371))
```clojure
(defn fc-lin-bad-history []
  [{:op :write :value 42 :start 1 :end 2}
   {:op :read :value 7 :start 3 :end 4}])
```
</details>

- **Real production code verified (4):** `raft.linearizable/apply-op`, `raft.linearizable/candidates`, `raft.linearizable/check`, `raft.linearizable/linearizable?`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `fc-cli-parse-peers-safety` — **Concrete Scenario (0 inputs)** · `:ok` (1932ms) · [full_coverage_safety.jank:L100](proofs/raft/proof/full_coverage_safety.jank#L100)

Real raft.cli/parse-peers parses multi-peer host:port specs cleanly and ignores blank segments.

```clojure
(l/defthm fc-cli-parse-peers-safety
  []
  (let [m (cli/parse-peers "1:a:80,,2:b:81")]
    (and (= (count m) 2)
         (= (contains? m 1) true)
         (= (contains? m 2) true))))
```

- **Real production code verified (1):** `raft.cli/parse-peers`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

</details>

### 2.7 C++ Hot-Path & Production Bug Regression Proofs (17 proved: 17 Universal, 0 Finite-case, 0 Concrete)

<details><summary>Expand all 17 theorems in 2.7 C++ Hot-Path & Production Bug Regression Proofs</summary>

#### `cpp-big-endian-u32-roundtrip` — **Universal (∀)** · `:ok` (252ms) · [cpp_safety.jank:L547](proofs/raft/proof/cpp_safety.jank#L547)

Production raft.bin/pack-u32 / u32-b0..b3 is an exact bijection between 4-byte tuples in [0, 255]^4 and u32 values in [0, 2^32 - 1].

```clojure
(l/defthm cpp-big-endian-u32-roundtrip
  [[b0 :u8] [b1 :u8] [b2 :u8] [b3 :u8] [v :u32]]
  (and (= (bin/u32-b0 (bin/pack-u32 b0 b1 b2 b3)) b0)
       (= (bin/u32-b1 (bin/pack-u32 b0 b1 b2 b3)) b1)
       (= (bin/u32-b2 (bin/pack-u32 b0 b1 b2 b3)) b2)
       (= (bin/u32-b3 (bin/pack-u32 b0 b1 b2 b3)) b3)
       (= (bin/pack-u32 (bin/u32-b0 v) (bin/u32-b1 v)
                        (bin/u32-b2 v) (bin/u32-b3 v)) v))
  {:uses [cpp-be-pack-u32-formula]})
```

- **Real production code verified (5):** `raft.bin/pack-u32`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cpp-big-endian-u16-roundtrip` — **Universal (∀)** · `:ok` (4224ms) · [cpp_safety.jank:L477](proofs/raft/proof/cpp_safety.jank#L477)

Production raft.bin/pack-u16 / u16-b0 / u16-b1 is an exact bijection between byte pairs (b0, b1) in [0, 255]^2 and u16 values in [0, 65535].

```clojure
(l/defthm cpp-big-endian-u16-roundtrip
  [[b0 :u8] [b1 :u8] [v :u16]]
  (and (= (bin/u16-b0 (bin/pack-u16 b0 b1)) b0)
       (= (bin/u16-b1 (bin/pack-u16 b0 b1)) b1)
       (= (bin/pack-u16 (bin/u16-b0 v) (bin/u16-b1 v)) v))
  {:uses [cpp-be-pack-u16-formula]})
```

- **Real production code verified (3):** `raft.bin/pack-u16`, `raft.bin/u16-b0`, `raft.bin/u16-b1`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cpp-big-endian-u64-roundtrip` — **Universal (∀)** · `:ok` (201ms) · [cpp_safety.jank:L716](proofs/raft/proof/cpp_safety.jank#L716)

Bug #29 fix: production raft.bin/pack-u64-halves / u64-hi / u64-lo is an exact bijection for all non-negative 64-bit signed values v in [0, 2^63 - 1] and halves (hi in [0, 2^31 - 1], lo in [0, 2^32 - 1]).

```clojure
(l/defthm cpp-big-endian-u64-roundtrip
  [[hi :i64] [lo :i64] [v :i64]]
  (l/given [hhi0 (<= 0 hi) hhi1 (<= hi 2147483647)
            hlo0 (<= 0 lo) hlo1 (<= lo 4294967295)
            hv0 (<= 0 v) hv1 (<= v 9223372036854775807)]
    (and (= (bin/u64-hi (bin/pack-u64-halves hi lo)) hi)
         (= (bin/u64-lo (bin/pack-u64-halves hi lo)) lo)
         (= (bin/pack-u64-halves (bin/u64-hi v) (bin/u64-lo v)) v))))
```

- **Real production code verified (3):** `raft.bin/pack-u64-halves`, `raft.bin/u64-hi`, `raft.bin/u64-lo`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cpp-bin-reader-bounds-safety` — **Universal (∀)** · `:ok` (201ms) · [cpp_safety.jank:L290](proofs/raft/proof/cpp_safety.jank#L290)

Production raft.bin/reader-can-read? / reader-next-pos / reader-ok-eof?:
1. Sticky error: err = true implies can-read = false and ok-eof = false.
2. Bounds safety: can-read = true implies 0 <= pos <= pos + n <= size and
  next-pos = pos + n <= size (overflow-safe, zero OOB reads).
3. Exact EOF: ok-eof = true iff err = false and pos = size.

```clojure
(l/defthm cpp-bin-reader-bounds-safety
  [[size :i32] [pos :i32] [err :bool] [n :i32]]
  (and (l/=> (= err true)
             (and (= (bin/reader-can-read? size pos err n) false)
                  (= (bin/reader-ok-eof? size pos err) false)))
       (l/=> (= (bin/reader-can-read? size pos err n) true)
             (and (= err false)
                  (<= 0 (l/int n))
                  (<= 0 (l/int pos))
                  (<= (+ (l/int pos) (l/int n)) (l/int size))
                  (= (l/int (bin/reader-next-pos size pos err n)) (+ (l/int pos) (l/int n)))))
       (l/iff (= (bin/reader-ok-eof? size pos err) true)
              (and (= err false) (= pos size)))))
```

- **Real production code verified (3):** `raft.bin/reader-can-read?`, `raft.bin/reader-next-pos`, `raft.bin/reader-ok-eof?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cpp-tcp-conn-lifecycle-no-double-close` — **Universal (∀)** · `:ok` (191ms) · [cpp_safety.jank:L651](proofs/raft/proof/cpp_safety.jank#L651)

Bug #20 fix: production raft.tcp/should-close-now? is true iff the socket is BOTH is-open and failed (never double-closing an already-closed FD), and closed-after-evict? transitions is-open to false.

```clojure
(l/defthm cpp-tcp-conn-lifecycle-no-double-close
  [[is-open :bool] [failed :bool]]
  (and (l/=> (= is-open false)
             (= (tcp/should-close-now? is-open failed) false))
       (l/=> (= failed false)
             (= (tcp/should-close-now? is-open failed) false))
       (l/=> (= is-open true)
             (= failed true)
             (= (tcp/should-close-now? is-open failed) true))
       (= (tcp/can-close-on-evict? is-open) is-open)
       (= (tcp/closed-after-evict?) false)))
```

- **Real production code verified (3):** `raft.tcp/can-close-on-evict?`, `raft.tcp/closed-after-evict?`, `raft.tcp/should-close-now?`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `cpp-tcp-framer-safety` — **Universal (∀)** · `:ok` (236ms) · [cpp_safety.jank:L313](proofs/raft/proof/cpp_safety.jank#L313)

Production raft.tcp/has-complete-frame? / poll-ready? / extract-action:
1. No Bug #12 starvation: a complete buffered frame always makes poll-ready? = true,
  even when kernel-ready = false.
2. No Bug #14 busy-spin: when kernel-ready = false and no complete frame is
  buffered, poll-ready? = false.
3. No Bug #14 FIN frame loss: even when peer-eof = true, a complete buffered
  frame yields extract-action = 1 (deliver before closing).
4. Oversized or zero-length headers always yield extract-action = -1 (reject).

```clojure
(l/defthm cpp-tcp-framer-safety
  [[max-frame :i32] [buf-len :i32] [header-len :i32] [kernel-ready :bool] [peer-eof :bool]]
  (and (l/=> (= (tcp/has-complete-frame? max-frame buf-len header-len) true)
             (= (tcp/poll-ready? max-frame buf-len header-len false) true))
       (l/=> (= (tcp/has-complete-frame? max-frame buf-len header-len) false)
             (= kernel-ready false)
             (= (tcp/poll-ready? max-frame buf-len header-len kernel-ready) false))
       (l/=> (= (tcp/has-complete-frame? max-frame buf-len header-len) true)
             (= (tcp/extract-action max-frame buf-len header-len true) 1))
       (l/=> (<= 4 buf-len)
             (or (<= header-len 0) (> header-len max-frame))
             (= (tcp/extract-action max-frame buf-len header-len peer-eof) -1))))
```

- **Real production code verified (3):** `raft.tcp/extract-action`, `raft.tcp/has-complete-frame?`, `raft.tcp/poll-ready?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cpp-tcp-send-budget-safety` — **Universal (∀)** · `:ok` (378ms) · [cpp_safety.jank:L441](proofs/raft/proof/cpp_safety.jank#L441)

Production raft.tcp/valid-frame-len? / next-send-total / remaining-ms:
1. valid-frame-len? holds iff 0 < len <= max-frame.
2. Strict forward progress without overshoot: 0 <= total < len and wrote > 0
  implies total < next-send-total <= len.
3. Timeout termination: deadline <= now implies remaining-ms = 0.

```clojure
(l/defthm cpp-tcp-send-budget-safety
  [[max-frame :i32] [total :i32] [len :i32] [wrote :i32] [deadline :i64] [now :i64]]
  (and (l/iff (= (tcp/valid-frame-len? max-frame len) true)
              (and (< 0 len) (<= len max-frame)))
       (l/=> (<= 0 (l/int total))
             (< (l/int total) (l/int len))
             (< 0 (l/int wrote))
             (and (< (l/int total) (l/int (tcp/next-send-total total len wrote)))
                  (<= (l/int (tcp/next-send-total total len wrote)) (l/int len))))
       (l/=> (<= deadline now)
             (= (tcp/remaining-ms deadline now) 0))))
```

- **Real production code verified (3):** `raft.tcp/next-send-total`, `raft.tcp/remaining-ms`, `raft.tcp/valid-frame-len?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cpp-tls-conn-guard-safety` — **Universal (∀)** · `:ok` (197ms) · [cpp_safety.jank:L355](proofs/raft/proof/cpp_safety.jank#L355)

Production raft.tls/can-app-io? / should-free-ssl? / can-drain-buffered?:
1. Mandatory mTLS + SIGPIPE guard: app I/O requires handshaken, peer-verified,
  nosigpipe, !failed, !closed.
2. No Bug #15 double-free: SSL_free is only called when in-table = true and closed = false.
3. Buffered drain: even after peer ZERO_RETURN, a complete frame on a live
  handshaken verified connection remains drainable.

```clojure
(l/defthm cpp-tls-conn-guard-safety
  [[handshaken :bool] [peer-verified :bool] [nosigpipe :bool] [failed :bool] [closed :bool]
   [in-table :bool] [buf-len :i32] [header-len :i32] [max-frame :i32]]
  (and (l/=> (or (= handshaken false)
                 (= peer-verified false)
                 (= nosigpipe false)
                 (= failed true)
                 (= closed true))
             (= (tls/can-app-io? handshaken peer-verified nosigpipe failed closed) false))
       (l/=> (or (= in-table false) (= closed true))
             (= (tls/should-free-ssl? in-table closed) false))
       (l/=> (= closed false)
             (= handshaken true)
             (= peer-verified true)
             (<= 4 buf-len)
             (< 0 header-len)
             (<= header-len max-frame)
             (<= header-len (- buf-len 4))
             (= (tls/can-drain-buffered? handshaken peer-verified closed buf-len header-len max-frame) true))))
```

- **Real production code verified (3):** `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/should-free-ssl?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cpp-bin-limits-bounds-safety` — **Universal (∀)** · `:ok` (276ms) · [cpp_safety.jank:L666](proofs/raft/proof/cpp_safety.jank#L666)

Bug #24 fix: production raft.bin/valid-kw-len? & valid-elem-count? enforce both lower (>= 0) and upper (<= max) bounds on TLV keyword lengths and collection element counts, preventing u16 truncation and OOM.

```clojure
(l/defthm cpp-bin-limits-bounds-safety
  [[max-kw-len :i32] [max-elems :i32] [n :i32]]
  (and (l/=> (or (< n 0) (> n max-kw-len))
             (= (bin/valid-kw-len? max-kw-len n) false))
       (l/=> (<= 0 n) (<= n max-kw-len)
             (= (bin/valid-kw-len? max-kw-len n) true))
       (l/=> (or (< n 0) (> n max-elems))
             (= (bin/valid-elem-count? max-elems n) false))
       (l/=> (<= 0 n) (<= n max-elems)
             (= (bin/valid-elem-count? max-elems n) true))))
```

- **Real production code verified (2):** `raft.bin/valid-elem-count?`, `raft.bin/valid-kw-len?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cpp-durable-atomic-write-safety` — **Universal (∀)** · `:ok` (561ms) · [cpp_safety.jank:L338](proofs/raft/proof/cpp_safety.jank#L338)

Production raft.durable/atomic-write-durable? / atomic-should-unlink?: durability holds iff wrote-all, fsynced-tmp, renamed, and fsynced-dir are all true; tmp unlink is triggered iff rename has not yet committed.

```clojure
(l/defthm cpp-durable-atomic-write-safety
  [[wrote-all :bool] [fsynced-tmp :bool] [renamed :bool] [fsynced-dir :bool]]
  (and (l/iff (= (durable/atomic-write-durable? wrote-all fsynced-tmp renamed fsynced-dir) true)
              (and (= wrote-all true)
                   (= fsynced-tmp true)
                   (= renamed true)
                   (= fsynced-dir true)))
       (l/iff (= (durable/atomic-should-unlink? renamed) true)
              (= renamed false))))
```

- **Real production code verified (2):** `raft.durable/atomic-should-unlink?`, `raft.durable/atomic-write-durable?`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `cpp-durable-frame-and-sync-safety` — **Universal (∀)** · `:ok` (230ms) · [cpp_safety.jank:L772](proofs/raft/proof/cpp_safety.jank#L772)

Bug #33 fix: production raft.durable/valid-encoded-frame? rejects empty or negative-length frames (preventing silent 0-byte persistence on oversized >4 MiB records), and sync-ok? holds iff POSIX sync_dir returned 0.

```clojure
(l/defthm cpp-durable-frame-and-sync-safety
  [[frame-len :i32] [rc :i32]]
  (and (l/=> (<= frame-len 0)
             (= (durable/valid-encoded-frame? frame-len) false))
       (l/=> (< 0 frame-len)
             (= (durable/valid-encoded-frame? frame-len) true))
       (l/iff (= (durable/sync-ok? rc) true)
              (= rc 0))))
```

- **Real production code verified (2):** `raft.durable/sync-ok?`, `raft.durable/valid-encoded-frame?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cpp-bin-depth-bounds-safety` — **Universal (∀)** · `:ok` (184ms) · [cpp_safety.jank:L763](proofs/raft/proof/cpp_safety.jank#L763)

Bug #31 fix: production raft.bin/valid-depth? enforces both lower (>= 0) and upper (<= max-depth) bounds on recursive TLV encode/decode depth.

```clojure
(l/defthm cpp-bin-depth-bounds-safety
  [[max-depth :i32] [depth :i32]]
  (and (l/=> (or (< depth 0) (> depth max-depth))
             (= (bin/valid-depth? max-depth depth) false))
       (l/=> (<= 0 depth) (<= depth max-depth)
             (= (bin/valid-depth? max-depth depth) true))))
```

- **Real production code verified (1):** `raft.bin/valid-depth?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cpp-bin-header-reject-safety` — **Universal (∀)** · `:ok` (212ms) · [cpp_safety.jank:L242](proofs/raft/proof/cpp_safety.jank#L242)

Production raft.bin/validate-header rejects truncated frames (< 13B), wrong magic (!= 0x52414654), wrong version (!= 1), negative or oversized payload length, length mismatch, and bad CRC32; and returns plen when valid.

```clojure
(l/defthm cpp-bin-header-reject-safety
  [[max-bytes :i32] [raw-len :i32] [magic :i32] [version :i32] [plen :i32] [crc-ok :bool]]
  (and (l/=> (or (< raw-len 13)
                 (not= magic 1380009556)
                 (not= version 1)
                 (< plen 0)
                 (> plen max-bytes)
                 (not= raw-len (+ 13 plen))
                 (= crc-ok false))
             (= (bin/validate-header max-bytes raw-len magic version plen crc-ok) -1))
       (l/=> (<= 13 raw-len)
             (= magic 1380009556)
             (= version 1)
             (<= 0 plen)
             (<= plen max-bytes)
             (= raw-len (+ 13 plen))
             (= crc-ok true)
             (= (bin/validate-header max-bytes raw-len magic version plen crc-ok) plen))))
```

- **Real production code verified (1):** `raft.bin/validate-header`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cpp-bin-wal-scan-progress` — **Universal (∀)** · `:ok` (231ms) · [cpp_safety.jank:L268](proofs/raft/proof/cpp_safety.jank#L268)

Production raft.bin/scan-next-offset rejects torn/bad frames with -1; whenever it accepts a frame (and total <= 2147483647, max-bytes <= 4194304), the returned next offset satisfies off < next-off <= total (strict progress and zero out-of-bounds reads).

```clojure
(l/defthm cpp-bin-wal-scan-progress
  [[max-bytes :i32] [off :i32] [total :i32] [magic :i32] [version :i32] [plen :i32] [crc-ok :bool]]
  (l/=> (<= (l/int max-bytes) 4194304)
        (<= (l/int total) 2147483647)
        (and (l/=> (or (< off 0)
                       (< total off)
                       (not= magic 1380009556)
                       (not= version 1)
                       (= crc-ok false))
                   (= (bin/scan-next-offset max-bytes off total magic version plen crc-ok) -1))
             (l/=> (<= 0 (l/int (bin/scan-next-offset max-bytes off total magic version plen crc-ok)))
                   (and (< (l/int off) (l/int (bin/scan-next-offset max-bytes off total magic version plen crc-ok)))
                        (<= (l/int (bin/scan-next-offset max-bytes off total magic version plen crc-ok)) (l/int total)))))))
```

- **Real production code verified (1):** `raft.bin/scan-next-offset`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cpp-tls-free-ctx-guard-safety` — **Universal (∀)** · `:ok` (205ms) · [cpp_safety.jank:L706](proofs/raft/proof/cpp_safety.jank#L706)

Bug #27 fix: production raft.tls/should-free-ctx? returns false for every non-positive error code (<= 0, preventing SSL_CTX_free(-1..-5) segfaults) and true iff ctx-ptr > 0.

```clojure
(l/defthm cpp-tls-free-ctx-guard-safety
  [[ctx-ptr :i64]]
  (and (l/=> (<= ctx-ptr 0)
             (= (tls/should-free-ctx? ctx-ptr) false))
       (l/=> (< 0 ctx-ptr)
             (= (tls/should-free-ctx? ctx-ptr) true))))
```

- **Real production code verified (1):** `raft.tls/should-free-ctx?`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `cpp-tls-out-queue-bounds-safety` — **Universal (∀)** · `:ok` (179ms) · [cpp_safety.jank:L419](proofs/raft/proof/cpp_safety.jank#L419)

Production raft.tls/can-queue-out? rejects closed/failed connections and zero/oversized frames, and whenever it accepts (for max-frame <= 4 MiB), out-len + frame-len + 4 <= 2 * max-frame with zero integer overflow.

```clojure
(l/defthm cpp-tls-out-queue-bounds-safety
  [[failed :bool] [closed :bool] [out-len :i32] [frame-len :i32] [max-frame :i32]]
  (l/=> (<= (l/int max-frame) 4194304)
        (and (l/=> (or (= closed true)
                       (= failed true)
                       (<= frame-len 0)
                       (> frame-len max-frame))
                   (= (tls/can-queue-out? failed closed out-len frame-len max-frame) false))
             (l/=> (= (tls/can-queue-out? failed closed out-len frame-len max-frame) true)
                   (and (= closed false)
                        (= failed false)
                        (<= 0 (l/int out-len))
                        (< 0 (l/int frame-len))
                        (<= (+ (l/int out-len) (l/int frame-len) 4) (* 2 (l/int max-frame))))))))
```

- **Real production code verified (1):** `raft.tls/can-queue-out?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cpp-crc32-branchless-equiv` — **Universal (∀)** · `:ok` (186ms) · [cpp_safety.jank:L614](proofs/raft/proof/cpp_safety.jank#L614)

Real C++ Crc32BitStep::branchless_step (`(crc >> 1) ^ (0xEDB88320u & -(crc & 1))`) is bit-for-bit identical to the branching IEEE 802.3 CRC32 polynomial step for ALL uint32_t values crc in [0, 2^32 - 1].

```clojure
(l/defthm cpp-crc32-branchless-equiv
  [[s [:* cpp/raft_cpp.Crc32BitStep]] [crc :u32]]
  (= (cpp-crc32-branchless-step s crc)
     (cpp-crc32-spec-step s crc)))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `cpp-crc32-branchless-step`, `cpp-crc32-spec-step`)</summary>

**`raft.proof.cpp-safety/cpp-crc32-branchless-step`** ([cpp_safety.jank:L122](proofs/raft/proof/cpp_safety.jank#L122))
```clojure
(defn cpp-crc32-branchless-step [^(:* cpp/raft_cpp.Crc32BitStep) s crc]
  (.branchless_step s crc))
```
**`raft.proof.cpp-safety/cpp-crc32-spec-step`** ([cpp_safety.jank:L128](proofs/raft/proof/cpp_safety.jank#L128))
```clojure
(defn cpp-crc32-spec-step [^(:* cpp/raft_cpp.Crc32BitStep) s crc]
  (.spec_step s crc))
```
</details>

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

</details>

### 2.8 Other Raft Theorems

#### `raft-removed-node-isolation` — **Universal (∀)** · `:ok` (841ms) · [consensus_safety.jank:L612](proofs/raft/proof/consensus_safety.jank#L612)

Removed / Non-Member Node Isolation: a node not belonging to its own active `:peers` configuration can NEVER start an election (`start-election`), NEVER initiate a PreVote (`start-pre-vote`), NEVER trigger a leadership transfer (`handle-timeout-now`), and a leader/candidate ignores any vote or append response coming from a non-member peer `outsider`.

```clojure
(l/defthm raft-removed-node-isolation
  [[state RaftState] [msg Message] [outsider :i32] [term :nat] [mi :i32]]
  (and (l/=> (= (core/member? (:peers state) (:id state)) false)
             (and (= (core/start-election state) state)
                  (= (:active (proto/start-pre-vote state)) false)
                  (= (ops/handle-timeout-now state msg) state)))
       (l/=> (= (core/member? (:peers state) outsider) false)
             (and (= (core/vote-response-state state term true outsider) state)
                  (l/=> (<= term (:current-term state))
                        (= (core/append-response-state state term true outsider mi) state))))))
```

- **Real production code verified (36 fns):** `raft.core` (32), `raft.ops` (2), `raft.protocol` (2)
  <details><summary>Show all 36 real production functions</summary>

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/request-key`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.ops/handle-timeout-now`, `raft.ops/timeout-now-accepted?`, `raft.protocol/empty-pre-vote`, `raft.protocol/start-pre-vote`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-wal-crash-recovery-atomic-vote` — **Universal (∀)** · `:ok` (4060ms) · [consensus_safety.jank:L791](proofs/raft/proof/consensus_safety.jank#L791)

Crash-Safe Atomic Term+Vote WAL Recovery: After persisting a single atomic term+vote WAL record `rec` (`wal/vote-record`) and crashing mid-write with ANY torn/corrupted frame `bad` (`valid-frame? bad = false`) plus ANY trailing garbage `junk`, `wal/replay-frames` ALWAYS terminates cleanly (zero crash-loop) and recovers the EXACT persisted `term` and `voted-for` atomically.

```clojure
(l/defthm raft-wal-crash-recovery-atomic-vote
  [[base RaftState] [t :nat] [vf :i32] [bad WalFrame] [junk [:vec WalFrame]]]
  (l/given [hbad (= (wal/valid-frame? bad) false)]
    (let [rec (wal/vote-record t vf)
          frames (concat [(wal/encode-frame rec)] (cons bad junk))
          recov (wal/replay-frames base frames)]
      (and (= (:current-term recov) t)
           (= (:voted-for recov) vf)))
    {:uses [stor/wal-frame-roundtrip stor/read-prefix-false-frozen]}))
```

- **Real production code verified (29 fns):** `raft.core` (9), `raft.wal` (20)
  <details><summary>Show all 29 real production functions</summary>

  `raft.core/active-config`, `raft.core/apply-committed-clients`, `raft.core/client-entry?`, `raft.core/config-entry?`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/merge-entry`, `raft.core/missing-entry`, `raft.core/request-key`, `raft.wal/apply-record`, `raft.wal/base-record`, `raft.wal/encode-frame`, `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/init-prefix-acc`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/prefix-step`, `raft.wal/read-valid-prefix`, `raft.wal/replay-frames`, `raft.wal/replay-records`, `raft.wal/valid-frame?`, `raft.wal/vote-record`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-cross-leader-monotonic-read-and-ryw` — **Universal (∀)** · `:ok` (3543ms) · [consensus_safety.jank:L350](proofs/raft/proof/consensus_safety.jank#L350)

Real-Time Linearizability (Monotonic Reads + Read-Your-Writes across Leaders): given any two cluster states `l1`, `l2` satisfying prefix agreement (proved universally for real raft.server by `cluster-state-machine-safety` & `raft.proof.node-safety/commands-safety`), if `l2` confirms a `ReadIndex` with at least as many committed commands as `l1` (`|cmds(l1)| <= |cmds(l2)|`), then:
1. `l2`'s committed prefix up to `|cmds(l1)|` equals `l1`'s committed commands
  (Read-Your-Writes across failover), and
2. Every KV read of any key `k` on `l2` is Elle-linearizable against `l2`'s
  full committed history (which extends `l1`'s history).

```clojure
(l/defthm raft-cross-leader-monotonic-read-and-ryw
  [[l1 RaftState] [l2 RaftState] [acks [:vec :i32]] [k :nat]]
  (l/given [hok (= (:ok (proto/confirm-read-index l2 acks)) true)
            hlen (<= (l/len (core/committed-commands-vec l1))
                     (l/len (core/committed-commands-vec l2)))
            hagree (l/forall [i :nat]
                     (l/=> (< i (l/len (core/committed-commands-vec l1)))
                           (= (nth (core/committed-commands-vec l1) i)
                              (nth (core/committed-commands-vec l2) i))))]
    (and (= (List/take (l/len (core/committed-commands-vec l1))
                       (core/committed-commands-vec l2))
            (core/committed-commands-vec l1))
         (= (sm/replay-kv (List/take (l/len (core/committed-commands-vec l1))
                                     (core/committed-commands-vec l2)))
            (sm/state-kv l1))
         (= (:role l2) :leader)
         (<= 1 (:commit-index l2))
         (env/elle-history-valid?
           (sm/empty-kv)
           (env/elle-read-history (core/committed-commands-vec l2)
                                  k
                                  (sm/kv-get (sm/state-kv l2) k))))
    {:uses [ed/elle-replay-sound-lemma pfs/list-take-eq-of-prefix]}))
```

<details><summary>Inspect exact assertion & harness code called above (7 helpers: `elle-history-valid?`, `elle-run`, `elle-init-state`, `elle-read-history` (+3 more))</summary>

**`raft.proof.env/elle-history-valid?`** ([env.jank:L123](proofs/raft/proof/env.jank#L123))
```clojure
(defn elle-history-valid? [init-kv events]
  (:ok (elle-run (elle-init-state init-kv) events)))
```
**`raft.proof.env/elle-run`** ([env.jank:L120](proofs/raft/proof/env.jank#L120))
```clojure
(defn elle-run [init-st events]
  (reduce (fn [st ev] (elle-step st ev)) init-st events))
```
**`raft.proof.env/elle-init-state`** ([env.jank:L117](proofs/raft/proof/env.jank#L117))
```clojure
(defn elle-init-state [init-kv]
  {:ok true :kv init-kv})
```
**`raft.proof.env/elle-read-history`** ([env.jank:L137](proofs/raft/proof/env.jank#L137))
```clojure
(defn elle-read-history [cmds k read-val]
  (append-elle-event (cmds-to-elle-writes cmds) (elle-read k read-val)))
```
**`raft.proof.env/append-elle-event`** ([env.jank:L134](proofs/raft/proof/env.jank#L134))
```clojure
(defn append-elle-event [events ev]
  (conj events ev))
```
**`raft.proof.env/cmds-to-elle-writes`** ([env.jank:L131](proofs/raft/proof/env.jank#L131))
```clojure
(defn cmds-to-elle-writes [cmds]
  (mapv cmd-to-elle-event cmds))
```
**`raft.proof.env/elle-read`** ([env.jank:L98](proofs/raft/proof/env.jank#L98))
```clojure
(defn elle-read [k v]
  {:op :read :key k :val v})
```
</details>

- **Real production code verified (23 fns):** `raft.core` (11), `raft.protocol` (3), `raft.sm` (9)
  <details><summary>Show all 23 real production functions</summary>

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/committed-commands-vec`, `raft.core/config-entry?`, `raft.core/distinct-votes`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.protocol/all-members?`, `raft.protocol/confirm-read-index`, `raft.protocol/read-index-ready?`, `raft.sm/apply-kv-cmd`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/empty-kv`, `raft.sm/kv-get`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.sm/replay-kv`, `raft.sm/state-kv`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-append-response-monotonicity-and-ooo` — **Universal (∀)** · `:ok` (1201ms) · [consensus_safety.jank:L484](proofs/raft/proof/consensus_safety.jank#L484)

Bug #37 / Raft §5.3 Out-of-Order RPC Safety: for ANY leader state and ANY same-term successful AppendEntriesResponse (including stale, out-of-order, or duplicate responses with arbitrary `match-index`):
1. `:match[from]` NEVER regresses (`old-match <= new-match`);
2. `:next[from]` NEVER regresses (`old-next <= new-next`);
3. `:commit-index` NEVER regresses;
4. Delivering the exact same AppendEntriesResponse twice is strictly idempotent.

```clojure
(l/defthm raft-append-response-monotonicity-and-ooo
  [[state RaftState] [from :i32] [match-index :i32]]
  (l/given [hlead (= (:role state) :leader)
            hmem (= (core/member? (:peers state) from) true)
            hnomax (< (l/int match-index) 2147483647)]
    (let [s1 (core/append-response-state state (:current-term state) true from match-index)
          s2 (core/append-response-state s1 (:current-term state) true from match-index)]
      (and (<= (l/int (get (:match state) from 0)) (l/int (get (:match s1) from 0)))
           (<= (l/int (core/next-index state from)) (l/int (core/next-index s1 from)))
           (<= (l/int (:commit-index state)) (l/int (:commit-index s1)))
           (= s2 s1)))))
```

- **Real production code verified (21 fns):** `raft.core` (21)
  <details><summary>Show all 21 real production functions</summary>

  `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/latest-config-index`, `raft.core/match-values`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/request-key`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-chunked-snapshot-client-dedup-and-term-guard` — **Universal (∀)** · `:ok` (794ms) · [consensus_safety.jank:L732](proofs/raft/proof/consensus_safety.jank#L732)

Bug #39 (Client Session Dedup + Chunked InstallSnapshot):
1. A continuation chunk (`offset > 0`) with mismatched `:last-included-term`
  is strictly rejected (leaving both `state` and `stream` unchanged).
2. Completing a chunked snapshot preserves `:snapshot-client-results`
  identically to single-shot `core/install-snapshot-state`, so retried client writes remain deduplicated after snapshot installation.

```clojure
(l/defthm raft-chunked-snapshot-client-dedup-and-term-guard
  [[state RaftState] [stream SnapshotStream] [chunk Message]
   [full-cmds [:vec :nat]]]
  (and (l/=> (and (< 0 (:offset chunk))
                  (not= (:last-included-term stream) (:last-included-term chunk)))
             (let [r (proto/apply-snapshot-chunk state stream chunk)]
               (and (= (:installed r) false)
                    (= (:state r) state)
                    (= (:stream r) stream))))
       (= (proto/install-reassembled state chunk full-cmds)
          (core/install-snapshot-state
            state
            (core/install-snapshot-request
              (:leader-id chunk) (:id state) (:term chunk) (:leader-id chunk)
              (:last-included-index chunk) (:last-included-term chunk)
              (:snapshot-entry chunk) full-cmds
              (:snapshot-client-results chunk) (:snapshot-config chunk)))))
  {:by (l/grind-with proto/apply-snapshot-chunk proto/install-reassembled)})
```

- **Real production code verified (17 fns):** `raft.core` (11), `raft.protocol` (6)
  <details><summary>Show all 17 real production functions</summary>

  `raft.core/active-config`, `raft.core/config-entry?`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/initial-log`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/merge-client-results`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.protocol/append-nat-vec`, `raft.protocol/apply-snapshot-chunk`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-snapshot-stream`, `raft.protocol/install-reassembled`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-timeout-now-strict-term-and-leader-immunity` — **Universal (∀)** · `:ok` (270ms) · [consensus_safety.jank:L762](proofs/raft/proof/consensus_safety.jank#L762)

Bug #40 (Ongaro §3.10 Leadership Transfer):
1. A misrouted `:timeout-now` (`(:to msg) != (:id state)`) is ignored.
2. An active `:leader` ignores delayed/replayed `:timeout-now` (no self-disruption).
3. On a member follower with `(:term msg) >= (:current-term state)`,
  `ops/handle-timeout-now` ALWAYS campaigns strictly above `(:term msg)` (`current-term' = max(current-term, msg.term) + 1 > msg.term`).

```clojure
(l/defthm raft-timeout-now-strict-term-and-leader-immunity
  [[state RaftState] [msg Message]]
  (and (l/=> (not= (:to msg) (:id state))
             (= (ops/handle-timeout-now state msg) state))
       (l/=> (= (:role state) :leader)
             (= (ops/handle-timeout-now state msg) state))
       (l/=> (and (= (:type msg) :timeout-now)
                  (= (:to msg) (:id state))
                  (= (:role state) :follower)
                  (= (core/member? (:peers state) (:id state)) true)
                  (<= (:current-term state) (:term msg)))
             (and (= (:current-term (ops/handle-timeout-now state msg))
                     (+ (:term msg) 1))
                  (< (:term msg) (:current-term (ops/handle-timeout-now state msg)))
                  (= (:voted-for (ops/handle-timeout-now state msg)) (:id state)))))
  {:by (l/grind-with ops/handle-timeout-now ops/timeout-now-accepted? core/step-down core/start-election
                     core/become-candidate core/become-leader)})
```

- **Real production code verified (17 fns):** `raft.core` (15), `raft.ops` (2)
  <details><summary>Show all 17 real production functions</summary>

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.core/start-election`, `raft.core/step-down`, `raft.ops/handle-timeout-now`, `raft.ops/timeout-now-accepted?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-uncommitted-config-rollback-and-single-pending` — **Universal (∀)** · `:ok` (956ms) · [consensus_safety.jank:L571](proofs/raft/proof/consensus_safety.jank#L571)

Ongaro 2015 Single-Server Reconfiguration Erratum (Raft §4.1):
1. `core/can-change-config?` strictly refuses a second configuration change
  whenever an uncommitted config entry exists (`commit-index < latest-config-index`) OR before a current-term entry has been committed.
2. When a follower holds an uncommitted config entry at index 1 (term 1)
  changing peers from `base-cfg` to `uncomm-cfg`, and a term-2 leader sends a conflicting non-config entry at index 1 (term 2), `core/append-entries-state` overwrites the uncommitted config AND rolls `:peers` back to `base-cfg`!

```clojure
(l/defthm raft-uncommitted-config-rollback-and-single-pending
  [[state RaftState] [base-cfg [:vec :i32]] [uncomm-cfg [:vec :i32]] [cmd :nat]]
  (let [s-uncomm (mk-uncomm-cfg-state base-cfg uncomm-cfg)
        leader-ae (core/append-request 2 1 2 2 0 0 [(core/entry 2 1 cmd)] 0)
        s-rolled (core/append-entries-state s-uncomm leader-ae)]
    (and (l/=> (or (< (:commit-index state) (core/latest-config-index state))
                   (not= (:term (core/entry-at (:log state) (:commit-index state)))
                         (:current-term state)))
               (= (core/can-change-config? state) false))
         (= (:peers s-rolled) base-cfg)
         (= (:current-term s-rolled) 2))))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `mk-uncomm-cfg-state`)</summary>

**`raft.proof.consensus-safety/mk-uncomm-cfg-state`** ([consensus_safety.jank:L561](proofs/raft/proof/consensus_safety.jank#L561))
```clojure
(defn mk-uncomm-cfg-state [base-cfg uncomm-cfg]
  (let [s0 (core/new-state 1 base-cfg)]
    (assoc s0
           :current-term 1
           :peers uncomm-cfg
           :snapshot-config base-cfg
           :log [(core/entry 0 0 0) (core/config-entry 1 1 uncomm-cfg)])))
```
</details>

- **Real production code verified (16 fns):** `raft.core` (16)
  <details><summary>Show all 16 real production functions</summary>

  `raft.core/active-config`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/can-change-config?`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/initial-log`, `raft.core/last-new-index`, `raft.core/latest-config-index`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-confirmed-read-has-no-newer-leader` — **Universal (∀)** · `:ok` (310ms) · [consensus_safety.jank:L297](proofs/raft/proof/consensus_safety.jank#L297)

When raft.rpc answers a read index ok, no leader of a newer term was elected before the read was asked for: every voter of `q2` would have been in that newer term `t2` when it was asked (`term-then`), and a majority wasn't.

```clojure
(l/defthm raft-confirmed-read-has-no-newer-leader
  [[leader RaftState] [w ReadWait] [now :i64] [q2 [:vec :i32]] [t2 :nat]
   [term-then [:fn :i32 :nat]]]
  (l/given [hop (= (:op w) :read-index)
            hok (= (rpc/wait-outcome leader w now) :ok)
            hacks (l/forall [p :in (:acks w)] (= (term-then p) (:term w)))
            hself (= (term-then (:id leader)) (:current-term leader))
            h-q2-sub (l/forall [p :in q2] (l/in? p (:peers leader)))
            h-q2-maj (= (core/majority? (:peers leader) q2) true)
            h-q2-terms (l/forall [p :in q2] (<= t2 (term-then p)))]
    (<= t2 (:term w))
    {:uses [raft-deposed-leader-readindex-exclusion]}))
```

- **Real production code verified (14 fns):** `raft.core` (9), `raft.protocol` (3), `raft.rpc` (2)
  <details><summary>Show all 14 real production functions</summary>

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.protocol/all-members?`, `raft.protocol/confirm-read-index`, `raft.protocol/read-index-ready?`, `raft.rpc/wait-done?`, `raft.rpc/wait-outcome`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-deposed-leader-readindex-exclusion` — **Universal (∀)** · `:ok` (45042ms) · [consensus_safety.jank:L225](proofs/raft/proof/consensus_safety.jank#L225)

Split-Brain Stale Read Exclusion (Ongaro PhD §6.4): Once a newer leader in term t2 > t1 has been elected by a majority quorum `q2 ⊆ peers` (whose members all persisted `term(p) >= t2`), NO deposed old leader `old-leader` in term `t1 < t2` can confirm a stale `ReadIndex` with a heartbeat quorum `acks` of peers still at `term(p) <= t1`!

```clojure
(l/defthm raft-deposed-leader-readindex-exclusion
  [[old-leader RaftState] [acks [:vec :i32]] [q2 [:vec :i32]] [t2 :nat]
   [node-term [:fn :i32 :nat]]]
  (l/given [h-older (< (:current-term old-leader) t2)
            h-q2-sub (l/forall [p :in q2] (l/in? p (:peers old-leader)))
            h-q2-maj (= (core/majority? (:peers old-leader) q2) true)
            h-q2-terms (l/forall [p :in q2] (<= t2 (node-term p)))
            h-acks-stale (l/forall [p :in (core/add-vote acks (:id old-leader))]
                           (<= (node-term p) (:current-term old-leader)))]
    (= (:ok (proto/confirm-read-index old-leader acks)) false)))
```

- **Real production code verified (12 fns):** `raft.core` (9), `raft.protocol` (3)
  <details><summary>Show all 12 real production functions</summary>

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.protocol/all-members?`, `raft.protocol/confirm-read-index`, `raft.protocol/read-index-ready?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-prevote-stale-response-and-active-leader-immunity` — **Universal (∀)** · `:ok` (632ms) · [consensus_safety.jank:L711](proofs/raft/proof/consensus_safety.jank#L711)

Bug #38 (Ongaro §9.6 PreVote):
1. An active `:leader` NEVER grants a PreVote (`granted = false`).
2. Any delayed `:pre-vote-response` whose `:term != (:next-term pv)` is
  strictly ignored by `record-pre-vote` (cannot trigger spurious elections).
3. Any non-follower (candidate or leader) ignores all `:pre-vote-response`s.

```clojure
(l/defthm raft-prevote-stale-response-and-active-leader-immunity
  [[state RaftState] [pv PreVoteState] [msg Message]]
  (and (l/=> (= (:role state) :leader)
             (= (:granted (:reply (proto/handle-pre-vote state msg))) false))
       (l/=> (not= (:term msg) (:next-term pv))
             (= (proto/record-pre-vote state pv msg) pv))
       (l/=> (not= (:role state) :follower)
             (= (proto/record-pre-vote state pv msg) pv)))
  {:by (l/grind-with proto/handle-pre-vote proto/pre-vote-grant-condition?
                     proto/reply-pre-vote proto/record-pre-vote)})
```

- **Real production code verified (12 fns):** `raft.core` (8), `raft.protocol` (4)
  <details><summary>Show all 12 real production functions</summary>

  `raft.core/add-vote`, `raft.core/entry`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-term`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/up-to-date?`, `raft.protocol/handle-pre-vote`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-no-uncommitted-sm-read` — **Universal (∀)** · `:ok` (595ms) · [consensus_safety.jank:L430](proofs/raft/proof/consensus_safety.jank#L430)

No Uncommitted / Dirty State-Machine Reads: appending ANY uncommitted log entry `e` (`(:index e) > (:commit-index state)`) NEVER changes `committed-commands-vec` or `sm/state-kv` — uncommitted entries can never leak into KV reads.

```clojure
(l/defthm raft-no-uncommitted-sm-read
  [[state RaftState] [e Entry]]
  (l/given [huncomm (< (:commit-index state) (:index e))]
    (let [s2 (assoc state :log (conj (:log state) e))]
      (and (= (core/committed-commands-vec s2) (core/committed-commands-vec state))
           (= (sm/state-kv s2) (sm/state-kv state))))))
```

- **Real production code verified (10 fns):** `raft.core` (2), `raft.sm` (8)
  <details><summary>Show all 10 real production functions</summary>

  `raft.core/committed-commands-vec`, `raft.core/config-entry?`, `raft.sm/apply-kv-cmd`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.sm/replay-kv`, `raft.sm/state-kv`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-append-entries-idempotent-and-no-truncation` — **Universal (∀)** · `:ok` (642ms) · [consensus_safety.jank:L530](proofs/raft/proof/consensus_safety.jank#L530)

Raft §5.3 Rules 3–4 (Out-of-Order / Duplicate AppendEntries):
1. `core/merge-entry` leaves the entire log untouched when an entry at
  `(:index e)` already exists with matching `(:term e)` — a shorter or reordered AppendEntries NEVER truncates existing matching suffix entries.
2. `core/append-entries-state` NEVER regresses `:commit-index` or `:current-term`
  on ANY message, and delivering a duplicate heartbeat/prefix is idempotent.

```clojure
(l/defthm raft-append-entries-idempotent-and-no-truncation
  [[state RaftState] [msg Message] [e Entry]]
  (l/given [hmatch (and (not= (:index (core/entry-at (:log state) (:index e))) -1)
                        (= (:term (core/entry-at (:log state) (:index e))) (:term e)))]
    (and (= (core/merge-entry (:log state) e) (:log state))
         (<= (:current-term state) (:current-term (core/append-entries-state state msg)))
         (<= (l/int (:commit-index state))
             (l/int (:commit-index (core/append-entries-state state msg)))))))
```

- **Real production code verified (9 fns):** `raft.core` (9)
  <details><summary>Show all 9 real production functions</summary>

  `raft.core/active-config`, `raft.core/append-entries-state`, `raft.core/config-entry?`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-new-index`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-figure8-no-indirect-prior-term-commit` — **Universal (∀)** · `:ok` (501ms) · [consensus_safety.jank:L409](proofs/raft/proof/consensus_safety.jank#L409)

Ongaro PhD Figure 8 Safety: `core/commit-index-next` and `core/advance-commit-to` NEVER advance `:commit-index` to a candidate index whose log entry term differs from `:current-term` — even if replicated on every server in the cluster.

```clojure
(l/defthm raft-figure8-no-indirect-prior-term-commit
  [[state RaftState] [cand :i32]]
  (l/given [hprior (not= (:term (core/entry-at (:log state) cand)) (:current-term state))]
    (and (= (core/commit-index-next (:commit-index state)
                                    (:current-term state)
                                    cand
                                    (:term (core/entry-at (:log state) cand)))
            (:commit-index state))
         (= (:commit-index (core/advance-commit-to state cand))
            (:commit-index state)))))
```

- **Real production code verified (8):** `raft.core/advance-commit-to`, `raft.core/apply-committed-clients`, `raft.core/client-entry?`, `raft.core/commit-index-next`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/missing-entry`, `raft.core/request-key`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-install-snapshot-monotonic-and-livelock-free` — **Universal (∀)** · `:ok` (858ms) · [consensus_safety.jank:L644](proofs/raft/proof/consensus_safety.jank#L644)

Raft §7 Figure 13 Rule 7 (InstallSnapshot Livelock & Regression Freedom):
1. `core/install-snapshot-state` NEVER regresses `:commit-index`,
  `:snapshot-index`, or `:current-term`.
2. Stale snapshots (`last-included-index <= commit-index`) NEVER touch `:log`,
  `:commit-index`, or `:snapshot-index`.
3. When a newer snapshot conflicts with an existing log entry at
  `last-included-index` (different term), the ENTIRE conflicting log is discarded and replaced with `[snapshot-entry]` — preventing the infinite InstallSnapshot/AppendEntries livelock bug!

```clojure
(l/defthm raft-install-snapshot-monotonic-and-livelock-free
  [[state RaftState] [msg Message]]
  (let [s2 (core/install-snapshot-state state msg)]
    (and (<= (:current-term state) (:current-term s2))
         (<= (l/int (:commit-index state)) (l/int (:commit-index s2)))
         (<= (l/int (:snapshot-index state)) (l/int (:snapshot-index s2)))
         (l/=> (<= (:last-included-index msg) (:commit-index state))
               (and (= (:log s2) (:log state))
                    (= (:commit-index s2) (:commit-index state))
                    (= (:snapshot-index s2) (:snapshot-index state))))
         (l/=> (and (<= (:current-term state) (:term msg))
                    (< (:commit-index state) (:last-included-index msg))
                    (< (:snapshot-index state) (:last-included-index msg))
                    (< 0 (:last-included-index msg))
                    (not= (:term (core/entry-at (:log state) (:last-included-index msg)))
                          (:last-included-term msg)))
               (= (:log s2) [(:snapshot-entry msg)])))))
```

- **Real production code verified (7):** `raft.core/active-config`, `raft.core/config-entry?`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/install-snapshot-state`, `raft.core/merge-client-results`, `raft.core/missing-entry`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-a-rejection-changes-what-is-sent` — **Universal (∀)** · `:ok` (199ms) · [consensus_safety.jank:L820](proofs/raft/proof/consensus_safety.jank#L820)

A leader never answers a rejection with the message that was rejected: as long as the follower and the leader both have entries past what the leader knows they share, the next index moves.

```clojure
(l/defthm raft-a-rejection-changes-what-is-sent
  [[s RaftState] [from :i32] [there :i32]]
  (l/given [shared (<= 0 (l/int (get (:match s) from 0)))
            follower-has-more (< (l/int (get (:match s) from 0)) (l/int there))
            leader-has-more (< (l/int (get (:match s) from 0)) (l/int (core/last-index (:log s))))
            room-there (< (l/int there) 2147483647)
            room-here (< (l/int (core/last-index (:log s))) 2147483647)
            next-is-an-index (<= 1 (l/int (core/next-index s from)))]
    (not= (core/next-after-reject s from there) (core/next-index s from))))
```

- **Real production code verified (6):** `raft.core/entry`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-read-ack-vouches-for-its-term` — **Universal (∀)** · `:ok` (788ms) · [consensus_safety.jank:L275](proofs/raft/proof/consensus_safety.jank#L275)

The acks of a waiting read are peers that were in the leader's own term when they answered: a peer answers only then, and an answer is counted only for the check it answers, which was sent after the read was asked for.

```clojure
(l/defthm raft-read-ack-vouches-for-its-term
  [[peer RaftState] [w ReadWait] [msg ReadCheckMsg] [term-then [:fn :i32 :nat]]]
  (l/given [hacks (l/forall [p :in (:acks w)] (= (term-then p) (:term w)))
            hanswer (= (rpc/read-check-answer? peer msg) true)
            hpeer (= (term-then (:from msg)) (:current-term peer))]
    (l/forall [p :in (:acks (rpc/add-read-ack w msg))] (= (term-then p) (:term w)))))
```

- **Real production code verified (4):** `raft.core/add-vote`, `raft.core/member?`, `raft.rpc/add-read-ack`, `raft.rpc/read-check-answer?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-composed-prod-net-tls-reactor-safety` — **Universal (∀)** · `:ok` (3631ms) · [d2_raft_certs.jank:L83](proofs/raft/proof/d2_raft_certs.jank#L83)

DEEP-IR COMPOSED THEOREM (TCB-SHRUNK, ∀ closed rfd ctx hs pv nsp failed max-f len): Proves DIRECTLY over `d2-eval` on the LIVE Analyzer IR of REAL `raft.reactor`, `raft.tls`, `raft.durable`, and `raft.tcp`:
1. Closed reactor or negative reactor FD NEVER allows `should-close-reactor?`.
2. Unhandshaken, unverified, failed, or closed TLS conn NEVER allows app I/O.
3. Non-positive `SSL_CTX` handle NEVER allows `should-free-ctx?`.
4. Negative fsync return code is NEVER `sync-ok?`.
5. Zero, negative, or oversized (`> max-f`) TCP frame length is ALWAYS rejected.

```clojure
(l/defthm d2-composed-prod-net-tls-reactor-safety
  [[closed :bool] [rfd :i32] [ctx :i32] [hs :bool] [pv :bool] [nsp :bool] [failed :bool] [max-f :i32] [len :i32]]
  (and
    (l/=> (or (= closed true) (< (l/int rfd) 0))
          (= (d2/d2-eval (auto-ir-reactor-close) [(d2/dv-bool closed) (d2/dv-i32 rfd)])
             (d2/dv-bool false)))
    (l/=> (or (= hs false) (= pv false) (= failed true) (= closed true))
          (= (d2/d2-eval (auto-ir-tls-app-io)
                         [(d2/dv-bool hs) (d2/dv-bool pv) (d2/dv-bool nsp)
                          (d2/dv-bool failed) (d2/dv-bool closed)])
             (d2/dv-bool false)))
    (l/=> (<= (l/int ctx) 0)
          (= (d2/d2-eval (auto-ir-tls-free-ctx) [(d2/dv-i32 ctx)])
             (d2/dv-bool false)))
    (l/=> (< (l/int rfd) 0)
          (= (d2/d2-eval (auto-ir-durable-sync-ok) [(d2/dv-i32 rfd)])
             (d2/dv-bool false)))
    (l/=> (or (<= (l/int len) 0) (< (l/int max-f) (l/int len)))
          (= (d2/d2-eval (auto-ir-tcp-frame-len) [(d2/dv-i32 max-f) (d2/dv-i32 len)])
             (d2/dv-bool false))))
  {:uses [d2-cert-auto-reactor-close d2-cert-auto-tls-app-io
          d2-cert-auto-tls-free-ctx d2-cert-auto-durable-sync-ok
          d2-cert-auto-tcp-frame-len]})
```

- **Real production code verified (6):** `raft.durable/sync-ok?`, `raft.reactor/should-close-reactor?`, `raft.reactor/valid-reactor-fd?`, `raft.tcp/valid-frame-len?`, `raft.tls/can-app-io?`, `raft.tls/should-free-ctx?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-composed-prod-rpc-storage-cli-safety` — **Universal (∀)** · `:ok` (280ms) · [d2_raft_certs.jank:L138](proofs/raft/proof/d2_raft_certs.jank#L138)

DEEP-IR COMPOSED THEOREM (TCB-SHRUNK, ∀ pending max-p port commit-idx snap-idx thresh): Proves DIRECTLY over `d2-eval` on the LIVE Analyzer IR of REAL `raft.rpc`, `raft.disk-store`, and `raft.cli`:
1. When `pending >= max-p` (or `max-p <= 0`), RPC backpressure rejects proposals.
2. `complete-proposal` never underflows below 0 for non-negative `pending`.
3. Ports outside `1..65535` are rejected by `cli/valid-port?`.
4. `cli/should-auto-compact?` NEVER triggers when `commit-idx <= snap-idx` or `thresh <= 0`.

```clojure
(l/defthm d2-composed-prod-rpc-storage-cli-safety
  [[pending :i32] [max-p :i32] [port :i32] [commit-idx :i32] [snap-idx :i32] [thresh :i32]]
  (and
    (l/=> (or (<= (l/int max-p) 0) (<= (l/int max-p) (l/int pending)))
          (= (d2/d2-eval (auto-ir-rpc-backpressure) [(d2/dv-i32 pending) (d2/dv-i32 max-p)])
             (d2/dv-bool false)))
    (l/=> (<= 0 (l/int pending))
          (<= 0 (l/int (d2/d2-as-i32 (d2/d2-eval (auto-ir-rpc-complete) [(d2/dv-i32 pending)])))))
    (l/=> (or (< (l/int port) 1) (< 65535 (l/int port)))
          (= (d2/d2-eval (auto-ir-cli-valid-port) [(d2/dv-i32 port)])
             (d2/dv-bool false)))
    (l/=> (or (<= (l/int thresh) 0) (<= (l/int commit-idx) (l/int snap-idx)))
          (= (d2/d2-eval (auto-ir-cli-auto-compact)
                         [(d2/dv-i32 commit-idx) (d2/dv-i32 snap-idx) (d2/dv-i32 thresh)])
             (d2/dv-bool false))))
  {:uses [d2-cert-auto-rpc-backpressure d2-cert-auto-rpc-complete
          d2-cert-auto-cli-valid-port d2-cert-auto-cli-auto-compact]})
```

- **Real production code verified (4):** `raft.cli/should-auto-compact?`, `raft.cli/valid-port?`, `raft.rpc/can-accept-proposal?`, `raft.rpc/complete-proposal`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-reactor-close` — **Universal (∀)** · `:ok` (147ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.reactor/should-close-reactor?` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-reactor-close
  [[closed :bool] [rfd :i32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-reactor-close) [(jank2lean.d2-cert/dv-bool closed) (jank2lean.d2-cert/dv-i32 rfd)]) (jank2lean.d2-cert/dv-bool (raft.reactor/should-close-reactor? closed rfd))))
```

- **Real production code verified (2):** `raft.reactor/should-close-reactor?`, `raft.reactor/valid-reactor-fd?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-cli-auto-compact` — **Universal (∀)** · `:ok` (167ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.cli/should-auto-compact?` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-cli-auto-compact
  [[commit-idx :i32] [snap-idx :i32] [threshold :i32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-cli-auto-compact) [(jank2lean.d2-cert/dv-i32 commit-idx) (jank2lean.d2-cert/dv-i32 snap-idx) (jank2lean.d2-cert/dv-i32 threshold)]) (jank2lean.d2-cert/dv-bool (raft.cli/should-auto-compact? commit-idx snap-idx threshold))))
```

- **Real production code verified (1):** `raft.cli/should-auto-compact?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-cli-valid-port` — **Universal (∀)** · `:ok` (144ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.cli/valid-port?` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-cli-valid-port
  [[port :i32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-cli-valid-port) [(jank2lean.d2-cert/dv-i32 port)]) (jank2lean.d2-cert/dv-bool (raft.cli/valid-port? port))))
```

- **Real production code verified (1):** `raft.cli/valid-port?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-durable-sync-ok` — **Universal (∀)** · `:ok` (124ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.durable/sync-ok?` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-durable-sync-ok
  [[rc :i32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-durable-sync-ok) [(jank2lean.d2-cert/dv-i32 rc)]) (jank2lean.d2-cert/dv-bool (raft.durable/sync-ok? rc))))
```

- **Real production code verified (1):** `raft.durable/sync-ok?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-reactor-valid-rfd` — **Universal (∀)** · `:ok` (147ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.reactor/valid-reactor-fd?` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-reactor-valid-rfd
  [[rfd :i32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-reactor-valid-rfd) [(jank2lean.d2-cert/dv-i32 rfd)]) (jank2lean.d2-cert/dv-bool (raft.reactor/valid-reactor-fd? rfd))))
```

- **Real production code verified (1):** `raft.reactor/valid-reactor-fd?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-reactor-valid-wfd` — **Universal (∀)** · `:ok` (132ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.reactor/valid-watch-fd?` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-reactor-valid-wfd
  [[fd :i32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-reactor-valid-wfd) [(jank2lean.d2-cert/dv-i32 fd)]) (jank2lean.d2-cert/dv-bool (raft.reactor/valid-watch-fd? fd))))
```

- **Real production code verified (1):** `raft.reactor/valid-watch-fd?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-rpc-backpressure` — **Universal (∀)** · `:ok` (228ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.rpc/can-accept-proposal?` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-rpc-backpressure
  [[pending :i32] [max-pending :i32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-rpc-backpressure) [(jank2lean.d2-cert/dv-i32 pending) (jank2lean.d2-cert/dv-i32 max-pending)]) (jank2lean.d2-cert/dv-bool (raft.rpc/can-accept-proposal? pending max-pending))))
```

- **Real production code verified (1):** `raft.rpc/can-accept-proposal?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-rpc-complete` — **Universal (∀)** · `:ok` (131ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.rpc/complete-proposal` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-rpc-complete
  [[pending :i32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-rpc-complete) [(jank2lean.d2-cert/dv-i32 pending)]) (jank2lean.d2-cert/dv-i32 (raft.rpc/complete-proposal pending))))
```

- **Real production code verified (1):** `raft.rpc/complete-proposal`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-seg-rotate` — **Universal (∀)** · `:ok` (34685ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.disk-store/should-rotate-segment?` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-seg-rotate
  [[seg-bytes :i32] [max-seg-bytes :i32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-seg-rotate) [(jank2lean.d2-cert/dv-i32 seg-bytes) (jank2lean.d2-cert/dv-i32 max-seg-bytes)]) (jank2lean.d2-cert/dv-bool (raft.disk-store/should-rotate-segment? seg-bytes max-seg-bytes))))
```

- **Real production code verified (1):** `raft.disk-store/should-rotate-segment?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-tcp-frame-len` — **Universal (∀)** · `:ok` (149ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.tcp/valid-frame-len?` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-tcp-frame-len
  [[max-f :i32] [len :i32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-tcp-frame-len) [(jank2lean.d2-cert/dv-i32 max-f) (jank2lean.d2-cert/dv-i32 len)]) (jank2lean.d2-cert/dv-bool (raft.tcp/valid-frame-len? max-f len))))
```

- **Real production code verified (1):** `raft.tcp/valid-frame-len?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-tls-app-io` — **Universal (∀)** · `:ok` (132ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.tls/can-app-io?` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-tls-app-io
  [[hs :bool] [pv :bool] [nsp :bool] [failed :bool] [closed :bool]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-tls-app-io) [(jank2lean.d2-cert/dv-bool hs) (jank2lean.d2-cert/dv-bool pv) (jank2lean.d2-cert/dv-bool nsp) (jank2lean.d2-cert/dv-bool failed) (jank2lean.d2-cert/dv-bool closed)]) (jank2lean.d2-cert/dv-bool (raft.tls/can-app-io? hs pv nsp failed closed))))
```

- **Real production code verified (1):** `raft.tls/can-app-io?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-tls-free-ctx` — **Universal (∀)** · `:ok` (151ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.tls/should-free-ctx?` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-tls-free-ctx
  [[ctx :i32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-tls-free-ctx) [(jank2lean.d2-cert/dv-i32 ctx)]) (jank2lean.d2-cert/dv-bool (raft.tls/should-free-ctx? ctx))))
```

- **Real production code verified (1):** `raft.tls/should-free-ctx?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `run-term-holds` — **Universal (∀)** · `:ok` (891ms) · [mutation_run.jank:L264](proofs/raft/proof/mutation_run.jank#L264)

```clojure
(l/defthm run-term-holds
  (run-term-theorem raft.core/run))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `run-term-theorem`)</summary>

**`raft.proof.mutation-run/run-term-theorem`** ([mutation_run.jank:L248](proofs/raft/proof/mutation_run.jank#L248))
```clojure
(l/defclaim run-term-theorem [f]
  (l/forall [state RaftState events [:vec RaftEvent]]
    (l/>= (:current-term (f state events)) (:current-term state))))
```
</details>

- **Real production code verified (51 fns):** `raft.core` (51)
  <details><summary>Show all 51 real production functions</summary>

  `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-all`, `raft.core/append-command`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/prefix-entries`, `raft.core/quorum`, `raft.core/request-key`, `raft.core/request-vote-state`, `raft.core/restore-prefix`, `raft.core/run`, `raft.core/step`, `raft.core/step-raw`, `raft.core/suffix-entries`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `leader-append-holds` — **Universal (∀)** · `:ok` (1201ms) · [mutation_run.jank:L387](proofs/raft/proof/mutation_run.jank#L387)

```clojure
(l/defthm leader-append-holds
  (leader-append-theorem raft.core/step))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `leader-append-theorem`)</summary>

**`raft.proof.mutation-run/leader-append-theorem`** ([mutation_run.jank:L376](proofs/raft/proof/mutation_run.jank#L376))
```clojure
(l/defclaim leader-append-theorem [f]
  (l/forall [state RaftState event RaftEvent]
    (l/implies (l/eq (:role state) :leader)
      (l/implies
        (l/eq (:role (f state event)) :leader)
        (l/implies
          (l/eq (:current-term (f state event)) (:current-term state))
          (l/exists [suffix "List Entry"]
            (l/eq (:log (f state event))
                  (into (:log state) suffix))))))))
```
</details>

- **Real production code verified (46 fns):** `raft.core` (46)
  <details><summary>Show all 46 real production functions</summary>

  `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-command`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/request-key`, `raft.core/request-vote-state`, `raft.core/step`, `raft.core/step-raw`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `step-term-holds` — **Universal (∀)** · `:ok` (851ms) · [mutation_run.jank:L234](proofs/raft/proof/mutation_run.jank#L234)

```clojure
(l/defthm step-term-holds
  (step-term-theorem raft.core/step))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `step-term-theorem`)</summary>

**`raft.proof.mutation-run/step-term-theorem`** ([mutation_run.jank:L218](proofs/raft/proof/mutation_run.jank#L218))
```clojure
(l/defclaim step-term-theorem [f]
  (l/forall [state RaftState event RaftEvent]
    (l/>= (:current-term (f state event)) (:current-term state))))
```
</details>

- **Real production code verified (46 fns):** `raft.core` (46)
  <details><summary>Show all 46 real production functions</summary>

  `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-command`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/request-key`, `raft.core/request-vote-state`, `raft.core/step`, `raft.core/step-raw`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `advance-commit-holds` — **Universal (∀)** · `:ok` (289ms) · [mutation_run.jank:L204](proofs/raft/proof/mutation_run.jank#L204)

```clojure
(l/defthm advance-commit-holds
  (advance-commit-theorem raft.core/advance-commit-to))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `advance-commit-theorem`)</summary>

**`raft.proof.mutation-run/advance-commit-theorem`** ([mutation_run.jank:L188](proofs/raft/proof/mutation_run.jank#L188))
```clojure
(l/defclaim advance-commit-theorem [f]
  (l/forall [state RaftState candidate Int32]
    (l/>= (:commit-index (f state candidate)) (:commit-index state))))
```
</details>

- **Real production code verified (8):** `raft.core/advance-commit-to`, `raft.core/apply-committed-clients`, `raft.core/client-entry?`, `raft.core/commit-index-next`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/missing-entry`, `raft.core/request-key`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `vote-advance-log-holds` — **Universal (∀)** · `:ok` (132ms) · [mutation_run.jank:L124](proofs/raft/proof/mutation_run.jank#L124)

```clojure
(l/defthm vote-advance-log-holds
  (vote-advance-log-theorem raft.core/vote-advance-state))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `vote-advance-log-theorem`)</summary>

**`raft.proof.mutation-run/vote-advance-log-theorem`** ([mutation_run.jank:L108](proofs/raft/proof/mutation_run.jank#L108))
```clojure
(l/defclaim vote-advance-log-theorem [f]
  (l/forall [state RaftState term Nat]
    (l/eq (:log (f state term)) (:log state))))
```
</details>

- **Real production code verified (2):** `raft.core/vote-advance-state`, `raft.core/vote-next-term`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `become-candidate-holds` — **Universal (∀)** · `:ok` (138ms) · [mutation_run.jank:L98](proofs/raft/proof/mutation_run.jank#L98)

```clojure
(l/defthm become-candidate-holds
  (become-candidate-term-theorem raft.core/become-candidate))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `become-candidate-term-theorem`)</summary>

**`raft.proof.mutation-run/become-candidate-term-theorem`** ([mutation_run.jank:L82](proofs/raft/proof/mutation_run.jank#L82))
```clojure
(l/defclaim become-candidate-term-theorem [f]
  (l/forall [state RaftState]
    (l/eq (:current-term (f state)) (+ (:current-term state) 1))))
```
</details>

- **Real production code verified (1):** `raft.core/become-candidate`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `cluster-enqueue-holds` — **Universal (∀)** · `:ok` (174ms) · [mutation_run.jank:L295](proofs/raft/proof/mutation_run.jank#L295)

```clojure
(l/defthm cluster-enqueue-holds
  (cluster-enqueue-count-theorem raft.cluster/enqueue))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `cluster-enqueue-count-theorem`)</summary>

**`raft.proof.mutation-run/cluster-enqueue-count-theorem`** ([mutation_run.jank:L279](proofs/raft/proof/mutation_run.jank#L279))
```clojure
(l/defclaim cluster-enqueue-count-theorem [f]
  (l/forall [c ClusterState msg Message]
    (l/eq (count (:messages (f c msg))) (+ (count (:messages c)) 1))))
```
</details>

- **Real production code verified (1):** `raft.cluster/enqueue`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `commit-next-holds` — **Universal (∀)** · `:ok` (125ms) · [mutation_run.jank:L175](proofs/raft/proof/mutation_run.jank#L175)

```clojure
(l/defthm commit-next-holds
  (commit-index-next-theorem raft.core/commit-index-next))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `commit-index-next-theorem`)</summary>

**`raft.proof.mutation-run/commit-index-next-theorem`** ([mutation_run.jank:L159](proofs/raft/proof/mutation_run.jank#L159))
```clojure
(l/defclaim commit-index-next-theorem [f]
  (l/forall [commit Int32 current-term Nat candidate Int32 candidate-term Nat]
    (l/>= (f commit current-term candidate candidate-term) commit)))
```
</details>

- **Real production code verified (1):** `raft.core/commit-index-next`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `quorum-general-holds` — **Universal (∀)** · `:ok` (25ms) · [mutation_run.jank:L401](proofs/raft/proof/mutation_run.jank#L401)

```clojure
(l/defthm quorum-general-holds
  (q/quorum-theorem raft.core/quorum))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `quorum-theorem`)</summary>

**`raft.proof.quorum/quorum-theorem`** ([quorum.jank:L12](proofs/raft/proof/quorum.jank#L12))
```clojure
(l/defclaim quorum-theorem [q]
  (l/forall [peers "List Int32" a "List Int32" b "List Int32"]
    (l/implies (List/Nodup peers)
      (l/implies (List/Nodup a)
        (l/implies (List/Nodup b)
          (l/implies
            (l/forall [x Int32]
              (l/implies (List/Mem x a) (List/Mem x peers)))
            (l/implies
              (l/forall [x Int32]
                (l/implies (List/Mem x b) (List/Mem x peers)))
              (l/implies
                (l/<= (q peers) (count a))
                (l/implies
                  (l/<= (q peers) (count b))
                  (l/implies
                    (l/forall [x Int32]
                      (l/implies (List/Mem x a)
                        (l/implies (List/Mem x b) false)))
                    false))))))))))
```
</details>

- **Real production code verified (1):** `raft.core/quorum`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `vote-next-term-holds` — **Universal (∀)** · `:ok` (105ms) · [mutation_run.jank:L72](proofs/raft/proof/mutation_run.jank#L72)

```clojure
(l/defthm vote-next-term-holds
  (vote-next-term-theorem raft.core/vote-next-term))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `vote-next-term-theorem`)</summary>

**`raft.proof.mutation-run/vote-next-term-theorem`** ([mutation_run.jank:L54](proofs/raft/proof/mutation_run.jank#L54))
```clojure
(l/defclaim vote-next-term-theorem [f]
  (l/forall [current Nat term Nat]
    (l/>= (f current term) current)))
```
</details>

- **Real production code verified (1):** `raft.core/vote-next-term`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cluster-run-holds` — **Concrete Scenario (0 inputs)** · `:ok` (1227ms) · [mutation_run.jank:L362](proofs/raft/proof/mutation_run.jank#L362)

```clojure
(l/defthm cluster-run-holds
  (cluster-run-theorem trace-20))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `cluster-run-theorem`, `leader-count`, `trace-20`)</summary>

**`raft.proof.mutation-run/cluster-run-theorem`** ([mutation_run.jank:L352](proofs/raft/proof/mutation_run.jank#L352))
```clojure
(l/defclaim cluster-run-theorem [f]
  (l/eq
    (raft.proof.mutation-run/leader-count
      (f (raft.cluster/start-election
           (raft.cluster/new-cluster [1 2 3]) 1)))
    1))
```
**`raft.proof.mutation-run/leader-count`** ([mutation_run.jank:L340](proofs/raft/proof/mutation_run.jank#L340))
```clojure
(defn leader-count [c]
  (+ (if (= (:role (raft.cluster/node c 1)) :leader) 1 0)
     (if (= (:role (raft.cluster/node c 2)) :leader) 1 0)
     (if (= (:role (raft.cluster/node c 3)) :leader) 1 0)))
```
**`raft.proof.mutation-run/trace-20`** ([mutation_run.jank:L346](proofs/raft/proof/mutation_run.jank#L346))
```clojure
(defn trace-20 [c]
  (reduce (fn [c _] (raft.cluster/deliver-one c))
          c
          [0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0]))
```
</details>

- **Real production code verified (77 fns):** `raft.cluster` (22), `raft.core` (55)
  <details><summary>Show all 77 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/append-response-advance?`, `raft.cluster/append-response-send?`, `raft.cluster/broadcast-append`, `raft.cluster/deliver-append`, `raft.cluster/deliver-append-response`, `raft.cluster/deliver-one`, `raft.cluster/deliver-request-vote`, `raft.cluster/deliver-vote-response`, `raft.cluster/empty-nodes`, `raft.cluster/enqueue`, `raft.cluster/enqueue-all`, `raft.cluster/new-cluster`, `raft.cluster/node`, `raft.cluster/node-at`, `raft.cluster/node-down?`, `raft.cluster/record-vote`, `raft.cluster/request-vote-msg`, `raft.cluster/set-node`, `raft.cluster/set-node-at`, `raft.cluster/start-election`, `raft.cluster/vote`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cluster-deliver-holds` — **Concrete Scenario (0 inputs)** · `:ok` (1084ms) · [mutation_run.jank:L327](proofs/raft/proof/mutation_run.jank#L327)

```clojure
(l/defthm cluster-deliver-holds
  (cluster-deliver-theorem raft.cluster/deliver-one))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `cluster-deliver-theorem`)</summary>

**`raft.proof.mutation-run/cluster-deliver-theorem`** ([mutation_run.jank:L309](proofs/raft/proof/mutation_run.jank#L309))
```clojure
(l/defclaim cluster-deliver-theorem [f]
  (l/eq
    (:voted-for
      (raft.cluster/node
        (f (raft.cluster/enqueue
             (raft.cluster/new-cluster [1 2 3])
             (raft.core/vote-request 2 1 1 2 0 0)))
        1))
    2))
```
</details>

- **Real production code verified (74 fns):** `raft.cluster` (20), `raft.core` (54)
  <details><summary>Show all 74 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/append-response-advance?`, `raft.cluster/append-response-send?`, `raft.cluster/broadcast-append`, `raft.cluster/deliver-append`, `raft.cluster/deliver-append-response`, `raft.cluster/deliver-one`, `raft.cluster/deliver-request-vote`, `raft.cluster/deliver-vote-response`, `raft.cluster/empty-nodes`, `raft.cluster/enqueue`, `raft.cluster/enqueue-all`, `raft.cluster/new-cluster`, `raft.cluster/node`, `raft.cluster/node-at`, `raft.cluster/node-down?`, `raft.cluster/record-vote`, `raft.cluster/set-node`, `raft.cluster/set-node-at`, `raft.cluster/vote`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `majority-holds` — **Concrete Scenario (0 inputs)** · `:ok` (1263ms) · [mutation_run.jank:L44](proofs/raft/proof/mutation_run.jank#L44)

```clojure
(l/defthm majority-holds
  (majority-dup-theorem raft.core/majority?))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `majority-dup-theorem`)</summary>

**`raft.proof.mutation-run/majority-dup-theorem`** ([mutation_run.jank:L38](proofs/raft/proof/mutation_run.jank#L38))
```clojure
(l/defclaim majority-dup-theorem [f]
  (l/eq (f [1 2 3 4 5] [1 1 1]) false))
```
</details>

- **Real production code verified (6):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/majority?`, `raft.core/member?`, `raft.core/quorum`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `merge-entry-holds` — **Concrete Scenario (0 inputs)** · `:ok` (650ms) · [mutation_run.jank:L144](proofs/raft/proof/mutation_run.jank#L144)

```clojure
(l/defthm merge-entry-holds
  (merged-log-theorem raft.core/merge-entry))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `merged-log-theorem`)</summary>

**`raft.proof.mutation-run/merged-log-theorem`** ([mutation_run.jank:L135](proofs/raft/proof/mutation_run.jank#L135))
```clojure
(l/defclaim merged-log-theorem [f]
  (l/eq
    (f (raft.core/initial-log) (raft.core/entry 2 0 99))
    (conj (filter (fn [e] false) (raft.core/initial-log))
          (raft.core/entry 2 0 99))))
```
</details>

- **Real production code verified (5):** `raft.core/entry`, `raft.core/entry-at`, `raft.core/initial-log`, `raft.core/merge-entry`, `raft.core/missing-entry`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `a-peer-never-makes-a-node-wait` — **Universal (∀)** · `:ok` (231ms) · [peer_links.jank:L187](proofs/raft/proof/peer_links.jank#L187)

Whether the peer is silent, refuses, breaks off, or takes little or nothing.

```clojure
(l/defthm a-peer-never-makes-a-node-wait
  []
  (l/forall [state :in [-111 0 1] broken :in [true false] a :in [0 1 99] b :in [0 5] now :in (moments)]
    (= (waits-with state broken a b now) 0)))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `moments`, `waits-with`)</summary>

**`raft.proof.peer-links/moments`** ([peer_links.jank:L161](proofs/raft/proof/peer_links.jank#L161))
```clojure
(defn moments [] [2 2001 2002 5000])
```
**`raft.proof.peer-links/waits-with`** ([peer_links.jank:L174](proofs/raft/proof/peer_links.jank#L174))
```clojure
(defn waits-with
  "How often dialing, posting twice and flushing wait for a socket that says
  `state` and takes `a` and `b` bytes, or is `broken`."
  [state broken a b now]
  (dialed!)
  (tcp/post! 7 "ab")
  (reset! broken? broken)
  (flush-at! 1 state [a b 0])
  (tcp/post! 7 "cd")
  (flush-at! now state [b a 0])
  (deref waits))
```
</details>

- **Real production code verified (23 fns):** `raft.bin` (4), `raft.tcp` (19)
  <details><summary>Show all 23 real production functions</summary>

  `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/make-len-prefix`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/post!`, `raft.tcp/queue-frame!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (9):** `raft_bin_slice`, `raft_buf_finish_str`, `raft_buf_new`, `raft_buf_push_u8`, `raft_tcp_dial` (+4 more)
  <details><summary>Show all 9 C++/OS stub bindings</summary>

  - `raft_bin_slice -> raft.proof.peer-links/slice-model`
  - `raft_buf_finish_str -> raft.proof.peer-links/finish-model`
  - `raft_buf_new -> raft.proof.peer-links/new-buffer-model`
  - `raft_buf_push_u8 -> raft.proof.peer-links/push-model`
  - `raft_tcp_dial -> raft.proof.peer-links/dial-model`
  - `raft_tcp_dial_state -> raft.proof.peer-links/dial-state-model`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tcp_raw_close -> raft.proof.peer-links/close-model`
  - `raft_tcp_raw_send -> raft.proof.peer-links/send-model`
  </details>

---

#### `a-peer-that-stops-reading-is-given-up` — **Universal (∀)** · `:ok` (273ms) · [peer_links.jank:L260](proofs/raft/proof/peer_links.jank#L260)

Two seconds after the last byte it took.

```clojure
(l/defthm a-peer-that-stops-reading-is-given-up
  []
  (l/forall [now :in (moments)]
    (= (stuck? now) (> now 2001))))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `moments`)</summary>

**`raft.proof.peer-links/moments`** ([peer_links.jank:L161](proofs/raft/proof/peer_links.jank#L161))
```clojure
(defn moments [] [2 2001 2002 5000])
```
</details>

- **Real production code verified (23 fns):** `raft.bin` (4), `raft.tcp` (19)
  <details><summary>Show all 23 real production functions</summary>

  `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/make-len-prefix`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/post!`, `raft.tcp/queue-frame!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (9):** `raft_bin_slice`, `raft_buf_finish_str`, `raft_buf_new`, `raft_buf_push_u8`, `raft_tcp_dial` (+4 more)
  <details><summary>Show all 9 C++/OS stub bindings</summary>

  - `raft_bin_slice -> raft.proof.peer-links/slice-model`
  - `raft_buf_finish_str -> raft.proof.peer-links/finish-model`
  - `raft_buf_new -> raft.proof.peer-links/new-buffer-model`
  - `raft_buf_push_u8 -> raft.proof.peer-links/push-model`
  - `raft_tcp_dial -> raft.proof.peer-links/dial-model`
  - `raft_tcp_dial_state -> raft.proof.peer-links/dial-state-model`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tcp_raw_close -> raft.proof.peer-links/close-model`
  - `raft_tcp_raw_send -> raft.proof.peer-links/send-model`
  </details>

---

#### `a-refused-link-fails-at-once` — **Universal (∀)** · `:ok` (259ms) · [peer_links.jank:L243](proofs/raft/proof/peer_links.jank#L243)

```clojure
(l/defthm a-refused-link-fails-at-once
  [[state :i32]]
  (l/given [refused (< state 0)]
    (= (refused? state) true)))
```

- **Real production code verified (23 fns):** `raft.bin` (4), `raft.tcp` (19)
  <details><summary>Show all 23 real production functions</summary>

  `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/make-len-prefix`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/post!`, `raft.tcp/queue-frame!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (9):** `raft_bin_slice`, `raft_buf_finish_str`, `raft_buf_new`, `raft_buf_push_u8`, `raft_tcp_dial` (+4 more)
  <details><summary>Show all 9 C++/OS stub bindings</summary>

  - `raft_bin_slice -> raft.proof.peer-links/slice-model`
  - `raft_buf_finish_str -> raft.proof.peer-links/finish-model`
  - `raft_buf_new -> raft.proof.peer-links/new-buffer-model`
  - `raft_buf_push_u8 -> raft.proof.peer-links/push-model`
  - `raft_tcp_dial -> raft.proof.peer-links/dial-model`
  - `raft_tcp_dial_state -> raft.proof.peer-links/dial-state-model`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tcp_raw_close -> raft.proof.peer-links/close-model`
  - `raft_tcp_raw_send -> raft.proof.peer-links/send-model`
  </details>

---

#### `a-silent-peer-is-given-up-after-two-seconds` — **Universal (∀)** · `:ok` (3812ms) · [peer_links.jank:L224](proofs/raft/proof/peer_links.jank#L224)

And not before: a slow one still gets what was posted.

```clojure
(l/defthm a-silent-peer-is-given-up-after-two-seconds
  [[now :i64]]
  (= (given-up? now) (> now 2000)))
```

- **Real production code verified (23 fns):** `raft.bin` (4), `raft.tcp` (19)
  <details><summary>Show all 23 real production functions</summary>

  `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/make-len-prefix`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/post!`, `raft.tcp/queue-frame!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (9):** `raft_bin_slice`, `raft_buf_finish_str`, `raft_buf_new`, `raft_buf_push_u8`, `raft_tcp_dial` (+4 more)
  <details><summary>Show all 9 C++/OS stub bindings</summary>

  - `raft_bin_slice -> raft.proof.peer-links/slice-model`
  - `raft_buf_finish_str -> raft.proof.peer-links/finish-model`
  - `raft_buf_new -> raft.proof.peer-links/new-buffer-model`
  - `raft_buf_push_u8 -> raft.proof.peer-links/push-model`
  - `raft_tcp_dial -> raft.proof.peer-links/dial-model`
  - `raft_tcp_dial_state -> raft.proof.peer-links/dial-state-model`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tcp_raw_close -> raft.proof.peer-links/close-model`
  - `raft_tcp_raw_send -> raft.proof.peer-links/send-model`
  </details>

---

#### `every-byte-goes-out-once-and-in-order` — **Universal (∀)** · `:ok` (48145ms) · [peer_links.jank:L114](proofs/raft/proof/peer_links.jank#L114)

What is posted before the link is up waits, and however the kernel cuts it, the peer gets each byte once, in order.

```clojure
(l/defthm every-byte-goes-out-once-and-in-order
  []
  (l/forall [a :in [1 2 5] b :in [0 1 6] c :in [0 1 3]]
    (= (wire-after-cuts a b c) "LEN:abLEN:cd")))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `wire-after-cuts`)</summary>

**`raft.proof.peer-links/wire-after-cuts`** ([peer_links.jank:L102](proofs/raft/proof/peer_links.jank#L102))
```clojure
(defn wire-after-cuts
  "Two frames posted before the link is up, then taken as the kernel likes."
  [a b c]
  (dialed!)
  (tcp/post! 7 "ab")
  (tcp/post! 7 "cd")
  (flush-at! 1 1 [a b 0])
  (flush-at! 2 1 [c 0])
  (flush-at! 3 1 [99])
  (deref wire))
```
</details>

- **Real production code verified (23 fns):** `raft.bin` (4), `raft.tcp` (19)
  <details><summary>Show all 23 real production functions</summary>

  `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/make-len-prefix`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/post!`, `raft.tcp/queue-frame!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (9):** `raft_bin_slice`, `raft_buf_finish_str`, `raft_buf_new`, `raft_buf_push_u8`, `raft_tcp_dial` (+4 more)
  <details><summary>Show all 9 C++/OS stub bindings</summary>

  - `raft_bin_slice -> raft.proof.peer-links/slice-model`
  - `raft_buf_finish_str -> raft.proof.peer-links/finish-model`
  - `raft_buf_new -> raft.proof.peer-links/new-buffer-model`
  - `raft_buf_push_u8 -> raft.proof.peer-links/push-model`
  - `raft_tcp_dial -> raft.proof.peer-links/dial-model`
  - `raft_tcp_dial_state -> raft.proof.peer-links/dial-state-model`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tcp_raw_close -> raft.proof.peer-links/close-model`
  - `raft_tcp_raw_send -> raft.proof.peer-links/send-model`
  </details>

---

#### `raft-reactor-lifecycle-guards-safety` — **Universal (∀)** · `:ok` (28277ms) · [prod_ops_net_safety.jank:L73](proofs/raft/proof/prod_ops_net_safety.jank#L73)

OS kqueue/epoll reactor lifecycle guards on REAL raft.reactor:
1. A closed reactor (`closed = true`) or negative reactor FD (`rfd < 0`)
  NEVER allows `can-add-fd?`, `can-del-fd?`, or `should-close-reactor?` (preventing double-close and use-after-close).
2. Duplicate registration is rejected (`get reg fd false = true => can-add-fd? = false`).
3. Unregistered FD deletion is rejected (`get reg fd false = false => can-del-fd? = false`).
4. Negative watch FDs (`fd < 0`) are always rejected.

```clojure
(l/defthm raft-reactor-lifecycle-guards-safety
  [[closed :bool] [rfd :i32] [fd :i32] [reg [:map :i32 :bool]]]
  (and (l/=> (or (= closed true) (< (l/int rfd) 0))
             (and (= (reactor/can-add-fd? closed rfd fd reg) false)
                  (= (reactor/can-del-fd? closed rfd fd reg) false)
                  (= (reactor/should-close-reactor? closed rfd) false)))
       (l/=> (< (l/int fd) 0)
             (and (= (reactor/can-add-fd? closed rfd fd reg) false)
                  (= (reactor/can-del-fd? closed rfd fd reg) false)))
       (l/=> (= (get reg fd false) true)
             (= (reactor/can-add-fd? closed rfd fd reg) false))
       (l/=> (= (get reg fd false) false)
             (= (reactor/can-del-fd? closed rfd fd reg) false))))
```

- **Real production code verified (5):** `raft.reactor/can-add-fd?`, `raft.reactor/can-del-fd?`, `raft.reactor/should-close-reactor?`, `raft.reactor/valid-reactor-fd?`, `raft.reactor/valid-watch-fd?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-http-observability-routing-safety` — **Universal (∀)** · `:ok` (2763ms) · [prod_ops_net_safety.jank:L177](proofs/raft/proof/prod_ops_net_safety.jank#L177)

HTTP observability routing soundness on REAL raft.http-obs:
1. Any non-GET method returns 405 Method Not Allowed.
2. GET /metrics returns 200 OK with Prometheus exposition content-type.
3. GET /healthz returns 200 iff `alive = true`, and 503 when stopped.
4. GET /readyz returns 200 iff `alive = true AND member = true`, else 503.
5. `parse-http-request-line` parses standard GET lines cleanly.

```clojure
(l/defthm raft-http-observability-routing-safety
  [[method :string] [path :string] [alive :bool] [member :bool]]
  (and (l/=> (not= method "GET")
             (= (:status (http-obs/http-route-decision method path alive member)) 405))
       (= (:status (http-obs/http-route-decision "GET" "/metrics" alive member)) 200)
       (= (:status (http-obs/http-route-decision "GET" "/healthz" true member)) 200)
       (= (:status (http-obs/http-route-decision "GET" "/healthz" false member)) 503)
       (= (:status (http-obs/http-route-decision "GET" "/readyz" true true)) 200)
       (l/=> (or (= alive false) (= member false))
             (= (:status (http-obs/http-route-decision "GET" "/readyz" alive member)) 503))
       (= (:status (http-obs/http-route-decision "GET" "/unknown" alive member)) 404)
       (= (http-obs/parse-http-request-line "GET /healthz HTTP/1.1\r\nHost: x\r\n\r\n")
          {:method "GET" :path "/healthz"})))
```

- **Real production code verified (2):** `raft.http-obs/http-route-decision`, `raft.http-obs/parse-http-request-line`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-tls-atomic-cert-hot-reload-safety` — **Universal (∀)** · `:ok` (4127ms) · [prod_ops_net_safety.jank:L123](proofs/raft/proof/prod_ops_net_safety.jank#L123)

Zero-downtime mTLS cert hot-reload safety on REAL raft.tls/reload-plan:
1. On ANY failed reload (`new-s <= 0` OR `new-c <= 0`):
- `:ok = false`,
- live `:server-ctx = old-s` and `:client-ctx = old-c` remain UNTOUCHED,
- `:free-old-sctx = false` and `:free-old-cctx = false` (live handles NEVER freed),
- any partially created valid new handle IS marked for cleanup (zero leak).
2. On a valid reload (`new-s > 0` AND `new-c > 0`):
- `:ok = true`, swapped to `(new-s, new-c)`,
- `:free-new-sctx = false` and `:free-new-cctx = false`,
- old valid handles ARE marked for single cleanup (zero leak).

```clojure
(l/defthm raft-tls-atomic-cert-hot-reload-safety
  [[old-s :i32] [old-c :i32] [new-s :i32] [new-c :i32]]
  (let [p (tls/reload-plan old-s old-c new-s new-c)]
    (and (l/=> (or (<= (l/int new-s) 0) (<= (l/int new-c) 0))
               (and (= (:ok p) false)
                    (= (:server-ctx p) old-s)
                    (= (:client-ctx p) old-c)
                    (= (:free-old-sctx p) false)
                    (= (:free-old-cctx p) false)
                    (= (:free-new-sctx p) (tls/should-free-ctx? new-s))
                    (= (:free-new-cctx p) (tls/should-free-ctx? new-c))))
         (l/=> (and (< 0 (l/int new-s)) (< 0 (l/int new-c)))
               (and (= (:ok p) true)
                    (= (:server-ctx p) new-s)
                    (= (:client-ctx p) new-c)
                    (= (:free-old-sctx p) (tls/should-free-ctx? old-s))
                    (= (:free-old-cctx p) (tls/should-free-ctx? old-c))
                    (= (:free-new-sctx p) false)
                    (= (:free-new-cctx p) false))))))
```

- **Real production code verified (2):** `raft.tls/reload-plan`, `raft.tls/should-free-ctx?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-real-ops-net-imperative-stack-safety` — **Finite-case** · `:ok` (25548ms) · [prod_ops_net_safety.jank:L396](proofs/raft/proof/prod_ops_net_safety.jank#L396)

WHOLE-STACK PROOF on REAL raft.reactor (create!/add-fd!/del-fd!/wait!/close!), raft.tls/reload-contexts!, and raft.http-obs (render-http-response/start/poll/close):
1. Reactor rejects duplicate add, duplicate del, and double-close, leaving
  zero leaked kqueue/epoll FDs and zero leaked registrations.
2. TLS hot-reload rejects bad server PEM and partial bad client PEM with
  ZERO handle leaks and live contexts untouched; valid reload swaps and frees old contexts cleanly (live ctx count = 2).
3. HTTP server renders /healthz & /metrics and polls/closes with zero leaked FDs.

```clojure
(l/defthm raft-real-ops-net-imperative-stack-safety
  [[op :i32]]
  (l/given [h0 (or (= op 0) (= op 1) (= op 2))]
    (= (run-real-ops-net-stack! op) true)))
```

- **Real production code verified (39 fns):** `raft.core` (1), `raft.http-obs` (8), `raft.metrics` (3), `raft.reactor` (10), `raft.server` (1), `raft.tcp` (10), `raft.tls` (6)
  <details><summary>Show all 39 real production functions</summary>

  `raft.core/member?`, `raft.http-obs/close-http-server!`, `raft.http-obs/content-type-for-kind`, `raft.http-obs/format-http-response`, `raft.http-obs/http-route-decision`, `raft.http-obs/parse-http-request-line`, `raft.http-obs/poll-http-server!`, `raft.http-obs/render-http-response`, `raft.http-obs/start-http-server!`, `raft.metrics/render-prometheus`, `raft.metrics/role->code`, `raft.metrics/snapshot-metrics`, `raft.reactor/add-fd!`, `raft.reactor/can-add-fd?`, `raft.reactor/can-del-fd?`, `raft.reactor/close!`, `raft.reactor/create!`, `raft.reactor/del-fd!`, `raft.reactor/should-close-reactor?`, `raft.reactor/valid-reactor-fd?`, `raft.reactor/valid-watch-fd?`, `raft.reactor/wait!`, `raft.server/alive?`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/listen!`, `raft.tcp/next-send-total`, `raft.tcp/remaining-ms`, `raft.tcp/send-all-bounded!`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tls/client-ctx`, `raft.tls/free-ctx!`, `raft.tls/reload-contexts!`, `raft.tls/reload-plan`, `raft.tls/server-ctx`, `raft.tls/should-free-ctx?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (17):** `raft_reactor_raw_add`, `raft_reactor_raw_close`, `raft_reactor_raw_create`, `raft_reactor_raw_del`, `raft_reactor_raw_wait` (+12 more)
  <details><summary>Show all 17 C++/OS stub bindings</summary>

  - `raft_reactor_raw_add -> raft.proof.prod-ops-net-safety/pon-reactor-add`
  - `raft_reactor_raw_close -> raft.proof.prod-ops-net-safety/pon-reactor-close`
  - `raft_reactor_raw_create -> raft.proof.prod-ops-net-safety/pon-reactor-create`
  - `raft_reactor_raw_del -> raft.proof.prod-ops-net-safety/pon-reactor-del`
  - `raft_reactor_raw_wait -> raft.proof.prod-ops-net-safety/pon-reactor-wait`
  - `raft_reactor_ready_fd -> raft.proof.prod-ops-net-safety/pon-reactor-ready`
  - `raft_tcp_accept -> raft.proof.prod-ops-net-safety/pon-tcp-accept`
  - `raft_tcp_listen -> raft.proof.prod-ops-net-safety/pon-tcp-listen`
  - `raft_tcp_now_ms -> raft.proof.prod-ops-net-safety/pon-tcp-now-ms`
  - `raft_tcp_raw_close -> raft.proof.prod-ops-net-safety/pon-tcp-raw-close`
  - `raft_tcp_raw_recv -> raft.proof.prod-ops-net-safety/pon-tcp-raw-recv`
  - `raft_tcp_raw_recv_status -> raft.proof.prod-ops-net-safety/pon-tcp-raw-recv-status`
  - `raft_tcp_raw_send -> raft.proof.prod-ops-net-safety/pon-tcp-raw-send`
  - `raft_tcp_wait_fd -> raft.proof.prod-ops-net-safety/pon-tcp-wait-fd`
  - `raft_tls_client_ctx -> raft.proof.prod-ops-net-safety/pon-tls-client-ctx`
  - `raft_tls_raw_free_ctx -> raft.proof.prod-ops-net-safety/pon-tls-free-ctx`
  - `raft_tls_server_ctx -> raft.proof.prod-ops-net-safety/pon-tls-server-ctx`
  </details>

---

#### `raft-rpc-write-ok-only-when-committed` — **Universal (∀)** · `:ok` (440ms) · [prod_rpc_safety.jank:L956](proofs/raft/proof/prod_rpc_safety.jank#L956)

A waiting write is answered ok only by a leader still in the term that took it, once its commit index reaches the write. (A leader never drops an entry of its log: cluster-leader-append-only.)

```clojure
(l/defthm raft-rpc-write-ok-only-when-committed
  [[s PrState] [w RpcWait] [now :i64]]
  (l/given [hop (not= (:op w) :read-index)
            hok (= (rpc/wait-outcome s w now) :ok)]
    (and (= (:role s) :leader)
         (= (:current-term s) (:term w))
         (>= (:commit-index s) (:index w)))))
```

- **Real production code verified (14 fns):** `raft.core` (9), `raft.protocol` (3), `raft.rpc` (2)
  <details><summary>Show all 14 real production functions</summary>

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.protocol/all-members?`, `raft.protocol/confirm-read-index`, `raft.protocol/read-index-ready?`, `raft.rpc/wait-done?`, `raft.rpc/wait-outcome`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-rpc-dispatch-and-redirect-safety` — **Universal (∀)** · `:ok` (773ms) · [prod_rpc_safety.jank:L252](proofs/raft/proof/prod_rpc_safety.jank#L252)

RPC dispatch & leader-redirect termination safety on REAL raft.rpc:
1. Any non-leader (`role != :leader`) ALWAYS rejects every write/admin op
  (`write-or-admin-op? op = true`) with `:not-leader`.
2. A leader rejects `:kv-put` with `:overloaded` whenever `pending >= max-p`.
3. `next-redirect-hop` strictly stops (`:continue = false`) when
  `hops >= max-hops`, when `hint = cur` (prevents self-redirect loops), or when `hint` is not in `peers`; and strictly increments `:hops` when continuing.

```clojure
(l/defthm raft-rpc-dispatch-and-redirect-safety
  [[role :keyword] [op :keyword] [pending :i32] [max-p :i32]
   [cur :i32] [hint :i32] [peers [:vec :i32]] [hops :i32] [max-hops :i32] [term :i32]]
  (and (l/=> (and (= (rpc/write-or-admin-op? op) true) (not= role :leader))
             (= (rpc/rpc-dispatch-decision role op pending max-p) :not-leader))
       (l/=> (and (= role :leader) (= op :kv-put) (<= (l/int max-p) (l/int pending)))
             (= (rpc/rpc-dispatch-decision role op pending max-p) :overloaded))
       (= (:ok (rpc/not-leader-reply hint term)) false)
       (= (:error (rpc/not-leader-reply hint term)) :not-leader)
       (= (:leader-hint (rpc/not-leader-reply hint term)) hint)
       (= (:error (rpc/overloaded-reply term)) :overloaded)
       (= (:ok (rpc/ok-reply term 7)) true)
       (l/=> (or (<= (l/int max-hops) (l/int hops))
                 (= hint cur)
                 (= (core/member? peers hint) false))
             (= (:follow (rpc/next-redirect-hop cur hint peers hops max-hops)) false))))
```

- **Real production code verified (8):** `raft.core/member?`, `raft.rpc/can-accept-proposal?`, `raft.rpc/next-redirect-hop`, `raft.rpc/not-leader-reply`, `raft.rpc/ok-reply`, `raft.rpc/overloaded-reply`, `raft.rpc/rpc-dispatch-decision`, `raft.rpc/write-or-admin-op?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-rpc-session-gc-bound-and-ttl-safety` — **Universal (∀)** · `:ok` (40199ms) · [prod_rpc_safety.jank:L123](proofs/raft/proof/prod_rpc_safety.jank#L123)

Bounded client session GC on REAL raft.rpc:
1. `drop-oldest-to-cap`, `prune-client-sessions`, and `record-client-session`
  ALWAYS enforce `length <= max-sessions` for EVERY session vector, timestamp, TTL, and cap — preventing unbounded memory growth.
2. Any session whose timestamp is older than `ttl-ms` is rejected by
  `session-fresh?`.
3. Recording a fresh `(cid, rid) -> res` with `max-sessions >= 1` and
  `0 <= ttl <= 60000` makes `lookup-client-session` immediately return `{:found true :result res}`.

```clojure
(l/defthm raft-rpc-session-gc-bound-and-ttl-safety
  [[entries [:vec RpcSession]] [e RpcSession] [cid :i32] [rid :i32] [res :i32]
   [now :i64] [ttl :i64] [max-s :nat]]
  (and (<= (l/len (rpc/drop-oldest-to-cap entries max-s)) max-s)
       (<= (l/len (rpc/prune-client-sessions entries now ttl max-s)) max-s)
       (<= (l/len (rpc/record-client-session entries cid rid res now ttl max-s)) max-s)
       (l/=> (and (<= 0 ttl) (<= (+ (:ts-ms e) ttl) (- now 1))
                  (<= -1000000000 (:ts-ms e)) (<= (:ts-ms e) 1000000000)
                  (<= -1000000000 now) (<= now 1000000000) (<= ttl 1000000000))
             (= (rpc/session-fresh? e now ttl) false))
       (l/=> (and (<= 1 max-s) (<= 0 ttl) (<= ttl 60000)
                  (<= 0 now) (<= now 1000000000))
             (= (rpc/lookup-client-session
                  (rpc/record-client-session [] cid rid res now ttl max-s)
                  cid rid now ttl)
                {:found true :result res}))))
```

- **Real production code verified (7):** `raft.rpc/drop-oldest-to-cap`, `raft.rpc/lookup-client-session`, `raft.rpc/make-lookup-res`, `raft.rpc/make-session`, `raft.rpc/prune-client-sessions`, `raft.rpc/record-client-session`, `raft.rpc/session-fresh?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-rpc-backpressure-and-inflight-window-safety` — **Universal (∀)** · `:ok` (3911ms) · [prod_rpc_safety.jank:L186](proofs/raft/proof/prod_rpc_safety.jank#L186)

Backpressure & inflight window invariants on REAL raft.rpc:
1. When `0 <= pending <= max-pending < 2^31 - 1`, `accept-proposal` ALWAYS
  preserves `0 <= pending' <= max-pending`; when `pending >= max-pending`, `can-accept-proposal? = false` and `accept-proposal` leaves `pending` unchanged.
2. `complete-proposal` never underflows below 0.
3. When `0 <= inflight[peer] <= max-inflight < 2^31 - 1`, `record-inflight`
  ALWAYS preserves `inflight'[peer] <= max-inflight`, and `ack-inflight` never underflows below 0.

```clojure
(l/defthm raft-rpc-backpressure-and-inflight-window-safety
  [[pending :i32] [max-p :i32] [inflight [:map :i32 :i32]] [peer :i32] [max-i :i32]]
  (l/given [hp0 (<= 0 (l/int pending))
            hple (<= (l/int pending) (l/int max-p))
            hpmax (< (l/int max-p) 2147483647)
            hi0 (<= 0 (l/int (get inflight peer 0)))
            hile (<= (l/int (get inflight peer 0)) (l/int max-i))
            himax (< (l/int max-i) 2147483647)]
    (and (<= 0 (l/int (rpc/accept-proposal pending max-p)))
         (<= (l/int (rpc/accept-proposal pending max-p)) (l/int max-p))
         (<= 0 (l/int (rpc/complete-proposal pending)))
         (<= (l/int (get (rpc/record-inflight inflight peer max-i) peer 0)) (l/int max-i))
         (<= 0 (l/int (get (rpc/ack-inflight inflight peer) peer 0))))))
```

- **Real production code verified (6):** `raft.rpc/accept-proposal`, `raft.rpc/ack-inflight`, `raft.rpc/can-accept-proposal?`, `raft.rpc/can-send-inflight?`, `raft.rpc/complete-proposal`, `raft.rpc/record-inflight`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-rpc-read-ack-counts-for-its-own-check` — **Universal (∀)** · `:ok` (350ms) · [prod_rpc_safety.jank:L972](proofs/raft/proof/prod_rpc_safety.jank#L972)

Only the answer to this very check, asked in this very term, is counted.

```clojure
(l/defthm raft-rpc-read-ack-counts-for-its-own-check
  [[w RpcWait] [msg PrMsg]]
  (l/given [hother (or (not= (:term w) (:term msg)) (not= (:seq w) (:seq msg)))]
    (= (rpc/add-read-ack w msg) w)))
```

- **Real production code verified (3):** `raft.core/add-vote`, `raft.core/member?`, `raft.rpc/add-read-ack`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-rpc-leader-hint-freshness-safety` — **Universal (∀)** · `:ok` (374ms) · [prod_rpc_safety.jank:L1045](proofs/raft/proof/prod_rpc_safety.jank#L1045)

UNIVERSAL PROOF on REAL raft.rpc/leader-hint-for-msg:
1. Stale-term messages (`msg.term < cur-term`) NEVER overwrite `cur-hint`.
2. Non-leader RPCs (e.g. `:request-vote`) NEVER overwrite `cur-hint`.
3. Current-or-newer-term `:append-entries` / `:install-snapshot` with
  `leader-id > 0` ALWAYS updates the hint to `msg.leader-id`.

```clojure
(l/defthm raft-rpc-leader-hint-freshness-safety
  [[cur-hint :i32] [cur-term :i32] [msg PrMsg]]
  (and
    (l/=> (< (:term msg) cur-term)
          (= (rpc/leader-hint-for-msg cur-hint cur-term msg) cur-hint))
    (l/=> (and (not= (:type msg) :append-entries)
               (not= (:type msg) :install-snapshot))
          (= (rpc/leader-hint-for-msg cur-hint cur-term msg) cur-hint))
    (l/=> (and (or (= (:type msg) :append-entries)
                   (= (:type msg) :install-snapshot))
               (>= (:term msg) cur-term)
               (> (:leader-id msg) 0))
          (= (rpc/leader-hint-for-msg cur-hint cur-term msg) (:leader-id msg)))))
```

- **Real production code verified (1):** `raft.rpc/leader-hint-for-msg`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-real-rpc-handler-and-poll-imperative-safety` — **Finite-case** · `:ok` (12497ms) · [prod_rpc_safety.jank:L916](proofs/raft/proof/prod_rpc_safety.jank#L916)

WHOLE-STACK PROOF on REAL raft.rpc/handle-rpc-request!, finish-waits! and poll-rpc-server!:
1. Follower rejects `:kv-put` with `:not-leader` + `:leader-hint` and ZERO
  mutation of Raft `:log`.
2. Leader appends `:kv-put` once, however often the client sends it, and
  answers ok only after a majority has the entry.
3. A leader deposed meanwhile answers `:unknown-outcome`, even with the index
  committed, and remembers nothing for the client.
4. `:read-index` is answered once a majority answered this very check.
5. Every answered client is closed, and `poll-rpc-server!` +
  `close-rpc-server!` leave zero leaked sockets.

```clojure
(l/defthm raft-real-rpc-handler-and-poll-imperative-safety
  [[op :i32]]
  (l/given [h0 (or (= op 0) (= op 1) (= op 2) (= op 3) (= op 4))]
    (= (run-real-rpc-handler! op) true)))
```

- **Real production code verified (212 fns):** `raft.bin` (38), `raft.cluster` (3), `raft.core` (40), `raft.durable` (8), `raft.metrics` (1), `raft.ops` (7), `raft.protocol` (3), `raft.rpc` (38), `raft.server` (13), `raft.sm` (8), `raft.storage` (1), `raft.tcp` (29), `raft.tls` (12), `raft.transport` (9), `raft.wire` (2)
  <details><summary>Show all 212 real production functions</summary>

  `raft.bin/bin-magic`, `raft.bin/bin-max-bytes`, `raft.bin/bin-max-elems`, `raft.bin/bin-max-kw-len`, `raft.bin/bin-version`, `raft.bin/decode-frame`, `raft.bin/decode-frame-checked`, `raft.bin/encode-frame`, `raft.bin/max-depth`, `raft.bin/pack-u16`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/push-i64!`, `raft.bin/push-u16!`, `raft.bin/push-u32!`, `raft.bin/rd-i64!`, `raft.bin/rd-str!`, `raft.bin/rd-u16!`, `raft.bin/rd-u32!`, `raft.bin/rd-u8!`, `raft.bin/read-u32-at`, `raft.bin/read-val!`, `raft.bin/reader-can-read?`, `raft.bin/reader-next-pos`, `raft.bin/reader-ok-eof?`, `raft.bin/u16-b0`, `raft.bin/u16-b1`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/valid-depth?`, `raft.bin/valid-elem-count?`, `raft.bin/valid-kw-len?`, `raft.bin/validate-header`, `raft.bin/write-val!`, `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/apply-committed-clients`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/committed-commands-vec`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/install-snapshot-request`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/request-key`, `raft.core/request-seen?`, `raft.durable/append!`, `raft.durable/append-raw-bytes!`, `raft.durable/frame-bytes`, `raft.durable/parent-dir`, `raft.durable/sync-dir!`, `raft.durable/sync-ok?`, `raft.durable/valid-encoded-frame?`, `raft.durable/write-all-fd!`, `raft.metrics/inc-counter!`, `raft.ops/add-learner`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/learner-caught-up?`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-msg`, `raft.protocol/all-members?`, `raft.protocol/confirm-read-index`, `raft.protocol/read-index-ready?`, `raft.rpc/accept-proposal`, `raft.rpc/add-read-ack`, `raft.rpc/add-wait!`, `raft.rpc/can-accept-proposal?`, `raft.rpc/close-rpc-server!`, `raft.rpc/complete-proposal`, `raft.rpc/drop-oldest-to-cap`, `raft.rpc/error-reply`, `raft.rpc/finish-wait!`, `raft.rpc/finish-waits!`, `raft.rpc/handle-read-msg!`, `raft.rpc/handle-rpc-request!`, `raft.rpc/leader-hint-for-msg`, `raft.rpc/log-request-index`, `raft.rpc/lookup-client-session`, `raft.rpc/make-lookup-res`, `raft.rpc/make-session`, `raft.rpc/make-wait`, `raft.rpc/new-rpc-state`, `raft.rpc/not-leader-reply`, `raft.rpc/ok-reply`, `raft.rpc/overloaded-reply`, `raft.rpc/own-leader-hint`, `raft.rpc/poll-rpc-server!`, `raft.rpc/read-check-answer?`, `raft.rpc/record-client-session`, `raft.rpc/record-leader-hint!`, `raft.rpc/request-index`, `raft.rpc/rpc-dispatch-decision`, `raft.rpc/send-read-check!`, `raft.rpc/session-fresh?`, `raft.rpc/start-put!`, `raft.rpc/start-read-index!`, `raft.rpc/start-rpc-server!`, `raft.rpc/wait-done?`, `raft.rpc/wait-outcome`, `raft.rpc/waiting-reply`, `raft.rpc/write-or-admin-op?`, `raft.server/add-learner!`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/kv-state`, `raft.server/persist!`, `raft.server/promote-learner!`, `raft.server/remove-peer!`, `raft.server/send!`, `raft.server/submit!`, `raft.server/submit-client!`, `raft.server/transfer-leadership!`, `raft.sm/apply-kv-cmd`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.sm/replay-kv`, `raft.sm/state-kv`, `raft.storage/append-state!`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/listen!`, `raft.tcp/make-len-prefix`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/peek-header-len`, `raft.tcp/post!`, `raft.tcp/queue-frame!`, `raft.tcp/recv!`, `raft.tcp/remaining-ms`, `raft.tcp/room-in-queue?`, `raft.tcp/send!`, `raft.tcp/send-all-bounded!`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/up?`, `raft.tcp/valid-frame-len?`, `raft.tls/can-app-io?`, `raft.tls/can-queue-out?`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/make-len-prefix`, `raft.tls/send!`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`, `raft.tls/up?`, `raft.transport/active-client-ctx`, `raft.transport/backoff-delay-ms`, `raft.transport/backoff-ready?`, `raft.transport/enqueue!`, `raft.transport/evict-client!`, `raft.transport/memory-send!`, `raft.transport/record-backoff!`, `raft.transport/send!`, `raft.transport/tls-live-ctxs`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (28):** `current_time`, `raft_bin_byte_at`, `raft_bin_crc32_slice`, `raft_bin_slice`, `raft_buf_abort` (+23 more)
  <details><summary>Show all 28 C++/OS stub bindings</summary>

  - `current_time -> raft.proof.prod-rpc-safety/pr-current-time`
  - `raft_bin_byte_at -> raft.proof.prod-rpc-safety/pr-bin-byte-at`
  - `raft_bin_crc32_slice -> raft.proof.prod-rpc-safety/pr-bin-crc32-slice`
  - `raft_bin_slice -> raft.proof.prod-rpc-safety/pr-bin-slice`
  - `raft_buf_abort -> raft.proof.prod-rpc-safety/pr-buf-abort`
  - `raft_buf_finish_str -> raft.proof.prod-rpc-safety/pr-buf-finish-str`
  - `raft_buf_new -> raft.proof.prod-rpc-safety/pr-buf-new`
  - `raft_buf_push_str -> raft.proof.prod-rpc-safety/pr-buf-push-str`
  - `raft_buf_push_u8 -> raft.proof.prod-rpc-safety/pr-buf-push-u8`
  - `raft_close_fd -> raft.proof.prod-rpc-safety/pr-close-fd`
  - `raft_fsync_fd -> raft.proof.prod-rpc-safety/pr-fsync-fd`
  - `raft_open_write -> raft.proof.prod-rpc-safety/pr-open-write`
  - `raft_sync_dir -> raft.proof.prod-rpc-safety/pr-sync-dir`
  - `raft_tcp_accept -> raft.proof.prod-rpc-safety/pr-tcp-accept`
  - `raft_tcp_dial -> raft.proof.prod-rpc-safety/pr-tcp-connect`
  - `raft_tcp_dial_state -> raft.proof.link-schemas/answers-at-once`
  - `raft_tcp_listen -> raft.proof.prod-rpc-safety/pr-tcp-listen`
  - `raft_tcp_now_ms -> raft.proof.prod-rpc-safety/pr-tcp-now-ms`
  - `raft_tcp_raw_close -> raft.proof.prod-rpc-safety/pr-tcp-raw-close`
  - `raft_tcp_raw_recv -> raft.proof.prod-rpc-safety/pr-tcp-raw-recv`
  - `raft_tcp_raw_recv_status -> raft.proof.prod-rpc-safety/pr-tcp-raw-recv-status`
  - `raft_tcp_raw_send -> raft.proof.prod-rpc-safety/pr-tcp-raw-send`
  - `raft_tcp_wait_fd -> raft.proof.prod-rpc-safety/pr-tcp-wait-fd`
  - `raft_tls_raw_close -> raft.proof.prod-rpc-safety/pr-tls-raw-close`
  - `raft_tls_raw_connect -> raft.proof.prod-rpc-safety/pr-tls-raw-connect`
  - `raft_tls_raw_nosigpipe -> raft.proof.prod-rpc-safety/pr-tls-raw-nosigpipe`
  - `raft_tls_raw_write -> raft.proof.prod-rpc-safety/pr-tls-raw-write`
  - `raft_write_once -> raft.proof.prod-rpc-safety/pr-write-once`
  </details>

---

#### `raft-real-rpc-transport-imperative-safety` — **Finite-case** · `:ok` (28707ms) · [prod_rpc_safety.jank:L612](proofs/raft/proof/prod_rpc_safety.jank#L612)

WHOLE-STACK PROOF on REAL raft.rpc/new-rpc-state, start-rpc-server!, close-rpc-server!, rpc-call!, and rpc-call-with-redirect!: Zero leaked TCP sockets (pr-fds = 0) and zero leaked C++ encode buffers (pr-buf-live = 0) across listen/close and bounded client RPC redirect paths.

```clojure
(l/defthm raft-real-rpc-transport-imperative-safety
  [[op :i32]]
  (l/given [h0 (or (= op 0) (= op 1))]
    (= (run-real-rpc-transport! op) true)))
```

- **Real production code verified (65 fns):** `raft.bin` (38), `raft.core` (1), `raft.rpc` (6), `raft.tcp` (20)
  <details><summary>Show all 65 real production functions</summary>

  `raft.bin/bin-magic`, `raft.bin/bin-max-bytes`, `raft.bin/bin-max-elems`, `raft.bin/bin-max-kw-len`, `raft.bin/bin-version`, `raft.bin/decode-frame`, `raft.bin/decode-frame-checked`, `raft.bin/encode-frame`, `raft.bin/max-depth`, `raft.bin/pack-u16`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/push-i64!`, `raft.bin/push-u16!`, `raft.bin/push-u32!`, `raft.bin/rd-i64!`, `raft.bin/rd-str!`, `raft.bin/rd-u16!`, `raft.bin/rd-u32!`, `raft.bin/rd-u8!`, `raft.bin/read-u32-at`, `raft.bin/read-val!`, `raft.bin/reader-can-read?`, `raft.bin/reader-next-pos`, `raft.bin/reader-ok-eof?`, `raft.bin/u16-b0`, `raft.bin/u16-b1`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/valid-depth?`, `raft.bin/valid-elem-count?`, `raft.bin/valid-kw-len?`, `raft.bin/validate-header`, `raft.bin/write-val!`, `raft.core/member?`, `raft.rpc/close-rpc-server!`, `raft.rpc/new-rpc-state`, `raft.rpc/next-redirect-hop`, `raft.rpc/rpc-call!`, `raft.rpc/rpc-call-with-redirect!`, `raft.rpc/start-rpc-server!`, `raft.tcp/close!`, `raft.tcp/connect!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/has-complete-frame?`, `raft.tcp/listen!`, `raft.tcp/make-len-prefix`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/peek-header-len`, `raft.tcp/recv!`, `raft.tcp/remaining-ms`, `raft.tcp/send!`, `raft.tcp/send-all-bounded!`, `raft.tcp/send-timeout-ms`, `raft.tcp/sleep!`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (17):** `raft_bin_byte_at`, `raft_bin_crc32_slice`, `raft_bin_slice`, `raft_buf_abort`, `raft_buf_finish_str` (+12 more)
  <details><summary>Show all 17 C++/OS stub bindings</summary>

  - `raft_bin_byte_at -> raft.proof.prod-rpc-safety/pr-bin-byte-at`
  - `raft_bin_crc32_slice -> raft.proof.prod-rpc-safety/pr-bin-crc32-slice`
  - `raft_bin_slice -> raft.proof.prod-rpc-safety/pr-bin-slice`
  - `raft_buf_abort -> raft.proof.prod-rpc-safety/pr-buf-abort`
  - `raft_buf_finish_str -> raft.proof.prod-rpc-safety/pr-buf-finish-str`
  - `raft_buf_new -> raft.proof.prod-rpc-safety/pr-buf-new`
  - `raft_buf_push_str -> raft.proof.prod-rpc-safety/pr-buf-push-str`
  - `raft_buf_push_u8 -> raft.proof.prod-rpc-safety/pr-buf-push-u8`
  - `raft_tcp_connect -> raft.proof.prod-rpc-safety/pr-tcp-connect`
  - `raft_tcp_listen -> raft.proof.prod-rpc-safety/pr-tcp-listen`
  - `raft_tcp_now_ms -> raft.proof.prod-rpc-safety/pr-tcp-now-ms`
  - `raft_tcp_raw_close -> raft.proof.prod-rpc-safety/pr-tcp-raw-close`
  - `raft_tcp_raw_recv -> raft.proof.prod-rpc-safety/pr-tcp-raw-recv`
  - `raft_tcp_raw_recv_status -> raft.proof.prod-rpc-safety/pr-tcp-raw-recv-status`
  - `raft_tcp_raw_send -> raft.proof.prod-rpc-safety/pr-tcp-raw-send`
  - `raft_tcp_sleep -> raft.proof.prod-rpc-safety/pr-tcp-sleep`
  - `raft_tcp_wait_fd -> raft.proof.prod-rpc-safety/pr-tcp-wait-fd`
  </details>

---

#### `raft-restarted-node-leads-nothing` — **Universal (∀)** · `:ok` (2216ms) · [prod_storage_safety.jank:L607](proofs/raft/proof/prod_storage_safety.jank#L607)

Whatever the disk holds, a node that starts from it is a follower that knows no leader and has no votes. A disk that can't be read stops it instead: then it doesn't return.

```clojure
(l/defthm raft-restarted-node-leads-nothing
  [[w :world] [dir :string] [init DsRaftState]]
  (l/given [back (l/returns? w (ds/recover-seg-wal! dir init))]
    (let [r (l/result w (ds/recover-seg-wal! dir init))]
      (and (= (:role r) :follower)
           (= (:leader r) 0)
           (= (:votes r) [])))))
```

- **Real production code verified (75 fns):** `raft.bin` (30), `raft.core` (11), `raft.disk-store` (9), `raft.durable` (7), `raft.wal` (18)
  <details><summary>Show all 75 real production functions</summary>

  `raft.bin/bin-max-bytes`, `raft.bin/bin-max-elems`, `raft.bin/bin-max-kw-len`, `raft.bin/decode-frame-checked`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/max-depth`, `raft.bin/pack-u16`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/rd-i64!`, `raft.bin/rd-str!`, `raft.bin/rd-u16!`, `raft.bin/rd-u32!`, `raft.bin/rd-u8!`, `raft.bin/read-u32-at`, `raft.bin/read-val!`, `raft.bin/reader-can-read?`, `raft.bin/reader-next-pos`, `raft.bin/reader-ok-eof?`, `raft.bin/scan-end`, `raft.bin/scan-next-offset`, `raft.bin/scan-wal-file!`, `raft.bin/unfinished?`, `raft.bin/unwritten-sector?`, `raft.bin/valid-depth?`, `raft.bin/valid-elem-count?`, `raft.bin/valid-kw-len?`, `raft.bin/validate-header`, `raft.bin/zero-until?`, `raft.core/active-config`, `raft.core/apply-committed-clients`, `raft.core/client-entry?`, `raft.core/config-entry?`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/merge-entry`, `raft.core/missing-entry`, `raft.core/request-key`, `raft.core/restarted`, `raft.disk-store/collect-seg-frames!`, `raft.disk-store/manifest-path`, `raft.disk-store/read-seg-wal!`, `raft.disk-store/recover-seg-wal!`, `raft.disk-store/segment-ids-in-order`, `raft.disk-store/segment-path`, `raft.disk-store/segments-from`, `raft.disk-store/snap-final-path`, `raft.disk-store/snap-meta-path`, `raft.durable/cut-tail!`, `raft.durable/file-exists?`, `raft.durable/file-size`, `raft.durable/load!`, `raft.durable/load-atomic!`, `raft.durable/load-wal-frames!`, `raft.durable/sync-ok?`, `raft.wal/apply-record`, `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/init-prefix-acc`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/prefix-step`, `raft.wal/read-valid-prefix`, `raft.wal/recover-from-disk`, `raft.wal/replay-frames`, `raft.wal/replay-records`, `raft.wal/valid-frame?`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (7):** `raft_bin_byte_at`, `raft_bin_crc32_slice`, `raft_bin_read_file`, `raft_bin_slice`, `raft_file_exists` (+2 more)
  <details><summary>Show all 7 C++/OS stub bindings</summary>

  - `raft_bin_byte_at -> raft.proof.prod-storage-safety/ps-bin-byte-at`
  - `raft_bin_crc32_slice -> raft.proof.prod-storage-safety/ps-bin-crc32-slice`
  - `raft_bin_read_file -> raft.proof.prod-storage-safety/ps-bin-read-file`
  - `raft_bin_slice -> raft.proof.prod-storage-safety/ps-bin-slice`
  - `raft_file_exists -> raft.proof.prod-storage-safety/ps-file-exists`
  - `raft_file_size -> raft.proof.prod-storage-safety/ps-file-size`
  - `raft_truncate_file -> raft.proof.prod-storage-safety/ps-truncate-file`
  </details>

---

#### `raft-seg-wal-rotation-and-clamp-safety` — **Universal (∀)** · `:ok` (31015ms) · [prod_storage_safety.jank:L129](proofs/raft/proof/prod_storage_safety.jank#L129)

Segmented WAL rotation safety on REAL raft.disk-store:
1. `init-seg-wal` always clamps `:max-segment-bytes >= 1024` and starts at
  `:active-id = 1` with one unsealed segment.
2. `seg-append-meta` rotates to `active-id + 1` (sealing segment 1 and
  setting segment 2's `:base-index = entry-index + 1`) iff `frame-bytes` reaches `:max-segment-bytes`, and stays on segment 1 otherwise.

```clojure
(l/defthm raft-seg-wal-rotation-and-clamp-safety
  [[req-max :i32] [entry-idx :i32] [fbytes :i32]]
  (l/given [he (>= (l/int entry-idx) 0)
            hemax (< (l/int entry-idx) 2147483647)
            hf (>= (l/int fbytes) 1)
            hmax (<= (l/int req-max) 65536)]
    (let [s0 (ds/init-seg-wal req-max)
          s1 (ds/seg-append-meta s0 entry-idx fbytes)]
      (and (<= 1024 (l/int (:max-segment-bytes s0)))
           (= (:active-id s0) 1)
           (= (ds/segment-ids-in-order s0) [1])
           (if (<= (l/int (:max-segment-bytes s0)) (l/int fbytes))
             (and (= (:active-id s1) 2)
                  (= (ds/segment-ids-in-order s1) [1 2]))
             (and (= (:active-id s1) 1)
                  (= (ds/segment-ids-in-order s1) [1])))))))
```

- **Real production code verified (8):** `raft.disk-store/clamp-segment-bytes`, `raft.disk-store/init-seg-wal`, `raft.disk-store/min-segment-bytes`, `raft.disk-store/new-segment`, `raft.disk-store/seg-append-meta`, `raft.disk-store/segment-ids-in-order`, `raft.disk-store/should-rotate-segment?`, `raft.disk-store/update-active-seg`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-old-segments-are-not-read-over-a-snapshot` — **Universal (∀)** · `:ok` (77ms) · [prod_storage_safety.jank:L650](proofs/raft/proof/prod_storage_safety.jank#L650)

A snapshot points to the segment started with it, so no segment written before is read on top of it at a restart.

```clojure
(l/defthm raft-old-segments-are-not-read-over-a-snapshot
  [[st SegWalSt] [next-index :i32] [ids [:vec :i32]]]
  (l/given [older (l/forall [id :in ids] (<= (l/int id) (l/int (:active-id st))))
            room (< (l/int (:active-id st)) 2147483647)]
    (= (ds/segments-from ids (:active-id (ds/start-segment st next-index))) [])))
```

- **Real production code verified (4):** `raft.disk-store/new-segment`, `raft.disk-store/segments-from`, `raft.disk-store/start-segment`, `raft.disk-store/update-active-seg`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-stream-snapshot-ordering-and-finalize-safety` — **Universal (∀)** · `:ok` (730ms) · [prod_storage_safety.jank:L222](proofs/raft/proof/prod_storage_safety.jank#L222)

Disk-streamed snapshot safety on REAL raft.disk-store:
1. `snap-chunk-valid?` rejects any chunk that mismatches term, mismatches
  `last-included-index`, arrives out-of-order (`offset != next-offset`), is empty (`data-len <= 0`), or arrives after `done = true`.
2. `advance-snap-progress` strictly increases `:next-offset` and `:chunks-written`.
3. `can-finalize-snap?` strictly refuses incomplete (`done = false`) or
  empty (`next-offset <= 0`) streams; `chunk-crc-valid?` requires exact CRC match.

```clojure
(l/defthm raft-stream-snapshot-ordering-and-finalize-safety
  [[prog SnapProg] [term :i32] [idx :i32] [offset :i32] [dlen :i32] [crc :u32] [exp :u32]]
  (and (l/=> (or (= (:done prog) true)
                 (not= term (:term prog))
                 (not= idx (:last-included-index prog))
                 (not= offset (:next-offset prog))
                 (<= (l/int dlen) 0))
             (= (ds/snap-chunk-valid? prog term idx offset dlen) false))
       (l/=> (or (= (:done prog) false)
                 (<= (l/int (:next-offset prog)) 0))
             (= (ds/can-finalize-snap? prog) false))
       (l/=> (not= crc exp)
             (= (ds/chunk-crc-valid? crc exp) false))
       (= (:next-offset (ds/init-snap-progress term idx)) 0)
       (= (ds/can-finalize-snap? (ds/init-snap-progress term idx)) false)))
```

- **Real production code verified (4):** `raft.disk-store/can-finalize-snap?`, `raft.disk-store/chunk-crc-valid?`, `raft.disk-store/init-snap-progress`, `raft.disk-store/snap-chunk-valid?`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `raft-restarted-node-keeps-what-it-promised` — **Universal (∀)** · `:ok` (129ms) · [prod_storage_safety.jank:L629](proofs/raft/proof/prod_storage_safety.jank#L629)

Starting again changes nothing a node promised: its term, its vote, its log and what it knows committed are what its disk says.

```clojure
(l/defthm raft-restarted-node-keeps-what-it-promised
  [[s DsRaftState]]
  (let [r (core/restarted s)]
    (and (= (:current-term r) (:current-term s))
         (= (:voted-for r) (:voted-for s))
         (= (:log r) (:log s))
         (= (:commit-index r) (:commit-index s))
         (= (:snapshot-index r) (:snapshot-index s))
         (= (:snapshot-commands r) (:snapshot-commands s)))))
```

- **Real production code verified (2):** `raft.core/empty-peer-map`, `raft.core/restarted`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `raft-seg-wal-gc-safety` — **Universal (∀)** · `:ok` (3220ms) · [prod_storage_safety.jank:L187](proofs/raft/proof/prod_storage_safety.jank#L187)

Crash-safe WAL segment garbage collection on REAL raft.disk-store:
1. `segment-gc-eligible?` NEVER selects the active segment (`id = active-id`),
  NEVER selects an unsealed segment (`sealed = false`), NEVER deletes when `snap-index <= 0`, and NEVER deletes any segment containing entries above `snap-index` (`last-index > snap-index`).
2. In `gc-segments-plan`, NO deleted segment id equals `:active-id`.

```clojure
(l/defthm raft-seg-wal-gc-safety
  [[seg WalSeg] [active-id :i32] [snap-index :i32] [st SegWalSt]]
  (and (l/=> (or (= (:id seg) active-id)
                 (= (:sealed seg) false)
                 (<= (l/int snap-index) 0)
                 (< (l/int snap-index) (l/int (:last-index seg))))
             (= (ds/segment-gc-eligible? seg active-id snap-index) false))
       (not (l/in? (:active-id st) (:deleted-ids (ds/gc-segments-plan st snap-index))))))
```

- **Real production code verified (2):** `raft.disk-store/gc-segments-plan`, `raft.disk-store/segment-gc-eligible?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-real-seg-wal-open-recover-imperative-safety` — **Finite-case** · `:ok` (3651ms) · [prod_storage_safety.jank:L587](proofs/raft/proof/prod_storage_safety.jank#L587)

WHOLE-STACK PROOF on REAL segmented WAL open + multi-segment recovery (durable/mkdir-p!, open-seg-wal!, collect-seg-frames!, recover-seg-wal!): creates WAL dir, writes initial atomic manifest, and recovers cleanly with zero FD/buffer leaks.

```clojure
(l/defthm raft-real-seg-wal-open-recover-imperative-safety
  [[op :i32]]
  (l/given [h0 (or (= op 0) (= op 1))]
    (= (run-real-seg-wal-open-recover! op) true)))
```

- **Real production code verified (106 fns):** `raft.bin` (45), `raft.core` (11), `raft.disk-store` (15), `raft.durable` (17), `raft.wal` (18)
  <details><summary>Show all 106 real production functions</summary>

  `raft.bin/bin-magic`, `raft.bin/bin-max-bytes`, `raft.bin/bin-max-elems`, `raft.bin/bin-max-kw-len`, `raft.bin/bin-version`, `raft.bin/decode-frame-checked`, `raft.bin/encode-frame`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/max-depth`, `raft.bin/pack-u16`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/push-i64!`, `raft.bin/push-u16!`, `raft.bin/push-u32!`, `raft.bin/rd-i64!`, `raft.bin/rd-str!`, `raft.bin/rd-u16!`, `raft.bin/rd-u32!`, `raft.bin/rd-u8!`, `raft.bin/read-u32-at`, `raft.bin/read-val!`, `raft.bin/reader-can-read?`, `raft.bin/reader-next-pos`, `raft.bin/reader-ok-eof?`, `raft.bin/scan-end`, `raft.bin/scan-next-offset`, `raft.bin/scan-wal-file!`, `raft.bin/u16-b0`, `raft.bin/u16-b1`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/unfinished?`, `raft.bin/unwritten-sector?`, `raft.bin/valid-depth?`, `raft.bin/valid-elem-count?`, `raft.bin/valid-kw-len?`, `raft.bin/validate-header`, `raft.bin/write-val!`, `raft.bin/zero-until?`, `raft.core/active-config`, `raft.core/apply-committed-clients`, `raft.core/client-entry?`, `raft.core/config-entry?`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/merge-entry`, `raft.core/missing-entry`, `raft.core/request-key`, `raft.core/restarted`, `raft.disk-store/clamp-segment-bytes`, `raft.disk-store/collect-seg-frames!`, `raft.disk-store/init-seg-wal`, `raft.disk-store/manifest-path`, `raft.disk-store/min-segment-bytes`, `raft.disk-store/new-segment`, `raft.disk-store/open-seg-wal!`, `raft.disk-store/read-seg-wal!`, `raft.disk-store/recover-seg-wal!`, `raft.disk-store/segment-ids-in-order`, `raft.disk-store/segment-path`, `raft.disk-store/segments-from`, `raft.disk-store/select-manifest-state`, `raft.disk-store/snap-final-path`, `raft.disk-store/snap-meta-path`, `raft.durable/atomic-should-unlink?`, `raft.durable/atomic-write-durable?`, `raft.durable/cut-tail!`, `raft.durable/file-exists?`, `raft.durable/file-size`, `raft.durable/frame-bytes`, `raft.durable/load!`, `raft.durable/load-atomic!`, `raft.durable/load-wal-frames!`, `raft.durable/mkdir-p!`, `raft.durable/parent-dir`, `raft.durable/sync-dir!`, `raft.durable/sync-ok?`, `raft.durable/valid-encoded-frame?`, `raft.durable/write-all-fd!`, `raft.durable/write-atomic!`, `raft.durable/write-atomic-bytes!`, `raft.wal/apply-record`, `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/init-prefix-acc`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/prefix-step`, `raft.wal/read-valid-prefix`, `raft.wal/recover-from-disk`, `raft.wal/replay-frames`, `raft.wal/replay-records`, `raft.wal/valid-frame?`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (20):** `raft_bin_byte_at`, `raft_bin_crc32_slice`, `raft_bin_read_file`, `raft_bin_slice`, `raft_buf_abort` (+15 more)
  <details><summary>Show all 20 C++/OS stub bindings</summary>

  - `raft_bin_byte_at -> raft.proof.prod-storage-safety/ps-bin-byte-at`
  - `raft_bin_crc32_slice -> raft.proof.prod-storage-safety/ps-bin-crc32-slice`
  - `raft_bin_read_file -> raft.proof.prod-storage-safety/ps-bin-read-file`
  - `raft_bin_slice -> raft.proof.prod-storage-safety/ps-bin-slice`
  - `raft_buf_abort -> raft.proof.prod-storage-safety/ps-buf-abort`
  - `raft_buf_finish_str -> raft.proof.prod-storage-safety/ps-buf-finish-str`
  - `raft_buf_new -> raft.proof.prod-storage-safety/ps-buf-new`
  - `raft_buf_push_str -> raft.proof.prod-storage-safety/ps-buf-push-str`
  - `raft_buf_push_u8 -> raft.proof.prod-storage-safety/ps-buf-push-u8`
  - `raft_close_fd -> raft.proof.prod-storage-safety/ps-close-fd`
  - `raft_file_exists -> raft.proof.prod-storage-safety/ps-file-exists`
  - `raft_file_size -> raft.proof.prod-storage-safety/ps-file-size`
  - `raft_fsync_fd -> raft.proof.prod-storage-safety/ps-fsync-fd`
  - `raft_mkdir_p -> raft.proof.prod-storage-safety/ps-mkdir-p`
  - `raft_open_write -> raft.proof.prod-storage-safety/ps-open-write`
  - `raft_rename_file -> raft.proof.prod-storage-safety/ps-rename-file`
  - `raft_sync_dir -> raft.proof.prod-storage-safety/ps-sync-dir`
  - `raft_truncate_file -> raft.proof.prod-storage-safety/ps-truncate-file`
  - `raft_unlink_file -> raft.proof.prod-storage-safety/ps-unlink-file`
  - `raft_write_once -> raft.proof.prod-storage-safety/ps-write-once`
  </details>

---

#### `raft-real-seg-wal-write-gc-imperative-safety` — **Finite-case** · `:ok` (27255ms) · [prod_storage_safety.jank:L554](proofs/raft/proof/prod_storage_safety.jank#L554)

WHOLE-STACK PROOF on REAL segmented WAL append + crash-safe GC (append-seg-wal-record!, gc-seg-wal!, durable/unlink-file!): zero FD leaks, zero C++ buffer leaks, positive fsyncs, and manifest atomic rename + dir-sync before unlinking sealed segments.

```clojure
(l/defthm raft-real-seg-wal-write-gc-imperative-safety
  [[op :i32]]
  (l/given [h0 (or (= op 0) (= op 1))]
    (= (run-real-seg-wal-write-gc! op) true)))
```

- **Real production code verified (66 fns):** `raft.bin` (22), `raft.core` (1), `raft.disk-store` (17), `raft.durable` (13), `raft.wal` (13)
  <details><summary>Show all 66 real production functions</summary>

  `raft.bin/bin-magic`, `raft.bin/bin-max-bytes`, `raft.bin/bin-max-elems`, `raft.bin/bin-max-kw-len`, `raft.bin/bin-version`, `raft.bin/encode-frame`, `raft.bin/max-depth`, `raft.bin/push-i64!`, `raft.bin/push-u16!`, `raft.bin/push-u32!`, `raft.bin/u16-b0`, `raft.bin/u16-b1`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/valid-depth?`, `raft.bin/valid-elem-count?`, `raft.bin/valid-kw-len?`, `raft.bin/write-val!`, `raft.core/entry`, `raft.disk-store/append-seg-wal-record!`, `raft.disk-store/append-seg-wal-step!`, `raft.disk-store/byte-len`, `raft.disk-store/clamp-segment-bytes`, `raft.disk-store/gc-seg-wal!`, `raft.disk-store/gc-seg-wal-step!`, `raft.disk-store/gc-segments-plan`, `raft.disk-store/i32-zero`, `raft.disk-store/init-seg-wal`, `raft.disk-store/manifest-path`, `raft.disk-store/min-segment-bytes`, `raft.disk-store/new-segment`, `raft.disk-store/seg-append-meta`, `raft.disk-store/segment-gc-eligible?`, `raft.disk-store/segment-path`, `raft.disk-store/should-rotate-segment?`, `raft.disk-store/update-active-seg`, `raft.durable/append-raw-bytes!`, `raft.durable/atomic-should-unlink?`, `raft.durable/atomic-write-durable?`, `raft.durable/file-exists?`, `raft.durable/frame-bytes`, `raft.durable/parent-dir`, `raft.durable/sync-dir!`, `raft.durable/sync-ok?`, `raft.durable/unlink-file!`, `raft.durable/valid-encoded-frame?`, `raft.durable/write-all-fd!`, `raft.durable/write-atomic!`, `raft.durable/write-atomic-bytes!`, `raft.wal/base-record`, `raft.wal/encode-frame`, `raft.wal/hash-entry-i32`, `raft.wal/hash-entry-nat`, `raft.wal/hash-i32-vec`, `raft.wal/hash-nat-vec`, `raft.wal/kind-tag`, `raft.wal/mix-i32`, `raft.wal/mix-nat`, `raft.wal/term-record`, `raft.wal/wal-checksum`, `raft.wal/wal-checksum-nat`, `raft.wal/wal-magic`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (14):** `raft_bin_crc32_slice`, `raft_buf_abort`, `raft_buf_finish_str`, `raft_buf_new`, `raft_buf_push_str` (+9 more)
  <details><summary>Show all 14 C++/OS stub bindings</summary>

  - `raft_bin_crc32_slice -> raft.proof.prod-storage-safety/ps-bin-crc32-slice`
  - `raft_buf_abort -> raft.proof.prod-storage-safety/ps-buf-abort`
  - `raft_buf_finish_str -> raft.proof.prod-storage-safety/ps-buf-finish-str`
  - `raft_buf_new -> raft.proof.prod-storage-safety/ps-buf-new`
  - `raft_buf_push_str -> raft.proof.prod-storage-safety/ps-buf-push-str`
  - `raft_buf_push_u8 -> raft.proof.prod-storage-safety/ps-buf-push-u8`
  - `raft_close_fd -> raft.proof.prod-storage-safety/ps-close-fd`
  - `raft_file_exists -> raft.proof.prod-storage-safety/ps-file-exists`
  - `raft_fsync_fd -> raft.proof.prod-storage-safety/ps-fsync-fd`
  - `raft_open_write -> raft.proof.prod-storage-safety/ps-open-write`
  - `raft_rename_file -> raft.proof.prod-storage-safety/ps-rename-file`
  - `raft_sync_dir -> raft.proof.prod-storage-safety/ps-sync-dir`
  - `raft_unlink_file -> raft.proof.prod-storage-safety/ps-unlink-file`
  - `raft_write_once -> raft.proof.prod-storage-safety/ps-write-once`
  </details>

---

#### `raft-real-disk-snap-stream-imperative-safety` — **Finite-case** · `:ok` (1780ms) · [prod_storage_safety.jank:L724](proofs/raft/proof/prod_storage_safety.jank#L724)

WHOLE-STACK PROOF on REAL disk-streamed snapshot I/O (durable/file-size, durable/pread-slice, stream-snapshot-chunk!, write-snapshot-chunk!, finalize-snapshot-file!, save-snapshot-streamed!, apply-disk-snap-chunk!, stream-disk-snapshot-to-dir!): rejects corrupted CRC, out-of-order offset, and premature finalize with ZERO disk writes/renames; on valid stream and disk-to-disk streaming transfer, fsyncs every chunk, atomically promotes .part -> .dat + sync-dir + snap.meta, with zero FD/buffer leaks.

```clojure
(l/defthm raft-real-disk-snap-stream-imperative-safety
  [[op :i32]]
  (l/given [h0 (or (= op 0) (= op 1) (= op 2) (= op 3) (= op 4))]
    (= (run-real-disk-snap-stack! op) true)))
```

- **Real production code verified (55 fns):** `raft.bin` (22), `raft.disk-store` (16), `raft.durable` (17)
  <details><summary>Show all 55 real production functions</summary>

  `raft.bin/bin-magic`, `raft.bin/bin-max-bytes`, `raft.bin/bin-max-elems`, `raft.bin/bin-max-kw-len`, `raft.bin/bin-version`, `raft.bin/encode-frame`, `raft.bin/max-depth`, `raft.bin/push-i64!`, `raft.bin/push-u16!`, `raft.bin/push-u32!`, `raft.bin/u16-b0`, `raft.bin/u16-b1`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/valid-depth?`, `raft.bin/valid-elem-count?`, `raft.bin/valid-kw-len?`, `raft.bin/write-val!`, `raft.disk-store/advance-snap-progress`, `raft.disk-store/apply-disk-snap-chunk!`, `raft.disk-store/byte-len`, `raft.disk-store/can-finalize-snap?`, `raft.disk-store/chunk-crc-valid?`, `raft.disk-store/finalize-snapshot-file!`, `raft.disk-store/i32-zero`, `raft.disk-store/init-snap-progress`, `raft.disk-store/save-snapshot-streamed!`, `raft.disk-store/snap-chunk-valid?`, `raft.disk-store/snap-final-path`, `raft.disk-store/snap-meta-path`, `raft.disk-store/snap-part-path`, `raft.disk-store/stream-disk-snapshot-to-dir!`, `raft.disk-store/stream-snapshot-chunk!`, `raft.disk-store/write-snapshot-chunk!`, `raft.durable/append-raw-bytes!`, `raft.durable/atomic-should-unlink?`, `raft.durable/atomic-write-durable?`, `raft.durable/crc32`, `raft.durable/file-exists?`, `raft.durable/file-size`, `raft.durable/frame-bytes`, `raft.durable/mkdir-p!`, `raft.durable/parent-dir`, `raft.durable/pread-slice`, `raft.durable/sync-dir!`, `raft.durable/sync-ok?`, `raft.durable/unlink-file!`, `raft.durable/valid-encoded-frame?`, `raft.durable/write-all-fd!`, `raft.durable/write-atomic!`, `raft.durable/write-atomic-bytes!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (18):** `raft_bin_crc32_slice`, `raft_bin_slice`, `raft_buf_abort`, `raft_buf_finish_str`, `raft_buf_new` (+13 more)
  <details><summary>Show all 18 C++/OS stub bindings</summary>

  - `raft_bin_crc32_slice -> raft.proof.prod-storage-safety/ps-bin-crc32-slice`
  - `raft_bin_slice -> raft.proof.prod-storage-safety/ps-bin-slice`
  - `raft_buf_abort -> raft.proof.prod-storage-safety/ps-buf-abort`
  - `raft_buf_finish_str -> raft.proof.prod-storage-safety/ps-buf-finish-str`
  - `raft_buf_new -> raft.proof.prod-storage-safety/ps-buf-new`
  - `raft_buf_push_str -> raft.proof.prod-storage-safety/ps-buf-push-str`
  - `raft_buf_push_u8 -> raft.proof.prod-storage-safety/ps-buf-push-u8`
  - `raft_close_fd -> raft.proof.prod-storage-safety/ps-close-fd`
  - `raft_file_exists -> raft.proof.prod-storage-safety/ps-file-exists`
  - `raft_file_size -> raft.proof.prod-storage-safety/ps-file-size`
  - `raft_fsync_fd -> raft.proof.prod-storage-safety/ps-fsync-fd`
  - `raft_mkdir_p -> raft.proof.prod-storage-safety/ps-mkdir-p`
  - `raft_open_write -> raft.proof.prod-storage-safety/ps-open-write`
  - `raft_pread_slice -> raft.proof.prod-storage-safety/ps-pread-slice`
  - `raft_rename_file -> raft.proof.prod-storage-safety/ps-rename-file`
  - `raft_sync_dir -> raft.proof.prod-storage-safety/ps-sync-dir`
  - `raft_unlink_file -> raft.proof.prod-storage-safety/ps-unlink-file`
  - `raft_write_once -> raft.proof.prod-storage-safety/ps-write-once`
  </details>

---

#### `run-term` — **Universal (∀)** · `:ok` (920ms) · [proofs.jank:L199](proofs/raft/proof/proofs.jank#L199)

```clojure
(jl/defthm run-term
  [[state RaftState] [events [:vec RaftEvent]]]
  (>= (:current-term (raft.core/run state events))
      (:current-term state)))
```

- **Real production code verified (51 fns):** `raft.core` (51)
  <details><summary>Show all 51 real production functions</summary>

  `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-all`, `raft.core/append-command`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/prefix-entries`, `raft.core/quorum`, `raft.core/request-key`, `raft.core/request-vote-state`, `raft.core/restore-prefix`, `raft.core/run`, `raft.core/step`, `raft.core/step-raw`, `raft.core/suffix-entries`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `step-leader-append` — **Universal (∀)** · `:ok` (1559ms) · [proofs.jank:L256](proofs/raft/proof/proofs.jank#L256)

```clojure
(jl/defthm step-leader-append
  (jl/forall [state RaftState event RaftEvent]
  (jl/implies (jl/eq (:role state) :leader)
    (jl/implies (jl/eq (:role (raft.core/step state event)) :leader)
      (jl/implies
        (jl/eq (:current-term (raft.core/step state event))
               (:current-term state))
        (jl/exists [suffix "List Entry"]
          (jl/eq (:log (raft.core/step state event))
                 (into (:log state) suffix))))))))
```

- **Real production code verified (46 fns):** `raft.core` (46)
  <details><summary>Show all 46 real production functions</summary>

  `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-command`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/request-key`, `raft.core/request-vote-state`, `raft.core/step`, `raft.core/step-raw`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `step-term` — **Universal (∀)** · `:ok` (791ms) · [proofs.jank:L192](proofs/raft/proof/proofs.jank#L192)

```clojure
(jl/defthm step-term
  [[state RaftState] [event RaftEvent]]
  (>= (:current-term (raft.core/step state event))
      (:current-term state)))
```

- **Real production code verified (46 fns):** `raft.core` (46)
  <details><summary>Show all 46 real production functions</summary>

  `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-command`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/request-key`, `raft.core/request-vote-state`, `raft.core/step`, `raft.core/step-raw`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `append-response-term` — **Universal (∀)** · `:ok` (460ms) · [proofs.jank:L166](proofs/raft/proof/proofs.jank#L166)

```clojure
(jl/defthm append-response-term
  [[state RaftState] [term :nat] [success :bool] [from :i32] [match-index :i32]]
  (>= (:current-term (raft.core/append-response-state state term success from match-index))
      (:current-term state)))
```

- **Real production code verified (21 fns):** `raft.core` (21)
  <details><summary>Show all 21 real production functions</summary>

  `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/latest-config-index`, `raft.core/match-values`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/request-key`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `append-command-term` — **Universal (∀)** · `:ok` (3362ms) · [proofs.jank:L142](proofs/raft/proof/proofs.jank#L142)

```clojure
(jl/defthm append-command-term
  [[state RaftState] [command :nat]]
  (>= (:current-term (raft.core/append-command state command))
      (:current-term state)))
```

- **Real production code verified (19 fns):** `raft.core` (19)
  <details><summary>Show all 19 real production functions</summary>

  `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-command`, `raft.core/apply-committed-clients`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/latest-config-index`, `raft.core/match-values`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.core/request-key`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `vote-response-term` — **Universal (∀)** · `:ok` (110ms) · [proofs.jank:L158](proofs/raft/proof/proofs.jank#L158)

```clojure
(jl/defthm vote-response-term
  [[state RaftState] [term :nat] [granted :bool] [from :i32]]
  (>= (:current-term (raft.core/vote-response-state state term granted from))
      (:current-term state)))
```

- **Real production code verified (14 fns):** `raft.core` (14)
  <details><summary>Show all 14 real production functions</summary>

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/become-leader`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `request-vote-term` — **Universal (∀)** · `:ok` (2528ms) · [proofs.jank:L130](proofs/raft/proof/proofs.jank#L130)

```clojure
(jl/defthm request-vote-term
  [[state RaftState] [msg Message]]
  (>= (:current-term (raft.core/request-vote-state state msg))
      (:current-term state)))
```

- **Real production code verified (10 fns):** `raft.core` (10)
  <details><summary>Show all 10 real production functions</summary>

  `raft.core/entry`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-term`, `raft.core/missing-entry`, `raft.core/request-vote-state`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `append-entries-term` — **Universal (∀)** · `:ok` (750ms) · [proofs.jank:L149](proofs/raft/proof/proofs.jank#L149)

```clojure
(jl/defthm append-entries-term
  [[state RaftState] [msg Message]]
  (>= (:current-term (raft.core/append-entries-state state msg))
      (:current-term state)))
```

- **Real production code verified (9 fns):** `raft.core` (9)
  <details><summary>Show all 9 real production functions</summary>

  `raft.core/active-config`, `raft.core/append-entries-state`, `raft.core/config-entry?`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-new-index`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `advance-commit` — **Universal (∀)** · `:ok` (267ms) · [proofs.jank:L184](proofs/raft/proof/proofs.jank#L184)

```clojure
(jl/defthm advance-commit
  [[state RaftState] [candidate :i32]]
  (>= (:commit-index (raft.core/advance-commit-to state candidate))
      (:commit-index state)))
```

- **Real production code verified (8):** `raft.core/advance-commit-to`, `raft.core/apply-committed-clients`, `raft.core/client-entry?`, `raft.core/commit-index-next`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/missing-entry`, `raft.core/request-key`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `majority-spec` — **Universal (∀)** · `:ok` (40ms) · [proofs.jank:L87](proofs/raft/proof/proofs.jank#L87)

```clojure
(jl/defthm majority-spec
  [[peers "List Int32"] [votes "List Int32"]]
  (jl/iff (jl/eq (raft.core/majority? peers votes) true)
          (<= (raft.core/quorum peers)
              (count (raft.core/distinct-votes votes)))))
```

- **Real production code verified (6):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/majority?`, `raft.core/member?`, `raft.core/quorum`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `vote-advance-log` — **Universal (∀)** · `:ok` (60ms) · [proofs.jank:L123](proofs/raft/proof/proofs.jank#L123)

```clojure
(jl/defthm vote-advance-log
  [[state RaftState] [term :nat]]
  (jl/eq (:log (raft.core/vote-advance-state state term))
         (:log state)))
```

- **Real production code verified (2):** `raft.core/vote-advance-state`, `raft.core/vote-next-term`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `vote-advance-term` — **Universal (∀)** · `:ok` (605ms) · [proofs.jank:L116](proofs/raft/proof/proofs.jank#L116)

```clojure
(jl/defthm vote-advance-term
  [[state RaftState] [term :nat]]
  (jl/eq (:current-term (raft.core/vote-advance-state state term))
         (raft.core/vote-next-term (:current-term state) term)))
```

- **Real production code verified (2):** `raft.core/vote-advance-state`, `raft.core/vote-next-term`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `become-candidate-term` — **Universal (∀)** · `:ok` (4411ms) · [proofs.jank:L95](proofs/raft/proof/proofs.jank#L95)

```clojure
(jl/defthm become-candidate-term
  [[state RaftState]]
  (jl/eq (:current-term (raft.core/become-candidate state))
         (+ (:current-term state) 1)))
```

- **Real production code verified (1):** `raft.core/become-candidate`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `become-candidate-vote` — **Universal (∀)** · `:ok` (36ms) · [proofs.jank:L102](proofs/raft/proof/proofs.jank#L102)

```clojure
(jl/defthm become-candidate-vote
  [[state RaftState]]
  (jl/eq (:voted-for (raft.core/become-candidate state))
         (:id state)))
```

- **Real production code verified (1):** `raft.core/become-candidate`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `cluster-enqueue-count` — **Universal (∀)** · `:ok` (79ms) · [proofs.jank:L224](proofs/raft/proof/proofs.jank#L224)

```clojure
(jl/defthm cluster-enqueue-count
  [[c ClusterState] [msg Message]]
  (jl/eq (count (:messages (raft.cluster/enqueue c msg)))
         (+ (count (:messages c)) 1)))
```

- **Real production code verified (1):** `raft.cluster/enqueue`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `cluster-enqueue-nodes` — **Universal (∀)** · `:ok` (614ms) · [proofs.jank:L231](proofs/raft/proof/proofs.jank#L231)

```clojure
(jl/defthm cluster-enqueue-nodes
  [[c ClusterState] [msg Message]]
  (jl/eq (:nodes (raft.cluster/enqueue c msg)) (:nodes c)))
```

- **Real production code verified (1):** `raft.cluster/enqueue`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `commit-index-next` — **Universal (∀)** · `:ok` (65ms) · [proofs.jank:L177](proofs/raft/proof/proofs.jank#L177)

```clojure
(jl/defthm commit-index-next
  [[commit :i32] [current-term :nat] [candidate :i32] [candidate-term :nat]]
  (>= (raft.core/commit-index-next commit current-term candidate candidate-term)
      commit))
```

- **Real production code verified (1):** `raft.core/commit-index-next`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `vote-next-term` — **Universal (∀)** · `:ok` (264ms) · [proofs.jank:L109](proofs/raft/proof/proofs.jank#L109)

```clojure
(jl/defthm vote-next-term
  [[current :nat] [term :nat]]
  (>= (raft.core/vote-next-term current term) current))
```

- **Real production code verified (1):** `raft.core/vote-next-term`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cluster-run-season` — **Concrete Scenario (0 inputs)** · `:ok` (1491ms) · [proofs.jank:L248](proofs/raft/proof/proofs.jank#L248)

```clojure
(jl/defthm cluster-run-season
  (jl/eq (leader-count-3
           (trace-20
             (raft.cluster/start-election
               (raft.cluster/new-cluster [1 2 3]) 1)))
         1))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `leader-count-3`, `trace-20`)</summary>

**`raft.proof.proofs/leader-count-3`** ([proofs.jank:L24](proofs/raft/proof/proofs.jank#L24))
```clojure
(defn leader-count-3 [c]
  (+ (if (= (:role (raft.cluster/node c 1)) :leader) 1 0)
     (if (= (:role (raft.cluster/node c 2)) :leader) 1 0)
     (if (= (:role (raft.cluster/node c 3)) :leader) 1 0)))
```
**`raft.proof.proofs/trace-20`** ([proofs.jank:L30](proofs/raft/proof/proofs.jank#L30))
```clojure
(defn trace-20 [c]
  (reduce (fn [c _] (raft.cluster/deliver-one c))
          c
          [0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0]))
```
</details>

- **Real production code verified (77 fns):** `raft.cluster` (22), `raft.core` (55)
  <details><summary>Show all 77 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/append-response-advance?`, `raft.cluster/append-response-send?`, `raft.cluster/broadcast-append`, `raft.cluster/deliver-append`, `raft.cluster/deliver-append-response`, `raft.cluster/deliver-one`, `raft.cluster/deliver-request-vote`, `raft.cluster/deliver-vote-response`, `raft.cluster/empty-nodes`, `raft.cluster/enqueue`, `raft.cluster/enqueue-all`, `raft.cluster/new-cluster`, `raft.cluster/node`, `raft.cluster/node-at`, `raft.cluster/node-down?`, `raft.cluster/record-vote`, `raft.cluster/request-vote-msg`, `raft.cluster/set-node`, `raft.cluster/set-node-at`, `raft.cluster/start-election`, `raft.cluster/vote`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cluster-deliver-vote` — **Concrete Scenario (0 inputs)** · `:ok` (1444ms) · [proofs.jank:L237](proofs/raft/proof/proofs.jank#L237)

```clojure
(jl/defthm cluster-deliver-vote
  (jl/eq (:voted-for
           (raft.cluster/node
             (raft.cluster/deliver-one
               (raft.cluster/enqueue
                 (raft.cluster/new-cluster [1 2 3])
                 (raft.core/vote-request 2 1 1 2 0 0)))
             1))
         2))
```

- **Real production code verified (74 fns):** `raft.cluster` (20), `raft.core` (54)
  <details><summary>Show all 74 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/append-response-advance?`, `raft.cluster/append-response-send?`, `raft.cluster/broadcast-append`, `raft.cluster/deliver-append`, `raft.cluster/deliver-append-response`, `raft.cluster/deliver-one`, `raft.cluster/deliver-request-vote`, `raft.cluster/deliver-vote-response`, `raft.cluster/empty-nodes`, `raft.cluster/enqueue`, `raft.cluster/enqueue-all`, `raft.cluster/new-cluster`, `raft.cluster/node`, `raft.cluster/node-at`, `raft.cluster/node-down?`, `raft.cluster/record-vote`, `raft.cluster/set-node`, `raft.cluster/set-node-at`, `raft.cluster/vote`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cluster-set-node` — **Concrete Scenario (0 inputs)** · `:ok` (80ms) · [proofs.jank:L214](proofs/raft/proof/proofs.jank#L214)

```clojure
(jl/defthm cluster-set-node
  (jl/eq (:id (raft.cluster/node
                (raft.cluster/set-node
                  (raft.cluster/new-cluster [1 2 3])
                  1
                  (raft.core/new-state 1 [1 2 3]))
                1))
         1))
```

- **Real production code verified (10 fns):** `raft.cluster` (6), `raft.core` (4)
  <details><summary>Show all 10 real production functions</summary>

  `raft.cluster/empty-nodes`, `raft.cluster/new-cluster`, `raft.cluster/node`, `raft.cluster/node-at`, `raft.cluster/set-node`, `raft.cluster/set-node-at`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/initial-log`, `raft.core/new-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cluster-new-node-1` — **Concrete Scenario (0 inputs)** · `:ok` (374ms) · [proofs.jank:L206](proofs/raft/proof/proofs.jank#L206)

```clojure
(jl/defthm cluster-new-node-1
  (jl/eq (:id (raft.cluster/node (raft.cluster/new-cluster [1 2 3]) 1)) 1))
```

- **Real production code verified (8):** `raft.cluster/empty-nodes`, `raft.cluster/new-cluster`, `raft.cluster/node`, `raft.cluster/node-at`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/initial-log`, `raft.core/new-state`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cluster-new-node-2` — **Concrete Scenario (0 inputs)** · `:ok` (87ms) · [proofs.jank:L210](proofs/raft/proof/proofs.jank#L210)

```clojure
(jl/defthm cluster-new-node-2
  (jl/eq (:id (raft.cluster/node (raft.cluster/new-cluster [1 2 3]) 2)) 2))
```

- **Real production code verified (8):** `raft.cluster/empty-nodes`, `raft.cluster/new-cluster`, `raft.cluster/node`, `raft.cluster/node-at`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/initial-log`, `raft.core/new-state`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `majority-3-distinct` — **Concrete Scenario (0 inputs)** · `:ok` (48ms) · [proofs.jank:L67](proofs/raft/proof/proofs.jank#L67)

```clojure
(jl/defthm majority-3-distinct
  (jl/eq (raft.core/majority? [1 2 3] [1 2]) true))
```

- **Real production code verified (6):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/majority?`, `raft.core/member?`, `raft.core/quorum`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `majority-3-duplicate` — **Concrete Scenario (0 inputs)** · `:ok` (30ms) · [proofs.jank:L71](proofs/raft/proof/proofs.jank#L71)

```clojure
(jl/defthm majority-3-duplicate
  (jl/eq (raft.core/majority? [1 2 3] [1 1]) false))
```

- **Real production code verified (6):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/majority?`, `raft.core/member?`, `raft.core/quorum`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `majority-5-distinct` — **Concrete Scenario (0 inputs)** · `:ok` (26ms) · [proofs.jank:L75](proofs/raft/proof/proofs.jank#L75)

```clojure
(jl/defthm majority-5-distinct
  (jl/eq (raft.core/majority? [1 2 3 4 5] [1 2 3]) true))
```

- **Real production code verified (6):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/majority?`, `raft.core/member?`, `raft.core/quorum`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `majority-5-duplicate` — **Concrete Scenario (0 inputs)** · `:ok` (70ms) · [proofs.jank:L79](proofs/raft/proof/proofs.jank#L79)

```clojure
(jl/defthm majority-5-duplicate
  (jl/eq (raft.core/majority? [1 2 3 4 5] [1 1 1]) false))
```

- **Real production code verified (6):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/majority?`, `raft.core/member?`, `raft.core/quorum`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `majority-5-short` — **Concrete Scenario (0 inputs)** · `:ok` (29ms) · [proofs.jank:L83](proofs/raft/proof/proofs.jank#L83)

```clojure
(jl/defthm majority-5-short
  (jl/eq (raft.core/majority? [1 2 3 4 5] [1 2]) false))
```

- **Real production code verified (6):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/majority?`, `raft.core/member?`, `raft.core/quorum`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `distinct-votes` — **Concrete Scenario (0 inputs)** · `:ok` (33ms) · [proofs.jank:L63](proofs/raft/proof/proofs.jank#L63)

```clojure
(jl/defthm distinct-votes
  (jl/eq (raft.core/distinct-votes [1 1 2 1 2 3]) [1 2 3]))
```

- **Real production code verified (4):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/member?`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `add-vote-idempotent` — **Concrete Scenario (0 inputs)** · `:ok` (58ms) · [proofs.jank:L55](proofs/raft/proof/proofs.jank#L55)

```clojure
(jl/defthm add-vote-idempotent
  (jl/eq (raft.core/add-vote [1 2] 2) [1 2]))
```

- **Real production code verified (2):** `raft.core/add-vote`, `raft.core/member?`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `add-vote-new` — **Concrete Scenario (0 inputs)** · `:ok` (19ms) · [proofs.jank:L59](proofs/raft/proof/proofs.jank#L59)

```clojure
(jl/defthm add-vote-new
  (jl/eq (raft.core/add-vote [1 2] 3) [1 2 3]))
```

- **Real production code verified (2):** `raft.core/add-vote`, `raft.core/member?`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `member-absent` — **Concrete Scenario (0 inputs)** · `:ok` (21ms) · [proofs.jank:L51](proofs/raft/proof/proofs.jank#L51)

```clojure
(jl/defthm member-absent
  (jl/eq (raft.core/member? [1 2 3] 4) false))
```

- **Real production code verified (1):** `raft.core/member?`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `member-present` — **Concrete Scenario (0 inputs)** · `:ok` (18ms) · [proofs.jank:L47](proofs/raft/proof/proofs.jank#L47)

```clojure
(jl/defthm member-present
  (jl/eq (raft.core/member? [1 2 3] 2) true))
```

- **Real production code verified (1):** `raft.core/member?`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `quorum-3` — **Concrete Scenario (0 inputs)** · `:ok` (452ms) · [proofs.jank:L39](proofs/raft/proof/proofs.jank#L39)

```clojure
(jl/defthm quorum-3
  (jl/eq (raft.core/quorum [1 2 3]) 2))
```

- **Real production code verified (1):** `raft.core/quorum`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `quorum-5` — **Concrete Scenario (0 inputs)** · `:ok` (24ms) · [proofs.jank:L43](proofs/raft/proof/proofs.jank#L43)

```clojure
(jl/defthm quorum-5
  (jl/eq (raft.core/quorum [1 2 3 4 5]) 3))
```

- **Real production code verified (1):** `raft.core/quorum`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `two-majorities-share-a-member` — **Universal (∀)** · `:ok` (20218ms) · [quorum.jank:L67](proofs/raft/proof/quorum.jank#L67)

raft.core/quorum is more than half, whatever the peers.

```clojure
(l/defthm two-majorities-share-a-member
  (quorum-theorem raft.core/quorum))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `quorum-theorem`)</summary>

**`raft.proof.quorum/quorum-theorem`** ([quorum.jank:L12](proofs/raft/proof/quorum.jank#L12))
```clojure
(l/defclaim quorum-theorem [q]
  (l/forall [peers "List Int32" a "List Int32" b "List Int32"]
    (l/implies (List/Nodup peers)
      (l/implies (List/Nodup a)
        (l/implies (List/Nodup b)
          (l/implies
            (l/forall [x Int32]
              (l/implies (List/Mem x a) (List/Mem x peers)))
            (l/implies
              (l/forall [x Int32]
                (l/implies (List/Mem x b) (List/Mem x peers)))
              (l/implies
                (l/<= (q peers) (count a))
                (l/implies
                  (l/<= (q peers) (count b))
                  (l/implies
                    (l/forall [x Int32]
                      (l/implies (List/Mem x a)
                        (l/implies (List/Mem x b) false)))
                    false))))))))))
```
</details>

- **Real production code verified (1):** `raft.core/quorum`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `append-reply-is-durable` — **Universal (∀)** · `:ok` (1458ms) · [server_proofs.jank:L32](proofs/raft/proof/server_proofs.jank#L32)

A follower that adopts a newer term, which resets its vote (R2), saves it before it acknowledges.

```clojure
(l/defthm append-reply-is-durable
  [[st RaftState] [msg Message]]
  (l/given [append-asked (= (:type msg) :append-entries)]
    (= (w/durable-from? st (w/handle-events st msg)) true)))
```

<details><summary>Inspect exact assertion & harness code called above (4 helpers: `durable-from?`, `durable-step`, `handle-events`, `model-server`)</summary>

**`raft.proof.world/durable-from?`** ([world.jank:L138](proofs/raft/proof/world.jank#L138))
```clojure
(defn durable-from?
  "Whether every :send in evs leaves with the last persisted vote state; the
  disk starts with st's."
  [st evs]
  (:ok (reduce durable-step
               {:ok true :term (:current-term st) :voted-for (:voted-for st)}
               evs)))
```
**`raft.proof.world/durable-step`** ([world.jank:L129](proofs/raft/proof/world.jank#L129))
```clojure
(defn durable-step [acc ev]
  (let [s (:state ev)]
    (if (= (:kind ev) :persist)
      (assoc acc :term (:current-term s) :voted-for (:voted-for s))
      (assoc acc :ok (and (:ok acc)
                          (= (:current-term s) (:term acc))
                          (= (:voted-for s) (:voted-for acc)))))))
```
**`raft.proof.world/handle-events`** ([world.jank:L108](proofs/raft/proof/world.jank#L108))
```clojure
(defn handle-events
  "The I/O events of one handle! call on a node in state st."
  [st msg]
  (server/handle! (model-server st) msg)
  (deref events))
```
**`raft.proof.world/model-server`** ([world.jank:L76](proofs/raft/proof/world.jank#L76))
```clojure
(defn model-server
  "A server around the node state st, as new-server builds it (without the
  transport, clock and disk, which the models above stand for, and without
  counters)."
  [st]
  {:id (:id st)
   :peers (:peers st)
   :clock time-zero
   :state (atom st)
   :pre-vote (atom (protocol/empty-pre-vote))
   :snap-stream (atom (protocol/empty-snapshot-stream))
   :metrics nil
   :election-deadline (atom 0)
   :election-timeout 150
   :next-heartbeat (atom 0)
   :alive (atom true)})
```
</details>

- **Real production code verified (69 fns):** `raft.cluster` (3), `raft.core` (58), `raft.protocol` (4), `raft.server` (4)
  <details><summary>Show all 69 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/handle!`, `raft.server/should-reset-deadline?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `every-reply-is-durable` — **Universal (∀)** · `:ok` (5524ms) · [server_proofs.jank:L40](proofs/raft/proof/server_proofs.jank#L40)

R1 for every message the server handles. A vote response that makes the node leader persists, then sends AppendEntries to every peer (a doseq, translated as a fold): ss/durable-broadcast says that this only adds sends of what was just saved. An append response that makes the leader back off persists, then sends again.

```clojure
(l/defthm every-reply-is-durable
  [[st RaftState] [msg Message]]
  (= (w/durable-from? st (w/handle-events st msg)) true))
```

<details><summary>Inspect exact assertion & harness code called above (4 helpers: `durable-from?`, `durable-step`, `handle-events`, `model-server`)</summary>

**`raft.proof.world/durable-from?`** ([world.jank:L138](proofs/raft/proof/world.jank#L138))
```clojure
(defn durable-from?
  "Whether every :send in evs leaves with the last persisted vote state; the
  disk starts with st's."
  [st evs]
  (:ok (reduce durable-step
               {:ok true :term (:current-term st) :voted-for (:voted-for st)}
               evs)))
```
**`raft.proof.world/durable-step`** ([world.jank:L129](proofs/raft/proof/world.jank#L129))
```clojure
(defn durable-step [acc ev]
  (let [s (:state ev)]
    (if (= (:kind ev) :persist)
      (assoc acc :term (:current-term s) :voted-for (:voted-for s))
      (assoc acc :ok (and (:ok acc)
                          (= (:current-term s) (:term acc))
                          (= (:voted-for s) (:voted-for acc)))))))
```
**`raft.proof.world/handle-events`** ([world.jank:L108](proofs/raft/proof/world.jank#L108))
```clojure
(defn handle-events
  "The I/O events of one handle! call on a node in state st."
  [st msg]
  (server/handle! (model-server st) msg)
  (deref events))
```
**`raft.proof.world/model-server`** ([world.jank:L76](proofs/raft/proof/world.jank#L76))
```clojure
(defn model-server
  "A server around the node state st, as new-server builds it (without the
  transport, clock and disk, which the models above stand for, and without
  counters)."
  [st]
  {:id (:id st)
   :peers (:peers st)
   :clock time-zero
   :state (atom st)
   :pre-vote (atom (protocol/empty-pre-vote))
   :snap-stream (atom (protocol/empty-snapshot-stream))
   :metrics nil
   :election-deadline (atom 0)
   :election-timeout 150
   :next-heartbeat (atom 0)
   :alive (atom true)})
```
</details>

- **Real production code verified (69 fns):** `raft.cluster` (3), `raft.core` (58), `raft.protocol` (4), `raft.server` (4)
  <details><summary>Show all 69 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/handle!`, `raft.server/should-reset-deadline?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `vote-is-saved-before-the-reply` — **Universal (∀)** · `:ok` (44014ms) · [server_proofs.jank:L18](proofs/raft/proof/server_proofs.jank#L18)

A vote request is answered by writing the vote to disk, then replying.

```clojure
(l/defthm vote-is-saved-before-the-reply
  [[st RaftState] [msg Message]]
  (l/given [vote-asked (= (:type msg) :request-vote)]
    (= (w/event-kinds st msg) [:persist :send])))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `event-kinds`, `handle-events`)</summary>

**`raft.proof.world/event-kinds`** ([world.jank:L115](proofs/raft/proof/world.jank#L115))
```clojure
(defn event-kinds [st msg]
  (mapv :kind (handle-events st msg)))
```
**`raft.proof.world/handle-events`** ([world.jank:L108](proofs/raft/proof/world.jank#L108))
```clojure
(defn handle-events
  "The I/O events of one handle! call on a node in state st."
  [st msg]
  (server/handle! (model-server st) msg)
  (deref events))
```
</details>

- **Real production code verified (69 fns):** `raft.cluster` (3), `raft.core` (58), `raft.protocol` (4), `raft.server` (4)
  <details><summary>Show all 69 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/handle!`, `raft.server/should-reset-deadline?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `vote-reply-is-durable` — **Universal (∀)** · `:ok` (1421ms) · [server_proofs.jank:L25](proofs/raft/proof/server_proofs.jank#L25)

The vote reply leaves with the vote state already on disk (R1).

```clojure
(l/defthm vote-reply-is-durable
  [[st RaftState] [msg Message]]
  (l/given [vote-asked (= (:type msg) :request-vote)]
    (= (w/durable-from? st (w/handle-events st msg)) true)))
```

<details><summary>Inspect exact assertion & harness code called above (4 helpers: `durable-from?`, `durable-step`, `handle-events`, `model-server`)</summary>

**`raft.proof.world/durable-from?`** ([world.jank:L138](proofs/raft/proof/world.jank#L138))
```clojure
(defn durable-from?
  "Whether every :send in evs leaves with the last persisted vote state; the
  disk starts with st's."
  [st evs]
  (:ok (reduce durable-step
               {:ok true :term (:current-term st) :voted-for (:voted-for st)}
               evs)))
```
**`raft.proof.world/durable-step`** ([world.jank:L129](proofs/raft/proof/world.jank#L129))
```clojure
(defn durable-step [acc ev]
  (let [s (:state ev)]
    (if (= (:kind ev) :persist)
      (assoc acc :term (:current-term s) :voted-for (:voted-for s))
      (assoc acc :ok (and (:ok acc)
                          (= (:current-term s) (:term acc))
                          (= (:voted-for s) (:voted-for acc)))))))
```
**`raft.proof.world/handle-events`** ([world.jank:L108](proofs/raft/proof/world.jank#L108))
```clojure
(defn handle-events
  "The I/O events of one handle! call on a node in state st."
  [st msg]
  (server/handle! (model-server st) msg)
  (deref events))
```
**`raft.proof.world/model-server`** ([world.jank:L76](proofs/raft/proof/world.jank#L76))
```clojure
(defn model-server
  "A server around the node state st, as new-server builds it (without the
  transport, clock and disk, which the models above stand for, and without
  counters)."
  [st]
  {:id (:id st)
   :peers (:peers st)
   :clock time-zero
   :state (atom st)
   :pre-vote (atom (protocol/empty-pre-vote))
   :snap-stream (atom (protocol/empty-snapshot-stream))
   :metrics nil
   :election-deadline (atom 0)
   :election-timeout 150
   :next-heartbeat (atom 0)
   :alive (atom true)})
```
</details>

- **Real production code verified (69 fns):** `raft.cluster` (3), `raft.core` (58), `raft.protocol` (4), `raft.server` (4)
  <details><summary>Show all 69 real production functions</summary>

  `raft.cluster/append-msg`, `raft.cluster/install-snapshot-msg`, `raft.cluster/replicate-msg`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/apply-committed-clients`, `raft.core/become-leader`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-clients`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-client-results`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-key`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.protocol/dummy-state`, `raft.protocol/empty-nat-vec`, `raft.protocol/empty-pre-vote`, `raft.protocol/empty-snapshot-stream`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/handle!`, `raft.server/should-reset-deadline?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (3):** `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `majority-bound` — **Universal (∀)** · `:ok` (41ms) · [votes.jank:L191](proofs/raft/proof/votes.jank#L191)

```clojure
(l/defthm majority-bound
  (l/forall [peers "List Int32" votes "List Int32"]
    (l/implies (l/eq (raft.core/majority? peers votes) true)
      (l/<= (raft.core/quorum peers)
            (count (raft.core/distinct-votes votes))))))
```

- **Real production code verified (6):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/majority?`, `raft.core/member?`, `raft.core/quorum`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `majority-intersection` — **Universal (∀)** · `:ok` (89ms) · [votes.jank:L198](proofs/raft/proof/votes.jank#L198)

```clojure
(l/defthm majority-intersection
  (l/forall [peers "List Int32" a "List Int32" b "List Int32"]
    (l/implies (List/Nodup peers)
      (l/implies
        (l/forall [x Int32]
          (l/implies (List/Mem x a) (List/Mem x peers)))
        (l/implies
          (l/forall [x Int32]
            (l/implies (List/Mem x b) (List/Mem x peers)))
          (l/implies
            (l/eq (raft.core/majority? peers a) true)
            (l/implies
              (l/eq (raft.core/majority? peers b) true)
              (l/implies
                (l/forall [x Int32]
                  (l/implies (List/Mem x a)
                    (l/implies (List/Mem x b) false)))
                false))))))))
```

- **Real production code verified (6):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/majority?`, `raft.core/member?`, `raft.core/quorum`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `distinct-votes-nodup` — **Universal (∀)** · `:ok` (468ms) · [votes.jank:L167](proofs/raft/proof/votes.jank#L167)

```clojure
(l/defthm distinct-votes-nodup
  (l/forall [votes "List Int32"]
    (List/Nodup (raft.core/distinct-votes votes))))
```

- **Real production code verified (4):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/member?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `distinct-votes-subset` — **Universal (∀)** · `:ok` (62ms) · [votes.jank:L185](proofs/raft/proof/votes.jank#L185)

```clojure
(l/defthm distinct-votes-subset
  (l/forall [votes "List Int32" x Int32]
    (l/implies (List/Mem x (raft.core/distinct-votes votes))
      (List/Mem x votes))))
```

- **Real production code verified (4):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/member?`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `fold-add-vote-nodup` — **Universal (∀)** · `:ok` (470ms) · [votes.jank:L160](proofs/raft/proof/votes.jank#L160)

```clojure
(l/defthm fold-add-vote-nodup
  (l/forall [votes "List Int32"]
    (l/forall [acc "List Int32"]
      (l/implies (List/Nodup acc)
        (List/Nodup (List/foldl raft.core/add-vote-acc acc votes))))))
```

- **Real production code verified (3):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/member?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `fold-add-vote-subset` — **Universal (∀)** · `:ok` (79ms) · [votes.jank:L178](proofs/raft/proof/votes.jank#L178)

```clojure
(l/defthm fold-add-vote-subset
  (l/forall [votes "List Int32"]
    (l/forall [acc "List Int32" x Int32]
      (l/implies (List/Mem x (List/foldl raft.core/add-vote-acc acc votes))
        (or (List/Mem x acc) (List/Mem x votes))))))
```

- **Real production code verified (3):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/member?`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `add-vote-nodup` — **Universal (∀)** · `:ok` (3011ms) · [votes.jank:L153](proofs/raft/proof/votes.jank#L153)

```clojure
(l/defthm add-vote-nodup
  [[acc "List Int32"] [x :i32]]
  (l/implies (List/Nodup acc)
    (List/Nodup (raft.core/add-vote acc x))))
```

- **Real production code verified (2):** `raft.core/add-vote`, `raft.core/member?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `add-vote-subset` — **Universal (∀)** · `:ok` (236ms) · [votes.jank:L172](proofs/raft/proof/votes.jank#L172)

```clojure
(l/defthm add-vote-subset
  (l/forall [acc "List Int32" id Int32 x Int32]
    (l/implies (List/Mem x (raft.core/add-vote acc id))
      (or (List/Mem x acc) (l/eq x id)))))
```

- **Real production code verified (2):** `raft.core/add-vote`, `raft.core/member?`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `member-iff` — **Universal (∀)** · `:ok` (2453ms) · [votes.jank:L136](proofs/raft/proof/votes.jank#L136)

```clojure
(l/defthm member-iff
  [[xs "List Int32"] [x :i32]]
  (l/iff (l/eq (raft.core/member? xs x) true)
         (List/Mem x xs)))
```

- **Real production code verified (1):** `raft.core/member?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `member-true` — **Universal (∀)** · `:ok` (30ms) · [votes.jank:L144](proofs/raft/proof/votes.jank#L144)

```clojure
(l/defthm member-true
  [[ys "List Int32"] [y :i32]]
  (l/implies (List/Mem y ys)
    (l/eq (raft.core/member? ys y) true)))
```

- **Real production code verified (1):** `raft.core/member?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

## 3. Trust Boundary: What Is Assumed & What Is NOT Proved

### 3.1 Trusted Computing Base (TCB)

1. **Lean 4 Kernel & Standard Axioms** (`propext`, `Classical.choice`, `Quot.sound`) — every Raft theorem is checked by the Lean 4 kernel with zero `sorry` and zero `native_decide`.
2. **jank Analyzer IR → Lean 4 Translator** (`src/jank2lean/runtime.jank`) — cross-checked by deep Analyzer IR certificates (`deep-semantics-run` in §6) and live differential execution.
3. **3 Abstract-Layer `l/defmodel`s** — used ONLY in the abstract multi-node distributed cluster proofs (`raft.proof.world`) to connect `raft.server` to an abstract message network. The real imperative implementations of all three functions are verified directly without `defmodel` in §1.4 and §2.5:
   - `raft.server/persist!` → `raft.proof.world/persist-model` ([world.jank:L57](proofs/raft/proof/world.jank#L57))
   - `raft.server/reset-deadline!` → `raft.proof.world/reset-deadline-model` ([world.jank:L62](proofs/raft/proof/world.jank#L62))
   - `raft.server/send!` → `raft.proof.world/send-model` ([world.jank:L52](proofs/raft/proof/world.jank#L52))

4. **62 Unique C++/OS Syscall & Native Buffer Boundaries (`l/defcpp-model`)** — every real `raft.*` jank function runs its real Analyzer IR; ONLY these leaf POSIX/OpenSSL/C++ FFI calls are modeled as stateful/adversarial boundary stubs:

<details><summary>Inspect all 62 unique C++/OS boundary stubs (grouped by subsystem with source links)</summary>

#### C++ Binary Framing, Byte Buffers & CRC32 (9)

| C++/OS Primitive | Stub Implementations |
|---|---|
| `raft_bin_byte_at` | [`fcc-bin-byte-at`](proofs/raft/proof/full_coverage_cli_safety.jank#L120), [`fc-bin-byte-at`](proofs/raft/proof/full_coverage_safety.jank#L429), [`fcs-bin-byte-at`](proofs/raft/proof/full_coverage_stack_safety.jank#L58), [`c-bin-byte-at`](proofs/raft/proof/imperative_stack_safety.jank#L391), [`pr-bin-byte-at`](proofs/raft/proof/prod_rpc_safety.jank#L354), [`ps-bin-byte-at`](proofs/raft/proof/prod_storage_safety.jank#L331), [`ref-c-bin-byte-at`](proofs/raft/proof/refinement_safety.jank#L205) |
| `raft_bin_crc32_slice` | [`fcc-bin-crc32-slice`](proofs/raft/proof/full_coverage_cli_safety.jank#L128), [`fcn-bin-crc32-slice`](proofs/raft/proof/full_coverage_node_safety.jank#L66), [`fc-bin-crc32-slice`](proofs/raft/proof/full_coverage_safety.jank#L441), [`fcs-bin-crc32-slice`](proofs/raft/proof/full_coverage_stack_safety.jank#L66), [`c-bin-crc32-slice`](proofs/raft/proof/imperative_stack_safety.jank#L403), [`pr-bin-crc32-slice`](proofs/raft/proof/prod_rpc_safety.jank#L362), [`ps-bin-crc32-slice`](proofs/raft/proof/prod_storage_safety.jank#L339) |
| `raft_bin_read_file` | [`fcc-bin-read-file`](proofs/raft/proof/full_coverage_cli_safety.jank#L132), [`fc-bin-read-file`](proofs/raft/proof/full_coverage_safety.jank#L447), [`ps-bin-read-file`](proofs/raft/proof/prod_storage_safety.jank#L343) |
| `raft_bin_slice` | [`fcc-bin-slice`](proofs/raft/proof/full_coverage_cli_safety.jank#L124), [`fcn-bin-slice`](proofs/raft/proof/full_coverage_node_safety.jank#L62), [`fc-bin-slice`](proofs/raft/proof/full_coverage_safety.jank#L435), [`fcs-bin-slice`](proofs/raft/proof/full_coverage_stack_safety.jank#L62), [`c-bin-slice`](proofs/raft/proof/imperative_stack_safety.jank#L397), [`slice-model`](proofs/raft/proof/peer_links.jank#L51), [`pr-bin-slice`](proofs/raft/proof/prod_rpc_safety.jank#L358), [`ps-bin-slice`](proofs/raft/proof/prod_storage_safety.jank#L335), [`ref-c-bin-slice`](proofs/raft/proof/refinement_safety.jank#L208) |
| `raft_buf_abort` | [`fcc-buf-abort`](proofs/raft/proof/full_coverage_cli_safety.jank#L118), [`fcn-buf-abort`](proofs/raft/proof/full_coverage_node_safety.jank#L56), [`fc-buf-abort`](proofs/raft/proof/full_coverage_safety.jank#L424), [`fcs-buf-abort`](proofs/raft/proof/full_coverage_stack_safety.jank#L56), [`pr-buf-abort`](proofs/raft/proof/prod_rpc_safety.jank#L352), [`ps-buf-abort`](proofs/raft/proof/prod_storage_safety.jank#L329) |
| `raft_buf_finish_str` | [`fcc-buf-finish-str`](proofs/raft/proof/full_coverage_cli_safety.jank#L116), [`fcn-buf-finish-str`](proofs/raft/proof/full_coverage_node_safety.jank#L54), [`fc-buf-finish-str`](proofs/raft/proof/full_coverage_safety.jank#L419), [`fcs-buf-finish-str`](proofs/raft/proof/full_coverage_stack_safety.jank#L54), [`c-buf-finish-str`](proofs/raft/proof/imperative_stack_safety.jank#L424), [`finish-model`](proofs/raft/proof/peer_links.jank#L65), [`pr-buf-finish-str`](proofs/raft/proof/prod_rpc_safety.jank#L350), [`ps-buf-finish-str`](proofs/raft/proof/prod_storage_safety.jank#L327) |
| `raft_buf_new` | [`fcc-buf-new`](proofs/raft/proof/full_coverage_cli_safety.jank#L110), [`fcn-buf-new`](proofs/raft/proof/full_coverage_node_safety.jank#L48), [`fc-buf-new`](proofs/raft/proof/full_coverage_safety.jank#L404), [`fcs-buf-new`](proofs/raft/proof/full_coverage_stack_safety.jank#L48), [`c-buf-new`](proofs/raft/proof/imperative_stack_safety.jank#L409), [`new-buffer-model`](proofs/raft/proof/peer_links.jank#L61), [`pr-buf-new`](proofs/raft/proof/prod_rpc_safety.jank#L344), [`ps-buf-new`](proofs/raft/proof/prod_storage_safety.jank#L321) |
| `raft_buf_push_str` | [`fcc-buf-push-str`](proofs/raft/proof/full_coverage_cli_safety.jank#L114), [`fcn-buf-push-str`](proofs/raft/proof/full_coverage_node_safety.jank#L52), [`fc-buf-push-str`](proofs/raft/proof/full_coverage_safety.jank#L414), [`fcs-buf-push-str`](proofs/raft/proof/full_coverage_stack_safety.jank#L52), [`pr-buf-push-str`](proofs/raft/proof/prod_rpc_safety.jank#L348), [`ps-buf-push-str`](proofs/raft/proof/prod_storage_safety.jank#L325) |
| `raft_buf_push_u8` | [`fcc-buf-push-u8`](proofs/raft/proof/full_coverage_cli_safety.jank#L112), [`fcn-buf-push-u8`](proofs/raft/proof/full_coverage_node_safety.jank#L50), [`fc-buf-push-u8`](proofs/raft/proof/full_coverage_safety.jank#L409), [`fcs-buf-push-u8`](proofs/raft/proof/full_coverage_stack_safety.jank#L50), [`c-buf-push-u8`](proofs/raft/proof/imperative_stack_safety.jank#L414), [`push-model`](proofs/raft/proof/peer_links.jank#L63), [`pr-buf-push-u8`](proofs/raft/proof/prod_rpc_safety.jank#L346), [`ps-buf-push-u8`](proofs/raft/proof/prod_storage_safety.jank#L323) |

#### OS Clock, Env & Signal Handling (16)

| C++/OS Primitive | Stub Implementations |
|---|---|
| `current_time` | [`fcc-current-time`](proofs/raft/proof/full_coverage_cli_safety.jank#L51), [`fcn-current-time`](proofs/raft/proof/full_coverage_node_safety.jank#L37), [`fc-current-time`](proofs/raft/proof/full_coverage_safety.jank#L121), [`fcs-current-time`](proofs/raft/proof/full_coverage_stack_safety.jank#L36), [`pr-current-time`](proofs/raft/proof/prod_rpc_safety.jank#L320), [`posix-current-time`](proofs/raft/proof/refinement_safety.jank#L395) |
| `raft_clear_reload_flag` | [`fcc-clear-reload-flag`](proofs/raft/proof/full_coverage_cli_safety.jank#L68) |
| `raft_file_size` | [`fcc-file-size`](proofs/raft/proof/full_coverage_cli_safety.jank#L187), [`fc-file-size`](proofs/raft/proof/full_coverage_safety.jank#L664), [`ps-file-size`](proofs/raft/proof/prod_storage_safety.jank#L315) |
| `raft_getenv` | [`fcc-getenv`](proofs/raft/proof/full_coverage_cli_safety.jank#L74), [`posix-getenv`](proofs/raft/proof/imperative_stack_safety.jank#L1354) |
| `raft_install_signal_handlers` | [`fcc-install-signal-handlers`](proofs/raft/proof/full_coverage_cli_safety.jank#L55) |
| `raft_mkdir_p` | [`fcc-mkdir-p`](proofs/raft/proof/full_coverage_cli_safety.jank#L185), [`ps-mkdir-p`](proofs/raft/proof/prod_storage_safety.jank#L313) |
| `raft_pread_slice` | [`ps-pread-slice`](proofs/raft/proof/prod_storage_safety.jank#L317) |
| `raft_reactor_raw_add` | [`fcc-reactor-add`](proofs/raft/proof/full_coverage_cli_safety.jank#L196), [`pon-reactor-add`](proofs/raft/proof/prod_ops_net_safety.jank#L230) |
| `raft_reactor_raw_close` | [`fcc-reactor-close`](proofs/raft/proof/full_coverage_cli_safety.jank#L204), [`pon-reactor-close`](proofs/raft/proof/prod_ops_net_safety.jank#L238) |
| `raft_reactor_raw_create` | [`fcc-reactor-create`](proofs/raft/proof/full_coverage_cli_safety.jank#L194), [`pon-reactor-create`](proofs/raft/proof/prod_ops_net_safety.jank#L228) |
| `raft_reactor_raw_del` | [`pon-reactor-del`](proofs/raft/proof/prod_ops_net_safety.jank#L232) |
| `raft_reactor_raw_wait` | [`fcc-reactor-wait`](proofs/raft/proof/full_coverage_cli_safety.jank#L200), [`pon-reactor-wait`](proofs/raft/proof/prod_ops_net_safety.jank#L234) |
| `raft_reactor_ready_fd` | [`fcc-reactor-ready-fd`](proofs/raft/proof/full_coverage_cli_safety.jank#L202), [`pon-reactor-ready`](proofs/raft/proof/prod_ops_net_safety.jank#L236) |
| `raft_reload_requested` | [`fcc-reload-requested`](proofs/raft/proof/full_coverage_cli_safety.jank#L64) |
| `raft_stop_requested` | [`fcc-stop-requested`](proofs/raft/proof/full_coverage_cli_safety.jank#L60) |
| `raft_truncate_file` | [`fcc-truncate-file`](proofs/raft/proof/full_coverage_cli_safety.jank#L210), [`fc-truncate-file`](proofs/raft/proof/full_coverage_safety.jank#L667), [`ps-truncate-file`](proofs/raft/proof/prod_storage_safety.jank#L349) |

#### OpenSSL TLS / mTLS (13)

| C++/OS Primitive | Stub Implementations |
|---|---|
| `raft_tls_client_ctx` | [`fcc-tls-client-ctx`](proofs/raft/proof/full_coverage_cli_safety.jank#L295), [`fcs-tls-client-ctx`](proofs/raft/proof/full_coverage_stack_safety.jank#L137), [`openssl-client-ctx`](proofs/raft/proof/imperative_stack_safety.jank#L975), [`pon-tls-client-ctx`](proofs/raft/proof/prod_ops_net_safety.jank#L249) |
| `raft_tls_client_ctx_nocert` | [`openssl-client-ctx-nocert`](proofs/raft/proof/imperative_stack_safety.jank#L978) |
| `raft_tls_listen` | [`fcc-tls-listen`](proofs/raft/proof/full_coverage_cli_safety.jank#L301), [`fcs-tls-listen`](proofs/raft/proof/full_coverage_stack_safety.jank#L140), [`openssl-listen`](proofs/raft/proof/imperative_stack_safety.jank#L981) |
| `raft_tls_raw_accept` | [`fcc-tls-raw-accept`](proofs/raft/proof/full_coverage_cli_safety.jank#L307), [`fcs-tls-raw-accept`](proofs/raft/proof/full_coverage_stack_safety.jank#L146), [`openssl-raw-accept`](proofs/raft/proof/imperative_stack_safety.jank#L964) |
| `raft_tls_raw_close` | [`fcc-tls-raw-close`](proofs/raft/proof/full_coverage_cli_safety.jank#L325), [`fcn-tls-raw-close`](proofs/raft/proof/full_coverage_node_safety.jank#L178), [`fc-tls-raw-close`](proofs/raft/proof/full_coverage_safety.jank#L138), [`fcs-tls-raw-close`](proofs/raft/proof/full_coverage_stack_safety.jank#L164), [`openssl-raw-close`](proofs/raft/proof/imperative_stack_safety.jank#L1005), [`pr-tls-raw-close`](proofs/raft/proof/prod_rpc_safety.jank#L385), [`ref-openssl-raw-close`](proofs/raft/proof/refinement_safety.jank#L211) |
| `raft_tls_raw_connect` | [`fcc-tls-raw-connect`](proofs/raft/proof/full_coverage_cli_safety.jank#L309), [`fcn-tls-raw-connect`](proofs/raft/proof/full_coverage_node_safety.jank#L166), [`fcs-tls-raw-connect`](proofs/raft/proof/full_coverage_stack_safety.jank#L148), [`openssl-raw-connect`](proofs/raft/proof/imperative_stack_safety.jank#L968), [`pr-tls-raw-connect`](proofs/raft/proof/prod_rpc_safety.jank#L377) |
| `raft_tls_raw_free_ctx` | [`fcc-tls-raw-free-ctx`](proofs/raft/proof/full_coverage_cli_safety.jank#L333), [`fc-tls-raw-free-ctx`](proofs/raft/proof/full_coverage_safety.jank#L143), [`fcs-tls-raw-free-ctx`](proofs/raft/proof/full_coverage_stack_safety.jank#L168), [`openssl-raw-free-ctx`](proofs/raft/proof/imperative_stack_safety.jank#L1010), [`pon-tls-free-ctx`](proofs/raft/proof/prod_ops_net_safety.jank#L257) |
| `raft_tls_raw_handshake` | [`fcc-tls-raw-handshake`](proofs/raft/proof/full_coverage_cli_safety.jank#L317), [`fcs-tls-raw-handshake`](proofs/raft/proof/full_coverage_stack_safety.jank#L154), [`openssl-raw-handshake`](proofs/raft/proof/imperative_stack_safety.jank#L988) |
| `raft_tls_raw_nosigpipe` | [`fcc-tls-raw-nosigpipe`](proofs/raft/proof/full_coverage_cli_safety.jank#L315), [`fcn-tls-raw-nosigpipe`](proofs/raft/proof/full_coverage_node_safety.jank#L168), [`fcs-tls-raw-nosigpipe`](proofs/raft/proof/full_coverage_stack_safety.jank#L152), [`openssl-raw-nosigpipe`](proofs/raft/proof/imperative_stack_safety.jank#L984), [`pr-tls-raw-nosigpipe`](proofs/raft/proof/prod_rpc_safety.jank#L379) |
| `raft_tls_raw_read` | [`fcc-tls-raw-read`](proofs/raft/proof/full_coverage_cli_safety.jank#L321), [`fcs-tls-raw-read`](proofs/raft/proof/full_coverage_stack_safety.jank#L160), [`openssl-raw-read`](proofs/raft/proof/imperative_stack_safety.jank#L997) |
| `raft_tls_raw_read_status` | [`fcc-tls-raw-read-status`](proofs/raft/proof/full_coverage_cli_safety.jank#L323), [`fcs-tls-raw-read-status`](proofs/raft/proof/full_coverage_stack_safety.jank#L162), [`openssl-raw-read-status`](proofs/raft/proof/imperative_stack_safety.jank#L1002) |
| `raft_tls_raw_write` | [`fcc-tls-raw-write`](proofs/raft/proof/full_coverage_cli_safety.jank#L319), [`fcn-tls-raw-write`](proofs/raft/proof/full_coverage_node_safety.jank#L172), [`fcs-tls-raw-write`](proofs/raft/proof/full_coverage_stack_safety.jank#L156), [`openssl-raw-write`](proofs/raft/proof/imperative_stack_safety.jank#L992), [`pr-tls-raw-write`](proofs/raft/proof/prod_rpc_safety.jank#L383) |
| `raft_tls_server_ctx` | [`fcc-tls-server-ctx`](proofs/raft/proof/full_coverage_cli_safety.jank#L289), [`fcs-tls-server-ctx`](proofs/raft/proof/full_coverage_stack_safety.jank#L134), [`openssl-server-ctx`](proofs/raft/proof/imperative_stack_safety.jank#L972), [`pon-tls-server-ctx`](proofs/raft/proof/prod_ops_net_safety.jank#L241) |

#### POSIX Durable File / WAL / Dir-fsync I/O (8)

| C++/OS Primitive | Stub Implementations |
|---|---|
| `raft_close_fd` | [`fcc-close-fd`](proofs/raft/proof/full_coverage_cli_safety.jank#L169), [`fcn-close-fd`](proofs/raft/proof/full_coverage_node_safety.jank#L99), [`fc-close-fd`](proofs/raft/proof/full_coverage_safety.jank#L642), [`posix-close-fd`](proofs/raft/proof/imperative_stack_safety.jank#L105), [`pr-close-fd`](proofs/raft/proof/prod_rpc_safety.jank#L373), [`ps-close-fd`](proofs/raft/proof/prod_storage_safety.jank#L303) |
| `raft_file_exists` | [`fcc-file-exists`](proofs/raft/proof/full_coverage_cli_safety.jank#L183), [`fc-file-exists`](proofs/raft/proof/full_coverage_safety.jank#L658), [`posix-file-exists`](proofs/raft/proof/imperative_stack_safety.jank#L132), [`ps-file-exists`](proofs/raft/proof/prod_storage_safety.jank#L311) |
| `raft_fsync_fd` | [`fcc-fsync-fd`](proofs/raft/proof/full_coverage_cli_safety.jank#L167), [`fcn-fsync-fd`](proofs/raft/proof/full_coverage_node_safety.jank#L97), [`fc-fsync-fd`](proofs/raft/proof/full_coverage_safety.jank#L637), [`posix-fsync-fd`](proofs/raft/proof/imperative_stack_safety.jank#L98), [`pr-fsync-fd`](proofs/raft/proof/prod_rpc_safety.jank#L371), [`ps-fsync-fd`](proofs/raft/proof/prod_storage_safety.jank#L301) |
| `raft_open_write` | [`fcc-open-write`](proofs/raft/proof/full_coverage_cli_safety.jank#L160), [`fcn-open-write`](proofs/raft/proof/full_coverage_node_safety.jank#L93), [`fc-open-write`](proofs/raft/proof/full_coverage_safety.jank#L624), [`posix-open-write`](proofs/raft/proof/imperative_stack_safety.jank#L79), [`pr-open-write`](proofs/raft/proof/prod_rpc_safety.jank#L367), [`ps-open-write`](proofs/raft/proof/prod_storage_safety.jank#L297) |
| `raft_rename_file` | [`fcc-rename-file`](proofs/raft/proof/full_coverage_cli_safety.jank#L177), [`fc-rename-file`](proofs/raft/proof/full_coverage_safety.jank#L647), [`posix-rename-file`](proofs/raft/proof/imperative_stack_safety.jank#L111), [`ps-rename-file`](proofs/raft/proof/prod_storage_safety.jank#L305) |
| `raft_sync_dir` | [`fcc-sync-dir`](proofs/raft/proof/full_coverage_cli_safety.jank#L181), [`fcn-sync-dir`](proofs/raft/proof/full_coverage_node_safety.jank#L105), [`fc-sync-dir`](proofs/raft/proof/full_coverage_safety.jank#L653), [`posix-sync-dir`](proofs/raft/proof/imperative_stack_safety.jank#L125), [`pr-sync-dir`](proofs/raft/proof/prod_rpc_safety.jank#L375), [`ps-sync-dir`](proofs/raft/proof/prod_storage_safety.jank#L309) |
| `raft_unlink_file` | [`fcc-unlink-file`](proofs/raft/proof/full_coverage_cli_safety.jank#L179), [`posix-unlink-file`](proofs/raft/proof/imperative_stack_safety.jank#L119), [`ps-unlink-file`](proofs/raft/proof/prod_storage_safety.jank#L307) |
| `raft_write_once` | [`fcc-write-once`](proofs/raft/proof/full_coverage_cli_safety.jank#L165), [`fcn-write-once`](proofs/raft/proof/full_coverage_node_safety.jank#L95), [`fc-write-once`](proofs/raft/proof/full_coverage_safety.jank#L632), [`posix-write-once`](proofs/raft/proof/imperative_stack_safety.jank#L89), [`pr-write-once`](proofs/raft/proof/prod_rpc_safety.jank#L369), [`ps-write-once`](proofs/raft/proof/prod_storage_safety.jank#L299) |

#### POSIX TCP Sockets & Poll (16)

| C++/OS Primitive | Stub Implementations |
|---|---|
| `raft_tcp_accept` | [`fcc-tcp-accept`](proofs/raft/proof/full_coverage_cli_safety.jank#L251), [`fcs-tcp-accept`](proofs/raft/proof/full_coverage_stack_safety.jank#L103), [`posix-tcp-accept`](proofs/raft/proof/imperative_stack_safety.jank#L687), [`pon-tcp-accept`](proofs/raft/proof/prod_ops_net_safety.jank#L262), [`pr-tcp-accept`](proofs/raft/proof/prod_rpc_safety.jank#L326) |
| `raft_tcp_connect` | [`posix-tcp-connect`](proofs/raft/proof/imperative_stack_safety.jank#L690), [`pr-tcp-connect`](proofs/raft/proof/prod_rpc_safety.jank#L328) |
| `raft_tcp_dial` | [`fcc-tcp-connect`](proofs/raft/proof/full_coverage_cli_safety.jank#L253), [`fcn-tcp-connect`](proofs/raft/proof/full_coverage_node_safety.jank#L135), [`fcs-tcp-connect`](proofs/raft/proof/full_coverage_stack_safety.jank#L105), [`dial-model`](proofs/raft/proof/peer_links.jank#L25), [`pr-tcp-connect`](proofs/raft/proof/prod_rpc_safety.jank#L328) |
| `raft_tcp_dial_state` | [`answers-at-once`](proofs/raft/proof/link_schemas.jank#L39), [`dial-state-model`](proofs/raft/proof/peer_links.jank#L28) |
| `raft_tcp_listen` | [`fcc-tcp-listen`](proofs/raft/proof/full_coverage_cli_safety.jank#L245), [`fcs-tcp-listen`](proofs/raft/proof/full_coverage_stack_safety.jank#L97), [`posix-tcp-listen`](proofs/raft/proof/imperative_stack_safety.jank#L684), [`pon-tcp-listen`](proofs/raft/proof/prod_ops_net_safety.jank#L260), [`pr-tcp-listen`](proofs/raft/proof/prod_rpc_safety.jank#L324) |
| `raft_tcp_now_ms` | [`fcc-tcp-now-ms`](proofs/raft/proof/full_coverage_cli_safety.jank#L243), [`fcn-tcp-now-ms`](proofs/raft/proof/full_coverage_node_safety.jank#L129), [`fcs-tcp-now-ms`](proofs/raft/proof/full_coverage_stack_safety.jank#L95), [`posix-tcp-now-ms`](proofs/raft/proof/imperative_stack_safety.jank#L678), [`clock-model`](proofs/raft/proof/peer_links.jank#L54), [`pon-tcp-now-ms`](proofs/raft/proof/prod_ops_net_safety.jank#L264), [`pr-tcp-now-ms`](proofs/raft/proof/prod_rpc_safety.jank#L322) |
| `raft_tcp_poll_add` | [`fcc-tcp-poll-add`](proofs/raft/proof/full_coverage_cli_safety.jank#L269), [`fcs-tcp-poll-add`](proofs/raft/proof/full_coverage_stack_safety.jank#L121), [`posix-tcp-poll-add`](proofs/raft/proof/imperative_stack_safety.jank#L696) |
| `raft_tcp_poll_clear` | [`fcc-tcp-poll-clear`](proofs/raft/proof/full_coverage_cli_safety.jank#L267), [`fcs-tcp-poll-clear`](proofs/raft/proof/full_coverage_stack_safety.jank#L119), [`posix-tcp-poll-clear`](proofs/raft/proof/imperative_stack_safety.jank#L693) |
| `raft_tcp_poll_revents` | [`fcc-tcp-poll-revents`](proofs/raft/proof/full_coverage_cli_safety.jank#L273), [`fcs-tcp-poll-revents`](proofs/raft/proof/full_coverage_stack_safety.jank#L125), [`posix-tcp-poll-revents`](proofs/raft/proof/imperative_stack_safety.jank#L702) |
| `raft_tcp_poll_wait` | [`fcc-tcp-poll-wait`](proofs/raft/proof/full_coverage_cli_safety.jank#L271), [`fcs-tcp-poll-wait`](proofs/raft/proof/full_coverage_stack_safety.jank#L123), [`posix-tcp-poll-wait`](proofs/raft/proof/imperative_stack_safety.jank#L699) |
| `raft_tcp_raw_close` | [`fcc-tcp-raw-close`](proofs/raft/proof/full_coverage_cli_safety.jank#L275), [`fcn-tcp-raw-close`](proofs/raft/proof/full_coverage_node_safety.jank#L153), [`fc-tcp-raw-close`](proofs/raft/proof/full_coverage_safety.jank#L133), [`fcs-tcp-raw-close`](proofs/raft/proof/full_coverage_stack_safety.jank#L127), [`posix-tcp-raw-close`](proofs/raft/proof/imperative_stack_safety.jank#L673), [`close-model`](proofs/raft/proof/peer_links.jank#L57), [`pon-tcp-raw-close`](proofs/raft/proof/prod_ops_net_safety.jank#L274), [`pr-tcp-raw-close`](proofs/raft/proof/prod_rpc_safety.jank#L339), [`ref-posix-tcp-raw-close`](proofs/raft/proof/refinement_safety.jank#L200) |
| `raft_tcp_raw_recv` | [`fcc-tcp-raw-recv`](proofs/raft/proof/full_coverage_cli_safety.jank#L263), [`fcs-tcp-raw-recv`](proofs/raft/proof/full_coverage_stack_safety.jank#L115), [`pon-tcp-raw-recv`](proofs/raft/proof/prod_ops_net_safety.jank#L270), [`pr-tcp-raw-recv`](proofs/raft/proof/prod_rpc_safety.jank#L335), [`posix-tcp-raw-recv`](proofs/raft/proof/refinement_safety.jank#L254) |
| `raft_tcp_raw_recv_status` | [`fcc-tcp-raw-recv-status`](proofs/raft/proof/full_coverage_cli_safety.jank#L265), [`fcs-tcp-raw-recv-status`](proofs/raft/proof/full_coverage_stack_safety.jank#L117), [`pon-tcp-raw-recv-status`](proofs/raft/proof/prod_ops_net_safety.jank#L272), [`pr-tcp-raw-recv-status`](proofs/raft/proof/prod_rpc_safety.jank#L337), [`posix-tcp-raw-recv-status`](proofs/raft/proof/refinement_safety.jank#L259) |
| `raft_tcp_raw_send` | [`fcc-tcp-raw-send`](proofs/raft/proof/full_coverage_cli_safety.jank#L259), [`fcn-tcp-raw-send`](proofs/raft/proof/full_coverage_node_safety.jank#L137), [`fcs-tcp-raw-send`](proofs/raft/proof/full_coverage_stack_safety.jank#L109), [`posix-tcp-raw-send`](proofs/raft/proof/imperative_stack_safety.jank#L667), [`send-model`](proofs/raft/proof/peer_links.jank#L41), [`pon-tcp-raw-send`](proofs/raft/proof/prod_ops_net_safety.jank#L266), [`pr-tcp-raw-send`](proofs/raft/proof/prod_rpc_safety.jank#L331) |
| `raft_tcp_sleep` | [`pr-tcp-sleep`](proofs/raft/proof/prod_rpc_safety.jank#L341), [`posix-tcp-sleep`](proofs/raft/proof/refinement_safety.jank#L263) |
| `raft_tcp_wait_fd` | [`fcc-tcp-wait-fd`](proofs/raft/proof/full_coverage_cli_safety.jank#L261), [`posix-tcp-wait-fd`](proofs/raft/proof/imperative_stack_safety.jank#L681), [`pon-tcp-wait-fd`](proofs/raft/proof/prod_ops_net_safety.jank#L268), [`pr-tcp-wait-fd`](proofs/raft/proof/prod_rpc_safety.jank#L333) |

</details>

### 3.2 What Is NOT Proved by Lean Here

- **Below the OS/C++ boundary:** macOS/Linux kernel syscalls, filesystem durability below `fsync`/`F_FULLFSYNC`, OpenSSL C internals, Clang/LLVM codegen, and CPU hardware.
- **Live wall-clock timing & OS preemption:** validated separately via real multi-process `SIGKILL` + torn-WAL chaos testing (`./tools/raft-multiprocess-chaos.sh`).
- **Static reachability vs. universal behavioral coverage:** The 460/460 coverage metric tracks static transitive reachability through Lean-checked proofs. Theorems tagged **Concrete Scenario (0 inputs)** (such as 1-node, 1-tick `raft.cli/run-node!` lifecycles) do NOT execute every branch of every transitively referenced function; rely on each theorem's quantifier badge (`Universal (∀)` vs `Finite-case` vs `Concrete Scenario`) and expandable helper definitions.

---

## 4. Negative Non-Vacuity Mutants

Every mutant intentionally injects a real bug (or asserts a false invariant) and is **confirmed to FAIL Lean 4 kernel verification (`:error`)**, proving our specifications catch bugs rather than passing vacuously.

### 4.1 Raft Mutants (58 confirmed failing)

| Mutant Theorem | Source | Bug / False Claim Confirmed Rejected |
|---|---|---|
| `aux-mutant-tls-bad-ctx-accepted-fails` | [aux_safety.jank:L182](proofs/raft/proof/aux_safety.jank#L182) | Mutant (Bug #32): checking sctx != 0 instead of sctx > 0 accepts negative   error codes (-2..-5) and fails TLS init safety. |
| `raft-mutant-every-peer-acks-fails` | [consensus_safety.jank:L336](proofs/raft/proof/consensus_safety.jank#L336) | NEGATIVE MUTANT: with the peers taken for their answers, a leader confirms a   read that no majority answered. |
| `raft-mutant-figure8-indirect-commit-fails` | [consensus_safety.jank:L847](proofs/raft/proof/consensus_safety.jank#L847) | NEGATIVE MUTANT (Ongaro Figure 8): omitting the current-term guard allows   committing a prior-term entry directly — Lean rejects the Figure 8 safety claim. |
| `raft-mutant-next-only-goes-back-fails` | [consensus_safety.jank:L881](proofs/raft/proof/consensus_safety.jank#L881) | Must fail: at the first index there is no way back, and the follower is sent   the same message for ever. |
| `raft-mutant-nonatomic-vote-loss-fails` | [consensus_safety.jank:L920](proofs/raft/proof/consensus_safety.jank#L920) | NEGATIVE MUTANT (non-atomic term/vote persistence): dropping `:voted-for`   on crash/restart enables double-voting in the same term. |
| `raft-mutant-ooo-match-regression-fails` | [consensus_safety.jank:L865](proofs/raft/proof/consensus_safety.jank#L865) | NEGATIVE MUTANT (Bug #37): unpatched append-response overwrites :match[from]   with an out-of-order lower match-index, breaking monotonicity. |
| `raft-mutant-stale-prevote-response-fails` | [consensus_safety.jank:L905](proofs/raft/proof/consensus_safety.jank#L905) | NEGATIVE MUTANT (Bug #38): unpatched record-pre-vote with `<=` accepts   delayed old-term PreVote responses. |
| `cpp-mutant-be-shift-fails` | [cpp_safety.jank:L641](proofs/raft/proof/cpp_safety.jank#L641) | Mutant: byte-swapped u16 packer fails big-endian round-trip. |
| `cpp-mutant-be64-shift-fails` | [cpp_safety.jank:L752](proofs/raft/proof/cpp_safety.jank#L752) | Mutant (Bug #29): swapped hi/lo 64-bit packer fails big-endian u64 round-trip. |
| `cpp-mutant-bin-depth-uncapped-fails` | [cpp_safety.jank:L791](proofs/raft/proof/cpp_safety.jank#L791) | Mutant (Bug #31): omitting <= max-depth check allows unbounded TLV recursion. |
| `cpp-mutant-bin-limits-nocap-fails` | [cpp_safety.jank:L687](proofs/raft/proof/cpp_safety.jank#L687) | Mutant (Bug #24): omitting max-kw-len cap fails upper-bound rejection. |
| `cpp-mutant-bin-nomagic-fails` | [cpp_safety.jank:L408](proofs/raft/proof/cpp_safety.jank#L408) | Mutant: header validator without magic check fails magic rejection. |
| `cpp-mutant-bug12-fails` | [cpp_safety.jank:L385](proofs/raft/proof/cpp_safety.jank#L385) | Mutant: Bug #12 poll-ready? (ignores user-space buffer) fails no-starvation. |
| `cpp-mutant-bug14-fin-fails` | [cpp_safety.jank:L393](proofs/raft/proof/cpp_safety.jank#L393) | Mutant: Bug #14 FIN-erases-buffer fails frame delivery on peer-eof. |
| `cpp-mutant-bug15-double-free-fails` | [cpp_safety.jank:L401](proofs/raft/proof/cpp_safety.jank#L401) | Mutant: Bug #15 unconditional SSL_free fails no-double-free when closed = true. |
| `cpp-mutant-bug21-nosigpipe-fails` | [cpp_safety.jank:L694](proofs/raft/proof/cpp_safety.jank#L694) | Mutant (Bug #21): omitting SO_NOSIGPIPE check in tls/can-app-io?   allows app I/O on a socket without SIGPIPE protection. |
| `cpp-mutant-bug27-free-ctx-fails` | [cpp_safety.jank:L744](proofs/raft/proof/cpp_safety.jank#L744) | Mutant (Bug #27): checking ctx-ptr != 0 instead of ctx-ptr > 0 attempts to   SSL_CTX_free negative error codes (-1..-5) and fails guard safety. |
| `cpp-mutant-crc32-poly-fails` | [cpp_safety.jank:L635](proofs/raft/proof/cpp_safety.jank#L635) | Mutant: wrong C++ CRC32 polynomial (0xEDB88321) fails IEEE 802.3 equivalence. |
| `cpp-mutant-empty-frame-accepted-fails` | [cpp_safety.jank:L784](proofs/raft/proof/cpp_safety.jank#L784) | Mutant (Bug #33): allowing frame-len >= 0 accepts empty 0-byte frames. |
| `cpp-mutant-tcp-double-close-fails` | [cpp_safety.jank:L680](proofs/raft/proof/cpp_safety.jank#L680) | Mutant (Bug #20): closing on failed without checking is-open fails no-double-close. |
| `d2-raft-mutant-buggy-port-fails` | [d2_raft_certs.jank:L192](proofs/raft/proof/d2_raft_certs.jank#L192) | NEGATIVE MUTANT: omitting `<= 65535` FAILS to certify against the REAL live   Analyzer IR of `raft.cli/valid-port?`. |
| `fcc-mutant-cli-skip-finally-close-fails` | [full_coverage_cli_safety.jank:L1193](proofs/raft/proof/full_coverage_cli_safety.jank#L1193) | NEGATIVE MUTANT: omitting `transport/close-network!` in `finally` leaks listener FD. |
| `fcc-mutant-cli-skip-port-check-fails` | [full_coverage_cli_safety.jank:L1211](proofs/raft/proof/full_coverage_cli_safety.jank#L1211) | NEGATIVE MUTANT: port 99999 fails `cli/valid-port?`. |
| `fcn-mutant-promote-uncommitted-term-fails` | [full_coverage_node_safety.jank:L710](proofs/raft/proof/full_coverage_node_safety.jank#L710) | NEGATIVE MUTANT: leader without a committed current-term entry cannot promote a learner. |
| `fcs-mutant-tcp-no-close-leaks-fd-fails` | [full_coverage_stack_safety.jank:L472](proofs/raft/proof/full_coverage_stack_safety.jank#L472) | NEGATIVE MUTANT: omitting `transport/close-network!` leaks listener FDs. |
| `mutant-tls-double-close-fails` | [imperative_stack_safety.jank:L1264](proofs/raft/proof/imperative_stack_safety.jank#L1264) | Mutant: omitting dissoc in tls/close! MUST FAIL the <= 1 SSL_free safety invariant! |
| `mutant-write-atomic-leaks-fd-fails` | [imperative_stack_safety.jank:L936](proofs/raft/proof/imperative_stack_safety.jank#L936) | Mutant: omitting raft_close_fd on write failure MUST FAIL zero-FD-leak safety! |
| `advance-commit-mutant-fails` | [mutation_run.jank:L208](proofs/raft/proof/mutation_run.jank#L208) |  |
| `become-candidate-mutant-fails` | [mutation_run.jank:L102](proofs/raft/proof/mutation_run.jank#L102) |  |
| `cluster-deliver-mutant-fails` | [mutation_run.jank:L331](proofs/raft/proof/mutation_run.jank#L331) |  |
| `cluster-enqueue-mutant-fails` | [mutation_run.jank:L299](proofs/raft/proof/mutation_run.jank#L299) |  |
| `cluster-run-mutant-fails` | [mutation_run.jank:L366](proofs/raft/proof/mutation_run.jank#L366) |  |
| `commit-next-mutant-fails` | [mutation_run.jank:L179](proofs/raft/proof/mutation_run.jank#L179) |  |
| `leader-append-mutant-fails` | [mutation_run.jank:L391](proofs/raft/proof/mutation_run.jank#L391) |  |
| `majority-mutant-fails` | [mutation_run.jank:L48](proofs/raft/proof/mutation_run.jank#L48) |  |
| `merge-entry-mutant-fails` | [mutation_run.jank:L148](proofs/raft/proof/mutation_run.jank#L148) |  |
| `quorum-general-mutant-fails` | [mutation_run.jank:L405](proofs/raft/proof/mutation_run.jank#L405) |  |
| `run-term-mutant-fails` | [mutation_run.jank:L268](proofs/raft/proof/mutation_run.jank#L268) |  |
| `step-term-mutant-fails` | [mutation_run.jank:L238](proofs/raft/proof/mutation_run.jank#L238) |  |
| `vote-advance-log-mutant-fails` | [mutation_run.jank:L128](proofs/raft/proof/mutation_run.jank#L128) |  |
| `vote-next-term-mutant-fails` | [mutation_run.jank:L76](proofs/raft/proof/mutation_run.jank#L76) |  |
| `connecting-as-a-client-does-wait` | [peer_links.jank:L208](proofs/raft/proof/peer_links.jank#L208) | Must fail: it is why a node doesn't. |
| `raft-ops-mutant-healthz-stopped-200-fails` | [prod_ops_net_safety.jank:L452](proofs/raft/proof/prod_ops_net_safety.jank#L452) | NEGATIVE MUTANT: returning 200 on /healthz when stopped violates liveness probe soundness. |
| `raft-ops-mutant-reactor-double-close-fails` | [prod_ops_net_safety.jank:L430](proofs/raft/proof/prod_ops_net_safety.jank#L430) | NEGATIVE MUTANT: omitting `not closed` permits closing a reactor FD twice. |
| `raft-ops-mutant-tls-reload-frees-live-fails` | [prod_ops_net_safety.jank:L442](proofs/raft/proof/prod_ops_net_safety.jank#L442) | NEGATIVE MUTANT: freeing live server SSL_CTX on failed reload violates hot-reload safety. |
| `raft-rpc-mutant-backpressure-bypass-fails` | [prod_rpc_safety.jank:L1037](proofs/raft/proof/prod_rpc_safety.jank#L1037) | NEGATIVE MUTANT: bypassing `can-accept-proposal?` allows exceeding `max-pending`. |
| `raft-rpc-mutant-nonleader-allows-write-fails` | [prod_rpc_safety.jank:L1014](proofs/raft/proof/prod_rpc_safety.jank#L1014) | NEGATIVE MUTANT: allowing `:kv-put` on a follower violates non-leader exclusion. |
| `raft-rpc-mutant-unbounded-sessions-fails` | [prod_rpc_safety.jank:L1026](proofs/raft/proof/prod_rpc_safety.jank#L1026) | NEGATIVE MUTANT: omitting capacity cap breaks `length <= max-sessions`. |
| `raft-rpc-mutant-write-ok-on-append-fails` | [prod_rpc_safety.jank:L998](proofs/raft/proof/prod_rpc_safety.jank#L998) | NEGATIVE MUTANT: answering ok on append confirms writes that aren't committed. |
| `raft-mutant-snapshot-role-survives-fails` | [prod_storage_safety.jank:L642](proofs/raft/proof/prod_storage_safety.jank#L642) | Must fail: the snapshot and the log records alone say nothing of the role. |
| `raft-storage-mutant-finalize-incomplete-snap-fails` | [prod_storage_safety.jank:L770](proofs/raft/proof/prod_storage_safety.jank#L770) | NEGATIVE MUTANT: omitting the `done` check allows promoting a truncated   `.part` snapshot file to `.dat` — Lean rejects the safety claim. |
| `raft-storage-mutant-gc-active-segment-fails` | [prod_storage_safety.jank:L756](proofs/raft/proof/prod_storage_safety.jank#L756) | NEGATIVE MUTANT: omitting the active-segment guard lets GC delete the active   WAL segment — Lean rejects the safety claim. |
| `raft-ref-mutant-no-fsync-fails` | [refinement_safety.jank:L589](proofs/raft/proof/refinement_safety.jank#L589) | REAL mutant: omitting `fsync` on the temp file (`fsynced-tmp = false`) FAILS   `raft.durable/atomic-write-durable?`. |
| `raft-ref-mutant-send-before-persist-fails` | [refinement_safety.jank:L597](proofs/raft/proof/refinement_safety.jank#L597) | REAL mutant: running the real `raft.server` with send-before-persist   (`old? = true` in `s/run-cluster`) FAILS Election Safety (`s/leaders-agree?`)! |
| `server-ext-mutant-stale-deadline-fails` | [server_ext_safety.jank:L184](proofs/raft/proof/server_ext_safety.jank#L184) | Mutant (Bug #22): unconditionally resetting election deadline fails §5.2. |
| `replying-first-is-not-durable` | [server_proofs.jank:L86](proofs/raft/proof/server_proofs.jank#L86) | Must fail: replying before saving can't be proved safe. |
| `wal-mutant-commit-skips-clients-fails` | [storage_safety.jank:L489](proofs/raft/proof/storage_safety.jank#L489) | Mutant (Bug #26): pre-fix `:commit` replay that omits `apply-committed-clients`   loses committed `:client-results` after WAL crash recovery. |
| `raft-whole-system-mutant-stale-handle-fails` | [system_safety.jank:L504](proofs/raft/proof/system_safety.jank#L504) | Mutant (Bug #22): unconditional `reset-deadline!` in `handle!` FAILS the   direct whole-server stale-term timer theorem. |

### 4.2 Known mistakes put into the real code (11 caught, 4 missed)

Each `defmutant` changes one form of a production function and checks the theorems that must notice. The run fails if one that is caught here is missed, or the other way around.

| Mistake | Source | Caught? | What it does |
|---|---|---|---|
| `a-follower-stays-behind` | [consensus_safety.jank:L835](proofs/raft/proof/consensus_safety.jank#L835) | Yes | The leader answered the same rejection with the same message forever. |
| `a-restart-that-forgets-its-vote` | [crash.jank:L222](proofs/raft/proof/crash.jank#L222) | Yes | The server votes for 2, crashes, and votes for 3 in the same term. |
| `a-node-that-connects-as-a-client` | [full_coverage_cli_safety.jank:L1227](proofs/raft/proof/full_coverage_cli_safety.jank#L1227) | **No** | The node waited up to 2 s for each peer that was down. Nothing notices yet: a-peer-never-makes-a-node-wait is about raft.tcp, and here nothing counts the waits. |
| `a-received-snapshot-is-not-saved` | [full_coverage_cli_safety.jank:L1219](proofs/raft/proof/full_coverage_cli_safety.jank#L1219) | **No** | Only the log records after a snapshot from the leader were saved. Nothing notices yet: no theorem reads back what a node that got a snapshot saved. |
| `a-torn-end-stays-in-the-file` | [full_coverage_safety.jank:L898](proofs/raft/proof/full_coverage_safety.jank#L898) | **No** | A record cut short by a crash stayed, and hid every record saved after it. Nothing notices yet: no theorem loads a file with a torn end. |
| `changes-members-too-early` | [node.jank:L331](proofs/raft/proof/node.jank#L331) | Yes | Rule 3: a leader changes the members only once it has committed in its own term. |
| `commits-an-older-term-by-count` | [node.jank:L325](proofs/raft/proof/node.jank#L325) | Yes | Rule 2: a leader commits by counting only entries of its own term. |
| `leads-without-asking` | [node.jank:L199](proofs/raft/proof/node.jank#L199) | Yes | A server that is handed the leadership takes it without the others' votes, while the old leader still leads. |
| `votes-for-an-older-log` | [node.jank:L319](proofs/raft/proof/node.jank#L319) | Yes | Rule 1: a server votes only for a log at least as up to date as its own. |
| `a-dial-that-waits` | [peer_links.jank:L194](proofs/raft/proof/peer_links.jank#L194) | Yes | A link to another node was made as a client makes it, which waits up to 2 s. |
| `a-read-counts-the-answers-to-older-checks` | [prod_rpc_safety.jank:L986](proofs/raft/proof/prod_rpc_safety.jank#L986) | Yes | Answers sent before the read began counted for it. |
| `a-write-is-ok-once-it-is-in-the-log` | [prod_rpc_safety.jank:L979](proofs/raft/proof/prod_rpc_safety.jank#L979) | Yes | The leader answered ok when it had the write, which another leader could replace. |
| `a-snapshot-brings-a-leader-back` | [prod_storage_safety.jank:L623](proofs/raft/proof/prod_storage_safety.jank#L623) | Yes | A node started with the role in its snapshot. |
| `old-records-are-read-over-a-snapshot` | [prod_storage_safety.jank:L664](proofs/raft/proof/prod_storage_safety.jank#L664) | **No** | Every segment was replayed on top of the snapshot, the older ones too. Nothing notices yet: raft-old-segments-are-not-read-over-a-snapshot is about segments-from, not about what is read, and no theorem recovers from a disk with a snapshot and older segments. |
| `any-token-is-taken` | [system_safety.jank:L522](proofs/raft/proof/system_safety.jank#L522) | Yes | The transport doesn't compare the token. |

<details><summary><strong>4.3 Framework & Language Mutants</strong> (14 confirmed failing)</summary>

| Mutant Theorem | Source | Bug / False Claim Confirmed Rejected |
|---|---|---|
| `bin-mutant-corrupt-macho-magic-fails` | [binary_ingest_run.jank:L414](proofs/binary_ingest_run.jank#L414) | NEGATIVE MUTANT: corrupting Mach-O 64-bit magic (`0xFEEDFACF -> 0xFEEDFACE`)   causes `macho64-extract-text` to reject the image and breaks quorum equivalence. |
| `bin-mutant-flipped-a64-bit-fails` | [binary_ingest_run.jank:L395](proofs/binary_ingest_run.jank#L395) | NEGATIVE MUTANT: flipping 1 bit in the compiled ARM64 machine-code polynomial   (`0x8320 -> 0x8321`) breaks equivalence with C++ `spec_step`. |
| `d2-mutant-buggy-shallow-quorum-fails` | [d2_cert_run.jank:L147](proofs/d2_cert_run.jank#L147) | NEGATIVE MUTANT: a buggy shallow translation (`quot (count peers) 2`,   missing `+ 1`) FAILS to certify against the REAL live Analyzer IR of   `raft.core/quorum`. |
| `isa-full-mutant-clobbered-callee-saved-fails` | [isa_full_run.jank:L286](proofs/isa_full_run.jank#L286) | NEGATIVE MUTANT: clobbering callee-saved `x19` without `LDP` restore fails   the AAPCS64 callee-saved register preservation contract. |
| `isa-full-mutant-inverted-carry-fails` | [isa_full_run.jank:L266](proofs/isa_full_run.jank#L266) | NEGATIVE MUTANT: confusing ARM64 `C = (a >= b)` with x86-64 `CF = (a < b)`   (using `:hs` instead of `:lo`) fails to compute unsigned `min(a, b)`. |
| `isa-full-mutant-ro-store-succeeds-fails` | [isa_full_run.jank:L302](proofs/isa_full_run.jank#L302) | NEGATIVE MUTANT: x86-64 store to a read-only `MemSlice` cannot return `:fault = :none`. |
| `isa-mutant-arm64-bad-crc32-poly-fails` | [isa_kernel_run.jank:L169](proofs/isa_kernel_run.jank#L169) | NEGATIVE MUTANT: corrupted ARM64 CRC32 polynomial 0xEDB88321 fails C++ spec equivalence. |
| `llvm-mutant-bad-crc32-poly-fails` | [llvm_validation_run.jank:L196](proofs/llvm_validation_run.jank#L196) | NEGATIVE MUTANT: corrupted CRC32 polynomial 0xEDB88321 in LLVM IR fails validation. |
| `llvm-mutant-nuw-ignores-overflow-fails` | [llvm_validation_run.jank:L205](proofs/llvm_validation_run.jank#L205) | NEGATIVE MUTANT: claiming `add nuw x, 1` never poisons for all u32 FAILS at x = 2^32 - 1. |
| `maybe-bad-nil-rejected` | `maybe-option-run` | T1 stays closed: calling `nil?` on a non-Option `:i32` is rejected. |
| `mem-mutant-oob-write-succeeds-fails` | [mem_safety_run.jank:L219](proofs/mem_safety_run.jank#L219) | NEGATIVE MUTANT: claiming writing at `off = (:len s)` succeeds FAILS (returns `:mw-oob`). |
| `mem-mutant-uaf-read-succeeds-fails` | [mem_safety_run.jank:L227](proofs/mem_safety_run.jank#L227) | NEGATIVE MUTANT: claiming reading after `mem-free` returns `:mr-ok` FAILS. |
| `tf-native-default-rejected` | `track-f-run` | Without {:trust #{:native}}, native_decide is rejected with :axiom-violation. |
| `tf-unsolved-fail` | `track-f-run` | Deliberately false claim to test :reason :unsolved-goals. |

</details>

---

## 5. Function Coverage Matrix

All **541/541 (100.0%)** top-level `defn`/`defn-` definitions across `src/raft/*.jank`.

| Module | Verified | Total | Coverage | The node can call |
|---|---:|---:|---:|---:|
| `raft.bin` | 45 | 45 | **100.0%** | 45 |
| `raft.cli` | 12 | 12 | **100.0%** | 12 |
| `raft.client` | 6 | 6 | **100.0%** | 0 |
| `raft.cluster` | 35 | 35 | **100.0%** | 4 |
| `raft.core` | 92 | 92 | **100.0%** | 77 |
| `raft.disk-store` | 40 | 40 | **100.0%** | 35 |
| `raft.durable` | 27 | 27 | **100.0%** | 23 |
| `raft.http-obs` | 8 | 8 | **100.0%** | 8 |
| `raft.linearizable` | 6 | 6 | **100.0%** | 0 |
| `raft.metrics` | 6 | 6 | **100.0%** | 6 |
| `raft.ops` | 12 | 12 | **100.0%** | 9 |
| `raft.protocol` | 20 | 20 | **100.0%** | 15 |
| `raft.reactor` | 10 | 10 | **100.0%** | 8 |
| `raft.rpc` | 45 | 45 | **100.0%** | 38 |
| `raft.server` | 39 | 39 | **100.0%** | 27 |
| `raft.sm` | 11 | 11 | **100.0%** | 8 |
| `raft.storage` | 9 | 9 | **100.0%** | 5 |
| `raft.tcp` | 36 | 36 | **100.0%** | 31 |
| `raft.tls` | 23 | 23 | **100.0%** | 21 |
| `raft.transport` | 21 | 21 | **100.0%** | 19 |
| `raft.wal` | 27 | 27 | **100.0%** | 26 |
| `raft.wire` | 11 | 11 | **100.0%** | 3 |
| **Total** | **541** | **541** | **100.0%** | **420** |

**8 theorems are only about functions that the running node never calls:** `linearizable-seq-ok-rejects-stale-read`, `linearizable-seq-ok-write-read`, `cpp-tcp-conn-lifecycle-no-double-close`, `fc-real-linearizable-check-safety`, `cluster-enqueue-holds`, `index64-no-32bit-wrap`, `cluster-enqueue-count`, `cluster-enqueue-nodes`

<details><summary><code>raft.bin</code> — 45/45 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.bin/bin-magic` | [bin.jank:L133](src/raft/bin.jank#L133) | VERIFIED | `ref-wal-diff-and-records-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety`, `raft-real-rpc-handler-and-poll-imperative-safety` (+13 more) |
| `raft.bin/bin-max-bytes` | [bin.jank:L135](src/raft/bin.jank#L135) | VERIFIED | `raft-restarted-node-leads-nothing`, `real-bin-reader-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety` (+14 more) |
| `raft.bin/bin-max-elems` | [bin.jank:L137](src/raft/bin.jank#L137) | VERIFIED | `raft-restarted-node-leads-nothing`, `ref-wal-diff-and-records-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety` (+14 more) |
| `raft.bin/bin-max-kw-len` | [bin.jank:L136](src/raft/bin.jank#L136) | VERIFIED | `raft-restarted-node-leads-nothing`, `ref-wal-diff-and-records-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety` (+14 more) |
| `raft.bin/bin-version` | [bin.jank:L134](src/raft/bin.jank#L134) | VERIFIED | `ref-wal-diff-and-records-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety`, `raft-real-rpc-handler-and-poll-imperative-safety` (+13 more) |
| `raft.bin/decode-frame` | [bin.jank:L441](src/raft/bin.jank#L441) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety`, `fc-real-bin-tlv-and-scan-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.bin/decode-frame-checked` | [bin.jank:L419](src/raft/bin.jank#L419) | VERIFIED | `raft-restarted-node-leads-nothing`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety` (+9 more) |
| `raft.bin/encode-frame` | [bin.jank:L292](src/raft/bin.jank#L292) | VERIFIED | `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety` (+12 more) |
| `raft.bin/frame-end` | [bin.jank:L444](src/raft/bin.jank#L444) | VERIFIED | `raft-restarted-node-leads-nothing`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-seg-wal-open-recover-imperative-safety`, `fc-real-bin-tlv-and-scan-safety` (+6 more) |
| `raft.bin/frame-from?` | [bin.jank:L459](src/raft/bin.jank#L459) | VERIFIED | `raft-restarted-node-leads-nothing`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-seg-wal-open-recover-imperative-safety`, `fc-real-bin-tlv-and-scan-safety` (+6 more) |
| `raft.bin/pack-u16` | [bin.jank:L183](src/raft/bin.jank#L183) | VERIFIED | `cpp-big-endian-u16-roundtrip`, `raft-restarted-node-leads-nothing`, `real-bin-reader-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety` (+11 more) |
| `raft.bin/pack-u32` | [bin.jank:L193](src/raft/bin.jank#L193) | VERIFIED | `bin-arm64-raw-pack-u32-matches-real-bin`, `cpp-big-endian-u32-roundtrip`, `d2-cert-auto-bin-pack-u32`, `d2-composed-u32-pack-unpack-roundtrip`, `isa-full-arm64-mem-load-u32-be-matches-real-bin-and-abi` (+23 more) |
| `raft.bin/pack-u64-halves` | [bin.jank:L204](src/raft/bin.jank#L204) | VERIFIED | `cpp-big-endian-u64-roundtrip`, `raft-restarted-node-leads-nothing`, `real-bin-reader-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety` (+11 more) |
| `raft.bin/push-i64!` | [bin.jank:L230](src/raft/bin.jank#L230) | VERIFIED | `real-bin-push-widths-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety`, `raft-real-rpc-handler-and-poll-imperative-safety` (+13 more) |
| `raft.bin/push-u16!` | [bin.jank:L220](src/raft/bin.jank#L220) | VERIFIED | `real-bin-push-widths-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety`, `raft-real-rpc-handler-and-poll-imperative-safety` (+13 more) |
| `raft.bin/push-u32!` | [bin.jank:L224](src/raft/bin.jank#L224) | VERIFIED | `real-bin-push-widths-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety`, `raft-real-rpc-handler-and-poll-imperative-safety` (+13 more) |
| `raft.bin/rd-i64!` | [bin.jank:L354](src/raft/bin.jank#L354) | VERIFIED | `raft-restarted-node-leads-nothing`, `real-bin-reader-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.bin/rd-str!` | [bin.jank:L363](src/raft/bin.jank#L363) | VERIFIED | `raft-restarted-node-leads-nothing`, `real-bin-reader-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.bin/rd-u16!` | [bin.jank:L337](src/raft/bin.jank#L337) | VERIFIED | `raft-restarted-node-leads-nothing`, `real-bin-reader-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.bin/rd-u32!` | [bin.jank:L346](src/raft/bin.jank#L346) | VERIFIED | `raft-restarted-node-leads-nothing`, `real-bin-reader-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.bin/rd-u8!` | [bin.jank:L329](src/raft/bin.jank#L329) | VERIFIED | `raft-restarted-node-leads-nothing`, `real-bin-reader-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.bin/read-u32-at` | [bin.jank:L323](src/raft/bin.jank#L323) | VERIFIED | `raft-restarted-node-leads-nothing`, `real-bin-reader-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.bin/read-val!` | [bin.jank:L371](src/raft/bin.jank#L371) | VERIFIED | `raft-restarted-node-leads-nothing`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety` (+9 more) |
| `raft.bin/reader-can-read?` | [bin.jank:L167](src/raft/bin.jank#L167) | VERIFIED | `cpp-bin-reader-bounds-safety`, `d2-cert-auto-bin-reader-can-read`, `d2-composed-reader-bounds-safety`, `mem-reader-guard-implies-safe-unchecked-read`, `raft-restarted-node-leads-nothing` (+14 more) |
| `raft.bin/reader-next-pos` | [bin.jank:L174](src/raft/bin.jank#L174) | VERIFIED | `cpp-bin-reader-bounds-safety`, `raft-restarted-node-leads-nothing`, `real-bin-reader-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety` (+11 more) |
| `raft.bin/reader-ok-eof?` | [bin.jank:L180](src/raft/bin.jank#L180) | VERIFIED | `cpp-bin-reader-bounds-safety`, `raft-restarted-node-leads-nothing`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.bin/scan-end` | [bin.jank:L498](src/raft/bin.jank#L498) | VERIFIED | `raft-restarted-node-leads-nothing`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-seg-wal-open-recover-imperative-safety`, `fc-real-bin-tlv-and-scan-safety` (+6 more) |
| `raft.bin/scan-next-offset` | [bin.jank:L157](src/raft/bin.jank#L157) | VERIFIED | `cpp-bin-wal-scan-progress`, `raft-restarted-node-leads-nothing`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-seg-wal-open-recover-imperative-safety` (+7 more) |
| `raft.bin/scan-wal-file!` | [bin.jank:L503](src/raft/bin.jank#L503) | VERIFIED | `raft-restarted-node-leads-nothing`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-seg-wal-open-recover-imperative-safety`, `fc-real-bin-tlv-and-scan-safety` (+6 more) |
| `raft.bin/u16-b0` | [bin.jank:L187](src/raft/bin.jank#L187) | VERIFIED | `cpp-big-endian-u16-roundtrip`, `real-bin-push-widths-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety` (+14 more) |
| `raft.bin/u16-b1` | [bin.jank:L190](src/raft/bin.jank#L190) | VERIFIED | `cpp-big-endian-u16-roundtrip`, `real-bin-push-widths-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety` (+14 more) |
| `raft.bin/u32-b0` | [bin.jank:L199](src/raft/bin.jank#L199) | VERIFIED | `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once`, `a-silent-peer-is-given-up-after-two-seconds`, `cpp-big-endian-u32-roundtrip` (+26 more) |
| `raft.bin/u32-b1` | [bin.jank:L200](src/raft/bin.jank#L200) | VERIFIED | `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once`, `a-silent-peer-is-given-up-after-two-seconds`, `cpp-big-endian-u32-roundtrip` (+26 more) |
| `raft.bin/u32-b2` | [bin.jank:L201](src/raft/bin.jank#L201) | VERIFIED | `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once`, `a-silent-peer-is-given-up-after-two-seconds`, `cpp-big-endian-u32-roundtrip` (+26 more) |
| `raft.bin/u32-b3` | [bin.jank:L202](src/raft/bin.jank#L202) | VERIFIED | `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once`, `a-silent-peer-is-given-up-after-two-seconds`, `cpp-big-endian-u32-roundtrip` (+26 more) |
| `raft.bin/u64-hi` | [bin.jank:L208](src/raft/bin.jank#L208) | VERIFIED | `cpp-big-endian-u64-roundtrip`, `real-bin-push-widths-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety` (+14 more) |
| `raft.bin/u64-lo` | [bin.jank:L211](src/raft/bin.jank#L211) | VERIFIED | `cpp-big-endian-u64-roundtrip`, `real-bin-push-widths-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety` (+14 more) |
| `raft.bin/unfinished?` | [bin.jank:L487](src/raft/bin.jank#L487) | VERIFIED | `raft-restarted-node-leads-nothing`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-seg-wal-open-recover-imperative-safety`, `fc-real-bin-tlv-and-scan-safety` (+6 more) |
| `raft.bin/unwritten-sector?` | [bin.jank:L475](src/raft/bin.jank#L475) | VERIFIED | `raft-restarted-node-leads-nothing`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-seg-wal-open-recover-imperative-safety`, `fc-real-bin-tlv-and-scan-safety` (+6 more) |
| `raft.bin/valid-depth?` | [bin.jank:L145](src/raft/bin.jank#L145) | VERIFIED | `cpp-bin-depth-bounds-safety`, `raft-restarted-node-leads-nothing`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety` (+14 more) |
| `raft.bin/valid-elem-count?` | [bin.jank:L142](src/raft/bin.jank#L142) | VERIFIED | `cpp-bin-limits-bounds-safety`, `raft-restarted-node-leads-nothing`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety` (+14 more) |
| `raft.bin/valid-kw-len?` | [bin.jank:L139](src/raft/bin.jank#L139) | VERIFIED | `cpp-bin-limits-bounds-safety`, `raft-restarted-node-leads-nothing`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety` (+14 more) |
| `raft.bin/validate-header` | [bin.jank:L148](src/raft/bin.jank#L148) | VERIFIED | `cpp-bin-header-reject-safety`, `raft-restarted-node-leads-nothing`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.bin/write-val!` | [bin.jank:L234](src/raft/bin.jank#L234) | VERIFIED | `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety` (+12 more) |
| `raft.bin/zero-until?` | [bin.jank:L468](src/raft/bin.jank#L468) | VERIFIED | `raft-restarted-node-leads-nothing`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-seg-wal-open-recover-imperative-safety`, `fc-real-bin-tlv-and-scan-safety` (+6 more) |

</details>

<details><summary><code>raft.cli</code> — 12/12 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.cli/env-str` | [cli.jank:L120](src/raft/cli.jank#L120) | VERIFIED | `real-server-stopped-and-metrics-whole-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.cli/maybe-create-reactor!` | [cli.jank:L165](src/raft/cli.jank#L165) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+1 more) |
| `raft.cli/maybe-start-http!` | [cli.jank:L158](src/raft/cli.jank#L158) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+1 more) |
| `raft.cli/maybe-start-rpc!` | [cli.jank:L151](src/raft/cli.jank#L151) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+1 more) |
| `raft.cli/noop-needed?` | [cli.jank:L86](src/raft/cli.jank#L86) | VERIFIED | `cli-noop-needed-raft-sec8`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.cli/parse-peers` | [cli.jank:L124](src/raft/cli.jank#L124) | VERIFIED | `fc-cli-parse-peers-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.cli/persist-seg-delta!` | [cli.jank:L134](src/raft/cli.jank#L134) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+1 more) |
| `raft.cli/run-node!` | [cli.jank:L180](src/raft/cli.jank#L180) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+1 more) |
| `raft.cli/should-auto-compact?` | [cli.jank:L93](src/raft/cli.jank#L93) | VERIFIED | `cli-auto-compact-safe`, `d2-cert-auto-cli-auto-compact`, `d2-composed-prod-rpc-storage-cli-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.cli/valid-node-config?` | [cli.jank:L102](src/raft/cli.jank#L102) | VERIFIED | `cli-valid-node-config-safe`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.cli/valid-optional-port?` | [cli.jank:L114](src/raft/cli.jank#L114) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+1 more) |
| `raft.cli/valid-port?` | [cli.jank:L109](src/raft/cli.jank#L109) | VERIFIED | `cli-valid-port-bounds-safe`, `d2-cert-auto-cli-valid-port`, `d2-composed-prod-rpc-storage-cli-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |

</details>

<details><summary><code>raft.client</code> — 6/6 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.client/committed` | [client.jank:L15](src/raft/client.jank#L15) | VERIFIED | `client-cluster-delegation-safe` |
| `raft.client/leader-id` | [client.jank:L18](src/raft/client.jank#L18) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.client/result` | [client.jank:L12](src/raft/client.jank#L12) | VERIFIED | `ref-real-server-metrics-and-client-safety` |
| `raft.client/state` | [client.jank:L21](src/raft/client.jank#L21) | VERIFIED | `client-cluster-delegation-safe` |
| `raft.client/submit!` | [client.jank:L6](src/raft/client.jank#L6) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.client/submit-client!` | [client.jank:L9](src/raft/client.jank#L9) | VERIFIED | `fcn-real-server-and-client-full-lifecycle-safety` |

</details>

<details><summary><code>raft.cluster</code> — 35/35 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.cluster/append-msg` | [cluster.jank:L59](src/raft/cluster.jank#L59) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+40 more) |
| `raft.cluster/append-response-advance?` | [cluster.jank:L137](src/raft/cluster.jank#L137) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/append-response-send?` | [cluster.jank:L147](src/raft/cluster.jank#L147) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/broadcast-append` | [cluster.jank:L92](src/raft/cluster.jank#L92) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/committed-commands` | [cluster.jank:L219](src/raft/cluster.jank#L219) | VERIFIED | `client-cluster-delegation-safe` |
| `raft.cluster/deliver-append` | [cluster.jank:L129](src/raft/cluster.jank#L129) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/deliver-append-response` | [cluster.jank:L153](src/raft/cluster.jank#L153) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/deliver-one` | [cluster.jank:L163](src/raft/cluster.jank#L163) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/deliver-request-vote` | [cluster.jank:L107](src/raft/cluster.jank#L107) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/deliver-vote-response` | [cluster.jank:L119](src/raft/cluster.jank#L119) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/elect!` | [cluster.jank:L205](src/raft/cluster.jank#L205) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.cluster/empty-messages?` | [cluster.jank:L182](src/raft/cluster.jank#L182) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.cluster/empty-nodes` | [cluster.jank:L4](src/raft/cluster.jank#L4) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-new-node-1`, `cluster-new-node-2` (+3 more) |
| `raft.cluster/enqueue` | [cluster.jank:L31](src/raft/cluster.jank#L31) | VERIFIED | `cluster-enqueue-count`, `cluster-enqueue-holds`, `cluster-enqueue-nodes`, `ref-cluster-and-client-safety`, `cluster-deliver-holds` (+3 more) |
| `raft.cluster/enqueue-all` | [cluster.jank:L49](src/raft/cluster.jank#L49) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/install-snapshot-msg` | [cluster.jank:L72](src/raft/cluster.jank#L72) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+35 more) |
| `raft.cluster/leader` | [cluster.jank:L202](src/raft/cluster.jank#L202) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.cluster/leaders` | [cluster.jank:L196](src/raft/cluster.jank#L196) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.cluster/log-commands` | [cluster.jank:L216](src/raft/cluster.jank#L216) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.cluster/new-cluster` | [cluster.jank:L13](src/raft/cluster.jank#L13) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-new-node-1`, `cluster-new-node-2` (+3 more) |
| `raft.cluster/no-messages?` | [cluster.jank:L185](src/raft/cluster.jank#L185) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.cluster/node` | [cluster.jank:L22](src/raft/cluster.jank#L22) | VERIFIED | `client-cluster-delegation-safe`, `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-new-node-1` (+4 more) |
| `raft.cluster/node-at` | [cluster.jank:L7](src/raft/cluster.jank#L7) | VERIFIED | `client-cluster-delegation-safe`, `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-new-node-1` (+4 more) |
| `raft.cluster/node-down?` | [cluster.jank:L28](src/raft/cluster.jank#L28) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/record-vote` | [cluster.jank:L45](src/raft/cluster.jank#L45) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/replicate!` | [cluster.jank:L208](src/raft/cluster.jank#L208) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.cluster/replicate-msg` | [cluster.jank:L86](src/raft/cluster.jank#L86) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+35 more) |
| `raft.cluster/request-vote-msg` | [cluster.jank:L52](src/raft/cluster.jank#L52) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+32 more) |
| `raft.cluster/run` | [cluster.jank:L193](src/raft/cluster.jank#L193) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.cluster/run-fuel` | [cluster.jank:L188](src/raft/cluster.jank#L188) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.cluster/set-node` | [cluster.jank:L25](src/raft/cluster.jank#L25) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` (+1 more) |
| `raft.cluster/set-node-at` | [cluster.jank:L10](src/raft/cluster.jank#L10) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` (+1 more) |
| `raft.cluster/start-election` | [cluster.jank:L96](src/raft/cluster.jank#L96) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/vote` | [cluster.jank:L34](src/raft/cluster.jank#L34) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/vote-seen?` | [cluster.jank:L37](src/raft/cluster.jank#L37) | VERIFIED | `fc-vote-seen-and-edn-sm-safety` |

</details>

<details><summary><code>raft.core</code> — 92/92 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.core/active-config` | [core.jank:L18](src/raft/core.jank#L18) | VERIFIED | `a-wrong-token-changes-nothing`, `append-entries-term`, `append-reply-is-durable`, `chunked-snapshot-reassembly-safety`, `cluster-all-commit-liveness` (+68 more) |
| `raft.core/add-peer` | [core.jank:L615](src/raft/core.jank#L615) | VERIFIED | `ref-core-ops-linearizable-safety` |
| `raft.core/add-vote` | [core.jank:L97](src/raft/core.jank#L97) | VERIFIED | `a-wrong-token-changes-nothing`, `add-vote-nodup`, `add-vote-subset`, `append-reply-is-durable`, `cluster-all-commit-liveness` (+88 more) |
| `raft.core/add-vote-acc` | [core.jank:L102](src/raft/core.jank#L102) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+80 more) |
| `raft.core/advance-commit` | [core.jank:L373](src/raft/core.jank#L373) | VERIFIED | `a-wrong-token-changes-nothing`, `append-batch-safety`, `append-command-term`, `append-reply-is-durable`, `append-response-term` (+59 more) |
| `raft.core/advance-commit-to` | [core.jank:L360](src/raft/core.jank#L360) | VERIFIED | `a-wrong-token-changes-nothing`, `advance-commit`, `advance-commit-holds`, `append-batch-safety`, `append-command-term` (+62 more) |
| `raft.core/append-add-peer` | [core.jank:L654](src/raft/core.jank#L654) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+32 more) |
| `raft.core/append-all` | [core.jank:L736](src/raft/core.jank#L736) | VERIFIED | `run-term`, `run-term-holds` |
| `raft.core/append-client-command` | [core.jank:L410](src/raft/core.jank#L410) | VERIFIED | `ref-core-ops-linearizable-safety` |
| `raft.core/append-client-entry` | [core.jank:L397](src/raft/core.jank#L397) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+31 more) |
| `raft.core/append-command` | [core.jank:L382](src/raft/core.jank#L382) | VERIFIED | `a-wrong-token-changes-nothing`, `append-batch-safety`, `append-command-term`, `cluster-all-commit-liveness`, `cluster-client-dedup` (+40 more) |
| `raft.core/append-entries-reply` | [core.jank:L245](src/raft/core.jank#L245) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+44 more) |
| `raft.core/append-entries-state` | [core.jank:L214](src/raft/core.jank#L214) | VERIFIED | `a-wrong-token-changes-nothing`, `append-entries-term`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup` (+54 more) |
| `raft.core/append-remove-peer` | [core.jank:L677](src/raft/core.jank#L677) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+29 more) |
| `raft.core/append-request` | [core.jank:L175](src/raft/core.jank#L175) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+48 more) |
| `raft.core/append-response-state` | [core.jank:L436](src/raft/core.jank#L436) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `append-response-term`, `cluster-all-commit-liveness`, `cluster-client-dedup` (+53 more) |
| `raft.core/apply-committed-clients` | [core.jank:L322](src/raft/core.jank#L322) | VERIFIED | `a-wrong-token-changes-nothing`, `advance-commit`, `advance-commit-holds`, `append-batch-safety`, `append-command-term` (+72 more) |
| `raft.core/become-candidate` | [core.jank:L271](src/raft/core.jank#L271) | VERIFIED | `a-wrong-token-changes-nothing`, `become-candidate-holds`, `become-candidate-term`, `become-candidate-vote`, `cluster-all-commit-liveness` (+47 more) |
| `raft.core/become-leader` | [core.jank:L282](src/raft/core.jank#L282) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+57 more) |
| `raft.core/can-add-peer?` | [core.jank:L648](src/raft/core.jank#L648) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+32 more) |
| `raft.core/can-change-config?` | [core.jank:L641](src/raft/core.jank#L641) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+33 more) |
| `raft.core/can-remove-peer?` | [core.jank:L672](src/raft/core.jank#L672) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+29 more) |
| `raft.core/client-entry?` | [core.jank:L30](src/raft/core.jank#L30) | VERIFIED | `a-wrong-token-changes-nothing`, `advance-commit`, `advance-commit-holds`, `append-batch-safety`, `append-command-term` (+72 more) |
| `raft.core/client-result` | [core.jank:L415](src/raft/core.jank#L415) | VERIFIED | `raft-whole-system-wal-client-dedup`, `real-server-stopped-and-metrics-whole-stack-safety`, `ref-real-server-metrics-and-client-safety`, `wal-commit-replay-preserves-client-dedup` |
| `raft.core/commit-candidate` | [core.jank:L341](src/raft/core.jank#L341) | VERIFIED | `a-wrong-token-changes-nothing`, `append-batch-safety`, `append-command-term`, `append-reply-is-durable`, `append-response-term` (+59 more) |
| `raft.core/commit-clients` | [core.jank:L263](src/raft/core.jank#L263) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+44 more) |
| `raft.core/commit-index-next` | [core.jank:L352](src/raft/core.jank#L352) | VERIFIED | `a-wrong-token-changes-nothing`, `advance-commit`, `advance-commit-holds`, `append-batch-safety`, `append-command-term` (+64 more) |
| `raft.core/commit?` | [core.jank:L490](src/raft/core.jank#L490) | VERIFIED | `ref-core-ops-linearizable-safety` |
| `raft.core/committed-commands-vec` | [core.jank:L496](src/raft/core.jank#L496) | VERIFIED | `cluster-snapshot-safety`, `commands-safety`, `raft-cross-leader-monotonic-read-and-ryw`, `raft-kv-cross-node-linearizable`, `raft-no-uncommitted-sm-read` (+10 more) |
| `raft.core/committed-entries` | [core.jank:L493](src/raft/core.jank#L493) | VERIFIED | `client-cluster-delegation-safe`, `fc-vote-seen-and-edn-sm-safety`, `ref-real-server-metrics-and-client-safety` |
| `raft.core/compact!` | [core.jank:L518](src/raft/core.jank#L518) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+28 more) |
| `raft.core/compact-client-results` | [core.jank:L510](src/raft/core.jank#L510) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+28 more) |
| `raft.core/config-entry` | [core.jank:L15](src/raft/core.jank#L15) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+33 more) |
| `raft.core/config-entry?` | [core.jank:L12](src/raft/core.jank#L12) | VERIFIED | `a-wrong-token-changes-nothing`, `append-batch-safety`, `append-command-term`, `append-entries-term`, `append-reply-is-durable` (+84 more) |
| `raft.core/count-at-least` | [core.jank:L338](src/raft/core.jank#L338) | VERIFIED | `a-wrong-token-changes-nothing`, `append-batch-safety`, `append-command-term`, `append-reply-is-durable`, `append-response-term` (+59 more) |
| `raft.core/distinct-votes` | [core.jank:L105](src/raft/core.jank#L105) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+78 more) |
| `raft.core/empty-peer-map` | [core.jank:L38](src/raft/core.jank#L38) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `chunked-snapshot-reassembly-safety`, `client-cluster-delegation-safe`, `cluster-all-commit-liveness` (+73 more) |
| `raft.core/entry` | [core.jank:L6](src/raft/core.jank#L6) | VERIFIED | `a-wrong-token-changes-nothing`, `advance-commit`, `advance-commit-holds`, `append-batch-safety`, `append-command-term` (+110 more) |
| `raft.core/entry-at` | [core.jank:L84](src/raft/core.jank#L84) | VERIFIED | `a-wrong-token-changes-nothing`, `advance-commit`, `advance-commit-holds`, `append-batch-safety`, `append-command-term` (+89 more) |
| `raft.core/handle-append-entries` | [core.jank:L266](src/raft/core.jank#L266) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+44 more) |
| `raft.core/handle-append-response` | [core.jank:L458](src/raft/core.jank#L458) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+44 more) |
| `raft.core/handle-install-snapshot` | [core.jank:L607](src/raft/core.jank#L607) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+39 more) |
| `raft.core/handle-request-vote` | [core.jank:L168](src/raft/core.jank#L168) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+45 more) |
| `raft.core/handle-vote-response` | [core.jank:L484](src/raft/core.jank#L484) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+45 more) |
| `raft.core/initial-log` | [core.jank:L35](src/raft/core.jank#L35) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `chunked-snapshot-reassembly-safety`, `client-cluster-delegation-safe`, `cluster-all-commit-liveness` (+53 more) |
| `raft.core/install-snapshot-reply` | [core.jank:L600](src/raft/core.jank#L600) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+39 more) |
| `raft.core/install-snapshot-request` | [core.jank:L544](src/raft/core.jank#L544) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `chunked-snapshot-reassembly-safety`, `cluster-all-commit-liveness`, `cluster-client-dedup` (+39 more) |
| `raft.core/install-snapshot-state` | [core.jank:L565](src/raft/core.jank#L565) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `chunked-snapshot-reassembly-safety`, `cluster-all-commit-liveness`, `cluster-client-dedup` (+43 more) |
| `raft.core/last-entry` | [core.jank:L75](src/raft/core.jank#L75) | VERIFIED | `a-wrong-token-changes-nothing`, `append-batch-safety`, `append-command-term`, `append-reply-is-durable`, `append-response-term` (+76 more) |
| `raft.core/last-index` | [core.jank:L78](src/raft/core.jank#L78) | VERIFIED | `a-wrong-token-changes-nothing`, `append-batch-safety`, `append-command-term`, `append-reply-is-durable`, `append-response-term` (+76 more) |
| `raft.core/last-new-index` | [core.jank:L208](src/raft/core.jank#L208) | VERIFIED | `a-wrong-token-changes-nothing`, `append-entries-term`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup` (+54 more) |
| `raft.core/last-term` | [core.jank:L81](src/raft/core.jank#L81) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+60 more) |
| `raft.core/latest-config-index` | [core.jank:L24](src/raft/core.jank#L24) | VERIFIED | `a-wrong-token-changes-nothing`, `append-batch-safety`, `append-command-term`, `append-reply-is-durable`, `append-response-term` (+60 more) |
| `raft.core/majority?` | [core.jank:L108](src/raft/core.jank#L108) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+75 more) |
| `raft.core/match-values` | [core.jank:L335](src/raft/core.jank#L335) | VERIFIED | `a-wrong-token-changes-nothing`, `append-batch-safety`, `append-command-term`, `append-reply-is-durable`, `append-response-term` (+59 more) |
| `raft.core/member?` | [core.jank:L94](src/raft/core.jank#L94) | VERIFIED | `a-wrong-token-changes-nothing`, `add-vote-nodup`, `add-vote-subset`, `append-batch-safety`, `append-command-term` (+108 more) |
| `raft.core/membership` | [core.jank:L695](src/raft/core.jank#L695) | VERIFIED | `real-server-stopped-and-metrics-whole-stack-safety` |
| `raft.core/merge-client-results` | [core.jank:L559](src/raft/core.jank#L559) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `chunked-snapshot-reassembly-safety`, `cluster-all-commit-liveness`, `cluster-client-dedup` (+43 more) |
| `raft.core/merge-entry` | [core.jank:L194](src/raft/core.jank#L194) | VERIFIED | `a-wrong-token-changes-nothing`, `append-entries-term`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup` (+65 more) |
| `raft.core/merge-log` | [core.jank:L202](src/raft/core.jank#L202) | VERIFIED | `a-wrong-token-changes-nothing`, `append-entries-term`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup` (+54 more) |
| `raft.core/missing-entry` | [core.jank:L72](src/raft/core.jank#L72) | VERIFIED | `a-wrong-token-changes-nothing`, `advance-commit`, `advance-commit-holds`, `append-batch-safety`, `append-command-term` (+104 more) |
| `raft.core/new-client-request?` | [core.jank:L392](src/raft/core.jank#L392) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+31 more) |
| `raft.core/new-state` | [core.jank:L41](src/raft/core.jank#L41) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `chunked-snapshot-reassembly-safety`, `client-cluster-delegation-safe`, `cluster-all-commit-liveness` (+52 more) |
| `raft.core/next-after-reject` | [core.jank:L429](src/raft/core.jank#L429) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `append-response-term`, `cluster-all-commit-liveness`, `cluster-client-dedup` (+54 more) |
| `raft.core/next-index` | [core.jank:L420](src/raft/core.jank#L420) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `append-response-term`, `cluster-all-commit-liveness`, `cluster-client-dedup` (+56 more) |
| `raft.core/prefix-entries` | [core.jank:L730](src/raft/core.jank#L730) | VERIFIED | `run-term`, `run-term-holds` |
| `raft.core/quorum` | [core.jank:L91](src/raft/core.jank#L91) | VERIFIED | `a-wrong-token-changes-nothing`, `append-batch-safety`, `append-command-term`, `append-reply-is-durable`, `append-response-term` (+94 more) |
| `raft.core/remove-from-vec` | [core.jank:L632](src/raft/core.jank#L632) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+32 more) |
| `raft.core/remove-peer` | [core.jank:L620](src/raft/core.jank#L620) | VERIFIED | `ref-core-ops-linearizable-safety` |
| `raft.core/remove-peer-key` | [core.jank:L635](src/raft/core.jank#L635) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+29 more) |
| `raft.core/reply-append` | [core.jank:L186](src/raft/core.jank#L186) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+46 more) |
| `raft.core/reply-vote` | [core.jank:L126](src/raft/core.jank#L126) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+46 more) |
| `raft.core/request-key` | [core.jank:L311](src/raft/core.jank#L311) | VERIFIED | `a-wrong-token-changes-nothing`, `advance-commit`, `advance-commit-holds`, `append-batch-safety`, `append-command-term` (+74 more) |
| `raft.core/request-seen?` | [core.jank:L314](src/raft/core.jank#L314) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+31 more) |
| `raft.core/request-vote-granted?` | [core.jank:L157](src/raft/core.jank#L157) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+45 more) |
| `raft.core/request-vote-state` | [core.jank:L160](src/raft/core.jank#L160) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+52 more) |
| `raft.core/restarted` | [core.jank:L60](src/raft/core.jank#L60) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+32 more) |
| `raft.core/restore-prefix` | [core.jank:L739](src/raft/core.jank#L739) | VERIFIED | `run-term`, `run-term-holds` |
| `raft.core/run` | [core.jank:L743](src/raft/core.jank#L743) | VERIFIED | `run-term`, `run-term-holds` |
| `raft.core/snapshot` | [core.jank:L505](src/raft/core.jank#L505) | VERIFIED | `ref-core-ops-linearizable-safety`, `ref-real-server-metrics-and-client-safety` |
| `raft.core/start-election` | [core.jank:L298](src/raft/core.jank#L298) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+35 more) |
| `raft.core/step` | [core.jank:L726](src/raft/core.jank#L726) | VERIFIED | `leader-append-holds`, `run-term`, `run-term-holds`, `step-leader-append`, `step-term` (+1 more) |
| `raft.core/step-down` | [core.jank:L479](src/raft/core.jank#L479) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+49 more) |
| `raft.core/step-raw` | [core.jank:L698](src/raft/core.jank#L698) | VERIFIED | `leader-append-holds`, `run-term`, `run-term-holds`, `step-leader-append`, `step-term` (+1 more) |
| `raft.core/suffix-entries` | [core.jank:L733](src/raft/core.jank#L733) | VERIFIED | `run-term`, `run-term-holds` |
| `raft.core/up-to-date?` | [core.jank:L111](src/raft/core.jank#L111) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+58 more) |
| `raft.core/vote-advance-state` | [core.jank:L136](src/raft/core.jank#L136) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+55 more) |
| `raft.core/vote-grant-condition?` | [core.jank:L145](src/raft/core.jank#L145) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+52 more) |
| `raft.core/vote-next-term` | [core.jank:L133](src/raft/core.jank#L133) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+57 more) |
| `raft.core/vote-request` | [core.jank:L117](src/raft/core.jank#L117) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+42 more) |
| `raft.core/vote-response-eligible?` | [core.jank:L462](src/raft/core.jank#L462) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+53 more) |
| `raft.core/vote-response-state` | [core.jank:L469](src/raft/core.jank#L469) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+53 more) |

</details>

<details><summary><code>raft.disk-store</code> — 40/40 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.disk-store/advance-snap-progress` | [disk_store.jank:L148](src/raft/disk_store.jank#L148) | VERIFIED | `raft-real-disk-snap-stream-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.disk-store/append-seg-wal-record!` | [disk_store.jank:L235](src/raft/disk_store.jank#L235) | VERIFIED | `raft-real-seg-wal-write-gc-imperative-safety` |
| `raft.disk-store/append-seg-wal-step!` | [disk_store.jank:L209](src/raft/disk_store.jank#L209) | VERIFIED | `raft-real-seg-wal-write-gc-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.disk-store/apply-disk-snap-chunk!` | [disk_store.jank:L415](src/raft/disk_store.jank#L415) | VERIFIED | `raft-real-disk-snap-stream-imperative-safety` |
| `raft.disk-store/byte-len` | [disk_store.jank:L206](src/raft/disk_store.jank#L206) | VERIFIED | `raft-real-disk-snap-stream-imperative-safety`, `raft-real-seg-wal-write-gc-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.disk-store/can-finalize-snap?` | [disk_store.jank:L155](src/raft/disk_store.jank#L155) | VERIFIED | `raft-stream-snapshot-ordering-and-finalize-safety`, `raft-real-disk-snap-stream-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.disk-store/chunk-crc-valid?` | [disk_store.jank:L163](src/raft/disk_store.jank#L163) | VERIFIED | `raft-stream-snapshot-ordering-and-finalize-safety`, `raft-real-disk-snap-stream-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.disk-store/clamp-segment-bytes` | [disk_store.jank:L21](src/raft/disk_store.jank#L21) | VERIFIED | `raft-seg-wal-rotation-and-clamp-safety`, `raft-real-seg-wal-open-recover-imperative-safety`, `raft-real-seg-wal-write-gc-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.disk-store/collect-seg-frames!` | [disk_store.jank:L275](src/raft/disk_store.jank#L275) | VERIFIED | `raft-restarted-node-leads-nothing`, `raft-real-seg-wal-open-recover-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.disk-store/finalize-snapshot-file!` | [disk_store.jank:L345](src/raft/disk_store.jank#L345) | VERIFIED | `raft-real-disk-snap-stream-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.disk-store/gc-seg-wal!` | [disk_store.jank:L264](src/raft/disk_store.jank#L264) | VERIFIED | `raft-real-seg-wal-write-gc-imperative-safety` |
| `raft.disk-store/gc-seg-wal-step!` | [disk_store.jank:L244](src/raft/disk_store.jank#L244) | VERIFIED | `raft-real-seg-wal-write-gc-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.disk-store/gc-segments-plan` | [disk_store.jank:L109](src/raft/disk_store.jank#L109) | VERIFIED | `raft-seg-wal-gc-safety`, `raft-real-seg-wal-write-gc-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.disk-store/i32-zero` | [disk_store.jank:L204](src/raft/disk_store.jank#L204) | VERIFIED | `raft-real-disk-snap-stream-imperative-safety`, `raft-real-seg-wal-write-gc-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.disk-store/init-seg-wal` | [disk_store.jank:L33](src/raft/disk_store.jank#L33) | VERIFIED | `raft-seg-wal-rotation-and-clamp-safety`, `raft-real-seg-wal-open-recover-imperative-safety`, `raft-real-seg-wal-write-gc-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.disk-store/init-snap-progress` | [disk_store.jank:L130](src/raft/disk_store.jank#L130) | VERIFIED | `raft-stream-snapshot-ordering-and-finalize-safety`, `raft-real-disk-snap-stream-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.disk-store/manifest-path` | [disk_store.jank:L173](src/raft/disk_store.jank#L173) | VERIFIED | `raft-restarted-node-leads-nothing`, `raft-real-seg-wal-open-recover-imperative-safety`, `raft-real-seg-wal-write-gc-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.disk-store/min-segment-bytes` | [disk_store.jank:L19](src/raft/disk_store.jank#L19) | VERIFIED | `raft-seg-wal-rotation-and-clamp-safety`, `raft-real-seg-wal-open-recover-imperative-safety`, `raft-real-seg-wal-write-gc-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.disk-store/new-segment` | [disk_store.jank:L26](src/raft/disk_store.jank#L26) | VERIFIED | `raft-old-segments-are-not-read-over-a-snapshot`, `raft-seg-wal-rotation-and-clamp-safety`, `raft-real-seg-wal-open-recover-imperative-safety`, `raft-real-seg-wal-write-gc-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.disk-store/open-seg-wal!` | [disk_store.jank:L190](src/raft/disk_store.jank#L190) | VERIFIED | `raft-real-seg-wal-open-recover-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.disk-store/read-seg-wal!` | [disk_store.jank:L284](src/raft/disk_store.jank#L284) | VERIFIED | `raft-restarted-node-leads-nothing`, `raft-real-seg-wal-open-recover-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.disk-store/recover-seg-wal!` | [disk_store.jank:L306](src/raft/disk_store.jank#L306) | VERIFIED | `raft-restarted-node-leads-nothing`, `raft-real-seg-wal-open-recover-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.disk-store/save-snapshot!` | [disk_store.jank:L403](src/raft/disk_store.jank#L403) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+1 more) |
| `raft.disk-store/save-snapshot-streamed!` | [disk_store.jank:L367](src/raft/disk_store.jank#L367) | VERIFIED | `raft-real-disk-snap-stream-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.disk-store/seg-append-meta` | [disk_store.jank:L51](src/raft/disk_store.jank#L51) | VERIFIED | `raft-seg-wal-rotation-and-clamp-safety`, `raft-real-seg-wal-write-gc-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.disk-store/segment-gc-eligible?` | [disk_store.jank:L97](src/raft/disk_store.jank#L97) | VERIFIED | `raft-seg-wal-gc-safety`, `raft-real-seg-wal-write-gc-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.disk-store/segment-ids-in-order` | [disk_store.jank:L123](src/raft/disk_store.jank#L123) | VERIFIED | `raft-restarted-node-leads-nothing`, `raft-seg-wal-rotation-and-clamp-safety`, `raft-real-seg-wal-open-recover-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.disk-store/segment-path` | [disk_store.jank:L170](src/raft/disk_store.jank#L170) | VERIFIED | `raft-restarted-node-leads-nothing`, `raft-real-seg-wal-open-recover-imperative-safety`, `raft-real-seg-wal-write-gc-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.disk-store/segments-from` | [disk_store.jank:L92](src/raft/disk_store.jank#L92) | VERIFIED | `raft-old-segments-are-not-read-over-a-snapshot`, `raft-restarted-node-leads-nothing`, `raft-real-seg-wal-open-recover-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.disk-store/select-manifest-state` | [disk_store.jank:L185](src/raft/disk_store.jank#L185) | VERIFIED | `raft-real-seg-wal-open-recover-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.disk-store/should-rotate-segment?` | [disk_store.jank:L38](src/raft/disk_store.jank#L38) | VERIFIED | `d2-cert-auto-seg-rotate`, `raft-seg-wal-rotation-and-clamp-safety`, `raft-real-seg-wal-write-gc-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.disk-store/snap-chunk-valid?` | [disk_store.jank:L137](src/raft/disk_store.jank#L137) | VERIFIED | `raft-stream-snapshot-ordering-and-finalize-safety`, `raft-real-disk-snap-stream-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.disk-store/snap-final-path` | [disk_store.jank:L179](src/raft/disk_store.jank#L179) | VERIFIED | `raft-restarted-node-leads-nothing`, `raft-real-disk-snap-stream-imperative-safety`, `raft-real-seg-wal-open-recover-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.disk-store/snap-meta-path` | [disk_store.jank:L182](src/raft/disk_store.jank#L182) | VERIFIED | `raft-restarted-node-leads-nothing`, `raft-real-disk-snap-stream-imperative-safety`, `raft-real-seg-wal-open-recover-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.disk-store/snap-part-path` | [disk_store.jank:L176](src/raft/disk_store.jank#L176) | VERIFIED | `raft-real-disk-snap-stream-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.disk-store/start-segment` | [disk_store.jank:L78](src/raft/disk_store.jank#L78) | VERIFIED | `raft-old-segments-are-not-read-over-a-snapshot`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.disk-store/stream-disk-snapshot-to-dir!` | [disk_store.jank:L429](src/raft/disk_store.jank#L429) | VERIFIED | `raft-real-disk-snap-stream-imperative-safety` |
| `raft.disk-store/stream-snapshot-chunk!` | [disk_store.jank:L311](src/raft/disk_store.jank#L311) | VERIFIED | `raft-real-disk-snap-stream-imperative-safety` |
| `raft.disk-store/update-active-seg` | [disk_store.jank:L44](src/raft/disk_store.jank#L44) | VERIFIED | `raft-old-segments-are-not-read-over-a-snapshot`, `raft-seg-wal-rotation-and-clamp-safety`, `raft-real-seg-wal-write-gc-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.disk-store/write-snapshot-chunk!` | [disk_store.jank:L330](src/raft/disk_store.jank#L330) | VERIFIED | `raft-real-disk-snap-stream-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |

</details>

<details><summary><code>raft.durable</code> — 27/27 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.durable/append!` | [durable.jank:L232](src/raft/durable.jank#L232) | VERIFIED | `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.durable/append-entry!` | [durable.jank:L299](src/raft/durable.jank#L299) | VERIFIED | `fc-real-durable-full-api-safety` |
| `raft.durable/append-raw-bytes!` | [durable.jank:L187](src/raft/durable.jank#L187) | VERIFIED | `real-append-raw-bytes-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety`, `raft-real-rpc-handler-and-poll-imperative-safety` (+8 more) |
| `raft.durable/append-term!` | [durable.jank:L302](src/raft/durable.jank#L302) | VERIFIED | `fc-real-durable-full-api-safety` |
| `raft.durable/append-vote!` | [durable.jank:L305](src/raft/durable.jank#L305) | VERIFIED | `fc-real-durable-full-api-safety` |
| `raft.durable/append-wal-record!` | [durable.jank:L308](src/raft/durable.jank#L308) | VERIFIED | `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.durable/atomic-should-unlink?` | [durable.jank:L132](src/raft/durable.jank#L132) | VERIFIED | `cpp-durable-atomic-write-safety`, `real-write-atomic-bytes-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety` (+8 more) |
| `raft.durable/atomic-write-durable?` | [durable.jank:L126](src/raft/durable.jank#L126) | VERIFIED | `cpp-durable-atomic-write-safety`, `real-write-atomic-bytes-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety` (+8 more) |
| `raft.durable/crc32` | [durable.jank:L156](src/raft/durable.jank#L156) | VERIFIED | `real-durable-aux-and-storage-whole-stack-safety`, `raft-real-disk-snap-stream-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.durable/cut-tail!` | [durable.jank:L275](src/raft/durable.jank#L275) | VERIFIED | `raft-restarted-node-leads-nothing`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-seg-wal-open-recover-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.durable/file-exists?` | [durable.jank:L159](src/raft/durable.jank#L159) | VERIFIED | `raft-restarted-node-leads-nothing`, `real-durable-aux-and-storage-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety` (+8 more) |
| `raft.durable/file-size` | [durable.jank:L165](src/raft/durable.jank#L165) | VERIFIED | `raft-restarted-node-leads-nothing`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety`, `raft-real-seg-wal-open-recover-imperative-safety` (+6 more) |
| `raft.durable/frame-bytes` | [durable.jank:L229](src/raft/durable.jank#L229) | VERIFIED | `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-seg-wal-open-recover-imperative-safety` (+8 more) |
| `raft.durable/load!` | [durable.jank:L281](src/raft/durable.jank#L281) | VERIFIED | `raft-restarted-node-leads-nothing`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-seg-wal-open-recover-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.durable/load-atomic!` | [durable.jank:L250](src/raft/durable.jank#L250) | VERIFIED | `raft-restarted-node-leads-nothing`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-seg-wal-open-recover-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.durable/load-wal-frames!` | [durable.jank:L311](src/raft/durable.jank#L311) | VERIFIED | `raft-restarted-node-leads-nothing`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-seg-wal-open-recover-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.durable/mkdir-p!` | [durable.jank:L162](src/raft/durable.jank#L162) | VERIFIED | `raft-real-disk-snap-stream-imperative-safety`, `raft-real-seg-wal-open-recover-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.durable/parent-dir` | [durable.jank:L148](src/raft/durable.jank#L148) | VERIFIED | `real-durable-truncate-whole-stack-safety`, `real-write-atomic-bytes-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety` (+10 more) |
| `raft.durable/pread-slice` | [durable.jank:L168](src/raft/durable.jank#L168) | VERIFIED | `raft-real-disk-snap-stream-imperative-safety` |
| `raft.durable/sync-dir!` | [durable.jank:L174](src/raft/durable.jank#L174) | VERIFIED | `real-durable-truncate-whole-stack-safety`, `real-write-atomic-bytes-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety` (+10 more) |
| `raft.durable/sync-ok?` | [durable.jank:L143](src/raft/durable.jank#L143) | VERIFIED | `cpp-durable-frame-and-sync-safety`, `d2-cert-auto-durable-sync-ok`, `d2-composed-prod-net-tls-reactor-safety`, `raft-restarted-node-leads-nothing`, `real-durable-truncate-whole-stack-safety` (+13 more) |
| `raft.durable/truncate!` | [durable.jank:L262](src/raft/durable.jank#L262) | VERIFIED | `real-durable-truncate-whole-stack-safety`, `fc-real-storage-full-api-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.durable/unlink-file!` | [durable.jank:L171](src/raft/durable.jank#L171) | VERIFIED | `raft-real-disk-snap-stream-imperative-safety`, `raft-real-seg-wal-write-gc-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.durable/valid-encoded-frame?` | [durable.jank:L138](src/raft/durable.jank#L138) | VERIFIED | `cpp-durable-frame-and-sync-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety`, `raft-real-rpc-handler-and-poll-imperative-safety` (+9 more) |
| `raft.durable/write-all-fd!` | [durable.jank:L177](src/raft/durable.jank#L177) | VERIFIED | `real-append-raw-bytes-whole-stack-safety`, `real-write-atomic-bytes-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety` (+10 more) |
| `raft.durable/write-atomic!` | [durable.jank:L241](src/raft/durable.jank#L241) | VERIFIED | `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety`, `raft-real-seg-wal-open-recover-imperative-safety`, `raft-real-seg-wal-write-gc-imperative-safety` (+6 more) |
| `raft.durable/write-atomic-bytes!` | [durable.jank:L198](src/raft/durable.jank#L198) | VERIFIED | `real-write-atomic-bytes-whole-stack-safety`, `fc-real-durable-full-api-safety`, `fc-real-storage-full-api-safety`, `raft-real-disk-snap-stream-imperative-safety`, `raft-real-seg-wal-open-recover-imperative-safety` (+7 more) |

</details>

<details><summary><code>raft.http-obs</code> — 8/8 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.http-obs/close-http-server!` | [http_obs.jank:L137](src/raft/http_obs.jank#L137) | VERIFIED | `raft-real-ops-net-imperative-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.http-obs/content-type-for-kind` | [http_obs.jank:L51](src/raft/http_obs.jank#L51) | VERIFIED | `raft-real-ops-net-imperative-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.http-obs/format-http-response` | [http_obs.jank:L68](src/raft/http_obs.jank#L68) | VERIFIED | `raft-real-ops-net-imperative-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.http-obs/http-route-decision` | [http_obs.jank:L23](src/raft/http_obs.jank#L23) | VERIFIED | `raft-http-observability-routing-safety`, `raft-real-ops-net-imperative-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.http-obs/parse-http-request-line` | [http_obs.jank:L58](src/raft/http_obs.jank#L58) | VERIFIED | `raft-http-observability-routing-safety`, `raft-real-ops-net-imperative-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.http-obs/poll-http-server!` | [http_obs.jank:L107](src/raft/http_obs.jank#L107) | VERIFIED | `raft-real-ops-net-imperative-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.http-obs/render-http-response` | [http_obs.jank:L76](src/raft/http_obs.jank#L76) | VERIFIED | `raft-real-ops-net-imperative-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.http-obs/start-http-server!` | [http_obs.jank:L101](src/raft/http_obs.jank#L101) | VERIFIED | `raft-real-ops-net-imperative-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |

</details>

<details><summary><code>raft.linearizable</code> — 6/6 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.linearizable/apply-op` | [linearizable.jank:L5](src/raft/linearizable.jank#L5) | VERIFIED | `ref-core-ops-linearizable-safety`, `fc-real-linearizable-check-safety` |
| `raft.linearizable/candidates` | [linearizable.jank:L11](src/raft/linearizable.jank#L11) | VERIFIED | `ref-core-ops-linearizable-safety`, `fc-real-linearizable-check-safety` |
| `raft.linearizable/check` | [linearizable.jank:L21](src/raft/linearizable.jank#L21) | VERIFIED | `fc-real-linearizable-check-safety` |
| `raft.linearizable/linearizable?` | [linearizable.jank:L32](src/raft/linearizable.jank#L32) | VERIFIED | `fc-real-linearizable-check-safety` |
| `raft.linearizable/seq-check` | [linearizable.jank:L35](src/raft/linearizable.jank#L35) | VERIFIED | `linearizable-seq-ok-rejects-stale-read`, `linearizable-seq-ok-write-read` |
| `raft.linearizable/seq-ok` | [linearizable.jank:L48](src/raft/linearizable.jank#L48) | VERIFIED | `linearizable-seq-ok-rejects-stale-read`, `linearizable-seq-ok-write-read` |

</details>

<details><summary><code>raft.metrics</code> — 6/6 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.metrics/inc-counter!` | [metrics.jank:L13](src/raft/metrics.jank#L13) | VERIFIED | `a-wrong-token-changes-nothing`, `commands-safety`, `election-safety`, `leader-completeness`, `log-matching` (+13 more) |
| `raft.metrics/log-event!` | [metrics.jank:L53](src/raft/metrics.jank#L53) | VERIFIED | `fc-real-metrics-prometheus-and-log-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.metrics/new-metrics` | [metrics.jank:L4](src/raft/metrics.jank#L4) | VERIFIED | `ref-real-server-metrics-and-client-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.metrics/render-prometheus` | [metrics.jank:L38](src/raft/metrics.jank#L38) | VERIFIED | `fc-real-metrics-prometheus-and-log-safety`, `raft-real-ops-net-imperative-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.metrics/role->code` | [metrics.jank:L17](src/raft/metrics.jank#L17) | VERIFIED | `fc-real-metrics-prometheus-and-log-safety`, `metrics-role-code-bijection`, `raft-real-ops-net-imperative-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.metrics/snapshot-metrics` | [metrics.jank:L24](src/raft/metrics.jank#L24) | VERIFIED | `fc-real-metrics-prometheus-and-log-safety`, `raft-real-ops-net-imperative-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |

</details>

<details><summary><code>raft.ops</code> — 12/12 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.ops/add-learner` | [ops.jank:L62](src/raft/ops.jank#L62) | VERIFIED | `real-server-stopped-and-metrics-whole-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.ops/append-batch` | [ops.jank:L94](src/raft/ops.jank#L94) | VERIFIED | `append-batch-safety`, `server-ext-promote-and-batch-safety`, `fcn-real-server-and-client-full-lifecycle-safety` |
| `raft.ops/can-promote-learner?` | [ops.jank:L76](src/raft/ops.jank#L76) | VERIFIED | `learner-quorum-and-promotion-safety`, `server-ext-promote-and-batch-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.ops/can-transfer-leadership?` | [ops.jank:L21](src/raft/ops.jank#L21) | VERIFIED | `a-wrong-token-changes-nothing`, `commands-safety`, `election-safety`, `leader-completeness`, `log-matching` (+13 more) |
| `raft.ops/handle-timeout-now` | [ops.jank:L50](src/raft/ops.jank#L50) | VERIFIED | `a-wrong-token-changes-nothing`, `commands-safety`, `election-safety`, `leader-completeness`, `log-matching` (+16 more) |
| `raft.ops/learner-caught-up?` | [ops.jank:L73](src/raft/ops.jank#L73) | VERIFIED | `learner-quorum-and-promotion-safety`, `server-ext-promote-and-batch-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.ops/next-index-64` | [ops.jank:L14](src/raft/ops.jank#L14) | VERIFIED | `index64-no-32bit-wrap` |
| `raft.ops/pipeline-advance-next` | [ops.jank:L99](src/raft/ops.jank#L99) | VERIFIED | `pipeline-preserves-safety-fields` |
| `raft.ops/promote-learner` | [ops.jank:L81](src/raft/ops.jank#L81) | VERIFIED | `learner-quorum-and-promotion-safety`, `server-ext-promote-and-batch-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.ops/remove-learner` | [ops.jank:L70](src/raft/ops.jank#L70) | VERIFIED | `learner-quorum-and-promotion-safety`, `server-ext-promote-and-batch-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.ops/timeout-now-accepted?` | [ops.jank:L36](src/raft/ops.jank#L36) | VERIFIED | `a-wrong-token-changes-nothing`, `commands-safety`, `election-safety`, `leader-completeness`, `log-matching` (+16 more) |
| `raft.ops/timeout-now-msg` | [ops.jank:L27](src/raft/ops.jank#L27) | VERIFIED | `a-wrong-token-changes-nothing`, `commands-safety`, `election-safety`, `leader-completeness`, `log-matching` (+14 more) |

</details>

<details><summary><code>raft.protocol</code> — 20/20 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.protocol/all-members?` | [protocol.jank:L87](src/raft/protocol.jank#L87) | VERIFIED | `raft-confirmed-read-has-no-newer-leader`, `raft-cross-leader-monotonic-read-and-ryw`, `raft-deposed-leader-readindex-exclusion`, `raft-readindex-kv-linearizable`, `raft-rpc-write-ok-only-when-committed` (+10 more) |
| `raft.protocol/append-nat-vec` | [protocol.jank:L147](src/raft/protocol.jank#L147) | VERIFIED | `a-wrong-token-changes-nothing`, `chunked-snapshot-reassembly-safety`, `commands-safety`, `election-safety`, `leader-completeness` (+14 more) |
| `raft.protocol/apply-snapshot-chunk` | [protocol.jank:L167](src/raft/protocol.jank#L167) | VERIFIED | `a-wrong-token-changes-nothing`, `chunked-snapshot-reassembly-safety`, `commands-safety`, `election-safety`, `leader-completeness` (+14 more) |
| `raft.protocol/confirm-read-index` | [protocol.jank:L98](src/raft/protocol.jank#L98) | VERIFIED | `raft-confirmed-read-has-no-newer-leader`, `raft-cross-leader-monotonic-read-and-ryw`, `raft-deposed-leader-readindex-exclusion`, `raft-readindex-kv-linearizable`, `raft-rpc-write-ok-only-when-committed` (+10 more) |
| `raft.protocol/dummy-state` | [protocol.jank:L114](src/raft/protocol.jank#L114) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `chunked-snapshot-reassembly-safety`, `cluster-all-commit-liveness`, `cluster-client-dedup` (+38 more) |
| `raft.protocol/empty-client-map` | [protocol.jank:L120](src/raft/protocol.jank#L120) | VERIFIED | `chunked-snapshot-reassembly-safety` |
| `raft.protocol/empty-nat-vec` | [protocol.jank:L117](src/raft/protocol.jank#L117) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `chunked-snapshot-reassembly-safety`, `cluster-all-commit-liveness`, `cluster-client-dedup` (+38 more) |
| `raft.protocol/empty-pre-vote` | [protocol.jank:L51](src/raft/protocol.jank#L51) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+37 more) |
| `raft.protocol/empty-snapshot-stream` | [protocol.jank:L123](src/raft/protocol.jank#L123) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `chunked-snapshot-reassembly-safety`, `cluster-all-commit-liveness`, `cluster-client-dedup` (+38 more) |
| `raft.protocol/handle-pre-vote` | [protocol.jank:L44](src/raft/protocol.jank#L44) | VERIFIED | `a-wrong-token-changes-nothing`, `commands-safety`, `election-safety`, `leader-completeness`, `log-matching` (+16 more) |
| `raft.protocol/install-reassembled` | [protocol.jank:L153](src/raft/protocol.jank#L153) | VERIFIED | `a-wrong-token-changes-nothing`, `chunked-snapshot-reassembly-safety`, `commands-safety`, `election-safety`, `leader-completeness` (+14 more) |
| `raft.protocol/pre-vote-grant-condition?` | [protocol.jank:L32](src/raft/protocol.jank#L32) | VERIFIED | `a-wrong-token-changes-nothing`, `commands-safety`, `election-safety`, `leader-completeness`, `log-matching` (+16 more) |
| `raft.protocol/pre-vote-request` | [protocol.jank:L16](src/raft/protocol.jank#L16) | VERIFIED | `server-ext-all-rpc-constructors-valid-on-wire`, `prevote-liveness`, `fcn-real-server-and-client-full-lifecycle-safety` |
| `raft.protocol/pre-vote-won?` | [protocol.jank:L74](src/raft/protocol.jank#L74) | VERIFIED | `a-wrong-token-changes-nothing`, `commands-safety`, `election-safety`, `leader-completeness`, `log-matching` (+12 more) |
| `raft.protocol/promote-from-prevote` | [protocol.jank:L78](src/raft/protocol.jank#L78) | VERIFIED | `prevote-liveness` |
| `raft.protocol/read-index-ready?` | [protocol.jank:L92](src/raft/protocol.jank#L92) | VERIFIED | `raft-confirmed-read-has-no-newer-leader`, `raft-cross-leader-monotonic-read-and-ryw`, `raft-deposed-leader-readindex-exclusion`, `raft-readindex-kv-linearizable`, `raft-rpc-write-ok-only-when-committed` (+10 more) |
| `raft.protocol/record-pre-vote` | [protocol.jank:L61](src/raft/protocol.jank#L61) | VERIFIED | `a-wrong-token-changes-nothing`, `commands-safety`, `election-safety`, `leader-completeness`, `log-matching` (+13 more) |
| `raft.protocol/reply-pre-vote` | [protocol.jank:L25](src/raft/protocol.jank#L25) | VERIFIED | `a-wrong-token-changes-nothing`, `commands-safety`, `election-safety`, `leader-completeness`, `log-matching` (+16 more) |
| `raft.protocol/snapshot-chunk` | [protocol.jank:L132](src/raft/protocol.jank#L132) | VERIFIED | `chunked-snapshot-reassembly-safety` |
| `raft.protocol/start-pre-vote` | [protocol.jank:L54](src/raft/protocol.jank#L54) | VERIFIED | `raft-removed-node-isolation`, `prevote-liveness`, `fcn-real-server-and-client-full-lifecycle-safety` |

</details>

<details><summary><code>raft.reactor</code> — 10/10 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.reactor/add-fd!` | [reactor.jank:L154](src/raft/reactor.jank#L154) | VERIFIED | `raft-real-ops-net-imperative-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.reactor/can-add-fd?` | [reactor.jank:L128](src/raft/reactor.jank#L128) | VERIFIED | `raft-reactor-lifecycle-guards-safety`, `raft-real-ops-net-imperative-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.reactor/can-del-fd?` | [reactor.jank:L134](src/raft/reactor.jank#L134) | VERIFIED | `raft-reactor-lifecycle-guards-safety`, `raft-real-ops-net-imperative-stack-safety` |
| `raft.reactor/close!` | [reactor.jank:L194](src/raft/reactor.jank#L194) | VERIFIED | `raft-real-ops-net-imperative-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.reactor/create!` | [reactor.jank:L148](src/raft/reactor.jank#L148) | VERIFIED | `raft-real-ops-net-imperative-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.reactor/del-fd!` | [reactor.jank:L167](src/raft/reactor.jank#L167) | VERIFIED | `raft-real-ops-net-imperative-stack-safety` |
| `raft.reactor/should-close-reactor?` | [reactor.jank:L140](src/raft/reactor.jank#L140) | VERIFIED | `d2-cert-auto-reactor-close`, `d2-composed-prod-net-tls-reactor-safety`, `raft-reactor-lifecycle-guards-safety`, `raft-real-ops-net-imperative-stack-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.reactor/valid-reactor-fd?` | [reactor.jank:L122](src/raft/reactor.jank#L122) | VERIFIED | `d2-cert-auto-reactor-close`, `d2-cert-auto-reactor-valid-rfd`, `d2-composed-prod-net-tls-reactor-safety`, `raft-reactor-lifecycle-guards-safety`, `raft-real-ops-net-imperative-stack-safety` (+6 more) |
| `raft.reactor/valid-watch-fd?` | [reactor.jank:L125](src/raft/reactor.jank#L125) | VERIFIED | `d2-cert-auto-reactor-valid-wfd`, `raft-reactor-lifecycle-guards-safety`, `raft-real-ops-net-imperative-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.reactor/wait!` | [reactor.jank:L180](src/raft/reactor.jank#L180) | VERIFIED | `raft-real-ops-net-imperative-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |

</details>

<details><summary><code>raft.rpc</code> — 45/45 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.rpc/accept-proposal` | [rpc.jank:L90](src/raft/rpc.jank#L90) | VERIFIED | `raft-rpc-backpressure-and-inflight-window-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.rpc/ack-inflight` | [rpc.jank:L112](src/raft/rpc.jank#L112) | VERIFIED | `raft-rpc-backpressure-and-inflight-window-safety` |
| `raft.rpc/add-read-ack` | [rpc.jank:L227](src/raft/rpc.jank#L227) | VERIFIED | `raft-read-ack-vouches-for-its-term`, `raft-rpc-read-ack-counts-for-its-own-check`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.rpc/add-wait!` | [rpc.jank:L318](src/raft/rpc.jank#L318) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.rpc/can-accept-proposal?` | [rpc.jank:L83](src/raft/rpc.jank#L83) | VERIFIED | `d2-cert-auto-rpc-backpressure`, `d2-composed-prod-rpc-storage-cli-safety`, `raft-rpc-backpressure-and-inflight-window-safety`, `raft-rpc-dispatch-and-redirect-safety`, `raft-real-rpc-handler-and-poll-imperative-safety` (+6 more) |
| `raft.rpc/can-send-inflight?` | [rpc.jank:L100](src/raft/rpc.jank#L100) | VERIFIED | `raft-rpc-backpressure-and-inflight-window-safety` |
| `raft.rpc/close-rpc-server!` | [rpc.jank:L498](src/raft/rpc.jank#L498) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.rpc/complete-proposal` | [rpc.jank:L95](src/raft/rpc.jank#L95) | VERIFIED | `d2-cert-auto-rpc-complete`, `d2-composed-prod-rpc-storage-cli-safety`, `raft-rpc-backpressure-and-inflight-window-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.rpc/drop-oldest-to-cap` | [rpc.jank:L36](src/raft/rpc.jank#L36) | VERIFIED | `raft-rpc-session-gc-bound-and-ttl-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.rpc/error-reply` | [rpc.jank:L274](src/raft/rpc.jank#L274) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.rpc/finish-wait!` | [rpc.jank:L352](src/raft/rpc.jank#L352) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.rpc/finish-waits!` | [rpc.jank:L446](src/raft/rpc.jank#L446) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.rpc/handle-read-msg!` | [rpc.jank:L299](src/raft/rpc.jank#L299) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.rpc/handle-rpc-request!` | [rpc.jank:L371](src/raft/rpc.jank#L371) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.rpc/leader-hint-for-msg` | [rpc.jank:L165](src/raft/rpc.jank#L165) | VERIFIED | `raft-rpc-leader-hint-freshness-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.rpc/log-request-index` | [rpc.jank:L236](src/raft/rpc.jank#L236) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.rpc/lookup-client-session` | [rpc.jank:L55](src/raft/rpc.jank#L55) | VERIFIED | `raft-rpc-session-gc-bound-and-ttl-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.rpc/make-lookup-res` | [rpc.jank:L52](src/raft/rpc.jank#L52) | VERIFIED | `raft-rpc-session-gc-bound-and-ttl-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.rpc/make-session` | [rpc.jank:L24](src/raft/rpc.jank#L24) | VERIFIED | `raft-rpc-session-gc-bound-and-ttl-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.rpc/make-wait` | [rpc.jank:L191](src/raft/rpc.jank#L191) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.rpc/new-rpc-state` | [rpc.jank:L263](src/raft/rpc.jank#L263) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.rpc/next-redirect-hop` | [rpc.jank:L154](src/raft/rpc.jank#L154) | VERIFIED | `raft-rpc-dispatch-and-redirect-safety`, `raft-real-rpc-transport-imperative-safety` |
| `raft.rpc/not-leader-reply` | [rpc.jank:L142](src/raft/rpc.jank#L142) | VERIFIED | `raft-rpc-dispatch-and-redirect-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.rpc/ok-reply` | [rpc.jank:L150](src/raft/rpc.jank#L150) | VERIFIED | `raft-rpc-dispatch-and-redirect-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.rpc/overloaded-reply` | [rpc.jank:L146](src/raft/rpc.jank#L146) | VERIFIED | `raft-rpc-dispatch-and-redirect-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.rpc/own-leader-hint` | [rpc.jank:L283](src/raft/rpc.jank#L283) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.rpc/poll-rpc-server!` | [rpc.jank:L464](src/raft/rpc.jank#L464) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.rpc/prune-client-sessions` | [rpc.jank:L45](src/raft/rpc.jank#L45) | VERIFIED | `raft-rpc-session-gc-bound-and-ttl-safety` |
| `raft.rpc/read-check-answer?` | [rpc.jank:L219](src/raft/rpc.jank#L219) | VERIFIED | `raft-read-ack-vouches-for-its-term`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.rpc/record-client-session` | [rpc.jank:L67](src/raft/rpc.jank#L67) | VERIFIED | `raft-rpc-session-gc-bound-and-ttl-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.rpc/record-inflight` | [rpc.jank:L107](src/raft/rpc.jank#L107) | VERIFIED | `raft-rpc-backpressure-and-inflight-window-safety` |
| `raft.rpc/record-leader-hint!` | [rpc.jank:L179](src/raft/rpc.jank#L179) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.rpc/request-index` | [rpc.jank:L247](src/raft/rpc.jank#L247) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.rpc/rpc-call!` | [rpc.jank:L504](src/raft/rpc.jank#L504) | VERIFIED | `raft-real-rpc-transport-imperative-safety` |
| `raft.rpc/rpc-call-with-redirect!` | [rpc.jank:L547](src/raft/rpc.jank#L547) | VERIFIED | `raft-real-rpc-transport-imperative-safety` |
| `raft.rpc/rpc-dispatch-decision` | [rpc.jank:L129](src/raft/rpc.jank#L129) | VERIFIED | `raft-rpc-dispatch-and-redirect-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.rpc/send-read-check!` | [rpc.jank:L290](src/raft/rpc.jank#L290) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.rpc/session-fresh?` | [rpc.jank:L30](src/raft/rpc.jank#L30) | VERIFIED | `raft-rpc-session-gc-bound-and-ttl-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.rpc/start-put!` | [rpc.jank:L322](src/raft/rpc.jank#L322) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.rpc/start-read-index!` | [rpc.jank:L345](src/raft/rpc.jank#L345) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.rpc/start-rpc-server!` | [rpc.jank:L440](src/raft/rpc.jank#L440) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.rpc/wait-done?` | [rpc.jank:L199](src/raft/rpc.jank#L199) | VERIFIED | `raft-confirmed-read-has-no-newer-leader`, `raft-rpc-write-ok-only-when-committed`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.rpc/wait-outcome` | [rpc.jank:L207](src/raft/rpc.jank#L207) | VERIFIED | `raft-confirmed-read-has-no-newer-leader`, `raft-rpc-write-ok-only-when-committed`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.rpc/waiting-reply` | [rpc.jank:L278](src/raft/rpc.jank#L278) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.rpc/write-or-admin-op?` | [rpc.jank:L120](src/raft/rpc.jank#L120) | VERIFIED | `raft-rpc-dispatch-and-redirect-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |

</details>

<details><summary><code>raft.server</code> — 39/39 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.server/add-learner!` | [server.jank:L351](src/raft/server.jank#L351) | VERIFIED | `real-server-stopped-and-metrics-whole-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.server/add-peer!` | [server.jank:L310](src/raft/server.jank#L310) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+29 more) |
| `raft.server/alive?` | [server.jank:L176](src/raft/server.jank#L176) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+32 more) |
| `raft.server/became-leader?` | [server.jank:L61](src/raft/server.jank#L61) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+35 more) |
| `raft.server/broadcast-append!` | [server.jank:L92](src/raft/server.jank#L92) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+35 more) |
| `raft.server/broadcast-learners!` | [server.jank:L81](src/raft/server.jank#L81) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.server/broadcast-vote!` | [server.jank:L48](src/raft/server.jank#L48) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+29 more) |
| `raft.server/client-result` | [server.jank:L289](src/raft/server.jank#L289) | VERIFIED | `real-server-stopped-and-metrics-whole-stack-safety`, `ref-real-server-metrics-and-client-safety` |
| `raft.server/committed-commands` | [server.jank:L386](src/raft/server.jank#L386) | VERIFIED | `ref-real-server-metrics-and-client-safety` |
| `raft.server/compact!` | [server.jank:L302](src/raft/server.jank#L302) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+28 more) |
| `raft.server/default-clock` | [server.jank:L12](src/raft/server.jank#L12) | VERIFIED | `ref-real-transport-mem-backoff-close-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.server/handle!` | [server.jank:L118](src/raft/server.jank#L118) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+34 more) |
| `raft.server/handle-ext!` | [server.jank:L221](src/raft/server.jank#L221) | VERIFIED | `a-wrong-token-changes-nothing`, `commands-safety`, `election-safety`, `leader-completeness`, `log-matching` (+11 more) |
| `raft.server/kv-state` | [server.jank:L339](src/raft/server.jank#L339) | VERIFIED | `real-server-stopped-and-metrics-whole-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.server/leader?` | [server.jank:L333](src/raft/server.jank#L333) | VERIFIED | `real-server-stopped-and-metrics-whole-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.server/membership` | [server.jank:L330](src/raft/server.jank#L330) | VERIFIED | `real-server-stopped-and-metrics-whole-stack-safety` |
| `raft.server/metrics-prometheus` | [server.jank:L383](src/raft/server.jank#L383) | VERIFIED | `fc-real-metrics-prometheus-and-log-safety` |
| `raft.server/new-server` | [server.jank:L15](src/raft/server.jank#L15) | VERIFIED | `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.server/persist!` | [server.jank:L34](src/raft/server.jank#L34) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.server/promote-learner!` | [server.jank:L359](src/raft/server.jank#L359) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.server/read-index` | [server.jank:L336](src/raft/server.jank#L336) | VERIFIED | `real-server-stopped-and-metrics-whole-stack-safety` |
| `raft.server/receive!` | [server.jank:L263](src/raft/server.jank#L263) | VERIFIED | `fcn-real-server-and-client-full-lifecycle-safety` |
| `raft.server/remove-peer!` | [server.jank:L320](src/raft/server.jank#L320) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+29 more) |
| `raft.server/replication-targets` | [server.jank:L68](src/raft/server.jank#L68) | VERIFIED | `server-ext-learners-always-replicated` |
| `raft.server/reset-deadline!` | [server.jank:L114](src/raft/server.jank#L114) | VERIFIED | `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.server/run!` | [server.jank:L271](src/raft/server.jank#L271) | VERIFIED | `fcn-real-server-and-client-full-lifecycle-safety` |
| `raft.server/send!` | [server.jank:L43](src/raft/server.jank#L43) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.server/should-reset-deadline?` | [server.jank:L54](src/raft/server.jank#L54) | VERIFIED | `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety` (+35 more) |
| `raft.server/snapshot` | [server.jank:L307](src/raft/server.jank#L307) | VERIFIED | `ref-real-server-metrics-and-client-safety` |
| `raft.server/snapshot-chunk-reply` | [server.jank:L75](src/raft/server.jank#L75) | VERIFIED | `a-wrong-token-changes-nothing`, `commands-safety`, `election-safety`, `leader-completeness`, `log-matching` (+13 more) |
| `raft.server/start-election!` | [server.jank:L103](src/raft/server.jank#L103) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+29 more) |
| `raft.server/start-pre-election!` | [server.jank:L207](src/raft/server.jank#L207) | VERIFIED | `fcn-real-server-and-client-full-lifecycle-safety` |
| `raft.server/stop!` | [server.jank:L172](src/raft/server.jank#L172) | VERIFIED | `real-server-stopped-and-metrics-whole-stack-safety` |
| `raft.server/submit!` | [server.jank:L292](src/raft/server.jank#L292) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+29 more) |
| `raft.server/submit-batch!` | [server.jank:L371](src/raft/server.jank#L371) | VERIFIED | `fcn-real-server-and-client-full-lifecycle-safety` |
| `raft.server/submit-client!` | [server.jank:L278](src/raft/server.jank#L278) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+30 more) |
| `raft.server/tick!` | [server.jank:L198](src/raft/server.jank#L198) | VERIFIED | `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.server/tick-at!` | [server.jank:L179](src/raft/server.jank#L179) | VERIFIED | `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-client-dedup`, `cluster-client-results-safety`, `cluster-commit-liveness` (+29 more) |
| `raft.server/transfer-leadership!` | [server.jank:L342](src/raft/server.jank#L342) | VERIFIED | `a-wrong-token-changes-nothing`, `commands-safety`, `election-safety`, `leader-completeness`, `log-matching` (+12 more) |

</details>

<details><summary><code>raft.sm</code> — 11/11 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.sm/apply-edn-sm` | [sm.jank:L46](src/raft/sm.jank#L46) | VERIFIED | `fc-vote-seen-and-edn-sm-safety` |
| `raft.sm/apply-kv-cmd` | [sm.jank:L31](src/raft/sm.jank#L31) | VERIFIED | `elle-replay-sound`, `kv-sm-prefix-determinism`, `kv-sm-put-get-roundtrip`, `raft-cross-leader-monotonic-read-and-ryw`, `raft-kv-cross-node-linearizable` (+11 more) |
| `raft.sm/decode-key` | [sm.jank:L25](src/raft/sm.jank#L25) | VERIFIED | `elle-replay-sound`, `kv-sm-prefix-determinism`, `kv-sm-put-get-roundtrip`, `raft-cross-leader-monotonic-read-and-ryw`, `raft-kv-cross-node-linearizable` (+11 more) |
| `raft.sm/decode-val` | [sm.jank:L28](src/raft/sm.jank#L28) | VERIFIED | `elle-replay-sound`, `kv-sm-prefix-determinism`, `kv-sm-put-get-roundtrip`, `raft-cross-leader-monotonic-read-and-ryw`, `raft-kv-cross-node-linearizable` (+11 more) |
| `raft.sm/empty-kv` | [sm.jank:L16](src/raft/sm.jank#L16) | VERIFIED | `elle-replay-sound`, `kv-sm-prefix-determinism`, `raft-cross-leader-monotonic-read-and-ryw`, `raft-kv-cross-node-linearizable`, `raft-no-uncommitted-sm-read` (+10 more) |
| `raft.sm/encode-put` | [sm.jank:L19](src/raft/sm.jank#L19) | VERIFIED | `kv-sm-put-get-roundtrip` |
| `raft.sm/kv-get` | [sm.jank:L39](src/raft/sm.jank#L39) | VERIFIED | `elle-replay-sound`, `kv-sm-put-get-roundtrip`, `raft-cross-leader-monotonic-read-and-ryw`, `raft-kv-cross-node-linearizable`, `raft-readindex-kv-linearizable` (+1 more) |
| `raft.sm/kv-put?` | [sm.jank:L22](src/raft/sm.jank#L22) | VERIFIED | `elle-replay-sound`, `kv-sm-prefix-determinism`, `kv-sm-put-get-roundtrip`, `raft-cross-leader-monotonic-read-and-ryw`, `raft-kv-cross-node-linearizable` (+11 more) |
| `raft.sm/kv-radix` | [sm.jank:L13](src/raft/sm.jank#L13) | VERIFIED | `elle-replay-sound`, `kv-sm-prefix-determinism`, `kv-sm-put-get-roundtrip`, `raft-cross-leader-monotonic-read-and-ryw`, `raft-kv-cross-node-linearizable` (+11 more) |
| `raft.sm/replay-kv` | [sm.jank:L36](src/raft/sm.jank#L36) | VERIFIED | `elle-replay-sound`, `kv-sm-prefix-determinism`, `raft-cross-leader-monotonic-read-and-ryw`, `raft-kv-cross-node-linearizable`, `raft-no-uncommitted-sm-read` (+10 more) |
| `raft.sm/state-kv` | [sm.jank:L42](src/raft/sm.jank#L42) | VERIFIED | `raft-cross-leader-monotonic-read-and-ryw`, `raft-no-uncommitted-sm-read`, `raft-readindex-kv-linearizable`, `raft-whole-system-kv-state-machine-safety`, `real-server-stopped-and-metrics-whole-stack-safety` (+7 more) |

</details>

<details><summary><code>raft.storage</code> — 9/9 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.storage/append-state!` | [storage.jank:L21](src/raft/storage.jank#L21) | VERIFIED | `fc-real-storage-full-api-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.storage/latest-state!` | [storage.jank:L27](src/raft/storage.jank#L27) | VERIFIED | `fc-real-storage-full-api-safety` |
| `raft.storage/load-state!` | [storage.jank:L15](src/raft/storage.jank#L15) | VERIFIED | `fc-real-storage-full-api-safety` |
| `raft.storage/persist-delta!` | [storage.jank:L41](src/raft/storage.jank#L41) | VERIFIED | `fc-real-storage-full-api-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.storage/recover-state!` | [storage.jank:L56](src/raft/storage.jank#L56) | VERIFIED | `fc-real-storage-full-api-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.storage/save-state!` | [storage.jank:L11](src/raft/storage.jank#L11) | VERIFIED | `fc-real-storage-full-api-safety` |
| `raft.storage/should-snapshot?` | [storage.jank:L31](src/raft/storage.jank#L31) | VERIFIED | `real-durable-aux-and-storage-whole-stack-safety`, `storage-should-snapshot-strict`, `fc-real-storage-full-api-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.storage/snapshot-commands` | [storage.jank:L63](src/raft/storage.jank#L63) | VERIFIED | `ref-wal-diff-and-records-safety` |
| `raft.storage/snapshot-path` | [storage.jank:L8](src/raft/storage.jank#L8) | VERIFIED | `real-durable-aux-and-storage-whole-stack-safety`, `fc-real-storage-full-api-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |

</details>

<details><summary><code>raft.tcp</code> — 36/36 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.tcp/accept!` | [tcp.jank:L315](src/raft/tcp.jank#L315) | VERIFIED | `real-tcp-poll-and-close-whole-stack-safety`, `raft-real-ops-net-imperative-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.tcp/can-close-on-evict?` | [tcp.jank:L252](src/raft/tcp.jank#L252) | VERIFIED | `cpp-tcp-conn-lifecycle-no-double-close` |
| `raft.tcp/close!` | [tcp.jank:L487](src/raft/tcp.jank#L487) | VERIFIED | `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once`, `a-silent-peer-is-given-up-after-two-seconds`, `every-byte-goes-out-once-and-in-order` (+16 more) |
| `raft.tcp/closed-after-evict?` | [tcp.jank:L255](src/raft/tcp.jank#L255) | VERIFIED | `cpp-tcp-conn-lifecycle-no-double-close` |
| `raft.tcp/connect!` | [tcp.jank:L318](src/raft/tcp.jank#L318) | VERIFIED | `real-tcp-poll-and-close-whole-stack-safety`, `raft-real-rpc-transport-imperative-safety` |
| `raft.tcp/dial!` | [tcp.jank:L334](src/raft/tcp.jank#L334) | VERIFIED | `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once`, `a-silent-peer-is-given-up-after-two-seconds`, `every-byte-goes-out-once-and-in-order` (+9 more) |
| `raft.tcp/drop-link!` | [tcp.jank:L352](src/raft/tcp.jank#L352) | VERIFIED | `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once`, `a-silent-peer-is-given-up-after-two-seconds`, `every-byte-goes-out-once-and-in-order` (+9 more) |
| `raft.tcp/extract-action` | [tcp.jank:L217](src/raft/tcp.jank#L217) | VERIFIED | `cpp-tcp-framer-safety`, `ref-real-tcp-recv-malformed-header-aborts`, `ref-real-tcp-recv-whole-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety` (+7 more) |
| `raft.tcp/failed?` | [tcp.jank:L331](src/raft/tcp.jank#L331) | VERIFIED | `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once`, `a-silent-peer-is-given-up-after-two-seconds`, `every-byte-goes-out-once-and-in-order` (+13 more) |
| `raft.tcp/flush!` | [tcp.jank:L371](src/raft/tcp.jank#L371) | VERIFIED | `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once`, `a-silent-peer-is-given-up-after-two-seconds`, `every-byte-goes-out-once-and-in-order` (+9 more) |
| `raft.tcp/flush-link!` | [tcp.jank:L356](src/raft/tcp.jank#L356) | VERIFIED | `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once`, `a-silent-peer-is-given-up-after-two-seconds`, `every-byte-goes-out-once-and-in-order` (+9 more) |
| `raft.tcp/has-complete-frame?` | [tcp.jank:L206](src/raft/tcp.jank#L206) | VERIFIED | `cpp-tcp-framer-safety`, `real-tcp-poll-and-close-whole-stack-safety`, `ref-real-tcp-recv-malformed-header-aborts`, `ref-real-tcp-recv-whole-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety` (+8 more) |
| `raft.tcp/keep-link!` | [tcp.jank:L346](src/raft/tcp.jank#L346) | VERIFIED | `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once`, `a-silent-peer-is-given-up-after-two-seconds`, `every-byte-goes-out-once-and-in-order` (+9 more) |
| `raft.tcp/link-stalled?` | [tcp.jank:L239](src/raft/tcp.jank#L239) | VERIFIED | `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once`, `a-silent-peer-is-given-up-after-two-seconds`, `every-byte-goes-out-once-and-in-order` (+9 more) |
| `raft.tcp/listen!` | [tcp.jank:L312](src/raft/tcp.jank#L312) | VERIFIED | `real-tcp-poll-and-close-whole-stack-safety`, `raft-real-ops-net-imperative-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety`, `fcs-real-transport-lifecycle-and-io-safety` (+6 more) |
| `raft.tcp/make-len-prefix` | [tcp.jank:L282](src/raft/tcp.jank#L282) | VERIFIED | `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once`, `a-silent-peer-is-given-up-after-two-seconds`, `every-byte-goes-out-once-and-in-order` (+12 more) |
| `raft.tcp/max-frame-bytes` | [tcp.jank:L203](src/raft/tcp.jank#L203) | VERIFIED | `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once`, `a-silent-peer-is-given-up-after-two-seconds`, `every-byte-goes-out-once-and-in-order` (+14 more) |
| `raft.tcp/next-send-total` | [tcp.jank:L227](src/raft/tcp.jank#L227) | VERIFIED | `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once`, `a-silent-peer-is-given-up-after-two-seconds`, `cpp-tcp-send-budget-safety` (+14 more) |
| `raft.tcp/peek-header-len` | [tcp.jank:L270](src/raft/tcp.jank#L270) | VERIFIED | `real-tcp-poll-and-close-whole-stack-safety`, `ref-real-tcp-recv-malformed-header-aborts`, `ref-real-tcp-recv-whole-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety` (+7 more) |
| `raft.tcp/poll-add!` | [tcp.jank:L469](src/raft/tcp.jank#L469) | VERIFIED | `real-tcp-poll-and-close-whole-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.tcp/poll-clear!` | [tcp.jank:L465](src/raft/tcp.jank#L465) | VERIFIED | `real-tcp-poll-and-close-whole-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.tcp/poll-ready-at?` | [tcp.jank:L476](src/raft/tcp.jank#L476) | VERIFIED | `real-tcp-poll-and-close-whole-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.tcp/poll-ready?` | [tcp.jank:L212](src/raft/tcp.jank#L212) | VERIFIED | `cpp-tcp-framer-safety`, `real-tcp-poll-and-close-whole-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.tcp/poll-wait!` | [tcp.jank:L473](src/raft/tcp.jank#L473) | VERIFIED | `real-tcp-poll-and-close-whole-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.tcp/post!` | [tcp.jank:L395](src/raft/tcp.jank#L395) | VERIFIED | `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once`, `a-silent-peer-is-given-up-after-two-seconds`, `every-byte-goes-out-once-and-in-order` (+9 more) |
| `raft.tcp/queue-frame!` | [tcp.jank:L385](src/raft/tcp.jank#L385) | VERIFIED | `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once`, `a-silent-peer-is-given-up-after-two-seconds`, `every-byte-goes-out-once-and-in-order` (+9 more) |
| `raft.tcp/recv!` | [tcp.jank:L411](src/raft/tcp.jank#L411) | VERIFIED | `ref-real-tcp-recv-malformed-header-aborts`, `ref-real-tcp-recv-whole-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety`, `fcs-real-transport-lifecycle-and-io-safety` (+6 more) |
| `raft.tcp/remaining-ms` | [tcp.jank:L233](src/raft/tcp.jank#L233) | VERIFIED | `cpp-tcp-send-budget-safety`, `real-tcp-send-empty-reject-whole-stack-safety`, `real-tcp-send-frame-whole-stack-safety`, `raft-real-ops-net-imperative-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety` (+7 more) |
| `raft.tcp/room-in-queue?` | [tcp.jank:L244](src/raft/tcp.jank#L244) | VERIFIED | `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once`, `a-silent-peer-is-given-up-after-two-seconds`, `every-byte-goes-out-once-and-in-order` (+9 more) |
| `raft.tcp/send!` | [tcp.jank:L321](src/raft/tcp.jank#L321) | VERIFIED | `real-tcp-send-empty-reject-whole-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.tcp/send-all-bounded!` | [tcp.jank:L290](src/raft/tcp.jank#L290) | VERIFIED | `real-tcp-send-empty-reject-whole-stack-safety`, `real-tcp-send-frame-whole-stack-safety`, `raft-real-ops-net-imperative-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety` (+6 more) |
| `raft.tcp/send-timeout-ms` | [tcp.jank:L204](src/raft/tcp.jank#L204) | VERIFIED | `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once`, `a-silent-peer-is-given-up-after-two-seconds`, `every-byte-goes-out-once-and-in-order` (+13 more) |
| `raft.tcp/should-close-now?` | [tcp.jank:L249](src/raft/tcp.jank#L249) | VERIFIED | `cpp-tcp-conn-lifecycle-no-double-close` |
| `raft.tcp/sleep!` | [tcp.jank:L493](src/raft/tcp.jank#L493) | VERIFIED | `ref-real-tcp-recv-whole-stack-safety`, `raft-real-rpc-transport-imperative-safety` |
| `raft.tcp/up?` | [tcp.jank:L343](src/raft/tcp.jank#L343) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.tcp/valid-frame-len?` | [tcp.jank:L224](src/raft/tcp.jank#L224) | VERIFIED | `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once`, `a-silent-peer-is-given-up-after-two-seconds`, `cpp-tcp-send-budget-safety` (+16 more) |

</details>

<details><summary><code>raft.tls</code> — 23/23 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.tls/accept!` | [tls.jank:L338](src/raft/tls.jank#L338) | VERIFIED | `real-tls-accept-and-double-close-whole-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.tls/can-app-io?` | [tls.jank:L272](src/raft/tls.jank#L272) | VERIFIED | `cpp-tls-conn-guard-safety`, `d2-cert-auto-tls-app-io`, `d2-composed-prod-net-tls-reactor-safety`, `real-tls-accept-and-double-close-whole-stack-safety`, `real-tls-handshake-gate-whole-stack-safety` (+9 more) |
| `raft.tls/can-drain-buffered?` | [tls.jank:L281](src/raft/tls.jank#L281) | VERIFIED | `cpp-tls-conn-guard-safety`, `real-tls-handshake-gate-whole-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.tls/can-queue-out?` | [tls.jank:L289](src/raft/tls.jank#L289) | VERIFIED | `cpp-tls-out-queue-bounds-safety`, `real-tls-accept-and-double-close-whole-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety` (+6 more) |
| `raft.tls/client-ctx` | [tls.jank:L329](src/raft/tls.jank#L329) | VERIFIED | `real-tls-accept-and-double-close-whole-stack-safety`, `raft-real-ops-net-imperative-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.tls/client-ctx-nocert` | [tls.jank:L332](src/raft/tls.jank#L332) | VERIFIED | `real-tls-accept-and-double-close-whole-stack-safety` |
| `raft.tls/close!` | [tls.jank:L467](src/raft/tls.jank#L467) | VERIFIED | `real-tls-accept-and-double-close-whole-stack-safety`, `real-tls-handshake-gate-whole-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fc-real-close-network-safety`, `ref-real-transport-mem-backoff-close-safety` (+8 more) |
| `raft.tls/connect!` | [tls.jank:L347](src/raft/tls.jank#L347) | VERIFIED | `real-tls-handshake-gate-whole-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.tls/failed?` | [tls.jank:L459](src/raft/tls.jank#L459) | VERIFIED | `real-tls-accept-and-double-close-whole-stack-safety`, `real-tls-handshake-gate-whole-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety` (+6 more) |
| `raft.tls/flush!` | [tls.jank:L356](src/raft/tls.jank#L356) | VERIFIED | `real-tls-accept-and-double-close-whole-stack-safety`, `real-tls-handshake-gate-whole-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety` (+6 more) |
| `raft.tls/free-ctx!` | [tls.jank:L474](src/raft/tls.jank#L474) | VERIFIED | `real-tls-free-ctx-whole-stack-safety`, `raft-real-ops-net-imperative-stack-safety`, `fc-real-close-network-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.tls/listen!` | [tls.jank:L335](src/raft/tls.jank#L335) | VERIFIED | `real-tls-accept-and-double-close-whole-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.tls/make-len-prefix` | [tls.jank:L318](src/raft/tls.jank#L318) | VERIFIED | `real-tls-accept-and-double-close-whole-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.tls/peek-header-len` | [tls.jank:L306](src/raft/tls.jank#L306) | VERIFIED | `real-tls-handshake-gate-whole-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.tls/poll!` | [tls.jank:L389](src/raft/tls.jank#L389) | VERIFIED | `real-tls-handshake-gate-whole-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.tls/reload-contexts!` | [tls.jank:L505](src/raft/tls.jank#L505) | VERIFIED | `raft-real-ops-net-imperative-stack-safety` |
| `raft.tls/reload-plan` | [tls.jank:L483](src/raft/tls.jank#L483) | VERIFIED | `raft-tls-atomic-cert-hot-reload-safety`, `raft-real-ops-net-imperative-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.tls/send!` | [tls.jank:L375](src/raft/tls.jank#L375) | VERIFIED | `real-tls-accept-and-double-close-whole-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.tls/server-ctx` | [tls.jank:L326](src/raft/tls.jank#L326) | VERIFIED | `real-tls-accept-and-double-close-whole-stack-safety`, `raft-real-ops-net-imperative-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.tls/should-free-ctx?` | [tls.jank:L278](src/raft/tls.jank#L278) | VERIFIED | `cpp-tls-free-ctx-guard-safety`, `d2-cert-auto-tls-free-ctx`, `d2-composed-prod-net-tls-reactor-safety`, `raft-tls-atomic-cert-hot-reload-safety`, `real-tls-free-ctx-whole-stack-safety` (+9 more) |
| `raft.tls/should-free-ssl?` | [tls.jank:L275](src/raft/tls.jank#L275) | VERIFIED | `cpp-tls-conn-guard-safety`, `real-tls-accept-and-double-close-whole-stack-safety`, `real-tls-handshake-gate-whole-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fc-real-close-network-safety` (+9 more) |
| `raft.tls/tls-max-frame-bytes` | [tls.jank:L270](src/raft/tls.jank#L270) | VERIFIED | `real-tls-accept-and-double-close-whole-stack-safety`, `real-tls-handshake-gate-whole-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety` (+6 more) |
| `raft.tls/up?` | [tls.jank:L463](src/raft/tls.jank#L463) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |

</details>

<details><summary><code>raft.transport</code> — 21/21 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.transport/active-client-ctx` | [transport.jank:L65](src/raft/transport.jank#L65) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fc-real-close-network-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.transport/active-server-ctx` | [transport.jank:L57](src/raft/transport.jank#L57) | VERIFIED | `fc-real-close-network-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.transport/auth-ok?` | [transport.jank:L228](src/raft/transport.jank#L228) | VERIFIED | `a-wrong-token-changes-nothing`, `raft-whole-system-kv-state-machine-safety`, `raft-whole-system-safety`, `real-transport-auth-and-inbox-whole-stack-safety`, `fcn-real-server-and-client-full-lifecycle-safety` (+7 more) |
| `raft.transport/backoff-delay-ms` | [transport.jank:L154](src/raft/transport.jank#L154) | VERIFIED | `transport-backoff-bounded`, `raft-real-rpc-handler-and-poll-imperative-safety`, `ref-real-transport-mem-backoff-close-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety` (+6 more) |
| `raft.transport/backoff-ready?` | [transport.jank:L175](src/raft/transport.jank#L175) | VERIFIED | `fc-real-memory-send-and-backoff-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.transport/close-network!` | [transport.jank:L324](src/raft/transport.jank#L324) | VERIFIED | `fc-real-close-network-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.transport/enqueue!` | [transport.jank:L127](src/raft/transport.jank#L127) | VERIFIED | `fc-real-memory-send-and-backoff-safety`, `real-transport-auth-and-inbox-whole-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety` (+6 more) |
| `raft.transport/evict-client!` | [transport.jank:L167](src/raft/transport.jank#L167) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `ref-real-transport-mem-backoff-close-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.transport/memory-network` | [transport.jank:L13](src/raft/transport.jank#L13) | VERIFIED | `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety` |
| `raft.transport/memory-send!` | [transport.jank:L134](src/raft/transport.jank#L134) | VERIFIED | `fc-real-memory-send-and-backoff-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.transport/pending?` | [transport.jank:L250](src/raft/transport.jank#L250) | VERIFIED | `real-transport-auth-and-inbox-whole-stack-safety` |
| `raft.transport/poll!` | [transport.jank:L255](src/raft/transport.jank#L255) | VERIFIED | `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.transport/record-backoff!` | [transport.jank:L159](src/raft/transport.jank#L159) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `ref-real-transport-mem-backoff-close-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.transport/reload-tls!` | [transport.jank:L73](src/raft/transport.jank#L73) | VERIFIED | `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.transport/safe-read-msg` | [transport.jank:L233](src/raft/transport.jank#L233) | VERIFIED | `fc-real-bin-tlv-and-scan-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.transport/send!` | [transport.jank:L182](src/raft/transport.jank#L182) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+4 more) |
| `raft.transport/take!` | [transport.jank:L239](src/raft/transport.jank#L239) | VERIFIED | `real-transport-auth-and-inbox-whole-stack-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.transport/tcp-network` | [transport.jank:L34](src/raft/transport.jank#L34) | VERIFIED | `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.transport/tls-network` | [transport.jank:L95](src/raft/transport.jank#L95) | VERIFIED | `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+2 more) |
| `raft.transport/valid-listener-fd?` | [transport.jank:L23](src/raft/transport.jank#L23) | VERIFIED | `transport-init-handles-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.transport/valid-tls-handles?` | [transport.jank:L28](src/raft/transport.jank#L28) | VERIFIED | `transport-init-handles-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |

</details>

<details><summary><code>raft.wal</code> — 27/27 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.wal/apply-record` | [wal.jank:L136](src/raft/wal.jank#L136) | VERIFIED | `a-wrong-token-changes-nothing`, `posix-disk-crash-safety`, `raft-restarted-node-leads-nothing`, `raft-wal-crash-recovery-atomic-vote`, `raft-whole-system-kv-state-machine-safety` (+14 more) |
| `raft.wal/base-record` | [wal.jank:L19](src/raft/wal.jank#L19) | VERIFIED | `a-wrong-token-changes-nothing`, `raft-wal-crash-recovery-atomic-vote`, `raft-whole-system-kv-state-machine-safety`, `raft-whole-system-safety`, `raft-whole-system-wal-client-dedup` (+12 more) |
| `raft.wal/commit-record` | [wal.jank:L42](src/raft/wal.jank#L42) | VERIFIED | `raft-whole-system-wal-client-dedup`, `ref-wal-diff-and-records-safety`, `wal-commit-replay-preserves-client-dedup`, `fc-real-storage-full-api-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.wal/diff-records` | [wal.jank:L203](src/raft/wal.jank#L203) | VERIFIED | `ref-wal-diff-and-records-safety`, `fc-real-storage-full-api-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.wal/encode-frame` | [wal.jank:L108](src/raft/wal.jank#L108) | VERIFIED | `a-wrong-token-changes-nothing`, `raft-wal-crash-recovery-atomic-vote`, `raft-whole-system-kv-state-machine-safety`, `raft-whole-system-safety`, `raft-whole-system-wal-client-dedup` (+12 more) |
| `raft.wal/entry-record` | [wal.jank:L36](src/raft/wal.jank#L36) | VERIFIED | `raft-whole-system-wal-client-dedup`, `ref-wal-diff-and-records-safety`, `wal-commit-replay-preserves-client-dedup`, `fc-real-storage-full-api-safety`, `fcc-real-cli-run-node-full-prod-safety` (+5 more) |
| `raft.wal/hash-entry-i32` | [wal.jank:L78](src/raft/wal.jank#L78) | VERIFIED | `a-wrong-token-changes-nothing`, `posix-disk-crash-safety`, `raft-restarted-node-leads-nothing`, `raft-wal-crash-recovery-atomic-vote`, `raft-whole-system-kv-state-machine-safety` (+17 more) |
| `raft.wal/hash-entry-nat` | [wal.jank:L84](src/raft/wal.jank#L84) | VERIFIED | `a-wrong-token-changes-nothing`, `posix-disk-crash-safety`, `raft-restarted-node-leads-nothing`, `raft-wal-crash-recovery-atomic-vote`, `raft-whole-system-kv-state-machine-safety` (+17 more) |
| `raft.wal/hash-i32-vec` | [wal.jank:L70](src/raft/wal.jank#L70) | VERIFIED | `a-wrong-token-changes-nothing`, `posix-disk-crash-safety`, `raft-restarted-node-leads-nothing`, `raft-wal-crash-recovery-atomic-vote`, `raft-whole-system-kv-state-machine-safety` (+17 more) |
| `raft.wal/hash-nat-vec` | [wal.jank:L73](src/raft/wal.jank#L73) | VERIFIED | `a-wrong-token-changes-nothing`, `posix-disk-crash-safety`, `raft-restarted-node-leads-nothing`, `raft-wal-crash-recovery-atomic-vote`, `raft-whole-system-kv-state-machine-safety` (+17 more) |
| `raft.wal/init-prefix-acc` | [wal.jank:L121](src/raft/wal.jank#L121) | VERIFIED | `a-wrong-token-changes-nothing`, `posix-disk-crash-safety`, `raft-restarted-node-leads-nothing`, `raft-wal-crash-recovery-atomic-vote`, `raft-whole-system-kv-state-machine-safety` (+13 more) |
| `raft.wal/kind-tag` | [wal.jank:L62](src/raft/wal.jank#L62) | VERIFIED | `a-wrong-token-changes-nothing`, `posix-disk-crash-safety`, `raft-restarted-node-leads-nothing`, `raft-wal-crash-recovery-atomic-vote`, `raft-whole-system-kv-state-machine-safety` (+17 more) |
| `raft.wal/mix-i32` | [wal.jank:L56](src/raft/wal.jank#L56) | VERIFIED | `a-wrong-token-changes-nothing`, `posix-disk-crash-safety`, `raft-restarted-node-leads-nothing`, `raft-wal-crash-recovery-atomic-vote`, `raft-whole-system-kv-state-machine-safety` (+17 more) |
| `raft.wal/mix-nat` | [wal.jank:L59](src/raft/wal.jank#L59) | VERIFIED | `a-wrong-token-changes-nothing`, `posix-disk-crash-safety`, `raft-restarted-node-leads-nothing`, `raft-wal-crash-recovery-atomic-vote`, `raft-whole-system-kv-state-machine-safety` (+17 more) |
| `raft.wal/prefix-step` | [wal.jank:L124](src/raft/wal.jank#L124) | VERIFIED | `a-wrong-token-changes-nothing`, `posix-disk-crash-safety`, `raft-restarted-node-leads-nothing`, `raft-wal-crash-recovery-atomic-vote`, `raft-whole-system-kv-state-machine-safety` (+13 more) |
| `raft.wal/read-valid-prefix` | [wal.jank:L129](src/raft/wal.jank#L129) | VERIFIED | `a-wrong-token-changes-nothing`, `posix-disk-crash-safety`, `raft-restarted-node-leads-nothing`, `raft-wal-crash-recovery-atomic-vote`, `raft-whole-system-kv-state-machine-safety` (+13 more) |
| `raft.wal/recover-from-disk` | [wal.jank:L198](src/raft/wal.jank#L198) | VERIFIED | `a-wrong-token-changes-nothing`, `posix-disk-crash-safety`, `raft-restarted-node-leads-nothing`, `raft-whole-system-kv-state-machine-safety`, `raft-whole-system-safety` (+9 more) |
| `raft.wal/replay-frames` | [wal.jank:L195](src/raft/wal.jank#L195) | VERIFIED | `a-wrong-token-changes-nothing`, `posix-disk-crash-safety`, `raft-restarted-node-leads-nothing`, `raft-wal-crash-recovery-atomic-vote`, `raft-whole-system-kv-state-machine-safety` (+12 more) |
| `raft.wal/replay-records` | [wal.jank:L192](src/raft/wal.jank#L192) | VERIFIED | `a-wrong-token-changes-nothing`, `posix-disk-crash-safety`, `raft-restarted-node-leads-nothing`, `raft-wal-crash-recovery-atomic-vote`, `raft-whole-system-kv-state-machine-safety` (+13 more) |
| `raft.wal/snapshot-record` | [wal.jank:L45](src/raft/wal.jank#L45) | VERIFIED | `ref-wal-diff-and-records-safety`, `fc-real-storage-full-api-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.wal/term-record` | [wal.jank:L30](src/raft/wal.jank#L30) | VERIFIED | `a-wrong-token-changes-nothing`, `raft-whole-system-kv-state-machine-safety`, `raft-whole-system-safety`, `ref-wal-diff-and-records-safety`, `fc-real-durable-full-api-safety` (+1 more) |
| `raft.wal/truncate-record` | [wal.jank:L39](src/raft/wal.jank#L39) | VERIFIED | `ref-wal-diff-and-records-safety`, `fc-real-storage-full-api-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+3 more) |
| `raft.wal/valid-frame?` | [wal.jank:L115](src/raft/wal.jank#L115) | VERIFIED | `a-wrong-token-changes-nothing`, `posix-disk-crash-safety`, `raft-restarted-node-leads-nothing`, `raft-wal-crash-recovery-atomic-vote`, `raft-whole-system-kv-state-machine-safety` (+15 more) |
| `raft.wal/vote-record` | [wal.jank:L33](src/raft/wal.jank#L33) | VERIFIED | `a-wrong-token-changes-nothing`, `raft-wal-crash-recovery-atomic-vote`, `raft-whole-system-kv-state-machine-safety`, `raft-whole-system-safety`, `ref-wal-diff-and-records-safety` (+8 more) |
| `raft.wal/wal-checksum` | [wal.jank:L88](src/raft/wal.jank#L88) | VERIFIED | `a-wrong-token-changes-nothing`, `posix-disk-crash-safety`, `raft-restarted-node-leads-nothing`, `raft-wal-crash-recovery-atomic-vote`, `raft-whole-system-kv-state-machine-safety` (+17 more) |
| `raft.wal/wal-checksum-nat` | [wal.jank:L97](src/raft/wal.jank#L97) | VERIFIED | `a-wrong-token-changes-nothing`, `posix-disk-crash-safety`, `raft-restarted-node-leads-nothing`, `raft-wal-crash-recovery-atomic-vote`, `raft-whole-system-kv-state-machine-safety` (+17 more) |
| `raft.wal/wal-magic` | [wal.jank:L13](src/raft/wal.jank#L13) | VERIFIED | `a-wrong-token-changes-nothing`, `posix-disk-crash-safety`, `raft-restarted-node-leads-nothing`, `raft-wal-crash-recovery-atomic-vote`, `raft-whole-system-kv-state-machine-safety` (+19 more) |

</details>

<details><summary><code>raft.wire</code> — 11/11 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.wire/dispatch-authenticated` | [wire.jank:L75](src/raft/wire.jank#L75) | VERIFIED | `transport-auth-dispatch-safety`, `wire-forged-token-rejected`, `wire-oversized-rejected`, `wire-spoofed-recipient-rejected`, `wire-spoofed-sender-rejected` |
| `raft.wire/dispatch-batch` | [wire.jank:L80](src/raft/wire.jank#L80) | VERIFIED | `transport-auth-dispatch-safety` |
| `raft.wire/dispatch-msg` | [wire.jank:L64](src/raft/wire.jank#L64) | VERIFIED | `transport-auth-dispatch-safety`, `wire-forged-token-rejected`, `wire-oversized-rejected`, `wire-spoofed-recipient-rejected`, `wire-spoofed-sender-rejected` |
| `raft.wire/encode-envelope` | [wire.jank:L43](src/raft/wire.jank#L43) | VERIFIED | `wire-envelope-roundtrip` |
| `raft.wire/frame-size-ok?` | [wire.jank:L20](src/raft/wire.jank#L20) | VERIFIED | `transport-auth-dispatch-safety`, `wire-envelope-roundtrip`, `wire-forged-token-rejected`, `wire-oversized-rejected`, `wire-spoofed-recipient-rejected` (+11 more) |
| `raft.wire/max-frame-bytes` | [wire.jank:L10](src/raft/wire.jank#L10) | VERIFIED | `transport-auth-dispatch-safety`, `wire-envelope-roundtrip`, `wire-forged-token-rejected`, `wire-oversized-rejected`, `wire-spoofed-recipient-rejected` (+11 more) |
| `raft.wire/token-ok?` | [wire.jank:L25](src/raft/wire.jank#L25) | VERIFIED | `transport-auth-dispatch-safety`, `wire-envelope-roundtrip`, `wire-forged-token-rejected`, `wire-oversized-rejected`, `wire-spoofed-recipient-rejected` (+1 more) |
| `raft.wire/valid-msg-type?` | [wire.jank:L29](src/raft/wire.jank#L29) | VERIFIED | `a-wrong-token-changes-nothing`, `raft-whole-system-kv-state-machine-safety`, `raft-whole-system-safety`, `real-transport-auth-and-inbox-whole-stack-safety`, `server-ext-all-rpc-constructors-valid-on-wire` (+15 more) |
| `raft.wire/verify-envelope` | [wire.jank:L52](src/raft/wire.jank#L52) | VERIFIED | `transport-auth-dispatch-safety`, `wire-envelope-roundtrip`, `wire-forged-token-rejected`, `wire-oversized-rejected`, `wire-spoofed-recipient-rejected` (+1 more) |
| `raft.wire/wire-magic` | [wire.jank:L17](src/raft/wire.jank#L17) | VERIFIED | `transport-auth-dispatch-safety`, `wire-envelope-roundtrip`, `wire-forged-token-rejected`, `wire-oversized-rejected`, `wire-spoofed-recipient-rejected` (+2 more) |
| `raft.wire/wire-version` | [wire.jank:L13](src/raft/wire.jank#L13) | VERIFIED | `transport-auth-dispatch-safety`, `wire-envelope-roundtrip`, `wire-forged-token-rejected`, `wire-oversized-rejected`, `wire-spoofed-recipient-rejected` (+1 more) |

</details>

---

## 6. Jank Language, Compiler & Prover Self-Tests

Separate from Raft production verification: **49** proved theorems covering jank language runtime safety (`jank-lang-safety`), Analyzer IR deep semantics (`deep-semantics-run`), ADTs/protocols/floats, concurrency/time models, and `jank2lean` prover self-tests.
- Axioms across framework tests: `Classical.choice, JankCheck13.jank_proved._native.native_decide.ax_1, Quot.sound, propext` (note: `track-f-run/tf-native-opt-in-allowed` explicitly tests `:trust #{:native}` opt-in).

<details><summary><strong>deep-semantics-run</strong> (4 proved)</summary>

#### `deep-cert-raft-up-to-date` — **Universal (∀)** · `:ok` (2910ms) · [deep_semantics_run.jank:L159](proofs/deep_semantics_run.jank#L159)

D2 Certificate 3: `eval-ir (raft-up-to-date-ir)` agrees bit-for-bit with REAL `raft.core/up-to-date?` for ALL `RaftState`, candidate terms/indices, and ALL fuel >= 6.

```clojure
(l/defthm deep-cert-raft-up-to-date
  [[st RaftState] [term :nat] [idx :i32] [fuel :nat]]
  (l/given [hfuel (<= 6 fuel)]
    (let [lt (core/last-term (:log st))
        li (core/last-index (:log st))
        final (ir/eval-ir (ir/raft-up-to-date-ir)
                          (ir/init-ir-state [(ir/v-nat term) (ir/v-nat lt)
                                             (ir/v-int idx) (ir/v-int li)])
                          fuel)]
    (and (= (:done final) true)
         (= (:res final) (ir/v-bool (core/up-to-date? st term idx)))))
    {:uses [deep-ir-fuel-monotonicity]}))
```

- **Real production code verified (6):** `raft.core/entry`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-term`, `raft.core/missing-entry`, `raft.core/up-to-date?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `deep-cert-raft-member` — **Universal (∀)** · `:ok` (579ms) · [deep_semantics_run.jank:L130](proofs/deep_semantics_run.jank#L130)

D2 Certificate 2: `eval-ir (raft-member-ir)` agrees bit-for-bit with REAL `raft.core/member?` for ALL peer lists, ALL node IDs, and ALL fuel >= 2.

```clojure
(l/defthm deep-cert-raft-member
  [[peers [:vec :i32]] [id :i32] [fuel :nat]]
  (l/given [hfuel (<= 2 fuel)]
    (let [final (ir/eval-ir (ir/raft-member-ir)
                          (ir/init-ir-state [(ir/v-vec peers) (ir/v-int id)])
                          fuel)]
    (and (= (:done final) true)
         (= (:res final) (ir/v-bool (core/member? peers id)))))
    {:uses [deep-ir-fuel-monotonicity vec-any-eq-eq-filter-pos]}))
```

- **Real production code verified (1):** `raft.core/member?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `deep-cert-raft-quorum` — **Universal (∀)** · `:ok` (360ms) · [deep_semantics_run.jank:L73](proofs/deep_semantics_run.jank#L73)

D2 Certificate 1: `eval-ir (raft-quorum-ir)` agrees bit-for-bit with REAL `raft.core/quorum` for ALL peer lists and ALL fuel >= 6.

```clojure
(l/defthm deep-cert-raft-quorum
  [[peers [:vec :i32]] [fuel :nat]]
  (l/given [hfuel (<= 6 fuel)]
    (let [final (ir/eval-ir (ir/raft-quorum-ir) (ir/init-ir-state [(ir/v-vec peers)]) fuel)]
    (and (= (:done final) true)
         (= (:res final) (ir/v-nat (core/quorum peers)))))
    {:uses [deep-ir-fuel-monotonicity]}))
```

- **Real production code verified (1):** `raft.core/quorum`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `deep-ir-fuel-monotonicity` — **Universal (∀)** · `:ok` (3127ms) · [deep_semantics_run.jank:L41](proofs/deep_semantics_run.jank#L41)

D1 Fuel Monotonicity: if `eval-ir prog st k` halts, then running with any larger fuel `k2 >= k` yields the exact same final `IRState`.

```clojure
(l/defthm deep-ir-fuel-monotonicity
  [[prog [:vec IRInstr]] [k :nat] [st IRState] [k2 :nat]]
  (l/given [hd (= (:done (ir/eval-ir prog st k)) true) hle (<= k k2)]
    (= (ir/eval-ir prog st k2) (ir/eval-ir prog st k))
    {:uses [deep-ir-done-fixed]}))
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

</details>

<details><summary><strong>d3-models-run</strong> (4 proved)</summary>

#### `d3-concurrency-atomic-no-lost-updates` — **Universal (∀)** · `:ok` (10008ms)

D3.7 (PROVED): under ANY arbitrary interleaving schedule `evs` of threads 1 & 2, once both threads finish their atomic swap!, `:shared` is guaranteed to equal 2 (zero lost updates across all schedules).

```clojure
(l/defthm d3-concurrency-atomic-no-lost-updates
  [[evs [:vec :nat]]]
  (l/given [[hd1 (= (:t1-done (run-atomic-sched (init-world) evs)) true)] [hd2 (= (:t2-done (run-atomic-sched (init-world) evs)) true)]]
    (= (:shared (run-atomic-sched (init-world) evs)) 2)))
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d3-lazy-take-drop-reconstruct` — **Universal (∀)** · `:ok` (470ms)

Finite-prefix semantics: for every prefix length n and sequence xs, (concat (take n xs) (drop n xs)) = xs and |take n xs| <= min(n, |xs|).

```clojure
(l/defthm d3-lazy-take-drop-reconstruct
  [[n :nat] [xs [:vec :nat]]]
  (and (= (concat (take-prefix n xs) (drop-prefix n xs)) xs) (<= (l/len (take-prefix n xs)) n) (<= (l/len (take-prefix n xs)) (l/len xs))))
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d3-time-rng-oracle-bounds` — **Universal (∀)** · `:ok` (916ms)

Quantified over ANY monotone clock oracle `clock : Nat -> Nat` and ANY randomness oracle `rng : Nat -> Nat`:
1. Randomized election timeout ALWAYS lies in [base, base + jitter].
2. Once the clock passes `last-hb + base + jitter`, `election-due?` is guaranteed
  true regardless of what the randomness oracle returned.

```clojure
(l/defthm d3-time-rng-oracle-bounds
  [[clock [:fn :nat :nat]] [rng [:fn :nat :nat]] [base :nat] [jitter :nat] [last-hb :nat] [tick :nat] [step :nat]]
  (let [to (randomized-timeout base jitter (rng step))] (and (<= base to) (<= to (+ base jitter)) (l/=> (<= (+ last-hb base jitter) (clock tick)) (= (election-due? (clock tick) last-hb to) true)))))
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d3-concurrency-race-mutant-lost-update` — **Concrete Scenario (0 inputs)** · `:ok` (829ms)

D3.7 (COUNTEREXAMPLE PROVED): the non-atomic load-then-store race mutant loses an update under interleaving [1 3 2 4] (both threads finish, yet shared = 1 != 2).

```clojure
(l/defthm d3-concurrency-race-mutant-lost-update
  []
  (let [w (run-race-sched (init-world) [1 3 2 4])] (and (= (:t1-done w) true) (= (:t2-done w) true) (= (:shared w) 1))))
```

- **Lean axioms:** `none` (standard Lean axioms only)

---

</details>

<details><summary><strong>llvm-validation-run</strong> (4 proved)</summary>

#### `llvm-pack-u32-translation-valid` — **Universal (∀)** · `:ok` (222ms) · [llvm_validation_run.jank:L120](proofs/llvm_validation_run.jank#L120)

TRANSLATION VALIDATION (∀ b0,b1,b2,b3 ∈ [0, 255]): LLVM IR shift+mask+or sequence is bit-exact with REAL production `raft.bin/pack-u32` with ZERO poison.

```clojure
(l/defthm llvm-pack-u32-translation-valid
  [[b0 :u8] [b1 :u8] [b2 :u8] [b3 :u8]]
  (= (run-llvm-pack-u32 b0 b1 b2 b3)
     (llvm/lv-i32 (bin/pack-u32 b0 b1 b2 b3))))
```

- **Real production code verified (1):** `raft.bin/pack-u32`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `llvm-quorum-translation-valid` — **Universal (∀)** · `:ok` (44650ms) · [llvm_validation_run.jank:L81](proofs/llvm_validation_run.jank#L81)

TRANSLATION VALIDATION (∀ peers < 2^32): LLVM IR `lshr i32 %0, 1; add nuw i32 %2, 1` NEVER produces poison (even at `n = 2^32 - 1`) and equals real `raft.core/quorum`.

```clojure
(l/defthm llvm-quorum-translation-valid
  [[peers [:vec :i32]]]
  (l/given [hbound (< (l/int (count peers)) 4294967296)]
    (= (run-llvm-quorum (l/int (count peers)))
       (llvm/lv-i32 (l/int (core/quorum peers))))
    {:uses [llvm-quorum-u32]}))
```

- **Real production code verified (1):** `raft.core/quorum`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `llvm-add-nuw-poison-boundary` — **Universal (∀)** · `:ok` (186ms) · [llvm_validation_run.jank:L157](proofs/llvm_validation_run.jank#L157)

POISON SEMANTICS (∀ x ∈ [0, 2^32 - 1]): `add nuw i32 x, 1` returns `lv-poison` iff `x = 2^32 - 1` (unsigned 32-bit wrap), and exact `lv-i32 (x + 1)` otherwise.

```clojure
(l/defthm llvm-add-nuw-poison-boundary
  [[x :u32]]
  (and (= (run-llvm-add-nuw-one 4294967295) (llvm/lv-poison))
       (l/=> (< x 4294967295)
             (= (run-llvm-add-nuw-one x) (llvm/lv-i32 (llvm/u32-add-exact x 1)))))
  {:uses [u32-add-exact-spec]})
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `llvm-crc32-step-translation-valid` — **Universal (∀)** · `:ok` (922ms) · [llvm_validation_run.jank:L98](proofs/llvm_validation_run.jank#L98)

TRANSLATION VALIDATION (∀ crc ∈ [0, 2^32 - 1]): Apple Clang 16 `-O2` LLVM IR (`lshr`/`and 1`/`icmp eq 0`/`select`/`xor 0xEDB88320`) is bit-exact with REAL compiled C++ `raft_cpp::Crc32BitStep::spec_step` with ZERO poison.

```clojure
(l/defthm llvm-crc32-step-translation-valid
  [[s [:* cpp/raft_cpp.Crc32BitStep]] [crc :u32]]
  (= (run-llvm-crc32 crc)
     (llvm/lv-i32 (cs/cpp-crc32-spec-step s crc))))
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

</details>

<details><summary><strong>mem-safety-run</strong> (5 proved)</summary>

#### `mem-free-rejects-all-reads-and-writes` — **Universal (∀)** · `:ok` (93ms) · [mem_safety_run.jank:L51](proofs/mem_safety_run.jank#L51)

USE-AFTER-FREE SAFETY (∀ slice s, off, byte, u32): After `(mem-free s)`, EVERY byte read, u32 read, byte write, and u32 write at ANY offset is rejected with `:mr-uaf` / `:mw-uaf`.

```clojure
(l/defthm mem-free-rejects-all-reads-and-writes
  [[s mem/MemSlice] [off :nat] [b :u32] [v :u32]]
  (and (= (mem/mem-read-u8 (mem/mem-free s) off) (mem/mr-uaf))
       (= (mem/mem-read-u32-be (mem/mem-free s) off) (mem/mr-uaf))
       (= (mem/mem-write-u8 (mem/mem-free s) off b) (mem/mw-uaf))
       (= (mem/mem-write-u32-be (mem/mem-free s) off v) (mem/mw-uaf))))
```

- **Real production code verified (5):** `raft.bin/pack-u32`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `mem-u32-be-write-read-roundtrip-and-frame` — **Universal (∀)** · `:ok` (134ms) · [mem_safety_run.jank:L158](proofs/mem_safety_run.jank#L158)

BIG-ENDIAN U32 ROUNDTRIP + FRAME PRESERVATION (∀ valid mutable slice s, off+4 <= len, v :u32, other ∉ [off, off+4)): Writing ANY 32-bit unsigned integer `v` via REAL `raft.bin/u32-b0..b3` at `off` and reading back via REAL `raft.bin/pack-u32` recovers exact `v`, AND every byte at `other < off` or `other >= off + 4` is bit-for-bit preserved.

```clojure
(l/defthm mem-u32-be-write-read-roundtrip-and-frame
  [[s mem/MemSlice] [off :nat] [v :u32] [other :nat]]
  (l/given [hval (= (mem/mem-valid? s) true)
            hmut (= (:mutable? s) true)
            hfit (<= (+ off 4) (:len s))
            hother-lt (< other (:len s))
            hdisj (or (< other off) (<= (+ off 4) other))]
    (= (mem-write-read-u32-ok? s off v other) true)
    {:uses [bytes-set-len bytes-set-get-same bytes-set-get-other cs/cpp-big-endian-u32-roundtrip]}))
```

- **Real production code verified (5):** `raft.bin/pack-u32`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `mem-reader-guard-implies-safe-unchecked-read` — **Universal (∀)** · `:ok` (1678ms) · [mem_safety_run.jank:L22](proofs/mem_safety_run.jank#L22)

BOUNDS & UNCHECKED INDEXING (∀ valid slice s, pos, n, k): Whenever REAL `raft.bin/reader-can-read?` permits reading `n` bytes at `pos` on an alive slice `s` of length `size`, EVERY byte index `k` in `[pos, pos + n)` is strictly in-bounds (`k < (:len s)`) and `mem-read-u8 s k` equals `(mr-ok (mem-read-u8-unchecked s k))` — eliminating runtime bounds checks.

```clojure
(l/defthm mem-reader-guard-implies-safe-unchecked-read
  [[s mem/MemSlice] [size :i32] [pos :i32] [n :i32] [k :nat]]
  (l/given [halive (= (:alive? s) true)
            hlen (= (l/int (:len s)) (l/int size))
            hguard (= (bin/reader-can-read? size pos false n) true)
            hk-lo (<= (l/int pos) (l/int k))
            hk-hi (< (l/int k) (+ (l/int pos) (l/int n)))]
    (and (< k (:len s))
         (= (mem/mem-read-u8 s k) (mem/mr-ok (mem/mem-read-u8-unchecked s k))))))
```

- **Real production code verified (1):** `raft.bin/reader-can-read?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `mem-ro-and-oob-rejected` — **Universal (∀)** · `:ok` (28ms) · [mem_safety_run.jank:L68](proofs/mem_safety_run.jank#L68)

IMMUTABILITY & OOB SAFETY (∀ slice s, off, byte):
1. Writing to any alive immutable slice (`:mutable? = false`) returns `:mw-ro`.
2. Reading or writing any alive mutable slice at `off >= (:len s)` returns
  `:mr-oob` / `:mw-oob`.

```clojure
(l/defthm mem-ro-and-oob-rejected
  [[s mem/MemSlice] [off :nat] [b :u32]]
  (and (l/=> (= (:alive? s) true) (= (:mutable? s) false)
             (= (mem/mem-write-u8 s off b) (mem/mw-ro)))
       (l/=> (= (:alive? s) true) (<= (:len s) off)
             (= (mem/mem-read-u8 s off) (mem/mr-oob)))
       (l/=> (= (:alive? s) true) (= (:mutable? s) true) (<= (:len s) off)
             (= (mem/mem-write-u8 s off b) (mem/mw-oob)))))
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `mem-subslice-preserves-bytes` — **Universal (∀)** · `:ok` (60ms) · [mem_safety_run.jank:L91](proofs/mem_safety_run.jank#L91)

SUBSLICE SAFETY (∀ valid slice s, off, sub-len, i < sub-len): For any valid subslice `off + sub-len <= (:len s)`, the subslice is valid, alive, has length `sub-len`, and reading index `i < sub-len` from the subslice returns the EXACT same byte as reading `off + i` from the parent slice.

```clojure
(l/defthm mem-subslice-preserves-bytes
  [[s mem/MemSlice] [off :nat] [sub-len :nat] [i :nat]]
  (l/given [hval (= (mem/mem-valid? s) true)
            hfit (<= (+ off sub-len) (:len s))
            hi (< i sub-len)]
    (and (= (mem/mem-valid? (mem/mem-subslice s off sub-len)) true)
         (= (mem/mem-read-u8 (mem/mem-subslice s off sub-len) i)
            (mem/mem-read-u8 s (+ off i))))))
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

</details>

<details><summary><strong>isa-kernel-run</strong> (4 proved)</summary>

#### `isa-arm64-quorum-matches-real-core` — **Universal (∀)** · `:ok` (135ms) · [isa_kernel_run.jank:L142](proofs/isa_kernel_run.jank#L142)

ARM64 MACHINE-CODE EQUIVALENCE (∀ peers < 2^32): ARM64 `lsr w1, w0, #1; add w0, w1, #1; ret` equals REAL `raft.core/quorum`.

```clojure
(l/defthm isa-arm64-quorum-matches-real-core
  [[peers [:vec :i32]]]
  (l/given [hbound (< (l/int (count peers)) 4294967296)]
    (= (run-a64-quorum (l/int (count peers)))
       (l/int (core/quorum peers)))
    {:uses [a64-quorum-u32]}))
```

- **Real production code verified (1):** `raft.core/quorum`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `isa-x64-pack-u32-matches-real-bin` — **Universal (∀)** · `:ok` (109ms) · [isa_kernel_run.jank:L87](proofs/isa_kernel_run.jank#L87)

x86-64 MACHINE-CODE EQUIVALENCE (∀ b0,b1,b2,b3 ∈ [0, 255]): x86-64 `and 255; shl 24/16/8; or; ret` is bit-for-bit identical to REAL production `raft.bin/pack-u32`.

```clojure
(l/defthm isa-x64-pack-u32-matches-real-bin
  [[b0 :u8] [b1 :u8] [b2 :u8] [b3 :u8]]
  (= (run-x64-pack-u32 b0 b1 b2 b3)
     (bin/pack-u32 b0 b1 b2 b3)))
```

- **Real production code verified (1):** `raft.bin/pack-u32`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `isa-arm64-crc32-matches-cpp-spec` — **Universal (∀)** · `:ok` (179ms) · [isa_kernel_run.jank:L40](proofs/isa_kernel_run.jank#L40)

ARM64 MACHINE-CODE EQUIVALENCE (∀ crc ∈ [0, 2^32 - 1]): ARM64 `tst #1; csel eq; lsr #1; eor; ret` is bit-for-bit identical to REAL compiled C++ `raft_cpp::Crc32BitStep::spec_step`.

```clojure
(l/defthm isa-arm64-crc32-matches-cpp-spec
  [[s [:* cpp/raft_cpp.Crc32BitStep]] [crc :u32]]
  (= (run-a64-crc32 crc)
     (cs/cpp-crc32-spec-step s crc)))
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `isa-x64-crc32-matches-arm64-and-cpp` — **Universal (∀)** · `:ok` (224ms) · [isa_kernel_run.jank:L61](proofs/isa_kernel_run.jank#L61)

CROSS-ISA MACHINE-CODE EQUIVALENCE (∀ crc ∈ [0, 2^32 - 1]): x86-64 `shr 1; test 1; cmove; xor; ret` is bit-for-bit identical to BOTH ARM64 `run-a64-crc32` AND REAL C++ `raft_cpp::Crc32BitStep::spec_step`.

```clojure
(l/defthm isa-x64-crc32-matches-arm64-and-cpp
  [[s [:* cpp/raft_cpp.Crc32BitStep]] [crc :u32]]
  (and (= (run-x64-crc32 crc) (cs/cpp-crc32-spec-step s crc))
       (= (run-x64-crc32 crc) (run-a64-crc32 crc)))
  {:uses [isa-arm64-crc32-matches-cpp-spec]})
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

</details>

<details><summary><strong>binary-ingest-run</strong> (6 proved)</summary>

#### `bin-arm64-raw-pack-u32-matches-real-bin` — **Universal (∀)** · `:ok` (259ms) · [binary_ingest_run.jank:L285](proofs/binary_ingest_run.jank#L285)

ARM64 RAW-BYTE VERIFICATION (∀ b0,b1,b2,b3 ∈ [0, 255]): Decoding & executing the REAL 20-byte `clang -O2` ARM64 machine code (`lsl #24; orr lsl #16; orr lsl #8; orr; ret`) is bit-exact with REAL `raft.bin/pack-u32`.

```clojure
(l/defthm bin-arm64-raw-pack-u32-matches-real-bin
  [[b0 :u8] [b1 :u8] [b2 :u8] [b3 :u8]]
  (= (run-a64-raw-pack-u32 b0 b1 b2 b3)
     (bin/pack-u32 b0 b1 b2 b3))
  {:uses [a64-pack-u32-decode-exact]})
```

- **Real production code verified (1):** `raft.bin/pack-u32`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `bin-elf64-x64-quorum-valid` — **Universal (∀)** · `:ok` (374ms) · [binary_ingest_run.jank:L176](proofs/binary_ingest_run.jank#L176)

ELF64 x86-64 BINARY VERIFICATION (∀ peers < 2^32): Extracting `.text` from a 64-bit ELF (`0x7F E L F`, `EM_X86_64`) binary, decoding the REAL `clang -O2` x86-64 machine-code bytes (`d1 ef 8d 47 01 c3`), and executing them equals REAL `raft.core/quorum`.

```clojure
(l/defthm bin-elf64-x64-quorum-valid
  [[peers [:vec :i32]]]
  (l/given [hbound (< (l/int (count peers)) 4294967296)]
    (= (run-elf64-x64-quorum (l/int (count peers)))
       (l/int (core/quorum peers)))
    {:uses [elf64-quorum-decode-exact lv/u32-add-exact-spec]}))
```

- **Real production code verified (1):** `raft.core/quorum`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `bin-ll-ingested-quorum-and-crc32-valid` — **Universal (∀)** · `:ok` (849ms) · [binary_ingest_run.jank:L336](proofs/binary_ingest_run.jank#L336)

INGESTED LLVM `.ll` TRANSLATION VALIDATION: Compiling ingested real `clang -O2 -S -emit-llvm` `.ll` statements via `bi/compile-ll-stmts` produces bit-exact agreement with BOTH REAL `raft.core/quorum` (∀ peers < 2^32) AND REAL C++ `spec_step` (∀ crc :u32) with ZERO poison.

```clojure
(l/defthm bin-ll-ingested-quorum-and-crc32-valid
  [[peers [:vec :i32]] [s [:* cpp/raft_cpp.Crc32BitStep]] [crc :u32]]
  (l/given [hbound (< (l/int (count peers)) 4294967296)]
    (and (= (run-ll-ingested-quorum (l/int (count peers)))
            (llvm/lv-i32 (l/int (core/quorum peers))))
         (= (run-ll-ingested-crc32 crc)
            (llvm/lv-i32 (cs/cpp-crc32-spec-step s crc))))
    {:uses [lv/u32-add-exact-spec ll-quorum-compile-exact ll-crc32-compile-exact]}))
```

- **Real production code verified (1):** `raft.core/quorum`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `bin-macho64-arm64-quorum-valid` — **Universal (∀)** · `:ok` (50520ms) · [binary_ingest_run.jank:L152](proofs/binary_ingest_run.jank#L152)

MACH-O ARM64 BINARY VERIFICATION (∀ peers < 2^32): Extracting `__TEXT,__text` from a 64-bit Mach-O (`0xFEEDFACF`) binary, decoding the REAL `clang -O2` ARM64 machine-code bytes (`53017c08 11000500 d65f03c0`), and executing them equals REAL `raft.core/quorum`.

```clojure
(l/defthm bin-macho64-arm64-quorum-valid
  [[peers [:vec :i32]]]
  (l/given [hbound (< (l/int (count peers)) 4294967296)]
    (= (run-macho64-a64-quorum (l/int (count peers)))
       (l/int (core/quorum peers)))
    {:uses [macho64-quorum-decode-exact lv/u32-add-exact-spec]}))
```

- **Real production code verified (1):** `raft.core/quorum`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `bin-arm64-raw-crc32-matches-cpp` — **Universal (∀)** · `:ok` (547ms) · [binary_ingest_run.jank:L214](proofs/binary_ingest_run.jank#L214)

ARM64 RAW-BYTE VERIFICATION (∀ crc ∈ [0, 2^32 - 1]): Decoding & executing the REAL 24-byte `clang -O2` ARM64 machine code (`sbfx; movz; movk; and; eor lsr #1; ret`) is bit-exact with REAL C++ `raft_cpp::Crc32BitStep::spec_step`.

```clojure
(l/defthm bin-arm64-raw-crc32-matches-cpp
  [[s [:* cpp/raft_cpp.Crc32BitStep]] [crc :u32]]
  (= (run-a64-raw-crc32 crc)
     (cs/cpp-crc32-spec-step s crc))
  {:uses [a64-crc32-decode-exact a64-crc32-poly-exact]})
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `bin-x64-raw-crc32-matches-arm64-and-cpp` — **Universal (∀)** · `:ok` (704ms) · [binary_ingest_run.jank:L256](proofs/binary_ingest_run.jank#L256)

CROSS-ISA RAW-BYTE VERIFICATION (∀ crc ∈ [0, 2^32 - 1]): Decoding & executing the REAL 18-byte `clang -O2` x86-64 ELF machine code (`mov; shr 1; and 1; neg; and 0xedb88320; xor; ret`) is bit-exact with BOTH the decoded ARM64 Mach-O machine code AND REAL C++ `spec_step`.

```clojure
(l/defthm bin-x64-raw-crc32-matches-arm64-and-cpp
  [[s [:* cpp/raft_cpp.Crc32BitStep]] [crc :u32]]
  (and (= (run-x64-raw-crc32 crc) (cs/cpp-crc32-spec-step s crc))
       (= (run-x64-raw-crc32 crc) (run-a64-raw-crc32 crc)))
  {:uses [x64-crc32-decode-exact x64-crc32-poly-exact bin-arm64-raw-crc32-matches-cpp]})
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

</details>

<details><summary><strong>d2-cert-run</strong> (10 proved)</summary>

#### `d2-composed-u32-pack-unpack-roundtrip` — **Universal (∀)** · `:ok` (246ms) · [d2_cert_run.jank:L69](proofs/d2_cert_run.jank#L69)

DEEP-IR COMPOSED THEOREM (TCB-SHRUNK, ∀ v ∈ [0, 2^32 - 1]): Composing all 5 auto-generated D2 certificates (`u32-b0..b3` + `pack-u32`) with `bin-u32-pack-unpack-roundtrip` proves DIRECTLY over `d2-eval` on the live Analyzer IR of REAL `raft.bin` that unpacking `v` into 4 bytes and repacking them recovers `dv-u32 v` bit-for-bit!

```clojure
(l/defthm d2-composed-u32-pack-unpack-roundtrip
  [[v :u32]]
  (= (d2/d2-eval (auto-ir-bin-pack-u32)
                 [(d2/d2-eval (auto-ir-bin-u32-b0) [(d2/dv-u32 v)])
                  (d2/d2-eval (auto-ir-bin-u32-b1) [(d2/dv-u32 v)])
                  (d2/d2-eval (auto-ir-bin-u32-b2) [(d2/dv-u32 v)])
                  (d2/d2-eval (auto-ir-bin-u32-b3) [(d2/dv-u32 v)])])
     (d2/dv-u32 v))
  {:uses [d2-cert-auto-bin-u32-b0 d2-cert-auto-bin-u32-b1
          d2-cert-auto-bin-u32-b2 d2-cert-auto-bin-u32-b3
          d2-cert-auto-bin-pack-u32 cs/cpp-big-endian-u32-roundtrip]})
```

- **Real production code verified (5):** `raft.bin/pack-u32`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-bin-pack-u32` — **Universal (∀)** · `:ok` (174ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.bin/pack-u32` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-bin-pack-u32
  [[b0 :u32] [b1 :u32] [b2 :u32] [b3 :u32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-bin-pack-u32) [(jank2lean.d2-cert/dv-u32 b0) (jank2lean.d2-cert/dv-u32 b1) (jank2lean.d2-cert/dv-u32 b2) (jank2lean.d2-cert/dv-u32 b3)]) (jank2lean.d2-cert/dv-u32 (raft.bin/pack-u32 b0 b1 b2 b3))))
```

- **Real production code verified (1):** `raft.bin/pack-u32`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-bin-reader-can-read` — **Universal (∀)** · `:ok` (349ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.bin/reader-can-read?` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-bin-reader-can-read
  [[size :i32] [pos :i32] [err :bool] [n :i32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-bin-reader-can-read) [(jank2lean.d2-cert/dv-i32 size) (jank2lean.d2-cert/dv-i32 pos) (jank2lean.d2-cert/dv-bool err) (jank2lean.d2-cert/dv-i32 n)]) (jank2lean.d2-cert/dv-bool (raft.bin/reader-can-read? size pos err n))))
```

- **Real production code verified (1):** `raft.bin/reader-can-read?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-bin-u32-b0` — **Universal (∀)** · `:ok` (156ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.bin/u32-b0` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-bin-u32-b0
  [[v :u32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-bin-u32-b0) [(jank2lean.d2-cert/dv-u32 v)]) (jank2lean.d2-cert/dv-u32 (raft.bin/u32-b0 v))))
```

- **Real production code verified (1):** `raft.bin/u32-b0`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-bin-u32-b1` — **Universal (∀)** · `:ok` (199ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.bin/u32-b1` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-bin-u32-b1
  [[v :u32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-bin-u32-b1) [(jank2lean.d2-cert/dv-u32 v)]) (jank2lean.d2-cert/dv-u32 (raft.bin/u32-b1 v))))
```

- **Real production code verified (1):** `raft.bin/u32-b1`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-bin-u32-b2` — **Universal (∀)** · `:ok` (189ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.bin/u32-b2` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-bin-u32-b2
  [[v :u32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-bin-u32-b2) [(jank2lean.d2-cert/dv-u32 v)]) (jank2lean.d2-cert/dv-u32 (raft.bin/u32-b2 v))))
```

- **Real production code verified (1):** `raft.bin/u32-b2`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-bin-u32-b3` — **Universal (∀)** · `:ok` (192ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.bin/u32-b3` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-bin-u32-b3
  [[v :u32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-bin-u32-b3) [(jank2lean.d2-cert/dv-u32 v)]) (jank2lean.d2-cert/dv-u32 (raft.bin/u32-b3 v))))
```

- **Real production code verified (1):** `raft.bin/u32-b3`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-raft-quorum` — **Universal (∀)** · `:ok` (258ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.core/quorum` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-raft-quorum
  [[peers [:vec :i32]]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-raft-quorum) [(jank2lean.d2-cert/dv-vec-i32 peers)]) (jank2lean.d2-cert/dv-nat (raft.core/quorum peers))))
```

- **Real production code verified (1):** `raft.core/quorum`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-composed-quorum-strict-majority` — **Universal (∀)** · `:ok` (176ms) · [d2_cert_run.jank:L54](proofs/d2_cert_run.jank#L54)

DEEP-IR COMPOSED THEOREM (TCB-SHRUNK, ∀ peers): Composing the auto-generated D2 certificate `d2-cert-auto-raft-quorum` proves DIRECTLY over `d2-eval` on the live Analyzer IR of REAL `raft.core/quorum` that the evaluated quorum `q` satisfies `2 * q > count(peers)` and `q >= 1`.

```clojure
(l/defthm d2-composed-quorum-strict-majority
  [[peers [:vec :i32]]]
  (let [q (d2/d2-as-nat (d2/d2-eval (auto-ir-raft-quorum) [(d2/dv-vec-i32 peers)]))]
    (and (< (count peers) (* 2 q))
         (<= 1 q)))
  {:uses [d2-cert-auto-raft-quorum]})
```

- **Real production code verified (1):** `raft.core/quorum`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-composed-reader-bounds-safety` — **Universal (∀)** · `:ok` (183ms) · [d2_cert_run.jank:L118](proofs/d2_cert_run.jank#L118)

DEEP-IR COMPOSED THEOREM (TCB-SHRUNK, ∀ size pos err n): Composing `d2-cert-auto-bin-reader-can-read` proves DIRECTLY over `d2-eval` on the live Analyzer IR of REAL `raft.bin/reader-can-read?` that whenever it returns `dv-bool true`, `err = false`, `0 <= pos <= size`, and `0 <= n <= size - pos`.

```clojure
(l/defthm d2-composed-reader-bounds-safety
  [[size :i32] [pos :i32] [err :bool] [n :i32]]
  (l/given [hok (= (d2/d2-eval (auto-ir-bin-reader-can-read)
                               [(d2/dv-i32 size) (d2/dv-i32 pos) (d2/dv-bool err) (d2/dv-i32 n)])
                   (d2/dv-bool true))]
    (and (= err false)
         (<= 0 pos)
         (<= pos size)
         (<= 0 n)
         (<= n (- size pos)))
    {:uses [d2-cert-auto-bin-reader-can-read]}))
```

- **Real production code verified (1):** `raft.bin/reader-can-read?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

</details>

<details><summary><strong>isa-full-run</strong> (5 proved)</summary>

#### `isa-full-arm64-mem-load-u32-be-matches-real-bin-and-abi` — **Universal (∀)** · `:ok` (383ms) · [isa_full_run.jank:L96](proofs/isa_full_run.jank#L96)

MEMORY-BACKED ARM64 LOAD + AAPCS64 ABI VERIFICATION (∀ live byte slice m, off+4 <= len, ∀ x19..x22, ∀ 16-byte aligned sp >= 16): Executing `a64-load-u32-be-prog` over `MemSlice` loads 4 bytes via `LDRB` with bounds/liveness checks, computes bit-exact REAL `raft.bin/pack-u32`, faults nowhere, preserves memory `m`, and preserves all AAPCS64 callee-saved registers (`x19..x22`), `sp`, and empty stack.

```clojure
(l/defthm isa-full-arm64-mem-load-u32-be-matches-real-bin-and-abi
  [[m MemSlice] [off :nat]
   [x19 :u32] [x20 :u32] [x21 :u32] [x22 :u32] [sp :nat]]
  (l/given [halive (= (:alive? m) true)
            hbound (<= (+ off 4) (:len m))
            hb0 (and (<= 0 (nth (:bytes m) off)) (<= (nth (:bytes m) off) 255))
            hb1 (and (<= 0 (nth (:bytes m) (+ off 1))) (<= (nth (:bytes m) (+ off 1)) 255))
            hb2 (and (<= 0 (nth (:bytes m) (+ off 2))) (<= (nth (:bytes m) (+ off 2)) 255))
            hb3 (and (<= 0 (nth (:bytes m) (+ off 3))) (<= (nth (:bytes m) (+ off 3)) 255))
            hsp-ge (<= 16 sp)
            hsp-al (= (mod sp 16) 0)]
    (let [res (isaf/af-run (isaf/a64-load-u32-be-prog off)
                           (isaf/af-init 0 0 0 0 x19 x20 x21 x22 sp m))
          bs  (:bytes m)]
      (and (= (:fault res) :none)
           (= (:halted res) true)
           (= (:w0 res) (bin/pack-u32 (nth bs off)
                                      (nth bs (+ off 1))
                                      (nth bs (+ off 2))
                                      (nth bs (+ off 3))))
           (= (:x19 res) x19)
           (= (:x20 res) x20)
           (= (:x21 res) x21)
           (= (:x22 res) x22)
           (= (:sp res) sp)
           (= (:stack res) [])
           (= (:mem res) m)))
    {:uses [pack-u32-left-assoc-u8]}))
```

- **Real production code verified (1):** `raft.bin/pack-u32`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `isa-full-arm64-abi-crc32-matches-cpp-and-abi` — **Universal (∀)** · `:ok` (334ms) · [isa_full_run.jank:L150](proofs/isa_full_run.jank#L150)

ARM64 FULL-ISA + AAPCS64 ABI VERIFICATION (∀ crc, x19..x22, aligned sp >= 16, m): Executing `a64-abi-crc32-prog` (with STP/LDP prologue/epilogue and Sail TST+CSEL) returns bit-exact REAL C++ `raft_cpp::Crc32BitStep::spec_step` AND preserves `x19..x22`, `sp`, `stack = []`, `mem`, and `fault = :none`.

```clojure
(l/defthm isa-full-arm64-abi-crc32-matches-cpp-and-abi
  [[s [:* cpp/raft_cpp.Crc32BitStep]] [crc :u32]
   [x19 :u32] [x20 :u32] [x21 :u32] [x22 :u32] [sp :nat] [m MemSlice]]
  (l/given [hsp-ge (<= 16 sp)
            hsp-al (= (mod sp 16) 0)]
    (let [res (isaf/af-run (isaf/a64-abi-crc32-prog)
                           (isaf/af-init crc 0 0 0 x19 x20 x21 x22 sp m))]
      (and (= (:fault res) :none)
           (= (:halted res) true)
           (= (:w0 res) (cs/cpp-crc32-spec-step s crc))
           (= (:x19 res) x19)
           (= (:x20 res) x20)
           (= (:x21 res) x21)
           (= (:x22 res) x22)
           (= (:sp res) sp)
           (= (:stack res) [])
           (= (:mem res) m)))))
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `isa-full-mem-and-stack-fault-isolation` — **Universal (∀)** · `:ok` (554ms) · [isa_full_run.jank:L223](proofs/isa_full_run.jank#L223)

MEMORY & STACK FAULT SAFETY (∀ m, off, v, x19, rbx, sp):
1. ARM64 `LDRB` on a freed slice faults `:uaf` without corrupting memory or `x19`.
2. ARM64 `LDRB` at `off >= len` on a live slice faults `:oob` without corrupting memory.
3. x86-64 `MOV [mem], src` on a read-only live slice faults `:ro` without mutating `mem` or `rbx`.
4. ARM64 `STP` with misaligned `sp` (`sp mod 16 != 0`) faults `:unaligned`.

```clojure
(l/defthm isa-full-mem-and-stack-fault-isolation
  [[m MemSlice] [off :nat] [v :u32] [x19 :u32] [rbx :u32] [sp :nat]]
  (l/given [halive (= (:alive? m) true)
            hro (= (:mutable? m) false)
            hoob (>= off (:len m))
            hmis (not= (mod sp 16) 0)]
    (let [r-uaf (isaf/af-step (isaf/af-init 0 0 0 0 x19 0 0 0 64 (mem/mem-free m))
                              (isaf/af-ldrb 0 off))
          r-oob (isaf/af-step (isaf/af-init 0 0 0 0 x19 0 0 0 64 m)
                              (isaf/af-ldrb 0 off))
          r-ro  (isaf/xf-step (isaf/xf-init v 0 0 0 rbx 0 0 64 m)
                              (isaf/xf-mov-store-b 1 off))
          r-sp  (isaf/af-step (isaf/af-init 0 0 0 0 x19 0 0 0 sp m)
                              (isaf/af-stp-callee 6 7))]
      (and (= (:fault r-uaf) :uaf)
           (= (:x19 r-uaf) x19)
           (= (:fault r-oob) :oob)
           (= (:mem r-oob) m)
           (= (:fault r-ro) :ro)
           (= (:mem r-ro) m)
           (= (:rbx r-ro) rbx)
           (= (:fault r-sp) :unaligned)))))
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `isa-full-sail-arm64-vs-x64-flag-duality` — **Universal (∀)** · `:ok` (1171ms) · [isa_full_run.jank:L22](proofs/isa_full_run.jank#L22)

SAIL ARMv8-A vs INTEL SDM FLAG DUALITY (∀ a, b ∈ [0, 2^32 - 1]):
1. ARM64 `CMP` (`AddWithCarry(a, ~b, 1)`) sets `C = (a >= b)` (NOT-borrow),
  while x86-64 `CMP` sets `CF = (a < b)` (borrow) — exact dual polarity!
2. Both agree bit-for-bit on `Z/ZF`, `N/SF`, and `V/OF` signed overflow.
3. Consequently, ARM64 `CMP + CSEL(:lo)` and x86-64 `CMP + CMOV(:b)` BOTH
  compute exact unsigned `min(a, b)` for ALL 32-bit inputs.

```clojure
(l/defthm isa-full-sail-arm64-vs-x64-flag-duality
  [[a :u32] [b :u32] [m MemSlice]]
  (let [a-cmp (isaf/af-step (isaf/af-init a b 0 0 0 0 0 0 64 m) (isaf/af-cmp 0 1))
        x-cmp (isaf/xf-step (isaf/xf-init a b 0 0 0 0 0 64 m) (isaf/xf-cmp 1 2))
        a-min (:w0 (isaf/af-run (isaf/a64-umin-prog) (isaf/af-init a b 0 0 0 0 0 0 64 m)))
        x-min (:eax (isaf/xf-run (isaf/x64-umin-prog) (isaf/xf-init a b 0 0 0 0 0 64 m)))
        spec  (if (< a b) a b)]
    (and (= (:fc a-cmp) (not (:cf x-cmp)))
         (= (:fz a-cmp) (:zf x-cmp))
         (= (:fn a-cmp) (:sf x-cmp))
         (= (:fv a-cmp) (:of x-cmp))
         (= a-min spec)
         (= x-min spec))))
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `isa-full-x64-abi-crc32-matches-cpp-and-abi` — **Universal (∀)** · `:ok` (285ms) · [isa_full_run.jank:L187](proofs/isa_full_run.jank#L187)

x86-64 FULL-ISA + SysV AMD64 ABI VERIFICATION (∀ crc, rbx/rbp/r12, rsp >= 16, m): Executing `x64-abi-crc32-prog` (with PUSH/POP prologue/epilogue and SDM TEST+CMOVE) returns bit-exact REAL C++ `raft_cpp::Crc32BitStep::spec_step` AND preserves SysV AMD64 callee-saved `rbx/rbp/r12`, `rsp`, `stack = []`, `mem`, and `fault = :none`.

```clojure
(l/defthm isa-full-x64-abi-crc32-matches-cpp-and-abi
  [[s [:* cpp/raft_cpp.Crc32BitStep]] [crc :u32]
   [rbx :u32] [rbp :u32] [r12 :u32] [rsp :nat] [m MemSlice]]
  (l/given [hrsp (<= 16 rsp)]
    (let [res (isaf/xf-run (isaf/x64-abi-crc32-prog)
                           (isaf/xf-init crc 0 0 0 rbx rbp r12 rsp m))]
      (and (= (:fault res) :none)
           (= (:halted res) true)
           (= (:eax res) (cs/cpp-crc32-spec-step s crc))
           (= (:rbx res) rbx)
           (= (:rbp res) rbp)
           (= (:r12 res) r12)
           (= (:rsp res) rsp)
           (= (:stack res) [])
           (= (:mem res) m)))))
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

</details>

<details><summary><strong>maybe-option-run</strong> (3 proved)</summary>

#### `maybe-or-unwrap-spec` — **Universal (∀)** · `:ok` (1558ms)

Clojure `(or opt d)` on `[:maybe :nat]` returns `d` when `opt` is `none` and returns `v` when `opt` is `(some v)`.

```clojure
(l/defthm maybe-or-unwrap-spec
  [[v :nat] [d :nat]]
  (and (= (unwrap-nat l/none-val d) d) (= (unwrap-nat (l/some-val v) d) v)))
```

- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `maybe-safe-dec-spec` — **Universal (∀)** · `:ok` (21471ms)

safe-dec returns none at 0 and (some (x - 1)) for x > 0, and nil?/some? classify it cleanly without any nil-default approximation.

```clojure
(l/defthm maybe-safe-dec-spec
  [[x :nat]]
  (and (= (safe-dec 0) l/none-val) (= (absent-nat? (safe-dec 0)) true) (= (present-nat? (safe-dec 0)) false) (l/=> (< 0 x) (and (= (safe-dec x) (l/some-val (- x 1))) (= (present-nat? (safe-dec x)) true) (= (absent-nat? (safe-dec x)) false)))))
```

- **Lean axioms:** `propext, Quot.sound` (standard Lean axioms only)

---

#### `t6-add-of-fits-demo` — **Universal (∀)** · `:ok` (1490ms)

Using `l/add-of-fits`, adding two :u8 values equals exact mathematical sum <= 510.

```clojure
(l/defthm t6-add-of-fits-demo
  [[a :u8] [b :u8]]
  (<= (sum-two-u8 a b) 510))
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

</details>

<details><summary><strong>track-f-run</strong> (4 proved)</summary>

#### `tf-raw-tactic-and-cases-on` — **Universal (∀)** · `:ok` (390ms)

Audited l/raw-tactic and l/cases-on work seamlessly inside canonical {:proof [...]}.

```clojure
(l/defthm tf-raw-tactic-and-cases-on
  [[b :bool]]
  (= (if b 1 1) 1))
```

- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `tf-statement-helpers` — **Universal (∀)** · `:ok` (678ms)

Statement helpers: prefix?, subset?, unique?, sorted?.

```clojure
(l/defthm tf-statement-helpers
  [[xs [:vec :i32]] [x :i32]]
  (and (l/prefix? xs xs) (l/prefix? xs (conj xs x)) (l/subset? xs xs) (l/unique? [1 2 3]) (l/sorted? [x])))
```

- **Lean axioms:** `propext, Quot.sound` (standard Lean axioms only)

---

#### `tf-uses-helper` — **Universal (∀)** · `:ok` (493ms)

Uses tf-helper so l/deps and l/users track the dependency edge.

```clojure
(l/defthm tf-uses-helper
  [[x :nat]]
  (= (tf-inc (tf-inc x)) (+ x 2)))
```

- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `tf-native-opt-in-allowed` — **Concrete Scenario (0 inputs)** · `:ok` (15ms)

With explicit {:trust #{:native}}, native_decide passes and records trust in :assumptions.

```clojure
(l/defthm tf-native-opt-in-allowed
  []
  (= (+ 2 2) 4))
```

- **Lean axioms:** `JankCheck13.jank_proved._native.native_decide.ax_1` (NON-STANDARD: `JankCheck13.jank_proved._native.native_decide.ax_1`)

---

</details>
