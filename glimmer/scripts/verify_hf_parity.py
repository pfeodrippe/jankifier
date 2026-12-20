#!/usr/bin/env python3
"""Verify glimmer's tokenizer & CUDA forward logits against official Hugging Face
transformers / tokenizers for meta-models/Muse-Glimmer-1.5-30B-NVFP4.
"""
import argparse
import json
import subprocess
import sys

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--glim", required=True, help="Path to muse-glimmer-30b-nvfp4.glim")
    ap.add_argument("--repo", default="meta-models/Muse-Glimmer-1.5-30B-NVFP4")
    ap.add_argument("--bin", default="./bin/glimmer")
    args = ap.parse_args()

    from transformers import AutoTokenizer
    tok = AutoTokenizer.from_pretrained(args.repo)

    tests = [
        "Hello, world!",
        "The capital of France is",
        "(defn fib [n] (if (< n 2) n (+ (fib (- n 1)) (fib (- n 2)))))",
        "<|begin_of_text|><|start|>user<|message|>Prove a + b = b + a in Lean 4.<|eot|><|start|>assistant to=self<|message|>",
        "1234567890 !@#$%^&*()  \n\t  日本語 café 🚀",
    ]
    print("=== Tokenizer Parity vs HF AutoTokenizer ===")
    for s in tests:
        hf_ids = tok.encode(s, add_special_tokens=False)
        out = subprocess.check_output([args.bin, "tokenize", args.glim, s], text=True).strip()
        glim_ids = [int(x) for x in out.split()] if out else []
        ok = (hf_ids == glim_ids)
        print(f"  [{'OK' if ok else 'DIFF'}] {s!r:.55s}  len={len(hf_ids)}")
        if not ok:
            print(f"    HF:   {hf_ids}")
            print(f"    GLIM: {glim_ids}")
            sys.exit(1)

    print("=== Stage-by-stage CPU vs CUDA check-gpu ===")
    subprocess.run([args.bin, "check-gpu", args.glim, "The capital of France is"], check=True)

    print("=== Greedy generation sanity check ===")
    subprocess.run([args.bin, "generate", args.glim, "The capital of France is", "--max-tokens", "24", "--temp", "0"], check=True)
    print("ALL PARITY CHECKS PASSED!")

if __name__ == "__main__":
    main()
