#!/usr/bin/env bash
# Builds the bridge between jank and Lean, and prints the library's path.
#
#   build-bridge.sh JANK [JANK_RESOURCE_DIR]
#
# jank2lean.host runs this when it loads, with the running jank; it can also be
# run by hand. The library (kernel.cpp, and JankHost.lean compiled to native
# code) is built with jank's own clang against the Lean of `lean-toolchain`, and
# kept in ~/.cache/jank2lean by the contents of everything it is built from, so
# only the first load after a change builds.
#
#   LEAN_SYSROOT      use this Lean instead of elan's
#   LIBCLANG          the libclang library to link, if it isn't found
#   JANK2LEAN_CACHE   where to keep the built libraries
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
jank="${1:?usage: build-bridge.sh JANK [JANK_RESOURCE_DIR]}"
source "$here/compiler.sh"

# Lean, by the version in lean-toolchain. elan keeps leanprover/lean4:v4.35.0 in
# toolchains/leanprover--lean4---v4.35.0.
toolchain="$(tr -d '[:space:]' < "$here/lean-toolchain")"
if [ -n "${LEAN_SYSROOT:-}" ]; then
  lean="$LEAN_SYSROOT"
else
  dir="${toolchain//\//--}"
  lean="${ELAN_HOME:-$HOME/.elan}/toolchains/${dir//:/---}"
  if [ ! -x "$lean/bin/lean" ]; then
    elan="$(command -v elan || true)"
    [ -n "$elan" ] || elan="${ELAN_HOME:-$HOME/.elan}/bin/elan"
    [ -x "$elan" ] || die "proofs need Lean ($toolchain). Install elan (https://lean-lang.org/install), then try again."
    say "installing $toolchain with elan (once)"
    "$elan" toolchain install "$toolchain" >&2
  fi
fi
[ -x "$lean/bin/lean" ] || die "no Lean in $lean"

key="$({ cat "$here/kernel.cpp" "$here/jank_kernel.hpp" "$here/JankHost.lean" "$here/build-bridge.sh" \
             "$here/compiler.sh"
         echo "$lean" "$jank" "${LIBCLANG:-}"; "$lean/bin/lean" --version; "$jank" print-binary-version; } | hash_all)"
lib="$cache/$key/libjank2lean.$ext"
if [ -f "$lib" ]; then echo "$lib"; exit 0; fi

say "building the bridge to Lean (once)"

find_compiler "$jank" ${2:+"$2"}

# libclang (the C API: kernel.cpp reads cpp/raw's structs with it). Any recent
# one works. On macOS, Apple's: Homebrew's needs an LLVM that isn't jank's.
if [ -n "${LIBCLANG:-}" ]; then
  libclang="$LIBCLANG"
elif [ "$ext" = dylib ]; then
  for d in /Library/Developer/CommandLineTools "$(xcode-select -p 2> /dev/null)/Toolchains/XcodeDefault.xctoolchain"; do
    libclang="$d/usr/lib/libclang.dylib"
    [ -f "$libclang" ] && break
  done
  [ -f "$libclang" ] || die "can't find libclang: install the Command Line Tools (xcode-select --install), or set LIBCLANG"
else
  libclang="$(ls -d /usr/lib/llvm-*/lib/libclang.so* /usr/lib/*/libclang-*.so* /usr/lib64/libclang.so* 2> /dev/null | grep -v libclang-cpp | sort -V | tail -1 || true)"
  [ -n "$libclang" ] || die "can't find libclang: install it (apt install libclang1), or set LIBCLANG"
  libclang_inc="$(dirname "$libclang")/../include"
  [ -d "$libclang_inc/clang-c" ] && flags+=(-I"$libclang_inc")
fi

mkdir -p "$cache"
tmp="$(mktemp -d "$cache/build-XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
leanlibs=()
for l in "$lean"/lib/lean/libleanshared*."$ext" "$lean"/lib/lean/libInit_shared."$ext"; do
  [ -f "$l" ] && leanlibs+=("$l")
done

(cd "$here" && "$lean/bin/lean" -c "$tmp/JankHost.c" JankHost.lean) >&2
"$clang" "${base[@]}" "${flags[@]}" -O2 -I"$lean/include" -I"$here" \
  "-DJANK2LEAN_LEAN_SYSROOT=\"$lean\"" -c "$here/kernel.cpp" -o "$tmp/kernel.o" >&2 &
cxx=$!
"$clang" -x c "${base[@]}" -O2 -I"$lean/include" -c "$tmp/JankHost.c" -o "$tmp/JankHost.o" >&2
wait $cxx
[ "$ext" = so ] || link+=(-Wl,-install_name,@rpath/libjank2lean.dylib)
"$linker" "${base[@]}" -shared "$tmp/kernel.o" "$tmp/JankHost.o" -o "$tmp/libjank2lean.$ext" \
  "${link[@]}" "$libclang" -Wl,-rpath,"$(dirname "$libclang")" \
  "${leanlibs[@]}" -Wl,-rpath,"$lean/lib/lean" >&2

mkdir -p "$cache/$key"
mv -f "$tmp/libjank2lean.$ext" "$lib"
echo "$lib"
