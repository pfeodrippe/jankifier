;; SPDX-License-Identifier: MIT
;; Hot-reloadable live configuration for db/workload (served via raft/workload/strategy.clj).
;; Edit this file at any time during the 6h DB run; reloaded automatically on every generation.
(ns strategy-live)

(def version "db-clj-strategy-v4")

(def keep-w [[0 1 1.0]])
(def drop-w [[7 8 1.0]])

(def regimes
  [{:name "cut-off-leader-and-clog"
    :weight 3
    :plan {"fault.swarm partition" keep-w
           "fault.swarm isolate" keep-w
           "fault.swarm clog" keep-w
           "fault.swarm clock_skew" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm http-kv" keep-w
           "composer.swarm watch" keep-w
           "db.client-kind" [[0 1 0.45] [1 2 0.25] [2 3 0.30]]
           "fault.swarm outage" drop-w
           "fault.swarm disk" drop-w}}

   {:name "restarts-crash-and-compaction"
    :weight 3
    :plan {"fault.swarm crash" keep-w
           "fault.swarm durable_crash" keep-w
           "fault.swarm restart" keep-w
           "fault.swarm outage" keep-w
           "fault.swarm signals" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm watch" keep-w
           "composer.swarm http-kv" keep-w
           "db.client-kind" [[0 1 0.65] [1 2 0.25] [2 3 0.10]]}}

   {:name "pauses-degrade-and-read-only-txns"
    :weight 3
    :plan {"fault.swarm pause" keep-w
           "fault.swarm process_pause" keep-w
           "fault.swarm degrade" keep-w
           "fault.swarm throttle" keep-w
           "fault.swarm interleave" keep-w
           "fault.swarm stop" keep-w
           "fault.swarm clock_skew" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm watch" keep-w
           "composer.swarm http-kv" keep-w
           "db.client-kind" [[2 3 0.60] [0 1 0.40]]
           "db.read-mode" [[3 4 0.55] [0 1 0.45]]
           "fault.swarm crash" drop-w
           "fault.swarm outage" drop-w}}

   {:name "disks-partial-persist-and-backup"
    :weight 3
    :plan {"fault.swarm disk" keep-w
           "fault.swarm sync_stall" keep-w
           "fault.swarm partial_persistence" keep-w
           "fault.swarm durable_crash" keep-w
           "fault.swarm crash" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm backup" keep-w
           "composer.swarm watch" keep-w
           "db.client-kind" [[0 1 0.70] [2 3 0.30]]}}

   {:name "double-crash-and-recovery"
    :weight 2
    :plan {"fault.swarm crash" keep-w
           "fault.swarm durable_crash" keep-w
           "fault.swarm outage" keep-w
           "fault.swarm clog" keep-w
           "fault.swarm restart" drop-w
           "fault.swarm partition" drop-w
           "composer.swarm clients" keep-w
           "composer.swarm http-kv" keep-w}}

   {:name "full-chaos-all-faults-and-backup"
    :weight 3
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
           "composer.swarm watch" keep-w
           "composer.swarm http-kv" keep-w
           "composer.swarm backup" keep-w}}

   {:name "sync-stall-asymmetric-and-skew"
    :weight 3
    :plan {"fault.swarm sync_stall" keep-w
           "fault.swarm partial_persistence" keep-w
           "fault.swarm isolate" keep-w
           "fault.swarm clog" keep-w
           "fault.swarm clock_skew" keep-w
           "fault.swarm disk" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm watch" keep-w
           "composer.swarm backup" keep-w
           "db.read-mode" [[3 4 0.50] [0 1 0.50]]}}

   {:name "follower-reads-signals-and-split-http"
    :weight 4
    :plan {"fault.swarm signals" keep-w
           "fault.swarm process_pause" keep-w
           "fault.swarm degrade" keep-w
           "fault.swarm isolate" keep-w
           "fault.swarm partition" keep-w
           "fault.swarm clog" keep-w
           "fault.swarm clock_skew" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm http-kv" keep-w
           "composer.swarm watch" keep-w
           "composer.swarm backup" keep-w
           "db.client-kind" [[0 1 0.35] [1 2 0.35] [2 3 0.30]]
           "db.read-mode" [[1 2 0.35] [2 3 0.35] [3 4 0.30]]}}

   {:name "anything"
    :weight 2
    :plan {}}])

(def return-mode :hybrid)
(def fill-mode :fresh)
