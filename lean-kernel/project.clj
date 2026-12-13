(defproject lean-kernel "0.1.0-SNAPSHOT"
  :description "Lean-hosted jank examples with REPL theorem construction"
  :plugins [[org.jank-lang/lein-jank "2026.11-1"]]
  :main lean-kernel.examples
  :source-paths ["src" "../src"]
  :jank {:optimization-level 0
         :include-dirs ["."]})
