#!/usr/bin/env bash
# Compiles jank2lean's own namespaces ahead of time, and prints the folder they are in.
#
#   compile-modules.sh JANK [JANK_RESOURCE_DIR]
#
# jank2lean.bridge runs this when it loads, with the running jank. jank compiles a function
# when it is first called, again in each process: without this, a process spends more time on
# jank2lean than on a proof. They are kept in ~/.cache/jank2lean by the contents of what they
# are compiled from, so only the first load after a change compiles. If they can't be
# compiled, it says so and prints nothing; jank then uses the sources, as always.
#
#   JANK2LEAN_CACHE         where to keep them
#   JANK2LEAN_FROM_SOURCE   set it to use the sources, e.g. while you change jank2lean
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
jank="${1:?usage: compile-modules.sh JANK [JANK_RESOURCE_DIR] [MODULE_PATH]}"
mod_path="${3:-}"
source "$here/compiler.sh"

[ -z "${JANK2LEAN_FROM_SOURCE:-}" ] || exit 0

# Resolve module path and cache-key inputs for BOTH layouts:
# 1. Monorepo development (`$here/src` + `$here/../src` exist on disk).
# 2. Installed / Clojars JAR dependency (`jank2lean-*.jar` + `jankifier-*.jar` on MODULE_PATH).
if [ -d "$here/src" ] && [ -d "$here/../src" ]; then
  compile_mod_path="$here/src:$here/../src"
  key="$({ find "$here/src" "$here/../src" -name '*.jank' | LC_ALL=C sort | tr '\n' '\0' | xargs -0 cat
           cat "$here"/*.hpp "$here/compile-modules.sh" "$here/compiler.sh"
           echo "$here $jank"; "$jank" print-binary-version; } | hash_all)"
else
  # Collect only jank2lean / jankifier jars (or fallback to all jars on mod_path) so
  # edits to a consumer project never invalidate jank2lean's shared AOT module cache.
  dep_entries=()
  jar_entries=()
  IFS=':' read -r -a _mp_parts <<< "$mod_path"
  for p in "${_mp_parts[@]}"; do
    [ -n "$p" ] || continue
    case "$p" in
      *.jar)
        jar_entries+=("$p")
        case "$(basename "$p")" in
          jank2lean-*.jar|jankifier-*.jar) dep_entries+=("$p") ;;
        esac
        ;;
    esac
  done
  if [ ${#dep_entries[@]} -eq 0 ]; then
    if [ ${#jar_entries[@]} -gt 0 ]; then
      dep_entries=("${jar_entries[@]}")
    elif [ -d "$here/src" ]; then
      dep_entries=("$here/src")
    else
      dep_entries=("$here")
    fi
  fi
  compile_mod_path="$(IFS=':'; echo "${dep_entries[*]}")"
  dump_dep_sources() {
    local p
    for p in "${dep_entries[@]}"; do
      if [ -f "$p" ]; then
        case "$p" in
          *.jar)
            # Hash sorted .jank entry contents (ignoring ZIP mtimes) so rebuilt
            # SNAPSHOT JARs with identical sources keep hitting the shared AOT cache.
            if command -v python3 >/dev/null 2>&1; then
              python3 - "$p" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as zf:
    for name in sorted(n for n in zf.namelist() if n.endswith(".jank")):
        sys.stdout.buffer.write(name.encode("utf-8") + b"\0" + zf.read(name) + b"\0")
PY
            else
              cat "$p"
            fi
            ;;
          *) cat "$p" ;;
        esac
      elif [ -d "$p" ]; then
        find "$p" -name '*.jank' | LC_ALL=C sort | tr '\n' '\0' | xargs -0 cat
      fi
    done
    cat "$here"/*.hpp "$here/compile-modules.sh" "$here/compiler.sh"
    echo "$jank"
    "$jank" print-binary-version
  }
  key="$(dump_dep_sources | hash_all)"
fi
out="$cache/modules-$key"

# One at a time: processes that prove in parallel all come here.
if [ ! -d "$out" ] && [ -z "${JANK2LEAN_LOCKED:-}" ]; then
  mkdir -p "$cache"
  exec env JANK2LEAN_LOCKED=1 perl -MFcntl=:flock -e '
    open(my $lock, ">", shift) or die "no lock: $!";
    flock($lock, LOCK_EX) or die "no lock: $!";
    my $rc = system(@ARGV); exit($rc == -1 ? 1 : $rc >> 8)' "$cache/modules.lock" bash "$0" "$@"
fi

compile() {
  local m folder
  # One process compiles all, by a namespace that needs them.
  mkdir "$tmp/all"
  { echo "(ns all-of-jank2lean (:require"
    for m in main nrepl repl ir isa llvm-ir bin-ingest bin-verify d2-cert stdlib posix hegel; do echo "  [jank2lean.$m]"; done
    echo "))"; } > "$tmp/all/all_of_jank2lean.jank"
  JANK2LEAN_FROM_SOURCE=1 "$jank" compile-module --output-target object -O0 \
    --module-path "$tmp/all:$compile_mod_path" --build-dir "$tmp/built" -I"$here" \
    all-of-jank2lean || return 1
  folder="$(echo "$tmp"/built/*)"
  rm "$folder/all_of_jank2lean.o"
  # jank links an object file in memory only when the process doesn't have what is in it, and
  # sometimes it can't: it can end up too far from what it uses. So a library has all.
  find_compiler "$jank" ${2:+"$2"}
  find "$folder" -name '*.o' -exec "$linker" "${base[@]}" -shared -o "$folder/modules.$ext" "${link[@]}" {} + || return 1
  mv "$folder" "$tmp/done"
}

if [ ! -d "$out" ]; then
  say "compiling itself (once, about a minute)"
  tmp="$(mktemp -d "$cache/build-XXXXXX")"
  trap 'rm -rf "$tmp"' EXIT
  # jank has crashed here once, and not when it was started again.
  again() { rm -rf "$tmp/all" "$tmp/built"; compile "$@"; }
  if ! (compile "$@" || again "$@") > "$tmp/log" 2>&1; then
    say "that didn't work (see $cache/modules.log); jank will compile what a proof uses, each time"
    mv -f "$tmp/log" "$cache/modules.log"
    rm -rf "$tmp/done"; mkdir "$tmp/done"
  fi
  mv "$tmp/done" "$out"
  # Some versions are enough.
  ls -dt "$cache"/modules-*/ | tail -n +6 | while read -r old; do rm -rf "$old"; done
fi

[ -f "$out/modules.$ext" ] || exit 0
# jank uses a compiled module when it isn't older than its source, and these are of what the
# sources say, however old they are.
find "$out" -name '*.o' -exec touch {} +
echo "$out/modules.$ext"
