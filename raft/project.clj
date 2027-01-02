(defproject io.github.pfeodrippe/raft "0.1.0-SNAPSHOT"
  :description "Raft consensus for jank programs, its code proved in Lean 4."
  :license {:name "MIT"
            :url  "https://opensource.org/license/mit"}
  :url "https://github.com/pfeodrippe/jankifier"
  :dependencies [[io.github.pfeodrippe/jankifier "0.1.0-SNAPSHOT"]]
  ;; Published to Clojars by .github/workflows/clojars.yml, with the deploy token in its secrets.
  :deploy-repositories [["clojars" {:url "https://repo.clojars.org"
                                    :username :env/clojars_username
                                    :password :env/clojars_password
                                    :sign-releases false}]]
  :plugins [[org.jank-lang/lein-jank "2026.11-1"]]
  :middleware [leiningen.jank/middleware]
  :source-paths ["src"]
  ;; Pure jank library: jar/install packages sources without running javac or jank compile.
  :prep-tasks []
  :jank {:optimization-level 0
         :static? false}
  ;; The library needs nothing else. Its proofs and tests need jank2lean, the project next
  ;; to this one (and ../src, jankifier's, which jank2lean needs).
  :profiles {:default [:leiningen/default :from-folders] ; not from jars: see db/project.clj
             :from-folders {:exclusions [io.github.pfeodrippe/jankifier]}
             :dev {:main raft-main
                   :source-paths ["proofs" "sim" "../jank2lean/src" "../jank2lean/test" "../src"]
                   :jank {:include-dirs ["../jank2lean"]}}
             ;; `lein run` and the REPL load compiled modules that they find in target/_cache,
             ;; and crash on the ones that `lein compile` makes. So it puts them elsewhere.
             :compile {:main raft-main
                       :jank {:build-dir "target/_compiled"}}
             ;; The simulated world as a program of its own: target/raft-simulator
             :simulator {:main raft-simulator
                         :source-paths ["sim"]
                         :jank {:name "raft-simulator" :build-dir "target/_simulator" :optimization-level 2}}}
  :aliases {;; The node as a program of its own: target/raft
            "compile" ["with-profile" "+compile" "jank" "compile"]
            "compile-simulator" ["with-profile" "+simulator" "jank" "compile"]
            ;; jank's REPL and nREPL server, with proofs: what an editor's jack-in starts.
            "repl"  ["run" "-m" "jank2lean.repl" "--"]
            ;; Whole-suite manifest check: lein prove --manifest tools/manifest.txt (use `lein repl` for iteration)
            "prove" ["run" "-m" "jank2lean.main" "--"]})
