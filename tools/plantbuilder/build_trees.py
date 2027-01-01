"""Builds the trees in data/trees/ from nothing (and with --set=coast those in data/trees/coast/, with --set=city those in data/trees/city/): grows them, draws their twigs, works out how open every spot is to
the sky, takes the pictures that stand for them far off and compares every level of detail with the full tree.
  python tools/plantbuilder/build_trees.py [--set=coast|city] [--only=twigs,models,far,compare,follow,before] [--engine="<command>"] [--work=<folder>]
`--engine`: how to start the engine, up to and without its arguments; the default is the one get_engine.py fetches.
It must be able to draw (--offscreen is added). Ends with code 1 if a level strays further from the full tree than
LIMITS allows. Needs numpy, scipy and Pillow. See README.md in this folder."""
import json
import os
import shlex
import subprocess
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import trees_grow
import trees_mesh
import trees_twigs

ROOT = os.path.dirname(os.path.dirname(HERE))
OUT = os.path.join(ROOT, "data", "trees")
FADE = 0.12                       # as in shaders/tree_detail.gdshaderinc
SIDES, RISES = 8, [-12, 22, 56]   # as in shaders/tree_far.gdshader
CELL, LARGER = (256, 512), 3
ACROSS, DOWN = 2, 6             # trees in the sheet of pictures: no picture card takes one over 16384 dots high
CUTS = 8                          # of a picture's card, as in scripts/track/tree_models.gd

SPRUCE = dict(kind="spruce", leaf=[1.0, 1.0, 1.0], sky_deep=0.85, dense=0.0, pale=1.0, full_to=0.7, pace=0.9, grow=0.49, picture_from=1.8, starts=[0, 0.95, 1.35], shade=0.26, thin=0.32, thin_far=0.42, edge=0.5, bend=0.14,
              bark=dict(tint=[0.92, 0.84, 0.80], rough=1.0, patches=0.35))
BEECH_BARK = dict(tint=[0.97, 1.0, 1.0], rough=0.25, patches=0.6, streaks=1.0, moss=0.75, foot=0.45)
YOUNG_BEECH = dict(SPRUCE, leaf=[1.44, 1.28, 1.22], sky_deep=0.7, deep_far=0.88, edge=0.41, pale=1.075, kind="beech", thin=1.10, bend=0.127, boughs=0.75, grow=0.5, full_to=0.7, pace=0.9, bark=BEECH_BARK)
TREES = {
    "spruce_full": dict(SPRUCE, bend=0.115, boughs=0.762, leaf=[1.72, 1.63, 1.67], sky_deep=0.6, dense=1.0, deep_far=0.55, pale=1.05, lets=[0.001, -0.183, 0.019, 0.136, 0.006, -0.027], thin=0.30, thin_far=0.61, edge=0.56),
    "spruce_old": dict(SPRUCE, bend=0.080, boughs=0.531, leaf=[0.91, 0.97, 0.92], sky_deep=0.6, dense=1.0, deep_far=0.55, pale=1.02, lets=[0.051, -0.244, 0.026, 0.136, 0.025, 0.008], thin_far=0.58, edge=0.53),
    "spruce_young": dict(SPRUCE, bend=0.122, boughs=0.826, leaf=[0.79, 0.86, 1.02], sky_deep=0.6, dense=1.0, deep_far=0.55, pale=1.06, lets=[0.092, -0.125, -0.102, 0.08, 0.04, -0.085], grow=0.55, thin=0.25, thin_far=0.64, edge=0.58),
    "beech": dict(SPRUCE, bend=0.138, boughs=0.77, leaf=[1.50, 1.31, 1.14], sky_deep=0.8, deep_far=0.87, pale=1.02, lets=[-0.036, -0.186, 0.136, 0.144, -0.055, -0.07], kind="beech", thin=1.16, thin_far=2.20, grow=0.46, full_to=0.7, pace=0.9, bark=BEECH_BARK),
    "beech_tall": dict(SPRUCE, bend=0.139, boughs=0.722, leaf=[1.66, 1.49, 0.99], sky_deep=0.85, deep_far=0.98, edge=0.43, pale=0.97, lets=[-0.011, -0.307, 0.098, 0.23, -0.046, -0.105], kind="beech", thin=1.04, thin_far=2.20, grow=0.52, full_to=0.7, pace=0.9, bark=BEECH_BARK),
    "beech_young": dict(YOUNG_BEECH, lets=[-0.046, -0.169, 0.156, 0.155, -0.027, -0.047], thin_far=1.73, deep_far=0.79),
    "beech_young_b": dict(YOUNG_BEECH, lets=[-0.083, -0.224, 0.192, 0.103, -0.015, 0.013], thin_far=1.87, deep_far=0.77),
    "beech_young_c": dict(YOUNG_BEECH, lets=[-0.075, -0.234, 0.189, 0.234, -0.001, 0.007], thin_far=1.78, deep_far=0.77),
    "larch": dict(SPRUCE, bend=0.132, boughs=0.689, leaf=[0.89, 0.80, 0.74], sky_deep=0.85, deep_far=0.81, kind="larch", lets=[-0.08, -0.161, 0.197, 0.192, -0.043, -0.053], thin=0.75, thin_far=1.98, edge=0.48, shade=0.34),
    "larch_old": dict(SPRUCE, bend=0.074, boughs=0.414, leaf=[1.00, 0.95, 0.99], sky_deep=0.85, deep_far=0.83, pale=1.03, kind="larch", lets=[-0.064, -0.208, 0.178, 0.255, -0.031, -0.065], thin=0.75, thin_far=1.79, edge=0.5, shade=0.34),
    "larch_young": dict(SPRUCE, bend=0.102, boughs=0.632, leaf=[0.81, 0.77, 0.76], sky_deep=0.95, deep_far=0.86, kind="larch", lets=[-0.033, -0.133, 0.135, 0.182, -0.007, -0.059], thin=0.75, thin_far=1.94, edge=0.47, shade=0.34, grow=0.55),
}

# Cormorant Coast's. They are low and up to three times as wide as they are tall, stand in the open and are few: models
# reach further before the pictures take over, and these are half as fine. `wide` in trees.json: how much wider than
# tall one unit of the model is drawn, so that every crown fits into its picture.
OPEN = dict(kind="cypress", dense=0.0, leaf=[0.70, 0.78, 0.62], sky_deep=0.85, pale=1.0, full_to=1.0, pace=0.4, grow=0.425, picture_from=10.0, starts=[0, 1.5, 3.0, 5.5], shade=0.60, thin=0.25, thin_far=0.45, edge=0.5, bend=0.69, boughs=0.10, lets=[0.0] * 6, deep_far=0.9,
            bark=dict(tint=[0.95, 0.90, 0.86], rough=1.0, patches=0.35))
OLD = dict(OPEN, bend=0.60, boughs=0.05, bark=dict(tint=[1.15, 1.10, 1.04], rough=1.0, patches=0.25))
PINE = dict(OPEN, kind="pine", grow=0.45, leaf=[0.50, 0.58, 0.42], bend=1.06, picture_from=9.0, starts=[0, 1.2, 2.4, 5.0], thin=0.30, thin_far=0.6, bark=dict(tint=[0.88, 0.74, 0.66], rough=1.0, patches=0.25))
OAK = dict(OPEN, kind="oak", bend=0.50, boughs=0.07, grow=0.44, leaf=[0.60, 0.68, 0.55], thin=0.32, thin_far=0.6, bark=dict(tint=[0.82, 0.80, 0.77], rough=0.8, patches=0.45))
GUM = dict(OPEN, kind="gum", grow=0.49, leaf=[0.42, 0.47, 0.30], bend=1.36, picture_from=9.0, starts=[0, 1.2, 2.4, 5.0], thin=0.50, thin_far=0.9, bark=dict(tint=[1.35, 1.20, 1.0], rough=0.25, patches=0.2, streaks=0.55, peel=0.85))
COAST = {
    "cypress": dict(OPEN, lets=[0.261, -0.089, -0.03, 0.227, 0.231, -0.028], thin_far=0.60, deep_far=1.11), "cypress_b": dict(OPEN, lets=[0.22, -0.063, -0.056, 0.143, 0.173, -0.01], thin_far=0.58, deep_far=1.14), "cypress_c": dict(OPEN, lets=[0.145, -0.076, 0.2, 0.337, 0.249, -0.041], thin_far=0.34, deep_far=1.17),
    "cypress_old": dict(OLD, lets=[0.26, -0.176, 0.26, 0.271, 0.356, 0.166], thin_far=0.10, deep_far=1.13), "cypress_old_b": dict(OLD, lets=[0.5, 0.129, -0.304, -0.118, 0.398, 0.162], thin_far=0.36, deep_far=1.24),
    "pine": dict(PINE, lets=[0.337, 0.194, -0.238, -0.316, 0.252, 0.214], thin_far=1.00, deep_far=1.15), "pine_b": dict(PINE, lets=[0.316, 0.117, -0.103, -0.209, 0.318, 0.168], thin_far=0.77, deep_far=1.19), "pine_c": dict(PINE, lets=[0.342, 0.172, -0.252, -0.186, 0.307, 0.045], thin_far=0.47, deep_far=1.08),
    "oak": dict(OAK, lets=[0.081, -0.192, 0.199, 0.338, 0.183, 0.0], thin_far=0.77, deep_far=1.21), "oak_b": dict(OAK, lets=[0.013, -0.258, 0.44, 0.5, 0.178, -0.019], thin_far=0.81, deep_far=1.25), "oak_c": dict(OAK, lets=[0.13, -0.098, 0.154, 0.258, 0.168, 0.011], thin_far=0.74, deep_far=1.26),
    "gum": dict(GUM, lets=[0.135, -0.095, 0.063, 0.228, 0.162, 0.107], thin_far=1.00, deep_far=1.47), "gum_b": dict(GUM, lets=[0.489, 0.223, -0.272, -0.195, 0.334, 0.221], thin_far=1.00, deep_far=1.38), "gum_c": dict(GUM, lets=[0.279, 0.136, 0.122, -0.019, 0.24, 0.149], thin_far=1.00, deep_far=1.34),
    "pine_young": dict(PINE, bend=0.60, boughs=0.08, lets=[0.363, 0.4, -0.219, -0.412, 0.302, 0.159], thin_far=0.77, deep_far=1.13),
}

# A Central European city's, see city_grow.py. Street trees stay models a little longer than those of a forest.
LEAFY = dict(SPRUCE, kind="lime", leaf=[1.45, 1.32, 1.10], sky_deep=0.8, deep_far=0.87, pale=1.0, lets=[-0.036, -0.186, 0.136, 0.144, -0.055, -0.07], thin=1.05, thin_far=2.0, grow=0.47, full_to=0.8, pace=0.5, picture_from=5.0, starts=[0, 1.0, 1.6, 2.8], bend=0.10, boughs=0.60,
             bark=dict(tint=[0.86, 0.84, 0.80], rough=0.9, patches=0.35, moss=0.35, foot=0.35))
WOODS = dict(picture_from=3.2, pace=0.75, starts=[0, 0.95, 1.5, 2.3])        # those of its woods: they are many and tall
CITY = {
    "lime": dict(LEAFY), "lime_b": dict(LEAFY),
    "plane": dict(LEAFY, kind="plane", leaf=[1.35, 1.22, 1.05], bark=dict(tint=[2.35, 2.3, 2.05], rough=0.12, patches=0.7, peel=0.3, open=0.55, foot=0.3)),
    "chestnut": dict(LEAFY, kind="chestnut", leaf=[1.35, 1.25, 1.05], thin=0.85, thin_far=1.6),
    "maple": dict(LEAFY, kind="maple", leaf=[1.45, 1.30, 1.05]),
    "birch": dict(LEAFY, kind="birch", leaf=[1.10, 1.02, 0.85], bend=0.17, boughs=0.9, shade=0.34, edge=0.45, bark=dict(tint=[2.1, 2.1, 2.05], rough=0.2, patches=0.9, streaks=0.4, foot=0.3)),
    "column": dict(LEAFY, kind="column", bend=0.13, boughs=0.4), "young": dict(LEAFY, kind="young", bend=0.13, picture_from=5.0, starts=[0, 1.1, 1.8, 3.0]),
    "shrub": dict(LEAFY, kind="shrub", leaf=[1.05, 0.98, 0.80], bend=0.12),
    "wood": dict(TREES["beech"], kind="wood", **WOODS), "spruce_full": dict(TREES["spruce_full"], **WOODS), "spruce_old": dict(TREES["spruce_old"], **WOODS),
}

PLAIN = ("kind", "full_to", "pace", "grow", "picture_from", "thin", "thin_far", "pale", "edge", "leaf", "sky_deep", "deep_far", "lets", "bend", "boughs", "bark", "dense")


def flag(name, default=""):
    for a in sys.argv[1:]:
        if a.startswith("--" + name + "="):
            return a.split("=", 1)[1]
    return default


WORK = flag("work", os.path.join(ROOT, "build", "trees" + flag("set")))
SET = flag("set")
GROWN, CELLS, HEAD = trees_grow.all_trees, trees_twigs.CELLS, {}
if SET == "coast":
    import coast_grow
    import coast_twigs
    TREES, GROWN, CELLS = COAST, coast_grow.all_trees, coast_twigs.CELLS
    OUT = os.path.join(OUT, "coast")
    CELL, LARGER, ACROSS, DOWN = (128, 256), 4, 2, 8
    HEAD = dict(
        deep_turn=True,           # the pictures turn with the viewer by the depth they hold, and share the screen for longer
        shade_to=3.2,             # heights away to which twigs throw the shadow; without it as in tree_models.gd
        sway=dict(haste=3.2, rock=0.64, needles=9.0, metres=1))       # as the trees moved that stood there before, large or small
if SET == "city":
    import city_grow
    import city_twigs
    TREES, GROWN, CELLS = CITY, city_grow.all_trees, city_twigs.CELLS
    OUT = os.path.join(OUT, "city")
    HEAD = dict(deep_turn=True)
    CELL, LARGER = (192, 384), 4          # even, for the pictures of broad trees
ENGINE = flag("engine", '"' + os.path.join(ROOT, ".tools", "concept-engine", "editor", "godot.windows.editor.x86_64.console.exe") + '"')


def engine(job, tool="tree_pictures.gd", more=[], game=[]):
    job["set"] = SET
    path = os.path.join(WORK, "job.json").replace("\\", "/")
    json.dump(job, open(path, "w"))
    cmd = [c.strip('"') for c in shlex.split(ENGINE, posix=False)] + ["--path", ROOT.replace("\\", "/"), "--offscreen", "--audio-driver", "Dummy"] + more + ["-s", "res://tools/plantbuilder/" + tool, "--"] + game + ["--job=" + path]
    if "{project}" in ENGINE:       # a wrapper that starts the engine itself: <command> {project} <time limit>
        cmd = [c.strip('"').replace("{project}", ROOT.replace("\\", "/")) for c in shlex.split(ENGINE, posix=False)] + cmd[cmd.index("--offscreen"):]
    code = subprocess.run(cmd).returncode
    if code:
        sys.exit("the engine ended with code %d" % code)


def smaller(img, cells, coverage=True, facing=False):
    """A picture with all its smaller copies. In each cell just as much stays solid as in the full picture, or thin
    twigs would vanish with distance; facings are averaged as directions, and their length (openness) on its own."""
    v = img.astype(np.float32) / 255.0
    h, w = v.shape[:2]
    out = [img.tobytes()]
    ch, cw = h // cells[1], w // cells[0]
    def cut(a):
        y, x = a.shape[0] // cells[1], a.shape[1] // cells[0]
        return a.reshape(cells[1], y, cells[0], x).swapaxes(1, 2).reshape(cells[0] * cells[1], y * x)
    if coverage:
        want = (cut(v[..., 3]) > 0.5).mean(1)
        rgb = np.where(v[..., :3] <= 0.04045, v[..., :3] / 12.92, ((v[..., :3] + 0.055) / 1.055) ** 2.4)
        v = np.dstack([rgb, v[..., 3]])
    if facing:
        n = v[..., :3] * 2 - 1
        l = np.linalg.norm(n, axis=-1, keepdims=True)
        v = np.dstack([n / np.maximum(l, 1e-4), l, v[..., 3:]])
    last = np.ones(cells[0] * cells[1])
    while h > 1 or w > 1:
        nh, nw = max(h // 2, 1), max(w // 2, 1)
        v = v[:nh * (h // nh)].reshape(nh, h // nh, w, -1).mean(1)
        v = v[:, :nw * (w // nw)].reshape(nh, nw, w // nw, -1).mean(2)
        h, w = nh, nw
        s = v
        if coverage:
            if h >= cells[1] * 4 and w >= cells[0] * 4:
                a = np.sort(cut(v[..., 3]), axis=1)
                m = a.shape[1]
                k = np.clip(np.round(m * (1 - want)).astype(int), 0, m - 1)
                edge = a[np.arange(len(a)), k]
                last = np.where(want > 0.001, 0.5 / np.clip(edge, 0.08, 1.0), 1.0)
            if h >= cells[1] and w >= cells[0]:
                grid = last.reshape(cells[1], cells[0])[np.arange(h) * cells[1] // h][:, np.arange(w) * cells[0] // w]
            else:
                grid = np.full((h, w), last.mean())
            c = trees_twigs.srgb(v[..., :3])
            s = np.dstack([c, np.clip(v[..., 3] * grid, 0, 1)])
        elif facing:
            n = v[..., :3] / np.maximum(np.linalg.norm(v[..., :3], axis=-1, keepdims=True), 1e-4) * v[..., 3:4]
            s = np.dstack([n * 0.5 + 0.5, v[..., 4:]])
        out.append((np.clip(s, 0, 1) * 255 + 0.5).astype(np.uint8).tobytes())
    return b"".join(out)


def pack(pictures):
    """[(8 bit picture, cells, name, coverage, facing)] to data/trees/<name>.dds"""
    files = []
    for img, cells, name, coverage, facing in pictures:
        raw = os.path.join(WORK, name + ".raw").replace("\\", "/")
        open(raw, "wb").write(smaller(img, cells, coverage, facing))
        files.append(dict(raw=raw, w=img.shape[1], h=img.shape[0], to=os.path.join(OUT, name + ".dds").replace("\\", "/")))
    engine(dict(do="pack", files=files))


def twigs():
    colour, relief = trees_twigs.sheets(CELLS)
    Image.fromarray(colour).save(os.path.join(WORK, "twigs.png"))
    rows = colour.shape[0] // trees_twigs.CELL
    half = np.asarray(Image.fromarray(relief).resize((relief.shape[1] // 2, relief.shape[0] // 2), Image.BOX))
    pack([(colour, (trees_twigs.COLUMNS, rows), "twigs", True, False), (half, (trees_twigs.COLUMNS, rows), "twigs_relief", False, False)])


def crown(kind, bare, y):
    """How wide a tree may be at a height, all in heights of the tree: as crown() in scripts/track/forest.gd, which
    keeps the road clear by it."""
    if kind == "beech":
        return 0.27 if y > 0.24 else 0.19
    if kind == "larch":
        foot = 0.10 if bare else 0.16
        return 0.215 * (1 - max(y - foot, 0) / (1 - foot)) ** 0.72 + 0.02 if y >= foot else 0.02
    foot = 0.12 if bare else 0.03
    return 0.200 * (1 - max(y - foot, 0) / (1 - foot)) ** 0.72 + 0.02 if y >= foot else 0.02 if bare else 0.22


def models():
    crop = trees_mesh.crops(np.asarray(Image.open(os.path.join(WORK, "twigs.png"))), trees_twigs.COLUMNS)
    listed = []
    before = os.path.join(OUT, "trees.json")
    known = {e["name"]: e.get("outline") for e in json.load(open(before))["trees"]} if os.path.exists(before) else {}
    for row, t in enumerate(GROWN()):
        q = TREES[t.name]
        leaves, bark, _ = trees_mesh.build(t, crop, trees_twigs.COLUMNS)
        trees_mesh.write_glb(os.path.join(OUT, t.name + ".glb"), t.name, [leaves, bark])
        if t.wide != 1.0:
            q = dict(q, wide=round(float(t.wide), 4), broad=bool(t.wide > 1.6))
        meshes = levels(q, leaves, bark)
        shade = dict(keep=q["shade"], leaves=left(leaves, q["shade"]), bark=left(bark, -0.5))       # of the wood only the trunk: the leaves hide the shadow of the rest
        e = dict(name=t.name, file=t.name + ".glb", row=row, height_m=t.height, meshes=meshes, shade=shade,
                 widest=[round(w, 4) for w in trees_mesh.widest([leaves, bark])])
        over = (0, 0) if SET else max((w - crown(q["kind"], t.name in ("spruce_old", "larch_old"), (k + 1) / len(e["widest"])), k) for k, w in enumerate(e["widest"]))
        if over[0] > 0.012:
            sys.exit("%s is %.3f of its height wider than crown() in forest.gd allows, at %.2f of its height" % (t.name, over[0], over[1] / len(e["widest"])))
        e.update({k: q[k] for k in PLAIN + ("wide", "broad") if k in q})
        if hasattr(t, "trunk_off"):
            e["trunk_off"] = t.trunk_off
        if known.get(t.name):          # from the pictures, which come later
            e["outline"] = known[t.name]
        listed.append(e)
        print(t.name, [(m["starts"], m["leaves"] + m["bark"]) for m in meshes], "shade", e["shade"]["leaves"] + e["shade"]["bark"])
    head = dict(comment="Made by tools/plantbuilder/build_trees.py. What each entry means: scripts/track/tree_models.gd", sheet=[ACROSS, DOWN])
    json.dump(dict(head, **HEAD, trees=listed), open(os.path.join(OUT, "trees.json"), "w"), indent=1)


def left(part, keep):
    """How many triangles of a part are there with that share of its twigs."""
    return int((part["rank"][part["tri"][:, 0]] < keep * (1 + FADE)).sum())


def levels(q, leaves, bark):
    """The meshes of a tree: at which distance each starts, and with how much of the tree."""
    keep = lambda away: min(1.0, (q["full_to"] / max(away, 0.01)) ** q["pace"])
    return [dict(starts=s, leaves=left(leaves, keep(s * 0.97)), bark=left(bark, keep(s * 0.97))) for s in q["starts"]]


def values():
    """Only those of TREES that the game reads as they are, and where levels change, for trees that are there already."""
    path = os.path.join(OUT, "trees.json")
    d = json.load(open(path))
    for e in d["trees"]:
        e.update({k: TREES[e["name"]][k] for k in PLAIN if k in TREES[e["name"]]})
        e["meshes"] = levels(TREES[e["name"]], *trees_mesh.ranks(os.path.join(OUT, e["file"])))
    d = dict({k: d[k] for k in ("comment", "sheet")}, **HEAD, trees=d["trees"])
    json.dump(d, open(path, "w"), indent=1)


def outlines(colour, listed):
    """How wide the pictures' cards have to be at each cut, so that little that is empty gets drawn: for each tree and
    each height of the camera the half width, as a share of the whole card, at the cuts from the foot up."""
    w, h = CELL
    for t in listed:
        t["outline"] = []
        left = t["row"] // DOWN * SIDES * w
        for r in range(3):
            y = (t["row"] % DOWN * 3 + r) * h
            a = colour[y:y + h, left:left + SIDES * w, 3]
            if t.get("broad"):       # four beside each other in two rows, each twice as wide and half as high
                a = np.concatenate([a[:h // 2], a[h // 2:]], 1).repeat(2, 0)
                a = np.maximum(a[:, ::2], a[:, 1::2])
            a = a.reshape(h, SIDES, w).max(1) > 40
            off = np.abs(np.arange(w) + 0.5 - w / 2) / (w / 2)
            half = np.where(a, off[None], 0).max(1)[::-1]          # from the foot up
            half = np.array([half[max(k - 6, 0):k + 7].max() for k in range(h)])
            at = np.linspace(0, h - 1, CUTS + 1)
            wide = np.zeros(CUTS + 1)
            # The least widths whose straight lines leave nothing out.
            for step in range(400):
                miss = half - np.interp(np.arange(h), at, wide)
                k = int(miss.argmax())
                if miss[k] <= 0.002:
                    break
                i = min(int(k / (h - 1) * CUTS), CUTS - 1)
                f = k / (h - 1) * CUTS - i
                wide[i] += miss[k] * (1 - f) / ((1 - f) ** 2 + f * f)
                wide[i + 1] += miss[k] * f / ((1 - f) ** 2 + f * f)
            t["outline"].append([round(float(min(v + 0.03, 1.0)) if v > 0 else 0.0, 3) for v in wide])
        print(t["name"], "filled", round(float((colour[(t["row"] % DOWN * 3 + 1) * h:(t["row"] % DOWN * 3 + 2) * h, left:left + SIDES * w, 3] > 127).mean()), 2), "of the card, now", round(float(np.mean(t["outline"][1])), 2))
    path = os.path.join(OUT, "trees.json")
    d = json.load(open(path))
    for e, t in zip(d["trees"], listed):
        e["outline"] = t["outline"]
    json.dump(d, open(path, "w"), indent=1)


def far():
    listed = json.load(open(os.path.join(OUT, "trees.json")))["trees"]
    folder = os.path.join(WORK, "far")
    os.makedirs(folder, exist_ok=True)
    engine(dict(do="picture", to=folder.replace("\\", "/"), sides=SIDES, rises=RISES, cell=CELL, larger=LARGER))
    w, h = CELL
    if len(listed) > ACROSS * DOWN:
        sys.exit("the sheet of pictures has room for %d trees" % (ACROSS * DOWN))
    colour = np.zeros((DOWN * 3 * h, ACROSS * SIDES * w, 4), np.uint8)
    relief = np.zeros((DOWN * 3 * h // 2, ACROSS * SIDES * w // 2, 4), np.uint8)
    from scipy.ndimage import distance_transform_edt
    for t in listed:
        broad = t.get("broad", False)
        for r in range(3):
            for k in range(SIDES):
                p = [np.asarray(Image.open(os.path.join(folder, "%s_%d_%d_%d.png" % (t["name"], s, r, k)))).astype(np.float32) / 255 for s in range(3)]
                a = p[0][..., 3]
                solid = a > 0.5
                near = distance_transform_edt(~solid, return_distances=False, return_indices=True)     # clear spots take what is next to them
                c = (p[0][..., :3] ** 2.2)[near[0], near[1]]
                n = p[1][..., :3][near[0], near[1]] * 2 - 1
                n /= np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-4)
                deep, sky = p[2][..., 0][near[0], near[1]], np.maximum(p[2][..., 1][near[0], near[1]], 0.06)
                def down(v, f, weight):       # to pictures of the size they have in the sheet, or half that
                    fx, fy = (f // 2, f * 2) if broad else (f, f)
                    s = (v.shape[0] // fy, fy, v.shape[1] // fx, fx, -1)
                    ww = weight.reshape(s).mean((1, 3))
                    return (v.reshape(s) * weight.reshape(s)).mean((1, 3)) / np.maximum(ww, 1e-6)
                weight = solid + 1e-3
                y, x = (t["row"] % DOWN * 3 + r) * h, (t["row"] // DOWN * SIDES + k) * w
                ph, pw = h, w
                if broad:
                    ph, pw = h // 2, w * 2
                    y, x = y + k // 4 * ph, t["row"] // DOWN * SIDES * w + k % 4 * pw
                cov = down(solid.astype(np.float32), LARGER, np.ones(solid.shape))[..., 0]
                colour[y:y + ph, x:x + pw] = np.clip(np.dstack([trees_twigs.srgb(down(c, LARGER, weight)), cov]) * 255 + 0.5, 0, 255)
                n = down(n, LARGER * 2, weight)
                n = n / np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-4) * down(sky, LARGER * 2, weight)
                relief[y // 2:(y + ph) // 2, x // 2:(x + pw) // 2] = np.clip(np.dstack([n * 0.5 + 0.5, down(deep, LARGER * 2, weight)]) * 255 + 0.5, 0, 255)
    outlines(colour, listed)
    Image.fromarray(colour).save(os.path.join(WORK, "far.png"))
    Image.fromarray(relief).save(os.path.join(WORK, "far_relief.png"))
    cells = (ACROSS * SIDES, DOWN * 3)
    pack([(colour, cells, "far", True, False), (relief, cells, "far_relief", False, True)])


if __name__ == "__main__":
    os.makedirs(WORK, exist_ok=True)
    os.makedirs(OUT, exist_ok=True)
    steps = flag("only", "twigs,models,far,compare,follow,before").split(",")
    failed = 0
    if "twigs" in steps:
        twigs()
    if "models" in steps:
        models()
    if "values" in steps:
        values()
    if "far" in steps:
        if not os.path.exists(os.path.join(OUT, "far.dds")):      # the tool that takes the pictures loads the old ones first
            blank = np.zeros((4, 4, 4), np.uint8)
            pack([(blank, (1, 1), "far", False, False), (blank, (1, 1), "far_relief", False, False)])
        far()
    if "compare" in steps:
        import trees_compare
        failed = trees_compare.run(WORK, OUT, engine)
    if "follow" in steps:
        import trees_follow
        trees_follow.use(SET)
        failed = trees_follow.run(WORK, engine) or failed
    if "before" in steps:
        import trees_before
        trees_before.use(SET)
        failed = trees_before.run(WORK, engine, flag("keep") == "yes") or failed
    sys.exit(failed)
