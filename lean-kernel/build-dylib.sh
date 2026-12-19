#!/usr/bin/env bash
set -euo pipefail
J="${JANK_DIR:-/Users/pfeodrippe/dev/jank/compiler+runtime}"
L="${LEAN_DIR:-/Users/pfeodrippe/dev/lean4/build/release/stage1}"
SRC="${LEAN_SRC_DIR:-/Users/pfeodrippe/dev/lean4/src}"
LLVM_PREFIX="${LLVM_PREFIX:-/opt/homebrew/opt/llvm}"
LLVM_CELLAR="${LLVM_CELLAR:-/opt/homebrew/Cellar/llvm/23.1.7_1}"
HOMEBREW_PREFIX="${HOMEBREW_PREFIX:-/opt/homebrew}"
SDKROOT="${SDKROOT:-$(xcrun --show-sdk-path 2>/dev/null || echo /Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX15.1.sdk)}"
CORE_OBJS=($(find "$J/build/CMakeFiles/jank_exe_phase_2.dir/core-libs" -name '*.o'))
"$LLVM_PREFIX/bin/clang++" -std=gnu++20 -O2 -shared \
  -DJANK_DIR_STR="\"$J\"" -DLEAN_KERNEL_DIR_STR="\"$PWD\"" \
  -D__STDC_CONSTANT_MACROS -D__STDC_FORMAT_MACROS -D__STDC_LIMIT_MACROS -DGC_THREADS -DPOINTER_MASK=0x0000FFFFFFFFFFFF -DIMMER_HAS_LIBGC=1 -DIMMER_TAGGED_NODE=0 -DHAVE_CXX14=1 -DCPPINTEROP_USE_REPL -DFOLLY_HAVE_JEMALLOC=0 -DFOLLY_HAVE_TCMALLOC=0 -DFOLLY_ASSUME_NO_JEMALLOC=1 -DFOLLY_ASSUME_NO_TCMALLOC=1 \
  -I"$J/build" -I"$J" -I"$L/include" -I"$SRC" -I"$PWD" \
  -isystem "$LLVM_CELLAR/include" -isystem "$J/include/cpp" -isystem "$J/third-party/bdwgc/include" -isystem "$J/third-party/folly" -isystem "$J/third-party/immer" -isystem "$J/third-party/cpptrace/include" -isystem "$J/third-party/boost-preprocessor/include" -isystem "$J/third-party/boost-multiprecision/include" -isystem "$J/third-party/boost-process/include" -isystem "$J/third-party/stduuid/include" -isystem "$J/third-party/json/include" -isystem "$J/third-party/isocline/include" -isystem "$HOMEBREW_PREFIX/include" -isystem "$J/build/third-party/cpptrace/include" \
  jank_embed.cpp kernel.cpp -o libjank_embed.dylib \
  -Wl,-install_name,@rpath/libjank_embed.dylib -Wl,-export_dynamic \
  -L"$LLVM_CELLAR/lib" -lclang \
  -L"$LLVM_PREFIX/lib" -Wl,-rpath,"$LLVM_PREFIX/lib" -Wl,-rpath,"$LLVM_CELLAR/lib" \
  -L"$L/lib/lean" -lleanshared -Wl,-rpath,"$L/lib/lean" \
  -Wl,-force_load "$J/build/libjank-dynamic-runtime-phase-1.a" \
  "$LLVM_CELLAR/lib/libclang-cpp.23.1.dylib" \
  "$J/build/third-party/isocline/libisocline.a" \
  "$SDKROOT/usr/lib/libz.tbd" \
  "$J/build/libjank-phase-2.a" \
  "$LLVM_CELLAR/lib/libLLVM.23.1.dylib" \
  "${CORE_OBJS[@]}"

# Compile the Lean-side check host used by the runners.
LEAN_PATH="$PWD" "$L/bin/lean" -o "$PWD/JankHost.olean" "$PWD/JankHost.lean"
