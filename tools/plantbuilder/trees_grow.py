"""Grows the trees: trunk, branches and the twigs on them, each from a fixed seed. Called by build_trees.py.

A tree is made of tubes (trunk, branches: a line of points with a thickness at each) and cards (one twig each: where
its foot sits on the branch, which way it points, which way its flat side lies, how long and wide it is). Everything
is in metres here, the trunk's foot at 0; build_trees.py makes the tree one unit tall.

Every card and branch has a rank from 0 to 1. A tree that is small on the screen shows only those with a low rank;
see shaders/tree_leaves.gdshaderinc."""
import numpy as np

UP = np.array([0.0, 1.0, 0.0])
GOLDEN = 0.6180339887498949


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)


class Tree:
    def __init__(self, name, height, seed):
        self.name, self.height, self.rng = name, height, np.random.default_rng(seed)
        self.wide = 1.0       # how much wider than tall one unit of the model is drawn
        self.tubes = []       # dict: points, radii, sides, rank, bark
        self.cards = []       # foot, way, side, long, wide, cell, tint, rank, order

    def tube(self, points, radii, sides, rank, bark=1.0):
        self.tubes.append(dict(points=np.array(points, float), radii=np.array(radii, float), sides=sides, rank=rank, bark=bark))

    def card(self, foot, way, side, long, wide, cell, tint, bias=0.0):
        way = unit(np.asarray(way, float))
        side = np.asarray(side, float)
        side = unit(side - way * (side @ way))
        self.cards.append((np.asarray(foot, float), way, side, long, wide, cell, np.asarray(tint, float), bias))

    def rank_cards(self):
        """Neighbours on a branch get ranks far apart, so whatever share is left is spread evenly over the tree.
        `bias` makes small and hidden twigs go sooner."""
        n = len(self.cards)
        r = (np.arange(n) * GOLDEN) % 1.0 + np.array([c[7] for c in self.cards])
        order = np.argsort(r, kind="stable")
        rank = np.empty(n)
        rank[order] = (np.arange(n) + 0.5) / n
        return rank


def trunk(tree, r0, lean, tip=0.004, rings=16, sides=12, power=0.85, top=1.0):
    """A trunk with a flare at its foot and slight bends. Returns the function height -> its middle there."""
    h = tree.height * top
    rng = tree.rng
    a = rng.uniform(0, 6.28, 4)
    def middle(y):
        t = np.asarray(y) / tree.height
        x = lean[0] * np.sin(t * np.pi) + 0.0022 * tree.height * np.sin(t * 9 + a[0]) * np.minimum(t * 6, 1) * (1 - t)
        z = lean[1] * np.sin(t * np.pi) + 0.0022 * tree.height * np.sin(t * 7 + a[1]) * np.minimum(t * 6, 1) * (1 - t)
        return np.stack([x, np.asarray(y, float) * 1.0, z], -1)
    def radius(y):
        t = np.clip(np.asarray(y) / h, 0, 1)
        flare = 0.32 * np.exp(-np.maximum(np.asarray(y), -0.012 * tree.height) / (0.018 * tree.height))
        return np.maximum(r0 * (1 - t) ** power, tip) * (1 + flare)
    y = np.concatenate([[-0.03 * tree.height, 0.0, 0.010 * tree.height, 0.025 * tree.height, 0.05 * tree.height], np.linspace(0.09, 1.0, rings - 5) * h])
    tree.tube(middle(y), radius(y), sides, -1.0)
    tree.middle, tree.radius = middle, radius
    return middle, radius


def spruce(name, height, seed, spread, foot, whorl, per_whorl, twig_gap, twig_long, hang, lift_top, lift_low, dead_from=None,
           old=False, young=False, ragged=0.15, lean=(0, 0), shape=0.80):
    t = Tree(name, height, seed)
    rng = t.rng
    middle, radius = trunk(t, 0.0100 * height, lean, power=0.80)
    crown = height - foot
    y = foot
    levels = []
    while y < height * 0.985:
        k = (y - foot) / crown
        levels.append((y, k, per_whorl, 1.0))
        gap = whorl * (1.10 - 0.58 * k) * rng.uniform(0.85, 1.15)
        if k < 0.93:
            levels.append((y + gap * rng.uniform(0.3, 0.7), k, max(2, per_whorl - 3), 0.62))     # small ones between
        y += gap
    turn = 0.0
    for y, k, many, share in levels:
        turn += rng.uniform(0.4, 1.0)
        for b in range(many):
            a = turn + 2 * np.pi * (b + rng.uniform(-0.28, 0.28)) / many
            l = spread * ((1 - k) ** shape * min(1.0, 0.74 + k * 2.0) + 0.03) * share * rng.uniform(1 - ragged, 1 + ragged * 0.6)
            l = min(l, spread * 1.12)
            _spruce_branch(t, y + rng.uniform(-0.06, 0.06) * whorl, a, max(l, 0.12), k, twig_gap, twig_long, hang, lift_top, lift_low, old, young)
    # The leader: a bare shoot with a few twigs up.
    top = middle(height * 0.955)
    for b in range(5):
        a = b * 2.4
        t.card(top + UP * (b - 2) * 0.006 * height, UP * 1.0 + np.array([np.cos(a), 0, np.sin(a)]) * (0.55 if b < 4 else 0.02), [np.sin(a), 0, -np.cos(a)],
               twig_long * (0.34 if b < 4 else 0.80), 0, 2, [1.05, 1.05, 1.0], -0.6)
    if dead_from is not None:
        y = dead_from
        while y < foot * 1.06:
            for b in range(rng.integers(2, 5)):
                a = rng.uniform(0, 6.28)
                l = spread * rng.uniform(0.18, 0.55) * (0.6 + 0.5 * (y - dead_from) / max(foot - dead_from, 0.1))
                out = np.array([np.cos(a), 0, np.sin(a)])
                p0 = middle(y) + out * radius(y) * 0.6
                fall = rng.uniform(0.05, 0.35)
                pts = [p0 + out * l * s + UP * l * (-fall * s + 0.10 * s * s) for s in (0, 0.35, 0.7, 1.0)]
                t.tube(pts, [0.010 * l + 0.008, 0.007 * l + 0.006, 0.004 * l + 0.004, 0.003], 3, rng.uniform(0.35, 0.8), 0.8)
                for s in np.arange(0.35, 1.0, 0.16):
                    at = p0 + out * l * s + UP * l * (-fall * s + 0.10 * s * s)
                    sd = np.array([-out[2], 0, out[0]]) * rng.choice([-1, 1])
                    t.card(at, out * 0.8 + sd * 0.7 - UP * rng.uniform(0, 0.4), np.cross(UP, out) + rng.normal(0, 0.4, 3), twig_long * rng.uniform(0.6, 1.0), 0, 3,
                           np.ones(3) * rng.uniform(0.8, 1.1), 0.35)
            y += whorl * rng.uniform(0.6, 1.3)
    return t


def _spruce_branch(t, y, a, l, k, gap, twig_long, hang, lift_top, lift_low, old, young):
    """`k`: 0 at the crown's foot, 1 at the top. Branches stand up near the top, lie flat half way and hang below,
    with their ends turned up again."""
    rng = t.rng
    out = np.array([np.cos(a), 0.0, np.sin(a)])
    across = np.array([-np.sin(a), 0.0, np.cos(a)])
    lift = np.radians(lift_low + (lift_top - lift_low) * k ** 1.3 + rng.uniform(-6, 6))
    sag = (0.34 if old else 0.24) * (1 - k) ** 0.8
    swing = rng.uniform(-0.10, 0.10)
    n = 6
    s = np.linspace(0, 1, n + 1)
    pts = t.middle(y)[None] + out[None] * (np.cos(lift) * l * s)[:, None] + UP[None] * (l * (np.sin(lift) * s - sag * np.sin(np.pi * s * 0.78) * 0.75 + 0.10 * s ** 3))[:, None] \
        + across[None] * (l * swing * s * s)[:, None]
    r0 = min(0.0085 * l + 0.004, float(t.radius(y)) * 0.6)
    t.tube(pts[[0, 2, 4, 6]], [r0, r0 * 0.70, r0 * 0.42, 0.003], 3, float(np.clip(1.05 - l / 4.2, 0.12, 0.95)))
    tint = rng.uniform(0.90, 1.08) * (0.94 + 0.10 * k)
    warm = rng.normal(0, 0.03)
    tint = tint * np.array([1 + warm, 1, 1 - warm])
    bare = (0.16 if old else 0.05) * (1 - k)
    many = max(2, int(l * (1 - bare) / gap))
    for j in range(many * 2):
        q = bare + (1 - bare) * (j + 0.5 + rng.uniform(-0.35, 0.35)) / (many * 2)
        i = min(int(q * n), n - 1)
        at = pts[i] + (pts[i + 1] - pts[i]) * (q * n - i)
        way = unit(pts[i + 1] - pts[i])
        sd = across * (1 if j % 2 else -1)
        h = hang * (1 - k) ** 0.7 * rng.uniform(0.6, 1.35)
        angle = np.radians(rng.uniform(46, 66))
        w = way * np.cos(angle) + sd * np.sin(angle)
        w = unit(w * np.cos(h) - UP * np.sin(h) + UP * (0.18 * k))
        size = twig_long * (0.55 + 0.60 * np.sin(np.pi * min(1, 0.18 + q * 0.80))) * min(1.0, 0.45 + l / (3.2 * twig_long)) * (1 - 0.38 * k ** 2) * rng.uniform(0.8, 1.18)
        # The flat side of a twig lies as the branch does; one that hangs shows it to the side.
        flat = way * np.cos(h * 0.7) + rng.normal(0, 0.30, 3)
        cell = 1 if (h > 0.55 and rng.uniform() < 0.75) else (2 if (young or k > 0.72) and rng.uniform() < 0.7 else 0)
        inner = 0.80 + 0.22 * q
        t.card(at, w, flat, size, 0, cell, tint * inner * rng.uniform(0.92, 1.08), 0.30 * (1 - q) - 0.25 * (size / twig_long - 0.8) - 0.35 * max(0.0, k - 0.6) / 0.4)
    for j in range(2):         # its end
        w = unit(unit(pts[-1] - pts[-2]) + UP * 0.10 + across * (0.35 * (j * 2 - 1)))
        t.card(pts[-1] - w * min(twig_long * 0.25, l * 0.5), w, across + UP * rng.normal(0, 0.3), twig_long * (1 - 0.5 * k ** 2) * rng.uniform(0.85, 1.1), 0, 2 if young or rng.uniform() < 0.5 else 0, tint * 1.05, -0.35)


def larch(name, height, seed, spread, foot, gap, many, twig_long, hang, young=False, lean=(0, 0), shape=0.62):
    """Few boughs of very unequal length, set anyhow round the trunk, that sink outwards and turn up again at their ends.
    From them long thin twigs hang straight down. One sees the trunk and the sky between them."""
    t = Tree(name, height, seed)
    rng = t.rng
    middle, radius = trunk(t, 0.0100 * height, lean, power=0.86)
    t.lowest = (0.11 if name == "larch_old" else 0.165) * height        # nothing hangs lower: crown() in forest.gd
    crown = height - foot
    y, turn = foot, 0.0
    while y < height * 0.975:
        k = (y - foot) / crown
        for b in range(many if k < 0.85 else 3):
            turn += 2.399963 + rng.uniform(-0.5, 0.5)
            l = spread * ((1 - k) ** shape * min(1.0, 0.62 + 1.7 * k) + 0.035) * (rng.uniform(0.35, 0.62) if rng.uniform() < 0.38 else rng.uniform(0.72, 1.05))
            _larch_branch(t, y + rng.uniform(0, 1) * gap * (1.1 - 0.6 * k) / 1.2, turn, max(l, 0.12), k, twig_long, hang, young)
        y += gap * (1.15 - 0.70 * k) * rng.uniform(0.85, 1.2)
    top = middle(height * 0.965)
    for b in range(4):
        a = b * 2.1
        t.card(top + UP * (b - 2) * 0.006 * height, UP + np.array([np.cos(a), 0, np.sin(a)]) * (0.7 if b < 3 else 0.02), [np.sin(a), 0, -np.cos(a)], twig_long * (0.28 if b < 3 else 0.55), 0, 10, [1.03, 1.05, 1.0], -0.6)
    if foot > 4.0:                 # dead stubs on the bare trunk
        for y in np.arange(max(foot * 0.42, t.lowest + 0.3), foot, 0.8):
            a = rng.uniform(0, 6.28)
            out = np.array([np.cos(a), -0.12, np.sin(a)])
            l = rng.uniform(0.25, 1.1)
            p0 = middle(y) + out * radius(y) * 0.6
            t.tube([p0, p0 + out * l * 0.5 + UP * 0.02, p0 + out * l], [0.016, 0.010, 0.004], 3, rng.uniform(0.3, 0.7), 0.85)
    return t


def _larch_branch(t, y, a, l, k, twig_long, hang, young):
    rng = t.rng
    out = np.array([np.cos(a), 0.0, np.sin(a)])
    across = np.array([-np.sin(a), 0.0, np.cos(a)])
    lift = np.radians(-8 + 52 * k ** 1.6 + (10 if young else 0) + rng.uniform(-9, 9))
    sag = rng.uniform(0.30, 0.52) * (1 - k) ** 0.7
    swing = rng.uniform(-0.30, 0.30)
    n = 9
    s = np.linspace(0, 1, n + 1)
    pts = t.middle(y)[None] + out[None] * (np.cos(lift) * l * s)[:, None] + UP[None] * (l * (np.sin(lift) * s - sag * np.sin(np.pi * s * 0.72) * 0.8 + 0.34 * s ** 3.2))[:, None] \
        + across[None] * (l * swing * np.sin(s * 2.4))[:, None]
    pts[:, 1] = np.maximum(pts[:, 1], t.lowest + 0.02 * t.height * s)
    r0 = min(0.0095 * l + 0.004, float(t.radius(y)) * 0.6)
    line = [0, 1, 2, 3, 4, 5, 6, 7, 9] if l > 0.075 * t.height else [0, 2, 4, 6, 9]       # as many bends as one can see
    t.tube(pts[line], np.maximum(r0 * (1 - 0.86 * np.array(line) / 9), 0.003), 3, float(np.clip(1.0 - l / 5.0, 0.10, 0.92)))
    tint = rng.uniform(0.90, 1.10) * (0.93 + 0.12 * k) * np.array([1 + rng.normal(0, 0.05), 1, 0.97])
    many = max(4, int(l / (0.092 * (0.6 if young else 1.0))))
    for j in range(many):
        q = 0.10 + 0.90 * (j + rng.uniform(0.1, 0.9)) / many
        i = min(int(q * n), n - 1)
        at = pts[i] + (pts[i + 1] - pts[i]) * (q * n - i)
        way = unit(pts[i + 1] - pts[i])
        sd = across * (1 if j % 2 else -1)
        falls = hang * (1 - k) ** 0.6 * rng.uniform(0.15, 1.15)       # 0: along the bough, 1: straight down
        w = unit((way * 0.75 + sd * rng.uniform(0.35, 1.0)) * max(1 - falls, 0.05) - UP * falls + UP * 0.25 * k)
        size = twig_long * rng.uniform(0.55, 1.20) * min(1.0, 0.42 + l / (2.6 * twig_long)) * (1 - 0.72 * k ** 2)
        lie = np.cross(w, unit(rng.normal(0, 1, 3) + out * 0.4))
        if at[1] + min(w[1], 0) * size < t.lowest:
            continue
        t.card(at, w, lie, size, 0, 10 if falls < 0.35 else 8 + rng.integers(2), tint * (0.86 + 0.18 * q) * rng.uniform(0.92, 1.08), 0.25 * (1 - q) - 0.2 * (size / twig_long - 0.8) - 0.3 * max(0.0, k - 0.6) / 0.4)
    t.card(pts[-1] - unit(pts[-1] - pts[-2]) * min(twig_long * 0.2, l * 0.4), unit(unit(pts[-1] - pts[-2]) + UP * 0.12), across, twig_long * 0.75 * (1 - 0.7 * k ** 2), 0, 10, tint * 1.05, -0.35)


def waves(rng, long, many=14):
    """Smooth bumps in space, about -1 to 1: `long` is how far apart they are, in metres."""
    way = unit(rng.normal(size=(many, 3))) * (2 * np.pi / (long * rng.uniform(0.7, 1.5, (many, 1))))
    at = rng.uniform(0, 2 * np.pi, many)
    return lambda p: np.cos(np.asarray(p) @ way.T + at).sum(-1) / np.sqrt(many / 2) * 0.6


def crown_room(rng, height, foot, spread, many, rough, gaps, widest, lopsided, low, top):
    """Points where a broad-leaved crown has its leaves: a rounded body with an uneven outline, holes in it and lower
    boughs that begin at different heights, so that nowhere an edge runs round it. More are outside than inside."""
    bump, hole, edge = waves(rng, 0.30 * height), waves(rng, 0.20 * height), waves(rng, 0.42 * height)
    turn, P = rng.uniform(0, 2 * np.pi), []
    while len(P) < many:
        n = many * 4
        k = rng.uniform(0, 1, n)
        a = rng.uniform(0, 2 * np.pi, n)
        round_it = np.stack([np.cos(a), np.zeros(n), np.sin(a)], -1)
        y = foot + (height * 0.985 - foot) * k
        body = np.where(k < widest, 1 - (1 - low) * (1 - k / widest) ** 2.0, np.maximum(1 - (np.maximum(k - widest, 0) / (1 - widest)) ** 2.3, 0) ** top)
        out = np.minimum(spread * body * (1 + rough * bump(round_it * spread * 0.8 + UP * y[:, None])), spread)
        r = out * rng.uniform(0.04, 1.0, n) ** (1 / 2.3)
        shift = lopsided * spread * np.sin(np.pi * np.clip(k, 0, 1)) ** 2
        p = round_it * r[:, None] + UP * y[:, None] + np.array([np.cos(turn), 0, np.sin(turn)]) * shift[:, None]
        begins = 0.10 * (edge(round_it * spread * 1.3) + 0.8) * (1 - r / spread * 0.3)
        ok = (rng.uniform(0, 1, n) < body ** 2 + 0.05) & (hole(p) > gaps + rng.normal(0, 0.12, n)) & (k > begins) & (np.hypot(p[:, 0], p[:, 2]) < np.where(y < 0.27 * height, 0.62, 1.0) * spread)
        P += list(p[ok])
    return np.array(P[:many])


def colonise(rng, nodes, parent, P, step, kill, reach, first, up=0.22, onward=0.55, stray=0.09):
    """Lets limbs grow from the trunk's nodes towards the points P until each is reached or out of reach. They may leave
    the trunk only above the height `first`."""
    from scipy.spatial import cKDTree
    parent = list(parent)
    alive = np.ones(len(P), bool)
    N = np.array(nodes)
    for turn in range(160):
        if not alive.any():
            break
        ok = np.where(N[:, 1] > first)[0]
        tree = cKDTree(N[ok])
        d, i = tree.query(P[alive], distance_upper_bound=reach)
        got = np.isfinite(d)
        if not got.any():
            break
        idx = ok[i[got]]
        dirs = unit(P[alive][got] - N[idx])
        s = np.zeros((len(N), 3))
        np.add.at(s, idx, dirs)
        grow = np.where(np.linalg.norm(s, axis=1) > 1e-3)[0]
        w = unit(s[grow])
        back = np.array([N[g] - N[parent[g]] if parent[g] >= 0 else UP for g in grow])
        w = unit(w + unit(back) * onward + UP * up + rng.normal(0, stray, w.shape))
        new = N[grow] + w * step
        far = cKDTree(N).query(new)[0] > step * 0.55
        if not far.any():
            break
        parent += list(grow[far])
        N = np.vstack([N, new[far]])
        d = cKDTree(N).query(P)[0]
        alive &= d > kill
    return N, np.array(parent)


def thicken(N, parent, E=2.35):
    """The children of each node, how much hangs on it, and how thick that makes it, in no unit yet."""
    n = len(N)
    kids = [[] for _ in range(n)]
    for i in range(1, n):
        kids[parent[i]].append(i)
    load = np.zeros(n)
    for i in range(n - 1, -1, -1):       # children always come after their parent
        load[i] = max(load[i], 0.0045 ** E) + 0
        if parent[i] >= 0:
            load[parent[i]] += load[i]
    return kids, load, load ** (1 / E)


def put_wood(t, N, r, kids, load, thinnest=0.014, bark=1.0, joints=0):
    """Lines from fork to tip, each following its thickest child. `joints`: the trunk has one at least every so many nodes."""
    starts = [(0, -1)]
    while starts:
        i, before = starts.pop()
        line = ([before] if before >= 0 else []) + [i]
        while kids[line[-1]]:
            c = sorted(kids[line[-1]], key=lambda q: -load[q])
            starts += [(q, line[-1]) for q in c[1:]]
            line.append(c[0])
        rr = r[line].copy()
        if before >= 0:
            rr[0] = min(rr[0], rr[min(1, len(rr) - 1)] * 1.25)
        base = rr[min(1, len(rr) - 1)]
        keep = straighten(N[line], 0.06 + 0.45 * base, 5 if before < 0 else 0)
        if joints and before < 0:
            keep = sorted(set(keep) | set(range(0, len(line), joints)))
        if len(line) < 2 or (before >= 0 and base < thinnest):      # the leaves hide the thinnest
            continue
        main = before < 0
        sides = 12 if main else 6 if base > 0.07 else 4 if base > 0.035 else 3
        rank = -1.0 if main else float(np.clip(1.0 - (base / 0.075) ** 0.6, 0.0, 0.97))
        t.tube(N[line][keep], rr[keep], sides, rank, bark)


def beech(name, height, seed, spread, foot, spray, attractors=5200, rough=0.42, gaps=-0.42, widest=0.42, lopsided=0.0, low=0.45, straight=0.80, top=0.62, forks=()):
    """Grown towards points in the room its crown takes up (space colonisation), which makes the limbs fork as real
    ones do; how thick each is follows from all that hangs on it."""
    t = Tree(name, height, seed)
    rng = t.rng
    P = crown_room(rng, height, foot, spread, attractors, rough, gaps, widest, lopsided, low, top)
    step = 0.32 * height / 24
    kill, reach = 1.7 * step, 14 * step
    nodes = [np.array([0, -0.03 * height, 0])]
    parent = [-1]
    way = UP.copy()
    lean = rng.normal(0, 0.012, 2)
    while nodes[-1][1] < height * straight:
        y = nodes[-1][1] / height
        w = unit(np.array([lean[0] + 0.05 * np.sin(y * 13 + 1) * y * 2, 1, lean[1] + 0.05 * np.sin(y * 10 + 2) * y * 2]) - np.array([nodes[-1][0], 0, nodes[-1][2]]) * 0.05)
        parent.append(len(nodes) - 1)
        nodes.append(nodes[-1] + w * step)
    trunk_n = len(nodes)
    for y, turn, lean_out, to in forks:       # a second stem low down: where, to which side, how far it leans and how high it goes, in heights
        at = int(np.argmin(np.abs(np.array([p[1] for p in nodes[:trunk_n]]) - y * height)))
        out = np.array([np.cos(np.radians(turn)), 0, np.sin(np.radians(turn))])
        p, k = nodes[at], 0
        while p[1] < to * height:
            w = unit(UP + out * np.tan(np.radians(lean_out)) * (1.35 - 0.9 * (p[1] / height - y) / (to - y)) + 0.05 * np.array([np.sin(k * 0.9), 0, np.cos(k * 0.7)]))
            p = p + w * step
            parent.append(at if k == 0 else len(nodes) - 1)
            nodes.append(p)
            k += 1
    N, parent = colonise(rng, nodes, parent, P, step, kill, reach, foot * 0.80)
    kids, load, r = thicken(N, parent)
    want = 0.0100 * height
    y = N[:trunk_n, 1]
    r *= want / r[np.argmin(np.abs(y - 0.05 * height))]
    r = np.maximum(r, 0.004)
    flare = 1 + 0.32 * np.exp(-np.maximum(y, -0.012 * height) / (0.018 * height))
    r[:trunk_n] *= flare
    put_wood(t, N, r, kids, load)
    t.middle = lambda y: np.array([0, y, 0])
    # Leaves: sprays at the thin ends, in flat layers that lean outwards and a little down.
    thin = np.where(r < 0.023)[0]
    thin = thin[thin >= trunk_n]
    axis = np.stack([np.interp(N[:, 1], N[:trunk_n, 1], N[:trunk_n, 0]), N[:, 1], np.interp(N[:, 1], N[:trunk_n, 1], N[:trunk_n, 2])], -1)
    for i in thin:
        back = unit(N[i] - N[parent[i]])
        out = unit((N[i] - axis[i]) * np.array([1, 0, 1]) + 1e-6)
        end = not kids[i]
        for j in range(3 if end else 2):
            flat = unit(back * np.array([1, 0.35, 1]) + out * 0.35)
            sd = unit(np.cross(flat, UP))
            turn = ((j - 1) * 0.85 if end else (j * 2 - 1) * rng.uniform(0.6, 1.2)) + rng.normal(0, 0.22)
            w = unit(flat * np.cos(turn) + sd * np.sin(turn) + UP * rng.uniform(-0.58, 0.42))
            lie = np.cross(w, UP) + UP * rng.normal(0, 0.95)
            size = spray * rng.uniform(0.80, 1.22)
            high = (N[i][1] - foot) / (height - foot)
            tint = rng.uniform(0.88, 1.10) * (0.92 + 0.12 * high) * np.array([1 + rng.normal(0, 0.05), 1, 0.96])
            deep = np.hypot(*(N[i] - axis[i])[[0, 2]]) / spread
            t.card(N[i], w, lie, size, 0, 4 + rng.integers(4), tint, 0.35 * (0.6 - deep) - (0.15 if end else 0))
    return t


def straighten(p, tolerance, first):
    """Which points of a line are needed for it to stay this close to all of them. The first so many always are."""
    keep = set(range(min(first, len(p)))) | {0, len(p) - 1}
    todo = [(max(first - 1, 0), len(p) - 1)]
    while todo:
        a, b = todo.pop()
        if b - a < 2:
            continue
        d = p[b] - p[a]
        t = np.clip((p[a + 1:b] - p[a]) @ d / max(d @ d, 1e-9), 0, 1)
        off = np.linalg.norm(p[a + 1:b] - p[a] - t[:, None] * d, axis=1)
        k = int(off.argmax())
        if off[k] > tolerance:
            keep.add(a + 1 + k)
            todo += [(a, a + 1 + k), (a + 1 + k, b)]
    return sorted(keep)


def all_trees():
    return [
        spruce("spruce_full", 24.0, 3, spread=4.05, foot=1.0, whorl=0.86, per_whorl=6, twig_gap=0.175, twig_long=0.76, hang=0.62, lift_top=42, lift_low=-16, lean=(0.10, 0.06)),
        spruce("spruce_old", 30.0, 5, spread=3.75, foot=10.2, whorl=0.88, per_whorl=5, twig_gap=0.155, twig_long=0.84, hang=1.05, lift_top=34, lift_low=-20, dead_from=4.0,
               old=True, ragged=0.38, lean=(-0.22, 0.12), shape=0.70),
        spruce("spruce_young", 9.0, 8, spread=1.56, foot=0.30, whorl=0.46, per_whorl=5, twig_gap=0.105, twig_long=0.42, hang=0.30, lift_top=52, lift_low=2, young=True, lean=(0.03, -0.02), shape=0.86),
        beech("beech", 24.0, 17, spread=5.35, foot=4.6, spray=0.80, attractors=4200, forks=[(0.13, 35, 13, 0.62), (0.21, 205, 17, 0.55)]),
        beech("beech_tall", 27.0, 29, spread=5.2, foot=11.2, spray=0.82, attractors=3300, widest=0.50, low=0.35),
        beech("beech_young", 9.0, 41, spread=1.88, foot=0.8, spray=0.50, attractors=620, rough=0.75, gaps=-0.05, widest=0.34, lopsided=0.10, low=0.55, top=1.05),
        larch("larch", 23.0, 51, spread=4.05, foot=5.9, gap=0.50, many=3, twig_long=0.95, hang=0.66, lean=(0.10, -0.06), shape=0.95),
        larch("larch_old", 29.0, 55, spread=4.4, foot=9.2, gap=0.62, many=3, twig_long=1.15, hang=0.80, lean=(-0.16, 0.12), shape=0.86),
        larch("larch_young", 9.0, 58, spread=1.55, foot=2.0, gap=0.26, many=3, twig_long=0.46, hang=0.42, young=True, lean=(0.03, 0.02), shape=0.80),
        beech("beech_young_b", 9.0, 47, spread=1.92, foot=1.0, spray=0.50, attractors=600, rough=0.85, gaps=0.0, widest=0.60, lopsided=0.26, low=0.40, straight=0.60, forks=[(0.10, 250, 15, 0.60)]),
        beech("beech_young_c", 9.0, 44, spread=1.90, foot=0.6, spray=0.50, attractors=560, rough=0.70, gaps=-0.05, widest=0.22, lopsided=-0.12, low=0.75, straight=0.78, top=1.3),
    ]


if __name__ == "__main__":
    for t in all_trees():
        c = t.cards
        tip = np.array([q[0] + q[1] * q[3] for q in c])
        print(t.name, "cards", len(c), "tubes", len(t.tubes), "tube triangles", sum((len(q["points"]) - 1) * q["sides"] * 2 for q in t.tubes),
              "leaf area", round(sum(q[3] ** 2 * 0.35 for q in c)), "widest", round(np.hypot(tip[:, 0], tip[:, 2]).max() / t.height, 3))
