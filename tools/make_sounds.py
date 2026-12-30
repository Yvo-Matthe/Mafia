#!/usr/bin/env python3
"""Synthesises the building click sounds in sounds/buildings/ with numpy:
no recordings, no downloads. (Voices: tools/make_voices.py; street:
tools/make_street.py.)

    python3 tools/make_sounds.py
"""
import os
import subprocess
import tempfile
import wave

import numpy as np

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "sounds")
SR = 22050
rng = np.random.default_rng(1931)

def save_ogg(path, x):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    x = np.clip(x, -1, 1)
    pcm = (x * 32000).astype(np.int16)
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as f:
        tmp = f.name
    with wave.open(tmp, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", tmp, "-c:a", "libvorbis", "-q:a", "4", path], check=True)
    os.remove(tmp)


# --- synthesis helpers ---------------------------------------------------------

def t_of(sec):
    return np.arange(int(sec * SR)) / SR


def lowpass(x, hz):
    a = np.exp(-2 * np.pi * hz / SR)
    y = np.empty_like(x)
    acc = 0.0
    for i in range(len(x)):  # small files only; fine for a one-off tool
        acc = (1 - a) * x[i] + a * acc
        y[i] = acc
    return y


def fft_band(x, lo, hi):
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1 / SR)
    X[(f < lo) | (f > hi)] = 0
    return np.fft.irfft(X, len(x))


def norm(x, peak=0.9):
    return x / (np.abs(x).max() + 1e-9) * peak


def env(n, attack, release):
    e = np.ones(n)
    a = int(attack * SR)
    r = int(release * SR)
    if a:
        e[:a] = np.linspace(0, 1, a)
    if r:
        e[-r:] *= np.linspace(1, 0, r) ** 2
    return e


def bell(freq, sec, partials=((1, 1), (2.76, 0.5), (5.4, 0.25), (8.9, 0.12)), decay=3.0):
    t = t_of(sec)
    x = sum(a * np.sin(2 * np.pi * freq * p * t) * np.exp(-t * decay * p ** 0.5) for p, a in partials)
    return x * env(len(t), 0.002, 0.05)


def room(x, delay=0.045, fb=0.35, taps=5):
    y = x.copy()
    d = int(delay * SR)
    out = np.concatenate([y, np.zeros(d * taps)])
    for k in range(1, taps + 1):
        out[d * k:d * k + len(y)] += y * fb ** k
    return out


def shop_bell():
    a = bell(2100, 0.9, decay=6)
    b = bell(2350, 0.9, decay=6)
    x = np.zeros(int(1.0 * SR))
    x[: len(a)] += a
    x[int(0.07 * SR): int(0.07 * SR) + len(b) - int(0.07 * SR)] += b[: len(b) - int(0.07 * SR)] * 0.8
    return norm(x, 0.6)


def knock(n=3, gap=0.16, low=110):
    parts = []
    for i in range(n):
        t = t_of(0.12)
        x = np.sin(2 * np.pi * low * t) * np.exp(-t * 40) + 0.5 * fft_band(rng.standard_normal(len(t)), 200, 1500) * np.exp(-t * 70)
        parts.append(x)
        parts.append(np.zeros(int(gap * SR)))
    return norm(room(np.concatenate(parts), 0.03, 0.25), 0.7)


def register():
    t = t_of(0.08)
    clack = fft_band(rng.standard_normal(len(t)), 800, 6000) * np.exp(-t * 60)
    ding = bell(1760, 1.0, decay=4)
    x = np.concatenate([clack, np.zeros(int(0.05 * SR)), clack * 0.7, np.zeros(int(0.04 * SR)), ding])
    return norm(x, 0.6)


def whistle():
    t = t_of(0.7)
    trill = 1 + 0.6 * (np.sin(2 * np.pi * 28 * t) > 0)
    x = np.sin(2 * np.pi * 2900 * t) * trill + 0.15 * fft_band(rng.standard_normal(len(t)), 2500, 3500)
    return norm(room(x * env(len(t), 0.02, 0.15), 0.05, 0.3), 0.4)


def clank():
    t = t_of(1.2)
    x = sum(a * np.sin(2 * np.pi * f * t) * np.exp(-t * d) for f, a, d in
            ((180, 1, 3), (431, 0.7, 4), (977, 0.5, 6), (1610, 0.3, 8)))
    x += fft_band(rng.standard_normal(len(t)), 500, 5000) * np.exp(-t * 40) * 0.8
    return norm(room(x, 0.09, 0.35), 0.55)


def crate():
    t = t_of(0.3)
    x = np.sin(2 * np.pi * 75 * t) * np.exp(-t * 18) + fft_band(rng.standard_normal(len(t)), 100, 900) * np.exp(-t * 25) * 0.7
    creak_t = t_of(0.35)
    f = 300 + 120 * np.sin(2 * np.pi * 3 * creak_t)
    creak = np.tanh(2 * np.sin(2 * np.pi * np.cumsum(f) / SR)) * env(len(creak_t), 0.05, 0.1) * 0.25
    return norm(np.concatenate([creak, x]), 0.6)


def make_fx():
    b = os.path.join(ROOT, "buildings")
    save_ogg(os.path.join(b, "shop.ogg"), shop_bell())
    save_ogg(os.path.join(b, "hq.ogg"), knock(3, 0.14, 95))
    save_ogg(os.path.join(b, "lot.ogg"), crate())
    save_ogg(os.path.join(b, "bank.ogg"), register())
    save_ogg(os.path.join(b, "station.ogg"), whistle())
    save_ogg(os.path.join(b, "prison.ogg"), clank())


if __name__ == "__main__":
    make_fx()
    print("sounds written to", os.path.normpath(ROOT))
