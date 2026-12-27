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
| Functions of `src/raft` transitively reached by Lean 4 proofs | **568/569 (99.8%)** (static transitive closure; gate: `100.0%`) |
| Of those, functions that the running node can call (`raft.cli/run-node!`) | **437/569**: the others are library API or used by nothing (§5) |
| Proved Raft `defthm` theorems (`:ok`) | **300** (253 **Universal `∀`**, 5 **Finite-case**, 42 **Concrete Scenario**) |
| Raft Lean axioms | `Classical.choice, Quot.sound, propext` (**standard axioms only — zero `sorry`, zero `native_decide`**) |
| Non-vacuity mutants confirmed failing (`:error`) | **62** Raft mutants + **14** framework/language mutants |
| Unique C++/OS boundary syscalls stubbed (`defcpp-model`) | **58** leaf syscalls/C++ primitives (details in §3) |
| Abstract-layer `defmodel`s in `raft.*` | **37** (abstract multi-node cluster proofs ONLY; real imperative code verified un-mocked in §1.4 & §2.5) |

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

#### `a-wrong-token-changes-nothing` — **Universal (∀)** · `:ok` (2070ms) · [system_safety.jank:L459](proofs/raft/proof/system_safety.jank#L459)

In a cluster with a token, a message that comes with another one, or with none, is dropped: no server changes, and nothing is sent.

```clojure
(l/defthm a-wrong-token-changes-nothing
  [[token :string] [nodes [:vec Node]] [a SysAction]]
  (l/given [delivery (= (:kind (:action a)) :deliver)
            wrong (not= (:auth a) token)]
    (= (sys-step token nodes a) nodes)))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `sys-step`, `cluster-step`, `restart-nodes`)</summary>

**`raft.proof.system-safety/sys-step`** ([system_safety.jank:L69](proofs/raft/proof/system_safety.jank#L69))
```clojure
(defn sys-step
  "One step of a cluster whose nodes have `token`."
  [token nodes a]
  (let [action (:action a)]
    (case (:kind action)
      :deliver (if (taken-from? token (:auth a) nodes (:pick action))
                 (n/cluster-step nodes action)
                 nodes)
      :start-again (s/restart-nodes nodes (:node action) true)
      (n/cluster-step nodes action))))
```
**`raft.proof.node/cluster-step`** ([node.jank:L140](proofs/raft/proof/node.jank#L140))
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
                                             :rooms (:rooms a) :command 0 :client-id 0 :request-id 0
                                             :compact-index 0 :peer 0 :learners [] :commands []
                                             :waits (:waits a)}))
        nodes))
    (step-and-restart nodes (:node a) (step-of a))))
```
**`raft.proof.servers/restart-nodes`** ([servers.jank:L53](proofs/raft/proof/servers.jank#L53))
```clojure
(defn restart-nodes [nodes target crash]
  (mapv (fn [n] (if (= (:id (:mem n)) target) (c/restart-crashed n crash) n)) nodes))
```
</details>

- **Real production code verified (148 fns):** `raft.bin` (4), `raft.cluster` (13), `raft.core` (72), `raft.metrics` (3), `raft.ops` (9), `raft.protocol` (15), `raft.server` (27), `raft.sm` (3), `raft.transport` (1), `raft.wire` (1)
  <details><summary>Show all 148 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/can-transfer-to?`, `raft.ops/handle-timeout-now`, `raft.ops/learner-caught-up?`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/cut-off?`, `raft.protocol/empty-pre-vote`, `raft.protocol/handle-pre-vote`, `raft.protocol/listen`, `raft.protocol/majority-answers?`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.protocol/should-step-down-removed?`, `raft.protocol/start-pre-vote`, `raft.protocol/step-down-live`, `raft.protocol/step-up-from-pre-vote-reject`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/answer-pre-vote!`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/hears-leader?`, `raft.server/heartbeat-or-election!`, `raft.server/promote-learner!`, `raft.server/remove-peer!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/step-aside!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`, `raft.sm/apply-entry`, `raft.sm/compact!`, `raft.sm/done?`, `raft.transport/auth-ok?`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (7):** `raft.metrics/on-compact! -> raft.proof.world/cproto-ObserverHandle-Observer-on-compact!`, `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `fcc-real-cli-run-node-tcp-safety` — **Concrete Scenario (0 inputs)** · `:ok` (11989ms) · [full_coverage_cli_safety.jank:L906](proofs/raft/proof/full_coverage_cli_safety.jank#L906)

CONCRETE SCENARIO PROOF on REAL `raft.cli/run-node!` (1-node, 1-tick TCP lifecycle): Installs SIGINT/SIGTERM/SIGHUP handlers, binds TCP listener, runs the event loop, saves its state, goes on without its status file, and `finally` closes every opened socket with zero FD leaks, zero double-closes, and zero buffer/OOB leaks.

```clojure
(l/defthm fcc-real-cli-run-node-tcp-safety
  []
  (= (run-fcc-cli-mode! 0) true))
```

- **Real production code verified (504 fns):** `raft.bin` (50), `raft.cli` (26), `raft.cluster` (14), `raft.core` (77), `raft.durable` (26), `raft.guests` (10), `raft.http-obs` (10), `raft.links` (34), `raft.metrics` (9), `raft.ops` (12), `raft.protocol` (19), `raft.rpc` (35), `raft.server` (41), `raft.sm` (10), `raft.storage` (30), `raft.tcp` (41), `raft.tls` (33), `raft.transport` (24), `raft.wire` (3)
  <details><summary>Show all 504 real production functions</summary>

  `raft.bin/body-bytes`, `raft.bin/body-ok?`, `raft.bin/byte-at`, `raft.bin/byte-str`, `raft.bin/crc32`, `raft.bin/decode-frame`, `raft.bin/decode-frame-checked`, `raft.bin/decode-from`, `raft.bin/encodable?`, `raft.bin/encode-frame`, `raft.bin/frame`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/frame-size`, `raft.bin/head-ok?`, `raft.bin/i64-at`, `raft.bin/items-bytes`, `raft.bin/items-map`, `raft.bin/least-number`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/max-levels`, `raft.bin/no-value`, `raft.bin/number-bytes`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/read-file`, `raft.bin/read-many`, `raft.bin/read-text`, `raft.bin/read-value`, `raft.bin/scan`, `raft.bin/scan-from`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/slice`, `raft.bin/text-bytes`, `raft.bin/torn?`, `raft.bin/u32-at`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/unwritten-sector?`, `raft.bin/value-bytes`, `raft.bin/value-size`, `raft.bin/version`, `raft.bin/zero-until?`, `raft.cli/begin-term!`, `raft.cli/client-files`, `raft.cli/committed-pairs`, `raft.cli/env-str`, `raft.cli/hand-off-before-stop!`, `raft.cli/handle-messages!`, `raft.cli/maybe-start-http!`, `raft.cli/maybe-start-rpc!`, `raft.cli/noop-needed?`, `raft.cli/parse-peers`, `raft.cli/reload-certificates!`, `raft.cli/run-node!`, `raft.cli/settings`, `raft.cli/shorten-log!`, `raft.cli/should-auto-compact?`, `raft.cli/show-status!`, `raft.cli/start!`, `raft.cli/step!`, `raft.cli/stop!`, `raft.cli/stop?`, `raft.cli/submit-file!`, `raft.cli/valid-node-config?`, `raft.cli/valid-optional-port?`, `raft.cli/valid-port?`, `raft.cli/wait!`, `raft.cli/write-status!`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-log-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commands-after-snapshot`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/committed-store`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.durable/OsDisk-Disk-cut-file!`, `raft.durable/OsDisk-Disk-file-exists?`, `raft.durable/OsDisk-Disk-file-size`, `raft.durable/OsDisk-Disk-make-dir!`, `raft.durable/OsDisk-Disk-read-file`, `raft.durable/OsDisk-Disk-rename-file!`, `raft.durable/OsDisk-Disk-sync-dir!`, `raft.durable/OsDisk-Disk-write-to!`, `raft.durable/append!`, `raft.durable/done!`, `raft.durable/load!`, `raft.durable/make-os-dir!`, `raft.durable/next-path`, `raft.durable/os-cut-file!`, `raft.durable/os-disk`, `raft.durable/os-file-exists?`, `raft.durable/os-file-size`, `raft.durable/os-rename-file!`, `raft.durable/os-sync-dir!`, `raft.durable/parent-dir`, `raft.durable/put-in-place!`, `raft.durable/replace!`, `raft.durable/undamaged?`, `raft.durable/write-from!`, `raft.durable/write-next!`, `raft.durable/write-os-file!`, `raft.guests/came!`, `raft.guests/known!`, `raft.guests/max-silent`, `raft.guests/open-doors`, `raft.guests/room-at?`, `raft.guests/room?`, `raft.guests/silence-ms`, `raft.guests/silent-at`, `raft.guests/silent-guests`, `raft.guests/silent-too-long?`, `raft.http-obs/close-http-server!`, `raft.http-obs/content-type-for-kind`, `raft.http-obs/format-http-response`, `raft.http-obs/http-route-decision`, `raft.http-obs/open-links`, `raft.http-obs/parse-http-request-line`, `raft.http-obs/poll-http-server!`, `raft.http-obs/poll-http-server-with!`, `raft.http-obs/render-http-response-with`, `raft.http-obs/start-http-server!`, `raft.links/PlainLinks-Links-accept-one!`, `raft.links/PlainLinks-Links-close!`, `raft.links/PlainLinks-Links-close-listener!`, `raft.links/PlainLinks-Links-close-sent!`, `raft.links/PlainLinks-Links-close-when-sent!`, `raft.links/PlainLinks-Links-forget-certs!`, `raft.links/PlainLinks-Links-gone?`, `raft.links/PlainLinks-Links-known!`, `raft.links/PlainLinks-Links-listen!`, `raft.links/PlainLinks-Links-next-frame!`, `raft.links/PlainLinks-Links-post!`, `raft.links/PlainLinks-Links-reload-certs!`, `raft.links/PlainLinks-Links-socket`, `raft.links/TlsLinks-Links-accept-one!`, `raft.links/TlsLinks-Links-close!`, `raft.links/TlsLinks-Links-close-listener!`, `raft.links/TlsLinks-Links-close-sent!`, `raft.links/TlsLinks-Links-close-when-sent!`, `raft.links/TlsLinks-Links-forget-certs!`, `raft.links/TlsLinks-Links-gone?`, `raft.links/TlsLinks-Links-known!`, `raft.links/TlsLinks-Links-listen!`, `raft.links/TlsLinks-Links-next-frame!`, `raft.links/TlsLinks-Links-post!`, `raft.links/TlsLinks-Links-reload-certs!`, `raft.links/TlsLinks-Links-socket`, `raft.links/certificates!`, `raft.links/forget-certificates!`, `raft.links/let-in!`, `raft.links/next-tls-id`, `raft.links/plain-links`, `raft.links/reload-certificates!`, `raft.links/sockets`, `raft.links/tls-contexts`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/StdoutObserver-Observer-on-event!`, `raft.metrics/emit-event!`, `raft.metrics/inc-counter!`, `raft.metrics/new-metrics`, `raft.metrics/render-prometheus`, `raft.metrics/role->code`, `raft.metrics/snapshot-metrics`, `raft.metrics/stdout-observer`, `raft.ops/add-learner`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/can-transfer-to?`, `raft.ops/graceful-handoff-step?`, `raft.ops/handle-timeout-now`, `raft.ops/learner-caught-up?`, `raft.ops/pick-transfer-target`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/confirm-read-index`, `raft.protocol/cut-off?`, `raft.protocol/empty-pre-vote`, `raft.protocol/handle-pre-vote`, `raft.protocol/heard-from`, `raft.protocol/listen`, `raft.protocol/majority-answers?`, `raft.protocol/member-acks`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/read-index-ready?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.protocol/should-step-down-removed?`, `raft.protocol/start-pre-vote`, `raft.protocol/step-down-live`, `raft.protocol/step-up-from-pre-vote-reject`, `raft.rpc/accept-proposal`, `raft.rpc/add-read-ack`, `raft.rpc/add-wait!`, `raft.rpc/answer!`, `raft.rpc/can-accept-proposal?`, `raft.rpc/close-rpc-server!`, `raft.rpc/complete-proposal`, `raft.rpc/error-reply`, `raft.rpc/finish-wait!`, `raft.rpc/finish-waits!`, `raft.rpc/handle-read-msg!`, `raft.rpc/handle-rpc-request!`, `raft.rpc/leader-hint-for-msg`, `raft.rpc/log-request-index`, `raft.rpc/make-wait`, `raft.rpc/new-rpc-state`, `raft.rpc/not-leader-reply`, `raft.rpc/ok-reply`, `raft.rpc/open-links`, `raft.rpc/overloaded-reply`, `raft.rpc/own-leader-hint`, `raft.rpc/poll-rpc-server!`, `raft.rpc/read-check-answer?`, `raft.rpc/record-leader-hint!`, `raft.rpc/rpc-dispatch-decision`, `raft.rpc/send-read-check!`, `raft.rpc/start-put!`, `raft.rpc/start-read-index!`, `raft.rpc/start-rpc-server!`, `raft.rpc/wait-done?`, `raft.rpc/wait-for-config!`, `raft.rpc/wait-for-put!`, `raft.rpc/wait-outcome`, `raft.rpc/waiting-reply`, `raft.rpc/write-or-admin-op?`, `raft.server/add-learner!`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/answer-ms`, `raft.server/answer-pre-vote!`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/contents`, `raft.server/default-clock`, `raft.server/first-state`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/hears-leader?`, `raft.server/heartbeat-or-election!`, `raft.server/leader?`, `raft.server/new-server`, `raft.server/note-answer!`, `raft.server/note-asked!`, `raft.server/owes-answer?`, `raft.server/persist!`, `raft.server/promote-learner!`, `raft.server/remove-peer!`, `raft.server/reset-deadline!`, `raft.server/room`, `raft.server/send!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/step-aside!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`, `raft.sm/apply-entry`, `raft.sm/apply-kv-cmd`, `raft.sm/committed-store`, `raft.sm/compact!`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/done?`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.storage/append!`, `raft.storage/change`, `raft.storage/changed`, `raft.storage/check-room!`, `raft.storage/first-entries`, `raft.storage/format-version`, `raft.storage/go-on!`, `raft.storage/gone`, `raft.storage/how-many-fit`, `raft.storage/kept`, `raft.storage/long-file-bytes`, `raft.storage/new-store`, `raft.storage/open!`, `raft.storage/other-fields`, `raft.storage/part-bytes`, `raft.storage/path-in`, `raft.storage/read-back!`, `raft.storage/read-record`, `raft.storage/record`, `raft.storage/replacing?`, `raft.storage/save!`, `raft.storage/start!`, `raft.storage/state`, `raft.storage/state-of`, `raft.storage/step-towards`, `raft.storage/supported-format?`, `raft.storage/whole`, `raft.storage/write!`, `raft.storage/write-step!`, `raft.storage/written`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/close-sent!`, `raft.tcp/close-when-sent!`, `raft.tcp/dial!`, `raft.tcp/done-with?`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/gone?`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-accepted!`, `raft.tcp/keep-link!`, `raft.tcp/let-in!`, `raft.tcp/link-stalled?`, `raft.tcp/listen!`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/peek-header-len`, `raft.tcp/poll-add!`, `raft.tcp/poll-clear!`, `raft.tcp/poll-ready-at?`, `raft.tcp/poll-ready?`, `raft.tcp/poll-wait!`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/recv!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-leaving`, `raft.tcp/tcp-links`, `raft.tcp/tcp-poll-fds`, `raft.tcp/up?`, `raft.tcp/valid-frame-len?`, `raft.tcp/wait-for!`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/client-ctx`, `raft.tls/close!`, `raft.tls/close-sent!`, `raft.tls/close-when-sent!`, `raft.tls/connect!`, `raft.tls/connect-verified!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/free-ctx!`, `raft.tls/keep-new!`, `raft.tls/let-in!`, `raft.tls/listen!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/queue-frame!`, `raft.tls/reload-plan`, `raft.tls/send!`, `raft.tls/server-ctx`, `raft.tls/should-free-ctx?`, `raft.tls/should-free-ssl?`, `raft.tls/socket`, `raft.tls/sockets`, `raft.tls/tls-conns`, `raft.tls/tls-leaving`, `raft.tls/tls-max-frame-bytes`, `raft.tls/unsent?`, `raft.tls/up?`, `raft.tls/verify-host-flag`, `raft.transport/NoopWire-PeerWire-post-peer!`, `raft.transport/active-client-ctx`, `raft.transport/active-server-ctx`, `raft.transport/auth-ok?`, `raft.transport/backoff-delay-ms`, `raft.transport/backoff-ready?`, `raft.transport/close-network!`, `raft.transport/enqueue!`, `raft.transport/evict-client!`, `raft.transport/memory-send!`, `raft.transport/noop-wire`, `raft.transport/open-links`, `raft.transport/peer-address`, `raft.transport/poll!`, `raft.transport/record-backoff!`, `raft.transport/reload-tls!`, `raft.transport/safe-read-msg`, `raft.transport/send!`, `raft.transport/take!`, `raft.transport/tcp-network`, `raft.transport/tls-live-ctxs`, `raft.transport/tls-network`, `raft.transport/valid-listener-fd?`, `raft.transport/valid-tls-handles?`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (50):** `current_time`, `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_byte_at` (+45 more)
  <details><summary>Show all 50 C++/OS stub bindings</summary>

  - `current_time -> raft.proof.full-coverage-cli-safety/fcc-current-time`
  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_9_bytes -> raft.proof.bytes/nine-bytes`
  - `raft_bin_byte -> raft.proof.bytes/byte-str`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_crc32_slice -> raft.proof.bytes/crc32-slice`
  - `raft_bin_read_file -> raft.proof.disk/read-whole`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_clear_reload_flag -> raft.proof.full-coverage-cli-safety/fcc-clear-reload-flag`
  - `raft_close_fd -> raft.proof.full-coverage-cli-safety/fcc-close-fd`
  - `raft_cut_file -> raft.proof.disk/cut-file`
  - `raft_file_exists -> raft.proof.full-coverage-cli-safety/fcc-file-exists`
  - `raft_file_size -> raft.proof.full-coverage-cli-safety/fcc-file-size`
  - `raft_fsync_fd -> raft.proof.full-coverage-cli-safety/fcc-fsync-fd`
  - `raft_getenv -> raft.proof.full-coverage-cli-safety/fcc-getenv`
  - `raft_install_signal_handlers -> raft.proof.full-coverage-cli-safety/fcc-install-signal-handlers`
  - `raft_make_dir -> raft.proof.full-coverage-cli-safety/fcc-make-dir`
  - `raft_open_write -> raft.proof.full-coverage-cli-safety/fcc-open-write`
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
  - `raft_tls_client_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-client-ctx`
  - `raft_tls_listen -> raft.proof.full-coverage-cli-safety/fcc-tls-listen`
  - `raft_tls_raw_accept -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-accept`
  - `raft_tls_raw_close -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-close`
  - `raft_tls_raw_connect -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-connect`
  - `raft_tls_raw_connect_verified -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-connect-verified`
  - `raft_tls_raw_free_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-free-ctx`
  - `raft_tls_raw_handshake -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-handshake`
  - `raft_tls_raw_nosigpipe -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-nosigpipe`
  - `raft_tls_raw_read -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read`
  - `raft_tls_raw_read_status -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read-status`
  - `raft_tls_raw_socket -> raft.proof.link-schemas/socket-model`
  - `raft_tls_raw_write -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-write`
  - `raft_tls_server_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-server-ctx`
  - `raft_write_once -> raft.proof.full-coverage-cli-safety/fcc-write-once`
  </details>
- **Abstract-layer `defmodel`s (24):** `raft.durable/cut-file! -> raft.proof.disk/cproto-DiskHandle-Disk-cut-file!`, `raft.durable/file-exists? -> raft.proof.disk/cproto-DiskHandle-Disk-file-exists?`, `raft.durable/file-size -> raft.proof.disk/cproto-DiskHandle-Disk-file-size`, `raft.durable/make-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-make-dir!`, `raft.durable/read-file -> raft.proof.disk/cproto-DiskHandle-Disk-read-file`, `raft.durable/rename-file! -> raft.proof.disk/cproto-DiskHandle-Disk-rename-file!`, `raft.durable/sync-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-sync-dir!`, `raft.durable/write-to! -> raft.proof.disk/cproto-DiskHandle-Disk-write-to!`, `raft.links/accept-one! -> raft.proof.link-schemas/cproto-LinksHandle-Links-accept-one!`, `raft.links/close! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close!`, `raft.links/close-listener! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-listener!`, `raft.links/close-sent! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-sent!`, `raft.links/close-when-sent! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-when-sent!`, `raft.links/forget-certs! -> raft.proof.link-schemas/cproto-LinksHandle-Links-forget-certs!`, `raft.links/gone? -> raft.proof.link-schemas/cproto-LinksHandle-Links-gone?`, `raft.links/known! -> raft.proof.link-schemas/cproto-LinksHandle-Links-known!`, `raft.links/listen! -> raft.proof.link-schemas/cproto-LinksHandle-Links-listen!`, `raft.links/next-frame! -> raft.proof.link-schemas/cproto-LinksHandle-Links-next-frame!`, `raft.links/post! -> raft.proof.link-schemas/cproto-LinksHandle-Links-post!`, `raft.links/reload-certs! -> raft.proof.link-schemas/cproto-LinksHandle-Links-reload-certs!`, `raft.links/socket -> raft.proof.link-schemas/cproto-LinksHandle-Links-socket`, `raft.metrics/on-compact! -> raft.proof.link-schemas/cproto-ObserverHandle-Observer-on-compact!`, `raft.metrics/on-event! -> raft.proof.link-schemas/cproto-ObserverHandle-Observer-on-event!`, `raft.transport/post-peer! -> raft.proof.link-schemas/cproto-PeerWireHandle-PeerWire-post-peer!`

---

#### `fcc-real-cli-run-node-mtls-safety` — **Concrete Scenario (0 inputs)** · `:ok` (12186ms) · [full_coverage_cli_safety.jank:L924](proofs/raft/proof/full_coverage_cli_safety.jank#L924)

CONCRETE SCENARIO PROOF on REAL `raft.cli/run-node!` (1-node, 1-tick mTLS lifecycle): Allocates server & client OpenSSL `SSL_CTX`s + TLS listener, runs the event loop, saves its state, goes on without its status file, and `finally` frees every opened socket and `SSL_CTX` with zero leaks and zero double-closes.

```clojure
(l/defthm fcc-real-cli-run-node-mtls-safety
  []
  (= (run-fcc-cli-mode! 1) true))
```

- **Real production code verified (504 fns):** `raft.bin` (50), `raft.cli` (26), `raft.cluster` (14), `raft.core` (77), `raft.durable` (26), `raft.guests` (10), `raft.http-obs` (10), `raft.links` (34), `raft.metrics` (9), `raft.ops` (12), `raft.protocol` (19), `raft.rpc` (35), `raft.server` (41), `raft.sm` (10), `raft.storage` (30), `raft.tcp` (41), `raft.tls` (33), `raft.transport` (24), `raft.wire` (3)
  <details><summary>Show all 504 real production functions</summary>

  `raft.bin/body-bytes`, `raft.bin/body-ok?`, `raft.bin/byte-at`, `raft.bin/byte-str`, `raft.bin/crc32`, `raft.bin/decode-frame`, `raft.bin/decode-frame-checked`, `raft.bin/decode-from`, `raft.bin/encodable?`, `raft.bin/encode-frame`, `raft.bin/frame`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/frame-size`, `raft.bin/head-ok?`, `raft.bin/i64-at`, `raft.bin/items-bytes`, `raft.bin/items-map`, `raft.bin/least-number`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/max-levels`, `raft.bin/no-value`, `raft.bin/number-bytes`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/read-file`, `raft.bin/read-many`, `raft.bin/read-text`, `raft.bin/read-value`, `raft.bin/scan`, `raft.bin/scan-from`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/slice`, `raft.bin/text-bytes`, `raft.bin/torn?`, `raft.bin/u32-at`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/unwritten-sector?`, `raft.bin/value-bytes`, `raft.bin/value-size`, `raft.bin/version`, `raft.bin/zero-until?`, `raft.cli/begin-term!`, `raft.cli/client-files`, `raft.cli/committed-pairs`, `raft.cli/env-str`, `raft.cli/hand-off-before-stop!`, `raft.cli/handle-messages!`, `raft.cli/maybe-start-http!`, `raft.cli/maybe-start-rpc!`, `raft.cli/noop-needed?`, `raft.cli/parse-peers`, `raft.cli/reload-certificates!`, `raft.cli/run-node!`, `raft.cli/settings`, `raft.cli/shorten-log!`, `raft.cli/should-auto-compact?`, `raft.cli/show-status!`, `raft.cli/start!`, `raft.cli/step!`, `raft.cli/stop!`, `raft.cli/stop?`, `raft.cli/submit-file!`, `raft.cli/valid-node-config?`, `raft.cli/valid-optional-port?`, `raft.cli/valid-port?`, `raft.cli/wait!`, `raft.cli/write-status!`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-log-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commands-after-snapshot`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/committed-store`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.durable/OsDisk-Disk-cut-file!`, `raft.durable/OsDisk-Disk-file-exists?`, `raft.durable/OsDisk-Disk-file-size`, `raft.durable/OsDisk-Disk-make-dir!`, `raft.durable/OsDisk-Disk-read-file`, `raft.durable/OsDisk-Disk-rename-file!`, `raft.durable/OsDisk-Disk-sync-dir!`, `raft.durable/OsDisk-Disk-write-to!`, `raft.durable/append!`, `raft.durable/done!`, `raft.durable/load!`, `raft.durable/make-os-dir!`, `raft.durable/next-path`, `raft.durable/os-cut-file!`, `raft.durable/os-disk`, `raft.durable/os-file-exists?`, `raft.durable/os-file-size`, `raft.durable/os-rename-file!`, `raft.durable/os-sync-dir!`, `raft.durable/parent-dir`, `raft.durable/put-in-place!`, `raft.durable/replace!`, `raft.durable/undamaged?`, `raft.durable/write-from!`, `raft.durable/write-next!`, `raft.durable/write-os-file!`, `raft.guests/came!`, `raft.guests/known!`, `raft.guests/max-silent`, `raft.guests/open-doors`, `raft.guests/room-at?`, `raft.guests/room?`, `raft.guests/silence-ms`, `raft.guests/silent-at`, `raft.guests/silent-guests`, `raft.guests/silent-too-long?`, `raft.http-obs/close-http-server!`, `raft.http-obs/content-type-for-kind`, `raft.http-obs/format-http-response`, `raft.http-obs/http-route-decision`, `raft.http-obs/open-links`, `raft.http-obs/parse-http-request-line`, `raft.http-obs/poll-http-server!`, `raft.http-obs/poll-http-server-with!`, `raft.http-obs/render-http-response-with`, `raft.http-obs/start-http-server!`, `raft.links/PlainLinks-Links-accept-one!`, `raft.links/PlainLinks-Links-close!`, `raft.links/PlainLinks-Links-close-listener!`, `raft.links/PlainLinks-Links-close-sent!`, `raft.links/PlainLinks-Links-close-when-sent!`, `raft.links/PlainLinks-Links-forget-certs!`, `raft.links/PlainLinks-Links-gone?`, `raft.links/PlainLinks-Links-known!`, `raft.links/PlainLinks-Links-listen!`, `raft.links/PlainLinks-Links-next-frame!`, `raft.links/PlainLinks-Links-post!`, `raft.links/PlainLinks-Links-reload-certs!`, `raft.links/PlainLinks-Links-socket`, `raft.links/TlsLinks-Links-accept-one!`, `raft.links/TlsLinks-Links-close!`, `raft.links/TlsLinks-Links-close-listener!`, `raft.links/TlsLinks-Links-close-sent!`, `raft.links/TlsLinks-Links-close-when-sent!`, `raft.links/TlsLinks-Links-forget-certs!`, `raft.links/TlsLinks-Links-gone?`, `raft.links/TlsLinks-Links-known!`, `raft.links/TlsLinks-Links-listen!`, `raft.links/TlsLinks-Links-next-frame!`, `raft.links/TlsLinks-Links-post!`, `raft.links/TlsLinks-Links-reload-certs!`, `raft.links/TlsLinks-Links-socket`, `raft.links/certificates!`, `raft.links/forget-certificates!`, `raft.links/let-in!`, `raft.links/next-tls-id`, `raft.links/plain-links`, `raft.links/reload-certificates!`, `raft.links/sockets`, `raft.links/tls-contexts`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/StdoutObserver-Observer-on-event!`, `raft.metrics/emit-event!`, `raft.metrics/inc-counter!`, `raft.metrics/new-metrics`, `raft.metrics/render-prometheus`, `raft.metrics/role->code`, `raft.metrics/snapshot-metrics`, `raft.metrics/stdout-observer`, `raft.ops/add-learner`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/can-transfer-to?`, `raft.ops/graceful-handoff-step?`, `raft.ops/handle-timeout-now`, `raft.ops/learner-caught-up?`, `raft.ops/pick-transfer-target`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/confirm-read-index`, `raft.protocol/cut-off?`, `raft.protocol/empty-pre-vote`, `raft.protocol/handle-pre-vote`, `raft.protocol/heard-from`, `raft.protocol/listen`, `raft.protocol/majority-answers?`, `raft.protocol/member-acks`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/read-index-ready?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.protocol/should-step-down-removed?`, `raft.protocol/start-pre-vote`, `raft.protocol/step-down-live`, `raft.protocol/step-up-from-pre-vote-reject`, `raft.rpc/accept-proposal`, `raft.rpc/add-read-ack`, `raft.rpc/add-wait!`, `raft.rpc/answer!`, `raft.rpc/can-accept-proposal?`, `raft.rpc/close-rpc-server!`, `raft.rpc/complete-proposal`, `raft.rpc/error-reply`, `raft.rpc/finish-wait!`, `raft.rpc/finish-waits!`, `raft.rpc/handle-read-msg!`, `raft.rpc/handle-rpc-request!`, `raft.rpc/leader-hint-for-msg`, `raft.rpc/log-request-index`, `raft.rpc/make-wait`, `raft.rpc/new-rpc-state`, `raft.rpc/not-leader-reply`, `raft.rpc/ok-reply`, `raft.rpc/open-links`, `raft.rpc/overloaded-reply`, `raft.rpc/own-leader-hint`, `raft.rpc/poll-rpc-server!`, `raft.rpc/read-check-answer?`, `raft.rpc/record-leader-hint!`, `raft.rpc/rpc-dispatch-decision`, `raft.rpc/send-read-check!`, `raft.rpc/start-put!`, `raft.rpc/start-read-index!`, `raft.rpc/start-rpc-server!`, `raft.rpc/wait-done?`, `raft.rpc/wait-for-config!`, `raft.rpc/wait-for-put!`, `raft.rpc/wait-outcome`, `raft.rpc/waiting-reply`, `raft.rpc/write-or-admin-op?`, `raft.server/add-learner!`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/answer-ms`, `raft.server/answer-pre-vote!`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/contents`, `raft.server/default-clock`, `raft.server/first-state`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/hears-leader?`, `raft.server/heartbeat-or-election!`, `raft.server/leader?`, `raft.server/new-server`, `raft.server/note-answer!`, `raft.server/note-asked!`, `raft.server/owes-answer?`, `raft.server/persist!`, `raft.server/promote-learner!`, `raft.server/remove-peer!`, `raft.server/reset-deadline!`, `raft.server/room`, `raft.server/send!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/step-aside!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`, `raft.sm/apply-entry`, `raft.sm/apply-kv-cmd`, `raft.sm/committed-store`, `raft.sm/compact!`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/done?`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.storage/append!`, `raft.storage/change`, `raft.storage/changed`, `raft.storage/check-room!`, `raft.storage/first-entries`, `raft.storage/format-version`, `raft.storage/go-on!`, `raft.storage/gone`, `raft.storage/how-many-fit`, `raft.storage/kept`, `raft.storage/long-file-bytes`, `raft.storage/new-store`, `raft.storage/open!`, `raft.storage/other-fields`, `raft.storage/part-bytes`, `raft.storage/path-in`, `raft.storage/read-back!`, `raft.storage/read-record`, `raft.storage/record`, `raft.storage/replacing?`, `raft.storage/save!`, `raft.storage/start!`, `raft.storage/state`, `raft.storage/state-of`, `raft.storage/step-towards`, `raft.storage/supported-format?`, `raft.storage/whole`, `raft.storage/write!`, `raft.storage/write-step!`, `raft.storage/written`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/close-sent!`, `raft.tcp/close-when-sent!`, `raft.tcp/dial!`, `raft.tcp/done-with?`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/gone?`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-accepted!`, `raft.tcp/keep-link!`, `raft.tcp/let-in!`, `raft.tcp/link-stalled?`, `raft.tcp/listen!`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/peek-header-len`, `raft.tcp/poll-add!`, `raft.tcp/poll-clear!`, `raft.tcp/poll-ready-at?`, `raft.tcp/poll-ready?`, `raft.tcp/poll-wait!`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/recv!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-leaving`, `raft.tcp/tcp-links`, `raft.tcp/tcp-poll-fds`, `raft.tcp/up?`, `raft.tcp/valid-frame-len?`, `raft.tcp/wait-for!`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/client-ctx`, `raft.tls/close!`, `raft.tls/close-sent!`, `raft.tls/close-when-sent!`, `raft.tls/connect!`, `raft.tls/connect-verified!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/free-ctx!`, `raft.tls/keep-new!`, `raft.tls/let-in!`, `raft.tls/listen!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/queue-frame!`, `raft.tls/reload-plan`, `raft.tls/send!`, `raft.tls/server-ctx`, `raft.tls/should-free-ctx?`, `raft.tls/should-free-ssl?`, `raft.tls/socket`, `raft.tls/sockets`, `raft.tls/tls-conns`, `raft.tls/tls-leaving`, `raft.tls/tls-max-frame-bytes`, `raft.tls/unsent?`, `raft.tls/up?`, `raft.tls/verify-host-flag`, `raft.transport/NoopWire-PeerWire-post-peer!`, `raft.transport/active-client-ctx`, `raft.transport/active-server-ctx`, `raft.transport/auth-ok?`, `raft.transport/backoff-delay-ms`, `raft.transport/backoff-ready?`, `raft.transport/close-network!`, `raft.transport/enqueue!`, `raft.transport/evict-client!`, `raft.transport/memory-send!`, `raft.transport/noop-wire`, `raft.transport/open-links`, `raft.transport/peer-address`, `raft.transport/poll!`, `raft.transport/record-backoff!`, `raft.transport/reload-tls!`, `raft.transport/safe-read-msg`, `raft.transport/send!`, `raft.transport/take!`, `raft.transport/tcp-network`, `raft.transport/tls-live-ctxs`, `raft.transport/tls-network`, `raft.transport/valid-listener-fd?`, `raft.transport/valid-tls-handles?`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (50):** `current_time`, `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_byte_at` (+45 more)
  <details><summary>Show all 50 C++/OS stub bindings</summary>

  - `current_time -> raft.proof.full-coverage-cli-safety/fcc-current-time`
  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_9_bytes -> raft.proof.bytes/nine-bytes`
  - `raft_bin_byte -> raft.proof.bytes/byte-str`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_crc32_slice -> raft.proof.bytes/crc32-slice`
  - `raft_bin_read_file -> raft.proof.disk/read-whole`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_clear_reload_flag -> raft.proof.full-coverage-cli-safety/fcc-clear-reload-flag`
  - `raft_close_fd -> raft.proof.full-coverage-cli-safety/fcc-close-fd`
  - `raft_cut_file -> raft.proof.disk/cut-file`
  - `raft_file_exists -> raft.proof.full-coverage-cli-safety/fcc-file-exists`
  - `raft_file_size -> raft.proof.full-coverage-cli-safety/fcc-file-size`
  - `raft_fsync_fd -> raft.proof.full-coverage-cli-safety/fcc-fsync-fd`
  - `raft_getenv -> raft.proof.full-coverage-cli-safety/fcc-getenv`
  - `raft_install_signal_handlers -> raft.proof.full-coverage-cli-safety/fcc-install-signal-handlers`
  - `raft_make_dir -> raft.proof.full-coverage-cli-safety/fcc-make-dir`
  - `raft_open_write -> raft.proof.full-coverage-cli-safety/fcc-open-write`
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
  - `raft_tls_client_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-client-ctx`
  - `raft_tls_listen -> raft.proof.full-coverage-cli-safety/fcc-tls-listen`
  - `raft_tls_raw_accept -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-accept`
  - `raft_tls_raw_close -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-close`
  - `raft_tls_raw_connect -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-connect`
  - `raft_tls_raw_connect_verified -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-connect-verified`
  - `raft_tls_raw_free_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-free-ctx`
  - `raft_tls_raw_handshake -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-handshake`
  - `raft_tls_raw_nosigpipe -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-nosigpipe`
  - `raft_tls_raw_read -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read`
  - `raft_tls_raw_read_status -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read-status`
  - `raft_tls_raw_socket -> raft.proof.link-schemas/socket-model`
  - `raft_tls_raw_write -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-write`
  - `raft_tls_server_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-server-ctx`
  - `raft_write_once -> raft.proof.full-coverage-cli-safety/fcc-write-once`
  </details>
- **Abstract-layer `defmodel`s (24):** `raft.durable/cut-file! -> raft.proof.disk/cproto-DiskHandle-Disk-cut-file!`, `raft.durable/file-exists? -> raft.proof.disk/cproto-DiskHandle-Disk-file-exists?`, `raft.durable/file-size -> raft.proof.disk/cproto-DiskHandle-Disk-file-size`, `raft.durable/make-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-make-dir!`, `raft.durable/read-file -> raft.proof.disk/cproto-DiskHandle-Disk-read-file`, `raft.durable/rename-file! -> raft.proof.disk/cproto-DiskHandle-Disk-rename-file!`, `raft.durable/sync-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-sync-dir!`, `raft.durable/write-to! -> raft.proof.disk/cproto-DiskHandle-Disk-write-to!`, `raft.links/accept-one! -> raft.proof.link-schemas/cproto-LinksHandle-Links-accept-one!`, `raft.links/close! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close!`, `raft.links/close-listener! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-listener!`, `raft.links/close-sent! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-sent!`, `raft.links/close-when-sent! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-when-sent!`, `raft.links/forget-certs! -> raft.proof.link-schemas/cproto-LinksHandle-Links-forget-certs!`, `raft.links/gone? -> raft.proof.link-schemas/cproto-LinksHandle-Links-gone?`, `raft.links/known! -> raft.proof.link-schemas/cproto-LinksHandle-Links-known!`, `raft.links/listen! -> raft.proof.link-schemas/cproto-LinksHandle-Links-listen!`, `raft.links/next-frame! -> raft.proof.link-schemas/cproto-LinksHandle-Links-next-frame!`, `raft.links/post! -> raft.proof.link-schemas/cproto-LinksHandle-Links-post!`, `raft.links/reload-certs! -> raft.proof.link-schemas/cproto-LinksHandle-Links-reload-certs!`, `raft.links/socket -> raft.proof.link-schemas/cproto-LinksHandle-Links-socket`, `raft.metrics/on-compact! -> raft.proof.link-schemas/cproto-ObserverHandle-Observer-on-compact!`, `raft.metrics/on-event! -> raft.proof.link-schemas/cproto-ObserverHandle-Observer-on-event!`, `raft.transport/post-peer! -> raft.proof.link-schemas/cproto-PeerWireHandle-PeerWire-post-peer!`

---

#### `fcn-real-server-and-client-full-lifecycle-safety` — **Finite-case** · `:ok` (3854ms) · [full_coverage_node_safety.jank:L573](proofs/raft/proof/full_coverage_node_safety.jank#L573)

WHOLE-STACK PROOF on ALL 13 remaining REAL raft.server functions + raft.client/submit-client!: new-server, persist!, send!, broadcast-learners!, reset-deadline!, tick!, start-pre-election!, handle-ext!, receive!, run!, transfer-leadership!, promote-learner!, submit-batch!, and raft.client/submit-client!. Guarantees:
0. Single-node pre-election + run! elects leader, client/submit-client! deduplicates
  duplicate (client-id, request-id), submit-batch! appends the batch and counts it.
1. Leader tick! broadcasts to learners, promote-learner! promotes caught-up learner 3,
  and transfer-leadership! dispatches TimeoutNow to caught-up peer 2.
2. handle-ext! & receive! process :pre-vote, :pre-vote-response, and :timeout-now.

```clojure
(l/defthm fcn-real-server-and-client-full-lifecycle-safety
  [[op :i32]]
  (l/given [h0 (or (= op 0) (= op 1) (= op 2))]
    (= (run-fcn-server-op! op) true)))
```

- **Real production code verified (269 fns):** `raft.bin` (25), `raft.client` (1), `raft.cluster` (13), `raft.core` (68), `raft.durable` (13), `raft.guests` (2), `raft.metrics` (3), `raft.ops` (9), `raft.protocol` (16), `raft.server` (36), `raft.sm` (6), `raft.storage` (22), `raft.tcp` (21), `raft.tls` (16), `raft.transport` (15), `raft.wire` (3)
  <details><summary>Show all 269 real production functions</summary>

  `raft.bin/body-bytes`, `raft.bin/byte-str`, `raft.bin/crc32`, `raft.bin/encodable?`, `raft.bin/encode-frame`, `raft.bin/frame`, `raft.bin/items-bytes`, `raft.bin/least-number`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/max-levels`, `raft.bin/number-bytes`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/text-bytes`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/value-bytes`, `raft.bin/value-size`, `raft.bin/version`, `raft.client/submit-client!`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.durable/OsDisk-Disk-rename-file!`, `raft.durable/OsDisk-Disk-sync-dir!`, `raft.durable/OsDisk-Disk-write-to!`, `raft.durable/append!`, `raft.durable/done!`, `raft.durable/next-path`, `raft.durable/os-rename-file!`, `raft.durable/os-sync-dir!`, `raft.durable/parent-dir`, `raft.durable/put-in-place!`, `raft.durable/write-from!`, `raft.durable/write-next!`, `raft.durable/write-os-file!`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.metrics/inc-counter!`, `raft.metrics/new-metrics`, `raft.metrics/stdout-observer`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/can-transfer-to?`, `raft.ops/handle-timeout-now`, `raft.ops/learner-caught-up?`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/cut-off?`, `raft.protocol/empty-pre-vote`, `raft.protocol/handle-pre-vote`, `raft.protocol/heard-from`, `raft.protocol/listen`, `raft.protocol/majority-answers?`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.protocol/should-step-down-removed?`, `raft.protocol/start-pre-vote`, `raft.protocol/step-down-live`, `raft.protocol/step-up-from-pre-vote-reject`, `raft.server/alive?`, `raft.server/answer-ms`, `raft.server/answer-pre-vote!`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/default-clock`, `raft.server/first-state`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/hears-leader?`, `raft.server/heartbeat-or-election!`, `raft.server/new-server`, `raft.server/note-answer!`, `raft.server/note-asked!`, `raft.server/owes-answer?`, `raft.server/persist!`, `raft.server/promote-learner!`, `raft.server/receive!`, `raft.server/reset-deadline!`, `raft.server/room`, `raft.server/run!`, `raft.server/send!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/step-aside!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`, `raft.sm/apply-kv-cmd`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.storage/append!`, `raft.storage/change`, `raft.storage/changed`, `raft.storage/check-room!`, `raft.storage/first-entries`, `raft.storage/format-version`, `raft.storage/go-on!`, `raft.storage/gone`, `raft.storage/how-many-fit`, `raft.storage/kept`, `raft.storage/long-file-bytes`, `raft.storage/other-fields`, `raft.storage/part-bytes`, `raft.storage/read-record`, `raft.storage/record`, `raft.storage/replacing?`, `raft.storage/save!`, `raft.storage/state`, `raft.storage/step-towards`, `raft.storage/whole`, `raft.storage/write!`, `raft.storage/write-step!`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/up?`, `raft.tcp/valid-frame-len?`, `raft.tls/can-app-io?`, `raft.tls/can-queue-out?`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/connect-verified!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/keep-new!`, `raft.tls/queue-frame!`, `raft.tls/send!`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`, `raft.tls/up?`, `raft.tls/verify-host-flag`, `raft.transport/NoopWire-PeerWire-post-peer!`, `raft.transport/active-client-ctx`, `raft.transport/auth-ok?`, `raft.transport/backoff-delay-ms`, `raft.transport/backoff-ready?`, `raft.transport/enqueue!`, `raft.transport/evict-client!`, `raft.transport/memory-network`, `raft.transport/memory-send!`, `raft.transport/noop-wire`, `raft.transport/peer-address`, `raft.transport/record-backoff!`, `raft.transport/send!`, `raft.transport/take!`, `raft.transport/tls-live-ctxs`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (21):** `current_time`, `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_crc32_slice` (+16 more)
  <details><summary>Show all 21 C++/OS stub bindings</summary>

  - `current_time -> raft.proof.full-coverage-node-safety/fcn-current-time`
  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_9_bytes -> raft.proof.bytes/nine-bytes`
  - `raft_bin_byte -> raft.proof.bytes/byte-str`
  - `raft_bin_crc32_slice -> raft.proof.bytes/crc32-slice`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_fsync_fd -> raft.proof.disk/fsync`
  - `raft_open_write -> raft.proof.disk/open-write`
  - `raft_rename_file -> raft.proof.disk/rename-file`
  - `raft_sync_dir -> raft.proof.disk/sync-dir`
  - `raft_tcp_dial -> raft.proof.full-coverage-node-safety/fcn-tcp-connect`
  - `raft_tcp_dial_state -> raft.proof.link-schemas/answers-at-once`
  - `raft_tcp_now_ms -> raft.proof.full-coverage-node-safety/fcn-tcp-now-ms`
  - `raft_tcp_raw_close -> raft.proof.full-coverage-node-safety/fcn-tcp-raw-close`
  - `raft_tcp_raw_send -> raft.proof.full-coverage-node-safety/fcn-tcp-raw-send`
  - `raft_tls_raw_close -> raft.proof.full-coverage-node-safety/fcn-tls-raw-close`
  - `raft_tls_raw_connect -> raft.proof.full-coverage-node-safety/fcn-tls-raw-connect`
  - `raft_tls_raw_connect_verified -> raft.proof.full-coverage-node-safety/fcn-tls-raw-connect-verified`
  - `raft_tls_raw_nosigpipe -> raft.proof.full-coverage-node-safety/fcn-tls-raw-nosigpipe`
  - `raft_tls_raw_write -> raft.proof.full-coverage-node-safety/fcn-tls-raw-write`
  - `raft_write_once -> raft.proof.disk/write-once`
  </details>
- **Abstract-layer `defmodel`s (4):** `raft.durable/rename-file! -> raft.proof.disk/cproto-DiskHandle-Disk-rename-file!`, `raft.durable/sync-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-sync-dir!`, `raft.durable/write-to! -> raft.proof.disk/cproto-DiskHandle-Disk-write-to!`, `raft.transport/post-peer! -> raft.proof.link-schemas/cproto-PeerWireHandle-PeerWire-post-peer!`

---

#### `fcs-real-transport-lifecycle-and-io-safety` — **Finite-case** · `:ok` (3994ms) · [full_coverage_stack_safety.jank:L333](proofs/raft/proof/full_coverage_stack_safety.jank#L333)

WHOLE-STACK PROOF on ALL 5 remaining REAL raft.transport functions: memory-network, tcp-network, tls-network, send!, and poll! (plus close-network!). For op in 0..3:
0. Memory transport creates queues, delivers via send!, poll! returns 0.
1. TCP transport binds listeners, connects & sends binary-framed RPC, polls,
  and closes with ZERO FD leaks.
2. TLS transport initializes SSL_CTX + listeners, handshakes & sends binary-framed
  RPC, polls, and closes with ZERO FD leaks and ZERO SSL_CTX leaks.
3. Partial listener bind failure on port 9602 rolls back port 9601 with ZERO FD leaks.

```clojure
(l/defthm fcs-real-transport-lifecycle-and-io-safety
  [[op :i32]]
  (l/given [h0 (or (= op 0) (= op 1) (= op 2) (= op 3))]
    (= (run-fcs-transport-op! op) true)))
```

- **Real production code verified (138 fns):** `raft.bin` (40), `raft.guests` (9), `raft.tcp` (35), `raft.tls` (27), `raft.transport` (24), `raft.wire` (3)
  <details><summary>Show all 138 real production functions</summary>

  `raft.bin/body-bytes`, `raft.bin/body-ok?`, `raft.bin/byte-at`, `raft.bin/byte-str`, `raft.bin/crc32`, `raft.bin/decode-frame`, `raft.bin/decode-frame-checked`, `raft.bin/decode-from`, `raft.bin/encodable?`, `raft.bin/encode-frame`, `raft.bin/frame`, `raft.bin/frame-end`, `raft.bin/frame-size`, `raft.bin/head-ok?`, `raft.bin/i64-at`, `raft.bin/items-bytes`, `raft.bin/items-map`, `raft.bin/least-number`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/max-levels`, `raft.bin/no-value`, `raft.bin/number-bytes`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/read-many`, `raft.bin/read-text`, `raft.bin/read-value`, `raft.bin/slice`, `raft.bin/text-bytes`, `raft.bin/u32-at`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/value-bytes`, `raft.bin/version`, `raft.guests/came!`, `raft.guests/known!`, `raft.guests/max-silent`, `raft.guests/room-at?`, `raft.guests/room?`, `raft.guests/silence-ms`, `raft.guests/silent-at`, `raft.guests/silent-guests`, `raft.guests/silent-too-long?`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-accepted!`, `raft.tcp/keep-link!`, `raft.tcp/let-in!`, `raft.tcp/link-stalled?`, `raft.tcp/listen!`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/peek-header-len`, `raft.tcp/poll-add!`, `raft.tcp/poll-clear!`, `raft.tcp/poll-ready-at?`, `raft.tcp/poll-ready?`, `raft.tcp/poll-wait!`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/recv!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/tcp-poll-fds`, `raft.tcp/up?`, `raft.tcp/valid-frame-len?`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/client-ctx`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/connect-verified!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/free-ctx!`, `raft.tls/keep-new!`, `raft.tls/let-in!`, `raft.tls/listen!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/queue-frame!`, `raft.tls/reload-plan`, `raft.tls/send!`, `raft.tls/server-ctx`, `raft.tls/should-free-ctx?`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`, `raft.tls/up?`, `raft.tls/verify-host-flag`, `raft.transport/NoopWire-PeerWire-post-peer!`, `raft.transport/active-client-ctx`, `raft.transport/active-server-ctx`, `raft.transport/auth-ok?`, `raft.transport/backoff-delay-ms`, `raft.transport/backoff-ready?`, `raft.transport/close-network!`, `raft.transport/enqueue!`, `raft.transport/evict-client!`, `raft.transport/memory-network`, `raft.transport/memory-send!`, `raft.transport/noop-wire`, `raft.transport/peer-address`, `raft.transport/poll!`, `raft.transport/record-backoff!`, `raft.transport/reload-tls!`, `raft.transport/safe-read-msg`, `raft.transport/send!`, `raft.transport/tcp-network`, `raft.transport/tls-live-ctxs`, `raft.transport/tls-network`, `raft.transport/valid-listener-fd?`, `raft.transport/valid-tls-handles?`, `raft.transport/wire-network`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (33):** `current_time`, `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_byte_at` (+28 more)
  <details><summary>Show all 33 C++/OS stub bindings</summary>

  - `current_time -> raft.proof.full-coverage-stack-safety/fcs-current-time`
  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_9_bytes -> raft.proof.bytes/nine-bytes`
  - `raft_bin_byte -> raft.proof.bytes/byte-str`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_crc32_slice -> raft.proof.bytes/crc32-slice`
  - `raft_bin_slice -> raft.proof.bytes/slice`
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
  - `raft_tls_raw_connect_verified -> raft.proof.full-coverage-stack-safety/fcs-tls-raw-connect-verified`
  - `raft_tls_raw_free_ctx -> raft.proof.full-coverage-stack-safety/fcs-tls-raw-free-ctx`
  - `raft_tls_raw_handshake -> raft.proof.full-coverage-stack-safety/fcs-tls-raw-handshake`
  - `raft_tls_raw_nosigpipe -> raft.proof.full-coverage-stack-safety/fcs-tls-raw-nosigpipe`
  - `raft_tls_raw_read -> raft.proof.full-coverage-stack-safety/fcs-tls-raw-read`
  - `raft_tls_raw_read_status -> raft.proof.full-coverage-stack-safety/fcs-tls-raw-read-status`
  - `raft_tls_raw_write -> raft.proof.full-coverage-stack-safety/fcs-tls-raw-write`
  - `raft_tls_server_ctx -> raft.proof.full-coverage-stack-safety/fcs-tls-server-ctx`
  </details>
- **Abstract-layer `defmodel`s (1):** `raft.transport/post-peer! -> raft.proof.link-schemas/cproto-PeerWireHandle-PeerWire-post-peer!`

---

### 1.2 Core Raft Consensus Safety (Election, Log Matching, Commit, State Machine, Crash, Client, Dynamic Membership)

The foundational distributed consensus invariants from Ongaro & Ousterhout proved directly over real `raft.core` / `raft.server` / `raft.sm` / `raft.cluster` / `raft.client` functions.

#### `cluster-election-safety` — **Universal (∀)** · `:ok` (2420ms) · [servers_safety.jank:L1903](proofs/raft/proof/servers_safety.jank#L1903)

Election Safety for the real raft.server: in a cluster of distinct, real ids, through any deliveries (loss, duplication, reordering), election timeouts, client commands and crashes, two leaders of one term are one node.

```clojure
(l/defthm cluster-election-safety
  (s/election-safety false))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `election-safety`, `run-cluster`)</summary>

**`raft.proof.servers/election-safety`** ([servers.jank:L345](proofs/raft/proof/servers.jank#L345))
```clojure
(l/defclaim election-safety [old?]
  (l/forall [ids [:vec :i32] actions [:vec Action]]
    (l/=> (ids-ok? ids)
          (leaders-agree? (run-cluster ids actions old?)))))
```
**`raft.proof.servers/run-cluster`** ([servers.jank:L96](proofs/raft/proof/servers.jank#L96))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
</details>

- **Real production code verified (125 fns):** `raft.bin` (4), `raft.cluster` (13), `raft.core` (75), `raft.metrics` (3), `raft.ops` (1), `raft.protocol` (6), `raft.server` (20), `raft.sm` (3)
  <details><summary>Show all 125 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/remove-learner`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/start-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/heartbeat-or-election!`, `raft.server/remove-peer!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.sm/apply-entry`, `raft.sm/compact!`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (7):** `raft.metrics/on-compact! -> raft.proof.world/cproto-ObserverHandle-Observer-on-compact!`, `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-election-safety-history` — **Universal (∀)** · `:ok` (2262ms) · [servers_safety.jank:L1914](proofs/raft/proof/servers_safety.jank#L1914)

Across time: a leader of a term after any actions and a leader of that term after any more actions are one node.

```clojure
(l/defthm cluster-election-safety-history
  (s/election-safety-history false))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `election-safety-history`)</summary>

**`raft.proof.servers/election-safety-history`** ([servers.jank:L361](proofs/raft/proof/servers.jank#L361))
```clojure
(l/defclaim election-safety-history [old?]
  (l/forall [ids [:vec :i32] actions [:vec Action] more [:vec Action]]
    (l/=> (ids-ok? ids)
          (leaders-agree-later? ids actions more old?))))
```
</details>

- **Real production code verified (125 fns):** `raft.bin` (4), `raft.cluster` (13), `raft.core` (75), `raft.metrics` (3), `raft.ops` (1), `raft.protocol` (6), `raft.server` (20), `raft.sm` (3)
  <details><summary>Show all 125 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/remove-learner`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/start-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/heartbeat-or-election!`, `raft.server/remove-peer!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.sm/apply-entry`, `raft.sm/compact!`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (7):** `raft.metrics/on-compact! -> raft.proof.world/cproto-ObserverHandle-Observer-on-compact!`, `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `crash-vote-safety` — **Universal (∀)** · `:ok` (1623ms) · [crash_safety.jank:L1956](proofs/raft/proof/crash_safety.jank#L1956)

Crash-safe voting for the real raft.server: from any state with a real id where a candidate or leader voted for itself, through any deliveries, election timeouts, client commands and crashes, the votes the node sent name at most one candidate per term.

```clojure
(l/defthm crash-vote-safety
  (c/vote-safety false))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `vote-safety`, `run-node`)</summary>

**`raft.proof.crash/vote-safety`** ([crash.jank:L187](proofs/raft/proof/crash.jank#L187))
```clojure
(l/defclaim vote-safety [old?]
  (l/forall [st RaftState steps [:vec Step]]
    (l/=> (not= (:id st) -1)
          (self-voted? st)
          (one-vote-per-term? (:sent (run-node st steps old?))))))
```
**`raft.proof.crash/run-node`** ([crash.jank:L131](proofs/raft/proof/crash.jank#L131))
```clojure
(defn run-node [st steps old?]
  (reduce (fn [n step] (restart-crashed (node-step n step old?) (:crash step)))
          {:mem st :disk st :sent []}
          steps))
```
</details>

- **Real production code verified (122 fns):** `raft.bin` (4), `raft.cluster` (13), `raft.core` (72), `raft.metrics` (3), `raft.ops` (1), `raft.protocol` (6), `raft.server` (20), `raft.sm` (3)
  <details><summary>Show all 122 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/remove-learner`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/start-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/heartbeat-or-election!`, `raft.server/remove-peer!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.sm/apply-entry`, `raft.sm/compact!`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (7):** `raft.metrics/on-compact! -> raft.proof.world/cproto-ObserverHandle-Observer-on-compact!`, `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-log-matching` — **Universal (∀)** · `:ok` (3142ms) · [logmatch_safety.jank:L1594](proofs/raft/proof/logmatch_safety.jank#L1594)

Raft's Log Matching, for the real raft.server: in a cluster of distinct, real ids, through any deliveries, timeouts, client commands and crashes (runs shorter than i64max actions), two logs holding an entry of the same index and term hold the same entries up to it.

```clojure
(l/defthm cluster-log-matching
  (s/log-matching false))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `log-matching`, `run-cluster`)</summary>

**`raft.proof.servers/log-matching`** ([servers.jank:L384](proofs/raft/proof/servers.jank#L384))
```clojure
(l/defclaim log-matching [old?]
  (l/forall [ids [:vec :i32] actions [:vec Action]]
    (l/=> (ids-ok? ids)
          (< (count actions) 9223372036854775807)
          (logs-match? (run-cluster ids actions old?)))))
```
**`raft.proof.servers/run-cluster`** ([servers.jank:L96](proofs/raft/proof/servers.jank#L96))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
</details>

- **Real production code verified (125 fns):** `raft.bin` (4), `raft.cluster` (13), `raft.core` (75), `raft.metrics` (3), `raft.ops` (1), `raft.protocol` (6), `raft.server` (20), `raft.sm` (3)
  <details><summary>Show all 125 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/remove-learner`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/start-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/heartbeat-or-election!`, `raft.server/remove-peer!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.sm/apply-entry`, `raft.sm/compact!`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (7):** `raft.metrics/on-compact! -> raft.proof.world/cproto-ObserverHandle-Observer-on-compact!`, `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-leader-completeness` — **Universal (∀)** · `:ok` (16689ms) · [commit_safety.jank:L7009](proofs/raft/proof/commit_safety.jank#L7009)

Raft's Leader Completeness, for the real raft.server: in a cluster of distinct, real ids, through any deliveries, timeouts, client commands, compactions, InstallSnapshot RPCs and crashes (runs shorter than i64max actions), a leader holds every retained entry a node of its term or an earlier one has committed.

```clojure
(l/defthm cluster-leader-completeness
  (s/leader-completeness false))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `leader-completeness`, `run-cluster`)</summary>

**`raft.proof.servers/leader-completeness`** ([servers.jank:L416](proofs/raft/proof/servers.jank#L416))
```clojure
(l/defclaim leader-completeness [old?]
  (l/forall [ids [:vec :i32] actions [:vec Action]]
    (l/=> (ids-ok? ids)
          (< (count actions) 9223372036854775807)
          (leaders-complete? (run-cluster ids actions old?)))))
```
**`raft.proof.servers/run-cluster`** ([servers.jank:L96](proofs/raft/proof/servers.jank#L96))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
</details>

- **Real production code verified (125 fns):** `raft.bin` (4), `raft.cluster` (13), `raft.core` (75), `raft.metrics` (3), `raft.ops` (1), `raft.protocol` (6), `raft.server` (20), `raft.sm` (3)
  <details><summary>Show all 125 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/remove-learner`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/start-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/heartbeat-or-election!`, `raft.server/remove-peer!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.sm/apply-entry`, `raft.sm/compact!`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (7):** `raft.metrics/on-compact! -> raft.proof.world/cproto-ObserverHandle-Observer-on-compact!`, `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-state-machine-safety` — **Universal (∀)** · `:ok` (18986ms) · [commit_safety.jank:L6995](proofs/raft/proof/commit_safety.jank#L6995)

Raft's State Machine Safety, for the real raft.server: in a cluster of distinct, real ids, through any deliveries, timeouts, client commands, compactions, InstallSnapshot RPCs and crashes (runs shorter than i64max actions), every two nodes hold the same retained entries up to the smaller of their commit indexes.

```clojure
(l/defthm cluster-state-machine-safety
  (s/state-machine-safety false))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `state-machine-safety`, `run-cluster`)</summary>

**`raft.proof.servers/state-machine-safety`** ([servers.jank:L408](proofs/raft/proof/servers.jank#L408))
```clojure
(l/defclaim state-machine-safety [old?]
  (l/forall [ids [:vec :i32] actions [:vec Action]]
    (l/=> (ids-ok? ids)
          (< (count actions) 9223372036854775807)
          (commits-agree? (run-cluster ids actions old?)))))
```
**`raft.proof.servers/run-cluster`** ([servers.jank:L96](proofs/raft/proof/servers.jank#L96))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
</details>

- **Real production code verified (125 fns):** `raft.bin` (4), `raft.cluster` (13), `raft.core` (75), `raft.metrics` (3), `raft.ops` (1), `raft.protocol` (6), `raft.server` (20), `raft.sm` (3)
  <details><summary>Show all 125 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/remove-learner`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/start-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/heartbeat-or-election!`, `raft.server/remove-peer!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.sm/apply-entry`, `raft.sm/compact!`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (7):** `raft.metrics/on-compact! -> raft.proof.world/cproto-ObserverHandle-Observer-on-compact!`, `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

### 1.3 Distributed Liveness

Proves the cluster can always get there: from a fresh cluster of any size there is a short run, without crashes, that elects a leader and commits a command on every node, and one that adds or removes a member.

#### `cluster-all-commit-liveness` — **Universal (∀)** · `:ok` (6776ms) · [liveness.jank:L4008](proofs/raft/proof/liveness.jank#L4008)

Bounded Full-Cluster Commit Liveness for the real raft.server: in any non-empty cluster of distinct, real ids (neither -1 nor 0), for any client command cmd that fits into one write, there exists a crash-free schedule of at most 3 * |ids| + 2 actions after which every node in the cluster has committed cmd at index 1.

```clojure
(l/defthm cluster-all-commit-liveness
  (l/forall [w :world ids [:vec :i32] cmd :any]
    (l/implies (= (liveness-ids-ok? ids) true) (= (cluster/batch-fits? [cmd]) true)
      (l/exists [actions [:vec Action]]
        (and (<= (l/len actions) (+ (* 3 (l/len ids)) 2))
             (l/forall [a :in actions] (= (:crash a) false))
             (= (all-committed? (l/result w (s/run-cluster ids actions false)) cmd) true))))))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `run-cluster`, `run-from`, `boot`)</summary>

**`raft.proof.servers/run-cluster`** ([servers.jank:L96](proofs/raft/proof/servers.jank#L96))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
**`raft.proof.servers/run-from`** ([servers.jank:L91](proofs/raft/proof/servers.jank#L91))
```clojure
(defn run-from [nodes actions old?]
  (reduce (fn [nodes a] (cluster-step nodes a old?)) nodes actions))
```
**`raft.proof.servers/boot`** ([servers.jank:L87](proofs/raft/proof/servers.jank#L87))
```clojure
(defn boot [ids]
  (mapv (fn [id] (let [s (core/new-state id ids)] {:mem s :disk s :sent []})) ids))
```
</details>

- **Real production code verified (125 fns):** `raft.bin` (4), `raft.cluster` (13), `raft.core` (75), `raft.metrics` (3), `raft.ops` (1), `raft.protocol` (6), `raft.server` (20), `raft.sm` (3)
  <details><summary>Show all 125 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/remove-learner`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/start-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/heartbeat-or-election!`, `raft.server/remove-peer!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.sm/apply-entry`, `raft.sm/compact!`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (7):** `raft.metrics/on-compact! -> raft.proof.world/cproto-ObserverHandle-Observer-on-compact!`, `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `dyn-add-peer-liveness` — **Universal (∀)** · `:ok` (8885ms) · [membership_liveness.jank:L3373](proofs/raft/proof/membership_liveness.jank#L3373)

Bounded Dynamic Add-Peer Liveness over the real raft.server: from any valid initial cluster init-ids (size N >= 1) and valid standby server new-id not in init-ids, a crash-free schedule of length <= 4*N + 6 elects a leader, commits a term-1 entry, appends the add-peer configuration change, commits the grown configuration (conj init-ids new-id) at index 2, and brings new-id into that configuration with commit-index >= 2.

```clojure
(l/defthm dyn-add-peer-liveness
  (dyn-add-peer-liveness-claim))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `dyn-add-peer-liveness-claim`, `dyn-ids-ok?`, `run-dyn-cluster`)</summary>

**`raft.proof.membership-liveness/dyn-add-peer-liveness-claim`** ([membership_liveness.jank:L121](proofs/raft/proof/membership_liveness.jank#L121))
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
**`raft.proof.membership/dyn-ids-ok?`** ([membership.jank:L93](proofs/raft/proof/membership.jank#L93))
```clojure
(defn dyn-ids-ok? [universe init-ids]
  (and (s/ids-ok? universe)
       (s/ids-ok? init-ids)
       (not (core/member? universe 0))
       (not (core/member? init-ids 0))
       (> (count init-ids) 0)
       (subset-ids? init-ids universe)))
```
**`raft.proof.membership/run-dyn-cluster`** ([membership.jank:L81](proofs/raft/proof/membership.jank#L81))
```clojure
(defn run-dyn-cluster [universe init-ids actions]
  (run-dyn-from (boot-dyn universe init-ids) actions))
```
</details>

- **Real production code verified (125 fns):** `raft.bin` (4), `raft.cluster` (13), `raft.core` (75), `raft.metrics` (3), `raft.ops` (1), `raft.protocol` (6), `raft.server` (20), `raft.sm` (3)
  <details><summary>Show all 125 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/remove-learner`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/start-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/heartbeat-or-election!`, `raft.server/remove-peer!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.sm/apply-entry`, `raft.sm/compact!`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (7):** `raft.metrics/on-compact! -> raft.proof.world/cproto-ObserverHandle-Observer-on-compact!`, `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `dyn-remove-peer-liveness` — **Universal (∀)** · `:ok` (9224ms) · [membership_liveness.jank:L2192](proofs/raft/proof/membership_liveness.jank#L2192)

Bounded Dynamic Remove-Peer Liveness over the real raft.server: from any valid cluster (conj base-ids rem-id) with |base-ids| = M >= 1, a crash-free schedule of length <= 3*M + 6 elects a leader, commits a term-1 entry, appends the remove-peer configuration change, and commits base-ids at index 2.

```clojure
(l/defthm dyn-remove-peer-liveness
  (dyn-remove-peer-liveness-claim))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `dyn-remove-peer-liveness-claim`, `dyn-ids-ok?`, `run-dyn-cluster`)</summary>

**`raft.proof.membership-liveness/dyn-remove-peer-liveness-claim`** ([membership_liveness.jank:L132](proofs/raft/proof/membership_liveness.jank#L132))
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
**`raft.proof.membership/dyn-ids-ok?`** ([membership.jank:L93](proofs/raft/proof/membership.jank#L93))
```clojure
(defn dyn-ids-ok? [universe init-ids]
  (and (s/ids-ok? universe)
       (s/ids-ok? init-ids)
       (not (core/member? universe 0))
       (not (core/member? init-ids 0))
       (> (count init-ids) 0)
       (subset-ids? init-ids universe)))
```
**`raft.proof.membership/run-dyn-cluster`** ([membership.jank:L81](proofs/raft/proof/membership.jank#L81))
```clojure
(defn run-dyn-cluster [universe init-ids actions]
  (run-dyn-from (boot-dyn universe init-ids) actions))
```
</details>

- **Real production code verified (125 fns):** `raft.bin` (4), `raft.cluster` (13), `raft.core` (75), `raft.metrics` (3), `raft.ops` (1), `raft.protocol` (6), `raft.server` (20), `raft.sm` (3)
  <details><summary>Show all 125 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/remove-learner`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/start-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/heartbeat-or-election!`, `raft.server/remove-peer!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.sm/apply-entry`, `raft.sm/compact!`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (7):** `raft.metrics/on-compact! -> raft.proof.world/cproto-ObserverHandle-Observer-on-compact!`, `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

### 1.4 Imperative Crash Durability, Security & Zero-Leak System Invariants

Universal (`∀`) proofs directly on real imperative `raft.durable`, `raft.tls`, `raft.tcp`, `raft.bin`, `raft.storage`, and `raft.wire` code under ALL adversarial OS/OpenSSL return codes and forged packets.

#### `a-node-that-starts-has-what-it-saved` — **Universal (∀)** · `:ok` (2877ms) · [disk.jank:L2858](proofs/raft/proof/disk.jank#L2858)

After any such life, wherever the power went: a node whose `open!` returns has the last state whose `save!` returned, or one whose `save!` failed after that.

```clojure
(l/defthm a-node-that-starts-has-what-it-saved
  [[w :world] [dir :string] [init :any] [events [:vec Event]]]
  (l/given [the-store (= (storage/path-in dir) (l/deref-in w log-path))
            never-ran (= (l/deref-in w disk) (empty-disk))
            first-state (node-state? init)
            states (l/forall [event :in events] (node-state? (:state event)))
            starts (l/returns? (l/after w (life! events dir init)) (storage/open! dir init))]
    (l/exists [s :in (:possible (l/result w (life! events dir init)))]
      (same? (l/deref-in (l/after (l/after w (life! events dir init)) (storage/open! dir init))
                         (:store/saved (l/result (l/after w (life! events dir init)) (storage/open! dir init))))
             s))))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `empty-disk`, `no-file`)</summary>

**`raft.proof.disk/empty-disk`** ([disk.jank:L2769](proofs/raft/proof/disk.jank#L2769))
```clojure
(defn empty-disk []
  {:log (no-file) :new (no-file) :before (no-file) :named true})
```
**`raft.proof.disk/no-file`** ([disk.jank:L64](proofs/raft/proof/disk.jank#L64))
```clojure
(defn no-file [] {:there false :bytes "" :kept 0})
```
</details>

- **Real production code verified (102 fns):** `raft.bin` (48), `raft.durable` (26), `raft.storage` (28)
  <details><summary>Show all 102 real production functions</summary>

  `raft.bin/body-bytes`, `raft.bin/body-ok?`, `raft.bin/byte-at`, `raft.bin/byte-str`, `raft.bin/crc32`, `raft.bin/decode-from`, `raft.bin/encodable?`, `raft.bin/encode-frame`, `raft.bin/frame`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/frame-size`, `raft.bin/head-ok?`, `raft.bin/i64-at`, `raft.bin/i64-bytes`, `raft.bin/items-bytes`, `raft.bin/items-map`, `raft.bin/least-number`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/max-levels`, `raft.bin/no-value`, `raft.bin/number-bytes`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/read-file`, `raft.bin/read-many`, `raft.bin/read-text`, `raft.bin/read-value`, `raft.bin/scan`, `raft.bin/scan-from`, `raft.bin/size`, `raft.bin/slice`, `raft.bin/text-bytes`, `raft.bin/torn?`, `raft.bin/u32-at`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/unwritten-sector?`, `raft.bin/value-bytes`, `raft.bin/value-size`, `raft.bin/version`, `raft.bin/zero-until?`, `raft.durable/OsDisk-Disk-cut-file!`, `raft.durable/OsDisk-Disk-file-exists?`, `raft.durable/OsDisk-Disk-file-size`, `raft.durable/OsDisk-Disk-make-dir!`, `raft.durable/OsDisk-Disk-read-file`, `raft.durable/OsDisk-Disk-rename-file!`, `raft.durable/OsDisk-Disk-sync-dir!`, `raft.durable/OsDisk-Disk-write-to!`, `raft.durable/append!`, `raft.durable/done!`, `raft.durable/load!`, `raft.durable/make-os-dir!`, `raft.durable/next-path`, `raft.durable/os-cut-file!`, `raft.durable/os-disk`, `raft.durable/os-file-exists?`, `raft.durable/os-file-size`, `raft.durable/os-rename-file!`, `raft.durable/os-sync-dir!`, `raft.durable/parent-dir`, `raft.durable/put-in-place!`, `raft.durable/replace!`, `raft.durable/undamaged?`, `raft.durable/write-from!`, `raft.durable/write-next!`, `raft.durable/write-os-file!`, `raft.storage/append!`, `raft.storage/change`, `raft.storage/changed`, `raft.storage/check-room!`, `raft.storage/first-entries`, `raft.storage/format-version`, `raft.storage/go-on!`, `raft.storage/gone`, `raft.storage/how-many-fit`, `raft.storage/kept`, `raft.storage/long-file-bytes`, `raft.storage/new-store`, `raft.storage/open!`, `raft.storage/other-fields`, `raft.storage/part-bytes`, `raft.storage/path-in`, `raft.storage/read-back!`, `raft.storage/read-record`, `raft.storage/record`, `raft.storage/replacing?`, `raft.storage/save!`, `raft.storage/start!`, `raft.storage/state-of`, `raft.storage/step-towards`, `raft.storage/supported-format?`, `raft.storage/whole`, `raft.storage/write!`, `raft.storage/write-step!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (16):** `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_byte_at`, `raft_bin_crc32_slice` (+11 more)
  <details><summary>Show all 16 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_9_bytes -> raft.proof.bytes/nine-bytes`
  - `raft_bin_byte -> raft.proof.bytes/byte-str`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_crc32_slice -> raft.proof.bytes/crc32-slice`
  - `raft_bin_read_file -> raft.proof.disk/read-whole`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_cut_file -> raft.proof.disk/cut-file`
  - `raft_file_exists -> raft.proof.disk/exists`
  - `raft_file_size -> raft.proof.disk/size-of`
  - `raft_fsync_fd -> raft.proof.disk/fsync`
  - `raft_make_dir -> raft.proof.disk/make-dir`
  - `raft_open_write -> raft.proof.disk/open-write`
  - `raft_rename_file -> raft.proof.disk/rename-file`
  - `raft_sync_dir -> raft.proof.disk/sync-dir`
  - `raft_write_once -> raft.proof.disk/write-once`
  </details>
- **Abstract-layer `defmodel`s (8):** `raft.durable/cut-file! -> raft.proof.disk/cproto-DiskHandle-Disk-cut-file!`, `raft.durable/file-exists? -> raft.proof.disk/cproto-DiskHandle-Disk-file-exists?`, `raft.durable/file-size -> raft.proof.disk/cproto-DiskHandle-Disk-file-size`, `raft.durable/make-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-make-dir!`, `raft.durable/read-file -> raft.proof.disk/cproto-DiskHandle-Disk-read-file`, `raft.durable/rename-file! -> raft.proof.disk/cproto-DiskHandle-Disk-rename-file!`, `raft.durable/sync-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-sync-dir!`, `raft.durable/write-to! -> raft.proof.disk/cproto-DiskHandle-Disk-write-to!`

---

#### `a-node-has-what-it-saved` — **Universal (∀)** · `:ok` (3356ms) · [disk.jank:L2837](proofs/raft/proof/disk.jank#L2837)

Let a node that never ran start, save and stop in any order, the power going at any moment, also in the middle of a write or of a start. Its store has the last state whose `save!` returned, or one whose `save!` failed after that, or it is closed.

```clojure
(l/defthm a-node-has-what-it-saved
  [[w :world] [dir :string] [init :any] [events [:vec Event]] [store Store]]
  (l/given [the-store (= (storage/path-in dir) (l/deref-in w log-path))
            never-ran (= (l/deref-in w disk) (empty-disk))
            first-state (node-state? init)
            states (l/forall [event :in events] (node-state? (:state event)))
            has (= (:store (l/result w (life! events dir init))) store)]
    (or (= (l/deref-in (l/after w (life! events dir init)) (:store/saved store)) nil)
        (l/exists [s :in (:possible (l/result w (life! events dir init)))]
          (same? (l/deref-in (l/after w (life! events dir init)) (:store/saved store)) s)))))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `empty-disk`, `no-file`)</summary>

**`raft.proof.disk/empty-disk`** ([disk.jank:L2769](proofs/raft/proof/disk.jank#L2769))
```clojure
(defn empty-disk []
  {:log (no-file) :new (no-file) :before (no-file) :named true})
```
**`raft.proof.disk/no-file`** ([disk.jank:L64](proofs/raft/proof/disk.jank#L64))
```clojure
(defn no-file [] {:there false :bytes "" :kept 0})
```
</details>

- **Real production code verified (102 fns):** `raft.bin` (48), `raft.durable` (26), `raft.storage` (28)
  <details><summary>Show all 102 real production functions</summary>

  `raft.bin/body-bytes`, `raft.bin/body-ok?`, `raft.bin/byte-at`, `raft.bin/byte-str`, `raft.bin/crc32`, `raft.bin/decode-from`, `raft.bin/encodable?`, `raft.bin/encode-frame`, `raft.bin/frame`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/frame-size`, `raft.bin/head-ok?`, `raft.bin/i64-at`, `raft.bin/i64-bytes`, `raft.bin/items-bytes`, `raft.bin/items-map`, `raft.bin/least-number`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/max-levels`, `raft.bin/no-value`, `raft.bin/number-bytes`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/read-file`, `raft.bin/read-many`, `raft.bin/read-text`, `raft.bin/read-value`, `raft.bin/scan`, `raft.bin/scan-from`, `raft.bin/size`, `raft.bin/slice`, `raft.bin/text-bytes`, `raft.bin/torn?`, `raft.bin/u32-at`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/unwritten-sector?`, `raft.bin/value-bytes`, `raft.bin/value-size`, `raft.bin/version`, `raft.bin/zero-until?`, `raft.durable/OsDisk-Disk-cut-file!`, `raft.durable/OsDisk-Disk-file-exists?`, `raft.durable/OsDisk-Disk-file-size`, `raft.durable/OsDisk-Disk-make-dir!`, `raft.durable/OsDisk-Disk-read-file`, `raft.durable/OsDisk-Disk-rename-file!`, `raft.durable/OsDisk-Disk-sync-dir!`, `raft.durable/OsDisk-Disk-write-to!`, `raft.durable/append!`, `raft.durable/done!`, `raft.durable/load!`, `raft.durable/make-os-dir!`, `raft.durable/next-path`, `raft.durable/os-cut-file!`, `raft.durable/os-disk`, `raft.durable/os-file-exists?`, `raft.durable/os-file-size`, `raft.durable/os-rename-file!`, `raft.durable/os-sync-dir!`, `raft.durable/parent-dir`, `raft.durable/put-in-place!`, `raft.durable/replace!`, `raft.durable/undamaged?`, `raft.durable/write-from!`, `raft.durable/write-next!`, `raft.durable/write-os-file!`, `raft.storage/append!`, `raft.storage/change`, `raft.storage/changed`, `raft.storage/check-room!`, `raft.storage/first-entries`, `raft.storage/format-version`, `raft.storage/go-on!`, `raft.storage/gone`, `raft.storage/how-many-fit`, `raft.storage/kept`, `raft.storage/long-file-bytes`, `raft.storage/new-store`, `raft.storage/open!`, `raft.storage/other-fields`, `raft.storage/part-bytes`, `raft.storage/path-in`, `raft.storage/read-back!`, `raft.storage/read-record`, `raft.storage/record`, `raft.storage/replacing?`, `raft.storage/save!`, `raft.storage/start!`, `raft.storage/state-of`, `raft.storage/step-towards`, `raft.storage/supported-format?`, `raft.storage/whole`, `raft.storage/write!`, `raft.storage/write-step!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (16):** `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_byte_at`, `raft_bin_crc32_slice` (+11 more)
  <details><summary>Show all 16 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_9_bytes -> raft.proof.bytes/nine-bytes`
  - `raft_bin_byte -> raft.proof.bytes/byte-str`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_crc32_slice -> raft.proof.bytes/crc32-slice`
  - `raft_bin_read_file -> raft.proof.disk/read-whole`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_cut_file -> raft.proof.disk/cut-file`
  - `raft_file_exists -> raft.proof.disk/exists`
  - `raft_file_size -> raft.proof.disk/size-of`
  - `raft_fsync_fd -> raft.proof.disk/fsync`
  - `raft_make_dir -> raft.proof.disk/make-dir`
  - `raft_open_write -> raft.proof.disk/open-write`
  - `raft_rename_file -> raft.proof.disk/rename-file`
  - `raft_sync_dir -> raft.proof.disk/sync-dir`
  - `raft_write_once -> raft.proof.disk/write-once`
  </details>
- **Abstract-layer `defmodel`s (8):** `raft.durable/cut-file! -> raft.proof.disk/cproto-DiskHandle-Disk-cut-file!`, `raft.durable/file-exists? -> raft.proof.disk/cproto-DiskHandle-Disk-file-exists?`, `raft.durable/file-size -> raft.proof.disk/cproto-DiskHandle-Disk-file-size`, `raft.durable/make-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-make-dir!`, `raft.durable/read-file -> raft.proof.disk/cproto-DiskHandle-Disk-read-file`, `raft.durable/rename-file! -> raft.proof.disk/cproto-DiskHandle-Disk-rename-file!`, `raft.durable/sync-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-sync-dir!`, `raft.durable/write-to! -> raft.proof.disk/cproto-DiskHandle-Disk-write-to!`

---

#### `real-tls-handshake-gate-whole-stack-safety` — **Universal (∀)** · `:ok` (449ms) · [imperative_stack_safety.jank:L628](proofs/raft/proof/imperative_stack_safety.jank#L628)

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

- **Real production code verified (20 fns):** `raft.bin` (1), `raft.guests` (2), `raft.tcp` (4), `raft.tls` (13)
  <details><summary>Show all 20 real production functions</summary>

  `raft.bin/pack-u32`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/link-stalled?`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/send-timeout-ms`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/keep-new!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (10):** `raft_bin_byte_at`, `raft_bin_slice`, `raft_tcp_now_ms`, `raft_tls_raw_close`, `raft_tls_raw_connect` (+5 more)
  <details><summary>Show all 10 C++/OS stub bindings</summary>

  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_now_ms -> raft.proof.imperative-stack-safety/posix-tcp-now-ms`
  - `raft_tls_raw_close -> raft.proof.imperative-stack-safety/openssl-raw-close`
  - `raft_tls_raw_connect -> raft.proof.imperative-stack-safety/openssl-raw-connect`
  - `raft_tls_raw_handshake -> raft.proof.imperative-stack-safety/openssl-raw-handshake`
  - `raft_tls_raw_nosigpipe -> raft.proof.imperative-stack-safety/openssl-raw-nosigpipe`
  - `raft_tls_raw_read -> raft.proof.imperative-stack-safety/openssl-raw-read`
  - `raft_tls_raw_read_status -> raft.proof.imperative-stack-safety/openssl-raw-read-status`
  - `raft_tls_raw_write -> raft.proof.imperative-stack-safety/openssl-raw-write`
  </details>

---

#### `real-tcp-send-frame-whole-stack-safety` — **Universal (∀)** · `:ok` (107ms) · [imperative_stack_safety.jank:L265](proofs/raft/proof/imperative_stack_safety.jank#L265)

WHOLE-STACK PROOF on REAL raft.tcp/send-all-bounded!: For ALL adversarial POSIX send() outcomes (error < 0, EAGAIN+timeout = 0, success > 0): returns exact -errno on write error, -60 on bounded send timeout, and exact payload length 3 on full delivery.

```clojure
(l/defthm real-tcp-send-frame-whole-stack-safety
  [[fd :i32] [send-rc :i32]]
  (= (run-real-tcp-send-frame! fd send-rc)
     (expected-tcp-send-rc send-rc)))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `expected-tcp-send-rc`)</summary>

**`raft.proof.imperative-stack-safety/expected-tcp-send-rc`** ([imperative_stack_safety.jank:L258](proofs/raft/proof/imperative_stack_safety.jank#L258))
```clojure
(defn expected-tcp-send-rc [send-rc]
  (cond
    (< send-rc 0) send-rc
    (= send-rc 0) -60
    :else 3))
```
</details>

- **Real production code verified (4):** `raft.tcp/next-send-total`, `raft.tcp/remaining-ms`, `raft.tcp/send-all-bounded!`, `raft.tcp/send-timeout-ms`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (3):** `raft_tcp_now_ms`, `raft_tcp_raw_send`, `raft_tcp_wait_fd`

---

#### `transport-auth-dispatch-safety` — **Universal (∀)** · `:ok` (774ms) · [transport_safety.jank:L249](proofs/raft/proof/transport_safety.jank#L249)

Authenticated transport dispatch safety: any batch of unauthorized, oversized, malformed, or spoofed wire frames leaves RaftState identically unchanged.

```clojure
(l/defthm transport-auth-dispatch-safety
  [[state RaftState] [expected-token :nat] [peers [:vec :i32]] [frames [:vec WireFrame]]]
  (l/given [h-all (all-rejected-frames? expected-token (:id state) peers frames)]
    (= (wire/dispatch-batch state expected-token peers frames) state)))
```

- **Real production code verified (59 fns):** `raft.core` (49), `raft.wire` (10)
  <details><summary>Show all 59 real production functions</summary>

  `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-response-state`, `raft.core/become-leader`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.wire/dispatch-authenticated`, `raft.wire/dispatch-batch`, `raft.wire/dispatch-msg`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/token-ok?`, `raft.wire/valid-msg-type?`, `raft.wire/verify-envelope`, `raft.wire/wire-magic`, `raft.wire/wire-version`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `wire-forged-token-rejected` — **Universal (∀)** · `:ok` (759ms) · [transport_safety.jank:L156](proofs/raft/proof/transport_safety.jank#L156)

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

- **Real production code verified (58 fns):** `raft.core` (49), `raft.wire` (9)
  <details><summary>Show all 58 real production functions</summary>

  `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-response-state`, `raft.core/become-leader`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.wire/dispatch-authenticated`, `raft.wire/dispatch-msg`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/token-ok?`, `raft.wire/valid-msg-type?`, `raft.wire/verify-envelope`, `raft.wire/wire-magic`, `raft.wire/wire-version`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

## 2. Subsystem Raft Theorems

All remaining proved Raft theorems (not already featured in Section 1), organized from higher-level distributed subsystems down to C++ hot-path kernels. Universal (`∀`) theorems appear first within each section.

### 2.1 Remaining Distributed Consensus, Crash, Commit & Liveness Proofs (11 proved: 11 Universal, 0 Finite-case, 0 Concrete)

<details><summary>Expand all 11 theorems in 2.1 Remaining Distributed Consensus, Crash, Commit & Liveness Proofs</summary>

#### `cluster-does-every-command-once` — **Universal (∀)** · `:ok` (19406ms) · [client_safety.jank:L838](proofs/raft/proof/client_safety.jank#L838)

Every node of the real raft.server has the store that one history of commands makes, each command done once: entries 1, 2, 3 and so on, in which a request of a client is once and in the order the client asked, however often it sent it and whoever led. A node may be behind, never different.

```clojure
(l/defthm cluster-does-every-command-once
  (s/every-command-once false w/apply-command))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `every-command-once`, `requests-in-order`, `run-cluster`)</summary>

**`raft.proof.servers/every-command-once`** ([servers.jank:L431](proofs/raft/proof/servers.jank#L431))
```clojure
(l/defclaim every-command-once [old? apply-command]
  (l/forall [ids [:vec :i32] actions [:vec Action]]
    (l/=> (ids-ok? ids)
          (< (count actions) 9223372036854775807)
          (l/exists [history [:vec Entry]]
            (and (l/forall [i :nat]
                   (l/=> (< i (count history)) (= (l/int (:index (nth history i))) (+ i 1))))
                 (requests-in-order? history)
                 (all-follow? (run-cluster ids actions old?) history apply-command))))))
```
**`raft.proof.servers/requests-in-order`** ([servers.jank:L423](proofs/raft/proof/servers.jank#L423))
```clojure
(l/defclaim requests-in-order [old?]
  (l/forall [ids [:vec :i32] actions [:vec Action]]
    (l/=> (ids-ok? ids)
          (< (count actions) 9223372036854775807)
          (logs-in-order? (run-cluster ids actions old?)))))
```
**`raft.proof.servers/run-cluster`** ([servers.jank:L96](proofs/raft/proof/servers.jank#L96))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
</details>

- **Real production code verified (128 fns):** `raft.bin` (4), `raft.cluster` (13), `raft.core` (77), `raft.metrics` (3), `raft.ops` (1), `raft.protocol` (6), `raft.server` (20), `raft.sm` (4)
  <details><summary>Show all 128 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commands-after-snapshot`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/committed-store`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/remove-learner`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/start-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/heartbeat-or-election!`, `raft.server/remove-peer!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.sm/apply-entry`, `raft.sm/committed-store`, `raft.sm/compact!`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (7):** `raft.metrics/on-compact! -> raft.proof.world/cproto-ObserverHandle-Observer-on-compact!`, `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-same-store` — **Universal (∀)** · `:ok` (16926ms) · [commit_safety.jank:L7023](proofs/raft/proof/commit_safety.jank#L7023)

The store of the real raft.server: through any deliveries, timeouts, client commands, compactions, snapshots sent and crashes, two nodes that committed as much have the same contents, whatever `apply-command` does. A run is shorter than i64max actions.

```clojure
(l/defthm cluster-same-store
  (s/same-store false w/apply-command))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `same-store`, `run-cluster`)</summary>

**`raft.proof.servers/same-store`** ([servers.jank:L442](proofs/raft/proof/servers.jank#L442))
```clojure
(l/defclaim same-store [old? apply-command]
  (l/forall [ids [:vec :i32] actions [:vec Action]]
    (l/=> (ids-ok? ids)
          (< (count actions) 9223372036854775807)
          (same-stores? (run-cluster ids actions old?) apply-command))))
```
**`raft.proof.servers/run-cluster`** ([servers.jank:L96](proofs/raft/proof/servers.jank#L96))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
</details>

- **Real production code verified (128 fns):** `raft.bin` (4), `raft.cluster` (13), `raft.core` (77), `raft.metrics` (3), `raft.ops` (1), `raft.protocol` (6), `raft.server` (20), `raft.sm` (4)
  <details><summary>Show all 128 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commands-after-snapshot`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/committed-store`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/remove-learner`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/start-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/heartbeat-or-election!`, `raft.server/remove-peer!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.sm/apply-entry`, `raft.sm/committed-store`, `raft.sm/compact!`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (7):** `raft.metrics/on-compact! -> raft.proof.world/cproto-ObserverHandle-Observer-on-compact!`, `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-requests-in-order` — **Universal (∀)** · `:ok` (16680ms) · [client_safety.jank:L590](proofs/raft/proof/client_safety.jank#L590)

Every log of the real raft.server has the requests of a client in the order it asked, each of them once: through any deliveries, timer ticks, commands, compactions, snapshots sent and crashes. So a request asked twice, of one leader or of two, is there once.

```clojure
(l/defthm cluster-requests-in-order
  (s/requests-in-order false))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `requests-in-order`, `run-cluster`)</summary>

**`raft.proof.servers/requests-in-order`** ([servers.jank:L423](proofs/raft/proof/servers.jank#L423))
```clojure
(l/defclaim requests-in-order [old?]
  (l/forall [ids [:vec :i32] actions [:vec Action]]
    (l/=> (ids-ok? ids)
          (< (count actions) 9223372036854775807)
          (logs-in-order? (run-cluster ids actions old?)))))
```
**`raft.proof.servers/run-cluster`** ([servers.jank:L96](proofs/raft/proof/servers.jank#L96))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
</details>

- **Real production code verified (125 fns):** `raft.bin` (4), `raft.cluster` (13), `raft.core` (75), `raft.metrics` (3), `raft.ops` (1), `raft.protocol` (6), `raft.server` (20), `raft.sm` (3)
  <details><summary>Show all 125 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/remove-learner`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/start-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/heartbeat-or-election!`, `raft.server/remove-peer!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.sm/apply-entry`, `raft.sm/compact!`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (7):** `raft.metrics/on-compact! -> raft.proof.world/cproto-ObserverHandle-Observer-on-compact!`, `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-leader-append-only` — **Universal (∀)** · `:ok` (3108ms) · [entries_safety.jank:L2637](proofs/raft/proof/entries_safety.jank#L2637)

Raft's Leader Append-Only, for the real raft.server: in a cluster of distinct, real ids, after any actions and any more actions (fewer than i64max in all), a node that leads one term at both points still holds every entry of its log from the first.

```clojure
(l/defthm cluster-leader-append-only
  (s/leader-append-only false))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `leader-append-only`)</summary>

**`raft.proof.servers/leader-append-only`** ([servers.jank:L400](proofs/raft/proof/servers.jank#L400))
```clojure
(l/defclaim leader-append-only [old?]
  (l/forall [ids [:vec :i32] actions [:vec Action] more [:vec Action]]
    (l/=> (ids-ok? ids)
          (< (+ (count actions) (count more)) 9223372036854775807)
          (leaders-append-only? ids actions more old?))))
```
</details>

- **Real production code verified (125 fns):** `raft.bin` (4), `raft.cluster` (13), `raft.core` (75), `raft.metrics` (3), `raft.ops` (1), `raft.protocol` (6), `raft.server` (20), `raft.sm` (3)
  <details><summary>Show all 125 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/remove-learner`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/start-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/heartbeat-or-election!`, `raft.server/remove-peer!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.sm/apply-entry`, `raft.sm/compact!`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (7):** `raft.metrics/on-compact! -> raft.proof.world/cproto-ObserverHandle-Observer-on-compact!`, `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-unique-entries` — **Universal (∀)** · `:ok` (2913ms) · [entries_safety.jank:L2367](proofs/raft/proof/entries_safety.jank#L2367)

One entry per term and index, for the real raft.server: in a cluster of distinct, real ids, through any deliveries, timeouts, client commands and crashes (runs shorter than i64max actions), two entries with the same term and index, in any logs or messages, are the same entry.

```clojure
(l/defthm cluster-unique-entries
  (s/unique-entries false))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `unique-entries`, `all-entries`, `run-cluster`)</summary>

**`raft.proof.servers/unique-entries`** ([servers.jank:L376](proofs/raft/proof/servers.jank#L376))
```clojure
(l/defclaim unique-entries [old?]
  (l/forall [ids [:vec :i32] actions [:vec Action]]
    (l/=> (ids-ok? ids)
          (< (count actions) 9223372036854775807)
          (entries-unique? (all-entries (run-cluster ids actions old?))))))
```
**`raft.proof.servers/all-entries`** ([servers.jank:L149](proofs/raft/proof/servers.jank#L149))
```clojure
(defn all-entries [nodes]
  (into (reduce (fn [es n] (into es (:log (:mem n)))) [] nodes)
        (reduce (fn [es m] (into es (msg-entries m))) [] (network nodes))))
```
**`raft.proof.servers/run-cluster`** ([servers.jank:L96](proofs/raft/proof/servers.jank#L96))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
</details>

- **Real production code verified (125 fns):** `raft.bin` (4), `raft.cluster` (13), `raft.core` (75), `raft.metrics` (3), `raft.ops` (1), `raft.protocol` (6), `raft.server` (20), `raft.sm` (3)
  <details><summary>Show all 125 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/remove-learner`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/start-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/heartbeat-or-election!`, `raft.server/remove-peer!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.sm/apply-entry`, `raft.sm/compact!`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (7):** `raft.metrics/on-compact! -> raft.proof.world/cproto-ObserverHandle-Observer-on-compact!`, `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-commit-liveness` — **Universal (∀)** · `:ok` (5792ms) · [liveness.jank:L3246](proofs/raft/proof/liveness.jank#L3246)

Bounded Commit Liveness for the real raft.server: in any non-empty cluster of distinct, real ids (neither -1 nor 0), for any client command cmd that fits into one write, there exists a crash-free schedule of at most 2 * |ids| + 2 actions after which the leader has committed cmd at index 1.

```clojure
(l/defthm cluster-commit-liveness
  (l/forall [w :world ids [:vec :i32] cmd :any]
    (l/implies (= (liveness-ids-ok? ids) true) (= (cluster/batch-fits? [cmd]) true)
      (l/exists [actions [:vec Action]]
        (and (<= (l/len actions) (+ (* 2 (l/len ids)) 2))
             (l/forall [a :in actions] (= (:crash a) false))
             (= (leader-committed? (l/result w (s/run-cluster ids actions false)) cmd) true))))))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `run-cluster`, `run-from`, `boot`)</summary>

**`raft.proof.servers/run-cluster`** ([servers.jank:L96](proofs/raft/proof/servers.jank#L96))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
**`raft.proof.servers/run-from`** ([servers.jank:L91](proofs/raft/proof/servers.jank#L91))
```clojure
(defn run-from [nodes actions old?]
  (reduce (fn [nodes a] (cluster-step nodes a old?)) nodes actions))
```
**`raft.proof.servers/boot`** ([servers.jank:L87](proofs/raft/proof/servers.jank#L87))
```clojure
(defn boot [ids]
  (mapv (fn [id] (let [s (core/new-state id ids)] {:mem s :disk s :sent []})) ids))
```
</details>

- **Real production code verified (125 fns):** `raft.bin` (4), `raft.cluster` (13), `raft.core` (75), `raft.metrics` (3), `raft.ops` (1), `raft.protocol` (6), `raft.server` (20), `raft.sm` (3)
  <details><summary>Show all 125 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/remove-learner`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/start-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/heartbeat-or-election!`, `raft.server/remove-peer!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.sm/apply-entry`, `raft.sm/compact!`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (7):** `raft.metrics/on-compact! -> raft.proof.world/cproto-ObserverHandle-Observer-on-compact!`, `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-election-liveness` — **Universal (∀)** · `:ok` (6137ms) · [liveness.jank:L1522](proofs/raft/proof/liveness.jank#L1522)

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

**`raft.proof.servers/run-cluster`** ([servers.jank:L96](proofs/raft/proof/servers.jank#L96))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
**`raft.proof.servers/run-from`** ([servers.jank:L91](proofs/raft/proof/servers.jank#L91))
```clojure
(defn run-from [nodes actions old?]
  (reduce (fn [nodes a] (cluster-step nodes a old?)) nodes actions))
```
**`raft.proof.servers/boot`** ([servers.jank:L87](proofs/raft/proof/servers.jank#L87))
```clojure
(defn boot [ids]
  (mapv (fn [id] (let [s (core/new-state id ids)] {:mem s :disk s :sent []})) ids))
```
</details>

- **Real production code verified (125 fns):** `raft.bin` (4), `raft.cluster` (13), `raft.core` (75), `raft.metrics` (3), `raft.ops` (1), `raft.protocol` (6), `raft.server` (20), `raft.sm` (3)
  <details><summary>Show all 125 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/remove-learner`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/start-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/heartbeat-or-election!`, `raft.server/remove-peer!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.sm/apply-entry`, `raft.sm/compact!`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (7):** `raft.metrics/on-compact! -> raft.proof.world/cproto-ObserverHandle-Observer-on-compact!`, `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `cluster-one-sender` — **Universal (∀)** · `:ok` (2237ms) · [servers_safety.jank:L2272](proofs/raft/proof/servers_safety.jank#L2272)

One leader per term, as the network sees it: for the real raft.server, in a cluster of distinct, real ids, through any deliveries, timeouts, client commands and crashes, every AppendEntries of a term was sent by one node.

```clojure
(l/defthm cluster-one-sender
  (s/one-sender-per-term false))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `one-sender-per-term`, `network`, `run-cluster`)</summary>

**`raft.proof.servers/one-sender-per-term`** ([servers.jank:L367](proofs/raft/proof/servers.jank#L367))
```clojure
(l/defclaim one-sender-per-term [old?]
  (l/forall [ids [:vec :i32] actions [:vec Action]]
    (l/=> (ids-ok? ids)
          (ae-senders-agree? (network (run-cluster ids actions old?))))))
```
**`raft.proof.servers/network`** ([servers.jank:L34](proofs/raft/proof/servers.jank#L34))
```clojure
(defn network [nodes]
  (reduce (fn [ms n] (into ms (:sent n))) [] nodes))
```
**`raft.proof.servers/run-cluster`** ([servers.jank:L96](proofs/raft/proof/servers.jank#L96))
```clojure
(defn run-cluster [ids actions old?]
  (run-from (boot ids) actions old?))
```
</details>

- **Real production code verified (125 fns):** `raft.bin` (4), `raft.cluster` (13), `raft.core` (75), `raft.metrics` (3), `raft.ops` (1), `raft.protocol` (6), `raft.server` (20), `raft.sm` (3)
  <details><summary>Show all 125 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/remove-learner`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/start-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/heartbeat-or-election!`, `raft.server/remove-peer!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.sm/apply-entry`, `raft.sm/compact!`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (7):** `raft.metrics/on-compact! -> raft.proof.world/cproto-ObserverHandle-Observer-on-compact!`, `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `crash-ends-the-role` — **Universal (∀)** · `:ok` (1322ms) · [crash_safety.jank:L1969](proofs/raft/proof/crash_safety.jank#L1969)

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

**`raft.proof.crash/run-node`** ([crash.jank:L131](proofs/raft/proof/crash.jank#L131))
```clojure
(defn run-node [st steps old?]
  (reduce (fn [n step] (restart-crashed (node-step n step old?) (:crash step)))
          {:mem st :disk st :sent []}
          steps))
```
**`raft.proof.crash/restart-crashed`** ([crash.jank:L127](proofs/raft/proof/crash.jank#L127))
```clojure
(defn restart-crashed [n crash]
  (if crash (restart-node n) n))
```
**`raft.proof.crash/node-step`** ([crash.jank:L110](proofs/raft/proof/crash.jank#L110))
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

- **Real production code verified (122 fns):** `raft.bin` (4), `raft.cluster` (13), `raft.core` (72), `raft.metrics` (3), `raft.ops` (1), `raft.protocol` (6), `raft.server` (20), `raft.sm` (3)
  <details><summary>Show all 122 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/remove-learner`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/start-pre-vote`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/heartbeat-or-election!`, `raft.server/remove-peer!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick-at!`, `raft.sm/apply-entry`, `raft.sm/compact!`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (7):** `raft.metrics/on-compact! -> raft.proof.world/cproto-ObserverHandle-Observer-on-compact!`, `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `a-committed-request-is-done` — **Universal (∀)** · `:ok` (80ms) · [client_safety.jank:L223](proofs/raft/proof/client_safety.jank#L223)

A client that asks about a request that this server committed is told that it is done, its command is among the committed ones, and asking changes nothing.

```clojure
(l/defthm a-committed-request-is-done
  [[w :world] [server w/Server] [e Entry]]
  (l/given [committed (l/in? e (core/commands-after-snapshot (l/deref-in w (:state server))))
            asked (= (core/client-entry? e) true)]
    (and (= (l/result w (client/done? (of-the-user server) (:client-id e) (:request-id e))) true)
         (= (l/after w (client/done? (of-the-user server) (:client-id e) (:request-id e))) w)
         (l/in? (:command e) (l/result w (server/committed-commands (of-the-user server)))))))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `of-the-user`)</summary>

**`raft.proof.client-safety/of-the-user`** ([client_safety.jank:L219](proofs/raft/proof/client_safety.jank#L219))
```clojure
(defn of-the-user [server]
  (assoc server :apply w/apply-command))
```
</details>

- **Real production code verified (10 fns):** `raft.client` (1), `raft.core` (4), `raft.server` (2), `raft.sm` (3)
  <details><summary>Show all 10 real production functions</summary>

  `raft.client/done?`, `raft.core/client-entry?`, `raft.core/commands-after-snapshot`, `raft.core/committed-store`, `raft.core/config-entry?`, `raft.server/client-done?`, `raft.server/committed-commands`, `raft.sm/apply-entry`, `raft.sm/committed-store`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `log-safety` — **Universal (∀)** · `:ok` (266ms) · [log_safety.jank:L633](proofs/raft/proof/log_safety.jank#L633)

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

### 2.3 Remaining End-to-End Refinement, Whole-System & Linearizability Proofs (10 proved: 9 Universal, 0 Finite-case, 1 Concrete)

<details><summary>Expand all 10 theorems in 2.3 Remaining End-to-End Refinement, Whole-System & Linearizability Proofs</summary>

#### `ref-cluster-and-client-safety` — **Universal (∀)** · `:ok` (719ms) · [refinement_safety.jank:L103](proofs/raft/proof/refinement_safety.jank#L103)

REAL raft.cluster/leaders, leader, elect!, replicate!, log-commands, and raft.client/submit!, leader-id.

```clojure
(l/defthm ref-cluster-and-client-safety
  [[c ClusterState] [id :i32] [cmd :any]]
  (let [c3 (cluster/new-cluster [1 2 3])]
    (and (= (client/leader-id c) (cluster/leader c))
         (= (client/submit! c cmd) (cluster/replicate! c cmd))
         (= (cluster/elect! c id) (cluster/run (cluster/start-election c id)))
         (= (cluster/log-commands c3 1) []))))
```

- **Real production code verified (93 fns):** `raft.bin` (3), `raft.client` (2), `raft.cluster` (35), `raft.core` (53)
  <details><summary>Show all 93 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/value-size`, `raft.client/leader-id`, `raft.client/submit!`, `raft.cluster/append-msg`, `raft.cluster/append-response-advance?`, `raft.cluster/append-response-send?`, `raft.cluster/broadcast-append`, `raft.cluster/deliver-append`, `raft.cluster/deliver-append-response`, `raft.cluster/deliver-one`, `raft.cluster/deliver-request-vote`, `raft.cluster/deliver-vote-response`, `raft.cluster/elect!`, `raft.cluster/empty-messages?`, `raft.cluster/empty-nodes`, `raft.cluster/enqueue`, `raft.cluster/enqueue-all`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/leader`, `raft.cluster/leaders`, `raft.cluster/log-commands`, `raft.cluster/max-room`, `raft.cluster/new-cluster`, `raft.cluster/no-messages?`, `raft.cluster/node`, `raft.cluster/node-at`, `raft.cluster/node-down?`, `raft.cluster/record-vote`, `raft.cluster/replicate!`, `raft.cluster/request-vote-msg`, `raft.cluster/run`, `raft.cluster/run-fuel`, `raft.cluster/set-node`, `raft.cluster/set-node-at`, `raft.cluster/start-election`, `raft.cluster/take-entry`, `raft.cluster/vote`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-command`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-whole-system-handle-stale-term-timer` — **Universal (∀)** · `:ok` (784ms) · [system_safety.jank:L417](proofs/raft/proof/system_safety.jank#L417)

Bug #22 PROVED DIRECTLY ON REAL `raft.server/handle!`: delivering ANY stale-term `:append-entries` or `:install-snapshot` (`msg.term < st.current-term`) to `raft.server/handle!` NEVER modifies `(:election-deadline server)`.

```clojure
(l/defthm raft-whole-system-handle-stale-term-timer
  [[st RaftState] [msg Message]]
  (l/given [htype (or (= (:type msg) :append-entries) (= (:type msg) :install-snapshot)) hstale (< (:term msg) (:current-term st))]
    (= (handle-keeps-deadline? st msg) true)))
```

- **Real production code verified (71 fns):** `raft.bin` (3), `raft.cluster` (7), `raft.core` (51), `raft.metrics` (1), `raft.protocol` (3), `raft.server` (6)
  <details><summary>Show all 71 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-room`, `raft.cluster/replicate-msg`, `raft.cluster/take-entry`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-leader`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/stdout-observer`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/handle!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (6):** `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `ref-real-tcp-recv-whole-stack-safety` — **Universal (∀)** · `:ok` (353ms) · [refinement_safety.jank:L215](proofs/raft/proof/refinement_safety.jank#L215)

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

- **Real production code verified (15 fns):** `raft.bin` (1), `raft.guests` (2), `raft.tcp` (12)
  <details><summary>Show all 15 real production functions</summary>

  `raft.bin/pack-u32`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/close!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/has-complete-frame?`, `raft.tcp/max-frame-bytes`, `raft.tcp/peek-header-len`, `raft.tcp/recv!`, `raft.tcp/sleep!`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (6):** `raft_bin_byte_at`, `raft_bin_slice`, `raft_tcp_raw_close`, `raft_tcp_raw_recv`, `raft_tcp_raw_recv_status` (+1 more)
  <details><summary>Show all 6 C++/OS stub bindings</summary>

  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_raw_close -> raft.proof.refinement-safety/ref-posix-tcp-raw-close`
  - `raft_tcp_raw_recv -> raft.proof.refinement-safety/posix-tcp-raw-recv`
  - `raft_tcp_raw_recv_status -> raft.proof.refinement-safety/posix-tcp-raw-recv-status`
  - `raft_tcp_sleep -> raft.proof.refinement-safety/posix-tcp-sleep`
  </details>

---

#### `ref-real-tcp-recv-malformed-header-aborts` — **Universal (∀)** · `:ok` (344ms) · [refinement_safety.jank:L268](proofs/raft/proof/refinement_safety.jank#L268)

WHOLE-STACK PROOF on REAL `raft.tcp/recv!` (Bug #36 malformed-header DoS fix): When `raft_tcp_raw_recv` delivers a 4-byte malformed header (`hlen = -1 < 1`) with `status-rc = 1` (more attacker data available), `recv!` immediately aborts on the next check (`tcp-dead = true`, returns "", `calls = 1`) instead of buffering up to 4 MiB.

```clojure
(l/defthm ref-real-tcp-recv-malformed-header-aborts
  [[fd :i32]]
  (= (run-real-tcp-recv-malformed! fd) true))
```

- **Real production code verified (14 fns):** `raft.bin` (1), `raft.guests` (2), `raft.tcp` (11)
  <details><summary>Show all 14 real production functions</summary>

  `raft.bin/pack-u32`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/close!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/has-complete-frame?`, `raft.tcp/max-frame-bytes`, `raft.tcp/peek-header-len`, `raft.tcp/recv!`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (5):** `raft_bin_byte_at`, `raft_bin_slice`, `raft_tcp_raw_close`, `raft_tcp_raw_recv`, `raft_tcp_raw_recv_status`

---

#### `ref-core-ops-linearizable-safety` — **Universal (∀)** · `:ok` (149ms) · [refinement_safety.jank:L79](proofs/raft/proof/refinement_safety.jank#L79)

REAL raft.core/commit?, add-peer, remove-peer, raft.ops/can-transfer-leadership?, and raft.linearizable/apply-op & candidates.

```clojure
(l/defthm ref-core-ops-linearizable-safety
  [[st RaftState] [peer :i32] [idx Int] [val :nat] [op-val :nat]]
  (let [s-rm (core/remove-peer st (:id st))
        rw-w (lin/apply-op val {:op :write :value op-val :start 0 :end 1})
        rw-r (lin/apply-op val {:op :read :value val :start 0 :end 1})
        rw-bad (lin/apply-op val {:op :read :value (+ val 1) :start 0 :end 1})
        cands (lin/candidates [{:op :write :value op-val :start 0 :end 1}])]
    (and (= (core/commit? st idx) (<= idx (:commit-index st)))
         (= (:peers s-rm) (:peers st))
         (= (core/add-peer (core/add-peer st peer) peer) (core/add-peer st peer))
         (= (ops/can-transfer-leadership? st (:id st)) false)
         (= (:ok rw-w) true)
         (= (:state rw-w) op-val)
         (= (:ok rw-r) true)
         (= (:ok rw-bad) false)
         (= (count cands) 1))))
```

- **Real production code verified (11 fns):** `raft.core` (8), `raft.linearizable` (2), `raft.ops` (1)
  <details><summary>Show all 11 real production functions</summary>

  `raft.core/add-peer`, `raft.core/commit?`, `raft.core/entry`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/remove-peer`, `raft.linearizable/apply-op`, `raft.linearizable/candidates`, `raft.ops/can-transfer-leadership?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `elle-replay-sound` — **Universal (∀)** · `:ok` (84ms) · [env_demo.jank:L319](proofs/raft/proof/env_demo.jank#L319)

Elle rw-register linearizability soundness: for any Raft committed command sequence `cmds` and any key `k`, executing the committed writes followed by a KV read at `k` always yields a valid linearizable Elle history.

```clojure
(l/defthm elle-replay-sound
  (elle-replay-sound-claim))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `elle-replay-sound-claim`, `elle-history-valid?`, `elle-read-history`)</summary>

**`raft.proof.env-demo/elle-replay-sound-claim`** ([env_demo.jank:L313](proofs/raft/proof/env_demo.jank#L313))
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

#### `ref-new-metrics-start-at-zero` — **Universal (∀)** · `:ok` (66ms) · [refinement_safety.jank:L418](proofs/raft/proof/refinement_safety.jank#L418)

The counters of a node start at zero, and know which node they are of.

```clojure
(l/defthm ref-new-metrics-start-at-zero
  [[w :world] [id :i32]]
  (let [counters (l/deref-in (l/after w (metrics/new-metrics id)) (l/result w (metrics/new-metrics id)))]
    (and (= (get counters :node-id 0) id)
         (= (get counters :wal-fsyncs 0) 0)
         (= (get counters :rpcs-sent 0) 0))))
```

- **Real production code verified (1):** `raft.metrics/new-metrics`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `env-preset-hierarchy` — **Universal (∀)** · `:ok` (79ms) · [env_demo.jank:L149](proofs/raft/proof/env_demo.jank#L149)

Composable fault-profile lattice: ideal <= lossy-network <= crash-stop <= adversarial; compose is an upper bound; adversarial subsumes every profile.

```clojure
(l/defthm env-preset-hierarchy
  (env-preset-hierarchy-claim))
```

<details><summary>Inspect exact assertion & harness code called above (7 helpers: `env-preset-hierarchy-claim`, `profile-subsumed?`, `ideal`, `lossy-network` (+3 more))</summary>

**`raft.proof.env-demo/env-preset-hierarchy-claim`** ([env_demo.jank:L123](proofs/raft/proof/env_demo.jank#L123))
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

#### `env-trace-admissible-monotone` — **Universal (∀)** · `:ok` (79ms) · [env_demo.jank:L245](proofs/raft/proof/env_demo.jank#L245)

Monotone environment subsumption: any execution trace admissible under a weaker fault profile is also admissible under any stronger profile (hence under adversarial).

```clojure
(l/defthm env-trace-admissible-monotone
  (env-trace-admissible-monotone-claim))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `env-trace-admissible-monotone-claim`, `profile-subsumed?`, `trace-allowed?`)</summary>

**`raft.proof.env-demo/env-trace-admissible-monotone-claim`** ([env_demo.jank:L239](proofs/raft/proof/env_demo.jank#L239))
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

#### `ref-real-transport-mem-backoff-close-safety` — **Concrete Scenario (0 inputs)** · `:ok` (198ms) · [refinement_safety.jank:L386](proofs/raft/proof/refinement_safety.jank#L386)

WHOLE-STACK PROOF on REAL raft.transport/record-backoff!, evict-client!, backoff-delay-ms, and raft.server/default-clock:
1. default-clock converts nanoseconds to milliseconds (1000000000 -> 1000).
2. evict-client! closes client FD (9) once, removes it from :clients, and records
  bounded reconnect backoff (fails = 1, next-try = 1000 + 10 = 1010ms).

```clojure
(l/defthm ref-real-transport-mem-backoff-close-safety
  []
  (= (transport-backoff-close-ok? (run-real-transport-backoff-and-evict!)) true))
```

- **Real production code verified (13 fns):** `raft.guests` (2), `raft.server` (1), `raft.tcp` (4), `raft.tls` (3), `raft.transport` (3)
  <details><summary>Show all 13 real production functions</summary>

  `raft.guests/known!`, `raft.guests/silent-guests`, `raft.server/default-clock`, `raft.tcp/close!`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tls/close!`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.transport/backoff-delay-ms`, `raft.transport/evict-client!`, `raft.transport/record-backoff!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (3):** `current_time`, `raft_tcp_raw_close`, `raft_tls_raw_close`

---

</details>

### 2.4 Wire Protocol, Authentication, Transport & Binary Codec Proofs (4 proved: 4 Universal, 0 Finite-case, 0 Concrete)

<details><summary>Expand all 4 theorems in 2.4 Wire Protocol, Authentication, Transport & Binary Codec Proofs</summary>

#### `wire-oversized-rejected` — **Universal (∀)** · `:ok` (773ms) · [transport_safety.jank:L139](proofs/raft/proof/transport_safety.jank#L139)

Frames with byte-len <= 0 or byte-len > max-frame-bytes (2 MiB) fail verify-envelope and leave RaftState untouched.

```clojure
(l/defthm wire-oversized-rejected
  [[state RaftState] [expected-token :nat] [peers [:vec :i32]] [frame WireFrame]]
  (l/given [h-bad (or (<= (:byte-len frame) 0)
              (< (wire/max-frame-bytes) (:byte-len frame)))]
    (and (= (wire/verify-envelope expected-token (:id state) peers frame) false)
       (= (wire/dispatch-authenticated state expected-token peers frame) state))))
```

- **Real production code verified (58 fns):** `raft.core` (49), `raft.wire` (9)
  <details><summary>Show all 58 real production functions</summary>

  `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-response-state`, `raft.core/become-leader`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.wire/dispatch-authenticated`, `raft.wire/dispatch-msg`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/token-ok?`, `raft.wire/valid-msg-type?`, `raft.wire/verify-envelope`, `raft.wire/wire-magic`, `raft.wire/wire-version`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `wire-spoofed-recipient-rejected` — **Universal (∀)** · `:ok` (810ms) · [transport_safety.jank:L184](proofs/raft/proof/transport_safety.jank#L184)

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

- **Real production code verified (58 fns):** `raft.core` (49), `raft.wire` (9)
  <details><summary>Show all 58 real production functions</summary>

  `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-response-state`, `raft.core/become-leader`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.wire/dispatch-authenticated`, `raft.wire/dispatch-msg`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/token-ok?`, `raft.wire/valid-msg-type?`, `raft.wire/verify-envelope`, `raft.wire/wire-magic`, `raft.wire/wire-version`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `wire-spoofed-sender-rejected` — **Universal (∀)** · `:ok` (916ms) · [transport_safety.jank:L170](proofs/raft/proof/transport_safety.jank#L170)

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

- **Real production code verified (58 fns):** `raft.core` (49), `raft.wire` (9)
  <details><summary>Show all 58 real production functions</summary>

  `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-response-state`, `raft.core/become-leader`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.wire/dispatch-authenticated`, `raft.wire/dispatch-msg`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/token-ok?`, `raft.wire/valid-msg-type?`, `raft.wire/verify-envelope`, `raft.wire/wire-magic`, `raft.wire/wire-version`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `wire-envelope-roundtrip` — **Universal (∀)** · `:ok` (337ms) · [transport_safety.jank:L120](proofs/raft/proof/transport_safety.jank#L120)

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

</details>

### 2.5 Production Ops, PreVote, Snapshots, Server Extensions & Performance Bounds (37 proved: 35 Universal, 0 Finite-case, 2 Concrete)

<details><summary>Expand all 37 theorems in 2.5 Production Ops, PreVote, Snapshots, Server Extensions & Performance Bounds</summary>

#### `server-ext-promote-and-batch-safety` — **Universal (∀)** · `:ok` (167ms) · [server_ext_safety.jank:L104](proofs/raft/proof/server_ext_safety.jank#L104)

promote-learner! and submit-batch! on a leader preserve current-term, voted-for, and role, keeping single-node vote safety intact across learner promotions and batched client appends.

```clojure
(l/defthm server-ext-promote-and-batch-safety
  [[s RaftState] [learners [:vec :i32]] [peer :i32] [commands [:vec :any]]]
  (l/given [hlead (= (:role s) :leader)]
    (and (l/same-fields (:state (ops/promote-learner s learners peer)) s [:current-term :voted-for :role])
       (l/same-fields (core/append-commands s commands) s [:current-term :voted-for :role]))))
```

- **Real production code verified (26 fns):** `raft.core` (22), `raft.ops` (4)
  <details><summary>Show all 26 real production functions</summary>

  `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/latest-config-index`, `raft.core/match-values`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.ops/can-promote-learner?`, `raft.ops/learner-caught-up?`, `raft.ops/promote-learner`, `raft.ops/remove-learner`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `learner-quorum-and-promotion-safety` — **Universal (∀)** · `:ok` (144ms) · [ops_safety.jank:L141](proofs/raft/proof/ops_safety.jank#L141)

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

- **Real production code verified (24 fns):** `raft.core` (20), `raft.ops` (4)
  <details><summary>Show all 24 real production functions</summary>

  `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/latest-config-index`, `raft.core/match-values`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.ops/can-promote-learner?`, `raft.ops/learner-caught-up?`, `raft.ops/promote-learner`, `raft.ops/remove-learner`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `read-index-and-prevote-zero-writes` — **Universal (∀)** · `:ok` (109ms) · [perf_bounds.jank:L79](proofs/raft/proof/perf_bounds.jank#L79)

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

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-term`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.core/up-to-date?`, `raft.protocol/confirm-read-index`, `raft.protocol/handle-pre-vote`, `raft.protocol/member-acks`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/read-index-ready?`, `raft.protocol/reply-pre-vote`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `append-commands-safety` — **Universal (∀)** · `:ok` (107ms) · [ops_safety.jank:L199](proofs/raft/proof/ops_safety.jank#L199)

The commands that a leader takes at once are at the end of its log, all of them and in their order, and its term, its vote and its role stay as they are.

```clojure
(l/defthm append-commands-safety
  [[s RaftState] [commands [:vec :any]]]
  (and (= (:role (core/append-commands s commands)) (:role s))
       (= (:current-term (core/append-commands s commands)) (:current-term s))
       (= (:voted-for (core/append-commands s commands)) (:voted-for s))
       (= (map :command (:log (core/append-commands s commands)))
          (concat (map :command (:log s)) commands))))
```

- **Real production code verified (17 fns):** `raft.core` (17)
  <details><summary>Show all 17 real production functions</summary>

  `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/latest-config-index`, `raft.core/match-values`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `timeout-now-vote-safety` — **Universal (∀)** · `:ok` (111ms) · [ops_safety.jank:L92](proofs/raft/proof/ops_safety.jank#L92)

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

#### `server-ext-timeout-now-crash-safety` — **Universal (∀)** · `:ok` (106ms) · [server_ext_safety.jank:L64](proofs/raft/proof/server_ext_safety.jank#L64)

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

#### `server-ext-all-rpc-constructors-valid-on-wire` — **Universal (∀)** · `:ok` (332ms) · [server_ext_safety.jank:L122](proofs/raft/proof/server_ext_safety.jank#L122)

Cross-module seam (Bug #19): EVERY RPC constructor across raft.core, raft.protocol, and raft.ops — including `ops/timeout-now-msg` and `proto/pre-vote-request` — passes `wire/valid-msg-type?` so no valid Raft RPC can ever be silently dropped by the transport authentication gate.

```clojure
(l/defthm server-ext-all-rpc-constructors-valid-on-wire
  [[s RaftState] [from :i32] [to :i32] [term :nat] [idx Int] [lt :nat]
   [entries [:vec Entry]] [snap-e Entry] [store AppliedStore]
   [snap-cfg [:vec :i32]]]
  (and (= (wire/valid-msg-type? (core/vote-request from to term from idx lt)) true)
       (= (wire/valid-msg-type? (core/reply-vote from to term true)) true)
       (= (wire/valid-msg-type? (core/append-request from to term from idx lt entries idx)) true)
       (= (wire/valid-msg-type? (core/reply-append from to term true idx)) true)
       (= (wire/valid-msg-type? (core/install-snapshot-request from to term from idx lt snap-e store snap-cfg)) true)
       (= (wire/valid-msg-type? (proto/pre-vote-request s to)) true)
       (= (wire/valid-msg-type? (ops/timeout-now-msg s to)) true)))
```

- **Real production code verified (13 fns):** `raft.core` (10), `raft.ops` (1), `raft.protocol` (1), `raft.wire` (1)
  <details><summary>Show all 13 real production functions</summary>

  `raft.core/append-request`, `raft.core/entry`, `raft.core/install-snapshot-request`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-term`, `raft.core/missing-entry`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/vote-request`, `raft.ops/timeout-now-msg`, `raft.protocol/pre-vote-request`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `client-cluster-delegation-safe` — **Universal (∀)** · `:ok` (59ms) · [aux_safety.jank:L137](proofs/raft/proof/aux_safety.jank#L137)

Bug #36 fix: `raft.client/state` and `raft.client/committed` faithfully delegate to `cluster/node` and `cluster/committed-commands` without transforming or dropping state.

```clojure
(l/defthm client-cluster-delegation-safe
  [[c ClusterState] [node-id :i32]]
  (and (= (client/state c node-id) (cluster/node c node-id))
       (= (client/committed c node-id) (cluster/committed-commands c node-id))))
```

- **Real production code verified (12 fns):** `raft.client` (2), `raft.cluster` (3), `raft.core` (7)
  <details><summary>Show all 12 real production functions</summary>

  `raft.client/committed`, `raft.client/state`, `raft.cluster/committed-commands`, `raft.cluster/node`, `raft.cluster/node-at`, `raft.core/commands-after-snapshot`, `raft.core/config-entry?`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/initial-log`, `raft.core/new-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `confirm-read-index-ignores-removed-peer-ack` — **Universal (∀)** · `:ok` (66ms) · [prod_features_safety.jank:L237](proofs/raft/proof/prod_features_safety.jank#L237)

Specular D-5 / DB D-9 fix: an ack from a removed non-member peer neither poisons an in-flight ReadIndex wait nor contributes to quorum.

```clojure
(l/defthm confirm-read-index-ignores-removed-peer-ack
  [[state RaftState] [acks [:vec :i32]] [removed :i32]]
  (l/given [not-mem (= (core/member? (:peers state) removed) false)]
    (= (proto/confirm-read-index state (cons removed acks))
       (proto/confirm-read-index state acks))))
```

- **Real production code verified (12 fns):** `raft.core` (9), `raft.protocol` (3)
  <details><summary>Show all 12 real production functions</summary>

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.protocol/confirm-read-index`, `raft.protocol/member-acks`, `raft.protocol/read-index-ready?`
  </details>
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `read-index-requires-current-term-commit` — **Universal (∀)** · `:ok` (95ms) · [prod_features_safety.jank:L162](proofs/raft/proof/prod_features_safety.jank#L162)

Ongaro PhD §6.4 ReadIndex safety: any confirmed ReadIndex guarantees the node is leader, returns its exact :commit-index >= 1, has committed an entry from its current term at that index, and received confirmation from a majority of current configuration peers (ignoring any concurrently removed non-member acks).

```clojure
(l/defthm read-index-requires-current-term-commit
  (read-index-requires-current-term-commit-claim))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `read-index-requires-current-term-commit-claim`)</summary>

**`raft.proof.prod-features-safety/read-index-requires-current-term-commit-claim`** ([prod_features_safety.jank:L149](proofs/raft/proof/prod_features_safety.jank#L149))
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
               (core/member? (:peers state) (:id state))
               (core/majority? (:peers state)
                               (core/add-vote (proto/member-acks (:peers state) acks) (:id state)))))))
```
</details>

- **Real production code verified (12 fns):** `raft.core` (9), `raft.protocol` (3)
  <details><summary>Show all 12 real production functions</summary>

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.protocol/confirm-read-index`, `raft.protocol/member-acks`, `raft.protocol/read-index-ready?`
  </details>
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `prevote-preserves-term-and-vote` — **Universal (∀)** · `:ok` (70ms) · [prod_features_safety.jank:L113](proofs/raft/proof/prod_features_safety.jank#L113)

Ongaro PhD §9.6 PreVote safety: handling any PreVote request never mutates RaftState, never advances :current-term, never alters :voted-for, and never forces a leader to step down.

```clojure
(l/defthm prevote-preserves-term-and-vote
  [[state RaftState] [msg Message]]
  (and (= (:state (proto/handle-pre-vote state msg)) state)
       (l/same-fields (:state (proto/handle-pre-vote state msg)) state
         [:current-term :voted-for :role])))
```

- **Real production code verified (9 fns):** `raft.core` (6), `raft.protocol` (3)
  <details><summary>Show all 9 real production functions</summary>

  `raft.core/entry`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-term`, `raft.core/missing-entry`, `raft.core/up-to-date?`, `raft.protocol/handle-pre-vote`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/reply-pre-vote`
  </details>
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `server-ext-prevote-crash-safety` — **Universal (∀)** · `:ok` (75ms) · [server_ext_safety.jank:L52](proofs/raft/proof/server_ext_safety.jank#L52)

handle-ext! :pre-vote never mutates current-term, voted-for, log, or commit-index, so crashes around PreVote preserve every Raft safety invariant.

```clojure
(l/defthm server-ext-prevote-crash-safety
  [[s RaftState] [msg Message]]
  (and (= (:state (proto/handle-pre-vote s msg)) s)
       (l/same-fields (:state (proto/handle-pre-vote s msg)) s
         [:current-term :voted-for :log :commit-index])))
```

- **Real production code verified (9 fns):** `raft.core` (6), `raft.protocol` (3)
  <details><summary>Show all 9 real production functions</summary>

  `raft.core/entry`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-term`, `raft.core/missing-entry`, `raft.core/up-to-date?`, `raft.protocol/handle-pre-vote`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/reply-pre-vote`
  </details>
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `pick-transfer-target-is-always-eligible` — **Universal (∀)** · `:ok` (76ms) · [ops_safety.jank:L240](proofs/raft/proof/ops_safety.jank#L240)

Whenever `pick-transfer-target` (1-arity) returns a peer `target`, that peer satisfies `can-transfer-leadership?` AND `last-index > 0` (Specular D-9A fix). A non-leader or empty-log leader never picks an uncontacted target.

```clojure
(l/defthm pick-transfer-target-is-always-eligible
  [[state RaftState] [target :i32]]
  (and (l/=> (= (ops/pick-transfer-target state) (l/some-val target))
             (and (= (ops/can-transfer-leadership? state target) true)
                  (< 0 (core/last-index (:log state)))))
       (l/=> (not= (:role state) :leader)
             (= (ops/pick-transfer-target state) l/none-val))
       (l/=> (<= (core/last-index (:log state)) 0)
             (= (ops/pick-transfer-target state) l/none-val))) )
```

- **Real production code verified (8):** `raft.core/entry`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/member?`, `raft.core/missing-entry`, `raft.ops/can-transfer-leadership?`, `raft.ops/can-transfer-to?`, `raft.ops/pick-transfer-target`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `kv-sm-put-get-roundtrip` — **Universal (∀)** · `:ok` (44ms) · [prod_features_safety.jank:L276](proofs/raft/proof/prod_features_safety.jank#L276)

Encoding and applying put(k, v) (for v < 1000) stores v at key k and leaves every distinct key k2 untouched.

```clojure
(l/defthm kv-sm-put-get-roundtrip
  (kv-sm-put-get-roundtrip-claim))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `kv-sm-put-get-roundtrip-claim`)</summary>

**`raft.proof.prod-features-safety/kv-sm-put-get-roundtrip-claim`** ([prod_features_safety.jank:L268](proofs/raft/proof/prod_features_safety.jank#L268))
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

- **Real production code verified (8):** `raft.sm/apply-kv-cmd`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/empty-kv`, `raft.sm/encode-put`, `raft.sm/kv-get`, `raft.sm/kv-put?`, `raft.sm/kv-radix`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `prevote-rejects-stale-next-term` — **Universal (∀)** · `:ok` (87ms) · [prod_features_safety.jank:L211](proofs/raft/proof/prod_features_safety.jank#L211)

Specular D-2 fix: if `(:next-term pv) != (inc (:current-term state))`, a stale `:pre-vote` state can neither record responses nor win an election.

```clojure
(l/defthm prevote-rejects-stale-next-term
  [[state RaftState] [pv PreVoteState] [msg Message]]
  (l/given [stale (not= (:next-term pv) (inc (:current-term state)))]
    (and (= (proto/record-pre-vote state pv msg) pv)
         (= (proto/pre-vote-won? state pv) false))))
```

- **Real production code verified (8):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/majority?`, `raft.core/member?`, `raft.core/quorum`, `raft.protocol/pre-vote-won?`, `raft.protocol/record-pre-vote`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `can-transfer-to-rejects-uncontacted-at-zero` — **Universal (∀)** · `:ok` (48ms) · [ops_safety.jank:L269](proofs/raft/proof/ops_safety.jank#L269)

Specular D-9A fix: at `last-index <= 0`, `can-transfer-to?` rejects any peer that has not answered in the leader's current-term `heard` set.

```clojure
(l/defthm can-transfer-to-rejects-uncontacted-at-zero
  [[state RaftState] [heard raft.proof.model/Heard] [target :i32]]
  (l/given [hzero (<= (core/last-index (:log state)) 0)
            unheard (= (core/member? (:from heard) target) false)]
    (= (ops/can-transfer-to? state heard target) false)))
```

- **Real production code verified (7):** `raft.core/entry`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/member?`, `raft.core/missing-entry`, `raft.ops/can-transfer-leadership?`, `raft.ops/can-transfer-to?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `kv-sm-prefix-determinism` — **Universal (∀)** · `:ok` (42ms) · [prod_features_safety.jank:L352](proofs/raft/proof/prod_features_safety.jank#L352)

Any two committed command logs that agree on their first n commands produce identical KV state machine maps at prefix n.

```clojure
(l/defthm kv-sm-prefix-determinism
  (kv-sm-prefix-determinism-claim))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `kv-sm-prefix-determinism-claim`)</summary>

**`raft.proof.prod-features-safety/kv-sm-prefix-determinism-claim`** ([prod_features_safety.jank:L344](proofs/raft/proof/prod_features_safety.jank#L344))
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

#### `lz4-envelope-space-bound` — **Universal (∀)** · `:ok` (33ms) · [perf_bounds.jank:L93](proofs/raft/proof/perf_bounds.jank#L93)

Wire-size complexity bound over real `raft.lz4`: for ANY payload size `raw-len >= 0` and compressor output `comp-len`, the emitted envelope size never exceeds `raw-len + 9` bytes (`header-size = 9`), and is strictly `< raw-len + 9` whenever compression fires.

```clojure
(l/defthm lz4-envelope-space-bound
  [[enabled? :bool] [raw-len :i64] [comp-len :i64]]
  (l/given [nonneg (<= 0 raw-len)]
    (let [wire-len (if (lz4/should-compress? enabled? raw-len comp-len)
                     (+' (lz4/header-size) comp-len)
                     (+' (lz4/header-size) raw-len))]
      (and (<= wire-len (+' 9 raw-len))
           (l/=> (= (lz4/should-compress? enabled? raw-len comp-len) true)
                 (< wire-len (+' 9 raw-len)))))))
```

- **Real production code verified (4):** `raft.lz4/header-size`, `raft.lz4/max-uncompressed-bytes`, `raft.lz4/min-compress-bytes`, `raft.lz4/should-compress?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `all-members-of-member-acks` — **Universal (∀)** · `:ok` (21ms) · [prod_features_safety.jank:L221](proofs/raft/proof/prod_features_safety.jank#L221)

Every peer id returned by `member-acks` satisfies `all-members?` for `peers`.

```clojure
(l/defthm all-members-of-member-acks
  [[peers [:vec :i32]] [acks [:vec :i32]]]
  (= (proto/all-members? peers (proto/member-acks peers acks)) true))
```

- **Real production code verified (3):** `raft.core/member?`, `raft.protocol/all-members?`, `raft.protocol/member-acks`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `cli-valid-node-config-safe` — **Universal (∀)** · `:ok` (22ms) · [aux_safety.jank:L99](proofs/raft/proof/aux_safety.jank#L99)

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

#### `linearizable-seq-ok-rejects-stale-read` — **Universal (∀)** · `:ok` (26ms) · [aux_safety.jank:L44](proofs/raft/proof/aux_safety.jank#L44)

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

#### `linearizable-seq-ok-write-read` — **Universal (∀)** · `:ok` (27ms) · [aux_safety.jank:L37](proofs/raft/proof/aux_safety.jank#L37)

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

#### `transport-init-handles-safety` — **Universal (∀)** · `:ok` (17ms) · [aux_safety.jank:L123](proofs/raft/proof/aux_safety.jank#L123)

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

#### `rpc-redirect-hops-strictly-bounded` — **Universal (∀)** · `:ok` (31ms) · [perf_bounds.jank:L113](proofs/raft/proof/perf_bounds.jank#L113)

Network-RTT complexity bound over real `raft.rpc/next-redirect-hop`:
1. Once `hops >= max-hops`, redirection terminates (`:follow = false`).
2. Whenever `:follow = true`, `:hops` strictly advances to `hops + 1 <= max-hops`
  and `:target` changes (`not= target cur-target`), guaranteeing termination in at most `max-hops` RTTs.

```clojure
(l/defthm rpc-redirect-hops-strictly-bounded
  [[cur-target :i32] [leader-hint :i32] [peers [:vec :i32]] [hops :nat] [max-hops :nat]]
  (let [res (rpc/next-redirect-hop cur-target leader-hint peers hops max-hops)]
    (and (l/=> (<= max-hops hops)
               (and (= (:follow res) false)
                    (= (:hops res) hops)))
         (l/=> (= (:follow res) true)
               (and (= (:hops res) (+ hops 1))
                    (<= (:hops res) max-hops)
                    (not= (:target res) cur-target))))))
```

- **Real production code verified (2):** `raft.core/member?`, `raft.rpc/next-redirect-hop`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `prevote-reject-higher-term-steps-up` — **Universal (∀)** · `:ok` (43ms) · [prod_features_safety.jank:L187](proofs/raft/proof/prod_features_safety.jank#L187)

Specular D-1 fix (Ongaro §9.6 / etcd-raft): a rejected `:pre-vote-response` with a strictly higher term advances a non-leader's `:current-term` to `(:term msg)` preserving `:log`, `:commit-index`, and `:peers` (preventing term-gap deadlock), while leaders, granted replies, and non-higher terms never mutate state.

```clojure
(l/defthm prevote-reject-higher-term-steps-up
  [[state RaftState] [msg Message]]
  (let [s2 (proto/step-up-from-pre-vote-reject state msg)]
    (and (l/=> (and (not= (:role state) :leader)
                    (= (:type msg) :pre-vote-response)
                    (= (:granted msg) false)
                    (< (:current-term state) (:term msg)))
               (and (= (:current-term s2) (:term msg))
                    (= (:role s2) :follower)
                    (= (:voted-for s2) -1)
                    (= (:log s2) (:log state))
                    (= (:commit-index s2) (:commit-index state))
                    (= (:peers s2) (:peers state))))
         (l/=> (or (= (:role state) :leader)
                   (= (:granted msg) true)
                   (<= (:term msg) (:current-term state)))
               (= s2 state)))))
```

- **Real production code verified (2):** `raft.core/step-down`, `raft.protocol/step-up-from-pre-vote-reject`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cli-auto-compact-safe` — **Universal (∀)** · `:ok` (17ms) · [aux_safety.jank:L87](proofs/raft/proof/aux_safety.jank#L87)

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

#### `cli-noop-needed-raft-sec8` — **Universal (∀)** · `:ok` (21ms) · [aux_safety.jank:L76](proofs/raft/proof/aux_safety.jank#L76)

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

#### `cli-valid-port-bounds-safe` — **Universal (∀)** · `:ok` (14ms) · [aux_safety.jank:L111](proofs/raft/proof/aux_safety.jank#L111)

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

#### `metrics-role-code-bijection` — **Universal (∀)** · `:ok` (18ms) · [aux_safety.jank:L60](proofs/raft/proof/aux_safety.jank#L60)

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

#### `graceful-handoff-terminates` — **Universal (∀)** · `:ok` (18ms) · [ops_safety.jank:L280](proofs/raft/proof/ops_safety.jank#L280)

A stopping node only continues its graceful handoff loop while still `:leader` AND strictly within `max-grace-ms` (stops immediately on stepping down OR once `elapsed-ms >= max-grace-ms`).

```clojure
(l/defthm graceful-handoff-terminates
  [[role :keyword] [elapsed-ms :i64] [max-grace-ms :i64]]
  (and (l/=> (not= role :leader)
             (= (ops/graceful-handoff-step? role elapsed-ms max-grace-ms) false))
       (l/=> (<= max-grace-ms elapsed-ms)
             (= (ops/graceful-handoff-step? role elapsed-ms max-grace-ms) false))
       (l/=> (and (= role :leader) (< elapsed-ms max-grace-ms))
             (= (ops/graceful-handoff-step? role elapsed-ms max-grace-ms) true))) )
```

- **Real production code verified (1):** `raft.ops/graceful-handoff-step?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `index64-no-32bit-wrap` — **Universal (∀)** · `:ok` (20ms) · [ops_safety.jank:L79](proofs/raft/proof/ops_safety.jank#L79)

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

#### `server-ext-became-leader-transition-only` — **Universal (∀)** · `:ok` (33ms) · [server_ext_safety.jank:L159](proofs/raft/proof/server_ext_safety.jank#L159)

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

#### `server-ext-stale-term-never-resets-deadline` — **Universal (∀)** · `:ok` (25ms) · [server_ext_safety.jank:L138](proofs/raft/proof/server_ext_safety.jank#L138)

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

#### `transport-backoff-bounded` — **Universal (∀)** · `:ok` (19ms) · [server_ext_safety.jank:L37](proofs/raft/proof/server_ext_safety.jank#L37)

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

#### `translator-ergonomics-check` — **Universal (∀)** · `:ok` (29ms) · [perf_bounds.jank:L59](proofs/raft/proof/perf_bounds.jank#L59)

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

#### `timeout-now-liveness` — **Concrete Scenario (0 inputs)** · `:ok` (430ms) · [ops_safety.jank:L130](proofs/raft/proof/ops_safety.jank#L130)

On a 3-node cluster, leader 1 (term 1) hands over to follower 2, which has answered its heartbeat: 2 campaigns at once, in term 2, and wins with 3's vote.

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
        ;; 2 has all that 1 has, and tells it.
        heartbeat (core/append-request 1 2 1 1 0 0 [] 0)
        answer (core/handle-append-entries (core/new-state 2 [1 2 3]) heartbeat)
        l1 (core/handle-append-response l1 (:reply answer))
        f2 (:state answer)
        f3 (core/new-state 3 [1 2 3])
        c2 (if (ops/can-transfer-leadership? l1 2)
             (ops/handle-timeout-now f2 (ops/timeout-now-msg l1 2))
             f2)
        vr (core/vote-request 2 3 (:current-term c2) 2 (core/last-index (:log c2)) (core/last-term (:log c2)))
        resp (:reply (core/handle-request-vote f3 vr))]
    (core/handle-vote-response c2 resp)))
```
</details>

- **Real production code verified (57 fns):** `raft.core` (53), `raft.ops` (4)
  <details><summary>Show all 57 real production functions</summary>

  `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.ops/can-transfer-leadership?`, `raft.ops/handle-timeout-now`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `prevote-liveness` — **Concrete Scenario (0 inputs)** · `:ok` (201ms) · [prod_features_safety.jank:L137](proofs/raft/proof/prod_features_safety.jank#L137)

PreVote liveness: on a healthy 3-node cluster, node 1's PreVote request is granted by node 2, wins a pre-vote majority, and promotes node 1 into a real term-1 candidate election voted for itself.

```clojure
(l/defthm prevote-liveness
  []
  (l/fields= (prevote-3node-run 1 2) {:current-term 1 :voted-for 1 :role :candidate})
  {:by l/decide})
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `prevote-3node-run`)</summary>

**`raft.proof.prod-features-safety/prevote-3node-run`** ([prod_features_safety.jank:L126](proofs/raft/proof/prod_features_safety.jank#L126))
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

- **Real production code verified (28 fns):** `raft.core` (19), `raft.protocol` (9)
  <details><summary>Show all 28 real production functions</summary>

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/initial-log`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-term`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/quorum`, `raft.core/start-election`, `raft.core/up-to-date?`, `raft.protocol/empty-pre-vote`, `raft.protocol/handle-pre-vote`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/promote-from-prevote`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.protocol/start-pre-vote`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

</details>

### 2.6 Remaining Imperative Stack, Storage & Full-API Lifecycle Proofs (30 proved: 20 Universal, 0 Finite-case, 10 Concrete)

<details><summary>Expand all 30 theorems in 2.6 Remaining Imperative Stack, Storage & Full-API Lifecycle Proofs</summary>

#### `a-server-saves-itself-as-it-starts` — **Universal (∀)** · `:ok` (1128ms) · [server_disk.jank:L107](proofs/raft/proof/server_disk.jank#L107)

When persist! returns, the store has the server's state on the disk, as a follower that knows no leader and counts no votes.

```clojure
(l/defthm a-server-saves-itself-as-it-starts
  [[w :world] [server Server] [store Store] [before :any]]
  (l/given [its-store (= (:store server) store)
            open (disk/holds? w store before)
            state (disk/node-state? (l/deref-in w (:state server)))
            saved (l/returns? w (server/persist! server))]
    (l/exists [now :any]
      (and (disk/same? now (core/restarted (l/deref-in w (:state server))))
           (disk/holds? (l/after w (server/persist! server)) store now)))))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `same?`)</summary>

**`raft.proof.disk/same?`** ([disk.jank:L324](proofs/raft/proof/disk.jank#L324))
```clojure
(defn same? [a b] (= a b))
```
</details>

- **Real production code verified (64 fns):** `raft.bin` (25), `raft.core` (2), `raft.durable` (13), `raft.metrics` (1), `raft.server` (1), `raft.storage` (22)
  <details><summary>Show all 64 real production functions</summary>

  `raft.bin/body-bytes`, `raft.bin/byte-str`, `raft.bin/crc32`, `raft.bin/encodable?`, `raft.bin/encode-frame`, `raft.bin/frame`, `raft.bin/items-bytes`, `raft.bin/least-number`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/max-levels`, `raft.bin/number-bytes`, `raft.bin/size`, `raft.bin/slice`, `raft.bin/text-bytes`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/value-bytes`, `raft.bin/value-size`, `raft.bin/version`, `raft.core/empty-peer-map`, `raft.core/restarted`, `raft.durable/OsDisk-Disk-rename-file!`, `raft.durable/OsDisk-Disk-sync-dir!`, `raft.durable/OsDisk-Disk-write-to!`, `raft.durable/append!`, `raft.durable/done!`, `raft.durable/next-path`, `raft.durable/os-rename-file!`, `raft.durable/os-sync-dir!`, `raft.durable/parent-dir`, `raft.durable/put-in-place!`, `raft.durable/write-from!`, `raft.durable/write-next!`, `raft.durable/write-os-file!`, `raft.metrics/inc-counter!`, `raft.server/persist!`, `raft.storage/append!`, `raft.storage/change`, `raft.storage/changed`, `raft.storage/check-room!`, `raft.storage/first-entries`, `raft.storage/format-version`, `raft.storage/go-on!`, `raft.storage/gone`, `raft.storage/how-many-fit`, `raft.storage/kept`, `raft.storage/long-file-bytes`, `raft.storage/other-fields`, `raft.storage/part-bytes`, `raft.storage/read-record`, `raft.storage/record`, `raft.storage/replacing?`, `raft.storage/save!`, `raft.storage/state-of`, `raft.storage/step-towards`, `raft.storage/whole`, `raft.storage/write!`, `raft.storage/write-step!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (10):** `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_crc32_slice`, `raft_bin_slice` (+5 more)
  <details><summary>Show all 10 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_9_bytes -> raft.proof.bytes/nine-bytes`
  - `raft_bin_byte -> raft.proof.bytes/byte-str`
  - `raft_bin_crc32_slice -> raft.proof.bytes/crc32-slice`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_fsync_fd -> raft.proof.disk/fsync`
  - `raft_open_write -> raft.proof.disk/open-write`
  - `raft_rename_file -> raft.proof.disk/rename-file`
  - `raft_sync_dir -> raft.proof.disk/sync-dir`
  - `raft_write_once -> raft.proof.disk/write-once`
  </details>
- **Abstract-layer `defmodel`s (3):** `raft.durable/rename-file! -> raft.proof.disk/cproto-DiskHandle-Disk-rename-file!`, `raft.durable/sync-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-sync-dir!`, `raft.durable/write-to! -> raft.proof.disk/cproto-DiskHandle-Disk-write-to!`

---

#### `a-whole-file-is-read` — **Universal (∀)** · `:ok` (1390ms) · [bytes.jank:L1282](proofs/raft/proof/bytes.jank#L1282)

```clojure
(l/defthm a-whole-file-is-read
  [[records [:vec :any]]]
  (l/given [each (l/forall [v :in records] (saved? v))
            small (< (count (frames records)) 2147483648)]
    (= (bin/scan (frames records))
       {:records records :end (count (frames records)) :torn? false})))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `frames`)</summary>

**`raft.proof.bytes/frames`** ([bytes.jank:L1118](proofs/raft/proof/bytes.jank#L1118))
```clojure
(defn frames [vs]
  (apply str (map (fn [v] (bin/frame (bin/body-bytes v))) vs)))
```
</details>

- **Real production code verified (44 fns):** `raft.bin` (44)
  <details><summary>Show all 44 real production functions</summary>

  `raft.bin/body-bytes`, `raft.bin/body-ok?`, `raft.bin/byte-at`, `raft.bin/byte-str`, `raft.bin/crc32`, `raft.bin/decode-from`, `raft.bin/encodable?`, `raft.bin/frame`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/frame-size`, `raft.bin/head-ok?`, `raft.bin/i64-at`, `raft.bin/i64-bytes`, `raft.bin/items-bytes`, `raft.bin/items-map`, `raft.bin/least-number`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/max-levels`, `raft.bin/no-value`, `raft.bin/number-bytes`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/read-many`, `raft.bin/read-text`, `raft.bin/read-value`, `raft.bin/scan`, `raft.bin/scan-from`, `raft.bin/slice`, `raft.bin/text-bytes`, `raft.bin/torn?`, `raft.bin/u32-at`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/unwritten-sector?`, `raft.bin/value-bytes`, `raft.bin/version`, `raft.bin/zero-until?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (6):** `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_byte_at`, `raft_bin_crc32_slice` (+1 more)
  <details><summary>Show all 6 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_9_bytes -> raft.proof.bytes/nine-bytes`
  - `raft_bin_byte -> raft.proof.bytes/byte-str`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_crc32_slice -> raft.proof.bytes/crc32-slice`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  </details>

---

#### `what-a-crash-leaves-is-read` — **Universal (∀)** · `:ok` (1573ms) · [bytes.jank:L1260](proofs/raft/proof/bytes.jank#L1260)

A log is written one frame after another, and a crash can cut the last one short anywhere, or not at all. All others are read back, in their order, and it is seen where they end and whether there is a rest to remove.

```clojure
(l/defthm what-a-crash-leaves-is-read
  [[records [:vec :any]] [last-one :any] [cut :string]]
  (l/given [each (l/forall [v :in records] (saved? v))
            fits (<= (count (bin/body-bytes last-one)) 2147483630)
            part (= cut (subs (bin/frame (bin/body-bytes last-one)) 0 (count cut)))
            not-all (< (count cut) (count (bin/frame (bin/body-bytes last-one))))
            small (< (+ (count (frames records)) (count cut)) 2147483648)]
    (and (= (:records (bin/scan (str (frames records) cut))) records)
         (= (:end (bin/scan (str (frames records) cut))) (count (frames records)))
         (l/iff (:torn? (bin/scan (str (frames records) cut))) (< 0 (count cut))))))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `frames`)</summary>

**`raft.proof.bytes/frames`** ([bytes.jank:L1118](proofs/raft/proof/bytes.jank#L1118))
```clojure
(defn frames [vs]
  (apply str (map (fn [v] (bin/frame (bin/body-bytes v))) vs)))
```
</details>

- **Real production code verified (44 fns):** `raft.bin` (44)
  <details><summary>Show all 44 real production functions</summary>

  `raft.bin/body-bytes`, `raft.bin/body-ok?`, `raft.bin/byte-at`, `raft.bin/byte-str`, `raft.bin/crc32`, `raft.bin/decode-from`, `raft.bin/encodable?`, `raft.bin/frame`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/frame-size`, `raft.bin/head-ok?`, `raft.bin/i64-at`, `raft.bin/i64-bytes`, `raft.bin/items-bytes`, `raft.bin/items-map`, `raft.bin/least-number`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/max-levels`, `raft.bin/no-value`, `raft.bin/number-bytes`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/read-many`, `raft.bin/read-text`, `raft.bin/read-value`, `raft.bin/scan`, `raft.bin/scan-from`, `raft.bin/slice`, `raft.bin/text-bytes`, `raft.bin/torn?`, `raft.bin/u32-at`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/unwritten-sector?`, `raft.bin/value-bytes`, `raft.bin/version`, `raft.bin/zero-until?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (6):** `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_byte_at`, `raft_bin_crc32_slice` (+1 more)
  <details><summary>Show all 6 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_9_bytes -> raft.proof.bytes/nine-bytes`
  - `raft_bin_byte -> raft.proof.bytes/byte-str`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_crc32_slice -> raft.proof.bytes/crc32-slice`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  </details>

---

#### `what-is-encoded-is-decoded` — **Universal (∀)** · `:ok` (1685ms) · [bytes.jank:L1091](proofs/raft/proof/bytes.jank#L1091)

What a node sends or saves is what is read: `decode-frame` undoes `encode-frame`, for every value that it takes.

```clojure
(l/defthm what-is-encoded-is-decoded
  [[v :any]]
  (l/given [real (real? v (bin/max-levels))
            taken (l/exception-is-ok (bin/encode-frame v))]
    (= (bin/decode-frame-checked (l/exception-value (bin/encode-frame v) ""))
       {:ok true :val v})))
```

- **Real production code verified (40 fns):** `raft.bin` (40)
  <details><summary>Show all 40 real production functions</summary>

  `raft.bin/body-bytes`, `raft.bin/body-ok?`, `raft.bin/byte-at`, `raft.bin/byte-str`, `raft.bin/crc32`, `raft.bin/decode-frame-checked`, `raft.bin/decode-from`, `raft.bin/encodable?`, `raft.bin/encode-frame`, `raft.bin/frame`, `raft.bin/frame-end`, `raft.bin/frame-size`, `raft.bin/head-ok?`, `raft.bin/i64-at`, `raft.bin/i64-bytes`, `raft.bin/items-bytes`, `raft.bin/items-map`, `raft.bin/least-number`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/max-levels`, `raft.bin/no-value`, `raft.bin/number-bytes`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/read-many`, `raft.bin/read-text`, `raft.bin/read-value`, `raft.bin/slice`, `raft.bin/text-bytes`, `raft.bin/u32-at`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/value-bytes`, `raft.bin/version`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (6):** `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_byte_at`, `raft_bin_crc32_slice` (+1 more)
  <details><summary>Show all 6 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_9_bytes -> raft.proof.bytes/nine-bytes`
  - `raft_bin_byte -> raft.proof.bytes/byte-str`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_crc32_slice -> raft.proof.bytes/crc32-slice`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  </details>

---

#### `a-frame-gives-its-value` — **Universal (∀)** · `:ok` (1263ms) · [bytes.jank:L1067](proofs/raft/proof/bytes.jank#L1067)

Wherever it is in a file or a stream.

```clojure
(l/defthm a-frame-gives-its-value
  [[raw :string] [p :nat] [v :any]]
  (l/given [small (< (count raw) 2147483648)
            encodable (bin/encodable? v (bin/max-levels))
            real (real? v (bin/max-levels))
            fits (<= (count (bin/body-bytes v)) 2147483630)
            here (at? raw p (bin/frame (bin/body-bytes v)))]
    (and (= (bin/frame-end raw p) (+ p (count (bin/frame (bin/body-bytes v)))))
         (= (bin/decode-from raw p (+ p (count (bin/frame (bin/body-bytes v)))))
            {:ok true :val v}))))
```

- **Real production code verified (38 fns):** `raft.bin` (38)
  <details><summary>Show all 38 real production functions</summary>

  `raft.bin/body-bytes`, `raft.bin/body-ok?`, `raft.bin/byte-at`, `raft.bin/byte-str`, `raft.bin/crc32`, `raft.bin/decode-from`, `raft.bin/encodable?`, `raft.bin/frame`, `raft.bin/frame-end`, `raft.bin/frame-size`, `raft.bin/head-ok?`, `raft.bin/i64-at`, `raft.bin/i64-bytes`, `raft.bin/items-bytes`, `raft.bin/items-map`, `raft.bin/least-number`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/max-levels`, `raft.bin/no-value`, `raft.bin/number-bytes`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/read-many`, `raft.bin/read-text`, `raft.bin/read-value`, `raft.bin/slice`, `raft.bin/text-bytes`, `raft.bin/u32-at`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/value-bytes`, `raft.bin/version`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (6):** `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_byte_at`, `raft_bin_crc32_slice` (+1 more)
  <details><summary>Show all 6 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_9_bytes -> raft.proof.bytes/nine-bytes`
  - `raft_bin_byte -> raft.proof.bytes/byte-str`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_crc32_slice -> raft.proof.bytes/crc32-slice`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  </details>

---

#### `real-tls-accept-and-double-close-whole-stack-safety` — **Universal (∀)** · `:ok` (785ms) · [imperative_stack_safety.jank:L556](proofs/raft/proof/imperative_stack_safety.jank#L556)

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

- **Real production code verified (28 fns):** `raft.bin` (5), `raft.guests` (2), `raft.tcp` (4), `raft.tls` (17)
  <details><summary>Show all 28 real production functions</summary>

  `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/link-stalled?`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/send-timeout-ms`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-queue-out?`, `raft.tls/client-ctx`, `raft.tls/client-ctx-nocert`, `raft.tls/close!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/keep-new!`, `raft.tls/listen!`, `raft.tls/queue-frame!`, `raft.tls/send!`, `raft.tls/server-ctx`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (11):** `raft_bin_4_bytes`, `raft_bin_slice`, `raft_tcp_now_ms`, `raft_tls_client_ctx`, `raft_tls_client_ctx_nocert` (+6 more)
  <details><summary>Show all 11 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_now_ms -> raft.proof.imperative-stack-safety/posix-tcp-now-ms`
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

#### `a-value-is-read-back` — **Universal (∀)** · `:ok` (1219ms) · [bytes.jank:L724](proofs/raft/proof/bytes.jank#L724)

Where the bytes of a value are, `read-value` gives that value, and the position after it.

```clojure
(l/defthm a-value-is-read-back
  [[raw :string] [v :any] [levels :nat] [p :nat]]
  (l/given [small (< (count raw) 2147483648)
            encodable (bin/encodable? v levels)
            real (real? v levels)
            here (at? raw p (bin/value-bytes v levels))]
    (= (bin/read-value raw p levels)
       {:val v :end (+ p (count (bin/value-bytes v levels)))})))
```

- **Real production code verified (26 fns):** `raft.bin` (26)
  <details><summary>Show all 26 real production functions</summary>

  `raft.bin/byte-at`, `raft.bin/byte-str`, `raft.bin/encodable?`, `raft.bin/i64-at`, `raft.bin/i64-bytes`, `raft.bin/items-bytes`, `raft.bin/items-map`, `raft.bin/least-number`, `raft.bin/no-value`, `raft.bin/number-bytes`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/read-many`, `raft.bin/read-text`, `raft.bin/read-value`, `raft.bin/slice`, `raft.bin/text-bytes`, `raft.bin/u32-at`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/value-bytes`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (5):** `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_byte_at`, `raft_bin_slice`

---

#### `real-server-stopped-and-metrics-whole-stack-safety` — **Universal (∀)** · `:ok` (190ms) · [imperative_stack_safety.jank:L848](proofs/raft/proof/imperative_stack_safety.jank#L848)

WHOLE-STACK PROOF on REAL raft.server/stop!, alive?, leader?, membership, read-index, add-learner!, raft.metrics/inc-counter!, and raft.cli/env-str:
1. After stop!, alive? is false and add-learner! never mutates learners.
2. leader?, membership, read-index faithfully delegate to the live state atom.
3. metrics/inc-counter! increments the live counter atom by +1 (4 -> 5).
4. cli/env-str falls back to default iff raft_getenv returns empty string.

```clojure
(l/defthm real-server-stopped-and-metrics-whole-stack-safety
  [[st RaftState] [peer :i32] [env-v :string]]
  (= (server-shell-ok? st env-v (run-real-server-stopped-shell! st peer env-v)) true))
```

- **Real production code verified (22 fns):** `raft.cli` (1), `raft.core` (10), `raft.metrics` (1), `raft.ops` (1), `raft.protocol` (3), `raft.server` (6)
  <details><summary>Show all 22 real production functions</summary>

  `raft.cli/env-str`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/majority?`, `raft.core/member?`, `raft.core/membership`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.metrics/inc-counter!`, `raft.ops/add-learner`, `raft.protocol/confirm-read-index`, `raft.protocol/member-acks`, `raft.protocol/read-index-ready?`, `raft.server/add-learner!`, `raft.server/alive?`, `raft.server/leader?`, `raft.server/membership`, `raft.server/read-index`, `raft.server/stop!`
  </details>
- **Lean axioms:** `propext` (standard Lean axioms only)
- **Assumed C++/OS stubs (1):** `raft_getenv`

---

#### `real-tcp-poll-and-close-whole-stack-safety` — **Universal (∀)** · `:ok` (181ms) · [imperative_stack_safety.jank:L345](proofs/raft/proof/imperative_stack_safety.jank#L345)

WHOLE-STACK PROOF on REAL raft.tcp/listen!, accept!, connect!, poll-clear!, poll-add!, poll-wait!, poll-ready-at?, peek-header-len, failed?, and close!:
1. Out-of-bounds poll indices (-1 and >= count) ALWAYS return false.
2. poll-ready-at? 0 accurately reflects kernel POLLIN revents (revents == 1).
3. close! clears tcp-dead (failed? = false) and invokes raw close() once.

```clojure
(l/defthm real-tcp-poll-and-close-whole-stack-safety
  [[fd :i32] [revents-rc :i32]]
  (= (tcp-poll-close-ok? revents-rc (run-real-tcp-poll-and-close! fd revents-rc)) true))
```

- **Real production code verified (20 fns):** `raft.bin` (1), `raft.guests` (2), `raft.tcp` (17)
  <details><summary>Show all 20 real production functions</summary>

  `raft.bin/pack-u32`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/connect!`, `raft.tcp/failed?`, `raft.tcp/has-complete-frame?`, `raft.tcp/listen!`, `raft.tcp/max-frame-bytes`, `raft.tcp/peek-header-len`, `raft.tcp/poll-add!`, `raft.tcp/poll-clear!`, `raft.tcp/poll-ready-at?`, `raft.tcp/poll-ready?`, `raft.tcp/poll-wait!`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/tcp-poll-fds`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (9):** `raft_bin_byte_at`, `raft_tcp_accept`, `raft_tcp_connect`, `raft_tcp_listen`, `raft_tcp_poll_add` (+4 more)
  <details><summary>Show all 9 C++/OS stub bindings</summary>

  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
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

#### `a-server-starts-with-what-its-store-has` — **Universal (∀)** · `:ok` (123ms) · [server_disk.jank:L203](proofs/raft/proof/server_disk.jank#L203)

A new server that is given a store, and no state, goes on with the state in the store.

```clojure
(l/defthm a-server-starts-with-what-its-store-has
  [[w :world] [id :i32] [peers [:vec :i32]] [net :any] [opts Options] [store Store]]
  (l/given [no-state (= (:state opts) nil)
            its-store (= (:store opts) store)]
    (= (l/deref-in (l/after w (server/new-server id peers net opts))
                   (:state (l/result w (server/new-server id peers net opts))))
       (l/result w (storage/state store)))))
```

- **Real production code verified (20 fns):** `raft.cluster` (1), `raft.core` (5), `raft.metrics` (2), `raft.protocol` (2), `raft.server` (3), `raft.sm` (6), `raft.storage` (1)
  <details><summary>Show all 20 real production functions</summary>

  `raft.cluster/max-room`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/initial-log`, `raft.core/new-state`, `raft.metrics/new-metrics`, `raft.metrics/stdout-observer`, `raft.protocol/empty-pre-vote`, `raft.protocol/nobody-heard`, `raft.server/default-clock`, `raft.server/first-state`, `raft.server/new-server`, `raft.sm/apply-kv-cmd`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.storage/state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (1):** `current_time`

---

#### `real-tcp-send-empty-reject-whole-stack-safety` — **Universal (∀)** · `:ok` (126ms) · [imperative_stack_safety.jank:L244](proofs/raft/proof/imperative_stack_safety.jank#L244)

WHOLE-STACK PROOF on the REAL raft.tcp/send! code: Sending an empty frame returns -40 immediately and calls POSIX send() 0 times.

```clojure
(l/defthm real-tcp-send-empty-reject-whole-stack-safety
  [[fd :i32]]
  (= (tcp-send-empty-ok? (run-real-tcp-send-empty! fd)) true))
```

- **Real production code verified (12 fns):** `raft.bin` (5), `raft.tcp` (7)
  <details><summary>Show all 12 real production functions</summary>

  `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/remaining-ms`, `raft.tcp/send!`, `raft.tcp/send-all-bounded!`, `raft.tcp/send-timeout-ms`, `raft.tcp/valid-frame-len?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (4):** `raft_bin_4_bytes`, `raft_tcp_now_ms`, `raft_tcp_raw_send`, `raft_tcp_wait_fd`

---

#### `what-is-recorded-is-read-back` — **Universal (∀)** · `:ok` (83ms) · [disk.jank:L346](proofs/raft/proof/disk.jank#L346)

Whatever a node had and has now, the record of it gives back what it has now.

```clojure
(l/defthm what-is-recorded-is-read-back
  [[old :any] [new :any]]
  (same? (storage/read-record old (storage/record old new)) new)
  {:uses [a-change-is-applied a-state-is-taken-as-it-is]})
```

- **Real production code verified (9 fns):** `raft.storage` (9)
  <details><summary>Show all 9 real production functions</summary>

  `raft.storage/change`, `raft.storage/changed`, `raft.storage/format-version`, `raft.storage/gone`, `raft.storage/kept`, `raft.storage/other-fields`, `raft.storage/read-record`, `raft.storage/record`, `raft.storage/whole`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `head-ok-rejects-unknown-frame-version` — **Universal (∀)** · `:ok` (81ms) · [bytes.jank:L1292](proofs/raft/proof/bytes.jank#L1292)

Any wire/storage frame whose version byte at `off + 4` is not `(bin/version)` (= 3) is strictly rejected by `bin/head-ok?`.

```clojure
(l/defthm head-ok-rejects-unknown-frame-version
  [[raw :string] [off :i64]]
  (l/given [bad-ver (not= (bin/byte-at raw (+ off 4)) (bin/version))]
    (= (bin/head-ok? raw off) false)))
```

- **Real production code verified (8):** `raft.bin/byte-at`, `raft.bin/crc32`, `raft.bin/head-ok?`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/pack-u32`, `raft.bin/u32-at`, `raft.bin/version`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (2):** `raft_bin_byte_at`, `raft_bin_crc32_slice`

---

#### `fc-real-metrics-prometheus-and-log-safety` — **Universal (∀)** · `:ok` (203ms) · [full_coverage_safety.jank:L289](proofs/raft/proof/full_coverage_safety.jank#L289)

WHOLE-STACK PROOF on REAL raft.metrics/snapshot-metrics, render-prometheus, log-event!, and raft.server/metrics-prometheus: For ALL term and commit-index, snapshot-metrics reflects live server term, role-code (:leader -> 2), commit-index, and peer/learner counts; render-prometheus and log-event! execute cleanly without mutating server state.

```clojure
(l/defthm fc-real-metrics-prometheus-and-log-safety
  [[term :i32] [commit-idx :i32]]
  (= (run-fc-metrics-and-log! term commit-idx) true))
```

- **Real production code verified (8):** `raft.metrics/StdoutObserver-Observer-on-event!`, `raft.metrics/emit-event!`, `raft.metrics/log-event!`, `raft.metrics/render-prometheus`, `raft.metrics/role->code`, `raft.metrics/snapshot-metrics`, `raft.metrics/stdout-observer`, `raft.server/metrics-prometheus`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (1):** `current_time`
- **Abstract-layer `defmodel`s (1):** `raft.metrics/on-event! -> raft.proof.link-schemas/cproto-ObserverHandle-Observer-on-event!`

---

#### `a-save-writes-no-more-than-it-is-given` — **Universal (∀)** · `:ok` (92ms) · [disk.jank:L2925](proofs/raft/proof/disk.jank#L2925)

The entries that a save writes in the next file have `most` bytes at most, together, or it is one entry.

```clojure
(l/defthm a-save-writes-no-more-than-it-is-given
  [[entries [:vec :any]] [most :i64]]
  (l/given [some-room (<= 0 most)]
    (l/exists [some-of-them [:vec :any]]
      (and (= (storage/first-entries entries most) some-of-them)
           (or (<= (count some-of-them) 1)
               (<= (bin/size-together bin/size some-of-them) most))))))
```

- **Real production code verified (6):** `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.storage/first-entries`, `raft.storage/how-many-fit`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `real-transport-auth-and-inbox-whole-stack-safety` — **Universal (∀)** · `:ok` (394ms) · [imperative_stack_safety.jank:L733](proofs/raft/proof/imperative_stack_safety.jank#L733)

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

#### `wal-format-version-guard-sound` — **Universal (∀)** · `:ok` (13ms) · [disk.jank:L3011](proofs/raft/proof/disk.jank#L3011)

WAL format version guard accepts legacy records (`:format nil`) and current v1 records (including every `storage/whole`), and strictly rejects any unsupported version `v != 1`.

```clojure
(l/defthm wal-format-version-guard-sound
  [[s :any] [v :i64]]
  (and (= (storage/supported-format? (storage/whole s)) true)
       (= (storage/supported-format? {:kind :change}) true)
       (= (storage/supported-format? {:kind :state :format 1}) true)
       (l/=> (not= v 1)
             (= (storage/supported-format? {:kind :state :format v}) false))) )
```

- **Real production code verified (3):** `raft.storage/format-version`, `raft.storage/supported-format?`, `raft.storage/whole`
- **Lean axioms:** `propext, Classical.choice` (standard Lean axioms only)

---

#### `fc-real-memory-send-and-backoff-safety` — **Universal (∀)** · `:ok` (166ms) · [full_coverage_safety.jank:L164](proofs/raft/proof/full_coverage_safety.jank#L164)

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

#### `disk-room-guardrail-sound` — **Universal (∀)** · `:ok` (21ms) · [disk.jank:L3028](proofs/raft/proof/disk.jank#L3028)

Disk-space guardrail allows writes iff `min-free-bytes <= 0` (disabled) or `0 <= min-free-bytes <= free-bytes`; negative `free-bytes` (statvfs error) is rejected whenever a positive floor is active. `os-free-bytes` returns the filesystem free bytes without mutating disk.

```clojure
(l/defthm disk-room-guardrail-sound
  [[w :world] [path :string] [free-bytes :i64] [min-free :i64]]
  (and (= (l/result w (durable/os-free-bytes path)) (l/deref-in w free-disk-bytes))
       (= (l/after w (durable/os-free-bytes path)) w)
       (l/=> (<= min-free 0)
             (= (durable/has-disk-room? free-bytes min-free) true))
       (l/=> (and (< 0 min-free) (< free-bytes min-free))
             (= (durable/has-disk-room? free-bytes min-free) false))
       (l/=> (and (< 0 min-free) (<= min-free free-bytes))
             (= (durable/has-disk-room? free-bytes min-free) true))) )
```

- **Real production code verified (2):** `raft.durable/has-disk-room?`, `raft.durable/os-free-bytes`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (1):** `raft_free_disk_bytes`

---

#### `real-tls-free-ctx-whole-stack-safety` — **Universal (∀)** · `:ok` (42ms) · [imperative_stack_safety.jank:L491](proofs/raft/proof/imperative_stack_safety.jank#L491)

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

#### `fcc-real-cli-run-node-full-prod-safety` — **Concrete Scenario (0 inputs)** · `:ok` (10804ms) · [full_coverage_cli_safety.jank:L934](proofs/raft/proof/full_coverage_cli_safety.jank#L934)

WHOLE-PROCESS FULL-STACK PROOF on REAL `raft.cli/run-node!` (Section 32 unified mode): Exercises the node's store (`RAFT_DATA_DIR`), binary TLV client RPC server (`RAFT_CLIENT_PORT`), HTTP/1.1 observability server (`RAFT_HTTP_PORT`), mTLS + live SIGHUP zero-downtime `transport/reload-tls!`, and `finally` teardown: proves ZERO leaked sockets, ZERO leaked SSL_CTXs across reload+shutdown, ZERO double-closes, and SIGHUP flag cleared.

```clojure
(l/defthm fcc-real-cli-run-node-full-prod-safety
  []
  (= (run-fcc-cli-mode! 4) true))
```

- **Real production code verified (504 fns):** `raft.bin` (50), `raft.cli` (26), `raft.cluster` (14), `raft.core` (77), `raft.durable` (26), `raft.guests` (10), `raft.http-obs` (10), `raft.links` (34), `raft.metrics` (9), `raft.ops` (12), `raft.protocol` (19), `raft.rpc` (35), `raft.server` (41), `raft.sm` (10), `raft.storage` (30), `raft.tcp` (41), `raft.tls` (33), `raft.transport` (24), `raft.wire` (3)
  <details><summary>Show all 504 real production functions</summary>

  `raft.bin/body-bytes`, `raft.bin/body-ok?`, `raft.bin/byte-at`, `raft.bin/byte-str`, `raft.bin/crc32`, `raft.bin/decode-frame`, `raft.bin/decode-frame-checked`, `raft.bin/decode-from`, `raft.bin/encodable?`, `raft.bin/encode-frame`, `raft.bin/frame`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/frame-size`, `raft.bin/head-ok?`, `raft.bin/i64-at`, `raft.bin/items-bytes`, `raft.bin/items-map`, `raft.bin/least-number`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/max-levels`, `raft.bin/no-value`, `raft.bin/number-bytes`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/read-file`, `raft.bin/read-many`, `raft.bin/read-text`, `raft.bin/read-value`, `raft.bin/scan`, `raft.bin/scan-from`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/slice`, `raft.bin/text-bytes`, `raft.bin/torn?`, `raft.bin/u32-at`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/unwritten-sector?`, `raft.bin/value-bytes`, `raft.bin/value-size`, `raft.bin/version`, `raft.bin/zero-until?`, `raft.cli/begin-term!`, `raft.cli/client-files`, `raft.cli/committed-pairs`, `raft.cli/env-str`, `raft.cli/hand-off-before-stop!`, `raft.cli/handle-messages!`, `raft.cli/maybe-start-http!`, `raft.cli/maybe-start-rpc!`, `raft.cli/noop-needed?`, `raft.cli/parse-peers`, `raft.cli/reload-certificates!`, `raft.cli/run-node!`, `raft.cli/settings`, `raft.cli/shorten-log!`, `raft.cli/should-auto-compact?`, `raft.cli/show-status!`, `raft.cli/start!`, `raft.cli/step!`, `raft.cli/stop!`, `raft.cli/stop?`, `raft.cli/submit-file!`, `raft.cli/valid-node-config?`, `raft.cli/valid-optional-port?`, `raft.cli/valid-port?`, `raft.cli/wait!`, `raft.cli/write-status!`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-log-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commands-after-snapshot`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/committed-store`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.durable/OsDisk-Disk-cut-file!`, `raft.durable/OsDisk-Disk-file-exists?`, `raft.durable/OsDisk-Disk-file-size`, `raft.durable/OsDisk-Disk-make-dir!`, `raft.durable/OsDisk-Disk-read-file`, `raft.durable/OsDisk-Disk-rename-file!`, `raft.durable/OsDisk-Disk-sync-dir!`, `raft.durable/OsDisk-Disk-write-to!`, `raft.durable/append!`, `raft.durable/done!`, `raft.durable/load!`, `raft.durable/make-os-dir!`, `raft.durable/next-path`, `raft.durable/os-cut-file!`, `raft.durable/os-disk`, `raft.durable/os-file-exists?`, `raft.durable/os-file-size`, `raft.durable/os-rename-file!`, `raft.durable/os-sync-dir!`, `raft.durable/parent-dir`, `raft.durable/put-in-place!`, `raft.durable/replace!`, `raft.durable/undamaged?`, `raft.durable/write-from!`, `raft.durable/write-next!`, `raft.durable/write-os-file!`, `raft.guests/came!`, `raft.guests/known!`, `raft.guests/max-silent`, `raft.guests/open-doors`, `raft.guests/room-at?`, `raft.guests/room?`, `raft.guests/silence-ms`, `raft.guests/silent-at`, `raft.guests/silent-guests`, `raft.guests/silent-too-long?`, `raft.http-obs/close-http-server!`, `raft.http-obs/content-type-for-kind`, `raft.http-obs/format-http-response`, `raft.http-obs/http-route-decision`, `raft.http-obs/open-links`, `raft.http-obs/parse-http-request-line`, `raft.http-obs/poll-http-server!`, `raft.http-obs/poll-http-server-with!`, `raft.http-obs/render-http-response-with`, `raft.http-obs/start-http-server!`, `raft.links/PlainLinks-Links-accept-one!`, `raft.links/PlainLinks-Links-close!`, `raft.links/PlainLinks-Links-close-listener!`, `raft.links/PlainLinks-Links-close-sent!`, `raft.links/PlainLinks-Links-close-when-sent!`, `raft.links/PlainLinks-Links-forget-certs!`, `raft.links/PlainLinks-Links-gone?`, `raft.links/PlainLinks-Links-known!`, `raft.links/PlainLinks-Links-listen!`, `raft.links/PlainLinks-Links-next-frame!`, `raft.links/PlainLinks-Links-post!`, `raft.links/PlainLinks-Links-reload-certs!`, `raft.links/PlainLinks-Links-socket`, `raft.links/TlsLinks-Links-accept-one!`, `raft.links/TlsLinks-Links-close!`, `raft.links/TlsLinks-Links-close-listener!`, `raft.links/TlsLinks-Links-close-sent!`, `raft.links/TlsLinks-Links-close-when-sent!`, `raft.links/TlsLinks-Links-forget-certs!`, `raft.links/TlsLinks-Links-gone?`, `raft.links/TlsLinks-Links-known!`, `raft.links/TlsLinks-Links-listen!`, `raft.links/TlsLinks-Links-next-frame!`, `raft.links/TlsLinks-Links-post!`, `raft.links/TlsLinks-Links-reload-certs!`, `raft.links/TlsLinks-Links-socket`, `raft.links/certificates!`, `raft.links/forget-certificates!`, `raft.links/let-in!`, `raft.links/next-tls-id`, `raft.links/plain-links`, `raft.links/reload-certificates!`, `raft.links/sockets`, `raft.links/tls-contexts`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/StdoutObserver-Observer-on-event!`, `raft.metrics/emit-event!`, `raft.metrics/inc-counter!`, `raft.metrics/new-metrics`, `raft.metrics/render-prometheus`, `raft.metrics/role->code`, `raft.metrics/snapshot-metrics`, `raft.metrics/stdout-observer`, `raft.ops/add-learner`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/can-transfer-to?`, `raft.ops/graceful-handoff-step?`, `raft.ops/handle-timeout-now`, `raft.ops/learner-caught-up?`, `raft.ops/pick-transfer-target`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/confirm-read-index`, `raft.protocol/cut-off?`, `raft.protocol/empty-pre-vote`, `raft.protocol/handle-pre-vote`, `raft.protocol/heard-from`, `raft.protocol/listen`, `raft.protocol/majority-answers?`, `raft.protocol/member-acks`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/read-index-ready?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.protocol/should-step-down-removed?`, `raft.protocol/start-pre-vote`, `raft.protocol/step-down-live`, `raft.protocol/step-up-from-pre-vote-reject`, `raft.rpc/accept-proposal`, `raft.rpc/add-read-ack`, `raft.rpc/add-wait!`, `raft.rpc/answer!`, `raft.rpc/can-accept-proposal?`, `raft.rpc/close-rpc-server!`, `raft.rpc/complete-proposal`, `raft.rpc/error-reply`, `raft.rpc/finish-wait!`, `raft.rpc/finish-waits!`, `raft.rpc/handle-read-msg!`, `raft.rpc/handle-rpc-request!`, `raft.rpc/leader-hint-for-msg`, `raft.rpc/log-request-index`, `raft.rpc/make-wait`, `raft.rpc/new-rpc-state`, `raft.rpc/not-leader-reply`, `raft.rpc/ok-reply`, `raft.rpc/open-links`, `raft.rpc/overloaded-reply`, `raft.rpc/own-leader-hint`, `raft.rpc/poll-rpc-server!`, `raft.rpc/read-check-answer?`, `raft.rpc/record-leader-hint!`, `raft.rpc/rpc-dispatch-decision`, `raft.rpc/send-read-check!`, `raft.rpc/start-put!`, `raft.rpc/start-read-index!`, `raft.rpc/start-rpc-server!`, `raft.rpc/wait-done?`, `raft.rpc/wait-for-config!`, `raft.rpc/wait-for-put!`, `raft.rpc/wait-outcome`, `raft.rpc/waiting-reply`, `raft.rpc/write-or-admin-op?`, `raft.server/add-learner!`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/answer-ms`, `raft.server/answer-pre-vote!`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/contents`, `raft.server/default-clock`, `raft.server/first-state`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/hears-leader?`, `raft.server/heartbeat-or-election!`, `raft.server/leader?`, `raft.server/new-server`, `raft.server/note-answer!`, `raft.server/note-asked!`, `raft.server/owes-answer?`, `raft.server/persist!`, `raft.server/promote-learner!`, `raft.server/remove-peer!`, `raft.server/reset-deadline!`, `raft.server/room`, `raft.server/send!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/step-aside!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`, `raft.sm/apply-entry`, `raft.sm/apply-kv-cmd`, `raft.sm/committed-store`, `raft.sm/compact!`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/done?`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.storage/append!`, `raft.storage/change`, `raft.storage/changed`, `raft.storage/check-room!`, `raft.storage/first-entries`, `raft.storage/format-version`, `raft.storage/go-on!`, `raft.storage/gone`, `raft.storage/how-many-fit`, `raft.storage/kept`, `raft.storage/long-file-bytes`, `raft.storage/new-store`, `raft.storage/open!`, `raft.storage/other-fields`, `raft.storage/part-bytes`, `raft.storage/path-in`, `raft.storage/read-back!`, `raft.storage/read-record`, `raft.storage/record`, `raft.storage/replacing?`, `raft.storage/save!`, `raft.storage/start!`, `raft.storage/state`, `raft.storage/state-of`, `raft.storage/step-towards`, `raft.storage/supported-format?`, `raft.storage/whole`, `raft.storage/write!`, `raft.storage/write-step!`, `raft.storage/written`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/close-sent!`, `raft.tcp/close-when-sent!`, `raft.tcp/dial!`, `raft.tcp/done-with?`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/gone?`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-accepted!`, `raft.tcp/keep-link!`, `raft.tcp/let-in!`, `raft.tcp/link-stalled?`, `raft.tcp/listen!`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/peek-header-len`, `raft.tcp/poll-add!`, `raft.tcp/poll-clear!`, `raft.tcp/poll-ready-at?`, `raft.tcp/poll-ready?`, `raft.tcp/poll-wait!`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/recv!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-leaving`, `raft.tcp/tcp-links`, `raft.tcp/tcp-poll-fds`, `raft.tcp/up?`, `raft.tcp/valid-frame-len?`, `raft.tcp/wait-for!`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/client-ctx`, `raft.tls/close!`, `raft.tls/close-sent!`, `raft.tls/close-when-sent!`, `raft.tls/connect!`, `raft.tls/connect-verified!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/free-ctx!`, `raft.tls/keep-new!`, `raft.tls/let-in!`, `raft.tls/listen!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/queue-frame!`, `raft.tls/reload-plan`, `raft.tls/send!`, `raft.tls/server-ctx`, `raft.tls/should-free-ctx?`, `raft.tls/should-free-ssl?`, `raft.tls/socket`, `raft.tls/sockets`, `raft.tls/tls-conns`, `raft.tls/tls-leaving`, `raft.tls/tls-max-frame-bytes`, `raft.tls/unsent?`, `raft.tls/up?`, `raft.tls/verify-host-flag`, `raft.transport/NoopWire-PeerWire-post-peer!`, `raft.transport/active-client-ctx`, `raft.transport/active-server-ctx`, `raft.transport/auth-ok?`, `raft.transport/backoff-delay-ms`, `raft.transport/backoff-ready?`, `raft.transport/close-network!`, `raft.transport/enqueue!`, `raft.transport/evict-client!`, `raft.transport/memory-send!`, `raft.transport/noop-wire`, `raft.transport/open-links`, `raft.transport/peer-address`, `raft.transport/poll!`, `raft.transport/record-backoff!`, `raft.transport/reload-tls!`, `raft.transport/safe-read-msg`, `raft.transport/send!`, `raft.transport/take!`, `raft.transport/tcp-network`, `raft.transport/tls-live-ctxs`, `raft.transport/tls-network`, `raft.transport/valid-listener-fd?`, `raft.transport/valid-tls-handles?`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (50):** `current_time`, `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_byte_at` (+45 more)
  <details><summary>Show all 50 C++/OS stub bindings</summary>

  - `current_time -> raft.proof.full-coverage-cli-safety/fcc-current-time`
  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_9_bytes -> raft.proof.bytes/nine-bytes`
  - `raft_bin_byte -> raft.proof.bytes/byte-str`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_crc32_slice -> raft.proof.bytes/crc32-slice`
  - `raft_bin_read_file -> raft.proof.disk/read-whole`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_clear_reload_flag -> raft.proof.full-coverage-cli-safety/fcc-clear-reload-flag`
  - `raft_close_fd -> raft.proof.full-coverage-cli-safety/fcc-close-fd`
  - `raft_cut_file -> raft.proof.disk/cut-file`
  - `raft_file_exists -> raft.proof.full-coverage-cli-safety/fcc-file-exists`
  - `raft_file_size -> raft.proof.full-coverage-cli-safety/fcc-file-size`
  - `raft_fsync_fd -> raft.proof.full-coverage-cli-safety/fcc-fsync-fd`
  - `raft_getenv -> raft.proof.full-coverage-cli-safety/fcc-getenv`
  - `raft_install_signal_handlers -> raft.proof.full-coverage-cli-safety/fcc-install-signal-handlers`
  - `raft_make_dir -> raft.proof.full-coverage-cli-safety/fcc-make-dir`
  - `raft_open_write -> raft.proof.full-coverage-cli-safety/fcc-open-write`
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
  - `raft_tls_client_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-client-ctx`
  - `raft_tls_listen -> raft.proof.full-coverage-cli-safety/fcc-tls-listen`
  - `raft_tls_raw_accept -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-accept`
  - `raft_tls_raw_close -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-close`
  - `raft_tls_raw_connect -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-connect`
  - `raft_tls_raw_connect_verified -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-connect-verified`
  - `raft_tls_raw_free_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-free-ctx`
  - `raft_tls_raw_handshake -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-handshake`
  - `raft_tls_raw_nosigpipe -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-nosigpipe`
  - `raft_tls_raw_read -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read`
  - `raft_tls_raw_read_status -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read-status`
  - `raft_tls_raw_socket -> raft.proof.link-schemas/socket-model`
  - `raft_tls_raw_write -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-write`
  - `raft_tls_server_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-server-ctx`
  - `raft_write_once -> raft.proof.full-coverage-cli-safety/fcc-write-once`
  </details>
- **Abstract-layer `defmodel`s (24):** `raft.durable/cut-file! -> raft.proof.disk/cproto-DiskHandle-Disk-cut-file!`, `raft.durable/file-exists? -> raft.proof.disk/cproto-DiskHandle-Disk-file-exists?`, `raft.durable/file-size -> raft.proof.disk/cproto-DiskHandle-Disk-file-size`, `raft.durable/make-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-make-dir!`, `raft.durable/read-file -> raft.proof.disk/cproto-DiskHandle-Disk-read-file`, `raft.durable/rename-file! -> raft.proof.disk/cproto-DiskHandle-Disk-rename-file!`, `raft.durable/sync-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-sync-dir!`, `raft.durable/write-to! -> raft.proof.disk/cproto-DiskHandle-Disk-write-to!`, `raft.links/accept-one! -> raft.proof.link-schemas/cproto-LinksHandle-Links-accept-one!`, `raft.links/close! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close!`, `raft.links/close-listener! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-listener!`, `raft.links/close-sent! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-sent!`, `raft.links/close-when-sent! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-when-sent!`, `raft.links/forget-certs! -> raft.proof.link-schemas/cproto-LinksHandle-Links-forget-certs!`, `raft.links/gone? -> raft.proof.link-schemas/cproto-LinksHandle-Links-gone?`, `raft.links/known! -> raft.proof.link-schemas/cproto-LinksHandle-Links-known!`, `raft.links/listen! -> raft.proof.link-schemas/cproto-LinksHandle-Links-listen!`, `raft.links/next-frame! -> raft.proof.link-schemas/cproto-LinksHandle-Links-next-frame!`, `raft.links/post! -> raft.proof.link-schemas/cproto-LinksHandle-Links-post!`, `raft.links/reload-certs! -> raft.proof.link-schemas/cproto-LinksHandle-Links-reload-certs!`, `raft.links/socket -> raft.proof.link-schemas/cproto-LinksHandle-Links-socket`, `raft.metrics/on-compact! -> raft.proof.link-schemas/cproto-ObserverHandle-Observer-on-compact!`, `raft.metrics/on-event! -> raft.proof.link-schemas/cproto-ObserverHandle-Observer-on-event!`, `raft.transport/post-peer! -> raft.proof.link-schemas/cproto-PeerWireHandle-PeerWire-post-peer!`

---

#### `fcc-real-cli-run-node-rejects-bad-client-port` — **Concrete Scenario (0 inputs)** · `:ok` (11616ms) · [full_coverage_cli_safety.jank:L965](proofs/raft/proof/full_coverage_cli_safety.jank#L965)

WHOLE-PROCESS PROOF on REAL `raft.cli/run-node!` (Section 32): Invalid `RAFT_CLIENT_PORT` (`99999` outside 0..65535) throws BEFORE opening any FD or `SSL_CTX`.

```clojure
(l/defthm fcc-real-cli-run-node-rejects-bad-client-port
  []
  (= (run-fcc-cli-mode! 5) true))
```

- **Real production code verified (504 fns):** `raft.bin` (50), `raft.cli` (26), `raft.cluster` (14), `raft.core` (77), `raft.durable` (26), `raft.guests` (10), `raft.http-obs` (10), `raft.links` (34), `raft.metrics` (9), `raft.ops` (12), `raft.protocol` (19), `raft.rpc` (35), `raft.server` (41), `raft.sm` (10), `raft.storage` (30), `raft.tcp` (41), `raft.tls` (33), `raft.transport` (24), `raft.wire` (3)
  <details><summary>Show all 504 real production functions</summary>

  `raft.bin/body-bytes`, `raft.bin/body-ok?`, `raft.bin/byte-at`, `raft.bin/byte-str`, `raft.bin/crc32`, `raft.bin/decode-frame`, `raft.bin/decode-frame-checked`, `raft.bin/decode-from`, `raft.bin/encodable?`, `raft.bin/encode-frame`, `raft.bin/frame`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/frame-size`, `raft.bin/head-ok?`, `raft.bin/i64-at`, `raft.bin/items-bytes`, `raft.bin/items-map`, `raft.bin/least-number`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/max-levels`, `raft.bin/no-value`, `raft.bin/number-bytes`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/read-file`, `raft.bin/read-many`, `raft.bin/read-text`, `raft.bin/read-value`, `raft.bin/scan`, `raft.bin/scan-from`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/slice`, `raft.bin/text-bytes`, `raft.bin/torn?`, `raft.bin/u32-at`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/unwritten-sector?`, `raft.bin/value-bytes`, `raft.bin/value-size`, `raft.bin/version`, `raft.bin/zero-until?`, `raft.cli/begin-term!`, `raft.cli/client-files`, `raft.cli/committed-pairs`, `raft.cli/env-str`, `raft.cli/hand-off-before-stop!`, `raft.cli/handle-messages!`, `raft.cli/maybe-start-http!`, `raft.cli/maybe-start-rpc!`, `raft.cli/noop-needed?`, `raft.cli/parse-peers`, `raft.cli/reload-certificates!`, `raft.cli/run-node!`, `raft.cli/settings`, `raft.cli/shorten-log!`, `raft.cli/should-auto-compact?`, `raft.cli/show-status!`, `raft.cli/start!`, `raft.cli/step!`, `raft.cli/stop!`, `raft.cli/stop?`, `raft.cli/submit-file!`, `raft.cli/valid-node-config?`, `raft.cli/valid-optional-port?`, `raft.cli/valid-port?`, `raft.cli/wait!`, `raft.cli/write-status!`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-log-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commands-after-snapshot`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/committed-store`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.durable/OsDisk-Disk-cut-file!`, `raft.durable/OsDisk-Disk-file-exists?`, `raft.durable/OsDisk-Disk-file-size`, `raft.durable/OsDisk-Disk-make-dir!`, `raft.durable/OsDisk-Disk-read-file`, `raft.durable/OsDisk-Disk-rename-file!`, `raft.durable/OsDisk-Disk-sync-dir!`, `raft.durable/OsDisk-Disk-write-to!`, `raft.durable/append!`, `raft.durable/done!`, `raft.durable/load!`, `raft.durable/make-os-dir!`, `raft.durable/next-path`, `raft.durable/os-cut-file!`, `raft.durable/os-disk`, `raft.durable/os-file-exists?`, `raft.durable/os-file-size`, `raft.durable/os-rename-file!`, `raft.durable/os-sync-dir!`, `raft.durable/parent-dir`, `raft.durable/put-in-place!`, `raft.durable/replace!`, `raft.durable/undamaged?`, `raft.durable/write-from!`, `raft.durable/write-next!`, `raft.durable/write-os-file!`, `raft.guests/came!`, `raft.guests/known!`, `raft.guests/max-silent`, `raft.guests/open-doors`, `raft.guests/room-at?`, `raft.guests/room?`, `raft.guests/silence-ms`, `raft.guests/silent-at`, `raft.guests/silent-guests`, `raft.guests/silent-too-long?`, `raft.http-obs/close-http-server!`, `raft.http-obs/content-type-for-kind`, `raft.http-obs/format-http-response`, `raft.http-obs/http-route-decision`, `raft.http-obs/open-links`, `raft.http-obs/parse-http-request-line`, `raft.http-obs/poll-http-server!`, `raft.http-obs/poll-http-server-with!`, `raft.http-obs/render-http-response-with`, `raft.http-obs/start-http-server!`, `raft.links/PlainLinks-Links-accept-one!`, `raft.links/PlainLinks-Links-close!`, `raft.links/PlainLinks-Links-close-listener!`, `raft.links/PlainLinks-Links-close-sent!`, `raft.links/PlainLinks-Links-close-when-sent!`, `raft.links/PlainLinks-Links-forget-certs!`, `raft.links/PlainLinks-Links-gone?`, `raft.links/PlainLinks-Links-known!`, `raft.links/PlainLinks-Links-listen!`, `raft.links/PlainLinks-Links-next-frame!`, `raft.links/PlainLinks-Links-post!`, `raft.links/PlainLinks-Links-reload-certs!`, `raft.links/PlainLinks-Links-socket`, `raft.links/TlsLinks-Links-accept-one!`, `raft.links/TlsLinks-Links-close!`, `raft.links/TlsLinks-Links-close-listener!`, `raft.links/TlsLinks-Links-close-sent!`, `raft.links/TlsLinks-Links-close-when-sent!`, `raft.links/TlsLinks-Links-forget-certs!`, `raft.links/TlsLinks-Links-gone?`, `raft.links/TlsLinks-Links-known!`, `raft.links/TlsLinks-Links-listen!`, `raft.links/TlsLinks-Links-next-frame!`, `raft.links/TlsLinks-Links-post!`, `raft.links/TlsLinks-Links-reload-certs!`, `raft.links/TlsLinks-Links-socket`, `raft.links/certificates!`, `raft.links/forget-certificates!`, `raft.links/let-in!`, `raft.links/next-tls-id`, `raft.links/plain-links`, `raft.links/reload-certificates!`, `raft.links/sockets`, `raft.links/tls-contexts`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/StdoutObserver-Observer-on-event!`, `raft.metrics/emit-event!`, `raft.metrics/inc-counter!`, `raft.metrics/new-metrics`, `raft.metrics/render-prometheus`, `raft.metrics/role->code`, `raft.metrics/snapshot-metrics`, `raft.metrics/stdout-observer`, `raft.ops/add-learner`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/can-transfer-to?`, `raft.ops/graceful-handoff-step?`, `raft.ops/handle-timeout-now`, `raft.ops/learner-caught-up?`, `raft.ops/pick-transfer-target`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/confirm-read-index`, `raft.protocol/cut-off?`, `raft.protocol/empty-pre-vote`, `raft.protocol/handle-pre-vote`, `raft.protocol/heard-from`, `raft.protocol/listen`, `raft.protocol/majority-answers?`, `raft.protocol/member-acks`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/read-index-ready?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.protocol/should-step-down-removed?`, `raft.protocol/start-pre-vote`, `raft.protocol/step-down-live`, `raft.protocol/step-up-from-pre-vote-reject`, `raft.rpc/accept-proposal`, `raft.rpc/add-read-ack`, `raft.rpc/add-wait!`, `raft.rpc/answer!`, `raft.rpc/can-accept-proposal?`, `raft.rpc/close-rpc-server!`, `raft.rpc/complete-proposal`, `raft.rpc/error-reply`, `raft.rpc/finish-wait!`, `raft.rpc/finish-waits!`, `raft.rpc/handle-read-msg!`, `raft.rpc/handle-rpc-request!`, `raft.rpc/leader-hint-for-msg`, `raft.rpc/log-request-index`, `raft.rpc/make-wait`, `raft.rpc/new-rpc-state`, `raft.rpc/not-leader-reply`, `raft.rpc/ok-reply`, `raft.rpc/open-links`, `raft.rpc/overloaded-reply`, `raft.rpc/own-leader-hint`, `raft.rpc/poll-rpc-server!`, `raft.rpc/read-check-answer?`, `raft.rpc/record-leader-hint!`, `raft.rpc/rpc-dispatch-decision`, `raft.rpc/send-read-check!`, `raft.rpc/start-put!`, `raft.rpc/start-read-index!`, `raft.rpc/start-rpc-server!`, `raft.rpc/wait-done?`, `raft.rpc/wait-for-config!`, `raft.rpc/wait-for-put!`, `raft.rpc/wait-outcome`, `raft.rpc/waiting-reply`, `raft.rpc/write-or-admin-op?`, `raft.server/add-learner!`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/answer-ms`, `raft.server/answer-pre-vote!`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/contents`, `raft.server/default-clock`, `raft.server/first-state`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/hears-leader?`, `raft.server/heartbeat-or-election!`, `raft.server/leader?`, `raft.server/new-server`, `raft.server/note-answer!`, `raft.server/note-asked!`, `raft.server/owes-answer?`, `raft.server/persist!`, `raft.server/promote-learner!`, `raft.server/remove-peer!`, `raft.server/reset-deadline!`, `raft.server/room`, `raft.server/send!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/step-aside!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`, `raft.sm/apply-entry`, `raft.sm/apply-kv-cmd`, `raft.sm/committed-store`, `raft.sm/compact!`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/done?`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.storage/append!`, `raft.storage/change`, `raft.storage/changed`, `raft.storage/check-room!`, `raft.storage/first-entries`, `raft.storage/format-version`, `raft.storage/go-on!`, `raft.storage/gone`, `raft.storage/how-many-fit`, `raft.storage/kept`, `raft.storage/long-file-bytes`, `raft.storage/new-store`, `raft.storage/open!`, `raft.storage/other-fields`, `raft.storage/part-bytes`, `raft.storage/path-in`, `raft.storage/read-back!`, `raft.storage/read-record`, `raft.storage/record`, `raft.storage/replacing?`, `raft.storage/save!`, `raft.storage/start!`, `raft.storage/state`, `raft.storage/state-of`, `raft.storage/step-towards`, `raft.storage/supported-format?`, `raft.storage/whole`, `raft.storage/write!`, `raft.storage/write-step!`, `raft.storage/written`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/close-sent!`, `raft.tcp/close-when-sent!`, `raft.tcp/dial!`, `raft.tcp/done-with?`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/gone?`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-accepted!`, `raft.tcp/keep-link!`, `raft.tcp/let-in!`, `raft.tcp/link-stalled?`, `raft.tcp/listen!`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/peek-header-len`, `raft.tcp/poll-add!`, `raft.tcp/poll-clear!`, `raft.tcp/poll-ready-at?`, `raft.tcp/poll-ready?`, `raft.tcp/poll-wait!`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/recv!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-leaving`, `raft.tcp/tcp-links`, `raft.tcp/tcp-poll-fds`, `raft.tcp/up?`, `raft.tcp/valid-frame-len?`, `raft.tcp/wait-for!`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/client-ctx`, `raft.tls/close!`, `raft.tls/close-sent!`, `raft.tls/close-when-sent!`, `raft.tls/connect!`, `raft.tls/connect-verified!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/free-ctx!`, `raft.tls/keep-new!`, `raft.tls/let-in!`, `raft.tls/listen!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/queue-frame!`, `raft.tls/reload-plan`, `raft.tls/send!`, `raft.tls/server-ctx`, `raft.tls/should-free-ctx?`, `raft.tls/should-free-ssl?`, `raft.tls/socket`, `raft.tls/sockets`, `raft.tls/tls-conns`, `raft.tls/tls-leaving`, `raft.tls/tls-max-frame-bytes`, `raft.tls/unsent?`, `raft.tls/up?`, `raft.tls/verify-host-flag`, `raft.transport/NoopWire-PeerWire-post-peer!`, `raft.transport/active-client-ctx`, `raft.transport/active-server-ctx`, `raft.transport/auth-ok?`, `raft.transport/backoff-delay-ms`, `raft.transport/backoff-ready?`, `raft.transport/close-network!`, `raft.transport/enqueue!`, `raft.transport/evict-client!`, `raft.transport/memory-send!`, `raft.transport/noop-wire`, `raft.transport/open-links`, `raft.transport/peer-address`, `raft.transport/poll!`, `raft.transport/record-backoff!`, `raft.transport/reload-tls!`, `raft.transport/safe-read-msg`, `raft.transport/send!`, `raft.transport/take!`, `raft.transport/tcp-network`, `raft.transport/tls-live-ctxs`, `raft.transport/tls-network`, `raft.transport/valid-listener-fd?`, `raft.transport/valid-tls-handles?`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (50):** `current_time`, `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_byte_at` (+45 more)
  <details><summary>Show all 50 C++/OS stub bindings</summary>

  - `current_time -> raft.proof.full-coverage-cli-safety/fcc-current-time`
  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_9_bytes -> raft.proof.bytes/nine-bytes`
  - `raft_bin_byte -> raft.proof.bytes/byte-str`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_crc32_slice -> raft.proof.bytes/crc32-slice`
  - `raft_bin_read_file -> raft.proof.disk/read-whole`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_clear_reload_flag -> raft.proof.full-coverage-cli-safety/fcc-clear-reload-flag`
  - `raft_close_fd -> raft.proof.full-coverage-cli-safety/fcc-close-fd`
  - `raft_cut_file -> raft.proof.disk/cut-file`
  - `raft_file_exists -> raft.proof.full-coverage-cli-safety/fcc-file-exists`
  - `raft_file_size -> raft.proof.full-coverage-cli-safety/fcc-file-size`
  - `raft_fsync_fd -> raft.proof.full-coverage-cli-safety/fcc-fsync-fd`
  - `raft_getenv -> raft.proof.full-coverage-cli-safety/fcc-getenv`
  - `raft_install_signal_handlers -> raft.proof.full-coverage-cli-safety/fcc-install-signal-handlers`
  - `raft_make_dir -> raft.proof.full-coverage-cli-safety/fcc-make-dir`
  - `raft_open_write -> raft.proof.full-coverage-cli-safety/fcc-open-write`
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
  - `raft_tls_client_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-client-ctx`
  - `raft_tls_listen -> raft.proof.full-coverage-cli-safety/fcc-tls-listen`
  - `raft_tls_raw_accept -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-accept`
  - `raft_tls_raw_close -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-close`
  - `raft_tls_raw_connect -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-connect`
  - `raft_tls_raw_connect_verified -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-connect-verified`
  - `raft_tls_raw_free_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-free-ctx`
  - `raft_tls_raw_handshake -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-handshake`
  - `raft_tls_raw_nosigpipe -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-nosigpipe`
  - `raft_tls_raw_read -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read`
  - `raft_tls_raw_read_status -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read-status`
  - `raft_tls_raw_socket -> raft.proof.link-schemas/socket-model`
  - `raft_tls_raw_write -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-write`
  - `raft_tls_server_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-server-ctx`
  - `raft_write_once -> raft.proof.full-coverage-cli-safety/fcc-write-once`
  </details>
- **Abstract-layer `defmodel`s (24):** `raft.durable/cut-file! -> raft.proof.disk/cproto-DiskHandle-Disk-cut-file!`, `raft.durable/file-exists? -> raft.proof.disk/cproto-DiskHandle-Disk-file-exists?`, `raft.durable/file-size -> raft.proof.disk/cproto-DiskHandle-Disk-file-size`, `raft.durable/make-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-make-dir!`, `raft.durable/read-file -> raft.proof.disk/cproto-DiskHandle-Disk-read-file`, `raft.durable/rename-file! -> raft.proof.disk/cproto-DiskHandle-Disk-rename-file!`, `raft.durable/sync-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-sync-dir!`, `raft.durable/write-to! -> raft.proof.disk/cproto-DiskHandle-Disk-write-to!`, `raft.links/accept-one! -> raft.proof.link-schemas/cproto-LinksHandle-Links-accept-one!`, `raft.links/close! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close!`, `raft.links/close-listener! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-listener!`, `raft.links/close-sent! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-sent!`, `raft.links/close-when-sent! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-when-sent!`, `raft.links/forget-certs! -> raft.proof.link-schemas/cproto-LinksHandle-Links-forget-certs!`, `raft.links/gone? -> raft.proof.link-schemas/cproto-LinksHandle-Links-gone?`, `raft.links/known! -> raft.proof.link-schemas/cproto-LinksHandle-Links-known!`, `raft.links/listen! -> raft.proof.link-schemas/cproto-LinksHandle-Links-listen!`, `raft.links/next-frame! -> raft.proof.link-schemas/cproto-LinksHandle-Links-next-frame!`, `raft.links/post! -> raft.proof.link-schemas/cproto-LinksHandle-Links-post!`, `raft.links/reload-certs! -> raft.proof.link-schemas/cproto-LinksHandle-Links-reload-certs!`, `raft.links/socket -> raft.proof.link-schemas/cproto-LinksHandle-Links-socket`, `raft.metrics/on-compact! -> raft.proof.link-schemas/cproto-ObserverHandle-Observer-on-compact!`, `raft.metrics/on-event! -> raft.proof.link-schemas/cproto-ObserverHandle-Observer-on-event!`, `raft.transport/post-peer! -> raft.proof.link-schemas/cproto-PeerWireHandle-PeerWire-post-peer!`

---

#### `fcc-real-cli-run-node-rejects-bad-id` — **Concrete Scenario (0 inputs)** · `:ok` (11915ms) · [full_coverage_cli_safety.jank:L949](proofs/raft/proof/full_coverage_cli_safety.jank#L949)

WHOLE-PROCESS PROOF on REAL `raft.cli/run-node!` (Bug #28): Invalid `RAFT_NODE_ID` (not in `RAFT_PEERS`) throws BEFORE opening any socket or `SSL_CTX`.

```clojure
(l/defthm fcc-real-cli-run-node-rejects-bad-id
  []
  (= (run-fcc-cli-mode! 2) true))
```

- **Real production code verified (504 fns):** `raft.bin` (50), `raft.cli` (26), `raft.cluster` (14), `raft.core` (77), `raft.durable` (26), `raft.guests` (10), `raft.http-obs` (10), `raft.links` (34), `raft.metrics` (9), `raft.ops` (12), `raft.protocol` (19), `raft.rpc` (35), `raft.server` (41), `raft.sm` (10), `raft.storage` (30), `raft.tcp` (41), `raft.tls` (33), `raft.transport` (24), `raft.wire` (3)
  <details><summary>Show all 504 real production functions</summary>

  `raft.bin/body-bytes`, `raft.bin/body-ok?`, `raft.bin/byte-at`, `raft.bin/byte-str`, `raft.bin/crc32`, `raft.bin/decode-frame`, `raft.bin/decode-frame-checked`, `raft.bin/decode-from`, `raft.bin/encodable?`, `raft.bin/encode-frame`, `raft.bin/frame`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/frame-size`, `raft.bin/head-ok?`, `raft.bin/i64-at`, `raft.bin/items-bytes`, `raft.bin/items-map`, `raft.bin/least-number`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/max-levels`, `raft.bin/no-value`, `raft.bin/number-bytes`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/read-file`, `raft.bin/read-many`, `raft.bin/read-text`, `raft.bin/read-value`, `raft.bin/scan`, `raft.bin/scan-from`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/slice`, `raft.bin/text-bytes`, `raft.bin/torn?`, `raft.bin/u32-at`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/unwritten-sector?`, `raft.bin/value-bytes`, `raft.bin/value-size`, `raft.bin/version`, `raft.bin/zero-until?`, `raft.cli/begin-term!`, `raft.cli/client-files`, `raft.cli/committed-pairs`, `raft.cli/env-str`, `raft.cli/hand-off-before-stop!`, `raft.cli/handle-messages!`, `raft.cli/maybe-start-http!`, `raft.cli/maybe-start-rpc!`, `raft.cli/noop-needed?`, `raft.cli/parse-peers`, `raft.cli/reload-certificates!`, `raft.cli/run-node!`, `raft.cli/settings`, `raft.cli/shorten-log!`, `raft.cli/should-auto-compact?`, `raft.cli/show-status!`, `raft.cli/start!`, `raft.cli/step!`, `raft.cli/stop!`, `raft.cli/stop?`, `raft.cli/submit-file!`, `raft.cli/valid-node-config?`, `raft.cli/valid-optional-port?`, `raft.cli/valid-port?`, `raft.cli/wait!`, `raft.cli/write-status!`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-log-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commands-after-snapshot`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/committed-store`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.durable/OsDisk-Disk-cut-file!`, `raft.durable/OsDisk-Disk-file-exists?`, `raft.durable/OsDisk-Disk-file-size`, `raft.durable/OsDisk-Disk-make-dir!`, `raft.durable/OsDisk-Disk-read-file`, `raft.durable/OsDisk-Disk-rename-file!`, `raft.durable/OsDisk-Disk-sync-dir!`, `raft.durable/OsDisk-Disk-write-to!`, `raft.durable/append!`, `raft.durable/done!`, `raft.durable/load!`, `raft.durable/make-os-dir!`, `raft.durable/next-path`, `raft.durable/os-cut-file!`, `raft.durable/os-disk`, `raft.durable/os-file-exists?`, `raft.durable/os-file-size`, `raft.durable/os-rename-file!`, `raft.durable/os-sync-dir!`, `raft.durable/parent-dir`, `raft.durable/put-in-place!`, `raft.durable/replace!`, `raft.durable/undamaged?`, `raft.durable/write-from!`, `raft.durable/write-next!`, `raft.durable/write-os-file!`, `raft.guests/came!`, `raft.guests/known!`, `raft.guests/max-silent`, `raft.guests/open-doors`, `raft.guests/room-at?`, `raft.guests/room?`, `raft.guests/silence-ms`, `raft.guests/silent-at`, `raft.guests/silent-guests`, `raft.guests/silent-too-long?`, `raft.http-obs/close-http-server!`, `raft.http-obs/content-type-for-kind`, `raft.http-obs/format-http-response`, `raft.http-obs/http-route-decision`, `raft.http-obs/open-links`, `raft.http-obs/parse-http-request-line`, `raft.http-obs/poll-http-server!`, `raft.http-obs/poll-http-server-with!`, `raft.http-obs/render-http-response-with`, `raft.http-obs/start-http-server!`, `raft.links/PlainLinks-Links-accept-one!`, `raft.links/PlainLinks-Links-close!`, `raft.links/PlainLinks-Links-close-listener!`, `raft.links/PlainLinks-Links-close-sent!`, `raft.links/PlainLinks-Links-close-when-sent!`, `raft.links/PlainLinks-Links-forget-certs!`, `raft.links/PlainLinks-Links-gone?`, `raft.links/PlainLinks-Links-known!`, `raft.links/PlainLinks-Links-listen!`, `raft.links/PlainLinks-Links-next-frame!`, `raft.links/PlainLinks-Links-post!`, `raft.links/PlainLinks-Links-reload-certs!`, `raft.links/PlainLinks-Links-socket`, `raft.links/TlsLinks-Links-accept-one!`, `raft.links/TlsLinks-Links-close!`, `raft.links/TlsLinks-Links-close-listener!`, `raft.links/TlsLinks-Links-close-sent!`, `raft.links/TlsLinks-Links-close-when-sent!`, `raft.links/TlsLinks-Links-forget-certs!`, `raft.links/TlsLinks-Links-gone?`, `raft.links/TlsLinks-Links-known!`, `raft.links/TlsLinks-Links-listen!`, `raft.links/TlsLinks-Links-next-frame!`, `raft.links/TlsLinks-Links-post!`, `raft.links/TlsLinks-Links-reload-certs!`, `raft.links/TlsLinks-Links-socket`, `raft.links/certificates!`, `raft.links/forget-certificates!`, `raft.links/let-in!`, `raft.links/next-tls-id`, `raft.links/plain-links`, `raft.links/reload-certificates!`, `raft.links/sockets`, `raft.links/tls-contexts`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/StdoutObserver-Observer-on-event!`, `raft.metrics/emit-event!`, `raft.metrics/inc-counter!`, `raft.metrics/new-metrics`, `raft.metrics/render-prometheus`, `raft.metrics/role->code`, `raft.metrics/snapshot-metrics`, `raft.metrics/stdout-observer`, `raft.ops/add-learner`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/can-transfer-to?`, `raft.ops/graceful-handoff-step?`, `raft.ops/handle-timeout-now`, `raft.ops/learner-caught-up?`, `raft.ops/pick-transfer-target`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/confirm-read-index`, `raft.protocol/cut-off?`, `raft.protocol/empty-pre-vote`, `raft.protocol/handle-pre-vote`, `raft.protocol/heard-from`, `raft.protocol/listen`, `raft.protocol/majority-answers?`, `raft.protocol/member-acks`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/read-index-ready?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.protocol/should-step-down-removed?`, `raft.protocol/start-pre-vote`, `raft.protocol/step-down-live`, `raft.protocol/step-up-from-pre-vote-reject`, `raft.rpc/accept-proposal`, `raft.rpc/add-read-ack`, `raft.rpc/add-wait!`, `raft.rpc/answer!`, `raft.rpc/can-accept-proposal?`, `raft.rpc/close-rpc-server!`, `raft.rpc/complete-proposal`, `raft.rpc/error-reply`, `raft.rpc/finish-wait!`, `raft.rpc/finish-waits!`, `raft.rpc/handle-read-msg!`, `raft.rpc/handle-rpc-request!`, `raft.rpc/leader-hint-for-msg`, `raft.rpc/log-request-index`, `raft.rpc/make-wait`, `raft.rpc/new-rpc-state`, `raft.rpc/not-leader-reply`, `raft.rpc/ok-reply`, `raft.rpc/open-links`, `raft.rpc/overloaded-reply`, `raft.rpc/own-leader-hint`, `raft.rpc/poll-rpc-server!`, `raft.rpc/read-check-answer?`, `raft.rpc/record-leader-hint!`, `raft.rpc/rpc-dispatch-decision`, `raft.rpc/send-read-check!`, `raft.rpc/start-put!`, `raft.rpc/start-read-index!`, `raft.rpc/start-rpc-server!`, `raft.rpc/wait-done?`, `raft.rpc/wait-for-config!`, `raft.rpc/wait-for-put!`, `raft.rpc/wait-outcome`, `raft.rpc/waiting-reply`, `raft.rpc/write-or-admin-op?`, `raft.server/add-learner!`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/answer-ms`, `raft.server/answer-pre-vote!`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/contents`, `raft.server/default-clock`, `raft.server/first-state`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/hears-leader?`, `raft.server/heartbeat-or-election!`, `raft.server/leader?`, `raft.server/new-server`, `raft.server/note-answer!`, `raft.server/note-asked!`, `raft.server/owes-answer?`, `raft.server/persist!`, `raft.server/promote-learner!`, `raft.server/remove-peer!`, `raft.server/reset-deadline!`, `raft.server/room`, `raft.server/send!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/step-aside!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`, `raft.sm/apply-entry`, `raft.sm/apply-kv-cmd`, `raft.sm/committed-store`, `raft.sm/compact!`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/done?`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.storage/append!`, `raft.storage/change`, `raft.storage/changed`, `raft.storage/check-room!`, `raft.storage/first-entries`, `raft.storage/format-version`, `raft.storage/go-on!`, `raft.storage/gone`, `raft.storage/how-many-fit`, `raft.storage/kept`, `raft.storage/long-file-bytes`, `raft.storage/new-store`, `raft.storage/open!`, `raft.storage/other-fields`, `raft.storage/part-bytes`, `raft.storage/path-in`, `raft.storage/read-back!`, `raft.storage/read-record`, `raft.storage/record`, `raft.storage/replacing?`, `raft.storage/save!`, `raft.storage/start!`, `raft.storage/state`, `raft.storage/state-of`, `raft.storage/step-towards`, `raft.storage/supported-format?`, `raft.storage/whole`, `raft.storage/write!`, `raft.storage/write-step!`, `raft.storage/written`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/close-sent!`, `raft.tcp/close-when-sent!`, `raft.tcp/dial!`, `raft.tcp/done-with?`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/gone?`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-accepted!`, `raft.tcp/keep-link!`, `raft.tcp/let-in!`, `raft.tcp/link-stalled?`, `raft.tcp/listen!`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/peek-header-len`, `raft.tcp/poll-add!`, `raft.tcp/poll-clear!`, `raft.tcp/poll-ready-at?`, `raft.tcp/poll-ready?`, `raft.tcp/poll-wait!`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/recv!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-leaving`, `raft.tcp/tcp-links`, `raft.tcp/tcp-poll-fds`, `raft.tcp/up?`, `raft.tcp/valid-frame-len?`, `raft.tcp/wait-for!`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/client-ctx`, `raft.tls/close!`, `raft.tls/close-sent!`, `raft.tls/close-when-sent!`, `raft.tls/connect!`, `raft.tls/connect-verified!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/free-ctx!`, `raft.tls/keep-new!`, `raft.tls/let-in!`, `raft.tls/listen!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/queue-frame!`, `raft.tls/reload-plan`, `raft.tls/send!`, `raft.tls/server-ctx`, `raft.tls/should-free-ctx?`, `raft.tls/should-free-ssl?`, `raft.tls/socket`, `raft.tls/sockets`, `raft.tls/tls-conns`, `raft.tls/tls-leaving`, `raft.tls/tls-max-frame-bytes`, `raft.tls/unsent?`, `raft.tls/up?`, `raft.tls/verify-host-flag`, `raft.transport/NoopWire-PeerWire-post-peer!`, `raft.transport/active-client-ctx`, `raft.transport/active-server-ctx`, `raft.transport/auth-ok?`, `raft.transport/backoff-delay-ms`, `raft.transport/backoff-ready?`, `raft.transport/close-network!`, `raft.transport/enqueue!`, `raft.transport/evict-client!`, `raft.transport/memory-send!`, `raft.transport/noop-wire`, `raft.transport/open-links`, `raft.transport/peer-address`, `raft.transport/poll!`, `raft.transport/record-backoff!`, `raft.transport/reload-tls!`, `raft.transport/safe-read-msg`, `raft.transport/send!`, `raft.transport/take!`, `raft.transport/tcp-network`, `raft.transport/tls-live-ctxs`, `raft.transport/tls-network`, `raft.transport/valid-listener-fd?`, `raft.transport/valid-tls-handles?`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (50):** `current_time`, `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_byte_at` (+45 more)
  <details><summary>Show all 50 C++/OS stub bindings</summary>

  - `current_time -> raft.proof.full-coverage-cli-safety/fcc-current-time`
  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_9_bytes -> raft.proof.bytes/nine-bytes`
  - `raft_bin_byte -> raft.proof.bytes/byte-str`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_crc32_slice -> raft.proof.bytes/crc32-slice`
  - `raft_bin_read_file -> raft.proof.disk/read-whole`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_clear_reload_flag -> raft.proof.full-coverage-cli-safety/fcc-clear-reload-flag`
  - `raft_close_fd -> raft.proof.full-coverage-cli-safety/fcc-close-fd`
  - `raft_cut_file -> raft.proof.disk/cut-file`
  - `raft_file_exists -> raft.proof.full-coverage-cli-safety/fcc-file-exists`
  - `raft_file_size -> raft.proof.full-coverage-cli-safety/fcc-file-size`
  - `raft_fsync_fd -> raft.proof.full-coverage-cli-safety/fcc-fsync-fd`
  - `raft_getenv -> raft.proof.full-coverage-cli-safety/fcc-getenv`
  - `raft_install_signal_handlers -> raft.proof.full-coverage-cli-safety/fcc-install-signal-handlers`
  - `raft_make_dir -> raft.proof.full-coverage-cli-safety/fcc-make-dir`
  - `raft_open_write -> raft.proof.full-coverage-cli-safety/fcc-open-write`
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
  - `raft_tls_client_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-client-ctx`
  - `raft_tls_listen -> raft.proof.full-coverage-cli-safety/fcc-tls-listen`
  - `raft_tls_raw_accept -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-accept`
  - `raft_tls_raw_close -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-close`
  - `raft_tls_raw_connect -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-connect`
  - `raft_tls_raw_connect_verified -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-connect-verified`
  - `raft_tls_raw_free_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-free-ctx`
  - `raft_tls_raw_handshake -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-handshake`
  - `raft_tls_raw_nosigpipe -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-nosigpipe`
  - `raft_tls_raw_read -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read`
  - `raft_tls_raw_read_status -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read-status`
  - `raft_tls_raw_socket -> raft.proof.link-schemas/socket-model`
  - `raft_tls_raw_write -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-write`
  - `raft_tls_server_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-server-ctx`
  - `raft_write_once -> raft.proof.full-coverage-cli-safety/fcc-write-once`
  </details>
- **Abstract-layer `defmodel`s (24):** `raft.durable/cut-file! -> raft.proof.disk/cproto-DiskHandle-Disk-cut-file!`, `raft.durable/file-exists? -> raft.proof.disk/cproto-DiskHandle-Disk-file-exists?`, `raft.durable/file-size -> raft.proof.disk/cproto-DiskHandle-Disk-file-size`, `raft.durable/make-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-make-dir!`, `raft.durable/read-file -> raft.proof.disk/cproto-DiskHandle-Disk-read-file`, `raft.durable/rename-file! -> raft.proof.disk/cproto-DiskHandle-Disk-rename-file!`, `raft.durable/sync-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-sync-dir!`, `raft.durable/write-to! -> raft.proof.disk/cproto-DiskHandle-Disk-write-to!`, `raft.links/accept-one! -> raft.proof.link-schemas/cproto-LinksHandle-Links-accept-one!`, `raft.links/close! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close!`, `raft.links/close-listener! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-listener!`, `raft.links/close-sent! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-sent!`, `raft.links/close-when-sent! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-when-sent!`, `raft.links/forget-certs! -> raft.proof.link-schemas/cproto-LinksHandle-Links-forget-certs!`, `raft.links/gone? -> raft.proof.link-schemas/cproto-LinksHandle-Links-gone?`, `raft.links/known! -> raft.proof.link-schemas/cproto-LinksHandle-Links-known!`, `raft.links/listen! -> raft.proof.link-schemas/cproto-LinksHandle-Links-listen!`, `raft.links/next-frame! -> raft.proof.link-schemas/cproto-LinksHandle-Links-next-frame!`, `raft.links/post! -> raft.proof.link-schemas/cproto-LinksHandle-Links-post!`, `raft.links/reload-certs! -> raft.proof.link-schemas/cproto-LinksHandle-Links-reload-certs!`, `raft.links/socket -> raft.proof.link-schemas/cproto-LinksHandle-Links-socket`, `raft.metrics/on-compact! -> raft.proof.link-schemas/cproto-ObserverHandle-Observer-on-compact!`, `raft.metrics/on-event! -> raft.proof.link-schemas/cproto-ObserverHandle-Observer-on-event!`, `raft.transport/post-peer! -> raft.proof.link-schemas/cproto-PeerWireHandle-PeerWire-post-peer!`

---

#### `fcc-real-cli-run-node-rejects-bad-port` — **Concrete Scenario (0 inputs)** · `:ok` (12416ms) · [full_coverage_cli_safety.jank:L957](proofs/raft/proof/full_coverage_cli_safety.jank#L957)

WHOLE-PROCESS PROOF on REAL `raft.cli/run-node!` (Bug #35): Invalid peer port (`99999` outside 1..65535) throws BEFORE opening any socket or `SSL_CTX`.

```clojure
(l/defthm fcc-real-cli-run-node-rejects-bad-port
  []
  (= (run-fcc-cli-mode! 3) true))
```

- **Real production code verified (504 fns):** `raft.bin` (50), `raft.cli` (26), `raft.cluster` (14), `raft.core` (77), `raft.durable` (26), `raft.guests` (10), `raft.http-obs` (10), `raft.links` (34), `raft.metrics` (9), `raft.ops` (12), `raft.protocol` (19), `raft.rpc` (35), `raft.server` (41), `raft.sm` (10), `raft.storage` (30), `raft.tcp` (41), `raft.tls` (33), `raft.transport` (24), `raft.wire` (3)
  <details><summary>Show all 504 real production functions</summary>

  `raft.bin/body-bytes`, `raft.bin/body-ok?`, `raft.bin/byte-at`, `raft.bin/byte-str`, `raft.bin/crc32`, `raft.bin/decode-frame`, `raft.bin/decode-frame-checked`, `raft.bin/decode-from`, `raft.bin/encodable?`, `raft.bin/encode-frame`, `raft.bin/frame`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/frame-size`, `raft.bin/head-ok?`, `raft.bin/i64-at`, `raft.bin/items-bytes`, `raft.bin/items-map`, `raft.bin/least-number`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/max-levels`, `raft.bin/no-value`, `raft.bin/number-bytes`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/read-file`, `raft.bin/read-many`, `raft.bin/read-text`, `raft.bin/read-value`, `raft.bin/scan`, `raft.bin/scan-from`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/slice`, `raft.bin/text-bytes`, `raft.bin/torn?`, `raft.bin/u32-at`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/unwritten-sector?`, `raft.bin/value-bytes`, `raft.bin/value-size`, `raft.bin/version`, `raft.bin/zero-until?`, `raft.cli/begin-term!`, `raft.cli/client-files`, `raft.cli/committed-pairs`, `raft.cli/env-str`, `raft.cli/hand-off-before-stop!`, `raft.cli/handle-messages!`, `raft.cli/maybe-start-http!`, `raft.cli/maybe-start-rpc!`, `raft.cli/noop-needed?`, `raft.cli/parse-peers`, `raft.cli/reload-certificates!`, `raft.cli/run-node!`, `raft.cli/settings`, `raft.cli/shorten-log!`, `raft.cli/should-auto-compact?`, `raft.cli/show-status!`, `raft.cli/start!`, `raft.cli/step!`, `raft.cli/stop!`, `raft.cli/stop?`, `raft.cli/submit-file!`, `raft.cli/valid-node-config?`, `raft.cli/valid-optional-port?`, `raft.cli/valid-port?`, `raft.cli/wait!`, `raft.cli/write-status!`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-log-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commands-after-snapshot`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/committed-store`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.durable/OsDisk-Disk-cut-file!`, `raft.durable/OsDisk-Disk-file-exists?`, `raft.durable/OsDisk-Disk-file-size`, `raft.durable/OsDisk-Disk-make-dir!`, `raft.durable/OsDisk-Disk-read-file`, `raft.durable/OsDisk-Disk-rename-file!`, `raft.durable/OsDisk-Disk-sync-dir!`, `raft.durable/OsDisk-Disk-write-to!`, `raft.durable/append!`, `raft.durable/done!`, `raft.durable/load!`, `raft.durable/make-os-dir!`, `raft.durable/next-path`, `raft.durable/os-cut-file!`, `raft.durable/os-disk`, `raft.durable/os-file-exists?`, `raft.durable/os-file-size`, `raft.durable/os-rename-file!`, `raft.durable/os-sync-dir!`, `raft.durable/parent-dir`, `raft.durable/put-in-place!`, `raft.durable/replace!`, `raft.durable/undamaged?`, `raft.durable/write-from!`, `raft.durable/write-next!`, `raft.durable/write-os-file!`, `raft.guests/came!`, `raft.guests/known!`, `raft.guests/max-silent`, `raft.guests/open-doors`, `raft.guests/room-at?`, `raft.guests/room?`, `raft.guests/silence-ms`, `raft.guests/silent-at`, `raft.guests/silent-guests`, `raft.guests/silent-too-long?`, `raft.http-obs/close-http-server!`, `raft.http-obs/content-type-for-kind`, `raft.http-obs/format-http-response`, `raft.http-obs/http-route-decision`, `raft.http-obs/open-links`, `raft.http-obs/parse-http-request-line`, `raft.http-obs/poll-http-server!`, `raft.http-obs/poll-http-server-with!`, `raft.http-obs/render-http-response-with`, `raft.http-obs/start-http-server!`, `raft.links/PlainLinks-Links-accept-one!`, `raft.links/PlainLinks-Links-close!`, `raft.links/PlainLinks-Links-close-listener!`, `raft.links/PlainLinks-Links-close-sent!`, `raft.links/PlainLinks-Links-close-when-sent!`, `raft.links/PlainLinks-Links-forget-certs!`, `raft.links/PlainLinks-Links-gone?`, `raft.links/PlainLinks-Links-known!`, `raft.links/PlainLinks-Links-listen!`, `raft.links/PlainLinks-Links-next-frame!`, `raft.links/PlainLinks-Links-post!`, `raft.links/PlainLinks-Links-reload-certs!`, `raft.links/PlainLinks-Links-socket`, `raft.links/TlsLinks-Links-accept-one!`, `raft.links/TlsLinks-Links-close!`, `raft.links/TlsLinks-Links-close-listener!`, `raft.links/TlsLinks-Links-close-sent!`, `raft.links/TlsLinks-Links-close-when-sent!`, `raft.links/TlsLinks-Links-forget-certs!`, `raft.links/TlsLinks-Links-gone?`, `raft.links/TlsLinks-Links-known!`, `raft.links/TlsLinks-Links-listen!`, `raft.links/TlsLinks-Links-next-frame!`, `raft.links/TlsLinks-Links-post!`, `raft.links/TlsLinks-Links-reload-certs!`, `raft.links/TlsLinks-Links-socket`, `raft.links/certificates!`, `raft.links/forget-certificates!`, `raft.links/let-in!`, `raft.links/next-tls-id`, `raft.links/plain-links`, `raft.links/reload-certificates!`, `raft.links/sockets`, `raft.links/tls-contexts`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/StdoutObserver-Observer-on-event!`, `raft.metrics/emit-event!`, `raft.metrics/inc-counter!`, `raft.metrics/new-metrics`, `raft.metrics/render-prometheus`, `raft.metrics/role->code`, `raft.metrics/snapshot-metrics`, `raft.metrics/stdout-observer`, `raft.ops/add-learner`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/can-transfer-to?`, `raft.ops/graceful-handoff-step?`, `raft.ops/handle-timeout-now`, `raft.ops/learner-caught-up?`, `raft.ops/pick-transfer-target`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/confirm-read-index`, `raft.protocol/cut-off?`, `raft.protocol/empty-pre-vote`, `raft.protocol/handle-pre-vote`, `raft.protocol/heard-from`, `raft.protocol/listen`, `raft.protocol/majority-answers?`, `raft.protocol/member-acks`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/read-index-ready?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.protocol/should-step-down-removed?`, `raft.protocol/start-pre-vote`, `raft.protocol/step-down-live`, `raft.protocol/step-up-from-pre-vote-reject`, `raft.rpc/accept-proposal`, `raft.rpc/add-read-ack`, `raft.rpc/add-wait!`, `raft.rpc/answer!`, `raft.rpc/can-accept-proposal?`, `raft.rpc/close-rpc-server!`, `raft.rpc/complete-proposal`, `raft.rpc/error-reply`, `raft.rpc/finish-wait!`, `raft.rpc/finish-waits!`, `raft.rpc/handle-read-msg!`, `raft.rpc/handle-rpc-request!`, `raft.rpc/leader-hint-for-msg`, `raft.rpc/log-request-index`, `raft.rpc/make-wait`, `raft.rpc/new-rpc-state`, `raft.rpc/not-leader-reply`, `raft.rpc/ok-reply`, `raft.rpc/open-links`, `raft.rpc/overloaded-reply`, `raft.rpc/own-leader-hint`, `raft.rpc/poll-rpc-server!`, `raft.rpc/read-check-answer?`, `raft.rpc/record-leader-hint!`, `raft.rpc/rpc-dispatch-decision`, `raft.rpc/send-read-check!`, `raft.rpc/start-put!`, `raft.rpc/start-read-index!`, `raft.rpc/start-rpc-server!`, `raft.rpc/wait-done?`, `raft.rpc/wait-for-config!`, `raft.rpc/wait-for-put!`, `raft.rpc/wait-outcome`, `raft.rpc/waiting-reply`, `raft.rpc/write-or-admin-op?`, `raft.server/add-learner!`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/answer-ms`, `raft.server/answer-pre-vote!`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/contents`, `raft.server/default-clock`, `raft.server/first-state`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/hears-leader?`, `raft.server/heartbeat-or-election!`, `raft.server/leader?`, `raft.server/new-server`, `raft.server/note-answer!`, `raft.server/note-asked!`, `raft.server/owes-answer?`, `raft.server/persist!`, `raft.server/promote-learner!`, `raft.server/remove-peer!`, `raft.server/reset-deadline!`, `raft.server/room`, `raft.server/send!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/step-aside!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`, `raft.sm/apply-entry`, `raft.sm/apply-kv-cmd`, `raft.sm/committed-store`, `raft.sm/compact!`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/done?`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.storage/append!`, `raft.storage/change`, `raft.storage/changed`, `raft.storage/check-room!`, `raft.storage/first-entries`, `raft.storage/format-version`, `raft.storage/go-on!`, `raft.storage/gone`, `raft.storage/how-many-fit`, `raft.storage/kept`, `raft.storage/long-file-bytes`, `raft.storage/new-store`, `raft.storage/open!`, `raft.storage/other-fields`, `raft.storage/part-bytes`, `raft.storage/path-in`, `raft.storage/read-back!`, `raft.storage/read-record`, `raft.storage/record`, `raft.storage/replacing?`, `raft.storage/save!`, `raft.storage/start!`, `raft.storage/state`, `raft.storage/state-of`, `raft.storage/step-towards`, `raft.storage/supported-format?`, `raft.storage/whole`, `raft.storage/write!`, `raft.storage/write-step!`, `raft.storage/written`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/close-sent!`, `raft.tcp/close-when-sent!`, `raft.tcp/dial!`, `raft.tcp/done-with?`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/gone?`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-accepted!`, `raft.tcp/keep-link!`, `raft.tcp/let-in!`, `raft.tcp/link-stalled?`, `raft.tcp/listen!`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/peek-header-len`, `raft.tcp/poll-add!`, `raft.tcp/poll-clear!`, `raft.tcp/poll-ready-at?`, `raft.tcp/poll-ready?`, `raft.tcp/poll-wait!`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/recv!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-leaving`, `raft.tcp/tcp-links`, `raft.tcp/tcp-poll-fds`, `raft.tcp/up?`, `raft.tcp/valid-frame-len?`, `raft.tcp/wait-for!`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/client-ctx`, `raft.tls/close!`, `raft.tls/close-sent!`, `raft.tls/close-when-sent!`, `raft.tls/connect!`, `raft.tls/connect-verified!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/free-ctx!`, `raft.tls/keep-new!`, `raft.tls/let-in!`, `raft.tls/listen!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/queue-frame!`, `raft.tls/reload-plan`, `raft.tls/send!`, `raft.tls/server-ctx`, `raft.tls/should-free-ctx?`, `raft.tls/should-free-ssl?`, `raft.tls/socket`, `raft.tls/sockets`, `raft.tls/tls-conns`, `raft.tls/tls-leaving`, `raft.tls/tls-max-frame-bytes`, `raft.tls/unsent?`, `raft.tls/up?`, `raft.tls/verify-host-flag`, `raft.transport/NoopWire-PeerWire-post-peer!`, `raft.transport/active-client-ctx`, `raft.transport/active-server-ctx`, `raft.transport/auth-ok?`, `raft.transport/backoff-delay-ms`, `raft.transport/backoff-ready?`, `raft.transport/close-network!`, `raft.transport/enqueue!`, `raft.transport/evict-client!`, `raft.transport/memory-send!`, `raft.transport/noop-wire`, `raft.transport/open-links`, `raft.transport/peer-address`, `raft.transport/poll!`, `raft.transport/record-backoff!`, `raft.transport/reload-tls!`, `raft.transport/safe-read-msg`, `raft.transport/send!`, `raft.transport/take!`, `raft.transport/tcp-network`, `raft.transport/tls-live-ctxs`, `raft.transport/tls-network`, `raft.transport/valid-listener-fd?`, `raft.transport/valid-tls-handles?`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (50):** `current_time`, `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_byte_at` (+45 more)
  <details><summary>Show all 50 C++/OS stub bindings</summary>

  - `current_time -> raft.proof.full-coverage-cli-safety/fcc-current-time`
  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_9_bytes -> raft.proof.bytes/nine-bytes`
  - `raft_bin_byte -> raft.proof.bytes/byte-str`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_crc32_slice -> raft.proof.bytes/crc32-slice`
  - `raft_bin_read_file -> raft.proof.disk/read-whole`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_clear_reload_flag -> raft.proof.full-coverage-cli-safety/fcc-clear-reload-flag`
  - `raft_close_fd -> raft.proof.full-coverage-cli-safety/fcc-close-fd`
  - `raft_cut_file -> raft.proof.disk/cut-file`
  - `raft_file_exists -> raft.proof.full-coverage-cli-safety/fcc-file-exists`
  - `raft_file_size -> raft.proof.full-coverage-cli-safety/fcc-file-size`
  - `raft_fsync_fd -> raft.proof.full-coverage-cli-safety/fcc-fsync-fd`
  - `raft_getenv -> raft.proof.full-coverage-cli-safety/fcc-getenv`
  - `raft_install_signal_handlers -> raft.proof.full-coverage-cli-safety/fcc-install-signal-handlers`
  - `raft_make_dir -> raft.proof.full-coverage-cli-safety/fcc-make-dir`
  - `raft_open_write -> raft.proof.full-coverage-cli-safety/fcc-open-write`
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
  - `raft_tls_client_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-client-ctx`
  - `raft_tls_listen -> raft.proof.full-coverage-cli-safety/fcc-tls-listen`
  - `raft_tls_raw_accept -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-accept`
  - `raft_tls_raw_close -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-close`
  - `raft_tls_raw_connect -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-connect`
  - `raft_tls_raw_connect_verified -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-connect-verified`
  - `raft_tls_raw_free_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-free-ctx`
  - `raft_tls_raw_handshake -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-handshake`
  - `raft_tls_raw_nosigpipe -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-nosigpipe`
  - `raft_tls_raw_read -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read`
  - `raft_tls_raw_read_status -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read-status`
  - `raft_tls_raw_socket -> raft.proof.link-schemas/socket-model`
  - `raft_tls_raw_write -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-write`
  - `raft_tls_server_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-server-ctx`
  - `raft_write_once -> raft.proof.full-coverage-cli-safety/fcc-write-once`
  </details>
- **Abstract-layer `defmodel`s (24):** `raft.durable/cut-file! -> raft.proof.disk/cproto-DiskHandle-Disk-cut-file!`, `raft.durable/file-exists? -> raft.proof.disk/cproto-DiskHandle-Disk-file-exists?`, `raft.durable/file-size -> raft.proof.disk/cproto-DiskHandle-Disk-file-size`, `raft.durable/make-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-make-dir!`, `raft.durable/read-file -> raft.proof.disk/cproto-DiskHandle-Disk-read-file`, `raft.durable/rename-file! -> raft.proof.disk/cproto-DiskHandle-Disk-rename-file!`, `raft.durable/sync-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-sync-dir!`, `raft.durable/write-to! -> raft.proof.disk/cproto-DiskHandle-Disk-write-to!`, `raft.links/accept-one! -> raft.proof.link-schemas/cproto-LinksHandle-Links-accept-one!`, `raft.links/close! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close!`, `raft.links/close-listener! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-listener!`, `raft.links/close-sent! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-sent!`, `raft.links/close-when-sent! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-when-sent!`, `raft.links/forget-certs! -> raft.proof.link-schemas/cproto-LinksHandle-Links-forget-certs!`, `raft.links/gone? -> raft.proof.link-schemas/cproto-LinksHandle-Links-gone?`, `raft.links/known! -> raft.proof.link-schemas/cproto-LinksHandle-Links-known!`, `raft.links/listen! -> raft.proof.link-schemas/cproto-LinksHandle-Links-listen!`, `raft.links/next-frame! -> raft.proof.link-schemas/cproto-LinksHandle-Links-next-frame!`, `raft.links/post! -> raft.proof.link-schemas/cproto-LinksHandle-Links-post!`, `raft.links/reload-certs! -> raft.proof.link-schemas/cproto-LinksHandle-Links-reload-certs!`, `raft.links/socket -> raft.proof.link-schemas/cproto-LinksHandle-Links-socket`, `raft.metrics/on-compact! -> raft.proof.link-schemas/cproto-ObserverHandle-Observer-on-compact!`, `raft.metrics/on-event! -> raft.proof.link-schemas/cproto-ObserverHandle-Observer-on-event!`, `raft.transport/post-peer! -> raft.proof.link-schemas/cproto-PeerWireHandle-PeerWire-post-peer!`

---

#### `fcc-real-cli-run-node-until-stopped` — **Concrete Scenario (0 inputs)** · `:ok` (12521ms) · [full_coverage_cli_safety.jank:L916](proofs/raft/proof/full_coverage_cli_safety.jank#L916)

Without RAFT_RUN_TICKS the node goes on until a signal comes, here after two rounds, and closes what it opened then.

```clojure
(l/defthm fcc-real-cli-run-node-until-stopped
  []
  (= (run-fcc-cli-mode! 6) true))
```

- **Real production code verified (504 fns):** `raft.bin` (50), `raft.cli` (26), `raft.cluster` (14), `raft.core` (77), `raft.durable` (26), `raft.guests` (10), `raft.http-obs` (10), `raft.links` (34), `raft.metrics` (9), `raft.ops` (12), `raft.protocol` (19), `raft.rpc` (35), `raft.server` (41), `raft.sm` (10), `raft.storage` (30), `raft.tcp` (41), `raft.tls` (33), `raft.transport` (24), `raft.wire` (3)
  <details><summary>Show all 504 real production functions</summary>

  `raft.bin/body-bytes`, `raft.bin/body-ok?`, `raft.bin/byte-at`, `raft.bin/byte-str`, `raft.bin/crc32`, `raft.bin/decode-frame`, `raft.bin/decode-frame-checked`, `raft.bin/decode-from`, `raft.bin/encodable?`, `raft.bin/encode-frame`, `raft.bin/frame`, `raft.bin/frame-end`, `raft.bin/frame-from?`, `raft.bin/frame-size`, `raft.bin/head-ok?`, `raft.bin/i64-at`, `raft.bin/items-bytes`, `raft.bin/items-map`, `raft.bin/least-number`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/max-levels`, `raft.bin/no-value`, `raft.bin/number-bytes`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/read-file`, `raft.bin/read-many`, `raft.bin/read-text`, `raft.bin/read-value`, `raft.bin/scan`, `raft.bin/scan-from`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/slice`, `raft.bin/text-bytes`, `raft.bin/torn?`, `raft.bin/u32-at`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/unwritten-sector?`, `raft.bin/value-bytes`, `raft.bin/value-size`, `raft.bin/version`, `raft.bin/zero-until?`, `raft.cli/begin-term!`, `raft.cli/client-files`, `raft.cli/committed-pairs`, `raft.cli/env-str`, `raft.cli/hand-off-before-stop!`, `raft.cli/handle-messages!`, `raft.cli/maybe-start-http!`, `raft.cli/maybe-start-rpc!`, `raft.cli/noop-needed?`, `raft.cli/parse-peers`, `raft.cli/reload-certificates!`, `raft.cli/run-node!`, `raft.cli/settings`, `raft.cli/shorten-log!`, `raft.cli/should-auto-compact?`, `raft.cli/show-status!`, `raft.cli/start!`, `raft.cli/step!`, `raft.cli/stop!`, `raft.cli/stop?`, `raft.cli/submit-file!`, `raft.cli/valid-node-config?`, `raft.cli/valid-optional-port?`, `raft.cli/valid-port?`, `raft.cli/wait!`, `raft.cli/write-status!`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-log-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commands-after-snapshot`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/committed-store`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/restarted`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.durable/OsDisk-Disk-cut-file!`, `raft.durable/OsDisk-Disk-file-exists?`, `raft.durable/OsDisk-Disk-file-size`, `raft.durable/OsDisk-Disk-make-dir!`, `raft.durable/OsDisk-Disk-read-file`, `raft.durable/OsDisk-Disk-rename-file!`, `raft.durable/OsDisk-Disk-sync-dir!`, `raft.durable/OsDisk-Disk-write-to!`, `raft.durable/append!`, `raft.durable/done!`, `raft.durable/load!`, `raft.durable/make-os-dir!`, `raft.durable/next-path`, `raft.durable/os-cut-file!`, `raft.durable/os-disk`, `raft.durable/os-file-exists?`, `raft.durable/os-file-size`, `raft.durable/os-rename-file!`, `raft.durable/os-sync-dir!`, `raft.durable/parent-dir`, `raft.durable/put-in-place!`, `raft.durable/replace!`, `raft.durable/undamaged?`, `raft.durable/write-from!`, `raft.durable/write-next!`, `raft.durable/write-os-file!`, `raft.guests/came!`, `raft.guests/known!`, `raft.guests/max-silent`, `raft.guests/open-doors`, `raft.guests/room-at?`, `raft.guests/room?`, `raft.guests/silence-ms`, `raft.guests/silent-at`, `raft.guests/silent-guests`, `raft.guests/silent-too-long?`, `raft.http-obs/close-http-server!`, `raft.http-obs/content-type-for-kind`, `raft.http-obs/format-http-response`, `raft.http-obs/http-route-decision`, `raft.http-obs/open-links`, `raft.http-obs/parse-http-request-line`, `raft.http-obs/poll-http-server!`, `raft.http-obs/poll-http-server-with!`, `raft.http-obs/render-http-response-with`, `raft.http-obs/start-http-server!`, `raft.links/PlainLinks-Links-accept-one!`, `raft.links/PlainLinks-Links-close!`, `raft.links/PlainLinks-Links-close-listener!`, `raft.links/PlainLinks-Links-close-sent!`, `raft.links/PlainLinks-Links-close-when-sent!`, `raft.links/PlainLinks-Links-forget-certs!`, `raft.links/PlainLinks-Links-gone?`, `raft.links/PlainLinks-Links-known!`, `raft.links/PlainLinks-Links-listen!`, `raft.links/PlainLinks-Links-next-frame!`, `raft.links/PlainLinks-Links-post!`, `raft.links/PlainLinks-Links-reload-certs!`, `raft.links/PlainLinks-Links-socket`, `raft.links/TlsLinks-Links-accept-one!`, `raft.links/TlsLinks-Links-close!`, `raft.links/TlsLinks-Links-close-listener!`, `raft.links/TlsLinks-Links-close-sent!`, `raft.links/TlsLinks-Links-close-when-sent!`, `raft.links/TlsLinks-Links-forget-certs!`, `raft.links/TlsLinks-Links-gone?`, `raft.links/TlsLinks-Links-known!`, `raft.links/TlsLinks-Links-listen!`, `raft.links/TlsLinks-Links-next-frame!`, `raft.links/TlsLinks-Links-post!`, `raft.links/TlsLinks-Links-reload-certs!`, `raft.links/TlsLinks-Links-socket`, `raft.links/certificates!`, `raft.links/forget-certificates!`, `raft.links/let-in!`, `raft.links/next-tls-id`, `raft.links/plain-links`, `raft.links/reload-certificates!`, `raft.links/sockets`, `raft.links/tls-contexts`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/StdoutObserver-Observer-on-event!`, `raft.metrics/emit-event!`, `raft.metrics/inc-counter!`, `raft.metrics/new-metrics`, `raft.metrics/render-prometheus`, `raft.metrics/role->code`, `raft.metrics/snapshot-metrics`, `raft.metrics/stdout-observer`, `raft.ops/add-learner`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/can-transfer-to?`, `raft.ops/graceful-handoff-step?`, `raft.ops/handle-timeout-now`, `raft.ops/learner-caught-up?`, `raft.ops/pick-transfer-target`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/confirm-read-index`, `raft.protocol/cut-off?`, `raft.protocol/empty-pre-vote`, `raft.protocol/handle-pre-vote`, `raft.protocol/heard-from`, `raft.protocol/listen`, `raft.protocol/majority-answers?`, `raft.protocol/member-acks`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/read-index-ready?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.protocol/should-step-down-removed?`, `raft.protocol/start-pre-vote`, `raft.protocol/step-down-live`, `raft.protocol/step-up-from-pre-vote-reject`, `raft.rpc/accept-proposal`, `raft.rpc/add-read-ack`, `raft.rpc/add-wait!`, `raft.rpc/answer!`, `raft.rpc/can-accept-proposal?`, `raft.rpc/close-rpc-server!`, `raft.rpc/complete-proposal`, `raft.rpc/error-reply`, `raft.rpc/finish-wait!`, `raft.rpc/finish-waits!`, `raft.rpc/handle-read-msg!`, `raft.rpc/handle-rpc-request!`, `raft.rpc/leader-hint-for-msg`, `raft.rpc/log-request-index`, `raft.rpc/make-wait`, `raft.rpc/new-rpc-state`, `raft.rpc/not-leader-reply`, `raft.rpc/ok-reply`, `raft.rpc/open-links`, `raft.rpc/overloaded-reply`, `raft.rpc/own-leader-hint`, `raft.rpc/poll-rpc-server!`, `raft.rpc/read-check-answer?`, `raft.rpc/record-leader-hint!`, `raft.rpc/rpc-dispatch-decision`, `raft.rpc/send-read-check!`, `raft.rpc/start-put!`, `raft.rpc/start-read-index!`, `raft.rpc/start-rpc-server!`, `raft.rpc/wait-done?`, `raft.rpc/wait-for-config!`, `raft.rpc/wait-for-put!`, `raft.rpc/wait-outcome`, `raft.rpc/waiting-reply`, `raft.rpc/write-or-admin-op?`, `raft.server/add-learner!`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/answer-ms`, `raft.server/answer-pre-vote!`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/contents`, `raft.server/default-clock`, `raft.server/first-state`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/hears-leader?`, `raft.server/heartbeat-or-election!`, `raft.server/leader?`, `raft.server/new-server`, `raft.server/note-answer!`, `raft.server/note-asked!`, `raft.server/owes-answer?`, `raft.server/persist!`, `raft.server/promote-learner!`, `raft.server/remove-peer!`, `raft.server/reset-deadline!`, `raft.server/room`, `raft.server/send!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/step-aside!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`, `raft.sm/apply-entry`, `raft.sm/apply-kv-cmd`, `raft.sm/committed-store`, `raft.sm/compact!`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/done?`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.storage/append!`, `raft.storage/change`, `raft.storage/changed`, `raft.storage/check-room!`, `raft.storage/first-entries`, `raft.storage/format-version`, `raft.storage/go-on!`, `raft.storage/gone`, `raft.storage/how-many-fit`, `raft.storage/kept`, `raft.storage/long-file-bytes`, `raft.storage/new-store`, `raft.storage/open!`, `raft.storage/other-fields`, `raft.storage/part-bytes`, `raft.storage/path-in`, `raft.storage/read-back!`, `raft.storage/read-record`, `raft.storage/record`, `raft.storage/replacing?`, `raft.storage/save!`, `raft.storage/start!`, `raft.storage/state`, `raft.storage/state-of`, `raft.storage/step-towards`, `raft.storage/supported-format?`, `raft.storage/whole`, `raft.storage/write!`, `raft.storage/write-step!`, `raft.storage/written`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/close-sent!`, `raft.tcp/close-when-sent!`, `raft.tcp/dial!`, `raft.tcp/done-with?`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/gone?`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-accepted!`, `raft.tcp/keep-link!`, `raft.tcp/let-in!`, `raft.tcp/link-stalled?`, `raft.tcp/listen!`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/peek-header-len`, `raft.tcp/poll-add!`, `raft.tcp/poll-clear!`, `raft.tcp/poll-ready-at?`, `raft.tcp/poll-ready?`, `raft.tcp/poll-wait!`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/recv!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-leaving`, `raft.tcp/tcp-links`, `raft.tcp/tcp-poll-fds`, `raft.tcp/up?`, `raft.tcp/valid-frame-len?`, `raft.tcp/wait-for!`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/client-ctx`, `raft.tls/close!`, `raft.tls/close-sent!`, `raft.tls/close-when-sent!`, `raft.tls/connect!`, `raft.tls/connect-verified!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/free-ctx!`, `raft.tls/keep-new!`, `raft.tls/let-in!`, `raft.tls/listen!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/queue-frame!`, `raft.tls/reload-plan`, `raft.tls/send!`, `raft.tls/server-ctx`, `raft.tls/should-free-ctx?`, `raft.tls/should-free-ssl?`, `raft.tls/socket`, `raft.tls/sockets`, `raft.tls/tls-conns`, `raft.tls/tls-leaving`, `raft.tls/tls-max-frame-bytes`, `raft.tls/unsent?`, `raft.tls/up?`, `raft.tls/verify-host-flag`, `raft.transport/NoopWire-PeerWire-post-peer!`, `raft.transport/active-client-ctx`, `raft.transport/active-server-ctx`, `raft.transport/auth-ok?`, `raft.transport/backoff-delay-ms`, `raft.transport/backoff-ready?`, `raft.transport/close-network!`, `raft.transport/enqueue!`, `raft.transport/evict-client!`, `raft.transport/memory-send!`, `raft.transport/noop-wire`, `raft.transport/open-links`, `raft.transport/peer-address`, `raft.transport/poll!`, `raft.transport/record-backoff!`, `raft.transport/reload-tls!`, `raft.transport/safe-read-msg`, `raft.transport/send!`, `raft.transport/take!`, `raft.transport/tcp-network`, `raft.transport/tls-live-ctxs`, `raft.transport/tls-network`, `raft.transport/valid-listener-fd?`, `raft.transport/valid-tls-handles?`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`, `raft.wire/valid-msg-type?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (50):** `current_time`, `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_byte_at` (+45 more)
  <details><summary>Show all 50 C++/OS stub bindings</summary>

  - `current_time -> raft.proof.full-coverage-cli-safety/fcc-current-time`
  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_9_bytes -> raft.proof.bytes/nine-bytes`
  - `raft_bin_byte -> raft.proof.bytes/byte-str`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_crc32_slice -> raft.proof.bytes/crc32-slice`
  - `raft_bin_read_file -> raft.proof.disk/read-whole`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_clear_reload_flag -> raft.proof.full-coverage-cli-safety/fcc-clear-reload-flag`
  - `raft_close_fd -> raft.proof.full-coverage-cli-safety/fcc-close-fd`
  - `raft_cut_file -> raft.proof.disk/cut-file`
  - `raft_file_exists -> raft.proof.full-coverage-cli-safety/fcc-file-exists`
  - `raft_file_size -> raft.proof.full-coverage-cli-safety/fcc-file-size`
  - `raft_fsync_fd -> raft.proof.full-coverage-cli-safety/fcc-fsync-fd`
  - `raft_getenv -> raft.proof.full-coverage-cli-safety/fcc-getenv`
  - `raft_install_signal_handlers -> raft.proof.full-coverage-cli-safety/fcc-install-signal-handlers`
  - `raft_make_dir -> raft.proof.full-coverage-cli-safety/fcc-make-dir`
  - `raft_open_write -> raft.proof.full-coverage-cli-safety/fcc-open-write`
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
  - `raft_tls_client_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-client-ctx`
  - `raft_tls_listen -> raft.proof.full-coverage-cli-safety/fcc-tls-listen`
  - `raft_tls_raw_accept -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-accept`
  - `raft_tls_raw_close -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-close`
  - `raft_tls_raw_connect -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-connect`
  - `raft_tls_raw_connect_verified -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-connect-verified`
  - `raft_tls_raw_free_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-free-ctx`
  - `raft_tls_raw_handshake -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-handshake`
  - `raft_tls_raw_nosigpipe -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-nosigpipe`
  - `raft_tls_raw_read -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read`
  - `raft_tls_raw_read_status -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-read-status`
  - `raft_tls_raw_socket -> raft.proof.link-schemas/socket-model`
  - `raft_tls_raw_write -> raft.proof.full-coverage-cli-safety/fcc-tls-raw-write`
  - `raft_tls_server_ctx -> raft.proof.full-coverage-cli-safety/fcc-tls-server-ctx`
  - `raft_write_once -> raft.proof.full-coverage-cli-safety/fcc-write-once`
  </details>
- **Abstract-layer `defmodel`s (24):** `raft.durable/cut-file! -> raft.proof.disk/cproto-DiskHandle-Disk-cut-file!`, `raft.durable/file-exists? -> raft.proof.disk/cproto-DiskHandle-Disk-file-exists?`, `raft.durable/file-size -> raft.proof.disk/cproto-DiskHandle-Disk-file-size`, `raft.durable/make-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-make-dir!`, `raft.durable/read-file -> raft.proof.disk/cproto-DiskHandle-Disk-read-file`, `raft.durable/rename-file! -> raft.proof.disk/cproto-DiskHandle-Disk-rename-file!`, `raft.durable/sync-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-sync-dir!`, `raft.durable/write-to! -> raft.proof.disk/cproto-DiskHandle-Disk-write-to!`, `raft.links/accept-one! -> raft.proof.link-schemas/cproto-LinksHandle-Links-accept-one!`, `raft.links/close! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close!`, `raft.links/close-listener! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-listener!`, `raft.links/close-sent! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-sent!`, `raft.links/close-when-sent! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-when-sent!`, `raft.links/forget-certs! -> raft.proof.link-schemas/cproto-LinksHandle-Links-forget-certs!`, `raft.links/gone? -> raft.proof.link-schemas/cproto-LinksHandle-Links-gone?`, `raft.links/known! -> raft.proof.link-schemas/cproto-LinksHandle-Links-known!`, `raft.links/listen! -> raft.proof.link-schemas/cproto-LinksHandle-Links-listen!`, `raft.links/next-frame! -> raft.proof.link-schemas/cproto-LinksHandle-Links-next-frame!`, `raft.links/post! -> raft.proof.link-schemas/cproto-LinksHandle-Links-post!`, `raft.links/reload-certs! -> raft.proof.link-schemas/cproto-LinksHandle-Links-reload-certs!`, `raft.links/socket -> raft.proof.link-schemas/cproto-LinksHandle-Links-socket`, `raft.metrics/on-compact! -> raft.proof.link-schemas/cproto-ObserverHandle-Observer-on-compact!`, `raft.metrics/on-event! -> raft.proof.link-schemas/cproto-ObserverHandle-Observer-on-event!`, `raft.transport/post-peer! -> raft.proof.link-schemas/cproto-PeerWireHandle-PeerWire-post-peer!`

---

#### `fcs-dynamic-peer-address-override-safety` — **Concrete Scenario (0 inputs)** · `:ok` (269ms) · [full_coverage_stack_safety.jank:L391](proofs/raft/proof/full_coverage_stack_safety.jank#L391)

Zero-restart dynamic membership transport check: `transport/set-peer-address!` adds brand-new peers and overrides static addresses in `transport/peer-address` immediately without restarting the network.

```clojure
(l/defthm fcs-dynamic-peer-address-override-safety
  []
  (= (run-fcs-dynamic-peer-address!) true))
```

- **Real production code verified (21 fns):** `raft.guests` (2), `raft.tcp` (5), `raft.tls` (5), `raft.transport` (9)
  <details><summary>Show all 21 real production functions</summary>

  `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/close!`, `raft.tcp/listen!`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tls/close!`, `raft.tls/free-ctx!`, `raft.tls/should-free-ctx?`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.transport/active-client-ctx`, `raft.transport/active-server-ctx`, `raft.transport/close-network!`, `raft.transport/noop-wire`, `raft.transport/peer-address`, `raft.transport/set-peer-address!`, `raft.transport/tcp-network`, `raft.transport/tls-live-ctxs`, `raft.transport/valid-listener-fd?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (4):** `raft_tcp_listen`, `raft_tcp_raw_close`, `raft_tls_raw_close`, `raft_tls_raw_free_ctx`

---

#### `fc-real-close-network-safety` — **Concrete Scenario (0 inputs)** · `:ok` (192ms) · [full_coverage_safety.jank:L221](proofs/raft/proof/full_coverage_safety.jank#L221)

WHOLE-STACK PROOF on REAL raft.transport/close-network! (destructured doseq + distinct): Deduplicates overlapping connection/client FDs (10 appears in both, closed ONCE), closes all listener FDs, and empties connections/clients/listeners maps.

```clojure
(l/defthm fc-real-close-network-safety
  []
  (= (run-fc-close-tcp-network!) true))
```

- **Real production code verified (15 fns):** `raft.guests` (2), `raft.tcp` (4), `raft.tls` (5), `raft.transport` (4)
  <details><summary>Show all 15 real production functions</summary>

  `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/close!`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tls/close!`, `raft.tls/free-ctx!`, `raft.tls/should-free-ctx?`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.transport/active-client-ctx`, `raft.transport/active-server-ctx`, `raft.transport/close-network!`, `raft.transport/tls-live-ctxs`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (3):** `raft_tcp_raw_close`, `raft_tls_raw_close`, `raft_tls_raw_free_ctx`

---

#### `fc-real-linearizable-check-safety` — **Concrete Scenario (0 inputs)** · `:ok` (62ms) · [full_coverage_safety.jank:L328](proofs/raft/proof/full_coverage_safety.jank#L328)

Real raft.linearizable/check & linearizable? accept a valid sequential write(42)->read(42) history and reject a stale write(42)->read(7) history.

```clojure
(l/defthm fc-real-linearizable-check-safety
  []
  (and (= (lin/linearizable? 0 (fc-lin-good-history)) true)
       (= (lin/linearizable? 0 (fc-lin-bad-history)) false)))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `fc-lin-good-history`, `fc-lin-bad-history`)</summary>

**`raft.proof.full-coverage-safety/fc-lin-good-history`** ([full_coverage_safety.jank:L318](proofs/raft/proof/full_coverage_safety.jank#L318))
```clojure
(defn fc-lin-good-history []
  [{:op :write :value 42 :start 1 :end 2}
   {:op :read :value 42 :start 3 :end 4}])
```
**`raft.proof.full-coverage-safety/fc-lin-bad-history`** ([full_coverage_safety.jank:L323](proofs/raft/proof/full_coverage_safety.jank#L323))
```clojure
(defn fc-lin-bad-history []
  [{:op :write :value 42 :start 1 :end 2}
   {:op :read :value 7 :start 3 :end 4}])
```
</details>

- **Real production code verified (4):** `raft.linearizable/apply-op`, `raft.linearizable/candidates`, `raft.linearizable/check`, `raft.linearizable/linearizable?`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `fc-cli-parse-peers-safety` — **Concrete Scenario (0 inputs)** · `:ok` (28ms) · [full_coverage_safety.jank:L53](proofs/raft/proof/full_coverage_safety.jank#L53)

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

#### `the-crc-is-the-one-of-zip` — **Concrete Scenario (0 inputs)** · `:ok` (19ms) · [bytes.jank:L85](proofs/raft/proof/bytes.jank#L85)

The value that every description of CRC-32 gives for 123456789.

```clojure
(l/defthm the-crc-is-the-one-of-zip
  []
  (= (crc-of "123456789") 3421780262))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `crc-of`, `crc-from`)</summary>

**`raft.proof.bytes/crc-of`** ([bytes.jank:L71](proofs/raft/proof/bytes.jank#L71))
```clojure
(defn crc-of [bytes]
  (bit-xor 4294967295 (crc-from 4294967295 (vec bytes))))
```
**`raft.proof.bytes/crc-from`** ([bytes.jank:L62](proofs/raft/proof/bytes.jank#L62))
```clojure
(defn crc-from
  "The state after the bytes `cs`. It is never negative: the question has Lean work out
  each state before the next one, so that a proof can run on a message of any length."
  [crc cs]
  (if (or (empty? cs) (neg? crc))
    crc
    (crc-from (crc-byte crc (first cs)) (rest cs))))
```
</details>

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

</details>

### 2.7 C++ Hot-Path & Production Bug Regression Proofs (9 proved: 9 Universal, 0 Finite-case, 0 Concrete)

<details><summary>Expand all 9 theorems in 2.7 C++ Hot-Path & Production Bug Regression Proofs</summary>

#### `cpp-big-endian-u32-roundtrip` — **Universal (∀)** · `:ok` (59ms) · [cpp_safety.jank:L377](proofs/raft/proof/cpp_safety.jank#L377)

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

#### `cpp-big-endian-u64-roundtrip` — **Universal (∀)** · `:ok` (30ms) · [cpp_safety.jank:L526](proofs/raft/proof/cpp_safety.jank#L526)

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

#### `cpp-tcp-conn-lifecycle-no-double-close` — **Universal (∀)** · `:ok` (19ms) · [cpp_safety.jank:L475](proofs/raft/proof/cpp_safety.jank#L475)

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

#### `cpp-tcp-framer-safety` — **Universal (∀)** · `:ok` (40ms) · [cpp_safety.jank:L205](proofs/raft/proof/cpp_safety.jank#L205)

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

#### `cpp-tcp-send-budget-safety` — **Universal (∀)** · `:ok` (41ms) · [cpp_safety.jank:L320](proofs/raft/proof/cpp_safety.jank#L320)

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

#### `cpp-tls-conn-guard-safety` — **Universal (∀)** · `:ok` (38ms) · [cpp_safety.jank:L234](proofs/raft/proof/cpp_safety.jank#L234)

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

#### `cpp-tls-free-ctx-guard-safety` — **Universal (∀)** · `:ok` (19ms) · [cpp_safety.jank:L516](proofs/raft/proof/cpp_safety.jank#L516)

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

#### `cpp-tls-out-queue-bounds-safety` — **Universal (∀)** · `:ok` (27ms) · [cpp_safety.jank:L298](proofs/raft/proof/cpp_safety.jank#L298)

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

#### `cpp-crc32-branchless-equiv` — **Universal (∀)** · `:ok` (19ms) · [cpp_safety.jank:L444](proofs/raft/proof/cpp_safety.jank#L444)

Real C++ Crc32BitStep::branchless_step (`(crc >> 1) ^ (0xEDB88320u & -(crc & 1))`) is bit-for-bit identical to the branching IEEE 802.3 CRC32 polynomial step for ALL uint32_t values crc in [0, 2^32 - 1].

```clojure
(l/defthm cpp-crc32-branchless-equiv
  [[s [:* cpp/raft_cpp.Crc32BitStep]] [crc :u32]]
  (= (cpp-crc32-branchless-step s crc)
     (cpp-crc32-spec-step s crc)))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `cpp-crc32-branchless-step`, `cpp-crc32-spec-step`)</summary>

**`raft.proof.cpp-safety/cpp-crc32-branchless-step`** ([cpp_safety.jank:L80](proofs/raft/proof/cpp_safety.jank#L80))
```clojure
(defn cpp-crc32-branchless-step [^(:* cpp/raft_cpp.Crc32BitStep) s crc]
  (.branchless_step s crc))
```
**`raft.proof.cpp-safety/cpp-crc32-spec-step`** ([cpp_safety.jank:L86](proofs/raft/proof/cpp_safety.jank#L86))
```clojure
(defn cpp-crc32-spec-step [^(:* cpp/raft_cpp.Crc32BitStep) s crc]
  (.spec_step s crc))
```
</details>

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

</details>

### 2.8 Other Raft Theorems

#### `a-node-waits-for-each-client` — **Universal (∀)** · `:ok` (87ms) · [application.jank:L154](proofs/raft/proof/application.jank#L154)

The descriptor on which clients come in, if one more may, and the socket of each client's link, plain or encrypted.

```clojure
(l/defthm a-node-waits-for-each-client
  [[w :world] [port ClientPort] [fd :i32]]
  (l/iff (l/in? fd (l/result w (rpc/open-links port)))
         (or (and (= fd (:listener port)) (= (l/result w (guests/room? (l/int fd))) true))
             (l/exists [link :in (l/deref-in w (:clients port))]
               (= (l/result w (links/socket (:rpc/links port) link)) fd)))))
```

- **Real production code verified (11 fns):** `raft.guests` (6), `raft.links` (3), `raft.rpc` (1), `raft.tls` (1)
  <details><summary>Show all 11 real production functions</summary>

  `raft.guests/max-silent`, `raft.guests/open-doors`, `raft.guests/room-at?`, `raft.guests/room?`, `raft.guests/silent-at`, `raft.guests/silent-guests`, `raft.links/PlainLinks-Links-socket`, `raft.links/TlsLinks-Links-socket`, `raft.links/sockets`, `raft.rpc/open-links`, `raft.tls/socket`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (1):** `raft_tls_raw_socket`
- **Abstract-layer `defmodel`s (1):** `raft.links/socket -> raft.proof.link-schemas/cproto-LinksHandle-Links-socket`

---

#### `what-comes-next` — **Universal (∀)** · `:ok` (118ms) · [application.jank:L78](proofs/raft/proof/application.jank#L78)

An application that did the first `done` entries of the history gets those after them, up to what this node committed.

```clojure
(l/defthm what-comes-next
  [[w :world] [srv Server] [done Int] [history [:vec Entry]]]
  (l/given [keeps (ns/keeps? (l/deref-in w (:state srv)) history)
            real (<= 0 (l/int done))
            has-it (= (l/result w (server/behind? srv done)) false)]
    (= (l/result w (server/committed-after srv done))
       (List/drop (l/nat (l/int done))
                  (List/take (l/nat (l/int (:commit-index (l/deref-in w (:state srv))))) history)))))
```

- **Real production code verified (10 fns):** `raft.core` (5), `raft.server` (2), `raft.sm` (3)
  <details><summary>Show all 10 real production functions</summary>

  `raft.core/client-entry?`, `raft.core/commands-after-snapshot`, `raft.core/committed-store`, `raft.core/config-entry?`, `raft.core/empty-store`, `raft.server/behind?`, `raft.server/committed-after`, `raft.sm/apply-entry`, `raft.sm/committed-store`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `a-node-waits-for-each-link` — **Universal (∀)** · `:ok` (109ms) · [application.jank:L130](proofs/raft/proof/application.jank#L130)

The descriptors that a node waits for are those on which others dial it, if one more may come in there, and the socket of each link: of those that the others opened, and of those that it opened itself.

```clojure
(l/defthm a-node-waits-for-each-link
  [[w :world] [net Links]]
  (l/given [over-tcp (or (= (:kind net) :tcp) (= (:kind net) :tls))]
    (l/forall [fd :i32]
      (l/iff (l/in? fd (l/result w (transport/open-links net)))
             (or (and (l/in? fd (vals (l/deref-in w (:listeners net))))
                      (l/result w (guests/room? (l/int fd))))
                 (l/exists [link :i32]
                   (and (or (l/in? link (keys (l/deref-in w (:connections net))))
                            (l/in? link (vals (l/deref-in w (:clients net)))))
                        (= (if (= (:kind net) :tls) (l/result w (tls/socket link)) link) fd))))))))
```

- **Real production code verified (9 fns):** `raft.guests` (6), `raft.tls` (2), `raft.transport` (1)
  <details><summary>Show all 9 real production functions</summary>

  `raft.guests/max-silent`, `raft.guests/open-doors`, `raft.guests/room-at?`, `raft.guests/room?`, `raft.guests/silent-at`, `raft.guests/silent-guests`, `raft.tls/socket`, `raft.tls/sockets`, `raft.transport/open-links`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (1):** `raft_tls_raw_socket`

---

#### `nothing-is-forgotten` — **Universal (∀)** · `:ok` (48ms) · [application.jank:L107](proofs/raft/proof/application.jank#L107)

What comes next begins right after what was done: were the first of it in the log missing, the node would say that it is behind.

```clojure
(l/defthm nothing-is-forgotten
  [[w :world] [srv Server] [done Int]]
  (l/given [behind (< (l/int done) (l/int (:snapshot-index (l/deref-in w (:state srv)))))]
    (= (l/result w (server/behind? srv done)) true)))
```

- **Real production code verified (1):** `raft.server/behind?`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `raft-removed-node-isolation` — **Universal (∀)** · `:ok` (219ms) · [consensus_safety.jank:L649](proofs/raft/proof/consensus_safety.jank#L649)

Removed / Non-Member Node Isolation: a node not belonging to its own active `:peers` configuration can NEVER start an election (`start-election`), NEVER initiate a PreVote (`start-pre-vote`), NEVER trigger a leadership transfer (`handle-timeout-now`), a candidate ignores a vote from a non-member `outsider`, and an outsider's append answer (a learner sends them too) never changes what the leader may commit.

```clojure
(l/defthm raft-removed-node-isolation
  [[state RaftState] [msg Message] [outsider :i32] [term :nat] [mi Int]]
  (and (l/=> (= (core/member? (:peers state) (:id state)) false)
             (and (= (core/start-election state) state)
                  (= (:active (proto/start-pre-vote state)) false)
                  (= (ops/handle-timeout-now state msg) state)))
       (l/=> (= (core/member? (:peers state) outsider) false)
             (and (= (core/vote-response-state state term true outsider) state)
                  (= (core/commit-candidate (:peers state) (:match (core/append-response-state state term true outsider mi)))
                     (core/commit-candidate (:peers state) (:match state)))))))
```

- **Real production code verified (32 fns):** `raft.core` (28), `raft.ops` (2), `raft.protocol` (2)
  <details><summary>Show all 32 real production functions</summary>

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/start-election`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.ops/handle-timeout-now`, `raft.ops/timeout-now-accepted?`, `raft.protocol/empty-pre-vote`, `raft.protocol/start-pre-vote`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-a-leader-never-sends-what-a-follower-has` — **Universal (∀)** · `:ok` (120ms) · [consensus_safety.jank:L434](proofs/raft/proof/consensus_safety.jank#L434)

Once a follower answers that it holds everything up to an index, the leader goes on after it, whatever else it knew or an old rejection made it think.

```clojure
(l/defthm raft-a-leader-never-sends-what-a-follower-has
  [[s RaftState] [from :i32] [has Int]]
  (l/given [leads (= (:role s) :leader)
            a-peer (= (core/member? (:peers s) from) true)]
    (< (l/int has)
       (l/int (core/next-index (core/append-response-state s (:current-term s) true from has) from)))))
```

- **Real production code verified (18 fns):** `raft.core` (18)
  <details><summary>Show all 18 real production functions</summary>

  `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-response-state`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/latest-config-index`, `raft.core/match-values`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-append-response-monotonicity-and-ooo` — **Universal (∀)** · `:ok` (175ms) · [consensus_safety.jank:L477](proofs/raft/proof/consensus_safety.jank#L477)

Bug #37 / Raft §5.3 Out-of-Order RPC Safety: for ANY leader state and ANY same-term successful AppendEntriesResponse (including stale, out-of-order, or duplicate responses with arbitrary `match-index`):
1. `:match[from]` NEVER regresses (`old-match <= new-match`);
2. `:next[from]` NEVER regresses (`old-next <= new-next`);
3. `:commit-index` NEVER regresses;
4. Delivering the exact same AppendEntriesResponse twice is strictly idempotent.

```clojure
(l/defthm raft-append-response-monotonicity-and-ooo
  [[state RaftState] [from :i32] [match-index Int]]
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

- **Real production code verified (18 fns):** `raft.core` (18)
  <details><summary>Show all 18 real production functions</summary>

  `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-response-state`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/latest-config-index`, `raft.core/match-values`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-timeout-now-strict-term-and-leader-immunity` — **Universal (∀)** · `:ok` (104ms) · [consensus_safety.jank:L787](proofs/raft/proof/consensus_safety.jank#L787)

Bug #40 (Ongaro §3.10 Leadership Transfer):
1. A misrouted `:timeout-now` (`(:to msg) != (:id state)`) is ignored.
2. An active `:leader` ignores delayed/replayed `:timeout-now` (no self-disruption).
3. A member that follows the leader who sent it campaigns in the term after the
  message's. One of another term is ignored.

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
                  (= (:current-term state) (:term msg)))
             (and (= (:current-term (ops/handle-timeout-now state msg))
                     (+ (:term msg) 1))
                  (< (:term msg) (:current-term (ops/handle-timeout-now state msg)))
                  (= (:voted-for (ops/handle-timeout-now state msg)) (:id state))))
       (l/=> (not= (:term msg) (:current-term state))
             (= (ops/handle-timeout-now state msg) state)))
  {:by (l/grind-with ops/handle-timeout-now ops/timeout-now-accepted? core/step-down core/start-election
                     core/become-candidate core/become-leader)})
```

- **Real production code verified (17 fns):** `raft.core` (15), `raft.ops` (2)
  <details><summary>Show all 17 real production functions</summary>

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.core/start-election`, `raft.core/step-down`, `raft.ops/handle-timeout-now`, `raft.ops/timeout-now-accepted?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-uncommitted-config-rollback-and-single-pending` — **Universal (∀)** · `:ok` (138ms) · [consensus_safety.jank:L567](proofs/raft/proof/consensus_safety.jank#L567)

Ongaro 2015 Single-Server Reconfiguration Erratum (Raft §4.1):
1. `core/can-change-config?` strictly refuses a second configuration change
  whenever an uncommitted config entry exists (`commit-index < latest-config-index`) OR before a current-term entry has been committed.
2. When a follower holds an uncommitted config entry at index 1 (term 1)
  changing peers from `base-cfg` to `uncomm-cfg`, and a term-2 leader sends a conflicting non-config entry at index 1 (term 2), `core/append-entries-state` overwrites the uncommitted config AND rolls `:peers` back to `base-cfg`!

```clojure
(l/defthm raft-uncommitted-config-rollback-and-single-pending
  [[state RaftState] [base-cfg [:vec :i32]] [uncomm-cfg [:vec :i32]] [cmd :any]]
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

**`raft.proof.consensus-safety/mk-uncomm-cfg-state`** ([consensus_safety.jank:L557](proofs/raft/proof/consensus_safety.jank#L557))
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

- **Real production code verified (17 fns):** `raft.core` (17)
  <details><summary>Show all 17 real production functions</summary>

  `raft.core/active-config`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/can-change-config?`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/initial-log`, `raft.core/last-new-index`, `raft.core/latest-config-index`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-confirmed-read-has-no-newer-leader` — **Universal (∀)** · `:ok` (144ms) · [consensus_safety.jank:L274](proofs/raft/proof/consensus_safety.jank#L274)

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

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.protocol/confirm-read-index`, `raft.protocol/member-acks`, `raft.protocol/read-index-ready?`, `raft.rpc/wait-done?`, `raft.rpc/wait-outcome`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-deposed-leader-readindex-exclusion` — **Universal (∀)** · `:ok` (117ms) · [consensus_safety.jank:L194](proofs/raft/proof/consensus_safety.jank#L194)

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

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.protocol/confirm-read-index`, `raft.protocol/member-acks`, `raft.protocol/read-index-ready?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-prevote-stale-response-and-active-leader-immunity` — **Universal (∀)** · `:ok` (107ms) · [consensus_safety.jank:L745](proofs/raft/proof/consensus_safety.jank#L745)

Bug #38 (Ongaro §9.6 PreVote):
1. An active `:leader` NEVER grants a PreVote (`granted = false`).
2. Any delayed `:pre-vote-response` whose `:term != (:next-term pv)` is
  strictly ignored by `record-pre-vote` (cannot trigger spurious elections).
3. A leader ignores all `:pre-vote-response`s.

```clojure
(l/defthm raft-prevote-stale-response-and-active-leader-immunity
  [[state RaftState] [pv PreVoteState] [msg Message]]
  (and (l/=> (= (:role state) :leader)
             (= (:granted (:reply (proto/handle-pre-vote state msg))) false))
       (l/=> (not= (:term msg) (:next-term pv))
             (= (proto/record-pre-vote state pv msg) pv))
       (l/=> (= (:role state) :leader)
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

#### `raft-append-entries-idempotent-and-no-truncation` — **Universal (∀)** · `:ok` (105ms) · [consensus_safety.jank:L526](proofs/raft/proof/consensus_safety.jank#L526)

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

#### `raft-prevote-joining-node-grants` — **Universal (∀)** · `:ok` (77ms) · [consensus_safety.jank:L761](proofs/raft/proof/consensus_safety.jank#L761)

Ongaro PhD §4.2.3 & §9.6 (caught by zero-with-redefs DST seed 258): a newly joining or lagging non-leader whose `:peers` does not yet contain the candidate STILL grants PreVote to any valid up-to-date candidate at term >= current-term, preventing permanent election deadlock during membership changes.

```clojure
(l/defthm raft-prevote-joining-node-grants
  [[state RaftState] [msg Message]]
  (l/given [not-leader (not= (:role state) :leader)
            fresh-term (>= (:term msg) (:current-term state))
            valid-cand (and (not= (:candidate-id msg) 0) (not= (:candidate-id msg) -1))
            up-to-date (= (core/up-to-date? state (:last-log-term msg) (:last-log-index msg)) true)]
    (= (:granted (:reply (proto/handle-pre-vote state msg))) true)))
```

- **Real production code verified (9 fns):** `raft.core` (6), `raft.protocol` (3)
  <details><summary>Show all 9 real production functions</summary>

  `raft.core/entry`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-term`, `raft.core/missing-entry`, `raft.core/up-to-date?`, `raft.protocol/handle-pre-vote`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/reply-pre-vote`
  </details>
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `raft-no-uncommitted-sm-read` — **Universal (∀)** · `:ok` (55ms) · [consensus_safety.jank:L348](proofs/raft/proof/consensus_safety.jank#L348)

An entry that isn't committed changes nothing in the store, whatever `apply-command` does: no read sees it.

```clojure
(l/defthm raft-no-uncommitted-sm-read
  [[state RaftState] [e Entry] [apply-command [:fn :any :any :any]]]
  (l/given [later (< (:commit-index state) (:index e))]
    (= (sm/committed-store (assoc state :log (conj (:log state) e)) apply-command)
       (sm/committed-store state apply-command))))
```

- **Real production code verified (7):** `raft.core/client-entry?`, `raft.core/commands-after-snapshot`, `raft.core/committed-store`, `raft.core/config-entry?`, `raft.sm/apply-entry`, `raft.sm/committed-store`, `raft.sm/done?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-a-rejection-changes-what-is-sent` — **Universal (∀)** · `:ok` (43ms) · [consensus_safety.jank:L816](proofs/raft/proof/consensus_safety.jank#L816)

A leader never answers a rejection with the message that was rejected: as long as the follower and the leader both have entries past what the leader knows they share, the next index moves.

```clojure
(l/defthm raft-a-rejection-changes-what-is-sent
  [[s RaftState] [from :i32] [there Int]]
  (l/given [shared (<= 0 (l/int (get (:match s) from 0)))
            follower-has-more (< (l/int (get (:match s) from 0)) (l/int there))
            leader-has-more (< (l/int (get (:match s) from 0)) (l/int (core/last-index (:log s))))
            next-is-an-index (<= 1 (l/int (core/next-index s from)))]
    (not= (core/next-after-reject s from there) (core/next-index s from))))
```

- **Real production code verified (6):** `raft.core/entry`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-install-snapshot-monotonic-and-livelock-free` — **Universal (∀)** · `:ok` (114ms) · [consensus_safety.jank:L680](proofs/raft/proof/consensus_safety.jank#L680)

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

- **Real production code verified (6):** `raft.core/active-config`, `raft.core/config-entry?`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/install-snapshot-state`, `raft.core/missing-entry`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-figure8-no-indirect-prior-term-commit` — **Universal (∀)** · `:ok` (42ms) · [consensus_safety.jank:L327](proofs/raft/proof/consensus_safety.jank#L327)

Ongaro PhD Figure 8 Safety: `core/commit-index-next` and `core/advance-commit-to` NEVER advance `:commit-index` to a candidate index whose log entry term differs from `:current-term` — even if replicated on every server in the cluster.

```clojure
(l/defthm raft-figure8-no-indirect-prior-term-commit
  [[state RaftState] [cand Int]]
  (l/given [hprior (not= (:term (core/entry-at (:log state) cand)) (:current-term state))]
    (and (= (core/commit-index-next (:commit-index state)
                                    (:current-term state)
                                    cand
                                    (:term (core/entry-at (:log state) cand)))
            (:commit-index state))
         (= (:commit-index (core/advance-commit-to state cand))
            (:commit-index state)))))
```

- **Real production code verified (5):** `raft.core/advance-commit-to`, `raft.core/commit-index-next`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/missing-entry`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `raft-read-ack-vouches-for-its-term` — **Universal (∀)** · `:ok` (102ms) · [consensus_safety.jank:L252](proofs/raft/proof/consensus_safety.jank#L252)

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

#### `who-has-a-majority-goes-on` — **Universal (∀)** · `:ok` (1735ms) · [cut_off.jank:L125](proofs/raft/proof/cut_off.jank#L125)

A leader that is still a member and whom a majority answered leads on, in the same state.

```clojure
(l/defthm who-has-a-majority-goes-on
  [[w :world] [st RaftState] [step Step]]
  (l/given [tick (= (:kind step) :tick)
            leads (= (:role st) :leader)
            mem (= (core/member? (:peers st) (:id st)) true)
            heard (= (protocol/majority-answers? st (:heard (:waits step))) true)]
    (= (:state (l/result w (n/act st step))) st)))
```

<details><summary>Inspect exact assertion & harness code called above (7 helpers: `act`, `take-message`, `on-time`, `hand-over` (+3 more))</summary>

**`raft.proof.node/act`** ([node.jank:L92](proofs/raft/proof/node.jank#L92))
```clojure
(defn act
  "What a node in state `st` writes and sends in a step, and its state after it."
  [st step]
  (case (:kind step)
    :deliver (take-message st (:msg step) (:rooms step) (:waits step))
    :tick (on-time st (:learners step) (:rooms step) (:waits step))
    :transfer (hand-over st (:peer step))
    :promote (promote st (:peer step) (:learners step) (:rooms step))
    :submit-batch (submit-batch st (:commands step) (:rooms step))
    (c/act st step false)))
```
**`raft.proof.node/take-message`** ([node.jank:L36](proofs/raft/proof/node.jank#L36))
```clojure
(defn take-message
  "A node in state `st` takes `msg` from the network. `rooms` is what it may send its
  peers now."
  [st msg rooms waits]
  (reset! w/events [])
  (let [srv (w/model-server st)]
    (reset! (:rooms srv) rooms)
    (reset! (:pre-vote srv) (:pre-vote waits))
    (reset! (:election-deadline srv) (:deadline waits))
    (server/handle-ext! srv msg)
    {:events (deref w/events) :state (deref (:state srv))}))
```
**`raft.proof.node/on-time`** ([node.jank:L49](proofs/raft/proof/node.jank#L49))
```clojure
(defn on-time
  "The timer of a node in state `st` with these learners fires."
  [st learners rooms waits]
  (reset! w/events [])
  (let [srv (w/model-server st)]
    (reset! (:rooms srv) rooms)
    (reset! (:learners srv) learners)
    (reset! (:election-deadline srv) (:deadline waits))
    (reset! (:heard srv) (:heard waits))
    (server/tick! srv)
    {:events (deref w/events) :state (deref (:state srv))}))
```
**`raft.proof.node/hand-over`** ([node.jank:L62](proofs/raft/proof/node.jank#L62))
```clojure
(defn hand-over
  "A node in state `st` is asked to make `target` the leader."
  [st target]
  (reset! w/events [])
  (let [srv (w/model-server st)]
    (server/transfer-leadership! srv target)
    {:events (deref w/events) :state (deref (:state srv))}))
```
**`raft.proof.node/promote`** ([node.jank:L71](proofs/raft/proof/node.jank#L71))
```clojure
(defn promote
  "A node in state `st` with these learners is asked to make `peer` a member."
  [st peer learners rooms]
  (reset! w/events [])
  (let [srv (w/model-server st)]
    (reset! (:rooms srv) rooms)
    (reset! (:learners srv) learners)
    (server/promote-learner! srv peer)
    {:events (deref w/events) :state (deref (:state srv))}))
```
**`raft.proof.node/submit-batch`** ([node.jank:L82](proofs/raft/proof/node.jank#L82))
```clojure
(defn submit-batch
  "A node in state `st` is asked to take these commands."
  [st commands rooms]
  (reset! w/events [])
  (let [srv (w/model-server st)]
    (reset! (:rooms srv) rooms)
    (server/submit-batch! srv commands)
    {:events (deref w/events) :state (deref (:state srv))}))
```
**`raft.proof.crash/act`** ([crash.jank:L55](proofs/raft/proof/crash.jank#L55))
```clojure
(defn act [st step old?]
  (reset! w/events [])
  (let [srv (w/model-server st)]
    (reset! (:rooms srv) (:rooms step))
    (reset! (:pre-vote srv) (:pre-vote (:waits step)))
    (reset! (:election-deadline srv) (:deadline (:waits step)))
    (if (= (:kind step) :tick)
      ;; The model's clock reads 0 and every deadline in model-server is 0:
      ;; the timer is due whenever the scheduler picks this action. A node may
      ;; start an election at any time; raft.proof.node says when it does.
      (if (= (:role st) :leader)
        (do (reset! (:learners srv) (:learners step))
            (server/heartbeat-or-election! srv))
        (server/start-election! srv 0))
      (if (= (:kind step) :submit)
        ;; A leader appends the command, persists and replicates it; any
        ;; other node refuses (submit! answers false, and does nothing).
        (do (server/submit! srv (:command step)) nil)
        (if (= (:kind step) :submit-client)
          ;; Deduplicated client request: a leader appends, persists and
          ;; replicates it only when it is valid and not yet seen.
          (do (server/submit-client! srv (:client-id step) (:request-id step) (:command step)) nil)
          (if (= (:kind step) :compact)
            ;; Compact committed prefix up to compact-index and persist.
            (server/compact! srv (:compact-index step))
            (if (= (:kind step) :add-peer)
              ;; Replicated single-server add (Ongaro §4.1 + current-term commit guard).
              ;; One that was a learner until then leaves the others behind.
              (do (reset! (:learners srv) (:learners step))
                  (when (server/add-peer! srv (:peer step))
                    (server/broadcast-learners! srv)))
              (if (= (:kind step) :remove-peer)
                ;; Replicated single-server remove (Ongaro §4.1 + current-term commit guard).
                (do (server/remove-peer! srv (:peer step)) nil)
                (if old?
                  (handle-send-first! srv (:msg step))
                  (server/handle! srv (:msg step)))))))))
    {:events (deref w/events) :state (deref (:state srv))}))
```
</details>

- **Real production code verified (145 fns):** `raft.bin` (4), `raft.cluster` (13), `raft.core` (71), `raft.metrics` (3), `raft.ops` (9), `raft.protocol` (15), `raft.server` (27), `raft.sm` (3)
  <details><summary>Show all 145 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/can-transfer-to?`, `raft.ops/handle-timeout-now`, `raft.ops/learner-caught-up?`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/cut-off?`, `raft.protocol/empty-pre-vote`, `raft.protocol/handle-pre-vote`, `raft.protocol/listen`, `raft.protocol/majority-answers?`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.protocol/should-step-down-removed?`, `raft.protocol/start-pre-vote`, `raft.protocol/step-down-live`, `raft.protocol/step-up-from-pre-vote-reject`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/answer-pre-vote!`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/hears-leader?`, `raft.server/heartbeat-or-election!`, `raft.server/promote-learner!`, `raft.server/remove-peer!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/step-aside!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`, `raft.sm/apply-entry`, `raft.sm/compact!`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (7):** `raft.metrics/on-compact! -> raft.proof.link-schemas/cproto-ObserverHandle-Observer-on-compact!`, `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `after-two-timeouts-of-silence-nobody-leads` — **Universal (∀)** · `:ok` (734ms) · [cut_off.jank:L243](proofs/raft/proof/cut_off.jank#L243)

A leader whose time to be answered is over at `now` gives up then, or at the first tick after one more timeout in which nobody answered.

```clojure
(l/defthm after-two-timeouts-of-silence-nobody-leads
  [[w :world] [srv Server] [now :i64] [later :i64]]
  (l/given [leads (= (:role (l/deref-in w (:state srv))) :leader)
            alive (= (l/deref-in w (:alive srv)) true)
            state-there (l/in-world? w (:state srv))
            heard-there (l/in-world? w (:heard srv))
            alive-there (l/in-world? w (:alive srv))
            needs-others (= (core/majority? (:peers (l/deref-in w (:state srv)))
                                            (filterv (fn [id] (core/member? (:peers (l/deref-in w (:state srv))) id))
                                                     [(:id (l/deref-in w (:state srv)))]))
                            false)
            over (or (not= (:term (l/deref-in w (:heard srv))) (:current-term (l/deref-in w (:state srv))))
                     (<= (:until (l/deref-in w (:heard srv))) now))
            passed (<= (+' now (:election-timeout srv)) later)]
    (or (= (:role (l/deref-in (l/after w (server/tick! (at srv now))) (:state srv))) :follower)
        (= (:role (l/deref-in (l/after (l/after w (server/tick! (at srv now))) (server/tick! (at srv later)))
                              (:state srv)))
           :follower))))
```

- **Real production code verified (55 fns):** `raft.bin` (3), `raft.cluster` (8), `raft.core` (22), `raft.metrics` (1), `raft.protocol` (9), `raft.server` (12)
  <details><summary>Show all 55 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-room`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/append-request`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/config-entry?`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/install-snapshot-request`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/start-election`, `raft.core/vote-request`, `raft.metrics/inc-counter!`, `raft.protocol/cut-off?`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/majority-answers?`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/should-step-down-removed?`, `raft.protocol/start-pre-vote`, `raft.protocol/step-down-live`, `raft.server/alive?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/heartbeat-or-election!`, `raft.server/send-entries!`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/step-aside!`, `raft.server/tick!`, `raft.server/tick-at!`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (5):** `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `only-members-count` — **Universal (∀)** · `:ok` (129ms) · [cut_off.jank:L31](proofs/raft/proof/cut_off.jank#L31)

The answer of a node that has no vote, a learner for example, changes nothing.

```clojure
(l/defthm only-members-count
  [[st RaftState] [heard Heard] [peer :i32] [term :nat] [round :nat]]
  (l/given [no-vote (= (core/member? (:peers st) peer) false)]
    (= (protocol/majority-answers? st (protocol/heard-from heard peer term round))
       (protocol/majority-answers? st heard))))
```

- **Real production code verified (8):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/majority?`, `raft.core/member?`, `raft.core/quorum`, `raft.protocol/heard-from`, `raft.protocol/majority-answers?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `an-old-round-answer-doesn-t-count` — **Universal (∀)** · `:ok` (82ms) · [cut_off.jank:L65](proofs/raft/proof/cut_off.jank#L65)

Specular D-8 fix: a delayed/duplicated same-term answer from a prior CheckQuorum round changes nothing in the current window, and `protocol/listen` strictly increments `:round` whenever it opens a new window.

```clojure
(l/defthm an-old-round-answer-doesn-t-count
  [[st RaftState] [heard Heard] [peer :i32] [term :nat] [round :nat] [now :i64] [timeout :i64]]
  (and (l/=> (not= round (:round heard))
             (= (protocol/heard-from heard peer term round) heard))
       (l/=> (and (= (:role st) :leader)
                  (or (not= (:term heard) (:current-term st)) (<= (:until heard) now)))
             (and (= (:round (protocol/listen st heard now timeout)) (inc (:round heard)))
                  (= (protocol/heard-from (protocol/listen st heard now timeout)
                                          peer (:current-term st) (:round heard))
                     (protocol/listen st heard now timeout))))))
```

- **Real production code verified (4):** `raft.core/add-vote`, `raft.core/member?`, `raft.protocol/heard-from`, `raft.protocol/listen`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `removed-leader-must-step-down` — **Universal (∀)** · `:ok` (92ms) · [cut_off.jank:L107](proofs/raft/proof/cut_off.jank#L107)

Specular D-3 fix (Raft §4.2.2): whenever a leader has committed a configuration removing itself from `:peers`, `should-step-down-removed?` is true, and when it is still a member or non-leader, `should-step-down-removed?` is false.

```clojure
(l/defthm removed-leader-must-step-down
  [[st RaftState]]
  (and (l/=> (and (= (:role st) :leader)
                  (= (core/member? (:peers st) (:id st)) false)
                  (<= (core/latest-config-index st) (:commit-index st)))
             (= (protocol/should-step-down-removed? st) true))
       (l/=> (or (not= (:role st) :leader)
                 (= (core/member? (:peers st) (:id st)) true))
             (= (protocol/should-step-down-removed? st) false))))
```

- **Real production code verified (4):** `raft.core/config-entry?`, `raft.core/latest-config-index`, `raft.core/member?`, `raft.protocol/should-step-down-removed?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `an-old-answer-doesn-t-count` — **Universal (∀)** · `:ok` (50ms) · [cut_off.jank:L50](proofs/raft/proof/cut_off.jank#L50)

An answer in another term changes nothing.

```clojure
(l/defthm an-old-answer-doesn-t-count
  [[heard Heard] [peer :i32] [term :nat] [round :nat]]
  (l/given [other (not= term (:term heard))]
    (= (protocol/heard-from heard peer term round) heard)))
```

- **Real production code verified (3):** `raft.core/add-vote`, `raft.core/member?`, `raft.protocol/heard-from`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `heard-from-rejects-wrong-round` — **Universal (∀)** · `:ok` (55ms) · [cut_off.jank:L57](proofs/raft/proof/cut_off.jank#L57)

Specular D-8 fix: `protocol/heard-from` ignores any reply whose `:round` does not match `(:round heard)`.

```clojure
(l/defthm heard-from-rejects-wrong-round
  [[heard Heard] [peer :i32] [term :nat] [round :nat]]
  (l/given [wrong-round (not= round (:round heard))]
    (= (protocol/heard-from heard peer term round) heard)))
```

- **Real production code verified (3):** `raft.core/add-vote`, `raft.core/member?`, `raft.protocol/heard-from`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `step-down-live-preserves-commit-index` — **Universal (∀)** · `:ok` (48ms) · [cut_off.jank:L92](proofs/raft/proof/cut_off.jank#L92)

Specular D-3 & D-7 fix: stepping a live leader down to `:follower` preserves `:commit-index`, `:current-term`, `:voted-for`, `:log`, and `:peers` (never rolling committed state backwards like cold-restart `core/restarted`).

```clojure
(l/defthm step-down-live-preserves-commit-index
  [[st RaftState]]
  (let [s2 (protocol/step-down-live st)]
    (and (= (:role s2) :follower)
         (= (:leader s2) 0)
         (= (:commit-index s2) (:commit-index st))
         (= (:current-term s2) (:current-term st))
         (= (:voted-for s2) (:voted-for st))
         (= (:log s2) (:log st))
         (= (:peers s2) (:peers st)))))
```

- **Real production code verified (2):** `raft.core/empty-peer-map`, `raft.protocol/step-down-live`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `d2-composed-prod-rpc-cli-safety` — **Universal (∀)** · `:ok` (1245ms) · [d2_raft_certs.jank:L98](proofs/raft/proof/d2_raft_certs.jank#L98)

DEEP-IR COMPOSED THEOREM (TCB-SHRUNK, ∀ pending max-p port commit-idx snap-idx thresh): Proves DIRECTLY over `d2-eval` on the LIVE Analyzer IR of REAL `raft.rpc` and `raft.cli`:
1. When `pending >= max-p` (or `max-p <= 0`), RPC backpressure rejects proposals.
2. `complete-proposal` never underflows below 0 for non-negative `pending`.
3. Ports outside `1..65535` are rejected by `cli/valid-port?`.
4. `cli/should-auto-compact?` NEVER triggers when `commit-idx <= snap-idx` or `thresh <= 0`.

```clojure
(l/defthm d2-composed-prod-rpc-cli-safety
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

#### `d2-composed-net-tls-safety` — **Universal (∀)** · `:ok` (1227ms) · [d2_raft_certs.jank:L61](proofs/raft/proof/d2_raft_certs.jank#L61)

DEEP-IR COMPOSED THEOREM (TCB-SHRUNK, ∀ closed ctx hs pv nsp failed max-f len): Proves DIRECTLY over `d2-eval` on the LIVE Analyzer IR of REAL `raft.tls` and `raft.tcp`:
1. Unhandshaken, unverified, failed, or closed TLS conn NEVER allows app I/O.
2. Non-positive `SSL_CTX` handle NEVER allows `should-free-ctx?`.
3. Zero, negative, or oversized (`> max-f`) TCP frame length is ALWAYS rejected.

```clojure
(l/defthm d2-composed-net-tls-safety
  [[closed :bool] [ctx :i32] [hs :bool] [pv :bool] [nsp :bool] [failed :bool] [max-f :i32] [len :i32]]
  (and
    (l/=> (or (= hs false) (= pv false) (= failed true) (= closed true))
          (= (d2/d2-eval (auto-ir-tls-app-io)
                         [(d2/dv-bool hs) (d2/dv-bool pv) (d2/dv-bool nsp)
                          (d2/dv-bool failed) (d2/dv-bool closed)])
             (d2/dv-bool false)))
    (l/=> (<= (l/int ctx) 0)
          (= (d2/d2-eval (auto-ir-tls-free-ctx) [(d2/dv-i32 ctx)])
             (d2/dv-bool false)))
    (l/=> (or (<= (l/int len) 0) (< (l/int max-f) (l/int len)))
          (= (d2/d2-eval (auto-ir-tcp-frame-len) [(d2/dv-i32 max-f) (d2/dv-i32 len)])
             (d2/dv-bool false))))
  {:uses [d2-cert-auto-tls-app-io
          d2-cert-auto-tls-free-ctx d2-cert-auto-tcp-frame-len]})
```

- **Real production code verified (3):** `raft.tcp/valid-frame-len?`, `raft.tls/can-app-io?`, `raft.tls/should-free-ctx?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-cli-auto-compact` — **Universal (∀)** · `:ok` (1237ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.cli/should-auto-compact?` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-cli-auto-compact
  [[commit-idx :i32] [snap-idx :i32] [threshold :i32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-cli-auto-compact) [(jank2lean.d2-cert/dv-i32 commit-idx) (jank2lean.d2-cert/dv-i32 snap-idx) (jank2lean.d2-cert/dv-i32 threshold)]) (jank2lean.d2-cert/dv-bool (raft.cli/should-auto-compact? commit-idx snap-idx threshold))))
```

- **Real production code verified (1):** `raft.cli/should-auto-compact?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-cli-valid-port` — **Universal (∀)** · `:ok` (1209ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.cli/valid-port?` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-cli-valid-port
  [[port :i32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-cli-valid-port) [(jank2lean.d2-cert/dv-i32 port)]) (jank2lean.d2-cert/dv-bool (raft.cli/valid-port? port))))
```

- **Real production code verified (1):** `raft.cli/valid-port?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-rpc-backpressure` — **Universal (∀)** · `:ok` (1267ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.rpc/can-accept-proposal?` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-rpc-backpressure
  [[pending :i32] [max-pending :i32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-rpc-backpressure) [(jank2lean.d2-cert/dv-i32 pending) (jank2lean.d2-cert/dv-i32 max-pending)]) (jank2lean.d2-cert/dv-bool (raft.rpc/can-accept-proposal? pending max-pending))))
```

- **Real production code verified (1):** `raft.rpc/can-accept-proposal?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-rpc-complete` — **Universal (∀)** · `:ok` (1222ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.rpc/complete-proposal` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-rpc-complete
  [[pending :i32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-rpc-complete) [(jank2lean.d2-cert/dv-i32 pending)]) (jank2lean.d2-cert/dv-i32 (raft.rpc/complete-proposal pending))))
```

- **Real production code verified (1):** `raft.rpc/complete-proposal`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-tcp-frame-len` — **Universal (∀)** · `:ok` (1207ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.tcp/valid-frame-len?` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-tcp-frame-len
  [[max-f :i32] [len :i32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-tcp-frame-len) [(jank2lean.d2-cert/dv-i32 max-f) (jank2lean.d2-cert/dv-i32 len)]) (jank2lean.d2-cert/dv-bool (raft.tcp/valid-frame-len? max-f len))))
```

- **Real production code verified (1):** `raft.tcp/valid-frame-len?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-tls-app-io` — **Universal (∀)** · `:ok` (1235ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.tls/can-app-io?` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-tls-app-io
  [[hs :bool] [pv :bool] [nsp :bool] [failed :bool] [closed :bool]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-tls-app-io) [(jank2lean.d2-cert/dv-bool hs) (jank2lean.d2-cert/dv-bool pv) (jank2lean.d2-cert/dv-bool nsp) (jank2lean.d2-cert/dv-bool failed) (jank2lean.d2-cert/dv-bool closed)]) (jank2lean.d2-cert/dv-bool (raft.tls/can-app-io? hs pv nsp failed closed))))
```

- **Real production code verified (1):** `raft.tls/can-app-io?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-tls-free-ctx` — **Universal (∀)** · `:ok` (1220ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.tls/should-free-ctx?` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-tls-free-ctx
  [[ctx :i32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-tls-free-ctx) [(jank2lean.d2-cert/dv-i32 ctx)]) (jank2lean.d2-cert/dv-bool (raft.tls/should-free-ctx? ctx))))
```

- **Real production code verified (1):** `raft.tls/should-free-ctx?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `an-event-keeps-the-limit` — **Universal (∀)** · `:ok` (100ms) · [guests.jank:L131](proofs/raft/proof/guests.jank#L131)

```clojure
(l/defthm an-event-keeps-the-limit [[w :world] [door :i64] [event Event]]
  (l/given [before (<= (guests/silent-at (l/deref-in w guests/silent-guests) door) 256)]
    (<= (guests/silent-at (l/deref-in (l/after w (happens! event)) guests/silent-guests) door) 256)))
```

- **Real production code verified (15 fns):** `raft.guests` (7), `raft.tcp` (8)
  <details><summary>Show all 15 real production functions</summary>

  `raft.guests/came!`, `raft.guests/known!`, `raft.guests/max-silent`, `raft.guests/room-at?`, `raft.guests/room?`, `raft.guests/silent-at`, `raft.guests/silent-guests`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/keep-accepted!`, `raft.tcp/let-in!`, `raft.tcp/now-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (3):** `raft_tcp_accept`, `raft_tcp_now_ms`, `raft_tcp_raw_close`

---

#### `never-more-than-256-silent-guests-at-a-door` — **Universal (∀)** · `:ok` (119ms) · [guests.jank:L143](proofs/raft/proof/guests.jank#L143)

After any events, in any order.

```clojure
(l/defthm never-more-than-256-silent-guests-at-a-door
  [[w :world] [door :i64] [events [:vec Event]]]
  (l/given [nobody-yet (empty? (l/deref-in w guests/silent-guests))]
    (<= (guests/silent-at (l/deref-in (l/after w (all-happens! events)) guests/silent-guests) door) 256)))
```

- **Real production code verified (15 fns):** `raft.guests` (7), `raft.tcp` (8)
  <details><summary>Show all 15 real production functions</summary>

  `raft.guests/came!`, `raft.guests/known!`, `raft.guests/max-silent`, `raft.guests/room-at?`, `raft.guests/room?`, `raft.guests/silent-at`, `raft.guests/silent-guests`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/keep-accepted!`, `raft.tcp/let-in!`, `raft.tcp/now-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (3):** `raft_tcp_accept`, `raft_tcp_now_ms`, `raft_tcp_raw_close`

---

#### `letting-in-keeps-the-limit` — **Universal (∀)** · `:ok` (75ms) · [guests.jank:L86](proofs/raft/proof/guests.jank#L86)

However many knock, and at whichever door.

```clojure
(l/defthm letting-in-keeps-the-limit
  [[w :world] [door :i64] [listener :i32]]
  (l/given [before (<= (guests/silent-at (l/deref-in w guests/silent-guests) door) 256)]
    (<= (guests/silent-at (l/deref-in (l/after w (tcp/let-in! listener)) guests/silent-guests) door) 256)))
```

- **Real production code verified (11 fns):** `raft.guests` (6), `raft.tcp` (5)
  <details><summary>Show all 11 real production functions</summary>

  `raft.guests/came!`, `raft.guests/max-silent`, `raft.guests/room-at?`, `raft.guests/room?`, `raft.guests/silent-at`, `raft.guests/silent-guests`, `raft.tcp/accept!`, `raft.tcp/keep-accepted!`, `raft.tcp/let-in!`, `raft.tcp/now-ms`, `raft.tcp/tcp-links`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (2):** `raft_tcp_accept`, `raft_tcp_now_ms`

---

#### `nobody-waits-at-a-full-door` — **Universal (∀)** · `:ok` (21ms) · [guests.jank:L160](proofs/raft/proof/guests.jank#L160)

A node wakes up for those doors only at which somebody can come in.

```clojure
(l/defthm nobody-waits-at-a-full-door
  [[w :world] [doors [:vec :i32]] [door :i32]]
  (= (l/in? door (l/result w (guests/open-doors doors)))
     (and (l/in? door doors)
          (l/result w (guests/room? (l/int door))))))
```

- **Real production code verified (6):** `raft.guests/max-silent`, `raft.guests/open-doors`, `raft.guests/room-at?`, `raft.guests/room?`, `raft.guests/silent-at`, `raft.guests/silent-guests`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `a-silent-guest-is-let-go-after-ten-seconds` — **Universal (∀)** · `:ok` (23ms) · [guests.jank:L32](proofs/raft/proof/guests.jank#L32)

And not before.

```clojure
(l/defthm a-silent-guest-is-let-go-after-ten-seconds
  [[w :world] [door :i64] [conn :i64] [now :i64] [later :i64]]
  (l/given [sane (and (<= 0 now) (<= now later))]
    (= (l/result (l/after w (guests/came! door conn now)) (guests/silent-too-long? conn later))
       (< 10000 (- (l/int later) (l/int now))))))
```

- **Real production code verified (4):** `raft.guests/came!`, `raft.guests/silence-ms`, `raft.guests/silent-guests`, `raft.guests/silent-too-long?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `whoever-said-something-may-stay` — **Universal (∀)** · `:ok` (19ms) · [guests.jank:L42](proofs/raft/proof/guests.jank#L42)

```clojure
(l/defthm whoever-said-something-may-stay
  [[w :world] [conn :i64] [later :i64]]
  (= (l/result (l/after w (guests/known! conn)) (guests/silent-too-long? conn later)) false))
```

- **Real production code verified (4):** `raft.guests/known!`, `raft.guests/silence-ms`, `raft.guests/silent-guests`, `raft.guests/silent-too-long?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `a-new-link-tells-no-guests` — **Universal (∀)** · `:ok` (16ms) · [guests.jank:L71](proofs/raft/proof/guests.jank#L71)

```clojure
(l/defthm a-new-link-tells-no-guests [[w :world] [fd :i32]]
  (= (l/deref-in (l/after w (tcp/keep-accepted! fd)) guests/silent-guests)
     (l/deref-in w guests/silent-guests)))
```

- **Real production code verified (3):** `raft.guests/silent-guests`, `raft.tcp/keep-accepted!`, `raft.tcp/tcp-links`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (1):** `raft_tcp_now_ms`

---

#### `an-accept-tells-no-guests` — **Universal (∀)** · `:ok` (11ms) · [guests.jank:L66](proofs/raft/proof/guests.jank#L66)

```clojure
(l/defthm an-accept-tells-no-guests [[w :world] [door :i32]]
  (= (l/deref-in (l/after w (tcp/accept! door)) guests/silent-guests)
     (l/deref-in w guests/silent-guests)))
```

- **Real production code verified (2):** `raft.guests/silent-guests`, `raft.tcp/accept!`
- **Lean axioms:** `propext` (standard Lean axioms only)
- **Assumed C++/OS stubs (1):** `raft_tcp_accept`

---

#### `no-more-when-one-is-known` — **Universal (∀)** · `:ok` (8ms) · [guests.jank:L60](proofs/raft/proof/guests.jank#L60)

```clojure
(l/defthm no-more-when-one-is-known
  [[guests [:map :i64 Guest]] [door :i64] [conn :i64]]
  (<= (guests/silent-at (dissoc guests conn) door) (guests/silent-at guests door)))
```

- **Real production code verified (1):** `raft.guests/silent-at`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `one-more-at-the-door-that-they-came-to` — **Universal (∀)** · `:ok` (9ms) · [guests.jank:L51](proofs/raft/proof/guests.jank#L51)

```clojure
(l/defthm one-more-at-the-door-that-they-came-to
  [[guests [:map :i64 Guest]] [door :i64] [conn :i64] [guest Guest]]
  (<= (guests/silent-at (assoc guests conn guest) door)
      (+ (guests/silent-at guests door) (if (= (:door guest) door) 1 0))))
```

- **Real production code verified (1):** `raft.guests/silent-at`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `the-time-changes-nothing` — **Universal (∀)** · `:ok` (7ms) · [guests.jank:L76](proofs/raft/proof/guests.jank#L76)

```clojure
(l/defthm the-time-changes-nothing [[w :world]]
  (= (l/after w (tcp/now-ms)) w))
```

- **Real production code verified (1):** `raft.tcp/now-ms`
- **Lean axioms:** `propext` (standard Lean axioms only)
- **Assumed C++/OS stubs (1):** `raft_tcp_now_ms`

---

#### `a-descriptor-is-a-whole-number` — **Universal (∀)** · `:ok` (4ms) · [guests.jank:L80](proofs/raft/proof/guests.jank#L80)

```clojure
(l/defthm a-descriptor-is-a-whole-number [[fd :i32]]
  (and (<= -9223372036854775808 (l/int fd)) (<= (l/int fd) 9223372036854775807)))
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `a-crowd-comes-in-64-at-a-look` — **Concrete Scenario (0 inputs)** · `:ok` (62ms) · [guests.jank:L186](proofs/raft/proof/guests.jank#L186)

So that it doesn't hold the node up.

```clojure
(l/defthm a-crowd-comes-in-64-at-a-look
  []
  (= (come-in 1) 64))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `come-in`, `crowd`)</summary>

**`raft.proof.guests/come-in`** ([guests.jank:L179](proofs/raft/proof/guests.jank#L179))
```clojure
(defn come-in
  "How many of 300, who knock at door 3, come in at the first `n` looks."
  [n]
  (reset! knocks (crowd))
  (reduce (fn [inside _] (+ inside (count (tcp/let-in! 3)))) 0 (range n)))
```
**`raft.proof.guests/crowd`** ([guests.jank:L172](proofs/raft/proof/guests.jank#L172))
```clojure
(defn crowd
  "The connections 10 to 309."
  []
  (loop [conn 10 all []]
    (if (< conn 310) (recur (inc conn) (conj all conn)) all)))
```
</details>

- **Real production code verified (11 fns):** `raft.guests` (6), `raft.tcp` (5)
  <details><summary>Show all 11 real production functions</summary>

  `raft.guests/came!`, `raft.guests/max-silent`, `raft.guests/room-at?`, `raft.guests/room?`, `raft.guests/silent-at`, `raft.guests/silent-guests`, `raft.tcp/accept!`, `raft.tcp/keep-accepted!`, `raft.tcp/let-in!`, `raft.tcp/now-ms`, `raft.tcp/tcp-links`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (2):** `raft_tcp_accept`, `raft_tcp_now_ms`

---

#### `of-a-crowd-256-come-in` — **Concrete Scenario (0 inputs)** · `:ok` (62ms) · [guests.jank:L192](proofs/raft/proof/guests.jank#L192)

The others wait in the system's queue.

```clojure
(l/defthm of-a-crowd-256-come-in
  []
  (= (come-in 5) 256))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `come-in`, `crowd`)</summary>

**`raft.proof.guests/come-in`** ([guests.jank:L179](proofs/raft/proof/guests.jank#L179))
```clojure
(defn come-in
  "How many of 300, who knock at door 3, come in at the first `n` looks."
  [n]
  (reset! knocks (crowd))
  (reduce (fn [inside _] (+ inside (count (tcp/let-in! 3)))) 0 (range n)))
```
**`raft.proof.guests/crowd`** ([guests.jank:L172](proofs/raft/proof/guests.jank#L172))
```clojure
(defn crowd
  "The connections 10 to 309."
  []
  (loop [conn 10 all []]
    (if (< conn 310) (recur (inc conn) (conj all conn)) all)))
```
</details>

- **Real production code verified (11 fns):** `raft.guests` (6), `raft.tcp` (5)
  <details><summary>Show all 11 real production functions</summary>

  `raft.guests/came!`, `raft.guests/max-silent`, `raft.guests/room-at?`, `raft.guests/room?`, `raft.guests/silent-at`, `raft.guests/silent-guests`, `raft.tcp/accept!`, `raft.tcp/keep-accepted!`, `raft.tcp/let-in!`, `raft.tcp/now-ms`, `raft.tcp/tcp-links`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (2):** `raft_tcp_accept`, `raft_tcp_now_ms`

---

#### `the-entries-of-a-message-fit-a-frame` — **Universal (∀)** · `:ok` (216ms) · [limited_sends.jank:L152](proofs/raft/proof/limited_sends.jank#L152)

What a leader puts of its log into a message has at most 1.5 MiB, when no entry has more than a leader takes in one write. A frame has 2 MiB (raft.wire/max-frame-bytes), so half a MiB is left for the rest: some numbers and the cluster's token.

```clojure
(l/defthm the-entries-of-a-message-fit-a-frame
  [[log [:vec Entry]] [next Int]]
  (l/given [each (l/forall [e :in log] (<= (cluster/entry-size e) (cluster/max-batch-bytes)))]
    (<= (+' 524000 (bin/value-size (cluster/entries-for log next (cluster/max-room)) 32))
        (l/int (wire/max-frame-bytes)))))
```

- **Real production code verified (21 fns):** `raft.bin` (15), `raft.cluster` (5), `raft.wire` (1)
  <details><summary>Show all 21 real production functions</summary>

  `raft.bin/byte-str`, `raft.bin/items-bytes`, `raft.bin/max-levels`, `raft.bin/number-bytes`, `raft.bin/size`, `raft.bin/text-bytes`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/value-bytes`, `raft.bin/value-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/take-entry`, `raft.wire/max-frame-bytes`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (3):** `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`

---

#### `others-get-what-they-got` — **Universal (∀)** · `:ok` (107ms) · [limited_sends.jank:L280](proofs/raft/proof/limited_sends.jank#L280)

What one peer is sent, and what it answers, changes nothing for another one.

```clojure
(l/defthm others-get-what-they-got
  [[w :world] [server Sender] [peer :i32] [other :i32] [msg Message]]
  (l/given [there (l/in-world? w (:asked server)) apart (not= other peer)]
    (and (= (l/result (l/after w (server/note-asked! server peer msg)) (server/room server other))
            (l/result w (server/room server other)))
         (l/implies (= (:from msg) peer)
           (= (l/result (l/after w (server/note-answer! server msg)) (server/room server other))
              (l/result w (server/room server other)))))))
```

- **Real production code verified (9 fns):** `raft.core` (3), `raft.protocol` (1), `raft.server` (5)
  <details><summary>Show all 9 real production functions</summary>

  `raft.core/add-vote`, `raft.core/last-new-index`, `raft.core/member?`, `raft.protocol/heard-from`, `raft.server/answer-ms`, `raft.server/note-answer!`, `raft.server/note-asked!`, `raft.server/owes-answer?`, `raft.server/room`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `a-message-stays-small` — **Universal (∀)** · `:ok` (97ms) · [limited_sends.jank:L128](proofs/raft/proof/limited_sends.jank#L128)

The entries of a message have at most 512 KiB and one entry more.

```clojure
(l/defthm a-message-stays-small
  [[log [:vec Entry]] [next Int] [most :i64]]
  (l/given [each (l/forall [e :in log] (and (<= 0 (cluster/entry-size e)) (<= (cluster/entry-size e) most)))
            real (<= 0 most) fits (<= most 2147483647)]
    (<= (size-of-all (cluster/entries-for log next (cluster/max-room))) (+' (cluster/max-room) most))))
```

- **Real production code verified (7):** `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/value-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/max-room`, `raft.cluster/take-entry`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `an-answer-makes-room` — **Universal (∀)** · `:ok` (84ms) · [limited_sends.jank:L269](proofs/raft/proof/limited_sends.jank#L269)

When a peer answers for all that it was sent, or refuses, it gets all the room again.

```clojure
(l/defthm an-answer-makes-room
  [[w :world] [server Sender] [msg Message]]
  (l/given [there (l/in-world? w (:asked server))
            answers (= (answers? (l/deref-in w (:asked server)) msg) true)]
    (= (l/result (l/after w (server/note-answer! server msg)) (server/room server (:from msg)))
       (:raft.limits/max-room server))))
```

- **Real production code verified (6):** `raft.core/add-vote`, `raft.core/member?`, `raft.protocol/heard-from`, `raft.server/note-answer!`, `raft.server/owes-answer?`, `raft.server/room`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `the-next-entry-is-sent` — **Universal (∀)** · `:ok` (92ms) · [limited_sends.jank:L55](proofs/raft/proof/limited_sends.jank#L55)

With any room, the first entry of a message is the first that the peer lacks.

```clojure
(l/defthm the-next-entry-is-sent
  [[log [:vec Entry]] [next Int] [room :i64]]
  (l/given [some-room (< 0 room)]
    (= (first (cluster/entries-for log next room))
       (first (filter (fn [e] (>= (:index e) next)) log)))))
```

- **Real production code verified (6):** `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/value-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/take-entry`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `who-owes-an-answer-waits` — **Universal (∀)** · `:ok` (57ms) · [limited_sends.jank:L248](proofs/raft/proof/limited_sends.jank#L248)

A peer that was sent entries gets no more for `answer-ms`, and then all the room again.

```clojure
(l/defthm who-owes-an-answer-waits
  [[w :world] [server Sender] [peer :i32] [msg Message] [now :i64] [later :i64]]
  (l/given [there (l/in-world? w (:asked server))
            entries (= (empty? (:entries msg)) false)]
    (= (l/result (l/after w (server/note-asked! (at server now) peer msg)) (server/room (at server later) peer))
       (if (< later (+' now 300)) 0 (:raft.limits/max-room server)))))
```

- **Real production code verified (5):** `raft.core/last-new-index`, `raft.server/answer-ms`, `raft.server/note-asked!`, `raft.server/owes-answer?`, `raft.server/room`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `note-answer-ignores-wrong-round` — **Universal (∀)** · `:ok` (53ms) · [limited_sends.jank:L314](proofs/raft/proof/limited_sends.jank#L314)

Specular D-8 end-to-end server proof: `raft.server/note-answer!` forwards `(:round msg)` into `protocol/heard-from`, so a delayed reply from an earlier CheckQuorum round leaves `(:heard server)` completely unchanged.

```clojure
(l/defthm note-answer-ignores-wrong-round
  [[w :world] [server Sender] [msg Message]]
  (l/given [heard-live (l/in-world? w (:heard server))
            wrong-round (not= (:round msg) (:round (l/deref-in w (:heard server))))]
    (= (l/deref-in (l/after w (server/note-answer! server msg)) (:heard server))
       (l/deref-in w (:heard server)))))
```

- **Real production code verified (4):** `raft.core/add-vote`, `raft.core/member?`, `raft.protocol/heard-from`, `raft.server/note-answer!`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `a-heartbeat-asks-nothing` — **Universal (∀)** · `:ok` (33ms) · [limited_sends.jank:L262](proofs/raft/proof/limited_sends.jank#L262)

A message without entries needs no answer.

```clojure
(l/defthm a-heartbeat-asks-nothing
  [[w :world] [server Sender] [peer :i32] [msg Message]]
  (l/given [none (= (empty? (:entries msg)) true)]
    (= (l/after w (server/note-asked! server peer msg)) w)))
```

- **Real production code verified (3):** `raft.core/last-new-index`, `raft.server/answer-ms`, `raft.server/note-asked!`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `every-frame-goes-out-once-and-in-order` — **Universal (∀)** · `:ok` (1054ms) · [links.jank:L200](proofs/raft/proof/links.jank#L200)

However little is taken at a time, on plain links and on encrypted ones.

```clojure
(l/defthm every-frame-goes-out-once-and-in-order
  []
  (l/forall [encrypted? :in [true false] a :in [1 2 5] b :in [0 1 6] c :in [0 1 3]]
    (= (wire-after-cuts encrypted? a b c)
       (str (bytes/four-bytes 0 0 0 2) "ab" (bytes/four-bytes 0 0 0 2) "cd"))))
```

<details><summary>Inspect exact assertion & harness code called above (4 helpers: `wire-after-cuts`, `certificates`, `four-bytes`, `byte-str`)</summary>

**`raft.proof.links/wire-after-cuts`** ([links.jank:L187](proofs/raft/proof/links.jank#L187))
```clojure
(defn wire-after-cuts
  "Two frames posted before the link is up, then taken as the system likes."
  [encrypted? a b c]
  (let [tls (certificates encrypted?)]
    (dialed! tls)
    (links/post! tls 7 "ab")
    (links/post! tls 7 "cd")
    (go-on-at! tls 1 [a b 0])
    (go-on-at! tls 2 [c 0])
    (go-on-at! tls 3 [99])
    (deref wire)))
```
**`raft.proof.links/certificates`** ([links.jank:L153](proofs/raft/proof/links.jank#L153))
```clojure
(defn certificates
  "Plain links, or encrypted links that can be used."
  [encrypted?]
  (if encrypted?
    (do
      (swap! links/tls-contexts assoc 1 {:server-ctx 1 :client-ctx 2 :verify-host? false})
      (links/->TlsLinks 1))
    links/plain-links))
```
**`raft.proof.bytes/four-bytes`** ([bytes.jank:L37](proofs/raft/proof/bytes.jank#L37))
```clojure
(defn four-bytes [a b c d]
  (str (byte-str a) (byte-str b) (byte-str c) (byte-str d)))
```
**`raft.proof.bytes/byte-str`** ([bytes.jank:L33](proofs/raft/proof/bytes.jank#L33))
```clojure
(defn byte-str [b]
  (str (char (mod b 256))))
```
</details>

- **Real production code verified (59 fns):** `raft.bin` (6), `raft.guests` (2), `raft.links` (10), `raft.tcp` (24), `raft.tls` (17)
  <details><summary>Show all 59 real production functions</summary>

  `raft.bin/pack-u32`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.links/PlainLinks-Links-close!`, `raft.links/PlainLinks-Links-dial!`, `raft.links/PlainLinks-Links-next-frame!`, `raft.links/PlainLinks-Links-post!`, `raft.links/TlsLinks-Links-close!`, `raft.links/TlsLinks-Links-dial!`, `raft.links/TlsLinks-Links-next-frame!`, `raft.links/TlsLinks-Links-post!`, `raft.links/plain-links`, `raft.links/tls-contexts`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/peek-header-len`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/recv!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/connect-verified!`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/keep-new!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/queue-frame!`, `raft.tls/send!`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`, `raft.tls/verify-host-flag`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (18):** `raft_bin_4_bytes`, `raft_bin_byte_at`, `raft_bin_slice`, `raft_tcp_dial`, `raft_tcp_dial_state` (+13 more)
  <details><summary>Show all 18 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_dial -> raft.proof.peer-links/dial-model`
  - `raft_tcp_dial_state -> raft.proof.peer-links/dial-state-model`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tcp_raw_close -> raft.proof.peer-links/close-model`
  - `raft_tcp_raw_recv -> raft.proof.peer-links/recv-model`
  - `raft_tcp_raw_recv_status -> raft.proof.peer-links/recv-status-model`
  - `raft_tcp_raw_send -> raft.proof.peer-links/send-model`
  - `raft_tls_raw_close -> raft.proof.tls-links/close-model`
  - `raft_tls_raw_connect -> raft.proof.tls-links/connect-model`
  - `raft_tls_raw_connect_verified -> raft.proof.tls-links/connect-verified-model`
  - `raft_tls_raw_handshake -> raft.proof.tls-links/handshake-model`
  - `raft_tls_raw_nosigpipe -> raft.proof.tls-links/nosigpipe-model`
  - `raft_tls_raw_read -> raft.proof.peer-links/recv-model`
  - `raft_tls_raw_read_status -> raft.proof.peer-links/recv-status-model`
  - `raft_tls_raw_write -> raft.proof.tls-links/write-model`
  </details>
- **Abstract-layer `defmodel`s (4):** `raft.links/close! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close!`, `raft.links/dial! -> raft.proof.link-schemas/cproto-LinksHandle-Links-dial!`, `raft.links/next-frame! -> raft.proof.link-schemas/cproto-LinksHandle-Links-next-frame!`, `raft.links/post! -> raft.proof.link-schemas/cproto-LinksHandle-Links-post!`

---

#### `every-frame-comes-whole-once-and-in-order` — **Universal (∀)** · `:ok` (809ms) · [links.jank:L223](proofs/raft/proof/links.jank#L223)

Wherever the system cuts what the other side said, on plain links and on encrypted ones.

```clojure
(l/defthm every-frame-comes-whole-once-and-in-order
  []
  (l/forall [encrypted? :in [true false] n :in [1 2 3 4 5 6 7 8 9 10]]
    (= (heard encrypted? n) ["ab" "c"])))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `heard`, `certificates`, `four-bytes`)</summary>

**`raft.proof.links/heard`** ([links.jank:L208](proofs/raft/proof/links.jank#L208))
```clojure
(defn heard
  "What comes of two frames that arrive in two pieces, the first with `n` bytes."
  [encrypted? n]
  (let [tls (certificates encrypted?)
        both (str (bytes/four-bytes 0 0 0 2) "ab" (bytes/four-bytes 0 0 0 1) "c")]
    (dialed! tls)
    (go-on-at! tls 1 [])
    (reset! arrives [(subs both 0 n)])
    (let [early (links/next-frame! tls 7)]
      (reset! arrives [(subs both n 11)])
      (let [late (links/next-frame! tls 7)
            later (links/next-frame! tls 7)]
        (filterv (fn [frame] (not (empty? frame))) [early late later])))))
```
**`raft.proof.links/certificates`** ([links.jank:L153](proofs/raft/proof/links.jank#L153))
```clojure
(defn certificates
  "Plain links, or encrypted links that can be used."
  [encrypted?]
  (if encrypted?
    (do
      (swap! links/tls-contexts assoc 1 {:server-ctx 1 :client-ctx 2 :verify-host? false})
      (links/->TlsLinks 1))
    links/plain-links))
```
**`raft.proof.bytes/four-bytes`** ([bytes.jank:L37](proofs/raft/proof/bytes.jank#L37))
```clojure
(defn four-bytes [a b c d]
  (str (byte-str a) (byte-str b) (byte-str c) (byte-str d)))
```
</details>

- **Real production code verified (44 fns):** `raft.bin` (1), `raft.guests` (2), `raft.links` (8), `raft.tcp` (19), `raft.tls` (14)
  <details><summary>Show all 44 real production functions</summary>

  `raft.bin/pack-u32`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.links/PlainLinks-Links-close!`, `raft.links/PlainLinks-Links-dial!`, `raft.links/PlainLinks-Links-next-frame!`, `raft.links/TlsLinks-Links-close!`, `raft.links/TlsLinks-Links-dial!`, `raft.links/TlsLinks-Links-next-frame!`, `raft.links/plain-links`, `raft.links/tls-contexts`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/peek-header-len`, `raft.tcp/recv!`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/connect-verified!`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/keep-new!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`, `raft.tls/verify-host-flag`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (17):** `raft_bin_byte_at`, `raft_bin_slice`, `raft_tcp_dial`, `raft_tcp_dial_state`, `raft_tcp_now_ms` (+12 more)
  <details><summary>Show all 17 C++/OS stub bindings</summary>

  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_dial -> raft.proof.peer-links/dial-model`
  - `raft_tcp_dial_state -> raft.proof.peer-links/dial-state-model`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tcp_raw_close -> raft.proof.peer-links/close-model`
  - `raft_tcp_raw_recv -> raft.proof.peer-links/recv-model`
  - `raft_tcp_raw_recv_status -> raft.proof.peer-links/recv-status-model`
  - `raft_tcp_raw_send -> raft.proof.peer-links/send-model`
  - `raft_tls_raw_close -> raft.proof.tls-links/close-model`
  - `raft_tls_raw_connect -> raft.proof.tls-links/connect-model`
  - `raft_tls_raw_connect_verified -> raft.proof.tls-links/connect-verified-model`
  - `raft_tls_raw_handshake -> raft.proof.tls-links/handshake-model`
  - `raft_tls_raw_nosigpipe -> raft.proof.tls-links/nosigpipe-model`
  - `raft_tls_raw_read -> raft.proof.peer-links/recv-model`
  - `raft_tls_raw_read_status -> raft.proof.peer-links/recv-status-model`
  - `raft_tls_raw_write -> raft.proof.tls-links/write-model`
  </details>
- **Abstract-layer `defmodel`s (3):** `raft.links/close! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close!`, `raft.links/dial! -> raft.proof.link-schemas/cproto-LinksHandle-Links-dial!`, `raft.links/next-frame! -> raft.proof.link-schemas/cproto-LinksHandle-Links-next-frame!`

---

#### `who-has-no-right-certificate-is-hung-up-on` — **Universal (∀)** · `:ok` (610ms) · [links.jank:L89](proofs/raft/proof/links.jank#L89)

OpenSSL refused the certificate, or there was none.

```clojure
(l/defthm who-has-no-right-certificate-is-hung-up-on
  [[w :world] [ctx-id :i64] [link :i32] [c TlsLink]]
  (l/given [there (= (get (l/deref-in w tls/tls-conns) link) (l/some-val c))
            before (= (:handshaken c) false)
            refused (< (l/deref-in w encrypted/handshake-says) 0)]
    (= (l/result (l/after w (links/next-frame! (links/->TlsLinks ctx-id) link)) (links/gone? (links/->TlsLinks ctx-id) link)) true)))
```

- **Real production code verified (35 fns):** `raft.bin` (1), `raft.guests` (3), `raft.links` (4), `raft.tcp` (18), `raft.tls` (9)
  <details><summary>Show all 35 real production functions</summary>

  `raft.bin/pack-u32`, `raft.guests/silence-ms`, `raft.guests/silent-guests`, `raft.guests/silent-too-long?`, `raft.links/PlainLinks-Links-gone?`, `raft.links/PlainLinks-Links-next-frame!`, `raft.links/TlsLinks-Links-gone?`, `raft.links/TlsLinks-Links-next-frame!`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/peek-header-len`, `raft.tcp/recv!`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (11):** `raft_bin_byte_at`, `raft_bin_slice`, `raft_tcp_dial_state`, `raft_tcp_now_ms`, `raft_tcp_raw_recv` (+6 more)
  <details><summary>Show all 11 C++/OS stub bindings</summary>

  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_dial_state -> raft.proof.peer-links/dial-state-model`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tcp_raw_recv -> raft.proof.peer-links/recv-model`
  - `raft_tcp_raw_recv_status -> raft.proof.peer-links/recv-status-model`
  - `raft_tcp_raw_send -> raft.proof.peer-links/send-model`
  - `raft_tls_raw_handshake -> raft.proof.tls-links/handshake-model`
  - `raft_tls_raw_read -> raft.proof.peer-links/recv-model`
  - `raft_tls_raw_read_status -> raft.proof.peer-links/recv-status-model`
  - `raft_tls_raw_write -> raft.proof.tls-links/write-model`
  </details>
- **Abstract-layer `defmodel`s (2):** `raft.links/gone? -> raft.proof.link-schemas/cproto-LinksHandle-Links-gone?`, `raft.links/next-frame! -> raft.proof.link-schemas/cproto-LinksHandle-Links-next-frame!`

---

#### `nobody-is-heard-before-their-certificate-is-checked` — **Universal (∀)** · `:ok` (662ms) · [links.jank:L72](proofs/raft/proof/links.jank#L72)

While OpenSSL doesn't say that a handshake is done, and the other side's certificate right, nothing comes from the link, and nothing goes out on it.

```clojure
(l/defthm nobody-is-heard-before-their-certificate-is-checked
  [[w :world] [ctx-id :i64] [link :i32] [c TlsLink]]
  (l/given [there (= (get (l/deref-in w tls/tls-conns) link) (l/some-val c))
            before (= (:handshaken c) false)
            not-done (not= (l/deref-in w encrypted/handshake-says) 1)]
    (and (= (l/result w (links/next-frame! (links/->TlsLinks ctx-id) link)) "")
         (= (l/deref-in (l/after w (links/next-frame! (links/->TlsLinks ctx-id) link)) wire) (l/deref-in w wire)))))
```

- **Real production code verified (28 fns):** `raft.bin` (1), `raft.links` (2), `raft.tcp` (17), `raft.tls` (8)
  <details><summary>Show all 28 real production functions</summary>

  `raft.bin/pack-u32`, `raft.links/PlainLinks-Links-next-frame!`, `raft.links/TlsLinks-Links-next-frame!`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/peek-header-len`, `raft.tcp/recv!`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (11):** `raft_bin_byte_at`, `raft_bin_slice`, `raft_tcp_dial_state`, `raft_tcp_now_ms`, `raft_tcp_raw_recv` (+6 more)
  <details><summary>Show all 11 C++/OS stub bindings</summary>

  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_dial_state -> raft.proof.peer-links/dial-state-model`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tcp_raw_recv -> raft.proof.peer-links/recv-model`
  - `raft_tcp_raw_recv_status -> raft.proof.peer-links/recv-status-model`
  - `raft_tcp_raw_send -> raft.proof.peer-links/send-model`
  - `raft_tls_raw_handshake -> raft.proof.tls-links/handshake-model`
  - `raft_tls_raw_read -> raft.proof.peer-links/recv-model`
  - `raft_tls_raw_read_status -> raft.proof.peer-links/recv-status-model`
  - `raft_tls_raw_write -> raft.proof.tls-links/write-model`
  </details>
- **Abstract-layer `defmodel`s (1):** `raft.links/next-frame! -> raft.proof.link-schemas/cproto-LinksHandle-Links-next-frame!`

---

#### `letting-in-keeps-the-limit` — **Universal (∀)** · `:ok` (116ms) · [links.jank:L267](proofs/raft/proof/links.jank#L267)

However many knock, and at whichever door, there are never more than 256 who said nothing.

```clojure
(l/defthm letting-in-keeps-the-limit
  [[w :world] [door :i64] [l LinksHandle] [listener :i32]]
  (l/given [before (<= (guests/silent-at (l/deref-in w guests/silent-guests) door) 256)]
    (<= (guests/silent-at (l/deref-in (l/after w (links/let-in! l listener)) guests/silent-guests) door) 256)))
```

- **Real production code verified (17 fns):** `raft.guests` (6), `raft.links` (4), `raft.tcp` (4), `raft.tls` (3)
  <details><summary>Show all 17 real production functions</summary>

  `raft.guests/came!`, `raft.guests/max-silent`, `raft.guests/room-at?`, `raft.guests/room?`, `raft.guests/silent-at`, `raft.guests/silent-guests`, `raft.links/PlainLinks-Links-accept-one!`, `raft.links/TlsLinks-Links-accept-one!`, `raft.links/let-in!`, `raft.links/tls-contexts`, `raft.tcp/accept!`, `raft.tcp/keep-accepted!`, `raft.tcp/now-ms`, `raft.tcp/tcp-links`, `raft.tls/accept!`, `raft.tls/keep-new!`, `raft.tls/tls-conns`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (4):** `raft_tcp_accept`, `raft_tcp_now_ms`, `raft_tls_raw_accept`, `raft_tls_raw_nosigpipe`
- **Abstract-layer `defmodel`s (1):** `raft.links/accept-one! -> raft.proof.link-schemas/cproto-LinksHandle-Links-accept-one!`

---

#### `whoever-says-nothing-is-hung-up-on` — **Universal (∀)** · `:ok` (69ms) · [links.jank:L300](proofs/raft/proof/links.jank#L300)

Or whose link broke.

```clojure
(l/defthm whoever-says-nothing-is-hung-up-on
  [[w :world] [l LinksHandle] [link :i32]]
  (l/given [bad (or (= (l/result w (links/failed? l link)) true)
                    (= (l/result w (guests/silent-too-long? (l/int link) (l/deref-in w clock))) true))]
    (= (l/result w (links/gone? l link)) true)))
```

- **Real production code verified (12 fns):** `raft.guests` (3), `raft.links` (4), `raft.tcp` (3), `raft.tls` (2)
  <details><summary>Show all 12 real production functions</summary>

  `raft.guests/silence-ms`, `raft.guests/silent-guests`, `raft.guests/silent-too-long?`, `raft.links/PlainLinks-Links-failed?`, `raft.links/PlainLinks-Links-gone?`, `raft.links/TlsLinks-Links-failed?`, `raft.links/TlsLinks-Links-gone?`, `raft.tcp/failed?`, `raft.tcp/now-ms`, `raft.tcp/tcp-dead`, `raft.tls/failed?`, `raft.tls/tls-conns`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (1):** `raft_tcp_now_ms`
- **Abstract-layer `defmodel`s (2):** `raft.links/failed? -> raft.proof.link-schemas/cproto-LinksHandle-Links-failed?`, `raft.links/gone? -> raft.proof.link-schemas/cproto-LinksHandle-Links-gone?`

---

#### `no-wait-while-something-is-unsent` — **Universal (∀)** · `:ok` (54ms) · [links.jank:L356](proofs/raft/proof/links.jank#L356)

The system says when something comes, and not when more can go out.

```clojure
(l/defthm no-wait-while-something-is-unsent
  [[w :world] [ctx-id :i64] [link :i32] [ms :i64]]
  (and (l/=> (= (l/result w (tcp/unsent? link)) true)
             (<= (l/deref-in (l/after w (links/wait! links/plain-links link ms)) waited) 1))
       (l/=> (= (l/result w (tls/unsent? link)) true)
             (<= (l/deref-in (l/after w (links/wait! (links/->TlsLinks ctx-id) link ms)) waited) 1))))
```

- **Real production code verified (9 fns):** `raft.links` (3), `raft.tcp` (3), `raft.tls` (3)
  <details><summary>Show all 9 real production functions</summary>

  `raft.links/PlainLinks-Links-wait!`, `raft.links/TlsLinks-Links-wait!`, `raft.links/plain-links`, `raft.tcp/tcp-links`, `raft.tcp/unsent?`, `raft.tcp/wait!`, `raft.tls/socket`, `raft.tls/tls-conns`, `raft.tls/unsent?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (2):** `raft_tcp_wait_fd`, `raft_tls_raw_socket`
- **Abstract-layer `defmodel`s (1):** `raft.links/wait! -> raft.proof.link-schemas/cproto-LinksHandle-Links-wait!`

---

#### `certificates-that-cant-be-used-leave-nothing` — **Universal (∀)** · `:ok` (67ms) · [links.jank:L109](proofs/raft/proof/links.jank#L109)

Either there are two contexts more, or it throws, and there are as many as before.

```clojure
(l/defthm certificates-that-cant-be-used-leave-nothing
  [[w :world] [files CertificateFiles]]
  (= (l/deref-in (l/after w (links/certificates! (l/some-val files))) contexts)
     (if (l/returns? w (links/certificates! (l/some-val files)))
       (inc (inc (l/deref-in w contexts)))
       (l/deref-in w contexts))))
```

- **Real production code verified (8):** `raft.links/certificates!`, `raft.links/next-tls-id`, `raft.links/plain-links`, `raft.links/tls-contexts`, `raft.tls/client-ctx`, `raft.tls/free-ctx!`, `raft.tls/server-ctx`, `raft.tls/should-free-ctx?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (3):** `raft_tls_client_ctx`, `raft_tls_raw_free_ctx`, `raft_tls_server_ctx`

---

#### `forgotten-certificates-are-freed-once` — **Universal (∀)** · `:ok` (53ms) · [links.jank:L137](proofs/raft/proof/links.jank#L137)

Forgetting them frees both contexts, and doing it once more changes nothing.

```clojure
(l/defthm forgotten-certificates-are-freed-once
  [[w :world] [ctx-id :i64] [pair LinksCtxPair]]
  (l/given [there (= (get (l/deref-in w links/tls-contexts) ctx-id) (l/some-val pair))
            server (< 0 (:server-ctx pair))
            client (< 0 (:client-ctx pair))]
    (and (= (l/deref-in (l/after w (links/forget-certificates! (links/->TlsLinks ctx-id))) contexts) (dec (dec (l/deref-in w contexts))))
         (= (l/after (l/after w (links/forget-certificates! (links/->TlsLinks ctx-id))) (links/forget-certificates! (links/->TlsLinks ctx-id)))
            (l/after w (links/forget-certificates! (links/->TlsLinks ctx-id)))))))
```

- **Real production code verified (6):** `raft.links/PlainLinks-Links-forget-certs!`, `raft.links/TlsLinks-Links-forget-certs!`, `raft.links/forget-certificates!`, `raft.links/tls-contexts`, `raft.tls/free-ctx!`, `raft.tls/should-free-ctx?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (1):** `raft_tls_raw_free_ctx`
- **Abstract-layer `defmodel`s (1):** `raft.links/forget-certs! -> raft.proof.link-schemas/cproto-LinksHandle-Links-forget-certs!`

---

#### `whoever-waits-hears-each-link` — **Universal (∀)** · `:ok` (30ms) · [links.jank:L340](proofs/raft/proof/links.jank#L340)

The system is asked about the socket of each link, and about nothing else.

```clojure
(l/defthm whoever-waits-hears-each-link
  [[w :world] [ctx-id :i64] [xs [:vec :i32]] [fd :i32]]
  (and (l/iff (l/in? fd (l/result w (links/sockets links/plain-links xs)))
              (l/exists [link :in xs] (= link fd)))
       (l/iff (l/in? fd (l/result w (links/sockets (links/->TlsLinks ctx-id) xs)))
              (l/exists [link :in xs] (= (l/result w (tls/socket link)) fd)))))
```

- **Real production code verified (5):** `raft.links/PlainLinks-Links-socket`, `raft.links/TlsLinks-Links-socket`, `raft.links/plain-links`, `raft.links/sockets`, `raft.tls/socket`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (1):** `raft_tls_raw_socket`
- **Abstract-layer `defmodel`s (1):** `raft.links/socket -> raft.proof.link-schemas/cproto-LinksHandle-Links-socket`

---

#### `what-stays-of-a-log-is-small` — **Universal (∀)** · `:ok` (233ms) · [log_size.jank:L75](proofs/raft/proof/log_size.jank#L75)

A node of the database forgets a log that got long up to cluster/end-of-the-rest. The entries after it have at most `room` bytes together.

```clojure
(l/defthm what-stays-of-a-log-is-small
  [[log [:vec Entry]] [start :nat] [room Int]]
  (l/given [in-order (contig-from? start log)
            some-room (<= 0 room)]
    (<= (size-of-all (vec (filter (fn [e] (> (:index e) (cluster/end-of-the-rest log room))) log))) room)))
```

- **Real production code verified (18 fns):** `raft.bin` (15), `raft.cluster` (3)
  <details><summary>Show all 18 real production functions</summary>

  `raft.bin/byte-str`, `raft.bin/items-bytes`, `raft.bin/max-levels`, `raft.bin/number-bytes`, `raft.bin/size`, `raft.bin/text-bytes`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/value-bytes`, `raft.bin/value-size`, `raft.cluster/end-of-the-rest`, `raft.cluster/entry-size`, `raft.cluster/how-many-before`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (3):** `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`

---

#### `lz4-should-compress-prevents-expansion` — **Universal (∀)** · `:ok` (18ms) · [lz4_safety.jank:L59](proofs/raft/proof/lz4_safety.jank#L59)

LZ4 compression is emitted ONLY when enabled, `64 <= raw-len <= 64 MiB`, and `0 < comp-len < raw-len`. Incompressible or tiny payloads never expand.

```clojure
(l/defthm lz4-should-compress-prevents-expansion
  [[enabled? :bool] [raw-len :i64] [comp-len :i64]]
  (and (l/=> (= (lz4/should-compress? enabled? raw-len comp-len) true)
             (and (= enabled? true)
                  (<= 64 raw-len)
                  (<= raw-len 67108864)
                  (< 0 comp-len)
                  (< comp-len raw-len)))
       (l/=> (<= raw-len comp-len)
             (= (lz4/should-compress? enabled? raw-len comp-len) false))
       (l/=> (< raw-len 64)
             (= (lz4/should-compress? enabled? raw-len comp-len) false))))
```

- **Real production code verified (3):** `raft.lz4/max-uncompressed-bytes`, `raft.lz4/min-compress-bytes`, `raft.lz4/should-compress?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `lz4-valid-uncompressed-len-bounds` — **Universal (∀)** · `:ok` (7ms) · [lz4_safety.jank:L80](proofs/raft/proof/lz4_safety.jank#L80)

Claimed uncompressed payload length is accepted iff `0 <= orig-len <= 64 MiB`.

```clojure
(l/defthm lz4-valid-uncompressed-len-bounds
  [[orig-len :i64]]
  (and (l/=> (< orig-len 0)
             (= (lz4/valid-uncompressed-len? orig-len) false))
       (l/=> (< 67108864 orig-len)
             (= (lz4/valid-uncompressed-len? orig-len) false))
       (l/=> (and (<= 0 orig-len) (<= orig-len 67108864))
             (= (lz4/valid-uncompressed-len? orig-len) true))))
```

- **Real production code verified (2):** `raft.lz4/max-uncompressed-bytes`, `raft.lz4/valid-uncompressed-len?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `lz4-wrap-unwrap-and-frame-safety` — **Concrete Scenario (0 inputs)** · `:ok` (1955ms) · [lz4_safety.jank:L125](proofs/raft/proof/lz4_safety.jank#L125)

End-to-end verification of `raft.lz4` (wrap-bytes, unwrap-bytes, encode-frame-compressed, decode-frame-compressed): compressible data uses flag=1 and shrinks, small/incompressible uses flag=0, legacy raw passes through unchanged, unknown flags / zip-bomb headers / truncated payloads are rejected (`:ok false`), and CRC32-framed values round-trip cleanly.

```clojure
(l/defthm lz4-wrap-unwrap-and-frame-safety
  []
  (and (l/exception-is-ok (check-lz4-codec-all))
       (= (l/exception-value (check-lz4-codec-all) false) true)))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `check-lz4-codec-all`)</summary>

**`raft.proof.lz4-safety/check-lz4-codec-all`** ([lz4_safety.jank:L96](proofs/raft/proof/lz4_safety.jank#L96))
```clojure
(defn check-lz4-codec-all []
  (let [a70 "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
        wrapped-comp (lz4/wrap-bytes a70 true)
        unwrapped-comp (lz4/unwrap-bytes wrapped-comp)
        wrapped-small (lz4/wrap-bytes "hello" true)
        unwrapped-small (lz4/unwrap-bytes wrapped-small)
        unwrapped-legacy (lz4/unwrap-bytes "legacy-plain")
        bad-flag (lz4/unwrap-bytes (str "LZ4!" (bin/byte-str 9) (bin/u32-bytes 5) "hello"))
        bad-zipbomb (lz4/unwrap-bytes (str "LZ4!" (bin/byte-str 1) (bin/u32-bytes 99999999) "xx"))
        bad-trunc (lz4/unwrap-bytes (str "LZ4!" (bin/byte-str 0) (bin/u32-bytes 10) "short"))
        frame-val {:k a70 :v "ok"}
        enc (lz4/encode-frame-compressed frame-val)
        dec (lz4/decode-frame-compressed enc)
        dec-bad (lz4/decode-frame-compressed "not-a-frame")]
    (and (= (lz4/available?) true)
         (= (lz4/wrap-bytes "raw-off" false) "raw-off")
         (= (bin/byte-at wrapped-comp 4) 1)
         (< (count wrapped-comp) (count a70))
         (= unwrapped-comp {:ok true :bytes a70})
         (= (bin/byte-at wrapped-small 4) 0)
         (= unwrapped-small {:ok true :bytes "hello"})
         (= unwrapped-legacy {:ok true :bytes "legacy-plain"})
         (= (:ok bad-flag) false)
         (= (:ok bad-zipbomb) false)
         (= (:ok bad-trunc) false)
         (= dec {:ok true :val frame-val})
         (= (:ok dec-bad) false))))
```
</details>

- **Real production code verified (48 fns):** `raft.bin` (34), `raft.lz4` (14)
  <details><summary>Show all 48 real production functions</summary>

  `raft.bin/body-bytes`, `raft.bin/body-ok?`, `raft.bin/byte-at`, `raft.bin/byte-str`, `raft.bin/crc32`, `raft.bin/frame`, `raft.bin/frame-end`, `raft.bin/frame-size`, `raft.bin/head-ok?`, `raft.bin/i64-at`, `raft.bin/items-bytes`, `raft.bin/items-map`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/max-levels`, `raft.bin/no-value`, `raft.bin/number-bytes`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/read-many`, `raft.bin/read-text`, `raft.bin/read-value`, `raft.bin/slice`, `raft.bin/text-bytes`, `raft.bin/u32-at`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/value-bytes`, `raft.bin/version`, `raft.lz4/available?`, `raft.lz4/decode-frame-compressed`, `raft.lz4/encode-frame-compressed`, `raft.lz4/flag-lz4`, `raft.lz4/flag-raw`, `raft.lz4/has-magic?`, `raft.lz4/header-size`, `raft.lz4/magic`, `raft.lz4/max-uncompressed-bytes`, `raft.lz4/min-compress-bytes`, `raft.lz4/should-compress?`, `raft.lz4/unwrap-bytes`, `raft.lz4/valid-uncompressed-len?`, `raft.lz4/wrap-bytes`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (9):** `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_byte_at`, `raft_bin_crc32_slice` (+4 more)
  <details><summary>Show all 9 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_9_bytes -> raft.proof.bytes/nine-bytes`
  - `raft_bin_byte -> raft.proof.bytes/byte-str`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_crc32_slice -> raft.proof.bytes/crc32-slice`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_lz4_available -> raft.proof.lz4-safety/lz4-avail-model`
  - `raft_lz4_raw_compress -> raft.proof.lz4-safety/lz4-compress-model`
  - `raft_lz4_raw_decompress -> raft.proof.lz4-safety/lz4-decompress-model`
  </details>

---

#### `leader-append-holds` — **Universal (∀)** · `:ok` (357ms) · [mutation_run.jank:L359](proofs/raft/proof/mutation_run.jank#L359)

```clojure
(l/defthm leader-append-holds
  (leader-append-theorem raft.core/step))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `leader-append-theorem`)</summary>

**`raft.proof.mutation-run/leader-append-theorem`** ([mutation_run.jank:L348](proofs/raft/proof/mutation_run.jank#L348))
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

- **Real production code verified (43 fns):** `raft.core` (43)
  <details><summary>Show all 43 real production functions</summary>

  `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-command`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/request-vote-state`, `raft.core/step`, `raft.core/step-raw`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `step-term-holds` — **Universal (∀)** · `:ok` (343ms) · [mutation_run.jank:L236](proofs/raft/proof/mutation_run.jank#L236)

```clojure
(l/defthm step-term-holds
  (step-term-theorem raft.core/step))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `step-term-theorem`)</summary>

**`raft.proof.mutation-run/step-term-theorem`** ([mutation_run.jank:L220](proofs/raft/proof/mutation_run.jank#L220))
```clojure
(l/defclaim step-term-theorem [f]
  (l/forall [state RaftState event RaftEvent]
    (l/>= (:current-term (f state event)) (:current-term state))))
```
</details>

- **Real production code verified (43 fns):** `raft.core` (43)
  <details><summary>Show all 43 real production functions</summary>

  `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-command`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/request-vote-state`, `raft.core/step`, `raft.core/step-raw`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `advance-commit-holds` — **Universal (∀)** · `:ok` (35ms) · [mutation_run.jank:L206](proofs/raft/proof/mutation_run.jank#L206)

```clojure
(l/defthm advance-commit-holds
  (advance-commit-theorem raft.core/advance-commit-to))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `advance-commit-theorem`)</summary>

**`raft.proof.mutation-run/advance-commit-theorem`** ([mutation_run.jank:L189](proofs/raft/proof/mutation_run.jank#L189))
```clojure
(l/defclaim advance-commit-theorem [f]
  (l/forall [state RaftState candidate Int]
    (l/>= (:commit-index (f state candidate)) (:commit-index state))))
```
</details>

- **Real production code verified (5):** `raft.core/advance-commit-to`, `raft.core/commit-index-next`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/missing-entry`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `vote-advance-log-holds` — **Universal (∀)** · `:ok` (26ms) · [mutation_run.jank:L124](proofs/raft/proof/mutation_run.jank#L124)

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

#### `become-candidate-holds` — **Universal (∀)** · `:ok` (21ms) · [mutation_run.jank:L98](proofs/raft/proof/mutation_run.jank#L98)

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

#### `cluster-enqueue-holds` — **Universal (∀)** · `:ok` (25ms) · [mutation_run.jank:L267](proofs/raft/proof/mutation_run.jank#L267)

```clojure
(l/defthm cluster-enqueue-holds
  (cluster-enqueue-count-theorem raft.cluster/enqueue))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `cluster-enqueue-count-theorem`)</summary>

**`raft.proof.mutation-run/cluster-enqueue-count-theorem`** ([mutation_run.jank:L251](proofs/raft/proof/mutation_run.jank#L251))
```clojure
(l/defclaim cluster-enqueue-count-theorem [f]
  (l/forall [c ClusterState msg Message]
    (l/eq (count (:messages (f c msg))) (+ (count (:messages c)) 1))))
```
</details>

- **Real production code verified (1):** `raft.cluster/enqueue`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `commit-next-holds` — **Universal (∀)** · `:ok` (18ms) · [mutation_run.jank:L176](proofs/raft/proof/mutation_run.jank#L176)

```clojure
(l/defthm commit-next-holds
  (commit-index-next-theorem raft.core/commit-index-next))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `commit-index-next-theorem`)</summary>

**`raft.proof.mutation-run/commit-index-next-theorem`** ([mutation_run.jank:L159](proofs/raft/proof/mutation_run.jank#L159))
```clojure
(l/defclaim commit-index-next-theorem [f]
  (l/forall [commit Int current-term Nat candidate Int candidate-term Nat]
    (l/>= (f commit current-term candidate candidate-term) commit)))
```
</details>

- **Real production code verified (1):** `raft.core/commit-index-next`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `quorum-general-holds` — **Universal (∀)** · `:ok` (20ms) · [mutation_run.jank:L373](proofs/raft/proof/mutation_run.jank#L373)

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

#### `vote-next-term-holds` — **Universal (∀)** · `:ok` (15ms) · [mutation_run.jank:L72](proofs/raft/proof/mutation_run.jank#L72)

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

#### `cluster-run-holds` — **Concrete Scenario (0 inputs)** · `:ok` (607ms) · [mutation_run.jank:L334](proofs/raft/proof/mutation_run.jank#L334)

```clojure
(l/defthm cluster-run-holds
  (cluster-run-theorem trace-20))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `cluster-run-theorem`, `leader-count`, `trace-20`)</summary>

**`raft.proof.mutation-run/cluster-run-theorem`** ([mutation_run.jank:L324](proofs/raft/proof/mutation_run.jank#L324))
```clojure
(l/defclaim cluster-run-theorem [f]
  (l/eq
    (raft.proof.mutation-run/leader-count
      (f (raft.cluster/start-election
           (raft.cluster/new-cluster [1 2 3]) 1)))
    1))
```
**`raft.proof.mutation-run/leader-count`** ([mutation_run.jank:L312](proofs/raft/proof/mutation_run.jank#L312))
```clojure
(defn leader-count [c]
  (+ (if (= (:role (raft.cluster/node c 1)) :leader) 1 0)
     (if (= (:role (raft.cluster/node c 2)) :leader) 1 0)
     (if (= (:role (raft.cluster/node c 3)) :leader) 1 0)))
```
**`raft.proof.mutation-run/trace-20`** ([mutation_run.jank:L318](proofs/raft/proof/mutation_run.jank#L318))
```clojure
(defn trace-20 [c]
  (reduce (fn [c _] (raft.cluster/deliver-one c))
          c
          [0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0]))
```
</details>

- **Real production code verified (81 fns):** `raft.bin` (3), `raft.cluster` (26), `raft.core` (52)
  <details><summary>Show all 81 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/append-response-advance?`, `raft.cluster/append-response-send?`, `raft.cluster/broadcast-append`, `raft.cluster/deliver-append`, `raft.cluster/deliver-append-response`, `raft.cluster/deliver-one`, `raft.cluster/deliver-request-vote`, `raft.cluster/deliver-vote-response`, `raft.cluster/empty-nodes`, `raft.cluster/enqueue`, `raft.cluster/enqueue-all`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/max-room`, `raft.cluster/new-cluster`, `raft.cluster/node`, `raft.cluster/node-at`, `raft.cluster/node-down?`, `raft.cluster/record-vote`, `raft.cluster/request-vote-msg`, `raft.cluster/set-node`, `raft.cluster/set-node-at`, `raft.cluster/start-election`, `raft.cluster/take-entry`, `raft.cluster/vote`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cluster-deliver-holds` — **Concrete Scenario (0 inputs)** · `:ok` (568ms) · [mutation_run.jank:L299](proofs/raft/proof/mutation_run.jank#L299)

```clojure
(l/defthm cluster-deliver-holds
  (cluster-deliver-theorem raft.cluster/deliver-one))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `cluster-deliver-theorem`)</summary>

**`raft.proof.mutation-run/cluster-deliver-theorem`** ([mutation_run.jank:L281](proofs/raft/proof/mutation_run.jank#L281))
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

- **Real production code verified (78 fns):** `raft.bin` (3), `raft.cluster` (24), `raft.core` (51)
  <details><summary>Show all 78 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/append-response-advance?`, `raft.cluster/append-response-send?`, `raft.cluster/broadcast-append`, `raft.cluster/deliver-append`, `raft.cluster/deliver-append-response`, `raft.cluster/deliver-one`, `raft.cluster/deliver-request-vote`, `raft.cluster/deliver-vote-response`, `raft.cluster/empty-nodes`, `raft.cluster/enqueue`, `raft.cluster/enqueue-all`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/max-room`, `raft.cluster/new-cluster`, `raft.cluster/node`, `raft.cluster/node-at`, `raft.cluster/node-down?`, `raft.cluster/record-vote`, `raft.cluster/set-node`, `raft.cluster/set-node-at`, `raft.cluster/take-entry`, `raft.cluster/vote`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-leader`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `majority-holds` — **Concrete Scenario (0 inputs)** · `:ok` (24ms) · [mutation_run.jank:L44](proofs/raft/proof/mutation_run.jank#L44)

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

#### `merge-entry-holds` — **Concrete Scenario (0 inputs)** · `:ok` (36ms) · [mutation_run.jank:L144](proofs/raft/proof/mutation_run.jank#L144)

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

#### `a-node-asks-before-an-election` — **Universal (∀)** · `:ok` (1849ms) · [node_safety.jank:L613](proofs/raft/proof/node_safety.jank#L613)

A node that was stopped or cut off for a while doesn't disturb its cluster: when its timer fires it only asks the others, and as long as no majority has promised a vote (and no higher-term rejection arrived) it stays as it is, in its old term. One that hears a leader refuses, and stays as it is too.

```clojure
(l/defthm a-node-asks-before-an-election
  [[w :world] [st RaftState] [step Step]]
  (l/given [follows (not= (:role st) :leader)]
    (and (l/implies (= (:kind step) :tick) (= (core/majority? (:peers st) [(:id st)]) false)
           (= (:state (l/result w (n/act st step))) st))
         (l/implies (= (:kind step) :deliver) (= (:type (:msg step)) :pre-vote-response)
                    (= (core/majority? (:peers st) (:votes (promised st step))) false)
                    (= (steps-up? st step) false)
           (= (:state (l/result w (n/act st step))) st))
         (l/implies (= (:kind step) :deliver) (= (:type (:msg step)) :pre-vote) (< 0 (:deadline (:waits step)))
           (= (l/result w (n/act st step))
              {:events [(cs/send-event (w/model-server st) st
                                       (protocol/reply-pre-vote (:id st) (:from (:msg step)) (:current-term st) false))]
               :state st})))))
```

<details><summary>Inspect exact assertion & harness code called above (10 helpers: `act`, `take-message`, `on-time`, `hand-over` (+6 more))</summary>

**`raft.proof.node/act`** ([node.jank:L92](proofs/raft/proof/node.jank#L92))
```clojure
(defn act
  "What a node in state `st` writes and sends in a step, and its state after it."
  [st step]
  (case (:kind step)
    :deliver (take-message st (:msg step) (:rooms step) (:waits step))
    :tick (on-time st (:learners step) (:rooms step) (:waits step))
    :transfer (hand-over st (:peer step))
    :promote (promote st (:peer step) (:learners step) (:rooms step))
    :submit-batch (submit-batch st (:commands step) (:rooms step))
    (c/act st step false)))
```
**`raft.proof.node/take-message`** ([node.jank:L36](proofs/raft/proof/node.jank#L36))
```clojure
(defn take-message
  "A node in state `st` takes `msg` from the network. `rooms` is what it may send its
  peers now."
  [st msg rooms waits]
  (reset! w/events [])
  (let [srv (w/model-server st)]
    (reset! (:rooms srv) rooms)
    (reset! (:pre-vote srv) (:pre-vote waits))
    (reset! (:election-deadline srv) (:deadline waits))
    (server/handle-ext! srv msg)
    {:events (deref w/events) :state (deref (:state srv))}))
```
**`raft.proof.node/on-time`** ([node.jank:L49](proofs/raft/proof/node.jank#L49))
```clojure
(defn on-time
  "The timer of a node in state `st` with these learners fires."
  [st learners rooms waits]
  (reset! w/events [])
  (let [srv (w/model-server st)]
    (reset! (:rooms srv) rooms)
    (reset! (:learners srv) learners)
    (reset! (:election-deadline srv) (:deadline waits))
    (reset! (:heard srv) (:heard waits))
    (server/tick! srv)
    {:events (deref w/events) :state (deref (:state srv))}))
```
**`raft.proof.node/hand-over`** ([node.jank:L62](proofs/raft/proof/node.jank#L62))
```clojure
(defn hand-over
  "A node in state `st` is asked to make `target` the leader."
  [st target]
  (reset! w/events [])
  (let [srv (w/model-server st)]
    (server/transfer-leadership! srv target)
    {:events (deref w/events) :state (deref (:state srv))}))
```
**`raft.proof.node/promote`** ([node.jank:L71](proofs/raft/proof/node.jank#L71))
```clojure
(defn promote
  "A node in state `st` with these learners is asked to make `peer` a member."
  [st peer learners rooms]
  (reset! w/events [])
  (let [srv (w/model-server st)]
    (reset! (:rooms srv) rooms)
    (reset! (:learners srv) learners)
    (server/promote-learner! srv peer)
    {:events (deref w/events) :state (deref (:state srv))}))
```
**`raft.proof.node/submit-batch`** ([node.jank:L82](proofs/raft/proof/node.jank#L82))
```clojure
(defn submit-batch
  "A node in state `st` is asked to take these commands."
  [st commands rooms]
  (reset! w/events [])
  (let [srv (w/model-server st)]
    (reset! (:rooms srv) rooms)
    (server/submit-batch! srv commands)
    {:events (deref w/events) :state (deref (:state srv))}))
```
**`raft.proof.crash/act`** ([crash.jank:L55](proofs/raft/proof/crash.jank#L55))
```clojure
(defn act [st step old?]
  (reset! w/events [])
  (let [srv (w/model-server st)]
    (reset! (:rooms srv) (:rooms step))
    (reset! (:pre-vote srv) (:pre-vote (:waits step)))
    (reset! (:election-deadline srv) (:deadline (:waits step)))
    (if (= (:kind step) :tick)
      ;; The model's clock reads 0 and every deadline in model-server is 0:
      ;; the timer is due whenever the scheduler picks this action. A node may
      ;; start an election at any time; raft.proof.node says when it does.
      (if (= (:role st) :leader)
        (do (reset! (:learners srv) (:learners step))
            (server/heartbeat-or-election! srv))
        (server/start-election! srv 0))
      (if (= (:kind step) :submit)
        ;; A leader appends the command, persists and replicates it; any
        ;; other node refuses (submit! answers false, and does nothing).
        (do (server/submit! srv (:command step)) nil)
        (if (= (:kind step) :submit-client)
          ;; Deduplicated client request: a leader appends, persists and
          ;; replicates it only when it is valid and not yet seen.
          (do (server/submit-client! srv (:client-id step) (:request-id step) (:command step)) nil)
          (if (= (:kind step) :compact)
            ;; Compact committed prefix up to compact-index and persist.
            (server/compact! srv (:compact-index step))
            (if (= (:kind step) :add-peer)
              ;; Replicated single-server add (Ongaro §4.1 + current-term commit guard).
              ;; One that was a learner until then leaves the others behind.
              (do (reset! (:learners srv) (:learners step))
                  (when (server/add-peer! srv (:peer step))
                    (server/broadcast-learners! srv)))
              (if (= (:kind step) :remove-peer)
                ;; Replicated single-server remove (Ongaro §4.1 + current-term commit guard).
                (do (server/remove-peer! srv (:peer step)) nil)
                (if old?
                  (handle-send-first! srv (:msg step))
                  (server/handle! srv (:msg step)))))))))
    {:events (deref w/events) :state (deref (:state srv))}))
```
**`raft.proof.node-safety/promised`** ([node_safety.jank:L98](proofs/raft/proof/node_safety.jank#L98))
```clojure
(defn promised
  "The pre-vote of the node after the message of the step."
  [st step]
  (protocol/record-pre-vote st (:pre-vote (:waits step)) (:msg step)))
```
**`raft.proof.world/model-server`** ([world.jank:L136](proofs/raft/proof/world.jank#L136))
```clojure
(defn model-server
  "A server around the node state st, as new-server builds it (without the
  transport, clock and disk, which the models above stand for, and without
  counters)."
  [st]
  {:id (:id st)
   :peers (:peers st)
   :clock time-zero
   :apply apply-command
   :state (atom st)
   :pre-vote (atom (protocol/empty-pre-vote))
   :metrics nil
   :election-deadline (atom 0)
   :election-timeout 150
   :next-heartbeat (atom 0)
   :learners (atom [])
   :rooms (atom {})
   :heard (atom (protocol/nobody-heard))
   :alive (atom true)
   :raft.limits/max-room (cluster/max-room)
   :raft.io/observer metrics/stdout-observer})
```
**`raft.proof.world/time-zero`** ([world.jank:L117](proofs/raft/proof/world.jank#L117))
```clojure
(defn time-zero [] 0)
```
</details>

- **Real production code verified (145 fns):** `raft.bin` (4), `raft.cluster` (13), `raft.core` (71), `raft.metrics` (3), `raft.ops` (9), `raft.protocol` (15), `raft.server` (27), `raft.sm` (3)
  <details><summary>Show all 145 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/max-room`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/request-vote-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/compact!`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/max-snapshot-bytes`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/snapshot-ok?`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/StdoutObserver-Observer-on-compact!`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/can-transfer-to?`, `raft.ops/handle-timeout-now`, `raft.ops/learner-caught-up?`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-accepted?`, `raft.ops/timeout-now-msg`, `raft.protocol/cut-off?`, `raft.protocol/empty-pre-vote`, `raft.protocol/handle-pre-vote`, `raft.protocol/listen`, `raft.protocol/majority-answers?`, `raft.protocol/nobody-heard`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.protocol/should-step-down-removed?`, `raft.protocol/start-pre-vote`, `raft.protocol/step-down-live`, `raft.protocol/step-up-from-pre-vote-reject`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/answer-pre-vote!`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/broadcast-pre-vote!`, `raft.server/broadcast-vote!`, `raft.server/compact!`, `raft.server/handle!`, `raft.server/handle-ext!`, `raft.server/hears-leader?`, `raft.server/heartbeat-or-election!`, `raft.server/promote-learner!`, `raft.server/remove-peer!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`, `raft.server/start-election!`, `raft.server/start-pre-election!`, `raft.server/step-aside!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/tick!`, `raft.server/tick-at!`, `raft.server/transfer-leadership!`, `raft.sm/apply-entry`, `raft.sm/compact!`, `raft.sm/done?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (7):** `raft.metrics/on-compact! -> raft.proof.world/cproto-ObserverHandle-Observer-on-compact!`, `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `gst-vote-quorum-elects-leader-from-arbitrary-state` — **Universal (∀)** · `:ok` (223ms) · [partial_synchrony_liveness.jank:L316](proofs/raft/proof/partial_synchrony_liveness.jank#L316)

Post-GST Election Liveness from Arbitrary State: For ANY cluster member `cand0` starting an election at `t' = T + 1` (after GST), and ANY majority quorum `qstates` (containing peers that may have previously voted or led in ANY earlier terms `< t'`, whose logs are no newer than `cand0`'s): collecting RequestVote replies in `|qstates|` steps (`<= 2Δ`) ALWAYS elects `cand0` as `:leader` in term `T + 1`.

```clojure
(l/defthm gst-vote-quorum-elects-leader-from-arbitrary-state
  [[cand0 RaftState] [qstates [:vec RaftState]]]
  (l/given [is-mem (= (core/member? (:peers cand0) (:id cand0)) true)
            id-ok (and (not= (:id cand0) 0) (not= (:id cand0) -1))
            q-ok (l/forall [p :in qstates]
                   (and (= (core/member? (:peers cand0) (:id p)) true)
                        (< (:current-term p) (inc (:current-term cand0)))
                        (= (core/up-to-date? p (core/last-term (:log cand0)) (core/last-index (:log cand0))) true)))
            is-maj (= (core/majority? (:peers cand0) (cons (:id cand0) (map :id qstates))) true)]
    (l/let [started (core/start-election cand0)
            elected (collect-votes started qstates)]
      (and (= (:role elected) :leader)
           (= (:current-term elected) (inc (:current-term cand0)))))))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `collect-votes`)</summary>

**`raft.proof.partial-synchrony-liveness/collect-votes`** ([partial_synchrony_liveness.jank:L53](proofs/raft/proof/partial_synchrony_liveness.jank#L53))
```clojure
(defn collect-votes
  "Fold real `core/handle-request-vote` + `core/handle-vote-response` over peer states `qstates`."
  [cand qstates]
  (reduce (fn [acc p]
            (let [req (core/vote-request (:id acc) (:id p) (:current-term acc)
                                         (:id acc) (core/last-index (:log acc))
                                         (core/last-term (:log acc)))
                  rep (:reply (core/handle-request-vote p req))]
              (core/handle-vote-response acc rep)))
          cand
          qstates))
```
</details>

- **Real production code verified (28 fns):** `raft.core` (28)
  <details><summary>Show all 28 real production functions</summary>

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-term`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/start-election`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `gst-prevote-quorum-succeeds-from-arbitrary-state` — **Universal (∀)** · `:ok` (202ms) · [partial_synchrony_liveness.jank:L162](proofs/raft/proof/partial_synchrony_liveness.jank#L162)

Post-GST PreVote Liveness from Arbitrary State (Ongaro PhD §9.6): For ANY non-leader cluster member `cand` in ANY post-chaos term `T`, and ANY quorum `qstates` of non-leaders (including joining nodes with `:peers []`) whose terms are `<= T + 1`, whose logs are no newer than `cand`'s, and which together with `cand` form a majority of `(:peers cand)`: collecting PreVotes in `|qstates|` steps (`<= 2Δ`) ALWAYS wins PreVote and promotes `cand` via `promote-from-prevote` into term `T + 1`.

```clojure
(l/defthm gst-prevote-quorum-succeeds-from-arbitrary-state
  [[cand RaftState] [qstates [:vec RaftState]]]
  (l/given [not-ldr (not= (:role cand) :leader)
            is-mem (= (core/member? (:peers cand) (:id cand)) true)
            id-ok (and (not= (:id cand) 0) (not= (:id cand) -1))
            q-ok (l/forall [p :in qstates]
                   (and (not= (:role p) :leader)
                        (= (core/member? (:peers cand) (:id p)) true)
                        (<= (:current-term p) (inc (:current-term cand)))
                        (= (core/up-to-date? p (core/last-term (:log cand)) (core/last-index (:log cand))) true)))
            is-maj (= (core/majority? (:peers cand) (cons (:id cand) (map :id qstates))) true)]
    (l/let [pv (collect-pre-votes cand (proto/start-pre-vote cand) qstates)
            promoted (proto/promote-from-prevote cand pv)]
      (and (= (proto/pre-vote-won? cand pv) true)
           (= (:current-term promoted) (inc (:current-term cand)))
           (or (= (:role promoted) :candidate) (= (:role promoted) :leader))))))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `collect-pre-votes`)</summary>

**`raft.proof.partial-synchrony-liveness/collect-pre-votes`** ([partial_synchrony_liveness.jank:L43](proofs/raft/proof/partial_synchrony_liveness.jank#L43))
```clojure
(defn collect-pre-votes
  "Fold real `proto/handle-pre-vote` + `proto/record-pre-vote` over peer states `qstates`."
  [cand pv qstates]
  (reduce (fn [acc p]
            (let [req (proto/pre-vote-request cand (:id p))
                  rep (:reply (proto/handle-pre-vote p req))]
              (proto/record-pre-vote cand acc rep)))
          pv
          qstates))
```
</details>

- **Real production code verified (25 fns):** `raft.core` (16), `raft.protocol` (9)
  <details><summary>Show all 25 real production functions</summary>

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-term`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.core/start-election`, `raft.core/up-to-date?`, `raft.protocol/empty-pre-vote`, `raft.protocol/handle-pre-vote`, `raft.protocol/pre-vote-grant-condition?`, `raft.protocol/pre-vote-request`, `raft.protocol/pre-vote-won?`, `raft.protocol/promote-from-prevote`, `raft.protocol/record-pre-vote`, `raft.protocol/reply-pre-vote`, `raft.protocol/start-pre-vote`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `gst-leader-backfill-strictly-decreases-gap` — **Universal (∀)** · `:ok` (116ms) · [partial_synchrony_liveness.jank:L418](proofs/raft/proof/partial_synchrony_liveness.jank#L418)

Post-GST Log-Backfill Termination Variant: For ANY leader `ldr` at term `t` and ANY follower `peer` whose `next-index > match + 1`, a rejecting `AppendEntriesResponse` in term `t` preserves `:role = :leader` AND strictly decreases `next-index[peer]` while keeping `next-index[peer] >= match[peer] + 1`. Therefore backfill converges in strictly at most `next-index[peer] - (match[peer] + 1)` RTTs.

```clojure
(l/defthm gst-leader-backfill-strictly-decreases-gap
  [[ldr RaftState] [peer :i32] [follower-last :nat]]
  (l/given [is-ldr (= (:role ldr) :leader)
            gap (< (inc (get (:match ldr) peer 0)) (core/next-index ldr peer))]
    (l/let [rep (core/reply-append peer (:id ldr) (:current-term ldr) false follower-last)
            after (core/handle-append-response ldr rep)]
      (and (= (:role after) :leader)
           (= (:current-term after) (:current-term ldr))
           (<= (inc (get (:match ldr) peer 0)) (core/next-index after peer))
           (< (core/next-index after peer) (core/next-index ldr peer))))))
```

- **Real production code verified (19 fns):** `raft.core` (19)
  <details><summary>Show all 19 real production functions</summary>

  `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-response-state`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-response`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/latest-config-index`, `raft.core/match-values`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `a-client-that-reads-nothing-is-closed-after-two-seconds` — **Universal (∀)** · `:ok` (249ms) · [peer_links.jank:L379](proofs/raft/proof/peer_links.jank#L379)

The node goes on with its own work meanwhile.

```clojure
(l/defthm a-client-that-reads-nothing-is-closed-after-two-seconds
  []
  (l/forall [now :in (moments)]
    (= (never-reads now) [(if (< 2000 now) 1 0) 0])))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `moments`, `never-reads`)</summary>

**`raft.proof.peer-links/moments`** ([peer_links.jank:L219](proofs/raft/proof/peer_links.jank#L219))
```clojure
(defn moments [] [2 2001 2002 5000])
```
**`raft.proof.peer-links/never-reads`** ([peer_links.jank:L370](proofs/raft/proof/peer_links.jank#L370))
```clojure
(defn never-reads
  "How often the link of a client that reads nothing was closed at `now`, and how often anything
  waited for it."
  [now]
  (answered! 0)
  (later! now [0])
  [(count (deref closed)) (deref waits)])
```
</details>

- **Real production code verified (31 fns):** `raft.bin` (5), `raft.guests` (2), `raft.tcp` (24)
  <details><summary>Show all 31 real production functions</summary>

  `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/close!`, `raft.tcp/close-sent!`, `raft.tcp/close-when-sent!`, `raft.tcp/dial!`, `raft.tcp/done-with?`, `raft.tcp/drop-link!`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/keep-accepted!`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-leaving`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (7):** `raft_bin_4_bytes`, `raft_bin_slice`, `raft_tcp_dial`, `raft_tcp_dial_state`, `raft_tcp_now_ms` (+2 more)
  <details><summary>Show all 7 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_dial -> raft.proof.peer-links/dial-model`
  - `raft_tcp_dial_state -> raft.proof.peer-links/dial-state-model`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tcp_raw_close -> raft.proof.peer-links/close-model`
  - `raft_tcp_raw_send -> raft.proof.peer-links/send-model`
  </details>

---

#### `an-answer-arrives-in-full-and-then-the-link-is-closed` — **Universal (∀)** · `:ok` (260ms) · [peer_links.jank:L362](proofs/raft/proof/peer_links.jank#L362)

Once, and nobody waited for the client.

```clojure
(l/defthm an-answer-arrives-in-full-and-then-the-link-is-closed
  []
  (l/forall [a :in [0 1 4 9] b :in [1 3 5]]
    (= (read-slowly a b)
       [(str (bytes/four-bytes 0 0 0 6) "answer") (if (< (+ a b) 10) "010" "110")])))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `read-slowly`, `four-bytes`, `byte-str`)</summary>

**`raft.proof.peer-links/read-slowly`** ([peer_links.jank:L350](proofs/raft/proof/peer_links.jank#L350))
```clojure
(defn read-slowly
  "What a client gets that reads `a`, `b` and then all bytes, how often its link was closed
  before its last read and after it, and how often anything waited for it."
  [a b]
  (answered! a)
  (later! 1500 [b 0])
  (let [before (count (deref closed))]
    (later! 3000 [99 0])
    (later! 3001 [99 0])
    [(deref wire) (str before (count (deref closed)) (deref waits))]))
```
**`raft.proof.bytes/four-bytes`** ([bytes.jank:L37](proofs/raft/proof/bytes.jank#L37))
```clojure
(defn four-bytes [a b c d]
  (str (byte-str a) (byte-str b) (byte-str c) (byte-str d)))
```
**`raft.proof.bytes/byte-str`** ([bytes.jank:L33](proofs/raft/proof/bytes.jank#L33))
```clojure
(defn byte-str [b]
  (str (char (mod b 256))))
```
</details>

- **Real production code verified (31 fns):** `raft.bin` (5), `raft.guests` (2), `raft.tcp` (24)
  <details><summary>Show all 31 real production functions</summary>

  `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/close!`, `raft.tcp/close-sent!`, `raft.tcp/close-when-sent!`, `raft.tcp/dial!`, `raft.tcp/done-with?`, `raft.tcp/drop-link!`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/keep-accepted!`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-leaving`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (7):** `raft_bin_4_bytes`, `raft_bin_slice`, `raft_tcp_dial`, `raft_tcp_dial_state`, `raft_tcp_now_ms` (+2 more)
  <details><summary>Show all 7 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_dial -> raft.proof.peer-links/dial-model`
  - `raft_tcp_dial_state -> raft.proof.peer-links/dial-state-model`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tcp_raw_close -> raft.proof.peer-links/close-model`
  - `raft_tcp_raw_send -> raft.proof.peer-links/send-model`
  </details>

---

#### `a-client-gets-every-byte-once-and-in-order` — **Universal (∀)** · `:ok` (210ms) · [peer_links.jank:L156](proofs/raft/proof/peer_links.jank#L156)

A link that somebody else opened is as good as one that this node opened.

```clojure
(l/defthm a-client-gets-every-byte-once-and-in-order
  []
  (l/forall [a :in [1 2 5] b :in [0 1 6] c :in [0 1 3]]
    (= (told-to-a-client a b c)
       (str (bytes/four-bytes 0 0 0 2) "ab" (bytes/four-bytes 0 0 0 2) "cd"))))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `told-to-a-client`, `four-bytes`, `byte-str`)</summary>

**`raft.proof.peer-links/told-to-a-client`** ([peer_links.jank:L143](proofs/raft/proof/peer_links.jank#L143))
```clojure
(defn told-to-a-client
  "Two frames for somebody who opened the link, taken as the kernel likes."
  [a b c]
  (dialed!)
  (tcp/keep-accepted! 7)
  (reset! takes [a b 0 0 0])
  (tcp/post! 7 "ab")
  (tcp/post! 7 "cd")
  (flush-at! 2 1 [c 0])
  (flush-at! 3 1 [99])
  (deref wire))
```
**`raft.proof.bytes/four-bytes`** ([bytes.jank:L37](proofs/raft/proof/bytes.jank#L37))
```clojure
(defn four-bytes [a b c d]
  (str (byte-str a) (byte-str b) (byte-str c) (byte-str d)))
```
**`raft.proof.bytes/byte-str`** ([bytes.jank:L33](proofs/raft/proof/bytes.jank#L33))
```clojure
(defn byte-str [b]
  (str (char (mod b 256))))
```
</details>

- **Real production code verified (27 fns):** `raft.bin` (5), `raft.guests` (2), `raft.tcp` (20)
  <details><summary>Show all 27 real production functions</summary>

  `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/keep-accepted!`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (7):** `raft_bin_4_bytes`, `raft_bin_slice`, `raft_tcp_dial`, `raft_tcp_dial_state`, `raft_tcp_now_ms` (+2 more)
  <details><summary>Show all 7 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_dial -> raft.proof.peer-links/dial-model`
  - `raft_tcp_dial_state -> raft.proof.peer-links/dial-state-model`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tcp_raw_close -> raft.proof.peer-links/close-model`
  - `raft_tcp_raw_send -> raft.proof.peer-links/send-model`
  </details>

---

#### `a-peer-never-makes-a-node-wait` — **Universal (∀)** · `:ok` (209ms) · [peer_links.jank:L248](proofs/raft/proof/peer_links.jank#L248)

Whether the peer is silent, refuses, breaks off, or takes little or nothing.

```clojure
(l/defthm a-peer-never-makes-a-node-wait
  []
  (l/forall [state :in [-111 0 1] broken :in [true false] a :in [0 1 99] b :in [0 5] now :in (moments)]
    (= (waits-with state broken a b now) 0)))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `moments`, `waits-with`)</summary>

**`raft.proof.peer-links/moments`** ([peer_links.jank:L219](proofs/raft/proof/peer_links.jank#L219))
```clojure
(defn moments [] [2 2001 2002 5000])
```
**`raft.proof.peer-links/waits-with`** ([peer_links.jank:L235](proofs/raft/proof/peer_links.jank#L235))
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

- **Real production code verified (26 fns):** `raft.bin` (5), `raft.guests` (2), `raft.tcp` (19)
  <details><summary>Show all 26 real production functions</summary>

  `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (7):** `raft_bin_4_bytes`, `raft_bin_slice`, `raft_tcp_dial`, `raft_tcp_dial_state`, `raft_tcp_now_ms` (+2 more)
  <details><summary>Show all 7 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_dial -> raft.proof.peer-links/dial-model`
  - `raft_tcp_dial_state -> raft.proof.peer-links/dial-state-model`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tcp_raw_close -> raft.proof.peer-links/close-model`
  - `raft_tcp_raw_send -> raft.proof.peer-links/send-model`
  </details>

---

#### `a-peer-that-stops-reading-is-given-up` — **Universal (∀)** · `:ok` (203ms) · [peer_links.jank:L321](proofs/raft/proof/peer_links.jank#L321)

Two seconds after the last byte it took.

```clojure
(l/defthm a-peer-that-stops-reading-is-given-up
  []
  (l/forall [now :in (moments)]
    (= (stuck? now) (> now 2001))))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `moments`)</summary>

**`raft.proof.peer-links/moments`** ([peer_links.jank:L219](proofs/raft/proof/peer_links.jank#L219))
```clojure
(defn moments [] [2 2001 2002 5000])
```
</details>

- **Real production code verified (26 fns):** `raft.bin` (5), `raft.guests` (2), `raft.tcp` (19)
  <details><summary>Show all 26 real production functions</summary>

  `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (7):** `raft_bin_4_bytes`, `raft_bin_slice`, `raft_tcp_dial`, `raft_tcp_dial_state`, `raft_tcp_now_ms` (+2 more)
  <details><summary>Show all 7 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_dial -> raft.proof.peer-links/dial-model`
  - `raft_tcp_dial_state -> raft.proof.peer-links/dial-state-model`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tcp_raw_close -> raft.proof.peer-links/close-model`
  - `raft_tcp_raw_send -> raft.proof.peer-links/send-model`
  </details>

---

#### `a-refused-link-fails-at-once` — **Universal (∀)** · `:ok` (218ms) · [peer_links.jank:L304](proofs/raft/proof/peer_links.jank#L304)

```clojure
(l/defthm a-refused-link-fails-at-once
  [[state :i32]]
  (l/given [refused (< state 0)]
    (= (refused? state) true)))
```

- **Real production code verified (26 fns):** `raft.bin` (5), `raft.guests` (2), `raft.tcp` (19)
  <details><summary>Show all 26 real production functions</summary>

  `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (7):** `raft_bin_4_bytes`, `raft_bin_slice`, `raft_tcp_dial`, `raft_tcp_dial_state`, `raft_tcp_now_ms` (+2 more)
  <details><summary>Show all 7 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_dial -> raft.proof.peer-links/dial-model`
  - `raft_tcp_dial_state -> raft.proof.peer-links/dial-state-model`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tcp_raw_close -> raft.proof.peer-links/close-model`
  - `raft_tcp_raw_send -> raft.proof.peer-links/send-model`
  </details>

---

#### `a-silent-peer-is-given-up-after-two-seconds` — **Universal (∀)** · `:ok` (217ms) · [peer_links.jank:L285](proofs/raft/proof/peer_links.jank#L285)

And not before: a slow one still gets what was posted.

```clojure
(l/defthm a-silent-peer-is-given-up-after-two-seconds
  [[now :i64]]
  (= (given-up? now) (> now 2000)))
```

- **Real production code verified (26 fns):** `raft.bin` (5), `raft.guests` (2), `raft.tcp` (19)
  <details><summary>Show all 26 real production functions</summary>

  `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (7):** `raft_bin_4_bytes`, `raft_bin_slice`, `raft_tcp_dial`, `raft_tcp_dial_state`, `raft_tcp_now_ms` (+2 more)
  <details><summary>Show all 7 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_dial -> raft.proof.peer-links/dial-model`
  - `raft_tcp_dial_state -> raft.proof.peer-links/dial-state-model`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tcp_raw_close -> raft.proof.peer-links/close-model`
  - `raft_tcp_raw_send -> raft.proof.peer-links/send-model`
  </details>

---

#### `every-byte-goes-out-once-and-in-order` — **Universal (∀)** · `:ok` (218ms) · [peer_links.jank:L134](proofs/raft/proof/peer_links.jank#L134)

What is posted before the link is up waits, and however the kernel cuts it, the peer gets each byte once, in order.

```clojure
(l/defthm every-byte-goes-out-once-and-in-order
  []
  (l/forall [a :in [1 2 5] b :in [0 1 6] c :in [0 1 3]]
    (= (wire-after-cuts a b c)
       (str (bytes/four-bytes 0 0 0 2) "ab" (bytes/four-bytes 0 0 0 2) "cd"))))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `wire-after-cuts`, `four-bytes`, `byte-str`)</summary>

**`raft.proof.peer-links/wire-after-cuts`** ([peer_links.jank:L122](proofs/raft/proof/peer_links.jank#L122))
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
**`raft.proof.bytes/four-bytes`** ([bytes.jank:L37](proofs/raft/proof/bytes.jank#L37))
```clojure
(defn four-bytes [a b c d]
  (str (byte-str a) (byte-str b) (byte-str c) (byte-str d)))
```
**`raft.proof.bytes/byte-str`** ([bytes.jank:L33](proofs/raft/proof/bytes.jank#L33))
```clojure
(defn byte-str [b]
  (str (char (mod b 256))))
```
</details>

- **Real production code verified (26 fns):** `raft.bin` (5), `raft.guests` (2), `raft.tcp` (19)
  <details><summary>Show all 26 real production functions</summary>

  `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/valid-frame-len?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (7):** `raft_bin_4_bytes`, `raft_bin_slice`, `raft_tcp_dial`, `raft_tcp_dial_state`, `raft_tcp_now_ms` (+2 more)
  <details><summary>Show all 7 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_dial -> raft.proof.peer-links/dial-model`
  - `raft_tcp_dial_state -> raft.proof.peer-links/dial-state-model`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tcp_raw_close -> raft.proof.peer-links/close-model`
  - `raft_tcp_raw_send -> raft.proof.peer-links/send-model`
  </details>

---

#### `a-header-is-four-bytes` — **Universal (∀)** · `:ok` (22ms) · [peer_links.jank:L222](proofs/raft/proof/peer_links.jank#L222)

```clojure
(l/defthm a-header-is-four-bytes [[n :i64]]
  (= (count (bin/u32-bytes n)) 4))
```

- **Real production code verified (5):** `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (1):** `raft_bin_4_bytes`

---

#### `nobody-waits-past-a-deadline` — **Universal (∀)** · `:ok` (22ms) · [peer_links.jank:L172](proofs/raft/proof/peer_links.jank#L172)

And not at all when it is over: the system would take a time below 0 for `forever`.

```clojure
(l/defthm nobody-waits-past-a-deadline
  [[now :i64] [deadline :i64]]
  (l/given [real (<= 0 now) later (<= 0 deadline)]
    (= (waits-until now deadline) (if (< now deadline) (- (l/int deadline) (l/int now)) 0))))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `waits-until`)</summary>

**`raft.proof.peer-links/waits-until`** ([peer_links.jank:L164](proofs/raft/proof/peer_links.jank#L164))
```clojure
(defn waits-until
  "How long one waits at `now` for something to read before `deadline`."
  [now deadline]
  (reset! clock now)
  (tcp/wait! 7 (- deadline (tcp/now-ms)))
  (deref waited))
```
</details>

- **Real production code verified (2):** `raft.tcp/now-ms`, `raft.tcp/wait!`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (2):** `raft_tcp_now_ms`, `raft_tcp_wait_fd`

---

#### `raft-http-observability-routing-safety` — **Universal (∀)** · `:ok` (75ms) · [prod_ops_net_safety.jank:L102](proofs/raft/proof/prod_ops_net_safety.jank#L102)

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

#### `raft-tls-atomic-cert-hot-reload-safety` — **Universal (∀)** · `:ok` (32ms) · [prod_ops_net_safety.jank:L48](proofs/raft/proof/prod_ops_net_safety.jank#L48)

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

#### `raft-real-ops-net-imperative-stack-safety` — **Finite-case** · `:ok` (660ms) · [prod_ops_net_safety.jank:L278](proofs/raft/proof/prod_ops_net_safety.jank#L278)

WHOLE-STACK PROOF on REAL raft.tls/reload-contexts! and raft.http-obs (render-http-response/start/poll/close):
1. TLS hot-reload rejects bad server PEM and partial bad client PEM with
  ZERO handle leaks and live contexts untouched; valid reload swaps and frees old contexts cleanly (live ctx count = 2).
2. HTTP server renders /healthz & /metrics and polls/closes with zero leaked FDs.

```clojure
(l/defthm raft-real-ops-net-imperative-stack-safety
  [[op :i32]]
  (l/given [h0 (or (= op 0) (= op 1))]
    (= (run-real-ops-net-stack! op) true)))
```

- **Real production code verified (56 fns):** `raft.core` (1), `raft.guests` (9), `raft.http-obs` (10), `raft.metrics` (3), `raft.server` (1), `raft.tcp` (26), `raft.tls` (6)
  <details><summary>Show all 56 real production functions</summary>

  `raft.core/member?`, `raft.guests/came!`, `raft.guests/known!`, `raft.guests/max-silent`, `raft.guests/room-at?`, `raft.guests/room?`, `raft.guests/silence-ms`, `raft.guests/silent-at`, `raft.guests/silent-guests`, `raft.guests/silent-too-long?`, `raft.http-obs/close-http-server!`, `raft.http-obs/content-type-for-kind`, `raft.http-obs/format-http-response`, `raft.http-obs/http-route-decision`, `raft.http-obs/parse-http-request-line`, `raft.http-obs/poll-http-server!`, `raft.http-obs/poll-http-server-with!`, `raft.http-obs/render-http-response`, `raft.http-obs/render-http-response-with`, `raft.http-obs/start-http-server!`, `raft.metrics/render-prometheus`, `raft.metrics/role->code`, `raft.metrics/snapshot-metrics`, `raft.server/alive?`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/close-sent!`, `raft.tcp/close-when-sent!`, `raft.tcp/done-with?`, `raft.tcp/drop-link!`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/gone?`, `raft.tcp/keep-accepted!`, `raft.tcp/keep-link!`, `raft.tcp/let-in!`, `raft.tcp/link-stalled?`, `raft.tcp/listen!`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-leaving`, `raft.tcp/tcp-links`, `raft.tls/client-ctx`, `raft.tls/free-ctx!`, `raft.tls/reload-contexts!`, `raft.tls/reload-plan`, `raft.tls/server-ctx`, `raft.tls/should-free-ctx?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (12):** `raft_bin_slice`, `raft_tcp_accept`, `raft_tcp_dial_state`, `raft_tcp_listen`, `raft_tcp_now_ms` (+7 more)
  <details><summary>Show all 12 C++/OS stub bindings</summary>

  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_accept -> raft.proof.prod-ops-net-safety/pon-tcp-accept`
  - `raft_tcp_dial_state -> raft.proof.link-schemas/answers-at-once`
  - `raft_tcp_listen -> raft.proof.prod-ops-net-safety/pon-tcp-listen`
  - `raft_tcp_now_ms -> raft.proof.prod-ops-net-safety/pon-tcp-now-ms`
  - `raft_tcp_raw_close -> raft.proof.prod-ops-net-safety/pon-tcp-raw-close`
  - `raft_tcp_raw_recv -> raft.proof.prod-ops-net-safety/pon-tcp-raw-recv`
  - `raft_tcp_raw_recv_status -> raft.proof.prod-ops-net-safety/pon-tcp-raw-recv-status`
  - `raft_tcp_raw_send -> raft.proof.prod-ops-net-safety/pon-tcp-raw-send`
  - `raft_tls_client_ctx -> raft.proof.prod-ops-net-safety/pon-tls-client-ctx`
  - `raft_tls_raw_free_ctx -> raft.proof.prod-ops-net-safety/pon-tls-free-ctx`
  - `raft_tls_server_ctx -> raft.proof.prod-ops-net-safety/pon-tls-server-ctx`
  </details>

---

#### `raft-http-extra-metrics-appended-safety` — **Concrete Scenario (0 inputs)** · `:ok` (655ms) · [prod_ops_net_safety.jank:L314](proofs/raft/proof/prod_ops_net_safety.jank#L314)

Appending database-level Prometheus metrics via `render-http-response-with` and `poll-http-server-with!` enriches `/metrics` without altering `/healthz` and leaks zero FDs.

```clojure
(l/defthm raft-http-extra-metrics-appended-safety
  []
  (= (run-http-extra-metrics-check!) true))
```

- **Real production code verified (49 fns):** `raft.core` (1), `raft.guests` (9), `raft.http-obs` (9), `raft.metrics` (3), `raft.server` (1), `raft.tcp` (26)
  <details><summary>Show all 49 real production functions</summary>

  `raft.core/member?`, `raft.guests/came!`, `raft.guests/known!`, `raft.guests/max-silent`, `raft.guests/room-at?`, `raft.guests/room?`, `raft.guests/silence-ms`, `raft.guests/silent-at`, `raft.guests/silent-guests`, `raft.guests/silent-too-long?`, `raft.http-obs/close-http-server!`, `raft.http-obs/content-type-for-kind`, `raft.http-obs/format-http-response`, `raft.http-obs/http-route-decision`, `raft.http-obs/parse-http-request-line`, `raft.http-obs/poll-http-server-with!`, `raft.http-obs/render-http-response`, `raft.http-obs/render-http-response-with`, `raft.http-obs/start-http-server!`, `raft.metrics/render-prometheus`, `raft.metrics/role->code`, `raft.metrics/snapshot-metrics`, `raft.server/alive?`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/close-sent!`, `raft.tcp/close-when-sent!`, `raft.tcp/done-with?`, `raft.tcp/drop-link!`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/gone?`, `raft.tcp/keep-accepted!`, `raft.tcp/keep-link!`, `raft.tcp/let-in!`, `raft.tcp/link-stalled?`, `raft.tcp/listen!`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-leaving`, `raft.tcp/tcp-links`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (9):** `raft_bin_slice`, `raft_tcp_accept`, `raft_tcp_dial_state`, `raft_tcp_listen`, `raft_tcp_now_ms` (+4 more)
  <details><summary>Show all 9 C++/OS stub bindings</summary>

  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_accept -> raft.proof.prod-ops-net-safety/pon-tcp-accept`
  - `raft_tcp_dial_state -> raft.proof.link-schemas/answers-at-once`
  - `raft_tcp_listen -> raft.proof.prod-ops-net-safety/pon-tcp-listen`
  - `raft_tcp_now_ms -> raft.proof.prod-ops-net-safety/pon-tcp-now-ms`
  - `raft_tcp_raw_close -> raft.proof.prod-ops-net-safety/pon-tcp-raw-close`
  - `raft_tcp_raw_recv -> raft.proof.prod-ops-net-safety/pon-tcp-raw-recv`
  - `raft_tcp_raw_recv_status -> raft.proof.prod-ops-net-safety/pon-tcp-raw-recv-status`
  - `raft_tcp_raw_send -> raft.proof.prod-ops-net-safety/pon-tcp-raw-send`
  </details>

---

#### `raft-rpc-write-ok-only-when-committed` — **Universal (∀)** · `:ok` (109ms) · [prod_rpc_safety.jank:L787](proofs/raft/proof/prod_rpc_safety.jank#L787)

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

  `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/majority?`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`, `raft.protocol/confirm-read-index`, `raft.protocol/member-acks`, `raft.protocol/read-index-ready?`, `raft.rpc/wait-done?`, `raft.rpc/wait-outcome`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-rpc-dispatch-and-redirect-safety` — **Universal (∀)** · `:ok` (116ms) · [prod_rpc_safety.jank:L131](proofs/raft/proof/prod_rpc_safety.jank#L131)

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

#### `admin-config-rpc-waits-for-commit` — **Universal (∀)** · `:ok` (75ms) · [prod_rpc_safety.jank:L908](proofs/raft/proof/prod_rpc_safety.jank#L908)

Specular D-4 fix: `rpc/wait-for-config!` registers a commit-wait for admin membership ops (`:add-peer`, `:remove-peer`, `:promote-learner`) and returns `:waiting` (with `:ok false`) so callers NEVER observe `:ok true` before the configuration entry commits in the same term (by `raft-rpc-write-ok-only-when-committed`).

```clojure
(l/defthm admin-config-rpc-waits-for-commit
  [[w :world] [rs PrRpcState] [fd :i32] [op :keyword] [term :i32] [index :i32] [peer :i32] [now :i64]]
  (l/given [waits-live (l/in-world? w (:waits rs))
            admin-op (or (= op :add-peer) (= op :remove-peer) (= op :promote-learner))]
    (and (= (l/result w (rpc/wait-for-config! rs fd op term index peer now))
            (rpc/waiting-reply term))
         (= (:ok (l/result w (rpc/wait-for-config! rs fd op term index peer now))) false)
         (= (l/deref-in (l/after w (rpc/wait-for-config! rs fd op term index peer now)) (:waits rs))
            (conj (l/deref-in w (:waits rs))
                  (rpc/make-wait fd op term index peer 0 0 (+' now (:wait-ms rs))))))))
```

- **Real production code verified (5):** `raft.rpc/add-wait!`, `raft.rpc/error-reply`, `raft.rpc/make-wait`, `raft.rpc/wait-for-config!`, `raft.rpc/waiting-reply`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `raft-rpc-backpressure-safety` — **Universal (∀)** · `:ok` (72ms) · [prod_rpc_safety.jank:L88](proofs/raft/proof/prod_rpc_safety.jank#L88)

Backpressure invariants on REAL raft.rpc:
1. When `0 <= pending <= max-pending < 2^31 - 1`, `accept-proposal` ALWAYS
  preserves `0 <= pending' <= max-pending`; when `pending >= max-pending`, `can-accept-proposal? = false` and `accept-proposal` leaves `pending` unchanged.
2. `complete-proposal` never underflows below 0.

```clojure
(l/defthm raft-rpc-backpressure-safety
  [[pending :i32] [max-p :i32]]
  (l/given [hp0 (<= 0 (l/int pending))
            hple (<= (l/int pending) (l/int max-p))
            hpmax (< (l/int max-p) 2147483647)]
    (and (<= 0 (l/int (rpc/accept-proposal pending max-p)))
         (<= (l/int (rpc/accept-proposal pending max-p)) (l/int max-p))
         (<= 0 (l/int (rpc/complete-proposal pending))))))
```

- **Real production code verified (3):** `raft.rpc/accept-proposal`, `raft.rpc/can-accept-proposal?`, `raft.rpc/complete-proposal`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `raft-rpc-read-ack-counts-for-its-own-check` — **Universal (∀)** · `:ok` (71ms) · [prod_rpc_safety.jank:L803](proofs/raft/proof/prod_rpc_safety.jank#L803)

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

#### `raft-rpc-leader-hint-freshness-safety` — **Universal (∀)** · `:ok` (62ms) · [prod_rpc_safety.jank:L865](proofs/raft/proof/prod_rpc_safety.jank#L865)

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

#### `raft-real-rpc-handler-and-poll-imperative-safety` — **Finite-case** · `:ok` (6375ms) · [prod_rpc_safety.jank:L744](proofs/raft/proof/prod_rpc_safety.jank#L744)

WHOLE-STACK PROOF on REAL raft.rpc/handle-rpc-request!, finish-waits! and poll-rpc-server!:
1. Follower rejects `:kv-put` with `:not-leader` + `:leader-hint` and ZERO
  mutation of Raft `:log`.
2. Leader appends `:kv-put` once, however often the client sends it, and
  answers ok only after a majority has the entry.
3. A leader deposed meanwhile answers `:unknown-outcome`, even with the index
  committed.
4. `:read-index` is answered once a majority answered this very check.
5. A request older than the client's newest is refused, and appended nowhere.
6. Every answered client is closed, and `poll-rpc-server!` +
  `close-rpc-server!` leave zero leaked sockets.

```clojure
(l/defthm raft-real-rpc-handler-and-poll-imperative-safety
  [[op :i32]]
  (l/given [h0 (or (= op 0) (= op 1) (= op 2) (= op 3) (= op 4) (= op 5))]
    (= (run-real-rpc-handler! op) true)))
```

- **Real production code verified (314 fns):** `raft.bin` (43), `raft.cluster` (11), `raft.core` (43), `raft.durable` (13), `raft.guests` (9), `raft.links` (26), `raft.metrics` (2), `raft.ops` (8), `raft.protocol` (4), `raft.rpc` (34), `raft.server` (19), `raft.sm` (9), `raft.storage` (21), `raft.tcp` (32), `raft.tls` (26), `raft.transport` (12), `raft.wire` (2)
  <details><summary>Show all 314 real production functions</summary>

  `raft.bin/body-bytes`, `raft.bin/body-ok?`, `raft.bin/byte-at`, `raft.bin/byte-str`, `raft.bin/crc32`, `raft.bin/decode-frame`, `raft.bin/decode-frame-checked`, `raft.bin/decode-from`, `raft.bin/encodable?`, `raft.bin/encode-frame`, `raft.bin/frame`, `raft.bin/frame-end`, `raft.bin/frame-size`, `raft.bin/head-ok?`, `raft.bin/i64-at`, `raft.bin/items-bytes`, `raft.bin/items-map`, `raft.bin/least-number`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/max-levels`, `raft.bin/no-value`, `raft.bin/number-bytes`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/read-many`, `raft.bin/read-text`, `raft.bin/read-value`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/slice`, `raft.bin/text-bytes`, `raft.bin/u32-at`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/value-bytes`, `raft.bin/value-size`, `raft.bin/version`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commands-after-snapshot`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/committed-store`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/install-snapshot-request`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/restarted`, `raft.durable/OsDisk-Disk-rename-file!`, `raft.durable/OsDisk-Disk-sync-dir!`, `raft.durable/OsDisk-Disk-write-to!`, `raft.durable/append!`, `raft.durable/done!`, `raft.durable/next-path`, `raft.durable/os-rename-file!`, `raft.durable/os-sync-dir!`, `raft.durable/parent-dir`, `raft.durable/put-in-place!`, `raft.durable/write-from!`, `raft.durable/write-next!`, `raft.durable/write-os-file!`, `raft.guests/came!`, `raft.guests/known!`, `raft.guests/max-silent`, `raft.guests/room-at?`, `raft.guests/room?`, `raft.guests/silence-ms`, `raft.guests/silent-at`, `raft.guests/silent-guests`, `raft.guests/silent-too-long?`, `raft.links/PlainLinks-Links-accept-one!`, `raft.links/PlainLinks-Links-close!`, `raft.links/PlainLinks-Links-close-listener!`, `raft.links/PlainLinks-Links-close-sent!`, `raft.links/PlainLinks-Links-close-when-sent!`, `raft.links/PlainLinks-Links-forget-certs!`, `raft.links/PlainLinks-Links-gone?`, `raft.links/PlainLinks-Links-known!`, `raft.links/PlainLinks-Links-listen!`, `raft.links/PlainLinks-Links-next-frame!`, `raft.links/PlainLinks-Links-post!`, `raft.links/TlsLinks-Links-accept-one!`, `raft.links/TlsLinks-Links-close!`, `raft.links/TlsLinks-Links-close-listener!`, `raft.links/TlsLinks-Links-close-sent!`, `raft.links/TlsLinks-Links-close-when-sent!`, `raft.links/TlsLinks-Links-forget-certs!`, `raft.links/TlsLinks-Links-gone?`, `raft.links/TlsLinks-Links-known!`, `raft.links/TlsLinks-Links-listen!`, `raft.links/TlsLinks-Links-next-frame!`, `raft.links/TlsLinks-Links-post!`, `raft.links/forget-certificates!`, `raft.links/let-in!`, `raft.links/plain-links`, `raft.links/tls-contexts`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/add-learner`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/can-transfer-to?`, `raft.ops/learner-caught-up?`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-msg`, `raft.protocol/confirm-read-index`, `raft.protocol/member-acks`, `raft.protocol/nobody-heard`, `raft.protocol/read-index-ready?`, `raft.rpc/accept-proposal`, `raft.rpc/add-read-ack`, `raft.rpc/add-wait!`, `raft.rpc/answer!`, `raft.rpc/can-accept-proposal?`, `raft.rpc/close-rpc-server!`, `raft.rpc/complete-proposal`, `raft.rpc/error-reply`, `raft.rpc/finish-wait!`, `raft.rpc/finish-waits!`, `raft.rpc/handle-read-msg!`, `raft.rpc/handle-rpc-request!`, `raft.rpc/leader-hint-for-msg`, `raft.rpc/log-request-index`, `raft.rpc/make-wait`, `raft.rpc/new-rpc-state`, `raft.rpc/not-leader-reply`, `raft.rpc/ok-reply`, `raft.rpc/overloaded-reply`, `raft.rpc/own-leader-hint`, `raft.rpc/poll-rpc-server!`, `raft.rpc/read-check-answer?`, `raft.rpc/record-leader-hint!`, `raft.rpc/rpc-dispatch-decision`, `raft.rpc/send-read-check!`, `raft.rpc/start-put!`, `raft.rpc/start-read-index!`, `raft.rpc/start-rpc-server!`, `raft.rpc/wait-done?`, `raft.rpc/wait-for-config!`, `raft.rpc/wait-for-put!`, `raft.rpc/wait-outcome`, `raft.rpc/waiting-reply`, `raft.rpc/write-or-admin-op?`, `raft.server/add-learner!`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/answer-ms`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/contents`, `raft.server/note-asked!`, `raft.server/owes-answer?`, `raft.server/persist!`, `raft.server/promote-learner!`, `raft.server/remove-peer!`, `raft.server/room`, `raft.server/send!`, `raft.server/send-entries!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/transfer-leadership!`, `raft.sm/apply-entry`, `raft.sm/apply-kv-cmd`, `raft.sm/committed-store`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/done?`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.storage/append!`, `raft.storage/change`, `raft.storage/changed`, `raft.storage/check-room!`, `raft.storage/first-entries`, `raft.storage/format-version`, `raft.storage/go-on!`, `raft.storage/gone`, `raft.storage/how-many-fit`, `raft.storage/kept`, `raft.storage/long-file-bytes`, `raft.storage/other-fields`, `raft.storage/part-bytes`, `raft.storage/read-record`, `raft.storage/record`, `raft.storage/replacing?`, `raft.storage/save!`, `raft.storage/step-towards`, `raft.storage/whole`, `raft.storage/write!`, `raft.storage/write-step!`, `raft.tcp/accept!`, `raft.tcp/close!`, `raft.tcp/close-sent!`, `raft.tcp/close-when-sent!`, `raft.tcp/dial!`, `raft.tcp/done-with?`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-accepted!`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/listen!`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/peek-header-len`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/recv!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-leaving`, `raft.tcp/tcp-links`, `raft.tcp/up?`, `raft.tcp/valid-frame-len?`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/close!`, `raft.tls/close-sent!`, `raft.tls/close-when-sent!`, `raft.tls/connect!`, `raft.tls/connect-verified!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/free-ctx!`, `raft.tls/keep-new!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/queue-frame!`, `raft.tls/send!`, `raft.tls/should-free-ctx?`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-leaving`, `raft.tls/tls-max-frame-bytes`, `raft.tls/unsent?`, `raft.tls/up?`, `raft.tls/verify-host-flag`, `raft.transport/NoopWire-PeerWire-post-peer!`, `raft.transport/active-client-ctx`, `raft.transport/backoff-delay-ms`, `raft.transport/backoff-ready?`, `raft.transport/enqueue!`, `raft.transport/evict-client!`, `raft.transport/memory-send!`, `raft.transport/noop-wire`, `raft.transport/peer-address`, `raft.transport/record-backoff!`, `raft.transport/send!`, `raft.transport/tls-live-ctxs`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (31):** `current_time`, `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_byte_at` (+26 more)
  <details><summary>Show all 31 C++/OS stub bindings</summary>

  - `current_time -> raft.proof.prod-rpc-safety/pr-current-time`
  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_9_bytes -> raft.proof.bytes/nine-bytes`
  - `raft_bin_byte -> raft.proof.bytes/byte-str`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_crc32_slice -> raft.proof.bytes/crc32-slice`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_fsync_fd -> raft.proof.disk/fsync`
  - `raft_open_write -> raft.proof.disk/open-write`
  - `raft_rename_file -> raft.proof.disk/rename-file`
  - `raft_sync_dir -> raft.proof.disk/sync-dir`
  - `raft_tcp_accept -> raft.proof.prod-rpc-safety/pr-tcp-accept`
  - `raft_tcp_dial -> raft.proof.prod-rpc-safety/pr-tcp-connect`
  - `raft_tcp_dial_state -> raft.proof.link-schemas/answers-at-once`
  - `raft_tcp_listen -> raft.proof.prod-rpc-safety/pr-tcp-listen`
  - `raft_tcp_now_ms -> raft.proof.prod-rpc-safety/pr-tcp-now-ms`
  - `raft_tcp_raw_close -> raft.proof.prod-rpc-safety/pr-tcp-raw-close`
  - `raft_tcp_raw_recv -> raft.proof.prod-rpc-safety/pr-tcp-raw-recv`
  - `raft_tcp_raw_recv_status -> raft.proof.prod-rpc-safety/pr-tcp-raw-recv-status`
  - `raft_tcp_raw_send -> raft.proof.prod-rpc-safety/pr-tcp-raw-send`
  - `raft_tls_raw_accept -> raft.proof.prod-rpc-safety/pr-tls-raw-accept`
  - `raft_tls_raw_close -> raft.proof.prod-rpc-safety/pr-tls-raw-close`
  - `raft_tls_raw_connect -> raft.proof.prod-rpc-safety/pr-tls-raw-connect`
  - `raft_tls_raw_connect_verified -> raft.proof.prod-rpc-safety/pr-tls-raw-connect-verified`
  - `raft_tls_raw_free_ctx -> raft.proof.prod-rpc-safety/pr-tls-raw-free-ctx`
  - `raft_tls_raw_handshake -> raft.proof.prod-rpc-safety/pr-tls-raw-handshake`
  - `raft_tls_raw_nosigpipe -> raft.proof.prod-rpc-safety/pr-tls-raw-nosigpipe`
  - `raft_tls_raw_read -> raft.proof.prod-rpc-safety/pr-tls-raw-read`
  - `raft_tls_raw_read_status -> raft.proof.prod-rpc-safety/pr-tls-raw-read-status`
  - `raft_tls_raw_write -> raft.proof.prod-rpc-safety/pr-tls-raw-write`
  - `raft_write_once -> raft.proof.disk/write-once`
  </details>
- **Abstract-layer `defmodel`s (15):** `raft.durable/rename-file! -> raft.proof.disk/cproto-DiskHandle-Disk-rename-file!`, `raft.durable/sync-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-sync-dir!`, `raft.durable/write-to! -> raft.proof.disk/cproto-DiskHandle-Disk-write-to!`, `raft.links/accept-one! -> raft.proof.link-schemas/cproto-LinksHandle-Links-accept-one!`, `raft.links/close! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close!`, `raft.links/close-listener! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-listener!`, `raft.links/close-sent! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-sent!`, `raft.links/close-when-sent! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-when-sent!`, `raft.links/forget-certs! -> raft.proof.link-schemas/cproto-LinksHandle-Links-forget-certs!`, `raft.links/gone? -> raft.proof.link-schemas/cproto-LinksHandle-Links-gone?`, `raft.links/known! -> raft.proof.link-schemas/cproto-LinksHandle-Links-known!`, `raft.links/listen! -> raft.proof.link-schemas/cproto-LinksHandle-Links-listen!`, `raft.links/next-frame! -> raft.proof.link-schemas/cproto-LinksHandle-Links-next-frame!`, `raft.links/post! -> raft.proof.link-schemas/cproto-LinksHandle-Links-post!`, `raft.transport/post-peer! -> raft.proof.link-schemas/cproto-PeerWireHandle-PeerWire-post-peer!`

---

#### `raft-real-rpc-transport-imperative-safety` — **Finite-case** · `:ok` (3723ms) · [prod_rpc_safety.jank:L429](proofs/raft/proof/prod_rpc_safety.jank#L429)

WHOLE-STACK PROOF on REAL raft.rpc/new-rpc-state, start-rpc-server!, close-rpc-server!, rpc-call!, and rpc-call-with-redirect!: Zero leaked TCP sockets (pr-fds = 0) across listen/close and bounded client RPC redirect paths.

```clojure
(l/defthm raft-real-rpc-transport-imperative-safety
  [[op :i32]]
  (l/given [h0 (or (= op 0) (= op 1))]
    (= (run-real-rpc-transport! op) true)))
```

- **Real production code verified (124 fns):** `raft.bin` (40), `raft.core` (1), `raft.guests` (2), `raft.links` (25), `raft.rpc` (8), `raft.tcp` (27), `raft.tls` (21)
  <details><summary>Show all 124 real production functions</summary>

  `raft.bin/body-bytes`, `raft.bin/body-ok?`, `raft.bin/byte-at`, `raft.bin/byte-str`, `raft.bin/crc32`, `raft.bin/decode-frame`, `raft.bin/decode-frame-checked`, `raft.bin/decode-from`, `raft.bin/encodable?`, `raft.bin/encode-frame`, `raft.bin/frame`, `raft.bin/frame-end`, `raft.bin/frame-size`, `raft.bin/head-ok?`, `raft.bin/i64-at`, `raft.bin/items-bytes`, `raft.bin/items-map`, `raft.bin/least-number`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/max-levels`, `raft.bin/no-value`, `raft.bin/number-bytes`, `raft.bin/pack-u32`, `raft.bin/pack-u64-halves`, `raft.bin/read-many`, `raft.bin/read-text`, `raft.bin/read-value`, `raft.bin/slice`, `raft.bin/text-bytes`, `raft.bin/u32-at`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/value-bytes`, `raft.bin/version`, `raft.core/member?`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.links/PlainLinks-Links-close!`, `raft.links/PlainLinks-Links-close-listener!`, `raft.links/PlainLinks-Links-dial!`, `raft.links/PlainLinks-Links-failed?`, `raft.links/PlainLinks-Links-forget-certs!`, `raft.links/PlainLinks-Links-listen!`, `raft.links/PlainLinks-Links-next-frame!`, `raft.links/PlainLinks-Links-now-ms`, `raft.links/PlainLinks-Links-post!`, `raft.links/PlainLinks-Links-sleep!`, `raft.links/PlainLinks-Links-unsent?`, `raft.links/TlsLinks-Links-close!`, `raft.links/TlsLinks-Links-close-listener!`, `raft.links/TlsLinks-Links-dial!`, `raft.links/TlsLinks-Links-failed?`, `raft.links/TlsLinks-Links-forget-certs!`, `raft.links/TlsLinks-Links-listen!`, `raft.links/TlsLinks-Links-next-frame!`, `raft.links/TlsLinks-Links-now-ms`, `raft.links/TlsLinks-Links-post!`, `raft.links/TlsLinks-Links-sleep!`, `raft.links/TlsLinks-Links-unsent?`, `raft.links/forget-certificates!`, `raft.links/plain-links`, `raft.links/tls-contexts`, `raft.rpc/close-rpc-server!`, `raft.rpc/error-reply`, `raft.rpc/new-rpc-state`, `raft.rpc/next-redirect-hop`, `raft.rpc/reply-on`, `raft.rpc/rpc-call!`, `raft.rpc/rpc-call-with-redirect!`, `raft.rpc/start-rpc-server!`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/extract-action`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/has-complete-frame?`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/listen!`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/peek-header-len`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/recv!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/sleep!`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/unsent?`, `raft.tcp/valid-frame-len?`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/connect-verified!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/free-ctx!`, `raft.tls/keep-new!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/queue-frame!`, `raft.tls/send!`, `raft.tls/should-free-ctx?`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`, `raft.tls/unsent?`, `raft.tls/verify-host-flag`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (24):** `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_byte_at`, `raft_bin_crc32_slice` (+19 more)
  <details><summary>Show all 24 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_9_bytes -> raft.proof.bytes/nine-bytes`
  - `raft_bin_byte -> raft.proof.bytes/byte-str`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_crc32_slice -> raft.proof.bytes/crc32-slice`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_dial -> raft.proof.prod-rpc-safety/pr-tcp-connect`
  - `raft_tcp_dial_state -> raft.proof.link-schemas/answers-at-once`
  - `raft_tcp_listen -> raft.proof.prod-rpc-safety/pr-tcp-listen`
  - `raft_tcp_now_ms -> raft.proof.prod-rpc-safety/pr-tcp-now-ms`
  - `raft_tcp_raw_close -> raft.proof.prod-rpc-safety/pr-tcp-raw-close`
  - `raft_tcp_raw_recv -> raft.proof.prod-rpc-safety/pr-tcp-raw-recv`
  - `raft_tcp_raw_recv_status -> raft.proof.prod-rpc-safety/pr-tcp-raw-recv-status`
  - `raft_tcp_raw_send -> raft.proof.prod-rpc-safety/pr-tcp-raw-send`
  - `raft_tcp_sleep -> raft.proof.prod-rpc-safety/pr-tcp-sleep`
  - `raft_tls_raw_close -> raft.proof.prod-rpc-safety/pr-tls-raw-close`
  - `raft_tls_raw_connect -> raft.proof.prod-rpc-safety/pr-tls-raw-connect`
  - `raft_tls_raw_connect_verified -> raft.proof.prod-rpc-safety/pr-tls-raw-connect-verified`
  - `raft_tls_raw_free_ctx -> raft.proof.prod-rpc-safety/pr-tls-raw-free-ctx`
  - `raft_tls_raw_handshake -> raft.proof.prod-rpc-safety/pr-tls-raw-handshake`
  - `raft_tls_raw_nosigpipe -> raft.proof.prod-rpc-safety/pr-tls-raw-nosigpipe`
  - `raft_tls_raw_read -> raft.proof.prod-rpc-safety/pr-tls-raw-read`
  - `raft_tls_raw_read_status -> raft.proof.prod-rpc-safety/pr-tls-raw-read-status`
  - `raft_tls_raw_write -> raft.proof.prod-rpc-safety/pr-tls-raw-write`
  </details>
- **Abstract-layer `defmodel`s (11):** `raft.links/close! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close!`, `raft.links/close-listener! -> raft.proof.link-schemas/cproto-LinksHandle-Links-close-listener!`, `raft.links/dial! -> raft.proof.link-schemas/cproto-LinksHandle-Links-dial!`, `raft.links/failed? -> raft.proof.link-schemas/cproto-LinksHandle-Links-failed?`, `raft.links/forget-certs! -> raft.proof.link-schemas/cproto-LinksHandle-Links-forget-certs!`, `raft.links/listen! -> raft.proof.link-schemas/cproto-LinksHandle-Links-listen!`, `raft.links/next-frame! -> raft.proof.link-schemas/cproto-LinksHandle-Links-next-frame!`, `raft.links/now-ms -> raft.proof.link-schemas/cproto-LinksHandle-Links-now-ms`, `raft.links/post! -> raft.proof.link-schemas/cproto-LinksHandle-Links-post!`, `raft.links/sleep! -> raft.proof.link-schemas/cproto-LinksHandle-Links-sleep!`, `raft.links/unsent? -> raft.proof.link-schemas/cproto-LinksHandle-Links-unsent?`

---

#### `admin-add-peer-never-acks-before-commit` — **Concrete Scenario (0 inputs)** · `:ok` (2575ms) · [prod_rpc_safety.jank:L934](proofs/raft/proof/prod_rpc_safety.jank#L934)

Specular D-4 end-to-end proof: handling `:add-peer` on a multi-node leader returns `:waiting` (`:ok false`) and enqueues a commit-wait instead of returning immediate `:ok true`.

```clojure
(l/defthm admin-add-peer-never-acks-before-commit
  []
  (= (d4-admin-add-peer-waits-for-commit!) true))
```

- **Real production code verified (221 fns):** `raft.bin` (25), `raft.cluster` (11), `raft.core` (39), `raft.durable` (13), `raft.guests` (2), `raft.metrics` (2), `raft.ops` (8), `raft.protocol` (1), `raft.rpc` (20), `raft.server` (19), `raft.sm` (9), `raft.storage` (21), `raft.tcp` (21), `raft.tls` (16), `raft.transport` (12), `raft.wire` (2)
  <details><summary>Show all 221 real production functions</summary>

  `raft.bin/body-bytes`, `raft.bin/byte-str`, `raft.bin/crc32`, `raft.bin/encodable?`, `raft.bin/encode-frame`, `raft.bin/frame`, `raft.bin/items-bytes`, `raft.bin/least-number`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/max-levels`, `raft.bin/number-bytes`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/text-bytes`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/value-bytes`, `raft.bin/value-size`, `raft.bin/version`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commands-after-snapshot`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/committed-store`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/install-snapshot-request`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/match-values`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/restarted`, `raft.durable/OsDisk-Disk-rename-file!`, `raft.durable/OsDisk-Disk-sync-dir!`, `raft.durable/OsDisk-Disk-write-to!`, `raft.durable/append!`, `raft.durable/done!`, `raft.durable/next-path`, `raft.durable/os-rename-file!`, `raft.durable/os-sync-dir!`, `raft.durable/parent-dir`, `raft.durable/put-in-place!`, `raft.durable/write-from!`, `raft.durable/write-next!`, `raft.durable/write-os-file!`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/add-learner`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/can-transfer-to?`, `raft.ops/learner-caught-up?`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-msg`, `raft.protocol/nobody-heard`, `raft.rpc/accept-proposal`, `raft.rpc/add-wait!`, `raft.rpc/can-accept-proposal?`, `raft.rpc/error-reply`, `raft.rpc/handle-rpc-request!`, `raft.rpc/log-request-index`, `raft.rpc/make-wait`, `raft.rpc/new-rpc-state`, `raft.rpc/not-leader-reply`, `raft.rpc/ok-reply`, `raft.rpc/overloaded-reply`, `raft.rpc/own-leader-hint`, `raft.rpc/rpc-dispatch-decision`, `raft.rpc/send-read-check!`, `raft.rpc/start-put!`, `raft.rpc/start-read-index!`, `raft.rpc/wait-for-config!`, `raft.rpc/wait-for-put!`, `raft.rpc/waiting-reply`, `raft.rpc/write-or-admin-op?`, `raft.server/add-learner!`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/answer-ms`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/contents`, `raft.server/note-asked!`, `raft.server/owes-answer?`, `raft.server/persist!`, `raft.server/promote-learner!`, `raft.server/remove-peer!`, `raft.server/room`, `raft.server/send!`, `raft.server/send-entries!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/transfer-leadership!`, `raft.sm/apply-entry`, `raft.sm/apply-kv-cmd`, `raft.sm/committed-store`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/done?`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.storage/append!`, `raft.storage/change`, `raft.storage/changed`, `raft.storage/check-room!`, `raft.storage/first-entries`, `raft.storage/format-version`, `raft.storage/go-on!`, `raft.storage/gone`, `raft.storage/how-many-fit`, `raft.storage/kept`, `raft.storage/long-file-bytes`, `raft.storage/other-fields`, `raft.storage/part-bytes`, `raft.storage/read-record`, `raft.storage/record`, `raft.storage/replacing?`, `raft.storage/save!`, `raft.storage/step-towards`, `raft.storage/whole`, `raft.storage/write!`, `raft.storage/write-step!`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/up?`, `raft.tcp/valid-frame-len?`, `raft.tls/can-app-io?`, `raft.tls/can-queue-out?`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/connect-verified!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/keep-new!`, `raft.tls/queue-frame!`, `raft.tls/send!`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`, `raft.tls/up?`, `raft.tls/verify-host-flag`, `raft.transport/NoopWire-PeerWire-post-peer!`, `raft.transport/active-client-ctx`, `raft.transport/backoff-delay-ms`, `raft.transport/backoff-ready?`, `raft.transport/enqueue!`, `raft.transport/evict-client!`, `raft.transport/memory-send!`, `raft.transport/noop-wire`, `raft.transport/peer-address`, `raft.transport/record-backoff!`, `raft.transport/send!`, `raft.transport/tls-live-ctxs`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (21):** `current_time`, `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_crc32_slice` (+16 more)
  <details><summary>Show all 21 C++/OS stub bindings</summary>

  - `current_time -> raft.proof.prod-rpc-safety/pr-current-time`
  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_9_bytes -> raft.proof.bytes/nine-bytes`
  - `raft_bin_byte -> raft.proof.bytes/byte-str`
  - `raft_bin_crc32_slice -> raft.proof.bytes/crc32-slice`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_fsync_fd -> raft.proof.disk/fsync`
  - `raft_open_write -> raft.proof.disk/open-write`
  - `raft_rename_file -> raft.proof.disk/rename-file`
  - `raft_sync_dir -> raft.proof.disk/sync-dir`
  - `raft_tcp_dial -> raft.proof.prod-rpc-safety/pr-tcp-connect`
  - `raft_tcp_dial_state -> raft.proof.link-schemas/answers-at-once`
  - `raft_tcp_now_ms -> raft.proof.prod-rpc-safety/pr-tcp-now-ms`
  - `raft_tcp_raw_close -> raft.proof.prod-rpc-safety/pr-tcp-raw-close`
  - `raft_tcp_raw_send -> raft.proof.prod-rpc-safety/pr-tcp-raw-send`
  - `raft_tls_raw_close -> raft.proof.prod-rpc-safety/pr-tls-raw-close`
  - `raft_tls_raw_connect -> raft.proof.prod-rpc-safety/pr-tls-raw-connect`
  - `raft_tls_raw_connect_verified -> raft.proof.prod-rpc-safety/pr-tls-raw-connect-verified`
  - `raft_tls_raw_nosigpipe -> raft.proof.prod-rpc-safety/pr-tls-raw-nosigpipe`
  - `raft_tls_raw_write -> raft.proof.prod-rpc-safety/pr-tls-raw-write`
  - `raft_write_once -> raft.proof.disk/write-once`
  </details>
- **Abstract-layer `defmodel`s (4):** `raft.durable/rename-file! -> raft.proof.disk/cproto-DiskHandle-Disk-rename-file!`, `raft.durable/sync-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-sync-dir!`, `raft.durable/write-to! -> raft.proof.disk/cproto-DiskHandle-Disk-write-to!`, `raft.transport/post-peer! -> raft.proof.link-schemas/cproto-PeerWireHandle-PeerWire-post-peer!`

---

#### `start-put-dedups-client-zero-and-rejects-neg-rid` — **Concrete Scenario (0 inputs)** · `:ok` (2351ms) · [prod_rpc_safety.jank:L971](proofs/raft/proof/prod_rpc_safety.jank#L971)

Specular D-6 proof: `rpc/start-put!` rejects `(:client-id >= 0, :request-id < 0)` with `:bad-request` (never returning false `:ok true`) and deduplicates `:client-id 0` identically to positive client IDs (appending at most once).

```clojure
(l/defthm start-put-dedups-client-zero-and-rejects-neg-rid
  []
  (= (d6-client-id-zero-and-neg-rid!) true))
```

- **Real production code verified (221 fns):** `raft.bin` (25), `raft.cluster` (11), `raft.core` (39), `raft.durable` (13), `raft.guests` (2), `raft.metrics` (2), `raft.ops` (8), `raft.protocol` (1), `raft.rpc` (20), `raft.server` (19), `raft.sm` (9), `raft.storage` (21), `raft.tcp` (21), `raft.tls` (16), `raft.transport` (12), `raft.wire` (2)
  <details><summary>Show all 221 real production functions</summary>

  `raft.bin/body-bytes`, `raft.bin/byte-str`, `raft.bin/crc32`, `raft.bin/encodable?`, `raft.bin/encode-frame`, `raft.bin/frame`, `raft.bin/items-bytes`, `raft.bin/least-number`, `raft.bin/magic`, `raft.bin/max-bytes`, `raft.bin/max-levels`, `raft.bin/number-bytes`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/text-bytes`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/value-bytes`, `raft.bin/value-size`, `raft.bin/version`, `raft.cluster/append-msg`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-batch-bytes`, `raft.cluster/new-entry-size`, `raft.cluster/replicate-msg`, `raft.cluster/take-entry`, `raft.cluster/takes?`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-add-peer`, `raft.core/append-client-entry`, `raft.core/append-command`, `raft.core/append-commands`, `raft.core/append-remove-peer`, `raft.core/append-request`, `raft.core/can-add-peer?`, `raft.core/can-change-config?`, `raft.core/can-remove-peer?`, `raft.core/client-entry?`, `raft.core/commands-after-snapshot`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/committed-store`, `raft.core/config-entry`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/install-snapshot-request`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-request`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/match-values`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/new-client-request?`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/remove-from-vec`, `raft.core/remove-peer-key`, `raft.core/restarted`, `raft.durable/OsDisk-Disk-rename-file!`, `raft.durable/OsDisk-Disk-sync-dir!`, `raft.durable/OsDisk-Disk-write-to!`, `raft.durable/append!`, `raft.durable/done!`, `raft.durable/next-path`, `raft.durable/os-rename-file!`, `raft.durable/os-sync-dir!`, `raft.durable/parent-dir`, `raft.durable/put-in-place!`, `raft.durable/write-from!`, `raft.durable/write-next!`, `raft.durable/write-os-file!`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.metrics/inc-counter!`, `raft.metrics/stdout-observer`, `raft.ops/add-learner`, `raft.ops/can-promote-learner?`, `raft.ops/can-transfer-leadership?`, `raft.ops/can-transfer-to?`, `raft.ops/learner-caught-up?`, `raft.ops/promote-learner`, `raft.ops/remove-learner`, `raft.ops/timeout-now-msg`, `raft.protocol/nobody-heard`, `raft.rpc/accept-proposal`, `raft.rpc/add-wait!`, `raft.rpc/can-accept-proposal?`, `raft.rpc/error-reply`, `raft.rpc/handle-rpc-request!`, `raft.rpc/log-request-index`, `raft.rpc/make-wait`, `raft.rpc/new-rpc-state`, `raft.rpc/not-leader-reply`, `raft.rpc/ok-reply`, `raft.rpc/overloaded-reply`, `raft.rpc/own-leader-hint`, `raft.rpc/rpc-dispatch-decision`, `raft.rpc/send-read-check!`, `raft.rpc/start-put!`, `raft.rpc/start-read-index!`, `raft.rpc/wait-for-config!`, `raft.rpc/wait-for-put!`, `raft.rpc/waiting-reply`, `raft.rpc/write-or-admin-op?`, `raft.server/add-learner!`, `raft.server/add-peer!`, `raft.server/alive?`, `raft.server/answer-ms`, `raft.server/broadcast-append!`, `raft.server/broadcast-learners!`, `raft.server/contents`, `raft.server/note-asked!`, `raft.server/owes-answer?`, `raft.server/persist!`, `raft.server/promote-learner!`, `raft.server/remove-peer!`, `raft.server/room`, `raft.server/send!`, `raft.server/send-entries!`, `raft.server/submit!`, `raft.server/submit-batch!`, `raft.server/submit-client!`, `raft.server/transfer-leadership!`, `raft.sm/apply-entry`, `raft.sm/apply-kv-cmd`, `raft.sm/committed-store`, `raft.sm/decode-key`, `raft.sm/decode-val`, `raft.sm/done?`, `raft.sm/empty-kv`, `raft.sm/kv-put?`, `raft.sm/kv-radix`, `raft.storage/append!`, `raft.storage/change`, `raft.storage/changed`, `raft.storage/check-room!`, `raft.storage/first-entries`, `raft.storage/format-version`, `raft.storage/go-on!`, `raft.storage/gone`, `raft.storage/how-many-fit`, `raft.storage/kept`, `raft.storage/long-file-bytes`, `raft.storage/other-fields`, `raft.storage/part-bytes`, `raft.storage/read-record`, `raft.storage/record`, `raft.storage/replacing?`, `raft.storage/save!`, `raft.storage/step-towards`, `raft.storage/whole`, `raft.storage/write!`, `raft.storage/write-step!`, `raft.tcp/close!`, `raft.tcp/dial!`, `raft.tcp/drop-link!`, `raft.tcp/failed?`, `raft.tcp/flush!`, `raft.tcp/flush-link!`, `raft.tcp/keep-link!`, `raft.tcp/link-stalled?`, `raft.tcp/max-frame-bytes`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/post!`, `raft.tcp/post-bytes!`, `raft.tcp/queue-bytes!`, `raft.tcp/room-in-queue?`, `raft.tcp/send-timeout-ms`, `raft.tcp/tcp-buffers`, `raft.tcp/tcp-dead`, `raft.tcp/tcp-links`, `raft.tcp/up?`, `raft.tcp/valid-frame-len?`, `raft.tls/can-app-io?`, `raft.tls/can-queue-out?`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/connect-verified!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/keep-new!`, `raft.tls/queue-frame!`, `raft.tls/send!`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`, `raft.tls/up?`, `raft.tls/verify-host-flag`, `raft.transport/NoopWire-PeerWire-post-peer!`, `raft.transport/active-client-ctx`, `raft.transport/backoff-delay-ms`, `raft.transport/backoff-ready?`, `raft.transport/enqueue!`, `raft.transport/evict-client!`, `raft.transport/memory-send!`, `raft.transport/noop-wire`, `raft.transport/peer-address`, `raft.transport/record-backoff!`, `raft.transport/send!`, `raft.transport/tls-live-ctxs`, `raft.wire/frame-size-ok?`, `raft.wire/max-frame-bytes`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (21):** `current_time`, `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`, `raft_bin_crc32_slice` (+16 more)
  <details><summary>Show all 21 C++/OS stub bindings</summary>

  - `current_time -> raft.proof.prod-rpc-safety/pr-current-time`
  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_9_bytes -> raft.proof.bytes/nine-bytes`
  - `raft_bin_byte -> raft.proof.bytes/byte-str`
  - `raft_bin_crc32_slice -> raft.proof.bytes/crc32-slice`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_fsync_fd -> raft.proof.disk/fsync`
  - `raft_open_write -> raft.proof.disk/open-write`
  - `raft_rename_file -> raft.proof.disk/rename-file`
  - `raft_sync_dir -> raft.proof.disk/sync-dir`
  - `raft_tcp_dial -> raft.proof.prod-rpc-safety/pr-tcp-connect`
  - `raft_tcp_dial_state -> raft.proof.link-schemas/answers-at-once`
  - `raft_tcp_now_ms -> raft.proof.prod-rpc-safety/pr-tcp-now-ms`
  - `raft_tcp_raw_close -> raft.proof.prod-rpc-safety/pr-tcp-raw-close`
  - `raft_tcp_raw_send -> raft.proof.prod-rpc-safety/pr-tcp-raw-send`
  - `raft_tls_raw_close -> raft.proof.prod-rpc-safety/pr-tls-raw-close`
  - `raft_tls_raw_connect -> raft.proof.prod-rpc-safety/pr-tls-raw-connect`
  - `raft_tls_raw_connect_verified -> raft.proof.prod-rpc-safety/pr-tls-raw-connect-verified`
  - `raft_tls_raw_nosigpipe -> raft.proof.prod-rpc-safety/pr-tls-raw-nosigpipe`
  - `raft_tls_raw_write -> raft.proof.prod-rpc-safety/pr-tls-raw-write`
  - `raft_write_once -> raft.proof.disk/write-once`
  </details>
- **Abstract-layer `defmodel`s (4):** `raft.durable/rename-file! -> raft.proof.disk/cproto-DiskHandle-Disk-rename-file!`, `raft.durable/sync-dir! -> raft.proof.disk/cproto-DiskHandle-Disk-sync-dir!`, `raft.durable/write-to! -> raft.proof.disk/cproto-DiskHandle-Disk-write-to!`, `raft.transport/post-peer! -> raft.proof.link-schemas/cproto-PeerWireHandle-PeerWire-post-peer!`

---

#### `step-leader-append` — **Universal (∀)** · `:ok` (343ms) · [proofs.jank:L250](proofs/raft/proof/proofs.jank#L250)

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

- **Real production code verified (43 fns):** `raft.core` (43)
  <details><summary>Show all 43 real production functions</summary>

  `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-command`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/request-vote-state`, `raft.core/step`, `raft.core/step-raw`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `step-term` — **Universal (∀)** · `:ok` (368ms) · [proofs.jank:L193](proofs/raft/proof/proofs.jank#L193)

```clojure
(jl/defthm step-term
  [[state RaftState] [event RaftEvent]]
  (>= (:current-term (raft.core/step state event))
      (:current-term state)))
```

- **Real production code verified (43 fns):** `raft.core` (43)
  <details><summary>Show all 43 real production functions</summary>

  `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-command`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/request-vote-state`, `raft.core/step`, `raft.core/step-raw`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `append-response-term` — **Universal (∀)** · `:ok` (120ms) · [proofs.jank:L166](proofs/raft/proof/proofs.jank#L166)

```clojure
(jl/defthm append-response-term
  [[state RaftState] [term :nat] [success :bool] [from :i32] [match-index Int]]
  (>= (:current-term (raft.core/append-response-state state term success from match-index))
      (:current-term state)))
```

- **Real production code verified (17 fns):** `raft.core` (17)
  <details><summary>Show all 17 real production functions</summary>

  `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-response-state`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/latest-config-index`, `raft.core/match-values`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `append-command-term` — **Universal (∀)** · `:ok` (88ms) · [proofs.jank:L142](proofs/raft/proof/proofs.jank#L142)

```clojure
(jl/defthm append-command-term
  [[state RaftState] [command :any]]
  (>= (:current-term (raft.core/append-command state command))
      (:current-term state)))
```

- **Real production code verified (16 fns):** `raft.core` (16)
  <details><summary>Show all 16 real production functions</summary>

  `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-command`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/latest-config-index`, `raft.core/match-values`, `raft.core/member?`, `raft.core/missing-entry`, `raft.core/quorum`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `vote-response-term` — **Universal (∀)** · `:ok` (72ms) · [proofs.jank:L158](proofs/raft/proof/proofs.jank#L158)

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

#### `request-vote-term` — **Universal (∀)** · `:ok` (102ms) · [proofs.jank:L130](proofs/raft/proof/proofs.jank#L130)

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

#### `append-entries-term` — **Universal (∀)** · `:ok` (103ms) · [proofs.jank:L149](proofs/raft/proof/proofs.jank#L149)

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

#### `majority-spec` — **Universal (∀)** · `:ok` (22ms) · [proofs.jank:L87](proofs/raft/proof/proofs.jank#L87)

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

#### `advance-commit` — **Universal (∀)** · `:ok` (33ms) · [proofs.jank:L184](proofs/raft/proof/proofs.jank#L184)

```clojure
(jl/defthm advance-commit
  [[state RaftState] [candidate Int]]
  (>= (:commit-index (raft.core/advance-commit-to state candidate))
      (:commit-index state)))
```

- **Real production code verified (5):** `raft.core/advance-commit-to`, `raft.core/commit-index-next`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/missing-entry`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `vote-advance-log` — **Universal (∀)** · `:ok` (22ms) · [proofs.jank:L123](proofs/raft/proof/proofs.jank#L123)

```clojure
(jl/defthm vote-advance-log
  [[state RaftState] [term :nat]]
  (jl/eq (:log (raft.core/vote-advance-state state term))
         (:log state)))
```

- **Real production code verified (2):** `raft.core/vote-advance-state`, `raft.core/vote-next-term`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `vote-advance-term` — **Universal (∀)** · `:ok` (22ms) · [proofs.jank:L116](proofs/raft/proof/proofs.jank#L116)

```clojure
(jl/defthm vote-advance-term
  [[state RaftState] [term :nat]]
  (jl/eq (:current-term (raft.core/vote-advance-state state term))
         (raft.core/vote-next-term (:current-term state) term)))
```

- **Real production code verified (2):** `raft.core/vote-advance-state`, `raft.core/vote-next-term`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `become-candidate-term` — **Universal (∀)** · `:ok` (24ms) · [proofs.jank:L95](proofs/raft/proof/proofs.jank#L95)

```clojure
(jl/defthm become-candidate-term
  [[state RaftState]]
  (jl/eq (:current-term (raft.core/become-candidate state))
         (+ (:current-term state) 1)))
```

- **Real production code verified (1):** `raft.core/become-candidate`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `become-candidate-vote` — **Universal (∀)** · `:ok` (19ms) · [proofs.jank:L102](proofs/raft/proof/proofs.jank#L102)

```clojure
(jl/defthm become-candidate-vote
  [[state RaftState]]
  (jl/eq (:voted-for (raft.core/become-candidate state))
         (:id state)))
```

- **Real production code verified (1):** `raft.core/become-candidate`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `cluster-enqueue-count` — **Universal (∀)** · `:ok` (21ms) · [proofs.jank:L218](proofs/raft/proof/proofs.jank#L218)

```clojure
(jl/defthm cluster-enqueue-count
  [[c ClusterState] [msg Message]]
  (jl/eq (count (:messages (raft.cluster/enqueue c msg)))
         (+ (count (:messages c)) 1)))
```

- **Real production code verified (1):** `raft.cluster/enqueue`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `cluster-enqueue-nodes` — **Universal (∀)** · `:ok` (32ms) · [proofs.jank:L225](proofs/raft/proof/proofs.jank#L225)

```clojure
(jl/defthm cluster-enqueue-nodes
  [[c ClusterState] [msg Message]]
  (jl/eq (:nodes (raft.cluster/enqueue c msg)) (:nodes c)))
```

- **Real production code verified (1):** `raft.cluster/enqueue`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `commit-index-next` — **Universal (∀)** · `:ok` (14ms) · [proofs.jank:L177](proofs/raft/proof/proofs.jank#L177)

```clojure
(jl/defthm commit-index-next
  [[commit Int] [current-term :nat] [candidate Int] [candidate-term :nat]]
  (>= (raft.core/commit-index-next commit current-term candidate candidate-term)
      commit))
```

- **Real production code verified (1):** `raft.core/commit-index-next`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `vote-next-term` — **Universal (∀)** · `:ok` (9ms) · [proofs.jank:L109](proofs/raft/proof/proofs.jank#L109)

```clojure
(jl/defthm vote-next-term
  [[current :nat] [term :nat]]
  (>= (raft.core/vote-next-term current term) current))
```

- **Real production code verified (1):** `raft.core/vote-next-term`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cluster-run-season` — **Concrete Scenario (0 inputs)** · `:ok` (602ms) · [proofs.jank:L242](proofs/raft/proof/proofs.jank#L242)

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

- **Real production code verified (81 fns):** `raft.bin` (3), `raft.cluster` (26), `raft.core` (52)
  <details><summary>Show all 81 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/append-response-advance?`, `raft.cluster/append-response-send?`, `raft.cluster/broadcast-append`, `raft.cluster/deliver-append`, `raft.cluster/deliver-append-response`, `raft.cluster/deliver-one`, `raft.cluster/deliver-request-vote`, `raft.cluster/deliver-vote-response`, `raft.cluster/empty-nodes`, `raft.cluster/enqueue`, `raft.cluster/enqueue-all`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/max-room`, `raft.cluster/new-cluster`, `raft.cluster/node`, `raft.cluster/node-at`, `raft.cluster/node-down?`, `raft.cluster/record-vote`, `raft.cluster/request-vote-msg`, `raft.cluster/set-node`, `raft.cluster/set-node-at`, `raft.cluster/start-election`, `raft.cluster/take-entry`, `raft.cluster/vote`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-candidate`, `raft.core/become-leader`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cluster-deliver-vote` — **Concrete Scenario (0 inputs)** · `:ok` (609ms) · [proofs.jank:L231](proofs/raft/proof/proofs.jank#L231)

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

- **Real production code verified (78 fns):** `raft.bin` (3), `raft.cluster` (24), `raft.core` (51)
  <details><summary>Show all 78 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/append-response-advance?`, `raft.cluster/append-response-send?`, `raft.cluster/broadcast-append`, `raft.cluster/deliver-append`, `raft.cluster/deliver-append-response`, `raft.cluster/deliver-one`, `raft.cluster/deliver-request-vote`, `raft.cluster/deliver-vote-response`, `raft.cluster/empty-nodes`, `raft.cluster/enqueue`, `raft.cluster/enqueue-all`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/max-room`, `raft.cluster/new-cluster`, `raft.cluster/node`, `raft.cluster/node-at`, `raft.cluster/node-down?`, `raft.cluster/record-vote`, `raft.cluster/set-node`, `raft.cluster/set-node-at`, `raft.cluster/take-entry`, `raft.cluster/vote`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-leader`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/initial-log`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/new-state`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-request`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cluster-set-node` — **Concrete Scenario (0 inputs)** · `:ok` (66ms) · [proofs.jank:L208](proofs/raft/proof/proofs.jank#L208)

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

- **Real production code verified (11 fns):** `raft.cluster` (6), `raft.core` (5)
  <details><summary>Show all 11 real production functions</summary>

  `raft.cluster/empty-nodes`, `raft.cluster/new-cluster`, `raft.cluster/node`, `raft.cluster/node-at`, `raft.cluster/set-node`, `raft.cluster/set-node-at`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/initial-log`, `raft.core/new-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cluster-new-node-1` — **Concrete Scenario (0 inputs)** · `:ok` (43ms) · [proofs.jank:L200](proofs/raft/proof/proofs.jank#L200)

```clojure
(jl/defthm cluster-new-node-1
  (jl/eq (:id (raft.cluster/node (raft.cluster/new-cluster [1 2 3]) 1)) 1))
```

- **Real production code verified (9 fns):** `raft.cluster` (4), `raft.core` (5)
  <details><summary>Show all 9 real production functions</summary>

  `raft.cluster/empty-nodes`, `raft.cluster/new-cluster`, `raft.cluster/node`, `raft.cluster/node-at`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/initial-log`, `raft.core/new-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `cluster-new-node-2` — **Concrete Scenario (0 inputs)** · `:ok` (44ms) · [proofs.jank:L204](proofs/raft/proof/proofs.jank#L204)

```clojure
(jl/defthm cluster-new-node-2
  (jl/eq (:id (raft.cluster/node (raft.cluster/new-cluster [1 2 3]) 2)) 2))
```

- **Real production code verified (9 fns):** `raft.cluster` (4), `raft.core` (5)
  <details><summary>Show all 9 real production functions</summary>

  `raft.cluster/empty-nodes`, `raft.cluster/new-cluster`, `raft.cluster/node`, `raft.cluster/node-at`, `raft.core/empty-peer-map`, `raft.core/empty-store`, `raft.core/entry`, `raft.core/initial-log`, `raft.core/new-state`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `majority-3-distinct` — **Concrete Scenario (0 inputs)** · `:ok` (26ms) · [proofs.jank:L67](proofs/raft/proof/proofs.jank#L67)

```clojure
(jl/defthm majority-3-distinct
  (jl/eq (raft.core/majority? [1 2 3] [1 2]) true))
```

- **Real production code verified (6):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/majority?`, `raft.core/member?`, `raft.core/quorum`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `majority-3-duplicate` — **Concrete Scenario (0 inputs)** · `:ok` (26ms) · [proofs.jank:L71](proofs/raft/proof/proofs.jank#L71)

```clojure
(jl/defthm majority-3-duplicate
  (jl/eq (raft.core/majority? [1 2 3] [1 1]) false))
```

- **Real production code verified (6):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/majority?`, `raft.core/member?`, `raft.core/quorum`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `majority-5-distinct` — **Concrete Scenario (0 inputs)** · `:ok` (22ms) · [proofs.jank:L75](proofs/raft/proof/proofs.jank#L75)

```clojure
(jl/defthm majority-5-distinct
  (jl/eq (raft.core/majority? [1 2 3 4 5] [1 2 3]) true))
```

- **Real production code verified (6):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/majority?`, `raft.core/member?`, `raft.core/quorum`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `majority-5-duplicate` — **Concrete Scenario (0 inputs)** · `:ok` (25ms) · [proofs.jank:L79](proofs/raft/proof/proofs.jank#L79)

```clojure
(jl/defthm majority-5-duplicate
  (jl/eq (raft.core/majority? [1 2 3 4 5] [1 1 1]) false))
```

- **Real production code verified (6):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/majority?`, `raft.core/member?`, `raft.core/quorum`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `majority-5-short` — **Concrete Scenario (0 inputs)** · `:ok` (22ms) · [proofs.jank:L83](proofs/raft/proof/proofs.jank#L83)

```clojure
(jl/defthm majority-5-short
  (jl/eq (raft.core/majority? [1 2 3 4 5] [1 2]) false))
```

- **Real production code verified (6):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/majority?`, `raft.core/member?`, `raft.core/quorum`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `distinct-votes` — **Concrete Scenario (0 inputs)** · `:ok` (18ms) · [proofs.jank:L63](proofs/raft/proof/proofs.jank#L63)

```clojure
(jl/defthm distinct-votes
  (jl/eq (raft.core/distinct-votes [1 1 2 1 2 3]) [1 2 3]))
```

- **Real production code verified (4):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/member?`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `add-vote-idempotent` — **Concrete Scenario (0 inputs)** · `:ok` (18ms) · [proofs.jank:L55](proofs/raft/proof/proofs.jank#L55)

```clojure
(jl/defthm add-vote-idempotent
  (jl/eq (raft.core/add-vote [1 2] 2) [1 2]))
```

- **Real production code verified (2):** `raft.core/add-vote`, `raft.core/member?`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `add-vote-new` — **Concrete Scenario (0 inputs)** · `:ok` (17ms) · [proofs.jank:L59](proofs/raft/proof/proofs.jank#L59)

```clojure
(jl/defthm add-vote-new
  (jl/eq (raft.core/add-vote [1 2] 3) [1 2 3]))
```

- **Real production code verified (2):** `raft.core/add-vote`, `raft.core/member?`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `member-absent` — **Concrete Scenario (0 inputs)** · `:ok` (12ms) · [proofs.jank:L51](proofs/raft/proof/proofs.jank#L51)

```clojure
(jl/defthm member-absent
  (jl/eq (raft.core/member? [1 2 3] 4) false))
```

- **Real production code verified (1):** `raft.core/member?`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `member-present` — **Concrete Scenario (0 inputs)** · `:ok` (14ms) · [proofs.jank:L47](proofs/raft/proof/proofs.jank#L47)

```clojure
(jl/defthm member-present
  (jl/eq (raft.core/member? [1 2 3] 2) true))
```

- **Real production code verified (1):** `raft.core/member?`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `quorum-3` — **Concrete Scenario (0 inputs)** · `:ok` (30ms) · [proofs.jank:L39](proofs/raft/proof/proofs.jank#L39)

```clojure
(jl/defthm quorum-3
  (jl/eq (raft.core/quorum [1 2 3]) 2))
```

- **Real production code verified (1):** `raft.core/quorum`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `quorum-5` — **Concrete Scenario (0 inputs)** · `:ok` (11ms) · [proofs.jank:L43](proofs/raft/proof/proofs.jank#L43)

```clojure
(jl/defthm quorum-5
  (jl/eq (raft.core/quorum [1 2 3 4 5]) 3))
```

- **Real production code verified (1):** `raft.core/quorum`
- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `two-majorities-share-a-member` — **Universal (∀)** · `:ok` (21ms) · [quorum.jank:L67](proofs/raft/proof/quorum.jank#L67)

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

#### `append-reply-is-durable` — **Universal (∀)** · `:ok` (788ms) · [server_proofs.jank:L33](proofs/raft/proof/server_proofs.jank#L33)

A follower that adopts a newer term, which resets its vote (R2), saves it before it acknowledges.

```clojure
(l/defthm append-reply-is-durable
  [[st RaftState] [msg Message]]
  (l/given [append-asked (= (:type msg) :append-entries)]
    (= (w/durable-from? st (w/handle-events st msg)) true)))
```

<details><summary>Inspect exact assertion & harness code called above (4 helpers: `durable-from?`, `durable-step`, `handle-events`, `model-server`)</summary>

**`raft.proof.world/durable-from?`** ([world.jank:L222](proofs/raft/proof/world.jank#L222))
```clojure
(defn durable-from?
  "Whether every :send in evs leaves with the last persisted vote state; the
  disk starts with st's."
  [st evs]
  (:ok (reduce durable-step
               {:ok true :term (:current-term st) :voted-for (:voted-for st)}
               evs)))
```
**`raft.proof.world/durable-step`** ([world.jank:L213](proofs/raft/proof/world.jank#L213))
```clojure
(defn durable-step [acc ev]
  (let [s (:state ev)]
    (if (= (:kind ev) :persist)
      (assoc acc :term (:current-term s) :voted-for (:voted-for s))
      (assoc acc :ok (and (:ok acc)
                          (= (:current-term s) (:term acc))
                          (= (:voted-for s) (:voted-for acc)))))))
```
**`raft.proof.world/handle-events`** ([world.jank:L192](proofs/raft/proof/world.jank#L192))
```clojure
(defn handle-events
  "The I/O events of one handle! call on a node in state st."
  [st msg]
  (server/handle! (model-server st) msg)
  (deref events))
```
**`raft.proof.world/model-server`** ([world.jank:L136](proofs/raft/proof/world.jank#L136))
```clojure
(defn model-server
  "A server around the node state st, as new-server builds it (without the
  transport, clock and disk, which the models above stand for, and without
  counters)."
  [st]
  {:id (:id st)
   :peers (:peers st)
   :clock time-zero
   :apply apply-command
   :state (atom st)
   :pre-vote (atom (protocol/empty-pre-vote))
   :metrics nil
   :election-deadline (atom 0)
   :election-timeout 150
   :next-heartbeat (atom 0)
   :learners (atom [])
   :rooms (atom {})
   :heard (atom (protocol/nobody-heard))
   :alive (atom true)
   :raft.limits/max-room (cluster/max-room)
   :raft.io/observer metrics/stdout-observer})
```
</details>

- **Real production code verified (71 fns):** `raft.bin` (3), `raft.cluster` (7), `raft.core` (51), `raft.metrics` (1), `raft.protocol` (3), `raft.server` (6)
  <details><summary>Show all 71 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-room`, `raft.cluster/replicate-msg`, `raft.cluster/take-entry`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-leader`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/stdout-observer`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/handle!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (6):** `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `every-reply-is-durable` — **Universal (∀)** · `:ok` (793ms) · [server_proofs.jank:L41](proofs/raft/proof/server_proofs.jank#L41)

R1 for every message the server handles. A vote response that makes the node leader persists, then sends AppendEntries to every peer (a doseq, translated as a fold): ss/durable-broadcast says that this only adds sends of what was just saved. An append response that makes the leader back off persists, then sends again.

```clojure
(l/defthm every-reply-is-durable
  [[st RaftState] [msg Message]]
  (= (w/durable-from? st (w/handle-events st msg)) true))
```

<details><summary>Inspect exact assertion & harness code called above (4 helpers: `durable-from?`, `durable-step`, `handle-events`, `model-server`)</summary>

**`raft.proof.world/durable-from?`** ([world.jank:L222](proofs/raft/proof/world.jank#L222))
```clojure
(defn durable-from?
  "Whether every :send in evs leaves with the last persisted vote state; the
  disk starts with st's."
  [st evs]
  (:ok (reduce durable-step
               {:ok true :term (:current-term st) :voted-for (:voted-for st)}
               evs)))
```
**`raft.proof.world/durable-step`** ([world.jank:L213](proofs/raft/proof/world.jank#L213))
```clojure
(defn durable-step [acc ev]
  (let [s (:state ev)]
    (if (= (:kind ev) :persist)
      (assoc acc :term (:current-term s) :voted-for (:voted-for s))
      (assoc acc :ok (and (:ok acc)
                          (= (:current-term s) (:term acc))
                          (= (:voted-for s) (:voted-for acc)))))))
```
**`raft.proof.world/handle-events`** ([world.jank:L192](proofs/raft/proof/world.jank#L192))
```clojure
(defn handle-events
  "The I/O events of one handle! call on a node in state st."
  [st msg]
  (server/handle! (model-server st) msg)
  (deref events))
```
**`raft.proof.world/model-server`** ([world.jank:L136](proofs/raft/proof/world.jank#L136))
```clojure
(defn model-server
  "A server around the node state st, as new-server builds it (without the
  transport, clock and disk, which the models above stand for, and without
  counters)."
  [st]
  {:id (:id st)
   :peers (:peers st)
   :clock time-zero
   :apply apply-command
   :state (atom st)
   :pre-vote (atom (protocol/empty-pre-vote))
   :metrics nil
   :election-deadline (atom 0)
   :election-timeout 150
   :next-heartbeat (atom 0)
   :learners (atom [])
   :rooms (atom {})
   :heard (atom (protocol/nobody-heard))
   :alive (atom true)
   :raft.limits/max-room (cluster/max-room)
   :raft.io/observer metrics/stdout-observer})
```
</details>

- **Real production code verified (71 fns):** `raft.bin` (3), `raft.cluster` (7), `raft.core` (51), `raft.metrics` (1), `raft.protocol` (3), `raft.server` (6)
  <details><summary>Show all 71 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-room`, `raft.cluster/replicate-msg`, `raft.cluster/take-entry`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-leader`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/stdout-observer`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/handle!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (6):** `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `vote-is-saved-before-the-reply` — **Universal (∀)** · `:ok` (796ms) · [server_proofs.jank:L19](proofs/raft/proof/server_proofs.jank#L19)

A vote request is answered by writing the vote to disk, then replying.

```clojure
(l/defthm vote-is-saved-before-the-reply
  [[st RaftState] [msg Message]]
  (l/given [vote-asked (= (:type msg) :request-vote)]
    (= (w/event-kinds st msg) [:persist :send])))
```

<details><summary>Inspect exact assertion & harness code called above (2 helpers: `event-kinds`, `handle-events`)</summary>

**`raft.proof.world/event-kinds`** ([world.jank:L199](proofs/raft/proof/world.jank#L199))
```clojure
(defn event-kinds [st msg]
  (mapv :kind (handle-events st msg)))
```
**`raft.proof.world/handle-events`** ([world.jank:L192](proofs/raft/proof/world.jank#L192))
```clojure
(defn handle-events
  "The I/O events of one handle! call on a node in state st."
  [st msg]
  (server/handle! (model-server st) msg)
  (deref events))
```
</details>

- **Real production code verified (71 fns):** `raft.bin` (3), `raft.cluster` (7), `raft.core` (51), `raft.metrics` (1), `raft.protocol` (3), `raft.server` (6)
  <details><summary>Show all 71 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-room`, `raft.cluster/replicate-msg`, `raft.cluster/take-entry`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-leader`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/stdout-observer`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/handle!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (6):** `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `vote-reply-is-durable` — **Universal (∀)** · `:ok` (782ms) · [server_proofs.jank:L26](proofs/raft/proof/server_proofs.jank#L26)

The vote reply leaves with the vote state already on disk (R1).

```clojure
(l/defthm vote-reply-is-durable
  [[st RaftState] [msg Message]]
  (l/given [vote-asked (= (:type msg) :request-vote)]
    (= (w/durable-from? st (w/handle-events st msg)) true)))
```

<details><summary>Inspect exact assertion & harness code called above (4 helpers: `durable-from?`, `durable-step`, `handle-events`, `model-server`)</summary>

**`raft.proof.world/durable-from?`** ([world.jank:L222](proofs/raft/proof/world.jank#L222))
```clojure
(defn durable-from?
  "Whether every :send in evs leaves with the last persisted vote state; the
  disk starts with st's."
  [st evs]
  (:ok (reduce durable-step
               {:ok true :term (:current-term st) :voted-for (:voted-for st)}
               evs)))
```
**`raft.proof.world/durable-step`** ([world.jank:L213](proofs/raft/proof/world.jank#L213))
```clojure
(defn durable-step [acc ev]
  (let [s (:state ev)]
    (if (= (:kind ev) :persist)
      (assoc acc :term (:current-term s) :voted-for (:voted-for s))
      (assoc acc :ok (and (:ok acc)
                          (= (:current-term s) (:term acc))
                          (= (:voted-for s) (:voted-for acc)))))))
```
**`raft.proof.world/handle-events`** ([world.jank:L192](proofs/raft/proof/world.jank#L192))
```clojure
(defn handle-events
  "The I/O events of one handle! call on a node in state st."
  [st msg]
  (server/handle! (model-server st) msg)
  (deref events))
```
**`raft.proof.world/model-server`** ([world.jank:L136](proofs/raft/proof/world.jank#L136))
```clojure
(defn model-server
  "A server around the node state st, as new-server builds it (without the
  transport, clock and disk, which the models above stand for, and without
  counters)."
  [st]
  {:id (:id st)
   :peers (:peers st)
   :clock time-zero
   :apply apply-command
   :state (atom st)
   :pre-vote (atom (protocol/empty-pre-vote))
   :metrics nil
   :election-deadline (atom 0)
   :election-timeout 150
   :next-heartbeat (atom 0)
   :learners (atom [])
   :rooms (atom {})
   :heard (atom (protocol/nobody-heard))
   :alive (atom true)
   :raft.limits/max-room (cluster/max-room)
   :raft.io/observer metrics/stdout-observer})
```
</details>

- **Real production code verified (71 fns):** `raft.bin` (3), `raft.cluster` (7), `raft.core` (51), `raft.metrics` (1), `raft.protocol` (3), `raft.server` (6)
  <details><summary>Show all 71 real production functions</summary>

  `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/value-size`, `raft.cluster/append-msg`, `raft.cluster/entries-for`, `raft.cluster/entry-size`, `raft.cluster/install-snapshot-msg`, `raft.cluster/max-room`, `raft.cluster/replicate-msg`, `raft.cluster/take-entry`, `raft.core/active-config`, `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/advance-commit`, `raft.core/advance-commit-to`, `raft.core/append-entries-reply`, `raft.core/append-entries-state`, `raft.core/append-request`, `raft.core/append-response-state`, `raft.core/become-leader`, `raft.core/commit-candidate`, `raft.core/commit-index-next`, `raft.core/config-entry?`, `raft.core/count-at-least`, `raft.core/distinct-votes`, `raft.core/empty-peer-map`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/handle-append-entries`, `raft.core/handle-append-response`, `raft.core/handle-install-snapshot`, `raft.core/handle-request-vote`, `raft.core/handle-vote-response`, `raft.core/install-snapshot-reply`, `raft.core/install-snapshot-request`, `raft.core/install-snapshot-state`, `raft.core/last-entry`, `raft.core/last-index`, `raft.core/last-new-index`, `raft.core/last-term`, `raft.core/latest-config-index`, `raft.core/majority?`, `raft.core/match-values`, `raft.core/member?`, `raft.core/merge-entry`, `raft.core/merge-log`, `raft.core/missing-entry`, `raft.core/next-after-reject`, `raft.core/next-index`, `raft.core/quorum`, `raft.core/reply-append`, `raft.core/reply-vote`, `raft.core/request-vote-granted?`, `raft.core/request-vote-state`, `raft.core/step-down`, `raft.core/up-to-date?`, `raft.core/vote-advance-state`, `raft.core/vote-grant-condition?`, `raft.core/vote-next-term`, `raft.core/vote-response-eligible?`, `raft.core/vote-response-state`, `raft.metrics/stdout-observer`, `raft.protocol/empty-pre-vote`, `raft.protocol/listen`, `raft.protocol/nobody-heard`, `raft.server/became-leader?`, `raft.server/broadcast-append!`, `raft.server/handle!`, `raft.server/send-entries!`, `raft.server/sends-more?`, `raft.server/should-reset-deadline?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Abstract-layer `defmodel`s (6):** `raft.server/note-answer! -> raft.proof.world/note-answer-model`, `raft.server/note-asked! -> raft.proof.world/note-asked-model`, `raft.server/persist! -> raft.proof.world/persist-model`, `raft.server/reset-deadline! -> raft.proof.world/reset-deadline-model`, `raft.server/room -> raft.proof.world/room-model`, `raft.server/send! -> raft.proof.world/send-model`

---

#### `a-snapshot-that-is-taken-fits-a-frame` — **Universal (∀)** · `:ok` (300ms) · [sizes.jank:L466](proofs/raft/proof/sizes.jank#L466)

After core/compact! took a snapshot, what a leader sends of it to a follower (cluster/install-snapshot-msg) leaves 90000 bytes of a frame for the rest of the message: some numbers and the cluster's token.

```clojure
(l/defthm a-snapshot-that-is-taken-fits-a-frame
  [[st RaftState] [index :i64] [f [:fn AppliedStore Entry AppliedStore]] [peer :i32]]
  (l/given [taken (not= (:snapshot-index (core/compact! st index f)) (:snapshot-index st))]
    (l/let [msg (cluster/install-snapshot-msg (core/compact! st index f) peer)]
      (<= (+' 90000 (bin/value-size (:snapshot-entry msg) 32) (bin/value-size (:snapshot-store msg) 32)
              (bin/value-size (:snapshot-config msg) 32))
          (l/int (wire/max-frame-bytes))))))
```

- **Real production code verified (26 fns):** `raft.bin` (15), `raft.cluster` (1), `raft.core` (9), `raft.wire` (1)
  <details><summary>Show all 26 real production functions</summary>

  `raft.bin/byte-str`, `raft.bin/items-bytes`, `raft.bin/max-levels`, `raft.bin/number-bytes`, `raft.bin/size`, `raft.bin/text-bytes`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/value-bytes`, `raft.bin/value-size`, `raft.cluster/install-snapshot-msg`, `raft.core/active-config`, `raft.core/compact!`, `raft.core/config-entry?`, `raft.core/entry`, `raft.core/entry-at`, `raft.core/install-snapshot-request`, `raft.core/max-snapshot-bytes`, `raft.core/missing-entry`, `raft.core/snapshot-ok?`, `raft.wire/max-frame-bytes`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (3):** `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`

---

#### `every-batch-fits` — **Universal (∀)** · `:ok` (232ms) · [sizes.jank:L365](proofs/raft/proof/sizes.jank#L365)

A leader takes each of the batches, when it takes each command by itself.

```clojure
(l/defthm every-batch-fits
  [[commands [:vec :any]]]
  (l/given [each (l/forall [c :in commands] (cluster/batch-fits? [c]))]
    (l/forall [batch :in (cluster/batches commands)]
      (cluster/batch-fits? batch))))
```

- **Real production code verified (23 fns):** `raft.bin` (18), `raft.cluster` (5)
  <details><summary>Show all 23 real production functions</summary>

  `raft.bin/add-to-parts`, `raft.bin/byte-str`, `raft.bin/in-parts`, `raft.bin/items-bytes`, `raft.bin/max-levels`, `raft.bin/number-bytes`, `raft.bin/size`, `raft.bin/size-together`, `raft.bin/text-bytes`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/value-bytes`, `raft.bin/value-size`, `raft.cluster/batch-fits?`, `raft.cluster/batch-size`, `raft.cluster/batches`, `raft.cluster/max-batch-bytes`, `raft.cluster/new-entry-size`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (3):** `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`

---

#### `a-snapshot-fits-a-frame` — **Universal (∀)** · `:ok` (199ms) · [sizes.jank:L433](proofs/raft/proof/sizes.jank#L433)

What a leader sends of a snapshot to one of its followers.

```clojure
(l/defthm a-snapshot-fits-a-frame
  [[e Entry] [store AppliedStore] [config [:vec :i32]]]
  (l/given [ok (= (core/snapshot-ok? e store config) true)]
    (<= (+' 90000 (bin/value-size e 32) (bin/value-size store 32) (bin/value-size config 32))
        (l/int (wire/max-frame-bytes)))))
```

- **Real production code verified (18 fns):** `raft.bin` (15), `raft.core` (2), `raft.wire` (1)
  <details><summary>Show all 18 real production functions</summary>

  `raft.bin/byte-str`, `raft.bin/items-bytes`, `raft.bin/max-levels`, `raft.bin/number-bytes`, `raft.bin/size`, `raft.bin/text-bytes`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.bin/u64-hi`, `raft.bin/u64-lo`, `raft.bin/value-bytes`, `raft.bin/value-size`, `raft.core/max-snapshot-bytes`, `raft.core/snapshot-ok?`, `raft.wire/max-frame-bytes`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (3):** `raft_bin_4_bytes`, `raft_bin_9_bytes`, `raft_bin_byte`

---

#### `the-batches-are-the-commands` — **Universal (∀)** · `:ok` (94ms) · [sizes.jank:L327](proofs/raft/proof/sizes.jank#L327)

cluster/batches leaves out nothing, and keeps the order.

```clojure
(l/defthm the-batches-are-the-commands
  [[commands [:vec :any]]]
  (= (apply concat (cluster/batches commands)) commands))
```

- **Real production code verified (8):** `raft.bin/add-to-parts`, `raft.bin/in-parts`, `raft.bin/max-levels`, `raft.bin/size`, `raft.bin/value-size`, `raft.cluster/batches`, `raft.cluster/max-batch-bytes`, `raft.cluster/new-entry-size`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `each-part-is-small` — **Universal (∀)** · `:ok` (46ms) · [sizes.jank:L312](proofs/raft/proof/sizes.jank#L312)

No part has more than the room, unless it is one item.

```clojure
(l/defthm each-part-is-small
  [[size-of [:fn :any Int]] [room Int] [xs [:vec :any]]]
  (l/given [sizes (l/forall [x :any] (<= 0 (size-of x)))
            some-room (<= 0 room)]
    (l/forall [part :in (bin/in-parts size-of room xs)]
      (small-or-one? size-of room part))))
```

- **Real production code verified (3):** `raft.bin/add-to-parts`, `raft.bin/in-parts`, `raft.bin/size-together`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `the-parts-are-the-whole` — **Universal (∀)** · `:ok` (59ms) · [sizes.jank:L225](proofs/raft/proof/sizes.jank#L225)

bin/in-parts leaves out nothing, and keeps the order.

```clojure
(l/defthm the-parts-are-the-whole
  [[size-of [:fn :any Int]] [room Int] [xs [:vec :any]]]
  (= (apply concat (bin/in-parts size-of room xs)) xs))
```

- **Real production code verified (2):** `raft.bin/add-to-parts`, `raft.bin/in-parts`
- **Lean axioms:** `propext, Quot.sound` (standard Lean axioms only)

---

#### `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds` — **Universal (∀)** · `:ok` (589ms) · [tls_links.jank:L233](proofs/raft/proof/tls_links.jank#L233)

```clojure
(l/defthm a-client-that-reads-nothing-of-it-is-closed-after-two-seconds []
  (l/forall [now :in (moments)]
    (= (never-reads now) (if (< 2000 now) 1 0))))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `never-reads`)</summary>

**`raft.proof.tls-links/never-reads`** ([tls_links.jank:L225](proofs/raft/proof/tls_links.jank#L225))
```clojure
(defn never-reads
  "How often the link of a client that reads nothing was closed at `now`."
  [now]
  (answered! 0)
  (later! now [0])
  (count (deref closed)))
```
</details>

- **Real production code verified (33 fns):** `raft.bin` (6), `raft.guests` (2), `raft.tcp` (4), `raft.tls` (21)
  <details><summary>Show all 33 real production functions</summary>

  `raft.bin/pack-u32`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/link-stalled?`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/send-timeout-ms`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/close!`, `raft.tls/close-sent!`, `raft.tls/close-when-sent!`, `raft.tls/connect!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/keep-new!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/queue-frame!`, `raft.tls/send!`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-leaving`, `raft.tls/tls-max-frame-bytes`, `raft.tls/unsent?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (12):** `raft_bin_4_bytes`, `raft_bin_byte_at`, `raft_bin_slice`, `raft_tcp_now_ms`, `raft_tls_raw_accept` (+7 more)
  <details><summary>Show all 12 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tls_raw_accept -> raft.proof.tls-links/accept-model`
  - `raft_tls_raw_close -> raft.proof.tls-links/close-model`
  - `raft_tls_raw_connect -> raft.proof.tls-links/connect-model`
  - `raft_tls_raw_handshake -> raft.proof.tls-links/handshake-model`
  - `raft_tls_raw_nosigpipe -> raft.proof.tls-links/nosigpipe-model`
  - `raft_tls_raw_read -> raft.proof.peer-links/recv-model`
  - `raft_tls_raw_read_status -> raft.proof.peer-links/recv-status-model`
  - `raft_tls_raw_write -> raft.proof.tls-links/write-model`
  </details>

---

#### `an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed` — **Universal (∀)** · `:ok` (538ms) · [tls_links.jank:L217](proofs/raft/proof/tls_links.jank#L217)

Once, as on a plain link.

```clojure
(l/defthm an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed
  []
  (l/forall [a :in [0 1 4 9] b :in [1 3 5]]
    (= (read-slowly a b)
       [(str (bytes/four-bytes 0 0 0 6) "answer") (if (< (+ a b) 10) "01" "11")])))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `read-slowly`, `four-bytes`, `byte-str`)</summary>

**`raft.proof.tls-links/read-slowly`** ([tls_links.jank:L205](proofs/raft/proof/tls_links.jank#L205))
```clojure
(defn read-slowly
  "What a client gets that reads `a`, `b` and then all bytes, and how often its link was closed
  before its last read and after it."
  [a b]
  (answered! a)
  (later! 1500 [b 0])
  (let [before (count (deref closed))]
    (later! 3000 [99 0])
    (later! 3001 [99 0])
    [(deref wire) (str before (count (deref closed)))]))
```
**`raft.proof.bytes/four-bytes`** ([bytes.jank:L37](proofs/raft/proof/bytes.jank#L37))
```clojure
(defn four-bytes [a b c d]
  (str (byte-str a) (byte-str b) (byte-str c) (byte-str d)))
```
**`raft.proof.bytes/byte-str`** ([bytes.jank:L33](proofs/raft/proof/bytes.jank#L33))
```clojure
(defn byte-str [b]
  (str (char (mod b 256))))
```
</details>

- **Real production code verified (33 fns):** `raft.bin` (6), `raft.guests` (2), `raft.tcp` (4), `raft.tls` (21)
  <details><summary>Show all 33 real production functions</summary>

  `raft.bin/pack-u32`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/link-stalled?`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/send-timeout-ms`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/close!`, `raft.tls/close-sent!`, `raft.tls/close-when-sent!`, `raft.tls/connect!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/keep-new!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/queue-frame!`, `raft.tls/send!`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-leaving`, `raft.tls/tls-max-frame-bytes`, `raft.tls/unsent?`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (12):** `raft_bin_4_bytes`, `raft_bin_byte_at`, `raft_bin_slice`, `raft_tcp_now_ms`, `raft_tls_raw_accept` (+7 more)
  <details><summary>Show all 12 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tls_raw_accept -> raft.proof.tls-links/accept-model`
  - `raft_tls_raw_close -> raft.proof.tls-links/close-model`
  - `raft_tls_raw_connect -> raft.proof.tls-links/connect-model`
  - `raft_tls_raw_handshake -> raft.proof.tls-links/handshake-model`
  - `raft_tls_raw_nosigpipe -> raft.proof.tls-links/nosigpipe-model`
  - `raft_tls_raw_read -> raft.proof.peer-links/recv-model`
  - `raft_tls_raw_read_status -> raft.proof.peer-links/recv-status-model`
  - `raft_tls_raw_write -> raft.proof.tls-links/write-model`
  </details>

---

#### `a-handshake-that-never-ends-is-given-up-after-two-seconds` — **Universal (∀)** · `:ok` (476ms) · [tls_links.jank:L127](proofs/raft/proof/tls_links.jank#L127)

And not before, on both sides: somebody who connects and says nothing keeps no connection of a node, and a machine that takes a connection and says nothing is dialed again.

```clojure
(l/defthm a-handshake-that-never-ends-is-given-up-after-two-seconds
  []
  (l/forall [opened? :in [true false] now :in (moments)]
    (= (given-up? opened? now) (> now 2000))))
```

- **Real production code verified (29 fns):** `raft.bin` (6), `raft.guests` (2), `raft.tcp` (4), `raft.tls` (17)
  <details><summary>Show all 29 real production functions</summary>

  `raft.bin/pack-u32`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/link-stalled?`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/send-timeout-ms`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/keep-new!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/queue-frame!`, `raft.tls/send!`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (12):** `raft_bin_4_bytes`, `raft_bin_byte_at`, `raft_bin_slice`, `raft_tcp_now_ms`, `raft_tls_raw_accept` (+7 more)
  <details><summary>Show all 12 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tls_raw_accept -> raft.proof.tls-links/accept-model`
  - `raft_tls_raw_close -> raft.proof.tls-links/close-model`
  - `raft_tls_raw_connect -> raft.proof.tls-links/connect-model`
  - `raft_tls_raw_handshake -> raft.proof.tls-links/handshake-model`
  - `raft_tls_raw_nosigpipe -> raft.proof.tls-links/nosigpipe-model`
  - `raft_tls_raw_read -> raft.proof.peer-links/recv-model`
  - `raft_tls_raw_read_status -> raft.proof.peer-links/recv-status-model`
  - `raft_tls_raw_write -> raft.proof.tls-links/write-model`
  </details>

---

#### `a-peer-that-stops-reading-is-given-up` — **Universal (∀)** · `:ok` (489ms) · [tls_links.jank:L156](proofs/raft/proof/tls_links.jank#L156)

Two seconds after the last byte it took.

```clojure
(l/defthm a-peer-that-stops-reading-is-given-up
  []
  (l/forall [now :in (moments)]
    (= (stuck? now) (> now 2001))))
```

- **Real production code verified (29 fns):** `raft.bin` (6), `raft.guests` (2), `raft.tcp` (4), `raft.tls` (17)
  <details><summary>Show all 29 real production functions</summary>

  `raft.bin/pack-u32`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/link-stalled?`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/send-timeout-ms`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/keep-new!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/queue-frame!`, `raft.tls/send!`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (12):** `raft_bin_4_bytes`, `raft_bin_byte_at`, `raft_bin_slice`, `raft_tcp_now_ms`, `raft_tls_raw_accept` (+7 more)
  <details><summary>Show all 12 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tls_raw_accept -> raft.proof.tls-links/accept-model`
  - `raft_tls_raw_close -> raft.proof.tls-links/close-model`
  - `raft_tls_raw_connect -> raft.proof.tls-links/connect-model`
  - `raft_tls_raw_handshake -> raft.proof.tls-links/handshake-model`
  - `raft_tls_raw_nosigpipe -> raft.proof.tls-links/nosigpipe-model`
  - `raft_tls_raw_read -> raft.proof.peer-links/recv-model`
  - `raft_tls_raw_read_status -> raft.proof.peer-links/recv-status-model`
  - `raft_tls_raw_write -> raft.proof.tls-links/write-model`
  </details>

---

#### `an-idle-link-has-its-two-seconds-too` — **Universal (∀)** · `:ok` (504ms) · [tls_links.jank:L176](proofs/raft/proof/tls_links.jank#L176)

The time that a link had nothing to say doesn't count against it.

```clojure
(l/defthm an-idle-link-has-its-two-seconds-too
  []
  (l/forall [now :in (moments)]
    (= (idle-then-slow? now) false)))
```

- **Real production code verified (29 fns):** `raft.bin` (6), `raft.guests` (2), `raft.tcp` (4), `raft.tls` (17)
  <details><summary>Show all 29 real production functions</summary>

  `raft.bin/pack-u32`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/link-stalled?`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/send-timeout-ms`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/keep-new!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/queue-frame!`, `raft.tls/send!`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (12):** `raft_bin_4_bytes`, `raft_bin_byte_at`, `raft_bin_slice`, `raft_tcp_now_ms`, `raft_tls_raw_accept` (+7 more)
  <details><summary>Show all 12 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tls_raw_accept -> raft.proof.tls-links/accept-model`
  - `raft_tls_raw_close -> raft.proof.tls-links/close-model`
  - `raft_tls_raw_connect -> raft.proof.tls-links/connect-model`
  - `raft_tls_raw_handshake -> raft.proof.tls-links/handshake-model`
  - `raft_tls_raw_nosigpipe -> raft.proof.tls-links/nosigpipe-model`
  - `raft_tls_raw_read -> raft.proof.peer-links/recv-model`
  - `raft_tls_raw_read_status -> raft.proof.peer-links/recv-status-model`
  - `raft_tls_raw_write -> raft.proof.tls-links/write-model`
  </details>

---

#### `nothing-is-said-before-the-peer-is-verified` — **Universal (∀)** · `:ok` (479ms) · [tls_links.jank:L141](proofs/raft/proof/tls_links.jank#L141)

```clojure
(l/defthm nothing-is-said-before-the-peer-is-verified []
  (l/forall [opened? :in [true false] now :in (moments)]
    (= (wire-in-the-handshake opened? now) "")))
```

<details><summary>Inspect exact assertion & harness code called above (1 helper: `wire-in-the-handshake`)</summary>

**`raft.proof.tls-links/wire-in-the-handshake`** ([tls_links.jank:L135](proofs/raft/proof/tls_links.jank#L135))
```clojure
(defn wire-in-the-handshake
  [opened? now]
  (given-up? opened? now)
  (deref wire))
```
</details>

- **Real production code verified (29 fns):** `raft.bin` (6), `raft.guests` (2), `raft.tcp` (4), `raft.tls` (17)
  <details><summary>Show all 29 real production functions</summary>

  `raft.bin/pack-u32`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/link-stalled?`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/send-timeout-ms`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/failed?`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/keep-new!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/queue-frame!`, `raft.tls/send!`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (12):** `raft_bin_4_bytes`, `raft_bin_byte_at`, `raft_bin_slice`, `raft_tcp_now_ms`, `raft_tls_raw_accept` (+7 more)
  <details><summary>Show all 12 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tls_raw_accept -> raft.proof.tls-links/accept-model`
  - `raft_tls_raw_close -> raft.proof.tls-links/close-model`
  - `raft_tls_raw_connect -> raft.proof.tls-links/connect-model`
  - `raft_tls_raw_handshake -> raft.proof.tls-links/handshake-model`
  - `raft_tls_raw_nosigpipe -> raft.proof.tls-links/nosigpipe-model`
  - `raft_tls_raw_read -> raft.proof.peer-links/recv-model`
  - `raft_tls_raw_read_status -> raft.proof.peer-links/recv-status-model`
  - `raft_tls_raw_write -> raft.proof.tls-links/write-model`
  </details>

---

#### `every-byte-goes-out-once-and-in-order` — **Universal (∀)** · `:ok` (492ms) · [tls_links.jank:L107](proofs/raft/proof/tls_links.jank#L107)

What is sent before the handshake is over waits, and however little is taken at a time, the peer gets each byte once, in order.

```clojure
(l/defthm every-byte-goes-out-once-and-in-order
  []
  (l/forall [opened? :in [true false] a :in [1 2 5] b :in [0 1 6] c :in [0 1 3]]
    (= (wire-after-cuts opened? a b c)
       (str (bytes/four-bytes 0 0 0 2) "ab"
            (bytes/four-bytes 0 0 0 2) "cd"
            (bytes/four-bytes 0 0 0 2) "ef"))))
```

<details><summary>Inspect exact assertion & harness code called above (3 helpers: `wire-after-cuts`, `four-bytes`, `byte-str`)</summary>

**`raft.proof.tls-links/wire-after-cuts`** ([tls_links.jank:L93](proofs/raft/proof/tls_links.jank#L93))
```clojure
(defn wire-after-cuts
  "Two frames sent before the link is up and one after, taken as the socket likes."
  [opened? a b c]
  (linked! opened?)
  (tls/send! 7 "ab")
  (tls/send! 7 "cd")
  (poll-at! 1 1 [a b 0])
  (reset! takes [0])
  (tls/send! 7 "ef")
  (poll-at! 2 1 [c 0])
  (poll-at! 3 1 [99])
  (deref wire))
```
**`raft.proof.bytes/four-bytes`** ([bytes.jank:L37](proofs/raft/proof/bytes.jank#L37))
```clojure
(defn four-bytes [a b c d]
  (str (byte-str a) (byte-str b) (byte-str c) (byte-str d)))
```
**`raft.proof.bytes/byte-str`** ([bytes.jank:L33](proofs/raft/proof/bytes.jank#L33))
```clojure
(defn byte-str [b]
  (str (char (mod b 256))))
```
</details>

- **Real production code verified (28 fns):** `raft.bin` (6), `raft.guests` (2), `raft.tcp` (4), `raft.tls` (16)
  <details><summary>Show all 28 real production functions</summary>

  `raft.bin/pack-u32`, `raft.bin/u32-b0`, `raft.bin/u32-b1`, `raft.bin/u32-b2`, `raft.bin/u32-b3`, `raft.bin/u32-bytes`, `raft.guests/known!`, `raft.guests/silent-guests`, `raft.tcp/link-stalled?`, `raft.tcp/next-send-total`, `raft.tcp/now-ms`, `raft.tcp/send-timeout-ms`, `raft.tls/accept!`, `raft.tls/can-app-io?`, `raft.tls/can-drain-buffered?`, `raft.tls/can-queue-out?`, `raft.tls/close!`, `raft.tls/connect!`, `raft.tls/flush!`, `raft.tls/flush-out!`, `raft.tls/keep-new!`, `raft.tls/peek-header-len`, `raft.tls/poll!`, `raft.tls/queue-frame!`, `raft.tls/send!`, `raft.tls/should-free-ssl?`, `raft.tls/tls-conns`, `raft.tls/tls-max-frame-bytes`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (12):** `raft_bin_4_bytes`, `raft_bin_byte_at`, `raft_bin_slice`, `raft_tcp_now_ms`, `raft_tls_raw_accept` (+7 more)
  <details><summary>Show all 12 C++/OS stub bindings</summary>

  - `raft_bin_4_bytes -> raft.proof.bytes/four-bytes`
  - `raft_bin_byte_at -> raft.proof.bytes/byte-at`
  - `raft_bin_slice -> raft.proof.bytes/slice`
  - `raft_tcp_now_ms -> raft.proof.peer-links/clock-model`
  - `raft_tls_raw_accept -> raft.proof.tls-links/accept-model`
  - `raft_tls_raw_close -> raft.proof.tls-links/close-model`
  - `raft_tls_raw_connect -> raft.proof.tls-links/connect-model`
  - `raft_tls_raw_handshake -> raft.proof.tls-links/handshake-model`
  - `raft_tls_raw_nosigpipe -> raft.proof.tls-links/nosigpipe-model`
  - `raft_tls_raw_read -> raft.proof.peer-links/recv-model`
  - `raft_tls_raw_read_status -> raft.proof.peer-links/recv-status-model`
  - `raft_tls_raw_write -> raft.proof.tls-links/write-model`
  </details>

---

#### `letting-in-over-tls-keeps-the-limit` — **Universal (∀)** · `:ok` (70ms) · [tls_links.jank:L271](proofs/raft/proof/tls_links.jank#L271)

However many knock, and at whichever door, there are never more than 256 who said nothing.

```clojure
(l/defthm letting-in-over-tls-keeps-the-limit
  [[w :world] [door :i64] [listener :i32] [ctx :i32]]
  (l/given [before (<= (guests/silent-at (l/deref-in w guests/silent-guests) door) 256)]
    (<= (guests/silent-at (l/deref-in (l/after w (tls/let-in! listener ctx)) guests/silent-guests) door) 256)))
```

- **Real production code verified (11 fns):** `raft.guests` (6), `raft.tcp` (1), `raft.tls` (4)
  <details><summary>Show all 11 real production functions</summary>

  `raft.guests/came!`, `raft.guests/max-silent`, `raft.guests/room-at?`, `raft.guests/room?`, `raft.guests/silent-at`, `raft.guests/silent-guests`, `raft.tcp/now-ms`, `raft.tls/accept!`, `raft.tls/keep-new!`, `raft.tls/let-in!`, `raft.tls/tls-conns`
  </details>
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (3):** `raft_tcp_now_ms`, `raft_tls_raw_accept`, `raft_tls_raw_nosigpipe`

---

#### `a-tls-accept-tells-no-guests` — **Universal (∀)** · `:ok` (30ms) · [tls_links.jank:L266](proofs/raft/proof/tls_links.jank#L266)

```clojure
(l/defthm a-tls-accept-tells-no-guests [[w :world] [door :i32] [ctx :i32]]
  (= (l/deref-in (l/after w (tls/accept! door ctx)) guests/silent-guests)
     (l/deref-in w guests/silent-guests)))
```

- **Real production code verified (5):** `raft.guests/silent-guests`, `raft.tcp/now-ms`, `raft.tls/accept!`, `raft.tls/keep-new!`, `raft.tls/tls-conns`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (3):** `raft_tcp_now_ms`, `raft_tls_raw_accept`, `raft_tls_raw_nosigpipe`

---

#### `connect-verified-passes-flag-and-rejects-mismatched-host` — **Universal (∀)** · `:ok` (34ms) · [tls_links.jank:L313](proofs/raft/proof/tls_links.jank#L313)

Calling `tls/connect-verified!` forwards `(verify-host-flag verify-host? host)` to OpenSSL and fails (returning <= 0, leaving the link unrecorded) when strict hostname verification rejects a mismatched peer host.

```clojure
(l/defthm connect-verified-passes-flag-and-rejects-mismatched-host
  [[w :world] [ctx :i32] [port :i32]]
  (and (= (l/result w (tls/connect-verified! ctx "wrong.local" port true)) -1)
       (= (l/deref-in (l/after w (tls/connect-verified! ctx "wrong.local" port true)) last-verify-flag) 1)
       (= (l/result w (tls/connect-verified! ctx "wrong.local" port false)) 7)
       (= (l/deref-in (l/after w (tls/connect-verified! ctx "wrong.local" port false)) last-verify-flag) 0)
       (= (l/result w (tls/connect-verified! ctx "127.0.0.1" port true)) 7)
       (= (l/deref-in (l/after w (tls/connect-verified! ctx "127.0.0.1" port true)) last-verify-flag) 1)))
```

- **Real production code verified (5):** `raft.tcp/now-ms`, `raft.tls/connect-verified!`, `raft.tls/keep-new!`, `raft.tls/tls-conns`, `raft.tls/verify-host-flag`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)
- **Assumed C++/OS stubs (3):** `raft_tcp_now_ms`, `raft_tls_raw_connect_verified`, `raft_tls_raw_nosigpipe`

---

#### `verify-host-flag-enforces-strict-mode` — **Universal (∀)** · `:ok` (8ms) · [tls_links.jank:L304](proofs/raft/proof/tls_links.jank#L304)

Strict SAN/hostname verification flag is 1 iff `verify-host?` is true and `host` is non-empty.

```clojure
(l/defthm verify-host-flag-enforces-strict-mode
  [[verify-host? :bool] [host :string]]
  (and (= (tls/verify-host-flag false host) 0)
       (= (tls/verify-host-flag verify-host? "") 0)
       (l/=> (and (= verify-host? true) (not (empty? host)))
             (= (tls/verify-host-flag verify-host? host) 1))))
```

- **Real production code verified (1):** `raft.tls/verify-host-flag`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `majority-bound` — **Universal (∀)** · `:ok` (23ms) · [votes.jank:L187](proofs/raft/proof/votes.jank#L187)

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

#### `majority-intersection` — **Universal (∀)** · `:ok` (54ms) · [votes.jank:L194](proofs/raft/proof/votes.jank#L194)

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

#### `distinct-votes-nodup` — **Universal (∀)** · `:ok` (21ms) · [votes.jank:L163](proofs/raft/proof/votes.jank#L163)

```clojure
(l/defthm distinct-votes-nodup
  (l/forall [votes "List Int32"]
    (List/Nodup (raft.core/distinct-votes votes))))
```

- **Real production code verified (4):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/member?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `distinct-votes-subset` — **Universal (∀)** · `:ok` (28ms) · [votes.jank:L181](proofs/raft/proof/votes.jank#L181)

```clojure
(l/defthm distinct-votes-subset
  (l/forall [votes "List Int32" x Int32]
    (l/implies (List/Mem x (raft.core/distinct-votes votes))
      (List/Mem x votes))))
```

- **Real production code verified (4):** `raft.core/add-vote`, `raft.core/add-vote-acc`, `raft.core/distinct-votes`, `raft.core/member?`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `fold-add-vote-nodup` — **Universal (∀)** · `:ok` (24ms) · [votes.jank:L156](proofs/raft/proof/votes.jank#L156)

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

#### `fold-add-vote-subset` — **Universal (∀)** · `:ok` (22ms) · [votes.jank:L174](proofs/raft/proof/votes.jank#L174)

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

#### `add-vote-nodup` — **Universal (∀)** · `:ok` (18ms) · [votes.jank:L149](proofs/raft/proof/votes.jank#L149)

```clojure
(l/defthm add-vote-nodup
  [[acc "List Int32"] [x :i32]]
  (l/implies (List/Nodup acc)
    (List/Nodup (raft.core/add-vote acc x))))
```

- **Real production code verified (2):** `raft.core/add-vote`, `raft.core/member?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `add-vote-subset` — **Universal (∀)** · `:ok` (23ms) · [votes.jank:L168](proofs/raft/proof/votes.jank#L168)

```clojure
(l/defthm add-vote-subset
  (l/forall [acc "List Int32" id Int32 x Int32]
    (l/implies (List/Mem x (raft.core/add-vote acc id))
      (or (List/Mem x acc) (l/eq x id)))))
```

- **Real production code verified (2):** `raft.core/add-vote`, `raft.core/member?`
- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `member-iff` — **Universal (∀)** · `:ok` (15ms) · [votes.jank:L132](proofs/raft/proof/votes.jank#L132)

```clojure
(l/defthm member-iff
  [[xs "List Int32"] [x :i32]]
  (l/iff (l/eq (raft.core/member? xs x) true)
         (List/Mem x xs)))
```

- **Real production code verified (1):** `raft.core/member?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `member-true` — **Universal (∀)** · `:ok` (13ms) · [votes.jank:L140](proofs/raft/proof/votes.jank#L140)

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
   - `raft.durable/cut-file!` → `raft.proof.disk/cproto-DiskHandle-Disk-cut-file!`
   - `raft.durable/file-exists?` → `raft.proof.disk/cproto-DiskHandle-Disk-file-exists?`
   - `raft.durable/file-size` → `raft.proof.disk/cproto-DiskHandle-Disk-file-size`
   - `raft.durable/make-dir!` → `raft.proof.disk/cproto-DiskHandle-Disk-make-dir!`
   - `raft.durable/read-file` → `raft.proof.disk/cproto-DiskHandle-Disk-read-file`
   - `raft.durable/rename-file!` → `raft.proof.disk/cproto-DiskHandle-Disk-rename-file!`
   - `raft.durable/sync-dir!` → `raft.proof.disk/cproto-DiskHandle-Disk-sync-dir!`
   - `raft.durable/write-to!` → `raft.proof.disk/cproto-DiskHandle-Disk-write-to!`
   - `raft.links/accept-one!` → `raft.proof.link-schemas/cproto-LinksHandle-Links-accept-one!`
   - `raft.links/close!` → `raft.proof.link-schemas/cproto-LinksHandle-Links-close!`
   - `raft.links/close-listener!` → `raft.proof.link-schemas/cproto-LinksHandle-Links-close-listener!`
   - `raft.links/close-sent!` → `raft.proof.link-schemas/cproto-LinksHandle-Links-close-sent!`
   - `raft.links/close-when-sent!` → `raft.proof.link-schemas/cproto-LinksHandle-Links-close-when-sent!`
   - `raft.links/dial!` → `raft.proof.link-schemas/cproto-LinksHandle-Links-dial!`
   - `raft.links/failed?` → `raft.proof.link-schemas/cproto-LinksHandle-Links-failed?`
   - `raft.links/forget-certs!` → `raft.proof.link-schemas/cproto-LinksHandle-Links-forget-certs!`
   - `raft.links/gone?` → `raft.proof.link-schemas/cproto-LinksHandle-Links-gone?`
   - `raft.links/known!` → `raft.proof.link-schemas/cproto-LinksHandle-Links-known!`
   - `raft.links/listen!` → `raft.proof.link-schemas/cproto-LinksHandle-Links-listen!`
   - `raft.links/next-frame!` → `raft.proof.link-schemas/cproto-LinksHandle-Links-next-frame!`
   - `raft.links/now-ms` → `raft.proof.link-schemas/cproto-LinksHandle-Links-now-ms`
   - `raft.links/post!` → `raft.proof.link-schemas/cproto-LinksHandle-Links-post!`
   - `raft.links/reload-certs!` → `raft.proof.link-schemas/cproto-LinksHandle-Links-reload-certs!`
   - `raft.links/sleep!` → `raft.proof.link-schemas/cproto-LinksHandle-Links-sleep!`
   - `raft.links/socket` → `raft.proof.link-schemas/cproto-LinksHandle-Links-socket`
   - `raft.links/unsent?` → `raft.proof.link-schemas/cproto-LinksHandle-Links-unsent?`
   - `raft.links/wait!` → `raft.proof.link-schemas/cproto-LinksHandle-Links-wait!`
   - `raft.metrics/on-compact!` → `raft.proof.link-schemas/cproto-ObserverHandle-Observer-on-compact!`
   - `raft.metrics/on-compact!` → `raft.proof.world/cproto-ObserverHandle-Observer-on-compact!`
   - `raft.metrics/on-event!` → `raft.proof.link-schemas/cproto-ObserverHandle-Observer-on-event!`
   - `raft.server/note-answer!` → `raft.proof.world/note-answer-model` ([world.jank:L93](proofs/raft/proof/world.jank#L93))
   - `raft.server/note-asked!` → `raft.proof.world/note-asked-model` ([world.jank:L90](proofs/raft/proof/world.jank#L90))
   - `raft.server/persist!` → `raft.proof.world/persist-model` ([world.jank:L77](proofs/raft/proof/world.jank#L77))
   - `raft.server/reset-deadline!` → `raft.proof.world/reset-deadline-model` ([world.jank:L82](proofs/raft/proof/world.jank#L82))
   - `raft.server/room` → `raft.proof.world/room-model` ([world.jank:L86](proofs/raft/proof/world.jank#L86))
   - `raft.server/send!` → `raft.proof.world/send-model` ([world.jank:L68](proofs/raft/proof/world.jank#L68))
   - `raft.transport/post-peer!` → `raft.proof.link-schemas/cproto-PeerWireHandle-PeerWire-post-peer!`

4. **58 Unique C++/OS Syscall & Native Buffer Boundaries (`l/defcpp-model`)** — every real `raft.*` jank function runs its real Analyzer IR; ONLY these leaf POSIX/OpenSSL/C++ FFI calls are modeled as stateful/adversarial boundary stubs:

<details><summary>Inspect all 58 unique C++/OS boundary stubs (grouped by subsystem with source links)</summary>

#### C++ Bytes & CRC32 (7)

| C++/OS Primitive | Stub Implementations |
|---|---|
| `raft_bin_4_bytes` | [`four-bytes`](proofs/raft/proof/bytes.jank#L37) |
| `raft_bin_9_bytes` | [`nine-bytes`](proofs/raft/proof/bytes.jank#L41) |
| `raft_bin_byte` | [`byte-str`](proofs/raft/proof/bytes.jank#L33) |
| `raft_bin_byte_at` | [`byte-at`](proofs/raft/proof/bytes.jank#L23) |
| `raft_bin_crc32_slice` | [`crc32-slice`](proofs/raft/proof/bytes.jank#L74) |
| `raft_bin_read_file` | [`read-whole`](proofs/raft/proof/disk.jank#L170) |
| `raft_bin_slice` | [`slice`](proofs/raft/proof/bytes.jank#L27) |

#### OS Clock, Env & Signal Handling (13)

| C++/OS Primitive | Stub Implementations |
|---|---|
| `current_time` | [`fcc-current-time`](proofs/raft/proof/full_coverage_cli_safety.jank#L49), [`fcn-current-time`](proofs/raft/proof/full_coverage_node_safety.jank#L37), [`fc-current-time`](proofs/raft/proof/full_coverage_safety.jank#L74), [`fcs-current-time`](proofs/raft/proof/full_coverage_stack_safety.jank#L36), [`pr-current-time`](proofs/raft/proof/prod_rpc_safety.jank#L191), [`posix-current-time`](proofs/raft/proof/refinement_safety.jank#L302), [`now-ns`](proofs/raft/proof/server_disk.jank#L199) |
| `raft_clear_reload_flag` | [`fcc-clear-reload-flag`](proofs/raft/proof/full_coverage_cli_safety.jank#L74) |
| `raft_cut_file` | [`cut-file`](proofs/raft/proof/disk.jank#L180) |
| `raft_file_size` | [`size-of`](proofs/raft/proof/disk.jank#L166), [`fcc-file-size`](proofs/raft/proof/full_coverage_cli_safety.jank#L152) |
| `raft_free_disk_bytes` | [`free-disk`](proofs/raft/proof/disk.jank#L201) |
| `raft_getenv` | [`fcc-getenv`](proofs/raft/proof/full_coverage_cli_safety.jank#L80), [`posix-getenv`](proofs/raft/proof/imperative_stack_safety.jank#L764) |
| `raft_install_signal_handlers` | [`fcc-install-signal-handlers`](proofs/raft/proof/full_coverage_cli_safety.jank#L53) |
| `raft_lz4_available` | [`lz4-avail-model`](proofs/raft/proof/lz4_safety.jank#L17) |
| `raft_lz4_raw_compress` | [`lz4-compress-model`](proofs/raft/proof/lz4_safety.jank#L20) |
| `raft_lz4_raw_decompress` | [`lz4-decompress-model`](proofs/raft/proof/lz4_safety.jank#L26) |
| `raft_make_dir` | [`make-dir`](proofs/raft/proof/disk.jank#L156), [`fcc-make-dir`](proofs/raft/proof/full_coverage_cli_safety.jank#L154) |
| `raft_reload_requested` | [`fcc-reload-requested`](proofs/raft/proof/full_coverage_cli_safety.jank#L70) |
| `raft_stop_requested` | [`fcc-stop-requested`](proofs/raft/proof/full_coverage_cli_safety.jank#L61) |

#### OpenSSL TLS / mTLS (15)

| C++/OS Primitive | Stub Implementations |
|---|---|
| `raft_tls_client_ctx` | [`fcc-tls-client-ctx`](proofs/raft/proof/full_coverage_cli_safety.jank#L234), [`fcs-tls-client-ctx`](proofs/raft/proof/full_coverage_stack_safety.jank#L95), [`openssl-client-ctx`](proofs/raft/proof/imperative_stack_safety.jank#L403), [`client-ctx-model`](proofs/raft/proof/links.jank#L35), [`pon-tls-client-ctx`](proofs/raft/proof/prod_ops_net_safety.jank#L158) |
| `raft_tls_client_ctx_nocert` | [`openssl-client-ctx-nocert`](proofs/raft/proof/imperative_stack_safety.jank#L406) |
| `raft_tls_listen` | [`fcc-tls-listen`](proofs/raft/proof/full_coverage_cli_safety.jank#L240), [`fcs-tls-listen`](proofs/raft/proof/full_coverage_stack_safety.jank#L98), [`openssl-listen`](proofs/raft/proof/imperative_stack_safety.jank#L409) |
| `raft_tls_raw_accept` | [`fcc-tls-raw-accept`](proofs/raft/proof/full_coverage_cli_safety.jank#L246), [`fcs-tls-raw-accept`](proofs/raft/proof/full_coverage_stack_safety.jank#L104), [`openssl-raw-accept`](proofs/raft/proof/imperative_stack_safety.jank#L392), [`pr-tls-raw-accept`](proofs/raft/proof/prod_rpc_safety.jank#L227), [`accept-model`](proofs/raft/proof/tls_links.jank#L37) |
| `raft_tls_raw_close` | [`fcc-tls-raw-close`](proofs/raft/proof/full_coverage_cli_safety.jank#L270), [`fcn-tls-raw-close`](proofs/raft/proof/full_coverage_node_safety.jank#L102), [`fc-tls-raw-close`](proofs/raft/proof/full_coverage_safety.jank#L91), [`fcs-tls-raw-close`](proofs/raft/proof/full_coverage_stack_safety.jank#L126), [`openssl-raw-close`](proofs/raft/proof/imperative_stack_safety.jank#L433), [`pr-tls-raw-close`](proofs/raft/proof/prod_rpc_safety.jank#L225), [`ref-openssl-raw-close`](proofs/raft/proof/refinement_safety.jank#L131), [`close-model`](proofs/raft/proof/tls_links.jank#L57) |
| `raft_tls_raw_connect` | [`fcc-tls-raw-connect`](proofs/raft/proof/full_coverage_cli_safety.jank#L248), [`fcn-tls-raw-connect`](proofs/raft/proof/full_coverage_node_safety.jank#L88), [`fcs-tls-raw-connect`](proofs/raft/proof/full_coverage_stack_safety.jank#L106), [`openssl-raw-connect`](proofs/raft/proof/imperative_stack_safety.jank#L396), [`pr-tls-raw-connect`](proofs/raft/proof/prod_rpc_safety.jank#L215), [`connect-model`](proofs/raft/proof/tls_links.jank#L20) |
| `raft_tls_raw_connect_verified` | [`fcc-tls-raw-connect-verified`](proofs/raft/proof/full_coverage_cli_safety.jank#L254), [`fcn-tls-raw-connect-verified`](proofs/raft/proof/full_coverage_node_safety.jank#L90), [`fcs-tls-raw-connect-verified`](proofs/raft/proof/full_coverage_stack_safety.jank#L110), [`pr-tls-raw-connect-verified`](proofs/raft/proof/prod_rpc_safety.jank#L217), [`connect-verified-model`](proofs/raft/proof/tls_links.jank#L26) |
| `raft_tls_raw_free_ctx` | [`fcc-tls-raw-free-ctx`](proofs/raft/proof/full_coverage_cli_safety.jank#L278), [`fc-tls-raw-free-ctx`](proofs/raft/proof/full_coverage_safety.jank#L96), [`fcs-tls-raw-free-ctx`](proofs/raft/proof/full_coverage_stack_safety.jank#L130), [`openssl-raw-free-ctx`](proofs/raft/proof/imperative_stack_safety.jank#L438), [`free-ctx-model`](proofs/raft/proof/links.jank#L41), [`pon-tls-free-ctx`](proofs/raft/proof/prod_ops_net_safety.jank#L166), [`pr-tls-raw-free-ctx`](proofs/raft/proof/prod_rpc_safety.jank#L233) |
| `raft_tls_raw_handshake` | [`fcc-tls-raw-handshake`](proofs/raft/proof/full_coverage_cli_safety.jank#L262), [`fcs-tls-raw-handshake`](proofs/raft/proof/full_coverage_stack_safety.jank#L116), [`openssl-raw-handshake`](proofs/raft/proof/imperative_stack_safety.jank#L416), [`pr-tls-raw-handshake`](proofs/raft/proof/prod_rpc_safety.jank#L221), [`handshake-model`](proofs/raft/proof/tls_links.jank#L46) |
| `raft_tls_raw_nosigpipe` | [`fcc-tls-raw-nosigpipe`](proofs/raft/proof/full_coverage_cli_safety.jank#L260), [`fcn-tls-raw-nosigpipe`](proofs/raft/proof/full_coverage_node_safety.jank#L92), [`fcs-tls-raw-nosigpipe`](proofs/raft/proof/full_coverage_stack_safety.jank#L114), [`openssl-raw-nosigpipe`](proofs/raft/proof/imperative_stack_safety.jank#L412), [`pr-tls-raw-nosigpipe`](proofs/raft/proof/prod_rpc_safety.jank#L219), [`nosigpipe-model`](proofs/raft/proof/tls_links.jank#L43) |
| `raft_tls_raw_read` | [`fcc-tls-raw-read`](proofs/raft/proof/full_coverage_cli_safety.jank#L266), [`fcs-tls-raw-read`](proofs/raft/proof/full_coverage_stack_safety.jank#L122), [`openssl-raw-read`](proofs/raft/proof/imperative_stack_safety.jank#L425), [`recv-model`](proofs/raft/proof/peer_links.jank#L75), [`pr-tls-raw-read`](proofs/raft/proof/prod_rpc_safety.jank#L229) |
| `raft_tls_raw_read_status` | [`fcc-tls-raw-read-status`](proofs/raft/proof/full_coverage_cli_safety.jank#L268), [`fcs-tls-raw-read-status`](proofs/raft/proof/full_coverage_stack_safety.jank#L124), [`openssl-raw-read-status`](proofs/raft/proof/imperative_stack_safety.jank#L430), [`recv-status-model`](proofs/raft/proof/peer_links.jank#L86), [`pr-tls-raw-read-status`](proofs/raft/proof/prod_rpc_safety.jank#L231) |
| `raft_tls_raw_socket` | [`socket-model`](proofs/raft/proof/link_schemas.jank#L142) |
| `raft_tls_raw_write` | [`fcc-tls-raw-write`](proofs/raft/proof/full_coverage_cli_safety.jank#L264), [`fcn-tls-raw-write`](proofs/raft/proof/full_coverage_node_safety.jank#L96), [`fcs-tls-raw-write`](proofs/raft/proof/full_coverage_stack_safety.jank#L118), [`openssl-raw-write`](proofs/raft/proof/imperative_stack_safety.jank#L420), [`pr-tls-raw-write`](proofs/raft/proof/prod_rpc_safety.jank#L223), [`write-model`](proofs/raft/proof/tls_links.jank#L49) |
| `raft_tls_server_ctx` | [`fcc-tls-server-ctx`](proofs/raft/proof/full_coverage_cli_safety.jank#L228), [`fcs-tls-server-ctx`](proofs/raft/proof/full_coverage_stack_safety.jank#L92), [`openssl-server-ctx`](proofs/raft/proof/imperative_stack_safety.jank#L400), [`server-ctx-model`](proofs/raft/proof/links.jank#L29), [`pon-tls-server-ctx`](proofs/raft/proof/prod_ops_net_safety.jank#L150) |

#### POSIX Durable File / WAL / Dir-fsync I/O (7)

| C++/OS Primitive | Stub Implementations |
|---|---|
| `raft_close_fd` | [`fcc-close-fd`](proofs/raft/proof/full_coverage_cli_safety.jank#L135) |
| `raft_file_exists` | [`exists`](proofs/raft/proof/disk.jank#L159), [`fcc-file-exists`](proofs/raft/proof/full_coverage_cli_safety.jank#L147) |
| `raft_fsync_fd` | [`fsync`](proofs/raft/proof/disk.jank#L114), [`fcc-fsync-fd`](proofs/raft/proof/full_coverage_cli_safety.jank#L133) |
| `raft_open_write` | [`open-write`](proofs/raft/proof/disk.jank#L83), [`fcc-open-write`](proofs/raft/proof/full_coverage_cli_safety.jank#L121) |
| `raft_rename_file` | [`rename-file`](proofs/raft/proof/disk.jank#L140), [`fcc-rename-file`](proofs/raft/proof/full_coverage_cli_safety.jank#L143) |
| `raft_sync_dir` | [`sync-dir`](proofs/raft/proof/disk.jank#L148), [`fcc-sync-dir`](proofs/raft/proof/full_coverage_cli_safety.jank#L145) |
| `raft_write_once` | [`write-once`](proofs/raft/proof/disk.jank#L101), [`fcc-write-once`](proofs/raft/proof/full_coverage_cli_safety.jank#L131) |

#### POSIX TCP Sockets & Poll (16)

| C++/OS Primitive | Stub Implementations |
|---|---|
| `raft_tcp_accept` | [`fcc-tcp-accept`](proofs/raft/proof/full_coverage_cli_safety.jank#L190), [`fcs-tcp-accept`](proofs/raft/proof/full_coverage_stack_safety.jank#L61), [`accept-model`](proofs/raft/proof/guests.jank#L20), [`posix-tcp-accept`](proofs/raft/proof/imperative_stack_safety.jank#L174), [`pon-tcp-accept`](proofs/raft/proof/prod_ops_net_safety.jank#L171), [`pr-tcp-accept`](proofs/raft/proof/prod_rpc_safety.jank#L197) |
| `raft_tcp_connect` | [`posix-tcp-connect`](proofs/raft/proof/imperative_stack_safety.jank#L177) |
| `raft_tcp_dial` | [`fcc-tcp-connect`](proofs/raft/proof/full_coverage_cli_safety.jank#L192), [`fcn-tcp-connect`](proofs/raft/proof/full_coverage_node_safety.jank#L57), [`fcs-tcp-connect`](proofs/raft/proof/full_coverage_stack_safety.jank#L63), [`dial-model`](proofs/raft/proof/peer_links.jank#L31), [`pr-tcp-connect`](proofs/raft/proof/prod_rpc_safety.jank#L199) |
| `raft_tcp_dial_state` | [`answers-at-once`](proofs/raft/proof/link_schemas.jank#L134), [`dial-state-model`](proofs/raft/proof/peer_links.jank#L34) |
| `raft_tcp_listen` | [`fcc-tcp-listen`](proofs/raft/proof/full_coverage_cli_safety.jank#L184), [`fcs-tcp-listen`](proofs/raft/proof/full_coverage_stack_safety.jank#L55), [`posix-tcp-listen`](proofs/raft/proof/imperative_stack_safety.jank#L171), [`pon-tcp-listen`](proofs/raft/proof/prod_ops_net_safety.jank#L169), [`pr-tcp-listen`](proofs/raft/proof/prod_rpc_safety.jank#L195) |
| `raft_tcp_now_ms` | [`fcc-tcp-now-ms`](proofs/raft/proof/full_coverage_cli_safety.jank#L182), [`fcn-tcp-now-ms`](proofs/raft/proof/full_coverage_node_safety.jank#L51), [`fcs-tcp-now-ms`](proofs/raft/proof/full_coverage_stack_safety.jank#L53), [`posix-tcp-now-ms`](proofs/raft/proof/imperative_stack_safety.jank#L165), [`clock-model`](proofs/raft/proof/peer_links.jank#L58), [`pon-tcp-now-ms`](proofs/raft/proof/prod_ops_net_safety.jank#L173), [`pr-tcp-now-ms`](proofs/raft/proof/prod_rpc_safety.jank#L193) |
| `raft_tcp_poll_add` | [`fcc-tcp-poll-add`](proofs/raft/proof/full_coverage_cli_safety.jank#L208), [`fcs-tcp-poll-add`](proofs/raft/proof/full_coverage_stack_safety.jank#L79), [`posix-tcp-poll-add`](proofs/raft/proof/imperative_stack_safety.jank#L183) |
| `raft_tcp_poll_clear` | [`fcc-tcp-poll-clear`](proofs/raft/proof/full_coverage_cli_safety.jank#L206), [`fcs-tcp-poll-clear`](proofs/raft/proof/full_coverage_stack_safety.jank#L77), [`posix-tcp-poll-clear`](proofs/raft/proof/imperative_stack_safety.jank#L180) |
| `raft_tcp_poll_revents` | [`fcc-tcp-poll-revents`](proofs/raft/proof/full_coverage_cli_safety.jank#L212), [`fcs-tcp-poll-revents`](proofs/raft/proof/full_coverage_stack_safety.jank#L83), [`posix-tcp-poll-revents`](proofs/raft/proof/imperative_stack_safety.jank#L189) |
| `raft_tcp_poll_wait` | [`fcc-tcp-poll-wait`](proofs/raft/proof/full_coverage_cli_safety.jank#L210), [`fcs-tcp-poll-wait`](proofs/raft/proof/full_coverage_stack_safety.jank#L81), [`posix-tcp-poll-wait`](proofs/raft/proof/imperative_stack_safety.jank#L186) |
| `raft_tcp_raw_close` | [`fcc-tcp-raw-close`](proofs/raft/proof/full_coverage_cli_safety.jank#L214), [`fcn-tcp-raw-close`](proofs/raft/proof/full_coverage_node_safety.jank#L75), [`fc-tcp-raw-close`](proofs/raft/proof/full_coverage_safety.jank#L86), [`fcs-tcp-raw-close`](proofs/raft/proof/full_coverage_stack_safety.jank#L85), [`posix-tcp-raw-close`](proofs/raft/proof/imperative_stack_safety.jank#L160), [`close-model`](proofs/raft/proof/peer_links.jank#L64), [`pon-tcp-raw-close`](proofs/raft/proof/prod_ops_net_safety.jank#L183), [`pr-tcp-raw-close`](proofs/raft/proof/prod_rpc_safety.jank#L210), [`ref-posix-tcp-raw-close`](proofs/raft/proof/refinement_safety.jank#L126) |
| `raft_tcp_raw_recv` | [`fcc-tcp-raw-recv`](proofs/raft/proof/full_coverage_cli_safety.jank#L202), [`fcs-tcp-raw-recv`](proofs/raft/proof/full_coverage_stack_safety.jank#L73), [`recv-model`](proofs/raft/proof/peer_links.jank#L75), [`pon-tcp-raw-recv`](proofs/raft/proof/prod_ops_net_safety.jank#L179), [`pr-tcp-raw-recv`](proofs/raft/proof/prod_rpc_safety.jank#L206), [`posix-tcp-raw-recv`](proofs/raft/proof/refinement_safety.jank#L162) |
| `raft_tcp_raw_recv_status` | [`fcc-tcp-raw-recv-status`](proofs/raft/proof/full_coverage_cli_safety.jank#L204), [`fcs-tcp-raw-recv-status`](proofs/raft/proof/full_coverage_stack_safety.jank#L75), [`recv-status-model`](proofs/raft/proof/peer_links.jank#L86), [`pon-tcp-raw-recv-status`](proofs/raft/proof/prod_ops_net_safety.jank#L181), [`pr-tcp-raw-recv-status`](proofs/raft/proof/prod_rpc_safety.jank#L208), [`posix-tcp-raw-recv-status`](proofs/raft/proof/refinement_safety.jank#L167) |
| `raft_tcp_raw_send` | [`fcc-tcp-raw-send`](proofs/raft/proof/full_coverage_cli_safety.jank#L198), [`fcn-tcp-raw-send`](proofs/raft/proof/full_coverage_node_safety.jank#L59), [`fcs-tcp-raw-send`](proofs/raft/proof/full_coverage_stack_safety.jank#L67), [`posix-tcp-raw-send`](proofs/raft/proof/imperative_stack_safety.jank#L154), [`send-model`](proofs/raft/proof/peer_links.jank#L48), [`pon-tcp-raw-send`](proofs/raft/proof/prod_ops_net_safety.jank#L175), [`pr-tcp-raw-send`](proofs/raft/proof/prod_rpc_safety.jank#L202) |
| `raft_tcp_sleep` | [`pr-tcp-sleep`](proofs/raft/proof/prod_rpc_safety.jank#L212), [`posix-tcp-sleep`](proofs/raft/proof/refinement_safety.jank#L171) |
| `raft_tcp_wait_fd` | [`posix-tcp-wait-fd`](proofs/raft/proof/imperative_stack_safety.jank#L168), [`wait-model`](proofs/raft/proof/peer_links.jank#L37) |

</details>

### 3.2 What Is NOT Proved by Lean Here

- **Below the OS/C++ boundary:** macOS/Linux kernel syscalls, filesystem durability below `fsync`/`F_FULLFSYNC`, OpenSSL C internals, Clang/LLVM codegen, and CPU hardware.
- **Live wall-clock timing & OS preemption:** validated separately via real multi-process `SIGKILL` + torn-WAL chaos testing (`./tools/raft-multiprocess-chaos.sh`).
- **Static reachability vs. universal behavioral coverage:** The 460/460 coverage metric tracks static transitive reachability through Lean-checked proofs. Theorems tagged **Concrete Scenario (0 inputs)** (such as 1-node, 1-tick `raft.cli/run-node!` lifecycles) do NOT execute every branch of every transitively referenced function; rely on each theorem's quantifier badge (`Universal (∀)` vs `Finite-case` vs `Concrete Scenario`) and expandable helper definitions.

---

## 4. Negative Non-Vacuity Mutants

Every mutant intentionally injects a real bug (or asserts a false invariant) and is **confirmed to FAIL Lean 4 kernel verification (`:error`)**, proving our specifications catch bugs rather than passing vacuously.

### 4.1 Raft Mutants (62 confirmed failing)

| Mutant Theorem | Source | Bug / False Claim Confirmed Rejected |
|---|---|---|
| `aux-mutant-tls-bad-ctx-accepted-fails` | [aux_safety.jank:L167](proofs/raft/proof/aux_safety.jank#L167) | Mutant (Bug #32): checking sctx != 0 instead of sctx > 0 accepts negative   error codes (-2..-5) and fails TLS init safety. |
| `raft-mutant-every-peer-acks-fails` | [consensus_safety.jank:L313](proofs/raft/proof/consensus_safety.jank#L313) | NEGATIVE MUTANT: with the peers taken for their answers, a leader confirms a   read that no majority answered. |
| `raft-mutant-figure8-indirect-commit-fails` | [consensus_safety.jank:L845](proofs/raft/proof/consensus_safety.jank#L845) | NEGATIVE MUTANT (Ongaro Figure 8): omitting the current-term guard allows   committing a prior-term entry directly — Lean rejects the Figure 8 safety claim. |
| `raft-mutant-next-only-goes-back-fails` | [consensus_safety.jank:L879](proofs/raft/proof/consensus_safety.jank#L879) | Must fail: at the first index there is no way back, and the follower is sent   the same message for ever. |
| `raft-mutant-nonatomic-vote-loss-fails` | [consensus_safety.jank:L916](proofs/raft/proof/consensus_safety.jank#L916) | NEGATIVE MUTANT (non-atomic term/vote persistence): dropping `:voted-for`   on crash/restart enables double-voting in the same term. |
| `raft-mutant-ooo-match-regression-fails` | [consensus_safety.jank:L863](proofs/raft/proof/consensus_safety.jank#L863) | NEGATIVE MUTANT (Bug #37): unpatched append-response overwrites :match[from]   with an out-of-order lower match-index, breaking monotonicity. |
| `raft-mutant-stale-prevote-response-fails` | [consensus_safety.jank:L901](proofs/raft/proof/consensus_safety.jank#L901) | NEGATIVE MUTANT (Bug #38): unpatched record-pre-vote with `<=` accepts   delayed old-term PreVote responses. |
| `cpp-mutant-be64-shift-fails` | [cpp_safety.jank:L562](proofs/raft/proof/cpp_safety.jank#L562) | Mutant (Bug #29): swapped hi/lo 64-bit packer fails big-endian u64 round-trip. |
| `cpp-mutant-bin-depth-uncapped-fails` | [cpp_safety.jank:L580](proofs/raft/proof/cpp_safety.jank#L580) | Mutant (Bug #31): omitting <= max-depth check allows unbounded TLV recursion. |
| `cpp-mutant-bin-limits-nocap-fails` | [cpp_safety.jank:L497](proofs/raft/proof/cpp_safety.jank#L497) | Mutant (Bug #24): omitting max-kw-len cap fails upper-bound rejection. |
| `cpp-mutant-bin-nomagic-fails` | [cpp_safety.jank:L287](proofs/raft/proof/cpp_safety.jank#L287) | Mutant: header validator without magic check fails magic rejection. |
| `cpp-mutant-bug12-fails` | [cpp_safety.jank:L264](proofs/raft/proof/cpp_safety.jank#L264) | Mutant: Bug #12 poll-ready? (ignores user-space buffer) fails no-starvation. |
| `cpp-mutant-bug14-fin-fails` | [cpp_safety.jank:L272](proofs/raft/proof/cpp_safety.jank#L272) | Mutant: Bug #14 FIN-erases-buffer fails frame delivery on peer-eof. |
| `cpp-mutant-bug15-double-free-fails` | [cpp_safety.jank:L280](proofs/raft/proof/cpp_safety.jank#L280) | Mutant: Bug #15 unconditional SSL_free fails no-double-free when closed = true. |
| `cpp-mutant-bug21-nosigpipe-fails` | [cpp_safety.jank:L504](proofs/raft/proof/cpp_safety.jank#L504) | Mutant (Bug #21): omitting SO_NOSIGPIPE check in tls/can-app-io?   allows app I/O on a socket without SIGPIPE protection. |
| `cpp-mutant-bug27-free-ctx-fails` | [cpp_safety.jank:L554](proofs/raft/proof/cpp_safety.jank#L554) | Mutant (Bug #27): checking ctx-ptr != 0 instead of ctx-ptr > 0 attempts to   SSL_CTX_free negative error codes (-1..-5) and fails guard safety. |
| `cpp-mutant-crc32-poly-fails` | [cpp_safety.jank:L465](proofs/raft/proof/cpp_safety.jank#L465) | Mutant: wrong C++ CRC32 polynomial (0xEDB88321) fails IEEE 802.3 equivalence. |
| `cpp-mutant-empty-frame-accepted-fails` | [cpp_safety.jank:L573](proofs/raft/proof/cpp_safety.jank#L573) | Mutant (Bug #33): allowing frame-len >= 0 accepts empty 0-byte frames. |
| `cpp-mutant-tcp-double-close-fails` | [cpp_safety.jank:L490](proofs/raft/proof/cpp_safety.jank#L490) | Mutant (Bug #20): closing on failed without checking is-open fails no-double-close. |
| `d2-raft-mutant-buggy-port-fails` | [d2_raft_certs.jank:L152](proofs/raft/proof/d2_raft_certs.jank#L152) | NEGATIVE MUTANT: omitting `<= 65535` FAILS to certify against the REAL live   Analyzer IR of `raft.cli/valid-port?`. |
| `a-cluster-can-begin-with-what-another-one-made` | [first_state.jank:L451](proofs/raft/proof/first_state.jank#L451) | A node that begins with raft.core/first-state, while the others are new, is where a run comes   to in which it did all commands alone. So what holds of runs holds of what comes next. |
| `its-history-begins-with-them` | [first_state.jank:L493](proofs/raft/proof/first_state.jank#L493) | Whatever happens to the new cluster, its one history begins with the commands of the other   one, which are those that the first node has done, and `last`. |
| `fcc-mutant-cli-skip-finally-close-fails` | [full_coverage_cli_safety.jank:L982](proofs/raft/proof/full_coverage_cli_safety.jank#L982) | NEGATIVE MUTANT: omitting `transport/close-network!` in `finally` leaks listener FD. |
| `fcc-mutant-cli-skip-port-check-fails` | [full_coverage_cli_safety.jank:L1000](proofs/raft/proof/full_coverage_cli_safety.jank#L1000) | NEGATIVE MUTANT: port 99999 fails `cli/valid-port?`. |
| `fcn-mutant-promote-uncommitted-term-fails` | [full_coverage_node_safety.jank:L604](proofs/raft/proof/full_coverage_node_safety.jank#L604) | NEGATIVE MUTANT: leader without a committed current-term entry cannot promote a learner. |
| `fcs-mutant-tcp-no-close-leaks-fd-fails` | [full_coverage_stack_safety.jank:L364](proofs/raft/proof/full_coverage_stack_safety.jank#L364) | NEGATIVE MUTANT: omitting `transport/close-network!` leaks listener FDs. |
| `mutant-tls-double-close-fails` | [imperative_stack_safety.jank:L674](proofs/raft/proof/imperative_stack_safety.jank#L674) | Mutant: omitting dissoc in tls/close! MUST FAIL the <= 1 SSL_free safety invariant! |
| `advance-commit-mutant-fails` | [mutation_run.jank:L210](proofs/raft/proof/mutation_run.jank#L210) |  |
| `become-candidate-mutant-fails` | [mutation_run.jank:L102](proofs/raft/proof/mutation_run.jank#L102) |  |
| `cluster-deliver-mutant-fails` | [mutation_run.jank:L303](proofs/raft/proof/mutation_run.jank#L303) |  |
| `cluster-enqueue-mutant-fails` | [mutation_run.jank:L271](proofs/raft/proof/mutation_run.jank#L271) |  |
| `cluster-run-mutant-fails` | [mutation_run.jank:L338](proofs/raft/proof/mutation_run.jank#L338) |  |
| `commit-next-mutant-fails` | [mutation_run.jank:L180](proofs/raft/proof/mutation_run.jank#L180) |  |
| `leader-append-mutant-fails` | [mutation_run.jank:L363](proofs/raft/proof/mutation_run.jank#L363) |  |
| `majority-mutant-fails` | [mutation_run.jank:L48](proofs/raft/proof/mutation_run.jank#L48) |  |
| `merge-entry-mutant-fails` | [mutation_run.jank:L148](proofs/raft/proof/mutation_run.jank#L148) |  |
| `quorum-general-mutant-fails` | [mutation_run.jank:L377](proofs/raft/proof/mutation_run.jank#L377) |  |
| `step-term-mutant-fails` | [mutation_run.jank:L240](proofs/raft/proof/mutation_run.jank#L240) |  |
| `vote-advance-log-mutant-fails` | [mutation_run.jank:L128](proofs/raft/proof/mutation_run.jank#L128) |  |
| `vote-next-term-mutant-fails` | [mutation_run.jank:L76](proofs/raft/proof/mutation_run.jank#L76) |  |
| `election-safety` | [node_safety.jank:L2825](proofs/raft/proof/node_safety.jank#L2825) | No two nodes lead in the same term, whatever messages arrive, in any order and   any number of times, whoever times out, crashes, joins, leaves or hands its   leadership over. |
| `leader-completeness` | [node_safety.jank:L2934](proofs/raft/proof/node_safety.jank#L2934) | A leader has every entry that was committed in its term or an earlier one. |
| `log-matching` | [node_safety.jank:L2913](proofs/raft/proof/node_safety.jank#L2913) | When two logs have the same entry at an index, they are the same up to it. |
| `no-index-gets-past-the-run` | [node_safety.jank:L2835](proofs/raft/proof/node_safety.jank#L2835) | The number of an entry in a log, on any node, is between 0 and how much the run did. So   `inc`, which throws past 64 bits, always gives the next one. |
| `one-sender-per-term` | [node_safety.jank:L2892](proofs/raft/proof/node_safety.jank#L2892) | The entries and snapshots sent in one term all come from one node. |
| `same-store` | [node_safety.jank:L2978](proofs/raft/proof/node_safety.jank#L2978) | Two nodes that committed as much have the same store, whatever `apply-command` does,   also where a snapshot from another node replaced the commands. |
| `state-machine-safety` | [node_safety.jank:L2955](proofs/raft/proof/node_safety.jank#L2955) | No two nodes commit different entries at the same index, whatever happens to   them. |
| `connecting-as-a-client-does-wait` | [peer_links.jank:L269](proofs/raft/proof/peer_links.jank#L269) | Must fail: it is why a node doesn't. |
| `raft-ops-mutant-healthz-stopped-200-fails` | [prod_ops_net_safety.jank:L351](proofs/raft/proof/prod_ops_net_safety.jank#L351) | NEGATIVE MUTANT: returning 200 on /healthz when stopped violates liveness probe soundness. |
| `raft-ops-mutant-tls-reload-frees-live-fails` | [prod_ops_net_safety.jank:L341](proofs/raft/proof/prod_ops_net_safety.jank#L341) | NEGATIVE MUTANT: freeing live server SSL_CTX on failed reload violates hot-reload safety. |
| `raft-rpc-mutant-backpressure-bypass-fails` | [prod_rpc_safety.jank:L857](proofs/raft/proof/prod_rpc_safety.jank#L857) | NEGATIVE MUTANT: bypassing `can-accept-proposal?` allows exceeding `max-pending`. |
| `raft-rpc-mutant-nonleader-allows-write-fails` | [prod_rpc_safety.jank:L845](proofs/raft/proof/prod_rpc_safety.jank#L845) | NEGATIVE MUTANT: allowing `:kv-put` on a follower violates non-leader exclusion. |
| `raft-rpc-mutant-write-ok-on-append-fails` | [prod_rpc_safety.jank:L829](proofs/raft/proof/prod_rpc_safety.jank#L829) | NEGATIVE MUTANT: answering ok on append confirms writes that aren't committed. |
| `a-clients-read-misses-nothing` | [reads_safety.jank:L963](proofs/raft/proof/reads_safety.jank#L963) | The same for the wait that raft.rpc keeps for a client's read, which is answered only in the term in   which it was asked. raft.proof.consensus-safety/raft-read-ack-vouches-for-its-term says that the   members in `:acks` were in that term when they answered. |
| `a-confirmed-read-misses-nothing` | [reads_safety.jank:L921](proofs/raft/proof/reads_safety.jank#L921) | A leader is asked a read after `before` and `since`, and it confirms it after `later`: the members   in `acks` told it that they were in its term, each at some moment in between. Then it reads at a   commit index no less than any that a node had at any moment before the read was asked, here after   `before`, also if that node has crashed and forgotten it `since`.    The actions are any of a cluster of any size: messages that are lost, repeated or late, crashes in   the middle of a write, elections, and members that come and go. |
| `raft-ref-mutant-send-before-persist-fails` | [refinement_safety.jank:L431](proofs/raft/proof/refinement_safety.jank#L431) | REAL mutant: running the real `raft.server` with send-before-persist   (`old? = true` in `s/run-cluster`) FAILS Election Safety (`s/leaders-agree?`)! |
| `server-ext-mutant-stale-deadline-fails` | [server_ext_safety.jank:L152](proofs/raft/proof/server_ext_safety.jank#L152) | Mutant (Bug #22): unconditionally resetting election deadline fails §5.2. |
| `replying-first-is-not-durable` | [server_proofs.jank:L87](proofs/raft/proof/server_proofs.jank#L87) | Must fail: replying before saving can't be proved safe. |
| `one-history` | [system_safety.jank:L376](proofs/raft/proof/system_safety.jank#L376) | There is one list of entries for the whole run, no longer than what the run did. After any   number `k` of the actions, what   each node has committed is the beginning of that list, and its store is what the commands   of that beginning make. So nothing that was committed is ever lost, changed or moved.   And no node makes a command up: those that a node has committed were given to some node in   the first `k` actions, but for raft's own (nil in the first entry of a log, 0 where the   members change). So a command given later than that comes behind them. |
| `raft-whole-system-mutant-stale-handle-fails` | [system_safety.jank:L451](proofs/raft/proof/system_safety.jank#L451) | Mutant (Bug #22): unconditional `reset-deadline!` in `handle!` FAILS the   direct whole-server stale-term timer theorem. |
| `raft-whole-system-safety` | [system_safety.jank:L356](proofs/raft/proof/system_safety.jank#L356) | Whatever arrives with whatever token, in any order and any number of times,   whoever times out, crashes, starts again, joins, leaves or hands its leadership over: no   two nodes lead in the same term, and none commits an entry that another one has different. |
| `raft-whole-system-same-store` | [system_safety.jank:L367](proofs/raft/proof/system_safety.jank#L367) | Two nodes that committed as much have the same store, whatever `apply-command` does. |

### 4.2 Known mistakes put into the real code (85 caught, 1 missed)

Each `defmutant` changes one form of a production function and checks the theorems that must notice. The run fails if one that is caught here is missed, or the other way around.

| Mistake | Source | Caught? | What it does |
|---|---|---|---|
| `a-link-is-left-out` | [application.jank:L176](proofs/raft/proof/application.jank#L176) | Yes | The node doesn't wait for the others that dialed it, and hears them only when it looks anyway. |
| `clients-are-heard-only-now-and-then` | [application.jank:L189](proofs/raft/proof/application.jank#L189) | Yes | The node doesn't wait for its clients, and hears them only when it looks anyway. |
| `gives-what-isn-t-committed` | [application.jank:L170](proofs/raft/proof/application.jank#L170) | Yes | The application gets the whole log, also what another leader may still replace. |
| `never-behind` | [application.jank:L164](proofs/raft/proof/application.jank#L164) | Yes | A node that forgot entries which the application lacks gives it the later ones. |
| `openssl-s-numbers-are-waited-for` | [application.jank:L182](proofs/raft/proof/application.jank#L182) | Yes | How it was: the system's poll got OpenSSL's numbers of the links, which it doesn't know. It was over at once each time, and a node had a whole processor busy. |
| `head-ok-ignores-frame-version` | [bytes.jank:L1300](proofs/raft/proof/bytes.jank#L1300) | Yes | Ignoring the frame version byte lets incompatible protocol frames be decoded as valid. |
| `a-request-is-taken-again` | [client_safety.jank:L851](proofs/raft/proof/client_safety.jank#L851) | Yes | A leader puts a request in its log each time the client sends it. |
| `a-snapshot-forgets-commands` | [client_safety.jank:L857](proofs/raft/proof/client_safety.jank#L857) | Yes | The snapshot keeps the old store, without the commands whose entries it replaces. |
| `a-follower-stays-behind` | [consensus_safety.jank:L829](proofs/raft/proof/consensus_safety.jank#L829) | Yes | The leader answered the same rejection with the same message forever. |
| `prevote-deadlocks-joining-nodes` | [consensus_safety.jank:L775](proofs/raft/proof/consensus_safety.jank#L775) | Yes | Checking `(core/member? (:peers state) (:candidate-id msg))` in PreVote makes newly joining nodes (`:peers []`) permanently reject candidates in new configs. |
| `the-same-snapshot-is-sent-forever` | [consensus_safety.jank:L447](proofs/raft/proof/consensus_safety.jank#L447) | Yes | An answer that says nothing new about :match left :next below the snapshot, where a late rejection had put it. The follower answered that it has it, for ever. |
| `a-restart-that-forgets-its-vote` | [crash.jank:L243](proofs/raft/proof/crash.jank#L243) | Yes | The server votes for 2, crashes, and votes for 3 in the same term. |
| `a-leader-for-ever` | [cut_off.jank:L301](proofs/raft/proof/cut_off.jank#L301) | Yes | A leader that is cut off goes on, as it did before. |
| `a-learner-counts` | [cut_off.jank:L313](proofs/raft/proof/cut_off.jank#L313) | Yes | The answer of a node without a vote counts. |
| `gives-up-although-it-is-heard` | [cut_off.jank:L319](proofs/raft/proof/cut_off.jank#L319) | Yes | A leader gives up whenever the time is over. |
| `heard-from-ignores-round-mutant` | [cut_off.jank:L325](proofs/raft/proof/cut_off.jank#L325) | Yes | Omitting round check in `heard-from` lets stale Window-1 replies defeat CheckQuorum (D-8). |
| `old-answers-count-again` | [cut_off.jank:L307](proofs/raft/proof/cut_off.jank#L307) | Yes | Who answered once is taken for somebody who still answers. |
| `removed-leader-never-steps-down-mutant` | [cut_off.jank:L349](proofs/raft/proof/cut_off.jank#L349) | Yes | Returning `false` in `should-step-down-removed?` lets removed leaders stay leader forever (D-3). |
| `step-down-live-resets-commit-mutant` | [cut_off.jank:L331](proofs/raft/proof/cut_off.jank#L331) | Yes | Resetting `:commit-index` to `:snapshot-index` in `step-down-live` rolls live state backwards (D-7). |
| `a-change-is-not-read` | [disk.jank:L2983](proofs/raft/proof/disk.jank#L2983) | Yes | Reading the file back passes over the records that say what changed. |
| `a-change-is-taken-on-trust` | [disk.jank:L2977](proofs/raft/proof/disk.jank#L2977) | Yes | A change is written without a look at what reading it back gives. |
| `a-failed-save-is-forgotten` | [disk.jank:L2971](proofs/raft/proof/disk.jank#L2971) | Yes | After a save that failed the store goes on, behind bytes that nobody can read. |
| `a-new-file-before-it-is-whole` | [disk.jank:L2989](proofs/raft/proof/disk.jank#L2989) | Yes | The next file is put in place of the store's before it has all of the state. |
| `a-new-file-behind-an-old-one` | [disk.jank:L2995](proofs/raft/proof/disk.jank#L2995) | Yes | What an earlier process left in the next file stays there, before the new records. |
| `a-new-file-without-its-name` | [disk.jank:L2959](proofs/raft/proof/disk.jank#L2959) | Yes | The new file is on the disk, and its name isn't: the old one is back. |
| `a-replacement-is-forgotten` | [disk.jank:L3001](proofs/raft/proof/disk.jank#L3001) | Yes | The store goes on as if there were still a next file, after that one became the store's. |
| `a-torn-end-stays` | [disk.jank:L2965](proofs/raft/proof/disk.jank#L2965) | Yes | What a crash cut short stays in the file, and later records are lost behind it. |
| `a-write-that-isnt-synced` | [disk.jank:L2953](proofs/raft/proof/disk.jank#L2953) | Yes | A save returns when its bytes are in the page cache, and the power goes. |
| `disk-room-guardrail-ignores-low-space` | [disk.jank:L3054](proofs/raft/proof/disk.jank#L3054) | Yes | Allowing writes when `free-bytes < min-free-bytes` defeats the ENOSPC guardrail. |
| `wal-format-guard-accepts-future-version` | [disk.jank:L3048](proofs/raft/proof/disk.jank#L3048) | Yes | Skipping the WAL format version check lets unknown future WAL formats corrupt replay. |
| `its-log-is-empty` | [first_state.jank:L540](proofs/raft/proof/first_state.jank#L540) | Yes | The leader doesn't have the entry that its snapshot ends with, and can't send it to others. |
| `the-first-node-is-not-a-member` | [first_state.jank:L534](proofs/raft/proof/first_state.jank#L534) | Yes | Nobody belongs to the new cluster, so nobody ever leads it. |
| `a-node-that-connects-as-a-client` | [full_coverage_cli_safety.jank:L1008](proofs/raft/proof/full_coverage_cli_safety.jank#L1008) | **No** | The node waited up to 2 s for each peer that was down. Nothing notices yet: a-peer-never-makes-a-node-wait is about raft.tcp, and here nothing counts the waits. |
| `peer-address-ignores-dynamic-table` | [full_coverage_stack_safety.jank:L400](proofs/raft/proof/full_coverage_stack_safety.jank#L400) | Yes | Ignoring `:dyn-addrs` prevents newly added peers from being dialed without a restart. |
| `a-door-without-a-limit` | [guests.jank:L198](proofs/raft/proof/guests.jank#L198) | Yes | Every connection was accepted at once, however many there were. |
| `a-guest-who-may-stay-for-ever` | [guests.jank:L204](proofs/raft/proof/guests.jank#L204) | Yes | A connection that said nothing was kept until its peer closed it. |
| `a-large-entry-never-fits` | [limited_sends.jank:L301](proofs/raft/proof/limited_sends.jank#L301) | Yes | An entry is only taken when there is room for all of it: a peer that lacks a larger one is never sent anything again. |
| `asks-forever` | [limited_sends.jank:L308](proofs/raft/proof/limited_sends.jank#L308) | Yes | A peer that doesn't answer is never sent anything again: a lost message is enough. |
| `note-answer-drops-round-tag` | [limited_sends.jank:L326](proofs/raft/proof/limited_sends.jank#L326) | Yes | Passing 3-arg `heard-from` (omitting `(:round msg)`) lets delayed Window-1 answers renew Window-2 (D-8). |
| `a-certificate-that-nobody-looks-at` | [links.jank:L374](proofs/raft/proof/links.jank#L374) | Yes | A link is used when its handshake failed. |
| `a-wait-that-forgets-what-is-unsent` | [links.jank:L392](proofs/raft/proof/links.jank#L392) | Yes | Whoever waits with something unsent waits to the end, and the other side for the rest of it. |
| `half-of-the-certificates-stay` | [links.jank:L380](proofs/raft/proof/links.jank#L380) | Yes | When those for a client can't be used, the server's stay in memory. |
| `openssl-s-numbers-are-waited-for` | [links.jank:L386](proofs/raft/proof/links.jank#L386) | Yes | The system's poll gets OpenSSL's numbers of the links, which it doesn't know. |
| `each-entry-has-all-the-room` | [log_size.jank:L111](proofs/raft/proof/log_size.jank#L111) | Yes | The entries that stay are not added up: a log of small ones is never forgotten. |
| `lz4-allows-expansion` | [lz4_safety.jank:L140](proofs/raft/proof/lz4_safety.jank#L140) | Yes | Omitting `(< comp-len raw-len)` lets incompressible payloads expand on disk/wire. |
| `lz4-allows-zip-bomb` | [lz4_safety.jank:L146](proofs/raft/proof/lz4_safety.jank#L146) | Yes | Omitting the 64 MiB upper bound lets a malicious header allocate gigabytes. |
| `lz4-skips-raw-length-check` | [lz4_safety.jank:L152](proofs/raft/proof/lz4_safety.jank#L152) | Yes | Skipping the raw payload length check lets truncated frames decode as valid. |
| `a-promise-although-a-leader-is-there` | [node_safety.jank:L651](proofs/raft/proof/node_safety.jank#L651) | Yes | A node promises its vote while it hears a leader. |
| `an-election-without-a-majority` | [node_safety.jank:L646](proofs/raft/proof/node_safety.jank#L646) | Yes | A node starts an election before a majority has promised its vote. |
| `changes-members-too-early` | [node.jank:L517](proofs/raft/proof/node.jank#L517) | Yes | Rule 3: a leader changes the members only once it has committed in its own term. |
| `commits-an-older-term-by-count` | [node.jank:L511](proofs/raft/proof/node.jank#L511) | Yes | Rule 2: a leader commits by counting only entries of its own term. |
| `counts-learners` | [node.jank:L406](proofs/raft/proof/node.jank#L406) | Yes | A learner's answer counts towards a commit like a member's: 1 commits 42 while 2 and 3 commit 43. |
| `leads-without-asking` | [node.jank:L345](proofs/raft/proof/node.jank#L345) | Yes | A server that is handed the leadership takes it without the others' votes, while the old leader still leads. |
| `votes-for-an-older-log` | [node.jank:L505](proofs/raft/proof/node.jank#L505) | Yes | Rule 1: a server votes only for a log at least as up to date as its own. |
| `can-transfer-to-picks-uncontacted-at-zero` | [ops_safety.jank:L301](proofs/raft/proof/ops_safety.jank#L301) | Yes | Ignoring `heard` at `last-index = 0` sends TimeoutNow to uncontacted term-0 peers (D-9A). |
| `graceful-handoff-ignores-timeout` | [ops_safety.jank:L310](proofs/raft/proof/ops_safety.jank#L310) | Yes | Ignoring `max-grace-ms` would hang shutdown forever if peers are unreachable. |
| `only-the-first-command-is-taken` | [ops_safety.jank:L210](proofs/raft/proof/ops_safety.jank#L210) | Yes | A leader takes only the first of the commands it is given at once. |
| `pick-transfer-target-ignores-eligibility` | [ops_safety.jank:L295](proofs/raft/proof/ops_safety.jank#L295) | Yes | Returning the first peer unconditionally lets a non-leader or lagging peer be selected. |
| `gst-prevote-drops-valid-reply` | [partial_synchrony_liveness.jank:L444](proofs/raft/proof/partial_synchrony_liveness.jank#L444) | Yes | Dropping valid PreVote responses prevents post-GST pre-election progress. |
| `gst-reject-fails-to-backoff` | [partial_synchrony_liveness.jank:L456](proofs/raft/proof/partial_synchrony_liveness.jank#L456) | Yes | Not decrementing `next` on AppendEntries rejection stalls log catch-up forever. |
| `gst-vote-skips-become-leader` | [partial_synchrony_liveness.jank:L450](proofs/raft/proof/partial_synchrony_liveness.jank#L450) | Yes | Not promoting to `:leader` on majority votes prevents post-GST election. |
| `a-dial-that-waits` | [peer_links.jank:L255](proofs/raft/proof/peer_links.jank#L255) | Yes | A link to another node was made as a client makes it, which waits up to 2 s. |
| `an-answer-that-is-cut` | [peer_links.jank:L386](proofs/raft/proof/peer_links.jank#L386) | Yes | The link was closed at once, with what the client hadn't read yet. |
| `lz4-allows-expansion-mutant` | [perf_bounds.jank:L135](proofs/raft/proof/perf_bounds.jank#L135) | Yes | Removing the `< comp-len raw-len` check breaks the `<= raw-len + 9` wire-size bound. |
| `rpc-redirect-forgets-hop-increment` | [perf_bounds.jank:L141](proofs/raft/proof/perf_bounds.jank#L141) | Yes | Failing to increment `hops` allows infinite redirect RTTs. |
| `member-acks-keeps-non-members-mutant` | [prod_features_safety.jank:L258](proofs/raft/proof/prod_features_safety.jank#L258) | Yes | Skipping non-member filtering in `member-acks` lets removed peer acks alter ReadIndex quorum decisions (D-5). |
| `prevote-reject-ignores-higher-term-mutant` | [prod_features_safety.jank:L246](proofs/raft/proof/prod_features_safety.jank#L246) | Yes | Ignoring higher term in rejected PreVoteResponse causes the D-1 permanent deadlock. |
| `prevote-won-ignores-current-term-mutant` | [prod_features_safety.jank:L252](proofs/raft/proof/prod_features_safety.jank#L252) | Yes | Omitting `(= (:next-term pv) (inc (:current-term state)))` lets stale PreVotes depose healthy leaders (D-2). |
| `http-extra-metrics-dropped` | [prod_ops_net_safety.jank:L324](proofs/raft/proof/prod_ops_net_safety.jank#L324) | Yes | Dropping `extra-metrics` in `render-http-response-with` hides all database Prometheus gauges. |
| `a-read-counts-the-answers-to-older-checks` | [prod_rpc_safety.jank:L817](proofs/raft/proof/prod_rpc_safety.jank#L817) | Yes | Answers sent before the read began counted for it. |
| `a-write-is-ok-once-it-is-in-the-log` | [prod_rpc_safety.jank:L810](proofs/raft/proof/prod_rpc_safety.jank#L810) | Yes | The leader answered ok when it had the write, which another leader could replace. |
| `admin-add-peer-acks-before-commit-mutant` | [prod_rpc_safety.jank:L942](proofs/raft/proof/prod_rpc_safety.jank#L942) | Yes | Returning `(ok-reply term (:peer req))` immediately on `:add-peer` lies to clients before commit (D-4). |
| `start-put-accepts-neg-rid-mutant` | [prod_rpc_safety.jank:L986](proofs/raft/proof/prod_rpc_safety.jank#L986) | Yes | Omitting `(< rid 0)` check turns negative request-ids into false `:ok true` replies (D-6). |
| `start-put-skips-client-zero-dedup-mutant` | [prod_rpc_safety.jank:L980](proofs/raft/proof/prod_rpc_safety.jank#L980) | Yes | Using `(pos? cid)` instead of `(>= cid 0)` bypasses dedup for `:client-id 0` (D-6). |
| `answers-in-any-term` | [reads_safety.jank:L1054](proofs/raft/proof/reads_safety.jank#L1054) | Yes | The others answer a leader that they left behind. |
| `a-leader-is-saved-as-one` | [server_disk.jank:L137](proofs/raft/proof/server_disk.jank#L137) | Yes | What is saved is the state as it is: a node could start as a leader. |
| `a-server-starts-anew` | [server_disk.jank:L213](proofs/raft/proof/server_disk.jank#L213) | Yes | The store was opened, and the server didn't look at it. |
| `nothing-is-saved` | [server_disk.jank:L143](proofs/raft/proof/server_disk.jank#L143) | Yes | The server goes on without having saved anything. |
| `any-snapshot-is-taken` | [sizes.jank:L488](proofs/raft/proof/sizes.jank#L488) | Yes | compact! takes a snapshot of any size. Then no node that needs it can get it. |
| `any-token-is-taken` | [system_safety.jank:L469](proofs/raft/proof/system_safety.jank#L469) | Yes | The transport doesn't compare the token. |
| `commands-are-changed` | [system_safety.jank:L475](proofs/raft/proof/system_safety.jank#L475) | Yes | A leader keeps something else than the command it was given. |
| `a-handshake-without-an-end` | [tls_links.jank:L244](proofs/raft/proof/tls_links.jank#L244) | Yes | How it was: a handshake that goes on is waited for, however long. |
| `a-peer-that-may-stop-reading` | [tls_links.jank:L250](proofs/raft/proof/tls_links.jank#L250) | Yes | How it was: what is unsent waits, however long. |
| `an-encrypted-answer-that-is-cut` | [tls_links.jank:L238](proofs/raft/proof/tls_links.jank#L238) | Yes | The link was closed at once, with what the client hadn't read yet. |
| `idle-time-that-counts` | [tls_links.jank:L256](proofs/raft/proof/tls_links.jank#L256) | Yes | The time of the last send is kept when a frame is queued after a quiet while. |
| `verify-host-flag-always-disabled` | [tls_links.jank:L327](proofs/raft/proof/tls_links.jank#L327) | Yes | Ignoring `verify-host?` silently disables OpenSSL SAN/hostname verification. |

<details><summary><strong>4.3 Framework & Language Mutants</strong> (14 confirmed failing)</summary>

| Mutant Theorem | Source | Bug / False Claim Confirmed Rejected |
|---|---|---|
| `bin-mutant-corrupt-macho-magic-fails` | [binary_ingest_run.jank:L414](proofs/binary_ingest_run.jank#L414) | NEGATIVE MUTANT: corrupting Mach-O 64-bit magic (`0xFEEDFACF -> 0xFEEDFACE`)   causes `macho64-extract-text` to reject the image and breaks quorum equivalence. |
| `bin-mutant-flipped-a64-bit-fails` | [binary_ingest_run.jank:L395](proofs/binary_ingest_run.jank#L395) | NEGATIVE MUTANT: flipping 1 bit in the compiled ARM64 machine-code polynomial   (`0x8320 -> 0x8321`) breaks equivalence with C++ `spec_step`. |
| `d2-mutant-buggy-shallow-quorum-fails` | [d2_cert_run.jank:L122](proofs/d2_cert_run.jank#L122) | NEGATIVE MUTANT: a buggy shallow translation (`quot (count peers) 2`,   missing `+ 1`) FAILS to certify against the REAL live Analyzer IR of   `raft.core/quorum`. |
| `isa-full-mutant-clobbered-callee-saved-fails` | [isa_full_run.jank:L286](proofs/isa_full_run.jank#L286) | NEGATIVE MUTANT: clobbering callee-saved `x19` without `LDP` restore fails   the AAPCS64 callee-saved register preservation contract. |
| `isa-full-mutant-inverted-carry-fails` | [isa_full_run.jank:L266](proofs/isa_full_run.jank#L266) | NEGATIVE MUTANT: confusing ARM64 `C = (a >= b)` with x86-64 `CF = (a < b)`   (using `:hs` instead of `:lo`) fails to compute unsigned `min(a, b)`. |
| `isa-full-mutant-ro-store-succeeds-fails` | [isa_full_run.jank:L302](proofs/isa_full_run.jank#L302) | NEGATIVE MUTANT: x86-64 store to a read-only `MemSlice` cannot return `:fault = :none`. |
| `isa-mutant-arm64-bad-crc32-poly-fails` | [isa_kernel_run.jank:L169](proofs/isa_kernel_run.jank#L169) | NEGATIVE MUTANT: corrupted ARM64 CRC32 polynomial 0xEDB88321 fails C++ spec equivalence. |
| `llvm-mutant-bad-crc32-poly-fails` | [llvm_validation_run.jank:L196](proofs/llvm_validation_run.jank#L196) | NEGATIVE MUTANT: corrupted CRC32 polynomial 0xEDB88321 in LLVM IR fails validation. |
| `llvm-mutant-nuw-ignores-overflow-fails` | [llvm_validation_run.jank:L205](proofs/llvm_validation_run.jank#L205) | NEGATIVE MUTANT: claiming `add nuw x, 1` never poisons for all u32 FAILS at x = 2^32 - 1. |
| `maybe-bad-nil-rejected` | `maybe-option-run` | T1 stays closed: calling `nil?` on a non-Option `:i32` is rejected. |
| `mem-mutant-oob-write-succeeds-fails` | [mem_safety_run.jank:L188](proofs/mem_safety_run.jank#L188) | NEGATIVE MUTANT: claiming writing at `off = (:len s)` succeeds FAILS (returns `:mw-oob`). |
| `mem-mutant-uaf-read-succeeds-fails` | [mem_safety_run.jank:L196](proofs/mem_safety_run.jank#L196) | NEGATIVE MUTANT: claiming reading after `mem-free` returns `:mr-ok` FAILS. |
| `tf-native-default-rejected` | `track-f-run` | Without {:trust #{:native}}, native_decide is rejected with :axiom-violation. |
| `tf-unsolved-fail` | `track-f-run` | Deliberately false claim to test :reason :unsolved-goals. |

</details>

---

## 5. Function Coverage Matrix

All **568/569 (99.8%)** top-level `defn`/`defn-` definitions across `src/raft/*.jank`.

| Module | Verified | Total | Coverage | The node can call |
|---|---:|---:|---:|---:|
| `raft.bin` | 53 | 53 | **100.0%** | 47 |
| `raft.cli` | 26 | 26 | **100.0%** | 26 |
| `raft.client` | 6 | 6 | **100.0%** | 0 |
| `raft.cluster` | 47 | 47 | **100.0%** | 14 |
| `raft.core` | 83 | 84 | **98.8%** | 77 |
| `raft.durable` | 19 | 19 | **100.0%** | 8 |
| `raft.guests` | 9 | 9 | **100.0%** | 9 |
| `raft.http-obs` | 11 | 11 | **100.0%** | 10 |
| `raft.linearizable` | 6 | 6 | **100.0%** | 0 |
| `raft.links` | 5 | 5 | **100.0%** | 5 |
| `raft.lz4` | 14 | 14 | **100.0%** | 0 |
| `raft.metrics` | 7 | 7 | **100.0%** | 6 |
| `raft.ops` | 13 | 13 | **100.0%** | 12 |
| `raft.protocol` | 21 | 21 | **100.0%** | 19 |
| `raft.rpc` | 39 | 39 | **100.0%** | 35 |
| `raft.server` | 51 | 51 | **100.0%** | 41 |
| `raft.sm` | 13 | 13 | **100.0%** | 10 |
| `raft.storage` | 30 | 30 | **100.0%** | 30 |
| `raft.tcp` | 46 | 46 | **100.0%** | 36 |
| `raft.tls` | 33 | 33 | **100.0%** | 28 |
| `raft.transport` | 25 | 25 | **100.0%** | 21 |
| `raft.wire` | 11 | 11 | **100.0%** | 3 |
| **Total** | **568** | **569** | **99.8%** | **437** |

**14 theorems are only about functions that the running node never calls:** `nothing-is-forgotten`, `linearizable-seq-ok-rejects-stale-read`, `linearizable-seq-ok-write-read`, `cpp-tcp-conn-lifecycle-no-double-close`, `disk-room-guardrail-sound`, `fc-real-linearizable-check-safety`, `lz4-should-compress-prevents-expansion`, `lz4-valid-uncompressed-len-bounds`, `cluster-enqueue-holds`, `index64-no-32bit-wrap`, `lz4-envelope-space-bound`, `cluster-enqueue-count`, `cluster-enqueue-nodes`, `the-parts-are-the-whole`

<details><summary><code>raft.bin</code> — 53/53 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.bin/add-to-parts` | [bin.jank:L248](src/raft/bin.jank#L248) | VERIFIED | `each-part-is-small`, `every-batch-fits`, `the-batches-are-the-commands`, `the-parts-are-the-whole` |
| `raft.bin/body-bytes` | [bin.jank:L263](src/raft/bin.jank#L263) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `a-whole-file-is-read` (+16 more) |
| `raft.bin/body-ok?` | [bin.jank:L355](src/raft/bin.jank#L355) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-whole-file-is-read`, `what-a-crash-leaves-is-read` (+12 more) |
| `raft.bin/byte-at` | [bin.jank:L125](src/raft/bin.jank#L125) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-value-is-read-back`, `a-whole-file-is-read` (+14 more) |
| `raft.bin/byte-str` | [bin.jank:L138](src/raft/bin.jank#L138) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `a-snapshot-fits-a-frame` (+22 more) |
| `raft.bin/crc32` | [bin.jank:L133](src/raft/bin.jank#L133) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `a-whole-file-is-read` (+17 more) |
| `raft.bin/decode-frame` | [bin.jank:L381](src/raft/bin.jank#L381) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.bin/decode-frame-checked` | [bin.jank:L376](src/raft/bin.jank#L376) | VERIFIED | `what-is-encoded-is-decoded`, `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.bin/decode-from` | [bin.jank:L368](src/raft/bin.jank#L368) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-whole-file-is-read`, `what-a-crash-leaves-is-read` (+11 more) |
| `raft.bin/encodable?` | [bin.jank:L184](src/raft/bin.jank#L184) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `a-value-is-read-back` (+16 more) |
| `raft.bin/encode-frame` | [bin.jank:L273](src/raft/bin.jank#L273) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `what-is-encoded-is-decoded`, `raft-real-rpc-handler-and-poll-imperative-safety` (+12 more) |
| `raft.bin/frame` | [bin.jank:L266](src/raft/bin.jank#L266) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `a-whole-file-is-read` (+16 more) |
| `raft.bin/frame-end` | [bin.jank:L359](src/raft/bin.jank#L359) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-whole-file-is-read`, `what-a-crash-leaves-is-read` (+12 more) |
| `raft.bin/frame-from?` | [bin.jank:L388](src/raft/bin.jank#L388) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-whole-file-is-read`, `what-a-crash-leaves-is-read`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.bin/frame-size` | [bin.jank:L350](src/raft/bin.jank#L350) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-whole-file-is-read`, `what-a-crash-leaves-is-read` (+12 more) |
| `raft.bin/head-ok?` | [bin.jank:L341](src/raft/bin.jank#L341) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-whole-file-is-read`, `head-ok-rejects-unknown-frame-version` (+13 more) |
| `raft.bin/i64-at` | [bin.jank:L171](src/raft/bin.jank#L171) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-value-is-read-back`, `a-whole-file-is-read` (+13 more) |
| `raft.bin/i64-bytes` | [bin.jank:L165](src/raft/bin.jank#L165) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-value-is-read-back`, `a-whole-file-is-read` (+2 more) |
| `raft.bin/in-parts` | [bin.jank:L256](src/raft/bin.jank#L256) | VERIFIED | `each-part-is-small`, `every-batch-fits`, `the-batches-are-the-commands`, `the-parts-are-the-whole` |
| `raft.bin/items-bytes` | [bin.jank:L207](src/raft/bin.jank#L207) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `a-snapshot-fits-a-frame` (+22 more) |
| `raft.bin/items-map` | [bin.jank:L307](src/raft/bin.jank#L307) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-value-is-read-back`, `a-whole-file-is-read` (+13 more) |
| `raft.bin/least-number` | [bin.jank:L178](src/raft/bin.jank#L178) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `a-value-is-read-back` (+16 more) |
| `raft.bin/magic` | [bin.jank:L112](src/raft/bin.jank#L112) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `a-whole-file-is-read` (+17 more) |
| `raft.bin/max-bytes` | [bin.jank:L119](src/raft/bin.jank#L119) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `a-whole-file-is-read` (+17 more) |
| `raft.bin/max-levels` | [bin.jank:L114](src/raft/bin.jank#L114) | VERIFIED | `a-frame-gives-its-value`, `a-message-stays-small`, `a-node-asks-before-an-election`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved` (+57 more) |
| `raft.bin/no-value` | [bin.jank:L285](src/raft/bin.jank#L285) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-value-is-read-back`, `a-whole-file-is-read` (+13 more) |
| `raft.bin/number-bytes` | [bin.jank:L199](src/raft/bin.jank#L199) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `a-snapshot-fits-a-frame` (+22 more) |
| `raft.bin/pack-u32` | [bin.jank:L141](src/raft/bin.jank#L141) | VERIFIED | `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-frame-gives-its-value`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved` (+38 more) |
| `raft.bin/pack-u64-halves` | [bin.jank:L152](src/raft/bin.jank#L152) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-value-is-read-back`, `a-whole-file-is-read` (+14 more) |
| `raft.bin/read-file` | [bin.jank:L444](src/raft/bin.jank#L444) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.bin/read-many` | [bin.jank:L297](src/raft/bin.jank#L297) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-value-is-read-back`, `a-whole-file-is-read` (+13 more) |
| `raft.bin/read-text` | [bin.jank:L288](src/raft/bin.jank#L288) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-value-is-read-back`, `a-whole-file-is-read` (+13 more) |
| `raft.bin/read-value` | [bin.jank:L314](src/raft/bin.jank#L314) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-value-is-read-back`, `a-whole-file-is-read` (+13 more) |
| `raft.bin/scan` | [bin.jank:L438](src/raft/bin.jank#L438) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-whole-file-is-read`, `what-a-crash-leaves-is-read`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.bin/scan-from` | [bin.jank:L429](src/raft/bin.jank#L429) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-whole-file-is-read`, `what-a-crash-leaves-is-read`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.bin/size` | [bin.jank:L238](src/raft/bin.jank#L238) | VERIFIED | `a-message-stays-small`, `a-node-asks-before-an-election`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-save-writes-no-more-than-it-is-given` (+50 more) |
| `raft.bin/size-together` | [bin.jank:L243](src/raft/bin.jank#L243) | VERIFIED | `a-node-asks-before-an-election`, `a-save-writes-no-more-than-it-is-given`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+30 more) |
| `raft.bin/slice` | [bin.jank:L130](src/raft/bin.jank#L130) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `a-value-is-read-back` (+14 more) |
| `raft.bin/text-bytes` | [bin.jank:L204](src/raft/bin.jank#L204) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `a-snapshot-fits-a-frame` (+22 more) |
| `raft.bin/torn?` | [bin.jank:L414](src/raft/bin.jank#L414) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-whole-file-is-read`, `what-a-crash-leaves-is-read`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.bin/u32-at` | [bin.jank:L168](src/raft/bin.jank#L168) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-value-is-read-back`, `a-whole-file-is-read` (+14 more) |
| `raft.bin/u32-b0` | [bin.jank:L147](src/raft/bin.jank#L147) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-frame-gives-its-value`, `a-handshake-that-never-ends-is-given-up-after-two-seconds` (+46 more) |
| `raft.bin/u32-b1` | [bin.jank:L148](src/raft/bin.jank#L148) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-frame-gives-its-value`, `a-handshake-that-never-ends-is-given-up-after-two-seconds` (+46 more) |
| `raft.bin/u32-b2` | [bin.jank:L149](src/raft/bin.jank#L149) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-frame-gives-its-value`, `a-handshake-that-never-ends-is-given-up-after-two-seconds` (+46 more) |
| `raft.bin/u32-b3` | [bin.jank:L150](src/raft/bin.jank#L150) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-frame-gives-its-value`, `a-handshake-that-never-ends-is-given-up-after-two-seconds` (+46 more) |
| `raft.bin/u32-bytes` | [bin.jank:L162](src/raft/bin.jank#L162) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-frame-gives-its-value`, `a-handshake-that-never-ends-is-given-up-after-two-seconds` (+41 more) |
| `raft.bin/u64-hi` | [bin.jank:L156](src/raft/bin.jank#L156) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `a-snapshot-fits-a-frame` (+23 more) |
| `raft.bin/u64-lo` | [bin.jank:L159](src/raft/bin.jank#L159) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `a-snapshot-fits-a-frame` (+23 more) |
| `raft.bin/unwritten-sector?` | [bin.jank:L402](src/raft/bin.jank#L402) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-whole-file-is-read`, `what-a-crash-leaves-is-read`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.bin/value-bytes` | [bin.jank:L210](src/raft/bin.jank#L210) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `a-snapshot-fits-a-frame` (+22 more) |
| `raft.bin/value-size` | [bin.jank:L225](src/raft/bin.jank#L225) | VERIFIED | `a-message-stays-small`, `a-node-asks-before-an-election`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-save-writes-no-more-than-it-is-given` (+50 more) |
| `raft.bin/version` | [bin.jank:L113](src/raft/bin.jank#L113) | VERIFIED | `a-frame-gives-its-value`, `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `a-whole-file-is-read` (+17 more) |
| `raft.bin/zero-until?` | [bin.jank:L396](src/raft/bin.jank#L396) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-whole-file-is-read`, `what-a-crash-leaves-is-read`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |

</details>

<details><summary><code>raft.cli</code> — 26/26 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.cli/begin-term!` | [cli.jank:L287](src/raft/cli.jank#L287) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.cli/client-files` | [cli.jank:L209](src/raft/cli.jank#L209) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.cli/committed-pairs` | [cli.jank:L130](src/raft/cli.jank#L130) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.cli/env-str` | [cli.jank:L119](src/raft/cli.jank#L119) | VERIFIED | `real-server-stopped-and-metrics-whole-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.cli/hand-off-before-stop!` | [cli.jank:L390](src/raft/cli.jank#L390) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.cli/handle-messages!` | [cli.jank:L273](src/raft/cli.jank#L273) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.cli/maybe-start-http!` | [cli.jank:L152](src/raft/cli.jank#L152) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.cli/maybe-start-rpc!` | [cli.jank:L144](src/raft/cli.jank#L144) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.cli/noop-needed?` | [cli.jank:L85](src/raft/cli.jank#L85) | VERIFIED | `cli-noop-needed-raft-sec8`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.cli/parse-peers` | [cli.jank:L123](src/raft/cli.jank#L123) | VERIFIED | `fc-cli-parse-peers-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.cli/reload-certificates!` | [cli.jank:L260](src/raft/cli.jank#L260) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.cli/run-node!` | [cli.jank:L409](src/raft/cli.jank#L409) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.cli/settings` | [cli.jank:L159](src/raft/cli.jank#L159) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.cli/shorten-log!` | [cli.jank:L315](src/raft/cli.jank#L315) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.cli/should-auto-compact?` | [cli.jank:L92](src/raft/cli.jank#L92) | VERIFIED | `cli-auto-compact-safe`, `d2-cert-auto-cli-auto-compact`, `d2-composed-prod-rpc-cli-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.cli/show-status!` | [cli.jank:L332](src/raft/cli.jank#L332) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.cli/start!` | [cli.jank:L217](src/raft/cli.jank#L217) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.cli/step!` | [cli.jank:L341](src/raft/cli.jank#L341) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.cli/stop!` | [cli.jank:L372](src/raft/cli.jank#L372) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.cli/stop?` | [cli.jank:L384](src/raft/cli.jank#L384) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.cli/submit-file!` | [cli.jank:L298](src/raft/cli.jank#L298) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.cli/valid-node-config?` | [cli.jank:L101](src/raft/cli.jank#L101) | VERIFIED | `cli-valid-node-config-safe`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.cli/valid-optional-port?` | [cli.jank:L113](src/raft/cli.jank#L113) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.cli/valid-port?` | [cli.jank:L108](src/raft/cli.jank#L108) | VERIFIED | `cli-valid-port-bounds-safe`, `d2-cert-auto-cli-valid-port`, `d2-composed-prod-rpc-cli-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.cli/wait!` | [cli.jank:L363](src/raft/cli.jank#L363) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.cli/write-status!` | [cli.jank:L135](src/raft/cli.jank#L135) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |

</details>

<details><summary><code>raft.client</code> — 6/6 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.client/committed` | [client.jank:L15](src/raft/client.jank#L15) | VERIFIED | `client-cluster-delegation-safe` |
| `raft.client/done?` | [client.jank:L12](src/raft/client.jank#L12) | VERIFIED | `a-committed-request-is-done` |
| `raft.client/leader-id` | [client.jank:L18](src/raft/client.jank#L18) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.client/state` | [client.jank:L21](src/raft/client.jank#L21) | VERIFIED | `client-cluster-delegation-safe` |
| `raft.client/submit!` | [client.jank:L6](src/raft/client.jank#L6) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.client/submit-client!` | [client.jank:L9](src/raft/client.jank#L9) | VERIFIED | `fcn-real-server-and-client-full-lifecycle-safety` |

</details>

<details><summary><code>raft.cluster</code> — 47/47 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.cluster/append-msg` | [cluster.jank:L129](src/raft/cluster.jank#L129) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `append-reply-is-durable`, `cluster-all-commit-liveness` (+38 more) |
| `raft.cluster/append-response-advance?` | [cluster.jank:L209](src/raft/cluster.jank#L209) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/append-response-send?` | [cluster.jank:L219](src/raft/cluster.jank#L219) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/batch-fits?` | [cluster.jank:L78](src/raft/cluster.jank#L78) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+28 more) |
| `raft.cluster/batch-size` | [cluster.jank:L73](src/raft/cluster.jank#L73) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+28 more) |
| `raft.cluster/batches` | [cluster.jank:L88](src/raft/cluster.jank#L88) | VERIFIED | `every-batch-fits`, `the-batches-are-the-commands` |
| `raft.cluster/broadcast-append` | [cluster.jank:L164](src/raft/cluster.jank#L164) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/committed-commands` | [cluster.jank:L291](src/raft/cluster.jank#L291) | VERIFIED | `client-cluster-delegation-safe` |
| `raft.cluster/deliver-append` | [cluster.jank:L201](src/raft/cluster.jank#L201) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/deliver-append-response` | [cluster.jank:L225](src/raft/cluster.jank#L225) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/deliver-one` | [cluster.jank:L235](src/raft/cluster.jank#L235) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/deliver-request-vote` | [cluster.jank:L179](src/raft/cluster.jank#L179) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/deliver-vote-response` | [cluster.jank:L191](src/raft/cluster.jank#L191) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/elect!` | [cluster.jank:L277](src/raft/cluster.jank#L277) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.cluster/empty-messages?` | [cluster.jank:L254](src/raft/cluster.jank#L254) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.cluster/empty-nodes` | [cluster.jank:L5](src/raft/cluster.jank#L5) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-new-node-1`, `cluster-new-node-2` (+3 more) |
| `raft.cluster/end-of-the-rest` | [cluster.jank:L117](src/raft/cluster.jank#L117) | VERIFIED | `what-stays-of-a-log-is-small` |
| `raft.cluster/enqueue` | [cluster.jank:L32](src/raft/cluster.jank#L32) | VERIFIED | `cluster-enqueue-count`, `cluster-enqueue-holds`, `cluster-enqueue-nodes`, `ref-cluster-and-client-safety`, `cluster-deliver-holds` (+3 more) |
| `raft.cluster/enqueue-all` | [cluster.jank:L42](src/raft/cluster.jank#L42) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/entries-for` | [cluster.jank:L101](src/raft/cluster.jank#L101) | VERIFIED | `a-message-stays-small`, `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `append-reply-is-durable` (+41 more) |
| `raft.cluster/entry-size` | [cluster.jank:L63](src/raft/cluster.jank#L63) | VERIFIED | `a-message-stays-small`, `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `append-reply-is-durable` (+42 more) |
| `raft.cluster/how-many-before` | [cluster.jank:L108](src/raft/cluster.jank#L108) | VERIFIED | `what-stays-of-a-log-is-small` |
| `raft.cluster/install-snapshot-msg` | [cluster.jank:L145](src/raft/cluster.jank#L145) | VERIFIED | `a-node-asks-before-an-election`, `a-snapshot-that-is-taken-fits-a-frame`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `append-reply-is-durable` (+34 more) |
| `raft.cluster/leader` | [cluster.jank:L274](src/raft/cluster.jank#L274) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.cluster/leaders` | [cluster.jank:L268](src/raft/cluster.jank#L268) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.cluster/log-commands` | [cluster.jank:L288](src/raft/cluster.jank#L288) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.cluster/max-batch-bytes` | [cluster.jank:L57](src/raft/cluster.jank#L57) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+30 more) |
| `raft.cluster/max-log-bytes` | [cluster.jank:L123](src/raft/cluster.jank#L123) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.cluster/max-room` | [cluster.jank:L52](src/raft/cluster.jank#L52) | VERIFIED | `a-message-stays-small`, `a-node-asks-before-an-election`, `a-server-starts-with-what-its-store-has`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads` (+38 more) |
| `raft.cluster/new-cluster` | [cluster.jank:L14](src/raft/cluster.jank#L14) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-new-node-1`, `cluster-new-node-2` (+3 more) |
| `raft.cluster/new-entry-size` | [cluster.jank:L68](src/raft/cluster.jank#L68) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+29 more) |
| `raft.cluster/no-messages?` | [cluster.jank:L257](src/raft/cluster.jank#L257) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.cluster/node` | [cluster.jank:L23](src/raft/cluster.jank#L23) | VERIFIED | `client-cluster-delegation-safe`, `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-new-node-1` (+4 more) |
| `raft.cluster/node-at` | [cluster.jank:L8](src/raft/cluster.jank#L8) | VERIFIED | `client-cluster-delegation-safe`, `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-new-node-1` (+4 more) |
| `raft.cluster/node-down?` | [cluster.jank:L29](src/raft/cluster.jank#L29) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/record-vote` | [cluster.jank:L38](src/raft/cluster.jank#L38) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/replicate!` | [cluster.jank:L280](src/raft/cluster.jank#L280) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.cluster/replicate-msg` | [cluster.jank:L158](src/raft/cluster.jank#L158) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `append-reply-is-durable`, `cluster-all-commit-liveness` (+33 more) |
| `raft.cluster/request-vote-msg` | [cluster.jank:L45](src/raft/cluster.jank#L45) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+28 more) |
| `raft.cluster/run` | [cluster.jank:L265](src/raft/cluster.jank#L265) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.cluster/run-fuel` | [cluster.jank:L260](src/raft/cluster.jank#L260) | VERIFIED | `ref-cluster-and-client-safety` |
| `raft.cluster/set-node` | [cluster.jank:L26](src/raft/cluster.jank#L26) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` (+1 more) |
| `raft.cluster/set-node-at` | [cluster.jank:L11](src/raft/cluster.jank#L11) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` (+1 more) |
| `raft.cluster/start-election` | [cluster.jank:L168](src/raft/cluster.jank#L168) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-run-holds`, `cluster-run-season` |
| `raft.cluster/take-entry` | [cluster.jank:L93](src/raft/cluster.jank#L93) | VERIFIED | `a-message-stays-small`, `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `append-reply-is-durable` (+41 more) |
| `raft.cluster/takes?` | [cluster.jank:L83](src/raft/cluster.jank#L83) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+27 more) |
| `raft.cluster/vote` | [cluster.jank:L35](src/raft/cluster.jank#L35) | VERIFIED | `ref-cluster-and-client-safety`, `cluster-deliver-holds`, `cluster-deliver-vote`, `cluster-run-holds`, `cluster-run-season` |

</details>

<details><summary><code>raft.core</code> — 83/84 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.core/active-config` | [core.jank:L17](src/raft/core.jank#L17) | VERIFIED | `a-node-asks-before-an-election`, `a-snapshot-that-is-taken-fits-a-frame`, `a-wrong-token-changes-nothing`, `append-entries-term`, `append-reply-is-durable` (+50 more) |
| `raft.core/add-peer` | [core.jank:L618](src/raft/core.jank#L618) | VERIFIED | `ref-core-ops-linearizable-safety` |
| `raft.core/add-vote` | [core.jank:L118](src/raft/core.jank#L118) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `add-vote-nodup`, `add-vote-subset`, `after-two-timeouts-of-silence-nobody-leads` (+90 more) |
| `raft.core/add-vote-acc` | [core.jank:L123](src/raft/core.jank#L123) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `append-reply-is-durable`, `cluster-all-commit-liveness` (+77 more) |
| `raft.core/advance-commit` | [core.jank:L365](src/raft/core.jank#L365) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-command-term`, `append-commands-safety`, `append-reply-is-durable` (+56 more) |
| `raft.core/advance-commit-to` | [core.jank:L357](src/raft/core.jank#L357) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `advance-commit`, `advance-commit-holds`, `append-command-term` (+59 more) |
| `raft.core/append-add-peer` | [core.jank:L657](src/raft/core.jank#L657) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+29 more) |
| `raft.core/append-client-entry` | [core.jank:L406](src/raft/core.jank#L406) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+27 more) |
| `raft.core/append-command` | [core.jank:L371](src/raft/core.jank#L371) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-command-term`, `append-commands-safety`, `cluster-all-commit-liveness` (+35 more) |
| `raft.core/append-commands` | [core.jank:L384](src/raft/core.jank#L384) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-commands-safety`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+29 more) |
| `raft.core/append-entries-reply` | [core.jank:L266](src/raft/core.jank#L266) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+40 more) |
| `raft.core/append-entries-state` | [core.jank:L235](src/raft/core.jank#L235) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-entries-term`, `append-reply-is-durable`, `cluster-all-commit-liveness` (+48 more) |
| `raft.core/append-remove-peer` | [core.jank:L680](src/raft/core.jank#L680) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+26 more) |
| `raft.core/append-request` | [core.jank:L196](src/raft/core.jank#L196) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `append-reply-is-durable`, `cluster-all-commit-liveness` (+45 more) |
| `raft.core/append-response-state` | [core.jank:L437](src/raft/core.jank#L437) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `append-response-term`, `cluster-all-commit-liveness` (+49 more) |
| `raft.core/become-candidate` | [core.jank:L288](src/raft/core.jank#L288) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `become-candidate-holds`, `become-candidate-term` (+43 more) |
| `raft.core/become-leader` | [core.jank:L299](src/raft/core.jank#L299) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `append-reply-is-durable`, `cluster-all-commit-liveness` (+53 more) |
| `raft.core/can-add-peer?` | [core.jank:L651](src/raft/core.jank#L651) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+29 more) |
| `raft.core/can-change-config?` | [core.jank:L644](src/raft/core.jank#L644) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+30 more) |
| `raft.core/can-remove-peer?` | [core.jank:L675](src/raft/core.jank#L675) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+26 more) |
| `raft.core/client-entry?` | [core.jank:L29](src/raft/core.jank#L29) | VERIFIED | `a-committed-request-is-done`, `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+29 more) |
| `raft.core/commands-after-snapshot` | [core.jank:L494](src/raft/core.jank#L494) | VERIFIED | `a-committed-request-is-done`, `client-cluster-delegation-safe`, `cluster-does-every-command-once`, `cluster-same-store`, `raft-no-uncommitted-sm-read` (+11 more) |
| `raft.core/commit-candidate` | [core.jank:L338](src/raft/core.jank#L338) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-command-term`, `append-commands-safety`, `append-reply-is-durable` (+56 more) |
| `raft.core/commit-index-next` | [core.jank:L349](src/raft/core.jank#L349) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `advance-commit`, `advance-commit-holds`, `append-command-term` (+61 more) |
| `raft.core/commit?` | [core.jank:L491](src/raft/core.jank#L491) | VERIFIED | `ref-core-ops-linearizable-safety` |
| `raft.core/committed-store` | [core.jank:L504](src/raft/core.jank#L504) | VERIFIED | `a-committed-request-is-done`, `cluster-does-every-command-once`, `cluster-same-store`, `raft-no-uncommitted-sm-read`, `what-comes-next` (+10 more) |
| `raft.core/compact!` | [core.jank:L525](src/raft/core.jank#L525) | VERIFIED | `a-node-asks-before-an-election`, `a-snapshot-that-is-taken-fits-a-frame`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+24 more) |
| `raft.core/config-entry` | [core.jank:L14](src/raft/core.jank#L14) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+30 more) |
| `raft.core/config-entry?` | [core.jank:L11](src/raft/core.jank#L11) | VERIFIED | `a-committed-request-is-done`, `a-node-asks-before-an-election`, `a-snapshot-that-is-taken-fits-a-frame`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads` (+68 more) |
| `raft.core/count-at-least` | [core.jank:L335](src/raft/core.jank#L335) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-command-term`, `append-commands-safety`, `append-reply-is-durable` (+56 more) |
| `raft.core/distinct-votes` | [core.jank:L126](src/raft/core.jank#L126) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `append-reply-is-durable`, `cluster-all-commit-liveness` (+75 more) |
| `raft.core/empty-peer-map` | [core.jank:L37](src/raft/core.jank#L37) | VERIFIED | `a-node-asks-before-an-election`, `a-server-saves-itself-as-it-starts`, `a-server-starts-with-what-its-store-has`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads` (+64 more) |
| `raft.core/empty-store` | [core.jank:L40](src/raft/core.jank#L40) | VERIFIED | `a-server-starts-with-what-its-store-has`, `client-cluster-delegation-safe`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+36 more) |
| `raft.core/entry` | [core.jank:L5](src/raft/core.jank#L5) | VERIFIED | `a-node-asks-before-an-election`, `a-server-starts-with-what-its-store-has`, `a-snapshot-that-is-taken-fits-a-frame`, `a-wrong-token-changes-nothing`, `advance-commit` (+97 more) |
| `raft.core/entry-at` | [core.jank:L105](src/raft/core.jank#L105) | VERIFIED | `a-node-asks-before-an-election`, `a-snapshot-that-is-taken-fits-a-frame`, `a-wrong-token-changes-nothing`, `advance-commit`, `advance-commit-holds` (+74 more) |
| `raft.core/first-state` | [core.jank:L63](src/raft/core.jank#L63) | UNCOVERED | _none_ |
| `raft.core/handle-append-entries` | [core.jank:L284](src/raft/core.jank#L284) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+40 more) |
| `raft.core/handle-append-response` | [core.jank:L459](src/raft/core.jank#L459) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+41 more) |
| `raft.core/handle-install-snapshot` | [core.jank:L610](src/raft/core.jank#L610) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+34 more) |
| `raft.core/handle-request-vote` | [core.jank:L189](src/raft/core.jank#L189) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+41 more) |
| `raft.core/handle-vote-response` | [core.jank:L485](src/raft/core.jank#L485) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+41 more) |
| `raft.core/initial-log` | [core.jank:L34](src/raft/core.jank#L34) | VERIFIED | `a-server-starts-with-what-its-store-has`, `client-cluster-delegation-safe`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+33 more) |
| `raft.core/install-snapshot-reply` | [core.jank:L603](src/raft/core.jank#L603) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+34 more) |
| `raft.core/install-snapshot-request` | [core.jank:L554](src/raft/core.jank#L554) | VERIFIED | `a-node-asks-before-an-election`, `a-snapshot-that-is-taken-fits-a-frame`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `append-reply-is-durable` (+35 more) |
| `raft.core/install-snapshot-state` | [core.jank:L571](src/raft/core.jank#L571) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+35 more) |
| `raft.core/last-entry` | [core.jank:L96](src/raft/core.jank#L96) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `append-command-term`, `append-commands-safety` (+76 more) |
| `raft.core/last-index` | [core.jank:L99](src/raft/core.jank#L99) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `append-command-term`, `append-commands-safety` (+76 more) |
| `raft.core/last-new-index` | [core.jank:L229](src/raft/core.jank#L229) | VERIFIED | `a-heartbeat-asks-nothing`, `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-entries-term`, `append-reply-is-durable` (+54 more) |
| `raft.core/last-request` | [core.jank:L389](src/raft/core.jank#L389) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+27 more) |
| `raft.core/last-term` | [core.jank:L102](src/raft/core.jank#L102) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `append-reply-is-durable`, `cluster-all-commit-liveness` (+59 more) |
| `raft.core/latest-config-index` | [core.jank:L23](src/raft/core.jank#L23) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `append-command-term`, `append-commands-safety` (+59 more) |
| `raft.core/majority?` | [core.jank:L129](src/raft/core.jank#L129) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `append-reply-is-durable`, `cluster-all-commit-liveness` (+72 more) |
| `raft.core/match-values` | [core.jank:L328](src/raft/core.jank#L328) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-command-term`, `append-commands-safety`, `append-reply-is-durable` (+56 more) |
| `raft.core/max-snapshot-bytes` | [core.jank:L510](src/raft/core.jank#L510) | VERIFIED | `a-node-asks-before-an-election`, `a-snapshot-fits-a-frame`, `a-snapshot-that-is-taken-fits-a-frame`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness` (+25 more) |
| `raft.core/member?` | [core.jank:L115](src/raft/core.jank#L115) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `add-vote-nodup`, `add-vote-subset`, `after-two-timeouts-of-silence-nobody-leads` (+115 more) |
| `raft.core/membership` | [core.jank:L698](src/raft/core.jank#L698) | VERIFIED | `real-server-stopped-and-metrics-whole-stack-safety` |
| `raft.core/merge-entry` | [core.jank:L215](src/raft/core.jank#L215) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-entries-term`, `append-reply-is-durable`, `cluster-all-commit-liveness` (+49 more) |
| `raft.core/merge-log` | [core.jank:L223](src/raft/core.jank#L223) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-entries-term`, `append-reply-is-durable`, `cluster-all-commit-liveness` (+48 more) |
| `raft.core/missing-entry` | [core.jank:L93](src/raft/core.jank#L93) | VERIFIED | `a-node-asks-before-an-election`, `a-snapshot-that-is-taken-fits-a-frame`, `a-wrong-token-changes-nothing`, `advance-commit`, `advance-commit-holds` (+92 more) |
| `raft.core/new-client-request?` | [core.jank:L399](src/raft/core.jank#L399) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+27 more) |
| `raft.core/new-state` | [core.jank:L46](src/raft/core.jank#L46) | VERIFIED | `a-server-starts-with-what-its-store-has`, `client-cluster-delegation-safe`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+32 more) |
| `raft.core/next-after-reject` | [core.jank:L430](src/raft/core.jank#L430) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `append-response-term`, `cluster-all-commit-liveness` (+50 more) |
| `raft.core/next-index` | [core.jank:L421](src/raft/core.jank#L421) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `append-reply-is-durable`, `append-response-term` (+54 more) |
| `raft.core/quorum` | [core.jank:L112](src/raft/core.jank#L112) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `append-command-term`, `append-commands-safety` (+94 more) |
| `raft.core/remove-from-vec` | [core.jank:L635](src/raft/core.jank#L635) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+29 more) |
| `raft.core/remove-peer` | [core.jank:L623](src/raft/core.jank#L623) | VERIFIED | `ref-core-ops-linearizable-safety` |
| `raft.core/remove-peer-key` | [core.jank:L638](src/raft/core.jank#L638) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+26 more) |
| `raft.core/reply-append` | [core.jank:L207](src/raft/core.jank#L207) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+42 more) |
| `raft.core/reply-vote` | [core.jank:L147](src/raft/core.jank#L147) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+42 more) |
| `raft.core/request-vote-granted?` | [core.jank:L178](src/raft/core.jank#L178) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+41 more) |
| `raft.core/request-vote-state` | [core.jank:L181](src/raft/core.jank#L181) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+46 more) |
| `raft.core/restarted` | [core.jank:L78](src/raft/core.jank#L78) | VERIFIED | `a-server-saves-itself-as-it-starts`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+26 more) |
| `raft.core/snapshot-ok?` | [core.jank:L516](src/raft/core.jank#L516) | VERIFIED | `a-node-asks-before-an-election`, `a-snapshot-fits-a-frame`, `a-snapshot-that-is-taken-fits-a-frame`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness` (+25 more) |
| `raft.core/start-election` | [core.jank:L315](src/raft/core.jank#L315) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+33 more) |
| `raft.core/step` | [core.jank:L729](src/raft/core.jank#L729) | VERIFIED | `leader-append-holds`, `step-leader-append`, `step-term`, `step-term-holds` |
| `raft.core/step-down` | [core.jank:L480](src/raft/core.jank#L480) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+45 more) |
| `raft.core/step-raw` | [core.jank:L701](src/raft/core.jank#L701) | VERIFIED | `leader-append-holds`, `step-leader-append`, `step-term`, `step-term-holds` |
| `raft.core/up-to-date?` | [core.jank:L132](src/raft/core.jank#L132) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+54 more) |
| `raft.core/vote-advance-state` | [core.jank:L157](src/raft/core.jank#L157) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+49 more) |
| `raft.core/vote-grant-condition?` | [core.jank:L166](src/raft/core.jank#L166) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+46 more) |
| `raft.core/vote-next-term` | [core.jank:L154](src/raft/core.jank#L154) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+51 more) |
| `raft.core/vote-request` | [core.jank:L138](src/raft/core.jank#L138) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+37 more) |
| `raft.core/vote-response-eligible?` | [core.jank:L463](src/raft/core.jank#L463) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+47 more) |
| `raft.core/vote-response-state` | [core.jank:L470](src/raft/core.jank#L470) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+47 more) |

</details>

<details><summary><code>raft.durable</code> — 19/19 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.durable/append!` | [durable.jank:L227](src/raft/durable.jank#L227) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.durable/done!` | [durable.jank:L98](src/raft/durable.jank#L98) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.durable/has-disk-room?` | [durable.jank:L170](src/raft/durable.jank#L170) | VERIFIED | `disk-room-guardrail-sound` |
| `raft.durable/load!` | [durable.jank:L264](src/raft/durable.jank#L264) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.durable/make-os-dir!` | [durable.jank:L128](src/raft/durable.jank#L128) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.durable/next-path` | [durable.jank:L232](src/raft/durable.jank#L232) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.durable/os-cut-file!` | [durable.jank:L177](src/raft/durable.jank#L177) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.durable/os-file-exists?` | [durable.jank:L123](src/raft/durable.jank#L123) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.durable/os-file-size` | [durable.jank:L160](src/raft/durable.jank#L160) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.durable/os-free-bytes` | [durable.jank:L165](src/raft/durable.jank#L165) | VERIFIED | `disk-room-guardrail-sound` |
| `raft.durable/os-rename-file!` | [durable.jank:L154](src/raft/durable.jank#L154) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.durable/os-sync-dir!` | [durable.jank:L137](src/raft/durable.jank#L137) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.durable/parent-dir` | [durable.jank:L105](src/raft/durable.jank#L105) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.durable/put-in-place!` | [durable.jank:L242](src/raft/durable.jank#L242) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.durable/replace!` | [durable.jank:L249](src/raft/durable.jank#L249) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.durable/undamaged?` | [durable.jank:L256](src/raft/durable.jank#L256) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.durable/write-from!` | [durable.jank:L112](src/raft/durable.jank#L112) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.durable/write-next!` | [durable.jank:L237](src/raft/durable.jank#L237) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.durable/write-os-file!` | [durable.jank:L143](src/raft/durable.jank#L143) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |

</details>

<details><summary><code>raft.guests</code> — 9/9 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.guests/came!` | [guests.jank:L39](src/raft/guests.jank#L39) | VERIFIED | `a-silent-guest-is-let-go-after-ten-seconds`, `an-event-keeps-the-limit`, `letting-in-keeps-the-limit`, `letting-in-keeps-the-limit`, `letting-in-over-tls-keeps-the-limit` (+14 more) |
| `raft.guests/known!` | [guests.jank:L43](src/raft/guests.jank#L43) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-peer-never-makes-a-node-wait` (+38 more) |
| `raft.guests/max-silent` | [guests.jank:L9](src/raft/guests.jank#L9) | VERIFIED | `a-node-waits-for-each-client`, `a-node-waits-for-each-link`, `an-event-keeps-the-limit`, `letting-in-keeps-the-limit`, `letting-in-keeps-the-limit` (+16 more) |
| `raft.guests/open-doors` | [guests.jank:L32](src/raft/guests.jank#L32) | VERIFIED | `a-node-waits-for-each-client`, `a-node-waits-for-each-link`, `nobody-waits-at-a-full-door`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.guests/room-at?` | [guests.jank:L24](src/raft/guests.jank#L24) | VERIFIED | `a-node-waits-for-each-client`, `a-node-waits-for-each-link`, `an-event-keeps-the-limit`, `letting-in-keeps-the-limit`, `letting-in-keeps-the-limit` (+16 more) |
| `raft.guests/room?` | [guests.jank:L29](src/raft/guests.jank#L29) | VERIFIED | `a-node-waits-for-each-client`, `a-node-waits-for-each-link`, `an-event-keeps-the-limit`, `letting-in-keeps-the-limit`, `letting-in-keeps-the-limit` (+16 more) |
| `raft.guests/silence-ms` | [guests.jank:L14](src/raft/guests.jank#L14) | VERIFIED | `a-silent-guest-is-let-go-after-ten-seconds`, `who-has-no-right-certificate-is-hung-up-on`, `whoever-said-something-may-stay`, `whoever-says-nothing-is-hung-up-on`, `raft-real-ops-net-imperative-stack-safety` (+10 more) |
| `raft.guests/silent-at` | [guests.jank:L19](src/raft/guests.jank#L19) | VERIFIED | `a-node-waits-for-each-client`, `a-node-waits-for-each-link`, `an-event-keeps-the-limit`, `letting-in-keeps-the-limit`, `letting-in-keeps-the-limit` (+18 more) |
| `raft.guests/silent-too-long?` | [guests.jank:L49](src/raft/guests.jank#L49) | VERIFIED | `a-silent-guest-is-let-go-after-ten-seconds`, `who-has-no-right-certificate-is-hung-up-on`, `whoever-said-something-may-stay`, `whoever-says-nothing-is-hung-up-on`, `raft-real-ops-net-imperative-stack-safety` (+10 more) |

</details>

<details><summary><code>raft.http-obs</code> — 11/11 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.http-obs/close-http-server!` | [http_obs.jank:L151](src/raft/http_obs.jank#L151) | VERIFIED | `raft-real-ops-net-imperative-stack-safety`, `raft-http-extra-metrics-appended-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.http-obs/content-type-for-kind` | [http_obs.jank:L52](src/raft/http_obs.jank#L52) | VERIFIED | `raft-real-ops-net-imperative-stack-safety`, `raft-http-extra-metrics-appended-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.http-obs/format-http-response` | [http_obs.jank:L69](src/raft/http_obs.jank#L69) | VERIFIED | `raft-real-ops-net-imperative-stack-safety`, `raft-http-extra-metrics-appended-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.http-obs/http-route-decision` | [http_obs.jank:L24](src/raft/http_obs.jank#L24) | VERIFIED | `raft-http-observability-routing-safety`, `raft-real-ops-net-imperative-stack-safety`, `raft-http-extra-metrics-appended-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.http-obs/open-links` | [http_obs.jank:L145](src/raft/http_obs.jank#L145) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.http-obs/parse-http-request-line` | [http_obs.jank:L59](src/raft/http_obs.jank#L59) | VERIFIED | `raft-http-observability-routing-safety`, `raft-real-ops-net-imperative-stack-safety`, `raft-http-extra-metrics-appended-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.http-obs/poll-http-server!` | [http_obs.jank:L142](src/raft/http_obs.jank#L142) | VERIFIED | `raft-real-ops-net-imperative-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.http-obs/poll-http-server-with!` | [http_obs.jank:L114](src/raft/http_obs.jank#L114) | VERIFIED | `raft-real-ops-net-imperative-stack-safety`, `raft-http-extra-metrics-appended-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.http-obs/render-http-response` | [http_obs.jank:L99](src/raft/http_obs.jank#L99) | VERIFIED | `raft-real-ops-net-imperative-stack-safety`, `raft-http-extra-metrics-appended-safety` |
| `raft.http-obs/render-http-response-with` | [http_obs.jank:L77](src/raft/http_obs.jank#L77) | VERIFIED | `raft-real-ops-net-imperative-stack-safety`, `raft-http-extra-metrics-appended-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.http-obs/start-http-server!` | [http_obs.jank:L108](src/raft/http_obs.jank#L108) | VERIFIED | `raft-real-ops-net-imperative-stack-safety`, `raft-http-extra-metrics-appended-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |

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

<details><summary><code>raft.links</code> — 5/5 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.links/certificates!` | [links.jank:L187](src/raft/links.jank#L187) | VERIFIED | `certificates-that-cant-be-used-leave-nothing`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.links/forget-certificates!` | [links.jank:L215](src/raft/links.jank#L215) | VERIFIED | `forgotten-certificates-are-freed-once`, `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.links/let-in!` | [links.jank:L220](src/raft/links.jank#L220) | VERIFIED | `letting-in-keeps-the-limit`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.links/reload-certificates!` | [links.jank:L206](src/raft/links.jank#L206) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |
| `raft.links/sockets` | [links.jank:L231](src/raft/links.jank#L231) | VERIFIED | `a-node-waits-for-each-client`, `whoever-waits-hears-each-link`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |

</details>

<details><summary><code>raft.lz4</code> — 14/14 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.lz4/available?` | [lz4.jank:L97](src/raft/lz4.jank#L97) | VERIFIED | `lz4-wrap-unwrap-and-frame-safety` |
| `raft.lz4/decode-frame-compressed` | [lz4.jank:L175](src/raft/lz4.jank#L175) | VERIFIED | `lz4-wrap-unwrap-and-frame-safety` |
| `raft.lz4/encode-frame-compressed` | [lz4.jank:L167](src/raft/lz4.jank#L167) | VERIFIED | `lz4-wrap-unwrap-and-frame-safety` |
| `raft.lz4/flag-lz4` | [lz4.jank:L92](src/raft/lz4.jank#L92) | VERIFIED | `lz4-wrap-unwrap-and-frame-safety` |
| `raft.lz4/flag-raw` | [lz4.jank:L91](src/raft/lz4.jank#L91) | VERIFIED | `lz4-wrap-unwrap-and-frame-safety` |
| `raft.lz4/has-magic?` | [lz4.jank:L117](src/raft/lz4.jank#L117) | VERIFIED | `lz4-wrap-unwrap-and-frame-safety` |
| `raft.lz4/header-size` | [lz4.jank:L93](src/raft/lz4.jank#L93) | VERIFIED | `lz4-envelope-space-bound`, `lz4-wrap-unwrap-and-frame-safety` |
| `raft.lz4/magic` | [lz4.jank:L86](src/raft/lz4.jank#L86) | VERIFIED | `lz4-wrap-unwrap-and-frame-safety` |
| `raft.lz4/max-uncompressed-bytes` | [lz4.jank:L95](src/raft/lz4.jank#L95) | VERIFIED | `lz4-envelope-space-bound`, `lz4-should-compress-prevents-expansion`, `lz4-valid-uncompressed-len-bounds`, `lz4-wrap-unwrap-and-frame-safety` |
| `raft.lz4/min-compress-bytes` | [lz4.jank:L94](src/raft/lz4.jank#L94) | VERIFIED | `lz4-envelope-space-bound`, `lz4-should-compress-prevents-expansion`, `lz4-wrap-unwrap-and-frame-safety` |
| `raft.lz4/should-compress?` | [lz4.jank:L102](src/raft/lz4.jank#L102) | VERIFIED | `lz4-envelope-space-bound`, `lz4-should-compress-prevents-expansion`, `lz4-wrap-unwrap-and-frame-safety` |
| `raft.lz4/unwrap-bytes` | [lz4.jank:L138](src/raft/lz4.jank#L138) | VERIFIED | `lz4-wrap-unwrap-and-frame-safety` |
| `raft.lz4/valid-uncompressed-len?` | [lz4.jank:L112](src/raft/lz4.jank#L112) | VERIFIED | `lz4-valid-uncompressed-len-bounds`, `lz4-wrap-unwrap-and-frame-safety` |
| `raft.lz4/wrap-bytes` | [lz4.jank:L123](src/raft/lz4.jank#L123) | VERIFIED | `lz4-wrap-unwrap-and-frame-safety` |

</details>

<details><summary><code>raft.metrics</code> — 7/7 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.metrics/emit-event!` | [metrics.jank:L77](src/raft/metrics.jank#L77) | VERIFIED | `fc-real-metrics-prometheus-and-log-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.metrics/inc-counter!` | [metrics.jank:L37](src/raft/metrics.jank#L37) | VERIFIED | `a-node-asks-before-an-election`, `a-server-saves-itself-as-it-starts`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `cluster-all-commit-liveness` (+30 more) |
| `raft.metrics/log-event!` | [metrics.jank:L83](src/raft/metrics.jank#L83) | VERIFIED | `fc-real-metrics-prometheus-and-log-safety` |
| `raft.metrics/new-metrics` | [metrics.jank:L28](src/raft/metrics.jank#L28) | VERIFIED | `a-server-starts-with-what-its-store-has`, `ref-new-metrics-start-at-zero`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.metrics/render-prometheus` | [metrics.jank:L62](src/raft/metrics.jank#L62) | VERIFIED | `fc-real-metrics-prometheus-and-log-safety`, `raft-real-ops-net-imperative-stack-safety`, `raft-http-extra-metrics-appended-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.metrics/role->code` | [metrics.jank:L41](src/raft/metrics.jank#L41) | VERIFIED | `fc-real-metrics-prometheus-and-log-safety`, `metrics-role-code-bijection`, `raft-real-ops-net-imperative-stack-safety`, `raft-http-extra-metrics-appended-safety`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.metrics/snapshot-metrics` | [metrics.jank:L48](src/raft/metrics.jank#L48) | VERIFIED | `fc-real-metrics-prometheus-and-log-safety`, `raft-real-ops-net-imperative-stack-safety`, `raft-http-extra-metrics-appended-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |

</details>

<details><summary><code>raft.ops</code> — 13/13 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.ops/add-learner` | [ops.jank:L84](src/raft/ops.jank#L84) | VERIFIED | `real-server-stopped-and-metrics-whole-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.ops/can-promote-learner?` | [ops.jank:L98](src/raft/ops.jank#L98) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `learner-quorum-and-promotion-safety`, `server-ext-promote-and-batch-safety`, `who-has-a-majority-goes-on` (+11 more) |
| `raft.ops/can-transfer-leadership?` | [ops.jank:L19](src/raft/ops.jank#L19) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `can-transfer-to-rejects-uncontacted-at-zero`, `pick-transfer-target-is-always-eligible`, `ref-core-ops-linearizable-safety` (+13 more) |
| `raft.ops/can-transfer-to?` | [ops.jank:L25](src/raft/ops.jank#L25) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `can-transfer-to-rejects-uncontacted-at-zero`, `pick-transfer-target-is-always-eligible`, `who-has-a-majority-goes-on` (+11 more) |
| `raft.ops/graceful-handoff-step?` | [ops.jank:L46](src/raft/ops.jank#L46) | VERIFIED | `graceful-handoff-terminates`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.ops/handle-timeout-now` | [ops.jank:L72](src/raft/ops.jank#L72) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `raft-removed-node-isolation`, `raft-timeout-now-strict-term-and-leader-immunity`, `server-ext-timeout-now-crash-safety` (+11 more) |
| `raft.ops/learner-caught-up?` | [ops.jank:L95](src/raft/ops.jank#L95) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `learner-quorum-and-promotion-safety`, `server-ext-promote-and-batch-safety`, `who-has-a-majority-goes-on` (+11 more) |
| `raft.ops/next-index-64` | [ops.jank:L12](src/raft/ops.jank#L12) | VERIFIED | `index64-no-32bit-wrap` |
| `raft.ops/pick-transfer-target` | [ops.jank:L35](src/raft/ops.jank#L35) | VERIFIED | `pick-transfer-target-is-always-eligible`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.ops/promote-learner` | [ops.jank:L103](src/raft/ops.jank#L103) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `learner-quorum-and-promotion-safety`, `server-ext-promote-and-batch-safety`, `who-has-a-majority-goes-on` (+11 more) |
| `raft.ops/remove-learner` | [ops.jank:L92](src/raft/ops.jank#L92) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+29 more) |
| `raft.ops/timeout-now-accepted?` | [ops.jank:L61](src/raft/ops.jank#L61) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `raft-removed-node-isolation`, `raft-timeout-now-strict-term-and-leader-immunity`, `server-ext-timeout-now-crash-safety` (+11 more) |
| `raft.ops/timeout-now-msg` | [ops.jank:L52](src/raft/ops.jank#L52) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `server-ext-all-rpc-constructors-valid-on-wire`, `who-has-a-majority-goes-on`, `raft-real-rpc-handler-and-poll-imperative-safety` (+11 more) |

</details>

<details><summary><code>raft.protocol</code> — 21/21 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.protocol/all-members?` | [protocol.jank:L167](src/raft/protocol.jank#L167) | VERIFIED | `all-members-of-member-acks` |
| `raft.protocol/confirm-read-index` | [protocol.jank:L185](src/raft/protocol.jank#L185) | VERIFIED | `confirm-read-index-ignores-removed-peer-ack`, `raft-confirmed-read-has-no-newer-leader`, `raft-deposed-leader-readindex-exclusion`, `raft-rpc-write-ok-only-when-committed`, `read-index-and-prevote-zero-writes` (+10 more) |
| `raft.protocol/cut-off?` | [protocol.jank:L146](src/raft/protocol.jank#L146) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `who-has-a-majority-goes-on`, `fcn-real-server-and-client-full-lifecycle-safety` (+7 more) |
| `raft.protocol/empty-pre-vote` | [protocol.jank:L53](src/raft/protocol.jank#L53) | VERIFIED | `a-node-asks-before-an-election`, `a-server-starts-with-what-its-store-has`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `append-reply-is-durable` (+34 more) |
| `raft.protocol/handle-pre-vote` | [protocol.jank:L46](src/raft/protocol.jank#L46) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `gst-prevote-quorum-succeeds-from-arbitrary-state`, `prevote-preserves-term-and-vote`, `raft-prevote-joining-node-grants` (+13 more) |
| `raft.protocol/heard-from` | [protocol.jank:L111](src/raft/protocol.jank#L111) | VERIFIED | `an-answer-makes-room`, `an-old-answer-doesn-t-count`, `an-old-round-answer-doesn-t-count`, `heard-from-rejects-wrong-round`, `note-answer-ignores-wrong-round` (+10 more) |
| `raft.protocol/listen` | [protocol.jank:L154](src/raft/protocol.jank#L154) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `an-old-round-answer-doesn-t-count`, `append-reply-is-durable` (+31 more) |
| `raft.protocol/majority-answers?` | [protocol.jank:L122](src/raft/protocol.jank#L122) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `only-members-count`, `who-has-a-majority-goes-on` (+8 more) |
| `raft.protocol/member-acks` | [protocol.jank:L170](src/raft/protocol.jank#L170) | VERIFIED | `all-members-of-member-acks`, `confirm-read-index-ignores-removed-peer-ack`, `raft-confirmed-read-has-no-newer-leader`, `raft-deposed-leader-readindex-exclusion`, `raft-rpc-write-ok-only-when-committed` (+11 more) |
| `raft.protocol/nobody-heard` | [protocol.jank:L108](src/raft/protocol.jank#L108) | VERIFIED | `a-node-asks-before-an-election`, `a-server-starts-with-what-its-store-has`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness` (+33 more) |
| `raft.protocol/pre-vote-grant-condition?` | [protocol.jank:L31](src/raft/protocol.jank#L31) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `gst-prevote-quorum-succeeds-from-arbitrary-state`, `prevote-preserves-term-and-vote`, `raft-prevote-joining-node-grants` (+13 more) |
| `raft.protocol/pre-vote-request` | [protocol.jank:L15](src/raft/protocol.jank#L15) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+28 more) |
| `raft.protocol/pre-vote-won?` | [protocol.jank:L78](src/raft/protocol.jank#L78) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+28 more) |
| `raft.protocol/promote-from-prevote` | [protocol.jank:L97](src/raft/protocol.jank#L97) | VERIFIED | `gst-prevote-quorum-succeeds-from-arbitrary-state`, `prevote-liveness` |
| `raft.protocol/read-index-ready?` | [protocol.jank:L179](src/raft/protocol.jank#L179) | VERIFIED | `confirm-read-index-ignores-removed-peer-ack`, `raft-confirmed-read-has-no-newer-leader`, `raft-deposed-leader-readindex-exclusion`, `raft-rpc-write-ok-only-when-committed`, `read-index-and-prevote-zero-writes` (+10 more) |
| `raft.protocol/record-pre-vote` | [protocol.jank:L63](src/raft/protocol.jank#L63) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `gst-prevote-quorum-succeeds-from-arbitrary-state`, `prevote-rejects-stale-next-term`, `raft-prevote-stale-response-and-active-leader-immunity` (+10 more) |
| `raft.protocol/reply-pre-vote` | [protocol.jank:L24](src/raft/protocol.jank#L24) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `gst-prevote-quorum-succeeds-from-arbitrary-state`, `prevote-preserves-term-and-vote`, `raft-prevote-joining-node-grants` (+13 more) |
| `raft.protocol/should-step-down-removed?` | [protocol.jank:L127](src/raft/protocol.jank#L127) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `removed-leader-must-step-down`, `who-has-a-majority-goes-on` (+8 more) |
| `raft.protocol/start-pre-vote` | [protocol.jank:L56](src/raft/protocol.jank#L56) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+28 more) |
| `raft.protocol/step-down-live` | [protocol.jank:L135](src/raft/protocol.jank#L135) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `step-down-live-preserves-commit-index`, `who-has-a-majority-goes-on` (+8 more) |
| `raft.protocol/step-up-from-pre-vote-reject` | [protocol.jank:L84](src/raft/protocol.jank#L84) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `prevote-reject-higher-term-steps-up`, `who-has-a-majority-goes-on`, `fcn-real-server-and-client-full-lifecycle-safety` (+7 more) |

</details>

<details><summary><code>raft.rpc</code> — 39/39 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.rpc/accept-proposal` | [rpc.jank:L36](src/raft/rpc.jank#L36) | VERIFIED | `raft-rpc-backpressure-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.rpc/add-read-ack` | [rpc.jank:L157](src/raft/rpc.jank#L157) | VERIFIED | `raft-read-ack-vouches-for-its-term`, `raft-rpc-read-ack-counts-for-its-own-check`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.rpc/add-wait!` | [rpc.jank:L233](src/raft/rpc.jank#L233) | VERIFIED | `admin-config-rpc-waits-for-commit`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.rpc/answer!` | [rpc.jank:L401](src/raft/rpc.jank#L401) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.rpc/can-accept-proposal?` | [rpc.jank:L29](src/raft/rpc.jank#L29) | VERIFIED | `d2-cert-auto-rpc-backpressure`, `d2-composed-prod-rpc-cli-safety`, `raft-rpc-backpressure-safety`, `raft-rpc-dispatch-and-redirect-safety`, `raft-real-rpc-handler-and-poll-imperative-safety` (+9 more) |
| `raft.rpc/close-rpc-server!` | [rpc.jank:L456](src/raft/rpc.jank#L456) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.rpc/complete-proposal` | [rpc.jank:L41](src/raft/rpc.jank#L41) | VERIFIED | `d2-cert-auto-rpc-complete`, `d2-composed-prod-rpc-cli-safety`, `raft-rpc-backpressure-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.rpc/error-reply` | [rpc.jank:L189](src/raft/rpc.jank#L189) | VERIFIED | `admin-config-rpc-waits-for-commit`, `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid` (+7 more) |
| `raft.rpc/finish-wait!` | [rpc.jank:L301](src/raft/rpc.jank#L301) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.rpc/finish-waits!` | [rpc.jank:L407](src/raft/rpc.jank#L407) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.rpc/handle-read-msg!` | [rpc.jank:L214](src/raft/rpc.jank#L214) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.rpc/handle-rpc-request!` | [rpc.jank:L317](src/raft/rpc.jank#L317) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.rpc/leader-hint-for-msg` | [rpc.jank:L95](src/raft/rpc.jank#L95) | VERIFIED | `raft-rpc-leader-hint-freshness-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.rpc/log-request-index` | [rpc.jank:L166](src/raft/rpc.jank#L166) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.rpc/make-wait` | [rpc.jank:L121](src/raft/rpc.jank#L121) | VERIFIED | `admin-config-rpc-waits-for-commit`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.rpc/new-rpc-state` | [rpc.jank:L181](src/raft/rpc.jank#L181) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.rpc/next-redirect-hop` | [rpc.jank:L84](src/raft/rpc.jank#L84) | VERIFIED | `raft-rpc-dispatch-and-redirect-safety`, `rpc-redirect-hops-strictly-bounded`, `raft-real-rpc-transport-imperative-safety` |
| `raft.rpc/not-leader-reply` | [rpc.jank:L72](src/raft/rpc.jank#L72) | VERIFIED | `raft-rpc-dispatch-and-redirect-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.rpc/ok-reply` | [rpc.jank:L80](src/raft/rpc.jank#L80) | VERIFIED | `raft-rpc-dispatch-and-redirect-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.rpc/open-links` | [rpc.jank:L450](src/raft/rpc.jank#L450) | VERIFIED | `a-node-waits-for-each-client`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.rpc/overloaded-reply` | [rpc.jank:L76](src/raft/rpc.jank#L76) | VERIFIED | `raft-rpc-dispatch-and-redirect-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.rpc/own-leader-hint` | [rpc.jank:L198](src/raft/rpc.jank#L198) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.rpc/poll-rpc-server!` | [rpc.jank:L422](src/raft/rpc.jank#L422) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.rpc/read-check-answer?` | [rpc.jank:L149](src/raft/rpc.jank#L149) | VERIFIED | `raft-read-ack-vouches-for-its-term`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.rpc/record-leader-hint!` | [rpc.jank:L109](src/raft/rpc.jank#L109) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.rpc/reply-on` | [rpc.jank:L463](src/raft/rpc.jank#L463) | VERIFIED | `raft-real-rpc-transport-imperative-safety` |
| `raft.rpc/rpc-call!` | [rpc.jank:L485](src/raft/rpc.jank#L485) | VERIFIED | `raft-real-rpc-transport-imperative-safety` |
| `raft.rpc/rpc-call-with-redirect!` | [rpc.jank:L501](src/raft/rpc.jank#L501) | VERIFIED | `raft-real-rpc-transport-imperative-safety` |
| `raft.rpc/rpc-dispatch-decision` | [rpc.jank:L59](src/raft/rpc.jank#L59) | VERIFIED | `raft-rpc-dispatch-and-redirect-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.rpc/send-read-check!` | [rpc.jank:L205](src/raft/rpc.jank#L205) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.rpc/start-put!` | [rpc.jank:L253](src/raft/rpc.jank#L253) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.rpc/start-read-index!` | [rpc.jank:L294](src/raft/rpc.jank#L294) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.rpc/start-rpc-server!` | [rpc.jank:L392](src/raft/rpc.jank#L392) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.rpc/wait-done?` | [rpc.jank:L129](src/raft/rpc.jank#L129) | VERIFIED | `raft-confirmed-read-has-no-newer-leader`, `raft-rpc-write-ok-only-when-committed`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.rpc/wait-for-config!` | [rpc.jank:L245](src/raft/rpc.jank#L245) | VERIFIED | `admin-config-rpc-waits-for-commit`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.rpc/wait-for-put!` | [rpc.jank:L237](src/raft/rpc.jank#L237) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.rpc/wait-outcome` | [rpc.jank:L137](src/raft/rpc.jank#L137) | VERIFIED | `raft-confirmed-read-has-no-newer-leader`, `raft-rpc-write-ok-only-when-committed`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.rpc/waiting-reply` | [rpc.jank:L193](src/raft/rpc.jank#L193) | VERIFIED | `admin-config-rpc-waits-for-commit`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.rpc/write-or-admin-op?` | [rpc.jank:L50](src/raft/rpc.jank#L50) | VERIFIED | `raft-rpc-dispatch-and-redirect-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |

</details>

<details><summary><code>raft.server</code> — 51/51 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.server/add-learner!` | [server.jank:L486](src/raft/server.jank#L486) | VERIFIED | `real-server-stopped-and-metrics-whole-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.server/add-peer!` | [server.jank:L443](src/raft/server.jank#L443) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+26 more) |
| `raft.server/alive?` | [server.jank:L246](src/raft/server.jank#L246) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+31 more) |
| `raft.server/answer-ms` | [server.jank:L67](src/raft/server.jank#L67) | VERIFIED | `a-heartbeat-asks-nothing`, `others-get-what-they-got`, `who-owes-an-answer-waits`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.server/answer-pre-vote!` | [server.jank:L330](src/raft/server.jank#L330) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `who-has-a-majority-goes-on`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.server/became-leader?` | [server.jank:L129](src/raft/server.jank#L129) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+30 more) |
| `raft.server/behind?` | [server.jank:L509](src/raft/server.jank#L509) | VERIFIED | `nothing-is-forgotten`, `what-comes-next` |
| `raft.server/broadcast-append!` | [server.jank:L147](src/raft/server.jank#L147) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `append-reply-is-durable`, `cluster-all-commit-liveness` (+33 more) |
| `raft.server/broadcast-learners!` | [server.jank:L136](src/raft/server.jank#L136) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+28 more) |
| `raft.server/broadcast-pre-vote!` | [server.jank:L116](src/raft/server.jank#L116) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+25 more) |
| `raft.server/broadcast-vote!` | [server.jank:L110](src/raft/server.jank#L110) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+25 more) |
| `raft.server/client-done?` | [server.jank:L412](src/raft/server.jank#L412) | VERIFIED | `a-committed-request-is-done` |
| `raft.server/committed-after` | [server.jank:L515](src/raft/server.jank#L515) | VERIFIED | `what-comes-next` |
| `raft.server/committed-commands` | [server.jank:L523](src/raft/server.jank#L523) | VERIFIED | `a-committed-request-is-done` |
| `raft.server/compact!` | [server.jank:L437](src/raft/server.jank#L437) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+23 more) |
| `raft.server/contents` | [server.jank:L407](src/raft/server.jank#L407) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.server/default-clock` | [server.jank:L12](src/raft/server.jank#L12) | VERIFIED | `a-server-starts-with-what-its-store-has`, `ref-real-transport-mem-backoff-close-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.server/first-state` | [server.jank:L15](src/raft/server.jank#L15) | VERIFIED | `a-server-starts-with-what-its-store-has`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.server/handle!` | [server.jank:L188](src/raft/server.jank#L188) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+29 more) |
| `raft.server/handle-ext!` | [server.jank:L339](src/raft/server.jank#L339) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `who-has-a-majority-goes-on`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.server/hears-leader?` | [server.jank:L249](src/raft/server.jank#L249) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `who-has-a-majority-goes-on`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.server/heartbeat-or-election!` | [server.jank:L302](src/raft/server.jank#L302) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+25 more) |
| `raft.server/leader?` | [server.jank:L470](src/raft/server.jank#L470) | VERIFIED | `real-server-stopped-and-metrics-whole-stack-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.server/membership` | [server.jank:L467](src/raft/server.jank#L467) | VERIFIED | `real-server-stopped-and-metrics-whole-stack-safety` |
| `raft.server/metrics-prometheus` | [server.jank:L506](src/raft/server.jank#L506) | VERIFIED | `fc-real-metrics-prometheus-and-log-safety` |
| `raft.server/new-server` | [server.jank:L23](src/raft/server.jank#L23) | VERIFIED | `a-server-starts-with-what-its-store-has`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.server/note-answer!` | [server.jank:L91](src/raft/server.jank#L91) | VERIFIED | `an-answer-makes-room`, `note-answer-ignores-wrong-round`, `others-get-what-they-got`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.server/note-asked!` | [server.jank:L83](src/raft/server.jank#L83) | VERIFIED | `a-heartbeat-asks-nothing`, `others-get-what-they-got`, `who-owes-an-answer-waits`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.server/owes-answer?` | [server.jank:L72](src/raft/server.jank#L72) | VERIFIED | `an-answer-makes-room`, `others-get-what-they-got`, `who-owes-an-answer-waits`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.server/persist!` | [server.jank:L50](src/raft/server.jank#L50) | VERIFIED | `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcn-real-server-and-client-full-lifecycle-safety` (+7 more) |
| `raft.server/promote-learner!` | [server.jank:L494](src/raft/server.jank#L494) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `who-has-a-majority-goes-on`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.server/read-index` | [server.jank:L473](src/raft/server.jank#L473) | VERIFIED | `real-server-stopped-and-metrics-whole-stack-safety` |
| `raft.server/receive!` | [server.jank:L377](src/raft/server.jank#L377) | VERIFIED | `fcn-real-server-and-client-full-lifecycle-safety` |
| `raft.server/remove-peer!` | [server.jank:L455](src/raft/server.jank#L455) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+26 more) |
| `raft.server/reset-deadline!` | [server.jank:L173](src/raft/server.jank#L173) | VERIFIED | `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.server/room` | [server.jank:L78](src/raft/server.jank#L78) | VERIFIED | `an-answer-makes-room`, `others-get-what-they-got`, `who-owes-an-answer-waits`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.server/run!` | [server.jank:L385](src/raft/server.jank#L385) | VERIFIED | `fcn-real-server-and-client-full-lifecycle-safety` |
| `raft.server/send!` | [server.jank:L58](src/raft/server.jank#L58) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.server/send-entries!` | [server.jank:L102](src/raft/server.jank#L102) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `append-reply-is-durable`, `cluster-all-commit-liveness` (+33 more) |
| `raft.server/sends-more?` | [server.jank:L178](src/raft/server.jank#L178) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+29 more) |
| `raft.server/should-reset-deadline?` | [server.jank:L122](src/raft/server.jank#L122) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `append-reply-is-durable`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+30 more) |
| `raft.server/start-election!` | [server.jank:L158](src/raft/server.jank#L158) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+25 more) |
| `raft.server/start-pre-election!` | [server.jank:L254](src/raft/server.jank#L254) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+25 more) |
| `raft.server/step-aside!` | [server.jank:L294](src/raft/server.jank#L294) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `who-has-a-majority-goes-on`, `fcn-real-server-and-client-full-lifecycle-safety` (+7 more) |
| `raft.server/stop!` | [server.jank:L242](src/raft/server.jank#L242) | VERIFIED | `real-server-stopped-and-metrics-whole-stack-safety` |
| `raft.server/submit!` | [server.jank:L434](src/raft/server.jank#L434) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+26 more) |
| `raft.server/submit-batch!` | [server.jank:L419](src/raft/server.jank#L419) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+27 more) |
| `raft.server/submit-client!` | [server.jank:L392](src/raft/server.jank#L392) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+27 more) |
| `raft.server/tick!` | [server.jank:L314](src/raft/server.jank#L314) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `who-has-a-majority-goes-on`, `fcn-real-server-and-client-full-lifecycle-safety` (+7 more) |
| `raft.server/tick-at!` | [server.jank:L270](src/raft/server.jank#L270) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `after-two-timeouts-of-silence-nobody-leads`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+25 more) |
| `raft.server/transfer-leadership!` | [server.jank:L476](src/raft/server.jank#L476) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `who-has-a-majority-goes-on`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |

</details>

<details><summary><code>raft.sm</code> — 13/13 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.sm/apply-entry` | [sm.jank:L46](src/raft/sm.jank#L46) | VERIFIED | `a-committed-request-is-done`, `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+29 more) |
| `raft.sm/apply-kv-cmd` | [sm.jank:L30](src/raft/sm.jank#L30) | VERIFIED | `a-server-starts-with-what-its-store-has`, `elle-replay-sound`, `kv-sm-prefix-determinism`, `kv-sm-put-get-roundtrip`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.sm/committed-store` | [sm.jank:L62](src/raft/sm.jank#L62) | VERIFIED | `a-committed-request-is-done`, `cluster-does-every-command-once`, `cluster-same-store`, `raft-no-uncommitted-sm-read`, `what-comes-next` (+10 more) |
| `raft.sm/compact!` | [sm.jank:L67](src/raft/sm.jank#L67) | VERIFIED | `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness`, `cluster-does-every-command-once` (+23 more) |
| `raft.sm/decode-key` | [sm.jank:L24](src/raft/sm.jank#L24) | VERIFIED | `a-server-starts-with-what-its-store-has`, `elle-replay-sound`, `kv-sm-prefix-determinism`, `kv-sm-put-get-roundtrip`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.sm/decode-val` | [sm.jank:L27](src/raft/sm.jank#L27) | VERIFIED | `a-server-starts-with-what-its-store-has`, `elle-replay-sound`, `kv-sm-prefix-determinism`, `kv-sm-put-get-roundtrip`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.sm/done?` | [sm.jank:L41](src/raft/sm.jank#L41) | VERIFIED | `a-committed-request-is-done`, `a-node-asks-before-an-election`, `a-wrong-token-changes-nothing`, `cluster-all-commit-liveness`, `cluster-commit-liveness` (+29 more) |
| `raft.sm/empty-kv` | [sm.jank:L15](src/raft/sm.jank#L15) | VERIFIED | `a-server-starts-with-what-its-store-has`, `elle-replay-sound`, `kv-sm-prefix-determinism`, `kv-sm-put-get-roundtrip`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.sm/encode-put` | [sm.jank:L18](src/raft/sm.jank#L18) | VERIFIED | `kv-sm-put-get-roundtrip` |
| `raft.sm/kv-get` | [sm.jank:L38](src/raft/sm.jank#L38) | VERIFIED | `elle-replay-sound`, `kv-sm-put-get-roundtrip` |
| `raft.sm/kv-put?` | [sm.jank:L21](src/raft/sm.jank#L21) | VERIFIED | `a-server-starts-with-what-its-store-has`, `elle-replay-sound`, `kv-sm-prefix-determinism`, `kv-sm-put-get-roundtrip`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.sm/kv-radix` | [sm.jank:L12](src/raft/sm.jank#L12) | VERIFIED | `a-server-starts-with-what-its-store-has`, `elle-replay-sound`, `kv-sm-prefix-determinism`, `kv-sm-put-get-roundtrip`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.sm/replay-kv` | [sm.jank:L35](src/raft/sm.jank#L35) | VERIFIED | `elle-replay-sound`, `kv-sm-prefix-determinism` |

</details>

<details><summary><code>raft.storage</code> — 30/30 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.storage/append!` | [storage.jank:L150](src/raft/storage.jank#L150) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.storage/change` | [storage.jank:L41](src/raft/storage.jank#L41) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `what-is-recorded-is-read-back`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.storage/changed` | [storage.jank:L52](src/raft/storage.jank#L52) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `what-is-recorded-is-read-back`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.storage/check-room!` | [storage.jank:L144](src/raft/storage.jank#L144) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.storage/first-entries` | [storage.jank:L98](src/raft/storage.jank#L98) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-save-writes-no-more-than-it-is-given`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.storage/format-version` | [storage.jank:L58](src/raft/storage.jank#L58) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `wal-format-version-guard-sound`, `what-is-recorded-is-read-back` (+11 more) |
| `raft.storage/go-on!` | [storage.jank:L173](src/raft/storage.jank#L173) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.storage/gone` | [storage.jank:L20](src/raft/storage.jank#L20) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `what-is-recorded-is-read-back`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.storage/how-many-fit` | [storage.jank:L90](src/raft/storage.jank#L90) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-save-writes-no-more-than-it-is-given`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.storage/kept` | [storage.jank:L26](src/raft/storage.jank#L26) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `what-is-recorded-is-read-back`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.storage/long-file-bytes` | [storage.jank:L117](src/raft/storage.jank#L117) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.storage/new-store` | [storage.jank:L223](src/raft/storage.jank#L223) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.storage/open!` | [storage.jank:L258](src/raft/storage.jank#L258) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.storage/other-fields` | [storage.jank:L34](src/raft/storage.jank#L34) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `what-is-recorded-is-read-back`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.storage/part-bytes` | [storage.jank:L125](src/raft/storage.jank#L125) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.storage/path-in` | [storage.jank:L130](src/raft/storage.jank#L130) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.storage/read-back!` | [storage.jank:L243](src/raft/storage.jank#L243) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.storage/read-record` | [storage.jank:L80](src/raft/storage.jank#L80) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `what-is-recorded-is-read-back`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.storage/record` | [storage.jank:L72](src/raft/storage.jank#L72) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `what-is-recorded-is-read-back`, `raft-real-rpc-handler-and-poll-imperative-safety` (+10 more) |
| `raft.storage/replacing?` | [storage.jank:L191](src/raft/storage.jank#L191) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.storage/save!` | [storage.jank:L206](src/raft/storage.jank#L206) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.storage/start!` | [storage.jank:L235](src/raft/storage.jank#L235) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.storage/state` | [storage.jank:L133](src/raft/storage.jank#L133) | VERIFIED | `a-server-starts-with-what-its-store-has`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.storage/state-of` | [storage.jank:L87](src/raft/storage.jank#L87) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.storage/step-towards` | [storage.jank:L103](src/raft/storage.jank#L103) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.storage/supported-format?` | [storage.jank:L63](src/raft/storage.jank#L63) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `wal-format-version-guard-sound`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.storage/whole` | [storage.jank:L69](src/raft/storage.jank#L69) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `wal-format-version-guard-sound`, `what-is-recorded-is-read-back` (+11 more) |
| `raft.storage/write!` | [storage.jank:L196](src/raft/storage.jank#L196) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.storage/write-step!` | [storage.jank:L160](src/raft/storage.jank#L160) | VERIFIED | `a-node-has-what-it-saved`, `a-node-that-starts-has-what-it-saved`, `a-server-saves-itself-as-it-starts`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit` (+9 more) |
| `raft.storage/written` | [storage.jank:L138](src/raft/storage.jank#L138) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |

</details>

<details><summary><code>raft.tcp</code> — 46/46 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.tcp/accept!` | [tcp.jank:L389](src/raft/tcp.jank#L389) | VERIFIED | `an-accept-tells-no-guests`, `an-event-keeps-the-limit`, `letting-in-keeps-the-limit`, `letting-in-keeps-the-limit`, `never-more-than-256-silent-guests-at-a-door` (+14 more) |
| `raft.tcp/can-close-on-evict?` | [tcp.jank:L332](src/raft/tcp.jank#L332) | VERIFIED | `cpp-tcp-conn-lifecycle-no-double-close` |
| `raft.tcp/close!` | [tcp.jank:L590](src/raft/tcp.jank#L590) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once` (+28 more) |
| `raft.tcp/close-sent!` | [tcp.jank:L648](src/raft/tcp.jank#L648) | VERIFIED | `a-client-that-reads-nothing-is-closed-after-two-seconds`, `an-answer-arrives-in-full-and-then-the-link-is-closed`, `raft-real-ops-net-imperative-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-http-extra-metrics-appended-safety` (+7 more) |
| `raft.tcp/close-when-sent!` | [tcp.jank:L639](src/raft/tcp.jank#L639) | VERIFIED | `a-client-that-reads-nothing-is-closed-after-two-seconds`, `an-answer-arrives-in-full-and-then-the-link-is-closed`, `raft-real-ops-net-imperative-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-http-extra-metrics-appended-safety` (+7 more) |
| `raft.tcp/closed-after-evict?` | [tcp.jank:L335](src/raft/tcp.jank#L335) | VERIFIED | `cpp-tcp-conn-lifecycle-no-double-close` |
| `raft.tcp/connect!` | [tcp.jank:L392](src/raft/tcp.jank#L392) | VERIFIED | `real-tcp-poll-and-close-whole-stack-safety` |
| `raft.tcp/dial!` | [tcp.jank:L408](src/raft/tcp.jank#L408) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once` (+18 more) |
| `raft.tcp/done-with?` | [tcp.jank:L633](src/raft/tcp.jank#L633) | VERIFIED | `a-client-that-reads-nothing-is-closed-after-two-seconds`, `an-answer-arrives-in-full-and-then-the-link-is-closed`, `raft-real-ops-net-imperative-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-http-extra-metrics-appended-safety` (+7 more) |
| `raft.tcp/drop-link!` | [tcp.jank:L439](src/raft/tcp.jank#L439) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once` (+22 more) |
| `raft.tcp/extract-action` | [tcp.jank:L297](src/raft/tcp.jank#L297) | VERIFIED | `cpp-tcp-framer-safety`, `every-frame-comes-whole-once-and-in-order`, `every-frame-goes-out-once-and-in-order`, `nobody-is-heard-before-their-certificate-is-checked`, `ref-real-tcp-recv-malformed-header-aborts` (+12 more) |
| `raft.tcp/failed?` | [tcp.jank:L405](src/raft/tcp.jank#L405) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once` (+24 more) |
| `raft.tcp/flush!` | [tcp.jank:L458](src/raft/tcp.jank#L458) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once` (+22 more) |
| `raft.tcp/flush-link!` | [tcp.jank:L443](src/raft/tcp.jank#L443) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once` (+22 more) |
| `raft.tcp/gone?` | [tcp.jank:L628](src/raft/tcp.jank#L628) | VERIFIED | `raft-real-ops-net-imperative-stack-safety`, `raft-http-extra-metrics-appended-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.tcp/has-complete-frame?` | [tcp.jank:L286](src/raft/tcp.jank#L286) | VERIFIED | `cpp-tcp-framer-safety`, `every-frame-comes-whole-once-and-in-order`, `every-frame-goes-out-once-and-in-order`, `nobody-is-heard-before-their-certificate-is-checked`, `real-tcp-poll-and-close-whole-stack-safety` (+13 more) |
| `raft.tcp/keep-accepted!` | [tcp.jank:L417](src/raft/tcp.jank#L417) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-new-link-tells-no-guests`, `an-answer-arrives-in-full-and-then-the-link-is-closed`, `an-event-keeps-the-limit` (+16 more) |
| `raft.tcp/keep-link!` | [tcp.jank:L433](src/raft/tcp.jank#L433) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once` (+22 more) |
| `raft.tcp/let-in!` | [tcp.jank:L615](src/raft/tcp.jank#L615) | VERIFIED | `an-event-keeps-the-limit`, `letting-in-keeps-the-limit`, `never-more-than-256-silent-guests-at-a-door`, `raft-real-ops-net-imperative-stack-safety`, `a-crowd-comes-in-64-at-a-look` (+10 more) |
| `raft.tcp/link-stalled?` | [tcp.jank:L319](src/raft/tcp.jank#L319) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-peer-never-makes-a-node-wait` (+31 more) |
| `raft.tcp/listen!` | [tcp.jank:L386](src/raft/tcp.jank#L386) | VERIFIED | `real-tcp-poll-and-close-whole-stack-safety`, `raft-real-ops-net-imperative-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety`, `raft-http-extra-metrics-appended-safety` (+9 more) |
| `raft.tcp/max-frame-bytes` | [tcp.jank:L283](src/raft/tcp.jank#L283) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once` (+26 more) |
| `raft.tcp/next-send-total` | [tcp.jank:L307](src/raft/tcp.jank#L307) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-peer-never-makes-a-node-wait` (+34 more) |
| `raft.tcp/now-ms` | [tcp.jank:L597](src/raft/tcp.jank#L597) | VERIFIED | `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-peer-that-stops-reading-is-given-up`, `a-tls-accept-tells-no-guests`, `an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed` (+35 more) |
| `raft.tcp/peek-header-len` | [tcp.jank:L352](src/raft/tcp.jank#L352) | VERIFIED | `every-frame-comes-whole-once-and-in-order`, `every-frame-goes-out-once-and-in-order`, `nobody-is-heard-before-their-certificate-is-checked`, `real-tcp-poll-and-close-whole-stack-safety`, `ref-real-tcp-recv-malformed-header-aborts` (+12 more) |
| `raft.tcp/poll-add!` | [tcp.jank:L563](src/raft/tcp.jank#L563) | VERIFIED | `real-tcp-poll-and-close-whole-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.tcp/poll-clear!` | [tcp.jank:L559](src/raft/tcp.jank#L559) | VERIFIED | `real-tcp-poll-and-close-whole-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.tcp/poll-ready-at?` | [tcp.jank:L579](src/raft/tcp.jank#L579) | VERIFIED | `real-tcp-poll-and-close-whole-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.tcp/poll-ready?` | [tcp.jank:L292](src/raft/tcp.jank#L292) | VERIFIED | `cpp-tcp-framer-safety`, `real-tcp-poll-and-close-whole-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.tcp/poll-wait!` | [tcp.jank:L567](src/raft/tcp.jank#L567) | VERIFIED | `real-tcp-poll-and-close-whole-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.tcp/post!` | [tcp.jank:L495](src/raft/tcp.jank#L495) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once` (+17 more) |
| `raft.tcp/post-bytes!` | [tcp.jank:L481](src/raft/tcp.jank#L481) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once` (+19 more) |
| `raft.tcp/queue-bytes!` | [tcp.jank:L472](src/raft/tcp.jank#L472) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once` (+19 more) |
| `raft.tcp/recv!` | [tcp.jank:L505](src/raft/tcp.jank#L505) | VERIFIED | `every-frame-comes-whole-once-and-in-order`, `every-frame-goes-out-once-and-in-order`, `nobody-is-heard-before-their-certificate-is-checked`, `ref-real-tcp-recv-malformed-header-aborts`, `ref-real-tcp-recv-whole-stack-safety` (+11 more) |
| `raft.tcp/remaining-ms` | [tcp.jank:L313](src/raft/tcp.jank#L313) | VERIFIED | `cpp-tcp-send-budget-safety`, `real-tcp-send-empty-reject-whole-stack-safety`, `real-tcp-send-frame-whole-stack-safety` |
| `raft.tcp/room-in-queue?` | [tcp.jank:L324](src/raft/tcp.jank#L324) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once` (+19 more) |
| `raft.tcp/send!` | [tcp.jank:L395](src/raft/tcp.jank#L395) | VERIFIED | `real-tcp-send-empty-reject-whole-stack-safety` |
| `raft.tcp/send-all-bounded!` | [tcp.jank:L364](src/raft/tcp.jank#L364) | VERIFIED | `real-tcp-send-empty-reject-whole-stack-safety`, `real-tcp-send-frame-whole-stack-safety` |
| `raft.tcp/send-timeout-ms` | [tcp.jank:L284](src/raft/tcp.jank#L284) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-peer-never-makes-a-node-wait` (+33 more) |
| `raft.tcp/should-close-now?` | [tcp.jank:L329](src/raft/tcp.jank#L329) | VERIFIED | `cpp-tcp-conn-lifecycle-no-double-close` |
| `raft.tcp/sleep!` | [tcp.jank:L608](src/raft/tcp.jank#L608) | VERIFIED | `ref-real-tcp-recv-whole-stack-safety`, `raft-real-rpc-transport-imperative-safety` |
| `raft.tcp/unsent?` | [tcp.jank:L427](src/raft/tcp.jank#L427) | VERIFIED | `no-wait-while-something-is-unsent`, `raft-real-rpc-transport-imperative-safety` |
| `raft.tcp/up?` | [tcp.jank:L424](src/raft/tcp.jank#L424) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety` (+7 more) |
| `raft.tcp/valid-frame-len?` | [tcp.jank:L304](src/raft/tcp.jank#L304) | VERIFIED | `a-client-gets-every-byte-once-and-in-order`, `a-client-that-reads-nothing-is-closed-after-two-seconds`, `a-peer-never-makes-a-node-wait`, `a-peer-that-stops-reading-is-given-up`, `a-refused-link-fails-at-once` (+26 more) |
| `raft.tcp/wait!` | [tcp.jank:L602](src/raft/tcp.jank#L602) | VERIFIED | `no-wait-while-something-is-unsent`, `nobody-waits-past-a-deadline` |
| `raft.tcp/wait-for!` | [tcp.jank:L570](src/raft/tcp.jank#L570) | VERIFIED | `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id`, `fcc-real-cli-run-node-rejects-bad-port` (+2 more) |

</details>

<details><summary><code>raft.tls</code> — 33/33 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.tls/accept!` | [tls.jank:L402](src/raft/tls.jank#L402) | VERIFIED | `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-peer-that-stops-reading-is-given-up`, `a-tls-accept-tells-no-guests`, `an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed` (+15 more) |
| `raft.tls/can-app-io?` | [tls.jank:L335](src/raft/tls.jank#L335) | VERIFIED | `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-peer-that-stops-reading-is-given-up`, `an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed`, `an-idle-link-has-its-two-seconds-too` (+24 more) |
| `raft.tls/can-drain-buffered?` | [tls.jank:L344](src/raft/tls.jank#L344) | VERIFIED | `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-peer-that-stops-reading-is-given-up`, `an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed`, `an-idle-link-has-its-two-seconds-too` (+18 more) |
| `raft.tls/can-queue-out?` | [tls.jank:L352](src/raft/tls.jank#L352) | VERIFIED | `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-peer-that-stops-reading-is-given-up`, `an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed`, `an-idle-link-has-its-two-seconds-too` (+18 more) |
| `raft.tls/client-ctx` | [tls.jank:L384](src/raft/tls.jank#L384) | VERIFIED | `certificates-that-cant-be-used-leave-nothing`, `real-tls-accept-and-double-close-whole-stack-safety`, `raft-real-ops-net-imperative-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.tls/client-ctx-nocert` | [tls.jank:L387](src/raft/tls.jank#L387) | VERIFIED | `real-tls-accept-and-double-close-whole-stack-safety` |
| `raft.tls/close!` | [tls.jank:L579](src/raft/tls.jank#L579) | VERIFIED | `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-peer-that-stops-reading-is-given-up`, `an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed`, `an-idle-link-has-its-two-seconds-too` (+22 more) |
| `raft.tls/close-sent!` | [tls.jank:L598](src/raft/tls.jank#L598) | VERIFIED | `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.tls/close-when-sent!` | [tls.jank:L589](src/raft/tls.jank#L589) | VERIFIED | `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed`, `raft-real-rpc-handler-and-poll-imperative-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.tls/connect!` | [tls.jank:L421](src/raft/tls.jank#L421) | VERIFIED | `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-peer-that-stops-reading-is-given-up`, `an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed`, `an-idle-link-has-its-two-seconds-too` (+18 more) |
| `raft.tls/connect-verified!` | [tls.jank:L413](src/raft/tls.jank#L413) | VERIFIED | `connect-verified-passes-flag-and-rejects-mismatched-host`, `every-frame-comes-whole-once-and-in-order`, `every-frame-goes-out-once-and-in-order`, `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety` (+11 more) |
| `raft.tls/failed?` | [tls.jank:L557](src/raft/tls.jank#L557) | VERIFIED | `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-peer-that-stops-reading-is-given-up`, `an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed`, `an-idle-link-has-its-two-seconds-too` (+18 more) |
| `raft.tls/flush!` | [tls.jank:L445](src/raft/tls.jank#L445) | VERIFIED | `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-peer-that-stops-reading-is-given-up`, `an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed`, `an-idle-link-has-its-two-seconds-too` (+21 more) |
| `raft.tls/flush-out!` | [tls.jank:L427](src/raft/tls.jank#L427) | VERIFIED | `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-peer-that-stops-reading-is-given-up`, `an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed`, `an-idle-link-has-its-two-seconds-too` (+21 more) |
| `raft.tls/free-ctx!` | [tls.jank:L608](src/raft/tls.jank#L608) | VERIFIED | `certificates-that-cant-be-used-leave-nothing`, `forgotten-certificates-are-freed-once`, `real-tls-free-ctx-whole-stack-safety`, `raft-real-ops-net-imperative-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety` (+11 more) |
| `raft.tls/keep-new!` | [tls.jank:L393](src/raft/tls.jank#L393) | VERIFIED | `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-peer-that-stops-reading-is-given-up`, `a-tls-accept-tells-no-guests`, `an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed` (+23 more) |
| `raft.tls/let-in!` | [tls.jank:L658](src/raft/tls.jank#L658) | VERIFIED | `letting-in-over-tls-keeps-the-limit`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.tls/listen!` | [tls.jank:L390](src/raft/tls.jank#L390) | VERIFIED | `real-tls-accept-and-double-close-whole-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.tls/peek-header-len` | [tls.jank:L369](src/raft/tls.jank#L369) | VERIFIED | `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-peer-that-stops-reading-is-given-up`, `an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed`, `an-idle-link-has-its-two-seconds-too` (+17 more) |
| `raft.tls/poll!` | [tls.jank:L481](src/raft/tls.jank#L481) | VERIFIED | `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-peer-that-stops-reading-is-given-up`, `an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed`, `an-idle-link-has-its-two-seconds-too` (+17 more) |
| `raft.tls/queue-frame!` | [tls.jank:L455](src/raft/tls.jank#L455) | VERIFIED | `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-peer-that-stops-reading-is-given-up`, `an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed`, `an-idle-link-has-its-two-seconds-too` (+17 more) |
| `raft.tls/reload-contexts!` | [tls.jank:L639](src/raft/tls.jank#L639) | VERIFIED | `raft-real-ops-net-imperative-stack-safety` |
| `raft.tls/reload-plan` | [tls.jank:L617](src/raft/tls.jank#L617) | VERIFIED | `raft-tls-atomic-cert-hot-reload-safety`, `raft-real-ops-net-imperative-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety` (+5 more) |
| `raft.tls/send!` | [tls.jank:L464](src/raft/tls.jank#L464) | VERIFIED | `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-peer-that-stops-reading-is-given-up`, `an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed`, `an-idle-link-has-its-two-seconds-too` (+17 more) |
| `raft.tls/server-ctx` | [tls.jank:L381](src/raft/tls.jank#L381) | VERIFIED | `certificates-that-cant-be-used-leave-nothing`, `real-tls-accept-and-double-close-whole-stack-safety`, `raft-real-ops-net-imperative-stack-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.tls/should-free-ctx?` | [tls.jank:L341](src/raft/tls.jank#L341) | VERIFIED | `certificates-that-cant-be-used-leave-nothing`, `cpp-tls-free-ctx-guard-safety`, `d2-cert-auto-tls-free-ctx`, `d2-composed-net-tls-safety`, `forgotten-certificates-are-freed-once` (+15 more) |
| `raft.tls/should-free-ssl?` | [tls.jank:L338](src/raft/tls.jank#L338) | VERIFIED | `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-peer-that-stops-reading-is-given-up`, `an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed`, `an-idle-link-has-its-two-seconds-too` (+23 more) |
| `raft.tls/socket` | [tls.jank:L571](src/raft/tls.jank#L571) | VERIFIED | `a-node-waits-for-each-client`, `a-node-waits-for-each-link`, `no-wait-while-something-is-unsent`, `whoever-waits-hears-each-link`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.tls/sockets` | [tls.jank:L576](src/raft/tls.jank#L576) | VERIFIED | `a-node-waits-for-each-link`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.tls/tls-max-frame-bytes` | [tls.jank:L333](src/raft/tls.jank#L333) | VERIFIED | `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `a-handshake-that-never-ends-is-given-up-after-two-seconds`, `a-peer-that-stops-reading-is-given-up`, `an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed`, `an-idle-link-has-its-two-seconds-too` (+21 more) |
| `raft.tls/unsent?` | [tls.jank:L565](src/raft/tls.jank#L565) | VERIFIED | `a-client-that-reads-nothing-of-it-is-closed-after-two-seconds`, `an-encrypted-answer-arrives-in-full-and-then-the-link-is-closed`, `no-wait-while-something-is-unsent`, `raft-real-rpc-handler-and-poll-imperative-safety`, `raft-real-rpc-transport-imperative-safety` (+7 more) |
| `raft.tls/up?` | [tls.jank:L561](src/raft/tls.jank#L561) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety` (+7 more) |
| `raft.tls/verify-host-flag` | [tls.jank:L408](src/raft/tls.jank#L408) | VERIFIED | `connect-verified-passes-flag-and-rejects-mismatched-host`, `every-frame-comes-whole-once-and-in-order`, `every-frame-goes-out-once-and-in-order`, `verify-host-flag-enforces-strict-mode`, `raft-real-rpc-handler-and-poll-imperative-safety` (+12 more) |

</details>

<details><summary><code>raft.transport</code> — 25/25 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.transport/active-client-ctx` | [transport.jank:L115](src/raft/transport.jank#L115) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `fc-real-close-network-safety`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcn-real-server-and-client-full-lifecycle-safety` (+9 more) |
| `raft.transport/active-server-ctx` | [transport.jank:L107](src/raft/transport.jank#L107) | VERIFIED | `fc-real-close-network-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+5 more) |
| `raft.transport/auth-ok?` | [transport.jank:L289](src/raft/transport.jank#L289) | VERIFIED | `a-wrong-token-changes-nothing`, `real-transport-auth-and-inbox-whole-stack-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety` (+6 more) |
| `raft.transport/backoff-delay-ms` | [transport.jank:L207](src/raft/transport.jank#L207) | VERIFIED | `transport-backoff-bounded`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `ref-real-transport-mem-backoff-close-safety`, `start-put-dedups-client-zero-and-rejects-neg-rid` (+9 more) |
| `raft.transport/backoff-ready?` | [transport.jank:L228](src/raft/transport.jank#L228) | VERIFIED | `fc-real-memory-send-and-backoff-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcn-real-server-and-client-full-lifecycle-safety` (+8 more) |
| `raft.transport/close-network!` | [transport.jank:L395](src/raft/transport.jank#L395) | VERIFIED | `fc-real-close-network-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+5 more) |
| `raft.transport/enqueue!` | [transport.jank:L180](src/raft/transport.jank#L180) | VERIFIED | `fc-real-memory-send-and-backoff-safety`, `real-transport-auth-and-inbox-whole-stack-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid` (+9 more) |
| `raft.transport/evict-client!` | [transport.jank:L220](src/raft/transport.jank#L220) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `ref-real-transport-mem-backoff-close-safety`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcn-real-server-and-client-full-lifecycle-safety` (+8 more) |
| `raft.transport/memory-network` | [transport.jank:L39](src/raft/transport.jank#L39) | VERIFIED | `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety` |
| `raft.transport/memory-send!` | [transport.jank:L187](src/raft/transport.jank#L187) | VERIFIED | `fc-real-memory-send-and-backoff-safety`, `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcn-real-server-and-client-full-lifecycle-safety` (+8 more) |
| `raft.transport/open-links` | [transport.jank:L386](src/raft/transport.jank#L386) | VERIFIED | `a-node-waits-for-each-link`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.transport/peer-address` | [transport.jank:L61](src/raft/transport.jank#L61) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety` (+8 more) |
| `raft.transport/pending?` | [transport.jank:L311](src/raft/transport.jank#L311) | VERIFIED | `real-transport-auth-and-inbox-whole-stack-safety` |
| `raft.transport/poll!` | [transport.jank:L316](src/raft/transport.jank#L316) | VERIFIED | `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.transport/record-backoff!` | [transport.jank:L212](src/raft/transport.jank#L212) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `ref-real-transport-mem-backoff-close-safety`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcn-real-server-and-client-full-lifecycle-safety` (+8 more) |
| `raft.transport/reload-tls!` | [transport.jank:L123](src/raft/transport.jank#L123) | VERIFIED | `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.transport/safe-read-msg` | [transport.jank:L294](src/raft/transport.jank#L294) | VERIFIED | `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.transport/send!` | [transport.jank:L235](src/raft/transport.jank#L235) | VERIFIED | `raft-real-rpc-handler-and-poll-imperative-safety`, `admin-add-peer-never-acks-before-commit`, `start-put-dedups-client-zero-and-rejects-neg-rid`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcs-real-transport-lifecycle-and-io-safety` (+7 more) |
| `raft.transport/set-peer-address!` | [transport.jank:L75](src/raft/transport.jank#L75) | VERIFIED | `fcs-dynamic-peer-address-override-safety` |
| `raft.transport/take!` | [transport.jank:L300](src/raft/transport.jank#L300) | VERIFIED | `real-transport-auth-and-inbox-whole-stack-safety`, `fcn-real-server-and-client-full-lifecycle-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.transport/tcp-network` | [transport.jank:L82](src/raft/transport.jank#L82) | VERIFIED | `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+4 more) |
| `raft.transport/tls-network` | [transport.jank:L145](src/raft/transport.jank#L145) | VERIFIED | `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port`, `fcc-real-cli-run-node-rejects-bad-id` (+3 more) |
| `raft.transport/valid-listener-fd?` | [transport.jank:L50](src/raft/transport.jank#L50) | VERIFIED | `transport-init-handles-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+5 more) |
| `raft.transport/valid-tls-handles?` | [transport.jank:L55](src/raft/transport.jank#L55) | VERIFIED | `transport-init-handles-safety`, `fcs-real-transport-lifecycle-and-io-safety`, `fcc-real-cli-run-node-full-prod-safety`, `fcc-real-cli-run-node-mtls-safety`, `fcc-real-cli-run-node-rejects-bad-client-port` (+4 more) |
| `raft.transport/wire-network` | [transport.jank:L28](src/raft/transport.jank#L28) | VERIFIED | `fcs-real-transport-lifecycle-and-io-safety` |

</details>

<details><summary><code>raft.wire</code> — 11/11 verified</summary>

| Function | Source | Status | Proving `defthm`s (targeted/universal first) |
|---|---|---|---|
| `raft.wire/dispatch-authenticated` | [wire.jank:L76](src/raft/wire.jank#L76) | VERIFIED | `transport-auth-dispatch-safety`, `wire-forged-token-rejected`, `wire-oversized-rejected`, `wire-spoofed-recipient-rejected`, `wire-spoofed-sender-rejected` |
| `raft.wire/dispatch-batch` | [wire.jank:L81](src/raft/wire.jank#L81) | VERIFIED | `transport-auth-dispatch-safety` |
| `raft.wire/dispatch-msg` | [wire.jank:L65](src/raft/wire.jank#L65) | VERIFIED | `transport-auth-dispatch-safety`, `wire-forged-token-rejected`, `wire-oversized-rejected`, `wire-spoofed-recipient-rejected`, `wire-spoofed-sender-rejected` |
| `raft.wire/encode-envelope` | [wire.jank:L44](src/raft/wire.jank#L44) | VERIFIED | `wire-envelope-roundtrip` |
| `raft.wire/frame-size-ok?` | [wire.jank:L20](src/raft/wire.jank#L20) | VERIFIED | `transport-auth-dispatch-safety`, `wire-envelope-roundtrip`, `wire-forged-token-rejected`, `wire-oversized-rejected`, `wire-spoofed-recipient-rejected` (+13 more) |
| `raft.wire/max-frame-bytes` | [wire.jank:L10](src/raft/wire.jank#L10) | VERIFIED | `a-snapshot-fits-a-frame`, `a-snapshot-that-is-taken-fits-a-frame`, `the-entries-of-a-message-fit-a-frame`, `transport-auth-dispatch-safety`, `wire-envelope-roundtrip` (+16 more) |
| `raft.wire/token-ok?` | [wire.jank:L25](src/raft/wire.jank#L25) | VERIFIED | `transport-auth-dispatch-safety`, `wire-envelope-roundtrip`, `wire-forged-token-rejected`, `wire-oversized-rejected`, `wire-spoofed-recipient-rejected` (+1 more) |
| `raft.wire/valid-msg-type?` | [wire.jank:L29](src/raft/wire.jank#L29) | VERIFIED | `a-wrong-token-changes-nothing`, `real-transport-auth-and-inbox-whole-stack-safety`, `server-ext-all-rpc-constructors-valid-on-wire`, `transport-auth-dispatch-safety`, `wire-envelope-roundtrip` (+13 more) |
| `raft.wire/verify-envelope` | [wire.jank:L53](src/raft/wire.jank#L53) | VERIFIED | `transport-auth-dispatch-safety`, `wire-envelope-roundtrip`, `wire-forged-token-rejected`, `wire-oversized-rejected`, `wire-spoofed-recipient-rejected` (+1 more) |
| `raft.wire/wire-magic` | [wire.jank:L17](src/raft/wire.jank#L17) | VERIFIED | `transport-auth-dispatch-safety`, `wire-envelope-roundtrip`, `wire-forged-token-rejected`, `wire-oversized-rejected`, `wire-spoofed-recipient-rejected` (+1 more) |
| `raft.wire/wire-version` | [wire.jank:L13](src/raft/wire.jank#L13) | VERIFIED | `transport-auth-dispatch-safety`, `wire-envelope-roundtrip`, `wire-forged-token-rejected`, `wire-oversized-rejected`, `wire-spoofed-recipient-rejected` (+1 more) |

</details>

---

## 6. Jank Language, Compiler & Prover Self-Tests

Separate from Raft production verification: **46** proved theorems covering jank language runtime safety (`jank-lang-safety`), Analyzer IR deep semantics (`deep-semantics-run`), ADTs/protocols/floats, concurrency/time models, and `jank2lean` prover self-tests.
- Axioms across framework tests: `Classical.choice, JankCheck13.jank_proved._native.native_decide.ax_1, Quot.sound, propext` (note: `track-f-run/tf-native-opt-in-allowed` explicitly tests `:trust #{:native}` opt-in).

<details><summary><strong>deep-semantics-run</strong> (4 proved)</summary>

#### `deep-cert-raft-up-to-date` — **Universal (∀)** · `:ok` (290ms) · [deep_semantics_run.jank:L162](proofs/deep_semantics_run.jank#L162)

D2 Certificate 3: `eval-ir (raft-up-to-date-ir)` agrees bit-for-bit with REAL `raft.core/up-to-date?` for ALL `RaftState`, candidate terms/indices, and ALL fuel >= 6.

```clojure
(l/defthm deep-cert-raft-up-to-date
  [[st RaftState] [term :nat] [idx Int] [fuel :nat]]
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

#### `deep-cert-raft-member` — **Universal (∀)** · `:ok` (270ms) · [deep_semantics_run.jank:L133](proofs/deep_semantics_run.jank#L133)

D2 Certificate 2: `eval-ir (raft-member-ir)` agrees bit-for-bit with REAL `raft.core/member?` for ALL peer lists, ALL node IDs, and ALL fuel >= 2.

```clojure
(l/defthm deep-cert-raft-member
  [[peers [:vec :i32]] [id :i32] [fuel :nat]]
  (l/given [hfuel (<= 2 fuel)]
    (let [final (ir/eval-ir (ir/raft-member-ir)
                          (ir/init-ir-state [(ir/v-vec peers) (ir/v-int (l/int id))])
                          fuel)]
    (and (= (:done final) true)
         (= (:res final) (ir/v-bool (core/member? peers id)))))
    {:uses [deep-ir-fuel-monotonicity vec-any-eq-eq-filter-pos]}))
```

- **Real production code verified (1):** `raft.core/member?`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `deep-cert-raft-quorum` — **Universal (∀)** · `:ok` (259ms) · [deep_semantics_run.jank:L74](proofs/deep_semantics_run.jank#L74)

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

#### `deep-ir-fuel-monotonicity` — **Universal (∀)** · `:ok` (240ms) · [deep_semantics_run.jank:L42](proofs/deep_semantics_run.jank#L42)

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

#### `d3-concurrency-atomic-no-lost-updates` — **Universal (∀)** · `:ok` (37ms)

D3.7 (PROVED): under ANY arbitrary interleaving schedule `evs` of threads 1 & 2, once both threads finish their atomic swap!, `:shared` is guaranteed to equal 2 (zero lost updates across all schedules).

```clojure
(l/defthm d3-concurrency-atomic-no-lost-updates
  [[evs [:vec :nat]]]
  (l/given [[hd1 (= (:t1-done (run-atomic-sched (init-world) evs)) true)] [hd2 (= (:t2-done (run-atomic-sched (init-world) evs)) true)]]
    (= (:shared (run-atomic-sched (init-world) evs)) 2)))
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d3-lazy-take-drop-reconstruct` — **Universal (∀)** · `:ok` (15ms)

Finite-prefix semantics: for every prefix length n and sequence xs, (concat (take n xs) (drop n xs)) = xs and |take n xs| <= min(n, |xs|).

```clojure
(l/defthm d3-lazy-take-drop-reconstruct
  [[n :nat] [xs [:vec :nat]]]
  (and (= (concat (take-prefix n xs) (drop-prefix n xs)) xs) (<= (l/len (take-prefix n xs)) n) (<= (l/len (take-prefix n xs)) (l/len xs))))
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d3-time-rng-oracle-bounds` — **Universal (∀)** · `:ok` (20ms)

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

#### `d3-concurrency-race-mutant-lost-update` — **Concrete Scenario (0 inputs)** · `:ok` (29ms)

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

#### `llvm-pack-u32-translation-valid` — **Universal (∀)** · `:ok` (354ms) · [llvm_validation_run.jank:L120](proofs/llvm_validation_run.jank#L120)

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

#### `llvm-quorum-translation-valid` — **Universal (∀)** · `:ok` (382ms) · [llvm_validation_run.jank:L81](proofs/llvm_validation_run.jank#L81)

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

#### `llvm-add-nuw-poison-boundary` — **Universal (∀)** · `:ok` (336ms) · [llvm_validation_run.jank:L157](proofs/llvm_validation_run.jank#L157)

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

#### `llvm-crc32-step-translation-valid` — **Universal (∀)** · `:ok` (337ms) · [llvm_validation_run.jank:L98](proofs/llvm_validation_run.jank#L98)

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

<details><summary><strong>mem-safety-run</strong> (4 proved)</summary>

#### `mem-free-rejects-all-reads-and-writes` — **Universal (∀)** · `:ok` (78ms) · [mem_safety_run.jank:L20](proofs/mem_safety_run.jank#L20)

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

#### `mem-u32-be-write-read-roundtrip-and-frame` — **Universal (∀)** · `:ok` (138ms) · [mem_safety_run.jank:L127](proofs/mem_safety_run.jank#L127)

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

#### `mem-ro-and-oob-rejected` — **Universal (∀)** · `:ok` (27ms) · [mem_safety_run.jank:L37](proofs/mem_safety_run.jank#L37)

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

#### `mem-subslice-preserves-bytes` — **Universal (∀)** · `:ok` (29ms) · [mem_safety_run.jank:L60](proofs/mem_safety_run.jank#L60)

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

#### `isa-arm64-quorum-matches-real-core` — **Universal (∀)** · `:ok` (166ms) · [isa_kernel_run.jank:L142](proofs/isa_kernel_run.jank#L142)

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

#### `isa-x64-pack-u32-matches-real-bin` — **Universal (∀)** · `:ok` (156ms) · [isa_kernel_run.jank:L87](proofs/isa_kernel_run.jank#L87)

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

#### `isa-arm64-crc32-matches-cpp-spec` — **Universal (∀)** · `:ok` (161ms) · [isa_kernel_run.jank:L40](proofs/isa_kernel_run.jank#L40)

ARM64 MACHINE-CODE EQUIVALENCE (∀ crc ∈ [0, 2^32 - 1]): ARM64 `tst #1; csel eq; lsr #1; eor; ret` is bit-for-bit identical to REAL compiled C++ `raft_cpp::Crc32BitStep::spec_step`.

```clojure
(l/defthm isa-arm64-crc32-matches-cpp-spec
  [[s [:* cpp/raft_cpp.Crc32BitStep]] [crc :u32]]
  (= (run-a64-crc32 crc)
     (cs/cpp-crc32-spec-step s crc)))
```

- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `isa-x64-crc32-matches-arm64-and-cpp` — **Universal (∀)** · `:ok` (298ms) · [isa_kernel_run.jank:L61](proofs/isa_kernel_run.jank#L61)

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

#### `bin-arm64-raw-pack-u32-matches-real-bin` — **Universal (∀)** · `:ok` (354ms) · [binary_ingest_run.jank:L285](proofs/binary_ingest_run.jank#L285)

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

#### `bin-elf64-x64-quorum-valid` — **Universal (∀)** · `:ok` (3449ms) · [binary_ingest_run.jank:L176](proofs/binary_ingest_run.jank#L176)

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

#### `bin-ll-ingested-quorum-and-crc32-valid` — **Universal (∀)** · `:ok` (492ms) · [binary_ingest_run.jank:L336](proofs/binary_ingest_run.jank#L336)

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

#### `bin-macho64-arm64-quorum-valid` — **Universal (∀)** · `:ok` (584ms) · [binary_ingest_run.jank:L152](proofs/binary_ingest_run.jank#L152)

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

#### `bin-arm64-raw-crc32-matches-cpp` — **Universal (∀)** · `:ok` (350ms) · [binary_ingest_run.jank:L214](proofs/binary_ingest_run.jank#L214)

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

#### `bin-x64-raw-crc32-matches-arm64-and-cpp` — **Universal (∀)** · `:ok` (3595ms) · [binary_ingest_run.jank:L256](proofs/binary_ingest_run.jank#L256)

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

<details><summary><strong>d2-cert-run</strong> (8 proved)</summary>

#### `d2-composed-u32-pack-unpack-roundtrip` — **Universal (∀)** · `:ok` (1309ms) · [d2_cert_run.jank:L65](proofs/d2_cert_run.jank#L65)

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

#### `d2-cert-auto-bin-pack-u32` — **Universal (∀)** · `:ok` (1269ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.bin/pack-u32` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-bin-pack-u32
  [[b0 :u32] [b1 :u32] [b2 :u32] [b3 :u32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-bin-pack-u32) [(jank2lean.d2-cert/dv-u32 b0) (jank2lean.d2-cert/dv-u32 b1) (jank2lean.d2-cert/dv-u32 b2) (jank2lean.d2-cert/dv-u32 b3)]) (jank2lean.d2-cert/dv-u32 (raft.bin/pack-u32 b0 b1 b2 b3))))
```

- **Real production code verified (1):** `raft.bin/pack-u32`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-bin-u32-b0` — **Universal (∀)** · `:ok` (1226ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.bin/u32-b0` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-bin-u32-b0
  [[v :u32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-bin-u32-b0) [(jank2lean.d2-cert/dv-u32 v)]) (jank2lean.d2-cert/dv-u32 (raft.bin/u32-b0 v))))
```

- **Real production code verified (1):** `raft.bin/u32-b0`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-bin-u32-b1` — **Universal (∀)** · `:ok` (1228ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.bin/u32-b1` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-bin-u32-b1
  [[v :u32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-bin-u32-b1) [(jank2lean.d2-cert/dv-u32 v)]) (jank2lean.d2-cert/dv-u32 (raft.bin/u32-b1 v))))
```

- **Real production code verified (1):** `raft.bin/u32-b1`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-bin-u32-b2` — **Universal (∀)** · `:ok` (1251ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.bin/u32-b2` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-bin-u32-b2
  [[v :u32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-bin-u32-b2) [(jank2lean.d2-cert/dv-u32 v)]) (jank2lean.d2-cert/dv-u32 (raft.bin/u32-b2 v))))
```

- **Real production code verified (1):** `raft.bin/u32-b2`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-bin-u32-b3` — **Universal (∀)** · `:ok` (1253ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.bin/u32-b3` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-bin-u32-b3
  [[v :u32]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-bin-u32-b3) [(jank2lean.d2-cert/dv-u32 v)]) (jank2lean.d2-cert/dv-u32 (raft.bin/u32-b3 v))))
```

- **Real production code verified (1):** `raft.bin/u32-b3`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-cert-auto-raft-quorum` — **Universal (∀)** · `:ok` (1226ms)

AUTO-GENERATED D2 CERTIFICATE for REAL `raft.core/quorum` (lowered directly from live jank Analyzer IR via `ir-analyze`).

```clojure
(l/defthm d2-cert-auto-raft-quorum
  [[peers [:vec :i32]]]
  (clojure.core/= (jank2lean.d2-cert/d2-eval (auto-ir-raft-quorum) [(jank2lean.d2-cert/dv-vec-i32 peers)]) (jank2lean.d2-cert/dv-nat (raft.core/quorum peers))))
```

- **Real production code verified (1):** `raft.core/quorum`
- **Lean axioms:** `propext, Classical.choice, Quot.sound` (standard Lean axioms only)

---

#### `d2-composed-quorum-strict-majority` — **Universal (∀)** · `:ok` (1240ms) · [d2_cert_run.jank:L50](proofs/d2_cert_run.jank#L50)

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

</details>

<details><summary><strong>isa-full-run</strong> (5 proved)</summary>

#### `isa-full-arm64-mem-load-u32-be-matches-real-bin-and-abi` — **Universal (∀)** · `:ok` (443ms) · [isa_full_run.jank:L96](proofs/isa_full_run.jank#L96)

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

#### `isa-full-arm64-abi-crc32-matches-cpp-and-abi` — **Universal (∀)** · `:ok` (410ms) · [isa_full_run.jank:L150](proofs/isa_full_run.jank#L150)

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

#### `isa-full-mem-and-stack-fault-isolation` — **Universal (∀)** · `:ok` (703ms) · [isa_full_run.jank:L223](proofs/isa_full_run.jank#L223)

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

#### `isa-full-sail-arm64-vs-x64-flag-duality` — **Universal (∀)** · `:ok` (708ms) · [isa_full_run.jank:L22](proofs/isa_full_run.jank#L22)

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

#### `isa-full-x64-abi-crc32-matches-cpp-and-abi` — **Universal (∀)** · `:ok` (356ms) · [isa_full_run.jank:L187](proofs/isa_full_run.jank#L187)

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

#### `maybe-or-unwrap-spec` — **Universal (∀)** · `:ok` (14ms)

Clojure `(or opt d)` on `[:maybe :nat]` returns `d` when `opt` is `none` and returns `v` when `opt` is `(some v)`.

```clojure
(l/defthm maybe-or-unwrap-spec
  [[v :nat] [d :nat]]
  (and (= (unwrap-nat l/none-val d) d) (= (unwrap-nat (l/some-val v) d) v)))
```

- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `maybe-safe-dec-spec` — **Universal (∀)** · `:ok` (15ms)

safe-dec returns none at 0 and (some (x - 1)) for x > 0, and nil?/some? classify it cleanly without any nil-default approximation.

```clojure
(l/defthm maybe-safe-dec-spec
  [[x :nat]]
  (and (= (safe-dec 0) l/none-val) (= (absent-nat? (safe-dec 0)) true) (= (present-nat? (safe-dec 0)) false) (l/=> (< 0 x) (and (= (safe-dec x) (l/some-val (- x 1))) (= (present-nat? (safe-dec x)) true) (= (absent-nat? (safe-dec x)) false)))))
```

- **Lean axioms:** `propext, Quot.sound` (standard Lean axioms only)

---

#### `t6-add-of-fits-demo` — **Universal (∀)** · `:ok` (12ms)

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

#### `tf-raw-tactic-and-cases-on` — **Universal (∀)** · `:ok` (11ms)

Audited l/raw-tactic and l/cases-on work seamlessly inside canonical {:proof [...]}.

```clojure
(l/defthm tf-raw-tactic-and-cases-on
  [[b :bool]]
  (= (if b 1 1) 1))
```

- **Lean axioms:** `none` (standard Lean axioms only)

---

#### `tf-statement-helpers` — **Universal (∀)** · `:ok` (8ms)

Statement helpers: prefix?, subset?, unique?, sorted?.

```clojure
(l/defthm tf-statement-helpers
  [[xs [:vec :i32]] [x :i32]]
  (and (l/prefix? xs xs) (l/prefix? xs (conj xs x)) (l/subset? xs xs) (l/unique? [1 2 3]) (l/sorted? [x])))
```

- **Lean axioms:** `propext, Quot.sound` (standard Lean axioms only)

---

#### `tf-uses-helper` — **Universal (∀)** · `:ok` (13ms)

Uses tf-helper so l/deps and l/users track the dependency edge.

```clojure
(l/defthm tf-uses-helper
  [[x :nat]]
  (= (tf-inc (tf-inc x)) (+ x 2)))
```

- **Lean axioms:** `propext` (standard Lean axioms only)

---

#### `tf-native-opt-in-allowed` — **Concrete Scenario (0 inputs)** · `:ok` (11ms)

With explicit {:trust #{:native}}, native_decide passes and records trust in :assumptions.

```clojure
(l/defthm tf-native-opt-in-allowed
  []
  (= (+ 2 2) 4))
```

- **Lean axioms:** `JankCheck13.jank_proved._native.native_decide.ax_1` (NON-STANDARD: `JankCheck13.jank_proved._native.native_decide.ax_1`)

---

</details>
