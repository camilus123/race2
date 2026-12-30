"""The light of the street lamps on the ground, worked out once: a picture of the city from above, 2 m to a dot, with
the light of the warm lamps and of the white ones. Houses throw shadows in it. The shaders of the ground, the houses,
the things and the cars read it (shaders/street_light.gdshaderinc)."""
from common import *
import numpy as np
import shapely
from scipy.ndimage import gaussian_filter
import cv2
from build_paint import bc5

RES, MOST = 2.0, 1.6


def write(P, lamps, path):
    """lamps: rows of x, y, height of the light above the ground, where it looks (x, y), power, white 0 or 1."""
    x0, y0 = np.floor(lamps[:, :2].min(0) / 8) * 8 - 64
    x1, y1 = np.ceil(lamps[:, :2].max(0) / 8) * 8 + 64
    cols, rows = int((x1 - x0) / RES), int((y1 - y0) / RES)
    house = np.zeros((rows, cols), np.uint8)
    to = lambda ring: np.round(np.column_stack([(ring[:, 0] - x0) / RES, (y1 - ring[:, 1]) / RES]) * 16 - 8).astype(np.int32)
    for g in P.houses:
        for q in shapely.get_parts(g):
            if q.geom_type == "Polygon":
                cv2.fillPoly(house, [to(np.array(q.exterior.coords))], 1, shift=4)
    light = np.zeros((2, rows, cols), np.float32)
    for x, y, high, fx, fy, power, white in lamps:
        reach = 4.6 * high
        n = int(np.ceil(reach / RES))
        cx, cy = (x - x0) / RES - .5, (y1 - y) / RES - .5
        i0, j0 = max(int(cy) - n, 0), max(int(cx) - n, 0)
        i1, j1 = min(int(cy) + n + 2, rows), min(int(cx) + n + 2, cols)
        ii, jj = np.mgrid[i0:i1, j0:j1].astype(np.float32)
        dx, dy = (jj - cx) * RES, -(ii - cy) * RES
        r = np.hypot(dx, dy)
        front = (dx * fx + dy * fy) / np.maximum(r, .5)             # a lamp throws more to the front than behind
        e = power / (1 + (r / (1.25 * high)) ** 2) ** 1.7 * np.clip(1 - (r / reach) ** 4, 0, 1) * (1 + .22 * front * np.clip(r / high, 0, 1))
        clear = np.ones(e.shape, bool)
        t = np.arange(1, n) / n                                      # is there a house on the way?
        near = house[i0:i1, j0:j1]
        if near.any():
            for q in np.linspace(.12, .93, 14):
                a, b = np.round(cy + (ii - cy) * q).astype(int), np.round(cx + (jj - cx) * q).astype(int)
                far = np.hypot(a - cy, b - cx) * RES > 1.6
                clear &= ~((house[np.clip(a, 0, rows - 1), np.clip(b, 0, cols - 1)] > 0) & far)
        light[int(white), i0:i1, j0:j1] += e * clear
    for k in (0, 1):                                                 # what walls and ground throw back, and soft shadows
        light[k] = gaussian_filter(light[k], .7) * .93 + gaussian_filter(light[k], 7.0) * .16
    print(f"  light: {cols} x {rows}, brightest {light.max():.2f}, mean where lit {light.sum(0)[light.sum(0) > .05].mean():.2f}")
    v = np.sqrt(np.clip(light / MOST, 0, 1))
    v[v < .012] = 0
    raw = b"".join(bc5((a[0] * 255 + .5).astype(np.uint8), (a[1] * 255 + .5).astype(np.uint8)) for a in mips(v))
    with open(path, "wb") as f:
        import zlib
        f.write(zlib.compress(raw, 9))
    np.save(os.path.join(OUT, "street_light.npy"), light.astype(np.float16))
    return {"file": os.path.basename(path), "x": float(x0), "z": float(-y1), "res": RES, "cols": cols, "rows": rows, "most": MOST, "bytes": len(raw)}


def mips(v):
    """The picture and its smaller copies down to one dot, each a whole number of blocks as the card wants them."""
    out = [v]
    h, w = v.shape[1:]
    while h > 1 or w > 1:
        h, w = max(h // 2, 1), max(w // 2, 1)
        out.append(np.stack([cv2.resize(a, (w, h), interpolation=cv2.INTER_AREA) for a in out[-1]]))
    return [np.pad(a, ((0, 0), (0, -a.shape[1] % 4), (0, -a.shape[2] % 4)), "edge") for a in out]
