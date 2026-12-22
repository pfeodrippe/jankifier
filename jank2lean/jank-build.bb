(require '[babashka.fs :as fs]
         '[jank.build.util :as util])

;; Rerun only when this file changes. By default anything in the project counts, target/ too,
;; and then processes that start while others prove all redo this, in one folder.
(util/rerun-if-changed "jank-build.bb")

;; jank_kernel.hpp, and beside it what jank2lean.host builds the bridge to Lean from. (Not
;; built here: Lean is in ~/.elan, which jank-build's sandbox closes.)
(util/include-dir (str (fs/parent *file*)))
