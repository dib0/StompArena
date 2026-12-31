#!/usr/bin/env python3
"""Generates every sound and both music loops of Stompyard.

Output: assets/audio/<name>.pcm, raw signed 16-bit little-endian mono at
22050 Hz. The game loads these files directly (see scripts/sfx.gd), so no
Godot import step is involved. Run from the project root:

    python3 tools/make_audio.py
"""
import math
import os
import random
import struct

RATE = 22050
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio")


def square(ph, duty=0.5):
    return 1.0 if (ph % 1.0) < duty else -1.0


def tri(ph):
    return 4.0 * abs((ph % 1.0) - 0.5) - 1.0


def tone(dur, f0, f1=None, wave="sq", vol=0.5, duty=0.5, attack=0.004, decay=None, vib=0.0):
    """A single voice gliding from f0 to f1 with a simple envelope."""
    n = int(dur * RATE)
    f1 = f0 if f1 is None else f1
    out = []
    ph = 0.0
    for i in range(n):
        t = i / n
        f = f0 + (f1 - f0) * t
        if vib:
            f *= 1.0 + vib * math.sin(i / RATE * 2 * math.pi * 18)
        ph += f / RATE
        if wave == "sq":
            s = square(ph, duty)
        elif wave == "tri":
            s = tri(ph)
        else:
            s = math.sin(ph * 2 * math.pi)
        env = min(1.0, (i / RATE) / attack) if attack else 1.0
        env *= (1.0 - t) if decay is None else math.exp(-decay * i / RATE)
        out.append(s * env * vol)
    return out


def noise(dur, vol=0.5, decay=20.0, hold=1, seed=1):
    rnd = random.Random(seed)
    n = int(dur * RATE)
    out = []
    v = 0.0
    for i in range(n):
        if i % hold == 0:
            v = rnd.uniform(-1, 1)
        out.append(v * vol * math.exp(-decay * i / RATE))
    return out


def mix(*tracks):
    n = max(len(t) for t in tracks)
    out = [0.0] * n
    for t in tracks:
        for i, s in enumerate(t):
            out[i] += s
    return out


def seq(*parts):
    out = []
    for p in parts:
        out.extend(p)
    return out


def add(buf, start, part):
    """Mixes `part` into `buf` at sample `start`, wrapping around the end."""
    n = len(buf)
    for i, s in enumerate(part):
        buf[(start + i) % n] += s


def write(name, samples):
    os.makedirs(OUT, exist_ok=True)
    data = bytearray()
    for s in samples:
        data += struct.pack("<h", int(max(-1.0, min(1.0, s)) * 32000))
    with open(os.path.join(OUT, name + ".pcm"), "wb") as f:
        f.write(data)
    print("%-8s %6.2f s" % (name, len(samples) / RATE))


def midi(n):
    return 440.0 * 2 ** ((n - 69) / 12)


NOTES = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def note(s):
    """'A4' or 'G#5' to a frequency."""
    semis = NOTES[s[0]] + (1 if "#" in s else 0)
    return midi(12 * (int(s[-1]) + 1) + semis)


def effects():
    write("jump", tone(0.13, 320, 640, duty=0.25, vol=0.35))
    write("stomp", mix(tone(0.16, 220, 60, wave="tri", vol=0.8), noise(0.08, 0.35, 40, 3)))
    write("out", seq(tone(0.1, 520, 300, duty=0.3, vol=0.35, vib=0.03),
                     tone(0.28, 300, 90, duty=0.3, vol=0.35, vib=0.05)))
    write("pickup", seq(tone(0.06, 660, vol=0.3), tone(0.06, 880, vol=0.3), tone(0.14, 1320, vol=0.3)))
    write("bump", tone(0.07, 150, 110, vol=0.4))
    write("throw", mix(noise(0.1, 0.25, 30, 2, seed=5), tone(0.1, 900, 500, wave="tri", vol=0.25)))
    write("gem", seq(tone(0.05, 1560, wave="tri", vol=0.4), tone(0.14, 2080, wave="tri", vol=0.4)))
    write("bounce", tone(0.22, 180, 720, wave="sin", vol=0.55, vib=0.04))
    write("crack", mix(noise(0.2, 0.5, 18, 5, seed=9), tone(0.1, 120, 70, vol=0.3)))
    write("spawn", tone(0.22, 260, 780, wave="tri", vol=0.4))
    write("blip", tone(0.04, 880, vol=0.2))
    write("win", seq(*[tone(0.11, note(n), vol=0.3, duty=0.25) for n in ("C5", "E5", "G5", "C6", "G5")],
                     tone(0.5, note("C6"), vol=0.3, duty=0.25, vib=0.01)))


def song(name, bpm, chords, lead, lead_vol=0.2, swing_hat=True):
    """Renders a loop of eight bars, eight steps (eighth notes) a bar."""
    step = 60.0 / bpm / 2
    n = int(step * 8 * len(chords) * RATE)
    buf = [0.0] * n
    for bar, (root, third, fifth) in enumerate(chords):
        for s in range(8):
            at = int((bar * 8 + s) * step * RATE)
            # bass: root with an octave hop on the off beats
            b = note(root) * (2 if s % 4 == 3 else 1)
            add(buf, at, tone(step * 0.9, b, wave="tri", vol=0.34, decay=5))
            # soft broken chord
            arp = (root, third, fifth, third)[s % 4]
            add(buf, at, tone(step * 0.5, note(arp) * 2, duty=0.125, vol=0.07, decay=14))
            # drums
            if s % 4 == 0:
                add(buf, at, tone(0.09, 150, 45, wave="sin", vol=0.6))
            if s % 4 == 2:
                add(buf, at, noise(0.09, 0.22, 30, 2, seed=bar * 8 + s))
            if swing_hat and s % 2 == 1:
                add(buf, at, noise(0.03, 0.08, 90, 1, seed=100 + s))
            l = lead[bar][s]
            if l:
                length = 1
                while s + length < 8 and lead[bar][s + length] is None:
                    length += 1
                add(buf, at, tone(step * length * 0.92, note(l), duty=0.25, vol=lead_vol, decay=3.5, vib=0.004))
    write(name, buf)


def music():
    R = ""  # rest
    _ = None  # hold the previous note
    song("battle", 148,
         [("A2", "C3", "E3"), ("F2", "A2", "C3"), ("C3", "E3", "G3"), ("G2", "B2", "D3"),
          ("A2", "C3", "E3"), ("F2", "A2", "C3"), ("D3", "F3", "A3"), ("E2", "G#2", "B2")],
         [["A4", _, "C5", "E5", _, "D5", "C5", "A4"],
          ["F4", "A4", "C5", _, "F5", "E5", "C5", R],
          ["E5", _, "G5", "E5", "C5", _, "D5", "E5"],
          ["D5", "B4", "G4", _, "B4", "D5", "G5", R],
          ["A5", _, "E5", "C5", _, "E5", "A5", "G5"],
          ["F5", _, "C5", "A4", _, "C5", "F5", "E5"],
          ["D5", "F5", "A5", _, "G5", "F5", "D5", R],
          ["E5", "G#5", "B5", _, "G#5", "E5", "B4", R]])
    song("menu", 104,
         [("C3", "E3", "G3"), ("A2", "C3", "E3"), ("F2", "A2", "C3"), ("G2", "B2", "D3"),
          ("C3", "E3", "G3"), ("A2", "C3", "E3"), ("F2", "A2", "C3"), ("G2", "B2", "D3")],
         [["E5", _, "G5", _, "C6", _, "G5", "E5"],
          ["C5", _, "E5", _, "A5", _, "E5", "C5"],
          ["F5", _, "A5", _, "C6", "A5", "F5", R],
          ["D5", _, "G5", _, "B5", _, "D6", R],
          ["C6", "B5", "G5", _, "E5", _, "G5", R],
          ["A5", "G5", "E5", _, "C5", _, "E5", R],
          ["F5", _, "A5", "F5", "D5", _, "F5", R],
          ["G5", _, "B5", _, "D6", "B5", "G5", R]],
         lead_vol=0.16, swing_hat=False)


if __name__ == "__main__":
    effects()
    music()
