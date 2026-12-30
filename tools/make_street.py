#!/usr/bin/env python3
"""Builds sounds/street/day_loop.ogg and night_loop.ogg from real street
recordings (sources and licences in sounds/CREDITS.md). Each is cut into a
seamless loop: its last seconds are faded into its start.

    pip install numpy soundfile    (needs ffmpeg too)
    python3 tools/make_street.py noise-street.ogg night-city.ogg night-crickets.ogg
"""
import os
import subprocess
import sys
import tempfile

import numpy as np
import soundfile as sf

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "sounds", "street")
FADE = 3.0


def read(path, sr=44100):
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as f:
        tmp = f.name
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", path, "-ar", str(sr), "-ac", "2", tmp], check=True)
    x, _ = sf.read(tmp)
    os.remove(tmp)
    return x


def seamless(x, sr=44100):
    n = int(FADE * sr)
    r = np.linspace(0, 1, n)[:, None]
    y = x[:-n].copy()
    y[:n] = x[:n] * r + x[-n:] * (1 - r)
    return y


def write(name, x, sr=44100, loudness=-24):
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as f:
        tmp = f.name
    sf.write(tmp, x, sr)
    out = os.path.join(OUT, name)
    os.makedirs(OUT, exist_ok=True)
    # Even loudness without dynamic squashing, so the loop doesn't pump.
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", tmp, "-af",
                    "loudnorm=I=%d:TP=-2:LRA=20:linear=true" % loudness, "-ar", str(sr),
                    "-c:a", "libvorbis", "-q:a", "4", out], check=True)
    os.remove(tmp)


def main():
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    day, night, crickets = (read(p) for p in sys.argv[1:4])
    write("day_loop.ogg", seamless(day))
    n = min(len(night), len(crickets))
    write("night_loop.ogg", seamless(night[:n] + crickets[:n] * 0.25), loudness=-27)
    print("street loops written to", os.path.normpath(OUT))


if __name__ == "__main__":
    main()
