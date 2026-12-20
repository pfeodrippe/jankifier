(defproject jankifier/glimmer-viz "0.1.0-SNAPSHOT"
  :description "The local macOS cards window for Muse Glimmer 1.5 30B."
  :license {:name "MIT"}
  :dependencies [[io.github.pfeodrippe/cards "0.1.0-SNAPSHOT"]]
  :plugins [[org.jank-lang/lein-jank "2026.10-1"]]
  :middleware [leiningen.jank/middleware]
  :build-dependencies [[org.jank-lang.commons/jank-build "2026.10-1"]]
  :source-paths ["src" "../../llm/src" "../src"]
  :main glimmer.viz.main
  :profiles {:base {:jank {:target-dir "target/debug"
                           :optimization-level 0}}})
