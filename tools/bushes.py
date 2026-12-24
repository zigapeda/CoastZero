#!/usr/bin/env python3
"""Verteilt Büsche (`prop bush x z größe`) auf einer fertigen Map-Datei, nach denselben Regeln wie make_insel.py.

Aufruf: python3 tools/bushes.py client/level/flugplatz.txt …   (nur Standardbibliothek)
Die Generatoren rufen das am Ende selbst auf; vorhandene Büsche werden ersetzt, das Ergebnis hängt nur vom
Map-Namen ab. Büsche sind nur Optik: Man sieht durch sie, aber sie halten weder Spieler noch Kugeln auf.
Sie wachsen nur auf Gras (Bodenfarbe g/h/z), über dem Wasser, abseits von Wegen, Quadern, Zielen, Startpunkten
und Fahrzeugen.
"""
import math
import pathlib
import random
import sys

GRASS = "ghz"
TREES = (5, 17, 18, 19, 29)  # wie MAT_TREES in server/src/level.rs
HOUSE, WALL, BARRACK, RUIN = 2, 7, 8, 10
COMMENT = "# prop bush x z größe (nur Optik, kein Hindernis)"


def parse(lines):
    m = {"boxes": [], "roofs": [], "keep": [], "rows": [], "paint": [], "props": []}
    for line in lines:
        p = line.split()
        if not p:
            continue
        if p[0] in ("fwd", "rev"):
            p = p[1:]
        key, v = p[0], p[1:]
        if key == "bounds":
            m["bounds"] = [float(x) for x in v]
        elif key == "grid":
            m["grid"] = (float(v[0]), float(v[1]), float(v[2]), int(v[3]), int(v[4]))
        elif key == "r":
            m["rows"].append([float(x) / 10 for x in v])
        elif key == "paint":
            m["paint_cell"] = float(v[0])
        elif key == "p":
            m["paint"].append(v[0] if v else "")
        elif key == "box":
            m["boxes"].append(tuple(float(x) for x in v[:5]) + (int(v[5]),))
        elif key == "roof":
            m["roofs"].append(tuple(float(x) for x in v[:4]))
        elif key == "obj":
            m["keep"].append((float(v[1]), float(v[2]), 6.0))
        elif key in ("spawn", "botspawn", "guard"):
            m["keep"].append((float(v[1]), float(v[2]), 4.0))
        elif key in ("vehicle", "botvehicle", "reservevehicle"):
            m["keep"].append((float(v[1]), float(v[2]), 7.0))
        elif key == "deck":
            m["keep"].append((float(v[0]), float(v[1]), math.hypot(float(v[2]), float(v[3])) / 2))
        elif key == "prop" and v[0] != "bush":
            m["props"].append((float(v[1]), float(v[2])))
    return m


def height(m, x, z):
    x0, z0, cell, nx, nz = m["grid"]
    fx = min(max((x - x0) / cell, 0.0), nx - 1.001)
    fz = min(max((z - z0) / cell, 0.0), nz - 1.001)
    i, j = int(fx), int(fz)
    tx, tz = fx - i, fz - j
    r = m["rows"]
    return (r[j][i] * (1 - tx) + r[j][i + 1] * tx) * (1 - tz) + (r[j + 1][i] * (1 - tx) + r[j + 1][i + 1] * tx) * tz


def paint(m, x, z):
    xmin, _, zmin, _ = m["bounds"]
    i, j = int((x - xmin) / m["paint_cell"]), int((z - zmin) / m["paint_cell"])
    rows = m["paint"]
    return rows[j][i] if 0 <= j < len(rows) and 0 <= i < len(rows[j]) else ""


def spot(m, x, z, placed):
    xmin, xmax, zmin, zmax = m["bounds"]
    if not (xmin + 3 < x < xmax - 3 and zmin + 3 < z < zmax - 3):
        return False
    # Gras rundum, damit kein Busch am Weg- oder Bahnrand steht
    if any(paint(m, x + dx, z + dz) not in GRASS or not paint(m, x + dx, z + dz) for dx, dz in [(0, 0), (2.5, 0), (-2.5, 0), (0, 2.5), (0, -2.5)]):
        return False
    if height(m, x, z) < 0.8:
        return False
    for cx, cz, w, d, _, mat in m["boxes"]:
        pad = 0.6 if mat in TREES else 1.2
        if abs(x - cx) < w / 2 + pad and abs(z - cz) < d / 2 + pad:
            return False
    if any(abs(x - cx) < w / 2 + 1 and abs(z - cz) < d / 2 + 1 for cx, cz, w, d in m["roofs"]):
        return False
    if any(math.hypot(x - a, z - b) < r for a, b, r in m["keep"]) or any(math.hypot(x - a, z - b) < 3 for a, b in m["props"]):
        return False
    return all(math.hypot(x - a, z - b) > 1.8 for a, b, _ in placed)


def bushes(m, seed):
    rnd = random.Random(seed)
    placed = []

    def add(x, z, size=None):
        x, z = round(x, 2), round(z, 2)  # so, wie es in der Datei steht
        if spot(m, x, z, placed):
            placed.append((x, z, rnd.randint(0, 3) if size is None else size))

    for cx, cz, w, d, _, mat in m["boxes"]:
        if mat in TREES:                                  # unter und neben Bäumen
            for _ in range(rnd.randint(0, 2)):
                a, r = rnd.uniform(0, math.tau), rnd.uniform(2.5, 5)
                add(cx + math.cos(a) * r, cz + math.sin(a) * r)
        elif mat in (HOUSE, WALL, BARRACK, RUIN) and min(w, d) >= 4:  # an Häusern und Baracken
            for _ in range(2):
                a = rnd.uniform(0, math.tau)
                add(cx + math.cos(a) * (w / 2 + 2.5), cz + math.sin(a) * (d / 2 + 2.5), rnd.randint(0, 1))
    xmin, xmax, zmin, zmax = m["bounds"]
    for _ in range(int((xmax - xmin) * (zmax - zmin) / 700)):  # verstreut über das Grasland
        add(rnd.uniform(xmin, xmax), rnd.uniform(zmin, zmax))
    return placed


def is_bush(line):
    p = line.split()
    if p[:1] in (["fwd"], ["rev"]):
        p = p[1:]
    return p[:2] == ["prop", "bush"]


def add_to(path):
    path = pathlib.Path(path)
    lines = [l for l in path.read_text(encoding="utf-8").splitlines() if not is_bush(l) and l != COMMENT]
    m = parse(lines)
    found = bushes(m, path.stem)
    num = lambda v: f"{v:.2f}".rstrip("0").rstrip(".")
    lines += [COMMENT] + [f"prop bush {num(x)} {num(z)} {k}" for x, z, k in found]
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return len(found)


if __name__ == "__main__":
    for arg in sys.argv[1:]:
        print(f"{arg}: {add_to(arg)} Büsche")
