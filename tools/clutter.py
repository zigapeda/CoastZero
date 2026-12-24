#!/usr/bin/env python3
"""Verteilt etwas Kulisse auf einer fertigen Map-Datei: Felsgruppen im Grasland und Kistenstapel an Gebäuden.

Aufruf: python3 tools/clutter.py client/level/flugplatz.txt …   (nur Standardbibliothek)
Die Generatoren rufen das nach tools/rooms.py und vor tools/bushes.py auf. Es gelten dieselben Abstände wie für
Büsche (nur Gras oder Wüste, abseits von Wegen, Quadern, Zielen, Startpunkten und Fahrzeugen), dazu mehr Platz, damit
Bots und Fahrzeuge vorbeikommen. Vorhandene Kulisse aus diesem Werkzeug wird ersetzt; das Ergebnis hängt
nur vom Map-Namen ab.
"""
import math
import pathlib
import random
import sys

import bushes
from bushes import height, parse, spot

WOOD, ROCK, HOUSE, WALL, BARRACK = 1, 4, 2, 7, 8
BEGIN = "# Kulisse aus tools/clutter.py: Felsgruppen und Kistenstapel"
END = "# Ende der Kulisse aus tools/clutter.py"


def num(v):
    return f"{v:.2f}".rstrip("0").rstrip(".")


def free(m, x, z, r, placed):
    """Platz mit Halbmesser r: Busch-Regeln an Mitte und Rand, 4 m Durchgang zu anderer Kulisse (Mitte, Halbmesser)."""
    if any(math.hypot(x - a, z - b) < 4 + r + rr for a, b, rr in placed):
        return False
    return all(spot(m, x + dx, z + dz, []) for dx, dz in [(0, 0), (r, r), (-r, r), (r, -r), (-r, -r)])


def crate_spot(m, x, z, placed):
    """Kisten dürfen auch auf Erde, Sand, Schnee und Vorplätzen stehen, nur nicht auf Asphalt, Bahnen und Straßen."""
    old = bushes.GRASS
    bushes.GRASS = "ghzdemuvn"
    try:
        return free(m, x, z, 1.3, placed)
    finally:
        bushes.GRASS = old


def rock_spot(m, x, z, r, placed):
    """Felsen liegen im Grasland und in der offenen Wüste."""
    old = bushes.GRASS
    bushes.GRASS = old + "uv"
    try:
        return free(m, x, z, r, placed)
    finally:
        bushes.GRASS = old


def clutter(m, seed):
    rnd = random.Random(seed)
    out, placed = [], []
    walls = [(cx, cz, w, d) for cx, cz, w, d, _, mat in m["boxes"] if mat in (HOUSE, WALL, BARRACK)]
    # Kistenstapel an Gebäuden: Wände begehbarer Häuser sind dünn, darum nach den Dächern gehen
    for cx, cz, w, d in [(r[0], r[1], r[2], r[3]) for r in m["roofs"]] + [b for b in walls if min(b[2], b[3]) >= 4]:
        if rnd.random() < 0.4:
            continue
        for _ in range(6):
            side = rnd.choice([-1, 1])
            if rnd.random() < 0.5:
                x, z = cx + side * (w / 2 + 3.0), cz + rnd.uniform(-d / 3, d / 3)
            else:
                x, z = cx + rnd.uniform(-w / 3, w / 3), cz + side * (d / 2 + 3.0)
            x, z = round(x, 2), round(z, 2)
            if crate_spot(m, x, z, placed) and crate_spot(m, x + 1.25, z, placed):
                out.append((x, z, 1.2, 1.2, 1.1, WOOD))
                out.append((round(x + 1.25, 2), z, 1.2, 1.2, rnd.choice([1.1, 2.2]), WOOD))
                placed.append((x + 0.6, z, 1.5))
                break
    # Felsgruppen verstreut übers Grasland
    xmin, xmax, zmin, zmax = m["bounds"]
    area, groups = (xmax - xmin) * (zmax - zmin), 0
    for _ in range(int(area / 1500)):
        if groups >= area / 12000:
            break
        x, z = round(rnd.uniform(xmin, xmax), 2), round(rnd.uniform(zmin, zmax), 2)
        if height(m, x, z) < 1.0:
            continue
        rocks = []
        for k in range(rnd.randint(2, 3)):
            sz = rnd.uniform(1.0, 2.4)
            a = rnd.uniform(0, math.tau)
            rocks.append((round(x + math.cos(a) * 1.4 * k, 2), round(z + math.sin(a) * 1.4 * k, 2),
                          round(sz, 2), round(sz * rnd.uniform(0.7, 1.1), 2), round(rnd.uniform(0.7, 1.8), 2), ROCK))
        # jeder Fels mit seiner wahren Lage und Größe, die Gruppe mit ihrer ganzen Ausdehnung
        reach = max(math.hypot(rx - x, rz - z) + math.hypot(w, d) / 2 for rx, rz, w, d, _, _ in rocks)
        if not rock_spot(m, x, z, reach, placed):
            continue
        if not all(rock_spot(m, rx, rz, math.hypot(w, d) / 2, []) for rx, rz, w, d, _, _ in rocks):
            continue
        out += rocks
        placed.append((x, z, reach))
        groups += 1
    return out


def add_to(path):
    path = pathlib.Path(path)
    lines, skip = [], False
    for line in path.read_text(encoding="utf-8").splitlines():
        if line == BEGIN:
            skip = True
        elif line == END:
            skip = False
        elif not skip:
            lines.append(line)
    m = parse(lines)
    found = clutter(m, path.stem)
    lines += [BEGIN] + [f"box {num(x)} {num(z)} {num(w)} {num(d)} {num(h)} {mat}" for x, z, w, d, h, mat in found] + [END]
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return len(found)


if __name__ == "__main__":
    for arg in sys.argv[1:]:
        print(f"{arg}: {add_to(arg)} Kulissenquader")
