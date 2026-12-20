(defproject jankifier/glimmer "0.1.0-SNAPSHOT"
  :description "An in-process CUDA/NVFP4 inference engine for Meta's Muse Glimmer 1.5 30B, run and inspected from jank."
  :plugins [[org.jank-lang/lein-jank "2026.10-1"]]
  :middleware [leiningen.jank/middleware]
  :build-dependencies [[org.jank-lang.commons/jank-build "2026.10-1"]]
  :verbatim-paths ["include"])
