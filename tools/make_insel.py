#!/usr/bin/env python3
"""Erzeugt client/level/insel.txt nach der Konzeptkarte "Insel".

Aufruf: python tools/make_insel.py [--konzept] [Vorschau.png]      (braucht numpy, für die Vorschau Pillow)

Mit --konzept entsteht insel_konzept.txt: dieselbe Insel mit weichem Gelände, Fahrweg auf den Vulkan und
Palmen an der Küste. Ziele, Gebäude und Startplätze sind gleich, damit sich beide vergleichen lassen.

Alle Orte stehen in Pixeln der Draufsicht (linkes Teilbild, 35..637 / 99..698); `W()` rechnet sie in
Meter um. CELL_M ist der Maßstab: Meter je Rasterfeld der Vorlage (32 x 32 Felder).
Die Insel liegt diagonal im Meer: im Südwesten der Vulkan, im Nordosten das Hochplateau.
"""
import math
import os
import random
import sys

import numpy as np

from schutz import carrier_tower, hall, lamps, slices

CONCEPT = "--konzept" in sys.argv
CELL_M = 20.0
SIZE = 32 * CELL_M
HALF = SIZE / 2
SOUTH = 420.0         # Hinter dem Träger reicht das Meer weiter als auf den anderen Seiten (HALF).
GRID = 3.0            # Abstand der Höhenpunkte
PAINT = 1.0 if CONCEPT else 1.5     # Kantenlänge eines Farbfelds
SHORE = 0.4           # Höhe an der Wasserlinie (Wasserspiegel 0)
LAND = 3.0            # flaches Land hinter dem Strand
SEA = -4.5            # Meeresgrund weiter draußen
S = SIZE / 602.0      # Meter je Pixel
rnd = random.Random(1945)


def W(px, py):
    return (px - 35) * S - HALF, (py - 99) / 599 * SIZE - HALF


def line(*pts):
    return [W(*p) for p in pts]


# ------------------------------------------------------------------ Umrisse und Linien der Vorlage
COAST = line((137, 489), (150, 449), (157, 399), (170, 334), (185, 299), (210, 284), (245, 264), (265, 239), (295, 204),
             (335, 179), (385, 159), (405, 129), (420, 114), (460, 109), (495, 129), (510, 154), (535, 189), (565, 224),
             (590, 264), (610, 309), (620, 379), (615, 409), (595, 439), (555, 464), (515, 474), (460, 479), (415, 486),
             (375, 509), (335, 534), (285, 569), (235, 594), (200, 609), (170, 639), (145, 659), (110, 674), (75, 664),
             (55, 629), (65, 594), (100, 574), (125, 529), (137, 489))
# Dunkler Lavasand der Landestrände im Südosten
BLACK_BEACH = line((150, 650), (200, 609), (235, 594), (285, 569), (335, 534), (375, 509), (415, 486), (460, 479), (515, 474))
ROCKS = [(90, 179, 13, 7.0), (80, 215, 9, 4.5), (85, 329, 10, 5.0), (592, 194, 9, 4.5)]   # Felsen im Meer: Ort, Radius px, Höhe
VOLCANO = (108, 628)
QUARRY = (448, 414)

# Fahrweg auf den Vulkan: steigt vom Fuß im Nordosten um die Ostseite an und endet in der Südöffnung des Sandsackrings.
VOLCANO_PATH = [(VOLCANO[0] + r * math.cos(math.radians(a)), VOLCANO[1] + r * math.sin(math.radians(a)))
                for r, a in [(57 - 41 * i / 20, -52 + 142 * i / 20) for i in range(21)]] + [(108, 638)]
ROADS = [
    line((150, 556), (185, 528), (225, 505), (255, 491), (300, 470), (322, 430), (345, 372), (380, 345), (405, 322), (425, 292),
         (415, 262), (430, 225), (452, 196)),
    line((150, 556), *VOLCANO_PATH) if CONCEPT else line((150, 556), (140, 590), (128, 606)),      # Aufstieg zum Vulkan
    line((345, 372), (390, 396), (420, 410), (448, 414), (500, 398), (540, 352), (560, 300), (532, 242), (482, 205)),
    line((225, 505), (200, 432), (205, 362), (240, 302), (300, 252), (360, 232), (415, 262)),
    line((255, 491), (300, 540), (318, 548)),                                  # zum Strand
    line((425, 292), (462, 296), (500, 300), (535, 300), (560, 300)),          # nach Motoyama
]
if CONCEPT:     # Kurven statt Knicke: Ecken zweimal abschneiden, die Enden bleiben
    for _ in range(2):
        ROADS = [[r[0]] + [(a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t) for a, b in zip(r, r[1:]) for t in (0.25, 0.75)] + [r[-1]] for r in ROADS]
TRENCHES = [
    line((305, 206), (322, 250), (335, 300), (352, 330)),
    line((262, 330), (255, 380), (270, 420), (300, 448), (345, 452)),
    line((420, 199), (436, 250), (470, 300), (492, 330), (560, 338)),
    line((470, 205), (515, 222), (545, 252)),
]
CRATERS = [(*W(px, py), r) for px, py, r in [(312, 341, 7), (450, 351, 7), (310, 284, 6), (220, 400, 6), (552, 266, 6), (370, 450, 5), (200, 560, 4),
                                                (240, 560, 4), (300, 535, 5), (345, 505, 4), (390, 470, 5), (280, 410, 5), (490, 350, 5),
                                                (540, 220, 5), (360, 190, 4), (200, 330, 5), (160, 610, 4)]]
# Rollbahnen als Strecken mit Breite in Metern; Höhe des Flugfelds
AIRFIELDS = [
    (6.5, [((195, 524), (320, 454), 12), ((235, 434), (222, 534), 11), ((205, 470), (228, 470), 22),
           ((166, 470), (204, 470), 50)]),      # Vorfeld unter der Halle: Dach und Wände brauchen ebenen Boden
    (10.0, [((282, 399), (390, 344), 12), ((285, 374), (405, 374), 10)]),
]
DIRT_FIELD = ((335, 225), (470, 262), 18)    # Reservefeld E: Graspiste

# ------------------------------------------------------------------ Gelände
n = int(SIZE / GRID) + 1
axis = np.arange(n) * GRID - HALF
X, Z = np.meshgrid(axis, axis)


def dist(px, pz, pts):
    best = np.full(np.shape(px), 1e9)
    for (ax, az), (bx, bz) in zip(pts, pts[1:]):
        dx, dz = bx - ax, bz - az
        t = np.clip(((px - ax) * dx + (pz - az) * dz) / (dx * dx + dz * dz), 0, 1)
        best = np.minimum(best, np.hypot(px - ax - t * dx, pz - az - t * dz))
    return best


def inside(px, pz, poly):
    """Punkt-in-Polygon nach der Strahlregel."""
    px, pz = np.asarray(px, float), np.asarray(pz, float)
    hit = np.zeros(np.shape(px), bool)
    for (ax, az), (bx, bz) in zip(poly, poly[1:]):
        cross = (az > pz) != (bz > pz)
        with np.errstate(divide="ignore", invalid="ignore"):
            xs = ax + (pz - az) * (bx - ax) / (bz - az)
        hit ^= cross & (px < xs)
    return hit


def coast_gap(px, pz):
    """Abstand zur Küste in Metern; an Land positiv, im Meer negativ."""
    d = dist(px, pz, COAST)
    return np.where(inside(px, pz, COAST), d, -d)


def strip_gap(px, pz, strip):
    (a, b, width) = strip
    return dist(px, pz, [W(*a), W(*b)]) - width / 2


def smooth(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def terrace(h, step=1.6):
    """Flache Stufen mit kurzer Böschung wie in der Vorlage."""
    k = np.floor(h / step)
    return (k + smooth(0.55, 1.0, h / step - k)) * step


noise = np.random.default_rng(23).random((n, n))
for _ in range(14):
    noise = (noise + np.roll(noise, 1, 0) + np.roll(noise, -1, 0) + np.roll(noise, 1, 1) + np.roll(noise, -1, 1)) / 5
noise = (noise - noise.mean()) / noise.std() * 0.18

sd = coast_gap(X, Z)
# Strand und Meeresgrund
H = np.where(sd >= 0, SHORE + (LAND - SHORE) * smooth(0, 14, sd), SHORE - 0.6 + (SEA - SHORE + 0.6) * smooth(0, 30, -sd))
# Das Plateau steigt von Südwest nach Nordost und fällt an der Küste in Terrassen ab.
(ax0, az0), (ax1, az1) = W(190, 520), W(450, 180)
u = np.clip(((X - ax0) * (ax1 - ax0) + (Z - az0) * (az1 - az0)) / ((ax1 - ax0) ** 2 + (az1 - az0) ** 2), 0, 1)
hx, hz = W(455, 175)
rise = 10.0 * u + 4.0 * np.clip(1 - np.hypot(X - hx, Z - hz) / (70 * S), 0, 1)    # Kuppe am roten Hauptquartier
rise = rise * smooth(4, 34, sd)
if CONCEPT:     # sanfte Kuppen und Mulden statt Terrassen
    rise = rise + (0.9 * np.sin(X / 23 + 1.3) * np.sin(Z / 19) + 0.5 * np.sin(X / 11 - Z / 13)) * smooth(8, 40, sd)
else:
    rise = terrace(rise, 2.0)
H = H + np.where(sd > 0, rise + noise, 0)

# Steinbruch: Grube mit Felsgrat ringsum, offen an den Straßen
qx, qz = W(*QUARRY)
qa = math.radians(-12)
qu = ((X - qx) * math.cos(qa) + (Z - qz) * math.sin(qa)) / (62 * S)
qv = (-(X - qx) * math.sin(qa) + (Z - qz) * math.cos(qa)) / (30 * S)
qe = np.hypot(qu, qv)
road_d = np.minimum.reduce([dist(X, Z, r) for r in ROADS])
ridge = 6.5 * np.exp(-((qe - 1.08) / 0.22) ** 2)
pit = -3.2 * (1 - smooth(0.55, 1.0, qe))
H += (ridge * smooth(4.0, 11.0, road_d) + pit) * (sd > 0)

# Vulkan im Südwesten, oben eine ebene Gipfelfläche
VOLCANO_TOP = 20.0
vx, vz = W(*VOLCANO)
vd = np.hypot(X - vx, Z - vz)
cone = VOLCANO_TOP * np.clip((60 * S - vd) / ((60 - 17) * S), 0, 1)
if CONCEPT:     # unten flach auslaufend, mit Rinnen im Hang
    t = cone / VOLCANO_TOP
    bearing = np.arctan2(Z - vz, X - vx)
    gully = 0.6 * np.sin(bearing * 13 + 0.05 * vd) + 0.4 * np.sin(bearing * 23 + 1.7)
    cone = VOLCANO_TOP * (0.45 * t + 0.55 * smooth(0, 1, t)) + 1.5 * gully * 4 * t * (1 - t)
else:
    cone = np.where(cone >= VOLCANO_TOP, VOLCANO_TOP, np.minimum(terrace(cone, 3.0), VOLCANO_TOP))
vol = cone * smooth(-14, 6, sd)
H = np.where(vol > 0.05, np.maximum(H, SHORE + vol), H)

# Der Fahrweg schneidet sich mit gleichmäßiger Steigung in den Hang.
climb = line(*VOLCANO_PATH)
lengths = np.cumsum([0.0] + [math.dist(a, b) for a, b in zip(climb, climb[1:])])
foot = float(H[int(round((climb[0][1] + HALF) / GRID)), int(round((climb[0][0] + HALF) / GRID))])
best, along = np.full(X.shape, 1e9), np.zeros(X.shape)
for (ax, az), (bx, bz), done in zip(climb, climb[1:], lengths):
    k = np.clip(((X - ax) * (bx - ax) + (Z - az) * (bz - az)) / ((bx - ax) ** 2 + (bz - az) ** 2), 0, 1)
    gap = np.hypot(X - ax - k * (bx - ax), Z - az - k * (bz - az))
    along = np.where(gap < best, done + k * math.hypot(bx - ax, bz - az), along)
    best = np.minimum(best, gap)
ramp = foot + (SHORE + VOLCANO_TOP - foot) * np.clip(along / lengths[-2], 0, 1)
k = (1 - smooth(4.0, 8.5, best)) * CONCEPT
H = H * (1 - k) + ramp * k

# Felsen im Meer
for px, py, r, h in ROCKS:
    x, z = W(px, py)
    d = np.hypot(X - x, Z - z)
    k = np.clip((r * S - d) / (r * S * 0.6), 0, 1)
    H = np.where(k > 0, np.maximum(H, SEA + (h - SEA) * k), H)

for t in TRENCHES:
    depth = 1.7 * (1 - smooth(1.0, 4.2, dist(X, Z, t)))
    H -= depth * smooth(4.0, 7.0, road_d)     # Straßen queren auf einem Damm
for x, z, r in CRATERS:
    d = np.hypot(X - x, Z - z)
    H += 0.5 * np.exp(-((d - r - 0.5) / 2.0) ** 2) - 0.26 * r * (1 - smooth(r * 0.2, r, d))

# Flugfelder eben
for y, strips in AIRFIELDS:
    gap = np.minimum.reduce([strip_gap(X, Z, s) for s in strips])
    k = 1 - smooth(1.5, 12.0, gap)
    H = H * (1 - k) + y * k
gap = strip_gap(X, Z, DIRT_FIELD)
k = 1 - smooth(1.5, 9.0, gap)
H = H * (1 - k) + float(np.median(H[gap < 0])) * k

# ------------------------------------------------------------------ Bauten (Nummern wie BOX_COLORS in level_view.gd)
CONCRETE, WOOD, HOUSE, SANDBAG, ROCK, TREE, TENT, WALL, BARRACK, TRUCK, RUIN, SHELL, CONTAINER, FUEL, FENCE, PLANE, HEDGEHOG = range(17)
STEEL = 11
boxes, props, FLAKS, NESTS = [], [], [], []
THIN = 0.9


def box(px, py, w, d, h, mat):
    x, z = W(px, py)
    boxes.append((x, z, w, d, h, mat))


def wall(a, b, h, mat, thick=1.2, seg=4.0):
    """Mauer aus achsparallelen Stücken; schräge Mauern werden zur Treppe."""
    (x0, z0), (x1, z1) = W(*a), W(*b)
    count = max(1, round(math.hypot(x1 - x0, z1 - z0) / seg))
    if min(abs(x1 - x0), abs(z1 - z0)) < 0.7:
        boxes.append(((x0 + x1) / 2, (z0 + z1) / 2, max(abs(x1 - x0), thick), max(abs(z1 - z0), thick), h, mat))
        return
    dx, dz = (x1 - x0) / count, (z1 - z0) / count
    for i in range(count):
        boxes.append((x0 + dx * (i + 0.5), z0 + dz * (i + 0.5), max(abs(dx), thick), max(abs(dz), thick), h, mat))


def bags(px, py, r, *spans):
    """Sandsackring aus Winkelbereichen in Grad (0 = Osten, 90 = Süden)."""
    x, z = W(px, py)
    for a0, a1 in spans:
        count = max(1, round(math.radians(a1 - a0) * r / 2.6))
        for i in range(count):
            a = math.radians(a0 + (a1 - a0) * (i + 0.5) / count)
            wide = abs(math.sin(a)) > 0.7
            boxes.append((x + math.cos(a) * r, z + math.sin(a) * r, 2.6 if wide else 1.3, 1.3 if wide else 2.6, 1.1, SANDBAG))


# Sandsäcke: für die Platzwahl zählen die breiten Quader; ausgegeben werden sie als lückenlose Würfelreihe
# entlang der Mauerlinie bzw. des Ringbogens (siehe sandbag_rows).
SANDBAG_H = 0.9
SANDBAG_LINES, SANDBAG_ARCS, SANDBAG_FROM = [], [], set()
_wall_boxes = wall


def wall(a, b, h, mat, *args, **kw):
    start = len(boxes)
    _wall_boxes(a, b, h, mat, *args, **kw)
    if mat == SANDBAG:
        SANDBAG_FROM.update(range(start, len(boxes)))
        SANDBAG_LINES.append((W(*a), W(*b)))


_bag_boxes = bags


def bags(px, py, r, *spans):
    start = len(boxes)
    _bag_boxes(px, py, r, *spans)
    SANDBAG_FROM.update(range(start, len(boxes)))
    SANDBAG_ARCS.append((W(px, py), r, spans))


def tower(px, py, team):
    x, z = W(px, py)
    for sx in (-1.6, 1.6):
        for sz in (-1.6, 1.6):
            boxes.append((x + sx, z + sz, 0.5, 0.5, 5.0, WOOD))
    props.append(("tower", x, z, team))


def hangar(px, py):
    """Nach Osten offene Halle, 42 x 44 m (Maße auch in level_view.gd, "hangar")."""
    x, z = W(px, py)
    boxes.append((x - 20.5, z, 1, 44, 9.5, SHELL))
    for side in (-1, 1):
        boxes.append((x, z + side * 21.5, 40, 1, 9.5, SHELL))
        boxes.append((x + 20.5, z + side * 19, 1, 6, 9.5, SHELL))
    props.append(("hangar", x, z, 0))


def aa(px, py, goal, rank=0):
    """Bemannbare Flak auf einem Betonsockel (1 m); `rank` ist der Platz ihres Schützen in der Postenliste."""
    box(px, py, 1.8, 1.8, 1.0, CONCRETE)
    FLAKS.append((px, py, goal, rank))


def bunker(px, py):
    """Begehbarer Bunker, 6,8 m breit, Eingang im Norden (weg vom Angriff), Sandsäcke im Süden.
    An Beton in dieser Dicke erkennt split_box im Server den Bunker: Schießscharten in den langen Wänden, zäher als ein Haus."""
    x, z = W(px, py)
    size, thick, h = 6.0, 0.8, 2.6
    FOOTPRINTS.append((x, z, size + thick, size + thick))
    long = size + thick
    boxes.append((x, z + size / 2, long, thick, h, CONCRETE))
    for side in (-1, 1):
        boxes.append((x + side * size / 2, z, thick, size - thick, h, CONCRETE))
        boxes.append((x + side * (long + DOOR) / 4, z - size / 2, (long - DOOR) / 2, thick, h, CONCRETE))
    ROOFS.append((x, z, long + 0.8, long + 0.8, 0.6, CONCRETE, h))
    reach = 3.0 / S
    front = py + (long / 2 + 1.4) / S
    wall((px - reach, front), (px + reach, front), 1.1, SANDBAG, 1.2, 3.0)


prop = props.append
FOOTPRINTS, ROOFS, BUSHES = [], [], []
DOOR = 2.0


def building(px, py, w, d, h, mat, roof=None, doors="s", ruin=False, thick=0.5):
    """Begehbares Gebäude: Wände aus schmalen Quadern mit Türöffnungen, darüber ein Dach (`roof`), unter dem man steht.
    Seiten: n = Norden (-z), s = Süden, w = Westen, e = Osten. Ruinen bleiben offen, mit Lücken und Mauerresten."""
    x, z = W(px, py)
    FOOTPRINTS.append((x, z, w, d))
    for side, at, along_x in [("n", z - d / 2, True), ("s", z + d / 2, True), ("w", x - w / 2, False), ("e", x + w / 2, False)]:
        span = w if along_x else d
        pieces = [(-span / 2, -DOOR / 2), (DOOR / 2, span / 2)] if side in doors else [(-span / 2, span / 2)]
        if ruin:   # eingestürzte Abschnitte
            cut = rnd.uniform(-span / 4, span / 4)
            pieces = [q for a, b in pieces for q in ((a, min(b, cut - 0.9)), (max(a, cut + 0.9), b))]
        for a, b in pieces:
            if b - a < 0.4:
                continue
            hh = rnd.choice([h, h * 0.7, h * 0.45]) if ruin else h
            mid = (a + b) / 2
            boxes.append((x + mid, at, b - a, thick, hh, mat) if along_x else (at, z + mid, thick, b - a, hh, mat))
    if roof is not None and not ruin:
        ROOFS.append((x, z, w + 0.6, d + 0.6, 0.4, roof, h))


def bush(x, z, size=None):
    BUSHES.append((x, z, rnd.randint(0, 3) if size is None else size))


def nest(px, py, yaw):
    """MG-Stellung der Verteidiger wie in der Stadt: niedriger Bogen aus halben Sandsackwürfeln zur Blickrichtung."""
    x, z = W(px, py)
    for k in range(-11, 12):
        a = math.radians(yaw + k * 9)
        boxes.append((round(x - math.sin(a) * 1.9, 2), round(z - math.cos(a) * 1.9, 2), 0.5, 0.5, SANDBAG_H, SANDBAG))
    NESTS.append((x, z, yaw))


# Blaues Hauptquartier am Landungsstrand zwischen Vulkan und Flugfeld Süd
building(165, 580, 16, 10, 3.4, WALL, SHELL, "ne")
building(235, 568, 20, 11, 3.4, WALL, SHELL, "nw")
prop(("mast", *W(214, 600), 0))
box(205, 586, 11, 8, 3, TENT)
tower(142, 578, 0)
tower(250, 586, 0)
for p in [(178, 540), (222, 584), (186, 590)]:
    box(*p, 2, 2, 1.3, WOOD)
wall((128, 534), (140, 524), 1.1, SANDBAG, 1.2, 3.0)
wall((256, 560), (270, 552), 1.1, SANDBAG, 1.2, 3.0)

# A: Vulkangipfel
# Der Ring ist nach Nordosten offen; dort steht das MG an der Gipfelkante mit Blick hinab zur blauen Basis.
bags(108, 628, 12.5, (-170, -110), (20, 70), (110, 160))
nest(119, 617, -40)

# B: Flugfeld Süd
hangar(185, 470)
building(250, 522, 12, 8, 3.4, WALL, SHELL, "ns")
box(214, 430, 9, 9, 20, CONCRETE)     # Schaft 20 m wie das Modell "control"
prop(("control", *W(214, 430), 0))
for px, py in [(258, 452), (300, 510), (312, 496)]:
    box(px, py, 5, 1.6, 2.2, PLANE)          # abgestellte Flugzeuge, nur Kulisse
for px, py in [(262, 505), (212, 495)]:
    box(px, py, 5.5, 3, 2.2, TRUCK)
for a, b in [((288, 486), (300, 494)), ((250, 494), (258, 502)), ((278, 508), (292, 500))]:
    wall(a, b, 1.1, SANDBAG, 1.2, 3.0)
aa(305, 445, 1)

# C: Motoyama, Ortschaft im Osten, weit genug von E (Reservefeld) und D (Steinbruch)
C_TOWN = (500, 300)
for (dx, dy), doors, ruin in [((10, -18), "ws", False), ((27, 0), "w", True), ((-22, -16), "es", False), ((16, 21), "nw", True),
                              ((-14, -32), "se", False), ((35, -22), "s", True)]:
    building(C_TOWN[0] + dx, C_TOWN[1] + dy, 8, 8, 2.6 if ruin else 3.2, RUIN if ruin else WALL, None if ruin else WOOD, doors, ruin)
for px, py in [(345, 350), (372, 386)]:
    box(px, py, 5, 1.6, 2.2, PLANE)
aa(C_TOWN[0] + 18, C_TOWN[1] + 8, 2)
nest(C_TOWN[0] - 18, C_TOWN[1] + 8, 135)

# D: Steinbruch
for px, py in [(432, 420), (462, 410)]:
    box(px, py, 4, 4, 2.6, ROCK)
for p in [(440, 404), (456, 426)]:
    box(*p, 14, 5, 3, CONTAINER)
aa(422, 410, 3)
nest(470, 400, 135)

# E: Reservefeld mit Bunkerkette
for p in [(355, 215), (380, 210), (440, 230), (470, 240)]:
    bunker(*p)
box(398, 248, 11, 8, 3, TENT)
for px, py in [(372, 250), (430, 268)]:
    box(px, py, 5, 1.6, 2.2, PLANE)
aa(430, 252, 4, 0)
aa(364, 262, 4, 1)
nest(412, 280, 135)

# Bunker auf dem Plateau
for p in [(300, 225), (318, 212), (285, 253), (250, 335), (250, 358), (250, 382), (505, 240), (520, 282), (565, 250),
          (560, 285), (585, 305), (590, 332), (590, 356), (585, 378), (482, 300), (345, 280)]:
    bunker(*p)

# Rotes Hauptquartier: über 0,62 m dicke Wände reißt keine Explosion auf (split_box im Server), es bleibt stehen.
HQ_WALL = 0.8
building(438, 160, 26, 20, 4.0, WALL, CONCRETE, "sw", thick=HQ_WALL)
building(458, 130, 18, 18, 3.6, WALL, CONCRETE, "sw", thick=HQ_WALL)
building(418, 190, 14, 14, 3.4, WALL, CONCRETE, "se", thick=HQ_WALL)
prop(("mast", *W(470, 145), 1))
tower(470, 200, 1)
tower(508, 172, 1)
for p, w, d in [((500, 200), 6.5, 3), ((452, 192), 3, 6)]:
    box(*p, w, d, 2.4, TRUCK)

# Felsen an der Küste und am Vulkan
for px, py in [(70, 600), (150, 655), (595, 430), (500, 125), (215, 280)]:
    for _ in range(4):
        s = rnd.uniform(1.8, 4.2)
        box(px + rnd.uniform(-7, 7), py + rnd.uniform(-7, 7), s, s * rnd.uniform(0.7, 1.2), rnd.uniform(1.2, 3.2), ROCK)

# Panzersperren am Landestrand (auf Höhe des Lavasands, mit Lücken)
for i, t in enumerate(np.linspace(0.08, 0.92, 26)):
    if i % 5 == 4:
        continue
    (ax, az), (bx, bz) = BLACK_BEACH[2], BLACK_BEACH[-2]
    x, z = ax + (bx - ax) * t, az + (bz - az) * t
    nx, nz = -(bz - az), bx - ax
    k = math.hypot(nx, nz)
    x, z = x - nx / k * 6 + rnd.uniform(-1, 1), z - nz / k * 6 + rnd.uniform(-1, 1)
    if coast_gap(x, z) > 3:
        boxes.append((x, z, 2.1, 2.1, 1.4, HEDGEHOG))
# Kistenstapel, Fässer und Wracks
for px, py in [(205, 600), (262, 540), (318, 488), (360, 400), (455, 440), (470, 380), (520, 330), (380, 240), (470, 215), (330, 300)]:
    for _ in range(rnd.randint(2, 4)):
        box(px + rnd.uniform(-4, 4), py + rnd.uniform(-4, 4), 1.2, 1.2, rnd.choice([1.0, 1.0, 2.0]), WOOD)
for px, py, w, d in [(330, 440, 5.5, 3), (520, 370, 3, 5.5), (290, 300, 5.5, 3), (395, 205, 3, 5.5)]:
    box(px, py, w, d, 2.2, TRUCK)
for px, py in [(300, 330), (480, 260), (240, 420), (550, 410), (360, 470), (175, 515)]:
    for _ in range(3):
        s = rnd.uniform(1.4, 3.0)
        box(px + rnd.uniform(-6, 6), py + rnd.uniform(-6, 6), s, s * rnd.uniform(0.7, 1.2), rnd.uniform(0.9, 2.2), ROCK)

# Kriegsschiffe vor den Stränden (Deck mit Rumpf, wie auf der Küste)
# Alle Schiffe liegen parallel zur Küste, mit dem Bug nach Westen und leicht aufs Meer hinaus. Kreuzer sind 58 × 16 m;
# geradeaus kommen beide an der Landseite des Trägers vorbei.
TURN = -23
SHIPS = [(470, 600, 58, 16, 180 + TURN), (552, 629, 58, 16, 180 + TURN)]


# Die Kriegsschiffe sind Kreuzer (Fahrzeug 8): Aufbauten zeichnet und prüft das Spiel selbst, sie fahren mit ihrem Deck.
# Weiter draußen liegt der Flugzeugträger (Weltkoordinaten, Länge, Breite, Winkel), parallel zu den Kreuzern. Gedreht und so weit draußen deckt der Turm die Startplätze auch gegen den Vulkan. Er ist mit den Kreuzern das HQ der Blauen,
# das niemand einnehmen kann. Die Blauen beginnen nur auf den Schiffen und landen mit Booten und Jägern.
CARRIER = (150.0, 340.0, 96, 28, TURN)
CX, CZ = CARRIER[:2]


def aboard(u, v, *more, ship=(CX, CZ)):
    """Platz auf einem Schiff (sonst dem Träger): u Meter zum Heck, v zur Seeseite; eine Blickrichtung dreht mit."""
    c, s = math.cos(math.radians(TURN)), math.sin(math.radians(TURN))
    return (ship[0] + u * c - v * s, ship[1] + u * s + v * c, *((a - TURN + 180) % 360 - 180 for a in more))


for part in carrier_tower(CX + 10, CZ - 9.9):      # Turm an der Landseite
    boxes += slices(part, (CX, CZ), TURN)
# Startplätze hinter der Mitte des Turms, abseits der beiden Startbahnen.
CARRIER_SPOTS = [aboard(u, -4.2) for u in (16, 12, 20, 10, 18, 14)]
# Zwei Jäger, Nase zum Bug: einer startet über die ganze Länge an der Seeseite,
# der andere vom Bug vor dem Turm (35 m Anlauf, nötig sind knapp 20 m).
CARRIER_PLANES = [aboard(40, 7.8, 90), aboard(-13, -3, 90)]
# Flak am Bug und am Heck auf der Turmseite: neben den Startbahnen beider Jäger, Rohre in Ruhe längs nach außen.
CARRIER_FLAK = [aboard(45, -11.8, -90), aboard(-43, -11.8, 90)]
# An Deck der Kreuzer: vor dem vorderen und hinter dem hinteren Turm, frei von Brücke und Schornstein.
CRUISER_SPOTS = [aboard(u, v, ship=W(px, py)) for px, py, *_ in SHIPS for u, v in [(-13.5, -4.5), (13.5, 4.5)]]
# Vier Landungsboote am Träger, damit man auch an Land kommt, wenn die Jäger unterwegs sind: zwei vor Bug und Heck am
# seeseitigen Ende, wohin man hinter dem Turm gedeckt kommt, und zwei längsseits an der Landseite neben dem Turm.
CARRIER_BOATS = [aboard(-50.4, 11, 0), aboard(50.4, 11, 0)] + [aboard(u, -CARRIER[3] / 2 - 2.4, 90) for u in (-38, 38)]
# Je ein Landungsboot längsseits an der Landseite jedes Kreuzers, mittschiffs am Liegeplatz. Mit 3 m Abstand
# bleibt es knapp außerhalb des Liegeplatzes (Bootsradius 2,4 m), sonst erschiene ein versenkter Kreuzer nicht wieder.
CRUISER_BOATS = [aboard(0, -width / 2 - 3.0, -90, ship=W(px, py)) for px, py, _, width, _ in SHIPS]

# ------------------------------------------------------------------ Ziele, Sammelpunkte, Posten
OBJ = [("A", 108, 628, 13, "Vulkangipfel"), ("B", 275, 474, 15, "Flugfeld Süd"), ("C", 500, 300, 14, "Motoyama"),
       ("D", 448, 414, 15, "Steinbruch"), ("E", 398, 262, 15, "Reservefeld")]
BASE = (196, 556)
PADS = [(150, 545), (488, 228)]       # blauer und roter Landeplatz
BOTSPAWNS = [[(115, 570), (155, 625)], [(320, 445), (285, 425)], [(548, 318), (540, 255)], [(505, 420), (480, 455)], [(455, 228), (355, 232)]]
# Startbereich des Land-HQ in Weltkoordinaten: eine Halle (Mitte, Breite, Tiefe, Tore) auf der ebenen Kuppe, längs neben dem großen
# Haus. Ein Tor zeigt nach Norden, eines zur Küste; durch Tore nach Westen oder Süden sähe man vom Vulkan und von den Zielen hinein.
HALL = (141, -245, 16, 26, {"n": [0], "o": [-7]})
HALL_FLOORS = [(141, -247.75, 19, 34.5), (152.75, -252, 6.5, 14)]      # Betonboden: Halle mit Gang am Nordtor, Gang am Osttor
HALL_WAYS = [[(120, -211), (125, -216), (127.5, -223), (126.5, -250), (128, -259), (133, -263)],      # von den Straßen zu den Toren
             [(155, -207), (158, -216), (159.5, -228), (158, -240), (155, -246)]]
REV_BOTSPAWNS = [[(150, 590), (130, 575)], [(210, 525), (195, 470)], [(345, 385), (362, 340)], [(400, 440), (430, 460)], [(370, 305), (456, 284)]]
# Art, Ort, Blickrichtung und das Ziel, das vorher erobert sein muss (None = sofort nutzbar)
VEHICLES = [(1, 216, 532, -60, None), (1, 232, 523, -60, None), (2, *PADS[0], -60, None),
            (3, 205, 518, -61, 1), (3, 292, 374, -90, 2), (2, *PADS[1], 135, None),
            (3, 178, 462, -90, 1), (3, 178, 478, -90, 1)]  # im Hangar, Nase zum Tor
REV_VEHICLES = [(1, 470, 250, 135), (1, 488, 179, 180)]    # der zweite steht am Osttor der Halle, Nase zur Ausfahrt
BOT_VEHICLES = [("fwd", 1, 395, 232, 135), ("rev", 1, 238, 480, -45)]
reserved = [(*W(v[1], v[2]), 5.5) for v in VEHICLES] + [(*W(f[0], f[1]), 4.5) for f in FLAKS] + [(*W(o[1], o[2]), 1.5) for o in OBJ]
reserved += [(x, z, 4.0) for x, z, _ in NESTS] + [(*W(v[2], v[3]), 5.5) for v in BOT_VEHICLES + [(None, *r) for r in REV_VEHICLES]]
reserved += [(*W(455, 262), 5.5), (*W(499, 183), 5.5)]      # frühere Panzerplätze, bleiben frei, damit der Bewuchs gleich bleibt


def ground_at(x, z):
    i = int(round((x + HALF) / GRID))
    j = int(round((z + HALF) / GRID))
    return H[min(max(j, 0), n - 1), min(max(i, 0), n - 1)]


def indoors(x, z, margin=1.0):
    return any(abs(x - fx) < fw / 2 + margin and abs(z - fz) < fd / 2 + margin for fx, fz, fw, fd in FOOTPRINTS)


def spots(px, py, count, r0, r1, gap):
    """Freie Plätze an Land auf einer Spirale um einen Ort."""
    x, z = W(px, py)
    found = []
    for i in range(900):
        r, a = r0 + (r1 - r0) * math.sqrt(i * 37 % 60 / 60), i * 2.39996
        p = (x + math.cos(a) * r, z + math.sin(a) * r)
        if max(map(abs, p)) > HALF - 4 or ground_at(*p) < 1.0 or indoors(*p):
            continue
        if any(abs(p[0] - b[0]) < b[2] / 2 + 1 and abs(p[1] - b[1]) < b[3] / 2 + 1 for b in boxes):
            continue
        if any(math.dist(p, q) < gap for q in found) or any(math.hypot(p[0] - q[0], p[1] - q[1]) < q[2] for q in reserved):
            continue
        found.append(p)
        if len(found) == count:
            return found
    raise SystemExit(f"Zu wenig Platz um {px}, {py}")


SPAWNS = [spots(*BASE, 8, 2, 8, 2.6)] + [spots(o[1], o[2], 8, 4, 11, 2.6) for o in OBJ[:-1]]
HALL_BOXES, HALL_ROOFS, REV_SPAWNS = hall(*HALL)
GUARDS = [spots(o[1], o[2], 12, 3, 27, 5.0) for o in OBJ]


def gunner(px, py):
    """Freier Stehplatz direkt neben einer Flak."""
    x, z = W(px, py)
    for r in (2.4, 3.0, 3.6):
        for i in range(16):
            a = i * math.tau / 16
            p = (x + math.cos(a) * r, z + math.sin(a) * r)
            if all(abs(p[0] - b[0]) >= b[2] / 2 + 0.8 or abs(p[1] - b[1]) >= b[3] / 2 + 0.8 for b in boxes):
                return p
    raise SystemExit(f"Kein Platz für den Schützen an {px}, {py}")


for px, py, goal, rank in sorted(FLAKS, key=lambda f: f[3]):
    GUARDS[goal].insert(rank, gunner(px, py))
VEHICLES += [(4, px, py, 0, None) for px, py, _, _ in FLAKS]

def check(what, x, z, room):
    if ground_at(x, z) < 1.0 or indoors(x, z) or any(abs(x - b[0]) < b[2] / 2 + room and abs(z - b[1]) < b[3] / 2 + room for b in boxes):
        raise SystemExit(f"{what} bei {x:.1f} {z:.1f} liegt im Wasser oder in einem Quader")


for group in BOTSPAWNS, REV_BOTSPAWNS:
    for o, points in zip(OBJ, group):
        for p in points:
            check("Nachschubpunkt", *W(*p), 1.0)
            if math.dist(W(*p), W(o[1], o[2])) < 42:
                raise SystemExit(f"Nachschubpunkt {p} zu nah an Ziel {o[0]}")
for v in VEHICLES:
    if v[0] not in (0, 4):
        check(f"Fahrzeug {v[0]}", *W(v[1], v[2]), 2.6)
for v in REV_VEHICLES + [b[1:] for b in BOT_VEHICLES]:
    check(f"Fahrzeug {v[0]}", *W(v[1], v[2]), 2.6)
for x, z, _ in NESTS:
    check("MG-Stellung", x, z, 0.9)
for spot in (W(*BASE), HALL[:2]):
    near = min(math.dist(spot, W(o[1], o[2])) for o in OBJ)
    if near < 78:
        raise SystemExit(f"Start {spot} nur {near:.0f} m vom nächsten Ziel")

# Bauplätze ebnen, sonst schweben oder versinken Häuser am Hang
for x, z, w, d, h, mat in boxes + [(*W(*p), 21, 21, 0, None) for p in PADS] + [(x, z, w + 2, d + 2, 0, None) for x, z, w, d in FOOTPRINTS]:
    if max(w, d) >= 7 and min(w, d) >= 5:
        gap = np.maximum(np.abs(X - x) - w / 2, np.abs(Z - z) - d / 2)
        k = 1 - smooth(1.5, 7.0, gap)
        y = float(np.median(H[gap < 2.0]))
        H = H * (1 - k) + y * k
if CONCEPT:     # Flakstellungen stehen eben, sonst steckt der runde Sockel schief im Hang
    for v in VEHICLES:
        if v[0] == 4:
            x, z = W(v[1], v[2])
            k = 1 - smooth(2.5, 6.0, np.hypot(X - x, Z - z))
            H = H * (1 - k) + float(np.median(H[np.hypot(X - x, Z - z) < 4.5])) * k



def outside(x, z, area):
    """Abstand zu einem Rechteck (Mitte, Breite, Tiefe) in Metern; innen negativ."""
    return np.maximum(np.abs(x - area[0]) - area[2] / 2, np.abs(z - area[1]) - area[3] / 2)


def hall_floor(x, z):
    return np.minimum.reduce([outside(x, z, area) for area in HALL_FLOORS])


# Die Halle steht samt Gängen eben, ringsum bleibt die Kuppe, wie sie ist.
gap = hall_floor(X, Z)
k = 1 - smooth(1.5, 8.0, gap)
H = H * (1 - k) + float(np.median(H[gap < 0])) * k
H = np.round(H, 1)

# Zaun ums Land-HQ im Norden: Rechteck in Weltkoordinaten, Stücke im Wasser entfallen, wo ein Weg kreuzt, bleibt
# ein Tor. Dieselbe Fläche ist die Sperrzone (Zeile "hq"): Gegner dort haben OUTSIDE_SECS, dann sind sie tot.
HQ_ZONE = (72.5, -302.5, 190.0, -200.0)
HQ_GATE = 5.0   # halbe Torbreite um die Wegmitte
FENCE_SEG = 4.0


def road_gap(x, z):
    best = 1e9
    for pts in ROADS:
        for (ax, az), (bx, bz) in zip(pts, pts[1:]):
            dx, dz = bx - ax, bz - az
            t = max(0.0, min(1.0, ((x - ax) * dx + (z - az) * dz) / (dx * dx + dz * dz)))
            best = min(best, math.hypot(x - ax - dx * t, z - az - dz * t))
    return best


hx0, hz0, hx1, hz1 = HQ_ZONE
for (ax, az), (bx, bz) in [((hx0, hz0), (hx1, hz0)), ((hx1, hz0), (hx1, hz1)), ((hx1, hz1), (hx0, hz1)), ((hx0, hz1), (hx0, hz0))]:
    count = max(1, round(math.hypot(bx - ax, bz - az) / FENCE_SEG))
    for i in range(count):
        t = (i + 0.5) / count
        x, z = ax + (bx - ax) * t, az + (bz - az) * t
        if ground_at(x, z) < 0.4 or road_gap(x, z) < HQ_GATE:
            continue
        along_x = abs(bx - ax) > abs(bz - az)
        length = math.hypot(bx - ax, bz - az) / count
        boxes.append((x, z, length if along_x else THIN, THIN if along_x else length, 2.2, FENCE))

# ------------------------------------------------------------------ Bäume
taken = [(x, z, max(w, d) / 2) for x, z, w, d, _, _ in boxes]
taken += [(x, z, 5) for group in SPAWNS + [REV_SPAWNS] + GUARDS for x, z in group]
taken += [(*W(*p), 5) for group in BOTSPAWNS + REV_BOTSPAWNS for p in group]
taken += [(x, z, r + 1) for x, z, r in CRATERS] + reserved
all_strips = [s for _, strips in AIRFIELDS for s in strips] + [DIRT_FIELD]


def tree(x, z, gap):
    if max(abs(x), abs(z)) > HALF - 4 or coast_gap(x, z) < 8 or indoors(x, z, 3) or any(math.hypot(x - a, z - b) < r + 2.5 for a, b, r in taken):
        return
    if min(dist(x, z, r) for r in ROADS) < 6 or min(strip_gap(x, z, s) for s in all_strips) < 12 or np.hypot(x - vx, z - vz) < 50 * S:
        return
    if math.hypot(x - qx, z - qz) < 70 * S:
        return
    boxes.append((x, z, 0.9, 0.9, 6, TREE))
    taken.append((x, z, gap - 2.5))


for tries, x0, y0, x1, y1 in [(40, 175, 300, 240, 430), (30, 280, 170, 400, 210), (30, 500, 150, 580, 230), (24, 540, 300, 600, 420),
                              (20, 300, 470, 380, 520), (16, 470, 320, 560, 380), (14, 330, 280, 380, 330), (12, 140, 500, 180, 540)]:
    for _ in range(tries):
        tree(*W(rnd.uniform(x0, x1), rnd.uniform(y0, y1)), 7.5)
for tries, x0, y0, x1, y1 in [(30, 200, 330, 300, 460), (20, 430, 180, 520, 230), (20, 350, 400, 420, 470), (16, 500, 430, 580, 470)]:
    for _ in range(tries):
        tree(*W(rnd.uniform(x0, x1), rnd.uniform(y0, y1)), 7.5)

# ------------------------------------------------------------------ Büsche (nur Optik: Sichtschutz, aber keine Deckung)


def bush_spot(x, z):
    if max(abs(x), abs(z)) > HALF - 3 or coast_gap(x, z) < 4 or indoors(x, z, 1.5) or ground_at(x, z) < 0.8:
        return False
    if min(dist(x, z, r) for r in ROADS) < 3.5 or min(strip_gap(x, z, st) for st in all_strips) < 4 or math.hypot(x - vx, z - vz) < 18 * S:
        return False
    if any(abs(x - b[0]) < b[2] / 2 + 1.2 and abs(z - b[1]) < b[3] / 2 + 1.2 for b in boxes if b[5] != TREE):
        return False
    return not any(math.hypot(x - q[0], z - q[1]) < q[2] for q in reserved) and all(math.hypot(x - o[0], z - o[1]) > 5 for o in objs_m)


objs_m = [W(o[1], o[2]) for o in OBJ]
for x, z, *_ in [b for b in boxes if b[5] == TREE]:              # unter und neben Bäumen
    for _ in range(rnd.randint(0, 2)):
        a, r = rnd.uniform(0, math.tau), rnd.uniform(2.5, 5)
        if bush_spot(x + math.cos(a) * r, z + math.sin(a) * r):
            bush(x + math.cos(a) * r, z + math.sin(a) * r)
for t in TRENCHES:                                              # am Grabenrand
    for (ax, az), (bx, bz) in zip(t, t[1:]):
        for _ in range(int(math.hypot(bx - ax, bz - az) / 9)):
            u = rnd.random()
            x, z = ax + (bx - ax) * u + rnd.uniform(-5, 5), az + (bz - az) * u + rnd.uniform(-5, 5)
            if bush_spot(x, z):
                bush(x, z)
for fx, fz, fw, fd in FOOTPRINTS:                               # an Bunkern und Häusern
    for _ in range(2):
        a = rnd.uniform(0, math.tau)
        x, z = fx + math.cos(a) * (fw / 2 + 2.5), fz + math.sin(a) * (fd / 2 + 2.5)
        if bush_spot(x, z):
            bush(x, z, rnd.randint(0, 1))
for _ in range(500):                                            # verstreut über das Grasland
    x, z = rnd.uniform(-HALF, HALF), rnd.uniform(-HALF, HALF)
    if coast_gap(x, z) > 12 and bush_spot(x, z):
        bush(x, z)

# ------------------------------------------------------------------ Bodenfarben
m = int(SIZE / PAINT)
pa = (np.arange(m) + 0.5) * PAINT - HALF
PX, PZ = np.meshgrid(pa, pa)
gi = np.clip(((PX + HALF) / GRID).astype(int), 0, n - 2)
gj = np.clip(((PZ + HALF) / GRID).astype(int), 0, n - 2)
quad = np.stack([H[gj, gi], H[gj, gi + 1], H[gj + 1, gi], H[gj + 1, gi + 1]])
steep = (quad.max(0) - quad.min(0)) / GRID
level = quad.mean(0)
jag = np.random.default_rng(5).random((m, m))
psd = coast_gap(PX, PZ)
paint = np.full((m, m), "g")
paint[jag > 0.82] = "h"
paint[steep > 0.38] = "e"                                   # Terrassenkanten und Böschungen
paint[(psd + jag * 3 < 12) & (level < 2.6)] = "s"           # heller Sand
paint[psd < 0] = "s"                                        # Meeresgrund
paint[(dist(PX, PZ, BLACK_BEACH) + jag * 3 < 16) & (level < 3.2)] = "b"
pvd = np.hypot(PX - vx, PZ - vz)
paint[(pvd + jag * 6 < 58 * S) & (level > 2.5)] = "k"       # Vulkanasche
paint[(pvd < 58 * S) & (steep > 0.6)] = "t"
pqu = ((PX - qx) * math.cos(qa) + (PZ - qz) * math.sin(qa)) / (62 * S)
pqv = (-(PX - qx) * math.sin(qa) + (PZ - qz) * math.cos(qa)) / (30 * S)
pqe = np.hypot(pqu, pqv)
paint[pqe + jag * 0.15 < 1.25] = "l"                        # Steinbruch: heller Schotter
paint[(pqe < 1.4) & (steep > 0.3)] = "r"
for x, z, r in CRATERS:
    paint[np.hypot(PX - x, PZ - z) + jag * 2.5 < r + 1] = "m"
road_p = np.minimum.reduce([dist(PX, PZ, r) for r in ROADS])
paint[(road_p + jag * 1.4 < 4.0) & (psd > 0)] = "d"
for way in HALL_WAYS:
    paint[dist(PX, PZ, way) + jag * 1.4 < 3.0] = "d"
paint[hall_floor(PX, PZ) < 0] = "a"
for p, r in [(BASE, 24), (OBJ[2][1:3], 16)]:
    x, z = W(*p)
    paint[(np.hypot(PX - x, PZ - z) + jag * 7 < r) & (steep < 0.38)] = "d"
paint[strip_gap(PX, PZ, DIRT_FIELD) + jag * 3 < 0] = "d"
for _, strips in AIRFIELDS:
    for s in strips:
        paint[strip_gap(PX, PZ, s) + jag * 0.6 < 0] = "a"
for _, strips in AIRFIELDS:                                 # Mittellinie der Rollbahnen
    for (a, b, width) in strips[:2]:
        (ax, az), (bx, bz) = W(*a), W(*b)
        length = math.hypot(bx - ax, bz - az)
        t = ((PX - ax) * (bx - ax) + (PZ - az) * (bz - az)) / length ** 2
        dash = (np.floor(t * length / 8) % 2 == 0) & (t > 0.08) & (t < 0.92)
        paint[(dist(PX, PZ, [(ax, az), (bx, bz)]) < 0.8) & dash] = "w"
for p in PADS:
    hx, hz = W(*p)
    d = np.hypot(PX - hx, PZ - hz)
    paint[d < 10.5] = "y"
    paint[d < 9] = "a"
    paint[(np.abs(np.abs(PX - hx) - 2.6) < 0.8) & (np.abs(PZ - hz) < 4.2)] = "w"
    paint[(np.abs(PX - hx) < 2.6) & (np.abs(PZ - hz) < 0.8)] = "w"

# ------------------------------------------------------------------ Ausgabe


def sandbag_rows(boxes):
    """Sandsäcke als schmale, lückenlose Reihe halber Würfel (0,5 m, SANDBAG_H hoch); man springt darüber."""
    cube = lambda x, z: (x, z, 0.5, 0.5, SANDBAG_H, SANDBAG)
    out = []
    for i, (x, z, w, d, h, mat) in enumerate(boxes):
        if mat != SANDBAG:
            out.append((x, z, w, d, h, mat))
        elif i not in SANDBAG_FROM:                 # einzelner Sandsackquader: Reihe entlang der längeren Seite
            length = max(w, d)
            count = max(1, math.ceil(length / 0.5))
            for k in range(count):
                u = (k + 0.5) * length / count - length / 2
                out.append(cube(x + u, z) if w >= d else cube(x, z + u))
    for (x0, z0), (x1, z1) in SANDBAG_LINES:          # Abstand unter 0,5 m: die Würfel überlappen ohne Spalt
        count = max(1, math.ceil(math.hypot(x1 - x0, z1 - z0) / 0.45))
        out += [cube(x0 + (x1 - x0) * k / count, z0 + (z1 - z0) * k / count) for k in range(count + 1)]
    for (x, z), r, spans in SANDBAG_ARCS:
        for a0, a1 in spans:
            count = max(1, math.ceil(math.radians(a1 - a0) * r / 0.45))
            for k in range(count + 1):
                a = math.radians(a0 + (a1 - a0) * k / count)
                out.append(cube(x + math.cos(a) * r, z + math.sin(a) * r))
    return out


def num(v):
    return f"{round(float(v), 2):g}"


def yaw(a, b):
    return round(math.degrees(math.atan2(-(b[0] - a[0]), -(b[1] - a[1]))))


GRID_MORE, PAINT_MORE = int((SOUTH - HALF) / GRID), int((SOUTH - HALF) / PAINT)      # Zeilen offenes Meer bis SOUTH
out = ['# Coast Zero – Level "Insel' + (' (Konzept)' if CONCEPT else '') + '". Erzeugt von tools/make_insel.py, nicht von Hand ändern.',
       f"bounds {num(-HALF)} {num(HALF)} {num(-HALF)} {num(SOUTH)}", "labels " + " ".join(o[0] for o in OBJ) + " S",
       # Land-HQ: vorwärts das rote Hauptquartier (Team 1), in der Gegenrichtung die Startbasis der Spieler (Team 0)
       "fwd hq 1 " + " ".join(num(v) for v in HQ_ZONE), "rev hq 0 " + " ".join(num(v) for v in HQ_ZONE),
       "# Boote fahren rundum; an Land hält sie das Gelände auf.", f"boatmin {num(-HALF + 3)}",
       "# grid x0 z0 abstand spalten zeilen, danach je Zeile r: Höhen in Dezimetern",
       f"grid {num(-HALF)} {num(-HALF)} {num(GRID)} {n} {n + GRID_MORE}"]
if CONCEPT:
    out.insert(1, "fenster")        # Steinhäuser mit offenen Fenstern zum Durchschauen und Durchschießen
    out.insert(1, "look fein blender")  # runde Schattierung, weiche Bodenübergänge, runde Bauteile, Modelle aus Blender (nur Optik)
    # Bahnen als Strecken, damit der Bodenshader gerade Kanten zeichnet: bahn x1 z1 x2 z2 breite mittellinie, pad x z
    out += [f"bahn {num(a[0])} {num(a[1])} {num(b[0])} {num(b[1])} {width} {int(i < 2)}"
            for _, strips in AIRFIELDS for i, (a, b, width) in enumerate([(W(*p), W(*q), w) for p, q, w in strips])]
    # Hallenboden: eine breite Bahn, vier schmale für die Ecken und eine für den Gang am Osttor
    (cx, cz, fw, fd), (gx, gz, gw, gd) = HALL_FLOORS
    edge = round(0.15 * fw, 1)
    dx, dz = (fw - edge) / 2, (fd - edge) / 2
    slabs = [(cx, cz - (fd - fw) / 2, cx, cz + (fd - fw) / 2, fw), (gx, gz - (gd - gw) / 2, gx, gz + (gd - gw) / 2, gw)]
    slabs += [(cx + s * dx, cz - dz, cx + s * dx, cz + dz, edge) for s in (-1, 1)] + [(cx - dx, cz + s * dz, cx + dx, cz + s * dz, edge) for s in (-1, 1)]
    out += ["bahn " + " ".join(num(v) for v in slab) + " 0" for slab in slabs]
    out += [f"pad {num(W(*p)[0])} {num(W(*p)[1])}" for p in PADS]
out += ["r " + " ".join(str(int(round(v * 10))) for v in row) for row in np.pad(H, ((0, GRID_MORE), (0, 0)), "edge")]
out += ["# paint kantenlänge spalten zeilen, danach je Zeile p: ein Zeichen je Bodenfeld (nur Optik)", f"paint {num(PAINT)} {m} {m + PAINT_MORE}"]
out += ["p " + "".join(row) for row in np.pad(paint, ((0, PAINT_MORE), (0, 0)), "edge")]
out += ["# Kriegsschiffe: deck x z länge breite winkel höhe"]
out += [f"deck {num(W(px, py)[0])} {num(W(px, py)[1])} {length} {width} {angle} 2.8 warship" for px, py, length, width, angle in SHIPS]
out += [f"deck {num(CX)} {num(CZ)} {CARRIER[2]} {CARRIER[3]} {TURN} 2.8 carrier"]
strips_on_ground = [st for _, strips in AIRFIELDS for st in strips if st[2] <= 12]      # nur Roll- und Landebahnen, keine Vorfelder
on_runway = lambda b: b[5] == SANDBAG and min(strip_gap(b[0], b[1], st) for st in strips_on_ground) < 1.0
blocking = [b for b in boxes if b[5] not in (SANDBAG, TREE) and min(strip_gap(b[0], b[1], st) - max(b[2], b[3]) / 2 for st in strips_on_ground) < 1.0]
if blocking:
    raise SystemExit(f"Quader auf einer Rollbahn: {blocking[:3]}")
if CONCEPT:     # keine Büsche auf den Landeplätzen
    BUSHES = [b for b in BUSHES if min(math.dist(b[:2], W(*p)) for p in PADS) > 12.5]
BUSHES = [b for b in BUSHES if hall_floor(b[0], b[1]) > 1.5 and min(dist(b[0], b[1], way) for way in HALL_WAYS) > 3.5]
boxes += HALL_BOXES     # erst jetzt, damit der Bewuchs bleibt, wo er war
ROOFS += HALL_ROOFS
if CONCEPT:     # Palmen an der Küste; dieselben Stämme, daher auch dieselbe Deckung
    boxes = [(*b[:5], 17) if b[5] == TREE and coast_gap(b[0], b[1]) < 45 else b for b in boxes]
out += ["# box cx cz breite tiefe höhe material"] + ["box " + " ".join(num(v) for v in b) for b in sandbag_rows(boxes) if not on_runway(b)]
out += ["# Dächer der begehbaren Gebäude: roof cx cz breite tiefe dicke material lichte_höhe"]
out += ["roof " + " ".join(num(v) for v in r) for r in ROOFS]
out += ["# prop art x z seite (nur Optik)"] + [f"prop {k} {num(x)} {num(z)} {team}" for k, x, z, team in props] + [lamps(*HALL[:4])]
out += ["# prop bush x z größe (nur Optik, kein Hindernis)"] + [f"prop bush {num(x)} {num(z)} {k}" for x, z, k in BUSHES]
objs = [W(o[1], o[2]) for o in OBJ]
out.append("sections 2 2 3 2 3 1")  # erst der Strand, dann Süden und Steinbruch, zuletzt der Norden
out += [f"obj {i} {num(objs[i][0])} {num(objs[i][1])} {o[3]} {o[4]}" for i, o in enumerate(OBJ)]
# Brückenkopf S: ungedeckter Vorposten der Verteidiger. Ist er gefallen, steigen die Angreifer hinter den Uferfelsen ein.
BEACH = (76, 90)
shore = lambda u, v: (BEACH[0] + (u - v) * math.sqrt(0.5), BEACH[1] - (u + v) * math.sqrt(0.5))      # u am Ufer entlang, v landeinwärts
out += [f"obj {len(OBJ)} {BEACH[0]} {BEACH[1]} 15 Strand", f"outpost {len(OBJ)}"]
ROCKS = [(u, 12) for u in (-18, -15, -12, -4.5, -1.5, 1.5, 4.5, 12, 15, 18)] + [(u, 17) for u in (-9.7, -6.7, 6.7, 9.7)] + [(u, 8.5) for u in (-19, 19)]
out += [f"box {num(x)} {num(z)} 3.2 3.2 3.2 {ROCK}" for x, z in (shore(*p) for p in ROCKS)]
base = tuple(np.mean(SPAWNS[0], axis=0))
# HQ auf See: der Reihe nach je zwei Plätze auf dem Träger, einer auf einem Kreuzer.
for k, ship in enumerate(CRUISER_SPOTS):
    out += [f"spawn 0 {num(x)} {num(z)} {yaw((x, z), base)}" for x, z in CARRIER_SPOTS[k * 2:k * 2 + 2]]
    out += [f"spawn 0 {num(ship[0])} {num(ship[1])} {yaw(ship, base)} Kreuzer"]
for i in range(len(OBJ)):
    middle = tuple(np.mean(SPAWNS[i], axis=0))
    if i > 0:
        out += [f"spawn {i} {num(x)} {num(z)} {yaw((x, z), objs[i])}" for x, z in SPAWNS[i]]
    out += [f"botspawn {i} {num(x)} {num(z)}" for x, z in (W(*p) for p in BOTSPAWNS[i])]
    out += [f"guard {i} {num(x)} {num(z)} {yaw((x, z), middle)}" for x, z in GUARDS[i]]
    out += [f"rev botspawn {i} {num(x)} {num(z)}" for x, z in (W(*p) for p in REV_BOTSPAWNS[i])]
out += [f"guard {len(OBJ)} {num(x)} {num(z)} {yaw((x, z), shore(0, -60))}" for x, z in
        (shore(*p) for p in [(-14, 5), (-10, 7), (-3, 7), (3, 7), (10, 7), (14, 5), (-7, 2), (7, 2), (0, 1), (-11, -1), (11, -1), (0, 6)])]
out += [f"botspawn {len(OBJ)} 36 62", f"botspawn {len(OBJ)} 92 48"] + [f"rev botspawn {len(OBJ)} 36 120", f"rev botspawn {len(OBJ)} 112 62"]
gates = [(HALL[0], HALL[1] - HALL[3] / 2), (HALL[0] + HALL[2] / 2, HALL[1] + HALL[4]["o"][0])]
out += [f"rev spawn {len(OBJ) - 1} {num(x)} {num(z)} {yaw((x, z), min(gates, key=lambda g: math.dist(g, (x, z))))}" for x, z in REV_SPAWNS]
out += ["# airfield ziel|hq0|hq1 x1 z1 x2 z2 breite: Flugplatz; hier werden Jäger und Hubschrauber des Besitzers versorgt"]
# Flugfeld Süd hängt an Ziel B, Motoyama an C, die Graspiste an E.
for goal, field in [(1, AIRFIELDS[0][1]), (2, AIRFIELDS[1][1]), (4, [DIRT_FIELD])]:
    out += [f"airfield {goal} {num(W(*a)[0])} {num(W(*a)[1])} {num(W(*b)[0])} {num(W(*b)[1])} {width}" for a, b, width in field]
out += ["# vehicle art x z blickrichtung [ziel, das vorher erobert sein muss]"]
# Panzer und Hubschrauber der Blauen fehlen in der Gegenrichtung.
own = VEHICLES[:3]
out += [f"vehicle 8 {num(W(px, py)[0])} {num(W(px, py)[1])} {270 - angle}" for px, py, _, _, angle in SHIPS]
out += [f"fwd vehicle 0 {num(x)} {num(z)} {a}" for x, z, a in CARRIER_BOATS + CRUISER_BOATS]
out += [f"fwd vehicle 3 {num(x)} {num(z)} {a}" for x, z, a in CARRIER_PLANES]
out += [f"fwd vehicle 6 {num(x)} {num(z)} {a}" for x, z, a in CARRIER_FLAK]
out += [("fwd " if v in own else "") + f"vehicle {k} {num(W(px, py)[0])} {num(W(px, py)[1])} {a}" + (f" {goal}" if goal is not None else "") for v in VEHICLES for k, px, py, a, goal in [v]]
out += [f"rev vehicle {k} {num(W(px, py)[0])} {num(W(px, py)[1])} {a}" for k, px, py, a in REV_VEHICLES]
out += [f"{side} botvehicle {k} {num(W(px, py)[0])} {num(W(px, py)[1])} {a}" for side, k, px, py, a in BOT_VEHICLES if side == "fwd"]
out += [f"botvehicle 7 {num(x)} {num(z)} {a}" for x, z, a in NESTS]
# Zwei Jäger am Westende der Graspiste (Reservefeld E), nebeneinander, Nase die Piste entlang nach Osten.
# Sie hängen an Ziel E: Solange Rot es hält, fliegen Bots sie; erobert gehören sie den Spielern.
# Querabstand 10,5 m bei 10,3 m Spannweite; der Panzer auf der Nordseite liegt erst 63 m weiter, dann sind sie in der Luft.
_a, _b = W(*DIRT_FIELD[0]), W(*DIRT_FIELD[1])
_len = math.hypot(_b[0] - _a[0], _b[1] - _a[1])
_d = ((_b[0] - _a[0]) / _len, (_b[1] - _a[1]) / _len)
_yaw = round(math.degrees(math.atan2(-_d[0], -_d[1])), 1)
for _across in (4.0, -6.5):
    _x, _z = _a[0] + _d[0] * 8 - _d[1] * _across, _a[1] + _d[1] * 8 + _d[0] * _across
    out.append(f"fwd vehicle 3 {num(_x)} {num(_z)} {_yaw} {[o[0] for o in OBJ].index('E')}")
path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "client", "level", "insel_konzept.txt" if CONCEPT else "insel.txt")
with open(path, "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join(out) + "\n")
import lockers  # Schränke an den Zielen (tools/lockers.py)
lockers.add_to(path)
print(f"{len(boxes)} Quader, davon {sum(b[5] in (TREE, 17) for b in boxes)} Bäume; Höhe {H.min():.1f} bis {H.max():.1f} m; "
      f"Wasseranteil {np.mean(H < 0):.0%}; {len(FOOTPRINTS)} Gebäude, {len(BUSHES)} Büsche; {os.path.getsize(path) // 1024} KB")

if sys.argv[-1].endswith(".png"):
    from PIL import Image, ImageDraw
    colors = dict(g=(86, 122, 52), h=(74, 108, 46), e=(120, 84, 52), m=(92, 66, 44), d=(150, 98, 58), a=(125, 125, 122), w=(235, 235, 230),
                  y=(214, 172, 60), s=(196, 178, 124), b=(77, 90, 80), k=(69, 69, 75), l=(125, 124, 129), t=(93, 92, 97), r=(119, 115, 107))
    img = np.array([[colors[c] for c in row] for row in paint], float) * (0.75 + np.clip(level, 0, 30)[..., None] / 60)
    img[psd < 0] = img[psd < 0] * 0.35 + np.array([31, 79, 107]) * 0.65
    k = 3
    im = Image.fromarray(img.clip(0, 255).astype("uint8")).resize((m * k, m * k), 0)
    dr = ImageDraw.Draw(im)

    def P(x, z):
        return (x + HALF) / PAINT * k, (z + HALF) / PAINT * k
    fills = [(160, 160, 155), (130, 90, 50), (220, 190, 110), (235, 220, 160), (110, 108, 100), (30, 80, 25), (90, 105, 50), (195, 195, 190),
             (170, 170, 175), (70, 80, 50), (140, 140, 135), (200, 200, 205), (170, 50, 40), (210, 210, 210), (60, 60, 60), (90, 110, 130), (40, 40, 40)]
    for x, z, w, d, _, mat in boxes:
        r = 2.4 if mat == TREE else 0
        dr.rectangle([*P(x - w / 2 - r, z - d / 2 - r), *P(x + w / 2 + r, z + d / 2 + r)], fill=fills[mat] if mat < len(fills) else fills[TREE])
    for x, z, b in BUSHES:
        cx, cy = P(x, z)
        dr.ellipse([cx - 3, cy - 3, cx + 3, cy + 3], fill=(50, 95, 35))
    for px, py, length, width, angle in SHIPS:
        x, z = W(px, py)
        c, s_ = math.cos(math.radians(angle)), math.sin(math.radians(angle))
        pts = [(x + c * u - s_ * v, z + s_ * u + c * v) for u, v in [(-length / 2, -width / 2), (length / 2, -width / 2), (length / 2, width / 2), (-length / 2, width / 2)]]
        dr.polygon([P(*q) for q in pts], fill=(90, 95, 105))
    for i in range(len(OBJ)):
        for group, col in [(SPAWNS[i], (60, 120, 255)), ([W(*p) for p in BOTSPAWNS[i]], (255, 60, 220)), (GUARDS[i], (255, 50, 40))]:
            for p in group:
                x, y = P(*p)
                dr.ellipse([x - 3, y - 3, x + 3, y + 3], fill=col)
        x, y = P(*objs[i])
        r = OBJ[i][3] / PAINT * k
        dr.ellipse([x - r, y - r, x + r, y + r], outline=(255, 255, 0), width=2)
        dr.text((x - 3, y - 6), OBJ[i][0], fill=(255, 255, 0))
    for v in VEHICLES:
        x, y = P(*W(v[1], v[2]))
        dr.rectangle([x - 5, y - 5, x + 5, y + 5], fill=(0, 230, 230))
    for x, z, _ in NESTS:
        x, y = P(x, z)
        dr.rectangle([x - 4, y - 4, x + 4, y + 4], fill=(255, 140, 0))
    im.save(sys.argv[-1])
