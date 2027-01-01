"""Jäger mit Möwenflügeln, in Blender gebaut: client/models/fahrzeuge/jaeger.glb.

blender -b --factory-startup -P tools/make_fighter.py -- client/models/fahrzeuge/jaeger.glb [jaeger.blend]

Rechnet in Spielkoordinaten (x rechts, y hoch, Nase nach -z), G() setzt auf Blender um. Maße, Flügelknick und
Fahrwerk passen zu fighter.gd (stance, gull_y, PILOT_SEAT) und zu PLANE_PARTS im Server.
Die Farben paint, belly, rudder und mark tauscht fighter.gd je nach Team.
"""
import bpy, math, sys
from mathutils import Vector as V
ARGS = sys.argv[sys.argv.index('--') + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
pi, sin, cos = math.pi, math.sin, math.cos
def G(p): return (p[0], -p[2], p[1])
def lerp(a, b, t): return a + (b - a) * t
def clamp(t, a=0., b=1.): return max(a, min(b, t))
def smooth(t): t = clamp(t); return t * t * (3 - 2 * t)

def mat(name, col, rough=.5, metal=0., alpha=1., emit=0.):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
    lin = [((c + .055) / 1.055) ** 2.4 if c > .04 else c / 12.92 for c in col]
    b.inputs['Base Color'].default_value = (*lin, 1); b.inputs['Roughness'].default_value = rough
    b.inputs['Metallic'].default_value = metal; b.inputs['Alpha'].default_value = alpha
    if emit: b.inputs['Emission Color'].default_value = (*lin, 1); b.inputs['Emission Strength'].default_value = emit
    m.use_backface_culling = name in ('paint', 'belly', 'interior')  # geschlossene Haut, beidseitig gäbe sie Streifen im Schatten
    m.diffuse_color = (*lin, alpha); return m
MATS = {n: mat(n, *a) for n, a in {
    'paint': ((.235, .42, .605), .42), 'belly': ((.56, .64, .71), .5), 'seam': ((.12, .21, .31), .7),
    'dark': ((.09, .09, .1), .5, .3), 'rubber': ((.06, .06, .065), .85), 'steel': ((.62, .64, .66), .32, .9),
    'iron': ((.42, .43, .45), .42, .6), 'interior': ((.3, .37, .26), .7), 'leather': ((.33, .2, .12), .6),
    'white': ((.92, .92, .9), .5), 'mark': ((.753, .149, .114), .5), 'rudder': ((.72, .16, .12), .45), 'yellow': ((.93, .7, .12), .5),
    'glass': ((.72, .86, .92), .04, 0., .1), 'soot': ((.12, .12, .13), .9), 'red': ((.9, .08, .05), .3, 0., 1., 1.5),
    'green': ((.05, .8, .2), .3, 0., 1., 1.5), 'brass': ((.75, .55, .2), .35, .9)}.items()}
body = bpy.data.objects.new('Body', None); bpy.context.collection.objects.link(body)
prop = bpy.data.objects.new('Prop', None); bpy.context.collection.objects.link(prop)
AX = 1.1
prop.parent = body; prop.location = G((0, AX, -2.75))

def add(name, verts, faces, mats, idx=None, parent=body, flat=False, angle=38):
    me = bpy.data.meshes.new(name); me.from_pydata([G(v) for v in verts], [], faces)
    mats = [mats] if isinstance(mats, str) else mats
    for m in mats: me.materials.append(MATS[m])
    if idx: me.polygons.foreach_set('material_index', idx)
    o = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(o); o.parent = parent
    import bmesh
    bm = bmesh.new(); bm.from_mesh(me)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-6)
    if name not in ('Hood', 'Hull', 'Tub') and not name.startswith('seam'): bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces: f.smooth = not flat
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(angle): e.smooth = False
    bm.to_mesh(me); bm.free(); return o

def grid(name, rows, mats, pick=None, skip=None, ring=False, caps=False, **kw):
    n = len(rows[0]); vs = [p for r in rows for p in r]; fs = []; ix = []
    for i in range(len(rows) - 1):
        for j in range(n if ring else n - 1):
            if skip and skip(i, j): continue
            k = (j + 1) % n
            fs.append((i*n+j, i*n+k, (i+1)*n+k, (i+1)*n+j)); ix.append(pick(i, j) if pick else 0)
    if caps: fs += [tuple(range(n))[::-1], tuple((len(rows)-1)*n + j for j in range(n))]; ix += [0, 0]
    return add(name, vs, fs, mats, ix, **kw)

def frame(d):
    d = V(d).normalized(); a = V((0, 1, 0)) if abs(d.y) < .9 else V((1, 0, 0))
    u = d.cross(a).normalized(); return d, u, d.cross(u)
def tube(name, pts, r, m, n=10, **kw):
    pts = [V(p) for p in pts]; rs = r if isinstance(r, (list, tuple)) else [r] * len(pts); rows = []; u = None
    for i, p in enumerate(pts):
        d = (pts[min(i+1, len(pts)-1)] - pts[max(i-1, 0)]).normalized()
        if u is None: _, u, w = frame(d)
        u = (u - d * u.dot(d)).normalized(); w = d.cross(u)
        rows.append([p + (u * cos(2*pi*k/n) + w * sin(2*pi*k/n)) * rs[i] for k in range(n)])
    return grid(name, rows, m, ring=True, caps=True, **kw)
def lathe(name, at, axis, prof, m, n=40, **kw):  # prof: (entlang, radius)
    d, u, w = frame(axis); at = V(at)
    return grid(name, [[at + d*a + (u*cos(2*pi*k/n) + w*sin(2*pi*k/n))*max(r, 1e-4) for k in range(n)] for a, r in prof], m, ring=True, **kw)
def box(name, size, at, m, rot=None, bevel=.012, parent=body):
    bpy.ops.mesh.primitive_cube_add(size=1); o = bpy.context.object; o.name = name
    o.data.transform(__import__('mathutils').Matrix.Diagonal((size[0], size[2], size[1], 1)))
    o.location = G(at); o.parent = parent; o.data.materials.append(MATS[m])
    if rot: o.rotation_euler = rot
    b = o.modifiers.new('b', 'BEVEL'); b.width = min(bevel, min(size) * .45); b.segments = 2
    return o
def spline(keys, z):
    if z <= keys[0][0]: return keys[0][1:]
    if z >= keys[-1][0]: return keys[-1][1:]
    for i in range(len(keys) - 1):
        a, b = keys[i], keys[i+1]
        if z <= b[0]:
            h = b[0] - a[0]; t = (z - a[0]) / h; r = []
            for c in range(1, len(a)):
                def slope(j):
                    if j <= 0 or j >= len(keys) - 1: return 0
                    l = (keys[j][c]-keys[j-1][c])/(keys[j][0]-keys[j-1][0]); q = (keys[j+1][c]-keys[j][c])/(keys[j+1][0]-keys[j][0])
                    return 0 if l * q <= 0 else 2*l*q/(l+q)
                r.append((2*t**3-3*t*t+1)*a[c] + (t**3-2*t*t+t)*h*slope(i) + (3*t*t-2*t**3)*b[c] + (t**3-t*t)*h*slope(i+1))
            return r
def outward(vs, fs, nn):  # nn = Normale am letzten Punkt: Vorderseite dorthin drehen
    a, b, c = (V(vs[i]) for i in fs[-1][:3])
    return fs if (b-a).cross(c-a).dot(nn) > 0 else [f[::-1] for f in fs]
# Naht auf einer Flaeche: fn(p) -> Punkt, entlang der Parameterlinie a..b
def seam(fn, a, b, width=.011, n=24, m='seam', lift=.003, flip=1):
    L = []; R = []; e = 1e-3
    for i in range(n + 1):
        t = i / n; p = (lerp(a[0], b[0], t), lerp(a[1], b[1], t)); q = V(fn(*p))
        du = V(fn(p[0]+e, p[1])) - V(fn(p[0]-e, p[1])); dv = V(fn(p[0], p[1]+e)) - V(fn(p[0], p[1]-e))
        nn = du.cross(dv).normalized() * flip
        tt = (du * (b[0]-a[0]) + dv * (b[1]-a[1])).normalized(); s = tt.cross(nn) * width * (.55 if m == 'seam' else 1) / 2
        L.append(q + nn*lift + s); R.append(q + nn*lift - s)
    vs = L + R; k = n + 1
    return add('seam', vs, outward(vs, [(i, i+1, k+i+1, k+i) for i in range(n)], nn), m)
def decal(fn, c, rad, m, lift, flip=1, n=40, sx=1., sy=1., shape=None, name='seamdecal'):
    vs = []; fs = []; e = 1e-3; rings = 5
    for r in range(rings + 1):
        for k in range(n):
            a = 2*pi*k/n; rr = rad * r / rings * (shape(a) if shape else 1); p = (c[0]+cos(a)*rr*sx, c[1]+sin(a)*rr*sy)
            nn = (V(fn(p[0]+e, p[1]))-V(fn(p[0]-e, p[1]))).cross(V(fn(p[0], p[1]+e))-V(fn(p[0], p[1]-e))).normalized()*flip
            vs.append(V(fn(*p)) + nn*lift)
    for r in range(rings):
        for k in range(n): fs.append((r*n+k, r*n+(k+1)%n, (r+1)*n+(k+1)%n, (r+1)*n+k))
    return add(name, vs, outward(vs, fs, nn), m)

DIAMOND = lambda a: 1 / (abs(cos(a)) + abs(sin(a)))

# ---------- Rumpf
HULL = [(-1.82,.585,1.69,.51,2.),(-1.2,.61,1.72,.48,2.),(-.15,.59,1.73,.5,2.),(.5,.55,1.73,.54,1.95),(1.1,.485,1.80,.6,1.75),(1.6,.405,1.74,.68,1.72),(2.2,.28,1.6,.82,1.8),(2.7,.165,1.45,.98,1.9),(3.02,.05,1.33,1.12,2.)]
def hull(z, a, off=0.):  # a = Winkel ab Oberkante nach rechts
    w, top, bot, n = spline(HULL, z); c = 1.12; s, k = sin(a), cos(a); h = (top - c) if k >= 0 else (c - bot); n = n if k >= 0 else 2.
    f = (abs(s)**n + abs(k)**n) ** (-1 / n)
    return (s*f*(w-off), c + k*f*(h-off), z)
NA = 64; OPEN = 6; TH = 2*pi*OPEN/NA; C0, C1 = -.15, 1.05
zs = sorted(set([round(-1.82 + 4.84*i/66, 4) for i in range(67)] + [C0, C1]))
isopen = lambda i, j: C0 <= (zs[i]+zs[i+1])/2 <= C1 and (j < OPEN or j >= NA - OPEN)
def hullpick(i, j):
    a = 2*pi*(j+.5)/NA; return 1 if cos(a) < -.45 else 0
rows = [[hull(z, 2*pi*j/NA) for j in range(NA)] for z in zs]
# rückwärts herum, damit die Vorderseite außen liegt
grid('Hull', [w[::-1] for w in rows], ['paint', 'belly'], lambda i, j: hullpick(i, (NA-2-j) % NA), lambda i, j: isopen(i, (NA-2-j) % NA), ring=True)
add('HullEnd', rows[-1], [tuple(range(NA))], 'paint')
for z in (-1.35, -.62, 1.2, 1.75, 2.3):
    seam(hull, (z, TH if C0 <= z <= C1 else 0), (z, 2*pi), n=60)
for a in (.95, 1.95, 2*pi-.95, 2*pi-1.95): seam(hull, (-1.75, a), (2.75, a), n=50)
for sd in (1, -1):  # Wartungsklappen, Trittstufe
    for (z0, z1, a0, a1) in ((-1.2, -.8, 1.15, 1.65),):
        for p, q in (((z0,a0),(z1,a0)), ((z1,a0),(z1,a1)), ((z1,a1),(z0,a1)), ((z0,a1),(z0,a0))): seam(hull, (p[0], p[1]*sd), (q[0], q[1]*sd), .008, 8)
        for z in (z0+.03, z1-.03):
            for a in (a0+.05, a1-.05): decal(hull, (z, a*sd), .009, 'steel', .004, n=8, sy=2)
    decal(hull, (1.47, 1.25*sd), .19, 'white', .0045, sy=1/.47, name='seamOurs')
    decal(hull, (1.47, 1.25*sd), .085, 'paint', .0065, sy=1/.47, name='seamOurs')
    decal(hull, (1.47, 1.25*sd), .21, 'mark', .0045, sy=1/.47, shape=DIAMOND, name='seamTheirs')

# Cockpitwanne
tz = [z for z in zs if C0-1e-6 <= z <= C1+1e-6]
grid('Tub', [[hull(z, 2*pi*j/NA, .012) for j in range(NA)] for z in tz], 'interior', skip=lambda i, j: j < OPEN or j >= NA-OPEN, ring=True)
add('BulkF', [hull(C0, 2*pi*j/NA, .012) for j in range(NA)], [tuple(range(NA))], 'dark')
add('BulkB', [hull(C1, 2*pi*j/NA, .012) for j in range(NA)], [tuple(range(NA))], 'interior')
box('Floor', (.72, .03, 1.18), (0, 1.0, .45), 'interior')
rim = [hull(C0, TH*(k/8-1), -.004) for k in range(17)] + [hull(z, TH, -.004) for z in tz[1:-1]] + [hull(C1, TH*(1-k/8), -.004) for k in range(17)] + [hull(z, -TH, -.004) for z in tz[::-1][1:]]
tube('Rim', rim, .016, 'rubber', 8)
# Brett mit Anzeigen, Visier, Sitz, Knueppel, Seitenpulte
box('Panel', (.62, .3, .03), (0, 1.47, -.1), 'dark', bevel=.03)
for x, y, r in ((-.2,1.52,.05),(-.07,1.53,.055),(.07,1.53,.055),(.2,1.52,.05),(-.14,1.41,.04),(0,1.41,.045),(.14,1.41,.04)):
    lathe('Dial', (x, y, -.085), (0,0,1), [(0,r),(.014,r),(.014,r*.84),(.006,r*.82)], 'steel', 20)
    lathe('Face', (x, y, -.085), (0,0,1), [(.007,r*.84),(.007,0)], 'rubber', 20)
    tube('Hand', [(x, y, -.074), (x+r*.5*sin(x*20), y+r*.6, -.074)], .004, 'yellow', 5)
box('Sight', (.09, .07, .1), (0, 1.68, -.12), 'dark', bevel=.015)
box('SightGlass', (.1, .1, .006), (0, 1.76, -.1), 'glass', rot=(-.5, 0, 0), bevel=.002)
box('SeatPan', (.4, .07, .4), (0, 1.14, .66), 'iron', bevel=.03); box('Cushion', (.34, .06, .34), (0, 1.19, .65), 'leather', bevel=.028)
box('SeatBack', (.4, .5, .05), (0, 1.36, .9), 'iron', rot=(-.12, 0, 0), bevel=.022); box('BackPad', (.32, .36, .05), (0, 1.38, .86), 'leather', rot=(-.12, 0, 0), bevel=.022)
box('Headrest', (.2, .13, .06), (0, 1.7, .99), 'leather', bevel=.028)
for s in (1, -1):
    box('Console', (.1, .12, .8), (.4*s, 1.3, .35), 'dark', bevel=.02)
    for k in range(4): tube('Switch', [(.38*s, 1.36, .1+k*.09), (.37*s, 1.395, .1+k*.09)], .007, 'steel' if k % 2 else 'red', 6)
    tube('Belt', [(.09*s, 1.62, .87), (.1*s, 1.4, .825), (.11*s, 1.22, .76)], .012, 'white', 6)
tube('Stick', [(0, 1.0, .32), (0, 1.15, .33), (0, 1.3, .27)], .014, 'iron', 8); tube('Grip', [(0, 1.28, .278), (0, 1.38, .25)], [.022, .026], 'rubber', 10)
tube('Throttle', [(-.37, 1.35, .32), (-.36, 1.44, .28)], .01, 'steel', 8); lathe('Knob', (-.36, 1.45, .28), (0,1,0), [(-.02,0),(-.014,.014),(0,.02),(.014,.014),(.02,0)], 'red', 12)

# ---------- Haube
F0, F1 = -.68, 1.17
HOOD = [(F0, 1.735), (-.45, 1.83), (-.15, 1.95), (.3, 2.02), (.75, 1.98), (F1, 1.83)]
def hood(z, t):  # t 0..1 von links nach rechts
    th = TH * 1.03 * math.sqrt(clamp((z - F0) / .5)) if z < F0 + .5 else TH * 1.03
    bx, by, _ = hull(z, th, -.006); top = spline(HOOD, z)[0]; a = pi * (1 - t); c, s = cos(a), sin(a); e = .84
    return (bx * math.copysign(abs(c)**e, c), by + max(top - by, .003) * abs(s)**e, z)
hz = [F0 + (F1-F0) * i / 40 for i in range(41)]
grid('Hood', [[hood(z, t/28) for t in range(29)] for z in hz], 'glass')
for z, r in ((-.15, .017), (.28, .013), (.72, .013), (F1, .02)): tube('HoodFrame', [hood(z, t/28) for t in range(29)], r, 'paint', 8)
for t in (0, 1): tube('HoodFrame', [hood(z, t) for z in hz], .016, 'paint', 8)
for t in (.3, .7): tube('HoodFrame', [hood(F0 + (.53)*i/12, t) for i in range(13)], .012, 'paint', 8)
tube('HoodFrame', [hood(-.15 + (F1+.15)*i/24, .5) for i in range(25)], .01, 'paint', 8)

# ---------- Motor und Haube
lathe('Cowl', (0, AX, 0), (0,0,1), [(-2.3,.5),(-2.5,.475),(-2.62,.475),(-2.67,.5),(-2.685,.525),(-2.67,.555),(-2.6,.595),(-2.45,.635),(-2.25,.66),(-2.0,.67),(-1.86,.667),(-1.86,.64),(-2.1,.63)], 'paint', 64)
for z, r in ((-2.47, .632), (-2.02, .671)): lathe('seamring', (0, AX, z), (0,0,1), [(0, r+.002), (.01, r+.0035)], 'seam', 64)
lathe('CowlDark', (0, AX, 0), (0,0,1), [(-2.3,.505),(-2.12,.56),(-2.12,0)], 'soot', 40)
for k in range(18):  # Kuehlklappen
    a0, a1 = 2*pi*(k+.015)/18, 2*pi*(k+.985)/18
    rw = lambda r, z: [(sin(lerp(a0,a1,t/4))*r, AX+cos(lerp(a0,a1,t/4))*r, z) for t in range(5)]
    grid('Flap', [rw(.666,-1.88), rw(.69,-1.68), rw(.68,-1.675), rw(.645,-1.87)], ['paint'], caps=False)
lathe('FlapDark', (0, AX, 0), (0,0,1), [(-1.87,.65),(-1.74,.64),(-1.73,.56)], 'soot', 40)
lathe('Crank', (0, AX, 0), (0,0,1), [(-2.66,.1),(-2.64,.13),(-2.58,.15),(-2.54,.2),(-2.44,.235),(-2.3,.245),(-2.12,.25)], 'iron', 36)
for row, (z, m) in enumerate(((-2.42, 'iron'), (-2.24, 'iron'))):
    for k in range(9):
        a = 2*pi*(k + row*.5)/9; d = (sin(a), cos(a), 0); prof = [(.2, .062)]
        for f in range(7): r = .235 + f*.03; prof += [(r,.058),(r,.082),(r+.012,.082),(r+.012,.058)]
        prof += [(.45,.062),(.47,.05),(.475,0)]
        lathe('Cyl', (0, AX, z), d, prof, m, 14)
        if not row:
            for s in (-1, 1):
                t = V((cos(a), -sin(a), 0))*.035*s; tube('Push', [V((0,AX,z-.07))+V(d)*.2+t, V((0,AX,z-.07))+V(d)*.45+t*1.4], .009, 'steel', 6)
for k in range(9): a = 2*pi*(k+.5)/9; lathe('Bolt', (sin(a)*.18, AX+cos(a)*.18, -2.575), (0,0,-1), [(0,.016),(.02,.016),(.02,0)], 'steel', 6)
for s in (1, -1):  # Auspuff
    for k, a in enumerate((1.75, 2.0, 2.25)):
        p = V(hull(-1.7, a*s)); d = (p - V((0, 1.12, -1.7))).normalized()
        tube('Exhaust', [p - d*.05, p + d*.045 + V((0,0,.06)), p + d*.06 + V((0,0,.2))], [.045, .045, .04], 'iron', 12)
        seam(hull, (-1.5, a*s), (-.75, (a+.05)*s), .05, 10, 'soot', .0022)
# ---------- Propeller (eigener Ursprung)
lathe('Spinner', (0,0,0), (0,0,1), [(.06,.17),(.02,.205),(-.06,.21),(-.16,.19),(-.27,.145),(-.36,.085),(-.41,.035),(-.42,0)], 'rudder', 40, parent=prop)
lathe('SpinBack', (0,0,0), (0,0,1), [(.06,.17),(.06,.05),(.1,.05)], 'iron', 30, parent=prop)
lathe('SpinRing', (0,0,0), (0,0,1), [(-.075,.2085),(-.07,.2125),(-.055,.2125),(-.05,.209)], 'steel', 40, parent=prop)
BL = [(.15,.07,.07,0),(.26,.085,.06,.1),(.42,.17,.042,.6),(.65,.235,.032,.8),(.9,.245,.024,.9),(1.15,.225,.018,.95),(1.35,.175,.013,.97),(1.45,.1,.009,1.),(1.48,.03,.004,1.)]
AF = [(1,0),(.7,.45),(.35,.95),(.12,.75),(0,0),(.12,-.45),(.35,-.5),(.7,-.25)]
for b in range(3):
    th = 2*pi*b/3; rows = []; rr = [.15 + 1.33*i/34 for i in range(35)]
    for r in rr:
        ch, tk, fl, _ = (*spline(BL, r), 0); tw = lerp(1.05, .38, smooth((r-.15)/1.3)); rw = []
        for k in range(16):
            a = 2*pi*k/16; ex, ey = cos(a)*ch/2, sin(a)*tk/2*(1 - .35*cos(a)*fl)
            x, zz = ex*cos(tw) - ey*sin(tw), ex*sin(tw) + ey*cos(tw)
            rw.append((x*cos(th) - r*sin(th), x*sin(th) + r*cos(th), zz - .05))
        rows.append(rw)
    grid('Blade', rows, ['dark', 'yellow'], lambda i, j: int(rr[i] > 1.3), ring=True, caps=True, parent=prop)

# ---------- Tragflaechen
def gull(x):
    k = 1.55
    if x < k: return lerp(1.05, .72, smooth(x/k))
    return .72 + .34*sin((x-k)/(3.95-k)*pi/2)
def wing(x):
    f = (x-.3)/3.65; ch = lerp(1.85, 1.3, f); ch += .22*max(0, 1-(x-.3)/.7)**2
    if x > 2.8: ch *= math.sqrt(max(0, 1-((x-2.8)/1.15)**2))
    ch = max(ch, .03); return ch, -.4-.3*ch, lerp(.3, .12, f)*min(1, ch/.75)
def foil(u, up):
    t = 5*(.2969*math.sqrt(u)-.126*u-.3516*u*u+.2843*u**3-.1036*u**4); return t*(1.22 if up else -.72)
def wtop(x, u): c, l, t = wing(abs(x)); u = clamp(u); return (x, gull(abs(x)) + foil(u, True)*t, l+u*c)
def wbot(x, u): c, l, t = wing(abs(x)); u = clamp(u); return (x, gull(abs(x)) + foil(u, False)*t, l+u*c)
xs = [.3 + 3.65*(1-(1-i/60)**1.5) for i in range(61)]; us = [(1-cos(pi*i/16))/2 for i in range(17)]
for s in (1, -1):
    rows = [[wtop(x*s, u) for u in us[::-1]] + [wbot(x*s, u) for u in us[1:]] for x in xs]
    grid('Wing', rows, ['paint', 'belly'], lambda i, j: int(j >= 17), ring=True, caps=True)
    for fn, fl in ((wtop, -s), (wbot, s)):
        fl = -1 if fn is wtop else 1
        seam(fn, (1.75*s, .76), (2.62*s, .76), .016, 20, flip=fl); seam(fn, (2.68*s, .76), (3.6*s, .74), .016, 24, flip=fl)
        seam(fn, (.68*s, .78), (1.66*s, .76), .016, 20, flip=fl)
        for x, a in ((.68,.78),(1.66,.76),(1.75,.76),(2.62,.76),(2.68,.76),(3.6,.74)): seam(fn, (x*s, a), (x*s, .985), .012, 6, flip=fl)
        seam(fn, (1.72*s, .03), (1.72*s, .74), .014, 20, flip=fl); seam(fn, (.7*s, .32), (3.5*s, .32), .007, 40, flip=fl)
        for x in (1.1, 2.75, 3.3): seam(fn, (x*s, .06), (x*s, .74), .007, 18, flip=fl)
    for p, q in (((1.9,.38),(2.5,.38)),((2.5,.38),(2.5,.62)),((2.5,.62),(1.9,.62)),((1.9,.62),(1.9,.38))): seam(wtop, (p[0]*s,p[1]), (q[0]*s,q[1]), .009, 12, flip=-1)
    for x in (1.95, 2.2, 2.45):
        for u in (.4, .6): decal(wtop, (x*s, u), .011, 'steel', .004, -1, 8, 1, .65)
    mx = 2.78; ch = wing(mx)[0]
    decal(wtop, (mx*s, .5), .3, 'white', .005, -1, 48, 1, 1/ch, name='seamOurs'); decal(wtop, (mx*s, .5), .13, 'paint', .007, -1, 36, 1, 1/ch, name='seamOurs')
    decal(wtop, (mx*s, .5), .36, 'mark', .005, -1, 48, 1, 1/ch, shape=DIAMOND, name='seamTheirs')
    for k, x in enumerate((1.98, 2.1, 2.22)):  # Bordwaffen
        y = gull(x)+.005; l = wing(x)[1]; lathe('Port', (x*s, y, l+.03), (0,0,-1), [(0,.045),(.05,.043),(.055,.03),(.02,.026)], 'iron', 16)
        lathe('Gun', (x*s, y, l), (0,0,-1), [(0,.02),(.09+.03*(k==1),.02),(.1+.03*(k==1),.024),(.16+.03*(k==1),.024),(.16+.03*(k==1),.012),(.1,.012)], 'dark', 12)
    # Oelkuehler-Einlass in der Fluegelwurzel
    lp = []; sl = []
    for k in range(40):
        a = 2*pi*k/40; x = .93 + .2*math.copysign(abs(cos(a))**.6, cos(a)); dy = .062*math.copysign(abs(sin(a))**.6, sin(a)); lp.append((x*s, gull(x)+.015+dy, wing(x)[1]-.012+abs(dy)*.35))
    tube('Intake', lp + lp[:1], .014, 'paint', 8); add('IntakeDark', [(p[0], p[1], p[2]-.001) for p in lp], [tuple(range(40))], 'soot')
    for k in range(6): x = .8+.052*k; tube('Vane', [(x*s, gull(x)-.045, wing(x)[1]-.002), (x*s, gull(x)+.075, wing(x)[1]-.002)], .005, 'iron', 6)
    # Lichter, Staurohr
    lathe('Lamp', (3.86*s, gull(3.86), -.52), (s, 0, 0), [(0,.03),(.03,.03),(.055,.02),(.065,0)], 'green' if s > 0 else 'red', 14)
    if s < 0: tube('Pitot', [(-3.3, gull(3.3)-.04, -.6), (-3.3, gull(3.3)-.1, -.66), (-3.3, gull(3.3)-.1, -1.02)], [.014, .012, .008], 'steel', 8)
    # ---------- Fahrwerk
    kx = 1.55; foot = V((1.63*s, .06, -.62)); top = V((kx*s, gull(kx)+.02, -.5)); d = foot - top
    tube('Oleo', [top, top+d*.55], .06, 'iron', 18); tube('OleoRing', [top+d*.53, top+d*.58], .07, 'dark', 18); tube('Piston', [top+d*.55, foot+V((0,.1,0))], .036, 'steel', 16)
    tube('Axle', [foot+V((0,.1,0)), foot, foot+V((.13*s,0,0))], .036, 'iron', 14)
    for q in (0, 1): a = top+d*.57; b = foot+V((0,.09,0)); mid = (a+b)/2+V((0,0,.13)); tube('Link', [a, mid] if not q else [mid, b], .015, 'steel', 8)
    tube('Brace', [(kx*s, gull(kx)-.02, -.12), top+d*.5], .026, 'steel', 12); tube('Hose', [top+V((-.05*s,-.05,-.03)), top+d*.5+V((-.1*s,0,-.06)), foot+V((-.02*s,.05,-.05))], .009, 'rubber', 8)
    wc = foot + V((.1*s, 0, 0)); R = .27
    lathe('Tyre', wc, (1,0,0), [(-.055,.15),(-.078,.17),(-.085,.205),(-.074,.245),(-.05,.264),(-.032,.269),(-.03,.26),(-.022,.26),(-.02,.27),(.02,.27),(.022,.26),(.03,.26),(.032,.269),(.05,.264),(.074,.245),(.085,.205),(.078,.17),(.055,.15)], 'rubber', 48)
    lathe('Wheel', wc, (s,0,0), [(-.05,0),(-.05,.15),(-.062,.158),(.062,.158),(.064,.145),(.035,.135),(.028,.075),(.05,.055),(.075,.05),(.08,0)], 'steel', 32)
    for k in range(8): a = 2*pi*k/8; lathe('Hole', wc+V((.0335*s, sin(a)*.105, cos(a)*.105)), (s,0,0), [(0,.02),(.001,0)], 'soot', 12)
    g = []  # eine gewoelbte Klappe innen am Federbein
    for i in range(11):
        y = lerp(.13, gull(kx)-.06, i/10); w = .24*(1-.3*(1-i/10)**2)
        g.append([((kx-.13+.05*(2*j/8-1)**2)*s, y, lerp(-.60, -.52, i/10)+(2*j/8-1)*w) for j in range(9)])
    o = grid('Door', g, 'paint'); m = o.modifiers.new('s', 'SOLIDIFY'); m.thickness = .02; m.offset = 0
    for t in (.2, .5): tube('Hinge', [V(((kx-.13)*s, (top+d*t).y, (top+d*t).z)), top+d*t], .014, 'steel', 8)
# ---------- Leitwerk
def tail(name, half, root, thick, at, vert, s, rm):
    def fn(f, u, up=1):
        f = clamp(f, 0, 1); ch = max(root*math.sqrt(max(0, 1-f**2.3)), .02); t = thick*(1-.5*f)*min(1, ch/(root*.5)); y = (1 if up > 0 else -1)*foil(clamp(u), True)*t/1.22*1.1; z = at[2]-ch+u*ch
        return (at[0]+y, at[1]+f*half, z) if vert else (at[0]+f*half*s, at[1]+y, z)
    fs = [sin(i/26*pi/2) for i in range(27)]
    rows = [[fn(f, u, 1) for u in us[::-1]] + [fn(f, u, -1) for u in us[1:]] for f in fs]
    uu = us[::-1]; grid(name, rows, ['paint', rm], lambda i, j: int((uu[j] if j < 16 else us[min(j-15, 16)]) > .66), ring=True, caps=True)
    for up in (1, -1):
        g = lambda f, u: fn(f, u, up); fl = up if vert else -up*s; fl = -fl if vert else fl
        for fl2 in (fl,):
            seam(g, (.1, .62), (.88, .62), .015, 24, flip=fl2); seam(g, (.1, .62), (.1, .98), .012, 8, flip=fl2)
            seam(g, (.18, .82), (.5, .82), .008, 10, flip=fl2)
    return fn
tail('Fin', 1.05, 1.15, .13, (0, 1.25, 3.02), True, 1, 'rudder')
for s in (1, -1): tail('Stab', 1.5, .95, .11, (0, 1.24, 2.97), False, s, 'paint')
fl = []
for i in range(17):  # Kamm vor der Flosse
    z = lerp(1.35, 2.35, i/16); b = hull(z, 0)[1]-.03; h = .03+.3*smooth(i/16)**1.4; w = .05
    fl.append([(-w, b, z), (-w*.6, b+h*.6, z), (-w*.25, b+h*.93, z), (0, b+h, z), (w*.25, b+h*.93, z), (w*.6, b+h*.6, z), (w, b, z)])
grid('Fillet', fl, 'paint')
# Spornrad
tw = V((0, .62, 2.7)); tube('TailLeg', [(0, 1.05, 2.5), (0, .86, 2.6), tw+V((0,.17,-.02))], [.04,.036,.03], 'steel', 14)
for s in (1, -1): tube('Fork', [tw+V((0,.17,-.02)), tw+V((.055*s,.13,-.01)), tw+V((.055*s,0,0))], .014, 'iron', 10)
lathe('TailTyre', tw, (1,0,0), [(-.03,.07),(-.036,.1),(-.028,.128),(0,.14),(.028,.128),(.036,.1),(.03,.07)], 'rubber', 32); lathe('TailHub', tw, (1,0,0), [(-.045,0),(-.045,.03),(-.03,.075),(.03,.075),(.045,.03),(.045,0)], 'steel', 20)
# Antenne
tube('Mast', [(0, 1.78, 1.3), (0, 2.16, 1.36)], [.018, .009], 'dark', 8); tube('Wire', [(0, 2.15, 1.36), (0, 2.2, 2.1), (0, 2.27, 2.75)], .004, 'dark', 5)
lathe('TailLamp', (0, 1.2, 3.0), (0,0,1), [(0,.03),(.03,.026),(.045,0)], 'white', 12)

# ---------- zusammenfassen: je Elternteil ein Netz, Haube getrennt
bpy.context.view_layer.update()
dg = bpy.context.evaluated_depsgraph_get()
groups = {}
for o in [o for o in bpy.data.objects if o.type == 'MESH']:
    me = bpy.data.meshes.new_from_object(o.evaluated_get(dg)); me.transform(o.matrix_local)
    key = (o.parent.name, 'Hood' if o.name.startswith('Hood') else 'Ours' if 'Ours' in o.name else 'Theirs' if 'Theirs' in o.name else 'Inlay' if o.name.startswith(('seam', 'Tub')) else 'Mesh'); groups.setdefault(key, []).append(me)
for o in [o for o in bpy.data.objects if o.type == 'MESH']: bpy.data.objects.remove(o)
for (par, kind), ms in groups.items():
    objs = []
    for m in ms: o = bpy.data.objects.new('t', m); bpy.context.collection.objects.link(o); objs.append(o)
    for o in bpy.context.selected_objects: o.select_set(False)
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]; bpy.ops.object.join(); j = bpy.context.object
    j.name = kind if par == 'Body' else 'PropMesh'; j.parent = bpy.data.objects[par]; bpy.ops.object.material_slot_remove_unused()
tris = {o.name: sum(len(p.vertices)-2 for p in o.data.polygons) for o in bpy.data.objects if o.type == 'MESH'}
print('DREIECKE', tris, sum(tris.values()))
for o in bpy.data.objects: o.select_set(True)
bpy.ops.export_scene.gltf(filepath=ARGS[0], export_format='GLB', use_selection=True)
sys.path.insert(0, __import__('os').path.dirname(__import__('os').path.abspath(__file__)))
__import__('merge_surfaces').merge(ARGS[0])
if len(ARGS) > 1: bpy.ops.wm.save_as_mainfile(filepath=ARGS[1])
