#!/usr/bin/env bash
# Assemble a Clojars-ready JAR for io.github.jankifier/jank2lean-0.1.0.
set -euo pipefail
PKG_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$PKG_DIR/../.." && pwd)"
VERSION="0.1.0"
STAGE="$PKG_DIR/target/stage"
OUT="$PKG_DIR/target/jank2lean-$VERSION.jar"

rm -rf "$STAGE" "$OUT"
mkdir -p "$STAGE/jank2lean" "$STAGE/lean" "$STAGE/native/tools" \
         "$STAGE/META-INF/maven/io.github.jankifier/jank2lean"

cp "$ROOT/src/jank2lean.jank" "$STAGE/"
cp "$ROOT/src/jank2lean/"*.jank "$STAGE/jank2lean/"
cp "$ROOT/src/lean/"*.jank "$STAGE/lean/"
cp "$ROOT/JankHost.lean" "$ROOT/build-dylib.sh" "$STAGE/native/"
cp "$ROOT/tools/JankTry.lean" "$ROOT/tools/prove.sh" "$STAGE/native/tools/"
cp "$PKG_DIR/pom.xml" "$STAGE/META-INF/maven/io.github.jankifier/jank2lean/pom.xml"
cat > "$STAGE/META-INF/maven/io.github.jankifier/jank2lean/pom.properties" <<EOF
version=$VERSION
groupId=io.github.jankifier
artifactId=jank2lean
EOF

python3 - "$STAGE" "$OUT" <<'PY'
import os, sys, zipfile
stage, out = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as zf:
    for base, _, files in os.walk(stage):
        for fn in sorted(files):
            full = os.path.join(base, fn)
            zf.write(full, os.path.relpath(full, stage))
print(f"built {out} ({os.path.getsize(out)} bytes)")
PY
