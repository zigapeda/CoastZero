"""Waffen nach Vorbildern aus dem Zweiten Weltkrieg und dem Vietnamkrieg. Aufruf:

blender -b --factory-startup --python-exit-code 1 -P tools/blender/waffen.py -- docs/waffen/historisch [ORDNER_FÜR_BLEND]
python tools/detail_weapons.py

Maße und Befestigungspunkte wie in docs/waffen/neu/LIESMICH.md: Ursprung am Abzug, Lauf nach -z, Visierlinie auf 0,096.
Die Farben hier sind glatt; detail_weapons.py erkennt daran das Material und malt Maserung, Kratzer und Kanten.
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
from kit import *
import kit

SIGHT = .096
SIZE = 1024  # Kantenlänge der Vorlagentextur
COLORS.update({n: [c / 255 for c in rgb] for n, rgb in {
    'holz': (106, 70, 41), 'stahl': (67, 68, 71), 'grau': (93, 94, 94), 'kunst': (38, 39, 41), 'blank': (112, 114, 118), 'schwarz': (20, 20, 22),
    'bakelit': (53, 45, 43), 'oliv': (84, 90, 52), 'messing': (196, 146, 62), 'kupfer': (178, 106, 62), 'korn': (226, 120, 40), 'glas': (70, 130, 190),
    'gelb': (214, 170, 50), 'feldgruen': (60, 64, 40), 'punkt': (255, 40, 30), 'licht': (250, 244, 214)}.items()})


def rounded(points, steps=5):
    """Umriss aus (z, y) oder (z, y, Radius der Ecke)."""
    out = []
    for i, p in enumerate(points):
        at = V((p[0], p[1]))
        if len(p) < 3:
            out.append(at)
            continue
        a, b = V(points[i-1][:2]) - at, V(points[(i+1) % len(points)][:2]) - at
        r = min(p[2], a.length * .48, b.length * .48)
        a, b = at + a.normalized()*r, at + b.normalized()*r
        for k in range(steps + 1):
            t = k / steps
            out.append(a*(1-t)**2 + at*2*t*(1-t) + b*t*t)
    return out


def side(points, width, color, x=0., bevel=.0015, angle=40):
    """Körper mit diesem Umriss in der Seitenansicht, `width` breit."""
    line = rounded(points)
    bm = bmesh.new()
    face = bm.faces.new([bm.verts.new((x - width/2, p.y, p.x)) for p in line])
    top = bmesh.ops.extrude_face_region(bm, geom=[face])
    bmesh.ops.translate(bm, verts=[v for v in top['geom'] if isinstance(v, bmesh.types.BMVert)], vec=(width, 0, 0))
    bm.normal_update()
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if bevel:
        rim = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0) > .5]
        bmesh.ops.bevel(bm, geom=rim, offset=bevel, segments=2, profile=.5, affect='EDGES', clamp_overlap=True)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
    bm.verts.index_update()
    vs, fs = [v.co.copy() for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces]
    bm.free()
    add(vs, fs, color, angle=angle)


def strip(points, width, thick, color, x=0.):
    """Blechstreifen entlang einer Linie in der Seitenansicht, etwa ein Abzugsbügel."""
    line = [V(p) for p in points]
    rows = []
    for i, p in enumerate(line):
        d = (line[min(i+1, len(line)-1)] - line[max(i-1, 0)]).normalized()
        n = V((-d.y, d.x)) * thick/2
        rows.append([(x+s*width/2, p.y+t*n.y, p.x+t*n.x) for s, t in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
    grid(rows, color, angle=30)


def bow(points, steps=8):
    """Weiche Linie durch die Punkte."""
    return [(p[1], p[2]) for p in soft([(i, *p) for i, p in enumerate(points)], steps)]


def pipe(z0, z1, y, r, color, n=28, x=0., bevel=.0012, inner=0.):
    """Rohr längs der Waffe; `inner` bohrt das vordere Ende (z0) auf."""
    prof = [(z0, r-bevel), (z0+bevel, r), (z1-bevel, r), (z1, r-bevel)]
    if inner:
        prof = [(z0+.02, 0), (z0+.02, inner), (z0, inner)] + prof
    lathe((x, y, 0), (0, 0, 1), prof, color, n)
    if inner:
        cyl((x, y, z0+.0195), (0, 0, 1), inner*.97, .002, 'schwarz', n)


def turned(y, prof, color, n=28, x=0.):
    lathe((x, y, 0), (0, 0, 1), prof, color, n)


def screw(x, y, z, r=.0035, color='blank'):
    """Schlitzschraube auf einer Seitenfläche, Kopf nach außen."""
    s = 1 if x > 0 else -1
    cyl((x, y, z), (1, 0, 0), r, .002, color, 16, .0005)
    box((.0006, r*1.5, r*.3), (x+s*.001, y, z), 'schwarz', (.5, 0, 0), 0)


def grooves(x, y, z0, z1, count, high, color='schwarz', deep=.0006):
    """Dunkle Rillen quer zur Waffe auf einer Seitenfläche."""
    for i in range(count):
        box((deep, high, (z1-z0)/count*.4), (x, y, lerp(z0, z1, (i+.5)/count)), color, bevel=0)


def post(z, foot, width=.0022, wing=.011, color='stahl', hood=True):
    """Korn auf einem Sockel, oben auf der Visierlinie, mit Ring oder Backen als Schutz."""
    side([(z-.011, foot), (z+.011, foot), (z+.006, SIGHT-.016), (z-.006, SIGHT-.016)], .009, color)
    box((width, .018, .003), (0, SIGHT-.009, z), color, bevel=.0003)
    box((width*1.05, .003, .0032), (0, SIGHT-.0015, z), 'korn', bevel=.0002)
    if hood:
        hoop(SIGHT-.003, z-.011, z+.011, wing, color)


def hoop(y, z0, z1, r, color, thick=.0016, n=32):
    """Offener Ring längs der Waffe."""
    lathe((0, y, 0), (0, 0, 1), [(z0, r), (z1, r), (z1, r-thick), (z0, r-thick)], color, n, hollow=True)


def notch(z, foot, gap=.0045, wide=.02, color='stahl'):
    """Kimme: Platte mit Ausschnitt, in dem das Korn steht."""
    for s in (-1, 1):
        w = (wide-gap)/2
        box((w, SIGHT+.001-foot, .004), (s*(gap+w)/2, (SIGHT+.001+foot)/2, z), color, bevel=.0006)
    box((gap+.002, SIGHT-.006-foot, .0038), (0, (SIGHT-.006+foot)/2, z), color, bevel=0)


def scope(z0, z1, r, front, back, feet, foot):
    """Zielfernrohr auf der Visierlinie."""
    turned(SIGHT, [(z0+.006, 0), (z0+.006, front-.003), (z0, front-.002), (z0, front), (z0+.045, front), (z0+.062, r), (z1-.056, r),
                   (z1-.044, back), (z1, back), (z1, back-.002), (z1-.006, back-.003), (z1-.006, 0)], 'stahl', 36)
    cyl((0, SIGHT, z0+.0055), (0, 0, 1), front-.003, .002, 'glas', 32)
    cyl((0, SIGHT, z1-.0055), (0, 0, 1), back-.003, .002, 'glas', 32)
    for z in (z0+.004, z0+.042):
        ring((0, SIGHT, z), (0, 0, 1), front, .0011, 'blank', 36)
    for i in range(5):
        ring((0, SIGHT, z1-.014-i*.004), (0, 0, 1), back, .0009, 'schwarz', 36)
    mid = (z0+z1)/2
    cyl((0, SIGHT+r+.005, mid), (0, 1, 0), .0085, .014, 'stahl', 24, .001)
    for i in range(12):
        a = tau*i/12
        box((.0012, .006, .0012), (cos(a)*.0085, SIGHT+r+.008, mid+sin(a)*.0085), 'schwarz', (0, -a, 0), 0)
    cyl((0, SIGHT+r+.0125, mid), (0, 1, 0), .006, .002, 'blank', 24, .0005)
    for z in feet:
        turned(SIGHT, [(z-.007, r+.003), (z+.007, r+.003), (z+.007, r-.001), (z-.007, r-.001), (z-.007, r+.003)], 'stahl', 32)
        side([(z-.007, SIGHT-r), (z+.007, SIGHT-r), (z+.009, foot), (z-.009, foot)], .013, 'stahl')
        for s in (-1, 1):
            screw(s*(r+.003), SIGHT, z, .003)


def rail(z0, z1, low, half=.0105):
    """Montagefuß, auf dem Visiere bei y = 0,052 sitzen."""
    side([(z0, .0465), (z1, .0465), (z1, .052), (z0, .052)], half*2, 'stahl', bevel=.001)
    for z in (lerp(z0, z1, .16), lerp(z0, z1, .84)):
        side([(z-.011, low), (z+.011, low), (z+.008, .047), (z-.008, .047)], .014, 'stahl')
        screw(half, .0492, z, .0024)


def guard(points, width=.011):
    strip(bow(points), width, .0024, 'stahl')


def trigger(top=-.03, low=-.058, color='blank'):
    strip(bow([(.004, top), (.0, lerp(top, low, .5)), (-.006, low)]), .006, .0035, color)


def point(name, at):
    o = bpy.data.objects.new(name, None)
    o.location = G(at)
    bpy.context.collection.objects.link(o)


def start():
    clear()
    COLORS_BY.clear()
    node('Body')


COLORS_BY = {}
# Bewegliche Teile sind eigene Knoten: Verschluss (Spanngriff, Kammer oder Schlitten) und Magazin_Standard, siehe client/scripts/gun_motion.gd.


def finish(name):
    """Alle Knoten teilen sich eine Textur: gemeinsam abwickeln, Farben eintragen, wieder trennen."""
    keys = [k for k, parts in kit._parts.items() if parts]
    objs, tone = [], []
    for n, key in enumerate(keys):
        for me in kit._parts[key]:
            tag = me.attributes.new('teil', 'INT', 'FACE')
            for v in tag.data:
                v.value = n
            o = bpy.data.objects.new('t', me)
            bpy.context.collection.objects.link(o)
            objs.append(o)
    for o in list(kit._nodes.values()):
        bpy.data.objects.remove(o)
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    all_ = bpy.context.object
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.mesh.quads_convert_to_tris()
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=.0015, area_weight=0, correct_aspect=True, scale_to_bounds=False)
    bpy.ops.object.mode_set(mode='OBJECT')
    me = all_.data
    image = paint(me)
    me.color_attributes.remove(me.color_attributes['Col'])
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    shader = next(n for n in mat.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
    shader.inputs['Roughness'].default_value = .62
    shader.inputs['Metallic'].default_value = 0
    tex = mat.node_tree.nodes.new('ShaderNodeTexImage')
    tex.image = image
    mat.node_tree.links.new(tex.outputs['Color'], shader.inputs['Base Color'])
    me.materials.clear()
    me.materials.append(mat)
    total = {}
    for n, key in enumerate(keys):
        o = bpy.data.objects.new(key, me.copy())
        o.data.name = key
        bpy.context.collection.objects.link(o)
        bm = bmesh.new()
        bm.from_mesh(o.data)
        tag = bm.faces.layers.int['teil']
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f[tag] != n], context='FACES')
        bm.to_mesh(o.data)
        bm.free()
        w = o.modifiers.new('n', 'WEIGHTED_NORMAL')
        w.keep_sharp = True
        total[key] = len(o.data.polygons)
    bpy.data.objects.remove(all_)
    print('DREIECKE', name, sum(total.values()), total)
    os.makedirs(os.path.dirname(f'{ARGS[0]}/{name}'), exist_ok=True)
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.export_scene.gltf(filepath=f'{ARGS[0]}/{name}.glb', export_format='GLB', use_selection=True, export_apply=True, export_image_format='AUTO')
    if len(ARGS) > 1:
        bpy.ops.wm.save_as_mainfile(filepath=f'{ARGS[1]}/{os.path.basename(name)}.blend')


def paint(me):
    """Trägt die Farbe jeder Fläche in die Textur ein, mit Rand gegen Nähte."""
    col = np.zeros((SIZE, SIZE, 3), np.float32)
    hit = np.zeros((SIZE, SIZE), bool)
    uv, tint = me.uv_layers['UV'].data, me.color_attributes['Col'].data
    for p in me.polygons:
        a, b, c = (np.array(uv[i].uv) * SIZE - .5 for i in p.loop_indices)
        x0, y0 = np.maximum(np.floor(np.minimum(np.minimum(a, b), c)).astype(int), 0)
        x1, y1 = np.minimum(np.ceil(np.maximum(np.maximum(a, b), c)).astype(int), SIZE-1)
        area = (b[0]-a[0])*(c[1]-a[1]) - (b[1]-a[1])*(c[0]-a[0])
        if abs(area) < 1e-9 or x1 < x0 or y1 < y0:
            continue
        y, x = np.mgrid[y0:y1+1, x0:x1+1]
        v = ((x-a[0])*(c[1]-a[1]) - (y-a[1])*(c[0]-a[0])) / area
        u = ((b[0]-a[0])*(y-a[1]) - (b[1]-a[1])*(x-a[0])) / area
        inside = (u > -.02) & (v > -.02) & (u+v < 1.02)
        col[y[inside], x[inside]] = tint[p.loop_indices[0]].color[:3]
        hit[y[inside], x[inside]] = True
    for _ in range(4):
        for axis, step in ((0, 1), (0, -1), (1, 1), (1, -1)):
            near, there = np.roll(col, step, axis), np.roll(hit, step, axis)
            fill = there & ~hit
            col[fill] = near[fill]
            hit |= fill
    print('TEXTUR belegt %.0f %%' % (hit.mean() * 100))
    image = bpy.data.images.new('farbe', SIZE, SIZE)
    image.pixels.foreach_set(np.concatenate((col, np.ones((SIZE, SIZE, 1), np.float32)), 2).ravel())
    image.pack()
    return image


# ---------------------------------------------------------------- Sturmgewehr: StG 44
def sturmgewehr_stg44():
    start()
    bore = -.024
    pipe(-.5, -.12, bore, .0088, 'stahl', inner=.004)
    turned(bore, [(-.462, .0088), (-.462, .0125), (-.425, .0125), (-.42, .0088)], 'stahl')
    # Gasblock mit Gasrohr über dem Lauf
    side([(-.455, bore-.004), (-.418, bore-.004), (-.418, .022, .006), (-.455, .022, .01)], .019, 'stahl')
    turned(.012, [(-.474, .004), (-.472, .0075), (-.456, .0085), (-.44, .0112), (-.42, .0112), (-.31, .0112)], 'stahl')
    # Handschutz aus Blech mit Lüftungslöchern
    hull([[-.345, .0175, -.044, .026], [-.335, .0215, -.049, .03], [-.24, .0225, -.05, .031], [-.135, .0225, -.05, .031], [-.125, .021, -.048, .03]], 3.4, 'stahl', steps=4)
    for s in (-1, 1):
        for i in range(5):
            cyl((s*.0222, .009, -.315+i*.038), (1, 0, 0), .0052, .0018, 'schwarz', 18)
            ring((s*.0224, .009, -.315+i*.038), (1, 0, 0), .0056, .0008, 'stahl', 18, 6)
        box((.003, .008, .17), (s*.0222, -.024, -.235), 'stahl', bevel=.0014)
    # Gehäuse: oben rund, mit eingeprägten Sicken
    hull([[-.128, .0195, -.044, .042], [-.122, .0215, -.046, .045], [.07, .0215, -.046, .045], [.092, .02, -.044, .042], [.1, .018, -.04, .036]], 3.6, 'stahl', steps=3)
    for s in (-1, 1):
        side([(-.112, .012, .004), (-.03, .012, .004), (-.022, .02, .004), (-.03, .028, .004), (-.112, .028, .004)], .003, 'stahl', s*.0212, .0012)
        side([(.02, -.008, .004), (.08, -.008, .004), (.08, .024, .004), (.03, .024, .004)], .003, 'stahl', s*.0212, .0012)
        for z, y in ((-.05, -.036), (.012, -.036), (.062, -.036), (.086, .0)):
            screw(s*.0218, y, z, .0042)
    box((.002, .019, .052), (.0212, .012, -.055), 'schwarz', bevel=.0005)          # Auswurf
    box((.004, .024, .056), (.0222, -.003, -.055), 'stahl', (0, 0, -.5), .001)     # Staubdeckel
    box((.0015, .005, .09), (-.0212, .02, -.04), 'schwarz', bevel=0)               # Schlitz des Spanngriffs
    node('Verschluss')
    cyl((-.032, .02, -.075), (1, 0, 0), .0055, .024, 'blank', 20, .0012)
    use('Body')
    # Magazinschacht und Griffstück
    side([(-.132, -.04), (-.044, -.04), (-.042, -.074, .003), (-.128, -.08, .004)], .033, 'stahl')
    side([(-.126, -.07), (-.046, -.066), (-.046, -.074), (-.126, -.079)], .036, 'stahl', bevel=.001)
    side([(-.05, -.036), (.086, -.036), (.082, -.056, .008), (-.046, -.06, .004)], .029, 'stahl')
    guard([(-.044, -.058), (-.042, -.084), (-.02, -.093), (.008, -.092), (.022, -.078), (.026, -.058)])
    trigger(-.054, -.082)
    box((.004, .006, .018), (-.0158, -.047, .034), 'blank', (.5, 0, 0), .001)      # Sicherung
    cyl((.0155, -.047, .046), (1, 0, 0), .005, .005, 'blank', 18, .001)
    side([(.022, -.052), (.066, -.052), (.088, -.14, .008), (.046, -.15, .008)], .019, 'stahl')
    for s in (-1, 1):
        side([(.028, -.06, .006), (.062, -.06, .006), (.082, -.137, .008), (.05, -.144, .008)], .008, 'holz', s*.0118, .003)
        screw(s*.0158, -.1, .056, .004)
        for i in range(6):
            box((.0008, .002, .026), (s*.0158, -.074-i*.011, .048+i*.0026), 'schwarz', (-.25, 0, 0), 0)
    # Schaft aus Holz mit Stahlkappe
    hull([[.092, .0165, -.036, .03], [.12, .0175, -.042, .03], [.2, .0185, -.066, .026], [.29, .0195, -.096, .022], [.326, .0195, -.106, .02]], 3., 'holz', steps=6)
    side([(.324, -.108, .008), (.334, -.104, .01), (.334, .016, .01), (.324, .022, .008)], .038, 'stahl', bevel=.002)
    side([(.086, -.04), (.104, -.04), (.104, .034), (.086, .038)], .037, 'stahl', bevel=.002)
    cyl((0, -.072, .255), (1, 0, 0), .009, .0385, 'stahl', 24, .001)
    cyl((0, -.072, .255), (1, 0, 0), .0055, .0392, 'schwarz', 20)
    for s in (-1, 1):
        screw(s*.0178, -.004, .125, .004)
    rail(-.125, -.035, .04)

    node('Magazin_Standard')
    rows = []
    for i in range(13):
        t = i/12
        a = t*.46
        c = V((-.086 + .0 - (1-cos(a))*.38, -.05 - sin(a)*.38))
        d, f = V((-sin(a), -cos(a))), V((-cos(a), sin(a)))
        rows.append([(x, c.y+f.y*k, c.x+f.x*k) for x, k in ((-.012, -.031), (.012, -.031), (.0135, -.027), (.0135, .027), (.012, .031), (-.012, .031), (-.0135, .027), (-.0135, -.027))])
    grid(rows, 'stahl', angle=30)
    last = rows[-1]
    mid = sum((V(p) for p in last), V((0, 0, 0))) / 8
    box((.031, .007, .068), mid, 'stahl', (.46, 0, 0), .0015)
    for s in (-1, 1):
        for k in (-.012, .012):
            tube([(s*.0132, lerp(r[3][1], r[4][1], 0) + (r[2][1]-r[3][1])*(.5+k*9), lerp(r[2][2], r[3][2], .5-k*9)) for r in rows[1:-1]], .0016, 'stahl', 8)
    node('Muendung_Standard')
    turned(bore, [(-.53, .0045), (-.53, .009), (-.528, .0102), (-.505, .0102), (-.5, .0092)], 'blank')
    cyl((0, bore, -.5302), (0, 0, 1), .0044, .001, 'schwarz', 20)
    grooves(.0101, bore, -.524, -.508, 4, .008)
    grooves(-.0101, bore, -.524, -.508, 4, .008)
    node('Unterlauf_Standard')
    strip(bow([(-.338, -.046), (-.34, -.062), (-.33, -.068), (-.32, -.062), (-.322, -.046)]), .004, .003, 'blank')
    node('Visier_Standard')
    post(-.437, .02, wing=.0105)
    side([(-.112, .05), (-.02, .05), (-.018, .068, .004), (-.03, .08, .004), (-.1, .066, .01)], .017, 'stahl')
    side([(-.1, .07), (-.028, .084), (-.028, .088), (-.1, .0745)], .011, 'blank', bevel=.0008)
    box((.02, .006, .009), (0, .081, -.05), 'stahl', (.19, 0, 0), .0015)
    notch(-.027, .078, .0062, .021)
    for n, at in (('Magazin', (0, -.05, -.086)), ('Muendung', (0, bore, -.5)), ('Seite', (-.026, -.016, -.32)), ('Unterlauf', (0, -.054, -.28)), ('Visier', (0, .052, -.08))):
        point('Punkt_' + n, at)
    finish('sturmgewehr_stg44')


# ---------------------------------------------------------------- Scharfschützengewehr: Karabiner 98k
def scharfschuetzengewehr_k98():
    start()
    turned(0, [(-.88, .0078), (-.5, .0092), (-.24, .0115), (-.2, .0155), (-.185, .016)], 'stahl')
    # Schaft aus einem Stück Nussbaum
    hull([[-.655, .0135, -.021, .006], [-.62, .0155, -.025, .008], [-.45, .018, -.031, .01], [-.3, .0205, -.037, .012], [-.2, .0225, -.044, .013],
          [-.06, .0225, -.047, .013], [-.005, .0205, -.045, .006], [.035, .0175, -.052, -.004], [.065, .017, -.066, -.008], [.1, .018, -.08, -.006],
          [.16, .02, -.097, -.002], [.23, .0215, -.118, -.006], [.268, .0215, -.13, -.01]], 2.7, 'holz', steps=5)
    hull([[-.495, .0125, -.002, .0165], [-.48, .014, -.002, .019], [-.34, .016, -.002, .021], [-.225, .0178, -.002, .024], [-.212, .0165, -.002, .022]], 2.4, 'holz', steps=4)
    side([(.266, -.134, .01), (.277, -.128, .012), (.277, -.014, .01), (.266, -.007, .006)], .043, 'stahl', bevel=.0025)
    # Ringe und Kappe
    for z, w, lo, hi in ((-.5, .0188, -.0325, .0185), (-.635, .0166, -.0265, .0125)):
        hull([[z-.007, w, lo, hi], [z+.007, w+.0004, lo-.0004, hi+.0004]], 2.7, 'stahl', steps=1)
    hull([[-.668, .0125, -.0205, .0095], [-.662, .0148, -.0235, .0105], [-.645, .0155, -.0245, .0115]], 2.7, 'stahl', steps=2)
    side([(-.68, -.022), (-.645, -.022), (-.645, -.031), (-.68, -.03)], .009, 'stahl')
    for z in (-.5, -.635):
        screw(.0192 if z > -.6 else .017, -.006, z, .003)
    # Hülse, Kammer und Kammerstängel
    turned(.006, [(-.2, .0165), (-.196, .0185), (-.12, .0185), (-.116, .0172), (-.03, .0172), (-.026, .0185), (.006, .0185), (.01, .016)], 'stahl', 32)
    box((.006, .016, .084), (.0155, .012, -.072), 'schwarz', bevel=.001)
    node('Verschluss')
    turned(.008, [(-.118, .0105), (.03, .0105), (.034, .0125), (.05, .0125), (.062, .0085), (.066, .006)], 'blank', 28)
    box((.005, .009, .02), (0, .0235, .04), 'blank', bevel=.0015)                   # Flügelsicherung
    tube([(.009, .008, .014), (.024, .006, .014), (.036, -.004, .016), (.044, -.021, .019)], [.0058, .005, .0044, .004], 'blank', 14)
    ball((.0155, .0155, .0155), (.0465, -.027, .0205), 'blank', 22, 12)
    use('Body')
    for i in range(2):
        cyl((0, -.0475, (-.155, .012)[i]), (0, 1, 0), .0048, .003, 'blank', 18, .0006)
    # Abzugsbügel
    guard([(-.05, -.047), (-.045, -.066), (-.026, -.077), (.004, -.077), (.024, -.068), (.034, -.05)])
    trigger(-.042, -.066)
    # Schaftscheibe und Riemen
    cyl((0, -.06, .175), (1, 0, 0), .0105, .0405, 'stahl', 26, .001)
    cyl((0, -.06, .175), (1, 0, 0), .0035, .0415, 'schwarz', 16)
    box((.046, .034, .006), (0, -.052, .222), 'schwarz', bevel=.002)
    rail(-.115, .004, .016)
    node('Magazin_Standard')
    side([(-.162, -.042), (-.046, -.042), (-.046, -.0505, .002), (-.15, -.0525, .004), (-.162, -.049, .003)], .021, 'stahl')
    node('Muendung_Standard')
    pipe(-.975, -.878, 0, .0078, 'stahl', inner=.0036)
    side([(-.955, .005), (-.915, .005), (-.922, .012, .002), (-.949, .012, .002)], .012, 'stahl')
    box((.0022, .014, .006), (0, .018, -.936), 'stahl', bevel=.0003)
    hoop(.017, -.949, -.922, .0105, 'stahl')
    node('Unterlauf_Standard')
    pipe(-.72, -.655, -.0175, .0028, 'blank', 14)
    strip(bow([(-.512, -.03), (-.514, -.044), (-.5, -.05), (-.487, -.044), (-.489, -.03)]), .022, .0028, 'stahl')
    node('Visier_Standard')
    scope(-.215, .1, .0128, .0205, .0175, (-.115, .003), .052)
    for n, at in (('Magazin', (0, -.044, -.085)), ('Muendung', (0, 0, -.88)), ('Seite', (-.025, -.012, -.39)), ('Unterlauf', (0, -.04, -.41)), ('Visier', (0, .052, -.055))):
        point('Punkt_' + n, at)
    finish('scharfschuetzengewehr_k98')


def patrone():
    """Gewehrpatrone zum Laden von oben: Mitte im Ursprung, Spitze nach -z."""
    global SIZE
    keep, SIZE = SIZE, 128
    start()
    turned(0, [(.039, .0045), (.0395, .0059), (.0375, .006), (.0368, .0052), (.0355, .0052), (.0345, .006), (-.008, .0055), (-.013, .0045), (-.0205, .0044)], 'messing', 20)
    turned(0, [(-.0195, .0041), (-.029, .0036), (-.037, .0019), (-.0405, .0003)], 'kupfer', 20)
    cyl((0, 0, .0395), (0, 0, 1), .002, .0008, 'kupfer', 14)
    finish('patrone')
    SIZE = keep


def ladestreifen():
    """Blechstreifen, der fünf Patronen am Boden hält; sie stehen nach +y übereinander, die unterste im Ursprung."""
    global SIZE
    keep, SIZE = SIZE, 128
    start()
    box((.0125, .066, .0012), (0, .0245, .0408), 'blank', bevel=.0003)
    for s in (-1, 1):
        box((.0011, .066, .0055), (s*.0066, .0245, .0385), 'blank', bevel=.0003)
    finish('ladestreifen')
    SIZE = keep


# ---------------------------------------------------------------- Maschinenpistole: MP 40
def maschinenpistole_mp40():
    start()
    bore = .03
    turned(bore, [(-.34, .0075), (-.3, .0078), (-.16, .0098), (-.13, .012)], 'stahl')
    turned(bore, [(-.335, .0078), (-.333, .0105), (-.312, .0105), (-.31, .0078)], 'stahl')
    side([(-.325, .022), (-.135, .019), (-.135, .008), (-.31, .01), (-.325, .002, .004), (-.333, .004, .003)], .007, 'bakelit')   # Auflageschiene
    turned(bore, [(-.142, .0155), (-.139, .0195), (-.112, .0195), (-.108, .018)], 'stahl')
    for i in range(18):
        a = tau*i/18
        box((.0016, .0016, .02), (cos(a)*.0195, bore+sin(a)*.0195, -.1255), 'stahl', bevel=0)
    # Gehäuserohr mit Längsrillen
    turned(bore, [(-.11, .0178), (-.108, .019), (.088, .019), (.09, .0205), (.108, .0205), (.112, .016)], 'stahl', 36)
    for i in range(7):
        a = pi*(.06+.88*i/6)
        tube([(cos(a)*.0188, bore+sin(a)*.0188, z) for z in (-.06, -.056, .078, .082)], [.0004, .0015, .0015, .0004], 'stahl', 8)
    box((.003, .014, .034), (.0175, .036, -.085), 'schwarz', bevel=.0006)
    box((.002, .004, .105), (-.0186, .034, -.03), 'schwarz', bevel=0)
    node('Verschluss')
    tube([(-.018, .034, -.058), (-.032, .034, -.058), (-.038, .037, -.057)], [.004, .0042, .0055], 'blank', 14)
    use('Body')
    # Magazinschacht, quer gerippt
    side([(-.141, .024), (-.08, .024), (-.08, -.044, .003), (-.138, -.044, .003)], .033, 'stahl')
    for i in range(5):
        side([(-.142, -.002-i*.009), (-.078, -.002-i*.009), (-.078, -.006-i*.009), (-.142, -.006-i*.009)], .0355, 'stahl', bevel=.0012)
    box((.01, .016, .014), (-.02, -.02, -.085), 'blank', bevel=.002)
    # Griffstück aus Bakelit
    hull([[-.082, .0135, -.016, .018], [-.074, .017, -.018, .022], [.06, .0175, -.018, .022], [.098, .017, -.012, .022], [.104, .015, -.008, .02]], 4., 'bakelit', steps=3)
    for s in (-1, 1):
        side([(-.06, -.012, .003), (.085, -.01, .003), (.085, .012, .003), (-.06, .012, .003)], .003, 'bakelit', s*.0176, .0012)
        screw(s*.0192, 0, -.048, .0042)
        screw(s*.0192, 0, .075, .0048)
    guard([(-.05, -.016), (-.048, -.04), (-.028, -.052), (.0, -.05), (.016, -.036), (.02, -.018)])
    trigger(-.014, -.041)
    side([(.018, -.014), (.06, -.014), (.072, -.06, .03), (.094, -.118, .008), (.056, -.126, .008), (.036, -.06, .03)], .023, 'bakelit', bevel=.005)
    for s in (-1, 1):
        for i in range(7):
            box((.0012, .0026, .027), (s*.0115, -.044-i*.011, .051+i*.0042), 'schwarz', (-.3, 0, 0), 0)
        screw(s*.0118, -.034, .047, .0035)
    # Ausgeklappte Schulterstütze
    cyl((0, .0, .1), (1, 0, 0), .0115, .046, 'stahl', 28, .0015)
    for s in (-1, 1):
        screw(s*.0235, 0, .1, .0065)
        side([(.094, .0075, .003), (.298, -.0235, .003), (.298, -.0335, .003), (.094, -.0075, .003)], .004, 'stahl', s*.0212, .001)
        box((.0015, .003, .17), (s*.0236, -.0138, .2), 'stahl', (.152, 0, 0), .0005)
    cyl((0, -.0285, .296), (1, 0, 0), .0065, .049, 'stahl', 22, .001)
    side([(.292, .012, .006), (.302, .016, .006), (.316, -.09, .01), (.304, -.096, .008), (.3, -.03, .02)], .03, 'stahl', bevel=.003)
    rail(-.118, -.04, .044, .0095)
    node('Magazin_Standard')
    side([(-.135, -.036), (-.085, -.036), (-.085, -.186), (-.135, -.186)], .0245, 'stahl', bevel=.003)
    side([(-.138, -.184), (-.082, -.184), (-.082, -.191), (-.138, -.191)], .029, 'stahl', bevel=.0015)
    for s in (-1, 1):
        box((.002, .12, .012), (s*.012, -.116, -.11), 'stahl', bevel=.0009)
        for i in range(5):
            cyl((s*.0131, -.072-i*.022, -.11), (1, 0, 0), .0017, .0006, 'schwarz', 12)
    node('Muendung_Standard')
    turned(bore, [(-.372, .0042), (-.372, .0095), (-.37, .0108), (-.346, .0108), (-.34, .0085)], 'stahl')
    cyl((0, bore, -.3722), (0, 0, 1), .0041, .001, 'schwarz', 20)
    for i in range(14):
        a = tau*i/14
        box((.0014, .0014, .018), (cos(a)*.0107, bore+sin(a)*.0107, -.358), 'stahl', bevel=0)
    node('Visier_Standard')
    post(-.322, .038, wing=.0105)
    side([(-.02, .0455), (.03, .0455), (.028, .074, .004), (.004, .08, .004), (-.016, .062, .008)], .016, 'stahl')
    notch(.016, .074, .0068, .021)
    for n, at in (('Magazin', (0, -.04, -.11)), ('Muendung', (0, bore, -.34)), ('Seite', (-.022, .026, -.29)), ('Unterlauf', (0, .007, -.245)), ('Visier', (0, .052, -.08))):
        point('Punkt_' + n, at)
    finish('maschinenpistole_mp40')


# ---------------------------------------------------------------- Karabiner: M1 Carbine
def karabiner_m1():
    start()
    bore = .01
    turned(bore, [(-.455, .0078), (-.33, .0085), (-.18, .0115), (-.16, .014)], 'grau')
    hull([[-.305, .0155, -.02, .008], [-.295, .0178, -.024, .01], [-.2, .0205, -.033, .012], [-.13, .022, -.04, .014], [-.045, .022, -.042, .014],
          [-.005, .0205, -.04, .008], [.03, .0172, -.045, -.002], [.06, .0165, -.06, -.008], [.085, .0172, -.078, -.01], [.115, .0185, -.086, -.008],
          [.18, .0205, -.106, -.009], [.238, .0215, -.13, -.014]], 2.7, 'holz', steps=5)
    hull([[-.302, .0135, .004, .0235], [-.292, .0158, .004, .026], [-.2, .0172, .004, .0275], [-.166, .0172, .004, .0275], [-.16, .0162, .004, .0265]], 2.5, 'holz', steps=4)
    side([(.236, -.134, .01), (.247, -.128, .012), (.247, -.018, .01), (.236, -.011, .006)], .043, 'grau', bevel=.0025)
    # Laufring mit Haltestück fürs Seitengewehr
    hull([[-.3, .0178, -.0245, .0262], [-.284, .0186, -.0262, .0272]], 2.6, 'grau', steps=1)
    side([(-.345, -.006), (-.3, -.006), (-.3, -.022), (-.318, -.022), (-.318, -.014), (-.345, -.014)], .009, 'grau')
    ring((0, bore, -.338), (0, 0, 1), .0098, .0022, 'grau', 28)
    screw(.0188, -.008, -.292, .0032)
    # Verschlussgehäuse
    hull([[-.165, .0155, -.01, .029], [-.16, .0175, -.012, .032], [-.115, .0175, -.012, .032], [-.11, .016, -.012, .0285], [-.03, .016, -.012, .0285],
          [-.025, .0175, -.012, .032], [.01, .0172, -.012, .031], [.026, .012, -.012, .02]], 3., 'grau', steps=2)
    box((.02, .006, .07), (.006, .0268, -.07), 'schwarz', bevel=.001)
    turned(.018, [(-.108, .0095), (-.03, .0095)], 'blank', 24)
    # Spannschieber rechts
    node('Verschluss')
    side([(-.235, -.004, .003), (-.115, -.002, .003), (-.085, .004, .003), (-.085, .018, .003), (-.13, .018, .003), (-.235, .01, .003)], .005, 'grau', .0205, .001)
    tube([(.02, .016, -.095), (.031, .02, -.096), (.038, .0195, -.092)], [.005, .0048, .006], 'blank', 14)
    use('Body')
    # Abzugsgruppe
    side([(-.135, -.036), (-.045, -.036), (-.045, -.05, .003), (-.133, -.05, .003)], .03, 'grau')
    side([(-.05, -.038), (.034, -.038), (.03, -.046, .003), (-.05, -.048)], .014, 'grau')
    guard([(-.046, -.046), (-.042, -.066), (-.024, -.077), (.002, -.076), (.02, -.064), (.028, -.044)])
    trigger(-.042, -.066)
    cyl((0, -.0445, -.039), (1, 0, 0), .0035, .021, 'blank', 16, .0006)
    # Ölfläschchen im Schaft mit Riemen
    box((.0435, .018, .068), (0, -.062, .165), 'schwarz', (.1, 0, 0), .004)
    pipe(.135, .196, -.062, .0062, 'blank', 18, x=-.0195)
    box((.0455, .026, .012), (0, -.061, .165), 'oliv', (.1, 0, 0), .003)
    rail(-.095, .025, .026)
    node('Magazin_Standard')
    side([(-.128, -.044), (-.05, -.044), (-.05, -.172), (-.13, -.178)], .0235, 'grau', bevel=.003)
    side([(-.133, -.174), (-.047, -.168), (-.047, -.174), (-.133, -.18)], .028, 'grau', bevel=.0015)
    for s in (-1, 1):
        for z in (-.108, -.072):
            box((.0018, .1, .007), (s*.0116, -.112, z), 'grau', bevel=.0008)
    node('Muendung_Standard')
    pipe(-.5, -.453, bore, .0078, 'grau', inner=.0036)
    turned(bore, [(-.49, .0078), (-.489, .0112), (-.468, .0112), (-.467, .0078)], 'grau')
    box((.0024, .018, .008), (0, .03, -.479), 'grau', bevel=.0004)
    for s in (-1, 1):
        side([(-.488, .016), (-.47, .016), (-.473, .044, .003), (-.485, .044, .003)], .0022, 'grau', s*.0085, .0006)
    node('Visier_Standard')
    scope(-.112, .062, .0115, .0165, .0155, (-.062, .004), .052)
    for n, at in (('Magazin', (0, -.05, -.074)), ('Muendung', (0, bore, -.455)), ('Seite', (-.026, .01, -.3)), ('Unterlauf', (0, -.026, -.26)), ('Visier', (0, .052, -.03))):
        point('Punkt_' + n, at)
    finish('karabiner_m1')


# ---------------------------------------------------------------- Pistole: Colt M1911
def pistole():
    start()
    node('Verschluss')
    side([(-.216, .0505, .003), (-.216, .086, .008), (.03, .086, .006), (.036, .0505)], .0258, 'grau', bevel=.005)
    use('Body')
    side([(-.168, .036, .008), (-.06, .031), (.034, .029), (.042, .0488), (-.168, .0488)], .0215, 'grau', bevel=.002)
    side([(-.19, .046), (.034, .046), (.034, .052), (-.19, .052)], .0205, 'schwarz', bevel=0)
    pipe(-.222, -.19, .068, .0085, 'blank', inner=.0052)
    ring((0, .068, -.217), (0, 0, 1), .0105, .002, 'grau', 28)
    cyl((0, .0535, -.217), (0, 0, 1), .0062, .004, 'blank', 22, .001)
    use('Verschluss')
    for s in (-1, 1):
        for i in range(8):
            box((.0012, .026, .002), (s*.0127, .066, .0-.002+i*.0038), 'schwarz', bevel=0)
    use('Verschluss')
    box((.002, .014, .042), (.0122, .074, -.062), 'schwarz', bevel=.0006)
    box((.0006, .01, .038), (.0134, .076, -.062), 'blank', bevel=0)
    use('Body')
    side([(-.03, .034), (.046, .036), (.057, .0, .02), (.084, -.086, .004), (.038, -.092, .004), (.016, -.004, .02), (-.006, .022, .01)], .0213, 'grau', bevel=.003)
    for s in (-1, 1):
        side([(.016, .012, .008), (.046, .016, .008), (.076, -.08, .006), (.042, -.084, .006)], .0065, 'holz', s*.013, .0028)
        screw(s*.0165, .005, .034, .0036)
        screw(s*.0165, -.072, .058, .0036)
        for i in range(8):
            for k in (-1, 1):
                box((.0006, .0012, .03), (s*.0162, -.011-i*.0068, .0395+i*.0019), 'schwarz', (k*.7-.25, 0, 0), 0)
    side([(.03, .03), (.052, .034), (.066, .026, .004), (.062, .018, .004), (.046, .014)], .013, 'grau')     # Griffsicherung
    side([(.032, .046), (.041, .0735, .003), (.0485, .0735, .003), (.043, .044)], .0065, 'blank')                 # Hahn
    guard([(-.05, .027), (-.05, .004), (-.036, -.008), (-.01, -.008), (.006, .002), (.014, .018)], .01)
    strip(bow([(-.008, .026), (-.014, .012), (-.012, .0)]), .008, .005, 'blank')
    box((.004, .006, .024), (-.014, .04, -.004), 'blank', bevel=.0012)
    box((.004, .007, .016), (-.014, .043, .03), 'blank', (.2, 0, 0), .0012)
    cyl((-.014, .014, .012), (1, 0, 0), .004, .004, 'blank', 18, .0008)
    node('Magazin_Standard')
    side([(.022, .0), (.046, .002), (.078, -.085), (.046, -.088)], .0125, 'blank', bevel=.0015)
    side([(.036, -.088), (.086, -.082), (.086, -.087, .002), (.036, -.0935, .002)], .019, 'grau', bevel=.001)
    use('Body')
    use('Verschluss')
    side([(-.206, .085), (-.19, .085), (-.194, SIGHT), (-.2, SIGHT)], .003, 'grau', bevel=.0005)
    box((.0032, .0025, .004), (0, SIGHT-.0012, -.197), 'korn', bevel=.0003)
    use('Body')
    use('Verschluss')
    for s in (-1, 1):
        side([(.012, .085), (.026, .085), (.024, SIGHT+.001), (.016, SIGHT+.001)], .006, 'grau', s*.0052, .0006)
    use('Verschluss')
    side([(.012, .085), (.026, .085), (.025, .0895), (.015, .0895)], .016, 'grau', bevel=.0006)
    use('Body')
    point('Punkt_Muendung', (0, .068, -.222))
    point('Punkt_Unterlauf', (0, .029, -.16))
    finish('pistole')


# ---------------------------------------------------------------- Raketenwerfer: Bazooka M1A1
def raketenwerfer():
    start()
    y, r = .07, .034
    # Offenes Rohr: außen und innen eine Haut
    lathe((0, y, 0), (0, 0, 1), [(-.6, r), (.4, r), (.4, r-.0035), (-.6, r-.0035)], 'oliv', 44, hollow=True)
    lathe((0, y, 0), (0, 0, 1), [(-.598, r-.0034), (.398, r-.0034), (.398, r-.0044), (-.598, r-.0044)], 'schwarz', 44, hollow=True)
    for z in (-.594, .394):
        ring((0, y, z), (0, 0, 1), r, .0035, 'oliv', 44)
    # Drahtwicklung und Ringe
    for i in range(20):
        ring((0, y, .235+i*.0052), (0, 0, 1), r+.0005, .0023, 'stahl', 40, 6)
    for z in (-.33, -.12, .05, .222, .346):
        lathe((0, y, 0), (0, 0, 1), [(z-.008, r), (z-.007, r+.003), (z+.007, r+.003), (z+.008, r)], 'oliv', 44)
        box((.012, .01, .012), (0, y-r-.004, z), 'oliv', bevel=.002)
        screw(.006, y-r-.005, z, .003)
    # Kastenverschluss hinten
    strip([(.4, y+r+.002), (.37, y+r+.006), (.34, y+r+.005)], .008, .003, 'blank')
    # Vorderer und hinterer Griff aus Holz
    for z in (-.215, .012):
        side([(z-.014, .04), (z+.03, .04), (z+.026, .024, .004), (z-.01, .024, .004)], .024, 'oliv')
        hull_grip(z)
    guard([(-.05, .028), (-.048, -.008), (-.03, -.018), (-.008, -.014), (.004, .0)], .012)
    trigger(.028, -.004)
    # Schulterstütze
    side([(.085, .042), (.205, .042), (.212, -.03, .012), (.2, -.085, .02), (.176, -.09, .02), (.17, -.03, .04), (.14, .004, .04), (.085, .018, .01)], .032, 'holz', bevel=.006)
    for s in (-1, 1):
        for z in (.1, .19):
            screw(s*.0162, .03, z, .0042)
    # Schaltkasten und Kabel
    box((.03, .02, .075), (0, y+r+.008, .05), 'oliv', bevel=.003)
    cyl((0, y+r+.022, .032), (0, 1, 0), .0055, .008, 'korn', 20, .001)
    tube([(.01, y+r+.012, .088), (.016, y+r+.006, .12), (.018, y+r-.002, .18), (.02, y+r-.004, .236)], .0022, 'schwarz', 8)
    # Visier links
    for z, top in ((-.32, .162), (-.1, .158)):
        tube([(-.026, y+.02, z), (-.046, y+.03, z), (-.056, top-.022, z)], .003, 'stahl', 10)
        cyl((-.056, top-.014, z), (0, 0, 1), .0005, .002, 'stahl', 8)
    ring((-.056, .145, -.1), (0, 0, 1), .0095, .0018, 'stahl', 28)
    strip([(-.32, .14), (-.32, .156)], .003, .002, 'korn', -.056)
    side([(-.322, .136), (-.318, .136), (-.318, .14), (-.322, .14)], .024, 'stahl', -.056, .0005)
    for s in (-1, 1):
        side([(-.322, .136), (-.318, .136), (-.318, .158), (-.322, .158)], .002, 'stahl', -.056+s*.012, .0004)
    for s in (-1, 1):
        box((.0008, .008, .05), (s*(r+.0002), y, -.46), 'gelb', bevel=0)
    finish('raketenwerfer')


def hull_grip(z):
    rows = []
    for t, wide, deep in ((0, .0115, .016), (.12, .0135, .0185), (.45, .0145, .0195), (.8, .014, .019), (.95, .013, .0175), (1, .0105, .014)):
        c = V((0, lerp(.03, -.13, t), z+.008+t*.02))
        rows.append([c + V((sin(tau*k/24)*wide, 0, cos(tau*k/24)*deep)) for k in range(24)])
    grid(rows, 'holz')
    for i in range(5):
        t = .2+i*.14
        ring_y = lerp(.03, -.13, t)
        rows = [[(sin(tau*k/24)*(.0146+d), ring_y+e, z+.008+t*.02+cos(tau*k/24)*(.0196+d)) for k in range(24)] for d, e in ((-.001, .0012), (.0002, .0008), (.0002, -.0008), (-.001, -.0012))]
        grid(rows, 'schwarz')


# ---------------------------------------------------------------- Rakete der Bazooka (M6)
def rakete():
    start()
    turned(0, [(-.25, .002), (-.246, .006), (-.19, .028), (-.13, .047), (-.1, .052), (-.02, .052), (.01, .046), (.04, .03), (.055, .026), (.23, .026), (.235, .024)], 'oliv', 40)
    turned(0, [(-.088, .052), (-.087, .0532), (-.062, .0532), (-.061, .052)], 'gelb', 40)
    turned(0, [(.02, .0475), (.021, .05), (.032, .05), (.035, .034)], 'stahl', 40)
    turned(0, [(.232, .024), (.25, .022), (.25, .016), (.24, .014)], 'stahl', 32)
    cyl((0, 0, .2475), (0, 0, 1), .0145, .003, 'schwarz', 28)
    for i in range(4):
        a = pi/4 + i*pi/2
        outline = [(.024, .135), (.074, .18), (.074, .244), (.024, .244)]
        m = Matrix.Rotation(a, 3, 'Z')
        vs = [m @ V((x, s*.0018, z)) for s in (-1, 1) for x, z in outline]
        add(vs, [(0, 1, 2, 3), (4, 5, 6, 7)] + [(k, (k+1) % 4, 4+(k+1) % 4, 4+k) for k in range(4)], 'stahl')
    lathe((0, 0, 0), (0, 0, 1), [(.196, .076), (.244, .076), (.244, .0735), (.196, .0735)], 'stahl', 44, hollow=True)
    finish('rakete')


# ---------------------------------------------------------------- Vietnam
def loft(rows, outline, color, angle=30):
    """Körper längs der Waffe mit diesem Umriss (x, y) quer dazu; `rows`: [z, Breite, Höhe, Mitte y]."""
    line = rounded(outline)
    grid([[(p.x*w, y+p.y*h, z) for p in line] for z, w, h, y in rows], color, angle=angle)


def box_mag(top, low, z0, z1, width, color, lean=0., ribs=2):
    """Gerades Stangenmagazin mit Bodenplatte."""
    side([(z0, top), (z1, top), (z1-lean, low), (z0-lean, low)], width, color, bevel=.0025)
    side([(z0-lean-.003, low+.002), (z1-lean+.003, low+.002), (z1-lean+.003, low-.005), (z0-lean-.003, low-.005)], width+.004, color, bevel=.0014)
    for s in (-1, 1):
        for i in range(ribs):
            z = lerp(z0, z1, (i+.5)/ribs)
            tube([(s*width*.5, top-.012, z), (s*width*.5, low+.012, z-lean*.9)], .0016, color, 8)


def curved_mag(at, width, half, length, radius, color, bend):
    """Gebogenes Magazin, das nach vorn schwingt."""
    rows = []
    for i in range(15):
        a = bend*i/14
        c = V((at[1] - radius*(1-cos(a)), at[0] - radius*sin(a)*length/(radius*sin(bend))))
        f = V((cos(a), -sin(a)))
        rows.append([(x, c.y+f.y*k, c.x+f.x*k) for x, k in ((-width*.44, -half), (width*.44, -half), (width*.5, -half*.86), (width*.5, half*.86), (width*.44, half), (-width*.44, half), (-width*.5, half*.86), (-width*.5, -half*.86))])
    grid(rows, color, angle=30)
    mid = sum((V(p) for p in rows[-1]), V((0, 0, 0)))/8
    box((width+.004, .006, half*2+.006), mid, color, (bend, 0, 0), .0015)
    for s in (-1, 1):
        for k in (-.45, 0, .45):
            tube([V((s*width*.5, 0, 0)) + sum((V((0, p[1], p[2])) for p in r), V((0, 0, 0)))/8 + (V((0, r[3][1]-r[2][1], r[3][2]-r[2][2]))*k*.5) for r in rows[1:-1]], .0015, color, 8)


def ar15(name, bore, mag, front, short):
    """M16A1 und die kurze XM177: Gehäuse aus Aluminium, Schaft und Griff aus schwarzem Kunststoff."""
    start()
    b = bore
    turned(b, [(front, .0066), (-.3, .0066), (-.14, .0085)], 'grau')
    # Oberteil
    hull([[-.135, .0155, b-.017, b+.02], [-.125, .0165, b-.018, b+.024], [.07, .0165, b-.018, b+.024], [.084, .0155, b-.017, b+.022]], 3.4, 'stahl', steps=3)
    turned(b, [(-.143, .0185), (-.14, .0205), (-.131, .0205), (-.128, .018)], 'stahl')
    # Unterteil, Magazinschacht und Abzug
    side([(-.128, b-.014), (.088, b-.014), (.092, b-.034, .006), (.07, b-.046, .006), (-.03, b-.042), (-.032, b-.05, .003), (mag-.036, b-.056, .003), (mag-.04, b-.014)], .025, 'stahl', bevel=.002)
    for s in (-1, 1):
        for z, y in ((-.118, -.022), (.07, -.026), (.0, -.03), (.03, -.03)):
            cyl((s*.0128, b+y, z), (1, 0, 0), .0034, .0022, 'blank', 16, .0005)
    side([(-.1, b-.006), (-.036, b-.006), (-.036, b+.012, .002), (-.1, b+.012, .002)], .002, 'grau', .0168, .0006)      # Staubdeckel
    node('Verschluss')
    box((.0016, .003, .064), (.0178, b+.0135, -.068), 'blank', bevel=.0005)
    use('Body')
    side([(-.03, b-.006), (-.014, b-.006), (-.018, b+.012, .003), (-.03, b+.014, .003)], .007, 'stahl', .018, .002)
    tube([(.016, b+.004, .014), (.024, b+.006, .034)], [.0058, .0058], 'stahl', 16)                                      # Schließhilfe
    cyl((.0245, b+.0062, .036), (.38, .1, 1), .0068, .005, 'grau', 18, .0012)
    box((.005, .008, .02), (-.0145, b-.026, .024), 'blank', (.5, 0, 0), .0014)
    side([(.07, b+.02), (.1, b+.02), (.1, b+.0275, .002), (.07, b+.0275)], .014, 'stahl')
    for s in (-1, 1):
        box((.011, .0055, .012), (s*.011, b+.0235, .096), 'stahl', (0, s*.25, 0), .0012)                                 # Spannhebel
    low = b-.043
    strip(bow([(-.03, low), (-.03, low-.022), (-.02, low-.027), (.012, low-.026), (.022, low-.014), (.022, low)]), .011, .0024, 'stahl')
    trigger(low+.002, low-.02)
    side([(.018, b-.036), (.06, b-.036), (.064, b-.06, .02), (.088, low-.084, .01), (.05, low-.09, .008), (.032, b-.07, .02)], .022, 'kunst', bevel=.0055)
    for s in (-1, 1):
        for i in range(8):
            box((.0008, .0022, .024), (s*.0111, b-.066-i*.0075, .049+i*.0026), 'schwarz', (-.3, 0, 0), 0)
    # Kimme im Tragegriff oder flache Schiene
    if short:
        for z in (-.088, .03):
            side([(z-.016, b+.018), (z+.016, b+.018), (z+.01, .047), (z-.01, .047)], .014, 'stahl')
        side([(-.105, .0465), (.045, .0465), (.045, .052), (-.105, .052)], .02, 'stahl', bevel=.001)
    else:
        # Tragegriff: zwei Füße und ein Steg, auf dem auch andere Visiere Platz haben
        side([(-.122, b+.02), (-.088, b+.02), (-.074, .038, .008), (-.074, .046), (-.1, .046, .008)], .0135, 'stahl', bevel=.002)
        side([(.03, b+.02), (.072, b+.02), (.07, .046), (.02, .046), (.02, .038, .008)], .0135, 'stahl', bevel=.002)
        side([(-.1, .0385, .006), (.07, .0385, .004), (.07, .052, .002), (-.092, .052, .01)], .015, 'stahl', bevel=.002)
    # Handschutz
    if short:
        turned(b, [(-.3, .014), (-.298, .0215), (-.29, .0235), (-.15, .0235), (-.142, .0205)], 'kunst', 36)
        for i in range(12):
            ring((0, b, -.285+i*.0115), (0, 0, 1), .0232, .0016, 'kunst', 36, 6)
    else:
        tri = [(-1, -.35, .3), (-.42, 1, .3), (.42, 1, .3), (1, -.35, .3), (.62, -1, .3), (-.62, -1, .3)]
        loft([(-.372, .0135, .0165, b), (-.366, .017, .02, b), (-.15, .0235, .0265, b+.001), (-.142, .021, .024, b+.001)], tri, 'kunst')
        for s in (-1, 1):
            for i in range(9):
                z = -.345+i*.023
                box((.0016, .012, .006), (s*lerp(.0135, .0178, i/8), b+.006, z), 'schwarz', (0, 0, s*.42), .0005)
        cyl((0, b, -.371), (0, 0, 1), .0165, .004, 'stahl', 28, .001)
    # Kornträger als Dreieck auf dem Lauf
    z = -.335 if short else -.415
    turned(b, [(z-.022, .0085), (z-.02, .0105), (z+.02, .0105), (z+.022, .0085)], 'stahl')
    side([(z-.014, b+.006), (z+.03, b+.006), (z+.004, b+.05 if short else .07), (z-.008, b+.05 if short else .07)], .009, 'stahl')
    side([(z-.004, b+.014), (z+.014, b+.014), (z+.001, b+.036), (z-.003, b+.036)], .0094, 'schwarz', bevel=0)
    strip(bow([(z-.01, b-.008), (z-.012, b-.022), (z, b-.027), (z+.012, b-.022), (z+.01, b-.008)]), .004, .0028, 'blank')
    # Schaft
    if short:
        turned(b-.004, [(.084, .0145), (.088, .0165), (.096, .0165), (.098, .0125), (.2, .0125), (.202, .011)], 'stahl', 30)
        side([(.165, b+.012, .006), (.236, b+.012, .008), (.24, b-.1, .012), (.22, b-.104, .01), (.205, b-.045, .03), (.17, b-.03, .01)], .03, 'kunst', bevel=.005)
        for s in (-1, 1):
            side([(.18, b-.018, .006), (.222, b-.018, .008), (.226, b-.07, .01), (.212, b-.05, .01)], .0012, 'schwarz', s*.0151, 0)
    else:
        hull([[.084, .0145, b-.03, b+.022], [.1, .0175, b-.036, b+.021], [.19, .0195, b-.06, b+.016], [.3, .0205, b-.092, b+.011], [.326, .0205, b-.1, b+.01]], 3.2, 'kunst', steps=5)
        side([(.325, b-.1, .008), (.333, b-.096, .01), (.333, b+.006, .01), (.325, b+.011, .006)], .04, 'schwarz', bevel=.0022)
        strip(bow([(.262, b-.076), (.264, b-.092), (.276, b-.097), (.288, b-.092), (.288, b-.082)]), .008, .003, 'blank')

    node('Magazin_Standard')
    box_mag(-.02 if short else -.045, -.178 if short else -.165, mag-.031, mag+.031, .0222, 'grau', .008, 3)
    node('Muendung_Standard')
    if short:
        turned(b, [(-.503, .0045), (-.503, .0088), (-.5, .0105), (-.458, .0105), (-.455, .008)], 'stahl')
        for i in range(6):
            a = tau*i/6
            box((.0022, .0022, .026), (cos(a)*.0098, b+sin(a)*.0098, -.484), 'schwarz', (0, 0, a), .0003)
        cyl((0, b, -.5032), (0, 0, 1), .0044, .001, 'schwarz', 20)
    else:
        turned(b, [(-.556, .005), (-.556, .0085), (-.552, .0098), (-.53, .009), (-.508, .0102), (-.5, .0078)], 'stahl')
        for i in range(6):
            a = tau*i/6
            box((.0026, .0024, .03), (cos(a)*.0088, b+sin(a)*.0088, -.536), 'schwarz', (0, 0, a), .0003)
        cyl((0, b, -.5562), (0, 0, 1), .005, .001, 'schwarz', 20)
    node('Visier_Standard')
    if short:
        scope(-.108, .062, .0118, .0165, .0155, (-.06, .012), .052)
    else:
        # Lochkimme auf dem Tragegriff
        side([(-.02, .05), (.066, .05), (.062, .082, .004), (.03, .084, .006), (.012, .066, .012)], .013, 'stahl', bevel=.002)
        for s in (-1, 1):
            side([(.026, .084), (.056, .084), (.054, .101, .004), (.03, .101, .004)], .003, 'stahl', s*.0088, .0008)
            cyl((s*.0112, .089, .044), (1, 0, 0), .0058, .003, 'grau', 20, .0006)
        for s in (-1, 1):
            box((.0045, .012, .003), (s*.0052, SIGHT-.004, .042), 'stahl', bevel=.0004)
        box((.008, .004, .003), (0, SIGHT-.008, .042), 'stahl', bevel=.0003)
        side([(z-.006, .066), (z+.006, .066), (z+.005, SIGHT-.014), (z-.005, SIGHT-.014)], .012, 'stahl')
        box((.0022, .016, .0022), (0, SIGHT-.008, z), 'grau', bevel=.0003)
        box((.0023, .003, .0024), (0, SIGHT-.0015, z), 'korn', bevel=.0002)
        for s in (-1, 1):
            side([(z-.006, .078), (z+.006, .078), (z+.004, SIGHT+.004, .002), (z-.004, SIGHT+.004, .002)], .002, 'stahl', s*.0068, .0006)
    for n, at in (('Magazin', (0, -.05, mag)), ('Muendung', (0, b, front)), ('Seite', (-.026, .01 if short else -.016, -.25 if short else -.32)), ('Unterlauf', (0, b-.022, -.22 if short else -.28)), ('Visier', (0, .052, -.03 if short else -.08))):
        point('Punkt_' + n, at)
    finish(name)


def sturmgewehr_m16():
    ar15('sturmgewehr_m16', -.024, -.086, -.5, False)


def karabiner_xm177():
    ar15('karabiner_xm177', .01, -.074, -.455, True)


def sturmgewehr_ak():
    start()
    b = -.024
    pipe(-.5, -.12, b, .0082, 'stahl', inner=.004)
    # Gasrohr, Gasblock, Kornträger
    turned(.006, [(-.385, .006), (-.383, .0095), (-.33, .0095)], 'stahl')
    side([(-.392, b-.01, .003), (-.352, b-.01, .003), (-.352, .012, .004), (-.392, .012, .012)], .017, 'stahl')
    turned(b, [(-.472, .0084), (-.47, .0115), (-.43, .0115), (-.428, .0084)], 'stahl')
    pipe(-.49, -.335, b-.0165, .0024, 'blank', 12)
    # Handschutz aus Holz, oben und unten
    hull([[-.325, .0165, -.05, -.012], [-.315, .0195, -.055, -.008], [-.24, .0215, -.059, -.008], [-.15, .0205, -.056, -.008], [-.138, .0185, -.053, -.01]], 2.8, 'holz', steps=5)
    hull([[-.322, .0125, -.006, .017], [-.312, .0145, -.006, .021], [-.14, .0145, -.006, .021], [-.13, .0135, -.006, .02]], 2.5, 'holz', steps=4)
    for z0, z1 in ((-.337, -.321), (-.142, -.126)):
        hull([[z0, .0185, -.054, .019], [z1, .019, -.055, .02]], 3., 'stahl', steps=1)
    for s in (-1, 1):
        for i in range(2):
            box((.002, .005, .04), (s*.0205, -.022, -.265+i*.07), 'schwarz', bevel=.0008)
    # Gehäuse mit gewölbtem Deckel
    side([(-.13, -.056), (.094, -.05), (.094, .012), (-.13, .012)], .031, 'stahl', bevel=.002)
    hull([[-.09, .0145, .004, .036], [-.084, .0155, .004, .039], [.07, .0155, .004, .039], [.09, .014, .004, .034], [.096, .011, .004, .024]], 2.6, 'stahl', steps=3)
    for i in range(5):
        hull([[-.066+i*.03, .0162, .01, .0402], [-.06+i*.03, .0162, .01, .0402]], 2.6, 'stahl', steps=1)
    hull([[-.135, .0155, -.01, .032], [-.09, .0155, -.01, .034]], 3., 'stahl', steps=1)
    box((.002, .012, .07), (.0156, .014, -.05), 'schwarz', bevel=.0006)
    node('Verschluss')
    tube([(.015, .015, -.06), (.03, .016, -.06), (.037, .019, -.062)], [.0048, .0046, .0055], 'blank', 14)
    use('Body')
    side([(-.086, -.006, .003), (.05, -.016, .003), (.056, -.004, .004), (.05, .006, .004), (.03, .002), (-.086, .002, .003)], .0025, 'grau', .0165, .0008)   # Sicherungshebel
    for s in (-1, 1):
        side([(-.112, -.044, .004), (-.06, -.044, .004), (-.06, -.022, .004), (-.112, -.022, .004)], .0012, 'schwarz', s*.0153, 0)
        for z, y in ((-.02, -.036), (.024, -.036), (.08, -.03)):
            cyl((s*.0158, y, z), (1, 0, 0), .0036, .002, 'blank', 16, .0005)
    guard([(-.034, -.052), (-.033, -.078), (-.018, -.09), (.01, -.09), (.024, -.08), (.026, -.052)])
    trigger(-.05, -.08)
    strip(bow([(-.036, -.054), (-.036, -.072), (-.03, -.08)]), .012, .0028, 'blank')
    side([(.024, -.048), (.06, -.048), (.066, -.07, .02), (.094, -.14, .01), (.058, -.15, .01), (.036, -.08, .02)], .0245, 'holz', bevel=.006)
    # Schaft aus Holz mit Stahlkappe
    hull([[.088, .0145, -.046, .012], [.1, .0165, -.048, .011], [.16, .0175, -.062, .0], [.24, .019, -.088, -.012], [.322, .02, -.118, -.022]], 3., 'holz', steps=5)
    side([(.32, -.12, .008), (.33, -.116, .01), (.33, -.026, .01), (.32, -.02, .006)], .0395, 'stahl', bevel=.002)
    strip(bow([(.226, -.083), (.228, -.099), (.24, -.104), (.252, -.1), (.254, -.092)]), .016, .0028, 'blank')
    side([(-.126, .03), (-.02, .036), (-.02, .0518), (-.126, .0518)], .014, 'stahl')
    node('Magazin_Standard')
    curved_mag((-.046, -.088), .0265, .03, .168, .3, 'grau', .62)
    node('Muendung_Standard')
    turned(b, [(-.534, .0044), (-.534, .008), (-.531, .0095), (-.506, .0095), (-.5, .0082)], 'stahl')
    cyl((0, b, -.5342), (0, 0, 1), .0043, .001, 'schwarz', 20)
    node('Visier_Standard')
    side([(-.468, b+.006), (-.434, b+.006), (-.44, .066), (-.461, .066)], .011, 'stahl')
    box((.0024, .03, .0024), (0, SIGHT-.015, -.45), 'grau', bevel=.0003)
    box((.0025, .003, .0026), (0, SIGHT-.0015, -.45), 'korn', bevel=.0002)
    for s in (-1, 1):
        side([(-.461, .062), (-.44, .062), (-.444, SIGHT+.003, .004), (-.457, SIGHT+.003, .004)], .0024, 'stahl', s*.0075, .0008)
    side([(-.118, .05), (-.03, .05), (-.03, .062, .003), (-.1, .074, .006), (-.118, .066, .004)], .018, 'stahl')
    side([(-.112, .07), (-.032, .0785), (-.032, .0835), (-.112, .0755)], .0125, 'blank', bevel=.0008)
    for i in range(7):
        box((.0128, .0006, .0012), (0, .0768+i*.00105, -.1+i*.0095), 'schwarz', (.1, 0, 0), 0)
    box((.019, .0065, .011), (0, .08, -.056), 'stahl', (.1, 0, 0), .0016)
    notch(-.031, .078, .0062, .019)
    for n, at in (('Magazin', (0, -.05, -.086)), ('Muendung', (0, b, -.5)), ('Seite', (-.026, -.016, -.3)), ('Unterlauf', (0, -.057, -.26)), ('Visier', (0, .052, -.08))):
        point('Punkt_' + n, at)
    finish('sturmgewehr_ak')


def scharfschuetzengewehr_m40():
    start()
    turned(0, [(-.88, .0098), (-.4, .0115), (-.24, .0135), (-.205, .0165), (-.19, .0168)], 'grau', 32)
    # Schaft aus Nussbaum mit Wange und Fischhaut
    hull([[-.57, .016, -.03, -.008], [-.56, .0205, -.037, -.004], [-.52, .0225, -.041, -.002], [-.38, .0235, -.044, -.001], [-.2, .0235, -.047, .0], [-.05, .0235, -.049, .0],
          [0, .0205, -.047, -.002], [.03, .0175, -.056, -.008], [.055, .0175, -.076, -.01], [.08, .018, -.092, -.004], [.11, .0195, -.09, .008],
          [.18, .0215, -.104, .012], [.25, .022, -.124, .01], [.262, .022, -.128, .009]], 2.7, 'holz', steps=5)
    side([(.26, -.131, .01), (.277, -.125, .012), (.277, .003, .012), (.26, .012, .006)], .0445, 'kunst', bevel=.003)
    for i in range(4):
        box((.036, .0022, .001), (0, -.03-i*.024, .2772), 'schwarz', bevel=0)
    for s in (-1, 1):
        for i in range(9):
            for k in (-1, 1):
                box((.0008, .0011, .034), (s*.0236, -.024, -.36+i*.012), 'schwarz', (k*.6, 0, 0), 0)
                if i < 5:
                    box((.0008, .0011, .026), (s*.0179, -.045-i*.005, .048+i*.005), 'schwarz', (k*.6-.7, 0, 0), 0)
    # Rundes Gehäuse und Kammer
    turned(.006, [(-.2, .0165), (-.196, .018), (-.122, .018), (-.118, .0165), (-.03, .0165), (-.026, .018), (.018, .018), (.024, .0155)], 'grau', 34)
    box((.008, .014, .08), (.0135, .0125, -.074), 'schwarz', bevel=.001)
    node('Verschluss')
    turned(.007, [(-.118, .0105), (.028, .0105), (.03, .0128), (.06, .0128), (.066, .0095), (.067, .006)], 'blank', 28)
    tube([(.009, .006, .018), (.025, .002, .02), (.037, -.012, .03), (.041, -.022, .038)], [.0062, .0052, .0044, .004], 'blank', 14)
    ball((.0165, .0175, .0165), (.0428, -.029, .0425), 'blank', 22, 12)
    use('Body')
    box((.004, .008, .016), (.0165, .0125, .044), 'blank', (.3, 0, 0), .0014)
    guard([(-.05, -.049), (-.046, -.068), (-.028, -.078), (.002, -.078), (.022, -.07), (.03, -.052)])
    trigger(-.044, -.068)
    for z in (-.42, .2):
        y = -.0425 if z < 0 else -.108
        strip(bow([(z-.012, y+.004), (z-.013, y-.01), (z, y-.016), (z+.013, y-.01), (z+.012, y+.004)]), .018, .0028, 'stahl')
    rail(-.115, .004, .016)
    node('Magazin_Standard')
    side([(-.15, -.043), (-.046, -.043), (-.046, -.051, .002), (-.15, -.0505, .003)], .022, 'stahl')
    node('Muendung_Standard')
    pipe(-.975, -.878, 0, .0098, 'grau', inner=.0038)
    node('Visier_Standard')
    scope(-.225, .105, .0128, .0235, .0185, (-.105, -.006), .052)
    lathe((0, SIGHT, 0), (0, 0, 1), [(.03, .0135), (.032, .0158), (.05, .0158), (.052, .0135)], 'kunst', 32)
    cyl((.0165, SIGHT, -.06), (1, 0, 0), .0085, .012, 'stahl', 24, .001)
    for n, at in (('Magazin', (0, -.044, -.085)), ('Muendung', (0, 0, -.88)), ('Seite', (-.025, -.012, -.39)), ('Unterlauf', (0, -.044, -.43)), ('Visier', (0, .052, -.055))):
        point('Punkt_' + n, at)
    finish('scharfschuetzengewehr_m40')


def maschinenpistole_m3():
    start()
    b = .03
    turned(b, [(-.34, .0078), (-.155, .0085), (-.15, .0125), (-.128, .0125)], 'grau')
    turned(b, [(-.152, .014), (-.15, .0185), (-.128, .0185), (-.126, .0215)], 'grau')
    for i in range(20):
        a = tau*i/20
        box((.0018, .0018, .018), (cos(a)*.0185, b+sin(a)*.0185, -.139), 'grau', bevel=0)
    # Zwei gepresste Halbschalen mit Naht
    turned(b, [(-.127, .019), (-.123, .0222), (.086, .0222), (.094, .018), (.096, .01)], 'grau', 38)
    for y in (b+.022, b-.0215):
        box((.0035, .003, .205), (0, y, -.018), 'grau', bevel=.0008)
    box((.006, .003, .064), (.014, b+.0185, -.062), 'grau', (0, 0, -.65), .001)
    side([(-.096, b+.006, .004), (-.03, b+.006, .004), (-.03, b+.017, .004), (-.096, b+.017, .004)], .004, 'stahl', .0205, .001)
    for z in (-.088, -.038):
        cyl((.021, b+.019, z), (0, 0, 1), .003, .01, 'blank', 14, .0006)
    # Magazinschacht, Abzugsgehäuse, Griff aus Blech
    side([(-.138, b-.012), (-.08, b-.012), (-.08, -.046, .003), (-.138, -.046, .003)], .033, 'grau', bevel=.002)
    side([(-.141, -.038), (-.077, -.038), (-.077, -.046), (-.141, -.046)], .037, 'grau', bevel=.0015)
    box((.008, .014, .012), (-.019, -.016, -.084), 'blank', bevel=.0016)
    side([(-.082, b-.014), (.082, b-.014), (.074, -.01, .006), (-.082, -.012, .004)], .026, 'grau', bevel=.002)
    guard([(-.052, -.01), (-.05, -.036), (-.032, -.049), (-.002, -.048), (.014, -.036), (.018, -.012)], .013)
    trigger(-.008, -.038)
    side([(.014, -.006), (.058, -.006), (.066, -.04, .02), (.086, -.116, .008), (.048, -.122, .008), (.032, -.05, .02)], .0235, 'grau', bevel=.0055)
    for s in (-1, 1):
        for i in range(6):
            tube([(s*.0115, -.046-i*.0115, .042+i*.003), (s*.0115, -.052-i*.0115, .066+i*.003)], .0013, 'grau', 8)
    # Drahtschaft
    for s in (-1, 1):
        cyl((s*.0195, .008, .06), (0, 0, 1), .0055, .05, 'grau', 18, .001)
        tube([(s*.0195, .008, .02), (s*.0195, .006, .2), (s*.0195, -.002, .285), (s*.0195, -.012, .298), (s*.0195, -.07, .304), (s*.016, -.082, .305), (s*.008, -.086, .305), (0, -.087, .305)], .0036, 'stahl', 12)
    tube([(-.0195, -.004, .289), (.0195, -.004, .289)], .003, 'stahl', 10)
    rail(-.118, -.04, .05, .0095)
    node('Magazin_Standard')
    box_mag(-.038, -.192, -.136, -.084, .026, 'stahl', 0, 2)
    node('Muendung_Standard')
    turned(b, [(-.398, .0045), (-.398, .0078), (-.396, .0088), (-.344, .0088), (-.34, .0078)], 'grau')
    cyl((0, b, -.3982), (0, 0, 1), .0044, .001, 'schwarz', 20)
    node('Visier_Standard')
    side([(-.137, .046), (-.117, .046), (-.122, .078), (-.132, .078)], .009, 'grau')
    box((.0026, .02, .003), (0, SIGHT-.01, -.127), 'grau', bevel=.0003)
    box((.0027, .003, .0032), (0, SIGHT-.0015, -.127), 'korn', bevel=.0002)
    side([(.03, .048), (.064, .048), (.062, .08, .004), (.05, .08, .004)], .014, 'grau')
    notch(.056, .076, .0066, .02, 'grau')
    for n, at in (('Magazin', (0, -.04, -.11)), ('Muendung', (0, b, -.34)), ('Seite', (-.022, .026, -.15)), ('Unterlauf', (0, .012, -.17)), ('Visier', (0, .052, -.08))):
        point('Punkt_' + n, at)
    finish('maschinenpistole_m3')


# ---------------------------------------------------------------- Anbauteile
# Ursprung ist der Befestigungspunkt an der Waffe; die Visierlinie liegt 0,044 über Punkt_Visier.
EYE = .044


def foot(z0, z1, high, wide=.019):
    """Klemmfuß der Visiere mit Rändelschraube."""
    side([(z0, -.004), (z1, -.004), (z1, .006), (z0, .006)], wide+.004, 'stahl', bevel=.001)
    side([(z0+.004, .005), (z1-.004, .005), (z1-.008, high), (z0+.008, high)], wide*.62, 'stahl', bevel=.0015)
    for z in (lerp(z0, z1, .25), lerp(z0, z1, .75)):
        cyl((wide/2+.005, .001, z), (1, 0, 0), .005, .006, 'blank', 20, .0008)


def cross(z, r):
    """Feines Fadenkreuz mit rotem Punkt."""
    box((r*2, .0005, .0005), (0, EYE, z), 'schwarz', bevel=0)
    box((.0005, r*2, .0005), (0, EYE, z), 'schwarz', bevel=0)
    ball((.0016, .0016, .0016), (0, EYE, z), 'punkt', 12, 8)


def visier_rotpunkt():
    start()
    foot(-.03, .03, .03)
    lathe((0, EYE, 0), (0, 0, 1), [(-.036, .0175), (-.034, .0195), (-.02, .0195), (-.018, .0182), (.018, .0182), (.02, .0195), (.034, .0195), (.036, .0175), (.036, .0162), (-.036, .0162)], 'stahl', 40, hollow=True)
    cyl((0, EYE+.0215, .0), (0, 1, 0), .0065, .008, 'blank', 22, .001)
    cyl((.0215, EYE, .0), (1, 0, 0), .0065, .008, 'blank', 22, .001)
    cross(-.01, .0164)
    finish('teile/visier_rotpunkt')


def visier_holo():
    # Offenes Reflexvisier wie an Bordwaffen: Rahmen auf einem Gehäuse
    start()
    foot(-.036, .036, .012, .024)
    side([(-.036, .006), (.036, .006), (.036, .016, .004), (.012, .021, .006), (-.036, .021, .004)], .034, 'stahl', bevel=.002)
    cyl((0, .0145, .037), (0, 0, 1), .007, .006, 'blank', 22, .001)
    for s in (-1, 1):
        side([(-.024, .018), (-.012, .018), (-.014, .069, .004), (-.022, .069, .004)], .0026, 'stahl', s*.0205, .0008)
    side([(-.022, .066), (-.014, .066), (-.014, .0695), (-.022, .0695)], .0436, 'stahl', bevel=.0008)
    ring((0, EYE, -.018), (0, 0, 1), .0075, .0004, 'punkt', 32, 6)
    cross(-.018, .0195)
    for s in (-1, 1):
        screw(s*.0172, .0125, .018, .0036)
    finish('teile/visier_holo')


def tube_sight(name, z0, z1, r, front, back, feet):
    start()
    global SIGHT
    keep, SIGHT = SIGHT, EYE
    scope(z0, z1, r, front, back, feet, 0.)
    SIGHT = keep
    side([(feet[0]-.014, -.004), (feet[1]+.014, -.004), (feet[1]+.014, .003), (feet[0]-.014, .003)], .022, 'stahl', bevel=.001)
    for z in feet:
        tube([(.011, -.0005, z), (.019, -.0005, z), (.022, -.0005, z+.014)], [.0035, .0035, .003], 'blank', 12)
    finish('teile/'+name)


def visier_4x():
    tube_sight('visier_4x', -.085, .066, .0125, .0165, .0155, (-.028, .024))


def visier_8x():
    tube_sight('visier_8x', -.215, .135, .0125, .0215, .018, (-.075, .05))


def tip(z):
    point('Spitze', (0, 0, z))


def can(name, length, r, rings):
    """Schalldämpfer: glattes Rohr mit Rändelringen."""
    start()
    prof = [(-length+.014, 0), (-length+.014, .0055), (-length, .0055), (-length, r-.002), (-length+.002, r)]
    turned(0, prof + [(-.006, r), (-.004, r-.002), (.004, r-.006)], 'stahl', 36)
    for z in rings:
        ring((0, 0, z), (0, 0, 1), r, .0009, 'schwarz', 36, 6)
    for i in range(24):
        a = tau*i/24
        box((.0014, .0014, .016), (cos(a)*r, sin(a)*r, -.017), 'stahl', bevel=0)
    tip(-length)
    finish('teile/'+name)


def schalldaempfer_kurz():
    can('schalldaempfer_kurz', .14, .0175, (-.03, -.034, -.124, -.128))


def schalldaempfer_lang():
    can('schalldaempfer_lang', .24, .0205, (-.03, -.034, -.12, -.124, -.222, -.226))


def muendungsbremse():
    # Zwei Kammern wie bei einer Panzerbüchse
    start()
    turned(0, [(-.084, .005), (-.084, .011), (-.082, .013), (-.066, .013), (-.064, .0105), (-.05, .0105), (-.048, .013), (-.032, .013), (-.03, .0105), (.0, .0105), (.004, .009)], 'stahl', 32)
    for z in (-.057, -.023):
        box((.0225, .0085, .011), (0, 0, z), 'schwarz', bevel=.001)
    for z in (-.074, -.04):
        box((.036, .016, .013), (0, 0, z), 'stahl', bevel=.003)
    cyl((0, 0, -.0842), (0, 0, 1), .0048, .001, 'schwarz', 20)
    tip(-.084)
    finish('teile/muendungsbremse')


def kompensator():
    # Cutts-Kompensator mit Schlitzen oben
    start()
    turned(0, [(-.07, .0052), (-.07, .0095), (-.068, .0115), (-.018, .0115), (-.016, .0128), (.002, .0128), (.004, .01)], 'stahl', 32)
    for i in range(5):
        box((.013, .005, .0042), (0, .0098, -.061+i*.0088), 'schwarz', bevel=.0005)
    cyl((0, 0, -.0702), (0, 0, 1), .005, .001, 'schwarz', 20)
    tip(-.07)
    finish('teile/kompensator')


def clamp():
    side([(-.024, -.006), (.024, -.006), (.022, .004), (-.022, .004)], .026, 'stahl', bevel=.0015)
    for s in (-1, 1):
        screw(s*.013, -.001, .0, .0034)


def vordergriff():
    # Holzgriff mit Fingermulden wie an der Thompson
    start()
    clamp()
    rows = []
    for i in range(33):
        t = i/32
        wave = .0016*cos(t*pi*7)
        r = .0135 + .003*sin(t*pi) + wave*(1 if t < .92 else 0) - (.004 if i in (0, 32) else 0)
        rows.append([(sin(tau*k/26)*r*.9, -.005-t*.1, .002+cos(tau*k/26)*r*1.12 - t*.006) for k in range(26)])
    grid(rows, 'holz')
    cyl((0, -.1055, -.004), (0, 1, 0), .0115, .003, 'stahl', 24, .0008)
    finish('teile/vordergriff')


def winkelgriff():
    start()
    clamp()
    side([(-.052, -.004), (.05, -.004), (.05, -.014, .006), (.03, -.052, .012), (.012, -.056, .01), (-.02, -.026, .03), (-.052, -.012, .006)], .026, 'holz', bevel=.005)
    for s in (-1, 1):
        for z, y in ((-.036, -.0095), (.034, -.014)):
            screw(s*.0135, y, z, .0034)
    finish('teile/winkelgriff')


def zweibein():
    # Ausgestellte Beine mit Füßen
    start()
    side([(-.018, -.016), (.018, -.016), (.016, .004), (-.016, .004)], .028, 'stahl', bevel=.002)
    cyl((0, -.0125, -.0), (0, 0, 1), .0095, .044, 'stahl', 24, .0015)
    for s in (-1, 1):
        a, b = V((s*.008, -.014, .0)), V((s*.074, -.166, -.006))
        tube([a, a.lerp(b, .55)], .0052, 'stahl', 16)
        tube([a.lerp(b, .5), b], .0038, 'blank', 16)
        mid = a.lerp(b, .55)
        lathe(mid, b-a, [(-.006, .0068), (.006, .0068)], 'stahl', 18)
        box((.02, .005, .024), (s*.075, -.1685, -.006), 'stahl', (0, 0, s*.15), .0018)
    tube([(-.02, -.05, -.002), (.02, -.05, -.002)], .002, 'blank', 10)
    finish('teile/zweibein')


def magazin_lang():
    start()
    curved_mag((.006, -.002), .0265, .0285, .23, .42, 'grau', .56)
    finish('teile/magazin_lang')


def magazin_mp_lang():
    start()
    box_mag(.004, -.238, -.025, .025, .0262, 'stahl', 0, 2)
    for i in range(7):
        for s in (-1, 1):
            cyl((s*.0132, -.05-i*.026, 0), (1, 0, 0), .0017, .0008, 'schwarz', 12)
    finish('teile/magazin_mp_lang')


def magazin_trommel():
    start()
    side([(-.029, .006), (.026, .006), (.026, -.05), (-.029, -.05)], .0265, 'stahl', bevel=.002)
    for s in (-1, 1):
        lathe((s*.0, -.1, -.002), (s, 0, 0), [(0, .061), (.021, .061), (.0235, .0585), (.0235, .05), (.0215, .048), (.0215, .02), (.0245, .018), (.0245, 0)], 'stahl', 48)
        for i in range(8):
            a = tau*i/8
            tube([(s*.0215, -.1+sin(a)*.022, -.002+cos(a)*.022), (s*.0215, -.1+sin(a)*.046, -.002+cos(a)*.046)], .0018, 'stahl', 8)
    ring((0, -.1, -.002), (1, 0, 0), .061, .0014, 'schwarz', 56, 6)
    box((.004, .006, .026), (-.0262, -.1, -.002), 'blank', (.6, 0, 0), .0014)
    cyl((-.0255, -.1, -.002), (1, 0, 0), .006, .005, 'blank', 22, .001)
    finish('teile/magazin_trommel')


def strap():
    """Schelle an der linken Seite der Waffe."""
    side([(-.016, -.009), (.016, -.009), (.016, .009), (-.016, .009)], .008, 'stahl', -.001, .0015)


def taschenlampe():
    # Winkellampe der Armee: olivgrünes Gehäuse, Kopf nach vorn
    start()
    strap()
    x = -.021
    lathe((x, 0, 0), (0, 0, 1), [(.05, .0125), (.048, .0145), (-.03, .0145), (-.032, .0135)], 'feldgruen', 32)
    for z in (-.02, .012, .04):
        ring((x, 0, z), (0, 0, 1), .0146, .0009, 'feldgruen', 32, 6)
    lathe((x, 0, 0), (0, 0, 1), [(-.03, .0145), (-.044, .018), (-.07, .018), (-.07, .0155), (-.066, .0145), (-.066, 0)], 'feldgruen', 36)
    cyl((x, 0, -.0665), (0, 0, 1), .0148, .002, 'licht', 32)
    ring((x, 0, -.0695), (0, 0, 1), .0168, .0013, 'blank', 36)
    box((.008, .004, .016), (x, .0155, .004), 'blank', bevel=.0014)
    finish('teile/taschenlampe')


def laser():
    # Kleiner Zielscheinwerfer im Blechgehäuse; sein Strahl beginnt bei (-0,018, 0, -0,045)
    start()
    strap()
    box((.026, .025, .066), (-.0185, 0, -.006), 'grau', bevel=.003)
    turned(0, [(-.0445, .004), (-.0445, .0085), (-.043, .0095), (-.036, .0095)], 'stahl', 26, x=-.018)
    cyl((-.018, 0, -.0447), (0, 0, 1), .0042, .001, 'punkt', 20)
    for z in (-.028, .016):
        for y in (-.008, .008):
            screw(-.0318, y, z, .0022)
    cyl((-.018, .014, .006), (0, 1, 0), .004, .006, 'blank', 18, .001)
    finish('teile/laser')


PARTS = (visier_rotpunkt, visier_holo, visier_4x, visier_8x, schalldaempfer_kurz, schalldaempfer_lang, muendungsbremse, kompensator,
         vordergriff, winkelgriff, zweibein, magazin_lang, magazin_mp_lang, magazin_trommel, taschenlampe, laser)
ALL = (sturmgewehr_stg44, scharfschuetzengewehr_k98, patrone, ladestreifen, maschinenpistole_mp40, karabiner_m1, pistole, raketenwerfer, rakete,
       sturmgewehr_m16, sturmgewehr_ak, scharfschuetzengewehr_m40, maschinenpistole_m3, karabiner_xm177) + PARTS
wanted = os.environ.get('WAFFEN', '').split()  # leer: alle
for build in ALL:
    if not wanted or build.__name__ in wanted:
        build()
