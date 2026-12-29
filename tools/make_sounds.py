#!/usr/bin/env python3
"""Builds every sound in sounds/ from scratch: no recordings, no downloads.

Voices are spoken by espeak-ng with the MBROLA diphone voices, then put
through an old "radio" tone so they sound like the 1930s and hide the
robot edge. Street ambience and building clicks are synthesised with numpy.

    sudo apt-get install espeak-ng mbrola mbrola-us2 mbrola-en1 ffmpeg
    python3 tools/make_sounds.py

Edit the LINES table to change what the crew say, then run it again.
"""
import os
import subprocess
import tempfile
import wave

import numpy as np

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "sounds")
SR = 22050
rng = np.random.default_rng(1931)

# name -> (mbrola voice, pitch 0-99, words per minute)
VOICES = {
    "v1": ("mb-us2", 30, 150),
    "v2": ("mb-en1", 22, 140),
    "v3": ("mb-en1", 40, 150),
    "v4": ("mb-us2", 52, 160),
    "boss": ("mb-us2", 8, 125),
    "cop": ("mb-en1", 55, 165),
}

GANG = ["v1", "v2", "v3", "v4"]
# kind -> (voices, lines)
LINES = {
    "select": (GANG, ["Yeah, boss?", "What do you need?", "I'm listening.",
                      "Talk to me.", "Ready when you are.", "Who do we lean on?"]),
    "move": (GANG, ["On my way.", "You got it.", "Consider it done.",
                    "Sure thing, boss.", "Alright, alright, I'm going.", "Fuhgeddaboudit, I'm on it."]),
    "attack": (GANG, ["Let 'em have it!", "With pleasure.", "Time to make an example.",
                      "He won't see it coming.", "This one's personal."]),
    "enter": (GANG, ["Let's have a word with the owner.", "Nice place. Shame if something happened to it.",
                     "We'll make him an offer.", "Time to collect."]),
    "home": (GANG, ["Back to the hideout.", "Heading home.", "Keeping my head down."]),
    "boss_select": (["boss"], ["Speak.", "What is it?", "I'm a busy man.", "You come to me on business?"]),
    "boss_move": (["boss"], ["Very well.", "See that it's done.", "Fine. Let's go."]),
    "boss_attack": (["boss"], ["Nobody crosses this family.", "Take care of it.", "Make it quick."]),
    "cop": (["cop"], ["Move along.", "Police business.", "Nothing to see here.", "Keep your nose clean, pal."]),
    "chief": (["boss"], ["What do you want?", "This better be good.", "My time costs money."]),
}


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


def make_voices():
    for kind, (voices, lines) in LINES.items():
        for v in voices:
            mb, pitch, speed = VOICES[v]
            for i, text in enumerate(lines):
                out = os.path.join(ROOT, "voices", v, "%s_%d.ogg" % (kind, i + 1))
                os.makedirs(os.path.dirname(out), exist_ok=True)
                with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as f:
                    raw = f.name
                subprocess.run(["espeak-ng", "-v", mb, "-p", str(pitch), "-s", str(speed), "-w", raw, text],
                               check=True, stderr=subprocess.DEVNULL)
                # Old radio: no deep bass, no hiss-top, a little drive and room.
                filt = ("highpass=f=180,lowpass=f=3600,equalizer=f=1400:t=q:w=1:g=4,"
                        "acompressor=threshold=0.1:ratio=4:makeup=2,aecho=0.8:0.5:35:0.18,"
                        "silenceremove=start_periods=1:start_threshold=-45dB,areverse,"
                        "silenceremove=start_periods=1:start_threshold=-45dB,areverse,"
                        "loudnorm=I=-16:TP=-1.5")
                subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", raw, "-af", filt, "-ar", str(SR),
                                "-ac", "1", "-c:a", "libvorbis", "-q:a", "4", out], check=True)
                os.remove(raw)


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


def brown(n):
    w = rng.standard_normal(n)
    b = np.cumsum(w)
    b -= np.convolve(b, np.ones(4001) / 4001, mode="same")  # drift out
    return b / (np.abs(b).max() + 1e-9)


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


def seamless(x, fade=1.0):
    """Cross-fades the tail into the head so the loop has no click."""
    n = int(fade * SR)
    head = x[:n].copy()
    tail = x[-n:]
    r = np.linspace(0, 1, n)
    x = x[:-n].copy()
    x[:n] = head * r + tail * (1 - r)
    return x


# --- street ---------------------------------------------------------------------

def car_pass(sec, loud=1.0):
    t = t_of(sec)
    n = len(t)
    rumble = fft_band(rng.standard_normal(n), 60, 700)
    engine = np.sin(2 * np.pi * (38 + 6 * np.sin(2 * np.pi * 0.3 * t)) * t) * 0.6
    shape = np.exp(-((t - sec / 2) / (sec / 5)) ** 2)
    return (norm(rumble) * 0.7 + engine * 0.4) * shape * loud


def chatter(sec):
    n = int(sec * SR)
    x = fft_band(rng.standard_normal(n), 250, 2200)
    t = t_of(sec)
    mod = 0.5 + 0.5 * np.abs(np.sin(2 * np.pi * 3.1 * t + 2 * np.sin(2 * np.pi * 0.7 * t)))
    return norm(x * mod)


def street_loop(sec, night):
    n = int(sec * SR)
    base = brown(n) * (0.25 if night else 0.45)
    x = base
    cars = 3 if night else 11
    for _ in range(cars):
        d = rng.uniform(3, 6)
        c = car_pass(d, rng.uniform(0.25, 0.7) * (0.6 if night else 1.0))
        s = rng.integers(0, n - len(c))
        x[s:s + len(c)] += c
    if not night:
        x += chatter(sec) * 0.08
    else:
        t = t_of(sec)
        # crickets: 4.6 kHz pulses in little bursts
        chirp = np.sin(2 * np.pi * 4600 * t) * (np.sin(2 * np.pi * 28 * t) > 0.3)
        burst = (np.sin(2 * np.pi * 0.9 * t) > 0.2) * 1.0
        x += chirp * burst * 0.025
    return norm(seamless(x), 0.6)


def horn():
    t = t_of(0.55)
    sq = lambda f: np.tanh(4 * np.sin(2 * np.pi * f * t))
    x = (sq(415) + sq(523)) * 0.5
    x = fft_band(x, 200, 3000) * env(len(t), 0.02, 0.12)
    gap = np.zeros(int(0.08 * SR))
    x2 = x[: int(0.25 * SR)] * env(int(0.25 * SR), 0.01, 0.05)
    return norm(room(lowpass(np.concatenate([x2, gap, x]), 2500)), 0.6)


def siren():
    t = t_of(4.0)
    f = 700 + 350 * np.sin(2 * np.pi * 0.5 * t - np.pi / 2)
    ph = 2 * np.pi * np.cumsum(f) / SR
    x = np.sin(ph) + 0.3 * np.sin(2 * ph)
    x *= env(len(t), 0.8, 1.2)
    return norm(room(lowpass(x, 1500), 0.08, 0.4), 0.35)  # far off


def tram_bell():
    a = bell(1250, 0.6, decay=5)
    pad = np.zeros(int(0.18 * SR))
    return norm(room(np.concatenate([a[: int(0.18 * SR)], pad * 0, a])), 0.45)


def dog():
    out = []
    for _ in range(2):
        t = t_of(0.16)
        f = 520 - 900 * t
        ph = 2 * np.pi * np.cumsum(f) / SR
        x = np.tanh(3 * np.sin(ph)) + 0.4 * fft_band(rng.standard_normal(len(t)), 300, 2500)
        out.append(x * env(len(t), 0.005, 0.08))
        out.append(np.zeros(int(0.15 * SR)))
    return norm(room(lowpass(np.concatenate(out), 1800), 0.07, 0.4), 0.4)


# --- buildings --------------------------------------------------------------------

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
    d = os.path.join(ROOT, "street")
    save_ogg(os.path.join(d, "day_loop.ogg"), street_loop(40, False))
    save_ogg(os.path.join(d, "night_loop.ogg"), street_loop(40, True))
    save_ogg(os.path.join(d, "horn.ogg"), horn())
    save_ogg(os.path.join(d, "siren.ogg"), siren())
    save_ogg(os.path.join(d, "tram_bell.ogg"), tram_bell())
    save_ogg(os.path.join(d, "dog.ogg"), dog())
    b = os.path.join(ROOT, "buildings")
    save_ogg(os.path.join(b, "shop.ogg"), shop_bell())
    save_ogg(os.path.join(b, "hq.ogg"), knock(3, 0.14, 95))
    save_ogg(os.path.join(b, "lot.ogg"), crate())
    save_ogg(os.path.join(b, "bank.ogg"), register())
    save_ogg(os.path.join(b, "station.ogg"), whistle())
    save_ogg(os.path.join(b, "prison.ogg"), clank())


if __name__ == "__main__":
    make_voices()
    make_fx()
    print("sounds written to", os.path.normpath(ROOT))
