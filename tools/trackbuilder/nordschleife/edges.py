"""The edges of the asphalt along the whole lap, read off the scan's reflectance: asphalt sends back about
a quarter of what grass or a white line does.

Writes edges.npz: left and right edge in metres from the map's line (+ = left), and where each was seen."""
from common import *
import json
import numpy as np
from scipy.ndimage import gaussian_filter1d, generic_filter, median_filter
from strips import ACROSS, FINE


def config():
    with open(os.path.join(HERE, "draft.json"), encoding="utf-8") as f:
        return json.load(f)


def along_median(a, reach):
    """Running middle value along the lap, NaN left out, without a seam."""
    n = len(a)
    pad = np.vstack([a[-reach:], a, a[:reach]])
    win = np.lib.stride_tricks.sliding_window_view(pad, 2 * reach + 1, axis=0)
    with np.errstate(all="ignore"):
        import warnings
        warnings.simplefilter("ignore", RuntimeWarning)
        return np.nanmedian(win, axis=2)[:n]


def find(cfg):
    d = np.load(os.path.join(OUT, "strips.npz"))
    r = np.where(d["ground_n"] > 0, d["ground_r"], np.nan)
    for a, b in cfg["decks"]:             # on a bridge the road itself is not among the ground points
        k = np.arange(a, b + 1) % len(r)
        r[k] = np.where(d["other_n"][k] > 0, d["other_r"][k], np.nan)
    for a, b, lo, hi in cfg["concrete"]:       # bright slabs inside the two carousels: as dark as asphalt from here on
        k = np.arange(a, b + 1) % len(r)
        m = (ACROSS >= lo) & (ACROSS <= hi)
        r[np.ix_(k, m)] = -9.5
    s = along_median(r, 3)
    n, zero = len(s), len(ACROSS) // 2
    left, right = np.full(n, np.nan), np.full(n, np.nan)
    limit = cfg["bright_db"]
    for i in range(n):
        row = s[i]
        seed = [j for j in range(zero - 12, zero + 13) if row[j] < limit - 1.0]
        if not seed:
            continue
        j = min(seed, key=lambda q: abs(q - zero))
        for way, out in ((1, left), (-1, right)):
            q = j
            while 0 <= q + way < len(row) and not row[q + way] > limit:
                q += way
            if 0 <= q + way < len(row) and np.isfinite(row[q]):
                # Between the two cells, where the value passes the limit.
                f = np.clip((limit - row[q]) / max(row[q + way] - row[q], 0.1), 0, 1)
                out[i] = ACROSS[q] + way * f * FINE
    return left, right


def steady(v, usual):
    """Leaves out what lies far from the running middle value: aprons, side roads, gaps in the scan."""
    n = len(v)
    i = np.arange(n)
    for reach, most in ((61, 1.1), (12, 0.6)):
        ok = np.isfinite(v)
        full = np.interp(i, i[ok], v[ok], period=n)
        calm = median_filter(full, 2 * reach + 1, mode="wrap")
        v = np.where(np.abs(v - calm) > most, np.nan, v)
    return v


def main():
    cfg = config()
    left, right = find(cfg)
    raw = left.copy(), right.copy()
    n = len(left)
    for side, a, b in cfg["unclear"]:          # an apron, a pit exit or a side road opens there without a line
        (left if side == "l" else right)[np.arange(a, b + 1) % n] = np.nan
    left, right = steady(left, 4), steady(right, -4)
    seen = np.isfinite(left), np.isfinite(right)
    i = np.arange(n)
    fill = lambda v, ok: gaussian_filter1d(np.interp(i, i[ok], v[ok], period=n), 2.0, mode="wrap")
    l, r = fill(left, seen[0]), fill(right, seen[1])
    np.savez(os.path.join(OUT, "edges.npz"), raw_left=raw[0], raw_right=raw[1], left=l, right=r, seen_left=seen[0], seen_right=seen[1])
    print(f"  edge seen on {seen[0].mean() * 100:.1f} % (left) and {seen[1].mean() * 100:.1f} % (right) of the lap")
    for name, ok in (("left", seen[0]), ("right", seen[1])):
        gone = np.where(~ok)[0]
        runs = [q for q in np.split(gone, np.where(np.diff(gone) > 1)[0] + 1) if len(q) >= 12]
        print(f"  {name} edge filled in from both ends over 12 m or more:", [(int(q[0]), int(q[-1])) for q in runs])
    w = l - r
    print(f"  width {w.min():.1f} to {w.max():.1f} m, middle value {np.median(w):.1f}")


if __name__ == "__main__":
    main()
