"""Pictures of the draft to look at: the lap on its hills, the height profile, and spots on the aerial photo.

    python -X utf8 pictures.py        (after terrain.py)"""
from common import *
import glob, json
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.colors import LightSource
import rasterio
from rasterio.windows import from_bounds
from loop import normals


def photo(x0, y0, x1, y1):
    """The aerial photo of a box, put together where it crosses the edge of a tile."""
    n = int(round((x1 - x0) / 0.2))
    out = np.zeros((n, n, 3), np.uint8)
    for f in glob.glob(os.path.join(RAW, "dop20", "*.jp2")):
        with rasterio.open(f) as d:
            b = d.bounds
            if b.left < x1 and b.right > x0 and b.bottom < y1 and b.top > y0:
                a = np.moveaxis(d.read(window=from_bounds(x0, y0, x1, y1, d.transform), boundless=True, fill_value=0, out_shape=(3, n, n)), 0, -1)
                out = np.maximum(out, a)
    return out


def main():
    d = np.load(os.path.join(OUT, "road.npz"))
    t = np.load(os.path.join(OUT, "terrain_near.npz"))
    with open(os.path.join(OUT, "road.json"), encoding="utf-8") as f:
        info = json.load(f)
    line, z, width = d["line"], d["z"], d["width"]
    h, res = t["h"][::2, ::2], float(t["res"]) * 2
    x0, y1 = float(t["x0"]), float(t["y1"])
    ext = [x0, x0 + h.shape[1] * res, y1 - h.shape[0] * res, y1]
    fig, ax = plt.subplots(figsize=(13, 10.5))
    ax.imshow(LightSource(315, 40).hillshade(h, vert_exag=2, dx=res, dy=res), cmap="gray", extent=ext, vmin=-0.2, vmax=1.1)
    q = ax.scatter(line[:, 0], line[:, 1], c=z, s=7, cmap="plasma")
    fig.colorbar(q, label="metres above the sea", shrink=0.7)
    for a, name in info["names"]:
        ax.annotate(name, line[a], xytext=(6, 5), textcoords="offset points", fontsize=8, color="black", bbox=dict(fc="white", ec="none", alpha=0.7, pad=1))
    s = int(info["start_dist"])
    ax.plot(*line[s], "o", ms=11, mfc="none", mec="lime", mew=3)
    ax.set_xlim(line[:, 0].min() - 450, line[:, 0].max() + 450)
    ax.set_ylim(line[:, 1].min() - 450, line[:, 1].max() + 450)
    ax.set_xticks([])
    ax.set_yticks([])
    ax.set_title("Nordschleife, first draft: the lap on the laser scan's ground (ring: start and finish)")
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, "map.png"), dpi=130, bbox_inches="tight")

    fig, ax = plt.subplots(figsize=(13, 4.2))
    km = np.arange(len(z)) / 1000
    ax.fill_between(km, z, 300, color="#b9c7a5")
    ax.plot(km, z, color="#333333", lw=1.4)
    for a, name in info["names"][::2]:
        ax.text(a / 1000, z[a] + 7, name, rotation=60, fontsize=7.5, va="bottom")
    ax.set_xlim(0, km[-1])
    ax.set_ylim(300, 720)
    ax.set_xlabel("km from the T13 straight")
    ax.set_ylabel("metres above the sea")
    ax.spines[["top", "right"]].set_visible(False)
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, "profile.png"), dpi=130)

    n = normals(line)
    fig, axes = plt.subplots(2, 3, figsize=(15, 10))
    for ax, (m, name) in zip(axes.flat, [(290, "Sabine-Schmitz-Kurve"), (5320, "Adenauer Forst"), (8200, "Breidscheid, Exmühle"), (12130, "Karussell"), (14290, "Brünnchen"), (17030, "Mini-Karussell")]):
        c, r = line[m], 75
        a = photo(c[0] - r, c[1] - r, c[0] + r, c[1] + r)
        if a is not None:
            ax.imshow(a, extent=[c[0] - r, c[0] + r, c[1] - r, c[1] + r])
        k = np.arange(m - 220, m + 220) % len(line)
        for side in (-1, 1):
            e = line[k] + n[k] * (side * width[k] / 2)[:, None]
            ax.plot(e[:, 0], e[:, 1], color="red", lw=1.1)
        ax.set_xlim(c[0] - r, c[0] + r)
        ax.set_ylim(c[1] - r, c[1] + r)
        ax.set_xticks([])
        ax.set_yticks([])
        ax.set_title(name)
    fig.suptitle("Edges of the track from the laser scan (red) on the aerial photo of 2023, 150 m across")
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, "photo_check.png"), dpi=110)


if __name__ == "__main__":
    main()
