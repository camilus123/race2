"""Compares every level of every tree with the full tree and with the level it takes over from, at the size on the
screen where that happens, from several sides and heights, lit from the front and from behind. Called by build_trees.py."""
import json
import glob
import os
import re
from concurrent.futures import ProcessPoolExecutor

import numpy as np
from PIL import Image

SIDES, RISES = [0, 22, 100], [-8, 24]
# How far a level may stray, on the average over all views and in the worst one. Set a little above what the trees
# reached when they looked right in the game, so that a later change that makes a level stand out ends the build.
# Outlines are compared to about two pixels, which few twigs of a ragged spruce meet: coverage and brightness are
# what one sees change.
#            outline shared   coverage    brightness  colour
# The picture was held to 5 and 10 in 100 here while there were four trees. Since then its light is set by the follow
# check, with the tone curve and the shadows of the game, which this one has not: there it stays within 15 in 100.
LIMITS = {
    "mesh": [(0.97, 0.95), (0.02, 0.03), (0.02, 0.03), (0.01, 0.015)],      # one mesh taking over from another
    "far": [(0.60, 0.55), (0.14, 0.16), (0.11, 0.24), (0.035, 0.05)],      # the picture taking over from the last mesh
    "full": [(0.70, 0.64), (0.10, 0.14), (0.12, 0.25), (0.03, 0.05)],       # any level against the tree with all its twigs
}
# The young spruce and the larches are mostly gaps between thin twigs, and their pictures have them in other places:
# lower limits for their outline only, set after it was measured.
OUTLINES = {"spruce_young": {"far": (0.57, 0.50), "full": (0.69, 0.61)}, "larch": {"far": (0.49, 0.42), "full": (0.62, 0.50)},
            "larch_old": {"far": (0.51, 0.40), "full": (0.65, 0.49)}, "larch_young": {"far": (0.41, 0.36), "full": (0.54, 0.45)}}


def soft(v, n=3):
    from scipy.ndimage import uniform_filter
    return uniform_filter(v, (n, n) + (0,) * (v.ndim - 2))


def picture(path, small=None):
    """Linear light times coverage, and coverage. `small`: the size to bring it down to."""
    v = np.asarray(Image.open(path)).astype(np.float32) / 255
    v = np.dstack([v[..., :3] ** 2.2 * (v[..., 3:] > 0.5), v[..., 3] > 0.5]).astype(np.float32)
    if small and v.shape[:2] != small:
        f = v.shape[0] // small[0]
        v = v[:small[0] * f, :small[1] * f].reshape(small[0], f, small[1], f, 4).mean((1, 3))
    return v


def measure(a, b):
    """Of picture b against a: outline shared (1 the same), coverage, brightness, colour (all: 0 the same)."""
    b = picture(b)
    a = picture(a, b.shape[:2])
    pa, pb = soft(a[..., 3]) > 0.4, soft(b[..., 3]) > 0.4
    shared = (pa & pb).sum() / max((pa | pb).sum(), 1)
    ca, cb = a[..., 3].mean(), b[..., 3].mean()
    def light(p):
        return p[..., :3].sum((0, 1)) / max(p[..., 3].sum(), 1e-6)
    la, lb = light(a), light(b)
    ya, yb = la @ [0.21, 0.72, 0.07], lb @ [0.21, 0.72, 0.07]
    return shared, cb / ca - 1, yb / ya - 1, float(np.abs(lb / lb.sum() - la / la.sum()).max())


def shown(path, size):
    v = picture(path, size[::-1])
    return Image.fromarray((np.clip(np.dstack([(v[..., :3] / np.maximum(v[..., 3:], 1e-6)) ** (1 / 2.2), v[..., 3]]), 0, 1) * 255 + 0.5).astype(np.uint8))


def run(work, out, engine):
    folder = os.path.join(work, "compare")
    os.makedirs(folder, exist_ok=True)
    for f in glob.glob(os.path.join(folder, "*.png")):
        os.remove(f)
    engine(dict(do="compare", tree=os.environ.get("TREE", ""), to=folder.replace("\\", "/"), sides=SIDES, rises=RISES))
    return judge(work, out)


def judge(work, out):
    folder = os.path.join(work, "compare")
    views = {}
    for f in glob.glob(os.path.join(folder, "*.png")):
        m = re.match(r"(\w+?)_(\d+\.\d)_(\d+)_(-?\d+)_(\d)_(\w+)\.png", os.path.basename(f))
        views.setdefault((m[1], float(m[2])), {}).setdefault((int(m[3]), int(m[4]), int(m[5])), {})[m[6]] = f
    # Each tree at three changes of mesh and at the change to the picture, seen from six places in three lights.
    if len(views) != 4 * (1 if os.environ.get("TREE") else len(json.load(open(os.path.join(out, "trees.json")))["trees"])) or min(len(v) for v in views.values()) < 12:
        print("FAILED: pictures are missing")
        return 1
    bad = 0
    pool = ProcessPoolExecutor(8)
    lines = ["%-13s %5s  %-15s %-17s %-17s %-17s %s" % ("tree", "away", "compared", "outline shared", "coverage", "brightness", "colour")]
    for (tree, away), all_views in sorted(views.items()):
        names = [n for n in next(iter(all_views.values())) if n != "full"]
        new = "far" if "far" in names else max(names)
        old = [n for n in names if n != new][0]
        for a, b, kind in ((old, new, "far" if new == "far" else "mesh"), ("full", new, "full")):
            q = np.array(list(pool.map(measure, [v[a] for v in all_views.values()], [v[b] for v in all_views.values()])))
            by_light = [q[[k[2] == n for k in all_views], 2].mean() for n in (0, 1)]
            mean = [q[:, 0].mean()] + [q[:, k].mean() for k in (1, 2)] + [q[:, 3].mean()]
            worst = [q[:, 0].min()] + [q[np.abs(q[:, k]).argmax(), k] for k in (1, 2)] + [q[:, 3].max()]
            shared = OUTLINES.get(tree, {}).get(kind, LIMITS[kind][0])
            miss = [not (mean[0] >= shared[0] and worst[0] >= shared[1])] + [not (abs(mean[k]) <= LIMITS[kind][k][0] and abs(worst[k]) <= LIMITS[kind][k][1]) for k in (1, 2, 3)]
            bad += sum(miss)
            cell = lambda k, f: (f % (mean[k], worst[k])) + ("!" if miss[k] else " ")
            lines.append("%-13s %5.1f  %-15s %-17s %-17s %-17s %s" % (tree, away, a + " > " + b, cell(0, "%.3f (%.3f)"), cell(1, "%+.3f (%+.3f)"), cell(2, "%+.3f (%+.3f)"), cell(3, "%.3f (%.3f)")) + "  sun behind the viewer %+.3f, ahead %+.3f" % tuple(by_light))
    pool.shutdown()
    lines.append("mean (worst view). %s" % ("ALL WITHIN THE LIMITS" if not bad else "%d OUTSIDE THE LIMITS, marked !" % bad))
    open(os.path.join(work, "compare.txt"), "w").write("\n".join(lines) + "\n")
    print("\n".join(lines))
    # A sheet to look at: full, last mesh and picture of each tree from two sides.
    rows = []
    for (tree, away), v in sorted(views.items()):
        if "far" in next(iter(v.values())):
            ims = [shown(v[k][w], Image.open(v[k]["far"]).size) for k in ((0, -8, 0), (22, -8, 1), (100, 24, 0)) for w in sorted(v[k], key=lambda n: (n == "far", n != "full"))]
            row = Image.new("RGB", (sum(i.width for i in ims), ims[0].height), (120, 145, 180))
            x = 0
            for i in ims:
                row.paste(i, (x, 0), i)
                x += i.width
            rows.append(row)
    if rows:
        sheet = Image.new("RGB", (max(r.width for r in rows), sum(r.height for r in rows)), (120, 145, 180))
        y = 0
        for r in rows:
            sheet.paste(r, (0, y))
            y += r.height
        sheet.save(os.path.join(work, "compare.png"))
    return 1 if bad else 0
