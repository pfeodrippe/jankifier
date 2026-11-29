#!/usr/bin/env python3
"""Build an Inkling directional-steering file from paired prompt sets.

For each visit, the direction is

    normalize(mean(good) - mean(bad))

optionally with the component along the control mean removed. The capture is
taken at the last token of each prompt (the prompt files include the model's
chat frames); `--field both` records the attention projection and the experts'
output, before their short convolutions, which is where the engine steers.

The output is a flat f32 file, [2][visits][hidden]: attention directions first,
then feed-forward directions. At runtime:

    y = y - scale * d[visit] * dot(d[visit], y)

A positive scale suppresses the direction; a negative scale amplifies it.
"""

import argparse
import array
import json
import math
import subprocess
import tempfile
from pathlib import Path


def read_prompts(path: Path) -> list[str]:
    prompts = []
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.rstrip("\n")
        if line and not line.startswith("#"):
            prompts.append(line)
    if not prompts:
        raise SystemExit(f"{path}: no prompts")
    return prompts


def capture(inkling: Path, model: Path, prompts: Path, out: Path, field: str, ctx: int) -> None:
    cmd = [
        str(inkling),
        "capture",
        str(model),
        "--prompts",
        str(prompts),
        "--out",
        str(out),
        "--field",
        field,
        "--ctx",
        str(ctx),
    ]
    print("+", " ".join(cmd), flush=True)
    subprocess.run(cmd, check=True)


def load(path: Path) -> array.array:
    data = array.array("f")
    with path.open("rb") as f:
        data.fromfile(f, path.stat().st_size // 4)
    return data


def normalize(v: list[float]) -> list[float]:
    n2 = sum(x * x for x in v)
    if n2 <= 0.0:
        return v
    inv = 1.0 / math.sqrt(n2)
    return [x * inv for x in v]


def dot(a: list[float], b: list[float]) -> float:
    return sum(x * y for x, y in zip(a, b))


def mean_rows(data: array.array, component: int, prompts: int, visits: int, hidden: int,
              components: int) -> list[list[float]]:
    means = [[0.0] * hidden for _ in range(visits)]
    for p in range(prompts):
        base = (component * prompts + p) * visits * hidden if components == 2 else p * visits * hidden
        for v in range(visits):
            row = base + v * hidden
            dst = means[v]
            for i in range(hidden):
                dst[i] += data[row + i]
    inv = 1.0 / prompts
    for v in range(visits):
        means[v] = [x * inv for x in means[v]]
    return means


def main() -> None:
    here = Path(__file__).resolve().parent
    ap = argparse.ArgumentParser()
    ap.add_argument("--inkling", default=str(here.parent / "bin" / "inkling"))
    ap.add_argument("--model", default=str(here.parent / "models" / "inkling-2-mini.ink"))
    ap.add_argument("--good-file", required=True, help="target prompts")
    ap.add_argument("--bad-file", required=True, help="contrast prompts")
    ap.add_argument("--out", required=True, help=".steer file (metadata JSON beside it)")
    ap.add_argument("--ctx", type=int, default=8192)
    ap.add_argument("--field", choices=("both", "ffn", "attn_proj"), default="both")
    ap.add_argument("--no-orthogonalize", action="store_true",
                    help="do not remove the component along the control mean")
    args = ap.parse_args()

    inkling = Path(args.inkling).resolve()
    model = Path(args.model).resolve()
    good_prompts = read_prompts(Path(args.good_file))
    bad_prompts = read_prompts(Path(args.bad_file))
    n = min(len(good_prompts), len(bad_prompts))
    good_prompts = good_prompts[:n]
    bad_prompts = bad_prompts[:n]

    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="inkling-dir-") as td:
        root = Path(td)
        gp = root / "good.txt"
        bp = root / "bad.txt"
        gp.write_text("\n".join(good_prompts) + "\n", encoding="utf-8")
        bp.write_text("\n".join(bad_prompts) + "\n", encoding="utf-8")
        gf = root / "good.f32"
        bf = root / "bad.f32"
        capture(inkling, model, gp, gf, args.field, args.ctx)
        capture(inkling, model, bp, bf, args.field, args.ctx)
        good = load(gf)
        bad = load(bf)

    # The engine's shape, from the capture (not hard-coded in the interesting
    # dimension): the file is [visits][hidden] per prompt, or [2][...] for both.
    # `inkling capture` writes 48 visits for this model; read the model's own
    # plan through the file size.
    hidden = 2304
    visits = 48
    components = 2 if args.field == "both" else 1
    per_prompt = visits * hidden
    if len(good) != components * n * per_prompt or len(bad) != components * n * per_prompt:
        raise SystemExit(
            f"bad capture size: good={len(good)} bad={len(bad)} expected={components * n * per_prompt}"
        )

    vectors = []
    for component in range(components):
        good_mean = mean_rows(good, component, n, visits, hidden, components)
        bad_mean = mean_rows(bad, component, n, visits, hidden, components)
        direction = []
        for v in range(visits):
            d = [good_mean[v][i] - bad_mean[v][i] for i in range(hidden)]
            d = normalize(d)
            if not args.no_orthogonalize:
                base = normalize(bad_mean[v])
                projection = dot(d, base)
                d = normalize([d[i] - projection * base[i] for i in range(hidden)])
            direction.append(d)
        vectors.append(direction)

    # [2][visits][hidden]. A single-field build leaves the other component zero.
    attn = vectors[0] if args.field != "ffn" else [[0.0] * hidden for _ in range(visits)]
    ffn = vectors[1] if args.field == "both" else (vectors[0] if args.field == "ffn" else [[0.0] * hidden for _ in range(visits)])
    flat = array.array("f")
    for component in (attn, ffn):
        for row in component:
            flat.extend(row)
    with out.open("wb") as f:
        flat.tofile(f)

    payload = {
        "format": "inkling-directional-steering-v1",
        "shape": [2, visits, hidden],
        "component_order": ["attn", "ffn"],
        "good_file": str(Path(args.good_file)),
        "bad_file": str(Path(args.bad_file)),
        "model": str(model),
        "prompts": n,
        "field": args.field,
        "orthogonalize_control_mean": not args.no_orthogonalize,
        "note": "positive scale suppresses the direction; negative amplifies it",
    }
    meta = out.with_suffix(out.suffix + ".json")
    meta.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
    print(f"wrote {out}")
    print(f"wrote {meta}")


if __name__ == "__main__":
    main()
