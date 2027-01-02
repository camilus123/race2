"""Builds the CAT: python tools/catbuilder/build.py [hairs]. Writes data/cat/cat.bin, which scripts/world/cat.gd reads.

The file: 4 bytes length of the head, the head as JSON ({"parts": [[name, type, from, bytes], ...]}), then everything in one gzip stream.
Everything is made from nothing here; no model, scan or picture goes in."""
import gzip, json, os, sys, time
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import shape, mesh, coat
from scipy.cluster.vq import kmeans2
from scipy.spatial import cKDTree
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'data', 'cat'); WIDE = 1024
rng = np.random.default_rng(7)
HAIRS = int(sys.argv[1]) if len(sys.argv) > 1 else 1024 * 1024
t0 = time.time()
def say(*a): print('%5.1f s' % (time.time() - t0), *a, flush=True)


def scatter(p, t, many, dense):
    """Places on the triangles, `dense` times as close where that is higher."""
    a, b, c = p[t[:, 0]], p[t[:, 1]], p[t[:, 2]]
    area = np.linalg.norm(np.cross(b - a, c - a), axis=1) * 0.5 * dense[t].mean(1)
    k = np.searchsorted(np.cumsum(area) / area.sum(), rng.random(many)); k = np.minimum(k, len(t) - 1)
    u, v = np.sqrt(rng.random(many)), rng.random(many)
    q = a[k] * (1 - u)[:, None] + b[k] * (u * (1 - v))[:, None] + c[k] * (u * v)[:, None]
    for _ in range(2): q = q - shape.normals(q) * np.clip(shape.values(q), -0.1, 0.1)[:, None]
    return q


def skin():
    p, n, t = mesh.skin(); say('skin', len(p), 'points', len(t), 'triangles')
    o = coat.parts(p); kind = coat.bare(p, o); mid, tip = coat.colours(p, n, o)
    # Between the hairs one sees the hair's own shade, darker.
    c = mid * coat.step(1.2, 0.3, coat.length(p, n, o))[:, None] * 0.35 + mid * 0.55
    for k, col in ((1, coat.NOSE), (2, coat.LINER), (3, coat.LINER), (4, coat.PAD)): c[kind == k] = col
    c[(kind == 0) & (o['ear_in'] > 0)] = coat.PINK * 0.9
    wet = np.where(kind == 1, 1.0, np.where(kind == 2, 0.8, np.where(kind == 3, 0.5, 0.0)))
    long = coat.length(p, n, o) * (kind == 0)
    return p, n, t, c, wet, o, kind, long


def whiskers():
    """Long stiff hairs: thin tubes that taper. Point, direction across, colour."""
    P, N, C, T = [], [], [], []
    def one(a, d, L, r, droop):
        d = np.array(d, float); d /= np.linalg.norm(d); m = 18; s = np.linspace(0, 1, m); base = len(P)
        q = a + d * (s * L)[:, None] + np.outer(s ** 2, [0, -droop * L, 0]) + np.outer(s ** 2, [0, 0, 0.22 * L])
        g = np.gradient(q, axis=0); g /= np.linalg.norm(g, axis=1)[:, None]
        e = np.cross(g, [0.1, 1, 0.2]); e /= np.linalg.norm(e, axis=1)[:, None]; f = np.cross(g, e)
        for i in range(m):
            for k in range(5):
                w = k * 2 * np.pi / 5; v = e[i] * np.cos(w) + f[i] * np.sin(w)
                P.append(q[i] + v * r * (1 - s[i]) ** 0.7); N.append(v); C.append(np.array([0.9, 0.88, 0.84]) * (0.8 + 0.2 * s[i]))
        for i in range(m - 1):
            for k in range(5):
                a0 = base + i * 5 + k; a1 = base + i * 5 + (k + 1) % 5; T.append((a0, a1, a0 + 5)); T.append((a1, a1 + 5, a0 + 5))
    for sg in (-1, 1):
        for r_, yy in enumerate((-1.45, -1.72, -1.98)):
            for k in range(4):
                a = np.array([sg * (0.62 + 0.27 * k + 0.08 * r_), yy + 0.05 * k, -5.6]); b = a.copy()
                for z in np.linspace(-7, -3, 400):          # where a line from ahead meets the muzzle
                    b[2] = z
                    if shape.head(b[0], b[1], b[2]) < -0.02: break
                L = rng.uniform(4.2, 5.6) + 0.9 * k
                one(b + shape.HEAD, [sg * 1.0, 0.24 - 0.22 * r_ + rng.normal(0, 0.05), -0.42 + 0.12 * k + rng.normal(0, 0.05)], L, 0.026, 0.16)
        for k in range(4):
            a = np.array([sg * (1.45 + 0.28 * k), 1.75 + 0.05 * k, -4.5]); b = a.copy()
            for z in np.linspace(-6, -1, 400):
                b[2] = z
                if shape.head(b[0], b[1], b[2]) < -0.02: break
            one(b + shape.HEAD, [sg * (0.35 + 0.15 * k), 1.0, -0.45], rng.uniform(2.6, 3.6), 0.018, 0.05)
    return np.array(P), np.array(N), np.array(C), np.array(T)


def hairs(p, n, t, o, kind, long):
    dense = np.where(o['head'] > 0.5, 3.6, 1.0) * (1 + 1.4 * coat.step(5, 1.5, p[:, 1])); dense = np.where(o['ear_in'] > 0, np.where(o['ear_edge'] < 0.7, 0.8, 0.22), dense)
    near = np.linalg.norm(o['h'] - [0, -1.0, -5.0], axis=1); dense *= 1 + 1.6 * coat.step(3.5, 1.5, near)
    dense[kind > 0] = 0
    q = scatter(p, t, int(HAIRS * 1.06), dense)
    oq = coat.parts(q); q = q[coat.bare(q, oq) == 0][:HAIRS]; q = q[:len(q) // WIDE * WIDE]
    nq = shape.normals(q); oq = coat.parts(q); say('roots', len(q))
    d, lift = coat.flow(q, nq, oq); L = coat.length(q, nq, oq)
    mid, tip = coat.colours(q, nq, oq)
    # Hairs hang together in locks: their tips lean towards that of a leader nearby. Small locks in larger ones.
    end = q + (d * (1 - lift)[:, None] + nq * lift[:, None]) * L[:, None]
    for share, pull in ((0.035, 0.42), (0.008, 0.26)):
        lead = rng.permutation(len(q))[:int(len(q) * share)]; _, w = cKDTree(q[lead]).query(q, workers=-1); lead = lead[w]
        k = pull * coat.step(0.25, 0.9, L) * (0.6 + 0.4 * coat.noise(q, 0.7, 60))
        away = np.linalg.norm(q[lead] - q, axis=1); k = k * coat.step(1.6, 0.5, away)
        end += (end[lead] - end) * k[:, None]
        shade = 1 + 0.16 * (rng.random(len(q))[lead] - 0.5); mid = mid * shade[:, None]; tip = tip * shade[:, None]
    L = L * rng.uniform(0.72, 1.12, len(q))
    way = end - q + rng.normal(0, 0.05, q.shape) * L[:, None]; way /= np.linalg.norm(way, axis=1)[:, None]
    low = (way * nq).sum(1); way += nq * np.maximum(0.10 - low, 0)[:, None]; way /= np.linalg.norm(way, axis=1)[:, None]
    over = q[:, 1] + way[:, 1] * L; L = np.where(over < 0.03, np.maximum(L * 0.4, (q[:, 1] - 0.03) / np.maximum(-way[:, 1], 0.05) * 0.95).clip(0.05, L), L)
    b, w = coat.weights(q, oq)
    thick = np.where(oq['head'] > 0.5, 0.62, 1.0) * (0.75 + 0.5 * rng.random(len(q))) * np.interp(L, [0.1, 0.6, 1.5], [0.6, 0.85, 1.1])
    # From a random order any first part of them is a thinner coat over the whole body.
    say('hairs combed')
    return q, nq, way, L, mid, tip, b, w, coat.breath(q, oq), thick


PATCHES, EACH = int(sys.argv[2]) if len(sys.argv) > 2 else 120, 64           # patches of coat that the game draws or leaves out as a whole; hairs in one instance


def patches(q, n, b, w, L):
    """Sorts the hairs into patches that lie together and are about as long, in each in a random order as before, so that
    the first part of a patch is a thinner coat on it. Returns the order, and for each patch what the game must know:
    its first instance, how many, its middle, how far its hairs reach from there, how long they are, its bones and what each of them does."""
    f = np.column_stack([q / 9.0, n * 0.5, np.log(L.clip(0.15)) * 0.9]); some = f[rng.permutation(len(f))[:50000]]
    mid, _ = kmeans2(some, PATCHES, iter=25, minit='++', seed=7); _, own = cKDTree(mid).query(f, workers=-1)
    order, rows, first = [], [], 0
    for k in range(PATCHES):
        i = rng.permutation(np.flatnonzero(own == k)); i = i[:len(i) // EACH * EACH]
        if not len(i): continue
        c = q[i].mean(0); far = (np.linalg.norm(q[i] - c, axis=1) + L[i]).max(); share = np.zeros(coat.BONES)
        for x in range(4): np.add.at(share, b[i, x], w[i, x] / 255.0)
        bones = np.argsort(-share)[:4]; s = share[bones] / share[bones].sum()
        rows.append([first, len(i) // EACH] + np.round(c, 2).tolist() + [round(float(far), 2), round(float(np.percentile(L[i], 85)), 3)] + bones.tolist() + np.round(s, 3).tolist())
        order.append(i); first += len(i) // EACH
    order = np.concatenate(order); say('patches', len(rows), 'hairs left', len(order), 'long', np.round(np.percentile([r[6] for r in rows], [5, 25, 50, 75, 95]), 2), 'reach', np.round(np.percentile([r[5] for r in rows], [5, 50, 95]), 1))
    return order, rows


def main():
    os.makedirs(OUT, exist_ok=True); parts = []; blob = bytearray()
    def put(name, a, kind):
        a = np.ascontiguousarray(a, kind); parts.append([name, kind, len(blob), a.nbytes]); blob.extend(a.tobytes())
    srgb = lambda c: np.clip(np.round(np.clip(c, 0, 1) ** (1 / 2.2) * 255), 0, 255)
    p, n, t, c, wet, o, kind, long = skin(); p0, n0 = p, n
    b, w = coat.weights(p, o); q, s = shape.stretch(p); n = n / np.stack([np.ones_like(s), s, np.ones_like(s)], 1); n /= np.linalg.norm(n, axis=1)[:, None]
    p = q; put('skin_p', p, '<f4'); put('skin_n', n, '<f4'); put('skin_i', t[:, ::-1], '<i4'); put('skin_c', np.column_stack([srgb(c), np.round(wet * 255)]), 'u1')
    put('skin_b', b, 'u1'); put('skin_w', w, 'u1'); put('skin_x', np.column_stack([coat.breath(p, o), long]), '<f4')
    P, N, C, T = whiskers(); P = shape.stretch(P)[0]; put('whisk_p', P, '<f4'); put('whisk_n', N, '<f4'); put('whisk_c', C, '<f4'); put('whisk_i', T[:, ::-1], '<i4')
    q, nq, way, L, mid, tip, b, w, br, thick = hairs(p0, n0, t, o, kind, long)
    q, s = shape.stretch(q); e = np.stack([np.ones_like(s), s, np.ones_like(s)], 1); nq = nq / e; nq /= np.linalg.norm(nq, axis=1)[:, None]
    way = way * e; k = np.linalg.norm(way, axis=1); way /= k[:, None]; L = L * k
    order, coats = patches(q, nq, b, w, L)
    q, nq, way, L, mid, tip, b, w, br, thick = [x[order] for x in (q, nq, way, L, mid, tip, b, w, br, thick)]
    more = -len(q) % WIDE                                        # the pictures have full rows
    q, nq, way, L, mid, tip, b, w, br, thick = [np.concatenate([x, np.zeros((more,) + x.shape[1:], x.dtype)]) for x in (q, nq, way, L, mid, tip, b, w, br, thick)]
    put('hair_p', np.column_stack([q, L]), '<f4'); put('hair_n', np.column_stack([nq * 0.5 + 0.5, br]) * 255 + 0.5, 'u1')
    put('hair_d', np.column_stack([way, thick]), '<f2')
    put('hair_m', np.column_stack([srgb(mid), rng.integers(0, 256, len(q))]), 'u1'); put('hair_t', np.column_stack([srgb(tip), rng.integers(0, 256, len(q))]), 'u1')
    put('hair_b', b, 'u1'); put('hair_w', w, 'u1')
    head = json.dumps({'parts': parts, 'bytes': len(blob), 'wide': WIDE, 'hairs': len(q), 'each': EACH, 'patches': coats, 'joints': np.round(shape.stretch(coat.joints())[0], 3).tolist(), 'eyes': shape.stretch(shape.HEAD + shape.EYE * np.array([[1, 1, 1], [-1, 1, 1]]))[0].tolist(), 'eye_r': shape.EYE_R * (1 + shape.LARGER),
        'paws': shape.PAWS[:, :3].tolist()}).encode()
    z = gzip.compress(bytes(blob), 7, mtime=0)
    with open(os.path.join(OUT, 'cat.bin'), 'wb') as f: f.write(len(head).to_bytes(4, 'little')); f.write(head); f.write(z)
    say('written, %.1f MB' % ((len(z) + len(head)) / 1e6))


if __name__ == '__main__': main()
