"""What grows where: the tabby's colours, how long the hair is and which way it lies. Everything takes points on the skin."""
import numpy as np
from numba import njit, prange
import shape
from shape import HEAD, EYE, EYE_R, TAIL, LEGS

def rgb(*c): return (np.array(c) / 255.0) ** 2.2      # what a picture shows, as light
AGOUTI = rgb(108, 91, 71); WARM = rgb(124, 98, 71); DARK = rgb(20, 16, 13); PALE = rgb(174, 151, 122); CREAM = rgb(222, 208, 188)
RUFOUS = rgb(124, 91, 65); GREY = rgb(104, 88, 70); PINK = rgb(196, 128, 116); NOSE = rgb(134, 84, 69); LINER = rgb(26, 19, 17); PAD = rgb(70, 48, 44)


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)


def mix(a, b, t): return a + (b - a) * np.asarray(t)[..., None]


@njit(cache=True)
def _h(i, j, k):
    n = (i * 73856093) ^ (j * 19349663) ^ (k * 83492791)
    n = (n ^ (n >> 13)) * 1274126177
    return ((n ^ (n >> 16)) & 0xffff) / 65535.0


@njit(parallel=True, cache=True)
def noise(p, f, seed):
    out = np.empty(len(p))
    for q in prange(len(p)):
        x = p[q, 0] * f + 100.3 + seed * 7.1; y = p[q, 1] * f + 100.7; z = p[q, 2] * f + 200.1
        i = int(np.floor(x)); j = int(np.floor(y)); k = int(np.floor(z)); x -= i; y -= j; z -= k
        x = x * x * (3 - 2 * x); y = y * y * (3 - 2 * y); z = z * z * (3 - 2 * z); s = 0.0
        for a in range(8):
            s += _h(i + (a & 1), j + (a >> 1 & 1), k + (a >> 2)) * (x if a & 1 else 1 - x) * (y if a >> 1 & 1 else 1 - y) * (z if a >> 2 else 1 - z)
        out[q] = s * 2 - 1
    return out


@njit(parallel=True, cache=True)
def along(p, line):
    """How far along a line of points each place is (in points), and how far off."""
    t = np.empty(len(p)); d = np.empty(len(p))
    for q in prange(len(p)):
        best = 1e18
        for i in range(len(line) - 1):
            a = line[i]; v = line[i + 1] - a; w = p[q] - a
            u = min(max((w * v).sum() / (v * v).sum(), 0.0), 1.0)
            e = ((w - v * u) ** 2).sum()
            if e < best: best = e; t[q] = i + u; d[q] = e
        d[q] = np.sqrt(d[q])
    return t, d


NECK_LINE = np.array([[0, 19.0, -8.0], [0, 22.0, -11.5], [0, 25.6, -15.0], [0, 29.0, -18.2], [0, 30.9, -20.0]])


def parts(p):
    """Which part of the body each place belongs to, as shares that blend into each other."""
    h = p - HEAD
    s = h @ np.array([0.0, -0.80, 0.60])
    o = {'h': h, 'head': 1 - step(3.4, 6.2, s)}
    o['head'] = np.where(np.linalg.norm(h, axis=1) > 14, 0, o['head'])
    tt, td = along(p, TAIL)
    o['tail_t'] = tt / (len(TAIL) - 1)
    o['tail'] = step(4.0, 2.6, td) * step(0.03, 0.12, o['tail_t'])
    legs = []; o['leg_y'] = p[:, 1]
    for l in range(4):
        t, d = along(p, LEGS[l]); legs.append(d - np.interp(t, np.arange(4), shape.LEG_R[l]))
    legs = np.array(legs); o['which'] = legs.argmin(0)
    o['leg'] = step(16.5, 9.5, p[:, 1]) * step(4.2, 0.2, legs.min(0)) * (1 - o['tail'])
    o['leg'] = np.where(p[:, 1] < 8, 1 - o['tail'], o['leg'])
    centre = LEGS[o['which']][:, :, 0].mean(1)
    o['leg_in'] = step(0.3, -0.7, (p[:, 0] - centre) * np.sign(centre) / 2.0)       # towards the other leg
    n = np.interp(p[:, 1], [19, 31], [0, 1])
    o['front'] = step(-13.5, -17.0, p[:, 2] + 0.0) * (1 - o['head'])
    # In the ear: how far up it and whether inside.
    x = np.abs(h[:, 0]); e = np.array([shape.ear(a, b, c, True) for a, b, c in zip(x, h[:, 1], h[:, 2])]) if len(p) < 1 else _ears(x, h[:, 1], h[:, 2])
    o['ear_v'] = e[1]; o['ear'] = step(0.2, 1.1, e[1]) * (e[0] < 0.35) * o['head']; o['ear_in'] = ((e[0] < 0.06) & (e[1] > 0.4) & (e[2] > 0)) * o['head']
    o['ear_edge'] = e[3]
    return o


@njit(parallel=True, cache=True)
def _ears(X, Y, Z):
    out = np.empty((4, len(X)))
    for i in prange(len(X)):
        x = X[i] - 2.75; y = Y[i] - 2.35; z = Z[i] - 0.35
        a = -0.34; c = np.cos(a); s = np.sin(a); x, y = c * x + s * y, -s * x + c * y
        a = 0.50; c = np.cos(a); s = np.sin(a); x, z = c * x + s * z, -s * x + c * z
        a = -0.10; c = np.cos(a); s = np.sin(a); y, z = c * y + s * z, -s * y + c * z
        v = min(max(y / 4.7, 0.0), 1.0); half = 2.42 * (1 - v ** 1.9) ** 0.72 + 0.03; deep = 1.55 * (1 - v) ** 0.75 + 0.05
        r = np.sqrt((x / half) ** 2 + (z / deep) ** 2)
        out[0, i] = (r - 1) * min(half, deep) * 0.8 + 0.24          # below 0: in the hollow
        out[1, i] = y; out[2, i] = z + 0.25; out[3, i] = half - abs(x)
    return out


@njit(parallel=True, cache=True)
def _gap(X, Y, Z):
    out = np.empty(len(X))
    for i in prange(len(X)): out[i] = shape.lid_gap(X[i], Y[i], Z[i])
    return out


def bare(p, o):
    """Where no fur grows: 1 nose, 2 rim of the lids, 3 inside of the mouth and the nostrils, 4 under the paws, 0 elsewhere."""
    h = o['h']; x = np.abs(h[:, 0]); k = np.zeros(len(p), int)
    e = np.sqrt((x - EYE[0]) ** 2 + (h[:, 1] - EYE[1]) ** 2 + (h[:, 2] - EYE[2]) ** 2)
    g = _gap(x, h[:, 1], h[:, 2])
    k[(e < EYE_R + 0.5) & (g < 0.12) & (h[:, 2] < EYE[2])] = 2
    k[(e < EYE_R + 0.06)] = 2
    nx = x / 0.80; ny = h[:, 1]
    nose = (h[:, 2] < -5.02) & (x < 0.74) & (ny < -0.50 + 0.10 * nx) & (ny > -1.02 - 0.52 * np.clip(1 - x / 0.36, 0, 1))
    k[nose] = 1
    d = shape.values(p + shape.normals(p) * 0.10)
    k[(d < 0.045) & (h[:, 2] < -2.6) & (h[:, 1] < -0.75) & (h[:, 1] > -3.0) & (x < 2.1)] = 3
    k[(p[:, 1] < 0.10)] = 4
    return k


def lines(v, width, soft): return step(width + soft, width - soft, np.abs(v))


def colours(p, n, o):
    """The colour of the hair in its middle, and at its tip."""
    at = p; p = p + np.random.default_rng(3).normal(0, 1, p.shape) * (0.19 * (1 - o['head']) + 0.05 * o['head'])[:, None]       # hairs of both kinds mix where a stripe ends
    o = dict(o); o['h'] = p - HEAD
    big = noise(p, 0.13, 1); mid = noise(p, 0.34, 2); small = noise(p, 1.1, 3); fine = noise(p, 3.4, 4)
    x = np.abs(p[:, 0]); y = p[:, 1]; z = p[:, 2]; h = o['h']
    base = mix(np.broadcast_to(AGOUTI, p.shape), WARM, np.clip(0.45 + 0.5 * big, 0, 1))
    # Paler underneath, down the breast and inside the legs.
    under = step(0.25, -0.75, n[:, 1] + 0.10 * small) * step(18.5, 14.5, y)
    under = np.maximum(under, o['front'] * step(5.2, 1.5, x + 0.8 * mid) * 0.62)
    under = np.maximum(under, o['leg'] * o['leg_in'] * 0.7)
    base = mix(base, PALE, under)
    # Flanks: narrow upright stripes that bend, fork and break off.
    bend = 0.30 * (y - 19) * step(-4, 12, z) + 1.0 * mid + 0.55 * small + 1.5 * big
    s = np.sin((z + bend) * 2 * np.pi / 2.45)
    whole = 0.10 + 0.32 * noise(p * [1, 0.35, 1], 0.42, 6)
    flank = step(0.10, 0.52, s + whole) * step(8.8, 12.2, y + small) * (1 - 0.5 * under)
    flank *= 0.97 - 0.20 * step(-0.2, 0.7, noise(p, 0.55, 8))
    # The spine is dark all along.
    spine = lines(p[:, 0] + 0.35 * mid, 0.95, 0.75) * step(0.5, 0.85, n[:, 1])
    trunk = np.maximum(flank, spine * 0.9)
    # Shoulders and neck: collars that go round, broader.
    nt, _ = along(p, NECK_LINE); q = nt * 4.6 + 0.10 * (y - 20) + 0.45 * mid + 0.22 * small + 0.20 * x * o['front']
    collar = step(0.10, 0.68, np.sin(q * 2 * np.pi / 2.35) + 0.08 + 0.75 * noise(p, 0.36, 9) - 0.45 * o['front'] * step(4.5, 1.0, x)) * (1 - 0.40 * under)
    near = step(-7.5, -11.5, z + 0.18 * (y - 20))
    trunk = trunk * (1 - near) + np.maximum(collar * 0.92, spine * step(24, 21, y)) * near
    # Legs: broad bands across, closer together further down.
    lq = np.interp(y, [0, 2.5, 6, 10, 17], [0, 0.6, 2.9, 4.7, 7.0]) + 0.22 * mid + 0.07 * small + 0.05 * (z - LEGS[o['which']][:, 1, 2])
    band = step(-0.05, 0.65, np.sin(lq * 2 * np.pi) + 0.08 + 0.50 * noise(p, 0.45, 11)) * (1 - 0.55 * o['leg_in']) * step(1.7, 3.0, y)
    # Tail: rings, and a black end.
    tq = o['tail_t'] * 8.4 + 0.06 * small
    ring = step(-0.12, 0.38, np.sin(tq * 2 * np.pi - 0.6) + 0.1 * mid); ring = np.maximum(ring, step(0.865, 0.895, o['tail_t'] + 0.006 * small))
    ring = np.maximum(ring, step(0.35, 0.9, n[:, 1]) * 0.55)
    dark = trunk * (1 - o['leg']) + band * o['leg']
    dark = dark * (1 - o['tail']) + ring * o['tail']
    dark *= 1 - o['head']
    c = mix(base, DARK, np.clip(dark, 0, 1) * 0.95)
    # ---- the head, in its own frame
    X = np.abs(h[:, 0]); Y = h[:, 1]; Z = h[:, 2]; jag = 0.10 * noise(p, 1.8, 13) + 0.05 * noise(p, 4.0, 14)
    f = mix(np.broadcast_to(AGOUTI, p.shape), WARM, 0.5 + 0.4 * mid)
    f = mix(f, RUFOUS, step(0.95, 0.35, X) * step(-3.2, -4.4, Z) * step(-1.0, -0.4, Y) * 0.8)
    f = mix(f, PALE, step(-1.4, -2.6, Y + 0.3 * small) * step(-3.5, 1.0, Z) * 0.75)                    # throat
    pads = np.exp(-(((X - 0.75) / 1.05) ** 2 + ((Y + 1.75) / 0.72) ** 2) ** 1.5) * step(-3.0, -4.0, Z)
    chin = step(-2.15, -2.5, Y) * step(-2.0, -3.6, Z) * step(1.5, 0.6, X)
    f = mix(f, CREAM, np.clip(np.maximum(pads * 0.95, chin * 0.80), 0, 1))
    e = np.sqrt((X - EYE[0]) ** 2 + (Y - EYE[1]) ** 2 + (Z - EYE[2]) ** 2); g = _gap(X, Y, Z); g = np.where(g > 8, 9, g)
    facing = step(-0.9, -1.8, Z)
    f = mix(f, CREAM, step(0.62, 0.28, np.abs(g - 0.42) + 0.25 * step(0.2, -0.6, Y - EYE[1]) * 0 + jag * 0.6) * facing * 0.42 * step(-2.2, 1.0, 1.6 - X + 1.2 * step(0.4, -0.3, Y)))    # pale round the eye
    m = np.zeros(len(p))
    # The M: lines that run up from the brows and back over the skull.
    top = step(1.35, 2.0, Y - 0.10 * X)
    for x0, w, k in ((0.0, 0.13, 0.75), (0.62, 0.20, 1.0), (1.42, 0.22, 1.0), (2.25, 0.20, 0.9)):
        way = X - x0 * (1 + 0.16 * step(-2.0, 2.0, Z)) + jag * 1.3
        m = np.maximum(m, lines(way, w, 0.11) * top * k)
    m = np.maximum(m, lines(Y - 1.72 - 0.35 * np.sin((X - 0.55) * 2.7) + jag, 0.16, 0.12) * step(0.45, 0.8, X) * step(2.9, 2.3, X) * step(-1.6, -2.4, Z) * 0.85)     # the brow's arches join them
    # From the outer corner of the eye back over the cheek, and one below.
    m = np.maximum(m, lines(Y - 0.55 + 0.42 * (Z + 2.2) + 0.05 * (Z + 2.2) ** 2 + jag * 1.4, 0.20, 0.13) * step(2.9, 3.2, X) * step(-2.5, -2.0, Z))
    m = np.maximum(m, lines(Y + 0.95 + 0.34 * (Z + 2.2) + jag * 1.5, 0.19, 0.13) * step(2.6, 3.0, X) * step(-2.6, -1.9, Z) * 0.95)
    m = np.maximum(m, lines(Y + 2.35 + 0.25 * (Z + 1.5) + jag * 1.5, 0.22, 0.15) * step(2.3, 2.9, X) * step(-2.0, -1.2, Z) * 0.8)
    m = np.maximum(m, step(0.4, 0.9, np.sin((Z - 0.3 * Y) * 2 * np.pi / 2.1 + 1.2 * mid)) * step(0.8, 2.2, Z) * 0.75)            # the back of the head
    # Dark streak from the inner corner down beside the nose.
    m = np.maximum(m, lines(X - 1.02 + 0.22 * (Y + 0.4) + jag * 0.4, 0.09, 0.09) * step(0.15, -0.1, Y) * step(-1.15, -0.7, Y) * step(-2.8, -3.4, Z) * 0.55)
    m = np.maximum(m, step(0.24, 0.10, g + 0.4 * jag) * facing)                                              # as if drawn round the eye
    # Rows of dots the whiskers grow from.
    for r_, yy in enumerate((-1.45, -1.72, -1.98)):
        for k in range(4):
            dx = X - (0.62 + 0.27 * k + 0.08 * r_); dy = Y - (yy + 0.05 * k)
            m = np.maximum(m, step(0.085, 0.03, np.sqrt(dx * dx + dy * dy)) * step(-3.6, -4.2, Z) * 0.75)
    f = mix(f, DARK, np.clip(m, 0, 1) * 0.94)
    back = mix(np.broadcast_to(GREY, p.shape), DARK, 0.18 + 0.25 * step(0.5, 0.1, o['ear_edge']) + 0.3 * step(3.4, 4.6, o['ear_v']))
    f = mix(f, back, o['ear'] * (1 - o['ear_in']))
    f = mix(f, mix(np.broadcast_to(CREAM, p.shape), PALE, 0.5 + 0.5 * mid), o['ear_in'])
    c = mix(c, f, o['head'])
    # Every hair a little its own; the tips of pale ones are dark in places: that makes a tabby shimmer.
    c = c * (1 + 0.20 * fine + 0.10 * small)[:, None]
    tick = np.clip(0.42 + 0.6 * noise(at, 6.0, 21), 0, 0.95) * (1 - o['head'] * np.clip(np.maximum(pads, chin), 0, 1)) * (1 - 0.8 * under) * (1 - o['ear_in'])
    lum = c.mean(1)
    tip = mix(c * 1.18, DARK * 1.5, tick * 0.75 * step(0.03, 0.12, lum))
    return np.clip(c, 0.004, 1), np.clip(tip, 0.004, 1)


def length(p, n, o):
    """Of the hair, in centimetres."""
    h = o['h']; y = p[:, 1]
    L = 1.45 + 0.75 * step(0.3, -0.7, n[:, 1]) * step(18, 14, y) + 0.75 * o['front']
    L = L * (1 - o['leg']) + np.interp(y, [0, 2, 4, 8, 13], [0.34, 0.42, 0.62, 0.95, 1.4]) * o['leg']
    L = L * (1 - o['tail']) + 1.55 * o['tail']
    d = np.sqrt((h ** 2 * [1, 1, 1]).sum(1)); from_nose = np.linalg.norm(h - [0, -1.0, -5.6], axis=1)
    H = np.interp(from_nose, [0, 0.8, 2.2, 4, 6.0, 8], [0.09, 0.15, 0.34, 0.62, 1.25, 1.65])
    H = np.where(h[:, 1] > 1.0, np.minimum(H, 0.62 + 0.10 * np.maximum(h[:, 2], 0)), H)
    H = H * (0.42 + 0.58 * step(0.15, 1.0, np.linalg.norm(np.stack([np.abs(h[:, 0]), h[:, 1], h[:, 2]], 1) - EYE, axis=1) - EYE_R))          # short round the eyes
    H = H * (1 - o['ear']) + (0.32 + 0.22 * step(0.5, 0.1, o['ear_edge'])) * o['ear']
    H = np.where(o['ear_in'] > 0, np.where(o['ear_edge'] < 1.1, 1.55, 0.7) * step(4.6, 1.5, o['ear_v']) + 0.15, H)
    return L * (1 - o['head']) + H * o['head']


def flow(p, n, o):
    """Which way it lies, along the skin, and how far it stands up (0 flat, 1 straight up)."""
    h = o['h']; X = np.sign(h[:, 0]) * np.maximum(np.abs(h[:, 0]), 1e-3); y = p[:, 1]
    d = np.zeros_like(p); d[:] = [0, -0.42, 1.0]
    d[:, 1] -= 0.5 * step(24, 15, y)
    f = o['front'][:, None]; d = d * (1 - f) + np.array([0, -1.0, 0.12]) * f
    up = step(21, 25, y) * step(-6, -11, p[:, 2]); d = mix(d, np.array([0, -0.75, 0.65]), up * (1 - o['front']))
    legd = np.zeros_like(p); legd[:] = [0, -1, 0.12]; paw = step(3.2, 1.6, y); legd = mix(legd, np.array([0, -0.55, -1.0]), paw)
    d = mix(d, legd, o['leg'])
    i = np.clip((o['tail_t'] * (len(TAIL) - 1)).astype(int), 0, len(TAIL) - 2); tl = TAIL[i + 1] - TAIL[i]; tl /= np.linalg.norm(tl, axis=1)[:, None]
    d = mix(d, tl, o['tail'])
    r = h - np.array([0, -0.55, -5.9]); r[:, 0] *= 0.85; r /= np.linalg.norm(r, axis=1)[:, None] + 1e-6
    r[:, 1] -= 0.35 * step(1.0, -2.0, h[:, 1]) * step(-3, 0, h[:, 2])
    pads = step(-3.4, -4.2, h[:, 2]) * step(-0.9, -1.3, h[:, 1]) * step(-2.35, -2.05, h[:, 1])
    chin = step(-2.05, -2.4, h[:, 1]) * step(-2.0, -3.2, h[:, 2])
    r = mix(r, np.stack([np.sign(X) * 0.9, np.full(len(p), -0.55), np.full(len(p), 0.5)], 1), pads)
    r = mix(r, np.stack([h[:, 0] * 0.25, np.full(len(p), -0.8), np.full(len(p), 0.6)], 1), chin)
    ears = np.stack([np.sign(X) * 0.34, np.full(len(p), 1.0), np.full(len(p), -0.1)], 1)
    r = mix(r, ears, o['ear'])
    inward = np.stack([-np.sign(X) * 0.2, np.full(len(p), 0.8), np.full(len(p), -0.7)], 1)
    r = mix(r, inward, o['ear_in'])
    d = mix(d, r, o['head'])
    for k in range(3): d[:, k] += 0.16 * noise(p, 0.55, 30 + k) + 0.10 * noise(p, 1.7, 40 + k)
    d -= (d * n).sum(1)[:, None] * n
    d /= np.linalg.norm(d, axis=1)[:, None] + 1e-6
    lift = 0.30 + 0.08 * noise(p, 0.5, 50) + 0.14 * step(0.2, -0.7, n[:, 1]) * step(17, 14, y)
    lift = lift * (1 - o['head']) + (0.24 + 0.10 * step(-1, -3, h[:, 1])) * o['head']
    lift = np.where(o['ear_in'] > 0, 0.55, lift)
    lift = lift * (1 - o['tail']) + 0.42 * o['tail']
    return d, lift


# ---------------------------------------------------------------- bones
# 0 the trunk, 1-3 the neck, 4 the head, 5 right ear, 6 left ear, 7-16 the tail, 17 the hips, and for each leg four from
# 18 on: upper leg, lower leg, middle foot, paw (front right, front left, hind right, hind left)
BONES = 34
NECK_AT = np.array([[0, 21.0, -10.5], [0, 24.5, -13.5], [0, 27.0, -16.0]])
def joints():
    j = np.zeros((BONES, 3)); j[1:4] = NECK_AT; j[4] = HEAD + [0, -1.2, 2.2]
    j[5] = HEAD + [2.6, 2.6, 0.6]; j[6] = HEAD + [-2.6, 2.6, 0.6]
    j[7:17] = TAIL[np.round(np.linspace(1, len(TAIL) - 4, 10)).astype(int)]
    j[17] = [0, 20.0, 9.0]
    for l in range(4): j[18 + l * 4:22 + l * 4] = LEGS[l]
    return j


@njit(parallel=True, cache=True)
def _off(p, leg, r):
    """How far each place is from the surface of a leg, and where along it: 0 hip, 1 knee, 2 heel, 3 ankle."""
    out = np.empty((2, len(p)))
    for q in prange(len(p)):
        best = 1e18
        for i in range(3):
            a = leg[i]; v = leg[i + 1] - a; u = min(max(((p[q] - a) * v).sum() / (v * v).sum(), 0.0), 1.0)
            e = np.sqrt(((p[q] - a - v * u) ** 2).sum()) - (r[i] + (r[i + 1] - r[i]) * u)
            if e < best: best = e; out[0, q] = e; out[1, q] = i + u
    return out


def weights(p, o):
    w = np.zeros((len(p), BONES)); h = o['h']
    line = np.vstack([[0, 18.0, -7.5], NECK_AT, HEAD + [0, -1.2, 2.2]]); 
    ax = line[4] - line[1]; ax = ax / np.linalg.norm(ax); s = (p - line[1]) @ ax; total = np.linalg.norm(line[4] - line[1])
    # Along the neck, from the trunk (0) to the head (4).
    c = np.clip(np.interp(s, [-4.5, total * 0.12, total * 0.40, total * 0.70, total * 0.98], [0, 1, 2, 3, 4]), 0, 4)
    c = np.where(p[:, 2] > -2, 0, c); c = c * step(12.5, 17.5, p[:, 1])
    c = np.where(o['head'] > 0.999, 4, np.maximum(c, 0))
    i = np.minimum(c.astype(int), 3); f = c - i; r = np.arange(len(p))
    w[r, i] += 1 - f; w[r, i + 1] += f
    for k, sg in ((5, 1), (6, -1)):
        e = step(0.1, 1.6, o['ear_v']) * (o['ear'] > 0) * (h[:, 0] * sg > 0); w[:, 4] -= e * w[:, 4]; w[:, k] += e
    at = np.round(np.linspace(1, len(TAIL) - 4, 10)); c = np.interp(o['tail_t'] * (len(TAIL) - 1), at, np.arange(10)); i = np.minimum(c.astype(int), 8); f = c - i
    t = step(0.0, 0.09, o['tail_t']) * (o['tail'] > 0) * o['tail']
    w *= (1 - t)[:, None]; w[r, 7 + i] += (1 - f) * t; w[r, 8 + i] += f * t
    # The hips take over from the trunk behind its middle.
    g = step(-1.0, 9.5, p[:, 2]); w[:, 17] += w[:, 0] * g; w[:, 0] *= 1 - g
    # The legs: the nearest one, from well up in the shoulder or the thigh, where muscle and skin slide over each other.
    far = np.array([_off(p, LEGS[l], shape.LEG_R[l]) for l in range(4)]); l = far[:, 0].argmin(0); d = far[l, 0, r]; c = far[l, 1, r]
    hind = l >= 2; top = np.where(hind, 20.5, 20.0); low = np.where(hind, 10.5, 10.0)
    g = step(top, low, p[:, 1]) * step(np.interp(p[:, 1], [8, 15], [9.0, 3.4]), 0.0, d) * (1 - t)
    g = np.where(p[:, 1] < 7.5, 1 - t, g)
    g = g * step(0.2, 1.8, np.abs(p[:, 0]) + np.maximum(8.5 - p[:, 1], 0))          # the middle of the belly belongs to none
    w *= (1 - g)[:, None]
    i = np.minimum(c.astype(int), 2); f = c - i
    half = np.array([0.5, 0.42, 0.30])                       # how much of a segment the bend at its end takes up
    for k in range(3):
        here = i == k
        up = np.where(here, step(1 - half[k], 1 + half[k], f), 0); down = np.where(here, step(half[k] if k else -1, -half[k] if k else -2, f), 0) if k else np.zeros(len(p))
        if k == 2:          # the paw begins at a height, not along the line: its toes reach far ahead of the ankle
            y = np.array([LEGS[a][3][1] for a in range(4)])[l]; up = np.where(here, step(y + 1.3, y - 0.7, p[:, 1]), 0); down = np.minimum(down, 1 - up)
        keep = np.where(here, 1 - up - down, 0)
        w[r, 18 + l * 4 + k] += g * keep; w[r, 18 + l * 4 + np.minimum(k + 1, 3)] += g * up
        if k: w[r, 18 + l * 4 + k - 1] += g * down
    # The four that count most.
    top = np.argsort(-w, 1)[:, :4]; ws = np.take_along_axis(w, top, 1); ws /= ws.sum(1)[:, None]
    q = np.round(ws * 255).astype(int); q[:, 0] += 255 - q.sum(1)
    return top.astype(np.uint8), q.astype(np.uint8)


def breath(p, o):
    """How far a breath lifts the skin there, 0 to 1."""
    return step(12.5, 16, p[:, 1]) * np.exp(-((p[:, 2] - 0.5) / 7.5) ** 2) * step(0.5, 3.0, np.abs(p[:, 0]) + np.maximum(16 - p[:, 1], 0)) * (1 - o['head'])
