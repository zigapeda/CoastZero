"""Geschützte Startbereiche aus Beton, für alle Generatoren gleich: `hall` mit Dach gegen Luftangriffe, `panels` als Mauer.

Reine Geometrie ohne numpy: Die Funktionen liefern Quader (x, z, breite, tiefe, höhe, material) und Dächer
(x, z, breite, tiefe, dicke, material, lichte Höhe). Alles ist so dick, dass Sprengstoff es stehen lässt
(`split_box` in server/src/level.rs) und die Wegsuche es sieht."""

import math

WALL, STEEL = 7, 11  # nicht CONCRETE: Dem malt der Client ab 2,4 m Höhe Sehschlitze und eine Brüstung wie bei Bunkern auf
THICK = 1.0         # dünner nähme sie als Bunkerwand Schaden (BUNKER_THICK), noch dünner übersähe sie die Wegsuche
DOOR = 4.0          # Breite eines Tors
GAP = 3.5           # Gang zwischen Hallenwand und Blende
OVERLAP = 3.0       # so weit ragt die Blende auf jeder Seite über das Tor hinaus


def panels(a, b, h=3.0, mat=WALL):
    """Achsparallele Mauer aus Betonplatten wie in der Stadt: Fugen etwa alle 2,5 m, jede zweite Platte etwas höher."""
    (x0, z0), (x1, z1) = a, b
    assert x0 == x1 or z0 == z1, "nur achsparallel"
    length = abs(x1 - x0) + abs(z1 - z0)
    count = max(1, round(length / 2.5))
    dx, dz = (x1 - x0) / count, (z1 - z0) / count
    return [(x0 + dx * (i + 0.5), z0 + dz * (i + 0.5), max(abs(dx), THICK), max(abs(dz), THICK), h + 0.25 * (i % 2), mat) for i in range(count)]


def screen(x, z, side, h=3.0, wide=DOOR, gap=GAP):
    """Blende vor einem Tor mit Mitte (x, z) in einer Wand, die nach `side` (n, s, w oder o) zeigt: Man läuft links oder rechts herum."""
    half, out = wide / 2 + OVERLAP, gap + THICK / 2
    if side in "ns":
        z += -out if side == "n" else out
        return panels((x - half, z), (x + half, z), h)
    x += -out if side == "w" else out
    return panels((x, z - half), (x, z + half), h)


def hall(x, z, w, d, doors, h=4.5, roof=STEEL, blind=3.0):
    """Halle mit Mitte (x, z), außen w x d m. `doors`: Seite n/s/w/o -> Tormitten entlang der Wand, ab Hallenmitte; vor jedem
    Tor steht eine Blende. Liefert (Quader, Dächer, acht Startplätze). Für 64 Leute mindestens 24 x 15 m; der Boden
    muss samt Gängen (5 m ringsum) eben sein, und es braucht Tore an zwei verschiedenen Seiten."""
    boxes = []
    for side in "nswo":
        along = w if side in "ns" else d - 2 * THICK
        u = -along / 2
        for mid in sorted(doors.get(side, [])) + [along / 2 + DOOR / 2]:
            end = mid - DOOR / 2
            if end - u > 0.05:
                c, size = (u + end) / 2, end - u
                if side in "ns":
                    boxes.append((x + c, z + (THICK - d if side == "n" else d - THICK) / 2, size, THICK, h, WALL))
                else:
                    boxes.append((x + (THICK - w if side == "w" else w - THICK) / 2, z + c, THICK, size, h, WALL))
            u = mid + DOOR / 2
        for mid in doors.get(side, []):
            at = (x + mid, z + (-d if side == "n" else d) / 2) if side in "ns" else (x + (-w if side == "w" else w) / 2, z + mid)
            boxes += screen(*at, side, blind)
    # Startplätze im Raster: Um jeden füllt der Server in Schritten von 1,5 m auf.
    long, short = (w, d) if w >= d else (d, w)
    spots = [(a * long / 4.6, b * short / 4.6) for b in (-0.8, 0.8) for a in (-1.5, -0.5, 0.5, 1.5)]
    spots = [(x + a, z + b) if w >= d else (x + b, z + a) for a, b in spots]
    return boxes, [(x, z, w + 1.2, d + 1.2, 0.6, roof, h)], [(round(a, 2), round(b, 2)) for a, b in spots]


def lamps(x, z, w, d, h=4.5):
    """Die `prop`-Zeile zur `hall`: drei Leuchten in Längsrichtung unter dem Dach."""
    return f"prop {'lamps' if w >= d else 'lampsz'} {x} {z} {round(h * 10)}"


def carrier_tower(x, z):
    """Kommandoturm eines Flugzeugträgers, Bug nach Westen: Sockel, Brücke und Schornstein. Er steht an der Bordkante zum Land,
    dahinter steigt man geschützt ein. Das Aussehen kommt aus client/scripts/carrier.gd."""
    barrack, wall = 8, WALL
    return [(x, z, 34, 5.6, 6.0, barrack), (x - 7, z, 15, 5.0, 10.5, barrack), (x + 8, z, 7, 3.6, 13.0, wall)]


def slices(part, center, angle, step=1.0):
    """Zerlegt einen Quader, der mit seinem Schiff um `center` gedreht liegt (`angle` in Grad wie in der `deck`-Zeile), in achsparallele
    Scheiben quer zu x. Die Stufen weichen höchstens step/2 * tan(angle) von der glatten Wand ab; die malt der Client."""
    x, z, w, d, h, mat = part
    c, s = math.cos(math.radians(angle)), math.sin(math.radians(angle))
    u, v = x - center[0], z - center[1]
    mid = (center[0] + u * c - v * s, center[1] + u * s + v * c)
    reach = (w * c + d * abs(s)) / 2
    count = int(2 * reach / step)       # Scheiben nie dünner als step
    out = []
    for i in range(count):
        dx = (2 * i + 1 - count) * reach / count
        # Alle z mit |dx*c + z*s| <= w/2 und |z*c - dx*s| <= d/2
        low, high = (dx * s - d / 2) / c, (dx * s + d / 2) / c
        a, b = sorted(((-w / 2 - dx * c) / s, (w / 2 - dx * c) / s))
        low, high = max(low, a), min(high, b)
        if high - low >= 1:       # dünnere Spitzen nähmen Schaden (THICK)
            out.append((mid[0] + dx, mid[1] + (low + high) / 2, 2 * reach / count, high - low, h, mat))
    return out
