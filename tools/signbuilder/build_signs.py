"""The faces of a track's road signs, drawn here from plain shapes: one picture for all of them.

    python tools/signbuilder/build_signs.py data/tracks/<id>

reads places.json there and writes signs.png and, back into places.json, where each face lies in it
("faces": name -> [left, top, width, height] in pixels, metres wide, metres high). European shapes and
colours: warnings are white triangles with a red edge, orders are red rings, tourist signs are brown,
directions yellow. The letters are DejaVu Sans Bold, which comes with matplotlib. Needs pillow and matplotlib.
"""
import json, math, os, sys

import matplotlib
from PIL import Image, ImageDraw, ImageFont

FONT = os.path.join(matplotlib.get_data_path(), "fonts", "ttf", "DejaVuSans-Bold.ttf")
S = 4                       # drawn this much larger, then made smaller for smooth edges
RED, BLACK, WHITE = (190, 22, 30), (18, 18, 20), (238, 238, 234)
BLUE, BROWN, YELLOW = (18, 74, 158), (98, 58, 30), (244, 190, 20)


def sheet(w, h):
    im = Image.new("RGBA", (w * S, h * S), (0, 0, 0, 0))
    return im, ImageDraw.Draw(im)


def text(d, box, words, fill, most=999):
    """Words in the middle of a box, as large as they fit."""
    x0, y0, x1, y1 = [v * S for v in box]
    size = min(int((y1 - y0) * 1.0), most * S)
    while size > 6:
        f = ImageFont.truetype(FONT, size)
        l, t, r, b = d.textbbox((0, 0), words, font=f)
        _, ct, _, cb = d.textbbox((0, 0), "H", font=f)
        if r - l <= x1 - x0 and cb - ct <= y1 - y0:
            break
        size -= 2
    d.text(((x0 + x1 - r + l) / 2 - l, (y0 + y1 - cb + ct) / 2 - ct), words, font=f, fill=fill)


def line(d, pts, width, fill):
    p = [(x * S, y * S) for x, y in pts]
    d.line(p, fill=fill, width=int(width * S), joint="curve")
    for x, y in (p[0], p[-1]):
        r = width * S / 2
        d.ellipse((x - r, y - r, x + r, y + r), fill=fill)


def rounded(d, box, r, fill, edge=None, wide=0):
    d.rounded_rectangle([v * S for v in box], r * S, fill=fill, outline=edge, width=int(wide * S))


def triangle(symbol):
    im, d = sheet(192, 170)

    def tri(inset):         # corners rounded by drawing the outline with a thick pen
        cx, top, bottom = 96, 14 + inset * 2, 160 - inset
        half = (bottom - top) / math.sqrt(3)
        return [(cx, top), (cx + half, bottom), (cx - half, bottom)]
    for inset, pen, fill in ((0, 18, RED), (15, 6, WHITE)):
        p = tri(inset)
        d.polygon([(x * S, y * S) for x, y in p], fill=fill)
        line(d, p + [p[0]], pen, fill)
    symbol(d)
    return im, 0.90, 0.80


def bend(d, s, twice):
    x = 96
    if twice:
        line(d, [(x - s * 8, 142), (x - s * 8, 122), (x + s * 10, 106), (x + s * 10, 96), (x - s * 7, 82), (x - s * 7, 72)], 9, BLACK)
        tip, way = (x - s * 7, 56), (0, -1)
    else:
        line(d, [(x - s * 10, 142), (x - s * 10, 108), (x + s * 6, 90)], 10, BLACK)
        tip, way = (x + s * 19, 77), (s * 0.7, -0.7)
    px, py = -way[1], way[0]
    d.polygon([(tip[0] * S, tip[1] * S)] + [((tip[0] - way[0] * 20 + k * px * 12) * S, (tip[1] - way[1] * 20 + k * py * 12) * S) for k in (1, -1)], fill=BLACK)


def steep(d, up, words):
    pts = [(54, 144), (138, 144), (138, 104)] if up else [(54, 104), (54, 144), (138, 144)]
    d.polygon([(x * S, y * S) for x, y in pts], fill=BLACK)
    text(d, (68, 78, 124, 98), words, BLACK)


def stones(d):
    d.polygon([(x * S, y * S) for x, y in [(52, 146), (58, 116), (72, 108), (78, 88), (92, 70), (92, 88), (84, 104), (88, 118), (78, 128), (84, 146)]], fill=BLACK)
    for x, y, r in ((104, 98, 6), (112, 114, 8), (102, 130, 7), (124, 132, 9), (110, 143, 6)):
        d.regular_polygon((x * S, y * S, r * S), 6, rotation=x, fill=BLACK)


def narrow(d):
    for s in (-1, 1):
        line(d, [(96 + s * 28, 144), (96 + s * 28, 124), (96 + s * 13, 104), (96 + s * 13, 82)], 8, BLACK)


def cattle(d):
    d.rounded_rectangle([v * S for v in (66, 100, 122, 124)], 8 * S, fill=BLACK)
    d.polygon([(x * S, y * S) for x, y in [(112, 104), (124, 88), (138, 94), (140, 102), (128, 108), (120, 118)]], fill=BLACK)
    line(d, [(125, 90), (122, 82)], 3, BLACK)
    line(d, [(131, 90), (134, 82)], 3, BLACK)
    for x in (71, 80, 108, 117):
        line(d, [(x, 120), (x, 143)], 6, BLACK)
    line(d, [(67, 104), (60, 128)], 3, BLACK)


def ring(words, small=""):
    im, d = sheet(160, 160)
    d.ellipse([v * S for v in (4, 4, 156, 156)], fill=RED)
    d.ellipse([v * S for v in (24, 24, 136, 136)], fill=WHITE)
    text(d, (36, 58 if small else 52, 124, 102 if small else 108), words, BLACK)
    return im, 0.62, 0.62


def plate(w, h, wide, fill, edge, draw):
    im, d = sheet(w, h)
    rounded(d, (1, 1, w - 1, h - 1), 9, fill)
    rounded(d, (5, 5, w - 5, h - 5), 6, None, edge, 3)
    draw(d)
    return im, wide, wide * h / w


def arrow(d, x, y, s, fill, size=17):
    d.polygon([((x + s * size) * S, y * S), ((x - s * size * 0.3) * S, (y - size) * S), ((x - s * size * 0.3) * S, (y + size) * S)], fill=fill)
    line(d, [(x - s * size, y), (x, y)], size * 0.6, fill)


def pointer(words, side, fill, ink):
    f = ImageFont.truetype(FONT, 40)
    w = max(int(f.getlength(words)) + 110, 260)
    s = 1 if side == "right" else -1

    def draw(d):
        arrow(d, w - 38 if s > 0 else 38, 40, s, ink)
        text(d, (22 if s > 0 else 74, 24, w - 74 if s > 0 else w - 22, 56), words, ink, 40)
    return plate(w, 80, w / 190, fill, ink, draw)


def ahead(rows, fill, ink):
    f = ImageFont.truetype(FONT, 40)
    rows = [r for r in rows if r]
    w = max(int(max(f.getlength(r) for r in rows)) + 110, 260)
    h = 24 + 56 * len(rows)

    def draw(d):
        for k, r in enumerate(rows):
            text(d, (74, 20 + 56 * k + 4, w - 22, 20 + 56 * k + 36), r, ink, 40)
        y = h / 2
        d.polygon([(38 * S, (y - 24) * S), (22 * S, y * S), (54 * S, y * S)], fill=ink)
        line(d, [(38, y), (38, y + 20)], 9, ink)
    return plate(w, h, w / 190, fill, ink, draw)


def face(sign):
    """The picture of one sign of places.json: [kind, metres, words, more words or side]."""
    kind, a = sign[0], sign[2]
    b = sign[3] if len(sign) > 3 else ""
    if kind in ("bend_left", "bend_right", "bends_left", "bends_right"):
        return triangle(lambda d: bend(d, -1 if kind.endswith("left") else 1, kind.startswith("bends")))
    if kind in ("steep_up", "steep_down"):
        return triangle(lambda d: steep(d, kind == "steep_up", a))
    if kind in ("stones", "narrow", "cattle"):
        return triangle({"stones": stones, "narrow": narrow, "cattle": cattle}[kind])
    if kind == "limit":
        return ring(a)
    if kind == "weight":
        return ring(a, "t")
    if kind == "parking":
        return plate(150, 150, 0.60, BLUE, WHITE, lambda d: text(d, (40, 30, 110, 120), "P", WHITE))
    if kind == "place":
        return pointer(a, b, BROWN, WHITE)
    if kind == "way":
        return ahead([a, b if b != "back" else ""], YELLOW, BLACK)
    if kind == "summit":
        def draw(d):
            text(d, (24, 24, 356, 84), a, WHITE)
            text(d, (90, 104, 290, 138), b, WHITE)
        return plate(380, 160, 1.7, BROWN, WHITE, draw)
    if kind == "hairpin":
        def draw(d):
            text(d, (18, 18, 142, 82), a, WHITE)
            text(d, (18, 100, 142, 122), b, WHITE)
        return plate(160, 140, 0.72, BLUE, WHITE, draw)
    raise SystemExit(f"unknown sign '{kind}'")


def name_of(sign):
    return "|".join([sign[0], sign[2]] + ([sign[3]] if len(sign) > 3 and sign[3] not in ("", "back") else []))


def main():
    folder = sys.argv[1]
    path = os.path.join(folder, "places.json")
    with open(path, encoding="utf-8") as f:
        places = json.load(f)
    signs = [s for s in places["signs"]] + [["hairpin", 0, str(n), f"{e} m"] for n, _, e in places["hairpins"]]
    drawn = {}
    for s in signs:
        if name_of(s) not in drawn:
            im, w, h = face(s)
            drawn[name_of(s)] = (im.resize((im.width // S, im.height // S), Image.LANCZOS), w, h)
    wide, gap = 1024, 8
    faces, spots, x, y, tall = {}, [], gap, gap, 0
    for name, (im, w, h) in sorted(drawn.items(), key=lambda q: -q[1][0].height):
        if x + im.width + gap > wide:
            x, y, tall = gap, y + tall + gap, 0
        spots.append((im, x, y))
        faces[name] = [x, y, im.width, im.height, round(w, 3), round(h, 3)]
        x += im.width + gap
        tall = max(tall, im.height)
    high = 256
    while high < y + tall + gap:
        high += 256
    out = Image.new("RGBA", (wide, high), (128, 128, 128, 0))
    for im, x, y in spots:
        # The colour runs on under the clear corners, so that smaller copies have no dark rim.
        r, g, b, a = im.split()
        solid = im.convert("RGB").resize((im.width, im.height))
        mean = im.crop((im.width // 2 - 2, im.height - 12, im.width // 2 + 2, im.height - 8)).convert("RGB").resize((1, 1)).getpixel((0, 0))
        under = Image.new("RGB", im.size, mean)
        under.paste(solid, mask=a.point(lambda v: 255 if v > 128 else 0))
        im = Image.merge("RGBA", (*under.split(), a))
        out.paste(im, (x, y))
    out.save(os.path.join(folder, "signs.png"), optimize=True)
    places["faces"] = faces
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        parts = []
        for k, v in places.items():
            if isinstance(v, dict):
                parts.append(f' "{k}": {{\n' + ",\n".join(f"  {json.dumps(n, ensure_ascii=False)}: {json.dumps(e)}" for n, e in v.items()) + "\n }")
            else:
                parts.append(f' "{k}": [\n' + ",\n".join("  " + json.dumps(e, ensure_ascii=False) for e in v) + "\n ]")
        f.write("{\n" + ",\n".join(parts) + "\n}\n")
    print(f"{len(faces)} faces for {len(signs)} signs, {wide} x {high}")


if __name__ == "__main__":
    main()
