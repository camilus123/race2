"""Shapes as formulas. A solid is a function F(P) of points (n x 3): below zero inside, above zero
outside, and roughly the distance to the surface near it. Curved panels are written down as such
functions (half width of the side over length and height, height of the bonnet over length and width
and so on) and joined with rounded edges, so highlights flow across every join.

Axes as in the game: x to the car's right, y up, z backwards; forward is -z. Metres."""
import numpy as np


def _tangents(x, y):
    n = len(x)
    h = np.diff(x)
    A = np.zeros((n, n))
    b = np.zeros(n)
    A[0, 0] = A[-1, -1] = 1.0
    for i in range(1, n - 1):
        A[i, i - 1] = h[i - 1]
        A[i, i] = 2 * (h[i - 1] + h[i])
        A[i, i + 1] = h[i]
        b[i] = 3 * ((y[i + 1] - y[i]) / h[i] - (y[i] - y[i - 1]) / h[i - 1])
    return np.linalg.solve(A, b)


class spline:
    """A smooth line through points [(x, y), ...]: curvature never jumps. Beyond its ends it runs straight on."""

    def __init__(self, pts):
        p = np.array(pts, float)
        self.x, self.y = p[:, 0], p[:, 1]
        h = np.diff(self.x)
        c = _tangents(self.x, self.y) if len(p) > 2 else np.zeros(len(p))
        self.c = c
        self.b = np.diff(self.y) / h - h * (2 * c[:-1] + c[1:]) / 3
        self.d = np.diff(c) / (3 * h)
        self.end = self.b[-1] + 2 * c[-2] * h[-1] + 3 * self.d[-1] * h[-1] ** 2

    def __call__(self, q):
        q = np.asarray(q, float)
        i = np.clip(np.searchsorted(self.x, q) - 1, 0, len(self.x) - 2)
        t = q - self.x[i]
        v = self.y[i] + t * (self.b[i] + t * (self.c[i] + t * self.d[i]))
        v = np.where(q < self.x[0], self.y[0] + (q - self.x[0]) * self.b[0], v)
        return np.where(q > self.x[-1], self.y[-1] + (q - self.x[-1]) * self.end, v)


class pline:
    """Like spline, but never swings beyond its points: for lines that must stay flat between them."""

    def __init__(self, pts):
        p = np.array(pts, float)
        self.x, self.y = p[:, 0], p[:, 1]
        h = np.diff(self.x)
        s = np.diff(self.y) / h
        m = np.zeros(len(p))
        for i in range(1, len(p) - 1):
            if s[i - 1] * s[i] > 0:
                w1, w2 = 2 * h[i] + h[i - 1], h[i] + 2 * h[i - 1]
                m[i] = (w1 + w2) / (w1 / s[i - 1] + w2 / s[i])
        m[0], m[-1] = s[0], s[-1]
        self.m, self.h = m, h

    def __call__(self, q):
        q = np.asarray(q, float)
        i = np.clip(np.searchsorted(self.x, q) - 1, 0, len(self.x) - 2)
        h = self.h[i]
        t = np.clip((q - self.x[i]) / h, 0, 1)
        a, b = self.y[i], self.y[i + 1]
        v = (1 + 2 * t) * (1 - t) ** 2 * a + t * (1 - t) ** 2 * h * self.m[i] + t * t * (3 - 2 * t) * b + t * t * (t - 1) * h * self.m[i + 1]
        v = np.where(q < self.x[0], self.y[0] + (q - self.x[0]) * self.m[0], v)
        return np.where(q > self.x[-1], self.y[-1] + (q - self.x[-1]) * self.m[-1], v)


def smax(a, b, r):
    """The larger of two, with the edge between them rounded over about r metres."""
    r = np.maximum(r, 1e-6)
    h = np.maximum(r - np.abs(a - b), 0) / r
    return np.maximum(a, b) + h * h * h * r / 6.0


def smin(a, b, r):
    return -smax(-a, -b, r)


def smooth(a, b, x):
    t = np.clip((np.asarray(x, float) - a) / (b - a), 0, 1)
    return t * t * t * (t * (t * 6 - 15) + 10)


def rbox(P, c, half, r):
    """A box with rounded edges."""
    q = np.abs(P - np.asarray(c, float)) - (np.asarray(half, float) - r)
    return np.linalg.norm(np.maximum(q, 0), axis=1) + np.minimum(q.max(1), 0) - r


def capsule(P, a, b, r):
    a, b = np.asarray(a, float), np.asarray(b, float)
    d = b - a
    t = np.clip(((P - a) @ d) / (d @ d), 0, 1)
    return np.linalg.norm(P - a - t[:, None] * d, axis=1) - r


# ---------------------------------------------------------------- flat outlines, for cutting
def rounded(pts, r=0.02, closed=True, seg=6):
    """A polygon (or open line) with each corner rounded. r is one radius or one for each corner."""
    p = np.array(pts, float)
    n = len(p)
    rs = np.full(n, r) if np.isscalar(r) else np.array(r, float)
    out = []
    for i in range(n):
        if not closed and i in (0, n - 1):
            out.append(p[i])
            continue
        a, b, c = p[i - 1], p[i], p[(i + 1) % n]
        u, v = a - b, c - b
        lu, lv = np.linalg.norm(u), np.linalg.norm(v)
        u, v = u / lu, v / lv
        ang = np.arccos(np.clip(u @ v, -1, 1))
        if rs[i] < 1e-5 or ang > 3.1:
            out.append(b)
            continue
        t = min(rs[i] / np.tan(ang / 2), lu * 0.48, lv * 0.48)
        rr = t * np.tan(ang / 2)
        m = b + (u + v) / np.linalg.norm(u + v) * rr / np.sin(ang / 2)
        s, e = b + u * t - m, b + v * t - m
        full = np.pi - ang
        k = max(2, int(np.ceil(seg * full / (np.pi / 2))))
        for j in range(k + 1):
            f = j / k
            out.append(m + (np.sin((1 - f) * full) * s + np.sin(f * full) * e) / np.sin(full))
    return np.array(out)


def _seg_dist(Q, A, B):
    best = np.full(len(Q), 1e9)
    for a, b in zip(A, B):
        d = b - a
        L = d @ d
        if L < 1e-14:
            continue
        w = Q - a
        t = np.clip((w @ d) / L, 0, 1)
        e = w - t[:, None] * d
        best = np.minimum(best, np.einsum('ij,ij->i', e, e))
    return np.sqrt(best)


def inside_dist(Q, poly):
    """Distance to a closed outline: below zero inside it."""
    A, B = poly, np.roll(poly, -1, 0)
    d = _seg_dist(Q, A, B)
    odd = np.zeros(len(Q), bool)
    for a, b in zip(A, B):
        if a[1] == b[1]:
            continue
        hit = (a[1] > Q[:, 1]) != (b[1] > Q[:, 1])
        odd ^= hit & (Q[:, 0] < (b[0] - a[0]) * (Q[:, 1] - a[1]) / (b[1] - a[1]) + a[0])
    return np.where(odd, -d, d)


def line_dist(Q, line):
    return _seg_dist(Q, line[:-1], line[1:])


SIDE, TOP, FRONT = (2, 1), (0, 2), (0, 1)      # which two axes a view sees: (z, y), (x, z), (x, y)


def seen(poly, view, mirrored=True):
    """A closed outline seen from one side, as a function of points. mirrored: the same on both halves of the car."""
    poly = np.asarray(poly, float)

    def f(P):
        Q = P[:, list(view)].copy()
        if mirrored and view[0] == 0:
            Q[:, 0] = np.abs(Q[:, 0])
        return inside_dist(Q, poly)
    return f


def along(line, view, width, mirrored=True):
    """A strip of a given width along a line seen from one side."""
    line = np.asarray(line, float)

    def f(P):
        Q = P[:, list(view)].copy()
        if mirrored and view[0] == 0:
            Q[:, 0] = np.abs(Q[:, 0])
        return line_dist(Q, line) - width * 0.5
    return f
