(require '[babashka.fs :as fs]
         '[jank.build.util :as util])

;; The harness's own header, plus any native engines built in ../inkling and ../glimmer
;; (build them first with `make`; only libraries that exist on this platform are linked).
(let [here (fs/parent *file*)
      root (fs/parent here)
      os-name (str (System/getProperty "os.name"))
      ext (if (.startsWith os-name "Mac") "dylib" "so")
      inkling (fs/path root "inkling")
      glimmer (fs/path root "glimmer")]
  (util/include-dir (str (fs/path here "include")))
  (let [ink-lib (fs/path inkling "lib" (str "libinkling." ext))]
    (when (fs/exists? ink-lib)
      (util/include-dir (str (fs/path inkling "include")))
      (util/link-library (str ink-lib))))
  (let [glim-lib (fs/path glimmer "lib" (str "libglimmer." ext))]
    (when (fs/exists? glim-lib)
      (util/include-dir (str (fs/path glimmer "include")))
      (util/link-library (str glim-lib)))))
