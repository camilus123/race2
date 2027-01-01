"""Turns a grown tree into a mesh: corners with where they hang on, how open they are to the sky and which way the
crown faces there. Called by build_trees.py."""
import json
import struct

import numpy as np
from scipy.ndimage import gaussian_filter, map_coordinates

from trees_grow import unit, UP

VOXEL = 0.022          # of the grid the leaves are counted in, as a share of the tree's height
TINT = 0.6             # colours are stored times this, so that some may be over 1


def crops(colour, columns):
    """The part of each twig's picture that is not empty: left, right, top, as shares of it."""
    n = colour.shape[1] // columns
    out = []
    for k in range(columns * (colour.shape[0] // n)):
        a = colour[k // columns * n:(k // columns + 1) * n, k % columns * n:(k % columns + 1) * n, 3] > 60
        if not a.any():                # a place that is not used
            out.append((0.0, 1.0, 0.0, 0.0))
            continue
        x = np.where(a.any(0))[0]
        y = np.where(a.any(1))[0]
        out.append((max(x[0] - 3, 2) / n, min(x[-1] + 4, n - 2) / n, max(y[0] - 3, 2) / n, a.mean()))
    return out


class Air:
    """How much stands in the way at each place in the crown, as in a mist of leaves."""
    def __init__(self, tree, crop):
        h = tree.height
        self.v = VOXEL * h
        r = max(0.34, 0.26 * tree.wide) * h
        self.lo = np.array([-r, -0.05 * h, -r])
        n = np.ceil((np.array([r, 1.08 * h, r]) - self.lo) / self.v).astype(int)
        g = np.zeros(n)
        rng = np.random.default_rng(1)
        for foot, way, side, l, _, cell, _, _ in tree.cards:
            c = crop[cell]
            area = l * l * c[3] * (0.25 if cell == 3 else 1.0)
            for u, w in ((0.15, 0), (0.4, -0.2), (0.4, 0.2), (0.65, -0.15), (0.65, 0.15), (0.9, 0)):
                p = foot + way * l * u + side * l * w
                i = ((p - self.lo) / self.v + rng.uniform(-0.5, 0.5, 3)).astype(int)
                if ((i >= 0) & (i < n)).all():
                    g[tuple(i)] += area / 6
        self.g = gaussian_filter(g / self.v ** 3, 0.8)          # square metres of leaf in a cubic metre
        soft = gaussian_filter(g / self.v ** 3, 2.4)
        self.grad = np.stack(np.gradient(soft, self.v), -1)
        self.soft = soft

    def at(self, field, p):
        return map_coordinates(field, ((p - self.lo) / self.v - 0.5).T, order=1, mode="constant")

    def open_to_sky(self, p, h, thick=0.42):
        """0 to 1: the share of the sky's light that reaches a place. Other trees stand round about."""
        n = 72
        k = np.arange(n) + 0.5
        up = np.sqrt(1 - k / n)          # more of them from above, as the light counts for more
        a = k * 2.399963
        d = np.stack([np.cos(a) * np.sqrt(1 - up ** 2), up, np.sin(a) * np.sqrt(1 - up ** 2)], -1)
        out = np.zeros(len(p))
        step = self.v * 1.0
        for w in d:
            s = np.zeros(len(p))
            for j in range(1, 22):
                s += self.at(self.g, p + w * step * (j - 0.3))
            low = np.clip((p[:, 1] / h), 0, 1)
            stand = np.exp(-(1 - low) * 0.42 / max(w[1], 0.12) * 0.55)
            out += np.exp(-thick * s * step) * stand
        return out / n


def build(tree, crop, columns):
    """Leaves and bark, each sorted by rank: arrays of place, facing, along, picture, colour, attachment."""
    h = tree.height
    rows = len(crop) // columns
    air = Air(tree, crop)
    rank = tree.rank_cards()
    order = np.argsort(rank)
    pos, att, tan, uv, col, tri, rk = [], [], [], [], [], [], []
    for n, i in enumerate(order):
        foot, way, side, l, _, cell, tint, _ = tree.cards[i]
        u0, u1, v0, _ = crop[cell]
        top = 1 - v0
        for u, v in ((u0, 0.0), (u1, 0.0), (u1, top), (u0, top)):
            pos.append(foot + way * l * v + side * l * (u - 0.5))
            att.append(foot)
            tan.append(np.append(way, 1.0))
            uv.append(((cell % columns + u) / columns, (cell // columns + 1 - max(v, 0.003)) / rows))
            col.append(tint * (0.90 + 0.12 * v))
            rk.append(rank[i])
        tri += [[n * 4, n * 4 + 1, n * 4 + 2], [n * 4, n * 4 + 2, n * 4 + 3]]
    pos, att = np.array(pos), np.array(att)
    out = -air.at(air.grad[..., 0], pos), -air.at(air.grad[..., 1], pos), -air.at(air.grad[..., 2], pos)
    g = np.stack(out, -1)
    mid = np.stack([tree.middle(y) for y in pos[:, 1]])
    away = (pos - mid) * np.array([1, 0.0, 1])
    nor = unit(unit(g) * np.minimum(np.linalg.norm(g, axis=1) * 4, 1)[:, None] + unit(away) * 0.45 + UP * 0.25)
    sky = air.open_to_sky(pos, h)
    leaves = dict(pos=pos, nor=nor, tan=np.array(tan), uv=np.array(uv), col=np.c_[np.array(col) * TINT, sky], att=att, rank=np.array(rk), tri=np.array(tri))

    pos, att, nor, tan, uv, col, tri, rk = [], [], [], [], [], [], [], []
    base = 0
    for q in sorted(tree.tubes, key=lambda q: q["rank"]):
        P, R, m = q["points"], q["radii"], q["sides"]
        d = unit(np.gradient(P, axis=0))
        a = unit(np.cross(d[0], [0.31, 0.2, 0.93] if abs(d[0][1]) > 0.6 else UP))
        run = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))])
        around = max(1, round(R[0] * 2 * np.pi / 0.9)) if q["rank"] < 0 else 1
        for k in range(len(P)):
            a = unit(a - d[k] * (a @ d[k]))
            b = np.cross(d[k], a)
            for s in range(m + 1):
                w = 2 * np.pi * s / m
                o = a * np.cos(w) + b * np.sin(w)
                r = R[k]
                if q["rank"] < 0 and P[k][1] < 0.04 * h:       # roots run out from the foot
                    r *= 1 + 0.13 * np.cos(5 * w + 1) * np.clip(1 - P[k][1] / (0.04 * h), 0, 1)
                pos.append(P[k] + o * r)
                att.append(P[k])
                nor.append(o)
                tan.append(np.append(-a * np.sin(w) + b * np.cos(w), 1.0))
                uv.append((s / m * around, run[k] / 0.9 if q["rank"] < 0 else run[k] / 0.45))
                col.append(np.ones(3) * q["bark"])
                rk.append(q["rank"])
        for k in range(len(P) - 1):
            for s in range(m):
                i = base + k * (m + 1) + s
                tri += [[i, i + m + 1, i + 1], [i + 1, i + m + 1, i + m + 2]]
        base += len(P) * (m + 1)
    pos = np.array(pos)
    sky = air.open_to_sky(pos, h)
    bark = dict(pos=pos, nor=np.array(nor), tan=np.array(tan), uv=np.array(uv), col=np.c_[np.array(col) * TINT, sky], att=np.array(att), rank=np.array(rk), tri=np.array(tri))
    # Outside of the tubes to the front, whichever way they were wound.
    t = bark["tri"]
    face = np.cross(pos[t[:, 1]] - pos[t[:, 0]], pos[t[:, 2]] - pos[t[:, 0]])
    turned = (face * bark["nor"][t[:, 0]]).sum(1) < 0
    t[turned] = t[turned][:, ::-1]
    slim = np.array([1 / tree.wide, 1.0, 1 / tree.wide])        # and drawn as much wider again
    for part in (leaves, bark):
        part["pos"] = part["pos"] / h * slim
        part["att"] = part["att"] / h * slim
        if tree.wide != 1.0:
            part["nor"] = unit(part["nor"] / slim)
            part["tan"] = np.c_[unit(part["tan"][:, :3] * slim), part["tan"][:, 3]]
    return leaves, bark, air


def widest(parts, bins=50):
    """The widest the tree is at each fiftieth of its height."""
    p = np.concatenate([q["pos"] for q in parts])
    r = np.hypot(p[:, 0], p[:, 2])
    b = np.clip((p[:, 1] * bins).astype(int), 0, bins - 1)
    return [float(r[b == k].max()) if (b == k).any() else 0.0 for k in range(bins)]


def write_glb(path, name, parts):
    blob, views, access, prims = b"", [], [], []
    def add(a, kind, comp, target, norm=False):
        nonlocal blob
        blob += b"\0" * (-len(blob) % 4)
        views.append(dict(buffer=0, byteOffset=len(blob), byteLength=a.nbytes, target=target))
        blob += a.tobytes()
        e = dict(bufferView=len(views) - 1, componentType=comp, count=len(a), type=kind)
        if norm:
            e["normalized"] = True
        if kind == "VEC3":
            e["min"], e["max"] = a.min(0).tolist(), a.max(0).tolist()
        access.append(e)
        return len(access) - 1
    f = lambda v: np.ascontiguousarray(v, dtype="<f4")
    for k, p in enumerate(parts):
        at = dict(POSITION=add(f(p["pos"]), "VEC3", 5126, 34962), NORMAL=add(f(p["nor"]), "VEC3", 5126, 34962), TANGENT=add(f(p["tan"]), "VEC4", 5126, 34962),
                  TEXCOORD_0=add(f(p["uv"]), "VEC2", 5126, 34962), TEXCOORD_1=add(f(p["uv"] * 0), "VEC2", 5126, 34962), TEXCOORD_2=add(f(p["att"][:, :2]), "VEC2", 5126, 34962),
                  TEXCOORD_3=add(f(np.c_[p["att"][:, 2], p["rank"]]), "VEC2", 5126, 34962),
                  COLOR_0=add(np.ascontiguousarray(np.clip(p["col"], 0, 1) * 255 + 0.5, dtype="u1"), "VEC4", 5121, 34962, True))
        prims.append(dict(attributes=at, indices=add(np.ascontiguousarray(p["tri"].reshape(-1), dtype="<u4"), "SCALAR", 5125, 34963), material=k))
    doc = dict(asset=dict(version="2.0", generator="race2 plantbuilder"), scene=0, scenes=[dict(nodes=[0])], nodes=[dict(name=name, mesh=0)],
               meshes=[dict(name=name, primitives=prims)], materials=[dict(name=m, doubleSided=m == "leaves") for m in ("leaves", "bark")],
               buffers=[dict(byteLength=len(blob))], bufferViews=views, accessors=access)
    j = json.dumps(doc, separators=(",", ":")).encode()
    j += b" " * (-len(j) % 4)
    blob += b"\0" * (-len(blob) % 4)
    with open(path, "wb") as o:
        o.write(struct.pack("<4sIIII", b"glTF", 2, 12 + 8 + len(j) + 8 + len(blob), len(j), 0x4E4F534A) + j + struct.pack("<II", len(blob), 0x004E4942) + blob)


def ranks(path):
    """Of a file that write_glb() wrote, for its leaves and its bark: the rank of each corner, and the triangles."""
    b = open(path, "rb").read()
    n = struct.unpack("<I", b[12:16])[0]
    doc, blob = json.loads(b[20:20 + n]), b[28 + n:]
    def read(k, kind, wide):
        a = doc["accessors"][k]
        return np.frombuffer(blob, kind, a["count"] * wide, doc["bufferViews"][a["bufferView"]]["byteOffset"]).reshape(-1, wide)
    return [dict(rank=read(p["attributes"]["TEXCOORD_3"], "<f4", 2)[:, 1], tri=read(p["indices"], "<u4", 1).reshape(-1, 3)) for p in doc["meshes"][0]["primitives"]]
