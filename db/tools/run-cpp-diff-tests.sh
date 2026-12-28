#!/usr/bin/env bash
# Runs differential tests comparing real C++ POSIX/OpenSSL wrappers
# (raft.durable, db.disk, raft.tcp, raft.tls) against their jank2lean defcpp-models.
set -euo pipefail
cd "$(dirname "$0")/.."

DIR=$(mktemp -d /tmp/jankifier-cpp-diff-XXXXXX)
cleanup() { rm -rf "$DIR"; }
trap cleanup EXIT

mkdir -p "$DIR/certs"
openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "$DIR/certs/ca.key" -out "$DIR/certs/ca.crt" \
  -days 1 -subj "/CN=DiffTestCA" >/dev/null 2>&1
openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "$DIR/certs/rogue-ca.key" -out "$DIR/certs/rogue-ca.crt" \
  -days 1 -subj "/CN=RogueCA" >/dev/null 2>&1

gen_cert() {
  local name="$1" ca_name="$2" san="${3:-}"
  openssl req -newkey rsa:2048 -nodes \
    -keyout "$DIR/certs/$name.key" -out "$DIR/certs/$name.csr" \
    -subj "/CN=localhost" >/dev/null 2>&1
  if [ -n "$san" ]; then
    printf "subjectAltName=%s\n" "$san" > "$DIR/certs/$name.ext"
    openssl x509 -req -in "$DIR/certs/$name.csr" \
      -CA "$DIR/certs/$ca_name.crt" -CAkey "$DIR/certs/$ca_name.key" -CAcreateserial \
      -extfile "$DIR/certs/$name.ext" \
      -out "$DIR/certs/$name.crt" -days 1 >/dev/null 2>&1
  else
    openssl x509 -req -in "$DIR/certs/$name.csr" \
      -CA "$DIR/certs/$ca_name.crt" -CAkey "$DIR/certs/$ca_name.key" -CAcreateserial \
      -out "$DIR/certs/$name.crt" -days 1 >/dev/null 2>&1
  fi
}

gen_cert v1 ca "IP:127.0.0.1,DNS:localhost"
gen_cert v2 ca "IP:127.0.0.1,DNS:localhost"
gen_cert san-wrong ca "DNS:wrong.local"
gen_cert rogue rogue-ca
printf "NOT-A-VALID-PEM-CERT\n" > "$DIR/certs/bad.crt"

if [ -n "${JANK_DISABLE_SANDBOX:-}" ]; then
  DIFF_TEST_DIR="$DIR" lein run --disable-sandbox -m jank2lean.main -- tools/cpp_wrapper_diff_test.jank
else
  DIFF_TEST_DIR="$DIR" lein prove tools/cpp_wrapper_diff_test.jank
fi
