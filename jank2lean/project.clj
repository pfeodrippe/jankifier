(defproject io.github.pfeodrippe/jank2lean "0.1.0-SNAPSHOT"
  :description "Prove theorems about jank functions with Lean 4, in the same process and from the same REPL."
  :license {:name "MIT"
            :url  "https://opensource.org/license/mit"}
  :url "https://github.com/pfeodrippe/jankifier"
  :plugins [[org.jank-lang/lein-jank "2026.11-1"]]
  :middleware [leiningen.jank/middleware]
  :build-dependencies [[org.jank-lang.commons/jank-build "2026.10-1"]]
  ;; ../src is jankifier's.
  :source-paths ["src" "../src"]
  :aliases {;; jank's REPL and nREPL server, with proofs: what an editor's jack-in starts.
            "repl"  ["run" "-m" "jank2lean.repl" "--"]
            ;; lein prove FILE.jank '@check its.namespace'
            "prove" ["run" "-m" "jank2lean.main" "--"]}
  :jank {:optimization-level 0
         :static? false}
  :profiles {:dev {:source-paths ["test"]}})
