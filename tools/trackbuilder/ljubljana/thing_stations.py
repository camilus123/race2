"""What stands at petrol stations and beside the shop at Zaloška 8,460 m: price signs, billboards, a tall sign tower, a parcel box, freight
containers. All drawn here from plain shapes and letters: the marks are our own simple drawings of them. The prices are made up.
things.json, "beside_shops", says where each of them stands. See thing_shops.py."""
import numpy as np
from thing_models import Model, PAINT, STEEL, GRIP, WOOD, CONCRETE, LIT_FACE, FACE, DARK, WHITE, ZINC
from thing_faces import S, WHITE as W, BLACK as K, ground, oval, poly, rounded, text

RED, NIGHT = (214, 26, 44), (24, 26, 30)


# ---------------------------------------------------------------- pictures
def prices_petrol():
    im, d = ground(150, 420, RED)
    text(d, (16, 22, 134, 50), "PETROL", W)
    d.rectangle([v * S for v in (0, 58, 150, 64)], fill=(30, 50, 120))
    d.rectangle([v * S for v in (12, 78, 138, 252)], fill=NIGHT)
    for i, (n, p) in enumerate((("95", "1,46"), ("D", "1,49"), ("100", "1,75"))):
        y = 90 + i * 54
        text(d, (18, y + 12, 46, y + 30), n, (190, 190, 190))
        text(d, (54, y + 4, 132, y + 38), p, (255, 244, 220))
    d.rectangle([v * S for v in (12, 262, 138, 312)], fill=(70, 160, 70))
    text(d, (22, 276, 128, 298), "TRGOVINA", W)
    d.rectangle([v * S for v in (12, 322, 138, 366)], fill=NIGHT)
    text(d, (24, 334, 126, 356), "0-24", W)
    return im


def prices_mol():
    im, d = ground(150, 420, (238, 238, 236))
    d.rectangle([v * S for v in (0, 0, 150, 96)], fill=(200, 30, 40))
    text(d, (24, 28, 126, 68), "MOL", W)
    d.rectangle([v * S for v in (0, 96, 150, 110)], fill=(30, 130, 70))
    for i, (n, p) in enumerate((("95", "1,46"), ("DIESEL", "1,50"), ("100", "1,71"), ("LPG", "0,97"))):
        y = 124 + i * 70
        d.rectangle([v * S for v in (8, y, 142, y + 60)], fill=(30, 34, 38))
        text(d, (14, y + 22, 58, y + 40), n, W)
        text(d, (66, y + 12, 138, y + 48), p, (255, 240, 210))
    return im


def tower_lidl():
    """A round yellow mark on blue, a line of words, two dark fields."""
    im, d = ground(180, 600, (92, 98, 104))
    d.rectangle([v * S for v in (8, 8, 172, 206)], fill=(0, 78, 166))
    oval(d, 90, 107, 76, RED)
    oval(d, 90, 107, 68, (255, 238, 0))
    for x0, x1, w in ((28, 48, "L"), (86, 114, "D"), (124, 146, "L")):
        text(d, (x0, 86, x1, 128), w, (0, 60, 150))
    poly(d, [(67, 88), (78, 103), (67, 126), (56, 103)], RED)
    oval(d, 67, 80, 6, RED)
    text(d, (14, 226, 166, 244), "Preprosto več za vas", W)
    for y0, y1 in ((262, 400), (412, 540)):
        d.rectangle([v * S for v in (8, y0, 172, y1)], fill=(58, 66, 70))
    oval(d, 90, 331, 56, (226, 230, 228))
    text(d, (50, 304, 130, 338), "LIDL", (58, 66, 70))
    text(d, (62, 346, 118, 364), "TO GO", (58, 66, 70))
    text(d, (44, 436, 136, 456), "PON-SOB", W)
    text(d, (38, 470, 142, 514), "8-21", W)
    return im


def ad_wide(k):
    """Five more wide ones."""
    back, ink, big, small = (((34, 92, 58), (250, 246, 226), "POLETJE V GORAH", "koče so odprte"), ((206, 74, 40), (255, 250, 240), "KONCERT NA TRGU", "sobota ob 20h"),
                             ((244, 240, 226), (40, 52, 90), "KNJIGA ZA ZIMO", "nove zgodbe"), ((96, 170, 196), (255, 255, 255), "S KOLESOM V SLUŽBO", "vsak dan malo"), ((62, 40, 34), (246, 206, 110), "MED IZ GOZDA", "naravnost od čebel"))[k]
    im, d = ground(504, 238, back)
    if k == 0:
        for x, h, c in ((250, 96, (74, 132, 96)), (330, 130, (120, 160, 132)), (420, 104, (90, 146, 112))):
            poly(d, [(x - 110, 238), (x, 238 - h), (x + 110, 238)], c)
            poly(d, [(x - 24, 238 - h * .78), (x, 238 - h), (x + 24, 238 - h * .78)], (240, 244, 244))
    elif k == 1:
        for i in range(9):
            h = (40, 74, 58, 96, 66, 104, 52, 82, 36)[i]
            d.rectangle([v * S for v in (268 + i * 24, 214 - h, 284 + i * 24, 214)], fill=(255, 214 - i * 8, 120))
    elif k == 2:
        for i, c in enumerate(((180, 50, 46), (46, 110, 140), (226, 170, 50), (70, 120, 70), (120, 70, 120))):
            d.rectangle([v * S for v in (300 + i * 34, 96 + (i % 3) * 10, 330 + i * 34, 210)], fill=c)
    elif k == 3:
        for x in (320, 430):
            oval(d, x, 176, 40, (30, 50, 70))
            oval(d, x, 176, 33, back)
        for p, q in (((320, 176), (352, 122)), ((352, 122), (412, 122)), ((412, 122), (374, 176)), ((374, 176), (320, 176)), ((374, 176), (346, 112)), ((430, 176), (406, 106))):
            d.line([v * S for v in (*p, *q)], fill=(200, 40, 40), width=5 * S)
    else:
        for i in range(8):
            oval(d, 330 + (i % 4) * 44 + (i // 4) * 22, 136 + (i // 4) * 42, 23, (226, 150 + i * 6, 40))
    text(d, (24, 26, 440, 70), big, ink)
    text(d, (24, 90, 250, 114), small, ink)
    return im


def ad(k):
    """Advertisements in our own words. 0 to 2 and 5 to 9: wide ones for the billboards; 3 and 4: tall ones."""
    if k > 4:
        return ad_wide(k - 5)
    if k < 3:
        back, ink, big, small = (((236, 236, 230), (190, 30, 40), "NOVA KUHINJA", "salon v centru mesta"), ((24, 60, 120), (250, 250, 250), "MORJE JE BLIZU", "vlak vsako uro"),
                                 ((250, 196, 30), (40, 40, 44), "SVEŽ KRUH", "vsak dan od 5h"))[k]
        im, d = ground(504, 238, back)
        if k == 0:
            for i in range(4):
                d.rectangle([v * S for v in (300 + i * 48, 90, 342 + i * 48, 200)], fill=(150 - i * 14, 110 - i * 10, 80 - i * 6))
        elif k == 1:
            for i in range(5):
                poly(d, [(0, 170 + i * 14), (504, 150 + i * 18), (504, 238), (0, 238)], (30 + i * 14, 110 + i * 14, 170 + i * 8))
        else:
            for i in range(3):
                oval(d, 350 + i * 50, 170, 34, (170, 100, 40))
                oval(d, 350 + i * 50, 164, 28, (206, 140, 66))
        text(d, (24, 26, 420, 74), big, ink)
        text(d, (24, 92, 270, 116), small, ink)
        return im
    im, d = ground(120, 184, ((20, 88, 176), (0, 96, 190))[k - 3])
    if k == 3:
        for i, w in enumerate(("Toplotne", "črpalke", "za dom")):
            text(d, (12, 14 + i * 24, 12 + 12 * len(w), 32 + i * 24), w, W)
        d.rectangle([v * S for v in (12, 96, 108, 160)], fill=(230, 234, 238))
        oval(d, 60, 128, 24, (60, 66, 72))
        oval(d, 60, 128, 8, (200, 204, 206))
    else:
        oval(d, 44, 30, 9, (255, 226, 0))
        text(d, (58, 22, 106, 38), "PAKET", W)
        poly(d, [(16, 92), (60, 150), (104, 70), (104, 104), (60, 172), (16, 124)], (255, 226, 0))
        rounded(d, (26, 60, 94, 108), 6, (240, 244, 248))
        text(d, (34, 74, 86, 92), "24/7", (0, 78, 166))
    return im


def no_stopping():
    im, d = ground(128, 128, (30, 70, 160))
    oval(d, 64, 64, 62, RED)
    oval(d, 64, 64, 50, (30, 70, 160))
    for s in (1, -1):
        poly(d, [(64 - 40, 64 - 32 * s), (64 - 32, 64 - 40 * s), (64 + 40, 64 + 32 * s), (64 + 32, 64 + 40 * s)], RED)
    return im


def one_way():
    im, d = ground(128, 128, (24, 80, 170))
    d.rectangle([v * S for v in (5, 5, 123, 123)], outline=W, width=3 * S)
    poly(d, [(64, 20), (94, 56), (74, 56), (74, 108), (54, 108), (54, 56), (34, 56)], W)
    return im


def to_the_left(word):
    """A blue board with an arrow to the left."""
    im, d = ground(276, 65, (24, 80, 170))
    d.rectangle([v * S for v in (3, 3, 273, 62)], outline=W, width=2 * S)
    text(d, (88, 18, 250, 47), word, W)
    poly(d, [(16, 32), (40, 14), (40, 26), (70, 26), (70, 39), (40, 39), (40, 51)], W)
    return im


FACES = {"petrol": prices_petrol, "mol": prices_mol, "lidl": tower_lidl, "no stopping": no_stopping, "one way": one_way, "to Policija": lambda: to_the_left("Policija"), "to LIDL": lambda: to_the_left("LIDL"), **{f"ad {k}": (lambda k=k: ad(k)) for k in range(10)}}
def flag_narrow():
    im, d = ground(70, 185, (150, 30, 70))
    oval(d, 35, 40, 18, (240, 200, 90))
    for i, w in enumerate(("OKUSI", "SVETA")):
        text(d, (8, 80 + i * 26, 62, 94 + i * 26), w, W)
    return im


def script(word, back):
    im, d = ground(260, 123, back)
    text(d, (24, 34, 236, 92), word, W)
    return im


FACES.update({"flag narrow": flag_narrow, "COCKTA": lambda: script("Cockta", (150, 24, 30)), "KOLINSKA": lambda: script("Kolinska", (20, 120, 130)), "PLAKAT": lambda: script("KONCERTI", (30, 30, 34))})
FLAGS = {"PETROL": (RED, (250, 250, 250))}


# ---------------------------------------------------------------- shapes
def two_faces(m, w, y0, y1, t, what=LIT_FACE):
    for s in (1, -1):
        q = [(-w, y0, s * t), (w, y0, s * t), (w, y1, s * t), (-w, y1, s * t)]
        m.quad(*(q if s > 0 else (q[1], q[0], q[3], q[2])), WHITE, what)


def prices_red():
    """A tall board of prices between two white posts."""
    m = Model()
    w, lo, h, t = .74, 1.05, 5.2, .11
    for x in (-w + .05, w - .05):
        m.tube((x, -.4, 0), (x, lo + .1, 0), .05, .05, (.86, .86, .86), PAINT, 8)
    m.box(-w, w, lo, h, -t, t, (.72, .07, .12))
    two_faces(m, w - .02, lo + .02, h - .02, t + .006)
    return m.stop(-w, w, -.3, 4, -.1, .1)


def tower_grey():
    """A grey tower of 7.8 m, as broad at the foot as at the top."""
    m = Model()
    w, h, t = 1.22, 7.8, .28
    m.box(-w, w, -.3, h, -t, t, (.42, .45, .47), skip="u")
    m.box(-w - .07, -w, -.3, h + .05, -t - .04, t + .04, (.62, .64, .66), skip="u")
    m.box(w, w + .07, -.3, h + .05, -t - .04, t + .04, (.62, .64, .66), skip="u")
    two_faces(m, w - .03, .10, h - .04, t + .006)
    return m.stop(-w - .07, w + .07, -.3, 4, -t, t)


def billboard():
    """A picture of 5 by 2.4 m on two posts, one on either side; too low for a car to pass below it."""
    m = Model()
    w, lo, h, t = 2.62, .70, 3.30, .10
    for x in (-1.7, 1.7):
        m.box(x - .08, x + .08, -.4, h - .1, -.07, .07, (.40, .42, .43), skip="u")
        m.stop(x - .1, x + .1, -.3, 4, -.1, .1)
    m.box(-w, w, lo, h, -t, t, (.78, .79, .80))
    two_faces(m, w - .10, lo + .10, h - .10, t + .006, FACE)
    m.stop(-w, w, lo, h, -t, t)
    return m


def tall_box():
    """A blue box with a picture on both sides, a shelf of doors at its back."""
    m = Model()
    m.box(-.68, .68, -.1, .12, -.30, .30, (.55, .55, .53), CONCRETE)
    m.box(-.68, .68, .12, 2.30, -.26, .26, (.02, .30, .62))
    two_faces(m, .62, .22, 2.22, .266, FACE)
    return m.stop(-.68, .68, -.1, 2.3, -.26, .26)


def pole_plain():
    """A wooden post with the one wire held at its top."""
    m = Model()
    m.tube((0, -.8, 0), (0, 8.2, 0), .13, .09, (.46, .40, .33), WOOD, 8, cap=True)
    m.box(-.05, .05, 7.85, 7.98, -.16, .16, (.45, .47, .47))
    return m.stop(-.13, .13, -.5, 3, -.13, .13)


POLE_TOP = 7.95


def fence_board():
    """One of a row of posters along a pavement: a dark red frame between two concrete posts, 3 m high."""
    m = Model()
    w, lo, h, t = 2.47, .45, 2.95, .05
    for x in (-w, w):
        m.box(x - .07, x + .07, -.4, h + .05, -.07, .07, (.62, .61, .58), CONCRETE)
    m.box(-w + .07, w - .07, lo, h, -t, t, (.36, .07, .08))
    m.quad((-w + .17, lo + .10, t + .006), (w - .17, lo + .10, t + .006), (w - .17, h - .10, t + .006), (-w + .17, h - .10, t + .006), WHITE, FACE)
    return m.stop(-w, w, -.3, h, -.07, .07)


def wall_poster():
    """A poster on a fence, 2.6 by 1.23 m: the fence itself carries it."""
    m = Model()
    m.box(-1.33, 1.33, .72, 2.01, -.03, .0, (.20, .20, .21), skip="b")
    m.quad((-1.30, .75, .006), (1.30, .75, .006), (1.30, 1.98, .006), (-1.30, 1.98, .006), WHITE, FACE)
    return m


def board_post():
    """A lit board of 4 by 1.9 m on one post, its lower edge 2.6 m up."""
    m = Model()
    w, lo, h, t = 2.05, 2.6, 4.6, .13
    m.box(-.13, .13, -.4, lo, -.10, .10, (.36, .38, .39), skip="u")
    m.box(-w, w, lo, h, -t, t, (.30, .32, .33))
    two_faces(m, w - .07, lo + .06, h - .06, t + .006)
    return m.stop(-.13, .13, -.3, 3, -.1, .1)


def lamp_flags():
    """Two narrow flags on a lamp in the middle of the street, one to each side."""
    m = Model()
    for s in (-1, 1):
        for y in (4.4, 6.35):
            m.tube((s * .06, y, 0), (s * .86, y, 0), .015, .015, (.5, .5, .5), STEEL, 5)
        for z in (1, -1):
            q = [(s * .14, 4.45, z * .008), (s * .84, 4.45, z * .008), (s * .84, 6.3, z * .008), (s * .14, 6.3, z * .008)]
            u = ((0, 1), (1, 1), (1, 0), (0, 0))
            turn = (s > 0) != (z > 0)
            m.quad(*((q[1], q[0], q[3], q[2]) if turn else q), WHITE, FACE)
    return m


def bollard_steel():
    m = Model()
    m.tube((0, -.2, 0), (0, 1.0, 0), .045, .045, (.72, .73, .74), STEEL, 8, cap=True)
    return m


def container():
    """A freight container of 6 m: ribbed sides, two bars at its doors."""
    m = Model()
    w, h, d = 3.03, 2.59, 1.22
    m.box(-w, w, .02, h, -d, d, WHITE, GRIP)
    for x in np.arange(-w + .2, w - .1, .30):
        for s in (-1, 1):
            m.box(x, x + .14, .16, h - .14, *sorted((s * d, s * (d + .035))), (.86, .86, .86), GRIP, skip="u")
    for z in (-.7, -.25, .25, .7):
        m.tube((w + .03, .1, z), (w + .03, h - .1, z), .025, .025, ZINC, STEEL, 5)
    return m.stop(-w, w, 0, h, -d, d)


def kinds():
    return {"prices_red": (prices_red(), "stop", 900), "tower_grey": (tower_grey(), "stop", 1100), "billboard": (billboard(), "stop", 700),
            "tall_box": (tall_box(), "stop", 420), "pole_plain": (pole_plain(), "stop", 700), "container": (container(), "stop", 900),
            "fence_board": (fence_board(), "stop", 600), "wall_poster": (wall_poster(), "", 400), "board_post": (board_post(), "stop", 700),
            "lamp_flags": (lamp_flags(), "", 420), "bollard_steel": (bollard_steel(), "knock", 260)}
