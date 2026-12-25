;; clojure -Sdeps '{:deps {elle/elle {:mvn/version "0.2.8"} spootnik/unilog {:mvn/version "0.7.31"}}}' -M tools/check_history.clj OUT FILE...
;; Elle's judgement of what clients saw (proofs/db_history.jank): is it strictly serializable?
(ns check-history
  (:require [clojure.edn :as edn]
            [clojure.string :as str]
            [elle.list-append :as elle]
            [jepsen.history :as history]))

(defn events [file]
  (->> (str/split-lines (slurp file))
       (filter #(str/starts-with? % "{:"))
       (map edn/read-string)))

(let [[out & files] *command-line-args*
      ;; Of what happened in the same ms the beginnings come first: Elle then takes nothing
      ;; to be over before something else began that may not have been.
      all (->> (mapcat events files)
               (sort-by (juxt :time #(if (= :invoke (:type %)) 0 1)))
               (map-indexed (fn [i e] (assoc e :index i :time (* 1000000 (:time e))))))
      result (elle/check {:consistency-models [:strict-serializable] :directory out}
                         (history/history all))]
  (println (merge {:valid? (:valid? result) :anomalies (:anomaly-types result) :not (:not result)}
                  {:transactions (frequencies (map :type all))}))
  (when-not (true? (:valid? result))
    (println "what is wrong:" out))
  (shutdown-agents)
  (System/exit (if (true? (:valid? result)) 0 1)))
