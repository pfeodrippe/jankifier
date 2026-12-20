#!/usr/bin/env python3
"""Benchmark OpenAI-compatible / vLLM endpoints (e.g. Muse Glimmer 1.5 BF16 vs NVFP4, Inkling 2 Mini)
on jank DSL, Lean 4 proofs, counterexample detection, systems/DST debugging, and structured JSON.

Collects per-task & aggregate metrics:
  - pass rate (overall & by category)
  - TTFT (ms), total latency (s), decode throughput (tok/s)
  - prompt / reasoning / completion tokens
  - peak GPU VRAM (MiB) via nvidia-smi (when running on GPU host)
  - optional live Lean 4 typechecking (when `lean` or LEAN_BIN is available)
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path


def query_gpu_vram_mib():
    """Return (used_mib, total_mib, gpu_name) from nvidia-smi or (None, None, None)."""
    if not shutil.which("nvidia-smi"):
        return None, None, None
    try:
        out = subprocess.check_output(
            [
                "nvidia-smi",
                "--query-gpu=memory.used,memory.total,name",
                "--format=csv,noheader,nounits",
            ],
            text=True,
            timeout=5,
        ).strip()
        first = out.splitlines()[0]
        used, total, name = [x.strip() for x in first.split(",", 2)]
        return int(used), int(total), name
    except Exception:
        return None, None, None


def extract_code_block(text, allowed_langs):
    """Extract the first fenced code block matching allowed_langs (or any if '' in allowed_langs)."""
    pattern = re.compile(r"```([a-zA-Z0-9_-]*)\s*\n(.*?)```", re.DOTALL)
    matches = pattern.findall(text)
    if not matches:
        return None, None
    allowed = {l.lower() for l in allowed_langs}
    for lang, body in matches:
        if lang.lower() in allowed or "" in allowed:
            return lang.lower(), body
    return matches[0][0].lower(), matches[0][1]


def check_balanced_parens(code):
    """Check balanced (), [], {} in Clojure/jank ignoring strings and ; line comments."""
    stack = []
    pairs = {")": "(", "]": "[", "}": "{"}
    in_str = False
    escaped = False
    in_comment = False
    for ch in code:
        if in_comment:
            if ch == "\n":
                in_comment = False
            continue
        if in_str:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_str = False
            continue
        if ch == ";":
            in_comment = True
        elif ch == '"':
            in_str = True
        elif ch in "([{":
            stack.append(ch)
        elif ch in ")]}":
            if not stack or stack[-1] != pairs[ch]:
                return False, f"mismatched closing '{ch}'"
            stack.pop()
    if in_str:
        return False, "unterminated string literal"
    if stack:
        return False, f"unclosed delimiters: {''.join(stack)}"
    return True, "balanced"


def find_lean_bin():
    for cand in (
        os.environ.get("LEAN_BIN"),
        "/Users/pfeodrippe/dev/lean4/build/release/stage1/bin/lean",
        shutil.which("lean"),
    ):
        if cand and os.path.isfile(cand) and os.access(cand, os.X_OK):
            return cand
    return None


def check_lean4_compile(code):
    lean_bin = find_lean_bin()
    if not lean_bin:
        return True, "skipped (lean binary not found on this host)"
    with tempfile.NamedTemporaryFile("w", suffix=".lean", delete=False) as f:
        f.write(code)
        tmp = f.name
    try:
        proc = subprocess.run(
            [lean_bin, tmp],
            capture_output=True,
            text=True,
            timeout=60,
        )
        if proc.returncode == 0:
            return True, f"typechecked cleanly ({Path(lean_bin).name})"
        err = (proc.stdout + "\n" + proc.stderr).strip()
        return False, "lean error: " + err[:400]
    except subprocess.TimeoutExpired:
        return False, "lean timed out (>60s)"
    finally:
        try:
            os.unlink(tmp)
        except OSError:
            pass


def check_strict_json_strategy(text):
    raw = text.strip()
    if raw.startswith("```"):
        return False, "wrapped in markdown fence instead of raw JSON"
    try:
        obj = json.loads(raw)
    except json.JSONDecodeError as e:
        return False, f"invalid JSON: {e}"
    if not isinstance(obj, dict):
        return False, "top-level is not a JSON object"
    if not isinstance(obj.get("name"), str) or not obj["name"].strip():
        return False, "missing non-empty string 'name'"
    plan = obj.get("plan")
    if not isinstance(plan, dict):
        return False, "missing object 'plan'"
    expected = [
        ("slatedb.ttl_ms", 3, 0),
        ("slatedb.clone_compaction_gc", 2, 1),
        ("slatedb.l0_max_ssts", 3, 0),
    ]
    for key, n_buckets, max_idx in expected:
        buckets = plan.get(key)
        if not isinstance(buckets, list) or len(buckets) != n_buckets:
            return False, f"{key} must have {n_buckets} buckets"
        weights = []
        for b in buckets:
            if not (isinstance(b, list) and len(b) == 3 and all(isinstance(x, (int, float)) for x in b)):
                return False, f"{key} bucket {b!r} is not [low, high, weight]"
            if b[2] <= 0:
                return False, f"{key} weight must be > 0 (got {b[2]})"
            weights.append(float(b[2]))
        if weights[max_idx] != max(weights) or weights.count(max(weights)) > 1:
            return False, f"{key} bucket {max_idx} is not strictly heaviest ({weights})"
    pats = obj.get("priority_patterns")
    if not isinstance(pats, list) or not all(isinstance(x, str) for x in pats):
        return False, "priority_patterns must be list of strings"
    joined = " ".join(pats)
    if "admin.rs" not in joined or "detach_gc" not in joined:
        return False, f"priority_patterns missing admin.rs or detach_gc: {pats}"
    return True, "valid strategy JSON and invariants"


def evaluate_checks(task, answer_text):
    results = []
    code_cache = None
    for chk in task.get("checks", []):
        ctype = chk["type"]
        desc = chk.get("desc", ctype)
        if ctype == "code_block":
            lang, body = extract_code_block(answer_text, chk.get("lang", [""]))
            ok = body is not None and len(body.strip()) > 0
            code_cache = body
            results.append({"type": ctype, "desc": desc, "ok": ok, "detail": f"lang={lang}" if ok else "no code block"})
        elif ctype == "regex":
            flags = re.MULTILINE | (re.IGNORECASE if "i" in chk.get("flags", "") else 0)
            ok = bool(re.search(chk["pattern"], answer_text, flags))
            results.append({"type": ctype, "desc": desc, "ok": ok, "detail": chk["pattern"]})
        elif ctype == "not_regex":
            flags = re.MULTILINE | (re.IGNORECASE if "i" in chk.get("flags", "") else 0)
            m = re.search(chk["pattern"], answer_text, flags)
            ok = m is None
            results.append({"type": ctype, "desc": desc, "ok": ok, "detail": "clean" if ok else f"matched {m.group(0)!r}"})
        elif ctype == "balanced_parens":
            target = code_cache if code_cache is not None else answer_text
            ok, detail = check_balanced_parens(target)
            results.append({"type": ctype, "desc": desc, "ok": ok, "detail": detail})
        elif ctype == "lean4_compile":
            target = code_cache
            if target is None:
                _, target = extract_code_block(answer_text, ["lean", "lean4", ""])
            if not target:
                ok, detail = False, "no lean code block to compile"
            else:
                ok, detail = check_lean4_compile(target)
            results.append({"type": ctype, "desc": desc, "ok": ok, "detail": detail})
        elif ctype == "strict_json_strategy":
            ok, detail = check_strict_json_strategy(answer_text)
            results.append({"type": ctype, "desc": desc, "ok": ok, "detail": detail})
        else:
            results.append({"type": ctype, "desc": desc, "ok": False, "detail": f"unknown check {ctype}"})
    all_ok = all(r["ok"] for r in results)
    return all_ok, results


def call_chat_streaming(api_url, api_key, model, system_prompt, user_prompt,
                        temperature=0.0, max_tokens=8192, reasoning_effort=None, timeout=600):
    url = api_url.rstrip("/") + "/chat/completions"
    payload = {
        "model": model,
        "messages": [
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": user_prompt},
        ],
        "temperature": temperature,
        "max_tokens": max_tokens,
        "stream": True,
        "stream_options": {"include_usage": True},
    }
    if reasoning_effort:
        payload["reasoning_effort"] = reasoning_effort

    headers = {"Content-Type": "application/json"}
    if api_key:
        headers["Authorization"] = f"Bearer {api_key}"

    req = urllib.request.Request(url, data=json.dumps(payload).encode("utf-8"), headers=headers)
    t0 = time.perf_counter()
    first_token_at = None
    content_parts = []
    reasoning_parts = []
    usage = {}
    finish_reason = None

    with urllib.request.urlopen(req, timeout=timeout) as resp:
        for raw_line in resp:
            line = raw_line.decode("utf-8", errors="replace").strip()
            if not line or not line.startswith("data:"):
                continue
            data_str = line[5:].strip()
            if data_str == "[DONE]":
                break
            try:
                chunk = json.loads(data_str)
            except json.JSONDecodeError:
                continue
            if chunk.get("usage"):
                usage = chunk["usage"]
            choices = chunk.get("choices") or []
            if not choices:
                continue
            choice = choices[0]
            if choice.get("finish_reason"):
                finish_reason = choice["finish_reason"]
            delta = choice.get("delta") or {}
            rc = delta.get("reasoning_content") or delta.get("reasoning")
            ct = delta.get("content")
            if rc:
                if first_token_at is None:
                    first_token_at = time.perf_counter()
                reasoning_parts.append(rc)
            if ct:
                if first_token_at is None:
                    first_token_at = time.perf_counter()
                content_parts.append(ct)

    t1 = time.perf_counter()
    total_s = t1 - t0
    ttft_ms = (first_token_at - t0) * 1000.0 if first_token_at is not None else total_s * 1000.0
    decode_s = max(1e-6, (t1 - first_token_at) if first_token_at is not None else total_s)

    content = "".join(content_parts)
    reasoning = "".join(reasoning_parts)
    prompt_toks = usage.get("prompt_tokens", 0)
    comp_toks = usage.get("completion_tokens", 0)
    comp_details = usage.get("completion_tokens_details") or {}
    reasoning_toks = comp_details.get("reasoning_tokens", 0)
    if comp_toks == 0:
        comp_toks = max(1, (len(content) + len(reasoning)) // 4)
    tok_s = comp_toks / decode_s

    return {
        "content": content,
        "reasoning": reasoning,
        "finish_reason": finish_reason,
        "ttft_ms": round(ttft_ms, 1),
        "total_s": round(total_s, 2),
        "decode_tok_s": round(tok_s, 1),
        "prompt_tokens": prompt_toks,
        "completion_tokens": comp_toks,
        "reasoning_tokens": reasoning_toks,
    }


def main():
    p = argparse.ArgumentParser(description="Evaluate an OpenAI/vLLM model on jank, Lean 4 proofs, and systems tasks.")
    p.add_argument("--api-url", default="http://127.0.0.1:8000/v1")
    p.add_argument("--api-key", default=os.environ.get("HARNESS_API_KEY", "vllm-local"))
    p.add_argument("--model", required=True, help="Model ID served by vLLM")
    p.add_argument("--label", required=True, help="Short label for this run (e.g. glimmer15-bf16, glimmer15-nvfp4-dflash)")
    p.add_argument("--tasks", default=str(Path(__file__).with_name("tasks.json")))
    p.add_argument("--out", required=True, help="Path to write JSON results")
    p.add_argument("--reasoning-effort", default="high", help="low, medium, high, xhigh, max, or 'none' to omit")
    p.add_argument("--temperature", type=float, default=0.0)
    p.add_argument("--max-tokens", type=int, default=8192)
    p.add_argument("--cold-load-s", type=float, default=None, help="Optional cold server startup time in seconds")
    p.add_argument("--only", default="", help="Optional comma-separated subset of task IDs")
    args = p.parse_args()

    suite = json.loads(Path(args.tasks).read_text())
    tasks = suite["tasks"]
    if args.only:
        wanted = {x.strip() for x in args.only.split(",") if x.strip()}
        tasks = [t for t in tasks if t["id"] in wanted]

    effort = None if args.reasoning_effort in ("", "none", "null") else args.reasoning_effort
    used0, total_vram, gpu_name = query_gpu_vram_mib()
    peak_vram = used0 or 0

    print(f"=== EVAL: {args.label} ({args.model}) effort={effort} tasks={len(tasks)} gpu={gpu_name} ===", flush=True)
    task_results = []
    for idx, task in enumerate(tasks, 1):
        print(f"[{idx}/{len(tasks)}] {task['id']} ({task['category']}) ... ", end="", flush=True)
        try:
            resp = call_chat_streaming(
                args.api_url,
                args.api_key,
                args.model,
                task["system"],
                task["prompt"],
                temperature=args.temperature,
                max_tokens=args.max_tokens,
                reasoning_effort=effort,
            )
            ok, checks = evaluate_checks(task, resp["content"])
            error = None
        except Exception as e:
            resp = {
                "content": "",
                "reasoning": "",
                "finish_reason": "error",
                "ttft_ms": 0.0,
                "total_s": 0.0,
                "decode_tok_s": 0.0,
                "prompt_tokens": 0,
                "completion_tokens": 0,
                "reasoning_tokens": 0,
            }
            ok, checks = False, []
            error = str(e)

        used_now, _, _ = query_gpu_vram_mib()
        if used_now and used_now > peak_vram:
            peak_vram = used_now

        status = "PASS" if ok else "FAIL"
        failed_descs = [c["desc"] for c in checks if not c["ok"]]
        extra = f" failed={failed_descs}" if failed_descs else (f" err={error}" if error else "")
        print(
            f"{status} | ttft={resp['ttft_ms']}ms | {resp['decode_tok_s']} tok/s | "
            f"out={resp['completion_tokens']} tok | {resp['total_s']}s{extra}",
            flush=True,
        )
        task_results.append({
            "id": task["id"],
            "category": task["category"],
            "title": task["title"],
            "ok": ok,
            "error": error,
            "checks": checks,
            **resp,
        })

    n = len(task_results)
    passed = sum(1 for r in task_results if r["ok"])
    avg_ttft = round(sum(r["ttft_ms"] for r in task_results) / max(1, n), 1)
    avg_tok_s = round(sum(r["decode_tok_s"] for r in task_results) / max(1, n), 1)
    tot_tokens = sum(r["completion_tokens"] for r in task_results)
    tot_s = round(sum(r["total_s"] for r in task_results), 2)

    by_cat = {}
    for r in task_results:
        c = by_cat.setdefault(r["category"], {"passed": 0, "total": 0})
        c["total"] += 1
        if r["ok"]:
            c["passed"] += 1

    summary = {
        "label": args.label,
        "model": args.model,
        "reasoning_effort": effort,
        "suite": suite["suite"],
        "gpu": gpu_name,
        "vram_total_mib": total_vram,
        "vram_peak_mib": peak_vram or None,
        "cold_load_s": args.cold_load_s,
        "lean_verified": find_lean_bin() is not None,
        "passed": passed,
        "total": n,
        "pass_rate_pct": round(100.0 * passed / max(1, n), 1),
        "avg_ttft_ms": avg_ttft,
        "avg_decode_tok_s": avg_tok_s,
        "total_completion_tokens": tot_tokens,
        "total_eval_s": tot_s,
        "by_category": by_cat,
        "tasks": task_results,
    }

    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(summary, indent=2))
    print(
        f"\nSUMMARY [{args.label}]: {passed}/{n} ({summary['pass_rate_pct']}%) | "
        f"avg_ttft={avg_ttft}ms | avg_decode={avg_tok_s} tok/s | "
        f"peak_vram={peak_vram} MiB | saved -> {out_path}",
        flush=True,
    )


if __name__ == "__main__":
    main()
