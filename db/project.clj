(defproject io.github.pfeodrippe/db "0.1.0-SNAPSHOT"
  :description "A small replicated database for jank programs, its code proved in Lean 4."
  :license {:name "MIT"
            :url  "https://opensource.org/license/mit"}
  :url "https://github.com/pfeodrippe/jankifier"
  :plugins [[org.jank-lang/lein-jank "2026.11-1"]]
  :middleware [leiningen.jank/middleware]
  :build-dependencies [[org.jank-lang.commons/jank-build "2026.10-1"]]
  ;; raft, the project next to this one, keeps the nodes the same.
  :source-paths ["src" "../raft/src"]
  :jank {:optimization-level 0
         :static? false}
  ;; The proofs and tests need jank2lean too (and ../src, jankifier's, which it needs), and
  ;; what is proved of raft.
  :profiles {:dev {:source-paths ["proofs" "../raft/proofs" "../jank2lean/src" "../src"]
                   :jank {:include-dirs ["../jank2lean"]}}}
  :aliases {;; jank's REPL and nREPL server, with proofs: what an editor's jack-in starts.
            "repl"  ["run" "-m" "jank2lean.repl" "--"]
            ;; lein prove FILE.jank '@check its.namespace'
            "prove" ["run" "-m" "jank2lean.main" "--"]})
