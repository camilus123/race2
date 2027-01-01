"""The paint and the wear of the driven road.

    python -X utf8 tools/trackbuilder/ljubljana/build_paint.py        (after road.py)

Reads paint.txt, moves its lines onto the paint in the aerial photo, and writes two files the road shader looks up
by metres along and across the road:
  paint.bin   how far every place is from the edge of the paint, 20 cm apart along and 5 across (white and yellow, not
              packed: that gave the lines bumps of a centimetre), and an average for the distance, packed for the graphics card
  wear.png    one pixel for each metre along and 25 cm across: wheel tracks, how light the asphalt is, how far
              something above keeps rain and snow off, and where the ribbon is pavement
With --check it also draws the paint over the photo into roads/paint."""
from common import *
import json, struct, zlib
import numpy as np
import cv2
from scipy.ndimage import gaussian_filter1d, map_coordinates, uniform_filter1d, percentile_filter
from scipy.sparse import diags, identity
from scipy.sparse.linalg import spsolve
from PIL import Image
from refine import normals

RES, HALF, ROW_M, MARGIN = 0.1, 11.2, 1600, 5          # metres: texel, half width, length of a row, overlap
ACROSS = 0.05                                           # metres of a texel across: painted lines are 12 cm wide
REACH = 0.4                                             # metres of distance the 8 bits cover, each way
DASH = {"c": (5, 5, .12), "m": (6, 12, .15), "k": (3, 3, .3), "j": (1, 1, .12), "yk": (1, 1, .12)}
SOLID = {"s": .12, "e": .2, "t": .3, "y": .12}
Image.MAX_IMAGE_PIXELS = None


exact = set()                                           # numbers of the lines that stay as given ("!" in paint.txt)


def read():
    out = []
    for raw in open(os.path.join(HERE, "paint.txt"), encoding="utf-8"):
        w = raw.split("#")[0].split()
        if not w:
            continue
        if w[0] == "L" or w[0] == "P":
            p = np.array([[float(v) for v in q.split(":")] for q in w[2:]])
            if (np.diff(p[:, 0]) <= 0).any():
                raise SystemExit("paint.txt: metres must grow: " + raw)
            if w[1][-1] == "!":
                exact.add(len(out))
            out.append((w[0], w[1].rstrip("!"), p))
        elif w[0] == "A":
            out.append(("A", float(w[1]), [q.split("@") for q in w[2:]]))
        else:
            out.append((w[0], None, np.array([float(v) for v in w[1:]])))
    return out


# --- the photo along the road

_tiles = {}


def photo(x, y):
    """Brightness 0..255 of the aerial photo at places (EPSG 3794)."""
    out = np.zeros(x.shape, np.float32)
    e, n = (x // 500 * 500).astype(int), (y // 500 * 500).astype(int)
    for a, b in np.unique(np.column_stack([e.ravel(), n.ravel()]), axis=0):
        if (a, b) not in _tiles:
            f = os.path.join(RAW, "dof025", f"{a}_{b}.png")
            _tiles[a, b] = np.asarray(Image.open(f).convert("L"), np.float32) if os.path.exists(f) else None
        t, m = _tiles[a, b], (e == a) & (n == b)
        if t is not None:
            out[m] = map_coordinates(t, [(b + 500 - y[m]) * 4 - .5, (x[m] - a) * 4 - .5], order=1, mode="nearest")
    return out


def along_photo(line, half=16.0, ds=0.25, do=0.125):
    f = os.path.join(RAW, "work", "along_photo.npy")
    s, o = np.arange(0, len(line) - 1.01, ds), np.arange(half, -half, -do)
    if os.path.exists(f):
        a = np.load(f)
        if a.shape == (len(s), len(o)):
            return s, o, a
    nn, parts = normals(line), []
    for a in range(0, len(s), 2000):
        q = s[a:a + 2000]
        i = q.astype(int)
        t = (q - i)[:, None]
        p = line[i] * (1 - t) + line[i + 1] * t
        d = nn[i] * (1 - t) + nn[i + 1] * t
        parts.append(photo(p[:, :1] + d[:, :1] * o, p[:, 1:] + d[:, 1:] * o))
    a = np.concatenate(parts)
    os.makedirs(os.path.dirname(f), exist_ok=True)
    np.save(f, a)
    return s, o, a


def ridges(a):
    """How much brighter a place is than both sides of it 60 cm away, in parts of the brightness there."""
    g = gaussian_filter1d(a, 1.2, axis=1)
    side = np.maximum(np.roll(g, 5, axis=1), np.roll(g, -5, axis=1))
    return np.clip(g - side, 0, 25) / np.clip(g, 40, 255) * 100


def even(v, reach):
    """A row of values, one per metre, without bends shorter than some 4 x reach; its ends keep their direction."""
    n = len(v)
    if n < 5:
        return v
    D = diags([1.0, -2.0, 1.0], [0, 1, 2], shape=(n - 2, n))
    return spsolve((identity(n) + reach ** 4 * (D.T @ D)).tocsc(), v)


def join(items):
    """Lines that go on in another style (solid, then dashed) belong together: lists of the numbers of their items."""
    lines = [i for i, q in enumerate(items) if q[0] == "L" and q[1] != "yk" and i not in exact]
    after, before = {}, set()
    for i in lines:
        m, o = items[i][2][-1]
        for j in lines:
            m2, o2 = items[j][2][0]
            if j != i and j not in before and -.5 <= m2 - m <= 14 and abs(o2 - o) < .13 + .012 * (m2 - m):
                after[i] = j
                before.add(j)
                break
    out = []
    for i in lines:
        if i not in before:
            out.append([i])
            while out[-1][-1] in after:
                out[-1].append(after[out[-1][-1]])
    return out


def laid(items, R, covered):
    """Offsets every metre of all lines, straight or in even bends as a paint machine draws them. The places in
    paint.txt are 10 to 100 m apart and the paint found in the photo wavers by a hand's breadth."""
    out = {}
    for chain in join(items):
        got = [snap(items[i][2], items[i][1], R, covered) for i in chain]
        m = np.concatenate([items[i][2][:, 0] for i in chain])
        m = np.maximum.accumulate(m + np.arange(len(m)) * 1e-6)
        at = np.arange(got[0][0][0], got[-1][0][-1] + 1)
        given = np.interp(at, m, np.concatenate([items[i][2][:, 1] for i in chain]))
        moved = np.interp(at, np.concatenate([q[0] + k * 1e-6 for k, q in enumerate(got)]), np.concatenate([q[2] for q in got]))
        want = given + even(moved, 30.0)
        # Long bends where the line only wanders, shorter ones where it swings over to make room for a lane.
        wide, short = even(want, 28.0), even(want, 7.0)
        swing = gaussian_filter1d(np.abs(wide - short), 6.0, mode="nearest")
        swing = gaussian_filter1d(np.clip((swing - .05) / .10, 0, 1), 9.0, mode="nearest")
        line = wide * (1 - swing) + short * swing
        for i, q in zip(chain, got):
            out[i] = (q[0], np.interp(q[0], at, line))
    for i in exact:
        p = items[i][2]
        m = np.arange(np.ceil(p[0, 0]), p[-1, 0] + .5)
        out[i] = (m, even(np.interp(m, p[:, 0], p[:, 1]), 2.0))
    return out


def snap(p, style, R, covered):
    """Offsets every metre along a line, and how far each has to move, half a metre at most, to where the photo shows paint."""
    m = np.arange(np.ceil(p[0, 0]), p[-1, 0] + .5)
    o = np.interp(m, p[:, 0], p[:, 1])
    if style in ("j", "d", "y", "yk") or len(m) < 8:
        return m, o, np.zeros(len(m))
    k = np.arange(-6, 7) * 0.08
    window = 25 if style in DASH else 9
    rows = np.clip(m * 4, 0, R.shape[0] - 1)
    resp = np.stack([map_coordinates(R, [rows, (16 - (o + d)) / 0.125], order=1, mode="nearest") for d in k], 1)
    resp = uniform_filter1d(np.minimum(resp, 16), window, axis=0, mode="nearest")
    for a, b in covered:
        resp[(m > a - 6) & (m < b + 6)] = 0
    cost = -resp + 3.0 * (k / 0.48) ** 2
    move = 260.0 * (k[:, None] - k[None]) ** 2
    best, back = cost[0], np.zeros((len(m), len(k)), int)
    for i in range(1, len(m)):
        c = best[None] + move
        back[i] = c.argmin(1)
        best = c.min(1) + cost[i]
    j = np.zeros(len(m), int)
    j[-1] = best.argmin()
    for i in range(len(m) - 1, 0, -1):
        j[i - 1] = back[i, j[i]]
    return m, o, gaussian_filter1d(k[j], 12.0, mode="nearest")


# --- drawing into a field of distances; field[along, across], across from the left

class Field:
    def __init__(self, metres):
        self.n = int(round(metres / RES)) + 1
        self.o = HALF - (np.arange(int(round(2 * HALF / ACROSS))) + .5) * ACROSS
        self.d = [np.full((self.n, len(self.o)), 9.0, np.float32) for _ in range(2)]        # white, yellow

    def put(self, a, d, yellow=False, o0=None, o1=None):
        f = self.d[1 if yellow else 0]
        cut = (slice(a, a + d.shape[0]), slice(o0, o1))
        np.minimum(f[cut], d, out=f[cut])

    def line(self, m, o, width, dash=None, phase=0.0, yellow=False):
        a, b = int(np.ceil(m[0] / RES)), min(int(m[-1] / RES), self.n - 1)
        s = np.arange(a, b + 1) * RES
        c = np.interp(s, m, o)
        lo, hi = max(int((HALF - c.max() - 1) / ACROSS), 0), min(int((HALF - c.min() + 1) / ACROSS) + 1, len(self.o))
        slope = np.gradient(c, RES) if len(c) > 1 else np.zeros(1)
        d = np.abs(self.o[None, lo:hi] - c[:, None]) / np.sqrt(1 + slope ** 2)[:, None] - width / 2
        end = np.maximum(m[0] - s, s - m[-1])
        if dash:
            on, off = dash
            x = (s - phase) % (on + off)
            end = np.maximum(end, np.abs(x - on / 2) - on / 2)
        self.put(a, np.maximum(d, end[:, None]).astype(np.float32), yellow, lo, hi)

    def poly(self, p, yellow=False):
        p = np.asarray(p, float)
        a, b = max(int((p[:, 0].min() - .5) / RES), 0), min(int((p[:, 0].max() + .5) / RES) + 1, self.n)
        lo, hi = max(int((HALF - p[:, 1].max() - .5) / ACROSS), 0), min(int((HALF - p[:, 1].min() + .5) / ACROSS) + 1, len(self.o))
        if b <= a or hi <= lo:
            return
        x, y = np.arange(a, b)[:, None] * RES, self.o[None, lo:hi]
        best, inside = np.full((b - a, hi - lo), 9.0), np.zeros((b - a, hi - lo), bool)
        for (x0, y0), (x1, y1) in zip(p, np.roll(p, -1, axis=0)):
            dx, dy = x1 - x0, y1 - y0
            t = np.clip(((x - x0) * dx + (y - y0) * dy) / max(dx * dx + dy * dy, 1e-9), 0, 1)
            best = np.minimum(best, np.hypot(x - x0 - t * dx, y - y0 - t * dy))
            cross = (y0 > y) != (y1 > y)
            if dy != 0:
                inside ^= cross & (x < x0 + (y - y0) * dx / dy)
        self.put(a, np.where(inside, -best, best).astype(np.float32), yellow, lo, hi)


def arrow(kind):
    """Polygons of an arrow pointing along the road: metres forward, metres to the left."""
    straight = [[(0, .09), (3.4, .09), (3.4, -.09), (0, -.09)], [(3.2, .42), (5.2, 0), (3.2, -.42)]]
    turn = [[(0, .09), (2.5, .09), (3.5, .62), (3.9, .44), (2.7, -.09), (0, -.09)], [(3.2, .85), (5.0, .98), (4.35, .16)]]
    branch = [[(1.2, .05), (2.2, .62), (2.6, .44), (1.6, -.09), (1.2, -.09)], [(1.9, .85), (3.6, .98), (3.0, .16)]]
    if kind == "S":
        return straight
    if kind[0] == "M":
        out = [[(0, -1.2), (1.4, -1.2), (3.9, .35), (2.5, .35)], [(2.1, .55), (5.2, 1.25), (4.4, -.25)]]
        return out if kind == "ML" else [[(x, -y) for x, y in q] for q in out]
    out = []
    if "S" in kind:
        out += straight
    for side, letter in ((1, "L"), (-1, "R")):
        if letter in kind:
            out += [[(x, y * side) for x, y in q] for q in (branch if len(kind) > 1 else turn)]
    return out


def bc4(a):
    """Packs a picture of bytes, 4 x 4 at a time, the way graphics cards read it (BC4)."""
    h, w = a.shape
    b = a.reshape(h // 4, 4, w // 4, 4).transpose(0, 2, 1, 3).reshape(-1, 16).astype(np.int32)
    hi, lo = b.max(1), b.min(1)
    span = np.maximum(hi - lo, 1)
    q = np.clip(((hi[:, None] - b) * 14 + span[:, None]) // (2 * span[:, None]), 0, 7)      # 0 = high ... 7 = low
    code = np.where(q == 0, 0, np.where(q == 7, 1, q + 1)).astype(np.uint64)
    bits = np.zeros(len(b), np.uint64)
    for i in range(16):
        bits |= code[:, i] << np.uint64(3 * i)
    out = np.empty((len(b), 8), np.uint8)
    out[:, 0], out[:, 1] = hi, lo
    for i in range(6):
        out[:, 2 + i] = (bits >> np.uint64(8 * i)) & np.uint64(255)
    return out


def bc5(r, g):
    return np.concatenate([bc4(r), bc4(g)], axis=1).tobytes()


def fold(f, res):
    """Lays the long strip into rows of 1600 m, each with 5 m of its neighbours at both ends. f[along, across]."""
    per, over = int(ROW_M / res), int(MARGIN / res)
    rows = (f.shape[0] - 1) // per + 1
    wide = {0.1: 16384, 0.2: 8192}[res]
    out = np.full((rows * f.shape[1], wide), 9.0, np.float32)
    for r in range(rows):
        i = np.arange(wide) - over + r * per
        ok = (i >= 0) & (i < f.shape[0])
        out[r * f.shape[1]:(r + 1) * f.shape[1], ok] = f[i[ok]].T
    return out


def main():
    d = np.load(os.path.join(OUT, "road.npz"))
    info = json.load(open(os.path.join(OUT, "road.json"), encoding="utf-8"))
    line, width = d["line"], d["width"]
    n = len(line)
    items = read()
    s, o, img = along_photo(line)
    R = ridges(img).astype(np.float32)
    tunnels = [(a, b) for a, b, kind, _ in info["covered"]]
    F = Field(n - 1)
    white, moved, lines = 0, [], []
    paths = laid(items, R, tunnels)
    for i, (kind, a, p) in enumerate(items):
        if kind == "L":
            m, off = paths[i] if i in paths else snap(p, a, R, tunnels)[:2]
            moved.append(np.abs(off - np.interp(m, p[:, 0], p[:, 1])))
            if a not in ("j", "yk"):
                lines.append((m, off))
            yellow = a[0] == "y"
            if a == "d":
                F.line(m, off + .13, .12)
                F.line(m, off - .13, .12)
            elif a in SOLID:
                F.line(m, off, SOLID[a], yellow=yellow)
            else:
                on, gap, w = DASH[a]
                phase = 0.0
                if a in "cmk" and len(m) > 2 * (on + gap):        # the dashes where the photo has them
                    q = np.arange(m[0], m[-1], .25)
                    r = map_coordinates(R, [np.clip(q * 4, 0, len(R) - 1), (16 - np.interp(q, m, off)) / .125], order=1)
                    phase = max(np.arange(0, on + gap, .25), key=lambda f: r[(q - f) % (on + gap) < on].mean())
                F.line(m, off, w, (on, gap), phase, yellow)
        elif kind == "S":
            a, x, b, y = p
            F.poly([(a - .25, x), (a + .25, x), (b + .25, y), (b - .25, y)])
        elif kind in "ZB":
            a, x, b, y = p[:4]
            long = p[4] if kind == "Z" else .5
            for c in np.arange(max(x, y) - .35, min(x, y) + .2, -1.0):
                at = [np.interp(v, [y, x], [b, a]) for v in (c + .25, c - .25)]
                F.poly([(at[0] - long / 2, c + .25), (at[0] + long / 2, c + .25), (at[1] + long / 2, c - .25), (at[1] - long / 2, c - .25)])
        elif kind == "A":
            fast = a < 6005
            for name, off in p:
                back = name[0] == "-"
                for q in arrow(name.strip("-")):
                    q = np.array(q)
                    if name[-2:-1] != "M":
                        q[:, 0] = (q[:, 0] - 2.6) * (1.9 if fast else 1.15)
                        q[:, 1] *= 1.35 if fast else 1.0
                    else:
                        q[:, 0] -= 2.6
                    q *= -1 if back else 1
                    F.poly(q + [a, float(off)])
        elif kind == "H":
            q = p.reshape(-1, 3)

            def border(v, k):
                """The edge at metre v: the line laid along it, so that no bar ends short of its line or beyond it."""
                e = np.interp(v, q[:, 0], q[:, k])
                near = [np.interp(v, *paths[j]) for j in paths if items[j][1] in SOLID and paths[j][0][0] - 1 <= v <= paths[j][0][-1] + 1]
                near = min(near, key=lambda o: abs(o - e), default=e)
                return near if abs(near - e) < .6 else e

            for c in np.arange(q[0, 0], q[-1, 0] + 2, 1.9 if q[0, 0] > 6100 else 3.4):
                u, l = border(c, 1), border(c, 2)
                lean = (u - l) * (.7 if q[0, 0] > 6100 else 1.0)
                wide = .55 if q[0, 0] > 6100 else .8
                if u - l < .8:                          # between two lines this close nobody paints bars
                    continue
                a0, a1 = (c - lean / 2, c + lean / 2)
                if a1 + wide > q[-1, 0] + 1:
                    continue
                F.poly([(v, border(v, k)) for v, k in ((a0, 1), (a0 + wide, 1), (a1 + wide, 2), (a1, 2))])
        elif kind == "Q":                               # a row of squares along the road
            a, b, y = p
            for v in np.arange(a + .25, b, 1.0):
                F.poly([(v - .25, y + .25), (v + .25, y + .25), (v + .25, y - .25), (v - .25, y - .25)])
        elif kind == "Y":
            for turn in (1, -1):
                F.poly([(p[0] - 2, p[1] + turn * .95 + .06), (p[0] - 1.8, p[1] + turn * .95 + .06), (p[0] + 2, p[1] - turn * .95 - .06), (p[0] + 1.8, p[1] - turn * .95 - .06)], True)
            for q in ([(-2, 1), (2, 1), (2, .88), (-2, .88)], [(-2, -1), (2, -1), (2, -.88), (-2, -.88)], [(-2, 1), (-1.88, 1), (-1.88, -1), (-2, -1)], [(2, 1), (1.88, 1), (1.88, -1), (2, -1)]):
                F.poly(np.array(q) + p, True)
    moved = np.concatenate(moved)
    print(f"  {len(items)} marks; lines moved by {np.median(moved) * 100:.0f} cm (median), {np.percentile(moved, 95) * 100:.0f} cm (95 %)")

    # Two pictures: distances near, and shares of paint for further off, each texel an average.
    near = [np.clip(np.round(127.5 - fold(f[::2], .2) / REACH * 127.5), 0, 255).astype(np.uint8) for f in F.d]
    share = []
    for f in F.d:
        c = np.clip(.5 - f / ACROSS, 0, 1)
        c = np.vstack([c, np.zeros((c.shape[0] % 2, c.shape[1]), np.float32)])
        c = c.reshape(c.shape[0] // 2, 2, c.shape[1] // 4, 4).mean((1, 3))
        g = fold(c, .2)
        g[g > 1] = 0
        share.append(g)
    # All sizes down to a single block of 4 x 4, as the engine expects them.
    far, levels = [], 0
    w, h = share[0].shape[1], share[0].shape[0]
    while True:
        W, H = -(-w // 4) * 4, -(-h // 4) * 4
        far.append(bc5(*[np.pad(np.round(np.clip(g, 0, 1) * 255).astype(np.uint8), ((0, H - h), (0, W - w)), "edge") for g in share]))
        levels += 1
        if w <= 4 and h <= 4:
            far += [far[-1]] * 2                          # 2 x 2 and 1 x 1 take a whole block too
            break
        w, h = max(w >> 1, 4), max(h >> 1, 4)
        share = [cv2.resize(g, (w, h), interpolation=cv2.INTER_AREA) for g in share]
    body = [np.stack(near, -1).tobytes(), b"".join(far)]
    packed = [zlib.compress(b, 9) for b in body]
    with open(os.path.join(OUT, "paint.bin"), "wb") as f:
        f.write(b"PNT1" + struct.pack("<IIIIffff", near[0].shape[1], near[0].shape[0], levels, n - 1, .2, HALF, ROW_M, MARGIN))
        f.write(struct.pack("<f", ACROSS))
        for b, z in zip(body, packed):
            f.write(struct.pack("<II", len(b), len(z)) + z)
    print(f"  paint.bin {sum(map(len, packed)) / 1e6:.1f} MB, {sum(map(len, body)) / 1e6:.0f} MB on the card, {levels} levels")

    # Wear, one row per metre, 25 cm across.
    across = 10.5 - (np.arange(84) + .5) * .25
    edge = {}
    for side, sign in (("l", 1), ("r", -1)):
        e = sign * width / 2
        for kind, a, p in items:
            if kind == "P" and a == side:
                on = (np.arange(n) >= p[0, 0]) & (np.arange(n) <= p[-1, 0])
                e[on] = np.interp(np.arange(n)[on], p[:, 0], p[:, 1])
        edge[side] = e
    strip = np.full(n, np.nan)                            # the kerb of the raised strip on the left, where there is one
    f = os.path.join(HERE, "median.json")
    for q in json.load(open(f, encoding="utf-8"))["pieces"] if os.path.exists(f) else []:
        m = np.arange(int(np.ceil(q["at"][0])), int(q["at"][-1]) + 1)
        strip[m] = np.interp(m, q["at"], q["right"]) - .2
    lane_edge = np.fmin(edge["l"], strip)
    tracks, known = np.zeros((n, 84)), np.zeros(n, bool)
    marks = [[] for _ in range(n)]
    for m, off in lines:
        for i, v in zip(m.astype(int), off):
            if i < n:
                marks[i].append(v)
    for i in range(n):
        b = sorted([v for v in marks[i] if edge["r"][i] + .8 < v < lane_edge[i] - .8] + [edge["r"][i], lane_edge[i]])
        if len(b) < 3:
            continue
        known[i] = True
        for lo, hi in zip(b[:-1], b[1:]):
            if 2.5 < hi - lo < 5.4:
                mid = (lo + hi) / 2
                for w in (mid - .78, mid + .78):
                    tracks[i] += np.exp(-((across - w) / .27) ** 2)
    k = np.where(known)[0]
    at = np.arange(n)
    a = np.clip(np.searchsorted(k, at, "right") - 1, 0, len(k) - 1)
    b = np.clip(np.searchsorted(k, at), 0, len(k) - 1)
    t = np.where(k[b] > k[a], (at - k[a]) / np.maximum(k[b] - k[a], 1), 0)[:, None]
    tracks = tracks[k[a]] * (1 - t) + tracks[k[b]] * t
    tracks = np.clip(gaussian_filter1d(tracks, 6.0, axis=0), 0, 1)

    cell = np.stack([img[:, np.abs(o - c) < .3].mean(1) for c in across], 1)      # brightness, 25 cm apart
    cell = cell[:n * 4 // 4 * 4]
    per = np.stack([np.median(cell[i * 40:i * 40 + 160], axis=0) if i * 10 < 6100 else np.percentile(cell[i * 40:i * 40 + 240], 60, axis=0) for i in range(n // 10)])
    mids = np.arange(len(per)) * 10 + 20
    for a, b, _, _ in info["covered"]:
        bad = (mids > a - 25) & (mids < b + 25)
        ok = ~bad
        per[bad] = np.stack([np.interp(mids[bad], mids[ok], per[ok, c]) for c in range(84)], 1)
    usual = np.median(per[:, 38:46])
    ratio = (np.clip(per, 60, 230) / usual) ** 2.2
    ratio = np.where(mids[:, None] < 6100, np.clip(ratio, .75, 2.6) ** .75, np.clip(ratio, .8, 1.3) ** .6)
    ratio = gaussian_filter1d(gaussian_filter1d(ratio, 1.0, axis=0), .8, axis=1)
    light = np.stack([np.interp(at, mids, ratio[:, c]) for c in range(84)], 1)
    # Along the strip's kerb the photo shows the kerb and the grass; there lies the light of the lane beside it, darkened by dirt.
    gap = strip[:, None] - across[None]
    for i in np.flatnonzero(np.isfinite(strip)):
        light[i] = np.where(gap[i] < .55, np.interp(strip[i] - .6, across[::-1], light[i][::-1]), light[i])
    patchy = gaussian_filter1d(np.random.default_rng(6).random(n), 2.0) - .5
    dirt = np.where(np.isfinite(gap), np.exp(-np.maximum(np.nan_to_num(gap), 0) / .22), 0) * (np.nan_to_num(gap) > -.4)
    light *= 1 - np.clip(.42 + 1.6 * patchy, .15, .65)[:, None] * dirt
    dry = np.zeros(n)
    cfg = json.load(open(os.path.join(HERE, "draft.json"), encoding="utf-8"))
    for a, b, kind, _ in [q for q in info["covered"] if q[2] != "tunnel"] + [(q["from"], q["to"], "tunnel", "") for q in cfg["tubes"]]:
        fade = 9.0 if kind == "tunnel" else 3.0
        dry = np.maximum(dry, np.clip(np.minimum((at - a) / fade, (b - at) / fade), 0, 1))
    rim = np.maximum(across[None] - edge["l"][:, None], edge["r"][:, None] - across[None])
    rim[:, :] = np.where(np.maximum(width / 2 - edge["l"], edge["r"] + width / 2)[:, None] > .1, rim, -1)
    out = np.stack([tracks, light / 3, np.broadcast_to(dry[:, None], tracks.shape), np.clip(.5 + rim / 1.0, 0, 1)], 2)
    Image.fromarray(np.round(np.clip(out, 0, 1) * 255).astype(np.uint8).transpose(1, 0, 2), "RGBA").save(os.path.join(OUT, "wear.png"), optimize=True)
    np.savez(os.path.join(OUT, "paint_lines.npz"), left=edge["l"], right=edge["r"], **{f"l{i}": np.column_stack(v) for i, v in enumerate(lines)})
    print(f"  wear.png {n} m; lane lines on {known.mean() * 100:.0f} % of the road")

    if "--check" in sys.argv:
        dest = os.path.join(OUT, "paint_check")
        os.makedirs(dest, exist_ok=True)
        nn = normals(line)
        for start in range(0, n - 1, 700):
            rows = []
            for a in range(start, start + 700, 140):
                q, off = np.arange(a, a + 140, 1 / 12), np.arange(11, -11, -1 / 12)
                q = np.clip(q, 0, n - 1.01)
                i = q.astype(int)
                t = (q - i)[:, None]
                P, N = line[i] * (1 - t) + line[i + 1] * t, nn[i] * (1 - t) + nn[i + 1] * t
                g = photo(P[:, 0][None] + N[:, 0][None] * off[:, None], P[:, 1][None] + N[:, 1][None] * off[:, None])
                rgb = np.repeat(g[..., None], 3, 2)
                for c, f in enumerate(F.d):
                    v = map_coordinates(f, [np.broadcast_to(q / RES, g.shape), np.broadcast_to((HALF - off[:, None]) / ACROSS - .5, g.shape)], order=1)
                    hit = np.abs(v) < .05
                    rgb[hit] = (255, 40, 0) if c == 0 else (0, 200, 255)
                rows += [rgb.astype(np.uint8), np.zeros((4, rgb.shape[1], 3), np.uint8)]
            Image.fromarray(np.vstack(rows)).save(os.path.join(dest, f"p_{start:05d}.jpg"), quality=85)


if __name__ == "__main__":
    main()
