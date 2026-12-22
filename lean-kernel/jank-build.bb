(require '[babashka.fs :as fs]
         '[jank.build.util :as util])

;; Rerun only when this file changes. By default anything in the project counts, target/ too,
;; and then processes that start while others prove all redo this, in one folder.
(util/rerun-if-changed "jank-build.bb")

;; jank_kernel.hpp, and beside it what jank2lean.host builds the bridge to Lean from. (Not
;; built here: Lean is in ~/.elan, which jank-build's sandbox closes.)
(util/include-dir (str (fs/parent *file*)))

;; OpenSSL, for Raft's TLS transport: headers and library from one install, the first of
;; these with both. Homebrew's own prefix comes first because jank looks for headers there
;; before it looks here. (By path: jank-build's pkg-config runs brew, which the sandbox
;; doesn't let it.)
(when-let [openssl (some (fn [prefix]
                           (when (and (fs/exists? (fs/path prefix "include/openssl/ssl.h"))
                                      (fs/exists? (fs/path prefix "lib/libssl.dylib")))
                             prefix))
                         ["/opt/homebrew" "/usr/local"
                          "/opt/homebrew/opt/openssl@3" "/usr/local/opt/openssl@3"])]
  (util/include-dir (str openssl "/include"))
  (util/link-dir (str openssl "/lib")))
(util/link-library "ssl")
(util/link-library "crypto")
