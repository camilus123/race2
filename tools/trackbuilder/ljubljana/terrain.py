"""The ground around the driven line: 2 m heights near it, 20 m heights out to the hills.

    python tools/trackbuilder/ljubljana/terrain.py        (after road.py)

The near ground is brought to just below the road, except where the road is on a bridge (the ground stays
as it is below), in a tunnel (the hill stays on top) or under a bridge or the railway. Writes
terrain_near.r16, terrain_far.r16 and terrain.json in the game's format."""
from common import *
import json, math
import numpy as np
from scipy.spatial import cKDTree
from elevation import open_source
from road import config
from refine import normals


def main():
    cfg = config()
    tc = cfg["terrain"]
    d = np.load(os.path.join(OUT, "road.npz"))
    info = json.load(open(os.path.join(OUT, "road.json"), encoding="utf-8"))
    line, z, width, bank = d["line"], d["z"], d["width"], d["bank"]
    source = open_source({"elevation": cfg["elevation"], "epsg": EPSG}, RAW)
    res, mg = tc["near_res_m"], tc["near_margin_m"]
    block = tc["chunk_cells"] * res
    nx0, ny0 = (math.floor((line[:, k].min() - mg) / block) * block for k in (0, 1))
    nx1, ny1 = (math.ceil((line[:, k].max() + mg) / block) * block + res for k in (0, 1))
    near = source.grid(nx0, ny0, nx1, ny1, res, "near")
    fres, fm = tc["far_res_m"], tc["far_margin_m"]
    fx0, fy0 = math.floor((nx0 - fm) / fres) * fres, math.floor((ny0 - fm) / fres) * fres
    fx1, fy1 = math.ceil((nx1 + fm) / fres) * fres, math.ceil((ny1 + fm) / fres) * fres
    far = source.grid(fx0, fy0, fx1, fy1, fres, "far")

    h = near.data.copy()
    rows, cols = h.shape
    kind = np.zeros(len(line), np.uint8)           # 0 on the ground, 1 bridge, 2 tunnel, 3 below something
    for a, b in info["bridges"]:
        kind[a:b + 1] = 1
    for a, b, what, _ in info["covered"]:
        kind[a:b + 1] = 2 if what == "tunnel" else 3
    # Cells near the road, each with its nearest point of the line.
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
    t = np.clip((dist - flat) / tc["blend_m"], 0.0, 1.0)
    t = t * t * (3 - 2 * t)
    level = z[i] - np.tan(np.radians(bank[i])) * np.clip(side, -flat, flat) - tc["drop_m"]
    fit = np.isin(kind[i], (0, 3)) & (t < 1.0)
    natural = h[r, c].copy()
    h[r[fit], c[fit]] = (level * (1 - t) + natural * t)[fit]
    moved = np.abs(h[r, c] - natural)[fit & (t == 0) & (kind[i] == 0)] - tc["drop_m"]

    def write(name, a):
        off = -20.0
        scale = max(0.005, (float(a.max()) - off) / 65000.0)
        np.clip(np.round((a - off) / scale), 0, 65535).astype("<u2").tofile(os.path.join(OUT, name))
        return {"file": name, "rows": a.shape[0], "cols": a.shape[1], "height_offset": off, "height_scale": scale}

    ox, oy = info["origin"]["easting"], info["origin"]["northing"]
    nm = write("terrain_near.r16", h)
    nm.update({"res": res, "x": nx0 + res / 2 - ox, "z": -(ny1 - res / 2 - oy), "chunk_cells": tc["chunk_cells"]})
    fmeta = write("terrain_far.r16", far.data)
    fmeta.update({"res": fres, "x": fx0 + fres / 2 - ox, "z": -(fy1 - fres / 2 - oy)})
    with open(os.path.join(OUT, "terrain.json"), "w") as f:
        json.dump({"terrain_near": nm, "terrain_far": fmeta}, f, indent=1)
    np.savez(os.path.join(OUT, "terrain_near.npz"), h=h.astype(np.float32), x0=nx0, y1=ny1, res=res)
    print(f"  near {cols} x {rows} at {res:g} m ({os.path.getsize(os.path.join(OUT, 'terrain_near.r16')) / 1e6:.0f} MB), {h.min():.0f} to {h.max():.0f} m; "
          f"far {far.data.shape[1]} x {far.data.shape[0]} at {fres:g} m, to {far.data.max():.0f} m")
    print(f"  gaps in the near ground: {int((~np.isfinite(h)).sum())}")
    print(f"  ground under the road moved by {np.median(moved) * 100:.0f} cm (median), {np.percentile(moved, 99) * 100:.0f} cm (99th percentile) besides the drop")
    # Ground poking through the road: sampled the way the game does it, across the whole width.
    from elevation import Raster
    R = Raster(h, nx0, ny1, res)
    n = normals(line)
    worst = np.full(len(line), -9.0)
    for f in np.linspace(-1, 1, 9):
        o = f * width / 2
        q = line + n * o[:, None]
        worst = np.maximum(worst, R.sample(q[:, 0], q[:, 1]) - (z - np.tan(np.radians(bank)) * o))
    bad = np.where((worst > -0.02) & np.isin(kind, (0, 3)))[0]
    print(f"  ground above the road surface at {len(bad)} m of the open road {bad[:12].tolist()}")
    np.save(os.path.join(OUT, "kind.npy"), kind)
    # A chunk is needed only near the road; the rest of the rectangle could be left out.
    ch = tc["chunk_cells"]
    m = np.zeros((rows // ch, cols // ch), bool)
    yy, xx = np.indices(m.shape)
    mid = np.column_stack([nx0 + (xx.ravel() + 0.5) * block, ny1 - (yy.ravel() + 0.5) * block])
    print(f"  {int((cKDTree(line).query(mid)[0] < mg + block * 0.7).sum())} of {m.size} ground chunks lie within {mg} m of the road")


if __name__ == "__main__":
    main()
