#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Pack db/workload/src + determinismo-macos/sdk/clojure into a standalone executable
# that runs on both macOS (host --describe / --check / Elle) and ARM64 Linux HVF guests.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SDK="${DETERMINISMO_SDK:-/Users/pfeodrippe/dev/determinismo-macos/sdk/clojure}"
PACKER="${DET_PROGRAM_PACK:-$(find /Users/pfeodrippe/dev/determinismo-workloads-raft/.zig-cache -name det-program-pack -type f 2>/dev/null | head -n 1)}"
if [ -z "${PACKER:-}" ] || [ ! -x "$PACKER" ]; then
  echo "error: det-program-pack not found (build with zig build in determinismo-workloads-raft)" >&2
  exit 1
fi
cp "$ROOT/raft/workload/src/raft_bin.clj" "$ROOT/db/workload/src/raft_bin.clj"
mkdir -p "$ROOT/db/target"
"$PACKER" "$ROOT/db/target/db-workload" clojure db-workload "$ROOT/db/workload/src" "$SDK"
chmod +x "$ROOT/db/target/db-workload"
echo "packed: $ROOT/db/target/db-workload"
