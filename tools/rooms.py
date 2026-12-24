#!/usr/bin/env python3
"""Macht Häuser (Material 2), Baracken (Material 8) und niedrige Lehmhäuser (Material 23) einer fertigen Map-Datei begehbar, wie auf der Insel.

Aufruf: python3 tools/rooms.py client/level/flugplatz.txt …   (nur Standardbibliothek)
Die Generatoren rufen das vor tools/bushes.py selbst auf. Aus jedem vollen Quader werden vier 0,5 m dünne
Wände mit 2 m breiten Türen und ein Dach (`roof`), unter dem man steht. Türen kommen auf die Seiten, vor
denen Platz ist, bevorzugt auf zwei gegenüberliegende lange Seiten. Alle Wände reichen bis unter dasselbe
Dach, auch am Hang. Das Ergebnis hängt nur vom Map-Inhalt ab.
"""
import pathlib
import sys

from bushes import height, parse

HOUSE, BARRACK, ADOBE, WOOD, SHELL = 2, 8, 23, 1, 11
ADOBE_MAX = 5.0  # höhere Lehmbauten sind Türme und bleiben massiv
THICK, DOOR, MIN_SIDE = 0.5, 2.0, 4.0
COMMENT = "# Begehbar gemacht mit tools/rooms.py: Wände mit Türen, darüber das Dach"


def num(v):
    return f"{v:.2f}".rstrip("0").rstrip(".")


def free_outside(m, others, x, z, dx, dz):
    """Vor einer Tür bei (x, z), nach außen (dx, dz): der ganze Gang bis 3 m hinaus, so breit wie die Tür,
    frei von anderen Quadern, auf Land und innerhalb der Karte."""
    xmin, xmax, zmin, zmax = m["bounds"]
    for k in range(1, 7):
        for lateral in (-DOOR / 2, 0.0, DOOR / 2):
            px, pz = x + dx * k * 0.5 + dz * lateral, z + dz * k * 0.5 + dx * lateral
            if not (xmin + 2 < px < xmax - 2 and zmin + 2 < pz < zmax - 2) or height(m, px, pz) < 0.3:
                return False
            if any(abs(px - cx) < w / 2 + 0.4 and abs(pz - cz) < d / 2 + 0.4 for cx, cz, w, d, _, _ in others):
                return False
    return True


def room(m, others, cx, cz, w, d, h, mat):
    # höchster Boden unter dem ganzen Grundriss, in halben Metern abgetastet
    nx, nz = int(w * 2) + 1, int(d * 2) + 1
    top = max(height(m, cx - w / 2 + w * i / (nx - 1), cz - d / 2 + d * j / (nz - 1)) for i in range(nx) for j in range(nz)) + h
    sides = {  # Seite: (Mitte der Wand, Länge, entlang x)
        "n": (cx, cz - d / 2, w, True), "s": (cx, cz + d / 2, w, True),
        "w": (cx - w / 2, cz, d, False), "e": (cx + w / 2, cz, d, False),
    }
    outward = {"n": (0, -1), "s": (0, 1), "w": (-1, 0), "e": (1, 0)}
    ok = [s for s, (x, z, _, _) in sides.items() if free_outside(m, others, x, z, *outward[s])]
    # zwei Türen, wenn es geht gegenüber auf den langen Seiten, sonst die freien Seiten nach Länge
    pairs = [("n", "s"), ("w", "e")] if w >= d else [("w", "e"), ("n", "s")]
    doors = next((list(p) for p in pairs if all(s in ok for s in p)), sorted(ok, key=lambda s: -sides[s][2])[:2])
    if not doors:
        return None
    walls = []
    for s, (x, z, span, along_x) in sides.items():
        # Querwände sitzen zwischen den Längswänden, damit sich keine Ecken doppeln
        if along_x:
            pieces = [(-span / 2, -DOOR / 2), (DOOR / 2, span / 2)] if s in doors else [(-span / 2, span / 2)]
        else:
            inner = span / 2 - THICK
            pieces = [(-inner, -DOOR / 2), (DOOR / 2, inner)] if s in doors else [(-inner, inner)]
        inset = THICK / 2
        for a, b in pieces:
            if b - a < 0.3:
                continue
            mid = (a + b) / 2
            if along_x:
                wx, wz, ww, wd = x + mid, z + (inset if s == "n" else -inset), b - a, THICK
            else:
                wx, wz, ww, wd = x + (inset if s == "w" else -inset), z + mid, THICK, b - a
            walls.append(f"box {num(wx)} {num(wz)} {num(ww)} {num(wd)} {num(max(top - height(m, wx, wz), 1.0))} {mat}")
    roof_mat = {HOUSE: WOOD, ADOBE: ADOBE}.get(mat, SHELL)
    walls.append(f"roof {num(cx)} {num(cz)} {num(w + 0.6)} {num(d + 0.6)} 0.4 {roof_mat} {num(top - height(m, cx, cz))}")
    return walls


def add_to(path):
    path = pathlib.Path(path)
    lines = path.read_text(encoding="utf-8").splitlines()
    m = parse(lines)
    out, done = [], 0
    for line in lines:
        p = line.split()
        prefix = p[0] + " " if p[:1] in (["fwd"], ["rev"]) else ""
        q = p[1:] if prefix else p
        if q[:1] == ["box"] and len(q) == 7 and int(q[6]) in (HOUSE, BARRACK, ADOBE):
            cx, cz, w, d, h = (float(v) for v in q[1:6])
            if min(w, d) >= MIN_SIDE and (int(q[6]) != ADOBE or h < ADOBE_MAX) and height(m, cx, cz) >= 0.3:  # Aufbauten auf Schiffen bleiben massiv
                others = [b for b in m["boxes"] if (b[0], b[1], b[2], b[3]) != (cx, cz, w, d)]
                walls = room(m, others, cx, cz, w, d, h, int(q[6]))
                if walls:
                    if not done:
                        out.append(COMMENT)
                    out += [prefix + l for l in walls]
                    done += 1
                    continue
        out.append(line)
    path.write_text("\n".join(out) + "\n", encoding="utf-8")
    return done


if __name__ == "__main__":
    sys.path.insert(0, str(pathlib.Path(__file__).parent))
    for arg in sys.argv[1:]:
        print(f"{arg}: {add_to(arg)} Gebäude begehbar")
