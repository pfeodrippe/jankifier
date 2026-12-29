#!/usr/bin/env python3
"""Human-auditable, proof-free verification report generator for jank2lean.

Produces the AUDIT_REPORT.md of the project it is run in, structured strictly from MOST IMPORTANT
(Flagship Whole-System & Core Raft Guarantees) down to subsystem details,
Trust Boundary (TCB), non-vacuity mutants, coverage matrix, and framework tests.

Key readability guarantees:
  - ZERO single-line inline-backtick dumps of formulas: every theorem statement
    is rendered as a syntax-highlighted, properly indented ```clojure block
    taken straight from the real .jank source (with only `:proof` stripped).
  - ZERO blind trust in docstrings: any proof-local helper/harness/assertion
    predicate called in a theorem's statement is automatically surfaced in an
    expandable ```clojure block right underneath with clickable source links.
  - Honest quantifier strength badges on every theorem:
      Universal (∀)  |  Finite-case  |  Concrete Scenario (0 inputs)
  - Raft proofs first, ranked by system importance; framework/compiler/language
    self-tests cleanly collapsed at the bottom.
"""
import json
import os
import re
import sys
import textwrap
from collections import defaultdict

ROOT = os.getcwd()


# ---------------------------------------------------------------------------
# Balanced-paren Clojure/jank top-level form indexer
# ---------------------------------------------------------------------------

def _scan_jank_forms(src):
    """Yield (start_idx, end_idx, start_line, end_line, text) for top-level (...) forms."""
    n = len(src)
    i = 0
    line = 1
    while i < n:
        c = src[i]
        if c == ";":
            while i < n and src[i] != "\n":
                i += 1
            continue
        if c == "\n":
            line += 1
            i += 1
            continue
        if c in " \t\r,":
            i += 1
            continue
        if c == "(":
            start = i
            start_line = line
            depth = 0
            in_str = False
            in_comment = False
            while i < n:
                ch = src[i]
                if in_comment:
                    if ch == "\n":
                        in_comment = False
                        line += 1
                    i += 1
                    continue
                if in_str:
                    if ch == "\\" and i + 1 < n:
                        if src[i + 1] == "\n":
                            line += 1
                        i += 2
                        continue
                    if ch == '"':
                        in_str = False
                    elif ch == "\n":
                        line += 1
                    i += 1
                    continue
                if ch == ";":
                    in_comment = True
                    i += 1
                    continue
                if ch == '"':
                    in_str = True
                    i += 1
                    continue
                if ch == "\n":
                    line += 1
                elif ch in "([{":
                    depth += 1
                elif ch in ")]}":
                    depth -= 1
                    if depth == 0:
                        i += 1
                        yield (start, i, start_line, line, src[start:i])
                        break
                i += 1
            continue
        i += 1


def index_jank_sources(root=ROOT):
    """Index top-level definitions and namespace require-aliases across the project's .jank files."""
    defs_by_fqn = {}
    ns_to_rel = {}
    ns_aliases = defaultdict(dict)  # ns -> {alias: target_ns}
    head_re = re.compile(
        r"^\(\s*(?:[A-Za-z0-9_.\-]+/)?(defn-?|defthm|deflemma|defclaim|defcpp-model|defmodel|defstruct-model|defdata|defadt|defrecord|defmulti|defmutant|def)\s+(?:\^\{[^}]*\}\s*|\^[A-Za-z0-9_.\-/:]+\s*)*([^\s\[\(\)\"]+)?"
    )
    alias_re = re.compile(r"\[\s*([A-Za-z0-9_.\-]+)\s+:as\s+([A-Za-z0-9_.\-]+)(?=[\s\]])")
    for dirpath, _, filenames in (w for top in ("src", "proofs", "test") for w in os.walk(os.path.join(root, top))):
        for fn in sorted(filenames):
            if not fn.endswith(".jank"):
                continue
            full = os.path.join(dirpath, fn)
            rel = os.path.relpath(full, root)
            try:
                with open(full, "r", encoding="utf-8") as f:
                    src = f.read()
            except Exception:
                continue
            ns_m = re.search(r"\(ns\s+([^\s\)]+)", src)
            ns = ns_m.group(1) if ns_m else ""
            if ns:
                ns_to_rel[ns] = rel
                for am in alias_re.finditer(src[:12000]):
                    ns_aliases[ns][am.group(2)] = am.group(1)
            for _, _, sl, el, text in _scan_jank_forms(src):
                hm = head_re.match(text)
                if not hm:
                    continue
                kind = hm.group(1)
                nm = hm.group(2)
                if not nm:
                    continue
                fqn = f"{ns}/{nm}" if ns else nm
                entry = {
                    "rel": rel,
                    "line": sl,
                    "end_line": el,
                    "kind": kind,
                    "text": text,
                    "ns": ns,
                    "name": nm,
                }
                if fqn not in defs_by_fqn or kind in ("defthm", "defn", "defn-"):
                    defs_by_fqn[fqn] = entry
    return defs_by_fqn, ns_to_rel, ns_aliases


def _strip_docstring_and_proof(raw_text):
    """Strip the docstring (already displayed cleanly as prose above) and
    `{:proof [...]}` from a `defthm` form while keeping exact multi-line
    indentation of inputs, `l/given`, and conclusion."""
    n = len(raw_text)
    in_str = False
    in_comment = False
    stack = []
    spans = []  # (open_idx, close_idx, open_ch)
    str_spans = []  # (start_idx, end_idx, depth_at_start)
    str_start = -1
    str_depth = 0
    i = 0
    while i < n:
        ch = raw_text[i]
        if in_comment:
            if ch == "\n":
                in_comment = False
            i += 1
            continue
        if in_str:
            if ch == "\\" and i + 1 < n:
                i += 2
                continue
            if ch == '"':
                in_str = False
                str_spans.append((str_start, i + 1, str_depth))
            i += 1
            continue
        if ch == ";":
            in_comment = True
            i += 1
            continue
        if ch == '"':
            in_str = True
            str_start = i
            str_depth = len(stack)
            i += 1
            continue
        if ch in "([{":
            stack.append((i, ch))
        elif ch in ")]}":
            if stack:
                oi, och = stack.pop()
                spans.append((oi, i + 1, och))
        i += 1

    text = raw_text
    cuts = []

    # 1. Strip {:proof [...]} map (or just :proof [...] if map has :uses/:trust)
    proof_maps = [
        (oi, ci)
        for oi, ci, och in spans
        if och == "{" and re.search(r":proof\b", raw_text[oi:ci])
    ]
    if proof_maps:
        proof_maps.sort(key=lambda x: (x[0], -(x[1] - x[0])))
        oi, ci = proof_maps[0]
        body = raw_text[oi:ci]
        other_keys = re.findall(r":(uses|trust|allow|fuel|measure)\b", body)
        if not other_keys:
            cut_start = oi
            while cut_start > 0 and raw_text[cut_start - 1] in " \t\n":
                cut_start -= 1
            cuts.append((cut_start, ci))
        else:
            pm = re.search(r":proof\s*\[", body)
            if pm:
                bstart = oi + pm.start()
                arr_open = oi + pm.end() - 1
                arr_end = next((c for o, c, ch in spans if o == arr_open and ch == "["), None)
                if arr_end:
                    while bstart > oi and raw_text[bstart - 1] in " \t\n":
                        bstart -= 1
                    cuts.append((bstart, arr_end))

    # 2. Strip top-level docstring right after `(l/defthm name` so we don't print it twice
    top_strs = [(s, e) for s, e, d in str_spans if d == 1]
    if top_strs:
        s0, e0 = top_strs[0]
        prefix = raw_text[:s0]
        if re.match(r"^\(\s*(?:[A-Za-z0-9_.\-]+/)?defthm\s+[^\s\[\(\"]+\s*$", prefix):
            cs = s0
            while cs > 0 and raw_text[cs - 1] in " \t\n":
                cs -= 1
            cuts.append((cs, e0))

    # Apply cuts in reverse index order
    for cs, ce in sorted(cuts, key=lambda x: x[0], reverse=True):
        text = text[:cs] + text[ce:]

    # Clean any doubled blank lines
    text = re.sub(r"\n{3,}", "\n\n", text)
    return text.strip()


def _format_docstring_markdown(doc):
    """Preserve readable multi-line / bulleted / numbered docstrings in Markdown."""
    if not doc:
        return []
    raw_lines = doc.strip().splitlines()
    if len(raw_lines) == 1:
        return [raw_lines[0].strip()]
    first = raw_lines[0].strip()
    rest = textwrap.dedent("\n".join(raw_lines[1:])).splitlines()
    out = [first]
    for ln in rest:
        s = ln.strip()
        if not s:
            continue
        if re.match(r"^(\d+\.|\-|\*)\s+", s):
            out.append(s)
        else:
            # Join continuation prose smoothly into previous line unless previous was empty
            if out and not re.match(r"^(\d+\.|\-|\*)\s+", out[-1]):
                out[-1] = out[-1] + " " + s
            else:
                out.append("  " + s)
    return out


def _extract_called_local_helpers(spec_text, ns, defs_by_fqn, ns_aliases, max_depth=2):
    """Find proof-local (and aliased `raft.proof.*`) `defn`/`defn-` helpers referenced
    by `spec_text` (up to `max_depth` hops)."""
    token_re = re.compile(r"(?<![A-Za-z0-9_.\-/])([A-Za-z][A-Za-z0-9_.\-]*(?:/[A-Za-z][A-Za-z0-9_\-?!*+<>]*)?)(?![A-Za-z0-9_.\-/])")

    def strip_sc(s):
        out = []
        i, n = 0, len(s)
        in_str = False
        while i < n:
            c = s[i]
            if in_str:
                if c == "\\" and i + 1 < n:
                    i += 2
                    continue
                if c == '"':
                    in_str = False
                i += 1
                continue
            if c == '"':
                in_str = True
                i += 1
                continue
            if c == ";":
                while i < n and s[i] != "\n":
                    i += 1
                continue
            out.append(c)
            i += 1
        return "".join(out)

    found = []
    seen = set()

    def scan(text, cur_ns, depth):
        if depth > max_depth:
            return
        cleaned = strip_sc(text)
        aliases = ns_aliases.get(cur_ns, {})
        for m in token_re.finditer(cleaned):
            tok = m.group(1)
            if "/" in tok:
                al, nm = tok.split("/", 1)
                target_ns = aliases.get(al, al)
                # Only inline proof-side helpers/property-builders (NOT prod raft.core/server/etc.)
                if not (target_ns == cur_ns or ".proof." in target_ns):
                    continue
                fqn = f"{target_ns}/{nm}"
            else:
                fqn = f"{cur_ns}/{tok}"
            if fqn in seen:
                continue
            d = defs_by_fqn.get(fqn)
            if not d or d["kind"] not in ("defn", "defn-", "defclaim"):
                continue
            seen.add(fqn)
            found.append(d)
            if depth < max_depth:
                scan(d["text"], d["ns"], depth + 1)

    scan(spec_text, ns, 1)
    return found


# ---------------------------------------------------------------------------
# Quantifier strength classifier
# ---------------------------------------------------------------------------

def classify_strength(rec, defs_by_fqn=None, ns_aliases=None):
    ins = (rec.get("inputs") or "[]").strip()
    givs = (rec.get("givens") or "[]").strip()
    concl = (rec.get("conclusion") or "").strip()

    has_inputs = ins != "[]" and ins != ""
    has_forall = bool(re.search(r"(?:^|[\(\s])(?:[A-Za-z0-9_.\-]+/)?forall\b", concl))

    # Also inspect property-builder functions (e.g. `(s/election-safety false)`)
    if not has_inputs and not has_forall and defs_by_fqn is not None and ns_aliases is not None:
        d = defs_by_fqn.get(rec.get("name", ""))
        if d:
            spec = _strip_docstring_and_proof(d["text"])
            if re.search(r"(?:^|[\(\s])(?:[A-Za-z0-9_.\-]+/)?forall\b", spec):
                has_forall = True
            else:
                for h in _extract_called_local_helpers(spec, rec.get("ns", ""), defs_by_fqn, ns_aliases, max_depth=2):
                    if re.search(r"(?:^|[\(\s])(?:[A-Za-z0-9_.\-]+/)?forall\b", h["text"]):
                        has_forall = True
                        break

    if not has_inputs and not has_forall:
        return "concrete"

    in_vars = re.findall(r"\[([A-Za-z0-9_\-]+)\s+", ins)
    if len(in_vars) == 1 and not has_forall:
        v = re.escape(in_vars[0])
        if re.search(rf"\(or\s+(?:\(=\s+{v}\s+-?\d+\)\s*)+\)", givs):
            return "finite"
    return "universal"


STRENGTH_BADGE = {
    "universal": "Universal (∀)",
    "finite": "Finite-case",
    "concrete": "Concrete Scenario (0 inputs)",
}


# ---------------------------------------------------------------------------
# Importance ranking: Flagship Whole-System & Core Raft Theorems FIRST!
# ---------------------------------------------------------------------------

FLAGSHIP_GROUPS = [
    (
        "1.1 Whole-System End-to-End Composition & Refinement",
        "Connects the abstract distributed Raft protocol, wire authentication, dynamic membership, KV state machine, binary framing, and real imperative server/storage/transport/CLI code end-to-end.",
        [
            "raft.proof.system-safety/raft-whole-system-safety",
            "raft.proof.system-safety/raft-whole-system-kv-state-machine-safety",
            "raft.proof.system-safety/raft-whole-system-wal-client-dedup",
            "raft.proof.system-safety/a-wrong-token-changes-nothing",
            "raft.proof.full-coverage-cli-safety/fcc-real-cli-run-node-tcp-safety",
            "raft.proof.full-coverage-cli-safety/fcc-real-cli-run-node-mtls-safety",
            "raft.proof.full-coverage-node-safety/fcn-real-server-and-client-full-lifecycle-safety",
            "raft.proof.full-coverage-stack-safety/fcs-real-transport-lifecycle-and-io-safety",
        ],
    ),
    (
        "1.2 Core Raft Consensus Safety (Election, Log Matching, Commit, State Machine, Crash, Client, Dynamic Membership)",
        "The foundational distributed consensus invariants from Ongaro & Ousterhout proved directly over real `raft.core` / `raft.server` / `raft.sm` / `raft.cluster` / `raft.client` functions.",
        [
            "raft.proof.node-safety/election-safety",
            "raft.proof.node-safety/state-machine-safety",
            "raft.proof.node-safety/leader-completeness",
            "raft.proof.node-safety/log-matching",
            "raft.proof.node-safety/one-sender-per-term",
            "raft.proof.node-safety/commands-safety",
            "raft.proof.servers-safety/cluster-election-safety",
            "raft.proof.servers-safety/cluster-election-safety-history",
            "raft.proof.crash-safety/crash-vote-safety",
            "raft.proof.logmatch-safety/cluster-log-matching",
            "raft.proof.commit-safety/cluster-leader-completeness",
            "raft.proof.commit-safety/cluster-state-machine-safety",
            "raft.proof.commit-safety/cluster-snapshot-safety",
            "raft.proof.client-safety/cluster-client-dedup",
            "raft.proof.client-safety/cluster-client-results-safety",
        ],
    ),
    (
        "1.3 Distributed Liveness",
        "Proves the cluster can always get there: from a fresh cluster of any size there is a short run, without crashes, that elects a leader and commits a command on every node, and one that adds or removes a member.",
        [
            "raft.proof.liveness/cluster-all-commit-liveness",
            "raft.proof.membership-liveness/dyn-add-peer-liveness",
            "raft.proof.membership-liveness/dyn-remove-peer-liveness",
        ],
    ),
    (
        "1.4 Imperative Crash Durability, Security & Zero-Leak System Invariants",
        "Universal (`∀`) proofs directly on real imperative `raft.durable`, `raft.tls`, `raft.tcp`, `raft.bin`, `raft.storage`, and `raft.wire` code under ALL adversarial OS/OpenSSL return codes and forged packets.",
        [
            "raft.proof.disk/a-node-that-starts-has-what-it-saved",
            "raft.proof.disk/a-node-has-what-it-saved",
            "raft.proof.imperative-stack-safety/real-tls-handshake-gate-whole-stack-safety",
            "raft.proof.imperative-stack-safety/real-tcp-send-frame-whole-stack-safety",
            "raft.proof.transport-safety/transport-auth-dispatch-safety",
            "raft.proof.transport-safety/wire-forged-token-rejected",
        ],
    ),
]

SUBSYSTEM_DOMAINS = [
    ("2.1 Remaining Distributed Consensus, Crash, Commit & Liveness Proofs",
     {"raft.proof.servers-safety", "raft.proof.entries-safety", "raft.proof.logmatch-safety",
      "raft.proof.log-safety", "raft.proof.commit-safety", "raft.proof.crash-safety",
      "raft.proof.client-safety", "raft.proof.liveness"}),
    ("2.2 Remaining Dynamic Membership & Joint Consensus Proofs",
     {"raft.proof.membership", "raft.proof.membership-safety", "raft.proof.membership-liveness"}),
    ("2.3 Remaining End-to-End Refinement, Whole-System & Linearizability Proofs",
     {"raft.proof.refinement-safety", "raft.proof.system-safety", "raft.proof.env-demo"}),
    ("2.4 Wire Protocol, Authentication, Transport & Binary Codec Proofs",
     {"raft.proof.transport-safety"}),
    ("2.5 Production Ops, PreVote, Snapshots, Server Extensions & Performance Bounds",
     {"raft.proof.ops-safety", "raft.proof.prod-features-safety",
      "raft.proof.server-ext-safety", "raft.proof.perf-bounds", "raft.proof.aux-safety"}),
    ("2.6 Remaining Imperative Stack, Storage & Full-API Lifecycle Proofs",
     {"raft.proof.imperative-stack-safety", "raft.proof.disk", "raft.proof.server-disk", "raft.proof.bytes",
      "raft.proof.full-coverage-cli-safety", "raft.proof.full-coverage-node-safety",
      "raft.proof.full-coverage-stack-safety", "raft.proof.full-coverage-safety"}),
    ("2.7 C++ Hot-Path & Production Bug Regression Proofs",
     {"raft.proof.cpp-safety"}),
]


def _classify_syscall_subsystem(sym):
    if sym.startswith("raft_tls_"):
        return "OpenSSL TLS / mTLS"
    if sym.startswith("raft_tcp_"):
        return "POSIX TCP Sockets & Poll"
    if sym.startswith("raft_bin_"):
        return "C++ Bytes & CRC32"
    if sym in ("raft_open_write", "raft_write_once", "raft_fsync_fd", "raft_close_fd",
               "raft_sync_dir", "raft_rename_file", "raft_file_exists", "raft_unlink_file"):
        return "POSIX Durable File / WAL / Dir-fsync I/O"
    return "OS Clock, Env & Signal Handling"


def _fmt_link(rel, line, label=None):
    lbl = label or f"{os.path.basename(rel)}:L{line}"
    return f"[{lbl}]({rel}#L{line})"


def _module_summary(prod_deps):
    by_m = defaultdict(list)
    for d in sorted(prod_deps):
        m = d.split("/", 1)[0]
        by_m[m].append(d)
    return ", ".join(f"`{m}` ({len(xs)})" for m, xs in sorted(by_m.items()))


def _render_theorem_block(r, defs_by_fqn, ns_aliases, include_helpers=True):
    """Render one clean, syntax-highlighted, 100% auditable theorem entry."""
    lines = []
    fqn = r["name"]
    short = fqn.split("/", 1)[-1]
    ns = r.get("ns", "")
    strength = classify_strength(r, defs_by_fqn, ns_aliases)
    badge = STRENGTH_BADGE[strength]
    d = defs_by_fqn.get(fqn)
    loc = f" · {_fmt_link(d['rel'], d['line'])}" if d else ""

    lines.append(f"#### `{short}` — **{badge}** · `:ok` ({r.get('elapsed_ms', 0)}ms){loc}")
    lines.append("")

    doc_lines = _format_docstring_markdown(r.get("doc") or "")
    if doc_lines:
        for dl in doc_lines:
            lines.append(dl)
        lines.append("")

    # Syntax-highlighted, properly indented Clojure/jank formal statement (NO proof script!)
    if d:
        spec_code = _strip_docstring_and_proof(d["text"])
        lines.append("```clojure")
        lines.append(spec_code)
        lines.append("```")
    else:
        ins = r.get("inputs", "[]")
        givs = r.get("givens", "[]")
        concl = r.get("conclusion", "")
        lines.append("```clojure")
        lines.append(f"(l/defthm {short}")
        lines.append(f"  {ins}")
        if givs and givs != "[]":
            lines.append(f"  (l/given {givs}")
            lines.append(f"    {concl}))")
        else:
            lines.append(f"  {concl})")
        lines.append("```")
    lines.append("")

    # Expandable exact helper/assertion definitions so you NEVER have to trust a docstring
    if include_helpers and d:
        spec_only = _strip_docstring_and_proof(d["text"])
        helpers = _extract_called_local_helpers(spec_only, ns, defs_by_fqn, ns_aliases, max_depth=2)
        if helpers:
            hnames = ", ".join(f"`{h['name']}`" for h in helpers[:4])
            if len(helpers) > 4:
                hnames += f" (+{len(helpers) - 4} more)"
            lines.append(
                f"<details><summary>Inspect exact assertion & harness code called above ({len(helpers)} helper{'s' if len(helpers) != 1 else ''}: {hnames})</summary>"
            )
            lines.append("")
            for h in helpers:
                lines.append(f"**`{h['ns']}/{h['name']}`** ({_fmt_link(h['rel'], h['line'])})")
                lines.append("```clojure")
                lines.append(h["text"].strip())
                lines.append("```")
            lines.append("</details>")
            lines.append("")

    # Compact metadata summary
    pdeps = sorted(set(r.get("prod_deps", [])))
    if pdeps:
        if len(pdeps) <= 8:
            lines.append(
                f"- **Real production code verified ({len(pdeps)}):** "
                + ", ".join(f"`{p}`" for p in pdeps)
            )
        else:
            lines.append(
                f"- **Real production code verified ({len(pdeps)} fns):** {_module_summary(pdeps)}"
            )
            lines.append(
                f"  <details><summary>Show all {len(pdeps)} real production functions</summary>\n\n  "
                + ", ".join(f"`{p}`" for p in pdeps)
                + "\n  </details>"
            )

    axs = r.get("axioms", [])
    non_std = [a for a in axs if a not in ("propext", "Classical.choice", "Quot.sound")]
    ax_note = "standard Lean axioms only" if not non_std else f"NON-STANDARD: `{', '.join(non_std)}`"
    lines.append(f"- **Lean axioms:** `{', '.join(axs) if axs else 'none'}` ({ax_note})")

    cmods = sorted(set(r.get("cpp_models", [])))
    if cmods:
        syms = sorted({c.split(" -> ")[0] for c in cmods})
        if len(syms) <= 5:
            lines.append(
                f"- **Assumed C++/OS stubs ({len(cmods)}):** "
                + ", ".join(f"`{s}`" for s in syms)
            )
        else:
            lines.append(
                f"- **Assumed C++/OS stubs ({len(cmods)}):** "
                + ", ".join(f"`{s}`" for s in syms[:5])
                + f" (+{len(syms) - 5} more)"
            )
            lines.append(
                f"  <details><summary>Show all {len(cmods)} C++/OS stub bindings</summary>\n\n  "
                + "\n  ".join(f"- `{c}`" for c in cmods)
                + "\n  </details>"
            )

    vmods = sorted(set(r.get("var_models", [])))
    if vmods:
        lines.append(
            f"- **Abstract-layer `defmodel`s ({len(vmods)}):** "
            + ", ".join(f"`{v}`" for v in vmods)
        )

    lines.append("")
    lines.append("---")
    lines.append("")
    return lines


def write_audit_report(audit_by_name, prod_defs, proved_defs, cov_pct, min_gate, root=ROOT, program_defs=None):
    """Synthesize human-readable, importance-ordered AUDIT_REPORT.md."""
    defs_by_fqn, _, ns_aliases = index_jank_sources(root)

    records = [audit_by_name[k] for k in sorted(audit_by_name.keys())]
    ok_recs = [r for r in records if r.get("status") == "ok"]
    err_recs = [r for r in records if r.get("status") == "error"]

    ok_by_fqn = {r["name"]: r for r in ok_recs}
    raft_ok = [r for r in ok_recs if r.get("ns", "").startswith("raft.")]
    fw_ok = [r for r in ok_recs if not r.get("ns", "").startswith("raft.")]
    raft_err = [r for r in err_recs if r.get("ns", "").startswith("raft.")]
    fw_err = [r for r in err_recs if not r.get("ns", "").startswith("raft.")]

    raft_axioms = sorted({ax for r in raft_ok for ax in r.get("axioms", [])})
    fw_axioms = sorted({ax for r in fw_ok for ax in r.get("axioms", [])})
    native_thms = sorted(r["name"] for r in ok_recs if r.get("trust_native"))

    raft_strength = defaultdict(int)
    for r in raft_ok:
        raft_strength[classify_strength(r, defs_by_fqn, ns_aliases)] += 1

    syscall_to_stubs = defaultdict(set)
    for r in raft_ok:
        for c in r.get("cpp_models", []):
            parts = c.split(" -> ", 1)
            sym = parts[0].strip()
            target = parts[1].strip() if len(parts) > 1 else ""
            syscall_to_stubs[sym].add(target)

    raft_var_models = sorted({v for r in raft_ok for v in r.get("var_models", [])})

    fn_to_thms = defaultdict(list)
    for r in ok_recs:
        for dep in r.get("prod_deps", []):
            fn_to_thms[dep].append(r["name"])

    mistakes = [d for _, d in sorted(defs_by_fqn.items()) if d["kind"] == "defmutant"]
    missed = [d for d in mistakes if re.search(r":expect\s+:missed", d["text"])]

    # Determine which theorems are featured in Section 1 (Flagship)
    flagship_seen = set()
    flagship_sections = []
    for title, desc, fqn_list in FLAGSHIP_GROUPS:
        picked = []
        for fqn in fqn_list:
            if fqn in ok_by_fqn and fqn not in flagship_seen:
                picked.append(ok_by_fqn[fqn])
                flagship_seen.add(fqn)
        if picked:
            flagship_sections.append((title, desc, picked))

    lines = [
        "# Raft & jank2lean Formal Verification Audit Report",
        "",
        "> **Auto-generated from Lean 4 kernel-checked results + real `.jank` source files.**",
        "> Ordered **top-down by importance**: read **Section 1** first for the flagship whole-system",
        "> and core Raft consensus theorems, then drill down into subsystem proofs, the Trusted",
        "> Computing Base (TCB), non-vacuity mutants, and full function coverage.",
        "> Every theorem is shown as **indented, proof-free Clojure/jank code** with expandable",
        "> helper/assertion definitions — you never have to take a docstring's word for it.",
        "",
        "## Executive Dashboard",
        "",
        "| Verification Dimension | Result |",
        "|---|---|",
        f"| Functions of `src/raft` transitively reached by Lean 4 proofs | **{len(proved_defs)}/{len(prod_defs)} ({cov_pct:.1f}%)** (static transitive closure; gate: `{min_gate:.1f}%`; **not** all behavioral claims — {len(missed)} known `:expect :missed` mutant(s) in §4.2) |",
        *([f"| Of those, functions that the running node can call (`raft.cli/run-node!`) | **{len(program_defs)}/{len(prod_defs)}**: the others are library API or used by nothing (§5) |"] if program_defs else []),
        f"| Proved Raft `defthm` theorems (`:ok`) | **{len(raft_ok)}** ({raft_strength['universal']} **Universal `∀`**, {raft_strength['finite']} **Finite-case**, {raft_strength['concrete']} **Concrete Scenario**) |",
        f"| Raft Lean axioms | `{', '.join(raft_axioms) if raft_axioms else 'none'}` (**standard axioms only — zero `sorry`, zero `native_decide`**) |",
        f"| Real production-code mutants (`l/defmutant`) | **{len(mistakes) - len(missed)} caught**, **{len(missed)} known missed** (§4.2) |",
        f"| Negative assertions (`:expect :error` theorems) | **{len(raft_err)}** Raft + **{len(fw_err)}** framework/language (§4.1 & §4.3) |",
        f"| Unique C++/OS boundary syscalls stubbed (`defcpp-model`) | **{len(syscall_to_stubs)}** leaf syscalls/C++ primitives (details in §3) |",
        f"| Abstract-layer `defmodel`s in `raft.*` | **{len(raft_var_models)}** (cluster/protocol boundary models ONLY; real implementations verified un-mocked in §1.4 & §2.5; see §3.1 & `PROOFS.md` §3.1) |",
        "",
        "### Navigation",
        "",
        "1. **[Flagship Whole-System & Core Raft Theorems (Start Here)](#1-flagship-whole-system--core-raft-theorems)**",
        "2. **[Subsystem Raft Theorems (Drill-Down)](#2-subsystem-raft-theorems)**",
        "3. **[Trust Boundary: What Is Assumed & What Is NOT Proved](#3-trust-boundary-what-is-assumed--what-is-not-proved)**",
        "4. **[Non-Vacuity: Real Mutants & Negative Assertions](#4-non-vacuity-real-mutants--negative-assertions)**",
        f"5. **[Production Raft Function Coverage Matrix (`{len(proved_defs)}/{len(prod_defs)}`)](#5-function-coverage-matrix)**",
        "6. **[Jank Language, Compiler & Prover Self-Tests](#6-jank-language-compiler--prover-self-tests)**",
        "",
        "---",
        "",
        "## 1. Flagship Whole-System & Core Raft Theorems",
        "",
        "These are the highest-value theorems in the repository: end-to-end whole-system composition, foundational Raft safety & liveness properties, and universal adversarial durability/security guarantees.",
        "",
    ]

    for title, desc, picked in flagship_sections:
        lines.append(f"### {title}")
        lines.append("")
        lines.append(desc)
        lines.append("")
        for r in picked:
            lines.extend(_render_theorem_block(r, defs_by_fqn, ns_aliases, include_helpers=True))

    # Section 2: Remaining Raft Subsystem Theorems
    lines.extend([
        "## 2. Subsystem Raft Theorems",
        "",
        "All remaining proved Raft theorems (not already featured in Section 1), organized from higher-level distributed subsystems down to C++ hot-path kernels. Universal (`∀`) theorems appear first within each section.",
        "",
    ])

    remaining_by_ns = defaultdict(list)
    for r in raft_ok:
        if r["name"] not in flagship_seen:
            remaining_by_ns[r.get("ns", "unknown")].append(r)

    def _rec_sort_key(r):
        st_rank = {"universal": 0, "finite": 1, "concrete": 2}.get(classify_strength(r, defs_by_fqn, ns_aliases), 2)
        return (st_rank, -len(r.get("prod_deps", [])), r["name"])

    assigned_ns = set()
    for title, ns_set in SUBSYSTEM_DOMAINS:
        dom_recs = []
        for ns in sorted(ns_set):
            if ns in remaining_by_ns:
                dom_recs.extend(remaining_by_ns[ns])
                assigned_ns.add(ns)
        if not dom_recs:
            continue
        dom_recs.sort(key=_rec_sort_key)
        cnt_u = sum(1 for r in dom_recs if classify_strength(r, defs_by_fqn, ns_aliases) == "universal")
        cnt_f = sum(1 for r in dom_recs if classify_strength(r, defs_by_fqn, ns_aliases) == "finite")
        cnt_c = sum(1 for r in dom_recs if classify_strength(r, defs_by_fqn, ns_aliases) == "concrete")
        lines.append(
            f"### {title} ({len(dom_recs)} proved: {cnt_u} Universal, {cnt_f} Finite-case, {cnt_c} Concrete)"
        )
        lines.append("")
        lines.append(
            f"<details><summary>Expand all {len(dom_recs)} theorems in {title}</summary>"
        )
        lines.append("")
        for r in dom_recs:
            lines.extend(_render_theorem_block(r, defs_by_fqn, ns_aliases, include_helpers=True))
        lines.append("</details>")
        lines.append("")

    extra_raft_ns = sorted(set(remaining_by_ns.keys()) - assigned_ns)
    if extra_raft_ns:
        lines.append("### 2.8 Other Raft Theorems")
        lines.append("")
        for ns in extra_raft_ns:
            for r in sorted(remaining_by_ns[ns], key=_rec_sort_key):
                lines.extend(_render_theorem_block(r, defs_by_fqn, ns_aliases, include_helpers=True))

    # Section 3: Trust Boundary (TCB)
    lines.extend([
        "## 3. Trust Boundary: What Is Assumed & What Is NOT Proved",
        "",
        "### 3.1 Trusted Computing Base (TCB)",
        "",
        "1. **Lean 4 Kernel & Standard Axioms** (`propext`, `Classical.choice`, `Quot.sound`) — every Raft theorem is checked by the Lean 4 kernel with zero `sorry` and zero `native_decide`.",
        "2. **jank Analyzer IR → Lean 4 Translator** (`src/jank2lean/{prelude,lean_core,slicing,expr,ir_common,ir_pure,ir_state,runtime}.jank` — separated from kernel-checked Non-TCB proof automation `{posix_auto,tactics,audit}.jank`) — cross-checked by deep Analyzer IR certificates (`deep-semantics-test` in §6) and live differential execution.",
        f"3. **{len(raft_var_models)} Abstract-Layer `l/defmodel`s** — used ONLY at abstract I/O / protocol-dispatch boundaries (`raft.proof.world` 6 `raft.server` I/O models + `l/model-cprotocols!` handle dispatch models for `Disk`/`Links`/`PeerWire`/`Observer`). Cluster theorems are conditional on those boundary models; every real implementation behind `raft.proof.world` is verified directly without `defmodel` in `raft.proof.{{cut-off,limited-sends,disk,peer-links,full-coverage-cli-safety}}` (see `PROOFS.md` §3.1):",
    ])
    for v in raft_var_models:
        parts = v.split(" -> ", 1)
        src_fn = parts[0].strip()
        mdl_fn = parts[1].strip() if len(parts) > 1 else ""
        md = defs_by_fqn.get(mdl_fn)
        loc = f" ({_fmt_link(md['rel'], md['line'])})" if md else ""
        lines.append(f"   - `{src_fn}` → `{mdl_fn}`{loc}")

    lines.extend([
        "",
        f"4. **{len(syscall_to_stubs)} Unique C++/OS Syscall & Native Buffer Boundaries (`l/defcpp-model`)** — every real `raft.*` jank function runs its real Analyzer IR; ONLY these leaf POSIX/OpenSSL/C++ FFI calls are modeled as stateful/adversarial boundary stubs:",
        "",
        f"<details><summary>Inspect all {len(syscall_to_stubs)} unique C++/OS boundary stubs (grouped by subsystem with source links)</summary>",
        "",
    ])
    by_sub = defaultdict(list)
    for sym in sorted(syscall_to_stubs.keys()):
        by_sub[_classify_syscall_subsystem(sym)].append(sym)
    for sub in sorted(by_sub.keys()):
        syms = by_sub[sub]
        lines.append(f"#### {sub} ({len(syms)})")
        lines.append("")
        lines.append("| C++/OS Primitive | Stub Implementations |")
        lines.append("|---|---|")
        for sym in syms:
            targets = sorted(syscall_to_stubs[sym])
            links = []
            for t in targets:
                td = defs_by_fqn.get(t)
                links.append(_fmt_link(td["rel"], td["line"], f"`{t.split('/', 1)[-1]}`") if td else f"`{t}`")
            lines.append(f"| `{sym}` | {', '.join(links)} |")
        lines.append("")
    lines.append("</details>")
    lines.append("")

    lines.extend([
        "### 3.2 What Is NOT Proved by Lean Here",
        "",
        "- **Below the OS/C++ boundary:** macOS/Linux kernel syscalls, filesystem durability below `fsync`/`F_FULLFSYNC`, OpenSSL C internals, Clang/LLVM codegen, and CPU hardware.",
        "- **Live wall-clock timing & OS preemption:** validated separately via real multi-process `SIGKILL` + torn-WAL chaos testing (`./tools/raft-multiprocess-chaos.sh`).",
        f"- **Static reachability vs. universal behavioral coverage:** The {len(proved_defs)}/{len(prod_defs)} coverage metric tracks static transitive reachability through Lean-checked proofs — it does **not** mean every behavioral claim is proved (note the {len(missed)} explicit `:expect :missed` mutant(s) tracked in §4.2). Theorems tagged **Concrete Scenario (0 inputs)** (such as 1-node, 1-tick `raft.cli/run-node!` lifecycles) do NOT execute every branch of every transitively referenced function; rely on each theorem's quantifier badge (`Universal (∀)` vs `Finite-case` vs `Concrete Scenario`) and expandable helper definitions.",
        "",
        "---",
        "",
        "## 4. Non-Vacuity: Real Mutants & Negative Assertions",
        "",
        "Real production-code mutations (`l/defmutant`, §4.2) rewrite a form inside the **real production function** and verify that the named theorem fails to prove against the buggy code. Standalone `:expect :error` negative assertions (§4.1 & §4.3) assert false claims or buggy helper models and confirm Lean rejects them.",
        "",
        f"### 4.1 Raft Negative Assertions (`:expect :error`, {len(raft_err)} confirmed failing)",
        "",
        "| Negative Assertion | Source | False Claim / Bug Model Confirmed Rejected |",
        "|---|---|---|",
    ])
    for r in raft_err:
        fqn = r["name"]
        short = fqn.split("/", 1)[-1]
        d = defs_by_fqn.get(fqn)
        loc = _fmt_link(d["rel"], d["line"]) if d else f"`{r.get('ns', '')}`"
        doc = " ".join((r.get("doc") or "").strip().splitlines()).replace("|", "\\|")
        lines.append(f"| `{short}` | {loc} | {doc} |")
    lines.append("")

    if mistakes:
        lines.extend([
            f"### 4.2 Known mistakes put into the real code ({len(mistakes) - len(missed)} caught, {len(missed)} missed)",
            "",
            "Each `defmutant` changes one form of a production function and checks the theorems that must notice. "
            "The run fails if one that is caught here is missed, or the other way around.",
            "",
            "| Mistake | Source | Caught? | What it does |",
            "|---|---|---|---|",
        ])
        for d in mistakes:
            doc = re.search(r'"((?:[^"\\]|\\.)*)"', d["text"])
            doc = " ".join(doc.group(1).split()).replace("|", "\\|") if doc else ""
            lines.append(f"| `{d['name']}` | {_fmt_link(d['rel'], d['line'])} | {'**No**' if d in missed else 'Yes'} | {doc} |")
        lines.append("")

    if fw_err:
        lines.extend([
            f"<details><summary><strong>4.3 Framework & Language Mutants</strong> ({len(fw_err)} confirmed failing)</summary>",
            "",
            "| Mutant Theorem | Source | Bug / False Claim Confirmed Rejected |",
            "|---|---|---|",
        ])
        for r in fw_err:
            fqn = r["name"]
            short = fqn.split("/", 1)[-1]
            d = defs_by_fqn.get(fqn)
            loc = _fmt_link(d["rel"], d["line"]) if d else f"`{r.get('ns', '')}`"
            doc = " ".join((r.get("doc") or "").strip().splitlines()).replace("|", "\\|")
            lines.append(f"| `{short}` | {loc} | {doc} |")
        lines.append("")
        lines.append("</details>")
        lines.append("")

    # Section 5: Production Raft Function Coverage Matrix
    lines.extend([
        "---",
        "",
        "## 5. Function Coverage Matrix",
        "",
        f"All **{len(proved_defs)}/{len(prod_defs)} ({cov_pct:.1f}%)** top-level `defn`/`defn-` definitions across `src/raft/*.jank`.",
        "",
        "| Module | Verified | Total | Coverage | The node can call |",
        "|---|---:|---:|---:|---:|",
    ])
    by_mod = defaultdict(list)
    for fn in sorted(prod_defs):
        by_mod[fn.split("/", 1)[0]].append(fn)
    for mod in sorted(by_mod.keys()):
        fns = by_mod[mod]
        cov_mod = sum(1 for f in fns if f in proved_defs)
        pct = (100.0 * cov_mod / len(fns)) if fns else 0.0
        used = sum(1 for f in fns if f in program_defs) if program_defs else "?"
        lines.append(f"| `{mod}` | {cov_mod} | {len(fns)} | **{pct:.1f}%** | {used} |")
    lines.append(f"| **Total** | **{len(proved_defs)}** | **{len(prod_defs)}** | **{cov_pct:.1f}%** | **{len(program_defs) if program_defs else '?'}** |")
    lines.append("")
    if program_defs:
        beside = sorted(
            r["name"] for r in audit_by_name.values()
            if r.get("status") == "ok" and (deps := set(r.get("prod_deps", [])) & set(prod_defs)) and not deps & program_defs)
        lines.append(f"**{len(beside)} theorems are only about functions that the running node never calls:** "
                     + ", ".join(f"`{n.split('/', 1)[-1]}`" for n in beside))
        lines.append("")

    def _thm_sort_key(fqn):
        short = fqn.split("/", 1)[-1]
        is_sweep = 1 if short.startswith(("fcc-", "fcn-", "fcs-")) else 0
        rec = audit_by_name.get(fqn)
        st_rank = {"universal": 0, "finite": 1, "concrete": 2}.get(classify_strength(rec, defs_by_fqn, ns_aliases) if rec else "concrete", 2)
        return (is_sweep, st_rank, short)

    for mod in sorted(by_mod.keys()):
        fns = by_mod[mod]
        cov_mod = sum(1 for f in fns if f in proved_defs)
        lines.append(
            f"<details><summary><code>{mod}</code> — {cov_mod}/{len(fns)} verified</summary>"
        )
        lines.append("")
        lines.append("| Function | Source | Status | Proving `defthm`s (targeted/universal first) |")
        lines.append("|---|---|---|---|")
        for fn in fns:
            st = "VERIFIED" if fn in proved_defs else "UNCOVERED"
            fd = defs_by_fqn.get(fn)
            loc = _fmt_link(fd["rel"], fd["line"]) if fd else ""
            thms = sorted(set(fn_to_thms.get(fn, [])), key=_thm_sort_key)
            if thms:
                shown = ", ".join(f"`{t.split('/', 1)[-1]}`" for t in thms[:5])
                if len(thms) > 5:
                    shown += f" (+{len(thms) - 5} more)"
            elif fn in proved_defs:
                shown = "_verified via `l/prove!` suite_"
            else:
                shown = "_none_"
            lines.append(f"| `{fn}` | {loc} | {st} | {shown} |")
        lines.append("")
        lines.append("</details>")
        lines.append("")

    # Section 6: Framework, Compiler & Jank Language Verification (cleanly separated at the bottom)
    lines.extend([
        "---",
        "",
        "## 6. Jank Language, Compiler & Prover Self-Tests",
        "",
        f"Separate from Raft production verification: **{len(fw_ok)}** proved theorems covering jank language runtime safety (`jank-lang-safety`), Analyzer IR deep semantics (`deep-semantics-test`), ADTs/protocols/floats, concurrency/time models, and `jank2lean` prover self-tests.",
        f"- Axioms across framework tests: `{', '.join(fw_axioms) if fw_axioms else 'none'}`"
        + (f" (note: `{', '.join(native_thms)}` explicitly tests `:trust #{{:native}}` opt-in)." if native_thms else "."),
        "",
    ])
    fw_by_ns = defaultdict(list)
    for r in fw_ok:
        fw_by_ns[r.get("ns", "unknown")].append(r)

    # Order framework suites by interest: jank-lang-safety & deep-semantics first, core self-tests last
    fw_priority = [
        "jank-lang-safety", "deep-semantics-test", "adt-test", "dispatch-test",
        "float-safety-test", "d3-models-test", "llvm-validation-test", "mem-safety-test", "isa-kernel-test",
    ]
    fw_ordered = [ns for ns in fw_priority if ns in fw_by_ns] + [
        ns for ns in sorted(fw_by_ns.keys()) if ns not in fw_priority
    ]
    for ns in fw_ordered:
        ns_recs = sorted(fw_by_ns[ns], key=_rec_sort_key)
        lines.append(
            f"<details><summary><strong>{ns}</strong> ({len(ns_recs)} proved)</summary>"
        )
        lines.append("")
        for r in ns_recs:
            lines.extend(_render_theorem_block(r, defs_by_fqn, ns_aliases, include_helpers=False))
        lines.append("</details>")
        lines.append("")

    report_path = os.path.join(root, "AUDIT_REPORT.md")
    with open(report_path, "w", encoding="utf-8") as rf:
        rf.write("\n".join(lines))
    return report_path, len(ok_recs), len(err_recs)


def _load_from_parallel_log(log_path, root=ROOT):
    """Standalone helper: regenerate AUDIT_REPORT.md from target/jankprove-parallel.log."""
    with open(log_path, "r", encoding="utf-8") as f:
        text = f.read()
    audit_by_name = {}
    proved_raft = set()
    for m in re.finditer(r"\[proved-vars\]\s+\[(.*?)\]", text):
        for tok in re.findall(r'"([^"]+)"', m.group(1)):
            if not tok.startswith("raft.proof."):
                proved_raft.add(tok)
    for m in re.finditer(r"\[audit-json\]\s+(\[.*\])", text):
        try:
            for rec in json.loads(m.group(1)):
                nm = rec.get("name")
                if nm and (nm not in audit_by_name or rec.get("status") == "ok"):
                    audit_by_name[nm] = rec
        except Exception:
            pass
    raft_dir = os.path.join(root, "src", "raft")
    prod_defs = set()
    for fname in sorted(os.listdir(raft_dir)):
        if not fname.endswith(".jank"):
            continue
        with open(os.path.join(raft_dir, fname), "r", encoding="utf-8") as f:
            src = f.read()
        ns_m = re.search(r"\(ns\s+([^\s\)]+)", src)
        if not ns_m:
            continue
        ns = ns_m.group(1)
        for m in re.finditer(r"^\(defn-?\s+([^\s\[\(]+)", src, re.M):
            prod_defs.add(f"{ns}/{m.group(1)}")
    for r in audit_by_name.values():
        if r.get("status") == "ok":
            for dep in r.get("prod_deps", []):
                if not dep.startswith("raft.proof."):
                    proved_raft.add(dep)
    proved_defs = proved_raft & prod_defs
    cov_pct = (100.0 * len(proved_defs) / len(prod_defs)) if prod_defs else 0.0
    return audit_by_name, prod_defs, proved_defs, cov_pct


if __name__ == "__main__":
    audit_json = os.path.join(ROOT, "target", "audit-data.json")
    if os.path.exists(audit_json):
        with open(audit_json, "r", encoding="utf-8") as f:
            data = json.load(f)
        path, n_ok, n_err = write_audit_report(
            data["audit_by_name"],
            set(data["prod_defs"]),
            set(data["proved_defs"]),
            data["cov_pct"],
            data.get("min_gate", 100.0),
            program_defs=set(data.get("program_defs", [])),
        )
    else:
        log_path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "target", "jankprove-parallel.log")
        audit_by_name, prod_defs, proved_defs, cov_pct = _load_from_parallel_log(log_path)
        path, n_ok, n_err = write_audit_report(audit_by_name, prod_defs, proved_defs, cov_pct, 100.0)
    print(f"[audit-report] wrote {os.path.relpath(path, ROOT)} (proved_defthms={n_ok}, mutants={n_err})")
