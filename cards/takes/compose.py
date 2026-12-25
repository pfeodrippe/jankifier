"""Both halves of a take side by side: the Emacs render (real time, cast time 0 at its start) and
the window's (real time from its first frame), aligned by their wall-clock starts; then each quiet
stretch (the REPL waiting) sped up, both halves together. With a sound track, a WAV recorded from
its wall-clock start: as it was where the video runs as it was, silent in a sped-up stretch.
  compose.py <emacs.mp4> <window.mp4> <take.json> <out.mp4> [<audio.wav> <audio start, epoch s>]
take.json: {"emacs_start": epoch s, "window_start": epoch s, "from": cast s, "to": cast s,
            "quiet": [[a, b] or [a, b, seconds it is shown in], ...] (cast s)}"""
import json, subprocess, sys

QUIET_S = 2.0  # What a quiet stretch is shown in, unless it says.

emacs, window, take_path, out = sys.argv[1:5]
audio, audio_start = (sys.argv[5], float(sys.argv[6])) if len(sys.argv) > 5 else (None, 0)
take = json.load(open(take_path))
shift = take["emacs_start"] - take["window_start"]  # The window's time of cast time 0.
start, end = take["from"], take["to"]

segments, at = [], start  # (from, to, how many times faster)
for a, b, *shown in sorted(take["quiet"]):
    a, b, target = max(a, start), min(b, end), shown[0] if shown else QUIET_S
    if b - a <= target + 0.5: continue
    if a > at: segments.append((at, a, 1.0))
    segments.append((a, b, (b - a) / target))
    at = b
if at < end: segments.append((at, end, 1.0))
n = len(segments)
each = lambda name: "".join(f"[{name}{i}]" for i in range(n))

parts = [f"[0:v]setpts=PTS-STARTPTS,scale=960:1080,setsar=1[l]",
         f"[1:v]trim=start={max(shift, 0):.3f},setpts=PTS-STARTPTS,"
         f"tpad=start_duration={max(-shift, 0):.3f}:start_mode=clone:stop_mode=clone:stop_duration=600,"
         f"scale=960:1080,setsar=1[r]",
         f"[l][r]hstack=inputs=2,fps=30,split={n}" + each("s")]
for i, (a, b, faster) in enumerate(segments):
    parts.append(f"[s{i}]trim=start={a:.3f}:end={b:.3f},setpts=(PTS-STARTPTS)/{faster:.4f}[c{i}]")
if audio:
    begins = audio_start - take["emacs_start"]  # The cast time of the sound's first sample.
    parts.append(f"[2:a]aresample=48000,aformat=sample_fmts=fltp:channel_layouts=stereo,"
                 f"atrim=start={max(-begins, 0):.3f},asetpts=PTS-STARTPTS,"
                 f"adelay={max(begins, 0) * 1000:.0f}:all=1,apad=pad_dur=600,asplit={n}" + each("t"))
    for i, (a, b, faster) in enumerate(segments):
        cut = f"start={a:.3f}:end={b:.3f}" if faster == 1.0 else f"start=0:end={(b - a) / faster:.3f},volume=0"
        parts.append(f"[t{i}]atrim={cut},asetpts=PTS-STARTPTS[d{i}]")
    parts.append("".join(f"[c{i}][d{i}]" for i in range(n)) + f"concat=n={n}:v=1:a=1[cv][ca]")
else:
    parts.append(each("c") + f"concat=n={n}:v=1:a=0[cv]")
parts.append("[cv]fps=30,format=yuv420p[v]")

sound_in, sound_out = (["-i", audio], ["-map", "[ca]", "-c:a", "aac", "-b:a", "192k"]) if audio else ([], [])
subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", emacs, "-i", window, *sound_in,
                "-filter_complex", ";".join(parts), "-map", "[v]", *sound_out,
                "-c:v", "libx264", "-preset", "slow", "-crf", "21", "-movflags", "+faststart", out], check=True)
total = sum((b - a) / faster for a, b, faster in segments)
print(out, f"{total:.1f} s from {end - start:.1f} s, {n} segments")
