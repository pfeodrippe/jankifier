(require '[babashka.fs :as fs])

;; Rerun only when this file changes. By default anything in the project counts, target/ too,
;; and then processes that start while others prove all redo this, in one folder.
;; Directives are printed directly so this works even when depended on in :dev/:test profiles.
(println "jank-build::rerun-if-changed=jank-build.bb")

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
  (println (str "jank-build::include-dir=" openssl "/include"))
  (println (str "jank-build::link-dir=" openssl "/lib")))
(println "jank-build::link-library=ssl")
(println "jank-build::link-library=crypto")
