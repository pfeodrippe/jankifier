(defproject io.github.pfeodrippe/raft "0.1.0-SNAPSHOT"
  :description "Raft consensus for jank programs, its code proved in Lean 4."
  :license {:name "MIT"
            :url  "https://opensource.org/license/mit"}
  :url "https://github.com/pfeodrippe/jankifier"
  :plugins [[org.jank-lang/lein-jank "2026.11-1"]]
  :middleware [leiningen.jank/middleware]
  :build-dependencies [[org.jank-lang.commons/jank-build "2026.10-1"]]
  :source-paths ["src" "../src"]
  :main raft-main
  :jank {:optimization-level 0
         :static? false}
  ;; The library needs nothing else. Its proofs and tests need jank2lean, the project next
  ;; to this one (and ../src, jankifier's, which jank2lean needs).
  :profiles {:dev {:source-paths ["proofs" "sim" "../jank2lean/src" "../jank2lean/test" "../src"]
                   :jank {:include-dirs ["../jank2lean"]}}
             ;; `lein run` and the REPL load compiled modules that they find in target/_cache,
             ;; and crash on the ones that `lein compile` makes. So it puts them elsewhere.
             :compile {:jank {:build-dir "target/_compiled"}}
             ;; The simulated world as a program of its own: target/raft-simulator
             :simulator {:main raft-simulator
                         :source-paths ["sim"]
                         :jank {:name "raft-simulator" :build-dir "target/_simulator" :optimization-level 2}}}
  :aliases {;; The node as a program of its own: target/raft
            "compile" ["with-profile" "+compile" "jank" "compile"]
            "compile-simulator" ["with-profile" "+simulator" "jank" "compile"]
            ;; jank's REPL and nREPL server, with proofs: what an editor's jack-in starts.
            "repl"  ["run" "-m" "jank2lean.repl" "--"]
            ;; lein prove FILE.jank '@check its.namespace'
            "prove" ["run" "-m" "jank2lean.main" "--"]})
