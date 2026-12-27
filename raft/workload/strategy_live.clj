;; SPDX-License-Identifier: MIT
;; Hot-reloadable live configuration for raft/workload/strategy.clj.
;; Edit this file (or redefine vars via nREPL on port 1667) at any time during a 6h run;
;; the strategy reloads it automatically on every generation boundary (zero downtime).
(ns strategy-live)

(def version "raft-clj-strategy-v22")

;; `*.swarm <name>` draws 0..7 and keeps the item when < threshold.
(def keep-w [[0 1 1.0]])
(def drop-w [[7 8 1.0]])

;; Active regimes cycled across timelines. Each entry has :name, :weight (relative picks),
;; and :plan (map of named-decision -> [[lo hi prob] ...] ranges).
;; Both platform fault swarm decisions AND workload `w/decide` decisions are steered here!
(def regimes
  [{:name "write-heavy-snapshot-and-crash"
    :weight 3
    :plan {"fault.swarm crash" keep-w
           "fault.swarm durable_crash" keep-w
           "fault.swarm disk" keep-w
           "fault.swarm sync_stall" keep-w
           "fault.swarm outage" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm membership" keep-w
           "raft.client-op" [[0 1 0.60] [5 6 0.25] [1 2 0.15]] ;; heavy writes + dup-retries -> rapid snapshots!
           "raft.remove-target" [[0 1 1.0]]}}

   {:name "read-heavy-partition-and-transfer"
    :weight 3
    :plan {"fault.swarm partition" keep-w
           "fault.swarm isolate" keep-w
           "fault.swarm pause" keep-w
           "fault.swarm process_pause" keep-w
           "fault.swarm clock_skew" keep-w
           "fault.swarm signals" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm transfer" keep-w
           "composer.swarm membership" keep-w
           "raft.client-op" [[1 2 0.65] [0 1 0.25] [4 5 0.10]] ;; heavy ReadIndex under leader transitions!
           "fault.swarm outage" drop-w
           "fault.swarm disk" drop-w}}

   {:name "self-removal-crash-storm"
    :weight 2
    :plan {"fault.swarm partition" keep-w
           "fault.swarm pause" keep-w
           "fault.swarm crash" keep-w
           "fault.swarm durable_crash" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm membership" keep-w
           "composer.swarm transfer" keep-w
           "raft.remove-target" [[0 1 1.0]]
           "raft.rejoin-mode" [[1 2 1.0]]}}

   {:name "degrade-throttle-and-interleave"
    :weight 2
    :plan {"fault.swarm degrade" keep-w
           "fault.swarm throttle" keep-w
           "fault.swarm interleave" keep-w
           "fault.swarm process_pause" keep-w
           "fault.swarm stop" keep-w
           "fault.swarm clock_skew" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm membership" keep-w
           "composer.swarm transfer" keep-w
           "raft.remove-target" [[1 2 1.0]]
           "raft.rejoin-mode" [[0 1 1.0]]}}

   {:name "cid0-dedup-and-disk-faults"
    :weight 2
    :plan {"fault.swarm disk" keep-w
           "fault.swarm sync_stall" keep-w
           "fault.swarm crash" keep-w
           "fault.swarm durable_crash" keep-w
           "fault.swarm restart" keep-w
           "composer.swarm clients" keep-w
           "raft.client-id-mode" [[3 4 1.0]]
           "raft.client-op" [[0 1 0.45] [5 6 0.35] [1 2 0.20]]}}

   {:name "clock-skew-and-asymmetric-partition"
    :weight 3
    :plan {"fault.swarm clock_skew" keep-w
           "fault.swarm partition" keep-w
           "fault.swarm isolate" keep-w
           "fault.swarm clog" keep-w
           "fault.swarm degrade" keep-w
           "fault.swarm process_pause" keep-w
           "fault.swarm signals" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm transfer" keep-w
           "composer.swarm membership" keep-w
           "raft.client-op" [[0 1 0.40] [1 2 0.40] [5 6 0.20]]
           "raft.remove-target" [[0 1 1.0]]}}

   {:name "install-snapshot-and-rejoin-storm"
    :weight 3
    :plan {"fault.swarm crash" keep-w
           "fault.swarm durable_crash" keep-w
           "fault.swarm disk" keep-w
           "fault.swarm sync_stall" keep-w
           "fault.swarm restart" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm membership" keep-w
           "raft.client-op" [[0 1 0.70] [5 6 0.20] [1 2 0.10]]
           "raft.remove-target" [[1 2 1.0]]
           "raft.rejoin-mode" [[1 2 1.0]]}}

   {:name "snapshot-compact-under-disk-fault"
    :weight 3
    :plan {"fault.swarm disk" keep-w
           "fault.swarm sync_stall" keep-w
           "fault.swarm partial_persistence" keep-w
           "fault.swarm crash" keep-w
           "fault.swarm durable_crash" keep-w
           "fault.swarm outage" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm membership" keep-w
           "raft.client-op" [[0 1 0.75] [5 6 0.15] [1 2 0.10]]
           "raft.remove-target" [[0 1 1.0]]
           "raft.rejoin-mode" [[1 2 1.0]]}}

   {:name "clog-degrade-clock-skew-transfer"
    :weight 3
    :plan {"fault.swarm clog" keep-w
           "fault.swarm degrade" keep-w
           "fault.swarm throttle" keep-w
           "fault.swarm clock_skew" keep-w
           "fault.swarm partition" keep-w
           "fault.swarm signals" keep-w
           "fault.swarm process_pause" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm transfer" keep-w
           "composer.swarm membership" keep-w
           "raft.client-op" [[0 1 0.35] [1 2 0.45] [4 5 0.20]]
           "raft.remove-target" [[1 2 1.0]]}}

   {:name "http-obs-membership-and-faults"
    :weight 3
    :plan {"fault.swarm clog" keep-w
           "fault.swarm partition" keep-w
           "fault.swarm crash" keep-w
           "fault.swarm durable_crash" keep-w
           "fault.swarm clock_skew" keep-w
           "fault.swarm signals" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm membership" keep-w
           "composer.swarm transfer" keep-w
           "composer.swarm http-obs" keep-w
           "composer.swarm leaders" keep-w
           "raft.client-op" [[0 1 0.45] [1 2 0.35] [5 6 0.20]]
           "raft.remove-target" [[0 1 1.0]]}}

   {:name "double-fault-outage-and-recovery"
    :weight 3
    :plan {"fault.swarm outage" keep-w
           "fault.swarm crash" keep-w
           "fault.swarm durable_crash" keep-w
           "fault.swarm stop" keep-w
           "fault.swarm restart" keep-w
           "fault.swarm clog" keep-w
           "fault.swarm clock_skew" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm membership" keep-w
           "composer.swarm transfer" keep-w
           "composer.swarm http-obs" keep-w
           "raft.client-op" [[0 1 0.50] [1 2 0.30] [5 6 0.20]]
           "raft.remove-target" [[1 2 1.0]]
           "raft.rejoin-mode" [[0 1 1.0]]}}

   {:name "rapid-transfer-and-self-removal"
    :weight 3
    :plan {"fault.swarm partition" keep-w
           "fault.swarm isolate" keep-w
           "fault.swarm clog" keep-w
           "fault.swarm clock_skew" keep-w
           "fault.swarm signals" keep-w
           "fault.swarm pause" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm transfer" keep-w
           "composer.swarm membership" keep-w
           "composer.swarm leaders" keep-w
           "composer.swarm http-obs" keep-w
           "raft.client-op" [[0 1 0.45] [1 2 0.35] [5 6 0.20]]
           "raft.remove-target" [[0 1 1.0]]
           "raft.rejoin-mode" [[1 2 1.0]]}}

   {:name "full-chaos-all-faults-and-http"
    :weight 4
    :plan {"fault.swarm disk" keep-w
           "fault.swarm sync_stall" keep-w
           "fault.swarm partial_persistence" keep-w
           "fault.swarm crash" keep-w
           "fault.swarm durable_crash" keep-w
           "fault.swarm clog" keep-w
           "fault.swarm partition" keep-w
           "fault.swarm clock_skew" keep-w
           "fault.swarm signals" keep-w
           "fault.swarm process_pause" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm membership" keep-w
           "composer.swarm transfer" keep-w
           "composer.swarm http-obs" keep-w
           "composer.swarm leaders" keep-w
           "raft.client-op" [[0 1 0.45] [1 2 0.25] [4 5 0.15] [5 6 0.15]]
           "raft.remove-target" [[0 1 1.0]]
           "raft.rejoin-mode" [[1 2 1.0]]}}

   {:name "negative-rid-and-stale-retry-storm"
    :weight 4
    :plan {"fault.swarm partition" keep-w
           "fault.swarm crash" keep-w
           "fault.swarm durable_crash" keep-w
           "fault.swarm disk" keep-w
           "fault.swarm sync_stall" keep-w
           "fault.swarm clog" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm membership" keep-w
           "composer.swarm transfer" keep-w
           "raft.client-op" [[2 3 0.25] [3 4 0.25] [4 5 0.25] [5 6 0.25]]
           "raft.client-id-mode" [[3 4 0.50] [0 1 0.50]]
           "raft.remove-target" [[1 2 1.0]]
           "raft.rejoin-mode" [[0 1 1.0]]}}

   {:name "anything"
    :weight 2
    :plan {}}])

;; Tree return policy: :hybrid (half frontier rarity + half Go-Explore archive),
;; :archive-heavy (1 frontier + rest archive), or :rarest-ever.
(def return-mode :archive-heavy)
(def fill-mode :fresh)
