"""Turns alea's renders into the files the game loads.

  one-shots (footsteps, whoosh): silence trimmed, levelled, mono WAV
  ambiences: made to loop without a click, Ogg Vorbis
  music: short fades at both ends, Ogg Vorbis

Usage: build.py <folder with alea's WAV files> <output folder>
"""
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from scipy.io import wavfile

SRC, DST = Path(sys.argv[1]), Path(sys.argv[2])
RATE = 44100

# index of each render in sounds.alea -> (name, kind)
SOUNDS = {
    0: ("step_grass", "shot"), 1: ("step_hard", "shot"), 2: ("step_wood", "shot"),
    3: ("whoosh", "shot"),
    4: ("amb_country", "loop"), 5: ("amb_city", "loop"),
    6: ("amb_indoor", "loop"), 7: ("amb_water", "loop"),
}


def read(path):
    rate, data = wavfile.read(path)
    assert rate == RATE, f"{path}: {rate} Hz"
    return data.astype(np.float64) / 32768.0


def write_wav(path, x):
    wavfile.write(path, RATE, np.clip(x * 32767.0, -32768, 32767).astype(np.int16))


def write_ogg(path, x, quality):
    with tempfile.NamedTemporaryFile(suffix=".wav") as tmp:
        write_wav(tmp.name, x)
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", tmp.name,
                        "-c:a", "libvorbis", "-q:a", str(quality), str(path)], check=True)


def shot(x, peak):
    """Trim the silence around a short sound, fade its end, set its peak."""
    mono = x.mean(axis=1)
    loud = np.where(np.abs(mono) > np.abs(mono).max() * 0.01)[0]
    start = max(loud[0] - 40, 0)
    end = min(loud[-1] + int(0.02 * RATE), len(mono))
    mono = mono[start:end].copy()
    fade = min(int(0.015 * RATE), len(mono))
    mono[-fade:] *= np.linspace(1.0, 0.0, fade)
    return mono * (peak / np.abs(mono).max())


def loop(x, level, overlap=3.0):
    """Fold the last seconds over the first, so the end runs into the start."""
    n = int(overlap * RATE)
    body = x[:-n].copy()
    tail = x[-n:]
    ramp = np.linspace(0.0, 1.0, n)[:, None]
    # equal-power crossfade: the sound is noise-like, levels add as powers
    body[:n] = body[:n] * np.sin(ramp * np.pi / 2) + tail * np.cos(ramp * np.pi / 2)
    rms = np.sqrt((body ** 2).mean())
    body *= level / rms
    return body / max(1.0, np.abs(body).max() / 0.95)


def music(x, level):
    n_in, n_out = int(0.5 * RATE), int(4.0 * RATE)
    x = x.copy()
    x[:n_in] *= np.linspace(0.0, 1.0, n_in)[:, None]
    x[-n_out:] *= np.linspace(1.0, 0.0, n_out)[:, None]
    x *= level / np.sqrt((x ** 2).mean())
    return x / max(1.0, np.abs(x).max() / 0.95)


made = []
for path in sorted(SRC.glob("sounds-*.wav")):
    stem = path.stem                      # sounds-<seed hex>[-<index>]
    parts = stem.split("-")
    seed = int(parts[1], 16)
    index = int(parts[2]) if len(parts) > 2 else 0
    name, kind = SOUNDS[index]
    if kind == "shot":
        if name == "whoosh" and seed > 2:
            continue
        out = DST / f"{name}_{seed}.wav"
        write_wav(out, shot(read(path), 0.8 if name != "whoosh" else 0.6))
        made.append(out)
    elif seed == 1:                        # one edition of each ambience is enough
        out = DST / f"{name}.ogg"
        write_ogg(out, loop(read(path), 0.10), 4)
        made.append(out)

for prefix, name in (("country", "music_country"), ("city", "music_city")):
    for path in sorted(SRC.glob(f"{prefix}-*.wav")):
        seed = int(path.stem.split("-")[1], 16)
        out = DST / f"{name}_{seed}.ogg"
        write_ogg(out, music(read(path), 0.10), 5)
        made.append(out)

for out in made:
    print(f"{out.name:24s} {out.stat().st_size / 1024:7.0f} KB")
