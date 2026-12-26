#!/usr/bin/env python3
"""Round 88: the sound of a few birds flying up off the fairway.

Run:  python3 tools/make_flock_sounds.py
Writes audio/bird_flap.wav (16-bit mono), played by scripts/sfx.gd
(life_event "flap") when the birds on the fairway take off.

How it is built (no recordings):
  * One wingbeat is a short puff of air: noise through a band-pass
    filter (low for the downstroke "whup", a thin airy layer on top),
    with a fast attack and a quick decay.
  * Each bird beats its wings in a burst that starts fast as it lifts off
    and slows as it gets going; four or five birds start a moment apart,
    each a little higher or lower in pitch, so it sounds like a flurry.
  * The whole thing fades away as the birds fly off, with a gentle
    low-pass so it sounds a little way off rather than in your ear.
"""
import os
import numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "audio")
PEAK = 10 ** (-6 / 20)  # -6 dBFS
rng = np.random.default_rng(88)


def bandpass(x, lo, hi, order=2):
    sos = signal.butter(order, [lo, hi], btype="band", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def lowpass(x, f, order=2):
    sos = signal.butter(order, f, btype="low", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def beat(size):
    """One wingbeat: about 60 ms of shaped, filtered noise."""
    n = int(0.07 * SR)
    t = np.arange(n) / SR
    env = (1 - np.exp(-t / 0.004)) * np.exp(-t / (0.016 * size))
    low = bandpass(rng.standard_normal(n), 180 / size, 900 / size)
    air = bandpass(rng.standard_normal(n), 1500, 5000) * 0.25
    return (low + air) * env


def bird(sec, size, delay):
    out = np.zeros(int(sec * SR))
    t = delay
    gap = 0.055 * size
    k = 0
    while t < sec - 0.1:
        b = beat(size) * (0.9 + 0.2 * rng.random()) * np.exp(-(t - delay) / 0.9)
        i = int(t * SR)
        j = min(i + len(b), len(out))
        out[i:j] += b[: j - i]
        k += 1
        gap = min(gap * 1.06, 0.11 * size)
        t += gap * (0.92 + 0.16 * rng.random())
    return out


def main():
    sec = 1.9
    x = np.zeros(int(sec * SR))
    for i in range(5):
        x += bird(sec, rng.uniform(0.85, 1.2), i * 0.07 + rng.uniform(0, 0.05)) * rng.uniform(0.6, 1.0)
    x = lowpass(x, 3800)
    fade = np.ones_like(x)
    r = int(0.4 * SR)
    fade[-r:] = 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, r))
    x *= fade
    x = x / np.max(np.abs(x)) * PEAK
    os.makedirs(OUT, exist_ok=True)
    wavfile.write(os.path.join(OUT, "bird_flap.wav"), SR, (x * 32767).astype(np.int16))
    print("wrote audio/bird_flap.wav")


if __name__ == "__main__":
    main()
