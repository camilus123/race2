"""Which bushes and which grass nobody on the drive can ever see: those behind the brow of a hill, behind a house or deep in a thicket.
They are left out, for each would still cost the graphics card its share. Used by green_low.py. (For the trees it saved nothing.)"""
from green_ground import *
import numba, pickle
from scipy.spatial import cKDTree

DOT = 1.0                             # metres of a dot of the maps
EVERY = 6                             # metres of road from one place to look from to the next
EYES = (1.0, 3.4)                     # metres above the road: the bumper's camera, and higher than the one far behind the car
THROUGH = 5.0                         # metres of a thicket nobody looks through


@numba.njit(parallel=True, cache=False)
def seen(tx, ty, tz, own, reach, start, near, ex, ey, ez, ground, house, leaves, x0, y1):
    """For each place whether one of the eyes sees it. `own`: metres around it that hide nothing; `near`: the eyes in reach, from start[i] on."""
    out = np.zeros(len(tx), np.bool_)
    h, w = ground.shape
    for i in numba.prange(len(tx)):
        for j in range(start[i], start[i + 1]):
            for up in range(ez.shape[1]):
                e = near[j]
                dx, dy, dz = ex[e] - tx[i], ey[e] - ty[i], ez[e, up] - tz[i]
                far = np.sqrt(dx * dx + dy * dy)
                if far > reach:
                    continue
                n = int(far / DOT)
                deep, free = 0.0, True
                for k in range(int(own[i] / DOT) + 1, n - 1):
                    s = k / n
                    c, r = int((tx[i] + dx * s - x0) / DOT), int((y1 - ty[i] - dy * s) / DOT)
                    if r < 0 or c < 0 or r >= h or c >= w:
                        continue
                    z = tz[i] + dz * s
                    if z < ground[r, c] - .25 or z < house[r, c]:
                        free = False
                        break
                    if z < leaves[r, c]:
                        deep += DOT
                        if deep > THROUGH:
                            free = False
                            break
                if free:
                    out[i] = True
                    break
            if out[i]:
                break
    return out


class Seen:
    def __init__(self, D, C):
        """The heights of what may stand in the way."""
        numba.set_num_threads(min(4, numba.get_num_threads()))
        self.D, self.C = D, C
        self.G = G = Grid(D, DOT)
        c, r = np.meshgrid(np.arange(G.w), np.arange(G.h))
        self.ground = np.concatenate([D.height(*G.place(r[a:a + 256], c[a:a + 256])) for a in range(0, G.h, 256)]).astype(np.float32)
        b = pickle.load(open(os.path.join(OUT, "city_shapes.pkl"), "rb"))
        o = load()[1]["origin"]
        o = np.array([o["easting"], o["northing"]])
        tall = np.zeros((G.h, G.w), np.uint8)
        for q in b:                           # lower than they are: a roof slopes
            G.draw([shapely.transform(q["poly"], lambda p: p - o).buffer(-.5)], tall, int(np.clip(q["height"] * .6, 1, 200)))
        self.house = np.where(tall > 0, self.ground + tall, -1e6).astype(np.float32)
        self.leaves = np.full((G.h, G.w), -1e6, np.float32)
        i = np.arange(0, C.R.n - 1, EVERY)
        i = i[~C.under[i]]
        p, way = C.R.p[i], C.R.p[np.minimum(i + 1, C.R.n - 1)] - C.R.p[np.maximum(i - 1, 0)]
        way /= np.linalg.norm(way, axis=1)[:, None]
        side = np.column_stack([-way[:, 1], way[:, 0]]) * (C.R.w[i] / 2 - .5)[:, None]
        self.eyes = np.concatenate([p + side, p - side])
        self.high = np.concatenate([C.R.z[i], C.R.z[i]])[:, None] + np.array(EYES)

    def add_leaves(self, x, y, tall, wide):
        z = self.D.height(x, y) + tall * .72
        for dx, dy in ((0, 0), (.3, 0), (-.3, 0), (0, .3), (0, -.3)):
            r, c = self.G.cell(x + dx * wide, y + dy * wide)
            np.maximum.at(self.leaves, (r, c), z.astype(np.float32))

    def look(self, x, y, z, own, reach):
        tree = cKDTree(self.eyes)
        out = np.zeros(len(x), bool)
        for a in range(0, len(x), 25000):
            m = slice(a, a + 25000)
            near = tree.query_ball_point(np.column_stack([x[m], y[m]]), reach, workers=4)
            start = np.concatenate([[0], np.cumsum([len(q) for q in near])])
            near = np.concatenate([np.asarray(q, np.int64) for q in near]) if start[-1] else np.zeros(0, np.int64)
            out[m] = seen(np.asarray(x[m], float), np.asarray(y[m], float), np.asarray(z[m], float), np.broadcast_to(own, np.shape(x))[m].astype(float), reach, start, near,
                          self.eyes[:, 0], self.eyes[:, 1], self.high, self.ground, self.house, self.leaves, self.G.x0, self.G.y1)
        return out

    def plants(self, x, y, tall, wide, reach):
        """Its top, and either side of it a little lower."""
        z = self.D.height(x, y)
        out = self.look(x, y, z + tall, wide * .5 + .5, reach)
        for dx, dy in ((.45, 0), (-.45, 0), (0, .45), (0, -.45)):
            k = np.nonzero(~out)[0]
            out[k] = self.look(x[k] + dx * wide[k], y[k] + dy * wide[k], z[k] + tall[k] * .7, wide[k] * .5 + .5, reach)
        return out
