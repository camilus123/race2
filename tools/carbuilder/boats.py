"""What the boats share. A boat is made at the size of a car, bow forward and the waterline at y = 0, and enlarged by the game;
it is one piece of plain parts and one of paint, as nobody comes nearer than a hundred metres."""
from fleet import *

RED, NAVY, CREAM, WOOD = (.45, .12, .09), (.10, .15, .24), (.88, .85, .76), (.45, .31, .18)


class Boat:
    def __init__(s, d):
        s.d, s.P = d, []
        s.tol, s.lmin, s.cell = ((.005, .045, .09), (.012, .09, .14))[min(d, 1)]

    def add(s, *pieces):
        for p in pieces:
            s.P.extend(p if isinstance(p, list) else [p])

    def solid(s, F, lo, hi, mat='white_plastic', colour=None, cell=None):
        p = solid(F, lo, hi, cell or s.cell, mat, s.tol, s.lmin)
        s.add(p if colour is None else tint(p, *colour, mat=mat))

    def hull(s, L, beam, sheer, keel, flare=.35, rake=.45, stern=.10, boot=.03, deck=.10, boot_colour=RED, deck_colour=CREAM, hull='paint', wall=.035):
        """L: half the length; beam(z): half the width at deck level; sheer(z): height of the edge; flare: how much narrower it is
        at the waterline towards the bow; rake: how far the stem leans; deck: how far below the edge the deck lies, 0 for one
        without bulwarks (a bulwark narrower than the grid is torn)."""
        def shape(P):
            x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
            top = sheer(z); k = np.clip((top - y) / (top - keel), 0, 1.2)
            bow = smooth(.3 * L, -L, z)
            zb = z - rake * (top - y) * bow                      # the stem leans, and with it the lines behind it
            w = beam(np.clip(zb, -L, L)) * (1 - (flare * bow + .08) * k - (.45 + .3 * bow) * k ** 4)
            f = (x - w) * .85
            f = smax(f, (keel - y) * .9, .04)
            return smax(f, z - (L - stern * k), .03)
        def whole(P):
            f = smax(shape(P), P[:, 1] - sheer(P[:, 2]), .008)
            return smax(f, -np.maximum(shape(P) + wall, sheer(P[:, 2]) - deck - P[:, 1]), .006) if deck else f
        q = Shell(whole,
                  (-beam(np.linspace(-L, L, 40)).max() - .1, keel - .1, -L - .15), (beam(np.linspace(-L, L, 40)).max() + .1, sheer(np.linspace(-L, L, 40)).max() + .1, L + .1), s.cell, s.tol, s.lmin, .4)
        q.loose = 3
        q.cut(lambda P: P[:, 1] - boot, 'boot', lambda P, N: N[:, 1] < .5, fine=(.05, .1)[min(s.d, 1)])
        q.cut(lambda P: (P[:, 1] - sheer(P[:, 2]) + deck - .012) if deck else shape(P) + .03, 'deck', lambda P, N: N[:, 1] > .5, 'body', fine=(.05, .1)[min(s.d, 1)])
        s.add(q.part('body', hull), tint(q.part('boot', 'white_plastic'), *boot_colour))
        if (q.L == 'deck').any():
            s.add(tint(q.part('deck', 'white_plastic'), *deck_colour, mat='cloth_light'))
        s.shape = shape

    def house(s, F, lo, hi, windows, colour=(.90, .90, .87), mat='white_plastic', cell=None):
        """A cabin with dark windows. windows: [(outline, view), ...]"""
        q = Shell(lambda P: smax(F(P), lo[1] + .05 - P[:, 1], .01), lo, hi, cell or s.cell, s.tol, s.lmin, .4); q.loose = 3
        for k, (g, view) in enumerate(windows):
            f = g if callable(g) else seen(g, view)
            q.cut(f, 'w%d' % k, lambda P, N, v=view: (np.abs(N[:, 0]) > .5) if v == SIDE else (np.abs(N[:, 2]) > .5), 'body', fine=(.03, .07)[min(s.d, 1)])
            s.add(q.part('w%d' % k, 'gloss_black'))
        p = q.part('body', mat)
        s.add(p if mat == 'paint' else tint(p, *colour, mat=mat))

    def pole(s, a, b, r, colour=(.75, .75, .74), n=6, end=None):
        s.add(tint(bar(ring(n if s.d == 0 else 4, r), [a, b], 'white_plastic', up=(0, 0, 1) if abs(b[1] - a[1]) > abs(b[2] - a[2]) else (0, 1, 0), scale=[1, end or 1]), *colour))

    def wire(s, a, b, r=.004):
        if s.d == 0:
            s.pole(a, b, r, (.35, .35, .36), 3)

    def rail(s, path, h, r=.006, posts=True):
        """Posts and a rail along a line, on both sides."""
        if s.d:
            return
        p = np.array(path, float); up = np.array([0, h, 0])
        for sg in (-1, 1):
            m = np.array([sg, 1, 1])
            for y in (1, .5):
                s.add(tint(bar(ring(4, r), p * m + up * y, 'white_plastic', caps=False), .8, .8, .8))
            for q in p if posts else ():
                s.add(tint(bar(ring(4, r), [q * m, q * m + up], 'white_plastic', up=(0, 0, 1), caps=False), .8, .8, .8))

    def sail(s, corners, belly_, colour=(.94, .93, .88), n=9):
        """Cloth between a foot and a head: corners = tack, clew, head; belly_: how far it fills, sideways."""
        n = n if s.d == 0 else 5
        a, b, c = (np.array(v, float) for v in corners)
        V = []
        for i in range(n):
            v = i / (n - 1)
            for j in range(n):
                u = j / (n - 1)
                p = a * (1 - v) + c * v + (b - a) * u * (1 - v) + (b - a) * .10 * np.sin(np.pi * v) * u      # the leech is round
                V.append(p + np.array([belly_ * np.sin(np.pi * u ** .8) * np.sin(np.pi * min(v + .22, 1)) , 0, 0]))
        T = [t for i in range(n - 1) for j in range(n - 1) for t in ([i * n + j, i * n + j + 1, (i + 1) * n + j + 1], [i * n + j, (i + 1) * n + j + 1, (i + 1) * n + j])]
        q = shaded(np.array(V), np.array(T), 'cloth_light', 80)
        q.V = q.V + q.N * .002; w = q.flipped(); w.V = w.V + w.N * .004
        s.add(tint([q, w], *colour, mat='cloth_light'))

    def done(s, scale, length):
        return {'body': [p for p in s.P if len(p.T)]}, {'length': length, 'scale': scale}
