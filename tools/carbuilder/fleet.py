"""The other vehicles on the road: everything their files in fleet/ share. They are made like the player's cars, only
lighter: a near version seen from the next lane, a middle one, and a far one in a single piece with its wheels.
All lamps are flat pieces of one material, "lights"; see finish_lights()."""
import numpy as np
import look
from shape import *
from mesh import *
from parts import *
from coach import smooth_sheet, circle_arch, low_arch, open_arches, belly, lining

DETAIL = ((.0030, .022, .065), (.0075, .055, .09), (.016, .11, .14))      # tolerance, shortest side, first grid, by level
FINE = (.035, .07, .07)
SLACK = {'paint': (.0014, .0050, .014), 'glass': (.0015, .0050, .014), 'inside': (.006, .014, .03), 'other': (.0026, .0070, .018)}
# What the lamps do; the game's lamp shader reads the number from the colour's last part.
LIGHTS = ['lamp', 'fog', 'tail', 'reverse', 'amber_l', 'amber_r', 'plate_r']


def tint(p, r, g, b, mat='white_plastic'):
    """A piece in any colour (as seen on screen, 0 to 1), as smooth as the material it is given."""
    for q in (p if isinstance(p, list) else [p]):
        q.mat = mat
        q.C = np.tile(look.srgb_to_linear([r, g, b]) / look.srgb_to_linear(look.PARTS[mat][:3]), (len(q.V), 1))
    return p


def finish_lights(p):
    """Tells the lamp shader about a lamp: where on it a point lies, how big it is, and what kind it is.
    The two sides of the car are two lamps, unless the piece is one across the middle."""
    x = p.V[:, 0]
    whole = np.abs(x).min() < .05
    w = np.zeros(len(x), int) if whole else (x > 0).astype(int)
    p.UV = np.zeros((len(x), 2)); C = np.ones((len(x), 4))
    for side in (0, 1):
        k = w == side
        if k.any():
            lo, hi = p.V[k][:, :2].min(0), p.V[k][:, :2].max(0)
            p.UV[k] = p.V[k][:, :2] - (lo + hi) / 2
            C[k, 1:3] = np.minimum(hi - lo, 1)
    C[:, 3] = (LIGHTS.index(p.mat) + .5) / 8
    p.C = C
    return p


class Coach:
    """A body in the making: its shells (sheet metal first, then bumpers) and the pieces taken from them so far."""

    def __init__(s, d, F, lo, hi, guides=(), dense=(), detail=DETAIL):
        s.d, s.near, s.far, s.fine = d, d == 0, d == 2, FINE[d]
        s.F, s.outside, s.box = F, [F], (lo, hi)
        tol, lmin, cell = detail[d]
        s.s = Shell(F, lo, hi, cell, tol, lmin, (.16, .25, .5)[d], guides=guides if d < 2 else (), shade=(.03, .07, None)[d], dense=dense if d < 2 else ())
        s.s.loose = s.loose = (3, 4, 4)[d]
        s.shells, s.P, s.openings = [s.s], [], []
        s.give = (.20, .24, .22)[d]     # how far apart the points are of what a dent must push along (see body())
        s.grid = (.06, .003, .04)       # the lining: first grid, tolerance, shortest side
        s.behind = .02                  # how far the wheel wells stay behind the sheet metal

    def add(s, *pieces):
        for p in pieces:
            s.P.extend(p if isinstance(p, list) else [p])

    def bumper(s, F, y, z, reach=97, **k):
        """A bumper as a sheet of its own; what of it lies inside the body goes, and the other way round."""
        b = smooth_sheet(F, max(s.d, 1), y, z, reach, fan=True, **k)
        if not s.far:
            s.s.drop(F); b.drop(s.F)
        b.loose = s.loose
        s.shells.append(b); s.outside.append(F)
        return b

    def arches(s, arch, lip=.026):
        s.arch = arch
        s.add(open_arches(s.shells, arch, s.d, lip))

    # ---- windows
    def side_windows(s, frame, panes, above=.6, x=.42, slope=.22):
        """frame: the black outline round them all, seen from the side; panes: the glass in it."""
        up = lambda P, N: (np.abs(P[:, 0]) > x) & (P[:, 1] > above) & (np.abs(N[:, 0]) > slope)
        s.s.cut(seen(frame, SIDE), 'dlo', up, 'body', s.fine)
        for g in panes if not s.far else ():
            s.s.cut(seen(g, SIDE), 'pane', up, 'dlo', s.fine)
            s.openings.append((seen(g, SIDE), up))
        if s.far:
            s.s.name('pane', lambda P, N: P[:, 1] > 0, 'dlo')

    def screen(s, outline, where, seal=.018):
        f = seen(outline, FRONT, False)
        s.s.cut(f, 'seal', where, 'body', s.fine)
        if not s.far:
            s.s.cut(lambda P: f(P) + seal, 'pane', where, 'seal', s.fine)
            s.openings.append(((lambda P: f(P) + seal), where))
        else:
            s.s.name('pane', where, 'seal')

    def glaze(s, frame='trim'):
        if s.far:
            s.add(s.s.part('pane', 'window')); return          # the same glass, but nothing to be seen through it
        s.add(s.s.part('pane', 'glass', .005), s.s.rim('pane', None, 'rubber', .035))
        for tag, mat in (('dlo', frame), ('seal', 'rubber')):
            if (s.s.L == tag).any():
                s.add(s.s.part(tag, mat))

    # ---- lines and patches on the sheet metal
    def gap(s, line, view=SIDE, where=None, width=.0052, only='body', shell=None, **k):
        """A shut line: here only a dark line on the surface, which from the next lane looks the same as a groove."""
        if s.near:
            q = shell or s.s
            where = where or (lambda P, N: (np.abs(N[:, 0]) > .3) & (np.abs(P[:, 0]) > .4) & (P[:, 1] > .2))
            tag = 'gap%d' % len(s.P)
            q.strip(line, view, width, tag, where, only, .06, **k)
            s.add(q.part(tag, 'gap'))

    def patch(s, field, label, mat, where, shell=None, only='body', high=0., deep=0., wall='trim', fine=None, count=None):
        """A patch of another material: level with the panel, standing proud by `high`, or `deep` behind an opening."""
        q = shell or s.s
        q.cut(field, label, where, only, fine or (.035, .042, .06)[s.d], count=count if s.near else None)
        if high and not s.far:
            s.add(q.raised(label, mat, high))
        elif deep and not s.far:
            v = (0, 0, deep if q.centres()[q.L == label][:, 2].mean() < 0 else -deep)
            s.add(q.part(label, mat, v), q.rim(label, v, wall))
        else:
            s.add(q.part(label, mat))

    def lamp(s, outline, kind, where, shell=None, only='body', rim='trim', fine=None, view=FRONT, upto=None):
        """A lamp cut into the panel; amber is left and right by itself. outline: points seen from the front, or a field.
        upto: where one that goes round the corner ends, as z."""
        q = shell or s.s
        g = outline if callable(outline) else seen(outline, view)
        f = g if upto is None else lambda P: np.maximum(g(P), (P[:, 2] - upto) * (1 if upto < 0 else -1))
        tag = '%s%d' % (kind, len(s.P))
        q.cut(f, tag, where, only, fine or (.035, .06, .1)[s.d])
        if s.near and rim:
            s.add(q.rim(tag, None, rim, .008))
        if kind == 'amber':
            for sg, m in ((-1, 'amber_l'), (1, 'amber_r')):
                q.name(tag + m, lambda P, N: P[:, 0] * sg > 0, tag); s.add(q.part(tag + m, m, .003 * s.near))
        else:
            s.add(q.part(tag, kind, .003 * s.near))

    def front(s, x, y, F=None, z0=-3.6, z1=-.2):
        """How far forward the body stands at (x, y)."""
        return ahead(F or s.F, x, y, z0, z1)

    def back(s, x, y, F=None, z0=3.6, z1=.2):
        return ahead(F or s.F, x, y, z0, z1)

    def wide(s, z, y):
        """Half the body's width at a place seen from the side."""
        lo, hi = .2, 1.6
        for _ in range(26):
            m = (lo + hi) / 2
            lo, hi = (m, hi) if s.F(np.array([[m, y, z]]))[0] < 0 else (lo, m)
        return lo

    def bars(s, x0, x1, ys, push=.012, mat='grille', h=.006, deep=.010, F=None, n=5):
        """Level bars across an opening in the front, following its curve."""
        for y in ys if not s.far else ():
            x = np.linspace(x0, x1, n)
            s.add(bar([(-deep, -h), (deep, -h), (deep, h), (-deep, h)], np.stack([x, 0 * x + y, s.front(np.abs(x), 0 * x + y, F) + push], 1), mat, angle=30, caps=False))

    def handles(s, at, w=.15, h=.030, out=.010, mat='trim', tilt=4):
        for z, y in at if not s.far else ():
            s.add(both(handle((s.wide(z, y) - .001, y, z), w, h, out, mat, 1, tilt)))

    def mirrors(s, at, size=(.085, .058, .045), mat='trim', arm=.10):
        """Door mirrors on short arms. at: middle of the right-hand one."""
        x, y, z = at; a, b, c = size
        g = np.array([[-1, 1], [1, 1], [1, -1], [-1, -1]])
        if s.far:
            s.add(both(box(at, (2 * a, 2 * b, 2 * c), mat))); return
        s.add(both(box(at, (2 * a, 2 * b, 2 * c), mat, min(a, b, c) * .55, seg=2)))
        s.add(both(box((x, y, z + c + .0005), (1.72 * a, 1.65 * b, .002), 'mirror')))
        s.add(both(bar([(-.014, -.010), (.014, -.010), (.014, .010), (-.014, .010)], [(x - a - arm, y - b * .8, z), (x - a * .6, y - b * .35, z)], mat, up=(0, 0, 1))))

    def plates(s, front, rear, size=(.52, .112)):
        for at, mat, way in ((front, 'plate', -1), (rear, 'plate_r', 1)):
            if at:
                x, y, z = at
                s.add(box(at, (*size, .004), mat))
                if s.near:
                    s.add(box((x, y, z - way * .004), (size[0] + .014, size[1] + .014, .008), 'trim'))

    # ---- below and inside
    def underneath(s, axles, arch_r, arch_y, y=.19, x_in=.46, floor=.22, pipe=(-.45, 2.1), ends=None):
        solidF = lambda P: np.minimum.reduce([f(P) for f in s.outside])
        for z in axles:
            w = both(well(arch_r + .015, arch_y, z, x_in, solidF, max(s.d, 1), floor, s.behind))
            s.add(w, [q.flipped() for q in w] if not s.far else [])
        s.add(underbody(max(s.d, 1), ends[0], ends[1], y, pipe[0], pipe[1], axles) if not s.far else [])

    def finish_sheets(s, below=.25, dark=None, bumpers='bumper'):
        """What is left of the sheet metal becomes paint, and black where it faces the road; dark: the label of a lower part in plain
        plastic. bumpers: what those are made of ("bumper" is painted on some cars and black on others, as the game likes)."""
        if s.far:                       # the coarse grid breaks up the lower edge: a level line hides that
            q = s.s
            q.cut(lambda P: P[:, 1] - below + .02, 'belly', None, 'body', s.fine)
            s.add(q.part('body', 'paint'), q.part('belly', 'under'))
        else:
            s.add(belly(s.shells[:1], s.d, below, dark=dark, fine=s.fine if s.fine > FINE[s.d] else None))
        for q in s.shells[1:]:
            s.add(q.part('body', bumpers))

    def inside(s, keep, floor=.28, z=(-.6, 1.5), belt=.86, half=.70, dash=None, seats=(), bench_=(), wheel=None, screen=None, cloth='cloth', shelf_=None):
        """keep(centres): what of the shell gets a lining. dash: (y, z, width); seats: [(x, y, z)]; bench_: [(y, z, width)];
        screen: (field ws(x, y), y, back) for the shelf below the windscreen."""
        if s.far:
            return
        s.add(lining(s.F, s.openings, s.arch, 1, keep, lo=s.box[0], hi=s.box[1], grid=s.grid))
        at, *rest = cabin(s.F, floor, z[0], z[1], belt, half, 1)
        s.add(slab(at.V.min(0) / 2 + at.V.max(0) / 2, np.ptp(at.V, axis=0), at.mat, .15), rest)
        if dash:
            s.add(dashboard(dash[0], dash[1], dash[2], -.37, 1, *dash[3:]))
        if screen:
            s.add(cowl(*screen, half, 1))
        q = max(s.d, 1)
        for c in seats:
            s.add(seat(*c, q + (s.d > 0), cloth, head=s.near))
        for b in bench_:
            s.add(bench(*b, q + (s.d > 0), cloth))
        if shelf_:
            s.add(shelf(s.F, *shelf_, 1))
        if wheel:
            s.add(steering_wheel(*wheel, q))

    def exhaust(s, at, r=.021):
        if not s.far:
            s.add(tailpipe(at, r, .25, 1))

    def body(s):
        """All pieces. What lies close behind the sheet metal gets points as near to each other as that has, or its long edges
        stay where they are when the metal is pushed in, and come out through it."""
        most = dict.fromkeys(('carpet', 'liner', 'under'), s.give) | dict.fromkeys(('headlining', 'dash'), .42)
        return [split(p, most[p.mat], .43) if p.mat in most else p for p in s.P if p is not None and len(p.T)]


# ---------------------------------------------------------------- wheels: closed on the inside by a plain dark disc, 700 to 2000 triangles
def _tyre(R, width, r, n):
    w, h = width / 2, R - r
    p = [(r - .004, .80 * w), (r + .10 * h, .93 * w), (r + .45 * h, 1.0 * w), (r + .80 * h, .94 * w), (R - .001, .74 * w)]
    return lathe([(0, -.80 * w)] + [(a, -x) for a, x in p[1:]] + p[::-1], n, 'tyre', 34)


def _squeezed(pieces, k):
    """A wheel made for another rim: narrower or wider across, not in depth."""
    for p in pieces:
        p.V = p.V * [1, k, k]
    return pieces


def steel(R, width, r, face, d, holes=10, colour=(.62, .63, .64), cap='trim', dish=.020):
    """A pressed steel wheel, painted: a raised ring, a row of round holes, nuts round a small cap."""
    n = (40, 16)[min(d, 1)]
    P = [_tyre(R, width, r, n)]
    k = r / .165
    prof = [(r + .004, face - .002), (r + .002, face), (r - .008, face - .003), (r - .014, face - .022), (.136 * k, face - .026), (.118 * k, face - dish + .004), (.090 * k, face - dish + .010), (.066 * k, face - dish - .004), (.040 * k, face - dish - .002), (0, face - dish - .002)]
    P.append(tint(lathe(prof, n, 'alloy', 30), *colour, mat='wheel_grey'))
    a = np.arange(holes) * 2 * np.pi / holes
    dome = pline([(x, y) for x, y in prof[::-1][:-2]])
    for t in a if d == 0 else ():
        c = np.array([0, np.cos(t), np.sin(t)]) * .122 * k
        P.append(lathe([(.0125 * k, .0015), (0, .0015)], 7, 'gap', 60).moved(c + (float(dome(.122 * k)), 0, 0)))
    for t in (np.arange(4) + .5) * np.pi / 2 if d == 0 else ():
        P.append(lathe([(.009, -.004), (.008, .008), (0, .008)], 6, 'steel', 40).moved((face - dish, np.cos(t) * .050 * k, np.sin(t) * .050 * k)))
    P.append(lathe([(.034 * k, face - dish - .004), (.032 * k, face - dish + .012), (.026 * k, face - dish + .015), (0, face - dish + .016)], (14, 8)[min(d, 1)], cap, 40))
    return P


def cover(R, width, r, face, d, count=12, slot=(.028, .0085), colour=None):
    """A plastic wheel cover with slots near its edge. slot: how long and half how wide they are."""
    n = (40, 16)[min(d, 1)]
    P = [_tyre(R, width, r, n)]
    k = r / .165
    prof = [(r + .004, face - .004), (r + .001, face), (r - .010, face - .002), (r - .018, face - .009), (.120 * k, face - .001), (.085 * k, face + .003), (.050 * k, face), (.046 * k, face - .003), (0, face - .001)]
    q = lathe(prof, n, 'alloy', 40)
    P.append(q if colour is None else tint(q, *colour, mat='wheel_grey'))
    dome = pline([(x, y) for x, y in prof[::-1]])
    for t in np.arange(count) * 2 * np.pi / count if d == 0 else ():
        c, s = np.array([0, np.cos(t), np.sin(t)]), np.array([0, -np.sin(t), np.cos(t)])
        r1, r0 = r - .020, r - .020 - slot[0]
        w = slot[1] * k
        V = [c * r0 - s * w * .7, c * r0 + s * w * .7, c * r1 + s * w, c * r1 - s * w]
        P.append(flat(np.array([[v[1], v[2]] for v in V]), lambda Q: np.stack([dome(np.hypot(Q[:, 0], Q[:, 1])) + .0012, Q[:, 0], Q[:, 1]], 1), 'gap', (1, 0, 0)))
    return P


def star(R, width, r, face, d, spokes=4):
    """An alloy: broad spokes over a dark hollow."""
    if d > 0:
        P = _squeezed(star_wheel(R * .19 / r, width, .19, face, 2, spokes), r / .19)
        P[0] = _tyre(R, width, r, 16)
        return P
    P = _squeezed(star_wheel(R * .19 / r, width, .19, face, 1, spokes), r / .19)
    P[0] = _tyre(R, width, r, 40)
    return P


def deep(R, width, r, face, d, holes=8, hub=.075, colour=(.70, .70, .68)):
    """A lorry's or van's wheel: set far in behind its rim, the hub coming out through the middle."""
    n = (36, 16)[min(d, 1)]
    P = [_tyre(R, width, r, n)]
    prof = [(r + .006, face - .004), (r + .002, face), (r - .010, face - .004), (r - .016, face - .050), (r * .80, face - .058), (r * .62, face - .044), (r * .46, face - .040), (0, face - .040)]
    P.append(tint(lathe(prof, n, 'alloy', 30), *colour, mat='wheel_grey'))
    for t in np.arange(holes) * 2 * np.pi / holes if d == 0 else ():
        P.append(lathe([(.018, .0015), (0, .0015)], 8, 'gap', 60).moved((face - .050, np.cos(t) * r * .715, np.sin(t) * r * .715)))
    for t in np.arange(5) * 2 * np.pi / 5 if d == 0 else ():
        P.append(lathe([(.012, -.004), (.011, .014), (0, .014)], 6, 'steel', 40).moved((face - .040, np.cos(t) * r * .52, np.sin(t) * r * .52)))
    P.append(lathe([(hub, face - .042), (hub * .95, face - .006), (hub * .7, face), (0, face + .002)], (14, 8)[min(d, 1)], 'under', 40))
    return P


def wheels_far(R, width, r, places, colour=(.62, .63, .64)):
    """All four as part of the body, for far away. places: [(x, z)] of the right-hand side."""
    P = []
    w = width / 2
    for x, z in places:
        t = [lathe([(0, -w), (R * .93, -w), (R, -w * .6), (R, w * .6), (R * .93, w * .98), (r, w * .9)], 10, 'tyre', 60), tint(lathe([(r, w * .9), (r * .55, w * .78), (0, w * .8)], 10, 'alloy', 60), *colour, mat='wheel_grey')]
        P += both([p.moved((x, R, z)) for p in t])
    return P


# ---------------------------------------------------------------- who drives
def driver(x, y, z, shirt=(.25, .30, .42), hair=(.13, .09, .06), wheel=None):
    """Someone behind the wheel, sitting on the cushion's rear edge at (x, y, z): head, shoulders, arms to the wheel."""
    c = np.array([x, y, z])
    head = c + (0, .72, -.02)
    def torso(P):
        q = P - c
        f = capsule(P, c + (0, .02, -.08), c + (0, .36, .02), .13)
        f = smin(f, capsule(P, c + (-.13, .46, .02), c + (.13, .46, .02), .075), .10)
        return smin(f, capsule(P, c + (0, .47, 0), c + (0, .53, 0), .060), .05)
    out = [tint(solid(torso, c - (.35, .2, .4), c + (.35, .8, .35), .07, 'cloth', .008, .05), *shirt, mat='cloth')]
    if wheel is not None:
        for sg in (-1, 1):
            a, b, h = c + (sg * .20, .44, -.02), c + (sg * .25, .20, -.20), np.array(wheel) + (sg * .15, .05, .02)
            arm = lambda P: smin(capsule(P, a, b, .048), capsule(P, b, h, .036), .03)
            out.append(tint(solid(arm, np.minimum(np.minimum(a, b), h) - .08, np.maximum(np.maximum(a, b), h) + .08, .05, 'cloth', .008, .04), *shirt, mat='cloth'))
    e = lambda P, m, r: (np.linalg.norm((P - m) / r, axis=1) - 1) * min(r)
    skull = lambda P: smin(e(P, head + (0, .012, .006), (.076, .100, .096)), e(P, head + (0, -.052, -.036), (.050, .062, .056)), .03)
    def features(P):
        Q = P * [1, 1, 1]; Q[:, 0] = head[0] + np.abs(P[:, 0] - head[0])
        f = smin(skull(P), capsule(P, head + (0, .008, -.090), head + (0, -.026, -.112), .010), .014)              # nose
        f = smax(f, -e(Q, head + (.031, .010, -.106), (.022, .013, .022)), .010)                                    # hollows of the eyes
        f = smin(f, e(Q, head + (.078, -.004, .012), (.010, .030, .018)), .006)                                     # ears
        return smin(f, capsule(P, c + (0, .54, .012), head + (0, -.05, .010), .050), .022)                          # neck
    face = solid(features, head - .24, head + .24, .035, 'cloth', .002, .010)
    out.append(tint(face, .74, .55, .44, mat='cloth'))
    cap = lambda P: smax(skull(P) - .012, -((P[:, 1] - head[1] - .030) * .8 + (P[:, 2] - head[2] + .045) * .6), .015)
    out.append(tint(solid(cap, head - .2, head + .2, .035, 'cloth', .004, .03), *hair, mat='cloth'))
    return out
