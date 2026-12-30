"""A freighter with a hundred and forty metres, its bridge aft and containers on deck, made at a twentieth of its size."""
from boats import *

LEVELS = (0, 1)
STACKS = ((.52, .21, .12), (.16, .30, .45), (.55, .50, .40), (.20, .36, .26), (.62, .60, .56), (.60, .36, .10))


def build(d):
    b = Boat(d)
    beam = spline([(-3.5, .03), (-3.1, .30), (-2.5, .48), (-1.8, .54), (2.4, .54), (3.1, .47), (3.5, .36)])
    sheer = lambda z: .44 + .16 * smooth(-2.55, -2.70, z) + .06 * smooth(-2.7, -3.5, z) + .12 * smooth(2.25, 2.35, z)
    b.hull(3.5, beam, sheer, -.12, .40, .50, .22, .07, .03, RED, (.30, .20, .16), wall=.012)
    white = (.88, .88, .84)
    # the bridge: storeys with rows of windows, wings out to the sides
    b.add(tint(box((0, .72, 2.72), (.86, .36, .62), 'white_plastic', .01 if d == 0 else 0), *white), tint(box((0, 1.03, 2.68), (.78, .28, .50), 'white_plastic', .01 if d == 0 else 0), *white))
    b.house(lambda P: rbox(P, (0, 1.25, 2.60), (.35, .085, .19), .015), (-.5, 1.1, 2.3), (.5, 1.4, 2.9), [(lambda P: np.abs(P[:, 1] - 1.262) - .028, FRONT), (lambda P: np.abs(P[:, 1] - 1.262) - .028, SIDE)], white, cell=.07)
    b.add(tint(box((0, 1.345, 2.60), (.80, .012, .46), 'white_plastic'), *white), tint(box((0, 1.180, 2.56), (1.12, .035, .16), 'white_plastic'), *white))
    if d == 0:
        for y in (.68, .80, .96, 1.08):
            for x in np.linspace(-.33, .33, 9):
                b.add(box((x, y, 2.408 if y < .9 else 2.429), (.030, .034, .004), 'gloss_black'))
            for z in np.linspace(2.50, 2.88, 6):
                b.add(both(box((.431 if y < .9 else .391, y, z), (.004, .034, .030), 'gloss_black')))
    b.solid(lambda P: np.maximum(np.hypot(np.abs(P[:, 0]) - .06, P[:, 2] - 3.08 - (P[:, 1] - 1.2) * .10) - .12, np.abs(P[:, 1] - 1.12) - .33), (-.3, .7, 2.8), (.3, 1.6, 3.4), 'paint', cell=.09)
    b.add(tint(box((0, 1.31, 3.095), (.375, .10, .260), 'white_plastic', .10 if d == 0 else 0), .80, .60, .15))
    b.pole((0, 1.34, 2.62), (0, 1.80, 2.62), .016, white, end=.6); b.add(box((0, 1.60, 2.60), (.24, .02, .03), 'white_plastic'))
    b.add(both(tint(box((.44, .74, 3.05), (.07, .09, .26), 'white_plastic', .02 if d == 0 else 0), .85, .35, .08)))       # lifeboats
    # hatches, containers, cranes, masts
    rng = np.random.default_rng(11)
    for i, z in enumerate(np.linspace(-2.28, 2.02, 9)):
        b.add(tint(box((0, .46, z), (.92, .09, .42), 'white_plastic'), .34, .24, .20))
        for j, x in enumerate(np.linspace(-.375, .375, 6)):
            for k in range(rng.integers(1, 5)):
                b.add(tint(box((x, .575 + k * .131, z), (.121, .126, .400), 'white_plastic'), *(np.array(STACKS[rng.integers(6)]) * rng.uniform(.8, 1.1))))
    for z in (-1.205, .945):
        b.pole((0, .45, z), (0, 1.55, z), .055, (.80, .62, .22), 8, .8)
        b.pole((0, 1.46, z), (0, 1.72, z - .98), .028, (.80, .62, .22), 4)
        b.wire((0, 1.55, z), (0, 1.72, z - .98), .005)
    b.pole((0, .62, -3.05), (0, 1.20, -3.05), .018, white, end=.6)
    b.add(tint(box((0, .66, -2.95), (.26, .07, .22), 'white_plastic'), .34, .24, .20))
    return b.done(20.0, 140.0)
