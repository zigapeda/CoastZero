#!/usr/bin/env python3
"""Gibt den Waffen Maserung, Kratzer, blanke Kanten und dunkle Fugen.

Aufruf: python tools/detail_weapons.py [ORDNER_DER_VORLAGEN [client/models/waffen]]   (braucht numpy, scipy, Pillow)
Liest die glatten Vorlagen aus docs/waffen/neu und docs/waffen/historisch, malt nur ihre Textur neu und schreibt sie ins Spiel; Netz und Befestigungspunkte
bleiben. Welches Material wo sitzt, sagt die Farbe der Vorlage. Die Kacheln liegen in tools/textures/waffen.jpg
(erzeugt mit Codex): je Zeile Holz, Stahl, Lack, Kunststoff in drei Varianten.
Welche Waffe welche Variante hat, steht in LOOKS; andere Aussehen entstehen durch andere Einträge.
"""
import io
import json
import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt, map_coordinates
from scipy.spatial import cKDTree

HERE = Path(__file__).resolve().parent
TILE = 624       # Pixel je Kachel
PIXEL = 0.00034  # Kantenlänge eines Kachelpixels auf der Waffe in Metern
SCALE = 2        # so viel größer als die Vorlage wird die Textur; 1 spart Speicher
REACH = 0.007    # so weit wirken Kanten und Fugen
WEAR = {"historisch": 0.4, "teile": 0.4}  # so stark sind die Kanten blank gerieben, je Ordner; sonst 1
WOOD, STEEL, PAINT, PLASTIC, PLAIN = range(5)
# Farbe blanker Kanten und wie blank sie sind
BLANK = {WOOD: ((196, 136, 84), 0.42), STEEL: ((150, 156, 166), 0.62), PAINT: ((138, 142, 132), 0.45),
         PLASTIC: ((88, 90, 94), 0.5), PLAIN: ((235, 235, 230), 0.22)}
# Varianten je Material: (Spalte im Bogen, mittlere Schwankung der Helligkeit, Farbton)
KINDS = {
    "nussbaum": (WOOD, 0, 0.26, (0.86, 0.76, 0.7)), "birke": (WOOD, 1, 0.09, (1.5, 1.65, 1.8)), "buche": (WOOD, 2, 0.13, (1.12, 1.08, 1.0)),
    "brueniert": (STEEL, 0, 0.15, (0.84, 0.9, 1.02)), "gebuerstet": (STEEL, 1, 0.1, (1.08, 1.08, 1.08)), "guss": (STEEL, 2, 0.13, (0.98, 0.95, 0.9)),
    "abgeplatzt": (PAINT, 0, 0.085, (1, 1, 1)), "abgewetzt": (PAINT, 1, 0.06, (1, 1, 1)), "pulver": (PAINT, 2, 0.07, (0.96, 1.0, 1.02)),
    "genarbt": (PLASTIC, 0, 0.16, (1, 1, 1)), "rauten": (PLASTIC, 1, 0.3, (1.05, 1.05, 1.05)), "fasern": (PLASTIC, 2, 0.17, (1.08, 1.08, 1.1)),
}
# Aussehen je Waffe; ohne Eintrag gilt STANDARD
STANDARD = ("nussbaum", "brueniert", "abgeplatzt", "genarbt")
LOOKS = {
    "karabiner": ("nussbaum", "guss", "abgeplatzt", "genarbt"),
    "maschinengewehr": ("buche", "guss", "abgeplatzt", "genarbt"),
    "maschinenpistole": ("buche", "brueniert", "abgewetzt", "genarbt"),
    "maschinenpistole_m3": ("buche", "guss", "abgewetzt", "genarbt"),
    "sturmgewehr_ak": ("buche", "brueniert", "pulver", "fasern"),
    "pistole": ("nussbaum", "gebuerstet", "abgeplatzt", "rauten"),
    "sturmgewehr": ("nussbaum", "brueniert", "pulver", "fasern"),
    "scharfschuetzengewehr": ("nussbaum", "gebuerstet", "abgeplatzt", "fasern"),
    "raketenwerfer": ("nussbaum", "guss", "abgeplatzt", "rauten"),
    "rakete": ("nussbaum", "gebuerstet", "abgeplatzt", "genarbt"),
    "schweissgeraet": ("nussbaum", "gebuerstet", "pulver", "rauten"),
    "granate": ("nussbaum", "gebuerstet", "abgeplatzt", "genarbt"),
    "munitionskiste": ("nussbaum", "guss", "abgewetzt", "genarbt"),
    "bewegungsmelder": ("nussbaum", "brueniert", "pulver", "fasern"),
}


def read(path):
    raw = path.read_bytes()
    n = struct.unpack("<I", raw[12:16])[0]
    return json.loads(raw[20:20 + n]), bytearray(raw[28 + n:])


def write(path, head, body):
    text = json.dumps(head, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    body = bytes(body) + b"\0" * (-len(body) % 4)
    path.write_bytes(struct.pack("<4sIIII", b"glTF", 2, 28 + len(text) + len(body), len(text), 0x4E4F534A) + text
                     + struct.pack("<II", len(body), 0x004E4942) + body)


def array(head, body, index):
    a = head["accessors"][index]
    v = head["bufferViews"][a["bufferView"]]
    kind = {5121: "u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}[a["componentType"]]
    width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[a["type"]]
    at = v.get("byteOffset", 0) + a.get("byteOffset", 0)
    step = v.get("byteStride", 0)
    size = np.dtype(kind).itemsize * width
    if step and step != size:
        rows = np.frombuffer(body, "u1", step * (a["count"] - 1) + size, at)
        rows = np.lib.stride_tricks.as_strided(rows, (a["count"], size), (step, 1)).copy()
        return np.frombuffer(rows.tobytes(), kind).reshape(-1, width)
    return np.frombuffer(body, kind, a["count"] * width, at).reshape(-1, width)


def surface(head, body, w, h):
    """Ort und Richtung der Oberfläche unter jedem Bildpunkt der Textur."""
    place, normal, hit = np.zeros((h, w, 3)), np.zeros((h, w, 3)), np.zeros((h, w), bool)
    for node in head["nodes"]:
        if "mesh" not in node:
            continue
        assert not any(k in node for k in ("translation", "rotation", "scale", "matrix")), "Netz ist verschoben"
        for part in head["meshes"][node["mesh"]]["primitives"]:
            p, n, t = (array(head, body, part["attributes"][k]).astype(float) for k in ("POSITION", "NORMAL", "TEXCOORD_0"))
            t = t * (w, h) - 0.5
            for f in array(head, body, part["indices"]).reshape(-1, 3).astype(int):
                a, b, c = t[f]
                x0, y0 = np.maximum(np.floor(np.min((a, b, c), 0)).astype(int), 0)
                x1, y1 = np.minimum(np.ceil(np.max((a, b, c), 0)).astype(int), (w - 1, h - 1))
                area = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
                if abs(area) < 1e-9 or x1 < x0 or y1 < y0:
                    continue
                y, x = np.mgrid[y0:y1 + 1, x0:x1 + 1]
                v = ((x - a[0]) * (c[1] - a[1]) - (y - a[1]) * (c[0] - a[0])) / area
                u = ((b[0] - a[0]) * (y - a[1]) - (b[1] - a[1]) * (x - a[0])) / area
                k = np.stack((1 - v - u, v, u), -1)
                inside = k.min(-1) > -0.02
                yy, xx, k = y[inside], x[inside], k[inside]
                place[yy, xx], normal[yy, xx], hit[yy, xx] = k @ p[f], k @ n[f], True
    return place, normal / np.maximum(np.linalg.norm(normal, axis=-1, keepdims=True), 1e-9), hit


def materials(rgb):
    r, g, b = (rgb[:, i].astype(float) for i in range(3))
    high, low = rgb.max(1).astype(float), rgb.min(1).astype(float)
    sat = (high - low) / np.maximum(high, 1)
    kind = np.full(len(rgb), PLAIN)
    grey = sat < 0.24
    kind[grey & (high < 62)] = PLASTIC
    kind[grey & (high >= 62) & (high < 172)] = STEEL
    kind[(sat >= 0.24) & (g >= r) & (g > b * 1.25) & (high < 150) & (g < r * 1.6)] = PAINT           # Oliv und Tarnmuster
    kind[(sat >= 0.24) & (r > g) & (r < 100) & (high - low < 45)] = PAINT                             # Braun im Tarnmuster
    kind[(sat >= 0.24) & (sat < 0.5) & (r > g) & (g > b) & (high >= 100) & (high < 195)] = PAINT      # Sand
    kind[(sat >= 0.5) & (r > g * 1.3) & (g > b * 1.3) & (r < 175)] = WOOD
    return kind


def plain(rgb, hit):
    """Nimmt der Vorlage ihr grobes Rauschen: Ähnliche Farben werden zu einer, Aufdruck und Tarnmuster bleiben."""
    colors, back, count = np.unique(rgb[hit], axis=0, return_inverse=True, return_counts=True)
    colors = colors.astype(float)
    wide = np.array([count[np.linalg.norm(colors - c, axis=1) < 9].sum() for c in colors])
    keep = []
    for i in wide.argsort()[::-1]:
        if all(np.linalg.norm(colors[i] - colors[j]) >= 26 for j in keep):
            keep.append(i)
    out = rgb.copy()
    out[hit] = colors[keep][cKDTree(colors[keep]).query(colors)[1]][back.ravel()]
    return out


CLOUD = np.random.default_rng(7).random((32, 32, 32))


def noise(p, size):
    """Weiches Rauschen im Raum, `size` ist die Korngröße in Metern."""
    return map_coordinates(CLOUD, (p / size).T, order=1, mode="grid-wrap")


def bends(p, n):
    """Wie sehr jede Stelle auf einer Kante oder in einer Fuge liegt, je 0 bis etwa 0,5."""
    step = REACH / 4
    _, first = np.unique(np.floor(np.concatenate((p / step, n * 1.5 + 0.5), 1)), axis=0, return_index=True)
    pick = np.random.default_rng(1).permutation(len(p))[:80000]
    near, who = cKDTree(p[pick]).query(p[first], k=64, distance_upper_bound=REACH, workers=-1)
    there = np.isfinite(near)
    count = np.maximum(there.sum(1), 1)
    who = np.where(there, who, 0)
    # Gleich gerichtete Nachbarn zählen nicht: Unter Aufsätzen liegt oft noch die Fläche des Grundkörpers.
    there &= np.einsum("ijk,ik->ij", n[pick][who], n[first]) < 0.93
    rise = np.where(there, np.einsum("ijk,ik->ij", p[pick][who] - p[first][:, None], n[first]), 0) / REACH
    values = np.stack((-np.minimum(rise, 0).sum(1), np.maximum(rise, 0).sum(1)), 1) / count[:, None]
    # Dazwischen weich überblenden, aber nicht um die Ecke
    far, who = cKDTree(np.concatenate((p[first], n[first] * REACH), 1)).query(np.concatenate((p, n * REACH), 1), k=5, workers=-1)
    weight = 1 / (far + step / 6) ** 2
    return ((values[who] * weight[..., None]).sum(1) / weight.sum(1, keepdims=True)).T


def paint(image, head, body, tiles, look, worn=1.0):
    image = image.convert("RGB")
    rgb = np.array(image.resize((image.width * SCALE, image.height * SCALE), Image.NEAREST))
    h, w = rgb.shape[:2]
    place, normal, hit = surface(head, body, w, h)
    rgb = plain(rgb, hit)
    p, n, base = place[hit], normal[hit], rgb[hit]
    kind = materials(base)
    if (kind == WOOD).any():
        base[kind == WOOD] = np.median(base[kind == WOOD], 0)   # Holz der Vorlage ist fleckig

    # Kachel in der Ebene, in die die Fläche zeigt; Maserung und Kratzer laufen längs der Waffe (z).
    # Jede zweite Kachel ist gespiegelt, damit keine Naht entsteht.
    side = np.abs(n).argmax(1)
    fold = lambda v: TILE - 1 - np.abs(v % (2 * TILE - 2) - (TILE - 1))
    along = fold(np.where(side == 2, p[:, 0], p[:, 2]) / PIXEL)
    across = fold(np.where(side == 1, p[:, 0], p[:, 1]) / PIXEL)
    tone = np.ones((len(p), 3))
    for name in look:
        k, column, strength, tint = KINDS[name]
        m = kind == k
        value = map_coordinates(tiles[k, column], (across[m], along[m]), order=1)
        tone[m] = np.clip(1 + value * strength, 0.35, 2.2)[:, None] * tint

    edge, gap = bends(p, n)
    rough = noise(p, 0.0022) * 0.45 + noise(p, 0.0007) * 0.3 + noise(p, 0.012) * 0.25
    out = base * tone * (0.94 + 0.12 * noise(p, 0.03))[:, None]
    blank = np.array([BLANK[k][0] for k in range(5)], float)[kind]
    much = np.array([BLANK[k][1] * worn for k in range(5)])[kind]
    wear = np.clip((edge * 2.4 + rough - 0.72) * 6, 0, 1) * np.clip((edge - 0.05) * 12, 0, 1) * much
    out = out * (1 - wear[:, None]) + blank * wear[:, None]
    out *= (1 - np.clip((gap - 0.02) * 4, 0, 1) * 0.45)[:, None]
    glass = (base[:, 2] > base[:, 0] * 1.5) & (base[:, 2] > 120)
    out[glass] = base[glass]

    done = rgb.astype(float)
    done[hit] = np.clip(out, 0, 255)
    # Rand um jede Fläche mit der nächsten Farbe füllen, sonst blitzen Nähte auf
    row, col = distance_transform_edt(~hit, return_distances=False, return_indices=True)
    done = done[row, col]
    share = [f"{name} {np.mean(kind == k):.0%}" for k, name in enumerate(("Holz", "Stahl", "Lack", "Kunststoff", "glatt"))]
    return Image.fromarray(done.astype("u1")), ", ".join(share)


def main():
    sources = [Path(sys.argv[1])] if len(sys.argv) > 1 else [HERE.parent / "docs/waffen/neu", HERE.parent / "docs/waffen/historisch"]
    target = Path(sys.argv[2]) if len(sys.argv) > 2 else HERE.parent / "client/models/waffen"
    # Gibt es eine Waffe in beiden Ordnern, gilt die historische.
    found = {path.name: path for source in sources for path in sorted(source.glob("*.glb"))}
    sheet = Image.open(HERE / "textures/waffen.jpg").convert("L")
    tiles = {}
    for k in (WOOD, STEEL, PAINT, PLASTIC):
        for column in range(3):
            t = np.array(sheet.crop((column * TILE, k * TILE, (column + 1) * TILE, (k + 1) * TILE)), float)
            tiles[k, column] = np.clip((t - t.mean()) / t.std(), -3, 4)
    for path in found.values():
        if path.stem == "maschinengewehr":
            continue  # gibt es im Spiel nicht
        head, body = read(path)
        view = head["bufferViews"][head["images"][0]["bufferView"]]
        at = view.get("byteOffset", 0)
        image, share = paint(Image.open(io.BytesIO(bytes(body[at:at + view["byteLength"]]))), head, body, tiles, LOOKS.get(path.stem) or LOOKS.get(path.stem.split("_")[0], STANDARD), WEAR.get(path.parent.name, 1.0))
        data = io.BytesIO()
        image.save(data, "JPEG", quality=90, subsampling=0)
        head["images"][0].update(name="farbe", mimeType="image/jpeg")
        fresh = bytearray()
        for v in head["bufferViews"]:
            start = v.get("byteOffset", 0)
            piece = data.getvalue() if v is view else body[start:start + v["byteLength"]]
            v["byteOffset"], v["byteLength"] = len(fresh), len(piece)
            fresh += piece + b"\0" * (-len(piece) % 4)
        body = fresh
        head["buffers"][0]["byteLength"] = len(body)
        write(target / path.name, head, body)
        print(f"{path.name}: {share}; {(target / path.name).stat().st_size // 1024} KB")


main()
