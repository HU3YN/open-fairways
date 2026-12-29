#!/usr/bin/env python3
"""Round 96: the course's sense of place, made from scratch (no recordings).

Run:  python3 tools/make_ambience_sounds.py
Writes 16-bit mono WAV files at 22050 Hz into audio/ (everything here is
original synthesis; nothing is sampled). 22 kHz is plenty for far-off
background and keeps the files half the size of the 44 kHz effects.

Beds and layers (seamless loops, scripts/sfx.gd plays them with Sfx.looped()):
  amb_ridge.wav      the mountain course's bed: an open breeze sighing
                     through pines in long swells, a cold stream far below
  life_chorus.wav    a dawn chorus far off: many birds singing over each
                     other in the trees (morning)
  life_meadow.wav    midday in the long grass: grasshoppers ticking, a soft
                     far cicada swell (midday)
  life_crickets.wav  evening field crickets and a far tree cricket trill
                     (golden hour)
  life_creek.wav     a creek babbling over stones, close by (creek holes)

Far one-shots (heard now and then, from a direction, scripts/sfx.gd):
  far_cheer.wav      a roar and applause from a gallery on another hole
  far_plane.wav      a jet passing high overhead, the ground echo phasing it
  far_bell.wav       a bell buoy rocking out at sea, clanging twice
  far_woodpecker.wav a woodpecker drumming on a dead branch in the woods
  far_raven.wav      a raven croaking twice across the valley
  far_quail.wav      a desert quail's three-note call off the rocks

The far sounds are low-passed (air soaks up the highs over distance) and
given an echo and a short room tail, which is what puts them "over there".
"""
import os
import numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 22050
OUT = os.path.join(os.path.dirname(__file__), "..", "audio")
rng = np.random.default_rng(9601)


def t_axis(sec):
    return np.arange(int(sec * SR)) / SR


def noise(n):
    return rng.standard_normal(n)


def bandpass(x, lo, hi, order=2):
    sos = signal.butter(order, [lo, min(hi, SR * 0.48)], btype="band", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def lowpass(x, f, order=2):
    sos = signal.butter(order, min(f, SR * 0.48), btype="low", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def highpass(x, f, order=2):
    sos = signal.butter(order, f, btype="high", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def smooth_noise(sec, rate):
    """A slowly wandering value 0..1, changing about `rate` times a second."""
    n = int(sec * SR)
    k = max(int(sec * rate) + 3, 4)
    pts = rng.uniform(0, 1, k)
    x = np.linspace(0, k - 1, n)
    i = np.floor(x).astype(int)
    f = x - i
    f = f * f * (3 - 2 * f)
    i1 = np.minimum(i + 1, k - 1)
    return pts[i] * (1 - f) + pts[i1] * f


def echo(x, delay, gain, taps=3):
    out = x.copy()
    d = int(delay * SR)
    for k in range(1, taps + 1):
        if d * k >= len(x):
            break
        out[d * k:] += x[:-d * k] * gain ** k
    return out


def room(x, tail, mix, bright=3000):
    """A short diffuse tail (decaying noise as the impulse response)."""
    n = int(tail * SR)
    ir = noise(n) * np.exp(-np.arange(n) / SR / (tail / 5.0))
    ir = lowpass(ir, bright)
    ir /= np.sqrt(np.sum(ir ** 2)) + 1e-9
    wet = signal.fftconvolve(x, ir)[:len(x)]
    return x * (1 - mix) + wet * mix


def loop(sec, make, xfade=2.0):
    """A seamless loop: make a little extra, then crossfade the end into the start.
    Equal-power curves, since the two ends are unrelated noise."""
    x = make(sec + xfade)
    n = int(xfade * SR)
    head = x[:n].copy()
    body = x[n:].copy()
    w = np.linspace(0, 1, n)
    body[-n:] = body[-n:] * np.cos(w * np.pi / 2) + head * np.sin(w * np.pi / 2)
    return body


def place(out, x, at):
    i0 = int(at * SR)
    if i0 < 0:
        # Started before the loop: keep only the part inside it, so the
        # loop's head is as busy as the rest (no thin patch at the seam).
        x = x[-i0:]
        i0 = 0
    if i0 >= len(out) or len(x) == 0:
        return
    d = min(len(x), len(out) - i0)
    out[i0:i0 + d] += x[:d]


def save(name, x, peak=0.8, fade=True):
    x = x - np.mean(x)
    x = x / (np.max(np.abs(x)) + 1e-9) * peak
    if fade:
        n = int(0.05 * SR)
        x[-n:] *= np.linspace(1, 0, n)
        x[:64] *= np.linspace(0, 1, 64)
    os.makedirs(OUT, exist_ok=True)
    wavfile.write(os.path.join(OUT, name + ".wav"), SR, (x * 32767).astype(np.int16))
    print("wrote", name, f"{len(x) / SR:.1f}s")


# ---------------------------------------------------------------------------
# Birdsong building blocks (for the dawn chorus)
# ---------------------------------------------------------------------------

def fm_note(dur, f0, f1, harm=0.15, shape=1.0):
    """One note gliding from f0 to f1 Hz, with a little second harmonic."""
    tt = np.arange(int(dur * SR)) / SR
    k = tt / max(dur, 1e-6)
    f = f0 + (f1 - f0) * k ** shape
    ph = 2 * np.pi * np.cumsum(f) / SR
    env = np.sin(np.pi * k) ** 1.5
    return (np.sin(ph) + harm * np.sin(2 * ph)) * env


def song_warbler():
    """A quick jumble of short sweeps, high up."""
    out = []
    for _ in range(rng.integers(6, 14)):
        f = rng.uniform(3200, 6500)
        out.append(fm_note(rng.uniform(0.03, 0.07), f, f * rng.uniform(0.7, 1.3), 0.05))
        out.append(np.zeros(int(rng.uniform(0.01, 0.03) * SR)))
    return np.concatenate(out)


def song_thrush():
    """A fluty phrase: a few clear notes, then a ring of repeats."""
    out = []
    base = rng.uniform(1700, 2800)
    for _ in range(rng.integers(2, 5)):
        f = base * rng.choice([1.0, 1.12, 1.26, 1.5, 0.84])
        out.append(fm_note(rng.uniform(0.09, 0.2), f, f * rng.uniform(0.92, 1.08), 0.3))
        out.append(np.zeros(int(rng.uniform(0.03, 0.08) * SR)))
    f = base * rng.uniform(1.3, 1.8)
    for _ in range(rng.integers(2, 4)):
        out.append(fm_note(0.06, f, f * 0.85, 0.2))
        out.append(np.zeros(int(0.04 * SR)))
    return np.concatenate(out)


def song_trill():
    """A rattling trill: a tone chopped into fast pulses."""
    dur = rng.uniform(0.7, 1.6)
    tt = np.arange(int(dur * SR)) / SR
    f = rng.uniform(3800, 6000) * (1 - 0.08 * tt / dur)
    rate = rng.uniform(16, 28)
    pulses = np.clip(np.sin(2 * np.pi * rate * tt), 0, 1) ** 2
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * pulses * np.sin(np.pi * tt / dur) ** 0.5


def song_whistle():
    """Two or three slurred whistles, "tee-tew"."""
    out = []
    f = rng.uniform(2600, 4200)
    for _ in range(rng.integers(2, 4)):
        out.append(fm_note(rng.uniform(0.15, 0.3), f, f * rng.uniform(0.7, 0.85), 0.05, 0.7))
        out.append(np.zeros(int(rng.uniform(0.06, 0.14) * SR)))
    return np.concatenate(out)


def song_chip():
    """A single sharp chip, repeated a few times."""
    out = []
    f = rng.uniform(4500, 7500)
    for _ in range(rng.integers(2, 6)):
        out.append(fm_note(0.018, f, f * 0.7, 0.0))
        out.append(np.zeros(int(rng.uniform(0.12, 0.3) * SR)))
    return np.concatenate(out)


def chorus(sec):
    """Many birds, near and far, singing over each other at first light."""
    n = int(sec * SR)
    out = np.zeros(n)
    singers = [song_warbler, song_thrush, song_thrush, song_trill, song_whistle, song_chip]
    # Each bird sits at its own distance: far ones are quieter and duller.
    for _ in range(14):
        sing = singers[rng.integers(len(singers))]
        dist = rng.uniform(0.0, 1.0)
        gain = 0.9 - 0.75 * dist
        cut = 7500 - 5000 * dist
        pos = rng.uniform(-4, 0)
        gap = rng.uniform(1.5, 5.0)
        while pos < sec:
            s = sing()
            s = lowpass(s, cut) * gain * rng.uniform(0.7, 1.0)
            place(out, s, pos)
            pos += len(s) / SR + gap * rng.uniform(0.6, 1.4)
    out = room(out, 0.9, 0.45, 4000)
    # A low hush of air under it, so it never drops to a dead silence.
    out += lowpass(noise(n), 500) * 0.02
    return highpass(out, 900)


# ---------------------------------------------------------------------------
# Insects
# ---------------------------------------------------------------------------

def meadow(sec):
    """Midday: grasshoppers ticking in the long grass, a far cicada swell."""
    t = t_axis(sec)
    n = len(t)
    out = np.zeros(n)
    # Grasshoppers: bursts of fast scraping ticks, each insect its own
    # pitch and distance; the far ones overlap into a steady fizz.
    for _ in range(12):
        lo = rng.uniform(5000, 6800)
        dist = rng.uniform(0, 1)
        gain = 1.0 - 0.8 * dist
        rate = rng.uniform(35, 65)
        pos = rng.uniform(-2.5, 0)
        while pos < sec:
            dur = rng.uniform(0.6, 2.4)
            m = int(dur * SR)
            tt = np.arange(m) / SR
            ticks = np.clip(np.sin(2 * np.pi * rate * tt), 0, 1) ** 4
            burst = bandpass(noise(m) * ticks, lo, lo * 1.35) * np.sin(np.pi * tt / dur) ** 0.4
            place(out, lowpass(burst, 8500 - 3500 * dist) * gain, pos)
            pos += dur + rng.uniform(0.6, 3.0)
    # Far cicadas in long swells, much softer and lower than the canyon's.
    swell = np.clip(np.sin(2 * np.pi * t / 9.0 + 1.0), 0, 1) ** 2 * 0.7 + 0.15
    cic = bandpass(noise(n), 3300, 4600) * (0.7 + 0.3 * np.sin(2 * np.pi * 140 * t)) * swell
    out = out * 0.35 + lowpass(cic, 5000) * 0.3
    out += lowpass(noise(n), 400) * 0.03
    return out


def crickets(sec):
    """Golden hour: field crickets chirping steadily, a far tree cricket trill."""
    t = t_axis(sec)
    n = len(t)
    out = np.zeros(n)
    for _ in range(6):
        f = rng.uniform(4200, 5000)
        dist = rng.uniform(0, 1)
        gain = 1.0 - 0.7 * dist
        period = rng.uniform(0.45, 0.8)
        pulses = rng.integers(3, 6)
        pos = rng.uniform(0, period)
        while pos < sec:
            for k in range(pulses):
                m = int(0.016 * SR)
                tt = np.arange(m) / SR
                p = np.sin(2 * np.pi * f * tt) * np.sin(np.pi * tt / 0.016)
                place(out, p * gain, pos + k * 0.032)
            pos += period * rng.uniform(0.95, 1.05)
            if rng.uniform() < 0.04:
                pos += rng.uniform(0.8, 2.5)   # a pause now and then
    # Tree cricket: a soft continuous pulsing trill, far off in the trees.
    tc = np.sin(2 * np.pi * 2750 * t) * np.clip(np.sin(2 * np.pi * 48 * t), 0, 1) ** 2
    tc *= 0.25 + 0.2 * smooth_noise(sec, 0.2)
    out = lowpass(out, 6500) * 0.6 + lowpass(tc, 4000) * 0.25
    out = room(out, 0.5, 0.3, 5000)
    out += lowpass(noise(n), 300) * 0.02
    return out


# ---------------------------------------------------------------------------
# Water and wind
# ---------------------------------------------------------------------------

def creek(sec):
    """Water over stones: hundreds of tiny bubbles, each a rising ping."""
    n = int(sec * SR)
    out = np.zeros(n)
    flow = 0.6 + 0.4 * smooth_noise(sec, 0.5)
    count = int(sec * 160)
    starts = rng.uniform(0, sec - 0.05, count)
    for st in starts:
        f0 = np.exp(rng.uniform(np.log(350), np.log(2600)))
        dec = rng.uniform(0.004, 0.02)
        m = int(dec * 5 * SR)
        tt = np.arange(m) / SR
        f = f0 * (1 + rng.uniform(1.0, 6.0) * tt / (dec * 5))
        b = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-tt / dec)
        i0 = int(st * SR)
        a = rng.uniform(0.1, 1.0) ** 2 * flow[min(i0, n - 1)] * (900 / f0) ** 0.3
        place(out, b * a, st)
    rush = bandpass(noise(n), 300, 2500) * 0.35 * flow
    out = lowpass(out * 0.25 + rush * 0.4, 6000)
    return out


def ridge_bed(sec):
    """Open breeze over a ridge: pines sighing in long swells, a stream far below."""
    t = t_axis(sec)
    n = len(t)
    swell = 0.35 + 0.65 * smooth_noise(sec, 0.09) ** 1.5
    # The sough of wind in pine needles: a broad band with a soft high shimmer.
    sough = bandpass(noise(n), 260, 1300) * swell
    needles = bandpass(noise(n), 2200, 6000) * swell ** 2 * 0.12
    low = lowpass(noise(n), 110) * (0.6 + 0.4 * swell)
    # A cold stream in the valley, well below: just its low rush.
    stream = lowpass(bandpass(noise(n), 250, 1800), 1100) * 0.08
    return sough * 0.55 + needles + low * 0.5 + stream


# ---------------------------------------------------------------------------
# Far one-shots
# ---------------------------------------------------------------------------

def far_cheer():
    """A gallery on another hole erupting: a roar, then applause, far off."""
    sec = 5.5
    t = t_axis(sec)
    n = len(t)
    env = np.clip(t / 0.35, 0, 1) * np.exp(-np.maximum(t - 0.9, 0) / 1.1)
    voices = np.zeros(n)
    for _ in range(40):
        f0 = rng.uniform(110, 260)
        pitch = f0 * (1 + 0.12 * np.clip(t / 0.5, 0, 1)) * (1 + 0.02 * np.sin(2 * np.pi * rng.uniform(3, 6) * t))
        ph = np.cumsum(pitch) / SR
        voices += (2 * (ph - np.floor(ph)) - 1) * rng.uniform(0.4, 1.0)
    roar = bandpass(voices, 500, 900) + bandpass(voices, 1000, 1500) * 0.6
    roar = roar / (np.max(np.abs(roar)) + 1e-9) + bandpass(noise(n), 300, 1800) * 0.4
    roar *= env
    claps = np.zeros(n)
    for _ in range(350):
        st = rng.uniform(0.4, 4.8)
        m = int(0.012 * SR)
        tt = np.arange(m) / SR
        c = bandpass(noise(m), 800, 2400) * np.exp(-tt / 0.004)
        place(claps, c * np.exp(-max(st - 1.5, 0) / 1.6), st)
    x = roar + claps * 0.5
    x = lowpass(x, 1500)
    x = echo(x, 0.42, 0.28, 2)
    return room(x, 1.2, 0.4, 1800)


def far_plane():
    """A jet high overhead: a rumble that grows and fades, phased by its echo off the ground."""
    sec = 26.0
    t = t_axis(sec)
    n = len(t)
    env = np.exp(-((t - 11.0) / 6.5) ** 2)
    src = lowpass(noise(n), 1400) + lowpass(noise(n), 160) * 1.5
    # The ground reflection arrives a few milliseconds late; the gap changes
    # as the plane moves, sweeping comb notches through the roar.
    tau = (0.0025 + 0.004 * (0.5 + 0.5 * np.cos(2 * np.pi * t / sec))) * SR
    idx = np.clip(np.arange(n) - tau, 0, n - 1)
    i0 = np.floor(idx).astype(int)
    fr = idx - i0
    delayed = src[i0] * (1 - fr) + src[np.minimum(i0 + 1, n - 1)] * fr
    x = (src + delayed * 0.8) * env
    # Brighter as it comes nearer, duller as it goes.
    bright = lowpass(x, 900)
    dull = lowpass(x, 350)
    k = np.clip((t - 4.0) / 8.0, 0, 1) * np.clip((22.0 - t) / 10.0, 0, 1)
    return dull * (1 - k) + bright * k


def far_bell():
    """A bell buoy out at sea, rocked into two clangs."""
    sec = 9.0
    t = t_axis(sec)
    n = len(t)
    out = np.zeros(n)
    f = 590.0
    partials = [(0.5, 0.5, 2.8), (1.0, 1.0, 2.2), (1.19, 0.55, 1.6), (1.51, 0.35, 1.2),
                (2.0, 0.4, 1.0), (2.52, 0.2, 0.7), (2.67, 0.15, 0.6)]
    for st, a in ((0.05, 1.0), (1.85, 0.7)):
        m = n - int(st * SR)
        tt = np.arange(m) / SR
        s = np.zeros(m)
        for r, g, d in partials:
            s += g * np.sin(2 * np.pi * f * r * tt + rng.uniform(0, 6)) * np.exp(-tt / d)
        s += bandpass(noise(m), 1500, 4000) * np.exp(-tt / 0.01) * 0.6
        place(out, s * a, st)
    out = lowpass(out, 2200)
    out = echo(out, 0.3, 0.2, 2)
    out = room(out, 1.5, 0.35, 2500)
    return out * np.clip((sec - t) / 2.5, 0, 1)   # die away before the end


def far_woodpecker():
    """A woodpecker drumming on dead wood: a fast roll that slows at the end."""
    sec = 2.4
    n = int(sec * SR)
    out = np.zeros(n)
    pos = 0.05
    gap = 0.048
    count = rng.integers(16, 21)
    for k in range(count):
        m = int(0.03 * SR)
        tt = np.arange(m) / SR
        knock = bandpass(noise(m), 700, 2600) * np.exp(-tt / 0.003)
        knock += np.sin(2 * np.pi * 1150 * tt) * np.exp(-tt / 0.008) * 0.8
        knock += np.sin(2 * np.pi * 620 * tt) * np.exp(-tt / 0.01) * 0.5
        a = (0.6 + 0.4 * np.sin(np.pi * k / count)) * rng.uniform(0.85, 1.0)
        place(out, knock * a, pos)
        pos += gap
        gap *= 1.012
    out = lowpass(out, 3500)
    out = echo(out, 0.21, 0.22, 2)
    return room(out, 0.9, 0.4, 3000)


def far_raven():
    """A raven's deep croak, twice, across the valley."""
    sec = 2.6
    n = int(sec * SR)
    out = np.zeros(n)
    for st in (0.05, 0.75):
        dur = rng.uniform(0.3, 0.42)
        m = int(dur * SR)
        tt = np.arange(m) / SR
        f0 = rng.uniform(300, 360) * (1 + 0.15 * np.sin(np.pi * tt / dur))
        jitter = 1 + 0.3 * lowpass(noise(m), 60)   # a rough, uneven voice
        ph = np.cumsum(f0 * jitter) / SR
        src = 2 * (ph - np.floor(ph)) - 1
        v = bandpass(src, 700, 1300) + bandpass(src, 1500, 2300) * 0.6 + bandpass(noise(m), 800, 2000) * 0.15
        v *= np.sin(np.pi * tt / dur) ** 0.6
        place(out, v, st)
    out = lowpass(out, 2600)
    out = echo(out, 0.55, 0.3, 2)
    return room(out, 1.1, 0.35, 2600)


def far_quail():
    """A desert quail's three-note call, echoing off the canyon walls."""
    sec = 2.6
    n = int(sec * SR)
    out = np.zeros(n)
    st = 0.05
    for dur, f0, f1, gap in ((0.07, 1500, 1750, 0.06), (0.16, 2250, 1750, 0.05), (0.12, 1950, 1500, 0.0)):
        place(out, fm_note(dur, f0, f1, 0.35, 0.8), st)
        st += dur + gap
    out = lowpass(out, 3500)
    out = echo(out, 0.38, 0.32, 3)
    return room(out, 0.8, 0.3, 3000)


def main():
    save("amb_ridge", loop(24.0, ridge_bed), 0.5, fade=False)
    save("life_chorus", loop(20.0, chorus), 0.6, fade=False)
    save("life_meadow", loop(18.0, meadow), 0.5, fade=False)
    save("life_crickets", loop(14.0, crickets), 0.5, fade=False)
    save("life_creek", loop(12.0, creek), 0.55, fade=False)
    save("far_cheer", far_cheer(), 0.7)
    save("far_plane", far_plane(), 0.6)
    save("far_bell", far_bell(), 0.6)
    save("far_woodpecker", far_woodpecker(), 0.7)
    save("far_raven", far_raven(), 0.65)
    save("far_quail", far_quail(), 0.65)
    print("sounds written to", os.path.abspath(OUT))


if __name__ == "__main__":
    main()
