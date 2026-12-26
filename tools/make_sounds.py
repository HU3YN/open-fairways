#!/usr/bin/env python3
"""Make every sound effect in the game from scratch (no recordings).

Run:  python3 tools/make_sounds.py
Writes 16-bit mono WAV files into audio/.

Each sound is built from simple pieces: short noise bursts shaped by
filters (the "click" of a club on a ball), decaying tones, and slow
filtered noise for wind and waves. Mostly this is subtractive synthesis:
start with noise, keep the frequencies you want, shape the volume.
"""
import os
import numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "audio")
rng = np.random.default_rng(42)


def t_axis(sec):
    return np.arange(int(sec * SR)) / SR


def noise(sec):
    return rng.standard_normal(int(sec * SR))


def bandpass(x, lo, hi, order=4):
    sos = signal.butter(order, [lo, hi], btype="band", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def lowpass(x, f, order=4):
    sos = signal.butter(order, f, btype="low", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def highpass(x, f, order=4):
    sos = signal.butter(order, f, btype="high", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def env(sec, attack, decay):
    t = t_axis(sec)
    a = np.clip(t / max(attack, 1e-5), 0, 1)
    return a * np.exp(-t / decay)


def norm(x, peak=0.9):
    m = np.max(np.abs(x)) + 1e-9
    return x / m * peak


def fade(x, ms_in=2, ms_out=20):
    n_in = int(SR * ms_in / 1000)
    n_out = int(SR * ms_out / 1000)
    x = x.copy()
    if n_in:
        x[:n_in] *= np.linspace(0, 1, n_in)
    if n_out:
        x[-n_out:] *= np.linspace(1, 0, n_out)
    return x


def save(name, x, peak=0.9, loop=False):
    # Round 72: loops are saved without the fade, which dipped them to
    # silence for 20 ms at every pass of the loop point (made seamless by
    # loop_noise already).
    x = norm(x, peak) if loop else fade(norm(x, peak))
    os.makedirs(OUT, exist_ok=True)
    wavfile.write(os.path.join(OUT, name + ".wav"), SR, (x * 32767).astype(np.int16))


def tone(sec, f, decay, phase_mod=0.0):
    t = t_axis(sec)
    return np.sin(2 * np.pi * f * t + phase_mod * np.sin(2 * np.pi * f * 2.01 * t)) * np.exp(-t / decay)


def club_hit(sec, click_lo, click_hi, body_f, ring_f, ring_amt, crack):
    """Club on ball: a very short bright click, a body thump, a little ring."""
    click = bandpass(noise(sec), click_lo, click_hi) * env(sec, 0.0003, 0.006)
    snap = highpass(noise(sec), 3500) * env(sec, 0.0002, 0.0025) * crack
    body = tone(sec, body_f, 0.03) * 0.8 + tone(sec, body_f * 1.47, 0.02) * 0.3
    ring = (tone(sec, ring_f, 0.09) + tone(sec, ring_f * 2.76, 0.05) * 0.5) * ring_amt
    air = bandpass(noise(sec), 600, 4000) * env(sec, 0.002, 0.08) * 0.08
    return click * 1.0 + snap + body * 0.5 + ring + air


def whoosh(sec=0.42):
    t = t_axis(sec)
    n = noise(sec)
    # A band of noise that sweeps up then down, swelling in the middle.
    out = np.zeros_like(n)
    seg = 64
    centers = 500 + 1800 * np.sin(np.pi * np.clip(t / sec, 0, 1)) ** 2
    for i in range(0, len(n), seg * 16):
        c = centers[min(i, len(n) - 1)]
        chunk = n[max(0, i - 2048): i + seg * 16]
        f = bandpass(chunk, c * 0.6, min(c * 1.6, 15000), 2)
        out[i: i + seg * 16] = f[-len(out[i: i + seg * 16]):]
    shape = np.sin(np.pi * np.clip(t / sec, 0, 1)) ** 3
    return lowpass(out * shape, 5000, 2)


def thud(sec, f, decay, noise_amt, lo, hi):
    return tone(sec, f, decay) + bandpass(noise(sec), lo, hi) * env(sec, 0.001, decay * 0.6) * noise_amt


def splash(sec=1.2):
    t = t_axis(sec)
    n = noise(sec)
    burst = bandpass(n, 300, 6000) * env(sec, 0.005, 0.12)
    tail = bandpass(noise(sec), 1200, 9000) * env(sec, 0.05, 0.35) * 0.4
    # Bubbles: short rising blips.
    bub = np.zeros_like(t)
    for _ in range(26):
        st = rng.uniform(0.05, 0.8)
        f0 = rng.uniform(500, 1400)
        i0 = int(st * SR)
        d = int(0.03 * SR)
        if i0 + d >= len(bub):
            continue
        tt = np.arange(d) / SR
        bub[i0:i0 + d] += np.sin(2 * np.pi * (f0 + 9000 * tt) * tt) * np.exp(-tt / 0.01) * rng.uniform(0.1, 0.3)
    return burst + tail + bub


def cup(sec=0.9):
    # Ball rattling into the plastic cup: a couple of hollow knocks.
    out = np.zeros(int(sec * SR))
    for st, a in [(0.0, 1.0), (0.09, 0.55), (0.16, 0.3), (0.21, 0.15)]:
        i0 = int(st * SR)
        k = thud(0.25, 520 + rng.uniform(-30, 30), 0.03, 0.6, 800, 3500) * a
        k += tone(0.25, 1240, 0.04) * 0.35 * a
        out[i0:i0 + len(k)] += k[: len(out) - i0]
    return out


def clap(sec=3.0, people=70):
    """Polite gallery applause: many short hand claps, swelling then fading."""
    out = np.zeros(int(sec * SR))
    t = t_axis(sec)
    shape = np.clip(t / 0.35, 0, 1) * np.exp(-np.clip(t - 0.6, 0, None) / 0.9)
    for _ in range(people):
        rate = rng.uniform(3.5, 6.0)
        st = rng.uniform(0, 0.3)
        f = rng.uniform(900, 2200)
        tt = st
        while tt < sec - 0.05:
            i0 = int(tt * SR)
            d = int(0.02 * SR)
            c = bandpass(rng.standard_normal(d + 400), f * 0.6, f * 1.8, 2)[-d:] * np.exp(-np.arange(d) / SR / 0.004)
            out[i0:i0 + d] += c * shape[i0] * rng.uniform(0.5, 1.0)
            tt += 1 / rate * rng.uniform(0.85, 1.15)
    return lowpass(out, 7000)


def ui_tick(f=1800, sec=0.05):
    return tone(sec, f, 0.012) * 0.6 + bandpass(noise(sec), 2000, 6000) * env(sec, 0.0003, 0.003) * 0.4


def chime(freqs, sec=1.2):
    t = t_axis(sec)
    out = np.zeros_like(t)
    for i, f in enumerate(freqs):
        st = i * 0.07
        tt = np.clip(t - st, 0, None)
        on = (t >= st).astype(float)
        out += on * (np.sin(2 * np.pi * f * tt) + 0.25 * np.sin(2 * np.pi * f * 2 * tt)) * np.exp(-tt / 0.45)
    return out


def loop_noise(sec, make):
    """Make a seamless loop by crossfading the end into the start."""
    x = make(sec + 2.0)
    n = int(2.0 * SR)
    head = x[:n]
    body = x[n:].copy()
    w = np.linspace(0, 1, n)
    body[-n:] = body[-n:] * (1 - w) + head * w
    return body


def ambience_coast(sec):
    t = t_axis(sec)
    surf = lowpass(noise(sec), 900, 2) * 0.6
    # Slow swells of surf every 6-9 s.
    swell = np.zeros_like(t)
    pos = 0.0
    while pos < sec:
        per = rng.uniform(6, 9)
        swell += np.exp(-((t - pos - per * 0.4) ** 2) / (2 * 1.4 ** 2))
        pos += per
    surf *= 0.35 + swell
    hiss = bandpass(noise(sec), 2000, 7000, 2) * (0.05 + 0.1 * swell)
    wind = lowpass(noise(sec), 300, 2) * 0.4
    gulls = np.zeros_like(t)
    for _ in range(int(sec / 9)):
        st = rng.uniform(0, sec - 1)
        i0 = int(st * SR)
        d = int(0.35 * SR)
        tt = np.arange(d) / SR
        f = 1500 + 500 * np.sin(np.pi * tt / 0.35)
        g = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.sin(np.pi * tt / 0.35) ** 2 * 0.05
        gulls[i0:i0 + d] += g
    return surf + hiss + wind + gulls


def ambience_forest(sec):
    t = t_axis(sec)
    leaves = bandpass(noise(sec), 1500, 6000, 2) * (0.04 + 0.03 * np.sin(2 * np.pi * t / 7.0) ** 2)
    wind = lowpass(noise(sec), 250, 2) * 0.35
    birds = np.zeros_like(t)
    for _ in range(int(sec / 2.5)):
        st = rng.uniform(0, sec - 1)
        base = rng.uniform(2800, 4500)
        notes = rng.integers(2, 6)
        for k in range(notes):
            i0 = int((st + k * rng.uniform(0.09, 0.15)) * SR)
            d = int(rng.uniform(0.05, 0.1) * SR)
            if i0 + d >= len(birds):
                break
            tt = np.arange(d) / SR
            f = base * (1 + 0.15 * np.sin(np.pi * tt / (d / SR))) * rng.uniform(0.9, 1.1)
            birds[i0:i0 + d] += np.sin(2 * np.pi * np.cumsum(f) / SR) * np.sin(np.pi * tt / (d / SR)) * 0.03
    return leaves + wind + birds


def ambience_desert(sec):
    t = t_axis(sec)
    wind = lowpass(noise(sec), 400, 2) * (0.35 + 0.25 * np.sin(2 * np.pi * t / 11.0) ** 2)
    whistle = bandpass(noise(sec), 700, 1100, 2) * 0.03 * (0.5 + 0.5 * np.sin(2 * np.pi * t / 13.0))
    insects = bandpass(noise(sec), 5500, 7500, 2) * (0.015 * (0.5 + 0.5 * np.sin(2 * np.pi * 31 * t) > 0.6))
    return wind + whistle + insects


def roll_texture(sec):
    """Round 22: a ball rolling on short grass: a soft low rumble with a fine
    grain of blade ticks, slowly wavering as the ball turns over."""
    t = t_axis(sec)
    rumble = lowpass(noise(sec), 260, 2) * 0.9
    grain = bandpass(noise(sec), 900, 3200, 2) * 0.22
    ticks = np.zeros(len(t))
    for _ in range(int(sec * 55)):
        i0 = int(rng.uniform(0, len(t) - 400))
        ticks[i0:i0 + 300] += bandpass(noise(300 / SR), 1500, 6000, 2) * env(300 / SR, 0.0004, 0.002) * rng.uniform(0.1, 0.35)
    waver = 0.8 + 0.2 * np.sin(2 * np.pi * 3.1 * t) * np.sin(2 * np.pi * 0.7 * t)
    return (rumble + grain + ticks) * waver


def lip(sec=0.7):
    """Round 22: the ball catching the rim of the cup and spinning out: a
    bright plastic knock, a second lighter one and a short scrape."""
    out = np.zeros(int(sec * SR))
    for st, a, f in [(0.0, 1.0, 1350), (0.055, 0.45, 1180), (0.1, 0.18, 1400)]:
        i0 = int(st * SR)
        k = tone(0.2, f + rng.uniform(-40, 40), 0.018) * 0.7 * a
        k += bandpass(noise(0.2), 1200, 7000) * env(0.2, 0.0004, 0.006) * a
        k += thud(0.2, 430, 0.02, 0.4, 700, 3000) * 0.4 * a
        out[i0:i0 + len(k)] += k[: len(out) - i0]
    scrape = bandpass(noise(sec), 2500, 8000, 2) * env(sec, 0.02, 0.09) * 0.12
    return out + scrape


def pin(sec=0.6):
    """Round 37: the ball hitting the fibreglass flagstick: a dull, hollow
    knock with a short wobble as the pole shakes in the cup."""
    t = t_axis(sec)
    k = thud(sec, 620, 0.025, 0.7, 900, 4500)
    k += tone(sec, 1480, 0.03) * 0.3
    wobble = tone(sec, 210, 0.12) * (0.6 + 0.4 * np.sin(2 * np.pi * 14 * t)) * 0.25
    return k + wobble


def main():
    save("hit_driver", club_hit(0.5, 2500, 9000, 180, 2900, 0.12, 0.9))
    save("hit_iron", club_hit(0.45, 2000, 8000, 240, 3600, 0.18, 0.7))
    save("hit_wedge", club_hit(0.4, 1800, 7000, 260, 3900, 0.12, 0.5), 0.75)
    save("hit_putt", thud(0.3, 900, 0.015, 0.5, 1500, 5000) + tone(0.3, 2300, 0.02) * 0.25, 0.6)
    save("hit_sand", bandpass(noise(0.6), 300, 5000) * env(0.6, 0.002, 0.12) + club_hit(0.6, 1500, 5000, 200, 3000, 0.05, 0.2) * 0.4)
    save("whoosh", whoosh(), 0.55)
    save("land_grass", thud(0.3, 110, 0.04, 0.8, 200, 1500), 0.5)
    save("land_green", thud(0.25, 140, 0.03, 0.5, 300, 2000), 0.45)
    save("land_sand", bandpass(noise(0.35), 200, 3000) * env(0.35, 0.002, 0.06), 0.55)
    save("tree_hit", thud(0.5, 300, 0.03, 0.7, 500, 3000) + bandpass(noise(0.5), 2000, 8000) * env(0.5, 0.01, 0.15) * 0.6, 0.7)
    save("leaves", bandpass(noise(0.6), 2500, 9000) * env(0.6, 0.02, 0.18), 0.5)
    save("splash", splash(), 0.8)
    save("cup", cup(), 0.85)
    save("clap", clap(), 0.7)
    save("clap_small", clap(2.0, 25), 0.5)
    save("ui_move", ui_tick(1700), 0.35)
    save("ui_select", ui_tick(1200, 0.08) + ui_tick(2400, 0.08) * 0.5, 0.45)
    save("perfect", chime([1046.5, 1568.0]), 0.35)
    save("meter_tick", ui_tick(2600, 0.03), 0.25)
    for name, fn in [("amb_coast", ambience_coast), ("amb_forest", ambience_forest), ("amb_desert", ambience_desert)]:
        x = loop_noise(24.0, fn)
        save(name, x, 0.5, loop=True)
    # Round 22 (added at the end, so every sound above stays the same).
    save("roll", loop_noise(3.0, roll_texture), 0.5, loop=True)
    save("lip", lip(), 0.8)
    save("land_hard", thud(0.22, 380, 0.012, 1.0, 1500, 7000) + tone(0.22, 2100, 0.01) * 0.3, 0.6)
    # Round 37.
    save("pin", pin(), 0.75)
    # Round 72: the strikes, landings by surface and the player's cart are
    # in tools/make_shot_sounds.py (hit_*, land_grass and land_sand above are
    # no longer played; they stay so the random stream, and with it every
    # sound after them, comes out the same).
    print("sounds written to", os.path.abspath(OUT))


if __name__ == "__main__":
    main()
