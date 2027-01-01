"""The ground around the lap: 2 m heights near it, 20 m heights out to the hills.

    python -X utf8 terrain.py        (after road.py)

The near ground is brought to just below the track, except under the lap's own bridges, where it stays as it
is. Writes terrain_near.r16, terrain_far.r16 and terrain.json in the game's format."""
from common import *
import glob, json, math, re
import numpy as np
import rasterio
from scipy.ndimage import distance_transform_edt
from scipy.spatial import cKDTree
from edges import config
from elevation import Raster, Tiles
from loop import normals


def dgm_tiles():
    out = {}
    for f in glob.glob(os.path.join(RAW, "dgm1", "*.tif")):
        e, n = (int(v) for v in re.search(r"_32_(\d+)_(\d+)_1_", os.path.basename(f)).groups())
        out[(e, n)] = f
    return out


def block_mean(x0, y0, x1, y1, res, files):
    """Means over res x res metres of the 1 m model (its values stand for whole square metres), NaN where there is none."""
    w, h = int(round((x1 - x0) / res)), int(round((y1 - y0) / res))
    total, count = np.zeros((h, w)), np.zeros((h, w), int)
    for (e, n), f in files.items():
        if e * 1000 + 1000 <= x0 or e * 1000 >= x1 or n * 1000 + 1000 <= y0 or n * 1000 >= y1:
            continue
        with rasterio.open(f) as d:
            a = d.read(1)
            left, top = int(round(d.bounds.left)), int(round(d.bounds.top))
        ok = a > -1000
        r, c = np.where(ok)
        gc = np.floor((left + c + 0.5 - x0) / res).astype(int)
        gr = np.floor((y1 - (top - r - 0.5)) / res).astype(int)
        m = (gc >= 0) & (gc < w) & (gr >= 0) & (gr < h)
        key = gr[m] * w + gc[m]
        total += np.bincount(key, a[r[m], c[m]].astype(float), w * h).reshape(h, w)
        count += np.bincount(key, minlength=w * h).reshape(h, w)
    return np.where(count * 2 > res * res, total / np.maximum(count, 1), np.nan)


def main():
    cfg = config()
    tc, ec = cfg["terrain"], cfg["elevation"]
    d = np.load(os.path.join(OUT, "road.npz"))
    with open(os.path.join(OUT, "road.json"), encoding="utf-8") as f:
        info = json.load(f)
    line, z, width, bank = d["line"], d["z"], d["width"], d["bank"]
    files = dgm_tiles()
    res, mg = tc["near_res_m"], tc["near_margin_m"]
    block = tc["chunk_cells"] * res
    nx0, ny0 = (math.floor((line[:, k].min() - mg) / block) * block for k in (0, 1))
    nx1, ny1 = (math.ceil((line[:, k].max() + mg) / block) * block + res for k in (0, 1))
    h = block_mean(nx0, ny0, nx1, ny1, res, files)
    gaps = np.isnan(h)
    fres, fm = tc["far_res_m"], tc["far_margin_m"]
    fx0, fy0 = math.floor((nx0 - fm) / fres) * fres, math.floor((ny0 - fm) / fres) * fres
    fx1, fy1 = math.ceil((nx1 + fm) / fres) * fres, math.ceil((ny1 + fm) / fres) * fres
    fine = block_mean(fx0, fy0, fx1, fy1, fres, files)
    cop = Tiles(RAW, EPSG, {"folder": "dgm1", "reach_m": 0, "blocks": []})._copernicus(fx0, fy0, fx1, fy1, fres)
    # The satellite's heights include the trees: the middle half of the differences, taken over all kinds of land.
    both = np.isfinite(fine) & np.isfinite(cop)
    lift = float(np.median((fine - cop)[both]))
    inside = distance_transform_edt(np.isfinite(fine)) * fres
    t = np.clip(inside / ec["edge_m"], 0, 1)
    t = t * t * (3 - 2 * t)
    far = np.where(np.isfinite(fine), np.nan_to_num(fine) * t + (cop + lift) * (1 - t), cop + lift)

    rows, cols = h.shape
    kind = d["decks"].astype(np.uint8)                # 1 on a bridge
    reach = width.max() / 2 + tc["shoulder_m"] + tc["blend_m"]
    k = int(math.ceil(reach / res)) + 1
    c0, r0 = ((line[:, 0] - nx0) / res).astype(int), ((ny1 - line[:, 1]) / res).astype(int)
    near_road = np.zeros(h.shape, bool)
    for c, r in set(zip(c0.tolist(), r0.tolist())):
        near_road[r - k:r + k + 1, c - k:c + k + 1] = True
    r, c = np.where(near_road)
    p = np.column_stack([nx0 + (c + 0.5) * res, ny1 - (r + 0.5) * res])
    dist, i = cKDTree(line).query(p)
    side = ((p - line[i]) * normals(line)[i]).sum(axis=1)
    flat = width[i] / 2 + tc["shoulder_m"]
    t = np.clip((dist - flat) / tc["blend_m"], 0, 1)
    t = t * t * (3 - 2 * t)
    level = z[i] - np.tan(np.radians(bank[i])) * np.clip(side, -flat, flat) - tc["drop_m"]
    fit = (kind[i] == 0) & (t < 1)
    natural = h[r, c].copy()
    h[r[fit], c[fit]] = (level * (1 - t) + natural * t)[fit]
    moved = (natural - level - tc["drop_m"])[fit & (np.abs(side) < width[i] / 2 - 1)]

    def write(name, a):
        off = -20.0
        scale = max(0.005, (float(a.max()) - off) / 65000.0)
        np.clip(np.round((a - off) / scale), 0, 65535).astype("<u2").tofile(os.path.join(OUT, name))
        return {"file": name, "rows": a.shape[0], "cols": a.shape[1], "height_offset": off, "height_scale": scale}

    ox, oy = info["origin"]["easting"], info["origin"]["northing"]
    nm = write("terrain_near.r16", h)
    nm.update({"res": res, "x": nx0 + res / 2 - ox, "z": -(ny1 - res / 2 - oy), "chunk_cells": tc["chunk_cells"]})
    fmeta = write("terrain_far.r16", far)
    fmeta.update({"res": fres, "x": fx0 + fres / 2 - ox, "z": -(fy1 - fres / 2 - oy)})
    with open(os.path.join(OUT, "terrain.json"), "w") as f:
        json.dump({"terrain_near": nm, "terrain_far": fmeta}, f, indent=1)
    np.savez(os.path.join(OUT, "terrain_near.npz"), h=h.astype(np.float32), x0=nx0, y1=ny1, res=res)
    print(f"  near {cols} x {rows} at {res:g} m ({rows * cols * 2 / 1e6:.0f} MB), {h.min():.0f} to {h.max():.0f} m, {int(gaps.sum())} gaps; far {far.shape[1]} x {far.shape[0]} at {fres:g} m, {far.min():.0f} to {far.max():.0f} m, {int(np.isnan(far).sum())} gaps")
    print(f"  satellite heights moved by {lift:.1f} m to meet the scan's model")
    print(f"  the state's 1 m model on the asphalt minus our height: middle value {np.median(moved) * 100:.1f} cm, 98 % between {np.percentile(moved, 1) * 100:.0f} and {np.percentile(moved, 99) * 100:.0f} cm")
    # Ground poking through the track, sampled the way the game does it.
    R, n = Raster(h, nx0, ny1, res), normals(line)
    over = np.full(len(line), -9.0)
    for f in np.linspace(-1, 1, 9):
        o = f * width / 2
        q = line + n * o[:, None]
        over = np.maximum(over, R.sample(q[:, 0], q[:, 1]) - (z - np.tan(np.radians(bank)) * o))
    bad = np.where((over > -0.02) & (kind == 0))[0]
    print(f"  ground above the track at {len(bad)} m {bad[:12].tolist()}")
    tree = cKDTree(line)
    ch = tc["chunk_cells"]
    yy, xx = np.indices((rows // ch, cols // ch))
    mid = np.column_stack([nx0 + (xx.ravel() + 0.5) * block, ny1 - (yy.ravel() + 0.5) * block])
    print(f"  {int((tree.query(mid)[0] < mg + block * 0.7).sum())} of {len(mid)} ground chunks lie within {mg} m of the track")
    # Where two stretches of the lap come close: it decides how the game tells places on the road apart.
    N, close = len(line), []
    for a, b in tree.query_pairs(45):
        gap = min(b - a, N - (b - a))
        if gap > 150:
            close.append((float(np.hypot(*(line[a] - line[b]))), a, b, float(abs(z[a] - z[b]))))
    close.sort()
    shown = []
    for q in close:
        if all(abs(q[1] - w[1]) > 200 for w in shown):
            shown.append(q)
    print("  stretches within 45 m of each other:", [f"{q[1]} and {q[2]}: {q[0]:.0f} m apart, {q[3]:.1f} m in height" for q in shown[:10]])


if __name__ == "__main__":
    main()
