;; SPDX-License-Identifier: MIT
;; Hot-reloadable live configuration for db/workload (served via raft/workload/strategy.clj).
;; Edit this file at any time during the 6h DB run; reloaded automatically on every generation.
(ns strategy-live)

(def version "db-clj-strategy-v1")

(def keep-w [[0 1 1.0]])
(def drop-w [[7 8 1.0]])

(def regimes
  [{:name "cut-off-leader"
    :weight 2
    :plan {"fault.swarm partition" keep-w
           "fault.swarm isolate" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm http-kv" keep-w
           "fault.swarm outage" drop-w
           "fault.swarm disk" drop-w}}

   {:name "restarts-and-compaction"
    :weight 2
    :plan {"fault.swarm crash" keep-w
           "fault.swarm durable_crash" keep-w
           "fault.swarm restart" keep-w
           "fault.swarm outage" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm watch" keep-w
           "composer.swarm http-kv" keep-w}}

   {:name "pauses-and-leases"
    :weight 2
    :plan {"fault.swarm pause" keep-w
           "fault.swarm process_pause" keep-w
           "fault.swarm stop" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm watch" keep-w
           "fault.swarm crash" drop-w
           "fault.swarm outage" drop-w}}

   {:name "disks-and-merges"
    :weight 2
    :plan {"fault.swarm disk" keep-w
           "fault.swarm sync_stall" keep-w
           "fault.swarm durable_crash" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm backup" keep-w}}

   {:name "double-crash"
    :weight 1
    :plan {"fault.swarm crash" keep-w
           "fault.swarm durable_crash" keep-w
           "fault.swarm restart" drop-w
           "fault.swarm partition" drop-w
           "fault.swarm isolate" drop-w
           "composer.swarm clients" keep-w}}

   {:name "anything"
    :weight 2
    :plan {}}])

(def return-mode :hybrid)
