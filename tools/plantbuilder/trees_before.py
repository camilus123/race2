"""Compares every kind of tree with the trees that stood on the track before: its own colour, and how light its crown and
the darkest tenth of it are near by and further off, at noon, in low sun and when it is overcast, in the game. What those were like is kept in trees_before.json, so the old trees need not be
there. Called by build_trees.py as the step "before"; `keep=True` writes that file from what it sees, which only makes
sense in a copy of the game that still has them."""
import glob
import json
import os

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
KEPT = os.path.join(HERE, "trees_before.json")
AWAY, OWN, TRACK = [1.2, 2.2, 3.0], 1.2, "vrsic"
# Weather, and what one looks at in it: name and hour.
LIGHTS = {0: [["noon", 12.5], ["low", 7.6]], 1: [["overcast", 12.5]]}
NAMES = [n for l in LIGHTS.values() for n, _ in l]


def use(which):
    """Another set of trees: those of the coast are wide, so one looks at them from further off."""
    global KEPT, AWAY, OWN, TRACK
    if which == "coast":
        KEPT = os.path.join(HERE, "trees_before_coast.json")
        AWAY, OWN, TRACK = [1.6, 3.0, 6.0], 1.6, "cormorant_coast"


FOV = 50.0                        # as in tree_look.gd
WEIGHT = np.array([0.2126, 0.7152, 0.0722])
# How far a kind may be from what it was: brightness in each light at each distance, that of the darkest tenth, its own brightness and, each against
# green, the red and the blue in its own colour. The view without light also shows how deep a spot lies in the crown,
# and the old trees let light through where the new ones do not, so "own light" can differ while noon agrees.
LIMITS = dict(noon=0.20, low=0.20, overcast=0.20, dark=0.35, own=0.20, red=0.12, blue=0.20)


def crown(path, away, green):
    """The light in the middle of the crown and that of its darkest tenth. What one sees through it, and its wood, is left
    out at noon; in the other lights green is no longer green, and only the sky is."""
    v = np.asarray(Image.open(path).convert("RGB")).astype(np.float32) / 255
    h, w = v.shape[:2]
    q = h / (2 * np.tan(np.radians(FOV / 2))) / away              # dots the tree is high
    v = v[int(h / 2 - q * 0.15):int(h / 2 + q * 0.20), int(w / 2 - q * 0.07):int(w / 2 + q * 0.07)].reshape(-1, 3)
    v = np.where(v <= 0.04045, v / 12.92, ((v + 0.055) / 1.055) ** 2.4)
    v = v[(v[:, 1] > v[:, 0] * 1.05) & (v[:, 1] > v[:, 2] * 1.15)] if green else v[~((v[:, 2] > v[:, 1] * 1.15) & (v[:, 2] > 0.12))]
    light = v @ WEIGHT
    return np.append(v.mean(0), np.sort(light)[:max(len(light) // 10, 1)].mean())


def run(work, engine, keep=False):
    folder = os.path.join(work, "before")
    os.makedirs(folder, exist_ok=True)
    for f in glob.glob(os.path.join(folder, "*.png")):
        os.remove(f)
    kept = json.load(open(KEPT))
    for weather, lights in LIGHTS.items():
        job = dict(to=folder.replace("\\", "/"), lights=lights, away=AWAY, own=OWN if weather == 0 else 0, trees=kept["trees"])
        engine(job, "tree_look.gd", ["--resolution", "1440x1440"], ["--windowed", "--track=" + TRACK, "--free", "--quality=3", "--weather=%d" % weather, "--upscaler=fsr4"])
    return judge(work, keep)


def judge(work, keep=False):
    kept = json.load(open(KEPT))
    seen = {}
    for t in kept["trees"]:
        for what in ["own"] + ["%s_%.1f" % (n, a) for n in NAMES for a in AWAY]:
            f = os.path.join(work, "before", "%s_%s.png" % (t["name"], what))
            if not os.path.exists(f):
                print("FAILED: pictures are missing", f)
                return 1
            seen.setdefault(t["kind"], {}).setdefault(what, []).append(crown(f, OWN if what == "own" else float(what.split("_")[1]), what == "own" or what.startswith("noon")))
    seen = {k: {w: np.mean(v, 0) for w, v in x.items()} for k, x in seen.items()}
    if keep:
        kept["light"] = {k: {w: [round(float(c), 4) for c in v] for w, v in x.items()} for k, x in seen.items()}
        json.dump(kept, open(KEPT, "w"), indent=1)
        return 0
    bad, lines = 0, ["%-13s %-26s %s" % ("tree", "own light   red    blue", "   ".join("%-26s" % (n + " from " + ", ".join("%.1f" % a for a in AWAY)) for n in NAMES))]
    for k, x in seen.items():
        was = {w: np.array(v) for w, v in kept["light"][k].items()}
        o, p = x["own"], was["own"]
        rows = [[(o[:3] @ WEIGHT / (p[:3] @ WEIGHT), LIMITS["own"]), (o[0] / o[1] / (p[0] / p[1]), LIMITS["red"]), (o[2] / o[1] / (p[2] / p[1]), LIMITS["blue"])], []]
        for n in NAMES:
            for a in AWAY:
                v, w = x["%s_%.1f" % (n, a)], was["%s_%.1f" % (n, a)]
                rows[0].append((v[:3] @ WEIGHT / (w[:3] @ WEIGHT), LIMITS[n]))
                rows[1].append((v[3] / w[3], LIMITS["dark"]))
        for name, row in zip((k, "  darkest tenth"), rows):
            cells = []
            for v, most in row:
                miss = abs(v - 1) > most
                bad += miss
                cells.append("%+.2f%s" % (v - 1, "!" if miss else " "))
            lines.append("%-15s %s" % (name, " " * 28 * (len(row) < 12) + "   ".join(cells)))
    lines.append("each against the trees before. %s" % ("ALL WITHIN THE LIMITS" if not bad else "%d OUTSIDE THE LIMITS, marked !" % bad))
    open(os.path.join(work, "before.txt"), "w").write("\n".join(lines) + "\n")
    print("\n".join(lines))
    return 1 if bad else 0
