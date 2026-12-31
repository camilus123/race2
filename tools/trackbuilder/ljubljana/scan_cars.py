"""Finds the cars and lorries that stand in yards and car parks on the aerial photo (DOF025, four pixels to the metre).

  python scan_cars.py          writes photo_cars.npz to LJ_OUT, which build_things.py reads

A vehicle is a box of about its size that differs from the paving round about while a narrow rim beside it does not.
Streets are left out: what stands there in the photo was driving. Shadows count for little, green for nothing.
That alone takes gravel tracks, roof edges and joints in the paving for cars too. So judge_cars.py looks at each once more, and
car_yards.py says where one may stand at all. Lorries are not taken from here: yard_lorries.txt has them, measured by eye."""
from common import *
from multiprocessing import Pool
import cv2, sys
import numpy as np
import shapely, shapely.affinity
from shapely import STRtree
from shapely.geometry import box
from car_yards import PARK_, ROW, YARD_, Yards, car_parks, in_rows
from judge_cars import Photo, judge
from thing_places import CARS, CONCRETE, GRAVEL, MARK, PAINT, PARK, ROAD, YARD, COURT, Place

TILE, PX = 500.0, 2000
SIZES = ((4.4, 1.8, "car"), (7.5, 2.4, "lorry"), (12.0, 2.5, "lorry"), (16.0, 2.55, "lorry"))   # length, width
TURNS = 24
REACH = 150.0               # metres from the drive
PAVED = (ROAD, PAINT, GRAVEL, PARK, COURT, YARD, MARK, CONCRETE)
LEAST = {"car": .36, "lorry": .72}


def draw(img, geoms, e, n, value):
    for g in geoms:
        for q in shapely.get_parts(g):
            if q.geom_type != "Polygon" or q.is_empty:
                continue
            rings = [np.round((np.array(r.coords) * (1, -1) + (-e, n + TILE)) * 4 * 16).astype(np.int32) for r in (q.exterior, *q.interiors)]
            cv2.fillPoly(img, rings, value, cv2.LINE_8, 4)


def kernels(long, wide):
    """For each direction: what lies inside the box, and the rim along it."""
    out = []
    r = int(np.ceil(long * 2 + 6))
    y, x = np.mgrid[-r:r + 1, -r:r + 1] / 4.0
    for k in range(TURNS):
        a = np.pi * k / TURNS
        u, v = np.abs(x * np.cos(a) - y * np.sin(a)), np.abs(x * np.sin(a) + y * np.cos(a))
        inside = ((u < long / 2 - .15) & (v < wide / 2 - .1)).astype(np.float32)
        rim = ((u < long / 2 + .6) & (v < wide / 2 + .55) & ~((u < long / 2 + .15) & (v < wide / 2 + .12))).astype(np.float32)
        out.append((a, inside / inside.sum(), rim / rim.sum()))
    return out


def scan(img, mask):
    """[x, y in pixels, direction, long, wide, score, colour] of every vehicle found."""
    lab = cv2.cvtColor(img, cv2.COLOR_BGR2LAB).astype(np.float32)
    # The paving round about: for every 25 m the usual colour within 30 m, and that again of what is near it.
    each, n = 100, PX // 100
    back = np.zeros((n, n, 3), np.float32)
    known = np.zeros((n, n), bool)
    for j in range(n):
        for i in range(n):
            y0, x0 = max(j * each - 70, 0), max(i * each - 70, 0)
            q = lab[y0:(j + 1) * each + 70:2, x0:(i + 1) * each + 70:2][mask[y0:(j + 1) * each + 70:2, x0:(i + 1) * each + 70:2] > 0]
            if len(q) < 60:
                continue
            m = np.median(q, axis=0)
            for _ in range(3):
                near = np.abs(q - m).max(1) < 22
                if near.sum() > 20:
                    m = np.median(q[near], axis=0)
            back[j, i], known[j, i] = m, True
    for _ in range(n):                                          # what has no paving of its own takes its neighbours'
        w = known.astype(np.float32)
        sum_ = cv2.blur(back * w[..., None], (3, 3))
        many = cv2.blur(w, (3, 3))
        new = ~known & (many > 0)
        back[new] = sum_[new] / many[new][..., None]
        known |= new
    back = cv2.resize(back, (PX, PX), interpolation=cv2.INTER_LINEAR)
    d = lab - back
    far = np.sqrt((d[..., 0] * .8) ** 2 + (d[..., 1] * 2.2) ** 2 + (d[..., 2] * 2.0) ** 2)
    v = np.clip((far - 18) / 18, 0, 1)
    chroma = np.hypot(lab[..., 1] - 128, lab[..., 2] - 128)
    dark = (d[..., 0] < -22) & (chroma < 14)
    v[dark & (d[..., 0] > -75)] *= .8                           # a shadow, perhaps
    broad = cv2.morphologyEx(((d[..., 0] < -18) & (chroma < 18)).astype(np.uint8), cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (25, 25)))
    v[cv2.dilate(broad, np.ones((5, 5), np.uint8)) > 0] = 0     # that of a house or a tree
    v[(d[..., 1] < -4) & (d[..., 2] > 0) | (lab[..., 1] < 122) & (lab[..., 2] > 130)] = 0       # leaves
    v[mask == 0] = 0
    found = []
    for long, wide, what in SIZES:
        best = np.full((PX, PX), -1.0, np.float32)
        turn = np.zeros((PX, PX), np.int8)
        for k, (a, inside, rim) in enumerate(kernels(long, wide)):
            s = cv2.filter2D(v, -1, inside, borderType=cv2.BORDER_CONSTANT) - (.35 if what == 'car' else .6) * cv2.filter2D(v, -1, rim, borderType=cv2.BORDER_CONSTANT)
            m = s > best
            best[m], turn[m] = s[m], k
        best[mask == 0] = -1
        top = (best == cv2.dilate(best, np.ones((5, 5), np.uint8))) & (best > LEAST[what])
        for y, x in np.argwhere(top):
            found.append((float(best[y, x]) + (.12 if long > 5 else 0), x, y, np.pi * turn[y, x] / TURNS, long, wide))
    found.sort(reverse=True)
    out, boxes = [], []
    grid = {}
    for score, x, y, a, long, wide in found:
        c, s = np.cos(a), np.sin(a)
        b = shapely.Polygon([(x / 4 + c * i * long / 2 + s * j * wide / 2, y / 4 - s * i * long / 2 + c * j * wide / 2) for i, j in ((-1, -1), (-1, 1), (1, 1), (1, -1))])
        u = np.linspace(-long * .38, long * .38, 9)
        px = np.clip(np.round([(y - s * t * 4 + c * q * 4, x + c * t * 4 + s * q * 4) for t in u for q in (-.6, 0, .6)]).astype(int), 0, PX - 1)
        if long > 5 and (np.ptp(np.percentile(lab[px[:, 0], px[:, 1], 0], (20, 80))) > 40 or lab[px[:, 0], px[:, 1], 0].mean() < 120):
            continue                                           # cars side by side, not one lorry; or a shadow
        cell = (int(x // 80), int(y // 80))
        near = [boxes[q] for i in (-1, 0, 1) for j in (-1, 0, 1) for q in grid.get((cell[0] + i, cell[1] + j), ())]
        if any(b.intersection(o).area > .10 * min(b.area, o.area) for o in near):
            continue
        grid.setdefault(cell, []).append(len(boxes))
        boxes.append(b)
        colour = np.median(img[px[:, 0], px[:, 1]], axis=0)[::-1] / 255
        out.append((float(x), float(y), a, long, wide, score, *colour))
    # Cars in rows stand alike: each takes the direction most of its neighbours have, to a right angle.
    out = np.array(out)
    if len(out):
        for k, q in enumerate(out.copy()):
            near = np.hypot(out[:, 0] - q[0], out[:, 1] - q[1]) < 60
            m = np.exp(4j * out[near, 2]) * out[near, 5]
            if near.sum() > 3 and abs(m.sum()) > .35 * out[near, 5].sum():
                main_ = np.angle(m.sum()) / 4
                off = (q[2] - main_ + np.pi / 4) % (np.pi / 2) - np.pi / 4
                if abs(off) < .6:
                    out[k, 2] = q[2] - off
    return out


def look(names):
    """The vehicles on some of the pictures."""
    P = Place()
    o = P.o
    move = lambda g: shapely.affinity.translate(g, o[0], o[1])
    houses = [move(h.buffer(1.0)) for h in P.houses]
    house_tree = STRtree(houses)
    streets = [move(l.buffer(w["width"] / 2 + 1.0)) for w, l in zip(P.ways, P.lines) if w["kind"] in CARS and w["kind"] != "service"]
    street_tree = STRtree(streets)
    drive = move(shapely.LineString(P.R.p).buffer(9.0))
    lanes = [move(l.buffer(.6)) for l in P.lanes]
    lane_tree = STRtree(lanes)
    parks = [move(a) for a, _ in car_parks(P)]
    park_tree = STRtree(parks)
    rails = [move(shapely.LineString(g).buffer(4.5)) for k, t, g in P.items if k == "w" and t.get("railway") in ("rail", "construction") and len(g) > 1 and t.get("tunnel") != "yes"]
    rail_tree = STRtree(rails)
    rows = []
    folder = os.path.join(RAW, "dof025")
    for name in names:
        e, n = (float(q) for q in name[:-4].split("_"))
        img = cv2.imread(os.path.join(folder, name))
        here = box(e, n, e + TILE, n + TILE)
        # Every two metres what the ground is made of there.
        g = np.arange(1.0, TILE, 2.0)
        q = np.array([[e + x, n + TILE - y] for y in g for x in g]) - o
        near = P.tree.query(q)[0] < REACH
        kind = np.full(len(q), -1)
        if near.any():
            kind[near] = P.ground(q[near])[1]
        # Further than about 50 m from the drive the ground is not drawn in detail: there the photo says it, by being grey.
        lab = cv2.cvtColor(cv2.resize(cv2.medianBlur(img, 9), (len(g), len(g)), interpolation=cv2.INTER_AREA), cv2.COLOR_BGR2LAB).astype(int).reshape(-1, 3)
        green = (lab[:, 1] < 123) & (lab[:, 2] > 129) | (lab[:, 2] > 145)
        soft = cv2.blur((near.reshape(len(g), len(g)) & ~green.reshape(len(g), len(g))).astype(np.float32), (3, 3)).ravel() > .6
        ok = (np.isin(kind, PAVED) | (kind == -1) & soft).reshape(len(g), len(g)).astype(np.uint8) * 255
        mask = cv2.resize(ok, (PX, PX), interpolation=cv2.INTER_NEAREST)
        draw(mask, [houses[k] for k in house_tree.query(here)], e, n, 0)
        draw(mask, [streets[k] for k in street_tree.query(here)], e, n, 0)
        draw(mask, [parks[k] for k in park_tree.query(here)], e, n, 255)      # a mapped car park is one, whatever the ground is made of
        draw(mask, [houses[k] for k in house_tree.query(here)], e, n, 0)
        draw(mask, [rails[k] for k in rail_tree.query(here)], e, n, 0)
        draw(mask, [lanes[k] for k in lane_tree.query(here)], e, n, 0)
        draw(mask, [drive.intersection(here)], e, n, 0)
        if not mask.any():
            continue
        f = scan(img, mask)
        rows += [(e + x / 4 - o[0], n + TILE - y / 4 - o[1], np.cos(a), np.sin(a), *r) for x, y, a, *r in f]
        print(f"  {name}: {len(f)}", flush=True)
    return rows


SURE = {PARK_: .45, YARD_: .55, ROW: .75}       # how sure judge_cars.py has to be there


def choose(P, rows):
    """Those that are cars and stand where cars are parked: x, y, direction, how sure, where, colour."""
    rows = rows[(rows[:, 4] < 5) & (P.tree.query(rows[:, :2])[0] < REACH)]
    yards, photo = Yards(P), Photo()
    where = yards.where(rows[:, :2])
    rows, where = rows[where > 0], where[where > 0]
    look_at = lambda p, d: judge(photo.cuts(np.column_stack([p + P.o, d])))
    sure = look_at(rows[:, :2], rows[:, 2:4])
    some = sure > .5
    row = np.zeros(len(rows), bool)
    row[some] = in_rows(rows[some])
    least = np.vectorize(SURE.get)
    keep = (sure >= least(where)) & (row | (where != ROW))
    out = [np.column_stack([rows[:, :4], sure, where])[keep]]
    print(f"  parked: {keep.sum()} of {len(rows)}")
    # Close together the scan loses some: next to every car, and before and behind it, once more, until no more are found.
    foot = lambda q: shapely.polygons(np.stack([q[:, :2] + q[:, 2:4] * a * 2.1 + np.column_stack([q[:, 3], -q[:, 2]]) * b * .84 for a, b in ((-1, -1), (-1, 1), (1, 1), (1, -1))], axis=1))
    new = out[0]
    for _ in range(12):
        side = np.column_stack([new[:, 3], -new[:, 2]])
        tries = np.concatenate([np.column_stack([new[:, :2] + side * b + new[:, 2:4] * a, new[:, 2:4]]) for a, b in
                                [(a, b * i) for i in (-1, 1) for b in (2.1, 2.4, 2.7, 3.0, 5.2) for a in (-.7, 0, .7)] + [(a * i, b) for i in (-1, 1) for a in (4.7, 5.2, 5.8) for b in (-.4, .4)]])
        zone = yards.where(tries[:, :2])
        tries, zone = tries[zone > 0], zone[zone > 0]
        all_ = np.concatenate(out)
        near = STRtree(foot(all_)).query(shapely.buffer(foot(tries), -.12), predicate="intersects")[0]
        free = ~np.isin(np.arange(len(tries)), near)
        tries, zone = tries[free], zone[free]
        sure = look_at(tries[:, :2], tries[:, 2:4])
        ok = sure > .8
        tries = np.column_stack([tries, sure, zone])[ok]
        tries = tries[np.argsort(-tries[:, 4], kind="stable")]
        shapes, got = shapely.buffer(foot(tries), -.12), []
        tree = STRtree(shapes)
        taken = np.zeros(len(tries), bool)
        for k in range(len(tries)):                                # the surest first, and what it covers no more
            if not taken[k]:
                got.append(k)
                taken[tree.query(shapes[k], predicate="intersects")] = True
        if not got:
            break
        new = tries[got]
        out.append(new)
    rows = np.concatenate(out)
    print("  and %d beside them; car parks %d, yards %d, rows beside streets %d" % (len(rows) - len(out[0]), *((rows[:, 5] == k).sum() for k in (PARK_, YARD_, ROW))))
    cuts = photo.cuts(np.column_stack([rows[:, :2] + P.o, rows[:, 2:4]]))
    return np.column_stack([rows, np.median(cuts[:, 13:19, 14:34].reshape(len(rows), -1, 3), axis=1)[:, ::-1] / 255])


def main(only):
    P = Place()
    names = [n for n in sorted(os.listdir(os.path.join(RAW, "dof025"))) if not only or n[:-4] in only]
    with Pool(4) as pool:
        rows = np.array(sum(pool.map(look, [names[k::4] for k in range(4)]), []))
    rows = choose(P, rows[np.lexsort((rows[:, 1], rows[:, 0]))])
    np.savez(os.path.join(OUT, "photo_cars.npz"), rows=rows)


if __name__ == "__main__":
    main(set(sys.argv[1:]))
