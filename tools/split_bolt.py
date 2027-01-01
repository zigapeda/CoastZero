"""Macht den Kammerstängel am modernen Scharfschützengewehr zum eigenen Knoten `Verschluss`, damit gun_motion.gd ihn bewegen kann.

Einmal anwenden: python tools/split_bolt.py docs/waffen/neu/scharfschuetzengewehr.glb, danach tools/detail_weapons.py.
Das Modell hat keine Kammer, deshalb kommt ein Zylinder dazu; er steckt in Ruhe ganz im Gehäuse.
"""
import json
import struct
import sys
from pathlib import Path

import numpy as np

AXIS, RADIUS, FRONT, BACK = 0.0095, 0.0095, -0.03, 0.0485  # Höhe, Radius und Enden der Kammer
ARM = np.array([(0.012, -0.0085, 0.012), (0.056, 0.012, 0.032)])  # darin liegen Arm und Kugel des Kammerstängels

path = Path(sys.argv[1])
raw = path.read_bytes()
n = struct.unpack("<I", raw[12:16])[0]
head, body = json.loads(raw[20:20 + n]), bytearray(raw[28 + n:])
assert not any(x["name"] == "Verschluss" for x in head["nodes"]), "ist schon getrennt"


def read(index):
    a = head["accessors"][index]
    v = head["bufferViews"][a["bufferView"]]
    kind, wide = {5123: "<u2", 5125: "<u4", 5126: "<f4"}[a["componentType"]], {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[a["type"]]
    assert "byteStride" not in v
    return np.frombuffer(bytes(body), kind, a["count"] * wide, v.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, wide)


def store(values, wide):
    body.extend(b"\0" * (-len(body) % 4))
    data = values.astype("<u4" if wide == 1 else "<f4")
    head["bufferViews"].append({"buffer": 0, "byteOffset": len(body), "byteLength": data.nbytes, "target": 34963 if wide == 1 else 34962})
    body.extend(data.tobytes())
    entry = {"bufferView": len(head["bufferViews"]) - 1, "componentType": 5125 if wide == 1 else 5126, "count": len(data), "type": {1: "SCALAR", 2: "VEC2", 3: "VEC3"}[wide]}
    if wide == 3:
        entry.update(min=data.min(0).tolist(), max=data.max(0).tolist())
    head["accessors"].append(entry)
    return len(head["accessors"]) - 1


node = next(x for x in head["nodes"] if x["name"] == "Body")
part = head["meshes"][node["mesh"]]["primitives"][0]
place, normal, uv = (read(part["attributes"][k]) for k in ("POSITION", "NORMAL", "TEXCOORD_0"))
faces = read(part["indices"]).reshape(-1, 3).astype(int)
moves = ((place > ARM[0]) & (place < ARM[1])).all(1)[faces].all(1)
assert moves.sum() == 604, moves.sum()
used, arm = np.unique(faces[moves], return_inverse=True)
arm = arm.reshape(-1, 3)
steel = uv[faces[moves][0]].mean(0)  # eine Stelle im Stahl des Kammerstängels

ps, ns, fs, steps = [], [], [], 28
turn = np.arange(steps) * 2 * np.pi / steps
ring = np.stack((np.cos(turn), np.sin(turn), 0 * turn), 1)
for z in (FRONT, BACK):
    ps.append(ring * RADIUS + (0, AXIS, z))
    ns.append(ring)
ps += [ring * RADIUS + (0, AXIS, BACK), [(0, AXIS, BACK)]]
ns += [np.tile((0.0, 0.0, 1.0), (steps + 1, 1))]
for k in range(steps):
    m = (k + 1) % steps
    fs += [(k, m, steps + m), (k, steps + m, steps + k), (2 * steps + k, 2 * steps + m, 3 * steps)]
ps, ns = np.concatenate(ps), np.concatenate(ns)
mesh = {"name": "Verschluss", "primitives": [{"attributes": {
    "POSITION": store(np.concatenate((place[used], ps)), 3), "NORMAL": store(np.concatenate((normal[used], ns)), 3),
    "TEXCOORD_0": store(np.concatenate((uv[used], np.tile(steel, (len(ps), 1)))), 2)},
    "indices": store(np.concatenate((arm, np.array(fs) + len(used))).reshape(-1, 1), 1), "material": part["material"]}]}
part["indices"] = store(faces[~moves].reshape(-1, 1), 1)
head["meshes"].append(mesh)
head["nodes"].append({"mesh": len(head["meshes"]) - 1, "name": "Verschluss"})
head["scenes"][head.get("scene", 0)]["nodes"].append(len(head["nodes"]) - 1)
body.extend(b"\0" * (-len(body) % 4))
head["buffers"][0]["byteLength"] = len(body)
text = json.dumps(head, separators=(",", ":")).encode()
text += b" " * (-len(text) % 4)
path.write_bytes(struct.pack("<4sIIII", b"glTF", 2, 28 + len(text) + len(body), len(text), 0x4E4F534A) + text + struct.pack("<II", len(body), 0x004E4942) + body)
print("Verschluss:", moves.sum() + len(fs), "Dreiecke")
