#!/usr/bin/env bash
# Assemble Clojars-ready JARs for io.github.jankifier/raft-0.1.0
# (runtime library with zero Lean dependency + optional raft-proofs JAR).
set -euo pipefail
PKG_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$PKG_DIR/../.." && pwd)"
VERSION="0.1.0"
STAGE="$PKG_DIR/target/stage"
STAGE_PROOFS="$PKG_DIR/target/stage-proofs"
OUT="$PKG_DIR/target/raft-$VERSION.jar"
OUT_PROOFS="$PKG_DIR/target/raft-proofs-$VERSION.jar"

rm -rf "$STAGE" "$STAGE_PROOFS" "$OUT" "$OUT_PROOFS"
mkdir -p "$STAGE/raft" "$STAGE/META-INF/maven/io.github.jankifier/raft" \
         "$STAGE_PROOFS/raft/proof"

cp "$ROOT/src/raft/"*.jank "$STAGE/raft/"
cp "$PKG_DIR/pom.xml" "$STAGE/META-INF/maven/io.github.jankifier/raft/pom.xml"
cat > "$STAGE/META-INF/maven/io.github.jankifier/raft/pom.properties" <<EOF
version=$VERSION
groupId=io.github.jankifier
artifactId=raft
EOF

cp "$ROOT/src/raft/proof/"*.jank "$STAGE_PROOFS/raft/proof/"

python3 - "$STAGE" "$OUT" "$STAGE_PROOFS" "$OUT_PROOFS" <<'PY'
import os, sys, zipfile
for stage, out in [(sys.argv[1], sys.argv[2]), (sys.argv[3], sys.argv[4])]:
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as zf:
        for base, _, files in os.walk(stage):
            for fn in sorted(files):
                full = os.path.join(base, fn)
                zf.write(full, os.path.relpath(full, stage))
    print(f"built {out} ({os.path.getsize(out)} bytes)")
PY
