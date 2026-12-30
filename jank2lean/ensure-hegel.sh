#!/usr/bin/env bash
# Ensures the pinned prebuilt libhegel shared library is cached locally and verified by sha256,
# then prints its absolute path to stdout.
#
#   JANK2LEAN_HEGEL_LIB   override path to an existing libhegel.{dylib,so}
#   JANK2LEAN_CACHE       base cache directory (default: $HOME/.cache/jank2lean)
set -euo pipefail

if [ -n "${JANK2LEAN_HEGEL_LIB:-}" ]; then
  if [ ! -f "$JANK2LEAN_HEGEL_LIB" ]; then
    echo "jank2lean.hegel: JANK2LEAN_HEGEL_LIB does not exist: $JANK2LEAN_HEGEL_LIB" >&2
    exit 1
  fi
  echo "$JANK2LEAN_HEGEL_LIB"
  exit 0
fi

VERSION="0.53.10"
BASE_URL="https://github.com/hegeldev/hegel/releases/download/libhegel/${VERSION}"

OS="$(uname -s)"
ARCH="$(uname -m)"

case "${OS}:${ARCH}" in
  Darwin:arm64|Darwin:aarch64)
    ASSET="libhegel-darwin-arm64.dylib"
    EXPECTED_SHA="40a60d84235526c590c0a3f6ca6a9ec4acea0d4048cb9be3b647608b23105bef"
    ;;
  Linux:x86_64|Linux:amd64)
    ASSET="libhegel-linux-amd64.so"
    EXPECTED_SHA="3170528582e6bd620a0a10b9fbb9d07e4942d21c3aaa22221b4924fddc8c26b1"
    ;;
  Linux:aarch64|Linux:arm64)
    ASSET="libhegel-linux-arm64.so"
    EXPECTED_SHA="b65a2fe647747850424b23b3b3de6393606786dc1570f7f57e7eae09ad7eb066"
    ;;
  *)
    echo "jank2lean.hegel: unsupported platform ${OS}/${ARCH} (set JANK2LEAN_HEGEL_LIB to override)" >&2
    exit 1
    ;;
esac

CACHE="${JANK2LEAN_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/jank2lean}"
DEST_DIR="${CACHE}/hegel/${VERSION}"
DEST="${DEST_DIR}/${ASSET}"

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

if [ -f "$DEST" ]; then
  if [ "$(sha256_of "$DEST")" = "$EXPECTED_SHA" ]; then
    echo "$DEST"
    exit 0
  fi
fi

# Serialize concurrent downloads across parallel test/proof shards.
if [ -z "${JANK2LEAN_HEGEL_LOCKED:-}" ]; then
  mkdir -p "$DEST_DIR"
  exec env JANK2LEAN_HEGEL_LOCKED=1 perl -MFcntl=:flock -e '
    open(my $lock, ">", shift) or die "no lock: $!";
    flock($lock, LOCK_EX) or die "no lock: $!";
    my $rc = system(@ARGV); exit($rc == -1 ? 1 : $rc >> 8)' "$DEST_DIR/download.lock" bash "$0" "$@"
fi

# Re-check after acquiring lock.
if [ -f "$DEST" ] && [ "$(sha256_of "$DEST")" = "$EXPECTED_SHA" ]; then
  echo "$DEST"
  exit 0
fi

mkdir -p "$DEST_DIR"
TMP="$(mktemp "${DEST_DIR}/${ASSET}.tmp.XXXXXX")"
trap 'rm -f "$TMP"' EXIT

echo "jank2lean.hegel: downloading ${ASSET} (libhegel ${VERSION}, once)" >&2
curl --retry 5 --retry-delay 3 --retry-all-errors -fsSL "${BASE_URL}/${ASSET}" -o "$TMP"

ACTUAL_SHA="$(sha256_of "$TMP")"
if [ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]; then
  echo "jank2lean.hegel: sha256 mismatch for ${ASSET}: expected ${EXPECTED_SHA}, got ${ACTUAL_SHA}" >&2
  exit 1
fi

chmod 755 "$TMP"
mv -f "$TMP" "$DEST"
echo "$DEST"
