"""Baukasten für die Fahrzeugmodelle in Blender. Aufruf eines Modells:

blender -b --factory-startup -P tools/blender/NAME.py -- client/models/fahrzeuge [ORDNER_FÜR_BLEND]

Alle Maße in Spielkoordinaten: x rechts, y hoch, vorn ist -z. Farben heißen wie in Models.COLORS; Farbton und
Texturschicht (Surfaces.LAYERS) landen in Vertexfarbe und UV.x, so zeichnet Surfaces.fine() das Modell wie alle anderen.
Jedes Teil ist ein geschlossener Körper, denn gezeichnet wird nur die Vorderseite.
"""
import bpy, bmesh, math, os, re, sys
from mathutils import Matrix, Vector as V

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ARGS = sys.argv[sys.argv.index('--') + 1:]
pi, sin, cos, tau = math.pi, math.sin, math.cos, math.tau


def _palette():
    models = open(ROOT + '/client/scripts/models.gd', encoding='utf8').read()
    surfaces = open(ROOT + '/client/scripts/surfaces.gd', encoding='utf8').read()
    colors = {n: [int(h[i:i+2], 16) / 255 for i in (0, 2, 4)] for n, h in re.findall(r'"(\w+)": Color\("([0-9a-f]{6})"\)', models)}
    order = [x.strip() for x in re.search(r'enum \{(.*?)\}', surfaces, re.S).group(1).split(',')]
    block = re.search(r'const LAYERS := \{(.*?)\n\}', surfaces, re.S).group(1)
    layers = {n: order.index(k) for n, k in re.findall(r'"(\w+)": ([A-Z_]+)', block)}
    return colors, layers


COLORS, LAYERS = _palette()
_parts = {}
_nodes = {}
_here = None


def G(p):
    return V((p[0], -p[2], p[1]))


def lerp(a, b, t):
    return a + (b - a) * t


def clear():
    global _here
    bpy.ops.wm.read_factory_settings(use_empty=True)
    _parts.clear()
    _nodes.clear()
    _here = None


def node(name, at=(0, 0, 0), parent=None, yaw=0.):
    """Knoten, an dem bewegliche Teile hängen; alles Folgende gehört zu ihm (siehe use)."""
    o = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(o)
    o.location = G(at)
    o.rotation_euler.z = yaw
    if parent:
        o.parent = _nodes[parent]
    _nodes[name] = o
    _parts[name] = []
    use(name)


def use(name):
    global _here
    _here = name


def add(verts, faces, color, picks=None, angle=38):
    """Geschlossener Körper. `picks`: je Fläche ein Index in die Liste `color`."""
    colors = [color] if isinstance(color, str) else color
    bm = bmesh.new()
    tag = bm.faces.layers.int.new('c')
    vs = [bm.verts.new(G(p)) for p in verts]
    for n, f in enumerate(faces):
        try:
            face = bm.faces.new([vs[i] for i in f])
            face[tag] = picks[n] if picks else 0
        except ValueError:
            pass
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-6)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = True
    for e in bm.edges:
        e.smooth = not (len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(angle))
    me = bpy.data.meshes.new('part')
    names = [colors[f[tag]] for f in bm.faces]
    bm.to_mesh(me)
    bm.free()
    col = me.color_attributes.new('Col', 'FLOAT_COLOR', 'CORNER')
    uv = me.uv_layers.new(name='UV')
    for p, n in zip(me.polygons, names):
        for i in p.loop_indices:
            col.data[i].color = (*COLORS[n], 1)
            uv.data[i].uv = (LAYERS.get(n, -1), 0)
    _parts[_here].append(me)


def grid(rows, color, pick=None, ring=True, caps=True, angle=38):
    """Haut über Ringe gleicher Punktzahl, an beiden Enden geschlossen."""
    n = len(rows[0])
    vs = [p for r in rows for p in r]
    fs, ix = [], []
    for i in range(len(rows) - 1):
        for j in range(n if ring else n - 1):
            k = (j + 1) % n
            fs.append((i*n+j, i*n+k, (i+1)*n+k, (i+1)*n+j))
            ix.append(pick(i, j) if pick else 0)
    if caps:
        fs += [tuple(range(n)), tuple((len(rows)-1)*n + j for j in range(n))]
        ix += [0, 0]
    add(vs, fs, color, ix, angle)


def frame(d):
    d = V(d).normalized()
    u = d.cross(V((0, 1, 0)) if abs(d.y) < .9 else V((1, 0, 0))).normalized()
    return d, u, d.cross(u)


def lathe(at, axis, prof, color, n=32, angle=38, hollow=False):
    """Drehkörper: `prof` aus (Weg entlang der Achse, Radius); offene Enden werden zur Achse hin geschlossen,
    mit `hollow` stattdessen miteinander verbunden (Reifen, Rohrstück)."""
    d, u, w = frame(axis)
    at = V(at)
    prof = list(prof)
    if hollow:
        prof.append(prof[0])
    else:
        if prof[0][1] > 0: prof.insert(0, (prof[0][0], 0))
        if prof[-1][1] > 0: prof.append((prof[-1][0], 0))
    grid([[at + d*a + (u*cos(tau*k/n) + w*sin(tau*k/n)) * r for k in range(n)] for a, r in prof], color, caps=False, angle=angle)


def cyl(at, axis, r, h, color, n=24, bevel=.0):
    """Zylinder, `at` ist die Mitte."""
    b = min(bevel, h * .4, r * .4)
    lathe(at, axis, [(-h/2, r-b), (-h/2+b, r), (h/2-b, r), (h/2, r-b)] if b else [(-h/2, r), (h/2, r)], color, n)


def ring(at, axis, r, thick, color, n=32, m=8):
    """Torus."""
    d, u, w = frame(axis)
    at = V(at)
    rows = []
    for k in range(n + 1):
        o = u*cos(tau*k/n) + w*sin(tau*k/n)
        rows.append([at + o*(r + cos(tau*j/m)*thick) + d*sin(tau*j/m)*thick for j in range(m)])
    grid(rows, color, caps=False)


def tube(pts, r, color, n=10):
    """Rundstab entlang einer Linie; `r` fest oder je Punkt."""
    pts = [V(p) for p in pts]
    rs = r if isinstance(r, (list, tuple)) else [r] * len(pts)
    rows, u = [], None
    for i, p in enumerate(pts):
        d = (pts[min(i+1, len(pts)-1)] - pts[max(i-1, 0)]).normalized()
        if u is None:
            _, u, w = frame(d)
        u = (u - d*u.dot(d)).normalized()
        w = d.cross(u)
        rows.append([p + (u*cos(tau*k/n) + w*sin(tau*k/n))*rs[i] for k in range(n)])
    grid(rows, color)


def turn(rot):
    """Drehung wie Node3D.rotation in Godot (Reihenfolge YXZ)."""
    return Matrix.Rotation(rot[1], 3, 'Y') @ Matrix.Rotation(rot[0], 3, 'X') @ Matrix.Rotation(rot[2], 3, 'Z')


def box(size, at, color, rot=(0, 0, 0), bevel=.012, taper=1.0):
    """Quader mit gebrochenen Kanten; `taper` verjüngt ihn nach oben."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1)
    for v in bm.verts:
        k = taper if v.co.y > 0 else 1
        v.co = V((v.co.x*size[0]*k, v.co.y*size[1], v.co.z*size[2]*k))
    b = min(bevel, min(size) * .35)
    if b > 0:
        bmesh.ops.bevel(bm, geom=bm.edges, offset=b, segments=2, profile=.5, affect='EDGES', clamp_overlap=True)
    m = turn(rot)
    bm.verts.index_update()
    vs = [m @ v.co + V(at) for v in bm.verts]
    fs = [[v.index for v in f.verts] for f in bm.faces]
    bm.free()
    add(vs, fs, color, angle=50)


def plate(outline, thick, color, at=(0, 0, 0), rot=(0, 0, 0)):
    """Blech mit beliebigem Umriss in der xy-Ebene, Dicke entlang z."""
    m = turn(rot)
    n = len(outline)
    vs = [m @ V((x, y, z)) + V(at) for z in (-thick/2, thick/2) for x, y in outline]
    add(vs, [tuple(range(n)), tuple(range(n, 2*n))] + [(i, (i+1) % n, n+(i+1) % n, n+i) for i in range(n)], color)


def bolt(at, axis, r=.022, h=.018, color='iron'):
    lathe(at, axis, [(0, r), (h, r), (h, 0)], color, 6)


def soft(keys, steps):
    """Weicher Verlauf durch Stützstellen, erste Spalte ist die Laufrichtung."""
    out = []
    for i in range(len(keys) - 1):
        a, b = keys[i], keys[i+1]
        p, q = keys[max(i-1, 0)], keys[min(i+2, len(keys)-1)]
        for s in range(steps):
            t = s / steps
            out.append([lerp(a[0], b[0], t)] + [.5*(2*a[c] + (b[c]-p[c])*t + (2*p[c]-5*a[c]+4*b[c]-q[c])*t*t + (3*a[c]-p[c]-3*b[c]+q[c])*t**3) for c in range(1, len(a))])
    return out + [list(keys[-1])]


def _round(a, power):
    s, c = sin(a), cos(a)
    return math.copysign(abs(s)**(2/power), s), math.copysign(abs(c)**(2/power), c)


def hull(keys, power, color, x=0., n=48, steps=5):
    """Gerundeter Kasten entlang z aus [z, halbe Breite, unten, oben]."""
    grid([[(x + p[0]*w, (lo+hi)/2 + p[1]*(hi-lo)/2, z) for p in (_round(tau*i/n, power) for i in range(n))] for z, w, lo, hi in soft(keys, steps)], color)


def dome(keys, power, color, at=(0, 0, 0), n=48, steps=5):
    """Gegossene Haube aus [y, halbe Breite, nach vorn, nach hinten]."""
    grid([[(at[0] + p[0]*w, at[1] + y, at[2] + p[1]*(back if p[1] > 0 else front)) for p in (_round(tau*i/n, power) for i in range(n))] for y, w, front, back in soft(keys, steps)], color)


def ball(size, at, color, n=28, m=14):
    lathe_rows = []
    for j in range(m + 1):
        b = pi*j/m - pi/2
        lathe_rows.append([(at[0] + sin(tau*i/n)*cos(b)*size[0]/2, at[1] + sin(b)*size[1]/2, at[2] + cos(tau*i/n)*cos(b)*size[2]/2) for i in range(n)])
    grid(lathe_rows, color, caps=False)


def save(name):
    """Fasst die Teile je Knoten zu einem Netz zusammen und schreibt NAME.glb."""
    total = {}
    for key, meshes in _parts.items():
        if not meshes:
            continue
        objs = []
        for me in meshes:
            o = bpy.data.objects.new('t', me)
            bpy.context.collection.objects.link(o)
            objs.append(o)
        bpy.ops.object.select_all(action='DESELECT')
        for o in objs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]
        if len(objs) > 1:
            bpy.ops.object.join()
        j = bpy.context.object
        j.name = j.data.name = key + 'Mesh'
        w = j.modifiers.new('n', 'WEIGHTED_NORMAL')
        w.keep_sharp = True
        j.parent = _nodes[key]
        mat = bpy.data.materials.new('fine')
        j.data.materials.clear()
        j.data.materials.append(mat)
        total[key] = sum(len(p.vertices) - 2 for p in j.data.polygons)
    print('DREIECKE', name, sum(total.values()), total)
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.export_scene.gltf(filepath=f'{ARGS[0]}/{name}.glb', export_format='GLB', use_selection=True, export_apply=True,
                              export_vertex_color='ACTIVE', export_materials='EXPORT')
    if len(ARGS) > 1:
        bpy.ops.wm.save_as_mainfile(filepath=f'{ARGS[1]}/{name}.blend')
