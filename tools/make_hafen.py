#!/usr/bin/env python3
"""Erzeugt client/level/hafen.txt nach docs/konzepte/map-hafen/.   Aufruf: python tools/make_hafen.py [Vorschau.png]"""
from mapkit import *
from schutz import panels, screen

m = Map("hafen", "Hafen", 168, 144, 3.0, 61, bump=0.12, sections="1 2 2 3 4", sky="a9c3d0 0.0026")
KAI = -60
SLAB_LOOK = 1         # Betonplatten wie in der Stadt; ein `box` aus CONCRETE bekäme Sehschlitze und Brüstung eines Bunkers
m.level((-150, KAI, 168, 110), 3.0, 10)
m.level((-168, 112, -134, 144), 3.0, 5)        # Startbereich der Landseite
# Hafenbecken im Norden, im Westen ein flacher Strand, über den Schwimmer wieder an Land kommen
beach = smooth(-128, -150, m.X)
m.H = np.where(m.Z < KAI, 3 - 7 * np.clip((KAI - m.Z) / (3 + 33 * beach), 0, 1), m.H)

# ---------------------------------------------------------------- Frachter
# Rumpf x -96..84 mit Bug bis 108, z -99..-63. Unten Maschinenraum und zwei Laderäume auf Geländehöhe, darüber
# Laufstege auf Kaihöhe, das Hauptdeck, das Aufbautendeck und die Brücke (Ziel E). Alles mit Etagen (`solid`).
HOLD, WALK, DECK, CABIN, BRIDGE, TOP = 1.0, 3.25, 6.0, 9.25, 12.5, 15.75
KEEL, SLAB = -4.0, 0.25
W, E, N, S = -96, 84, -99, -63                 # Außenkanten; die Bordwand ist 3 m dick
AFT, FORE = -93, 33                            # Enden der Räume unter Deck
HATCHES = [(-76, -73), (-33, -30)]             # Seitenpforten auf Kaihöhe: Maschinenraum, Laderaum 1
GANGWAYS = [-50, 2, 44]                        # Landgänge aufs Hauptdeck
BOW = [(84 + 3 * i, 18 * (1 - (i + 0.5) / 8)) for i in range(8)]
m.H = np.where((m.X >= AFT) & (m.X <= FORE) & (m.Z >= N + 3) & (m.Z <= S - 3), HOLD, m.H)
m.closed.append((-200, -200, 200, KAI))        # ab der Kaikante stehen alle Plätze ausdrücklich in der Liste


def support(x0, z0, x1, z1, y):
    """Trägt über tiefem Wasser: Die Wegsuche der Bots hält sonst den Seegrund für den Boden."""
    m.deck((x0, (z0 + z1) / 2), (x1, (z0 + z1) / 2), z1 - z0, y, "hidden", ramps=False)


# Rumpf: Bordwände mit zwei Pforten, massives Vorschiff und spitzer Bug
under = DECK - SLAB
m.solid(W, KEEL, N, FORE, under, N + 3, SHIP_HULL)
m.solid(W, KEEL, N + 3, AFT, under, S - 3, SHIP_HULL)
m.solid(FORE, KEEL, N, E, under, S, SHIP_HULL)
u = W
for a, b in HATCHES + [(FORE, FORE)]:
    m.solid(u, KEEL, S - 3, a, under, S, SHIP_HULL)
    support(u, S - 3, a, S, DECK)
    if a < b:
        m.solid(a, KEEL, S - 3, b, WALK, KAI + 0.5, SHIP_STEEL)
        support(a, S - 3, b, KAI + 0.5, WALK)
        for x in (a - 0.25, b):                # gelber Rahmen um die Pforte
            m.solid(x, WALK, S - 0.125, x + 0.25, under, S + 0.0625, SHIP_GRATE, kind="deco")
        m.solid(a, under - 0.125, S - 2.5, b, under - 0.0625, S - 0.5, SHIP_LAMP, kind="deco")
    u = b
support(W, N, FORE, N + 3, DECK)
support(W, N + 3, AFT, S - 3, DECK)
support(FORE, N, E, S, DECK)
for x, half in BOW:
    half = round(half * 8) / 8
    m.solid(x, KEEL, -81 - half, x + 3, under, -81 + half, SHIP_HULL)
    m.solid(x, under, -81 - half, x + 3, DECK, -81 + half, SHIP_DECK)
    support(x, -81 - half, x + 3, -81 + half, DECK)
    for z in (-81 - half, -81 + half - 0.25):
        m.solid(x, DECK, z, x + 3, DECK + 1, z + 0.25, SHIP_RAIL)
m.solid(107.75, DECK, -82.125, 108, DECK + 1, -79.875, SHIP_RAIL)

# Treppen durchs Hauptdeck; `cuts` sammelt die Öffnungen
cuts = [
    m.flight("z", -84.625, -1, (-90, -87.5), HOLD, DECK),        # Maschinenraum -> Achterdeck
    m.flight("x", -81.75, -1, (-92.5, -90), WALK, DECK),         # Laufsteg -> Mannschaftsdeck im Aufbau
    m.flight("x", -42, -1, (-78.5, -76), HOLD, DECK),            # Laderaum 1 -> Luke
    m.flight("x", 19.125, 1, (-82.5, -80), HOLD, DECK),          # Laderaum 2 -> Vorschiff
]
hatch = (-40, -87, -24, -79)                                     # offene Ladeluke über Laderaum 1
m.layer((W, N, E, S), under, DECK, SHIP_DECK, cuts + [hatch])
for x0, z0, x1, z1 in [(-40.25, -87.25, -23.75, -87), (-40.25, -79, -23.75, -78.75), (-40.25, -87, -40, -79), (-24, -87, -23.75, -79)]:
    m.solid(x0, DECK, z0, x1, DECK + 0.875, z1, SHIP_RAIL)

# Schanzkleid mit Lücken an den Landgängen
m.solid(W, DECK, N, E, DECK + 1, N + 0.25, SHIP_RAIL)
m.solid(W, DECK, N + 0.25, W + 0.25, DECK + 1, S - 0.25, SHIP_RAIL)
u = W
for x in GANGWAYS + [None]:
    end = E if x is None else x - 1.5
    m.solid(u, DECK, S - 0.25, end, DECK + 1, S, SHIP_RAIL)
    u = end + 3
# Landgänge: Treppe längs am Kai, Podest über dem Wasser
for k, x in enumerate(GANGWAYS):
    way = 1 if k else -1
    m.solid(x - 1.5, KEEL, S, x + 1.5, DECK, KAI, SHIP_STEEL)
    support(x - 1.5, S, x + 1.5, KAI, DECK)
    m.solid(x - 1.5, 3, KAI, x + 1.5, DECK, KAI + 2.5, SHIP_STEEL)
    m.flight("x", x - way * 1.5, way, (KAI, KAI + 2.5), 3.0, DECK, solid=True)
    for side in (x - 1.5, x + 1.375):
        m.solid(side, DECK, S, side + 0.125, DECK + 1, KAI, SHIP_RAIL)
    m.solid(x - 1.5, DECK, KAI + 2.375, x + 1.5, DECK + 1, KAI + 2.5, SHIP_RAIL)

# Unter Deck: Schotten mit Durchgängen unten und auf Laufsteghöhe
def door(z, y=HOLD, wide=2.0):
    return (z - wide / 2, z + wide / 2, y, y + 2.5)
m.pierced("z", -56, N + 3, S - 3, HOLD, under, SHIP_PANEL, [door(-91), door(-81), door(-67.25, WALK)])
m.pierced("z", -14, N + 3, S - 3, HOLD, under, SHIP_PANEL, [door(-91), door(-73)])
for a, b in [(AFT, -56), (-55.5, -14), (-13.5, FORE)]:           # helle Verkleidung und Leuchten
    m.solid(a, HOLD, N + 3, b, under, N + 3.05, SHIP_PANEL, kind="deco")
    u = a
    for p, q in [h for h in HATCHES if a < h[0] < b] + [(b, b)]:
        m.solid(u, HOLD, S - 3.05, p, under, S - 3, SHIP_PANEL, kind="deco")
        u = q
    for x in range(int(a) + 5, int(b) - 2, 9):
        for z in (-91, -81, -71):
            if not any(c[0] - 1.8 < x < c[2] + 1.8 and c[1] - 0.5 < z < c[3] + 0.5 for c in cuts + [hatch]):
                m.solid(x - 1.5, under - 0.125, z - 0.2, x + 1.5, under - 0.01, z + 0.2, SHIP_LAMP, kind="deco")

# Maschinenraum: zwei geteilte Diesel, Laufstege ringsum
for z in (-86, -79.5):
    for a, b in [(-86, -76.5), (-73.5, -64)]:
        m.solid(a, HOLD, z, b, 4.5, z + 3.5, SHIP_ENGINE)
def grate(x0, z0, x1, z1):
    m.solid(x0, WALK - SLAB, z0, x1, WALK, z1, SHIP_GRATE)
grate(AFT, S - 5.5, -56, S - 3)                                  # Südseite, hinter der Pforte
grate(AFT, N + 3, -56, N + 5.5)                                  # Nordseite
grate(AFT, N + 5.5, AFT + 2.5, S - 5.5)                          # achtern quer
grate(-78, -93.5, -74, -90)                                      # Podest unter der Treppe zum Aufbau
grate(-72, -71, -69, -68.5)
m.flight("x", -69, -1, (-71, -68.5), HOLD, WALK)
m.flight("x", -74, -1, (-93.5, -91), HOLD, WALK)
for x, z in [(-61, -73.5), (-60, -88), (-85, -72.5)]:            # Schaltschränke und Pumpen
    m.solid(x - 1, HOLD, z - 0.75, x + 1, HOLD + 1.5, z + 0.75, SHIP_STEEL)

# Laderaum 1 und 2: Podeste an Schott und Pforte, Container als Deckung
grate(-55.5, S - 5.5, -52, S - 3)
m.flight("x", -52, -1, (S - 5.5, S - 3), HOLD, WALK)
grate(-36, S - 5.5, -27, S - 3)
m.flight("x", -36, 1, (S - 5.5, S - 3), HOLD, WALK)
m.flight("x", -27, -1, (S - 5.5, S - 3), HOLD, WALK)
def cargo(x, z, layers=1, long=12, foot=0.0, y=DECK, along_x=True):
    w, d = (long, 2.5) if along_x else (2.5, long)
    m.solid(x - w / 2, y, z - d / 2, x + w / 2, y + foot + 2.625 * layers, z + d / 2, SHIP_CARGO, str(m.rnd.randrange(4)))
for x, z, along in [(-48, -86, True), (-47, -74, True), (-30, -92.5, True), (-20, -83, False), (-33, -83.5, True),
                    (-4, -87, True), (-6, -76, False), (6, -72, True), (8, -91.5, True), (24, -88, False), (26, -74, True)]:
    cargo(x, z, long=6, y=HOLD, along_x=along)

# Aufbau: Mannschaftsdeck, Kabinendeck, Brücke; innen zwei Treppenhäuser, außen Treppen achtern und vorn
AX0, AX1, AZ0, AZ1 = -84, -66, -93, -69
inner = [((-83.25, -80.75), -76.5, -1, -85.5, 1), ((-69.25, -66.75), -85.5, 1, -76.5, -1)]
stairs = {CABIN: [], BRIDGE: []}
for lane, end1, way1, end2, way2 in inner:
    stairs[CABIN].append(m.flight("z", end1, way1, lane, DECK, CABIN))
    stairs[BRIDGE].append(m.flight("z", end2, way2, lane, CABIN, BRIDGE))
def way(mid, y):
    return (mid - 1, mid + 1, y, y + 2.5)
def panes(y, *mids):
    return [(c - 1, c + 1, y + 0.875, y + 2.5) for c in mids]
walls = {   # Etage: Türen und Fenster je Seite
    DECK: dict(n=[way(-74, DECK)], s=[way(-75, DECK)], w=[way(-79, DECK)], e=[way(-90.75, DECK), way(-74, DECK)]),
    CABIN: dict(n=panes(CABIN, -79, -75, -71), s=panes(CABIN, -79, -75, -71), w=[way(-81, CABIN)], e=[way(-81, CABIN)] + panes(CABIN, -88, -74)),
    BRIDGE: dict(n=[way(-75, BRIDGE)] + panes(BRIDGE, -79, -71), s=[way(-78, BRIDGE), way(-72, BRIDGE)], w=panes(BRIDGE, -86, -76),
                 e=[(z, z + 2.5, BRIDGE + 0.875, BRIDGE + 2.5) for z in (-91.5, -88.5, -85.5, -82.5, -79.5, -76.5, -73.5)]),
}
for y, sides in walls.items():
    top = y + 3.0
    m.pierced("x", AZ0, AX0, AX1, y, top, SHIP_CABIN, sides["n"])
    m.pierced("x", AZ1 - 0.5, AX0, AX1, y, top, SHIP_CABIN, sides["s"])
    m.pierced("z", AX0, AZ0 + 0.5, AZ1 - 0.5, y, top, SHIP_CABIN, sides["w"])
    m.pierced("z", AX1 - 0.5, AZ0 + 0.5, AZ1 - 0.5, y, top, SHIP_CABIN, sides["e"])
    for z in (-87, -75):
        m.solid(-76.5, top - 0.125, z - 0.25, -73.5, top - 0.01, z + 0.25, SHIP_LAMP, kind="deco")
m.layer((AX0, AZ0, AX1, AZ1), CABIN - SLAB, CABIN, SHIP_PANEL, stairs[CABIN])
m.layer((AX0, AZ0, AX1, AZ1), BRIDGE - SLAB, BRIDGE, SHIP_PANEL, stairs[BRIDGE])
m.solid(AX0 - 0.5, TOP - SLAB, AZ0 - 0.5, AX1 + 0.5, TOP + 0.25, AZ1 + 0.5, SHIP_CABIN)
# Brückennocks bis an die Bordwände
for z0, z1, x0 in [(N, AZ0, -80), (AZ1, S, -86.5)]:
    m.solid(x0, BRIDGE - SLAB, z0, -70, BRIDGE, z1, SHIP_DECK)
    edge = z0 if z0 == N else z1 - 0.25
    m.solid(x0, BRIDGE, edge, -70, BRIDGE + 1, edge + 0.25, SHIP_RAIL)
    m.solid(-70.25, BRIDGE, min(z0, edge) + 0.25, -70, BRIDGE + 1, max(z1, edge) - 0.25, SHIP_RAIL)
m.solid(-80, BRIDGE, N + 0.25, -79.75, BRIDGE + 1, AZ0, SHIP_RAIL)
for x, z in [(-79.5, N + 0.5), (-71, N + 0.5), (-85.5, S - 1), (-71, S - 1)]:       # Stützen
    m.solid(x, DECK, z, x + 0.5, BRIDGE - SLAB, z + 0.5, SHIP_STEEL)
# Achtern: Hauptdeck -> Galerie -> Brückennock Süd
LANE = (-86.5, -84)
m.flight("z", -88, 1, LANE, DECK, CABIN)
m.solid(LANE[0], CABIN - SLAB, -88, LANE[1], CABIN, -73, SHIP_GRATE)
m.flight("z", -69, 1, LANE, CABIN, BRIDGE)
m.solid(LANE[0], CABIN, -88, LANE[0] + 0.125, CABIN + 1, -73.5, SHIP_RAIL)
m.solid(LANE[0], BRIDGE, AZ1, LANE[0] + 0.125, BRIDGE + 1, S - 0.25, SHIP_RAIL)
# Vorn: Hauptdeck -> Galerie vor dem Kabinendeck, von dort über die Container
LANE = (-66, -63.5)
m.flight("z", -71, -1, LANE, DECK, CABIN)
m.solid(LANE[0], CABIN - SLAB, -91, LANE[1], CABIN, -71, SHIP_GRATE)
m.solid(LANE[1], CABIN - SLAB, -82, -61, CABIN, -80, SHIP_GRATE)
for a, b in [(-91, -82), (-80, -71)]:
    m.solid(LANE[1] - 0.125, CABIN, a, LANE[1], CABIN + 1, b, SHIP_RAIL)
# Einrichtung: Spinde und Tische, auf der Brücke Fahrpult und Kartentisch
for x0, z0, x1, z1, y, h in [(-78, -82, -73, -80, DECK, 0.875), (-79, -86, -74, -85, DECK, 0.875), (-77, -92.5, -71, -91.5, CABIN, 1.75), (-77, -70.5, -71, -69.5, CABIN, 1.75), (-77, -84, -73, -82.5, CABIN, 0.875),
                             (-71.5, -84, -70.5, -78, BRIDGE, 1.0), (-79, -83, -77, -80, BRIDGE, 0.875)]:
    m.solid(x0, y, z0, x1, y + h, z1, SHIP_STEEL)
# Schornstein und Radarmast auf dem Dach
m.solid(-82, TOP + 0.25, -84, -77, TOP + 5, -78, SHIP_FUNNEL)
m.solid(-72.25, TOP + 0.25, -81.25, -71.75, TOP + 7, -80.75, SHIP_STEEL)
m.solid(-72.25, TOP + 5, -83.5, -71.75, TOP + 5.5, -78.5, SHIP_CABIN, kind="deco")

# Ladung an Deck. Bucht 1 hat glatte Dächer auf Höhe der vorderen Galerie, Stege und eine Treppe: der Weg oben entlang.
for z in (-90.75, -88.25, -82.25, -79.75, -73.75):
    cargo(-55, z, foot=0.625)
m.solid(-56, CABIN - SLAB, -87, -54, CABIN, -83.5, SHIP_GRATE)
m.solid(-56, CABIN - SLAB, -78.5, -54, CABIN, -75, SHIP_GRATE)
m.flight("x", -49, -1, (-81, -78.5), DECK, CABIN)
for x, z, layers in [(-32, -95, 1), (-32, -90.5, 2), (-32, -74, 1), (-32, -69.5, 1), (-12, -94, 2), (-12, -91.5, 1), (-10, -83, 1), (-10, -80.5, 2), (-12, -71, 2),
                     (14, -93, 1), (14, -90.5, 2), (16, -74, 1), (16, -71.5, 1), (34, -94, 2), (34, -86, 1), (34, -83.5, 2), (34, -76, 1), (34, -70, 2),
                     (54, -92, 2), (54, -89.5, 1), (54, -81, 2), (54, -73, 1), (54, -70.5, 2), (72, -86, 1), (72, -76, 1)]:
    cargo(x, z, layers, foot=0.625)
for x, z in [(0, -88), (4, -78), (-1, -68), (24, -68), (44, -78), (64, -83), (84, -84), (86, -76), (92, -81), (-92, -90), (-92, -73), (-60.5, -70)]:
    m.solid(x - 1, DECK, z - 1, x + 1, DECK + 1.25, z + 1, SHIP_STEEL)      # Winden, Lüfter und Kisten
m.deck_mg(-64, -95, DECK, -90)

# Zolltor und Mauer
for a, b in [((-120, -40), (-120, 36)), ((-120, 64), (-120, 104)), ((-120, 104), (-20, 104)), ((8, 104), (150, 104)), ((150, 104), (150, 10)), ((150, -12), (150, -20))]:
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

# Stützpunkte
for p in [(-150, 106), (-122, 130)]:
    m.box(*p, 20, 10, 5, BARRACK)
m.box(-150, 84, 9, 7, 3, TENT); m.box(-98, 126, 9, 7, 3, TENT)
m.tower(-138, 98, 0)
m.box(159, 60, 9, 24, 5, BARRACK); m.box(160, 16, 9, 12, 5, CONCRETE)
m.prop("mast", 160, 30, 1); m.prop("mast", -154, 60, 0)
# Startbereiche: Höfe aus Betonplatten wie in der Stadt, oben offen (x0, z0, x1, z1, Höhe, Tormitten im Norden, Süden, Osten).
# Die Tore liegen in den vom Gegner abgewandten Ecken: Wer schräg an der Blende vorbeisieht, blickt nur auf die Wand dahinter.
# Die Platten sind so hoch, dass auch von Lagerhalle, Türmen und Baracken niemand hineinsieht; die Westwand des Hafenamts schließt die
# Hafenmauer.
YARDS = [((-166.5, 119, -141, 143), 4.0, dict(n=-160, o=136)), ((150, -50, 167, -20), 5.0, dict(n=160, s=160))]
GATES = []
def slabs(parts):
    for x, z, w, d, h, _ in parts:
        x0, x1, z0, z1 = (round(v * 8) / 8 for v in (x - w / 2, x + w / 2, z - d / 2, z + d / 2))
        m.solid(x0, 2.75, z0, x1, 3 + h, z1, SLAB_LOOK)
for (x0, z0, x1, z1), high, doors in YARDS:
    GATES.append([])
    for side, a, b in [("n", (x0, z0), (x1, z0)), ("s", (x0, z1), (x1, z1)), ("w", (x0, z0), (x0, z1)), ("o", (x1, z0), (x1, z1))]:
        k = 0 if side in "ns" else 1         # Achse, entlang der die Wand läuft
        ends = [a]
        if side in doors:
            gate = (doors[side], a[1]) if k == 0 else (a[0], doors[side])
            GATES[-1].append(gate)
            ends += [tuple(c + d * (i == k) for i, c in enumerate(gate)) for d in (-2, 2)]
            out = 0.5 if side in "so" else -0.5     # Der Gang beginnt an der Außenseite der Wand.
            slabs(screen(gate[0] + out * k, gate[1] + out * (1 - k), side, high))
        ends.append(b)
        for u, v in zip(ends[::2], ends[1::2]):
            slabs(panels(u, v, high))
# Etwas Ausrüstung am Rand
for x, z, w, d, h in [(-164.5, 141, 2, 2, 1.3), (-162.2, 141.2, 1.6, 1.6, 1.3), (-143, 121, 2, 2, 2.2), (-143, 123.3, 1.6, 1.6, 1.3), (152, -48, 2, 2, 1.3), (152, -22, 2, 2, 2.2), (154.2, -21.8, 1.6, 1.6, 1.3)]:
    m.box(x, z, w, d, h, WOOD)

m.vehicle(TANKV, -133, 113, 0, "fwd"); m.vehicle(TANKV, -125, 113, 0, "fwd"); m.vehicle(HELI, -72, 122, 0, "fwd")
m.vehicle(TANKV, 156, -3, 90, "rev"); m.vehicle(HELI, 128, 124, 0)
m.vehicle(TANKV, 60, 90, 90, "fwd", "botvehicle"); m.vehicle(TANKV, -90, -38, -90, "rev", "botvehicle")
m.flak(74, -44, 3); m.flak(-86, 88, 0)
m.settle((-146, 126))

m.goal("A", "Zolltor", -98, 51, 12, [(-60, 90), (-80, -36)], [(-144, 91), (-140, 30)])
m.goal("B", "Containerlager", -16, 10, 13, [(60, 88), (62, -30)], [(-110, 80), (-100, -20)])
m.goal("C", "Lagerhalle", 102, 50, 12, [(140, 6), (158, 84)], [(20, 90), (62, -30)])
m.goal("D", "Krankai", 6, -46, 13, [(64, -50), (100, -46)], [(-90, -40), (-60, 60)])
# Die Posten verteilen sich über das ganze Schiff, auf der Brücke selbst stehen nur vier.
m.goal("E", "Frachterbrücke", -75, -81, 10, [(28.5, -67.5, DECK), (-10, -92, HOLD)], [(-30, -44), (-2, -36)], floor=BRIDGE, posts=[
    (-73.5, -87.5, BRIDGE), (-73.5, -75.5, BRIDGE), (-79.5, -78, BRIDGE), (-79.5, -86.5, BRIDGE),
    (-72.5, -79.5, CABIN), (-79.5, -88.5, CABIN), (-68.5, -95.5, DECK), (-92, -80, DECK),
    (-57.5, -85.25, DECK), (-58.5, -68, DECK), (-60.5, -81, HOLD), (-75, -81, HOLD)])
m.place((-150, 127), (158.5, -33))
# In den Höfen stehen die Startplätze im Raster statt auf der Spirale, abseits der Tore.
m.spawns[0] = [(x, z) for z in (126, 133) for x in (-160, -155, -150, -145)]
m.rev_spawns = [(x, z) for z in (-43, -37.5, -32, -26.5) for x in (154, 159)]
m.taken += [(x, z, 3) for x, z in m.spawns[0] + m.rev_spawns]
FREE = [(-168, 111, -134, 144), (-168, 90, -161, 112), (-140, 86, -120, 126)]        # Hof, Gang an der Baracke, Ausfahrt der Panzer
grass = lambda x, z: not (-122 < x < 152 and z < 106) and rect_gap(x, z, (-14, 100, 2, 144)) > 3 and not (z > 44 and z < 58 and x < -110) and all(rect_gap(x, z, r) > 1 for r in FREE)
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
m.paint_rect((AFT - 3, N, FORE + 3, S), "t")
m.paint_disc(-142, 122, 24, "d", 8); m.paint_line(curve([(-140, 110), (-136, 80), (-134, 51)]), 5, "d")
m.paint_rect((-166.4, 119, -140.5, 142.4), "c")
for path in [[(-160, 119), (-160, 116.5), (-151, 113), (-141, 114), (-137, 104)], [(-160, 116.5), (-164.5, 113), (-164, 104), (-160, 97), (-148, 92), (-137, 88)],
             [(-141, 136), (-138.8, 134), (-138.5, 127), (-134.5, 119), (-133, 110), (-136, 96)]]:
    m.paint_line(curve(path), 2.2, "d")      # Wege von den Toren zur Straße
for z in (-32, 60, 82):
    m.paint_rect((-86, z - 0.7, 62, z + 0.7), "y")
for x in (-86, -58, -30, -2, 26, 60):
    m.paint[(np.abs(m.PX - x) < 0.8) & (np.abs(m.PZ - 14) < 46) & (((m.PZ + 200) % 7.5) < 4.5)] = "y"
m.paint[(np.abs(m.PZ - 51) < 0.8) & (m.PX < -88) & (((m.PX + 200) % 7.5) < 4.5)] = "y"
for z in (-54, -38):
    m.paint_rect((-60, z - 0.7, 80, z + 0.7), "t")
m.paint_pad(-72, 122); m.paint_pad(128, 124)
# MG-Nest an jedem Ziel (Wunschort, Blickrichtung dorthin, woher der Angriff vorwärts kommt)
for nest_at in [(-98, 44, 90), (-16, 14, 90), (110, 44, 90), (18, -46, 180)]:
    m.mg(*nest_at)
m.write()
# Sperrzonen samt Baracken, Blenden und Gängen; beim Einstieg blickt jeder zum nächsten Tor seines Hofs.
path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "client", "level", "hafen.txt")
with open(path, encoding="utf-8") as f:
    lines = f.read().splitlines()
for n, t in enumerate(lines):
    for start, gates in (("spawn 0 ", GATES[0]), ("rev spawn 4 ", GATES[1])):
        if t.startswith(start):
            at = tuple(map(float, t[len(start):].split()[:2]))
            lines[n] = f"{start}{num(at[0])} {num(at[1])} {yaw(at, min(gates, key=lambda g: math.dist(g, at)))}"
lines.append("# hq team x0 z0 x1 z1: Sperrzonen; in der Gegenrichtung tauschen die Teams die Basen")
for way, swap in (("fwd", 0), ("rev", 1)):
    lines += [f"{way} hq {team ^ swap} {area}" for team, area in enumerate(("-168 89 -111 144", "138 -60 168 -8"))]
with open(path, "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join(lines) + "\n")
