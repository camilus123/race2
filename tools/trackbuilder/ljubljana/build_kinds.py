"""What the ground is made of further from the drive, and how the photo's colours differ from what is usual.

    python -X utf8 tools/trackbuilder/ljubljana/build_kinds.py        (after map_shapes.py)

Writes kinds.png, one surface number (build_streets.py, KINDS) for every 2 m of the near terrain, and
photo_tint.jpg, one colour for every 4 m: 128 is the usual colour of that surface. The photo itself is not
shipped: its cars and shadows would lie on the ground."""
from common import *
import json, pickle
import numpy as np
import cv2
import shapely
from scipy.ndimage import uniform_filter
from build_streets import K
from map_shapes import WORK, load, photo_ground


def main():
    cfg, info, c = load()
    terrain = json.load(open(os.path.join(OUT, "terrain.json")))
    t = terrain["terrain_near"]
    s = pickle.load(open(os.path.join(WORK, "shapes.pkl"), "rb"))
    ph = photo_ground(info, terrain)
    rgb, green = ph["rgb"], ph["green"]
    x0, y1 = t["x"] - 1, -t["z"] + 1            # north-west corner of the first metre
    seen = rgb.any(2)
    grown = uniform_filter((green > 110).astype(np.float32), 5) > .5
    kind = np.where(grown, K["rough"], K["path"]).astype(np.uint8)
    kind[~seen] = K["rough"]

    def draw(gs, k):
        polys = []
        for g in gs:
            for q in shapely.get_parts(g):
                if q.geom_type == "Polygon" and not q.is_empty:
                    a = [np.round((np.array(r.coords) - (x0, y1)) * (16, -16)).astype(np.int32) for r in (q.exterior, *q.interiors)]
                    cv2.fillPoly(kind, a, K[k], shift=4)
    A = s["all_area"]
    for name, k in (("farm", "field"), ("rough", "rough"), ("forest", "forest"), ("building", "concrete"), ("court", "court"), ("gravel", "gravel"), ("pave", "path"), ("slab", "slab"), ("park", "park"),
                    ("lawn", "lawn"), ("ballast", "ballast"), ("water", "water")):
        draw(A[name], k)
    draw(s["all_full"], "road")
    kind0 = kind.copy()
    # Not green in the photo and nothing on the map near it: in the hills that is woodland in its own shade.
    far = cv2.distanceTransform((~np.isin(kind0, [K["road"], K["concrete"], K["park"], K["slab"], K["court"]])).astype(np.uint8), cv2.DIST_L2, 5) > 22
    lum = cv2.blur(rgb.mean(2), (9, 9))
    kind[(kind == K["path"]) & far & seen] = K["rough"]
    kind[(kind == K["rough"]) & far & (lum < 78) & seen] = K["forest"]
    # Colour of the photo against the middle colour of its kind, over some metres of the same kind only.
    lin = (rgb.astype(np.float32) / 255) ** 2.2
    grey = lin.mean(2)
    tint = np.full((kind.shape[0] // 4, kind.shape[1] // 4, 3), .5, np.float32)
    total, weight = np.zeros(tint.shape, np.float32), np.zeros(tint.shape[:2], np.float32)
    down = lambda a: cv2.resize(a, (tint.shape[1], tint.shape[0]), interpolation=cv2.INTER_AREA)
    cut = slice(0, tint.shape[0] * 4), slice(0, tint.shape[1] * 4)
    for k in np.unique(kind):
        m = (kind == k) & seen
        if m.sum() < 1000 or k in (K["water"], K["concrete"]):
            continue
        mid = np.median(lin[m][::7], axis=0)
        ok = (m & (grey > mid.mean() * .35) & (grey < mid.mean() * 2.6)).astype(np.float32)     # neither shadows nor white cars
        w = cv2.GaussianBlur(down(ok[cut]), (0, 0), 1.6)
        own = down(m.astype(np.float32)[cut])
        for ch in range(3):
            v = cv2.GaussianBlur(down((lin[..., ch] * ok)[cut]), (0, 0), 1.6) / np.maximum(w, 1e-4) / mid[ch]
            v = np.where(w > .02, np.clip(v, .55, 1.7), 1.0)
            total[..., ch] += v * own
        weight += own
    out = np.where(weight[..., None] > .01, total / np.maximum(weight, .01)[..., None], 1.0)
    out = 1 + (out - 1) * .85
    cv2.imwrite(os.path.join(OUT, "photo_tint.jpg"), np.clip(out[..., ::-1] * 128, 0, 255).astype(np.uint8), [cv2.IMWRITE_JPEG_QUALITY, 88])
    cv2.imwrite(os.path.join(OUT, "kinds.png"), kind[::2, ::2], [cv2.IMWRITE_PNG_COMPRESSION, 9])
    for f in ("photo_tint.jpg", "kinds.png"):
        print(f"  {f}: {os.path.getsize(os.path.join(OUT, f)) / 1e6:.2f} MB")


if __name__ == "__main__":
    main()
