"""Generate original placeholder-free BGM loops for the JRPG (AUDIO-01).

Pure standard library (wave, math, random, struct). Deterministic output.
Usage: python Tools/Audio/gen_jrpg_bgm.py [output_dir]
Default output: HitoriProject/Content/Sounds/BGM/
Each track is rendered to an exact whole number of bars so it loops seamlessly.
"""
import math
import os
import random
import struct
import sys
import wave

SR = 22050


def midi_hz(n):
    return 440.0 * 2.0 ** ((n - 69) / 12.0)


# --------------------------------------------------------------------------
# Oscillators and envelopes
# --------------------------------------------------------------------------
def osc(kind, phase):
    p = phase % 1.0
    if kind == "square":
        return 1.0 if p < 0.5 else -1.0
    if kind == "pulse":
        return 1.0 if p < 0.25 else -1.0
    if kind == "tri":
        return 4.0 * p - 1.0 if p < 0.5 else 3.0 - 4.0 * p
    if kind == "saw":
        return 2.0 * p - 1.0
    return math.sin(2.0 * math.pi * p)


def env(t, dur, a, d, s, r):
    if t < a:
        return t / a if a > 0 else 1.0
    if t < a + d:
        return 1.0 - (1.0 - s) * (t - a) / d
    if t < dur - r:
        return s
    if t < dur:
        return s * max(0.0, (dur - t) / r)
    return 0.0


class Track:
    def __init__(self, bpm, bars, beats_per_bar=4):
        self.bpm = bpm
        self.beat = 60.0 / bpm
        self.length = int(round(bars * beats_per_bar * self.beat * SR))
        self.buf = [0.0] * self.length

    def note(self, start_beat, len_beats, midi, kind, vol, adsr=(0.005, 0.08, 0.6, 0.05), vibrato=0.0):
        start = int(start_beat * self.beat * SR)
        dur = len_beats * self.beat
        n = int(dur * SR)
        f = midi_hz(midi)
        a, d, s, r = adsr
        phase = 0.0
        for i in range(n):
            idx = start + i
            if idx >= self.length:
                idx -= self.length          # wrap tails so the loop stays seamless
            t = i / SR
            fm = f * (1.0 + vibrato * math.sin(2 * math.pi * 5.5 * t)) if vibrato else f
            phase += fm / SR
            self.buf[idx] += osc(kind, phase) * vol * env(t, dur, a, d, s, r)

    def kick(self, beat_pos, vol=0.9):
        start = int(beat_pos * self.beat * SR)
        n = int(0.22 * SR)
        phase = 0.0
        for i in range(n):
            idx = (start + i) % self.length
            t = i / SR
            f = 45.0 + 110.0 * math.exp(-t * 30.0)
            phase += f / SR
            self.buf[idx] += math.sin(2 * math.pi * phase) * vol * math.exp(-t * 14.0)

    def noise_hit(self, beat_pos, length, vol, decay, bright=0.5, seed=0):
        rng = random.Random(seed + int(beat_pos * 1000))
        start = int(beat_pos * self.beat * SR)
        n = int(length * SR)
        prev = 0.0
        for i in range(n):
            idx = (start + i) % self.length
            t = i / SR
            w = rng.uniform(-1.0, 1.0)
            # crude high-pass: mix of sample and its difference from the previous one
            out = (1.0 - bright) * w + bright * (w - prev)
            prev = w
            self.buf[idx] += out * vol * math.exp(-t * decay)

    def snare(self, beat_pos, vol=0.45):
        self.noise_hit(beat_pos, 0.18, vol, 22.0, bright=0.3, seed=7)
        self.note(beat_pos, 0.12, 50, "tri", vol * 0.5, (0.001, 0.05, 0.0, 0.01))

    def hat(self, beat_pos, vol=0.12):
        self.noise_hit(beat_pos, 0.05, vol, 70.0, bright=0.95, seed=3)

    def save(self, path, peak=0.72):
        m = max(1e-9, max(abs(x) for x in self.buf))
        g = peak / m
        frames = bytearray()
        for x in self.buf:
            v = max(-1.0, min(1.0, x * g))
            frames += struct.pack("<h", int(v * 32767))
        with wave.open(path, "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes(bytes(frames))
        print("wrote", path, "%.1fs" % (self.length / SR))


# --------------------------------------------------------------------------
# Song helpers
# --------------------------------------------------------------------------
def chord_tones(root, quality):
    third = 3 if quality == "m" else 4
    fifth = 6 if quality == "dim" else 7
    if quality == "dim":
        third = 3
    return [root, root + third, root + fifth]


def melody(track, progression, octave_base, rng, kind, vol, density=0.6, step=0.5, start_bar=0, adsr=None, vibrato=0.004):
    """Chord-tone melody with passing steps; step = note grid in beats."""
    prev = None
    for bar, (root, q) in enumerate(progression):
        tones = chord_tones(root, q)
        pool = sorted({t + octave_base + o for t in tones for o in (0, 12)})
        beat = 0.0
        while beat < 4.0 - 1e-6:
            length = step * rng.choice([1, 1, 2, 2, 3]) if step < 1 else step
            length = min(length, 4.0 - beat)
            if rng.random() < density:
                if prev is None:
                    n = rng.choice(pool)
                else:
                    n = min(pool, key=lambda p: abs(p - prev) + rng.random() * 5)
                prev = n
                track.note((start_bar + bar) * 4 + beat, length * 0.95, n, kind, vol,
                           adsr or (0.01, 0.1, 0.55, 0.06), vibrato)
            beat += length


def make_title(out):
    t = Track(bpm=84, bars=8)
    prog = [(60, ""), (57, "m"), (53, ""), (55, ""), (60, ""), (57, "m"), (53, ""), (55, "")]
    rng = random.Random(11)
    for bar, (root, q) in enumerate(prog):
        tones = chord_tones(root, q)
        # pad
        for tone in tones:
            t.note(bar * 4, 4.0, tone, "tri", 0.10, (0.6, 0.5, 0.8, 0.6))
        # arpeggio
        arp = [tones[0] + 12, tones[1] + 12, tones[2] + 12, tones[1] + 12]
        for i in range(8):
            t.note(bar * 4 + i * 0.5, 0.45, arp[i % 4], "sine", 0.16, (0.005, 0.2, 0.3, 0.1))
        t.note(bar * 4, 4.0, root - 24, "sine", 0.22, (0.05, 0.3, 0.7, 0.3))
    melody(t, prog, 12, rng, "pulse", 0.07, density=0.45, step=1.0, adsr=(0.03, 0.2, 0.6, 0.2))
    t.save(os.path.join(out, "BGM_Title.wav"))


def make_field(out):
    t = Track(bpm=104, bars=8)
    prog = [(60, ""), (55, ""), (57, "m"), (53, ""), (60, ""), (55, ""), (53, ""), (55, "")]
    rng = random.Random(22)
    for bar, (root, q) in enumerate(prog):
        tones = chord_tones(root, q)
        for i in range(4):
            b = bar * 4 + i
            t.note(b, 0.9, root - 24 if i % 2 == 0 else root - 17, "tri", 0.30, (0.005, 0.1, 0.7, 0.05))
            t.note(b + 0.5, 0.4, tones[(i + 1) % 3], "square", 0.05, (0.002, 0.06, 0.2, 0.03))
            t.hat(b + 0.5)
            if i in (0, 2):
                t.kick(b, 0.55)
            else:
                t.snare(b, 0.25)
    melody(t, prog, 12, rng, "square", 0.10, density=0.7, step=0.5)
    t.save(os.path.join(out, "BGM_Field.wav"))


def make_battle(out):
    t = Track(bpm=132, bars=8)
    prog = [(57, "m"), (57, "m"), (53, ""), (55, ""), (57, "m"), (52, ""), (53, ""), (52, "")]
    rng = random.Random(33)
    for bar, (root, q) in enumerate(prog):
        tones = chord_tones(root, q)
        for i in range(8):
            b = bar * 4 + i * 0.5
            t.note(b, 0.42, root - 24 + (12 if i % 4 == 3 else 0), "saw", 0.16, (0.002, 0.05, 0.6, 0.03))
            t.hat(b, 0.10)
        for i in range(4):
            b = bar * 4 + i
            t.kick(b, 0.7)
            if i in (1, 3):
                t.snare(b, 0.38)
            t.note(b + 0.25, 0.2, tones[i % 3] + 12, "pulse", 0.04, (0.001, 0.05, 0.1, 0.02))
    melody(t, prog, 12, rng, "square", 0.11, density=0.8, step=0.5, vibrato=0.006)
    t.save(os.path.join(out, "BGM_Battle.wav"))


def make_boss(out):
    t = Track(bpm=146, bars=8)
    prog = [(52, "m"), (52, "m"), (53, ""), (51, "dim"), (52, "m"), (48, ""), (50, ""), (47, "dim")]
    rng = random.Random(44)
    for bar, (root, q) in enumerate(prog):
        tones = chord_tones(root, q)
        for tone in tones:
            t.note(bar * 4, 4.0, tone, "saw", 0.04, (0.3, 0.4, 0.7, 0.3))
        for i in range(16):
            b = bar * 4 + i * 0.25
            accent = 0.22 if i % 4 == 0 else 0.12
            t.note(b, 0.22, root - 24, "saw", accent, (0.001, 0.04, 0.5, 0.02))
        for i in range(4):
            b = bar * 4 + i
            t.kick(b, 0.8)
            t.kick(b + 0.75, 0.45)
            if i in (1, 3):
                t.snare(b, 0.45)
            t.hat(b + 0.5, 0.14)
    melody(t, prog, 12, rng, "square", 0.10, density=0.65, step=0.5, vibrato=0.008)
    t.save(os.path.join(out, "BGM_Boss.wav"))


def make_ending(out):
    t = Track(bpm=104, bars=8)
    prog = [(53, ""), (55, ""), (52, "m"), (57, "m"), (50, "m"), (55, ""), (60, ""), (60, "")]
    rng = random.Random(55)
    for bar, (root, q) in enumerate(prog):
        tones = chord_tones(root, q)
        for tone in tones:
            t.note(bar * 4, 4.0, tone, "tri", 0.10, (0.8, 0.5, 0.8, 0.8))
        t.note(bar * 4, 4.0, root - 24, "sine", 0.22, (0.1, 0.4, 0.7, 0.5))
        for i in range(4):
            t.note(bar * 4 + i, 0.9, tones[i % 3] + 12, "sine", 0.10, (0.005, 0.4, 0.2, 0.3))
    melody(t, prog, 24, rng, "sine", 0.14, density=0.55, step=1.0, adsr=(0.01, 0.5, 0.3, 0.4), vibrato=0.0)
    t.save(os.path.join(out, "BGM_Ending.wav"))


def main():
    root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(root, "HitoriProject", "Content", "Sounds", "BGM")
    os.makedirs(out, exist_ok=True)
    for fn in (make_title, make_field, make_battle, make_boss, make_ending):
        fn(out)


if __name__ == "__main__":
    main()
