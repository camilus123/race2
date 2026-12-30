"""What makes a known building known: a clock tower, a spire, cowls on a malt house, round dormers. Named by "extra" in
city.json; each one is made of boxes and turned shapes on top of the building's own walls and roofs."""
from facade import *
import numpy as np
from shapely.geometry import Point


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
        city.put(o, True, q[0], q[1], y + 10.3, (2.0, 0.12, 2.0), side, lin(236, 234, 222), SIGN, light=0.8, picture=-1.0)
        for tall, turn in ((0.8, 0.0), (0.6, 1.0)):
            q2 = q + out * 0.08 + side * 0.3 * turn
            city.put(o, True, q2[0], q2[1], y + 10.3 + (tall / 2 if not turn else 0), (0.09 if not turn else tall, 0.04, tall if not turn else 0.09), side, dark * 0.3)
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
    n = max(int(L / 7.5), 1)
    k = dict(o_look(), wall=dark, frame=dark, roof=dark)
    k["roof_cover"] = SEAMED
    row, *_ = city.row(k, 3.0, 1)
    y = b["base"] + max(eave, 0) + 0.3
    for face in (1, -1):
        for i in range(n):
            at = c + way * ((i + 0.5) / n - 0.5) * L + out * face * (W / 2 - 0.9)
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
