"""The driven line through Ljubljana: position, width, height and crossfall every metre.

    python tools/trackbuilder/ljubljana/road.py        (after near_points.py)

Position from OpenStreetMap, moved to the middle of the road between the edges in draft.json; height and
crossfall from the laser points on the road itself, so bridges are right; under roofs and bridges the height
is carried through. Writes centerline.json in the game's format, and road.npz with more for the other tools."""
from common import *
import json
import numpy as np
from scipy.ndimage import gaussian_filter1d
from scipy.spatial import cKDTree
from refine import curvature, normals, resample, smooth_path


def config():
    with open(os.path.join(HERE, "draft.json"), encoding="utf-8") as f:
        return json.load(f)


def map_line():
    """The map line, 1 m steps, slightly rounded: what the metres in draft.json count along."""
    raw = resample(np.array(json.load(open(os.path.join(RAW, "osm", "route.json")))["en"]), 1.0)
    return smooth_path(raw, np.where(np.arange(len(raw)) < 5900, 0.01, 1.0), 1000.0)


def centre(cfg):
    base = map_line()
    n = len(base)
    s = np.arange(n, dtype=float)
    e = np.array(cfg["edges"], float)
    left, right = np.interp(s, e[:, 0], e[:, 1]), np.interp(s, e[:, 0], e[:, 2])
    left, right = gaussian_filter1d(left, 6.0), gaussian_filter1d(right, 6.0)
    target = base + normals(base) * ((left + right) / 2)[:, None]
    weight = np.where(s < 5900, 0.002, 0.012)
    for a, b in cfg["loose"]:
        weight[(s > a) & (s < b)] *= 0.01
    for at, reach in cfg["corners"]:
        weight[np.abs(s - at) < reach] = 1e-7
    line = smooth_path(target, weight, 1000.0)
    d = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(line, axis=0).T))])
    t = np.linspace(0.0, d[-1], int(round(d[-1])) + 1)
    line = np.column_stack([np.interp(t, d, line[:, k]) for k in (0, 1)])
    at = np.interp(t, d, s)                      # metre of the map line for every metre of ours
    width = gaussian_filter1d(np.interp(at, s, left - right), 4.0)
    # How far the middle of the ribbon ends up from the middle of the paved road.
    tree = cKDTree(resample(target, 0.05))
    off = tree.query(line)[0]
    return line, width, at, off, base


def carry(z, known, spacing=1.0):
    """Fills unknown stretches with a curve that keeps height and slope at both ends."""
    z = z.copy()
    i = 0
    while i < len(z):
        if known[i]:
            i += 1
            continue
        j = i
        while j < len(z) and not known[j]:
            j += 1
        a, b, k = i - 1, j, 25
        ga = np.polyfit(np.arange(a - k, a + 1), z[a - k:a + 1], 1)[0]
        gb = np.polyfit(np.arange(b, b + k + 1), z[b:b + k + 1], 1)[0]
        h = b - a
        t = (np.arange(i, j) - a) / h
        z[i:j] = (2 * t**3 - 3 * t**2 + 1) * z[a] + (t**3 - 2 * t**2 + t) * h * ga + (3 * t**2 - 2 * t**3) * z[b] + (t**3 - t**2) * h * gb
        i = j
    return z


def heights(line, width, at, covered):
    """Height of the middle and slope across (rise to the left) from ground-class points on the road."""
    p = np.load(os.path.join(OUT, "near_points.npz"))
    m = p["cls"] == 2
    x, y, z = p["x"][m], p["y"][m], p["z"][m].astype(float)
    n = normals(line)
    i = cKDTree(line).query(np.column_stack([x, y]))[1]
    off = (x - line[i, 0]) * n[i, 0] + (y - line[i, 1]) * n[i, 1]
    on = np.abs(off) < np.minimum(width[i] / 2 - 0.7, 5.0)
    i, off, z = i[on], off[on], z[on]
    order = np.argsort(i, kind="stable")
    i, off, z = i[order], off[order], z[order]
    first = np.searchsorted(i, np.arange(len(line) + 1))
    mid, rise, count = np.full(len(line), np.nan), np.full(len(line), np.nan), np.zeros(len(line), int)
    for k in range(len(line)):                   # a plane through the points of 5 m of road, odd ones dropped
        a, b = first[max(k - 2, 0)], first[min(k + 3, len(line))]
        o, h, l = off[a:b], z[a:b], i[a:b] - k
        if b - a < 25:
            continue
        keep = np.abs(h - np.median(h)) < 0.6
        for _ in range(3):
            A = np.column_stack([np.ones(keep.sum()), o[keep], l[keep]])
            c = np.linalg.lstsq(A, h[keep], rcond=None)[0]
            r = h - c[0] - c[1] * o - c[2] * l
            keep = np.abs(r) < max(2.5 * 1.48 * np.median(np.abs(r[keep])), 0.03)
        mid[k], rise[k], count[k] = c[0], c[1], keep.sum()
    known = np.isfinite(mid)
    for a, b, *_ in covered:
        known[(at > a) & (at < b)] = False
    print(f"  laser points on {known.mean() * 100:.1f} % of the road, {np.median(count[known]):.0f} in every 5 m")
    z = carry(np.where(known, mid, 0.0), known)
    s = np.arange(len(line))
    rise = np.interp(s, s[known], rise[known])
    return gaussian_filter1d(z, 4.0), gaussian_filter1d(rise, 8.0), known, mid


def main():
    from elevation import open_source
    cfg = config()
    line, width, at, off, _ = centre(cfg)
    z, rise, known, raw = heights(line, width, at, cfg["covered"])
    bank = -np.degrees(np.arctan(rise))
    k = gaussian_filter1d(curvature(line, 1.0), 3.0)
    ground = open_source({"elevation": cfg["elevation"], "epsg": EPSG}, RAW).profile(line, 1.0)
    over = z - ground > 1.2
    bridges, i = [], 0
    while i < len(line):
        if over[i] and known[i]:
            j = i
            while j + 1 < len(line) and over[j + 1:j + 7].any():
                j += 1
            if j - i >= 4:
                bridges.append([i - 1, j + 1])
            i = j
        i += 1
    where = lambda v: int(np.abs(at - v).argmin())
    covered = [[where(a), where(b), kind, name] for a, b, kind, name in cfg["covered"]]
    roads = [[where(a), where(b), name] for a, b, name in cfg["roads"]]
    np.savez(os.path.join(OUT, "road.npz"), line=line, z=z, width=width, bank=bank, at=at, known=known, raw=raw, ground=ground, off=off, curve=k)
    start = cfg["lead_in_m"]
    ox, oy = np.round(line[start])
    with open(os.path.join(OUT, "centerline.json"), "w") as f:
        json.dump({"spacing": 1.0, "x": np.round(line[:, 0] - ox, 2).tolist(), "y": np.round(z, 2).tolist(), "z": np.round(oy - line[:, 1], 2).tolist(),
                   "bank_deg": np.round(bank, 2).tolist(), "width": np.round(width, 2).tolist()}, f, separators=(",", ":"))
    info = {"origin": {"epsg": EPSG, "easting": float(ox), "northing": float(oy)}, "start_dist": float(start), "finish_dist": float(len(line) - 1 - cfg["run_out_m"]),
            "bridges": bridges, "covered": covered, "roads": roads}
    with open(os.path.join(OUT, "road.json"), "w", encoding="utf-8") as f:
        json.dump(info, f, indent=1, ensure_ascii=False)
    g = np.gradient(z)
    print(f"  {(len(line) - 1) / 1000:.2f} km, {z.min():.1f} to {z.max():.1f} m, steepest {np.abs(g).max() * 100:.1f} % at {np.abs(g).argmax()} m")
    print(f"  width {width.min():.1f} to {width.max():.1f} m, median {np.median(width):.1f}; crossfall up to {np.abs(bank).max():.1f} degrees")
    print(f"  middle of the ribbon to middle of the paved road: median {np.median(off):.2f}, 95 % under {np.percentile(off, 95):.2f}, most {off.max():.2f} m at {off.argmax()} m")
    print(f"  smoothing moved the heights by {np.nanpercentile(np.abs(z - raw)[known], 99) * 100:.0f} cm at the 99th percentile")
    sh = np.abs(np.gradient(g))
    print(f"  sharpest crest or dip: radius {1 / sh.max():.0f} m at {sh.argmax()} m")
    r = 1 / np.maximum(np.abs(k), 1e-6)
    j = np.where((r < 60) & (r <= np.minimum(np.roll(r, 1), np.roll(r, -1))))[0]
    print("  bends under 60 m radius:", [(int(q), int(r[q])) for q in j])
    print("  bridges:", bridges)
    for a, b, name in roads:
        print(f"   {a:6d} to {b:6d}  {name:26s} width {width[a:b].min():.1f} to {width[a:b].max():.1f}, steepest {np.abs(g[a:b]).max() * 100:.1f} %")


if __name__ == "__main__":
    main()
