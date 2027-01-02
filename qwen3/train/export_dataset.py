#!/usr/bin/env python3
"""
Export verified Lean 4 (goal -> proof) SFT dataset from jank2lean disk caches
(`*/target/lean-cache/checks/*.{key,edn}`) for local MLX LoRA fine-tuning of
Goedel-Prover-V2-8B (or any Qwen3 model) on jank2lean proofs.

Strictly filters:
  - Only `:status :ok` proofs with standard Lean axioms (zero sorryAx, zero mutants)
  - Deduplicated by normalized (JankModel + theorem statement)
  - Strict exclusion list for held-out benchmark theorems (zero data leakage)
  - Token-length capped so M3 Max 48 GB QLoRA fits cleanly without OOM
"""
import argparse
import glob
import hashlib
import json
import os
import random
import re
import sys

STD_AXIOMS = {"propext", "Classical.choice", "Quot.sound"}


def parse_key_file(path: str):
    """Parse jankhost-disk-cache-v2 length-prefixed chunks."""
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


def extract_goal_and_proof(model_chunk: str, check_chunk: str):
    """Split JankCheck block into (theorem_header, proof_body, end_line)."""
    m = re.search(
        r"(namespace\s+JankCheck\d*\b.*?theorem\s+jank_proved\s*:[^\n]*?:=\s*by)\n(.*?)\n(end\s+JankCheck\d*)",
        check_chunk,
        re.S,
    )
    if not m:
        return None
    thm_hdr = m.group(1)
    proof_body = m.group(2)
    end_line = m.group(3)
    if "sorry" in proof_body or not proof_body.strip():
        return None
    # Extract just the statement line for deduplication & hold-out matching
    sm = re.search(r"theorem\s+jank_proved\s*:(.*?):=\s*by", thm_hdr, re.S)
    stmt = normalize_ws(sm.group(1)) if sm else normalize_ws(thm_hdr)

    # Clean leading "-- jank-block\n" if present
    model_clean = model_chunk.lstrip()
    if model_clean.startswith("-- jank-block"):
        model_clean = model_clean.split("\n", 1)[1] if "\n" in model_clean else ""

    goal_file = f"import JankPrelude\n{model_clean.rstrip()}\n\n{thm_hdr}\n  sorry\n{end_line}\n"
    thm_decl = re.search(r"(theorem\s+jank_proved\s*:[^\n]*?:=\s*by)", thm_hdr, re.S).group(1)
    return stmt, goal_file, thm_decl, proof_body


def extract_embedded_lemmas(model_chunk: str):
    """Also extract every verified `theorem jank_lemma_* ... := by ...` from inside JankModel!
    Each lemma is packaged with only the prefix of JankModel defined *before* it (no leakage of later lemmas)."""
    model_clean = model_chunk.lstrip()
    if model_clean.startswith("-- jank-block"):
        model_clean = model_clean.split("\n", 1)[1] if "\n" in model_clean else ""
    results = []
    # Match top-level `theorem jank_lemma_... : ... := by\n<indented body>`
    pattern = re.compile(
        r"^(theorem\s+(jank_lemma_[A-Za-z0-9_']+)\s*:[^\n]*?:=\s*by)\n((?:[ \t]+[^\n]*\n|\n)+)",
        re.M,
    )
    for m in pattern.finditer(model_clean):
        decl_orig = m.group(1)
        lname = m.group(2)
        body = m.group(3).rstrip("\n")
        if not body.strip() or "sorry" in body:
            continue
        prefix_before = model_clean[: m.start()].rstrip()
        if "namespace JankModel" not in prefix_before:
            continue
        sm = re.search(r"theorem\s+jank_lemma_[A-Za-z0-9_']+\s*:(.*?):=\s*by", decl_orig, re.S)
        stmt = normalize_ws(sm.group(1)) if sm else normalize_ws(decl_orig)
        thm_decl = decl_orig.replace(f"theorem {lname}", "theorem jank_proved", 1)
        goal_file = (
            f"import JankPrelude\n{prefix_before}\nend JankModel\n\n"
            f"namespace JankCheck\nopen JankPrelude JankModel\n"
            f"set_option linter.unusedVariables false\nset_option linter.unusedSimpArgs false\n"
            f"{thm_decl}\n  sorry\nend JankCheck\n"
        )
        results.append((stmt, goal_file, thm_decl, body))
    return results


def load_holdout_stmts(holdout_dir: str):
    stmts = set()
    if not holdout_dir or not os.path.isdir(holdout_dir):
        return stmts
    for p in glob.glob(os.path.join(holdout_dir, "*.prefix")):
        txt = open(p).read()
        sm = re.search(r"theorem\s+jank_proved\s*:(.*?):=\s*by", txt, re.S)
        if sm:
            stmts.add(normalize_ws(sm.group(1)))
    return stmts


def build_prompt(goal_file: str) -> str:
    return (
        "Complete the following Lean 4 theorem (`jank_proved`) from a real jank2lean verification suite.\n"
        "Environment: Lean 4 core + `JankPrelude` (NO Mathlib imports). Use core Lean 4 tactics "
        "(`intro`, `simp`, `rw`, `omega`, `jank_omega`, `grind`, `induction`, `cases`, `by_cases`, "
        "`rcases`, `obtain`, `have`, `exact`, `refine`, `split`, `constructor`, `unfold`, `decide`).\n"
        "Output the complete proof of `jank_proved` inside a single ```lean4 code block (zero `sorry`).\n\n"
        f"```lean4\n{goal_file}```"
    )


def build_answer(thm_decl: str, proof_body: str) -> str:
    return f"<think>\n</think>\n\n```lean4\n{thm_decl}\n{proof_body}\n```"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument(
        "--raw-dirs",
        nargs="*",
        default=[
            "/Users/pfeodrippe/dev/jankifier/qwen3/train/raw_raft",
            "/Users/pfeodrippe/dev/jankifier/qwen3/train/raw_db",
            "/Users/pfeodrippe/dev/jankifier/qwen3/train/raw_jank2lean",
            "/Users/pfeodrippe/dev/jankifier/qwen3/train/raw_hhg",
        ],
    )
    ap.add_argument(
        "--cache-dirs",
        nargs="+",
        default=[
            "/Users/pfeodrippe/dev/jankifier/raft/target/lean-cache/checks",
            "/Users/pfeodrippe/dev/jankifier/db/target/lean-cache/checks",
            "/Users/pfeodrippe/dev/jankifier/jank2lean/target/lean-cache/checks",
        ],
    )
    ap.add_argument("--holdout-dir", default="/tmp/raft_bench/stripped")
    ap.add_argument("--out-dir", default="/Users/pfeodrippe/dev/jankifier/qwen3/train/data")
    ap.add_argument("--tokenizer", default="/Users/pfeodrippe/dev/jankifier/qwen3/models/hf-goedel-prover-v2-8b/tokenizer.json")
    ap.add_argument("--max-tokens", type=int, default=3850, help="Strictly < max_seq_length (4096) so mask_prompt never truncates assistant proof to 0 tokens (NaN)!")
    ap.add_argument("--valid-frac", type=float, default=0.05)
    ap.add_argument("--seed", type=int, default=42)
    args = ap.parse_args()

    from tokenizers import Tokenizer
    tok = Tokenizer.from_file(args.tokenizer)

    holdout_stmts = load_holdout_stmts(args.holdout_dir)
    print(f"Loaded {len(holdout_stmts)} strict hold-out theorem statements from {args.holdout_dir}")

    seen_stmt = set()
    examples = []
    stats = {
        "raw_files": 0,
        "total_keys": 0,
        "skipped_status": 0,
        "skipped_parse": 0,
        "skipped_holdout": 0,
        "skipped_dup": 0,
        "skipped_too_long": 0,
        "kept": 0,
    }

    def add_parsed(stmt: str, goal_file: str, thm_decl: str, proof_body: str, is_lemma: bool = False):
        if stmt in holdout_stmts or any(h in stmt or stmt in h for h in holdout_stmts if len(h) > 40):
            stats["skipped_holdout"] += 1
            return
        sig_hash = hashlib.sha256(stmt.encode()).hexdigest()
        if sig_hash in seen_stmt:
            stats["skipped_dup"] += 1
            return
        user_msg = build_prompt(goal_file)
        asst_msg = build_answer(thm_decl, proof_body)
        # Fast char pre-filter before exact BPE token count
        if len(user_msg) + len(asst_msg) > args.max_tokens * 5:
            stats["skipped_too_long"] += 1
            return
        full_chat = f"<|im_start|>user\n{user_msg}<|im_end|>\n<|im_start|>assistant\n{asst_msg}<|im_end|>\n"
        n_toks = len(tok.encode(full_chat, add_special_tokens=False).ids)
        if n_toks > args.max_tokens:
            stats["skipped_too_long"] += 1
            return
        seen_stmt.add(sig_hash)
        stats["kept"] += 1
        if is_lemma:
            stats["kept_lemmas"] = stats.get("kept_lemmas", 0) + 1
        examples.append(
            {
                "messages": [
                    {"role": "user", "content": user_msg},
                    {"role": "assistant", "content": asst_msg},
                ],
                "_meta_tokens": n_toks,
                "_meta_proof_lines": len(proof_body.splitlines()),
            }
        )

    def try_add(model_chunk: str, check_chunk: str):
        parsed = extract_goal_and_proof(model_chunk, check_chunk)
        if not parsed:
            stats["skipped_parse"] += 1
            return
        add_parsed(*parsed, is_lemma=False)
        for lem in extract_embedded_lemmas(model_chunk):
            add_parsed(*lem, is_lemma=True)

    # 1. Raw rt/lean-of exported .lean files (primary source — all verified @check namespaces)
    for rdir in args.raw_dirs:
        if not os.path.isdir(rdir):
            continue
        files = sorted(glob.glob(os.path.join(rdir, "*.lean")))
        print(f"Scanning raw {rdir}: {len(files)} exported .lean files...")
        for fp in files:
            stats["raw_files"] += 1
            txt = open(fp, "r", encoding="utf-8", errors="replace").read()
            m_chk = re.search(r"(namespace\s+JankCheck\d*\b.*)", txt, re.S)
            if not m_chk:
                stats["skipped_parse"] += 1
                continue
            model_chunk = txt[: m_chk.start(1)]
            check_chunk = m_chk.group(1)
            try_add(model_chunk, check_chunk)

    # 2. Disk-cached verified checks (captures db/ and any extra verified proofs)
    for cdir in args.cache_dirs:
        if not os.path.isdir(cdir):
            continue
        keys = sorted(glob.glob(os.path.join(cdir, "*.key")))
        print(f"Scanning cache {cdir}: {len(keys)} cached entries...")
        for kp in keys:
            stats["total_keys"] += 1
            ep = kp[:-4] + ".edn"
            ok, _axioms = parse_edn_status(ep)
            if not ok:
                stats["skipped_status"] += 1
                continue
            chunks = parse_key_file(kp)
            if not chunks or len(chunks) < 7:
                stats["skipped_parse"] += 1
                continue
            try_add(chunks[5], chunks[6])

    rng = random.Random(args.seed)
    rng.shuffle(examples)

    n_valid = max(20, int(len(examples) * args.valid_frac))
    valid_ex = examples[:n_valid]
    train_ex = examples[n_valid:]

    os.makedirs(args.out_dir, exist_ok=True)
    for fname, rows in [("train.jsonl", train_ex), ("valid.jsonl", valid_ex)]:
        out_path = os.path.join(args.out_dir, fname)
        with open(out_path, "w", encoding="utf-8") as f:
            for r in rows:
                f.write(json.dumps({"messages": r["messages"]}, ensure_ascii=False) + "\n")

    proof_lens = [e["_meta_proof_lines"] for e in examples]
    tok_lens = [e["_meta_tokens"] for e in examples]
    non_trivial = sum(1 for l in proof_lens if l >= 5)
    print("\n=== EXPORT SUMMARY ===")
    for k, v in stats.items():
        print(f"  {k:18s}: {v}")
    print(f"  train / valid     : {len(train_ex)} / {len(valid_ex)}")
    if examples:
        print(f"  proof lines       : min={min(proof_lens)} median={sorted(proof_lens)[len(proof_lens)//2]} max={max(proof_lens)} (>=5 lines: {non_trivial})")
        print(f"  exact tokens      : min={min(tok_lens)} median={sorted(tok_lens)[len(tok_lens)//2]} max={max(tok_lens)}")
    print(f"  wrote             : {args.out_dir}/train.jsonl, valid.jsonl")


if __name__ == "__main__":
    main()
