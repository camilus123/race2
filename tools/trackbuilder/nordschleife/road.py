"""The lap itself: position, width, height and crossfall every metre, closed without a seam.

    python -X utf8 road.py        (after near_points.py, strips.py, edges.py)

The line runs midway between the edges of the asphalt. Height and crossfall come from the laser points on the
asphalt, on the lap's own bridges from the points of the deck. The crossfall is the straight slope from edge to
edge; where the real surface is hollow, above all in the Karussell, road.npz also keeps its true shape.
Writes centerline.json in the game's format with "closed", road.json, and road.npz for the other tools."""
from common import *
import json
import numpy as np
from scipy.ndimage import gaussian_filter1d
from scipy.spatial import cKDTree
from edges import config
from loop import curvature, grad, map_loop, normals, round_resample, smooth_loop
from strips import ACROSS, FINE, HALF, layout, medians

wrap = lambda v, s: gaussian_filter1d(v, s, axis=0, mode="wrap")


def decks_mask(at, decks, n_base):
    on = np.zeros(len(at), bool)
    for a, b in decks:
        on |= ((at - a) % n_base) <= (b - a)
    return on


def main():
    cfg = config()
    base = np.load(os.path.join(OUT, "strips.npz"))["line"]
    e = np.load(os.path.join(OUT, "edges.npz"))
    left, right = e["left"], e["right"]
    nb = normals(base)
    middle = base + nb * ((left + right) / 2)[:, None]
    rough = round_resample(middle, 1.0)
    line = smooth_loop(rough, np.full(len(rough), 0.02), 300.0)
    line = round_resample(line, 1.0)
    n = len(line)
    at = cKDTree(base).query(line)[1]                 # metre of the map's line for every metre of ours
    nl = normals(line)
    # The edges again, now measured from the finished line.
    eL, eR = base + nb * left[:, None], base + nb * right[:, None]
    dense = lambda p: round_resample(p, 0.1)
    dl, dr = cKDTree(dense(eL)).query(line)[0], cKDTree(dense(eR)).query(line)[0]
    width = wrap(dl + dr, 2.0)
    off = (dl - dr) / 2                                # how far the middle of the asphalt lies from our line
    decks = decks_mask(at, cfg["decks"], len(base))

    p = np.load(os.path.join(OUT, "near_points.npz"))
    i, o = layout(line, p["x"], p["y"])
    col = np.round((o + HALF) / FINE).astype(int)
    ok = (col >= 0) & (col < len(ACROSS)) & np.where(decks[i], p["cls"] == 20, p["cls"] == 2)
    shape = (n, len(ACROSS))
    z, count = medians(i[ok] * shape[1] + col[ok], p["z"][ok], shape[0] * shape[1])
    z = z.reshape(shape).astype(float)
    inside = np.abs(ACROSS)[None, :] < (width / 2 - 0.4)[:, None]
    z = np.where(inside, z, np.nan)

    mid, rise, spread = np.full(n, np.nan), np.full(n, np.nan), np.full(n, np.nan)
    for k in range(n):                                 # a plane through the cells of 3 m of road, odd ones dropped
        rows = np.arange(k - 1, k + 2)
        h = z[rows % n]
        m = np.isfinite(h)
        if m.sum() < 30 or np.ptp(ACROSS[np.where(m)[1]]) < 0.6 * width[k]:
            continue
        r, c = np.where(m)
        h, l, x = h[m], rows[r] - k, ACROSS[c]
        keep = np.abs(h - np.median(h)) < 1.6
        for _ in range(3):
            A = np.column_stack([np.ones(keep.sum()), x[keep], l[keep]])
            q = np.linalg.lstsq(A, h[keep], rcond=None)[0]
            res = h - q[0] - q[1] * x - q[2] * l
            keep = np.abs(res) < max(3.0 * 1.48 * np.median(np.abs(res[keep])), 0.04)
        mid[k], rise[k], spread[k] = q[0], q[1], np.sqrt(np.mean(res[keep] ** 2))
    # Where a deck begins, or a bridge above hides the road, a plane may have been laid through something else.
    from scipy.ndimage import median_filter
    s = np.arange(n)
    for reach, most in ((20, 0.6), (8, 0.15)):
        ok_ = np.isfinite(mid)
        calm = median_filter(np.interp(s, s[ok_], mid[ok_], period=n), 2 * reach + 1, mode="wrap")
        lean = median_filter(np.interp(s, s[ok_], rise[ok_], period=n), 2 * reach + 1, mode="wrap")
        odd = (np.abs(mid - calm) > most) | (np.abs(rise - lean) > 0.06)
        mid[odd] = rise[odd] = np.nan
    known = np.isfinite(mid)
    z[~known] = np.nan
    gone = np.where(~known)[0]
    print("  height carried through from both ends at", [(int(q[0]), int(q[-1])) for q in np.split(gone, np.where(np.diff(gone) > 1)[0] + 1) if len(q)])
    fill = lambda v: np.interp(s, s[known], v[known], period=n)
    height = wrap(fill(mid), 2.0)
    slope_across = wrap(fill(rise), 3.0)
    bank = -np.degrees(np.arctan(slope_across))

    # How far the true surface leaves that plane, 1 m bins across, evened over 5 m along.
    plane = height[:, None] + slope_across[:, None] * ACROSS[None, :]
    rest = z - plane
    hollow = np.full((n, 13), np.nan)
    for c, x in enumerate(range(-6, 7)):
        m = np.abs(ACROSS - x) < 0.51
        import warnings
        with warnings.catch_warnings():
            warnings.simplefilter("ignore", RuntimeWarning)
            hollow[:, c] = np.nanmedian(rest[:, m], axis=1)
    worst = np.nan_to_num(np.abs(hollow)).max(axis=1)
    np.savez_compressed(os.path.join(OUT, "road.npz"), line=line, z=height, width=width, bank=bank, at=at, off=off, decks=decks, known=known,
                        raw=mid, curve=curvature(line), hollow=hollow, cells=np.where(np.isfinite(z), z, 0).astype(np.float32), cells_ok=np.isfinite(z))

    step = float(np.hypot(*(np.roll(line, -1, axis=0) - line).T).mean())
    length = n * step
    parts = []
    _, ways, total = map_loop()
    first = cKDTree(line)
    from loop import cumulative
    raw = map_loop()[0]
    d = cumulative(np.vstack([raw, raw[:1]]))
    for a, name, w, bridge in ways:
        here = [np.interp(a, d, np.append(raw[:, k], raw[0, k])) for k in (0, 1)]
        parts.append([int(first.query(here)[1]), name, bridge])
    parts[0][0] = 0
    names = []
    for a, name, _ in parts:
        if name and name != "Nürburgring Nordschleife" and (not names or names[-1][1] != name):
            names.append([a, name])
    runs = [q for q in np.split(np.where(decks)[0], np.where(np.diff(np.where(decks)[0]) > 1)[0] + 1)]
    start = cfg["start"]
    ox, oy = (float(v) for v in np.round(line[start]))
    marks = [round(start + length * (k + 1) / (cfg["checkpoints"] + 1), 1) for k in range(cfg["checkpoints"])]
    with open(os.path.join(OUT, "centerline.json"), "w") as f:
        json.dump({"spacing": round(step, 6), "closed": True, "x": np.round(line[:, 0] - ox, 2).tolist(), "y": np.round(height, 3).tolist(),
                   "z": np.round(oy - line[:, 1], 2).tolist(), "bank_deg": np.round(bank, 2).tolist(), "width": np.round(width, 2).tolist()}, f, separators=(",", ":"))
    with open(os.path.join(OUT, "road.json"), "w", encoding="utf-8") as f:
        json.dump({"origin": {"epsg": EPSG, "easting": ox, "northing": oy}, "closed": True, "length_m": round(length, 1), "start_dist": float(start),
                   "checkpoints": marks, "bridges": [[int(q[0]), int(q[-1])] for q in runs], "names": names}, f, indent=1, ensure_ascii=False)

    g = grad(height)
    lo, hi = int(height.argmin()), int(height.argmax())
    name_at = lambda m: [q[1] for q in names if q[0] <= m][-1]
    print(f"  {length:.1f} m round, {n} points {step:.4f} m apart; the gap from last to first is {np.hypot(*(line[0] - line[-1])):.3f} m")
    print(f"  {height[lo]:.1f} m at {lo} ({name_at(lo)}) to {height[hi]:.1f} m at {hi} ({name_at(hi)}): {height[hi] - height[lo]:.1f} m apart")
    print(f"  steepest up {g.max() * 100:.1f} % at {g.argmax()} ({name_at(g.argmax())}), down {g.min() * 100:.1f} % at {g.argmin()} ({name_at(g.argmin())})")
    print(f"  climbs {np.clip(np.diff(wrap(height, 10)), 0, None).sum():.0f} m in all")
    print(f"  width {width.min():.1f} to {width.max():.1f} m, middle value {np.median(width):.1f}")
    print(f"  our line to the middle of the asphalt: middle value {np.median(np.abs(off)):.2f}, 95 % under {np.percentile(np.abs(off), 95):.2f}, most {np.abs(off).max():.2f} m at {np.abs(off).argmax()}")
    print(f"  heights from points on {known.mean() * 100:.1f} %; points lie {np.nanmedian(spread) * 100:.1f} cm from the plane (middle value), smoothing moved the height by {np.nanpercentile(np.abs(height - mid), 99) * 100:.1f} cm (99 %), {np.nanmax(np.abs(height - mid)) * 100:.1f} cm (most)")
    print(f"  crossfall {bank.min():.1f} to {bank.max():.1f} degrees")
    print(f"  seam: height {height[-1]:.3f} to {height[0]:.3f}, bank {bank[-1]:.2f} to {bank[0]:.2f}, width {width[-1]:.2f} to {width[0]:.2f}")
    far = np.where(worst > 0.12)[0]
    print("  surface more than 12 cm off a flat crossfall:", [(int(q[0]), int(q[-1]), name_at(q[0]), f"{np.nanmax(worst[q]):.2f} m") for q in np.split(far, np.where(np.diff(far) > 8)[0] + 1) if len(q) > 3])
    k = wrap(curvature(line), 2.0)
    r = 1 / np.maximum(np.abs(k), 1e-6)
    tight = np.where((r < 60) & (r <= np.roll(r, 1)) & (r <= np.roll(r, -1)))[0]
    print("  bends under 60 m radius:", [(int(q), name_at(q), "L" if k[q] > 0 else "R", int(r[q])) for q in tight])
    v = np.gradient(np.gradient(wrap(height, 3)))
    crest = np.argsort(v)[:400]
    got = []
    for q in crest:
        if all(abs(q - a) > 60 for a in got):
            got.append(int(q))
    print("  sharpest crests:", [(q, name_at(q), f"radius {-1 / v[q]:.0f} m") for q in got[:10]])


if __name__ == "__main__":
    main()
