"""Hohe Bauten der Konzeptkarte: Wachturm, Funkmast, Kanzel und Anbauten des Kontrollturms, Dach und Giebel des Hangars.
Ursprung am Boden, Maße und Knotennamen wie in level_view.gd (`_props`, `_hangar_roof`). Ziel: client/models/kulisse.
"""
import os, random, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from schiff import *


def banner(name, color):
    node(name, (0, 3.6, 2.27)); X, Y = 10, 18
    f = lambda i, j, o: (1.4*(i/X - .5), 2.6*(.5 - j/Y), .035*sin(i*1.1 + j*.3)*(j/Y) + o)
    grid([[f(i, j, .008) for i in range(X + 1)] + [f(i, j, -.008) for i in range(X, -1, -1)] for j in range(Y + 1)], color, angle=80)
    cyl((0, 1.32, 0), (1, 0, 0), .03, 1.6, 'wood', 10); cyl((0, -1.3, 0), (1, 0, 0), .022, 1.44, 'wood', 10)


def wachturm():
    clear(); node('Body'); rng = random.Random(4)
    # Boden aus Bohlen auf Balken (Oberkante 5,15)
    for k in range(14): box((.305, .09, 4.4), (-2.2 + (k + .5)*4.4/14, 5.105, 0), 'wood', rot=(0, rng.uniform(-.003, .003), 0), bevel=.012)
    for z in (-1.95, -.65, .65, 1.95): box((4.4, .2, .16), (0, 4.95, z), 'deck_wood', bevel=.015)
    for x in (-1.75, 1.75): box((.2, .22, 4.5), (x, 4.75, 0), 'deck_wood', bevel=.02)
    def wall(a, b):  # Brüstung, drei Bretter und Handlauf von 5,1 bis 6,1
        a, b = V(a), V(b); d = b - a; l = d.length; r = math.atan2(-d.z, d.x); c = (a + b)/2; n = V((-d.z, 0, d.x)).normalized()
        for k in range(4): box((l, .215, .045), c + V((0, 5.25 + k*.235, 0)), 'wood', rot=(0, r, rng.uniform(-.004, .004)), bevel=.01)
        box((l + .06, .07, .16), c + V((0, 6.1, 0)), 'deck_wood', rot=(0, r, 0), bevel=.015)
        for k in range(max(2, int(l/1.1)) + 1):
            p = a + d*(k/max(2, int(l/1.1)))*.96 + d*.02; q = -n if n.dot(c) > 0 else n
            box((.09, 1., .07), p + V((0, 5.6, 0)) + q*.055, 'deck_wood', rot=(0, r, 0), bevel=.01)
            for y in (5.25, 5.49, 5.72, 5.95): bolt(p + V((0, y, 0)) - q*.022, -q, .012, .006)
    wall((-2.17, 0, 2.1), (2.17, 0, 2.1)); wall((-2.1, 0, -2.17), (-2.1, 0, 2.17)); wall((2.1, 0, -2.17), (2.1, 0, 2.17)); wall((-2.17, 0, -2.1), (-.72, 0, -2.1)); wall((.72, 0, -2.1), (2.17, 0, -2.1))
    for s in (-1, 1):
        for o in (-1, 1):
            box((.2, 2.5, .2), (s*1.9, 6.35, o*1.9), 'wood', bevel=.02)
            tube([(s*1.9, 6.9, o*1.9), (s*1.3, 7.52, o*1.9)], .05, 'deck_wood', 8); tube([(s*1.9, 6.9, o*1.9), (s*1.9, 7.52, o*1.3)], .05, 'deck_wood', 8)
            box((.62, .3, .62), (s*1.75, -.05, o*1.75), 'concrete', bevel=.04)
            for y in (.3, 4.55): box((.56, .09, .56), (s*1.75, y, o*1.75), 'iron', bevel=.012)
        for a, b in (((s*1.72, .4, -1.6), (s*1.72, 4.7, 1.6)), ((s*1.84, .4, 1.6), (s*1.84, 4.7, -1.6))): beam(a, b, .15, .08)
        beam((-s*1.6, .4, 1.72 + s*.06), (s*1.6, 4.7, 1.72 + s*.06), .15, .08)
        bolt((s*1.9, 2.55, 0), (s, 0, 0), .05, .03); beam((s*1.78, 2.55, -1.6), (s*1.78, 2.55, 1.6), .14, .07)
        # Leiter
        tube([(s*.4, -.6, -2.28), (s*.4, 5.1, -2.28), (s*.4, 6.25, -2.28), (s*.4, 6.36, -2.2), (s*.4, 6.36, -2.0)], .05, 'wood', 10)
        for y in (1.2, 3.4): beam((s*.4, y, -2.26), (s*1.7, y, -1.9), .07, .05)
    for i in range(15): cyl((0, -.4 + i*.4, -2.28), (1, 0, 0), .028, .86, 'steel', 10); [cyl((s*.43, -.4 + i*.4, -2.28), (1, 0, 0), .05, .012, 'iron', 10) for s in (-1, 1)]
    # Zeltdach mit Ziegelreihen: flach gestuft wie die Kollision, First bei 8,1
    box((5.0, .12, 5.0), (0, 7.6, 0), 'wood', bevel=.02)
    for k in range(7): box((.1, .12, 5.3), (-2.4 + k*.8, 7.52, 0), 'deck_wood', bevel=.015)
    lay = 9
    for k in range(lay):
        w0 = lerp(2.75, .28, k/lay); w1 = lerp(2.75, .28, (k + 1)/lay) - .05; y = 7.66 + k*.062
        vs = [(x*w, h, z*w) for w, h in ((w0, y), (w0, y + .045), (w1, y + .1), (w1, y)) for x, z in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        add(vs, [(3, 2, 1, 0), (12, 13, 14, 15)] + [(4*r + i, 4*r + (i+1) % 4, 4*r + 4 + (i+1) % 4, 4*r + 4 + i) for r in range(3) for i in range(4)], 'roof')
    for a in range(4): s, o = ((-1, -1), (1, -1), (1, 1), (-1, 1))[a]; tube([(s*2.72, 7.74, o*2.72), (s*.25, 8.3, o*.25)], .05, 'roof', 8)
    lathe((0, 8.2, 0), (0, 1, 0), [(0, .32), (.06, .3), (.14, .12), (.3, .06), (.34, .09), (.4, .05)], 'iron', 20)
    # Suchscheinwerfer und Telefonkasten
    tube([(1.5, 6.1, -2.1), (1.5, 6.4, -2.1)], .035, 'iron', 10); lathe((1.5, 6.58, -1.98), (0, -.15, -1), [(0, .08), (.05, .17), (.26, .2), (.3, .21), (.3, .18), (.27, .17)], 'steel', 28); lathe((1.5, 6.545, -2.235), (0, -.15, -1), [(0, .17), (.01, .15)], 'glass', 22)
    box((.24, .34, .12), (-1.95, 6.75, 1.72), 'olive', bevel=.02); tube([(-1.95, 6.9, 1.75), (-1.95, 7.5, 1.8)], .01, 'dark', 5)
    banner('flag_ours', 'flag_ours'); banner('flag_theirs', 'flag_theirs'); save('wachturm')


def beam(a, b, w, t, color='wood'):
    """Kantholz von a nach b, Breite senkrecht, Dicke quer."""
    a, b = V(a), V(b); d = (b - a).normalized(); side = d.cross(V((0, 1, 0)) if abs(d.y) < .97 else V((1, 0, 0))).normalized(); up = side.cross(d); e = .012
    o = [(-t/2 + e, -w/2), (t/2 - e, -w/2), (t/2, -w/2 + e), (t/2, w/2 - e), (t/2 - e, w/2), (-t/2 + e, w/2), (-t/2, w/2 - e), (-t/2, -w/2 + e)]
    grid([[p + side*x + up*y for x, y in o] for p in (a, b)], color)
    for p in (a + d*.1, b - d*.1): bolt(p + side*t/2, side, .025, .015); bolt(p - side*t/2, -side, .025, .015)


def mast():
    clear(); node('Body'); box((1.1, .7, 1.1), (0, -.1, 0), 'concrete', bevel=.06); box((.62, .05, .62), (0, .27, 0), 'iron', bevel=.01)
    w = lambda y: lerp(.27, .13, y/9); n = 15; lv = [.27 + (9 - .27)*k/n for k in range(n + 1)]
    for s, o in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        tube([(s*w(y), y, o*w(y)) for y in (.27, 9)], .032, 'steel', 8); bolt((s*.26, .295, o*.26), (0, 1, 0), .03, .04)
    for k in range(n):
        a, b = lv[k], lv[k + 1]
        for q in range(4):
            c0, c1 = ((-1, -1), (1, -1), (1, 1), (-1, 1))[q], ((1, -1), (1, 1), (-1, 1), (-1, -1))[q]; u, v = (c0, c1) if k % 2 else (c1, c0)
            tube([(u[0]*w(a), a, u[1]*w(a)), (v[0]*w(b), b, v[1]*w(b))], .015, 'steel', 6); tube([(c0[0]*w(b), b, c0[1]*w(b)), (c1[0]*w(b), b, c1[1]*w(b))], .015, 'steel', 6)
    for i in range(3):
        l = 1.2 - i*.3; y = 5 + i*1.6; box((l*2, .09, .09), (0, y, 0), 'steel', bevel=.012)
        for s in (-1, 1):
            tube([(s*.16, y - .45, 0), (s*l*.6, y - .03, 0)], .018, 'steel', 7)
            for x in (.95, .6): lathe((s*l*x, y + .04, 0), (0, 1, 0), [(0, .02), (.02, .045), (.05, .045), (.06, .028), (.08, .04), (.11, .04), (.12, .02), (.15, .02)], 'white', 14)
    for s in (-1, 1): tube([(s*1.14, 5.18, 0), (s*.7, 6.3, 0), (s*.855, 6.76, 0)], .007, 'dark', 4); tube([(s*.855, 6.78, 0), (s*.57, 8.38, 0)], .007, 'dark', 4)
    for y in (3.4, 3.9): ring((.0, y, -.3), (0, 0, 1), .22, .02, 'white', 24, 7)
    for k in range(18): cyl((0, .7 + k*.42, w(.7 + k*.42) + .03), (1, 0, 0), .013, .32, 'iron', 7)
    tube([(0, 9, 0), (0, 10.4, 0)], [.03, .012], 'white', 8); lathe((.12, 9.0, .12), (0, 1, 0), [(0, .05), (.03, .05), (.04, .045), (.13, .04), (.16, .01)], 'mark', 14)
    box((.34, .5, .2), (0, 1.35, -.36), 'olive', bevel=.02); box((.28, .42, .02), (0, 1.35, -.47), 'olive', bevel=.01); tube([(.0, 1.1, -.36), (.0, .3, -.33)], .018, 'dark', 7)
    save('funkmast')


def schaft():
    """Tür, Fenster und Steigleiter am Schaft (9 x 9 m, 20 m hoch, aus der Karte); sitzen auf der Wand, denn der Schaft hat keine Öffnungen."""
    def side(a): m = Matrix.Rotation(a, 3, 'Y'); return lambda x, y, z: m @ V((x, y, 4.5 + z)), lambda size, at, color, tilt=0., bevel=.012: box(size, m @ V((at[0], at[1], 4.5 + at[2])), color, rot=(tilt, a, 0), bevel=bevel), m @ V((0, 0, 1))
    def window(a, x, y, w=1.3, h=1.5):
        P, B, out = side(a)
        for s in (-1, 1): B((.16, h + .32, .2), (x + s*(w/2 + .08), y, .06), 'concrete', bevel=.025)
        B((w, .16, .2), (x, y + h/2 + .08, .06), 'concrete', bevel=.025); B((w + .5, .12, .34), (x, y - h/2 - .1, .12), 'concrete', .1, .025)
        B((w, h, .05), (x, y, .015), 'glass', bevel=.004)
        for s in (-1, 1): B((.07, h, .07), (x + s*(w/2 - .035), y, .05), 'iron'); B((w, .07, .07), (x, y + s*(h/2 - .035), .05), 'iron')
        B((.06, h, .06), (x, y, .055), 'iron'); B((w, .05, .06), (x, y + h*.18, .055), 'iron'); tube([P(x + .06, y - .1, .09), P(x + .06, y - .26, .1)], .014, 'steel', 8)
    # Eingang: zweiflügelige Stahltür unter einem Vordach
    P, B, out = side(0); W, H = 2.0, 2.4
    for s in (-1, 1):
        B((.2, H + .2, .26), (s*(W/2 + .1), H/2 + .1, .09), 'concrete', bevel=.03)
        B((W/2 - .02, H, .09), (s*W/4, H/2 + .12, .04), 'steel', bevel=.015)
        for y, h in ((.62, .72), (1.3, .4)): B((W/2 - .26, h, .035), (s*W/4, y, .09), 'steel', bevel=.014)
        B((W/2 - .34, .56, .03), (s*W/4, 1.98, .088), 'iron', bevel=.01); B((W/2 - .44, .46, .03), (s*W/4, 1.98, .096), 'glass', bevel=.004)
        for k in (-1, 0, 1): tube([P(s*W/4 + k*.14, 1.75, .12), P(s*W/4 + k*.14, 2.21, .12)], .01, 'iron', 6)
        for y in (.45, 1.3, 2.2): tube([P(s*(W/2 - .02), y - .08, .1), P(s*(W/2 - .02), y + .08, .1)], .025, 'iron', 10)
        tube([P(s*.1, 1.0, .09), P(s*.1, 1.0, .17), P(s*.1, 1.36, .17), P(s*.1, 1.36, .09)], .018, 'steel', 8)
        tube([P(s*1.25, 2.62, .05), P(s*1.25, 2.98, .95)], .03, 'iron', 8)
    B((W + .4, .2, .26), (0, H + .22, .09), 'concrete', bevel=.03); B((3.1, .12, 1.25), (0, 3.02, .6), 'concrete', .05, .03); B((3.16, .07, .06), (0, 2.98, 1.24), 'iron')
    B((2.9, .12, 1.1), (0, .06, .5), 'concrete', bevel=.03); B((1.5, .02, .6), (0, .13, .5), 'iron', bevel=.004)
    lathe(P(0, 2.96, .55), (0, -1, 0), [(0, .13), (.05, .13), (.07, .1)], 'iron', 20); lathe(P(0, 2.9, .55), (0, -1, 0), [(0, .1), (.06, .07), (.08, .02)], 'lamplight', 18)
    B((.24, .34, .1), (1.5, 1.35, .05), 'steel', bevel=.015); tube([P(1.5, 1.5, .05), P(1.5, 2.9, .05)], .018, 'iron', 8)
    # Treppenhausfenster über der Tür und gegenüber, kleine Fenster an den anderen Seiten
    for y in (5.9, 9.3, 12.7, 16.0): window(0, 0, y)
    for y in (2.4, 5.9, 9.3, 12.7, 16.0): window(pi, -1.9, y, 1.1, 1.3); window(pi, 1.9, y, 1.1, 1.3)
    for y in (5.9, 11.0, 16.0): window(-pi/2, 0, y)
    for y in (2.4, 7.6, 12.7): window(pi/2, -2.2, y, 1.1, 1.3)
    # Steigleiter mit Rückenschutz zur Luke unter dem Umgang; unten ein verriegeltes Blech, denn sie ist nur Schmuck
    P, B, out = side(pi/2); X, LO, HI, D = 2.4, 2.5, 19.2, .32
    for s in (-1, 1):
        tube([P(X + s*.27, LO, D), P(X + s*.27, HI, D)], .03, 'yellow', 10)
        for k in range(9): y = LO + .3 + k*2.0; tube([P(X + s*.27, y, D), P(X + s*.27, y, .0)], .024, 'iron', 8); B((.14, .18, .03), (X + s*.27, y, .012), 'iron'); bolt(P(X + s*.27, y + .055, .03), out, .016, .012); bolt(P(X + s*.27, y - .055, .03), out, .016, .012)
    for k in range(int((HI - LO - .2)/.3)): y = LO + .2 + k*.3; tube([P(X - .27, y, D), P(X + .27, y, D)], .017, 'steel', 8)
    hoop = lambda y, r=.4: [P(X + sin(b)*r, y, D + .33 - cos(b)*r*1.05) for b in (.78 + (tau - 1.56)*i/18 for i in range(19))]
    levels = [4.7 + 1.18*k for k in range(13)]
    for y in levels: tube(hoop(y), .018, 'yellow', 6)
    for i in (2, 6, 9, 12, 16): tube([hoop(levels[0])[i], hoop(levels[-1])[i]], .014, 'yellow', 6)
    B((.62, 1.9, .03), (X, LO + 1.0, D + .05), 'steel', bevel=.008); B((.34, .26, .02), (X, LO + 1.35, D + .075), 'mark', bevel=.006); B((.24, .07, .012), (X, LO + 1.35, D + .09), 'white', bevel=.003)
    B((.12, .14, .07), (X + .27, LO + .7, D + .08), 'brass', bevel=.015)
    B((1.15, .1, 1.05), (X, 19.17, .62), 'iron', bevel=.02); B((.9, .06, .84), (X, 19.11, .62), 'steel', bevel=.015)
    # Fallrohr und Kabelkanal
    P, B, out = side(-pi/2)
    for x, r, c in ((3.9, .07, 'steel'), (-3.9, .035, 'iron'), (-3.78, .025, 'iron')):
        tube([P(x, .15, .12), P(x, 19.2, .12)], r, c, 12)
        for k in range(7): B((r*2 + .09, .06, .14), (x, 1.2 + k*2.9, .07), 'iron', bevel=.01)
    B((.6, .9, .24), (-3.5, 1.3, .12), 'steel', bevel=.03); B((.5, .8, .02), (-3.5, 1.3, .245), 'steel', bevel=.01); B((.05, .12, .04), (-3.32, 1.3, .27), 'iron')


def kontrollturm():
    clear(); node('Body'); schaft()
    sq = lambda half, y0, y1, color, r=.35, slope=0.: house((0, 0), (half, half), y0, y1, color, slope, 9.)
    for k in range(4):  # Kragplatten unter der Kanzel
        m = Matrix.Rotation(k*pi/2, 3, 'Y')
        for x in (-3.6, -1.2, 1.2, 3.6): vs = [m @ V((x + o, y, z)) for o in (-.18, .18) for y, z in ((17.6, 1.0), (19.3, 5.6), (19.3, 1.0))]; add(vs, [(0, 1, 2), (3, 4, 5), (0, 1, 4, 3), (1, 2, 5, 4), (2, 0, 3, 5)], 'concrete')
    sq(6., 19.2, 20., 'stone'); sq(6.06, 19.3, 19.46, 'iron'); sq(5.3, 19.95, 20.45, 'concrete')
    # Verglasung, nach außen geneigte Scheiben zwischen Pfosten
    grid([[(x*w, y, z*w) for x, z in ((-1, -1), (1, -1), (1, 1), (-1, 1))] for w, y in ((5.1, 20.4), (5.28, 22.6))], 'glass')
    for k in range(4):
        m = Matrix.Rotation(k*pi/2, 3, 'Y'); P = lambda x, y, z: m @ V((x, y, z))
        for i in range(-4, 5):
            x = i*1.3; t = .16 if abs(i) < 4 else .5; vs = [P(x*(.97 if y < 21 else 1) + o*t/2, y, z + q) for y, z in ((20.4, 5.1), (22.6, 5.28)) for o, q in ((-1, -.08), (1, -.08), (1, .09), (-1, .09))]
            add(vs, [(3, 2, 1, 0), (4, 5, 6, 7)] + [(j, (j+1) % 4, 4 + (j+1) % 4, 4 + j) for j in range(4)], 'iron' if abs(i) < 4 else 'dark')
        for y, z in ((20.45, 5.16), (21.35, 5.24), (22.55, 5.34)): a, b = P(-5.3, y, z), P(5.3, y, z); tube([a, b], .05, 'iron', 8)
        # Geländer am Umgang
        for y in (20.5, 21.0): tube([P(-5.95, y, 5.95), P(5.95, y, 5.95)], .035, 'yellow', 8)
        box((11.9 if k % 2 == 0 else .03, .12, .03 if k % 2 == 0 else 11.9), P(0, 20.06, 5.95), 'yellow', bevel=.008)
        for i in range(-4, 4): tube([P(i*1.4875, 19.98, 5.95), P(i*1.4875, 21.0, 5.95)], .03, 'yellow', 8); lathe(P(i*1.4875, 19.99, 5.95), (0, 1, 0), [(0, .08), (.02, .08), (.03, .04)], 'iron', 10)
        for x in (-4, 0, 4): box((.5, .3, .18) if k % 2 == 0 else (.18, .3, .5), P(x, 19.62, 6.04), 'steel', bevel=.03)
    sq(6.2, 22.55, 23.25, 'concrete'); sq(6.24, 22.75, 22.9, 'iron'); sq(5.6, 23.2, 23.32, 'roof')
    for k in range(4): m = Matrix.Rotation(k*pi/2, 3, 'Y'); tube([m @ V((-6, 23.9, 6)), m @ V((6, 23.9, 6))], .03, 'steel', 7); [tube([m @ V((i*2, 23.2, 6)), m @ V((i*2, 23.9, 6))], .025, 'steel', 7) for i in range(-3, 3)]
    # Radarkuppel
    lathe((0, 23.2, 0), (0, 1, 0), [(0, 2.0), (.5, 2.0), (.56, 1.9), (.6, 1.8)], 'steel', 48); rows = []
    for j in range(13): b = -.55 + (pi/2 + .55)*j/12; rows.append([(sin(tau*i/32)*1.95*cos(b), 24.75 + 1.95*sin(b), cos(tau*i/32)*1.95*cos(b)) for i in range(32)])
    grid(rows, 'white', angle=5)
    for k in range(16): a = tau*k/16; bolt((sin(a)*1.9, 23.76, cos(a)*1.9), (0, 1, 0), .05, .04)
    for y, x, z in ((27.2, 4.4, 4.4),): tube([(x, 23.2, z), (x, y, z)], [.12, .06], 'steel', 12); [tube([(x - .7, q, z), (x + .7, q, z)], .025, 'steel', 7) for q in (25.4, 26.1, 26.8)]; lathe((x, y, z), (0, 1, 0), [(0, .1), (.04, .1), (.2, .08), (.24, .02)], 'mark', 14)
    for x, z in ((-4.6, 4.6), (-3.6, 4.8)): lathe((x, 23.2, z), (0, 1, 0), [(0, .14), (.1, .14), (.14, .05), (1.2, .05), (1.25, .03), (3.4, .018)], 'iron', 12)
    box((1.5, .9, 1.1), (-3.6, 23.7, -3.4), 'steel', bevel=.05); lathe((-3.6, 24.15, -3.4), (0, 1, 0), [(0, .42), (.06, .42), (.08, .38)], 'dark', 26); [box((1.3, .05, .03), (-3.6, 23.45 + k*.13, -3.96), 'dark', rot=(.4, 0, 0), bevel=.005) for k in range(5)]
    hatch((3.2, 23.3, -3.0), (1.1, 1.1)); searchlight((-5.2, 23.25, 0), (-1, -.2, 0)); searchlight((5.2, 23.25, 0), (1, -.2, 0))
    # Windsack
    tube([(4.8, 23.2, -4.8), (4.8, 27.3, -4.8)], .06, 'steel', 12); ring((5.0, 27.0, -4.8), (1, 0, 0), .5, .025, 'iron', 28, 7); tube([(4.8, 27.0, -4.8), (5.0, 27.0, -4.3)], .02, 'iron', 6); tube([(4.8, 27.0, -4.8), (5.0, 27.0, -5.3)], .02, 'iron', 6)
    rows = [];
    for k in range(21): t = k/20; r = .5 - .33*t; rows.append([(5.0 + 3.1*t, 27.0 - .55*t*t + cos(a)*r*(1 + .05*sin(k*1.7)), -4.8 + sin(a)*r + .06*sin(k*.6)*t) for a in (tau*i/24 for i in range(24))])
    grid(rows, ['mark', 'white'], pick=lambda i, j: (i//4) % 2, angle=60)
    save('kontrollturm')


def hangar():
    clear(); node('Hall'); node('Dach'); HX, EAVE, N = 21.5, 9.4, 80
    arch = lambda u: 7 + 5.5*math.sqrt(1 - min(u*u, 1)*.92)
    prof = lambda u: V((0, max(arch(max(-1, min(1, u))), 9.62), u*22.))
    def out(u): d = (prof(u + .01) - prof(u - .01)).normalized(); return V((0, d.z, -d.y))
    us = [lerp(-1.02, 1.02, k/N) for k in range(N + 1)]
    line = lambda x, lift: [V((x, 0, 0)) + prof(u) + out(u)*lift for u in us]
    rows = []; x = -HX
    while x < HX + .01: rows.append(line(x, .25) + line(x, .05)[::-1]); x += 1.
    grid(rows, ['corrugated', 'corrugated_in', 'iron'], pick=lambda i, j: 0 if j < N else 2 if j in (N, 2*N + 1) else 1, angle=60)
    for k in range(11):  # Rippen außen, Fachwerkbinder innen
        x = -HX + k*4.3
        a, b = line(x, .2), line(x, .36); grid([[p + V((-.18, 0, 0)), p + V((.18, 0, 0)), q + V((.18, 0, 0)), q + V((-.18, 0, 0))] for p, q in zip(a, b)], 'iron', angle=50)
        for i in range(2, N, 3):
            for s in (-1, 1): bolt(a[i] + V((s*.25, 0, 0)) + out(us[i])*.05, out(us[i]), .05, .035, 'steel')
        if 0 < k < 10:
            top, low = line(x, -.02), line(x, -.75); r = range(6, N - 5, 4)
            tube([top[i] for i in r], .07, 'steel', 7); tube([low[i] for i in r], .06, 'steel', 7)
            for n, i in enumerate(r):
                tube([top[i], low[i]], .03, 'steel', 5)
                if i + 4 in r: tube([(top if n % 2 else low)[i], (low if n % 2 else top)[i + 4]], .03, 'steel', 5)
    for i in range(10, N - 9, 10): p = prof(us[i]) - out(us[i])*.1; tube([p + V((-HX + .2, 0, 0)), p + V((HX - .2, 0, 0))], .06, 'steel', 7)
    box((37., .35, 1.3), (0, 12.84, 0), 'iron', bevel=.05)  # Firstlüfter
    for k in range(8): lathe((-15.75 + k*4.5, 12.95, 0), (0, 1, 0), [(0, .42), (.35, .4), (.37, .62), (.42, .62), (.68, .15), (.7, .04)], 'steel', 24)
    use('Hall')
    for s in (-1, 1):  # Giebel, Laufschiene, Torflügelrollen
        gx = s*20.5; top = [p + V((gx, .1, 0)) for p in map(prof, us)]; low = [V((gx, EAVE, p.z)) for p in top]; e = V((.5, 0, 0))
        grid([[t - e, t + e, l + e, l - e] for t, l in zip(top, low)], 'corrugated', angle=60)
        box((1.2, .4, 38.), (gx + s*.2, EAVE - .05, 0), 'iron', bevel=.03); box((.3, .14, 38.), (gx + s*.9, EAVE - .2, 0), 'steel', bevel=.02)
        for k in range(20): z = -18 + k*36/19; box((.14, .5, .1), (gx + s*.82, EAVE + .05, z), 'iron', bevel=.015)
        for z in (-9., -4.5, 0, 4.5, 9.):  # Oberlichter
            box((.12, 1.2, 2.5), (gx + s*.5, 10.65, z), 'iron', bevel=.03); [box((.1, .96, .7), (gx + s*.54, 10.65, z + q*.77), 'glass', bevel=.01) for q in (-1, 0, 1)]
        lathe((gx + s*.5, EAVE + .65, 13.4), (s, -.3, 0), [(0, .1), (.3, .12), (.5, .3), (.52, .3), (.5, .26)], 'steel', 22); lathe((gx + s*.5, EAVE + .65, -13.4), (s, -.3, 0), [(0, .1), (.3, .12), (.5, .3), (.52, .3), (.5, .26)], 'steel', 22)
    for s in (-1, 1):
        for i in range(5):
            px = (i - 2)*9.
            for o in (-.26, .26): box((.08, 9.4, .5), (px + o, 4.7, s*20.8), 'steel', bevel=.01)
            box((.5, 9.4, .07), (px, 4.7, s*20.8), 'steel', bevel=.01); box((.9, .3, .7), (px, .15, s*20.8), 'concrete', bevel=.04)
            for k in range(4): bolt((px + (.34 if k % 2 else -.34), .3, s*20.8 + (.25 if k > 1 else -.25)), (0, 1, 0), .035, .05)
            tube([(px, 8.0, s*20.6), (px, 9.5, s*19.0)], .07, 'steel', 8)
            if i < 4:
                c = px + 4.5; box((5.5, 1.3, 1.04), (c, 6.6, s*21.5), 'glass', bevel=.01)
                for y in (5.9, 7.3): box((5.74, .16, 1.24), (c, y, s*21.5), 'iron', bevel=.02)
                box((5.5, .05, 1.1), (c, 6.6, s*21.5), 'iron', bevel=.008)
                for k in range(-2, 3): box((.09, 1.3, 1.14), (c + k*1.375, 6.6, s*21.5), 'iron', bevel=.01)
                for q in (-1, 1): box((.14, 1.44, 1.2), (c + q*2.8, 6.6, s*21.5), 'iron', bevel=.015)
    save('hangar')


wachturm(); mast(); kontrollturm(); hangar()
