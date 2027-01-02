#!/usr/bin/env python3
"""
Build a massive, strict zero-leakage step-by-step Lean 4 tactic dataset for
jank2lean by tracing EVERY verified proof across raft/, db/, hitchhikers-guide/,
and disk caches with `TraceTactics.lean` in parallel.

Key guarantees:
  1. STRICT ZERO LEAKAGE: Excludes ANY file whose `jank_proved` matches a
     held-out benchmark theorem AND excludes ANY traced step inside an embedded
     `jank_lemma_*` whose statement matches a held-out benchmark theorem.
  2. CAUSAL COMPACT CONTEXT: For each traced `(goal, tactic)` at byte offset `pos`,
     only `JankModel` declarations defined BEFORE `pos` are visible, ranked by
     deterministic identifier overlap with `goal` (the exact same selector used
     at inference time in `prove_tree.jank`!).
  3. EXACT BPE LENGTH CAP: Filters by exact Goedel-Prover-V2-8B BPE token count
     (`<= 1950` tokens, well under `max_seq_length: 2048`) so `mask_prompt: true`
     NEVER truncates assistant tokens or produces NaN loss.
"""
import argparse
import concurrent.futures
import glob
import hashlib
import json
import os
import random
import re
import shutil
import subprocess
import sys
import time

STD_AXIOMS = {"propext", "Classical.choice", "Quot.sound"}
LEAN_BIN = "lean"
LEAN_TOOLCHAIN = "+leanprover/lean4:v4.38.0-rc2"
TRACE_LEAN = "/Users/pfeodrippe/dev/jankifier/jank2lean/tools/TraceTactics.lean"


def parse_key_file(path: str):
    data = open(path, "rb").read()
    nl = data.find(b"\n")
    if nl < 0 or not data[:nl].startswith(b"count="):
        return None
    n = int(data[:nl].split(b"=")[1])
    pos = nl + 1
    chunks = []
    for _ in range(n):
        colon = data.find(b":", pos)
        if colon < 0:
            return None
        length = int(data[pos:colon])
        start = colon + 1
        end = start + length
        chunks.append(data[start:end].decode("utf-8", errors="replace"))
        pos = end
        if pos < len(data) and data[pos : pos + 1] == b"\n":
            pos += 1
    return chunks


def parse_edn_status(path: str):
    if not os.path.exists(path):
        return False, []
    txt = open(path, "r", encoding="utf-8", errors="replace").read()
    if ":status :ok" not in txt:
        return False, []
    m = re.search(r":axioms\s+\[([^\]]*)\]", txt)
    axioms = re.findall(r'"([^"]+)"', m.group(1)) if m else []
    if any(a not in STD_AXIOMS for a in axioms):
        return False, axioms
    return True, axioms


def normalize_ws(s: str) -> str:
    return re.sub(r"\s+", " ", s).strip()


def load_holdout_stmts(holdout_dir: str):
    stmts = []
    if not holdout_dir or not os.path.isdir(holdout_dir):
        return stmts
    for p in sorted(glob.glob(os.path.join(holdout_dir, "*.prefix"))):
        txt = open(p).read()
        sm = re.search(r"theorem\s+jank_proved\s*:(.*?):=\s*by", txt, re.S)
        if sm:
            stmts.append(normalize_ws(sm.group(1)))
    return stmts


def matches_holdout(stmt: str, holdout_stmts) -> bool:
    if not stmt:
        return False
    for h in holdout_stmts:
        if stmt == h:
            return True
        if len(h) > 40 and (h in stmt or stmt in h):
            return True
    return False


def strip_import(src: str) -> str:
    if src.startswith("import JankPrelude\n"):
        return src[len("import JankPrelude\n") :]
    return src


def parse_declarations(src_no_import: str):
    """Parse top-level declarations in `src_no_import` with their UTF-8 byte offsets.
    Returns:
      - decls: list of (byte_off, kind, name, compact_text, idents_set)
      - theorems: list of (byte_off, name, normalized_stmt)
    """
    # Compute line start UTF-8 byte offsets
    lines = src_no_import.splitlines(keepends=True)
    line_offs = []
    off = 0
    for ln in lines:
        line_offs.append(off)
        off += len(ln.encode("utf-8"))

    decls = []
    theorems = []
    n = len(lines)
    i = 0
    while i < n:
        ln = lines[i]
        s = ln.lstrip()
        # Only top-level declarations (0 indent inside JankModel / JankCheck)
        if ln and not ln[0].isspace():
            # 1. `theorem <name> : ... := by`
            m_thm = re.match(r"^theorem\s+([A-Za-z0-9_.']+)\s*:(.*)", ln)
            if m_thm:
                tname = m_thm.group(1)
                start_off = line_offs[i]
                # Accumulate signature up to `:= by` (or `:=`)
                sig_lines = [ln.rstrip()]
                j = i + 1
                while ":= by" not in " ".join(sig_lines) and ":=" not in " ".join(sig_lines) and j < n and j < i + 12:
                    sig_lines.append(lines[j].rstrip())
                    j += 1
                full_sig = " ".join(x.strip() for x in sig_lines)
                sm = re.search(r"theorem\s+[A-Za-z0-9_.']+\s*:(.*?)(?::=\s*by|:=|$)", full_sig)
                stmt_norm = normalize_ws(sm.group(1)) if sm else ""
                theorems.append((start_off, tname, stmt_norm))
                # Include `jank_lemma_*` signatures (skip `_ite` simp boilerplate & `jank_proved`)
                if tname.startswith("jank_lemma_") and not tname.endswith("_ite"):
                    compact = f"theorem {tname} : {stmt_norm}"
                    if len(compact) > 360:
                        compact = compact[:357] + "..."
                    idents = set(re.findall(r"[A-Za-z_][A-Za-z0-9_.']*", compact))
                    decls.append((start_off, "lemma", tname, compact, idents))
                i = j
                continue

            # 2. `structure <Name>` or `inductive <Name>`
            m_st = re.match(r"^(structure|inductive)\s+([A-Za-z0-9_.']+)", ln)
            if m_st:
                kind, name = m_st.group(1), m_st.group(2)
                start_off = line_offs[i]
                body_lines = [ln.strip()]
                j = i + 1
                while j < n and (lines[j].startswith("  ") or lines[j].startswith("\t") or lines[j].strip().startswith("|")):
                    stripped = lines[j].strip()
                    if stripped and not stripped.startswith("deriving"):
                        body_lines.append(stripped)
                    j += 1
                compact = " ; ".join(body_lines)
                if len(compact) > 300:
                    compact = compact[:297] + "..."
                idents = set(re.findall(r"[A-Za-z_][A-Za-z0-9_.']*", compact))
                decls.append((start_off, kind, name, compact, idents))
                i = j
                continue

            # 3. `def <name>` or `abbrev <name>`
            m_def = re.match(r"^(?:partial\s+|noncomputable\s+)?(def|abbrev)\s+([A-Za-z0-9_.']+)", ln)
            if m_def:
                kind, name = m_def.group(1), m_def.group(2)
                start_off = line_offs[i]
                body_lines = [ln.strip()]
                j = i + 1
                while j < n and (lines[j].startswith("  ") or lines[j].startswith("\t")):
                    if lines[j].strip():
                        body_lines.append(lines[j].strip())
                    j += 1
                compact = " ".join(body_lines)
                if len(compact) > 320:
                    compact = compact[:317] + "..."
                idents = set(re.findall(r"[A-Za-z_][A-Za-z0-9_.']*", compact))
                decls.append((start_off, kind, name, compact, idents))
                i = j
                continue
        i += 1
    return decls, theorems


def select_compact_context(decls, pos_byte: int, goal_str: str, char_budget: int = 2600) -> str:
    """Deterministic relevance-ranked causal context selector (used identically at train & test!)."""
    prior = [d for d in decls if d[0] < pos_byte]
    if not prior:
        return "(none)"
    goal_idents = set(re.findall(r"[A-Za-z_][A-Za-z0-9_.']*", goal_str))

    # 1-hop expansion: if a def/structure name appears in goal, boost identifiers in its body too
    hop1_idents = set(goal_idents)
    for _off, _kind, name, _txt, idents in prior:
        if name in goal_idents:
            hop1_idents.update(idents)

    scored = []
    for idx, (off, kind, name, txt, idents) in enumerate(prior):
        score = 25 if kind == "lemma" else 0
        if name in goal_idents:
            score += 20
        elif name in hop1_idents:
            score += 8
        overlap = len(idents & goal_idents)
        score += min(overlap, 10)
        if kind == "lemma":
            score += min(len(idents & hop1_idents), 8)
        scored.append((score, idx, txt))

    # Always keep high-scoring items first, then preserve original declaration order
    scored.sort(key=lambda x: (-x[0], x[1]))
    chosen = []
    used = 0
    for sc, idx, txt in scored:
        if sc <= 0 and used > char_budget // 2:
            continue
        if used + len(txt) + 1 > char_budget:
            if chosen:
                continue
            txt = txt[:char_budget]
        chosen.append((idx, txt))
        used += len(txt) + 1
    chosen.sort(key=lambda x: x[0])
    return "\n".join(txt for _, txt in chosen) if chosen else "(none)"


def build_step_prompt(context_str: str, goal_str: str) -> str:
    return (
        "Given the available jank2lean defs/lemmas and the current Lean 4 goal state, "
        "output the exact next single Lean 4 tactic (core Lean 4 + JankPrelude, NO Mathlib, NO sorry).\n\n"
        f"Available defs/lemmas:\n```lean4\n{context_str}\n```\n\n"
        f"Current Lean 4 goal:\n```\n{goal_str}\n```\n\n"
        "Next tactic:"
    )


def build_step_answer(tactic: str) -> str:
    return f"<think>\n</think>\n{tactic}"


def run_trace_shard(shard_idx: int, list_path: str, out_path: str, lean_path: str):
    env = os.environ.copy()
    env["LEAN_PATH"] = lean_path
    t0 = time.time()
    with open(out_path, "w", encoding="utf-8") as fout:
        p = subprocess.run(
            [LEAN_BIN, LEAN_TOOLCHAIN, "--run", TRACE_LEAN, "--list", list_path],
            env=env,
            stdout=fout,
            stderr=subprocess.PIPE,
            text=True,
        )
    dt = time.time() - t0
    n_lines = sum(1 for _ in open(out_path, "r", encoding="utf-8"))
    return shard_idx, p.returncode, n_lines, dt, p.stderr[:300]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument(
        "--raw-dirs",
        nargs="*",
        default=[
            "/Users/pfeodrippe/dev/jankifier/qwen3/train/raw_raft",
            "/Users/pfeodrippe/dev/jankifier/qwen3/train/raw_db",
            "/Users/pfeodrippe/dev/jankifier/qwen3/train/raw_hhg",
        ],
    )
    ap.add_argument(
        "--cache-dirs",
        nargs="*",
        default=[
            "/Users/pfeodrippe/dev/jankifier/raft/target/lean-cache/checks",
            "/Users/pfeodrippe/dev/jankifier/db/target/lean-cache/checks",
            "/Users/pfeodrippe/dev/jankifier/jank2lean/target/lean-cache/checks",
        ],
    )
    ap.add_argument("--holdout-dir", default="/tmp/raft_bench/stripped")
    ap.add_argument("--lean-path", default="/tmp/raft_bench")
    ap.add_argument("--work-dir", default="/tmp/tactic_trace_work")
    ap.add_argument("--out-dir", default="/Users/pfeodrippe/dev/jankifier/qwen3/train/data_tactic")
    ap.add_argument(
        "--tokenizer",
        default="/Users/pfeodrippe/dev/jankifier/qwen3/models/hf-goedel-prover-v2-8b/tokenizer.json",
    )
    ap.add_argument("--workers", type=int, default=8)
    ap.add_argument("--max-tokens", type=int, default=1550)
    ap.add_argument("--char-budget", type=int, default=2600)
    ap.add_argument("--high-signal", action="store_true", help="Drop trivial intro/core-closer steps, normalize bare have to core Lean 4, and upsample rare structural steps in train.")
    ap.add_argument("--valid-frac", type=float, default=0.05)
    ap.add_argument("--seed", type=int, default=42)
    ap.add_argument("--reuse-traces", action="store_true", help="Skip re-running Lean if traces exist")
    args = ap.parse_args()

    holdout_stmts = load_holdout_stmts(args.holdout_dir)
    print(f"Loaded {len(holdout_stmts)} strict hold-out theorem statements from {args.holdout_dir}")

    inputs_dir = os.path.join(args.work_dir, "inputs")
    traces_dir = os.path.join(args.work_dir, "traces")
    os.makedirs(inputs_dir, exist_ok=True)
    os.makedirs(traces_dir, exist_ok=True)

    # 1. Gather unique verified .lean files (strictly excluding hold-out jank_proved files)
    seen_stmt = set()
    lean_files = []
    skipped_holdout_files = 0
    skipped_dup_files = 0

    def register_lean_source(src_text: str, tag: str):
        nonlocal skipped_holdout_files, skipped_dup_files
        m_thm = re.search(r"theorem\s+jank_proved\s*:(.*?):=\s*by", src_text, re.S)
        if not m_thm:
            return
        stmt = normalize_ws(m_thm.group(1))
        if matches_holdout(stmt, holdout_stmts):
            skipped_holdout_files += 1
            return
        if "sorry" in src_text.split("theorem jank_proved", 1)[1]:
            return
        h = hashlib.sha256(stmt.encode()).hexdigest()[:16]
        if h in seen_stmt:
            skipped_dup_files += 1
            return
        seen_stmt.add(h)
        out_p = os.path.join(inputs_dir, f"{len(lean_files):05d}_{tag}_{h}.lean")
        if not args.reuse_traces or not os.path.exists(out_p):
            body = src_text if src_text.startswith("import JankPrelude") else ("import JankPrelude\n" + src_text)
            with open(out_p, "w", encoding="utf-8") as f:
                f.write(body)
        lean_files.append(out_p)

    for rdir in args.raw_dirs:
        if not os.path.isdir(rdir):
            continue
        tag = os.path.basename(rdir)
        for fp in sorted(glob.glob(os.path.join(rdir, "*.lean"))):
            txt = open(fp, "r", encoding="utf-8", errors="replace").read()
            register_lean_source(txt, tag)

    for cdir in args.cache_dirs:
        if not os.path.isdir(cdir):
            continue
        tag = os.path.basename(os.path.dirname(os.path.dirname(os.path.dirname(cdir)))) + "_cache"
        for kp in sorted(glob.glob(os.path.join(cdir, "*.key"))):
            ep = kp[:-4] + ".edn"
            ok, _ = parse_edn_status(ep)
            if not ok:
                continue
            chunks = parse_key_file(kp)
            if not chunks or len(chunks) < 7:
                continue
            model_clean = chunks[5].lstrip()
            if model_clean.startswith("-- jank-block"):
                model_clean = model_clean.split("\n", 1)[1] if "\n" in model_clean else ""
            src = f"import JankPrelude\n{model_clean.rstrip()}\n\n{chunks[6]}\n"
            register_lean_source(src, tag)

    print(
        f"Prepared {len(lean_files)} unique verified Lean files "
        f"(skipped {skipped_holdout_files} holdout files, {skipped_dup_files} dup files)"
    )

    # 2. Trace in parallel with `TraceTactics.lean`
    shard_outs = []
    if not args.reuse_traces:
        n_workers = min(args.workers, max(1, len(lean_files)))
        shards = [[] for _ in range(n_workers)]
        for idx, p in enumerate(lean_files):
            shards[idx % n_workers].append(p)
        t0 = time.time()
        with concurrent.futures.ThreadPoolExecutor(max_workers=n_workers) as ex:
            futs = []
            for si, flist in enumerate(shards):
                lp = os.path.join(traces_dir, f"shard_{si}.list")
                op = os.path.join(traces_dir, f"shard_{si}.jsonl")
                with open(lp, "w", encoding="utf-8") as f:
                    f.write("\n".join(flist) + "\n")
                shard_outs.append(op)
                futs.append(ex.submit(run_trace_shard, si, lp, op, args.lean_path))
            for fut in concurrent.futures.as_completed(futs):
                si, rc, nl, dt, err = fut.result()
                print(f"  shard {si}: rc={rc} traced_steps={nl} time={dt:.1f}s" + (f" err={err!r}" if rc != 0 else ""))
        print(f"All {n_workers} tracing shards finished in {time.time() - t0:.1f}s")
    else:
        shard_outs = sorted(glob.glob(os.path.join(traces_dir, "shard_*.jsonl")))

    # 3. Parse source declarations & filter/format all traced tactic steps
    from tokenizers import Tokenizer
    tok = Tokenizer.from_file(args.tokenizer)

    parsed_cache = {}
    seen_step = set()
    examples = []
    stats = {
        "raw_steps": 0,
        "skipped_holdout_lemma": 0,
        "skipped_dup_step": 0,
        "skipped_too_long": 0,
        "kept": 0,
    }

    CORE_TRIVIAL = {"rfl", "simp", "simp []", "simp_all", "jank_omega", "omega", "grind", "assumption", "contradiction", "decide", "trivial"}

    for sp in shard_outs:
        for line in open(sp, "r", encoding="utf-8"):
            line = line.strip()
            if not line:
                continue
            try:
                rec = json.loads(line)
            except Exception:
                continue
            stats["raw_steps"] += 1
            fpath = rec["file"]
            pos = rec["pos"]
            goal = rec["goal"].strip()
            tac = rec["tactic"].strip()
            if not goal or not tac or "sorry" in tac or "admit" in tac:
                continue

            if args.high_signal:
                # Drop steps handled deterministically for free by prove_tree.jank:
                # 1. bare `intro ...` / `intros` (handled deterministically by normalize-hygiene!)
                if tac == "intros" or tac.startswith("intro "):
                    stats["skipped_trivial"] = stats.get("skipped_trivial", 0) + 1
                    continue
                # 2. pure 1-word core closers that close g0 immediately (handled by try-core-closers!)
                if tac in CORE_TRIVIAL and rec.get("goals_after", 1) < rec.get("goals_before", 1):
                    stats["skipped_trivial"] = stats.get("skipped_trivial", 0) + 1
                    continue
                # 3. Rewrite Mathlib-style bare `have h : T` into valid pure Lean 4.38 core syntax!
                if tac.startswith("have ") and ":" in tac and ":=" not in tac:
                    tac = f"({tac} := ?_; rotate_left)"

            if fpath not in parsed_cache:
                raw_src = open(fpath, "r", encoding="utf-8", errors="replace").read()
                parsed_cache[fpath] = parse_declarations(strip_import(raw_src))
            decls, theorems = parsed_cache[fpath]

            # Level 2 holdout check: find enclosing theorem at/before `pos`
            enclosing_stmt = ""
            for toff, _tname, tstmt in theorems:
                if toff <= pos:
                    enclosing_stmt = tstmt
                else:
                    break
            if matches_holdout(enclosing_stmt, holdout_stmts):
                stats["skipped_holdout_lemma"] += 1
                continue

            # Deduplicate identical (goal, tactic) pairs across files
            step_key = hashlib.sha256((goal + "\0" + tac).encode("utf-8")).hexdigest()
            if step_key in seen_step:
                stats["skipped_dup_step"] += 1
                continue

            ctx_str = select_compact_context(decls, pos, goal, char_budget=args.char_budget)
            user_msg = build_step_prompt(ctx_str, goal)
            asst_msg = build_step_answer(tac)
            full_chat = f"<|im_start|>user\n{user_msg}<|im_end|>\n<|im_start|>assistant\n{asst_msg}<|im_end|>\n"
            n_toks = len(tok.encode(full_chat, add_special_tokens=False).ids)
            if n_toks > args.max_tokens:
                # Retry with smaller context budget before skipping
                ctx_str = select_compact_context(decls, pos, goal, char_budget=1100)
                user_msg = build_step_prompt(ctx_str, goal)
                full_chat = f"<|im_start|>user\n{user_msg}<|im_end|>\n<|im_start|>assistant\n{asst_msg}<|im_end|>\n"
                n_toks = len(tok.encode(full_chat, add_special_tokens=False).ids)
                if n_toks > args.max_tokens:
                    stats["skipped_too_long"] += 1
                    continue

            seen_step.add(step_key)
            stats["kept"] += 1
            examples.append(
                {
                    "messages": [
                        {"role": "user", "content": user_msg},
                        {"role": "assistant", "content": asst_msg},
                    ],
                    "_file": fpath,
                    "_tokens": n_toks,
                    "_tactic": tac,
                }
            )

    # Split train/valid BY FILE (so validation checks genuine unseen theorems, not sibling steps!)
    by_file = {}
    for e in examples:
        by_file.setdefault(e["_file"], []).append(e)
    file_keys = list(by_file.keys())
    rng = random.Random(args.seed)
    rng.shuffle(file_keys)

    valid_ex, train_ex = [], []
    target_valid = max(100, int(len(examples) * args.valid_frac))
    for fk in file_keys:
        if len(valid_ex) < target_valid:
            valid_ex.extend(by_file[fk])
        else:
            train_ex.extend(by_file[fk])
    if args.high_signal:
        # Upsample rare high-leverage structural & lemma-application steps in train ONLY (never valid!)
        extra = []
        for e in train_ex:
            t = e["_tactic"]
            if t.startswith("induction ") or "Nodup" in t or "nodup" in t or "length_le_of_subset" in t:
                extra.extend([e, e])  # 3x total
            elif t.startswith(("refine ", "cases ", "rcases ", "obtain ")) or "jank_lemma_" in t:
                extra.append(e)       # 2x total
        train_ex.extend(extra)
        print(f"  upsampled rare structural/lemma steps in train: +{len(extra)} (total train={len(train_ex)})")
    rng.shuffle(train_ex)
    rng.shuffle(valid_ex)

    os.makedirs(args.out_dir, exist_ok=True)
    for fname, rows in [("train.jsonl", train_ex), ("valid.jsonl", valid_ex)]:
        op = os.path.join(args.out_dir, fname)
        with open(op, "w", encoding="utf-8") as f:
            for r in rows:
                f.write(json.dumps({"messages": r["messages"]}, ensure_ascii=False) + "\n")

    toks = [e["_tokens"] for e in examples]
    print("\n=== TACTIC STEP DATASET SUMMARY ===")
    for k, v in stats.items():
        print(f"  {k:24s}: {v}")
    print(f"  unique files traced     : {len(by_file)}")
    print(f"  train / valid steps     : {len(train_ex)} / {len(valid_ex)} (grouped by file!)")
    if toks:
        toks_s = sorted(toks)
        print(
            f"  exact tokens            : min={toks_s[0]} p50={toks_s[len(toks_s)//2]} "
            f"p95={toks_s[int(len(toks_s)*0.95)]} max={toks_s[-1]}"
        )
    print(f"  wrote                   : {args.out_dir}/train.jsonl, valid.jsonl")


if __name__ == "__main__":
    main()
