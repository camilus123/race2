"""The picture Slovenian number plates are put together from: data/textures/plates_slo.png.

    python tools/signbuilder/build_plates.py <folder with the arms>

Four parts below each other, 1024 wide, about 2 pixels to a millimetre:
  0-224    the empty plate, 520 x 112 mm: green border, blue band with the ring of stars and SLO
  224-392  the arms, ten of them, 102 pixels apart, in the order of ARMS
  400-1024 the characters of LETTERS, eleven to a row, 93 x 156 pixels each
The letters are drawn here as strokes, 38 x 72 mm and 9.5 mm thick, after photographs of plates.
The arms are public domain or CC0, from Wikimedia Commons, see CREDITS.md.
"""
import math
import os
import sys

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
LETTERS = "ABCDEFGHJKLMNPRSTUVZ0123456789-"
ARMS = ["ljubljana", "domzale", "kamnik", "kranj", "jesenice", "nova_gorica", "tolmin", "koper", "piran", "izola"]
S = 1024 / 520.0            # pixels to a millimetre
UP = 4                      # drawn so much larger first
WHITE, GREEN, BLUE, YELLOW = (238, 239, 236), (60, 172, 74), (0, 92, 184), (255, 214, 0)


def arc(cx, cy, rx, ry, a, b, n=24):
    """From angle a to b in degrees, 0 to the right, 90 down."""
    return [(cx + rx * math.cos(math.radians(a + (b - a) * i / n)), cy + ry * math.sin(math.radians(a + (b - a) * i / n))) for i in range(n + 1)]


def strokes(c):
    """The middle lines of a character in a box 28.5 wide and 62.5 high (mm)."""
    W, H, M, R = 28.5, 62.5, 31.0, 14.25
    ring = arc(R, R, R, R, 180, 360) + arc(R, H - R, R, R, 0, 180)
    ring.append(ring[0])
    return {
        "A": [[(0, H), (R, 0), (W, H)], [(4.6, H * 0.68), (W - 4.6, H * 0.68)]],
        "B": [[(0, 0), (W - 13, 0)] + arc(W - 14, 14.5, 13, 14.5, -90, 90) + [(0, 29)], [(W - 14, 29)] + arc(W - 16.5, 45.75, 16.5, 16.75, -90, 90) + [(0, H), (0, 0)]],
        "C": [arc(R, R, R, R, 0, -180) + arc(R, H - R, R, R, 180, 0)],
        "D": [[(0, 0), (W - 15, 0)] + arc(W - 15, 15, 15, 15, -90, 0) + arc(W - 15, H - 15, 15, 15, 0, 90) + [(0, H), (0, 0)]],
        "E": [[(W, 0), (0, 0), (0, H), (W, H)], [(0, M), (W - 4, M)]],
        "F": [[(W, 0), (0, 0), (0, H)], [(0, M), (W - 4, M)]],
        "G": [arc(R, R, R, R, 0, -180) + arc(R, H - R, R, R, 180, 0) + [(W, 36), (R + 2, 36)]],
        "H": [[(0, 0), (0, H)], [(W, 0), (W, H)], [(0, M), (W, M)]],
        "J": [[(W - 3, 0), (W - 3, H - 13)] + arc(W - 16, H - 13, 13, 13, 0, 165)],
        "K": [[(0, 0), (0, H)], [(W, 0), (0, 40)], [(9.5, 27.5), (W, H)]],
        "L": [[(0, 0), (0, H), (W, H)]],
        "M": [[(0, H), (0, 0), (R, 36), (W, 0), (W, H)]],
        "N": [[(0, H), (0, 0), (W, H), (W, 0)]],
        "P": [[(0, H), (0, 0), (W - 16, 0)] + arc(W - 17, 17, 17, 17, -90, 90) + [(0, 34)]],
        "R": [[(0, H), (0, 0), (W - 16, 0)] + arc(W - 17, 16.5, 17, 16.5, -90, 90) + [(0, 33)], [(12, 33), (W, H)]],
        "S": [arc(R, R, R, R, -8, -180) + arc(R, 15.5, R, 15.5, 180, 118) + arc(R, H - 15.75, R, 15.75, -62, 0) + arc(R, H - R, R, R, 0, 172)],
        "T": [[(0, 0), (W, 0)], [(R, 0), (R, H)]],
        "U": [[(0, 0)] + arc(R, H - R, R, R, 180, 0) + [(W, 0)]],
        "V": [[(0, 0), (R, H), (W, 0)]],
        "Z": [[(0, 0), (W, 0), (0, H), (W, H)]],
        "0": [ring],
        "1": [[(3, 15), (17, 0), (17, H)]],
        "2": [arc(R, R, R, R, 180, 385) + [(0, H), (W, H)]],
        "3": [arc(R, R, R, 14.5, 190, 450), [(R - 3, 28.75)] + arc(R, 45.6, R, 16.9, -90, 170)],
        "4": [[(20.5, H), (20.5, 26)], [(17, 0), (0, 46), (W, 46)]],
        "5": [[(W - 2, 0), (3, 0), (1, 29)] + arc(R, 42.5, R, 20, 215, 510)],
        "6": [[(21, 0)] + arc(R, H - 19, R, 19, 196, 556)],
        "7": [[(0, 0), (W, 0), (9, H)]],
        "8": [arc(R, 14.5, 12.8, 14.5, 0, 360), arc(R, 45.75, R, 16.75, 0, 360)],
        "9": [[(7.5, H)] + arc(R, 19, R, 19, 16, 376)],
        "-": [[(8, 36), (20.5, 36)]],
    }[c]


def glyph(c):
    k = S * UP
    im = Image.new("L", (93 * UP, 156 * UP), 255)
    d = ImageDraw.Draw(im)
    left, top, thick = (93 * UP - 28.5 * k) / 2, (156 * UP - 62.5 * k) / 2, 9.5 * k
    for line in strokes(c):
        p = [(left + x * k, top + y * k) for x, y in line]
        for a, b in zip(p, p[1:]):
            d.line([a, b], fill=22, width=round(thick))
        for i, (x, y) in enumerate(p):
            r = thick / 2 - 1
            if 0 < i < len(p) - 1:
                d.ellipse([x - r, y - r, x + r, y + r], fill=22)
            elif c != "-":            # ends are pressed almost square
                d.rounded_rectangle([x - r, y - r, x + r, y + r], r * 0.45, fill=22)
    return im.resize((93, 156), Image.LANCZOS)


def empty():
    k = S * UP
    im = Image.new("RGB", (1024 * UP, 224 * UP), WHITE)
    d = ImageDraw.Draw(im)
    d.rounded_rectangle([2.2 * k, 2.2 * k, 517.8 * k, 109.8 * k], 8 * k, outline=GREEN, width=round(3.2 * k))
    d.rectangle([7 * k, 7 * k, 50 * k, 105 * k], fill=BLUE)
    for i in range(12):
        a = math.radians(30 * i)
        x, y = (28.5 + 14.5 * math.sin(a)) * k, (33 - 14.5 * math.cos(a)) * k
        star = []
        for j in range(10):
            r = (3.1 if j % 2 == 0 else 1.2) * k
            star.append((x + r * math.sin(math.pi * j / 5), y - r * math.cos(math.pi * j / 5)))
        d.polygon(star, fill=YELLOW)
    # SLO in the letters of the plate, smaller; S, L and 0 for the O.
    for n, c in enumerate("SL0"):
        m = 0.30
        for line in strokes(c):
            p = [((12.6 + n * 12.3 + x * m) * k, (76 + y * m * 1.05) * k) for x, y in line]
            for a, b in zip(p, p[1:]):
                d.line([a, b], fill=WHITE, width=round(3.1 * k))
            for x, y in p:
                r = 1.45 * k
                d.ellipse([x - r, y - r, x + r, y + r], fill=WHITE)
    return im.resize((1024, 224), Image.LANCZOS)


def main():
    folder = sys.argv[1]
    out = Image.new("RGB", (1024, 1024), WHITE)
    out.paste(empty(), (0, 0))
    for n, name in enumerate(ARMS):
        a = Image.open(os.path.join(folder, name + ".png")).convert("RGBA")
        a.thumbnail((86, 102), Image.LANCZOS)
        out.paste(a, (n * 102 + 51 - a.width // 2, 308 - a.height // 2), a)
    for n, c in enumerate(LETTERS):
        out.paste(glyph(c).convert("RGB").point(lambda v: round(v * 238 / 255)), (n % 11 * 93, 400 + n // 11 * 156))
    out.save(os.path.join(ROOT, "data", "textures", "plates_slo.png"), optimize=True)


main()
