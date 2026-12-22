(defproject lean-kernel "0.1.0-SNAPSHOT"
  :description "Kernel-checked Lean 4 proofs about ordinary jank functions, a verified Raft, and their proofs."
  :license {:name "MIT"
            :url  "https://opensource.org/license/mit"}
  :plugins [[org.jank-lang/lein-jank "2026.11-1"]]
  :middleware [leiningen.jank/middleware]
  :build-dependencies [[org.jank-lang.commons/jank-build "2026.10-1"]]
  :main lean-kernel.examples
  ;; jank's REPL, with proofs (src/jank2lean/repl.jank).
  :aliases {"repl" ["run" "-m" "jank2lean.repl" "--"]}
  :source-paths ["src" "../src"]
  :jank {:optimization-level 0
         :static? false})
