#!/usr/bin/env python3
"""Round 98: the light-rain bed, made from scratch (no recordings).

Run:  python3 tools/make_rain_sounds.py
Writes a 16-bit mono WAV into audio/ (original, synthesised here):

  life_rain.wav   light, steady rain on open grass (loop): a soft broad
                  hiss of many far drops, a bed of fine close ticks, and a
                  few heavier drops pattering on leaves and the turf

scripts/sfx.gd plays it as a course-life layer while it rains (on every
graphics level; a sound costs the graphics nothing).
The loop is made seamless by crossfading its end into its start.
"""
import os
import numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "audio")
rng = np.random.default_rng(9802)


def noise(n):
    return rng.standard_normal(n)


def bandpass(x, lo, hi, order=2):
    sos = signal.butter(order, [lo, hi], btype="band", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def lowpass(x, f, order=2):
    sos = signal.butter(order, f, btype="low", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def highpass(x, f, order=2):
    sos = signal.butter(order, f, btype="high", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def smooth_noise(sec, rate):
    """Slowly wandering value 0..1, changing about `rate` times a second."""
    n = int(sec * SR)
    k = max(int(sec * rate) + 3, 4)
    pts = rng.uniform(0, 1, k)
    x = np.linspace(0, k - 1, n)
    i = np.floor(x).astype(int)
    f = x - i
    f = f * f * (3 - 2 * f)
    i1 = np.minimum(i + 1, k - 1)
    return pts[i] * (1 - f) + pts[i1] * f


def loop(sec, make, xfade=2.0):
    """A seamless loop: make a little extra, then crossfade the end into the start."""
    x = make(sec + xfade)
    n = int(xfade * SR)
    head = x[:n].copy()
    body = x[n:].copy()
    w = np.linspace(0, 1, n)
    # Equal-power crossfade: two uncorrelated noises keep their loudness.
    body[-n:] = body[-n:] * np.cos(w * np.pi / 2) + head * np.sin(w * np.pi / 2)
    return body


def save(name, x, peak=0.8):
    x = x - np.mean(x)
    x = x / (np.max(np.abs(x)) + 1e-9) * peak
    os.makedirs(OUT, exist_ok=True)
    wavfile.write(os.path.join(OUT, name + ".wav"), SR, (x * 32767).astype(np.int16))
    print("wrote", name, f"{len(x) / SR:.1f}s")


def drops(n, rate, dur, lo, hi, amp_lo, amp_hi):
    """Random short decaying ticks: `rate` drops a second, each a burst of
    band-passed noise `dur` seconds long (a drop hitting a blade or a leaf)."""
    out = np.zeros(n)
    count = rng.poisson(rate * n / SR)
    d = int(dur * SR)
    tt = np.arange(d) / SR
    env = np.exp(-tt / (dur * 0.22))
    for _ in range(count):
        i0 = int(rng.uniform(0, n - d - 1))
        f0 = rng.uniform(lo, hi)
        burst = bandpass(noise(d), f0, min(f0 * 1.9, SR * 0.45), 2) * env
        out[i0:i0 + d] += burst * rng.uniform(amp_lo, amp_hi)
    return out


def rain(sec):
    n = int(sec * SR)
    # The wash of thousands of far drops: soft broadband hiss, darker than
    # white noise, swelling a little as the shower thickens and eases.
    wash = bandpass(noise(n), 400, 9000, 1)
    wash = lowpass(wash, 6500, 2) * 0.55 + highpass(lowpass(noise(n), 1600, 2), 250, 1) * 0.25
    level = 0.82 + 0.18 * smooth_noise(sec, 0.12)
    wash *= level
    # A fine bed of close ticks on the grass round you.
    ticks = drops(n, 420.0, 0.006, 2500, 7000, 0.15, 0.5)
    # Fewer, heavier drops pattering on leaves and the turf (lower, rounder).
    patter = drops(n, 26.0, 0.018, 700, 2200, 0.4, 1.1)
    patter = lowpass(patter, 4200, 2)
    return wash * 0.9 + ticks * 0.55 * level + patter * 0.35


def main():
    save("life_rain", loop(24.0, rain), 0.55)
    print("sounds written to", os.path.abspath(OUT))


if __name__ == "__main__":
    main()
