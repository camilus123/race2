"""The mountains on the horizon: Kamnik Alps, Karavanke, Julian Alps and the hills between, beyond the far ground.

    python -X utf8 tools/trackbuilder/ljubljana/skyline.py [--picture <png>]       (after terrain.py)

From the Copernicus heights (30 m, 1 degree tiles) comes a mesh of only those slopes that somebody on the drive
can see over what stands before them. Writes skyline.bin: SKYL, version, count of corners and of triangle corners,
then x, y, z of every corner (metres of the game), its normal as three bytes and one to spare, the triangles; all
but the head packed by zlib. The bend of the earth is not in it, the shader puts it in."""
from common import *
import glob, json, struct, zlib
import numpy as np
from scipy.ndimage import binary_dilation, gaussian_filter, map_coordinates

STEP = 80.0                      # metres between corners
REACH = 78000.0                  # metres from the middle of the drive
EARTH = 7.4e6                    # metres, the earth's radius with the usual bending of light
EDGE = 60.0                      # so far the mountains reach under the far ground


def heights():
    """The tiles in the track's projection, a height every 40 m."""
    import rasterio
    from rasterio.transform import from_origin
    from rasterio.warp import Resampling, reproject
    c = json.load(open(os.path.join(OUT, "road.json"), encoding="utf-8"))["origin"]
    d = json.load(open(os.path.join(OUT, "centerline.json")))
    mx, mn = float(np.mean(d["x"])), -float(np.mean(d["z"]))
    res = 40.0
    n = int(2 * REACH / res)
    x0, y1 = mx - REACH, mn + REACH
    h = np.full((n, n), np.nan, np.float32)
    for f in sorted(glob.glob(os.path.join(RAW, "copernicus", "*.tif")) + glob.glob(os.path.join(OUT, "copernicus", "*.tif"))):
        with rasterio.open(f) as ds:
            part = np.full((n, n), np.nan, np.float32)
            reproject(rasterio.band(ds, 1), part, dst_transform=from_origin(x0 + c["easting"], y1 + c["northing"], res, res), dst_crs=f"EPSG:{EPSG}",
                      resampling=Resampling.average, dst_nodata=np.nan)
            h = np.where(np.isfinite(part), part, h)
    return h, x0 + res / 2, y1 - res / 2, res, d, (mx, mn)


def main():
    h, x0, y1, res, d, mid = heights()
    known = np.isfinite(h)
    h = np.where(known, h, 0)
    x, z, y = (np.array(d[k])[::400] for k in ("x", "z", "y"))
    # What is seen: rays from every 400 m of the drive, each keeps the points higher than all before.
    seen = np.zeros(h.shape, bool)
    away = np.arange(400.0, REACH * 1.05, 40.0)
    turn = np.radians(np.arange(0, 360, .05))
    top = np.full(len(turn), -9.0)
    for ex, en, ey in zip(x, -z, y):
        for part in np.array_split(np.arange(len(turn)), 8):
            t = turn[part][:, None]
            px, pn = ex + np.sin(t) * away, en + np.cos(t) * away
            r, c = (y1 - pn) / res, (px - x0) / res
            up = map_coordinates(h, [r, c], order=1, cval=0) - away ** 2 / (2 * EARTH)
            a = (up - ey - 3.0) / away
            most = np.maximum.accumulate(a, axis=1)
            ok = (a > most - .0006) & (a > -.004)
            ri, ci = np.round(r[ok]).astype(int), np.round(c[ok]).astype(int)
            m = (ri >= 0) & (ci >= 0) & (ri < h.shape[0]) & (ci < h.shape[1])
            seen[ri[m], ci[m]] = True
            top[part] = np.maximum(top[part], a[:, away > 15000].max(1))
    seen &= known
    k = int(STEP / res)
    n = h.shape[0] // k - 1
    # Where the far ground of the game lies there is none, but for a little under its edge.
    far = json.load(open(os.path.join(OUT, "terrain.json")))["terrain_far"]
    gx, gn = x0 + np.arange(n + 1) * STEP, y1 - np.arange(n + 1) * STEP
    fx0, fx1 = far["x"] + EDGE, far["x"] + (far["cols"] - 1) * far["res"] - EDGE
    fn1, fn0 = -far["z"] - EDGE, -far["z"] - (far["rows"] - 1) * far["res"] + EDGE
    inside = ((gx[None] > fx0) & (gx[None] < fx1)) & ((gn[:, None] > fn0) & (gn[:, None] < fn1))
    cell = np.zeros((n, n), bool)
    r, c = np.nonzero(seen)
    r, c = r // k, c // k
    m = (r < n) & (c < n)
    cell[r[m], c[m]] = True
    cell = binary_dilation(cell, iterations=2)
    cell &= ~(inside[:-1, :-1] & inside[1:, :-1] & inside[:-1, 1:] & inside[1:, 1:])
    good = known[::k, ::k][:n + 1, :n + 1]
    cell &= good[:-1, :-1] & good[1:, :-1] & good[:-1, 1:] & good[1:, 1:]
    H = h[::k, ::k][:n + 1, :n + 1].copy()
    # A ridge keeps its height although only every second point is taken.
    pad = np.pad(h, 1, mode="edge")
    hi = np.max([pad[1 + a:1 + a + h.shape[0], 1 + b:1 + b + h.shape[1]] for a in (-1, 0, 1) for b in (-1, 0, 1)], axis=0)[::k, ::k][:n + 1, :n + 1]
    H += (hi - H) * .5 * (gaussian_filter(h, 6)[::k, ::k][:n + 1, :n + 1] < H)
    H[inside] -= 25.0
    gy, gxx = np.gradient(gaussian_filter(h, .7), res)
    N = np.dstack([-gxx, np.ones_like(h), gy * -1.0])[::k, ::k][:n + 1, :n + 1]       # rows run south: +z
    N /= np.linalg.norm(N, axis=2, keepdims=True)
    r, c = np.nonzero(cell)
    q = np.stack([r * (n + 1) + c, r * (n + 1) + c + 1, (r + 1) * (n + 1) + c + 1, (r + 1) * (n + 1) + c], 1)
    # The diagonal follows the ridge: the one whose ends differ less in height.
    e = np.abs(H.ravel()[q[:, 0]] - H.ravel()[q[:, 2]]) < np.abs(H.ravel()[q[:, 1]] - H.ravel()[q[:, 3]])
    T = np.where(e[:, None], q[:, [0, 1, 2, 0, 2, 3]], q[:, [0, 1, 3, 1, 2, 3]])
    # From the far to the near.
    dist = np.hypot(gx[c] - mid[0], gn[r] - mid[1])
    T = T[np.argsort(-dist)].ravel()
    use, ix = np.unique(T, return_inverse=True)
    rr, cc = use // (n + 1), use % (n + 1)
    V = np.column_stack([gx[cc], H[rr, cc], -gn[rr]]).astype("<f4")
    nn = np.column_stack([np.round(N[rr, cc] * 127 + 128), np.zeros(len(rr))]).clip(0, 255).astype(np.uint8)
    body = V.tobytes() + nn.tobytes() + ix.astype("<i4").tobytes()
    with open(os.path.join(OUT, "skyline.bin"), "wb") as f:
        f.write(b"SKYL" + struct.pack("<IIII", 1, len(V), len(ix), len(body)) + zlib.compress(body, 9))
    print(f"  {len(V)} corners, {len(ix) // 3} triangles, {os.path.getsize(os.path.join(OUT, 'skyline.bin')) / 1e6:.1f} MB, up to {V[:, 1].max():.0f} m")
    for name, a in (("north", 0), ("Kamnik Alps", 12), ("Karavanke", 330), ("Triglav", 306), ("Krim", 185)):
        w = np.abs((np.degrees(turn) - a + 180) % 360 - 180) < 6
        print(f"  {name}: up to {np.degrees(np.arctan(top[w].max())):.1f} degrees high")
    if "--picture" in sys.argv:
        import cv2
        im = np.dstack([H / 12, H / 12, H / 12]).clip(0, 255).astype(np.uint8)
        im[:-1, :-1][cell] = (40, 200, 40)
        cv2.imwrite(sys.argv[sys.argv.index("--picture") + 1], cv2.resize(im, (975, 975)))


if __name__ == "__main__":
    main()
