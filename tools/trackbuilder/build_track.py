"""Build a playable track package from real-world data.

    python tools/trackbuilder/build_track.py tools/trackbuilder/tracks/<config>.json [--out <folder>]

Stages (downloads are cached under the config's raw_dir, so re-runs are fast):
  1. OpenStreetMap centreline (Overpass API)       -> stitched, cut, rounded, resampled
  2. Elevation, from the source the config names -> road profile, near terrain, far terrain
  3. Terrain is cut/filled to meet the road; bridges span their gaps
  4. Package written to data/tracks/<id>/           -> track.json, centerline.json, *.r16

See docs/TRACK_PIPELINE.md.
"""
import json, math, os, subprocess, sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from elevation import open_source
from osm_road import cumulative, load_ways, project, stitch

# ---------------------------------------------------------------- centreline
def chaikin(p, rounds=3):
    for _ in range(rounds):
        q = 0.75 * p[:-1] + 0.25 * p[1:]
        r = 0.25 * p[:-1] + 0.75 * p[1:]
        mid = np.empty((2 * len(q), 2))
        mid[0::2], mid[1::2] = q, r
        p = np.vstack([p[:1], mid, p[-1:]])
    return p


def resample(p, spacing):
    d = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(p, axis=0).T))])
    s = np.arange(0.0, d[-1], spacing)
    return np.column_stack([np.interp(s, d, p[:, 0]), np.interp(s, d, p[:, 1])])


def gauss_smooth(v, sigma_samples):
    if sigma_samples <= 0.3:
        return v
    n = int(math.ceil(sigma_samples * 3))
    k = np.exp(-0.5 * (np.arange(-n, n + 1) / sigma_samples) ** 2)
    k /= k.sum()
    padded = np.concatenate([np.full(n, v[0]), v, np.full(n, v[-1])])
    return np.convolve(padded, k, mode="valid")


def nearest_index(p, pt):
    return int(np.argmin((p[:, 0] - pt[0]) ** 2 + (p[:, 1] - pt[1]) ** 2))


# ---------------------------------------------------------------- narrow mountain roads
def index_range(line, way_xy, reach=12.0):
    """First and last point of the line beside a map way, or None. The way is followed point by point,
    so on stacked hairpins it cannot land on another leg."""
    hits = []
    for a, b in zip(way_xy[:-1], way_xy[1:]):
        for f in np.linspace(0.0, 1.0, max(2, int(math.dist(a, b) / 3.0))):
            q = (a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f)
            i = nearest_index(line, q)
            if math.dist(line[i], q) < reach:
                hits.append(i)
    if len(hits) < 2:
        return None
    mid = float(np.median(hits))
    long = float(np.hypot(*np.diff(np.asarray(way_xy), axis=0).T).sum())
    hits = [i for i in hits if abs(i - mid) <= long]
    return min(hits), max(hits)


def bridge_gaps(z, spacing, window_m, least_m):
    """Fills hollows shorter than the window: a stream under a bridge or culvert the terrain model has
    cut open. The road's own slope is taken off first, so grades and crests stay as they are, and
    anything shallower than `least_m` is left alone. Returns the heights and how much was filled."""
    trend = gauss_smooth(z, 60.0 / spacing)
    rest = z - trend
    half = int(window_m / spacing) // 2
    wide = lambda v: np.lib.stride_tricks.sliding_window_view(np.pad(v, half, mode="edge"), 2 * half + 1)
    closed = wide(wide(rest).max(axis=1)).min(axis=1)
    fill = closed - rest
    deep = fill > least_m
    out = z.copy()
    i = 0
    while i < len(z):
        if fill[i] <= 0.1:
            i += 1
            continue
        j = i
        while j + 1 < len(z) and fill[j + 1] > 0.1:
            j += 1
        if deep[i:j + 1].any():      # straight across, from edge to edge
            a, b = max(i - 1, 0), min(j + 1, len(z) - 1)
            out[a:b + 1] = np.maximum(np.linspace(z[a], z[b], b - a + 1), z[a:b + 1])
        i = j + 1
    return out, out - z


def side_room(line, reach=20.0):
    """How far the ground beside the road belongs to this point of it, to the left and to the right:
    beyond that another point is nearer, on the inside of a hairpin or on the next leg. Nothing
    built along the road may reach further, or it would fold over itself."""
    n = len(line)
    t = np.gradient(line, axis=0)
    t /= np.hypot(t[:, 0], t[:, 1])[:, None]
    left = np.column_stack([-t[:, 1], t[:, 0]])
    from scipy.spatial import cKDTree
    tree = cKDTree(line)
    room = np.full((2, n), reach)
    for i, others in enumerate(tree.query_ball_point(line, 2.0 * reach)):
        o = np.asarray(others)
        o = o[np.abs(o - i) > 1]
        d = line[o] - line[i]
        across = d @ left[i]
        sq = (d * d).sum(axis=1)
        for side, s in enumerate((across, -across)):
            m = s > 1e-3
            if m.any():
                room[side, i] = min(reach, float((sq[m] / (2.0 * s[m])).min()))
    tight = np.minimum(np.minimum(np.roll(room, 1, axis=1), np.roll(room, -1, axis=1)), room)
    return tight[0], tight[1]


def widest_near(v, k):
    """The largest value within k points."""
    return np.lib.stride_tricks.sliding_window_view(np.pad(v, k, mode="edge"), 2 * k + 1).max(axis=1)


def real_width(line, seen, rc):
    """The road's width at each point, from the flat ribbon in the terrain less its unpaved edges, and
    the room to each side. Lay-bys widen the ribbon but not the road, so the width is a running middle
    value, and only in hairpins may it grow past `widest_m`."""
    from scipy.ndimage import median_filter
    wc = rc["width_m"]
    i = np.arange(len(seen))
    ok = ~np.isnan(seen)
    w = np.interp(i, i[ok], seen[ok]) - wc["edges"]
    k = np.abs(np.gradient(np.unwrap(np.arctan2(*np.gradient(line, axis=0).T[::-1]))))
    bend = np.clip(widest_near(gauss_smooth(k, 3.0), 6) * 14.0 - 0.4, 0.0, 1.0)      # 0 on straights .. 1 in a hairpin
    open_road = np.clip(gauss_smooth(median_filter(w, 41), 8.0), wc["least"], wc["most"])
    hairpin = np.clip(gauss_smooth(median_filter(w, 15), 4.0), open_road, wc["most_in_hairpins"])
    width = gauss_smooth(open_road + (hairpin - open_road) * bend, 4.0)
    room = side_room(line)
    # The inside edge of a hairpin keeps clear of the point the road turns round.
    width = np.minimum(width, 2.0 * (np.minimum(room[0], room[1]) - 0.8))
    width = np.maximum(gauss_smooth(-widest_near(-width, 2), 1.5), wc["least"])
    print(f"  road width {width.min():.1f} to {width.max():.1f} m, half of it under {np.median(width):.1f} m")
    return width, room


def real_bank(line, source, filled, most, spacing):
    """Crossfall in degrees as the terrain model shows it (+ = left edge lower), smoothed along the
    road. Where the road crosses a gap in the terrain it comes from the road on both sides."""
    t = np.gradient(line, axis=0)
    t /= np.hypot(t[:, 0], t[:, 1])[:, None]
    left = np.column_stack([-t[:, 1], t[:, 0]])
    rise = (source.profile(line + left * 1.75, 1.0) - source.profile(line - left * 1.75, 1.0)) / 3.5
    ok = widest_near(filled, 4) < 0.05
    i = np.arange(len(line))
    rise = np.interp(i, i[ok], np.clip(rise[ok], -0.16, 0.16))
    return np.clip(-np.degrees(np.arctan(gauss_smooth(rise, 5.0 / spacing))), -most, most)


def surfaces(line, spans, wanted, epsg, spacing):
    """[name, from, to] in metres for every stretch whose map way has one of the wanted surfaces."""
    out = []
    for _idx, w in spans:
        name = w["tags"].get("surface")
        if name in wanted:
            r = index_range(line, project(w["pts"], epsg))
            if r is not None and r[1] - r[0] >= 2:
                out.append([wanted[name], r[0] * spacing, r[1] * spacing])
    return sorted(out, key=lambda s: s[1])


def pull_through(line, seen, places, epsg, reach=12.0, taper=22.0):
    """Moves the line sideways so that it passes through places read off an aerial photo, where the
    terrain misled it. `places` holds [latitude, longitude, width of the road there]. Between places the
    shift runs smoothly; beyond the last ones it fades out."""
    xy = project([(p[1], p[0]) for p in places], epsg)
    t = np.gradient(line, axis=0)
    t /= np.hypot(t[:, 0], t[:, 1])[:, None]
    left = np.column_stack([-t[:, 1], t[:, 0]])
    at, by = [], []
    for q, p in zip(xy, places):
        i = nearest_index(line, q)
        if math.dist(line[i], q) < reach:
            at.append((i, float((np.array(q) - line[i]) @ left[i]), p[2]))
    at.sort()
    shift, wide, near = np.zeros(len(line)), np.asarray(seen, float).copy(), np.zeros(len(line))
    s = np.arange(len(line), dtype=float)
    k = 0
    while k < len(at):
        j = k
        while j + 1 < len(at) and at[j + 1][0] - at[j][0] < 60:
            j += 1
        group = at[k:j + 1]
        a, b = group[0][0], group[-1][0]
        across = np.interp(s, [g[0] for g in group], [g[1] for g in group])
        out = np.clip(1.0 - np.maximum(a - s, s - b) / taper, 0.0, 1.0)
        shift += across * out * out * (3 - 2 * out)
        near = np.maximum(near, out)
        wide[(s >= a) & (s <= b)] = np.interp(s, [g[0] for g in group], [g[2] for g in group])[(s >= a) & (s <= b)]
        print(f"  pulled {max(abs(g[1]) for g in group):.1f} m sideways at most through {len(group)} places read off the photo")
        k = j + 1
    out = line + left * gauss_smooth(shift, 4.0)[:, None]
    even = np.column_stack([gauss_smooth(out[:, 0], 5.0), gauss_smooth(out[:, 1], 5.0)])      # no kink left where the terrain pulled it
    return out + (even - out) * near[:, None], wide


FILL_SLOPE = 1.5      # an embankment reaches this many metres out for every metre the road was raised


# ---------------------------------------------------------------- main
def main():
    cfg_path = sys.argv[1]
    with open(cfg_path, encoding="utf-8") as f:
        cfg = json.load(f)
    root = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
    raw = os.path.join(root, cfg["raw_dir"])
    os.makedirs(os.path.join(raw, "osm"), exist_ok=True)
    out_dir = os.path.join(root, "data", "tracks", cfg["id"])
    if "--out" in sys.argv:
        out_dir = sys.argv[sys.argv.index("--out") + 1]
    os.makedirs(out_dir, exist_ok=True)
    epsg, rc, tc = cfg["epsg"], cfg["road"], cfg["terrain"]
    spacing = rc["spacing"]
    source = open_source(cfg, raw)

    # 1. Road geometry.
    print("[1/4] road geometry")
    osm_file = os.path.join(raw, "osm", "road.json")
    if not os.path.exists(osm_file):
        b = cfg["osm"]["bbox"]
        subprocess.check_call([sys.executable, os.path.join(os.path.dirname(__file__), "fetch_osm.py"), osm_file,
                               *map(str, b), cfg["osm"]["ref_regex"]])
    ways = load_ways(osm_file)
    if "only" in cfg["osm"]:      # tags a way must have, "!x" for must not be x
        ways = [w for w in ways if all((w["tags"].get(k) != v[1:]) if v.startswith("!") else (w["tags"].get(k) == v)
                                       for k, v in cfg["osm"]["only"].items())]
    lonlat, spans, rest = stitch(ways)
    if rest:
        print(f"  note: {len(rest)} ways were not connected to the main chain and are ignored")
    full = np.array(project(lonlat, epsg))
    full_d = np.array(cumulative([tuple(p) for p in full]))
    start_xy = project([(cfg["start"][1], cfg["start"][0])], epsg)[0]
    i0 = nearest_index(full, start_xy)
    if "direction" in cfg and cfg["direction"] == "reverse":
        full, i0 = full[::-1], len(full) - 1 - i0
        full_d = full_d[-1] - full_d[::-1]
    want0 = full_d[i0] - rc.get("extra", 0) - cfg["lead_in_m"] - 60
    want1 = full_d[i0] + cfg["length_m"] + cfg["run_out_m"] + 60
    m = (full_d >= want0) & (full_d <= want1)
    seen_width = None
    if "refine" in rc:
        # Tight bends: rounding the corners would cut them, so the line is put on the road itself.
        import refine
        fc = rc["refine"]
        rough = refine.resample(full[m], 1.0)
        bx0, by0 = np.floor(rough.min(axis=0)) - 40
        bx1, by1 = np.ceil(rough.max(axis=0)) + 40
        ground = source.grid(bx0 - 0.5, by0 - 0.5, bx1 + 0.5, by1 + 0.5, 1.0, "road")
        distrust = [(*project([(p[1], p[0])], epsg)[0], p[2]) for p in fc.get("rebuilt", [])]
        line, seen_width, _ = refine.refine(rough, ground.data, bx0, by1, np.zeros(len(rough), bool), distrust)
        if spacing != 1.0:
            raise SystemExit("refine needs a spacing of 1 m")
        if "through" in rc:
            line, seen_width = pull_through(line, seen_width, rc["through"], epsg)
    else:
        line = resample(chaikin(full[m]), spacing)
        sig = rc["path_smooth_m"] / spacing
        line = np.column_stack([gauss_smooth(line[:, 0], sig), gauss_smooth(line[:, 1], sig)])
        line = resample(line, spacing)
    s_idx = nearest_index(line, start_xy)
    first = max(0, s_idx - int(cfg["lead_in_m"] / spacing))
    last = min(len(line), s_idx + int((cfg["length_m"] + cfg["run_out_m"]) / spacing) + 1)
    line = line[first:last]
    if seen_width is not None:
        seen_width = seen_width[first:last]
    start_dist = (s_idx - first) * spacing
    finish_dist = start_dist + cfg["length_m"]
    n = len(line)
    dist = np.arange(n) * spacing
    print(f"  {n} points, {dist[-1] / 1000:.2f} km including lead-in and run-out")

    bridges = []
    for idx, w in spans:
        if "bridge" in w["tags"]:
            a = nearest_index(line, full[idx] if "direction" not in cfg else full[len(full) - 1 - idx])
            pts = np.array(project(w["pts"], epsg))
            a, b = sorted((nearest_index(line, pts[0]), nearest_index(line, pts[-1])))
            if seen_width is not None:
                a, b = index_range(line, pts) or (0, 0)
            if b - a >= 2:
                bridges.append([a, b, w["tags"].get("name", "")])
    print(f"  {len(bridges)} bridges")

    # 2. Elevation.
    print("[2/4] elevation")
    z = source.profile(line, rc["profile_res_m"]).astype(np.float64)
    if "gap_fill_m" in rc:
        # Beside the line too: a wheel track's width of ground, so one odd height does not count.
        t = np.gradient(line, axis=0)
        t /= np.hypot(t[:, 0], t[:, 1])[:, None]
        z = np.median([z] + [source.profile(line + np.column_stack([-t[:, 1], t[:, 0]]) * o, 1.0) for o in (-1.5, -0.75, 0.75, 1.5)], axis=0)
    pad = int(rc.get("bridge_pad_m", 30.0) / spacing)
    for a, b, _name in bridges:   # decks span straight between the abutments
        a2, b2 = max(0, a - pad), min(n - 1, b + pad)
        z[a2:b2 + 1] = np.linspace(z[a2], z[b2], b2 - a2 + 1)
    filled = np.zeros(n)
    if "gap_fill_m" in rc:
        z, filled = bridge_gaps(z, spacing, rc["gap_fill_m"], 0.35)
        print(f"  {int((np.diff((filled > 0).astype(int)) == 1).sum())} gaps in the terrain spanned, "
              f"{filled.max():.1f} m deep at most")
    else:
        # Fill short dips (culverts, untagged bridges, centreline drifting off a cliff bench):
        # a running maximum followed by a running minimum removes any dip narrower than the window.
        win = int(rc.get("dip_fill_m", 60.0) / spacing) | 1
        half = win // 2
        padded = np.concatenate([np.full(half, z[0]), z, np.full(half, z[-1])])
        z_max = np.lib.stride_tricks.sliding_window_view(padded, win).max(axis=1)
        padded = np.concatenate([np.full(half, z_max[0]), z_max, np.full(half, z_max[-1])])
        z = np.lib.stride_tricks.sliding_window_view(padded, win).min(axis=1)
    z = gauss_smooth(z, rc["elevation_smooth_m"] / spacing)

    heading = np.unwrap(np.arctan2(np.gradient(line[:, 1]), np.gradient(line[:, 0])))
    curvature = gauss_smooth(np.gradient(heading) / spacing, 10.0 / spacing)   # + = left turn
    bank = np.clip(curvature * rc["bank_gain"], -rc["max_bank_deg"], rc["max_bank_deg"])
    width, room = np.full(n, float(rc["width"])), None
    if seen_width is not None:
        width, room = real_width(line, seen_width, rc)
        bank = real_bank(line, source, filled, rc["max_bank_deg"], spacing)

    cells = tc["chunk_cells"]
    res = tc["near_res_m"]
    block = cells * res
    mg = tc["near_margin_m"]
    nx0 = math.floor((line[:, 0].min() - mg) / block) * block
    ny0 = math.floor((line[:, 1].min() - mg) / block) * block
    nx1 = math.ceil((line[:, 0].max() + mg) / block) * block + res
    ny1 = math.ceil((line[:, 1].max() + mg) / block) * block + res
    near = source.grid(nx0, ny0, nx1, ny1, res, "near")
    fres, fm = tc["far_res_m"], tc["far_margin_m"]
    fx0, fy0 = math.floor((nx0 - fm) / fres) * fres, math.floor((ny0 - fm) / fres) * fres
    fx1, fy1 = math.ceil((nx1 + fm) / fres) * fres, math.ceil((ny1 + fm) / fres) * fres
    far = source.grid(fx0, fy0, fx1, fy1, fres, "far")

    # 3. Fit the terrain to the road.
    print("[3/4] fitting terrain to the road")
    h = near.data.copy()
    rows, cols = h.shape
    best_d = np.full(h.shape, 1e9, np.float32)
    best_z = np.zeros(h.shape, np.float32)
    best_i = np.zeros(h.shape, np.int32)
    reach = width.max() * 0.5 + rc["shoulder_m"] + rc["blend_m"] + FILL_SLOPE * filled.max()
    k = int(math.ceil(reach / res)) + 1
    on_bridge = np.zeros(n, bool)
    for a, b, _name in bridges:
        on_bridge[a:b + 1] = True
    for i in range(n):
        if on_bridge[i]:
            continue
        c = int((line[i, 0] - nx0) / res)
        r = int((ny1 - line[i, 1]) / res)
        r0, r1, c0, c1 = max(0, r - k), min(rows, r + k + 1), max(0, c - k), min(cols, c + k + 1)
        if r0 >= r1 or c0 >= c1:
            continue
        cx = nx0 + (np.arange(c0, c1) + 0.5) * res
        cy = ny1 - (np.arange(r0, r1) + 0.5) * res
        d = np.hypot(cx[None, :] - line[i, 0], cy[:, None] - line[i, 1]).astype(np.float32)
        sub_d = best_d[r0:r1, c0:c1]
        closer = d < sub_d
        sub_d[closer] = d[closer]
        best_z[r0:r1, c0:c1][closer] = z[i]
        best_i[r0:r1, c0:c1][closer] = i
    # Every cell goes with the nearest point of the road, so between two legs of a hairpin each side
    # of the bank meets its own leg.
    flat = width[best_i] * 0.5 + rc["shoulder_m"] if room is not None else rc["width"] * 0.5 + rc["shoulder_m"]
    wide = rc["blend_m"] + FILL_SLOPE * widest_near(filled, 6)[best_i] if room is not None else rc["blend_m"]
    t = np.clip((best_d - flat) / wide, 0.0, 1.0)
    t = t * t * (3 - 2 * t)
    touched = best_d < 1e8
    h[touched] = ((best_z - rc.get("terrain_drop_m", 0.6)) * (1 - t) + h * t)[touched]
    # Sea: push anything at or below the waterline well under the sea plane.
    # Water surfaces in the source data sit at slightly different levels per survey, so anything
    # below water_below counts as sea and the sea plane is drawn at sea_level.
    sea = cfg.get("sea", {}) or {}
    sea_level = sea.get("level_m", 0.9)
    water_below = sea.get("water_below_m", 1.3)

    def soften_coast(raw, out, radius_m, cell, keep=None):
        """Replace the stair-stepped waterline with a smooth seabed that slopes away from the shore."""
        land = (raw >= water_below).astype(np.float32)
        k = max(1, int(radius_m / cell))
        for _ in range(3):   # three box blurs approximate a Gaussian
            c = np.cumsum(np.pad(land, ((0, 0), (k + 1, k)), mode="edge"), axis=1)
            land = (c[:, 2 * k + 1:] - c[:, :-(2 * k + 1)]) / (2 * k + 1)
            c = np.cumsum(np.pad(land, ((k + 1, k), (0, 0)), mode="edge"), axis=0)
            land = (c[2 * k + 1:, :] - c[:-(2 * k + 1), :]) / (2 * k + 1)
        shore = np.clip(land * 2.0, 0.0, 1.0)          # 1 at the waterline and inland, 0 far out
        seabed = sea_level + 0.3 - 9.0 * (1.0 - shore) ** 1.5
        water = raw < water_below
        if keep is not None:
            water &= ~keep
        out[water] = seabed[water]
        return out

    if cfg.get("sea", {}) is None:      # no sea anywhere near
        fh = far.data
    else:
        h = soften_coast(near.data, h, 28.0, res, touched)
        fh = soften_coast(far.data, far.data.copy(), 60.0, fres)

    # 4. Write the package.
    print("[4/4] writing package")
    ox, oy = float(round(line[int(start_dist / spacing), 0])), float(round(line[int(start_dist / spacing), 1]))

    def write_r16(name, arr):
        off = -20.0
        scale = max(0.02, (float(arr.max()) - off) / 65000.0)
        q = np.clip(np.round((arr - off) / scale), 0, 65535).astype("<u2")
        q.tofile(os.path.join(out_dir, name))
        return {"file": name, "rows": int(arr.shape[0]), "cols": int(arr.shape[1]),
                "height_offset": off, "height_scale": scale}

    near_meta = write_r16("terrain_near.r16", h)
    near_meta.update({"res": res, "x": nx0 + res * 0.5 - ox, "z": -(ny1 - res * 0.5 - oy), "chunk_cells": cells})
    far_meta = write_r16("terrain_far.r16", fh)
    far_meta.update({"res": fres, "x": fx0 + fres * 0.5 - ox, "z": -(fy1 - fres * 0.5 - oy)})

    centre = {
        "spacing": spacing,
        "x": [round(float(v - ox), 2) for v in line[:, 0]],
        "y": [round(float(v), 2) for v in z],
        "z": [round(float(-(v - oy)), 2) for v in line[:, 1]],
        "bank_deg": [round(float(v), 2) for v in bank],
    }
    if room is not None:
        centre["width"] = [round(float(v), 2) for v in width]
        centre["room_left"] = [round(float(v), 2) for v in room[0]]
        centre["room_right"] = [round(float(v), 2) for v in room[1]]
    with open(os.path.join(out_dir, "centerline.json"), "w", encoding="utf-8") as f:
        json.dump(centre, f, separators=(",", ":"))

    every = cfg["checkpoint_every_m"]
    track = {
        "id": cfg["id"], "name": cfg["name"],
        "length_m": cfg["length_m"], "road_width": rc["width"],
        "start_dist": start_dist, "finish_dist": finish_dist,
        "checkpoints": [start_dist + d for d in range(every, int(cfg["length_m"]), every)],
        "bridges": [[a * spacing, b * spacing, name] for a, b, name in bridges],
        "sea_level": sea_level,
        "origin": {"epsg": epsg, "easting": ox, "northing": oy},
        "centerline": "centerline.json",
        "terrain_near": near_meta, "terrain_far": far_meta,
        "attribution": cfg["attribution"],
    }
    if cfg.get("sea", {}) is None:
        del track["sea_level"]
    if "surface_tags" in rc:
        track["surfaces"] = surfaces(line, spans, rc["surface_tags"], epsg, spacing)
        for name in sorted({s[0] for s in track["surfaces"]}):
            parts = [s for s in track["surfaces"] if s[0] == name]
            print(f"  {len(parts)} stretches of {name}, {sum(s[2] - s[1] for s in parts):.0f} m")
    track.update(cfg.get("game", {}))      # how the game treats the track: see docs/TRACK_PIPELINE.md
    with open(os.path.join(out_dir, "track.json"), "w", encoding="utf-8") as f:
        json.dump(track, f, indent=2, ensure_ascii=room is None)
    grade = np.abs(np.gradient(z) / spacing) * 100
    print(f"  road height {z.min():.0f} to {z.max():.0f} m, max grade {grade.max():.1f} %, "
          f"tightest radius {1 / np.abs(curvature).max():.0f} m")
    print(f"  near terrain {h.shape[1]} x {h.shape[0]} at {res} m, far {fh.shape[1]} x {fh.shape[0]} at {fres} m")
    here = os.path.dirname(os.path.abspath(__file__))
    if "cover" in cfg:      # what grows and lies on the ground, from the laser scan's points and a photo
        extra = ["--out", out_dir] if "--out" in sys.argv else []
        for tool in ("pointcloud.py", "build_cover.py"):
            print("[cover]", tool, flush=True)
            subprocess.check_call([sys.executable, os.path.join(here, tool), cfg_path, *extra])
    if "places" in cfg:     # huts, car parks, streams, hairpin numbers and the faces of the signs
        print("[places]", flush=True)
        extra = [out_dir] if "--out" in sys.argv else []
        subprocess.check_call([sys.executable, os.path.join(here, "build_places.py"), cfg_path, *extra])
        subprocess.check_call([sys.executable, os.path.join(here, "..", "signbuilder", "build_signs.py"), out_dir])
    if "ground" in cfg:     # the ground beside the road, in detail: last, as it goes round the car parks
        print("[ground]", flush=True)
        subprocess.check_call([sys.executable, os.path.join(here, "build_ground.py"), cfg_path, *(["--out", out_dir] if "--out" in sys.argv else [])])
    print("done:", out_dir)


if __name__ == "__main__":
    main()
