# What build-bridge.sh and compile-modules.sh share; they source it.

say() { echo "jank2lean: $*" >&2; }
die() { say "$*"; exit 1; }

hash_all() { if command -v sha256sum > /dev/null; then sha256sum; else shasum -a 256; fi | cut -c1-24; }

# Where both keep what they build.
cache="${JANK2LEAN_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/jank2lean}"
case "$(uname)" in Darwin) ext=dylib ;; *) ext=so ;; esac

# find_compiler JANK [JANK_RESOURCE_DIR] sets, for a library that uses jank:
#   clang, flags    jank's compiler, and its flags for its headers
#   linker, link    what links, and with what
#   base            the flags of every step
find_compiler() {
  local jank="$1" cflags words w i l abi runtime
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

  base=(-w -fPIC)
  link=()
  linker="$clang"
  if [ "$ext" = dylib ]; then
    base+=(-isysroot "$(xcrun --show-sdk-path)")
    # Apple's linker: dyld fills the terminal with warnings when jank's clang starts it.
    linker="$(xcrun -f clang++)"
    link+=(-undefined dynamic_lookup)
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
}
