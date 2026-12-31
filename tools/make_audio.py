#!/usr/bin/env python3
"""Synthesises every sound and both music tracks of Stomp Arena.

Everything is made here from oscillators, noise, filters and a convolution
reverb; nothing is sampled. Needs numpy, and ffmpeg for the music.

    python3 tools/make_audio.py

Output in assets/audio:
    <name>.pcm   effects, raw signed 16-bit little-endian stereo, 44100 Hz
    <name>.mus   music, Ogg Vorbis (the odd extension keeps Godot's importer
                 away; scripts/sfx.gd loads the bytes itself)
"""
import os
import subprocess
import tempfile
import wave

import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio")
rng = np.random.default_rng(7)


# ---------------------------------------------------------------- building blocks

def tt(dur):
    return np.arange(int(dur * SR)) / SR


def hz(n):
    """MIDI note number to frequency."""
    return 440.0 * 2 ** ((n - 69) / 12)


NAMES = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def note(s):
    return 12 * (int(s[-1]) + 1) + NAMES[s[0]] + (1 if "#" in s else 0)


def sweep(dur, f0, f1, curve=1.0):
    """Phase of a tone gliding from f0 to f1."""
    t = tt(dur)
    f = f0 + (f1 - f0) * (t / max(dur, 1e-9)) ** curve
    return 2 * np.pi * np.cumsum(f) / SR


def saw(ph):
    return 2.0 * ((ph / (2 * np.pi)) % 1.0) - 1.0


def tri(ph):
    return 2.0 * np.abs(saw(ph)) - 1.0


def square(ph, duty=0.5):
    return np.where((ph / (2 * np.pi)) % 1.0 < duty, 1.0, -1.0)


def filt(x, lo=None, hi=None, order=2):
    """Low-pass at `lo` Hz and/or high-pass at `hi` Hz, done in the spectrum."""
    X = np.fft.rfft(x, axis=0)
    f = np.fft.rfftfreq(x.shape[0], 1 / SR)
    g = np.ones_like(f)
    if lo:
        g *= 1.0 / np.sqrt(1.0 + (f / lo) ** (2 * order))
    if hi:
        g *= 1.0 - 1.0 / np.sqrt(1.0 + (f / hi) ** (2 * order))
    if x.ndim == 2:
        g = g[:, None]
    return np.fft.irfft(X * g, n=x.shape[0], axis=0)


def decay(dur, rate, attack=0.003):
    t = tt(dur)
    return np.minimum(1.0, t / attack) * np.exp(-rate * t)


def adsr(dur, a=0.01, r=0.05):
    t = tt(dur)
    return np.minimum(1.0, t / a) * np.minimum(1.0, np.maximum(0.0, (dur - t) / r))


def stereo(x, pan=0.0):
    """Mono to stereo, pan from -1 (left) to 1 (right)."""
    a = (pan + 1) * np.pi / 4
    return np.stack([x * np.cos(a), x * np.sin(a)], axis=1)


def noise(dur):
    return rng.uniform(-1, 1, int(dur * SR))


def supersaw(dur, f, voices=5, spread=0.012):
    out = np.zeros((int(dur * SR), 2))
    t = tt(dur)
    for i in range(voices):
        d = 1.0 + spread * (i - (voices - 1) / 2) / max(1, voices - 1) * 2
        ph = 2 * np.pi * (f * d * t + rng.random())
        out += stereo(saw(ph), (i / max(1, voices - 1)) * 1.6 - 0.8)
    return out / voices


def bell(dur, f, ratio=3.5, index=3.0, rate=6.0):
    """A small FM bell."""
    t = tt(dur)
    mod = np.sin(2 * np.pi * f * ratio * t) * index * np.exp(-rate * 1.6 * t)
    return np.sin(2 * np.pi * f * t + mod) * decay(dur, rate, 0.002)


def pluck(dur, f, rate=7.0):
    t = tt(dur)
    s = saw(2 * np.pi * f * t) + 0.5 * saw(2 * np.pi * f * 1.006 * t)
    bright = filt(s, lo=5200)
    dull = filt(s, lo=650)
    return (dull + (bright - dull) * np.exp(-18 * t)) * decay(dur, rate, 0.002) * 0.6


_IR = {}


def reverb(x, seconds=1.6, mix=0.25, tone=5000):
    """Convolution reverb with a noise tail. Output is longer than the input."""
    key = (seconds, tone)
    if key not in _IR:
        n = int(seconds * SR)
        ir = rng.normal(0, 1, (n, 2)) * np.exp(-6.9 * np.arange(n) / n)[:, None]
        ir = filt(ir, lo=tone, hi=180)
        ir[: int(0.004 * SR)] = 0
        _IR[key] = ir / np.sqrt(np.sum(ir ** 2, axis=0))
    ir = _IR[key]
    n = x.shape[0] + ir.shape[0]
    size = 1 << (n - 1).bit_length()
    wet = np.fft.irfft(np.fft.rfft(x, size, axis=0) * np.fft.rfft(ir, size, axis=0), size, axis=0)[:n]
    out = wet * mix
    out[: x.shape[0]] += x
    return out


def put(buf, at, sig, gain=1.0, wrap=True):
    """Mixes `sig` into `buf` at second `at`; a loop wraps around its end."""
    i = int(at * SR)
    n = buf.shape[0]
    if sig.ndim == 1:
        sig = stereo(sig)
    if wrap:
        idx = (i + np.arange(sig.shape[0])) % n
        np.add.at(buf, idx, sig * gain)
    else:
        m = min(sig.shape[0], n - i)
        buf[i:i + m] += sig[:m] * gain


def master(x, level=0.89):
    x = np.tanh(x * 1.25)
    return x / np.max(np.abs(x)) * level


def pcm16(x):
    return (np.clip(x, -1, 1) * 32767).astype("<i2").tobytes()


def write_fx(name, x, level=0.8):
    if x.ndim == 1:
        x = stereo(x)
    x = x / np.max(np.abs(x)) * level
    fade = min(200, x.shape[0] // 4)
    x[-fade:] *= np.linspace(1, 0, fade)[:, None]
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, name + ".pcm"), "wb") as f:
        f.write(pcm16(x))
    print("%-8s %5.2f s" % (name, x.shape[0] / SR))


def write_music(name, x, quality="5"):
    os.makedirs(OUT, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        wav = os.path.join(tmp, "a.wav")
        with wave.open(wav, "wb") as w:
            w.setnchannels(2)
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes(pcm16(x))
        ogg = os.path.join(tmp, "a.ogg")
        subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", wav, "-c:a", "libvorbis", "-q:a", quality, ogg],
                       check=True)
        with open(ogg, "rb") as src, open(os.path.join(OUT, name + ".mus"), "wb") as dst:
            dst.write(src.read())
    print("%-8s %5.2f s  (%d kB)" % (name, x.shape[0] / SR, os.path.getsize(os.path.join(OUT, name + ".mus")) // 1024))


# ---------------------------------------------------------------- effects

def effects():
    # jump: a soft upward chirp with a breath of air
    d = 0.16
    ph = sweep(d, 290, 760, 0.7)
    x = (np.sin(ph) + 0.35 * tri(ph * 2)) * decay(d, 14) + filt(noise(d), lo=6000, hi=1500) * decay(d, 30) * 0.25
    write_fx("jump", x, 0.55)

    # stomp: thump, slap and a little squeak
    d = 0.3
    x = np.sin(sweep(d, 250, 42, 0.5)) * decay(d, 13) * 1.2
    x += filt(noise(d), lo=2600, hi=300) * decay(d, 38) * 0.7
    sq = np.zeros_like(x)
    k = int(0.07 * SR)
    sq[:k] = np.sin(sweep(0.07, 900, 1700)) * decay(0.07, 30) * 0.3
    write_fx("stomp", reverb(stereo(x + sq), 0.5, 0.12)[: int(0.5 * SR)], 0.9)

    # out: a falling, wobbling voice and a pop
    d = 0.5
    ph = sweep(d, 620, 110, 0.6) + 5 * np.sin(2 * np.pi * 13 * tt(d))
    x = filt(saw(ph) + saw(ph * 1.01), lo=2400) * adsr(d, 0.005, 0.2) * 0.5
    x[: int(0.03 * SR)] += filt(noise(0.03), hi=2000) * 0.5
    write_fx("out", reverb(stereo(x), 0.9, 0.2)[: int(0.9 * SR)], 0.7)

    # pickup: three rising bells
    buf = np.zeros((int(0.9 * SR), 2))
    for i, n in enumerate(("E5", "A5", "C#6")):
        put(buf, i * 0.07, stereo(bell(0.5, hz(note(n)), 2.0, 2.0, 7), -0.4 + i * 0.4), 0.5, False)
    write_fx("pickup", reverb(buf, 1.0, 0.3)[: int(1.1 * SR)], 0.6)

    # bump: a woody knock
    d = 0.12
    x = np.sin(sweep(d, 210, 120)) * decay(d, 30) + filt(noise(d), lo=3000, hi=600) * decay(d, 90) * 0.5
    write_fx("bump", x, 0.6)

    # throw: a quick whoosh
    d = 0.2
    n = noise(d)
    x = (filt(n, lo=1200, hi=500) * np.linspace(1, 0, n.size) + filt(n, lo=6000, hi=2500) * np.linspace(0, 1, n.size))
    x *= np.sin(np.pi * tt(d) / d) ** 2
    x += np.sin(sweep(d, 500, 1200)) * decay(d, 22) * 0.2
    write_fx("throw", x, 0.5)

    # gem: two glassy pings
    buf = np.zeros((int(0.8 * SR), 2))
    put(buf, 0.0, stereo(bell(0.5, hz(note("B6")), 2.76, 1.2, 9), -0.3), 0.5, False)
    put(buf, 0.06, stereo(bell(0.6, hz(note("F#6")) * 2, 2.76, 1.0, 8), 0.3), 0.45, False)
    write_fx("gem", reverb(buf, 1.2, 0.35)[: int(1.0 * SR)], 0.55)

    # bounce: boing
    d = 0.34
    ph = sweep(d, 150, 560, 0.5) + 2.5 * np.sin(2 * np.pi * 24 * tt(d)) * np.exp(-6 * tt(d))
    x = (np.sin(ph) + 0.3 * np.sin(ph * 2)) * decay(d, 8)
    write_fx("bounce", reverb(stereo(x), 0.5, 0.15)[: int(0.55 * SR)], 0.7)

    # crack: stone giving way
    d = 0.35
    x = np.zeros(int(d * SR))
    for i in range(7):
        at = int(rng.uniform(0, 0.16) * SR)
        g = filt(noise(0.09), lo=rng.uniform(1500, 5000), hi=250) * decay(0.09, 45)
        x[at:at + g.size] += g * rng.uniform(0.4, 1.0)
    x += np.sin(sweep(d, 120, 55)) * decay(d, 16) * 0.6
    write_fx("crack", x, 0.75)

    # spawn: a shimmer that opens up
    d = 0.5
    x = supersaw(d, hz(note("A4")), 5, 0.02) + supersaw(d, hz(note("E5")), 5, 0.02)
    x = filt(x, lo=4500, hi=700) * (np.sin(np.pi * tt(d) / d) ** 1.5)[:, None] * 0.5
    put(x, 0.12, stereo(bell(0.35, hz(note("A6")), 2.0, 1.5, 9)), 0.4, False)
    write_fx("spawn", reverb(x, 1.0, 0.3)[: int(0.9 * SR)], 0.5)

    # blip: menu tick
    write_fx("blip", bell(0.09, 1250, 2.0, 0.8, 40), 0.3)

    # win: a bright fanfare
    buf = np.zeros((int(2.2 * SR), 2))
    for i, n in enumerate(("C5", "E5", "G5", "C6", "E6")):
        at = i * 0.1
        put(buf, at, filt(supersaw(0.5, hz(note(n)), 5, 0.015), lo=5000) * decay(0.5, 5)[:, None], 0.4, False)
        put(buf, at, stereo(bell(0.7, hz(note(n)) * 2, 2.0, 1.5, 5), -0.5 + i * 0.25), 0.3, False)
    for n in ("C4", "G4", "C5", "E5", "G5"):
        put(buf, 0.5, filt(supersaw(1.2, hz(note(n)), 5, 0.015), lo=4200) * adsr(1.2, 0.02, 0.9)[:, None], 0.25, False)
    write_fx("win", reverb(buf, 1.6, 0.3)[: int(2.6 * SR)], 0.75)

    # countdown tick and the "go" that follows it
    write_fx("count", reverb(stereo(bell(0.3, hz(note("A5")), 2.0, 1.0, 12) + np.sin(sweep(0.3, 440, 440)) * decay(0.3, 16) * 0.5),
                             0.6, 0.2)[: int(0.5 * SR)], 0.5)
    buf = np.zeros((int(1.4 * SR), 2))
    for n in ("A4", "C#5", "E5", "A5"):
        put(buf, 0.0, filt(supersaw(0.8, hz(note(n)), 5, 0.02), lo=6000) * decay(0.8, 4)[:, None], 0.3, False)
    put(buf, 0.0, stereo(filt(noise(0.5), hi=3000) * decay(0.5, 9)), 0.25, False)
    put(buf, 0.0, kick(), 0.8, False)
    write_fx("go", reverb(buf, 1.2, 0.3)[: int(1.6 * SR)], 0.75)

    # streak: a quick run up, for double and triple stomps
    buf = np.zeros((int(1.0 * SR), 2))
    for i, n in enumerate(("E5", "G#5", "B5", "E6", "G#6")):
        put(buf, i * 0.045, stereo(bell(0.4, hz(note(n)), 2.0, 2.2, 8), -0.6 + i * 0.3), 0.4, False)
        put(buf, i * 0.045, filt(supersaw(0.2, hz(note(n)), 3, 0.02), lo=5000) * decay(0.2, 12)[:, None], 0.2, False)
    write_fx("streak", reverb(buf, 1.0, 0.3)[: int(1.2 * SR)], 0.6)

    # alarm: match point
    buf = np.zeros((int(0.9 * SR), 2))
    for i, n in enumerate(("E5", "B5", "E5", "B5")):
        put(buf, i * 0.16, filt(supersaw(0.14, hz(note(n)), 5, 0.02), lo=4500) * adsr(0.14, 0.005, 0.04)[:, None], 0.4, False)
    write_fx("alarm", reverb(buf, 0.8, 0.25)[: int(1.2 * SR)], 0.55)

    # roll: drums that build up to the results
    buf = np.zeros((int(1.9 * SR), 2))
    for i in range(22):
        at = 1.0 * (i / 22.0) ** 0.8
        put(buf, at, stereo(clap(), np.sin(i) * 0.4), 0.15 + 0.5 * i / 22.0, False)
    put(buf, 1.02, filt(rng.normal(0, 1, (int(0.85 * SR), 2)), hi=3500) * decay(0.85, 5)[:, None], 0.3, False)
    put(buf, 1.02, kick(), 0.9, False)
    write_fx("roll", reverb(buf, 1.0, 0.2)[: int(2.2 * SR)], 0.7)

    # tink: a power-up comes to rest
    write_fx("tink", bell(0.25, hz(note("C7")), 2.76, 0.7, 14), 0.3)

    # land: soft feet on the floor
    d = 0.09
    write_fx("land", np.sin(sweep(d, 130, 70)) * decay(d, 35) + filt(noise(d), lo=900, hi=200) * decay(d, 60) * 0.6, 0.35)


# ---------------------------------------------------------------- voices

# Vowels as three resonances (Hz), pitched up for small creatures.
VOWELS = {"a": (980, 1600, 3300), "i": (350, 3100, 3800), "u": (400, 920, 3000),
          "o": (580, 1040, 3100), "e": (550, 2500, 3300)}


def vowel(x, name):
    """Shapes a buzzy source into a vowel by boosting its resonances."""
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(x.size, 1 / SR)
    g = np.zeros_like(f)
    for centre, width, amp in zip(VOWELS[name], (130, 180, 260), (1.0, 0.6, 0.3)):
        g += amp * np.exp(-((f - centre) / width) ** 2)
    return np.fft.irfft(X * (g + 0.02), n=x.size)


def voice(dur, f0, f1, v0, v1, vib=0.03, curve=1.0):
    """A little creature voice gliding from one pitch and vowel to another."""
    t = tt(dur)
    ph = sweep(dur, f0, f1, curve) + vib * 12 * np.sin(2 * np.pi * 7 * t)
    src = saw(ph) + 0.3 * square(ph, 0.3) + noise(dur) * 0.05
    k = t / dur
    return (vowel(src, v0) * (1 - k) + vowel(src, v1) * k) * adsr(dur, 0.012, dur * 0.35)


def voices():
    write_fx("hup", voice(0.11, 400, 560, "u", "a"), 0.45)
    write_fx("yay", voice(0.3, 430, 700, "a", "i", 0.04, 0.6), 0.6)
    write_fx("waa", reverb(stereo(voice(0.6, 660, 250, "a", "o", 0.07, 0.7)), 0.7, 0.2)[: int(0.9 * SR)], 0.6)
    write_fx("ooh", voice(0.3, 380, 500, "o", "u", 0.03), 0.5)

    # a small crowd going wild
    buf = np.zeros((int(2.0 * SR), 2))
    for i in range(18):
        d = rng.uniform(0.45, 0.9)
        f = rng.uniform(260, 620)
        v = voice(d, f, f * rng.uniform(1.1, 1.6), "a", rng.choice(["a", "e", "i"]), 0.05, 0.6)
        put(buf, rng.uniform(0.0, 0.7), stereo(v, rng.uniform(-0.9, 0.9)), 0.25, False)
    swell = vowel(noise(1.8), "a") * np.sin(np.pi * tt(1.8) / 1.8) ** 0.7
    put(buf, 0.0, stereo(swell), 0.5, False)
    write_fx("cheer", reverb(buf, 1.4, 0.3)[: int(2.4 * SR)], 0.55)

    # menu: moving, choosing, going back
    write_fx("tick", bell(0.05, 1900, 2.0, 0.6, 60), 0.18)
    buf = np.zeros((int(0.5 * SR), 2))
    put(buf, 0.0, stereo(bell(0.2, hz(note("A5")), 2.0, 1.0, 14), -0.2), 0.5, False)
    put(buf, 0.07, stereo(bell(0.3, hz(note("E6")), 2.0, 1.0, 10), 0.2), 0.5, False)
    write_fx("ok", reverb(buf, 0.6, 0.2)[: int(0.6 * SR)], 0.4)
    buf = np.zeros((int(0.4 * SR), 2))
    put(buf, 0.0, stereo(bell(0.15, hz(note("E6")), 2.0, 0.8, 16), 0.2), 0.5, False)
    put(buf, 0.06, stereo(bell(0.25, hz(note("A5")), 2.0, 0.8, 12), -0.2), 0.5, False)
    write_fx("back", reverb(buf, 0.6, 0.2)[: int(0.5 * SR)], 0.32)


# ---------------------------------------------------------------- music

def kick(vol=1.0):
    d = 0.28
    x = np.sin(sweep(d, 165, 44, 0.35)) * decay(d, 11)
    x[: int(0.004 * SR)] += noise(0.004) * 0.4
    return x * vol


def clap():
    d = 0.22
    x = filt(noise(d), lo=5500, hi=900)
    env = np.zeros(x.size)
    for off in (0.0, 0.011, 0.023):
        i = int(off * SR)
        env[i:] += np.exp(-38 * tt(d)[: x.size - i])
    return x * env * 0.5


def hat(open_=False):
    d = 0.16 if open_ else 0.045
    return filt(noise(d), hi=7500) * decay(d, 22 if open_ else 80) * 0.5


def fold(buf, length):
    """Wraps whatever rings past the loop end back onto its start."""
    out = buf[:length].copy()
    tail = buf[length:]
    while tail.shape[0] > 0:
        m = min(tail.shape[0], length)
        out[:m] += tail[:m]
        tail = tail[m:]
    return out


MINOR = [0, 2, 3, 5, 7, 8, 10]
MAJOR = [0, 2, 4, 5, 7, 9, 11]

# One battle track per arena theme. chords: (semitones above the root, quality).
TRACKS = {
    "moss": dict(bpm=116, root=38, scale=MINOR, lead="marimba", drums="break", cutoff=1700, seed=11,
                 chords=[(0, "min"), (8, "maj"), (3, "maj"), (10, "maj"), (0, "min"), (8, "maj"), (5, "min"), (7, "maj")]),
    "frost": dict(bpm=120, root=42, scale=MINOR, lead="glass", drums="four", cutoff=2400, seed=23,
                  chords=[(0, "min"), (3, "maj"), (10, "maj"), (8, "maj"), (0, "min"), (3, "maj"), (5, "min"), (7, "maj")]),
    "ember": dict(bpm=134, root=40, scale=MINOR, lead="grit", drums="heavy", cutoff=2000, seed=37,
                  chords=[(0, "min"), (0, "min"), (1, "maj"), (0, "min"), (0, "min"), (8, "maj"), (1, "maj"), (7, "maj")]),
    "cloud": dict(bpm=124, root=48, scale=MAJOR, lead="square", drums="four", cutoff=3000, seed=41,
                  chords=[(0, "maj"), (7, "maj"), (9, "min"), (5, "maj"), (0, "maj"), (7, "maj"), (5, "maj"), (7, "maj")]),
    "ruin": dict(bpm=110, root=45, scale=MINOR, lead="pluck", drums="half", cutoff=1500, seed=53,
                 chords=[(0, "min"), (5, "min"), (7, "maj"), (0, "min"), (8, "maj"), (5, "min"), (7, "maj"), (7, "maj")]),
    "neon": dict(bpm=126, root=45, scale=MINOR, lead="square", drums="four", cutoff=2600, seed=67,
                 chords=[(0, "min"), (8, "maj"), (3, "maj"), (10, "maj"), (0, "min"), (8, "maj"), (5, "min"), (7, "maj")]),
}


def tune(spec):
    """Writes an eight bar melody for a chord progression: chord notes on the
    strong beats, steps along the scale in between, a rest to end most bars."""
    r = np.random.default_rng(spec["seed"])
    scale = [spec["root"] + 24 + o * 12 + s for o in range(3) for s in spec["scale"]]
    at = len(spec["scale"]) + 2
    rows = []
    for off, quality in spec["chords"]:
        root = spec["root"] + off
        tones = {(root + t) % 12 for t in (0, 3 if quality == "min" else 4, 7)}
        row = []
        for s8 in range(8):
            if s8 == 7 and r.random() < 0.7:
                row.append(None)
                continue
            if s8 in (1, 5) and r.random() < 0.45:
                row.append(0)
                continue
            at = int(np.clip(at + r.choice([-2, -1, -1, 1, 1, 2, 3]), 2, len(scale) - 3))
            if s8 in (0, 4) or scale[at] % 12 not in spec["scale_set"]:
                near = sorted(range(len(scale)), key=lambda i: (scale[i] % 12 not in tones, abs(i - at)))
                at = near[0]
            row.append(scale[at])
        rows.append(row)
    return rows


def lead_voice(kind, f, d):
    t = tt(d)
    vib = 0.12 * np.sin(2 * np.pi * 5.5 * t) * np.minimum(1, t * 6)
    ph = 2 * np.pi * f * t + vib
    if kind == "marimba":
        return bell(max(d, 0.45), f, 4.0, 1.1, 7.0)[: t.size] * 1.3 + np.sin(ph) * decay(d, 9) * 0.5
    if kind == "glass":
        return bell(max(d, 0.6), f, 2.76, 1.6, 4.0)[: t.size] * 1.2 + bell(max(d, 0.6), f * 2, 2.0, 0.6, 6.0)[: t.size] * 0.3
    if kind == "grit":
        s = saw(ph) + saw(ph * 1.007) + 0.5 * square(ph * 0.5)
        return np.tanh(filt(s, lo=2800) * 2.2) * adsr(d, 0.004, 0.05) * 0.6
    if kind == "pluck":
        return pluck(max(d, 0.3), f, 5.0)[: t.size] * 1.6 + pluck(max(d, 0.3), f * 2, 9.0)[: t.size] * 0.4
    return filt(square(ph, 0.3) * 0.6 + saw(ph * 1.004) * 0.5, lo=3400) * adsr(d, 0.008, 0.06)


def battle(name):
    spec = dict(TRACKS[name])
    spec["scale_set"] = {(spec["root"] + s) % 12 for s in spec["scale"]}
    rs = np.random.default_rng(spec["seed"])
    beat = 60.0 / spec["bpm"]
    bars = 16
    total = int(bars * 4 * beat * SR)
    lead = tune(spec)
    kind = spec["drums"]

    drums = np.zeros((total, 2))
    bass = np.zeros((total, 2))
    pad = np.zeros((total, 2))
    arp = np.zeros((total, 2))
    mel = np.zeros((total, 2))
    # a second recording that plays in step with the first; the game fades
    # it in when a match is about to be decided
    hype = np.zeros((total, 2))

    crash = filt(rng.normal(0, 1, (int(1.6 * SR), 2)), hi=3500) * decay(1.6, 3.5)[:, None] * 0.25
    rise = filt(noise(2 * beat), lo=9000, hi=1200) * np.linspace(0, 1, int(2 * beat * SR)) ** 2.5 * 0.3

    for bar in range(bars):
        off, quality = spec["chords"][bar % 8]
        root = spec["root"] + off
        tones = [root, root + (3 if quality == "min" else 4), root + 7]
        t0 = bar * 4 * beat
        full = bar >= 8
        last = bar % 8 == 7
        if bar % 8 == 0:
            put(drums, t0, crash)
        if last:
            put(drums, t0 + 2 * beat, stereo(rise))
        for b in range(4):
            fill = last and b == 3
            if kind in ("four", "heavy"):
                put(drums, t0 + b * beat, kick(1.1 if kind == "heavy" else 1.0), 0.95)
            elif kind == "break":
                if b in (0, 2):
                    put(drums, t0 + b * beat, kick(), 0.95)
                if b == 1 or (b == 3 and full):
                    put(drums, t0 + (b + 0.5) * beat, kick(0.8), 0.7)
            else:  # half time
                if b == 0:
                    put(drums, t0, kick(1.1), 1.0)
                if b == 2 and full:
                    put(drums, t0 + 2.5 * beat, kick(0.8), 0.7)
            snare_on = (b == 2) if kind == "half" else (b % 2 == 1)
            if snare_on and not fill:
                put(drums, t0 + b * beat, stereo(clap(), 0.1), 0.85)
            if fill:      # a roll into the next section
                for i in range(4):
                    put(drums, t0 + (b + i / 4) * beat, stereo(clap(), -0.3 + i * 0.2), 0.35 + i * 0.15)
            put(drums, t0 + (b + 0.5) * beat, stereo(hat(open_=(full or kind == "heavy") and b == 3), 0.3), 0.5)
            if full or kind == "break":
                for q in (0.25, 0.75):
                    put(drums, t0 + (b + q) * beat, stereo(hat(), -0.3), 0.14 + 0.1 * rs.random())
            for q in ((0.5, 0.75) if full else (0.5,)):
                n = root - 12 + (12 if (b == 3 and q == 0.5) else 0)
                d = beat * 0.24
                ph = 2 * np.pi * hz(n) * tt(d)
                s = filt(saw(ph) + 0.6 * square(ph * 0.5), lo=520 if kind != "heavy" else 900) + 0.7 * np.sin(ph)
                if kind == "heavy":
                    s = np.tanh(s * 1.8)
                put(bass, t0 + (b + q) * beat, s * adsr(d, 0.004, 0.03), 0.42)
            if kind in ("half", "break"):      # a long note under the bar as well
                d = beat * 0.9
                put(bass, t0 + b * beat, np.sin(2 * np.pi * hz(root - 12) * tt(d)) * adsr(d, 0.01, 0.1), 0.22)
        d = 4 * beat
        chord = np.zeros((int(d * SR), 2))
        for n in (tones[0] + 12, tones[1] + 12, tones[2] + 12, tones[0] + 24):
            chord += supersaw(d, hz(n), 5, 0.014)
        chord = filt(chord, lo=spec["cutoff"] * (1.0 if full else 0.6), hi=180)
        duck = 1.0 - 0.75 * np.exp(-7.0 * ((tt(d) / beat) % 1.0) * beat * 4)
        put(pad, t0, chord * (adsr(d, 0.02, 0.05) * duck)[:, None], 0.2)
        up = [tones[0], tones[1], tones[2], tones[0] + 12, tones[2], tones[1]]
        steps = 16 if kind != "half" else 8
        for st in range(steps):
            n = up[st % len(up)] + 24 + (12 if (st % 8 == 7) else 0)
            put(arp, t0 + st * 4 * beat / steps, stereo(pluck(beat * 0.5, hz(n)), np.sin(st * 1.7) * 0.6),
                0.2 if full else 0.14)
        # the extra layer: busy hats, toms, a high sparkle and the tune in bells
        for s16 in range(16):
            put(hype, t0 + s16 * beat / 4, stereo(hat(), 0.5 if s16 % 2 else -0.5), 0.3 if s16 % 4 == 2 else 0.16)
            n = up[(s16 * 5) % len(up)] + 36
            put(hype, t0 + s16 * beat / 4, stereo(pluck(beat * 0.3, hz(n), 12.0), np.cos(s16 * 2.3) * 0.7), 0.1)
        put(hype, t0 + 3.5 * beat, kick(0.8), 0.6)
        if bar % 2 == 1:
            for i, tf in enumerate((210, 160, 120)):
                d = 0.22
                put(hype, t0 + (3 + i / 4) * beat, stereo(np.sin(sweep(d, tf, tf * 0.55)) * decay(d, 12), -0.5 + i * 0.5), 0.5)
        for s8 in range(8):
            if lead[bar % 8][s8]:
                put(hype, t0 + s8 * beat / 2, stereo(bell(0.5, hz(lead[bar % 8][s8] + 12), 2.0, 1.4, 7), np.sin(s8) * 0.5), 0.14)

        # the tune: hinted at in the first half, out in front in the second
        row = lead[bar % 8]
        for s8 in range(8):
            if not row[s8] or (not full and s8 % 4 not in (0, 2)):
                continue
            length = 1
            while s8 + length < 8 and row[s8 + length] == 0:
                length += 1
            d = length * beat / 2 * 0.95
            put(mel, t0 + s8 * beat / 2, stereo(lead_voice(spec["lead"], hz(row[s8]), d), 0.0),
                0.2 if full else 0.09)

    for layer in (arp, mel):
        echo = np.zeros_like(layer)
        dl = int(beat * 0.75 * SR)
        echo[:, 0] = np.roll(layer[:, 1], dl) * 0.32
        echo[:, 1] = np.roll(layer[:, 0], dl * 2) * 0.22
        layer += echo

    wet = fold(reverb(pad * 0.6 + arp + mel + drums * 0.15, 1.8, 0.22), total)
    extra = fold(reverb(hype, 1.2, 0.18), total)
    return master(wet + drums * 0.85 + bass + pad * 0.4), master(extra, 0.5)


def menu():
    bpm = 84.0
    beat = 60.0 / bpm
    bars = 8
    total = int(bars * 4 * beat * SR)
    chords = [[48, 52, 55, 59], [45, 48, 52, 55], [41, 45, 48, 52], [43, 47, 50, 52]] * 2
    tune = [["E5", 0, "G5", 0, "C6", 0, "G5", "E5"],
            ["C5", 0, "E5", 0, "A5", 0, "E5", "C5"],
            ["F5", 0, "A5", 0, "C6", "A5", "F5", None],
            ["D5", 0, "G5", 0, "B5", 0, "D6", None],
            ["C6", "B5", "G5", 0, "E5", 0, "G5", None],
            ["A5", "G5", "E5", 0, "C5", 0, "E5", None],
            ["F5", 0, "A5", "F5", "D5", 0, "F5", None],
            ["G5", 0, "B5", 0, "D6", "B5", "G5", None]]
    pad = np.zeros((total, 2))
    bells = np.zeros((total, 2))
    beat_l = np.zeros((total, 2))
    sub = np.zeros((total, 2))
    for bar in range(bars):
        t0 = bar * 4 * beat
        d = 4 * beat
        chord = np.zeros((int(d * SR), 2))
        for n in chords[bar]:
            chord += supersaw(d, hz(n + 12), 5, 0.01)
        swell = 0.75 + 0.25 * np.sin(2 * np.pi * tt(d) / d - np.pi / 2)
        put(pad, t0, filt(chord, lo=1300, hi=150) * (adsr(d, 0.25, 0.3) * swell)[:, None], 0.22)
        put(sub, t0, np.sin(2 * np.pi * hz(chords[bar][0] - 12) * tt(d)) * adsr(d, 0.05, 0.4), 0.3)
        for b in range(4):
            if b % 2 == 0:
                put(beat_l, t0 + b * beat, kick(0.7), 0.6)
            else:
                rim = np.sin(2 * np.pi * 820 * tt(0.05)) * decay(0.05, 70) + filt(noise(0.05), hi=3000) * decay(0.05, 90)
                put(beat_l, t0 + b * beat, stereo(rim, 0.25), 0.25)
            for q in (0.0, 0.5):
                put(beat_l, t0 + (b + q) * beat, stereo(hat(), -0.4 if q else 0.4), 0.12 if q else 0.07)
        for s8 in range(8):
            if not tune[bar][s8]:
                continue
            f = hz(note(tune[bar][s8]))
            put(bells, t0 + s8 * beat / 2, stereo(bell(1.4, f, 2.0, 1.6, 3.2), np.sin(s8 * 2.1) * 0.5), 0.2)
            put(bells, t0 + s8 * beat / 2, stereo(bell(1.0, f * 2, 3.0, 0.8, 5.0), -np.sin(s8 * 2.1) * 0.5), 0.05)
    echo = np.zeros_like(bells)
    dl = int(beat * 1.5 * SR)
    echo[:, 0] = np.roll(bells[:, 1], dl) * 0.3
    echo[:, 1] = np.roll(bells[:, 0], dl * 2) * 0.2
    bells += echo
    wet = fold(reverb(pad + bells + beat_l * 0.2, 2.6, 0.35, 4200), total)
    return master(wet + beat_l * 0.8 + sub, 0.8)


# ---------------------------------------------------------------- ambience

def wind(dur, lo, hi, cycles, depth=0.6):
    """Filtered noise that swells `cycles` times; loops without a seam because
    the filter works on the whole buffer as a circle."""
    n = int(dur * SR)
    x = filt(rng.normal(0, 1, (n, 2)), lo=lo, hi=hi)
    x /= np.max(np.abs(x))
    lfo = 1.0 - depth * (0.5 + 0.5 * np.sin(2 * np.pi * cycles * np.arange(n) / n + rng.random() * 6))
    return x * lfo[:, None]


def air(name):
    """Ten seconds of the place itself, to sit quietly under the music."""
    dur = 10.0
    n = int(dur * SR)
    buf = np.zeros((n, 2))
    if name == "moss":          # a night wood: a breeze and crickets
        buf += wind(dur, 900, 200, 2) * 0.35
        for side, f, every in ((-0.6, 4300.0, 1.0), (0.5, 4800.0, 1.25)):
            for k in range(int(dur / every)):
                d = 0.28
                chirp = np.sin(2 * np.pi * f * tt(d)) * (0.5 + 0.5 * np.sin(2 * np.pi * 32 * tt(d))) * adsr(d, 0.02, 0.05)
                put(buf, k * every + 0.2, stereo(chirp, side), 0.09)
    elif name == "frost":       # wind over ice, with a thin whistle in it
        buf += wind(dur, 1400, 350, 3, 0.8) * 0.55
        buf += wind(dur, 1100, 850, 2, 0.95) * 0.25
    elif name == "ember":       # the ground rumbles and spits
        buf += wind(dur, 130, 30, 4, 0.5) * 0.9
        for k in range(40):
            d = 0.03
            put(buf, rng.uniform(0, dur), stereo(filt(noise(d), hi=1800) * decay(d, 120), rng.uniform(-1, 1)),
                rng.uniform(0.05, 0.25))
    elif name == "cloud":       # high, open air and far-off chimes
        buf += wind(dur, 2600, 600, 2, 0.5) * 0.3
        for k, nn in enumerate(("E6", "A6", "C#7", "B6", "E7")):
            put(buf, k * 2.0 + 0.7, reverb(stereo(bell(1.2, hz(note(nn)), 2.76, 0.8, 4), np.sin(k) * 0.7), 2.0, 0.5), 0.07)
    elif name == "ruin":        # dry wind and a low drone
        buf += wind(dur, 700, 150, 2, 0.7) * 0.5
        t = np.arange(n) / SR
        buf += stereo(np.sin(2 * np.pi * 73.4 * t) * (0.6 + 0.4 * np.sin(2 * np.pi * 0.2 * t))) * 0.12
    else:                       # rain on the city and the hum of it
        buf += wind(dur, 12000, 3200, 1, 0.15) * 0.3
        t = np.arange(n) / SR
        buf += stereo(np.sin(2 * np.pi * 100 * t) + 0.4 * np.sin(2 * np.pi * 200 * t)) * 0.04
        buf += wind(dur, 500, 120, 3, 0.9) * 0.25
    return buf / np.max(np.abs(buf)) * 0.7


if __name__ == "__main__":
    for old in os.listdir(OUT) if os.path.isdir(OUT) else []:
        os.remove(os.path.join(OUT, old))
    effects()
    voices()
    for name in TRACKS:
        write_music(name + "_air", air(name), "2")
    for name in TRACKS:
        base, extra = battle(name)
        write_music(name, base)
        write_music(name + "_hype", extra, "3")
    write_music("menu", menu())
