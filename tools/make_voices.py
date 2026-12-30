#!/usr/bin/env python3
"""Speaks every crew line in sounds/voices/ with the Kokoro text-to-speech
model (Apache 2.0, https://github.com/hexgrad/kokoro), which sounds like a
real person rather than a robot.

    python3 -m venv /tmp/kenv
    /tmp/kenv/bin/pip install kokoro-onnx soundfile
    # model files (about 350 MB) from the kokoro-onnx releases on GitHub:
    #   https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/kokoro-v1.0.onnx
    #   https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/voices-v1.0.bin
    /tmp/kenv/bin/python tools/make_voices.py /path/to/kokoro-v1.0.onnx /path/to/voices-v1.0.bin

Edit LINES to change what they say, VOICES to change who says it, then run
it again. Needs ffmpeg.
"""
import os
import subprocess
import sys
import tempfile

import soundfile as sf
from kokoro_onnx import Kokoro

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "sounds", "voices")

# folder -> (Kokoro voice, language, speed)
VOICES = {
    "v1": ("am_fenrir", "en-us", 1.0),
    "v2": ("am_michael", "en-us", 1.0),
    "v3": ("am_puck", "en-us", 1.05),
    "v4": ("bm_george", "en-gb", 1.0),
    "boss": ("am_onyx", "en-us", 0.88),
    "cop": ("am_eric", "en-us", 1.05),
    "chief": ("bm_fable", "en-gb", 0.95),
}

GANG = ["v1", "v2", "v3", "v4"]
# kind -> (folders, lines). Files come out as kind_1.ogg, kind_2.ogg...
LINES = {
    "select": (GANG, ["Yeah, boss?", "What do you need?", "I'm listening.",
                      "Talk to me.", "Ready when you are.", "Who do we lean on?"]),
    "move": (GANG, ["On my way.", "You got it.", "Consider it done.",
                    "Sure thing, boss.", "Alright, alright, I'm going.", "Forget about it, I'm on it."]),
    "attack": (GANG, ["Let 'em have it!", "With pleasure.", "Time to make an example.",
                      "He won't see it coming.", "This one's personal."]),
    "enter": (GANG, ["Let's have a word with the owner.", "Nice place. Shame if something happened to it.",
                     "We'll make him an offer.", "Time to collect."]),
    "home": (GANG, ["Back to the hideout.", "Heading home.", "Keeping my head down."]),
    "boss_select": (["boss"], ["Speak.", "What is it?", "I'm a busy man.", "You come to me on business?"]),
    "boss_move": (["boss"], ["Very well.", "See that it's done.", "Fine. Let's go."]),
    "boss_attack": (["boss"], ["Nobody crosses this family.", "Take care of it.", "Make it quick."]),
    "cop": (["cop"], ["Move along.", "Police business.", "Nothing to see here.", "Keep your nose clean, pal."]),
    "chief": (["chief"], ["What do you want?", "This better be good.", "My time costs money."]),
}

# A touch of room so the line sits in the street, then even loudness and
# the silence trimmed off both ends.
FILTER = ("highpass=f=80,aecho=0.8:0.4:28:0.08,"
          "silenceremove=start_periods=1:start_threshold=-50dB,areverse,"
          "silenceremove=start_periods=1:start_threshold=-50dB,areverse,"
          "loudnorm=I=-16:TP=-1.5")


def speak(k, folder, kind, i, text):
    voice, lang, speed = VOICES[folder]
    samples, sr = k.create(text, voice=voice, speed=speed, lang=lang)
    out = os.path.join(ROOT, folder, "%s_%d.ogg" % (kind, i))
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as f:
        raw = f.name
    sf.write(raw, samples, sr)
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", raw, "-af", FILTER, "-ar", "24000",
                    "-ac", "1", "-c:a", "libvorbis", "-q:a", "5", out], check=True)
    os.remove(raw)


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    k = Kokoro(sys.argv[1], sys.argv[2])
    for kind, (folders, lines) in LINES.items():
        for folder in folders:
            for i, text in enumerate(lines):
                speak(k, folder, kind, i + 1, text)
    print("voices written to", os.path.normpath(ROOT))


if __name__ == "__main__":
    main()
