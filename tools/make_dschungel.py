#!/usr/bin/env python3
"""Erzeugt client/level/dschungel.txt nach docs/konzepte/map-dschungel/.   Aufruf: python tools/make_dschungel.py [Vorschau.png]"""
from mapkit import *

m = Map("dschungel", "Dschungel", 168, 168, 3.4, 47, bump=0.45, climb=0.9, sky="b4d2d6 0.0044 15807ed8")
RIVER = curve([(-30, -200), (-44, -130), (-70, -80), (-62, -30), (-78, 20), (-52, 70), (0, 104), (50, 122), (90, 200)])
for x, z, r, h in [(-130, -110, 46, 9), (130, 100, 46, 7), (20, -150, 34, 5), (140, -40, 40, 6), (-140, 30, 30, 4)]:
    m.hill(x, z, 8, r, h)
# Fischerdorf: Lagune westlich des Flusses
LAGOON = (-92, 88)
m.H = -2.3 + (m.H + 2.3) * smooth(12, 28, np.hypot((m.X - LAGOON[0]) / 1.5, m.Z - LAGOON[1]))
m.river(RIVER, 7, 23, -2.3)
for a, b, w in [((-90, 42), (-46, 33), 7), ((-88, -44), (-44, -58), 7), ((12, 132), (34, 98), 7)]:
    m.deck(a, b, w, 4.0)
# Stege des Dorfs, alle auf einer Höhe und mit dem Ufer verbunden
m.deck((-92, 62), (-92, 116), 5, 3.4); m.deck((-118, 84), (-94, 84), 5, 3.4, ramps=False); m.deck((-90, 98), (-64, 98), 5, 3.4, ramps=False)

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
m.box(-146, 146, 14, 9, 4.5, BARRACK); m.box(-120, 154, 9, 7, 3, TENT); m.box(-106, 156, 9, 7, 3, TENT); m.tower(-150, 122, 0)
m.box(122, -160, 14, 9, 5, CONCRETE); m.box(104, -158, 9, 7, 3, TENT); m.tower(120, -140, 1); m.prop("mast", 152, -128, 1)

m.vehicle(HELI, -134, 128, 0, "fwd"); m.vehicle(TANKV, -98, 142, 0, "fwd")
m.vehicle(HELI, 146, -112, 180, "rev"); m.vehicle(TANKV, 128, -124, 180, "rev")
m.vehicle(HELI, 146, -112, 180, "fwd", "botvehicle")
m.flak(62, -104, 4)
m.settle((-126, 142))
ROADS = [curve([(-126, 142), (-92, 134), (-92, 116)]), curve([(-92, 62), (-94, 50), (-90, 42)]), curve([(-46, 33), (-10, 36), (24, 54), (24, 42)]), curve([(24, 54), (70, 60), (106, 60)]),
         curve([(106, 30), (92, -20), (94, -70), (96, -96)]), curve([(24, -30), (30, -60), (92, -80)]), curve([(-126, 142), (-60, 146), (12, 132)]), curve([(34, 98), (26, 76), (24, 54)]),
         curve([(-104, 56), (-116, 10), (-100, -36), (-88, -44)]), curve([(-44, -58), (0, -56), (30, -60)]), curve([(96, -96), (124, -126), (146, -146)])]
m.goal("A", "Fischerdorf", -92, 60, 12, [(-22, 62), (-116, 20)], [(-134, 112), (-80, 134)], posts=30)
m.goal("B", "Holzbrücke", -30, 34, 11, [(0, 70), (-24, -12)], [(-84, 46), (-104, 40)])
m.goal("C", "Tempel", *T, 11, [(60, -34), (0, -50)], [(-6, 40), (50, 60)], posts=32)
m.goal("D", "Flugzeugwrack", 112, 28, 13, [(98, -20), (140, -10)], [(60, 56), (100, 80)])
m.goal("E", "Funklager", 90, -98, 13, [(126, -132), (60, -126)], [(94, -40), (40, -64)])
m.place((-126, 142), (152, -152))
clear = lambda x, z: min(dist(x, z, r) for r in ROADS) > 5.5 and dist(x, z, RIVER) > 15 and rect_gap(x, z, (-12, -36, 60, 48)) > 0 and math.hypot(x - 112, z - 42) > 24 and math.hypot(x - 95, z + 98) > 20
m.trees(JUNGLE, 900, (-166, -166, 166, 166), 7.5, ok=clear)
m.trees(PALM, 420, (-166, -166, 166, 166), 6.5, ok=clear)
for a in [(-12, -34, -2, 46), (52, -34, 60, 46)]:
    m.trees(PALM, 4, a, 8, ok=lambda x, z: min(dist(x, z, r) for r in ROADS) > 5)

m.paint_base("z", "g", "r", 0.8)
m.paint[(m.jag > 0.6) & (m.paint == "z")] = "h"
m.paint[m.mean < 1.6] = "s"
for r in ROADS:
    m.paint_line(r, 3.4, "d", 1.4, where=m.mean > 1.2)
m.paint_disc(112, 42, 26, "e", 9); m.paint_disc(95, -98, 20, "d", 8); m.paint_disc(-128, 142, 18, "d", 8); m.paint_disc(148, -150, 20, "d", 8)
QP = np.maximum(np.abs(m.PX - T[0]), np.abs(m.PZ - T[1]))
m.paint[QP < 33] = "l"; m.paint[(QP < 33) & (m.jag > 0.35)] = "o"
m.paint[(QP > 12) & (QP < 33) & ((QP - 12) % 6 < 3)] = "t"            # Stirnseiten der Terrassen
STAIRS = (np.abs(m.PX - T[0]) < 6) & (np.abs(m.PZ - T[1]) < 36) & (QP > 12)
m.paint[STAIRS] = "c"; m.paint[STAIRS & (((m.PZ + 200) % 3) < 1.5)] = "r"
m.paint_pad(-134, 128); m.paint_pad(146, -112)
# MG-Nest an jedem Ziel (Wunschort, Blickrichtung dorthin, woher der Angriff vorwärts kommt)
for nest_at in [(-98, 52, 180), (-32, 40, 90), (24, 14, 180), (98, 32, 90), (92, -88, 180)]:
    m.mg(*nest_at)
m.write()
