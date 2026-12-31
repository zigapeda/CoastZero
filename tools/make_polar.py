#!/usr/bin/env python3
"""Erzeugt client/level/polar.txt nach docs/konzepte/map-polar/.   Aufruf: python tools/make_polar.py [Vorschau.png]"""
from mapkit import *
from schutz import hall, lamps

m = Map("polar", "Polarstation", 156, 180, 5.0, 91, bump=0.45, climb=0.9, sky="c2d6e6 0.0042")
LAKE = (-84, 10)
lake = np.hypot((m.X - LAKE[0]) / 1.15, m.Z - LAKE[1]) + 5 * np.sin(np.arctan2(m.Z - LAKE[1], m.X - LAKE[0]) * 5)
for x, z, r, h in [(-140, 110, 40, 6), (-135, -90, 44, 7), (-20, 60, 34, 3), (-10, -40, 30, 3.5), (130, 150, 40, 5)]:
    m.hill(x, z, 6, r, h)
m.H = 3.6 + (m.H - 3.6) * smooth(44, 56, lake)
# Gletscher im Osten mit einer Schlucht, die sich in der Mitte zu einer Kammer weitet; x, z, halbe Breite
GORGE = curve([(66, 112, 11), (76, 84, 7), (64, 56, 7), (80, 26, 9), (84, 4, 17), (76, -22, 9), (90, -48, 7), (78, -78, 11)])
SIDE = curve([(24, 14, 7), (46, 8, 6), (66, 6, 7)])                        # Seitenklamm von der Straße in die Kammer
d = np.full(m.X.shape, 1e9)
for way in (GORGE, SIDE):
    for (ax, az, aw), (bx, bz, bw) in zip(way, way[1:]):
        dx, dz = bx - ax, bz - az
        t = np.clip(((m.X - ax) * dx + (m.Z - az) * dz) / (dx * dx + dz * dz), 0, 1)
        d = np.minimum(d, np.hypot(m.X - ax - t * dx, m.Z - az - t * dz) - (aw + (bw - aw) * t))
edge = 38 + 7 * np.sin(m.Z * 0.09) + 4 * np.sin(m.Z * 0.23)
inside = np.minimum.reduce([m.X - edge, m.Z + 82, 104 - m.Z])
ICE_TOP = 17 + 5 * np.sin(m.X * 0.13 + 1) * np.cos(m.Z * 0.11) + 5 * smooth(40, 140, m.X)
glacier = np.minimum(smooth(0, 9, inside), smooth(0, 8, d))
m.H = m.H * (1 - glacier) + (5 + ICE_TOP) * glacier
m.level((-40, -160, 80, -100), 7, 16)
m.level((-30, 104, 60, 150), 5, 12)
# Startlager: je eine Halle (Mitte, Breite, Tiefe, Tore) auf ebenem Grund. Die Tore zeigen zu Baracken und Kartenrand.
HALLS = [(-102, 163, 26, 16, {"w": [0], "o": [0], "s": [0]}), (-105, -164, 26, 16, {"w": [0], "o": [0], "n": [0]})]
GANG = 5               # Platz ringsum für Gang und Blenden
APRONS = [(x - w / 2 - GANG, z - d / 2 - GANG, x + w / 2 + GANG, z + d / 2 + GANG) for x, z, w, d, _ in HALLS]
CAMPS = [(-141, 151, -37, 180), (-141, -180, -37, -151)]
for camp, y in zip(CAMPS, (4.8, 5.4)):
    m.level(camp, y, 12)
# Blechzaun vor jedem Lager, an beiden Enden offen: Ohne ihn wäre der Weg zum Flugzeugwrack gut 40 m kürzer als gewohnt.
FENCES = [((-136, 147), (-56, 147)), ((-140, -148), (-52, -148))]
# Wege von den Hallentoren um die Zaunenden herum zu den Straßen
EXITS = [curve([(-86, 163), (-86, 156), (-78, 152), (-54, 151), (-36, 149), (-6, 140)]), curve([(-118, 163), (-118, 156), (-126, 152), (-140, 148), (-140, 137), (-120, 128), (-106, 125)]),
         curve([(-102, 173.5), (-87, 174), (-85, 167), (-86, 156)]), curve([(-54, 151), (-50, 143), (-68, 138), (-87, 128)]),
         curve([(-89, -164), (-89, -157), (-80, -153), (-52, -153), (-38, -146), (-27, -134), (-17, -127), (-12, -117), (-9, -108)]), curve([(-121, -164), (-121, -157), (-130, -153), (-144, -149), (-143, -136), (-124, -124), (-109, -119)]),
         curve([(-105, -174.5), (-90, -175), (-88, -168), (-89, -157)]), curve([(-48, -152), (-43, -141), (-50, -132), (-66, -129), (-91, -121)])]
ROADS = [curve([(-10, 176), (0, 140), (2, 110), (6, 70), (14, 30), (8, -20), (4, -60), (18, -104)]), curve([(10, 126), (44, 122), (66, 112), (76, 84), (64, 56), (80, 26), (84, 4), (76, -22), (90, -48), (78, -78), (56, -104)]),
         curve([(2, 90), (-34, 62), (-56, 36)]), curve([(-60, -30), (-36, -70), (6, -100)])]

# A: Versorgungsdepot
m.hall(16, 142, 34, 18, 6, CONCRETE, STEEL, dict(n=[(-9, 6), (8, 6)], w=[(0, 5)], o=[(0, 5)]))
for x, z, w in [(-20, 122, 9.6), (-20, 126, 9.6), (-6, 108, 9.6), (32, 110, 9.6), (42, 128, 9.6), (42, 132, 9.6), (46, 116, 9.6)]:
    m.box(x, z, w, 2.9, m.rnd.choice([2.7, 5.4]), CONT_ORANGE if m.rnd.random() < 0.6 else CONTAINER)
m.crates((4, 126), (20, 128), (22, 116), (-10, 118), (8, 136), (26, 138))
for x, z, along in [(4, 112, True), (18, 110, True), (-14, 134, False), (34, 122, False)]:
    m.bags(x, z, along)
m.tower(-28, 140, 1)

# B: Flugzeugwrack auf dem Eis; Rumpf und Flügel sind Deckung
m.prop("wreck", -84, 8)
m.box(-84, 8, 4.2, 26, 4.0, STEEL); m.box(-95, 5, 16, 5, 1.3, STEEL); m.box(-69, 12, 14, 5, 1.3, STEEL)
m.crates((-76, 24), (-74, 22), (-92, 22), (-98, -4), (-72, -6), (-80, -12))
for x, z in [(-60, 20), (-104, 18), (-66, -8), (-100, -14), (-88, 34)]:
    m.rocks(x, z, 2, 3, ICE, (2, 4))

# C: Gletscherspalte
for x, z, along in [(76, 14, True), (90, -8, True), (72, 2, False), (96, 6, False), (66, 58, True), (88, -44, True)]:
    m.bags(x, z, along)
m.crates((84, 16), (92, 10), (80, -10)); m.box(92, -3, 5, 4, 2.6, TENT)
for x, z in [(72, 76), (70, 38), (80, -30), (80, -64), (45, 9)]:
    m.rocks(x, z, 2, 3, ICE, (1.6, 3))

# D: Forschungsstation auf Stelzen, unten offen als Deckung
def module(x, z, w, d, mat, h=5.0):
    for sx in (-1, 1):
        for sz in (-1, 1):
            m.box(x + sx * (w / 2 - 1), z + sz * (d / 2 - 1), 1.1, 1.1, 2.6, STEEL)
    m.roof(x, z, w, d, h, mat, 2.6)
module(20, -140, 30, 15, MODULE, 6); module(-10, -138, 18, 12, ORANGE); module(48, -140, 16, 11, MODULE); module(20, -156, 14, 11, ORANGE)
m.box(20, -140, 5, 5, 2.7, CONCRETE)
m.prop("radome", 20, -140); m.prop("mast", -26, -146, 1); m.prop("mast", 64, -132, 1); m.prop("mast", 40, -158, 1)
for x, z, along in [(8, -116, True), (28, -114, True), (-6, -124, True), (44, -122, True), (18, -104, True), (-22, -122, False)]:
    m.bags(x, z, along)
m.crates((6, -124), (36, -126), (12, -130), (30, -130), (58, -118), (-16, -112))
m.box(62, -108, 6, 2.8, 2.4, TRUCK)

# Stützpunkte
m.box(-66, 170, 18, 10, 5, BARRACK); m.box(-70, 124, 18, 10, 5, BARRACK)
m.box(-47, 171, 9, 7, 3, TENT); m.tower(-60, 134, 0)
m.box(-69, -171, 18, 10, 5, CONCRETE); m.box(-49, -171, 12, 10, 5, BARRACK); m.tower(-50, -138, 1)
yards = []
for spec in HALLS:
    walls, _, yard = hall(*spec)
    for part in walls:
        m.box(*part)
    yards.append(yard)
for (x0, z), (x1, _) in FENCES:      # kurze Stücke folgen dem Boden
    for i in range(10):
        m.box(x0 + (x1 - x0) * (i + 0.5) / 10, z, (x1 - x0) / 10, THIN, 2.2, FENCE)

m.vehicle(TANKV, -72, 158, -90, "fwd"); m.vehicle(HELI, -96, 124, 0, "fwd")
m.vehicle(TANKV, -76, -159, -90, "rev"); m.vehicle(HELI, -100, -118, 180, "rev")
m.vehicle(TANKV, 0, -90, 180, "fwd", "botvehicle")
m.flak(-2, -106, 3); m.flak(56, 140, 0)
m.settle(HALLS[0][:2])
m.goal("A", "Depot", 12, 122, 13, [(0, 74), (72, 100)], [(-24, 158), (50, 158)])
m.goal("B", "Flugzeugwrack", -84, 8 - 18, 13, [(-50, -50), (-110, -56)], [(-30, 70), (-90, 80)])
m.goal("C", "Gletscherspalte", 84, 3, 11, [(88, -46), (76, -74)], [(70, 74), (62, 100)], posts=30)
m.goal("D", "Forschungsstation", 20, -120, 13, [(-50, -120), (60, -150)], [(4, -50), (76, -84)])
m.place(*(spec[:2] for spec in HALLS))
m.spawns[0], m.rev_spawns = yards
clear = lambda x, z: min(dist(x, z, r) for r in ROADS) > 7 and float(m.slope(np.array(x), np.array(z))) < 0.5 and math.hypot((x + 84) / 1.15, z - 10) > 56 and not (x > 40 and -84 < z < 106) and not any(a < x < c and b < z < d for a, b, c, d in CAMPS) and min(dist(x, z, r) for r in EXITS) > 5
for n, a in [(70, (-154, 60, -30, 176)), (60, (-154, -176, -36, -46)), (40, (-36, -90, 36, 96)), (40, (60, 108, 154, 176)), (30, (66, -176, 154, -84)), (12, (-30, 150, 60, 178))]:
    m.trees(SNOWFIR, n, a, 6.5, ok=clear)

m.paint_base("n", "j", "r", 0.8)
ice = (m.PX > 34) & (m.PZ > -88) & (m.PZ < 110) & (m.steep > 0.45)
m.paint[ice] = "f"; m.paint[ice & (m.jag > 0.7)] = "i"
lp = np.hypot((m.PX - LAKE[0]) / 1.15, m.PZ - LAKE[1]) + 5 * np.sin(np.arctan2(m.PZ - LAKE[1], m.PX - LAKE[0]) * 5)
m.paint[lp < 46] = "i"
m.paint[(lp < 45) & (np.abs(np.sin(m.PX * 0.11 + 2 * np.sin(m.PZ * 0.07))) < 0.05)] = "w"
m.paint[(lp < 45) & (np.abs(np.sin(m.PZ * 0.09 + 2 * np.sin(m.PX * 0.05))) < 0.045)] = "f"
for r in ROADS:
    m.paint_line(r, 4, "j", 1.5, where=m.steep < 0.8)
for r in EXITS:
    m.paint_line(r, 3, "c", 1.5, where=m.steep < 0.8)      # Beton wie vor den Hallen, "j" hebt sich kaum vom Schnee ab
for r in APRONS:
    m.paint_rect(r, "c", 0.8)
m.paint_disc(-84, 8, 9, "q", 7)
m.paint_pad(-96, 124); m.paint_pad(-100, -118)
# MG-Nest an jedem Ziel (Wunschort, Blickrichtung dorthin, woher der Angriff vorwärts kommt)
for nest_at in [(-2, 126, 90), (-76, -16, 180), (84, -6, 180), (14, -110, 180)]:
    m.mg(*nest_at)
m.write()


def to_gate(spot, spec):
    """Blick vom Startplatz zum nächsten Tor der Halle."""
    x, z, w, d, doors = spec
    gates = [(x + u, z + (-d if s == "n" else d) / 2) if s in "ns" else (x + (-w if s == "w" else w) / 2, z + u) for s in doors for u in doors[s]]
    return yaw(spot, min(gates, key=lambda g: math.dist(g, spot)))


# Dächer und Leuchten erst jetzt, damit die Kulisse auf der übrigen Karte bleibt, wo sie war.
path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "client", "level", "polar.txt")
with open(path, encoding="utf-8") as f:
    lines = f.read().splitlines()
for i, t in enumerate(lines):
    for line, spec in zip(("spawn 0 ", f"rev spawn {len(m.goals) - 1} "), HALLS):
        if t.startswith(line):
            x, z = map(float, t.split()[-3:-1])
            lines[i] = f"{line}{num(x)} {num(z)} {to_gate((x, z), spec)}"
lines.append("# Dächer und Leuchten der Hallen")
for spec in HALLS:
    lines += ["roof " + " ".join(map(num, r)) for r in hall(*spec)[1]] + [lamps(*spec[:4])]
with open(path, "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join(lines) + "\n")
