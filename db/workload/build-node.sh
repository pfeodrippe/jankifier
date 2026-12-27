#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Build ARM64 Linux db-node (with trace-pc-guard coverage + libvoidstar.so) via Podman.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$ROOT/db/workload"
podman run --rm \
  -v raft-jank-build:/build \
  -v "$ROOT:/project:ro" \
  -v "$OUT:/out" \
  localhost/raft-jank-tools:latest bash -euo pipefail -c '
    export LC_ALL=C.UTF-8
    jank=/build/jank/compiler+runtime
    cp /build/voidstar/libvoidstar.so /usr/lib/
    cp /build/voidstar/libvoidstar.so /out/libvoidstar.so
    export JANK_EXTRA_FLAGS="-fsanitize-coverage=trace-pc-guard -fno-sanitize-link-runtime -L/build/voidstar -lvoidstar"
    target=$(mktemp -d)
    cd "$target"
    "$jank/build/jank" -O 1 --runtime static \
      --module-path /project/db/src:/project/raft/src:/project/src \
      --target-dir "$target" --name db-node \
      -I /project/raft/src -l ssl -l crypto compile db-main
    cp db-node /out/db-node
    ldd /out/db-node
    echo "db-node: done"
  '
file "$OUT/db-node" "$OUT/libvoidstar.so"
