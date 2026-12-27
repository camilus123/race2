"""Turns the formulas of shape.py into triangles, cuts them along exact outlines and builds the small
hard parts. Everything is plain numpy."""
import numpy as np
from shape import along


class Piece:
    """Triangles of one material. C: a colour per corner (multiplied with the material's), UV in metres."""

    def __init__(s, V, N, T, mat, C=None, UV=None):
        s.V, s.N, s.T, s.mat = np.asarray(V, float), np.asarray(N, float), np.asarray(T, int).reshape(-1, 3), mat
        s.C, s.UV = C, UV
        s.shade = None

    def copy(s):
        p = Piece(s.V.copy(), s.N.copy(), s.T.copy(), s.mat, None if s.C is None else s.C.copy(), None if s.UV is None else s.UV.copy())
        return p

    def moved(s, d):
        p = s.copy()
        p.V = p.V + np.asarray(d, float)
        return p

    def turned(s, R, about=(0, 0, 0)):
        p = s.copy()
        R = np.asarray(R, float)
        a = np.asarray(about, float)
        p.V = (p.V - a) @ R.T + a
        p.N = p.N @ R.T
        return p

    def mirrored(s):
        p = s.copy()
        p.V[:, 0] *= -1
        p.N[:, 0] *= -1
        p.T = p.T[:, ::-1]
        return p

    def as_mat(s, mat):
        p = s.copy()
        p.mat = mat
        return p

    def flipped(s):
        p = s.copy()
        p.N = -p.N
        p.T = p.T[:, ::-1]
        return p


def rot(axis, deg):
    a = np.radians(deg)
    c, s = np.cos(a), np.sin(a)
    return np.array({'x': [[1, 0, 0], [0, c, -s], [0, s, c]], 'y': [[c, 0, s], [0, 1, 0], [-s, 0, c]], 'z': [[c, -s, 0], [s, c, 0], [0, 0, 1]]}[axis])


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def gradient(F, P, h=4e-4):
    g = np.empty_like(P)
    for k in range(3):
        d = np.zeros(3)
        d[k] = h
        g[:, k] = (F(P + d) - F(P - d)) / (2 * h)
    return g


def project(F, P, steps=4):
    P = P.copy()
    for _ in range(steps):
        g = gradient(F, P)
        f = F(P)
        d = f / np.maximum(np.einsum('ij,ij->i', g, g), 0.05)
        P -= np.clip(d, -0.05, 0.05)[:, None] * g
    return P


def edges_of(T):
    """Unique edges, and for each triangle its three edge numbers (ab, bc, ca)."""
    e = np.sort(np.concatenate([T[:, [0, 1]], T[:, [1, 2]], T[:, [2, 0]]]), axis=1)
    E, inv = np.unique(e, axis=0, return_inverse=True)
    return E, inv.reshape(3, -1).T


def subdivide(T, te, new):
    """Splits triangles at marked edges. new: number of the new point on each edge, or -1. Returns triangles and parents."""
    m = new[te]                       # n x 3
    cnt = (m >= 0).sum(1)
    out, par = [], []
    ids = np.arange(len(T))

    def add(tri, who):
        out.append(np.stack(tri, 1))
        par.append(who)
    k = cnt == 0
    out.append(T[k]); par.append(ids[k])
    for s in range(3):
        a, b, c = T[:, s], T[:, (s + 1) % 3], T[:, (s + 2) % 3]
        ab, bc, ca = m[:, s], m[:, (s + 1) % 3], m[:, (s + 2) % 3]
        k = (cnt == 1) & (ab >= 0)
        add([a[k], ab[k], c[k]], ids[k]); add([ab[k], b[k], c[k]], ids[k])
        k = (cnt == 2) & (ab >= 0) & (ca >= 0)     # corner a is cut off
        add([a[k], ab[k], ca[k]], ids[k]); add([ab[k], b[k], c[k]], ids[k]); add([ab[k], c[k], ca[k]], ids[k])
    k = cnt == 3
    a, b, c = T[k].T
    ab, bc, ca = m[k].T
    for t in ([a, ab, ca], [ab, b, bc], [ca, bc, c], [ab, bc, ca]):
        add(t, ids[k])
    return np.concatenate(out), np.concatenate(par)


def surface(F, lo, hi, cell, dense=()):
    """Closed surface F = 0 as triangles of about one cell in size, one point to a cell. dense: [(axis, from, to, cell), ...],
    where the grid is finer, for parts thinner than a cell. Along x it goes by the distance from the middle."""
    lo, hi = np.array(lo, float), np.array(hi, float)
    ax = []
    for k in range(3):
        if k == 0:                    # even about the middle of the car
            n = int(np.ceil(max(abs(lo[0]), abs(hi[0])) / cell)) + 1
            a = (np.arange(-n, n) + 0.5) * cell
            a = a[(a > lo[0] - cell * 1.5) & (a < hi[0] + cell * 1.5)]
        else:
            a = np.arange(lo[k] - cell, hi[k] + 2 * cell, cell)
        for axis, u, v, c in dense:
            if axis == k:
                h = np.abs(a) if k == 0 else a
                w = u + c * (np.arange(int(round((v - u) / c))) + .5)
                a = np.sort(np.concatenate([a[(h < u - c * .25) | (h > v + c * .25)], w, -w] if k == 0 else [a[(h < u - c * .25) | (h > v + c * .25)], w]))
        ax.append(a)
    nx, ny, nz = map(len, ax)
    G = np.stack(np.meshgrid(*ax, indexing='ij'), -1).reshape(-1, 3)
    f = np.concatenate([F(G[i:i + 200000]) for i in range(0, len(G), 200000)]).reshape(nx, ny, nz)
    f = np.where(np.abs(f) < 1e-9, 1e-9, f)
    neg = f < 0
    acc = np.zeros((nx, ny, nz, 3)); num = np.zeros((nx, ny, nz))
    g3 = G.reshape(nx, ny, nz, 3)
    faces = []
    for k in range(3):
        a = [slice(None)] * 3; b = [slice(None)] * 3
        a[k], b[k] = slice(0, -1), slice(1, None)
        a, b = tuple(a), tuple(b)
        cr = np.argwhere(neg[a] != neg[b])
        i0 = cr; i1 = cr.copy(); i1[:, k] += 1
        f0, f1 = f[tuple(i0.T)], f[tuple(i1.T)]
        p = g3[tuple(i0.T)] + (f0 / (f0 - f1))[:, None] * (g3[tuple(i1.T)] - g3[tuple(i0.T)])
        u, v = (k + 1) % 3, (k + 2) % 3
        cells = []
        for du, dv in ((0, 0), (-1, 0), (-1, -1), (0, -1)):
            c = i0.copy(); c[:, u] += du; c[:, v] += dv
            np.add.at(acc, tuple(c.T), p); np.add.at(num, tuple(c.T), 1)
            cells.append(c)
        q = np.stack([c[:, 0] * ny * nz + c[:, 1] * nz + c[:, 2] for c in cells], 1)
        up = neg[tuple(i0.T)]
        q[~up] = q[~up][:, ::-1]
        faces.append(q)
    q = np.concatenate(faces)
    used, inv = np.unique(q, return_inverse=True)
    q = inv.reshape(-1, 4)
    V = (acc.reshape(-1, 3)[used] / num.reshape(-1)[used][:, None])
    V = project(F, V)
    d1 = np.linalg.norm(V[q[:, 0]] - V[q[:, 2]], axis=1); d2 = np.linalg.norm(V[q[:, 1]] - V[q[:, 3]], axis=1)
    s = d1 <= d2 + 1e-7
    T = np.concatenate([q[s][:, [0, 1, 2]], q[s][:, [0, 2, 3]], q[~s][:, [0, 1, 3]], q[~s][:, [1, 2, 3]]])
    for _ in range(8):
        V = relax(F, V, T)
    return V, T


def relax(F, V, T, fixed=None, k=0.5):
    E, _ = edges_of(T)
    s = np.zeros_like(V); n = np.zeros(len(V))
    for a, b in ((0, 1), (1, 0)):
        np.add.at(s, E[:, a], V[E[:, b]]); np.add.at(n, E[:, a], 1)
    N = unit(gradient(F, V))
    d = s / np.maximum(n, 1)[:, None] - V
    d -= np.einsum('ij,ij->i', d, N)[:, None] * N
    if fixed is not None:
        d[fixed] = 0
    return project(F, V + d * k, 2)


def refine(F, V, T, tol=0.0005, lmin=0.006, lmax=0.12, passes=7, shade=None):
    """Splits edges until the triangles follow the curves within tol, but none shorter than lmin. shade: how far
    (radians) the shading halfway along an edge may be from the true surface's; reflections show it long before
    the outline does."""
    for _ in range(passes):
        N = unit(gradient(F, V))
        E, te = edges_of(T)
        L = np.linalg.norm(V[E[:, 0]] - V[E[:, 1]], axis=1)
        ang = np.arccos(np.clip(np.einsum('ij,ij->i', N[E[:, 0]], N[E[:, 1]]), -1, 1))
        mid = 0.5 * (V[E[:, 0]] + V[E[:, 1]])
        off = np.abs(F(mid))
        mark = ((ang * L / 8 > tol) | (off > tol)) & (L > lmin * 2) | (L > lmax)
        if shade is not None:
            true = unit(gradient(F, mid)); mean = unit(N[E[:, 0]] + N[E[:, 1]])
            mark |= (np.arccos(np.clip(np.einsum('ij,ij->i', true, mean), -1, 1)) > shade) & (L > lmin * 2)
        if not mark.any():
            break
        for _k in range(30):           # the longest side of a split triangle is split too: no needles
            t = mark[te]
            lt = L[te]
            j = lt.argmax(1)
            need = t.any(1) & ~t[np.arange(len(T)), j]
            if not need.any():
                break
            mark[te[np.arange(len(T)), j][need]] = True
        new = np.full(len(E), -1); idx = np.where(mark)[0]
        new[idx] = len(V) + np.arange(len(idx))
        V = np.concatenate([V, project(F, mid[idx])])
        T, _p = subdivide(T, te, new)
        T = flip(F, V, T)
    return V, flip(F, V, T, 6)


def flip(F, V, T, passes=2):
    """Turns the shared side of two triangles where the other diagonal lies closer to the surface: the
    edges then run along the bends, not across them, and highlights keep a clean edge."""
    T = T.copy()
    for _ in range(passes):
        E, te = edges_of(T)
        own = np.full((len(E), 2), -1); opp = np.full((len(E), 2), -1)
        for k in range(3):
            e = te[:, k]; t = np.arange(len(T)); o = T[:, (k + 2) % 3]
            _, first = np.unique(e, return_index=True)
            one = np.zeros(len(e), bool); one[first] = True
            for m in (one, ~one):
                slot = np.where(own[e[m], 0] < 0, 0, 1)
                own[e[m], slot] = t[m]; opp[e[m], slot] = o[m]
        i = np.where(own[:, 1] >= 0)[0]
        a, b, c, d = E[i, 0], E[i, 1], opp[i, 0], opp[i, 1]
        now, then = np.abs(F(.5 * (V[a] + V[b]))), np.abs(F(.5 * (V[c] + V[d])))
        # Which way round the first triangle has the edge.
        t0 = T[own[i, 0]]
        fwd = ((t0 == a[:, None]) & (np.roll(t0, -1, 1) == b[:, None])).any(1)
        a, b = np.where(fwd, a, b), np.where(fwd, b, a)
        n = lambda p, q, r: np.cross(V[q] - V[p], V[r] - V[p])
        n1, n2, o1, o2 = n(a, d, c), n(d, b, c), n(a, b, c), n(b, a, d)
        l = lambda v: np.linalg.norm(v, axis=1) + 1e-15
        mean = unit(o1 / l(o1)[:, None] + o2 / l(o2)[:, None])
        good = (np.einsum('ij,ij->i', n1, mean) > .5 * l(n1)) & (np.einsum('ij,ij->i', n2, mean) > .5 * l(n2))
        far = np.maximum(l(V[c] - V[d]), 1e-9)
        good &= (np.minimum(l(n1), l(n2)) > .10 * far * far * .5)
        gain = np.where(good & (then < now * .7) & (now > 2e-5), now - then, 0)
        best = np.zeros(len(T))
        np.maximum.at(best, own[i, 0], gain); np.maximum.at(best, own[i, 1], gain)
        k = (gain > 0) & (gain >= best[own[i, 0]]) & (gain >= best[own[i, 1]])
        # Equal gains: a triangle turns once only.
        j = np.where(k)[0]
        seen = np.zeros(len(T), int); np.add.at(seen, own[i[j], 0], 1); np.add.at(seen, own[i[j], 1], 1)
        j = j[(seen[own[i[j], 0]] == 1) & (seen[own[i[j], 1]] == 1)]
        if len(j) == 0:
            break
        T[own[i[j], 0]] = np.stack([a[j], d[j], c[j]], 1)
        T[own[i[j], 1]] = np.stack([d[j], b[j], c[j]], 1)
    return T


class Shell:
    """A closed surface of which regions can be cut out along outlines. Each triangle has a label."""
    loose = 1          # how many times the usual tolerance the outlines of regions may be off, for simple models

    def __init__(s, F, lo, hi, cell=0.05, tol=0.0005, lmin=0.006, lmax=0.12, label='body', guides=(), shade=None, dense=()):
        """dense: see surface(). guides: [(field, where or None[, fine]), ...], creases of the surface: edges are laid along field = 0,
        the triangles round about first made as small as `fine` (one cell if not given)."""
        s.F, s.shade, s.taken = F, shade, set()
        s.V, s.T = surface(F, lo, hi, cell, dense)
        s.L = np.full(len(s.T), label, dtype=object)
        s.pin = np.zeros(len(s.V), bool)
        for field, where, *fine in guides:
            s.cut(field, None, where, fine=fine[0] if fine else cell)
        s.V, s.T = refine(F, s.V, s.T, tol, lmin, lmax, shade=shade)
        s.shade, s.taken = shade, set()
        s.L = np.full(len(s.T), label, dtype=object)
        s.pin = np.concatenate([s.pin, np.zeros(len(s.V) - len(s.pin), bool)])

    @classmethod
    def of(cls, F, V, T, label='body', shade=.018):
        """A shell from triangles made elsewhere, lying on F = 0."""
        s = cls.__new__(cls)
        s.shade, s.taken = shade, set()
        s.F, s.V, s.T = F, np.asarray(V, float), np.asarray(T, int)
        s.L = np.full(len(s.T), label, dtype=object); s.pin = np.zeros(len(s.V), bool)
        return s

    @classmethod
    def swept(cls, F, y, middle, reach, deep=.10, turn=.10, longest=(.05, .10), inward=.16, shade=.018, keep=(), fan=False):
        """The outside of something long and even, such as a bumper, with its triangles in rows along it: every
        row keeps to the same place of the section (the edge at the top, the foot of a lip), and the shading
        stays clean where triangles in no order would break it up.
        y: the height at which the outline seen from above is taken, going round from one side to the other about
        the point middle = (0, z). reach: angle (degrees) to either side of straight ahead at which it ends.
        deep: how far inside the outline the section is looked at from; turn: how far (radians) a surface may turn
        between two rows; longest: the largest distance between rows and between columns; inward: how far top and
        bottom go on inside; fan: they do so towards the middle point, which never folds, and not square to the outline; keep: heights of folds that run
        round the whole length: a row stays on each of them, or the rows would wander across the fold in the corners."""
        ahead_ = -1.0 if F(np.array([[0., y, middle[1] - 3]]))[0] > 0 and middle[1] < 0 else 1.0

        def hit(O, D, far):
            lo, hi = np.zeros(len(O)), np.full(len(O), far)
            t = np.linspace(0, far, 60)
            f = np.stack([F(O + D * k) for k in t])
            first = (f > 0).argmax(0)
            lo, hi = t[np.maximum(first - 1, 0)], t[first]
            for _ in range(30):
                m = (lo + hi) / 2; out = F(O + D * m[:, None]) > 0
                hi = np.where(out, m, hi); lo = np.where(out, lo, m)
            return O + D * ((lo + hi) / 2)[:, None]

        def even(P, N, most, n=None):
            """Places along lines of points (last axis but one) so that each stretch is short enough and turns little enough."""
            d = np.linalg.norm(np.diff(P, axis=-2), axis=-1)
            a = np.arccos(np.clip(np.einsum('...k,...k->...', N[..., 1:, :], N[..., :-1, :]), -1, 1))
            w = np.concatenate([np.zeros(d.shape[:-1] + (1,)), np.cumsum(d / most + a / turn, -1)], -1)
            return w, int(np.ceil(w[..., -1].max())) + 1 if n is None else n
        th = np.radians(np.linspace(-reach, reach, 721))
        O = np.broadcast_to([middle[0], y, middle[1]], (len(th), 3))
        P = hit(O, np.stack([np.sin(th), 0 * th, ahead_ * np.cos(th)], 1), 1.6)
        flat_ = lambda N: unit(N * [1, 0, 1])
        N = flat_(gradient(F, P))
        w, n = even(P, N, longest[1])
        n += 1 - n % 2                                                    # one column in the middle
        at = np.interp(np.linspace(0, w[-1], n), w, th)
        at = (at - at[::-1]) / 2
        P = hit(O[:n], np.stack([np.sin(at), 0 * at, ahead_ * np.cos(at)], 1), 1.6)
        N = flat_(gradient(F, P)); m = len(P)
        # With fan every column stays in one upright plane through the middle point, so that no two can cross.
        into = unit((P - np.array([middle[0], 0, middle[1]])) * [1, 0, 1]) if fan else N
        C = P - into * deep
        ph = np.linspace(np.pi / 2, -np.pi / 2, 500)
        D = into[:, None] * np.cos(ph)[None, :, None] + np.array([0, 1., 0]) * np.sin(ph)[None, :, None]
        Q = hit(np.repeat(C, 500, 0), D.reshape(-1, 3), .9)
        G = unit(gradient(F, Q)).reshape(m, 500, 3); Q = Q.reshape(m, 500, 3)
        w, _k = even(Q, G, longest[0])
        stops = np.empty((m, len(keep) + 2))
        for i in range(m):
            down = np.maximum.accumulate(-Q[i, :, 1])
            stops[i] = [0, *[np.interp(-h, down, w[i]) for h in sorted(keep, reverse=True)], w[i, -1]]
        count = np.maximum(np.ceil(np.diff(stops, axis=1).max(0)).astype(int), 1)
        k = count.sum() + 1
        rows = np.empty((m, k, 3))
        for i in range(m):
            u = np.concatenate([np.linspace(a, b, c + 1)[1:] for a, b, c in zip(stops[i], stops[i, 1:], count)])
            u = np.concatenate([[0.], u])
            for c in range(3):
                rows[i, :, c] = np.interp(u, w[i], Q[i, :, c])
        rows = project(F, rows.reshape(-1, 3), 3).reshape(m, k, 3)
        rows = np.concatenate([(rows[:, 0] - into * inward)[:, None], rows, (rows[:, -1] - into * inward)[:, None]], 1); k += 2
        V = rows.reshape(-1, 3)
        T = []
        for i in range(m - 1):
            for j in range(k - 1):
                a, b, c, d = i * k + j, (i + 1) * k + j, (i + 1) * k + j + 1, i * k + j + 1
                T += [[a, b, c], [a, c, d]] if i < m // 2 else [[a, b, d], [b, c, d]]
        T = np.array(T)
        fn = np.cross(V[T[:, 1]] - V[T[:, 0]], V[T[:, 2]] - V[T[:, 0]])
        if np.einsum('ij,ij->i', fn, gradient(F, V[T].mean(1))).sum() < 0:
            T = T[:, ::-1]
        return cls.of(F, V, T, shade=shade)

    def drop(s, inside, deep=0.005):
        """Throws away what lies inside another solid by more than `deep`."""
        s.cut(lambda P: inside(P) + deep, None, drop=True, fine=0.05)

    def name(s, label, where, only=None):
        """Renames whole triangles by a test on their centres: where(P, N)."""
        c = s.centres()
        k = where(c, unit(gradient(s.F, c)))
        if only is not None:
            k &= np.isin(s.L.astype(str), only if isinstance(only, (list, tuple)) else [only])
        s.L[k] = label

    def tidy(s, label=None, line=.00035, tol=.0005, longest=.12, shade=.02):
        """Takes out points along the outline of a region (or, without a label, along open edges) that a straight line
        can do without. A cut leaves a point wherever it crossed an edge, and every wall and strip built on the
        outline would repeat them all. Regions already taken out as pieces keep theirs, or there would be cracks."""
        if s.shade is None:
            line, tol, shade = line * 3 * s.loose, tol * 3 * s.loose, None
        elif s.loose != 1:
            line, tol, shade = line * s.loose, tol * s.loose, shade * s.loose ** .4
        touch = np.zeros(len(s.V), bool)
        if label is None:
            E, te = edges_of(s.T)
            touch[E[np.bincount(te.ravel(), minlength=len(E)) == 1].ravel()] = True
        else:
            touch[s.T[np.isin(s.L.astype(str), label if isinstance(label, (list, tuple)) else [label])].ravel()] = True
        k = touch[s.T].any(1)
        if k.sum() < 20:
            return
        used, inv = np.unique(s.T[k], return_inverse=True)
        keep = np.zeros(len(s.V), bool)
        keep[s.T[~k].ravel()] = True
        if s.taken:
            keep[s.T[np.isin(s.L.astype(str), list(s.taken))].ravel()] = True
        names, l = np.unique(s.L[k].astype(str), return_inverse=True)
        T, l = collapse(s.V[used], unit(gradient(s.F, s.V[used])), inv.reshape(-1, 3), tol, longest, 40, shade, l, line, keep[used])
        s.T = np.concatenate([s.T[~k], used[T]])
        L = np.empty(len(T), dtype=object); L[:] = names[l]
        s.L = np.concatenate([s.L[~k], L])

    def raised(s, label, mat, h, foot=None, uv=None, wall=None):
        """A region standing proud of the surface by h (or sunk, h below zero) with walls joining it to the surface."""
        p = s.part(label, mat, -h, uv)
        w = s.rim(label, lambda P, N: N * h, wall or mat)
        return [p, w]

    def trace(s, line, view, where=None, only=None, fine=0.03, mirrored=True):
        """Lays edges exactly along a line seen from one side (see along() in shape.py)."""
        line = np.asarray(line, float)
        near = along(line, view, 0, mirrored)

        def flat(P):
            Q = P[:, list(view)].copy()
            if mirrored and view[0] == 0:
                Q[:, 0] = np.abs(Q[:, 0])
            return Q
        for step in range(5):
            N = s.normals()
            ok = np.ones(len(s.V), bool) if where is None else where(s.V, N)
            E, te = edges_of(s.T)
            hot = np.zeros(len(E), bool); hot[te[s._faces(ok, only)]] = True
            i = np.where(hot)[0]
            A, B = s.V[E[i, 0]], s.V[E[i, 1]]
            L = np.linalg.norm(A - B, axis=1)
            d = np.minimum(near(A), near(B))
            i, A, B, L = i[d < L * 1.1], A[d < L * 1.1], B[d < L * 1.1], L[d < L * 1.1]
            a, b = flat(A), flat(B)
            t = np.full(len(i), np.nan)
            for p, q in zip(line[:-1], line[1:]):
                r, w = b - a, q - p
                den = r[:, 0] * w[1] - r[:, 1] * w[0]
                den = np.where(np.abs(den) < 1e-12, np.nan, den)
                h = p - a
                u = (h[:, 0] * w[1] - h[:, 1] * w[0]) / den
                v = (h[:, 0] * r[:, 1] - h[:, 1] * r[:, 0]) / den
                k = (u >= 0) & (u <= 1) & (v >= 0) & (v <= 1) & np.isnan(t)
                t[k] = u[k]
            if step < 4:
                mark = np.zeros(len(E), bool)
                mark[i[(L > fine)]] = True
                if mark.any():
                    La = np.linalg.norm(s.V[E[:, 0]] - s.V[E[:, 1]], axis=1); r = np.arange(len(s.T))
                    for _k in range(20):
                        j = La[te].argmax(1)
                        need = mark[te].any(1) & ~mark[te[r, j]]
                        if not need.any():
                            break
                        mark[te[r, j][need]] = True
                    s._split(E, te, mark, None)
                    continue
            break
        on = np.zeros(len(s.V), bool)
        for end, tt in ((0, t), (1, 1 - t)):
            c = np.where((tt < 0.2) & ~s.pin[E[i, end]] & ~on[E[i, 1 - end]])[0]
            if len(c):
                v = E[i[c], end]
                s.V[v] = A[c] + t[c, None] * (B[c] - A[c]); on[v] = True
        good = ~np.isnan(t) & ~on[E[i, 0]] & ~on[E[i, 1]]
        mark = np.zeros(len(E), bool); mark[i[good]] = True
        P = A[good] + t[good, None] * (B[good] - A[good])
        s.pin |= on
        s._split(E, te, mark, P)

    def gap(s, line, view, where, width=0.0048, depth=0.011, only='body', paint='gap', fine=0.03, mirrored=True):
        """A shut line: a groove along a line seen from one side. Returns its pieces. Its walls are black: painted, one
        side of it would light up as a bright line."""
        tag = 'gap%d' % len(s.V)
        s.strip(line, view, width, tag, where, only, fine, mirrored)
        wall = s.rim(tag, None, paint, depth)
        out = [s.part(tag, 'gap', depth), wall]
        s.L[s.L == tag] = 'gone'; s.taken.add('gone')
        return out

    def normals(s):
        return unit(gradient(s.F, s.V))

    def centres(s):
        return s.V[s.T].mean(1)

    def cut(s, field, label=None, where=None, only=None, fine=0.02, near=0.0, drop=False, count=None):
        """Splits along field = 0 and names what lies inside (field < 0). where(P, N) -> which part of the
        surface is meant at all; only: labels it may touch; fine: edges near the line are first split to this.
        Stops the build if nothing lies inside, or not as many separate patches as `count`: a shape narrower than
        the grid slips through it unseen, and the part is then simply missing."""
        N = s.normals()
        ok = np.ones(len(s.V), bool) if where is None else where(s.V, N)
        for _ in range(4):
            f = field(s.V)
            E, te = edges_of(s.T)
            fm = s._faces(ok, only)
            hot = np.zeros(len(E), bool); hot[te[fm]] = True
            L = np.linalg.norm(s.V[E[:, 0]] - s.V[E[:, 1]], axis=1)
            m = np.minimum(np.abs(f[E[:, 0]]), np.abs(f[E[:, 1]]))
            mark = hot & (L > fine) & ((m < L * 0.75) | (f[E[:, 0]] * f[E[:, 1]] < 0))
            if not mark.any():
                break
            for _k in range(20):
                lt = L[te]; j = lt.argmax(1); r = np.arange(len(s.T))
                need = mark[te].any(1) & ~mark[te[r, j]]
                if not need.any():
                    break
                mark[te[r, j][need]] = True
            s._split(E, te, mark, None)
            N = s.normals()
            ok = np.ones(len(s.V), bool) if where is None else where(s.V, N)
        f = field(s.V)
        fm = s._faces(ok, only)
        E, te = edges_of(s.T)
        hot = np.zeros(len(E), bool); hot[te[fm]] = True
        # Points that nearly lie on the line are moved onto it, so no slivers are left.
        a, b = E[:, 0], E[:, 1]
        for end, far in ((a, b), (b, a)):
            cr = hot & (f[a] * f[b] < 0)
            t = np.where(cr, f[end] / np.where(cr, f[end] - f[far], 1), 0.5)
            c = np.where(cr & (t < 0.22) & ~s.pin[end])[0]
            c = c[np.argsort(-t[c])]
            _, first = np.unique(end[c][::-1], return_index=True)
            c = c[::-1][first]
            if len(c):
                s.V[end[c]] = s._root(field, s.V[end[c]], s.V[far[c]])
                f[end[c]] = 0.0
        f[np.abs(f) < 2e-5] = 0.0
        cr = hot & (f[a] * f[b] < 0)
        i = np.where(cr)[0]
        P = s._root(field, s.V[a[i]], s.V[b[i]]) if len(i) else np.zeros((0, 3))
        n0 = len(s.V)
        s._split(E, te, cr, P)
        f = np.concatenate([f, np.zeros(len(s.V) - n0)])
        ok = np.ones(len(s.V), bool) if where is None else where(s.V, s.normals())
        s.pin |= (f == 0.0)
        fm = s._faces(ok, only)
        mid = field(s.centres())
        lo = np.where(np.abs(f[s.T]).max(1) > 1e-6, f[s.T].sum(1), mid)
        inside = fm & (lo < 0)
        found = patches(s.T[inside]) if count else int(inside.any())
        if found != (count or 1):
            where_ = np.round(s.centres()[inside][::max(1, inside.sum() // 12)], 3).tolist()
            raise ValueError('cut %s: %d patches instead of %s (fine=%g), some of it at %s' % (label, found, count or 'at least 1', fine, where_))
        if drop:
            s.T, s.L = s.T[~inside], s.L[~inside]
            s.tidy()
        elif label is not None:
            s.L[inside] = label
            s.tidy(label)

    def strip(s, line, view, width, label, where=None, only=None, fine=0.03, mirrored=True, limit=None):
        """Names a band of a given width along a line. limit: another field it must stay inside of."""
        s.trace(line, view, where, only, fine, mirrored)
        f = along(line, view, width, mirrored)
        s.cut(f if limit is None else (lambda P: np.maximum(f(P), limit(P))), label, where, only, fine)

    def _faces(s, ok, only):
        fm = ok[s.T].all(1)
        if only is not None:
            fm &= np.isin(s.L.astype(str), only if isinstance(only, (list, tuple)) else [only])
        return fm

    def _split(s, E, te, mark, P):
        i = np.where(mark)[0]
        if len(i) == 0:
            return
        if P is None:
            P = project(s.F, 0.5 * (s.V[E[i, 0]] + s.V[E[i, 1]]))
            pin = np.zeros(len(i), bool)
        else:
            pin = np.ones(len(i), bool)
        new = np.full(len(E), -1); new[i] = len(s.V) + np.arange(len(i))
        s.V = np.concatenate([s.V, P]); s.pin = np.concatenate([s.pin, pin])
        s.T, par = subdivide(s.T, te, new)
        s.L = s.L[par]

    def _root(s, field, A, B):
        lo, hi = A.copy(), B.copy()
        fa = field(lo)
        for _ in range(14):
            m = 0.5 * (lo + hi)
            k = field(m) * fa > 0
            lo[k] = m[k]; hi[~k] = m[~k]
        P = project(s.F, 0.5 * (lo + hi), 2)
        return P

    def part(s, label, mat=None, push=0.0, uv=None):
        """The triangles with a label (or several) as a piece. push: moved in along the surface's normal, or by a vector."""
        labels = label if isinstance(label, (list, tuple)) else [label]
        k = np.isin(s.L.astype(str), labels)
        s.taken |= set(labels)
        return s._piece(k, mat or labels[0], push, uv)

    def _piece(s, k, mat, push=0.0, uv=None):
        T = s.T[k]
        used, inv = np.unique(T, return_inverse=True)
        V = s.V[used]
        N = unit(gradient(s.F, V)) if len(V) else V
        p = Piece(V + np.asarray(push, float) if np.ndim(push) else V - N * push, N, inv.reshape(-1, 3), mat)
        if uv is not None:
            p.UV = V[:, list(uv)]
        return p

    def rim(s, label, vec, mat, depth=None, flip=False, share=0.0):
        """Walls standing along the edge of the region with this label, going in by vec (or by depth along the normal)."""
        labels = label if isinstance(label, (list, tuple)) else [label]
        k = np.isin(s.L.astype(str), labels)
        return walls(s.V, s.T, k, (lambda P, N: -N * depth) if vec is None else (vec if callable(vec) else lambda P, N: np.broadcast_to(np.asarray(vec, float), P.shape)),
                     mat, s.F, flip)


def patches(T):
    """How many separate patches these triangles make up."""
    if not len(T):
        return 0
    _, T = np.unique(T, return_inverse=True)
    T = T.reshape(-1, 3); at = np.arange(T.max() + 1)
    while True:
        low = at[T].min(1); new = at.copy()
        np.minimum.at(new, T.ravel(), np.repeat(low, 3))
        if (new == at).all():
            return len(np.unique(at))
        at = new


def border(T, k):
    """Directed edges around the triangles k, those shared with others or open."""
    e = np.concatenate([T[k][:, [0, 1]], T[k][:, [1, 2]], T[k][:, [2, 0]]])
    n = T.max() + 1
    key = e[:, 0] * n + e[:, 1]
    back = e[:, 1] * n + e[:, 0]
    return e[~np.isin(key, back)]


def walls(V, T, k, vec, mat, F=None, flip=False):
    e = border(T, k)
    if len(e) == 0:
        return Piece(np.zeros((0, 3)), np.zeros((0, 3)), np.zeros((0, 3), int), mat)
    used, inv = np.unique(e, return_inverse=True)
    e = inv.reshape(-1, 2)
    P = V[used]
    N = unit(gradient(F, P)) if F is not None else np.zeros_like(P)
    Q = P + vec(P, N)
    n = len(P)
    W = np.concatenate([P, Q])
    # Seen from inside the opening: the surface's triangles run anticlockwise round it.
    t = np.concatenate([np.stack([e[:, 0], e[:, 1], n + e[:, 1]], 1), np.stack([e[:, 0], n + e[:, 1], n + e[:, 0]], 1)])
    if flip:
        t = t[:, ::-1]
    return shaded(W, t, mat, 50)


def shaded(V, T, mat, angle=40.0, C=None):
    """A piece with smooth normals, except across edges sharper than the angle."""
    V = np.asarray(V, float); T = np.asarray(T, int)
    fn = np.cross(V[T[:, 1]] - V[T[:, 0]], V[T[:, 2]] - V[T[:, 0]])
    ar = np.linalg.norm(fn, axis=1)
    keep = ar > 1e-12
    T, fn, ar = T[keep], fn[keep], ar[keep]
    un = fn / ar[:, None]
    c = T.reshape(-1); face = np.repeat(np.arange(len(T)), 3)
    o = np.argsort(c, kind='stable'); cs = c[o]; fs = face[o]
    start = np.searchsorted(cs, cs, 'left'); end = np.searchsorted(cs, cs, 'right')
    cnt = end - start
    i = np.repeat(np.arange(len(cs)), cnt)
    j = np.arange(cnt.sum()) - np.repeat(np.cumsum(cnt) - cnt, cnt) + np.repeat(start, cnt)
    good = np.einsum('ij,ij->i', un[fs[i]], un[fs[j]]) > np.cos(np.radians(angle))
    N = np.zeros((len(cs), 3))
    np.add.at(N, i[good], fn[fs[j[good]]])
    N = unit(N)
    out = np.empty_like(N); out[o] = N
    P = V[c]
    key = np.round(np.concatenate([P * 1e5, out * 200], 1)).astype(np.int64)
    _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
    return Piece(P[first], out[first], inv.reshape(-1, 3), mat, None if C is None else np.asarray(C)[c][first])


def lathe(profile, seg, mat, angle=35.0, arc=None, closed=False):
    """Turns a profile [(radius, x), ...] about the x axis. Outside is to the left when walking along it with x to the right."""
    p = np.array(profile, float)
    a = np.linspace(0, 2 * np.pi, seg, endpoint=False) if arc is None else np.linspace(arc[0], arc[1], seg)
    V = np.stack([np.repeat(p[:, 1][None], seg, 0), np.cos(a)[:, None] * p[:, 0], np.sin(a)[:, None] * p[:, 0]], -1).reshape(-1, 3)
    m = len(p)
    T = []
    for i in range(seg if arc is None else seg - 1):
        j = (i + 1) % seg
        for k in range(m if closed else m - 1):
            l = (k + 1) % m
            T += [[i * m + k, j * m + k, j * m + l], [i * m + k, j * m + l, i * m + l]]
    return shaded(V, np.array(T), mat, angle)


def bar(section, path, mat, up=(0, 1, 0), angle=40.0, caps=True, scale=None):
    """A section [(a, b), ...] swept along a path of points. a goes sideways, b along up."""
    s = np.array(section, float); P = np.array(path, float); up = np.asarray(up, float)
    d = unit(np.gradient(P, axis=0))
    side = unit(np.cross(d, up)); u = np.cross(side, d)
    m, n = len(s), len(P)
    k = np.ones(n) if scale is None else np.asarray(scale, float)
    V = (P[:, None] + (s[:, 0][None, :, None] * side[:, None] + s[:, 1][None, :, None] * u[:, None]) * k[:, None, None]).reshape(-1, 3)
    T = []
    area = 0.5 * np.sum(s[:, 0] * np.roll(s[:, 1], -1) - np.roll(s[:, 0], -1) * s[:, 1])
    for i in range(n - 1):
        for j in range(m):
            l = (j + 1) % m
            T += [[i * m + j, i * m + l, (i + 1) * m + l], [i * m + j, (i + 1) * m + l, (i + 1) * m + j]]
    if caps:
        for j in range(1, m - 1):
            T += [[0, j + 1, j], [(n - 1) * m, (n - 1) * m + j, (n - 1) * m + j + 1]]
    T = np.array(T)
    if area > 0:
        T = T[:, ::-1]
    return shaded(V, T, mat, angle)


def loft(path, front, rear, thick, mat, round_=.45, n=5):
    """A blade: its section lies along the car (from front to rear, z), is `thick` through and is carried along a path
    of (x, y) seen from behind. front, rear and thick are numbers or one number for each point of the path."""
    P = np.asarray(path, float); m = len(P)
    f, r, t = (np.broadcast_to(np.asarray(v, float), (m,)) for v in (front, rear, thick))
    d = unit(np.gradient(P, axis=0)); u = np.stack([-d[:, 1], d[:, 0]], 1)
    # Section: a flat oval, blunt in front and slimmer behind. (place along it 0..1, half thickness 0..1)
    a = np.linspace(np.pi, 0, 2 * n + 1)
    s = .5 + .5 * np.cos(a); h = np.minimum(np.sin(a) ** round_, 1) * (1 - .35 * s)
    sec = np.concatenate([np.stack([s, h], 1), np.stack([s, -h], 1)[-2:0:-1]])
    V = np.empty((m, len(sec), 3))
    V[..., 2] = f[:, None] + (r - f)[:, None] * sec[:, 0]
    V[..., :2] = P[:, None] + u[:, None] * (t[:, None] / 2 * sec[:, 1])[..., None]
    k = len(sec); T = []
    for i in range(m - 1):
        for j in range(k):
            l = (j + 1) % k
            T += [[i * k + j, i * k + l, (i + 1) * k + l], [i * k + j, (i + 1) * k + l, (i + 1) * k + j]]
    T = np.array(T); V = V.reshape(-1, 3)
    fn = np.cross(V[T[:, 1]] - V[T[:, 0]], V[T[:, 2]] - V[T[:, 0]])
    mid = np.repeat(np.concatenate([P, ((f + r) / 2)[:, None]], 1), k, 0)
    if np.einsum('ij,ij->i', fn, (V - mid)[T[:, 0]]).sum() < 0:
        T = T[:, ::-1]
    return shaded(V, T, mat, 62)


def ring(n, r, rb=None):
    a = np.linspace(0, 2 * np.pi, n, endpoint=False)
    return np.stack([np.cos(a) * r, np.sin(a) * (r if rb is None else rb)], 1)


def box(centre, size, mat, r=0.0, R=None, seg=1):
    """A block, its edges rounded by r."""
    h = np.asarray(size, float) / 2
    r = min(r, h.min() * 0.999)
    V, N, T = [], [], []
    def ticks(q):
        if r <= 0:
            return np.array([-q, q])
        e = [-q + r * k / seg for k in range(seg + 1)]
        return np.array(e + [-x for x in e[::-1]])
    for ax in range(3):
        u, v = (ax + 1) % 3, (ax + 2) % 3
        tu, tv = ticks(h[u]), ticks(h[v])
        for sg in (-1, 1):
            g = np.zeros((len(tu), len(tv), 3))
            g[..., u] = tu[:, None]; g[..., v] = tv[None]; g[..., ax] = sg * h[ax]
            g = g.reshape(-1, 3)
            if r > 0:
                c = np.clip(g, -(h - r), h - r)
                n = unit(g - c); p = c + n * r
            else:
                n = np.zeros_like(g); n[:, ax] = sg; p = g
            b = sum(len(x) for x in V)
            V.append(p); N.append(n)
            w = len(tv)
            for i in range(len(tu) - 1):
                for j in range(w - 1):
                    q = [b + i * w + j, b + (i + 1) * w + j, b + (i + 1) * w + j + 1, b + i * w + j + 1]
                    if sg < 0:
                        q = q[::-1]
                    T += [[q[0], q[1], q[2]], [q[0], q[2], q[3]]]
    p = Piece(np.concatenate(V), np.concatenate(N), np.array(T), mat)
    if R is not None:
        p = p.turned(R)
    return p.moved(centre)


def slab(centre, size, mat, most):
    """A long block with points along its length, no further apart than `most`: a plain one has them at its ends only, and
    between them a dent would not bend it."""
    c, h = np.asarray(centre, float), np.asarray(size, float) / 2
    k = int(np.argmax(h)); n = max(int(np.ceil(2 * h[k] / most)), 1) + 1
    path = np.tile(c, (n, 1)); path[:, k] += np.linspace(-h[k], h[k], n)
    a, b = (h[0], h[1]) if k == 2 else (h[2], h[1])
    return bar([(-a, -b), (a, -b), (a, b), (-a, b)], path, mat, up=(0, 1, 0), angle=30)


def split(p, most, beyond=0.):
    """The same piece with more points along its long edges, none longer than `most`: a dent bends only where there are points.
    beyond: only edges that lie further out to the side than this."""
    p = p.copy()
    for _ in range(24):
        E = np.sort(np.stack([p.T, np.roll(p.T, -1, 1)], 2).reshape(-1, 2), 1)
        E, of = np.unique(E, axis=0, return_inverse=True)
        of = of.reshape(-1, 3)
        long = np.linalg.norm(p.V[E[:, 0]] - p.V[E[:, 1]], axis=1) * (np.abs(p.V[E, 0]).min(1) >= beyond)
        cut = long > most
        if not cut.any():
            break
        new = np.full(len(E), -1)
        new[cut] = len(p.V) + np.arange(cut.sum())
        a, b = E[cut].T
        p.V = np.concatenate([p.V, (p.V[a] + p.V[b]) / 2])
        p.N = np.concatenate([p.N, unit(p.N[a] + p.N[b])])
        for k in ('C', 'UV'):
            q = getattr(p, k)
            if q is not None:
                setattr(p, k, np.concatenate([q, (q[a] + q[b]) / 2]))
        T = []
        for t, e in zip(p.T, new[of]):
            t = [int(i) for i in t]
            n = int((e >= 0).sum())
            if n == 0:
                T.append(t)
            elif n == 1:
                k = int(np.argmax(e >= 0)); x, y, z = t[k], t[(k + 1) % 3], t[(k + 2) % 3]; m = int(e[k])
                T += [[x, m, z], [m, y, z]]
            elif n == 2:
                k = int(np.argmin(e >= 0)); x, y, z = t[k], t[(k + 1) % 3], t[(k + 2) % 3]; m, o = int(e[(k + 1) % 3]), int(e[(k + 2) % 3])
                T += [[x, y, m], [x, m, o], [o, m, z]]
            else:
                m, o, q = (int(i) for i in e)
                T += [[t[0], m, q], [m, t[1], o], [q, o, t[2]], [m, o, q]]
        p.T = np.array(T)
    return p


def flat(poly, place, mat, normal):
    """A flat shape (convex or nearly) from an outline. place(Q) puts its 2D points in space."""
    q = np.asarray(poly, float)
    c = q.mean(0)
    V = place(np.concatenate([q, [c]]))
    n = len(q)
    T = np.array([[i, (i + 1) % n, n] for i in range(n)])
    f = np.cross(V[T[:, 1]] - V[T[:, 0]], V[T[:, 2]] - V[T[:, 0]]).sum(0)
    if f @ np.asarray(normal, float) < 0:
        T = T[:, ::-1]
    N = np.broadcast_to(unit(np.asarray(normal, float)[None]), V.shape)
    return Piece(V, N, T, mat, UV=np.concatenate([q, [c]]))


def solid(F, lo, hi, cell, mat, tol=0.0008, lmin=0.01, lmax=0.3):
    V, T = surface(F, lo, hi, cell)
    V, T = refine(F, V, T, tol, lmin, lmax)
    return Piece(V, unit(gradient(F, V)), T, mat)


def thin(p, tol=.0007, longest=.17, rounds=60, shade=None):
    """Takes out points a flat or gently curved surface can do without. Edges of the piece stay as they are,
    and so do the exact normals of the points that remain."""
    if len(p.T) < 60:
        return p
    T, _ = collapse(p.V, p.N, p.T.copy(), tol, longest, rounds, shade)
    used, inv = np.unique(T, return_inverse=True)
    return Piece(p.V[used], p.N[used], inv.reshape(-1, 3), p.mat, None if p.C is None else p.C[used], None if p.UV is None else p.UV[used])


def collapse(V, N, T, tol, longest, rounds, shade, L=None, line=None, keep=None):
    """The work of thin() and Shell.tidy(). With labels L (numbers) for the triangles, points on the lines between two labels, and on
    open edges, may go too if the line stays within `line` metres of where it was; keep: points that stay."""
    n = len(V)
    rng = np.random.default_rng(1)
    for _ in range(rounds):
        E, te = edges_of(T)
        cnt = np.bincount(te.ravel(), minlength=len(E))
        fixed = np.zeros(n, bool)
        D = np.concatenate([E, E[:, ::-1]])                                     # from -> to
        want = np.full(len(D), 2)
        if line is None:
            fixed[E[cnt != 2].ravel()] = True
        else:
            fixed |= keep
            k0 = np.full(len(E), 1 << 30); k1 = np.full(len(E), -1); l3 = np.repeat(L, 3)
            np.minimum.at(k0, te.ravel(), l3); np.maximum.at(k1, te.ravel(), l3)
            rim_ = (cnt == 1) | (k0 != k1)
            deg = np.bincount(E[rim_].ravel(), minlength=n)
            fixed |= (deg != 0) & (deg != 2)
            fixed[E[cnt > 2].ravel()] = True
            # Its two neighbours along the line.
            tot = np.zeros(n, int); np.add.at(tot, E[rim_][:, 0], E[rim_][:, 1]); np.add.at(tot, E[rim_][:, 1], E[rim_][:, 0])
            along_ = np.concatenate([rim_, rim_]); want = np.concatenate([cnt, cnt])
            v, u = D[:, 0], D[:, 1]; w = np.where(along_ & (deg[v] == 2), tot[v] - u, u); w = np.clip(w, 0, n - 1)
            d = V[w] - V[u]; q = V[v] - V[u]
            t = np.clip(np.einsum('ij,ij->i', q, d) / np.maximum(np.einsum('ij,ij->i', d, d), 1e-12), 0, 1)
            near = np.linalg.norm(q - t[:, None] * d, axis=1)
            may = (deg[v] == 0) | (along_ & (near < line) & (w != u))
            D, want = D[may], want[may]
        k = ~fixed[D[:, 0]]; D, want = D[k], want[k]
        long_ = np.linalg.norm(V[D[:, 0]] - V[D[:, 1]], axis=1)
        ang = np.einsum('ij,ij->i', N[D[:, 0]], N[D[:, 1]])
        k = (ang > .97) & (long_ < longest); D, want = D[k], want[k]
        if len(D) == 0:
            break
        # Triangles round each point.
        c = T.ravel(); f = np.repeat(np.arange(len(T)), 3); o = np.argsort(c, kind='stable'); c, f = c[o], f[o]
        s0, s1 = np.searchsorted(c, D[:, 0], 'left'), np.searchsorted(c, D[:, 0], 'right')
        k = s1 - s0
        pair = np.repeat(np.arange(len(D)), k)
        tri = T[f[np.arange(k.sum()) - np.repeat(np.cumsum(k) - k, k) + np.repeat(s0, k)]]
        v, u = D[pair, 0], D[pair, 1]
        has = (tri == u[:, None]).any(1)
        both_ = np.bincount(pair[has], minlength=len(D))
        # Points next to both ends: more than two and the collapse would fold the surface.
        nx = tri[np.arange(len(tri)), (tri == v[:, None]).argmax(1) - 2]
        key = np.unique(np.concatenate([E[:, 0] * n + E[:, 1], E[:, 1] * n + E[:, 0]]))
        q = nx * n + u
        hit = key[np.minimum(np.searchsorted(key, q), len(key) - 1)] == q
        common = np.bincount(pair[hit], minlength=len(D))
        ok = (both_ == want) & (common == want)
        pr, tr, v, u = pair[~has], tri[~has], v[~has], u[~has]
        new = np.where(tr == v[:, None], u[:, None], tr)
        A, B_, C = V[new[:, 0]], V[new[:, 1]], V[new[:, 2]]
        fn = np.cross(B_ - A, C - A); ar = np.linalg.norm(fn, axis=1) + 1e-15
        fo = np.cross(V[tr[:, 1]] - V[tr[:, 0]], V[tr[:, 2]] - V[tr[:, 0]]); ao = np.linalg.norm(fo, axis=1) + 1e-15
        err = np.zeros(len(tr)); ll = np.zeros(len(tr)); lo = np.zeros(len(tr))
        for i in range(3):
            a, b = new[:, i], new[:, (i + 1) % 3]
            l = np.linalg.norm(V[a] - V[b], axis=1)
            err = np.maximum(err, np.arccos(np.clip(np.einsum('ij,ij->i', N[a], N[b]), -1, 1)) * l / 8)
            ll = np.maximum(ll, l)
            lo = np.maximum(lo, np.linalg.norm(V[tr[:, i]] - V[tr[:, (i + 1) % 3]], axis=1))
        flat_ = np.einsum('ij,ij->i', fn, fo) / ar / ao
        good = (flat_ > .985) & (ll < longest) & ((ar / np.maximum(ll, 1e-9) ** 2 > .16) | (ar / np.maximum(ll, 1e-9) ** 2 > ao / np.maximum(lo, 1e-9) ** 2)) & (err < tol)
        if shade is not None:
            # The shading where the point was, from the triangle that covers it now.
            c_, q_ = V[v], fn / ar[:, None]
            w = np.stack([np.einsum('ij,ij->i', np.cross(C - B_, c_ - B_), q_), np.einsum('ij,ij->i', np.cross(A - C, c_ - C), q_), np.einsum('ij,ij->i', np.cross(B_ - A, c_ - A), q_)], 1) / ar[:, None]
            mix = np.einsum('ij,ijk->ik', w, N[new]); mix /= np.linalg.norm(mix, axis=1, keepdims=True) + 1e-12
            good &= ~((w.min(1) > -.02) & (np.einsum('ij,ij->i', mix, N[v]) < np.cos(shade)))
        bad = np.bincount(pr[~good], minlength=len(D))
        ok &= bad == 0
        cost = np.zeros(len(D)); np.maximum.at(cost, pr, err)
        cost = cost + rng.random(len(D)) * tol * .3 + .001 * tol
        cost[~ok] = np.inf
        best = np.full(n, np.inf); np.minimum.at(best, D[:, 0], cost)
        around = np.full(n, np.inf)
        np.minimum.at(around, E[:, 0], best[E[:, 1]]); np.minimum.at(around, E[:, 1], best[E[:, 0]])
        # Neighbours two steps away wait their turn as well.
        two = np.full(n, np.inf); np.minimum.at(two, E[:, 0], around[E[:, 1]]); np.minimum.at(two, E[:, 1], around[E[:, 0]])
        j = np.where(np.isfinite(cost) & (cost == best[D[:, 0]]) & (cost < around[D[:, 0]]) & (cost <= two[D[:, 0]]))[0]
        if len(j) == 0:
            break
        to = np.arange(n); to[D[j, 0]] = D[j, 1]
        T = to[T]
        k = (T[:, 0] != T[:, 1]) & (T[:, 1] != T[:, 2]) & (T[:, 2] != T[:, 0])
        T = T[k]
        if L is not None:
            L = L[k]
        if len(j) < 8:
            break
    return T, L
