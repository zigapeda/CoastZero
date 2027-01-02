#!/usr/bin/env python3
"""Erzeugt client/level/flusstal.txt nach der Konzeptkarte.

Aufruf: python tools/make_flusstal.py [Vorschau.png]      (braucht numpy, für die Vorschau Pillow)

Alle Orte stehen in Pixeln der Draufsicht (linkes Teilbild, 35..637 / 99..698); `W()` rechnet sie in
Meter um. CELL_M ist der Maßstab: Meter je Rasterfeld der Vorlage (32 x 32 Felder).
"""
import math
import os
import random
import sys

import numpy as np

from emplace import nest, settle
from schutz import hall, lamps, panels

CELL_M = 12.0
SIZE = 32 * CELL_M
HALF = SIZE / 2
EAST = 48.0           # so viel reicht die Map im Osten über die Vorlage hinaus, für die Halle der roten Basis
XMAX = HALF + EAST
GRID = 3.0            # Abstand der Höhenpunkte
PAINT = 1.0           # Kantenlänge eines Farbfelds
LAND = 4.0            # normales Gelände über dem Wasserspiegel (0)
S = SIZE / 602.0      # Meter je Pixel
rnd = random.Random(1944)


def W(px, py):
    return (px - 35) * S - HALF, (py - 99) / 599 * SIZE - HALF


def px(x, z):
    """Gegenrichtung von W(), für Orte östlich der Vorlage, die in Metern feststehen."""
    return (x + HALF) / S + 35, (z + HALF) * 599 / SIZE + 99


def line(*pts):
    return [W(*p) for p in pts]


# ------------------------------------------------------------------ Linien der Vorlage
RIVER = line((146, 60), (150, 99), (158, 150), (180, 200), (215, 240), (265, 270), (320, 300), (350, 340), (356, 398),
             (356, 440), (385, 490), (440, 525), (490, 552), (520, 590), (530, 640), (528, 698), (528, 740))
ROADS = [
    line((115, 612), (122, 560), (125, 490), (105, 440), (95, 380), (112, 320), (178, 262), (240, 211), (290, 190), (411, 187),
         (500, 187), (556, 195), (552, 250), (552, 310), (578, 360), (580, 420), (560, 480), (512, 545), (456, 586), (400, 614),
         (300, 625), (200, 625), (115, 612)),
    line((285, 398), (430, 398), (478, 404)),
    line((335, 612), (335, 550)),
    line((552, 190), (530, 130), (490, 120)),
    line((350, 190), (350, 215)),
]
TRENCHES = [
    line((402, 130), (411, 195), (430, 250), (468, 292), (552, 318), (590, 322)),
    line((140, 492), (175, 496), (215, 515), (250, 545), (300, 553)),
]
CRATERS = [W(*p) for p in [(365, 133), (408, 305), (610, 392), (58, 405), (277, 483), (350, 670)]]

BRIDGE_Y = LAND + 0.8


def deck_between(a, b, width, y):
    (x0, z0), (x1, z1) = W(*a), W(*b)
    return ((x0 + x1) / 2, (z0 + z1) / 2, math.hypot(x1 - x0, z1 - z0), width, math.degrees(math.atan2(z1 - z0, x1 - x0)), y)


STONE = deck_between((306, 398), (406, 398), 12, BRIDGE_Y)
WOOD_NW = deck_between((170, 269), (247, 206), 8, BRIDGE_Y)
WOOD_SE = deck_between((443, 595), (529, 532), 8, BRIDGE_Y)
DECKS = [STONE, WOOD_NW, WOOD_SE,
         (*W(333, 293), 13, 3.5, 90, 1.0), (*W(352, 293), 13, 3.5, 90, 1.0)]  # Stege am Depot

# ------------------------------------------------------------------ Gelände
n = int(SIZE / GRID) + 1
axis = np.arange(n) * GRID - HALF
more = int(EAST / GRID)
nx = n + more
X, Z = np.meshgrid(np.arange(nx) * GRID - HALF, axis)


def dist(px, pz, pts):
    best = np.full(np.shape(px), 1e9)
    for (ax, az), (bx, bz) in zip(pts, pts[1:]):
        dx, dz = bx - ax, bz - az
        t = np.clip(((px - ax) * dx + (pz - az) * dz) / (dx * dx + dz * dz), 0, 1)
        best = np.minimum(best, np.hypot(px - ax - t * dx, pz - az - t * dz))
    return best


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


noise = np.random.default_rng(7).random((n, n))
for _ in range(14):
    noise = (noise + np.roll(noise, 1, 0) + np.roll(noise, -1, 0) + np.roll(noise, 1, 1) + np.roll(noise, -1, 1)) / 5
noise = (noise - noise.mean()) / noise.std() * 0.18
noise = np.pad(noise, ((0, 0), (0, more)), "wrap")     # die Vorlage behält ihre Höhen, das Rauschen ist periodisch

rise = np.maximum.reduce([
    hill(214, 382, 30, 66, 9.6),             # Burghügel
    hill(48, 235, 22, 58, 9.6),              # Nordwesthügel
    hill(55, 110, 26, 62, 6.4),
    hill(245, 95, 30, 72, 8.0, 0.9),         # Nordhügel
])
# Plateau der roten Basis: rechts oberhalb des Schützengrabens
edge = line((425, 60), (428, 180), (452, 245), (490, 278), (552, 296), (680, 300), (800, 300))
ex = np.interp(Z.ravel(), [p[1] for p in edge], [p[0] for p in edge]).reshape(Z.shape)
inside = (X > ex) & (Z < edge[-1][1])
rise = np.maximum(rise, np.where(inside, bank(dist(X, Z, edge) / 22) * 3.2, 0))
# An den Hängen sanfte Kuppen und Mulden, die Ebene bleibt eben
H = LAND + noise + rise + 0.4 * np.sin(X / 11 + 1.3) * np.sin(Z / 13) * smooth(0.5, 3.0, rise)

road_d = np.minimum.reduce([dist(X, Z, r) for r in ROADS])
for t in TRENCHES:
    depth = 1.7 * (1 - smooth(1.0, 4.2, dist(X, Z, t)))
    H -= depth * smooth(4.0, 7.0, road_d)     # Straßen queren auf einem Damm
for x, z in CRATERS:
    d = np.hypot(X - x, Z - z)
    H += 0.5 * np.exp(-((d - 9.5) / 2.0) ** 2) - 2.4 * (1 - smooth(2.0, 9.0, d))

river_d = dist(X, Z, RIVER)
H = -3.0 + (H + 3.0) * smooth(7, 21, river_d)
for cx, cz, length, width, a, y in DECKS[:3]:
    # Auffahrten auf Brückenhöhe
    for side in (-1, 1):
        ox = cx + side * math.cos(math.radians(a)) * length / 2
        oz = cz + side * math.sin(math.radians(a)) * length / 2
        k = 1 - smooth(5, 15, np.hypot(X - ox, Z - oz))
        H = H * (1 - k) + (y - 0.1) * k

# ------------------------------------------------------------------ Bauten
CONCRETE, WOOD, HOUSE, SANDBAG, ROCK, TREE, TENT, WALL, BARRACK, TRUCK, RUIN = range(11)
boxes, props = [], []


def box(px, py, w, d, h, mat):
    x, z = W(px, py)
    boxes.append((x, z, w, d, h, mat))


def wall(a, b, h, mat, thick=1.2, seg=4.0, skip=()):
    """Mauer aus achsparallelen Stücken; schräge Mauern werden zur Treppe wie in der Vorlage."""
    (x0, z0), (x1, z1) = W(*a), W(*b)
    count = max(1, round(math.hypot(x1 - x0, z1 - z0) / seg))
    dx, dz = (x1 - x0) / count, (z1 - z0) / count
    if min(abs(x1 - x0), abs(z1 - z0)) < 0.7 and not skip:
        boxes.append(((x0 + x1) / 2, (z0 + z1) / 2, max(abs(x1 - x0), thick), max(abs(z1 - z0), thick), h, mat))
        return
    for i in range(count):
        if i not in skip:
            boxes.append((x0 + dx * (i + 0.5), z0 + dz * (i + 0.5), max(abs(dx), thick), max(abs(dz), thick), h, mat))


# Sandsäcke: für die Platzwahl zählen die breiten Quader; ausgegeben werden sie als lückenlose Würfelreihe
# entlang der Mauerlinie bzw. des Ringbogens (siehe sandbag_rows).
SANDBAG_H = 0.9
SANDBAG_LINES, SANDBAG_ARCS, SANDBAG_FROM = [], [], set()
_wall_boxes = wall


def wall(a, b, h, mat, thick=1.2, seg=4.0, skip=()):
    start = len(boxes)
    _wall_boxes(a, b, h, mat, thick, seg, skip)
    if mat == SANDBAG:
        SANDBAG_FROM.update(range(start, len(boxes)))
        (x0, z0), (x1, z1) = W(*a), W(*b)
        count = max(1, round(math.hypot(x1 - x0, z1 - z0) / seg))
        dx, dz = (x1 - x0) / count, (z1 - z0) / count
        if not skip:
            SANDBAG_LINES.append(((x0, z0), (x1, z1)))
            return
        # Ausgesparte Stücke bleiben Durchgänge.
        for i in range(count):
            if i not in skip:
                SANDBAG_LINES.append(((x0 + dx * i, z0 + dz * i), (x0 + dx * (i + 1), z0 + dz * (i + 1))))


def tower(px, py, team):
    x, z = W(px, py)
    for sx in (-1.6, 1.6):
        for sz in (-1.6, 1.6):
            boxes.append((x + sx, z + sz, 0.5, 0.5, 5.0, WOOD))
    props.append(("tower", x, z, team))


# Blaue Basis
for p in [(74, 582), (74, 628), (127, 660)]:
    box(*p, 22, 12, 5, BARRACK)
box(66, 677, 14, 8, 4, BARRACK)
wall((35, 545), (108, 545), 2.6, WALL)
wall((142, 545), (182, 545), 2.6, WALL)
wall((182, 545), (229, 592), 2.6, WALL)
wall((229, 592), (229, 611), 2.6, WALL)
wall((229, 638), (229, 697), 2.6, WALL)
tower(167, 560, 0)
tower(221, 684, 0)
box(160, 588, 9, 7, 3, TENT)
box(113, 585, 2.6, 5.5, 2.2, TRUCK)
box(196, 588, 2.6, 5.5, 2.2, TRUCK)
box(203, 690, 5.5, 2.6, 2.2, TRUCK)
for p in [(214, 606), (157, 690), (106, 690)]:
    box(*p, 2, 2, 1.3, WOOD)
box(260, 640, 4, 3, 2.6, TENT)
props.append(("mast", *W(250, 686), 0))

# A: Dorf
box(297, 522, 9, 6, 2.4, WOOD)
for p, w, d in [((346, 514), 9, 7), ((376, 541), 9, 8), ((286, 581), 8, 8), ((322, 588), 8, 9), ((361, 588), 8, 9)]:
    box(*p, w, d, 4.2, HOUSE)
box(389, 577, 5, 5, 3, WOOD)
wall((376, 600), (412, 600), 1.1, WOOD, 0.4)
wall((412, 566), (412, 600), 1.1, WOOD, 0.4)
wall((268, 566), (268, 597), 1.1, WOOD, 0.4)
wall((268, 597), (290, 597), 1.1, WOOD, 0.4)
for p in [(318, 545), (352, 560), (330, 528)]:
    box(*p, 1.6, 1.6, 1.2, WOOD)

# B: Steinbrücke mit vier Ecktürmen und Brüstung
bx, bz, blen, bwidth = STONE[:4]
for x in (bx - 27, bx + 27):
    for z in (bz - 9.2, bz + 9.2):
        boxes.append((x, z, 5.5, 5.5, 7, RUIN))
        props.append(("cap", x, z, 0))
for z in (bz - bwidth / 2 + 0.4, bz + bwidth / 2 - 0.4):
    boxes.append((bx, z, 48, 0.7, 1.1, RUIN))
for x, z in [(bx - 8, bz + 3.9), (bx + 8, bz - 3.9)]:
    boxes.append((x, z, 1.0, 2.6, 1.1, SANDBAG))  # Mitte bleibt für Panzer frei

# Burgruine: Ostseite zur Brücke hin eingestürzt
cx0, cx1, cy0, cy1 = 189, 241, 350, 416
for a, b, skip in [((cx0, cy0), (cx1, cy0), (4,)), ((cx0, cy1), (cx1, cy1), (3,)), ((cx0, cy0), (cx0, cy1), (6,)), ((cx1, cy0), (cx1, cy1), (4, 5, 6))]:
    (x0, z0), (x1, z1) = W(*a), W(*b)
    count = 8 if x0 != x1 else 10
    for i in range(count):
        if i in skip:
            continue
        t = (i + 0.5) / count
        w, d = (abs(x1 - x0) / count, 2) if x0 != x1 else (2, abs(z1 - z0) / count)
        boxes.append((x0 + (x1 - x0) * t, z0 + (z1 - z0) * t, w, d, rnd.choice([3.0, 4.0, 5.0, 6.0]), RUIN))
for p in [(205, 372), (222, 398), (210, 402)]:
    box(*p, 3, 1.2, 1.4, RUIN)
for p in [(254, 374), (266, 382), (258, 396), (278, 376), (272, 392)]:
    s = rnd.uniform(1.4, 2.6)
    box(*p, s, s, 1.2, ROCK)
props.append(("mast", *W(150, 350), 0))

# D: Waldlager
for p in [(445, 374), (500, 374), (467, 438), (508, 408), (508, 436)]:
    box(*p, 7, 6, 3, TENT)
for p in [(474, 378), (490, 428), (450, 415)]:
    box(*p, 1.6, 1.6, 1.2, WOOD)

# E: Depot am Fluss
box(322, 243, 15, 22, 6, BARRACK)
box(379, 231, 9, 12, 4.5, BARRACK)
wall((304, 214), (337, 214), 2.0, WALL)
wall((364, 214), (394, 214), 2.0, WALL)
wall((394, 214), (394, 248), 2.0, WALL)
wall((394, 268), (394, 279), 2.0, WALL)
wall((372, 279), (394, 279), 2.0, WALL)
for p in [(376, 262), (381, 268), (358, 268)]:
    box(*p, 1.8, 1.8, 1.5, WOOD)

# Rote Basis
for p, w, d, h in [((566, 143), 26, 24, 6), ((604, 215), 22, 20, 5.5), ((616, 135), 12, 14, 5)]:
    box(*p, w, d, h, CONCRETE)
props.append(("mast_roof", *W(575, 135), 1))
wall((446, 106), (446, 168), 2.6, WALL)
wall((449, 200), (500, 248), 2.6, WALL)
wall((500, 248), (537, 248), 2.6, WALL)
wall((560, 253), (630, 253), 2.6, WALL)     # endet an der Blende vor dem Westtor der Halle
tower(470, 121, 1)
tower(509, 221, 1)
for p, w, d in [((507, 112), 6.5, 3), ((505, 156), 6.5, 3), ((470, 155), 5, 2.6), ((534, 208), 3, 6), ((484, 213), 2.6, 5)]:
    box(*p, w, d, 2.4, TRUCK)
for p in [(618, 172), (528, 240), (630, 188)]:
    box(*p, 4, 2.4, 2.2, WOOD)

# Einzelne Wachtürme, Sandsäcke
tower(141, 250, 1)
tower(548, 556, 1)
for a, b in [((332, 156), (332, 178)), ((378, 163), (395, 163)), ((117, 378), (117, 428)), ((84, 398), (112, 398)), ((145, 528), (166, 508)),
             ((560, 414), (560, 436)), ((562, 414), (590, 414)), ((597, 425), (618, 425)), ((308, 641), (328, 648)), ((342, 640), (366, 645)),
             ((253, 584), (253, 608)), ((503, 264), (540, 274)), ((566, 274), (597, 264))]:
    wall(a, b, 1.1, SANDBAG, 1.0, 3.0)

# ------------------------------------------------------------------ Ziele, Sammelpunkte, Posten
OBJ = [(335, 550, 13, "Dorf"), (356, 398, 14, "Steinbrücke"), (215, 384, 13, "Burgruine"), (478, 404, 14, "Waldlager"), (350, 250, 13, "Depot")]
# Je Basis steigt man in einer Betonhalle ein (Mitte, Breite, Tiefe, Tore, in Metern): Team 1 südlich der Straße, Team 2 östlich
# der Betonbauten. Nicht weiter von den Zielen weg: Wer alle Ziele verloren hat, muss in 30 Sekunden wieder an einem stehen.
HALLS = [(-95, 172, 26, 16, {"n": [-7, 7], "s": [0]}), (205, -94, 26, 16, {"n": [0], "s": [0], "w": [4]})]
GANG = 5                # Platz ringsum für Gang und Blenden
HALL_PARTS = [hall(*spec) for spec in HALLS]     # je Halle Quader, Dächer, Startplätze
# Längere Blenden dort, wo man von Dorf, Waldlager und Burghügel schräg an ihnen vorbei in ein Tor sähe
BLINDS = panels((-97, 160), (-93, 160)) + panels((-83, 160), (-78, 160)) + panels((188, -85), (188, -82.5)) + panels((192.5, -82), (200, -82))
LABELS = "A B C D E"  # C fehlt in der Vorlage und ist hier die Burgruine
SPAWNS = [
    [px(*p) for p in HALL_PARTS[0][2]],
    [(318, 556), (326, 566), (340, 570), (350, 578), (312, 566), (304, 560), (345, 540), (322, 535)],
    [(300, 392), (300, 398), (300, 404), (307, 392), (307, 398), (307, 404), (314, 395), (314, 401)],
    [(288, 390), (288, 398), (288, 406), (280, 394), (280, 402), (274, 408), (294, 402), (294, 394)],
    [(424, 394), (424, 402), (432, 390), (432, 398), (432, 406), (440, 394), (440, 402), (418, 398)],
]
BOTSPAWNS = [[(262, 445), (200, 470)], [(440, 335), (425, 480)], [(130, 325), (190, 475)], [(590, 335), (600, 470)], [(300, 150), (425, 215)]]
GUARDS = [
    [(335, 541), (326, 553), (345, 552), (308, 535), (318, 575), (341, 578), (362, 560), (300, 562), (340, 600), (360, 528), (280, 555), (392, 560)],
    [(356, 392), (348, 403), (366, 400), (334, 394), (334, 402), (380, 394), (380, 402), (318, 398), (396, 398), (300, 388), (300, 408), (412, 400)],
    [(215, 377), (207, 386), (223, 385), (199, 361), (231, 362), (198, 404), (233, 405), (247, 385), (180, 384), (215, 426), (215, 341), (250, 408)],
    [(478, 395), (470, 408), (488, 412), (460, 392), (456, 404), (484, 384), (492, 396), (480, 422), (462, 422), (440, 392), (494, 440), (440, 410)],
    [(350, 241), (342, 252), (358, 254), (366, 245), (350, 222), (350, 268), (366, 270), (346, 208), (380, 254), (402, 240), (402, 270), (345, 276)],
]
PAD = 206, -148         # Landeplatz der roten Basis
VEHICLES = [(1, 140, 632, -90), (1, 200, 628, -90), (2, 280, 664, 0)]     # die Panzer zwischen Halle und Straße
# Gegenrichtung: Start in der roten Basis, Nachschub der Verteidiger je Ziel von der anderen Seite
REV_SPAWNS = [px(*p) for p in HALL_PARTS[1][2]]
REV_BOTSPAWNS = [[(250, 625), (200, 612)], [(262, 445), (310, 500)], [(130, 325), (190, 475)], [(425, 480), (600, 470)], [(300, 150), (255, 200)]]
# Nördlich und südlich der Blende am Westtor steht je ein Panzer, der südliche nah am Ausgang: Nur mit beiden holen Bots ein Ziel zurück, bevor nach 30 s ohne Ziel die Runde endet.
REV_VEHICLES = [("vehicle", 1, *px(186, -78), 125), ("vehicle", 1, *px(174, -100), 90), ("vehicle", 2, *px(*PAD), 90),
                ("botvehicle", 1, 330, 190, -90), ("botvehicle", 2, 375, 196, -90)]

# Bauplätze ebnen, sonst schweben oder versinken Häuser am Hang
for x, z, w, d, h, mat in boxes:
    if max(w, d) >= 7 and min(w, d) >= 5 and mat != RUIN:
        gap = np.maximum(np.abs(X - x) - w / 2, np.abs(Z - z) - d / 2)
        k = 1 - smooth(1.5, 7.0, gap)
        y = max(1.5, float(np.median(H[gap < 2.0])))
        H = H * (1 - k) + y * k
# Ebener Grund für die Hallen samt Gang


def outside(x, z, area):
    """Abstand zu einem Rechteck (Mitte, Breite, Tiefe) in Metern; innen negativ."""
    return np.maximum(np.abs(x - area[0]) - area[2] / 2, np.abs(z - area[1]) - area[3] / 2)


APRONS = [(x, z, w + 2 * GANG, d + 2 * GANG) for x, z, w, d, _ in HALLS]
for area in APRONS:
    k = 1 - smooth(1.0, 13.0, outside(X, Z, area))
    H = H * (1 - k) + float(np.median(H[k == 1])) * k
for parts in HALL_PARTS:
    boxes += parts[0]
boxes += BLINDS
# Sperrzonen (Seite, x0, z0, x1, z1): Halle, Gang und Blenden
HQS = [(0, -119.6, 153.3, -74.3, 192), (1, 184, -112, 226, -78.5)]
H = np.round(H, 1)

# ------------------------------------------------------------------ Bäume
taken = [(x, z, max(w, d) / 2) for x, z, w, d, _, _ in boxes]
taken += [(*W(px, py), 5) for group in SPAWNS + BOTSPAWNS + GUARDS for px, py in group]
taken += [(*W(v[1], v[2]), 7) for v in VEHICLES] + [(*W(o[0], o[1]), 6) for o in OBJ]
taken += [(x, z, 9) for x, z in CRATERS]


def tree(x, z, gap, east=HALF):
    if not (4 - HALF < x < east - 4 and abs(z) < HALF - 4) or any(math.hypot(x - a, z - b) < r + 2.5 for a, b, r in taken):
        return False
    if min(dist(x, z, r) for r in ROADS) < 7 or dist(x, z, RIVER) < 19 or min(dist(x, z, t) for t in TRENCHES) < 5:
        return False
    boxes.append((x, z, 0.9, 0.9, 6, TREE))
    taken.append((x, z, gap - 2.5))
    return True


def grove(count, x0, y0, x1, y1, gap=7.5):
    for _ in range(count * 12):
        if count <= 0:
            return
        count -= tree(*W(rnd.uniform(x0, x1), rnd.uniform(y0, y1)), gap)


# Ring um das Waldlager, zur Brücke hin offen
ox, oz = W(480, 405)
for radius in (41, 49, 57):
    for k in range(int(radius * 2 * math.pi / 8)):
        a = k * 8 / radius
        if abs(math.atan2(math.sin(a - math.pi), math.cos(a - math.pi))) > 0.38:
            tree(ox + math.cos(a) * radius + rnd.uniform(-1.5, 1.5), oz + math.sin(a) * radius + rnd.uniform(-1.5, 1.5), 6.5)
grove(22, 38, 102, 125, 215)
grove(6, 38, 260, 85, 290)
grove(14, 172, 100, 262, 178)
grove(16, 38, 470, 100, 535)
grove(12, 440, 625, 508, 692)
grove(44, 560, 480, 634, 692)
grove(12, 545, 570, 600, 690)
grove(9, 592, 280, 634, 350)
for p in [(263, 318), (215, 300), (400, 556), (420, 113), (290, 330)]:
    tree(*W(*p), 7)
# Der Streifen östlich der Vorlage, zuletzt, damit der übrige Wald stehen bleibt: Wald, zur Basis hin lichter
taken += [(200, z, 9) for z in range(-160, -60, 8)] + [(*PAD, 13)]
for count, x0, z0, x1, z1 in [(7, 194, -188, 236, -166), (7, 222, -160, 236, -70), (12, 192, -58, 236, 0), (13, 190, 0, 236, 90), (26, 190, 90, 236, 188)]:
    for _ in range(count * 12):
        if count <= 0:
            break
        count -= tree(rnd.uniform(x0, x1), rnd.uniform(z0, z1), 7.5, XMAX)

# ------------------------------------------------------------------ Bodenfarben
m = int(SIZE / PAINT)
pa = (np.arange(m) + 0.5) * PAINT - HALF
mx = m + int(EAST / PAINT)
PX, PZ = np.meshgrid((np.arange(mx) + 0.5) * PAINT - HALF, pa)
gi = np.clip(((PX + HALF) / GRID).astype(int), 0, nx - 2)
gj = np.clip(((PZ + HALF) / GRID).astype(int), 0, n - 2)
quad = np.stack([H[gj, gi], H[gj, gi + 1], H[gj + 1, gi], H[gj + 1, gi + 1]])
steep = (quad.max(0) - quad.min(0)) / GRID
level = quad.mean(0)
jag = np.pad(np.random.default_rng(3).random((m, m)), ((0, 0), (0, mx - m)), "wrap")
paint = np.full((m, mx), "g")
paint[jag > 0.82] = "h"
paint[steep > 0.38] = "e"                                   # Böschungen
river_p = dist(PX, PZ, RIVER)
paint[(river_p < 21) & (level < 1.6)] = "s"
paint[level < -0.6] = "b"
for x, z in CRATERS:
    paint[np.hypot(PX - x, PZ - z) + jag * 2.5 < 10] = "m"
for t in TRENCHES:
    paint[(dist(PX, PZ, t) + jag < 3.0) & (level > 1.6)] = "m"
for p, r in [((80, 610), 26), ((150, 625), 20), ((500, 135), 24), ((556, 190), 20), ((335, 548), 11), ((478, 402), 15)]:
    x, z = W(*p)
    paint[(np.hypot(PX - x, PZ - z) + jag * 7 < r) & (steep < 0.38)] = "d"
road_p = np.minimum.reduce([dist(PX, PZ, r) for r in ROADS])
# Fahrspuren von der Straße zu den Toren beider Hallen und zum Landeplatz
for spur in ([(140, -101), (187, -101)], [(140, -133), (176, -133), (184, -140), (198, -147), PAD], [(205, -107), (205, -147)],
             [(205, -81), (202, -76), (188, -76), (165, -70), (139, -62)], [(-102, 158), (-102, 143)], [(-88, 158), (-88, 145)]):
    paint[(dist(PX, PZ, spur) + jag * 1.8 < 3.4) & (steep < 0.38)] = "d"
paint[(road_p + jag * 1.4 < 4.6) & (level > 1.2)] = "d"
for area in APRONS:
    paint[outside(PX, PZ, area) + jag * 0.8 < 0] = "a"
x0, z0 = W(304, 214)
x1, z1 = W(394, 279)
paint[(PX > x0) & (PX < x1) & (PZ > z0) & (PZ < z1) & (level > 1.6)] = "a"
x0, z0 = W(cx0, cy0)
x1, z1 = W(cx1, cy1)
paint[(PX > x0) & (PX < x1) & (PZ > z0) & (PZ < z1) & (jag > 0.4)] = "a"
for hx, hz in (W(280, 664), PAD):
    d = np.hypot(PX - hx, PZ - hz)
    paint[d < 9.5] = "w"
    paint[d < 8] = "a"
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


def ground_at(x, z):
    return float(H[min(n - 1, max(0, round((z + HALF) / GRID))), min(nx - 1, max(0, round((x + HALF) / GRID)))])


def to_gate(spot, spec):
    """Blick vom Startplatz zum nächsten Tor der Halle."""
    x, z, w, d, doors = spec
    gates = [(x + u, z + (-d if s == "n" else d) / 2) if s in "ns" else (x + (-w if s == "w" else w) / 2, z + u) for s in doors for u in doors[s]]
    return yaw(spot, min(gates, key=lambda g: math.dist(g, spot)))


# ------------------------------------------------------------------ Stellungen wie auf der Insel
# Erst hier, damit Wald und Posten bleiben, wie sie waren; nur Bäume direkt an einer Stellung fallen weg.
rows = sandbag_rows(boxes)
solid = [b for b in rows if b[5] != TREE]
busy = [(*W(px, py), 2.6) for group in SPAWNS + BOTSPAWNS + REV_BOTSPAWNS + GUARDS + [REV_SPAWNS] for px, py in group]
busy += [(*W(v[-3], v[-2]), 6) for v in VEHICLES + REV_VEHICLES] + [(36, 99, 6), (42, 89, 6)] + [(*W(o[0], o[1]), 4) for o in OBJ]
NESTS, FLAKS = [], []
# MG (Ort, Blickrichtung): Dorf nach Westen, Burgruine und Waldlager zur Brücke, Depot nach Osten
for p, a in [((306, 548), 90), ((252, 397), -90), ((448, 402), 90), ((404, 256), -90)]:
    NESTS.append((*settle(*W(*p), 2.6, solid, busy, ground_at, cell=True), a))
    busy.append((*NESTS[-1][:2], 5))
# Flak gegen die Hubschrauber (Ort, Ziel); ihr Schütze steht direkt daneben und ist früh an der Reihe
for p, goal in [((470, 446), 3), ((350, 200), 4)]:
    x, z = settle(*W(*p), 3.6, solid, busy, ground_at)
    FLAKS.append((x, z))
    busy.append((x, z, 6))
    GUARDS[goal].insert(1, ((x + 2.6 + HALF) / S + 35, (z + HALF) * 599 / SIZE + 99))
rows = [b for b in rows if b[5] != TREE or all(math.dist(b[:2], s[:2]) > 4.5 for s in NESTS + FLAKS)]
rows = [b for b in rows if b[5] != TREE or all(math.dist(b[:2], W(*v[2:4])) > 7 for v in REV_VEHICLES if v[0] == "vehicle")]
rows += [b for s in NESTS for b in nest(*s)]
rows += [(x, z, 1.8, 1.8, 1.0, CONCRETE) for x, z in FLAKS]

out = ['# Coast Zero – Level "Flusstal". Erzeugt von tools/make_flusstal.py, nicht von Hand ändern.',
       f"bounds {num(-HALF)} {num(XMAX)} {num(-HALF)} {num(HALF)}", f"labels {LABELS}", "look fein blender", "fenster",
       "# grid x0 z0 abstand spalten zeilen, danach je Zeile r: Höhen in Dezimetern (Wasserspiegel 0)",
       f"grid {num(-HALF)} {num(-HALF)} {num(GRID)} {nx} {n}"]
out += ["r " + " ".join(str(int(round(v * 10))) for v in row) for row in H]
out += ["# paint kantenlänge spalten zeilen, danach je Zeile p: ein Zeichen je Bodenfeld (nur Optik)", f"paint {num(PAINT)} {mx} {m}"]
out += ["p " + "".join(row) for row in paint]
out += ["# deck x z länge breite winkel oberkante"] + ["deck " + " ".join(num(v) for v in d) for d in DECKS]
out += ["# box cx cz breite tiefe höhe material"] + ["box " + " ".join(num(v) for v in b) for b in rows]
out += ["# prop art x z seite (nur Optik)"] + [f"prop {k} {num(x)} {num(z)} {team}" for k, x, z, team in props]
objs = [W(o[0], o[1]) for o in OBJ]
out += [f"obj {i} {num(objs[i][0])} {num(objs[i][1])} {o[2]} {o[3]}" for i, o in enumerate(OBJ)]
for i in range(len(OBJ)):
    middle = tuple(np.mean([W(*p) for p in SPAWNS[i]], axis=0))
    out += [f"spawn {i} {num(x)} {num(z)} {yaw((x, z), objs[i]) if i else to_gate((x, z), HALLS[0])}" for x, z in (W(*p) for p in SPAWNS[i])]
    out += [f"botspawn {i} {num(x)} {num(z)}" for x, z in (W(*p) for p in BOTSPAWNS[i])]
    out += [f"guard {i} {num(x)} {num(z)} {yaw((x, z), middle)}" for x, z in (W(*p) for p in GUARDS[i])]
    out += [f"rev botspawn {i} {num(x)} {num(z)}" for x, z in (W(*p) for p in REV_BOTSPAWNS[i])]
out += [f"rev spawn {len(OBJ) - 1} {num(x)} {num(z)} {to_gate((x, z), HALLS[1])}" for x, z in HALL_PARTS[1][2]]
out += [f"fwd vehicle {k} {num(W(px, py)[0])} {num(W(px, py)[1])} {a}" for k, px, py, a in VEHICLES]
out += [f"rev {art} {k} {num(W(px, py)[0])} {num(W(px, py)[1])} {a}" for art, k, px, py, a in REV_VEHICLES if art == "vehicle"]
out += [f"vehicle 4 {num(x)} {num(z)} 0" for x, z in FLAKS]
out += [f"botvehicle 7 {num(x)} {num(z)} {a}" for x, z, a in NESTS]
out += [f"{way} hq {team ^ swap} " + " ".join(map(num, area)) for way, swap in (("fwd", 0), ("rev", 1)) for team, *area in HQS]
path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "client", "level", "flusstal.txt")
with open(path, "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join(out) + "\n")
import bushes, clutter, lockers, rooms  # tools/rooms.py, clutter.py, bushes.py: begehbare Gebäude, Kulisse und Büsche
rooms.add_to(path)
# Felsen und Kisten noch in den Grenzen der Vorlage streuen, sonst lägen sie auf der ganzen Map anders.
full = open(path, encoding="utf-8").read().split("\n", 2)
with open(path, "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join([full[0], f"bounds {num(-HALF)} {num(HALF)} {num(-HALF)} {num(HALF)}", full[2]]))
clutter.add_to(path)
rest = open(path, encoding="utf-8").read().split("\n", 2)[2]
with open(path, "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join([*full[:2], rest.rstrip("\n"), "# Dächer und Leuchten der Hallen, erst nach der Kulisse, damit die übrige liegen bleibt"]
                      + ["roof " + " ".join(num(v) for v in roof) for parts in HALL_PARTS for roof in parts[1]]
                      + [lamps(*spec[:4]) for spec in HALLS]) + "\n")
bushes.add_to(path)
lockers.add_to(path)
print(f"{len(boxes)} Quader, davon {sum(b[5] == TREE for b in boxes)} Bäume; Höhe {H.min():.1f} bis {H.max():.1f} m; {os.path.getsize(path) // 1024} KB")

if len(sys.argv) > 1:
    from PIL import Image, ImageDraw
    colors = dict(g=(86, 122, 52), h=(74, 108, 46), e=(120, 84, 52), s=(206, 190, 130), b=(40, 90, 160), m=(92, 66, 44), d=(150, 98, 58), a=(125, 125, 122), w=(235, 235, 230))
    img = np.array([[colors[c] for c in row] for row in paint], float) * (0.75 + np.clip(level, 0, 16)[..., None] / 32)
    img[level < 0] = (45, 100, 180)
    k = 4
    im = Image.fromarray(img.clip(0, 255).astype("uint8")).resize((mx * k, m * k), 0)
    dr = ImageDraw.Draw(im)

    def P(x, z):
        return (x + HALF) / PAINT * k, (z + HALF) / PAINT * k
    for cx, cz, ln, wd, a, _ in DECKS:
        c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
        dr.polygon([P(cx + u * ln / 2 * c - v * wd / 2 * s, cz + u * ln / 2 * s + v * wd / 2 * c) for u, v in [(-1, -1), (1, -1), (1, 1), (-1, 1)]], fill=(170, 130, 80))
    fills = [(160, 160, 155), (130, 90, 50), (220, 190, 110), (235, 220, 160), (110, 108, 100), (30, 80, 25), (90, 105, 50), (195, 195, 190), (170, 170, 175), (70, 80, 50), (140, 140, 135)]
    for x, z, w, d, _, mat in boxes:
        r = 3.2 if mat == TREE else 0
        dr.rectangle([*P(x - w / 2 - r, z - d / 2 - r), *P(x + w / 2 + r, z + d / 2 + r)], fill=fills[mat])
    for x, z, w, d, *_ in [roof for parts in HALL_PARTS for roof in parts[1]]:
        dr.rectangle([*P(x - w / 2, z - d / 2), *P(x + w / 2, z + d / 2)], fill=(200, 200, 205))
    for i in range(len(OBJ)):
        for group, col in [(SPAWNS, (60, 120, 255)), (BOTSPAWNS, (255, 60, 220)), (GUARDS, (255, 50, 40))]:
            for p in group[i]:
                x, y = P(*W(*p))
                dr.ellipse([x - 4, y - 4, x + 4, y + 4], fill=col)
        x, y = P(*objs[i])
        r = OBJ[i][2] / PAINT * k
        dr.ellipse([x - r, y - r, x + r, y + r], outline=(255, 255, 0), width=2)
    im.save(sys.argv[1])
