"""blender -b --factory-startup --python tools/carbuilder/build.py -- <car id> [...] [--quick] [--out=<folder>]
Builds the cars' models (data/cars/<id>/body.glb and look.json). --quick: no shading, near model only."""
import importlib, json, os, sys, time
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE); sys.path.insert(0, os.path.join(HERE, 'cars'))
import glb, look
from mesh import thin


def ambient(pieces, rays=48, reach=.9, road=True):
    """How much of the sky each corner sees, worked out by rays against all solid parts."""
    from mathutils.bvhtree import BVHTree
    from mathutils import Vector
    solid = [p for p in pieces if p.mat not in ('glass', 'lens') and not getattr(p, 'thin', False)]
    V = np.concatenate([p.V for p in solid]); off = np.cumsum([0] + [len(p.V) for p in solid])
    T = np.concatenate([p.T + o for p, o in zip(solid, off)])
    tree = BVHTree.FromPolygons(V.tolist(), T.tolist())
    k = np.arange(rays) + .5
    r = np.sqrt(k / rays); a = k * 2.399963
    L = np.stack([r * np.cos(a), r * np.sin(a), np.sqrt(1 - r * r)], 1)
    memo = {}
    for p in pieces:
        N = p.N; u = np.cross(N, np.where(np.abs(N[:, 1:2]) < .9, [[0, 1., 0]], [[1., 0, 0]])); u /= np.linalg.norm(u, axis=1, keepdims=True) + 1e-12
        w = np.cross(N, u)
        out = np.ones(len(p.V))
        for i in range(len(p.V)):
            key = (*np.round(p.V[i], 4), *np.round(N[i], 1))
            if key in memo:
                out[i] = memo[key]; continue
            D = L[:, 0:1] * u[i] + L[:, 1:2] * w[i] + L[:, 2:3] * N[i]
            o = p.V[i] + N[i] * .006
            s = 0.
            for d in D.tolist():
                # Started a little way out: what is nearer than that is a joint, not a shade on the panel.
                h = tree.ray_cast(Vector((o[0] + d[0] * .02, o[1] + d[1] * .02, o[2] + d[2] * .02)), Vector(d), reach)[3]
                if h is not None:
                    s += (h / reach) ** .6
                elif road and d[1] < 0:
                    s += .55 + .45 * min((o[1] / max(-d[1], 1e-3)) / 1.5, 1)     # the road below, dark under the car
                else:
                    s += 1.
            memo[key] = out[i] = s / rays
        # Evened out a little between neighbours, so that single corners do not stand out as blotches.
        E = np.unique(np.sort(np.concatenate([p.T[:, [0, 1]], p.T[:, [1, 2]], p.T[:, [2, 0]]]), 1), axis=0)
        n = np.bincount(E.ravel(), minlength=len(out)) + 1e-9
        for _ in range(3):
            out = .5 * out + .5 * (np.bincount(E[:, 0], out[E[:, 1]], len(out)) + np.bincount(E[:, 1], out[E[:, 0]], len(out))) / n
        p.shade = out


def finish(pieces):
    """Joins pieces of one material and works colour and shading into their corners."""
    groups = {}
    for p in pieces:
        if len(p.T):
            groups.setdefault('parts' if p.mat in look.PARTS else p.mat, []).append(p)
    out = []
    for m in sorted(groups, key=lambda m: (look.OWN.index(m) if m in look.OWN else -1)):
        V, N, T, C, U = [], [], [], [], []
        n = 0
        for p in groups[m]:
            sh = p.shade if p.shade is not None else np.ones(len(p.V))
            c = np.ones((len(p.V), 3)) if p.C is None else p.C
            if p.C is not None and p.C.shape[1] == 4:          # a lamp's own numbers, not a colour
                C.append(np.concatenate([p.C[:, :1] * sh[:, None], p.C[:, 1:]], 1)); V.append(p.V); N.append(p.N); T.append(p.T + n)
                U.append(p.UV); n += len(p.V); continue
            if m == 'parts':
                e = look.PARTS[p.mat]
                c = c * look.srgb_to_linear(e[:3])
                uv = np.tile([(look.NAMES.index(p.mat) + .5) / len(look.NAMES), .5], (len(p.V), 1))
            else:
                uv = p.UV if p.UV is not None else np.zeros((len(p.V), 2))
            C.append(np.concatenate([look.linear_to_srgb(c * (sh[:, None] if m not in ('glass', 'lens') else 1)), np.ones((len(c), 1))], 1))
            V.append(p.V); N.append(p.N); T.append(p.T + n); U.append(uv); n += len(p.V)
        out.append((m, np.concatenate(V), np.concatenate(N), np.concatenate(T), np.concatenate(C), np.concatenate(U)))
    return out


def main():
    a = sys.argv[sys.argv.index('--') + 1:]
    quick = '--quick' in a
    out = next((x[6:] for x in a if x.startswith('--out=')), None)
    for car in [x for x in a if not x.startswith('--')]:
        mod = importlib.import_module(car)
        t0 = time.time(); meshes = {}; facts = {}
        for d in ((0,) if quick else (0, 1, 2)):
            nodes, f = mod.build(d)
            if d == 0:
                facts = f
            before = sum(len(p.T) for ps in nodes.values() for p in ps)
            nodes = {n: [thin(p, (.0006 if p.mat in ('paint', 'glass') else .0013, .0016 if p.mat in ('paint', 'glass') else .003, .006)[d], (.085 if p.mat == 'paint' else .17, .14 if p.mat == 'paint' else .3, .8)[d], shade=(.018, .03, .14)[d] if p.mat == 'paint' else None) for p in ps] for n, ps in nodes.items()}
            print('    thinned from', before, 'to', sum(len(p.T) for ps in nodes.values() for p in ps))
            if not quick:
                for n, ps in nodes.items():
                    ambient(ps, 48 if d == 0 else 24, road=n.startswith('body'))      # a wheel turns: no dark side of its own
            if quick:
                tally = {}
                for p in nodes['body']:
                    tally[p.mat] = tally.get(p.mat, 0) + len(p.T)
                print('   ', sorted(tally.items(), key=lambda t: -t[1]))
            for n, ps in nodes.items():
                meshes[n if d == 0 else '%s_%d' % (n, d)] = finish(ps)
            print('%s level %d: %s  (%.0f s)' % (car, d, ', '.join('%s %d' % (n, sum(len(p.T) for p in ps)) for n, ps in nodes.items()), time.time() - t0), flush=True)
        folder = out or os.path.join(HERE, '..', '..', 'data', 'cars', car)
        os.makedirs(folder, exist_ok=True)
        path = os.path.join(folder, 'body.glb' if not out else car + '.glb')
        glb.write(path, meshes)
        with open(os.path.join(folder, 'look.json' if not out else car + '.json'), 'w', newline='\n') as fh:
            json.dump(facts, fh, indent='\t'); fh.write('\n')
        for n, ps in meshes.items():
            print('   ', n, {m[0]: len(m[3]) for m in ps})
        print('wrote', os.path.abspath(path), os.path.getsize(path) // 1024, 'KB')


main()
