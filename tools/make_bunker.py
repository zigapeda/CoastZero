#!/usr/bin/env python3
"""Erzeugt client/level/bunker.txt: Militärbasis auf einem Hügel, darunter ein Bunker mit drei Geschossen.

Aufruf: python3 tools/make_bunker.py      (nur Standardbibliothek)
x nach Osten, z nach Süden. Die Basis hat drei Tore (A West, B Nord, C Ost); erst danach zählt die Bunkerhalle (D).
Angreifer kommen aus dem Südlager oder springen aus dem Transportflugzeug, das über der Basis kreist
(Bahn: ROUTE in server/src/sim/transport.rs). Die Verteidiger beginnen im untersten Geschoss, der Sperrzone.
"""
import math
import pathlib
import random

import bushes
import clutter
import lockers
import rooms
import schutz
from emplace import nest

HALF = 320
CELL = 2.5                 # Höhenraster; die Bunkermauern sind genau so dick und stehen auf der Kante der Grube
WEST, EAST, NORTH, SOUTH = -130, 130, -150, 50          # Mauern der Basis
A, B, C, D = (-130, -50), (0, -150), (130, -50), (0, -50)
CAMP = (0, 285)
SHELTER = (0, 284, 36, 26, {"n": [-9, 9], "s": [0]})       # Mitte, Breite, Tiefe und Tore der Halle im Südlager
BX, BZ0, BZ1 = 50, -85, -15                             # Bunker: halbe Breite, Nord- und Südkante
YARD, F1, F2, F3 = 20, 14, 8.5, 3                       # Hof, Galerie, Halle, Sperrzone
IX, IZ0, IZ1 = BX - CELL, BZ0 + CELL, BZ1 - CELL        # Innenmaße
MID = (BZ0 + BZ1) / 2                                   # hieran sind Nord und Süd gespiegelt

# Materialien der Quader (`box`) und der Bauteile mit Etagen (`solid`, `deco`), siehe client/scripts/level_view.gd
CONCRETE, WOOD, HOUSE, SANDBAG, ROCK, TREE, TENT, WALL, BARRACK, TRUCK, SHELL, HEDGEHOG = 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 16
CONTAINERS = (20, 21, 22, 32)
WIRE, CLIP = 34, 35
STEP, WRECK, CRATE, BUNKER, PLATE, LAMP = 3, 12, 14, 16, 17, 18
TANK, HELI, AA, MG, TRANSPORT = 1, 2, 6, 7, 9


def smooth(a, b, v):
    t = max(0.0, min(1.0, (v - a) / (b - a)))
    return t * t * (3 - 2 * t)


def curve(p, n=8):
    """Catmull-Rom durch die Punkte."""
    out = []
    for i in range(len(p) - 1):
        q = [p[min(max(k, 0), len(p) - 1)] for k in (i - 1, i, i + 1, i + 2)]
        for k in range(n):
            t = k / n
            out.append(tuple(0.5 * (2 * q[1][a] + (q[2][a] - q[0][a]) * t + (2 * q[0][a] - 5 * q[1][a] + 4 * q[2][a] - q[3][a]) * t * t
                                    + (3 * q[1][a] - q[0][a] - 3 * q[2][a] + q[3][a]) * t ** 3) for a in (0, 1)))
    return out + [p[-1]]


def distance(x, z, path):
    best = math.inf
    for (ax, az), (bx, bz) in zip(path, path[1:]):
        dx, dz = bx - ax, bz - az
        t = max(0.0, min(1.0, ((x - ax) * dx + (z - az) * dz) / (dx * dx + dz * dz)))
        best = min(best, math.hypot(x - ax - t * dx, z - az - t * dz))
    return best


def outside(x, z, x0, z0, x1, z1):
    """Abstand zu einem Rechteck, innen 0."""
    return math.hypot(max(x0 - x, 0, x - x1), max(z0 - z, 0, z - z1))


# ------------------------------------------------------------------ Gelände
WEST_ROAD = curve([(0, 262), (-55, 235), (-135, 190), (-190, 115), (-200, 30), (-180, -35), (-130, -50)])
NORTH_ROAD = curve([(-185, -30), (-205, -90), (-175, -165), (-100, -212), (-30, -218), (0, -195), (0, -150)])
ROADS = [WEST_ROAD, [(-x, z) for x, z in WEST_ROAD], NORTH_ROAD, [(-x, z) for x, z in NORTH_ROAD]]
YARD_ROADS = [[(WEST, -50), (-BX, -50)], [(EAST, -50), (BX, -50)], [(0, NORTH), (0, BZ0)],
              [(-62, -50), (-62, 4), (62, 4), (62, -50)], [(-62, -50), (-62, -96), (62, -96), (62, -50)]]
FIELDS = [(-75, 140, 34, 22), (75, 140, 34, 22), (-265, -20, 26, 40), (265, -20, 26, 40), (-90, -275, 40, 20), (90, -275, 40, 20), (0, 95, 26, 14)]
CRATERS = [(-150, 40, 5), (-160, -95, 6), (-60, -190, 5), (55, -178, 6), (152, 32, 6), (166, -100, 5), (-30, 190, 6), (35, 175, 5), (-110, 95, 6), (112, 88, 5), (15, 130, 4), (-230, 80, 6), (232, 95, 6)]


def road_distance(x, z):
    return min(distance(x, z, r) for r in ROADS)


def height(x, z):
    if abs(x) < BX and BZ0 < z < BZ1:
        return F3
    gap = outside(x, z, WEST, NORTH, EAST, SOUTH)
    if gap <= 8:
        return YARD
    rough = smooth(4, 26, road_distance(x, z)) * smooth(0, 30, outside(x, z, -60, 255, 75, HALF))
    land = 10.5 + rough * (2.2 * math.sin(x * 0.031 + 1.1) * math.cos(z * 0.027) + 1.3 * math.sin(x * 0.07 + z * 0.052) + 0.5 * math.cos(x * 0.13 - z * 0.11))
    land += 5 * smooth(255, HALF, max(abs(x), -z)) * smooth(8, 40, road_distance(x, z))      # sanfter Rand
    land -= sum(1.1 * (1 - smooth(r * 0.2, r, math.hypot(x - cx, z - cz))) for cx, cz, r in CRATERS)
    return YARD + (land - YARD) * smooth(8, 62, gap)


n = round(2 * HALF / CELL) + 1
H = [[round(height(-HALF + i * CELL, -HALF + j * CELL) * 10) / 10 for i in range(n)] for j in range(n)]


def ground(x, z):
    """Wie Level::height im Server."""
    fx, fz = (x + HALF) / CELL, (z + HALF) / CELL
    i, j = min(max(int(fx), 0), n - 2), min(max(int(fz), 0), n - 2)
    tx, tz = fx - i, fz - j
    a, b, c, d = H[j][i], H[j][i + 1], H[j + 1][i], H[j + 1][i + 1]
    return a + (b - a) * tx + (c - a) * tz if tx + tz <= 1 else d + (c - d) * (1 - tx) + (b - d) * (1 - tz)


def paint(x, z):
    patch = math.sin(x * 0.09 + 2 * math.cos(z * 0.06)) + math.cos(z * 0.08)
    if WEST < x < EAST and NORTH < z < SOUTH:
        if abs(x) < BX + 5 and BZ0 - 5 < z < BZ1 + 5 or math.hypot(x, z - 24) < 11:
            return "c"
        if min(distance(x, z, r) for r in YARD_ROADS) < 5:
            return "a"
        if outside(x, z, -118, -129, -50, -81) == 0 or outside(x, z, 62, -129, 122, -81) == 0:
            return "l"
        return "e" if patch > 1.1 else "g" if abs(x) > 116 or z > 40 or z < -140 else "t" if patch < -0.9 else "o"
    if road_distance(x, z) < 3.6:
        return "a" if outside(x, z, WEST, NORTH, EAST, SOUTH) < 30 else "e"
    if abs(x - SHELTER[0]) < SHELTER[2] / 2 + 4 and abs(z - SHELTER[1]) < SHELTER[3] / 2 + 4:
        return "c"
    if outside(x, z, -50, 264, 50, 308) == 0:
        return "e" if patch > -0.4 else "g"
    if math.hypot(x - 64, z - 285) < 9:
        return "c"
    for cx, cz, hx, hz in FIELDS:
        if abs(x - cx) < hx and abs(z - cz) < hz:
            return "u" if int((x if hx < hz else z) // CELL) % 4 < 2 else "v"
    if any(math.hypot(x - cx, z - cz) < r * 0.9 for cx, cz, r in CRATERS):
        return "e"
    return "h" if patch > 0.5 else "g"


m = round(2 * HALF / CELL)
lines = ["# Coast Zero – Level \"Bunker\". Erzeugt von tools/make_bunker.py, nicht von Hand ändern.", "look fein blender", "fenster", "defenders all", "sky a9c4d8 0.0016",
         f"bounds {-HALF} {HALF} {-HALF} {HALF}", "labels A B C D",
         "# grid x0 z0 abstand spalten zeilen, danach je Zeile r: Höhen in Dezimetern", f"grid {-HALF} {-HALF} {CELL} {n} {n}"]
lines += ["r " + " ".join(str(round(v * 10)) for v in row) for row in H]
lines += ["# paint kantenlänge spalten zeilen, danach je Zeile p: ein Zeichen je Bodenfeld (nur Optik)", f"paint {CELL} {m} {m}"]
lines += ["p " + "".join(paint(-HALF + (i + 0.5) * CELL, -HALF + (j + 0.5) * CELL) for i in range(m)) for j in range(m)]


def num(v):
    return v if isinstance(v, str) else f"{v:.3f}".rstrip("0").rstrip(".")


def put(*line):
    lines.append(" ".join(num(v) for v in line))


# ------------------------------------------------------------------ Bunker
def solid(x0, y0, z0, x1, y1, z1, mat, *side):
    assert x1 > x0 and y1 > y0 and z1 > z0, (x0, y0, z0, x1, y1, z1)
    put("solid", x0, y0, z0, x1, y1, z1, mat, *side)


def deco(x0, y0, z0, x1, y1, z1, mat):
    put("deco", x0, y0, z0, x1, y1, z1, mat)


def pieces(area, holes, most=10.0):
    """Zerlegt ein Rechteck (x0, z0, x1, z1) ohne die Löcher in Platten von höchstens `most` m Kantenlänge."""
    x0, z0, x1, z1 = area

    def cuts(a, b, marks):
        at = sorted({a, b, *(v for v in marks if a < v < b)})
        out = []
        for p, q in zip(at, at[1:]):
            parts = math.ceil((q - p) / most)
            out += [round((p + (q - p) * k / parts) * 8) / 8 for k in range(parts)]
        return out + [b]
    xs, zs = cuts(x0, x1, [v for h in holes for v in (h[0], h[2])]), cuts(z0, z1, [v for h in holes for v in (h[1], h[3])])
    free = [[not any(h[0] <= xs[i] and xs[i + 1] <= h[2] and h[1] <= zs[j] and zs[j + 1] <= h[3] for h in holes) for i in range(len(xs) - 1)] for j in range(len(zs) - 1)]
    out = []
    for j in range(len(zs) - 1):
        for i in range(len(xs) - 1):
            if not free[j][i]:
                continue
            i1, j1 = i + 1, j + 1
            while i1 < len(xs) - 1 and free[j][i1] and xs[i1 + 1] - xs[i] <= most:
                i1 += 1
            while j1 < len(zs) - 1 and all(free[j1][i:i1]) and zs[j1 + 1] - zs[j] <= most:
                j1 += 1
            for q in range(j, j1):
                free[q][i:i1] = [False] * (i1 - i)
            out.append((xs[i], zs[j], xs[i1], zs[j1]))
    return out


def slab(y0, y1, area, holes, mat=BUNKER):
    for x0, z0, x1, z1 in pieces(area, holes):
        solid(x0, y0, z0, x1, y1, z1, mat)


def wall(along, a0, a1, start, end, y0, y1, doors=(), mat=BUNKER):
    """Wand entlang `along` mit Durchgängen (von, bis, Höhe)."""
    def piece(u0, u1, lo, hi):
        if u1 > u0 and hi > lo:
            solid(*((u0, lo, a0, u1, hi, a1) if along == "x" else (a0, lo, u0, a1, hi, u1)), mat)
    at = start
    for d0, d1, tall in sorted(doors):
        piece(at, d0, y0, y1)
        piece(d0, d1, y0 + tall, y1)
        at = d1
    piece(at, end, y0, y1)


def stairs(x, z, dx, dz, wide, low, high):
    """Freitragende Treppe hinauf: `x`, `z` ist die Mitte der untersten Kante, (dx, dz) die Richtung nach oben."""
    count = round((high - low) / 0.25)
    start = x if dx else z
    for i in range(count):
        y, near, far = low + (i + 1) * 0.25, i * 0.375, (i + 1) * 0.375
        a, b = sorted((start + (dx + dz) * near, start + (dx + dz) * far))
        lo, hi = max(low, y - 0.5), y + (0.02 if i == count - 1 else 0)
        put("solid", *((a, lo, z - wide / 2, b, hi, z + wide / 2) if dx else (x - wide / 2, lo, a, x + wide / 2, hi, b)), STEP)


def railing(hole, y, open_side, gaps=()):
    """Geländer um eine Öffnung; `open_side` (n, s, w, o oder leer) ist der Zugang zur Treppe, `gaps` sind Lücken in den Längsseiten."""
    x0, z0, x1, z1 = hole
    for side, along, a0, a1, start, end in (("n", "x", z0 - 0.25, z0, x0 - 0.25, x1 + 0.25), ("s", "x", z1, z1 + 0.25, x0 - 0.25, x1 + 0.25),
                                            ("w", "z", x0 - 0.25, x0, z0, z1), ("o", "z", x1, x1 + 0.25, z0, z1)):
        if side != open_side:
            wall(along, a0, a1, start, end, y, y + 1, [(p, q, 1) for s, p, q in gaps if s == side], PLATE)


def lamp(x, z, ceiling, wide=3.0):
    deco(x - wide / 2, ceiling - 0.25, z - 0.25, x + wide / 2, ceiling - 0.125, z + 0.25, LAMP)


def both(z):
    """Dieselbe Stelle auf der anderen Seite der Ost-West-Achse des Bunkers."""
    return 2 * MID - z


def turn(r):
    """Rechteck um die Bunkermitte um 180 Grad gedreht."""
    return (-r[2], both(r[3]), -r[0], both(r[1]))


def flip(r):
    return (-r[2], r[1], -r[0], r[3])


INSIDE = (-IX, IZ0, IX, IZ1)
HALL = (-26, -65, 26, -35)
ENTRANCES = {"n": (-4, IZ0, 4, IZ0 + 9), "w": (-IX, -54, -IX + 9, -46), "o": (IX - 9, -54, IX, -46), "sw": (-46, IZ1 - 9, -38, IZ1), "so": (38, IZ1 - 9, 46, IZ1)}
DOWN = {(sx, sz): (min(sx * 29, sx * 35), -66.25 if sz < 0 else -42, max(sx * 29, sx * 35), -58 if sz < 0 else -33.75) for sx in (-1, 1) for sz in (-1, 1)}
# Aufgänge aus der Sperrzone: vier in die Räume um die Halle, zwei bis auf die Galerie, alle mit Knick.
ROOM3 = (-30, -70, 30, -30)
NORTH3, WEST3, GALLERY3 = (-4.25, -76, 4, -72), (-46, -48, -42, -39.75), (-44.5, -76, -28, -72)
CORRIDORS = [(10, -72, 14, -70), (-4.25, -76, 14, -72), (-46, -52, -30, -48), WEST3, (-28, -72, -24, -70), (-44.5, -76, -24, -72)]
CORRIDORS = CORRIDORS[:4] + [turn(r) for r in CORRIDORS[:4]] + CORRIDORS[4:] + [flip(r) for r in CORRIDORS[4:]]
SHAFT2, SHAFT1 = (-44.5, -76, -31, -72), (-44.5, -76, -37, -72)

lines.append("# Bunker: Außenmauern auf der Kante der Grube")
for z0, z1 in ((BZ0, IZ0), (IZ1, BZ1)):
    slab(F3, YARD - 1, (-BX, z0, BX, z1), [])
for x0, x1 in ((-BX, -IX), (IX, BX)):
    slab(F3, YARD - 1, (x0, IZ0, x1, IZ1), [])
lines.append("# Decke unter dem Hof mit fünf Eingängen")
slab(YARD - 1, YARD, (-BX, BZ0, BX, BZ1), list(ENTRANCES.values()))
stairs(0, IZ0 + 9, 0, -1, 8, F1, YARD)
stairs(-IX + 9, -50, -1, 0, 8, F1, YARD)
stairs(IX - 9, -50, 1, 0, 8, F1, YARD)
for x in (-42, 42):
    stairs(x, IZ1 - 9, 0, 1, 8, F1, YARD)
for side, hole in ENTRANCES.items():
    railing(hole, YARD, side[0])
    x0, z0, x1, z1 = hole                    # Träger des Vordachs über der offenen Seite
    if side in ("w", "o"):
        out = x0 if side == "w" else x1
        roof = (out - 2, z0 - 0.5, out + 2, z1 + 0.5)
        posts = [(out - 0.25, z0 - 0.5, out + 0.25, z0), (out - 0.25, z1, out + 0.25, z1 + 0.5)]
    else:
        out = z0 if side == "n" else z1
        roof = (x0 - 0.5, out - 2, x1 + 0.5, out + 2)
        posts = [(x0 - 0.5, out - 0.25, x0, out + 0.25), (x1, out - 0.25, x1 + 0.5, out + 0.25)]
    for p in posts:
        solid(p[0], YARD, p[1], p[2], YARD + 3.5, p[3], BUNKER)
    solid(roof[0], YARD + 3.5, roof[1], roof[2], YARD + 3.75, roof[3], PLATE)
    lamp((roof[0] + roof[2]) / 2, (roof[1] + roof[3]) / 2, YARD + 3.5)

lines.append("# Galerie rund um die Halle, vier breite Treppen hinab")
gallery_holes = [HALL, *DOWN.values(), SHAFT1, flip(SHAFT1)]
slab(F1 - 1, F1, INSIDE, gallery_holes)
railing(HALL, F1, "", [(s, x - 2, x + 2) for s in "ns" for x in (-18, 0, 18)] + [(s, z - 2, z + 2) for s in "wo" for z in (-58, -42)])
for (sx, sz), hole in DOWN.items():
    railing(hole, F1, "n" if sz < 0 else "s")
    stairs(sx * 32, -58 if sz < 0 else -42, 0, sz, 6, F2, F1)
for hole, side in ((SHAFT1, "w"), (flip(SHAFT1), "o")):
    railing(hole, F1, side)

lines.append("# Hallenebene: Bunkerhalle in der Mitte, Generatoren (W), Depot (O), Unterkunft (N), Lagezentrum (S)")
hall_holes = [NORTH3, turn(NORTH3), WEST3, turn(WEST3), SHAFT2, flip(SHAFT2)]
slab(F2 - 1, F2, INSIDE, hall_holes)
for x0 in (-27, 26):
    wall("z", x0, x0 + 1, IZ0, IZ1, F2, F1 - 1, [(-78, -70, 3.5), (-61, -53, 3.5), (-47, -39, 3.5), (-30, -22, 3.5)])
for z0 in (-66, -35):
    wall("x", z0, z0 + 1, -26, 26, F2, F1 - 1, [(-20, -12, 3.5), (-4, 4, 3.5), (12, 20, 3.5)])
railing(NORTH3, F2, "w")
railing(turn(NORTH3), F2, "o")
railing(WEST3, F2, "s")
railing(turn(WEST3), F2, "n")
for mirror in (lambda r: r, flip):           # geschlossene Treppenhäuser von der Sperrzone auf die Galerie
    x0, z0, x1, z1 = mirror(SHAFT2)
    for r in ((x0 - 0.5, z0 - 0.5, x1 + 0.5, z0), (x0 - 0.5, z1, x1 + 0.5, z1 + 0.5), (x0 - 0.5, z0, x0, z1), (x1, z0, x1 + 0.5, z1)):
        slab(F2, F1 - 1, r, [], BUNKER)

lines.append("# Sperrzone: Startraum der Verteidiger mit sechs Aufgängen, ringsum Fels")
slab(F3, F2 - 1, INSIDE, [ROOM3, *CORRIDORS])
stairs(4, -74, -1, 0, 4, F3, F2)
stairs(-4, -26, 1, 0, 4, F3, F2)
stairs(-44, -48, 0, 1, 4, F3, F2)
stairs(44, -52, 0, -1, 4, F3, F2)
stairs(-28, -74, -1, 0, 4, F3, F1)
stairs(28, -74, 1, 0, 4, F3, F1)
for r in [ROOM3, *CORRIDORS]:                # Bodenplatten in Stücken, damit die Deckenleuchten auf sie wirken
    for x0, z0, x1, z1 in pieces(r, []):
        deco(x0, F3 - 0.1, z0, x1, F3 + 0.02, z1, BUNKER)

lines.append("# Säulen")
for x in (-18, -6, 6, 18):
    for z in (-60, -40):
        solid(x - 0.75, F2, z - 0.75, x + 0.75, YARD - 1, z + 0.75, BUNKER)
for x, z in [(-12, -70), (12, -70), (-12, -30), (12, -30), (-37, -58), (37, -58), (-37, -42), (37, -42)]:
    solid(x - 0.75, F2, z - 0.75, x + 0.75, F1 - 1, z + 0.75, BUNKER)
    solid(x - 0.75, F1, z - 0.75, x + 0.75, YARD - 1, z + 0.75, BUNKER)
for x in (-20, 0, 20):
    for z in (-64, -36):
        solid(x - 0.5, F3, z - 0.5, x + 0.5, F2 - 1, z + 0.5, BUNKER)

lines.append("# Einrichtung und Deckung")
CRATES = {
    F1: [(-20, -79, 2.5), (-18.75, -79, 1.25), (20, -78, 1.25), (-44, -62, 2.5), (-44, -60.75, 1.25), (43, -63, 2.5), (43, -35, 1.25), (-43, -34, 2.5), (24, -22, 1.25), (-24, -22, 2.5), (-22.75, -22, 1.25), (0, -21, 1.25)],
    F2: [(33, -80, 2.5), (34.25, -80, 2.5), (33, -78.75, 1.25), (40, -70, 2.5), (40, -68.75, 1.25), (44, -45, 2.5), (45.25, -45, 2.5), (44, -43.75, 1.25), (38, -50, 1.25), (39.25, -50, 2.5), (43, -30, 2.5),
         (44.25, -30, 1.25), (33, -24, 2.5), (34.25, -24, 1.25), (40, -20, 2.5), (30, -51, 1.25), (-24, -63.5, 1.25), (22.75, -37.75, 1.25)],
}
for y, spots in CRATES.items():
    for x, z, h in spots:
        solid(x, y, z, x + 1.25, y + h, z + 1.25, CRATE)
for x0, z0, x1, z1, h in [
        # Halle: niedrige Sperren und zwei Gerätesockel
        (-13, -54, -12, -46, 1.25), (12, -54, 13, -46, 1.25), (-5, -58, 5, -57, 1.25), (-5, -43, 5, -42, 1.25), (-22, -52, -20, -48, 2.5), (20, -52, 22, -48, 2.5),
        # Generatoren
        (-40, -68, -36, -64, 3), (-40, -36, -36, -32, 3), (-34, -53, -30, -51, 1.5), (-34, -49, -30, -47, 1.5), (-38, -24, -32, -22, 1.5), (-46, -30, -44, -26, 2.5),
        # Unterkunft: Spinde und Kojen
        (-22, -81, -16, -79, 1.25), (-10, -81, -6, -79, 1.25), (8, -81, 14, -79, 1.25), (18, -81, 22, -79, 1.25), (-19, -71, -17, -68, 2.25), (17, -71, 19, -68, 2.25),
        # Lagezentrum: Kartentische und Pulte
        (-20, -23, -14, -21, 1), (14, -23, 20, -21, 1), (8, -31, 9, -28, 1.25), (-6, -21, 6, -20, 1.25), (-20, -31, -18, -29, 2.25), (18, -31, 20, -29, 2.25)]:
    solid(x0, F2, z0, x1, F2 + h, z1, PLATE)
for x0, z0, x1, z1, h in [
        # Galerie: Sperren vor den Treppen und an den Ecken
        (-12, -80, -8, -79, 1.25), (8, -80, 12, -79, 1.25), (-7, -69, -3, -68, 1.25), (3, -69, 7, -68, 1.25), (-28, -53, -27, -47, 1.25), (27, -53, 28, -47, 1.25), (-8, -31, -4, -30, 1.25), (4, -31, 8, -30, 1.25),
        (-35, -29, -29, -28, 1.25), (29, -29, 35, -28, 1.25), (-16, -24, -10, -23, 1.25), (10, -24, 16, -23, 1.25), (-24, -72, -20, -71, 1.25), (20, -72, 24, -71, 1.25)]:
    solid(x0, F1, z0, x1, F1 + h, z1, BUNKER)
for x0, x1 in ((-20, -14), (14, 20)):        # Bildschirme im Lagezentrum
    deco(x0 + 0.25, F2 + 1, -22.25, x1 - 0.25, F2 + 1.625, -22, LAMP)

lines.append("# Licht im Bunker; es brennt bei Tag und Nacht")
for x in (-15, 0, 15):                       # Halle: abgehängte Leuchten auf Höhe der Galerie
    for z in (-57, -43):
        lamp(x, z, F1 + 0.5, 4)
        for side in (-1.5, 1.5):
            deco(x + side - 0.0625, F1 + 0.375, z - 0.0625, x + side + 0.0625, YARD - 1, z + 0.0625, PLATE)
for x, z in [(x, z) for x in (-36, 36) for z in (-78, -69, -50, -31, -21)] + [(x, z) for x in (-18, -6, 6, 18) for z in (-78, -69, -31, -22)] + [(-44, -56), (44, -56), (-44, -36), (44, -44)]:
    lamp(x, z, F1 - 1)
for x, z in [(x, z) for x in (-18, 0, 18) for z in (-69, -31, -21)] + [(x, z) for x in (-18, 18) for z in (-78,)] + [(x, z) for x in (-32, 32) for z in (-70, -55, -45, -30)] + [(-42, -66), (42, -66), (-42, -78), (42, -78), (-42, -38), (42, -38), (-28, -21), (28, -21)]:
    lamp(x, z, YARD - 1)
for x, z in [(x, z) for x in (-24, -10, 10, 24) for z in (-61, -50, -39)] + [(9, -74), (-9, -26), (-38, -50), (38, -50), (-27, -73.5), (27, -73.5)]:
    lamp(x, z, F2 - 1, 2)
for side in (-1, 1):                         # in den Treppenhäusern auf die Galerie
    lamp(side * 41, -74, YARD - 1, 2)

# ------------------------------------------------------------------ Basis
boxes = []


def raw(cx, cz, sx, sz, h, mat):
    boxes.append((cx, cz, sx, sz, h, mat))
    put("box", cx, cz, sx, sz, h, mat)


def bags(x, z, along_x, length):
    """Sandsackreihe aus halben Würfeln; man springt darüber."""
    count = round(length / 0.5)
    for i in range(count):
        u = (i + 0.5) * 0.5 - length / 2
        raw(x + u * along_x, z + u * (not along_x), 0.5, 0.5, 0.9, SANDBAG)


def tower(x, z, team):
    for dx in (-1.6, 1.6):
        for dz in (-1.6, 1.6):
            raw(x + dx, z + dz, 0.5, 0.5, 5, WOOD)
    put("prop tower", x, z, team)


def hangar(x, z):
    raw(x - 20.5, z, 1, 44, 9.5, SHELL)
    for side in (-1, 1):
        raw(x, z + side * 21.5, 40, 1, 9.5, SHELL)
        raw(x + 20.5, z + side * 19, 1, 6, 9.5, SHELL)
    put("prop hangar", x, z, 0)
    put("prop lamp", x, z, 1)


def burnt_tank(x, z, yaw, look):
    """Zerstörter Panzer wie auf der Küste, siehe tools/make_coast.py."""
    y = ground(x, z)
    put("deco", x - 2.25, y, z - 2.25, x + 2.25, y + 2, z + 2.25, WRECK, str(yaw + 360 * look))
    parts = [(-2.25, -3.25, 2.25, 3.25, 2)]
    parts += [(2.75, 0, 5.5, 3, 1.1), (3.875, -3.5, 4.375, 0, 0.9)] if look == 1 else [(-1.375, -1.25, 1.375, 1.875, 3)]
    for x0, z0, x1, z1, h in parts:
        for _ in range(yaw // 90):
            x0, z0, x1, z1 = z0, -x0, z1, -x1
        raw(x + (x0 + x1) / 2, z + (z0 + z1) / 2, abs(x1 - x0), abs(z1 - z0), h, CLIP)


def vehicle(kind, x, z, yaw, *rest, art):
    MACHINES.append((x, z))
    put(*art.split(), kind, x, z, yaw, *rest)


def mg_nest(x, z, yaw):
    """Nur auf Mitten der 2-m-Wegezellen und in geraden Richtungen, sonst fänden Bots nicht hinein."""
    assert yaw % 90 == 0 and x % 2 == 1 and z % 2 == 1
    for bag in nest(x, z, yaw):
        raw(*bag)
    vehicle(MG, x, z, yaw, art="botvehicle")


MACHINES = []
GATE = 8                                     # halbe Torbreite
lines.append("# Mauer der Basis: Tore nach Westen, Norden und Osten, die Südseite ist zu")
T = 1.6


def wall_run(along, at, start, end):
    count = max(1, round(abs(end - start) / 26))
    for k in range(count):
        a, b = start + (end - start) * k / count, start + (end - start) * (k + 1) / count
        raw(*(((a + b) / 2, at, b - a, T) if along == "x" else (at, (a + b) / 2, T, b - a)), 3.2, WALL)


wall_run("x", SOUTH, WEST - T / 2, EAST + T / 2)
wall_run("x", NORTH, WEST - T / 2, -GATE)
wall_run("x", NORTH, GATE, EAST + T / 2)
for x in (WEST, EAST):
    wall_run("z", x, NORTH + T / 2, -50 - GATE)
    wall_run("z", x, -50 + GATE, SOUTH - T / 2)
for x, z in [(WEST, -50 - GATE - 1.3), (WEST, -50 + GATE + 1.3), (EAST, -50 - GATE - 1.3), (EAST, -50 + GATE + 1.3), (-GATE - 1.3, NORTH), (GATE + 1.3, NORTH)]:
    raw(x, z, 2.6, 2.6, 4.4, CONCRETE)
for x, z in [(-122, 42), (122, 42), (-122, -142), (122, -142), (-18, -139), (-119, -68), (119, -32)]:
    tower(x, z, 1)

lines.append("# Panzersperren: Der Hof über dem Bunker trägt keine Panzer. Zu Fuß kommt man überall hindurch.")
for i in range(27):
    x = -53 + i * 4
    for z in (-89, -11):
        raw(x, z, 2.1, 2.1, 1.4, HEDGEHOG)
for i in range(1, 19):
    for x in (-55, 55):
        raw(x, -89 + i * 4 + 1, 2.1, 2.1, 1.4, HEDGEHOG)

lines.append("# Gebäude und Gerät im Hof")
hangar(-95, -106)
hangar(86, -106)
for x, z in [(-100, 14), (-100, 34), (100, 14), (100, 34), (-60, 34), (60, 34)]:
    raw(x, z, 22, 10, 3.8, BARRACK)
raw(-40, -118, 16, 10, 4, HOUSE)
raw(42, -128, 1.99, 1.99, 20, CONCRETE)
put("prop control", 42, -128, 0)
for x, z in [(-88, -30), (-80, -30), (-88, -14)]:
    raw(x, z, 5.5, 8, 2.3, TENT)
for k, (x, z, along) in enumerate([(84, -24, 0), (88, -24, 0), (92, -24, 0), (84, -34, 0), (98, -14, 1), (106, -30, 0), (-72, -66, 0), (-76, -66, 0), (76, -68, 1), (76, -71.5, 1), (112, -66, 0), (30, -110, 1),
                                  (-28, 40, 1), (28, 40, 1), (-24, -104, 1), (-112, -20, 0), (104, -72, 1)]):
    raw(x, z, *((6.4, 2.6) if along else (2.6, 6.4)), 2.6, CONTAINERS[k % 4])
for x, z in [(-70, 18), (-66, 18), (70, 18), (-108, -40), (108, -60), (24, -140), (-52, -140)]:
    raw(x, z, 2.6, 6.4, 2.6, TRUCK)
for x, z, s in [(-20, 12, 1.6), (-18, 13, 1.4), (22, 14, 1.6), (-78, -44, 1.6), (78, -44, 1.5), (-90, -62, 1.6), (90, -58, 1.6), (14, -124, 1.6), (-14, -112, 1.6), (12, -100, 1.6), (-46, 20, 1.6), (46, 20, 1.6)]:
    raw(x, z, s, s, 1.4, WOOD)
# Deckung hinter den Toren, auf dem Weg zu den Eingängen und rund um den Hubschrauberplatz
for side in (-1, 1):
    for x, z, along, length in [(112, -40, False, 5), (112, -60, False, 5), (98, -46, False, 5), (98, -55, False, 5), (84, -50, False, 5), (70, -42, False, 5), (70, -58, False, 5), (72, 0, True, 5), (36, 6, True, 5),
                                (12, 40, True, 5), (10, -132, True, 5), (6, -118, True, 4), (12, -106, True, 5), (30, -98, True, 5), (118, -10, True, 5), (118, -92, True, 5)]:
        bags(side * x, z, along, length)
for x, z, w, d in [(-100, -72, 14, 0.8), (100, -44, 0.8, 0.8), (-64, 14, 0.8, 10), (64, 14, 0.8, 10), (-20, -128, 0.8, 10), (20, -120, 0.8, 10)]:
    raw(x, z, w, d, 1.1, WALL)
put("pad", 0, 24)

lines.append("# Stellungen an den Toren")
for z in (-35, -65):
    mg_nest(-137, z, 90)
    mg_nest(137, z, 270)
for x in (-15, 15):
    mg_nest(x, -157, 0)
for x, z, along, length in [(-142, -50, False, 4), (142, -50, False, 4), (0, -162, True, 4), (-150, -42, False, 5), (-150, -60, False, 5), (150, -42, False, 5), (150, -60, False, 5), (-9, -170, True, 5), (9, -170, True, 5)]:
    bags(x, z, along, length)
vehicle(AA, -72, -80, 90, art="botvehicle")
vehicle(AA, 100, -2, 180, art="botvehicle")
vehicle(AA, 26, -134, 0, art="botvehicle")

lines.append("# Südlager: eine Betonhalle als geschützter Startbereich wie auf den anderen Maps, mit Platz für 63")
shelter, roofs, _ = schutz.hall(*SHELTER)
front = SHELTER[1] - SHELTER[3] / 2 - schutz.GAP - schutz.THICK / 2
for side in (-1, 1):       # Blenden der Nordtore nach außen verlängert: Sonst sieht man flach an ihnen vorbei durchs Tor
    shelter += schutz.panels((side * 14, front), (side * 21.5, front))
for part in shelter:
    raw(*part)
for roof in roofs:
    put("roof", *roof)
for side in (-6.5, 6.5):       # zwei Reihen: Eine allein reicht in der tiefen Halle nicht bis an die Wände
    lines.append(schutz.lamps(SHELTER[0], SHELTER[1] + side, *SHELTER[2:4]))
for x in (-36, 36):
    for z in (272, 282, 292, 302):
        raw(x, z, 8, 5.5, 2.3, TENT)
for x, z in [(-26, 310), (-20, 310), (22, 310), (48, 268)]:
    raw(x, z, 2.6, 6.4, 2.6, TRUCK)
raw(0, 311, 20, 8, 3.8, BARRACK)
for x0, x1 in ((-50, -9), (9, 50)):
    bags((x0 + x1) / 2, 261, True, x1 - x0 - 4)
for x, z in [(-27, 268), (27, 268), (-28, 300), (28, 288)]:
    raw(x, z, 1.6, 1.6, 1.4, WOOD)
put("pad", 64, 285)
tower(-46, 266, 0)
tower(46, 300, 0)

lines.append("# Fahrzeuge: \"fwd\" gehört dem Südlager (auch wenn dort die Bots beginnen), \"rev\" den Menschen, die die Basis halten")
for x in (-7, 7):
    vehicle(TANK, x, 254, 0, art="fwd vehicle")
vehicle(HELI, 64, 285, 0, 22, art="fwd reservevehicle")
for x, yaw in ((-92, 270), (115, 180)):       # der eine im Westhangar, der andere vor dem Osthangar
    vehicle(TANK, x, -106, yaw, art="fwd botvehicle")
    vehicle(TANK, x, -106, yaw, art="rev vehicle")
vehicle(HELI, 0, 24, 180, art="fwd botvehicle")
vehicle(HELI, 0, 24, 180, 22, art="rev reservevehicle")
put("vehicle", TRANSPORT, 0, -170, 90)

lines.append("# Vorfeld: Felder, Mauern, Felsen und Wracks")
for wreck in [(-150, 24, 90, 0), (148, 60, 270, 1), (-52, 172, 0, 2), (40, 206, 0, 0), (-176, -120, 0, 1), (120, -196, 90, 2), (-222, 60, 0, 0), (214, 20, 90, 1)]:
    burnt_tank(*wreck)
for side in (-1, 1):
    for x, z, along, length in [(150, -20, False, 5), (170, -28, True, 5), (166, -60, False, 5), (188, -8, True, 5), (208, 14, True, 5), (184, 44, True, 5), (212, 70, True, 5), (186, 92, True, 5), (196, 124, True, 5),
                                (164, 150, True, 5), (150, 186, True, 5), (118, 192, True, 5), (90, 216, True, 5), (60, 226, True, 5), (216, -70, True, 5), (196, -128, True, 5), (160, -178, True, 5), (128, -186, False, 5),
                                (104, -216, False, 5), (70, -208, False, 5), (40, -226, False, 5), (22, -186, True, 5), (32, -172, True, 5), (24, 236, True, 5), (150, -84, False, 5), (156, -112, False, 5)]:
        bags(side * x, z, along, length)
    for x, z, w, d in [(110, 118, 40, 0.8), (40, 116, 0.8, 30), (110, 163, 40, 0.8), (240, 30, 0.8, 34), (232, -62, 34, 0.8), (50, -252, 34, 0.8), (132, -262, 0.8, 26), (150, 116, 0.8, 24), (20, 160, 18, 0.8), (60, 78, 24, 0.8)]:
        raw(side * x, z, w, d, 1.1, WALL)
    for x, z, w, d, h in [(176, -76, 4, 3, 2.2), (152, 8, 3, 3, 1.8), (174, 70, 4, 3, 2.4), (140, 132, 4, 4, 2.4), (30, 142, 3, 3, 1.8), (22, 200, 4, 3, 2.2), (70, 184, 3, 3, 2), (224, -112, 5, 4, 3), (180, -196, 4, 4, 2.6),
                          (60, -184, 3, 3, 1.8), (88, -196, 4, 3, 2.2), (16, -240, 4, 3, 2.2), (250, 100, 5, 4, 3), (228, 150, 4, 4, 2.6), (124, 74, 3, 3, 1.8), (84, 100, 3, 3, 1.8)]:
        raw(side * x, z, w, d, h, ROCK)
    raw(side * 236, 196, 14, 9, 4.5, HOUSE)
    raw(side * 252, 214, 9, 12, 4.2, HOUSE)
    raw(side * 236, -190, 14, 9, 4.5, HOUSE)
    for x, z, fields in [(158, -46, 0), (172, -50, 0), (144, -76, 3), (144, -24, 3), (30, -164, 4), (160, 100, 4), (92, 74, 4), (28, 74, 4)]:
        for i in range(fields):
            raw(side * (x + (i - (fields - 1) / 2) * 2), z, 2, 0.6, 0.6, WIRE)

lines.append("# Lampen: Tore, Hof, Mauer, Straßen und Südlager; draußen brennen sie nur in der Nacht")
LAMPS = [(-124, -38), (-124, -62), (-146, -54), (124, -38), (124, -62), (146, -46), (-12, -144), (12, -144), (5, -166), (-92, -42), (92, -40), (-66, -54), (66, -46), (-5, -120), (5, -100),
         (-66, -84), (64, -80), (-66, 8), (66, 8), (-14, 14), (14, 34), (-82, 24), (82, 24), (-118, 24), (118, 24), (-30, 24), (30, 24), (-60, -136), (72, -136), (-118, -16), (118, -16), (-118, -134), (118, -122),
         (-26, 264), (26, 264), (-26, 288), (26, 296), (0, 304), (54, 278), (-14, 248), (-60, 232), (60, 232), (-140, 180), (140, 180), (-194, 104), (194, 104), (-194, 20), (194, 20), (-172, -46), (172, -46), (-199, -100), (199, -100),
         (-150, -186), (150, -186), (-66, -209), (66, -209), (-5, -206), (236, 188), (-236, 188), (236, -182), (-236, -182)]
for x, z in LAMPS:
    put("prop lamp", x, z, 0)
for x, z in [(-28, -62), (28, -62), (-28, -34), (28, -34), (0, -48)]:   # Masten auf der Bunkerdecke
    solid(x - 0.25, YARD, z - 0.25, x + 0.25, YARD + 0.25, z + 0.25, BUNKER)
    put("prop lamp", x, z, 0, YARD)
for x0, z0, x1, z1, h in [(-20, -78, -14, -76, 1.25), (14, -78, 20, -76, 1.25), (-30, -52, -28, -46, 1.25), (28, -54, 30, -48, 1.25), (-10, -58, -4, -57, 1.25), (4, -42, 10, -41, 1.25), (-24, -26, -18, -24, 1.25), (18, -26, 24, -24, 1.25)]:
    solid(x0, YARD, z0, x1, YARD + h, z1, BUNKER)
for x, z in [(-12, -30), (12, -68)]:         # Lüfter
    solid(x - 1.5, YARD, z - 1.5, x + 1.5, YARD + 2, z + 1.5, PLATE)
solid(-34, YARD, -72, -32, YARD + 1, -70, BUNKER)
put("prop satdish", -33, -71, 1, YARD + 1)

# ------------------------------------------------------------------ Ziele, Startplätze, Posten
lines += ["sections 1 1 1 2", f"obj 0 {A[0]} {A[1]} 15 Westtor", f"obj 1 {B[0]} {B[1]} 15 Nordtor", f"obj 2 {C[0]} {C[1]} 15 Osttor", f"obj 3 {D[0]} {D[1]} 13 Bunkerhalle", f"objfloor 3 {F2}",
          "# Die Sperrzone reicht nur bis unter die Hallenebene (letzter Wert: Höhe)",
          f"fwd hq 1 {-IX} {IZ0} {IX} {IZ1} 6", f"rev hq 0 {-IX} {IZ0} {IX} {IZ1} 6",
          "fwd hq 0 -50 262 50 318", "rev hq 1 -50 262 50 318"]
people = []


def person(*line, x, z, tail=()):
    people.append((x, z))
    put(*line, x, z, *tail)


order = sorted(((x * 3.5, 278 + z * 2.5) for x in range(-4, 5) for z in range(7)), key=lambda p: (p[1], abs(p[0])))
for x, z in order:                           # 63 Plätze, damit auch 1 gegen 63 passt
    person("spawn 0", x=x, z=z, tail=(0,))
put("spawn 0", 0, -170, 90, "Flugzeug")
for x, z in sorted(((x, z) for x in range(-24, 25, 6) for z in (-61, -57, -53, -49, -45, -41, -33)), key=lambda p: math.dist(p, D)):
    person("rev spawn 3", x=x, z=z, tail=(0 if z < -50 else 180,))
GUARDS = [
    [(-137, -35), (-137, -65), (-127, -47), (-125, -55), (-119, -40), (-113, -57), (-143, -43), (-105, -47), (-121, -73), (-119, -23), (-99, -57), (-133, -51), (-97, -39), (-109, -65)],
    [(-15, -157), (15, -157), (-3, -147), (5, -143), (-13, -135), (13, -137), (1, -163), (-5, -127), (25, -145), (-25, -145), (7, -115), (-9, -109), (3, -153), (17, -127)],
    [(137, -35), (137, -65), (127, -53), (125, -45), (119, -59), (113, -43), (143, -57), (105, -53), (121, -27), (119, -77), (99, -43), (133, -49), (97, -61), (109, -35)],
]
YAW = [90, 0, 270]
for stage, posts in enumerate(GUARDS):
    for x, z in posts:
        person("guard", stage, x=x, z=z, tail=(YAW[stage],))
for x, z, yaw, y in [(-9, -51, 90, F2), (9, -49, 270, F2), (1, -61, 0, F2), (-1, -39, 180, F2), (-23, -57, 90, F2), (23, -43, 270, F2), (-29, -73, 0, F2), (31, -27, 180, F2), (3, -55, 0, F2), (-3, -45, 180, F2),
                     (-1, -69, 0, F1), (-29, -55, 90, F1), (29, -45, 270, F1), (-37, -31, 180, F1), (37, -31, 180, F1), (15, -69, 0, F1), (-15, -33, 180, F1), (1, -29, 180, F1)]:
    put("guard 3", x, z, yaw, y)
for stage, spots in enumerate([[(-74, -7), (-70, -9), (-78, -5)], [(-54, -100), (54, -104), (50, -104)], [(74, -7), (70, -9), (78, -5)], [(-14, -53), (14, -47), (0, -57)]]):
    for x, z in spots:
        person("botspawn", stage, x=x, z=z)
for stage, spots in enumerate([[(-206, 40), (-212, -10), (-200, 50)], [(-70, -218), (-40, -232), (70, -218)], [(206, 40), (212, -10), (200, 50)], [(-118, -48), (-2, -134), (118, -52)]]):
    for x, z in spots:
        person("rev botspawn", stage, x=x, z=z)

# ------------------------------------------------------------------ Bäume
rnd = random.Random("bunker")
cells = {}


def clear(x, z, gap):
    if outside(x, z, WEST, NORTH, EAST, SOUTH) < 26 or road_distance(x, z) < 6 or outside(x, z, -58, 250, 78, HALF) < 1 or max(abs(x), abs(z)) > HALF - 4:
        return False
    if any(abs(x - cx) < hx + 1 and abs(z - cz) < hz + 1 for cx, cz, hx, hz in FIELDS):
        return False
    if any(math.dist((x, z), p) < 5 for p in people + LAMPS) or any(math.dist((x, z), p) < 9 for p in MACHINES):
        return False
    # Vor den Toren bleibt das Schussfeld frei.
    if abs(x) > 130 and abs(x) < 185 and abs(z + 50) < 22 or abs(x) < 22 and -205 < z < -150:
        return False
    if any(abs(x - b[0]) < b[2] / 2 + 2.5 and abs(z - b[1]) < b[3] / 2 + 2.5 for b in walls):
        return False
    i, j = int(x // 8), int(z // 8)
    return all(math.hypot(x - a, z - b) > gap for p in (-1, 0, 1) for q in (-1, 0, 1) for a, b in cells.get((i + p, j + q), ()))


walls = list(boxes)
trees = 0
for _ in range(9000):
    x, z = round(rnd.uniform(-HALF, HALF), 1), round(rnd.uniform(-HALF, HALF), 1)
    wood = math.sin(x * 0.035 + 0.6) + math.cos(z * 0.031 + x * 0.012) > 0.45
    if rnd.random() < (0.95 if wood else 0.12) and clear(x, z, 6.5):
        cells.setdefault((int(x // 8), int(z // 8)), []).append((x, z))
        put("box", x, z, 0.6, 0.6, round(rnd.uniform(5, 6.5), 1), TREE)
        trees += 1
        if trees == 620:
            break

path = pathlib.Path(__file__).resolve().parent.parent / "client" / "level" / "bunker.txt"
path.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
print(f"{trees} Bäume, {rooms.add_to(path)} Gebäude, {clutter.add_to(path)} Kulissenquader, {bushes.add_to(path)} Büsche, {lockers.add_to(path)} Schränke, {path.stat().st_size // 1024} KB")
print(sum(l.startswith("solid") for l in path.read_text(encoding="utf-8").splitlines()), "Bauteile")
