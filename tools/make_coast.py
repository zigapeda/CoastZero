#!/usr/bin/env python3
"""Erzeugt client/level/coast.txt: Strand mit Festung (A), dahinter Bauernhof (B) und Funklager am Fluss (C).

Aufruf: python tools/make_coast.py      (nur Standardbibliothek; Bilder dazu in docs/konzepte/map-kueste/)
x nach Osten, z nach Süden, Wasserspiegel auf Höhe 0. Zwischen den Zielen liegen je 200 m.
"""
import math
import pathlib
import random

import bushes
import clutter
import lockers
import rooms
from emplace import nest
from schutz import carrier_tower, hall, lamps

XMIN, XMAX, ZMIN, ZMAX = -240, 240, -552, 300
A, B, C, S = (0, 9), (-40, -187), (0, -383), (0, 112)
BASE_Z = -341          # um so viel liegt die rote Basis weiter hinten als auf der alten, kleinen Küste
CARRIER = (-66, 200)   # Mitte des Trägers: quer zur Küste, Bug nach Westen
SX, SZ = 43, 228       # Mitte des Kreuzers: auch quer, damit beide Türme zum Strand schießen, Bug wie der Träger nach Westen
# Halle der roten Basis hinter dem Hauptgebäude: Mitte, Breite, Tiefe, Tore. Ihre Rückwand liegt in der Flucht der Basismauer.
HALL = (0, -196 + BASE_Z, 28, 16, {"s": [0], "w": [2], "o": [2]})

# Materialien der Quader wie in tools/mapkit.py; CLIP ist unsichtbar und gehört zu einem gezeichneten `prop`
CONCRETE, WOOD, HOUSE, SANDBAG, ROCK, TREE, TENT, WALL, BARRACK, TRUCK, FENCE, HEDGEHOG, WIRE, CLIP = 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 14, 16, 34, 35
CONT_BLUE, CONTAINER = 20, 32
BOAT, TANK, HELI, PLANE, FLAK, CANNON, AA, MG, CRUISER = range(9)
RUBBLE, WRECK = 6, 12  # Bauteile für `deco`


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


def rect(x, z, cx, cz, hx, hz):
    return max(abs(x - cx) - hx, abs(z - cz) - hz)


# ------------------------------------------------------------------ Gelände: Strand
BEACH_ROADS = [
    [(-24, 123), (-38, 95), (-47, 60), (-53, 30), (-66, 3), (-69, -34)],
    [(28, 121), (40, 95), (47, 60), (51, 30), (63, 2), (65, -38)],
]
CRATERS = [
    (-58, 106, 6), (58, 112, 5), (-9, 92, 7), (22, 82, 5), (89, 98, 8), (-98, 104, 6), (-66, 62, 6), (70, 48, 6), (8, 48, 6), (-112, 52, 7), (114, 62, 5),
    (-190, 96, 7), (-215, 60, 6), (-172, 40, 5), (178, 108, 6), (205, 70, 8), (170, 52, 5), (222, 104, 5),
]
# Der Strand steigt vom Wasser bis BEACH_TOP in drei gleich langen Stufen an, jede steiler als die vorige (Meter Anstieg).
BEACH_TOP = 21
BEACH_RISE = (2, 4, 7)
BACK = -12             # ab hier landeinwärts gilt das Hinterland


def shore(x):
    return 138 + 3 * math.cos(x * 0.051) + 2.5 * math.sin(x * 0.027)


# Strandfestung um Ziel A: in den Hang eingelassene Laufgräben (3 m breit) mit Betonkanten, dazwischen Grasinseln.
# Alle Maße liegen auf dem 3-m-Raster des Geländes; die Kanten verdecken die Böschung zwischen Grabensohle und Oberkante.
FORT_FLOOR, FORT_TOP = 11.8, 13.2


def fort(x, z):
    a = abs(x)
    # Kommandobunker mit Gräben ringsum, Quergräben vorn und hinten, Außengräben, MG-Bunker an der Kante
    if a <= 24 and 0 <= z <= 18 and (a <= 9 or a >= 21 or z <= 3 or z >= 15):
        return FORT_FLOOR
    if 12 <= a <= 24 and 18 <= z <= 27:
        return FORT_FLOOR
    # Rampen: hinten in der Mitte und an beiden Enden des vorderen Grabens
    if a <= 3 and -6 <= z < 0:
        return 12.3 if z == -3 else 12.8
    if 24 < a <= 30 and 15 <= z <= 18:
        return 12.3 if a == 27 else 12.8
    if a <= 27 and -3 <= z <= 21 and not (a > 9 and z > 18):
        return FORT_TOP
    return None


def beach_height(x, z):
    coast = shore(x) - z
    if coast < 0:
        return -5 * smooth(0, 29, -coast) - min(2, -coast * 0.035)
    third = coast / (shore(x) - BEACH_TOP) * 3
    beach = sum(v * max(0, min(1, third - i)) for i, v in enumerate(BEACH_RISE))
    rise = (16 - sum(BEACH_RISE)) * smooth(27, -87, z)
    road = min(distance(x, z, r) for r in BEACH_ROADS)
    ridge = 5.8 * smooth(21, -32, z) * smooth(6, 25, road) * (1 - smooth(120, 200, abs(x)))
    dunes = ((0.65 * math.sin(x * 0.17 + z * 0.18) + 0.35 * math.cos(x * 0.09 - z * 0.22))
             * smooth(10, 25, coast) * (1 - smooth(-3, -58, z)) * (1 - 0.65 * smooth(15, 40, z)))
    y = beach + rise + ridge + dunes - sum(1.15 * (1 - smooth(r * 0.2, r, math.hypot(x - cx, z - cz))) for cx, cz, r in CRATERS)
    # Ebener Bauplatz der Festung auf der Kante über dem Strand
    y += (FORT_TOP - y) * (1 - smooth(0, 12, rect(x, z, 0, 7.5, 30, 13.5)))
    inside = fort(x, z)
    y = y if inside is None else inside
    # Freies Schussfeld vor den MG-Bunkern
    if 27 < z < 48 and 9 <= abs(x) <= 30:
        y = min(y, FORT_FLOOR - 0.13 * (z - 27))
    # Trichter am flachen Ufer laufen nicht voll Wasser.
    return max(y, min(beach, 0.3))


# ------------------------------------------------------------------ Gelände: Hinterland
# Es fällt zum Fluss hin ab, denn Flüsse liegen im Spiel auf Meereshöhe.
RIVER = curve([(-95, -620), (-98, -520), (-90, -470), (-88, -434), (-76, -392), (-45, -358), (0, -345), (60, -342), (135, -345), (190, -330), (290, -305)])
NORTH, MIDDLE, EAST = (-88, -434), (0, -345), (135, -345)     # Brücken; nur die östliche trägt Panzer
BRIDGE_Y = 2.1
ROADS = [
    curve([(-53, 30), (-62, 0), (-88, -50), (-98, -105), (-82, -155), (-55, -184)]),       # linker Weg, mit Panzersperren
    curve([(51, 30), (58, 0), (76, -50), (80, -100), (48, -150), (4, -176), (-15, -181)]),  # rechter Weg, frei
    curve([(-34, -200), (-14, -250), (-6, -300), (0, -337)]),
    curve([(0, -353), (0, -372)]),
    curve([(80, -100), (108, -170), (128, -250), (135, -337)]),
    curve([(135, -353), (122, -372), (80, -386), (20, -384)]),
    curve([(-58, -198), (-105, -235), (-138, -310), (-134, -395), (-96, -434)]),
    curve([(-80, -434), (-50, -418), (-18, -396)]),
    curve([(0, -395), (5, -430), (0, -475)]),
]
HOLES = [(20, -60, 5), (-30, -75, 6), (35, -118, 5), (-12, -120, 6), (-130, -60, 5), (120, -60, 6), (-20, -150, 5), (-60, -250, 6),
         (40, -240, 6), (20, -290, 5), (-30, -310, 5), (80, -300, 6), (-150, -200, 5), (150, -140, 6), (60, -425, 5)]
# Felder: Mitte, halbe Breite und Tiefe, Farbe der Furchen
FIELDS = [(-30, -55, 34, 20, "uv"), (140, -75, 38, 26, "eh"), (-165, -60, 45, 22, "uv"), (45, -215, 34, 22, "eh"),
          (-160, -190, 42, 28, "uv"), (60, -290, 34, 18, "uv"), (170, -215, 34, 30, "eh")]


def river_distance(x, z):
    return distance(x, z, RIVER) if z < -280 else math.inf


def hinterland(x, z):
    y = 13 - 6 * smooth(-14, -165, z) - 4.4 * smooth(-205, -335, z) + 4.5 * smooth(-420, -475, z)
    y += 0.7 * math.sin(x * 0.06 + z * 0.04) + 0.6 * math.cos(x * 0.035 - z * 0.07) + 1.2 * math.sin(x * 0.021) * math.sin(z * 0.025) * smooth(-20, -60, z)
    y += 8 * smooth(110, 215, abs(x)) * (1 - 0.5 * smooth(-280, -340, z)) * (0.8 + 0.2 * math.sin(z * 0.04 + x * 0.03))
    # Ebene Bauplätze: Bauernhof, Funklager, rote Basis
    for cx, cz, hx, hz, level, soft in [(-40, -187, 27, 18, 7, 14), (7, -384, 36, 19, 2.6, 14), (0, -500, 50, 28, 7, 14)]:
        y += (level - y) * (1 - smooth(0, soft, rect(x, z, cx, cz, hx, hz)))
    if z < -500:         # Hof mit der Halle hinter dem Hauptgebäude
        y += (7 - y) * (1 - smooth(0, 8, rect(x, z, 0, -535, 50, 13)))
    y -= sum(1.5 * (1 - smooth(r * 0.2, r, math.hypot(x - cx, z - cz))) for cx, cz, r in HOLES)
    edge = beach_height(x, BACK)
    y = edge + (y - edge) * smooth(BACK, -45, z)
    d = river_distance(x, z)
    if d < 40:
        y = 1.7 + (y - 1.7) * smooth(5, 40, d)
        # tief genug, dass Panzer nirgends durchs Wasser kommen
        y = -2.7 + (y + 2.7) * smooth(0.8, 4.3, d)
        for (bx, bz), along_x in ((NORTH, True), (MIDDLE, False), (EAST, False)):
            for side in (-9, 9):     # Auffahrten auf Brückenhöhe
                at = (bx + side, bz) if along_x else (bx, bz + side)
                k = 1 - smooth(4, 11, math.hypot(x - at[0], z - at[1]))
                y += (BRIDGE_Y - 0.1 - y) * k * smooth(2.5, 4.5, d)
    return y


def height(x, z):
    return beach_height(x, z) if z >= BACK else hinterland(x, z)


GRID = [[math.floor(height(x, z) * 10 + 0.5) for x in range(XMIN, XMAX + 1, 3)] for z in range(ZMIN, ZMAX + 1, 3)]


def ground(x, z):
    """Höhe wie im Spiel: Dreiecke des gerundeten Rasters."""
    fx, fz = (x - XMIN) / 3, (z - ZMIN) / 3
    i, j = min(int(fx), len(GRID[0]) - 2), min(int(fz), len(GRID) - 2)
    tx, tz = fx - i, fz - j
    a, b, c, d = GRID[j][i], GRID[j][i + 1], GRID[j + 1][i], GRID[j + 1][i + 1]
    return (a + (b - a) * tx + (c - a) * tz if tx + tz <= 1 else d + (c - d) * (1 - tx) + (b - d) * (1 - tz)) / 10


# ------------------------------------------------------------------ Bodenfarben
def road_distance(x, z):
    return min(distance(x, z, r) for r in ROADS)


def field(x, z):
    return next((f for f in FIELDS if rect(x, z, *f[:4]) < 0), None)


def paint(x, z):
    coast = shore(x) - z
    noise = math.sin(x * 0.91 + z * 0.33) + math.cos(x * 0.37 - z * 0.81)
    if z < BACK:
        d = river_distance(x, z)
        if d < 2.4:
            return "l"
        if d < 5 + noise * 0.5:
            return "s"
        if rect(x, z, 0, -500, 38, 26) < 0 or rect(x, z, 0, -532, 22 + noise, 9) < 0:
            return "a"
        if road_distance(x, z) < 3.4 + noise * 0.4:
            return "d"
        if any(math.hypot(x - cx, z - cz) < r + noise * 0.6 for cx, cz, r in HOLES):
            return "m"
        if rect(x, z, B[0], B[1], 13, 8) < noise * 2:
            return "u"
        if rect(x, z, 0, -384, 19, 14) < noise * 1.6:
            return "e"
        f = field(x, z)
        if f and road_distance(x, z) > 6:
            return f[4][int(z // 2) % 2]
        return "h" if noise < -0.6 else "g"
    if coast < -5:
        return "b"
    a = abs(x)
    if a < 25 and -1 < z < 19 and (a < 10 or a > 20 or z < 4 or z > 14) or 12 < a < 24 and 18 < z < 29:
        return "a"
    if coast < 17 + noise * 2:
        return "s"
    if min(distance(x, z, r) for r in BEACH_ROADS + (ROADS[:2] if z < 40 else [])) < 4.7 + noise * 0.65:
        return "d"
    if any(math.hypot(x - cx, z - cz) < r + noise for cx, cz, r in CRATERS):
        return "m"
    if z > 20 + noise * 5:
        return "d" if noise < -0.5 - 0.9 * smooth(24, 50, z) else "s"
    return "h" if noise < -0.6 else "g"


# ------------------------------------------------------------------ Bauten
lines = ["# Coast Zero – Küste. Erzeugt mit python tools/make_coast.py.", f"bounds {XMIN} {XMAX} {ZMIN} {ZMAX}", "labels A B C S", "boatmin 133", "look fein blender", "fenster",
         f"grid {XMIN} {ZMIN} 3 {len(GRID[0])} {len(GRID)}"]
lines += ["r " + " ".join(map(str, row)) for row in GRID]
lines.append(f"paint 2 {(XMAX - XMIN) // 2} {(ZMAX - ZMIN) // 2}")
lines += ["p " + "".join(paint(x + 1, z + 1) for x in range(XMIN, XMAX, 2)) for z in range(ZMIN, ZMAX, 2)]
boxes = []


def num(v):
    return f"{round(float(v), 2) + 0.0:g}" if abs(v) < 1000 else str(v)


def put(*parts):
    lines.append(" ".join(p if isinstance(p, str) else num(p) for p in parts))


def raw(x, z, sx, sz, h, mat):
    boxes.append((x, z, sx, sz, h, mat))
    put("box", x, z, sx, sz, h, mat)


def box(x, z, sx, sz, h, mat):
    if mat != SANDBAG:
        return raw(x, z, sx, sz, h, mat)
    # Sandsäcke als schmale Reihe halber Würfel (0,5 m, 0,9 m hoch), lückenlos entlang der längeren Seite; man springt darüber.
    length = max(sx, sz)
    count = max(1, math.ceil(length / 0.5))
    for i in range(count):
        u = (i + 0.5) * length / count - length / 2
        raw(*((x + u, z) if sx >= sz else (x, z + u)), 0.5, 0.5, 0.9, SANDBAG)


def bags(x, z, along_x, length):
    box(x, z, length if along_x else 0.5, 0.5 if along_x else length, 0.9, SANDBAG)


def roof(x, z, sx, sz, h, mat, clearance):
    put("roof", x, z, sx, sz, h, mat, clearance)


FIRING = []            # Schussfelder der Geschütze an Hof und Lager: x, z, Blickrichtung, Weite


def in_firing_field(x, z, pad=0.0):
    """Liegt etwas mit Halbmesser `pad` vor einem Geschütz, bis 60 Grad zu jeder Seite?"""
    for gx, gz, yaw, reach in FIRING:
        a = math.radians(yaw)
        ahead, aside = -math.sin(a) * (x - gx) - math.cos(a) * (z - gz), abs(math.cos(a) * (x - gx) - math.sin(a) * (z - gz))
        # Abstand zur Flanke des Kegels, nach außen positiv
        if math.hypot(x - gx, z - gz) < reach + pad and ahead > -pad and aside * 0.5 - ahead * 0.866 < pad:
            return True
    return False


def vehicle(kind, x, z, yaw, *rest, art="vehicle"):
    if kind in (MG, CANNON, AA) and z < BACK:
        FIRING.append((x, z, yaw, 60 if kind == MG else 45))
    put(*art.split(), kind, x, z, yaw, *rest)


def mg_nest(x, z, yaw):
    """Runde Sandsackstellung mit bemannbarem MG: vorn geschlossen, hinten offen. Nur auf Mitten der 2-m-Wegezellen
    und in geraden Richtungen, sonst fänden Bots nicht hinein."""
    assert yaw % 90 == 0
    for bag in nest(x, z, yaw):
        raw(*bag)
    vehicle(MG, x, z, yaw, art="botvehicle")


def rubble(x, z, count, spread):
    """Trümmerhaufen: Brocken als Kulisse, dazu ein niedriger Quader als Deckung, über den man springt."""
    for i in range(count):
        a, r, s = i * 2.4, spread * math.sqrt((i + 0.5) / count), 0.6 + i * 0.37 % 0.7
        px, pz = x + math.cos(a) * r, z + math.sin(a) * r
        y = ground(px, pz)
        put("deco", px - s * 0.7, y - 0.15, pz - s * 0.6, px + s * 0.7, y + s, pz + s * 0.6, RUBBLE)
    raw(x, z, spread * 1.5, spread * 1.5, 0.9, CLIP)


def burnt_tank(x, z, yaw, look):
    """Zerstörter Panzer wie in der Stadt: gezeichnet von tank_wreck.gd (Drehung plus 360 je Zerstörungsbild),
    Kollision für Wanne, Turm und bei Bild 1 den abgesprengten Turm samt Rohr. 0 blickt nach Norden."""
    y = ground(x, z)
    put("deco", x - 2.25, y, z - 2.25, x + 2.25, y + 2, z + 2.25, WRECK, str(yaw + 360 * look))
    parts = [(-2.25, -3.25, 2.25, 3.25, 2)]
    parts += [(2.75, 0, 5.5, 3, 1.1), (3.875, -3.5, 4.375, 0, 0.9)] if look == 1 else [(-1.375, -1.25, 1.375, 1.875, 3)]
    for x0, z0, x1, z1, h in parts:
        for _ in range(yaw // 90):
            x0, z0, x1, z1 = z0, -x0, z1, -x1
        raw(x + (x0 + x1) / 2, z + (z0 + z1) / 2, abs(x1 - x0), abs(z1 - z0), h, CLIP)


def bale(x, z, turn=0):
    """Liegender Rundballen, Achse nach Drehung in Grad."""
    put("prop bale", x, z, turn)
    across = 45 < turn % 180 < 135
    raw(x, z, 1.7 if across else 1.4, 1.4 if across else 1.7, 1.6, CLIP)


def bale_upright(x, z):
    put("prop bale_upright", x, z, 0)
    raw(x, z, 1.5, 1.5, 1.4, CLIP)


def bale_stack(x, z):
    """Zwei Ballen nebeneinander, einer obenauf."""
    put("prop bale_stack", x, z, 0)
    raw(x, z, 1.4, 3.4, 1.6, CLIP)
    raw(x, z, 1.4, 1.5, 3.0, CLIP)


lines.append("# Träger und Begleitschiff: Deckflächen und Rümpfe sind Teil der Kartenkollision.")
CX, CZ = CARRIER
lines += [f"deck {CX} {CZ} 96 28 0 2.8 carrier", f"deck {SX} {SZ} 58 16 180 2.8 warship"]
# Der Turm steht an der Bordkante zur Küste: Dahinter steigt man geschützt ein. Die Landebahn (z ab CZ - 6) bleibt frei.
for part in carrier_tower(CX + 4, CZ - 9.9):
    box(*part)
# Das Kriegsschiff ist ein Kreuzer: Seine Aufbauten zeichnet und prüft das Spiel selbst, er fährt mit seinem Deck.
# "fwd" gilt nur beim Angriff vom Meer, "rev" nur beim Angriff vom Festland.
# Die Boote liegen knapp neben der Bordwand und vom Deck aus in Reichweite, am Träger vor Bug und Heck am seeseitigen
# Ende: Dort kommt man vom Einstieg gedeckt hin, und die Fahrt zum Strand ist frei.
vehicle(BOAT, CX - 50.4, CZ + 11, 0, 18, art="fwd reservevehicle")
vehicle(BOAT, CX + 50.4, CZ + 11, 0, art="fwd vehicle")
vehicle(BOAT, SX, SZ + 11, -90, art="fwd vehicle")      # am Kreuzer an der Seeseite, gleich neben dem Einstieg
vehicle(TANK, 27, 114, 0, art="fwd vehicle")
vehicle(CRUISER, SX, SZ, 90)
vehicle(HELI, CX + 38, CZ + 4, 90, 22, art="fwd reservevehicle")
vehicle(PLANE, CX + 24, CZ + 7, 90, 25, art="fwd reservevehicle")
for x in (-7, 7):
    vehicle(TANK, x, -130 + BASE_Z, 180, art="rev vehicle")
vehicle(HELI, 17, -160 + BASE_Z, 180, 22, art="rev reservevehicle")
vehicle(PLANE, 0, -118 + BASE_Z, 180, 25, art="rev reservevehicle")
vehicle(CANNON, CX - 35, CZ - 9.5, 0)
# Flak an Bug und Heck des Trägers, neben der Startbahn. Der Kreuzer hat eigene Türme und Bordflak.
vehicle(AA, CX - 43, CZ - 11.5, 90)
vehicle(AA, CX + 44.5, CZ - 11.5, -90)
vehicle(TANK, -40, 6, 180, art="fwd botvehicle")
vehicle(HELI, 38, -4, 180, art="fwd botvehicle")
vehicle(HELI, 52, 100, 0, art="rev botvehicle")
# Für die langen Wege: Sobald A und B erobert sind, steht dort je ein Panzer bereit.
vehicle(TANK, 62, -14, 0, 0, art="fwd vehicle")
vehicle(TANK, -6, -212, 0, 1, art="fwd vehicle")
vehicle(TANK, 36, -410, 180, art="fwd botvehicle")

lines.append("# Strand. Sperren bleiben zwischen den beiden Auffahrten befahrbar.")
for i in range(-10, 42):
    x = -139 + i * 9
    if abs(x + 24) < 9 or abs(x - 28) < 9:
        continue
    box(x, 120 + i * 13 % 3 * 3, 2.1, 2.1, 1.4, HEDGEHOG)
    # Zweiter, lockerer Riegel auf halber Höhe
    z = 66 + i * 7 % 5 * 6
    if i % 2 and min(distance(x, z, r) for r in BEACH_ROADS) > 8:
        box(x, z, 2.1, 2.1, 1.4, HEDGEHOG)
for x, z in [(-111, 92), (-78, 103), (-55, 94), (4, 109), (60, 100), (82, 107), (114, 95), (-92, 60), (-28, 52), (6, 70), (64, 62), (92, 70), (126, 58), (-130, 70),
             (-168, 94), (-200, 80), (-226, 100), (-184, 58), (170, 88), (198, 100), (214, 56), (230, 84)]:
    box(x, z, 7, 1.1, 1.05, SANDBAG)
    box(x - 3.2, z - 2, 1.1, 4, 1.05, SANDBAG)
box(-84, 27, 24, 1.8, 1.7, WALL)
box(102, 27, 25, 1.8, 1.7, WALL)
# Stacheldraht (je Feld 2 m): Zu Fuß springt man darüber, Kugeln gehen oberhalb der Knie hindurch.
for x, z, fields in [(-98, 112, 4), (-68, 84, 4), (-8, 88, 4), (12, 90, 4), (73, 114, 4), (102, 84, 4), (130, 104, 4), (-122, 90, 4), (-80, 76, 4), (-14, 76, 4),
                     (10, 84, 3), (78, 74, 4), (112, 76, 4), (-134, 58, 4), (-96, 44, 4), (-20, 60, 4), (-4, 58, 4), (20, 62, 4), (86, 46, 4), (108, 48, 4),
                     (-180, 112, 4), (-212, 92, 4), (-170, 72, 4), (186, 76, 4), (220, 113, 4), (166, 62, 4)]:
    for i in range(fields):
        box(x + (i - (fields - 1) / 2) * 2, z, 2, 0.6, 0.6, WIRE)
for wreck in [(-84, 92, 0, 1), (-12, 116, 0, 2), (7, 62, 0, 0), (92, 60, 270, 2), (74, 92, 0, 1), (-104, 66, 90, 0)]:
    burnt_tank(*wreck)

# Strandfestung (Geländeform in fort): Betonkanten, auf denen man steht und die man mit einem Sprung erklimmt.
FORT_ROOM = 2.7


def between(x0, z0, x1, z1, h):
    w, d = x1 - x0, z1 - z0
    if h == FORT_ROOM:     # Bunkerwand, die nach mehreren Treffern bricht: 0,8 m dick, an den Enden etwas länger, damit die Ecken dicht sind
        w, d = (w + 0.22, 0.8) if w >= d else (0.8, d + 0.22)
    box((x0 + x1) / 2, (z0 + z1) / 2, round(w, 2), round(d, 2), h, CONCRETE if h > 1 else WALL)


between(-12, 18, 12, 21, 0.75)
for side in (-1, 1):
    def both(x0, z0, x1, z1, h=FORT_ROOM):    # auf der Westseite gespiegelt
        between(min(side * x0, side * x1), z0, max(side * x0, side * x1), z1, h)
    both(3, -3, 27, 0, 0.75)
    both(24, 0, 27, 15, 0.75)
    # Grasinsel mit umlaufender Kante, darauf Kisten
    both(9, 3, 21, 6, 0.75)
    both(9, 12, 21, 15, 0.75)
    both(9, 6, 12, 12, 0.75)
    both(18, 6, 21, 12, 0.75)
    box(side * 15, 9, 2, 2, 1.2, WOOD)
    # Kommandobunker: Eingänge hinten und an den Seiten, vorn ein Sehschlitz über den Graben hinweg
    both(5, 3, 6, 7.8)
    both(5, 10.2, 6, 15)
    both(2.2, 3, 5, 4)
    both(3.4, 14, 5, 15)
    both(0, 14, 3.4, 15, 1.5)
    box(side * 2.6, 12, 0.8, 0.8, FORT_ROOM, CONCRETE)
    # Kisten auf den Kanten; sie halten auch Bot-Panzer davon ab, auf die Anlage zu fahren
    for x, z in [(3, 19.5), (8.5, 19.5), (4, -1.5), (9.5, -1.5)]:
        box(side * x, z, 1.4, 1.2, 1.95, WOOD)
    # MG-Bunker: Eingang aus dem vorderen Graben, Schießscharten zum Strand und zur Flanke
    both(12, 18, 15.8, 19)
    both(18.2, 18, 24, 19)
    both(12, 19, 13, 27)
    both(23, 19, 24, 21)
    both(23, 21, 24, 24.5, 1.3)
    both(23, 24.5, 24, 27)
    both(13, 26, 15.8, 27, 1.3)
    both(20.2, 26, 23, 27, 1.3)
    box(side * 18, 21.6, 0.8, 0.8, FORT_ROOM, CONCRETE)
    box(side * 21.8, 20, 1.4, 1.2, 1.2, WOOD)
    roof(side * 18, 22.5, 13, 10, 0.6, CONCRETE, FORT_ROOM)
roof(0, 9, 13, 13, 0.6, CONCRETE, FORT_ROOM)
box(-44, 24, 3, 3, 1.5, ROCK)
box(46, 9, 3, 4, 1.8, ROCK)
for x in (-18, 18):
    for bag in nest(x, 25.6, 180):
        raw(*bag)
    vehicle(MG, x, 25.6, 180, art="botvehicle")

lines.append("# Zwischen A und B: Riegel aus Felsen, Panzersperren und Mauer. Panzer kommen nur auf dem rechten Weg durch, zu Fuß geht es überall.")
for i in range(9):                                    # Lücken auf Zellenmitten der Wegsuche
    box(-115 + i * 4, -103, 2.1, 2.1, 1.4, HEDGEHOG)
    box(-113 + i * 4, -113, 2.1, 2.1, 1.4, HEDGEHOG)
for i in range(14):
    box(-237 + i * 9, round(-105 + 5 * math.sin((-237 + i * 9) * 0.05)), 6.4, 5, 3 + i % 3, ROCK)
box(-75, -106, 6.4, 5, 4, ROCK)
box(-66, -107, 6.4, 5, 3, ROCK)
for i in range(14):
    box(-57 + i * 9, round(-105 + 4 * math.sin((-57 + i * 9) * 0.05)), 6, 0.8, 1.3, WALL)

lines.append("# B: Bauernhof. Mauern aus Quadern, Dachstühle, Traktor und Ballen zeichnet client/scripts/farm.gd.")
T = 0.6                # so dünn, dass die Mauern herausbrechen wie bei jedem anderen Haus


def wall_x(z, *pieces, mat):
    for x0, x1, h in pieces:
        raw((x0 + x1) / 2, z, x1 - x0, T, h, mat)


def wall_z(x, *pieces, mat):
    for z0, z1, h in pieces:
        raw(x, (z0 + z1) / 2, T, z1 - z0, h, mat)


# Haupthaus: x -54,5 bis -41,5, z -199,5 bis -190,5; Tür nach Süden, der Ostgiebel ist eingeschossen
wall_x(-199.2, (-54.5, -50, 4), (-50, -48, 1.1), (-48, -44.5, 4), (-44.5, -43, 1.1), (-43, -41.5, 2.4), mat=HOUSE)
wall_x(-190.8, (-54.5, -50, 4), (-48, -44, 4), (-44, -41.5, 1.1), mat=HOUSE)
wall_z(-54.2, (-198.9, -191.1, 4), mat=HOUSE)
wall_z(-41.8, (-198.9, -197, 3), (-194, -192.6, 2), (-192.6, -191.1, 1.1), mat=HOUSE)
roof(-50.6, -195, 7.8, 9, 0.3, WOOD, 3.4)
raw(-51.6, -197.4, 1.1, 1.1, 3.4, CLIP)
put("prop farmhouse", -48, -195, 0)
# Großer Schuppen, ausgebrannt: x -29,5 bis -18,5, z -194,5 bis -177,5; Tor zum Hof, Südgiebel offen
wall_z(-29.2, (-194.5, -189.2, 5.4), (-184.8, -177.5, 5.4), mat=WOOD)
wall_z(-18.8, (-194.5, -182, 5.4), (-180, -177.5, 5.4), mat=WOOD)
wall_x(-194.2, (-28.9, -19.1, 5.4), mat=WOOD)
wall_x(-177.8, (-28.9, -26.6, 4), (-26.6, -24.4, 1.1), (-22, -20.8, 1.1), (-20.8, -19.1, 4.8), mat=WOOD)
roof(-24, -189.3, 11, 10.4, 0.3, WOOD, 5.2)
put("prop barn", -24, -186, 270)
# Kleiner Schuppen: x -61,75 bis -56,25, z -183,5 bis -176,5; Tür nach Osten
wall_z(-61.45, (-183.5, -176.5, 3), mat=WOOD)
wall_z(-56.55, (-183.5, -180, 3), (-178, -176.5, 3), mat=WOOD)
wall_x(-183.2, (-61.15, -56.85, 3), mat=WOOD)
wall_x(-176.8, (-61.15, -56.85, 3), mat=WOOD)
roof(-59, -180, 5.5, 7, 0.2, WOOD, 2.8)
put("prop shed", -59, -180, 90)
put("prop tractor", -41, -180, 35)
raw(-41, -180, 2.6, 3.4, 1.6, CLIP)
for x, z, turn in [(-46, -179, 75), (-52, -186, 100), (-36.5, -198, 10), (-52, -168.5, 60), (-27, -200, 45), (-16, -175, 15), (-12, -204, 80), (-34, -190, 130)]:
    bale(x, z, turn)
for x, z in [(-49, -175), (-50.8, -175.6), (-31, -202), (-62, -191)]:
    bale_upright(x, z)
bale_stack(-34.5, -177)
bale_stack(-38, -203)
for x, z, along_x, length in [(-28, -173, True, 5), (-55, -172, True, 4), (-66, -189, False, 5), (-15, -194, False, 4)]:
    bags(x, z, along_x, length)
rubble(-39.5, -194.5, 8, 1.5)
rubble(-24, -175, 8, 1.6)
for x0, z0, x1, z1 in [(-68, -168, -47, -168), (-33, -167, -12, -169), (-69, -169, -69, -187), (-68, -207, -44, -207)]:
    put("prop fence", (x0 + x1) / 2, (z0 + z1) / 2, round(-math.degrees(math.atan2(z1 - z0, x1 - x0))), round(math.dist((x0, z0), (x1, z1))))
mg_nest(-41, -171, 180)
vehicle(CANNON, -64, -166, 180, art="botvehicle")
vehicle(AA, 8, -200, 180, art="botvehicle")

lines.append("# Felder, Wracks und Deckung auf den langen Strecken A-B und B-C")
for cx, cz, hx, hz, stripes in FIELDS:
    if stripes == "uv" or cz == -215 and cx == 45:
        for i in range(9):
            x, z = cx + (i % 3 - 1) * hx * 0.72 + i * 5 % 7, cz + (i // 3 - 1) * hz * 0.7
            if road_distance(x, z) > 6 and not in_firing_field(x, z, 1) and all(math.hypot(x - a, z - b) > r + 1 for a, b, r in HOLES):
                bale(round(x), round(z), i * 37 % 180)
for wreck in [(12, -58, 0, 1), (88, -128, 180, 0), (-24, -272, 90, 2), (117, -268, 0, 1)]:
    burnt_tank(*wreck)
for x, z, along_x, length in [(-10, -48, True, 5), (24, -70, True, 5), (-38, -84, True, 5), (62, -72, False, 4), (92, -88, False, 4), (14, -128, True, 5), (-24, -140, True, 5),
                              (58, -132, True, 5), (-66, -150, False, 4), (-26, -236, True, 5), (10, -262, True, 5), (-44, -280, True, 5), (22, -310, True, 5),
                              (-22, -318, True, 5), (100, -215, False, 4), (138, -285, False, 4), (-128, -262, False, 4), (-146, -350, False, 4)]:
    bags(x, z, along_x, length)
for x, z, w, d in [(-66, -222, 14, 0.8), (-10, -222, 14, 0.8), (34, -213, 0.8, 16), (80, -238, 0.8, 18), (10, -240, 18, 0.8), (24, -271, 24, 0.8), (97, -290, 0.8, 16)]:
    box(x, z, w, d, 1.1, WALL)
for x, z in [(30, -100), (-50, -130), (8, -280), (-36, -262), (-120, -430)]:
    rubble(x, z, 9, 1.8)

lines.append("# Fluss mit drei Brücken: Nord und Mitte sind eingestürzt und haben nur einen Bohlensteg, die östliche trägt Panzer.")
for (x, z), along_x in ((NORTH, True), (MIDDLE, False)):
    angle = 0 if along_x else 90
    for side in (-6.5, 6.5):
        put("deck", *((x + side, z) if along_x else (x, z + side)), 5, 6, angle, BRIDGE_Y, "hidden")
    # Der Steg liegt auf einer Zellenreihe der Wegsuche und ist schmaler als ein Panzer.
    put("deck", *((x, z + 1) if along_x else (x + 1, z)), 9, 2, angle, BRIDGE_Y + 0.05, "hidden")
    put("prop bridge_broken", x, z, angle, BRIDGE_Y)
    for side in (-1, 1):                               # Trümmer auf den Stümpfen, abseits des Stegs
        raw(*((x + side * 7, z - 1.8) if along_x else (x - 1.8, z + side * 7)), 1.8, 1.8, 0.9, CLIP)
put("deck", *EAST, 18, 7, 90, BRIDGE_Y, "hidden")
put("prop bridge", *EAST, 90, BRIDGE_Y)
for x, z, along_x, length in [(-7, -333, True, 4), (8, -333, True, 4), (-8, -357, True, 5), (8, -357, True, 5), (127, -333, True, 4), (143, -333, True, 4), (127, -357, True, 4),
                              (143, -357, True, 4), (-100, -427, False, 4), (-100, -441, False, 4), (-76, -427, False, 4), (-76, -441, False, 4), (-30, -364, True, 4),
                              (30, -354, True, 4), (60, -351, True, 4), (95, -354, True, 4)]:
    bags(x, z, along_x, length)
for x, z in [(-12, -339), (13, -351), (-79, -424), (-99, -446), (20, -335)]:
    rubble(x, z, 8, 1.7)

lines.append("# C: Funklager")
for z in (-375, -385, -395):
    box(-16, z, 8, 5.5, 2.3, TENT)
box(14, -397, 14, 7, 3.4, BARRACK)      # Türen auf Zellenmitten der Wegsuche
box(17, -374, 2.6, 6.4, 2.6, TRUCK)
box(22, -375, 2.6, 6.4, 2.6, TRUCK)
for x, z, s in [(-6, -377, 1.6), (-4.3, -377.4, 1.5), (9, -391, 1.6), (-8, -392, 1.6), (5, -372, 1.6)]:
    box(x, z, s, s, 1.4, WOOD)
for x0, x1 in ((-25, -8), (9, 25)):
    box((x0 + x1) / 2, -404, x1 - x0, 0.9, 2.4, FENCE)
box(-25, -397.5, 0.9, 13, 2.4, FENCE)
box(-25, -376.5, 0.9, 11, 2.4, FENCE)
box(27, -397, 0.9, 14, 2.4, FENCE)
# Funkturm: vier Füße, dazwischen kann man durch
for sx in (-1.9, 1.9):
    for sz in (-1.9, 1.9):
        raw(9 + sx, -383 + sz, 0.6, 0.6, 5, CLIP)
put("prop radiomast", 9, -383, 0)
for sx in (-1.6, 1.6):
    for sz in (-1.6, 1.6):
        box(-20 + sx, -366 + sz, 0.5, 0.5, 5, WOOD)
put("prop tower", -20, -366, 1)
mg_nest(-9, -367, 180)
mg_nest(9, -367, 180)
mg_nest(27, -383, 270)
vehicle(CANNON, -36, -378, 180, art="botvehicle")
vehicle(AA, 30, -363, 180, art="botvehicle")

lines.append("# Rote Basis. Von hier rückt die Garnison nach. Kein Einnahmeziel.")
for x in (-33, 33):
    box(x, -153 + BASE_Z, 17, 12, 5.5, BARRACK)
    box(x, -134 + BASE_Z, 19, 1.6, 2.8, WALL)
    box(x * 1.48, -158 + BASE_Z, 1.6, 49, 3.2, WALL)
box(0, -174 + BASE_Z, 28, 12, 6, BARRACK)      # dahinter der Hof, siehe unten
for x in (-17, 17):
    for dx in (-1.6, 1.6):
        for dz in (-1.6, 1.6):
            box(x + dx, -137 + BASE_Z + dz, 0.5, 0.5, 5, WOOD)
    put("prop tower", x, -137 + BASE_Z, 1)

# ------------------------------------------------------------------ Ziele, Startplätze, Posten
lines += ["sections 2 3 4 1", f"obj 0 {A[0]} {A[1]} 15 Strandkopf", f"obj 1 {B[0]} {B[1]} 15 Bauernhof", f"obj 2 {C[0]} {C[1]} 15 Funklager",
          # Brückenkopf: ungedeckter Vorposten der Verteidiger. Ist er gefallen, steigen die Angreifer hinter der Ufermauer ein.
          f"obj 3 {S[0]} {S[1]} 15 Strand", "outpost 3"]
people = []


def person(*line, x, z, tail=()):
    people.append((x, z))
    put(*line, x, z, *tail)


# Die Plätze gehen der Reihe nach an die Spieler: je zwei auf den Träger, einer aufs Kriegsschiff.
# Auf dem Träger liegen sie hinter der Mitte des Turms, Blick zum näheren Boot.
carrier = [(CX + dx, CZ - 3.5, 90 if dx < 5 else -90) for dx in (6, 2, 10, 0, 8, 4)]
for i, (x, z, yaw) in enumerate([(SX + dx, SZ + 6, 180) for dx in (3, 0, 6)]):      # Seeseite des Brückenhauses
    for own in carrier[i * 2:i * 2 + 2]:
        put("spawn 0", *own)
    put("spawn 0", x, z, yaw, "Kriegsschiff")
put("spawn 1", *B, 0)
put("spawn 2", *C, 0)
GUARDS = [
    [(0, 8), (-2.5, 16.5), (2.5, 16.5), (-10, 16.5), (10, 16.5), (-15, 22.5), (15, 22.5), (-7.5, 6), (7.5, 6), (-22.5, 8), (22.5, 8), (-15, 1.5), (15, 1.5), (0, -10)],
    [(-41, -173), (-49, -193), (-35, -174), (-24, -182), (-45, -183), (-33, -181), (-59, -174), (-29, -171), (-53, -170), (-38, -190), (-20, -174), (-13, -190), (-63, -186), (-47, -203)],
    [(-9, -369), (9, -369), (25, -383), (-3, -380), (0, -361), (4, -390), (-9, -383), (13, -378), (-13, -361), (15, -361), (-27, -368), (29, -368), (-3, -398), (-40, -384)],
]
for stage, posts in enumerate(GUARDS):
    for x, z in posts:
        person("guard", stage, x=x, z=z, tail=(180,))
    # Nachschub der Garnison: aus der Tiefe, aber nicht den ganzen Weg von der Basis
    for x, z in [((-70, -165), (-24, -163), (16, -160)), ((-22, -290), (-2, -290), (14, -296)), ((-12, -484), (0, -484), (12, -484))][stage]:
        person("botspawn", stage, x=x, z=z)
lines.append("# Gegenrichtung: Angriff aus der roten Basis, Nachschub der Verteidiger von der Seeseite.")
for goal, spots in enumerate([[(-24, 126), (0.5, 130), (28, 126)], [(-52, -92), (4, -90), (52, -95)], [(-46, -262), (-8, -252), (34, -262)]]):
    for x, z in spots:
        person("rev botspawn", goal, x=x, z=z)

# ------------------------------------------------------------------ Bäume und Hecken
rnd = random.Random("kueste")
MACHINES = [tuple(map(float, l.split()[l.split().index(k) + 2:][:2])) for l in lines for k in ("vehicle", "botvehicle", "reservevehicle") if k in l.split()]
blocks = [b for b in boxes if b[1] < BACK + 5]
cells = {}


def clear(x, z, gap):
    if field(x, z) or road_distance(x, z) < 5.5 or river_distance(x, z) < 6.5 or min(math.dist((x, z), b) for b in (NORTH, MIDDLE, EAST)) < 15:
        return False
    if rect(x, z, *B, 32, 24) < 0 or rect(x, z, 0, -384, 32, 26) < 0 or rect(x, z, 0, -500, 55, 36) < 0 or not (XMIN + 4 < x < XMAX - 4 and ZMIN + 4 < z < BACK - 8):
        return False
    if abs(x) < 16 and z < -400:             # Startbahn des Jägers aus der roten Basis
        return False
    if any(math.hypot(x - a, z - b) < 5 for a, b in people) or any(math.hypot(x - a, z - b) < 9 for a, b in MACHINES):
        return False
    if any(rect(x, z, b[0], b[1], b[2] / 2, b[3] / 2) < 2.5 for b in blocks):
        return False
    i, j = int(x // 8), int(z // 8)
    return all(math.hypot(x - a, z - b) > gap for p in (-1, 0, 1) for q in (-1, 0, 1) for a, b in cells.get((i + p, j + q), ()))


trees = 0
for _ in range(9000):
    x, z = round(rnd.uniform(XMIN, XMAX), 1), round(rnd.uniform(ZMIN, BACK), 1)
    wood = math.sin(x * 0.045 + 1) + math.cos(z * 0.04 + x * 0.012) > 0.5
    if rnd.random() < (0.95 if wood else 0.16) * (0.5 + 0.5 * smooth(40, 120, abs(x))) and clear(x, z, 6.5):
        cells.setdefault((int(x // 8), int(z // 8)), []).append((x, z))
        put("box", x, z, 0.6, 0.6, round(rnd.uniform(5, 6.5), 1), TREE)
        trees += 1
        if trees == 680:
            break

lines.append("# Rückseite der roten Basis: Die Mauer schließt beiderseits an die Halle an, an den Seiten bleibt je ein Tor.")


def in_yard(line):
    p = line.split()
    return p[:1] == ["box"] and p[6] == str(TREE) and rect(float(p[1]), float(p[2]), 0, -534, 50, 12) < 0


lines = [line for line in lines if not in_yard(line)]      # erst jetzt gerodet, damit der Wald ringsum bleibt
for side in (-1, 1):
    box(side * 31.82, -203.2 + BASE_Z, 35.64, 1.6, 3.2, WALL)
    box(side * 48.84, -196.2 + BASE_Z, 1.6, 12.4, 3.2, WALL)
# Gesperrt ist die ganze Basis bis zum Kartenrand samt den Seitentoren.
lines += ["fwd hq 1 -67 -552 67 -469", "rev hq 0 -67 -552 67 -469"]
# Die Startbahn des Jägers vor der roten Basis (siehe `clear`) ist zugleich deren Flugplatz.
lines += ["# airfield ziel|hq0|hq1 x1 z1 x2 z2 breite: Flugplatz; hier werden Jäger und Hubschrauber des Besitzers versorgt",
          "airfield hq1 0 -469 0 -396 32"]

path = pathlib.Path(__file__).resolve().parent.parent / "client" / "level" / "coast.txt"
path.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
# Begehbare Gebäude, Kulisse, Büsche und Schränke wie auf den anderen Karten
print(f"{trees} Bäume, {rooms.add_to(path)} Gebäude, {clutter.add_to(path)} Kulissenquader, {bushes.add_to(path)} Büsche, {lockers.add_to(path)} Schränke")
# Hecken rund um die Felder: nur Optik, wie alle Büsche
hedge = []
for cx, cz, hx, hz, _ in FIELDS:
    for z in (cz - hz - 1, cz + hz + 1):
        hedge += [(x, z) for x in range(cx - hx, cx + hx + 1, 4) if x // 4 % 6 and road_distance(x, z) > 5 and all(rect(x, z, b[0], b[1], b[2] / 2, b[3] / 2) > 1.5 for b in blocks)]
text = path.read_text(encoding="utf-8") + "".join(f"prop bush {x} {z} {1 + x // 4 % 2}\n" for x, z in hedge)


def in_the_way(line):
    """Bewuchs und zufällige Kulisse, die ein Schussfeld verdeckten. Von Hand gesetzte Deckung bleibt."""
    p = line.split()
    if p[:2] == ["prop", "bush"]:
        return in_firing_field(float(p[2]), float(p[3]), 1.2)
    if p[:1] != ["box"]:
        return False
    x, z, w, d = map(float, p[1:5])
    return in_firing_field(x, z, 2.6) if p[6] == str(TREE) else line in scattered and in_firing_field(x, z, max(w, d) / 2)


scattered = set(text[text.index(clutter.BEGIN):text.index(clutter.END)].splitlines())
kept = [line for line in text.splitlines() if not in_the_way(line)]
print(f"{len(text.splitlines()) - len(kept)} Hindernisse aus den Schussfeldern genommen")
text = "\n".join(kept) + "\n"
path.write_text(text, encoding="utf-8", newline="\n")

# Ufermauer am Strand: nach Land hin dicht und unzerstörbar, zur See offen. Durch die Lücken geht es hinauf, davor steht je eine Blende.
lines = ["# Strand S: Ufermauer und Posten"]
for x0, x1 in ((-18, -9), (-5.5, 5.5), (9, 18)):
    put("box", (x0 + x1) / 2, S[1] - 13, x1 - x0, 1.4, 3.2, WALL)
for side in (-1, 1):
    put("box", side * 17.3, S[1] - 8.8, 1.4, 7, 3, WALL)
    put("box", side * 7.25, S[1] - 18.5, 6.5, 1.4, 2.8, WALL)
for x, z in [(-14, -9), (-10, -9), (-3, -9), (3, -9), (10, -9), (14, -9), (-7, -4), (10, -4), (-1, 2), (11, 1), (-15, -3), (15, -3)]:
    put("guard 3", S[0] + x, S[1] + z, 180)
for x, z in [(-30, -12), (0, -22), (30, -12)]:
    put("botspawn 3", x, z)
for x, z in [(-46, 127), (46, 127)]:
    put("rev botspawn 3", x, z)
text += "\n".join(lines) + "\n"

# Die Halle kommt erst nach Kulisse und Büschen, sonst verschöbe sie deren Zufallsfolge auf der ganzen Karte.
def yard(x, z):
    """Boden um die Halle: Beton bis hinter die Blenden, dazu ein Weg durch beide Seitentore; sonst None."""
    if rect(x, z, 0, -537, 22, 12) < 0:       # auch hinter der Rückwand, sonst wüchse von dort Gras herein
        return "a"
    return "d" if rect(x, z, 0, -527, 54, 3) < 0.4 * math.sin(x * 0.9) and rect(x, z, 0, -500, 38, 26) >= 0 else None


kept, z = [], ZMIN + 1
for line in text.splitlines():
    if line.startswith("p "):
        line = "p " + "".join(yard(XMIN + 1 + 2 * i, z) or code for i, code in enumerate(line[2:]))
        z += 2
    if not (line.startswith("prop bush") and yard(*map(float, line.split()[2:4]))):
        kept.append(line)
text = "\n".join(kept) + "\n"
walls, roofs, starts = hall(*HALL)
hx, hz, hw, hd, doors = HALL
gates = [(hx + u, hz + hd / 2) if side == "s" else (hx + (hw if side == "o" else -hw) / 2, hz + u) for side, mids in doors.items() for u in mids]
lines = ["# Halle der roten Basis: Hier steigt man geschützt ein, vor jedem Tor steht eine Blende (tools/schutz.py)."]
for part in walls:
    put("box", *part)
for part in roofs:
    put("roof", *part)
lines.append(lamps(hx, hz, hw, hd))
for x, z in starts:                    # Blick zum nächsten Tor
    gx, gz = min(gates, key=lambda g: math.dist(g, (x, z)))
    put("rev spawn 2", x, z, round(math.degrees(math.atan2(x - gx, z - gz))))
path.write_text(text + "\n".join(lines) + "\n", encoding="utf-8", newline="\n")
