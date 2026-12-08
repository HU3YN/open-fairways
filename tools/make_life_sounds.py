#!/usr/bin/env python3
"""Make the course-life ambience layers from scratch (no recordings).

Run:  python3 tools/make_life_sounds.py
Writes 16-bit mono WAV files into audio/ (all original, synthesised here):

  life_wind.wav       broad wind loop; scripts/sfx.gd swells and fades it
                      into gusts, so the loop itself stays fairly even
  life_leaves.wav     leaves rustling in the trees (loop)
  life_mower.wav      a ride-on mower far away: engine hum and reel whirr (loop)
  life_waves.wav      waves breaking on a shore below the cliffs (loop)
  life_insects.wav    desert insects: cicada buzz and cricket chirps (loop)
  life_club.wav       a clubhouse terrace far off: chatter, a laugh, glasses (loop)
  life_sprinkler.wav  an impact sprinkler: tick-tick-tick and spray hiss (loop)
  life_cart.wav       an electric golf cart passing on the path (loop)
  life_strike.wav     another group's club strike, far across the course
  life_clap.wav       three or four people clapping politely, far away

Loops are made seamless by crossfading their end into their start. The far
sounds are low-passed (air soaks up the highs over distance) and given a
soft echo, which is what makes them read as "over there" rather than loud.
"""
import os
import numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "audio")
rng = np.random.default_rng(3141)


def t_axis(sec):
    return np.arange(int(sec * SR)) / SR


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


def echo(x, delay, gain, taps=3):
    out = x.copy()
    d = int(delay * SR)
    for k in range(1, taps + 1):
        if d * k >= len(x):
            break
        out[d * k:] += x[:-d * k] * gain ** k
    return out


def loop(sec, make, xfade=2.0):
    """A seamless loop: make a little extra, then crossfade the end into the start."""
    x = make(sec + xfade)
    n = int(xfade * SR)
    head = x[:n].copy()
    body = x[n:].copy()
    w = np.linspace(0, 1, n)
    body[-n:] = body[-n:] * (1 - w) + head * w
    return body


def save(name, x, peak=0.8, fade=True):
    x = x - np.mean(x)
    x = x / (np.max(np.abs(x)) + 1e-9) * peak
    if fade:
        n = int(0.03 * SR)
        x[-n:] *= np.linspace(1, 0, n)
        x[:64] *= np.linspace(0, 1, 64)
    os.makedirs(OUT, exist_ok=True)
    wavfile.write(os.path.join(OUT, name + ".wav"), SR, (x * 32767).astype(np.int16))
    print("wrote", name, f"{len(x) / SR:.1f}s")


# ---------------------------------------------------------------------------

def wind(sec):
    n = int(sec * SR)
    body = lowpass(noise(n), 380, 2)
    # A whistling band that drifts in pitch, the sound of wind past edges.
    centre = 600 + 500 * smooth_noise(sec, 0.15)
    whistle = np.zeros(n)
    for lo in (450, 700, 950):
        band = bandpass(noise(n), lo, lo * 1.35, 2)
        whistle += band * np.clip(1.0 - np.abs(centre - lo * 1.15) / 400.0, 0, 1)
    air = bandpass(noise(n), 1500, 5000, 2) * 0.12
    level = 0.65 + 0.35 * smooth_noise(sec, 0.25)
    return (body * 1.0 + whistle * 0.35 + air) * level


def leaves(sec):
    n = int(sec * SR)
    base = bandpass(noise(n), 1800, 7500, 2)
    # Leaves rustle in short bursts: many tiny clicks shaped by a slow envelope.
    flick = (rng.uniform(0, 1, n) < 0.004).astype(float) * rng.uniform(0.3, 1.0, n)
    flick = bandpass(flick, 2500, 9000, 2) * 6.0
    env = 0.25 + 0.75 * smooth_noise(sec, 0.4) ** 2
    return (base * 0.5 + flick) * env


def mower(sec):
    t = t_axis(sec)
    n = len(t)
    # Two-cylinder engine around 28 Hz firing, with a wobble in speed.
    rpm = 28.0 * (1 + 0.03 * np.sin(2 * np.pi * 0.3 * t) + 0.02 * (smooth_noise(sec, 1.0) - 0.5))
    ph = np.cumsum(rpm) / SR
    eng = np.zeros(n)
    for h, a in ((1, 1.0), (2, 0.7), (3, 0.45), (4, 0.3), (6, 0.15), (8, 0.08)):
        eng += a * np.sin(2 * np.pi * h * ph + h)
    eng *= 1 + 0.3 * np.sin(2 * np.pi * ph * 0.5)
    exhaust = bandpass(noise(n), 80, 400, 2) * (0.6 + 0.4 * np.sin(2 * np.pi * ph) ** 2)
    # Reels: a soft whirr with a fast flutter from the blades.
    reel = bandpass(noise(n), 900, 2400, 2) * (0.6 + 0.4 * np.sin(2 * np.pi * 42 * t))
    x = eng * 0.5 + exhaust * 0.5 + reel * 0.18
    return lowpass(x, 1800, 2)


def waves(sec):
    t = t_axis(sec)
    n = len(t)
    surge = np.zeros(n)   # the swell rising and the crash
    fizz = np.zeros(n)    # foam washing back down the shore
    pos = rng.uniform(0, 2)
    while pos < sec:
        per = rng.uniform(7.0, 11.0)
        surge += np.exp(-((t - pos - 1.5) ** 2) / (2 * 0.9 ** 2)) * 0.4
        ct = t - pos - 2.4
        surge += np.where(ct > 0, np.exp(-ct / 0.7) * (1 - np.exp(-np.maximum(ct, 0) / 0.05)), 0.0)
        wt = t - pos - 2.8
        fizz += np.where(wt > 0, np.exp(-wt / 2.2) * (1 - np.exp(-np.maximum(wt, 0) / 0.4)), 0.0)
        pos += per
    roar = lowpass(noise(n), 700, 2)
    hiss = bandpass(noise(n), 1500, 6000, 2)
    x = roar * (0.25 + surge) + hiss * (0.04 + 0.35 * fizz)
    return lowpass(x, 4000, 2)


def insects(sec):
    t = t_axis(sec)
    n = len(t)
    # Cicada: a buzzing band switched on and off in long phrases.
    buzz = bandpass(noise(n), 4200, 6200, 2) * (0.6 + 0.4 * np.sin(2 * np.pi * 180 * t))
    phrase = np.clip(np.sin(2 * np.pi * t / rng.uniform(5.5, 7.5)) * 1.6, 0, 1) ** 2
    cic = buzz * (0.2 + 0.8 * phrase) * 0.6
    # Crickets: short tonal chirps at ~4.5 kHz in little trains.
    cr = np.zeros(n)
    for _ in range(int(sec * 1.2)):
        st = rng.uniform(0, sec - 0.6)
        f = rng.uniform(4200, 4900)
        for k in range(rng.integers(2, 5)):
            i0 = int((st + k * 0.07) * SR)
            d = int(0.035 * SR)
            if i0 + d >= n:
                break
            tt = np.arange(d) / SR
            cr[i0:i0 + d] += np.sin(2 * np.pi * f * tt) * np.sin(np.pi * tt / 0.035) * (1 + 0.6 * np.sin(2 * np.pi * 300 * tt))
    return cic + cr * 0.12


def murmur_voice(n, f0):
    """A voice speaking a few syllables: a pulse train through vowel filters."""
    t = np.arange(n) / SR
    pitch = f0 * (1 + 0.08 * np.sin(2 * np.pi * rng.uniform(2, 4) * t + rng.uniform(0, 6)))
    ph = np.cumsum(pitch) / SR
    src = lowpass(2 * (ph - np.floor(ph)) - 1, 2500, 2)
    form = [(rng.uniform(400, 800), 120), (rng.uniform(1000, 1900), 160)]
    out = np.zeros(n)
    for f, bw in form:
        out += bandpass(src, f - bw, f + bw, 2)
    # Syllables: about four a second.
    syl = np.clip(np.sin(2 * np.pi * rng.uniform(3.2, 4.6) * t + rng.uniform(0, 6)), 0, 1) ** 1.5
    return out * syl


def clubhouse(sec):
    n = int(sec * SR)
    out = np.zeros(n)
    for _ in range(int(sec * 1.6)):
        st = rng.uniform(0, sec - 1.0)
        d = int(rng.uniform(0.8, 2.6) * SR)
        i0 = int(st * SR)
        d = min(d, n - i0)
        v = murmur_voice(d, rng.choice([110, 125, 140, 190, 210, 230]))
        w = np.sin(np.linspace(0, np.pi, d)) ** 0.5
        out[i0:i0 + d] += v * w * rng.uniform(0.3, 1.0)
    # The odd laugh: a few quick "ha" pulses.
    for _ in range(int(sec / 9)):
        st = rng.uniform(0, sec - 1.2)
        f0 = rng.uniform(150, 260)
        for k in range(rng.integers(3, 6)):
            i0 = int((st + k * 0.16) * SR)
            d = int(0.11 * SR)
            v = murmur_voice(d, f0 * (1 - 0.03 * k))
            out[i0:i0 + d] += v * np.sin(np.linspace(0, np.pi, d)) * 1.4
    # Glasses and cutlery: short bright pings.
    for _ in range(int(sec * 0.6)):
        i0 = int(rng.uniform(0, sec - 0.4) * SR)
        d = int(0.3 * SR)
        tt = np.arange(d) / SR
        f = rng.uniform(2400, 4200)
        out[i0:i0 + d] += np.sin(2 * np.pi * f * tt) * np.exp(-tt / 0.06) * 0.25
    out = lowpass(out, 2600, 2)
    out += lowpass(noise(n), 300, 2) * 0.05
    return echo(out, 0.09, 0.25, 2)


def sprinkler(sec):
    n = int(sec * SR)
    t = np.arange(n) / SR
    out = np.zeros(n)
    # Impact arm: about six ticks a second while sweeping, then a quick
    # ratchet back every few seconds.
    pos = 0.0
    while pos < sec:
        run = rng.uniform(3.0, 4.0)
        tick = pos
        while tick < pos + run and tick < sec - 0.05:
            i0 = int(tick * SR)
            d = int(0.03 * SR)
            tt = np.arange(d) / SR
            click = bandpass(noise(d), 1500, 6000, 2) * np.exp(-tt / 0.006)
            out[i0:i0 + d] += click
            tick += rng.uniform(0.15, 0.19)
        tick = pos + run
        for k in range(12):
            i0 = int((tick + k * 0.045) * SR)
            d = int(0.02 * SR)
            if i0 + d >= n:
                break
            tt = np.arange(d) / SR
            out[i0:i0 + d] += bandpass(noise(d), 2500, 7000, 2) * np.exp(-tt / 0.004) * 0.5
        pos = tick + 0.7
    spray = bandpass(noise(n), 2500, 9000, 2) * (0.25 + 0.1 * np.sin(2 * np.pi * 0.27 * t))
    patter = bandpass(noise(n), 600, 2000, 2) * 0.1
    return lowpass(out * 1.2 + spray + patter, 7000, 2)


def cart(sec):
    t = t_axis(sec)
    n = len(t)
    # Electric motor whine and its gears, tyres rolling on the path.
    f = 720 * (1 + 0.01 * np.sin(2 * np.pi * 0.2 * t))
    ph = np.cumsum(f) / SR
    whine = np.sin(2 * np.pi * ph) + 0.4 * np.sin(4 * np.pi * ph) + 0.2 * np.sin(2 * np.pi * 3.02 * ph)
    rumble = lowpass(noise(n), 200, 2)
    tyres = bandpass(noise(n), 300, 1200, 2) * (0.5 + 0.5 * smooth_noise(sec, 3.0))
    return whine * 0.04 + rumble * 0.5 + tyres * 0.4


def strike():
    sec = 1.6
    n = int(sec * SR)
    t = np.arange(n) / SR
    click = bandpass(noise(n), 1200, 5000, 2) * np.exp(-t / 0.004)
    body = np.sin(2 * np.pi * 900 * t) * np.exp(-t / 0.02) * 0.6
    x = lowpass(click + body, 3200, 2)
    # Far away: a slap back off the trees and hills.
    x = echo(x, 0.23, 0.35, 3)
    x += lowpass(noise(n), 900, 2) * np.exp(-t / 0.3) * 0.01
    return x


def clap():
    sec = 3.2
    n = int(sec * SR)
    out = np.zeros(n)
    for person in range(4):
        rate = rng.uniform(3.6, 4.6)
        st = rng.uniform(0.0, 0.25)
        count = rng.integers(6, 11)
        for k in range(count):
            i0 = int((st + k / rate + rng.uniform(-0.01, 0.01)) * SR)
            d = int(0.03 * SR)
            if i0 + d >= n:
                break
            tt = np.arange(d) / SR
            c = bandpass(noise(d), rng.uniform(900, 1300), rng.uniform(2600, 3600), 2) * np.exp(-tt / 0.008)
            out[i0:i0 + d] += c * (1.0 - 0.5 * k / count)
    out = lowpass(out, 3000, 2)
    return echo(out, 0.2, 0.3, 2)


def main():
    save("life_wind", loop(30.0, wind), 0.6, fade=False)
    save("life_leaves", loop(20.0, leaves), 0.5, fade=False)
    save("life_mower", loop(8.0, mower, 1.0), 0.6, fade=False)
    save("life_waves", loop(32.0, waves), 0.6, fade=False)
    save("life_insects", loop(16.0, insects), 0.5, fade=False)
    save("life_club", loop(24.0, clubhouse), 0.55, fade=False)
    save("life_sprinkler", loop(9.0, sprinkler, 1.0), 0.5, fade=False)
    save("life_cart", loop(6.0, cart, 1.0), 0.5, fade=False)
    save("life_strike", strike(), 0.7)
    save("life_clap", clap(), 0.6)
    print("sounds written to", os.path.abspath(OUT))


if __name__ == "__main__":
    main()
