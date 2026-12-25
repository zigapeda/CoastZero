#!/usr/bin/env python3
"""Erzeugt client/level/hafen.txt nach docs/konzepte/map-hafen/.   Aufruf: python tools/make_hafen.py [Vorschau.png]"""
from mapkit import *

m = Map("hafen", "Hafen", 168, 144, 3.0, 61, bump=0.12, sections="1 2 2 3 4", sky="a9c3d0 0.0026")
KAI = -60
m.level((-150, KAI, 168, 110), 3.0, 10)
# Hafenbecken im Norden, im Westen ein flacher Strand, über den Schwimmer wieder an Land kommen
beach = smooth(-128, -150, m.X)
m.H = np.where(m.Z < KAI, 3 - 7 * np.clip((KAI - m.Z) / (3 + 33 * beach), 0, 1), m.H)
SHIP = -78
m.deck((-62, SHIP), (72, SHIP), 24, 3.2, "freighter", ramps=False)
for x in (-34, 4, 50):
    m.deck((x, KAI + 2), (x, SHIP + 11), 5, 3.15, "gang", ramps=False)

# Zolltor und Mauer
for a, b in [((-120, -40), (-120, 36)), ((-120, 64), (-120, 104)), ((-120, 104), (-20, 104)), ((8, 104), (150, 104)), ((150, 104), (150, 10)), ((150, -18), (150, -46))]:
    m.wall(a, b, 2.8, WALL)
m.box(-110, 34, 7, 6, 4, HOUSE)
m.box(-128, 68, 5, 5, 3.4, BARRACK)
m.prop("barrier", -120, 50)
for x, z, along in [(-106, 44, False), (-106, 58, False), (-96, 66, True), (-92, 38, True)]:
    m.bags(x, z, along)
m.tower(-100, 90, 1)

# Containerblöcke: Reihen aus je drei Containern nebeneinander, dazwischen Gassen
KINDS = [CONTAINER, CONT_BLUE, CONT_GREEN]
def stack(x, z, high=None, along_x=False):
    n = high or m.rnd.choice([1, 2, 2, 3])
    w, d = (9.6, 2.9) if along_x else (2.9, 9.6)
    m.box(x, z, w, d, 2.7 * n, m.rnd.choice(KINDS))
for bx in (-72, -44, -16, 12, 40):
    for row, z in enumerate((-22, -11, 0, 19, 30, 41)):
        for k in range(3):
            if (bx == -16 and row in (2, 3)) or m.rnd.random() < 0.14:
                continue                      # Mitte des Lagers frei, einzelne Lücken als Durchgang
            stack(bx + (k - 1) * 3.0, z)
for bx in (-66, -50, -20, 0, 26, 42):
    for k in range(2):
        stack(bx, 72 + k * 3.0, along_x=True)
m.bags(-22, 6); m.bags(-10, 15); m.bags(-30, 10, False); m.bags(0, 10, False)

# Zwei Lagerhallen im Osten; die südliche ist Ziel C
for z in (-18, 50):
    m.hall(102, z, 56, 38, 8.5, CONCRETE, STEEL, dict(w=[(-8, 7), (9, 5)], o=[(0, 8)], n=[(-14, 5)], s=[(14, 5)]))
    for dx in (-18, 0, 18):
        for dz in (-9, 9):
            m.box(102 + dx, z + dz, 1.2, 1.2, 8.5, STEEL)
    m.crates((86, z - 13), (89, z - 13), (108, z + 13), (111, z + 12), (121, z - 12), (94, z + 4), (112, z - 4))
m.bags(98, 41); m.bags(107, 59)
for p in [(66, 22), (66, 62), (138, 20)]:
    m.box(*p, 2.6, 6, 2.4, TRUCK)

# Kai: zwei Portalkrane, Poller, Deckung
for x in (-18, 30):
    for sx in (-8, 8):
        for z in (-54, -38):
            m.box(x + sx, z, 1.8, 1.8, 17, ORANGE)
    m.prop("crane", x, -46)
for x, z, along in [(-6, -50, True), (14, -50, True), (6, -41, True), (-30, -44, False), (44, -44, False), (60, -50, True), (-52, -50, True)]:
    m.bags(x, z, along)
m.crates((2, -36), (4.5, -36), (-40, -52), (56, -40), (66, -46), (-60, -44))

# Frachter: Aufbau im Westen, Ladung in Blöcken mit Mittelgang
m.box(-50, SHIP, 12, 15, 13, WHITE)
m.prop("bridge", -50, SHIP)
for x in (-32, -20, -8, 28, 40, 52):
    for dz in (-8, -5, 5):
        if (x, dz) not in ((-32, 5), (52, 5), (-8, 5)):
            stack(x, SHIP + dz, m.rnd.choice([1, 2, 2]), along_x=True)
m.bags(3, SHIP - 1, False, 4); m.bags(17, SHIP + 1, False, 4)
m.box(6, SHIP - 6, 3, 3, 1.4, STEEL); m.box(15, SHIP - 7, 3, 3, 1.4, STEEL)

# Stützpunkte
for p in [(-150, 106), (-122, 130)]:
    m.box(*p, 20, 10, 5, BARRACK)
m.box(-150, 84, 9, 7, 3, TENT); m.box(-98, 126, 9, 7, 3, TENT)
m.tower(-138, 98, 0)
m.box(159, 60, 9, 24, 5, BARRACK); m.box(160, 16, 9, 12, 5, CONCRETE)
m.prop("mast", 160, 30, 1); m.prop("mast", -154, 60, 0)

m.vehicle(TANKV, -138, 62, -90, "fwd"); m.vehicle(TANKV, -146, 50, -90, "fwd"); m.vehicle(HELI, -72, 122, 0, "fwd")
m.vehicle(TANKV, 140, -30, 90, "rev"); m.vehicle(HELI, 128, 124, 0)
m.vehicle(TANKV, 60, 90, 90, "fwd", "botvehicle"); m.vehicle(TANKV, -90, -38, -90, "rev", "botvehicle")
m.flak(74, -44, 3); m.flak(-86, 88, 0)
m.settle((-146, 126))

m.goal("A", "Zolltor", -98, 51, 12, [(-60, 90), (-80, -36)], [(-150, 100), (-140, 30)])
m.goal("B", "Containerlager", -16, 10, 13, [(60, 88), (62, -30)], [(-110, 80), (-100, -20)])
m.goal("C", "Lagerhalle", 102, 50, 12, [(140, 6), (158, 84)], [(20, 90), (62, -30)])
m.goal("D", "Krankai", 6, -46, 13, [(64, SHIP), (100, -46)], [(-90, -40), (-60, 60)])
m.goal("E", "Frachter", 10, SHIP, 10, [(-62 + 4, SHIP - 9), (66, SHIP)], [(-60, -50), (-20, -46)], posts=34)
m.place((-146, 126), (159, -34))
grass = lambda x, z: not (-122 < x < 152 and z < 106) and rect_gap(x, z, (-14, 100, 2, 144)) > 3 and not (z > 44 and z < 58 and x < -110)
m.trees(TREE, 60, (-166, 60, -124, 142), ok=grass)
m.trees(TREE, 70, (-110, 108, 166, 142), ok=grass)
m.trees(TREE, 30, (-164, -30, -124, 60), ok=grass)

m.paint_base("g", "h")
m.paint_rect((-120, KAI, 151, 104), "k")
m.paint_rect((-120, KAI, 168, -34), "c")
m.paint_rect((150, -60, 168, 104), "c", 2)
m.paint_rect((-168, 44, -110, 58), "k"); m.paint_rect((-14, 100, 2, 144), "k")
m.paint[m.mean < 2.6] = "s"
m.paint[(m.mean < 2.6) & (m.PX > -128)] = "c"
m.paint_disc(-142, 122, 24, "d", 8); m.paint_line(curve([(-140, 110), (-136, 80), (-134, 51)]), 5, "d")
for z in (-32, 60, 82):
    m.paint_rect((-86, z - 0.7, 62, z + 0.7), "y")
for x in (-86, -58, -30, -2, 26, 60):
    m.paint[(np.abs(m.PX - x) < 0.8) & (np.abs(m.PZ - 14) < 46) & (((m.PZ + 200) % 7.5) < 4.5)] = "y"
m.paint[(np.abs(m.PZ - 51) < 0.8) & (m.PX < -88) & (((m.PX + 200) % 7.5) < 4.5)] = "y"
for z in (-54, -38):
    m.paint_rect((-60, z - 0.7, 80, z + 0.7), "t")
m.paint_pad(-72, 122); m.paint_pad(128, 124)
# MG-Nest an jedem Ziel (Wunschort, Blickrichtung dorthin, woher der Angriff vorwärts kommt)
for nest_at in [(-98, 44, 90), (-16, 14, 90), (110, 44, 90), (18, -46, 180), (10, -74, 180)]:
    m.mg(*nest_at)
m.write()
