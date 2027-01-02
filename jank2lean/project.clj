(defproject io.github.pfeodrippe/jank2lean "0.1.0-SNAPSHOT"
  :description "Prove theorems about jank functions with Lean 4, in the same process and from the same REPL."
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
  ;; Pure jank library: jar/install packages sources + verbatim native bridge without javac or jank compile.
  :prep-tasks []
  ;; Native C++/Lean bridge assets unpacked beside jank-build.bb for downstream consumers.
  :verbatim-paths ["host.hpp" "jank_kernel.hpp" "hegel_bridge.hpp" "kernel.cpp" "JankHost.lean"
                   "lean-toolchain" "build-bridge.sh" "compile-modules.sh"
                   "compiler.sh" "lean-libraries.sh" "ensure-hegel.sh"]
  :aliases {;; jank's REPL and nREPL server, with proofs: what an editor's jack-in starts.
            "repl"  ["run" "-m" "jank2lean.repl" "--"]
            ;; Whole-suite manifest check: lein prove --manifest tools/manifest.txt (use `lein repl` for iteration)
            "prove" ["run" "-m" "jank2lean.main" "--"]}
  :jank {:optimization-level 0
         :static? false}
  :profiles {:default [:leiningen/default :from-folders] ; not from jars: see db/project.clj
             :from-folders {:exclusions [io.github.pfeodrippe/jankifier]}
             :dev {:source-paths ["test" "../src"]}})
