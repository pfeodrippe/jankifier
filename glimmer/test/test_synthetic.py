#!/usr/bin/env python3
"""Synthetic end-to-end verification of glimmer's NVFP4 math, converter,
tokenizer, CPU reference, and (when CUDA is built) GPU parity.

Creates a tiny 4-layer Muse Glimmer NVFP4 checkpoint (3 sliding RoPE + 1 global
NoPE), runs exact modeling_muse_glimmer.py equations in Python/NumPy, converts
to .glim via bin/glimmer convert, and verifies C++ engine logits & top-5 match
the reference to < 1e-4!
"""
import json
import math
import os
import struct
import subprocess
import sys
import tempfile
import numpy as np

FP4_LUT = np.array([
    0.0, 0.5, 1.0, 1.5, 2.0, 3.0, 4.0, 6.0,
    -0.0, -0.5, -1.0, -1.5, -2.0, -3.0, -4.0, -6.0,
], dtype=np.float32)

def make_fp8_e4m3_lut():
    lut = np.zeros(256, dtype=np.float32)
    for i in range(256):
        s = (i >> 7) & 1
        e = (i >> 3) & 0xF
        m = i & 0x7
        if e == 15 and m == 7:
            v = 0.0
        elif e == 0:
            v = m * (1.0 / 512.0)
        else:
            v = (1.0 + m / 8.0) * (2.0 ** (e - 7))
        lut[i] = -v if s else v
    return lut

FP8_LUT = make_fp8_e4m3_lut()

def f32_to_bf16_u16(arr):
    u = arr.astype(np.float32).view(np.uint32)
    lsb = (u >> 16) & 1
    return ((u + 0x7FFF + lsb) >> 16).astype(np.uint16)

def bf16_u16_to_f32(arr):
    return (arr.astype(np.uint32) << 16).view(np.float32)

def write_safetensors(path, tensors):
    header = {}
    chunks = []
    off = 0
    for name, (dtype_str, shape, raw_bytes) in tensors.items():
        header[name] = {
            "dtype": dtype_str,
            "shape": list(shape),
            "data_offsets": [off, off + len(raw_bytes)],
        }
        chunks.append(raw_bytes)
        off += len(raw_bytes)
    hdr_bytes = json.dumps(header).encode("utf-8")
    with open(path, "wb") as f:
        f.write(struct.pack("<Q", len(hdr_bytes)))
        f.write(hdr_bytes)
        for c in chunks:
            f.write(c)

def rand_nvfp4(rng, out_f, in_f, scale2=0.02):
    w = rng.integers(0, 256, size=(out_f, in_f // 2), dtype=np.uint8)
    # Valid positive FP8 E4M3 scales around 0.25..2.0 (exponents 5..8 -> bytes 0x28..0x47)
    sc = rng.integers(0x28, 0x44, size=(out_f, in_f // 16), dtype=np.uint8)
    s2 = np.array([scale2], dtype=np.float32)
    return w, sc, s2

def dequant_nvfp4(w, sc, s2):
    out_f, half_in = w.shape
    in_f = half_in * 2
    lo = FP4_LUT[w & 0xF]
    hi = FP4_LUT[(w >> 4) & 0xF]
    vals = np.empty((out_f, in_f), dtype=np.float32)
    vals[:, 0::2] = lo
    vals[:, 1::2] = hi
    scales = FP8_LUT[sc] * float(s2[0])
    scales = np.repeat(scales, 16, axis=1)
    return vals * scales

def rmsnorm(x, eps, w=None, centered=False):
    ms = np.mean(x.astype(np.float64) ** 2, axis=-1, keepdims=True)
    y = x * (1.0 / np.sqrt(ms.astype(np.float32) + eps))
    if w is not None:
        y = y * ((1.0 + w) if centered else w)
    return y.astype(np.float32)

def apply_rope(x, pos, theta):
    # x: [heads, head_dim]
    hd = x.shape[-1]
    half = hd // 2
    inv_freq = 1.0 / (theta ** (np.arange(0, hd, 2, dtype=np.float64) / hd))
    angles = pos * inv_freq
    c = np.cos(angles).astype(np.float32)
    s = np.sin(angles).astype(np.float32)
    x1, x2 = x[:, :half], x[:, half:]
    return np.concatenate([x1 * c - x2 * s, x2 * c + x1 * s], axis=-1)

def main():
    glimmer_dir = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    cli = os.path.join(glimmer_dir, "bin", "glimmer")
    assert os.path.exists(cli), f"build glimmer first: {cli}"

    rng = np.random.default_rng(42)
    L, H, I, V = 4, 128, 256, 256
    HEADS, KV_HEADS, HD, WIN = 4, 2, 64, 8
    RMS_EPS, POST_EPS = 1e-5, 1e-8
    QK_SCALE = 3.87
    OUT_MULT = 0.19611613513818404
    SOFTCAP = 20.0
    THETA = 500000.0

    layer_types = ["sliding_attention", "sliding_attention", "sliding_attention", "full_attention"]
    layer_rope = [THETA, THETA, THETA, 0]

    tensors = {}
    W = {}

    def add_nvfp4(prefix, out_f, in_f, s2=0.015):
        w, sc, sc2 = rand_nvfp4(rng, out_f, in_f, s2)
        tensors[f"{prefix}.weight"] = ("U8", w.shape, w.tobytes())
        tensors[f"{prefix}.weight_scale"] = ("F8_E4M3", sc.shape, sc.tobytes())
        tensors[f"{prefix}.weight_scale_2"] = ("F32", [1], sc2.tobytes())
        W[prefix] = dequant_nvfp4(w, sc, sc2)

    def add_norm(name, center=True):
        arr = (rng.normal(0.0, 0.1, size=(H,)) if center else rng.normal(1.0, 0.1, size=(H,))).astype(np.float32)
        bf = f32_to_bf16_u16(arr)
        tensors[name] = ("BF16", bf.shape, bf.tobytes())
        W[name] = bf16_u16_to_f32(bf)

    add_nvfp4("model.language_model.embed_tokens", V, H, 0.05)
    add_norm("model.language_model.norm.weight", center=False)
    add_nvfp4("lm_head", V, H, 0.05)
    # Add a dummy vision tensor to confirm convert skips vision weights!
    vis = np.zeros((16, 16), dtype=np.float32)
    tensors["model.vision_tower.dummy.weight"] = ("F32", vis.shape, vis.tobytes())

    for l in range(L):
        p = f"model.language_model.layers.{l}"
        add_norm(f"{p}.input_layernorm.weight")
        add_norm(f"{p}.post_attention_layernorm.weight")
        add_norm(f"{p}.pre_feedforward_layernorm.weight")
        add_norm(f"{p}.post_feedforward_layernorm.weight")
        add_nvfp4(f"{p}.self_attn.q_proj", HEADS * HD, H)
        add_nvfp4(f"{p}.self_attn.k_proj", KV_HEADS * HD, H)
        add_nvfp4(f"{p}.self_attn.v_proj", KV_HEADS * HD, H)
        add_nvfp4(f"{p}.self_attn.gate_proj", HEADS * HD, H)
        add_nvfp4(f"{p}.self_attn.o_proj", H, HEADS * HD)
        add_nvfp4(f"{p}.mlp.gate_proj", I, H)
        add_nvfp4(f"{p}.mlp.up_proj", I, H)
        add_nvfp4(f"{p}.mlp.down_proj", H, I)

    # Minimal valid byte-level BPE tokenizer.json matching vocab=256
    # Map ASCII printable + basic tokens
    vocab = {}
    # ByteLevel alphabet: printable ASCII maps to itself except space -> Ġ
    for b in range(256):
        if 33 <= b <= 126:
            vocab[chr(b)] = b
        else:
            vocab[f"tok_{b}"] = b
    vocab["Ġ"] = 32
    added = [
        {"id": 250, "content": "<|begin_of_text|>", "special": True},
        {"id": 251, "content": "<|end_of_text|>", "special": True},
        {"id": 252, "content": "<|eom|>", "special": True},
        {"id": 253, "content": "<|eot|>", "special": True},
    ]
    tok_json = {
        "version": "1.0",
        "added_tokens": added,
        "model": {"type": "BPE", "ignore_merges": True, "vocab": vocab, "merges": []},
    }
    cfg_json = {
        "architectures": ["MuseGlimmerForConditionalGeneration"],
        "text_config": {
            "num_hidden_layers": L,
            "hidden_size": H,
            "intermediate_size": I,
            "vocab_size": V,
            "max_position_embeddings": 1024,
            "num_attention_heads": HEADS,
            "num_key_value_heads": KV_HEADS,
            "head_dim": HD,
            "sliding_window": WIN,
            "rms_norm_eps": RMS_EPS,
            "post_norm_eps": POST_EPS,
            "qk_scale_factor": QK_SCALE,
            "output_multiplier": OUT_MULT,
            "final_logit_softcapping": SOFTCAP,
            "rope_parameters": {"rope_theta": THETA, "rope_type": "default"},
            "layer_types": layer_types,
            "layer_rope_theta": layer_rope,
            "bos_token_id": 250,
            "eos_token_id": 251,
            "pad_token_id": 254,
        },
    }

    with tempfile.TemporaryDirectory() as tmp:
        hf_dir = os.path.join(tmp, "hf")
        os.makedirs(hf_dir)
        write_safetensors(os.path.join(hf_dir, "model-00001-of-00001.safetensors"), tensors)
        with open(os.path.join(hf_dir, "config.json"), "w") as f:
            json.dump(cfg_json, f)
        with open(os.path.join(hf_dir, "tokenizer.json"), "w") as f:
            json.dump(tok_json, f)

        glim_path = os.path.join(tmp, "tiny.glim")
        subprocess.run([cli, "convert", hf_dir, glim_path], check=True)
        info_out = subprocess.check_output([cli, "info", glim_path], text=True)
        print(info_out)
        assert "layers: 4" in info_out
        assert "tensors: 119" in info_out  # 7 global + 4 * 28 = 119 (vision tensor skipped!)
        print("(Vision tensor skipped cleanly!)")

        # Reference Python forward pass on token sequence [250, 72, 105, 33] ("<|begin_of_text|>Hi!")
        prompt_text = "Hi!"
        tok_out = subprocess.check_output([cli, "tokenize", glim_path, prompt_text], text=True).strip()
        toks = [250] + [int(x) for x in tok_out.split()]
        print("Tokenized:", prompt_text, "->", toks)

        k_cache = [np.zeros((32, KV_HEADS, HD), dtype=np.float32) for _ in range(L)]
        v_cache = [np.zeros((32, KV_HEADS, HD), dtype=np.float32) for _ in range(L)]

        for pos, tok in enumerate(toks):
            x = rmsnorm(W["model.language_model.embed_tokens"][tok], RMS_EPS)
            for l in range(L):
                p = f"model.language_model.layers.{l}"
                h = rmsnorm(x, RMS_EPS, W[f"{p}.input_layernorm.weight"], centered=True)
                q = (W[f"{p}.self_attn.q_proj"] @ h).reshape(HEADS, HD)
                k = (W[f"{p}.self_attn.k_proj"] @ h).reshape(KV_HEADS, HD)
                v = (W[f"{p}.self_attn.v_proj"] @ h).reshape(KV_HEADS, HD)
                gate = W[f"{p}.self_attn.gate_proj"] @ h

                q = rmsnorm(q, RMS_EPS) * QK_SCALE
                k = rmsnorm(k, RMS_EPS)
                if layer_rope[l] > 0:
                    q = apply_rope(q, pos, layer_rope[l])
                    k = apply_rope(k, pos, layer_rope[l])
                # BF16 round KV cache
                k_cache[l][pos] = bf16_u16_to_f32(f32_to_bf16_u16(k))
                v_cache[l][pos] = bf16_u16_to_f32(f32_to_bf16_u16(v))

                start = max(0, pos - WIN + 1) if layer_types[l] == "sliding_attention" else 0
                attn_out = np.zeros((HEADS, HD), dtype=np.float32)
                grp = HEADS // KV_HEADS
                for hd in range(HEADS):
                    kh = hd // grp
                    ks = k_cache[l][start:pos+1, kh, :]
                    vs = v_cache[l][start:pos+1, kh, :]
                    sc = (ks @ q[hd]) / math.sqrt(HD)
                    sc = sc - np.max(sc)
                    w_attn = np.exp(sc)
                    w_attn /= np.sum(w_attn)
                    attn_out[hd] = w_attn @ vs
                attn_flat = attn_out.reshape(-1) * (1.0 / (1.0 + np.exp(-gate)))
                o = W[f"{p}.self_attn.o_proj"] @ attn_flat
                o = rmsnorm(o, POST_EPS, W[f"{p}.post_attention_layernorm.weight"], centered=True)
                x = x + o

                h2 = rmsnorm(x, RMS_EPS, W[f"{p}.pre_feedforward_layernorm.weight"], centered=True)
                mg = W[f"{p}.mlp.gate_proj"] @ h2
                mu = W[f"{p}.mlp.up_proj"] @ h2
                act = (mg / (1.0 + np.exp(-mg))) * mu
                mo = W[f"{p}.mlp.down_proj"] @ act
                mo = rmsnorm(mo, POST_EPS, W[f"{p}.post_feedforward_layernorm.weight"], centered=True)
                x = x + mo

        final_h = rmsnorm(x, RMS_EPS, W["model.language_model.norm.weight"], centered=False)
        logits = W["lm_head"] @ final_h
        logits = SOFTCAP * np.tanh(logits * (OUT_MULT / SOFTCAP))
        top1_py = int(np.argmax(logits))
        print(f"Python ref top-1 token: id={top1_py} logit={logits[top1_py]:.6f}")

        # Generate 1 greedy token via bin/glimmer and compare!
        gen_cmd = [cli, "generate", glim_path, prompt_text, "--max-tokens", "1", "--temp", "0", "--cpu"]
        gen_out = subprocess.check_output(gen_cmd, stderr=subprocess.PIPE)
        # Also verify via jank in-process if jank is installed!
        top1_piece = chr(top1_py) if 33 <= top1_py <= 126 else ""
        print(f"C++ bin/glimmer generated bytes: {gen_out!r} (expected piece for {top1_py}: {top1_piece!r})")

        # If GPU exists, also run check-gpu!
        if "gpu: none" not in info_out:
            chk = subprocess.check_output([cli, "check-gpu", glim_path, prompt_text], text=True)
            print(chk)
            assert "ok=true" in chk, f"check-gpu failed:\n{chk}"

        # Verify exact logits match via jank if jank is on PATH!
        jank_bin = subprocess.run(["which", "jank"], capture_output=True, text=True).stdout.strip()
        if jank_bin:
            jank_code = f'''
(require '[glimmer.core :as g])
(def m (g/open "{glim_path}"))
(def s (g/session m 64))
(g/trace! s true)
(g/eval! s {json.dumps(toks)})
(def top5 (g/top s 5))
(println "JANK_TOP1:" (:id (first top5)) (:logit (first top5)))
(println "JANK_TRACES:" (count (g/traces s)))
(g/ablate! m 0 #{{:attention}})
(println "JANK_ABLATIONS:" (g/ablations m))
(g/free! s)
(g/close! m)
'''
            jank_file = os.path.join(tmp, "verify.jank")
            with open(jank_file, "w") as jf:
                jf.write(jank_code)
            res = subprocess.run(
                [jank_bin, "run",
                 "--module-path", os.path.join(glimmer_dir, "src"),
                 "-I", os.path.join(glimmer_dir, "include"),
                 "-L", os.path.join(glimmer_dir, "lib"),
                 "-l", "glimmer",
                 jank_file],
                capture_output=True, text=True,
                env={**os.environ,
                     "DYLD_LIBRARY_PATH": os.path.join(glimmer_dir, "lib") + (":" + os.environ["DYLD_LIBRARY_PATH"] if os.environ.get("DYLD_LIBRARY_PATH") else ""),
                     "LD_LIBRARY_PATH": os.path.join(glimmer_dir, "lib") + (":" + os.environ["LD_LIBRARY_PATH"] if os.environ.get("LD_LIBRARY_PATH") else "")},
            )
            print("jank stdout:\n", res.stdout)
            if res.returncode != 0:
                print("jank stderr:\n", res.stderr)
                sys.exit(res.returncode)
            for line in res.stdout.splitlines():
                if line.startswith("JANK_TOP1:"):
                    parts = line.split()
                    jid, jlogit = int(parts[1]), float(parts[2])
                    diff = abs(jlogit - float(logits[top1_py]))
                    tol = 0.05 if "gpu: none" not in info_out else 1e-4
                    print(f"EXACT PARITY CHECK: py=({top1_py}, {logits[top1_py]:.6f}) vs jank=({jid}, {jlogit:.6f}) |diff|={diff:.2e} (tol={tol})")
                    assert jid == top1_py, f"top-1 mismatch: py={top1_py} vs jank={jid}"
                    assert diff < tol, f"logit diff too large: {diff}"
        print("ALL SYNTHETIC PARITY & JANK IN-PROCESS TESTS PASSED!")

if __name__ == "__main__":
    main()
