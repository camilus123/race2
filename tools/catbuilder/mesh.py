"""The skin as triangles, from the distance field: surface nets, pulled onto the surface."""
import numpy as np
from numba import njit
import shape

NECK = np.array([0.0, -0.80, 0.60])      # across this the fine mesh of the head ends and that of the body begins
CUT = 5.0


@njit(cache=True)
def nets(g):
    nx, ny, nz = g.shape
    idx = -np.ones((nx, ny, nz), np.int32)
    pts = []
    for i in range(nx - 1):
        for j in range(ny - 1):
            for k in range(nz - 1):
                neg = 0
                for a in range(8):
                    if g[i + (a & 1), j + (a >> 1 & 1), k + (a >> 2)] < 0: neg += 1
                if neg == 0 or neg == 8: continue
                sx = sy = sz = 0.0; n = 0
                for a in range(8):
                    for bit in (1, 2, 4):
                        if a & bit: continue
                        b = a | bit
                        va = g[i + (a & 1), j + (a >> 1 & 1), k + (a >> 2)]; vb = g[i + (b & 1), j + (b >> 1 & 1), k + (b >> 2)]
                        if (va < 0) == (vb < 0): continue
                        t = va / (va - vb)
                        sx += (a & 1) + (t if bit == 1 else 0.0); sy += (a >> 1 & 1) + (t if bit == 2 else 0.0); sz += (a >> 2) + (t if bit == 4 else 0.0); n += 1
                idx[i, j, k] = len(pts); pts.append((i + sx / n, j + sy / n, k + sz / n))
    tri = []
    for i in range(1, nx - 1):
        for j in range(1, ny - 1):
            for k in range(1, nz - 1):
                s = g[i, j, k] < 0
                for ax in range(3):
                    o = g[i + (ax == 0), j + (ax == 1), k + (ax == 2)] < 0
                    if s == o: continue
                    if ax == 0: q = (idx[i, j - 1, k - 1], idx[i, j, k - 1], idx[i, j, k], idx[i, j - 1, k])
                    elif ax == 1: q = (idx[i - 1, j, k - 1], idx[i - 1, j, k], idx[i, j, k], idx[i, j, k - 1])
                    else: q = (idx[i - 1, j - 1, k], idx[i, j - 1, k], idx[i, j, k], idx[i - 1, j, k])
                    if min(q) < 0: continue
                    if s: tri.append((q[0], q[1], q[2])); tri.append((q[0], q[2], q[3]))
                    else: tri.append((q[0], q[2], q[1])); tri.append((q[0], q[3], q[2]))
    return np.array(pts), np.array(tri)


def surface(lo, hi, step):
    lo = np.array(lo, float); n = np.ceil((np.array(hi) - lo) / step).astype(int) + 1
    p, t = nets(shape.grid(lo, step, *n))
    p = lo + p * step
    for _ in range(3):
        p = p - shape.normals(p) * np.clip(shape.values(p), -step * 0.3, step * 0.3)[:, None]
    return p, t


def tidy(p, t):
    used = np.unique(t); new = -np.ones(len(p), int); new[used] = np.arange(len(used))
    return p[used], new[t]


def skin(fine=0.075, coarse=0.26):
    H = shape.HEAD
    hp, ht = surface(H + [-7.6, -9.0, -7.0], H + [7.6, 9.2, 8.5], fine)
    bp, bt = surface([-9.5, -0.6, -22.0], [9.5, 34.0, 46.5], coarse)
    side = lambda p, t: ((p - H) @ NECK)[t]
    ht = ht[side(hp, ht).max(1) < CUT + 0.3]
    bt = bt[side(bp, bt).max(1) > CUT]
    hp, ht = tidy(hp, ht); bp, bt = tidy(bp, bt)
    p = np.vstack([hp, bp]); t = np.vstack([ht, bt + len(hp)])
    n = shape.normals(p)
    # Outward faces, whichever way round they came.
    f = np.cross(p[t[:, 1]] - p[t[:, 0]], p[t[:, 2]] - p[t[:, 0]])
    turned = (f * n[t].mean(1)).sum(1) < 0
    t[turned] = t[turned][:, ::-1]
    return p, n, t
