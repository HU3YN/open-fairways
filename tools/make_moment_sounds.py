#!/usr/bin/env python3
"""Round 113: sounds for the big moments, made from scratch (no recordings).

Run:  python3 tools/make_moment_sounds.py
Writes 16-bit mono WAV files into audio/. It reuses the voice, clap and
strike building blocks of tools/make_crowd_sounds.py and
tools/make_shot_sounds.py (imported, so their own files are not rewritten)
with its own random seeds, so running it changes nothing they make.

  crowd_ooh_build      a gallery's "ooooOOH" that builds while a putt tracks
                       at the hole (the game fades it in and cuts it off)
  crowd_aww            a lip-out: a sharp "OH!" that falls into "awww"
  crowd_gasp           a quick breathy gasp as a ball heads for trouble
  crowd_roar2          a second cheer, so two birdies never sound the same
  crowd_roar_big       an eagle, an ace or a long putt dropping: two waves of
                       shouting, whoops and whistles over hard applause
  crowd_applause_warm  between polite and big: a par save, a good approach
  far_applause         another group's gallery clapping, far off (free play)
  cup_rattle           the ball hitting the back of the cup, dropping and
                       rattling round the bottom
  strike_pure          a layer for a flushed strike: a crisp, compressed
                       crack laid over the club's own sound

How the crowd is made is explained in tools/make_crowd_sounds.py: each voice
is a buzz at a speaking pitch shaped by a few vowel resonances, and a crowd
is many such voices with their own pitch, timing and vowel. A gasp is the
same mouth shapes with breath and no buzz.
"""
import os
import sys

import numpy as np
from scipy import signal
from scipy.io import wavfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_crowd_sounds as mc  # noqa: E402
import make_shot_sounds as ms   # noqa: E402

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "audio")


def reseed(n):
    mc.rng = np.random.default_rng(n)
    ms.rng = np.random.default_rng(n + 1)


def t_axis(sec):
    return np.arange(int(sec * SR)) / SR


def fit(x, n):
    out = np.zeros(n)
    m = min(n, len(x))
    out[:m] = x[:m]
    return out


def room(x, sec=0.6, tau=0.14, amt=0.05, seed=113):
    """A soft, open-air tail so the crowd sits around the green, not in a box."""
    r = np.random.default_rng(seed)
    n = int(sec * SR)
    ir = r.standard_normal(n) * np.exp(-np.arange(n) / SR / tau) * amt
    ir = mc.lowpass(ir, 3500, 2)
    return x + signal.fftconvolve(x, ir)[: len(x)]


def save(name, x, peak=0.85, fade=0.05):
    x = x - np.mean(x)
    x = x / (np.max(np.abs(x)) + 1e-9) * peak
    n = int(fade * SR)
    x[-n:] *= np.linspace(1, 0, n) ** 2
    x[:64] *= np.linspace(0, 1, 64)
    os.makedirs(OUT, exist_ok=True)
    wavfile.write(os.path.join(OUT, name + ".wav"), SR, (x * 32767).astype(np.int16))
    print("wrote", name, f"{len(x) / SR:.2f}s")


def shouts(sec, count, vowels, f0_lo, f0_hi, glide, spread, ln_lo, ln_hi, shape):
    return mc.crowd_voices(sec, count, vowels, f0_lo, f0_hi, glide, spread, ln_lo, ln_hi, shape)


def breath_voices(sec, count, vowels, start_spread, ln_lo, ln_hi):
    """Unvoiced voices (breath through a vowel shape): a gasp or a hush."""
    out = np.zeros(int(sec * SR))
    for _ in range(count):
        st = mc.rng.uniform(*start_spread)
        ln = mc.rng.uniform(ln_lo, ln_hi)
        m = int(min(ln, sec - st) * SR)
        if m < 200:
            continue
        v = vowels[mc.rng.integers(len(vowels))]
        src = mc.rng.standard_normal(m)
        x = mc.formant_filter(src, v, mc.rng.uniform(0.9, 1.2))
        t = np.arange(m) / SR
        env = np.clip(t / 0.05, 0, 1) * np.exp(-np.clip(t - 0.12, 0, None) / 0.12)
        i0 = int(st * SR)
        out[i0:i0 + m] += x * env * mc.rng.uniform(0.5, 1.0)
    return out


def crowd_ooh_build():
    # People join in as the ball keeps its line: most of the voices start in
    # the first two seconds, all of them glide up, and the whole thing
    # swells to a peak at the end (the game cuts it at the moment of truth).
    sec = 5.5
    t = t_axis(sec)
    sh = (np.clip(t / 4.8, 0, 1) ** 1.7) * 0.95 + 0.05
    sh *= np.clip((sec - t) / 0.35, 0, 1)
    out = shouts(sec, 60, ["oo", "oo", "oh"], 100, 185, 0.45, (0.0, 2.2), 3.0, 5.4, sh)
    out += shouts(sec, 30, ["oo", "oh"], 150, 240, 0.6, (1.2, 3.2), 2.0, 4.2, sh) * 0.6
    out += mc.lowpass(mc.noise(len(t)), 420, 2) * sh * 0.7
    return room(out)


def crowd_aww():
    sec = 3.2
    t = t_axis(sec)
    # The sharp "OH!" as it catches the lip...
    sh1 = np.clip(t / 0.06, 0, 1) * np.exp(-np.clip(t - 0.18, 0, None) / 0.16)
    oh = shouts(sec, 55, ["oh", "ah"], 120, 230, 0.15, (0.0, 0.12), 0.35, 0.6, sh1)
    # ...then everyone's falling "awww".
    sh2 = np.clip((t - 0.25) / 0.25, 0, 1) * np.exp(-np.clip(t - 1.0, 0, None) / 0.7)
    aw = shouts(sec, 70, ["ah", "ah", "oh", "ae"], 105, 200, -0.45, (0.2, 0.5), 1.2, 2.2, sh2)
    rum = mc.lowpass(mc.noise(len(t)), 450, 2) * np.maximum(sh1, sh2) * 0.7
    # A few claps of sympathy at the end.
    cl = mc.claps(sec, 16, 3.5, 5.0, lambda tt: np.clip((tt - 1.5) / 0.4, 0, 1) * np.exp(-np.clip(tt - 2.0, 0, None) / 0.5)) * 0.35
    return room(oh * 1.1 + aw + rum + cl)


def crowd_gasp():
    sec = 1.5
    t = t_axis(sec)
    g = breath_voices(sec, 80, ["ah", "oh", "ae"], (0.0, 0.12), 0.25, 0.45)
    sh = np.clip((t - 0.25) / 0.1, 0, 1) * np.exp(-np.clip(t - 0.45, 0, None) / 0.3)
    oh = shouts(sec, 30, ["oh", "oo"], 120, 220, 0.1, (0.25, 0.4), 0.4, 0.8, sh) * 0.55
    return room(mc.highpass(g, 250) * 1.3 + oh)


def crowd_roar2():
    sec = 5.2
    t = t_axis(sec)
    sh = np.clip(t / 0.22, 0, 1) * np.exp(-np.clip(t - 2.0, 0, None) / 1.2)
    out = shouts(sec, 100, ["eh", "ae", "ah"], 130, 250, -0.18, (0.0, 1.2), 0.5, 2.0, sh)
    out += shouts(sec, 40, ["oo", "oh"], 180, 320, 0.45, (0.05, 1.5), 0.3, 0.9, sh) * 0.55
    out += mc.lowpass(mc.noise(len(t)), 650, 2) * sh * 1.8
    out += mc.claps(sec, 80, 5.0, 7.5, lambda tt: np.clip(t_interp(tt, sh), 0, 1) * np.clip((tt - 0.4) / 0.5, 0, 1)) * 0.85
    out += mc.whistle(sec, 0.7, 2400) * 0.05 + mc.whistle(sec, 1.6, 2050) * 0.045
    return room(out)


def t_interp(tt, sh):
    i = np.clip((tt * SR).astype(int), 0, len(sh) - 1)
    return sh[i]


def crowd_roar_big():
    sec = 8.0
    t = t_axis(sec)
    # Two waves: the eruption, and a second swell as the player reacts.
    w1 = np.clip(t / 0.18, 0, 1) * np.exp(-np.clip(t - 2.2, 0, None) / 1.0)
    w2 = np.clip((t - 2.0) / 0.6, 0, 1) * np.exp(-np.clip(t - 3.6, 0, None) / 1.6) * 0.85
    sh = np.maximum(w1, w2)
    out = shouts(sec, 150, ["ae", "eh", "ah", "oh"], 130, 260, -0.15, (0.0, 1.0), 0.6, 2.4, w1)
    out += shouts(sec, 90, ["ae", "ah", "eh"], 130, 260, -0.1, (2.0, 3.6), 0.6, 2.2, w2)
    out += shouts(sec, 60, ["oo", "oh"], 180, 330, 0.5, (0.0, 3.0), 0.3, 1.0, sh) * 0.6   # whoops
    out += mc.lowpass(mc.noise(len(t)), 700, 2) * sh * 2.3
    out += mc.claps(sec, 140, 5.0, 8.0, lambda tt: t_interp(tt, sh) * np.clip((tt - 0.35) / 0.5, 0, 1)) * 0.95
    for st, f in [(0.6, 2300), (1.3, 2650), (2.4, 2150), (3.1, 2500), (4.2, 2350)]:
        out += mc.whistle(sec, st, f) * 0.05
    return room(out, 0.8, 0.18, 0.06)


def crowd_applause_warm():
    sec = 4.5
    t = t_axis(sec)
    sh = lambda tt: np.clip(tt / 0.3, 0, 1) * np.exp(-np.clip(tt - 1.3, 0, None) / 1.0)
    out = mc.claps(sec, 70, 4.5, 6.5, sh)
    out += shouts(sec, 10, ["eh", "ae", "ah"], 110, 210, -0.12, (0.15, 0.9), 0.3, 0.6, sh(t)) * 0.3
    out += mc.whistle(sec, 0.9, 2350) * 0.03
    return room(out)


def far_applause():
    sec = 4.0
    t = t_axis(sec)
    sh = lambda tt: np.clip(tt / 0.35, 0, 1) * np.exp(-np.clip(tt - 0.9, 0, None) / 0.9)
    out = mc.claps(sec, 28, 4.0, 6.0, sh)
    out += shouts(sec, 8, ["eh", "ah"], 110, 200, -0.1, (0.1, 0.6), 0.3, 0.6, sh(t)) * 0.2
    out = mc.lowpass(out, 2400, 2)
    return room(out, 1.0, 0.3, 0.12, seed=7)


def cup_rattle():
    """Back of the cup (a hard plastic knock), a drop onto the bottom, a few
    quick bounces, then the ball rolling round the rim of the bottom."""
    sec = 1.1
    n = int(sec * SR)
    out = np.zeros(n)
    hits = [(0.0, 1.0, 1.0), (0.055, 0.8, 0.8), (0.12, 0.45, 0.75), (0.165, 0.28, 0.72), (0.195, 0.16, 0.7), (0.214, 0.09, 0.7)]
    for st, a, fk in hits:
        k = ms.click(0.25, 900 * fk, 5200, 0.0018) * 0.9
        k += ms.modes(0.25, [610 * fk, 1270 * fk, 2480], [0.018, 0.012, 0.006], [0.5, 0.35, 0.12])
        k += ms.lowpass(ms.noise(0.25), 300, 2) * ms.env(0.25, 0.001, 0.02) * 0.6   # the thud
        i0 = int(st * SR)
        out[i0:i0 + len(k)] += k[: n - i0] * a
    # A short rattle as it settles.
    out += fit(ms.grains(sec, 90, 0.23, 0.08, 1200, 5000, 0.18, 0.25), n)
    return ms.outdoors(out, 0.4)


def strike_pure():
    s = 0.5
    t = ms.t_axis(s)
    crack = ms.highpass(ms.noise(s), 2400, 2) * ms.env(s, 0.00004, 0.0007) * 1.4
    snap = ms.click(s, 1200, 7000, 0.0016) * 0.8
    body = ms.modes(s, [420, 840], [0.01, 0.006], [0.35, 0.1], drop=0.18)
    air = ms.bandpass(ms.noise(s), 1500, 8000) * ms.env(s, 0.002, 0.03, 0.001) * 0.08
    return ms.outdoors(crack + snap + body + air, 0.8)


def main():
    reseed(11301); save("crowd_ooh_build", crowd_ooh_build(), 0.8, 0.3)
    reseed(11302); save("crowd_aww", crowd_aww(), 0.85)
    reseed(11303); save("crowd_gasp", crowd_gasp(), 0.75)
    reseed(11304); save("crowd_roar2", crowd_roar2(), 0.85)
    reseed(11305); save("crowd_roar_big", crowd_roar_big(), 0.88, 0.4)
    reseed(11306); save("crowd_applause_warm", crowd_applause_warm(), 0.82)
    reseed(11307); save("far_applause", far_applause(), 0.7, 0.3)
    reseed(11308); save("cup_rattle", cup_rattle(), 0.85, 0.05)
    reseed(11309); save("strike_pure", strike_pure(), 0.85, 0.03)


if __name__ == "__main__":
    main()
