#!/usr/bin/env bash
# Live Mach-O 64-bit (ARM64), ELF 64-bit (x86-64 & AArch64), LLVM `.ll` IR, and
# `cpp/raw` compilation verifier powered by `jank2lean`'s generic built-in
# `jank2lean.bin-verify` library (zero Python, zero regex scraping).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT/db"
exec lein prove ../tools/verify_workspace_binaries.jank
