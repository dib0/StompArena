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


def write_music(name, x):
    os.makedirs(OUT, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        wav = os.path.join(tmp, "a.wav")
        with wave.open(wav, "wb") as w:
            w.setnchannels(2)
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes(pcm16(x))
        ogg = os.path.join(tmp, "a.ogg")
        subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", wav, "-c:a", "libvorbis", "-q:a", "5", ogg],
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


def battle():
    bpm = 126.0
    beat = 60.0 / bpm
    bars = 16
    total = int(bars * 4 * beat * SR)
    chords = [("A", "min"), ("F", "maj"), ("C", "maj"), ("G", "maj"),
              ("A", "min"), ("F", "maj"), ("D", "min"), ("E", "maj")]
    roots = {"A": 45, "F": 41, "C": 48, "G": 43, "D": 50, "E": 40}
    lead = [["A4", 0, "C5", "E5", 0, "D5", "C5", "A4"],
            ["F4", "A4", "C5", 0, "F5", "E5", "C5", None],
            ["E5", 0, "G5", "E5", "C5", 0, "D5", "E5"],
            ["D5", "B4", "G4", 0, "B4", "D5", "G5", None],
            ["A5", 0, "E5", "C5", 0, "E5", "A5", "G5"],
            ["F5", 0, "C5", "A4", 0, "C5", "F5", "E5"],
            ["D5", "F5", "A5", 0, "G5", "F5", "D5", None],
            ["E5", "G#5", "B5", 0, "G#5", "E5", "B4", None]]

    drums = np.zeros((total, 2))
    bass = np.zeros((total, 2))
    pad = np.zeros((total, 2))
    arp = np.zeros((total, 2))
    mel = np.zeros((total, 2))

    for bar in range(bars):
        name, quality = chords[bar % 8]
        root = roots[name]
        third = root + (3 if quality == "min" else 4)
        tones = [root, third, root + 7]
        t0 = bar * 4 * beat
        full = bar >= 8
        for b in range(4):
            put(drums, t0 + b * beat, kick(), 0.95)
            if b % 2 == 1:
                put(drums, t0 + b * beat, stereo(clap(), 0.1), 0.8)
            put(drums, t0 + (b + 0.5) * beat, stereo(hat(open_=full and b == 3), 0.3), 0.5)
            if full:
                for q in (0.25, 0.75):
                    put(drums, t0 + (b + q) * beat, stereo(hat(), -0.3), 0.22)
            # bass on the off beats, an octave hop at the end of the bar
            for q in (0.5, 0.75) if full else (0.5,):
                n = root - 12 + (12 if (b == 3 and q == 0.5) else 0)
                d = beat * 0.24
                ph = 2 * np.pi * hz(n) * tt(d)
                s = filt(saw(ph) + 0.6 * square(ph * 0.5), lo=520) + 0.7 * np.sin(ph)
                put(bass, t0 + (b + q) * beat, s * adsr(d, 0.004, 0.03), 0.42)
        # pad: wide chord, ducked by the kick
        d = 4 * beat
        chord = np.zeros((int(d * SR), 2))
        for n in (tones[0] + 12, tones[1] + 12, tones[2] + 12, tones[0] + 24):
            chord += supersaw(d, hz(n), 5, 0.014)
        chord = filt(chord, lo=1500 if not full else 2600, hi=180)
        duck = 1.0 - 0.75 * np.exp(-7.0 * ((tt(d) / beat) % 1.0) * beat * 4)
        put(pad, t0, chord * (adsr(d, 0.02, 0.05) * duck)[:, None], 0.2)
        # arpeggio in sixteenths
        up = [tones[0], tones[1], tones[2], tones[0] + 12, tones[2], tones[1]]
        for s16 in range(16):
            n = up[s16 % len(up)] + 24 + (12 if (s16 % 8 == 7) else 0)
            put(arp, t0 + s16 * beat / 4, stereo(pluck(beat * 0.5, hz(n)), np.sin(s16 * 1.7) * 0.6),
                0.22 if full else 0.16)
        # lead in the second half
        if full:
            row = lead[bar % 8]
            for s8 in range(8):
                if not row[s8]:
                    continue
                length = 1
                while s8 + length < 8 and row[s8 + length] == 0:
                    length += 1
                d = length * beat / 2 * 0.95
                f = hz(note(row[s8]))
                ph = 2 * np.pi * f * tt(d) + 0.12 * np.sin(2 * np.pi * 5.5 * tt(d)) * np.minimum(1, tt(d) * 6)
                s = filt(square(ph, 0.3) * 0.6 + saw(ph * 1.004) * 0.5, lo=3400) * adsr(d, 0.008, 0.06)
                put(mel, t0 + s8 * beat / 2, stereo(s, 0.0), 0.2)

    # ping-pong echo on arp and lead
    for layer in (arp, mel):
        echo = np.zeros_like(layer)
        dl = int(beat * 0.75 * SR)
        echo[:, 0] = np.roll(layer[:, 1], dl) * 0.32
        echo[:, 1] = np.roll(layer[:, 0], dl * 2) * 0.22
        layer += echo

    wet = fold(reverb(pad * 0.6 + arp + mel + drums * 0.15, 1.8, 0.22), total)
    return master(wet + drums * 0.85 + bass + pad * 0.4)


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


if __name__ == "__main__":
    for old in os.listdir(OUT) if os.path.isdir(OUT) else []:
        os.remove(os.path.join(OUT, old))
    effects()
    write_music("battle", battle())
    write_music("menu", menu())
