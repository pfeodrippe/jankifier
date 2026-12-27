#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Pack raft/workload/src + determinismo-macos/sdk/clojure into a standalone executable
# that runs on both macOS (host --describe / --check) and ARM64 Linux HVF guests.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SDK="${DETERMINISMO_SDK:-/Users/pfeodrippe/dev/determinismo-macos/sdk/clojure}"
PACKER="${DET_PROGRAM_PACK:-$(find /Users/pfeodrippe/dev/determinismo-workloads-raft/.zig-cache -name det-program-pack -type f 2>/dev/null | head -n 1)}"
if [ -z "${PACKER:-}" ] || [ ! -x "$PACKER" ]; then
  echo "error: det-program-pack not found (build with zig build in determinismo-workloads-raft)" >&2
  exit 1
fi
mkdir -p "$ROOT/raft/target"
"$PACKER" "$ROOT/raft/target/raft-workload" clojure raft-workload "$ROOT/raft/workload/src" "$SDK"
chmod +x "$ROOT/raft/target/raft-workload"
echo "packed: $ROOT/raft/target/raft-workload"
