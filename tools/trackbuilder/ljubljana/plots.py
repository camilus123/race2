"""Plain 2D pictures of the draft: map, height profile and close-ups over the aerial photo.

    python tools/trackbuilder/ljubljana/plots.py        (after the other four)"""
from common import *
import json
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from matplotlib.collections import PolyCollection
from PIL import Image
from refine import normals

COVER = {"tunnel": "#7a5cc0", "under": "#d98a00"}


def load():
    d = dict(np.load(os.path.join(OUT, "road.npz")))
    info = json.load(open(os.path.join(OUT, "road.json"), encoding="utf-8"))
    b = json.load(open(os.path.join(OUT, "buildings.json"), encoding="utf-8"))["buildings"]
    o = info["origin"]
    for e in b:
        q = np.array(e["outline"]).reshape(-1, 2)
        e["xy"] = np.column_stack([q[:, 0] + o["easting"], o["northing"] - q[:, 1]])
        e["h"] = e["top"] - np.mean(e["ground"])
    return d, info, b


def houses(ax, b, **kw):
    c = PolyCollection([e["xy"] for e in b], array=np.array([e["h"] for e in b]), cmap="viridis_r", clim=(3, 35), linewidths=0, **kw)
    ax.add_collection(c)
    return c


def overview(d, info, b):
    t = np.load(os.path.join(OUT, "terrain_near.npz"))
    h, x0, y1, res = t["h"][::4, ::4], float(t["x0"]), float(t["y1"]), float(t["res"])
    gy, gx = np.gradient(h, 8.0)
    shade = np.clip(0.86 + 0.5 * (gx - gy) / np.sqrt(1 + gx**2 + gy**2), 0.45, 1)
    f, ax = plt.subplots(figsize=(13, 13.5))
    ax.imshow(shade, cmap="gray", vmin=0, vmax=1, extent=(x0, x0 + h.shape[1] * res * 4, y1 - h.shape[0] * res * 4, y1))
    c = houses(ax, b)
    L = d["line"]
    ax.plot(*L.T, color="#d8232a", lw=2.6)
    for a, e, kind, _ in info["covered"]:
        if kind == "tunnel":
            ax.plot(*L[a:e].T, color="white", lw=1.2, ls=(0, (2, 2)))
    for km in range(0, 16):
        p = L[km * 1000]
        ax.annotate(f"{km} km", p, xytext=(9, 5), textcoords="offset points", fontsize=9, bbox=dict(fc="white", ec="none", alpha=0.8, pad=1))
        ax.plot(*p, "o", color="black", ms=4)
    f.colorbar(c, ax=ax, shrink=0.45, label="building height, m", pad=0.01)
    ax.set_title("Ljubljana draft: driven line (red, tunnels dashed), ground and buildings", loc="left")
    ax.set_xticks([]), ax.set_yticks([])
    ax.plot([x0 + 500, x0 + 1500], [y1 - 8700] * 2, "k", lw=3), ax.text(x0 + 500, y1 - 8600, "1 km")
    f.tight_layout(), f.savefig(os.path.join(OUT, "overview.png"), dpi=110), plt.close(f)


def profile(d, info):
    s = np.arange(len(d["z"])) / 1000
    f, ax = plt.subplots(2, 1, figsize=(16, 8), sharex=True, height_ratios=[3, 1])
    ax[0].fill_between(s, 265, np.clip(d["ground"], 265, 385), color="#d9d9d3", lw=0, label="ground in the 1 m model")
    ax[0].plot(s, d["z"], color="#d8232a", lw=2, label="road")
    for a, e, kind, name in info["covered"]:
        ax[0].axvspan(a / 1000, e / 1000, color=COVER[kind], alpha=0.25, lw=0)
        if kind == "tunnel":
            ax[0].text((a + e) / 2000, 370, name, ha="center", fontsize=8, rotation=90, va="top")
    for a, e, name in info["roads"]:
        ax[0].axvline(a / 1000, color="0.6", lw=0.6)
        ax[1].axvline(a / 1000, color="0.6", lw=0.6)
        ax[1].text(a / 1000 + 0.03, 24.5, name, fontsize=7, rotation=20, va="bottom")
    ax[0].set_ylim(265, 372), ax[0].set_ylabel("metres above the sea"), ax[0].legend(loc="upper right", frameon=False)
    ax[1].plot(s, d["width"], color="#2a6fb0"), ax[1].set_ylim(0, 24), ax[1].set_ylabel("road width, m"), ax[1].set_xlabel("km")
    ax[0].set_title("Height along the drive (purple: tunnels, orange: under a bridge or the railway)", loc="left")
    f.tight_layout(), f.savefig(os.path.join(OUT, "profile.png"), dpi=100), plt.close(f)


def photo(cx, cy, h):
    """The aerial photo around a place, 4 pixels a metre."""
    out = Image.new("RGB", (int(h * 8),) * 2)
    for f in os.listdir(os.path.join(RAW, "dof025")):
        if f.endswith(".png"):
            e, n = map(int, f[:-4].split("_"))
            if e < cx + h and e + 500 > cx - h and n < cy + h and n + 500 > cy - h:
                out.paste(Image.open(os.path.join(RAW, "dof025", f)).convert("RGB"), (int((e - cx + h) * 4), int((cy + h - n - 500) * 4)))
    return out


def closeups(d, b, places, name):
    L, w = d["line"], d["width"][:, None]
    n = normals(L)
    f, axes = plt.subplots(2, 3, figsize=(21, 14.5))
    for ax, (s, title) in zip(axes.ravel(), places):
        cx, cy = L[s]
        r = 130
        ax.imshow(photo(cx, cy, r), extent=(cx - r, cx + r, cy - r, cy + r))
        near = [e for e in b if np.abs(e["xy"] - (cx, cy)).max(axis=1).min() < r]
        ax.add_collection(PolyCollection([e["xy"] for e in near], facecolors="none", edgecolors="#00e5ff", linewidths=1.1))
        for e in near:
            p = e["xy"].mean(axis=0)
            if e["area"] > 60 and np.abs(p - (cx, cy)).max() < r - 6:
                ax.text(*p, f"{e['h']:.0f}", color="white", fontsize=8, ha="center", va="center", bbox=dict(fc="black", ec="none", alpha=0.55, pad=0.8))
        for k in (-1, 1):
            ax.plot(*(L + n * w / 2 * k).T, color="#ff3030", lw=1.6)
        ax.set_xlim(cx - r, cx + r), ax.set_ylim(cy - r, cy + r), ax.set_xticks([]), ax.set_yticks([])
        ax.set_title(f"{s / 1000:.1f} km, {title}", loc="left")
    f.tight_layout(), f.savefig(os.path.join(OUT, name), dpi=75), plt.close(f)


if __name__ == "__main__":
    d, info, b = load()
    overview(d, info, b)
    profile(d, info)
    closeups(d, b, [(6112, "exit to Zaloška"), (8710, "Zaloška to Kajuhova"), (10073, "Kajuhova to Šmartinska"),
                    (11640, "Šmartinska, after the railway"), (12650, "the station"), (13184, "Tivolska to Celovška")], "closeups.png")
