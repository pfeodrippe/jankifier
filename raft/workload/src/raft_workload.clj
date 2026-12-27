;; SPDX-License-Identifier: MIT
(ns raft-workload
  "jankifier Raft Determinismo workload in Clojure (`determinismo.workload` over
  `libdeterminismo`), running inside a warm long-lived JVM with live nREPL/CIDER (port 7888).

  Topology (4 nodes):
    raft-1, raft-2, raft-3   AOT-compiled jank Raft nodes (`raft.cli/run-node!`) with
                             trace-pc-guard SanCov coverage, TCP peer & client RPC (9701/9711),
                             HTTP observability (8080), WAL + snapshots on disk.
    client                   Warm Clojure JVM executing all scenario commands over 127.0.0.1:7889
                             and exposing live nREPL on port 7888 for interactive hot reload.

  What is checked on every timeline:
    1. Linearizable registers (exact Gibbons-Korach O(N^2) unique-value checker on host)
       including `:kv-put` retries, `:read-index` + `:kv-get`, `:client-id 0` dedup (Specular D-6),
       and negative `:request-id` rejection (Specular D-6).
    2. Election Safety (`a term has one leader`), leadership transfers (`R-D9A`), and
       removed-leader step-down (`R-D3`, `R-D4`, `R-D5`) during live single-server reconfiguration.
    3. State Machine Safety & Same Store across snapshot boundaries (via `/data/status`).
    4. HTTP `/healthz`, `/readyz`, `/metrics` availability & schema integrity.
    5. Recovery liveness once faults stop: every node rejoins, converges to the same commit index,
       and answers reads for every key written."
  (:require [clojure.edn :as edn]
            [clojure.string :as str]
            [determinismo.workload :as w]
            [raft-bin :as bin])
  (:import (java.net URI)
           (java.net.http HttpClient HttpClient$Version HttpRequest HttpResponse$BodyHandlers)
           (java.time Duration)
           (java.util.concurrent.atomic AtomicLong)))

(set! *warn-on-reflection* true)

;; Constants ----------------------------------------------------------------------------------

(def ^:const peer-port 9701)
(def ^:const client-port 9711)
(def ^:const http-port 8080)
(def ^:const nrepl-port 7888)
(def ^:const max-frame-bytes (* 64 1024))
(def ^:const status-path "/data/status")
(def ^:const node-count 3)
(def ^:const key-count 6)
(def ^:const value-max 998) ;; 999 reserved as poison sentinel for duplicate-retry dedup checks
(def ^:const keys-last-ns (* 10 1000000000))

(def node-kws [:raft-1 :raft-2 :raft-3])

;; Unique value & client counters (within warm JVM process across parallel drivers)
(defonce ^AtomicLong client-id-seq (AtomicLong. 0))
(defonce ^:private key-value-seqs (atom {}))
(defonce ^:private seen-leaders (atom {}))        ;; term -> node-id
(defonce ^:private seen-node-terms (atom {}))     ;; node-id -> max observed durable term
(defonce ^:private seen-leader-commits (atom {})) ;; [term node-id] -> max observed leader commit
(defonce ^:private timeline-start-ns (atom nil))

(defn- now-ns ^long []
  (System/nanoTime))

(defn- elapsed-ns ^long []
  (let [t0 (long (or @timeline-start-ns
                     (let [n (now-ns)]
                       (compare-and-set! timeline-start-ns nil n)
                       (or @timeline-start-ns n))))]
    (max 0 (- (now-ns) t0))))

(defn- keys-until-now ^long []
  (* (inc (quot (elapsed-ns) keys-last-ns)) key-count))

(defn- key-in-use ^long []
  (+ (- (keys-until-now) key-count) (long (w/random-below key-count))))

(defn- next-value-for-key
  "Claim a fresh unique value in `1..999` for `k`, or nil when exhausted."
  [^long k]
  (let [prev (swap! key-value-seqs update k (fnil inc 0))
        v (long (get prev k))]
    (when (<= v value-max) v)))

(defn- encode-put ^long [^long k ^long v]
  (+ (* (inc k) 1000) v))

;; Node addressing & RPC ----------------------------------------------------------------------

(defonce ^:private node-addresses
  (delay
    (into {}
          (map (fn [{:keys [name address]}] [(keyword name) address]))
          (:nodes (w/system)))))

(defn node-host ^String [^long idx]
  (let [kw (nth node-kws idx)]
    (or (get @node-addresses kw) (name kw))))

(defonce ^:private ^HttpClient http-client
  (delay
    (-> (HttpClient/newBuilder)
        (.version HttpClient$Version/HTTP_1_1)
        (.connectTimeout (Duration/ofMillis 1500))
        (.build))))

(defn- http-get [^long idx ^String path]
  (try
    (let [uri (URI/create (str "http://" (node-host idx) ":" http-port path))
          req (-> (HttpRequest/newBuilder uri)
                  (.timeout (Duration/ofMillis 2000))
                  (.GET)
                  (.build))
          resp (.send ^HttpClient @http-client req (HttpResponse$BodyHandlers/ofString))]
      {:status (.statusCode resp) :body (.body resp)})
    (catch InterruptedException e
      (.interrupt (Thread/currentThread))
      (throw e))
    (catch Throwable _ nil)))

(defn- call-node
  "Send one binary RPC map to node index `idx` (0..2). Asserts valid framing on every reply."
  [^long idx req]
  (let [full-req (merge {:op :status :key 0 :cmd 0 :client-id 0 :request-id 0 :peer 0 :target 0} req)
        res (bin/rpc-call-once (node-host idx) client-port full-req 2000 max-frame-bytes)]
    (case (:status res)
      :bad-frame (do (w/always false "a node's reply is a frame" {:node (inc idx) :size (:size res)})
                     {:status :unknown})
      :reply (do (w/always true "a node's reply is a frame" {:node (inc idx) :size (:size res)})
                 res)
      res)))

(defn- ask-node [^long idx req]
  (let [res (call-node idx req)]
    (when (= :reply (:status res)) (:value res))))

(defn- refused? [reply]
  (let [err (:error reply)]
    (or (= err :not-leader) (= err :overloaded) (= err :bad-request))))

(defn- next-node ^long [^long idx reply]
  (let [hint (long (or (:leader-hint reply) 0))]
    (if (and (<= 1 hint node-count) (not= (dec hint) idx))
      (dec hint)
      (mod (inc idx) node-count))))

;; Interactive REPL status helper -------------------------------------------------------------

(defn status! []
  (into {}
        (for [i (range node-count)]
          [(nth node-kws i) (ask-node i {:op :status})])))

;; Setup --------------------------------------------------------------------------------------

(defn setup-ready [_]
  (reset! key-value-seqs {})
  (reset! seen-leaders {})
  (reset! seen-node-terms {})
  (reset! seen-leader-commits {})
  (let [ok? (loop [tries 120]
              (let [statuses (mapv #(ask-node % {:op :status}) (range node-count))
                    all-up? (every? #(and (map? %) (:ok %)) statuses)
                    leader? (some #(and (= :leader (:role %))
                                        (pos? (long (or (:commit %) 0))))
                                  statuses)]
                (cond
                  (and all-up? leader?) true
                  (zero? tries) false
                  :else (do (w/sleep-ms 250) (recur (dec tries))))))]
    (when-not ok?
      (throw (ex-info "Raft cluster did not elect a leader during setup" (status!))))
    (reset! timeline-start-ns (now-ns))))

;; Register client operations -----------------------------------------------------------------

(defn- do-write! [client-atom ^long k]
  (when-let [v (next-value-for-key k)]
    (let [{:keys [id node]} @client-atom
          rid (long (:request (swap! client-atom update :request inc)))
          req {:op :kv-put :key k :cmd (encode-put k v) :client-id id :request-id rid}
          t0 (now-ns)]
      (w/record :registers {:kind "w" :key k :value v :t t0})
      (loop [attempt 0
             cur-node (long node)
             maybe-done? false]
        (if (= attempt 6)
          (do
            (swap! client-atom assoc :node cur-node)
            (if maybe-done?
              (w/sometimes true "a write's outcome is unknown" {:key k :value v})
              (w/record :registers {:kind "n" :key k :value v :t 0}))
            false)
          (let [res (call-node cur-node req)]
            (case (:status res)
              :reply
              (let [reply (:value res)]
                (if (:ok reply)
                  (do
                    (swap! client-atom assoc :node cur-node :last-ok-req {:key k :cid id :rid rid})
                    (w/record :registers {:kind "a" :key k :value v :t (now-ns)})
                    (w/sometimes true "a write was acknowledged" {:key k})
                    (when maybe-done?
                      (w/sometimes true "a retried write was acknowledged" {:key k}))
                    (when (zero? (long id))
                      (w/sometimes true "client-id 0 write succeeded" {:key k}))
                    true)
                  (let [maybe2 (or maybe-done? (not (refused? reply)))
                        nxt (next-node cur-node reply)]
                    (w/sleep-ms (+ 20 (long (w/random-below 180))))
                    (recur (inc attempt) nxt maybe2))))

              :unsent
              (do (w/sleep-ms (+ 20 (long (w/random-below 150))))
                  (recur (inc attempt) (next-node cur-node nil) maybe-done?))

              :unknown
              (do (w/sleep-ms (+ 20 (long (w/random-below 180))))
                  (recur (inc attempt) (next-node cur-node nil) true)))))))))

(defn- do-read! [client-atom ^long k]
  (let [t0 (now-ns)]
    (loop [attempt 0
           cur-node (long (:node @client-atom))]
      (when (< attempt 6)
        (let [idx-reply (ask-node cur-node {:op :read-index :key k})]
          (if (or (nil? idx-reply) (not (:ok idx-reply)))
            (do (w/sleep-ms (+ 20 (long (w/random-below 100))))
                (recur (inc attempt) (next-node cur-node idx-reply)))
            (let [ridx (long (or (:value idx-reply) 0))
                  prev-ridx (long (or (:last-read-index @client-atom) 0))
                  _ (w/always (>= ridx prev-ridx) "sequential read-index never regresses"
                              {:prev prev-ridx :ridx ridx :node (inc cur-node)})
                  got (ask-node cur-node {:op :kv-get :key k})]
              (if (and got (:ok got) (>= (long (or (:commit got) -1)) ridx))
                (let [val (long (or (:value got) 0))]
                  (swap! client-atom assoc :node cur-node :last-read-index (max prev-ridx ridx))
                  (w/record :registers {:kind "r" :key k :value val :start t0 :end (now-ns)})
                  (w/sometimes true "a linearizable read was answered" {:key k})
                  val)
                (do (swap! client-atom assoc :last-read-index (max prev-ridx ridx))
                    (w/sleep-ms (+ 20 (long (w/random-below 100))))
                    (recur (inc attempt) cur-node))))))))))

(defn- check-neg-request-id! [client-atom]
  ;; Specular D-6 regression guard: negative request-id with cid >= 0 MUST NEVER return :ok true.
  (let [node (long (:node @client-atom))
        cid (long (if (zero? (long (w/random-below 2))) 0 1))
        reply (ask-node node {:op :kv-put :key 0 :cmd (encode-put 0 1) :client-id cid :request-id -1})]
    (when reply
      (w/always (not (:ok reply)) "negative request-id is never acknowledged ok"
                {:client-id cid :reply reply})
      (when (= :bad-request (:error reply))
        (w/sometimes true "negative request-id rejected with bad-request" {:client-id cid})))))

(defn- check-dup-retry! [client-atom]
  ;; Idempotent duplicate-retry dedup probe (commands-safety & Specular R-D4):
  ;; Re-send an already-acknowledged (cid, rid) with poison value 999 (never registered as a valid
  ;; write). If Raft ever fails to deduplicate (including after snapshots/failovers or for cid=0),
  ;; 999 is applied and immediately fails linearizability (`value_never_written`)!
  (when-let [{:keys [key cid rid]} (:last-ok-req @client-atom)]
    (let [node (long (:node @client-atom))
          reply (ask-node node {:op :kv-put :key key :cmd (encode-put key 999)
                                :client-id cid :request-id rid})]
      (when reply
        (when (or (:ok reply) (= :old-request (:error reply)))
          (w/sometimes true "duplicate request-id deduplicated cleanly"
                       {:client-id cid :request-id rid :ok (:ok reply) :error (:error reply)}))
        ;; Immediately read back `key` linearly to catch any accidental poison apply right away
        (do-read! client-atom key)))))

;; Parallel driver: clients -------------------------------------------------------------------

(defn drive-clients [_]
  ;; Occasionally draw client-id 0 to actively stress Specular D-6 dedup path!
  (let [use-zero? (= :zero (w/decide "raft.client-id-mode" [:unique :unique :unique :zero]))
        cid (if use-zero? 0 (.incrementAndGet client-id-seq))
        client (atom {:id cid :request (if use-zero? (* 1000 (.incrementAndGet client-id-seq)) 0)
                      :node (long (w/random-below node-count))})]
    (dotimes [_ 20]
      (let [op (w/decide "raft.client-op" [:write :read :write :read :neg-rid :dup-retry])
            k (key-in-use)]
        (case op
          :write (do-write! client k)
          :read (do-read! client k)
          :neg-rid (check-neg-request-id! client)
          :dup-retry (check-dup-retry! client)))
      (w/sleep-ms (long (w/random-below 50))))))

;; Parallel driver: leadership transfer (R-D9A) -----------------------------------------------

(defn drive-transfer [_]
  (doseq [i (range node-count)]
    (when-let [st (ask-node i {:op :status})]
      (when (= :leader (:role st))
        (let [target (mod (+ i 1 (long (w/random-below (dec node-count)))) node-count)
              reply (ask-node i {:op :transfer-leadership :target (inc target)})]
          (when (and reply (:ok reply))
            (loop [tries 20]
              (when (pos? tries)
                (w/sleep-ms 50)
                (let [after (ask-node target {:op :status})]
                  (if (and after (= :leader (:role after)))
                    (w/sometimes true "leadership was transferred" {:from (inc i) :to (inc target)})
                    (recur (dec tries))))))))))))

;; Serial driver: live membership change + removed-leader step-down (R-D3, R-D4, R-D5) --------

(defn- find-leader []
  (some (fn [i]
          (when-let [st (ask-node i {:op :status})]
            (when (and (:ok st) (= :leader (:role st)))
              {:idx i :id (inc i) :status st})))
        (range node-count)))

(defn drive-membership [_]
  (when-let [{:keys [idx id status]} (find-leader)]
    (let [peers (vec (or (:peers status) [1 2 3]))]
      (cond
        ;; If currently 3 peers, remove either the leader itself (D-3!) or a follower
        (= 3 (count peers))
        (let [target-id (if (= :self (w/decide "raft.remove-target" [:self :follower]))
                          id
                          (first (remove #{id} peers)))
              reply (ask-node idx {:op :remove-peer :peer target-id})]
          (when (and reply (:ok reply))
            (w/sometimes true "remove-peer committed" {:leader id :removed target-id}))
          ;; On leader self-removal (D-3), the leader may step down immediately upon commit
          ;; (returning either :ok or :unknown-outcome), so always inspect post-commit status!
          (when (= target-id id)
            (w/sleep-ms 400)
            (when-let [after (ask-node idx {:op :status})]
              (when (and (:ok after) (not (some #{id} (:peers after))))
                (w/sometimes true "leader self-removal committed" {:leader id})
                (w/sometimes (= :follower (:role after))
                             "removed leader stepped down to follower"
                             {:leader id :role (:role after)})))))

        ;; If < 3 peers, re-add the missing peer (either via add-learner + promote-learner or add-peer)
        (< (count peers) 3)
        (when-let [missing (first (remove (set peers) [1 2 3]))]
          (let [mode (w/decide "raft.rejoin-mode" [:add-peer :promote-learner])]
            (when (= mode :promote-learner)
              (ask-node idx {:op :add-learner :peer missing})
              (w/sleep-ms 300)
              (let [pr (ask-node idx {:op :promote-learner :peer missing})]
                (when (and pr (:ok pr))
                  (w/sometimes true "learner promoted back to voter" {:peer missing}))))
            ;; Always ensure add-peer fallback if still missing
            (let [st2 (ask-node idx {:op :status})]
              (when (and st2 (not (some #{missing} (:peers st2))))
                (let [ar (ask-node idx {:op :add-peer :peer missing})]
                  (when (and ar (:ok ar))
                    (w/sometimes true "peer added back to cluster" {:peer missing})))))))))))

;; Anytime: Election Safety + HTTP observability ----------------------------------------------

(defn check-leaders [_]
  ;; Serialized per timeline so sequential status polls enforce strict durable monotonicity
  ;; mirroring Lean theorems (`node-safety`, `crash-safety`, `commit-safety`, `membership-safety`).
  (locking seen-node-terms
    (doseq [i (range node-count)]
      (when-let [st (ask-node i {:op :status})]
        (when (:ok st)
          (let [term (long (or (:term st) 0))
                commit (long (or (:commit st) 0))
                nid (inc i)
                role (:role st)
                peers (vec (or (:peers st) []))]
            (w/always (and (= (long (or (:id st) 0)) nid)
                           (contains? #{:follower :candidate :leader} role))
                      "node status reports valid identity and role"
                      {:node nid :reported-id (:id st) :role role})
            (w/always (and (pos? (count peers))
                           (= (count peers) (count (set peers))))
                      "peer configuration is non-empty and unique"
                      {:node nid :peers peers})
            (let [prev-term (long (get @seen-node-terms nid 0))]
              (w/always (>= term prev-term) "a node's durable term never decreases"
                        {:node nid :prev-term prev-term :term term})
              (swap! seen-node-terms assoc nid (max prev-term term)))
            (when (= :leader role)
              (when (> term 1)
                (w/sometimes true "leadership changed" {:term term :leader nid}))
              (let [prev (get (swap! seen-leaders (fn [m] (if (contains? m term) m (assoc m term nid)))) term)]
                (w/always (= prev nid) "a term has one leader"
                          {:term term :leader nid :other prev}))
              (let [lk [term nid]
                    prev-c (long (get @seen-leader-commits lk 0))]
                (w/always (>= commit prev-c) "a leader's commit index never regresses in-term"
                          {:term term :leader nid :prev-commit prev-c :commit commit})
                (swap! seen-leader-commits assoc lk (max prev-c commit))))))))))

(defn check-http-obs [_]
  (let [idx (long (w/random-below node-count))]
    (when-let [hz (http-get idx "/healthz")]
      (w/always (= 200 (:status hz)) "healthz returns 200" {:node (inc idx) :status (:status hz)})
      (w/sometimes true "http healthz answered" {:node (inc idx)}))
    (when-let [rz (http-get idx "/readyz")]
      (let [st (:status rz)
            body (str (:body rz))]
        (w/always (or (and (= 200 st) (str/includes? body "\"ready\":true"))
                      (and (= 503 st) (str/includes? body "\"ready\":false")))
                  "readyz status matches readiness payload"
                  {:node (inc idx) :status st :body body})
        (when (= 200 st)
          (w/sometimes true "http readyz answered 200" {:node (inc idx)}))))
    (when-let [m (http-get idx "/metrics")]
      (w/always (and (= 200 (:status m)) (str/includes? (str (:body m)) "raft_"))
                "metrics endpoint serves raft counters"
                {:node (inc idx) :status (:status m)}))
    (when-let [nf (http-get idx "/no-such-endpoint")]
      (w/always (= 404 (:status nf)) "unknown http path returns 404"
                {:node (inc idx) :status (:status nf)}))))

;; Eventually: recovery, convergence, log & store agreement -----------------------------------

(defn- parse-status-file [^String text]
  (try
    (let [m (edn/read-string text)]
      (when (and (map? m) (contains? m :commit) (contains? m :committed))
        {:commit (long (:commit m))
         :store (or (:kv m) {})
         :committed (into {} (map (fn [[i c]] [(long i) (long c)]) (:committed m)))}))
    (catch Throwable _ nil)))

(defn- ensure-all-three-peers! []
  (let [deadline (+ (now-ns) (* 30 1000000000))]
    (loop []
      (when (< (now-ns) deadline)
        (if-let [{:keys [idx status]} (find-leader)]
          (let [peers (set (or (:peers status) []))]
            (if (= peers #{1 2 3})
              true
              (do
                (doseq [missing (remove peers [1 2 3])]
                  (ask-node idx {:op :add-peer :peer missing}))
                (w/sleep-ms 300)
                (recur))))
          (do (w/sleep-ms 300) (recur)))))))

(defn- commits-converge! []
  (let [deadline (+ (now-ns) (* 60 1000000000))]
    (loop [last-said nil]
      (let [said (mapv #(ask-node % {:op :status}) (range node-count))
            commits (mapv #(when (and % (:ok %)) (long (or (:commit %) 0))) said)
            first-c (first commits)
            same? (and first-c (pos? first-c) (every? #(= % first-c) commits))]
        (cond
          same? {:ok true :said said}
          (>= (now-ns) deadline) {:ok false :said said}
          :else (do (w/sleep-ms 500) (recur said)))))))

(defn- check-logs-agree! []
  (w/sleep-ms 2000) ;; status file flushes every 40 loop turns
  (let [parsed (mapv (fn [i]
                       (let [out (w/node-exec (nth node-kws i) "cat" status-path)
                             st (when (zero? (long (:status out)))
                                  (parse-status-file (:stdout out)))]
                         (w/always (some? st) "a node's status says its commands" {:node (inc i)})
                         st))
                     (range node-count))]
    (when (every? some? parsed)
      (doseq [a (range node-count)
              b (range (inc a) node-count)]
        (let [sa (nth parsed a)
              sb (nth parsed b)
              ca (:committed sa)
              cb (:committed sb)
              diff-idx (some (fn [[idx cmd]]
                               (when-let [other (get cb idx)]
                                 (when (not= cmd other) idx)))
                             ca)]
          (w/always (nil? diff-idx) "no two nodes committed different commands"
                    {:nodes [(inc a) (inc b)] :index diff-idx})
          (when (= (:commit sa) (:commit sb))
            (w/always (= (:store sa) (:store sb))
                      "nodes that committed equally far have the same store"
                      {:nodes [(inc a) (inc b)] :commit (:commit sa)
                       :sizes [(count (:store sa)) (count (:store sb))]})
            (when (not= (count ca) (count cb))
              (w/sometimes true "two nodes with the same store keep different parts of the log"
                           {:nodes [(inc a) (inc b)]}))))))))

(defn eventually-recovers [_]
  (ensure-all-three-peers!)
  (let [client (atom {:id (.incrementAndGet client-id-seq) :request 0 :node 0})
        t0 (now-ns)
        deadline (+ t0 (* 60 1000000000))
        wrote? (loop []
                 (cond
                   (do-write! client (key-in-use)) true
                   (>= (now-ns) deadline) false
                   :else (do (w/sleep-ms 500) (recur))))]
    (w/always wrote? "once faults stop, a write is acknowledged"
              {:waited-ms (quot (- (now-ns) t0) 1000000)})
    (when wrote?
      (ensure-all-three-peers!)
      (let [{:keys [ok said]} (commits-converge!)]
        (w/always ok "once faults stop, every node reaches the same index" {:nodes said})
        (doseq [k (range (min 60 (keys-until-now)))]
          (w/always (some? (do-read! client k)) "once faults stop, a read is answered" {:key k}))
        (when ok
          (check-logs-agree!))))))

;; Host Check: Exact Gibbons-Korach unique-value linearizability checker ----------------------

(def ^:const never Long/MAX_VALUE)

(defn- check-linearizability [recs]
  (let [writes (volatile! {}) ;; [k v] -> {:key k :value v :start t :end never}
        reads (volatile! [])]
    (doseq [r recs]
      (let [k (long (:key r))
            v (long (:value r))]
        (case (:kind r)
          "w" (vswap! writes assoc [k v] {:key k :value v :write? true :start (long (:t r)) :end never})
          "a" (when (contains? @writes [k v])
                (vswap! writes assoc-in [[k v] :end] (long (:t r))))
          "n" (vswap! writes dissoc [k v])
          "r" (vswap! reads conj {:key k :value v :write? false :start (long (:start r)) :end (long (:end r))})
          nil)))
    (let [clusters (volatile! {})]
      ;; Seed every key's initial value 0 and every write cluster
      (doseq [op (concat (vals @writes) @reads)]
        (let [k (:key op)]
          (when-not (contains? @clusters [k 0])
            (vswap! clusters assoc [k 0] {:key k :value 0 :write-start 0 :start-last 0 :end-first 0 :reads 0}))
          (when (:write? op)
            (vswap! clusters assoc [k (:value op)]
                    {:key k :value (:value op)
                     :write-start (:start op) :start-last (:start op) :end-first (:end op) :reads 0}))))
      ;; Fold reads into their clusters and check value_never_written + read_before_write
      (or
       (some (fn [{:keys [key value start end]}]
               (if-let [c (get @clusters [key value])]
                 (let [c2 (-> c
                              (update :start-last max start)
                              (update :end-first min end)
                              (update :reads inc))]
                   (vswap! clusters assoc [key value] c2)
                   (when (< (long end) (long (:write-start c2)))
                     {:key key :what "read_before_write" :first c2}))
                 {:key key :what "value_never_written"
                  :first {:key key :value value :start-last start :end-first end :reads 1}}))
             @reads)
       ;; Group active clusters by key and check pairwise interval conflict
       (let [by-key (group-by :key (remove #(and (= never (:end-first %)) (zero? (long (:reads %))))
                                           (vals @clusters)))]
         (some (fn [[k cs]]
                 (let [v (vec cs)
                       n (count v)]
                   (some (fn [i]
                           (let [a (nth v i)
                                 af (< (long (:end-first a)) (long (:start-last a)))
                                 al (min (long (:end-first a)) (long (:start-last a)))
                                 ah (max (long (:end-first a)) (long (:start-last a)))]
                             (some (fn [j]
                                     (let [b (nth v j)
                                           bf (< (long (:end-first b)) (long (:start-last b)))
                                           bl (min (long (:end-first b)) (long (:start-last b)))
                                           bh (max (long (:end-first b)) (long (:start-last b)))
                                           conflict? (cond
                                                       (and af bf) (and (< al bh) (< bl ah))
                                                       af (and (< al bl) (< bh ah))
                                                       bf (and (< bl al) (< ah bh))
                                                       :else false)]
                                       (when conflict?
                                         {:key k :what "two_values_at_once" :first a :second b})))
                                   (range (inc i) n))))
                         (range n))))
               by-key))))))

(defn host-check-registers [{:keys [history]}]
  (let [recs (w/records history)
        problem (check-linearizability recs)]
    (w/always (nil? problem) "reads and writes are linearizable"
              (merge {:operations (count recs)} (or problem {})))))

;; System Definition --------------------------------------------------------------------------

(def ^:private raft-faults
  {:restart true
   :crash true
   :stop true
   :clock-skew true
   :signals true
   :disk true
   ;; Raft promises what a disk says it fsynced.
   :disk-lost-writes false})

(def ^:private client-faults
  {:pause false :isolate false :partition false :sync-stall false
   :disk-lost-writes false :degrade false :runner-links false
   :throttle false :process-pause false :interleave false})

(defn- raft-node-spec [id]
  [(nth node-kws (dec id))
   {:build {:context "raft/workload" :dockerfile "Dockerfile.node"}
    :env [(str "RAFT_NODE_ID=" id)
          (str "RAFT_PEERS=1:raft-1:" peer-port ",2:raft-2:" peer-port ",3:raft-3:" peer-port)
          (str "RAFT_CLIENT_PORT=" client-port)
          (str "RAFT_HTTP_PORT=" http-port)
          "RAFT_DATA_DIR=/data/raft"
          (str "RAFT_STATUS_FILE=" status-path)
          "RAFT_TOKEN=a-cluster-token"
          "RAFT_RUN_TICKS=2000000000"]
    :knobs [{:name "snapshot"
             :choices [["RAFT_SNAPSHOT_THRESHOLD=8"]
                       ["RAFT_SNAPSHOT_THRESHOLD=32"]
                       ["RAFT_SNAPSHOT_THRESHOLD=128"]]}
            {:name "election"
             :choices [["RAFT_ELECTION_TIMEOUT_MS=200"]
                       ["RAFT_ELECTION_TIMEOUT_MS=450"]]}]
    :ready {:tcp client-port}
    :faults raft-faults}])

(def ^:private client-node-spec
  [:client {:build {:context "raft/workload" :dockerfile "Dockerfile.client"}
            :command ["sh" "-c" "/opt/workload/run prepare && exec /opt/workload/run nrepl 7888 0.0.0.0"]
            :ready {:tcp nrepl-port :timeout-s 180}
            :faults client-faults}])

(def program
  {:profiles [{:name "default"
               :nodes [(raft-node-spec 1)
                       (raft-node-spec 2)
                       (raft-node-spec 3)
                       client-node-spec]}]
   :node :client
   :program "/opt/workload/run"
   :scenarios [{:name "registers"
                :pacing {:active-ms-max 8000 :quiet-ms-max 5000}
                :ending-ms-max 180000
                :commands [(w/setup "ready" #'setup-ready)
                           (w/parallel-driver "clients" #'drive-clients)
                           (w/parallel-driver "transfer" #'drive-transfer)
                           (w/serial-driver "membership" #'drive-membership)
                           (w/anytime "leaders" #'check-leaders)
                           (w/anytime "http-obs" #'check-http-obs)
                           (w/eventually "recovers" #'eventually-recovers)]}]
   :checks {:registers #'host-check-registers}})

(defn -main [& arguments]
  (w/main program arguments))
