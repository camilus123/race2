"""What people hold: a phone and an umbrella, hung on the right hand as it is in the movement that goes with it."""
import numpy as np


def unit(v): return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)


class Shape:
    def __init__(self): self.c, self.n, self.col, self.t = [], [], [], []

    def face(self, pts, n, col):
        k = len(self.c)
        self.c += list(pts); self.n += list(np.broadcast_to(n, (len(pts), 3))); self.col += [col] * len(pts)
        for i in range(1, len(pts) - 1):
            a, b, c = pts[0], pts[i], pts[i + 1]
            self.t.append((k, k + i, k + i + 1) if np.cross(b - a, c - a) @ np.mean(np.atleast_2d(n), 0) > 0 else (k, k + i + 1, k + i))

    def rod(self, a, b, r0, r1, col, sides=6):
        d = unit(b - a); x = unit(np.cross(d, (.3, .1, .9))); y = np.cross(d, x)
        ring = [x * np.cos(q) + y * np.sin(q) for q in np.arange(sides) * 2 * np.pi / sides]
        for k in range(sides):
            p, q = ring[k], ring[(k + 1) % sides]
            self.face(np.array([a + p * r0, a + q * r0, b + q * r1, b + p * r1]), np.array([p, q, q, p]), col)

    def done(self): return np.array(self.c), np.array(self.n), np.array(self.col), np.array(self.t)


def umbrella_arm(text, hold):
    """The arm that holds an umbrella: the one with the phone, as it is at one moment."""
    import copy
    a = copy.copy(text)
    a.R, a.p = text.R[hold:hold + 1].copy(), text.p[hold:hold + 1].copy()
    return a


def both(P):
    """Everything in the space of the body at rest: the hand there is where the skin's own hand is."""
    out = [[], [], [], [], [], []]
    hand = P.ix["R Hand"]
    from cast import KEPT
    def hang(shape, pose, kind):
        R, p = pose
        c, n, col, t = shape.done()
        back = P.R[hand] @ R[hand].T                               # from the moment in the movement to rest
        k0 = len(out[0])
        out[0] += list((c - p[hand]) @ back.T + P.p[hand]); out[1] += list(n @ back.T); out[2] += list(col); out[3] += list(t + k0)
        out[4] += [kind] * len(c); out[5] += [KEPT.index("R Hand")] * len(c)
    # The phone lies across the fingers, its back to them, and looks at the face.
    R, p = P.phone
    eyes = p[P.ix["Head"]] + (0, .09, .09)
    palm = (p[P.ix["R Finger1"]] + p[P.ix["R Finger4"]] + p[P.ix["R Finger21"]] * 1.2) / 3.2
    n = unit(eyes - palm)
    up = unit(np.array([0, 1.0, .25]) - n * (n @ np.array([0, 1.0, .25])))
    x = np.cross(up, n)
    m = palm + n * .022 + up * .02
    s = Shape()
    for d, e, f, a, b, q in ((n, up, x, .004, .074, .036), (-n, up, x, .004, .074, .036), (up, n, x, .074, .004, .036), (-up, n, x, .074, .004, .036), (x, n, up, .036, .004, .074), (-x, n, up, .036, .004, .074)):
        glass = d is n
        s.face(np.array([m + d * a + e * b * i + f * q * j for i, j in ((-1, -1), (-1, 1), (1, 1), (1, -1))]), d, (.55, .62, .72) if glass else (.05, .05, .06))
    hang(s, P.phone, 2.0)
    hang(s2(P), P.umbrella, 3.0)
    return [np.array(q) for q in out]


def s2(P):
    R, p = P.umbrella
    fist = np.mean([p[P.ix[f"R Finger{k}"]] for k in (1, 2, 3, 4)] + [p[P.ix["R Finger01"]]], 0)
    head = p[P.ix["Head"]] + (0, .1, 0)
    top = np.array([fist[0] * .55 + head[0] * .45, head[1] + .42, fist[2] * .45 + head[2] * .55])
    d = unit(top - fist)
    s = Shape()
    dark = (.07, .07, .08)
    s.rod(fist - d * .11, fist + d * .05, .014, .014, dark)
    s.rod(fist, top + d * .05, .006, .004, (.45, .45, .47))
    x = unit(np.cross(d, (0, 0, 1.0))); y = np.cross(x, d)
    N, rings = 8, ((0, 0), (.20, .035), (.38, .11), (.50, .21))
    cloth = (-1.0, 0.0, 0.0)                                      # the colour is that person's own
    at = lambda k, r: top + (x * np.cos(k * 2 * np.pi / N) + y * np.sin(k * 2 * np.pi / N)) * rings[r][0] - d * rings[r][1]
    for k in range(N):
        mid = lambda r: (at(k, r) + at(k + 1, r)) / 2 - d * (.012 * r)
        for a, b in ((at(k, 0), None),):
            pass
        for r in range(3):
            for p0, p1, q0, q1 in ((at(k, r), mid(r), at(k, r + 1), mid(r + 1)), (mid(r), at(k + 1, r), mid(r + 1), at(k + 1, r + 1))):
                pts = np.array([p0, p1, q1, q0]) if r else np.array([top, q1, q0])
                nn = unit(pts - (top - d * .62))
                s.face(pts, nn, cloth)
                s.face(pts[::-1], -nn, (-2.0, 0.0, 0.0))
        s.rod(at(k, 3), fist + d * (np.linalg.norm(top - fist) * .62), .002, .002, (.3, .3, .32), 3)
    return s
