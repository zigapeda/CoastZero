"""Verteidigungsstellungen wie auf der Insel: freier Platz nahe einem Wunschort und der Sandsackbogen eines MG."""
import math

SANDBAG_H, SANDBAG = 0.9, 3


def settle(x, z, room, boxes, busy, ground, dry=1.0, cell=False):
    """Nächster ebener, trockener Platz mit `room` m Luft zu allen Quadern; `busy` enthält (x, z, Abstand).
    `cell`: nur Mitten der 2-m-Wegezellen (server/src/nav.rs); im Bogen eines MG fänden Bots sonst nicht zum Geschütz."""
    for i in range(900):
        r, a = 0.45 * math.sqrt(i), i * 2.39996
        p = (round(x + math.cos(a) * r, 2), round(z + math.sin(a) * r, 2))
        if cell:
            p = (math.floor(p[0] / 2) * 2 + 1.0, math.floor(p[1] / 2) * 2 + 1.0)
        if any(abs(p[0] - b[0]) < b[2] / 2 + room and abs(p[1] - b[1]) < b[3] / 2 + room for b in boxes):
            continue
        if any(math.dist(p, q[:2]) < q[2] for q in busy):
            continue
        around = [ground(p[0] + math.cos(k) * room, p[1] + math.sin(k) * room) for k in range(7)] + [ground(*p)]
        if min(around) > dry and max(around) - min(around) < 0.8:
            return p
    raise SystemExit(f"Kein Platz für eine Stellung bei {x:.0f} {z:.0f}")


def nest(x, z, yaw):
    """Niedriger Bogen aus halben Sandsackwürfeln zur Blickrichtung, hinten offen."""
    out = []
    for k in range(-11, 12):
        a = math.radians(yaw + k * 9)
        out.append((round(x - math.sin(a) * 1.9, 2), round(z - math.cos(a) * 1.9, 2), 0.5, 0.5, SANDBAG_H, SANDBAG))
    return out
