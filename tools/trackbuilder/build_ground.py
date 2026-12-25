"""The ground beside a mountain road, every half metre, as the player sees it from the car.

    python tools/trackbuilder/build_ground.py tools/trackbuilder/tracks/<config>.json [--out folder]

The near terrain has a point every two metres. A bank or a cutting beside the road is steeper than such a
grid can show: neighbouring points lie at its top and at its foot in turn, and where that meets a wall the
ground stands in front of it like teeth. So within `ground.reach_m` of the road the ground is worked out
again from the 1 m heights, twice as fine as they are, and written as blocks of 16 m to ground.bin. The
points of terrain_near.r16 that lie in a block are written anew from it, so both agree.

What happens to the ground on the way:

1. It is held below the road, its shoulders and verges, and rises beyond them no steeper than `rise` and
   `curve` allow. The limit is the lowest any part of the road sets, so it has no jumps between two legs.
2. Where it falls away beside the road, and a wall will stand (scripts/track/walls.gd), it runs along the
   wall's foot in an even line and goes on under the road above, so nothing sticks out in front of the wall.
3. Car parks are made even, and level with the road where they join it.
4. Steep ground gets ledges, hollows and ribs, which the scan's own points are too far apart to show. Brinks
   too sharp for half a metre are rounded.
"""
import json, os, struct, sys, zlib

import numpy as np
from scipy import ndimage as nd

from build_places import inside
from elevation import open_source

FINE = 0.5            # metres between points
BLOCK = 32            # of them along the side of a block
DECIMALS = 128.0      # heights are kept to 1/128 m
LEAN = 0.6            # metres over which `lean` is smoothed
SOIL = 0.42           # how much less steep the ground counts at the foot of a tree
JUMP = 25             # points along the road from which another leg begins


def smooth(a, b, v):
    t = np.clip((v - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def halve(a):
    """Twice as many points along both axes, on a smooth curve through the old ones."""
    for _ in range(2):
        p = np.pad(a, ((1, 2), (0, 0)), mode="edge")
        mid = (9.0 * (p[1:-2] + p[2:-1]) - p[:-3] - p[3:]) / 16.0
        out = np.empty((a.shape[0] * 2, a.shape[1]), np.float32)
        out[0::2], out[1::2] = a, mid
        a = out.T
    return a


def noise(shape, x0, z0, wave, seed):
    """Smooth noise from -1 to 1 with hills `wave` metres apart, the same at a place however the map is cut."""
    lattice = np.random.default_rng(seed).uniform(-1.0, 1.0, (256, 256)).astype(np.float32)
    r = (z0 + np.arange(shape[0]) * FINE) / wave
    c = (x0 + np.arange(shape[1]) * FINE) / wave

    def along(v):
        i = np.floor(v).astype(int)
        f = (v - i).astype(np.float32)
        f = f * f * f * (f * (f * 6 - 15) + 10)
        return i % 256, (i + 1) % 256, f

    r0, r1, fr = along(r)
    c0, c1, fc = along(c)
    rows = lattice[r0] * (1 - fr)[:, None] + lattice[r1] * fr[:, None]
    return (rows[:, c0] * (1 - fc) + rows[:, c1] * fc) * 1.6


class Road:
    """The road as the game builds it: see edges_at() in scripts/track/track_data.gd."""

    def __init__(self, folder, info):
        with open(os.path.join(folder, info["centerline"]), encoding="utf-8") as f:
            c = json.load(f)
        self.p = np.column_stack([c["x"], c["y"], c["z"]]).astype(np.float64)
        n = self.n = len(self.p)
        t = self.p[np.minimum(np.arange(n) + 1, n - 1)] - self.p[np.maximum(np.arange(n) - 1, 0)]
        flat = np.hypot(t[:, 0], t[:, 2])
        self.grade = t[:, 1] / flat
        self.t = np.column_stack([t[:, 0], t[:, 2]]) / flat[:, None]
        self.right = np.column_stack([-self.t[:, 1], self.t[:, 0]])
        self.half = np.array(c["width"]) * 0.5
        self.tilt = np.tan(np.radians(c["bank_deg"]))
        e = info["edges"]
        self.drop1, self.drop2 = e["shoulder_drop"], e["verge_drop"]
        self.shoulder, self.verge = {}, {}
        for side, name in ((-1, "room_left"), (1, "room_right")):
            most = np.array(c[name])
            self.shoulder[side] = np.minimum(self.half + e["shoulder"], most - 0.35)
            self.verge[side] = np.minimum(self.half + e["shoulder"] + e["verge"], most - 0.15)
        self.bridge = np.zeros(n, bool)
        for a, b, _name in info["bridges"]:
            self.bridge[int(np.ceil(a / c["spacing"])):int(b / c["spacing"]) + 1] = True

    def edge_y(self, side):
        return self.p[:, 1] + side * self.half * self.tilt - self.drop1 - self.drop2


class Ground:
    def __init__(self, cfg, root, folder):
        with open(os.path.join(folder, "track.json"), encoding="utf-8") as f:
            self.info = json.load(f)
        self.folder, self.c = folder, cfg["ground"]
        self.road = Road(folder, self.info)
        near = self.info["terrain_near"]
        self.near, self.res = near, near["res"]
        self.per = int(round(self.res / FINE))          # fine points for one of the near terrain
        self.cells = BLOCK // self.per                  # its cells along a block
        ox, oy = self.info["origin"]["easting"], self.info["origin"]["northing"]
        reach = self.c["steep_reach_m"] + 24.0
        p = self.road.p
        span = self.cells * self.res
        self.b0 = [int((p[:, k].min() - reach - near[a]) // span) for k, a in ((0, "x"), (2, "z"))]
        b1 = [int((p[:, k].max() + reach - near[a]) // span) + 1 for k, a in ((0, "x"), (2, "z"))]
        self.x0, self.z0 = near["x"] + self.b0[0] * span, near["z"] + self.b0[1] * span
        self.bx, self.bz = b1[0] - self.b0[0], b1[1] - self.b0[1]
        self.shape = (self.bz * BLOCK + 2, self.bx * BLOCK + 2)
        source = open_source(cfg, os.path.join(root, cfg["raw_dir"]))
        # The near grid as the scan has it; a cached read. Its rows run south, like the game's.
        x0, y1 = near["x"] - self.res / 2 + ox, oy - near["z"] + self.res / 2
        self.coarse = source.grid(x0, y1 - near["rows"] * self.res, x0 + near["cols"] * self.res, y1, self.res, "near").data.copy()
        w, h = self.shape[1] // 2, self.shape[0] // 2
        e0, n1 = self.x0 + ox, oy - self.z0
        self.h = halve(source.grid(e0 - 0.5, n1 + 0.5 - h, e0 - 0.5 + w, n1 + 0.5, 1.0, "banks").data.astype(np.float32))

    def window(self, x, z, r):
        """Slices around a place, and metres from it."""
        c0, r0 = int((x - r - self.x0) / FINE), int((z - r - self.z0) / FINE)
        k = int(2 * r / FINE) + 2
        s = (slice(max(r0, 0), min(r0 + k, self.shape[0])), slice(max(c0, 0), min(c0 + k, self.shape[1])))
        return s, self.x0 + np.arange(s[1].start, s[1].stop) * FINE - x, self.z0 + np.arange(s[0].start, s[0].stop) * FINE - z

    def beside(self, i, reach):
        """For the points beside point i of the road: where they are, metres along, metres right."""
        x, z = self.road.p[i, 0], self.road.p[i, 2]
        s, dx, dz = self.window(x, z, reach)
        t, r = self.road.t[i], self.road.right[i]
        along = dx[None, :] * t[0] + dz[:, None] * t[1]
        across = dx[None, :] * r[0] + dz[:, None] * r[1]
        return s, along, across

    def sample(self, a, x, z):
        return nd.map_coordinates(a, [(z - self.z0) / FINE, (x - self.x0) / FINE], order=1, mode="nearest")

    # ------------------------------------------------------------ 1. below the road
    def limits(self):
        r, c = self.road, self.c
        self.cap = np.full(self.shape, np.inf, np.float32)
        self.gap = np.full(self.shape, 99.0, np.float32)         # metres beyond the verge
        fill_w, fill_t = np.zeros(self.shape, np.float32), np.zeros(self.shape, np.float32)
        fill_most = np.zeros(self.shape, np.float32)
        self.road_d = np.full(self.shape, 99.0, np.float32)      # metres from the asphalt, and its height there
        self.road_y = np.zeros(self.shape, np.float32)
        raw = self.sample(self.h, r.p[:, 0], r.p[:, 2])
        raised = nd.maximum_filter1d(np.clip(r.p[:, 1] - raw - 0.5, 0.0, 8.0), 13)
        reach = c["reach_m"]
        # How steeply a bank may rise changes along the road, as rock does.
        rng = np.random.default_rng(5)
        vary = nd.gaussian_filter1d(rng.uniform(-1, 1, r.n), 9.0, mode="nearest")
        vary = np.clip(vary / vary.std() * 0.5, -1, 1)
        for i in range(r.n):
            s, along, across = self.beside(i, r.half[i] + 2.0 + reach)
            far = np.abs(across)
            near = np.abs(along) <= 1.2 + 0.08 * far
            side = np.where(across < 0, -1, 1)
            verge = np.where(across < 0, r.verge[-1][i], r.verge[1][i])
            out = far - verge
            g = self.gap[s]
            np.minimum(g, np.where(near, np.maximum(out, 0.0) if not r.bridge[i] else np.maximum(out, 0.6), 99.0), out=g)
            if r.bridge[i]:
                # Free of the bridge's underside, and rising to its ends no faster than a bank does.
                inner = np.flatnonzero(~r.bridge[max(i - 20, 0):i + 21]) + max(i - 20, 0)
                to_end = np.abs(inner - i).min() if len(inner) else 20
                y = r.p[i, 1] - 0.5 - min(to_end * 0.45, 1.6) + np.maximum(far - r.half[i] - 1.7, 0.0) * 0.9
                q = self.cap[s]
                np.minimum(q, np.where(near & (far < r.half[i] + 5.0), y, np.inf), out=q)
                continue
            asphalt = np.maximum(far - r.half[i], 0.0)
            q = self.road_d[s]
            here = near & (asphalt < q)
            q[here] = asphalt[here]
            self.road_y[s][here] = (r.p[i, 1] + np.clip(along, -2, 2) * r.grade[i] + np.clip(across, -r.half[i], r.half[i]) * r.tilt[i])[here]
            shoulder = np.where(across < 0, r.shoulder[-1][i], r.shoulder[1][i])
            hw = r.half[i]
            y = r.p[i, 1] + np.clip(along, -2, 2) * r.grade[i] + np.clip(across, -hw, hw) * r.tilt[i]
            y -= r.drop1 * np.clip((far - hw) / np.maximum(shoulder - hw, 0.01), 0, 1)
            y -= r.drop2 * np.clip((far - shoulder) / np.maximum(verge - shoulder, 0.01), 0, 1)
            x = np.maximum(out - 0.35, 0.0)
            y += x * (c["rise"] + c["rise_varies"] * vary[i]) + x * x * c["curve"] - c["clearance"]
            q = self.cap[s]
            np.minimum(q, np.where(near, y, np.inf), out=q)
            # Beside an embankment the ground is filled up towards the road.
            w = np.where(near, 1.0 - smooth(0.0, 2.6 + 1.5 * raised[i], out + 0.6), 0.0)
            w = w * w
            fill_w[s] += w
            fill_t[s] += w * (r.p[i, 1] + np.clip(along, -2, 2) * r.grade[i] - 0.55)
            m = fill_most[s]
            np.maximum(m, w, out=m)
        level = fill_t / np.maximum(fill_w, 1e-6)
        # Very steep places of the scan are jagged; they get their shape back further down.
        gz, gx = np.gradient(self.h, FINE)
        steep = nd.gaussian_filter(smooth(0.7, 1.4, np.hypot(gx, gz)), 2.0)
        self.h += (nd.gaussian_filter(self.h, 2.2) - self.h) * steep
        self.h = np.maximum(self.h, self.h * (1 - fill_most) + level * fill_most)
        self.h = np.minimum(self.h, self.cap)

    # ------------------------------------------------------------ 2. along the foot of the walls
    def feet(self):
        r = self.road
        put_w, put_t = np.zeros(self.shape, np.float32), np.zeros(self.shape, np.float32)
        most = np.zeros(self.shape, np.float32)
        self.wall_gap = np.full(self.shape, 99.0, np.float32)
        total = 0
        for side in (-1, 1):
            edge = r.edge_y(side)
            out = r.verge[side][:, None] + np.arange(0.4, 3.3, 0.4)[None, :]
            x = r.p[:, 0, None] + side * r.right[:, 0, None] * out
            z = r.p[:, 2, None] + side * r.right[:, 1, None] * out
            prof = self.sample(self.h, x, z)
            held = (edge - prof[:, :4].min(1) > 0.65) & ~r.bridge
            held = nd.binary_closing(np.pad(held, 12), np.ones(11))[12:-12] & ~r.bridge
            held = nd.binary_opening(np.pad(held, 12), np.ones(4))[12:-12]
            held = nd.binary_dilation(held, np.ones(9)) & ~r.bridge
            total += int(held.sum())
            low = np.minimum(np.percentile(prof, 30, axis=1), edge - 0.4)
            ok = held.astype(float)
            low = nd.percentile_filter(low, 35, 9)
            # Even along the wall, without borrowing from stretches that have none.
            w = nd.gaussian_filter1d(ok, 3.0)
            foot = nd.gaussian_filter1d(np.where(held, low, 0.0) * ok, 3.0) / np.maximum(w, 1e-6)
            foot = np.minimum(foot, edge - 0.4)
            ends = np.clip(nd.distance_transform_edt(held) / 5.0, 0, 1)
            for i in np.flatnonzero(held):
                s, along, across = self.beside(i, r.verge[side][i] + 7.0)
                d = across * side - r.verge[side][i]
                near = np.abs(along) <= 1.2 + 0.08 * np.abs(across)
                g = self.wall_gap[s]
                np.minimum(g, np.where(near & (d > -1.0), np.maximum(d, 0.0), 99.0), out=g)
                under = -(r.verge[side][i] + r.half[i])
                w = np.where(near, (1.0 - smooth(1.4, 5.5, d)) * smooth(under, -0.8, d) * ends[i], 0.0)
                k = w * w + 1e-9
                put_w[s] += k
                put_t[s] += k * foot[i]
                m = most[s]
                np.maximum(m, w, out=m)
        self.h = self.h * (1 - most) + put_t / np.maximum(put_w, 1e-6) * most
        self.h = np.minimum(self.h, self.cap)
        print(f"  the ground runs evenly along {total} m of walls and embankments")

    # ------------------------------------------------------------ 3. car parks
    def car_parks(self):
        self.flat = np.zeros(self.shape, bool)
        path = os.path.join(self.folder, self.info.get("places", "places.json"))
        if not os.path.exists(path):
            return
        with open(path, encoding="utf-8") as f:
            places = json.load(f)
        for park in places.get("car_parks", []):
            o = np.array(park["outline"]).reshape(-1, 2)
            lo, hi = o.min(0) - 12.0, o.max(0) + 12.0
            s = (slice(int((lo[1] - self.z0) / FINE), int((hi[1] - self.z0) / FINE)), slice(int((lo[0] - self.x0) / FINE), int((hi[0] - self.x0) / FINE)))
            x, z = np.meshgrid(self.x0 + np.arange(s[1].start, s[1].stop) * FINE, self.z0 + np.arange(s[0].start, s[0].stop) * FINE)
            m = inside(o, x, z)
            # The strip between it and the road belongs to it, as in _pad_shape() of scripts/track/places.gd.
            joins = (nd.distance_transform_edt(~m) * FINE < 4.6) & (self.road_d[s] < 5.2)
            gz, gx = np.gradient(np.minimum(self.road_d[s], 20.0))
            long = np.maximum(np.hypot(gx, gz), 1e-6)
            iz, ix = np.nonzero(joins & ~m)
            hit = np.zeros(len(iz), bool)
            for k in np.arange(0.5, 5.0, 0.5) / FINE:           # only what lies between the two, not beside them
                a = np.clip(np.round(iz + gz[iz, ix] / long[iz, ix] * k).astype(int), 0, m.shape[0] - 1)
                b = np.clip(np.round(ix + gx[iz, ix] / long[iz, ix] * k).astype(int), 0, m.shape[1] - 1)
                hit |= m[a, b]
            m[iz[hit], ix[hit]] = True
            h = self.h[s]
            a = np.column_stack([x[m] - x[m].mean(), z[m] - z[m].mean(), np.ones(m.sum())])
            w = np.ones(m.sum())
            for _ in range(15):         # the plane most of it lies in, whatever stands on it
                k = np.linalg.lstsq(a * w[:, None], h[m] * w, rcond=None)[0]
                w = 1.0 / (1.0 + ((h[m] - a @ k) / 0.3) ** 2)
            plane = (x - x[m].mean()) * k[0] + (z - z[m].mean()) * k[1] + k[2]
            rest = nd.gaussian_filter(np.clip(h - plane, -0.5, 0.35), 5.0)
            away = nd.distance_transform_edt(~m) * FINE
            level = plane + rest
            bank = np.minimum(h, level + 0.10 + away * 0.75 + away * away * 0.05)      # what stood on it is cut back
            bank = np.maximum(bank, level - 0.05 - away * 0.7 - away * away * 0.05)
            new = np.where(m, level, bank)
            share = smooth(0.4, 5.5, self.road_d[s])                # level with the road where it joins it
            new = np.where(m, (self.road_y[s] - 0.14) * (1.0 - share) + new * share, new)
            print(f"  car park at {park['at_m']} m: made even by {np.abs(new - h)[m].max():.1f} m at most")
            self.h[s] = np.minimum(nd.gaussian_filter(new, 0.8), np.where(m, np.maximum(self.cap[s], new), self.cap[s]))
            self.flat[s] |= away < 1.5
        for b in places.get("buildings", []):
            for part in b["parts"]:
                q, dx, dz = self.window(part["x"], part["z"], max(part["along"], part["across"]) * 0.75 + 3.0)
                self.flat[q] |= True

    # ------------------------------------------------------------ 4. the shape of rock
    def relief(self):
        c = self.c
        broad = nd.gaussian_filter(self.h, 3.0)
        gz, gx = np.gradient(broad, FINE)
        slope = np.hypot(gx, gz)
        steep = nd.gaussian_filter(smooth(0.55, 1.15, slope), 1.5)
        args = lambda wave, seed: noise(self.shape, self.x0, self.z0, wave, seed)
        patch = args(17.0, 3)
        ribs = args(6.5, 11) * 0.55 + args(2.9, 12) * 0.30 + args(1.4, 13) * 0.16
        # Beds that dip a little, as limestone lies here, each with an upright front and a ledge on top.
        x = (self.x0 + np.arange(self.shape[1]) * FINE)[None, :].astype(np.float32)
        z = (self.z0 + np.arange(self.shape[0]) * FINE)[:, None].astype(np.float32)
        thick = 2.1
        bed = (broad + z * 0.12 - x * 0.05 + args(11.0, 21) * 1.1 + args(3.1, 22) * 0.45) / thick
        part = bed - np.floor(bed)
        ledge = (smooth(0.30, 0.95, part) - part) * thick
        rocky = smooth(-0.55, 0.25, patch + (slope - 1.0) * 1.2)
        bumps = steep * (ribs * 0.62 * (0.55 + 0.45 * rocky) + ledge * 0.80 * rocky)
        # Gentle ground is not billiard-table flat either.
        bumps += (1 - steep) * (args(4.7, 31) * 0.07 + args(1.9, 32) * 0.035)
        bumps = nd.gaussian_filter(bumps, 0.55)
        quiet = smooth(0.2, 2.6, self.gap) * smooth(0.6, 4.0, self.wall_gap)
        quiet *= smooth(0.0, 3.0, nd.distance_transform_edt(~self.flat) * FINE)
        room = 1.1 * smooth(0.6, 3.0, self.gap)         # what stands out of a cut bank may stand out of its limit
        self.h = np.minimum(self.h + bumps * quiet * c["relief"], np.where(self.flat, np.maximum(self.cap, self.h), self.cap + room))
        # A brink sharper than the points can follow stands as a row of teeth against what is behind it.
        free = smooth(0.4, 1.4, self.gap) * smooth(0.4, 1.4, self.wall_gap) * ~self.flat
        soft = nd.gaussian_filter(self.h, 1.0)
        self.h += (soft - self.h) * smooth(0.16, 0.34, np.abs(self.h - soft)) * free

    # ------------------------------------------------------------ the files
    def write(self):
        near, per = self.near, self.per
        # Blocks near the road; their outer rim runs into the near terrain as it is.
        gz, gx = np.gradient(nd.gaussian_filter(self.h, 4.0), FINE)
        away = nd.distance_transform_edt(self.gap > 0.0) * FINE
        close = (away < self.c["reach_m"] - 3.0) | ((away < self.c["steep_reach_m"]) & (np.hypot(gx, gz) > 0.85))
        want = np.add.reduceat(np.add.reduceat(close[:-2, :-2].astype(np.int32), np.arange(0, self.bz * BLOCK, BLOCK), 0), np.arange(0, self.bx * BLOCK, BLOCK), 1) > BLOCK * BLOCK // 16
        grown = np.pad(np.kron(want, np.ones((BLOCK, BLOCK), bool)), ((0, 2), (0, 2)))
        inner = grown & np.roll(grown, 1, 0) & np.roll(grown, 1, 1) & np.roll(np.roll(grown, 1, 0), 1, 1)     # not on the rim
        rim = nd.distance_transform_edt(inner) * FINE
        r0, c0 = self.b0[1] * self.cells, self.b0[0] * self.cells
        rows, cols = self.bz * self.cells + 1, self.bx * self.cells + 1
        old = self.coarse[r0:r0 + rows, c0:c0 + cols]
        f = np.arange(per) / per
        def spread(a):      # straight between the near terrain's points, along its edges and inside
            a = (a[:-1, None, :] * (1 - f)[None, :, None] + a[1:, None, :] * f[None, :, None]).reshape(-1, a.shape[1])
            return (a[:, :-1, None] * (1 - f)[None, None, :] + a[:, 1:, None] * f[None, None, :]).reshape(a.shape[0], -1)
        flat = np.pad(spread(old.astype(np.float64)), ((0, 2), (0, 2)), mode="edge")
        w = smooth(0.0, 5.0, rim)
        self.h = np.round((flat * (1 - w) + self.h * w) * DECIMALS) / DECIMALS
        self.h[~inner] = flat[~inner]
        # The near terrain's own points.
        mine = self.h[0:rows * per:per, 0:cols * per:per]
        take = inner[0:rows * per:per, 0:cols * per:per]
        old[take] = mine[take]
        q = np.clip(np.round((self.coarse - near["height_offset"]) / near["height_scale"]), 0, 65535).astype("<u2")
        q.tofile(os.path.join(self.folder, near["file"]))
        # Slopes for the light, and how far a point must go down when only every eighth is drawn.
        gz, gx = np.gradient(nd.gaussian_filter(self.h, 0.7), FINE)
        n = np.stack([-gx, -gz], -1) / np.sqrt(gx * gx + gz * gz + 1.0)[..., None]
        under = self.gap < 3.0
        low = np.where(under, self.h - nd.minimum_filter(self.h, 17), 0.0)
        look = np.empty(self.shape + (4,), np.uint8)
        look[..., :2] = np.round(n * 127.0 + 128.0)
        look[..., 2] = np.clip(np.round(low / 0.05), 0, 255)
        look[..., 3] = 255
        where = np.argwhere(want)
        side = BLOCK + 1
        heights = np.empty((len(where), side, side), "<f4")
        looks = np.empty((len(where), side, side, 4), np.uint8)
        for k, (bz, bx) in enumerate(where):
            s = (slice(bz * BLOCK, bz * BLOCK + side), slice(bx * BLOCK, bx * BLOCK + side))
            heights[k], looks[k] = self.h[s], look[s]
        self.lean(inner)
        ids = (where + [self.b0[1], self.b0[0]]).astype("<u2")
        body = [zlib.compress(b, 9) for b in (ids.tobytes(), heights.tobytes(), looks.tobytes())]
        with open(os.path.join(self.folder, "ground.bin"), "wb") as f:
            f.write(b"GRND" + struct.pack("<IIIf", 1, len(where), BLOCK, FINE))
            for b in body:
                f.write(struct.pack("<I", len(b)) + b)
        self.info["ground"] = {"file": "ground.bin", "lean": "lean.bin"}
        with open(os.path.join(self.folder, "track.json"), "w", encoding="utf-8") as f:
            json.dump(self.info, f, indent=2, ensure_ascii=False)
        print(f"  {len(where)} blocks, {sum(map(len, body)) / 1e6:.1f} MB")


    def lean(self, inner):
        """How far from level the ground lies around each point of the near terrain, 0 to 1: where rock ends and
        turf begins. It is smoothed until it changes slowly from one point to the next, and says the same for the
        fine and the coarse ground: taken from the slope of the drawn triangles, the edge ran in teeth along them."""
        # What is smoothed loses the short steep places, so the rest counts for more, or walls of rock turn brown.
        def lies(h, step, sigma, more):
            gz, gx = np.gradient(h, step)
            return nd.gaussian_filter(1.0 - 1.0 / np.sqrt(1.0 + gx * gx + gz * gz), sigma) * more
        out = lies(nd.gaussian_filter(self.coarse.astype(np.float32), 0.6), self.res, 0.6, 1.10)
        per = self.per
        r0, c0 = self.b0[1] * self.cells, self.b0[0] * self.cells
        rows, cols = self.bz * self.cells, self.bx * self.cells
        fine = lies(self.h, FINE, LEAN / FINE, 1.18)[0:rows * per:per, 0:cols * per:per]
        w = smooth(0.0, 4.0, nd.distance_transform_edt(inner)[0:rows * per:per, 0:cols * per:per] * FINE)
        part = out[r0:r0 + rows, c0:c0 + cols]
        part += (fine - part) * w
        out[:-1, :-1] -= self.soil()
        data = (np.clip(np.round(out[:-1, :-1] * 127.5), 0, 127) * 2).astype(np.uint8)     # every other step: a third smaller
        body = zlib.compress(data.tobytes(), 9)
        with open(os.path.join(self.folder, "lean.bin"), "wb") as f:
            f.write(b"LEAN" + struct.pack("<III", 1, data.shape[1], data.shape[0]) + body)
        print(f"  lean.bin {len(body) / 1e6:.1f} MB")

    def soil(self):
        """A tree on rock stands in a pocket of soil: how much less steep the ground counts around each foot."""
        near = self.near
        out = np.zeros((near["rows"] - 1, near["cols"] - 1), np.float32)
        path = os.path.join(self.folder, self.info.get("cover", {}).get("trees", {}).get("file", "trees.bin"))
        if not os.path.exists(path):
            return out
        with open(path, "rb") as f:
            b = f.read()
        nx, nz = np.frombuffer(b, "<u4", 2, 8)
        first = np.frombuffer(b, "<u4", nx * nz + 1, 16)
        rec = np.frombuffer(b, np.dtype([("x", "<u2"), ("z", "<u2"), ("own", "u1", 2)]), int(first[-1]), 16 + (nx * nz + 1) * 4)
        piece = np.repeat(np.arange(nx * nz), np.diff(first))
        x = (piece % nx * 256.0 + rec["x"] / 256.0) / self.res
        z = (piece // nx * 256.0 + rec["z"] / 256.0) / self.res
        c, r = np.round(x).astype(int), np.round(z).astype(int)
        for dr in range(-2, 3):
            for dc in range(-2, 3):
                rr, cc = r + dr, c + dc
                ok = (rr >= 0) & (cc >= 0) & (rr < out.shape[0]) & (cc < out.shape[1])
                d2 = ((rr - z) ** 2 + (cc - x) ** 2) * self.res ** 2
                np.maximum.at(out, (rr[ok], cc[ok]), (SOIL * np.exp(-d2 / 2.9))[ok])
        return out


def main():
    with open(sys.argv[1], encoding="utf-8") as f:
        cfg = json.load(f)
    root = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
    folder = sys.argv[sys.argv.index("--out") + 1] if "--out" in sys.argv else os.path.join(root, "data", "tracks", cfg["id"])
    g = Ground(cfg, root, folder)
    g.limits()
    g.feet()
    g.car_parks()
    g.relief()
    g.write()


if __name__ == "__main__":
    main()
