(require '[babashka.fs :as fs]
         '[babashka.process :as proc]
         '[clojure.string :as string]
         '[jank.build.cmake :as cmake]
         '[jank.build.util :as util])

(defn mac-toolchain
  "On macOS, the compilers and SDK by their real paths. /usr/bin/cc, c++ and make are shims that
  ask xcodebuild where the tools are, and xcodebuild can't start inside jank-build's sandbox."
  []
  (let [dev    (string/trim (:out (proc/shell {:out :string} "xcode-select" "-p")))
        xcode? (fs/exists? (fs/path dev "Toolchains"))
        bin    (if xcode? (fs/path dev "Toolchains" "XcodeDefault.xctoolchain" "usr" "bin") (fs/path dev "usr" "bin"))
        sdk    (if xcode?
                 (fs/path dev "Platforms" "MacOSX.platform" "Developer" "SDKs" "MacOSX.sdk")
                 (fs/path dev "SDKs" "MacOSX.sdk"))]
    {"CMAKE_C_COMPILER"   (str (fs/path bin "clang"))
     "CMAKE_CXX_COMPILER" (str (fs/path bin "clang++"))
     "CMAKE_OSX_SYSROOT"  (str sdk)}))

(defn cmake!
  "jank.build.cmake's `cmake`, with Ninja when it's there: inside jank-build's macOS sandbox,
  with Xcode as the developer directory, `make` is looked up through xcodebuild, which fails."
  [defines src-dir build-dir]
  (proc/shell (concat ["cmake"]
                      (when (fs/which "ninja") ["-G" "Ninja"])
                      (map (fn [[k v]] (str "-D" k "=" v)) defines)
                      ["-B" build-dir src-dir])))

(defn build-sndfile!
  "libsndfile (lib/libsndfile, 1.2.2) as a static library, libsndfile.a in `build-dir`, its
  header in the source's include folder (installing would copy its docs too). It goes into
  libscsynth, sclang and the DiskIO plugin, so a program needs no libsndfile of the machine's:
  position independent, and with no codecs from other libraries (FLAC, Vorbis, Opus, MPEG),
  which would have to come along too. WAV, AIFF, CAF and libsndfile's other own formats are
  read and written."
  [src-dir build-dir toolchain]
  (cmake! (merge {"CMAKE_BUILD_TYPE"                 "Release"
                  ;; 1.2.2 asks for CMake 3.1, whose compatibility CMake 4 removed.
                  "CMAKE_POLICY_VERSION_MINIMUM"     "3.5"
                  "CMAKE_POSITION_INDEPENDENT_CODE"  true
                  "BUILD_SHARED_LIBS"                false
                  "BUILD_PROGRAMS"                   false
                  "BUILD_EXAMPLES"                   false
                  "BUILD_TESTING"                    false
                  "ENABLE_EXTERNAL_LIBS"             false
                  "ENABLE_MPEG"                      false
                  "ENABLE_CPACK"                     false
                  "ENABLE_PACKAGE_CONFIG"            false
                  "INSTALL_PKGCONFIG_MODULE"         false}
                 toolchain)
          src-dir build-dir)
  (proc/shell "cmake" "--build" (str build-dir) "--parallel" "--target" "sndfile"))

;; SuperCollider's server as a shared library (libscsynth), its UGen plugins and its language
;; (sclang, with no GUI, and its class library), from lib/supercollider. SC's install step would
;; also assemble SuperCollider.app on macOS, so this builds only those targets and copies them
;; into the output folder.
(let [src-dir   (str (fs/path (:src-dir *input*) "lib" "supercollider"))
      build-dir (:build-dir *input*)
      out-dir   (:out-dir *input*)
      toolchain (when (util/mac?) (mac-toolchain))
      sndfile-src   (fs/path (:src-dir *input*) "lib" "libsndfile")
      sndfile-build (fs/path build-dir "libsndfile")
      _             (build-sndfile! (str sndfile-src) (str sndfile-build) toolchain)
      ;; UIUGens (mouse and keyboard) needs X11 on Linux, which is left out there.
      plugins   (cond-> ["BinaryOpUGens" "ChaosUGens" "DelayUGens" "DemandUGens" "DemoUGens"
                         "DiskIO_UGens" "DynNoiseUGens" "FFT_UGens" "FilterUGens" "GendynUGens"
                         "GrainUGens" "IOUGens" "LFUGens" "ML_UGens" "MulAddUGens" "NoiseUGens"
                         "OscUGens" "PV_ThirdParty" "PanUGens" "PhysicalModelingUGens"
                         "ReverbUGens" "TestUGens" "TriggerUGens" "UnaryOpUGens"
                         "UnpackFFTUGens"]
                  (util/mac?) (conj "UIUGens"))]
  (let [defines (merge (cmake/default-defines *input*)
                       {;; Optimized even for a debug build of the program: a debug server
                        ;; can't keep up with much audio. RelWithDebInfo keeps its symbols.
                        "CMAKE_BUILD_TYPE" (if (pos? (:optimization-level *input*))
                                             "Release"
                                             "RelWithDebInfo")
                        "LIBSCSYNTH"       true
                        "SC_QT"            false
                        "SC_IDE"           false
                        "SUPERNOVA"        false
                        "SC_ABLETON_LINK"  false
                        "SC_HIDAPI"        false
                        ;; sclang runs in a process of its own and talks to the program's
                        ;; server over UDP: no server of its own linked in.
                        "SCLANG_SERVER"    false
                        ;; Line editing for a person at a terminal: sclang's input is a pipe.
                        "CMAKE_DISABLE_FIND_PACKAGE_Readline" true
                        "ENABLE_TESTSUITE" false
                        "INSTALL_HELP"     false
                        ;; ccache keeps its cache in the home folder, which the sandbox closes.
                        "USE_CCACHE"       false
                        "NO_X11"           (util/linux?)
                        ;; No network discovery (Avahi) on Linux: a server in a program's own
                        ;; process doesn't announce itself, and libscsynth then links nothing
                        ;; more than libsndfile, JACK and FFTW there.
                        "NO_AVAHI"         (util/linux?)
                        ;; On macOS each plugin is also copied into an app bundle under the
                        ;; install prefix as it's built: keep that out of the output.
                        "CMAKE_INSTALL_PREFIX" (str (fs/path build-dir "install"))
                        ;; The libsndfile built above (FindSndfile takes both as they are).
                        "SNDFILE_INCLUDE_DIR"  (str (fs/path sndfile-src "include"))
                        "SNDFILE_LIBRARY"      (str (fs/path sndfile-build "libsndfile.a"))}
                       (when (util/mac?)
                         (merge toolchain
                                ;; sclang uses Foundation (NSString, NSFileManager), which only
                                ;; Qt brought in.
                                {"CMAKE_EXE_LINKER_FLAGS" "-framework Foundation"})))]
    (cmake! defines src-dir build-dir)
    (proc/shell (concat ["cmake" "--build" build-dir "--parallel" "--target" "libscsynth" "sclang"] plugins)))

  (let [lib-dir       (fs/path out-dir "lib")
        plugin-dir    (fs/path out-dir "plugins")
        bin-dir       (fs/path out-dir "bin")
        class-library (fs/path out-dir "share" "SCClassLibrary")]
    (fs/create-dirs lib-dir)
    (fs/create-dirs plugin-dir)
    (fs/create-dirs bin-dir)
    (fs/copy (fs/path build-dir "lang" "sclang") (fs/path bin-dir "sclang")
             {:replace-existing true :copy-attributes true})
    (fs/copy-tree (fs/path src-dir "SCClassLibrary") class-library {:replace-existing true})
    ;; libscsynth.dylib and its versioned names (symlinks), or libscsynth.so*.
    (doseq [f (fs/glob (fs/path build-dir "server" "scsynth") "libscsynth*")]
      (fs/copy f (fs/path lib-dir (fs/file-name f)) {:nofollow-links true}))
    ;; On macOS named @rpath/libscsynth.1.dylib, not by the folder it was built in (a temporary
    ;; one): a program finds it through its own rpaths, wherever it's installed. Signed again
    ;; after (ad hoc, as the linker did), or macOS won't load it. (CMake's CMAKE_INSTALL_NAME_DIR
    ;; @rpath fails here, "Attempting to use @rpath without CMAKE_SHARED_LIBRARY_RUNTIME_C_FLAG".)
    (when (util/mac?)
      (doseq [f (fs/glob lib-dir "libscsynth*.dylib")
              :when (not (fs/sym-link? f))]
        (proc/shell (str (fs/path (fs/parent (get toolchain "CMAKE_C_COMPILER")) "install_name_tool"))
                    "-id" "@rpath/libscsynth.1.dylib" (str f))
        (proc/shell "/usr/bin/codesign" "--force" "--sign" "-" (str f))))
    (doseq [f (fs/glob (fs/path build-dir "server" "plugins") (if (util/mac?) "*.scx" "*.so"))]
      (fs/copy f (fs/path plugin-dir (fs/file-name f))))
    ;; The C API (server/SC_WorldOptions.h) and what plugins compile against (plugin_interface).
    (doseq [d ["plugin_interface" "common" "server"]]
      (fs/copy-tree (fs/path src-dir "include" d) (fs/path out-dir "include" d))
      (util/include-dir (str "include/" d)))
    ;; Where SuperCollider's files are at run time (supercollider_sys::plugin_dir() and the
    ;; others): next to a packaged program, else here.
    (fs/copy-tree (fs/path (:src-dir *input*) "include" "supercollider_sys")
                  (fs/path out-dir "include" "supercollider_sys") {:replace-existing true})
    (util/include-dir "include/supercollider_sys")
    (util/define "SUPERCOLLIDER_SYS_BUILT_DIR" (str "\"" out-dir "\""))
    (util/link-dir "lib")
    (util/link-library "scsynth")
    ;; Where they were built, for WorldOptions::mUGensPluginPath and sclang. A program that's
    ;; packaged uses supercollider_sys::plugin_dir(), sclang() and class_library() instead.
    (util/define "SUPERCOLLIDER_SYS_PLUGIN_DIR" (str "\"" plugin-dir "\""))
    (util/define "SUPERCOLLIDER_SYS_SCLANG" (str "\"" (fs/path bin-dir "sclang") "\""))
    (util/define "SUPERCOLLIDER_SYS_CLASS_LIBRARY" (str "\"" class-library "\""))))
