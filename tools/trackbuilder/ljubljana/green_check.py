"""Measures in green_trees.bin itself that every bough keeps clear of the driven road, other roads, houses and rails, and that no trunk hangs in the air.

    python -X utf8 tools/trackbuilder/ljubljana/green_check.py"""
from green_ground import *
from green_trees import Clear, ON_RAILS, SETS
from scipy.spatial import cKDTree


def read():
    b = open(os.path.join(GAME, "green_trees.bin"), "rb").read()
    nx, nz = struct.unpack("<II", b[8:16])
    n = nx * nz
    first = np.frombuffer(b, "<u4", n + 1, 16)
    base = np.frombuffer(b, "<f4", n, 20 + n * 4)
    r = np.frombuffer(b, np.dtype([("x", "<u2"), ("z", "<u2"), ("y", "<u2"), ("tall", "u1"), ("wide", "u1"), ("row", "u1"), ("own", "u1"), ("dark", "u1"), ("free", "u1")]), first[-1], 20 + n * 8)
    piece = np.repeat(np.arange(n), np.diff(first))
    return piece % nx * 256 + r["x"] / 256, piece // nx * 256 + r["z"] / 256, base[piece] + r["y"] / 100, r["tall"] * .2, r["wide"] * .1, r["row"]


def main():
    D = Drawn()
    G = Grid(D, .5)
    C = Clear(D, G)
    e, s, y, tall, wide, row = read()
    X, Y = D.x0 + e, D.y1 - s
    models = json.load(open(SETS))["trees"]
    P = np.array([t["widest"] for t in models])
    peak = P.max(1)
    scale = wide / (2 * peak[row])
    print(len(X), "trees; tallest", tall.max(), "widest", wide.max())
    # Straight distances to the road's edge, not those of a picture.
    R = C.R
    ok = ~C.under
    d, i = cKDTree(R.p[ok]).query(np.column_stack([X, Y]), k=1, workers=4)
    gap = d - R.w[ok][i] / 2
    low = 99.0
    said = {}
    for k in range(50):
        r = P[row, k] * scale
        over = (gap < r) & (P[row, k] > .14 * peak[row])
        h = y + k / 50 * tall - R.z[ok][i]
        m = over & (h > -1)
        if m.any():
            low = min(low, h[m].min())
            for j in np.nonzero(m & (h < 4.4))[0]:
                said.setdefault(int(j), "%s at metre %d: a bough %.2f m up, %.2f m over the road's edge" % (models[row[j]]["name"], np.nonzero(ok)[0][i[j]], h[j], r[j] - gap[j]))
    print("lowest bough over the driven road: %.2f m; nearest trunk to its edge: %.2f m; within 5 m of it: %d" % (low, gap.min(), (gap < 5).sum()))
    for line in list(said.values())[:20]:
        print("   ", line)
    for name, a, top in (("other roads", C.lanes, 4.0), ("houses", C.house, 5.0), ("rails", C.rail, 8.0)):
        g = C.at(a, X, Y)
        bad = np.zeros(len(X))
        for k in range(50):
            m = (k + 1) / 50 * tall < top
            bad = np.where(m & (P[row, k] > .14 * peak[row]), np.maximum(bad, P[row, k] * scale - g), bad)
        print(name + ": boughs reach in by at most %.2f m, trees that do so by more than 0.3 m: %d; nearest trunk %.2f m" % (bad.max(), (bad > .3).sum(), g.min()))
    foot = np.stack([D.height(X + np.cos(a) * .0165 * scale, Y + np.sin(a) * .0165 * scale) for a in np.arange(8) * np.pi / 4])
    print("the trunk's end above the ground anywhere round it, most: %.2f m" % (y - .03 * tall - foot.min(0)).max())

    # What stands in the streets: no trunk in it, no bough before a lamp, a board or a sign.
    kind, at, room = C.things
    m = ~np.isin(kind, ON_RAILS + ("lamp head",))
    d, i = cKDTree(at[m]).query(np.column_stack([X, Y]), k=8)
    print("trunks in things in the streets:", int((d < room[m][i] + .005 * tall[:, None]).any(1).sum()))
    at, low, high, room = C.shown
    hidden = np.zeros(len(at), bool)
    for j, near in enumerate(cKDTree(np.column_stack([X, Y])).query_ball_point(at, 10)):
        for i in near:
            h = y[i] + (np.arange(50) + .5) / 50 * tall[i]
            k = (h > low[j] + .1) & (h < high[j] - .1) & (P[row[i]] > .14 * peak[row[i]])
            hidden[j] |= k.any() and np.hypot(X[i] - at[j, 0], Y[i] - at[j, 1]) < (P[row[i], k] * scale[i]).max() + room[j] - .15
    print("lamps, boards and signs of", len(at), "with a bough before them:", int(hidden.sum()))

if __name__ == "__main__":
    main()
