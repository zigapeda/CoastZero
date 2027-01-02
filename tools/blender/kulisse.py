"""Kulisse und Ausrüstung: Schränke, Lastwagen, Kisten, Container, Zelt, Zaun, Igel, Sandsack, Felsen, Dachteile, Fahne,
Fallschirm, Schwimmarm und Geschosse. Aufruf wie in kit.py, Ziel ist client/models/kulisse. Maße wie im Spielcode
(level_view.gd, locker.gd, truck.gd, models.gd), denn die Kollision bleibt dieselbe.
"""
import os, random, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import *
from kit import _round
from mathutils import noise


def start(name='Netz'):
    clear(); node(name)


# ---------- Schränke, Türen nach -z
def schrank(name, paint, medical):
    start(); F = -.21
    for x in (-.4, .4):
        for z in (-.14, .16): box((.1, .24, .1), (x, 0, z), 'iron', bevel=.015); cyl((x, .1, z), (0, 1, 0), .07, .02, 'iron', 16)
    box((.98, 1.72, .42), (0, .96, .02), paint, bevel=.035); box((1.0, .07, .48), (0, 1.82, .005), paint, bevel=.03); box((.99, .06, .45), (0, .13, .01), 'iron', bevel=.02)
    for s in (-1, 1):
        for y in (.55, 1.35): box((.02, .5, .26), (s*.49, y, .03), paint, bevel=.009)
        tube([(s*.485, .95, -.07), (s*.515, .95, -.06), (s*.515, .95, .12), (s*.485, .95, .13)], .012, 'iron', 8)
        for z in (-.07, .13): box((.012, .06, .05), (s*.492, .95, z), 'iron', bevel=.004)
        x0 = s*.235
        box((.45, 1.56, .035), (x0, .98, F), paint, bevel=.014)
        for y, h in ((.46, .36), (1.3, .56)): box((.35, h, .02), (x0, y, F - .018), paint, bevel=.009)
        for k in range(5): box((.24, .014, .018), (x0, .36 + k*.05, F - .03), 'dark', rot=(.5, 0, 0), bevel=.005)
        for y in (.34, .98, 1.62):
            cyl((s*.47, y, F - .018), (0, 1, 0), .016, .12, 'iron', 14, .003); box((.05, .09, .008), (s*.437, y, F - .019), 'iron', bevel=.003)
            for d in (-.028, .028): bolt((s*.435, y + d, F - .022), (0, 0, -1), .008, .005, 'steel')
        x = s*.052
        tube([(x, .22, F - .03), (x, 1.74, F - .03)], .009, 'iron', 10)
        for y in (.27, .72, 1.69):
            box((.045, .035, .03), (x, y, F - .024), 'iron', bevel=.008)
            for d in (-.016, .016): bolt((x + d, y, F - .038), (0, 0, -1), .005, .004, 'steel')
        box((.05, .12, .03), (x, .93, F - .026), 'iron', bevel=.01); tube([(x, .96, F - .045), (x + s*.06, .945, F - .058), (x + s*.14, .89, F - .055)], [.014, .012, .015], 'dark', 10)
        for y in (.2, .6, 1.0, 1.4, 1.76): bolt((s*.452, y, F - .016), (0, 0, -1), .007, .005, 'steel')
    box((.014, 1.56, .02), (0, .98, F + .012), 'dark', bevel=.003)
    y, z = 1.3, F - .032
    if medical:
        box((.5, .5, .014), (0, y, z), 'medic', bevel=.006); box((.46, .46, .014), (0, y, z - .006), 'white', bevel=.006)
        a, b = .06, .18
        plate([(-a, -b), (a, -b), (a, -a), (b, -a), (b, a), (a, a), (a, b), (-a, b), (-a, a), (-b, a), (-b, -a), (-a, -a)], .014, 'medic', (0, y, z - .013))
    else:
        box((.5, .46, .014), (0, y, z), 'yellow', bevel=.006); box((.46, .42, .014), (0, y, z - .006), 'iron', bevel=.006)
        for i in (-1, 0, 1):
            p = V((i*.135, y - .03, z - .012))
            lathe(p + V((0, -.134, 0)), (0, 1, 0), [(0, .035), (.01, .037), (.018, .03), (.026, .034), (.17, .034), (.2, .026), (.235, .026)], 'brass', 20)
            lathe(p + V((0, .1, 0)), (0, 1, 0), [(0, .024), (.03, .024), (.07, .016), (.1, .003)], 'brick', 20)
    for s in (-1, 1):
        for d in (-.21, .21): bolt((s*.225, y + d*.98, z - .012), (0, 0, -1), .008, .006, 'steel')
    cyl((0, 1.868, 0), (0, 1, 0), .085, .035, 'iron', 24, .008)
    for k in range(4): a = tau*k/4; tube([(cos(a)*.075, 1.87, sin(a)*.075), (cos(a)*.075, 2.0, sin(a)*.075), (0, 2.03, 0)], .005, 'iron', 6)  # Schutzkorb der Lampe
    save(name)


# ---------- Lastwagen, 6,4 m lang, vorn -z
def lastwagen():
    start(); W = .5; AX = (-1.95, 1.1, 2.2); TR = .98; P = 'olive'
    def guard(z, x0, x1, r, a0, a1):
        grid([[(x, W + sin(a)*q, z - cos(a)*q) for x, q in ((x0, r), (x1, r), (x1 + math.copysign(.02, x1), r - .03), (x1, r + .045), (x0, r + .045))] for a in (lerp(a0, a1, i/20) for i in range(21))], P)
    for s in (-1, 1):
        for y in (.63, .81): box((.16, .035, 6.1), (s*.45, y, .05), 'dark')
        box((.03, .2, 6.1), (s*.39, .72, .05), 'dark')
    for z in (-2.6, -1.2, -.3, .7, 1.65, 2.7): box((.8, .12, .08), (0, .72, z), 'dark')
    box((2.2, .2, .16), (0, .7, -3.12), 'dark', bevel=.04); box((2.1, .16, .14), (0, .78, 3.18), 'dark', bevel=.03)
    for s in (-1, 1): ring((s*.5, .7, -3.24), (1, 0, 0), .07, .02, 'iron', 18, 8)
    lathe((0, .7, 3.25), (0, 0, 1), [(0, .06), (.05, .06), (.1, .03)], 'iron', 14); ring((0, .7, 3.37), (1, 0, 0), .05, .018, 'iron', 16, 8)
    for z in AX:
        cyl((0, W, z), (1, 0, 0), .07, TR*2, 'dark', 14); ball((.36, .34, .34), (.1, W, z), 'dark', 20, 12)
        for s in (-1, 1):
            for k in range(4): tube([(s*.55, .7 - k*.022 - abs(.0), z - .5 + k*.07), (s*.55, .58 - k*.022, z), (s*.55, .7 - k*.022, z + .5 - k*.07)], .016, 'iron', 6)
    tube([(0, W + .06, -1.3), (0, W + .02, 1.1), (0, W, 2.1)], .045, 'dark', 12)
    lathe((.82, .78, -.25), (0, 0, 1), [(0, .2), (.03, .24), (.92, .24), (.95, .2)], P, 24); [cyl((.82, .78, z), (0, 0, 1), .248, .04, 'iron', 24) for z in (-.02, .46)]; cyl((.92, 1.02, .0), (.3, 1, 0), .05, .06, 'iron', 14)
    box((.34, .34, .55), (-.86, .72, .32), P, bevel=.03); box((.36, .05, .57), (-.86, .9, .32), 'iron', bevel=.012)
    tube([(-.5, .6, -1.4), (-.9, .62, -.9), (-.9, .8, -.56), (-.9, 2.3, -.5), (-.9, 2.42, -.42)], .05, 'dark', 12); lathe((-.9, 1.2, -.54), (0, 1, .02), [(0, .06), (.04, .1), (.7, .1), (.74, .06)], 'rust', 18)
    # Haube, Grill, Kotflügel
    hull([[-3.04, .5, .86, 1.42], [-2.6, .56, .86, 1.52], [-1.72, .6, .86, 1.58]], 4, P, n=44)
    box((.96, .62, .05), (0, 1.12, -3.05), P, bevel=.03); box((.84, .5, .05), (0, 1.12, -3.065), 'hole', bevel=.01)
    for i in range(9): box((.03, .5, .05), ((i - 4)*.095, 1.12, -3.09), 'steel', bevel=.008)
    tube([(0, 1.5, -2.95), (0, 1.575, -2.3), (0, 1.6, -1.75)], .012, 'dark', 6); lathe((0, 1.44, -2.98), (0, 1, 0), [(0, .05), (.03, .05), (.04, .035)], 'iron', 14)
    for s in (-1, 1):
        guard(AX[0], s*.66, s*1.2, .62, .12, pi - .12)
        for k in range(6): box((.02, .035, .16), (s*.585, 1.3, -2.55 + k*.13 - .0), 'dark', rot=(0, 0, 0), bevel=.006)
        box((.03, .05, .12), (s*.6, 1.1, -2.2), 'iron', bevel=.008); box((.52, .05, .9), (s*.97, .93, -.95), P, bevel=.015)
        for k in range(5): box((.46, .012, .03), (s*.97, .96, -1.27 + k*.16), 'iron', bevel=.003)
        for z in (-1.25, -.65): tube([(s*.45, .72, z), (s*.9, .9, z)], .025, 'dark', 8)
        lathe((s*.82, 1.3, -2.55), (0, 0, -1), [(-.06, .03), (0, .1), (.12, .14), (.2, .145), (.215, .13), (.2, .12)], 'steel', 26); lathe((s*.82, 1.3, -2.745), (0, 0, -1), [(0, .125), (.012, .11), (.02, .05)], 'glass', 22)
        for k in (-1, 0, 1): tube([(s*.82 + k*.06, 1.17, -2.78), (s*.82 + k*.06, 1.43, -2.78)], .005, 'iron', 5)
        tube([(s*.82, 1.1, -2.6), (s*.82, 1.18, -2.6)], .02, 'iron', 8); tube([(s*1.14, 1.16, -2.0), (s*1.14, 1.6, -2.05)], .008, 'iron', 6); ball((.03, .03, .03), (s*1.14, 1.61, -2.05), 'white', 8, 6)
    # Fahrerhaus
    hull([[-1.74, .96, .9, 2.16], [-1.7, .98, .9, 2.18], [-.54, .98, .9, 2.18], [-.5, .96, .9, 2.16]], 7, P, n=52, steps=1)
    box((1.72, .56, .03), (0, 1.82, -1.745), 'iron', bevel=.012)
    for s in (-1, 1):
        box((.78, .46, .03), (s*.415, 1.82, -1.757), 'glass', bevel=.01); tube([(s*.3, 1.56, -1.79), (s*.5, 1.8, -1.79)], .008, 'dark', 5); tube([(s*.42, 1.68, -1.792), (s*.58, 1.92, -1.792)], .011, 'dark', 5)
        box((.03, .52, .68), (s*.978, 1.82, -1.07), 'iron', bevel=.012); box((.03, .44, .6), (s*.989, 1.82, -1.07), 'glass', bevel=.01)
        for z in (-1.52, -.62): box((.012, 1.1, .018), (s*.981, 1.47, z), 'dark', bevel=.003)
        box((.012, .018, .9), (s*.981, .95, -1.07), 'dark', bevel=.003)
        tube([(s*.98, 1.36, -.74), (s*1.02, 1.36, -.76), (s*1.02, 1.36, -.9), (s*.98, 1.36, -.92)], .011, 'steel', 7)
        for y in (1.1, 1.45): cyl((s*.99, y, -1.53), (0, 1, 0), .016, .1, 'iron', 10)
        tube([(s*.98, 2.0, -1.66), (s*1.2, 2.02, -1.72), (s*1.22, 1.96, -1.72)], .011, 'dark', 7); box((.13, .24, .03), (s*1.22, 1.9, -1.72), 'dark', bevel=.012); box((.11, .21, .008), (s*1.22, 1.9, -1.702), 'glass', bevel=.003)
        star = [(sin(pi*k/5)*(.14 if k % 2 == 0 else .056), cos(pi*k/5)*(.14 if k % 2 == 0 else .056)) for k in range(10)]
        plate(star, .01, 'white', (s*.983, 1.28, -1.1), (0, pi/2, 0))
    lathe((.35, 2.17, -1.1), (0, 1, 0), [(0, .34), (.03, .34), (.05, .3), (.055, 0)], P, 30)
    wheel(V((0, 1.62, -.34)), (0, 0, 1), .45, .24, P)
    tube([(-.0, 1.2, -.42), (0, 2.0, -.42)], .03, 'dark', 8)
    for z in AX:
        for s in (-1, 1):
            if z < 0: wheel(V((s*TR, W, z)), (s, 0, 0), W, .28, P)
            else: wheel(V((s*(TR + .03), W, z)), (s, 0, 0), W, .2, P); wheel(V((s*(TR - .2), W, z)), (s, 0, 0), W, .18, P)
    for s in (-1, 1): plate([(-.24, -.24), (.24, -.24), (.24, .24), (-.24, .24)], .02, 'dark', (s*.92, .62, 2.86)); box((.5, .03, .05), (s*.92, .88, 2.84), 'dark')
    # Pritsche
    for i in range(10): box((.222, .05, 3.74), ((i - 4.5)*.229, 1.115, 1.36), 'wood', bevel=.008)
    for z in (-.3, .4, 1.1, 1.8, 2.5, 3.05): box((2.24, .1, .08), (0, 1.045, z), 'dark')
    for s in (-1, 1):
        for i in range(3): box((.045, .155, 3.72), (s*1.11, 1.225 + i*.165, 1.36), 'wood', bevel=.01)
        for z in (-.42, .5, 1.36, 2.24, 3.14): box((.05, .56, .09), (s*1.145, 1.36, z), P, bevel=.01); [bolt((s*1.17, y, z), (s, 0, 0), .016, .01, 'iron') for y in (1.2, 1.37, 1.53)]; tube([(s*1.17, 1.62, z - .05), (s*1.2, 1.57, z), (s*1.17, 1.62, z + .05)], .009, 'iron', 6)
        box((.17, .1, .05), (s*.95, .9, 3.24), 'dark', bevel=.01); lathe((s*.98, .9, 3.262), (0, 0, 1), [(0, .04), (.012, .035)], 'mark', 14); lathe((s*.9, .9, 3.262), (0, 0, 1), [(0, .03), (.01, .025)], 'yellow', 12)
        cyl((s*.7, 1.14, 3.23), (1, 0, 0), .022, .2, 'iron', 10)
    for i in range(3): box((2.2, .155, .045), (0, 1.225 + i*.165, 3.2), 'wood', bevel=.01)
    for x in (-.9, 0, .9): box((.09, .54, .03), (x, 1.37, 3.235), P, bevel=.008)
    # Plane mit Durchhang zwischen den Spriegeln, hinten offen
    def hoop(z, half, side, top, n=30):
        pts = [(half, 1.16, z), (half, 1.36, z)]
        for i in range(n + 1): p = _round(pi/2 - pi*i/n, 3.); pts.append((p[0]*half, side + max(p[1], 0)*(top - side), z))
        return pts + [(-half, 1.36, z), (-half, 1.16, z)]
    def cover(zs, half, top, thick, color):
        rows = []
        for z in zs:
            sag = .035*abs(sin((z + .46)/3.68*4*pi)); out = hoop(z, half - sag*.6, 1.6, top - sag); inn = hoop(z, half - sag*.6 - thick, 1.6, top - sag - thick); rows.append(out + inn[::-1])
        grid(rows, color, angle=60)
    cover([-.46 + i*.08 for i in range(47)], 1.17, 2.46, .02, 'canvas')
    for k in range(5): z = -.44 + k*.91; grid([hoop(q, 1.13, 1.58, 2.42) + hoop(q, 1.1, 1.58, 2.39)[::-1] for q in (z - .02, z + .02)], 'iron', angle=60)
    grid([hoop(q, 1.13, 1.58, 2.42) for q in (-.45, -.42)], 'canvas', angle=60)
    for s in (-1, 1):
        for k in range(9): z = -.38 + k*.43; tube([(s*1.18, 1.22, z), (s*1.19, 1.4, z + .05)], .007, 'linen', 5)
    save('lastwagen')


def wheel(c, axis, r, w, paint):
    """Rad mit Stollenprofil, Felge und Radmuttern; `axis` zeigt nach außen."""
    d, u, q = frame(axis)
    lathe(c, d, [(-w/2, r*.62), (-w/2, r*.9), (-w/2 + .03, r*.965), (w/2 - .03, r*.965), (w/2, r*.9), (w/2 - .005, r*.7), (w/2 - .02, r*.62)], 'dark', 44)
    for k in range(26):
        for s in (-1, 1):
            a = tau*(k + .25*s)/26; o = u*cos(a) + q*sin(a); t = d.cross(o)
            vs = [c + o*(r*(.95 if i < 4 else 1.0)) + d*(s*w*x) + t*(y*r*.075) for i in range(8) for x, y in [((.06, -1), (.5, -.7), (.5, .9), (.06, .5))[i % 4]]]
            add(vs, [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], 'dark')
    lathe(c, d, [(-w*.45, r*.6), (w*.42, r*.64), (w*.46, r*.62), (w*.44, r*.57), (w*.2, r*.53), (w*.16, r*.3), (w*.34, r*.26), (w*.5, r*.2), (w*.56, r*.17), (w*.58, r*.08)], paint, 36)
    for k in range(6): a = tau*k/6; bolt(c + (u*cos(a) + q*sin(a))*r*.38 + d*w*.17, d, .03, .03, 'iron')
    for k in range(8): a = tau*k/8 + .2; lathe(c + (u*cos(a) + q*sin(a))*r*.47 + d*(w*.17), d, [(0, .035), (.006, .03)], 'hole', 10)


# ---------- Kisten; Ursprung unten in der Mitte
def kiste(name, w, h, seed):
    start(); rng = random.Random(seed); t = .035; n = 5 if w < 1.5 else 8; m = 4 if h < 1.2 else 5
    box((w - .12, h - .08, w - .12), (0, h/2, 0), 'hole', bevel=.01)
    for s in (-1, 1):
        for k in range(m):
            y = (k + .5)*h/m; b = h/m - .012
            box((w - .05, b, t), (0, y, s*(w/2 - .045)), 'wood', rot=(0, 0, rng.uniform(-.004, .004)), bevel=.008); box((t, b, w - .05), (s*(w/2 - .045), y, 0), 'wood', rot=(rng.uniform(-.004, .004), 0, 0), bevel=.008)
        for y in (.065, h - .065):
            box((w, .13, .035), (0, y, s*(w/2 - .017)), 'deck_wood', bevel=.009); box((.035, .13, w), (s*(w/2 - .017), y, 0), 'deck_wood', bevel=.009)
        for o in (-1, 1):
            box((.13, h - .26, .035), (o*(w/2 - .065), h/2, s*(w/2 - .017)), 'deck_wood', bevel=.009); box((.035, h - .26, .13), (s*(w/2 - .017), h/2, o*(w/2 - .065)), 'deck_wood', bevel=.009)
            for y in (.065, h - .065):  # Eckbeschlag mit Nägeln
                box((.15, .1, .012), (o*(w/2 - .07), y, s*(w/2 + .003)), 'iron', bevel=.004); box((.012, .1, .15), (s*(w/2 + .003), y, o*(w/2 - .07)), 'iron', bevel=.004)
                for e in (.03, .11): bolt((o*(w/2 - e), y, s*(w/2 + .008)), (0, 0, s), .01, .006, 'steel'); bolt((s*(w/2 + .008), y, o*(w/2 - e)), (s, 0, 0), .01, .006, 'steel')
        a = math.atan2(h - .26, w - .26); l = math.hypot(h - .3, w - .3)
        box((l, .11, .028), (0, h/2, s*(w/2 - .022)), 'deck_wood', rot=(0, 0, a*s), bevel=.008)
        # Tauschlaufen an den Seiten
        for o in (-.14, .14): cyl((s*(w/2 - .01), h*.66, o), (1, 0, 0), .03, .05, 'iron', 12)
        tube([(s*(w/2 + .012), h*.66 - .11*sin(pi*i/8), -.14 + .28*i/8) for i in range(9)], .016, 'linen', 8)
        box((w - .05, .03, w - .05), (0, .02, 0), 'wood', bevel=.005)
    for k in range(n): b = (w - .02)/n; box((b - .012, .035, w - .01), (-(w - .02)/2 + (k + .5)*b, h - .018, 0), 'wood', rot=(0, rng.uniform(-.004, .004), 0), bevel=.008)
    for z in (-.3, .3): box((w - .04, .02, .1), (0, h - .004, z*w), 'deck_wood', bevel=.006)
    save(name)


# ---------- Container 14 × 2,46 × 3 m, zwei nebeneinander füllen den Quader; Tür bei +x
def container(name, color):
    start(); L, D, H = 14., 2.46, 3.; l, d = L/2, D/2
    wave = []; n = 52
    for k in range(n):
        x = -l + .16 + (L - .32)*k/n; s = (L - .32)/n
        wave += [(x, 0), (x + s*.34, 0), (x + s*.5, 1), (x + s*.84, 1)]
    wave.append((l - .16, 0))
    for s in (-1, 1):
        grid([[(x, y, s*(d - .03 - .05*q)) for y in (.16, H - .14)] + [(x, y, s*(d - .14)) for y in (H - .14, .16)] for x, q in wave], color, angle=20)
        box((L, .16, .12), (0, .08, s*(d - .06)), color, bevel=.015); box((L, .12, .1), (0, H - .08, s*(d - .05)), color, bevel=.015)
        for x in (-2, 2): box((.5, .1, .02), (x*.5, .08, s*(d + .0)), 'hole', bevel=.005)
        for o in (-1, 1):
            box((.16, H - .1, .16), (o*(l - .08), H/2, s*(d - .08)), color, bevel=.02)
            for y in (.07, H - .07):
                box((.2, .14, .18), (o*(l - .1), y, s*(d - .09)), 'dark', bevel=.02); lathe((o*(l - .1), y, s*(d + .0)), (0, 0, s), [(0, .045), (.004, .04)], 'hole', 14)
    grid([[(x, H - .05 - .03*q, z) for z in (-d + .08, d - .08)] + [(x, H - .14, z) for z in (d - .08, -d + .08)] for x, q in wave], color, angle=20)
    box((L - .2, .06, D - .1), (0, .1, 0), 'dark')
    m = 12; rows = []
    for k in range(m):
        z = -d + .16 + (D - .32)*k/m; s = (D - .32)/m; rows += [(z, 0), (z + s*.34, 0), (z + s*.5, 1), (z + s*.84, 1)]
    rows.append((d - .16, 0)); grid([[(-l + .03 + .05*q, y, z) for y in (.16, H - .14)] + [(-l + .14, y, z) for y in (H - .14, .16)] for z, q in rows], color, angle=20)
    for s in (-1, 1):
        box((.06, H - .32, d - .17), (l - .06, H/2, s*(d/2 - .07)), color, bevel=.015)
        for y in (.62, 1.18, 1.82, 2.38): box((.03, .34, d - .36), (l - .03, y, s*(d/2 - .07)), color, bevel=.012)
        for z in (.3, .82):
            tube([(l + .015, .14, s*z), (l + .015, H - .14, s*z)], .02, 'steel', 10)
            for y in (.2, .9, 2.0, H - .2): box((.05, .07, .1), (l + .0, y, s*z), 'iron', bevel=.01)
            tube([(l + .03, 1.25, s*z), (l + .05, 1.22, s*(z + .1)), (l + .05, 1.2, s*(z + .3))], .014, 'iron', 8); box((.03, .08, .06), (l + .03, 1.2, s*(z + .24)), 'iron', bevel=.008)
        for y in (.4, 1.1, 1.9, 2.6): cyl((l - .0, y, s*(d - .15)), (0, 1, 0), .022, .16, 'iron', 10)
    box((.04, H - .3, .025), (l - .02, H/2, 0), 'dark', bevel=.006)
    for k in range(3): box((.012, .06, .5 - k*.1), (l - .01, 2.3 - k*.1, -.55), 'white', bevel=.002)
    for s in (-1, 1): box((1.5, .34, .012), (-4.6*s, 2.35, s*(d - .024)), 'white', bevel=.003); box((.9, .1, .012), (-4.9*s, 2.02, s*(d - .024)), 'white', bevel=.003)
    save(name)


# ---------- Container für Stapel, 9,6 × 2,9 × 2,7 m; davon stehen im Hafen sehr viele, darum mit wenig Dreiecken
def stapelcontainer(name, color):
    start(); L, D, H = 9.6, 2.9, 2.7; l, d = L/2, D/2
    def wave(a, b, n):
        s = (b - a)/n; return [(a + s*(k + o), q) for k in range(n) for o, q in ((0, 0), (.3, 0), (.5, 1), (.8, 1))] + [(b, 0)]
    for s in (-1, 1):
        grid([[(x, y, s*(d - .03 - .06*q)) for y in (.14, H - .14)] + [(x, y, s*(d - .16)) for y in (H - .14, .14)] for x, q in wave(-l + .14, l - .14, 24)], color, angle=20)
        box((L, .15, .12), (0, .075, s*(d - .06)), color); box((L, .13, .12), (0, H - .065, s*(d - .06)), color)
        for o in (-1, 1):
            box((.15, H, .15), (o*(l - .075), H/2, s*(d - .075)), color, bevel=.015)
            for y in (.07, H - .07): box((.2, .145, .19), (o*(l - .095), y, s*(d - .09)), 'dark')
        box((1.3, .3, .012), (-3.2*s, 2.1, s*(d - .024)), 'white'); box((.8, .09, .012), (-3.45*s, 1.8, s*(d - .024)), 'white')
    grid([[(x, H - .04 - .03*q, z) for z in (-d + .08, d - .08)] + [(x, H - .16, z) for z in (d - .08, -d + .08)] for x, q in wave(-l + .14, l - .14, 24)], color, angle=20)
    box((L - .2, .06, D - .1), (0, .1, 0), 'dark')
    grid([[(-l + .03 + .05*q, y, z) for y in (.14, H - .14)] + [(-l + .16, y, z) for y in (H - .14, .14)] for z, q in wave(-d + .14, d - .14, 8)], color, angle=20)
    for s in (-1, 1):
        box((.06, H - .28, d - .16), (l - .07, H/2, s*(d/2 - .06)), color)
        for y in (.55, 1.08, 1.62, 2.14): box((.03, .32, d - .36), (l - .035, y, s*(d/2 - .06)), color, bevel=.012)
        for z in (.34, .98):
            tube([(l - .0, .14, s*z), (l - .0, H - .14, s*z)], .02, 'steel', 6)
            for y in (.22, 1.1, H - .22): box((.05, .07, .1), (l - .015, y, s*z), 'iron')
        box((.03, .05, .3), (l + .01, 1.2, s*.5), 'iron')
    box((.04, H - .28, .03), (l - .03, H/2, 0), 'dark')
    save(name)


# ---------- Zelt 11 × 8 m, 4,2 m hoch, Eingang bei +z
def zelt():
    start(); w, d, H = 5.6, 4., 4.2
    ring_ = lambda z, sag, o=0: [(cos(a)*(w - sag - o), -.35 + max(sin(a), 0)**.75*(H + .35 - sag - o), z) for a in (pi*i/40 for i in range(41))]
    rows = []
    for k in range(33):
        z = -d + 8*k/32; sag = .1*abs(sin(k*pi/8)); rows.append(ring_(z, sag) + ring_(z, sag, .05)[::-1])
    grid(rows, 'canvas', angle=60)
    for k in range(5):
        z = -d + 2*k; tube([(x*1.0, y + .02, z) for x, y, _ in ring_(0, 0)], .05, 'hull', 8)
        for s in (-1, 1):  # Abspannung mit Hering
            if 0 < k < 4: tube([(s*4.9, 2.2, z), (s*6.3, -.02, z)], .012, 'linen', 5); tube([(s*6.24, .16, z), (s*6.34, -.3, z)], .025, 'wood', 7)
    for s in (-1, 1):  # Giebel
        pts = ring_(0, .04); add([(x, y, s*(d - .1) + o) for o in (-.02, .02) for x, y, _ in pts], [tuple(range(41)), tuple(range(41, 82))] + [(i, (i + 1) % 41, 41 + (i + 1) % 41, 41 + i) for i in range(41)], 'canvas')
        for x in (-2.8, 2.8): tube([(x, -.2, s*(d - .05)), (x, 3.3, s*(d - .05))], .018, 'hull', 6)
        for i in range(-6, 7): x = i*.85; tube([(x, .0, s*(d + .0)), (x, .12, s*(d + .03))], .012, 'linen', 5)
    box((1.9, 2.3, .03), (0, 1.0, d - .06), 'hole', bevel=.01)
    for s in (-1, 1):  # aufgeschlagene Türbahnen
        grid([[(s*(.95 + .5*q + .05*sin(q*9 + y*3)), y*(2.3) - .12, d - .03 + .05*sin(q*14)) for y in (k/8 for k in range(9))] + [(s*(.95 + .5*q + .05*sin(q*9 + y*3)), y*2.3 - .12, d - .07 + .05*sin(q*14)) for y in (k/8 for k in range(8, -1, -1))] for q in (k/16 for k in range(17))], 'canvas', angle=60)
        tube([(s*1.42, 1.1, d - .0), (s*1.2, 1.05, d + .07), (s*.98, 1.1, d)], .018, 'linen', 6)
        for k in range(2): z = -2 + 4*k; x = w*cos(.45)+.0; box((.5, .42, .7), (s*4.95, 1.62, z), 'hull', rot=(0, 0, s*.62), bevel=.04); box((.06, .3, .5), (s*5.2, 1.66, z), 'hole', rot=(0, 0, s*.62), bevel=.01)
    lathe((2.2, 3.5, -1.6), (0, 1, 0), [(0, .16), (.4, .16), (.42, .1), (.9, .1)], 'iron', 18); lathe((2.2, 4.4, -1.6), (0, 1, 0), [(0, .02), (.0, .2), (.14, .02)], 'iron', 18)
    save('zelt')


# ---------- Zaunfeld, 4 m entlang x, Boden bei 0, Oberkante 2,2 m
def zaun():
    start(); n = 40
    pts = [(-2 + 4*k/(n*2), .03*(1 if k % 2 else -1)) for k in range(n*2 + 1)]
    grid([[(x, -.4, z - .012), (x, 2.2, z - .012), (x, 2.2, z + .012), (x, -.4, z + .012)] for x, z in pts], 'corrugated', angle=70)
    for x in (-2, 0, 2): lathe((x, -.5, 0), (0, 1, 0), [(0, .075), (2.95, .075), (2.97, .095), (3.02, .09), (3.06, .03)], 'steel', 16); lathe((x, -.3, 0), (0, 1, 0), [(0, .24), (.3, .22), (.34, .16)], 'concrete', 14)
    for y in (.95, 2.18):
        cyl((0, y, .075), (1, 0, 0), .04, 4., 'steel', 12)
        for x in (-2, 0, 2): ring((x, y, .03), (0, 1, 0), .09, .018, 'iron', 16, 6)
        for k in range(9): bolt((-1.8 + k*.45, y, -.03), (0, 0, -1), .022, .014, 'iron')
    for s in (-1, 1):  # Stacheldraht über dem Blech
        tube([(s*2, 2.45, 0), (s*1, 2.42, 0), (0, 2.45, 0)], .008, 'iron', 5)
        for k in range(7): x = s*(.2 + k*.26); tube([(x - .03, 2.4, .03), (x + .03, 2.47, -.03)], .006, 'iron', 4); tube([(x - .03, 2.47, .03), (x + .03, 2.4, -.03)], .006, 'iron', 4)
    save('zaun')


# ---------- Tschechenigel, Mitte 0,95 m über dem Boden
def igel():
    start(); ax = [V((cos(a)*math.sqrt(2/3), math.sqrt(1/3), -sin(a)*math.sqrt(2/3))) for a in (tau*k/3 for k in range(3))]
    M0 = Matrix((ax[0], ax[1], ax[2])).transposed()
    for A in (((1, 0, 0), (0, 1, 0), (0, 0, 1)), ((0, 1, 0), (0, 0, 1), (1, 0, 0)), ((0, 0, 1), (1, 0, 0), (0, 1, 0))):
        arm = Matrix([V(c) for c in A]).transposed(); m = M0 @ arm; P = lambda x, y, z: m @ V((x + .1, y, z))
        o = [(-.16, -.16), (.16, -.16), (.16, -.125), (-.11, -.125), (-.125, -.11), (-.125, .16), (-.16, .16)]
        ys = [-1.55, -1.53] + [-1.5 + .25*k for k in range(13)] + [1.53, 1.55]
        grid([[P(x*(.97 if abs(y) > 1.54 else 1), y, z*(.97 if abs(y) > 1.54 else 1)) for x, z in o] for y in ys], ['corten', 'corten_dark'], pick=lambda i, j: 1 if j in (4, 5, 6) else 0, angle=30)
        g = [(sin(tau*k/8 + .39)*.46, cos(tau*k/8 + .39)*.46) for k in range(8)]; vs = [P(x, y, z) for x in (.03, .07) for y, z in g]
        add(vs, [tuple(range(8)), tuple(range(8, 16))] + [(i, (i+1) % 8, 8 + (i+1) % 8, 8 + i) for i in range(8)], 'corten_dark')
        for y, z in ((-.28, -.1), (-.28, .1), (.28, -.1), (.28, .1), (0, .32), (0, -.32), (-.14, .26), (.14, -.26)):
            for s in (-1, 1): lathe(P(.05 + s*.018, y, z), m @ V((s, 0, 0)), [(0, .036), (.016, .032), (.028, .018)], 'rust', 10)
    save('igel')


# ---------- Sandsack als Einheitskörper (±0,5); Naht, Gewebe und Falten zeichnet Surfaces.sacking
def sandsack():
    start(); rows = []; N, M = 24, 10; so = lambda v, p: math.copysign(abs(v)**p, v)
    for j in range(M + 1):
        b = pi*j/M - pi/2; f = so(cos(b), .6); r = []
        for i in range(N):
            a = tau*i/N; p = V((so(cos(a), .55)*f, so(sin(b), .8), so(sin(a), .55)*f))*.5
            ear = max(0, abs(p.x)*2 - .78)/.22; p.y *= 1 - .42*ear*ear; p.z *= 1 + .1*ear; p.y += .03*sin(p.x*9 + 1)*(1 - abs(p.y)*2) - .02*cos(p.z*7)*(p.y > 0)
            r.append(p)
        rows.append(r)
    COLORS['farblos'] = [1, 1, 1]  # die Farbe kommt je Sack vom Spiel
    grid(rows, 'farblos', caps=False, angle=80); save('sandsack')


# ---------- Felsen, füllen den Einheitswürfel um 0
def fels(k):
    start(); rng = random.Random(70 + k); noise.seed_set(70 + k); off = V((k*7.3, k*3.1, 0))
    def rock(c, size, color, sub, turn_=(0, 0, 0), rough=.17):
        bm = bmesh.new(); bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=1); m = turn(turn_)
        cuts = [(V((rng.gauss(0, 1), rng.gauss(0, 1), rng.gauss(0, 1))).normalized(), rng.uniform(.8, .98)) for _ in range(13)]
        cuts = [(n, far) for n, far in cuts if n.y > -.15]  # unten bleibt er breit und steht satt auf dem Boden
        vs = []
        for v in bm.verts:
            d = v.co.normalized(); g = 1/max((abs(d.x)**4.5 + abs(d.y)**4.5 + abs(d.z)**4.5)**(1/4.5), 1e-6); p = d*g
            for n, far in cuts:  # Bruchflächen
                over = p.dot(n) - far*1.18
                if over > 0: p -= n*over
            p *= 1 + rough*.5*noise.noise(d*2.1 + off) + rough*.3*noise.noise(d*5.3 + off) + rough*.16*noise.noise(d*12 + off)
            vs.append(m @ V((p.x*size[0]/2, p.y*size[1]/2, p.z*size[2]/2)) + V(c))
        fs = [[v.index for v in f.verts] for f in bm.faces]; bm.free(); add(vs, fs, color, angle=26)
    rock((0, -.04, 0), (1.06, 1.12, 1.06), 'boulder', 4)
    for i in range(6):
        a = tau*i/6 + rng.random(); s = rng.uniform(.26, .5); rock((cos(a)*.43, rng.uniform(-.46, -.16), sin(a)*.43), (s, s*rng.uniform(.6, 1.), s*rng.uniform(.8, 1.2)), 'rock' if i % 2 else 'boulder', 3, (rng.uniform(-.4, .4), rng.random()*6, rng.uniform(-.4, .4)))
    for i in range(7): a = rng.random()*tau; s = rng.uniform(.06, .14); rock((cos(a)*.62, -.47, sin(a)*.62), (s*1.3, s, s), 'rock', 2)
    save(f'fels_{k}')


# ---------- Teile auf Bunkern und der runde Sockel der Feldflak (Ursprung Oberkante)
def dachteile():
    start(); lathe((0, -.06, 0), (0, 1, 0), [(0, .2), (.07, .2), (.1, .13), (.12, .11), (.86, .11), (.88, .125), (.92, .125)], 'steel', 24)
    for k in range(6): a = tau*k/6; bolt((cos(a)*.16, .01, sin(a)*.16), (0, 1, 0), .018, .014)
    for k in range(4): a = tau*k/4; tube([(cos(a)*.1, .84, sin(a)*.1), (cos(a)*.13, .98, sin(a)*.13)], .009, 'iron', 6)
    lathe((0, .96, 0), (0, 1, 0), [(0, .21), (.02, .22), (.05, .2), (.12, .1), (.14, .03)], 'iron', 26); save('luefter')
    start(); lathe((0, -.05, 0), (0, 1, 0), [(0, .13), (.06, .13), (.08, .07), (.1, .05), (1.02, .05), (1.04, .065), (1.09, .065)], 'olive', 18)
    box((.36, .13, .15), (0, 1.1, 0), 'olive', bevel=.025); box((.27, .06, .02), (0, 1.11, -.075), 'glass', bevel=.006); box((.4, .02, .2), (0, 1.175, -.02), 'iron', bevel=.006)
    for s in (-1, 1): tube([(s*.05, .55, 0), (s*.2, .5, .0)], .012, 'iron', 7); cyl((s*.22, .49, 0), (1, .2, 0), .018, .08, 'dark', 8)
    save('periskop')
    start(); lathe((0, -1.6, 0), (0, 1, 0), [(0, 1.5), (.82, 1.5), (.88, 1.44), (.9, 1.27), (1.42, 1.24), (1.44, 1.29), (1.56, 1.29), (1.58, 1.24), (1.6, 1.2)], 'concrete', 56)
    lathe((0, -.16, 0), (0, 1, 0), [(0, 1.3), (.1, 1.3)], 'iron', 56)
    for k in range(18): a = tau*k/18; bolt((cos(a)*1.3, -.11, sin(a)*1.3), (cos(a), 0, sin(a)), .03, .02)
    for k in range(8): a = tau*k/8 + .2; bolt((cos(a)*1.1, 0, sin(a)*1.1), (0, 1, 0), .035, .03)
    for s in (-1, 1): tube([(s*.25 + .0, -.75, 1.24), (s*.25, -.72, 1.34), (s*.25, -.45, 1.34), (s*.25, -.42, 1.24)], .018, 'iron', 7)
    for y in (-.66, -.5): tube([(-.25, y, 1.34), (.25, y, 1.34)], .016, 'iron', 7)
    save('flaksockel')
    start()  # Hallenleuchte, 3 m entlang x, Röhren zeichnet das Spiel leuchtend darunter
    box((3.1, .05, .56), (0, .12, 0), 'steel', bevel=.015)
    for s in (-1, 1): plate([(-1.55, 0), (1.55, 0), (1.55, .16), (-1.55, .16)], .02, 'white', (0, -.02, s*.3), (-s*.45, 0, 0)); box((.03, .17, .6), (s*1.55, .05, 0), 'steel', bevel=.008)
    for s in (-1, 1): tube([(s*1.1, .14, 0), (s*1.1, 1.2, 0)], .012, 'iron', 6); box((.16, .03, .1), (s*1.1, .15, 0), 'iron', bevel=.008)
    save('hallenleuchte')


# ---------- Fahnenmast der Ziele; Tuch eigenes Netz, das Spiel färbt es
def fahne():
    clear(); node('Mast')
    lathe((0, -.4, 0), (0, 1, 0), [(0, .55), (.5, .5), (.56, .44), (.57, .2)], 'concrete', 28)
    lathe((0, .15, 0), (0, 1, 0), [(0, .17), (.03, .17), (.05, .1), (.2, .095), (.22, .08), (5.75, .05), (5.8, .07), (5.86, .07)], 'white', 20)
    for k in range(4): a = tau*k/4; bolt((cos(a)*.14, .18, sin(a)*.14), (0, 1, 0), .02, .03); tube([(cos(a)*.09, .36, sin(a)*.09), (cos(a)*.16, .19, sin(a)*.16)], .012, 'steel', 6)
    ball((.16, .16, .16), (0, 6.08, 0), 'brass', 20, 12)
    tube([(.075, 5.9, 0), (.1, 5.0, .01), (.1, 2.5, .02), (.09, 1.25, 0)], .008, 'linen', 6); tube([(.02, 1.15, 0), (.1, 1.18, 0), (.12, 1.3, 0)], .014, 'iron', 7); tube([(.02, 1.35, 0), (.1, 1.32, 0), (.12, 1.2, 0)], .014, 'iron', 7)
    for y in (4.87, 5.4, 5.93): ring((.03, y, 0), (0, 1, 0), .07, .01, 'iron', 16, 6)
    node('Tuch', (.05, 5.4, 0)); X, Y = 30, 10
    f = lambda i, j, o: V((1.85*i/X*(1 - .03*sin(j)), 1.1*(j/Y - .5) - .1*(i/X)**2 + .03*sin(i*.5)*i/X, .17*(i/X)**.7*sin(i*.42 + j*.16) + o))
    grid([[f(i, j, .008) for j in range(Y + 1)] + [f(i, j, -.008) for j in range(Y, -1, -1)] for i in range(X + 1)], 'white', angle=80)
    save('fahne')


# ---------- Fallschirm, Ursprung an den Füßen; Bahnen abwechselnd in zwei Netzen, das Spiel färbt sie
def fallschirm():
    clear(); node('Bahn0'); node('Bahn1'); node('Leinen'); R, N, K = 2.75, 20, 10; C = (0, 4.35, 0)
    def p(a, t, o, puff):  # t: 0 Scheitel, 1 Saum
        b = t*1.5; r = R*sin(b)*(1 + puff*.055*t) - o; return (sin(a)*r, C[1] + 1.55*cos(b) + .12*(puff*t) - o - (.07*t if puff < .5 else 0), cos(a)*r)
    for g in range(N):
        use(f'Bahn{g % 2}'); a0 = tau*g/N
        grid([[p(a0 + tau/N*q/6, .07 + .93*k/K, 0, sin(pi*q/6)) for q in range(7)] + [p(a0 + tau/N*q/6, .07 + .93*k/K, .02, sin(pi*q/6)) for q in range(6, -1, -1)] for k in range(K + 1)], 'white', angle=60)
        use('Leinen'); s = -1 if sin(a0) < 0 else 1; z = .1 if cos(a0) > 0 else -.02
        hub = V((s*.26, 2.15, z)); tube([p(a0, 1, .01, 0), hub], .008, 'linen', 4); tube([p(a0, .07 + .93*k/K, -.006, 0) for k in range(K + 1)], .011, 'linen', 5)
    for s in (-1, 1):
        for z in (-.02, .1): tube([(s*.26, 2.15, z), (s*.24, 1.5, z + .03)], .016, 'canvas', 6); ring((s*.26, 2.15, z), (0, 0, 1), .025, .007, 'steel', 12, 6)
        tube([(s*.3, 2.0, .04), (s*.33, 1.82, .02)], .01, 'mark', 6)
    ring((0, C[1] + 1.54, 0), (0, 1, 0), R*sin(.105), .02, 'linen', 24, 6)
    save('fallschirm')


# ---------- Geschosse, Nase nach -z
def geschosse():
    start(); lathe((0, 0, .62), (0, 0, -1), [(0, .05), (.12, .09), (.35, .15), (.55, .17), (.95, .17), (1.12, .15), (1.26, .1), (1.3, .07)], 'dark', 32)
    lathe((0, 0, -.68), (0, 0, -1), [(0, .07), (.03, .07), (.06, .05), (.09, .05), (.1, .02)], 'brass', 20); lathe((0, 0, -.34), (0, 0, -1), [(0, .164), (.012, .168), (.04, .162), (.045, .155)], 'yellow', 32)
    for z in (-.14, .12): ring((0, .19, z), (1, 0, 0), .03, .009, 'steel', 14, 6)
    for k in range(4):
        m = Matrix.Rotation(pi/4 + k*pi/2, 3, 'Z'); vs = [m @ V((x, y, z)) for x in (-.008, .008) for y, z in ((.07, .36), (.24, .52), (.24, .72), (.05, .72))]
        add(vs, [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], 'steel')
    ring((0, 0, .65), (0, 0, 1), .235, .012, 'steel', 32, 6)
    save('bombe')
    start(); lathe((0, 0, .38), (0, 0, -1), [(0, .1), (.03, .115), (.12, .12), (.13, .128), (.19, .128), (.2, .12), (.62, .12), (.78, .105), (.92, .07), (.99, .04)], 'dark', 30)
    lathe((0, 0, .255), (0, 0, -1), [(0, .125), (.01, .132), (.02, .125), (.03, .132), (.04, .125), (.05, .132), (.06, .125)], 'brass', 30); lathe((0, 0, -.58), (0, 0, -1), [(0, .05), (.03, .042), (.1, .02), (.12, .005)], 'steel', 18); lathe((0, 0, -.2), (0, 0, -1), [(0, .1205), (.01, .123), (.04, .121), (.045, .117)], 'yellow', 30)
    save('schiffsgranate')
    start(); lathe((0, 0, 0), (0, 1, 0), [(-.02, .1), (.05, .12), (.2, .12), (.22, .06)], 'steel', 20); rows = []
    for k in range(9): b = .1 + 1.4*k/8; rows.append([(sin(a)*.62*sin(b)*(1 - .07*abs(cos(a*6))*k/8), 1.45 + .36*cos(b) - .02*abs(cos(a*6))*k/8, cos(a)*.62*sin(b)*(1 - .07*abs(cos(a*6))*k/8)) for a in (tau*i/48 for i in range(48))])
    grid(rows + [[V(p)*.0 + V((p[0]*.96, p[1] - .015, p[2]*.96)) for p in r] for r in rows[::-1]], 'white', angle=70)
    for k in range(6): a = tau*(k + .5)/6; tube([(sin(a)*.6, 1.47, cos(a)*.6), (sin(a)*.05, .2, cos(a)*.05)], .006, 'dark', 4)
    save('leuchtschirm')


schrank('schrank_munition', 'locker_green', False); schrank('schrank_verband', 'locker_white', True)
lastwagen(); kiste('kiste', 1.2, 1., 1); kiste('kiste_gross', 2., 1.3, 2)
container('container_rot', 'cont_red'); container('container_blau', 'cont_blue')
for name, color in (('rot', 'red'), ('blau', 'blue'), ('gruen', 'green'), ('orange', 'orange')): stapelcontainer('stapel_' + name, 'cont_' + color)
zelt(); zaun(); igel(); sandsack()
for k in range(4): fels(k)
dachteile(); fahne(); fallschirm(); geschosse()
