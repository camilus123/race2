"""Shapes and pictures of what stands beside the shops and stops of the city: bus shelters with their name and lines, the
city's share bikes, sign towers, banners, the canopy, huts and posts of a car park. All drawn here from plain shapes and
letters: the marks of the shops are our own simple drawings of them. See thing_models.py and thing_faces.py."""
import math
import numpy as np
from PIL import ImageFont
from thing_models import Model, bike, PAINT, STEEL, RUBBER, FACE, LAMP, WOOD, CONCRETE, LIT_FACE, GRIP, GLASS, FROSTED, DARK, GREY, WHITE, ZINC
from thing_faces import S, FONT, WHITE as W, BLACK as K, ground, line, oval, poly, poster, rounded, text

COAL = (46, 47, 50)                  # of the shelters
ANTHRACITE = tuple(v / 255 for v in COAL)

# ---------------------------------------------------------------- a bus shelter
# One picture for each stop, 400 x 200: the band along the roof, a poster, a timetable, the line of light, and the printed glass.
STOP = (400, 200)
BAND, POSTER, TABLE, LED, SHEET = (0, 0, 400, 26), (2, 32, 126, 198), (132, 32, 188, 198), (196, 32, 398, 58), (196, 64, 398, 198)


def part(box, of=STOP):
    """The corners of a part of the picture, for Model.quad()."""
    x0, y0, x1, y1 = box[0] / of[0], box[1] / of[1], box[2] / of[0], box[3] / of[1]
    return ((x0, y1), (x1, y1), (x1, y0), (x0, y0))


def stop_face(name, lines, k):
    im, d = ground(*STOP, COAL)
    paint = lambda box, c: d.rectangle([v * S for v in box], fill=c)
    if name:
        f = ImageFont.truetype(FONT, 15 * S)
        most = 200 * S
        size = 15 * S
        while f.getlength(name) > most:
            size -= S
            f = ImageFont.truetype(FONT, size)
        d.text((200 * S, 13 * S), name, font=f, fill=W, anchor="mm")
    short = lines if len(lines) <= 4 else None
    for x, some in ((8, short or lines[:(len(lines) + 1) // 2]), (None, short or lines[(len(lines) + 1) // 2:])):
        step = min(20, 88 / max(len(some), 1))
        x = 392 - step * len(some) if x is None else x
        for i, l in enumerate(some):
            oval(d, x + step * (i + .5), 13, step * .46, (236, 236, 232))
            text(d, (x + step * i + 3, 8.5, x + step * (i + 1) - 3, 17.5), l, COAL)
    im.paste(poster(k, 0).resize(((POSTER[2] - POSTER[0]) * S, (POSTER[3] - POSTER[1]) * S)), (POSTER[0] * S, POSTER[1] * S))
    paint(TABLE, (232, 232, 226))                                      # the times
    text(d, (138, 37, 182, 47), "LPP", (18, 120, 66))
    for i, l in enumerate(lines[:6]):
        y = 54 + i * 23
        text(d, (135, y, 147, y + 9), l, K)
        for r in range(4):
            d.rectangle([v * S for v in (150, y + r * 5, 184 - (i * 7 + r * 5) % 13, y + r * 5 + 2)], fill=(120, 122, 124))
    paint(LED, (12, 10, 9))
    row = "  ".join("%s %d min" % (l, 2 + (i * 5 + len(name)) % 13) for i, l in enumerate(lines[:3])) or "LPP"
    text(d, (201, 38, 393, 52), row, (255, 96, 22))
    paint(SHEET, (226, 228, 226))                                      # what is printed on the glass: rows of small letters
    for i in range(22):
        d.rectangle([v * S for v in (206, 72 + i * 5.6, 388 - (i * 37) % 60, 73.6 + i * 5.6)], fill=(150, 152, 154))
    return im


def shelter():
    """Dark posts under a thick flat roof, whose band has the name of the stop and the lines; a pillar with the timetable at
    one end, a lit poster at the other, printed glass behind the bench. As wide as the shelter of thing_models.py."""
    m = Model()
    c = ANTHRACITE
    a, d, h, top = 2.1, .75, 2.32, 2.62
    front = .55
    for x in (-a + .75, 0.0, a):
        m.box(x - .045, x + .045, -.1, h, -d - .04, -d + .04, c, skip="ut")
    for x in (.02, a):
        m.box(x - .045, x + .045, -.1, h, front - .10, front - .02, c, skip="ut")
    m.box(-a - .15, a + .15, h, top, -d - .15, front + .12, c)
    z = front + .123
    m.quad((-a - .15, h + .01, z), (a + .15, h + .01, z), (a + .15, top - .01, z), (-a - .15, top - .01, z), WHITE, LIT_FACE, part(BAND))
    z = -d - .153
    m.quad((a + .15, h + .01, z), (-a - .15, h + .01, z), (-a - .15, top - .01, z), (a + .15, top - .01, z), WHITE, FACE, part(BAND))
    m.box(-a + .9, a - .3, h - .02, h, -.10, .02, (.9, .9, .88), LAMP)
    x0, x1 = -a - .02, -a + .50                                         # the pillar
    m.box(x0, x1, -.1, h, front - .24, front - .02, c, skip="ut")
    m.quad((x0 + .09, .85, front - .017), (x1 - .09, .85, front - .017), (x1 - .09, 1.85, front - .017), (x0 + .09, 1.85, front - .017), WHITE, LIT_FACE, part(TABLE))
    for x0, x1 in ((-a + .82, -.07), (.07, a - .07)):                   # glass and print behind
        m.quad((x0, .30, -d), (x1, .30, -d), (x1, h - .06, -d), (x0, h - .06, -d), WHITE, GLASS, clear=True)
    x0, x1 = -a + .95, -.15
    for s, zz in ((1, -d + .012), (-1, -d - .012)):
        q = [(x0, .55, zz), (x1, .55, zz), (x1, h - .25, zz), (x0, h - .25, zz)]
        m.quad(*(q if s > 0 else (q[1], q[0], q[3], q[2])), WHITE, FACE, part(SHEET))
    m.box(.12, a - .15, h - .23, h - .03, .02, .10, (.05, .05, .05), skip="f")
    m.quad((.12, h - .23, .101), (a - .15, h - .23, .101), (a - .15, h - .03, .101), (.12, h - .03, .101), WHITE, LIT_FACE, part(LED))
    m.box(-a + .95, a - .55, .44, .49, -d + .10, -d + .42, (.30, .31, .32), PAINT)
    for x in (-a + 1.15, .1, a - .75):
        m.box(x - .02, x + .02, -.05, .44, -d + .12, -d + .38, c, skip="ut")
    m.box(a - .07, a + .07, .22, h - .1, -d + .05, front - .12, c)      # the poster
    for s in (-1, 1):
        z0, z1 = (-d + .12, front - .19)[::-s]
        m.quad((a + s * .075, .34, z0), (a + s * .075, .34, z1), (a + s * .075, h - .2, z1), (a + s * .075, h - .2, z0), WHITE, LIT_FACE, part(POSTER))
    m.stop(-a + .7, a, -.1, h, -d - .05, -d + .05).stop(a - .08, a + .08, -.1, h, -d, front)
    return m.stop(-a - .04, -a + .52, -.1, h, front - .26, front)


# ---------------------------------------------------------------- the city's share bikes
def city_bike():
    """Light grey, with a green guard over the rear wheel and a basket."""
    m = Model()
    grey, green = (.70, .72, .72), (.10, .42, .24)
    for clear, rows in bike().parts.items():
        for v, n, c, uv, what in rows:
            own = what == GRIP
            m.parts[clear].append((v, n, np.where(own[:, None], np.array(grey), c), uv, np.where(own, float(PAINT), what)))
    for x in (-.035, .035):
        t = np.linspace(-.5, np.pi * .92, 8)
        mid = np.array([x, .33, -.52])
        rim = [mid + (0, .30 * np.sin(q), .30 * np.cos(q)) for q in t]
        for p, q in zip(rim[:-1], rim[1:]):
            v = np.array([mid, p, q] if x < 0 else [mid, q, p])
            m.tri(v, (np.sign(x), 0, 0), green, 0, PAINT)
            m.tri(v[::-1], (-np.sign(x), 0, 0), green, 0, PAINT)
    t = np.linspace(.1, np.pi * .9, 7)
    for p, q in zip(t[:-1], t[1:]):
        a, b = [(.33 + .355 * np.sin(u), -.52 + .355 * np.cos(u)) for u in (p, q)]
        m.quad((-.05, a[0], a[1]), (.05, a[0], a[1]), (.05, b[0], b[1]), (-.05, b[0], b[1]), green)
    m.box(-.15, .15, .80, 1.0, .42, .66, (.22, .23, .24), RUBBER, skip="t")
    return m


def city_dock():
    """A low grey post with a round top."""
    m = Model()
    c = (.62, .64, .64)
    m.box(-.075, .075, -.2, .62, -.10, .10, c, STEEL, skip="ut")
    t = np.linspace(0, np.pi, 7)
    for p, q in zip(t[:-1], t[1:]):
        a, b = [(.62 + .075 * np.sin(u), .075 * np.cos(u)) for u in (p, q)]
        m.quad((a[1], a[0], .10), (a[1], a[0], -.10), (b[1], b[0], -.10), (b[1], b[0], .10), c, STEEL)
        for z in (-.10, .10):
            v = np.array([(0, .62, z), (a[1], a[0], z), (b[1], b[0], z)])
            m.tri(v if z > 0 else v[::-1], (0, 0, np.sign(z)), c, 0, STEEL)
    m.box(-.045, .045, .42, .56, .10, .108, (.10, .42, .24))
    return m


# ---------------------------------------------------------------- sign towers
def hofer(d, x, y, w, h):
    """Blue in a red and orange frame, slanted bars over the name."""
    b = lambda m, c: rounded(d, (x + m, y + m, x + w - m, y + h - m), max(w * .06 - m * .5, 1), c)
    b(0, (240, 130, 30)); b(w * .025, (214, 32, 40)); b(w * .05, (250, 250, 250)); b(w * .065, (0, 32, 112))
    for i in range(4):
        u = x + w * (.20 + .13 * i)
        poly(d, [(u, y + h * .56), (u + w * .09, y + h * .56), (u + w * (.17 + .012 * i), y + h * (.17 + .05 * i)), (u + w * (.10 + .012 * i), y + h * (.17 + .05 * i))], (120, 190, 236) if i % 2 else (250, 250, 250))
    text(d, (x + w * .14, y + h * .66, x + w * .86, y + h * .84), "HOFER", W)


def dm(d, x, y, w, h):
    d.rectangle([v * S for v in (x, y, x + w, y + h)], fill=(250, 250, 250))
    f = ImageFont.truetype(FONT, int(h * .44 * S))
    d.text(((x + w * .52) * S, (y + h * .64) * S), "dm", font=f, fill=(24, 40, 130), anchor="ms")
    n = 24
    wave = lambda u, o: (x + w * (.16 + .68 * u), y + h * (.76 + o + .045 * math.sin(u * 2 * math.pi)))
    for lo, hi, c in ((0, .045, (240, 170, 40)), (.05, .11, (214, 32, 44))):
        poly(d, [wave(i / n, lo) for i in range(n + 1)] + [wave(i / n, hi) for i in range(n, -1, -1)], c)


TOWER, PRICES = (150, 620), (150, 420)


def tower_face():
    im, d = ground(*TOWER, (86, 92, 96))
    hofer(d, 12, 10, 126, 156)
    rounded(d, (40, 186, 110, 216), 4, (240, 200, 40))
    text(d, (46, 193, 104, 209), "CENEJE", K)
    dm(d, 10, 236, 130, 150)
    d.rectangle([v * S for v in (10, 402, 140, 466)], fill=(62, 68, 72))
    for y, a, b in ((412, "PON-SOB", "8.00-21.00"), (440, "NED", "ZAPRTO")):
        text(d, (15, y, 68, y + 14), a, W)
        text(d, (74, y, 136, y + 14), b, W)
    for y in (482, 550):
        d.rectangle([v * S for v in (10, y, 140, y + 58)], outline=(112, 118, 122), width=2 * S)
    return im


def tower():
    """Two slabs of shops by a car park, 8.6 m high, to be read from both ways."""
    m = Model()
    w, h, t = 1.05, 8.6, .17
    m.box(-w, w, -.3, h, -t, t, (.33, .36, .37), skip="u")
    m.box(-w - .16, -w - .02, -.3, h + .12, -t - .05, t + .05, (.12, .46, .66), skip="u")
    for s in (1, -1):
        q = [(-w + .02, .15, s * (t + .006)), (w - .02, .15, s * (t + .006)), (w - .02, h - .05, s * (t + .006)), (-w + .02, h - .05, s * (t + .006))]
        m.quad(*(q if s > 0 else (q[1], q[0], q[3], q[2])), WHITE, LIT_FACE)
    return m.stop(-w - .16, w, -.3, 4, -t, t)


def prices_face():
    """The petrol station's prices."""
    im, d = ground(*PRICES, (70, 76, 82))
    d.rectangle([v * S for v in (6, 6, 144, 108)], fill=(0, 84, 168))
    text(d, (22, 22, 128, 62), "INA", W)
    text(d, (22, 76, 128, 96), "PAY & GO", W)
    for i, (n, p) in enumerate((("95", "1,46"), ("DIESEL", "1,51"), ("100", "1,68"), ("LPG", "0,98"))):
        y = 124 + i * 62
        d.rectangle([v * S for v in (8, y, 142, y + 54)], fill=(28, 34, 48))
        text(d, (14, y + 18, 60, y + 36), n, W)
        text(d, (66, y + 10, 138, y + 44), p, (255, 250, 235))
    return im


def prices():
    m = Model()
    w, lo, h, t = .95, 1.3, 6.6, .14
    for x in (-w, w):
        m.box(x - .07, x + .07, -.3, h, -.08, .08, (.24, .26, .28), skip="u")
    m.box(-w + .07, w - .07, lo, h - .05, -t, t, (.27, .30, .32))
    for s in (1, -1):
        q = [(-w + .09, lo + .03, s * (t + .006)), (w - .09, lo + .03, s * (t + .006)), (w - .09, h - .09, s * (t + .006)), (-w + .09, h - .09, s * (t + .006))]
        m.quad(*(q if s > 0 else (q[1], q[0], q[3], q[2])), WHITE, LIT_FACE)
    return m.stop(-w - .07, w + .07, -.3, 4, -.1, .1)


def banner_face(words, back, ink):
    """Letters that run up a tall flag."""
    im, d = ground(240, 80, back)
    text(d, (30, 22, 226, 56), words, ink)
    d.rectangle([v * S for v in (12, 26, 18, 54)], fill=(240, 190, 40))
    return im.rotate(90, expand=True)


def banner():
    """A tall flag held at its top, on a white pole."""
    m = Model()
    m.tube((0, -.4, 0), (0, 7.2, 0), .055, .045, (.90, .90, .90), PAINT, 8, cap=True)
    n = 5
    for k in range(n):
        x0, x1 = .06 + 1.15 * k / n, .06 + 1.15 * (k + 1) / n
        z0, z1 = (.07 * math.sin(v * 3.4) for v in (x0, x1))
        for turn in (0, 1):
            u0, u1 = (k / n, (k + 1) / n) if not turn else (1 - k / n, 1 - (k + 1) / n)
            q, uv = [(x0, 3.4, z0), (x1, 3.4, z1), (x1, 7.0, z1), (x0, 7.0, z0)], [(u0, 1), (u1, 1), (u1, 0), (u0, 0)]
            m.quad(*(q[::-1] if turn else q), WHITE, FACE, uv[::-1] if turn else uv)
    return m.stop(-.07, .07, -.3, 3, -.07, .07)


# ---------------------------------------------------------------- the car park of a large shop
def canopy(long=33.0, deep=8.6, high=3.5):
    """A flat dark roof with a thin yellow line on slim posts, glass at one end."""
    m = Model()
    a, b, c = long / 2, deep / 2, (.13, .14, .15)
    m.box(-a, a, high, high + .55, -b, b, c, skip="t")
    m.quad((-a, high + .55, b), (a, high + .55, b), (a, high + .55, -b), (-a, high + .55, -b), (.74, .73, .68), CONCRETE)
    y0, y1, e = high + .08, high + .15, .006
    m.box(-a - e, a + e, y0, y1, -b - e, b + e, (.93, .74, .06), skip="tu")
    n = 7
    for k in range(n):
        x = -a + .5 + (long - 1.0) * k / (n - 1)
        for z in (-b + .5, b - .5):
            m.box(x - .08, x + .08, -.3, high, z - .08, z + .08, c, skip="ut")
            m.stop(x - .1, x + .1, -.3, high, z - .1, z + .1)
        if 0 < k < n - 1:
            m.box(x - .6, x + .6, high - .03, high, -.12, .12, (.9, .9, .88), LAMP)
    for z in (-b + .5, b - .5):
        m.quad((-a + .6, .1, z), (-a + 5.7, .1, z), (-a + 5.7, high, z), (-a + .6, high, z), WHITE, GLASS, clear=True)
    m.quad((-a + .5, .1, -b + .6), (-a + .5, .1, b - .6), (-a + .5, high, b - .6), (-a + .5, high, -b + .6), WHITE, GLASS, clear=True)
    m.stop(-a + .45, -a + .55, -.1, high, -b + .5, b - .5)
    return m


def hut():
    """A garden hut of boards, as they stand for sale before a building market."""
    m = Model()
    a, b, h, r = 1.45, 1.25, 1.95, 2.65
    wood, roof = (.62, .42, .24), (.50, .24, .14)
    m.box(-a, a, -.1, h, -b, b, wood, WOOD, skip="ut")
    for z in (-b, b):
        v = np.array([(-a, h, z), (a, h, z), (0, r, z)])
        m.tri(v if z > 0 else v[[1, 0, 2]], (0, 0, np.sign(z)), wood, 0, WOOD)
    for s in (-1, 1):
        e, y = s * (a + .22), h - .11
        q = [(e, y, b + .25), (e, y, -b - .25), (0, r + .03, -b - .25), (0, r + .03, b + .25)]
        q = q if s > 0 else (q[1], q[0], q[3], q[2])
        m.quad(*q, roof, PAINT)
        m.quad(*q[::-1], np.array(roof) * .6, PAINT)
    m.box(-.42, .42, 0, 1.8, b, b + .03, (.42, .27, .15), WOOD)
    m.box(.75, 1.2, 1.05, 1.5, b, b + .02, (.10, .12, .14), RUBBER)
    return m.stop(-a, a, -.1, h, -b, b)


def ticket_post():
    """Where a driver takes the ticket: a dark column on a red foot, beside it the barrier's own housing."""
    m = Model()
    m.box(-.22, .22, -.1, .22, -.24, .24, (.82, .82, .78), CONCRETE)
    m.box(-.15, .15, .22, 1.42, -.15, .15, (.17, .18, .20))
    m.box(-.11, .11, 1.05, 1.28, .15, .158, (.35, .55, .62))
    m.box(-.17, .17, 1.42, 1.48, -.18, .20, (.86, .27, .10))
    m.box(-.155, .155, .22, .42, -.155, .155, (.86, .27, .10))
    return m


def pump():
    """A petrol pump to be used from both sides, on its low island."""
    m = Model()
    m.box(-1.9, 1.9, -.1, .15, -.55, .55, (.80, .80, .77), CONCRETE)
    m.box(-.55, .55, .15, 2.05, -.26, .26, (.88, .89, .90))
    m.box(-.57, .57, 1.72, 2.07, -.28, .28, (.02, .36, .66))
    for s in (-1, 1):
        a, b = sorted((s * .26, s * .27))
        m.box(-.34, .34, 1.22, 1.58, a, b, (.08, .10, .12))               # what it shows
        m.box(-.50, .50, .30, 1.10, a, b, (.70, .72, .74))
        for k in range(3):
            c, d = sorted((s * .27, s * .36)); x = -.32 + .32 * k
            m.box(x - .05, x + .05, .82, 1.12, c, d, [(.10, .55, .25), (.12, .12, .13), (.02, .36, .66)][k])
    m.stop(-.6, .6, -.1, 2.05, -.3, .3)
    return m


def yellow_post():
    m = Model()
    m.tube((0, -.2, 0), (0, .95, 0), .045, .045, (.92, .72, .06), PAINT, 8, cap=True)
    m.tube((0, .70, 0), (0, .80, 0), .047, .047, (.12, .12, .12), PAINT, 8)
    return m


def kinds():
    return {"stop_house": (shelter(), "stop", 520), "city_bike": (city_bike(), "knock", 190), "city_dock": (city_dock(), "knock", 190),
            "tower": (tower(), "stop", 1100), "prices": (prices(), "stop", 900), "banner": (banner(), "stop", 600), "canopy": (canopy(), "stop", 900),
            "hut": (hut(), "stop", 500), "ticket_post": (ticket_post(), "knock", 300), "pump": (pump(), "stop", 420), "yellow_post": (yellow_post(), "knock", 260)}
