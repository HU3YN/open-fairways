#!/usr/bin/env python3
"""Make the ambient bird calls from scratch (no recordings).

Run:  python3 tools/make_bird_sounds.py
Writes 16-bit mono WAV files named audio/bird_*.wav.

How a bird call is built here:
  * Songbirds sing almost pure tones that slide quickly in pitch, so each
    note is a sine wave whose frequency follows a curve (a "sweep"). We
    get the wave by adding up the frequency over time (the phase), which
    keeps the sweep smooth with no clicks.
  * Bigger birds (gulls, hawks) have harsher voices: many harmonics plus
    some breathy noise, shaped by a band-pass filter like a throat would.
  * Every note gets a soft fade in and out (an "envelope") so nothing
    clicks, and a little vibrato (a slow wobble in pitch) so it sounds alive.
  * Finally a short, quiet echo tail and a gentle low-pass make the bird
    sound a little way off in the trees instead of right in your ear.
"""
import os
import numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "audio")
PEAK = 10 ** (-6 / 20)  # -6 dBFS, about 0.5 of full scale.
rng = np.random.default_rng(7)


def t_axis(sec):
    return np.arange(int(sec * SR)) / SR


def bandpass(x, lo, hi, order=2):
    sos = signal.butter(order, [lo, hi], btype="band", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def lowpass(x, f, order=2):
    sos = signal.butter(order, f, btype="low", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def highpass(x, f, order=2):
    sos = signal.butter(order, f, btype="high", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def smooth_env(n, attack, release):
    """Raised-cosine fade in and fade out (in seconds). No sharp corners, no clicks."""
    e = np.ones(n)
    a = min(int(attack * SR), n // 2)
    r = min(int(release * SR), n // 2)
    if a:
        e[:a] = 0.5 - 0.5 * np.cos(np.linspace(0, np.pi, a))
    if r:
        e[-r:] = 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, r))
    return e


def sweep_phase(freq):
    """Turn a frequency curve (Hz per sample) into a phase so the tone glides smoothly."""
    return 2 * np.pi * np.cumsum(freq) / SR


def vibrato(n, rate, depth):
    """A slow wobble around 1.0, e.g. depth 0.01 = +-1 % pitch."""
    t = np.arange(n) / SR
    return 1 + depth * np.sin(2 * np.pi * rate * t + rng.uniform(0, 6.28))


def whistle(sec, f_curve, attack=0.01, release=0.02, vib_rate=0.0, vib_depth=0.0, harm=0.06):
    """One songbird note: a near-pure tone following f_curve(u), where u goes 0..1."""
    n = int(sec * SR)
    u = np.linspace(0, 1, n)
    f = f_curve(u)
    if vib_depth:
        f = f * vibrato(n, vib_rate, vib_depth)
    ph = sweep_phase(f)
    # A tiny 2nd harmonic adds a bit of "reed" to an otherwise flat sine.
    x = np.sin(ph) + harm * np.sin(2 * ph)
    return x * smooth_env(n, attack, release)


def place(out, x, at, gain=1.0):
    """Mix sound x into out starting at time `at` (seconds)."""
    i0 = int(at * SR)
    end = min(len(out), i0 + len(x))
    out[i0:end] += x[: end - i0] * gain


def distance(x, tail=0.35, wet=0.12, cutoff=7000):
    """Make a call sound a little way off: soften the top end and add a short echo tail."""
    n_tail = int(tail * SR)
    ir_t = np.arange(n_tail) / SR
    ir = rng.standard_normal(n_tail) * np.exp(-ir_t / (tail / 4))
    ir = lowpass(ir, 5000)
    ir /= np.sqrt(np.sum(ir ** 2)) + 1e-9
    padded = np.concatenate([x, np.zeros(n_tail)])
    verb = signal.fftconvolve(padded, ir)[: len(padded)]
    return lowpass(padded + verb * wet, cutoff)


def save(name, x):
    """Normalize to -6 dBFS, fade the very ends, and write a 16-bit WAV."""
    x = highpass(x, 300)  # Remove any rumble; birds have none.
    x = x * smooth_env(len(x), 0.004, 0.03)
    x = x / (np.max(np.abs(x)) + 1e-9) * PEAK
    os.makedirs(OUT, exist_ok=True)
    wavfile.write(os.path.join(OUT, name + ".wav"), SR, (x * 32767).astype(np.int16))
    print("  %-18s %.2f s" % (name, len(x) / SR))


# ---------------------------------------------------------------- songbirds

def robin_carol():
    """Robin-like carol: a few rich, rising-and-falling slurred phrases (~1.9 s)."""
    out = np.zeros(int(1.6 * SR))
    at = 0.02
    for i in range(5):
        base = rng.uniform(2300, 3000)
        top = base * rng.uniform(1.25, 1.45)
        d = rng.uniform(0.16, 0.24)
        # Up then down: a sine bump on the frequency curve.
        curve = lambda u, b=base, tp=top: b + (tp - b) * np.sin(np.pi * u) ** 1.5
        place(out, whistle(d, curve, 0.015, 0.04, 22, 0.012), at, rng.uniform(0.7, 1.0))
        at += d + rng.uniform(0.06, 0.12)
    return distance(out)


def warbler_trill():
    """Fast trill of quick down-sweeps that speeds up and drops a little (~1.5 s)."""
    out = np.zeros(int(1.15 * SR))
    at = 0.0
    gap = 0.085
    hi, lo = 5600.0, 3600.0
    for i in range(14):
        d = 0.045
        curve = lambda u, h=hi, l=lo: h - (h - l) * u ** 0.7
        # The trill swells then fades, like a real bird running out of breath.
        g = np.sin(np.pi * (i + 0.5) / 14) ** 0.6
        place(out, whistle(d, curve, 0.006, 0.015, harm=0.03), at, g)
        at += gap
        gap *= 0.97
        hi *= 0.985
        lo *= 0.99
    return distance(out)


def chickadee_whistle():
    """Two clear whistled notes, high then lower ("fee-bee"), with a tiny waver (~1.2 s)."""
    out = np.zeros(int(0.85 * SR))
    place(out, whistle(0.32, lambda u: 3950 - 60 * u, 0.04, 0.06, 6, 0.004, 0.02), 0.02)
    # Second note has a little break in the middle, as the real call does.
    n2 = whistle(0.4, lambda u: 3350 - 80 * u, 0.03, 0.08, 7, 0.004, 0.02)
    n2 *= 1 - 0.55 * np.exp(-((np.linspace(0, 1, len(n2)) - 0.35) ** 2) / 0.002)
    place(out, n2, 0.42, 0.85)
    return distance(out)


def finch_chirps():
    """Bright little chirps: quick up-sweeps, unevenly spaced (~0.9 s)."""
    out = np.zeros(int(0.6 * SR))
    at = 0.01
    for i in range(5):
        lo = rng.uniform(3000, 3800)
        hi = lo * rng.uniform(1.4, 1.65)
        d = rng.uniform(0.04, 0.07)
        place(out, whistle(d, lambda u, l=lo, h=hi: l + (h - l) * u ** 1.3, 0.005, 0.02, harm=0.08), at,
              rng.uniform(0.6, 1.0))
        at += d + rng.uniform(0.04, 0.09)
    return distance(out)


# ---------------------------------------------------------------- big birds

def harsh_voice(sec, f_curve, n_harm=10, tilt=1.2, noise_amt=0.15, formant=(900, 3500), jitter=0.01):
    """A raspy call: a fundamental plus many harmonics (like a buzzy reed) and breath noise.

    tilt makes higher harmonics quieter (1/k^tilt). The band-pass "formant" acts like the
    throat, keeping the part of the spectrum that gives the call its colour.
    """
    n = int(sec * SR)
    u = np.linspace(0, 1, n)
    # Jitter: a little random wobble in pitch, which makes the voice sound rough, not electronic.
    wob = 1 + jitter * lowpass(rng.standard_normal(n), 40, 1) * 6
    f = f_curve(u) * wob
    ph = sweep_phase(f)
    x = np.zeros(n)
    for k in range(1, n_harm + 1):
        x += np.sin(k * ph) / k ** tilt
    breath = bandpass(rng.standard_normal(n), formant[0], formant[1]) * noise_amt
    return bandpass(x, formant[0] * 0.6, formant[1] * 1.3) + breath


def gull_kee_ow():
    """Gull "kee-ow": a short rise to a squealing peak, then a long falling cry (~1.4 s)."""
    out = np.zeros(int(0.95 * SR))

    def curve(u):
        # Quick climb for the "kee", then glide down for the "ow".
        return np.where(u < 0.18, 760 + 340 * (u / 0.18), 1100 - 480 * np.clip((u - 0.18) / 0.82, 0, 1) ** 0.8)

    note = harsh_voice(0.75, curve, n_harm=9, tilt=1.1, noise_amt=0.12, formant=(1000, 4200))
    n = len(note)
    note *= smooth_env(n, 0.03, 0.22) * (1 - 0.25 * np.linspace(0, 1, n))
    place(out, note, 0.02)
    return distance(out, tail=0.5, wet=0.18, cutoff=6000)


def gull_laugh():
    """Gull laughing call: four short "ha" notes, each a bit lower and softer (~1.6 s)."""
    out = np.zeros(int(1.15 * SR))
    at = 0.02
    f0 = 980.0
    for i in range(4):
        d = rng.uniform(0.17, 0.22)
        top = f0
        note = harsh_voice(d, lambda u, t=top: t * (1.08 - 0.22 * u), n_harm=8, tilt=1.0, noise_amt=0.18,
                           formant=(900, 3800))
        note *= smooth_env(len(note), 0.02, 0.08)
        place(out, note, at, 1.0 - 0.15 * i)
        at += d + rng.uniform(0.07, 0.11)
        f0 *= 0.95
    return distance(out, tail=0.5, wet=0.18, cutoff=6000)


def hawk_screech():
    """Distant hawk "kee-eeeer": a thin, hoarse whistle sliding down, with a raspy edge (~2.4 s)."""
    out = np.zeros(int(1.7 * SR))
    d = 1.4
    n = int(d * SR)

    def curve(u):
        return 2900 * (1 + 0.05 * np.sin(np.pi * np.clip(u / 0.15, 0, 1))) - 900 * u ** 1.4

    # Thin: only a few harmonics, mostly the fundamental.
    tone_part = harsh_voice(d, curve, n_harm=3, tilt=1.8, noise_amt=0.0, formant=(1500, 7000), jitter=0.006)
    # Rasp: noise that follows the call's pitch region, flickering quickly (amplitude modulated).
    rasp = bandpass(rng.standard_normal(n), 1800, 4200) * (0.5 + 0.5 * np.sin(2 * np.pi * 70 * t_axis(d)))
    note = tone_part + rasp * 0.35
    env_shape = smooth_env(n, 0.08, 0.6) * (1 - 0.4 * np.linspace(0, 1, n))
    place(out, note * env_shape, 0.02)
    # Far away: lots of echo, top end rolled off.
    return distance(out, tail=0.75, wet=0.35, cutoff=5000)


def desert_whistle():
    """Small desert bird: three thin, falling whistles with a soft trill (~1.5 s)."""
    out = np.zeros(int(1.0 * SR))
    at = 0.02
    hi = 4300.0
    for i in range(3):
        d = 0.18 + 0.05 * i
        n = whistle(d, lambda u, h=hi: h - 1100 * u, 0.02, 0.06, 28, 0.02, 0.03)
        place(out, n, at, 1.0 - 0.15 * i)
        at += d + 0.1
        hi *= 0.93
    return distance(out, tail=0.5, wet=0.2)


def dove_coo():
    """Mourning-dove-like "coo-OOO, oo, oo, oo": low, soft, hollow hoots (~2.4 s)."""
    out = np.zeros(int(2.02 * SR))
    # (start, length, start Hz, peak Hz, end Hz, loudness)
    notes = [
        (0.02, 0.32, 520, 560, 540, 0.75),
        (0.38, 0.48, 540, 640, 520, 1.0),   # The rising, loudest note.
        (1.02, 0.28, 500, 510, 480, 0.8),
        (1.40, 0.28, 495, 505, 475, 0.7),
        (1.76, 0.26, 490, 500, 470, 0.55),
    ]
    for at, d, f_a, f_b, f_c, g in notes:
        curve = lambda u, a=f_a, b=f_b, c=f_c: np.where(u < 0.4, a + (b - a) * (u / 0.4),
                                                       b + (c - b) * ((u - 0.4) / 0.6))
        n = int(d * SR)
        # Hollow and breathy: sine + a touch of 2nd/3rd harmonic + airy noise.
        ph = sweep_phase(curve(np.linspace(0, 1, n)) * vibrato(n, 5, 0.006))
        x = np.sin(ph) + 0.12 * np.sin(2 * ph) + 0.04 * np.sin(3 * ph)
        x += bandpass(rng.standard_normal(n), 400, 1500) * 0.05
        place(out, x * smooth_env(n, 0.07, 0.12), at, g)
    return distance(out, tail=0.45, wet=0.15, cutoff=3000)


def main():
    print("bird calls:")
    save("bird_robin", robin_carol())
    save("bird_trill", warbler_trill())
    save("bird_whistle", chickadee_whistle())
    save("bird_chirps", finch_chirps())
    save("bird_gull", gull_kee_ow())
    save("bird_gull_laugh", gull_laugh())
    save("bird_hawk", hawk_screech())
    save("bird_desert", desert_whistle())
    save("bird_dove", dove_coo())
    print("written to", os.path.abspath(OUT))


if __name__ == "__main__":
    main()
