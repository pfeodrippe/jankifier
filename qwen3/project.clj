(defproject jankifier/qwen3 "0.1.0-SNAPSHOT"
  :description "In-process Qwen3 / Goedel-Prover-V2-8B Metal engine with exact speculative decoding for jankifier"
  :plugins [[org.jank-lang/lein-jank "0.6"]]
  :middleware [leiningen.jank/middleware]
  :source-paths ["src" "../llm/src"]
  :jank {:include-dirs ["include"]
         :library-dirs ["lib"]
         :linked-libraries ["qwen3"]})
