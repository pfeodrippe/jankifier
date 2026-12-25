#!/usr/bin/env python3
"""Judge a prove-all log.

`@check ns` prints a line for each theorem and search of the namespace, which says itself what it
expects: `[check] ns/name :ok as expected`. Any other ending fails the run, and so does an `@check`
that didn't get to its end.

Tests that print are compared with tools/expected-status.txt.

Every check prints `label: <result>`, where <result> is `:ok`, `:error`, or a
map containing `:status :ok|:error` (possibly spanning several lines when
diagnostics are multi-line). Each label must appear in the expectations file
with one of:

  ok      must be :ok
  error   must be :error (a negative test or a mutant)
  xfail   should be :ok but is a known failure; reported, not fatal.
          If it starts passing, the run fails until the line is changed to `ok`.

Usage: check_results.py LOG [EXPECTED] [--write]
  --write  rewrite EXPECTED from LOG (keeps existing xfail lines and reasons).
Exit status 1 on any mismatch, missing label, or unknown label.
"""

import re
import sys
from pathlib import Path

LABEL = re.compile(r"^([A-Za-z0-9][\w.\-/?!*+<>=']*):\s(.*)$")
STATUS = re.compile(r":status :(ok|error)\b")
# Printed-value labels are kebab-case (raft-chaos-sent); this keeps continuation
# lines of multi-line Lean messages ("Hint: ...", "Note: ...") out.
VALUE_LABEL = re.compile(r"^[a-z][a-z0-9]*(-[\w.?!*+<>=']+)+$")


# Every check prints one such line. What isn't "as expected" is a failure, whatever its
# reason looks like: "but expected :ok, reason the search did not run in Lean".
CHECK = re.compile(r"^\[check\] (\S+) (\S+) (.*)$", re.M)
# A file that couldn't be loaded, too: the theorems behind the error were never checked.
ENTRY_THREW = re.compile(r"^jank error in .*$", re.M)


def parse_log(text):
    """Returns (results, values): results are (label, status) of proof checks;
    values are (label, printed value) of every other `label: value` line."""
    results = []  # (label, status)
    values = []  # (label, value)
    current = None  # [label, buffered text]

    def flush():
        if current is None:
            return
        m = STATUS.search(current[1])
        if m:
            results.append((current[0], m.group(1)))
        elif VALUE_LABEL.match(current[0]):
            # A map that a test printed, not the outcome of a check.
            values.append((current[0], current[1].splitlines()[0]))

    for line in text.splitlines():
        m = LABEL.match(line)
        if m:
            rest = m.group(2).strip()
            if rest in (":ok", ":error"):
                flush()
                current = None
                results.append((m.group(1), rest[1:]))
                continue
            if rest.startswith("{"):
                flush()
                current = [m.group(1), rest]
                continue
            flush()
            current = None
            if VALUE_LABEL.match(m.group(1)):
                values.append((m.group(1), rest))
            continue
        if current is not None:
            current[1] += "\n" + line
    flush()

    return uniq(results), uniq(values)


def uniq(pairs):
    seen = {}
    out = []
    for label, x in pairs:
        n = seen.get(label, 0) + 1
        seen[label] = n
        out.append((label if n == 1 else f"{label}#{n}", x))
    return out


def parse_expected(path):
    """Status lines `label ok|error|xfail [reason]`; value lines `label = value`
    (exact) or `label ~ regex` (for nondeterministic output)."""
    expected = {}
    order = []
    values = {}
    for raw in path.read_text().splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        vm = re.match(r"^(\S+) ([=~])(?: (.*))?$", line)
        if vm:
            values[vm.group(1)] = (vm.group(2), vm.group(3) or "")
            continue
        parts = line.split(None, 2)
        label, kind = parts[0], parts[1]
        reason = parts[2] if len(parts) > 2 else ""
        if kind not in ("ok", "error", "xfail"):
            raise SystemExit(f"bad expectation kind {kind!r} for {label}")
        expected[label] = (kind, reason)
        order.append(label)
    return expected, order, values


def main(argv):
    args = [a for a in argv[1:] if not a.startswith("--")]
    write = "--write" in argv
    log = Path(args[0])
    exp_path = Path(args[1]) if len(args) > 1 else Path(__file__).with_name("expected-status.txt")
    text = log.read_text(errors="replace")
    actual, actual_values = parse_log(text)

    if write:
        old, old_values = {}, {}
        if exp_path.exists():
            old, _, old_values = parse_expected(exp_path)
        lines = ["# label expectation [reason]   (see tools/check_results.py)"]
        for label, status in actual:
            prev = old.get(label)
            if prev and prev[0] == "xfail" and status == "error":
                lines.append(f"{label} xfail {prev[1]}".rstrip())
            else:
                lines.append(f"{label} {status}")
        lines.append("# printed values of runtime tests: `label = value` or `label ~ regex`")
        for label, value in actual_values:
            prev = old_values.get(label)
            if prev and prev[0] == "~":
                lines.append(f"{label} ~ {prev[1]}")
            else:
                lines.append(f"{label} = {value}")
        exp_path.write_text("\n".join(lines) + "\n")
        print(f"wrote {len(actual)} status and {len(actual_values)} value expectations to {exp_path}")
        return 0

    expected, order, exp_values = parse_expected(exp_path)
    failures, xfails = [], []
    seen = set()
    for label, status in actual:
        seen.add(label)
        if label not in expected:
            failures.append(f"NEW      {label}: {status} (add it to {exp_path.name})")
            continue
        kind, reason = expected[label]
        if kind == "xfail":
            if status == "ok":
                failures.append(f"XPASS    {label}: now :ok, change it to `ok`")
            else:
                xfails.append(f"XFAIL    {label}: {reason}")
        elif kind != status:
            failures.append(f"UNEXPECTED {label}: expected :{kind}, got :{status}")
    for label in order:
        if label not in seen:
            failures.append(f"MISSING  {label}: expected but not in the log")

    seen_values = set()
    for label, value in actual_values:
        seen_values.add(label)
        want = exp_values.get(label)
        if want is None:
            failures.append(f"NEW      {label} = {value[:80]} (add it to {exp_path.name})")
        elif want[0] == "=" and value != want[1]:
            failures.append(f"VALUE    {label}: expected {want[1][:80]!r}, got {value[:80]!r}")
        elif want[0] == "~" and not re.fullmatch(want[1], value):
            failures.append(f"VALUE    {label}: {value[:80]!r} does not match /{want[1]}/")
    for label in exp_values:
        if label not in seen_values:
            failures.append(f"MISSING  {label}: printed value expected but not in the log")

    named = CHECK.findall(text)
    for name, status, verdict in named:
        if verdict != "as expected":
            failures.append(f"UNEXPECTED {name}: {status}, {verdict}")
    failures.extend(ENTRY_THREW.findall(text))

    complete = "jank result:" in text
    if not complete:
        failures.append("INCOMPLETE run: no `jank result:` line (crash or abort)")

    ok = sum(1 for _, s in actual if s == "ok")
    err = sum(1 for _, s in actual if s == "error")
    for x in xfails:
        print(x)
    for f in failures:
        print(f)
    print(f"theorems={len(named)} proved={sum(1 for _, s, _ in named if s == ':ok')} "
          f"checks={len(actual)} ok={ok} error={err} values={len(actual_values)} "
          f"known-failures={len(xfails)} unexpected={len(failures)}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
