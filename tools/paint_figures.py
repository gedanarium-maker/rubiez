"""Malowane tekstury postaci do trybu iluminacji (własny generator, bez cudzych obrazów).

Wszystkie części stroju dzielą mapę UV ciała MakeHuman, więc jedna tekstura na stronnictwo
mieści twarz, dłonie, przeszywanicę, brygantynę, pas, nogawice, trzewiki, włosy i oczy.
Skrypt "wypala" w przestrzeni UV położenie każdego punktu ciała w 3D (poza pozą, w metrach),
a potem maluje według anatomii: szwy pikowania biegną wzdłuż ręki, nity brygantyny w rzędach
wokół tułowia, pas na biodrach, brwi i powieki tam, gdzie są oczy. Szum i pociągnięcia pędzla
liczone są w 3D, więc nie urywają się na szwach mapy UV.

    python tools/paint_figures.py tools/mh_data assets/textures/iluminacja [rozdzielczość]
"""
import math
import os
import sys

import numpy as np
from PIL import Image
from scipy import ndimage
from scipy.spatial import cKDTree

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mh_body import Body  # noqa: E402

DATA = sys.argv[1] if len(sys.argv) > 1 else "tools/mh_data"
OUT = sys.argv[2] if len(sys.argv) > 2 else "assets/textures/iluminacja"
R = int(sys.argv[3]) if len(sys.argv) > 3 else 4096
F = np.float32

# warstwy stroju: wyższy numer leży na wierzchu
SKIN, HOSE, SHOES, GAMB, BRIG, BELT, HAIR, EYES = 1, 2, 3, 4, 5, 6, 7, 8


def c255(*rgb):
    return np.array(rgb, F) / 255.0


# pigmenty iluminatorów (jak w shaders/illumination.gdshaderinc), w sRGB
INK = c255(34, 26, 16)
LEAD_WHITE = c255(240, 226, 192)
CINNABAR = c255(196, 52, 34)
MADDER = c255(132, 30, 40)
OCHRE = c255(212, 160, 70)
SIENNA = c255(156, 90, 44)
UMBER = c255(88, 58, 36)
VERDIGRIS = c255(60, 130, 100)
GREEN_EARTH = c255(112, 128, 70)
AZURITE = c255(140, 150, 160)
BRASS = c255(218, 172, 74)
TIN = c255(214, 214, 206)


# --- wypalanie położeń 3D do przestrzeni UV ----------------------------------------

def vertex_normals(co, faces, face_ids):
    n = np.zeros_like(co)
    for fi in face_ids:
        f = faces[fi]
        for k in range(1, len(f) - 1):
            a, b, c = co[f[0]], co[f[k]], co[f[k + 1]]
            fn = np.cross(b - a, c - a)
            for i in (f[0], f[k], f[k + 1]):
                n[i] += fn
    ln = np.linalg.norm(n, axis=1, keepdims=True)
    return n / np.maximum(ln, 1e-9)


def bake(body, face_ids):
    """Rasteryzuje ściany w przestrzeni UV: położenie 3D, normalna, numer ściany na piksel."""
    P = np.zeros((R, R, 3), F)
    N = np.zeros((R, R, 3), F)
    FI = np.full((R, R), -1, np.int32)
    nrm = vertex_normals(body.co, body.faces, face_ids)
    uv = np.array(body.uvs)
    for fi in face_ids:
        f = body.faces[fi]
        fu = body.face_uvs[fi]
        for k in range(1, len(f) - 1):
            tri = (0, k, k + 1)
            vi = [f[t] for t in tri]
            t2 = np.array([[uv[fu[t]][0] * R - 0.5, (1.0 - uv[fu[t]][1]) * R - 0.5] for t in tri])
            x0, y0 = np.floor(t2.min(0)).astype(int)
            x1, y1 = np.ceil(t2.max(0)).astype(int)
            x0, y0 = max(x0, 0), max(y0, 0)
            x1, y1 = min(x1, R - 1), min(y1, R - 1)
            if x1 < x0 or y1 < y0:
                continue
            xs, ys = np.meshgrid(np.arange(x0, x1 + 1, dtype=F), np.arange(y0, y1 + 1, dtype=F))
            (ax, ay), (bx, by), (cx, cy) = t2
            den = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
            if abs(den) < 1e-12:
                continue
            w0 = ((by - cy) * (xs - cx) + (cx - bx) * (ys - cy)) / den
            w1 = ((cy - ay) * (xs - cx) + (ax - cx) * (ys - cy)) / den
            w2 = 1.0 - w0 - w1
            ins = (w0 >= -1e-4) & (w1 >= -1e-4) & (w2 >= -1e-4)
            if not ins.any():
                continue
            w = np.stack([w0[ins], w1[ins], w2[ins]], 1).astype(F)
            yy = ys[ins].astype(int)
            xx = xs[ins].astype(int)
            P[yy, xx] = w @ body.co[vi].astype(F)
            N[yy, xx] = w @ nrm[vi].astype(F)
            FI[yy, xx] = fi
    N /= np.maximum(np.linalg.norm(N, axis=2, keepdims=True), 1e-6)
    return P, N, FI


def dilate(arrs, mask, px=24):
    """Wypełnia puste piksele wartościami najbliższych pomalowanych (bez szwów na mipmapach)."""
    d, (iy, ix) = ndimage.distance_transform_edt(~mask, return_indices=True)
    near = d <= px
    out = []
    for a in arrs:
        b = a.copy()
        b[near] = a[iy[near], ix[near]]
        out.append(b)
    return out


# --- szum w 3D ----------------------------------------------------------------------------

def _hash3(i, j, k):
    h = (i * 73856093) ^ (j * 19349663) ^ (k * 83492791)
    h = (h ^ (h >> 13)) * 1274126177
    h = h ^ (h >> 16)
    return (h & 0xFFFF).astype(F) / 65535.0


def vnoise(p):
    """Szum wartości w 3D; p: (..., 3) już przeskalowane."""
    fl = np.floor(p)
    i = fl.astype(np.int64)
    f = (p - fl).astype(F)
    f = f * f * (3 - 2 * f)
    out = 0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                h = _hash3(i[..., 0] + dx, i[..., 1] + dy, i[..., 2] + dz)
                wx = f[..., 0] if dx else 1 - f[..., 0]
                wy = f[..., 1] if dy else 1 - f[..., 1]
                wz = f[..., 2] if dz else 1 - f[..., 2]
                out = out + h * wx * wy * wz
    return out


def fbm(p, octaves=4):
    s = 0
    a = 0.5
    for _ in range(octaves):
        s = s + vnoise(p) * a
        p = p * 2.03 + 17.1
        a *= 0.5
    return s / (1 - 0.5 ** octaves)


def streaks(p, direction, along=6.0, across=160.0):
    """Pociągnięcia pędzla: szum rozciągnięty wzdłuż kierunku (jednostkowy wektor 3D)."""
    d = np.asarray(direction, F)
    t = (p @ d)[..., None] * d
    return vnoise((p - t) * across + t * along)


# --- rysowanie --------------------------------------------------------------------------

class Canvas:
    def __init__(self, P, mask):
        self.P = P
        self.img = np.zeros((R, R, 3), F)
        L = mask
        # metry na piksel: do wygładzania krawędzi linii zadanych w metrach
        gx = np.linalg.norm(np.diff(P, axis=1, append=P[:, -1:]), axis=2)
        gy = np.linalg.norm(np.diff(P, axis=0, append=P[-1:]), axis=2)
        s = np.minimum(gx, gy)
        med = np.median(s[L > 0][s[L > 0] > 0])
        self.mpp = np.where((s > 0) & (s < med * 6), s, med).astype(F)
        self.mpp = ndimage.median_filter(self.mpp, 5)

    def fill(self, mask, color):
        self.img[mask] = color

    def put(self, alpha, color, mask=None):
        a = np.clip(alpha, 0, 1).astype(F)
        if mask is not None:
            a = a * mask
        col = np.asarray(color, F)
        if col.ndim == 1:
            col = col[None, None, :]
        self.img += (col - self.img) * a[..., None]

    def band(self, d, width):
        """Krycie pasa |d| < width/2 (d i width w metrach), z wygładzoną krawędzią."""
        return np.clip((width * 0.5 - np.abs(d)) / self.mpp + 0.5, 0, 1)

    def inside(self, d):
        """Krycie obszaru d < 0 z wygładzoną krawędzią."""
        return np.clip(-d / self.mpp + 0.5, 0, 1)

    def iso(self, f, spacing, width, phase=0.0):
        """Linie stałej wartości pola f (w metrach) co 'spacing', grubości 'width' metrów."""
        g = np.stack(np.gradient(f), -1)
        gl = np.linalg.norm(g, axis=-1) / self.mpp
        gl = np.where((gl > 0.05) & (gl < 3.0), gl, 1.0)
        q = (f / spacing + phase) % 1.0
        d = np.minimum(q, 1 - q) * spacing / gl
        return self.band(d, width)


# --- pomocnicze: układy współrzędnych kończyn ------------------------------------------------

def limb_coords(P, a, b, ref):
    """Dla kończyny od stawu a do b: t (0..1 wzdłuż), kąt wokół osi, odległość od osi."""
    ax = b - a
    ln = np.linalg.norm(ax)
    ax = ax / ln
    rel = P - a
    t = (rel @ ax) / ln
    radial = rel - (rel @ ax)[..., None] * ax
    r = np.linalg.norm(radial, axis=-1)
    e1 = ref - (ref @ ax) * ax
    e1 /= np.linalg.norm(e1)
    e2 = np.cross(ax, e1)
    ang = np.arctan2(radial @ e2, radial @ e1)
    return t.astype(F), ang.astype(F), r.astype(F)


def smooth(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def mixc(a, b, t):
    """Mieszanie barw: a, b to obrazy (..., 3) albo barwy (3,), t to krycie (...)."""
    t = np.asarray(t, F)[..., None]
    return a + (b - a) * t


# --- barwy stronnictw -------------------------------------------------------------------------
# gdansk: zaciężny w służbie Gdańska: brygantyna w czerwonym suknie z cynowanymi nitami,
#         nogawice dwudzielne w barwach miasta (czerwień i biel), niebielona przeszywanica
# zakon:  czeski zaciężny w służbie zakonu: czarne sukno z mosiężnymi nitami, przeszywanica
#         z barwionego płótna, zgrzebne zielone nogawice z łatą na kolanie, krótka broda

FACTIONS = {
    "gdansk": dict(
        skin=c255(226, 176, 138), cheek=c255(214, 118, 96), lips=c255(178, 82, 70),
        hair=c255(110, 66, 34), beard=False,
        gamb=c255(232, 214, 172), gamb_seam=c255(146, 112, 70),
        brig=c255(188, 44, 30), brig_dark=c255(118, 24, 26), rivet=TIN, edge=c255(98, 56, 30), straps=3,
        hose_l=c255(176, 42, 32), hose_r=c255(230, 220, 192), patch=False,
        shoes=c255(92, 58, 34), iris=c255(84, 104, 120), belt=c255(112, 64, 34),
    ),
    "zakon": dict(
        skin=c255(204, 150, 112), cheek=c255(192, 108, 88), lips=c255(160, 78, 66),
        hair=c255(60, 44, 32), beard=True,
        gamb=c255(176, 156, 116), gamb_seam=c255(104, 80, 52),
        brig=c255(58, 54, 54), brig_dark=c255(28, 25, 26), rivet=BRASS, edge=c255(72, 46, 28), straps=2,
        hose_l=c255(100, 110, 64), hose_r=c255(100, 110, 64), patch=True,
        shoes=c255(72, 46, 28), iris=c255(92, 64, 40), belt=c255(84, 52, 30),
    ),
}


class Figure:
    """Malarz jednej postaci: wspólne pola (współrzędne ciała) i warstwy stroju."""

    def __init__(self, body):
        self.body = body
        self.lv = body.levels()
        g = body.garments()
        self.hair_f = body.hair_faces()
        self.eye_f = body.groups["helper-l-eye"] + body.groups["helper-r-eye"]
        faces = body.groups["body"] + self.hair_f + self.eye_f
        print("wypalanie UV", R)
        self.P, self.N, FI = bake(body, faces)
        self.mask = FI >= 0
        nf = len(body.faces)

        def member(fs):
            lut = np.zeros(nf + 1, bool)
            lut[fs] = True
            return lut[FI]

        self.inHose = member(g["hose"])
        self.inShoes = member(g["shoes"])
        self.inGamb = member(g["gambeson"])
        self.inBrig = member(g["brigandine"])
        self.inHair = member(self.hair_f)
        self.inEyes = member(self.eye_f)
        self.inBody = member(body.groups["body"])
        # kość dominująca każdej ściany (do rękawów, nogawic, palców)
        bones = list(body.weights.keys())
        self.bones = bones
        bidx = {b: i for i, b in enumerate(bones)}
        fb = np.full(nf + 1, -1, np.int32)
        for fi in faces:
            acc = {}
            for vi in body.faces[fi]:
                for b, w in body.weight_index.get(vi, {}).items():
                    acc[b] = acc.get(b, 0.0) + w
            if acc:
                fb[fi] = bidx[max(acc, key=acc.get)]
        self.bone = fb[FI]
        self.c = Canvas(self.P, self.mask)
        x, y, z = self.P[..., 0], self.P[..., 1], self.P[..., 2]
        self.x, self.y, self.z = x, y, z
        # tułów: kąt wokół pionowej osi (0 z przodu, dodatni ku lewemu bokowi postaci)
        self.th = np.arctan2(x, -(y - 0.01)).astype(F)
        self.rt = np.hypot(x, y - 0.01).astype(F)
        self.s = (self.th * np.maximum(self.rt, 0.05)).astype(F)  # łuk w metrach
        self.n1 = fbm(self.P * 9.0, 3)
        self.n2 = fbm(self.P * 60.0, 3)

    def is_bone(self, *names):
        ids = [self.bones.index(n) for n in names if n in self.bones]
        return np.isin(self.bone, ids)

    def J(self, bone, end="head"):
        return self.body.joint(bone, end).astype(F)

    def limb(self, a, b, ref=(0.0, -1.0, 0.0)):
        return limb_coords(self.P, self.J(a), self.J(a, "tail") if b is None else self.J(b), np.array(ref, F))

    # --- warstwy ---------------------------------------------------------------
    def paint(self, f):
        c = self.c
        img = self.skin(f)
        hose = self.hose(f)
        img = mixc(img, hose, self.inHose)
        img = mixc(img, self.shoes(f), self.inShoes)
        gamb, g_cov = self.gambeson(f)
        img = mixc(img, gamb, self.inGamb * g_cov)
        brig, b_cov = self.brigandine(f)
        img = mixc(img, brig, self.inBrig * b_cov)
        # kanał alfa: 1 wszystko, 0,5 bez brygantyny, 0 bez brygantyny i przeszywanicy
        a = np.ones((R, R), F)
        a = np.where(self.inBrig, 0.5 + 0.5 * b_cov, a)
        a = np.where(self.inGamb & ~self.inBrig, np.where(g_cov > 0.5, 1.0, 0.0), a)
        img = np.clip(img, 0, 1)
        # pergamin prześwituje: bardzo lekkie, wspólne ziarno farby
        img *= (0.97 + 0.06 * self.n2)[..., None]
        img, a = dilate([img, a], self.mask)
        return img, a

    # --- skóra, twarz, dłonie, włosy, oczy -----------------------------------------
    def skin(self, f):
        c, P, x, y, z = self.c, self.P, self.x, self.y, self.z
        ax = np.abs(x)
        img = np.empty((R, R, 3), F)
        img[:] = f["skin"]
        img *= (0.93 + 0.12 * self.n1)[..., None]
        face = self.inBody & (z > 0.69)
        front = face & (y < -0.1)
        # modelowanie: rumieńce, cień pod żuchwą i w oczodołach, ciemniejsze uszy
        cheek = np.exp(-((ax - 0.046) ** 2 + (y + 0.125) ** 2 + (z - 0.786) ** 2) / (2 * 0.014 ** 2))
        img = mixc(img, f["cheek"], 0.45 * cheek * face)
        under_jaw = face & (z < 0.725) & (y > -0.135)
        img = mixc(img, f["skin"] * 0.72, 0.6 * smooth(0.725, 0.70, z) * under_jaw)
        socket = np.exp(-((ax - 0.029) ** 2 + (z - 0.826) ** 2) / (2 * 0.011 ** 2))
        img = mixc(img, f["skin"] * 0.78, 0.4 * socket * front)
        nose_side = front & (x > 0.006) & (x < 0.022) & (z > 0.776) & (z < 0.832)
        img = mixc(img, f["skin"] * 0.82, 0.5 * nose_side * smooth(0.006, 0.012, x) * smooth(0.022, 0.014, x))
        # włosy na głowie (widać spod hełmu): linia włosów nisko z tyłu, wyżej na czole, bez uszu
        hy = y + 0.045
        hth = np.arctan2(x, -hy)
        hairline = 0.812 + 0.064 * np.cos(hth)
        ear = np.sqrt((ax - 0.074) ** 2 + (y + 0.035) ** 2 + (z - 0.80) ** 2)
        scalp = self.inBody & (z > hairline) & (ear > 0.03) & (z > 0.70)
        hair = self.paint_hair(f, img)
        sc = np.clip((z - hairline) / c.mpp + 0.5, 0, 1) * smooth(0.03, 0.036, ear) * self.inBody * (z > 0.70)
        img = mixc(img, hair, sc)
        img = mixc(img, INK, c.band(z - hairline, 0.0016) * self.inBody * (ear > 0.034) * (z > 0.72) * 0.7)
        if f["beard"]:
            img = self.paint_beard(f, img, hair, front | (face & (y < -0.02)))
        else:
            # zarost po goleniu: drobne kropki na żuchwie i nad wargą
            jaw = face & (y < -0.03) & (z < 0.776) & (z > 0.705) & ~((ax < 0.024) & (z > 0.752) & (z < 0.773))
            dots = (vnoise(P * 1400.0) > 0.72) * 0.22
            img = mixc(img, f["hair"] * 0.6, dots * jaw * smooth(0.776, 0.765, z))
        img = self.paint_face(f, img, front)
        img = self.paint_hands(f, img)
        # włosy na siatce włosów i oczy
        img = mixc(img, hair, self.inHair)
        img = self.paint_eyes(f, img)
        return img

    def paint_hair(self, f, base):
        c, P, x, y, z = self.c, self.P, self.x, self.y, self.z
        hth = np.arctan2(x, -(y + 0.045))
        col = np.empty((R, R, 3), F)
        col[:] = f["hair"]
        # pasma od ciemienia w dół: linie stałego kąta wokół osi głowy, z drganiem
        u = hth * 0.09 + 0.004 * fbm(P * 40.0, 2)
        lines = c.iso(u, 0.0042, 0.0011)
        lights = c.iso(u, 0.0042, 0.0014, phase=0.5) * (vnoise(P * 120.0) > 0.45)
        col = mixc(col, LEAD_WHITE * 0.55 + f["hair"] * 0.45, lights * 0.5)
        col = mixc(col, INK, lines * 0.75)
        col *= (0.9 + 0.2 * self.n1)[..., None]
        return col

    def paint_beard(self, f, img, hair, region):
        c, P, x, y, z = self.c, self.P, self.x, self.y, self.z
        ax = np.abs(x)
        # broda krótko przycięta: od bokobrodów pod uchem skosem policzka do kącików ust,
        # pod brodą aż do szyi; wąsy opadają po bokach ust, dolna warga zostaje odsłonięta
        wob = 0.0025 * (fbm(P * 160.0, 2) - 0.5)
        top = np.minimum(0.7625 + 0.75 * np.maximum(ax - 0.022, 0), 0.806) + wob
        bottom = 0.703 + 0.006 * smooth(0.0, 0.05, ax) + wob
        beard_d = np.maximum(z - top, bottom - z)
        mz = 0.7655 - 9.0 * x ** 2
        mous_d = np.maximum(np.maximum(z - (0.7775 - 0.1 * ax), mz + 0.0012 - 0.35 * np.maximum(ax - 0.012, 0) - z), ax - 0.03)
        lower_lip = np.maximum(np.maximum(z - mz, (0.7585 + 6 * x ** 2) - z), ax - 0.017)
        side = region & (y < -0.02)
        b = np.maximum(c.inside(beard_d), c.inside(mous_d) * (y < -0.12)) * side
        b = b * (1 - c.inside(lower_lip) * (y < -0.14))
        streak = streaks(P, (0, 0, 1), along=60.0, across=900.0)
        col = mixc(hair, INK, 0.35 * (streak > 0.6))
        col = mixc(col, LEAD_WHITE * 0.5 + hair * 0.5, 0.35 * (streak < 0.25))
        img = mixc(img, col, b)
        edge = np.maximum(c.band(np.minimum(beard_d, mous_d), 0.0011), 0) * side * (1 - c.inside(lower_lip))
        return mixc(img, INK, edge * 0.55)

    def paint_face(self, f, img, front):
        c, x, y, z = self.c, self.x, self.y, self.z
        ax = np.abs(x)
        # powieki: obwódka atramentu wokół otworu oka, grubsza u góry i w zewnętrznym kąciku
        for ec in (self.body.group_center("helper-l-eye"), self.body.group_center("helper-r-eye")):
            ec = ec.astype(F)
            er = float(np.mean(np.linalg.norm(self.body.co[sorted({i for fi in self.body.groups["helper-l-eye"] for i in self.body.faces[fi]})]
                                              - self.body.group_center("helper-l-eye"), axis=1)))
            d = np.linalg.norm(self.P - ec, axis=-1)
            side = (x - ec[0]) * np.sign(ec[0])
            upper = z > ec[2] - 0.001
            w = np.where(upper, 0.0022 + 0.0012 * smooth(0.0, 0.012, side), 0.0009)
            rim = c.band(d - er - 0.0008, w) * front * (d < er + 0.006)
            img = mixc(img, INK, rim * 0.95)
            # zagłębienie powieki nad okiem
            lid = c.band(d - er - 0.0055, 0.0009) * front * upper * (np.abs(x - ec[0]) < 0.012)
            img = mixc(img, f["skin"] * 0.6, lid * 0.6)
        # brwi: łuk nad okiem, gęsty przy nosie i cieńszy na zewnątrz
        dx = ax - 0.029
        bz = 0.8405 - 22.0 * (dx + 0.003) ** 2
        bw = 0.0042 - 0.07 * np.maximum(dx, 0)
        brow = c.band(z - bz, np.maximum(bw, 0.001)) * front * (dx > -0.019) * (dx < 0.021)
        img = mixc(img, f["hair"] * 0.55 + INK * 0.45, brow)
        # nos: jedna kreska wzdłuż grzbietu po lewej stronie i skrzydełka nozdrzy
        ridge = c.band(x - 0.0095 - 0.12 * np.maximum(0.795 - z, 0), 0.0011) * front * (z > 0.784) * (z < 0.815)
        img = mixc(img, c255(120, 72, 52), ridge * smooth(0.815, 0.80, z) * 0.7)
        nost = np.hypot(ax - 0.0105, (z - 0.7805) * 1.3)
        wing = c.band(nost - 0.0052, 0.0012) * front * (z < 0.7825) * (y < -0.15)
        img = mixc(img, INK, wing * 0.85)
        img = mixc(img, c255(110, 60, 46), c.band(nost - 0.0015, 0.002) * front * (y < -0.155) * 0.7)
        # usta: kreska z kącikami lekko w dół, wargi kraplakiem
        mz = 0.7655 - 9.0 * x ** 2
        mouth = c.band(z - mz, 0.0014 * (1 - smooth(0.016, 0.024, ax)) + 0.0004) * front * (ax < 0.025) * (y < -0.14)
        # wargi: górna z łukiem Kupidyna, dolna pełniejsza, obie zwężają się ku kącikom
        k = np.clip(1 - (ax / 0.022) ** 2, 0, 1)
        bow = 0.0012 * np.exp(-((ax - 0.0045) / 0.003) ** 2)
        up_lip = c.inside(z - (mz + 0.0055 * k + bow)) * c.inside(mz - z) * (k > 0) * front * (y < -0.14)
        lo_lip = c.inside((mz - 0.0075 * np.clip(1 - (ax / 0.019) ** 2, 0, 1)) - z) * c.inside(z - mz) * front * (y < -0.14)
        img = mixc(img, f["lips"], 0.45 * up_lip)
        img = mixc(img, f["lips"] * 0.85 + LEAD_WHITE * 0.15, 0.32 * lo_lip)
        img = mixc(img, INK, mouth * 0.9)
        # dołek pod wargą
        img = mixc(img, f["skin"] * 0.75, c.band(z - 0.7515 + 10 * x ** 2, 0.0012) * front * (ax < 0.01) * 0.5)
        return img

    def paint_hands(self, f, img):
        c = self.c
        for side in ("l", "r"):
            for finger in ("thumb", "index", "middle", "ring", "pinky"):
                tip = f"{finger}_03_{side}"
                t, ang, r = self.limb(tip, None)
                on = self.is_bone(tip) & self.inBody
                # paznokieć: owal na końcu ostatniego członu, po stronie grzbietu dłoni
                nz = self.N[..., 2]
                nail = on & (t > 0.45) & (nz > 0.25)
                img = mixc(img, f["skin"] * 0.85 + LEAD_WHITE * 0.15, nail * 0.8)
                img = mixc(img, c255(130, 80, 60), c.band(t - 0.45, 0.0008) * on * (nz > 0.25) * 0.8)
                for seg in ("02", "03"):
                    b = f"{finger}_{seg}_{side}"
                    tt, _, _ = self.limb(b, None)
                    crease = c.band(tt * np.linalg.norm(self.J(b, "tail") - self.J(b)), 0.0009) * self.is_bone(b, f"{finger}_{'01' if seg == '02' else '02'}_{side}")
                    img = mixc(img, c255(140, 84, 64), crease * 0.7)
        return img

    def paint_eyes(self, f, img):
        c = self.c
        for g in ("helper-l-eye", "helper-r-eye"):
            ec = self.body.group_center(g).astype(F)
            v = self.P - ec
            v /= np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-6)
            fwd = np.array([0.08 * np.sign(ec[0]), -1.0, -0.05], F)
            fwd /= np.linalg.norm(fwd)
            a = np.arccos(np.clip(v @ fwd, -1, 1))
            on = self.inEyes & ((self.x > 0) == (ec[0] > 0))
            col = np.empty((R, R, 3), F)
            col[:] = LEAD_WHITE * 0.95
            col = mixc(col, f["iris"], a < 0.48)
            col = mixc(col, INK, (a < 0.2) | (np.abs(a - 0.48) < 0.06))
            img = mixc(img, col, on)
        return img

    # --- nogawice i trzewiki ---------------------------------------------------------
    def leg(self, side):
        """Współrzędne nogi: t wzdłuż uda (0..1) i łydki (1..2), kąt (0 z przodu), promień."""
        t1, a1, r1 = self.limb(f"thigh_{side}", f"calf_{side}")
        t2, a2, r2 = self.limb(f"calf_{side}", f"foot_{side}")
        calf = self.is_bone(f"calf_{side}", f"foot_{side}", f"ball_{side}")
        return np.where(calf, t2 + 1, t1), np.where(calf, a2, a1), np.where(calf, r2, r1)

    def hose(self, f):
        c, P, z = self.c, self.P, self.z
        img = np.empty((R, R, 3), F)
        img[:] = np.where((self.x > 0)[..., None], f["hose_l"], f["hose_r"])
        for side in ("l", "r"):
            on = (self.x > 0) if side == "l" else (self.x <= 0)
            t, ang, r = self.leg(side)
            axis = self.J(f"calf_{side}", "tail") - self.J(f"thigh_{side}")
            axis /= np.linalg.norm(axis)
            # wełna kładziona pociągnięciami wzdłuż nogi, jaśniej na przodzie goleni i uda
            st = streaks(P, axis, along=8.0, across=300.0)
            shade = 0.86 + 0.1 * np.cos(ang) + 0.1 * (st - 0.5)
            img = np.where(on[..., None], img * shade[..., None], img)
            # szew z tyłu nogawicy, ściegiem
            back = (np.pi - np.abs(ang)) * np.maximum(r, 0.03)
            stitch = (((t * 0.45) / 0.006) % 1.0) < 0.6
            img = mixc(img, INK, c.band(back, 0.0013) * on * 0.8)
            img = mixc(img, LEAD_WHITE * 0.6, c.band(back - 0.003, 0.001) * stitch * on * 0.5)
            # kolano: rzepka jaśniejsza z łukiem pod spodem, fałdy w zgięciu z tyłu
            kz = self.J(f"calf_{side}")[2]
            front_k = on & (np.cos(ang) > 0.3)
            cap = np.exp(-(((z - kz - 0.01) / 0.03) ** 2) - (ang / 0.6) ** 2)
            img = mixc(img, LEAD_WHITE, 0.18 * cap * on)
            img = mixc(img, INK, c.band(np.hypot((z - kz + 0.005) * 1.0, ang * 0.05) - 0.03, 0.0012) * front_k * (z < kz) * 0.5)
            folds = c.iso(z - kz + 0.004 * np.sin(ang * 5), 0.013, 0.0011) * on * (np.cos(ang) < -0.4) * (np.abs(z - kz) < 0.03)
            img = mixc(img, INK, folds * 0.6)
            # nad trzewikiem nogawica marszczy się w poprzek
            az = self.lv["ankle"] + 0.07
            wr = c.iso(z + 0.003 * np.sin(ang * 3 + 1.7 * (side == "l")), 0.011, 0.0011) * on * (z > az) * (z < az + 0.05)
            img = mixc(img, INK, wr * 0.45 * smooth(az + 0.05, az, z))
            if f["patch"] and side == "l":
                # łata z innego sukna na kolanie, przyszyta grubym ściegiem
                pu = ang * 0.06
                pz = z - kz - 0.012
                inside = (np.abs(pu) < 0.03) & (np.abs(pz) < 0.032) & on
                img = mixc(img, c255(134, 92, 54) * (0.9 + 0.15 * self.n2[..., None]), inside)
                edge = np.maximum(np.abs(pu) - 0.03, np.abs(pz) - 0.032)
                img = mixc(img, INK, c.band(edge, 0.0012) * on * 0.9)
                dashes = ((np.arctan2(pz, pu) * 7.0) % 1.0) < 0.5
                img = mixc(img, LEAD_WHITE * 0.8, c.band(edge + 0.004, 0.0012) * dashes * on * 0.8)
        return img

    def shoes(self, f):
        c, P, z = self.c, self.P, self.z
        img = np.empty((R, R, 3), F)
        img[:] = f["shoes"]
        img *= (0.85 + 0.25 * self.n1)[..., None]
        g = self.lv["ground"]
        for side in ("l", "r"):
            on = (self.x > 0) if side == "l" else (self.x <= 0)
            t, ang, r = self.limb(f"foot_{side}", f"ball_{side}", ref=(0, 0, 1))
            # połysk skóry na nosku i podbiciu
            top = np.cos(ang)
            img = mixc(img, LEAD_WHITE * 0.5 + f["shoes"] * 0.5, 0.28 * smooth(0.5, 0.95, top) * on * (z > g + 0.03))
            # szew na podbiciu, ściegiem
            seam = c.band(ang * np.maximum(r, 0.02), 0.0012) * on * (t > 0.1)
            img = mixc(img, INK, seam * 0.8)
            # rzemień z klamrą wokół kostki, klamra po zewnętrznej stronie
            az = self.lv["ankle"] + 0.035
            strap = c.band(z - az, 0.011) * on
            img = mixc(img, f["shoes"] * 0.6, strap)
            img = mixc(img, INK, (c.band(z - az - 0.0055, 0.0011) + c.band(z - az + 0.0055, 0.0011)) * on)
            out = (self.x - self.J(f"foot_{side}")[0]) * (1 if side == "l" else -1)
            fy = self.y - self.J(f"foot_{side}")[1]
            buck = np.maximum(np.abs(fy) - 0.012, np.abs(z - az) - 0.009)
            bmask = on & (out > 0.01)
            img = mixc(img, BRASS, c.inside(buck) * bmask)
            img = mixc(img, INK, (c.band(buck, 0.0013) + c.band(buck + 0.005, 0.001)) * bmask)
        # podeszwa i obcas
        img = mixc(img, UMBER * 0.6, c.inside(z - g - 0.016) * 1.0)
        img = mixc(img, INK, c.band(z - g - 0.016, 0.0016))
        # cholewka: brzeg siatki trzewika
        top_z = self.lv["ankle"] + 0.07
        img = mixc(img, INK, c.band(z - top_z + 0.004, 0.0016))
        return img

    # --- przeszywanica -----------------------------------------------------------------
    def quilt(self, img, f, u, spacing, along, on, seam_w=0.0012):
        """Pikowanie: kanały wypchane wełną (jaśniejszy środek) i szwy ściegiem."""
        c = self.c
        q = (u / spacing) % 1.0
        tube = np.sin(np.pi * q)
        img = img * np.where(on, 0.8 + 0.22 * tube, 1.0)[..., None]
        seam = c.iso(u, spacing, seam_w) * on
        img = mixc(img, f["gamb_seam"], seam)
        dash = ((along / 0.007) % 1.0) < 0.55
        img = mixc(img, INK, c.iso(u, spacing, seam_w * 0.6) * dash * on * 0.8)
        return img

    def gambeson(self, f):
        c, P, x, y, z = self.c, self.P, self.x, self.y, self.z
        img = np.empty((R, R, 3), F)
        img[:] = f["gamb"]
        img *= (0.94 + 0.1 * self.n1)[..., None]
        on = self.inGamb
        lv = self.lv
        sleeve = np.zeros((R, R), bool)
        for side in ("l", "r"):
            sh = self.J(f"upperarm_{side}")
            t1, a1, r1 = self.limb(f"upperarm_{side}", f"lowerarm_{side}")
            t2, a2, r2 = self.limb(f"lowerarm_{side}", f"hand_{side}")
            low = self.is_bone(f"lowerarm_{side}", f"hand_{side}")
            ln1 = np.linalg.norm(self.J(f"lowerarm_{side}") - sh)
            ln2 = np.linalg.norm(self.J(f"hand_{side}") - self.J(f"lowerarm_{side}"))
            along = np.where(low, ln1 + t2 * ln2, t1 * ln1)
            ang = np.where(low, a2, a1)
            # rękaw: od wszycia przy barku (t > -0,05) aż do mankietu
            arm_bones = self.is_bone(f"upperarm_{side}", f"lowerarm_{side}", f"hand_{side}", f"clavicle_{side}")
            arm = on & ((x > 0) == (side == "l")) & (np.abs(x) > 0.12) & (along > 0.0 - 0.02) & arm_bones & (z > 0.2)
            sleeve |= arm
            u = ang * 0.045
            img = self.quilt(img, f, u, 0.024, along, arm)
            # wszycie rękawa i mankiet
            img = mixc(img, INK, c.band(along + 0.02, 0.0022) * on * (np.abs(x) > 0.11) * ((x > 0) == (side == "l")))
            cuff = arm & (along > ln1 + ln2 - 0.035)
            img = mixc(img, f["gamb"] * 0.82, cuff * 1.0)
            img = mixc(img, INK, c.band(along - (ln1 + ln2 - 0.035), 0.0018) * arm)
            # fałdy w zgięciu łokcia
            elbow = arm & (np.abs(along - ln1) < 0.06) & (np.cos(ang - np.pi * 0.5 * (1 if side == "l" else -1)) > -2)
            fold = c.iso(along + 0.01 * np.sin(ang * 2.0), 0.018, 0.0013) * elbow * smooth(0.06, 0.02, np.abs(along - ln1))
            img = mixc(img, f["gamb_seam"] * 0.7, fold * 0.8)
        body = on & ~sleeve
        # tułów i poły: pionowe kanały wokół ciała
        img = self.quilt(img, f, self.s, 0.032, z, body)
        # kołnierz stojący: poziome przeszycia przy szyi
        collar = body & (z > 0.6) & (np.abs(self.th) < 2.2) | (body & (z > 0.635))
        img = mixc(img, f["gamb"] * 0.95, collar * 1.0)
        img = mixc(img, f["gamb_seam"], c.iso(z, 0.008, 0.0011) * collar)
        img = mixc(img, INK, c.band(z - 0.6, 0.0018) * body * (np.abs(self.th) < 2.2) * (z < 0.64))
        # poły: fałdy w dół i obrąbek u dołu, falisty
        hem = lv["mid_thigh"] + 0.04 + 0.006 * np.sin(self.th * 5.0)
        skirt = body & (z < lv["waist"] - 0.08)
        st = streaks(P, (0, 0, 1), along=5.0, across=70.0)
        img = mixc(img, f["gamb_seam"] * 0.8, skirt * 0.35 * smooth(0.55, 0.8, st))
        img = mixc(img, f["gamb"] * 0.8, skirt * (z < hem + 0.012))
        img = mixc(img, INK, c.band(z - hem - 0.012, 0.0012) * skirt)
        img = mixc(img, INK, c.band(z - hem, 0.0024) * skirt)
        # czysty brzeg kołnierza (siatka kończy się tu ząbkami, wyżej widać szyję)
        top = 0.652 - 0.022 * np.maximum(np.cos(self.th), 0) ** 2
        img = mixc(img, INK, c.band(z - top + 0.0012, 0.0024) * body)
        cov = np.where(on & ~sleeve & (z < lv["waist"]), c.inside(hem - z), 1.0)
        cov = np.where(on & ~sleeve & (z > 0.55), c.inside(z - top), cov)
        return img, cov

    # --- brygantyna ---------------------------------------------------------------------
    def rivet(self, img, d, ox, oz, color, r=0.0045):
        """Główka nitu: krążek metalu z blaskiem, obwódka atramentu, cień pod spodem."""
        c = self.c
        sh = np.hypot(ox, oz + 0.0022)
        img = mixc(img, INK * 0.5 + img * 0.5, c.inside(sh - r * 1.05) * 0.6)
        img = mixc(img, color, c.inside(d - r))
        hl = np.hypot(ox + r * 0.35, oz - r * 0.35)
        img = mixc(img, LEAD_WHITE, c.inside(hl - r * 0.35) * 0.85)
        img = mixc(img, INK, c.band(d - r, 0.0011))
        return img

    def brigandine(self, f):
        c, P, x, y, z = self.c, self.P, self.x, self.y, self.z
        s, th = self.s, self.th
        lv = self.lv
        img = np.empty((R, R, 3), F)
        img[:] = f["brig"]
        # sukno: miękkie przejścia barwy, ciemniej po bokach i pod pachami
        img = mixc(img, f["brig_dark"], 0.35 * smooth(0.6, 1.0, self.n1) + 0.35 * smooth(1.0, 1.9, np.abs(th)) * smooth(0.6, 0.45, z))
        on = self.inBrig
        # czyste brzegi: dekolt, pachy, dolny brzeg (resztę siatki zasłania przeszywanica)
        neck = 0.628 - 0.032 * np.maximum(np.cos(th), 0) ** 2 - z
        arm_d = []
        for side in ("l", "r"):
            ac = self.J(f"upperarm_{side}") + np.array([0.0, 0.0, -0.035], F)
            ac[0] *= 0.92
            d = np.sqrt(((P - ac) * np.array([1.0, 1.0, 0.8], F)) ** 2 @ np.ones(3, F)) - 0.088
            arm_d.append(d)
        armhole = np.minimum(arm_d[0], arm_d[1])
        hem = z - (lv["waist"] - 0.086)
        edge = np.minimum(np.minimum(neck, armhole), hem)  # >0 wewnątrz
        cov = c.inside(-edge)
        # płytki: na piersi i plecach trójki nitów w kratce, niżej poziome lamy z rzędem nitów
        chest = z > 0.33
        cs, cz = 0.05, 0.052
        gi = np.floor(s / cs)
        gz = np.floor((z - 0.33) / cz)
        ls = s - (gi + 0.5) * cs
        lz = (z - 0.33) - (gz + 0.5) * cz
        best = np.full((R, R), 9.0, F)
        box = np.zeros((R, R), F)
        boz = np.zeros((R, R), F)
        for ox, oz in ((-0.009, 0.006), (0.009, 0.006), (0.0, -0.008)):
            dx, dz = ls - ox, lz - oz
            d = np.hypot(dx, dz)
            m = d < best
            best = np.where(m, d, best)
            box = np.where(m, dx, box)
            boz = np.where(m, dz, boz)
        lame = 0.046
        lk = np.floor((z - 0.33) / lame)
        lzz = (z - 0.33) - (lk + 0.62) * lame
        lss = s - (np.floor(s / 0.03) + 0.5) * 0.03
        dl = np.hypot(lss, lzz)
        rd = np.where(chest, best, dl)
        rx = np.where(chest, box, lss)
        rz = np.where(chest, boz, lzz)
        # pod suknem płytki: lekkie przegięcia materiału wzdłuż ich krawędzi
        img = mixc(img, f["brig_dark"], c.iso(z - 0.33, lame, 0.0016) * ~chest * 0.75)
        img = mixc(img, f["brig_dark"], c.iso(z - 0.33, cz, 0.001, phase=0.0) * chest * 0.35)
        img = mixc(img, f["brig_dark"], c.iso(s, cs, 0.001, phase=0.5) * chest * 0.3)
        # lekki blask sukna na barkach i piersi
        hatch = c.iso(x * 0.7 + z, 0.0045, 0.0009) * smooth(0.45, 0.6, z) * (np.cos(th) > 0.2)
        img = mixc(img, LEAD_WHITE * 0.4 + f["brig"] * 0.6, hatch * 0.5)
        front_gap = np.abs(s - 0.004)
        img = self.rivet(img, rd + (front_gap < 0.02) * 1.0, rx, rz, f["rivet"])
        # rozcięcie z przodu: zakładka lewej poły, rząd drobnych nitów wzdłuż brzegu
        img = mixc(img, INK, c.band(s - 0.004, 0.0018) * (np.cos(th) > 0))
        img = mixc(img, f["brig_dark"], c.band(s + 0.002, 0.006) * (np.cos(th) > 0) * 0.5)
        ez = z - (np.floor(z / 0.018) + 0.5) * 0.018
        img = self.rivet(img, np.hypot(s - 0.013, ez), s - 0.013, ez, f["rivet"], r=0.0028)
        # rzemienie z klamrami spinające poły
        zs = [0.52, 0.41, 0.30][: f["straps"]] if f["straps"] == 3 else [0.48, 0.33]
        for zz in zs:
            sd = np.maximum(np.abs(s + 0.005) - 0.045, np.abs(z - zz) - 0.011)
            fr = np.cos(th) > 0
            img = mixc(img, f["edge"] * (0.9 + 0.2 * self.n2[..., None]), c.inside(sd) * fr)
            img = mixc(img, INK, c.band(sd, 0.0013) * fr)
            bd = np.maximum(np.abs(s + 0.04) - 0.011, np.abs(z - zz) - 0.016)
            img = mixc(img, BRASS, c.inside(bd) * fr)
            img = mixc(img, f["edge"] * 0.8, c.inside(bd + 0.0045) * fr)
            img = mixc(img, INK, (c.band(bd, 0.0013) + c.band(bd + 0.0045, 0.0011)) * fr)
            img = mixc(img, BRASS * 0.85, c.band(s + 0.04, 0.0016) * (np.abs(z - zz) < 0.012) * fr)
            img = mixc(img, LEAD_WHITE, c.band(bd + 0.0012, 0.0008) * fr * (z > zz) * 0.8)
        # obszycie brzegów skórą, z atramentową krawędzią
        bind = c.inside(edge - 0.011)
        img = mixc(img, f["edge"] * (0.9 + 0.2 * self.n1[..., None]), bind * on)
        img = mixc(img, INK, (c.band(edge, 0.0024) + c.band(edge - 0.011, 0.0012)) * on)
        return img, cov


def paint_belt(f, w=2048, h=256, circ=1.3):
    """Pas: pasek o własnym UV (u wokół bioder, przód w u = 0,5; v w poprzek, lico 0,25..0,75)."""
    class Strip:  # namiastka płótna: stałe metry na piksel
        pass
    u = (np.arange(w, dtype=F) + 0.5) / w
    v = (np.arange(h, dtype=F) + 0.5) / h
    U, Vv = np.meshgrid(u, v)
    X = (U - 0.5) * circ               # metry wzdłuż pasa, 0 na klamrze
    Y = (Vv - 0.5) / 0.25 * 0.019      # metry w poprzek lica (0,038 m), 0 w osi
    mpp = np.full((h, w), max(circ / w, 0.038 / (h * 0.5)), F)
    cv = Canvas.__new__(Canvas)
    cv.mpp = mpp
    P3 = np.stack([X, Y, np.zeros_like(X)], -1)
    img = np.empty((h, w, 3), F)
    img[:] = f["belt"]
    img *= (0.88 + 0.22 * fbm(P3 * 40.0, 3))[..., None]
    half = 0.019
    face = np.abs(Y) < half
    img = np.where(face[..., None], img, img * 0.6)
    # krawędzie lica i przeszycia wzdłuż nich
    img = mixc(img, INK, cv.band(np.abs(Y) - half, 0.0018))
    dash = ((X / 0.006) % 1.0) < 0.55
    img = mixc(img, LEAD_WHITE * 0.7 + f["belt"] * 0.3, cv.band(np.abs(Y) - half + 0.0045, 0.001) * dash * 0.8)
    # mosiężne okucia co 6 cm, z dala od klamry
    sx = X - (np.floor(X / 0.06) + 0.5) * 0.06
    d = np.hypot(sx, Y)
    away = np.abs(X) > 0.08
    img = mixc(img, INK * 0.4 + img * 0.6, cv.inside(np.hypot(sx, Y + 0.0018) - 0.0055) * away * 0.7)
    img = mixc(img, BRASS, cv.inside(d - 0.005) * away)
    img = mixc(img, LEAD_WHITE, cv.inside(np.hypot(sx + 0.0017, Y - 0.0017) - 0.0017) * away * 0.9)
    img = mixc(img, INK, cv.band(d - 0.005, 0.0011) * away)
    # klamra: mosiężna rama w kształcie D z kolcem, koniec pasa z okuciem po lewej
    bd = np.maximum(np.abs(X + 0.004) - 0.02, np.abs(Y) - 0.0235)
    img = mixc(img, BRASS, cv.inside(bd) * (1 - cv.inside(bd + 0.0055)))
    img = mixc(img, INK, (cv.band(bd, 0.0014) + cv.band(bd + 0.0055, 0.0012)))
    img = mixc(img, LEAD_WHITE, cv.band(bd + 0.0015, 0.0009) * (Y > 0) * 0.7)
    tongue = np.maximum(np.abs(Y) - 0.0018, np.abs(X + 0.004) - 0.02)
    img = mixc(img, BRASS * 0.9, cv.inside(tongue))
    img = mixc(img, INK, cv.band(tongue, 0.0009))
    for hx in (0.035, 0.05, 0.065):
        img = mixc(img, INK, cv.inside(np.hypot(X - hx, Y) - 0.0022))
    chape = np.maximum(np.abs(X + 0.07) - 0.022, np.abs(Y) - 0.0175)
    img = mixc(img, BRASS, cv.inside(chape))
    img = mixc(img, INK, cv.band(chape, 0.0013) + cv.band(X + 0.05, 0.0009) * (np.abs(Y) < 0.0175))
    a = np.ones((h, w), F)
    return img, a


def save(img, a, path):
    rgba = np.concatenate([img, a[..., None]], -1)
    im = Image.fromarray((np.clip(rgba, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA")
    im.save(path, "WEBP", quality=90, method=6)
    print("zapisano", path, os.path.getsize(path) // 1024, "KB")


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    fig = Figure(Body(DATA))
    only = sys.argv[4].split(",") if len(sys.argv) > 4 else list(FACTIONS)
    for name in only:
        print("malowanie", name)
        img, a = fig.paint(FACTIONS[name])
        save(img, a, os.path.join(OUT, f"postac_{name}.webp"))
        img, a = paint_belt(FACTIONS[name])
        save(img, a, os.path.join(OUT, f"pas_{name}.webp"))
