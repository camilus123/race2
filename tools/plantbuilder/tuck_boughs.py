"""Draws the long boughs of a finished tree further into its crown, where one of them showed as a bare pale line on the outside.

    python tuck_boughs.py <tree.glb> <share>        share: how far from the trunk they stay, 0.6 = six tenths of before

Only bark changes, only sideways, and only pieces that are longer than 0.35 of the tree's height; the trunk stays below the
crown as it is. Run once after build_trees.py --set=city for the plane (share 0.55)."""
import json
import struct
import sys

import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components

path, share = sys.argv[1], float(sys.argv[2])
raw = bytearray(open(path, "rb").read())
n = struct.unpack("<I", raw[12:16])[0]
info = json.loads(raw[20:20 + n])
start = 20 + n + 8
bark = next(p for p in info["meshes"][0]["primitives"] if info["materials"][p["material"]]["name"] == "bark")


def look(i, kind, wide):
    a = info["accessors"][i]
    v = info["bufferViews"][a["bufferView"]]
    assert not v.get("byteStride") or v["byteStride"] == np.dtype(kind).itemsize * wide
    return np.ndarray((a["count"], wide), kind, raw, start + v.get("byteOffset", 0) + a.get("byteOffset", 0))


assert info["accessors"][bark["attributes"]["POSITION"]]["componentType"] == 5126
at = look(bark["attributes"]["POSITION"], "<f4", 3)
faces = look(bark["indices"], {5123: "<u2", 5125: "<u4"}[info["accessors"][bark["indices"]]["componentType"]], 1).reshape(-1, 3).astype(int)
_, same = np.unique(at.round(5), axis=0, return_inverse=True)
f = same.ravel()[faces]
_, piece = connected_components(coo_matrix((np.ones(2 * len(f)), (np.r_[f[:, 0], f[:, 1]], np.r_[f[:, 1], f[:, 2]]))), directed=False)
piece = piece[same.ravel()]
moved = 0
for k in range(piece.max() + 1):
    m = piece == k
    high = at[m, 1]
    if np.ptp(high) > .35:
        t = np.clip((high - .3) / .15, 0, 1)
        at[np.ix_(m, [0, 2])] *= (1 - (1 - share) * t * t * (3 - 2 * t))[:, None].astype(np.float32)
        moved += 1
open(path, "wb").write(raw)
print(moved, "boughs drawn in")
