"""Builds every sound of the game from nothing but arithmetic: no recordings, no samples.

    python tools/soundbuilder/build_sounds.py            # all of them, into data/sounds/
    python tools/soundbuilder/build_sounds.py rain wind  # only the groups named

The game loads the .wav files in data/sounds/ when it starts (a file of the same name in
mods/sounds/ wins), so a sound can be replaced without running this at all.
Needs numpy and scipy. The same seed always gives the same file.
"""
import os
import sys
import wave

import numpy as np
from scipy import signal
from scipy.special import expit

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "data", "sounds")
TAU = 2.0 * np.pi


# ---------------------------------------------------------------- tools
def db(x):
    return 10.0 ** (x / 20.0)


def rms(x):
    return float(np.sqrt(np.mean(np.square(x)) + 1e-20))


def save(name, x, level_db=-20.0, peak_db=None, sr=SR):
    """Writes data/sounds/<name>.wav, 16 bit. Loops are set to a loudness (level_db, RMS);
    one-off sounds to a peak (peak_db)."""
    x = np.asarray(x, dtype=np.float64)
    if peak_db is not None:
        x = x * (db(peak_db) / (np.max(np.abs(x)) + 1e-12))
    else:
        x = x * (db(level_db) / rms(x))
        top = np.max(np.abs(x))
        if top > 0.98:                       # rare peaks are rounded off, not clipped
            x = np.tanh(x / 0.98 * 1.2) / np.tanh(1.2) * 0.98 if top < 1.6 else x * (0.98 / top)
    rng = np.random.default_rng(7)
    dither = (rng.random(x.shape) - rng.random(x.shape)) / 32768.0
    pcm = np.clip(np.round((x + dither) * 32767.0), -32768, 32767).astype("<i2")
    os.makedirs(os.path.dirname(os.path.join(OUT, name)), exist_ok=True)
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as f:
        f.setnchannels(1 if pcm.ndim == 1 else pcm.shape[1])
        f.setsampwidth(2)
        f.setframerate(sr)
        f.writeframes(pcm.tobytes())
    print("  %-22s %6.2f s  %s" % (name, len(pcm) / sr, "stereo" if pcm.ndim == 2 else "mono"))


def freqs(n):
    return np.fft.rfftfreq(n, 1.0 / SR)


def shaped(n, rng, gain):
    """Noise whose spectrum follows gain(f). It repeats exactly after n samples, so it loops."""
    f = freqs(n)
    spec = (rng.normal(size=f.size) + 1j * rng.normal(size=f.size)) * gain(f)
    spec[0] = 0.0
    x = np.fft.irfft(spec, n)
    return x / rms(x)


def band(f, lo, hi, steep_lo=2.0, steep_hi=2.0):
    f = np.maximum(f, 1e-3)
    return 1.0 / np.sqrt(1.0 + (lo / f) ** (2.0 * steep_lo)) / np.sqrt(1.0 + (f / hi) ** (2.0 * steep_hi))


def bump(f, centre, width, gain_db):
    """A resonance: gain_db more at `centre`, falling away over `width` Hz."""
    return 1.0 + (db(gain_db) - 1.0) / (1.0 + ((f - centre) / width) ** 2)


def lfo(n, rng, slowest=1, fastest=6, power=1.0):
    """A slow wander between 0 and 1 that repeats after n samples."""
    t = np.arange(n) / n
    x = np.zeros(n)
    for k in range(slowest, fastest + 1):
        x += np.sin(TAU * (k * t + rng.random())) / k ** power * rng.uniform(0.5, 1.0)
    x -= x.min()
    return x / (x.max() + 1e-12)


def stereo(left, right, shared=0.0):
    """Two channels; `shared` of each is mixed into the other, which narrows the picture."""
    l = left + shared * right
    r = right + shared * left
    return np.stack([l, r], axis=1)


def env_ad(n, attack, decay, sr=SR):
    t = np.arange(n) / sr
    return np.minimum(t / max(attack, 1e-5), 1.0) * np.exp(-np.maximum(t - attack, 0.0) / decay)


def lowpass(x, fc, order=2):
    sos = signal.butter(order, min(fc, SR * 0.45), "low", fs=SR, output="sos")
    return signal.sosfilt(sos, x, axis=0)


def highpass(x, fc, order=2):
    sos = signal.butter(order, fc, "high", fs=SR, output="sos")
    return signal.sosfilt(sos, x, axis=0)


def bandpass(x, lo, hi, order=2):
    sos = signal.butter(order, [lo, min(hi, SR * 0.45)], "band", fs=SR, output="sos")
    return signal.sosfilt(sos, x, axis=0)


def add_wrapped(buf, grain, at, gain=1.0):
    """Adds a short sound into a loop; what runs past the end comes back in at the start."""
    n = len(buf)
    idx = (at + np.arange(len(grain))) % n
    np.add.at(buf, idx, grain * gain)


def fade_out(x, seconds):
    k = int(seconds * SR)
    w = np.ones(len(x))
    w[-k:] = np.cos(np.linspace(0.0, np.pi / 2.0, k)) ** 2
    return x * (w if x.ndim == 1 else w[:, None])


def pan(x, where):
    """where: -1 left .. 1 right, equal power."""
    a = (where + 1.0) * np.pi / 4.0
    return np.stack([x * np.cos(a), x * np.sin(a)], axis=1)


# ---------------------------------------------------------------- the car
ENGINE_RPMS = [900, 1300, 1800, 2500, 3400, 4500, 5800, 7000]


def engine(rpm, on, seed=1, raw=False):
    """A turbocharged four-cylinder at a steady speed, pulling (on) or coasting. Built from the
    harmonics of one engine cycle (two turns): every fourth is a firing and carries the note, the
    ones between are what makes cylinders differ. Exactly a whole number of cycles, so it loops."""
    f_cycle = rpm / 120.0
    # High revs are where a driver stays on one note for long, so those loops are longer.
    high = rpm >= 4500
    cycles = max(10, int(round(f_cycle * (4.0 if high else 1.5))))
    n = int(round(cycles / f_cycle * SR))
    f_cycle = cycles * SR / n
    rng = np.random.default_rng(100 + seed)
    phases = rng.uniform(0.0, TAU, 2000)            # the same for every speed, so loops cross-fade cleanly
    rough = np.random.default_rng(int(rpm) * 2 + int(on))
    spec = np.zeros(n // 2 + 1, dtype=complex)
    idle = float(np.clip((1500.0 - rpm) / 600.0, 0.0, 1.0))
    k = 1
    while k * f_cycle < 9000.0:
        f = k * f_cycle
        if k % 4 == 0:
            w = 1.0
        elif k % 2 == 0:
            w = (0.20 if on else 0.30) * (1.0 + idle)
        else:
            w = (0.10 if on else 0.17) * (1.0 + 1.5 * idle)
        order = k / 4.0
        # What the exhaust and the intake make of the pulses.
        tilt = (1.0 + (f / 260.0) ** 2) ** (-0.5 * (0.62 if on else 0.95))
        shape = tilt * bump(f, 130.0, 45.0, 7.0) * bump(f, 410.0, 90.0, 5.0) * bump(f, 930.0, 200.0, 5.0 if on else 2.0)
        if on:
            shape *= bump(f, 1900.0, 500.0, 7.0) * bump(f, 3300.0, 700.0, 3.0)
        shape *= 1.0 / np.sqrt(1.0 + (38.0 / f) ** 4)
        a = w * shape / order ** 0.35
        b = k * cycles
        spec[b] += a * np.exp(1j * phases[k])
        # No two cycles are alike: a little of each harmonic is smeared to either side of it.
        # At high revs quickly and slightly, spread over 4 to 14 Hz: slower, it is heard as the note
        # swelling and sinking, over and over as the loop comes round.
        if high:
            js = [s * j for j in range(16, 57) for s in (-1, 1)]
            smear = [0.016 if on else 0.023] * len(js)
        else:
            js = (-3, -2, -1, 1, 2, 3)
            smear = [(0.16 if on else 0.24) / abs(j) for j in js]
        for j, much in zip(js, smear):
            if 0 < b + j < spec.size:
                spec[b + j] += a * much * (rough.normal() + 1j * rough.normal())
        k += 1
    x = np.fft.irfft(spec, n)
    x /= rms(x)
    # Combustion and intake roar: noise that comes and goes with every firing.
    t = np.arange(n) / n
    pulse = (0.5 + 0.5 * np.cos(TAU * 4.0 * cycles * t + phases[4])) ** 3
    hiss = shaped(n, rough, lambda f: band(f, 350.0, 4200.0, 1.5, 1.2) * bump(f, 1500.0, 500.0, 4.0))
    x += hiss * pulse * (0.42 if on else 0.16) * (0.6 + 0.4 * rpm / 7000.0)
    # Valve gear: a fine tick twice a turn.
    tick = (0.5 + 0.5 * np.cos(TAU * 8.0 * cycles * t)) ** 12
    x += shaped(n, rough, lambda f: band(f, 2500.0, 7000.0, 2.0, 2.0)) * tick * 0.10
    x = np.tanh(x * (0.55 if on else 0.35)) / (0.55 if on else 0.35)     # a little grit when pulling
    return x


def limiter(rpm):
    """The engine held against its rev limiter: the ignition cut for a cycle or two in every three
    to six, about twelve times a second, with a small bark as it catches again. Never evenly: a
    steady beat is heard as a very short loop."""
    on, off = engine(rpm, True), engine(rpm, False)
    n = len(on)
    cycle = n / round(n / SR * rpm / 120.0)
    rng = np.random.default_rng(21)
    fire = np.ones(n)
    bark = np.zeros(n)
    t = np.arange(n)
    whole = int(round(n / cycle))
    at = 0
    while whole - at >= 3:
        gap = int(rng.integers(3, 7))
        if whole - at - gap < 3:
            gap = whole - at                        # the last one ends where the loop does
        back = (at + gap - rng.uniform(0.2, 0.5)) * cycle
        cut = back - cycle * rng.uniform(0.9, 1.9)
        at += gap
        edge = SR * 0.003
        fire -= expit((t - cut) / edge) - expit((t - back) / (edge * 0.5))
        since = (t - back) / SR
        bark += np.where(since > 0.0, np.exp(-np.maximum(since, 0.0) / 0.012), 0.0) * rng.uniform(0.2, 0.5)
    return on * fire * (1.0 + bark) + off * (1.0 - fire) * db(-7.0)


# ---------------------------------------------------------------- the other cars' engines
class Voice:
    """What makes one engine sound unlike another. `fires`: firings in an engine cycle (two turns). `half`,
    `pair`, `odd`: how strong the harmonics between the firings are against them, for the beat of each bank,
    of pairs of cylinders, and of single ones. `tilt`: where the exhaust starts to swallow high notes, and how
    steeply, pulling and coasting. `ring`: resonances (Hz, width, dB pulling, dB coasting). `hiss`: intake
    roar (loudness pulling, coasting, lowest and highest Hz). `tick`: valve gear. `grit`: how hard it is
    driven when pulling. `whine`: notes that go with the revs (harmonic of the cycle, loudness, blur)."""

    def __init__(self, name, seed, fires, redline, half=0.0, pair=0.2, odd=0.1, tilt=(260.0, 0.62, 0.95), ring=(),
                 hiss=(0.42, 0.16, 350.0, 4200.0), tick=0.10, grit=0.55, whine=()):
        self.__dict__.update(locals())


VOICES = [
    # A plain eight-valve four: soft, round, with its tappets to be heard.
    Voice("four", 11, 4, 6200, pair=0.16, odd=0.07, tilt=(210.0, 0.80, 1.10), hiss=(0.26, 0.12, 300.0, 2600.0), tick=0.15, grit=0.38,
          ring=[(105.0, 40.0, 7.0, 7.0), (330.0, 90.0, 4.0, 4.0), (760.0, 180.0, 3.0, 1.0), (1500.0, 400.0, 3.0, 0.0)]),
    # Sixteen valves: thinner below, a hard rasp from the intake above 4000.
    Voice("sixteen", 12, 4, 7200, pair=0.20, odd=0.06, tilt=(420.0, 0.62, 0.95), hiss=(0.46, 0.14, 800.0, 5600.0), tick=0.13, grit=0.55,
          ring=[(230.0, 60.0, 5.0, 6.0), (460.0, 90.0, -5.0, -3.0), (980.0, 200.0, 9.0, 4.0), (2450.0, 600.0, 11.0, 3.0)]),
    # A small turbo four with a narrow pipe: buzzy, uneven, coarse.
    Voice("small_turbo", 13, 4, 6500, pair=0.34, odd=0.22, tilt=(230.0, 0.60, 0.90), hiss=(0.48, 0.18, 400.0, 3800.0), tick=0.10, grit=0.80,
          ring=[(178.0, 45.0, 8.0, 7.0), (610.0, 110.0, 6.0, 5.0), (1050.0, 180.0, 4.0, 1.0), (2100.0, 500.0, 5.0, 0.0)]),
    # A racing four with a throttle for each cylinder: open, hollow bark that hardens with the revs.
    Voice("race_four", 14, 4, 7250, pair=0.42, odd=0.13, tilt=(420.0, 0.55, 0.88), hiss=(0.52, 0.15, 500.0, 4800.0), tick=0.12, grit=0.85,
          ring=[(140.0, 45.0, 4.0, 6.0), (300.0, 70.0, 8.0, 5.0), (640.0, 130.0, 9.0, 4.0), (1420.0, 260.0, 6.0, 1.0), (2900.0, 600.0, 4.0, 0.0)]),
    # An air-cooled flat six behind the driver: six even firings with a growl half as fast from each bank, the
    # cooling fan over it, and the chains.
    Voice("flat_six", 15, 6, 6800, half=0.42, pair=0.12, odd=0.09, tilt=(300.0, 0.66, 0.90), hiss=(0.40, 0.22, 300.0, 3600.0), tick=0.20, grit=0.60,
          ring=[(120.0, 40.0, 7.0, 7.0), (255.0, 60.0, 4.0, 4.0), (560.0, 120.0, 5.0, 3.0), (1250.0, 300.0, 4.0, 1.0)],
          whine=[(40, 0.085, 0.004), (80, 0.030, 0.004)]),
    # A flat-crank V8 with two turbos: two fours, half a beat apart. Hard, dense, high.
    Voice("flat_v8", 16, 8, 7750, half=0.62, pair=0.17, odd=0.07, tilt=(480.0, 0.56, 0.88), hiss=(0.46, 0.16, 450.0, 5200.0), tick=0.12, grit=0.90,
          ring=[(130.0, 45.0, 4.0, 5.0), (380.0, 90.0, 6.0, 4.0), (820.0, 170.0, 7.0, 3.0), (1700.0, 380.0, 7.0, 2.0), (3300.0, 700.0, 4.0, 0.0)]),
]


def engine_of(v, rpm, on):
    """engine() for any other engine. A whole number of cycles again, and the same phases at every speed."""
    f_cycle = rpm / 120.0
    high = rpm >= 4500
    cycles = max(10, int(round(f_cycle * (4.0 if high else 2.0))))
    n = int(round(cycles / f_cycle * SR))
    f_cycle = cycles * SR / n
    phases = np.random.default_rng(500 + v.seed).uniform(0.0, TAU, 2000)
    rough = np.random.default_rng(int(rpm) * 2 + int(on) + 10000 * v.seed)
    spec = np.zeros(n // 2 + 1, dtype=complex)
    idle = float(np.clip((1500.0 - rpm) / 600.0, 0.0, 1.0))
    if high:
        js = np.array([s * j for j in range(16, 57) for s in (-1, 1)])
        smear = np.full(len(js), 0.016 if on else 0.023)
    else:
        js = np.array([-3, -2, -1, 1, 2, 3])
        smear = (0.13 if on else 0.20) / np.abs(js)
    k = 1
    while k * f_cycle < 10000.0:
        f = k * f_cycle
        if k % v.fires == 0:
            w = 1.0
        elif v.half > 0.0 and k % (v.fires // 2) == 0:
            w = v.half * (1.0 + 0.4 * idle)
        elif k % 2 == 0:
            w = v.pair * (1.0 if on else 1.4) * (1.0 + idle)
        else:
            w = v.odd * (1.0 if on else 1.6) * (1.0 + 1.5 * idle)
        shape = (1.0 + (f / v.tilt[0]) ** 2) ** (-0.5 * v.tilt[1 if on else 2])
        for centre, width, pull, coast in v.ring:
            shape *= bump(f, centre, width, pull if on else coast)
        shape /= np.sqrt(1.0 + (38.0 / f) ** 4)
        a = w * shape / (k / v.fires) ** 0.35
        b = k * cycles
        if b < spec.size:
            spec[b] += a * np.exp(1j * phases[k])
        at = b + js
        ok = (at > 0) & (at < spec.size)
        spec[at[ok]] += a * smear[ok] * (rough.normal(size=ok.sum()) + 1j * rough.normal(size=ok.sum()))
        k += 1
    x = np.fft.irfft(spec, n)
    x /= rms(x)
    t = np.arange(n) / n
    pulse = (0.5 + 0.5 * np.cos(TAU * v.fires * cycles * t + phases[v.fires])) ** 3
    x += shaped(n, rough, lambda f: band(f, v.hiss[2], v.hiss[3], 1.5, 1.2) * bump(f, 1500.0, 500.0, 4.0)) * pulse * v.hiss[0 if on else 1] * (0.6 + 0.4 * rpm / 7000.0)
    tick = (0.5 + 0.5 * np.cos(TAU * 2.0 * v.fires * cycles * t)) ** 12
    x += shaped(n, rough, lambda f: band(f, 2500.0, 7000.0, 2.0, 2.0)) * tick * v.tick
    for k, much, blur in v.whine:
        f = k * f_cycle
        if f < 10000.0:
            x += shaped(n, rough, lambda g: np.exp(-0.5 * ((g - f) / (f * blur + 3.0)) ** 2)) * much * (0.4 + 0.8 * rpm / v.redline)
    grit = v.grit if on else 0.35
    return no_spikes(np.tanh(x * grit) / grit)


def no_spikes(x):
    """Takes the tops off single sharp points in the hiss, which would be heard as a tick once in every
    round of the loop."""
    n = len(x)
    f = np.fft.rfftfreq(n, 1.0 / SR)
    high = np.fft.irfft(np.fft.rfft(x) * expit((f - 8000.0) / 250.0), n)
    around = np.exp(-0.5 * (f / 12.0) ** 2)
    most = 5.0 * np.sqrt(np.maximum(np.fft.irfft(np.fft.rfft(high * high) * around, n), 1e-12))
    return x - high + np.clip(high, -most, most)


def motors(on):
    """The electric car at 6000 turns of its motors: gears and windings, front and rear each with its own
    notes, over a hum. The notes waver a little, so that nothing repeats while a speed is held."""
    n = SR * 7
    rng = np.random.default_rng(310 + int(on))
    t = np.arange(n) / SR
    turn = 100.0
    #        notes per turn, loudness
    pull = [(4.0, 0.60), (8.0, 0.34), (19.0, 1.00), (21.37, 0.62), (38.0, 0.30), (42.74, 0.16), (57.0, 0.08)]
    hold = [(3.0, 0.50), (6.0, 0.30), (16.0, 0.85), (17.81, 0.70), (32.0, 0.20), (48.0, 0.06)]
    x = np.zeros(n)
    for per_turn, much in (pull if on else hold):
        whole = round(per_turn * turn * n / SR) * SR / n
        waver = shaped(n, rng, lambda f: band(f, 2.0, 11.0, 2.0, 2.0)) * 0.55
        swell = 1.0 + 0.10 * shaped(n, rng, lambda f: band(f, 6.0, 24.0, 2.0, 2.0))
        x += much * swell * np.sin(TAU * whole * t + waver + rng.uniform(0.0, TAU))
    x /= rms(x)
    x += shaped(n, rng, lambda f: band(f, 90.0, 900.0, 1.5, 1.2) * bump(f, 210.0, 90.0, 5.0)) * (0.40 if on else 0.30)
    x += shaped(n, rng, lambda f: band(f, 1200.0, 5000.0, 1.5, 1.5)) * (0.12 if on else 0.08)
    return x


def limiter_of(rpm, on, off):
    """limiter() for any engine."""
    n = len(on)
    cycle = n / round(n / SR * rpm / 120.0)
    rng = np.random.default_rng(int(rpm))
    fire, bark, t = np.ones(n), np.zeros(n), np.arange(n)
    whole = int(round(n / cycle))
    at = 0
    while whole - at >= 3:
        gap = int(rng.integers(3, 7))
        if whole - at - gap < 3:
            gap = whole - at
        back = (at + gap - rng.uniform(0.2, 0.5)) * cycle
        cut = back - cycle * rng.uniform(0.9, 1.9)
        at += gap
        edge = SR * 0.003
        fire -= expit((t - cut) / edge) - expit((t - back) / (edge * 0.5))
        since = (t - back) / SR
        bark += np.where(since > 0.0, np.exp(-np.maximum(since, 0.0) / 0.012), 0.0) * rng.uniform(0.2, 0.5)
    return on * fire * (1.0 + bark) + off * (1.0 - fire) * db(-7.0)


def build_engines():
    for v in VOICES:
        save("engines/" + v.name + "/engine_limiter", limiter_of(v.redline, engine_of(v, v.redline, True), engine_of(v, v.redline, False)), level_db=-21.0)
        for rpm in ENGINE_RPMS:
            save("engines/" + v.name + "/engine_on_%d" % rpm, engine_of(v, rpm, True))
            save("engines/" + v.name + "/engine_off_%d" % rpm, engine_of(v, rpm, False))
    save("engines/motors/engine_on_6000", motors(True))
    save("engines/motors/engine_off_6000", motors(False))


def build_car():
    save("engine_limiter", limiter(6600), level_db=-21.0)
    for rpm in ENGINE_RPMS:
        save("engine_on_%d" % rpm, engine(rpm, True))
        save("engine_off_%d" % rpm, engine(rpm, False))

    rng = np.random.default_rng(11)
    n = SR * 3
    # Turbo: a thin whistle with air rushing round it.
    def whistle(f):
        g = np.zeros_like(f)
        for centre, width, level in [(5200.0, 35.0, 0.0), (10400.0, 80.0, -14.0), (3470.0, 50.0, -16.0)]:
            g += db(level) * np.exp(-0.5 * ((f - centre) / width) ** 2)
        return g + db(-27.0) * band(f, 2500.0, 11000.0, 2.0, 1.5)
    save("turbo", shaped(n, rng, whistle) * (0.8 + 0.2 * lfo(n, rng, 2, 9)))

    # The waste air let go when the throttle shuts: a sigh that flutters.
    m = int(SR * 0.6)
    t = np.arange(m) / SR
    air = bandpass(rng.normal(size=m), 1300.0, 7500.0)
    flutter = 1.0 - 0.75 * np.exp(-t / 0.22) * (0.5 + 0.5 * np.cos(TAU * (31.0 - 14.0 * t) * t)) ** 2
    save("blowoff", air * env_ad(m, 0.006, 0.16) * flutter, peak_db=-3.0)

    # Gear change: a dull knock in the driveline and a click of the lever.
    m = int(SR * 0.22)
    t = np.arange(m) / SR
    knock = np.sin(TAU * (150.0 * t - 180.0 * t * t)) * np.exp(-t / 0.030)
    click = bandpass(rng.normal(size=m), 1500.0, 5000.0) * np.exp(-t / 0.004) * 0.5
    late = np.roll(bandpass(rng.normal(size=m), 600.0, 2500.0) * np.exp(-t / 0.008), int(0.045 * SR)) * 0.25
    late[: int(0.045 * SR)] = 0.0
    save("shift", knock + click + late, peak_db=-6.0)

    # Unburnt fuel going off in the exhaust on the overrun.
    for k in range(3):
        r = np.random.default_rng(40 + k)
        m = int(SR * 0.35)
        t = np.arange(m) / SR
        bang = lowpass(r.normal(size=m), 900.0 + 500.0 * k) * env_ad(m, 0.0015, 0.035 + 0.01 * k)
        boom = np.sin(TAU * (95.0 - 60.0 * t) * t) * np.exp(-t / 0.06)
        pipe = bandpass(r.normal(size=m), 250.0, 700.0) * np.exp(-t / 0.09) * 0.3
        save("backfire_%d" % (k + 1), bang * 1.4 + boom * 0.8 + pipe, peak_db=-3.0)

    # Tyres rolling on dry asphalt: a roar that sits near 1 kHz, with a rumble under it.
    n = SR * 4
    roar = shaped(n, rng, lambda f: band(f, 70.0, 1500.0, 1.5, 1.6) * bump(f, 880.0, 260.0, 7.0) * bump(f, 110.0, 50.0, 5.0))
    save("tyre_roll", roar * (0.85 + 0.15 * lfo(n, rng, 3, 14)))

    # On a wet road: water torn off the tread, a broad hiss with a slap of spray in it.
    wet = shaped(n, rng, lambda f: band(f, 900.0, 6500.0, 1.5, 1.4) * bump(f, 3200.0, 1500.0, 4.0))
    low = shaped(n, rng, lambda f: band(f, 150.0, 900.0, 1.5, 1.5)) * 0.35
    save("tyre_wet", (wet + low) * (0.8 + 0.2 * lfo(n, rng, 4, 20)))

    # A tyre sliding sideways sings: a narrow, unsteady note with its overtones and some scrub.
    def squeal(f0, width, scrub_db):
        def g(f):
            out = np.zeros_like(f)
            for mult, level in [(1.0, 0.0), (2.0, -7.0), (3.0, -13.0), (4.01, -19.0), (0.63, -12.0), (1.27, -15.0)]:
                out += db(level) * np.exp(-0.5 * ((f - f0 * mult) / (width * mult ** 0.5)) ** 2)
            return out + db(scrub_db) * band(f, 500.0, 5000.0, 1.5, 1.5)
        return g
    n = SR * 3
    save("tyre_squeal", shaped(n, rng, squeal(1180.0, 16.0, -24.0)))
    # Locked or spinning: lower, rougher, more rubber than note.
    save("tyre_skid", shaped(n, rng, squeal(760.0, 55.0, -13.0)))
    # Off the road: stones and dirt under the tyres.
    n = SR * 4
    gravel = np.zeros(n)
    for i in range(1700):
        m = int(rng.uniform(0.003, 0.02) * SR)
        g = rng.normal(size=m) * np.exp(-np.arange(m) / (m * 0.3))
        g = bandpass(np.pad(g, (0, 200)), rng.uniform(300.0, 1500.0), rng.uniform(2500.0, 7000.0), 1)
        add_wrapped(gravel, g, rng.integers(n), rng.uniform(0.2, 1.0) ** 2)
    gravel += shaped(n, rng, lambda f: band(f, 60.0, 600.0, 1.5, 1.5)) * rms(gravel) * 1.2
    save("tyre_loose", gravel)

    # Air past the car.
    n = SR * 5
    air = shaped(n, rng, lambda f: band(f, 120.0, 2600.0, 1.2, 1.3) * bump(f, 520.0, 300.0, 3.0))
    save("air_rush", air * (0.75 + 0.25 * lfo(n, rng, 2, 11, 0.7)))

    # Landing, or a wheel dropping into a hole.
    m = int(SR * 0.45)
    t = np.arange(m) / SR
    thud = np.sin(TAU * (78.0 * t - 55.0 * t * t)) * np.exp(-t / 0.07)
    body = bandpass(rng.normal(size=m), 90.0, 650.0, 1) * np.exp(-t / 0.05) * 3.0
    rattle = bandpass(rng.normal(size=m), 900.0, 3200.0) * np.exp(-t / 0.03) * (0.5 + 0.5 * np.sin(TAU * 47.0 * t)) * 0.18
    save("thump", thud + body + rattle, peak_db=-3.0)

    # Bodywork dragged along something hard.
    n = SR * 2
    def scrape(f):
        g = band(f, 500.0, 6000.0, 1.5, 1.2) * 0.5
        for centre, width in [(730.0, 30.0), (1180.0, 40.0), (2140.0, 60.0), (3350.0, 90.0), (4870.0, 120.0)]:
            g = g + 1.6 * np.exp(-0.5 * ((f - centre) / width) ** 2)
        return g
    grind = shaped(n, rng, scrape)
    chatter = 0.35 + 0.65 * lfo(n, rng, 20, 90, 0.3)
    save("scrape", grind * chatter)

    # Crashes: a thump, crumpling metal, ringing panels and bits falling. Three, so two in a row differ.
    for k in range(3):
        r = np.random.default_rng(60 + k)
        m = int(SR * 1.3)
        t = np.arange(m) / SR
        out = np.sin(TAU * (88.0 * t - 60.0 * t * t)) * np.exp(-t / 0.06) * 1.1
        out += lowpass(r.normal(size=m), 500.0) * env_ad(m, 0.002, 0.07) * 1.6
        crumple = np.zeros(m)
        for i in range(36):
            at = int(abs(r.normal()) * 0.11 * SR)
            ln = int(r.uniform(0.01, 0.07) * SR)
            g = bandpass(np.pad(r.normal(size=ln) * np.exp(-np.arange(ln) / (ln * 0.35)), (0, 300)), r.uniform(250.0, 900.0), r.uniform(2500.0, 8000.0), 1)
            if at + len(g) < m:
                crumple[at:at + len(g)] += g * r.uniform(0.3, 1.0)
        out += crumple * 0.75
        for i in range(7):
            fr = r.uniform(300.0, 3800.0)
            start = int(r.uniform(0.0, 0.05) * SR)
            ring = np.sin(TAU * fr * t + r.uniform(0, TAU)) * np.exp(-t / r.uniform(0.04, 0.22)) * r.uniform(0.05, 0.16)
            out[start:] += ring[: m - start]
        for i in range(14):                      # bits of trim landing
            at = int(r.uniform(0.15, 0.9) * SR)
            ln = int(0.03 * SR)
            g = np.sin(TAU * r.uniform(1800.0, 6000.0) * np.arange(ln) / SR) * np.exp(-np.arange(ln) / (ln * 0.2))
            out[at:at + ln] += g * r.uniform(0.02, 0.07)
        save("crash_%d" % (k + 1), fade_out(out, 0.2), peak_db=-1.0)

    # Glass.
    r = np.random.default_rng(70)
    m = int(SR * 1.1)
    out = np.zeros(m)
    t = np.arange(m) / SR
    for i in range(70):
        start = int(r.random() * r.random() * SR * 0.6)
        ln = int(SR * 0.3)
        tt = np.arange(ln) / SR
        g = np.sin(TAU * r.uniform(2400.0, 9000.0) * tt) * np.exp(-tt * r.uniform(22.0, 70.0)) * r.uniform(0.04, 0.16)
        end = min(start + ln, m)
        out[start:end] += g[: end - start]
    out += highpass(r.normal(size=m), 3000.0) * np.exp(-t * 14.0) * 0.25
    save("glass", fade_out(out, 0.1), peak_db=-3.0)

    # Another car going by, heard from outside: its engine far back in the mix, tyres and air in front.
    eng = engine(2500, True, seed=5)
    n = len(eng)
    r = np.random.default_rng(80)
    road = shaped(n, r, lambda f: band(f, 90.0, 2200.0, 1.5, 1.4) * bump(f, 900.0, 300.0, 6.0))
    save("traffic_car", lowpass(np.tile(eng, 2), 1400.0)[n:] * 0.55 + road)

    # Horn: two notes a third apart, reedy. A tap, the usual one, and a long one.
    for name, seconds in (("horn_tap", 0.2), ("horn", 0.7), ("horn_long", 1.7)):
        m = int(SR * seconds)
        t = np.arange(m) / SR
        out = np.zeros(m)
        for f0 in (415.0, 523.0):
            for h in range(1, 14):
                out += np.sin(TAU * f0 * h * t + h) / h ** 0.9 * bump(np.array([f0 * h]), 2400.0, 900.0, 8.0)[0]
        edge = np.minimum(t / 0.012, 1.0) * np.minimum((t[-1] - t) / 0.05, 1.0)
        save(name, out * edge, peak_db=-6.0)


# ---------------------------------------------------------------- weather
def drop_grains(rng, count):
    """Single raindrops landing close by: on the road (a tick), in water (a plip), on the car (a tap)."""
    grains = []
    for i in range(count):
        kind = rng.random()
        if kind < 0.55:
            m = int(rng.uniform(0.002, 0.006) * SR)
            g = rng.normal(size=m + 80) * np.exp(-np.arange(m + 80) / (m * 0.3))
            g = highpass(g, rng.uniform(1500.0, 4500.0), 1)
        elif kind < 0.8:
            m = int(rng.uniform(0.012, 0.03) * SR)
            t = np.arange(m) / SR
            f0 = rng.uniform(700.0, 1800.0)
            g = np.sin(TAU * (f0 * t + f0 * rng.uniform(15.0, 40.0) * t * t)) * np.exp(-t / (m / SR * 0.3)) * 0.8
        else:
            m = int(rng.uniform(0.02, 0.05) * SR)
            t = np.arange(m) / SR
            g = np.sin(TAU * rng.uniform(260.0, 900.0) * t) * np.exp(-t / rng.uniform(0.006, 0.018)) * 0.7
            g[: 60] += rng.normal(size=60) * np.exp(-np.arange(60) / 15.0) * 0.6
        grains.append(g)
    return grains


def rain_drops(seed, per_second, seconds=7):
    rng = np.random.default_rng(seed)
    n = SR * seconds
    grains = drop_grains(rng, 120)
    left = np.zeros(n)
    right = np.zeros(n)
    for i in range(int(per_second * seconds)):
        g = grains[rng.integers(len(grains))]
        loud = rng.uniform(0.08, 1.0) ** 2.2
        where = rng.uniform(-1.0, 1.0)
        a = (where + 1.0) * np.pi / 4.0
        at = rng.integers(n)
        add_wrapped(left, g, at, loud * np.cos(a))
        add_wrapped(right, g, at, loud * np.sin(a))
    return np.stack([left, right], axis=1)


def build_rain():
    rng = np.random.default_rng(21)
    n = SR * 7
    # The rain as a whole: countless drops too far off to tell apart. Broad, brightest between
    # 2 and 6 kHz, with little below a few hundred hertz (that is traffic and wind, not rain).
    def bed(f):
        return band(f, 420.0, 6000.0, 1.4, 1.4) * bump(f, 3000.0, 1800.0, 3.5)
    l = shaped(n, rng, bed) * (0.9 + 0.1 * lfo(n, rng, 2, 9))
    r = shaped(n, rng, bed) * (0.9 + 0.1 * lfo(n, rng, 2, 9))
    save("rain_bed", stereo(l, r, 0.25))
    # Heavy rain also drums: on the ground, the road, the car. Lower and fuller.
    def drum(f):
        return band(f, 110.0, 2600.0, 1.3, 1.1) * bump(f, 420.0, 250.0, 4.0)
    l = shaped(n, rng, drum) * (0.85 + 0.15 * lfo(n, rng, 3, 14))
    r = shaped(n, rng, drum) * (0.85 + 0.15 * lfo(n, rng, 3, 14))
    save("rain_drum", stereo(l, r, 0.3))
    save("rain_drops_light", rain_drops(31, 26.0))
    save("rain_drops_heavy", rain_drops(32, 230.0))


def narrow_wander(n, rng, centre, width, wander, cycles):
    """A whistling note: a narrow band of noise whose pitch drifts up and down (and comes back to
    where it started when the loop does)."""
    f = freqs(n)
    base = shaped(n, rng, lambda ff: np.exp(-0.5 * (ff / width) ** 2) + 1e-9)        # slow, around 0 Hz
    base_q = shaped(n, rng, lambda ff: np.exp(-0.5 * (ff / width) ** 2) + 1e-9)
    t = np.arange(n) / n
    drift = np.zeros(n)
    for k in range(1, cycles + 1):
        drift += np.sin(TAU * (k * t + rng.random())) / k * rng.uniform(0.4, 1.0)
    drift /= np.max(np.abs(drift)) + 1e-12
    # A whole number of turns over the loop keeps the join silent.
    turns = round(centre * n / SR)
    phase = TAU * turns * t + TAU * centre * wander * np.cumsum(drift) / SR
    return base * np.cos(phase) - base_q * np.sin(phase)


def build_wind():
    rng = np.random.default_rng(41)
    n = SR * 10
    # The body of the wind: air against the land and the car. Six bands from a rumble to a rush,
    # each swelling and fading on its own, so the colour of the sound never stands still.
    def wind_body(seed):
        r = np.random.default_rng(seed)
        out = np.zeros(n)
        for centre, level in [(55.0, 0.0), (110.0, -1.0), (210.0, -3.0), (380.0, -6.0), (700.0, -10.0), (1300.0, -15.0), (2600.0, -22.0)]:
            part = shaped(n, r, lambda f, c=centre: np.exp(-0.5 * (np.log2(np.maximum(f, 1.0) / c) / 0.55) ** 2))
            out += part * db(level) * (0.35 + 0.65 * lfo(n, r, 1, 7, 0.8))
        return out
    save("wind_low", stereo(wind_body(42), wind_body(43), 0.35))
    # What a gale adds: it howls in wires, rails and the gaps of the car. Notes that slide about.
    def howl(seed):
        r = np.random.default_rng(seed)
        out = np.zeros(n)
        for centre, width, wander, level in [(310.0, 22.0, 0.22, 0.0), (470.0, 28.0, 0.25, -2.0), (735.0, 36.0, 0.22, -5.0), (1180.0, 50.0, 0.2, -9.0), (1820.0, 70.0, 0.18, -14.0)]:
            c = centre * r.uniform(0.94, 1.06)
            note = narrow_wander(n, r, c, width, wander, 9)
            out += note / rms(note) * db(level) * lfo(n, r, 1, 8, 0.7) ** 2.4
        out += shaped(n, r, lambda f: band(f, 250.0, 3000.0, 1.5, 1.2)) * rms(out) * 0.45 * (0.5 + 0.5 * lfo(n, r, 1, 6))
        return out
    save("wind_howl", stereo(howl(44), howl(45), 0.2))


def thunder(seed, away, seconds):
    """Thunder the way it happens: a stroke of lightning is a crooked line several kilometres long,
    every metre of which goes off with a bang at the same instant. The ear gets the nearest part
    first and loudest (the crack), then the rest, later and fainter the further off it is (the
    roll), and air swallows the high notes of whatever has come a long way. Hills send it back."""
    rng = np.random.default_rng(seed)
    step = 4.0
    pts = []
    energy = []
    # From the ground up to the cloud, wandering.
    p = np.array([away, 0.0, 0.0])
    heading = np.array([0.0, 1.0, 0.0])
    lean = rng.normal(size=3) * 0.5
    while p[1] < rng.uniform(1300.0, 1700.0):
        if rng.random() < 0.02:
            lean = rng.normal(size=3) * 0.7
        d = heading + lean + rng.normal(size=3) * 0.9
        d[1] = abs(d[1]) * 0.6 + 0.35
        p = p + d / np.linalg.norm(d) * step
        pts.append(p.copy())
        energy.append(rng.lognormal(0.0, 0.5))
    # Then along inside the cloud, in two or three arms.
    top = p.copy()
    for arm in range(rng.integers(2, 4)):
        p = top.copy()
        way = rng.normal(size=3)
        way[1] = 0.0
        way /= np.linalg.norm(way)
        lean = rng.normal(size=3) * 0.4
        for i in range(int(rng.uniform(2500.0, 6500.0) / step)):
            if rng.random() < 0.01:
                lean = rng.normal(size=3) * 0.6
            d = way + lean * 0.6 + rng.normal(size=3) * 0.8
            d[1] *= 0.25
            p = p + d / np.linalg.norm(d) * step
            pts.append(p.copy())
            energy.append(rng.lognormal(0.0, 0.6) * 0.55 * np.exp(-i * step / 2600.0))
    pts = np.array(pts)
    energy = np.array(energy)
    dist = np.linalg.norm(pts, axis=1)
    first = dist.min()
    when = (dist - first) / 343.0 + 0.03
    amp = energy / dist * first
    n = int(seconds * SR)
    keep = when < seconds - 0.5
    out = np.zeros(n)
    # Air and distance take the top off: the sound is put together from shells of distance, each
    # with its own ceiling.
    edges = np.geomspace(max(first, 200.0), dist.max() + 1.0, 9)
    for i in range(len(edges) - 1):
        sel = keep & (dist >= edges[i]) & (dist < edges[i + 1]) if i > 0 else keep & (dist < edges[1])
        if not np.any(sel):
            continue
        hits = np.zeros(n)
        # Every bit pushes the air the same way, so the stretches of the stroke that lie square to
        # the ear arrive together and add up to a clap; the rest strings out into the roll.
        np.add.at(hits, (when[sel] * SR).astype(int), amp[sel])
        mid = np.sqrt(edges[i] * edges[i + 1])
        ceiling = float(np.clip(9000.0 * (700.0 / mid) ** 1.25, 160.0, 12000.0))
        # Each bit of the stroke gives one sharp push and pull of the air.
        # Each bit of the stroke gives a sharp push and pull of the air (the crack and tearing of
        # a close stroke) and a slower, heavier one (the boom that carries for miles).
        shell = np.zeros(n)
        for width, level in [(0.00007 + 0.00010 * mid / 1000.0, 1.0), (0.0011 + 0.0003 * mid / 1000.0, 0.45), (0.0034, 0.22)]:
            tt = np.arange(-int(5 * width * SR) - 1, int(5 * width * SR) + 2) / SR
            push = -tt / width * np.exp(-0.5 * (tt / width) ** 2)
            shell += signal.fftconvolve(hits, push, mode="same") * level
        out += lowpass(shell, ceiling, 2)
    # The bangs along the stroke are not all alike: the roll swells and sinks.
    out = highpass(out, 28.0, 2)
    # Echoes from the hills and the cloud: later, duller copies that keep it rolling.
    tail_n = int(4.0 * SR)
    tt = np.arange(tail_n) / SR
    echo_top = float(np.clip(2600.0 * (900.0 / away) ** 0.9, 300.0, 2600.0))
    wet = []
    for ch in range(2):
        tail = rng.normal(size=tail_n) * np.exp(-tt / 1.1) * (tt > 0.12)
        sparse = (rng.random(tail_n) < 0.003) * rng.normal(size=tail_n) * np.exp(-tt / 0.8) * 16.0
        tail = lowpass(tail + sparse, echo_top, 1)
        tail /= np.sqrt(np.sum(tail ** 2))
        wet.append(signal.fftconvolve(out, tail, mode="full")[:n])
    mix = 0.22 + 0.2 * min(away / 6000.0, 1.0)
    both = np.stack([out + wet[0] * mix, out + wet[1] * mix], axis=1)
    return fade_out(both, 1.5)


def build_thunder():
    for k in range(3):
        save("thunder_near_%d" % (k + 1), thunder(300 + k, 900.0, 11.0), peak_db=-1.0)
        save("thunder_mid_%d" % (k + 1), thunder(310 + k, 2800.0, 13.0), peak_db=-2.0)
        save("thunder_far_%d" % (k + 1), thunder(320 + k, 6500.0, 15.0), peak_db=-3.0)


def build_splash():
    rng = np.random.default_rng(51)
    n = SR * 3
    # Driving through standing water: a rush of spray made of many small bursts, over a low wash.
    spray = shaped(n, rng, lambda f: band(f, 700.0, 8000.0, 1.4, 1.0) * bump(f, 2400.0, 1200.0, 4.0))
    bursts = np.zeros(n)
    for i in range(240):
        m = int(rng.uniform(0.03, 0.12) * SR)
        add_wrapped(bursts, np.hanning(m), rng.integers(n), rng.uniform(0.2, 1.0))
    bursts = 0.35 + bursts / bursts.max()
    wash = shaped(n, rng, lambda f: band(f, 140.0, 900.0, 1.5, 1.5)) * 0.55
    l = (spray * bursts + wash)
    spray2 = shaped(n, rng, lambda f: band(f, 700.0, 8000.0, 1.4, 1.0) * bump(f, 2400.0, 1200.0, 4.0))
    r = (spray2 * np.roll(bursts, SR // 7) + wash)
    save("splash_rush", stereo(l, r, 0.3))
    # Hitting a puddle: the slap of the tyre on the water, the sheet thrown up, drops coming down.
    for k in range(3):
        r = np.random.default_rng(55 + k)
        m = int(SR * 1.1)
        t = np.arange(m) / SR
        slap = lowpass(r.normal(size=m), 650.0 + 150.0 * k) * env_ad(m, 0.012, 0.09) * 5.0
        whump = np.sin(TAU * (120.0 * t - 70.0 * t * t)) * np.exp(-t / 0.05) * 1.2
        sheet = bandpass(r.normal(size=m), 900.0, 6500.0) * env_ad(m, 0.05, 0.22)
        fall = np.zeros(m)
        for g in drop_grains(r, 60):
            at = int(r.uniform(0.25, 0.95) * SR)
            if at + len(g) < m:
                fall[at:at + len(g)] += g * r.uniform(0.1, 0.5)
        mono = slap + whump + sheet * 0.9
        out = np.stack([mono + fall * 0.5, mono + np.roll(fall, 900) * 0.5], axis=1)
        save("splash_hit_%d" % (k + 1), fade_out(out, 0.15), peak_db=-3.0)


# ---------------------------------------------------------------- the place
def build_place():
    rng = np.random.default_rng(61)
    # The sea from the cliff road: waves that gather, break and hiss away, over the far roar.
    n = SR * 18
    t = np.arange(n) / SR
    far = shaped(n, rng, lambda f: band(f, 60.0, 900.0, 1.3, 1.4))
    out_l = far * 0.5
    out_r = shaped(n, rng, lambda f: band(f, 60.0, 900.0, 1.3, 1.4)) * 0.5
    crash_noise = shaped(n, rng, lambda f: band(f, 180.0, 4500.0, 1.3, 1.0))
    foam = shaped(n, rng, lambda f: band(f, 1800.0, 9000.0, 1.5, 1.0))
    for start, size, where in [(1.0, 1.0, -0.4), (7.2, 0.7, 0.5), (12.1, 0.9, 0.0), (15.3, 0.45, -0.7)]:
        dt = (t - start) % 18.0
        swell = np.clip(dt / 1.6, 0.0, 1.0) ** 2 * np.exp(-np.maximum(dt - 1.6, 0.0) / 1.1)
        hiss = np.clip((dt - 1.4) / 0.8, 0.0, 1.0) * np.exp(-np.maximum(dt - 2.2, 0.0) / 2.4)
        wave_ = (crash_noise * swell * 1.6 + foam * hiss * 0.55) * size
        a = (where + 1.0) * np.pi / 4.0
        out_l = out_l + wave_ * np.cos(a)
        out_r = out_r + wave_ * np.sin(a)
    save("surf", stereo(out_l, out_r, 0.2))

    # Gulls: a cry that jumps up and slides down, a few in a row.
    def gull_cry(r, f0, length):
        m = int(length * SR)
        t = np.arange(m) / m
        pitch = f0 * (0.72 + 0.55 * np.minimum(t / 0.12, 1.0) - 0.42 * np.clip((t - 0.25) / 0.75, 0.0, 1.0) ** 1.4)
        pitch *= 1.0 + 0.012 * np.sin(TAU * 34.0 * t * length)
        ph = TAU * np.cumsum(pitch) / SR
        x = np.zeros(m)
        for h, a in [(1, 0.5), (2, 1.0), (3, 0.8), (4, 0.45), (5, 0.25), (6, 0.12)]:
            x += a * np.sin(h * ph + h)
        x *= np.minimum(t / 0.06, 1.0) * np.minimum((1.0 - t) / 0.25, 1.0) ** 1.5
        return x * (0.8 + 0.2 * np.sin(TAU * 58.0 * t * length))
    for k in range(3):
        r = np.random.default_rng(90 + k)
        m = int(SR * 3.2)
        out = np.zeros(m)
        at = 0.05
        f0 = r.uniform(850.0, 1050.0)
        for i in range([4, 6, 3][k]):
            length = r.uniform(0.32, 0.5) * (1.4 if i == 0 else 1.0)
            cry = gull_cry(r, f0 * r.uniform(0.96, 1.05), length)
            s = int(at * SR)
            if s + len(cry) > m:
                break
            out[s:s + len(cry)] += cry * r.uniform(0.6, 1.0)
            at += length + r.uniform(0.04, 0.18)
        # Far off over the water: thin, with a little echo.
        out = bandpass(out, 700.0, 6000.0, 1)
        out[int(0.19 * SR):] += out[: -int(0.19 * SR)] * 0.18
        save("gull_%d" % (k + 1), out, peak_db=-6.0)

    # Small birds in the scrub: short bright phrases.
    for k in range(4):
        r = np.random.default_rng(100 + k)
        m = int(SR * 1.6)
        out = np.zeros(m)
        at = 0.02
        base = r.uniform(2800.0, 4200.0)
        for i in range(r.integers(3, 9)):
            length = r.uniform(0.04, 0.13)
            mm = int(length * SR)
            t = np.arange(mm) / mm
            sweep = base * (1.0 + r.uniform(-0.35, 0.45) * t + 0.08 * np.sin(TAU * r.uniform(2.0, 5.0) * t))
            ph = TAU * np.cumsum(sweep) / SR
            note = (np.sin(ph) + 0.25 * np.sin(2.0 * ph)) * np.sin(np.pi * t) ** 0.7
            s = int(at * SR)
            if s + mm > m:
                break
            out[s:s + mm] += note * r.uniform(0.5, 1.0)
            at += length + r.uniform(0.02, 0.12)
        save("bird_%d" % (k + 1), out, peak_db=-9.0)

    # Crickets after dark: each one a run of quick pulses at its own pitch and pace.
    n = SR * 8
    left = np.zeros(n)
    right = np.zeros(n)
    for c in range(9):
        r = np.random.default_rng(120 + c)
        pitch = r.uniform(3900.0, 5200.0)
        pulses = r.integers(2, 5)
        every = n // r.integers(11, 19)            # a whole number of chirps in the loop
        m = int(0.011 * SR)
        tt = np.arange(m) / SR
        pulse = np.sin(TAU * pitch * tt) * np.sin(np.pi * np.arange(m) / m) ** 2
        loud = r.uniform(0.15, 1.0) ** 1.5
        where = r.uniform(-1.0, 1.0)
        a = (where + 1.0) * np.pi / 4.0
        start = r.integers(every)
        for at in range(start, n, every):
            for p in range(pulses):
                add_wrapped(left, pulse, at + int(p * 0.017 * SR), loud * np.cos(a))
                add_wrapped(right, pulse, at + int(p * 0.017 * SR), loud * np.sin(a))
    air = shaped(n, np.random.default_rng(130), lambda f: band(f, 3000.0, 9000.0, 2.0, 1.5)) * rms(left) * 0.25
    save("crickets", np.stack([left + air, right + air], axis=1))


# ---------------------------------------------------------------- menus and the race
def tone(freq, seconds, decay, bright=0.3, attack=0.004):
    m = int(seconds * SR)
    t = np.arange(m) / SR
    x = np.sin(TAU * freq * t) + bright * np.sin(TAU * 2.0 * freq * t) + bright * 0.4 * np.sin(TAU * 3.0 * freq * t)
    return x * np.minimum(t / attack, 1.0) * np.exp(-t / decay)


def seq(notes, gap, seconds, decay, bright=0.3):
    """Notes one after another, each ringing on over the next."""
    m = int((gap * (len(notes) - 1) + seconds) * SR)
    out = np.zeros(m)
    for i, f in enumerate(notes):
        x = tone(f, seconds, decay, bright)
        s = int(i * gap * SR)
        out[s:s + len(x)] += x
    return fade_out(out, 0.03)


def build_ui():
    A4 = 440.0
    def note(semis):
        return A4 * 2.0 ** (semis / 12.0)
    save("ui_move", fade_out(tone(note(12), 0.07, 0.018, 0.15, 0.002), 0.01), peak_db=-14.0)
    save("ui_tick", fade_out(tone(note(19), 0.04, 0.008, 0.1, 0.001), 0.005), peak_db=-18.0)
    save("ui_accept", seq([note(12), note(19)], 0.055, 0.16, 0.05, 0.25), peak_db=-10.0)
    save("ui_back", seq([note(12), note(7)], 0.055, 0.14, 0.04, 0.2), peak_db=-12.0)
    # The start: three even pips and a long one an octave up.
    pip = tone(note(3), 0.22, 0.5, 0.2, 0.003)
    pip *= np.minimum((len(pip) - np.arange(len(pip))) / (0.03 * SR), 1.0)
    save("count_beep", pip, peak_db=-8.0)
    go = tone(note(15), 0.75, 0.9, 0.25, 0.003)
    go *= np.minimum((len(go) - np.arange(len(go))) / (0.15 * SR), 1.0)
    save("count_go", go, peak_db=-6.0)
    # Splits: a rising pair when ahead of the best run, a falling pair when behind, one note with nothing to compare.
    save("split_ahead", seq([note(19), note(24)], 0.08, 0.5, 0.16, 0.3), peak_db=-9.0)
    save("split_behind", seq([note(15), note(10)], 0.1, 0.45, 0.14, 0.3), peak_db=-11.0)
    save("split_plain", seq([note(19)], 0.1, 0.4, 0.14, 0.3), peak_db=-11.0)
    save("finish", seq([note(7), note(12), note(16), note(19), note(24)], 0.09, 1.1, 0.35, 0.35), peak_db=-7.0)
    save("record", seq([note(12), note(16), note(19), note(24), note(19), note(24), note(28), note(31)], 0.085, 1.6, 0.5, 0.4), peak_db=-7.0)


# ---------------------------------------------------------------- the mountains
def build_mountain():
    # Wind over open ground high up: no waves in it and no howl, long breaths of dark air with a thin edge.
    n = SR * 14

    def height(seed):
        r = np.random.default_rng(seed)
        out = np.zeros(n)
        for centre, level in [(80.0, -4.0), (170.0, 0.0), (330.0, -2.0), (620.0, -7.0), (1200.0, -14.0), (3200.0, -25.0)]:
            part = shaped(n, r, lambda f, c=centre: np.exp(-0.5 * (np.log2(np.maximum(f, 1.0) / c) / 0.5) ** 2))
            out += part * db(level) * (0.25 + 0.75 * lfo(n, r, 1, 5, 0.6))
        return out
    save("wind_height", stereo(height(201), height(202), 0.3))

    # The sough of spruces: a soft hiss, higher than the wind itself, that swells from one side to the other.
    def sough(seed):
        r = np.random.default_rng(seed)
        out = shaped(n, r, lambda f: band(f, 420.0, 2600.0, 1.2, 1.3)) * (0.2 + 0.8 * lfo(n, r, 1, 6, 0.7) ** 1.4)
        return out + shaped(n, r, lambda f: band(f, 2200.0, 6500.0, 1.5, 1.2)) * 0.22 * (0.2 + 0.8 * lfo(n, r, 2, 9, 0.6) ** 2)
    save("wind_trees", stereo(sough(203), sough(204), 0.2))

    # A mountain stream: water falling over stones. Thousands of bubbles, each a short falling-off note, over
    # a rush of white water.
    r = np.random.default_rng(210)
    n = SR * 9
    bubbles = np.zeros(n)
    for i in range(5200):
        f0 = np.exp(r.uniform(np.log(380.0), np.log(3400.0)))
        life = r.uniform(3.0, 9.0) / f0 * 2.5
        m = int(min(life * 6.0, 0.09) * SR)
        t = np.arange(m) / SR
        g = np.sin(TAU * f0 * t * (1.0 + r.uniform(0.0, 3.0) * t)) * np.exp(-t / life) * np.minimum(t / 0.0008, 1.0)
        add_wrapped(bubbles, g, r.integers(n), r.uniform(0.1, 1.0) ** 2 * (700.0 / f0) ** 0.35)
    rush = shaped(n, r, lambda f: band(f, 260.0, 5200.0, 1.2, 0.9)) * (0.75 + 0.25 * lfo(n, r, 3, 25, 0.3))
    save("stream", bubbles / rms(bubbles) + 0.75 * rush)

    # Woodland birds, five phrases: a finch's falling rattle with a flourish, a tit's two notes over and over,
    # a thin high trill, a thrush's slow fluting and a warbler's run down the scale.
    def notes(r, seq, total):
        out = np.zeros(int(SR * total))
        for at, length, f0, f1, wob, rich, loud in seq:
            m = int(length * SR)
            t = np.arange(m) / m
            pitch = f0 * (f1 / f0) ** t * (1.0 + wob * np.sin(TAU * r.uniform(18.0, 30.0) * t * length))
            ph = TAU * np.cumsum(pitch) / SR
            x = (np.sin(ph) + rich * np.sin(2.0 * ph)) * np.sin(np.pi * t) ** 0.6
            s = int(at * SR)
            out[s:s + m] += (x * loud)[:max(len(out) - s, 0)]
        return out

    def woods(out, name, level):
        # Heard through a wood: a few late, dull copies.
        wet = np.zeros(len(out) + SR // 2)
        wet[:len(out)] = out
        soft = lowpass(out, 3200.0)
        for late, loud in [(0.071, 0.16), (0.127, 0.12), (0.211, 0.08), (0.33, 0.05)]:
            s = int(late * SR)
            wet[s:s + len(out)] += soft * loud
        save(name, fade_out(wet, 0.1), peak_db=level)

    r = np.random.default_rng(220)
    seq = []
    at = 0.03
    for k in range(6):
        seq.append((at, 0.07, 4300.0 - 60 * k, 3500.0 - 60 * k, 0.0, 0.2, 0.55 + 0.05 * k)); at += 0.115
    for k in range(7):
        seq.append((at, 0.055, 3500.0 - 90 * k, 2600.0 - 70 * k, 0.0, 0.25, 0.9)); at += 0.085
    seq += [(at, 0.12, 2300.0, 3900.0, 0.02, 0.2, 1.0), (at + 0.13, 0.1, 3600.0, 2500.0, 0.0, 0.2, 0.8)]
    woods(notes(r, seq, 2.0), "wood_1", -9.0)
    seq = []
    for k in range(5):
        seq += [(0.03 + 0.42 * k, 0.12, 4650.0, 4600.0, 0.0, 0.1, 1.0), (0.2 + 0.42 * k, 0.15, 3650.0, 3600.0, 0.0, 0.12, 0.85)]
    woods(notes(r, seq, 2.3), "wood_2", -10.0)
    seq = [(0.03 + 0.048 * k, 0.034, 6300.0 - 14 * k, 5700.0 - 14 * k, 0.0, 0.0, 0.35 + 0.65 * np.sin(np.pi * k / 30)) for k in range(30)]
    woods(notes(r, seq, 1.7), "wood_3", -13.0)
    seq = []
    at = 0.03
    for k in range(6):
        f0 = r.choice([1900.0, 2130.0, 2390.0, 2680.0, 2850.0, 3200.0])
        length = r.uniform(0.16, 0.34)
        seq.append((at, length, f0, f0 * r.choice([0.84, 1.0, 1.19]), 0.012, 0.12, r.uniform(0.7, 1.0)))
        at += length + r.uniform(0.05, 0.32)
    woods(notes(r, seq, 3.4), "wood_4", -9.0)
    seq = []
    at = 0.03
    for k in range(14):
        f0 = 4900.0 * 0.945 ** k
        seq.append((at, 0.085, f0 * 1.04, f0 * 0.93, 0.0, 0.1, np.sin(np.pi * (k + 2) / 17))); at += 0.125
    woods(notes(r, seq, 2.2), "wood_5", -10.0)
    # A woodpecker on a dead trunk.
    r = np.random.default_rng(230)
    out = np.zeros(int(SR * 1.0))
    at = 0.02
    for k in range(17):
        m = int(0.05 * SR)
        t = np.arange(m) / SR
        g = (np.sin(TAU * 860.0 * t) + 0.6 * np.sin(TAU * 1430.0 * t) + 0.5 * r.normal(size=m) * np.exp(-t / 0.002)) * np.exp(-t / 0.011)
        s = int(at * SR)
        out[s:s + m] += g * (0.5 + 0.5 * np.sin(np.pi * (k + 3) / 21))
        at += 0.052 - 0.0009 * k
    woods(out, "drum", -11.0)
    # Alpine choughs: a sharp rolled whistle that drops.
    for k in range(2):
        r = np.random.default_rng(240 + k)
        out = np.zeros(int(SR * 1.8))
        at = 0.03
        for i in range(2 + k):
            m = int(r.uniform(0.2, 0.3) * SR)
            t = np.arange(m) / SR
            u = t / t[-1]
            ph = TAU * np.cumsum(3500.0 - 1100.0 * u ** 1.5 + 160.0 * np.sin(TAU * 62.0 * t)) / SR
            x = (np.sin(ph) + 0.35 * np.sin(2 * ph)) * (0.6 + 0.4 * np.sin(TAU * 62.0 * t)) * np.minimum(u / 0.05, 1.0) * (1.0 - u) ** 0.7
            s = int(at * SR)
            out[s:s + m] += x * r.uniform(0.7, 1.0)
            at += m / SR + r.uniform(0.12, 0.35)
        woods(out, "chough_%d" % (k + 1), -10.0)
    # Cowbells of riveted sheet steel: a few partials out of tune with each other, dull and short.
    for k, f0 in enumerate([415.0, 520.0, 610.0, 745.0]):
        r = np.random.default_rng(250 + k)
        m = int(SR * 1.1)
        t = np.arange(m) / SR
        x = np.zeros(m)
        for ratio, loud, life in [(1.0, 1.0, 0.30), (1.51, 0.7, 0.2), (2.27, 0.55, 0.13), (2.94, 0.45, 0.1), (4.1, 0.3, 0.06), (5.6, 0.2, 0.04)]:
            x += loud * np.sin(TAU * f0 * ratio * r.uniform(0.985, 1.015) * t + r.uniform(0.0, TAU)) * np.exp(-t / life)
        x += bandpass(r.normal(size=m), 1500.0, 5000.0) * np.exp(-t / 0.006) * 1.2
        x *= np.minimum(t / 0.0012, 1.0)
        # The clapper swings back for a fainter second stroke.
        s = int(r.uniform(0.17, 0.26) * SR)
        x[s:] += 0.35 * x[:-s]
        save("cowbell_%d" % (k + 1), fade_out(x, 0.15), peak_db=-9.0)

    # Tyres on cobbles, at 10 m/s: every row of stones is a knock on the tyre and the body of the car, no two
    # alike, with the patter of the tread between them.
    r = np.random.default_rng(260)
    n = SR * 4
    out = np.zeros(n)
    rows = 4 * 88                    # rows a second at that speed: stones of eleven centimetres
    for axle, loud in [(0.0, 1.0), (0.253, 0.8)]:
        for i in range(rows):
            m = int(0.045 * SR)
            t = np.arange(m) / SR
            body = r.uniform(62.0, 105.0)
            g = np.sin(TAU * body * t) * np.exp(-t / 0.012) + 0.5 * np.sin(TAU * r.uniform(190.0, 330.0) * t) * np.exp(-t / 0.007)
            g += 0.05 * lowpass(r.normal(size=m), 2500.0) * np.exp(-t / 0.005)
            add_wrapped(out, g * np.minimum(t / 0.0015, 1.0), int((i + r.normal() * 0.17 + axle * 88) / rows * n) % n, loud * r.uniform(0.25, 1.0))
    out = out / rms(out) + 0.35 * shaped(n, r, lambda f: band(f, 60.0, 420.0, 1.5, 1.5))
    save("tyre_sett", out)


# ---------------------------------------------------------------- the city
def halved(x):
    """The same sound at half the sample rate, for what has nothing above 11 kHz. A loop stays a loop."""
    n = len(x) - len(x) % 4
    return np.fft.irfft(np.fft.rfft(x[:n], axis=0)[:n // 4 + 1], n // 2, axis=0) * 0.5


def late(x, echoes, dull, tail=0.8):
    """Heard from far off between houses: dull, with a few late copies, each duller than the one before."""
    out = np.zeros(len(x) + int(tail * SR))
    out[:len(x)] = lowpass(x, dull)
    soft = out[:len(x)].copy()
    for wait, loud in echoes:
        soft = lowpass(soft, dull * 0.8, 1)
        s = int(wait * SR)
        out[s:s + len(x)] += soft * loud
    return fade_out(out, 0.12)


def passing(n, r, count, lo, hi, width):
    """Cars far away, one after another: noise that swells and sinks while it moves from one side to the other.
    Goes round after n samples."""
    t = np.arange(n) / SR
    whole = n / SR
    l, right = np.zeros(n), np.zeros(n)
    for k in range(count):
        noise = shaped(n, r, lambda f, c=r.uniform(0.75, 1.3): band(f, lo * c, hi * c, 1.4, 2.6))
        middle, wide, loud = (k + r.uniform(0.0, 0.8)) * whole / count, r.uniform(*width), r.uniform(0.35, 1.0)
        d = (t - middle + whole / 2.0) % whole - whole / 2.0
        swell = 1.0 / (1.0 + (d / wide) ** 2)
        swell = np.maximum(swell - 1.0 / (1.0 + (whole / 2.0 / wide) ** 2), 0.0) * loud      # nothing left where it goes round
        side = (0.5 + 0.38 * np.tanh(d / wide) * r.choice([-1.0, 1.0])) * np.pi / 2.0
        l += noise * swell * np.cos(side)
        right += noise * swell * np.sin(side)
    return np.stack([l, right], axis=1)


def build_city():
    # The town from everywhere at once: engines and wheels of thousands of cars too far off to be told apart,
    # with now and then one that can be. Every band breathes at its own pace, so there is no beat in it.
    n = SR * 24

    def far_town(seed):
        r = np.random.default_rng(seed)
        out = np.zeros(n)
        for centre, level in [(48.0, -7.0), (90.0, -1.0), (165.0, 0.0), (310.0, -3.0), (600.0, -8.0), (1150.0, -15.0), (2300.0, -26.0)]:
            part = shaped(n, r, lambda f, c=centre: np.exp(-0.5 * (np.log2(np.maximum(f, 1.0) / c) / 0.55) ** 2))
            out += part * db(level) * (0.6 + 0.4 * lfo(n, r, 1, 7, 0.5))
        return out
    hum = stereo(far_town(301), far_town(302), 0.35)
    hum = hum / rms(hum) + 1.1 * passing(n, np.random.default_rng(303), 9, 280.0, 1100.0, (1.2, 2.4))
    save("city_hum", halved(hum), sr=SR // 2)

    # A motorway beyond the trees: the wash of tyres on asphalt, with lorries lower down.
    n = SR * 19
    r = np.random.default_rng(310)
    wash = passing(n, r, 15, 420.0, 1500.0, (0.8, 1.8)) + 0.8 * passing(n, r, 4, 70.0, 260.0, (1.6, 2.6))
    bed = stereo(shaped(n, r, lambda f: band(f, 300.0, 1300.0, 1.3, 1.3)), shaped(n, r, lambda f: band(f, 300.0, 1300.0, 1.3, 1.3)), 0.3)
    save("city_wash", halved(wash / rms(wash) + 0.75 * bed / rms(bed)), sr=SR // 2)

    # Rain among houses: drops on tin sills and car roofs, water in the downpipes, splashes on paving.
    n = SR * 13
    r = np.random.default_rng(320)
    out = np.zeros((n, 2))
    for i in range(2600):
        tin = r.random() < 0.4
        f0 = np.exp(r.uniform(np.log(520.0), np.log(1900.0))) if tin else np.exp(r.uniform(np.log(1400.0), np.log(4200.0)))
        m = int((0.05 if tin else 0.014) * SR)
        t = np.arange(m) / SR
        g = (np.sin(TAU * f0 * t) + 0.5 * np.sin(TAU * f0 * 1.73 * t + 1.0)) * np.exp(-t / (0.012 if tin else 0.0025)) + 0.7 * r.normal(size=m) * np.exp(-t / 0.0015)
        g *= np.minimum(t / 0.0004, 1.0)
        a = r.uniform(0.0, np.pi / 2.0)
        s, loud = r.integers(n), r.uniform(0.15, 0.8) ** 1.5
        add_wrapped(out[:, 0], g, s, loud * np.cos(a))
        add_wrapped(out[:, 1], g, s, loud * np.sin(a))
    pipe = np.zeros(n)
    for i in range(1500):
        f0 = np.exp(r.uniform(np.log(240.0), np.log(900.0)))
        m = int(0.07 * SR)
        t = np.arange(m) / SR
        add_wrapped(pipe, np.sin(TAU * f0 * t * (1.0 + 2.0 * t)) * np.exp(-t / 0.014) * np.minimum(t / 0.001, 1.0), r.integers(n), r.uniform(0.1, 1.0) ** 2)
    pipe *= 0.5 + 0.5 * lfo(n, r, 2, 9)
    wet = stereo(shaped(n, r, lambda f: band(f, 700.0, 5200.0, 1.2, 1.2)), shaped(n, r, lambda f: band(f, 700.0, 5200.0, 1.2, 1.2)), 0.2)
    save("rain_roofs", 0.7 * out / rms(out) + (pipe / rms(pipe))[:, None] * np.array([0.5, 0.32]) + 0.7 * wet, level_db=-22.0)

    # Inside a tunnel: jet fans under the ceiling some way off, each turning a little slower than the next, and
    # the air they push along.
    n = SR * 16
    r = np.random.default_rng(330)
    t = np.arange(n) / SR
    both = []
    for ear in range(2):
        x = shaped(n, r, lambda f: band(f, 90.0, 620.0, 1.4, 1.1) * bump(f, 196.0, 26.0, 7.0) * bump(f, 392.0, 40.0, 4.0))
        for fan, turns in enumerate((97.5, 98.25, 99.4375)):          # whole numbers of turns in the loop
            for h, loud in [(1, 0.35), (2, 0.6), (3, 0.16), (4, 0.22), (6, 0.08)]:
                x += loud * 0.3 * np.sin(TAU * turns * h * t + r.uniform(0.0, TAU)) * (0.7 + 0.3 * lfo(n, r, 1, 5))
        both.append(x * (0.88 + 0.12 * lfo(n, r, 1, 6)))
    save("tunnel_air", halved(stereo(both[0], both[1], 0.4)), sr=SR // 2)

    # A big church bell a few streets away. Its parts die away one after another, the lowest last, and each
    # is two notes close together, which makes it waver.
    r = np.random.default_rng(340)
    m = SR * 9
    t = np.arange(m) / SR
    x = np.zeros(m)
    for ratio, loud, life in [(0.5, 0.55, 4.6), (1.0, 0.6, 3.0), (1.19, 0.75, 2.4), (1.5, 0.3, 1.5), (2.0, 1.0, 1.7), (2.52, 0.3, 0.8), (2.99, 0.45, 0.75), (4.02, 0.35, 0.42), (5.3, 0.2, 0.25), (6.7, 0.12, 0.16)]:
        f0 = 208.0 * ratio
        x += loud * np.exp(-t / life) * (np.sin(TAU * f0 * t + r.uniform(0.0, TAU)) + 0.45 * np.sin(TAU * (f0 + r.uniform(0.25, 0.8)) * t + r.uniform(0.0, TAU)))
    x += bandpass(r.normal(size=m), 500.0, 2200.0) * np.exp(-t / 0.012) * 1.1
    x *= np.minimum(t / 0.004, 1.0)
    save("church_bell", halved(late(fade_out(x, 1.5), [(0.09, 0.3), (0.23, 0.22), (0.41, 0.14), (0.66, 0.08)], 1900.0)), peak_db=-6.0, sr=SR // 2)

    # Two trains some streets away: a passenger train pulling out, its motors climbing, and a long goods train
    # rolling over the joints. Then a horn.
    def rolling(r, seconds, bogies, gap, dark):
        n = int(SR * seconds)
        x = shaped(n, r, lambda f: band(f, 45.0, 420.0 * dark, 1.4, 1.2) + 0.12 * band(f, 700.0, 2100.0 * dark, 1.5, 1.4)) * (0.7 + 0.3 * lfo(n, r, 4, 18, 0.4))
        at = r.uniform(0.2, 0.6)
        while at < seconds - 0.6:
            for k in range(bogies):
                for wait in (0.0, 0.135):
                    m = int(0.16 * SR)
                    t = np.arange(m) / SR
                    g = (np.sin(TAU * r.uniform(86.0, 104.0) * t) + 0.6 * np.sin(TAU * r.uniform(205.0, 260.0) * t)) * np.exp(-t / 0.028) + 0.35 * lowpass(r.normal(size=m), 1500.0) * np.exp(-t / 0.012)
                    s = int((at + k * 0.36 + wait + r.normal() * 0.006) * SR)
                    if s + m < n:
                        x[s:s + m] += g * np.minimum(t / 0.002, 1.0) * r.uniform(1.0, 1.9)
            at += gap * r.uniform(0.92, 1.08)
        return x
    r = np.random.default_rng(350)
    x = rolling(r, 17.0, 1, 1.35, 0.8)
    n = len(x)
    t = np.arange(n) / SR
    note = 130.0 + 260.0 * np.clip(t / 12.0, 0.0, 1.0) ** 0.8
    ph = TAU * np.cumsum(note) / SR
    x = x * (0.35 + 0.65 * np.clip(t / 8.0, 0.0, 1.0)) + (0.5 * np.sin(ph) + 0.35 * np.sin(2.0 * ph) + 0.12 * np.sin(5.0 * ph)) * np.clip(1.0 - t / 15.0, 0.0, 1.0) * (0.75 + 0.25 * lfo(n, r, 3, 14))
    x *= np.sin(np.pi * np.clip(t / 17.0, 0.0, 1.0)) ** 0.8
    save("train_1", halved(late(x, [(0.17, 0.3), (0.36, 0.18)], 1500.0)), peak_db=-6.0, sr=SR // 2)
    r = np.random.default_rng(351)
    x = rolling(r, 21.0, 2, 1.05, 0.65)
    n = len(x)
    t = np.arange(n) / SR
    squeal = shaped(n, r, lambda f: np.exp(-0.5 * ((f - 2350.0) / 9.0) ** 2) + 0.5 * np.exp(-0.5 * ((f - 1710.0) / 7.0) ** 2))
    x += squeal * 0.1 * np.clip(lfo(n, r, 2, 7) - 0.55, 0.0, 1.0) * 2.2
    x *= np.sin(np.pi * np.clip(t / 21.0, 0.0, 1.0)) ** 0.7
    save("train_2", halved(late(x, [(0.17, 0.3), (0.36, 0.18)], 2600.0)), peak_db=-6.0, sr=SR // 2)
    r = np.random.default_rng(352)
    x = np.zeros(int(SR * 2.0))
    for start, length, notes_ in [(0.05, 0.55, (370.0, 466.0)), (0.75, 0.95, (370.0, 466.0))]:
        m = int(length * SR)
        t = np.arange(m) / SR
        g = np.zeros(m)
        for f0 in notes_:
            for h in range(1, 7):
                g += np.sin(TAU * f0 * h * t * (1.0 - 0.004 * np.exp(-t / 0.05)) + h) / h ** 1.1
        g *= np.minimum(t / 0.05, 1.0) * np.minimum((t[-1] - t) / 0.12, 1.0)
        s = int(start * SR)
        x[s:s + m] += g
    save("train_horn", halved(late(x, [(0.21, 0.4), (0.47, 0.28), (0.8, 0.18), (1.2, 0.1)], 1300.0, 1.6)), peak_db=-8.0, sr=SR // 2)

    # An ambulance a long way off: two notes that swell, sink behind houses and drop a little as it turns away.
    r = np.random.default_rng(360)
    m = SR * 13
    t = np.arange(m) / SR
    high = expit(np.sin(TAU * t / 1.24) * 14.0)
    pitch = (435.0 + 145.0 * high) * (1.012 - 0.024 * expit((t - 7.5) * 1.5))
    ph = TAU * np.cumsum(pitch) / SR
    x = sum(np.sin(h * ph + h) / h ** 1.3 for h in range(1, 6))
    x *= np.sin(np.pi * t / 13.0) ** 1.3 * (0.3 + 0.7 * lfo(m, r, 1, 6, 0.6))
    save("siren_far", halved(late(x, [(0.19, 0.4), (0.37, 0.3), (0.63, 0.2)], 1200.0)), peak_db=-9.0, sr=SR // 2)

    # Somebody is in a hurry, two streets on.
    for k, (f0, f1, taps) in enumerate([(392.0, 494.0, [(0.0, 0.16), (0.27, 0.42)]), (349.0, 440.0, [(0.0, 0.75)])]):
        x = np.zeros(int(SR * 1.0))
        for start, length in taps:
            m = int(length * SR)
            t = np.arange(m) / SR
            g = sum(np.sin(TAU * f * h * t + h) / h ** 0.9 for f in (f0, f1) for h in range(1, 9))
            x[int(start * SR):int(start * SR) + m] += g * np.minimum(t / 0.015, 1.0) * np.minimum((t[-1] - t) / 0.05, 1.0)
        save("horn_far_%d" % (k + 1), halved(late(x, [(0.13, 0.45), (0.29, 0.3), (0.52, 0.2)], 1400.0)), peak_db=-9.0, sr=SR // 2)

    # Sparrows in a hedge: short chirps, bent down or up, several birds talking at once.
    for k in range(3):
        r = np.random.default_rng(370 + k)
        x = np.zeros(int(SR * 2.4))
        for bird in range(2 + k):
            base, loud, at = r.uniform(3300.0, 4700.0), r.uniform(0.4, 1.0), r.uniform(0.02, 0.4)
            while at < 2.15:
                m = int(r.uniform(0.05, 0.1) * SR)
                u = np.arange(m) / m
                f = base * r.uniform(0.92, 1.08) * (1.0 + r.choice([-1.0, 1.0]) * 0.16 * np.sin(np.pi * u * 0.9) - 0.22 * u ** 3)
                ph = TAU * np.cumsum(f) / SR
                g = (np.sin(ph) + 0.4 * np.sin(2.0 * ph) + 0.12 * np.sin(3.0 * ph)) * np.minimum(u / 0.12, 1.0) * (1.0 - u) ** 0.8
                s = int(at * SR)
                x[s:s + m] += (g * loud * r.uniform(0.6, 1.0))[:len(x) - s]
                at += r.uniform(0.14, 0.5)
        save("sparrow_%d" % (k + 1), late(x, [(0.045, 0.2), (0.11, 0.1)], 9000.0, 0.3), peak_db=-10.0)

    # A pigeon on a ledge: a low note blown rather than sung, in threes and fours.
    for k in range(2):
        r = np.random.default_rng(380 + k)
        x = np.zeros(int(SR * 3.4))
        at = 0.05
        for turn in range(2):
            for length, f0, loud in [(0.16, 345.0, 0.5), (0.52, 415.0, 1.0), (0.3, 372.0, 0.8), (0.2, 350.0, 0.45)][:4 - k]:
                m = int(length * SR)
                u = np.arange(m) / m
                f = f0 * (1.0 + 0.07 * np.sin(np.pi * u)) * (1.0 + 0.012 * np.sin(TAU * 21.0 * u * length))
                ph = TAU * np.cumsum(f) / SR
                g = (np.sin(ph) + 0.22 * np.sin(2.0 * ph) + 0.05 * np.sin(3.0 * ph)) * np.sin(np.pi * u) ** 0.7 + 0.05 * bandpass(r.normal(size=m), 300.0, 900.0) * np.sin(np.pi * u)
                s = int(at * SR)
                x[s:s + m] += (g * loud)[:len(x) - s]
                at += length + 0.05
            at += r.uniform(0.18, 0.3)
        save("pigeon_%d" % (k + 1), halved(late(x, [(0.06, 0.25), (0.14, 0.12)], 1800.0, 0.3)), peak_db=-10.0, sr=SR // 2)

    # A crow on a roof: a hoarse caw, two to four of them.
    for k in range(2):
        r = np.random.default_rng(390 + k)
        x = np.zeros(int(SR * 2.6))
        at = 0.04
        for i in range(2 + k * 2):
            m = int(r.uniform(0.24, 0.34) * SR)
            u = np.arange(m) / m
            f = 560.0 * r.uniform(0.95, 1.05) * (1.0 + 0.16 * np.sin(np.pi * u ** 0.7) - 0.15 * u) * (1.0 + 0.035 * lowpass(r.normal(size=m), 180.0) * 6.0)
            ph = TAU * np.cumsum(f) / SR
            g = sum(a * np.sin(h * ph + h) for h, a in [(1, 0.5), (2, 1.0), (3, 0.9), (4, 0.55), (5, 0.35), (6, 0.2)])
            g = g * (0.7 + 0.3 * np.sin(TAU * 74.0 * u * m / SR)) + 0.5 * bandpass(r.normal(size=m), 900.0, 2600.0)
            s = int(at * SR)
            x[s:s + m] += (g * np.minimum(u / 0.06, 1.0) * (1.0 - u) ** 0.6 * r.uniform(0.7, 1.0))[:len(x) - s]
            at += m / SR + r.uniform(0.14, 0.3)
        save("crow_%d" % (k + 1), late(x, [(0.08, 0.25), (0.19, 0.14), (0.34, 0.08)], 4000.0, 0.4), peak_db=-9.0)


GROUPS = {"car": build_car, "engines": build_engines, "rain": build_rain, "wind": build_wind, "thunder": build_thunder,
          "splash": build_splash, "place": build_place, "mountain": build_mountain, "city": build_city, "ui": build_ui}

if __name__ == "__main__":
    wanted = sys.argv[1:] or list(GROUPS)
    for g in wanted:
        print(g)
        GROUPS[g]()
