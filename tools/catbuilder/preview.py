"""A picture of the CAT without the game, on the processor, for judging colours and combing:
python tools/catbuilder/preview.py <out folder> [ref face side back front top]"""
import gzip, json, math, os, sys
import numpy as np, cv2
from numba import njit, prange
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import shape, coat
KINDS = {}


def load():
    with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'data', 'cat', 'cat.bin'), 'rb') as f:
        head = json.loads(f.read(int.from_bytes(f.read(4), 'little'))); all_ = gzip.decompress(f.read())
    return head, {n: np.frombuffer(all_, k, b // np.dtype(k).itemsize, a) for n, k, a, b in head['parts']}


@njit(parallel=True, fastmath=True)
def grow(im, zb, q, n, d, L, w, mid, tip, eye, M, f, W, H, sun, bands):
    for band in prange(bands):
        y0 = H * band // bands; y1 = H * (band + 1) // bands
        for h in range(len(q)):
            v = q[h] - eye; z0 = (M[2] * v).sum()
            if z0 < 1: continue
            nv = -(n[h] * v).sum() / math.sqrt((v * v).sum())
            if nv < -0.5: continue
            sy = H / 2 - (M[1] * v).sum() / z0 * f
            if sy < y0 - L[h] / z0 * f - 3 or sy > y1 + L[h] / z0 * f + 3: continue
            d0 = d[h] + n[h] * 0.75; d0 /= math.sqrt((d0 * d0).sum())
            steps = max(int(L[h] / z0 * f * 1.2), 2)
            for s in range(steps + 1):
                t = s / steps; p = q[h] + L[h] * (d0 * t + (d[h] - d0) * t * t) - eye
                z = (M[2] * p).sum(); px = W / 2 + (M[0] * p).sum() / z * f; py = H / 2 - (M[1] * p).sum() / z * f
                r = max(w[h] * 0.04 * (1 - 0.5 * t) / z * f, 0.9)
                T = d0 + (d[h] - d0) * 2 * t; T /= math.sqrt((T * T).sum())
                tl = (T * sun).sum(); sl = math.sqrt(max(1 - tl * tl, 0)); nl = (n[h] * sun).sum()
                deep = 0.22 + 0.78 * min(t / 0.8, 1.0)
                lit = 2.0 * deep * max((nl + 0.28) / 1.28, 0) * (0.55 + 0.45 * sl)
                amb = 0.55 * (0.3 + 0.7 * min(t / 0.75, 1)) * (0.65 + 0.35 * n[h][1])
                for yy in range(int(py - r / 2 + 0.5), int(py + r / 2 + 0.5) + (1 if r < 1 else 0)):
                    if yy < y0 or yy >= y1: continue
                    for xx in range(int(px - r / 2 + 0.5), int(px + r / 2 + 0.5) + (1 if r < 1 else 0)):
                        if xx < 0 or xx >= W or z >= zb[yy, xx]: continue
                        zb[yy, xx] = z
                        for c in range(3):
                            a = mid[h, c]; col = a * (0.62 + 0.38 * min(t / 0.4, 1)); k = min(max((t - 0.55) / 0.45, 0), 1); col += (tip[h, c] - col) * k
                            im[yy, xx, c] = col * (lit * (1.0, 0.9, 0.78)[c] + amb * (0.8, 0.9, 1.05)[c])


@njit(parallel=True, fastmath=True)
def solid(im, zb, p, n, c, t, eye, M, f, W, H, sun):
    for band in prange(32):
        y0 = H * band // 32; y1 = H * (band + 1) // 32
        for k in range(len(t)):
            s = np.empty((3, 3)); bad = False
            for i in range(3):
                v = p[t[k, i]] - eye; z = (M[2] * v).sum()
                if z < 1: bad = True; break
                s[i, 0] = W / 2 + (M[0] * v).sum() / z * f; s[i, 1] = H / 2 - (M[1] * v).sum() / z * f; s[i, 2] = z
            if bad or s[:, 1].max() < y0 or s[:, 1].min() > y1: continue
            ar = (s[1, 0] - s[0, 0]) * (s[2, 1] - s[0, 1]) - (s[2, 0] - s[0, 0]) * (s[1, 1] - s[0, 1])
            if abs(ar) < 1e-9: continue
            for y in range(max(int(s[:, 1].min()), y0), min(int(s[:, 1].max()) + 2, y1)):
                for x in range(max(int(s[:, 0].min()), 0), min(int(s[:, 0].max()) + 2, W)):
                    a = ((s[1, 0] - x) * (s[2, 1] - y) - (s[2, 0] - x) * (s[1, 1] - y)) / ar; b = ((s[2, 0] - x) * (s[0, 1] - y) - (s[0, 0] - x) * (s[2, 1] - y)) / ar; g = 1 - a - b
                    if a < -1e-6 or b < -1e-6 or g < -1e-6: continue
                    z = a * s[0, 2] + b * s[1, 2] + g * s[2, 2]
                    if z >= zb[y, x]: continue
                    zb[y, x] = z; N = n[t[k, 0]]; l = 2.0 * max((N * sun).sum(), 0) + 0.45 * (0.65 + 0.35 * N[1])
                    for q in range(3): im[y, x, q] = c[t[k, 0], q] * l


def ball():
    a, b = np.meshgrid(np.linspace(0, np.pi, 90), np.linspace(0, 2 * np.pi, 160), indexing='ij'); i = np.arange(89 * 159)
    v = np.stack([np.sin(a) * np.cos(b), np.sin(a) * np.sin(b), -np.cos(a)], -1).reshape(-1, 3); r = np.arange(89)[:, None] * 160 + np.arange(159); r = r.ravel()
    return v, np.vstack([np.stack([r, r + 1, r + 160], 1), np.stack([r + 1, r + 161, r + 160], 1)])


def main():
    head, d = load(); out = sys.argv[1]; lin = lambda a: (a / 255.0) ** 2.2
    hp = d['hair_p'].reshape(-1, 4).astype(float); hd = d['hair_d'].reshape(-1, 4).astype(float); hn = d['hair_n'].reshape(-1, 4)[:, :3] / 127.5 - 1.0
    mid = lin(d['hair_m'].reshape(-1, 4)[:, :3]); tip = lin(d['hair_t'].reshape(-1, 4)[:, :3])
    sp = d['skin_p'].reshape(-1, 3).astype(float); sn = d['skin_n'].reshape(-1, 3).astype(float); sc = lin(d['skin_c'].reshape(-1, 4)[:, :3]) * 0.8; st = d['skin_i'].reshape(-1, 3)
    wp = d['whisk_p'].reshape(-1, 3).astype(float); wn = d['whisk_n'].reshape(-1, 3).astype(float); wc = d['whisk_c'].reshape(-1, 3).astype(float); wt = d['whisk_i'].reshape(-1, 3)
    H = shape.HEAD + [0, shape.LONGER, 0]; views = {'ref': ((-52, 12, -68), (0, 20, 2), 40), 'face': ((-15, H[1] + 3, -50), H + [0, 1, -1], 22), 'side': ((-125, 24, 8), (0, 19, 8), 32), 'back': ((60, 45, 80), (0, 18, 6), 38), 'front': ((0, 20, -110), (0, 20, 0), 26), 'top': ((-30, 100, 40), (0, 18, 4), 34), 'close': ((-22, H[1] - 1, -36), H + [0, -0.5, -3], 14)}
    for name in sys.argv[2:] or ['ref', 'face']:
        eye, at, fov = views[name]; eye = np.array(eye, float); S = 2; W, h = 900 * S, 900 * S
        z = np.array(at, float) - eye; z /= np.linalg.norm(z); x = np.cross(z, [0, 1, 0]); x /= np.linalg.norm(x); M = np.stack([x, np.cross(x, z), z])
        f = h / 2 / math.tan(math.radians(fov / 2)); im = np.zeros((h, W, 3)) + np.array([0.18, 0.22, 0.26]); zb = np.full((h, W), 1e9)
        sun = -M[0] * 0.75 + np.array([0, 0.62, 0]) - z * 0.55; sun /= np.linalg.norm(sun)
        solid(im, zb, sp, sn, sc, st, eye, M, f, W, h, sun); solid(im, zb, wp, wn, wc, wt, eye, M, f, W, h, sun)
        v, t = ball()
        for sg in (-1, 1):
            r = np.hypot(v[:, 0], v[:, 1]); c = np.where((np.abs(v[:, 0]) < 0.12 * np.sqrt(np.clip(1 - (v[:, 1] / 0.55) ** 2, 0, 1)))[:, None], 0.01, np.array([0.33, 0.45, 0.17]) * (1.1 - 0.5 * r)[:, None]); c = np.where((r > 0.86)[:, None], 0.02, c)
            solid(im, zb, v * head['eye_r'] + np.array(head['eyes'][0 if sg > 0 else 1]), v, c, t, eye, M, f, W, h, sun)
        grow(im, zb, hp[:, :3], hn, hd[:, :3], hp[:, 3], hd[:, 3], mid, tip, eye, M, f, W, h, sun, 64)
        im = cv2.resize(im, (900, 900), interpolation=cv2.INTER_AREA)[:, :, ::-1]
        cv2.imwrite(f'{out}/pre_{name}.png', (np.clip(im, 0, 1) ** (1 / 2.2) * 255).astype(np.uint8))


main()
