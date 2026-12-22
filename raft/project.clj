(defproject io.github.pfeodrippe/raft "0.1.0-SNAPSHOT"
  :description "Raft consensus for jank programs, its code proved in Lean 4."
  :license {:name "MIT"
            :url  "https://opensource.org/license/mit"}
  :url "https://github.com/pfeodrippe/jankifier"
  :plugins [[org.jank-lang/lein-jank "2026.11-1"]]
  :middleware [leiningen.jank/middleware]
  :build-dependencies [[org.jank-lang.commons/jank-build "2026.10-1"]]
  :source-paths ["src"]
  :main raft-main
  :jank {:optimization-level 0
         :static? false}
  ;; The library needs nothing else. Its proofs and tests need jank2lean, the project next
  ;; to this one (and ../src, jankifier's, which jank2lean needs).
  :profiles {:dev {:source-paths ["proofs" "../jank2lean/src" "../jank2lean/test" "../src"]
                   :jank {:include-dirs ["../jank2lean"]}}}
  :aliases {;; jank's REPL and nREPL server, with proofs: what an editor's jack-in starts.
            "repl"  ["run" "-m" "jank2lean.repl" "--"]
            ;; lein prove FILE.jank '@check its.namespace'
            "prove" ["run" "-m" "jank2lean.main" "--"]})
