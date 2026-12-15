#!/usr/bin/env python3
"""Summarize per-file times from a JankProve log ([jank-time] lines).

Writes target/file-times.csv and prints the slowest files. B0: every speed
change reports before/after numbers from this file.
"""
import re
import sys

log = sys.argv[1] if len(sys.argv) > 1 else "target/jankprove.log"
out = sys.argv[2] if len(sys.argv) > 2 else "target/file-times.csv"
rows = []
for line in open(log, errors="replace"):
    m = re.match(r"\[jank-time\] (\S+) (\d+)$", line.strip())
    if m:
        rows.append((m.group(1), int(m.group(2))))
with open(out, "w") as f:
    f.write("file,ms\n")
    for path, ms in rows:
        f.write(f"{path},{ms}\n")
total = sum(ms for _, ms in rows)
print(f"files={len(rows)} total={total / 1000:.1f}s")
for path, ms in sorted(rows, key=lambda r: -r[1])[:12]:
    print(f"  {ms / 1000:7.1f}s {100 * ms / max(total, 1):5.1f}%  {path}")
