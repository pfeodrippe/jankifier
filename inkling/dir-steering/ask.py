#!/usr/bin/env python3
"""Ask Inkling one question, with the chat frames and an optional direction."""

import argparse
import re
import subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent
SPECIAL = re.compile(r"<\|[^|>]+\|>")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("prompt")
    ap.add_argument("--vector", help="a .steer file")
    ap.add_argument("--attn", type=float, default=0.0)
    ap.add_argument("--ffn", type=float, default=0.0)
    ap.add_argument("--tokens", type=int, default=80)
    ap.add_argument("--ctx", type=int, default=2048)
    ap.add_argument("--temperature", type=float, default=0.0)
    ap.add_argument("--inkling", default=str(HERE.parent / "bin" / "inkling"))
    ap.add_argument("--model", default=str(HERE.parent / "models" / "inkling-2-mini.ink"))
    args = ap.parse_args()

    framed = (
        "<|message_system|><|content_text|>Thinking effort level: 0.9<|end_message|>"
        "<|message_user|><|content_text|>"
        + args.prompt
        + "<|end_message|><|message_model|><|content_text|>"
    )
    cmd = [
        args.inkling,
        "run",
        args.model,
        "-p",
        framed,
        "-n",
        str(args.tokens),
        "--ctx",
        str(args.ctx),
        "-t",
        str(args.temperature),
    ]
    if args.vector:
        cmd += ["--steer", args.vector, "--steer-attn", str(args.attn), "--steer-ffn", str(args.ffn)]
    result = subprocess.run(cmd, check=True, capture_output=True, text=True)
    print(SPECIAL.sub("", result.stdout).strip())


if __name__ == "__main__":
    main()
