"""Malowane drzewa w duchu iluminacji z XV wieku (własny generator, bez cudzych grafik).

Drzewo liściaste: korona z kilku obłych kęp obwiedzionych atramentem, wypełniona
pojedynczymi liśćmi w trzech zieleniach, jaśniejszymi od strony światła (lewa góra),
cienki pień z odrostami. Świerk: smukły stożek z piętrowych, ząbkowanych kondygnacji.

python tools/paint_trees.py assets/textures/iluminacja
"""
import math
import os
import random
import sys

from PIL import Image, ImageDraw, ImageFilter

S = 4  # nadpróbkowanie: rysujemy w 2048x3072, zapisujemy 1024x1536 (dużo szczegółu z bliska)
W, H = 512, 768
OUT = (1024, 1536)
INK = (34, 26, 16, 255)
TRUNK = (112, 76, 44, 255)
TRUNK_LIGHT = (150, 108, 64, 255)
GREENS_DARK = [(46, 72, 34), (38, 62, 30)]
GREENS = [(70, 104, 46), (88, 124, 54), (112, 146, 62)]
GREENS_LIGHT = [(150, 172, 80), (176, 186, 96)]
FRUIT = (176, 40, 28, 255)


def blob_mask(puffs):
    m = Image.new("L", (W * S, H * S), 0)
    d = ImageDraw.Draw(m)
    for (x, y, r) in puffs:
        d.ellipse([(x - r) * S, (y - r) * S, (x + r) * S, (y + r) * S], fill=255)
    return m


def outline_of(mask, width):
    grown = mask.filter(ImageFilter.MaxFilter(width * 2 * S + 1))
    return grown


def leaf(d, x, y, length, ang, fill, rng):
    # liść migdałowy: dwa łuki, żyłka środkowa, cienki kontur
    pts_a, pts_b = [], []
    for i in range(9):
        t = i / 8.0
        w = math.sin(t * math.pi) * length * 0.36
        px = t * length
        pts_a.append((px, -w))
        pts_b.append((px, w))
    pts = pts_a + pts_b[::-1]
    c, s = math.cos(ang), math.sin(ang)
    poly = [((x + px * c - py * s) * S, (y + px * s + py * c) * S) for px, py in pts]
    d.polygon(poly, fill=fill + (255,), outline=INK[:3] + (230,), width=max(1, int(1.3 * S)))
    d.line([poly[0], ((x + length * 0.85 * c) * S, (y + length * 0.85 * s) * S)], fill=INK[:3] + (150,), width=max(1, S))


def trunk(d, base_x, base_y, top_y, w_bottom, w_top, rng):
    lx = [(base_x - w_bottom, base_y), (base_x - w_top, top_y), (base_x + w_top, top_y), (base_x + w_bottom, base_y)]
    poly = [(x * S, y * S) for x, y in lx]
    d.polygon(poly, fill=TRUNK, outline=INK, width=int(3 * S))
    # słoje kory: kilka kresek pionowych i światło z lewej
    for i in range(5):
        x = base_x + rng.uniform(-w_top * 0.7, w_top * 0.7)
        y0 = rng.uniform(top_y, base_y - 40)
        d.line([(x * S, y0 * S), ((x + rng.uniform(-3, 3)) * S, (y0 + rng.uniform(20, 50)) * S)], fill=INK[:3] + (160,), width=S)
    d.line([((base_x - w_bottom * 0.55) * S, (base_y - 4) * S), ((base_x - w_top * 0.5) * S, (top_y + 6) * S)], fill=TRUNK_LIGHT, width=int(3 * S))
    # kępka trawy u podstawy
    for i in range(9):
        x = base_x + rng.uniform(-w_bottom * 2.6, w_bottom * 2.6)
        h = rng.uniform(10, 26)
        lean = rng.uniform(-8, 8)
        d.line([(x * S, base_y * S), ((x + lean) * S, (base_y - h) * S)], fill=(60, 92, 40, 255), width=int(2.4 * S))
        d.line([(x * S, base_y * S), ((x + lean) * S, (base_y - h) * S)], fill=INK[:3] + (120,), width=S)


def deciduous(seed, fruit=False):
    rng = random.Random(seed)
    img = Image.new("RGBA", (W * S, H * S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    base_y = H - 18
    cx, cy = W / 2, 290 + rng.uniform(-20, 20)
    R = rng.uniform(170, 200)
    trunk(d, cx + rng.uniform(-6, 6), base_y, cy + R * 0.3, 20, 12, rng)
    # gałęzie widoczne pod koroną
    for sgn in (-1, 1):
        d.line([(cx * S, (cy + R * 0.55) * S), ((cx + sgn * R * 0.45) * S, (cy + R * 0.2) * S)], fill=TRUNK, width=int(7 * S))
    puffs = [(cx, cy, R * 0.72)]
    for i in range(rng.randint(7, 10)):
        a = i / 9.0 * math.tau + rng.uniform(-0.3, 0.3)
        rr = R * rng.uniform(0.32, 0.45)
        dist = R - rr * rng.uniform(0.75, 1.05)
        puffs.append((cx + math.cos(a) * dist, cy + math.sin(a) * dist * 0.92, rr))
    mask = blob_mask(puffs)
    ink = Image.new("RGBA", img.size, INK)
    img.paste(ink, (0, 0), outline_of(mask, 3))
    dark = Image.new("RGBA", img.size, GREENS_DARK[0] + (255,))
    img.paste(dark, (0, 0), mask)
    # kępy: każda kęp z własnym ciemnym obrysem, jak u iluminatorów
    d = ImageDraw.Draw(img)
    for (x, y, r) in sorted(puffs[1:], key=lambda p: p[1]):
        d.arc([(x - r) * S, (y - r) * S, (x + r) * S, (y + r) * S], 200, 340, fill=INK[:3] + (140,), width=int(2 * S))
    # liście od tyłu do przodu, jaśniejsze ku lewej górze
    leaves = []
    for i in range(1500):
        x = cx + rng.uniform(-R, R)
        y = cy + rng.uniform(-R, R)
        if mask.getpixel((int(x * S), int(y * S))) < 128:
            continue
        leaves.append((y, x))
    leaves.sort()
    lmask = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ld = ImageDraw.Draw(lmask)
    for y, x in leaves:
        light = ((cx - x) * 0.6 + (cy - y)) / R  # od -1.6 do 1.6
        r = rng.random() + light * 0.35
        if r > 0.95:
            col = rng.choice(GREENS_LIGHT)
        elif r > 0.35:
            col = rng.choice(GREENS)
        else:
            col = rng.choice(GREENS_DARK)
        ang = rng.uniform(0, math.tau)
        leaf(ld, x, y, rng.uniform(12, 19), ang, col, rng)
    # liście nie wychodzą poza obrys korony
    clipped = Image.new("RGBA", img.size, (0, 0, 0, 0))
    clipped.paste(lmask, (0, 0), mask.filter(ImageFilter.MinFilter(2 * S + 1)))
    img = Image.alpha_composite(img, clipped)
    if fruit:
        d = ImageDraw.Draw(img)
        for i in range(22):
            x = cx + rng.uniform(-R * 0.8, R * 0.8)
            y = cy + rng.uniform(-R * 0.6, R * 0.8)
            if mask.getpixel((int(x * S), int(y * S))) < 128:
                continue
            r = 7
            d.ellipse([(x - r) * S, (y - r) * S, (x + r) * S, (y + r) * S], fill=FRUIT, outline=INK, width=int(1.5 * S))
            d.ellipse([(x - r * 0.45 - 1) * S, (y - r * 0.5) * S, (x - r * 0.45 + 2) * S, (y - r * 0.5 + 3) * S], fill=(240, 200, 170, 255))
    return img.resize(OUT, Image.LANCZOS)


def conifer(seed):
    rng = random.Random(seed)
    img = Image.new("RGBA", (W * S, H * S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    base_y = H - 18
    cx = W / 2
    top = 40 + rng.uniform(0, 30)
    bottom = base_y - 70
    trunk(d, cx, base_y, bottom - 20, 16, 10, rng)
    tiers = rng.randint(6, 8)
    shapes = []
    for i in range(tiers):
        t0 = i / tiers
        t1 = (i + 1.25) / tiers
        y0 = top + (bottom - top) * t0
        y1 = top + (bottom - top) * min(1.0, t1)
        half = 30 + (W * 0.42 - 30) * ((i + 1) / tiers) ** 0.9 * rng.uniform(0.92, 1.05)
        # dolna krawędź kondygnacji ząbkowana: zwisające kiście igieł
        pts = [(cx, y0)]
        n = 7 + i
        for k in range(n + 1):
            u = k / n
            x = cx + half * (u * 2 - 1) * 1.0
            y = y1 + (6 if k % 2 else -8) + math.sin(u * math.pi) * 10
            pts.append((x, y))
        shapes.append(pts)
    for pts in shapes:
        poly = [(x * S, y * S) for x, y in pts]
        d.polygon(poly, fill=GREENS_DARK[1] + (255,), outline=INK, width=int(3 * S))
        # kreski igliwia, jaśniejsze po lewej
        cx0 = pts[0][0]
        y0 = pts[0][1]
        y1 = max(p[1] for p in pts)
        for k in range(60):
            v = rng.uniform(0.25, 0.95)
            y = y0 + (y1 - y0) * v
            half = (max(p[0] for p in pts) - cx0) * v * 0.92
            x = cx0 + rng.uniform(-half, half)
            col = rng.choice(GREENS_LIGHT if x < cx0 - half * 0.2 and rng.random() < 0.6 else GREENS)
            l = rng.uniform(7, 13)
            d.line([((x - l * 0.6) * S, (y - l * 0.5) * S), (x * S, y * S), ((x + l * 0.6) * S, (y - l * 0.5) * S)], fill=col + (255,), width=int(2.2 * S))
    # wierzchołek
    d.line([(cx * S, (top - 18) * S), (cx * S, (top + 10) * S)], fill=INK, width=int(3 * S))
    return img.resize(OUT, Image.LANCZOS)


def plant(kind, seed):
    """Roślinki łąki jak na miniaturach: kępa trawy, kwitnące ziele, krzaczek."""
    rng = random.Random(seed)
    w, h = 256, 256
    s = 4
    img = Image.new("RGBA", (w * s, h * s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    base = h - 12
    cx = w / 2
    if kind == "trawa":
        for i in range(rng.randint(14, 20)):
            x0 = cx + rng.uniform(-50, 50)
            hgt = rng.uniform(90, 200)
            lean = rng.uniform(-60, 60)
            col = rng.choice(GREENS + GREENS_LIGHT)
            pts = [(x0 - 5, base), (x0 + lean * 0.6, base - hgt * 0.6), (x0 + lean, base - hgt), (x0 + 5, base)]
            d.polygon([(x * s, y * s) for x, y in pts], fill=col + (255,), outline=INK, width=int(2 * s))
    elif kind == "ziele":
        flower = rng.choice([(196, 44, 32), (236, 228, 210), (52, 78, 164), (224, 176, 48)])
        for i in range(rng.randint(4, 6)):
            x0 = cx + rng.uniform(-40, 40)
            top = (x0 + rng.uniform(-40, 40), base - rng.uniform(120, 210))
            d.line([(x0 * s, base * s), (top[0] * s, top[1] * s)], fill=INK, width=int(5 * s))
            d.line([(x0 * s, base * s), (top[0] * s, top[1] * s)], fill=GREENS[1] + (255,), width=int(2.5 * s))
            for k in range(3):
                t = rng.uniform(0.3, 0.85)
                lx = x0 + (top[0] - x0) * t
                ly = base + (top[1] - base) * t
                leaf(d_scaled(d, s), lx, ly, 26, rng.choice([-0.5, math.pi + 0.5]) + rng.uniform(-0.3, 0.3), rng.choice(GREENS), rng)
            # kwiat: pięć płatków z konturem i środek
            r = rng.uniform(13, 18)
            for k in range(5):
                a = k / 5 * math.tau + rng.uniform(-0.1, 0.1)
                px, py = top[0] + math.cos(a) * r * 0.8, top[1] + math.sin(a) * r * 0.8
                d.ellipse([(px - r * 0.55) * s, (py - r * 0.55) * s, (px + r * 0.55) * s, (py + r * 0.55) * s], fill=flower + (255,), outline=INK, width=int(1.6 * s))
            d.ellipse([(top[0] - 5) * s, (top[1] - 5) * s, (top[0] + 5) * s, (top[1] + 5) * s], fill=(232, 190, 60, 255), outline=INK, width=int(1.2 * s))
    else:  # krzaczek
        puffs = [(cx + rng.uniform(-60, 60), base - rng.uniform(40, 110), rng.uniform(38, 60)) for _ in range(5)]
        for (x, y, r) in sorted(puffs, key=lambda p: p[1]):
            d.ellipse([(x - r) * s, (y - r) * s, (x + r) * s, (y + r) * s], fill=GREENS_DARK[0] + (255,), outline=INK, width=int(2.5 * s))
            for k in range(40):
                a = rng.uniform(0, math.tau)
                rr = r * math.sqrt(rng.random()) * 0.85
                leaf(d_scaled(d, s), x + math.cos(a) * rr, y + math.sin(a) * rr, 14, rng.uniform(0, math.tau),
                     rng.choice(GREENS + GREENS_LIGHT), rng)
    return img.resize((w * 2, h * 2), Image.LANCZOS)


class d_scaled:
    """Pędzel liścia rysuje w skali S; tu podmieniamy skalę na skalę roślinki."""
    def __init__(self, d, s):
        self.d, self.s = d, s

    def polygon(self, pts, **kw):
        self.d.polygon([(x / S * self.s, y / S * self.s) for x, y in pts], **kw)

    def line(self, pts, **kw):
        self.d.line([(x / S * self.s, y / S * self.s) for x, y in pts], **kw)


if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for i in range(3):
        deciduous(10 + i, fruit=(i == 2)).save(os.path.join(out, f"lisciaste_{i}.png"))
    for i in range(3):
        conifer(20 + i).save(os.path.join(out, f"swierk_{i}.png"))
    for i in range(3):
        plant("trawa", 30 + i).save(os.path.join(out, f"trawa_{i}.png"))
        plant("ziele", 40 + i).save(os.path.join(out, f"ziele_{i}.png"))
    plant("krzak", 50).save(os.path.join(out, "krzak_0.png"))
    print("ok")
