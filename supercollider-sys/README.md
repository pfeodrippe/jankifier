# supercollider-sys

SuperCollider's audio server as a library for jank: `libscsynth` (SuperCollider 3.14.1), its 26
UGen plugins (SinOsc, Out, EnvGen and the rest) and its C headers. jank calls SC's C API
directly; there's no wrapper. The server then runs inside the jank program: commands go in with
`World_SendPacket`, and the program can read the server's buses and buffers directly.

It also has SuperCollider's language, `sclang`, built without its GUI, and the class library it
compiles, from the same sources. sclang runs as a process of its own, started by the program:
to write SynthDefs from sclang code, or to play patterns and libraries (quarks, the Ambisonic
Toolkit) on the program's server over UDP.

## Getting the source

SuperCollider is a submodule, with four of its own that the build needs (nova-simd, nova-tt,
portaudio, yaml-cpp; not Ableton Link, hidapi or the editors), and so is libsndfile:

```sh
git submodule update --init supercollider-sys/lib/libsndfile
git submodule update --init supercollider-sys/lib/supercollider
cd supercollider-sys/lib/supercollider
git submodule update --init external_libraries/nova-simd external_libraries/nova-tt \
  external_libraries/yaml-cpp external_libraries/portaudio/portaudio_submodule
```

The build needs CMake and Ninja (on macOS; see below): `brew install cmake ninja`. On Linux, also
JACK, which is scsynth's audio API there, and FFTW (`libjack-jackd2-dev libfftw3-dev`).
libsndfile is built here, so a machine's isn't used.

## Running the example

```sh
cd supercollider-sys/example && lein run
```

The package is on Clojars as `io.github.pfeodrippe/supercollider-sys`. To try a change to it
before it's published, `lein install` it first.

The first run builds SuperCollider (about 20 s on 16 cores); later runs use jank-build's cache.
The example has no audio device to use, so it renders a score (non-realtime synthesis) into a
file and reads the samples back. The score loads two SynthDefs and plays each at 1000 Hz, on a
channel of its own: one the example writes byte by byte (SinOsc into Out, with a `freq`
control), and the same sine as sclang writes it, from
`SynthDef(\sine_sclang, { |freq = 440, out = 0| Out.ar(out, SinOsc.ar(freq)) })`. It fails
unless it gets both sines back:

```
rendered 2432 frames at 48 kHz, with 156 bytes of SynthDef from sclang
the SynthDef written here
  peak: 1.0
  frequency from zero crossings (asked for 1000 Hz): 999.9998978206195
the SynthDef sclang wrote
  peak: 1.0
  frequency from zero crossings (asked for 1000 Hz): 999.9998978206195
```

Both are in one render because a process can only make one: the end of a render unloads the
plugins (`World_Cleanup(world, true)`), and a world started later doesn't load them again
(`gLibInitted` in `SC_World.cpp`). A real-time server stopped with `World_Cleanup(world,
false)` keeps them, and can be started again.

## What a program gets

- Include directories for `SC_WorldOptions.h` (`World_New`, `World_SendPacket`,
  `World_OpenUDP`, `World_NonRealTimeSynthesis`, `World_Cleanup`, `SetPrintFunc`), and for
  the plugin interface (`SC_PlugIn.h`, `SC_InterfaceTable.h`, `SC_World.h`), which UGens
  compile against.
- `libscsynth`, linked.
- `supercollider_sys.hpp`: `supercollider_sys::plugin_dir()` (for
  `WorldOptions::mUGensPluginPath`), `sclang()` and `class_library()`, where those are while the
  program runs. They're in the folder `supercollider_sys::dir()`, the first of:
  `$SUPERCOLLIDER_SYS_DIR`; `supercollider/` next to the program's executable; `Resources/supercollider`
  in the macOS app it's in; the folder they were built in.
- `SUPERCOLLIDER_SYS_PLUGIN_DIR`, `SUPERCOLLIDER_SYS_SCLANG` and `SUPERCOLLIDER_SYS_CLASS_LIBRARY`,
  string literals with where they were built. A program given to others uses the functions
  above instead.

## Running sclang

So that it uses this package's class library alone, and none of an installed SuperCollider's
files (a person's startup file, extensions, quarks), start sclang with:

- `-a`, and a config file (`-l`) whose `includePaths` is `SUPERCOLLIDER_SYS_CLASS_LIBRARY`,
  with `excludeDefaultPaths: true`.
- `XDG_DATA_HOME` and `XDG_CONFIG_HOME` in its environment, set to a folder of the program's:
  sclang looks for the startup file, extensions and quarks there, on macOS too
  (`SC_Filesystem_macos.cpp`). Without them it runs the person's own `startup.scd`.
- `-u 0`, for a free UDP port of its own. With the default 57120 taken (by another sclang),
  it carries on with no networking.

To write a SynthDef's bytes from a script, `File.use(path, "wb", { |f| f.write(def.asBytes) })`
writes them at once. `writeDefFile` waits until sclang's start is over (`StartUp.defer`), so a
script that ends with `0.exit` never writes them.

A world started with `mRealTime = false` has no audio driver: `World_SendPacket` returns false
there, and the only way to run it is `World_NonRealTimeSynthesis` with a score file, as the
example does. With `mRealTime = true` it opens the audio device (CoreAudio on macOS) and takes
packets from any thread.

In jank, C++ scopes are written with dots: `cpp/supercollider_sys_example.render` calls
`supercollider_sys_example::render`. (With `::`, calls fail with "There is no call operator".)

## Distributing a program

A program that uses supercollider-sys can be given to people who have neither jank nor
SuperCollider. It's compiled ahead of time, then `bundle.bb` puts next to it what it needs:

```sh
lein jank compile                                   # target/debug/<program>, or with -O for release
bb path/to/supercollider-sys/bundle.bb target/debug/<program> dist
bb path/to/supercollider-sys/bundle.bb target/debug/<program> dist --app "My App" --id org.me.myapp
```

- **The libraries the program needs that aren't the system's.** libscsynth, jank's `libc++`,
  `libc++abi` and `libunwind`, and whatever else it links, such as GLFW for a cards window. Each
  is renamed `@rpath/<file>` on macOS, and found through `$ORIGIN` on Linux.
- **SuperCollider's files.** The 26 UGen plugins, sclang and its class library, in
  `supercollider/`, where `supercollider_sys::dir()` looks first.
- **macOS:** a folder (`dist/<program>/<program>`, `lib/`, `supercollider/`), or with `--app` an
  app (`Contents/MacOS`, `Frameworks`, `Resources/supercollider`, `Info.plist`). Everything is
  signed again after its names change: ad hoc by default, which runs on the machine that made it.
  For other people's Macs, `--sign "Developer ID Application: ..."` signs it with your
  certificate and the hardened runtime, and you notarize it (`xcrun notarytool submit`, then
  `xcrun stapler staple`). Without that, macOS refuses to open a downloaded app.
- **Linux:** a folder like macOS's, made with `patchelf`. The C library, JACK and the GPU's and
  window system's libraries are left for the machine to have: JACK is its audio server.

The script checks that nothing in the bundle names a file outside it and the system. CI checks
the bundled example the same way, with jank and the build moved away
(`.github/workflows/supercollider-sys.yml`).

A program compiled ahead of time has no jank compiler in it. One that serves a REPL (a cards
window you connect an editor to) evaluates code with jank's JIT, which needs jank's whole
toolchain, and isn't one to bundle. Make the program you give away a `-main` that does what it
does without a REPL.

The program and everything in the bundle are GPL-3.0-or-later (libscsynth runs in its process):
give its source, or an offer of it, to those you give the program to.

libsndfile here has no codecs from other libraries: it reads and writes WAV, AIFF, CAF and its
other own formats, but not FLAC, Ogg Vorbis, Opus or MP3, whose libraries would have to come
along.

## How it's built

`jank-build.bb` first builds libsndfile (`lib/libsndfile`, 1.2.2) as a static library,
position independent and with no external codecs, so that libscsynth, sclang and the DiskIO
plugin carry it in them. It then configures SuperCollider with the server and sclang only (no Qt, IDE,
supernova, Link or HID; `LIBSCSYNTH=ON`) and builds only `libscsynth`, the plugins and
`sclang`. SC's install step would also assemble SuperCollider.app on macOS. It copies the
library, the plugins, the headers, sclang and the class library into the output folder.

Three settings are for sclang:

- No readline: it's line editing for a person typing at a terminal, and sclang's input here is
  a pipe.
- On macOS, Foundation linked (`CMAKE_EXE_LINKER_FLAGS`): sclang uses it (`NSString`,
  `NSFileManager`), and only Qt brought it in.
- The libsndfile built here (`SNDFILE_INCLUDE_DIR`, `SNDFILE_LIBRARY`). With Homebrew's, CMake
  found `sndfile.h` in Homebrew's shared include folder, whose other headers then came first:
  sclang was compiled against Homebrew's yaml-cpp headers there, and linked to SuperCollider's
  own older yaml-cpp.

On macOS libscsynth is then renamed `@rpath/libscsynth.1.dylib` (`install_name_tool`) and signed
again, ad hoc: it's named by the folder it was built in otherwise, a temporary one. (CMake's
`CMAKE_INSTALL_NAME_DIR=@rpath` fails for it, "Attempting to use @rpath without
CMAKE_SHARED_LIBRARY_RUNTIME_C_FLAG being set".) libsndfile 1.2.2 is configured with
`CMAKE_POLICY_VERSION_MINIMUM=3.5`: it asks for CMake 3.1, whose compatibility CMake 4
removed.

jank-build runs the build in a sandbox, and three settings are there for it:

- On macOS the compilers and the SDK are given by their real paths. `/usr/bin/cc`, `c++` and
  `make` are shims that ask xcodebuild where the tools are, and xcodebuild can't start inside
  the sandbox. That's also why the build uses Ninja when it's installed: CMake's default
  Makefiles would run `make` through the same shim.
- ccache is off: it keeps its cache in the home folder, which the sandbox closes.
- The install prefix is in the build folder: on macOS each plugin is also copied into an app
  bundle under it as it's built.

The server is built optimized even for a debug build of the program (`RelWithDebInfo`), since
a debug server can't keep up with much audio.

`:verbatim-paths` lists what configuring and building reads from SuperCollider's tree, 83 MB
(the jar is 16 MB), the class library (2.7 MB) and libsndfile's sources.

## License

SuperCollider is GPL-3.0-or-later. A program that links `libscsynth` into its own process is a
combined work under the GPL when it's distributed; one that talks to a separate `scsynth` over
OSC isn't.
