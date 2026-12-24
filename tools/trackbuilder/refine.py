"""Puts a map line onto the real road, using a 1 m terrain model.

On a hillside a road shows in the terrain as a flat ribbon between a cut bank and a drop. At every
metre of the line a cross-section of the ground's steepness is taken, averaged along the road, and
followed outwards from the flattest place near the line until the ground turns steep. The middle of
the ribbon is the road and its width the most the road can be. Lay-bys and flat meadows make the
ribbon wider than any road, so there only the edge that can be seen counts, or neither.
"""
import numpy as np
from scipy.linalg import solveh_banded
from scipy.ndimage import gaussian_filter1d, map_coordinates, median_filter
from scipy.spatial import cKDTree

ACROSS = np.arange(-12.0, 12.01, 0.25)


def resample(p, spacing):
    d = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(p, axis=0).T))])
    s = np.linspace(0.0, d[-1], int(round(d[-1] / spacing)) + 1)
    return np.column_stack([np.interp(s, d, p[:, 0]), np.interp(s, d, p[:, 1])])


def normals(line):
    t = np.gradient(line, axis=0)
    t /= np.maximum(np.hypot(t[:, 0], t[:, 1]), 1e-6)[:, None]
    return np.column_stack([-t[:, 1], t[:, 0]])     # to the left


def curvature(line, spacing):
    """Signed, + = left turn, from the change of heading."""
    t = np.gradient(line, axis=0)
    return np.gradient(np.unwrap(np.arctan2(t[:, 1], t[:, 0]))) / spacing


def sections(field, x0, y1, line):
    """field values across the line: one row per point, columns ACROSS metres to the left."""
    n = normals(line)
    x = line[:, 0][:, None] + n[:, 0][:, None] * ACROSS
    y = line[:, 1][:, None] + n[:, 1][:, None] * ACROSS
    return map_coordinates(field, [y1 - y, x - x0], order=1, mode="nearest")


def ribbon(slope, x0, y1, line, steep, along_m, bridge):
    """Left and right edge of the flat ribbon (metres, + = left) and whether each was really seen."""
    s = gaussian_filter1d(sections(slope, x0, y1, line), along_m, axis=0)
    # A road-wide window finds the flattest place near the line.
    k = int(round(4.0 / 0.25))
    flat = np.apply_along_axis(lambda r: np.convolve(r, np.ones(k) / k, mode="same"), 1, np.minimum(s, 1.0))
    seeds = np.abs(ACROSS) <= 4.0
    cost = flat[:, seeds] + 0.012 * np.abs(ACROSS[seeds])
    seed = np.where(seeds)[0][np.argmin(cost, axis=1)]
    n = len(line)
    left, right = np.zeros(n), np.zeros(n)
    left_ok, right_ok = np.zeros(n, bool), np.zeros(n, bool)
    for i in range(n):
        j = seed[i]
        a = j
        while a + 1 < len(ACROSS) and s[i, a + 1] < steep:
            a += 1
        b = j
        while b - 1 >= 0 and s[i, b - 1] < steep:
            b -= 1
        left[i], right[i] = ACROSS[a], ACROSS[b]
        left_ok[i] = a + 1 < len(ACROSS) and not bridge[i]
        right_ok[i] = b > 0 and not bridge[i]
    return left, right, left_ok, right_ok


def smooth_path(target, weight, stiff):
    """The line that stays close to `target` where `weight` is high while its curvature changes as
    gently as it can. Unlike a blur it does not pull hairpins inwards: a circle has no change of
    curvature to smooth away. `stiff` 1000 rounds off anything shorter than about 20 m."""
    n = len(target)
    d = np.zeros((4, n))
    for k, c in enumerate((-1.0, 3.0, -3.0, 1.0)):
        for j, e in enumerate((-1.0, 3.0, -3.0, 1.0)):
            if j >= k:
                d[3 - (j - k), j:n - 3 + j] += stiff * c * e
    d[3] += weight
    return np.column_stack([solveh_banded(d, weight * target[:, k]) for k in (0, 1)])


def refine(line, dem, x0, y1, bridge, distrust=(), typical=6.0, widest=8.0, widest_bend=12.0, steep=0.33, rounds=6, stiff=1000.0):
    """`line` at 1 m spacing, `dem` 1 m heights with sample (0, 0) at (x0, y1), north up.
    `distrust` holds [x, y, radius] of places where the road was rebuilt after the terrain was
    measured, so the map line stands. Returns the corrected line (still 1 m), the ribbon's width at
    each point (NaN where unseen) and which points of the line are bridges."""
    gy, gx = np.gradient(dem.astype(np.float64))
    slope = np.hypot(gx, gy)
    start, tree = line, cKDTree(line)
    for r in range(rounds):
        left, right, lo, ro = ribbon(slope, x0, y1, line, steep, 2.0, bridge)
        w = left - right
        bent = gaussian_filter1d(np.abs(curvature(line, 1.0)), 4.0) > 1.0 / 16.0
        both = lo & ro & (w > 3.0) & (w <= np.where(bent, widest_bend, widest))
        for x, y, radius in distrust:
            both &= np.hypot(line[:, 0] - x, line[:, 1] - y) > radius
        # The usual width hereabouts, for the places where one edge is lost in a lay-by.
        usual = gaussian_filter1d(median_filter(_fill(np.where(both, w, np.nan), typical), 61), 10)
        by_l, by_r = left - usual / 2, right + usual / 2
        can_l, can_r = ~both & lo & (np.abs(left) < 8.0), ~both & ro & (np.abs(right) < 8.0)
        for x, y, radius in distrust:
            far = np.hypot(line[:, 0] - x, line[:, 1] - y) > radius
            can_l &= far
            can_r &= far
        # One edge only: the edge that asks for the smaller move from here.
        use_l = can_l & (~can_r | (np.abs(by_l) <= np.abs(by_r)))
        use_r = can_r & ~use_l
        off, sure = np.zeros(len(line)), np.zeros(len(line))
        off[both], sure[both] = ((left + right) / 2)[both], 1.0
        off[use_l], sure[use_l] = by_l[use_l], 0.2
        off[use_r], sure[use_r] = by_r[use_r], 0.2
        seen = line + normals(line) * np.clip(off, -3.0, 3.0)[:, None]
        # Everywhere the map pulls a little, so where nothing is seen its line stands.
        q = start[tree.query(line)[1]]
        weight = sure + 0.2
        moved = smooth_path((seen * sure[:, None] + q * 0.2) / weight[:, None], weight, stiff)
        step = np.hypot(*(moved - line).T)
        # Back to 1 m steps, with the widths and bridges carried along.
        d = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(moved, axis=0).T))])
        s = np.linspace(0.0, d[-1], int(round(d[-1])) + 1)
        line = np.column_stack([np.interp(s, d, moved[:, 0]), np.interp(s, d, moved[:, 1])])
        near = np.clip(np.searchsorted(d, s), 0, len(d) - 1)
        width, bridge = np.where(both, w, np.nan)[near], bridge[near]
    far = tree.query(line)[0]
    print(f"  both edges of the road seen on {both.mean() * 100:.0f} % of it; last round moved the line {step.mean():.2f} m on average")
    print(f"  the map line was off the road by {far.mean():.1f} m on average, {np.percentile(far, 95):.1f} m at the 95th percentile, {far.max():.1f} m at most")
    return line, width, bridge


def _fill(v, default):
    ok = ~np.isnan(v)
    if not ok.any():
        return np.full(len(v), default)
    i = np.arange(len(v))
    return np.interp(i, i[ok], v[ok])
