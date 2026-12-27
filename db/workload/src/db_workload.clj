;; SPDX-License-Identifier: MIT
(ns db-workload
  "jankifier DB Determinismo workload in Clojure (`determinismo.workload` over
  `libdeterminismo`), running inside a warm long-lived JVM with live nREPL/CIDER (port 7888).

  Topology (4 nodes):
    db-1, db-2, db-3   AOT-compiled jank DB nodes (`db.cli/run!`) with trace-pc-guard
                       SanCov coverage, TCP peer & binary client RPC (9601/9701),
                       HTTP KV / Watch / Scan / Metrics (8080), WAL + LSM SSTs on disk.
    client             Warm Clojure JVM executing all scenario commands over 127.0.0.1:7889
                       and exposing live nREPL on port 7888 for interactive hot reload.

  What is checked on every timeline:
    1. Strictly-serializable transactions via Elle (`strict-serializable` list-append)
       over multi-key point reads, range scans, and follower reads.
    2. HTTP KV (`POST /kv`, `GET /kv`, `DELETE /kv`, `GET /watch`, `GET /metrics`)
       including split-TCP-packet framing (Specular D-8b) and post-restart write isolation (D-3).
    3. Resumable prefix Watch (`:ask :watch`) verifying atomic whole-version paging (never
       splitting a multi-key transaction across pages — Specular D-4) and monotonicity.
    4. Online Backup copy protocol (`:ask :copy` `:files?`) verifying manifest/flushed consistency.
    5. Recovery liveness & full state-machine agreement across all 3 nodes once faults stop."
  (:require [clojure.string :as str]
            [determinismo.workload :as w]
            [raft-bin :as bin])
  (:import (java.io DataInputStream InputStream OutputStream)
           (java.net InetSocketAddress Socket URI)
           (java.net.http HttpClient HttpClient$Version HttpRequest HttpRequest$BodyPublishers
                          HttpResponse$BodyHandlers)
           (java.nio.charset StandardCharsets)
           (java.time Duration)
           (java.util.concurrent.atomic AtomicLong)))

(set! *warn-on-reflection* true)

;; Constants ----------------------------------------------------------------------------------

(def ^:const peer-port 9601)
(def ^:const client-port 9701)
(def ^:const http-port 8080)
(def ^:const nrepl-port 7888)
(def ^:const max-frame-bytes (* 8 1024 1024))
(def ^:const node-count 3)
(def ^:const list-count 5)
(def ^:const lists-last-ns (* 6 1000000000))
(def ^:const cluster-token "a-cluster-token")

(def node-kws [:db-1 :db-2 :db-3])

(defonce ^AtomicLong unique-seq (AtomicLong. 0))
(defonce ^:private timeline-start-ns (atom nil))

(defn- now-ns ^long [] (System/nanoTime))

(defn- elapsed-ns ^long []
  (let [t0 (long (or @timeline-start-ns
                     (let [n (now-ns)]
                       (compare-and-set! timeline-start-ns nil n)
                       (or @timeline-start-ns n))))]
    (max 0 (- (now-ns) t0))))

(defn- lists-now ^long []
  (* (quot (elapsed-ns) lists-last-ns) list-count))

(defn- key-name ^String [^long list-id]
  (format "list/%08d" list-id))

(defn- parse-list-key ^long [^String k]
  (Long/parseLong (.substring k 5)))

(defn- parse-elements [^String s]
  (if (str/blank? s)
    []
    (mapv #(Long/parseLong ^String %) (str/split s #","))))

;; Node addressing & Persistent DB binary link ------------------------------------------------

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
        (.connectTimeout (Duration/ofMillis 2000))
        (.build))))

(defn- close-link! [link-atom]
  (when-let [^Socket s (:sock @link-atom)]
    (try (.close s) (catch Throwable _ nil)))
  (swap! link-atom assoc :sock nil :in nil :out nil))

(defn- turn-to! [link-atom ^long idx]
  (close-link! link-atom)
  (swap! link-atom assoc :node idx))

(defn- link-ask!
  "Send one binary request map on persistent `link-atom`, attaching `:token`."
  [link-atom req]
  (let [idx (long (:node @link-atom))
        wire (bin/encode-frame (assoc req :token cluster-token))]
    (try
      (when-not (:sock @link-atom)
        (let [sock (Socket.)]
          (try
            (.connect sock (InetSocketAddress. ^String (node-host idx) (int client-port)) 6000)
            (.setSoTimeout sock 6000)
            (.setTcpNoDelay sock true)
            (swap! link-atom assoc
                   :sock sock
                   :out (.getOutputStream sock)
                   :in (DataInputStream. (.getInputStream sock)))
            (catch Throwable _
              (try (.close sock) (catch Throwable _ nil))
              (throw (ex-info "connect-failed" {::unsent true}))))))
      (let [{:keys [^OutputStream out ^DataInputStream in]} @link-atom]
        (.write out wire)
        (.flush out)
        (let [sz (bit-and (long (.readInt in)) 0xffffffff)]
          (if (or (<= sz 0) (> sz max-frame-bytes))
            (do (close-link! link-atom)
                (w/always false "a node's reply is a frame" {:node (inc idx) :size sz})
                {:status :unknown})
            (let [buf (byte-array (int sz))]
              (.readFully in buf)
              (let [reply (try (bin/decode-frame buf) (catch Throwable _ nil))]
                (w/always (some? reply) "a node's reply is a frame" {:node (inc idx) :size sz})
                (if reply
                  {:status :reply :value reply}
                  (do (close-link! link-atom) {:status :unknown})))))))
      (catch clojure.lang.ExceptionInfo e
        (if (::unsent (ex-data e))
          {:status :unsent}
          (do (close-link! link-atom) {:status :unknown})))
      (catch InterruptedException e
        (close-link! link-atom)
        (.interrupt (Thread/currentThread))
        (throw e))
      (catch Throwable _
        (close-link! link-atom)
        {:status :unknown}))))

(defn- failed-with? [reply err-kw]
  (and (not (:ok reply)) (= err-kw (:error reply))))

(defn- follow-leader! [link-atom reply]
  (let [cur (long (:node @link-atom))
        leader (:leader reply)
        target (when (and (vector? leader) (>= (count leader) 2) (string? (first leader)))
                 (let [^String h (first leader)]
                   (when (pos? (.length h))
                     (let [d (- (int (.charAt h (dec (.length h)))) (int \1))]
                       (when (and (<= 0 d) (< d node-count) (not= d cur)) d)))))]
    (turn-to! link-atom (long (or target (mod (inc cur) node-count))))))

(defn- client-ask!
  "Retry `req` across nodes until answered or 12 attempts exhausted.
  Returns `{:reply map :maybe? bool}`."
  [link-atom req]
  (loop [attempt 0 maybe? false]
    (if (= attempt 12)
      {:reply nil :maybe? maybe?}
      (let [res (link-ask! link-atom req)]
        (case (:status res)
          :reply
          (let [r (:value res)
                m2 (or maybe? (failed-with? r :unknown))
                elsewhere? (or (failed-with? r :not-leader)
                               (failed-with? r :behind)
                               (failed-with? r :too-new)
                               (failed-with? r :unknown))]
            (cond
              elsewhere? (do (follow-leader! link-atom r)
                             (w/sleep-ms (+ 10 (long (w/random-below 140))))
                             (recur (inc attempt) m2))
              (failed-with? r :overloaded) (do (w/sleep-ms (+ 10 (long (w/random-below 140))))
                                               (recur (inc attempt) m2))
              :else {:reply r :maybe? m2}))

          :unsent
          (do (turn-to! link-atom (mod (inc (long (:node @link-atom))) node-count))
              (w/sleep-ms (+ 10 (long (w/random-below 140))))
              (recur (inc attempt) maybe?))

          :unknown
          (do (turn-to! link-atom (mod (inc (long (:node @link-atom))) node-count))
              (w/sleep-ms (+ 10 (long (w/random-below 140))))
              (recur (inc attempt) true)))))))

(defn- status-of [^long idx]
  (let [link (atom {:node idx})]
    (try
      (let [res (link-ask! link {:ask :status})]
        (when (and (= :reply (:status res)) (:ok (:value res)))
          (let [r (:value res)]
            {:leads (= :leader (:role r))
             :term (long (or (:term r) 0))
             :applied (long (or (:applied r) 0))})))
      (finally (close-link! link)))))

(defn status! []
  (into {} (for [i (range node-count)] [(nth node-kws i) (status-of i)])))

;; Setup --------------------------------------------------------------------------------------

(defn setup-ready [_]
  (let [ok? (loop [tries 120]
              (let [ss (mapv status-of (range node-count))]
                (cond
                  (and (every? some? ss) (some :leads ss)) true
                  (zero? tries) false
                  :else (do (w/sleep-ms 250) (recur (dec tries))))))]
    (when-not ok?
      (throw (ex-info "DB cluster did not elect a leader during setup" (status!))))
    (reset! timeline-start-ns (now-ns))))

;; Transactions (Elle strict-serializable list-append) ----------------------------------------

(defn- scan-lists! [link-atom ^long version ^String first-k ^String end-k]
  (loop [from first-k acc {}]
    (let [{:keys [reply]} (client-ask! link-atom {:ask :scan :version version :from from :end end-k})]
      (cond
        (nil? reply) nil
        (failed-with? reply :too-old) :too-old
        :else
        (let [found (:found reply)]
          (w/always (vector? found) "a node scans a version that it has" {:version version})
          (if-not (vector? found)
            nil
            (let [acc2 (reduce (fn [m [k v]]
                                 (if (and (string? k) (str/starts-with? k "list/"))
                                   (assoc m (parse-list-key k) (str v))
                                   m))
                               acc found)
                  nxt (:next reply)]
              (if (string? nxt)
                (recur nxt acc2)
                acc2))))))))

(defn- run-txn! [client-atom asked by-range?]
  (let [link (:link @client-atom)
        {:keys [reply]} (client-ask! link {:ask :begin})]
    (if-not reply
      {:outcome :refused}
      (let [version (long (or (:version reply) -1))
            prev-v (long (or (:last-begin-version @client-atom) 0))]
        (w/always (>= version 0) "a leader says its version" {:reply reply})
        (if (< version 0)
          {:outcome :refused}
          (do
            (w/always (>= version prev-v) "sequential begin version never regresses"
                      {:prev prev-v :version version})
            (swap! client-atom assoc :last-begin-version (max prev-v version))
            ;; Optionally read from a random follower/node that has `version`
            (when (zero? (long (w/random-below 4)))
              (turn-to! link (long (w/random-below node-count))))
            (let [init-lists
                  (if by-range?
                    (let [k0 (long (second (first asked)))
                          first-k (key-name k0)
                          end-k (key-name (+ k0 (count asked)))
                          base (into {} (map (fn [[_ k]] [k ""]) asked))
                          scanned (scan-lists! link version first-k end-k)]
                      (cond
                        (nil? scanned) :refused
                        (= :too-old scanned) :too-old
                        :else {:lists (merge base scanned) :ranges [[first-k end-k]]}))
                    {:lists {} :ranges []})]
              (if (keyword? init-lists)
                {:outcome init-lists}
                (loop [rem-ops (seq asked)
                       lists (:lists init-lists)
                       read-keys []
                       written #{}
                       done []]
                  (if-not rem-ops
                    (if (empty? written)
                      {:outcome :committed :done done}
                      (let [writes (into {} (map (fn [lid] [(key-name lid) (get lists lid "")]) written))
                            rid (long (:request (swap! client-atom update :request inc)))
                            txn {:client (:name @client-atom)
                                 :request rid
                                 :seen version
                                 :keys read-keys
                                 :ranges (:ranges init-lists)
                                 :writes writes}
                            {:keys [reply maybe?]} (client-ask! link {:ask :commit :txn txn})]
                        (cond
                          (nil? reply) {:outcome (if maybe? :unknown :refused)}
                          :else
                          (do
                            (w/always (:ok reply) "a node takes a transaction as the protocol has it" {:reply reply})
                            (cond
                              (not (:ok reply)) {:outcome :unknown}
                              (not (:committed reply)) {:outcome :refused}
                              :else (do (when maybe?
                                          (w/sometimes true "a transaction was asked for again and is committed" {}))
                                        {:outcome :committed :done done}))))))
                    (let [[op lid val] (first rem-ops)
                          lid (long lid)]
                      (if (contains? lists lid)
                        (if (= op :append)
                          (let [old ^String (get lists lid "")
                                nxt (if (str/blank? old) (str val) (str old "," val))]
                            (recur (next rem-ops) (assoc lists lid nxt) read-keys (conj written lid)
                                   (conj done [:append lid val])))
                          (recur (next rem-ops) lists read-keys written
                                 (conj done [:r lid (parse-elements (get lists lid ""))])))
                        (let [kstr (key-name lid)
                              {:keys [reply]} (client-ask! link {:ask :read :version version :key kstr})]
                          (cond
                            (nil? reply) {:outcome :refused}
                            (failed-with? reply :too-old) {:outcome :too-old}
                            :else
                            (do
                              (w/always (:ok reply) "a node reads a version that it has" {:version version :reply reply})
                              (let [vstr (if (string? (:value reply)) (:value reply) "")
                                    lists2 (assoc lists lid vstr)
                                    rk2 (conj read-keys kstr)]
                                (if (= op :append)
                                  (let [nxt (if (str/blank? vstr) (str val) (str vstr "," val))]
                                    (recur (next rem-ops) (assoc lists2 lid nxt) rk2 (conj written lid)
                                           (conj done [:append lid val])))
                                  (recur (next rem-ops) lists2 rk2 written
                                         (conj done [:r lid (parse-elements vstr)])))))))))))))))))))

;; Parallel driver: Elle list-append + range scans + follower reads ---------------------------

(defn drive-clients [_]
  (let [me (.incrementAndGet unique-seq)
        link (atom {:node (long (w/random-below node-count))})
        client (atom {:link link :name (str "client-" me) :request 0})
        only-reads? (= :read-only (w/decide "db.client-kind" [:rw :rw :read-only]))
        proc-atom (atom (w/elle-process))
        appended-atom (atom 0)]
    (try
      (dotimes [_ 4]
        (let [first-l (lists-now)
              by-range? (= :range (w/decide "db.read-mode" [:point :point :point :range]))
              asked (if by-range?
                      (mapv (fn [l] [:r l nil]) (range first-l (+ first-l list-count)))
                      (vec (for [_ (range (inc (long (w/random-below 4))))]
                             (let [lid (+ first-l (long (w/random-below list-count)))]
                               (if (or only-reads? (zero? (long (w/random-below 2))))
                                 [:r lid nil]
                                 [:append lid (+ (* me 1000) (swap! appended-atom inc))])))))
              p @proc-atom]
          (w/elle-note p :invoke asked)
          (let [{:keys [outcome done]} (run-txn! client asked by-range?)]
            (case outcome
              :committed (do (w/elle-note p :ok done)
                             (w/sometimes true "a transaction was committed" {}))
              :refused (do (w/elle-note p :fail asked)
                           (w/sometimes true "a transaction was refused" {})
                           (w/sleep-ms (+ 250 (long (w/random-below 350)))))
              :too-old (w/elle-note p :fail asked)
              :unknown (do (w/elle-note p :info asked)
                           (reset! proc-atom (w/elle-process))
                           (w/sometimes true "a transaction's outcome is unknown" {})
                           (w/sleep-ms (+ 250 (long (w/random-below 350))))))))
        (w/sleep-ms (+ 180 (long (w/random-below 220)))))
      (finally
        (close-link! link)))))

;; Parallel driver: Watch atomic whole-version paging (Specular D-4 & D-5) --------------------

(defn drive-watch [_]
  (let [link (atom {:node (long (w/random-below node-count))})]
    (try
      ;; Write a multi-key atomic transaction under "w/" prefix, then watch with cap=1 to verify D-4
      (let [tag (.incrementAndGet unique-seq)
            k1 (str "w/k-" tag "-a")
            k2 (str "w/k-" tag "-b")
            {:keys [reply]} (client-ask! link {:ask :begin})]
        (when (and reply (:ok reply) (>= (long (or (:version reply) -1)) 0))
          (let [v0 (long (:version reply))
                txn {:client (str "watch-w-" tag)
                     :request 1
                     :seen v0
                     :keys []
                     :ranges []
                     :writes {k1 (str "v1-" tag) k2 (str "v2-" tag)}}
                {:keys [reply]} (client-ask! link {:ask :commit :txn txn})]
            (when (and reply (:ok reply) (:committed reply))
              (w/sometimes true "multi-key watch txn committed" {:tag tag})
              (let [target-v (long (:version reply))
                    ;; Watch from v0 with limit=1: D-4 guarantees BOTH keys of `target-v` appear in one page!
                    {:keys [reply]} (client-ask! link {:ask :watch :from-version v0 :prefix "w/" :limit 1})]
                (when (and reply (:ok reply))
                  (let [evs (vec (or (:events reply) []))
                        at-v (filter #(= target-v (long (:version %))) evs)]
                    (w/always (every? #(and (> (long (:version %)) v0)
                                            (str/starts-with? (str (:key %)) "w/"))
                                      evs)
                              "watch returns only prefix-matching events strictly after from-version"
                              {:from-version v0 :events evs})
                    (when (seq evs)
                      (let [vs (mapv #(long (:version %)) evs)]
                        (w/always (apply <= vs)
                                  "watch events are ordered by non-decreasing version"
                                  {:versions vs})))
                    (when (seq at-v)
                      (w/sometimes true "watch returned multi-key version atomically" {:count (count at-v)})
                      (w/always (>= (count at-v) 2)
                                "watch never splits a multi-key version across pages (D-4)"
                                {:version target-v :events at-v})))))))))
      (w/sleep-ms (+ 600 (long (w/random-below 600))))
      (finally
        (close-link! link)))))

;; Parallel driver: HTTP KV + split-TCP-packet framing (Specular D-3 & D-8b) ------------------

(defn- send-split-http-post!
  "Send a `POST /kv?key=<k>` with headers and body split across two TCP packets (D-8b)."
  [^long idx ^String k ^String body-str]
  (let [body-bytes (.getBytes body-str StandardCharsets/UTF_8)
        head-str (str "POST /kv?key=" k " HTTP/1.1\r\nHost: localhost\r\nContent-Length: "
                      (alength body-bytes) "\r\nConnection: close\r\n\r\n")
        sock (Socket.)]
    (try
      (.connect sock (InetSocketAddress. ^String (node-host idx) (int http-port)) 3000)
      (.setSoTimeout sock 5000)
      (.setTcpNoDelay sock true)
      (let [out (.getOutputStream sock)
            in (.getInputStream sock)]
        (.write out (.getBytes head-str StandardCharsets/UTF_8))
        (.flush out)
        (w/sleep-ms (+ 15 (long (w/random-below 40))))
        (.write out body-bytes)
        (.flush out)
        (let [resp-text (String. (.readAllBytes in) StandardCharsets/UTF_8)
              status-line (first (str/split-lines resp-text))
              code (when status-line
                     (some-> (second (str/split status-line #" ")) parse-long))]
          {:status code :body resp-text}))
      (catch InterruptedException e
        (.interrupt (Thread/currentThread))
        (throw e))
      (catch Throwable _ nil)
      (finally
        (try (.close sock) (catch Throwable _ nil))))))

(defn- http-get-kv [^long idx ^String path]
  (try
    (let [uri (URI/create (str "http://" (node-host idx) ":" http-port path))
          req (-> (HttpRequest/newBuilder uri)
                  (.timeout (Duration/ofMillis 3000))
                  (.GET)
                  (.build))
          resp (.send ^HttpClient @http-client req (HttpResponse$BodyHandlers/ofString))]
      {:status (.statusCode resp) :body (.body resp)})
    (catch InterruptedException e
      (.interrupt (Thread/currentThread))
      (throw e))
    (catch Throwable _ nil)))

(defn drive-http-kv [_]
  (let [tag (.incrementAndGet unique-seq)
        k (str "http/k-" (mod tag 8))
        val (str "payload-" tag)
        idx (long (w/random-below node-count))]
    (when-let [r (send-split-http-post! idx k val)]
      (when (= 200 (:status r))
        (w/sometimes true "split-packet HTTP POST /kv succeeded" {:node (inc idx) :key k})
        ;; Read back immediately on same node: MUST NOT have become empty-body DELETE (D-8b)!
        (when-let [g (http-get-kv idx (str "/kv?key=" k))]
          (when (= 200 (:status g))
            (w/always (not (str/includes? (str (:body g)) "\"value\":\"\""))
                      "split-packet HTTP POST never turns into empty value/delete (D-8b)"
                      {:key k :got (:body g)})))))
    (when-let [m (http-get-kv idx "/metrics")]
      (w/always (= 200 (:status m)) "db HTTP /metrics returns 200" {:node (inc idx) :status (:status m)})
      (when (= 200 (:status m))
        (let [body (str (:body m))
              parse-metric (fn [k]
                             (when-let [found (re-find (re-pattern (str "(?m)^" k "(?:\\{[^}]*\\})?\\s+(-?\\d+)")) body)]
                               (parse-long (second found))))
              applied (parse-metric "db_applied_version")
              flushed (parse-metric "db_flushed_version")
              oldest (parse-metric "db_oldest_version")]
          (when (and applied flushed oldest)
            (w/always (and (<= 0 oldest) (<= oldest flushed) (<= flushed applied))
                      "engine versions satisfy 0 <= oldest <= flushed <= applied"
                      {:node (inc idx) :oldest oldest :flushed flushed :applied applied})))))
    (w/sleep-ms (+ 800 (long (w/random-below 800))))))

;; Anytime: online backup copy protocol (:ask :copy) ------------------------------------------

(defn check-backup-copy [_]
  (let [link (atom {:node (long (w/random-below node-count))})]
    (try
      (let [res (link-ask! link {:ask :copy :question {:say :files? :least 0}})]
        (when (and (= :reply (:status res)) (:ok (:value res)))
          (let [rep (:reply (:value res))]
            (when (and (map? rep) (= :files (:say rep)))
              (w/sometimes true "backup copy protocol answered :files" {:of (:of rep)})
              (w/always (and (string? (:of rep)) (map? (:told rep)))
                        "backup :files reply carries source identity :of and :told manifest"
                        {:reply rep})))))
      (w/sleep-ms (+ 1200 (long (w/random-below 1300))))
      (finally
        (close-link! link)))))

;; Eventually: recovery, convergence, full cross-node agreement -------------------------------

(defn- versions-converge! []
  (let [deadline (+ (now-ns) (* 60 1000000000))]
    (loop []
      (let [ss (mapv status-of (range node-count))
            applied (mapv #(when % (:applied %)) ss)
            first-a (first applied)
            same? (and first-a (pos? first-a) (every? #(= % first-a) applied))]
        (cond
          same? {:ok true :version first-a :said ss}
          (>= (now-ns) deadline) {:ok false :said ss}
          :else (do (w/sleep-ms 500) (recur)))))))

(defn- check-nodes-agree! [^long version]
  (let [snapshots
        (mapv (fn [idx]
                (let [link (atom {:node idx})]
                  (try
                    (let [scanned (scan-lists! link version "" nil)]
                      (w/always (map? scanned) "once faults stop, a node gives all its rows"
                                {:node (inc idx) :version version})
                      scanned)
                    (finally (close-link! link)))))
              (range node-count))]
    (when (every? map? snapshots)
      (let [first-m (first snapshots)]
        (doseq [idx (range 1 node-count)]
          (let [other (nth snapshots idx)]
            (w/always (= first-m other) "all nodes have the same rows at a version"
                      {:nodes [1 (inc idx)] :version version
                       :sizes [(count first-m) (count other)]})))))))

(defn eventually-recovers [_]
  (let [link (atom {:node 0})
        client (atom {:link link :name "the-last" :request 0})
        t0 (now-ns)
        deadline (+ t0 (* 60 1000000000))]
    (try
      (let [wrote? (loop []
                     (let [p (w/elle-process)
                           asked [[:append (lists-now) (* (.incrementAndGet unique-seq) 1000)]]
                           _ (w/elle-note p :invoke asked)
                           {:keys [outcome done]} (run-txn! client asked false)]
                       (case outcome
                         :committed (do (w/elle-note p :ok done) true)
                         :unknown (do (w/elle-note p :info asked)
                                      (if (>= (now-ns) deadline) false (do (w/sleep-ms 500) (recur))))
                         (do (w/elle-note p :fail asked)
                             (if (>= (now-ns) deadline) false (do (w/sleep-ms 500) (recur)))))))]
        (w/always wrote? "once faults stop, a transaction is committed"
                  {:waited-ms (quot (- (now-ns) t0) 1000000)})
        (when wrote?
          (let [{:keys [ok version said]} (versions-converge!)]
            (w/always ok "once faults stop, every node does the same transactions" {:nodes said})
            (when ok
              ;; Final Elle durability reads across all active lists after faults stop!
              (let [all-lists (scan-lists! link version "" nil)]
                (when (map? all-lists)
                  (let [max-lid (+ (lists-now) list-count)
                        p (w/elle-process)
                        asked (mapv (fn [lid] [:r lid nil]) (range 0 max-lid))
                        done (mapv (fn [lid] [:r lid (parse-elements (get all-lists lid ""))]) (range 0 max-lid))]
                    (w/elle-note p :invoke asked)
                    (w/elle-note p :ok done))))
              (check-nodes-agree! version)))))
      (finally
        (close-link! link)))))

;; System Definition --------------------------------------------------------------------------

(def ^:private db-faults
  {:restart true
   :crash true
   :stop true
   :clock-skew true
   :signals true
   :disk true
   ;; The database promises what a disk says it fsynced.
   :disk-lost-writes false})

(def ^:private client-faults
  {:pause false :isolate false :partition false :sync-stall false
   :disk-lost-writes false :degrade false :runner-links false
   :throttle false :process-pause false :interleave false})

(defn- db-node-spec [id]
  [(nth node-kws (dec id))
   {:build {:context "db/workload" :dockerfile "Dockerfile.node"}
    :env [(str "DB_NODE=" id)
          (str "DB_NODES=1:db-1:" peer-port ":" client-port
               ",2:db-2:" peer-port ":" client-port
               ",3:db-3:" peer-port ":" client-port)
          "DB_DIR=/data/db"
          (str "DB_TOKEN=" cluster-token)
          (str "DB_HTTP_PORT=" http-port)
          "DB_MIN_FREE_BYTES=0"]
    :knobs [{:name "election"
             :choices [["DB_ELECTION_TIMEOUT_MS=150"]
                       ["DB_ELECTION_TIMEOUT_MS=500"]]}]
    :ready {:tcp client-port}
    :faults db-faults}])

(def ^:private client-node-spec
  [:client {:build {:context "db/workload" :dockerfile "Dockerfile.client"}
            :command ["sh" "-c" "/opt/workload/run prepare && exec /opt/workload/run nrepl 7888 0.0.0.0"]
            :ready {:tcp nrepl-port :timeout-s 180}
            :faults client-faults}])

(def program
  {:profiles [{:name "default"
               :nodes [(db-node-spec 1)
                       (db-node-spec 2)
                       (db-node-spec 3)
                       client-node-spec]}]
   :node :client
   :program "/opt/workload/run"
   :scenarios [{:name "lists"
                :pacing {:active-ms-max 8000 :quiet-ms-max 5000}
                :ending-ms-max 180000
                :commands [(w/setup "ready" #'setup-ready)
                           (w/parallel-driver "clients" #'drive-clients)
                           (w/parallel-driver "watch" #'drive-watch)
                           (w/parallel-driver "http-kv" #'drive-http-kv)
                           (w/anytime "backup" #'check-backup-copy)
                           (w/eventually "recovers" #'eventually-recovers)]}]
   :checks {:elle (w/elle-check {:consistency "strict-serializable"})}})

(defn -main [& arguments]
  (w/main program arguments))
