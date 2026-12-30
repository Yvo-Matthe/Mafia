# Sound credits

## Crew voices (`voices/`)

Spoken by the [Kokoro](https://github.com/hexgrad/kokoro) text-to-speech
model, version 1.0, run with
[kokoro-onnx](https://github.com/thewh1teagle/kokoro-onnx). The model and its
voices are licensed under the Apache License 2.0, which allows using and
sharing what it speaks in this game. Made by `tools/make_voices.py`.

| Folder | Kokoro voice |
|---|---|
| v1 | am_fenrir |
| v2 | am_michael |
| v3 | am_puck |
| v4 | bm_george |
| boss | am_onyx (slowed down) |
| cop | am_eric |
| chief | bm_fable |

## Street (`street/`)

Real recordings, cut into loops and levelled by `tools/make_street.py`.
The files were taken from the CC-licensed collection at
https://github.com/Tafazzolian/still-sounds, which lists these Freesound
originals and licences (freesound.org itself could not be reached to check
them again):

| File | Made from | Licence |
|---|---|---|
| day_loop.ogg | Street recording by InspectorJ, https://freesound.org/people/InspectorJ/sounds/398159/ | CC BY (Creative Commons Attribution): credit InspectorJ |
| night_loop.ogg | Night city recording by slag777, https://freesound.org/people/slag777/sounds/167359/ | CC BY (Creative Commons Attribution): credit slag777 |
| night_loop.ogg (crickets, mixed in quietly) | Crickets recording by hdfreema, https://freesound.org/people/hdfreema/sounds/333221/ | [CC0](https://creativecommons.org/publicdomain/zero/1.0/) |

Changes: trimmed, faded into a loop, mixed (night) and made even in loudness.

## Building clicks (`buildings/`)

Synthesised from scratch by `tools/make_sounds.py`; no recordings.
