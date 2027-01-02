#!/usr/bin/env python3
"""Erzeugt client/level/staudamm.txt nach docs/konzepte/map-staudamm/.   Aufruf: python tools/make_staudamm.py [Vorschau.png]"""
from mapkit import *
from schutz import panels, screen

m = Map("staudamm", "Staudamm", 132, 180, 4.0, 23, bump=0.2, climb=0.9, sections="1 1 2 3 4", sky="a9cbe4 0.0024", look="fein blender asphalt")
CREST, LAKE, BED = 24.0, 22.4, 6.0
# Talwände: westlich steiler Fels, östlich der Hang mit der Kehre
west = -72 - 7 * np.sin(m.Z * 0.06) - 4 * np.sin(m.Z * 0.17)
rock = CREST + 5 + 3 * np.sin(m.X * 0.15 + m.Z * 0.1)
m.H += (rock - 4) * np.clip((west - m.X) / 14, 0, 1)
east = 52 + 5 * np.sin(m.Z * 0.05)
m.H += (rock - 4) * np.clip((m.X - east) / 14, 0, 1)
# Straße mit einer Kehre: x, z, halbe Breite, Höhe
ROAD = curve([(20, 66, 8, 4), (46, 58, 11, 5), (62, 66, 12, 6.5), (70, 92, 11, 9), (80, 122, 12, 11.5), (98, 132, 13, 12.5), (112, 112, 12, 14), (110, 78, 11, 17), (106, 40, 11, 20), (108, 0, 11, 23), (104, -30, 11, 24), (92, -45, 8, 24)])
best = np.full(m.X.shape, 1e9)
top = np.zeros(m.X.shape)
for (ax, az, aw, ay), (bx, bz, bw, by) in zip(ROAD, ROAD[1:]):
    dx, dz = bx - ax, bz - az
    t = np.clip(((m.X - ax) * dx + (m.Z - az) * dz) / (dx * dx + dz * dz), 0, 1)
    gap = np.hypot(m.X - ax - t * dx, m.Z - az - t * dz) - (aw + (bw - aw) * t)
    top = np.where(gap < best, ay + (by - ay) * t, top)
    best = np.minimum(best, gap)
k = 1 - np.clip(best / 7, 0, 1)
m.H = np.where(m.X > 14, m.H * (1 - k) + top * k, m.H)
# Fluss vom Kraftwerk nach Süden
RIVER = curve([(24, -34), (24, -10), (14, 20), (2, 50), (-2, 90), (-24, 130), (-34, 200)])
m.river(RIVER, 4, 17, -2.2)
for a, b in [((-14, 52), (18, 57)), ((6, 4), (38, 10))]:
    m.deck(a, b, 11, 4.4)
# Westplateau hinter der Dammkrone, im Süden mit Platz für die rote Basis; Staumauer und See
m.level((-126, -72, -86, 103), CREST, 5)
# Flache Ausstiege: zwei Rampen am Damm (x von bis) und ein Strand am Westufer (z von bis)
RAMPS, BEACH = ((-72, -60), (60, 72)), (-72, -60)
def carve():
    """Seebecken: am Damm senkrecht, an den Ufern steiler als `climb`: Hinein kommt man überall, heraus nur über die Rampen. Das Ufer liegt überall über dem Wasser."""
    inside = np.minimum(m.X + 84, 93 - m.X)
    bed = np.maximum(20 - 1.3 * inside, BED + 0.5 * m.noise)
    for x0, x1 in RAMPS:
        bed = np.where((m.X >= x0) & (m.X <= x1), np.maximum(bed, CREST - 0.6 * (-54 - m.Z)), bed)
    bed = np.where((m.Z >= BEACH[0]) & (m.Z <= BEACH[1]), np.maximum(bed, CREST - 0.6 * (m.X + 87)), bed)
    m.H = np.where(m.Z < -54, np.where(inside >= 0, bed, np.maximum(m.H, CREST)), m.H)
carve()
m.H = np.where((m.Z >= -54) & (m.Z <= -39) & (m.X > -90) & (m.X < 99), CREST, m.H)
m.H = np.where((m.Z > -39) & (m.Z < -27) & (m.X > -60) & (m.X < 45), np.minimum(m.H, 4.0), m.H)
m.decos.append((-87, LAKE - 0.1, -1180, 96, LAKE, -54, 15))
m.lakes.append((-88, -1180, 97, -53.8, LAKE))   # reicht etwas aufs Ufer, damit die Kante selbst dazugehört
m.prop("dam", 0, -39)
for x in range(-54, 48, 9):
    m.box(x, -36.5, 2.2, 5, 15, CONCRETE)
for z, xs in ((-53.5, range(-78, 92, 12)),):
    for x in xs:
        if abs(x) != 66:   # hier führen die Rampen aus dem See
            m.box(x, z, 12, 0.9, 1.1, WALL)
for x in list(range(-78, 84, 12)):   # am Ostende mündet die Straße ein
    m.box(x, -38.8, 12, 0.9, 1.1, WALL)

# Poller vor den Rampen: Menschen kommen durch, Panzer nicht
for x0, x1 in RAMPS:
    for off in (-3.75, -1.25, 1.25, 3.75):
        m.box((x0 + x1) / 2 + off, -53.5, 0.6, 0.6, 1.3, CONCRETE)
# Einlauftürme im See, 1,6 m über Wasser; die Rechen liegen darunter
for x in (-36, 2, 40):
    m.box(x, -67, 5, 5, CREST - BED, CONCRETE); m.prop("intake", x, -67)

# A: Dorf auf der Westseite, Häuser um einen Platz
for x, z, w, d in [(-56, 82, 12, 9), (-54, 104, 9, 12), (-30, 76, 10, 9), (-22, 112, 9, 9), (-46, 124, 13, 9), (-58, 64, 9, 9), (-36, 58, 9, 8), (34, 92, 10, 9), (32, 112, 9, 10)]:
    m.box(x, z, w, d, 4.6, HOUSE)
m.box(-39, 95, 2.6, 2.6, 1.1, CONCRETE)
m.crates((-46, 90), (-28, 98), (-44, 110), (-24, 88), (24, 98))
for x, z, along in [(-34, 106, True), (-26, 94, False), (-48, 98, False), (-22, 62, True), (24, 78, False)]:
    m.bags(x, z, along)
m.wall((-62, 74), (-44, 74), 1.1, WOOD, THIN); m.wall((-16, 74), (-16, 86), 1.1, WOOD, THIN)

# B: Kraftwerk am Fuß der Mauer
m.hall(-20, -21, 40, 16, 9, CONCRETE, STEEL, dict(s=[(-12, 6), (12, 6)], o=[(0, 5)], w=[(0, 5)]))
m.prop("turbines", -20, -21)
for x in (-32, -20, -8):
    m.box(x, -23, 5, 5, 2.6, STEEL)
for x, z in [(-54, 4), (-46, 4), (-54, 14), (-46, 14)]:
    m.box(x, z, 4, 3.4, 3.4, STEEL); m.prop("insulators", x, z)
m.wall((-62, -4), (-40, -4), 2.2, FENCE, THIN); m.wall((-40, -4), (-40, 6), 2.2, FENCE, THIN); m.wall((-40, 14), (-40, 22), 2.2, FENCE, THIN); m.wall((-62, 22), (-40, 22), 2.2, FENCE, THIN)
for x, z in [(-58, 34), (-32, 34)]:
    for sx in (-2, 2):
        for sz in (-2, 2):
            m.box(x + sx, z + sz, 0.8, 0.8, 4, STEEL)
    m.prop("pylon", x, z)
for x, z, along in [(-14, -4, True), (-28, -2, True), (-6, 8, False), (-22, 14, True), (42, 0, False)]:
    m.bags(x, z, along)
m.crates((-2, -6), (0, 2), (-34, -6), (-34, 6)); m.box(-10, 22, 6, 2.6, 2.4, TRUCK)

# C: Kehre am Osthang. Deckung nur am Straßenrand, in der Mitte bleibt eine Spur für Panzer
for x, z, along in [(66, 104, True), (76.5, 129, True), (96, 141, True), (116, 60, True), (97.5, 24, True), (48, 69, False)]:
    m.bags(x, z, along, 4)
m.rocks(92, 144, 2, 2); m.box(118, 126, 5, 4, 2.8, TENT)

# D: Dammkrone mit zwei Schiebertürmen, daneben bleibt überall eine Durchfahrt für Panzer
for x in (-36, 40):
    m.box(x, -51, 8, 5, 6, CONCRETE); m.prop("gatehouse", x, -51)
for x, z in [(-14, -50.5), (7, -50.5), (18, -42), (30, -50.5), (-26, -42), (-52, -50.5), (56, -42), (74, -50.5)]:
    m.bags(x, z, False, 4)

# E: Leitwarte auf dem Westplateau, dahinter die rote Basis
m.box(-116, -56, 14, 12, 7, CONCRETE); m.prop("mast_roof", -116, -56, 1); m.box(-96, -64, 9, 6, 3.4, BARRACK)
for x, z, along in [(-92, -40, False), (-98, -28, True), (-110, -36, True), (-90, -54, False)]:
    m.bags(x, z, along)
m.crates((-104, -50), (-120, -40), (-94, -46))
m.wall((-124, -14), (-108, -14), 2.6, WALL); m.wall((-98, -14), (-88, -14), 2.6, WALL)
m.box(-120, 24, 9, 14, 5, BARRACK); m.tower(-92, 20, 1)
# Blaue Basis im Süden
m.box(36, 160, 20, 10, 5, BARRACK); m.box(28, 172, 12, 8, 4, BARRACK); m.box(40, 138, 9, 7, 3, TENT); m.tower(33, 134, 0)
m.wall((9, 132), (15, 130), 1.2, SANDBAG); m.wall((26, 128), (44, 128), 1.2, SANDBAG)

m.vehicle(TANKV, 18, 136, 0, "fwd"); m.vehicle(TANKV, 26, 136, 0, "fwd")
m.vehicle(TANKV, -104, 50, 0, "rev")
m.vehicle(TANKV, -30, 22, 180, "fwd", "botvehicle")
m.flak(-100, -20, 4); m.flak(-2, 14, 1)
m.settle((8, 158))
carve()
# Geschützter Startbereich im Tal: Hier schirmen drei Felsrippen den Hof vor den Baracken ab: gegen Damm und Dorf, zum Fluss
# und als Blende vor dem Ausgang am Südrand. Hinaus geht es vorn am Fluss entlang, am Südrand und hinter den Baracken herum.
RIBS = [((12, 146.5), (41, 146.5)), ((-6, 124), (-9, 167)), ((5, 170), (5, 183))]
for rib in RIBS:
    crag = 15.4 + 0.8 * np.sin(m.X * 0.5 + m.Z * 0.35) - 2.6 * np.maximum(dist(m.X, m.Z, rib) - 1.5, 0)
    m.H = np.maximum(m.H, np.where(m.X < 60, crag, 0))
# Auf dem Westplateau ein Hof aus Betonplatten wie in der Stadt, oben offen (x0, z0, x1, z1), Tormitten im Norden und Osten.
# Die Tore liegen in den vom Gegner abgewandten Ecken, die Blenden sind lang: Wer schräg daran vorbeisieht, blickt nur auf
# die Wand dahinter. Die Platten sind so hoch, dass auch von den Hügeln im Süden und von Türmen niemand hineinsieht.
YARD, HIGH = (-122, 71, -104, 95), 5.0
# Bewusst `box` statt `solid`: Schon ein Bauteil mit Etagen stellte die Wegsuche der Bots auf der ganzen Karte um.
def slabs(parts):
    """Kanten auf 2 cm gerundet: `write` rundet Mitte und Breite auf 1 cm, sonst blieben Spalte zwischen den Platten."""
    for x, z, w, d, h, mat in parts:
        x0, x1, z0, z1 = (round(v * 50) / 50 for v in (x - w / 2, x + w / 2, z - d / 2, z + d / 2))
        m.box((x0 + x1) / 2, (z0 + z1) / 2, x1 - x0, z1 - z0, h, mat)
GATE_N, GATE_O = (-118.5, YARD[1]), (YARD[2], 91.5)
for a, b in [(YARD[:2], (GATE_N[0] - 2, YARD[1])), ((GATE_N[0] + 2, YARD[1]), (YARD[2], YARD[1])), ((YARD[0], YARD[3]), YARD[2:]), (YARD[:2], (YARD[0], YARD[3])),
             ((YARD[2], YARD[1]), (YARD[2], GATE_O[1] - 2)), ((YARD[2], GATE_O[1] + 2), YARD[2:])]:
    slabs(panels(a, b, HIGH))
# Blenden ab der Außenseite der Wand; die östliche reicht weiter nach Süden, gegen Blicke vom Hang dort
slabs(screen(GATE_N[0], GATE_N[1] - 0.5, "n", HIGH, 7) + screen(GATE_O[0] + 0.5, GATE_O[1] + 2.5, "o", HIGH, 12))
for x, z, w, h in [(-105.8, 72.8, 2, 2.2), (-108, 72.6, 1.6, 1.3), (-120.2, 93.2, 2, 1.3), (-118, 93.4, 1.6, 1.3)]:     # Ausrüstung am Rand
    m.box(x, z, w, w, h, WOOD)
def soften(top=23.4, slope=0.62):
    """Kuppen oben auf den Plateaus überall befahrbar machen. Steigungen knapp um `climb` ergäben einzelne gesperrte
    Dreiecke mitten im Hang, an denen Panzer hängen. Felswände hinab ins Tal, zur Straße und zum See bleiben."""
    high = m.H >= top
    for _ in range(60):
        for dz, dx in ((0, 1), (0, -1), (1, 0), (-1, 0), (1, 1), (1, -1), (-1, 1), (-1, -1)):
            near = np.roll(np.where(high, m.H, 1e9), (dz, dx), (0, 1))
            if dz: near[0 if dz > 0 else -1, :] = 1e9
            if dx: near[:, 0 if dx > 0 else -1] = 1e9
            m.H = np.where(high, np.minimum(m.H, near + slope * 3.0 * math.hypot(dx, dz)), m.H)
soften()
m.H = np.round(m.H, 1); m.flood()   # `settle` ebnet um die Schiebertürme auch den Seegrund ein
m.goal("A", "Dorf", -36, 86, 13, [(-50, 44), (-20, 40)], [(8, 124), (-50, 140)])
m.goal("B", "Kraftwerk", -20, 4, 13, [(34, -8), (-56, -14)], [(-46, 46), (18, 34)], posts=26)
m.goal("C", "Kehre", 96, 130, 11, [(108, 70), (107, 50)], [(48, 60), (64, 74)], posts=30)
m.goal("D", "Dammkrone", 2, -45, 9, [(-64, -45), (-78, -45)], [(100, -20), (106, 6)], posts=36)
m.goal("E", "Leitwarte", -104, -44, 11, [(-104, 6), (-94, 6)], [(-30, -44), (-62, -45)])
m.place((19, 161), (-113, 83))
m.spawns[0] = m.spots(19, 161, 8, 0, 6, 2.6)      # dicht beisammen im Schutz
m.rev_spawns = [(-108, 76), (-108, 80), (-108, 84), (-112.5, 78), (-112.5, 82), (-112.5, 86), (-117, 85), (-117, 89.5)]     # im Hof, abseits der Tore
m.taken += [(*p, 3) for p in m.spawns[0] + m.rev_spawns]
# Wege von den Toren zur Mitte des Plateaus
PATHS = [[(-118.5, 71), (-117, 68.9), (-111.5, 68.5), (-109, 65), (-105.5, 60), (-104, 54)],
         [(-104, 91.5), (-101.9, 90), (-101.7, 85), (-98.5, 80), (-98, 70), (-101, 61), (-103, 54)]]
EXITS = PATHS + [[(19, 161), (3, 157), (2, 118)], [(6, 160), (-1, 168), (-3, 177), (-18, 177)], [(22, 166), (50, 166), (50, 140)]]
def beside(x, z):
    """Neben den Ausgängen und Startplätzen beider Basen."""
    return min(float(dist(x, z, e)) for e in EXITS) > 5.5 and float(rect_gap(x, z, YARD)) > 7 and float(rect_gap(x, z, (8, 152, 26, 180))) > 0
way = [p[:2] for p in ROAD]
def clear(x, z):
    return float(m.slope(np.array(x), np.array(z))) < 0.45 and dist(x, z, RIVER) > 14 and dist(x, z, way) > 15 and z > -24 and not (x < -84 and z < 70) and beside(x, z)
m.trees(FIR, 90, (-66, 26, 50, 178), 7, ok=clear)
m.trees(FIR, 160, (-130, -20, -76, 178), 6.5, ok=lambda x, z: float(m.slope(np.array(x), np.array(z))) < 0.7 and not (x < -80 and z < 70) and not (x > -87 and z < -54) and beside(x, z))
m.trees(FIR, 130, (56, -20, 130, 178), 6.5, ok=lambda x, z: float(m.slope(np.array(x), np.array(z))) < 0.7 and dist(x, z, way) > 16)
m.trees(FIR, 60, (98, -178, 130, -50), 7, ok=lambda x, z: dist(x, z, way) > 16); m.trees(FIR, 50, (-130, -178, -92, -76), 7)

m.paint_base("g", "h")
m.paint[m.slope(m.PX, m.PZ) > m.climb] = "r"                          # Fels heißt: zu steil zum Gehen und Fahren
m.paint[(m.PZ < -54) & (m.mean < LAKE)] = "r"                         # Seegrund: kein Gras, keine Büsche
m.paint[(dist(m.PX, m.PZ, RIVER) < 13) & (m.mean < 2.6)] = "l"
m.paint_line(way, 7, "k", 0.6, where=m.PZ > -44)
for w in [curve([(17, 170), (14, 160), (3, 152), (4, 134), (18, 118), (22, 90), (20, 58), (22, 30), (40, 9), (6, 4), (-20, 6)]), curve([(20, 58), (-14, 52), (-36, 68), (-39, 95)]), curve([(-36, 68), (-30, 30), (-20, 6)])]:
    m.paint_line(w, 4, "k", 0.6, where=m.mean > 2.6)
m.paint_disc(-38, 92, 12, "l", 5)
m.paint_rect((-60, -36, 8, 0), "c", 2, where=m.mean < 8); m.paint_rect((-62, -4, -40, 22), "l")
for x0, x1 in RAMPS:
    m.paint_rect((x0, -63, x1, -54), "c")
m.paint_rect((-87, BEACH[0], -78, BEACH[1]), "l", 2)
m.paint_rect((-90, -57, 99, -26), "c", where=(m.PZ < -36) & (m.PX < 97) | (m.steep > 0.8) & (m.PX > -66) & (m.PX < 54))
m.paint_rect((-90, -47.5, 99, -42.5), "k")
m.paint_rect((-126, -70, -88, 62), "l", 6, where=m.steep < 0.6)
for path in PATHS:
    m.paint_line(curve(path), 2.4, "l", 0.6)
m.paint_rect(YARD, "c")
# MG-Nest an jedem Ziel (Wunschort, Blickrichtung dorthin, woher der Angriff vorwärts kommt)
for nest_at in [(-30, 94, 180), (-14, 8, 180), (106, 134, 90), (-4, -50, -90), (-96, -42, -90)]:
    m.mg(*nest_at)
m.write()
# Beim Einstieg blickt jeder zum nächsten Tor des Hofs.
path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "client", "level", "staudamm.txt")
with open(path, encoding="utf-8") as f:
    lines = f.read().splitlines()
for n, t in enumerate(lines):
    if t.startswith("rev spawn 4 "):
        at = tuple(map(float, t.split()[3:5]))
        lines[n] = f"rev spawn 4 {num(at[0])} {num(at[1])} {yaw(at, min(GATE_N, GATE_O, key=lambda g: math.dist(g, at)))}"
with open(path, "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join(lines) + "\n")
