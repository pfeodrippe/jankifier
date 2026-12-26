#!/usr/bin/env bash
# make-certificates.sh DIR: certificates to try the database out with encrypted links, for 30
# days: one authority for nodes, one for clients, and one certificate of each (it needs `openssl`).
#   a node:   DB_TLS_CERT=DIR/node.crt DB_TLS_KEY=DIR/node.key DB_TLS_CA=DIR/nodes-ca.crt
#             DB_TLS_CLIENT_CA=DIR/clients-ca.crt
#   a client: DB_TLS_CERT=DIR/client.crt DB_TLS_KEY=DIR/client.key DB_TLS_CA=DIR/nodes-ca.crt
set -euo pipefail
umask 077
mkdir -p "$1"; cd "$1"
for who in node client; do
  openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=${who}s" -keyout "${who}s-ca.key" -out "${who}s-ca.crt" 2> /dev/null
  openssl req -newkey rsa:2048 -nodes -subj "/CN=$who" -keyout "$who.key" -out "$who.csr" 2> /dev/null
  openssl x509 -req -in "$who.csr" -CA "${who}s-ca.crt" -CAkey "${who}s-ca.key" -CAcreateserial -days 30 -out "$who.crt" 2> /dev/null
  rm "$who.csr"
done
