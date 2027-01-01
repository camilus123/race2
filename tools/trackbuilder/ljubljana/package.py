"""Puts the finished parts into the game: data/tracks/ljubljana with its track.json.

    python -X utf8 tools/trackbuilder/ljubljana/package.py        (last step of build.py)

Everything in track.json comes from here, from the config's "game" block and from the other steps' results:
do not change it by hand."""
from common import *
import json, shutil
import numpy as np
from paint_beside import red_on_drive
from road import config

DEST = os.path.abspath(os.path.join(HERE, "..", "..", "..", "data", "tracks", "ljubljana"))
FILES = ("centerline.json", "terrain_near.r16", "terrain_far.r16", "skyline.bin", "streets.bin", "paint.bin", "wear.png", "kinds.png", "grown.png", "photo_tint.jpg")


def main():
    cfg = config()
    info = json.load(open(os.path.join(OUT, "road.json"), encoding="utf-8"))
    terrain = json.load(open(os.path.join(OUT, "terrain.json")))
    c = json.load(open(os.path.join(OUT, "centerline.json")))
    tubes = json.load(open(os.path.join(OUT, "tubes.json")))
    start, finish = info["start_dist"], info["finish_dist"]
    # Checkpoints by hand (metres of the drive), or a number of them in even steps; never in a tunnel or in its mouth.
    gates = cfg["game"]["checkpoints"]
    if not isinstance(gates, list):
        gates = [round(start + (finish - start) * k / (gates + 1)) for k in range(1, gates + 1)]
    for m in gates:
        if any(q["ours"] and q["from"] - 60 < m < q["to"] + 60 for q in tubes) or not start < m < finish:
            raise SystemExit(f"the checkpoint at {m} m stands in a tunnel or beside the course")
    r = lambda v, k=2: np.round(np.array(v), k).tolist()
    tunnels = []
    for q in tubes:
        t = {k: q[k] for k in ("name", "ours", "shape", "height", "front")}
        t.update({k: q[k] for k in ("from", "to", "axis", "half", "wall") if q.get(k) is not None})
        if not q["ours"]:
            t["line"] = r([(x, z, -y) for (x, y), z in zip(q["line"][::3], q["z"][::3])])
        t["mouths"] = [{"place": r((m["mouth"][0], m["z"][0], -m["mouth"][1])), "way": r((m["way"][0], -m["way"][1]), 4), "half": round(m["half"], 2), "wide": m["wide"], "top": r(m["wall_top"])} for m in q["mouths"]]
        tunnels.append(t)
    # The other carriageway's tubes are only as long as one sees into them. Between their ends runs a floor nobody sees, for the traffic.
    way = next(q for q in json.load(open(os.path.join(DEST, "lanes.json"), encoding="utf-8"))["roads"] if q["name"] == "opposite")
    way = np.column_stack([way["x"], way["y"], way["z"]])
    for name in {t["name"] for t in tunnels if not t["ours"]}:
        a, b = [t for t in tunnels if not t["ours"] and t["name"] == name]
        i, j = sorted(int(np.hypot(way[:, 0] - t["line"][-1][0], way[:, 2] - t["line"][-1][2]).argmin()) for t in (a, b))
        a["floor"] = r(way[max(i - 2, 0):j + 3])            # it begins under the tubes' own floors
    track = {"id": cfg["id"], "name": cfg["name"], "made_by": "tools/trackbuilder/ljubljana/build.py; do not edit by hand",
             "length_m": round(finish - start), "road_width": round(float(np.median(c["width"])), 1), "start_dist": start, "finish_dist": finish,
             "checkpoints": gates,
             "bridges": [[a, b, ""] for a, b, *_ in info["bridges"]],
             "covered": [q for q in info["covered"] if q[2] != "tunnel"], "tunnels": tunnels, "bridge_lamps": json.load(open(os.path.join(OUT, "bridge_lamps.json"))),
             "bridge_guards": json.load(open(os.path.join(OUT, "bridge_guards.json"))),
             "origin": info["origin"], "centerline": "centerline.json", **terrain,
             "streets": {"file": "streets.bin", "paint": "paint.bin", "wear": "wear.png", "kinds": "kinds.png", "grown": "grown.png", "tint": "photo_tint.jpg", "red_rows": red_on_drive()}, "skyline": {"file": "skyline.bin", **cfg.get("skyline", {})},
             "attribution": cfg["attribution"], **{k: v for k, v in cfg["game"].items() if k != "checkpoints"}}
    os.makedirs(DEST, exist_ok=True)
    for f in FILES:
        shutil.copyfile(os.path.join(OUT, f), os.path.join(DEST, f))
    old = os.path.join(DEST, "track.json")
    if os.path.exists(old):                              # what other steps have added stays: buildings, traffic, things beside the road
        had = json.load(open(old, encoding="utf-8"))
        for k in cfg["added_by_others"]:
            if k in had:
                track[k] = had[k]
    json.dump(track, open(old, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
    print(f"  {DEST}: {sum(os.path.getsize(os.path.join(DEST, f)) for f in os.listdir(DEST)) / 1e6:.0f} MB")


if __name__ == "__main__":
    main()
