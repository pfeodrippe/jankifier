(defproject io.github.pfeodrippe/hitchhikers-guide "0.1.0-SNAPSHOT"
  :description "The Hitchhiker's Guide to Logical Verification, its 14 chapters in jank."
  :license {:name "MIT"
            :url  "https://opensource.org/license/mit"}
  :url "https://github.com/pfeodrippe/jankifier"
  :plugins [[org.jank-lang/lein-jank "2026.11-1"]]
  :middleware [leiningen.jank/middleware]
  :build-dependencies [[org.jank-lang.commons/jank-build "2026.10-1"]]
  ;; jank2lean, the project next to this one (and ../src, jankifier's, which it needs).
  :source-paths ["src" "../jank2lean/src" "../src"]
  :jank {:optimization-level 0
         :static? false
         :include-dirs ["../jank2lean"]}
  :aliases {;; jank's REPL and nREPL server, with proofs: what an editor's jack-in starts.
            "repl"  ["run" "-m" "jank2lean.repl" "--"]
            ;; Whole-suite manifest check: lein prove --manifest tools/manifest.txt (use `lein repl` for iteration)
            "prove" ["run" "-m" "jank2lean.main" "--"]})
