#!/usr/bin/env python3
"""Summarize timings from a prove-all log.

[jank-time] <file> <ms>                 one per manifest file (jank2lean.main)
[check-time] <ns> <ctx> <ms> <status> <bytes>   one per fresh check (runtime.jank)

A check line is attributed to the next result label (`label: ...`) in the log,
which is the println of that check's result. Writes target/file-times.csv and
target/check-times.csv and prints the slowest files and checks. B0: speed work
reports before/after numbers from these files.
"""
import re
import sys

log = sys.argv[1] if len(sys.argv) > 1 else "target/jankprove.log"
outdir = sys.argv[2] if len(sys.argv) > 2 else "target"
LABEL = re.compile(r"^([a-z][a-z0-9]*(?:-[\w.?!*+<>=']+)+):")
files, checks, pending = [], [], []
current_file = None
for line in open(log, errors="replace"):
    line = line.rstrip("\n")
    m = re.match(r"\[jank-time\] (\S+) (\d+)$", line)
    if m:
        files.append((m.group(1), int(m.group(2))))
        for c in pending:
            checks.append(c + ("?",))
        pending = []
        continue
    m = re.match(r"jank_eval_file_c (\S+)", line)
    if m:
        current_file = m.group(1)
        continue
    m = re.match(r"\[check-time\] (\S+) (\S+) (\d+) (\S+) (\d+)", line)
    if m:
        pending.append((m.group(1), m.group(2), int(m.group(3)), m.group(4),
                        int(m.group(5)), current_file or "?"))
        continue
    m = LABEL.match(line)
    if m and pending:
        for c in pending:
            checks.append(c + (m.group(1),))
        pending = []
for c in pending:
    checks.append(c + ("?",))

with open(f"{outdir}/file-times.csv", "w") as f:
    f.write("file,ms\n")
    for path, ms in files:
        f.write(f"{path},{ms}\n")
with open(f"{outdir}/check-times.csv", "w") as f:
    f.write("label,ns,ctx,ms,status,source_bytes,file\n")
    for ns, ctx, ms, st, size, fl, label in checks:
        f.write(f"{label},{ns},{ctx},{ms},{st},{size},{fl}\n")

total = sum(ms for _, ms in files)
ctotal = sum(c[2] for c in checks)
print(f"files={len(files)} total={total / 1000:.1f}s  "
      f"fresh-checks={len(checks)} check-time={ctotal / 1000:.1f}s")
for path, ms in sorted(files, key=lambda r: -r[1])[:10]:
    print(f"  {ms / 1000:7.1f}s {100 * ms / max(total, 1):5.1f}%  {path}")
print("slowest checks:")
for ns, ctx, ms, st, size, fl, label in sorted(checks, key=lambda c: -c[2])[:10]:
    print(f"  {ms / 1000:7.1f}s {st:5} {size:7}B  {label}")
