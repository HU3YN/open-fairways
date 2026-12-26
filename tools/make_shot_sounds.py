#!/usr/bin/env python3
"""Round 72: the shot, landing and golf-cart sounds, made from scratch.

Run:  python3 tools/make_shot_sounds.py
Writes 16-bit mono WAV files into audio/ (all synthesised here, nothing
recorded or downloaded). It has its own random seed, so running it never
changes what tools/make_sounds.py makes.

  strike_driver   titanium driver off a tee: a hard crack and a short ping
  strike_wood     fairway wood or hybrid: the same crack, less ping
  strike_iron     forged iron: a tight click and a compressed knock
  strike_wedge    wedge: a lighter, higher click, little body
  strike_putt     putter: a soft milled "tock"
  strike_sand     club into a bunker: a deep thump, a sand blast, grains
  strike_thin     mishit layer: a hard clack and a buzzing sting in the shaft
  strike_heavy    mishit layer: a dull thump of the club hitting the ground
  turf_fairway    the divot after an iron: soil thump and torn grass
  turf_rough      the club ripping through long grass
  land_fairway    ball landing on short grass: a firm thud
  land_rough      ball dropping into long grass: muffled, with a rustle
  land_bunker     ball plugging into sand: a dull "thup" and a little spray
  land_path       ball on the paved cart path: a hard clack
  tree_branch     ball through thin branches: a crack and falling leaves
  cart_motor      the player's electric cart: motor and gear whine (loop)
  cart_grass      cart tyres on grass (loop)
  cart_path       cart tyres on the paved path, with expansion joints (loop)
  cart_reverse    the reversing beeper (loop)
  cart_brake      a short brake squeal and the pedal's ratchet click
  cart_seat       someone getting in or out: seat creak, springs settling
  cart_bump       the cart bumping something: a thump and clubs rattling
  cart_horn       round 82: the cart's little electric horn, two short beeps

How the strikes are built: a real club-on-ball sound is mostly a very
short broadband "click" (the impact itself, a millisecond or two), a body
thump from the club head, and a few decaying ringing frequencies (modes)
from the head and shaft. Which of those dominate is what tells a driver
from an iron from a putter. Outdoors there is also a faint slap back off
the trees, which is what stops a dry synthetic click from sounding like
it was made in a box (a sparse spray of faint reflections, outdoors()). Loops are seamless: noise layers are crossfaded end
into start, and tonal layers use whole numbers of cycles over the loop.
"""
import os
import numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "audio")
rng = np.random.default_rng(72)


def t_axis(sec):
    return np.arange(int(round(sec * SR))) / SR


def noise(sec):
    return rng.standard_normal(int(round(sec * SR)))


def _sos(kind, f, order):
    return signal.butter(order, f, btype=kind, fs=SR, output="sos")


def bandpass(x, lo, hi, order=2):
    return signal.sosfilt(_sos("band", [lo, min(hi, SR * 0.45)], order), x)


def lowpass(x, f, order=2):
    return signal.sosfilt(_sos("low", f, order), x)


def highpass(x, f, order=2):
    return signal.sosfilt(_sos("high", f, order), x)


def env(sec, attack, decay, delay=0.0):
    """Rises over `attack` seconds, then decays exponentially (time constant `decay`)."""
    t = t_axis(sec) - delay
    a = np.clip(t / max(attack, 1e-5), 0, 1)
    return np.where(t < 0, 0.0, a * np.exp(-np.clip(t, 0, None) / decay))


def modes(sec, freqs, decays, amps, delay=0.0, drop=0.0):
    """Ringing frequencies, each decaying on its own. drop: how far the pitch
    sags just after the hit (a struck body settles a little lower)."""
    t = t_axis(sec)
    out = np.zeros_like(t)
    tt = np.clip(t - delay, 0, None)
    on = (t >= delay).astype(float)
    for f, d, a in zip(freqs, decays, amps):
        inst = f * (1.0 + drop * np.exp(-tt / 0.004))
        ph = np.cumsum(inst) / SR
        out += on * a * np.sin(2 * np.pi * ph) * np.exp(-tt / d)
    return out


def click(sec, lo, hi, decay, delay=0.0):
    return bandpass(noise(sec), lo, hi, 2) * env(sec, 0.00008, decay, delay)


def grains(sec, count, start, spread, lo, hi, amp, decay_spread=0.3):
    """Many tiny ticks (sand grains, twigs, bits of turf), thinning out over time."""
    out = np.zeros(int(round(sec * SR)))
    for _ in range(count):
        st = start + rng.exponential(spread)
        i0 = int(st * SR)
        d = int(0.004 * SR)
        if i0 + d >= len(out):
            continue
        g = bandpass(rng.standard_normal(d + 200), lo, hi, 2)[-d:] * np.exp(-np.arange(d) / SR / 0.0008)
        out[i0:i0 + d] += g * amp * rng.uniform(0.3, 1.0) * np.exp(-st / decay_spread)
    return out


_OUT_IR = None


def outdoors(x, amt=1.0):
    """A faint, diffuse slap back off trees and banks, darker than the hit
    itself: the hit convolved with a sparse, decaying spray of reflections
    between 40 and 350 ms (no single echo stands out)."""
    global _OUT_IR
    if _OUT_IR is None:
        r = np.random.default_rng(7272)
        ir = np.zeros(int(0.36 * SR))
        for _ in range(60):
            t = r.uniform(0.04, 0.35)
            ir[int(t * SR)] += r.uniform(-1, 1) * np.exp(-(t - 0.04) / 0.09)
        _OUT_IR = lowpass(ir, 2600, 2) * 0.09
    wet = signal.fftconvolve(x, _OUT_IR)[: len(x)]
    return x + wet * amt


def norm(x, peak):
    x = x - np.mean(x)
    return x / (np.max(np.abs(x)) + 1e-9) * peak


def save(name, x, peak=0.9, fade=True):
    x = norm(x, peak)
    if fade:
        n = int(0.025 * SR)
        x[-n:] *= np.linspace(1, 0, n) ** 2
    os.makedirs(OUT, exist_ok=True)
    wavfile.write(os.path.join(OUT, name + ".wav"), SR, (x * 32767).astype(np.int16))
    print("wrote", name, f"{len(x) / SR:.2f}s")


def loop_noise(sec, make, xfade=1.0):
    """Seamless loop of a noisy layer: make extra, crossfade the end into the start."""
    x = make(sec + xfade)
    n = int(round(xfade * SR))
    head = x[:n].copy()
    body = x[n:].copy()
    w = np.sin(np.linspace(0, np.pi / 2, n)) ** 2      # equal-power-ish for noise
    body[-n:] = body[-n:] * np.sqrt(1 - w) + head * np.sqrt(w)
    return body


# ---------------------------------------------------------------------------
# Club strikes
# ---------------------------------------------------------------------------

def strike_driver():
    s = 0.9
    t = t_axis(s)
    crack = highpass(noise(s), 1800, 2) * env(s, 0.00005, 0.0011) * 1.3
    knock = click(s, 500, 2600, 0.0035) * 0.8
    thump = modes(s, [165, 330], [0.022, 0.012], [0.55, 0.15], drop=0.25)
    ping = modes(s, [3150, 4380, 5620, 7240], [0.034, 0.024, 0.017, 0.011], [0.2, 0.15, 0.09, 0.05])
    ball = modes(s, [1150], [0.006], [0.3])
    rush = bandpass(noise(s), 900, 6000) * env(s, 0.004, 0.07, 0.002) * 0.05
    x = crack + knock + thump + ping + ball + rush
    return outdoors(x, 1.0) + bandpass(noise(s), 300, 3000) * env(s, 0.01, 0.2) * 0.012


def strike_wood():
    s = 0.85
    crack = highpass(noise(s), 1600, 2) * env(s, 0.00005, 0.0012) * 1.2
    knock = click(s, 450, 2400, 0.004) * 0.85
    thump = modes(s, [185, 370], [0.02, 0.011], [0.55, 0.15], drop=0.2)
    ping = modes(s, [2750, 3920, 5150], [0.024, 0.016, 0.01], [0.13, 0.09, 0.05])
    ball = modes(s, [1100], [0.006], [0.3])
    rush = bandpass(noise(s), 900, 6000) * env(s, 0.004, 0.06, 0.002) * 0.05
    return outdoors(crack + knock + thump + ping + ball + rush, 0.9)


def strike_iron():
    s = 0.75
    tick = click(s, 2600, 10000, 0.0008) * 1.1
    knock = click(s, 600, 3200, 0.0028) * 0.9
    body = modes(s, [255, 520], [0.017, 0.009], [0.6, 0.22], drop=0.22)
    steel = modes(s, [2620, 4110, 6930], [0.012, 0.009, 0.006], [0.16, 0.1, 0.05])
    ball = modes(s, [1250], [0.005], [0.32])
    rush = bandpass(noise(s), 1000, 6000) * env(s, 0.004, 0.05, 0.002) * 0.04
    return outdoors(tick + knock + body + steel + ball + rush, 0.9)


def strike_wedge():
    s = 0.65
    tick = click(s, 3000, 11000, 0.0007) * 1.0
    knock = click(s, 800, 3800, 0.0022) * 0.75
    body = modes(s, [300, 610], [0.012, 0.007], [0.38, 0.14], drop=0.2)
    steel = modes(s, [3050, 4820], [0.008, 0.006], [0.12, 0.07])
    ball = modes(s, [1380], [0.004], [0.28])
    return outdoors(tick + knock + body + steel + ball, 0.8)


def strike_putt():
    s = 0.4
    tick = click(s, 1500, 6500, 0.0006) * 0.55
    tock = modes(s, [940, 2330, 3710], [0.013, 0.006, 0.004], [0.5, 0.16, 0.06])
    low = modes(s, [310], [0.008], [0.22])
    return outdoors(tick + tock + low, 0.35)


def strike_sand():
    s = 1.0
    thump = lowpass(noise(s), 320, 2) * env(s, 0.002, 0.045) * 1.6 + modes(s, [92], [0.05], [0.55])
    hit = click(s, 900, 4500, 0.003) * 0.25
    blast = bandpass(noise(s), 400, 6500) * env(s, 0.004, 0.13) * 0.55
    hiss = bandpass(noise(s), 2500, 9000) * env(s, 0.03, 0.22) * 0.12
    patter = grains(s, 420, 0.05, 0.18, 2000, 9000, 0.35, 0.35)
    return outdoors(thump + hit + blast + hiss + patter, 0.6)


def strike_thin():
    """Layered over the normal strike on a mishit: a brittle clack and a
    buzzing ring as the shaft vibrates (two close modes beat against each
    other, and the shaft's wobble modulates the ring)."""
    s = 0.6
    t = t_axis(s)
    clack = click(s, 1800, 9000, 0.0012) * 1.2
    ring = modes(s, [1860, 1874, 3710], [0.11, 0.1, 0.05], [0.22, 0.2, 0.1])
    ring *= 1.0 + 0.6 * np.sin(2 * np.pi * 96 * t)
    return outdoors(clack + ring, 0.7)


def strike_heavy():
    """Layered over the normal strike on a mishit: the club hits the ground
    first, a dull heavy thump with turf flying."""
    s = 0.6
    thud = lowpass(noise(s), 380, 2) * env(s, 0.002, 0.05) * 1.6 + modes(s, [105], [0.045], [0.5], drop=0.2)
    muff = lowpass(click(s, 600, 3000, 0.003), 1800, 2) * 0.4
    spray = bandpass(noise(s), 300, 3200) * env(s, 0.006, 0.11, 0.003) * 0.35
    return outdoors(thud + muff + spray, 0.6)


def turf_fairway():
    s = 0.6
    d0 = 0.004            # the ball is struck first, the turf a few ms later
    soil = lowpass(noise(s), 260, 2) * env(s, 0.002, 0.035, d0) * 1.2
    tear = bandpass(noise(s), 500, 4200) * env(s, 0.003, 0.075, d0) * 0.55
    tear *= 0.6 + 0.4 * (rng.standard_normal(len(tear)).cumsum() % 2 > 1)
    blades = grains(s, 160, d0 + 0.004, 0.05, 1500, 7000, 0.4, 0.12)
    clods = grains(s, 14, 0.3, 0.08, 300, 1800, 0.5, 1.0)          # bits of divot landing
    return soil + tear + blades + lowpass(clods, 1500, 2)


def turf_rough():
    s = 0.55
    rip = bandpass(noise(s), 900, 6500) * env(s, 0.006, 0.09) * 0.7
    swish = bandpass(noise(s), 2500, 9000) * env(s, 0.012, 0.13) * 0.3
    blades = grains(s, 240, 0.0, 0.08, 1200, 7000, 0.45, 0.15)
    body = lowpass(noise(s), 300, 2) * env(s, 0.003, 0.03) * 0.5
    return rip + swish + blades + body


# ---------------------------------------------------------------------------
# The ball landing
# ---------------------------------------------------------------------------

def land_fairway():
    s = 0.35
    thud = modes(s, [118, 240], [0.032, 0.014], [0.7, 0.18], drop=0.3)
    knock = bandpass(noise(s), 150, 1300) * env(s, 0.001, 0.018) * 0.8
    brush = bandpass(noise(s), 1500, 5500) * env(s, 0.003, 0.035) * 0.15
    return thud + knock + brush


def land_rough():
    s = 0.45
    thud = lowpass(noise(s), 480, 2) * env(s, 0.004, 0.035) * 0.9 + modes(s, [96], [0.028], [0.35])
    rustle = bandpass(noise(s), 1500, 6500) * env(s, 0.006, 0.1) * 0.25
    blades = grains(s, 90, 0.002, 0.06, 1500, 7000, 0.35, 0.12)
    return thud + rustle + blades


def land_bunker():
    s = 0.5
    thup = lowpass(noise(s), 650, 2) * env(s, 0.002, 0.028) * 1.2 + modes(s, [112], [0.02], [0.4])
    spray = bandpass(noise(s), 1800, 8000) * env(s, 0.01, 0.09) * 0.18
    patter = grains(s, 50, 0.015, 0.05, 2000, 9000, 0.2, 0.15)
    return thup + spray + patter


def land_path():
    s = 0.4
    clack = click(s, 1500, 9000, 0.0007) * 1.1
    ring = modes(s, [2380, 4150], [0.018, 0.009], [0.3, 0.1])
    slab = modes(s, [410], [0.006], [0.3])
    scuff = bandpass(noise(s), 2500, 9000) * env(s, 0.002, 0.02) * 0.1
    return outdoors(clack + ring + slab + scuff, 0.7)


def tree_branch():
    s = 1.0
    crack = click(s, 1400, 6500, 0.0018) * 1.0
    wood = modes(s, [720, 1340, 2210], [0.028, 0.016, 0.009], [0.4, 0.22, 0.1], drop=0.1)
    shake = bandpass(noise(s), 2000, 8500) * env(s, 0.015, 0.17, 0.005) * 0.4
    shake *= 0.65 + 0.35 * np.abs(np.sin(2 * np.pi * 7.0 * t_axis(s)))
    falling = grains(s, 50, 0.25, 0.2, 2500, 8000, 0.35, 0.6)
    return outdoors(crack + wood + shake + falling, 0.6)


# ---------------------------------------------------------------------------
# The player's golf cart (Free roam and cart rides)
# ---------------------------------------------------------------------------

def cart_motor():
    """An electric cart's motor. game.gd raises the pitch and level with
    speed. The tonal part repeats exactly over the loop (every frequency is
    a whole number of cycles in 4 s), so the loop point is seamless."""
    L = 4.0
    t = t_axis(L)
    f0 = 330.0
    wob = 1.0 + 0.08 * np.sin(2 * np.pi * 2.0 * t) + 0.05 * np.sin(2 * np.pi * 0.75 * t)
    tone = (np.sin(2 * np.pi * f0 * t) * 0.5 + np.sin(2 * np.pi * 2 * f0 * t + 0.7) * 0.35
            + np.sin(2 * np.pi * 3 * f0 * t + 1.9) * 0.14 + np.sin(2 * np.pi * 4.5 * f0 * t + 0.3) * 0.12
            + np.sin(2 * np.pi * 9 * f0 * t) * 0.035)
    hum = np.sin(2 * np.pi * 60 * t) * 0.18 + np.sin(2 * np.pi * 120 * t) * 0.08
    hiss = loop_noise(L, lambda sec: highpass(noise(sec), 5500, 2) * 0.035)
    whirr = loop_noise(L, lambda sec: bandpass(noise(sec), 250, 900) * 0.18)
    return tone * wob * 0.5 + hum + hiss + whirr


def _slow(sec, rate):
    n = int(round(sec * SR))
    k = max(int(sec * rate) + 3, 4)
    pts = rng.uniform(0, 1, k)
    x = np.linspace(0, k - 1, n)
    i = np.floor(x).astype(int)
    f = x - i
    f = f * f * (3 - 2 * f)
    return pts[i] * (1 - f) + pts[np.minimum(i + 1, k - 1)] * f


def cart_grass():
    def make(sec):
        rumble = lowpass(noise(sec), 300, 2) * 0.8
        swish = bandpass(noise(sec), 700, 3600) * (0.25 + 0.3 * _slow(sec, 2.5))
        crunch = grains(sec, int(sec * 260), 0.0, sec, 1200, 6000, 0.5, 1e9)
        return rumble + swish + crunch
    return loop_noise(3.0, make)


def cart_path():
    L = 3.0

    def make(sec):
        hum = lowpass(noise(sec), 220, 2) * 0.7 + bandpass(noise(sec), 400, 1700) * 0.18
        return hum
    x = loop_noise(L, make)
    # Expansion joints: front wheels, then the rear ones 0.25 s later, twice per loop.
    t = t_axis(L)
    for st in (0.4, 1.9):
        for k, a in ((0.0, 1.0), (0.25, 0.8)):
            x += (lowpass(noise(L), 500, 2) * env(L, 0.001, 0.02, st + k) * 1.4
                  + modes(L, [140], [0.025], [0.4], st + k) * a)
    return x


def cart_brake():
    s = 0.8
    t = t_axis(s)
    f = 2250 * (1 + 0.012 * np.sin(2 * np.pi * 6.5 * t)) * (1 - 0.04 * t)
    ph = np.cumsum(f) / SR
    shape = np.clip(t / 0.04, 0, 1) * np.clip((0.42 - t) / 0.18, 0, 1)
    squeal = (np.sin(2 * np.pi * ph) + 0.3 * np.sin(4 * np.pi * ph) + 0.1 * np.sin(6 * np.pi * ph)) * shape * 0.35
    squeal += bandpass(noise(s), 1800, 3200) * shape * 0.04
    ratchet = sum(click(s, 1500, 7000, 0.0015, st) * a + modes(s, [880], [0.01], [0.25 * a], st)
                  for st, a in ((0.46, 0.9), (0.52, 0.6)))
    return squeal + ratchet


def cart_seat():
    s = 0.9
    t = t_axis(s)
    out = np.zeros_like(t)
    # Stick-slip creak: a train of tiny pulses through a resonance.
    for st, dur, rate, fr in ((0.02, 0.18, 38, 620), (0.26, 0.12, 52, 760), (0.45, 0.1, 30, 540)):
        tr = np.zeros_like(t)
        k = st
        while k < st + dur:
            i = int(k * SR)
            if i < len(tr):
                tr[i] = rng.uniform(0.6, 1.0)
            k += 1.0 / (rate * rng.uniform(0.85, 1.15))
        out += bandpass(tr, fr * 0.8, fr * 1.3, 2) * 6.0 + bandpass(tr, fr * 2.4, fr * 3.0, 2) * 2.0
    thump = modes(s, [72, 150], [0.07, 0.03], [0.6, 0.2], 0.12) + lowpass(noise(s), 250, 2) * env(s, 0.004, 0.05, 0.12) * 0.6
    springs = modes(s, [410, 980], [0.12, 0.06], [0.05, 0.03], 0.13) * (1 + 0.5 * np.sin(2 * np.pi * 9 * t))
    rub = bandpass(noise(s), 700, 3000) * env(s, 0.05, 0.12, 0.0) * 0.06
    return out + thump + springs + rub


def cart_bump():
    s = 0.9
    thump = lowpass(noise(s), 400, 2) * env(s, 0.002, 0.04) * 1.3 + modes(s, [128, 260], [0.05, 0.02], [0.55, 0.15], drop=0.2)
    rattle = np.zeros(int(round(s * SR)))
    for k in range(11):
        st = 0.012 + rng.exponential(0.09)
        f = rng.uniform(2600, 5200)
        a = rng.uniform(0.25, 0.6) * np.exp(-st / 0.25)
        rattle += click(s, 2500, 9000, 0.0008, st) * a + modes(s, [f, f * 2.71], [rng.uniform(0.03, 0.07), 0.02], [0.3 * a, 0.12 * a], st)
    shell = modes(s, [340, 690], [0.03, 0.02], [0.15, 0.06])
    return outdoors(thump + rattle + shell, 0.5)


def cart_reverse():
    """The reversing beeper: a plain tone, on half the time. One second
    loop; 1100 Hz is a whole number of cycles in it, so it loops cleanly."""
    L = 1.0
    t = t_axis(L)
    gate = np.clip(np.minimum(t / 0.01, (0.42 - t) / 0.01), 0, 1)
    tone = np.sin(2 * np.pi * 1100 * t) + 0.25 * np.sin(2 * np.pi * 3300 * t)
    return tone * gate


def cart_horn():
    """Round 82: a small 12 V disc horn, as on a golf cart: a steel
    diaphragm buzzed by a contact breaker. The breaker gives a rich,
    slightly ragged pulse train near 410 Hz; the diaphragm and the horn's
    little bell ring at a few kHz on top. Two short presses, "meep-meep",
    the second a touch longer. Built from fixed numbers (no random draws),
    so adding it changes none of the other sounds."""
    s = 0.72
    t = t_axis(s)
    out = np.zeros_like(t)
    for st, dur in ((0.0, 0.15), (0.22, 0.24)):
        gate = np.clip((t - st) / 0.008, 0, 1) * np.clip((st + dur - t) / 0.02, 0, 1)
        # The pitch sags a little as the breaker's contacts warm up.
        f = 410.0 * (1.0 - 0.025 * np.clip((t - st) / dur, 0, 1)) * (1 + 0.004 * np.sin(2 * np.pi * 31 * t))
        ph = np.cumsum(f) / SR
        # Pulse train with a short duty cycle, softened: buzzy, not a pure tone.
        saw = (ph % 1.0)
        pulse = np.tanh(6.0 * (np.cos(2 * np.pi * ph) - 0.35)) + 0.2 * (saw - 0.5)
        out += pulse * gate
    body = bandpass(out, 300, 5200, 2)
    ring = bandpass(out, 2300, 3100, 2) * 1.6 + bandpass(out, 1150, 1500, 2) * 0.9
    tone = np.tanh(1.4 * (body * 0.8 + ring))
    return outdoors(lowpass(tone, 6500, 2), 0.6)


def main():
    save("strike_driver", strike_driver(), 0.93)
    save("strike_wood", strike_wood(), 0.9)
    save("strike_iron", strike_iron(), 0.9)
    save("strike_wedge", strike_wedge(), 0.9)
    save("strike_putt", strike_putt(), 0.6)
    save("strike_sand", strike_sand(), 0.85)
    save("strike_thin", strike_thin(), 0.75)
    save("strike_heavy", strike_heavy(), 0.75)
    save("turf_fairway", turf_fairway(), 0.6)
    save("turf_rough", turf_rough(), 0.55)
    save("land_fairway", land_fairway(), 0.55)
    save("land_rough", land_rough(), 0.45)
    save("land_bunker", land_bunker(), 0.55)
    save("land_path", land_path(), 0.6)
    save("tree_branch", tree_branch(), 0.7)
    save("cart_motor", cart_motor(), 0.6, fade=False)
    save("cart_grass", cart_grass(), 0.6, fade=False)
    save("cart_path", cart_path(), 0.6, fade=False)
    save("cart_reverse", cart_reverse(), 0.5, fade=False)
    save("cart_brake", cart_brake(), 0.55)
    save("cart_seat", cart_seat(), 0.55)
    save("cart_bump", cart_bump(), 0.7)
    save("cart_horn", cart_horn(), 0.6)
    print("sounds written to", os.path.abspath(OUT))


if __name__ == "__main__":
    main()
