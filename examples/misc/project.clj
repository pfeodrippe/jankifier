(defproject misc-examples "0.1.0-SNAPSHOT"
  :description "Standalone jank examples using jankifier, db, and jank2lean from Clojars."
  :dependencies [[io.github.pfeodrippe/jankifier "2026.12.28-3f7eb1f"]
                 [io.github.pfeodrippe/db "2026.12.28-3f7eb1f"]]
  :plugins [[org.jank-lang/lein-jank "2026.11-1"]]
  :middleware [leiningen.jank/middleware]
  :source-paths ["src"]
  :main misc.core
  :jank {:optimization-level 0
         :static? false}
  :profiles {:dev {:dependencies [[io.github.pfeodrippe/jank2lean "2026.12.28-3f7eb1f"]]
                   :source-paths ["proofs"]}}
  :aliases {;; CIDER / Calva jack-in and terminal REPL with jank2lean loaded.
            "repl"  ["run" "-m" "jank2lean.repl" "--"]
            ;; Whole-suite manifest check: lein prove --manifest tools/manifest.txt (use `lein repl` for iteration)
            "prove" ["run" "-m" "jank2lean.main" "--"]})
