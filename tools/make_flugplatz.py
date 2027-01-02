#!/usr/bin/env python3
"""Erzeugt client/level/flugplatz.txt nach der Konzeptkarte "Militär-Flugplatz".

Aufruf: python tools/make_flugplatz.py [Vorschau.png]      (braucht numpy, für die Vorschau Pillow)

Alle Orte stehen in Pixeln der Draufsicht (linkes Teilbild, 35..637 / 99..698); `W()` rechnet sie in
Meter um. CELL_M ist der Maßstab: Meter je Rasterfeld der Vorlage (32 x 32 Felder).
"""
import math
import os
import random
import sys

import numpy as np

from emplace import nest, settle
from schutz import hall, lamps

CELL_M = 12.0
SIZE = 32 * CELL_M
HALF = SIZE / 2
GRID = 3.0            # Abstand der Höhenpunkte
PAINT = 1.0           # Kantenlänge eines Farbfelds
LAND = 4.0            # normales Gelände; Wasser (Höhe 0) kommt auf dieser Map nicht vor
S = SIZE / 602.0      # Meter je Pixel
rnd = random.Random(1951)


def W(px, py):
    return (px - 35) * S - HALF, (py - 99) / 599 * SIZE - HALF


def line(*pts):
    return [W(*p) for p in pts]


# ------------------------------------------------------------------ Wege und Flächen der Vorlage
ROADS = [
    line((120, 620), (126, 560), (132, 495), (104, 430), (95, 365), (112, 300), (150, 235), (200, 200), (260, 190), (420, 188),
         (480, 183), (543, 190), (552, 240), (552, 300), (572, 370), (582, 430), (565, 490), (530, 550), (480, 592), (420, 616),
         (350, 624), (230, 625), (120, 620)),
    line((543, 190), (530, 140), (490, 125)),
    line((385, 407), (480, 407), (482, 500), (455, 540)),
    line((482, 500), (558, 498)),
    line((260, 625), (278, 650)),
    line((160, 215), (155, 180)),
]
RUNWAY = (331, 200, 369, 617)
PAVED = [RUNWAY, (237, 240, 297, 566), (164, 300, 240, 505), (200, 240, 240, 305), (290, 250, 332, 266), (290, 560, 332, 580), (290, 398, 392, 416)]
CRATERS = [(*W(px, py), r) for px, py, r in [(58, 405, 9), (408, 305, 9), (405, 268, 5), (610, 392, 9), (350, 668, 9), (605, 498, 8), (520, 683, 7)]]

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


def rect_gap(px, pz, r):
    """Abstand zu einem Rechteck in Pixelkoordinaten; innen negativ."""
    (x0, z0), (x1, z1) = W(r[0], r[1]), W(r[2], r[3])
    return np.maximum(np.maximum(x0 - px, px - x1), np.maximum(z0 - pz, pz - z1))


def smooth(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def bank(t):
    """Böschung von 0 bis 1, unten und oben weich auslaufend statt in Stufen."""
    t = np.clip(t, 0, 1)
    return 0.45 * t + 0.55 * smooth(0, 1, t)


def hill(px, py, r_top, r_base, height, squash=1.0):
    x, z = W(px, py)
    d = np.hypot(X - x, (Z - z) * squash)
    return height * bank((r_base - d) / (r_base - r_top))


noise = np.random.default_rng(11).random((n, n))
for _ in range(14):
    noise = (noise + np.roll(noise, 1, 0) + np.roll(noise, -1, 0) + np.roll(noise, 1, 1) + np.roll(noise, -1, 1)) / 5
noise = (noise - noise.mean()) / noise.std() * 0.18

steps = np.maximum(hill(52, 165, 12, 54, 16.0), hill(48, 255, 8, 40, 9.6))   # Nordwesthöhe
rise = np.maximum.reduce([
    hill(225, 92, 14, 56, 9.6),              # Nordhügel
    hill(155, 177, 13, 30, 3.2),             # Kuppe mit Ziel C
])
# Plateau des roten Hauptquartiers, nach Südwesten abfallend
edge = line((425, 60), (425, 185), (430, 240), (462, 292), (520, 322), (680, 330))
ex = np.interp(Z.ravel(), [p[1] for p in edge], [p[0] for p in edge]).reshape(Z.shape)
inside = (X > ex) & (Z < edge[-1][1])
rise = np.maximum(rise, np.where(inside, bank(dist(X, Z, edge) / 38) * 6.4, 0))
rise = np.maximum(rise, steps)
# An den Hängen sanfte Kuppen und Mulden, die Ebene bleibt eben
H = LAND + noise + rise + 0.4 * np.sin(X / 11 + 1.3) * np.sin(Z / 13) * smooth(0.5, 3.0, rise)
for x, z, r in CRATERS:
    d = np.hypot(X - x, Z - z)
    H += 0.5 * np.exp(-((d - r - 0.5) / 2.0) ** 2) - 0.26 * r * (1 - smooth(r * 0.2, r, d))
paved = np.minimum.reduce([rect_gap(X, Z, r) for r in PAVED])
k = 1 - smooth(1.5, 9.0, paved)
H = H * (1 - k) + LAND * k

# ------------------------------------------------------------------ Bauten (Nummern wie BOX_COLORS in level_view.gd)
CONCRETE, WOOD, HOUSE, SANDBAG, ROCK, TREE, TENT, WALL, BARRACK, TRUCK, RUIN, SHELL, CONTAINER, FUEL, FENCE, PLANE = range(16)
boxes, props, FLAKS = [], [], []
THIN = 0.9             # dünnere Zäune übersieht die Wegsuche mit ihrem 2-m-Raster


def box(px, py, w, d, h, mat):
    x, z = W(px, py)
    boxes.append((x, z, w, d, h, mat))


def wall(a, b, h, mat, thick=1.2, seg=4.0):
    """Mauer aus achsparallelen Stücken; schräge Mauern werden zur Treppe wie in der Vorlage."""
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


def prop(kind, px, py, team=0):
    props.append((kind, *W(px, py), team))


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


# Blaues Hauptquartier
for p in [(74, 582), (74, 628), (127, 662)]:
    box(*p, 22, 12, 5, BARRACK)
box(68, 676, 20, 9, 4.5, BARRACK)
wall((35, 545), (110, 545), 2.6, WALL)
wall((144, 545), (182, 545), 2.6, WALL)
wall((182, 545), (229, 592), 2.6, WALL)
wall((229, 592), (229, 610), 2.6, WALL)
wall((229, 640), (229, 697), 2.6, WALL)
tower(168, 562, 0)
tower(178, 672, 0)
box(158, 590, 11, 8, 3, TENT)
box(112, 583, 2.6, 5.5, 2.2, TRUCK)
box(192, 592, 2.6, 5.5, 2.2, TRUCK)
for p in [(214, 604), (157, 690), (104, 690)]:
    box(*p, 2, 2, 1.3, WOOD)

# Blauer Heliport
box(258, 640, 5, 4, 2.6, TENT)
prop("mast", 252, 684)
wall((252, 584), (252, 608), 1.1, SANDBAG, 1.2, 3.0)
wall((308, 640), (328, 650), 1.1, SANDBAG, 1.2, 3.0)

# A: Flakstellung im Südosten
bags(537, 598, 13, (100, 165), (195, 260), (-40, 30))
bags(568, 540, 14, (-80, -10), (15, 75), (105, 170), (195, 260))
tower(568, 540, 1)
aa(553, 612, 0, 0)
aa(520, 640, 0, 1)
aa(603, 470, 0, 5)

# D: Versorgungslager, Tore im Westen und Süden
wall((411, 333), (525, 333), 2.2, FENCE, THIN)
wall((525, 333), (525, 490), 2.2, FENCE, THIN)
wall((411, 333), (411, 394), 2.2, FENCE, THIN)
wall((411, 420), (411, 490), 2.2, FENCE, THIN)
wall((411, 490), (468, 490), 2.2, FENCE, THIN)
wall((496, 490), (525, 490), 2.2, FENCE, THIN)
for p in [(446, 376), (433, 438), (464, 438), (505, 411), (505, 437)]:
    box(*p, 11, 10, 3.2, TENT)
for p in [(503, 353), (503, 372)]:
    box(*p, 17, 8, 5, FUEL)
for p in [(502, 466), (502, 480)]:
    box(*p, 14, 6, 3, CONTAINER)
for p in [(424, 348), (424, 360), (440, 347), (456, 347), (470, 350), (472, 378), (424, 476), (432, 470)]:
    box(*p, 3, 3, rnd.choice([1.4, 2.4]), WOOD)
for p in [(452, 470), (460, 476), (452, 480)]:
    box(*p, 3.4, 3.4, 3.4, CONCRETE)

# Außenlager südlich davon
wall((411, 512), (411, 592), 1.1, WOOD, THIN)
wall((411, 512), (424, 512), 1.1, WOOD, THIN)
wall((411, 592), (448, 592), 1.1, WOOD, THIN)
wall((478, 512), (500, 512), 1.1, WOOD, THIN)
wall((500, 512), (500, 540), 1.1, WOOD, THIN)
box(438, 522, 17, 10, 4, TENT)
box(440, 558, 21, 12, 4.5, BARRACK)
for p in [(487, 524), (430, 580)]:
    box(*p, 5.5, 2.6, 2.2, TRUCK)

# B: Vorfeld mit Hallen, Tower und Radar
hangar(202, 357)
hangar(198, 461)
box(143, 390, 17, 32, 5, BARRACK)
box(182, 283, 9, 9, 20, CONCRETE)
prop("control", 182, 283)
box(223, 262, 26, 16, 6, CONCRETE)
prop("radar", 223, 262)
box(226, 291, 11, 10, 4, CONCRETE)
prop("mast", 152, 330)
wall((206, 236), (272, 236), 2.2, FENCE, THIN)
wall((154, 480), (154, 537), 2.2, FENCE, THIN)
wall((154, 537), (237, 537), 2.2, FENCE, THIN)
for py in (330, 365, 465, 533):
    box(265, py, 5, 1.6, 2.2, PLANE)     # abgestellte Flugzeuge, nur Kulisse
for px, py in [(254, 297), (256, 409), (262, 437)]:
    box(px, py, 5.5, 3, 2.2, TRUCK)
for px, py in [(262, 262), (146, 447)]:
    box(px, py, 2.6, 6, 2.2, TRUCK)
box(212, 518, 9, 3, 2.8, TRUCK)
for p in [(180, 330), (186, 334), (214, 378), (176, 440), (182, 442), (205, 485), (166, 518), (172, 524), (188, 408), (196, 410)]:
    box(*p, 2.6, 2.6, rnd.choice([1.4, 2.6]), WOOD)
for a, b in [((308, 380), (322, 388)), ((308, 436), (322, 428)), ((318, 394), (322, 400)), ((304, 210), (326, 206))]:
    wall(a, b, 1.1, SANDBAG, 1.2, 3.0)
aa(322, 418, 2)

# C: Höhenposten
bags(155, 177, 13.5, (-160, -100), (-60, 0), (30, 75), (115, 170))
aa(134, 160, 3)

# Rotes Hauptquartier
for p, w, d, h in [((562, 143), 32, 27, 7), ((602, 215), 25, 25, 6), ((616, 137), 13, 16, 5)]:
    box(*p, w, d, h, CONCRETE)
prop("mast_roof", 575, 135, 1)
wall((446, 106), (446, 170), 2.6, WALL)
wall((446, 199), (500, 248), 2.6, WALL)
wall((500, 248), (537, 248), 2.6, WALL)
wall((568, 248), (636, 248), 2.6, WALL)
tower(470, 121, 1)
tower(506, 220, 1)
for p, w, d in [((512, 112), 6.5, 3), ((468, 156), 5, 2.6), ((530, 214), 3, 6), ((484, 208), 2.6, 5), ((566, 206), 3, 6)]:
    box(*p, w, d, 2.4, TRUCK)
for p in [(616, 176), (620, 188)]:
    box(*p, 14, 5, 3, CONTAINER)

# Einzelne Stellungen und Felsen
for a, b in [((398, 168), (420, 172)), ((378, 206), (398, 214)), ((112, 384), (112, 412)), ((106, 486), (106, 508)), ((502, 264), (540, 274)),
             ((566, 274), (597, 264)), ((560, 414), (560, 436)), ((594, 426), (618, 428)), ((388, 380), (400, 384)), ((388, 430), (400, 434)),
             ((272, 206), (290, 204))]:
    wall(a, b, 1.1, SANDBAG, 1.2, 3.0)
for px, py in [(65, 505), (222, 130), (443, 668), (580, 640), (408, 222)]:
    for _ in range(4):
        s = rnd.uniform(1.8, 4.2)
        box(px + rnd.uniform(-7, 7), py + rnd.uniform(-7, 7), s, s * rnd.uniform(0.7, 1.2), rnd.uniform(1.2, 3.2), ROCK)

# ------------------------------------------------------------------ Ziele, Sammelpunkte, Posten
# B, C und D stehen wie in der Vorlage, A ist die Flagge unten rechts; die Reihenfolge ist ein Rundweg.
OBJ = [("A", 537, 598, 13, "Flakstellung"), ("D", 473, 407, 14, "Lager"),
       ("B", 296, 407, 15, "Rollfeld"), ("C", 155, 177, 13, "Höhenposten")]
BASE = (116, 611)
PADS = [(278, 663), (500, 152)]       # blauer und roter Heliport
BOTSPAWNS = [[(600, 440), (610, 600)], [(548, 340), (440, 315)], [(205, 408), (285, 215)], [(270, 170), (75, 320)]]
# Art, Ort, Blickrichtung und das Ziel, das vorher erobert sein muss (None = sofort nutzbar)
# Gegenrichtung: Start am roten Hauptquartier, Nachschub der Verteidiger je Ziel von der anderen Seite
REV_BASE = (540, 185)
REV_BOTSPAWNS = [[(420, 618), (470, 650)], [(600, 440), (520, 560)], [(400, 330), (395, 490)], [(75, 320), (125, 275)]]
REV_VEHICLES = [(1, 480, 184, 90), (1, 460, 186, 90)]
VEHICLES = [(1, 168, 627, -90, None), (1, 205, 625, -90, None), (2, *PADS[0], 0, None), (3, 341, 590, 0, 2), (3, 359, 590, 0, 2), (2, *PADS[1], 90, None)]
reserved = [(*W(v[1], v[2]), 5.5) for v in VEHICLES] + [(*W(f[0], f[1]), 4.5) for f in FLAKS] + [(*W(o[1], o[2]), 1.5) for o in OBJ]


def spots(px, py, count, r0, r1, gap):
    """Freie Plätze auf einer Spirale um einen Ort."""
    x, z = W(px, py)
    found = []
    for i in range(600):
        r, a = r0 + (r1 - r0) * math.sqrt(i * 37 % 60 / 60), i * 2.39996
        p = (x + math.cos(a) * r, z + math.sin(a) * r)
        if max(map(abs, p)) > HALF - 4 or any(abs(p[0] - b[0]) < b[2] / 2 + 1 and abs(p[1] - b[1]) < b[3] / 2 + 1 for b in boxes):
            continue
        if any(math.dist(p, q) < gap for q in found) or any(math.hypot(p[0] - q[0], p[1] - q[1]) < q[2] for q in reserved):
            continue
        found.append(p)
        if len(found) == count:
            return found
    raise SystemExit(f"Zu wenig Platz um {px}, {py}")


SPAWNS = [spots(*BASE, 8, 2, 13, 2.6)] + [spots(o[1], o[2], 8, 4, 11, 2.6) for o in OBJ[:-1]]
REV_SPAWNS = spots(*REV_BASE, 8, 2, 13, 2.6)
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

# Bauplätze ebnen, sonst schweben oder versinken Häuser am Hang
for x, z, w, d, h, mat in boxes + [(*W(*p), 21, 21, 0, None) for p in PADS]:
    if max(w, d) >= 7 and min(w, d) >= 5:
        gap = np.maximum(np.abs(X - x) - w / 2, np.abs(Z - z) - d / 2)
        k = 1 - smooth(1.5, 7.0, gap)
        y = float(np.median(H[gap < 2.0]))
        H = H * (1 - k) + y * k
H = np.round(H, 1)

# ------------------------------------------------------------------ Bäume
taken = [(x, z, max(w, d) / 2) for x, z, w, d, _, _ in boxes]
taken += [(x, z, 5) for group in SPAWNS + GUARDS for x, z in group] + [(*W(*p), 5) for group in BOTSPAWNS for p in group]
taken += [(x, z, r + 1) for x, z, r in CRATERS] + reserved


def tree(x, z, gap):
    if max(abs(x), abs(z)) > HALF - 4 or any(math.hypot(x - a, z - b) < r + 2.5 for a, b, r in taken):
        return
    if min(dist(x, z, r) for r in ROADS) < 7 or min(rect_gap(x, z, r) for r in PAVED) < 14:
        return
    boxes.append((x, z, 0.9, 0.9, 6, TREE))
    taken.append((x, z, gap - 2.5))


for tries, x0, y0, x1, y1 in [(60, 38, 102, 110, 290), (14, 240, 102, 300, 150), (10, 395, 102, 435, 160), (26, 38, 470, 95, 535), (10, 38, 330, 80, 390),
                              (30, 595, 270, 634, 370), (12, 535, 340, 556, 480), (34, 590, 520, 634, 692), (22, 480, 640, 570, 692),
                              (10, 380, 640, 430, 692), (8, 130, 420, 150, 440), (6, 200, 555, 300, 600), (8, 375, 440, 405, 600)]:
    for _ in range(tries):
        tree(*W(rnd.uniform(x0, x1), rnd.uniform(y0, y1)), 7.5)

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
paint = np.full((m, m), "g")
paint[jag > 0.82] = "h"
paint[steep > 0.38] = "e"                                   # Böschungen
for x, z, r in CRATERS:
    paint[np.hypot(PX - x, PZ - z) + jag * 2.5 < r + 1] = "m"
for p, r in [((100, 612), 24), ((160, 620), 24), ((520, 165), 34), ((560, 215), 22), ((473, 407), 20), ((455, 545), 20), ((568, 540), 13), ((155, 177), 13), ((537, 598), 12)]:
    x, z = W(*p)
    paint[(np.hypot(PX - x, PZ - z) + jag * 7 < r) & (steep < 0.38)] = "d"
road_p = np.minimum.reduce([dist(PX, PZ, r) for r in ROADS])
paint[road_p + jag * 1.4 < 4.6] = "d"
for r in PAVED:
    paint[rect_gap(PX, PZ, r) + jag * 0.8 < 0] = "a"
for p in [(155, 177), (537, 598)]:                          # betonierte Kreise unter den Flaggen
    x, z = W(*p)
    paint[np.hypot(PX - x, PZ - z) < 7] = "a"


def mark(r, color):
    paint[rect_gap(PX, PZ, r) < 0] = color


# Landebahn: Randlinien, Mittellinie, Schwellen und gelbe Winkel davor
x0, y0, x1, y1 = RUNWAY
for x in (x0 + 1, x1 - 4):
    mark((x, 238, x + 3, 588), "w")
for y in range(275, 560, 24):
    mark((348.5, y, 351.5, y + 13), "w")
for y in (241, 326, 474, 566):
    for x in range(336, 364, 5):
        mark((x, y, x + 2.4, y + 19), "w")
for tip, sign in ((212, 1), (592, 1)):
    x, _ = W(350, 0)
    for i in range(3):
        _, z = W(0, tip + i * 8)
        paint[(np.abs(np.abs(PX - x) - (PZ - z) * sign * 1.3) < 1.1) & (np.abs(PX - x) < 10)] = "y"
# Rollwege: gelbe Leitlinie
for r in [(292, 258, 295, 570), (292, 257, 331, 260), (292, 568, 331, 571), (292, 405.5, 331, 408.5), (369, 405.5, 392, 408.5)]:
    mark(r, "y")
x, z = W(296, 407)
paint[np.abs(np.hypot(PX - x, PZ - z) - 9) < 0.9] = "y"
# Landeplatz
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
    # Nichts auf Asphalt, Rollbahn und Markierungen: Dort rollen die Flugzeuge.
    on_tarmac = lambda x, z: paint[min(m - 1, int((z + HALF) / PAINT)), min(m - 1, int((x + HALF) / PAINT))] in "awy"
    return [b for b in out if b[5] != SANDBAG or not on_tarmac(b[0], b[1])]


def num(v):
    return f"{round(float(v), 2):g}"


def yaw(a, b):
    return round(math.degrees(math.atan2(-(b[0] - a[0]), -(b[1] - a[1]))))


def ground_at(x, z):
    return float(H[min(n - 1, max(0, round((z + HALF) / GRID))), min(n - 1, max(0, round((x + HALF) / GRID)))])


# ------------------------------------------------------------------ Stellungen wie auf der Insel
# Erst hier, damit Wald und Posten bleiben, wie sie waren; nur Bäume direkt an einer Stellung fallen weg.
rows = sandbag_rows(boxes)
solid = [b for b in rows if b[5] != TREE]
tarmac = lambda x, z: paint[min(m - 1, int((z + HALF) / PAINT)), min(m - 1, int((x + HALF) / PAINT))] in "awy"
off_tarmac = lambda x, z: 0.0 if tarmac(x, z) else ground_at(x, z)  # auf Asphalt rollen die Flugzeuge
busy = [(*p, 2.6) for group in SPAWNS + GUARDS + [REV_SPAWNS] for p in group]
busy += [(*W(*p), 2.6) for group in BOTSPAWNS + REV_BOTSPAWNS for p in group]
busy += [(*W(v[1], v[2]), 7) for v in VEHICLES + REV_VEHICLES] + [(*W(o[1], o[2]), 4) for o in OBJ]
# MG (Ort, Blickrichtung): Flakstellung nach Westen, Lager nach Süden, Rollfeld nach Osten, Höhenposten nach Osten
NESTS = []
for p, a in [((512, 596), 90), ((482, 462), 180), ((324, 440), -90), ((177, 197), -90)]:
    NESTS.append((*settle(*W(*p), 2.6, solid, busy, off_tarmac, 0.5, cell=True), a))
    busy.append((*NESTS[-1][:2], 6))
# Roter Panzer am Lager, je Richtung auf der Seite, von der die Angreifer nicht kommen
BOT_TANKS = [(way, *settle(*W(*p), 3.4, solid, busy, off_tarmac, 0.5), a) for way, p, a in [("fwd", (544, 402), 180), ("rev", (396, 424), 90)]]
# Lampen an Zielen, Basen, Hangars und Heliports; sie brennen nur in der Nacht (Reichweite: LAMP_RADIUS im Server)
for p in [(545, 575), (520, 625), (455, 385), (492, 428), (310, 382), (310, 436), (160, 160), (135, 600), (104, 640), (262, 645), (485, 135),
          (200, 305), (350, 572), (560, 180), (612, 206)]:
    props.append(("lamp", *settle(*W(*p), 1.0, solid, busy, off_tarmac, 0.5), 0))
    busy.append((*props[-1][1:3], 1.5))
# In den Hangars hängt je eine unter dem Dach (letzter Wert 1).
props += [("lamp", W(px, py)[0], W(px, py)[1], 1) for px, py in [(202, 357), (198, 461)]]
rows = [b for b in rows if b[5] != TREE or all(math.dist(b[:2], s[:2]) > 4.5 for s in NESTS + [t[1:] for t in BOT_TANKS])]
rows += [b for s in NESTS for b in nest(*s)]

out = ['# Coast Zero – Level "Flugplatz". Erzeugt von tools/make_flugplatz.py, nicht von Hand ändern.', "look fein blender", "fenster",
       f"bounds {num(-HALF)} {num(HALF)} {num(-HALF)} {num(HALF)}", "labels " + " ".join(o[0] for o in OBJ),
       "# grid x0 z0 abstand spalten zeilen, danach je Zeile r: Höhen in Dezimetern",
       f"grid {num(-HALF)} {num(-HALF)} {num(GRID)} {n} {n}"]
out += ["r " + " ".join(str(int(round(v * 10))) for v in row) for row in H]
out += ["# paint kantenlänge spalten zeilen, danach je Zeile p: ein Zeichen je Bodenfeld (nur Optik)", f"paint {num(PAINT)} {m} {m}"]
out += ["p " + "".join(row) for row in paint]
out += ["# box cx cz breite tiefe höhe material"] + ["box " + " ".join(num(v) for v in b) for b in rows]
out += ["# prop art x z seite (nur Optik)"] + [f"prop {k} {num(x)} {num(z)} {team}" for k, x, z, team in props]
objs = [W(o[1], o[2]) for o in OBJ]
out += [f"obj {i} {num(objs[i][0])} {num(objs[i][1])} {o[3]} {o[4]}" for i, o in enumerate(OBJ)]
for i in range(len(OBJ)):
    middle = tuple(np.mean(SPAWNS[i], axis=0))
    out += [f"spawn {i} {num(x)} {num(z)} {yaw((x, z), objs[i])}" for x, z in SPAWNS[i]]
    out += [f"botspawn {i} {num(x)} {num(z)}" for x, z in (W(*p) for p in BOTSPAWNS[i])]
    out += [f"guard {i} {num(x)} {num(z)} {yaw((x, z), middle)}" for x, z in GUARDS[i]]
    out += [f"rev botspawn {i} {num(x)} {num(z)}" for x, z in (W(*p) for p in REV_BOTSPAWNS[i])]
out += [f"rev spawn {len(OBJ) - 1} {num(x)} {num(z)} {yaw((x, z), objs[-1])}" for x, z in REV_SPAWNS]
out += ["# airfield ziel|hq0|hq1 x1 z1 x2 z2 breite: Flugplatz; hier werden Jäger und Hubschrauber des Besitzers versorgt"]
for x0, y0, x1, y1 in PAVED:      # alles Asphaltierte gehört zum Rollfeld (Ziel C)
    (ax, az), (bx, bz) = W((x0 + x1) / 2, y0), W((x0 + x1) / 2, y1)
    out.append(f"airfield 2 {num(ax)} {num(az)} {num(bx)} {num(bz)} {num((x1 - x0) * S)}")
out += ["# vehicle art x z blickrichtung [ziel, das vorher erobert sein muss]"]
# Jede Basis hat ihre Panzer und ihren Hubschrauber.
own = VEHICLES[:3]
out += [("fwd " if v in own else "rev " if v == VEHICLES[5] else "") + f"vehicle {k} {num(W(px, py)[0])} {num(W(px, py)[1])} {a}" + (f" {goal}" if goal is not None else "") for v in VEHICLES for k, px, py, a, goal in [v]]
out += [f"rev vehicle {k} {num(W(px, py)[0])} {num(W(px, py)[1])} {a}" for k, px, py, a in REV_VEHICLES]
out += [f"botvehicle 7 {num(x)} {num(z)} {a}" for x, z, a in NESTS]
path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "client", "level", "flugplatz.txt")
with open(path, "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join(out) + "\n")
import bushes, clutter, lockers, rooms  # tools/rooms.py, clutter.py, bushes.py: begehbare Gebäude, Kulisse und Büsche
rooms.add_to(path)
clutter.add_to(path)
bushes.add_to(path)

# ------------------------------------------------------------------ Geschützte Startbereiche
# Erst hier umgebaut, damit Kulisse und Büsche auf der übrigen Karte bleiben, wo sie waren. Alle Orte in Metern.
# Je Basis eine Halle (Mitte, Breite, Tiefe, Tore): Team 1 steigt zwischen den westlichen Baracken ein, Team 2 östlich des
# großen Gebäudes, wo die Vorlage ein kleines Haus hat. Die Tore zeigen zu Baracken, Gebäuden und Kartenrand.
HALLS = [(-167, 132, 26, 16, {"n": [-7, 7], "s": [0]}), (176, -167, 16, 26, {"n": [0], "s": [0], "w": [0]})]
GANG = 5               # Platz ringsum für Gang und Blenden
# Die beiden Baracken rücken nach außen und machen der Halle Platz (Ort in der Vorlage, neuer Ort in Metern).
SHIFTED = [((74, 582), (-167, 106)), ((74, 628), (-167, 158))]
SMALL_HOUSE = (616, 137)
HQS = [(0, -190, 100, -136, 164), (1, 140, -190, 190, -132)]      # Sperrzonen
# Die Panzer stehen vor der Halle in einer Reihe und fahren geradeaus ab.
MOVED = [("fwd vehicle 1", (168, 627), (-144.5, 127.5), "-90"), ("fwd vehicle 1", (205, 625), (-144.5, 138), "-90"),
         ("rev vehicle 1", (480, 184), (150, -145.5), "90"), ("rev vehicle 1", (460, 186), (150, -134.5), "90")]
# Flugfeldzaun vor der Südwestbasis: Ohne ihn hätte Team 1 zum Rollfeld gut 50 m weniger zu laufen als Team 2.
# Hinein geht es durch die Wachbaracke und nördlich davon oder um das Ostende des Südzauns; bis zur Landebahn bleiben 22 m.
FENCES = [((-116.09, 52.3), (-116.09, 11.4)),      # verlängert den Zaun an der Halle bis zur Baracke
          ((-98.3, 89.2), (-98.3, 92)),            # schließt die Lücke zwischen Zaun und Mauer der Basis
          ((-72.8, 117.4), (-25, 117.4))]          # von der Mauer südlich an Vorfeld und Rollweg entlang
first = len(boxes)
for (x0, z0), (x1, z1) in FENCES:
    count = max(1, round(math.dist((x0, z0), (x1, z1)) / 8))      # kurze Stücke folgen dem Boden
    w, d = abs(x1 - x0) / count, abs(z1 - z0) / count
    boxes += [(x0 + (x1 - x0) * (i + 0.5) / count, z0 + (z1 - z0) * (i + 0.5) / count, max(w, THIN), max(d, THIN), 2.2, FENCE) for i in range(count)]


def outside(x, z, area):
    """Abstand zu einem Rechteck (Mitte, Breite, Tiefe) in Metern; innen negativ."""
    return np.maximum(np.abs(x - area[0]) - area[2] / 2, np.abs(z - area[1]) - area[3] / 2)


aprons = [(x, z, w + 2 * GANG, d + 2 * GANG) for x, z, w, d, _ in HALLS]
for area in [(-167, 132, 36, 64), aprons[1]]:      # ebener Grund, im Südwesten samt den Baracken
    k = 1 - smooth(1.0, 7.0, outside(X, Z, area))
    H = H * (1 - k) + float(np.median(H[k == 1])) * k
H = np.round(H, 1)
for area in [(-159, 132, 50, 40), (156, -140, 38, 20), (161, -167, 5, 34)]:      # Erde: Höfe und Gang an der Hallenwand
    paint[outside(PX, PZ, area) + jag * 5 < 1] = "d"
for area in aprons:
    paint[outside(PX, PZ, area) + jag * 0.8 < 0] = "a"
shelter, roofs, yards = [], [], []
for spec in HALLS:
    for into, part in zip((shelter, roofs, yards), hall(*spec)):
        into.append(part) if into is yards else into.extend(part)
boxes += shelter


def to_gate(spot, spec):
    """Blick vom Startplatz zum nächsten Tor der Halle."""
    x, z, w, d, doors = spec
    gates = [(x + u, z + (-d if s == "n" else d) / 2) if s in "ns" else (x + (-w if s == "w" else w) / 2, z + u) for s in doors for u in doors[s]]
    return yaw(spot, min(gates, key=lambda g: math.dist(g, spot)))


SPAWNS[0], REV_SPAWNS = yards
with open(path, encoding="utf-8") as f:
    lines = [t for t in f.read().splitlines() if not t.startswith(("r ", "p ", "spawn 0 ", f"rev spawn {len(OBJ) - 1} "))]
for kind, old, new, tail in MOVED:
    i = next(i for i, t in enumerate(lines) if t.startswith(f"{kind} {num(W(*old)[0])} {num(W(*old)[1])} "))
    lines[i] = f"{kind} {num(new[0])} {num(new[1])} {tail}"
for head, rows in [("grid ", ["r " + " ".join(str(int(round(v * 10))) for v in row) for row in H]), ("paint ", ["p " + "".join(row) for row in paint])]:
    i = next(i for i, t in enumerate(lines) if t.startswith(head)) + 1
    lines[i:i] = rows


def part_of(line, x, z, w, d):
    t = line.split()
    return t[0] in ("box", "roof") and abs(float(t[1]) - x) <= w / 2 and abs(float(t[2]) - z) <= d / 2


lines = [t for t in lines if not any(part_of(t, *W(*old), 22, 12) for old, _ in SHIFTED) and not part_of(t, *W(*SMALL_HOUSE), 13, 16)]
lines += ["# Geschützte Startbereiche und ihre Sperrzonen"]
lines += [f"{line} {num(x)} {num(z)} {to_gate((x, z), spec)}" for line, yard, spec in zip(("spawn 0", f"rev spawn {len(OBJ) - 1}"), yards, HALLS) for x, z in yard]
lines += ["box " + " ".join(num(v) for v in b) for b in boxes[first:]] + ["roof " + " ".join(num(v) for v in r) for r in roofs]
lines += [lamps(*spec[:4]) for spec in HALLS]
ground = bushes.parse(lines)
for _, (x, z) in SHIFTED:
    lines += rooms.room(ground, ground["boxes"], x, z, 22, 12, 5, BARRACK)
# In der Gegenrichtung tauschen die Teams die Basen.
lines += [f"{way} hq {team ^ swap} " + " ".join(map(num, area)) for way, swap in (("fwd", 0), ("rev", 1)) for team, *area in HQS]
# Kulisse und Büsche an den Hallen, den versetzten Baracken und bei den Panzern fallen weg.
built = aprons + [(*new, 32, 20) for _, new in SHIFTED]
fresh = bushes.parse(lines)
inside_clutter = False


def in_the_way(line):
    global inside_clutter
    inside_clutter = (inside_clutter or line == clutter.BEGIN) and line != clutter.END
    t = line.split()
    if bushes.is_bush(line):
        return not bushes.spot(fresh, float(t[2]), float(t[3]), [])
    if not inside_clutter or t[0] != "box":
        return False
    x, z = float(t[1]), float(t[2])
    return any(math.dist((x, z), m[2]) < 6.5 for m in MOVED) or any(outside(x, z, area) < 1 for area in built)


lines = [t for t in lines if not in_the_way(t)]
with open(path, "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join(lines) + "\n")
lockers.add_to(path)
print(f"{len(boxes)} Quader, davon {sum(b[5] == TREE for b in boxes)} Bäume; Höhe {H.min():.1f} bis {H.max():.1f} m; {os.path.getsize(path) // 1024} KB")

if len(sys.argv) > 1:
    from PIL import Image, ImageDraw
    colors = dict(g=(86, 122, 52), h=(74, 108, 46), e=(120, 84, 52), m=(92, 66, 44), d=(150, 98, 58), a=(125, 125, 122), w=(235, 235, 230), y=(214, 172, 60))
    img = np.array([[colors[c] for c in row] for row in paint], float) * (0.75 + np.clip(level, 0, 20)[..., None] / 40)
    k = 4
    im = Image.fromarray(img.clip(0, 255).astype("uint8")).resize((m * k, m * k), 0)
    dr = ImageDraw.Draw(im)

    def P(x, z):
        return (x + HALF) / PAINT * k, (z + HALF) / PAINT * k
    fills = [(160, 160, 155), (130, 90, 50), (220, 190, 110), (235, 220, 160), (110, 108, 100), (30, 80, 25), (90, 105, 50), (195, 195, 190),
             (170, 170, 175), (70, 80, 50), (140, 140, 135), (200, 200, 205), (170, 50, 40), (210, 210, 210), (60, 60, 60), (90, 110, 130)]
    gone = [W(*old) for old, _ in SHIFTED] + [W(*SMALL_HOUSE)]
    for x, z, w, d, _, mat in [b for b in boxes if b[:2] not in gone] + [(*new, 22, 12, 5, BARRACK) for _, new in SHIFTED] + [r[:6] for r in roofs]:
        r = 3.2 if mat == TREE else 0
        dr.rectangle([*P(x - w / 2 - r, z - d / 2 - r), *P(x + w / 2 + r, z + d / 2 + r)], fill=fills[mat])
    for i in range(len(OBJ)):
        for group, col in [(SPAWNS[i], (60, 120, 255)), ([W(*p) for p in BOTSPAWNS[i]], (255, 60, 220)), (GUARDS[i], (255, 50, 40))]:
            for p in group:
                x, y = P(*p)
                dr.ellipse([x - 4, y - 4, x + 4, y + 4], fill=col)
        x, y = P(*objs[i])
        r = OBJ[i][3] / PAINT * k
        dr.ellipse([x - r, y - r, x + r, y + r], outline=(255, 255, 0), width=2)
    parked = {W(*old): new for _, old, new, _ in MOVED}
    for v in VEHICLES + REV_VEHICLES:
        x, y = P(*parked.get(W(v[1], v[2]), W(v[1], v[2])))
        dr.rectangle([x - 6, y - 6, x + 6, y + 6], fill=(0, 230, 230))
    im.save(sys.argv[1])
