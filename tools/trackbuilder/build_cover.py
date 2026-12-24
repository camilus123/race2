"""What grows and lies on a track's ground, and every tree by the road where it really stands.

    python tools/trackbuilder/build_cover.py tools/trackbuilder/tracks/<config>.json

Run by build_track.py when the config has a "cover" block, or alone after it. From the laser scan's
points (see pointcloud.py) come the heights of the plants near the road; an aerial photo carries what
they show on to the rest of the land. Writes into the track's folder:

  cover_near.png, cover_far.png   one pixel every few metres. Red: how much of the ground is under trees,
                                  green: under dwarf pine and scrub, blue: bare stone, alpha: how much of
                                  that stone is loose (scree, gravel) rather than solid rock. The rest is
                                  meadow.
  tint_near.jpg, tint_far.jpg     the ground's colour against the usual colour of its kind, 128 = as usual
  trees.bin                       six bytes a tree, piece of terrain by piece of terrain; see _pack_trees

Needs `pip install laspy lazrs scikit-learn` on top of what build_track.py needs.
"""
import json, math, os, sys

os.environ.setdefault("LOKY_MAX_CPU_COUNT", "8")

import numpy as np
import requests
from PIL import Image
from scipy.ndimage import gaussian_filter, map_coordinates, maximum_filter, uniform_filter, zoom

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pointcloud

UA = {"User-Agent": "trackbuilder/0.1"}
STEP = 2.0            # metres a pixel the near land is worked out at
SEED = 5


# ---------------------------------------------------------------- the photo
def photo(pc, folder, name, x0, y0, x1, y1, res):
    """RGB 0..1, row 0 at the north, NaN where the photo ends. Kept under raw_dir."""
    w, h = int(round((x1 - x0) / res)), int(round((y1 - y0) / res))
    os.makedirs(folder, exist_ok=True)
    out = np.empty((h, w, 3), np.uint8)
    for r in range(0, h, 2000):
        for c in range(0, w, 2000):
            tw, th = min(2000, w - c), min(2000, h - r)
            path = os.path.join(folder, f"{name}_{x0:g}_{y1:g}_{res:g}_{r}_{c}.png")
            if not os.path.exists(path):
                bx0, by1 = x0 + c * res, y1 - r * res
                q = {"SERVICE": "WMS", "VERSION": "1.3.0", "REQUEST": "GetMap", "LAYERS": pc["layer"], "STYLES": "",
                     "CRS": f"EPSG:{pc['epsg']}", "BBOX": f"{bx0},{by1 - th * res},{bx0 + tw * res},{by1}",
                     "WIDTH": tw, "HEIGHT": th, "FORMAT": "image/png"}
                a = requests.get(pc["wms"], params=q, headers=UA, timeout=300)
                a.raise_for_status()
                if "image" not in a.headers.get("content-type", ""):
                    raise SystemExit("the photo service answered: " + a.text[:300])
                with open(path, "wb") as f:
                    f.write(a.content)
                print(f"    photo {name} {r},{c} fetched", flush=True)
            out[r:r + th, c:c + tw] = np.asarray(Image.open(path).convert("RGB"))
    rgb = out.astype(np.float32) / 255.0
    rgb[(out > 250).all(axis=2)] = np.nan
    return rgb


# ---------------------------------------------------------------- light in the photo
def normals(h, res):
    gy, gx = np.gradient(h, res)
    n = np.dstack([-gx, gy, np.ones_like(h)])          # east, north, up; rows run south
    return n / np.linalg.norm(n, axis=2, keepdims=True)


def toward(az, el):
    a, e = math.radians(az), math.radians(el)
    return np.array([math.sin(a) * math.cos(e), math.cos(a) * math.cos(e), math.sin(e)])


def find_sun(rgb, h, res):
    """Bearing and height of the sun when the photo was taken: the one whose light and cast shadows fit
    it best."""
    k = 8
    lum = shrink(np.nan_to_num(rgb.mean(axis=2)), k)
    low = shrink(h, k)[:lum.shape[0], :lum.shape[1]]
    n = normals(low, res * k)

    def fit(az, el):
        light = np.clip(n @ toward(az, el), 0, None) * (1 - cast_shadow(low, res * k, az, el))
        return np.corrcoef(lum.ravel(), light.ravel())[0, 1]
    best = max((fit(az, el), az, el) for az in range(80, 281, 10) for el in range(20, 66, 5))
    best = max((fit(az, el), az, el) for az in range(best[1] - 8, best[1] + 9, 2) for el in range(best[2] - 4, best[2] + 5, 2))
    return best[1], best[2], best[0]


def cast_shadow(h, res, az, el):
    """1 where another part of the land stands before the sun."""
    s = toward(az, el)
    flat = math.hypot(s[0], s[1])
    dx, dy, rise = s[0] / flat, s[1] / flat, s[2] / flat
    rows, cols = np.mgrid[0:h.shape[0], 0:h.shape[1]].astype(np.float32)
    dark = np.zeros(h.shape, bool)
    d = 3.0 * res
    while d < 2500.0:
        there = map_coordinates(h, [rows - dy * d / res, cols + dx * d / res], order=1, mode="nearest")
        dark |= there > h + d * rise + 1.0
        d *= 1.12
    return gaussian_filter(dark.astype(np.float32), 1.0)


# ---------------------------------------------------------------- learning from the scanned tiles
def features(rgb, h, n, dark, sun, res):
    rgb = np.nan_to_num(rgb)
    s = rgb.sum(axis=2) + 1e-3
    f = [rgb[..., 0], rgb[..., 1], rgb[..., 2], rgb[..., 0] / s, rgb[..., 1] / s]
    for metres in (8.0, 30.0):
        k = metres / res
        mean = gaussian_filter(s, k)
        f += [mean, np.sqrt(np.maximum(gaussian_filter(s * s, k) - mean * mean, 0.0)),
              gaussian_filter(rgb[..., 1] / s, k), gaussian_filter(rgb[..., 0] / s, k)]
    lit = np.clip(n @ toward(*sun), 0.0, 1.0)
    f += [h, n[..., 2], n[..., 0], n[..., 1], lit, dark]
    return np.dstack(f).astype(np.float32)


def height_grid(folder, meta):
    a = np.fromfile(os.path.join(folder, meta["file"]), "<u2").reshape(meta["rows"], meta["cols"])
    return a.astype(np.float32) * meta["height_scale"] + meta["height_offset"]


def shrink(a, k):
    h, w = a.shape[0] // k * k, a.shape[1] // k * k
    return a[:h, :w].reshape(h // k, k, w // k, k, *a.shape[2:]).mean(axis=(1, 3))


def bareness(rgb, dark):
    """How much of a pixel is stone, from its colour alone: stone is grey and bright, all that grows is
    green. In shade everything turns blue, stone more so than plants."""
    rgb = np.dstack([gaussian_filter(rgb[..., c], 1.0) for c in range(3)]) * 0.6 + rgb * 0.4
    s = rgb.sum(axis=2) + 1e-3
    green = (2 * rgb[..., 1] - rgb[..., 0] - rgb[..., 2]) / s
    lum = s / 3.0
    lit = np.clip((0.075 - green) / 0.05, 0, 1) * np.clip((lum - 0.42) / 0.12, 0, 1)
    shade = np.clip((lum - 0.17) / 0.04, 0, 1) * np.clip((0.020 - green) / 0.013, 0, 1)
    return lit * (1 - dark) + np.maximum(lit, shade) * dark


# ---------------------------------------------------------------- trees
def crowns(top, least=3.0):
    """Tree tops in a 1 m canopy grid: places higher than all others within a crown's reach, which
    grows with the tree. Returns rows, columns and heights."""
    soft = gaussian_filter(top, 0.7)
    out = np.zeros(top.shape, bool)
    for lo, hi, reach in ((least, 9.0, 3), (9.0, 18.0, 5), (18.0, 99.0, 7)):
        yy, xx = np.mgrid[-(reach // 2):reach // 2 + 1, -(reach // 2):reach // 2 + 1]
        disc = yy * yy + xx * xx <= (reach / 2.0) ** 2
        out |= (soft >= maximum_filter(soft, footprint=disc)) & (soft >= lo) & (soft < hi)
    r, c = np.nonzero(out)
    return r, c, np.maximum(top[r, c], soft[r, c])


def _pack_trees(path, x, z, tall, kind, meta):
    """The file: 'TREE', version 1, pieces across, pieces down (uint32 each), then one uint32 for every
    piece of near terrain saying where its trees start (and one more for the end), then the trees:
    uint16 east and south within the piece (65536 = its size), uint8 height in fifths of a metre,
    uint8 kind (low 3 bits: see KINDS) and a number of its own (high 5 bits)."""
    size = meta["chunk_cells"] * meta["res"]
    nx, nz = (meta["cols"] - 1) // meta["chunk_cells"], (meta["rows"] - 1) // meta["chunk_cells"]
    px, pz = (x - meta["x"]) / size, (z - meta["z"]) / size
    ok = (px >= 0) & (px < nx) & (pz >= 0) & (pz < nz)
    px, pz, tall, kind = px[ok], pz[ok], tall[ok], kind[ok]
    piece = pz.astype(int) * nx + px.astype(int)
    order = np.argsort(piece, kind="stable")
    px, pz, tall, kind, piece = px[order], pz[order], tall[order], kind[order], piece[order]
    rec = np.zeros(len(px), np.dtype([("x", "<u2"), ("z", "<u2"), ("h", "u1"), ("k", "u1")]))
    rec["x"] = np.minimum((px % 1.0) * 65536.0, 65535)
    rec["z"] = np.minimum((pz % 1.0) * 65536.0, 65535)
    rec["h"] = np.clip(np.round(tall * 5.0), 1, 255)
    rec["k"] = kind + 8 * np.random.default_rng(SEED).integers(0, 32, len(px))
    starts = np.searchsorted(piece, np.arange(nx * nz + 1)).astype("<u4")
    with open(path, "wb") as f:
        f.write(b"TREE" + np.array([1, nx, nz], "<u4").tobytes() + starts.tobytes() + rec.tobytes())
    return len(rec)


KINDS = ["spruce", "larch", "beech"]


def kinds_of(rng, tall, h, green):
    """Which tree: beech keeps to the lower slopes and shows light green from above, larch takes over
    towards the tree line, spruce stands everywhere."""
    beech = np.clip((1380.0 - h) / 420.0, 0, 0.8) * np.clip(0.5 + green * 1.3, 0.12, 1.0)
    larch = np.clip((h - 1180.0) / 380.0, 0.03, 0.75) * np.clip(0.6 + green * 0.8, 0.25, 1.0)
    roll = rng.random(len(tall))
    return np.where(roll < beech, 2, np.where(roll < beech + larch * (1 - beech), 1, 0)).astype(np.uint8)


# ---------------------------------------------------------------- main
def main():
    from sklearn.ensemble import HistGradientBoostingRegressor
    root = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
    with open(sys.argv[1], encoding="utf-8") as f:
        cfg = json.load(f)
    raw = os.path.join(root, cfg["raw_dir"])
    folder = os.path.join(root, "data", "tracks", cfg["id"])
    if "--out" in sys.argv:
        folder = sys.argv[sys.argv.index("--out") + 1]
    cc = cfg["cover"]
    with open(os.path.join(folder, "track.json"), encoding="utf-8") as f:
        track = json.load(f)
    near, far = track["terrain_near"], track["terrain_far"]
    ox, oy = track["origin"]["easting"], track["origin"]["northing"]
    pc = dict(cc["photo"], epsg=cfg["epsg"])
    points = os.path.join(raw, cc["points"]["folder"])
    rng = np.random.default_rng(SEED)

    # The near land at STEP: pixel centres sit on every heights sample where that is 2 m.
    x0, y1 = near["x"] + ox - STEP / 2, oy - near["z"] + STEP / 2
    w, hh = int((near["cols"] - 1) * near["res"] / STEP), int((near["rows"] - 1) * near["res"] / STEP)
    rgb = photo(pc, os.path.join(raw, "photo"), "near", x0, y1 - hh * STEP, x0 + w * STEP, y1, STEP)
    h = height_grid(folder, near)
    k = near["res"] / STEP
    h = h[:hh, :w] if k == 1.0 else zoom(h, k, order=1)[:hh, :w]
    n = normals(h, STEP)
    az, el, fit = find_sun(rgb, h, STEP)
    dark = cast_shadow(h, STEP, az, el)
    print(f"  photo: sun at {az} deg, {el} deg high (fit {fit:.2f}), {dark.mean() * 100:.0f} % in cast shadow")

    # What the scan saw, on the same grid: share under trees, share under scrub, canopy height.
    top = np.full((hh * 2, w * 2), np.nan, np.float32)          # 1 m
    build = np.zeros_like(top)
    ex, ny = int(round(x0)), int(round(y1))
    for name in sorted(os.listdir(points)):
        if not name.endswith(".npz"):
            continue
        e, nn = map(int, name[:-4].split("_"))
        plants, houses = pointcloud.canopy(points, e, nn)
        r0, c0 = ny - (nn + 1) * 1000, e * 1000 - ex
        a, b, c, d = max(r0, 0), min(r0 + 1000, top.shape[0]), max(c0, 0), min(c0 + 1000, top.shape[1])
        if a < b and c < d:
            top[a:b, c:d] = plants[a - r0:b - r0, c - c0:d - c0]
            build[a:b, c:d] = houses[a - r0:b - r0, c - c0:d - c0]
    top[build > 1.5] = 0.0
    # On rock faces the scan's "plants" are often the face itself above the ground beside it.
    steep = np.repeat(np.repeat(n[..., 2] < 0.64, 2, 0), 2, 1)
    stone = np.repeat(np.repeat(bareness(np.nan_to_num(rgb), dark) > 0.5, 2, 0), 2, 1)
    top[(steep & stone) & ~np.isnan(top)] = 0.0
    top = np.where(top > 45.0, 0.0, top)
    seen = ~np.isnan(shrink(top, 2))
    t1 = np.nan_to_num(top)
    known = np.maximum(uniform_filter(seen.astype(np.float32), 5), 0.04)
    around = lambda a: uniform_filter(shrink(a.astype(np.float32), 2), 5) / known
    tree = around(t1 > 3.5)
    scrub = around((t1 > 0.45) & (t1 <= 3.5))
    tall = around(np.where(t1 > 3.5, t1, 0.0)) / np.maximum(tree, 0.05)
    print(f"  scanned: {seen.mean() * 100:.0f} % of the near land, {tree[seen].mean() * 100:.0f} % of that under trees, {scrub[seen].mean() * 100:.0f} % under scrub")

    f = features(rgb, h, n, dark, (az, el), STEP)
    pick = np.nonzero(seen.ravel())[0]
    pick = rng.choice(pick, min(240000, len(pick)), replace=False)
    # Every fifth 200 m square is kept back to see how well this carries over to land not scanned.
    rr, cs = np.unravel_index(pick, seen.shape)
    held = ((rr // 100) * 7 + (cs // 100)) % 5 == 0
    models = {}
    guess = {}
    flat = f.reshape(-1, f.shape[2])
    for name, y in (("tree", tree), ("scrub", scrub), ("tall", tall)):
        m = HistGradientBoostingRegressor(max_iter=160, learning_rate=0.09, max_leaf_nodes=40, random_state=SEED)
        yy = y.ravel()[pick]
        use = ~held if name != "tall" else ~held & (tree.ravel()[pick] > 0.3)
        check = held if name != "tall" else held & (tree.ravel()[pick] > 0.3)
        m.fit(flat[pick[use]], yy[use])
        p = m.predict(flat[pick[check]])
        print(f"  {name}: off by {np.abs(p - yy[check]).mean():.2f} on land kept back (always the mean: {np.abs(yy[check] - yy[check].mean()).mean():.2f})")
        guess[name] = m.predict(flat).reshape(seen.shape).astype(np.float32)
        models[name] = m
    tree = np.clip(np.where(seen, tree, guess["tree"]), 0, 1)
    scrub = np.clip(np.where(seen, scrub, guess["scrub"]), 0, 1)
    tall = np.where(seen & (tree > 0.05), tall, guess["tall"])

    def finish(tree, scrub, rgb, dark, n, h, res):
        """Four shares out of the raw ones: plants first, then stone, and what stone is loose."""
        # The photo is newer than the scan and sees clearings, slides and gravel the scan did not.
        bare = bareness(np.nan_to_num(rgb), dark)
        # In shade it cannot tell stone from forest well enough to overrule the scan.
        tree = np.where((gaussian_filter(bare, 3.0 / res) > 0.6) & (dark < 0.3), tree * 0.2, tree)
        cover = np.clip(tree + scrub, 0, 1)
        bare = np.clip(bare * np.where(dark < 0.3, 1 - 0.8 * cover, (1 - cover) ** 1.5), 0, 1)
        slope = np.degrees(np.arccos(np.clip(gaussian_filter(n[..., 2], 6.0 / res), 0, 1)))
        # Loose stone lies no steeper than about 38 degrees; steeper ground that is bare is rock.
        loose = np.clip((41.0 - slope) / 7.0, 0, 1)
        bare = np.maximum(bare, np.clip((slope - 52.0) / 10.0, 0, 1) * (1 - 0.6 * cover))
        return np.dstack([tree, scrub, bare, loose])

    def save(name, shares):
        # No pixel is saved as wholly clear, or some programs forget its colours.
        a = np.clip(np.round(shares * 31.0) * (255.0 / 31.0), 0, 255).astype(np.uint8)      # finer steps show nowhere and pack badly
        a[..., 3] = np.maximum(a[..., 3], 1)
        Image.fromarray(a, "RGBA").save(os.path.join(folder, name), optimize=True)

    def tint(rgb, shares, dark, n, res):
        """The photo's colour against the usual colour of the same cover in the same light."""
        x = np.nan_to_num(rgb, nan=0.35)
        lit = np.clip(n @ toward(az, el), 0.0, 1.0) * (1 - dark)
        base = [shares[..., 0], shares[..., 1], shares[..., 2] * shares[..., 3], shares[..., 2] * (1 - shares[..., 3])]
        base.append(np.clip(1 - sum(base), 0, 1))
        A = np.stack([b * q for b in base for q in (np.ones_like(lit), lit)], axis=-1).reshape(-1, 10)
        some = rng.choice(len(A), min(400000, len(A)), replace=False)
        out = np.empty_like(x)
        for ch in range(3):
            coef, *_ = np.linalg.lstsq(A[some], x[..., ch].ravel()[some], rcond=None)
            out[..., ch] = x[..., ch] / np.maximum((A @ coef).reshape(lit.shape), 0.06)
        out[np.isnan(rgb).any(axis=2)] = 1.0
        sure = np.clip(1.0 - 0.75 * dark, 0, 1)[..., None]      # shade says little about colour
        out = 1.0 + (np.clip(out, 0.4, 1.9) - 1.0) * sure
        return np.dstack([gaussian_filter(out[..., c], 5.0 / res) for c in range(3)])

    shares = finish(tree, scrub, rgb, dark, n, h, STEP)
    q = int(cc["near_res_m"] / STEP)
    save("cover_near.png", shrink(shares, q))
    tn = shrink(tint(rgb, shares, dark, n, STEP), int(cc["tint_near_m"] / STEP))
    Image.fromarray(np.clip(tn * 128.0, 0, 255).astype(np.uint8)).save(os.path.join(folder, "tint_near.jpg"), quality=88)

    # --- The backdrop, from a coarser photo and the same rules.
    fres = 10.0
    fx0, fy1 = far["x"] + ox - far["res"] / 2, oy - far["z"] + far["res"] / 2
    fw, fh = int(far["cols"] * far["res"] / fres), int(far["rows"] * far["res"] / fres)
    frgb = photo(pc, os.path.join(raw, "photo"), "far", fx0, fy1 - fh * fres, fx0 + fw * fres, fy1, fres)
    H = zoom(height_grid(folder, far), far["res"] / fres, order=1, grid_mode=True, mode="nearest")[:fh, :fw]
    N = normals(H, fres)
    fdark = cast_shadow(H, fres, az, el)
    # The learned rules saw 2 m pixels; a second set learns from the near land shrunk to these.
    r0, c0 = int(round((fy1 - y1) / fres)), int(round((x0 - fx0) / fres))
    small = [shrink(a, int(fres / STEP)) for a in (tree, scrub)]
    sh, sw = small[0].shape
    F = features(frgb, H, N, fdark, (az, el), fres)
    ff = F.reshape(-1, F.shape[2])
    box = F[r0:r0 + sh, c0:c0 + sw].reshape(-1, F.shape[2])
    got = []
    for a in small:
        m = HistGradientBoostingRegressor(max_iter=120, learning_rate=0.1, random_state=SEED).fit(box, a.ravel())
        got.append(np.clip(m.predict(ff), 0, 1).reshape(fh, fw).astype(np.float32))
    off = np.isnan(frgb).any(axis=2)
    if off.any():       # over the border there is no photo: height and steepness decide
        slope = np.degrees(np.arccos(np.clip(N[..., 2], 0, 1)))
        wob = gaussian_filter(rng.standard_normal(H.shape), 12.0)
        wob = wob / wob.std() * 60.0
        got[0] = np.where(off, np.clip((1650.0 + wob - H) / 160.0, 0, 0.9) * np.clip((46.0 - slope) / 8.0, 0, 1), got[0])
        got[1] = np.where(off, np.clip(1 - np.abs(H - 1750.0 - wob) / 200.0, 0, 0.7) * np.clip((44.0 - slope) / 8.0, 0, 1), got[1])
    fshares = finish(got[0], got[1], frgb, fdark, N, H, fres)
    if off.any():
        high = np.clip((H + wob - 1950.0) / 250.0, 0, 1)
        fshares[..., 2] = np.where(off, np.maximum(np.clip((slope - 42.0) / 8.0, 0, 1), high) * (1 - np.clip(got[0] + got[1], 0, 1)), fshares[..., 2])
    fs = shrink(fshares, int(far["res"] / fres))
    nr, nc = int(round((fy1 - y1) / far["res"])), int(round((x0 - fx0) / far["res"]))
    inner = shrink(shares, int(far["res"] / STEP))
    fs[nr:nr + inner.shape[0], nc:nc + inner.shape[1]] = inner        # inside the near land the two agree
    save("cover_far.png", fs)
    tf = shrink(tint(frgb, fshares, fdark, N, fres), int(cc["tint_far_m"] / fres))
    Image.fromarray(np.clip(tf * 128.0, 0, 255).astype(np.uint8)).save(os.path.join(folder, "tint_far.jpg"), quality=88)

    # --- Trees: where the scan saw them, and elsewhere as many and as tall as the photo says.
    lum = np.nan_to_num(rgb).sum(axis=2)
    usual = gaussian_filter(lum * tree, 40.0) / np.maximum(gaussian_filter(tree, 40.0), 0.02)
    light = np.clip((gaussian_filter(lum, 1.0) / np.maximum(usual, 0.05) - 1.0) * 2.0, -0.5, 0.5)
    r, c, t = crowns(np.where(np.isnan(top), 0.0, top))
    live = shares[np.minimum(r // 2, hh - 1), np.minimum(c // 2, w - 1), 0] > 0.12      # felled or slid away since
    r, c, t = r[live], c[live], t[live]
    X, Z, T = [c + 0.5], [r + 0.5], [t]
    scanned = len(r)
    density = scanned / max((shares[..., 0] * seen).sum() * STEP * STEP, 1.0)
    miss = ~seen
    want = density * STEP * STEP * shares[..., 0] * miss * np.clip(16.0 / np.maximum(tall, 5.0), 0.6, 1.8)
    count = rng.poisson(np.clip(want, 0, 3))
    rr, cc_ = np.nonzero(count)
    rep = count[rr, cc_]
    rr, cc_ = np.repeat(rr, rep), np.repeat(cc_, rep)
    X.append((cc_ + rng.random(len(rr))) * 2.0)
    Z.append((rr + rng.random(len(rr))) * 2.0)
    T.append(np.clip(tall[rr, cc_] * rng.normal(1.0, 0.18, len(rr)), 3.0, 38.0))
    X, Z, T = np.concatenate(X), np.concatenate(Z), np.concatenate(T)
    pr, pcx = np.minimum((Z / 2).astype(int), hh - 1), np.minimum((X / 2).astype(int), w - 1)
    kind = kinds_of(rng, T, h[pr, pcx], light[pr, pcx])
    total = _pack_trees(os.path.join(folder, "trees.bin"), X + x0 - ox, Z - (y1 - oy), T, kind, near)
    print(f"  {total} trees, {scanned} of them where the scan saw them; {density * 1e4:.0f} a hectare of forest; "
          + ", ".join(f"{(kind == i).mean() * 100:.0f} % {name}" for i, name in enumerate(KINDS)))

    track["cover"] = {
        "near": {"file": "cover_near.png", "tint": "tint_near.jpg", "x": x0 - ox, "z": oy - y1, "size_x": w * STEP, "size_z": hh * STEP},
        "far": {"file": "cover_far.png", "tint": "tint_far.jpg", "x": fx0 - ox, "z": oy - fy1, "size_x": fw * fres, "size_z": fh * fres},
        "trees": {"file": "trees.bin", "kinds": KINDS}}
    with open(os.path.join(folder, "track.json"), "w", encoding="utf-8") as fo:
        json.dump(track, fo, indent=2, ensure_ascii=False)
    for name in ("cover_near.png", "cover_far.png", "tint_near.jpg", "tint_far.jpg", "trees.bin"):
        print(f"  {name}: {os.path.getsize(os.path.join(folder, name)) / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
