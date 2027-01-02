"""Baukasten für Raster-Maps; genutzt von make_hafen.py, make_oelfeld.py, make_polar.py, make_staudamm.py
und make_dschungel.py. Braucht numpy, für die Vorschau Pillow.

Alle Maße in Metern: x nach Osten, z nach Süden, Wasserspiegel auf Höhe 0. Reihenfolge je Map:
Gelände (`H`) formen, Bauten setzen, `settle()`, Ziele und Fahrzeuge, Bäume, Bodenfarben, `write()`.
Alle Plätze für Figuren liegen auf Feldern, die zu Fuß vom Start aus erreichbar sind.
"""
import math
import os
import random
import sys
from collections import deque

import numpy as np

import bushes
import clutter
import lockers
import rooms
from emplace import SANDBAG_H, nest, settle

GRID = 3.0            # Abstand der Höhenpunkte
PAINT = 1.0           # Kantenlänge eines Farbfelds
NAV = 2.0             # Gitter der Wegsuche, wie in server/src/nav.rs
DEEP = -1.2

# Nummern wie BOX_COLORS in client/scripts/level_view.gd
(CONCRETE, WOOD, HOUSE, SANDBAG, ROCK, TREE, TENT, WALL, BARRACK, TRUCK, RUIN, STEEL, OLD_CONTAINER, FUEL, FENCE, PLANE, HEDGEHOG,
 PALM, FIR, SNOWFIR, CONT_BLUE, CONT_GREEN, CONT_ORANGE, ADOBE, TEMPLE, ICE, TANK, MODULE, PIPE, JUNGLE, ORANGE, WHITE, CONTAINER) = range(33)
# Bauteile mit Etagen (`solid`), Nummern wie in client/scripts/level_view.gd
STEP, BAG = 3, 11
(SHIP_HULL, SHIP_DECK, SHIP_CABIN, SHIP_STEEL, SHIP_ENGINE, SHIP_GRATE, SHIP_RAIL, SHIP_CARGO, SHIP_PANEL, SHIP_LAMP, SHIP_GLASS, SHIP_FUNNEL) = range(40, 52)
RISE, TREAD = 0.25, 0.375   # Treppenstufe
TREES = (TREE, PALM, FIR, SNOWFIR, JUNGLE)
BOAT, TANKV, HELI, PLANEV, FLAK = range(5)
MG = 7                # Stellung der Verteidiger
THIN = 0.9            # dünnere Zäune übersieht die Wegsuche mit ihrem 2-m-Raster


def smooth(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def dist(px, pz, pts):
    """Abstand zu einem Linienzug."""
    best = np.full(np.shape(px), 1e9)
    for (ax, az), (bx, bz) in zip(pts, pts[1:]):
        dx, dz = bx - ax, bz - az
        t = np.clip(((px - ax) * dx + (pz - az) * dz) / (dx * dx + dz * dz), 0, 1)
        best = np.minimum(best, np.hypot(px - ax - t * dx, pz - az - t * dz))
    return best


def rect_gap(px, pz, r):
    """Abstand zum Rechteck (x0, z0, x1, z1); innen negativ."""
    return np.maximum(np.maximum(r[0] - px, px - r[2]), np.maximum(r[1] - pz, pz - r[3]))


def curve(pts, steps=10):
    """Catmull-Rom durch die Punkte (beliebig viele Werte je Punkt)."""
    out = []
    for i in range(len(pts) - 1):
        p = [np.array(pts[min(max(k, 0), len(pts) - 1)], float) for k in (i - 1, i, i + 1, i + 2)]
        for k in range(steps):
            t = k / steps
            out.append(tuple(0.5 * (2 * p[1] + (p[2] - p[0]) * t + (2 * p[0] - 5 * p[1] + 4 * p[2] - p[3]) * t * t
                                    + (3 * p[1] - p[0] - 3 * p[2] + p[3]) * t ** 3)))
    return out + [tuple(map(float, pts[-1]))]


def num(v):
    return f"{round(float(v), 2) + 0.0:g}"


def yaw(a, b):
    return round(math.degrees(math.atan2(-(b[0] - a[0]), -(b[1] - a[1]))))


class Map:
    def __init__(self, ident, title, hx, hz, land, seed, bump=0.18, climb=None, sections=None, sky=None, look="fein blender"):
        assert hx % GRID == 0 and hz % GRID == 0
        self.ident, self.title, self.hx, self.hz, self.climb, self.sections, self.sky, self.look = ident, title, hx, hz, climb, sections, sky, look
        self.rnd = random.Random(seed)
        self.nx, self.nz = int(2 * hx / GRID) + 1, int(2 * hz / GRID) + 1
        self.X, self.Z = np.meshgrid(np.arange(self.nx) * GRID - hx, np.arange(self.nz) * GRID - hz)
        noise = np.random.default_rng(seed).random((self.nz, self.nx))
        for _ in range(14):
            noise = (noise + np.roll(noise, 1, 0) + np.roll(noise, -1, 0) + np.roll(noise, 1, 1) + np.roll(noise, -1, 1)) / 5
        self.noise = (noise - noise.mean()) / noise.std()
        self.H = land + self.noise * bump
        self.mx, self.mz = int(2 * hx / PAINT), int(2 * hz / PAINT)
        self.PX, self.PZ = np.meshgrid((np.arange(self.mx) + 0.5) * PAINT - hx, (np.arange(self.mz) + 0.5) * PAINT - hz)
        self.jag = np.random.default_rng(seed + 1).random((self.mz, self.mx))
        self.boxes, self.roofs, self.props, self.decks, self.decos, self.flaks, self.lakes = [], [], [], [], [], [], []
        self.goals, self.vehicles, self.reserved, self.nests, self.bag_lines = [], [], [], [], []
        self.reach = None
        self.solids, self.closed = [], []

    # -------------------------------------------------------------- Gelände
    def level(self, r, y, edge=6.0):
        """Rechteck auf Höhe `y` ebnen, mit weicher Kante."""
        k = 1 - smooth(0, max(edge, 0.01), rect_gap(self.X, self.Z, r))
        self.H = self.H * (1 - k) + y * k

    def disc(self, x, z, r, y=None, edge=6.0):
        d = np.hypot(self.X - x, self.Z - z)
        y = float(np.median(self.H[d < max(r, 3)])) if y is None else y
        k = 1 - smooth(r, r + edge, d)
        self.H = self.H * (1 - k) + y * k

    def hill(self, x, z, r_top, r_base, height):
        self.H = self.H + height * smooth(0, 1, np.clip((r_base - np.hypot(self.X - x, self.Z - z)) / (r_base - r_top), 0, 1))

    def river(self, pts, inner, outer, bed=-3.0):
        """Flussbett: bis `inner` auf Höhe `bed`, ab `outer` unverändertes Gelände."""
        self.H = bed + (self.H - bed) * smooth(inner, outer, dist(self.X, self.Z, pts))

    def crater(self, x, z, r):
        d = np.hypot(self.X - x, self.Z - z)
        self.H = self.H + 0.5 * np.exp(-((d - r - 0.5) / 2.0) ** 2) - 0.24 * r * (1 - smooth(r * 0.2, r, d))
        self.reserved.append((x, z, r + 1))

    def deck(self, a, b, width, y, style="", ramps=True):
        cx, cz, length = (a[0] + b[0]) / 2, (a[1] + b[1]) / 2, math.dist(a, b)
        self.decks.append((cx, cz, length, width, math.degrees(math.atan2(b[1] - a[1], b[0] - a[0])), y, style))
        if ramps:
            for x, z in (a, b):
                k = 1 - smooth(4, 13, np.hypot(self.X - x, self.Z - z))
                self.H = self.H * (1 - k) + (y - 0.1) * k

    # -------------------------------------------------------------- Bauteile mit Etagen
    def solid(self, x0, y0, z0, x1, y1, z1, mat, look="", kind="solid"):
        """Quader mit Ober- und Unterseite, auf, unter und über dem man stehen kann. Maße in Achteln (1/8 m),
        damit Server (f32) und Client (f64) gleich rechnen; `deco` ist nur Optik."""
        if kind == "solid":
            assert all(abs(v * 8 - round(v * 8)) < 1e-9 for v in (x0, y0, z0, x1, y1, z1)), (x0, y0, z0, x1, y1, z1)
        assert x0 < x1 and y0 < y1 and z0 < z1, (x0, y0, z0, x1, y1, z1)
        self.solids.append((kind, x0, y0, z0, x1, y1, z1, mat, look))

    def layer(self, r, y0, y1, mat, cuts=()):
        """Platte über (x0, z0, x1, z1) mit rechteckigen Öffnungen, in möglichst lange Streifen zerlegt."""
        xs = sorted({r[0], r[2], *(min(max(c[k], r[0]), r[2]) for c in cuts for k in (0, 2))})
        for a, b in zip(xs, xs[1:]):
            gaps = sorted((max(c[1], r[1]), min(c[3], r[3])) for c in cuts if c[0] < b and c[2] > a and c[1] < r[3] and c[3] > r[1])
            z = r[1]
            for lo, hi in gaps + [(r[3], r[3])]:
                if lo > z:
                    self.solid(a, y0, z, b, y1, lo, mat)
                z = max(z, hi)

    def pierced(self, axis, at, u0, u1, y0, y1, mat, holes=(), thick=0.5):
        """Wand entlang `axis` von u0 bis u1, Dicke ab `at`; `holes`: (u0, u1, y0, y1)."""
        us = sorted({u0, u1, *(min(max(h[k], u0), u1) for h in holes for k in (0, 1))})
        for a, b in zip(us, us[1:]):
            y = y0
            for lo, hi in sorted((h[2], h[3]) for h in holes if h[0] < b and h[1] > a) + [(y1, y1)]:
                if lo > y:
                    self.solid(*((a, y, at, b, lo, at + thick) if axis == "x" else (at, y, a, at + thick, lo, b)), mat)
                y = max(y, hi)

    def flight(self, axis, end, way, lane, low, high, mat=SHIP_STEEL, solid=False):
        """Treppe zur Kante `end` in Höhe `high`; die Kante selbst ist die letzte Stufe. `way`: Laufrichtung beim
        Aufstieg (+1 oder -1), `lane`: Breite quer dazu. Liefert die nötige Deckenöffnung (x0, z0, x1, z1)."""
        n = round((high - low) / RISE) - 1
        start = end - way * n * TREAD
        for i in range(n):
            a, b = sorted((start + way * i * TREAD, start + way * (i + 1) * TREAD))
            top = low + (i + 1) * RISE
            under = low if solid else max(low, top - 0.5)
            self.solid(*((a, under, lane[0], b, top, lane[1]) if axis == "x" else (lane[0], under, a, lane[1], top, b)), mat)
        # Unter niedrigen Decken braucht schon der Fuß der Treppe Kopffreiheit.
        a, b = sorted((start + way * TREAD if high - low > 3 else start - way * 0.25, end))
        return (a, lane[0], b, lane[1]) if axis == "x" else (lane[0], a, lane[1], b)

    # -------------------------------------------------------------- Bauten
    def box(self, x, z, w, d, h, mat, only=""):
        self.boxes.append((x, z, w, d, h, mat, only))

    def roof(self, x, z, w, d, h, mat, clearance):
        self.roofs.append((x, z, w, d, h, mat, clearance))

    def wall(self, a, b, h, mat, thick=1.2, seg=4.0):
        """Mauer aus achsparallelen Stücken; schräge Mauern werden zur Treppe."""
        (x0, z0), (x1, z1) = a, b
        start = len(self.boxes)
        if min(abs(x1 - x0), abs(z1 - z0)) < 0.7:
            count = max(1, round(math.dist(a, b) / 24))
        else:
            count = max(1, round(math.dist(a, b) / seg))
        dx, dz = (x1 - x0) / count, (z1 - z0) / count
        for i in range(count):
            self.box(x0 + dx * (i + 0.5), z0 + dz * (i + 0.5), max(abs(dx), thick), max(abs(dz), thick), h, mat)
        if mat == SANDBAG:
            self.bag_lines.append((range(start, len(self.boxes)), a, b))

    def bags(self, x, z, along_x=True, length=5.0, h=1.15):
        self.box(x, z, length if along_x else 1.3, 1.3 if along_x else length, h, SANDBAG)

    def crates(self, *spots, mat=WOOD, sizes=(1.6, 2.2)):
        for x, z in spots:
            s = self.rnd.uniform(*sizes)
            self.box(x, z, s, s, self.rnd.choice([1.3, 1.3, 2.2]), mat)

    def rocks(self, x, z, count, spread, mat=ROCK, size=(1.6, 3.6)):
        for _ in range(count):
            s = self.rnd.uniform(*size)
            self.box(x + self.rnd.uniform(-spread, spread), z + self.rnd.uniform(-spread, spread), s, s * self.rnd.uniform(0.7, 1.2), s * self.rnd.uniform(0.5, 0.9), mat)

    def prop(self, kind, x, z, team=0):
        self.props.append((kind, x, z, team))

    def tower(self, x, z, team):
        for sx in (-1.6, 1.6):
            for sz in (-1.6, 1.6):
                self.box(x + sx, z + sz, 0.5, 0.5, 5.0, WOOD)
        self.prop("tower", x, z, team)

    def hall(self, x, z, w, d, h, mat, roof, doors):
        """Begehbare Halle. `doors`: Seite n/s/w/o -> Liste (Mitte, Breite) entlang der Wand, ab Hallenmitte.
        Betonwände dieser Dicke haben Schießscharten und brechen nach mehreren Treffern (split_box in server/src/level.rs)."""
        thick = 0.8
        for side in "nswo":
            along = w if side in "ns" else d
            cuts = sorted(doors.get(side, []))
            u = -along / 2
            for mid, wide in cuts + [(along / 2 + 1, 2)]:
                end = mid - wide / 2
                if end - u > 0.3:
                    c, size = (u + end) / 2, end - u
                    if side in "ns":
                        self.box(x + c, z + (-d / 2 + thick / 2 if side == "n" else d / 2 - thick / 2), size, thick, h, mat)
                    else:
                        self.box(x + (-w / 2 + thick / 2 if side == "w" else w / 2 - thick / 2), z + c, thick, size, h, mat)
                u = mid + wide / 2
        self.roof(x, z, w + 1.6, d + 1.6, 0.8, roof, h)
        self.prop("lamps", x, z, round(h * 10))

    def flak(self, x, z, goal, rank=0):
        """Bemannbare Flak auf einem Betonsockel; ihr Schütze steht auf Platz `rank` der Posten."""
        self.box(x, z, 1.8, 1.8, 1.0, CONCRETE)
        self.flaks.append((x, z, goal, rank))
        self.vehicles.append(("", "vehicle", FLAK, x, z, 0, None))
        self.reserved.append((x, z, 4.5))

    def mg(self, x, z, angle):
        """MG-Nest auf dem nächsten freien, vom Start aus erreichbaren Platz; Blickrichtung wie bei Figuren.
        Nur gerade Richtungen: Schräg versperren die Säcke im 2-m-Raster der Wegsuche auch den Eingang."""
        assert angle % 90 == 0
        self.nests.append((x, z, angle))

    def deck_mg(self, x, z, y, angle):
        """MG-Nest auf einer Etage in Höhe `y`, aus `solid`-Säcken."""
        for bx, bz, *_ in nest(x, z, angle):
            bx, bz = round(bx * 8) / 8, round(bz * 8) / 8
            self.solid(bx - 0.25, y, bz - 0.25, bx + 0.25, y + 0.875, bz + 0.25, BAG)
        self.vehicles.append(("", "botvehicle", MG, x, z, angle, y))

    def vehicle(self, kind, x, z, angle, only="", art="vehicle", needs=None):
        self.vehicles.append((only, art, kind, x, z, angle, needs))
        self.reserved.append((x, z, 6.0))

    # -------------------------------------------------------------- Abfragen wie in level.rs
    def ground(self, x, z):
        x, z = np.asarray(x, float), np.asarray(z, float)
        fx, fz = np.clip((x + self.hx) / GRID, 0, self.nx - 1), np.clip((z + self.hz) / GRID, 0, self.nz - 1)
        i, j = np.minimum(fx.astype(int), self.nx - 2), np.minimum(fz.astype(int), self.nz - 2)
        tx, tz = fx - i, fz - j
        a, b, c, d = self.H[j, i], self.H[j, i + 1], self.H[j + 1, i], self.H[j + 1, i + 1]
        return np.where(tx + tz <= 1, a + (b - a) * tx + (c - a) * tz, d + (c - d) * (1 - tx) + (b - d) * (1 - tz))

    def slope(self, x, z):
        fx, fz = np.clip((x + self.hx) / GRID, 0, self.nx - 1), np.clip((z + self.hz) / GRID, 0, self.nz - 1)
        i, j = np.minimum(fx.astype(int), self.nx - 2), np.minimum(fz.astype(int), self.nz - 2)
        b, c = self.H[j, i + 1], self.H[j + 1, i]
        corner = np.where(fx - i + fz - j <= 1, self.H[j, i], self.H[j + 1, i + 1])
        return np.hypot(b - corner, c - corner) / GRID

    def height(self, x, z):
        y = self.ground(x, z)
        for cx, cz, length, width, a, top, _ in self.decks:
            c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
            on = (np.abs((x - cx) * c + (z - cz) * s) <= length / 2) & (np.abs((z - cz) * c - (x - cx) * s) <= width / 2)
            y = np.where(on, np.maximum(y, top), y)
        return y

    def settle(self, base):
        """Bauplätze ebnen, Höhen runden und die von `base` aus begehbaren Felder bestimmen."""
        for x, z, w, d, _, mat, _ in self.boxes:
            on_deck = float(self.height(np.array(x), np.array(z))) > float(self.ground(x, z)) + 0.2
            if max(w, d) >= 7 and min(w, d) >= 5 and mat not in (RUIN, ICE, ROCK) and not on_deck:
                gap = np.maximum(np.abs(self.X - x) - w / 2, np.abs(self.Z - z) - d / 2)
                if np.ptp(self.H[gap < 2.0]) > 2.5:
                    continue
                k = 1 - smooth(1.5, 7.0, gap)
                self.H = self.H * (1 - k) + float(np.median(self.H[gap < 2.0])) * k
        self.H = np.round(self.H, 1)
        self.base = base
        self.flood()

    def flood(self):
        w, h = int(2 * self.hx / NAV), int(2 * self.hz / NAV)
        cx, cz = np.meshgrid((np.arange(w) + 0.5) * NAV - self.hx, (np.arange(h) + 0.5) * NAV - self.hz)
        shut = self.height(cx, cz) < DEEP + 0.1
        if self.climb:
            for dx in (-0.9, 0, 0.9):
                for dz in (-0.9, 0, 0.9):
                    x, z = cx + dx, cz + dz
                    shut |= (self.slope(x, z) > self.climb) & (self.height(x, z) <= self.ground(x, z))
        for x0, z0, x1, z1, y in self.lakes:   # auch im flachen Seewasser stehen keine Figuren
            shut |= (cx > x0) & (cx < x1) & (cz > z0) & (cz < z1) & (self.height(cx, cz) < y + 0.3)
        for x, z, bw, bd, _, _, _ in self.boxes:
            shut |= (np.abs(cx - x) < bw / 2 + 0.6) & (np.abs(cz - z) < bd / 2 + 0.6)
        for x0, z0, x1, z1 in self.closed:     # Schiffe legen ihre Plätze selbst fest
            shut |= (cx > x0) & (cx < x1) & (cz > z0) & (cz < z1)
        start = (int((self.base[1] + self.hz) / NAV), int((self.base[0] + self.hx) / NAV))
        free = np.argwhere(~shut)
        start = tuple(free[np.argmin(np.hypot(*(free - start).T))])
        self.reach = np.full((h, w), -1)
        self.reach[start] = 0
        todo = deque([start])
        while todo:
            j, i = todo.popleft()
            for dj, di in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                n = (j + dj, i + di)
                if 0 <= n[0] < h and 0 <= n[1] < w and not shut[n] and self.reach[n] < 0:
                    self.reach[n] = self.reach[j, i] + 1
                    todo.append(n)

    def free(self, x, z, gap=1.0):
        if abs(x) > self.hx - 4 or abs(z) > self.hz - 4:
            return False
        if any(abs(x - b[0]) < b[2] / 2 + gap and abs(z - b[1]) < b[3] / 2 + gap for b in self.boxes):
            return False
        return self.reach[int((z + self.hz) / NAV), int((x + self.hx) / NAV)] >= 0

    def spots(self, x, z, count, r0, r1, gap, avoid=True):
        """Freie, erreichbare Plätze auf einer Spirale um einen Ort."""
        found = []
        for i in range(900):
            r, a = r0 + (r1 - r0) * math.sqrt(i * 37 % 90 / 90), i * 2.39996
            p = (round(x + math.cos(a) * r, 2), round(z + math.sin(a) * r, 2))
            if not self.free(*p) or any(math.dist(p, q) < gap for q in found):
                continue
            if avoid and any(math.dist(p, q[:2]) < q[2] for q in self.reserved):
                continue
            found.append(p)
            if len(found) == count:
                return found
        raise SystemExit(f"{self.ident}: nur {len(found)} von {count} Plätzen um {x}, {z}")

    def goal(self, label, name, x, z, r, back, forth, posts=27, floor=None):
        """`back`: Nachschub der Verteidiger vorwärts, `forth`: in Gegenrichtung. `posts` ist der Umkreis der Posten
        oder ihre Liste (x, z, Höhe). Mit `floor` zählt nur, wer auf dieser Etage steht."""
        self.goals.append(dict(floor=floor, label=label, name=name, x=x, z=z, r=r, back=back, forth=forth, posts=posts))
        self.reserved.append((x, z, 1.5))

    def near_deck(self, x, z):
        return any(math.hypot(x - cx, z - cz) < length / 2 + 3 and dist(x, z, [(cx - math.cos(math.radians(a)) * length / 2, cz - math.sin(math.radians(a)) * length / 2),
                   (cx + math.cos(math.radians(a)) * length / 2, cz + math.sin(math.radians(a)) * length / 2)]) < width / 2 + 3 for cx, cz, length, width, a, _, _ in self.decks)

    def trees(self, mat, tries, area, gap=7.5, ok=None, height=6):
        """Bäume auf Zufallsplätze in (x0, z0, x1, z1); `ok(x, z)` hält Wege und Wasser frei."""
        for _ in range(tries):
            x, z = self.rnd.uniform(area[0], area[2]), self.rnd.uniform(area[1], area[3])
            if abs(x) > self.hx - 3 or abs(z) > self.hz - 3 or (ok and not ok(x, z)) or float(self.height(x, z)) < 1.0 or self.near_deck(x, z):
                continue
            if any(math.hypot(x - a, z - b) < r + 2.5 for a, b, r in self.taken):
                continue
            if any(abs(x - b[0]) < b[2] / 2 + 3 and abs(z - b[1]) < b[3] / 2 + 3 for b in self.boxes if b[5] not in TREES):
                continue
            self.box(round(x, 1), round(z, 1), 0.9, 0.9, height, mat)
            self.taken.append((x, z, gap - 2.5))

    def place(self, base, rev_base):
        """Startplätze, Posten und Nachschub festlegen; danach dürfen Bäume dazu."""
        g = self.goals
        self.spawns = [self.spots(*base, 8, 1, 13, 2.6)] + [self.spots(o["x"], o["z"], 8, 4, max(9, o["r"]), 2.6) for o in g[:-1]]
        self.rev_spawns = self.spots(*rev_base, 8, 1, 13, 2.6)
        self.guards = [list(o["posts"]) if isinstance(o["posts"], list) else self.spots(o["x"], o["z"], 12, 3, o["posts"], 4.5) for o in g]
        for x, z, goal, _ in sorted(self.flaks, key=lambda f: f[3]):
            self.guards[goal].insert(0, self.spots(x, z, 1, 2.4, 3.8, 1, avoid=False)[0])
        self.back = [[p if len(p) > 2 else self.spots(*p, 1, 0, 9, 1)[0] for p in o["back"]] for o in g]
        self.forth = [[self.spots(*p, 1, 0, 9, 1)[0] for p in o["forth"]] for o in g]
        # Dieselben Mindestabstände prüft server/src/level.rs.
        for side, group in (("vorwärts", self.spawns[0]), ("rückwärts", self.rev_spawns)):
            for o in g:
                gap = min(math.dist(p, (o["x"], o["z"])) for p in group)
                if gap <= 70:
                    print(f"{self.ident}: Start {side} nur {gap:.0f} m von {o['name']}")
        for group in (self.back, self.forth):
            for o, spots in zip(g, group):
                for p in spots:
                    if math.dist(p[:2], (o["x"], o["z"])) <= 40:
                        print(f"{self.ident}: Nachschub {p} nur {math.dist(p[:2], (o['x'], o['z'])):.0f} m von {o['name']}")
        figures = self.spawns + [self.rev_spawns] + self.guards + self.back + self.forth
        self.taken = [(p[0], p[1], 3) for group in figures for p in group] + [(o["x"], o["z"], 6) for o in g] + list(self.reserved)

    # -------------------------------------------------------------- Bodenfarben
    def paint_base(self, main, mix, steep=None, limit=0.42):
        self.paint = np.full((self.mz, self.mx), main)
        self.paint[self.jag > 0.82] = mix
        gi, gj = (np.floor((self.PX + self.hx) / GRID)).astype(int), (np.floor((self.PZ + self.hz) / GRID)).astype(int)
        quad = np.stack([self.H[gj, gi], self.H[gj, gi + 1], self.H[gj + 1, gi], self.H[gj + 1, gi + 1]])
        self.steep, self.mean = (quad.max(0) - quad.min(0)) / GRID, quad.mean(0)
        if steep:
            self.paint[self.steep > limit] = steep

    def paint_line(self, pts, half, color, rough=1.4, where=True):
        self.paint[(dist(self.PX, self.PZ, pts) + self.jag * rough < half) & where] = color

    def paint_rect(self, r, color, rough=0.0, where=True):
        self.paint[(rect_gap(self.PX, self.PZ, r) + self.jag * rough < 0) & where] = color

    def paint_disc(self, x, z, r, color, rough=5.0, where=True):
        self.paint[(np.hypot(self.PX - x, self.PZ - z) + self.jag * rough < r) & where] = color

    def paint_pad(self, x, z, ground="a"):
        """Landeplatz mit H."""
        d = np.hypot(self.PX - x, self.PZ - z)
        self.paint[d < 9.5] = "y"
        self.paint[d < 8] = ground
        self.paint[(np.abs(np.abs(self.PX - x) - 2.6) < 0.8) & (np.abs(self.PZ - z) < 4.2)] = "w"
        self.paint[(np.abs(self.PX - x) < 2.6) & (np.abs(self.PZ - z) < 0.8)] = "w"

    # -------------------------------------------------------------- Ausgabe
    def sandbag_rows(self):
        """Sandsäcke als schmale, lückenlose Reihe halber Würfel (0,5 m, SANDBAG_H hoch); man springt darüber."""
        lines, covered = [], set()
        for pieces, a, b in self.bag_lines:
            covered.update(pieces)
            lines.append((a, b, ""))
        out = [b for b in self.boxes if b[5] != SANDBAG]
        for i, (x, z, w, d, _, mat, only) in enumerate(self.boxes):
            if mat == SANDBAG and i not in covered:
                u, v = (max(w - 0.5, 0) / 2, 0) if w >= d else (0, max(d - 0.5, 0) / 2)
                lines.append(((x - u, z - v), (x + u, z + v), only))
        for a, b, only in lines:                      # Abstand unter 0,5 m: die Würfel überlappen ohne Spalt
            count = max(1, math.ceil(math.dist(a, b) / 0.45))
            out += [(a[0] + (b[0] - a[0]) * k / count, a[1] + (b[1] - a[1]) * k / count, 0.5, 0.5, SANDBAG_H, SANDBAG, only) for k in range(count + 1)]
        return out

    def emplacements(self):
        """MG-Nester setzen, erst nach Wald und Posten; nur Bäume direkt an einem Nest fallen weg."""
        self.boxes = self.sandbag_rows()
        solid = [b for b in self.boxes if b[5] not in TREES]
        figures = self.spawns + [self.rev_spawns] + self.guards + self.back + self.forth
        busy = [(p[0], p[1], 2.85) for group in figures for p in group] + [(v[3], v[4], 6) for v in self.vehicles] + [(o["x"], o["z"], 4) for o in self.goals]
        lowest = float(self.H.min()) - 9

        def ground(x, z):
            """Höhe samt Decks; was zu Fuß nicht erreichbar ist, zählt als zu tief."""
            j, i = int((z + self.hz) / NAV), int((x + self.hx) / NAV)
            inside = 0 <= j < self.reach.shape[0] and 0 <= i < self.reach.shape[1]
            return float(self.height(np.array(x), np.array(z))) if inside and self.reach[j, i] >= 0 else lowest
        for wish_x, wish_z, angle in self.nests:
            x, z = settle(wish_x, wish_z, 2.6, solid, busy, ground, cell=True)
            print(f"{self.ident}: MG {x:g} {z:g}, {math.dist((x, z), (wish_x, wish_z)):.1f} m neben dem Wunschort")
            busy.append((x, z, 6))
            self.boxes = [b for b in self.boxes if b[5] not in TREES or math.dist(b[:2], (x, z)) > 4.5]
            self.boxes += [(*b, "") for b in nest(x, z, angle)]
            self.vehicles.append(("", "botvehicle", MG, x, z, angle, None))

    def write(self):
        g = self.goals
        self.emplacements()
        out = [f'# Coast Zero – Level "{self.title}". Erzeugt von tools/make_{self.ident}.py, nicht von Hand ändern.', f"look {self.look}", "fenster"]
        if self.climb:
            out.append(f"climb {num(self.climb)}")
        if self.sky:
            out.append("sky " + self.sky)
        out += [f"bounds {num(-self.hx)} {num(self.hx)} {num(-self.hz)} {num(self.hz)}", "labels " + " ".join(o["label"] for o in g),
                "# grid x0 z0 abstand spalten zeilen, danach je Zeile r: Höhen in Dezimetern (Wasserspiegel 0)",
                f"grid {num(-self.hx)} {num(-self.hz)} {num(GRID)} {self.nx} {self.nz}"]
        out += ["r " + " ".join(str(int(round(v * 10))) for v in row) for row in self.H]
        out += ["# paint kantenlänge spalten zeilen, danach je Zeile p: ein Zeichen je Bodenfeld (nur Optik)", f"paint {num(PAINT)} {self.mx} {self.mz}"]
        out += ["p " + "".join(row) for row in self.paint]
        if self.lakes:
            out += ["# lake x0 z0 x1 z1 wasserspiegel"] + ["lake " + " ".join(num(v) for v in w) for w in self.lakes]
        if self.decks:
            out += ["# deck x z länge breite winkel oberkante [art]"] + [("deck " + " ".join(num(v) for v in d[:6]) + " " + d[6]).strip() for d in self.decks]
        out += ["# box cx cz breite tiefe höhe material"] + [(b[6] + " box ").lstrip() + " ".join(num(v) for v in b[:6]) for b in self.boxes]
        out += ["roof " + " ".join(num(v) for v in r) for r in self.roofs]
        if self.solids:
            out.append("# solid x0 y0 z0 x1 y1 z1 material [farbe]: Quader mit Ober- und Unterseite; deco ohne Kollision")
            out += [f"{s[0]} " + " ".join(f"{v + 0.0:.3f}".rstrip("0").rstrip(".") for v in s[1:7]) + f" {s[7]} {s[8]}".rstrip() for s in self.solids]
        out += ["deco " + " ".join(num(v) for v in d) for d in self.decos]
        out += ["# prop art x z seite (nur Optik)"] + [f"prop {k} {num(x)} {num(z)} {team}" for k, x, z, team in self.props]
        if self.sections:  # Angriffsmap: Abschnitt je Ziel; ohne ist sie ein Gefecht
            out.append("sections " + self.sections)
        out += [f"obj {i} {num(o['x'])} {num(o['z'])} {num(o['r'])} {o['name']}" for i, o in enumerate(g)]
        out += [f"objfloor {i} {num(o['floor'])}" for i, o in enumerate(g) if o["floor"] is not None]
        high = lambda p: f" {num(p[2])}" if len(p) > 2 else ""
        for i, o in enumerate(g):
            at = (o["x"], o["z"])
            middle = tuple(np.mean(self.spawns[i], axis=0))
            out += [f"spawn {i} {num(x)} {num(z)} {yaw((x, z), at)}" for x, z in self.spawns[i]]
            out += [f"botspawn {i} {num(p[0])} {num(p[1])}{high(p)}" for p in self.back[i]]
            out += [f"guard {i} {num(p[0])} {num(p[1])} {yaw(p, middle)}{high(p)}" for p in self.guards[i]]
            out += [f"rev botspawn {i} {num(x)} {num(z)}" for x, z in self.forth[i]]
        out += [f"rev spawn {len(g) - 1} {num(x)} {num(z)} {yaw((x, z), (g[-1]['x'], g[-1]['z']))}" for x, z in self.rev_spawns]
        out += ["# vehicle art x z blickrichtung [ziel, das vorher erobert sein muss]"]
        out += [f"{only} {art} {k} {num(x)} {num(z)} {num(a)}".strip() + (f" {needs}" if needs is not None else "") for only, art, k, x, z, a, needs in self.vehicles
                # Im Gefecht gehört jeder Basis ihr eigenes Gerät, angreifende Bots nehmen das der ersten Startseite.
                if art == "vehicle" or not only or (only == "fwd" and self.sections)]
        path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "client", "level", self.ident + ".txt")
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            f.write("\n".join(out) + "\n")
        # Begehbare Gebäude, Kulisse und Büsche wie auf den anderen Maps
        print(f"{self.ident}: {rooms.add_to(path)} Gebäude begehbar, {clutter.add_to(path)} Kulissenquader, {bushes.add_to(path)} Büsche, {lockers.add_to(path)} Schränke")
        way = [int(self.reach[int((o["z"] + self.hz) / NAV), int((o["x"] + self.hx) / NAV)] * NAV) for o in g]
        print(f"{self.ident}: {len(self.boxes)} Quader, davon {sum(b[5] in TREES for b in self.boxes)} Bäume; Höhe {self.H.min():.1f} bis {self.H.max():.1f} m; "
              f"Fußweg ab Start {way} m; {os.path.getsize(path) // 1024} KB")
        if len(sys.argv) > 1:
            self.preview(sys.argv[1])

    def preview(self, path):
        """Draufsicht: blau = Start, magenta = Nachschub, rot = Posten, türkis = Fahrzeuge, rot schraffiert = unerreichbar."""
        from PIL import Image, ImageDraw
        colors = dict(g=(86, 122, 52), h=(74, 108, 46), e=(120, 84, 52), s=(206, 190, 130), b=(40, 90, 160), m=(92, 66, 44), d=(150, 98, 58), a=(125, 125, 122),
                      w=(235, 235, 230), y=(214, 172, 60), k=(80, 80, 82), l=(140, 140, 145), t=(105, 105, 110), r=(119, 115, 107), n=(236, 241, 245), i=(170, 208, 224),
                      j=(210, 221, 230), u=(212, 178, 120), v=(196, 158, 100), q=(48, 44, 42), c=(155, 156, 150), z=(62, 92, 36), o=(124, 132, 104), f=(143, 189, 214))
        k = 3
        img = np.array([[colors[c] for c in row] for row in self.paint], float) * (0.75 + np.clip(self.mean, 0, 26)[..., None] / 60)
        img[self.mean < 0] = (45, 100, 180)
        im = Image.fromarray(img.clip(0, 255).astype("uint8")).resize((self.mx * k, self.mz * k), 0)
        dr = ImageDraw.Draw(im)

        def at(x, z):
            return (x + self.hx) / PAINT * k, (z + self.hz) / PAINT * k
        for cx, cz, ln, wd, a, _, _ in self.decks:
            c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
            dr.polygon([at(cx + u * ln / 2 * c - v * wd / 2 * s, cz + u * ln / 2 * s + v * wd / 2 * c) for u, v in [(-1, -1), (1, -1), (1, 1), (-1, 1)]], fill=(170, 130, 80))
        fills = {SANDBAG: (235, 220, 160), HOUSE: (190, 80, 60), WOOD: (130, 90, 50), CONT_BLUE: (50, 90, 160), CONT_GREEN: (50, 120, 80), CONT_ORANGE: (220, 120, 40),
                 CONTAINER: (170, 50, 40), ADOBE: (200, 160, 110), TEMPLE: (120, 125, 105), ICE: (180, 220, 240), MODULE: (190, 60, 45), ORANGE: (230, 120, 30)}
        for x, z, w, d, _, mat, _ in self.boxes:
            r = 2.4 if mat in TREES else 0
            dr.rectangle([*at(x - w / 2 - r, z - d / 2 - r), *at(x + w / 2 + r, z + d / 2 + r)], fill=(30, 80, 25) if r else fills.get(mat, (165, 165, 165)))
        h, w = self.reach.shape
        for j in range(0, h, 3):
            for i in range(0, w, 3):
                if self.reach[j, i] < 0:
                    x, y = at((i + 0.5) * NAV - self.hx, (j + 0.5) * NAV - self.hz)
                    dr.line([x - 2, y - 2, x + 2, y + 2], fill=(255, 0, 0))
        for groups, col in [(self.spawns + [self.rev_spawns], (60, 120, 255)), (self.back, (255, 60, 220)), (self.forth, (255, 160, 220)), (self.guards, (255, 50, 40))]:
            for x, y in (at(*p[:2]) for group in groups for p in group):
                dr.ellipse([x - 3, y - 3, x + 3, y + 3], fill=col)
        for o in self.goals:
            x, y = at(o["x"], o["z"])
            r = o["r"] / PAINT * k
            dr.ellipse([x - r, y - r, x + r, y + r], outline=(255, 255, 0), width=2)
            dr.text((x - 3, y - 6), o["label"], fill=(255, 255, 0))
        for v in self.vehicles:
            x, y = at(v[3], v[4])
            dr.rectangle([x - 5, y - 5, x + 5, y + 5], fill=(0, 230, 230))
        im.save(path)
