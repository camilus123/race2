"""Draws the twigs that hang on the trees: every needle and leaf of a twig is laid out in space, then the twig is
pictured from above. Colour with the outline, and which way each spot faces with how thick it is there.
Called by build_trees.py. The twig's foot is in the middle of the lower edge of its picture, its tip at the top."""
import numpy as np

CELL = 512          # pixels of one twig's picture
FINER = 4           # and it is drawn this much larger first


class Sheet:
    """One twig being drawn. Lengths are shares of the picture; z is towards the viewer."""
    def __init__(self):
        n = CELL * FINER
        self.n = n
        self.z = np.full((n, n), -9.0, np.float32)
        self.rgb = np.zeros((n, n, 3), np.float32)
        self.nor = np.zeros((n, n, 3), np.float32)
        self.count = np.zeros((n, n), np.float32)      # layers, for the thickness

    def _box(self, lo, hi):
        n = self.n
        x0, y0 = np.maximum(np.floor(lo * n).astype(int), 0)
        x1, y1 = np.minimum(np.ceil(hi * n).astype(int) + 1, n)
        if x1 <= x0 or y1 <= y0:
            return None
        yy, xx = np.mgrid[y0:y1, x0:x1]
        return slice(y0, y1), slice(x0, x1), (xx + 0.5) / n, (yy + 0.5) / n

    def _put(self, box, hit, z, rgb, nor, layer=1.0):
        ys, xs = box[0], box[1]
        self.count[ys, xs] += hit * layer
        top = hit & (z > self.z[ys, xs])
        self.z[ys, xs][top] = z[top]
        self.rgb[ys, xs][top] = rgb[top]
        self.nor[ys, xs][top] = nor[top]

    def rod(self, a, b, ra, rb, ca, cb):
        """A thin round thing from a to b (needle or twig)."""
        a, b = np.asarray(a, float), np.asarray(b, float)
        r = max(ra, rb)
        box = self._box(np.minimum(a[:2], b[:2]) - r, np.maximum(a[:2], b[:2]) + r)
        if box is None:
            return
        X, Y = box[2], box[3]
        d = b[:2] - a[:2]
        l = max(np.hypot(*d), 1e-6)
        u = d / l
        t = np.clip(((X - a[0]) * u[0] + (Y - a[1]) * u[1]) / l, 0, 1)
        off = -(X - a[0]) * u[1] + (Y - a[1]) * u[0]
        end = np.hypot(X - a[0] - d[0] * t, Y - a[1] - d[1] * t)
        w = ra + (rb - ra) * t
        hit = end < w
        s = np.clip(off / w, -1, 1)
        up = np.sqrt(np.maximum(1 - s * s, 0))
        z = a[2] + (b[2] - a[2]) * t + w * up
        slope = (b[2] - a[2]) / l
        nor = np.stack([-u[1] * s - u[0] * slope * up, u[0] * s - u[1] * slope * up, up], -1)
        rgb = np.asarray(ca) + (np.asarray(cb) - np.asarray(ca)) * t[..., None]
        self._put(box, hit, z, rgb, nor)

    def leaf(self, foot, way, across, l, w, rgb, rng):
        """A beech leaf: oval with a point, side veins, a little folded along its middle and wavy at its edge."""
        foot, way, across = (np.asarray(v, float) for v in (foot, way, across))
        c = foot[:2] + way[:2] * l * 0.5
        r = 0.5 * np.hypot(l * np.hypot(*way[:2]), w) + 0.004
        box = self._box(c - r, c + r)
        if box is None:
            return
        m = np.array([way[:2], across[:2]]).T
        if abs(np.linalg.det(m)) < 0.08:
            return
        q = np.linalg.inv(m)
        dx, dy = box[2] - foot[0], box[3] - foot[1]
        t = (q[0, 0] * dx + q[0, 1] * dy) / l
        s = (q[1, 0] * dx + q[1, 1] * dy) / (w * 0.5)
        inside = np.clip(t, 0, 1)
        shape = 1.03 * np.sin(np.pi * inside ** 0.86) ** 0.72 * (1 - 0.12 * inside)
        vein = np.abs(((inside * 8.0 - np.abs(s) * 1.5) % 1.0) - 0.5)
        edge = shape * (1 + 0.035 * np.cos((inside * 8.0 - 1.4) * 2 * np.pi))
        hit = (t > 0) & (t < 1) & (np.abs(s) < edge)
        fold = 0.30
        n = np.cross(way, across)
        n = n * np.sign(n[2] if n[2] else 1)
        ripple = 0.16 * np.cos((inside * 8.0 - np.abs(s) * 1.5) * 2 * np.pi)
        nor = n[None, None] - across[None, None] * (np.sign(s) * fold)[..., None] * -1 + way[None, None] * ripple[..., None]
        z = foot[2] + way[2] * l * t + across[2] * s * w * 0.5 + np.abs(s) * w * 0.5 * fold
        light = 1 - 0.20 * np.exp(-(vein / 0.10) ** 2) + 0.22 * np.exp(-(s / 0.07) ** 2)
        col = np.asarray(rgb)[None, None] * light[..., None] * (1 + 0.10 * (inside - 0.5))[..., None]
        self._put(box, hit, z, col, nor)

    def finish(self):
        """Smaller, with the shade deep in the twig: a spot with much of the twig above it is darker."""
        from scipy.ndimage import gaussian_filter, uniform_filter
        f = FINER
        cover = self.z > -8
        z = np.where(cover, self.z, np.nan)
        base = np.where(cover, self.z, 0)
        far = gaussian_filter(np.where(cover, 1.0, 0.0), 10)
        mean = gaussian_filter(base, 10) / np.maximum(far, 1e-3)
        deep = np.clip((mean - np.nan_to_num(z, nan=0)) * 26 + 0.12, 0, 0.55) * cover
        rgb = self.rgb * (1 - deep)[..., None]
        nor = self.nor / np.maximum(np.linalg.norm(self.nor, axis=-1, keepdims=True), 1e-6)
        def down(v):
            s = v.shape[0] // f
            return v.reshape(s, f, s, f, -1).mean((1, 3))
        a = down(cover[..., None].astype(np.float32))[..., 0]
        k = np.maximum(a, 1e-4)[..., None]
        rgb = down(rgb * cover[..., None]) / k
        nor = down(nor * cover[..., None]) / k
        thick = down((1 - np.exp(-0.55 * self.count))[..., None] * cover[..., None])[..., 0] / k[..., 0]
        # Clear parts take the colour of what is next to them, so that no rim shows.
        w = a[..., None].copy()
        fill_c, fill_n = rgb * w, nor * w
        sum_w = w.copy()
        for s in (2, 5, 14, 40, 120):
            miss = np.clip(1 - sum_w, 0, 1)
            bw = np.stack([gaussian_filter(w[..., 0], s)], -1) + 1e-6
            fill_c = np.where(a[..., None] > 0.02, rgb, fill_c)
            bc = np.stack([gaussian_filter((rgb * w)[..., i], s) for i in range(3)], -1) / bw
            bn = np.stack([gaussian_filter((nor * w)[..., i], s) for i in range(3)], -1) / bw
            use = (sum_w < 0.05) & (bw > 0.004)
            fill_c = np.where(use, bc, fill_c)
            fill_n = np.where(use, bn, np.where(a[..., None] > 0.02, nor, fill_n))
            sum_w = np.where(use, 1.0, np.maximum(sum_w, (a[..., None] > 0.02).astype(np.float32)))
        fill_n = fill_n / np.maximum(np.linalg.norm(fill_n, axis=-1, keepdims=True), 1e-6)
        # Row 0 is the top of a picture; the twig's foot is at the bottom.
        return [np.flipud(v) for v in (fill_c, a, fill_n, thick)]


def linear(r, g, b):
    c = np.array([r, g, b]) / 255.0
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def spruce(seed, long=False, young=False, dead=False):
    """A side twig of a spruce: a main shoot with shorter ones to both sides, needles all round each."""
    rng = np.random.default_rng(seed)
    s = Sheet()
    old = linear(60, 78, 48)
    fresh = linear(98, 120, 66)
    if young:
        old, fresh = linear(68, 90, 50), linear(110, 134, 70)
    wood = linear(98, 74, 52)
    if dead:
        wood = linear(104, 96, 84)
    shoots = []      # points, whether it is a tip
    def shoot(foot, way, l, bend, share):
        n = 7
        pts = [np.array(foot, float)]
        w = np.array(way, float)
        for k in range(n):
            w = w + np.array([bend[0], bend[1], bend[2]]) / n + rng.normal(0, 0.02, 3)
            w /= np.linalg.norm(w)
            pts.append(pts[-1] + w * l / n)
        shoots.append((np.array(pts), share))
        return np.array(pts)
    main = shoot((0.5, 0.0, 0.0), (rng.normal(0, 0.03), 1, 0), 0.95, (rng.normal(0, 0.08), 0, -0.05), 1.0)
    many = 11 if not long else 9
    for k in range(many):
        t = 0.06 + 0.86 * (k + rng.uniform(-0.25, 0.25)) / many
        side = 1 if k % 2 else -1
        at = main[0] + (main[-1] - main[0]) * t
        i = min(int(t * 7), 6)
        at = main[i] + (main[i + 1] - main[i]) * (t * 7 - i)
        a = np.radians(rng.uniform(38, 56) if not long else rng.uniform(24, 40))
        reach = (0.44 if not long else 0.40) * (1 - t) ** 0.65 * min(1, 0.62 + t * 2.2) + 0.05
        reach *= rng.uniform(0.75, 1.15) * (0.9 if dead else 1)
        way = np.array([side * np.sin(a), np.cos(a), rng.uniform(-0.25, 0.25)])
        p = shoot(at, way, reach, (-side * 0.30, 0.25, 0), 0.7)
        if reach > 0.26 and not young:
            for j in range(2 if reach < 0.34 else 4):
                tt = 0.22 + 0.6 * (j + rng.uniform(-0.2, 0.2)) / (2 if reach < 0.34 else 4)
                i = min(int(tt * 7), 6)
                at2 = p[i] + (p[i + 1] - p[i]) * (tt * 7 - i)
                sd = 1 if j % 2 else -1
                b = np.arctan2(way[0], way[1]) + sd * np.radians(rng.uniform(38, 55))
                shoot(at2, (np.sin(b), np.cos(b), rng.uniform(-0.3, 0.3)), reach * rng.uniform(0.30, 0.50) * (1.1 - tt * 0.6), (0, 0.1, 0), 0.5)
    for pts, share in shoots:
        l = np.linalg.norm(np.diff(pts, axis=0), axis=1).sum()
        for a, b, k in zip(pts[:-1], pts[1:], range(len(pts))):
            f = 1 - 0.75 * k / len(pts)
            s.rod(a, b, 0.0052 * share * f + 0.0014, 0.0052 * share * (f - 0.1) + 0.0014, wood * 0.9, wood)
        if dead and rng.uniform() < 0.8:
            continue
        n = int(l * (640 if not dead else 60))
        for k in range(n):
            t = (k + rng.uniform()) / n
            i = min(int(t * (len(pts) - 1)), len(pts) - 2)
            d = pts[i + 1] - pts[i]
            at = pts[i] + d * (t * (len(pts) - 1) - i)
            d = d / np.linalg.norm(d)
            side = np.cross(d, [0, 0, 1.0])
            side /= max(np.linalg.norm(side), 1e-6)
            up = np.cross(side, d)
            roll = rng.uniform(0, 2 * np.pi)
            # Needles stand off to the sides and upwards more than down.
            out = side * np.cos(roll) + up * (np.sin(roll) * 0.75 + 0.12)
            lean = rng.uniform(0.75, 1.25)
            way = d * lean + out
            way /= np.linalg.norm(way)
            long_n = 0.029 * rng.uniform(0.75, 1.15) * (1 - 0.35 * max(0, t - 0.85) / 0.15)
            new = np.clip((t - 0.45) * 1.7, 0, 1) * (0.75 if share < 0.9 else 0.9)
            c = old + (fresh - old) * new * rng.uniform(0.35, 1.0)
            c = c * rng.uniform(0.78, 1.2)
            if dead:
                c = linear(120, 88, 56) * rng.uniform(0.7, 1.1)
            s.rod(at, at + way * long_n, 0.0030, 0.0017, c * 0.88, c * 1.08)
    return s.finish()


def beech(seed, many=17, spread=1.0, light=1.0):
    """A beech twig: leaves to both sides of a zigzag shoot and of its side shoots, all nearly in one plane."""
    rng = np.random.default_rng(seed)
    s = Sheet()
    wood = linear(104, 92, 78)
    green = linear(68, 92, 48) * light
    bright = linear(96, 118, 62) * light
    def twig(foot, angle, l, leaves, thick):
        pts = [np.array(foot, float)]
        for k in range(leaves):
            a = angle + (0.20 if k % 2 else -0.20) + rng.normal(0, 0.05)
            pts.append(pts[-1] + np.array([np.sin(a), np.cos(a), rng.normal(0, 0.08)]) * l / leaves)
        for k in range(leaves):
            s.rod(pts[k], pts[k + 1], thick * (1 - 0.7 * k / leaves) + 0.0012, thick * (1 - 0.7 * (k + 1) / leaves) + 0.0012, wood, wood)
        for k in range(1, leaves + 1):
            side = 1 if k % 2 else -1
            a = angle + side * np.radians(rng.uniform(42, 66)) if k < leaves else angle + rng.normal(0, 0.15)
            size = rng.uniform(0.098, 0.138) * (0.82 + 0.3 * np.sin(np.pi * k / (leaves + 1)))
            tilt = rng.normal(0, 0.22)
            way = np.array([np.sin(a), np.cos(a), rng.normal(-0.12, 0.16)])
            way /= np.linalg.norm(way)
            across = np.cross(way, [0, 0, 1.0])
            across /= np.linalg.norm(across)
            across = across * np.cos(tilt) + np.array([0, 0, 1.0]) * np.sin(tilt)
            c = (green + (bright - green) * rng.uniform(0, 1) ** 1.6) * rng.uniform(0.82, 1.15)
            foot2 = pts[k] + np.array([0, 0, rng.uniform(0.0, 0.03)])
            s.leaf(foot2 + way * 0.012, way, across, size, size * rng.uniform(0.60, 0.70), c, rng)
        return pts
    main = twig((0.5, 0.0, 0.0), rng.normal(0, 0.05), 0.80, many, 0.0062)
    for k in range(8):
        i = 1 + k * 2
        if i >= len(main) - 2:
            break
        side = 1 if k % 2 else -1
        l = 0.34 * (1 - i / many) ** 0.6 * spread * rng.uniform(0.8, 1.15) + 0.05
        twig(main[i], side * np.radians(rng.uniform(42, 60)), l, max(3, int(l * 24)), 0.0036)
    return s.finish()


def larch(seed, upright=False):
    """A larch twig as it hangs: a long thin shoot with a few thinner ones, and on them small tufts of soft needles
    some way apart, so that one sees through. At its young end the needles stand singly."""
    rng = np.random.default_rng(seed)
    s = Sheet()
    wood = linear(142, 112, 72)
    old, fresh = linear(88, 116, 54), linear(122, 148, 70)
    shoots = []
    def shoot(foot, way, l, bend):
        pts, w = [np.array(foot, float)], np.array(way, float)
        for k in range(10):
            w = w + np.array(bend) / 10 + rng.normal(0, 0.035, 3)
            w /= np.linalg.norm(w)
            pts.append(pts[-1] + w * l / 10)
        shoots.append((np.array(pts), l))
        return np.array(pts)
    main = shoot((0.5, 0.0, 0.0), (rng.normal(0, 0.05), 1, 0), 0.94, (rng.normal(0, 0.2), 0.2, 0))
    many = 14 if not upright else 15
    for k in range(many):
        t = 0.04 + 0.84 * (k + rng.uniform(-0.3, 0.3)) / many
        side = 1 if k % 2 else -1
        i = min(max(int(t * 10), 0), 9)
        at = main[i] + (main[i + 1] - main[i]) * (t * 10 - i)
        a = np.radians(rng.uniform(38, 66) if not upright else rng.uniform(40, 64))
        shoot(at, (side * np.sin(a), np.cos(a), rng.uniform(-0.3, 0.3)), (0.40 * (1 - t) ** 0.6 + 0.08) * rng.uniform(0.65, 1.2), (-side * 0.35, 0.45, 0))
    def needle(at, way, l, c):
        s.rod(at, at + way * l, 0.0021, 0.0011, c * 0.88, c * 1.08)
    for pts, l in shoots:
        for a, b, k in zip(pts[:-1], pts[1:], range(len(pts))):
            f = 1 - 0.7 * k / 10
            r = (0.0042 if l > 0.8 else 0.0026) * f + 0.0010
            s.rod(a, b, r, r, wood * 0.85, wood)
        n = int(l * 34)
        for k in range(n):                     # the tufts
            t = (k + rng.uniform(0.2, 0.8)) / n * 0.90
            i = min(int(t * 10), 9)
            at = pts[i] + (pts[i + 1] - pts[i]) * (t * 10 - i)
            d = unit3(pts[i + 1] - pts[i])
            c0 = (old + (fresh - old) * rng.uniform(0, 1)) * rng.uniform(0.85, 1.15)
            lie = unit3(np.array([-d[1], d[0], 0]) * (1 if k % 2 else -1) + rng.normal(0, 0.45, 3))
            for q in range(26):
                w = unit3(lie * rng.uniform(0.0, 1.0) + rng.normal(0, 0.62, 3) + d * 0.15)
                needle(at + lie * 0.004, w, 0.040 * rng.uniform(0.7, 1.1), c0 * rng.uniform(0.85, 1.15))
        for k in range(int(l * 70)):           # and the single ones at the end
            t = 1 - 0.28 * rng.uniform()
            i = min(int(t * 10), 9)
            at = pts[i] + (pts[i + 1] - pts[i]) * (t * 10 - i)
            d = unit3(pts[i + 1] - pts[i])
            needle(at, unit3(d * 0.8 + rng.normal(0, 0.6, 3)), 0.030 * rng.uniform(0.7, 1.1), fresh * rng.uniform(0.85, 1.15))
    return s.finish()


def pine(seed):
    """The end of a dwarf pine's branch: two or three thick shoots, each a dense brush of long needles in pairs."""
    rng = np.random.default_rng(seed)
    s = Sheet()
    wood = linear(112, 88, 66)
    old, fresh = linear(66, 90, 46), linear(98, 124, 58)
    for x, a, l, z in ((0.5, 0.0, 0.80, 0.02), (0.5, -0.50, 0.58, 0.0), (0.5, 0.55, 0.52, 0.0), (0.5, 0.25, 0.62, -0.03)):
        pts, w = [np.array([x, 0.0, z])], np.array([np.sin(a), np.cos(a), 0.0])
        for k in range(8):
            w = unit3(w + np.array([-w[0] * 0.10, 0.05, 0]) + rng.normal(0, 0.02, 3))
            pts.append(pts[-1] + w * l / 8)
        pts = np.array(pts)
        for a0, b0, k in zip(pts[:-1], pts[1:], range(8)):
            s.rod(a0, b0, 0.0095 - 0.0006 * k, 0.0089 - 0.0006 * k, wood * 0.9, wood)
        n = int(l * 520)
        for k in range(n):
            t = 0.22 + 0.78 * (k + rng.uniform()) / n
            i = min(int(t * 8), 7)
            d = unit3(pts[i + 1] - pts[i])
            at = pts[i] + (pts[i + 1] - pts[i]) * (t * 8 - i)
            side = unit3(np.cross(d, [0, 0, 1.0]))
            up = np.cross(side, d)
            roll = rng.uniform(0, 2 * np.pi)
            out = side * np.cos(roll) + up * (np.sin(roll) * 0.8 + 0.1)
            way = unit3(d * rng.uniform(0.75, 1.5) + out)
            c = (old + (fresh - old) * np.clip((t - 0.5) * 2, 0, 1) * rng.uniform(0.3, 1.0)) * rng.uniform(0.78, 1.2)
            for two in (-1, 1):
                w2 = unit3(way + side * 0.05 * two)
                s.rod(at, at + w2 * 0.115 * rng.uniform(0.8, 1.1), 0.0034, 0.0020, c * 0.88, c * 1.08)
    return s.finish()


def blade(s, foot, way, across, l, w, rgb, bend=0.0, point=1.4):
    """A leaf with a smooth edge: widest near its foot, bent sideways a little."""
    way, across = np.asarray(way, float), np.asarray(across, float)
    c = np.asarray(foot[:2]) + way[:2] * l * 0.5
    r = 0.5 * np.hypot(l, w) + abs(bend) * l + 0.004
    box = s._box(c - r, c + r)
    if box is None:
        return
    m = np.array([way[:2], across[:2]]).T
    if abs(np.linalg.det(m)) < 0.08:
        return
    q = np.linalg.inv(m)
    dx, dy = box[2] - foot[0], box[3] - foot[1]
    t = (q[0, 0] * dx + q[0, 1] * dy) / l
    v = (q[1, 0] * dx + q[1, 1] * dy) - bend * l * np.clip(t, 0, 1) ** 2
    inside = np.clip(t, 0, 1)
    half = w * 0.5 * np.clip(inside * 7, 0, 1) ** 0.5 * (1 - inside ** point) ** 0.8 + 1e-6
    hit = (t > 0) & (t < 1) & (np.abs(v) < half)
    n = np.cross(way, across)
    n = n * np.sign(n[2] if n[2] else 1)
    side = v / half
    nor = n[None, None] + across[None, None] * (side * 0.35)[..., None]
    light = 0.92 + 0.16 * (side > 0) - 0.18 * np.exp(-(side / 0.12) ** 2)
    s._put(box, hit, foot[2] + way[2] * l * t, np.asarray(rgb)[None, None] * light[..., None], nor)


def fern(seed):
    """A frond: a stem with leaflets to both sides, each cut into small lobes."""
    rng = np.random.default_rng(seed)
    s = Sheet()
    stem, green, tip = linear(118, 128, 66), linear(84, 118, 48), linear(112, 142, 62)
    y, side = 0.13, 1
    s.rod((0.5, 0, 0.02), (0.5, 0.97, 0.02), 0.0075, 0.0016, stem * 0.8, stem)
    while y < 0.965:
        k = (y - 0.13) / 0.84
        l = 0.29 * np.sin(np.pi * min(0.30 + 0.70 * k, 1.0)) ** 0.75 * (1 - 0.35 * k) + 0.012
        for sd in (-1, 1):
            a = np.radians(76 - 26 * k + rng.uniform(-3, 3)) * sd
            way = np.array([np.sin(a), np.cos(a), rng.uniform(-0.08, 0.08)])
            at = np.array([0.5, y + rng.uniform(-0.003, 0.003), 0.0])
            c = (green + (tip - green) * k) * rng.uniform(0.85, 1.12)
            s.rod(at, at + way * l * 0.97, 0.0028, 0.0010, c * 0.8, c * 0.9)
            n = max(3, int(l / 0.0165))
            for j in range(n):
                u = (j + 0.6) / n
                w = (0.030 * (1 - u) ** 0.7 + 0.004) * (0.55 + 0.45 * min(1, l / 0.25))
                for sd2 in (-1, 1):
                    b = a + sd2 * np.radians(62)
                    d2 = np.array([np.sin(b), np.cos(b), 0.0])
                    blade(s, at + way * l * u, d2, [d2[1], -d2[0], 0], w, 0.0125, c * rng.uniform(0.92, 1.08), 0.0, 2.2)
        y += 0.054 * (1 - 0.45 * k)
    return s.finish()


def spray(seed, leaf, leaves, green, bright, wood, narrow=0.62):
    """A leafy branch of a bush or of low undergrowth: oval leaves to both sides of a stem that forks."""
    rng = np.random.default_rng(seed)
    s = Sheet()
    def twig(foot, angle, l, n, thick, depth):
        pts = [np.array(foot, float)]
        for k in range(n):
            angle += rng.normal(0, 0.09)
            pts.append(pts[-1] + np.array([np.sin(angle), np.cos(angle), rng.normal(0, 0.05)]) * l / n)
            s.rod(pts[-2], pts[-1], thick * (1 - 0.6 * k / n) + 0.001, thick * (1 - 0.6 * (k + 1) / n) + 0.001, wood, wood)
        for k in range(1, n + 1):
            for sd in ((1, -1) if k % 3 else (1, -1, 0)):
                if depth == 0 and k < n * 0.25:
                    continue
                a = angle + sd * np.radians(rng.uniform(35, 75)) + rng.normal(0, 0.15)
                size = leaf * rng.uniform(0.75, 1.2)
                tilt = rng.normal(0, 0.35)
                way = unit3(np.array([np.sin(a), np.cos(a), rng.normal(0, 0.25)]))
                across = unit3(np.cross(way, [0, 0, 1.0]))
                across = across * np.cos(tilt) + np.array([0, 0, 1.0]) * np.sin(tilt)
                c = (green + (bright - green) * rng.uniform(0, 1) ** 1.5) * rng.uniform(0.82, 1.15)
                s.leaf(pts[k] + np.array([0, 0, rng.uniform(0, 0.04)]), way, across, size, size * narrow * rng.uniform(0.9, 1.1), c, rng)
        if depth < 1:
            for k in range(1, n - 1):
                sd = 1 if k % 2 else -1
                twig(pts[k], angle + sd * np.radians(rng.uniform(28, 52)), l * 0.52 * (1.1 - 0.7 * k / n), max(3, int(n * 0.5)), thick * 0.55, depth + 1)
    twig((0.5, 0, 0), rng.normal(0, 0.05), 0.82, leaves, 0.0075, 0)
    return s.finish()


def herb(seed):
    """A tuft of alpine flowers: narrow leaves at the foot and thin stalks with yellow, white and violet heads."""
    rng = np.random.default_rng(seed)
    s = Sheet()
    green = linear(92, 120, 56)
    for k in range(26):
        a = rng.normal(0, 0.55)
        blade(s, np.array([0.5 + a * 0.10, 0.0, rng.uniform(-0.05, 0.05)]), [np.sin(a), np.cos(a), 0], [np.cos(a), -np.sin(a), 0], rng.uniform(0.22, 0.46), rng.uniform(0.018, 0.034), green * rng.uniform(0.75, 1.15), rng.normal(0, 0.12))
    for k in range(9):
        a = (k - 4) * 0.085 + rng.normal(0, 0.03)
        l = rng.uniform(0.52, 0.90)
        foot = np.array([0.5 + (k - 4) * 0.012, 0, 0.06])
        head = foot + np.array([np.sin(a), np.cos(a), 0]) * l
        s.rod(foot, head, 0.0032, 0.0024, green * 0.8, green)
        colour = [linear(238, 204, 52), linear(236, 236, 226), linear(132, 96, 186)][(k * 2) % 3]
        petals, r = 9, rng.uniform(0.026, 0.040)
        for j in range(petals):
            b = 2 * np.pi * j / petals + rng.normal(0, 0.08)
            d = np.array([np.sin(b), np.cos(b) * 0.7, 0.25])
            blade(s, head + np.array([0, 0, 0.02]), d, [np.cos(b), -np.sin(b) * 0.7, 0], r, r * 0.52, colour * rng.uniform(0.88, 1.05), 0, 3.0)
        s.rod(head + np.array([0, 0, 0.04]), head + np.array([0.0005, 0, 0.04]), r * 0.26, r * 0.26, linear(200, 150, 40), linear(200, 150, 40))
    return s.finish()


def unit3(v):
    return v / max(np.linalg.norm(v), 1e-9)


CELLS = [lambda: spruce(11), lambda: spruce(12, long=True), lambda: spruce(13, young=True), lambda: spruce(14, dead=True),
         lambda: beech(21), lambda: beech(22, 15, 1.1), lambda: beech(23, 16, 0.95, 1.10), lambda: beech(24, 18, 1.0, 0.92),
         lambda: larch(31), lambda: larch(32), lambda: larch(33, upright=True), lambda: pine(34),
         lambda: fern(41), lambda: spray(42, 0.150, 7, linear(74, 100, 46), linear(112, 136, 62), linear(106, 88, 68)),
         lambda: spray(43, 0.082, 9, linear(66, 98, 44), linear(104, 128, 56), linear(98, 112, 60), 0.55), lambda: herb(44)]
COLUMNS = 4


def srgb(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)


def sheets(CELLS=CELLS):
    """Colour + outline, and facing (x, y) + thickness, for all twigs, as 8 bit pictures."""
    rows = (len(CELLS) + COLUMNS - 1) // COLUMNS
    colour = np.zeros((rows * CELL, COLUMNS * CELL, 4), np.float32)
    relief = np.zeros((rows * CELL, COLUMNS * CELL, 4), np.float32)
    for k, draw in enumerate(CELLS):
        c, a, n, t = draw()
        y, x = k // COLUMNS * CELL, k % COLUMNS * CELL
        colour[y:y + CELL, x:x + CELL] = np.dstack([srgb(c), a])
        relief[y:y + CELL, x:x + CELL] = np.dstack([n[..., 0] * 0.5 + 0.5, n[..., 1] * 0.5 + 0.5, t, np.ones_like(t)])
    return [(np.clip(v, 0, 1) * 255 + 0.5).astype(np.uint8) for v in (colour, relief)]


if __name__ == "__main__":
    import sys
    from PIL import Image
    c, r = sheets()
    Image.fromarray(c).save(sys.argv[1] + "_c.png")
    Image.fromarray(r[..., :3]).save(sys.argv[1] + "_n.png")
    back = np.full(c.shape[:2] + (3,), 150.0)
    a = c[..., 3:] / 255.0
    Image.fromarray((back * (1 - a) + c[..., :3] * a).astype(np.uint8)).save(sys.argv[1] + "_look.png")
