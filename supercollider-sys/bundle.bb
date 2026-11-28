#!/usr/bin/env bb
;; SPDX-License-Identifier: GPL-3.0-or-later
;; A jank program that uses supercollider-sys, compiled ahead of time (lein jank compile), made into
;; something that runs on another machine: the program, the libraries it needs that aren't the
;; system's (libscsynth, jank's libc++ and libunwind, GLFW for a cards window...), and
;; SuperCollider's files (the UGen plugins, sclang and its class library), each library named by
;; @rpath (macOS) or found through $ORIGIN (Linux).
;;
;;   bb bundle.bb <program> <out-dir> [--app <Name>] [--id <bundle id>] [--sign <identity>]
;;                [--supercollider <dir>]
;;
;; macOS, a folder:  <out-dir>/<program>/<program>, lib/, supercollider/
;; macOS, --app:     <out-dir>/<Name>.app/Contents/MacOS/<program>, Frameworks/,
;;                   Resources/supercollider/, Info.plist
;; Linux, a folder:  <out-dir>/<program>/<program>, lib/, supercollider/ (needs patchelf)
;;
;; On macOS everything is signed again after its library names change: ad hoc (codesign -s -)
;; unless --sign gives an identity ("Developer ID Application: ..."), which also turns the
;; hardened runtime on, as notarization wants. Notarizing (xcrun notarytool) is left to the
;; person distributing it.
;;
;; supercollider-sys's build is found through the program's rpaths (the folder of
;; libscsynth); --supercollider gives it instead.
(require '[babashka.fs :as fs]
         '[babashka.process :as proc]
         '[clojure.string :as str])

(defn mac? [] (str/includes? (str/lower-case (System/getProperty "os.name")) "mac"))

(defn sh [& args]
  (let [{:keys [exit out err]} (apply proc/shell {:out :string :err :string :continue true} (map str args))]
    (when-not (zero? exit)
      (throw (ex-info (str (str/join " " args) ": " err) {:exit exit})))
    out))

(defn options [args]
  (loop [[a & more] args, opts {}, positional []]
    (cond
      (nil? a) (assoc opts :positional positional)
      (#{"--app" "--id" "--sign" "--supercollider"} a) (recur (rest more) (assoc opts (keyword (subs a 2)) (first more)) positional)
      :else (recur more opts (conj positional a)))))

;; macOS: Mach-O files' dependencies and rpaths, with otool.

(defn mac-deps
  "The libraries a Mach-O file names (otool -L), but itself."
  [f]
  (let [lines (rest (str/split-lines (sh "otool" "-L" f)))
        id (str/trim (or (second (str/split-lines (sh "otool" "-D" f))) ""))]
    (->> lines
         (map #(str/trim (first (str/split % #" \(compatibility"))))
         (remove #(= % id))
         (remove str/blank?))))

(defn mac-rpaths [f]
  (->> (str/split-lines (sh "otool" "-l" f))
       (partition-by #(str/includes? % "cmd LC_RPATH"))
       (partition 2 1)
       (keep (fn [[a b]]
               (when (some #(str/includes? % "cmd LC_RPATH") a)
                 (some #(when-let [[_ p] (re-find #"^\s*path (.*) \(offset" %)] p) b))))))

(defn system-lib? [name]
  (if (mac?)
    (or (str/starts-with? name "/usr/lib/") (str/starts-with? name "/System/"))
    ;; Linux: the C library and what every distribution has, and the ones that must be the
    ;; machine's own (JACK, its audio server; the GPU's GL and the window system's).
    (re-find #"^(linux-vdso|ld-linux|libc\.|libm\.|libdl\.|librt\.|libpthread\.|libgcc_s\.|libstdc\+\+\.|libjack\.|libGL|libEGL|libX|libxcb|libwayland|libasound\.|libdrm|libglapi)" (fs/file-name name))))

(defn mac-resolve
  "The file a dependency `name` of `f` is: an absolute path that's there; else @rpath/,
  @loader_path/ and @executable_path/ against the rpaths (f's, then the program's: dyld looks
  through those of what loaded f too) and f's own folder; else, a name whose folder is gone (a
  build's temporary one), its file name in the same places."
  [f name exe]
  (let [base (fs/file-name name)
        loader (str (fs/parent f))
        expand #(-> % (str/replace "@loader_path" loader) (str/replace "@executable_path" (str (fs/parent exe))))
        rpaths (distinct (concat (map expand (mac-rpaths f))
                                 (map #(str/replace % "@executable_path" (str (fs/parent exe))) (mac-rpaths exe))
                                 [loader]))]
    (or (when (and (str/starts-with? name "/") (fs/exists? name)) name)
        (when (str/starts-with? name "@rpath/")
          (some #(let [c (fs/path % (subs name 7))] (when (fs/exists? c) (str c))) rpaths))
        (when (or (str/starts-with? name "@loader_path/") (str/starts-with? name "@executable_path/"))
          (let [c (expand name)] (when (fs/exists? c) c)))
        (some #(let [c (fs/path % base)] (when (fs/exists? c) (str c))) rpaths)
        (throw (ex-info (str f " needs " name ", which isn't to be found") {})))))

(defn supercollider-dir
  "supercollider-sys's build folder (plugins/, bin/sclang, share/SCClassLibrary): the folder above
  the one of the program's rpaths that has libscsynth."
  [program]
  (let [rpaths (if (mac?)
                 (mac-rpaths program)
                 ;; readelf -d's "(RUNPATH)  Library runpath: [/a:/b]" (or RPATH).
                 (->> (str/split-lines (sh "readelf" "-d" program))
                      (filter #(re-find #"\((RUN)?PATH\)" %))
                      (mapcat #(str/split (subs % (inc (str/index-of % "[")) (str/last-index-of % "]")) #":"))))]
    (or (some (fn [r]
                (when (and (fs/exists? (fs/path r ".." "plugins"))
                           (seq (fs/glob r "libscsynth*")))
                  (str (fs/canonicalize (fs/parent r)))))
              rpaths)
        (throw (ex-info "supercollider-sys's build isn't among the program's rpaths: give it with --supercollider" {:rpaths rpaths})))))

(defn copy-supercollider! [from to]
  (fs/create-dirs (fs/path to "bin"))
  (fs/create-dirs (fs/path to "share"))
  (fs/copy-tree (fs/path from "plugins") (fs/path to "plugins") {:replace-existing true})
  (fs/copy (fs/path from "bin" "sclang") (fs/path to "bin" "sclang") {:replace-existing true :copy-attributes true})
  (fs/copy-tree (fs/path from "share" "SCClassLibrary") (fs/path to "share" "SCClassLibrary") {:replace-existing true}))

(defn bundle-mac! [program out {:keys [app id sign supercollider]}]
  (let [name (fs/file-name program)
        root (if app (fs/path out (str app ".app") "Contents") (fs/path out name))
        exe (if app (fs/path root "MacOS" name) (fs/path root name))
        libs (if app (fs/path root "Frameworks") (fs/path root "lib"))
        sc (if app (fs/path root "Resources" "supercollider") (fs/path root "supercollider"))
        ;; Each copy's rpath to the libraries' folder, from where it is.
        exe-rpath (if app "@executable_path/../Frameworks" "@executable_path/lib")
        sclang-rpath (if app "@executable_path/../../../Frameworks" "@executable_path/../../lib")
        plugin-rpath (if app "@loader_path/../../../Frameworks" "@loader_path/../../lib")
        from (or supercollider (supercollider-dir program))]
    (when (fs/exists? (if app (fs/path out (str app ".app")) root))
      (fs/delete-tree (if app (fs/path out (str app ".app")) root)))
    (fs/create-dirs (fs/parent exe))
    (fs/create-dirs libs)
    (fs/copy program exe {:copy-attributes true})
    (copy-supercollider! from sc)
    (let [sclang (str (fs/path sc "bin" "sclang"))
          plugins (map str (fs/glob (fs/path sc "plugins") "*.scx"))
          ;; The originals, to find what each one needs; their copies get changed.
          originals (into {(str exe) program, sclang (str (fs/path from "bin" "sclang"))}
                          (map (fn [p] [p (str (fs/path from "plugins" (fs/file-name p)))]) plugins))
          ;; Every library outside the system, followed through what each needs: name as
          ;; written -> the file.
          found (loop [todo (vec (keys originals)), seen #{}, found {}]
                  (if-let [f (first todo)]
                    (let [original (get originals f f)
                          needed (remove system-lib? (mac-deps original))
                          files (map (fn [n] [n (str (fs/canonicalize (mac-resolve original n program)))]) needed)
                          new (remove #(seen (second %)) files)]
                      (recur (into (vec (rest todo)) (distinct (map second new)))
                             (into seen (map second files))
                             (into found files)))
                    found))
          copies (into {} (for [[_ file] found]
                            [file (str (fs/path libs (fs/file-name file)))]))
          _ (doseq [[copy files] (group-by val copies)
                    :when (< 1 (count files))]
              (throw (ex-info (str "two different libraries would both be " copy) {:files (map key files)})))]
      (doseq [[file copy] copies]
        (fs/copy (fs/canonicalize file) copy {:replace-existing true})
        (sh "chmod" "u+w" copy))
      ;; Libraries named @rpath/<file>, and found next to each other.
      (doseq [[_ copy] copies]
        (sh "install_name_tool" "-id" (str "@rpath/" (fs/file-name copy)) copy)
        (when-not (some #{"@loader_path"} (mac-rpaths copy))
          (sh "install_name_tool" "-add_rpath" "@loader_path" copy)))
      ;; What each copy names, by @rpath; and its rpaths: the libraries' folder only.
      (doseq [f (concat [(str exe) sclang] plugins (vals copies))]
        (let [original (get originals f (some (fn [[file copy]] (when (= copy f) file)) copies))]
          (doseq [[n file] found
                  :when (some #{n} (mac-deps original))]
            (sh "install_name_tool" "-change" n (str "@rpath/" (fs/file-name file)) f))))
      (doseq [[f rpath] (concat [[(str exe) exe-rpath] [sclang sclang-rpath]] (map vector plugins (repeat plugin-rpath)))]
        (doseq [r (mac-rpaths f)]
          (sh "install_name_tool" "-delete_rpath" r f))
        (sh "install_name_tool" "-add_rpath" rpath f))
      (when app
        (spit (str (fs/path root "Info.plist"))
              (str "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
                   "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
                   "<plist version=\"1.0\"><dict>\n"
                   "  <key>CFBundleExecutable</key><string>" name "</string>\n"
                   "  <key>CFBundleIdentifier</key><string>" (or id (str "local." name)) "</string>\n"
                   "  <key>CFBundleName</key><string>" app "</string>\n"
                   "  <key>CFBundlePackageType</key><string>APPL</string>\n"
                   "  <key>CFBundleShortVersionString</key><string>1.0</string>\n"
                   "  <key>NSHighResolutionCapable</key><true/>\n"
                   "</dict></plist>\n")))
      ;; Signed again (their names changed): the libraries first, then what loads them.
      (let [codesign (fn [f] (if sign
                               (sh "codesign" "--force" "--timestamp" "--options" "runtime" "--sign" sign f)
                               (sh "codesign" "--force" "--sign" "-" f)))]
        (doseq [f (concat (vals copies) plugins [sclang (str exe)])]
          (codesign f))
        (when app
          (codesign (str (fs/path out (str app ".app"))))))
      ;; Nothing left that names a file outside the bundle and the system.
      (doseq [f (concat [(str exe) sclang] plugins (vals copies))
              n (mac-deps f)
              :when (not (or (system-lib? n) (str/starts-with? n "@rpath/")))]
        (throw (ex-info (str f " still names " n) {})))
      {:program (str exe) :libraries (sort (map fs/file-name (vals copies))) :supercollider (str sc)})))

;; Linux: ldd and patchelf.

(defn linux-deps
  "The libraries a file needs, as ldd finds them (file name -> path), but the system's."
  [f]
  (into {} (for [line (str/split-lines (sh "ldd" f))
                 :let [[_ n p] (re-find #"^\s*(\S+) => (\S+)" line)]
                 :when (and n p (not= p "not") (not (system-lib? n)))]
             [n p])))

(defn bundle-linux! [program out {:keys [supercollider]}]
  (when-not (fs/which "patchelf")
    (throw (ex-info "bundling on Linux needs patchelf (apt install patchelf)" {})))
  (let [name (fs/file-name program)
        root (fs/path out name)
        exe (fs/path root name)
        libs (fs/path root "lib")
        sc (fs/path root "supercollider")
        from (or supercollider (supercollider-dir program))]
    (when (fs/exists? root) (fs/delete-tree root))
    (fs/create-dirs libs)
    (fs/copy program exe {:copy-attributes true})
    (copy-supercollider! from sc)
    (let [sclang (str (fs/path sc "bin" "sclang"))
          plugins (map str (fs/glob (fs/path sc "plugins") "*.so"))
          needed (apply merge (map linux-deps (concat [program (str (fs/path from "bin" "sclang"))]
                                                      (fs/glob (fs/path from "plugins") "*.so"))))]
      (doseq [[n p] needed]
        (fs/copy (fs/canonicalize p) (fs/path libs n) {:replace-existing true}))
      (doseq [[f rpath] (concat [[(str exe) "$ORIGIN/lib"] [sclang "$ORIGIN/../../lib"]]
                                (map vector plugins (repeat "$ORIGIN/../../lib"))
                                (map (fn [[n _]] [(str (fs/path libs n)) "$ORIGIN"]) needed))]
        (sh "patchelf" "--set-rpath" rpath f))
      {:program (str exe) :libraries (sort (keys needed)) :supercollider (str sc)})))

(let [{:keys [positional] :as opts} (options *command-line-args*)
      [program out] positional]
  (when-not (and program out)
    (println "bb bundle.bb <program> <out-dir> [--app <Name>] [--id <bundle id>] [--sign <identity>] [--supercollider <dir>]")
    (System/exit 2))
  (let [made (if (mac?)
               (bundle-mac! (str (fs/canonicalize program)) (str (fs/absolutize out)) opts)
               (bundle-linux! (str (fs/canonicalize program)) (str (fs/absolutize out)) opts))]
    (println "program:      " (:program made))
    (println "libraries:    " (str/join " " (:libraries made)))
    (println "supercollider:" (:supercollider made))))
