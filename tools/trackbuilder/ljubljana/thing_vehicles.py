"""Lorries, trailers, coaches and buses as they stand in yards and at the station: what one sees of them from 15 to 40 m.
The front looks along +z. What is painted in the colour of the single vehicle is GRIP, see thing_models.py. canvas_lorry is
the lorry of the moving traffic itself, in its simple version. taxi signs, tools of a building site and planters are here too."""
import json, os, struct
import numpy as np
from thing_models import BARS, BLACK_GLASS, CONCRETE, DARK, FACE, GRIP, LAMP, PAINT, RUBBER, STEEL, TRAIN_GLASS, WHITE, WOOD, ZINC, Model, section, wheel

HERE = os.path.dirname(os.path.abspath(__file__))
PALE, FRAME, GLASS_ = (.86, .86, .84), (.10, .105, .11), (.02, .025, .03)
RED, AMBER_, LENS = (.50, .03, .03), (.72, .33, .04), (.85, .86, .84)


def side_quad(m, s, x, y0, y1, z0, z1, colour, what=PAINT, uv=((0, 1), (1, 1), (1, 0), (0, 0))):
    """A plate on the right (s = 1) or left side of a body, z0 behind z1."""
    q = ((s * x, y0, z1), (s * x, y0, z0), (s * x, y1, z0), (s * x, y1, z1))
    m.quad(*(q if s > 0 else (q[1], q[0], q[3], q[2])), colour, what, uv)


def end_quad(m, s, z, x0, x1, y0, y1, colour, what=PAINT, uv=((0, 1), (1, 1), (1, 0), (0, 0))):
    """A plate on the front (s = 1) or the back."""
    q = ((x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z))
    m.quad(*(q if s > 0 else (q[1], q[0], q[3], q[2])), colour, what, uv)


def plate_(m, s, z, x, y):
    """A number plate: white with a dark rim and the blue end."""
    end_quad(m, s, z, x - .27, x + .27, y - .065, y + .065, (.10, .11, .12))
    end_quad(m, s, z + s * .003, x - .26, x + .26, y - .055, y + .055, (.90, .90, .88))
    end_quad(m, s, z + s * .006, x - s * .26 - .025, x - s * .26 + .025, y - .055, y + .055, (.08, .16, .50))
    for k in range(6):                                            # the letters, a grey line of blocks from where one stands
        c = x + (k - 2.2) * .072
        end_quad(m, s, z + s * .006, c - .022, c + .022, y - .035, y + .035, (.16, .16, .17))


def tail(m, z, w, y, plate_y=None):
    """Lamps and plate at the back, at z."""
    for s in (-1, 1):
        x = s * (w - .24)
        end_quad(m, -1, z, x - .19, x + .19, y - .075, y + .075, FRAME, RUBBER)
        for k, c in enumerate((RED, AMBER_, (.70, .70, .68), RED)):
            a = x + s * (.13 - k * .085)
            end_quad(m, -1, z - .006, a - .038, a + .038, y - .055, y + .055, c)
    plate_(m, -1, z - .008, 0, y if plate_y is None else plate_y)


def new_cab(m, z, high=2.75, w=1.2, long=1.9, colour=WHITE, what=GRIP, low=.38):
    """The cab of a lorry, its nose at z: grille, bumper with lamps, doors, handles, steps, mirrors, a visor over the glass."""
    a = z - long
    belt, brow = low + 1.12, high - .30
    side = [(a, low + .12), (a, high - .06), (a + .10, high), (z - .50, high), (z - .34, brow), (z - .06, belt), (z, belt - .22), (z, low)]
    for s in (-1, 1):
        for k in range(1, len(side) - 1):
            p = [(s * w, y, zz) for zz, y in (side[0], side[k], side[k + 1])]
            m.tri(p if s > 0 else p[::-1], (s, 0, 0), colour, (0, 0), what)
        x = s * (w + .008)
        g = [(x, belt + .03, a + .58), (x, belt + .03, z - .15), (x, brow - .04, z - .40), (x, brow - .04, a + .58)]
        m.quad(*(g if s < 0 else g[::-1][2:] + g[::-1][:2]), GLASS_, TRAIN_GLASS, BLACK_GLASS)
        for z0 in (a + .50, z - .16):                             # the gaps round the door
            side_quad(m, s, w + .006, low + .20, belt + .02, z0 - .012, z0 + .012, (.05, .05, .05), RUBBER)
        side_quad(m, s, w + .006, low + .19, low + .215, a + .50, z - .16, (.05, .05, .05), RUBBER)
        side_quad(m, s, w + .012, belt - .16, belt - .11, a + .56, a + .78, FRAME, RUBBER)
        side_quad(m, s, w + .010, low + .02, low + .17, a + .50, z - .10, FRAME, RUBBER)              # steps
        m.box(*sorted((s * (w + .05), s * (w + .27))), belt + .12, belt + .68, z - .16, z - .05, FRAME, RUBBER)       # mirrors and their arm
        m.box(*sorted((s * w, s * (w + .1))), belt + .55, belt + .60, z - .16, z - .11, FRAME, RUBBER)
        end_quad(m, -1, z - .163, *sorted((s * (w + .07), s * (w + .25))), belt + .15, belt + .65, (.55, .60, .64), STEEL)
    for (z0, y0), (z1, y1) in zip(side[:-1], side[1:]):
        m.quad((w, y0, z0), (-w, y0, z0), (-w, y1, z1), (w, y1, z1), colour, what)
    slope = lambda y: z - .06 - (y - belt) * .28 / (brow - belt) + .014
    y0, y1 = belt + .04, brow - .03
    m.quad((-w + .09, y0, slope(y0)), (w - .09, y0, slope(y0)), (w - .15, y1, slope(y1)), (-w + .15, y1, slope(y1)), GLASS_, TRAIN_GLASS, BLACK_GLASS)
    for x in (-.35, .25):                                         # wipers
        m.quad((x, y0 + .02, slope(y0) + .02), (x + .5, y0 + .05, slope(y0) + .02), (x + .5, y0 + .08, slope(y0) + .02), (x, y0 + .05, slope(y0) + .02), (.03, .03, .03), RUBBER)
    m.box(-w + .06, w - .06, brow + .02, brow + .07, z - .30, z - .10, (.12, .14, .15), RUBBER)                  # visor
    e = z + .012
    end_quad(m, 1, e, -w + .28, w - .28, low + .42, belt - .28, FRAME, RUBBER)                                    # grille
    for k in range(4):
        y = low + .48 + k * (belt - .28 - low - .50) / 4
        end_quad(m, 1, e + .006, -w + .32, w - .32, y, y + .035, (.42, .43, .44), STEEL)
    end_quad(m, 1, e + .008, -.16, .16, belt - .24, belt - .17, (.62, .63, .64), STEEL)
    m.box(-w - .01, w + .01, low - .06, low + .32, z - .16, z + .07, (.20, .205, .21), RUBBER)                    # bumper
    for s in (-1, 1):
        x0, x1 = sorted((s * (w - .06), s * (w - .42)))
        end_quad(m, 1, z + .078, x0, x1, low + .06, low + .25, (.10, .10, .11), RUBBER)
        end_quad(m, 1, z + .084, *sorted((s * (w - .15), s * (w - .39))), low + .08, low + .23, LENS)
        end_quad(m, 1, z + .084, *sorted((s * (w - .07), s * (w - .14))), low + .08, low + .23, AMBER_)
        side_quad(m, s, w + .016, low + .08, low + .20, z - .12, z - .02, AMBER_)
    plate_(m, 1, z + .076, 0, low + .06)
    return m


def arch(m, s, x, z, r):
    """The dark half round of a mudguard over a wheel."""
    t = np.linspace(0, np.pi, 9)
    for a, b in zip(t[:-1], t[1:]):
        p = [(s * x, r + np.sin(k) * (r + .10), z + np.cos(k) * (r + .10)) for k in (a, b)]
        q = [(s * (x - .30), y, zz) for _, y, zz in p]
        m.quad(*((p[0], q[0], q[1], p[1]) if s > 0 else (q[0], p[0], p[1], q[1])), (.07, .07, .075), RUBBER)


def under(m, w, a, b, wheels, r=.46):
    """Frame, tank, boxes and side guards between the wheels, wheels: z of each axle."""
    m.box(-.45, .45, .55, .95, a + .1, b, DARK, RUBBER)
    gap = max(((q, p) for p, q in zip(wheels[:-1], wheels[1:])), key=lambda g: g[0] - g[1]) if len(wheels) > 1 else (b, a)
    z0, z1 = gap[1] + r + .25, gap[0] - r - .25
    if z1 - z0 > 1.4:
        m.box(w - .55, w - .08, .42, .90, z1 - 1.0, z1 - .05, (.55, .57, .58), STEEL)                              # the tank
        m.box(-w + .08, -w + .5, .45, .88, z1 - .75, z1 - .05, FRAME, RUBBER)
        for s in (-1, 1):
            for y in (.50, .76):
                m.box(*sorted((s * (w - .06), s * (w - .02))), y, y + .10, z0, z1 - 1.1, (.52, .54, .55), STEEL)


def box_body(m, w, y0, y1, a, b, colour, what, ribs=0.0, doors=True):
    """A box of panels: frame of metal round it, ribs down the sides, two doors with bars at the back."""
    m.box(-w, w, y0, y1, a, b, colour, what)
    for s in (-1, 1):
        for y in (y0, y1 - .09):
            side_quad(m, s, w + .010, y, y + .09, a, b, (.62, .64, .65), STEEL)
        for z in (a, b - .08):
            side_quad(m, s, w + .012, y0, y1, z, z + .08, (.62, .64, .65), STEEL)
        if ribs:
            for z in np.arange(a + ribs, b - ribs * .5, ribs):
                side_quad(m, s, w + .006, y0 + .1, y1 - .1, z - .018, z + .018, tuple(np.array(colour) * .72), what)
        for z in np.arange(a + .5, b - .3, 2.2):                   # the small orange lamps along the bottom edge
            side_quad(m, s, w + .016, y0 + .02, y0 + .07, z, z + .10, AMBER_)
    for z, s in ((a - .008, -1), (b + .008, 1)):
        for x in (-w, w - .08):
            end_quad(m, s, z, x, x + .08, y0, y1, (.62, .64, .65), STEEL)
        end_quad(m, s, z, -w, w, y1 - .10, y1, (.62, .64, .65), STEEL)
    if doors:
        z = a - .012
        end_quad(m, -1, z, -.012, .012, y0, y1 - .1, (.10, .10, .10), RUBBER)
        for x in (-w * .58, -w * .22, w * .22, w * .58):           # locking bars with their handles
            end_quad(m, -1, z - .012, x - .017, x + .017, y0 + .02, y1 - .12, (.50, .52, .53), STEEL)
            end_quad(m, -1, z - .016, x - .04, x + .14, y0 + .62, y0 + .66, (.35, .36, .37), STEEL)
        for s in (-1, 1):
            for y in np.linspace(y0 + .3, y1 - .4, 4):
                end_quad(m, -1, z - .008, *sorted((s * (w - .10), s * (w - .26))), y, y + .06, (.42, .43, .44), STEEL)


def lorry_box(long=7.4, painted=False):
    """A lorry with a box behind the cab. painted: the cab has the colour and the box a band of it; else the box has it."""
    m = Model()
    a, b = -long / 2, long / 2
    new_cab(m, b - .07, 2.62, 1.10, 1.70, PALE, GRIP if painted else PAINT)
    back = b - 1.95
    if painted:
        box_body(m, 1.22, .98, 3.35, a + .05, back, (.88, .88, .86), PAINT)
        for s in (-1, 1):
            side_quad(m, s, 1.226, 1.55, 2.10, a + .13, back - .08, WHITE, GRIP)
            side_quad(m, s, 1.227, 2.17, 2.25, a + .13, back - .08, WHITE, GRIP)
    else:
        box_body(m, 1.22, .98, 3.35, a + .05, back, WHITE, GRIP)
        m.box(-.95, .95, 2.60, 3.10, b - 1.75, b - .85, PALE, PAINT, skip="u")          # the wind shield on the roof
    axles = [a + 1.65, b - 1.25]
    under(m, 1.18, a + .1, b - 1.0, axles)
    for s in (-1, 1):
        for z in axles:
            wheel(m, s * 1.14, z, .44)
            arch(m, s, 1.15, z, .44)
    m.box(-1.18, 1.18, .46, .60, a, a + .10, FRAME, RUBBER)
    tail(m, a - .01, 1.18, .74)
    return m.stop(-1.22, 1.22, .1, 3.3, a, b)


def trailer(long=12.6, tractor=False, canvas=True):
    """A trailer on its legs, or behind its lorry. canvas: sides of tarpaulin with straps; else a white cold box with a band."""
    m = Model()
    whole = long + (2.9 if tractor else 0)
    a = -whole / 2
    b = a + long
    w = 1.25
    if canvas:
        m.box(-w, w, 1.18, 3.95, a + .06, b, WHITE, GRIP)
        box_body(m, w - .001, 1.18, 3.95, a + .05, a + .055, WHITE, GRIP)                # its back doors
        for s in (-1, 1):
            side_quad(m, s, w + .012, 3.80, 3.95, a, b, (.60, .62, .63), STEEL)
            for z in (a, b - .10):
                side_quad(m, s, w + .012, 1.18, 3.95, z, z + .10, (.60, .62, .63), STEEL)
            z = np.arange(a + .55, b - .3, .62)
            for k, q in enumerate(z):                                # the folds of the tarpaulin: light and dark side by side
                side_quad(m, s, w + .004, 1.22, 3.80, q - .10, q, (.88, .88, .88), GRIP)
                side_quad(m, s, w + .008, 1.02, 1.42, q - .02, q + .02, (.16, .16, .17), RUBBER)
            for q in np.linspace(a + 3.4, b - 3.4, 3):               # the posts behind it
                side_quad(m, s, w + .009, 1.20, 3.80, q - .05, q + .05, (.80, .80, .80), GRIP)
    else:
        box_body(m, w, 1.18, 3.95, a + .05, b, (.88, .89, .88), PAINT, 1.2)
        for s in (-1, 1):
            side_quad(m, s, w + .011, 1.75, 2.55, a + .10, b - .10, WHITE, GRIP)
            side_quad(m, s, w + .011, 2.65, 2.75, a + .10, b - .10, WHITE, GRIP)
        m.box(-.95, .95, 2.35, 3.80, b, b + .42, (.80, .81, .80), PAINT)                 # the cooler
        end_quad(m, 1, b + .43, -.8, .8, 2.45, 3.0, FRAME, RUBBER)
    m.box(-w - .005, w + .005, 1.02, 1.18, a, b + .01, (.34, .35, .36), PAINT)
    axles = [a + 2.0, a + 3.3, a + 4.6]
    for s in (-1, 1):
        for z in axles:
            wheel(m, s * 1.22, z, .48, .34)
            arch(m, s, 1.23, z, .48)
        for y in (.52, .78):
            m.box(*sorted((s * (w - .06), s * (w - .02))), y, y + .10, a + 5.4, b - (3.4 if tractor else 3.0), (.52, .54, .55), STEEL)
        if not tractor:
            m.box(*sorted((s * .75, s * .9)), .06, 1.0, b - 2.7, b - 2.55, (.35, .36, .36), STEEL)
            m.box(*sorted((s * .66, s * .99)), .0, .06, b - 2.8, b - 2.45, (.30, .31, .31), STEEL)
    m.box(-.4, .4, .7, 1.02, a + 1.2, b - 1.0, DARK, RUBBER)
    if tractor:
        z = whole / 2 - .07
        new_cab(m, z, 3.25, 1.22, 2.1, PALE, PAINT if canvas else GRIP, .42)
        m.box(-1.05, 1.05, 3.24, 3.82, z - 1.95, z - .85, PALE, PAINT if canvas else GRIP, skip="uf")
        m.quad((-1.05, 3.24, z - .55), (1.05, 3.24, z - .55), (1.05, 3.82, z - .85), (-1.05, 3.82, z - .85), PALE, PAINT if canvas else GRIP)
        for s in (-1, 1):
            q = [(s * 1.05, 3.24, z - .85), (s * 1.05, 3.24, z - .55), (s * 1.05, 3.82, z - .85)]
            m.tri(q if s < 0 else q[::-1], (s, 0, 0), PALE, (0, 0), PAINT if canvas else GRIP)
        under(m, 1.2, whole / 2 - 5.6, whole / 2 - 1, [whole / 2 - 5.1, whole / 2 - 1.45], .5)
        for s in (-1, 1):
            for q in (whole / 2 - 1.45, whole / 2 - 5.1):
                wheel(m, s * 1.2, q, .50)
                arch(m, s, 1.21, q, .50)
    else:
        end_quad(m, 1, b + .012, -w, w, 1.18, 3.95, (.70, .71, .71), PAINT)
    m.box(-1.2, 1.2, .50, .64, a, a + .10, FRAME, RUBBER)
    tail(m, a - .012, 1.22, .92)
    return m.stop(-1.25, 1.25, .1, 3.9, a, whole / 2)


def from_traffic(name="lorry"):
    """The lorry of the moving traffic, as it is drawn from afar, with its wheels."""
    f = open(os.path.join(HERE, "..", "..", "..", "data", "traffic", name, "body.glb"), "rb").read()
    n = struct.unpack("<I", f[12:16])[0]
    j, blob = json.loads(f[20:20 + n]), f[28 + n:]
    facts = json.load(open(os.path.join(HERE, "..", "..", "..", "data", "traffic", name, "look.json")))
    types = {5126: "<f4", 5121: "u1", 5123: "<u2", 5125: "<u4"}

    def read(i):
        a = j["accessors"][i]
        v = j["bufferViews"][a["bufferView"]]
        wide = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]
        kind = np.dtype(types[a["componentType"]])
        at, step = v.get("byteOffset", 0) + a.get("byteOffset", 0), v.get("byteStride", 0) or kind.itemsize * wide
        raw = np.frombuffer(blob, "u1", count=step * (a["count"] - 1) + kind.itemsize * wide, offset=at)
        q = np.lib.stride_tricks.as_strided(raw, (a["count"], kind.itemsize * wide), (step, 1)).copy().view(kind).reshape(a["count"], wide)
        return q / 255.0 if a.get("normalized") else q
    m = Model()
    w = facts["wheels"]
    put = [("body_2", (0, 0, 0), 1)] + [("wheel_a_1", (s * w["half_track"], w["radius"], z), s) for s in (-1, 1) for z in (w["front_z"], w["rear_z"])]
    for node, at, turn in put:
        mesh = next(q["mesh"] for q in j["nodes"] if q.get("name") == node)
        for p in j["meshes"][mesh]["primitives"]:
            i = read(p["indices"]).ravel()
            v, n_, c = (read(p["attributes"][k])[i].astype(float) for k in ("POSITION", "NORMAL", "COLOR_0"))
            made = j["materials"][p["material"]]["name"]
            v, n_ = v * (turn, 1, turn) + at, n_ * (turn, 1, turn)
            v, n_ = v * (-1, 1, -1), n_ * (-1, 1, -1)                 # it looks along -z, ours along +z
            c, what, uv = c[:, :3], RUBBER, (0, 0)
            if made in ("paint", "bumper"):
                what = GRIP
            elif made in ("glass", "window"):
                c, what, uv = np.full((len(v), 3), .02), TRAIN_GLASS, (-9, 0)
            elif made == "lights":
                c = np.where(v[:, 2:3] > 0, (LENS,), (RED,))
            m.tri(v, n_, c, uv, what)
    low, high = facts["tail"], facts["height"]
    return m.stop(-facts["half_width"], facts["half_width"], .1, high, -low, -facts["nose"])


# ---------------------------------------------------------------- coaches and city buses
def bus_body(long, high, sill, glass_low, glass_high, shoulder=.72):
    """The hull all in one: [model, half its width, back, front]."""
    m = Model()
    w, a, b = 1.27, -long / 2, long / 2
    side = lambda k, lift=0.0: [(-w * k, sill), (-w * k, 1.45), (-w * k * .985, glass_high), (-w * k * .93, high - .22 - lift), (-w * k * shoulder, high - lift), (w * k * shoulder, high - lift), (w * k * .93, high - .22 - lift), (w * k * .985, glass_high), (w * k, 1.45), (w * k, sill)]
    full, nose, tail_ = side(1.0), side(.93, .10), side(.97, .05)
    return m, w, a, b, full, nose, tail_


def coach_bus(long=12.0, high=3.62):
    """A coach: one dark band of glass, luggage doors below, a sweep of the company's colour on white."""
    m, w, a, b, full, nose, tail_ = bus_body(long, high, .34, 1.6, 2.95)
    skin = [WHITE] * 9
    for z0, z1, p in ((a + .25, b - .55, full), (b - .55, b, (full, nose)), (a, a + .25, (tail_, full))):
        section(m, z0, z1, p, skin, PAINT)
    for o, z, s in ((tail_, a, -1), (nose, b, 1)):
        for k in range(len(o)):
            p, q = o[k], o[(k + 1) % len(o)]
            m.tri([(0, 1.7, z), (*q, z), (*p, z)] if s > 0 else [(0, 1.7, z), (*p, z), (*q, z)], (0, 0, s), WHITE, (0, 0), PAINT)
    e = b + .012
    m.quad((-1.08, 1.28, e), (1.08, 1.28, e), (1.02, 3.15, e), (-1.02, 3.15, e), GLASS_, TRAIN_GLASS, BLACK_GLASS)
    end_quad(m, 1, e + .004, -.012, .012, 1.28, 3.10, (.05, .05, .05), RUBBER)
    end_quad(m, 1, e + .006, -.52, .52, 2.90, 3.08, (.75, .50, .10), PAINT)                 # where it goes, in lamps
    for x in (-.75, .1):
        m.quad((x, 1.33, e + .02), (x + .7, 1.36, e + .02), (x + .7, 1.39, e + .02), (x, 1.36, e + .02), (.03, .03, .03), RUBBER)
    end_quad(m, 1, e, -1.12, 1.12, .74, 1.22, WHITE, GRIP)
    end_quad(m, 1, e, -1.12, 1.12, .36, .60, (.22, .225, .23), RUBBER)
    for s in (-1, 1):
        end_quad(m, 1, e + .006, *sorted((s * .62, s * 1.10)), .78, 1.00, FRAME, RUBBER)
        end_quad(m, 1, e + .010, *sorted((s * .66, s * .94)), .80, .98, LENS)
        end_quad(m, 1, e + .010, *sorted((s * .97, s * 1.08)), .80, .98, AMBER_)
    plate_(m, 1, e + .004, 0, .50)
    e = a - .012
    end_quad(m, -1, e, -.98, .98, 2.05, 3.05, GLASS_, TRAIN_GLASS, BLACK_GLASS)
    end_quad(m, -1, e, -1.16, 1.16, 1.12, 1.95, WHITE, GRIP)
    end_quad(m, -1, e - .004, -1.0, 1.0, .72, 1.05, (.12, .12, .13), RUBBER)                # the slats before the engine
    for k in range(3):
        end_quad(m, -1, e - .008, -.96, .96, .77 + k * .1, .80 + k * .1, (.35, .36, .37), PAINT)
    for s in (-1, 1):
        for y, c in ((1.20, RED), (1.40, AMBER_), (1.60, RED)):
            end_quad(m, -1, e - .008, *sorted((s * .98, s * 1.14)), y, y + .17, c)
    plate_(m, -1, e - .006, 0, .58)
    axles = (b - 2.75, a + 3.35)
    for s in (-1, 1):
        x, up = s * (w + .008), s * (w * .985 + .012)
        q = [(x, 1.66, b - .62), (x, 1.66, a + .45), (up, 2.93, a + .45), (up, 2.93, b - .62)]
        m.quad(*(q if s > 0 else [q[1], q[0], q[3], q[2]]), GLASS_, TRAIN_GLASS, BLACK_GLASS)
        for z in np.arange(a + 1.9, b - 1.2, 1.55):                # the joints between the panes
            m.box(*sorted((x, s * (w + .013))), 1.66, 2.89, z - .02, z + .02, (.05, .055, .06), RUBBER, skip="udbf")
        # The sweep: a slanting field of colour at the back and two stripes that run to the front.
        for z0, z1, z2, z3 in ((a + .3, a + 3.0, a + 4.6, a + .3), (a + 3.3, a + 3.8, a + 5.4, a + 4.9)):
            q = [(s * (w + .005), .66, z1), (s * (w + .005), .66, z0), (s * (w + .005), 1.63, z3), (s * (w + .005), 1.63, z2)]
            m.quad(*(q if s > 0 else [q[1], q[0], q[3], q[2]]), WHITE, GRIP)
        side_quad(m, s, w + .005, 1.50, 1.60, a + 5.3, b - .7, WHITE, GRIP)
        for z in (b - 4.3, b - 5.7, b - 7.1):                      # luggage doors
            if abs(z - axles[1]) > .9:
                side_quad(m, s, w + .007, .66, 1.40, z - .010, z + .010, (.25, .26, .27), RUBBER)
        side_quad(m, s, w + .007, 1.40, 1.415, b - 7.2, b - 3.5, (.35, .36, .37), RUBBER)
        side_quad(m, s, w + .006, .36, .64, a + .3, b - .7, (.24, .245, .25), PAINT)
        for z in np.arange(a + 1.0, b - 1.0, 2.6):
            side_quad(m, s, w + .010, .60, .66, z, z + .1, AMBER_)
        if s < 0:                                                  # doors, on the right as it drives
            for z, d in ((b - 1.02, .40), (a + long * .44, .38)):
                side_quad(m, s, w + .016, .44, 2.82, z - d - .05, z + d + .05, (.30, .31, .32), RUBBER)
                side_quad(m, s, w + .020, .56, 2.74, z - d, z + d, GLASS_, TRAIN_GLASS, BLACK_GLASS)
        for z in axles:
            m.disc((s * (w + .009), .50, z), (s, 0, 0), .62, (.02, .02, .02), RUBBER, 16)
            wheel(m, s * (w + .02), z, .50)
        m.box(*sorted((s * (w - .10), s * (w + .22))), 2.92, 2.99, b - .02, b + .30, FRAME, RUBBER)       # the mirrors hang before it
        m.box(*sorted((s * (w + .02), s * (w + .24))), 2.30, 2.92, b + .18, b + .32, FRAME, RUBBER)
    m.box(-.85, .85, high - .02, high + .17, -2.4, .2, (.80, .81, .80), PAINT, skip="u")
    m.box(-.35, .35, high - .02, high + .05, 2.4, 3.1, (.70, .71, .70), PAINT, skip="u")
    m.quad((-w, .35, a), (w, .35, a), (w, .35, b), (-w, .35, b), DARK, RUBBER)
    return m.stop(-w, w, .1, high, a, b)


def city_bus(long=12.0, high=3.05):
    """A low city bus: tall panes, three doors, the number and where it goes over the glass, all in the colour of the town."""
    m, w, a, b, full, nose, tail_ = bus_body(long, high, .26, 1.05, 2.45, .84)
    skin = [WHITE] * 9
    for z0, z1, p in ((a + .25, b - .40, full), (b - .40, b, (full, nose)), (a, a + .25, (tail_, full))):
        section(m, z0, z1, p, skin, GRIP)
    for o, z, s in ((tail_, a, -1), (nose, b, 1)):
        for k in range(len(o)):
            p, q = o[k], o[(k + 1) % len(o)]
            m.tri([(0, 1.6, z), (*q, z), (*p, z)] if s > 0 else [(0, 1.6, z), (*p, z), (*q, z)], (0, 0, s), WHITE, (0, 0), GRIP)
    e = b + .012
    m.quad((-1.10, .98, e), (1.10, .98, e), (1.06, 2.42, e), (-1.06, 2.42, e), GLASS_, TRAIN_GLASS, BLACK_GLASS)
    end_quad(m, 1, e, -1.02, 1.02, 2.46, 2.78, (.02, .02, .02), RUBBER)
    end_quad(m, 1, e + .006, -.92, -.62, 2.51, 2.73, (.90, .62, .12), PAINT)
    for k in range(9):
        end_quad(m, 1, e + .006, -.46 + k * .15, -.36 + k * .15, 2.55, 2.69, (.86, .56, .10), PAINT)
    end_quad(m, 1, e, -1.12, 1.12, .30, .50, (.16, .165, .17), RUBBER)
    for s in (-1, 1):
        end_quad(m, 1, e + .006, *sorted((s * .66, s * 1.10)), .58, .82, FRAME, RUBBER)
        end_quad(m, 1, e + .010, *sorted((s * .70, s * .95)), .61, .79, LENS)
        end_quad(m, 1, e + .010, *sorted((s * .98, s * 1.08)), .61, .79, AMBER_)
    plate_(m, 1, e + .004, 0, .40)
    e = a - .012
    end_quad(m, -1, e, -.95, .95, 1.72, 2.40, GLASS_, TRAIN_GLASS, BLACK_GLASS)
    end_quad(m, -1, e, .45, .90, 2.48, 2.72, (.02, .02, .02), RUBBER)
    end_quad(m, -1, e - .004, .55, .80, 2.52, 2.68, (.90, .62, .12), PAINT)
    end_quad(m, -1, e - .004, -.95, .95, .62, 1.28, (.13, .13, .14), RUBBER)
    for k in range(5):
        end_quad(m, -1, e - .008, -.9, .9, .67 + k * .12, .70 + k * .12, (.32, .33, .34), PAINT)
    for s in (-1, 1):
        for y, c in ((1.32, RED), (1.50, AMBER_), (1.68, RED)):
            end_quad(m, -1, e - .008, *sorted((s * 1.02, s * 1.17)), y, y + .15, c)
    plate_(m, -1, e - .006, 0, .48)
    axles = (b - 2.7, a + 3.3)
    for s in (-1, 1):
        x, up = s * (w + .008), s * (w * .985 + .010)
        q = [(x, 1.12, b - .48), (x, 1.12, a + .7), (up, 2.42, a + .7), (up, 2.42, b - .48)]
        m.quad(*(q if s > 0 else [q[1], q[0], q[3], q[2]]), GLASS_, TRAIN_GLASS, BLACK_GLASS)
        for z in np.arange(a + 2.0, b - 1.0, 1.42):
            m.box(*sorted((x, s * (w + .014))), 1.12, 2.40, z - .03, z + .03, (.07, .075, .08), RUBBER, skip="udbf")
        side_quad(m, s, w + .006, .92, 1.00, a + .3, b - .5, (.90, .90, .88), PAINT)           # a white line under the glass
        side_quad(m, s, w + .006, .28, .44, a + .3, b - .5, (.17, .175, .18), PAINT)
        if s < 0:
            for z, d in ((b - 1.05, .55), (.35, .62), (a + 1.75, .55)):
                side_quad(m, s, w + .016, .34, 2.44, z - d - .05, z + d + .05, (.28, .29, .30), RUBBER)
                for t in (-1, 1):                                  # two leaves each
                    side_quad(m, s, w + .020, .44, 2.36, *sorted((z + t * .03, z + t * d)), GLASS_, TRAIN_GLASS, BLACK_GLASS)
            side_quad(m, s, w + .016, 2.18, 2.38, b - 3.2, b - 2.0, (.86, .56, .10), PAINT)
        for z in axles:
            m.disc((s * (w + .009), .50, z), (s, 0, 0), .62, (.02, .02, .02), RUBBER, 16)
            wheel(m, s * (w + .02), z, .50)
        m.box(*sorted((s * (w - .06), s * (w + .27))), 2.10, 2.46, b + .04, b + .16, FRAME, RUBBER)
    for z0, z1 in ((-4.6, -2.2), (1.2, 3.2)):
        m.box(-.80, .80, high - .02, high + .20, z0, z1, (.84, .85, .84), PAINT, skip="u")
    m.quad((-w, .27, a), (w, .27, a), (w, .27, b), (-w, .27, b), DARK, RUBBER)
    return m.stop(-w, w, .1, high, a, b)


# ---------------------------------------------------------------- the forecourt and its building site
def planter(long=2.4, wide=.95):
    """A trough of pale concrete with a clipped, slightly uneven bush in it."""
    m = Model()
    a, b = long / 2, wide / 2
    m.box(-a, a, -.2, .52, -b, b, (.70, .69, .66), CONCRETE, skip="ut")
    m.box(-a, a, .52, .521, -b, b, (.17, .13, .10), PAINT, skip="urlfb")
    for x0, x1, z0, z1 in ((-a, a, b - .07, b), (-a, a, -b, -b + .07), (-a, -a + .07, -b, b), (a - .07, a, -b, b)):
        m.box(x0, x1, .50, .56, z0, z1, (.74, .73, .70), CONCRETE, skip="u")
    dice = np.random.default_rng(4)
    n, k = 8, 4
    x = np.linspace(-a + .10, a - .10, n)
    ring = [(-b + .10, .50), (-b + .06, .85), (-b + .14, 1.12), (0, 1.22), (b - .14, 1.12), (b - .06, .85), (b - .10, .50)]
    p = np.array([[(xx, y, z) for z, y in ring] for xx in x])
    p += dice.normal(0, .035, p.shape) * (1, 1, 1)
    p[0, :, 0], p[-1, :, 0] = x[0], x[-1]
    for i in range(n - 1):
        for j in range(len(ring) - 1):
            g = .75 + .45 * dice.random()
            m.quad(p[i, j], p[i, j + 1], p[i + 1, j + 1], p[i + 1, j], (.15 * g, .27 * g, .09 * g), PAINT)
    for i, s in ((0, -1), (n - 1, 1)):
        c = p[i].mean(0)
        for j in range(len(ring)):
            t = [c, p[i, j], p[i, (j + 1) % len(ring)]]
            m.tri(t if s > 0 else t[::-1], (s, 0, 0), (.13, .23, .08), (0, 0), PAINT)
    return m.stop(-a, a, 0, 1.0, -b, b)


def tree_bed(r=1.1):
    """A square of soil in a low stone rim, for a young tree with a few plants at its foot."""
    m = Model()
    for x0, x1, z0, z1 in ((-r, r, r - .16, r), (-r, r, -r, -r + .16), (-r, -r + .16, -r + .16, r - .16), (r - .16, r, -r + .16, r - .16)):
        m.box(x0, x1, -.2, .24, z0, z1, (.72, .71, .68), CONCRETE, skip="u")
    m.box(-r + .16, r - .16, .15, .16, -r + .16, r - .16, (.16, .12, .09), PAINT, skip="urlfb")
    m.add(heap(r * .86, .26, (.17, .29, .10), 5), (0, .14, 0))
    return m


def info_pillar():
    """A tall board with the plan of the town and the lines, lit from within."""
    m = Model()
    m.box(-.48, .48, -.3, .22, -.14, .14, (.20, .21, .22), PAINT, skip="u")
    m.box(-.46, .46, .22, 2.45, -.10, .10, (.12, .20, .34), PAINT, skip="u")
    for s in (-1, 1):
        end_quad(m, s, s * .105, -.38, .38, .50, 1.75, (1, 1, 1), 8, ((0, 1), (1, 1), (1, 0), (0, 0)))
        end_quad(m, s, s * .105, -.16, .16, 1.98, 2.30, (.90, .90, .88), PAINT)
        end_quad(m, s, s * .110, -.035, .035, 2.03, 2.17, (.10, .22, .50), PAINT)
        end_quad(m, s, s * .110, -.035, .035, 2.20, 2.26, (.10, .22, .50), PAINT)
    return m.stop(-.48, .48, 0, 2.4, -.14, .14)


def site_fence(long=3.45, high=2.0):
    """One field of the wire fence round a building site, on two feet of concrete."""
    m = Model()
    a = long / 2
    for x in (-a + .03, a - .03):
        m.tube((x, .05, 0), (x, high, 0), .021, .021, ZINC, STEEL, 5, cap=True)
        m.box(x - .12, x + .12, 0, .14, -.36, .36, (.52, .52, .50), CONCRETE, skip="u")
    for y in (.16, high - .02):
        m.tube((-a, y, 0), (a, y, 0), .017, .017, ZINC, STEEL, 5)
    for s in (-1, 1):
        q = [(-a, .16, 0), (a, .16, 0), (a, high - .02, 0), (-a, high - .02, 0)]
        m.quad(*(q if s > 0 else [q[1], q[0], q[3], q[2]]), (.50, .53, .54), BARS, ((0, 0), (long, 0), (long, high), (0, high)), True)
    return m.stop(-a, a, 0, 1.6, -.04, .04)


def site_hut():
    """A container with a door and a window, as builders have them."""
    m = Model()
    w, h, d = 3.0, 2.6, 1.22
    m.box(-w, w, .12, h, -d, d, WHITE, GRIP)
    m.box(-w + .1, w - .1, .0, .12, -d + .1, d - .1, DARK, RUBBER, skip="t")
    for x in np.arange(-w + .15, w, .30):
        for s in (-1, 1):
            if s > 0 and (-2.6 < x < -1.5 or -.4 < x < 1.6):
                continue
            end_quad(m, s, s * (d + .006), x - .05, x + .05, .3, h - .2, (.82, .82, .82), GRIP)
    for y in (.12, h - .14):
        m.box(-w - .02, w + .02, y, y + .14, -d - .02, d + .02, (.46, .47, .48), PAINT)
    end_quad(m, 1, d + .012, -2.5, -1.6, .26, 2.3, (.75, .76, .75), PAINT)
    end_quad(m, 1, d + .018, -1.75, -1.68, 1.2, 1.35, FRAME, RUBBER)
    end_quad(m, 1, d + .012, -.3, 1.5, 1.05, 2.1, (.80, .81, .80), PAINT)
    end_quad(m, 1, d + .018, -.24, 1.44, 1.11, 2.04, GLASS_, TRAIN_GLASS, BLACK_GLASS)
    end_quad(m, 1, d + .024, .57, .63, 1.11, 2.04, (.80, .81, .80), PAINT)
    return m.stop(-w, w, 0, h, -d, d)


def digger():
    """A small yellow excavator with its arm on the ground."""
    m = Model()
    y_, k = (.86, .60, .07), (.12, .12, .13)
    for s in (-1, 1):
        x0, x1 = sorted((s * .62, s * 1.02))
        prof = [(-1.25, .30), (-1.0, .04), (1.0, .04), (1.25, .30), (1.0, .60), (-1.0, .60)]
        for (z0, a0), (z1, a1) in zip(prof, prof[1:] + prof[:1]):
            m.quad((x1, a0, z0), (x1, a1, z1), (x0, a1, z1), (x0, a0, z0), k, RUBBER)
        for q, t in ((x0, -1), (x1, 1)):
            for i in range(1, 5):
                p = [(q, a, z) for z, a in (prof[0], prof[i], prof[i + 1])]
                m.tri(p if t < 0 else p[::-1], (t, 0, 0), (.16, .16, .17), (0, 0), RUBBER)
            for z in (-.85, 0, .85):
                m.disc((q + t * .01, .32, z), (t, 0, 0), .20, (.30, .30, .31), STEEL, 8)
    m.box(-.65, .65, .30, .62, -.6, .6, k, RUBBER)
    m.box(-.95, .95, .66, 1.45, -1.35, .15, y_, PAINT)
    m.box(-.95, .95, .66, 1.0, .15, .95, y_, PAINT)
    m.box(-.93, .93, .74, 1.0, -1.40, -1.35, k, RUBBER)
    m.box(-.93, -.05, 1.0, 2.35, -.35, .90, FRAME, PAINT)                     # the cab, on the left
    m.box(-.96, -.02, 2.35, 2.45, -.42, .98, y_, PAINT)
    end_quad(m, 1, .906, -.86, -.12, 1.08, 2.28, GLASS_, TRAIN_GLASS, BLACK_GLASS)
    side_quad(m, -1, .936, 1.2, 2.28, -.25, .80, GLASS_, TRAIN_GLASS, BLACK_GLASS)
    side_quad(m, 1, -.044, 1.45, 2.28, -.25, .80, GLASS_, TRAIN_GLASS, BLACK_GLASS)

    def beam(p, q, w, h0, h1, c):
        p, q = np.array(p, float), np.array(q, float)
        d = (q - p) / np.linalg.norm(q - p)
        u = np.array([0, d[2], -d[1]])
        A = [p + u * h0 + (-w, 0, 0), p + u * h0 + (w, 0, 0), p - u * h0 + (w, 0, 0), p - u * h0 + (-w, 0, 0)]
        B = [q + u * h1 + (-w, 0, 0), q + u * h1 + (w, 0, 0), q - u * h1 + (w, 0, 0), q - u * h1 + (-w, 0, 0)]
        for i in range(4):
            j = (i + 1) % 4
            m.quad(A[i], B[i], B[j], A[j], c)
        m.quad(A[3], A[2], A[1], A[0], c)
        m.quad(B[0], B[1], B[2], B[3], c)
    beam((.30, 1.05, .8), (.30, 2.75, 2.2), .11, .17, .20, y_)
    beam((.30, 2.75, 2.2), (.30, 2.10, 3.5), .11, .20, .13, y_)
    beam((.30, 2.35, 3.2), (.30, .75, 3.75), .09, .15, .10, y_)
    beam((.30, 1.35, 1.35), (.30, 2.35, 2.0), .05, .05, .05, (.60, .61, .62))
    m.box(-.08, .68, .05, .62, 3.35, 3.85, k, STEEL)
    return m.stop(-1.02, 1.02, 0, 2.3, -1.4, 1.2)


def heap(r=2.6, high=1.35, colour=(.55, .50, .42), seed=2):
    """Gravel or earth, tipped off a lorry."""
    m = Model()
    dice = np.random.default_rng(seed)
    n = 12
    t = np.linspace(0, 2 * np.pi, n, endpoint=False)
    rings = [(1.0, -.06), (.72, .36), (.42, .74), (.14, .97)]
    p = np.array([[(np.cos(q) * r * k * dice.uniform(.88, 1.1), high * h * dice.uniform(.9, 1.1), np.sin(q) * r * .8 * k * dice.uniform(.88, 1.1)) for q in t] for k, h in rings])
    top = np.array([.1, high, 0])

    def face(a, b, c):
        f = np.cross(np.subtract(b, a), np.subtract(c, a))
        if f[1] < 0:
            b, c, f = c, b, -f
        m.tri([a, b, c], f / max(np.linalg.norm(f), 1e-9), np.array(colour) * dice.uniform(.88, 1.1), (0, 0), CONCRETE)
    for i in range(len(rings) - 1):
        for j in range(n):
            q = (j + 1) % n
            face(p[i, j], p[i, q], p[i + 1, q])
            face(p[i, j], p[i + 1, q], p[i + 1, j])
    for j in range(n):
        face(p[-1, j], p[-1, (j + 1) % n], top)
    return m.stop(-r * .5, r * .5, 0, high * .7, -r * .4, r * .4)


def pallets():
    """Paving stones on pallets, wrapped, and some boards."""
    m = Model()
    for x, h, c in ((-.75, .85, (.60, .59, .56)), (.75, .60, (.66, .62, .56))):
        for z in (-.5, 0, .42):
            m.box(x - .6, x + .6, 0, .10, z - .06, z + .06, (.52, .40, .26), WOOD, skip="u")
        m.box(x - .62, x + .62, .10, .14, -.55, .55, (.55, .43, .28), WOOD)
        for k in range(int(h / .12)):
            m.box(x - .56 + .01 * (k % 2), x + .56 - .01 * (k % 2), .14 + k * .12, .255 + k * .12, -.50, .50, c, CONCRETE, skip="u")
    return m.stop(-1.35, 1.35, 0, .8, -.55, .55)


def barrier_board():
    """A red and white board on two feet, with a lamp."""
    m = Model()
    for x in (-.9, .9):
        m.box(x - .03, x + .03, .0, 1.05, -.03, .03, ZINC, STEEL, skip="u")
        m.box(x - .15, x + .15, 0, .10, -.40, .40, (.12, .12, .12), RUBBER, skip="u")
    for s in (-1, 1):
        for k in range(8):
            c = (.72, .06, .05) if k % 2 else (.90, .90, .88)
            x = -1.0 + k * .25
            q = [(x, .75, s * .04), (x + .25, .75, s * .04), (x + .25, 1.0, s * .04), (x, 1.0, s * .04)]
            m.quad(*(q if s > 0 else [q[1], q[0], q[3], q[2]]), c)
    m.tube((-.9, 1.05, 0), (-.9, 1.24, 0), .08, .08, (.85, .50, .05), PAINT, 8, cap=True)
    return m.stop(-1.0, 1.0, 0, 1.0, -.1, .1)


def kinds():
    return {
        "coach_bus": (coach_bus(), "stop", 700), "city_bus": (city_bus(), "stop", 700),
        "lorry_box": (lorry_box(), "stop", 620), "lorry_cab": (lorry_box(7.4, True), "stop", 620), "lorry_canvas": (from_traffic(), "stop", 620),
        "trailer": (trailer(), "stop", 700), "semi": (trailer(13.2, True), "stop", 700), "semi_cold": (trailer(13.2, True, False), "stop", 700),
        "planter": (planter(), "stop", 420), "tree_bed": (tree_bed(), "", 320), "info": (info_pillar(), "stop", 420), "site_fence": (site_fence(), "knock", 420), "site_hut": (site_hut(), "stop", 600),
        "digger": (digger(), "stop", 600), "heap": (heap(), "stop", 520), "pallets": (pallets(), "stop", 320), "barrier": (barrier_board(), "knock", 320)}
