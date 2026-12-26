#!/usr/bin/env bash
# Build an AddressSanitizer + UndefinedBehaviorSanitizer AOT binary for `raft` or `db`.
# Usage: tools/build-asan.sh <raft|db>
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="${1:?usage: build-asan.sh <raft|db>}"

case "$TARGET" in
  raft)
    PROJ_DIR="$ROOT/raft"
    MOD_PATH="src:../src"
    MAIN_NS="raft-main"
    OUT_BIN="$PROJ_DIR/target/raft-asan"
    ;;
  db)
    PROJ_DIR="$ROOT/db"
    MOD_PATH="src:../raft/src:../src"
    MAIN_NS="db-main"
    OUT_BIN="$PROJ_DIR/target/db-asan"
    ;;
  *)
    echo "Unknown target: $TARGET (expected raft or db)" >&2
    exit 1
    ;;
esac

JANK_BIN="$(which jank)"
JANK_REAL="$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$JANK_BIN")"
JANK_ROOT="$(dirname "$(dirname "$JANK_REAL")")"
JANK_LIB="$JANK_ROOT/lib/jank/0.1/lib"
JANK_INC="$JANK_ROOT/lib/jank/0.1/include"
CLANGXX="$JANK_ROOT/lib/jank/0.1/bin/clang++"
SDK="$(xcrun --show-sdk-path)"

WORK="$PROJ_DIR/target/_asan_build"
rm -rf "$WORK"
mkdir -p "$WORK/stage" "$WORK/cache" "$PROJ_DIR/target"

echo "[asan] 1/3 Generating C++ modules for $TARGET ($MAIN_NS)..."
(cd "$PROJ_DIR" && jank compile --module-path "$MOD_PATH" --output-target cpp \
  --target-dir "$WORK/stage" --build-dir "$WORK/cache" --name "${TARGET}-plain" \
  -l ssl -l crypto "$MAIN_NS" >/dev/null 2>&1)

CACHE_SUB=$(find "$WORK/cache" -mindepth 1 -maxdepth 1 -type d | head -n 1)
echo "[asan] 2/3 Generating ASan/UBSan entrypoint & compiling C++ modules with -fsanitize=address,undefined..."

ENTRY_CPP="$WORK/asan_entry.cpp"
python3 - "$CACHE_SUB" "$MAIN_NS" "$ENTRY_CPP" <<'PY'
import os, re, sys
cache_sub, main_ns, out_path = sys.argv[1], sys.argv[2], sys.argv[3]
mods = []
for root, _, files in os.walk(cache_sub):
    for f in sorted(files):
        if f.endswith(".cpp"):
            full = os.path.join(root, f)
            rel = os.path.relpath(full, cache_sub)[:-4]
            with open(full, "r", errors="ignore") as fh:
                txt = fh.read()
            m = re.search(r'extern "C" void (jank_load_[A-Za-z0-9_]+)\(\)', txt)
            if m:
                sym = m.group(1)
                mod_slash = rel
                mod_dot = rel.replace("/", ".").replace("_", "-")
                mods.append((full, sym, mod_slash, mod_dot))

main_sym = "jank_load_" + main_ns.replace(".", "_").replace("-", "_")
with open(out_path, "w") as out:
    out.write("#include <jank/c_api.h>\n\n")
    out.write('extern "C" void jank_load_clojure_core();\n')
    out.write('extern "C" void jank_load_clojure_string();\n')
    for _, sym, _, _ in mods:
        out.write(f'extern "C" void {sym}();\n')
    out.write("\nstatic int asan_run_main(int const argc, char const ** const argv) {\n")
    out.write("  jank_load_clojure_core();\n")
    out.write('  jank_module_register("clojure.string", &jank_load_clojure_string);\n')
    for _, sym, mod_slash, mod_dot in mods:
        out.write(f'  jank_module_register("{mod_dot}", &{sym});\n')
        if mod_slash != mod_dot:
            out.write(f'  jank_module_register("{mod_slash}", &{sym});\n')
    out.write(f"  {main_sym}();\n")
    out.write('  auto const apply_var = jank_var_intern_c("clojure.core", "apply");\n')
    out.write(f'  auto const main_var = jank_var_intern_c("{main_ns}", "-main");\n')
    out.write("  auto const args = jank_parse_command_line_args(argc, argv);\n")
    out.write("  jank_call2(jank_deref(apply_var), jank_deref(main_var), args);\n")
    out.write("  return 0;\n}\n\n")
    out.write("int main(int const argc, char const ** const argv) {\n")
    out.write("  return jank_init_static(argc, argv, true, &asan_run_main);\n}\n")
print(f"[asan] Registered {len(mods)} modules (entry: {main_sym})")
PY

COMPILE_FLAGS=(
  -isysroot "$SDK"
  -I "$JANK_INC"
  -I /opt/homebrew/include
  -std=gnu++20
  -femulated-tls
  -DGC_THREADS
  -DPOINTER_MASK=0x0000FFFFFFFFFFFF
  -DIMMER_HAS_LIBGC=1
  -DIMMER_TAGGED_NODE=0
  -DHAVE_CXX14=1
  -fwrapv
  -fPIC
  -fsanitize=address,undefined
  -fno-sanitize-address-use-after-scope
  -fno-omit-frame-pointer
  -O1 -g -w
)

OBJS=()
PIDS=()
IDX=0
for cpp in $(find "$CACHE_SUB" -name "*.cpp" | sort) "$ENTRY_CPP"; do
  IDX=$((IDX + 1))
  obj="$WORK/mod_${IDX}.o"
  OBJS+=("$obj")
  "$CLANGXX" "${COMPILE_FLAGS[@]}" -c "$cpp" -o "$obj" &
  PIDS+=($!)
  if [ "${#PIDS[@]}" -ge 6 ]; then
    wait "${PIDS[0]}"
    PIDS=("${PIDS[@]:1}")
  fi
done
for pid in "${PIDS[@]}"; do wait "$pid"; done

echo "[asan] 3/3 Linking $OUT_BIN..."
"$CLANGXX" "${OBJS[@]}" \
  -isysroot "$SDK" \
  -L "$JANK_LIB" -Wl,-rpath,"$JANK_LIB" \
  -L "$JANK_LIB/clang/23/lib/darwin" -Wl,-rpath,"$JANK_LIB/clang/23/lib/darwin" \
  -L /opt/homebrew/lib -Wl,-rpath,/opt/homebrew/lib \
  -Wl,-dead_strip \
  -fsanitize=address,undefined \
  -ljank-static-runtime -lssl -lcrypto -lm \
  -o "$OUT_BIN"
echo "[asan] Built $OUT_BIN successfully!"
