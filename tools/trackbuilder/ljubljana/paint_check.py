"""Finds lines on the driven road that cross, run into each other at a narrow angle, or have a kink.

    python -X utf8 tools/trackbuilder/ljubljana/paint_check.py [--beside]        (after build_paint.py; --beside after map_shapes.py)

--beside: the lines of the streets round about as well, which paint_beside.py lays: which of them run across each other.

Lines that lie one behind the other (solid, then dashed) belong together and may touch end to end."""
from common import *
import json, sys
import numpy as np
from build_paint import DASH, SOLID, along_photo, laid, read, ridges, snap

NEAR = .34                      # metres between the middles of two lines from where they look like one
KINK = .055                     # how much the way of a line may change within 4 m
END = .45                       # metres by which the next line may be beside the end of the one before


def lines():
    """[style, metres, offsets] of every line as it is painted."""
    d = np.load(os.path.join(OUT, "road.npz"))
    info = json.load(open(os.path.join(OUT, "road.json"), encoding="utf-8"))
    items = read()
    R = ridges(along_photo(d["line"])[2]).astype(np.float32)
    tunnels = [(a, b) for a, b, *_ in info["covered"]]
    paths = laid(items, R, tunnels)
    out = []
    for i, (kind, style, p) in enumerate(items):
        if kind == "L":
            m, off = paths[i] if i in paths else snap(p, style, R, tunnels)[:2]
            if len(m) > 1:
                out.append((style, m, off))
    return out


def faults(L):
    out = []
    for i, (a, m, o) in enumerate(L):
        if len(m) > 8 and a != "yk":
            turn = np.abs((o[8:] - o[4:-4]) / 4 - (o[4:-4] - o[:-8]) / 4)
            if turn.max() > KINK:
                k = int(turn.argmax()) + 4
                out.append((m[k], "kink", f"{a} at {o[k]:.1f}: {turn.max():.3f}"))
        for b, n, q in L[i + 1:]:
            lo, hi = max(m[0], n[0]), min(m[-1], n[-1])
            if hi < lo:                                     # one ends, the other begins: beside it?
                e, f = ((m[-1], o[-1]), (n[0], q[0])) if m[-1] < n[0] else ((n[-1], q[-1]), (m[0], o[0]))
                if f[0] - e[0] < 3 and .10 < abs(e[1] - f[1]) < END:
                    out.append((e[0], "step", f"{a} and {b}: {abs(e[1] - f[1]):.2f} m apart end to end at {e[1]:.1f}"))
                continue
            at = np.arange(lo, hi + .01, .5)
            gap = np.interp(at, m, o) - np.interp(at, n, q)
            if (gap.min() < -.02 and gap.max() > .02):
                k = int(np.abs(gap).argmin())
                out.append((at[k], "cross", f"{a} and {b} at {np.interp(at[k], m, o):.1f}"))
            elif np.abs(gap).min() < NEAR and hi - lo > 1.0:
                k = int(np.abs(gap).argmin())
                out.append((at[k], "touch", f"{a} and {b} at {np.interp(at[k], m, o):.1f}, {np.abs(gap).min():.2f} m apart, {np.abs(gap).max():.2f} at the most"))
    return sorted(out)


def beside():
    """Places where two lines beside the drive cross, further than a metre from the ends of both."""
    import pickle
    import shapely
    from shapely import LineString
    from scipy.spatial import cKDTree
    from map_shapes import WORK, Ribbon
    from paint_beside import beside as painted
    R = Ribbon(json.load(open(os.path.join(OUT, "centerline.json"))))
    zone = LineString(R.p).buffer(70)
    shapely.prepare(zone)
    def spine(q):
        """The two ends of a straight strip no wider than a line."""
        c = np.array(q.minimum_rotated_rectangle.exterior.coords)
        a, b = np.hypot(*(c[1] - c[0])), np.hypot(*(c[2] - c[1]))
        if min(a, b) > .3 or max(a, b) < 2.5:
            return None
        return LineString([(c[0] + c[1]) / 2, (c[2] + c[3]) / 2] if a < b else [(c[1] + c[2]) / 2, (c[3] + c[0]) / 2])
    pieces = []
    for q in painted(pickle.load(open(os.path.join(WORK, "shapes.pkl"), "rb")), zone, R)[0]:
        for g in shapely.get_parts(q):
            if g.geom_type != "Polygon":
                continue
            step = 6.0
            for x in np.arange(g.bounds[0], g.bounds[2], step) if g.area > 1.2 else (None,):    # a bent one in short pieces
                for y in np.arange(g.bounds[1], g.bounds[3], step) if x is not None else (None,):
                    for r in shapely.get_parts(g if x is None else g.intersection(shapely.box(x, y, x + step, y + step))):
                        if r.geom_type == "Polygon" and r.area > .05:
                            s = spine(r)
                            if s is not None:
                                pieces.append(s)
    tree, drive = shapely.STRtree(pieces), cKDTree(R.p)
    a, b = tree.query(pieces, predicate="crosses")
    out = []
    for i, j in zip(a[a < b], b[a < b]):
        p = pieces[i].intersection(pieces[j])
        if min(p.distance(shapely.Point(e)) for l in (pieces[i], pieces[j]) for e in l.coords) > 1.0:
            q = np.array(p.centroid.coords[0])
            k = drive.query(q)[1]
            out.append((int(k), round(float((q - R.p[k]) @ R.right[k]))))
    print(f"  beside the drive: {len(pieces)} pieces of lines, {len(out)} places where two cross:", sorted(out)[:30])
    return out


def main():
    if "--beside" in sys.argv:
        beside()
    found = faults(lines())
    for m, what, how in found:
        print(f"  {m:7.0f} m  {what:6s} {how}")
    print({k: sum(f[1] == k for f in found) for k in ("cross", "touch", "step", "kink")})


if __name__ == "__main__":
    main()
