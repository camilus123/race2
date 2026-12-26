"""A motor cruiser with a flying bridge, sixteen metres long, made at four tenths of its size."""
from boats import *

LEVELS = (0, 1)


def build(d):
    b = Boat(d)
    beam = spline([(-3.2, .02), (-2.8, .36), (-2.0, .74), (-1.0, .92), (.5, .95), (3.2, .88)])
    sheer = spline([(-3.2, 1.00), (-2.0, .90), (-.5, .76), (1.2, .66), (3.2, .62)])
    b.hull(3.2, beam, sheer, -.18, .42, .85, .05, .05, 0, NAVY)
    line = np.linspace(-3.1, 3.12, 16 if d == 0 else 8)          # a low rail along the edge
    for sg in (-1, 1):
        b.add(tint(bar([(-.022, -.03), (.022, -.03), (.022, .03), (-.022, .03)], np.stack([sg * (beam(line) - .025), sheer(line) + .015, line], 1), 'white_plastic'), .90, .90, .87))
    def saloon(P):
        x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
        f = smax(x - (.70 - .14 * smooth(-.4, -1.6, z) - .16 * (y - .7)), y - (1.36 - .06 * x * x), .06)
        return smax(smax(f, (-1.75 + (y - .7) * 1.35 + .25 * x * x - z) * .6, .08), z - 1.45, .05)
    band = [rounded([(-.98, 1.02), (-.72, 1.26), (1.28, 1.26), (1.28, 1.02)], .05)]
    b.house(saloon, (-.9, .5, -2.0), (.9, 1.5, 1.65), [(band[0], SIDE), (rounded([(-.48, 1.00), (.48, 1.00), (.44, 1.26), (-.44, 1.26)], .05), FRONT)])
    def low(P):                                                # the raised deck over the cabins
        x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
        f = smax(x - (.58 - .40 * smooth(-1.3, -2.7, z)), y - (1.06 - .10 * x * x - .06 * smooth(-1.4, -2.6, z)), .07)
        return smax(smax(f, -2.65 - z, .10), z + 1.0, .02)
    b.house(low, (-.8, .7, -2.9), (.8, 1.2, -.8), [(rounded([(-2.0, .925), (-1.45, .925), (-1.45, .985), (-2.0, .975)], .02), SIDE)])
    # flying bridge with its screen, seats and arch
    b.solid(lambda P: np.maximum(rbox(P, (0, 1.46, .50), (.66, .16, 1.05), .10), -rbox(P, (0, 1.62, .55), (.58, .22, .96), .06)), (-.8, 1.2, -.7), (.8, 1.8, 1.7), colour=(.90, .90, .87))
    b.solid(lambda P: rbox(P, (0, 1.70, -.42), (.54, .09, .03), .03), (-.7, 1.5, -.6), (.7, 1.9, -.2), 'gloss_black', cell=.06)
    b.solid(lambda P: rbox(P, (-.2, 1.55, .15), (.28, .12, .14), .05), (-.6, 1.3, -.1), (.2, 1.8, .4), 'cloth_light')
    b.solid(lambda P: rbox(P, (0, 1.52, 1.15), (.52, .09, .16), .05), (-.7, 1.3, .9), (.7, 1.7, 1.45), 'cloth_light')
    n = 7 if d == 0 else 5
    a = np.linspace(0, np.pi, n)
    path = np.stack([-.70 * np.cos(a), 1.30 + .78 * np.sin(a) ** .7, 1.10 + .25 * np.sin(a)], 1)
    b.add(tint(bar([(-.08, -.02), (.08, -.02), (.08, .02), (-.08, .02)], path, 'white_plastic', up=(0, 0, 1)), .90, .90, .87))
    b.add(tint(box((0, 2.12, 1.33), (.30, .07, .30), 'white_plastic', .03 if d == 0 else 0), .85, .85, .83))
    b.pole((.35, 2.02, 1.32), (.50, 3.1, 1.60), .010); b.pole((-.35, 2.02, 1.32), (-.50, 3.1, 1.60), .010)
    # aft deck: posts, step, ladder; rail round the bow; a stripe and the name's place left plain
    for sg in (-1, 1):
        b.pole((sg * .70, .60, 2.35), (sg * .66, 1.36, 2.30), .020)
    b.add(tint(box((0, 1.37, 1.95), (1.44, .05, 1.10), 'white_plastic', .02 if d == 0 else 0), .90, .90, .87), tint(box((0, .16, 3.38), (1.40, .06, .36), 'white_plastic'), *WOOD))
    b.rail([(.10, 1.00, -3.12), (.46, .95, -2.65), (.76, .88, -1.9), (.88, .80, -.9), (.90, .72, .2)], .24)
    for z in (-.4, .6, 1.6) if d == 0 else ():
        b.add(both(tint(bar(ring(7, .055), [(1.00, .30, z), (1.00, .58, z)], 'white_plastic', up=(0, 0, 1)), .15, .20, .35)))
    return b.done(2.5, 16.0)
