"""The shape of every building: parts of different height, and the roof of each, measured from the laser scan.

    python tools/trackbuilder/ljubljana/roofs.py        (after buildings.py; build_city.py runs it when needed)

An outline is cut into parts where the scan shows a step in height, along the building's own directions. A part is
flat, or it is covered by wings: rectangles with a gabled or hipped roof each, whose slopes, ridge and hips are fitted
to the scan. The roof is the highest of its wings, which gives valleys where they meet. What stands above the fitted
roof is kept as a chimney, a dormer or a plant room, at its place.
Near the drive, where that is still far from the scan, halved() looks for better cuts, mended() joins halves of a gable
again and crossed() adds a gable across; the one that tells the scan best is kept.
Within NEAR metres broken() then counts the upright breaks a roof has: halves of gables, steps inside a roof, high sides
standing free. The outline and the scan lie one to three metres apart, so a roof true to the scan is often cut in the
wrong place. ordinary() gives such a house a plain gabled or hipped roof true to its outline, with the scan's height and
pitch, when that costs less. "keep" in city.json leaves a house as measured. Measuring takes about twelve minutes.
Writes city_shapes.pkl: for the next step only."""
from common import *
import collections, json, pickle
from multiprocessing import Pool
import numpy as np
import shapely
from shapely.geometry import LineString, MultiPolygon, Point, Polygon, box, shape
from shapely.ops import split as cut
from buildings import SCAN_YEAR, Scan, cells, load

STEP = 1.7            # metres a roof has to jump to be cut there
WHOLE = 5.0           # what a square metre of upright break counts against a square metre one metre off the scan
TOWER = 24.0          # metres above which a house has no tiled roof
NEAR = 130.0          # metres from the drive within which such breaks are looked for
SCAN = None


def pieces(g, least=1.0):
    return [p for p in getattr(g, "geoms", [g]) if p.geom_type == "Polygon" and p.area > least]


def ring(p):
    return np.array(p.exterior.coords)[:-1]


def heading(p):
    """The direction most of the outline's length runs in, up to a quarter turn."""
    c = np.array(p.exterior.coords)
    d = np.diff(c, axis=0)
    n = np.hypot(d[:, 0], d[:, 1])
    a = np.arctan2(d[:, 1], d[:, 0])
    best, most = 0.0, -1.0
    for t in a[np.argsort(-n)[:8]]:
        w = (n * (np.abs(np.sin(2 * (a - t))) < 0.12)).sum()
        if w > most * 1.02:
            best, most = t, w
    near = np.abs(np.sin(2 * (a - best))) < 0.12
    off = np.angle(np.exp(4j * (a - best))) / 4
    best += (off * n * near).sum() / max((n * near).sum(), 1e-6)
    return best


class Frame:
    def __init__(self, o, a):
        self.o, self.u, self.v = np.asarray(o, float), np.array([np.cos(a), np.sin(a)]), np.array([-np.sin(a), np.cos(a)])

    def to(self, q):
        q = np.asarray(q) - self.o
        return np.stack([q @ self.u, q @ self.v], -1)

    def back(self, q):
        q = np.asarray(q)
        return self.o + q[..., :1] * self.u + q[..., 1:2] * self.v


def steps(p, fr, xy, z):
    """Straight cuts of a part along its own directions, the best first."""
    q = fr.to(xy)
    c = fr.to(ring(p))
    found = []
    grid = {}
    for (a, b), h in zip(np.round(q).astype(int), z):
        grid[a, b] = max(h, grid.get((a, b), -1e9))
    keys = np.array(list(grid))
    vals = np.array(list(grid.values()))
    a0 = keys.min(0) - 5
    m = np.full(keys.max(0) - a0 + 6, np.nan)
    m[tuple((keys - a0).T)] = vals
    for axis in (0, 1):
        g = m if axis == 0 else m.T
        if g.shape[0] < 14:
            continue
        # The jump between two rows three apart, less what the slopes on both sides explain.
        lo, hi = g[2:-4], g[5:-1]            # rows k+2 and k+5
        sl, sr = (g[2:-4] - g[:-6]) / 2, (g[6:] - g[4:-2]) / 2
        sl, sr = np.nan_to_num(sl), np.nan_to_num(sr)
        jump = hi - lo - 1.5 * np.clip(sl, -1.2, 1.2) - 1.5 * np.clip(sr, -1.2, 1.2)
        on = np.isfinite(jump) & (np.abs(jump) > STEP)
        have = np.isfinite(jump).sum(1)
        length = on.sum(1)
        with np.errstate(all="ignore"):
            total = np.nansum(np.where(on, np.minimum(np.abs(jump), 12), 0), 1)
        ok = (length >= 5) & (length >= 0.22 * have)
        total = np.where(ok, total, 0)
        for _ in range(4):
            k = int(total.argmax())
            if total[k] <= 0:
                break
            near = total[max(k - 2, 0):k + 3]
            at = (np.arange(max(k - 2, 0), max(k - 2, 0) + len(near)) * near).sum() / near.sum()
            t = at + 3.5 + a0[axis]
            at_corner = c[:, axis][np.abs(c[:, axis] - t) < 1.6]
            if len(at_corner):
                t = at_corner[np.abs(at_corner - t).argmin()]
            found.append((total[k], axis, t))
            total[max(k - 3, 0):k + 4] = 0
    return sorted(found, reverse=True)


def scanned(x, y):
    """Heights of a part's square metres. Single gaps in the scan take the height around them, wide ones are open ground: 0 with a True beside it."""
    z = SCAN.at(x, y)[1]
    gap = ~np.isfinite(z)
    if gap.any() and not gap.all():
        from scipy.spatial import cKDTree
        d, i = cKDTree(np.column_stack([x, y])[~gap]).query(np.column_stack([x, y])[gap])
        z[gap] = np.where(d < 2.3, z[~gap][i], np.nan)
    return z, ~np.isfinite(z)


def parts_of(p, fr, base, depth=0):
    """Cuts a part again and again until no steps are left."""
    if p.area < 45 or depth > 7:
        return [p]
    x, y = cells(p)
    z, open_ground = scanned(x, y)
    if len(z) < 30 or open_ground.mean() > 0.93:
        return [p]
    z = np.where(open_ground, base, z)
    r = 1000.0
    for _, axis, s in steps(p, fr, np.column_stack([x, y]), z):
        ends = [[s, -r], [s, r]] if axis == 0 else [[-r, s], [r, s]]
        try:
            got = [g for g in cut(p, LineString(fr.back(np.array(ends)))).geoms if g.geom_type == "Polygon"]
        except Exception:
            continue
        slivers = [g for g in got if g.area < 9 or g.buffer(-1.1).is_empty]
        if len(got) < 2 or len(slivers) == len(got) or sum(g.area for g in slivers) > 6 or len(got) - len(slivers) < 2:
            continue
        for g in slivers:                       # crumbs beside a corner go to their neighbour
            i = max((i for i, o in enumerate(got) if o not in slivers), key=lambda i: got[i].buffer(0.05).intersection(g).area)
            u = got[i].buffer(0.01, join_style="mitre").union(g.buffer(0.01, join_style="mitre"))
            if u.geom_type == "Polygon":
                got[i] = u
        return [q for g in got if g not in slivers for q in parts_of(g, fr, base, depth + 1)]
    return [p]


def rectangles(p, fr):
    """Rectangles along the part's directions that cover it, largest first, at most four."""
    c = fr.to(ring(p))
    lines = []
    for k in (0, 1):
        v = np.sort(c[:, k])
        keep = [v[0]]
        for q in v[1:]:
            if q - keep[-1] > 1.3:
                keep.append(q)
        keep[-1] = v[-1] if len(keep) > 1 else keep[-1]
        if len(keep) > 14:
            keep = list(np.linspace(v[0], v[-1], 12))
        lines.append(keep)
    us, vs = lines
    if len(us) < 2 or len(vs) < 2:
        return []
    q = Polygon(c)
    inside = np.zeros((len(us) - 1, len(vs) - 1))
    size = np.outer(np.diff(us), np.diff(vs))
    for i in range(len(us) - 1):
        for j in range(len(vs) - 1):
            inside[i, j] = q.intersection(box(us[i], vs[j], us[i + 1], vs[j + 1])).area
    left = inside.copy()
    out = []
    while len(out) < 4 and left.sum() > max(0.06 * p.area, 6):
        best, most = None, 0
        for i in range(len(us) - 1):
            for i2 in range(i + 1, len(us)):
                for j in range(len(vs) - 1):
                    for j2 in range(j + 1, len(vs)):
                        a = size[i:i2, j:j2].sum()
                        if inside[i:i2, j:j2].sum() < 0.88 * a:
                            continue
                        w = left[i:i2, j:j2].sum() + 0.02 * a
                        if w > most:
                            best, most = (i, i2, j, j2), w
        if best is None or left[best[0]:best[1], best[2]:best[3]].sum() < 2.0:
            break
        i, i2, j, j2 = best
        if min(us[i2] - us[i], vs[j2] - vs[j]) < 2.5 and out:
            left[i:i2, j:j2] = 0
            continue
        left[i:i2, j:j2] = 0
        out.append((us[i], vs[j], us[i2], vs[j2]))
    return out


def trimmed(r):
    r = np.sort(np.abs(r))
    r = r[:max(int(len(r) * 0.88), 1)]
    return float(np.sqrt((r ** 2).mean()))


def solve(a, z):
    w = np.ones(len(z))
    s = None
    for _ in range(4):
        s = np.linalg.lstsq(a * w[:, None], z * w, rcond=None)[0]
        r = np.abs(a @ s - z)
        w = 1.0 / np.maximum(r, 0.15) ** 0.5
    return s


def wing(rect, q, z):
    """The gabled or hipped roof that fits best over one rectangle. Planes are (a, b, c): z = a u + b v + c."""
    u0, v0, u1, v1 = rect
    best = None
    for along in (0, 1):
        lo, hi, e0, e1 = (v0, v1, u0, u1) if along == 0 else (u0, u1, v0, v1)
        t, e = (q[:, 1], q[:, 0]) if along == 0 else (q[:, 0], q[:, 1])
        w = hi - lo
        if w < 3.0 or w > 45:
            continue
        for share in (0.5, 0.42, 0.58, 0.33, 0.67):
            m = lo + w * share
            mid = (e > e0 + w * 0.35) & (e < e1 - w * 0.35)
            if mid.sum() < 12:
                mid = np.ones(len(e), bool)
            s = solve(np.column_stack([np.ones(mid.sum()), np.minimum(t[mid] - m, 0), -np.maximum(t[mid] - m, 0)]), z[mid])
            top, s1, s2 = s
            if s1 < 0.12 or s2 < 0.12 or s1 > 2.2 or s2 > 2.2:
                continue
            model = top + s1 * np.minimum(t - m, 0) - s2 * np.maximum(t - m, 0)
            hips = [0.0, 0.0]
            for k in (0, 1):
                d = e - e0 if k == 0 else e1 - e
                near = d < w * 0.9
                if near.sum() < 6:
                    continue
                low = top - max(s1 * (m - lo), s2 * (hi - m))
                now = trimmed(z[near] - model[near])
                for run in (0.3, 0.5, 0.75):
                    if run * w > (e1 - e0) * 0.56:
                        continue
                    h = np.minimum(model, low + (top - low) * d / (run * w))
                    r = trimmed(z[near] - h[near])
                    if r < now * 0.80 - 0.02:
                        now, hips[k] = r, run * w
            low = top - max(s1 * (m - lo), s2 * (hi - m))
            for k in (0, 1):
                if hips[k]:
                    d = e - e0 if k == 0 else e1 - e
                    model = np.minimum(model, low + (top - low) * d / hips[k])
            r = trimmed(z - model) + (0.0 if share == 0.5 else 0.03)
            if best is None or r < best[0]:
                best = (r, along, m, top, s1, s2, low, hips)
    if best is None:
        return None
    r, along, m, top, s1, s2, low, hips = best
    e0, e1 = (u0, u1) if along == 0 else (v0, v1)
    planes = [(0, s1, top - s1 * m), (0, -s2, top + s2 * m)]
    if hips[0]:
        g = (top - low) / hips[0]
        planes.append((g, 0, low - g * e0))
    if hips[1]:
        g = (top - low) / hips[1]
        planes.append((-g, 0, low + g * e1))
    if along == 1:
        planes = [(b, a, c) for a, b, c in planes]
    return {"rect": rect, "planes": planes, "miss": r, "ridge": top, "along": along, "pitch": (s1 + s2) / 2, "hips": sum(h > 0 for h in hips)}


def height(wings, q):
    """The highest wing at each place, a wing being the lowest of its planes; and which plane that is."""
    z = np.full(len(q), -np.inf)
    for w in wings:
        u0, v0, u1, v1 = w["rect"]
        inside = (q[:, 0] > u0 - 0.8) & (q[:, 0] < u1 + 0.8) & (q[:, 1] > v0 - 0.8) & (q[:, 1] < v1 + 0.8)
        h = np.min([a * q[:, 0] + b * q[:, 1] + c for a, b, c in w["planes"]], 0)
        z = np.where(inside, np.maximum(z, h), z)
    return z


def halfplane(a, b, c, size=400.0):
    """Where a u + b v + c >= 0, as a large polygon."""
    n = np.hypot(a, b)
    if n < 1e-9:
        return box(-size, -size, size, size) if c >= -1e-9 else Polygon()
    d = np.array([a, b]) / n
    o = -d * (c / n)
    t = np.array([-d[1], d[0]])
    return Polygon([o - t * size, o + t * size, o + t * size + d * size, o - t * size + d * size])


def faces(p, wings, grow):
    """The part's roof as polygons with a plane each, in the part's frame. grow: how far the wings reach beyond their rectangle."""
    regions = []
    for w in wings:
        u0, v0, u1, v1 = w["rect"]
        r = box(u0 - grow, v0 - grow, u1 + grow, v1 + grow)
        own = []
        for i, a in enumerate(w["planes"]):
            f = r
            for j, b in enumerate(w["planes"]):
                if i != j:
                    f = f.intersection(halfplane(b[0] - a[0], b[1] - a[1], b[2] - a[2]))
            own.append((f, a))
        regions.append((r, own))
    out = []
    for i, (r, own) in enumerate(regions):
        for f, a in own:
            for j, (r2, _) in enumerate(regions):
                if i == j or f.is_empty:
                    continue
                over = r2
                for b in wings[j]["planes"]:
                    over = over.intersection(halfplane(b[0] - a[0], b[1] - a[1], b[2] - a[2] - (1e-4 if j > i else 0)))
                f = f.difference(over)
            f = f.intersection(p)
            for g in pieces(f, 0.02):
                out.append((g, a))
    rest = p.difference(shapely.union_all([f for f, _ in out]).buffer(0.01)) if out else p
    for g in pieces(rest, 0.3):              # what no wing covers takes the plane of the nearest one
        c = np.array([g.representative_point().coords[0]])
        w = min(wings, key=lambda w: box(*w["rect"]).distance(g))
        a = min(w["planes"], key=lambda a: a[0] * c[0, 0] + a[1] * c[0, 1] + a[2])
        out.append((g, a))
    return out


def extras(p, fr, x, y, over, flat, slope_z):
    """What stands above the fitted roof: [middle u, v, half sizes, height above the roof]"""
    from scipy import ndimage
    if len(x) < 4:
        return []
    xi, yi = np.floor(x).astype(int), np.floor(y).astype(int)
    g = np.zeros((xi.max() - xi.min() + 3, yi.max() - yi.min() + 3))
    g[xi - xi.min() + 1, yi - yi.min() + 1] = over
    n, k = ndimage.label(g > (0.7 if flat else 0.55), structure=np.ones((3, 3)))
    out = []
    for i in range(1, k + 1):
        a, b = np.where(n == i)
        h = g[a, b]
        if len(a) > 0.45 * len(x) or (len(a) == 1 and h.max() < 0.8):
            continue
        q = fr.to(np.column_stack([a + xi.min() - 0.5, b + yi.min() - 0.5]))
        lo, hi = q.min(0) - 0.35, q.max(0) + 0.35
        mid = (lo + hi) / 2
        half = np.maximum((hi - lo) / 2, 0.3)
        fill = len(a) / max((hi - lo).prod(), 1)
        out.append([float(mid[0]), float(mid[1]), float(half[0]), float(half[1]), float(np.percentile(h, 80)), len(a), float(fill)])
    out.sort(key=lambda e: -e[5])
    return out[:14]


def roof(p, fr, b, base):
    """Finds the roof of one part. base: the building's ground. Returns the part."""
    inner = p.buffer(-0.7)
    x, y = cells(inner if not inner.is_empty and inner.area > 6 else p)
    z = scanned(x, y)[0] - base if len(x) else np.zeros(0)
    has = np.isfinite(z) & (z > 1.6)
    part = {"poly": p, "scan": bool(len(x) and has.mean() > 0.4 and not b["outdated"])}
    small = b["area"] < 330 and (b["floors"] or 2) <= 3
    q = fr.to(np.column_stack([x, y])) if len(x) else np.zeros((0, 2))
    if part["scan"]:
        q, z, x, y = q[has], z[has], x[has], y[has]
        flat = float(np.percentile(z, 45))
        r_flat = trimmed(z - flat)
        plane = solve(np.column_stack([q, np.ones(len(q))]), z) if len(q) > 8 else np.array([0, 0, flat])
        r_plane = trimmed(z - q @ plane[:2] - plane[2])
        lean = np.hypot(*plane[:2])
        choice, planes, wings = "flat", (0.0, 0.0, flat), None
        best = r_flat
        if lean > 0.05 and r_plane < r_flat * 0.6 and r_plane < 0.5:
            choice, planes, best = "lean", tuple(plane), r_plane
        if best > 0.22 and len(q) > 10:
            got = []
            box_of = fr.to(ring(p))
            for rect in [(*box_of.min(0), *box_of.max(0))] if b["own"].get("gable") else rectangles(p, fr):
                m = (q[:, 0] > rect[0]) & (q[:, 0] < rect[2]) & (q[:, 1] > rect[1]) & (q[:, 1] < rect[3])
                w = wing(rect, q[m], z[m]) if m.sum() > 8 else None
                if w is None and m.sum() > 3:
                    f = float(np.median(z[m]))
                    w = {"rect": rect, "planes": [(0.0, 0.0, f)], "miss": trimmed(z[m] - f), "ridge": f, "along": 0, "pitch": 0.0, "hips": 0}
                if w is not None:
                    got.append(w)
            if got and any(w["pitch"] > 0 for w in got):
                h = height(got, q)
                ok = np.isfinite(h)
                r = trimmed(z[ok] - h[ok]) if ok.sum() > 0.8 * len(z) else 9.0
                if r < best * 0.72 or r < best - 0.5:
                    choice, wings, best = "pitched", got, r
        part["miss"] = best
        if choice == "pitched":
            part["wings"] = wings
            over = z - height(wings, q)
        else:
            cap = [(0.0, 0.0, float(np.percentile(z, 98)) + 0.15)] if choice == "lean" else []         # not on above what was measured
            part["wings"] = [{"rect": (-300, -300, 300, 300), "planes": [planes] + cap, "pitch": lean if choice == "lean" else 0.0, "hips": 0, "ridge": float(np.percentile(z, 90)), "along": 0}]
            over = z - height(part["wings"], q)
        # A roof that runs away from what was measured, at a corner without points, is taken for flat.
        c = fr.to(ring(p))
        h = height(part["wings"], c) if choice == "pitched" else height(part["wings"], c)
        h = h[np.isfinite(h)]
        if choice != "flat" and len(h) and (h.max() > z.max() + 3.0 or h.min() < min(z.min() - 3.0, 1.5) or np.abs([a for w in part["wings"] for a in w["planes"]]).max() > 1e4):
            choice = "flat"
            part["wings"] = [{"rect": (-300, -300, 300, 300), "planes": [(0.0, 0.0, flat)], "pitch": 0.0, "hips": 0, "ridge": flat, "along": 0}]
            over = z - flat
        part["kind"] = choice
        part["extras"] = extras(p, fr, x, y, np.nan_to_num(over, posinf=0, neginf=0), choice != "pitched", None)
        return part
    # No scan of it: the register's height, and the usual roof for its size and age.
    top = b["height"]
    part["extras"], part["miss"], part["guessed"] = [], None, True
    if small and top > 3.4 and b["area"] > 40 and not b["modern"]:
        got = []
        for rect in rectangles(p, fr)[:3]:
            u0, v0, u1, v1 = rect
            along = 0 if u1 - u0 >= v1 - v0 else 1
            lo, hi = (v0, v1) if along == 0 else (u0, u1)
            s = min(0.62, max(top - 2.6, 0.6) / ((hi - lo) / 2))
            m = (lo + hi) / 2
            pl = [(0, s, top - s * m), (0, -s, top + s * m)]
            got.append({"rect": rect, "planes": [(k, a, c) for a, k, c in pl] if along else pl, "pitch": s, "hips": 0, "ridge": top, "along": along})
        if got:
            part["wings"], part["kind"] = got, "pitched"
            return part
    part["wings"] = [{"rect": (-300, -300, 300, 300), "planes": [(0.0, 0.0, top)], "pitch": 0.0, "hips": 0, "ridge": top, "along": 0}]
    part["kind"] = "flat"
    return part


def told(parts):
    """How far the roofs of some parts are from the scan, by their size."""
    w = [m["poly"].area for m in parts]
    return float(np.average([m["miss"] if m["miss"] is not None else 1.0 for m in parts], weights=w))


def together(m, o, fr, b, base):
    """Two neighbouring parts as one roof, and how much worse that is; None where it is not one."""
    if not m["scan"] or not o["scan"] or "flat" == m["kind"] == o["kind"]:
        return None
    p, q = m["poly"].buffer(0), o["poly"].buffer(0)
    side = p.buffer(0.05).intersection(q).area / 0.05
    if side < 3.0 or side < 0.45 * min(np.sqrt(p.area), np.sqrt(q.area)):
        return None
    u = p.buffer(0.02, join_style="mitre").buffer(0).union(q.buffer(0.02, join_style="mitre").buffer(0)).buffer(-0.02, join_style="mitre").simplify(0.03).buffer(0)
    if u.geom_type != "Polygon" or not u.is_valid or u.area < 0.95 * (p.area + q.area):
        return None
    one = roof(u, fr, b, base)
    if one["kind"] == "flat" or one["miss"] is None or one["miss"] > max(0.40, 1.3 * told([m, o])):
        return None
    return one["miss"] - told([m, o]), one


def mended(made, fr, b, base):
    """Puts halves of a roof together again: two neighbours, one of them sloping, that one gable or one slope explains."""
    tried = {}
    while True:
        best = None
        for i, m in enumerate(made):
            for j, o in enumerate(made[:i]):
                key = id(m), id(o)
                if key not in tried:
                    tried[key] = m, o, together(m, o, fr, b, base)       # the parts too, or their numbers would be used again
                got = tried[key][2]
                if got and (best is None or got[0] < best[0]):
                    best = got[0], m, o, got[1]
        if best is None:
            return made
        made = [m for m in made if m is not best[1] and m is not best[2]] + [best[3]]


def lies(m, q):
    """The height of one part's roof at each place, also where no wing reaches."""
    if max(np.hypot(c[0], c[1]) for w in m["wings"] for c in w["planes"]) > 1.3:        # build_city.py makes such a part flat
        return np.full(len(q), float(np.median([w["ridge"] for w in m["wings"]])) - 0.3)
    t = height(m["wings"], q)
    gone = ~np.isfinite(t)
    if gone.any():
        t[gone] = np.max([np.min([a * q[gone, 0] + b * q[gone, 1] + c for a, b, c in w["planes"]], 0) for w in m["wings"]], 0)
    return t


def wrong(parts, fr, x, y, z):
    """Mean distance of the roofs of some parts from the scan, a square metre counting 3 m at most. z: 0 on open ground."""
    q = fr.to(np.column_stack([x, y]))
    h = np.zeros(len(x))
    for m in parts:
        inside = shapely.contains_xy(m["poly"], x, y)
        if not inside.any() or (not m["scan"] and len(parts) > 1):
            continue                                # such a part is left out: a yard
        h[inside] = lies(m, q[inside])
    return float(np.minimum(np.abs(h - z), 3.0).mean())


def halves(parts):
    """The share of steep single slopes: mostly half a gable with a bare wall under its ridge."""
    return sum(m["poly"].area for m in parts if m["kind"] == "lean" and m["wings"][0]["pitch"] > 0.2) / sum(m["poly"].area for m in parts)


def halved(m, fr, b, base, depth=0):
    """Cuts a part wherever two roofs tell the scan much better than one, the best cut first. Unlike parts_of() this sees
    a low front before a gable, and two gables side by side, where no straight step runs through the whole part."""
    p = m["poly"]
    if p.area < 40 or depth > 5:
        return [m]
    x, y = cells(p.buffer(-0.5))
    if len(x) < 30:
        return [m]
    z = scanned(x, y)[0] - base
    z = np.where(np.isfinite(z) & (z > 1.6), z, 0.0)
    now = wrong([m], fr, x, y, z) * p.area
    if now < 14:
        return [m]
    c = fr.to(ring(p))
    places = {(axis, float(np.round(t * 2) / 2)) for axis in (0, 1) for t in c[:, axis]}
    places |= {(axis, float(np.round(t * 2) / 2)) for _, axis, t in steps(p, fr, np.column_stack([x, y]), z)}
    best = None
    for axis, t in sorted(places):
        if t < c[:, axis].min() + 2.4 or t > c[:, axis].max() - 2.4:
            continue
        ends = [[t, -1000.0], [t, 1000.0]] if axis == 0 else [[-1000.0, t], [1000.0, t]]
        try:
            got = [g for g in cut(p, LineString(fr.back(np.array(ends)))).geoms if g.geom_type == "Polygon"]
        except Exception:
            continue
        if len(got) < 2 or len(got) > 4 or any(g.area < 12 or g.buffer(-1.7).is_empty for g in got):
            continue
        made = [roof(g, fr, b, base) for g in got]
        off = wrong(made, fr, x, y, z) * p.area + 6.0 * (len(got) - 1)
        if best is None or off < best[0]:
            best = off, made
    if best is None or best[0] > now - 12 or best[0] > now * 0.82 and best[0] > now - 20:
        return [m]
    return [o for m in best[1] for o in halved(m, fr, b, base, depth + 1)]


def crossed(m, fr, b, base):
    """A gable that stands across a pitched roof, from the eaves to the ridge, where the scan shows one. At most two."""
    p = m["poly"]
    if m["kind"] != "pitched" or p.area < 60 or b["off"] > 200:
        return m
    x, y = cells(p.buffer(-0.5))
    z = scanned(x, y)[0] - base if len(x) else np.zeros(0)
    ok = np.isfinite(z) & (z > 1.6)
    if ok.sum() < 40:
        return m
    x, y, z = x[ok], y[ok], z[ok]
    q = fr.to(np.column_stack([x, y]))
    now = wrong([m], fr, x, y, z)
    for _ in range(2):
        w = max(m["wings"], key=lambda w: (w["rect"][2] - w["rect"][0]) * (w["rect"][3] - w["rect"][1]))
        if now < 0.22 or w["pitch"] < 0.2 or w["rect"][0] < -299:
            break
        u0, v0, u1, v1 = w["rect"]
        a, d = w["planes"][0], w["planes"][1]
        k = 0 if abs(a[1]) > abs(a[0]) else 1        # the ridge runs along u or v
        ridge = (d[2] - a[2]) / (a[1 - k] - d[1 - k])
        e0, e1 = (u0, u1) if k == 0 else (v0, v1)
        s0, s1 = (v0, v1) if k == 0 else (u0, u1)
        over = z - height(m["wings"], q)
        best = None
        for lo, hi in ((s0, ridge), (ridge, s1)):
            if hi - lo < 2.5:
                continue
            for wide in (4.0, 5.5, 7.0, 9.0, 11.0):
                for t in np.arange(e0, e1 - wide + 0.1, 1.0):
                    rect = (t, lo, t + wide, hi) if k == 0 else (lo, t, hi, t + wide)
                    i = (q[:, 0] > rect[0]) & (q[:, 0] < rect[2]) & (q[:, 1] > rect[1]) & (q[:, 1] < rect[3])
                    if i.sum() < 12 or np.minimum(np.maximum(over[i], 0), 3).sum() < 0.12 * now * len(z) or np.median(over[i]) < 0.25:
                        continue
                    g = wing(rect, q[i], z[i])
                    if g is None or g["hips"] or g["pitch"] > 1.2 or g["miss"] > 0.6 or g["ridge"] > w["ridge"] + 0.4:
                        continue
                    n = g["planes"][0]
                    if (abs(n[1]) > abs(n[0])) == (k == 0):         # its ridge has to run across
                        continue
                    other = dict(m, wings=m["wings"] + [g])
                    off = wrong([other], fr, x, y, z)
                    if best is None or off < best[0]:
                        best = off, other
        if best is None or best[0] > 0.88 * now:
            break
        now, m = best
        h = height(m["wings"], q)
        m["miss"] = trimmed(z - h)
        m["extras"] = extras(p, fr, x, y, np.nan_to_num(z - h, posinf=0, neginf=0), False, None)
    return m


def sides(p):
    """The sides of an outline, small jogs left out: a list of straight pieces (from, to, outwards) for each."""
    c = np.array(shapely.geometry.polygon.orient(p.simplify(0.15)).exterior.coords)
    out = []
    for a, d in zip(c[:-1], c[1:]):
        L = np.hypot(*(d - a))
        t = (d - a) / max(L, 1e-6)
        if L < 1.5 and out:
            continue
        n = np.array([t[1], -t[0]])
        if out and out[-1][-1][3] @ t > 0.98 and abs((a - out[-1][-1][1]) @ n) < 1.5:
            out[-1].append((a, d, n, t))
        else:
            out.append([(a, d, n, t)])
    if len(out) > 1 and out[-1][-1][3] @ out[0][0][3] > 0.98 and abs((out[0][0][0] - out[-1][-1][1]) @ out[0][0][2]) < 1.5:
        out[0] = out.pop() + out[0]
    return out


def broken(parts, fr, near, say=None):
    """How much upright wall stands where an ordinary roof has none, in square metres: gables cut off beside or before their
    ridge, the high side of half a roof, steps within a roof. near: the houses beside it, (outline, height above this one's ground)."""
    bad = 0.0
    low = min(float(lies(m, fr.to(ring(m["poly"]))).min()) for m in parts)
    for m in parts:
        p = m["poly"]
        if m["kind"] == "flat":
            continue
        for side in sides(p):
            z, over, inn = [], [], []
            for a, d, n, _ in side:
                L = np.hypot(*(d - a))
                e = a + (d - a) * ((np.arange(max(int(L * 2), 1)) + 0.5) / max(int(L * 2), 1))[:, None]
                h = lies(m, fr.to(e - n * 0.12))
                o = np.zeros(len(e))
                for k in parts:
                    i = shapely.contains_xy(k["poly"], *(e + n * 0.15).T) if k is not m else np.zeros(len(e), bool)
                    if i.any():
                        o[i] = np.maximum(o[i], lies(k, fr.to(e[i] + n * 0.15)))
                for g, top in near:
                    i = shapely.contains_xy(g, *(e + n * 0.5).T)
                    o[i] = np.maximum(o[i], top)
                z, over, inn = z + [h], over + [h - o], inn + [lies(m, fr.to(e - n * 1.7))]
            z, over, inn = np.concatenate(z), np.concatenate(over), np.concatenate(inn)
            on = np.concatenate([[0], over > 0.5, [0]]).astype(int)
            for i, j in zip(np.where(np.diff(on) == 1)[0], np.where(np.diff(on) == -1)[0]):
                if j - i < 3 or z[i:j].max() < 3.4:
                    continue
                h, L = z[i:j], (j - i) / 2
                leap = np.abs(np.diff(h))
                bad += 4.0 * leap[leap > 0.9].sum()
                if say and leap.max() > 0.9: say('leap', np.round(leap[leap > 0.9], 1), 'edge', L, 'm z', h.min().round(1), h.max().round(1))
                span = h.max() - h.min()
                if span < 0.6:
                    if np.median(h - inn[i:j]) > 0.4:
                        bad += L * max(float(np.median(h)) - max(low, 2.4), 0.0)
                        if say: say('high side', L, 'm z', h[0].round(1), 'low', round(low, 1))
                else:
                    off = abs(np.median(h[:2]) - np.median(h[-2:]))
                    if off > max(0.45 * span, 0.8):
                        bad += off * L / 2 * min((off / span - 0.45) / 0.3 + 0.2, 1.0)
                        if say: say('half gable', L, 'm, ends', h[0].round(1), h[-1].round(1), 'top', h.max().round(1))
        x0, y0, x1, y1 = (lambda c: (*c.min(0), *c.max(0)))(fr.to(ring(p)))
        u, v = np.meshgrid(np.arange(x0 + 0.25, x1, 0.5), np.arange(y0 + 0.25, y1, 0.5), indexing="ij")
        q = np.column_stack([u.ravel(), v.ravel()])
        h = lies(m, q)
        w = fr.back(q)
        h = np.where(shapely.contains_xy(p, w[:, 0], w[:, 1]), h, np.nan).reshape(u.shape)
        for axis in (0, 1):
            leap = np.abs(np.diff(h, axis=axis))
            bad += 0.5 * np.nansum(np.where(leap > 1.0, leap, 0.0))
            if say and np.nanmax(leap) > 1.0: say('inside', (leap > 0.8).sum(), np.nanmax(leap).round(1), 'part', round(p.area))
    return float(bad)


def plain(p, fr, b, base):
    """Ordinary roofs for one part, each as high and as steep as the scan says but true to the outline: a gable or a hip with its
    ridge in the middle, and one of its own, with the same eaves, over every wing. The best along and the best across."""
    x, y = cells(p)
    z = scanned(x, y)[0] - base if len(x) else np.zeros(0)
    ok = np.isfinite(z) & (z > 1.6)
    if ok.sum() < 20:
        return []
    x, y, z = x[ok], y[ok], z[ok]
    q = fr.to(np.column_stack([x, y]))
    c = fr.to(ring(p))
    full = (*c.min(0), *c.max(0))
    rects = rectangles(p, fr)
    if not rects or p.area > 0.8 * (full[2] - full[0]) * (full[3] - full[1]):
        rects = [full]
    u0, v0, u1, v1 = rects[0]
    i = (q[:, 0] > u0) & (q[:, 0] < u1) & (q[:, 1] > v0) & (q[:, 1] < v1)
    if i.sum() < 15:
        return []
    out = []
    for along in (0, 1):                             # the ridge runs along u or v
        lo, hi, e0, e1 = (v0, v1, u0, u1) if along == 0 else (u0, u1, v0, v1)
        half, mid, long = (hi - lo) / 2, (lo + hi) / 2, e1 - e0
        if half < 1.5 or half > 11 or long < half:
            continue
        t, e = (q[i, 1], q[i, 0]) if along == 0 else (q[i, 0], q[i, 1])
        best = None
        for shift in np.arange(-2.0, 2.1, 0.5) * min(half / 4, 1):          # outline and scan do not always lie on each other
            for s in (0.3, 0.4, 0.5, 0.6, 0.7, 0.85, 1.0):
                for ends in ((0, 0), (1, 0), (0, 1), (1, 1)):
                    if sum(ends) * half > long * 0.95:
                        continue
                    f = np.abs(t - mid - shift)
                    for k in (0, 1):
                        if ends[k]:
                            f = np.maximum(f, half - (e - e0 if k == 0 else e1 - e))
                    r = z[i] + s * f
                    top = float(np.median(r))
                    miss = trimmed(r - top) + 0.04 * sum(ends) + 0.02 * abs(shift)
                    if best is None or miss < best[0]:
                        best = miss, s, top, ends
        miss, s, top, ends = best
        eaves = top - s * half
        if eaves < 2.3:
            s = (top - 2.3) / half
            eaves = 2.3
        if s < 0.2:
            continue

        def over(rect, along, half, mid, e0, e1, ends):
            high = eaves + s * half
            planes = [(0.0, s, high - s * mid), (0.0, -s, high + s * mid)]
            if ends[0]:
                planes.append((s, 0.0, eaves - s * e0))
            if ends[1]:
                planes.append((-s, 0.0, eaves + s * e1))
            return {"rect": rect, "planes": planes if along == 0 else [(g, a, h) for a, g, h in planes], "miss": miss, "ridge": high, "along": along, "pitch": s, "hips": sum(ends)}

        wings = [over(rects[0], along, half, mid, e0, e1, ends)]
        for r in rects[1:]:
            if min(r[2] - r[0], r[3] - r[1]) < 3.0 or (r[2] - r[0]) * (r[3] - r[1]) < 14:
                continue
            a0, a1, w0, w1 = (r[0], r[2], r[1], r[3]) if along == 0 else (r[1], r[3], r[0], r[2])
            if a0 >= e1 - 0.6 or a1 <= e0 + 0.6:                             # on at the gable's end: the ridge goes on, lower where it is narrower
                if ends[0 if a1 <= e0 + 0.6 else 1]:
                    continue
                wings.append(over(r, along, (w1 - w0) / 2, (w0 + w1) / 2, a0, a1, (0, 0)))
            elif w0 >= hi - 0.6 or w1 <= lo + 0.6:                           # out from the eaves: a ridge across, into the main roof
                h2 = (a1 - a0) / 2
                if h2 > half * 1.02:
                    continue
                w0, w1 = (mid, w1) if w0 >= hi - 0.6 else (w0, mid)
                r = (r[0], w0, r[2], w1) if along == 0 else (w0, r[1], w1, r[3])
                wings.append(over(r, 1 - along, h2, (a0 + a1) / 2, w0, w1, (0, 0)))
        m = {"poly": p, "scan": True, "kind": "pitched", "wings": wings, "plain": True}
        above = z - lies(m, q)
        m["miss"] = trimmed(above)
        m["extras"] = [g for g in extras(p, fr, x, y, above, False, None) if g[5] <= 3 and g[4] < 2.5]          # chimneys
        out.append(m)
    return out


def even(m, b, base):
    """Whether a part may be made level: a tower block, or where the scan shows no slope to speak of. Not a tiled gable."""
    if b["height"] > TOWER or m["poly"].area < 25:
        return True
    x, y = cells(m["poly"].buffer(-0.7))
    z = scanned(x, y)[0] - base if len(x) else np.zeros(0)
    z = z[np.isfinite(z) & (z > 1.6)]
    return len(z) > 5 and trimmed(z - np.median(z)) < 0.55


def level_of(m, v):
    return dict(m, kind="flat", extras=[], wings=[{"rect": (-300, -300, 300, 300), "planes": [(0.0, 0.0, v)], "pitch": 0.0, "hips": 0, "ridge": v, "along": 0}])


def ordinary(made, tries, fr, b, base):
    """An ordinary roof instead of one with upright breaks, near the drive: a simple whole roof looks better than a true but broken one.
    Low parts beside the house stay as they are."""
    p = b["poly"]
    now = broken(made, fr, b.get("near", []))
    if now < 7.0:
        return made
    x, y = cells(p.buffer(-0.5))
    if len(x) < 20:
        return made
    z = scanned(x, y)[0] - base
    z = np.where(np.isfinite(z) & (z > 1.6), z, 0.0)
    options = [made]
    for t in [made] + tries if b["height"] <= TOWER else []:
        t = [m for m in t if m["scan"] or len(t) == 1]
        if not t:
            continue
        high = max(float(np.percentile(lies(m, fr.to(np.column_stack(cells(m["poly"])))), 90)) for m in t if m["poly"].area > 12) if any(m["poly"].area > 12 for m in t) else 0
        low = [m for m in t if m["poly"].area > 8 and float(np.percentile(lies(m, fr.to(ring(m["poly"]))), 90)) < min(high - 2.0, 0.78 * high)]
        for keep in ([], low) if low else ([],):
            rest = [m for m in t if not any(m is k for k in keep)]
            u = shapely.union_all([m["poly"].buffer(0.02, join_style="mitre") for m in rest]).buffer(-0.02, join_style="mitre").simplify(0.03).buffer(0) if keep else p
            if u.geom_type != "Polygon" or u.area < 30:
                continue
            level = [k if k["kind"] == "flat" or not even(k, b, base) or broken([k], fr, []) < 2 else level_of(k, float(np.median(lies(k, fr.to(np.column_stack(cells(k["poly"]))))))) for k in keep]
            for m in plain(u, fr, b, base):
                options.append([m] + level)
                if m["poly"].area > 60:
                    c = crossed(m, fr, b, base)
                    if len(c["wings"]) > len(m["wings"]):
                        c["extras"] = [e for e in c["extras"] if e[5] <= 3 and e[4] < 2.5]
                        options.append([c] + level)
    best = None
    was = wrong(made, fr, x, y, z)
    for o in options:
        if o is not made and p.area > 700 and wrong(o, fr, x, y, z) > was + 1.0:
            continue
        s = wrong(o, fr, x, y, z) + WHOLE * broken(o, fr, b.get("near", [])) / p.area + 0.02 * len(o)
        if best is None or s < best[0] - 1e-6:
            best = s, o
    made = best[1]
    # In a house of many parts: one sloping part after the other, alone or with its neighbours, as an ordinary roof or level.
    if len(made) > 1 or b["height"] > TOWER:
        near = b.get("near", [])
        off = lambda o: wrong(o, fr, x, y, z) * p.area
        cost = lambda o: off(o) + WHOLE * broken(o, fr, near)
        now = cost(made)
        for _ in range(12):
            best = None
            slopes = [m for m in made if m["kind"] != "flat"]
            if not slopes or broken(made, fr, near) < 5.0:
                break
            groups = [[m] for m in slopes]
            for m in slopes:
                groups += [[m, o] for o in made if o is not m and m["poly"].buffer(0.05).intersection(o["poly"]).area > 0.15]
            for g in groups[:60]:
                u = g[0]["poly"] if len(g) == 1 else shapely.union_all([m["poly"].buffer(0.02, join_style="mitre") for m in g]).buffer(-0.02, join_style="mitre").simplify(0.03).buffer(0)
                if u.geom_type != "Polygon" or u.area < 10:
                    continue
                rest = [m for m in made if not any(m is k for k in g)]
                new = []
                if u.area >= 30 and b["height"] <= TOWER:
                    new += plain(u, fr, b, base)
                if len(g) == 1 and even(g[0], b, base):
                    h = lies(g[0], fr.to(np.column_stack(cells(u))))
                    for v in np.percentile(h, (35, 65)) if len(h) else []:
                        new.append(level_of(g[0], float(v)))
                for m in new:
                    c = cost(rest + [m])
                    if off(rest + [m]) > off(made) + 0.8 * u.area:              # not at the price of the building's real shape
                        continue
                    if c < now - 5 and (best is None or c < best[0]):
                        best = c, rest + [m]
            if best is None:
                break
            now, made = best
    return made


def square(p, fr):
    """The share of the outline that runs along the two directions of the frame."""
    c = fr.to(ring(p))
    e = np.abs(np.diff(np.vstack([c, c[:1]]), axis=0))
    l = np.hypot(e[:, 0], e[:, 1])
    return float(l[e.min(1) < 0.17 * l].sum() / max(l.sum(), 1e-6))


def by_hand(b, fr):
    """A building the scan does not know, in the heights given in city.json: [metres, share of the outline's box or null for the rest]."""
    p, parts = b["poly"], []
    x0, y0, x1, y1 = p.bounds
    left = p
    for high, share in reversed(b["own"]["heights"]):
        q = left
        if share:
            q = p.intersection(shapely.box(x0 + share[0] * (x1 - x0), y0 + share[1] * (y1 - y0), x0 + share[2] * (x1 - x0), y0 + share[3] * (y1 - y0)))
            left = left.difference(q)
        for g in pieces(q, 6.0):
            parts.append({"poly": g, "scan": False, "kind": "flat", "miss": None, "extras": [], "wings": [{"rect": (-300, -300, 300, 300), "planes": [(0.0, 0.0, high)], "pitch": 0.0, "hips": 0, "ridge": high, "along": 0}]})
    b["parts"], b["frame"] = parts, (fr.o, heading(p))
    return b


def shaved(p):
    """An outline without its splinters: strips under 1.3 metres wide, over which a roof becomes a loose beam in the air."""
    q = p.buffer(-0.65, join_style="mitre").buffer(0.66, join_style="mitre").intersection(p)
    q = max(pieces(q, 0) or [p], key=lambda g: g.area).simplify(0.05)
    return q if q.is_valid and q.area > 0.9 * p.area and p.difference(q.buffer(0.15)).area > 0.05 else p


def one(b):
    global SCAN
    if SCAN is None:
        SCAN = Scan()
    p = b["poly"]
    if b["off"] < NEAR and b["height"] <= TOWER and p.area < 1500 and not b["own"].get("keep"):
        p = b["poly"] = shaved(p)
    a = heading(p)
    fr = Frame(ring(p)[0], a)
    base = b["base"]
    got = [p]
    if b["own"].get("scan"):
        b["outdated"] = False
    elif b["outdated"] and (b["year"] or 0) < SCAN_YEAR and b["from"] in ("register", "floors") and "height" not in b["own"]:
        # The scan is right where it shows a building about as high as the register says.
        x, y = cells(p.buffer(-1.0) if p.area > 60 else p)
        z = scanned(x, y)[0] - base if len(x) else np.zeros(0)
        z = z[np.isfinite(z)]
        if len(z) > 8 and len(z) > 0.4 * len(x) and 0.65 < np.percentile(z, 90) / max(b["height"], 1.0) < 1.4:
            b["outdated"] = False
    if "heights" in b["own"]:
        return by_hand(b, fr)
    if not b["outdated"] and p.area > 60:
        got = parts_of(p, fr, base)
    made = [roof(g, fr, b, base) for g in got]
    tries = [made]                               # everything looked at, for ordinary()
    if len(made) > 1:
        # A steep gable looks like a step along its ridge: it is one roof where one explains the scan as well.
        whole = roof(p, fr, b, base) if p.area < 700 else None
        if whole and whole["kind"] == "pitched" and whole["miss"] < max(0.45, 1.3 * told(made)):
            made = [whole]
        else:
            made = mended(made, fr, b, base)
    if b["own"].get("whole") or b["own"].get("gable"):                       # by hand: one roof over all of it
        made = [roof(p, fr, b, base)]
    elif not b["outdated"] and p.area > 40:
        x, y = cells(p.buffer(-0.5))
        z = scanned(x, y)[0] - base if len(x) else np.zeros(0)
        z = np.where(np.isfinite(z) & (z > 1.6), z, 0.0)
        if len(z) > 30 and (z > 0).mean() > 0.3:
            best = wrong(made, fr, x, y, z) + 0.3 * halves(made)
            if best > 0.22 and b["off"] < 200 and square(p, fr) > 0.7:
                fine = [o for m in made for o in halved(m, fr, b, base)]
                whole = halved(roof(p, fr, b, base), fr, b, base)
                n = len(made)
                for other in (fine, whole, mended(fine, fr, b, base), mended(whole, fr, b, base)):
                    tries.append(other)
                    other = [crossed(m, fr, b, base) for m in other]
                    tries.append(other)
                    off = wrong(other, fr, x, y, z) + 0.3 * halves(other)
                    if off < 0.85 * best + 0.01 * (n - len(other)):       # a part more has to be worth it
                        made, best, n = other, off, len(other)
            made = [crossed(m, fr, b, base) for m in made]
        if b["off"] < NEAR and not (any(b["own"].get(k) for k in ("whole", "gable", "flat", "keep"))) and any(m["kind"] != "flat" for m in made):
            made = ordinary(made, tries, fr, b, base)
    if len(made) > 1 or p.area > 400:            # yards inside the outline
        kept = [m for m in made if m["scan"] or b["outdated"] or m["poly"].area < 12]
        made = kept or made
    # Flat neighbours of one height are one part again.
    flat = [m for m in made if m["kind"] == "flat"]
    rest = [m for m in made if m["kind"] != "flat"]
    flat.sort(key=lambda m: -m["poly"].area)
    out = []
    for m in flat:
        z = m["wings"][0]["planes"][0][2]
        for o in out:
            z2 = o["wings"][0]["planes"][0][2]
            if abs(z - z2) < 0.7 and o["poly"].buffer(0.02).intersection(m["poly"]).length > 1.0 and bool(o.get("guessed")) == bool(m.get("guessed")):
                u = o["poly"].buffer(0.02, join_style="mitre").union(m["poly"].buffer(0.02, join_style="mitre")).buffer(-0.02, join_style="mitre")
                if u.geom_type == "Polygon":
                    s = o["poly"].area + m["poly"].area
                    o["wings"][0]["planes"][0] = (0.0, 0.0, (z2 * o["poly"].area + z * m["poly"].area) / s)
                    o["poly"] = u.simplify(0.03)
                    o["extras"] += m["extras"]
                    break
        else:
            out.append(m)
    b["parts"] = out + rest
    b["frame"] = (fr.o, a)
    return b


def beside(todo):
    """For the houses near the drive: what stands against them, and how high."""
    tree = shapely.STRtree([b["poly"] for b in todo])
    for i, b in enumerate(todo):
        if b["off"] < NEAR:
            b["near"] = [(todo[j]["poly"], todo[j]["height"] + todo[j]["base"] - b["base"]) for j in tree.query(b["poly"].buffer(0.6)) if j != i and todo[j]["poly"].distance(b["poly"]) < 0.6]


def main():
    info = json.load(open(os.path.join(OUT, "road.json"), encoding="utf-8"))
    ox, oy = info["origin"]["easting"], info["origin"]["northing"]
    said = {f["properties"]["EID_STAVBA"]: f["properties"] for f in load("buildings", "stavbe.json")["features"]}
    listed = json.load(open(os.path.join(OUT, "buildings.json"), encoding="utf-8"))["buildings"]
    d = np.load(os.path.join(OUT, "road.npz"))
    kind = np.load(os.path.join(OUT, "kind.npy"))
    ribbon = []
    for i in range(0, len(d["line"]) - 6, 5):          # the open road, with room for a kerb beside it
        if (kind[i:i + 6] == 2).any():
            continue
        ribbon.append(LineString(d["line"][i:i + 6]).buffer(d["width"][i] / 2 + 1.5, cap_style="flat"))
    ribbon = shapely.union_all(ribbon)
    todo, dropped, cut_back = [], collections.Counter(), []
    settings = json.load(open(os.path.join(HERE, "city.json"), encoding="utf-8"))
    for e in listed:
        q = said.get(e["id"], {})
        own = settings["buildings"].get(e["id"], {})
        if own.get("drop"):
            dropped["by hand"] += 1
            continue
        c = np.array(e["outline"]).reshape(-1, 2)
        p = Polygon(np.column_stack([c[:, 0] + ox, oy - c[:, 1]]), [np.column_stack([np.array(h).reshape(-1, 2)[:, 0] + ox, oy - np.array(h).reshape(-1, 2)[:, 1]]) for h in e.get("holes", [])]).buffer(0)
        above = q.get("NADZEMNI_GEOM")
        if above and above["type"] in ("Polygon", "MultiPolygon"):
            a = shape(above).buffer(0)
            if a.intersection(p).area < 0.9 * p.area:             # the outline includes what lies below the ground
                p = a.intersection(p.buffer(0.5))
        year = q.get("LETO_IZGRADNJE") or 0
        newer = year >= SCAN_YEAR
        height = own.get("height", e["top"] - float(np.mean(e["ground"])))
        if e["from"] in ("register", "guess") and height < 3.0 and p.area > 150:
            dropped["garage under the ground"] += 1
            continue
        hit = p.intersection(ribbon).area
        if hit > 0.5 and e.get("kind") != "roof":
            cut_back.append((e["at_m"], round(hit, 1), e["id"]))
            p = p.difference(ribbon)
        if own.get("clear"):                    # beside a tunnel or under a bridge, where the ribbon has a gap
            near = LineString(d["line"][max(int(e["at_m"]) - 60, 0):int(e["at_m"]) + 60])
            p = p.difference(near.buffer(float(d["width"][int(e["at_m"])]) / 2 + own["clear"], cap_style="flat"))
        base = float(np.mean(e["ground"])) if e["from"] != "scan" else None
        x0, y0, x1, y1 = p.bounds
        for c in own.get("cut", []):            # wings at an angle, each a house of its own: a line in shares of the outline's box
            p = shapely.union_all([g.buffer(-0.005, join_style="mitre") for g in cut(p, LineString([[x0 + c[0] * (x1 - x0), y0 + c[1] * (y1 - y0)], [x0 + c[2] * (x1 - x0), y0 + c[3] * (y1 - y0)]])).geoms])
        for n, g in enumerate(sorted(pieces(p, 6.0), key=lambda g: -g.area)):
            if n < len(own.get("pieces", [])):      # keys for one of the wings a cut gives, the largest first
                own = {**own, **own["pieces"][n]}
            g = shapely.set_precision(g, 0.01)
            if g.geom_type != "Polygon":
                continue
            g = g.simplify(0.12)
            todo.append({"id": e["id"], "poly": Polygon(g.exterior, [h for h in g.interiors if Polygon(h).area > 6]), "area": g.area, "ground": e["ground"], "base": 0.0, "at": e["at_m"], "off": e["off_m"],
                         "floors": e.get("floors"), "year": year or None, "osm": e.get("kind"), "name": e.get("name"), "outdated": newer and e["from"] == "register" or e["from"] in ("register", "floors", "guess"),
                         "height": height, "from": e["from"], "modern": newer or bool(own), "own": own, "flats": q.get("STEVILO_STANOVANJ") or 0, "works": q.get("STEVILO_POSLOVNIH_PROSTOROV") or 0,
                         "made_of": q.get("NOSILNA_KONSTRUKCIJA_ID"), "row": q.get("TIP_STAVBE_ID")})
    scan = Scan()
    for e in settings.get("new", []):           # what stands there in the photo and is in no list
        g = Polygon(e["outline"])
        ground = scan.at(*np.array(g.exterior.coords).T)[0]
        ground = [float(np.nanmin(ground)), float(np.nanmax(ground))]
        at = shapely.LineString(d["line"])
        todo.append({"id": e["id"], "poly": g, "area": g.area, "ground": ground, "base": 0.0, "at": at.project(g.centroid), "off": at.distance(g), "floors": e.get("floors"), "year": e.get("year"), "osm": None, "name": None,
                     "outdated": True, "height": e["height"], "from": "guess", "modern": False, "own": e, "flats": 0, "works": 1, "made_of": None, "row": None})
    # Where two outlines overlap, the lower and larger one gives way.
    tree = shapely.STRtree([b["poly"] for b in todo])
    order = sorted(range(len(todo)), key=lambda i: (todo[i]["height"] > 4, -todo[i]["area"]))
    for i in order:
        p = todo[i]["poly"]
        for j in tree.query(p):
            o = todo[j]
            if i == j or p is None or o["poly"] is None or p.is_empty or o["height"] < todo[i]["height"] - 0.1 or (abs(o["height"] - todo[i]["height"]) <= 0.1 and j > i):
                continue
            if p.intersection(o["poly"]).area > 1.0:
                p = p.difference(o["poly"].buffer(0.01))
        got = pieces(p, 6.0)
        todo[i]["poly"] = max(got, key=lambda g: g.area) if got else None
    lost = sum(b["poly"] is None for b in todo)
    todo = [b for b in todo if b["poly"] is not None]
    for b in todo:
        b["base"] = float(np.mean(b["ground"]))
    beside(todo)
    print(f"  {len(todo)} buildings; left out: {dict(dropped)}, {lost} inside others; cut back from the road: {cut_back}")
    with Pool(4) as pool:
        made = pool.map(one, todo, chunksize=40)
    for b in made:
        b.pop("near", None)
    kinds = collections.Counter(p["kind"] for b in made for p in b["parts"])
    miss = np.array([p["miss"] for b in made for p in b["parts"] if p["miss"] is not None])
    print(f"  {sum(len(b['parts']) for b in made)} parts: {dict(kinds)}; fitted roofs are off by {np.median(miss):.2f} m (half), {np.percentile(miss, 90):.2f} m (nine of ten); {sum(len(b['parts']) > 1 for b in made)} buildings in several parts")
    with open(os.path.join(OUT, "city_shapes.pkl"), "wb") as f:
        pickle.dump(made, f)


if __name__ == "__main__":
    main()
