"""Follows every tree from near to far, drawn as the game draws it with the shadows it has there, and compares it with
how it looked near by. This finds what comparing two levels at one distance cannot: a tree that changes on the way.
Called by build_trees.py."""
import glob
import json
import os
import re
from concurrent.futures import ProcessPoolExecutor

import numpy as np
from PIL import Image

STEP = 1.03
# As the game has them on the lowest and on the highest preset (scripts/core/save.gd, track_world.gd, forest.gd).
SETTINGS = [
    dict(name="ultra", plants=3, twig_shadows=True, msaa=2, shadows_to=800.0, splits=2, shadow_size=8192, **{"from": 1.0, "to": 3.3}),
    dict(name="medium", plants=1, twig_shadows=True, msaa=1, shadows_to=400.0, splits=2, shadow_size=4096, **{"from": 1.0, "to": 3.3}),
    dict(name="low", plants=0, twig_shadows=False, msaa=0, shadows_to=220.0, splits=1, shadow_size=2048, **{"from": 1.2, "to": 3.3}),
]
# round: from where the viewer stands to where the light comes from
LIGHTS = [
    dict(name="front", high=60, round=0.1, sun=2.4, sky=0.55, lamp=0),        # the sun behind the viewer, at noon and later
    dict(name="afternoon", high=38, round=0.3, sun=2.3, sky=0.5, lamp=0),
    dict(name="noon", high=60, round=0.9, sun=2.2, sky=0.55, lamp=0),
    dict(name="low", high=12, round=1.2, sun=1.6, sky=0.35, lamp=0),
    dict(name="slant", high=37, round=2.0, sun=2.2, sky=0.55, lamp=0),
    dict(name="against", high=25, round=2.7, sun=2.0, sky=0.45, lamp=0),
    dict(name="overcast", high=50, round=0.9, sun=0.35, sky=1.1, lamp=0),
    dict(name="headlights", high=50, round=0.9, sun=0, sky=0.02, lamp=3.0),
]
# What may be seen of a tree that is driven past. All against the first picture.
#   brightness: what an eye notices between two looks. brightness_coarse: below the highest preset, where a tree near by
#   has fewer twigs. low_against: on the lowest one with the sun ahead or beside, where trees shade themselves at any
#   distance. Not every tree meets these in every light: which ones do not is what this prints.
#   coverage_coarse: there some beeches get thinner, evenly over 40 m.
#   step: from one picture to the next, which is 3 in 100 further away, a metre or less.
#   shadow_least: a change that takes less than this share of the ground's light is none. With a low sun only the trunk's
#   shadow lies where the test looks, and a fifth of that is nothing one sees.
LIMITS = dict(brightness=0.10, brightness_coarse=0.16, low_against=0.25, brightness_step=0.03, contrast_left=0.58, contrast_step=0.12, coverage=0.12, coverage_coarse=0.17, coverage_step=0.03, shadow=0.15, shadow_step=0.06,
              shadow_least=0.04)
FROM = 1.2                        # heights away: where watching starts


def use(which):
    """Another set of trees: those of the coast are wide and stay models for longer."""
    global FROM, STEP
    if which == "coast":
        FROM, STEP = 1.7, 1.045
        for s in SETTINGS:
            s.update({"from": 1.6, "to": 7.0})


LINES = 240                       # all pictures are brought to a tree of about this height


def linear(v):
    return np.where(v <= 0.04045, v / 12.92, ((v + 0.055) / 1.055) ** 2.4)


def tree(path):
    v = np.asarray(Image.open(path)).astype(np.float32) / 255
    a = v[..., 3]
    y = (linear(v[..., :3]) @ np.array([0.21, 0.72, 0.07])) * (a > 0)
    size = (int(LINES * v.shape[1] / v.shape[0]), LINES)
    small = [np.asarray(Image.fromarray(x.astype(np.float32)).resize(size, Image.BOX)) for x in (y, a)]
    solid = small[1] > 0.7
    light = small[0][solid] / small[1][solid]
    return small[0].sum() / max(small[1].sum(), 1e-6), light.std() / max(light.mean(), 1e-6), a.mean()


def grounds(paths):
    """How much light the tree takes from the ground round its foot, where the camera saw it every time."""
    v = np.stack([np.asarray(Image.open(p)).astype(np.float32) / 255 for p in paths])
    seen = (v[..., 3] > 0.5).all(0)
    y = linear(v[..., 1])[:, seen]
    return 1 - y.mean(1) / np.percentile(y, 99)


def run(work, engine):
    folder = os.path.join(work, "follow")
    os.makedirs(folder, exist_ok=True)
    for f in glob.glob(os.path.join(folder, "*.png")):
        os.remove(f)
    engine(dict(do="follow", to=folder.replace("\\", "/"), settings=SETTINGS, lights=LIGHTS, step=STEP))
    return judge(work)


def judge(work):
    found = {}
    files = glob.glob(os.path.join(work, "follow", "*_tree.png"))
    with ProcessPoolExecutor(8) as pool:
        seen = list(pool.map(tree, files, chunksize=16))
    for f, s in zip(files, seen):
        m = re.match(r"([a-z]+)_(\w+)_([a-z]+)_(\d+)_tree\.png", os.path.basename(f))
        found.setdefault((m[1], m[2], m[3]), []).append((int(m[4]) / 1000,) + s + (f.replace("_tree.png", "_ground.png"),))
    lines = ["%-6s %-13s %-11s %-19s %-19s %-19s %-19s" % ("", "tree", "light", "brightness  step", "contrast left step", "coverage    step", "ground shadow step")]
    bad, curves = 0, {}
    want = len(SETTINGS) * len(LIGHTS) * len({k[1] for k in found})
    if not found or len(found) != want or min(len(v) for v in found.values()) < 30:
        print("FAILED: pictures are missing")
        return 1
    for key, rows in sorted(found.items()):
        rows = sorted(rows)
        dark = grounds([r[4] for r in rows]) if os.path.exists(rows[0][4]) else [np.nan] * len(rows)
        v = np.array([r[:4] + (g,) for r, g in zip(rows, dark)])
        first = v[0]
        curves[" ".join(key)] = v.round(4).tolist()
        r = v / first
        w = r[v[:, 0] >= FROM]
        cells = []
        for k, name in ((1, "brightness"), (2, "contrast"), (3, "coverage"), (4, "shadow")):
            if np.isnan(first[k]):
                cells.append("")
                continue
            step = np.diff(w[:, k]) / w[:-1, k]
            step = step[np.abs(step).argmax()] if name != "contrast" else step.min()
            if name == "contrast":
                far, miss = w[:, k].min(), w[:, k].min() < LIMITS["contrast_left"] or step < -LIMITS["contrast_step"]
                cells.append("%.2f     %+.3f%s" % (far, step, "!" if miss else ""))
            else:
                far = w[np.abs(w[:, k] - 1).argmax(), k] - 1
                most = name if name != "brightness" or key[0] == "ultra" else "low_against" if key[0] == "low" and key[2] in ("against", "slant") else "brightness_coarse"
                if name == "coverage" and key[0] != "ultra":
                    most = "coverage_coarse"
                miss = abs(far) > LIMITS[most] or abs(step) > LIMITS[name + "_step"]
                if name == "shadow" and abs(far) * first[k] < LIMITS["shadow_least"]:
                    miss = False
                cells.append("%+.3f    %+.3f%s" % (far, step, "!" if miss else ""))
            bad += miss
        lines.append("%-6s %-13s %-11s %-19s %-19s %-19s %-19s" % (key + tuple(cells)))
    lines.append("each against the tree near by: the furthest it strays between %.1f and %.1f heights, and the largest step for 3 %% of distance. %s" % (FROM, SETTINGS[0]["to"], "ALL WITHIN THE LIMITS" if not bad else "%d OUTSIDE THE LIMITS, marked !" % bad))
    open(os.path.join(work, "follow.txt"), "w").write("\n".join(lines) + "\n")
    json.dump(curves, open(os.path.join(work, "follow.json"), "w"))
    print("\n".join(lines))
    sheet(work, sorted(found))
    return 1 if bad else 0


def sheet(work, keys):
    """To look at: each tree at eight distances, all brought to one size."""
    for setting in sorted({k[0] for k in keys}):
        rows = []
        for key in keys:
            if key[0] != setting or key[2] in ("overcast", "low"):
                continue
            files = sorted(glob.glob(os.path.join(work, "follow", "_".join(key) + "_*_tree.png")), key=lambda f: int(f.split("_")[-2]))
            row = Image.new("RGB", (8 * 190, 380), (120, 145, 180))
            for i, k in enumerate(np.linspace(0, len(files) - 1, 8).astype(int)):
                im = Image.open(files[k])
                im = im.resize((int(380 * im.width / im.height), 380), Image.BOX)
                row.paste(im, (i * 190 + 95 - im.width // 2, 0), im)
            rows.append(row)
        out = Image.new("RGB", (rows[0].width, 380 * len(rows)))
        for i, r in enumerate(rows):
            out.paste(r, (0, i * 380))
        out.save(os.path.join(work, "follow_%s.png" % setting))
