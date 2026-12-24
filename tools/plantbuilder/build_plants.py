"""Paints the pictures the mountain plants are built from, and the noise the mountain ground is mixed with.

    python tools/plantbuilder/build_plants.py

writes data/textures/alpine_plants.png (2048 x 1024, eight squares: two spruce boughs, a larch bough, a spray
of beech leaves; a shoot of dwarf pine, a tuft of grass, a tuft with flowers, a tall grass) and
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
        needles(s, rng, a, b, needle, tip, width, step)
        s.line(a, b, (84, 66, 48), 3.2)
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


def shoot(seed):
    """Dwarf pine: several thick upright shoots with long needles."""
    rng = np.random.default_rng(seed)
    s = Sheet((52, 74, 32))
    for layer, light in ((0, 0.5), (1, 0.75), (2, 1.05)):
        for k in range(7):
            x0 = 256 + rng.uniform(-60, 60)
            x1 = 256 + (k - 3) * 62 + rng.uniform(-22, 22)
            top = rng.uniform(40, 170) + 60 * (2 - layer) * 0.6
            mid = np.array([x1 * 0.75 + x0 * 0.25, 330.0])
            needles(s, rng, (x0, 505), mid, 34, (50, 68, 30), 2.0, 2.4, 48, light * 0.85)
            needles(s, rng, mid, (x1, top), 44, (62, 92, 36), 2.1, 2.0, 40, light)
    return s.done((52, 74, 32))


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
             bough(21, (98, 122, 58), (124, 146, 74), 0.15, 15, twigs=12, width=1.5, step=3.2), beech(4),
             shoot(6), tuft(11, 120, 300, [(92, 112, 48), (118, 128, 60), (74, 98, 40), (146, 140, 84)]),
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
