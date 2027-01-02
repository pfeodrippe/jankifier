(defproject io.github.pfeodrippe/db "0.1.0-SNAPSHOT"
  :description "A small replicated database for jank programs, its code proved in Lean 4."
  :license {:name "MIT"
            :url  "https://opensource.org/license/mit"}
  :url "https://github.com/pfeodrippe/jankifier"
  :dependencies [[io.github.pfeodrippe/jankifier "0.1.0-SNAPSHOT"]
                 [io.github.pfeodrippe/raft "0.1.0-SNAPSHOT"]]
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
  ;; The proofs and tests need jank2lean too (and ../src, jankifier's, which it needs), and
  ;; what is proved of raft.
  ;; jank takes the last of two files for the same namespace, and lein puts the jars last. So
  ;; there are none here: what runs, is tested and proved is what is in the folders.
  ;; (Not in :dev, which has a say in the package's own dependencies.)
  :profiles {:default [:leiningen/default :from-folders]
             :from-folders {:exclusions [io.github.pfeodrippe/jankifier io.github.pfeodrippe/raft]}
             :dev {:main db-main
                   :source-paths ["proofs" "sim" "../raft/src" "../raft/proofs" "../raft/sim" "../jank2lean/src" "../src"]
                   :jank {:include-dirs ["../jank2lean"]}}
             ;; `lein run` and the REPL load compiled modules that they find in target/_cache,
             ;; and crash on the ones that `lein compile` makes. So it puts them elsewhere.
             :compile {:main db-main
                       :jank {:build-dir "target/_compiled" :optimization-level 2}}
             ;; The simulated world as a program of its own: target/db-simulator. It is much faster.
             :simulator {:main db-simulator
                         :source-paths ["sim" "../raft/sim"]
                         :jank {:name "db-simulator" :build-dir "target/_simulator" :optimization-level 2}}}
  :aliases {;; A node as a program of its own: target/db
            "compile" ["with-profile" "+compile" "jank" "compile"]
            "compile-simulator" ["with-profile" "+simulator" "jank" "compile"]
            ;; jank's REPL and nREPL server, with proofs: what an editor's jack-in starts.
            "repl"  ["run" "-m" "jank2lean.repl" "--"]
            ;; Whole-suite manifest check: lein prove --manifest tools/manifest.txt (use `lein repl` for iteration)
            "prove" ["run" "-m" "jank2lean.main" "--"]})
