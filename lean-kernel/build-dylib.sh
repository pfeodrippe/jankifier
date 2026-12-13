#!/usr/bin/env bash
set -euo pipefail
J=/Users/pfeodrippe/dev/jank/compiler+runtime
L=/Users/pfeodrippe/dev/lean4/build/release/stage1
SRC=/Users/pfeodrippe/dev/lean4/src
CORE_OBJS=($(find "$J/build/CMakeFiles/jank_exe_phase_2.dir/core-libs" -name '*.o'))
/opt/homebrew/opt/llvm/bin/clang++ -std=gnu++20 -O2 -shared \
  -D__STDC_CONSTANT_MACROS -D__STDC_FORMAT_MACROS -D__STDC_LIMIT_MACROS -DGC_THREADS -DPOINTER_MASK=0x0000FFFFFFFFFFFF -DIMMER_HAS_LIBGC=1 -DIMMER_TAGGED_NODE=0 -DHAVE_CXX14=1 -DCPPINTEROP_USE_REPL -DFOLLY_HAVE_JEMALLOC=0 -DFOLLY_HAVE_TCMALLOC=0 -DFOLLY_ASSUME_NO_JEMALLOC=1 -DFOLLY_ASSUME_NO_TCMALLOC=1 \
  -I"$J/build" -I"$J" -I"$L/include" -I"$SRC" -I"$PWD" \
  -isystem /opt/homebrew/Cellar/llvm/23.1.7_1/include -isystem "$J/include/cpp" -isystem "$J/third-party/bdwgc/include" -isystem "$J/third-party/folly" -isystem "$J/third-party/immer" -isystem "$J/third-party/cpptrace/include" -isystem "$J/third-party/boost-preprocessor/include" -isystem "$J/third-party/boost-multiprecision/include" -isystem "$J/third-party/boost-process/include" -isystem "$J/third-party/stduuid/include" -isystem "$J/third-party/json/include" -isystem "$J/third-party/isocline/include" -isystem /opt/homebrew/include -isystem "$J/build/third-party/cpptrace/include" \
  jank_embed.cpp kernel.cpp -o libjank_embed.dylib \
  -Wl,-install_name,@rpath/libjank_embed.dylib -Wl,-export_dynamic \
  -L/opt/homebrew/Cellar/llvm/23.1.7_1/lib -lclang \
  -L/opt/homebrew/opt/llvm/lib -Wl,-rpath,/opt/homebrew/opt/llvm/lib -Wl,-rpath,/opt/homebrew/Cellar/llvm/23.1.7_1/lib \
  -L"$L/lib/lean" -lleanshared -Wl,-rpath,"$L/lib/lean" \
  -Wl,-force_load "$J/build/libjank-dynamic-runtime-phase-1.a" \
  /opt/homebrew/Cellar/llvm/23.1.7_1/lib/libclang-cpp.23.1.dylib \
  "$J/build/third-party/isocline/libisocline.a" \
  /Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX15.1.sdk/usr/lib/libz.tbd \
  "$J/build/libjank-phase-2.a" \
  /opt/homebrew/Cellar/llvm/23.1.7_1/lib/libLLVM.23.1.dylib \
  "${CORE_OBJS[@]}"

# Compile the Lean-side check host used by the runners.
"$L/bin/lean" -o "$PWD/JankHost.olean" "$PWD/JankHost.lean"
