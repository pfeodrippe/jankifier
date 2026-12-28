(require '[babashka.fs :as fs])

;; Rerun only when this file changes. By default anything in the project counts, target/ too,
;; and then processes that start while others prove all redo this, in one folder.
;; Directives are printed directly (no jank.build.util require) so this works in :profiles {:dev ...},
;; where Leiningen assigns :scope "test" and Aether drops transitive :scope "jank-build" deps.
(println "jank-build::rerun-if-changed=jank-build.bb")

;; jank_kernel.hpp, and beside it what jank2lean.host builds the bridge to Lean from. (Not
;; built here: Lean is in ~/.elan, which jank-build's sandbox closes.)
(println (str "jank-build::include-dir=" (fs/parent *file*)))
