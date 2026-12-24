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
say() { echo "jank2lean: $*" >&2; }
die() { say "$*"; exit 1; }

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

hash_all() { if command -v sha256sum > /dev/null; then sha256sum; else shasum -a 256; fi | cut -c1-24; }
key="$({ cat "$here/kernel.cpp" "$here/jank_kernel.hpp" "$here/JankHost.lean" "$here/build-bridge.sh"
         echo "$lean" "$jank" "${LIBCLANG:-}"; "$lean/bin/lean" --version; "$jank" print-binary-version; } | hash_all)"
cache="${JANK2LEAN_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/jank2lean}"
case "$(uname)" in Darwin) ext=dylib ;; *) ext=so ;; esac
lib="$cache/$key/libjank2lean.$ext"
if [ -f "$lib" ]; then echo "$lib"; exit 0; fi

say "building the bridge to Lean (once)"

# jank's flags for C++ that uses its headers, without its include folders that
# don't exist here (the ones of the machine it was built on) and its own macros.
cflags="$("$jank" print-cflags)"
resources="${2:-$(dirname "$jank")/../lib/jank/0.1}"
clang="$resources/bin/clang++"
if [ ! -x "$clang" ]; then
  clang="$(sed -n 's/.*-DJANK_CLANG_PATH="\([^"]*\)".*/\1/p' <<< "$cflags")"
fi
[ -x "$clang" ] || die "can't find jank's clang++ (looked in $resources/bin)"
flags=()
set -f; words=($cflags); set +f
for ((i = 0; i < ${#words[@]}; i++)); do
  w="${words[i]}"
  case "$w" in
    -I|-isystem) i=$((i + 1)); [ -d "${words[i]}" ] && flags+=("$w" "${words[i]}") ;;
    -I*) [ -d "${w#-I}" ] && flags+=("$w") ;;
    -isystem*) [ -d "${w#-isystem}" ] && flags+=("$w") ;;
    -DJANK_*|-DNDEBUG) ;;
    -D*|-std=gnu*|-femulated-tls|-fwrapv|-fno-stack-protector) flags+=("$w") ;;
  esac
done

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
fi

mkdir -p "$cache"
tmp="$(mktemp -d "$cache/build-XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
base=(-w -fPIC)
link=()
linker="$clang"
if [ "$ext" = dylib ]; then
  base+=(-isysroot "$(xcrun --show-sdk-path)")
  # Apple's linker: dyld fills the terminal with warnings when jank's clang starts it.
  linker="$(xcrun -f clang++)"
  link+=(-Wl,-install_name,@rpath/libjank2lean.dylib -undefined dynamic_lookup)
  # jank's C++ runtime, not the system's: an exception thrown with one isn't caught
  # with the other, and ends the process when it unwinds through both. It comes with
  # jank, or is the one that a jank built from source is linked to.
  if [ -f "$resources/lib/libc++.1.0.dylib" ]; then
    link+=(-nostdlib++ "$resources/lib/libc++.1.0.dylib" "$resources/lib/libc++abi.1.0.dylib"
           "$resources/lib/libunwind.1.0.dylib"
           -Wl,-rpath,"$(cd "$resources/lib" && pwd)")
  else
    runtime=($(otool -L "$jank" 2> /dev/null | awk '$1 ~ /^\/.*\/lib(c\+\+|c\+\+abi|unwind)\.[^\/]*$/ && $1 !~ /^\/usr\/lib\// { print $1 }'))
    if [ "${#runtime[@]}" -gt 0 ]; then
      link+=(-nostdlib++)
      for l in "${runtime[@]}"; do
        link+=("$l")
        abi="$(dirname "$l")/libc++abi.1.dylib"
        case "$l" in */libc++.*) [ -f "$abi" ] && link+=("$abi") ;; esac
      done
    fi
  fi
fi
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
"$linker" "${base[@]}" -shared "$tmp/kernel.o" "$tmp/JankHost.o" -o "$tmp/libjank2lean.$ext" \
  "${link[@]}" "$libclang" -Wl,-rpath,"$(dirname "$libclang")" \
  "${leanlibs[@]}" -Wl,-rpath,"$lean/lib/lean" >&2

mkdir -p "$cache/$key"
mv -f "$tmp/libjank2lean.$ext" "$lib"
echo "$lib"
