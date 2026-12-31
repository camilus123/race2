"""The pictures on the signs, boards and posters of the streets, all drawn here from plain shapes: things.png.
Slovenian (European) shapes and colours: green boards on the motorway, blue ones in the city, white and red orders.
The letters are DejaVu Sans, which comes with matplotlib. Needs pillow and matplotlib."""
import math, os, sys
import numpy as np
from PIL import Image, ImageDraw
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "signbuilder"))
from build_signs import S, RED, BLACK, WHITE, BLUE, YELLOW, line, rounded, sheet, text
from build_signs import FONT
from PIL import ImageFont

GREEN = (0, 104, 62)
WIDE = 2048


def small(im):
    return im.resize((im.width // S, im.height // S), Image.LANCZOS).convert("RGB")


def ground(w, h, c):
    im, d = sheet(w, h)
    d.rectangle((0, 0, w * S, h * S), fill=c)
    return im, d


def oval(d, x, y, r, c):
    d.ellipse([v * S for v in (x - r, y - r, x + r, y + r)], fill=c)


def poly(d, pts, c):
    d.polygon([(x * S, y * S) for x, y in pts], fill=c)


def limit(words):
    im, d = ground(128, 128, RED)
    oval(d, 64, 64, 46, WHITE)
    text(d, (24, 40, 104, 88), words, BLACK)
    return im


def no_entry():
    im, d = ground(128, 128, RED)
    d.rectangle([v * S for v in (20, 52, 108, 76)], fill=WHITE)
    return im


def give_way():
    im, d = ground(180, 158, RED)
    poly(d, [(32, 18), (148, 18), (90, 120)], WHITE)
    return im


def stop():
    im, d = ground(128, 128, RED)
    text(d, (14, 42, 114, 86), "STOP", WHITE)
    return im


def priority():
    im, d = ground(160, 160, WHITE)
    line(d, [(80, 5), (155, 80), (80, 155), (5, 80), (80, 5)], 2, BLACK)
    poly(d, [(80, 34), (126, 80), (80, 126), (34, 80)], (246, 184, 0))
    line(d, [(80, 34), (126, 80), (80, 126), (34, 80), (80, 34)], 2, BLACK)
    return im


def walker(d, x, y, s, c):
    p = lambda *q: [(x + a * s, y + b * s) for a, b in q]
    oval(d, x + 2 * s, y - 30 * s, 6 * s, c)
    line(d, p((0, -20), (-2, 2)), 11 * s, c)
    line(d, p((-2, 2), (10, 14), (10, 32)), 6 * s, c)
    line(d, p((-2, 2), (-8, 18), (-20, 30)), 6 * s, c)
    line(d, p((0, -20), (12, -8), (20, -8)), 5 * s, c)
    line(d, p((0, -20), (-12, -8), (-14, 2)), 5 * s, c)


def crossing():
    im, d = ground(128, 128, BLUE)
    d.rectangle([v * S for v in (3, 3, 125, 125)], outline=WHITE, width=2 * S)
    poly(d, [(64, 14), (114, 108), (14, 108)], WHITE)
    walker(d, 64, 74, .75, BLACK)
    for k in range(4):
        d.rectangle([v * S for v in (30 + k * 19, 98, 40 + k * 19, 104)], fill=BLACK)
    return im


def bus():
    im, d = ground(92, 124, (18, 120, 66))
    d.rectangle([v * S for v in (3, 3, 89, 121)], outline=WHITE, width=2 * S)
    rounded(d, (20, 16, 72, 64), 6, WHITE)
    d.rectangle([v * S for v in (25, 24, 67, 42)], fill=(18, 120, 66))
    for x in (30, 62):
        oval(d, x, 55, 4, (18, 120, 66))
        d.rectangle([v * S for v in (x - 4, 62, x + 4, 70)], fill=WHITE)
    rounded(d, (12, 78, 80, 112), 3, (246, 200, 30))
    text(d, (18, 84, 74, 106), "BUS", BLACK)
    return im


def bay(number):
    im, d = ground(128, 128, BLUE)
    d.rectangle([v * S for v in (3, 3, 125, 125)], outline=WHITE, width=2 * S)
    text(d, (22, 30, 106, 98), str(number), WHITE)
    return im


def taxi():
    im, d = ground(128, 128, BLUE)
    d.rectangle([v * S for v in (3, 3, 125, 125)], outline=WHITE, width=2 * S)
    text(d, (12, 44, 116, 84), "TAXI", WHITE)
    return im


def parking():
    im, d = ground(128, 128, BLUE)
    d.rectangle([v * S for v in (3, 3, 125, 125)], outline=WHITE, width=2 * S)
    text(d, (36, 24, 92, 104), "P", WHITE)
    return im


def bike_way():
    im, d = ground(128, 128, BLUE)
    for x in (38, 90):
        d.ellipse([v * S for v in (x - 19, 58, x + 19, 96)], outline=WHITE, width=4 * S)
    line(d, [(38, 77), (52, 50), (80, 50), (64, 77), (38, 77)], 4, WHITE)
    line(d, [(64, 77), (52, 46), (45, 42)], 4, WHITE)
    line(d, [(90, 77), (78, 40), (90, 38)], 4, WHITE)
    return im


def keep_right():
    im, d = ground(128, 128, BLUE)
    line(d, [(40, 36), (76, 76)], 12, WHITE)
    poly(d, [(94, 94), (90, 54), (54, 90)], WHITE)
    return im


def stripes(n, colours=(RED, WHITE)):
    im, d = ground(64, 200, WHITE)
    for k in range(n):
        y = 150 - k * 52
        poly(d, [(8, y + 14), (56, y - 14), (56, y + 10), (8, y + 38)], RED if colours[0] == RED else colours[0])
    return im


def bars(n):
    """300, 200 and 100 m before an exit."""
    im, d = ground(64, 200, GREEN)
    d.rectangle([v * S for v in (3, 3, 61, 197)], outline=WHITE, width=2 * S)
    for k in range(n):
        y = 158 - k * 54
        poly(d, [(10, y + 8), (54, y - 20), (54, y - 2), (10, y + 26)], WHITE)
    return im


def street(name):
    im, d = ground(276, 65, (20, 62, 130))
    d.rectangle([v * S for v in (3, 3, 273, 62)], outline=WHITE, width=2 * S)
    text(d, (14, 18, 262, 47), name, WHITE)
    return im


def arrow(d, x, y, way, s, c):
    """way: degrees to the right of straight on; 'down' points at the lane below."""
    a = math.radians(180 if way == "down" else way)
    r = lambda px, py: (x + px * math.cos(a) - py * math.sin(a), y + px * math.sin(a) + py * math.cos(a))
    line(d, [r(0, s), r(0, -s * .35)], s * .30, c)
    poly(d, [r(0, -s), r(s * .62, -s * .18), r(-s * .62, -s * .18)], c)


TOWN = (238, 200, 40)


def board(rows, colour="green", way=None, number=None, below="", ppm=88):
    """A direction board. Gives the picture and how wide and high the board is in metres."""
    back, ink = {"green": (GREEN, WHITE), "blue": (BLUE, WHITE), "yellow": (YELLOW, BLACK), "white": (WHITE, BLACK), "town": (TOWN, BLACK)}[colour]
    high = 34 if colour in ("green", "town") else 26
    f = ImageFont.truetype(FONT, high * 137 // 100)
    long = max(f.getlength(r) for r in rows)
    step = int(high * 1.62)
    left = 74 if way is not None and (way == "down" or way <= 0) else 22
    right = 74 if way is not None and way != "down" and way > 0 else 22
    w = int(max(long + left + right, 150))
    top = 20 + (44 if number else 0)
    h = int(top + step * len(rows) + (38 if below else 0) + 6)
    im, d = ground(w, h, back)
    d.rounded_rectangle([v * S for v in (4, 4, w - 4, h - 4)], 9 * S, outline=ink, width=3 * S)
    if number:
        n = 24 + 21 * len(number)
        rounded(d, (left, 14, left + n, 50), 5, (0, 126, 74) if colour == "green" else (0, 104, 62), WHITE, 2)
        text(d, (left + 6, 20, left + n - 6, 45), number, WHITE)
    for k, r in enumerate(rows):
        y = top + step * k
        size = high
        d.text((left * S, (y + size) * S), r, font=ImageFont.truetype(FONT, int(high * 1.37 * S)), fill=ink, anchor="ls")
    if below:
        d.text((left * S, (h - 16) * S), below, font=ImageFont.truetype(FONT, 24 * S), fill=ink, anchor="ls")
    if way is not None:
        arrow(d, 40 if left > 30 else w - 40, h / 2, way, 25, ink)
    return im, w / ppm, h / ppm


def exit_():
    im, d = ground(220, 120, GREEN)
    d.rectangle([v * S for v in (4, 4, 216, 116)], outline=WHITE, width=3 * S)
    text(d, (16, 38, 140, 82), "Izvoz", WHITE)
    arrow(d, 176, 62, 45, 30, WHITE)
    return im


def poster(k, r):
    """Plain shapes in strong colours, with nobody's name on them."""
    c = [((232, 92, 48), (250, 226, 190), (40, 48, 86)), ((36, 120, 130), (244, 240, 224), (240, 176, 40)), ((236, 190, 50), (60, 40, 90), (220, 70, 90)),
         ((230, 230, 226), (200, 40, 60), (30, 34, 44)), ((44, 60, 120), (240, 200, 210), (250, 250, 245)), ((120, 170, 90), (246, 244, 226), (36, 70, 50))][k % 6]
    words = ["KONCERT", "SEJEM", "POLETJE", "RAZSTAVA", "GLEDALIŠČE", "TRŽNICA"][k % 6]
    im, d = ground(160, 240, c[0])
    if k % 6 == 0:
        oval(d, 80, 92, 54, c[1]); poly(d, [(20, 170), (80, 60), (140, 170)], c[2])
    elif k % 6 == 1:
        for i in range(5):
            line(d, [(0, 40 + i * 30), (160, 10 + i * 34)], 9, c[1 + i % 2])
    elif k % 6 == 2:
        oval(d, 80, 100, 46, c[2]); d.rectangle([v * S for v in (0, 128, 160, 170)], fill=c[1])
    elif k % 6 == 3:
        for i in range(4):
            for j in range(4):
                oval(d, 28 + i * 35, 30 + j * 36, 12 + (i * j) % 5, c[1 + (i + j) % 2])
    elif k % 6 == 4:
        poly(d, [(0, 0), (160, 0), (0, 170)], c[1]); oval(d, 104, 112, 34, c[2])
    else:
        for i in range(6):
            d.rectangle([v * S for v in (14 + i * 23, 160 - 22 * ((i * 5) % 6 + 1), 32 + i * 23, 160)], fill=c[1 + i % 2])
    text(d, (14, 186, 146, 212), words, c[1])
    for i in range(2):
        d.rectangle([v * S for v in (30, 220 + i * 8, 130, 222 + i * 8)], fill=c[1])
    return im


class Faces:
    def __init__(self):
        self.made = {}

    def need(self, name, draw):
        """The picture of that name, drawn when it is first asked for."""
        if name not in self.made:
            got = draw()
            im, w, h = got if isinstance(got, tuple) else (got, 0.0, 0.0)
            self.made[name] = (small(im), w, h)
        return self.made[name][1:]

    def pack(self, path):
        """Puts them all into one picture; gives where each lies, as shares of it: left, top, width, height."""
        gap, x, y, tall, spots = 8, 8, 8, 0, {}
        for name, (im, *_) in sorted(self.made.items(), key=lambda q: (-q[1][0].height, q[0])):
            if x + im.width + gap > WIDE:
                x, y, tall = gap, y + tall + gap, 0
            spots[name] = (x, y)
            x, tall = x + im.width + gap, max(tall, im.height)
        high = 256 * math.ceil((y + tall + gap) / 256)
        out = np.full((high, WIDE, 3), 128, np.uint8)
        where = {}
        for name, (x, y) in spots.items():
            a = np.asarray(self.made[name][0])
            h, w = a.shape[:2]
            p = gap // 2
            out[y - p:y + h + p, x - p:x + w + p] = np.pad(a, ((p, p), (p, p), (0, 0)), "edge")     # smaller copies then keep to themselves
            where[name] = ((x + .5) / WIDE, (y + .5) / high, (w - 1) / WIDE, (h - 1) / high)
        Image.fromarray(out).save(path, optimize=True)
        print(f"  {len(where)} faces, {WIDE} x {high}")
        return where
