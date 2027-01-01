"""What makes a known building known: a clock tower, a spire, cowls on a malt house, round dormers. Named by "extra" in
city.json; each one is made of boxes and turned shapes on top of the building's own walls and roofs. "shapes" in
city.json are things that are no buildings: chimneys, silos, the roofs of a bus station."""
from facade import *
import numpy as np
from shapely.geometry import LineString, Point


def turned(city, o, e, n, rings, colour, sides=20, turn=0.0, cover=SEAMED):
    """A shape turned about an upright: rings [(height above the sea, radius)] from the bottom up."""
    k = dict(o_look(), wall=colour / 0.85, frame=colour / 0.85, roof=colour)
    k["roof_cover"] = cover
    row, *_ = city.row(k, 3.0, 1)
    a = turn + np.arange(sides + 1) * 2 * np.pi / sides
    u = np.column_stack([np.cos(a), np.sin(a)])
    for (y0, r0), (y1, r1) in zip(rings[:-1], rings[1:]):
        lean = np.hypot(r1 - r0, y1 - y0)
        for i in range(sides):
            v = [(e + u[i][0] * r0, y0, -n - u[i][1] * r0), (e + u[i + 1][0] * r0, y0, -n - u[i + 1][1] * r0), (e + u[i + 1][0] * r1, y1, -n - u[i + 1][1] * r1), (e + u[i][0] * r1, y1, -n - u[i][1] * r1)]
            m = u[[i, i + 1]]
            if sides < 9:
                m = np.array([m.mean(0), m.mean(0)]) / np.linalg.norm(m.mean(0))
            nn = np.array([(w[0] * (y1 - y0) / lean, (r0 - r1) / lean, -w[1] * (y1 - y0) / lean) for w in (m[0], m[1], m[1], m[0])])
            uv = np.array([(a[i] * r0, y0), (a[i + 1] * r0, y0), (a[i + 1] * r0, y1), (a[i] * r0, y1)])
            o.add(np.array(v, float), nn, uv, np.zeros((4, 2)), np.tile([row, 0, -1.0 if cover != SEAMED else -2.0, 0], (4, 1)), [[0, 2, 1], [0, 3, 2]])


def bar(city, o, large, p, u, w, length, thick, deep, turn, colour, what=PAINT, light=0.0, picture=0.0):
    """A box lying in a wall and turned in it. p: its middle (e, height, n); u: along the wall, w: out of it, on the ground."""
    x = np.array([u[0], 0.0, -u[1]])
    up = np.array([0.0, 1.0, 0.0])
    a, b, c = (x * np.cos(turn) + up * np.sin(turn)) * length, (up * np.cos(turn) - x * np.sin(turn)) * thick, np.array([w[0], 0.0, -w[1]]) * deep
    row = [a[0], b[0], c[0], p[0], a[1], b[1], c[1], p[1], a[2], b[2], c[2], -p[2], *colour[:3], 1.0, what, 0.3, light, picture]
    (o.large if large else o.small).append(row)
    city.boxes += 1


# Letters made of strokes, on a field 4 wide and 6 high: (x, y, x, y) each.
STROKES = {
    "A": [(0, 0, 2, 6), (2, 6, 4, 0), (.8, 2, 3.2, 2)], "B": [(0, 0, 0, 6), (0, 6, 2.8, 6), (2.8, 6, 3.7, 5.2), (3.7, 5.2, 3.7, 4), (3.7, 4, 2.8, 3.2), (2.8, 3.2, 0, 3.2), (2.8, 3.2, 4, 2.3), (4, 2.3, 4, 1), (4, 1, 3, 0), (3, 0, 0, 0)],
    "D": [(0, 0, 0, 6), (0, 6, 2.4, 6), (2.4, 6, 4, 4.4), (4, 4.4, 4, 1.6), (4, 1.6, 2.4, 0), (2.4, 0, 0, 0)],
    "E": [(0, 0, 0, 6), (0, 6, 3.6, 6), (0, 3, 3, 3), (0, 0, 3.6, 0)], "I": [(2, 0, 2, 6)], "J": [(3.4, 6, 3.4, 1), (3.4, 1, 2.4, 0), (2.4, 0, .8, 0), (.8, 0, 0, 1.2)],
    "K": [(0, 0, 0, 6), (0, 2.4, 3.8, 6), (1.2, 3.4, 4, 0)], "L": [(0, 6, 0, 0), (0, 0, 3.6, 0)], "N": [(0, 0, 0, 6), (0, 6, 4, 0), (4, 0, 4, 6)],
    "O": [(1.2, 0, 0, 1.2), (0, 1.2, 0, 4.8), (0, 4.8, 1.2, 6), (1.2, 6, 2.8, 6), (2.8, 6, 4, 4.8), (4, 4.8, 4, 1.2), (4, 1.2, 2.8, 0), (2.8, 0, 1.2, 0)],
    "P": [(0, 0, 0, 6), (0, 6, 3, 6), (3, 6, 4, 5), (4, 5, 4, 3.8), (4, 3.8, 3, 2.8), (3, 2.8, 0, 2.8)], "R": [(0, 0, 0, 6), (0, 6, 3, 6), (3, 6, 4, 5), (4, 5, 4, 3.8), (4, 3.8, 3, 2.8), (3, 2.8, 0, 2.8), (2, 2.8, 4, 0)],
    "S": [(0, 1, 1, 0), (1, 0, 3, 0), (3, 0, 4, 1.2), (4, 1.2, 3.4, 2.7), (3.4, 2.7, .6, 3.4), (.6, 3.4, 0, 4.8), (0, 4.8, 1, 6), (1, 6, 3, 6), (3, 6, 4, 5)],
    "T": [(2, 0, 2, 6), (0, 6, 4, 6)], "U": [(0, 6, 0, 1.2), (0, 1.2, 1.2, 0), (1.2, 0, 2.8, 0), (2.8, 0, 4, 1.2), (4, 1.2, 4, 6)], "V": [(0, 6, 2, 0), (2, 0, 4, 6)],
    "Z": [(0, 6, 4, 6), (4, 6, 0, 0), (0, 0, 4, 0)]}
CARON = [(1, 7.9, 2, 7), (2, 7, 3, 7.9)]
STROKES.update({"Ž": STROKES["Z"] + CARON, "Š": STROKES["S"] + CARON})


def letters(city, o, text, at, y, u, w, high, colour, deep=0.12, light=0.0):
    """Upright letters on a wall. at: the middle of the word on the ground; y: the height of its foot."""
    s = high / 6.0
    step = 5.5 * s
    left = np.asarray(at, float) - u * (len(text) * step - 1.5 * s) / 2
    for i, c in enumerate(text):
        for x0, y0, x1, y1 in STROKES.get(c, []):
            q = left + u * (i * step + (x0 + x1) / 2 * s)
            bar(city, o, True, (q[0], y + (y0 + y1) / 2 * s, q[1]), u, w, np.hypot(x1 - x0, y1 - y0) * s + 0.75 * s, 0.85 * s, deep, np.arctan2(y1 - y0, x1 - x0), colour, PAINT, light)


def facing(b, a, d, line):
    """A wall from a to d (map metres) as seen from the road: its left end, the way to the right, out of it, its length."""
    from shapely.geometry import LineString
    a, d = np.array(a, float), np.array(d, float)
    u = (d - a) / np.hypot(*(d - a))
    w = np.array([u[1], -u[0]])
    m = (a + d) / 2
    if line.distance(Point(m + w * 5)) > line.distance(Point(m - w * 5)):
        a, d, u, w = d, a, -u, -w
    return a, u, w, float(np.hypot(*(d - a)))


def wall_height(b, at):
    """How high the roof is above a place, over the building's base."""
    best = min((f for p in b["parts"] for f in p["faces"]), key=lambda f: f[0].distance(Point(at)))
    return best[1] * at[0] + best[2] * at[1] + best[3]


def dial(city, o, p, u, w, r):
    """A round clock: a dark rim, a white face, twelve marks, ten past ten."""
    dark, white = lin(40, 38, 34), lin(236, 234, 222)
    at = lambda s, t, d: (p[0] + u[0] * s + w[0] * d, p[1] + t, p[2] + u[1] * s + w[1] * d)
    for i in range(6):
        c, t = np.cos(np.pi / 12), np.sin(np.pi / 12)
        bar(city, o, True, at(0, 0, 0), u, w, 2.24 * r * c, 2.24 * r * t, 0.10, i * np.pi / 6, dark)
        bar(city, o, True, at(0, 0, 0.05), u, w, 2 * r * c, 2 * r * t, 0.10, i * np.pi / 6, white, SIGN, 0.8, -1.0)
    for i in range(12):
        a = i * np.pi / 6
        bar(city, o, True, at(np.cos(a) * r * 0.84, np.sin(a) * r * 0.84, 0.11), u, w, r * (0.24 if i % 3 == 0 else 0.16), r * 0.06, 0.03, a, dark)
    for long, thick, a in ((0.52, 0.11, np.radians(145)), (0.78, 0.07, np.radians(30))):
        bar(city, o, True, at(np.cos(a) * r * (long / 2 - 0.05), np.sin(a) * r * (long / 2 - 0.05), 0.13), u, w, r * long, r * thick, 0.03, a, dark)


def arch(city, o, large, q, y0, spring, r, u, w, frame, pane, light):
    """A round-headed opening: a pane with a frame of cut stone. q: its middle on the ground, at the wall."""
    at = lambda s, y, d: (q[0] + u[0] * s + w[0] * d, y, q[1] + u[1] * s + w[1] * d)
    bar(city, o, large, at(0, (y0 + spring) / 2, 0.0), u, w, 2 * r, spring - y0, 0.10, 0.0, pane, DARK_GLASS, light)
    for i in range(6):                              # the round head: slabs through the middle, half of each behind the pane
        bar(city, o, large, at(0, spring, -0.01), u, w, 2 * r * np.cos(np.pi / 12), 2 * r * np.sin(np.pi / 12), 0.10, i * np.pi / 6, lin(46, 48, 50), PAINT)
    for s in (-1, 1):
        bar(city, o, large, at(s * (r + 0.12), (y0 + spring) / 2, 0.05), u, w, 0.26, spring - y0, 0.16, 0.0, frame)
    for i in range(7):
        a = (i + 0.5) * np.pi / 7
        bar(city, o, large, at(np.cos(a) * (r + 0.12), spring + np.sin(a) * (r + 0.12), 0.05), u, w, 0.26, (r + 0.25) * np.pi / 7 + 0.04, 0.16, a, frame)
    bar(city, o, large, at(0, spring, 0.06), u, w, 2 * r, 0.09, 0.05, 0.0, frame)
    bar(city, o, large, at(0, (y0 + spring + r) / 2, 0.055), u, w, 0.08, spring + r - y0 - 0.1, 0.05, 0.0, frame)


def station(city, o, b):
    """The front of the railway station: arches all along the ground floor, a middle with ochre pilasters and a raised
    top, a roof over the doors with the name on it, and the clock tower."""
    clock_tower(city, o, b)
    k = b["own"]["front"]
    here = np.array([city.ox, city.oy])
    a, u, w, L = facing(b, np.array(k["from"]) - here, np.array(k["to"]) - here, city.line)
    base = b["base"]
    n = k["bays"]
    m, mid = b["look"]["margin"], n // 2
    pitch = (L - 2 * m) / n
    at = lambda s, d=0.0: a + u * s + w * d
    centre = lambda i: m + (i + 0.5) * pitch
    top = base + wall_height(b, at(L / 2, -0.3))
    street = base + min(float(city.ground.at(*[np.array([v]) for v in at(L / 2, 1.0)])[0]) - base, 0.6)
    white, cream, ochre, dark = lin(232, 226, 206) * BRIGHT, lin(236, 226, 184) * BRIGHT, lin(212, 166, 84) * BRIGHT, lin(58, 60, 62)
    for i in range(n):
        door = abs(i - mid) <= 2
        arch(city, o, True, at(centre(i), 0.12), street + (0.05 if door else 0.95), street + 2.45, 0.25 * pitch, u, w, white, dark, 0.9 if door else 0.5)
    c, half = centre(mid), 3.5 * pitch + 0.35
    low, eave = street + 4.35, top
    for i in range(mid - 3, mid + 5):                # pilasters between the windows of the middle
        for s in (-0.30, 0.30) if i not in (mid - 3, mid + 4) else (0.0,):
            q = at(m + i * pitch + s, 0.09)
            city.put(o, True, q[0], q[1], (low + eave) / 2, (0.38, 0.20, eave - low - 0.4), u, ochre)
            city.put(o, True, q[0], q[1], eave - 0.42, (0.50, 0.30, 0.34), u, white)
    city.put(o, True, *at(c, 0.10), low - 0.05, (2 * half, 0.34, 0.34), u, white, CONCRETE)
    city.put(o, True, *at(c, -0.35), eave + 0.65, (2 * half, 1.1, 1.5), u, cream)
    city.put(o, True, *at(c, -0.25), eave + 0.02, (2 * half + 0.5, 1.5, 0.28), u, white, CONCRETE)
    city.put(o, True, *at(c, -0.25), eave + 1.48, (2 * half + 0.6, 1.6, 0.24), u, white, CONCRETE)
    for i in range(mid - 3, mid + 4):
        city.put(o, True, *at(centre(i), 0.21), eave + 0.76, (pitch - 1.2, 0.08, 0.62), u, ochre)
    wide = 5 * pitch                                 # the roof over the doors, hung from the wall
    city.put(o, True, *at(c, 2.0), street + 3.98, (wide, 4.0, 0.16), u, dark, METAL)
    city.put(o, True, *at(c, 3.98), street + 4.0, (wide, 0.10, 0.42), u, dark, METAL)
    for s in (-0.5, 0.5):                            # its ties, beside the name and not across it
        q = at(c + s * (wide - 0.3), 2.0)
        bar(city, o, True, (q[0], street + 5.0, q[1]), w, -u, 4.4, 0.05, 0.05, -np.arctan(1.9 / 4.0), dark, METAL)
    letters(city, o, "LJUBLJANA", at(c, 3.96), street + 4.3, u, w, 0.80, lin(52, 58, 66), 0.10, 1.0)


def bus_station(city, o, b):
    """The hall with tickets and waiting room: its name over the windows on the side of the road."""
    c = np.array(b["local"].simplify(0.3).exterior.coords)
    best = None
    for a, d in zip(c[:-1], c[1:]):
        L = np.hypot(*(d - a))
        if L < 9.5:
            continue
        a, u, w, L = facing(b, a, d, city.line)
        m = a + u * L / 2
        if b["local"].contains(Point(m + w * 0.5)):
            continue
        far = city.line.distance(Point(m))
        if best is None or far < best[0]:
            best = (far, m, u, w)
    if best is None:
        return
    _, m, u, w = best
    letters(city, o, "AVTOBUSNA POSTAJA", m + w * 0.10, b["base"] + wall_height(b, m - w * 0.6) - 0.86, u, w, 0.55, lin(34, 74, 140), 0.10, 0.9)


def brewery(city, o, b):
    """The long filling hall: greenish glass in narrow bands along the road, then a silver end with the name."""
    k = b["own"]["front"]
    here = np.array([city.ox, city.oy])
    a, u, w, L = facing(b, np.array(k["glass"][0]) - here, np.array(k["glass"][1]) - here, city.line)
    top = b["base"] + wall_height(b, (np.array(k["silver"][0]) + np.array(k["silver"][1])) / 2 - here)     # the screen stands higher than the halls behind
    foot = min(float(v) for v in city.ground.at(*(a + u * np.linspace(0, L, 12)[:, None] + w * 0.6).T)) + 0.4
    tint = [lin(*c) for c in k.get("tint", ((188, 208, 198), (198, 216, 206), (180, 200, 192)))]
    r = dice(b["id"], "glass")
    bands, cells = int(round((top - foot) / 1.02)), int(round(L / 8.0))
    for i in range(bands):
        y = foot + (i + 0.5) * (top - foot) / bands
        for j in range(cells):
            q = a + u * (j + 0.5) * L / cells + w * 0.16
            city.put(o, True, q[0], q[1], y, (L / cells - 0.06, 0.12, (top - foot) / bands - 0.10), u, tint[int(r.integers(3))] * BRIGHT * r.uniform(0.94, 1.04), METAL)
    q = a + u * L / 2 + w * 0.06
    city.put(o, True, q[0], q[1], (foot + top) / 2, (L, 0.10, top - foot), u, lin(74, 98, 94) * BRIGHT, METAL)
    city.put(o, True, q[0], q[1], top + 0.05, (L + 0.3, 0.5, 0.2), u, lin(150, 160, 160), METAL)
    a, u, w, L = facing(b, np.array(k["silver"][0]) - here, np.array(k["silver"][1]) - here, city.line)
    top = b["base"] + wall_height(b, a + u * L / 2 - w * 1.0)
    grey = lin(62, 66, 68)
    if k.get("plain"):                                # that end is covered by hand, see "faces"
        return
    for text, down in (("PIVOVARNA", 3.6), ("UNION", 6.3)):
        high = 1.9
        long = (len(text) * 5.5 - 1.5) * high / 6
        letters(city, o, text, a + u * (L - 1.6 - long / 2) + w * 0.14, top - down, u, w, high, grey, 0.22, 0.5)


def wall_of(o, e, n, y0, y1, r, sides=8):
    """What stops a car at a round thing."""
    a = np.arange(sides + 1) * 2 * np.pi / sides
    q = np.column_stack([e + np.cos(a) * r, n + np.sin(a) * r])
    for s, t in zip(q[:-1], q[1:]):
        v = [(s[0], y0, -s[1]), (t[0], y0, -t[1]), (t[0], y1, -t[1]), (s[0], y1, -s[1])]
        o.solid += [v[0], v[2], v[1], v[0], v[3], v[2]]


def chimney(city, o, k, at, y):
    """A tall chimney, thinner towards the top; "bands": the uppermost metres are painted red and white. After a picture of a real one:
    "paint": [[from, to, colour], ...], "platforms": [[height, metres across, high of its rail], ...], "box": [from, to] a box up its side, and
    "marks": [[picture, round it from the side to the south, height, wide, high], ...]."""
    high, r0 = k["high"], k["across"] / 2
    r1 = r0 * k.get("taper", 0.6)
    colour = lin(*k.get("colour", (176, 174, 168))) * BRIGHT
    radius = lambda t: r1 + (r0 - r1) * max(1 - t / high, 0.0) ** 1.4
    n = k.get("bands", 0)
    paint = 0.36 * high if n else 0.0
    marks = [-2.0] + list(np.linspace(0, high - paint, 6))
    turned(city, o, *at, [(y + t, radius(max(t, 0))) for t in marks], colour, 20)
    for i in range(n):
        t0, t1 = high - paint + paint * i / n, high - paint + paint * (i + 1) / n
        turned(city, o, *at, [(y + t0, radius(t0) + 0.03), (y + t1, radius(t1) + 0.03)], (lin(182, 52, 42) if (n - i) % 2 else lin(228, 226, 220)) * BRIGHT, 20)
    turned(city, o, *at, [(y + high, r1 + 0.18), (y + high + 0.5, r1 + 0.18), (y + high + 0.5, r1 * 0.72), (y + high - 1.0, r1 * 0.70), (y + high - 1.0, 0.02)], lin(70, 68, 66), 20)
    for t0, t1, c in k.get("paint", []):
        turned(city, o, *at, [(y + t0, radius(t0) + 0.04), (y + t1, radius(t1) + 0.04)], lin(*c) * BRIGHT, 20)
    for t, wide, rail in k.get("platforms", []):
        w = wide / 2
        turned(city, o, *at, [(y + t - 0.5, radius(t) + 0.02), (y + t, w), (y + t + rail, w), (y + t + rail, w - 0.08), (y + t + 0.12, w - 0.1), (y + t + 0.12, radius(t))], lin(214, 216, 216) * BRIGHT, 20)
    if "box" in k:
        t0, t1 = k["box"]
        city.put(o, True, at[0] + radius(t1) + 1.1, at[1], y + (t0 + t1) / 2, (1.0, 1.0, t1 - t0), (1.0, 0.0), lin(222, 224, 224) * BRIGHT, PAINT)
        city.put(o, True, at[0] - radius(t0) - 0.5, at[1], y + t0 / 2, (0.7, 0.9, t0), (1.0, 0.0), lin(170, 174, 176) * BRIGHT, METAL)
    import signs
    for pic, turn, t, wide, tall in k.get("marks", []):
        n = max(int(np.ceil(wide / 1.0)), 1)
        for i in range(n):
            a = -np.pi / 2 + turn + ((i + 0.5) / n - 0.5) * wide / radius(t)
            out = np.array([np.cos(a), np.sin(a)])
            signs.hang(city, o, pic, np.array(at) + out * (radius(t) + 0.05), y + t, np.array([-out[1], out[0]]), wide / n + 0.02, tall, 0.08, 0.0, 1.0, 0.0, (i / n, (i + 1) / n))
    for t in np.arange(20, high - 4, 24) if "platforms" not in k else ():
        turned(city, o, *at, [(y + t, radius(t) + 0.05), (y + t, radius(t) + 0.9), (y + t + 0.15, radius(t) + 0.9), (y + t + 0.15, radius(t) + 0.05)], lin(96, 98, 98), 16)


def tent(city, o, k, at, y):
    """A white tent hall for sales: walls of boards or cloth, a cloth roof, one end with the door. "from", "to": its middle line, the door at "to"."""
    from build_city import quad
    here = np.array([city.ox, city.oy])
    a, d = np.array(k["from"], float) - here, np.array(k["to"], float) - here
    L, half, eave, top = float(np.hypot(*(d - a))), k["wide"] / 2, k["eave"], k["high"]
    u = (d - a) / L
    w = np.array([u[1], -u[0]])
    c = [a + w * half, d + w * half, d - w * half, a - w * half]
    y = max(float(city.ground.at(*[np.array([v]) for v in q])[0]) for q in c)
    row, *_ = city.row(dict(o_look(), wall=lin(236, 238, 238) * BRIGHT, second=lin(236, 238, 238) * BRIGHT, frame=FRAME_WHITE.copy(), roof=lin(238, 240, 240) * BRIGHT, roof_cover=FELT, made=PLASTER), 3.0, 1)
    own = np.array([row, 0, -2.0, 0])
    flat = np.zeros((4, 2))
    up = lambda q, h: (q[0], y + h, -q[1])
    for p, q, n in ((c[0], c[1], w), (c[2], c[3], -w)):
        quad(o, [up(p, -0.6), up(q, -0.6), up(q, eave), up(p, eave)], np.array([n[0], 0, -n[1]]), [(0, 0), (L, 0), (L, eave), (0, eave)], flat, own)
        e0, e1 = p + n * 0.15, q + n * 0.15
        m0, m1 = (a, d) if n is w else (d, a)
        lean = np.array([n[0] * (top - eave), half, -n[1] * (top - eave)])
        quad(o, [up(e0, eave - 0.06), up(e1, eave - 0.06), up(m1, top), up(m0, top)], lean / np.linalg.norm(lean), [(0, 0), (L, 0), (L, half), (0, half)], flat, own)
        for i in range(int(L // 5) + 1):              # the frame shows through the cloth
            m = p + (q - p) * min(i * 5.0 / L, 1.0)
            city.put(o, True, *(m + n * 0.03), y + eave / 2, (0.12, 0.08, eave), u, lin(190, 194, 196) * BRIGHT, METAL)
        for h in np.arange(0.35, eave, 0.35):
            m = (p + q) / 2
            city.put(o, False, *(m + n * 0.02), y + h, (L, 0.05, 0.03), u, lin(200, 204, 206) * BRIGHT, PAINT)
        o.solid += [up(p, -0.6), up(q, eave), up(q, -0.6), up(p, -0.6), up(p, eave), up(q, eave)]
    for m, p, q, n in ((d, c[1], c[2], u), (a, c[3], c[0], -u)):
        for s, t in ((p, m), (m, q)):
            h0, h1 = (eave, top) if s is p else (top, eave)
            quad(o, [up(s, -0.6), up(t, -0.6), up(t, h1), up(s, h0)], np.array([n[0], 0, -n[1]]), [(0, 0), (half, 0), (half, h1), (0, h0)], flat, own)
        o.solid += [up(p, -0.6), up(q, eave), up(q, -0.6), up(p, -0.6), up(p, eave), up(q, eave)]
    m = d - w * half * 0.25
    city.put(o, True, *(m + u * 0.03), y + 1.15, (2.2, 0.06, 2.3), -w, lin(26, 28, 32), METAL)
    import signs
    for pic, s, h, wide, high in k.get("signs", []):  # on the side towards the road
        signs.hang(city, o, pic, a + u * s + w * half, y + h, u, wide, high, 0.05, 0.0, 0.0, 0.05)


def umbrella(city, o, k, at, y):
    """A concrete roof like an umbrella blown inside out, on one column: from low in the middle up to a level edge, in four curved
    quarters. "corners": four [e, n] going round, "low", "high": over the ground; "edge": how thick it is there."""
    from build_city import quad
    here = np.array([city.ox, city.oy])
    c = np.array(k["corners"], float) - here
    if np.cross(c[1] - c[0], c[2] - c[1]) < 0:
        c = c[::-1]
    y = k.get("base", y)
    mid, thick, n = c.mean(0), k.get("edge", 0.22), 6
    pale, dark = lin(196, 194, 186) * BRIGHT, lin(104, 106, 106) * BRIGHT
    rows = [city.row(dict(o_look(), wall=v, second=v, frame=v, roof=v, roof_cover=FELT), 3.0, 1)[0] for v in (dark, pale)]
    for i in range(4):
        a, e, d = (c[i - 1] + c[i]) / 2, c[i], (c[i] + c[(i + 1) % 4]) / 2          # the middle of an edge, a corner, the next edge

        def p(s, t, off=0.0):
            q = mid * (1 - s) * (1 - t) + a * s * (1 - t) + e * s * t + d * (1 - s) * t
            h = k["low"] * (1 - s) * (1 - t) + k["high"] * (1 - (1 - s) * (1 - t))
            return np.array([q[0], y + h + off, -q[1]])

        for i0 in range(n):
            for j0 in range(n):
                s0, s1, t0, t1 = i0 / n, (i0 + 1) / n, j0 / n, (j0 + 1) / n
                for row, off, way in ((rows[0], 0.0, 1), (rows[1], -thick, -1)):
                    v = [p(s0, t0, off), p(s1, t0, off), p(s1, t1, off), p(s0, t1, off)]
                    m = np.cross(v[1] - v[0], v[3] - v[0])
                    m = m / np.linalg.norm(m)
                    if m[1] * way < 0:
                        v, m = v[::-1], -m
                    quad(o, v, m, [(q[0], q[2]) for q in v], np.zeros((4, 2)), np.array([row, 0, -1.0 if way > 0 else -2.0, 0]))
        q = p(0.55, 0.55, -thick - 0.12)              # a lamp under every quarter
        city.put(o, True, q[0], -q[2], q[1], (0.6, 0.6, 0.12), (1.0, 0.0), lin(236, 240, 244), LAMP, light=1.0)
    for a, d in zip(c, np.roll(c, -1, 0)):            # its thin edge, with a gutter of sheet
        t = (d - a) / np.hypot(*(d - a))
        m = (a + d) / 2
        city.put(o, True, m[0] - t[1] * 0.04, m[1] + t[0] * 0.04, y + k["high"] - thick / 2, (float(np.hypot(*(d - a))), 0.10, thick + 0.06), t, pale * 0.9, PAINT)
    turned(city, o, *mid, [(y - 0.5, 0.42), (y + k["low"] - 1.0, 0.46), (y + k["low"] - 0.15, 0.95)], pale, 12)
    wall_of(o, *mid, y - 0.5, y + 3.0, 0.45, 6)


def silo(city, o, k, at, y):
    """A round silo of sheet with a flat cone on it."""
    r, high = k["across"] / 2, k["high"]
    c = lin(*k.get("colour", (190, 187, 172))) * BRIGHT
    turned(city, o, *at, [(y - 1.5, r), (y + high, r)], c, 24)
    turned(city, o, *at, [(y + high, r + 0.12), (y + high + 2.2, 0.05)], c * 0.9, 24)
    for t in np.arange(1.2, high, 2.4):               # the stiff rings round it
        turned(city, o, *at, [(y + t, r + 0.02), (y + t + 0.02, r + 0.09), (y + t + 0.12, r + 0.09), (y + t + 0.14, r + 0.02)], c * 0.82, 24)
    wall_of(o, *at, y - 1, y + 8, r, 24)
    round_marks(city, o, k, at, y, r + 0.1)


def round_marks(city, o, k, at, y, r):
    """"marks": [[picture, round it from the side to the south, height, wide, high], ...], laid round a round thing in upright strips."""
    import signs
    for pic, turn, t, wide, tall in k.get("marks", []):
        n = max(int(np.ceil(wide / 1.0)), 1)
        for i in range(n):
            a = -np.pi / 2 + turn + ((i + 0.5) / n - 0.5) * wide / r
            out = np.array([np.cos(a), np.sin(a)])
            signs.hang(city, o, pic, np.array(at) + out * r, y + t, np.array([-out[1], out[0]]), wide / n + 0.02, tall, 0.08, 0.0, 1.0, 0.0, (i / n, (i + 1) / n))


def tanks(city, o, k, at, y):
    """Round tanks in two rows under one gabled roof on a frame. "from", "to": its middle line; "wide", "eave", "high": the roof;
    "across": of a tank; "roof", "edge", "colour": colours."""
    from build_city import quad
    here = np.array([city.ox, city.oy])
    a, d = np.array(k["from"], float) - here, np.array(k["to"], float) - here
    L, half, eave, top, r = float(np.hypot(*(d - a))), k["wide"] / 2, k["eave"], k["high"], k["across"] / 2
    u = (d - a) / L
    w = np.array([u[1], -u[0]])
    c, edge, roof, steel = (lin(*k[n]) * BRIGHT for n in ("colour", "edge", "roof", "steel"))
    n = int(L // (2 * r + 0.5))
    for s in (-1, 1):
        for i in range(n):
            q = a + u * (i + 0.5) * L / n + w * s * (half - r - 0.7)
            turned(city, o, *q, [(y - 1.0, r), (y + eave + 0.4, r)], c * (0.94 + 0.04 * ((i * 3 + s) % 4)), 16)
            for t in np.arange(3.0, eave, 3.0):
                turned(city, o, *q, [(y + t, r + 0.01), (y + t + 0.05, r + 0.06), (y + t + 0.17, r + 0.06), (y + t + 0.22, r + 0.01)], c * 0.7, 16)
            wall_of(o, *q, y - 1, y + 6, r, 10)
        for i in range(n + 1):
            q = a + u * min(max(i * L / n, 0.2), L - 0.2) + w * s * (half - 0.3)
            city.put(o, True, *q, y + eave / 2, (0.3, 0.3, eave), u, steel, METAL)
    city.put(o, True, *((a + d) / 2), y + eave / 2, (L - 2, half * 0.5, eave), u, lin(40, 42, 44), PAINT)      # dark between the rows
    a, d, L = a - u * 1.2, d + u * 1.2, L + 2.4
    row, *_ = city.row(dict(o_look(), wall=roof, second=roof, frame=roof, roof=roof, roof_cover=SEAMED, made=SHEET), 3.0, 1)
    own, flat = np.array([row, 0, -2.0, 0]), np.zeros((4, 2))
    up = lambda q, h: (q[0], y + h, -q[1])
    rise = top - eave
    for s in (1, -1):
        p, t = (a + w * half, d + w * half) if s > 0 else (d - w * half, a - w * half)
        m0, m1 = (a, d) if s > 0 else (d, a)
        lean = np.array([s * w[0] * rise, half, -s * w[1] * rise])
        quad(o, [up(p, eave), up(t, eave), up(m1, top), up(m0, top)], lean / np.linalg.norm(lean), [(0, 0), (L, 0), (L, half), (0, half)], flat, own)
        q = (p + t) / 2
        city.put(o, True, *q, y + eave + 0.05, (L, 0.3, 1.3), u, edge, METAL)
    for m, p, t, f in ((d, d + w * half, d - w * half, u), (a, a - w * half, a + w * half, -u)):
        nn = np.array([f[0], 0, -f[1]])
        quad(o, [up(p, eave - 0.3), up(t, eave - 0.3), up(m, top - 0.05), up(m, top - 0.05)], nn, [(0, 0), (2 * half, 0), (half, rise), (half, rise)], flat, own)


def boards(city, o, k, at, y):
    """A long fence of boards before a wall. "line": its corners on the map, left end first as one stands before it; "panels":
    [[from, to, high, colour, picture or nothing, how high the picture is], ...] in metres along it; "posts": every so many metres; "solid": it stops a car."""
    import signs
    here = np.array([city.ox, city.oy])
    q = LineString(np.array(k["line"], float) - here)
    out, post = k.get("out", 0.25), lin(*k.get("post", (92, 88, 84))) * BRIGHT
    for s0, s1, high, colour, pic, tall in k["panels"]:
        a, d = (np.array(q.interpolate(s).coords[0]) for s in (s0, s1))
        L = float(np.hypot(*(d - a)))
        u = (d - a) / L
        w = np.array([u[1], -u[0]])
        n = max(int(round(L / k.get("posts", 3.0))), 1)
        for i in range(n):
            m = a + u * (i + 0.5) * L / n + w * out
            g = float(city.ground.at(*[np.array([v]) for v in m])[0])
            city.put(o, True, *m, g + high / 2, (L / n - 0.12, 0.06, high - 0.1), u, lin(*colour) * BRIGHT * (0.92 + 0.05 * ((i * 7) % 4)), PAINT)
            m = a + u * i * L / n + w * out
            city.put(o, True, *m, g + high / 2, (0.16, 0.16, high + 0.1), u, post, CONCRETE)
        if k.get("solid"):                            # no wall of the map behind it: it stops a car itself
            c = [a + w * (out - 0.1), d + w * (out - 0.1), d + w * (out + 0.1), a + w * (out + 0.1)]
            for p, t in zip(c, c[1:] + c[:1]):
                h0, h1 = (float(city.ground.at(*[np.array([v]) for v in x])[0]) for x in (p, t))
                v = [(p[0], h0 - 0.5, -p[1]), (t[0], h1 - 0.5, -t[1]), (t[0], h1 + high, -t[1]), (p[0], h0 + high, -p[1])]
                o.solid += [v[0], v[1], v[2], v[0], v[2], v[3], v[0], v[2], v[1], v[0], v[3], v[2]]
        if pic:
            m = a + u * L / 2
            g = float(city.ground.at(*[np.array([v]) for v in m + w * out])[0])
            signs.hang(city, o, pic, m, g + high / 2, u, min(L - 0.5, k.get("widest", 5.0)), tall, 0.05, 0.15, 1.0 if pic[0] == "cut" else 0.0, out + 0.04)


def deck(city, o, k, at, y):
    """A flat roof on thin posts. "corners": four on the map; "high", "thick", "colour", "posts": places on the map."""
    here = np.array([city.ox, city.oy])
    c = np.array(k["corners"], float) - here
    u, v = c[1] - c[0], c[2] - c[1]
    L, W = np.hypot(*u), np.hypot(*v)
    m, steel = c.mean(0), lin(*k["colour"]) * BRIGHT
    city.put(o, True, *m, y + k["high"], (L, W, k["thick"]), u / L, steel, METAL)
    for i in range(1, int(L // 1.5)):                 # its ribs
        q = c[0] + u * i / (L // 1.5) + v / 2
        city.put(o, True, *q, y + k["high"] - k["thick"] / 2 - 0.1, (0.08, W - 0.2, 0.2), u / L, steel * 0.7, METAL)
    for p in k["posts"]:
        q = np.array(p, float) - here
        turned(city, o, *q, [(y - 0.5, 0.11), (y + k["high"], 0.11)], steel, 8)
        wall_of(o, *q, y - 0.5, y + 3, 0.15, 4)


def pylon(city, o, k, at, y):
    """A sign on a post of its own, both sides the same, square to the road. "slab": a colour, where it is an upright slab and no post."""
    import signs
    w = np.array(city.line.interpolate(city.line.project(Point(at)) + 3).coords[0]) - city.line.interpolate(city.line.project(Point(at)) - 3).coords[0]
    w = w / np.hypot(*w)
    u = np.array([-w[1], w[0]])
    W, H, high = k["wide"], k["tall"], k["high"]
    if "slab" in k:
        city.put(o, True, *at, y + high / 2, (k["slab_wide"], 0.4, high), u, lin(*k["slab"]) * BRIGHT, METAL)
        for t in np.arange(1.0, high - H - 1.2, 0.45):
            for s in (-1, 1):
                city.put(o, False, *(np.array(at) + w * s * 0.21), y + t, (k["slab_wide"] * (0.45 + 0.3 * ((t * 7) % 1)), 0.02, 0.12), u, lin(150, 154, 158), PAINT)
    else:
        city.put(o, True, *at, y + high / 2, (0.35, 0.35, high), u, lin(196, 198, 200) * BRIGHT, METAL)
    wall_of(o, *at, y - 1, y + 4, max(k.get("slab_wide", 0.4), 0.4) / 2, 4)
    for s in (-1, 1):
        signs.hang(city, o, k["picture"], np.array(at), y + high - (H / 2 + 0.5 if "slab" in k else 0), u * -s, W, H, 0.12, 0.9, 1.0, 0.22)


def drum(city, o, k, at, y):
    """A round stair tower of dark glass with thin white uprights. "across", "high", "each": metres from one upright to the next."""
    r, high = k["across"] / 2, k["high"]
    n = 48
    ang = np.arange(n) * 2 * np.pi / n
    for a in ang:
        out = np.array([np.cos(a), np.sin(a)])
        way = np.array([-out[1], out[0]])
        q = np.array(at) + out * r
        city.put(o, True, *q, y + high / 2, (2 * np.pi * r / n + 0.05, 0.1, high), way, lin(58, 70, 78), GLASS)
        if city.line.distance(Point(q)) < 60:
            city.put(o, True, *(q + out * 0.14), y + high / 2 + 0.3, (0.09, 0.22, high - 0.6), way, lin(226, 228, 228) * BRIGHT, METAL)
            for t in np.arange(3.2, high, 3.2):
                city.put(o, True, *(q + out * 0.03), y + t, (2 * np.pi * r / n + 0.05, 0.1, 0.14), way, lin(120, 128, 132), METAL)
    turned(city, o, *at, [(y + high, r + 0.3), (y + high + 0.4, r + 0.3), (y + high + 0.45, 0.05)], lin(222, 224, 224) * BRIGHT, 24)
    wall_of(o, *at, y - 1, y + 5, r + 0.1, 24)


def gallery(city, o, k, at, y):
    """A covered band on stilts over the silos, from one place to another."""
    here = np.array([city.ox, city.oy])
    a, d = np.array(k["from"]) - here, np.array(k["to"]) - here
    L = np.hypot(*(d - a))
    u, m = (d - a) / L, (a + d) / 2
    c = lin(*k.get("colour", (200, 202, 200))) * BRIGHT
    city.put(o, True, m[0], m[1], y + k["foot"] + k["high"] / 2, (L, k["wide"], k["high"]), u, c, METAL)
    city.put(o, True, m[0], m[1], y + k["foot"] + k["high"] + 0.06, (L + 0.3, k["wide"] + 0.3, 0.12), u, c * 0.7, METAL)
    city.put(o, True, m[0], m[1], y + k["foot"] + k["high"] * 0.6, (L - 0.5, k["wide"] + 0.06, 0.5), u, lin(70, 80, 86), GLASS)
    for i in range(int(L / 7.3) + 1):
        for s in (-1, 1):
            q = a + u * min(i * 7.3 + 0.4, L - 0.3) + np.array([-u[1], u[0]]) * s * (k["wide"] / 2 - 0.2)
            city.put(o, True, q[0], q[1], y + k["foot"] - 1.6, (0.22, 0.22, 3.4), u, lin(120, 124, 124), METAL)


def shelter(city, o, k, at, y):
    """A long roof on posts over a platform where buses stop."""
    here = np.array([city.ox, city.oy])
    a, d = np.array(k["from"]) - here, np.array(k["to"]) - here
    L = np.hypot(*(d - a))
    u = (d - a) / L
    w = np.array([u[1], -u[0]])
    white, dark = lin(214, 216, 214) * BRIGHT, lin(66, 70, 74)
    n = max(int(round(L / k.get("each", 12.0))), 1)
    for i in range(n):
        m = a + u * (i + 0.5) * L / n
        y = float(city.ground.at(*[np.array([v]) for v in m])[0])
        long, wide, high = L / n - k.get("gap", 1.5), k["wide"], k["high"]
        city.put(o, True, m[0], m[1], y + high, (long, wide, 0.16), u, white, METAL)
        for s in (-1, 1):
            city.put(o, True, *(m + w * s * wide / 2), y + high - 0.02, (long + 0.1, 0.10, 0.26), u, dark, METAL)
        for j in range(3):
            q = m + u * (j - 1) * (long / 2 - 0.8)
            city.put(o, True, q[0], q[1], y + high / 2 - 0.2, (0.16, 0.16, high + 0.4), u, dark, METAL)
            city.put(o, True, q[0], q[1], y + high - 0.16, (0.12, wide - 0.2, 0.16), u, dark, METAL)
            wall_of(o, q[0], q[1], y - 0.5, y + high, 0.12, 4)
        for j in (-0.5, 0.5):
            q = m + u * j * (long / 2 - 0.8)
            city.put(o, True, q[0], q[1], y + high - 0.13, (1.2, 0.18, 0.06), u, lin(255, 244, 224), LAMP, light=1.0)
        q = m + u * 0.25 * long
        city.put(o, True, q[0], q[1], y + 0.46, (2.2, 0.42, 0.08), u, lin(120, 90, 62), PAINT)
        for s in (-1, 1):
            city.put(o, True, *(q + u * s * 0.9), y + 0.2, (0.08, 0.36, 0.45), u, dark, METAL)


def shapes(city, listed):
    """All that is no building."""
    here = np.array([city.ox, city.oy])
    for k in listed:
        at = np.mean(k["corners"] if "corners" in k else k["line"], 0) - here if "corners" in k or "line" in k else np.array(k["at"], float) - here if "at" in k else (np.array(k["from"]) + np.array(k["to"])) / 2 - here
        o = city.chunk(*at)
        o.road = min(o.road, city.line.distance(Point(at)))
        y = k["base"] if "base" in k else float(city.ground.at(*[np.array([v]) for v in at])[0])
        globals()[k["kind"]](city, o, k, at, y)


def o_look():
    return {"class": "church", "floor": 3.0, "ground": 3.0, "win": (1.0, 1.0), "sill": 0.9, "deep": 0.1, "panes": 1, "seed": 0.3, "made": PLASTER, "second": GREY, "bands": 0, "blinds": 0.0, "lit": 0.0, "warm": 0.0, "margin": 0.5, "pitch": 3.0, "cornice": 0.0}


def biggest(b, kind=None):
    parts = [p for p in b["parts"] if kind is None or p["kind"] == kind] or b["parts"]
    return max(parts, key=lambda p: p["poly"].area)


def along(q):
    c = np.array(q.minimum_rotated_rectangle.exterior.coords)[:4]
    a, d = c[1] - c[0], c[2] - c[1]
    way = a if np.hypot(*a) > np.hypot(*d) else d
    return way / np.hypot(*way), max(np.hypot(*a), np.hypot(*d)), min(np.hypot(*a), np.hypot(*d))


def clock_tower(city, o, b):
    p = biggest(b, "pitched")
    way, *_ = along(p["local"])
    e, n = p["local"].centroid.coords[0]
    y = b["base"] + p["wings"][0]["ridge"] - 1.5
    cream, ochre, dark = lin(236, 226, 184) * BRIGHT, lin(206, 160, 84) * BRIGHT, lin(62, 60, 54)
    put = lambda y, size, colour, what=PAINT: city.put(o, True, e, n, y, size, way, colour, what)
    put(y + 1.6, (5.4, 5.4, 3.2), cream)
    put(y + 3.3, (5.9, 5.9, 0.3), cream * 1.05)
    put(y + 6.2, (4.0, 4.0, 5.8), ochre)
    for s in (-1, 1):
        for t in (-1, 1):
            q = np.array([e, n]) + way * 1.85 * s + np.array([way[1], -way[0]]) * 1.85 * t
            city.put(o, True, q[0], q[1], y + 6.2, (0.75, 0.75, 5.8), way, cream)
    for out in (way, -way, np.array([way[1], -way[0]]), np.array([-way[1], way[0]])):       # the openings and the clocks
        side = np.array([-out[1], out[0]])
        q = np.array([e, n]) + out * 2.02
        city.put(o, True, q[0], q[1], y + 5.2, (1.5, 0.10, 3.0), side, dark * 0.6)
        q = np.array([e, n]) + out * 2.30
        dial(city, o, (q[0], y + 10.3, q[1]), side, out, 0.95)
    put(y + 9.1, (4.7, 4.7, 0.3), cream * 1.05)
    put(y + 10.3, (4.5, 4.5, 2.3), cream)
    put(y + 11.6, (5.0, 5.0, 0.3), cream * 1.05)
    a = np.arctan2(way[1], way[0]) + np.pi / 4
    turned(city, o, e, n, [(y + 11.7, 3.4), (y + 13.0, 2.6), (y + 13.6, 1.2), (y + 13.7, 0.05)], dark, 4, a)
    put(y + 16.5, (0.10, 0.10, 6.0), dark, METAL)


def spire(city, o, b):
    """The tower of an old village church: an upper storey with openings, and a steep eight-sided roof."""
    p = max((p for p in b["parts"]), key=lambda p: p["wings"][0]["ridge"] if p["poly"].area < 130 else 0)
    way, _, wide = along(b["local"])
    e, n = np.array(b["local"].centroid.coords[0]) + way * (along(b["local"])[1] / 2 - 2.6) * (1 if way[1] < 0 else -1)
    y = b["base"]
    stone = lin(204, 196, 178) * BRIGHT
    city.put(o, True, e, n, y + 8.0, (5.0, 5.0, 20.0), way, stone, CONCRETE)
    for h in (9.5, 13.4, 17.9):
        city.put(o, True, e, n, y + h, (5.4, 5.4, 0.25), way, stone * 1.06, CONCRETE)
    for out in (way, -way, np.array([way[1], -way[0]]), np.array([-way[1], way[0]])):
        side = np.array([-out[1], out[0]])
        q = np.array([e, n]) + out * 2.5
        city.put(o, True, q[0], q[1], y + 15.6, (1.1, 0.12, 2.4), side, lin(40, 36, 32))
    a = np.arctan2(way[1], way[0]) + np.pi / 8
    turned(city, o, e, n, [(y + 17.9, 3.6), (y + 19.6, 2.3), (y + 25.5, 0.05)], lin(140, 60, 44) * BRIGHT, 8, a)
    city.put(o, True, e, n, y + 26.4, (0.10, 0.10, 2.2), way, lin(180, 150, 70), METAL)
    city.put(o, True, e, n, y + 26.8, (0.8, 0.10, 0.10), way, lin(180, 150, 70), METAL)


def baroque(city, o, b):
    """The tower of St Jernej: rough stone, bell openings with round heads, and a turned red spire with a lantern."""
    p = max((p for p in b["parts"] if p["poly"].area < 130), key=lambda p: p["wings"][0]["ridge"])
    e, n = p["local"].centroid.coords[0]
    way, L, W = along(p["local"])
    y, r = b["base"], (L + W) / 4 + 0.08
    stone, pale, red = lin(172, 152, 120) * BRIGHT, lin(214, 194, 150) * BRIGHT, lin(158, 50, 38) * BRIGHT
    r_ = dice(b["id"], "stone")
    for i in range(17):                               # courses of rough stone, each a little different
        for s, out in enumerate((way, -way, np.array([way[1], -way[0]]), np.array([-way[1], way[0]]))):
            side = np.array([-out[1], out[0]])
            x = -r
            while x < r - 0.1:
                d = min(float(r_.uniform(0.7, 1.7)), r - x)
                q = np.array([e, n]) + out * r + side * (x + d / 2)
                city.put(o, True, *q, y + 0.5 + i * 1.0, (d - 0.05, float(r_.uniform(0.10, 0.2)), 0.94), side, stone * float(r_.uniform(0.72, 1.2)), CONCRETE)
                x += d
    city.put(o, True, e, n, y + 8.5, (2 * r, 2 * r, 19.0), way, stone * 0.7, CONCRETE)
    for h, d in ((12.6, 0.3), (17.9, 0.7)):
        city.put(o, True, e, n, y + h, (2 * r + d, 2 * r + d, 0.35), way, pale, CONCRETE)
    for out in (way, -way, np.array([way[1], -way[0]]), np.array([-way[1], way[0]])):
        side = np.array([-out[1], out[0]])
        q = np.array([e, n]) + out * (r + 0.1)
        city.put(o, True, *q, y + 15.2, (1.9, 0.16, 3.2), side, pale, CONCRETE)
        city.put(o, True, *(q + out * 0.06), y + 15.0, (1.2, 0.12, 2.4), side, lin(36, 32, 30))
        turned(city, o, *(q + out * 0.02), [(y + 16.0, 0.62), (y + 16.5, 0.45), (y + 16.75, 0.05)], lin(36, 32, 30), 8)
    a = np.arctan2(way[1], way[0]) + np.pi / 8
    turned(city, o, e, n, [(y + 18.0, r * 1.25), (y + 18.9, r * 1.12), (y + 20.2, r * 0.72), (y + 21.0, r * 0.46), (y + 21.3, r * 0.44)], red, 8, a)
    turned(city, o, e, n, [(y + 21.3, r * 0.34), (y + 22.9, r * 0.34)], pale * 0.6, 8, a)
    turned(city, o, e, n, [(y + 22.9, r * 0.52), (y + 23.5, r * 0.55), (y + 24.3, r * 0.34), (y + 25.0, r * 0.17), (y + 27.6, 0.05)], red, 8, a)
    turned(city, o, e, n, [(y + 27.4, 0.05), (y + 27.7, 0.28), (y + 28.0, 0.05)], lin(190, 160, 80), 8)
    city.put(o, True, e, n, y + 28.6, (0.08, 0.08, 1.4), way, lin(180, 150, 70), METAL)
    city.put(o, True, e, n, y + 28.8, (0.7, 0.08, 0.08), way, lin(180, 150, 70), METAL)


def cowls(city, o, b):
    """The two white ventilators of a malt house, and its long slated roof."""
    way, L, W = along(b["local"])
    c = np.array(b["local"].centroid.coords[0])
    y = b["base"] + 21.0
    white, slate = lin(226, 226, 222) * BRIGHT, lin(86, 88, 90)
    for s in (-0.10, 0.12):
        e, n = c + way * L * s
        turned(city, o, e, n, [(y - 1, 2.0), (y + 0.8, 1.9), (y + 1.6, 1.5), (y + 7.6, 1.45), (y + 7.7, 1.75), (y + 8.0, 1.75), (y + 8.1, 0.9), (y + 9.6, 1.5), (y + 10.0, 0.05)], white)
        turned(city, o, e, n, [(y + 8.05, 1.0), (y + 9.7, 1.65), (y + 10.1, 0.06)], lin(60, 62, 64))


def arches(city, o, b):
    """Round glazed dormers along the eaves."""
    p = biggest(b, "pitched")
    way, L, W = along(b["local"])
    c = np.array(b["local"].centroid.coords[0])
    out = np.array([way[1], -way[0]])
    dark, glass = lin(56, 54, 52), lin(120, 134, 140)
    eave = min(w["ridge"] - w["pitch"] * W / 2 for w in p["wings"])
    each, back = b["own"].get("dormers", (7.5, 0.9))
    n = max(int(L / each), 1)
    k = dict(o_look(), wall=dark, frame=dark, roof=dark)
    k["roof_cover"] = SEAMED
    row, *_ = city.row(k, 3.0, 1)
    y = b["base"] + max(eave, 0) + 0.3
    for face in (1, -1):
        for i in range(n):
            at = c + way * ((i + 0.5) / n - 0.5) * L + out * face * (W / 2 - back)
            r = 1.75
            a = np.linspace(0, np.pi, 11)
            pts = np.column_stack([np.cos(a) * r, np.sin(a) * r])
            w3 = lambda s, t, d: (at[0] + way[0] * s - out[0] * face * d, y + t, -(at[1] + way[1] * s - out[1] * face * d))
            nn = np.array([out[0] * face, 0.0, -out[1] * face])
            for (s0, t0), (s1, t1) in zip(pts[:-1], pts[1:]):
                v = np.array([w3(s0, t0, -0.15), w3(s1, t1, -0.15), w3(s1, t1, 3.6), w3(s0, t0, 3.6)])
                up = np.array([way[0] * (s0 + s1), 0, -way[1] * (s0 + s1)]) / (2 * r) + np.array([0, (t0 + t1) / (2 * r), 0])
                up /= np.linalg.norm(up)
                tri = np.array([[0, 1, 2], [0, 2, 3]])
                if np.cross(v[1] - v[0], v[2] - v[0]) @ up > 0:
                    tri = tri[:, ::-1]
                o.add(v, np.tile(up, (4, 1)), np.array([(0, 0), (0.5, 0), (0.5, 3), (0, 3)], float), np.zeros((4, 2)), np.tile([row, 0, -2.0, 0], (4, 1)), tri)
            # the pane, as a fan
            v = np.array([w3(0, 0, 0)] + [w3(s, t, 0) for s, t in pts])
            tri = np.array([[0, j, j + 1] for j in range(1, len(pts))])
            if np.cross(v[1] - v[0], v[2] - v[0]) @ nn > 0:
                tri = tri[:, ::-1]
            o.add(v, np.tile(nn, (len(v), 1)), np.vstack([[0, 0], pts]) + 40.0, np.zeros((len(v), 2)), np.tile([row, 0, -3.0, 0], (len(v), 1)), tri)


MATERIALS = {"paint": PAINT, "metal": METAL, "glass": GLASS, "concrete": CONCRETE, "bars": BARS, "front": DARK_GLASS, "cloth": CLOTH, "lamp": LAMP}
BY_HAND = 65536         # added to a wall's pattern: its openings are where and as large as the table says, see city.gdshader


def face(city, o, b, f):
    """One side of a building made by hand after pictures of the real one, "faces" in city.json. "from" and "to" are its ends
    on the map, the left one first as one stands before it; everything on it is in metres from there and from the ground.
      "areas": [[from, to, foot, top, colour], ...] (a top of 99: up to the roof) and "openings": [{"u": middle, "y": foot, "w", "h", "kind": window, shop or door,
          "down": how far the blind is let down, "panes", "barred"}]: they replace the wall the generator would make;
      "sheets": [[from, to, foot, top, out at the foot, out at the top, colour, made of]]: slabs that may lean;
      "boxes": [[from, to, foot, top, from out, to out, colour, material, light at night]];
      "bars": [[x, y, x, y, thick, from out, to out, colour]]: straight pieces at any slope;
      "signs": [[picture, middle, height of the middle, wide, high, out, light, cut out]], see sign_art.py;
      "round": [[middle, out, metres across, foot, top, colour]]: round columns; they stop a car;
      "solid": [[from, to, from out, to out]]: what stands before the wall and stops a car, 3 m high."""
    here = np.array([city.ox, city.oy])
    a, d = np.array(f["from"], float) - here, np.array(f["to"], float) - here
    L = float(np.hypot(*(d - a)))
    u = (d - a) / L
    w = np.array([u[1], -u[0]])
    m = a + u * L / 2 + w * 1.0
    y0 = float(city.ground.at(*[np.array([v]) for v in m])[0]) if "base" not in f else b["base"] + f["base"]
    at = lambda s, out=0.0: a + u * s + w * out
    nn = np.array([w[0], 0.0, -w[1]])
    big = b["off"] < 140
    if "areas" in f:
        f = dict(f, areas=[v if v[3] < 90 else [*v[:3], b["base"] + wall_height(b, m - w * 1.3) - y0, v[4]] for v in f["areas"]])
        openings(city, o, b, f, at, nn, y0, a, u, w)
    from build_city import quad
    for s0, s1, h0, h1, d0, d1, colour, made in f.get("sheets", []):
        k = dict(o_look(), wall=lin(*colour) * BRIGHT, made={"sheet": SHEET, "plaster": PLASTER, "concrete": PANELS, "wood": WOOD, "milky": CURTAIN}[made])
        k["second"] = k["wall"]
        k.update({"roof": k["wall"], "roof_cover": FELT, "frame": k["wall"]})
        row, *_ = city.row(k, 3.0, 1)
        lean = np.array([w[0] * (h1 - h0), d0 - d1, -w[1] * (h1 - h0)])
        p = [at(s0, d0), at(s1, d0), at(s1, d1), at(s0, d1)]
        y = [y0 + h0, y0 + h0, y0 + h1, y0 + h1]
        quad(o, [(q[0], v, -q[1]) for q, v in zip(p, y)], lean / np.linalg.norm(lean), [(s0, h0), (s1, h0), (s1, h1), (s0, h1)], [(h1 + 3.0, 4.9)] * 4, np.array([row, BY_HAND, 0, 0.0]))
    for s0, s1, h0, h1, d0, d1, colour, what, *light in f.get("boxes", []):
        q = at((s0 + s1) / 2, (d0 + d1) / 2)
        small = max(s1 - s0, h1 - h0) < 0.9
        city.put(o, big and not small, q[0], q[1], y0 + (h0 + h1) / 2, (s1 - s0, abs(d1 - d0), h1 - h0), u, lin(*colour) * (BRIGHT if what in ("paint", "concrete") else 1.0), MATERIALS[what], 0.4, light[0] if light else 0.0)
    for s0, d0, across, h0, h1, colour in f.get("round", []):
        q = at(s0, d0)
        turned(city, o, q[0], q[1], [(y0 + h0 - 0.4, across / 2), (y0 + h1, across / 2)], lin(*colour) * BRIGHT, 16)
        wall_of(o, q[0], q[1], y0 - 0.5, y0 + 3.0, across / 2, 6)
    for s0, s1, d0, d1 in f.get("solid", []):
        q = [at(s0, d0), at(s0, d1), at(s1, d1), at(s1, d0)]
        for p, t in zip(q, q[1:] + q[:1]):
            v = [(p[0], y0 - 0.5, -p[1]), (t[0], y0 - 0.5, -t[1]), (t[0], y0 + 3.0, -t[1]), (p[0], y0 + 3.0, -p[1])]
            o.solid += [v[0], v[2], v[1], v[0], v[3], v[2]]
    for x0, h0, x1, h1, thick, d0, d1, colour in f.get("bars", []):
        q = at((x0 + x1) / 2, (d0 + d1) / 2)
        bar(city, o, True, (q[0], y0 + (h0 + h1) / 2, q[1]), u, w, np.hypot(x1 - x0, h1 - h0) + thick * 0.8, thick, d1 - d0, np.arctan2(h1 - h0, x1 - x0), lin(*colour) * BRIGHT, PAINT)
    import signs
    for pic, s, h, wide, high, out, *more in f.get("signs", []):
        signs.hang(city, o, pic, at(s), y0 + h, u, wide, high, 0.12 if not (more[1:] and more[1]) else 0.06, more[0] if more else 1.0, more[1] if more[1:] else 0.0, out)


def openings(city, o, b, f, at, nn, y0, a, u, w):
    """The wall of a face made by hand, cut into upright pieces with one opening each, all drawn by the shader of the other walls."""
    from build_city import quad
    base = b["look"]
    top = max(v[3] for v in f["areas"])
    r = dice(b["id"], "openings")
    for s0, s1, h0, h1, colour in f["areas"]:
        wall = np.clip(lin(*colour), 0.02, 0.74) * BRIGHT
        k = dict(base, wall=wall, second=wall * 0.9, bands=0, made=PLASTER, margin=0.0, deep=0.16, cornice=0.0, blinds=0.0, seed=0.31, frame=FRAME_WHITE.copy(), roof=wall, roof_cover=FELT)
        k["class"] = "hall"                             # storeys as told, not fitted to the height
        ground = h0 < 1.0
        k["ground"], k["floor"] = (h1, h1) if ground else (h0, h1 - h0 + 2.5)

        def piece(x0, x1, q=None):
            t = dict(k)
            kind, n = AS_ABOVE, 0
            if q is not None:
                n = 1
                kind = {"window": AS_ABOVE, "shop": SHOP, "door": AS_ABOVE}[q["kind"]]
                t.update(win=(q["w"], q["h"]), sill=q["y"] - (0.0 if ground else h0), panes=q.get("panes", 2), blinds=1.0 + q["down"] if "down" in q else 0.0, seed=0.31, lit=q.get("lit", 0.45))
            row, *_ = city.row(t, top, 1)
            door = 0 if q is not None and q["kind"] == "door" else 63
            mark = np.array([row, BY_HAND, n + 16384 * kind + 131072 * door, 0.0])
            foot = -2.2 if ground else h0
            p, d = at(x0), at(x1)
            quad(o, [(p[0], y0 + foot, -p[1]), (d[0], y0 + foot, -d[1]), (d[0], y0 + h1, -d[1]), (p[0], y0 + h1, -p[1])], nn,
                 [(x0, foot), (x1, foot), (x1, h1), (x0, h1)], [(top + 0.3, x0 + x1)] * 4 if n else [(top + 0.3, 4.9)] * 4, mark)
            if n:
                city.table[row][6, 2] = x0              # where its one bay begins

        x = s0
        for q in sorted((q for q in f["openings"] if s0 < q["u"] < s1 and h0 <= q["y"] < h1), key=lambda q: q["u"]):
            l, m = q["u"] - q["w"] / 2 - 0.25, q["u"] + q["w"] / 2 + 0.25
            if l > x:
                piece(x, l)
            piece(max(l, x), m, q)
            x = m
            n3 = at(q["u"], 0.05)
            if q["kind"] != "door":
                city.put(o, False, n3[0], n3[1], y0 + q["y"] - 0.03, (q["w"] + 0.16, 0.16, 0.05), u, FRAME_WHITE * 0.8, CONCRETE)
            if "down" in q:                             # the white box the blind rolls into
                city.put(o, False, n3[0], n3[1], y0 + q["y"] + q["h"] - 0.02, (q["w"] + 0.06, 0.12, 0.20), u, FRAME_WHITE * 0.95, PAINT)
            if q.get("barred"):
                g = at(q["u"], 0.14)
                for i in range(7):
                    city.put(o, False, *at(q["u"] + (i / 6 - 0.5) * q["w"] * 1.08, 0.14), y0 + q["y"] + q["h"] / 2, (0.025, 0.025, q["h"] + 0.24), u, lin(96, 96, 92), METAL)
                for i in range(4):
                    city.put(o, False, g[0], g[1], y0 + q["y"] - 0.05 + i / 3 * (q["h"] + 0.1), (q["w"] * 1.12, 0.03, 0.03), u, lin(96, 96, 92), METAL)
        if s1 > x:
            piece(x, s1)


def fittings(city, o, b):
    """What sits on a tiled roof: rows of snow guards and a rail along the eaves, and short metal vents. "fittings" in city.json:
    {"side": 1 or -1 of the first ridge, "vents": [[along the ridge, down from it], ...]}."""
    k = b["own"]["fittings"]
    here = np.array([city.ox, city.oy])
    r = b["own"]["parts"][0]["ridges"][0]
    a, d = np.array(r["from"], float) - here, np.array(r["to"], float) - here
    L = float(np.hypot(*(d - a)))
    u = (d - a) / L
    v = np.array([u[1], -u[0]]) * k["side"]
    zinc = lin(176, 178, 178)
    z = lambda down: b["base"] + r["high"] - r["pitch"] * down + 0.10
    half = r["wide"] / 2
    lean = -np.arctan(r["pitch"]) * k["side"]
    for row, down in enumerate(np.arange(1.0, half + 0.2, 0.95)):
        for s in np.arange(0.5 + 0.35 * (row % 2), L - 0.3, 0.7):
            q = a + u * s + v * down
            city.put(o, False, q[0], q[1], z(down) + 0.05, (0.035, 0.12, 0.07), u, zinc, METAL)
    for up in (0.10, 0.22):
        q = a + u * L / 2 + v * (half + 0.12)
        city.put(o, False, q[0], q[1], z(half + 0.12) + up, (L, 0.035, 0.035), u, zinc, METAL)
    for s in np.arange(0.6, L, 1.6):
        q = a + u * s + v * (half + 0.12)
        city.put(o, False, q[0], q[1], z(half + 0.12) + 0.12, (0.03, 0.05, 0.28), u, zinc, METAL)
    for s, down in k["vents"]:
        q = a + u * s + v * down
        city.put(o, True, q[0], q[1], z(down) + 0.35, (0.16, 0.16, 0.95), u, zinc, METAL)
        city.put(o, True, q[0], q[1], z(down) + 0.86, (0.26, 0.26, 0.07), u, zinc * 0.9, METAL)


def tank(city, o, b):
    """The white heat store of the power station: blue bands round it, an orange mark towards the town, a rail on top."""
    e, n = b["local"].centroid.coords[0]
    r = float(np.sqrt(b["local"].area / np.pi)) + 0.15
    y, high = b["base"], max(p["wings"][0]["ridge"] for p in b["parts"])
    white, blue = lin(226, 228, 228) * BRIGHT, lin(38, 92, 186) * BRIGHT
    turned(city, o, e, n, [(y - 1.0, r), (y + high + 0.1, r)], white, 40)
    for t0, t1 in ((4.8, 8.0), (20.2, 23.4)):
        turned(city, o, e, n, [(y + high - t1, r + 0.05), (y + high - t0, r + 0.05)], blue, 40)
    turned(city, o, e, n, [(y + high - 0.6, r + 0.1), (y + high - 0.5, r + 0.7), (y + high - 0.4, r + 0.7), (y + high - 0.3, r + 0.1)], lin(150, 152, 152), 40)
    for i in range(40):
        t = i * np.pi / 20
        city.put(o, True, e + np.cos(t) * (r + 0.6), n + np.sin(t) * (r + 0.6), y + high + 0.2, (0.08, 0.08, 1.2), (1.0, 0.0), lin(150, 152, 152), METAL)
    import signs
    look = np.arctan2(*(np.array(b["own"]["towards"], float) - [city.ox, city.oy] - [e, n])[::-1])

    def round_it(pic, turn, mid, wide, tall, pieces):
        """A picture laid round the tank in upright strips."""
        for i in range(pieces):
            s = ((i + 0.5) / pieces - 0.5) * wide
            t = look + turn + s / r                  # as one stands before it, further right is further round against the clock
            out = np.array([np.cos(t), np.sin(t)])
            way = np.array([-out[1], out[0]])
            signs.hang(city, o, pic, np.array([e, n]) + out * (r + 0.03), y + high - mid, way, wide / pieces + 0.02, tall, 0.08, 0.0, 1.0, 0.0, (i / pieces, (i + 1) / pieces))
    round_it(["tank_mark"], 0.02, 14.0, 9.2, 9.2, 11)
    round_it(["chip", [60, 120, 200], [0.0, 0.0], [1.0, 0.1], [0.9, 1.0]], -0.48, 10.0, 1.9, 1.9, 2)
    round_it(["chip", [244, 208, 120], [0.8, 0.0], [1.0, 1.0], [0.0, 0.9]], -0.04, 5.9, 2.1, 1.7, 2)
    round_it(["chip", [120, 170, 120], [0.2, 0.0], [1.0, 0.8], [0.0, 1.0]], 0.30, 8.2, 1.8, 1.5, 2)
    round_it(["chip", [70, 130, 206], [0.8, 0.0], [1.0, 1.0], [0.0, 0.9]], -0.85, 16.0, 1.5, 2.0, 2)


def tower(city, o, k, at, y):
    """A tall mast with a three-sided picture on top, as big stores by the ring road have. "picture": see sign_art.py."""
    import signs
    from build_city import quad
    high, w, h = k["high"], k["wide"], k["tall"]
    dark = lin(*k.get("colour", (0, 81, 186))) * BRIGHT
    near = np.array(city.line.interpolate(city.line.project(Point(at))).coords[0]) - at
    first = np.arctan2(near[1], near[0])
    r = w / (2 * np.sqrt(3))                          # from the middle to a side
    foot = [(at[0] + a, y + 0.06, -at[1] - c) for a, c in ((-4, -4), (4, -4), (4, 4), (-4, 4))]       # the slab it stands on
    quad(o, foot, np.array([0.0, 1.0, 0.0]), [(0, 0), (8, 0), (8, 8), (0, 8)], np.zeros((4, 2)), np.array([0, 0, -2.0, 0]))
    for i in range(3):
        a = first + i * 2 * np.pi / 3
        out = np.array([np.cos(a), np.sin(a)])
        way = np.array([-out[1], out[0]])
        signs.hang(city, o, k["picture"], at + out * r, y + high - h / 2, way, w, h, 0.3, 1.0)
        c = at + np.array([np.cos(a + np.pi / 3), np.sin(a + np.pi / 3)]) * r * 1.1
        city.put(o, True, c[0], c[1], y + (high - h) / 2, (0.9, 0.9, high - h + 1.0), way, dark, METAL)
        for t in np.arange(6.0, high - h, 6.0):       # struts between its three legs
            q = at + out * r * 0.55
            city.put(o, True, q[0], q[1], y + t, (w * 0.55, 0.3, 0.3), way, dark, METAL)
        wall_of(o, c[0], c[1], y - 1, y + 8, 0.6, 4)
