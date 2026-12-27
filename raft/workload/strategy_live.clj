;; SPDX-License-Identifier: MIT
;; Hot-reloadable live configuration for raft/workload/strategy.clj.
;; Edit this file (or redefine vars via nREPL on port 1667) at any time during a 6h run;
;; the strategy reloads it automatically on every generation boundary (zero downtime).
(ns strategy-live)

(def version "raft-clj-strategy-v1")

;; `*.swarm <name>` draws 0..7 and keeps the item when < threshold.
(def keep-w [[0 1 1.0]])
(def drop-w [[7 8 1.0]])

;; Active regimes cycled across timelines. Each entry has :name, :weight (relative picks),
;; and :plan (map of named-decision -> [[lo hi prob] ...] ranges).
;; Both platform fault swarm decisions AND workload `w/decide` decisions can be steered here!
(def regimes
  [{:name "cut-off-leader"
    :weight 2
    :plan {"fault.swarm partition" keep-w
           "fault.swarm isolate" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm transfer" keep-w
           "fault.swarm outage" drop-w
           "fault.swarm disk" drop-w}}

   {:name "restarts-and-snapshots"
    :weight 2
    :plan {"fault.swarm crash" keep-w
           "fault.swarm durable_crash" keep-w
           "fault.swarm restart" keep-w
           "fault.swarm outage" keep-w
           "composer.swarm clients" keep-w}}

   {:name "membership-and-self-removal"
    :weight 2
    :plan {"fault.swarm partition" keep-w
           "fault.swarm pause" keep-w
           "fault.swarm crash" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm membership" keep-w
           "composer.swarm transfer" keep-w}}

   {:name "pauses-and-prevote"
    :weight 2
    :plan {"fault.swarm pause" keep-w
           "fault.swarm process_pause" keep-w
           "fault.swarm stop" keep-w
           "composer.swarm clients" keep-w
           "composer.swarm transfer" keep-w
           "fault.swarm crash" drop-w
           "fault.swarm outage" drop-w}}

   {:name "disk-and-sync-stalls"
    :weight 2
    :plan {"fault.swarm disk" keep-w
           "fault.swarm sync_stall" keep-w
           "fault.swarm durable_crash" keep-w
           "composer.swarm clients" keep-w}}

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

;; Tree return policy: :hybrid (half frontier rarity + half Go-Explore archive),
;; :archive-heavy (1 frontier + rest archive), or :rarest-ever.
(def return-mode :hybrid)
