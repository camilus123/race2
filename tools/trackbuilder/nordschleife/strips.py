"""The laser scan laid out along the map's line: one row a metre, one column every 0.25 m across.

Writes strips.npz: ground height and reflectance across the track, and how many points each value rests on.
Later steps find the edges of the asphalt in it, where the reflectance jumps to that of grass."""
from common import *
import numpy as np
from scipy.spatial import cKDTree
from loop import curvature, map_loop, normals, round_resample, smooth_loop

HALF, FINE = 13.0, 0.25
ACROSS = np.arange(-HALF, HALF + 0.01, FINE)          # metres, + = left


def base_line():
    """The map's corners rounded a little. All later steps measure from here."""
    raw = round_resample(map_loop()[0], 1.0)
    return round_resample(smooth_loop(raw, np.full(len(raw), 0.02), 100.0), 1.0)


def layout(line, x, y):
    """Metre of the line and metres to its left for each point."""
    n = normals(line)
    i = cKDTree(line).query(np.column_stack([x, y]), workers=2)[1]
    return i, (x - line[i, 0]) * n[i, 0] + (y - line[i, 1]) * n[i, 1]


def medians(key, value, size):
    """The middle value of every group, NaN for an empty one, and the size of the groups."""
    order = np.lexsort((value, key))
    k, v = key[order], value[order]
    first = np.searchsorted(k, np.arange(size + 1))
    count = np.diff(first)
    out = np.full(size, np.nan, np.float32)
    ok = count > 0
    out[ok] = v[(first[:-1] + count // 2)[ok]]
    return out, count


def main():
    line = base_line()
    p = np.load(os.path.join(OUT, "near_points.npz"))
    i, off = layout(line, p["x"], p["y"])
    col = np.round((off + HALF) / FINE).astype(int)
    ok = (col >= 0) & (col < len(ACROSS))
    shape = (len(line), len(ACROSS))
    out = {"line": line}
    for name, cls in (("ground", 2), ("other", 20)):
        m = ok & (p["cls"] == cls)
        key = i[m] * shape[1] + col[m]
        z, n = medians(key, p["z"][m], shape[0] * shape[1])
        r, _ = medians(key, p["refl"][m], shape[0] * shape[1])
        out.update({name + "_z": z.reshape(shape), name + "_r": r.reshape(shape), name + "_n": n.reshape(shape).astype(np.uint16)})
    np.savez_compressed(os.path.join(OUT, "strips.npz"), **out)
    mid = np.abs(ACROSS) < 3
    print(f"  {len(line)} m; ground seen in {np.mean(out['ground_n'][:, mid] > 0) * 100:.1f} % of the cells on the road")
    empty = np.where((out["ground_n"][:, mid] > 0).mean(axis=1) < 0.3)[0]
    runs = np.split(empty, np.where(np.diff(empty) > 3)[0] + 1)
    print("  hardly any ground on the road at", [(int(r[0]), int(r[-1])) for r in runs if len(r)])


if __name__ == "__main__":
    main()
