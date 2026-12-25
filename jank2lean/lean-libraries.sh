#!/usr/bin/env bash
# Builds modules of the Lean libraries that a project's proofs use, and prints where Lean
# finds them (a LEAN_PATH).
#
#   lean-libraries.sh PROJECT/lean [MODULE...]
#
# PROJECT/lean/lakefile.toml names the libraries, as in every Lean project, and the
# :imports of a deflean the modules. jank2lean.host runs this. The first time, Lake
# downloads the libraries; later runs only look whether everything is there.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
dir="${1:?usage: lean-libraries.sh PROJECT/lean [MODULE...]}"
shift
say() { echo "jank2lean: $*" >&2; }
die() { say "$*"; exit 1; }

toolchain="$(tr -d '[:space:]' < "$here/lean-toolchain")"
cd "$dir"
[ "$(tr -d '[:space:]' < lean-toolchain 2> /dev/null || true)" = "$toolchain" ] ||
  die "$dir/lean-toolchain has to say $toolchain, the Lean of jank2lean"
name="${toolchain//\//--}"
lean="${LEAN_SYSROOT:-${ELAN_HOME:-$HOME/.elan}/toolchains/${name//:/---}}"
lake="$lean/bin/lake"
[ -x "$lake" ] || die "no Lake in $lean"
export PATH="$lean/bin:$PATH"

# One at a time: processes that prove in parallel all come here.
mkdir -p .lake
locked() {
  perl -MFcntl=:flock -e '
    open(my $lock, ">", ".lake/jank2lean.lock") or die "no lock: $!";
    flock($lock, LOCK_EX) or die "no lock: $!";
    my $rc = system(@ARGV); exit($rc == -1 ? 1 : $rc >> 8)' "$@"
}

# Lean comes with its own modules (Std...) built.
modules=()
for module in "$@"; do
  [ -f "$lean/lib/lean/${module//.//}.olean" ] || modules+=("$module")
done
if [ ${#modules[@]} -gt 0 ] && ! locked "$lake" build --no-build "${modules[@]}" > /dev/null 2>&1; then
  say "building ${modules[*]}"
  locked "$lake" build "${modules[@]}" >&2 || die "Lake couldn't build ${modules[*]}"
fi
locked "$lake" env printenv LEAN_PATH
