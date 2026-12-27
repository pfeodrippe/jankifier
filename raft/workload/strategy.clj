;; SPDX-License-Identifier: MIT
(ns strategy
  "Hot-reloadable Clojure Strategy Protocol v1 host for Determinismo (`--strategy tcp://127.0.0.1:9100`).
  Combines:
    1. Weighted fault + workload regime plans (steered via `strategy_live.clj` or live nREPL),
    2. Go-Explore frontier rarity + archive return selection,
    3. Live metrics JSON snapshot written to `stats-file` so 15-minute check-ins can inspect
       branches, generations, novel behaviors, failures, and regime distribution without interruption.

  Hot reload:
    - Edit `strategy_live.clj`: automatically reloaded whenever its mtime changes!
    - Or connect via nREPL (`port 1667`) and redefine any var in `strategy` or `strategy-live`."
  (:require [clojure.edn :as edn]
            [clojure.java.io :as io]
            [clojure.string :as str])
  (:import (java.io BufferedReader BufferedWriter File InputStreamReader OutputStreamWriter)
           (java.net InetAddress ServerSocket Socket)))

(set! *warn-on-reflection* true)

;; Minimal self-contained JSON codec (zero external deps beyond Clojure stdlib) -----------------

(defn- escape-json ^String [^String s]
  (let [sb (StringBuilder. (+ 16 (.length s)))]
    (.append sb \")
    (dotimes [i (.length s)]
      (let [c (.charAt s i)]
        (case c
          \" (.append sb "\\\"")
          \\ (.append sb "\\\\")
          \newline (.append sb "\\n")
          \return (.append sb "\\r")
          \tab (.append sb "\\t")
          (if (< (int c) 32)
            (.append sb (format "\\u%04x" (int c)))
            (.append sb c)))))
    (.append sb \")
    (.toString sb)))

(defn write-json ^String [v]
  (cond
    (nil? v) "null"
    (true? v) "true"
    (false? v) "false"
    (number? v) (str v)
    (keyword? v) (escape-json (name v))
    (string? v) (escape-json v)
    (map? v) (str "{"
                  (str/join "," (map (fn [[k val]]
                                       (str (escape-json (if (keyword? k) (name k) (str k)))
                                            ":" (write-json val)))
                                     v))
                  "}")
    (sequential? v) (str "[" (str/join "," (map write-json v)) "]")
    :else (escape-json (str v))))

(defn- json-reader [^String s]
  (let [len (.length s)
        idx (volatile! 0)
        skip-ws (fn []
                  (while (and (< ^long @idx len)
                              (let [c (.charAt s (int @idx))]
                                (or (= c \space) (= c \tab) (= c \newline) (= c \return))))
                    (vswap! idx inc)))
        read-str (fn []
                   (vswap! idx inc) ;; skip opening "
                   (let [sb (StringBuilder.)]
                     (loop []
                       (let [c (.charAt s (int @idx))]
                         (vswap! idx inc)
                         (cond
                           (= c \") (.toString sb)
                           (= c \\)
                           (let [e (.charAt s (int @idx))]
                             (vswap! idx inc)
                             (case e
                               \" (.append sb \")
                               \\ (.append sb \\)
                               \/ (.append sb \/)
                               \b (.append sb \backspace)
                               \f (.append sb \formfeed)
                               \n (.append sb \newline)
                               \r (.append sb \return)
                               \t (.append sb \tab)
                               \u (let [hex (.substring s (int @idx) (int (+ ^long @idx 4)))]
                                    (vswap! idx + 4)
                                    (.append sb (char (Integer/parseInt hex 16))))
                               (.append sb e))
                             (recur))
                           :else (do (.append sb c) (recur)))))))
        read-val (fn read-val []
                   (skip-ws)
                   (let [c (.charAt s (int @idx))]
                     (case c
                       \" (read-str)
                       \{ (do (vswap! idx inc)
                              (skip-ws)
                              (if (= (.charAt s (int @idx)) \})
                                (do (vswap! idx inc) {})
                                (loop [m (transient {})]
                                  (skip-ws)
                                  (let [k (keyword (read-str))]
                                    (skip-ws)
                                    (vswap! idx inc) ;; :
                                    (let [v (read-val)]
                                      (skip-ws)
                                      (let [sep (.charAt s (int @idx))]
                                        (vswap! idx inc)
                                        (if (= sep \,)
                                          (recur (assoc! m k v))
                                          (persistent! (assoc! m k v)))))))))
                       \[ (do (vswap! idx inc)
                              (skip-ws)
                              (if (= (.charAt s (int @idx)) \])
                                (do (vswap! idx inc) [])
                                (loop [v (transient [])]
                                  (let [item (read-val)]
                                    (skip-ws)
                                    (let [sep (.charAt s (int @idx))]
                                      (vswap! idx inc)
                                      (if (= sep \,)
                                        (recur (conj! v item))
                                        (persistent! (conj! v item))))))))
                       \t (do (vswap! idx + 4) true)
                       \f (do (vswap! idx + 5) false)
                       \n (do (vswap! idx + 4) nil)
                       (let [start ^long @idx]
                         (while (and (< ^long @idx len)
                                     (let [ch (.charAt s (int @idx))]
                                       (or (Character/isDigit ch) (= ch \-) (= ch \+) (= ch \.) (= ch \e) (= ch \E))))
                           (vswap! idx inc))
                         (let [tok (.substring s (int start) (int @idx))]
                           (if (or (.contains tok ".") (.contains tok "e") (.contains tok "E"))
                             (Double/parseDouble tok)
                             (Long/parseLong tok)))))))]
    (read-val)))

;; Hot-reloadable live strategy state ----------------------------------------------------------

(defonce live-file (atom nil))
(defonce live-mtime (atom 0))
(defonce stats-file (atom nil))
(defonce state
  (atom {:started-ms (System/currentTimeMillis)
         :reloads 0
         :version "init"
         :branches-started 0
         :branches-ended 0
         :generations 0
         :novel-total 0
         :regime-counts {}
         :failures []
         :recent-behaviors []}))

(defn maybe-reload-live! []
  (when-let [^String path @live-file]
    (let [f (File. path)]
      (when (.exists f)
        (let [mt (.lastModified f)]
          (when (> mt ^long @live-mtime)
            (try
              (load-file path)
              (reset! live-mtime mt)
              (let [ver (or (some-> (resolve 'strategy-live/version) deref) "unknown")]
                (swap! state #(-> % (update :reloads inc) (assoc :version ver)))
                (binding [*out* *err*]
                  (println "[strategy] hot-reloaded" path "version=" ver)))
              (catch Throwable t
                (binding [*out* *err*]
                  (println "[strategy] reload error:" (.getMessage t)))))))))))

(defn- expanded-regimes []
  (let [rs (or (some-> (resolve 'strategy-live/regimes) deref) [{:name "anything" :weight 1 :plan {}}])]
    (vec (mapcat (fn [r] (repeat (max 1 (long (or (:weight r) 1))) r)) rs))))

(defn- pick-regime [^long branch-idx]
  (let [rs (expanded-regimes)]
    (nth rs (mod (Math/abs branch-idx) (count rs)))))

(def ^:const ms-ns 1000000)

(defn- room-end [{:keys [start_ns end_ns]}]
  (+ (long start_ns) (quot (* 4 (- (long end_ns) (long start_ns))) 5)))

(defn- clamp-moment [{:keys [start_ns end_ns]} at]
  (-> (long at) (max (+ (long start_ns) ms-ns)) (min (- (long end_ns) ms-ns))))

(defn noise-behavior?
  "Ignore client-JVM library/nREPL/CIDER/JDK line-coverage noise (e.g. `inspect.*$evalNNNN`,
  `util.nrepl$*`, `orchard.*`) while keeping ALL target-node SanCov edges (`coverage edge ...`),
  workload lines (`raft_workload`, `db_workload`, `raft_bin`, `determinismo.`), faults, logs,
  and assertions so Go-Explore return slots focus on real system behavior."
  [^String label]
  (boolean
    (and (string? label)
         (str/starts-with? label "coverage line ")
         (not (or (str/starts-with? label "coverage line raft_workload")
                  (str/starts-with? label "coverage line db_workload")
                  (str/starts-with? label "coverage line raft_bin")
                  (str/starts-with? label "coverage line determinismo."))))))

(defn- new-behaviors [c]
  (filter #(and (pos? (long (or (:new_in_generation %) 0)))
                (not (noise-behavior? (:label %))))
          (:behaviors c)))

(defn- rarity-frontier [generation candidates cnt]
  (->> candidates
       (keep (fn [c]
               (let [fresh (new-behaviors c)
                     re (room-end c)
                     roomy (filter #(<= (long (:vtime_ns %)) re) fresh)]
                 (when (seq roomy)
                   (let [best (apply min-key #(long (:new_in_generation %)) roomy)]
                     {:score (reduce + 0.0 (map #(/ 1.0 (double (:new_in_generation %))) fresh))
                      :branch (:branch c)
                      :vtime_ns (clamp-moment c (+ (long (:vtime_ns best)) 1000))
                      :reason (str "rarity-frontier: " (:label best) " (gen " generation ")")}))) ))
       (sort-by (comp - :score))
       (take cnt)
       (mapv #(dissoc % :score))))

(defn- archive-returns [archive cnt]
  (->> archive
       (remove #(noise-behavior? (:label %)))
       (take cnt)
       (mapv (fn [cell]
               {:branch (:branch cell)
                :vtime_ns (:vtime_ns cell)
                :reason (str "archive: " (:label cell) " (seen=" (:timelines cell) " ret=" (:returns cell) ")")}))))

(defn- rarest-ever [candidates cnt]
  (->> candidates
       (mapcat (fn [c]
                 (let [re (room-end c)]
                   (for [b (:behaviors c)
                         :when (and (<= (long (:vtime_ns b)) re)
                                    (not (noise-behavior? (:label b))))]
                     [c b]))))
       (sort-by (fn [[_ b]] [(long (or (:timelines_before b) 999999)) (- (long (:vtime_ns b)))]))
       (map (fn [[c b]]
              {:branch (:branch c)
               :vtime_ns (clamp-moment c (+ (long (:vtime_ns b)) 1000))
               :reason (str "rarest-ever: " (:label b) " (before=" (:timelines_before b) ")")}))
       (reduce (fn [acc r] (if (some #(= (:branch %) (:branch r)) acc) acc (conj acc r))) [])
       (take cnt)
       vec))

(defn- choose-returns [{:keys [generation candidates count archive]}]
  (maybe-reload-live!)
  (let [cnt (long (or count 0))
        mode (or (some-> (resolve 'strategy-live/return-mode) deref) :hybrid)
        fill (some-> (resolve 'strategy-live/fill-mode) deref)
        novel-sum (reduce + 0 (map #(long (or (:novel %) 0)) candidates))
        top-labels (->> candidates (mapcat new-behaviors) (map :label) distinct (take 8) vec)]
    (swap! state #(-> %
                      (update :generations inc)
                      (update :novel-total + novel-sum)
                      (assoc :recent-behaviors top-labels)))
    (let [chosen (case mode
                   :rarest-ever (rarest-ever candidates cnt)
                   :archive-heavy (let [f (if (seq archive) (rarity-frontier generation candidates (min 1 cnt))
                                              (rarity-frontier generation candidates cnt))]
                                    (vec (concat f (archive-returns archive (- cnt (clojure.core/count f))))))
                   ;; :hybrid default
                   (let [f (if (seq archive)
                             (rarity-frontier generation candidates (quot (inc cnt) 2))
                             (rarity-frontier generation candidates cnt))]
                     (vec (concat f (archive-returns archive (- cnt (clojure.core/count f)))))))]
      (cond-> {}
        (seq chosen) (assoc :returns chosen)
        fill (assoc :fill (name fill))))))

(defn- write-stats! []
  (when-let [^String sf @stats-file]
    (try
      (let [s @state
            now (System/currentTimeMillis)
            payload (assoc s :updated-ms now :elapsed-s (quot (- now ^long (:started-ms s)) 1000))
            tmp (File. (str sf ".tmp"))]
        (spit tmp (write-json payload))
        (.renameTo tmp (File. sf)))
      (catch Throwable _ nil))))

(defn- handle-client! [^Socket sock]
  (try
    (with-open [in (BufferedReader. (InputStreamReader. (.getInputStream sock) "UTF-8"))
                out (BufferedWriter. (OutputStreamWriter. (.getOutputStream sock) "UTF-8"))]
      (let [branch-atom (atom 0)]
        (loop []
          (when-let [line (.readLine in)]
            (let [req (try (json-reader line) (catch Throwable _ {}))
                  method (:method req)
                  reply
                  (case method
                    "hello"
                    (do (maybe-reload-live!)
                        {:name (or (some-> (resolve 'strategy-live/version) deref) "clj-strategy")
                         :decides true
                         :wants ["plans" "behaviors" "assertions"]})

                    "branch"
                    (do (maybe-reload-live!)
                        (let [idx (long (or (:index req) (swap! branch-atom inc)))
                              reg (pick-regime idx)]
                          (reset! branch-atom idx)
                          (swap! state #(-> %
                                            (update :branches-started inc)
                                            (update-in [:regime-counts (:name reg)] (fnil inc 0))))
                          {}))

                    "events"
                    (let [reg (pick-regime @branch-atom)]
                      {:plan (:plan reg)})

                    "returns"
                    (let [r (choose-returns req)]
                      (write-stats!)
                      r)

                    "branch_end"
                    (do (let [failing (vec (or (:failing req) []))]
                          (swap! state (fn [s]
                                         (cond-> (update s :branches-ended inc)
                                           (seq failing)
                                           (update :failures conj {:branch (:index req) :failing failing})))))
                        (write-stats!)
                        {})

                    {})]
              (.write out (write-json reply))
              (.write out "\n")
              (.flush out)
              (recur))))))
    (catch Throwable _ nil)
    (finally
      (try (.close sock) (catch Throwable _ nil)))))

(defn -main [& args]
  (let [opts (apply hash-map args)
        port (Long/parseLong (get opts "--port" "9100"))
        live (get opts "--live" "raft/workload/strategy_live.clj")
        stats (get opts "--stats" "/tmp/det-strategy-stats.json")]
    (reset! live-file live)
    (reset! stats-file stats)
    (maybe-reload-live!)
    (write-stats!)
    (let [ss (ServerSocket. (int port) 64 (InetAddress/getLoopbackAddress))]
      (binding [*out* *err*]
        (println "[strategy] listening on" (str "tcp://127.0.0.1:" port)
                 "live=" live "stats=" stats))
      (loop []
        (let [sock (.accept ss)]
          (doto (Thread. ^Runnable #(handle-client! sock) "det-strategy-conn")
            (.setDaemon true)
            (.start)))
        (recur)))))
