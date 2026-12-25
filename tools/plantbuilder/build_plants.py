"""Paints the pictures the mountain plants are built from, and the noise the mountain ground is mixed with.

    python tools/plantbuilder/build_plants.py

writes data/textures/alpine_plants.png (2048 x 1024, eight squares: two spruce boughs, a larch bough, a spray
of beech leaves; four twig ends of dwarf pine, a tuft of grass, a tuft with flowers, a tall grass) and
data/textures/noise_mix.png (four kinds of tiling noise). Everything is drawn from nothing: no photographs.
A bough grows from the middle of its square's left edge to the right; tufts stand on the bottom edge.
Needs numpy, opencv-python and Pillow.
"""
import math, os

import cv2
import numpy as np
from PIL import Image

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "data", "textures")
N = 512
S = 2          # drawn this many times larger, then shrunk


class Sheet:
    def __init__(self, fill):
        self.a = np.zeros((N * S, N * S, 4), np.float32)
        self.a[..., :3] = np.array(fill) / 255.0

    def line(self, p, q, colour, width):
        """Colours are given 0..255 as they look on screen."""
        c = tuple(float(np.clip(v / 255.0, 0, 1)) for v in colour) + (1.0,)
        cv2.line(self.a, (int(p[0] * S), int(p[1] * S)), (int(q[0] * S), int(q[1] * S)), c, max(1, int(round(width * S))), cv2.LINE_AA)

    def blob(self, pts, colour):
        c = tuple(float(np.clip(v / 255.0, 0, 1)) for v in colour) + (1.0,)
        cv2.fillPoly(self.a, [np.round(np.array(pts) * S).astype(np.int32)], c, cv2.LINE_AA)

    def done(self, fill):
        """Shrunk, with the colour of the plant spread into the clear parts so no dark rim shows."""
        a = self.a
        alpha = np.clip(a[..., 3], 0, 1)
        rgb = a[..., :3]
        w = alpha[..., None]
        total, weight = rgb * w, w.copy()
        for k in (3, 9, 27, 81):
            blur = cv2.blur(rgb * w, (k, k))
            bw = cv2.blur(w, (k, k))[..., None] if w.ndim == 3 else cv2.blur(w, (k, k))
            total, weight = np.where(weight > 0.02, total, blur), np.where(weight > 0.02, weight, bw)
        rgb = np.where(weight > 0.001, total / np.maximum(weight, 1e-3), np.array(fill) / 255.0)
        out = np.dstack([rgb, alpha]).astype(np.float32)
        out = cv2.resize(out, (N, N), interpolation=cv2.INTER_AREA)
        return np.clip(out * 255.0 + 0.5, 0, 255).astype(np.uint8)


def needles(sheet, rng, p, q, length, colour, width=1.5, step=2.2, spread=55, light=1.0):
    """A twig from p to q set with needles on both sides, darker near its foot."""
    p, q = np.array(p, float), np.array(q, float)
    d = q - p
    run = np.hypot(*d)
    if run < 1:
        return
    u = d / run
    base = math.atan2(u[1], u[0])
    n = int(run / step)
    for i in range(n):
        t = i / max(n - 1, 1)
        at = p + d * t
        for side in (-1, 1):
            ang = base + side * math.radians(spread * rng.uniform(0.6, 1.25))
            l = length * rng.uniform(0.7, 1.15) * (1.0 - 0.45 * t ** 3)
            shade = light * rng.uniform(0.72, 1.18) * (0.78 + 0.34 * t)
            sheet.line(at, at + l * np.array([math.cos(ang), math.sin(ang)]), [c * shade for c in colour], width)
    sheet.line(p, q, [70 * light, 56 * light, 40 * light], 2.0)


def bough(seed, colour, tip, droop, needle, twigs=17, width=1.7, step=2.0):
    rng = np.random.default_rng(seed)
    s = Sheet(colour)
    axis = [np.array([4.0 + 500.0 * t, 256.0 + droop * 60.0 * t * t + 6 * math.sin(t * 5 + seed)]) for t in np.linspace(0, 1, 40)]
    # Undersides first and dark, so the bough has depth.
    for layer, light in ((0, 0.55), (1, 0.95)):
        for k in range(twigs):
            t = (k + 0.4 + rng.uniform(-0.25, 0.25)) / twigs
            at = axis[min(int(t * 39), 38)]
            reach = (215.0 * (1 - t) ** 0.75 + 26.0) * rng.uniform(0.75, 1.05) * min(1.0, 0.45 + t * 3.0)
            for side in (-1, 1):
                ang = side * math.radians(rng.uniform(38, 62))
                end = at + reach * np.array([math.cos(ang), math.sin(ang)])
                end = np.clip(end, 8, N - 8)
                mix = [a + (b - a) * rng.uniform(0.0, 0.7) for a, b in zip(colour, tip)]
                needles(s, rng, at, end, needle, mix, width, step, light=light)
                for m in range(int(reach / 34)):            # smaller twigs on the twig
                    f = (m + 1.0) / (reach / 34 + 1)
                    a2 = at + (end - at) * f
                    for side2 in (-1, 1):
                        ang2 = ang + side2 * math.radians(rng.uniform(32, 50))
                        e2 = a2 + reach * 0.34 * (1 - f * 0.5) * np.array([math.cos(ang2), math.sin(ang2)])
                        needles(s, rng, a2, np.clip(e2, 6, N - 6), needle * 0.85, mix, width, step * 1.15, light=light)
    for a, b in zip(axis[:-1], axis[1:]):
        needles(s, rng, a, b, needle, colour, width, step, light=0.9)
        s.line(a, b, (62, 50, 36), 2.6)
    return s.done(colour)


def beech(seed):
    """A spray of beech: twigs that fork from the middle, small leaves along them, a ragged edge."""
    rng = np.random.default_rng(seed)
    s = Sheet((78, 104, 40))
    leaves = []
    for k in range(15):
        a = 2 * math.pi * (k + rng.uniform(-0.35, 0.35)) / 15
        run = rng.uniform(130, 236)
        p = np.array([256.0, 256.0])
        turn = rng.uniform(-0.5, 0.5)
        steps = int(run / 9)
        for i in range(steps):
            b = a + turn * i / steps
            q = p + 9 * np.array([math.cos(b), math.sin(b)])
            s.line(p, q, (74, 62, 48), 2.6 * (1 - i / steps) + 0.8)
            p = q
            for side in (1, -1):
                if i > 1 and rng.random() < 0.85:
                    c = b + side * rng.uniform(0.5, 1.2)
                    out = rng.uniform(6, 34)
                    leaves.append((p[0] + math.cos(c) * out, p[1] + math.sin(c) * out, c, rng.uniform(0, 1)))
    leaves.sort(key=lambda v: v[3])
    for x, y, a, depth in leaves:
        l, w = rng.uniform(11, 18), rng.uniform(6, 9.5)
        if not (20 < x < 492 and 20 < y < 492):
            continue
        shade = (0.52 + 0.62 * depth) * rng.uniform(0.84, 1.14)
        c = [v * shade for v in (84 + rng.uniform(-10, 20), 106 + rng.uniform(-8, 10), 46)]
        u, v = np.array([math.cos(a), math.sin(a)]), np.array([-math.sin(a), math.cos(a)])
        pts = [np.array([x, y]) + u * l * (t * 2 - 1) + v * w * side * math.sin(math.pi * t) ** 0.8
               for side in (1, -1) for t in (np.linspace(0, 1, 9) if side == 1 else np.linspace(1, 0, 9))]
        s.blob(pts, c)
        s.line(np.array([x, y]) - u * l, np.array([x, y]) + u * l, [q * 1.2 for q in c], 0.7)
    return s.done((78, 104, 40))


def candle(sheet, rng, p, q, needle, colour, tip, light):
    """The end of a pine twig from p to q: long needles all round it, pointing forward, paler towards the tip."""
    p, q = np.array(p, float), np.array(q, float)
    u = (q - p) / np.hypot(*(q - p))
    base = math.atan2(u[1], u[0])
    sheet.line(p, q, [c * light for c in (74, 58, 40)], 2.2)
    for layer in range(3):                  # the ones behind first, dark; then the ones at the sides; then those in front
        for k in range((40, 46, 30)[layer]):
            t = rng.uniform(0.0, 1.0) ** 0.85
            at = p + (q - p) * t
            open_ = (74, 58, 34)[layer] * (1.0 - 0.45 * t)
            a = base + math.radians(rng.uniform(-1, 1) * open_)
            l = needle * rng.uniform(0.72, 1.12) * (0.80 + 0.20 * math.cos(a - base))
            mix = [c + (d - c) * (0.15 + 0.85 * t) * rng.uniform(0.3, 1.0) for c, d in zip(colour, tip)]
            shade = light * (0.52, 0.80, 1.06)[layer] * rng.uniform(0.78, 1.16) * (0.70 + 0.34 * t)
            sheet.line(at, at + l * np.array([math.cos(a), math.sin(a)]), [c * shade for c in mix], 1.5)


def shoots(seed):
    """Dwarf pine, four squares of 256: three twig ends that fork from their foot and bend upwards, each fork with
    a brush of needles, with a loose outline and gaps to look through; and a wider, closer one for further off."""
    rng = np.random.default_rng(seed)
    s = Sheet((60, 82, 42))
    colour, tip = (56, 80, 40), (104, 124, 62)
    for cell, (many, fan, spread) in enumerate(((14, 62, 0.62), (17, 74, 0.56), (13, 54, 0.66), (26, 84, 0.52))):
        ox, oy = (cell % 2) * 256.0, (cell // 2) * 256.0
        foot = np.array([ox + 128.0, oy + 250.0])
        ends = []
        for k in range(many):
            f = (k + 0.5 + rng.uniform(-0.3, 0.3)) / many * 2 - 1
            depth = rng.uniform(0, 1)
            a = math.radians(-90 + f * fan)
            far = 1.0 - 0.72 * depth * rng.uniform(0.55, 1.0)            # the short ones stand in front
            ends.append((depth, f, a, far))
        ends.sort()
        for depth, f, a, far in ends:
            reach = 178.0 * far * rng.uniform(0.86, 1.04) * (1.0 - 0.10 * f * f)
            q = foot + reach * np.array([math.cos(a) * spread, math.sin(a)])
            turn = a * 0.35 + math.radians(-90) * 0.65          # they bend up at their ends
            tip_at = q + 44.0 * np.array([math.cos(turn), math.sin(turn)])
            mid = (foot + q) / 2 + np.array([f * 20.0, 14.0])
            light = 0.52 + 0.52 * depth
            line = [foot * (1 - t) ** 2 + mid * 2 * t * (1 - t) + q * t * t for t in np.linspace(0, 1, 9)]
            for i, (b, c) in enumerate(zip(line[:-1], line[1:])):
                s.line(b, c, (78 * light, 60 * light, 44 * light), 3.2 - 0.2 * i)
            candle(s, rng, line[2], line[5], 22.0, colour, tip, light * 0.60)
            candle(s, rng, line[5], q, 25.0, colour, tip, light * 0.86)
            candle(s, rng, q, tip_at, 27.0, colour, tip, light)
        # Nothing may run over into the next square.
        n, m = 256 * S, 5 * S
        x0, y0 = int(ox) * S, int(oy) * S
        for cut in (np.s_[y0:y0 + m, x0:x0 + n], np.s_[y0 + n - m // 2:y0 + n, x0:x0 + n], np.s_[y0:y0 + n, x0:x0 + m], np.s_[y0:y0 + n, x0 + n - m:x0 + n]):
            s.a[cut] = 0.0
    return s.done((56, 78, 40))


def larch(seed):
    """A larch bough: a thin bent twig with thinner ones hanging loosely from it that fork again, set with small
    tufts of soft needles, each a little apart from the next, and with air between them."""
    rng = np.random.default_rng(seed)
    colour, tip = (98, 126, 57), (132, 160, 76)
    s = Sheet(colour)
    axis = [np.array([4.0 + 500.0 * t, 250.0 + 22 * math.sin(t * 4.2 + seed)]) for t in np.linspace(0, 1, 40)]

    def rosette(at, size, light):
        for k in range(13):
            a = rng.uniform(0, 2 * math.pi)
            l = size * rng.uniform(0.55, 1.2)
            mix = [p + (q - p) * rng.random() for p, q in zip(colour, tip)]
            s.line(at, at + l * np.array([math.cos(a), math.sin(a)]), [c * light * rng.uniform(0.70, 1.15) for c in mix], 1.25)

    def twig(p, ang, reach, turn, light, forks):
        steps = max(int(reach / 7), 2)
        q = np.array(p)
        for m in range(steps):
            b = ang + turn * m / steps
            e = q + 7 * np.array([math.cos(b), math.sin(b)])
            if not (12 < e[0] < N - 12 and 12 < e[1] < N - 12):
                return
            s.line(q, e, (104 * light, 82 * light, 54 * light), 1.8 if forks else 1.3)
            q = e
            if forks and m > 1 and m % 3 == 0:
                side = 1 if rng.random() < 0.5 else -1
                twig(q, b + side * rng.uniform(0.6, 1.0), reach * rng.uniform(0.22, 0.42), -side * 0.4, light * rng.uniform(0.8, 1.05), False)
            rosette(q + rng.uniform(-2, 2, 2), 8.5, light * (0.72 + 0.40 * m / steps) * rng.uniform(0.85, 1.12))

    for layer, light in ((0, 0.52), (1, 0.98)):
        for k in range(15):
            t = (k + 0.5 + rng.uniform(-0.3, 0.3)) / 15
            p = axis[min(int(t * 39), 38)]
            reach = (205.0 * (1 - t) ** 0.6 + 34.0) * rng.uniform(0.55, 1.10) * min(1.0, 0.5 + t * 2.5)
            for side in (-1, 1):
                twig(p, side * math.radians(rng.uniform(48, 84)), reach, -side * rng.uniform(0.1, 0.7), light, True)
    for a, b in zip(axis[:-1], axis[1:]):
        s.line(a, b, (90, 70, 48), 3.0)
        rosette(b, 9, 0.90)
    return s.done(colour)


def tuft(seed, blades, tall, colours, flowers=(), seedheads=0):
    rng = np.random.default_rng(seed)
    s = Sheet(colours[0])
    for k in range(blades):
        x0 = 256 + rng.normal(0, 70)
        lean = (x0 - 256) * rng.uniform(0.3, 1.7) + rng.uniform(-70, 70)
        h = tall * rng.uniform(0.45, 1.0)
        c = np.array(colours[rng.integers(0, len(colours))]) * rng.uniform(0.7, 1.15) * (0.62 + 0.45 * k / blades)
        pts = [np.array([x0 + lean * t ** 1.8, 510 - h * (t - 0.12 * t ** 4 * abs(lean) / 120)]) for t in np.linspace(0, 1, 9)]
        if max(abs(p[0] - 256) for p in pts) > 248:
            continue
        for i, (a, b) in enumerate(zip(pts[:-1], pts[1:])):
            s.line(a, b, c * (0.7 + 0.07 * i), 5.2 * (1 - i / 9.0) + 1.2)
        if k > blades - seedheads:
            for t in np.linspace(0, 1, 9):
                q = np.clip(pts[-1] + np.array([rng.uniform(-6, 6), 40 * t]), 6, 506)
                s.line(q, q + np.array([rng.uniform(-6, 6), -9]), (168, 146, 96), 3.0)
    for (r, g, b), many, size in flowers:
        for k in range(many):
            x, y = 256 + rng.normal(0, 105), 510 - tall * rng.uniform(0.55, 1.02)
            x, y = np.clip(x, 24, 488), np.clip(y, 24, 488)
            s.line((256 + (x - 256) * 0.35, 508), (x, y), (72, 98, 40), 2.2)
            for a in np.linspace(0, 2 * math.pi, 7)[:-1]:
                e = np.array([x + size * math.cos(a), y + size * 0.7 * math.sin(a)])
                s.line((x, y), e, np.array([r, g, b]) * rng.uniform(0.85, 1.05), size * 0.55)
            s.line((x - 1, y), (x + 1, y), (226, 190, 70), size * 0.5)
    return s.done(colours[0])


def noise(size, cycles, octaves, seed, sharp=False):
    """Tiling noise: smoothly blown-up grids of random numbers, wrapped at the edges and summed."""
    rng = np.random.default_rng(seed)
    out = np.zeros((size, size), np.float32)
    amp = 1.0
    for o in range(octaves):
        c = cycles * 2 ** o
        if c > size // 2:
            break
        g = rng.random((c, c)).astype(np.float32)
        g = np.pad(g, 3, mode="wrap")
        k = size // c if size % c == 0 else size / c
        big = cv2.resize(g, (int(round((c + 6) * k)), int(round((c + 6) * k))), interpolation=cv2.INTER_CUBIC)
        a = int(round(3 * k))
        layer = big[a:a + size, a:a + size] - 0.5
        out += amp * (np.abs(layer) * -2 + 0.5 if sharp else layer)
        amp *= 0.55
    out = (out - out.mean()) / out.std()
    return np.clip(0.5 + out * 0.17, 0, 1)


def main():
    cells = [bough(3, (70, 90, 52), (98, 120, 66), 0.25, 13, twigs=19), bough(8, (64, 84, 50), (92, 114, 62), 0.4, 13, twigs=16),
             larch(21), beech(4),
             shoots(6), tuft(11, 120, 300, [(92, 112, 48), (118, 128, 60), (74, 98, 40), (146, 140, 84)]),
             tuft(12, 80, 270, [(88, 110, 46), (104, 122, 52), (74, 98, 40)],
                  flowers=(((236, 206, 62), 9, 10), ((238, 236, 228), 8, 11), ((112, 96, 190), 6, 9), ((208, 96, 150), 4, 9))),
             tuft(13, 70, 470, [(110, 124, 58), (138, 136, 76), (86, 106, 46), (160, 150, 96)], seedheads=26)]
    sheet = np.zeros((1024, 2048, 4), np.uint8)
    for i, c in enumerate(cells):
        sheet[(i // 4) * N:(i // 4) * N + N, (i % 4) * N:(i % 4) * N + N] = c
    Image.fromarray(sheet, "RGBA").save(os.path.join(OUT, "alpine_plants.png"), optimize=True)
    mix = np.dstack([noise(512, 4, 6, 1), noise(512, 8, 5, 2), noise(512, 8, 5, 3), noise(512, 32, 3, 4)])
    a = (mix * 255 + 0.5).astype(np.uint8)
    Image.fromarray(a, "RGBA").save(os.path.join(OUT, "noise_mix.png"), optimize=True)
    for f in ("alpine_plants.png", "noise_mix.png"):
        print(f, os.path.getsize(os.path.join(OUT, f)) // 1024, "KB")


if __name__ == "__main__":
    main()
