"""Baut das Schweißgerät aus Klötzchen: blender -b --factory-startup -P tools/make_torch.py

Maße in Metern wie im Spiel: x rechts, y oben, Düse nach -z, Ursprung am Abzug.
Ergebnis: client/models/waffen/schweissgeraet.glb
"""
import random
from pathlib import Path

import bpy

OUT = Path(__file__).resolve().parent.parent / "client" / "models" / "waffen" / "schweissgeraet.glb"
COLORS = {"dark": (38, 40, 44), "olive": (84, 96, 52), "red": (168, 38, 30), "steel": (128, 134, 140),
          "brass": (186, 140, 58), "yellow": (222, 172, 36), "white": (214, 214, 204), "hot": (255, 150, 50)}
CELL, DOT, TEXEL = 16, 4, 0.008  # Farbfeld in Klötzchen, Bildpunkte je Klötzchen, Meter je Klötzchen
random.seed(7)

BOXES = []


def box(color, size, at):
    BOXES.append((color, size, at))


def rod(color, width, z0, z1, y, x=0.0):
    """Rundlicher Körper aus zwei gekreuzten Quadern."""
    for w, h in ((width, width * 0.7), (width * 0.7, width)):
        box(color, (w, h, abs(z1 - z0)), (x, y, (z0 + z1) / 2))


# Griff, nach unten hinten gestuft
for i in range(5):
    box("dark", (0.036, 0.03, 0.05), (0, -0.015 - i * 0.027, 0.012 + i * 0.009))
box("steel", (0.04, 0.012, 0.056), (0, -0.142, 0.052))
box("brass", (0.012, 0.03, 0.012), (0, -0.02, -0.032))
box("dark", (0.014, 0.008, 0.05), (0, -0.045, -0.036))
box("dark", (0.014, 0.05, 0.008), (0, -0.022, -0.062))
# Gehäuse
box("olive", (0.052, 0.056, 0.15), (0, 0.026, -0.025))
box("dark", (0.058, 0.044, 0.022), (0, 0.026, 0.056))
box("yellow", (0.055, 0.059, 0.016), (0, 0.026, -0.078))
box("steel", (0.044, 0.048, 0.024), (0, 0.026, -0.108))
for side in (-1, 1):
    box("dark", (0.006, 0.03, 0.05), (side * 0.028, 0.028, 0.012))
# Druckanzeige links
box("steel", (0.008, 0.034, 0.034), (-0.029, 0.03, -0.042))
box("white", (0.008, 0.024, 0.024), (-0.031, 0.03, -0.042))
box("red", (0.008, 0.012, 0.004), (-0.0325, 0.034, -0.042))
# Gasflasche oben
rod("red", 0.07, 0.07, -0.05, 0.096)
rod("red", 0.054, 0.084, 0.07, 0.096)
rod("white", 0.073, 0.02, 0.0, 0.096)
rod("red", 0.052, -0.05, -0.066, 0.096)
rod("brass", 0.026, -0.066, -0.092, 0.096)
box("dark", (0.044, 0.014, 0.014), (0, 0.118, -0.082))
box("dark", (0.014, 0.024, 0.014), (0, 0.108, -0.082))
for z in (0.045, -0.03):
    box("steel", (0.03, 0.02, 0.014), (0, 0.06, z))
# Schlauch von der Flasche zum Rohr
for y, z in ((0.096, -0.102), (0.086, -0.114), (0.07, -0.122), (0.054, -0.124)):
    box("dark", (0.016, 0.02, 0.018), (0, y, z))
# Rohr mit Kühlrippen und abgewinkelter Düse
rod("steel", 0.026, -0.12, -0.25, 0.026)
for z in (-0.145, -0.165, -0.185):
    rod("dark", 0.038, z, z - 0.009, 0.026)
rod("brass", 0.03, -0.236, -0.256, 0.024)
rod("brass", 0.025, -0.256, -0.276, 0.017)
rod("brass", 0.021, -0.274, -0.296, 0.008)
rod("steel", 0.016, -0.292, -0.312, 0.0)
rod("hot", 0.011, -0.312, -0.318, -0.003)

# Farbtafel: je Farbe ein Feld aus leicht verschieden hellen Klötzchen
names = list(COLORS)
width, height = CELL * DOT * len(names), CELL * DOT
pixels = [1.0] * (width * height * 4)
for n, name in enumerate(names):
    for cy in range(CELL):
        for cx in range(CELL):
            shade = random.choice((0.84, 0.92, 1.0, 1.0, 1.07)) if name != "hot" else 1.0
            rgb = [min(1.0, c / 255 * shade) for c in COLORS[name]]
            for py in range(DOT):
                for px in range(DOT):
                    k = ((cy * DOT + py) * width + (n * CELL + cx) * DOT + px) * 4
                    pixels[k:k + 3] = rgb
image = bpy.data.images.new("farbe", width, height)
image.pixels = pixels
image.pack()

verts, faces, uvs = [], [], []
SIDES = [((1, 0, 0), 2, 1), ((-1, 0, 0), 2, 1), ((0, 1, 0), 0, 2), ((0, -1, 0), 0, 2), ((0, 0, 1), 0, 1), ((0, 0, -1), 0, 1)]
for color, size, at in BOXES:
    for normal, u, v in SIDES:
        n = next(i for i in range(3) if normal[i])
        corner = []
        for su, sv in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            p = [0.0, 0.0, 0.0]
            p[n], p[u], p[v] = normal[n] * size[n] / 2, su * size[u] / 2, sv * size[v] / 2
            corner.append(tuple(p[i] + at[i] for i in range(3)))
        a, b, c = corner[0], corner[1], corner[2]
        e, f = [b[i] - a[i] for i in range(3)], [c[i] - a[i] for i in range(3)]
        cross = (e[1] * f[2] - e[2] * f[1], e[2] * f[0] - e[0] * f[2], e[0] * f[1] - e[1] * f[0])
        w, h = min(size[u] / TEXEL, CELL - 1), min(size[v] / TEXEL, CELL - 1)
        ou, ov = random.uniform(0.2, CELL - w - 0.2), random.uniform(0.2, CELL - h - 0.2)
        cell = names.index(color) * CELL
        uv = [((cell + ou + s * w) / (CELL * len(names)), (ov + t * h) / CELL) for s, t in ((0, 0), (1, 0), (1, 1), (0, 1))]
        if sum(cross[i] * normal[i] for i in range(3)) < 0:
            corner.reverse()
            uv.reverse()
        faces.append(tuple(range(len(verts), len(verts) + 4)))
        verts += [(x, -z, y) for x, y, z in corner]  # Blender: z ist oben
        uvs += uv

for o in list(bpy.data.objects):
    bpy.data.objects.remove(o)
mesh = bpy.data.meshes.new("Body")
mesh.from_pydata(verts, [], faces)
layer = mesh.uv_layers.new(name="UVMap")
for loop in mesh.loops:
    layer.data[loop.index].uv = uvs[loop.vertex_index]
material = bpy.data.materials.new("schweissgeraet")
material.use_nodes = True
tree = material.node_tree
shader = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
shader.inputs["Roughness"].default_value = 1.0
texture = tree.nodes.new("ShaderNodeTexImage")
texture.image = image
tree.links.new(texture.outputs["Color"], shader.inputs["Base Color"])
mesh.materials.append(material)
bpy.context.scene.collection.objects.link(bpy.data.objects.new("Body", mesh))
bpy.ops.export_scene.gltf(filepath=str(OUT), export_format="GLB", export_yup=True, export_animations=False)
print("Schweißgerät:", len(faces) * 2, "Dreiecke,", OUT.stat().st_size // 1024, "KB")
