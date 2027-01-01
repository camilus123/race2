"""The raised strips between the two directions of Zaloska, Tivolska and Celovska, measured on the aerial photo: median.json.

    python -X utf8 tools/trackbuilder/ljubljana/measure_median.py [--check <picture.jpg>]        (after road.py)

READ holds what was read by eye off the photo straightened along the drive: a piece on each line, from and to in metres
of the drive, g grass, r a small refuge between a crossing and a junction or p an island paved with concrete, then metre, right and left edge of the
grass in metres LEFT of the drive's middle. Each edge is then put on the steepest change of brightness within 45 cm,
averaged along 6 m. The kerb stands outside these edges. build_streets.py lays the strip, build_things.py puts lamps and
signs into it, build_lanes.py hands its place on to the traffic. Processor only, half a minute."""
from common import *
import json, sys
import numpy as np
from scipy.ndimage import gaussian_filter, gaussian_filter1d, median_filter
from build_lanes import Line, Photo

READ = """
6197 6359 g | 6197 3.6 7.5,6200 3.5 7.6,6220 3.4 7.5,6240 3.35 7.4,6260 3.4 7.5,6275 3.4 7,6290 3.3 5.9,6300 3.25 5.2,6310 3.2 4.85,6340 3.2 4.8,6359 3.2 5
6362 6376.5 g | 6362 3.2 5.4,6365 3.2 5.8,6370 3.2 6.3,6373 3.2 5.3,6376.5 3.2 3.6
6388.5 6397.5 g | 6388.5 3.2 3.5,6391 3.2 4.1,6393 3.2 4.4,6397.5 3.2 4.4
6406.5 6672 g | 6407 3.2 4.3,6433 3.1 4.3,6440 3 4.9,6450 2.95 6.3,6460 2.9 7.2,6470 2.9 7.4,6480 2.9 7,6487 2.95 6.5,6500 3 5,6510 3.1 4.1,6520 3.1 3.9,6560 3.1 3.9,6590 3.25 4,6600 3.4 4.1,6620 3.9 4.7,6630 4.3 5,6640 4.7 5.4,6650 4.8 5.5,6672 4.8 5.4
6681.5 6684.5 r | 6681.5 4.7 5.4,6684.5 4.8 5.3
6713 6717 r | 6713 3.5 4,6717 3.3 4.4
6726 7083 g | 6726 3.4 4.5,6740 3.3 4.3,6755 3.3 4,6775 3.3 4,6780 3.35 4.3,6790 3.4 4.8,6800 3.4 4.85,6850 3.3 4.7,6900 3.3 4.7,6950 3.3 4.6,7000 3.2 4.6,7010 3.3 4.6,7020 3.5 4.8,7030 3.9 5.1,7040 4.5 5.4,7060 4.8 5.5,7083 5 5.9
7092.5 7095.5 r | 7092.5 5.3 6.4,7095.5 5.4 6.2
7129.5 7134 r | 7129.5 3.6 4.1,7134 3.5 4.5
7142 7503.5 g | 7142 3.5 4.4,7160 3.3 4.3,7190 3.2 4.2,7205 3.3 4.5,7260 3 4.1,7300 3.2 4.3,7400 3.2 4.4,7420 3.1 4.4,7440 3.5 4.6,7455 4.4 5.3,7470 5.1 5.9,7503.5 5.2 6
7512 7515.5 r | 7512 5.2 6.2,7515.5 5.3 6.1
7548 7552.5 r | 7548 3.7 4.3,7552.5 3.6 4.7
7560.5 7939 g | 7560.5 3.8 4.9,7580 3.5 4.6,7600 3.3 4.2,7607 3.4 4.2,7615 3.4 4.6,7650 3.2 4.4,7730 3.1 4.2,7780 3.1 4.2,7820 3.2 4.4,7860 3.6 4.8,7890 4.4 5.3,7930 5.2 5.9,7939 5.3 6
7947 7953 r | 7947 5.5 6.4,7953 5.6 6.3
7983.5 7988 r | 7983.5 3.6 4.1,7988 3.5 4.4
7998 8367.5 g | 7998 3.6 4.3,8030 3.6 4.2,8045 3.3 4.2,8055 3.5 4.6,8070 3.3 4.5,8200 3.3 4.5,8270 3.2 4.4,8290 3.4 4.5,8300 3.9 5.1,8310 4.3 6,8320 4.9 6.4,8330 5.2 6.1,8345 5.1 5.9,8367.5 5.4 6.1
8377 8380.5 r | 8377 5.5 6.5,8380.5 5.6 6.3
8405.5 8409.5 r | 8405.5 3.6 4,8409.5 3.4 4.4
8419 8696.5 g | 8419 3.65 4.05,8440 3.75 4.2,8450 3.6 4.4,8465 3.6 5.2,8475 3.5 5.4,8490 3.5 5,8510 3.4 4.6,8540 3.4 4.5,8560 3.5 4.7,8580 3.7 5.1,8600 3.4 5.3,8620 2.9 5.4,8630 2.8 5.4,8640 3.1 5.5,8650 4.6 5.7,8655 5.1 5.9,8690 5.6 6.2,8694 5.9 6.7,8696.5 6.1 7
12813 13036.5 g | 12813 4.1 5.2,12818 4.1 5.3,12835 4.3 5.4,12845 4.6 5.6,12855 4.9 5.9,12870 5.6 6.7,12905 5.95 6.75,12930 5.9 6.8,12960 5.85 6.7,12985 5.7 6.5,12990 5.75 6.75,13000 5.65 7.2,13010 5.6 7.7,13020 5.5 8,13036.5 5.35 8
13044 13167.5 g | 13044 5.4 8,13050 5.55 8.2,13060 5.8 8.3,13070 5.9 8.4,13090 6 8.4,13105 5.9 8.3,13118 6.2 8,13130 6.3 8.2,13140 6.5 8.5,13150 6.7 9.1,13160 6.75 10.1,13167.5 7.2 10.9
13196.5 13245 g | 13196.5 5.1 5.9,13200 4.4 5.3,13205 4.3 5.1,13215 4.5 5.2,13225 4.7 5.8,13235 5.1 6.05,13245 5.2 6.1
13245.4 13248 p | 13245.4 5.2 5.9,13248 5.1 5.8
14626.5 15014.5 g | 14626.5 4 4.55,14752 4 4.6,14770 3.9 5.5,14780 3.8 6.1,14790 3.75 6.7,14800 3.7 7,14810 3.7 7.2,15014.5 3.8 7.3
15021 15243 g | 15021 3.9 7.3,15243 4 7.35
15251 15299 g | 15251 4.05 7.35,15260 4.05 7.3,15285 4.3 7.15,15290 4.8 7.15,15295 5.2 7.1,15299 5.9 7.1
15299.4 15404 p | 15299.4 6.2 7.1,15305 6.35 7.15,15335 6.3 7.15,15345 6.1 7.1,15365 6.15 6.8,15404 6.3 7
15415.5 15422 p | 15415.5 6.5 7.3,15419 6.45 7.15,15422 6.55 6.75
15443 15447 p | 15443 5.1 5.55,15447 4.1 4.8
15457 15745.9 g | 15457 4.1 4.7,15490 3.95 4.6,15535 3.95 5.35,15545 3.95 5.85,15555 3.95 6.35,15565 3.95 6.85,15575 3.95 7.2,15585 3.95 7.45,15692 4 7.85,15715 4.3 7.9,15730 4.65 8,15740 5.3 7.9,15745.9 6.05 7.85
15746.3 15805.3 p | 15746.3 6.2 7.75,15755 6.5 7.75,15765 7 7.75,15785 7.1 7.75,15805.3 7.2 7.75
15812 15814.3 p | 15812 7.2 7.9,15814.3 7.2 7.9
15838.5 15842 p | 15838.5 4.8 5.1,15842 4.8 5.4
15849 15954.5 p | 15849 4.6 5.4,15880 4.6 5.35,15905 4.35 5.1,15920 4.3 5,15935 4.4 5.05,15945 4.75 5.5,15954.5 5.45 6.15
"""
KIND = {"g": "grass", "r": "refuge", "p": "paved"}
STEP = 2.0


def main():
    line, photo = Line(np.load(os.path.join(OUT, "road.npz"))["line"]), Photo()
    pieces = []
    for text in READ.strip().split("\n"):
        head, rows = text.split(" | ")
        a, b, kind = head.split()
        a, b = float(a), float(b)
        rows = np.array([[float(v) for v in q.split()] for q in rows.split(",")])
        at = np.unique(np.concatenate([[a], np.arange(np.ceil(a), b, STEP), [b]]))
        edges = [np.interp(at, rows[:, 0], rows[:, k]) for k in (1, 2)]
        if kind == "g" and b - a > 30:
            u, off = np.arange(a, b, .25), np.arange(1.8, max(8.6, rows[:, 2].max() + 1), .05)
            p = line.at(np.repeat(u[:, None], len(off), 1).ravel(), -np.repeat(off[None], len(u), 0).ravel())
            bright = median_filter(photo.sample(p[:, 0], p[:, 1]).mean(1).reshape(len(u), len(off)), (5, 3))
            rise = np.gradient(gaussian_filter(bright, (8, 1.2)), off, axis=1)
            for edge, sign in zip(edges, (-1, 1)):
                move = np.full(len(at), np.nan)
                for j, (m, x) in enumerate(zip(at, edge)):
                    r = rise[min(int((m - a) / .25), len(u) - 1)] * sign * np.exp(-((off - x) / .3) ** 2)
                    r = np.where(np.abs(off - x) < .45, r, -9)
                    if r.max() > 4:
                        move[j] = off[r.argmax()] - x
                seen = np.isfinite(move)
                move = median_filter(np.interp(at, at[seen], move[seen]), 9, mode="nearest")
                edge += gaussian_filter1d(move, 2.0, mode="nearest")
        pieces.append({"kind": KIND[kind], "at": at.round(1).tolist(), "right": edges[0].round(2).tolist(), "left": edges[1].round(2).tolist()})
    text = ",\n  ".join(json.dumps(p) for p in pieces)
    with open(os.path.join(HERE, "median.json"), "w", encoding="utf-8", newline="\n") as f:
        f.write('{"_about": "Written by measure_median.py: the raised strips between the two directions of Zaloska, Tivolska and Celovska; metres along the drive, and metres left of its middle",\n "kerb_m": 0.2, "height_m": 0.13,\n "pieces": [\n  ' + text + "]}\n")
    g = [p for p in pieces if p["kind"] == "grass"]
    wide = np.concatenate([np.array(p["left"]) - p["right"] for p in g])
    print(f"  median.json: {len(g)} pieces of grass and {len(pieces) - len(g)} refuges and paved islands, {sum(p['at'][-1] - p['at'][0] for p in pieces):.0f} m, {np.percentile(wide, 5):.1f} to {wide.max():.1f} m wide, middle {np.median(wide):.1f}")
    if "--check" in sys.argv:
        check(line, photo, pieces, sys.argv[sys.argv.index("--check") + 1])


def check(line, photo, pieces, path):
    from PIL import Image, ImageDraw
    rows = []
    for a in range(6190, 8710, 240):
        u, off = np.arange(a, a + 240, 1 / 8), np.arange(8.4, 2, -1 / 40)
        p = line.at(np.repeat(u[None], len(off), 0).ravel(), -np.repeat(off[:, None], len(u), 1).ravel())
        im = Image.fromarray(photo.sample(p[:, 0], p[:, 1]).reshape(len(off), len(u), 3).astype(np.uint8))
        d = ImageDraw.Draw(im)
        for q in pieces:
            for k in ("right", "left"):
                d.line([((x - a) * 8, (8.4 - y) * 40) for x, y in zip(q["at"], q[k])], fill=(255, 40, 40))
        for m in range(a, a + 240, 10):
            d.text(((m - a) * 8, 0), str(m), fill=(255, 0, 0))
        rows.append(np.asarray(im))
    Image.fromarray(np.vstack(rows)).save(path, quality=88)


def shapes(at_metre):
    """[kind, from, to, grass, kerb and grass] as polygons. at_metre(metres, metres to the left) gives places."""
    from shapely import Polygon
    f = os.path.join(HERE, "median.json")
    if not os.path.exists(f):
        return []
    d = json.load(open(f, encoding="utf-8"))
    out = []
    for q in d["pieces"]:
        at, r, l = (np.array(q[k]) for k in ("at", "right", "left"))
        grass = Polygon(np.concatenate([at_metre(at, r), at_metre(at[::-1], l[::-1])])).buffer(0)
        whole = grass.buffer(d["kerb_m"], join_style="mitre", mitre_limit=1.6)
        if q["kind"] == "refuge":        # towards the junction the kerb runs out in a round nose of concrete
            mid = (r + l) / 2
            first = l[0] - r[0] < l[-1] - r[-1]
            # the crossing is on the wide side
            m, c, s = (at[0], mid[0], -1) if first else (at[-1], mid[-1], 1)
            w = (l[0] - r[0] if first else l[-1] - r[-1]) / 2 + d["kerb_m"]
            t = np.linspace(-1, 1, 9)
            whole = whole.union(Polygon(at_metre(m + s * (1.1 * np.sqrt(1 - t ** 2)), c + w * t)).buffer(.01)).buffer(0)
        out.append((q["kind"], float(at[0]), float(at[-1]), grass, whole))
    return out


if __name__ == "__main__":
    main()
