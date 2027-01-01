"""Gemeinsame Teile von Kreuzer und Flugzeugträger: Rumpfbänder, Aufbauten, Bullaugen, Reling, Leitern, Ausrüstung."""
from kit import *
from kit import _round

SIDES = 88


def band(zs, y0, y1, wide, color, rows=5, shift=lambda z, y: 0):
    """Rumpfband zwischen zwei Höhen; wide(z, y) = halbe Breite."""
    out = []
    for z in zs:
        half = [(wide(z, y), y, z + shift(z, y)) for y in (lerp(y0, y1, i/rows) for i in range(rows + 1))]
        out.append(half + [(-x, y, q) for x, y, q in half[::-1]])
    grid(out, color, angle=50)


def house(c, half, y0, y1, color, slope=0., power=7.):
    """Aufbau mit gerundeten Ecken: Mitte (x, z), halbe Maße, Höhe von/bis."""
    dome([[y0, half[0], half[1], half[1]], [y1 - .12, half[0] - slope, half[1] - slope, half[1] - slope], [y1 - .03, half[0] - slope - .03, half[1] - slope - .03, half[1] - slope - .03],
          [y1, half[0] - slope - .12, half[1] - slope - .12, half[1] - slope - .12]], power, color, at=(c[0], 0, c[1]), n=SIDES, steps=1)


def on_wall(c, half, at, out, power=7.):
    """Stelle auf der Wand eines `house`, von `at` in Richtung `out` gesehen: (Ort, Richtung der Wand)."""
    way = V((out[0], out[2])); p = V((at[0] - c[0], at[2] - c[1])); p -= way*p.dot(way)
    for i in range(SIDES):
        a, b = (V((_round(tau*k/SIDES, power)[0]*half[0], _round(tau*k/SIDES, power)[1]*half[1])) for k in (i, i + 1))
        d = b - a; det = way.x*-d.y + way.y*d.x
        if abs(det) < 1e-9: continue
        q = a - p; t = (q.x*-d.y + q.y*d.x)/det; u = (way.x*q.y - way.y*q.x)/det
        if t > 0 and -1e-6 <= u <= 1 + 1e-6:
            h = p + way*t; m = V((d.y, -d.x)).normalized(); m = m if m.dot(way) > 0 else -m
            return V((c[0] + h.x, at[1], c[1] + h.y)), V((m.x, 0, m.y))
    return V(at), V(out)


def porthole(at, out, r=.17):
    out = V(out).normalized()
    lathe(at, out, [(-.05, r*1.36), (.02, r*1.36), (.035, r*1.28), (.045, r*1.1), (.03, r)], 'iron', 22)
    lathe(V(at) + out*.022, out, [(0, r*1.02), (.012, r*.9)], 'glass', 20)
    u = frame(out)[1]; w = out.cross(u)
    for k in range(6): a = tau*k/6 + .3; bolt(V(at) + (u*cos(a) + w*sin(a))*r*1.24 + out*.025, out, r*.09, .014)
    top = V(at) + V((0, r*1.42, 0)) + out*.02; side = out.cross(V((0, 1, 0))).normalized()  # Regenrinne
    tube([top - side*r*1.1 - V((0, r*.45, 0)), top - side*r*.6 - V((0, r*.06, 0)), top, top + side*r*.6 - V((0, r*.06, 0)), top + side*r*1.1 - V((0, r*.45, 0))], .016, 'steel', 6)


def hull_porthole(wide, s, y, z, r=.17):
    along = (wide(z + .3, y) - wide(z - .3, y))/.6; up = (wide(z, y + .3) - wide(z, y - .3))/.6
    porthole((s*wide(z, y), y, z), (s, -up, -along), r)


def door(at, out, h=1.9, w=.9):
    """Schott mit Rahmen, Vorreibern, Handrad und Bullauge; `at` ist die Mitte."""
    out = V(out).normalized(); a = math.atan2(out.x, out.z); m = Matrix.Rotation(a, 3, 'Y'); P = lambda x, y, z: V(at) + m @ V((x, y, z))
    o = lambda k: [(x*w/2*k, y*h/2 - (1 - k)*.0) for x, y in ((-1, -.86), (-.8, -1), (.8, -1), (1, -.86), (1, .86), (.8, 1), (-.8, 1), (-1, .86))]
    plate(o(1.16), .07, 'steel', P(0, 0, .0), (0, a, 0)); plate(o(1), .07, 'iron', P(0, 0, .03), (0, a, 0))
    for x in (-1, 1):
        for y in (-.55, 0, .55): tube([P(x*w*.5, y*h/2, .075), P(x*w*.36, y*h/2 + .05, .085)], .018, 'steel', 6)
    ring(P(0, -.05, .12), out, .12, .014, 'steel', 20, 6); tube([P(0, -.05, .06), P(0, -.05, .12)], .02, 'steel', 8)
    for k in range(3): b = pi*k/3; tube([P(cos(b)*.12, -.05 + sin(b)*.12, .12), P(-cos(b)*.12, -.05 - sin(b)*.12, .12)], .01, 'steel', 6)
    lathe(P(0, .5*h/2, .06), out, [(0, .12), (.025, .12), (.03, .09), (.02, .085)], 'steel', 16); lathe(P(0, .5*h/2, .075), out, [(0, .085), (.008, .07)], 'glass', 14)
    box((w*1.3, .03, .24), P(0, h/2*1.2, .1), 'steel', rot=(.15, a, 0), bevel=.01)


def rail(points, gaps=(), h=.95, gap=1.3):
    """Reling aus drei durchlaufenden Stangen und Stützen mit Fuß."""
    run, runs = [], []
    for a, b in zip(points, points[1:]):
        a, b = V(a), V(b)
        if any((V(g) - (a + b)/2).length < gap for g in gaps):
            if run: runs.append(run)
            run = []
            continue
        run = run or [a]; run.append(b)
    if run: runs.append(run)
    for run in runs:
        for y, t in ((h, .028), (h*.66, .016), (h*.33, .016)): tube([p + V((0, y, 0)) for p in run], t, 'steel', 7)
        for p in run: tube([p, p + V((0, h, 0))], .026, 'steel', 8); cyl(p + V((0, .012, 0)), (0, 1, 0), .06, .024, 'iron', 10)


def side_ladder(x, z, s):
    """Bordleiter außen an der Wand bei x, oben mit Haltebügeln zum Deck."""
    for d in (-.36, .36):
        tube([(s*(x + .1), -4.6, z + d), (s*(x + .1), .9, z + d), (s*(x + .04), .98, z + d), (s*(x - .36), .98, z + d), (s*(x - .42), .92, z + d), (s*(x - .42), 0, z + d)], .042, 'yellow', 10)
        for y in (-.3, -1.9): box((.14, .06, .1), (s*(x + .03), y, z + d), 'iron', bevel=.01)
    for i in range(15): cyl((s*(x + .1), -.15 - i*.3, z), (0, 0, 1), .032, .7, 'yellow', 10)


def rungs(at, out, n, step=.3, w=.34):
    """Steigeisen an einer Wand, von `at` nach oben."""
    out = V(out).normalized(); u = V((out.z, 0, -out.x))
    for i in range(n):
        p = V(at) + V((0, i*step, 0)); tube([p - u*w/2, p - u*w/2 + out*.1, p + u*w/2 + out*.1, p + u*w/2], .014, 'iron', 6)


def bollard(at):
    at = V(at)
    for d in (-.25, .25): lathe(at + V((0, 0, d)), (0, 1, 0), [(.0, .13), (.05, .12), (.36, .11), (.38, .165), (.43, .17), (.455, .14)], 'iron', 22)
    box((.36, .05, .9), at + V((0, .025, 0)), 'iron', bevel=.015)
    for x in (-.14, .14):
        for z in (-.4, 0, .4): bolt(at + V((x, .05, z)), (0, 1, 0), .022, .016)


def chain(pts, link=.2, r=.022, color='iron'):
    """Kette aus echten Gliedern entlang einer Linie."""
    pts = [V(p) for p in pts]; L = [0]
    for a, b in zip(pts, pts[1:]): L.append(L[-1] + (b - a).length)
    n = int(L[-1]/(link*.72)); at = lambda d: next((pts[i].lerp(pts[i+1], (d - L[i])/(L[i+1] - L[i])) for i in range(len(pts) - 1) if d <= L[i+1]), pts[-1])
    for i in range(n):
        c = at((i + .5)*link*.72); d = (at((i + .6)*link*.72) - at((i + .4)*link*.72)).normalized(); _, u, w = frame(d); u = u if i % 2 else w
        tube([c + d*link*.5*cos(t) + u*link*.28*sin(t) for t in (tau*k/10 for k in range(11))], r, color, 5)


def raft(at, out, l=1.3):
    """Rettungsfloß im Gestell an einer Wand."""
    out = V(out).normalized(); u = V((out.z, 0, -out.x)); at = V(at) + out*.16
    rows = []
    for k in range(33):
        a = tau*k/32; c = at + u*math.copysign(abs(cos(a))**.6, cos(a))*l/2 + V((0, math.copysign(abs(sin(a))**.6, sin(a))*.36, 0)); o = (c - at).normalized()
        rows.append([c + o*cos(tau*j/10)*.11 + out*sin(tau*j/10)*.11 for j in range(10)])
    grid(rows, ['canvas', 'linen'], pick=lambda i, j: int(i % 8 == 0), caps=False)
    for y in (-.2, -.07, .07, .2): tube([at - u*l*.44 + V((0, y, 0)), at + u*l*.44 + V((0, y, 0))], .016, 'wood', 6)
    for d in (-.3, .3): tube([at + u*l*d - out*.16 + V((0, -.5, 0)), at + u*l*d + out*.1 + V((0, -.5, 0)), at + u*l*d + out*.14 + V((0, -.38, 0))], .022, 'iron', 8)


def lifebuoy(at, out):
    d, u, w = frame(out); at = V(at) + d*.06
    grid([[at + (u*cos(tau*k/24) + w*sin(tau*k/24))*(.24 + cos(tau*j/10)*.065) + d*sin(tau*j/10)*.06 for j in range(10)] for k in range(25)], ['white', 'ship_red'], pick=lambda i, j: int(i % 6 < 2), caps=False)


def searchlight(at, d, r=.34):
    """Scheinwerfer auf Gabel; `at` = Fuß."""
    at = V(at); d = V(d).normalized(); a = math.atan2(d.x, d.z); m = Matrix.Rotation(a, 3, 'Y'); c = at + V((0, .62 + r, 0))
    lathe(at, (0, 1, 0), [(0, .17), (.04, .17), (.06, .09), (.5, .08), (.52, .14), (.58, .14)], 'iron', 20)
    for s in (-1, 1): tube([at + V((0, .56, 0)), at + m @ V((s*r*.7, .58, 0)), c + m @ V((s*(r + .07), -r*.4, 0)), c + m @ V((s*(r + .07), 0, 0))], .035, 'iron', 8); cyl(c + m @ V((s*(r + .05), 0, 0)), m @ V((1, 0, 0)), .06, .08, 'steel', 14)
    lathe(c, d, [(-r*1.0, r*.3), (-r*.95, r*.55), (-r*.6, r*.9), (-r*.5, r), (r*.75, r), (r*.78, r*1.06), (r*.9, r*1.06), (r*.9, r*.92), (r*.8, r*.9)], 'steel', 30)
    lathe(c + d*r*.78, d, [(0, r*.92), (.02, r*.8)], 'lamplight', 28)
    for k in range(-2, 3): h = math.sqrt(max(0, .85 - (k*.3)**2))*r; tube([c + d*r*.9 + m @ V((k*.3*r, -h, 0)), c + d*r*.9 + m @ V((k*.3*r, h, 0))], .01, 'iron', 5)


def vent(at, h=1.1, d=(0, 0, -1)):
    """Lüfterkopf mit runder Öffnung nach `d`."""
    at = V(at); d = V(d).normalized()
    lathe(at, (0, 1, 0), [(0, .27), (.05, .27), (.07, .21), (h - .1, .2)], 'steel', 24)
    rows = []
    for k in range(9):
        t = k/8; a = t*pi/2; c = at + V((0, h - .1 + sin(a)*.22, 0)) + d*(.22 - cos(a)*.22); rr = lerp(.2, .31, t**1.3); t1 = (V((0, cos(a), 0)) + d*sin(a)).normalized(); u = d.cross(V((0, 1, 0))).normalized(); w = t1.cross(u)
        rows.append([c + (u*cos(tau*j/24) + w*sin(tau*j/24))*rr for j in range(24)])
    grid(rows, 'steel'); c = at + V((0, h + .12, 0)) + d*.22
    lathe(c, d, [(-.01, .33), (.05, .33), (.05, .27), (.02, .26)], 'steel', 24); lathe(c + d*.021, d, [(0, .27), (.004, .26)], 'hole', 22)


def hatch(at, size=(1., 1.2), color='steel'):
    """Niedriges Luk mit Süll, Deckel und Vorreibern."""
    at = V(at); x, z = size
    box((x + .16, .09, z + .16), at + V((0, .045, 0)), color, bevel=.02); box((x, .05, z), at + V((0, .11, 0)), 'iron', bevel=.018)
    for s in (-1, 1):
        for k in (-.3, .3): box((.1, .03, .05), at + V((s*(x/2 + .02), .12, k*z)), 'steel', bevel=.008)
    tube([at + V((-.12, .13, z*.3)), at + V((-.12, .18, z*.3)), at + V((.12, .18, z*.3)), at + V((.12, .13, z*.3))], .013, 'steel', 6)


def flag(at, l, h, color, d=(0, 0, 1)):
    """Wehendes Tuch ab der Stange; `at` ist die obere Ecke am Mast."""
    at = V(at); d = V(d).normalized(); side = V((d.z, 0, -d.x)); n = 24; rows = []
    for k in range(n + 1):
        t = k/n; off = side*sin(t*7.5)*.13*l*(.25 + t)*.6; c = at + d*l*t*.96 + off
        up = [(c + V((0, -h*j/6 - .05*l*t*t, 0)) + side*sin(t*7.5 + j*.35)*.02) for j in range(7)]
        rows.append([p + side*.012 for p in up] + [p - side*.012 for p in up[::-1]])
    grid(rows, color, angle=80)


def screw(at, r=.9):
    """Schiffsschraube mit Welle nach vorn."""
    at = V(at)
    tube([at, at + V((0, .25, -5))], r*.1, 'steel', 12); lathe(at, (0, 0, 1), [(-.25, r*.2), (.1, r*.2), (.4, r*.04)], 'brass', 18)
    for k in range(4):
        m = Matrix.Rotation(tau*k/4, 3, 'Z'); rows = []
        for t in (0, .3, .6, .85, 1):
            w = r*(.16 + .5*t - .48*t*t); tw = .9 - .5*t; y = r*(.15 + .85*t)
            rows.append([at + m @ V((x*w*cos(tw) - q*.02, y, x*w*sin(tw) + q*.02)) for x, q in ((-1, 0), (0, 1), (1, 0), (0, -1))])
        grid(rows, 'brass', angle=60)
