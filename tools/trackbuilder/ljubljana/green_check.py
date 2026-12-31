"""Measures in green_trees.bin itself that every bough keeps clear of the driven road, other roads, houses and rails, and that no trunk hangs in the air.

    python -X utf8 tools/trackbuilder/ljubljana/green_check.py [--wires]

--wires: only whether any crown meets a wire of the railway or of a power line, in all three dimensions along the whole route.
Exit code 1 if one does."""
from green_ground import *
from green_trees import NOISE_CLEAR, VEHICLES, Clear, Wires, ON_RAILS, SETS, from_noise_wall, trunk
from scipy.spatial import cKDTree
import sys


def read():
    b = open(os.path.join(GAME, "green_trees.bin"), "rb").read()
    nx, nz = struct.unpack("<II", b[8:16])
    n = nx * nz
    first = np.frombuffer(b, "<u4", n + 1, 16)
    base = np.frombuffer(b, "<f4", n, 20 + n * 4)
    r = np.frombuffer(b, np.dtype([("x", "<u2"), ("z", "<u2"), ("y", "<u2"), ("tall", "u1"), ("wide", "u1"), ("row", "u1"), ("own", "u1"), ("dark", "u1"), ("free", "u1")]), first[-1], 20 + n * 8)
    piece = np.repeat(np.arange(n), np.diff(first))
    return piece % nx * 256 + r["x"] / 256, piece // nx * 256 + r["z"] / 256, base[piece] + r["y"] / 100, r["tall"] * .2, r["wide"] * .1, r["row"]


def read_low(D):
    """Hedges, bushes and ferns of green_low.bin: metres east and south, height, width, kind."""
    b = open(os.path.join(GAME, "green_low.bin"), "rb").read()
    n, nx = struct.unpack("<I", b[8:12])[0], (D.m["cols"] - 1) // 32
    first = np.frombuffer(b, "<u4", n + 1, 12)
    r = np.frombuffer(b, np.dtype([("x", "<u2"), ("z", "<u2"), ("tall", "u1"), ("wide", "u1"), ("kind", "u1"), ("own", "u1")]), first[-1], 16 + n * 4)
    cell = np.repeat(np.arange(n), np.diff(first))
    return cell % nx * 64 + r["x"] / 1024, cell // nx * 64 + r["z"] / 1024, r["tall"] * .02, r["wide"] * .02, r["kind"]


def beside_walls(D, C, X, Y, y, tall, row, wide, P):
    """How many trunks, boughs and bushes stand in walls, noise walls, fences, houses and parked vehicles."""
    from green_low import HEDGE, HEDGE_END, TWIGS
    peak, thick = P.max(1), trunk(wide, row, P)
    e, s, low_tall, low_wide, kind = (q[read_low(D)[4] != HEDGE_END] for q in read_low(D))
    U, V, small = D.x0 + e, D.y1 - s, kind != HEDGE
    reach = np.where(small, low_wide * .56 / TWIGS, low_wide / 2)
    things, at, room = C.things
    m = np.isin(things, VEHICLES)
    cars, cars_room = cKDTree(at[m]), np.minimum(room[m], 2.4)
    for name, which, more in (("noise walls", C.noise, NOISE_CLEAR), ("other walls", C.walls, 0), ("fences", C.fences, 0)):
        d, high, _ = from_noise_wall(which, X, Y)
        bough = np.zeros(len(X), bool)
        for k in range(50):
            bough |= ((k + .5) / 50 * tall < high) & (P[row, k] > .14 * peak[row]) & (P[row, k] * wide / (2 * peak[row]) > np.maximum(d - more, 0) + .02)
        f = from_noise_wall(which, U, V)[0]
        print("%s: trunks nearer than %.1f m: %d, trees with boughs so near: %d, bushes: %d, metres of hedge: %d" % (name, more, (d < more + thick).sum(), bough.sum(), (small & (f - more < reach * (.66 if which is C.fences else 1))).sum(), (~small & (f - more < reach)).sum()))
    d, f = C.at(C.house, X, Y), C.at(C.house, U, V)
    print("houses: trunks %d, bushes %d, metres of hedge %d" % ((d < thick).sum(), (small & (f < reach)).sum(), (~small & (f < reach)).sum()))
    near = lambda x, y, r: int(((lambda q: q[0] < cars_room[np.minimum(q[1], len(cars_room) - 1)] + r[:, None])(cars.query(np.column_stack([x, y]), k=4))).any(1).sum())
    print("parked vehicles: trunks %d, bushes %d" % (near(X, Y, thick), near(U[small], V[small], low_wide[small] * .5)))


def wires(D):
    """Trees whose crown is nearer to a wire than half of what green_trees.py keeps free."""
    e, s, y, tall, wide, row = read()
    X, Y = D.x0 + e, D.y1 - s
    models = json.load(open(SETS))["trees"]
    P = np.array([t["widest"] for t in models])
    W = Wires()
    room = W.ROOM.copy()
    said = {}
    for name, W.ROOM in (("touching a wire", room * .02), ("nearer than half the room", room * .5)):
        gap = W.gaps(X, Y, y, tall, wide, row, P)[0]
        said[name] = np.nonzero(gap < 0)[0]
        print(f"wires: trees {name}: {len(said[name])}, of {len(X)} trees at {len(W.p)} points of wires")
    drive = json.load(open(os.path.join(GAME, "centerline.json")))
    d, i = cKDTree(np.column_stack([drive["x"], -np.array(drive["z"])])).query(np.column_stack([X, Y]))
    for k in said["nearer than half the room"][:20]:
        print("    %s, %.1f m tall and %.1f m wide, at metre %d, %.0f m from the drive" % (models[row[k]]["name"], tall[k], wide[k], i[k], d[k]))
    return len(said["nearer than half the room"])


def main():
    D = Drawn()
    if "--wires" in sys.argv:
        raise SystemExit(1 if wires(D) or not len(Wires().p) else 0)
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

    beside_walls(D, C, X, Y, y, tall, row, wide, P)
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
    wires(D)
    print("lamps, boards and signs of", len(at), "with a bough before them:", int(hidden.sum()))

if __name__ == "__main__":
    main()
