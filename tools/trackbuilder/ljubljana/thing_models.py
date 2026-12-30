"""Shapes of what stands in the streets, made of boxes, tubes and plates: lamps, traffic lights, signs, benches,
shelters, masts, trains. A model stands on the origin, y up, its front looks along +z; seen from there +x is on the
right. Every corner has a colour (sRGB) and says what it is made of, see WHAT and shaders/things.gdshader."""
import numpy as np

PAINT, STEEL, RUBBER, FACE, LAMP, SIGNAL, WOOD, CONCRETE, LIT_FACE, TRAIN_GLASS, GRIP = range(11)
GLASS, WIRE, BARS, FROSTED = range(4)               # of what one can see through

GREY, DARK, WHITE = (.60, .62, .62), (.13, .14, .15), (.90, .90, .88)
ZINC = (.66, .68, .68)


class Model:
    def __init__(self):
        self.parts = {False: [], True: []}          # solid and clear: [(v, n, c, uv, what), ...] of triangles
        self.solid = []                             # boxes that stop a car: x0, x1, y0, y1, z0, z1

    def tri(self, v, n, c, uv, what, clear=False):
        v = np.asarray(v, float)
        k = len(v)
        n, c = np.broadcast_to(np.asarray(n, float), (k, 3)), np.broadcast_to(np.asarray(c, float), (k, 3))
        self.parts[clear].append((v, n, c, np.broadcast_to(np.asarray(uv, float), (k, 2)), np.full(k, float(what))))

    def quad(self, a, b, c, d, colour, what=PAINT, uv=((0, 1), (1, 1), (1, 0), (0, 0)), clear=False):
        """Corners counterclockwise as seen: bottom left, bottom right, top right, top left."""
        p = np.array([a, b, c, d], float)
        n = np.cross(p[1] - p[0], p[2] - p[0])
        n /= max(np.linalg.norm(n), 1e-9)
        i = [0, 1, 2, 0, 2, 3]
        self.tri(p[i], n, colour, np.array(uv, float)[i], what, clear)

    def box(self, x0, x1, y0, y1, z0, z1, colour, what=PAINT, skip="", clear=False):
        q = self.quad
        w, h, d = x1 - x0, y1 - y0, z1 - z0
        face = lambda a, b: ((0, b), (a, b), (a, 0), (0, 0))
        if "f" not in skip: q((x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1), colour, what, face(w, h), clear)
        if "b" not in skip: q((x1, y0, z0), (x0, y0, z0), (x0, y1, z0), (x1, y1, z0), colour, what, face(w, h), clear)
        if "r" not in skip: q((x1, y0, z1), (x1, y0, z0), (x1, y1, z0), (x1, y1, z1), colour, what, face(d, h), clear)
        if "l" not in skip: q((x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0), colour, what, face(d, h), clear)
        if "t" not in skip: q((x0, y1, z1), (x1, y1, z1), (x1, y1, z0), (x0, y1, z0), colour, what, face(w, d), clear)
        if "u" not in skip: q((x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1), colour, what, face(w, d), clear)
        return self

    def tube(self, p, q, r0, r1=None, colour=ZINC, what=STEEL, sides=6, cap=False):
        """A round bar from p to q."""
        r1 = r0 if r1 is None else r1
        p, q = np.array(p, float), np.array(q, float)
        w = (q - p) / max(np.linalg.norm(q - p), 1e-9)
        a = np.cross(w, (0, 0, 1) if abs(w[2]) < .9 else (1, 0, 0))
        a /= np.linalg.norm(a)
        b = np.cross(w, a)
        t = np.linspace(0, 2 * np.pi, sides + 1)
        n = np.cos(t)[:, None] * a + np.sin(t)[:, None] * b
        lo, hi = p + n * r0, q + n * r1
        i = np.arange(sides)
        v = np.stack([lo[i], hi[i + 1], hi[i], lo[i], lo[i + 1], hi[i + 1]], 1).reshape(-1, 3)
        m = np.stack([n[i], n[i + 1], n[i], n[i], n[i + 1], n[i + 1]], 1).reshape(-1, 3)
        long = np.linalg.norm(q - p)
        u = np.stack([t[i] * r0, t[i + 1] * r0, t[i] * r0, t[i] * r0, t[i + 1] * r0, t[i + 1] * r0], 1).reshape(-1)
        h = np.tile([0, long, long, 0, 0, long], sides)
        order = np.arange(len(v)).reshape(-1, 3)
        f = np.cross(v[1] - v[0], v[2] - v[0])
        if f @ m[0] < 0:
            order = order[:, ::-1]
        order = order.ravel()
        self.tri(v[order], m[order], colour, np.column_stack([u, h])[order], what)
        if cap:
            self.disc(q, w, r1, colour, what, sides)
        return self

    def disc(self, at, facing, r, colour, what=PAINT, sides=12, uv=None, turn=0.0):
        at, w = np.array(at, float), np.array(facing, float)
        w = w / np.linalg.norm(w)
        up = np.array([0, 1., 0]) if abs(w[1]) < .9 else np.array([0, 0, -1.])
        x = np.cross(up, w)
        x /= np.linalg.norm(x)
        y = np.cross(w, x)
        t = np.linspace(0, 2 * np.pi, sides + 1) + turn
        rim = at + np.cos(t)[:, None] * x * r + np.sin(t)[:, None] * y * r
        i = np.arange(sides)
        v = np.stack([np.tile(at, (sides, 1)), rim[i], rim[i + 1]], 1).reshape(-1, 3)
        if uv is None:
            c = np.column_stack([.5 + .5 * np.cos(t), .5 - .5 * np.sin(t)])
            uvs = np.stack([np.full((sides, 2), .5), c[i], c[i + 1]], 1).reshape(-1, 2)
        else:
            uvs = uv
        self.tri(v, w, colour, uvs, what)
        return self

    def stop(self, *box):
        self.solid.append(box)
        return self

    def arrays(self, clear=False):
        p = self.parts[clear]
        if not p:
            return None
        return [np.concatenate([q[k] for q in p]) for k in range(5)]

    def add(self, other, move=(0, 0, 0), turn=0.0, scale=(1, 1, 1)):
        """Another model in this one, turned about the upright axis."""
        c, s = np.cos(turn), np.sin(turn)
        B = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
        for clear in (False, True):
            for v, n, col, uv, w in other.parts[clear]:
                self.parts[clear].append(((v * scale) @ B.T + move, n @ B.T, col, uv, w))
        return self


# ---------------------------------------------------------------- lamps
HEAD = {}           # where the light comes out of each kind: (height, metres in front)


def lamp(high, reach, double=False, colour=ZINC, thick=.085):
    m = Model()
    m.tube((0, -.5, 0), (0, 1.1, 0), thick * 1.35, thick * 1.3, colour, sides=8)
    m.tube((0, 1.1, 0), (0, high, 0), thick, thick * .55, colour, sides=8, cap=True)
    for s in ((1, -1) if double else (1,)):
        last = (0, high - .25, 0)
        for t in (.35, .7, 1.0):
            now = (0, high - .25 + .55 * np.sin(t * np.pi / 2), s * reach * t)
            m.tube(last, now, .034, .03, colour, sides=6)
            last = now
        z0, z1 = sorted((s * (reach - .12), s * (reach + .62)))
        y = high + .30
        m.box(-.15, .15, y - .04, y + .05, z0, z1, (.42, .44, .45), PAINT, skip="u")
        m.box(-.06, .06, y + .05, y + .09, z0 + .1, z1 - .3, (.36, .38, .39), PAINT, skip="u")
        m.quad((-.15, y - .04, z0), (.15, y - .04, z0), (.15, y - .04, z1), (-.15, y - .04, z1), (.36, .38, .39))
        m.quad((-.11, y - .045, z0 + .12), (.11, y - .045, z0 + .12), (.11, y - .045, z1 - .06), (-.11, y - .045, z1 - .06), (.8, .8, .78), LAMP)
    m.stop(-.12, .12, -.3, 3.0, -.12, .12)
    m.head = (high + .25, reach + .25)
    return m


def lamp_top(high=4.6):
    """A post in a park or on a footpath, the light on its top."""
    m = Model()
    c = (.20, .22, .22)
    m.tube((0, -.5, 0), (0, .8, 0), .075, .07, c, PAINT, 8)
    m.tube((0, .8, 0), (0, high - .35, 0), .045, .038, c, PAINT, 8)
    m.tube((0, high - .35, 0), (0, high - .05, 0), .10, .17, (.85, .85, .82), LAMP, 10)
    m.tube((0, high - .05, 0), (0, high + .03, 0), .29, .20, c, PAINT, 12, cap=True)
    m.disc((0, high - .05, 0), (0, -1, 0), .29, (.5, .5, .5), PAINT, 12)
    m.stop(-.09, .09, -.3, 3.0, -.09, .09)
    m.head = (high - .1, 0.0)
    return m


def lamp_wall():
    """On a bracket at a house; stands for itself 7 m up."""
    m = Model()
    m.tube((0, 6.6, -.05), (0, 7.0, .9), .025, .022, sides=6)
    m.box(-.13, .13, 6.96, 7.05, .8, 1.4, (.42, .44, .45), PAINT, skip="u")
    m.quad((-.13, 6.96, .8), (.13, 6.96, .8), (.13, 6.96, 1.4), (-.13, 6.96, 1.4), (.8, .8, .78), LAMP)
    m.head = (6.95, 1.1)
    return m


# ---------------------------------------------------------------- traffic lights
def signal_head(m, x, y, z, board=False):
    """Red, amber and green, the red lamp's middle 0.32 above y."""
    if board:
        m.box(x - .33, x + .33, y - .62, y + .62, z - .03, z - .01, WHITE, PAINT, skip="b")
        m.quad((x + .33, y - .62, z - .03), (x - .33, y - .62, z - .03), (x - .33, y + .62, z - .03), (x + .33, y + .62, z - .03), (.16, .17, .17))
        m.quad((x - .29, y - .58, z - .008), (x + .29, y - .58, z - .008), (x + .29, y + .58, z - .008), (x - .29, y + .58, z - .008), (.03, .03, .03))
    m.box(x - .15, x + .15, y - .47, y + .47, z - .02, z + .14, (.035, .037, .037), RUBBER)
    for k, dy in enumerate((.31, 0.0, -.31)):
        m.disc((x, y + dy, z + .145), (0, 0, 1), .105, (1, 1, 1), SIGNAL, 14, uv=(k + .5, 0))
        for a0, a1 in ((20, 90), (90, 160)):                     # the hood
            p = [(x + .118 * np.cos(np.radians(a)), y + dy + .118 * np.sin(np.radians(a))) for a in (a0, a1)]
            for turn in (1, -1):
                a, b = p[::turn]
                m.quad((*a, z + .14), (*b, z + .14), (*b, z + .33), (*a, z + .33), (.03, .03, .03), RUBBER)


def walk_head(m, x, y, z):
    m.box(x - .13, x + .13, y - .29, y + .29, z - .02, z + .13, (.035, .037, .037), RUBBER)
    for k, dy in ((3, .14), (4, -.14)):
        m.quad((x - .10, y + dy - .11, z + .135), (x + .10, y + dy - .11, z + .135), (x + .10, y + dy + .11, z + .135), (x - .10, y + dy + .11, z + .135), (1, 1, 1), SIGNAL,
               ((k + .02, 1), (k + .98, 1), (k + .98, 0), (k + .02, 0)))


def signal_post():
    m = Model()
    m.tube((0, -.4, 0), (0, 3.45, 0), .055, .055, (.30, .32, .32), PAINT, 8, cap=True)
    signal_head(m, 0, 2.85, .07, True)
    return m


def signal_arm(reach=5.5):
    m = Model()
    c = (.50, .53, .53)
    m.tube((0, -.5, 0), (0, 6.1, 0), .13, .09, c, PAINT, 8, cap=True)
    m.tube((0, 5.85, 0), (-reach, 6.05, 0), .075, .045, c, PAINT, 8, cap=True)
    m.tube((0, 4.9, 0), (-1.3, 5.88, 0), .035, .035, c, PAINT, 6)
    signal_head(m, 0, 2.95, .13, False)
    signal_head(m, -reach + .4, 5.65, .09, True)
    m.stop(-.14, .14, -.3, 3.0, -.14, .14)
    return m


def walk_post():
    m = Model()
    m.tube((0, -.4, 0), (0, 2.75, 0), .045, .045, (.30, .32, .32), PAINT, 8, cap=True)
    walk_head(m, 0, 2.4, .06)
    m.box(-.06, .06, 1.0, 1.18, .03, .10, (.75, .55, .05), PAINT)
    return m


# ---------------------------------------------------------------- signs: the face comes with each one
def plate(m, shape, w, h, y, z=.04):
    """A plate with a face in front and bare metal behind. y: its middle."""
    if shape == "round" or shape == "oct":
        k, turn = (8, np.pi / 8) if shape == "oct" else (20, 0)
        r = w / 2 / (np.cos(np.pi / 8) if shape == "oct" else 1)
        t = np.linspace(0, 2 * np.pi, k + 1) + turn
        i = np.arange(k)
        rim = np.column_stack([np.cos(t) * r, y + np.sin(t) * r, np.full(k + 1, z)])
        uv = np.column_stack([.5 + np.cos(t) * r / w, .5 - np.sin(t) * r / w])
        mid = np.tile((0, y, z), (k, 1))
        m.tri(np.stack([mid, rim[i], rim[i + 1]], 1).reshape(-1, 3), (0, 0, 1), WHITE, np.stack([np.full((k, 2), .5), uv[i], uv[i + 1]], 1).reshape(-1, 2), FACE)
        back = np.stack([mid, rim[i + 1], rim[i]], 1).reshape(-1, 3) - (0, 0, .012)
        m.tri(back, (0, 0, -1), GREY, (0, 0), STEEL)
    elif shape in ("tri", "down"):
        s = 1 if shape == "tri" else -1
        p = np.array([(-w / 2, y - s * h / 2, z), (w / 2, y - s * h / 2, z), (0, y + s * h / 2, z)])
        uv = np.array([(0, .5 + s * .5), (1, .5 + s * .5), (.5, .5 - s * .5)])
        i = [0, 1, 2] if s > 0 else [0, 2, 1]
        m.tri(p[i], (0, 0, 1), WHITE, uv[i], FACE)
        m.tri(p[i[::-1]] - (0, 0, .012), (0, 0, -1), GREY, (0, 0), STEEL)
    else:
        a, b = w / 2, h / 2
        if shape == "diamond":
            q = [(0, -b), (a, 0), (0, b), (-a, 0)]
            uv = ((.5, 1), (1, .5), (.5, 0), (0, .5))
        else:
            q = [(-a, -b), (a, -b), (a, b), (-a, b)]
            uv = ((0, 1), (1, 1), (1, 0), (0, 0))
        f = [(x, y + v, z) for x, v in q]
        m.quad(*f, WHITE, FACE, uv)
        m.quad(*[(x, v, zz - .012) for x, v, zz in f[::-1]], GREY, STEEL)


def sign(shape, w, h, y, post=True):
    m = Model()
    if post:
        m.tube((0, -.4, 0), (0, y + h * .42, 0), .03, .03, ZINC, STEEL, 6, cap=True)
    plate(m, shape, w, h, y)
    return m


# ---------------------------------------------------------------- small things
def bollard():
    m = Model()
    m.tube((0, -.2, 0), (0, .92, 0), .055, .055, (.16, .17, .18), PAINT, 8, cap=True)
    m.tube((0, .74, 0), (0, .82, 0), .058, .058, WHITE, PAINT, 8)
    return m


def bin_():
    m = Model()
    m.tube((0, -.03, 0), (0, .86, 0), .21, .21, WHITE, GRIP, 12)
    m.tube((0, .86, 0), (0, .93, 0), .235, .235, DARK, PAINT, 12, cap=True)
    m.box(-.13, .13, .68, .80, .17, .222, (.02, .02, .02), RUBBER)
    return m


def bench():
    m = Model()
    for x in (-.72, .72):
        m.box(x - .03, x + .03, -.1, .43, -.2, .2, DARK, PAINT, skip="u")
        m.box(x - .03, x + .03, .43, .84, -.24, -.19, DARK, PAINT, skip="u")
    for z in (-.14, 0.0, .14):
        m.box(-.9, .9, .43, .47, z - .055, z + .055, (.45, .30, .17), WOOD)
    for y in (.60, .76):
        m.box(-.9, .9, y - .055, y + .055, -.19, -.155, (.45, .30, .17), WOOD)
    return m


def post_box():
    m = Model()
    m.tube((0, -.3, 0), (0, .8, 0), .04, .04, DARK, PAINT, 6)
    m.box(-.2, .2, .75, 1.35, -.14, .14, (.93, .70, .03))
    m.box(-.14, .14, 1.18, 1.22, .13, .145, DARK, RUBBER)
    return m


def cabinet():
    m = Model()
    m.box(-.6, .6, -.2, 1.25, -.19, .19, (.62, .64, .60), skip="u")
    m.box(-.62, .62, 1.25, 1.29, -.21, .21, (.55, .57, .54))
    m.box(-.004, .004, .05, 1.2, .185, .195, (.3, .31, .3))
    return m.stop(-.6, .6, -.2, 1.29, -.19, .19)


def bike_stand():
    m = Model()
    for a, b in (((-.35, -.2, 0), (-.35, .78, 0)), ((-.35, .78, 0), (.35, .78, 0)), ((.35, .78, 0), (.35, -.2, 0))):
        m.tube(a, b, .024, .024, ZINC, STEEL, 6)
    return m


def bike():
    m = Model()
    R = .33
    for z in (-.52, .52):
        t = np.linspace(0, 2 * np.pi, 15)
        for a, b in zip(t[:-1], t[1:]):
            m.tube((0, R + R * np.sin(a), z + R * np.cos(a)), (0, R + R * np.sin(b), z + R * np.cos(b)), .016, .016, (.05, .05, .05), RUBBER, 4)
        m.tube((-.04, R, z), (.04, R, z), .02, .02, GREY, STEEL, 5)
    for a, b in (((0, .30, 0), (0, .78, -.17)), ((0, .30, 0), (0, .80, .36)), ((0, .72, -.15), (0, .76, .36)), ((0, .33, -.52), (0, .30, 0)), ((0, .33, -.52), (0, .72, -.15)), ((0, .33, .52), (0, .95, .33))):
        m.tube(a, b, .019, .019, WHITE, GRIP, 5)
    m.tube((-.27, 1.0, .30), (.27, 1.0, .30), .014, .014, DARK, RUBBER, 5)
    m.box(-.07, .07, .86, .91, -.32, -.08, DARK, RUBBER)
    m.tube((0, .76, -.17), (0, .87, -.2), .014, .014, GREY, STEEL, 5)
    return m


def rental_dock():
    """Where a city bicycle is locked: a post, with a bicycle or without."""
    m = Model()
    m.box(-.09, .09, -.2, .82, -.06, .06, (.20, .36, .24))
    m.box(-.07, .07, .60, .78, .06, .075, (.8, .8, .75))
    return m


def lift_gate(long=3.6):
    m = Model()
    m.box(-.16, .16, -.2, 1.05, -.14, .14, (.85, .55, .06))
    n = 8
    for k in range(n):
        a, b = -.1 - long * k / n, -.1 - long * (k + 1) / n
        m.box(b, a, .88, .97, .15, .19, (.80, .07, .05) if k % 2 else WHITE)
    return m


def gate(wide=3.6):
    m = Model()
    for x in (-wide / 2, wide / 2):
        m.box(x - .05, x + .05, -.3, 1.75, -.05, .05, (.22, .27, .24), PAINT)
    for y in (.12, 1.55):
        m.box(-wide / 2, wide / 2, y - .025, y + .025, -.02, .02, (.22, .27, .24), PAINT)
    for z in (0.0,):
        a, b, y0, y1 = -wide / 2, wide / 2, .12, 1.55
        m.quad((a, y0, z), (b, y0, z), (b, y1, z), (a, y1, z), (.22, .27, .24), BARS, ((a, y0), (b, y0), (b, y1), (a, y1)), clear=True)
    return m.stop(-wide / 2, wide / 2, -.3, 1.7, -.05, .05)


def flagpole():
    m = Model()
    m.tube((0, -.4, 0), (0, 8.5, 0), .055, .03, (.82, .83, .84), STEEL, 8, cap=True)
    n = 8
    for k in range(n):                                          # the cloth hangs down in folds
        a, b = k / n, (k + 1) / n
        w = lambda t: (.04 + .55 * t, .12 * np.sin(t * 9.0) * t)
        (x0, z0), (x1, z1) = w(a), w(b)
        lo, hi = 5.6 - .25 * a, 5.6 - .25 * b
        for turn in (0, 1):
            q = [(x0, lo, z0), (x1, hi, z1), (x1, 8.35 - .3 * b, z1), (x0, 8.35 - .3 * a, z0)]
            m.quad(*(q[::-1] if turn else q), WHITE, GRIP)
    return m.stop(-.07, .07, -.3, 3, -.07, .07)


def shelter(wide=4.2):
    """Glass on three sides, a flat roof, a bench and a lit poster at the end that traffic comes from."""
    m = Model()
    a, d, h = wide / 2, .75, 2.45
    for x in (-a, a):
        for z in (-d, d * .55):
            m.box(x - .035, x + .035, -.1, h, z - .035, z + .035, DARK, PAINT, skip="u")
    m.box(-.035, .035, -.1, h, -d - .035, -d + .035, DARK, PAINT, skip="u")
    m.box(-a - .15, a + .15, h, h + .12, -d - .12, d + .35, (.20, .21, .22))
    m.box(-a + .3, a - .3, h - .02, h, -.06, .06, (.9, .9, .88), LAMP)
    for x0, x1 in ((-a + .05, -.05), (.05, a - .05)):
        m.quad((x0, .18, -d), (x1, .18, -d), (x1, h - .15, -d), (x0, h - .15, -d), WHITE, GLASS, clear=True)
    m.quad((-a, .18, d * .5), (-a, .18, -d), (-a, h - .15, -d), (-a, h - .15, d * .5), WHITE, GLASS, clear=True)
    m.box(-a + .5, a - .9, .44, .49, -d + .08, -d + .42, (.45, .30, .17), WOOD)
    for x in (-a + .7, a - 1.1):
        m.box(x - .02, x + .02, -.05, .44, -d + .12, -d + .38, DARK, PAINT, skip="ut")
    x = a
    m.box(x - .07, x + .07, .25, 2.2, -d + .05, d * .5, DARK, PAINT)
    for s in (-1, 1):
        z0, z1 = (-d + .12, d * .5 - .07)[::-s]
        m.quad((x + s * .075, .36, z0), (x + s * .075, .36, z1), (x + s * .075, 2.1, z1), (x + s * .075, 2.1, z0), WHITE, LIT_FACE)
    m.stop(-a, a, -.1, h, -d - .05, -d + .05)
    return m.stop(a - .08, a + .08, -.1, h, -d, d * .55).stop(-a - .04, -a + .04, -.1, h, -d, d * .55)


def city_light():
    """A lit poster on a foot."""
    m = Model()
    m.box(-.35, .35, -.2, .45, -.06, .06, DARK)
    m.box(-.68, .68, .45, 2.45, -.10, .10, DARK)
    m.quad((-.60, .53, .105), (.60, .53, .105), (.60, 2.37, .105), (-.60, 2.37, .105), WHITE, LIT_FACE)
    m.quad((.60, .53, -.105), (-.60, .53, -.105), (-.60, 2.37, -.105), (.60, 2.37, -.105), WHITE, LIT_FACE)
    return m.stop(-.65, .65, -.2, 2.4, -.1, .1)


def column():
    """A round column with posters."""
    m = Model()
    m.tube((0, -.3, 0), (0, .35, 0), .68, .68, (.35, .36, .35), CONCRETE, 18)
    n = 18
    t = np.linspace(0, 2 * np.pi, n + 1)
    for k in range(n):
        p, q = [(np.sin(a) * .62, np.cos(a) * .62) for a in (t[k], t[k + 1])]
        u0, u1 = (k % 6) / 6, (k % 6 + 1) / 6
        m.quad((p[0], .35, p[1]), (q[0], .35, q[1]), (q[0], 2.75, q[1]), (p[0], 2.75, p[1]), WHITE, FACE, ((u0, 1), (u1, 1), (u1, 0), (u0, 0)))
    m.tube((0, 2.75, 0), (0, 2.9, 0), .74, .74, (.18, .27, .22), PAINT, 18)
    m.tube((0, 2.9, 0), (0, 3.35, 0), .74, .08, (.18, .27, .22), PAINT, 18, cap=True)
    m.disc((0, 2.75, 0), (0, -1, 0), .74, DARK, PAINT, 18)
    return m.stop(-.6, .6, -.3, 3, -.6, .6)


def kiosk():
    m = Model()
    a, b, h = 1.7, 1.2, 2.7
    m.box(-a, a, -.2, .95, -b, b, (.45, .47, .48), skip="ut")
    m.box(-a, a, .95, 2.25, -b, b * .98, (.45, .47, .48), skip="utf")
    m.quad((-a, .95, b), (a, .95, b), (a, 2.25, b), (-a, 2.25, b), WHITE, LIT_FACE)
    m.box(-a, a, 2.25, h, -b, b, (.68, .15, .12), skip="u")
    m.box(-a - .1, a + .1, h, h + .08, -b - .1, b + .6, (.30, .31, .32))
    m.box(-a, a, .92, .97, b, b + .3, (.6, .6, .58), STEEL)
    return m.stop(-a, a, -.2, h, -b, b)


def locker():
    """A row of parcel boxes under a small roof."""
    m = Model()
    a = 1.75
    m.box(-a, a, -.1, 2.1, -.3, .3, WHITE, GRIP, skip="u")
    for k in range(8):
        x = -a + .02 + (k + 1) * (2 * a - .04) / 8
        if k < 7:
            m.box(x - .008, x + .008, .05, 2.05, .3, .306, DARK)
    for y in (.45, .8, 1.15, 1.5, 1.8):
        m.box(-a + .03, a - .03, y - .008, y + .008, .3, .306, DARK)
    m.box(-.2, .2, 1.05, 1.6, .3, .32, DARK)
    m.box(-a - .1, a + .1, 2.1, 2.18, -.35, .75, DARK)
    return m.stop(-a, a, -.1, 2.1, -.3, .3)


def recycling():
    m = Model()
    m.box(-.6, .6, .08, 1.15, -.5, .5, (.22, .24, .23))
    m.box(-.63, .63, 1.15, 1.30, -.53, .53, WHITE, GRIP)
    for x in (-.45, .45):
        m.tube((x, .09, -.52), (x, .09, -.42), .09, .09, DARK, RUBBER, 8)
        m.tube((x, .09, .42), (x, .09, .52), .09, .09, DARK, RUBBER, 8)
    return m


def picnic():
    m = Model()
    m.box(-.9, .9, .72, .77, -.38, .38, (.45, .30, .17), WOOD)
    for z in (-.68, .68):
        m.box(-.9, .9, .42, .46, z - .14, z + .14, (.45, .30, .17), WOOD)
    for x in (-.65, .65):
        m.box(x - .04, x + .04, -.1, .72, -.05, .05, (.40, .27, .15), WOOD)
        m.box(x - .04, x + .04, .30, .42, -.8, .8, (.40, .27, .15), WOOD)
    return m


# ---------------------------------------------------------------- railway and power
def lattice(m, p0, p1, w0, w1, bays, r=.03, colour=(.52, .55, .54)):
    """A square mast of four bars with slanting ones between them."""
    y0, y1 = p0, p1
    level = lambda t: (y0 + (y1 - y0) * t, w0 + (w1 - w0) * t)
    for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        m.tube((sx * w0, y0, sz * w0), (sx * w1, y1, sz * w1), r, r * .8, colour, PAINT, 4)
    for k in range(bays):
        (ya, wa), (yb, wb) = level(k / bays), level((k + 1) / bays)
        s = 1 if k % 2 else -1
        for a, b in (((-s, -1), (s, -1)), ((1, -s), (1, s)), ((s, 1), (-s, 1)), ((-1, s), (-1, -s))):
            m.tube((a[0] * wa, ya, a[1] * wa), (b[0] * wb, yb, b[1] * wb), r * .55, r * .55, colour, PAINT, 3)


def rail_mast():
    m = Model()
    lattice(m, -.3, 8.2, .22, .12, 10, .035)
    m.box(-.35, .35, -.5, .25, -.35, .35, (.6, .59, .56), CONCRETE)
    return m.stop(-.25, .25, -.3, 3.0, -.25, .25)


def rail_arm():
    """The bracket that holds the wires, for a wire 1 m from the mast along +z: it is stretched to fit."""
    m = Model()
    c = (.50, .53, .52)
    m.tube((0, 7.35, 0), (0, 6.9, 1.0), .03, .025, c, PAINT, 5)
    m.tube((0, 5.75, 0), (0, 6.9, .96), .03, .025, c, PAINT, 5)
    m.tube((0, 5.95, .12), (0, 5.62, .97), .02, .016, c, PAINT, 5)
    m.tube((0, 5.62, .97), (0, 5.52, 1.0), .014, .014, c, PAINT, 4)
    for y in (7.35, 5.75):
        m.tube((0, y, .02), (0, y + (-.05 if y > 7 else .13), .14), .055, .055, (.35, .17, .10), PAINT, 6)
    return m


def pylon(high=27.0):
    m = Model()
    lattice(m, -.5, high * .62, 2.1, .62, 7, .09)
    lattice(m, high * .62, high, .62, .28, 6, .06)
    for y, w in ((high * .66, 4.2), (high * .80, 5.4), (high * .93, 3.6)):
        for s in (-1, 1):
            for z in (-.4, .4):
                m.tube((0, y, z * .8), (s * w, y + .15, 0), .05, .04, (.52, .55, .54), PAINT, 4)
                m.tube((0, y + 1.3, z * .5), (s * w, y + .15, 0), .04, .03, (.52, .55, .54), PAINT, 4)
            m.tube((s * w, y + .15, 0), (s * w, y - 1.1, 0), .06, .06, (.30, .18, .12), PAINT, 6)
    return m.stop(-2.1, 2.1, -.5, 3, -2.1, 2.1)


PYLON_WIRES = [(s * w, 27.0 * h - 1.1) for h, w in ((.66, 4.2), (.80, 5.4), (.93, 3.6)) for s in (-1, 1)] + [(0.0, 27.0)]


def power_pole():
    m = Model()
    m.tube((0, -.8, 0), (0, 9.0, 0), .15, .10, (.42, .33, .24), WOOD, 8, cap=True)
    m.box(-.95, .95, 8.55, 8.65, -.06, .06, (.45, .47, .47))
    for x in (-.85, 0, .85):
        m.tube((x, 8.65, 0), (x, 8.85, 0), .035, .035, (.35, .17, .10), PAINT, 6)
    return m.stop(-.15, .15, -.5, 3, -.15, .15)


POLE_WIRES = [(-.85, 8.85), (0.0, 8.85), (.85, 8.85)]


def rail_signal():
    m = Model()
    m.tube((0, -.4, 0), (0, 5.2, 0), .06, .05, ZINC, STEEL, 8)
    m.box(-.2, .2, 4.2, 5.4, .05, .2, DARK, RUBBER)
    m.disc((0, 5.1, .205), (0, 0, 1), .08, (1, 1, 1), SIGNAL, 10, uv=(5.5, 0))
    for y in (4.8, 4.5):
        m.disc((0, y, .205), (0, 0, 1), .08, (.05, .05, .05), RUBBER, 10)
    m.box(-.12, .12, 2.6, 3.4, .05, .07, (.8, .1, .08))
    return m.stop(-.08, .08, -.3, 3, -.08, .08)


def buffer_stop():
    m = Model()
    for x in (-.75, .75):
        m.tube((x, -.1, .5), (x, 1.1, 0), .07, .07, (.45, .12, .08), PAINT, 6)
        m.tube((x, -.1, -.9), (x, 1.0, 0), .07, .07, (.45, .12, .08), PAINT, 6)
        m.tube((x, 1.05, 0), (x, 1.05, .35), .14, .16, DARK, RUBBER, 10, cap=True)
    m.box(-1.2, 1.2, .85, 1.25, -.1, .06, (.75, .12, .08))
    return m.stop(-1.2, 1.2, -.1, 1.3, -.5, .3)


def section(m, z0, z1, pts, colour, what=PAINT):
    """The skin between two outlines: points (x, y) from the left foot over the roof to the right one."""
    a, b = pts if isinstance(pts, tuple) else (pts, pts)
    n = len(a) - 1
    for k in range(n):
        p, q, r, s = (*a[k], z0), (*a[k + 1], z0), (*b[k + 1], z1), (*b[k], z1)
        c = colour[k] if isinstance(colour, list) else colour
        m.quad(p, s, r, q, c, what)


def car_body(m, long, colours, nose0=0.0, nose1=0.0, windows=True, doors=(), high=4.05):
    """One carriage along z, its middle at the origin, floor 1.0 m above the rails' foot."""
    low, belt, cant, roof, stripe = colours
    H = high
    side = lambda w: [(-w, .85), (-w, 1.55), (-w, 2.75), (-w * .985, 3.25), (-w * .78, H - .18), (-w * .4, H), (w * .4, H), (w * .78, H - .18), (w * .985, 3.25), (w, 2.75), (w, 1.55), (w, .85)]
    a, b = -long / 2, long / 2
    paint = [low, belt, cant, roof, roof, roof, roof, roof, cant, belt, low]
    section(m, a + nose0, b - nose1, side(1.43), paint)
    m.quad((-1.43, .85, a), (1.43, .85, a), (1.43, .85, b), (-1.43, .85, b), DARK)
    slim = [(x * .80, .85 + (y - .85) * (.80 if y > 2.2 else 1.0)) for x, y in side(1.43)]
    for end, nose, z, s in ((0, nose0, a, -1), (1, nose1, b, 1)):
        if nose:
            full = side(1.43)
            section(m, *((z, z + nose, (slim, full)) if s < 0 else (z - nose, z, (full, slim))), paint)
        o = slim if nose else side(1.43)
        c = np.array([0, 2.1])
        for k in range(len(o)):                                   # the end wall
            p, q = o[k], o[(k + 1) % len(o)]
            t = [(*c, z), (*q, z), (*p, z)] if s > 0 else [(*c, z), (*p, z), (*q, z)]
            m.tri(t, (0, 0, s), low if nose else DARK, (0, 0), PAINT)
        if nose:                                                  # a large windscreen and two lamps
            e = z + s * .012
            q = [(-1.0, 2.05, e), (1.0, 2.05, e), (.86, 3.15, e), (-.86, 3.15, e)]
            m.quad(*(q if s > 0 else [q[1], q[0], q[3], q[2]]), (.02, .025, .03), TRAIN_GLASS, ((-9, 0), (-9, 0), (-9, 0), (-9, 0)))
            for x in (-.8, .8):
                m.disc((x, 1.35, e), (0, 0, s), .11, (.9, .9, .85), PAINT, 10)
    if windows:
        for s in (-1, 1):
            x = s * 1.437
            m.quad(*[(x, y, zz) for y, zz in (((1.95, b - nose1 - .5), (1.95, a + nose0 + .5), (2.75, a + nose0 + .5), (2.75, b - nose1 - .5)) if s > 0 else
                                              ((1.95, a + nose0 + .5), (1.95, b - nose1 - .5), (2.75, b - nose1 - .5), (2.75, a + nose0 + .5)))], (.03, .035, .04), TRAIN_GLASS,
                   ((0, 1), (long - 1, 1), (long - 1, 0), (0, 0)))
            for d in doors:
                x2 = s * 1.445
                q = [(x2, .95, d - .65), (x2, .95, d + .65), (x2, 2.9, d + .65), (x2, 2.9, d - .65)]
                m.quad(*(q if s < 0 else q[::-1][2:] + q[::-1][:2]), stripe)
    for z in (a + 3.2, b - 3.2):                                  # bogies
        m.box(-1.15, 1.15, .28, .82, z - 1.5, z + 1.5, (.10, .095, .09), RUBBER)
        for zz in (z - .95, z + .95):
            for x in (-.8, .8):
                m.tube((x - .06, .46, zz), (x + .06, .46, zz), .44, .44, (.17, .14, .12), RUBBER, 12)
                m.disc((x + np.sign(x) * .06, .46, zz), (np.sign(x), 0, 0), .44, (.17, .14, .12), RUBBER, 12)
    m.box(-1.2, 1.2, .40, .85, a + 5.6, b - 5.6, (.13, .13, .13), RUBBER)
    return m.stop(-1.43, 1.43, 0, H - .3, a, b)


def wheel(m, x, z, r, wide=.27):
    """x: the outer side of the tyre."""
    s = np.sign(x)
    m.tube((x - s * wide, r, z), (x, r, z), r, r, (.05, .05, .052), RUBBER, 14)
    m.disc((x, r, z), (s, 0, 0), r, (.05, .05, .052), RUBBER, 14)
    m.disc((x + s * .012, r, z), (s, 0, 0), r * .58, (.62, .63, .63), STEEL, 12)
    m.disc((x + s * .02, r, z), (s, 0, 0), r * .22, (.35, .36, .36), STEEL, 8)


def lamps_of(m, z, wide, y=.62, tail_y=.9):
    """Lamps of a large vehicle, front at z[1], back at z[0]."""
    for s in (-1, 1):
        x0, x1 = sorted((s * wide * .55, s * wide * .9))
        m.quad((x0, y - .11, z[1]), (x1, y - .11, z[1]), (x1, y + .11, z[1]), (x0, y + .11, z[1]), (.82, .83, .80))
        x0, x1 = sorted((s * wide * .74, s * wide * .95))
        m.quad((x1, tail_y - .2, z[0]), (x0, tail_y - .2, z[0]), (x0, tail_y + .2, z[0]), (x1, tail_y + .2, z[0]), (.45, .03, .03))


BLACK_GLASS = ((-9, 0),) * 4


def coach_bus(long=12.0, high=3.45):
    """A coach as it stands in a bay, its nose towards +z: painted all round, one dark band of windows."""
    m = Model()
    w, a, b = 1.27, -long / 2, long / 2
    side = lambda k, lift=0.0: [(-w * k, .32), (-w * k, 1.45), (-w * k * .985, 2.85), (-w * k * .93, high - .22 - lift), (-w * k * .72, high - lift), (w * k * .72, high - lift), (w * k * .93, high - .22 - lift), (w * k * .985, 2.85), (w * k, 1.45), (w * k, .32)]
    full, nose, tail = side(1.0), side(.93, .10), side(.97, .05)
    skin = [WHITE] * 9
    section(m, a + .25, b - .55, full, skin, GRIP)
    section(m, b - .55, b, (full, nose), skin, GRIP)
    section(m, a, a + .25, (tail, full), skin, GRIP)
    for o, z, s in ((tail, a, -1), (nose, b, 1)):
        for k in range(len(o)):
            p, q = o[k], o[(k + 1) % len(o)]
            m.tri([(0, 1.7, z), (*q, z), (*p, z)] if s > 0 else [(0, 1.7, z), (*p, z), (*q, z)], (0, 0, s), WHITE, (0, 0), GRIP)
    e = b + .012
    m.quad((-1.10, 1.25, e), (1.10, 1.25, e), (1.04, 3.02, e), (-1.04, 3.02, e), (.02, .025, .03), TRAIN_GLASS, BLACK_GLASS)
    e = a - .012
    m.quad((1.0, 2.0, e), (-1.0, 2.0, e), (-.96, 2.95, e), (.96, 2.95, e), (.02, .025, .03), TRAIN_GLASS, BLACK_GLASS)
    for s in (-1, 1):
        x, up = s * (w + .008), s * (w * .985 + .012)
        q = [(x, 1.62, b - .6), (x, 1.62, a + .5), (up, 2.84, a + .5), (up, 2.84, b - .6)]
        m.quad(*(q if s > 0 else [q[1], q[0], q[3], q[2]]), (.02, .025, .03), TRAIN_GLASS, BLACK_GLASS)
        for z in np.arange(a + 1.9, b - 1.2, 1.55):                # the joints between the panes
            m.box(*sorted((x, s * (w + .013))), 1.62, 2.80, z - .02, z + .02, (.006, .006, .007), RUBBER, skip="udbf")
        for z, d in ((b - .95, .45), (a + long * .42, .42)) if s < 0 else ():      # doors, on the right as it drives
            m.quad((x - .01, .40, z - d), (x - .01, .40, z + d), (x - .01, 2.7, z + d), (x - .01, 2.7, z - d), (.03, .035, .04), TRAIN_GLASS, BLACK_GLASS)
        for z in (b - 2.75, a + 3.35):
            m.disc((s * (w + .006), .50, z), (s, 0, 0), .60, (.02, .02, .02), RUBBER, 14)
            wheel(m, s * (w + .02), z, .50)
        m.box(*sorted((s * (w - .06), s * (w + .30))), 2.35, 2.72, b + .02, b + .16, DARK, RUBBER)      # mirrors
        m.quad(*[(s * (w + .010), y, z) for y, z in (((.36, b - .7), (.36, a + .3), (.62, a + .3), (.62, b - .7)) if s > 0 else ((.36, a + .3), (.36, b - .7), (.62, b - .7), (.62, a + .3)))], (.16, .165, .17), PAINT)
    m.box(-.8, .8, high - .02, high + .16, -1.6, .9, (.80, .81, .80))
    m.quad((-w, .33, a), (w, .33, a), (w, .33, b), (-w, .33, b), DARK, RUBBER)
    lamps_of(m, (a - .014, b + .014), 1.22, .78, 1.15)
    return m.stop(-w, w, .1, high, a, b)


def cab(m, z, high=2.75, w=1.2, long=1.9):
    """The cab of a lorry, its nose at z."""
    a = z - long
    side = [(a, .55), (a, high), (z - .55, high), (z - .12, high - .85), (z, 1.45), (z, .45)]
    for s in (-1, 1):
        for k in range(1, len(side) - 1):
            p = [(s * w, y, zz) for zz, y in (side[0], side[k], side[k + 1])]
            m.tri(p if s > 0 else p[::-1], (s, 0, 0), WHITE, (0, 0), PAINT)
        q = [(s * (w + .008), 1.55, a + .75), (s * (w + .008), 1.55, z - .14), (s * (w + .008), high - .75, z - .22), (s * (w + .008), high - .3, z - .62), (s * (w + .008), high - .3, a + .75)]
        for k in range(1, 4):
            t = [q[0], q[k], q[k + 1]]
            m.tri(t if s < 0 else t[::-1], (s, 0, 0), (.02, .025, .03), (-9, 0), TRAIN_GLASS)
        m.box(*sorted((s * (w + .03), s * (w + .25))), 1.75, 2.25, z - .2, z - .1, DARK, RUBBER)
    for (z0, y0), (z1, y1) in zip(side[:-1], side[1:]):
        m.quad((w, y0, z0), (-w, y0, z0), (-w, y1, z1), (w, y1, z1), WHITE)
    e = .015
    m.quad((-1.08, 1.50, z + e - .01), (1.08, 1.50, z + e - .01), (1.04, high - .85, z - .12 + e), (-1.04, high - .85, z - .12 + e), (.02, .025, .03), TRAIN_GLASS, BLACK_GLASS)
    m.quad((-1.04, high - .85, z - .12 + e), (1.04, high - .85, z - .12 + e), (1.0, high - .15, z - .47 + e), (-1.0, high - .15, z - .47 + e), (.02, .025, .03), TRAIN_GLASS, BLACK_GLASS)
    m.box(-w, w, .38, .72, z - .1, z + .05, DARK, RUBBER)


def lorry_box(long=7.4):
    """A lorry with a box behind the cab, as it stands in a yard."""
    m = Model()
    a, b = -long / 2, long / 2
    cab(m, b, 2.65, 1.12, 1.75)
    m.box(-1.22, 1.22, .95, 3.35, a, b - 1.85, WHITE, GRIP)
    m.box(-.45, .45, .55, .95, a + .1, b - 1.0, DARK, RUBBER)
    m.box(-1.2, 1.2, .45, .60, a, a + .08, DARK, RUBBER)
    for s in (-1, 1):
        for z in (b - 1.2, a + 1.7):
            wheel(m, s * 1.16, z, .44)
    lamps_of(m, (a - .012, b + .06), 1.15, .56, .75)
    return m.stop(-1.22, 1.22, .1, 3.3, a, b)


def trailer(long=12.6, tractor=False):
    """A trailer with canvas sides on its legs, or behind its lorry."""
    m = Model()
    whole = long + (2.9 if tractor else 0)
    a = -whole / 2
    b = a + long
    m.box(-1.25, 1.25, 1.12, 3.95, a, b, WHITE, GRIP)
    m.box(-1.26, 1.26, .98, 1.14, a - .02, b + .02, (.30, .31, .32), PAINT)
    for s in (-1, 1):
        for z in np.arange(a + .6, b - .3, 1.2):
            m.box(*sorted((s * 1.25, s * 1.262)), 1.15, 3.9, z - .012, z + .012, (.70, .70, .70), GRIP, skip="ud")
        for z in (a + 2.0, a + 3.3, a + 4.6):
            wheel(m, s * 1.22, z, .48, .34)
        if not tractor:
            m.box(*sorted((s * .75, s * .9)), .0, 1.0, b - 2.7, b - 2.55, (.35, .36, .36), STEEL)
    m.box(-.4, .4, .7, .98, a + 1.2, b - 1.0, DARK, RUBBER)
    if tractor:
        cab(m, whole / 2, 3.15, 1.22, 2.2)
        m.box(-.45, .45, .55, .95, whole / 2 - 5.6, whole / 2 - 1, DARK, RUBBER)
        for s in (-1, 1):
            for z in (whole / 2 - 1.45, whole / 2 - 5.1):
                wheel(m, s * 1.2, z, .50)
    lamps_of(m, (a - .03, whole / 2 + .06 if tractor else b + .03), 1.2, .60 if tractor else 1.05, 1.05)
    return m.stop(-1.25, 1.25, .1, 3.9, a, whole / 2)


RAILCAR = ((.86, .87, .88), (.86, .87, .88), (.10, .22, .42), (.42, .44, .46), (.13, .36, .62))
COACH = ((.72, .10, .09), (.80, .79, .75), (.80, .79, .75), (.40, .41, .42), (.72, .10, .09))
ENGINE = ((.70, .09, .08), (.70, .09, .08), (.70, .09, .08), (.30, .31, .32), (.9, .9, .88))


def pantograph(m, z, y=4.05):
    for x in (-.35, .35):
        m.tube((x, y, z - .5), (x, y + .75, z + .55), .02, .02, DARK, PAINT, 4)
        m.tube((x, y + .75, z + .55), (0, y + 1.42, z - .1), .018, .018, DARK, PAINT, 4)
    m.box(-.8, .8, y + 1.40, y + 1.45, z - .2, z, DARK)


def train_parts():
    out = {}
    m = car_body(Model(), 21.0, RAILCAR, 0, 1.6, doors=(-5.5, 4.0)); out["railcar_end"] = m
    m = car_body(Model(), 18.0, RAILCAR, doors=(-4.5, 4.5)); pantograph(m, 3.0); out["railcar_mid"] = m
    out["coach"] = car_body(Model(), 24.6, COACH, doors=(-10.6, 10.6))
    m = car_body(Model(), 17.5, ENGINE, 1.1, 1.1, windows=False)
    pantograph(m, 5.0)
    for s in (-1, 1):
        for k in range(5):
            z = -4.6 + k * 2.3
            q = [(s * 1.436, 2.2, z - .7), (s * 1.436, 2.2, z + .7), (s * 1.436, 2.75, z + .7), (s * 1.436, 2.75, z - .7)]
            m.quad(*(q if s < 0 else q[::-1][2:] + q[::-1][:2]), (.12, .12, .13), RUBBER)
    out["engine"] = m
    m = Model()                                                   # a covered goods wagon
    car_body(m, 14.0, ((.36, .20, .15),) * 5, windows=False, high=3.95)
    for s in (-1, 1):
        for z in np.arange(-6.3, 6.4, 1.4):
            m.box(*sorted((s * 1.43, s * 1.47)), .95, 3.2, z - .04, z + .04, (.30, .165, .12), PAINT, skip="u")
    out["wagon_box"] = m
    m = Model()                                                   # a tank wagon
    m.tube((0, 2.35, -6.2), (0, 2.35, 6.2), 1.35, 1.35, (.52, .53, .52), PAINT, 18)
    for s in (-1, 1):
        m.disc((0, 2.35, s * 6.2), (0, 0, s), 1.35, (.47, .48, .47), PAINT, 18)
    m.box(-1.2, 1.2, .75, 1.05, -7, 7, DARK)
    m.tube((0, 3.6, 0), (0, 3.95, 0), .35, .35, (.4, .41, .4), PAINT, 10, cap=True)
    for z in (-4.6, 4.6):
        m.box(-1.1, 1.1, .28, .75, z - 1.4, z + 1.4, (.10, .095, .09), RUBBER)
        for zz in (z - .9, z + .9):
            for x in (-.8, .8):
                m.tube((x - .06, .46, zz), (x + .06, .46, zz), .44, .44, (.17, .14, .12), RUBBER, 12, cap=True)
    out["wagon_tank"] = m.stop(-1.35, 1.35, 0, 3.7, -7, 7)
    m = Model()                                                   # a flat wagon with two boxes on it
    m.box(-1.3, 1.3, .85, 1.12, -9, 9, (.25, .22, .20))
    for z0, z1 in ((-8.8, -2.75), (-2.65, 3.4)):
        m.box(-1.22, 1.22, 1.14, 3.72, z0, z1, WHITE, GRIP)
        for z in np.arange(z0 + .3, z1, .6):
            for s in (-1, 1):
                m.box(*sorted((s * 1.22, s * 1.25)), 1.25, 3.62, z - .1, z + .1, (.82, .82, .82), GRIP, skip="u")
    for z in (-6.4, 6.4):
        m.box(-1.1, 1.1, .28, .82, z - 1.4, z + 1.4, (.10, .095, .09), RUBBER)
        for zz in (z - .9, z + .9):
            for x in (-.8, .8):
                m.tube((x - .06, .46, zz), (x + .06, .46, zz), .44, .44, (.17, .14, .12), RUBBER, 12, cap=True)
    out["wagon_flat"] = m.stop(-1.3, 1.3, 0, 3.7, -9, 9)
    return out


# name: model, what a car does to it (stop, knock, fold or nothing), metres to which it is drawn, height
def kinds():
    k = {
        "lamp12": (lamp(12.0, 2.2, thick=.10), "stop", 900), "lamp10": (lamp(9.6, 1.6), "stop", 800), "lamp10d": (lamp(9.8, 1.6, True, thick=.10), "stop", 800),
        "lamp8": (lamp(7.4, .9, thick=.07), "stop", 650), "lamp_top": (lamp_top(), "stop", 450), "lamp_wall": (lamp_wall(), "", 450),
        "signal_post": (signal_post(), "fold", 450), "signal_arm": (signal_arm(), "stop", 650), "walk_post": (walk_post(), "fold", 300),
        "sign_round": (sign("round", .62, .62, 2.35), "fold", 320), "sign_tri": (sign("tri", .9, .79, 2.35), "fold", 320), "sign_down": (sign("down", .9, .79, 2.35), "fold", 320),
        "sign_diamond": (sign("diamond", .82, .82, 2.35), "fold", 320), "sign_oct": (sign("oct", .62, .62, 2.35), "fold", 320), "sign_square": (sign("rect", .62, .62, 2.35), "fold", 320),
        "sign_stop": (sign("rect", .46, .62, 2.55), "fold", 320), "sign_name": (sign("rect", 1.15, .27, 2.55), "fold", 260), "sign_big": (sign("round", .9, .9, 2.55), "fold", 420),
        "sign_bars": (sign("rect", .32, 1.0, 1.1), "fold", 300),
        "bollard": (bollard(), "knock", 180), "bin": (bin_(), "knock", 220), "bench": (bench(), "knock", 240), "post_box": (post_box(), "knock", 220), "cabinet": (cabinet(), "stop", 260),
        "bike_stand": (bike_stand(), "knock", 160), "bike": (bike(), "knock", 190), "dock": (rental_dock(), "knock", 190), "lift_gate": (lift_gate(), "knock", 320), "gate": (gate(), "stop", 320),
        "flagpole": (flagpole(), "stop", 600), "shelter": (shelter(), "stop", 520), "city_light": (city_light(), "stop", 420), "column": (column(), "stop", 480), "kiosk": (kiosk(), "stop", 520),
        "locker": (locker(), "stop", 400), "recycling": (recycling(), "knock", 260), "picnic": (picnic(), "knock", 220),
        "rail_mast": (rail_mast(), "stop", 650), "rail_arm": (rail_arm(), "", 420), "pylon": (pylon(), "stop", 3000), "power_pole": (power_pole(), "stop", 700),
        "rail_signal": (rail_signal(), "stop", 600), "buffer_stop": (buffer_stop(), "stop", 400)}
    k.update({n + "k": (lamp(*a, colour=(.17, .18, .19)), "stop", see) for n, a, see in
              (("lamp12", (12.0, 2.2, False), 900), ("lamp10", (9.6, 1.6, False), 800), ("lamp10d", (9.8, 1.6, True), 800), ("lamp8", (7.4, .9, False), 650))})
    k.update({"coach_bus": (coach_bus(), "stop", 700), "lorry_box": (lorry_box(), "stop", 620), "trailer": (trailer(), "stop", 700), "semi": (trailer(13.2, True), "stop", 700),
              "sign_bay": (sign("rect", .56, .56, 2.75), "fold", 260)})
    k.update({n: (m, "stop", 1400) for n, m in train_parts().items()})
    return k
