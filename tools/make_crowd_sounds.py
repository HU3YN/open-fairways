#!/usr/bin/env python3
"""Make the tournament crowd sounds from scratch (no recordings).

Run:  python3 tools/make_crowd_sounds.py
Writes 16-bit mono WAV files into audio/:

  crowd_applause_polite.wav  a few dozen people clapping politely
  crowd_applause_big.wav     a big gallery clapping hard, with some whistles
  crowd_roar.wav             cheering: many voices shouting "yeah!", whoops
  crowd_ooh.wav              a rising "oooh" as a putt or a shot nears the hole
  crowd_groan.wav            a falling "aww" of disappointment
  crowd_murmur.wav           a low loop of people chatting quietly (seamless)

How a crowd voice is made: a voice is a buzz from the vocal folds (a train
of pulses at the speaking pitch, 90-260 Hz) shaped by the mouth. The mouth
acts like a few resonant filters (formants); their frequencies decide which
vowel you hear ("oo" is low, "ah" is open). Many such voices with slightly
different pitch, timing and vowels, added up, sound like a crowd. Claps are
very short filtered noise bursts, like tools/make_sounds.py.
"""
import os
import numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "audio")
rng = np.random.default_rng(2027)

# Formant frequencies and bandwidths (Hz) of a few vowels (adult average).
VOWELS = {
    "oo": [(320, 80), (800, 100), (2300, 140)],
    "oh": [(450, 80), (850, 100), (2500, 140)],
    "ah": [(750, 90), (1200, 110), (2600, 150)],
    "eh": [(550, 80), (1800, 110), (2600, 150)],
    "ae": [(700, 90), (1650, 110), (2600, 150)],
}


def t_axis(sec):
    return np.arange(int(sec * SR)) / SR


def noise(n):
    return rng.standard_normal(n)


def bandpass(x, lo, hi, order=2):
    sos = signal.butter(order, [lo, hi], btype="band", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def lowpass(x, f, order=4):
    sos = signal.butter(order, f, btype="low", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def highpass(x, f, order=2):
    sos = signal.butter(order, f, btype="high", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def save(name, x, peak=0.85):
    x = x - np.mean(x)
    x = x / (np.max(np.abs(x)) + 1e-9) * peak
    n = int(0.03 * SR)
    x[-n:] *= np.linspace(1, 0, n)
    x[:64] *= np.linspace(0, 1, 64)
    os.makedirs(OUT, exist_ok=True)
    wavfile.write(os.path.join(OUT, name + ".wav"), SR, (x * 32767).astype(np.int16))
    print("wrote", name, f"{len(x) / SR:.1f}s")


def formant_filter(x, vowel, shift=1.0):
    out = np.zeros_like(x)
    for f, bw in VOWELS[vowel]:
        f = f * shift
        lo = max(f - bw, 60)
        hi = min(f + bw, SR / 2 - 100)
        out += bandpass(x, lo, hi, 2)
    return out


def glottal(pitch_curve, breath=0.15):
    """Pulse train following a pitch curve (Hz per sample), plus a little
    breath noise. Returned before the mouth filters."""
    ph = np.cumsum(pitch_curve / SR)
    saw = 2.0 * (ph - np.floor(ph)) - 1.0
    # A softened sawtooth has the falling harmonics of a real voice.
    src = lowpass(saw, 3000, 2) + noise(len(ph)) * breath
    return src


def voice(sec, vowel, f0, glide=0.0, jitter=0.02, start=0.0, attack=0.08, release=0.3, length=None):
    """One voice: a vowel at pitch f0 (glide = pitch change over the voice,
    as a fraction), starting at `start` seconds."""
    n = int(sec * SR)
    out = np.zeros(n)
    length = length if length is not None else sec - start
    m = int(min(length, sec - start) * SR)
    if m <= 10:
        return out
    t = np.arange(m) / SR
    vib = 1.0 + jitter * np.sin(2 * np.pi * rng.uniform(4, 6) * t + rng.uniform(0, 6))
    pitch = f0 * (1.0 + glide * (t / max(length, 1e-3))) * vib
    v = formant_filter(glottal(pitch), vowel, rng.uniform(0.9, 1.12) * (1.15 if f0 > 170 else 1.0))
    env = np.clip(t / attack, 0, 1) * np.clip((length - t) / release, 0, 1)
    i0 = int(start * SR)
    out[i0:i0 + m] = v * env
    return out


def crowd_voices(sec, count, vowel_choices, f0_lo, f0_hi, glide, start_spread, length_lo, length_hi, shape=None):
    out = np.zeros(int(sec * SR))
    for _ in range(count):
        f0 = rng.uniform(f0_lo, f0_hi) if rng.random() < 0.6 else rng.uniform(f0_lo * 1.6, f0_hi * 1.5)
        st = rng.uniform(*start_spread)
        ln = rng.uniform(length_lo, length_hi)
        v = vowel_choices[rng.integers(len(vowel_choices))]
        out += voice(sec, v, f0, glide * rng.uniform(0.7, 1.3), 0.025, st, 0.06 + rng.uniform(0, 0.15), 0.2 + rng.uniform(0, 0.4), ln) * rng.uniform(0.5, 1.0)
    if shape is not None:
        out *= shape
    return out


def claps(sec, people, rate_lo, rate_hi, shape, loud=1.0):
    """Many people clapping, each at their own rhythm. shape(t) is the
    overall swell (0..1) over time."""
    n = int(sec * SR)
    out = np.zeros(n)
    t = t_axis(sec)
    sh = shape(t)
    d = int(0.018 * SR)
    burst_env = np.exp(-np.arange(d) / SR / 0.0035)
    for _ in range(people):
        rate = rng.uniform(rate_lo, rate_hi)
        f = rng.uniform(800, 2600)
        tt = rng.uniform(0, 0.35)
        vol = rng.uniform(0.4, 1.0) * loud
        sos = signal.butter(2, [f * 0.55, min(f * 2.0, 9000)], btype="band", fs=SR, output="sos")
        while tt < sec - 0.03:
            i0 = int(tt * SR)
            a = sh[i0] * vol
            if a > 0.01:
                c = signal.sosfilt(sos, noise(d + 300))[-d:] * burst_env
                out[i0:i0 + d] += c * a
            tt += 1.0 / rate * rng.uniform(0.88, 1.12)
    # A little room: a short, soft echo tail.
    ir = noise(int(0.25 * SR)) * np.exp(-np.arange(int(0.25 * SR)) / SR / 0.06) * 0.03
    out = out + signal.fftconvolve(out, ir)[:n]
    return lowpass(out, 8000)


def whistle(sec, start, f=2200):
    """A two-note finger whistle."""
    n = int(sec * SR)
    out = np.zeros(n)
    ln = 0.9
    m = int(ln * SR)
    t = np.arange(m) / SR
    pitch = np.where(t < 0.35, f, f * 1.25) * (1 + 0.01 * np.sin(2 * np.pi * 6 * t))
    pitch = lowpass(pitch, 30, 1)
    ph = np.cumsum(pitch / SR)
    w = np.sin(2 * np.pi * ph) + bandpass(noise(m), f * 0.9, f * 1.4) * 0.3
    env = np.clip(t / 0.04, 0, 1) * np.clip((ln - t) / 0.15, 0, 1) * np.where((t > 0.33) & (t < 0.4), 0.2, 1.0)
    i0 = int(start * SR)
    out[i0:i0 + m] = (w * env)[: n - i0]
    return out


def murmur_bed(sec, people):
    """Quiet chatter: short spoken syllables at random, lowpassed (distance)."""
    out = np.zeros(int(sec * SR))
    for _ in range(people):
        pos = rng.uniform(0, 1.5)
        f0 = rng.uniform(95, 140) if rng.random() < 0.55 else rng.uniform(170, 240)
        while pos < sec - 0.5:
            # A short phrase of 2-6 syllables.
            for _ in range(rng.integers(2, 7)):
                ln = rng.uniform(0.09, 0.22)
                if pos + ln > sec - 0.05:
                    break
                v = list(VOWELS)[rng.integers(len(VOWELS))]
                out += voice(sec, v, f0 * rng.uniform(0.9, 1.15), rng.uniform(-0.15, 0.1), 0.02, pos, 0.02, 0.05, ln) * rng.uniform(0.3, 1.0)
                pos += ln + rng.uniform(0.02, 0.08)
            pos += rng.uniform(0.8, 4.0)
    out = lowpass(out, 2200, 2)
    return out


def main():
    # Polite applause: ~35 people, swells quickly and fades.
    sec = 3.2
    out = claps(sec, 35, 4.0, 6.0, lambda t: np.clip(t / 0.3, 0, 1) * np.exp(-np.clip(t - 0.7, 0, None) / 0.8))
    save("crowd_applause_polite", out)

    # Big applause: ~110 people clapping hard, a few voices and whistles.
    sec = 5.5
    sh = lambda t: np.clip(t / 0.4, 0, 1) * np.exp(-np.clip(t - 1.8, 0, None) / 1.3)
    out = claps(sec, 110, 4.5, 7.0, sh)
    out += crowd_voices(sec, 14, ["ah", "eh", "ae"], 110, 200, -0.1, (0.1, 1.2), 0.3, 0.8, sh(t_axis(sec))) * 0.25
    out += whistle(sec, 0.6) * 0.06 + whistle(sec, 1.5, 2600) * 0.04
    save("crowd_applause_big", out)

    # Roar: shouting voices ("yeah!", "go!"), rising fast, with claps under it.
    sec = 5.0
    sh = lambda t: np.clip(t / 0.25, 0, 1) * np.exp(-np.clip(t - 2.2, 0, None) / 1.1)
    t = t_axis(sec)
    shouts = crowd_voices(sec, 110, ["ae", "eh", "ah", "oh"], 140, 260, -0.12, (0.0, 1.4), 0.6, 2.2, sh(t))
    shouts += crowd_voices(sec, 45, ["oo", "oh"], 160, 300, 0.35, (0.0, 1.6), 0.4, 1.0, sh(t)) * 0.6  # whoops
    body = lowpass(noise(len(t)), 700, 2) * sh(t) * 2.0  # the rumble of many people
    out = shouts + body + claps(sec, 70, 5.0, 7.5, lambda tt: sh(tt) * np.clip((tt - 0.5) / 0.6, 0, 1)) * 0.8
    out += whistle(sec, 0.8) * 0.05 + whistle(sec, 1.9, 2500) * 0.04
    save("crowd_roar", out)

    # Ooh: everyone holds a rising "oo" as the ball runs at the hole.
    sec = 2.6
    t = t_axis(sec)
    sh = np.clip(t / 0.9, 0, 1) ** 1.5 * np.clip((sec - t) / 0.5, 0, 1)
    out = crowd_voices(sec, 70, ["oo", "oo", "oh"], 105, 190, 0.35, (0.0, 0.35), 1.9, 2.4, sh)
    out += lowpass(noise(len(t)), 500, 2) * sh * 0.8
    save("crowd_ooh", out)

    # Groan: a falling "aww" that dies away.
    sec = 2.4
    t = t_axis(sec)
    sh = np.clip(t / 0.15, 0, 1) * np.exp(-np.clip(t - 0.5, 0, None) / 0.6)
    out = crowd_voices(sec, 70, ["ah", "ah", "oh"], 100, 180, -0.35, (0.0, 0.25), 0.9, 1.6, sh)
    out += lowpass(noise(len(t)), 450, 2) * sh * 0.7
    save("crowd_groan", out)

    # Murmur loop: quiet chatter, made seamless by crossfading the end in.
    sec = 14.0
    x = murmur_bed(sec + 2.0, 26) + lowpass(noise(int((sec + 2.0) * SR)), 400, 2) * 0.04
    n = int(2.0 * SR)
    head = x[:n].copy()
    body = x[n:].copy()
    w = np.linspace(0, 1, n)
    body[-n:] = body[-n:] * (1 - w) + head * w
    body = np.roll(body, -n // 2)
    # Write without a fade, so the loop is clean.
    body = body - np.mean(body)
    body = body / (np.max(np.abs(body)) + 1e-9) * 0.7
    wavfile.write(os.path.join(OUT, "crowd_murmur.wav"), SR, (body * 32767).astype(np.int16))
    print("wrote crowd_murmur", f"{len(body) / SR:.1f}s")


if __name__ == "__main__":
    main()
