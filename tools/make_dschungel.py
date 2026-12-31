#!/usr/bin/env python3
"""Erzeugt client/level/dschungel.txt nach docs/konzepte/map-dschungel/.   Aufruf: python tools/make_dschungel.py [Vorschau.png]"""
from mapkit import *

# Das Kernstück misst ±CORE; im Osten schließt ein Streifen an, damit Team 2 gleich weit zu den Zielen hat wie Team 1.
# Der Baukasten baut nur um die Mitte: Den gleich breiten Überstand im Westen schneidet `crop` am Ende wieder ab.
CORE, EAST = 168, 48
m = Map("dschungel", "Dschungel", CORE + EAST, CORE, 3.4, 47, bump=0.45, climb=0.9, sky="b4d2d6 0.0044 15807ed8")
# Unebenheit und Farbflecken des Kernstücks bleiben, wo sie waren, und setzen sich nach außen fort.
core = Map("dschungel", "Dschungel", CORE, CORE, 3.4, 47)
widen = lambda a, step: np.pad(a, ((0, 0), (round(EAST / step),) * 2), mode="wrap")
m.H, m.jag = 3.4 + widen(core.noise, GRID) * 0.45, widen(core.jag, PAINT)
m.closed += [(-m.hx, -m.hz, 4 - CORE, m.hz)]
RIVER = curve([(-30, -200), (-44, -130), (-70, -80), (-62, -30), (-78, 20), (-52, 70), (0, 104), (50, 122), (90, 200)])
for x, z, r, h in [(-130, -110, 46, 9), (130, 100, 46, 7), (20, -150, 34, 5), (140, -40, 40, 6), (-140, 30, 30, 4), (196, 74, 42, 6), (206, -34, 34, 4)]:
    m.hill(x, z, 8, r, h)
# Fischerdorf: Lagune westlich des Flusses
LAGOON = (-92, 88)
m.H = -2.3 + (m.H + 2.3) * smooth(12, 28, np.hypot((m.X - LAGOON[0]) / 1.5, m.Z - LAGOON[1]))
m.river(RIVER, 7, 23, -2.3)
for a, b, w in [((-90, 42), (-46, 33), 7), ((-88, -44), (-44, -58), 7), ((12, 132), (34, 98), 7)]:
    m.deck(a, b, w, 4.0)
# Stege des Dorfs, alle auf einer Höhe und mit dem Ufer verbunden
m.deck((-92, 62), (-92, 116), 5, 3.4); m.deck((-118, 84), (-94, 84), 5, 3.4, ramps=False); m.deck((-90, 98), (-64, 98), 5, 3.4, ramps=False)

# Startlager in zwei gegenüberliegenden Ecken der Karte, jeweils hinter einem bewachsenen Erdwall im Bogen um die Ecke.
# An beiden Enden führt ein Durchgang am Kartenrand entlang hinaus; davor verdeckt ihn ein zweiter Wall, der am Rand
# ansetzt, und ein kurzer davor die Mündung. Steiler als `climb`, also von keiner Seite zu besteigen.
def camp(*pts, side=0):
    """Punkte im Lager von Team 1 oder 2, gemessen in Metern von der Kartenecke: erst entlang x, dann entlang z."""
    return [(m.hx - a, b - m.hz) if side else (a - CORE, m.hz - b) for a, b in pts]

ARC = [(39, 15), (41, 22), (38, 31), (31, 38), (22, 41), (15, 39)]
# Kammlinie, Höhe, Abstand vom Kamm bis zum Fuß
WALLS = [(camp(*line, side=side), top + 0.3 * side, foot) for side in (0, 1) for line, top, foot in [
    (ARC, 8.0, 7.5),
    ([(66, -9), (65, 8), (62, 19)], 7.4, 7.5), ([(-9, 66), (8, 65), (19, 62)], 7.4, 7.5),
    ([(59, 42), (63, 41)] if side else [(60, 43), (70, 41)], 6.2, 5.5), ([(44, 63), (42, 71)] if side else [(43, 60), (41, 70)], 6.2, 5.5)]]
for side in (0, 1):
    m.disc(*camp((0, 0), side=side)[0], 56, 3.5, 14)
bank = np.zeros(m.X.shape)
for line, top, foot in WALLS:
    crest = top + 0.7 * np.sin(m.X * 0.31 + 1) + 0.5 * np.sin(m.Z * 0.43 + m.X * 0.12)
    bank = np.maximum(bank, crest * np.clip((foot - dist(m.X, m.Z, curve(line))) / (foot - 1.2), 0, 1))
bank[[0, -1]] = 0; bank[(m.X <= -CORE) | (m.X >= m.hx)] = 0      # sonst zöge der Client die Wälle über den Kartenrand hinaus bis zum Horizont
m.H = m.H + bank

# C: Stufentempel aus dem Gelände: vier Terrassen, Treppen im Süden und Norden
T = (24, 6)
q = np.maximum(np.abs(m.X - T[0]), np.abs(m.Z - T[1]))
m.level((T[0] - 42, T[1] - 48, T[0] + 42, T[1] + 48), 3.4, 10)
step = np.select([q <= 12, q <= 18, q <= 24, q <= 30], [16.4, 13.2, 10.0, 6.8], 0)
m.H = np.where(step > 0, step, m.H)
stairs = (np.abs(m.X - T[0]) <= 6) & (q > 12)
m.H = np.where(stairs & (np.abs(m.Z - T[1]) <= 36), 16.4 - 13.0 * np.clip((np.abs(m.Z - T[1]) - 12) / 24, 0, 1), m.H)
for sx in (-1, 1):
    for sz in (-1, 1):
        m.box(T[0] + sx * 5, T[1] + sz * 5, 1.8, 1.8, 5, TEMPLE)
m.roof(T[0], T[1], 14, 14, 1.4, TEMPLE, 5); m.roof(T[0], T[1], 10, 10, 1.2, TEMPLE, 6.4)
for sx in (-1, 1):
    for sz in (-1, 1):
        m.box(T[0] + sx * 9.6, T[1] + sz * 10, 3, 1.2, 1.3, TEMPLE)
for x, z, h in [(10, 50, 5), (38, 50, 6), (10, 60, 3), (38, 61, 5), (10, 70, 6), (38, 71, 2.4), (-14, 0, 5), (-16, 14, 3), (62, -6, 6), (63, 16, 4), (12, -40, 5), (36, -42, 3)]:
    m.box(x, z, 2, 2, h, TEMPLE); m.prop("column", x, z)
# Rest der Umfassungsmauer an der Allee zur Nordtreppe: Wer von Nordosten kommt, muss um ihr Ende herum.
for i, h in enumerate([2.4, 3.2, 2.6, 3.4, 2.8, 3.2, 2.6, 2.2]):
    m.box(33.2 + 0.25 * i, -27.5 - 5 * i, 1.6, 5.2, h, TEMPLE)
for x, z, w, d in [(18, 46, 5, 1.4), (30, 44, 5, 1.4), (15, 65, 4, 2), (-20, 24, 6, 1.5), (58, 30, 1.5, 6), (16, -46, 5, 1.4), (30, -38, 5, 1.4), (-12, -20, 1.6, 6)]:
    m.box(x, z, w, d, 1.3, TEMPLE)

# A: Hütten am und über dem Wasser
for x, z in [(-116, 64), (-134, 92), (-112, 118), (-74, 60), (-136, 70)]:
    m.box(x, z, 8, 7, 3.6, WOOD); m.prop("hut", x, z)
for x, z in [(-108, 92), (-82, 106), (-104, 76)]:
    m.prop("stilthut", x, z)
m.prop("canoe", -84, 78); m.prop("canoe", -100, 104)
m.crates((-90, 58), (-122, 80), (-124, 100), (-84, 122), (-104, 58))
for x, z, along in [(-100, 56, True), (-84, 54, True), (-122, 88, False), (-60, 52, False)]:
    m.bags(x, z, along)

# B: Brückenkopf
for x, z, along in [(-28, 26, False), (-26, 40, False), (-20, 34, False), (-98, 38, False), (-96, 48, False)]:
    m.bags(x, z, along)
m.crates((-22, 46), (-30, 48), (-14, 40)); m.tower(-10, 52, 1)

# D: Abgestürztes Flugzeug auf der Lichtung
m.prop("wreck", 112, 46); m.box(112, 46, 4.2, 26, 4.0, STEEL); m.box(101, 43, 16, 5, 1.3, STEEL); m.box(127, 50, 14, 5, 1.3, STEEL)
m.crates((102, 60), (105, 62), (120, 62), (98, 34), (124, 36))
m.rocks(94, 52, 3, 4); m.rocks(130, 34, 3, 4)
m.bags(110, 70); m.bags(96, 66)

# E: Funklager
for x, z in [(78, -108), (106, -92), (112, -112), (84, -84)]:
    m.box(x, z, 9, 7, 3, TENT)
for sx in (-2, 2):
    for sz in (-2, 2):
        m.box(98 + sx, -124 + sz, 0.8, 0.8, 4, STEEL)
m.prop("radiomast", 98, -124)
for x, z, along in [(88, -92, True), (102, -84, True), (76, -96, False), (112, -100, False), (92, -76, True)]:
    m.bags(x, z, along)
m.crates((90, -112), (100, -106), (84, -98)); m.box(70, -84, 6, 2.6, 2.4, TRUCK)

# Stützpunkte
m.box(-156, 162, 14, 9, 4.5, BARRACK); m.box(-88, 157, 9, 7, 3, TENT); m.box(-75, 158, 9, 7, 3, TENT); m.tower(-150, 90, 0)
m.box(*camp((12, 6), side=1)[0], 14, 9, 5, CONCRETE); m.box(*camp((80, 10), side=1)[0], 9, 7, 3, TENT); m.tower(124, -80, 1); m.prop("mast", *camp((5, 16), side=1)[0], 1)

m.vehicle(HELI, -124, 122, 0, "fwd"); m.vehicle(TANKV, *camp((61, 31))[0], 0, "fwd")
PAD = camp((46, 46), side=1)[0]
m.vehicle(HELI, *PAD, 180, "rev"); m.vehicle(TANKV, *camp((33, 61), side=1)[0], 180, "rev")
m.vehicle(HELI, *PAD, 180, "fwd", "botvehicle")
m.flak(62, -104, 4)
m.settle((-147, 146))
ROADS = [curve(camp((21, 22), (32, 9), (52, 6), (53, 22), (56, 34), (76, 35), (76, 52))), curve([(-92, 62), (-94, 50), (-90, 42)]), curve([(-46, 33), (-10, 36), (24, 54), (24, 42)]), curve([(24, 54), (70, 60), (106, 60)]),
         curve([(106, 30), (92, -20), (94, -70), (96, -96)]), curve([(24, -30), (25, -67), (92, -80)]), curve([(-92, 133), (-60, 146), (12, 132)]), curve([(34, 98), (26, 76), (24, 54)]),
         curve([(-104, 56), (-116, 10), (-100, -36), (-88, -44)]), curve([(-44, -58), (0, -56), (25, -67)]), curve([(96, -96), *camp((64, 52), (58, 34), (53, 22), (52, 6), (32, 9), (21, 22), side=1)]),
         curve([(-124, 122), *camp((33, 56), (22, 53), (6, 52), (9, 32), (21, 22))]), curve([(96, -96), *camp((58, 76), (36, 78), (32, 64), (22, 53), (6, 52), (9, 32), (21, 22), side=1)])]
m.goal("A", "Fischerdorf", -92, 60, 12, [(-22, 62), (-116, 20)], [(-134, 112), (-80, 134)], posts=30)
m.goal("B", "Holzbrücke", -30, 34, 11, [(0, 70), (-24, -12)], [(-84, 46), (-104, 40)])
m.goal("C", "Tempel", *T, 11, [(60, -34), (0, -50)], [(-6, 40), (50, 60)], posts=32)
m.goal("D", "Flugzeugwrack", 112, 28, 13, [(98, -20), (140, -10)], [(60, 56), (100, 80)])
m.goal("E", "Funklager", 90, -98, 13, [(126, -132), (60, -126)], [(94, -40), (40, -64)])
m.place(*camp((20, 21)), *camp((17, 19), side=1))
clear = lambda x, z: min(dist(x, z, r) for r in ROADS) > 5.5 and dist(x, z, RIVER) > 15 and rect_gap(x, z, (-12, -36, 60, 48)) > 0 and math.hypot(x - 112, z - 42) > 24 and math.hypot(x - 95, z + 98) > 20 and all(math.dist((x, z), camp((0, 0), side=side)[0]) > 36 for side in (0, 1))
inside = lambda x, z: abs(x) <= CORE - 3 and clear(x, z)
m.trees(JUNGLE, 900, (-166, -166, 166, 166), 7.5, ok=inside)
m.trees(PALM, 420, (-166, -166, 166, 166), 6.5, ok=inside)
for a in [(-12, -34, -2, 46), (52, -34, 60, 46)]:
    m.trees(PALM, 4, a, 8, ok=lambda x, z: min(dist(x, z, r) for r in ROADS) > 5)

STRIP = (CORE - 3, -166, m.hx - 2, 166)
for mat, tries, gap in [(JUNGLE, 900, 7.5), (PALM, 420, 6.5)]:       # im Streifen so dicht wie im Kernstück
    m.trees(mat, round(tries * (STRIP[2] - STRIP[0]) / 332), STRIP, gap, ok=clear)

m.paint_base("z", "g", "r", 0.8)
m.paint[(m.jag > 0.6) & (m.paint == "z")] = "h"
for line, _, foot in WALLS:                   # bewachsen, nur stellenweise schaut Erde heraus
    near = (dist(m.PX, m.PZ, curve(line)) < foot + 2) & (m.steep > 0.42)
    m.paint[near] = "z"; m.paint[near & (m.jag > 0.5)] = "h"; m.paint[near & (m.jag > 0.93)] = "e"
m.paint[m.mean < 1.6] = "s"
for r in ROADS:
    m.paint_line(r, 3.4, "d", 1.4, where=m.mean > 1.2)
m.paint_disc(112, 42, 26, "e", 9); m.paint_disc(95, -98, 20, "d", 8)
for side in (0, 1):
    m.paint_disc(*camp((19, 20), side=side)[0], 17, "d", 8)
QP = np.maximum(np.abs(m.PX - T[0]), np.abs(m.PZ - T[1]))
m.paint[QP < 33] = "l"; m.paint[(QP < 33) & (m.jag > 0.35)] = "o"
m.paint[(QP > 12) & (QP < 33) & ((QP - 12) % 6 < 3)] = "t"            # Stirnseiten der Terrassen
STAIRS = (np.abs(m.PX - T[0]) < 6) & (np.abs(m.PZ - T[1]) < 36) & (QP > 12)
m.paint[STAIRS] = "c"; m.paint[STAIRS & (((m.PZ + 200) % 3) < 1.5)] = "r"
m.paint_pad(-124, 122); m.paint_pad(*PAD)
# MG-Nest an jedem Ziel (Wunschort, Blickrichtung dorthin, woher der Angriff vorwärts kommt)
for nest_at in [(-98, 52, 180), (-32, 40, 90), (24, 14, 180), (98, 32, 90), (92, -88, 180)]:
    m.mg(*nest_at)
# Türen erst nach dem Zuschnitt, sonst gingen sie am Westrand aus der Karte hinaus.
add_rooms, rooms.add_to = rooms.add_to, lambda path: 0
m.write()


def crop(path):
    """Schneidet den Überstand im Westen ab und richtet Gebäude, Kulisse und Büsche auf der endgültigen Karte ein."""
    with open(path, encoding="utf-8") as f:
        lines = f.read().splitlines()
    for i, line in enumerate(lines):
        key, _, rest = line.partition(" ")
        if key == "bounds":
            lines[i] = f"bounds {-CORE} {m.hx} {-m.hz} {m.hz}"
        elif key == "grid":
            lines[i] = f"grid {-CORE} {-m.hz} {num(GRID)} {m.nx - round(EAST / GRID)} {m.nz}"
        elif key == "paint":
            lines[i] = f"paint {num(PAINT)} {m.mx - round(EAST / PAINT)} {m.mz}"
        elif key == "r":
            lines[i] = "r " + " ".join(rest.split()[round(EAST / GRID):])
        elif key == "p":
            lines[i] = "p " + rest[round(EAST / PAINT):]
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print(f"{m.ident}: nach dem Zuschnitt {add_rooms(path)} Gebäude begehbar, {clutter.add_to(path)} Kulissenquader, {bushes.add_to(path)} Büsche, {lockers.add_to(path)} Schränke")


crop(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "client", "level", m.ident + ".txt"))
