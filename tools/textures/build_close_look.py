"""The pictures that keep surfaces from looking flat close by, all worked out here from noise, nothing downloaded:

    python tools/textures/build_close_look.py

road_relief.png   red and green: which way the asphalt leans (8 m a side), blue: its height, alpha: a net of cracks
road_wear.png     red: oil and other stains, green: worn and bleached, blue: fine cracks that branch, alpha: crumbs and grit (12 m a side)
stone_heights.png red: how far rock_face_03 stands out, green: rocks_ground_01, both worked back from their normal maps
facade_grain.png  red and green: relief of plaster, blue and alpha: of concrete with its pores and boards (3 m a side)
facade_dirt.png   red: streaks that rain leaves (4 m wide, 8 m high), green: blotches, blue: cracks and places mended, alpha: soot that gathers low
All repeat without a seam. Leaning is stored as in a normal map: 0.5 is level, red grows to the right, green upwards."""
import os
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, map_coordinates
from scipy.spatial import cKDTree

TO = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "data", "textures")
N = 1024
rng = np.random.default_rng(20261230)


def band(lo, hi, stretch=(1.0, 1.0), slope=1.0):
    """Noise with waves from lo to hi repeats a side, about -1 to 1. stretch: > 1 draws it out along rows or columns."""
    f = np.fft.fft2(rng.standard_normal((N, N)))
    ky = np.fft.fftfreq(N, 1 / N)[:, None] * stretch[0]
    kx = np.fft.fftfreq(N, 1 / N)[None, :] * stretch[1]
    k = np.hypot(kx, ky)
    a = np.where((k >= lo) & (k <= hi), 1.0 / np.maximum(k, 1e-6) ** slope, 0.0)
    g = np.real(np.fft.ifft2(f * a))
    return g / (g.std() * 2.2)


def unit(a, lo=1.0, hi=99.0):
    p, q = np.percentile(a, [lo, hi])
    return np.clip((a - p) / (q - p), 0, 1)


def step(a, lo, hi):
    t = np.clip((a - lo) / (hi - lo), 0, 1)
    return t * t * (3 - 2 * t)


def cells(many, wobble):
    """Distance to the nearest border between the cells of scattered points, in dots."""
    p = rng.random((many, 2)) * N
    all_p = np.concatenate([p + [dx * N, dy * N] for dx in (-1, 0, 1) for dy in (-1, 0, 1)])
    y, x = np.mgrid[0:N, 0:N].astype(float)
    at = np.stack([x + band(3, 40) * wobble, y + band(3, 40) * wobble], -1).reshape(-1, 2)
    d, _ = cKDTree(all_p).query(at, k=2)
    return (d[:, 1] - d[:, 0]).reshape(N, N) * 0.5


def lean(h, metres):
    """Height in metres to the two colours of a normal map."""
    e = metres / N
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) / (2 * e)
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) / (2 * e)
    n = np.stack([-dx, dy, np.ones_like(h)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return n[..., 0] * 0.5 + 0.5, n[..., 1] * 0.5 + 0.5


def save(name, *channels):
    a = (np.clip(np.stack(channels, -1), 0, 1) * 255 + 0.5).astype(np.uint8)
    Image.fromarray(a, "RGBA").save(os.path.join(TO, name + ".png"), optimize=True)
    print(name, [round(float(c.mean()), 3) for c in channels], [round(float(c.std()), 3) for c in channels])


def road():
    net = cells(60, 5)
    crack = (1 - step(net, 0.3, 1.3)) * step(band(2, 7), 0.15, 0.6) * 0.8
    crack = np.maximum(crack, (1 - step(cells(900, 4), 0.3, 1.2)) * step(band(1, 6), 0.45, 0.85))      # crazed like a crocodile's skin here and there
    h = band(2, 9, slope=1.2) * 0.012 + band(9, 45, slope=1.1) * 0.0045 + band(45, 160, slope=0.8) * 0.0012
    h -= gaussian_filter(crack, 1.2, mode="wrap") * 0.006
    r, g = lean(h, 8.0)
    save("road_relief", r, g, unit(h), crack)
    # Drops of oil, most small, a few large, each with a softer ring around it.
    stain = np.zeros((N, N))
    y, x = np.mgrid[0:N, 0:N]
    wob = band(8, 60) * 5
    for k in range(150):
        cx, cy, big = rng.random() * N, rng.random() * N, 2.5 + 26 * rng.random() ** 5
        dx = (x - cx + N / 2) % N - N / 2
        dy = ((y - cy + N / 2) % N - N / 2) * rng.uniform(0.6, 1.0)
        d = np.hypot(dx, dy) + wob * min(big / 14, 1)
        stain = np.maximum(stain, (1 - step(d, big * 0.45, big)) * rng.uniform(0.35, 1.0))
    stain = np.clip(stain + 0.35 * step(band(2, 14), 0.35, 1.0), 0, 1)
    fine = (1 - step(cells(120, 7), 0.25, 1.0)) * step(band(2, 9), 0.35, 0.8)
    save("road_wear", stain, unit(band(1, 10)), fine, step(band(60, 300, slope=0.3), 0.55, 1.2))


def walls():
    trowel = band(3, 26, slope=1.3) * 0.0050 + band(26, 110, slope=1.0) * 0.0011 + band(110, 420, slope=0.2) * 0.00050
    r, g = lean(trowel, 3.0)
    pores = step(band(70, 260, slope=0.2), 0.85, 1.25)
    c = band(2, 12, slope=1.3) * 0.0035 + band(60, 380, slope=0.4) * 0.00035 - gaussian_filter(pores, 0.8, mode="wrap") * 0.0016
    y = np.arange(N)
    c += (np.abs((y / N * 6) % 1 - 0.5) < 0.012)[:, None] * -0.0022          # marks of the boards, half a metre each
    c = gaussian_filter(c, 0.7, mode="wrap")
    b, a = lean(c, 3.0)
    save("facade_grain", r, g, b, a)
    run = band(8, 160, stretch=(14.0, 1.0), slope=0.7)
    run = step(run + 0.5 * band(2, 8), 0.15, 1.3)
    mend = cells(26, 26)
    crack = (1 - step(cells(34, 20), 0.5, 1.5)) * step(band(1, 5), 0.35, 0.7)
    gone = step(band(2, 10), 0.95, 1.05)
    save("facade_dirt", run, unit(band(1, 14, slope=1.4)), np.maximum(crack, 0.55 * gone), unit(band(3, 60, slope=1.0)))


def height_of(name):
    """How far a surface stands out, worked back from its normal map; 0 the deepest, 1 the highest."""
    a = np.asarray(Image.open(os.path.join(TO, name + ".jpg")).convert("RGB").resize((N, N), Image.LANCZOS), np.float32) / 255 * 2 - 1
    z = np.maximum(a[..., 2], 0.15)
    gx, gy = -a[..., 0] / z, a[..., 1] / z
    ky = np.fft.fftfreq(N)[:, None] * 2j * np.pi
    kx = np.fft.fftfreq(N)[None, :] * 2j * np.pi
    down = np.abs(kx) ** 2 + np.abs(ky) ** 2
    down[0, 0] = 1
    h = np.real(np.fft.ifft2(-(kx * np.fft.fft2(gx) + ky * np.fft.fft2(gy)) / down)) * -1
    h = -h if np.corrcoef(((np.roll(h, -1, 1) - np.roll(h, 1, 1)) / 2).ravel(), gx.ravel())[0, 1] < 0 else h
    h = h - gaussian_filter(h, N / 7, mode="wrap")
    return unit(h, 1.5, 98.5)


def stones():
    r, g = height_of("rock_face_03_nor"), height_of("rocks_ground_01_nor")
    a = (np.stack([r, g, np.zeros_like(r)], -1) * 255 + 0.5).astype(np.uint8)
    Image.fromarray(a, "RGB").save(os.path.join(TO, "stone_heights.png"), optimize=True)


road()
walls()
stones()
