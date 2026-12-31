"""Hedges, bushes and grass beside the drive, and the track's "green" block.

    python -X utf8 tools/trackbuilder/ljubljana/green_low.py        (after green_trees.py)

Writes green_low.bin (hedges metre by metre and bushes, where the map or the scan has them) and green_grass.bin (what
grows on every quarter of a metre near the road, and the ground's own colour there, by the sums of street.gdshaderinc)."""
from green_ground import *
import functools
from green_seen import Seen
from green_trees import NOISE_CLEAR, VEHICLES, Clear, ON_RAILS, from_noise_wall, map_things, number, rnd, say
from scipy.spatial import cKDTree

CELL = 64
LOW_WITHIN, GRASS_WITHIN = 290.0, 78.0
TWIGS = .66                    # the half of a bush's width that counts, over how far its outermost twigs reach
BUSH, BUSH_2, HEDGE, FERN, HEDGE_END = range(5)
LAWN, ROUGH, FIELD, WOOD, STRIP = 1, 2, 3, 4, 5
TEXTURES = os.path.join(GAME, "..", "..", "textures")


# ---------------------------------------------------------------- the noise of ground.gdshaderinc
def hashed(x, y):
    q = (x.astype(np.int64).astype(np.uint32) * np.uint32(1597334673)) ^ (y.astype(np.int64).astype(np.uint32) * np.uint32(3812015801))
    n = q * np.uint32(1597334673)
    n = (n ^ (n >> np.uint32(15))) * np.uint32(2246822519)
    return (n >> np.uint32(8)) / 16777216.0


def noise(x, y):
    i, j = np.floor(x), np.floor(y)
    f, g = x - i, y - j
    f, g = f * f * (3 - 2 * f), g * g * (3 - 2 * g)
    return (hashed(i, j) * (1 - f) + hashed(i + 1, j) * f) * (1 - g) + (hashed(i, j + 1) * (1 - f) + hashed(i + 1, j + 1) * f) * g


def fbm(x, y):
    return noise(x, y) * .5 + noise(x * 2.03, y * 2.03) * .25 + noise(x * 4.01, y * 4.01) * .125 + noise(x * 8.07, y * 8.07) * .125


def fbm2(x, y):
    return noise(x, y) * .62 + noise(x * 2.03, y * 2.03) * .38


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


@functools.lru_cache
def mean_of(name):
    a = cv2.imread(os.path.join(TEXTURES, name + ".jpg"))[..., ::-1].astype(np.float32) / 255
    return np.where(a <= .04045, a / 12.92, ((a + .055) / 1.055) ** 2.4).mean((0, 1))


def colours(x, z, kind, tint, rect, grown=None):
    """Of the ground at places (x east, z south), by surface() and toned()."""
    lawn, rough = mean_of("leafy_grass_diff"), mean_of("sparse_grass_diff")
    big, mid = fbm2(x * .017, z * .017), fbm(x * .16, z * .16)
    dry = step(.35, .75, big * .7 + mid * .4)[..., None]
    def g(a):
        return a * .25 + a * (.55 + a * 2.2) * .75
    mix = lambda a, b, t: np.array(a) * (1 - t) + np.array(b) * t
    of_lawn = g(lawn) * mix((.26, .55, .36), (.38, .58, .38), dry * .7)
    r = g(rough * .45 + lawn * .55)
    of_rough = r * mix((.26, .52, .34), (.38, .55, .36), dry)
    of_wood = r * np.array((.19, .27, .17)) * np.ones_like(dry)
    of_field = mix((.135, .105, .072), r * np.array((.8, 1.0, .5)), .35 + .4 * dry)
    if grown is not None:                                  # how much of each there is comes softly from a map
        h, w = grown.shape[:2]
        at = cv2.remap(grown, ((x - rect[0]) / 4 - .5).astype(np.float32), ((z - rect[1]) / 4 - .5).astype(np.float32), cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE) / 255.0
        fray = (mid - .5) * .7 + (big - .5) * .3
        wild, woods = step(.2, .8, at[..., 0] + fray)[..., None], step(.2, .9, at[..., 1] + fray)[..., None]
        r = g(lawn * np.ones_like(wild) + (rough - lawn) * np.maximum(wild, woods) * .45)
        of_lawn = r * mix((.26, .55, .36), (.38, .58, .38), dry * .7)
        of_lawn = of_lawn + (r * mix((.26, .52, .34), (.38, .55, .36), dry) - of_lawn) * wild
        of_lawn = of_lawn + (r * np.array((.24, .36, .22)) - of_lawn) * woods
        of_rough = of_wood = of_lawn
        of_field = mix((.135, .105, .072), g(lawn) * np.array((.8, 1.0, .5)), .35 + .4 * dry)
    out = np.choose(np.clip(kind, 1, 4)[..., None] - 1, [of_lawn, of_rough, of_field, of_wood])
    r, c = np.clip(((z - rect[1]) / 4).astype(int), 0, tint.shape[0] - 1), np.clip(((x - rect[0]) / 4).astype(int), 0, tint.shape[1] - 1)
    return out * (1 + .8 * (tint[r, c] / 127.5 - 1))


def main():
    D = Drawn()
    G = Grid(D, .5)
    M = map_things()
    C = Clear(D, G)
    R = C.R
    near = cKDTree(R.p[~C.under][::4])
    L, there = scan(G, "low")
    T, _ = scan(G, "tall")
    kinds = cv2.imread(os.path.join(GAME, D.info["streets"]["kinds"]), cv2.IMREAD_UNCHANGED)
    kind_at = lambda x, y: kinds[np.clip(((D.y1 + 1 - y) / 2).astype(int), 0, kinds.shape[0] - 1), np.clip(((x - D.x0 + 1) / 2).astype(int), 0, kinds.shape[1] - 1)]
    grown = [KINDS[k] for k in ("lawn", "rough", "field", "forest")]
    trees = np.load(os.path.join(OUT, "green_trees.npz"))
    say("ready")
    # ---- hedges
    ids = []
    high = cv2.dilate(np.where(T > 16, 0, np.maximum(L, T)), np.ones((5, 5), np.uint8))
    items = []                                             # x, y, tall, wide, kind, own
    taken = np.zeros((G.h, G.w), np.uint8)
    hand = json.load(open(os.path.join(HERE, "green.json"), encoding="utf-8")).get("hedges", [])
    clipped = [(np.array([R.p[int(m)] + R.t[int(m)] * (m % 1) + R.right[int(m)] * off for m, off in way]), {"height": str(high)}) for high, *way in hand]
    for a, b, near_, far in json.load(open(os.path.join(HERE, "green.json"), encoding="utf-8")).get("no_bushes", []):     # mown lawn
        m = np.arange(int(a), int(b) + 1, 2)
        q = np.vstack([R.p[m] + R.right[m] * near_, (R.p[m] + R.right[m] * far)[::-1]])
        cv2.fillPoly(taken, [np.round((q - (G.x0, G.y1)) * (32, -32)).astype(np.int32)], 1, cv2.LINE_8, 4)
    for line, _ in clipped:                                # no bushes where somebody clips a hedge
        cv2.polylines(taken, [np.round((line - (G.x0, G.y1)) * (32, -32)).astype(np.int32)], False, 1, 8, cv2.LINE_8, 4)
    for line, t in M["hedges"] + clipped:
        if len(line) < 2 or near.query(line)[0].min() > LOW_WITHIN + 60:
            continue
        l = shapely.LineString(line)
        if t.get("area") == "yes" or l.is_ring and l.length < 60 and shapely.Polygon(line).area < 60:
            continue
        n = max(int(round(l.length)), 1)
        at = shapely.line_interpolate_point(l, (np.arange(n) + .5) * l.length / n)
        a, b = shapely.get_coordinates(shapely.line_interpolate_point(l, np.arange(n) * l.length / n)), shapely.get_coordinates(shapely.line_interpolate_point(l, (np.arange(n) + 1) * l.length / n))
        p, way = shapely.get_coordinates(at), b - a
        r, c = G.cell(p[:, 0], p[:, 1])
        h = high[r, c] / 5.0
        seen = h[(h > .7) & (h < 3.4)]
        usual = number(t.get("height")) or (float(np.median(seen)) if len(seen) > .3 * n else 1.3)
        usual = float(np.clip(usual, .8, 2.6))
        wide = min(.55 + .25 * usual, 1.25)
        cv2.polylines(taken, [np.round((line - (G.x0, G.y1)) * (32, -32)).astype(np.int32)], False, 1, 4, cv2.LINE_8, 4)
        items.append(np.column_stack([p, np.full(n, usual) * (.95 + .1 * rnd(p[:, 0], p[:, 1], 4)), np.full(n, wide), np.full(n, HEDGE), (np.degrees(np.arctan2(-way[:, 1], way[:, 0])) % 180) / 180 * 256 % 256]))
    say(sum(len(q) for q in items), "metres of hedge")
    # ---- bushes: scrub of the map, and everything low the scan saw on ground where things grow
    step_m = 1.7
    w, h = int(G.w * G.res / step_m), int(G.h * G.res / step_m)
    zone = np.zeros((h, w), np.uint8)
    cv2.polylines(zone, [np.round((R.p[~C.under] - (G.x0, G.y1)) * (1 / step_m, -1 / step_m)).astype(np.int32)], False, 1, int(2 * LOW_WITHIN / step_m))
    r, c = np.nonzero(zone)
    x0, y0 = G.x0 + (c + .5) * step_m, G.y1 - (r + .5) * step_m
    x, y = x0 + (rnd(x0, y0, 41) - .5) * 1.5, y0 + (rnd(x0, y0, 42) - .5) * 1.5
    scrub = G.draw([g for g, _ in M["scrub"]])
    woods = G.draw([g for g, _ in M["woods"]])
    filled = cv2.blur((L > 3).astype(np.float32), (5, 5))
    gr, gc = G.cell(x, y)
    ok = np.isin(kind_at(x, y), grown) & (taken[gr, gc] == 0) & (C.house[gr, gc] > 1.4 * 20)
    x, y, gr, gc = x[ok], y[ok], gr[ok], gc[ok]
    a = high[gr, gc] / 5.0
    u, v = rnd(x, y, 43), rnd(x, y, 44)
    of_map, wood = scrub[gr, gc] > 0, woods[gr, gc] > 0
    saw = (filled[gr, gc] > .34) & (a > .7) & (a < 4.2)
    lone = saw & ~of_map & ~wood
    use = (saw & ~wood) | (of_map & (u < .62)) | (wood & (u < .10 + .25 * saw))
    tall = np.where(saw, a * (.85 + .25 * v), np.where(wood, .7 + 1.3 * v * v, 1.0 + 1.6 * v))
    tall = np.clip(tall, .6, 3.6)
    wide = np.clip(np.where(lone, np.maximum(tall * .95, 1.5), tall * (1.0 + .35 * u)), 1.0, 4.2)
    ferns = wood & (u > .55) & (u < .55 + .16)
    away = near.query(np.column_stack([x, y]))[0]
    use &= ~wood | (away < 70)                             # deeper in a wood nobody sees them
    # Inside a large thicket one sees only the edge and the tops: there fewer and wider ones do.
    full = np.zeros((h, w), np.float32)
    full[np.clip(((G.y1 - y) / step_m).astype(int), 0, h - 1), np.clip(((x - G.x0) / step_m).astype(int), 0, w - 1)] = use
    inner = (cv2.blur(full, (5, 5))[np.clip(((G.y1 - y) / step_m).astype(int), 0, h - 1), np.clip(((x - G.x0) / step_m).astype(int), 0, w - 1)] > .52) & (away > 22)
    use &= ~inner | (rnd(x, y, 45) < .5)
    wide = np.where(inner, np.minimum(wide * 1.3, 4.6), wide)
    m = use & (away < LOW_WITHIN)
    items.append(np.column_stack([x, y, tall, wide, np.where(v < .55, BUSH, BUSH_2), u * 255])[m])
    m = ferns & (near.query(np.column_stack([x, y]))[0] < 90)
    items.append(np.column_stack([x, y, .5 + .4 * v, .9 + .5 * v, np.full(len(x), FERN), u * 255 * 7 % 256])[m])
    p = np.array([q[0] for q in M["shrubs"]])
    items.append(np.column_stack([p, 1.1 + .7 * rnd(p[:, 0], p[:, 1], 3), 1.3 + .6 * rnd(p[:, 0], p[:, 1], 5), np.zeros(len(p)), rnd(p[:, 0], p[:, 1], 6) * 255]))
    q = np.concatenate(items)
    # A hedge along a fence or a wall grows beside it, not through it.
    fences = [g for g, _ in M["fences"] if len(g) > 1]
    lines = shapely.linestrings(np.concatenate(fences), indices=np.repeat(np.arange(len(fences)), [len(g) for g in fences]))
    h = np.nonzero(q[:, 4] == HEDGE)[0]
    pts = shapely.points(q[h, :2])
    k = shapely.STRtree(lines).query_nearest(pts, all_matches=False)[1]
    foot = shapely.get_coordinates(shapely.line_interpolate_point(lines[k], shapely.line_locate_point(lines[k], pts)))
    v, turn = q[h, :2] - foot, q[h, 5] / 256 * np.pi
    across = np.column_stack([np.sin(turn), np.cos(turn)])
    side = (v * across).sum(1)
    d, need = np.hypot(*v.T), q[h, 3] / 2 + .12
    m = d < need
    q[h[m], :2] += across[m] * (np.where(side[m] < 0, -1, 1) * need[m] - side[m])[:, None]
    say(int(m.sum()), "metres of hedge set beside a fence or wall")
    # Out of the way: nothing grows over a kerb.
    half = np.where(q[:, 4] == HEDGE, q[:, 3] / 2, q[:, 3] * .56)
    road, lane, house, rail = (C.at(k, q[:, 0], q[:, 1]) for k in (C.road, C.lanes, C.house, C.rail))
    room = np.minimum.reduce([road - .7, lane - .15, house - .1, rail - 2.2])
    small = q[:, 4] != HEDGE
    # Nor over a pavement, and no bush through a wall. A hedge at a pavement's edge is cut back to it.
    # Its outermost twigs reach further than the half of its width that stands above: a wall would cut them off.
    wall, fence = (from_noise_wall(which, q[:, 0], q[:, 1], 6.0)[0] for which in (C.walls, C.fences))
    wall, front = (wall - .2) * TWIGS, (house - .1) * TWIGS
    fence = fence - .1
    side = C.at(C.paved, q[:, 0], q[:, 1]) - .2
    say("bushes over a pavement", int((small & (side < half)).sum()), "through a wall", int((small & (wall < half)).sum()), "a fence", int((small & (fence < half)).sum()), "a house", int((small & (front < half)).sum()))
    noise = from_noise_wall(C.noise, q[:, 0], q[:, 1])[0]
    say("low plants nearer than", NOISE_CLEAR, "m to a noise wall", int(((noise - NOISE_CLEAR) * TWIGS < half).sum()))
    room = np.minimum(np.where(small, np.minimum.reduce([room, side, wall, fence, front]), room), (noise - NOISE_CLEAR) * TWIGS)
    m = ~small & (side < half)
    q[m, 3] = np.maximum(2 * side[m], .55)
    half[m] = q[m, 3] / 2
    room = np.where(m & (side < .05), -1, room)
    less = np.where(small, np.clip(room / np.maximum(half, .01), 0, 1), 1)
    q[:, 2] *= np.maximum(less, .5) ** .5
    q[:, 3] *= less
    # Low beside the driven road, so that one looks over it into a bend.
    q[:, 2] = np.where(small, np.minimum(q[:, 2], .7 + .16 * np.maximum(road, 0)), q[:, 2])
    r, c = G.cell(q[:, 0], q[:, 1])
    ok = (room > np.where(small, .35, half)) & (q[:, 3] > .55) & (C.deck[r, c] == 0) & (C.water[r, c] == 0) & (near.query(q[:, :2])[0] < LOW_WITHIN)
    kind, at, thing_room = C.things
    m = ~np.isin(kind, ON_RAILS + ("lamp head",))
    whole = np.where(np.isin(kind, VEHICLES), 1.0, .8)
    for near_it, own in zip(cKDTree(q[:, :2]).query_ball_point(at[m], thing_room[m] + 2.4), np.column_stack([at, thing_room, whole])[m]):
        near_it = np.asarray(near_it, int)
        ok[near_it[np.hypot(*(q[near_it, :2] - own[:2]).T) < own[2] + half[near_it] * less[near_it] * own[3]]] = False
    mouths = np.array([[m["place"][0], -m["place"][2]] for t in D.info["tunnels"] for m in t["mouths"]])
    ok &= (cKDTree(mouths).query(q[:, :2])[0] > 9) & ~C.front(q[:, 0], q[:, 1])
    q = q[ok]
    # What nobody on the drive can see is left out.
    S = Seen(D, C)
    leafy = q[:, 4] != FERN
    S.add_leaves(*q[leafy, :4].T)
    there = np.zeros(len(q), bool)
    there[leafy] = S.plants(*q[leafy, :4].T, LOW_WITHIN)
    there[~leafy] = S.plants(*q[~leafy, :4].T, GRASS_WITHIN)
    say("of", np.bincount(q[:, 4].astype(int)), "low plants nobody sees", np.bincount(q[~there, 4].astype(int)))
    q = q[there]
    q = np.concatenate([q, hedge_ends(q[q[:, 4] == HEDGE])])
    write_low(os.path.join(GAME, "green_low.bin"), D, q)
    say(len(q), "low plants:", np.bincount(q[:, 4].astype(int)), f"{os.path.getsize(os.path.join(GAME, 'green_low.bin')) / 1e6:.2f} MB")
    grass(D, C, near, kind_at, scrub, S)
    f = os.path.join(GAME, "track.json")
    info = json.load(open(f, encoding="utf-8"))
    info["green"] = {"set": "city", "trees": "green_trees.bin", "low": "green_low.bin", "grass": "green_grass.bin"}
    json.dump(info, open(f, "w", encoding="utf-8", newline="\n"), ensure_ascii=False, indent=1)


def hedge_ends(h):
    """Twigs for the bare end of every hedge: one more plant for each metre that has no next one, `own` 256 for a whole turn."""
    near = cKDTree(h[:, :2])
    out = []
    for back in (0, 1):
        turn = h[:, 5] / 256 * np.pi + back * np.pi
        nxt = near.query_ball_point(h[:, :2] + np.column_stack([np.cos(turn), -np.sin(turn)]), .62)
        m = np.array([all(j == i for j in q) for i, q in enumerate(nxt)], bool)
        e = h[m].copy()
        e[:, 4], e[:, 5] = HEDGE_END, turn[m] / (2 * np.pi) * 256 % 256
        out.append(e)
    return np.concatenate(out)


def write_low(f, D, q):
    """"GREL", version 1, how many cells of 64 m there are; for each, from west to east and north to south, the number of its first plant, and
    one more; then 8 bytes a plant: metres east and south in the cell * 1024, height and width / 0.02 m, which plant, and a number
    of its own: for a hedge which way it runs, 256 for half a turn, and for the end of one which way it looks, 256 for a whole turn."""
    nx, nz = (D.m["cols"] - 1) // 32, (D.m["rows"] - 1) // 32
    e, s = q[:, 0] - D.x0, D.y1 - q[:, 1]
    cx, cz = (e / CELL).astype(int), (s / CELL).astype(int)
    cell = cz * nx + cx
    order = np.argsort(cell, kind="stable")
    first = np.concatenate([[0], np.cumsum(np.bincount(cell, minlength=nx * nz))]).astype("<u4")
    rec = np.zeros(len(q), np.dtype([("x", "<u2"), ("z", "<u2"), ("tall", "u1"), ("wide", "u1"), ("kind", "u1"), ("own", "u1")]))
    rec["x"], rec["z"] = np.clip((e - cx * CELL) * 1024, 0, 65535), np.clip((s - cz * CELL) * 1024, 0, 65535)
    rec["tall"], rec["wide"] = np.clip(q[:, 2] / .02, 1, 255), np.clip(q[:, 3] / .02, 1, 255)
    rec["kind"], rec["own"] = q[:, 4], q[:, 5]
    with open(f, "wb") as o:
        o.write(b"GREL" + struct.pack("<II", 1, nx * nz) + first.tobytes() + rec[order].tobytes())


def grass(D, C, near, kind_at, scrub, S):
    """"GREG", version 1, how many cells; for each its column, its row, where it begins in the file and how long it is; each packed: 256 x 256 bytes of what
    grows, then 33 x 33 colours, three bytes each: 400 times the root of the linear value."""
    tint = cv2.imread(os.path.join(GAME, D.info["streets"]["tint"]))[..., ::-1].astype(np.float32)
    rect = (D.m["x"] - D.res * .5, D.m["z"] - D.res * .5)
    soft_map = D.info["streets"].get("grown")
    soft_map = cv2.imread(os.path.join(GAME, soft_map))[..., ::-1].astype(np.float32) if soft_map else None
    nx, nz = (D.m["cols"] - 1) // 32, (D.m["rows"] - 1) // 32
    cx, cz = np.meshgrid(np.arange(nx), np.arange(nz))
    mid = np.column_stack([D.x0 + (cx.ravel() + .5) * CELL, D.y1 - (cz.ravel() + .5) * CELL])
    cells = np.nonzero(near.query(mid)[0] < GRASS_WITHIN + 46)[0]
    where = {(int(a), int(b)): k for k, (a, b) in enumerate(D.head[:, :2])}
    at_v, at_t = np.concatenate([[0], np.cumsum(D.head[:, 2])]), np.concatenate([[0], np.cumsum(D.head[:, 3])])
    of = np.zeros(32, np.uint8)
    for a, b in ((KINDS["lawn"], LAWN), (KINDS["rough"], ROUGH), (KINDS["field"], FIELD), (KINDS["forest"], WOOD)):
        of[a] = b
    made, hidden = [], 0
    from measure_median import shapes
    R, along = C.R, np.arange(C.R.n)
    strips = shapely.STRtree([q[3] for q in shapes(lambda m, off: np.column_stack([np.interp(m, along, R.p[:, k]) - np.interp(m, along, R.right[:, k]) * off for k in (0, 1)])) if q[0] == "grass"])
    for i in cells:
        x, z = int(i % nx), int(i // nx)
        gx, gz = np.meshgrid((np.arange(256) + .5) / 4, (np.arange(256) + .5) / 4)
        px, py = D.x0 + x * CELL + gx, D.y1 - z * CELL - gz
        a = of[kind_at(px, py)]                              # further away the map of 2 m
        k = where.get((x, z))
        if k is not None:
            v, kind = D.v[at_v[k]:at_v[k + 1]], D.k[at_v[k]:at_v[k + 1]]
            t = D.t[at_t[k]:at_t[k + 1]]
            of_t = np.round(kind[t[:, 0]]).astype(int)
            up = v[t]
            flat = np.abs(np.cross(up[:, 1] - up[:, 0], up[:, 2] - up[:, 0])[:, 1]) > 1e-5
            xy = np.round((up[:, :, [0, 2]] * 4 - .5) * 16).astype(np.int32)
            b = np.full((256, 256), 255, np.uint8)
            soft = of[np.clip(of_t, 0, 31)]
            for want in (True, False):                      # what is paved lies over it
                for q, s in zip(xy[flat & ((soft > 0) == want)], soft[flat & ((soft > 0) == want)]):
                    cv2.fillConvexPoly(b, q, int(s), cv2.LINE_8, 4)
            a = np.where(b != 255, b, a).astype(np.uint8)
        gr, gc = C.G.cell(px, py)
        a[(C.house[gr, gc] < .35 * 20) | (C.road[gr, gc] < .1 * 20) | (C.lanes_mask[gr, gc] > 0) | (C.rail[gr, gc] < 1.9 * 20) | (C.water[gr, gc] > 0)] = 0
        a[C.front(px, py)] = 0
        for q in strips.query(shapely.box(D.x0 + x * CELL, D.y1 - (z + 1) * CELL, D.x0 + (x + 1) * CELL, D.y1 - z * CELL)):     # the raised strip, partly over the edge of the drive
            c_ = np.array(strips.geometries[q].exterior.coords)
            b = np.zeros((256, 256), np.uint8)
            cv2.fillPoly(b, [np.round((np.column_stack([c_[:, 0] - (D.x0 + x * CELL), (D.y1 - z * CELL) - c_[:, 1]]) * 4 - .5) * 16).astype(np.int32)], 1, cv2.LINE_8, 4)
            a[b > 0] = STRIP
        bare = cv2.dilate((a == 0).astype(np.uint8), np.ones((3, 3), np.uint8))
        a[bare > 0] = 0
        if not a.any():
            continue
        # Of each square metre whether anybody sees it, and one more all round.
        square = np.nonzero(a.reshape(64, 4, 64, 4).any((1, 3)))
        sx, sy = D.x0 + x * CELL + square[1] + .5, D.y1 - z * CELL - square[0] - .5
        lit = np.zeros((64, 64), np.uint8)
        lit[square] = S.look(sx, sy, D.height(sx, sy) + .4, 1.0, GRASS_WITHIN)
        lit = cv2.dilate(lit, np.ones((3, 3), np.uint8)).repeat(4, 0).repeat(4, 1)
        hidden += int(((a > 0) & (lit == 0)).sum())
        a[lit == 0] = 0
        if not a.any():
            continue
        # The colour asks every two metres, of what grows nearest there.
        hx, hz = np.meshgrid(np.arange(33) * 2.0, np.arange(33) * 2.0)
        near_kind = cv2.dilate(a, np.ones((9, 9), np.uint8))[np.minimum((hz * 4).astype(int), 255), np.minimum((hx * 4).astype(int), 255)]
        near_kind = np.where(near_kind == STRIP, LAWN, near_kind)
        c = colours(D.x0 + x * CELL + hx, -D.y1 + z * CELL + hz, np.maximum(near_kind, 1), tint, rect, soft_map)
        made.append((x, z, zlib.compress(a.tobytes() + np.clip(np.round(np.sqrt(np.maximum(c, 0)) * 400), 0, 255).astype(np.uint8).tobytes(), 9), np.bincount(a.ravel(), minlength=6)))
    at = 12 + 16 * len(made)
    head = b""
    for x, z, b, _ in made:
        head += struct.pack("<iiII", x, z, at, len(b))
        at += len(b)
    f = os.path.join(GAME, "green_grass.bin")
    open(f, "wb").write(b"GREG" + struct.pack("<II", 1, len(made)) + head + b"".join(q[2] for q in made))
    say("hectares of grass nobody sees:", round(hidden / 16e4, 1))
    say(len(made), "cells of grass, hectares of lawn, rough, field, wood, strip:", np.round(sum(q[3] for q in made)[1:] / 16e4, 1), f"{os.path.getsize(f) / 1e6:.2f} MB")


if __name__ == "__main__":
    main()
