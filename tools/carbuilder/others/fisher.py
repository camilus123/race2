"""A small fishing boat with a high bow and its wheelhouse forward, twelve metres long, made at half its size."""
from boats import *

LEVELS = (0, 1)


def build(d):
    b = Boat(d)
    beam = spline([(-3.0, .03), (-2.65, .44), (-1.9, .86), (-.9, 1.04), (.6, 1.06), (2.0, .98), (3.0, .82)])
    sheer = spline([(-3.0, 1.28), (-2.0, 1.02), (-.8, .76), (.8, .62), (2.0, .62), (3.0, .70)])
    b.hull(3.0, beam, sheer, -.25, .32, .55, .12, .06, .22, RED, (.42, .46, .44), wall=.05)
    line = np.linspace(-2.9, 2.95, 14 if d == 0 else 7)           # a rubbing strake along the edge
    for sg in (-1, 1):
        b.add(tint(bar([(-.03, -.03), (.03, -.03), (.03, .03), (-.03, .03)], np.stack([sg * (beam(line) - .005), sheer(line) - .02, line], 1), 'white_plastic'), .90, .88, .80))
    def wheelhouse(P):
        x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
        f = smax(x - (.56 - .05 * (y - .6)), y - (1.84 - .05 * x * x), .05)
        return smax(smax(f, (-1.42 - (y - .7) * .12 + .15 * x * x - z), .06), z + .20, .05)
    b.house(wheelhouse, (-.75, .4, -1.75), (.75, 2.0, -.05), [(rounded([(-1.36, 1.36), (-1.40, 1.66), (-.98, 1.66), (-.98, 1.36)], .04), SIDE), (rounded([(-.88, 1.36), (-.88, 1.66), (-.42, 1.66), (-.42, 1.36)], .04), SIDE),
            (lambda P: np.maximum(np.abs(np.abs(np.abs(P[:, 0]) - .255) - 0) - .205, np.abs(P[:, 1] - 1.51) - .15), FRONT)])
    b.solid(lambda P: rbox(P, (0, 1.87, -.85), (.64, .035, .72), .03), (-.8, 1.7, -1.75), (.8, 2.0, .05), 'paint')
    # mast with its derrick, stays, lamps, dish
    b.pole((0, .5, .05), (0, 3.6, .10), .040, (.86, .80, .62), end=.6)
    b.pole((0, 1.15, .12), (.15, 2.7, 2.15), .028, (.86, .80, .62))
    b.wire((0, 3.4, .10), (.15, 2.7, 2.15)); b.wire((0, 3.5, .10), (0, 1.26, -2.95)); b.wire((0, 3.5, .10), (-.80, .70, 2.9)); b.wire((0, 3.5, .10), (.80, .70, 2.9)); b.wire((.15, 2.7, 2.15), (.15, 1.0, 2.2))
    b.pole((-.22, 2.75, .08), (.22, 2.75, .08), .012); b.add(box((0, 2.03, -.75), (.34, .06, .10), 'white_plastic'))
    # net drum, hatch, crates, buoys, tyres over the side
    b.add(tint(bar(ring(10 if d == 0 else 6, .24), [(-.55, .78, 2.30), (.55, .78, 2.30)], 'cloth', up=(0, 1, 0)), .16, .36, .30, mat='cloth'))
    for x in (-.60, .60):
        b.add(tint(bar(ring(12 if d == 0 else 6, .33), [(x - .02, .78, 2.30), (x + .02, .78, 2.30)], 'white_plastic', up=(0, 1, 0)), .55, .30, .12))
    b.add(tint(box((0, .52, .85), (.80, .16, .62), 'white_plastic', .03 if d == 0 else 0), *WOOD))
    for k, (x, z, c) in enumerate(((-.70, 1.35, (.10, .35, .60)), (-.70, 1.02, (.75, .40, .10)), (-.68, 1.36, (.75, .40, .10)), (.72, 1.45, (.10, .35, .60)))):
        b.add(tint(box((x, .50 + .16 * (k == 2), z), (.34, .14, .28), 'white_plastic'), *c))
    for z in (-.9, .1, 1.1, 2.0) if d == 0 else ():
        x = float(beam(np.array([z]))[0]) + .05
        b.add(both(lathe([(.17, -.05), (.17, .05), (.09, .05), (.09, -.05)], 10, 'rubber', 40, closed=True).moved((x, .30, z))))
    for z, c in ((-2.0, (.85, .35, .08)), (-1.75, (.85, .35, .08))):
        b.solid(lambda P: np.linalg.norm(P - np.array((.35, 1.00, z)), axis=1) - .12, (.1, .8, z - .2), (.6, 1.2, z + .2), 'white_plastic', c, .08)
    b.rail([(.12, 1.26, -2.85), (.58, 1.12, -2.35), (.88, .98, -1.75)], .20, .009)
    # someone on deck in oilskins
    b.solid(lambda P: smin(capsule(P, np.array((.30, .50, 1.65)), np.array((.30, 1.00, 1.62)), .11), capsule(P, np.array((.30, 1.18, 1.60)), np.array((.30, 1.21, 1.60)), .06), .05), (0, .3, 1.4), (.6, 1.4, 1.9), 'cloth', (.85, .62, .08), .07)
    return b.done(2.0, 12.0)
