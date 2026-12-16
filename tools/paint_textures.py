"""Malowane, kafelkowe tekstury budynków w duchu iluminacji z XV wieku (własny generator).

strzecha: piętra pęczków słomy, każde z kreską atramentu u dołu,
gont: łuski z łupanego drewna w przesuniętych rzędach,
drewno: brąz z rzadkimi słojami i sękami (bez kierunku, bo bale leżą w różne strony),
deski: pionowe deski z fugami i gwoździami,
kamien: kamienie polne obwiedzione atramentem na zaprawie.

python tools/paint_textures.py assets/textures/iluminacja
"""
import math
import os
import random
import sys

from PIL import Image, ImageDraw

N = 1024  # rozmiar kafla
INK = (34, 26, 16)


def tiled(draw_fn, bg, seed):
    """Rysuje na płótnie 3x3 kafle z kopiami przesuniętymi o N, wycina środek: kafel bez szwów."""
    rng = random.Random(seed)
    img = Image.new("RGB", (N * 3, N * 3), bg)
    d = ImageDraw.Draw(img)
    items = draw_fn(rng)  # lista (funkcja, args) w układzie 0..N
    for fn in items:
        for ox in (0, N, 2 * N):
            for oy in (0, N, 2 * N):
                fn(d, ox, oy)
    return img.crop((N, N, 2 * N, 2 * N))


def jitter(c, rng, a=14):
    # jasność zmienia się razem dla wszystkich kanałów, odcień tylko trochę
    k = rng.randint(-a, a)
    return tuple(max(0, min(255, v + k + rng.randint(-3, 3))) for v in c)


def thatch(rng):
    items = []
    course = 128
    cols = [(222, 176, 78), (204, 154, 62), (236, 202, 116), (182, 132, 56), (214, 168, 90)]
    for row in range(N // course):
        y0 = row * course
        # pęczki słomy: kreski od góry rzędu w dół, z lekkim skosem i zakończeniem tuszem
        for k in range(150):
            x = rng.uniform(0, N)
            lean = rng.uniform(-10, 10)
            ln = rng.uniform(course * 0.8, course * 1.25)
            col = jitter(rng.choice(cols), rng)
            w = rng.randint(4, 7)
            def stroke(d, ox, oy, x=x, y0=y0, lean=lean, ln=ln, col=col, w=w):
                d.line([(ox + x, oy + y0), (ox + x + lean, oy + y0 + ln)], fill=col, width=w)
                d.line([(ox + x + lean - 2, oy + y0 + ln - 6), (ox + x + lean, oy + y0 + ln)], fill=INK, width=2)
            items.append(stroke)
        # dolna krawędź rzędu: falista linia atramentu
        pts = []
        for i in range(0, N + 1, 16):
            pts.append((i, y0 + course + 10 + math.sin(i * 0.05 + row) * 4 + rng.uniform(-2, 2)))
        def edge(d, ox, oy, pts=pts):
            d.line([(ox + x, oy + y) for x, y in pts], fill=INK, width=6)
        items.append(edge)
    return items


def shingles(rng):
    items = []
    h, w = 64, 56
    for row in range(N // h + 1):
        off = (row % 2) * w / 2
        for c in range(N // w + 1):
            x0 = c * w + off
            y0 = row * h
            col = jitter((138, 116, 96), rng, 16)
            def sh(d, ox, oy, x0=x0, y0=y0, col=col):
                d.rounded_rectangle([ox + x0 + 2, oy + y0 - h * 0.6, ox + x0 + w - 2, oy + y0 + h],
                                    radius=w * 0.45, fill=col, outline=INK, width=3)
                for k in range(3):
                    gx = ox + x0 + w * (0.3 + 0.2 * k)
                    d.line([(gx, oy + y0 + 4), (gx + 2, oy + y0 + h - 14)], fill=(96, 78, 62), width=2)
            items.append(sh)
    return items


def wood(rng):
    items = []
    for k in range(60):
        x, y = rng.uniform(0, N), rng.uniform(0, N)
        ang = rng.uniform(-0.25, 0.25) + (math.pi / 2 if rng.random() < 0.5 else 0)
        ln = rng.uniform(60, 180)
        col = jitter((104, 66, 36), rng, 10)
        def grain(d, ox, oy, x=x, y=y, ang=ang, ln=ln, col=col):
            pts = [(ox + x + math.cos(ang) * t + math.sin(t * 0.05) * 3 * -math.sin(ang),
                    oy + y + math.sin(ang) * t + math.sin(t * 0.05) * 3 * math.cos(ang)) for t in range(0, int(ln), 8)]
            d.line(pts, fill=col, width=3)
        items.append(grain)
    for k in range(9):
        x, y = rng.uniform(0, N), rng.uniform(0, N)
        r = rng.uniform(9, 16)
        def knot(d, ox, oy, x=x, y=y, r=r):
            d.ellipse([ox + x - r, oy + y - r * 0.7, ox + x + r, oy + y + r * 0.7], fill=(92, 58, 32), outline=INK, width=3)
            d.ellipse([ox + x - r * 0.4, oy + y - r * 0.25, ox + x + r * 0.4, oy + y + r * 0.25], fill=(70, 44, 24))
        items.append(knot)
    # jaśniejsze smugi światła
    for k in range(25):
        x, y = rng.uniform(0, N), rng.uniform(0, N)
        def hl(d, ox, oy, x=x, y=y):
            d.line([(ox + x, oy + y), (ox + x + 70, oy + y + rng.uniform(-6, 6))], fill=(176, 124, 74), width=5)
        items.append(hl)
    return items


def planks(rng):
    items = []
    pw = 96
    for c in range(N // pw):
        x0 = c * pw
        col = jitter((132, 92, 54), rng, 12)
        def plank(d, ox, oy, x0=x0, col=col):
            d.rectangle([ox + x0, oy, ox + x0 + pw, oy + N], fill=col)
            for g in range(5):
                gx = ox + x0 + rng.uniform(10, pw - 10)
                d.line([(gx, oy), (gx + rng.uniform(-4, 4), oy + N)], fill=(98, 64, 36), width=3)
            d.line([(ox + x0, oy), (ox + x0, oy + N)], fill=INK, width=5)
            for ny in (N * 0.25, N * 0.75):
                d.ellipse([ox + x0 + pw / 2 - 5, oy + ny - 5, ox + x0 + pw / 2 + 5, oy + ny + 5], fill=INK)
        items.append(plank)
    return items


def stones(rng):
    items = []
    placed = []
    for k in range(5000):
        x, y = rng.uniform(0, N), rng.uniform(0, N)
        r = rng.uniform(45, 95)
        if any(min(math.hypot(x - px + dx, y - py + dy) for dx in (-N, 0, N) for dy in (-N, 0, N)) < (r + pr) * 0.78
               for px, py, pr in placed):
            continue
        placed.append((x, y, r))
        col = jitter(rng.choice([(168, 160, 148), (150, 138, 120), (184, 170, 140), (130, 124, 118)]), rng)
        n = rng.randint(6, 9)
        pts = []
        for i in range(n):
            a = i / n * math.tau + rng.uniform(-0.2, 0.2)
            rr = r * rng.uniform(0.75, 1.0)
            pts.append((x + math.cos(a) * rr, y + math.sin(a) * rr * 0.8))
        def stone(d, ox, oy, pts=pts, col=col, x=x, y=y, r=r):
            d.polygon([(ox + px, oy + py) for px, py in pts], fill=col, outline=INK)
            d.line([(ox + px, oy + py) for px, py in pts + pts[:1]], fill=INK, width=4)
            d.arc([ox + x - r * 0.6, oy + y - r * 0.5, ox + x + r * 0.4, oy + y + r * 0.3], 190, 260, fill=(220, 210, 190), width=4)
        items.append(stone)
    return items


if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    tiled(thatch, (150, 104, 44), 1).save(os.path.join(out, "ilu_strzecha.png"))
    tiled(shingles, (70, 56, 44), 2).save(os.path.join(out, "ilu_gont.png"))
    tiled(wood, (146, 98, 56), 3).save(os.path.join(out, "ilu_drewno.png"))
    tiled(planks, (120, 84, 50), 4).save(os.path.join(out, "ilu_deski.png"))
    tiled(stones, (206, 192, 160), 5).save(os.path.join(out, "ilu_kamien.png"))
    print("ok")
