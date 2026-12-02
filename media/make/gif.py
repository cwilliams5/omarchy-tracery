#!/usr/bin/env python3
"""A GIF at real speed from slowed-down bursts (shoot.sh).

  gif.py OUT WIDTH HOLD_CS K SCENE_DIR...

Each scene dir holds NNN.png frames and `times` (each frame's capture time,
ns). Capture ran K times slower than real, so a frame's real duration is
its capture interval / K. Frames are kept one per FRAME_MS of real time (25
a second by default), the in-between ones dropped and their time given to
the frame kept before them; a scene's first frame is held FIRST_CS and its
last HOLD_CS. Delays are rounded to GIF units (1/100 s) only at the end, so
playback is real speed.
"""
import os
import subprocess
import sys

FRAME_MS = float(os.environ.get("GIF_FRAME_MS", "40"))
FIRST_CS = int(os.environ.get("GIF_FIRST_CS", "60"))
COLORS = os.environ.get("GIF_COLORS", "128")


def scene(d, k, hold):
    frames = sorted(f for f in os.listdir(d) if f.endswith(".png"))
    with open(os.path.join(d, "times")) as fh:
        times = [int(x) for x in fh.read().split()]
    n = min(len(frames), len(times))
    real = [(times[i + 1] - times[i]) / 1e6 / k for i in range(n - 1)] + [0.0]
    kept, acc = [], 0.0
    for i in range(n):
        if i == 0:
            kept.append([frames[i], 0.0])
            continue
        acc += real[i - 1]
        if acc >= FRAME_MS or i == n - 1:
            kept[-1][1] += acc
            kept.append([frames[i], 0.0])
            acc = 0.0
    out = []
    for j, (f, ms) in enumerate(kept):
        cs = max(2, round(ms / 10))
        if j == 0:
            cs = max(cs, FIRST_CS)
        if j == len(kept) - 1:
            cs = hold
        out.append((os.path.join(d, f), cs))
    return out


def main():
    out, width, hold, k = sys.argv[1], sys.argv[2], int(sys.argv[3]), float(sys.argv[4])
    args = []
    total = 0
    for d in sys.argv[5:]:
        for f, cs in scene(d, k, hold):
            args += ["-delay", str(cs), f]
            total += 1
    subprocess.run(["magick", *args, "-resize", width + "x", "-colors", COLORS,
                    "-layers", "OptimizePlus", "-loop", "0", out], check=True)
    print(f"{os.path.getsize(out)} bytes, {total} frames: {out}")


if __name__ == "__main__":
    main()
