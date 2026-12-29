#!/usr/bin/env python3
"""Bereitet die Waffenmodelle auf: python tools/make_weapons.py docs/waffen [Name ...]

Dreht den Lauf nach -z, setzt echte Maße, legt den Ursprung an den Abzug und verkleinert die
Textur. Das Netz bleibt vollständig: Godot vereinfacht es beim Import selbst für die Ferne.
Braucht numpy und Pillow; Ergebnis in client/models/waffen.
Achtung: Gilt nur für die alten Vorlagen und überschreibt die jetzigen Waffen aus docs/waffen/neu;
die bekommen ihre Textur mit tools/detail_weapons.py.
"""
import io, json, struct, sys
from pathlib import Path

import numpy as np
from PIL import Image

OUT = Path(__file__).resolve().parent.parent / "client" / "models" / "waffen"
# Ausgang: Modell ist 1 lang, steht auf y = 0. `yaw` dreht den Lauf nach -z,
# `origin` (nach dem Drehen) wird zum Ursprung, `size` ist der Maßstab in Metern.
# `tone` dunkelt nur helle Flächen ab, `gain` das ganze Bild (1 = unverändert).
# `flatten` drückt die Lochkimme zur offenen Kerbe flach: (y höchstens, z ab, z bis, halbe Breite).
SIGHT = 0.096  # Höhe der Visierlinie, wie SIGHT_HEIGHT in models.gd
MODELS = {
    "sturmgewehr": dict(src="Sturmgewehr", yaw=90, size=0.9, sight=0.413, x=-0.0035, z=0.12,
                        flatten=(0.396, 0.08, 0.26, 0.0115)),
    "maschinenpistole": dict(src="maschinenpistole", yaw=-90, size=0.5, sight=0.575, z=0.3, gain=0.68),
    "karabiner": dict(src="Karabiner", yaw=-90, size=0.75, sight=0.355, z=0.17, gain=0.82),
    "scharfschuetzengewehr": dict(src="Scharfschützengewehr", yaw=180, size=1.25, y=0.16, z=0.28),
    "pistole": dict(src="pistole", yaw=90, size=0.27, sight=0.7, z=0.33, gain=0.68),
    "raketenwerfer": dict(src="Racketenwerfer", yaw=None, size=0.95, y=0.22, z=0.1),
    "rakete": dict(src="kleine_rackete", yaw=-90, size=0.5, y=0.275, z=0.0, tex=512),
    "granate": dict(src="Granate", yaw=0, size=0.2, y=0.5, z=0.0, tex=512),
    "rauchgranate": dict(src="Rauchgranate", yaw=0, size=0.2, y=0.5, z=0.0),
    "munitionskiste": dict(src="Munnitionstasche", yaw=0, size=0.85, y=0.0, z=0.0),
    "claymore": dict(src="Claymore", yaw=0, size=0.36, y=0.0, z=0.0, tex=512),
    "bewegungsmelder": dict(src="Bewegungsmelder", yaw=0, size=0.34, y=0.0, z=0.0, tex=512),
    "defibrillator": dict(src="Defibrilator", yaw=0, size=0.17, y=0.45, z=0.0, tone=0.45, tex=512),
}
TYPES = {5121: np.uint8, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}


def read(path):
    data = path.read_bytes()
    n = struct.unpack("<I", data[12:16])[0]
    return json.loads(data[20:20 + n]), data[28 + n:]


def accessor(doc, blob, index):
    a = doc["accessors"][index]
    v = doc["bufferViews"][a["bufferView"]]
    width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[a["type"]]
    kind = np.dtype(TYPES[a["componentType"]])
    start = v.get("byteOffset", 0) + a.get("byteOffset", 0)
    step = v.get("byteStride", kind.itemsize * width)
    raw = np.frombuffer(blob, np.uint8, count=(a["count"] - 1) * step + kind.itemsize * width, offset=start)
    rows = np.lib.stride_tricks.as_strided(raw, (a["count"], kind.itemsize * width), (step, 1))
    return np.frombuffer(rows.tobytes(), kind).reshape(a["count"], width)


def paint(image, conf):
    side = conf.get("tex", 1024)
    c = np.asarray(image.convert("RGB").resize((side, side), Image.LANCZOS), np.float32) / 255
    light = c @ np.array([0.25, 0.65, 0.1], np.float32)
    knee = 0.42
    wanted = np.where(light > knee, knee + (light - knee) * conf.get("tone", 1.0), light)
    c = c * (wanted / np.maximum(light, 1e-3))[..., None]
    c = c * conf.get("gain", 1.0)
    out = io.BytesIO()
    Image.fromarray((c.clip(0, 1) * 255).astype(np.uint8)).save(out, "JPEG", quality=93, subsampling=0)
    return out.getvalue()


def convert(name, conf, source):
    src = source / (conf["src"] + ".glb")
    doc, blob = read(src)
    prim = doc["meshes"][0]["primitives"]
    assert len(doc["meshes"]) == 1 and len(prim) == 1, name
    attr = prim[0]["attributes"]
    pos, normal, uv = (accessor(doc, blob, attr[k]).astype(np.float32) for k in ("POSITION", "NORMAL", "TEXCOORD_0"))
    faces = accessor(doc, blob, prim[0]["indices"]).reshape(-1, 3).astype(np.uint32)

    yaw = conf["yaw"]
    if yaw is None:  # schräg im Raum: Längsachse suchen, Mündung zeigt nach +z
        flat = pos[:, [0, 2]] - pos[:, [0, 2]].mean(0)
        axis = np.linalg.eigh(flat.T @ flat)[1][:, 1]
        axis *= np.sign(axis[1])
        yaw = 180 - np.degrees(np.arctan2(axis[0], axis[1]))
    a = np.radians(yaw)
    turn = np.array([[np.cos(a), 0, np.sin(a)], [0, 1, 0], [-np.sin(a), 0, np.cos(a)]], np.float32)
    pos, normal = pos @ turn.T, normal @ turn.T
    # Mit Kimme und Korn zählt deren Mitte, sonst die des ganzen Modells.
    mid = pos[pos[:, 1] > conf["sight"] - 0.02, 0] if "sight" in conf else pos[:, 0]
    pos[:, 0] -= conf.get("x", (mid.min() + mid.max()) / 2)
    if "flatten" in conf:
        top, z0, z1, half = conf["flatten"]
        inside = (abs(pos[:, 0]) < half) & (pos[:, 2] > z0) & (pos[:, 2] < z1)
        pos[inside, 1] = np.minimum(pos[inside, 1], top)
    at_y = conf["y"] if "y" in conf else conf["sight"] - SIGHT / conf["size"]
    pos = (pos - np.array([0, at_y, conf["z"]], np.float32)) * conf["size"]

    # Gleiche Eckpunkte zusammenfassen
    corners, index = np.unique(np.hstack([pos, normal, uv]).astype(np.float32), axis=0, return_inverse=True)
    pos, normal, uv = corners[:, :3].copy(), corners[:, 3:6].copy(), corners[:, 6:].copy()
    faces = index.reshape(-1)[faces]
    pieces = [("Body", faces)]

    img = doc["bufferViews"][doc["images"][0]["bufferView"]]
    start = img.get("byteOffset", 0)
    jpg = paint(Image.open(io.BytesIO(blob[start:start + img["byteLength"]])), conf)
    out, views, accs = bytearray(), [], []

    def put(data, target=None):
        out.extend(b"\0" * (-len(out) % 4))
        views.append({"buffer": 0, "byteOffset": len(out), "byteLength": len(data), **({"target": target} if target else {})})
        out.extend(data)
        return len(views) - 1

    def add(array, kind, target, **more):
        code = {np.dtype(np.float32): 5126, np.dtype(np.uint16): 5123, np.dtype(np.uint32): 5125}[array.dtype]
        accs.append({"bufferView": put(array.tobytes(), target), "componentType": code, "count": len(array), "type": kind, **more})
        return len(accs) - 1

    meshes = []
    for part, tris in pieces:
        used, index = np.unique(tris, return_inverse=True)
        p = pos[used].astype(np.float32)
        meshes.append({"name": part, "primitives": [{"attributes": {
            "POSITION": add(p, "VEC3", 34962, min=p.min(0).tolist(), max=p.max(0).tolist()),
            "NORMAL": add(normal[used].astype(np.float32), "VEC3", 34962),
            "TEXCOORD_0": add(uv[used], "VEC2", 34962)},
            "indices": add(index.reshape(-1).astype(np.uint16 if len(used) < 65536 else np.uint32), "SCALAR", 34963), "material": 0}]})
    image = put(jpg)
    out.extend(b"\0" * (-len(out) % 4))
    gltf = {"asset": {"version": "2.0", "generator": "make_weapons.py"}, "scene": 0,
            "scenes": [{"nodes": list(range(len(meshes)))}],
            "nodes": [{"name": m["name"], "mesh": i} for i, m in enumerate(meshes)], "meshes": meshes,
            "materials": [{"name": name, "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicFactor": 0, "roughnessFactor": 1}}],
            "textures": [{"source": 0}], "images": [{"name": "farbe", "mimeType": "image/jpeg", "bufferView": image}],
            "accessors": accs, "bufferViews": views, "buffers": [{"byteLength": len(out)}]}
    head = json.dumps(gltf, separators=(",", ":")).encode()
    head += b" " * (-len(head) % 4)
    target = OUT / (name + ".glb")
    target.write_bytes(struct.pack("<4sII", b"glTF", 2, 28 + len(head) + len(out)) + struct.pack("<I4s", len(head), b"JSON") + head
                       + struct.pack("<I4s", len(out), b"BIN\0") + out)
    return f"{name}: {len(faces)} Dreiecke, {target.stat().st_size // 1024} KB, von {pos.min(0).round(3)} bis {pos.max(0).round(3)}"


def main():
    source, only = Path(sys.argv[1]), sys.argv[2:]
    models = {k: v for k, v in MODELS.items() if not only or k in only}
    OUT.mkdir(parents=True, exist_ok=True)
    for name, conf in models.items():
        print(convert(name, conf, source))


main()
