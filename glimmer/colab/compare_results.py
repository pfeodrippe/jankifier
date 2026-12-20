#!/usr/bin/env python3
"""Compare multiple colab-eval JSON result files (and optionally jankifier trials-out results.edn)
side by side, highlighting quality diffs (e.g. BF16 vs NVFP4 QAD) and speed/VRAM tradeoffs.
"""
import argparse
import glob
import json
import re
from pathlib import Path


def render_eval_comparison(paths):
    runs = [json.loads(Path(p).read_text()) for p in sorted(paths)]
    if not runs:
        return "No JSON evaluation files found.\n"

    lines = ["# Model Evaluation Comparison (Colab G4 / OpenAI-Compatible)", ""]
    lines.append("## 1. Overall Summary")
    lines.append("")
    lines.append("| Run Label | Effort | Pass Rate | Avg TTFT | Avg Decode | Total Out Tok | Cold Load | Peak VRAM |")
    lines.append("|---|---:|---:|---:|---:|---:|---:|---:|")
    for r in runs:
        load_s = f"{r['cold_load_s']:.1f}s" if r.get("cold_load_s") is not None else "—"
        vram = f"{r['vram_peak_mib']/1024:.1f} GB" if r.get("vram_peak_mib") else "—"
        lines.append(
            f"| `{r['label']}` | `{r.get('reasoning_effort') or 'default'}` | "
            f"**{r['passed']}/{r['total']} ({r['pass_rate_pct']}%)** | "
            f"{r['avg_ttft_ms']} ms | {r['avg_decode_tok_s']} tok/s | "
            f"{r['total_completion_tokens']} | {load_s} | {vram} |"
        )

    cats = sorted({c for r in runs for c in r.get("by_category", {})})
    lines += ["", "## 2. Pass Rate by Category", ""]
    lines.append("| Category | " + " | ".join(f"`{r['label']}`" for r in runs) + " |")
    lines.append("|---|" + "|".join("---:" for _ in runs) + "|")
    for c in cats:
        row = []
        for r in runs:
            d = r.get("by_category", {}).get(c)
            row.append(f"{d['passed']}/{d['total']}" if d else "—")
        lines.append(f"| `{c}` | " + " | ".join(row) + " |")

    task_ids = [t["id"] for t in runs[0].get("tasks", [])]
    for r in runs[1:]:
        for t in r.get("tasks", []):
            if t["id"] not in task_ids:
                task_ids.append(t["id"])

    lines += ["", "## 3. Per-Task Breakdown & Diffs", ""]
    lines.append("| Task | " + " | ".join(f"`{r['label']}`" for r in runs) + " |")
    lines.append("|---|" + "|".join("---" for _ in runs) + "|")
    diffs = []
    for tid in task_ids:
        cells = []
        outcomes = []
        for r in runs:
            t = next((x for x in r.get("tasks", []) if x["id"] == tid), None)
            if not t:
                cells.append("—")
                outcomes.append(None)
            else:
                mark = "PASS" if t["ok"] else "FAIL"
                cells.append(f"{mark} ({t['decode_tok_s']} t/s, {t['total_s']}s)")
                outcomes.append(t["ok"])
        lines.append(f"| `{tid}` | " + " | ".join(cells) + " |")
        non_none = {o for o in outcomes if o is not None}
        if len(non_none) > 1:
            diffs.append((tid, list(zip([r["label"] for r in runs], outcomes))))

    if diffs:
        lines += ["", "### Tasks Where Models Disagreed", ""]
        for tid, pairs in diffs:
            summary = ", ".join(f"`{lbl}`={'PASS' if ok else 'FAIL'}" for lbl, ok in pairs if ok is not None)
            lines.append(f"- **`{tid}`**: {summary}")
    else:
        lines += ["", "_All compared runs agreed on every task._"]

    return "\n".join(lines) + "\n"


def parse_edn_trials(edn_path):
    """Lightweight parser for jankifier/trials-out/*/results.edn lines."""
    rows = []
    text = Path(edn_path).read_text()
    for line in text.splitlines():
        line = line.strip()
        if not line.startswith("{"):
            continue
        def get_field(k):
            m = re.search(rf":{k}\s+(\"[^\"]*\"|[^\s\}},]+)", line)
            return m.group(1).strip('",') if m else None
        rows.append({
            "task": get_field("task"),
            "mode": get_field("mode"),
            "seed": get_field("seed"),
            "model": get_field("model") or Path(edn_path).parent.name,
            "verified": get_field("verified"),
            "right": get_field("right"),
            "tokens": get_field("tokens"),
            "seconds": get_field("seconds"),
        })
    return rows


def render_edn_comparison(edn_paths):
    if not edn_paths:
        return ""
    lines = ["", "## 4. Jankifier Graded Trials (`results.edn`)", ""]
    lines.append("| Directory | Model | Trials | Graded Right | Verified OK | Avg Sec | Avg Tokens |")
    lines.append("|---|---|---:|---:|---:|---:|---:|")
    for p in sorted(edn_paths):
        rows = parse_edn_trials(p)
        if not rows:
            continue
        n = len(rows)
        right = sum(1 for r in rows if r["right"] == "true")
        ver_rows = [r for r in rows if r["mode"] == ":verified"]
        ver_ok = sum(1 for r in ver_rows if r["verified"] == "true")
        secs = [float(r["seconds"]) for r in rows if r["seconds"] and r["seconds"] != "nil"]
        toks = [int(float(r["tokens"])) for r in rows if r["tokens"] and r["tokens"] != "nil"]
        avg_s = f"{sum(secs)/len(secs):.1f}s" if secs else "—"
        avg_t = f"{sum(toks)/len(toks):.0f}" if toks else "—"
        ver_str = f"{ver_ok}/{len(ver_rows)}" if ver_rows else "—"
        lines.append(
            f"| `{Path(p).parent.name}` | `{rows[0]['model']}` | {n} | "
            f"**{right}/{n}** | {ver_str} | {avg_s} | {avg_t} |"
        )
    return "\n".join(lines) + "\n"


def main():
    p = argparse.ArgumentParser(description="Compare colab-eval JSON and jankifier results.edn outputs.")
    p.add_argument("inputs", nargs="*", help="Result JSON paths or globs (default: results/*.json)")
    p.add_argument("--edn", nargs="*", default=[], help="Optional jankifier results.edn files to include")
    p.add_argument("--out", default="", help="Optional path to write Markdown report")
    args = p.parse_args()

    json_paths = []
    for pat in (args.inputs or [str(Path(__file__).with_name("results") / "*.json")]):
        json_paths.extend(glob.glob(pat))

    edn_paths = []
    for pat in args.edn:
        edn_paths.extend(glob.glob(pat))

    md = render_eval_comparison(json_paths) + render_edn_comparison(edn_paths)
    if args.out:
        Path(args.out).parent.mkdir(parents=True, exist_ok=True)
        Path(args.out).write_text(md)
        print(f"Wrote comparison report -> {args.out}")
    print(md)


if __name__ == "__main__":
    main()
