"""Makes data/people from what read_fbx.py has read.
  python bake.py <folder with read/> [pictures]
people.bin: "PEOP", version, length of the head, the head (JSON), then deflated parts that the head gives the place of:
for each person four meshes of falling detail, and a table of movements: a row for each moment, three columns (one row of
a 3x4 matrix each) for each bone, which says where a point of the skin that hangs on the bone goes.
The shader (shaders/people.gdshader) moves the skin by it, so a person costs the processor only their place."""
import glob, json, os, struct, sys, zlib
import numpy as np
from cast import CAST, KEPT, MIXED, MOVES
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "data", "people")
RAW = sys.argv[1]
READ = os.path.join(RAW, "read")
os.makedirs(OUT, exist_ok=True)
FPS = 30.0
LONG = (230, 330)                 # source frames that one round of standing, talking or sitting lasts
MELT = 24                         # of them in which the end goes over into the beginning
NB = len(KEPT)
RIDE = 30                         # moments in one turn of the pedals
# The bike, metres: the middle between its wheels on the ground is its zero, +z ahead. Also in thing shapes: bike.py
CRANK, CRANK_LONG, PEDAL_OUT = np.array([0, .285, -.10]), .17, .13
SADDLE = np.array([0, .97, -.30])
GRIPS = np.array([.26, 1.12, .09])


def unit(v): return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)


def clean(R):
    """Nearest pure rotations."""
    u, _, v = np.linalg.svd(R)
    return u @ v


def lean_by(a): return np.array([[1, 0, 0], [0, np.cos(a), -np.sin(a)], [0, np.sin(a), np.cos(a)]])


def turn(a, b):
    """The smallest rotation that takes direction a to b."""
    a, b = unit(a), unit(b)
    v, c = np.cross(a, b), a @ b
    K = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + K + K @ K / (1 + c) if c > -.9999 else -np.eye(3)


class Skeleton:
    def __init__(self, d):
        self.names = [str(n) for n in d["bones"]]
        self.parent = d["parent"]
        self.ix = {n: k for k, n in enumerate(self.names)}


class Clip(Skeleton):
    """Each bone's rotation against its parent, and where it sits on it."""
    def __init__(self, name):
        d = np.load(os.path.join(READ, name + ".npz"))
        super().__init__(d)
        at = d["at"].astype(float)
        self.R = clean(at[:, :, :3, :3])
        self.p = at[:, :, :3, 3]

    def part(self, a, n):
        """n frames from a on, the last ones melting into what came before a, so that it goes round."""
        R, p = self.R[a:a + n].copy(), self.p[a:a + n].copy()
        for k in range(MELT):
            w = (k + 1) / (MELT + 1)
            w = w * w * (3 - 2 * w)
            i = n - MELT + k
            R[i] = clean(R[i] * (1 - w) + self.R[a - MELT + k] * w)
            p[i] = p[i] * (1 - w) + self.p[a - MELT + k] * w
        self.R, self.p = R, p
        return self

    def best(self, high=None):
        """The stretch whose two ends are most alike. high: (bone, metres) that must be up there all the while."""
        F = len(self.R)
        x = self.p.reshape(F, -1)
        ok = np.ones(F, bool) if high is None else self.p[:, self.ix[high[0]], 1] > high[1]
        found = None
        for a in range(MELT, F - LONG[0], 5):
            for n in range(LONG[0], min(LONG[1], F - a), 5):
                if ok[a - MELT:a + n].all():
                    e = np.abs(x[a - MELT:a:4] - x[a + n - MELT:a + n:4]).max()
                    if found is None or e < found[0]:
                        found = (e, a, n)
        if found is None:
            if high is not None:
                return self.best((high[0], high[1] - .04))
            return self.part(MELT, F - MELT - 1)
        print("    frames %d to %d, ends %.3f m apart" % (found[1], found[1] + found[2], found[0]))
        return self.part(*found[1:])


def moves(who):
    """All movements of the women (0) or the men (1): name -> clip, step, metres a second."""
    out = {}
    for name, q in MOVES.items():
        if name == "shelter":
            continue
        c = Clip(q[who])
        speed = 0.0
        if name.startswith("walk"):
            n = len(c.R) - 1                                       # the last frame is the first again
            go = (c.p[n, 0] - c.p[0, 0]) * (1, 0, 1)
            c.R, c.p = c.R[:n], c.p[:n] - (np.arange(n) / n)[:, None, None] * go
            c.p[:, :] -= (c.p[:, :1].mean(0, keepdims=True)) * (1, 0, 1)
            speed = np.linalg.norm(go) / n * FPS
        else:
            print("  ", q[who])
            c.best(("R Hand", 1.10) if name == "text" else None)
            c.p -= c.p[:, :1].mean(0, keepdims=True) * (1, 0, 1)
        out[name] = [c, q[2], speed]
    return out


class Person(Skeleton):
    def __init__(self, name):
        self.d = np.load(os.path.join(READ, name + ".npz"))
        super().__init__(self.d)
        self.name = name
        r = self.d["rest"].astype(float)
        self.size = np.linalg.norm(r[:, :3, 0], axis=1)
        self.R, self.p = clean(r[:, :3, :3] / self.size[:, None, None]), r[:, :3, 3]
        self.off = np.array([self.R[q].T @ (self.p[k] - self.p[q]) if q >= 0 else self.p[k] for k, q in enumerate(self.parent)])
        self.leg = sum(np.linalg.norm(self.off[self.ix[b]]) for b in ("L Calf", "L Foot"))
        self.keep = [self.ix[b] for b in KEPT]
        self.to = np.empty(len(self.names), int)                   # bone of the file -> bone of ours that it hangs on
        for k in range(len(self.names)):
            b = k
            while self.names[b] not in KEPT:
                b = self.parent[b]
            self.to[k] = KEPT.index(self.names[b])

    def pose(self, c, arms=None, which=(), frame=0):
        """Where this body's bones are when it moves as in a clip: rotations and places for every frame. arms: another clip
        that the bones in `which` and all that hangs on them come from."""
        F = len(c.R)
        R, p = np.empty((F, len(self.names), 3, 3)), np.empty((F, len(self.names), 3))
        other = np.zeros(len(self.names), bool)
        legs = sum(np.linalg.norm(c.p[0, c.ix[b]] - c.p[0, c.ix[a]]) for a, b in (("L Thigh", "L Calf"), ("L Calf", "L Foot")))
        k_leg = self.leg / legs
        for k, n in enumerate(self.names):
            q = self.parent[k]
            other[k] = n in which or q >= 0 and other[q]
            i = c.ix[n]
            if q < 0:
                R[:, k], p[:, k] = c.R[:, i], c.p[:, i] * k_leg
                continue
            j = c.ix[self.names[q]]
            if other[k]:
                o = arms
                local = (o.R[frame, o.ix[self.names[q]]].T @ o.R[frame, o.ix[n]])[None]
            else:
                local = np.swapaxes(c.R[:, j], 1, 2) @ c.R[:, i]
            R[:, k] = R[:, q] @ local
            off = self.off[k]
            if n in ("Spine", "L Thigh", "R Thigh"):              # the pelvis turns without taking them along in full
                own = np.einsum("fji,fj->fi", c.R[:, j], c.p[:, i] - c.p[:, j])
                off = own * np.linalg.norm(self.off[k]) / np.linalg.norm(own, axis=1).mean()
                p[:, k] = p[:, q] + np.einsum("fij,fj->fi", R[:, q], off)
            else:
                p[:, k] = p[:, q] + R[:, q] @ off
        return R, p

    def skin(self, R, p):
        """Rows of the table: for each frame and bone the 3x4 matrix from the skin at rest to the skin there."""
        S = R @ np.swapaxes(self.R, 1, 2)
        t = p - np.einsum("fbij,bj->fbi", S, self.p)
        return np.concatenate([S, t[..., None]], -1)[:, self.keep]

    def moved(self, M, level=3):
        """The corners of the skin in every frame."""
        d = self.d
        co, bi, bw = d[f"co{level}"], self.to[d[f"bi{level}"]], d[f"bw{level}"]
        bw = bw / np.maximum(bw.sum(1, keepdims=True), 1e-9)
        x = np.c_[co, np.ones(len(co))]
        return sum(np.einsum("fvij,vj->fvi", M[:, bi[:, k]], x) * bw[:, k, None] for k in range(4))

    def ground(self, M, sit=False):
        """Puts the soles on the ground."""
        low = self.moved(M, 1)[:, :, 1].min(1)
        M[..., 1, 3] -= np.median(low)
        return M

    def carry(self, R, p, k, T, about):
        """Turns bone k and all on it by T about a place."""
        todo = [k]
        while todo:
            b = todo.pop()
            R[b], p[b] = T @ R[b], about + T @ (p[b] - about)
            todo += [j for j, q in enumerate(self.parent) if q == b]

    def limb(self, R, p, a, b, c, goal, bend):
        """Two bones a-b-c: c goes to the goal, b towards `bend`."""
        A = p[a].copy()
        l1, l2 = np.linalg.norm(p[b] - p[a]), np.linalg.norm(p[c] - p[b])
        d = np.linalg.norm(goal - A)
        d2 = min(d, (l1 + l2) * .999)
        way = (goal - A) / d
        x = (l1 * l1 - l2 * l2 + d2 * d2) / (2 * d2)
        h = np.sqrt(max(l1 * l1 - x * x, 0))
        side = unit(bend - way * (bend @ way))
        knee = A + way * x + side * h
        self.carry(R, p, a, turn(p[b] - A, knee - A), A)
        self.carry(R, p, b, turn(p[c] - p[b], A + way * d2 - p[b]), p[b].copy())

    def hollow(self, p, s):
        """The middle of a closed hand."""
        return np.mean([p[self.ix[f"{s} Finger{k}{j}"]] for k in (1, 2, 3, 4) for j in ("", "1", "2")], 0)

    def hold(self, R0, p0, s, rod, fingers, thumb, palm, bend):
        """Hand s closes round a rod that goes through `rod`: where its knuckles point, where its thumb's side points, where its palm looks."""
        ix, goal = self.ix, np.array(rod, float)
        hand = ix[s + " Hand"]
        knuckles = [ix[f"{s} Finger{k}"] for k in (1, 2, 3, 4)]
        for turn_no in range(5):
            R, p = R0.copy(), p0.copy()
            self.limb(R, p, ix[s + " UpperArm"], ix[s + " Forearm"], hand, goal, np.array(bend, float))
            self.carry(R, p, hand, turn(np.mean(p[knuckles], 0) - p[hand], np.array(fingers, float)), p[hand].copy())
            along = unit(np.mean(p[knuckles], 0) - p[hand])
            flat = lambda v: v - along * (v @ along)
            self.carry(R, p, hand, turn(flat(p[knuckles[0]] - p[knuckles[3]]), flat(np.array(thumb, float))), p[hand].copy())
            across = unit(np.cross(along, flat(np.array(palm, float))))
            K = np.array([[0, -across[2], across[1]], [across[2], 0, -across[0]], [-across[1], across[0], 0]])
            for k in "1234":
                for end, q in (("", 1.05), ("1", 1.35), ("2", .8)):
                    b = ix[f"{s} Finger{k}{end}"]
                    # the fingers are a little bent already
                    kid = next((j for j, o in enumerate(self.parent) if o == b), None)
                    if kid is not None:
                        v = unit(p[kid] - p[b]); before = p[b] - p[self.parent[b]]
                        q -= np.clip(np.arctan2(unit(before) @ np.cross(across, v) * -1, unit(before) @ v), 0, q)
                    self.carry(R, p, b, np.eye(3) + np.sin(q) * K + (1 - np.cos(q)) * K @ K, p[b].copy())
            goal = goal + np.array(rod, float) - self.hollow(p, s)
        return R, p

    def sheltering(self, stand):
        """The right arm that carries an umbrella: [1 frame of all rotations], for pose(arms=...)."""
        from types import SimpleNamespace
        R, p = self.pose(stand)
        R, p = R[0], p[0]
        rod = p[self.ix["R UpperArm"]] + (.03, -.17, .30)
        R, p = self.hold(R, p, "R", rod, (.35, .15, 1.0), (0, 1.0, .1), (1.0, 0, -.2), (-.35, -1.0, -.3))
        return SimpleNamespace(R=R[None], ix=self.ix)

    def ride(self, stand, waits=False):
        """On a bike, worked out from where saddle, pedals and handlebars are."""
        R0, p0 = self.pose(stand)
        R0, p0 = R0[0], p0[0]
        out_R, out_p = np.empty((RIDE, *R0.shape)), np.empty((RIDE, *p0.shape))
        ix, carry, limb, lean = self.ix, self.carry, self.limb, lean_by

        for f in range(RIDE):
            w = 2 * np.pi * f / RIDE
            R, p = R0.copy(), p0.copy()
            hip = ix["Pelvis"]
            p += (SADDLE + (0, .115, -.02) if not waits else np.array([0, p0[hip, 1] - .010, -.05])) - p[hip]
            p[:, 0] += .012 * np.sin(w) * (not waits)
            for b, a in (("Spine", .24), ("Spine1", .13), ("Spine2", .08), ("Neck", -.19), ("Head", -.21)):
                carry(R, p, ix[b], lean(a), p[ix[b]].copy())
            for s, side in (("L", 1), ("R", -1)):
                a = w + (0 if side > 0 else np.pi)                   # turns forwards: over the top, then down in front
                pedal = CRANK + (side * PEDAL_OUT, np.cos(a) * CRANK_LONG, np.sin(a) * CRANK_LONG)
                foot, toe = ix[s + " Foot"], ix[s + " Toe0"]
                tip = .12 + .22 * np.cos(a - 2.4)                    # the heel rises behind and sinks in front
                ball = np.array([0, -np.sin(tip), np.cos(tip)]) * .10
                ankle = pedal + (0, .105, 0) - ball * (0, 1, 1) + (0, .02, 0)
                was = R[foot].copy(), p[toe] - p[foot]
                if waits:                                          # both feet on the ground, one on each side
                    ankle, tip = np.array([side * .17, p0[foot, 1], -.02]), np.arctan2(p0[foot, 1] - p0[toe, 1], np.linalg.norm((p0[toe] - p0[foot])[[0, 2]])) * 0
                limb(R, p, ix[s + " Thigh"], ix[s + " Calf"], foot, ankle, np.array([side * .12, .25, 1.0]))
                F = lean(tip) @ turn(unit(was[1] * (1, 0, 1)), np.array([side * .08, 0, 1.0])) @ was[0]
                carry(R, p, foot, F @ R[foot].T, p[foot].copy())
                R, p = self.hold(R, p, s, GRIPS * (side, 1, 1), (side * -.05, -.15, 1.0), (-side, 0, 0), (0, -1.0, 0), (side * .55, -1.0, -.25))
            out_R[f], out_p[f] = R, p
        return out_R, out_p

    def props(self, moves, who):
        """What a hand can hold, as meshes at rest: a phone and an umbrella. [places, facings, colours, triangles, which]"""
        import props
        return props.both(self, moves)


def tangents(co, n, uv, tri):
    a, b, c = (co[tri[:, k]] for k in range(3))
    u, v, w = (uv[tri[:, k]] for k in range(3))
    e1, e2, d1, d2 = b - a, c - a, v - u, w - u
    det = d1[:, 0] * d2[:, 1] - d2[:, 0] * d1[:, 1]
    k = np.where(np.abs(det) > 1e-12, 1 / np.where(det == 0, 1, det), 0)[:, None]
    t, s = (e1 * d2[:, 1:] - e2 * d1[:, 1:]) * k, (e2 * d1[:, :1] - e1 * d2[:, :1]) * k
    T, B = np.zeros_like(co), np.zeros_like(co)
    for i in range(3):
        np.add.at(T, tri[:, i], t)
        np.add.at(B, tri[:, i], s)
    T = unit(T - n * (T * n).sum(1, keepdims=True))
    return np.c_[T, np.sign((np.cross(n, T) * B).sum(1))]


def under(co, tri):
    """Triangles of clothes that lie under other clothes, which would poke through them in some movements."""
    from scipy.spatial import cKDTree
    a, b, c = (co[tri[:, k]] for k in range(3))
    n = np.cross(b - a, c - a); big = np.linalg.norm(n, axis=1); n = n / np.maximum(big, 1e-12)[:, None]
    mid = (a + b + c) / 3
    tree = cKDTree(mid)
    reach = np.linalg.norm(a - mid, axis=1).max() * 1.2 + .055
    near = tree.query_ball_point(mid, min(reach, .14))
    hidden = np.zeros(len(tri), bool)
    for k in range(len(tri)):
        q = np.array(near[k]); q = q[(n[q] @ n[k] > .3) & (q != k)]
        if not len(q): continue
        d = n[k]; e1, e2 = b[q] - a[q], c[q] - a[q]
        h = np.cross(d, e2); det = (e1 * h).sum(1); det = np.where(np.abs(det) < 1e-12, 1e-12, det)
        every = True
        for o in (mid[k], *(mid[k] + (x[k] - mid[k]) * .95 for x in (a, b, c))):
            s = o - a[q]; u = (s * h).sum(1) / det; w = np.cross(s, e1); v = (w @ d) / det; t = (w * e2).sum(1) / det
            if not ((u >= 0) & (v >= 0) & (u + v <= 1) & (t > .0008) & (t < .055)).any():
                every = False; break
        hidden[k] = every
    # not those next to one that can be seen: the edge of the upper cloth must not show a gap
    key = np.unique(np.round(co * 2000).astype(int), axis=0, return_inverse=True)[1].reshape(-1)
    open_ = np.zeros(key.max() + 1, bool); open_[key[tri[~hidden]].reshape(-1)] = True
    return hidden & ~open_[key[tri]].any(1)


def meshes(P, held):
    """For each level of detail [skin with head, hair], each one as [corner data, triangles]."""
    d, out = P.d, []
    kinds = [str(m).split("_")[-1] for m in d["materials"]]
    for l in range(4):
        co, bi, bw = d[f"co{l}"], P.to[d[f"bi{l}"]], d[f"bw{l}"]
        # weights of bones that are one bone now go together; the four heaviest stay
        W = np.zeros((len(co), NB))
        for k in range(8):
            np.add.at(W, (np.arange(len(co)), bi[:, k]), bw[:, k])
        bi = np.argsort(-W, axis=1)[:, :4]
        bw = np.take_along_axis(W, bi, 1)
        bw = bw / np.maximum(bw.sum(1, keepdims=True), 1e-9)
        level = []
        for names in (("body", "head"), ("opacity",)):
            use = np.isin([kinds[m] for m in d[f"mat{l}"]], names)
            tri = d[f"tri{l}"][use]
            if not len(tri):
                level.append(None)
                continue
            head = np.array([kinds[m] == "head" for m in d[f"mat{l}"][use]])
            keep = np.ones(len(tri), bool)
            if "body" in names:
                keep[~head] = ~under(co, d[f"lv{l}"][tri[~head]])
                if l == 0: print("    %s: %d triangles under other clothes left out" % (P.name, (~keep).sum()))
            loop, hd = tri.reshape(-1), np.repeat(head, 3)
            uv = d[f"uv{l}"][loop].copy()
            uv[:, 1] = 1 - uv[:, 1]
            if "body" in names:
                uv[:, 0] = np.clip(uv[:, 0], .002, .998) * .5 + hd * .5
            v = d[f"lv{l}"][loop]
            key = np.c_[v, np.round(uv * 8192), np.round(d[f"n{l}"][loop] * 100)].astype(int)
            _, first, back = np.unique(key, axis=0, return_index=True, return_inverse=True)
            back = back.reshape(-1, 3)
            c, n, u = co[v[first]], d[f"n{l}"][loop][first], uv[first]
            if "opacity" in names:                                # hair lies in strips that look any way: they take the light as the head does
                out_ = unit(c - (P.p[P.ix["Head"]] + (0, .07, .02)))
                n = unit(n)
                n = unit(np.where((n * out_).sum(1, keepdims=True) < 0, -n, n) + .8 * out_)
            back = back[keep]
            level.append([c, n, tangents(c, n, u, back), u, np.c_[hd[first] * 1.0, np.zeros(len(c))], bi[v[first]], bw[v[first]], back])
        if l < 3:                                                 # what it may hold: kind 2 and up in UV2.x
            pc, pn, pcol, pt, pk, pb = held
            s, k0 = level[0], len(level[0][0])
            b = np.zeros((len(pc), 4), int); b[:, 0] = pb
            level[0] = [np.r_[s[0], pc], np.r_[s[1], pn], np.r_[s[2], np.c_[np.tile([1, 0, 0], (len(pc), 1)), np.ones(len(pc))]], np.r_[s[3], pcol[:, :2]],
                        np.r_[s[4], np.c_[pk, pcol[:, 2]]], np.r_[s[5], b], np.r_[s[6], np.tile([1, 0, 0, 0], (len(pc), 1))], np.r_[s[7], pt + k0]]
        out.append(level)
    return out


class File:
    def __init__(self): self.parts, self.at = [], 0

    def part(self, a, kind):
        raw = np.ascontiguousarray(a, kind).tobytes()
        z = zlib.compress(raw, 9)
        self.parts.append(z)
        self.at += len(z)
        return [self.at - len(z), len(z), len(raw)]


def main():
    F, people = File(), []
    sets = [moves(0), moves(1)]
    names = list(MOVES)[:-1] + list(MIXED) + ["shelter", "ride", "ride_wait"]
    for name in CAST:
        P = Person(name)
        who = int("Female" not in name)
        M, rows, clips = sets[who], [], {}
        ratio = None
        text = M["text"][0]
        hold = len(text.R) // 2
        import props
        arm = P.sheltering(M["stand_a"][0])
        for n in names:
            speed, step = 0.0, 1
            if n.startswith("ride"):
                m = P.skin(*P.ride(M["stand_a"][0], n != "ride"))
                m = m[:2] if n != "ride" else m
            else:
                if n in MIXED:
                    base, _, which = MIXED[n]
                    c, step, speed = M[base]
                    R, p = P.pose(c, arm if "shelter" in n else text, which, 0 if "shelter" in n else hold)
                elif n == "shelter":
                    c, step, speed = M["stand_a"]
                    R, p = P.pose(c, arm, ("R Clavicle",), 0)
                else:
                    c, step, speed = M[n]
                    R, p = P.pose(c)
                if n == "walk_shelter": P.umbrella = (R[0].copy(), p[0].copy())
                if n == "text": P.phone = (R[hold].copy(), p[hold].copy())
                legs = np.linalg.norm(c.p[0, c.ix["L Calf"]] - c.p[0, c.ix["L Thigh"]]) + np.linalg.norm(c.p[0, c.ix["L Foot"]] - c.p[0, c.ix["L Calf"]])
                speed *= P.leg / legs
                m = P.ground(P.skin(R, p))[::step]
                if step > 1:                                      # a whole number of steps in a round
                    pass
            clips[n] = [sum(map(len, rows)), len(m), FPS / step if not n.startswith("ride") else 0.0, round(float(speed), 4)]
            rows.append(m)
        table = np.concatenate(rows).astype(np.float16)           # moments x bones x 3 x 4
        levels = []
        for level in meshes(P, props.both(P)):
            two = []
            for s in level:
                if s is None:
                    two.append(None)
                    continue
                c, n, t, u, what, bi, bw, tri = s
                w = np.round(bw * 255); w[:, 0] += 255 - w.sum(1)
                two.append(dict(verts=F.part(c, "<f4"), normals=F.part(n, "<f4"), tangents=F.part(t, "<f4"), uv=F.part(u, "<f4"), what=F.part(what, "<f4"),
                                bones=F.part(bi, "u1"), weights=F.part(w, "u1"), index=F.part(tri[:, ::-1], "<i4"), triangles=len(tri)))
            levels.append(two)
        people.append(dict(name=name, woman=who == 0, warm=bool(CAST[name]), clips=clips, rows=len(table), table=F.part(table.reshape(len(table), -1), "<f2"), levels=levels,
                           tall=round(float(P.d["co0"][:, 1].max()), 3)))
        print(name, len(table), "moments;", [[s and s["triangles"] for s in l] for l in levels], "walks", [clips[k][3] for k in clips if k.startswith("walk")], flush=True)
    import bike
    bikes = []
    for fine in (True, False):
        c, n, col, t, k, hub = bike.bike(fine)
        bikes.append(dict(verts=F.part(c, "<f4"), normals=F.part(n, "<f4"), colours=F.part(np.c_[np.maximum(col, 0), (col[:, 0] < 0) * 1.0], "<f4"), what=F.part(np.c_[k, np.zeros(len(k))], "<f4"),
                          uv=F.part(hub, "<f4"), index=F.part(t[:, ::-1], "<i4"), triangles=len(t)))
    print("bike", [b["triangles"] for b in bikes])
    head = json.dumps(dict(bike=bikes, bones=NB, people=people, moves=names), separators=(",", ":")).encode()
    with open(os.path.join(OUT, "people.bin"), "wb") as f:
        f.write(b"PEOP" + struct.pack("<II", 1, len(head)) + head + b"".join(F.parts))
    print("people.bin %.1f MB" % (os.path.getsize(os.path.join(OUT, "people.bin")) / 1e6))


def pictures():
    """Atlases as PNG, which pack_pictures.gd packs for the graphics card: body left and head right, the relief of both, hair."""
    from PIL import Image
    to = os.path.join(RAW, "atlas")
    os.makedirs(to, exist_ok=True)
    for name in CAST:
        d = glob.glob(os.path.join(RAW, "rocketbox", "Assets", "Avatars", "*", name, "Textures"))[0]
        find = lambda end: next((f for f in glob.glob(os.path.join(d, "*" + end + ".tga")) if "glasses" not in f), None)
        for kind in ("color", "normal"):
            both = Image.new("RGB", (2048, 1024))
            for k, part in enumerate(("body", "head")):
                both.paste(Image.open(find(f"{part}_{kind}")).convert("RGB").resize((1024, 1024), Image.LANCZOS), (k * 1024, 0))
            both.save(os.path.join(to, f"{name}_{kind}.png"))
        f = find("opacity_color")
        if f:
            i = np.asarray(Image.open(f).convert("RGBA")).astype(float)
            a = i[..., 3:] / 255
            # Where there is no hair the colour is that of the hair near it, or light edges would show.
            m = i[..., :3] * a
            from scipy.ndimage import gaussian_filter
            far = np.dstack([gaussian_filter(m[..., c], 24) for c in range(3)]) / np.maximum(gaussian_filter(a[..., 0], 24), 1e-4)[..., None]
            i[..., :3] = i[..., :3] * a + np.clip(far, 0, 255) * (1 - a)
            Image.fromarray(i.astype(np.uint8)).resize((512, 512), Image.BOX).save(os.path.join(to, f"{name}_hair.png"))


if __name__ == "__main__":
    pictures() if "pictures" in sys.argv else main()
