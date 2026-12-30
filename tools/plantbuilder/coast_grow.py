"""Grows the trees of Cormorant Coast: Monterey cypresses the wind has shaped, Monterey pines, coast oaks and blue gums.
Called by build_trees.py; the parts of a tree are those of trees_grow.py.

Where they stand, how tall and how thick each is was settled long ago in scripts/track/scatter.gd: SPECIES there says
where the trunk of each kind leaves the ground, and a car runs into it there. So every trunk here has at half a metre
0.85 times the radius it has there, and open_land.gd puts it where the solid one stands. +X is where the wind blows to."""
import numpy as np

from trees_grow import Tree, UP, colonise, put_wood, thicken, unit, waves

# height in metres of one of size 1, and the radius of the solid trunk at half a metre
KINDS = dict(cypress=(8.1, 0.306), cypress_old=(7.2, 0.425), pine=(11.9, 0.255), oak=(6.6, 0.408), gum=(14.3, 0.289), pine_young=(5.8, 0.136))


def bent(points, step):
    """A smooth line through these points, one every `step` metres."""
    p = np.array(points, float)
    q = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]])
    out = []
    for i in range(1, len(q) - 2):
        n = max(2, int(np.linalg.norm(q[i + 1] - q[i]) / step * 4))
        t = (np.arange(n) / n)[:, None]
        out.append(0.5 * (2 * q[i] + (q[i + 1] - q[i - 1]) * t + (2 * q[i - 1] - 5 * q[i] + 4 * q[i + 1] - q[i + 2]) * t ** 2 + (3 * q[i] - q[i - 1] - 3 * q[i + 1] + q[i + 2]) * t ** 3))
    p = np.vstack(out + [p[-1:]])
    run = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))])
    s = np.linspace(0, run[-1], max(3, int(run[-1] / step)) + 1)
    return np.stack([np.interp(s, run, p[:, k]) for k in range(3)], -1)


def heap(rng, middle, size, many, hollow=0.5, under=-0.5):
    """Points in a rounded heap of leaves, more of them outside than inside, few on its underside, its outline uneven."""
    bump = waves(rng, 0.9 * max(size))
    out = np.zeros((0, 3))
    while len(out) < many:
        d = unit(rng.normal(size=(many * 3, 3)))
        r = rng.uniform(hollow ** 3, 1, len(d)) ** (1 / 3) * (1 + 0.24 * bump(d * np.array(size)))
        p = d * r[:, None]
        out = np.vstack([out, p[p[:, 1] > under]])
    return np.array(middle) + out[:many] * np.array(size)


def grown(kind, name, seed, trunk, heaps, step, leave, leaf, tip=0.012, last=4, up=0.22, onward=0.55, stray=0.09, reach=16, bark=1.0, per=130, stubs=0, extra=(), slimmer=0.0, flare=0.0):
    """`trunk`: its points; `heaps`: [middle, size, how dense]; `leave`: the height above which boughs leave the trunk;
    `leaf(tree, at, back, out, end, high)` hangs the twigs on the end of a bough; `extra`: more trunks from the foot; `slimmer`: by
    which part the trunk gets thinner on the way up beyond what its boughs take from it, and `flare`: how much wider its
    foot is. From 0.45 to 1.3 metres, where a car meets it, both leave it as thick as it is."""
    height, half = KINDS[kind]
    t = Tree(name, height, seed)
    rng = t.rng
    line = bent(trunk, step)
    nodes, parent = list(line), list(range(-1, len(line) - 1))
    many = len(line)
    first = [leave]
    for path in extra:               # a trunk that parts from the main one
        q = bent(path, step)
        at = int(np.argmin(np.linalg.norm(line - q[0], axis=1)))
        for i, p in enumerate(q[1:]):
            parent.append(at if i == 0 else len(nodes) - 1)
            nodes.append(p)
    P = np.vstack([heap(rng, m, s, int(per * d * (s[0] * s[2] + s[1] * (s[0] + s[2])) / 3)) for m, s, d in heaps])
    N, parent = colonise(rng, nodes, parent, P, step, 1.7 * step, reach * step, leave, up, onward, stray)
    kids, load, _ = thicken(N, parent, 1.0)        # just how many ends hang on each
    load = np.ones(len(N))
    for i in range(len(N) - 1, 0, -1):
        load[i] = sum(load[k] for k in kids[i]) if kids[i] else 1.0
        # and how many nodes there are beyond it, for where the twigs hang
    beyond = np.zeros(len(N), int)
    for i in range(len(N) - 1, 0, -1):
        beyond[parent[i]] = max(beyond[parent[i]], beyond[i] + 1)
    load[0] = load[1]
    main = np.arange(many)
    y = N[main, 1]
    # As thick at the foot as the solid trunk, and as thin as a twig at the ends.
    r = half * (load / np.interp(0.5, y, load[main])) ** (np.log(half / tip) / np.log(np.interp(0.5, y, load[main])))
    low = np.where(np.arange(len(N)) < many)[0]
    r[low] *= 1 + 0.42 * np.exp(-np.maximum(N[low, 1], -0.05) / (0.030 * height + 0.02))
    way_up = np.clip((N[low, 1] - 1.3) / (0.55 * height - 1.3), 0, 1)
    r[low] *= 1 - slimmer * way_up * way_up * (3 - 2 * way_up)
    r[low] *= 1 + flare * np.clip(1 - np.maximum(N[low, 1], 0) / 0.45, 0, 1) ** 2
    if slimmer:                      # no bough thicker than what it grows on
        for i in range(many, len(N)):
            r[i] = min(r[i], 0.92 * r[parent[i]])
    # The thickest line from the foot has to be the trunk that was laid down, whatever hangs on the others.
    load = load.copy()
    load[main] += load.max() * 2
    put_wood(t, N, r, kids, load, 0.016, bark, max(2, many // 14))
    axis = np.stack([np.interp(N[:, 1], y, N[main, 0]), N[:, 1], np.interp(N[:, 1], y, N[main, 2])], -1)
    low_at, high_at = P[:, 1].min(), P[:, 1].max()
    middles = np.array([h[0] for h in heaps], float)
    sizes = np.array([h[1] for h in heaps], float)
    for i in np.where(beyond < last)[0]:
        if i < many and kids[i] or beyond[i] > 1 and beyond[i] % 2:
            continue
        k = int(np.argmin(np.linalg.norm((N[i] - middles) / sizes, axis=1)))
        q = (N[i] - middles[k]) / sizes[k]
        out = unit(q / sizes[k] + 1e-6)
        leaf(t, N[i], unit(N[i] - N[parent[i]]), out, not kids[i], np.clip((N[i][1] - low_at) / (high_at - low_at), 0, 1), min(np.linalg.norm(q), 1.2))
    for k in range(stubs):           # dead boughs that have lost their bark
        a = rng.uniform(0, 6.28)
        i = int(np.interp(rng.uniform(0.22, 0.62), [0, 1], [0, many - 1]))
        way = unit(np.array([np.cos(a), rng.uniform(-0.1, 0.5), np.sin(a)]))
        l = rng.uniform(0.6, 1.5) * height / 10
        p = [line[i], line[i] + way * l * 0.5 + UP * rng.normal(0, 0.06) * l, line[i] + way * l]
        t.tube(p, [0.035 * l + 0.01, 0.022 * l + 0.008, 0.006], 4, rng.uniform(0.2, 0.6), 1.15)
        t.card(p[1], way + rng.normal(0, 0.3, 3), rng.normal(0, 1, 3), l * 0.9, 0, 3, np.ones(3) * rng.uniform(0.8, 1.1), 0.3)
    ends = np.array([c[0] + c[1] * c[3] for c in t.cards])
    t.height = ends[:, 1].max() * 1.005               # one unit of the model, to the last twig
    t.wide = max(1.0, np.hypot(ends[:, 0], ends[:, 2]).max() / t.height / 0.243)
    # How far off its foot the trunk is from 0.2 to 1 metre up: open_land.gd puts it where the solid one stands.
    t.trunk_off = [[round(float(np.interp(h, y, N[main, k])), 4) for k in (0, 2)] for h in np.arange(0.2, 1.01, 0.1)]
    t.middle = lambda h: np.array([np.interp(h, y, N[main, 0]), h, np.interp(h, y, N[main, 2])])
    return t


def shade(rng, high, deep, spread=0.05):
    return rng.uniform(0.88, 1.12) * (0.90 + 0.14 * high) * (0.80 + 0.22 * min(deep, 1.0)) * np.array([1 + rng.normal(0, spread), 1, 0.97])


def cypress_leaf(size):
    """Plumes that rise from the boughs and lie back with the wind: flat on top, thin below."""
    def leaf(t, at, back, out, end, high, deep):
        rng = t.rng
        for j in range(4 if end else 2):
            a = rng.uniform(0, 6.28)
            w = unit(back * 0.55 + out * 0.45 + UP * rng.uniform(0.05, 0.75) + np.array([0.42, 0, 0]) + np.array([np.cos(a), 0, np.sin(a)]) * 0.55)
            t.card(at - back * size * 0.12, w, np.cross(w, UP) + rng.normal(0, 0.55, 3), size * rng.uniform(0.75, 1.22), 0, rng.integers(2), shade(rng, high, deep), 0.35 * (0.8 - deep) - (0.12 if end else 0))
    return leaf


def pine_leaf(size, young=False):
    def leaf(t, at, back, out, end, high, deep):
        rng = t.rng
        for j in range(3 if end else 2):
            a = rng.uniform(0, 6.28)
            w = unit(back * 0.7 + out * 0.35 + UP * rng.uniform(0.0, 0.8) + np.array([np.cos(a), 0, np.sin(a)]) * 0.6)
            t.card(at - back * size * 0.15, w, np.cross(w, UP) + rng.normal(0, 0.7, 3), size * rng.uniform(0.75, 1.2), 0, 6 if young else 4 + rng.integers(2), shade(rng, high, deep), 0.35 * (0.8 - deep) - (0.12 if end else 0))
    return leaf


def oak_leaf(size):
    def leaf(t, at, back, out, end, high, deep):
        rng = t.rng
        for j in range(4 if end else 2):
            w = unit(back * 0.35 + out * 0.75 + UP * rng.uniform(-0.45, 0.45) + rng.normal(0, 0.55, 3))
            t.card(at - w * size * 0.15, w, np.cross(w, UP) + rng.normal(0, 0.9, 3), size * rng.uniform(0.75, 1.2), 0, 8 + rng.integers(2), shade(rng, high, deep), 0.35 * (0.8 - deep) - (0.12 if end else 0))
    return leaf


def gum_leaf(size):
    """Bunches that hang straight down from the ends of thin boughs."""
    def leaf(t, at, back, out, end, high, deep):
        rng = t.rng
        for j in range(4 if end else 2):
            a = rng.uniform(0, 6.28)
            side = np.array([np.cos(a), 0, np.sin(a)])
            w = unit(side * rng.uniform(0.15, 0.95) + out * 0.25 - UP * rng.uniform(0.25, 1.0))
            t.card(at + side * 0.05, w, rng.normal(0, 1, 3), size * rng.uniform(0.75, 1.25), 0, 10 + rng.integers(2), shade(rng, high, deep, 0.07), 0.35 * (0.8 - deep) - (0.12 if end else 0))
    return leaf


def all_trees():
    c, o, g = cypress_leaf(0.80), oak_leaf(0.68), gum_leaf(0.95)
    return [
        # Flat layers one above the other, all pushed to the lee side.
        grown("cypress", "cypress", 101, [(0, -0.4, 0), (0.10, 2.0, 0.05), (0.55, 4.2, 0.1), (1.3, 6.2, 0.2)],
              [[(1.5, 4.7, 1.2), (2.5, 0.62, 1.9), 1], [(2.6, 5.9, -0.7), (2.3, 0.60, 1.8), 1], [(0.1, 5.5, -1.3), (1.7, 0.55, 1.5), 1], [(2.0, 7.2, 0.4), (1.9, 0.62, 1.6), 1.1], [(-0.7, 4.1, 0.9), (1.2, 0.42, 1.1), 0.8]],
              0.20, 2.3, c, up=0.05, stubs=3),
        grown("cypress", "cypress_b", 102, [(0, -0.4, 0), (-0.10, 1.6, 0.1), (0.35, 3.4, -0.2), (0.6, 5.4, -0.1), (1.0, 6.8, 0)],
              [[(-0.6, 4.4, -1.2), (1.7, 0.60, 1.5), 1], [(1.6, 5.1, -1.1), (2.1, 0.60, 1.6), 1], [(1.2, 6.4, 1.1), (2.2, 0.62, 1.6), 1], [(1.4, 7.4, -0.2), (1.6, 0.55, 1.5), 1.1], [(2.4, 4.1, 1.0), (1.5, 0.45, 1.3), 0.9]],
              0.20, 2.0, c, up=0.08, stubs=4, extra=[[(0.1, 2.4, 0), (0.9, 3.7, 0.6), (1.3, 5.2, 0.9)]]),
        grown("cypress", "cypress_c", 103, [(0, -0.4, 0), (0.25, 1.8, 0), (0.95, 3.7, 0.2), (2.1, 5.3, 0.1), (3.0, 6.3, 0)],
              [[(2.9, 6.9, 0.1), (2.2, 0.66, 1.9), 1.1], [(1.2, 5.7, 1.3), (1.9, 0.52, 1.4), 1], [(3.4, 5.4, -1.0), (1.8, 0.50, 1.5), 1], [(0.5, 4.6, -1.0), (1.4, 0.45, 1.2), 0.8]],
              0.20, 2.4, c, up=0.05, stubs=3),
        # Old ones that have given in to it.
        grown("cypress_old", "cypress_old", 104, [(0, -0.4, 0), (0.5, 1.6, 0.1), (1.5, 3.1, 0.3), (2.8, 4.3, 0.4)],
              [[(3.2, 4.9, 1.1), (2.8, 0.60, 2.0), 1], [(0.8, 4.3, -1.5), (2.0, 0.52, 1.6), 0.9], [(1.7, 5.4, 1.6), (2.1, 0.52, 1.6), 1], [(4.4, 5.6, -0.8), (2.0, 0.55, 1.7), 1], [(2.7, 6.4, 0.1), (2.1, 0.56, 1.7), 1.1]],
              0.205, 1.7, c, up=0.02, stubs=4, slimmer=0.35, flare=0.45),
        grown("cypress_old", "cypress_old_b", 105, [(0, -0.4, 0), (0.45, 1.3, -0.1), (0.9, 2.8, 0.1), (1.9, 4.3, 0.0)],
              [[(0.0, 4.7, 1.3), (2.0, 0.55, 1.6), 0.9], [(2.4, 5.0, -1.3), (2.5, 0.58, 1.8), 1], [(1.5, 6.3, 0.2), (2.4, 0.62, 1.8), 1.1], [(4.0, 4.6, 0.9), (2.1, 0.50, 1.6), 0.95]],
              0.205, 1.5, c, up=0.02, stubs=4, slimmer=0.35, flare=0.45, extra=[[(0.55, 1.5, 0), (1.7, 2.5, 0.7), (3.2, 3.6, 0.9)]]),
        # Monterey pines: boughs of very different length, open, the top rounded.
        grown("pine", "pine", 106, [(0, -0.4, 0), (0.06, 3.0, 0.0), (-0.1, 6.5, 0.15), (0.15, 9.6, 0.0), (0.1, 11.2, 0)],
              [[(1.5, 4.6, 0.6), (1.4, 0.62, 1.2), 0.9], [(-1.3, 5.9, -0.9), (1.3, 0.65, 1.2), 0.9], [(0.6, 6.9, -1.4), (1.3, 0.65, 1.0), 0.9], [(-0.7, 7.9, 1.2), (1.2, 0.65, 1.1), 1], [(1.1, 8.7, 0.5), (1.2, 0.65, 1.1), 1], [(-0.6, 9.8, -0.5), (1.1, 0.65, 1.0), 1], [(0.3, 11.1, 0.1), (1.0, 0.72, 0.9), 1.1]],
              0.21, 2.6, pine_leaf(0.86), up=0.12, per=120, stubs=7),
        grown("pine", "pine_b", 107, [(0, -0.4, 0), (0.05, 2.6, 0.05), (0.3, 5.6, -0.1), (0.2, 8.6, 0.1), (0.5, 10.8, 0.1)],
              [[(-1.4, 7.2, 0.5), (1.3, 0.60, 1.2), 0.9], [(1.9, 8.2, -0.5), (1.4, 0.66, 1.2), 1], [(0.1, 9.0, 1.5), (1.3, 0.62, 1.1), 1], [(-0.6, 10.1, -0.8), (1.3, 0.66, 1.2), 1], [(1.0, 11.0, 0.3), (1.5, 0.76, 1.3), 1.1], [(1.2, 5.8, 0.9), (1.0, 0.45, 0.9), 0.7]],
              0.21, 3.6, pine_leaf(0.86), up=0.12, per=120, stubs=9),
        grown("pine", "pine_c", 108, [(0, -0.4, 0), (-0.05, 3.2, 0.0), (0.05, 6.8, 0.0), (-0.1, 10.2, 0.1), (0, 11.3, 0)],
              [[(-1.4, 3.3, 0.9), (1.4, 0.60, 1.2), 0.9], [(1.4, 3.9, -1.0), (1.4, 0.62, 1.2), 0.9], [(0.9, 5.3, 1.3), (1.4, 0.65, 1.2), 0.9], [(-1.3, 6.2, -0.8), (1.3, 0.62, 1.1), 0.9], [(1.0, 7.3, -0.6), (1.2, 0.62, 1.1), 1], [(-0.6, 8.5, 0.8), (1.1, 0.66, 1.0), 1], [(0.3, 9.8, -0.2), (1.0, 0.72, 0.9), 1], [(0, 11.2, 0.1), (0.7, 0.70, 0.7), 1.1]],
              0.21, 2.0, pine_leaf(0.86), up=0.15, per=120, stubs=4),
        # Coast live oaks: a short crooked trunk that parts low, limbs that sink and rise again, a wide dark dome.
        grown("oak", "oak", 109, [(0, -0.4, 0), (0.10, 1.1, 0.0), (-0.15, 2.0, 0.15), (0.4, 3.4, 0.3), (0.3, 5.0, 0)],
              [[(0.1, 4.9, 0.0), (2.5, 1.50, 2.4), 1], [(2.6, 3.7, 0.8), (1.9, 1.15, 1.8), 1], [(-2.4, 3.6, -0.9), (1.9, 1.10, 1.8), 1], [(0.3, 3.7, 2.6), (1.9, 1.05, 1.7), 1], [(-0.6, 3.8, -2.6), (1.8, 1.05, 1.7), 1]],
              0.205, 1.4, o, up=0.10, stray=0.20, per=130, stubs=1, extra=[[(0.0, 1.5, 0.05), (-1.1, 2.4, -0.5), (-2.2, 3.3, -0.8)], [(-0.05, 1.8, 0.1), (1.2, 2.5, 0.9), (2.3, 3.3, 0.8)]]),
        grown("oak", "oak_b", 110, [(0, -0.4, 0), (0.12, 0.9, 0.05), (0.7, 2.1, 0.0), (1.0, 3.5, -0.3), (1.6, 4.9, -0.2)],
              [[(1.2, 5.0, -0.3), (2.4, 1.35, 2.2), 1], [(3.2, 3.9, 0.6), (1.7, 1.05, 1.6), 1], [(-1.5, 4.1, 0.8), (1.9, 1.15, 1.7), 1], [(0.6, 3.6, -2.5), (1.7, 0.95, 1.5), 1], [(1.0, 3.7, 2.3), (1.7, 0.95, 1.5), 1]],
              0.205, 1.4, o, up=0.08, stray=0.22, per=130, stubs=2, extra=[[(0.35, 1.4, 0.05), (-0.5, 2.5, 0.5), (-1.4, 3.7, 0.8)]]),
        grown("oak", "oak_c", 111, [(0, -0.4, 0), (0.05, 1.3, 0.1), (0.35, 2.7, -0.15), (-0.2, 4.0, 0.1), (0.0, 5.2, 0.2)],
              [[(-0.2, 5.2, 0.2), (2.1, 1.25, 2.0), 1], [(1.9, 4.2, -1.2), (1.8, 1.10, 1.6), 1], [(-2.2, 4.0, 0.6), (1.7, 1.05, 1.6), 1], [(0.5, 4.1, 2.2), (1.7, 1.05, 1.6), 1]],
              0.205, 1.7, o, up=0.12, stray=0.20, per=130, stubs=2, extra=[[(0.15, 1.8, 0.0), (1.2, 2.9, -0.7), (1.9, 3.9, -1.2)], [(0.3, 2.2, 0.0), (-1.0, 3.0, 0.4), (-2.1, 3.7, 0.6)]]),
        # Blue gums: tall and bare below, the leaves in loose heaps with sky between them.
        grown("gum", "gum", 112, [(0, -0.4, 0), (0.15, 3.6, 0.1), (-0.1, 8.0, -0.1), (0.3, 12.0, 0.1), (0.3, 13.2, 0.1)],
              [[(1.7, 9.0, 0.4), (1.3, 1.05, 1.2), 0.8], [(-1.5, 10.2, -0.6), (1.3, 1.10, 1.2), 0.8], [(0.4, 13.0, 0.3), (1.3, 1.10, 1.3), 0.9], [(-0.5, 7.9, 1.6), (1.1, 0.85, 1.0), 0.7], [(0.8, 11.2, -1.5), (1.2, 1.0, 1.1), 0.8]],
              0.235, 5.0, g, up=0.30, per=95, stubs=3, slimmer=0.42, flare=0.55),
        grown("gum", "gum_b", 113, [(0, -0.4, 0), (0.12, 3.2, 0.05), (0.5, 6.8, 0.2), (0.35, 10.6, 0.0), (0.7, 13.0, 0)],
              [[(0.7, 13.0, 0.0), (1.4, 1.10, 1.3), 0.9], [(-1.3, 11.6, 0.8), (1.2, 1.05, 1.1), 0.8], [(1.9, 10.6, -0.8), (1.2, 1.0, 1.1), 0.8], [(-1.6, 8.8, -0.9), (1.1, 0.90, 1.0), 0.8], [(1.5, 8.1, 1.2), (1.1, 0.85, 1.0), 0.7]],
              0.235, 5.4, g, up=0.34, per=95, stubs=3, slimmer=0.42, flare=0.55, extra=[[(0.45, 6.0, 0.15), (-0.6, 8.2, -0.4), (-1.1, 10.6, 0.3)]]),
        grown("gum", "gum_c", 114, [(0, -0.4, 0), (0.14, 3.8, 0.1), (0.05, 7.6, 0.35), (-0.3, 11.2, 0.2), (-0.2, 13.0, 0.2)],
              [[(-0.2, 13.1, 0.2), (1.2, 1.05, 1.2), 0.9], [(1.2, 11.9, 0.6), (1.2, 1.0, 1.1), 0.8], [(-1.6, 11.0, -0.4), (1.2, 1.0, 1.1), 0.8], [(0.3, 10.0, 1.7), (1.1, 0.95, 1.0), 0.8], [(0.6, 9.4, -1.4), (1.1, 0.90, 1.0), 0.8], [(-1.2, 8.4, 1.0), (0.9, 0.75, 0.9), 0.6]],
              0.235, 6.0, g, up=0.34, per=95, stubs=4, slimmer=0.42, flare=0.55),
        grown("pine_young", "pine_young", 115, [(0, -0.3, 0), (0.0, 1.9, 0.0), (0.05, 4.2, 0.0), (0.03, 5.5, 0.0)],
              [[(0.7, 1.4, 0.3), (0.75, 0.42, 0.7), 1], [(-0.6, 1.7, -0.4), (0.75, 0.42, 0.7), 1], [(0.1, 2.4, 0.6), (0.7, 0.42, 0.6), 1], [(0.2, 2.8, -0.6), (0.65, 0.42, 0.6), 1], [(-0.4, 3.4, 0.2), (0.60, 0.42, 0.55), 1], [(0.3, 4.1, 0.1), (0.50, 0.45, 0.45), 1], [(0.05, 5.1, 0), (0.34, 0.55, 0.34), 1.3]],
              0.135, 0.7, pine_leaf(0.50, True), up=0.22, per=330, stubs=1),
    ]
