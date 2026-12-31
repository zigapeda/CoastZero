#!/usr/bin/env python3
"""Erzeugt client/level/oelfeld.txt nach docs/konzepte/map-oelfeld/.   Aufruf: python tools/make_oelfeld.py [Vorschau.png]"""
from mapkit import *
from schutz import hall, lamps, panels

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
# Wege von den Hallentoren hinaus; im Lager ersetzen sie die alte Straße
EXITS = [curve([(-30, 163), (-30, 157), (-25, 150), (-16, 141), (-12, 128)]), curve([(-60, 163), (-60, 156), (-54, 150), (-38, 149), (-24, 149)]),
         curve([(-32, 171), (-26, 168), (-24, 160), (-23, 148)]),
         curve([(65, -160), (65, -153), (60, -144), (54, -132), (50, -120)]), curve([(92, -151), (87, -147), (74, -144), (59, -142)]),
         curve([(80, -169.5), (69, -169.5), (61, -166), (59, -155), (59, -143)])]
m.H = np.where((ROAD < 14) & (np.abs(m.Z - 98) < 34), m.H * smooth(5, 14, ROAD) + (1 - smooth(5, 14, ROAD)) * np.interp(np.abs(m.Z - 98), [6, 30], [2.6, 6.2]), m.H)

# Startlager: je eine Halle (Mitte, Breite, Tiefe, Tore) auf ebenem Grund. Die Tore zeigen zu Baracken, Gebäuden und Kartenrand.
HALLS = [(-45, 163, 26, 16, {"w": [0], "o": [0], "s": [0]}), (80, -160, 26, 15, {"w": [0], "o": [0], "n": [0]})]
GANG = 5               # Platz ringsum für Gang und Blenden
APRONS = [(x - w / 2 - GANG, z - d / 2 - GANG, x + w / 2 + GANG, z + d / 2 + GANG) for x, z, w, d, _ in HALLS]
HQS = [(-94, 146, 6, 180), (42, -180, 130, -142)]      # Sperrzonen
m.level((-66, 149, -14, 180), 5.8, 12); m.level((47, -162, 56, -148), 5.8, 14); m.level((58, -180, 120, -146), 5.8, 9)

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
m.box(116, -166, 20, 12, 6, CONCRETE); m.box(51, -155, 8, 12, 6, CONCRETE); m.prop("mast", 102, -175, 1); m.tower(48, -139, 1)
yards = []
for spec in HALLS:
    walls, _, yard = hall(*spec)
    for part in walls:
        m.box(*part)
    yards.append(yard)
for part in panels((-28, 155.5), (-28, 158)):      # längere Blende vor dem Osttor, sonst sähe man von der Raffinerie schräg hinein
    m.box(*part)

m.vehicle(TANKV, -18, 166, 0, "fwd"); m.vehicle(TANKV, -9, 166, 0, "fwd"); m.vehicle(TANKV, 0, 166, 0, "fwd"); m.vehicle(HELI, 46, 160, 0, "fwd")
m.vehicle(TANKV, 106, -151, 180, "rev"); m.vehicle(TANKV, 115, -151, 180, "rev"); m.vehicle(HELI, 146, -150, 180, "rev")
m.vehicle(TANKV, 24, -92, 180, "fwd", "botvehicle"); m.vehicle(HELI, 146, -150, 180, "fwd", "botvehicle")
m.vehicle(TANKV, -20, 120, 0, "rev", "botvehicle"); m.vehicle(HELI, 46, 160, 0, "rev", "botvehicle")
m.flak(100, -14, 3); m.flak(-18, -114, 4); m.flak(-96, -36, 1)
m.settle(HALLS[0][:2])
m.goal("A", "Wadi", 0, 98, 13, [(-50, 50), (50, 48)], [(-26, 134), (24, 136)])
m.goal("B", "Pumpenfeld", -115, -9, 13, [(-60, -60), (-120, -70)], [(-90, 70), (-40, 62)])
m.goal("C", "Karawanserei", 0, 10, 14, [(4, -52), (54, 4)], [(-60, 20), (-14, 66)])
m.goal("D", "Raffinerie", 115, -20, 14, [(70, -84), (130, -84)], [(60, 40), (100, 50)])
m.goal("E", "Bohrturm", 0, -128, 12, [(50, -150), (-50, -150)], [(-40, -70), (40, -70)])
m.place((-46, 165), HALLS[1][:2])
m.spawns[0], m.rev_spawns = yards
clear = lambda x, z: min(dist(x, z, r) for r in ROADS + EXITS) > 7 and dist(x, z, WADI) > 13 and min(rect_gap(x, z, r) for r in APRONS) > 2
for a in [(-28, -4, 28, 24), (-60, 50, 60, 80), (-170, 40, -90, 74), (90, 60, 170, 80), (-80, -60, -40, 40), (40, -60, 78, 50), (-60, 118, 80, 134)]:
    m.trees(PALM, 9, a, 6, ok=clear)
m.trees(PALM, 40, (-176, -176, 176, 176), 9, ok=clear)

m.paint_base("u", "v", "v", 0.34)
m.paint_line(WADI, 13, "r", 4); m.paint_line(WADI, 7, "l", 3)
camps = np.logical_or.reduce([rect_gap(m.PX, m.PZ, r) < 0 for r in HQS])
for r in ROADS:
    m.paint_line(r, 4.2, "d", where=~camps)
for r in EXITS:
    m.paint_line(r, 3.4, "d", 2.4)
for r in APRONS:
    m.paint_rect(r, "c", 0.8)
m.paint_rect((-30, -20, 30, 40), "s", 1); m.paint_rect((84, -52, 152, 14), "c", 3)
for x, z in [(-128, -24), (-102, -24), (-128, 6), (-102, 8)]:
    m.paint_disc(x, z, 8, "q", 5)
m.paint_disc(0, -134, 20, "e", 8); m.paint_disc(118, -30, 5, "q", 4); m.paint_disc(0, -136, 7, "q", 4)
m.paint_pad(46, 160); m.paint_pad(146, -150)
# MG-Nest an jedem Ziel (Wunschort, Blickrichtung dorthin, woher der Angriff vorwärts kommt)
for nest_at in [(2, 90, 180), (-108, 0, 180), (0, 0, 180), (106, -14, 90), (0, -118, 180)]:
    m.mg(*nest_at)
m.write()


def to_gate(spot, spec):
    """Blick vom Startplatz zum nächsten Tor der Halle."""
    x, z, w, d, doors = spec
    gates = [(x + u, z + (-d if s == "n" else d) / 2) if s in "ns" else (x + (-w if s == "w" else w) / 2, z + u) for s in doors for u in doors[s]]
    return yaw(spot, min(gates, key=lambda g: math.dist(g, spot)))


# Dächer und Leuchten erst jetzt, damit die Kulisse auf der übrigen Karte bleibt, wo sie war.
path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "client", "level", "oelfeld.txt")
with open(path, encoding="utf-8") as f:
    lines = f.read().splitlines()
for i, t in enumerate(lines):
    for line, spec in zip(("spawn 0 ", f"rev spawn {len(m.goals) - 1} "), HALLS):
        if t.startswith(line):
            x, z = map(float, t.split()[-3:-1])
            lines[i] = f"{line}{num(x)} {num(z)} {to_gate((x, z), spec)}"
lines.append("# Dächer und Leuchten der Hallen, Sperrzonen der Startlager")
for spec in HALLS:
    lines += ["roof " + " ".join(map(num, r)) for r in hall(*spec)[1]] + [lamps(*spec[:4])]
# In der Gegenrichtung tauschen die Teams die Basen.
lines += [f"{way} hq {team ^ swap} " + " ".join(map(num, area)) for way, swap in (("fwd", 0), ("rev", 1)) for team, area in enumerate(HQS)]
with open(path, "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join(lines) + "\n")
