(require '[babashka.fs :as fs]
         '[jank.build.util :as util])

(let [engine (fs/parent (fs/parent *file*))
      lib (fs/path engine "lib" "libglimmer.dylib")]
  (when (fs/exists? lib)
    (util/include-dir (str (fs/path engine "include")))
    (util/link-library (str lib))))
