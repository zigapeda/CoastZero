"""Bäume, Palme und Büsche der Konzeptkarte. Ziel: client/models/kulisse.
baum_0…3 und busch_0…3: Netze Holz (Surfaces.baked), Kern (Surfaces.foliage) und Blatt (Surfaces.leaves); palme: Holz und Blatt.
Blätter sind einzelne offene Flächen mit eigenen Farben; UV.y = 1 lässt sie im Wind wiegen.
"""
import os, random, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit
from kit import *
from mathutils import noise

CROWN, BUSH = 5.3, 1.5
rgb = lambda h: V([int(h[i:i+2], 16)/255 for i in (0, 2, 4)])
unit = lambda r: V((r.gauss(0, 1), r.gauss(0, 1), r.gauss(0, 1))).normalized()
UP = V((0, 1, 0))


class Leaves:
    def __init__(self): self.v, self.f, self.n, self.c = [], [], [], []

    def leaf(self, p, along, wide, out, size, tint, normal, slim=.27, curl=.1):
        """Blatt aus vier Dreiecken: Mittelrippe liegt tiefer als die Ränder, die Spitze hängt."""
        k = len(self.v); o = out*size
        self.v += [p - along*size*.5, p - wide*size*slim - along*size*.08 + o*.07, p + wide*size*slim - along*size*.08 + o*.07, p - along*size*.02, p + along*size*.5 - o*curl]
        for tri, sh in (((0, 1, 3), .84), ((0, 3, 2), .9), ((1, 4, 3), 1.03), ((3, 4, 2), 1.1)): self.face([k + i for i in tri], normal, tint*sh)

    def face(self, idx, normal, tint): self.f.append(idx); self.n.append(normal); self.c.append(tint)

    def build(self, name):
        me = bpy.data.meshes.new(name); me.from_pydata([G(p) for p in self.v], [], self.f)
        col = me.color_attributes.new('Col', 'FLOAT_COLOR', 'CORNER'); uv = me.uv_layers.new(name='UV'); ns = []
        for p in me.polygons:
            for i in p.loop_indices: col.data[i].color = (*[max(0, min(1, x)) for x in self.c[p.index]], 1); uv.data[i].uv = (0, 0); ns.append(G(self.n[p.index]))
            p.use_smooth = True
        me.normals_split_custom_set(ns); o = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(o); me.materials.append(bpy.data.materials.new('blatt')); return len(self.f)


def foliage(name, parts, count, long, tints, seed):
    rng = random.Random(seed); out = Leaves(); w = [s.x*s.y for _, s in parts]; lo = min(c.y - s.y for c, s in parts); hi = max(c.y + s.y for c, s in parts); n = 0
    while n < count:
        c, s = part = rng.choices(parts, w)[0]; d = unit(rng); p = c + V((d.x*s.x, d.y*s.y, d.z*s.z))*rng.uniform(.84, 1.07)
        if p.y < .03 or any(q is not part and V(((p - q[0]).x/q[1].x, (p - q[0]).y/q[1].y, (p - q[0]).z/q[1].z)).length < .85 for q in parts): continue
        n += 1; along = (d.cross(unit(rng)).normalized() + d*rng.uniform(.1, .7) - UP*.35).normalized(); wide = Matrix.Rotation(rng.uniform(-.6, .6), 3, along) @ along.cross(d).normalized()
        light = clamp((p.y - lo)/(hi - lo)*.55 + max(d.y, 0)*.45 + rng.uniform(-.16, .16)); t = tints[0].lerp(tints[1], light*2) if light < .5 else tints[1].lerp(tints[2], light*2 - 1)
        out.leaf(p, along, wide, d, long*rng.uniform(.75, 1.25), t, (d + UP*.35).normalized())
    return out.build(name)


clamp = lambda x: max(0., min(1., x))


def lump(c, s, color='leaf_dark'):
    """Lockerer Laubballen im Inneren der Krone."""
    bm = bmesh.new(); bmesh.ops.create_icosphere(bm, subdivisions=3, radius=1); vs = []
    for v in bm.verts: d = v.co.normalized(); k = .85*(1 + .16*noise.noise(d*2.3 + c)); vs.append(c + V((d.x*s.x, d.y*s.y, d.z*s.z))*k)
    fs = [[v.index for v in f.verts] for f in bm.faces]; bm.free(); add(vs, fs, color, angle=80)


def limb(pts, r0, r1, n=10, rough=.1):
    """Ast oder Stamm mit unrunder, längs gefurchter Rinde."""
    pts = [V(p[1:]) for p in soft([[i, *p] for i, p in enumerate(pts)], 5)]; rows = []; u = None
    for i, p in enumerate(pts):
        d = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized(); u = frame(d)[1] if u is None else (u - d*u.dot(d)).normalized(); w = d.cross(u); r = lerp(r0, r1, (i/(len(pts) - 1))**.8)
        rows.append([p + (u*cos(a) + w*sin(a))*r*(1 + rough*noise.noise(V((cos(a)*2.2, sin(a)*2.2, p.y*.9))) + rough*.5*(k % 2)) for k, a in ((k, tau*k/n) for k in range(n))])
    grid(rows, 'bark', angle=60)


def write(name, leaves):
    save(name); print('BLATT', name, leaves)


def baum(k):
    clear(); rng = random.Random(900 + k); node('Holz'); H = 6.
    parts = [(V((0, 5.7, 0)), V((2.3, 1.75, 2.3))), (V((rng.uniform(-.5, .5), 7.25, rng.uniform(-.5, .5))), V((1.75, 1.25, 1.75)))]; t0 = rng.random()*tau
    for i in range(7): a = t0 + i*tau/7 + rng.uniform(-.25, .25); w = rng.uniform(1.1, 1.6); parts.append((V((cos(a)*2.15, rng.uniform(4.5, 6.4), sin(a)*2.15)), V((w, w*.75, w))))
    bend = [V((rng.uniform(-.1, .1), 0, rng.uniform(-.1, .1))) for _ in range(5)]
    limb([(0, -.5, 0), V((0, 1.2, 0)) + bend[0], V((0, 2.8, 0)) + bend[1], V((0, 4.4, 0)) + bend[2], V((0, 6.4, 0)) + bend[3]*2], .43, .17, 20, .13)
    for i in range(6):  # Wurzelanläufe
        a = tau*i/6 + rng.uniform(-.3, .3); d = V((cos(a), 0, sin(a))); l = rng.uniform(.75, 1.15); limb([d*.12 + UP*.95, d*.36 + UP*.32, d*l*.75 + UP*.03, d*l*1.15 - UP*.28], .2, .07, 8)
    for c, s in parts[2:]:
        h = rng.uniform(3.2, 4.5); q = V((0, h, 0)) + bend[2]*.8; mid = q.lerp(c, .5) + V((0, -.15, 0)); limb([q - (c - q).normalized()*.05, mid, c], .15, .05, 9)
        for _ in range(2): e = c + V((unit(rng).x*s.x, abs(unit(rng).y)*s.y*.5, unit(rng).z*s.z))*.6; limb([mid.lerp(c, .3), mid.lerp(e, .6), e], .06, .02, 6)
    limb([V((0, 6.2, 0)) + bend[3]*2, parts[1][0]], .17, .05, 9)
    a = rng.random()*tau; d = V((cos(a), 0, sin(a))); limb([UP*2.5 + d*.2, UP*2.75 + d*.55, UP*2.85 + d*.72], .09, .07, 8)  # abgebrochener Ast
    node('Kern')
    for c, s in parts: lump(c, s)
    tint = ['1f4712', '3b7420', '74a63a'] if k % 2 == 0 else ['1d4016', '306424', '5f9138']
    write(f'baum_{k}', foliage('Blatt', parts, 1150, .6, [rgb(h) for h in tint], k))


def busch(k):
    clear(); rng = random.Random(300 + k); node('Holz'); parts = [(V((0, .75, 0)), V((1.05, .9, .95)))]; t0 = rng.random()*tau
    for i in range(4): a = t0 + i*tau/4 + rng.uniform(-.4, .4); w = rng.uniform(.6, .85); parts.append((V((cos(a)*.8, rng.uniform(.4, .75), sin(a)*.8)), V((w, w*.9, w))))
    for c, s in parts:
        for _ in range(2): e = c + V((rng.uniform(-.3, .3), rng.uniform(.1, .4), rng.uniform(-.3, .3))); limb([(0, -.15, 0), e*.5 - UP*.03, e], .05, .012, 5)
    node('Kern'); lump(parts[0][0]*1., parts[0][1]*1.)
    tint = ['2c6419', '52942c', '8fc04c'] if k % 2 == 0 else ['2f6320', '478433', '7bab4d']
    write(f'busch_{k}', foliage('Blatt', parts, 420, .3, [rgb(h) for h in tint], 50 + k))


def palme():
    """Stamm 8,5 m hoch und gerade, das Spiel neigt ihn; Krone um ihren Ansatz bei 0 (Netz Blatt)."""
    clear(); node('Holz'); rng = random.Random(5); rows = []; n = 20; T = 34
    for i in range(T*3 + 1):
        y = -.5 + 9.*i/(T*3); t = clamp(y/8.5); r = lerp(.3, .17, t**.7) + .16*math.exp(-max(y + .3, 0)*2.6); r *= 1 + (.07, .0, -.035)[i % 3]
        rows.append([(cos(a)*r*(1 + .03*noise.noise(V((cos(a)*2, sin(a)*2, y*2)))), y + (.03*sin(a*2 + i) if i % 3 == 0 else 0), sin(a)*r) for a in (tau*k/n for k in range(n))])
    grid(rows, ['palm_bark', 'bark'], pick=lambda i, j: 1 if i % 3 == 2 else 0, angle=50)
    for i in range(14): a = tau*i/14*2.4; y = 7.7 + i*.055; d = V((cos(a), 0, sin(a))); tube([d*.12 + UP*(y - .1), d*.27 + UP*(y + .22), d*.36 + UP*(y + .4)], [.07, .05, .03], 'palm_bark', 7)  # Blattansätze
    L = Leaves()
    def tri(a, b, c, t): k = len(L.v); L.v += [a, b, c]; m = (b - a).cross(c - a).normalized(); L.face([k, k+1, k+2], ((m if m.y > 0 else -m) + UP*.6).normalized(), t)
    for count, climb, hang, reach, color in ((5, 1., .27, 3., '6fa23a'), (7, .55, .21, 3.7, '5b9433'), (7, .08, .17, 3.6, '4a7f2c'), (5, -.9, .12, 2.3, '93733c')):
        shift = rng.random()*tau; base = rgb(color)
        for k in range(count):
            a = shift + (k + rng.uniform(-.22, .22))*tau/count; ahead = V((sin(a), 0, cos(a))); side = V((ahead.z, 0, -ahead.x)); cl = climb + rng.uniform(-.12, .12); re = reach*rng.uniform(.9, 1.1); tw = rng.uniform(-.25, .25)
            spine = lambda t: ahead*(t*re*(1 - .1*t) + .1) + UP*(cl*t*re - hang*(t*re)**2) + side*tw*t*t
            rib = base.lerp(rgb('a8a052'), .5)
            for j in range(12):
                p, q = spine(j/12), spine((j + 1)/12); w0, w1 = lerp(.065, .012, j/12), lerp(.065, .012, (j + 1)/12); d0 = UP*-w0*.6
                tri(p - side*w0, p + d0, q - side*w1, rib*.8); tri(p + d0, q + UP*-w1*.6, q - side*w1, rib*.8); tri(p + side*w0, p + d0, q + side*w1, rib); tri(p + d0, q + UP*-w1*.6, q + side*w1, rib)
            N = 26
            for j in range(N):
                t = lerp(.1, .995, j/(N - 1)); p = spine(t); on = (spine(min(t + .03, 1.03)) - p).normalized(); long = .25 + .88*sin(pi*clamp(t*.8 + .14))
                for s in (-1, 1):
                    way = (side*s*(1 - .45*t) + on*(.45 + .5*t) - UP*rng.uniform(.22, .48)).normalized(); wide = on*.06; mid = p + way*long*.45 + UP*.05; tint = base*rng.uniform(.82, 1.02); far = p + way*long*.8 - UP*long*.03
                    fold = UP*-.02
                    tri(p - wide*.5, mid - wide, mid + fold, tint*.9); tri(p - wide*.5, mid + fold, p + wide*.5, tint*.95); tri(p + wide*.5, mid + fold, mid + wide, tint)
                    tri(mid - wide, far, mid + fold, tint*1.02); tri(mid + fold, far, mid + wide, tint*1.1); tri(far - wide*.25, far + wide*.25, p + way*long - UP*long*.13, tint*1.15)
    for k in range(7):  # Kokosnüsse
        c = V((sin(tau*k/7)*.27, -.2 - .07*(k % 3), cos(tau*k/7)*.27)); col = rgb('6b4a2a') if k % 2 == 0 else rgb('6f7a35'); N, M = 12, 7
        f = lambda i, j: c + V((sin(tau*i/N)*sin(pi*j/M)*.135, cos(pi*j/M)*.165, cos(tau*i/N)*sin(pi*j/M)*.135))
        for i in range(N):
            for j in range(M):
                q = [f(i, j), f(i + 1, j), f(i + 1, j + 1), f(i, j + 1)]
                for t in ((0, 1, 2), (0, 2, 3)):
                    b = len(L.v); L.v += [q[x] for x in t]; L.face([b, b + 1, b + 2], ((q[0] + q[2])/2 - c).normalized(), col)
    write('palme', L.build('Blatt'))


for k in range(4): baum(k); busch(k)
palme()
