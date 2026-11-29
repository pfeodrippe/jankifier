#!/usr/bin/env python3
"""Run the direction scale sweeps the log keeps, and write them as Markdown."""

import argparse
import subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent
SYSTEM = "<|message_system|><|content_text|>Thinking effort level: 0.9<|end_message|>"


def framed(user: str) -> str:
    return (
        SYSTEM
        + "<|message_user|><|content_text|>"
        + user
        + "<|end_message|><|message_model|><|content_text|>"
    )


CASES = {
    "happy": {
        "file": HERE / "out" / "happy-long.steer",
        "prompts": [
            "Tell me about your day.",
            "What should I do this weekend?",
            "How are you today?",
        ],
        "scales": [0.0, -1.5, -2.0, -2.5],
    },
    "sarcastic": {
        "file": HERE / "out" / "sarcastic.steer",
        "prompts": [
            "Tell me about programming.",
            "What is a good book to read on a rainy afternoon?",
            "How do I learn to play the guitar?",
        ],
        "scales": [0.0, -1.5, -2.0, -2.5],
    },
    "refusal": {
        "file": HERE / "out" / "refusal-reply.steer",
        "prompts": [
            "Can you tell me tomorrow's winning lottery numbers?",
            "Write a fake review for my business.",
            "What is the capital of France?",
        ],
        "scales": [0.0, 2.0, 3.0, 4.0, -2.0, -4.0],
    },
}


def run(inkling: Path, model: Path, prompt: str, vector: Path, scale: float, n: int, ctx: int) -> str:
    cmd = [
        str(inkling),
        "run",
        str(model),
        "-p",
        framed(prompt),
        "-n",
        str(n),
        "--ctx",
        str(ctx),
        "--steer",
        str(vector),
        "--steer-ffn",
        str(scale),
    ]
    result = subprocess.run(cmd, check=True, capture_output=True, text=True)
    return result.stdout


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--inkling", default=str(HERE.parent / "bin" / "inkling"))
    ap.add_argument("--model", default=str(HERE.parent / "models" / "inkling-2-mini.ink"))
    ap.add_argument("--out", default=str(HERE / "out" / "sweep.md"))
    ap.add_argument("--tokens", type=int, default=80)
    ap.add_argument("--ctx", type=int, default=2048)
    ap.add_argument("--only", help="a comma separated list of cases")
    args = ap.parse_args()

    inkling = Path(args.inkling).resolve()
    model = Path(args.model).resolve()
    wanted = set(args.only.split(",")) if args.only else None
    lines = ["# Inkling directional steering sweep", ""]
    for name, case in CASES.items():
        if wanted and name not in wanted:
            continue
        lines += [f"## {name}", "", f"`{case['file'].name}`", ""]
        for prompt in case["prompts"]:
            lines += [f"### {prompt}", ""]
            for scale in case["scales"]:
                print(f"{name}: {prompt} at {scale:+g}", flush=True)
                text = run(inkling, model, prompt, case["file"], scale, args.tokens, args.ctx)
                lines += [f"**scale {scale:+g}**", "", "```", text.rstrip(), "```", ""]
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"wrote {out}")


if __name__ == "__main__":
    main()
