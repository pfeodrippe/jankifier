(defproject jankifier/llm "0.1.0-SNAPSHOT"
  :description "Unified in-process LLM engine dispatch, directional steering, and cards bridge for jankifier (Inkling, Glimmer, and future backends)."
  :license {:name "MIT"}
  :plugins [[org.jank-lang/lein-jank "2026.10-1"]]
  :middleware [leiningen.jank/middleware]
  :source-paths ["src"])
