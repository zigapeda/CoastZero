#!/usr/bin/env python3
"""Erzeugt client/level/oelfeld.txt nach docs/konzepte/map-oelfeld/.   Aufruf: python tools/make_oelfeld.py [Vorschau.png]"""
from mapkit import *

m = Map("oelfeld", "Ölfeld", 180, 180, 6.0, 77, bump=0.7, sky="cfd0c4 0.0028")
# Dünenkämme: lange schräge Wellen, außerhalb der Orte höher
calm = np.minimum.reduce([np.hypot(m.X - x, m.Z - z) - r for x, z, r in [(0, 10, 55), (-115, -10, 40), (115, -20, 46), (0, -130, 10), (-30, 155, 45), (80, -155, 30)]])
wave = np.sin(m.X * 0.045 + m.Z * 0.085 + 1.5 * np.sin(m.X * 0.02)) ** 3
m.H += smooth(0, 45, calm) * (1.6 + 2.4 * wave)
m.hill(0, -130, 24, 62, 10.0)
for r, y in [((-34, -24, 34, 44), 6.2), ((-140, -34, -90, 16), 5.8), ((82, -52, 150, 14), 6.0)]:
    m.level(r, y, 14)
WADI = curve([(-200, 60), (-140, 78), (-80, 100), (-30, 92), (20, 104), (80, 92), (130, 108), (200, 84)])
m.H = 1.6 + (m.H - 1.6) * smooth(8, 17, dist(m.X, m.Z, WADI))
ROADS = [curve([(-30, 175), (-12, 130), (0, 98), (0, 60), (0, 10), (-2, -50), (-10, -95), (0, -118)]),
         curve([(-6, 66), (-60, 58), (-100, 34), (-115, -4)]), curve([(4, 66), (60, 62), (104, 34), (115, -8)]),
         curve([(-115, -20), (-70, -70), (-12, -80)]), curve([(115, -40), (70, -80), (50, -120), (80, -150)])]
ROAD = dist(m.X, m.Z, ROADS[0])
# Ausfahrten der Lager; dort endet die alte Straße
EXITS = [curve([(-52, 168), (-34, 170), (-20, 170), (-12, 160), (-12, 146), (-11, 128)]), curve([(-64, 163), (-90, 163), (-92, 148), (-78, 138)]),
         curve([(82, -166), (94, -156), (110, -156), (118, -150), (114, -136), (92, -130), (56, -127)]), curve([(80, -162), (60, -160), (52, -148), (51, -134), (53, -122)])]
m.H = np.where((ROAD < 14) & (np.abs(m.Z - 98) < 34), m.H * smooth(5, 14, ROAD) + (1 - smooth(5, 14, ROAD)) * np.interp(np.abs(m.Z - 98), [6, 30], [2.6, 6.2]), m.H)

# Startlager: Senken hinter Sicheldünen. An beiden Enden führt ein Durchgang hinaus, davor verdeckt ihn eine zweite Düne.
# Die Dünen sind begehbar, ihre Kämme liegen deshalb in den Sperrzonen (HQS).
HQS = [(-118, 137, 10, 180), (32, -180, 140, -134)]
# Kammlinie, Höhe, Abstand vom Kamm bis zum Fuß
DUNES = [([(-66, 151), (-56, 149), (-44, 148), (-32, 150), (-23, 158)], 5.2, 8),
         ([(-1, 184), (-2, 172), (0, 160)], 4.6, 8),
         ([(-105, 178), (-107, 165), (-105, 151)], 3.4, 8),
         ([(62, -151), (74, -147), (90, -144), (102, -145), (109, -148)], 5.6, 8),
         ([(43, -184), (41, -168), (43, -154)], 6.8, 9.5),
         ([(130, -184), (130, -168), (127, -155)], 5.2, 8)]
m.level((-64, 154, -14, 180), 5.5, 10); m.level((54, -180, 120, -152), 5.8, 9)
dune = np.zeros(m.X.shape)
for line, top, foot in DUNES:
    crest = top + 0.4 * np.sin(m.X * 0.23 + 1) + 0.3 * np.sin(m.Z * 0.31 + m.X * 0.12)
    dune = np.maximum(dune, crest * np.clip((foot - dist(m.X, m.Z, curve(line))) / (foot - 1.0), 0, 1))
dune[[0, -1]] = 0      # sonst zöge der Client die Dünen über den Kartenrand hinaus bis zum Horizont
m.H = m.H + dune

# A: Wadi mit Furt
for x, z, along in [(-9, 78, True), (9, 78, True), (-16, 98, False), (15, 101, False), (-34, 84, True), (34, 92, True), (0, 88, True)]:
    m.bags(x, z, along)
for x, z in [(-60, 98), (-26, 96), (30, 105), (62, 98), (100, 100), (-104, 92)]:
    m.rocks(x, z, 4, 6)
m.box(-22, 112, 7, 6, 3, TENT)

# C: Karawanserei, Innenhof mit Arkaden, Ecktürme
Q = 31
for a, b in [((-Q, 41), (-5, 41)), ((5, 41), (Q, 41)), ((-Q, -21), (-5, -21)), ((5, -21), (Q, -21)), ((-Q, -21), (-Q, 4)), ((-Q, 14), (-Q, 41)), ((Q, -21), (Q, 4)), ((Q, 14), (Q, 41))]:
    m.wall(a, b, 5, ADOBE, 1.6)
for sx in (-1, 1):
    for z in (-21, 41):
        m.box(sx * Q, z, 8, 8, 9, ADOBE)
    for z in (41, -21):
        m.box(sx * 6.5, z, 3, 4, 7.5, ADOBE)
    m.box(sx * 22, -11, 13, 8, 4, ADOBE); m.box(sx * 23, 30, 11, 9, 4, ADOBE)
for z in (41, -21):
    m.roof(0, z, 16, 4, 1.6, ADOBE, 5.9)
m.box(0, 10, 4, 4, 1.1, CONCRETE)
m.crates((-14, 26), (12, 24), (14, 0), (-12, -4), (-24, 6), (24, 16))
m.bags(-8, 14, False); m.bags(9, 6, False); m.bags(0, 22)

# B: Pumpenfeld im Westen
for x, z in [(-128, -24), (-102, -24), (-128, 6), (-102, 8)]:
    m.box(x - 1, z, 9, 4, 1.0, CONCRETE); m.prop("pumpjack", x, z)
m.box(-140, -10, 7, 9, 3.6, BARRACK); m.box(-90, -8, 2.6, 6, 2.4, TRUCK)
for x, z, along in [(-115, -20, True), (-122, -8, False), (-106, -9, False), (-112, 10, True), (-86, 14, False)]:
    m.bags(x, z, along)
for x in range(-82, -36, 14):
    m.box(x, -12, 14, 1.2, 1.7, PIPE)
for x in range(48, 84, 14):
    m.box(x, -12, 14, 1.2, 1.7, PIPE)

# D: Raffinerie im Osten
for x, z in [(94, 4), (112, 7), (130, 4)]:
    m.box(x, z, 13, 13, 8, TANK)
for x, z, w, d, h in [(134, -34, 16, 12, 6), (98, -44, 14, 9, 5), (142, -14, 9, 9, 8)]:
    m.box(x, z, w, d, h, CONCRETE)
m.box(118, -42, 2.4, 2.4, 13, STEEL); m.box(122.5, -42, 2.4, 2.4, 10, STEEL); m.box(114, -42, 2, 2, 8, STEEL)
m.box(150, -46, 3, 3, 1.4, CONCRETE); m.prop("flare", 150, -46)
for x in (99, 127):
    m.box(x, -30, 14, 1.2, 1.7, PIPE)
for x, z, along in [(106, -20, False), (124, -20, False), (115, -8, True), (92, -26, True), (86, -8, False)]:
    m.bags(x, z, along)
m.crates((104, -34), (108, -34), (128, -8), (90, -14))
m.wall((80, -54), (80, -22), 2.2, FENCE, THIN); m.wall((80, -2), (80, 16), 2.2, FENCE, THIN); m.wall((80, 16), (108, 16), 2.2, FENCE, THIN); m.wall((122, 16), (152, 16), 2.2, FENCE, THIN)

# E: Bohrturm auf dem Hügel
for sx in (-4, 4):
    for sz in (-4, 4):
        m.box(sx, -136 + sz, 1.4, 1.4, 6, STEEL)
m.prop("derrick", 0, -136)
m.box(-17, -138, 8, 6, 3.4, BARRACK); m.box(16, -140, 7, 5, 3.4, CONTAINER)
for x, z, along in [(-9, -116, True), (9, -116, True), (-20, -124, False), (20, -124, False), (0, -108, True)]:
    m.bags(x, z, along)
m.box(12, -128, 6, 1.4, 1.2, PIPE)

# Stützpunkte
for p in [(-82, 154), (-76, 172)]:
    m.box(*p, 18, 10, 5, BARRACK)
m.box(16, 166, 9, 7, 3, TENT); m.box(20, 153, 9, 7, 3, TENT); m.tower(-58, 142, 0)
m.wall((-84, 136), (-50, 132), 1.2, SANDBAG); m.wall((2, 138), (28, 142), 1.2, SANDBAG)
m.box(104, -166, 20, 12, 6, CONCRETE); m.box(64, -170, 12, 8, 5, CONCRETE); m.prop("mast", 86, -172, 1); m.tower(80, -152, 1)

m.vehicle(TANKV, -14, 173, 0, "fwd"); m.vehicle(TANKV, -95, 171, 0, "fwd"); m.vehicle(TANKV, -6, 148, 0, "fwd"); m.vehicle(HELI, 46, 160, 0, "fwd")
m.vehicle(TANKV, 54, -168, 180, "rev"); m.vehicle(TANKV, 118, -167, 180, "rev"); m.vehicle(HELI, 146, -150, 180, "rev")
m.vehicle(TANKV, 24, -92, 180, "fwd", "botvehicle"); m.vehicle(HELI, 146, -150, 180, "fwd", "botvehicle")
m.vehicle(TANKV, -20, 120, 0, "rev", "botvehicle"); m.vehicle(HELI, 46, 160, 0, "rev", "botvehicle")
m.flak(100, -14, 3); m.flak(-18, -114, 4); m.flak(-96, -36, 1)
m.settle((-46, 168))
m.goal("A", "Wadi", 0, 98, 13, [(-50, 50), (50, 48)], [(-26, 134), (24, 136)])
m.goal("B", "Pumpenfeld", -115, -9, 13, [(-60, -60), (-120, -70)], [(-90, 70), (-40, 62)])
m.goal("C", "Karawanserei", 0, 10, 14, [(4, -52), (54, 4)], [(-60, 20), (-14, 66)])
m.goal("D", "Raffinerie", 115, -20, 14, [(70, -84), (130, -84)], [(60, 40), (100, 50)])
m.goal("E", "Bohrturm", 0, -128, 12, [(50, -150), (-50, -150)], [(-40, -70), (40, -70)])
m.place((-46, 168), (82, -167))
clear = lambda x, z: min(dist(x, z, r) for r in ROADS + EXITS) > 7 and dist(x, z, WADI) > 13
for a in [(-28, -4, 28, 24), (-60, 50, 60, 80), (-170, 40, -90, 74), (90, 60, 170, 80), (-80, -60, -40, 40), (40, -60, 78, 50), (-60, 118, 80, 134)]:
    m.trees(PALM, 9, a, 6, ok=clear)
m.trees(PALM, 40, (-176, -176, 176, 176), 9, ok=clear)

m.paint_base("u", "v", "v", 0.34)
m.paint_line(WADI, 13, "r", 4); m.paint_line(WADI, 7, "l", 3)
camps = np.logical_or.reduce([rect_gap(m.PX, m.PZ, r) < 0 for r in HQS])
for r in ROADS:
    m.paint_line(r, 4.2, "d", where=~camps)
for r in EXITS:
    m.paint_line(r, 3.4, "d", 2.4, where=m.steep < 0.45)
m.paint_rect((-30, -20, 30, 40), "s", 1); m.paint_rect((84, -52, 152, 14), "c", 3)
for x, z in [(-128, -24), (-102, -24), (-128, 6), (-102, 8)]:
    m.paint_disc(x, z, 8, "q", 5)
m.paint_disc(0, -134, 20, "e", 8); m.paint_disc(118, -30, 5, "q", 4); m.paint_disc(0, -136, 7, "q", 4)
m.paint_pad(46, 160); m.paint_pad(146, -150)
# MG-Nest an jedem Ziel (Wunschort, Blickrichtung dorthin, woher der Angriff vorwärts kommt)
for nest_at in [(2, 90, 180), (-108, 0, 180), (0, 0, 180), (106, -14, 90), (0, -118, 180)]:
    m.mg(*nest_at)
m.write()
# In der Gegenrichtung tauschen die Teams die Basen.
with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "client", "level", "oelfeld.txt"), "a", encoding="utf-8", newline="\n") as f:
    f.write("# Sperrzonen der Startlager samt Dünenkämmen\n")
    f.writelines(f"{way} hq {team ^ swap} " + " ".join(map(num, area)) + "\n" for way, swap in (("fwd", 0), ("rev", 1)) for team, area in enumerate(HQS))
