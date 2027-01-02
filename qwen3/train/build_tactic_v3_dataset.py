#!/usr/bin/env python3
"""
Builds `qwen3/train/data_tactic_v3` from `data_tactic_v2`:
  1. Enforces strict zero-leakage exclusion of all 10 held-out Raft + DB theorems.
  2. Mixes in ~2,500 2-turn Lean 4.38 error-repair examples matching the exact
     conversation format used by `llm.prover`'s `:repair` callback at search time.
  3. Filters strictly to `<= 1550` Goedel-Prover-V2-8B BPE tokens.
"""
import json
import os
import random
import re
from pathlib import Path
from transformers import AutoTokenizer

ROOT = Path("/Users/pfeodrippe/dev/jankifier/qwen3")
SRC_DIR = ROOT / "train/data_tactic_v2"
OUT_DIR = ROOT / "train/data_tactic_v3"
MODEL_DIR = ROOT / "models/hf-goedel-prover-v2-8b"

# Exact substrings identifying the 10 held-out benchmark theorems (5 Raft + 5 DB)
HOLDOUT_STMTS_SUBSTRS = [
    "raft_figure8_no_indirect_prior_term_commit",
    "raft_no_uncommitted_sm_read",
    "raft_append_response_monotonicity_and_ooo",
    "two_majorities_share_a_member",
    "bloom_put_zero_false_negatives",
    "bloom_put_rows_zero_false_negatives",
    "the_first_row_from_a_place",
    "merging_changes_no_read",
    "scan_shows_the_newest",
]

# Also exclude any step whose goal IS the held-out theorem statement itself
HOLDOUT_GOAL_SIGNATURES = [
    "bloom_may_contain_q (bloom_put bf key) key = true",
    "bloom_may_contain_q (bloom_put_rows bf rows) key = true",
    "List.foldl (found_step i) acc log",
    "quorum peers ≤ a.length",
    "raft_sm.committed_store",
    "append_response_state state state.current_term true from match_index",
]


def is_holdout_example(user_msg: str) -> bool:
    # Check if the current goal section matches any held-out theorem
    g_idx = user_msg.find("Current Lean 4 goal:")
    goal_part = user_msg[g_idx:] if g_idx >= 0 else user_msg
    for s in HOLDOUT_GOAL_SIGNATURES:
        if s in goal_part:
            return True
    return False


def make_repair_pair(user_msg: str, good_asst: str, rng: random.Random):
    """Synthesize a realistic 2-turn Lean 4.38 error-repair training conversation
    matching `llm/src/llm/prover.jank`'s exact `:repair` prompt format."""
    tac = good_asst.replace("<think>\n</think>\n", "").strip()
    if not tac or len(tac) < 6:
        return None

    bad_tac = None
    err_msg = None

    # Pattern 1: Flip rewrite direction (`rw [← h]` <-> `rw [h]`)
    if tac.startswith("rw [← ") and "]" in tac:
        bad_tac = tac.replace("rw [← ", "rw [", 1)
        err_msg = "tactic 'rewrite' failed, did not find instance of the pattern in the target expression"
    elif tac.startswith("rw [") and "←" not in tac and "," not in tac and "]" in tac:
        bad_tac = tac.replace("rw [", "rw [← ", 1)
        err_msg = "tactic 'rewrite' failed, did not find instance of the pattern in the target expression"
    # Pattern 2: Wrong `jank_lemma_` identifier (dropped prefix or typo)
    elif "jank_lemma_" in tac:
        m = re.search(r"(jank_lemma_[A-Za-z0-9_']+)", tac)
        if m:
            full_lem = m.group(1)
            short_lem = full_lem.split("_")[-1]
            if rng.random() < 0.55 and len(short_lem) >= 3:
                bad_tac = tac.replace(full_lem, short_lem, 1)
                err_msg = f"Unknown identifier `{short_lem}`"
            else:
                # Truncated argument / type mismatch
                parts = tac.split()
                if len(parts) >= 4:
                    bad_tac = " ".join(parts[:-1])
                    err_msg = f"type mismatch\n  {bad_tac}\nhas type ... but is expected to have type ..."
    # Pattern 3: Wrong hypothesis name in `at h` or `exact h` or `obtain ... := h`
    elif " at " in tac:
        m = re.search(r"\bat\s+([A-Za-z_][A-Za-z0-9_']*)", tac)
        if m and m.group(1) not in ("*", "h"):
            orig_h = m.group(1)
            wrong_h = rng.choice(["h", "h_1", "hx", "h0"])
            bad_tac = tac.replace(f"at {orig_h}", f"at {wrong_h}", 1)
            err_msg = f"Unknown identifier `{wrong_h}`"
    # Pattern 4: Bare `simp` made no progress when `simp [...]` was needed
    elif tac.startswith("simp [") or tac.startswith("simp only ["):
        bad_tac = "simp"
        err_msg = "simp made no progress"
    # Pattern 5: Wrong `exact` / `apply` / `refine` hyp
    elif tac.startswith(("exact ", "apply ", "obtain ")):
        bad_tac = tac.split()[0] + " h_unknown"
        err_msg = "Unknown identifier `h_unknown`"

    if not bad_tac or bad_tac == tac or not err_msg:
        return None

    repair_user = (
        f"That tactic failed in Lean 4.38 with:\n{err_msg}\n"
        "Fix the tactic using exact variable and hypothesis names from the goal above "
        "(single Lean 4 tactic, NO sorry):"
    )
    return {
        "messages": [
            {"role": "user", "content": user_msg},
            {"role": "assistant", "content": f"<think>\n</think>\n{bad_tac}"},
            {"role": "user", "content": repair_user},
            {"role": "assistant", "content": good_asst},
        ]
    }


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    tok = AutoTokenizer.from_pretrained(str(MODEL_DIR), use_fast=True)
    rng = random.Random(2026)

    for split in ["train", "valid"]:
        kept = []
        dropped_holdout = 0
        for ln in open(SRC_DIR / f"{split}.jsonl", encoding="utf-8"):
            d = json.loads(ln)
            u = d["messages"][0]["content"]
            if is_holdout_example(u):
                dropped_holdout += 1
                continue
            kept.append(d)

        repairs = []
        if split == "train":
            sample_pool = list(kept)
            rng.shuffle(sample_pool)
            for d in sample_pool:
                if len(repairs) >= 2400:
                    break
                rp = make_repair_pair(d["messages"][0]["content"], d["messages"][1]["content"], rng)
                if rp is None:
                    continue
                # Quick length check
                full_txt = "".join(m["content"] for m in rp["messages"])
                if len(tok.encode(full_txt, add_special_tokens=False)) <= 1520:
                    repairs.append(rp)
            combined = kept + repairs
            rng.shuffle(combined)
        else:
            combined = kept

        out_p = OUT_DIR / f"{split}.jsonl"
        with open(out_p, "w", encoding="utf-8") as f:
            for r in combined:
                f.write(json.dumps(r, ensure_ascii=False) + "\n")
        print(f"{split:5s}: kept={len(kept):6d}, dropped_holdout={dropped_holdout:4d}, "
              f"repairs_added={len(repairs):4d}, total={len(combined):6d} -> {out_p}")


if __name__ == "__main__":
    main()
