"""Panzer: panzer.glb (Body, Turret, Gun) und panzer_kette.glb (Kette samt Rädern in sechs Phasen).
Maße vor der Vergrößerung wie in client/scripts/tank.gd; SCALE, TURRET, GUN, MUZZLE und COAX stehen dort.
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import *

GREEN = 'hull'
clear()
node('Body')
# ---------- Wanne: Unterwanne mit runder Nase, darüber die breite gegossene Oberwanne
hull([[-2.42, .95, .66, .98], [-2.25, 1.06, .48, 1.12], [-1.8, 1.1, .4, 1.2], [1.9, 1.1, .42, 1.2], [2.3, 1.06, .56, 1.2], [2.42, .98, .72, 1.12]], 5, GREEN)
UP = [[-2.3, .98, 1.04, 1.12], [-2.1, 1.22, 1.07, 1.22], [-1.75, 1.58, 1.08, 1.36], [-1.2, 1.74, 1.08, 1.5], [-.4, 1.76, 1.08, 1.53],
      [1.2, 1.76, 1.08, 1.52], [2., 1.72, 1.08, 1.46], [2.35, 1.6, 1.1, 1.38], [2.44, 1.45, 1.13, 1.31]]
hull(UP, 4, GREEN, n=64)
ROWS = soft(UP, 5)


def top(x, z):
    """Oberkante der Oberwanne an (x, z)."""
    for a, b in zip(ROWS, ROWS[1:]):
        if z <= b[0]:
            t = max(0, (z - a[0]) / (b[0] - a[0]))
            w, lo, hi = (lerp(a[c], b[c], t) for c in (1, 2, 3))
            return (lo + hi)/2 + (hi - lo)/2 * max(0, 1 - min(1, abs(x)/w)**4)**.25
    return 1.3


# Verschraubte Getriebeabdeckung am Bug
for x in (-.95, -.33, .33, .95):
    tube([(x, .56, -2.3), (x, .68, -2.42), (x, .84, -2.455), (x, .98, -2.42), (x, 1.09, -2.3)], .03, GREEN, 8)
    for y, z in ((.68, -2.43), (.84, -2.475), (.98, -2.43)):
        for s in (-1, 1): bolt((x + .05*s, y, z + .025), (0, 0, -1), .018, .03)
tube([(-1.02, 1.1, -2.27), (1.02, 1.1, -2.27)], .028, GREEN, 8)
for i in range(13): bolt((-.96 + i*.16, 1.12, -2.28), (0, .8, -.6), .018, .022)
for s in (-1, 1):
    # Schutzbleche: gebogen um das Antriebsrad, mit umgebördeltem Rand und Stützen
    lip = [(2.5, 1.0), (2.34, 1.075), (-1.9, 1.085), (-2.1, 1.075), (-2.27, 1.03), (-2.42, .94), (-2.5, .82)]
    rows = []
    for z, y in lip:
        rows.append([(x*s, y + d, z) for x, d in ((1.12, 0), (1.765, 0), (1.765, -.05), (1.74, -.05), (1.74, -.022), (1.12, -.022))])
    grid(rows, GREEN)
    for z in (-1.5, -.9, .9, 1.6):
        box((.05, .045, .05), (1.745*s, 1.06, z), 'iron'); bolt((1.765*s, 1.06, z), (s, 0, 0), .016, .012)
    for z, y in ((-2.0, 1.1), (2.2, 1.1)): box((.6, .018, .05), (1.45*s, y, z), GREEN, bevel=.006)
    # Seitenvorgelege und Umlenkradhalter
    lathe((1.02*s, .64, -2.02), (s, 0, 0), [(0, .33), (.08, .33), (.12, .27), (.16, .26)], GREEN, 36)
    for i in range(12): bolt((1.1*s, .64 + sin(tau*i/12)*.3, -2.02 + cos(tau*i/12)*.3), (s, 0, 0), .016, .014)
    lathe((1.05*s, .6, 2.04), (s, 0, 0), [(0, .2), (.06, .2), (.1, .13), (.16, .13)], GREEN, 28)
    # Schwingarme und Anschlagpuffer
    for z in (-1.42, -.71, 0, .71, 1.42):
        k = .26 if z < 1 else -.26
        tube([(1.1*s, .56, z + k), (1.14*s, .5, z + k*.55), (1.14*s, .38, z)], [.075, .062, .07], 'iron', 12)
        cyl((1.1*s, .56, z + k), (1, 0, 0), .105, .07, GREEN, 20, .012)
        box((.08, .07, .1), (1.13*s, .8, z), 'iron', bevel=.015)
    # Scheinwerfer mit Schutzkorb
    c = V((1.2*s, 1.36, -1.98))
    lathe(c, (0, 0, -1), [(-.08, .02), (-.07, .05), (-.02, .085), (.06, .092), (.085, .092), (.085, .078), (.075, .074)], GREEN, 24)
    lathe(c + V((0, 0, -.072)), (0, 0, -1), [(0, .075), (.012, .06), (.018, 0)], 'white', 24)
    tube([c + V((0, -.2, .02)), c + V((0, -.07, .01))], .024, 'iron', 8)
    for k in (-1, 1): tube([c + V((.13*k, -.2, .1)), c + V((.13*k, .05, .06)), c + V((.13*k, .13, -.02)), c + V((.13*k, .09, -.13)), c + V((.13*k, -.14, -.16))], .011, 'iron', 6)
    for y, z in ((.12, -.045), (0, -.14)): tube([c + V((-.13, y, z)), c + V((.13, y, z))], .011, 'iron', 6)
    # Luken von Fahrer und Funker
    y = top(.62, -1.0)
    lathe((.62*s, y - .05, -1.0), (0, 1, 0), [(0, .31), (.07, .31), (.085, .295), (.085, .275), (.075, .27), (.105, .262), (.125, .2), (.132, 0)], GREEN, 36)
    box((.16, .045, .09), (.62*s, y + .06, -.72), 'iron'); tube([(.55*s, y + .09, -.72), (.69*s, y + .09, -.72)], .018, 'iron', 8)
    tube([(.55*s, y + .07, -1.06), (.55*s, y + .11, -1.08), (.69*s, y + .11, -1.08), (.69*s, y + .07, -1.06)], .01, 'iron', 6)
    lathe((.62*s, y + .07, -.93), (0, 1, 0), [(0, .07), (.03, .07), (.035, .055)], GREEN, 18); box((.085, .045, .05), (.62*s, y + .12, -.94), 'dark', bevel=.01)
    # Winkelspiegel davor
    y = top(.62, -1.36)
    box((.24, .1, .12), (.62*s, y + .02, -1.36), GREEN, rot=(.15, 0, 0), bevel=.025); box((.17, .045, .03), (.62*s, y + .035, -1.415), 'glass', rot=(.15, 0, 0), bevel=.004)
    # Abschlepphaken vorn und hinten mit Schäkel
    for z, y, d in ((-2.43, .7, -1), (2.44, .8, 1)):
        for k in (-.035, .035): box((.022, .16, .13), ((.66 + k)*s, y, z + .03*d), 'iron', bevel=.02)
        cyl((.66*s, y, z + .06*d), (1, 0, 0), .02, .12, 'steel', 10)
        tube([((.66 - .045)*s, y, z + .06*d), ((.66 - .05)*s, y - .1, z + .1*d), (.66*s, y - .15, z + .11*d), ((.66 + .05)*s, y - .1, z + .1*d), ((.66 + .045)*s, y, z + .06*d)], .017, 'iron', 8)
    # Auspuff mit Hitzeblech, Rücklicht
    c = (.52*s, 1.0, 2.3)
    lathe(c, (0, .1, 1), [(0, .07), (.28, .07), (.3, .078), (.34, .078), (.34, .058), (.24, .055)], 'rust', 24)
    rows = []
    for z in (2.42, 2.58): rows.append([(c[0] + cos(a)*r, 1.02 + sin(a)*r, z) for r, seq in ((.115, range(13)), (.1, range(12, -1, -1))) for a in (pi*k/12 for k in seq)])
    grid(rows, GREEN)
    lathe((1.3*s, 1.21, 2.42), (0, 0, 1), [(0, .05), (.05, .05), (.055, .04)], 'iron', 16); lathe((1.3*s, 1.21, 2.473), (0, 0, 1), [(0, .038), (.012, .03)], 'mark', 16)
    tube([(1.22*s, 1.15, 2.42), (1.22*s, 1.15, 2.52), (1.22*s, 1.27, 2.52), (1.22*s, 1.27, 2.42)], .009, 'iron', 6); tube([(1.38*s, 1.15, 2.42), (1.38*s, 1.15, 2.52), (1.38*s, 1.27, 2.52), (1.38*s, 1.27, 2.42)], .009, 'iron', 6)
# Bug-MG in der Kugelblende
ball((.34, .34, .28), (.6, 1.24, -1.95), GREEN)
lathe((.6, 1.24, -2.04), (0, -.06, -1), [(0, .075), (.05, .06), (.07, .036), (.3, .03), (.3, .034), (.36, .034), (.36, .014), (.3, .012)], 'iron', 16)
# Ersatzglieder auf dem Bug in ihrem Halter
for i in range(4):
    x = -.82 + i*.25; z = -1.72; y = top(x, z) + .035
    box((.22, .04, .16), (x, y, z), 'iron', rot=(-.38, 0, 0), bevel=.012); box((.2, .03, .045), (x, y + .03, z - .012), 'dark', rot=(-.38, 0, 0), bevel=.01)
    for k in (-1, 1): cyl((x + .07*k, y - .0, z - .085), (1, 0, 0), .018, .05, 'steel', 8)
tube([(-.98, top(.98, -1.75) + .07, -1.77), (.08, top(.08, -1.75) + .07, -1.77)], .012, 'steel', 6)
# ---------- Motordeck: zwei Gitter mit schrägen Lamellen, Klappen, Einfüllstutzen
for s in (-1, 1):
    y = 1.515
    for x in (.1, .74): box((.035, .05, .62), (x*s, y, 1.78), GREEN, bevel=.01)
    for z in (1.47, 2.09): box((.675, .05, .035), (.42*s, y - (.012 if z > 2 else 0), z), GREEN, bevel=.01)
    box((.62, .012, .6), (.42*s, y - .022, 1.78), 'hole', bevel=0)
    for i in range(10): box((.61, .008, .06), (.42*s, y + .004, 1.525 + i*.056), GREEN, rot=(.65, 0, 0), bevel=.002)
    box((.66, .022, .36), (.42*s, 1.535, 1.24), GREEN, bevel=.008)
    for z in (1.12, 1.36): cyl((.1*s, 1.55, z), (0, 0, 1), .02, .09, 'iron', 10)
    tube([(.55*s, 1.54, 1.18), (.55*s, 1.58, 1.18), (.55*s, 1.58, 1.3), (.55*s, 1.54, 1.3)], .011, 'iron', 6)
    lathe((1.05*s, 1.5, 1.3), (0, 1, 0), [(0, .1), (.035, .1), (.045, .085), (.07, .08), (.075, .07)], GREEN, 22); box((.12, .02, .025), (1.05*s, 1.585, 1.3), 'iron', bevel=.006)
    for z in (1.5, 2.06): lathe((.94*s, top(.94, z) - .01, z), (0, 1, 0), [(0, .03), (.02, .03), (.028, .018)], 'iron', 8)
# Werkzeug rechts: Schaufel und Axt, links Brechstange; Kanister und Kiste
y = top(1.42, .2)
tube([(1.36, y + .03, -.35), (1.36, y + .03, .55)], .022, 'wood', 10); tube([(1.28, y + .03, -.38), (1.44, y + .03, -.38)], .02, 'wood', 8)
plate([(-.1, 0), (-.11, .2), (-.06, .29), (0, .32), (.06, .29), (.11, .2), (.1, 0), (.03, -.05), (-.03, -.05)], .018, 'steel', (1.36, y + .035, .6), (pi/2, 0, 0))
tube([(1.56, top(1.56, .2) + .035, -.4), (1.56, top(1.56, .2) + .035, .42)], .02, 'wood', 10)
plate([(-.03, -.05), (.03, -.05), (.05, .06), (.16, .09), (.16, -.09), (.05, -.06)], .03, 'iron', (1.53, top(1.56, .4) + .045, .4), (pi/2, 0, 0))
for z in (-.2, .3): box((.34, .022, .03), (1.46, y + .05, z), 'iron', bevel=.006)
tube([(-1.38, y + .03, -.5), (-1.38, y + .03, .62), (-1.42, y + .05, .7)], .018, 'steel', 8)
box((.36, .2, .62), (-1.42, top(1.42, 1.1) + .08, 1.18), GREEN, bevel=.025); box((.38, .025, .64), (-1.42, top(1.42, 1.1) + .185, 1.18), GREEN, bevel=.01)
for z in (1.0, 1.36): box((.02, .07, .05), (-1.61, top(1.42, 1.1) + .15, z), 'iron', bevel=.006)
for z in (-.3, .4): box((.1, .05, .03), (-1.38, y + .03, z), 'iron', bevel=.008)
for k in range(2):  # Kanister mit Sicke und Griffen
    c = V((1.42, top(1.42, 1.3) + .15, 1.12 + k*.2)); box((.34, .34, .155), c, 'olive', bevel=.03)
    for a in (-.6, .6): box((.3, .025, .165), c, 'olive', rot=(0, 0, a), bevel=.008)
    for x in (-.06, 0, .06): tube([c + V((x, .165, -.05)), c + V((x, .21, -.04)), c + V((x, .21, .04)), c + V((x, .165, .05))], .01, 'olive', 6)
    lathe(c + V((-.13, .16, 0)), (0, 1, 0), [(0, .03), (.03, .03), (.035, .02)], 'iron', 12)
box((.37, .025, .46), (1.42, top(1.42, 1.3) + .0, 1.22), 'iron', bevel=.006); tube([(1.24, top(1.42, 1.3) + .22, 1.22), (1.6, top(1.42, 1.3) + .22, 1.22)], .012, 'burlap', 6)
# Abschleppseil mit Ösen
rope = [V((-1.3, 1.37, 2.2)), V((-1.05, 1.34, 2.4)), V((-.6, 1.25, 2.47)), V((0, 1.21, 2.49)), V((.6, 1.25, 2.47)), V((1.05, 1.34, 2.4)), V((1.3, 1.37, 2.2))]
tube([tuple(p[1:]) for p in soft([[i, *p] for i, p in enumerate(rope)], 5)], .026, 'steel', 8)
for p in (rope[0], rope[-1]): ring(p + V((0, .0, -.09)), (0, 1, 0), .055, .02, 'iron', 18, 8)
for x in (-.85, .85): box((.05, .09, .05), (x, 1.3, 2.43), 'iron')

# ---------- Turm
node('Turret', (0, 1.48, .15), 'Body')
lathe((0, 0, 0), (0, 1, 0), [(-.02, .98), (.05, .98), (.07, .96), (.08, .93)], 'iron', 56)
for i in range(24): bolt((sin(tau*i/24)*.955, .065, cos(tau*i/24)*.955), (0, 1, 0), .016, .014)
TD = [[.05, .92, .94, 1.02], [.2, 1.05, 1.06, 1.24], [.45, 1.03, 1.02, 1.3], [.66, .9, .84, 1.18], [.78, .68, .6, .92], [.82, .4, .34, .6], [.825, .1, .1, .15]]
dome(TD, 2.5, GREEN, n=72)
tube([(p[0]*1.058, .3, p[1]*(1.26 if p[1] > 0 else 1.062)) for p in (((math.copysign(abs(sin(a))**.8, sin(a))), math.copysign(abs(cos(a))**.8, cos(a))) for a in (tau*(.06 + .88*i/60) + pi for i in range(61)))], .014, GREEN, 6)  # Gussnaht
c = V((.4, .76, .3))  # Kommandantenkuppel
lathe(c, (0, 1, 0), [(0, .38), (.03, .375), (.06, .34), (.15, .33), (.17, .315), (.17, .29), (.155, .285), (.185, .27), (.225, .2), (.24, .1), (.242, 0)], GREEN, 40)
for i in range(6):
    a = tau*(i + .5)/6; o = V((sin(a), 0, cos(a)))
    box((.19, .085, .09), c + o*.325 + V((0, .1, 0)), GREEN, rot=(0, a, 0), bevel=.02); box((.13, .042, .02), c + o*.372 + V((0, .1, 0)), 'glass', rot=(0, a, 0), bevel=.003)
box((.2, .05, .08), c + V((0, .19, .3)), 'iron', bevel=.015); cyl(c + V((0, .215, .29)), (1, 0, 0), .024, .24, 'iron', 12)
tube([c + V((-.07, .22, -.1)), c + V((-.07, .265, -.1)), c + V((.07, .265, -.1)), c + V((.07, .22, -.1))], .011, 'iron', 6)
lathe(c + V((0, .22, .03)), (0, 1, 0), [(0, .06), (.03, .06), (.035, .05)], GREEN, 16); box((.07, .04, .04), c + V((0, .265, .03)), 'dark', bevel=.008)
c = V((-.42, .76, .22))  # Luke des Ladeschützen
lathe(c, (0, 1, 0), [(0, .31), (.04, .3), (.06, .28), (.06, .26), (.05, .255), (.085, .24), (.1, .16), (.104, 0)], GREEN, 36)
box((.16, .04, .07), c + V((0, .07, .27)), 'iron', bevel=.012); cyl(c + V((0, .09, .26)), (1, 0, 0), .02, .2, 'iron', 10)
tube([c + V((-.06, .09, -.1)), c + V((-.06, .135, -.1)), c + V((.06, .135, -.1)), c + V((.06, .09, -.1))], .01, 'iron', 6)
for x, z in ((-.38, -.32), (.1, -.36)):  # Winkelspiegel
    lathe((x, .74, z), (0, 1, 0), [(0, .09), (.05, .085), (.055, .07)], GREEN, 20); box((.13, .08, .09), (x, .83, z), GREEN, bevel=.018); box((.09, .04, .02), (x, .835, z - .045), 'glass', bevel=.003)
for s in (-1, 1):
    tube([(.97*s, .44, -.22), (1.11*s, .44, -.2), (1.11*s, .44, .3), (.97*s, .44, .32)], .019, 'iron', 8)
    for z, x in ((-.6, .78), (.75, .8)): ring((x*s, .66 if z < 0 else .71, z), (1, 0, .3), .045, .016, GREEN, 16, 8)  # Kranösen
    for i in range(3):  # Nebelwerfer
        d = V((s*(.55 + i*.14), .55, -1)).normalized(); p = V((s*(.96 + .03*i), .42 + .045*i, -.52 + i*.115)); lathe(p, d, [(-.02, .048), (.2, .048), (.2, .038), (.1, .036)], 'iron', 14); cyl(p + d*.05, d, .056, .03, GREEN, 14)
    box((.06, .08, .36), (.96*s, .4, -.4), GREEN, rot=(0, -.2*s, 0), bevel=.015)
# Heckkorb: Boden, Gitter, Plane, Kisten
for y in (.16, .42): tube([(-.72, y, 1.02), (-.76, y, 1.5), (-.7, y, 1.58), (.7, y, 1.58), (.76, y, 1.5), (.72, y, 1.02)], .016, 'iron', 8)
for x in (-.74, -.45, -.15, .15, .45, .74): tube([(x, .16, 1.57 if abs(x) < .7 else 1.4), (x, .42, 1.57 if abs(x) < .7 else 1.4)], .012, 'iron', 6)
for i in range(7): tube([(-.6 + i*.2, .16, 1.0), (-.6 + i*.2, .16, 1.57)], .011, 'iron', 6)
rows = []  # gerollte Plane, in den Riemen eingeschnürt
for i in range(33):
    x = -.62 + i*1.24/32; r = .135 - .022*max(math.exp(-((x - .33)/.05)**2), math.exp(-((x + .33)/.05)**2))
    rows.append([(x, .33 + cos(tau*k/24)*r*(1 + .04*sin(k*2.1 + i*.4)), 1.43 + sin(tau*k/24)*r*(1 + .03*cos(k*1.7 - i*.5))) for k in range(24)])
grid(rows, 'canvas')
for x in (-.33, .33): cyl((x, .33, 1.43), (1, 0, 0), .122, .045, 'wood', 24); box((.06, .05, .03), (x, .42, 1.34), 'iron', bevel=.008)
box((.42, .18, .18), (-.2, .53, 1.44), 'olive', bevel=.015); box((.44, .03, .2), (-.2, .625, 1.44), 'olive', bevel=.01); box((.05, .06, .02), (-.2, .59, 1.335), 'steel', bevel=.005)
# Antenne mit Feder
c = V((-.62, .7, .72))
lathe(c, (0, 1, 0), [(0, .075), (.05, .07), (.07, .045), (.1, .04)], 'iron', 18)
tube([c + V((cos(t*.9)*.024, .1 + t*.0024, sin(t*.9)*.024)) for t in range(50)], .007, 'steel', 5)
tube([c + V((0, .1, 0)), c + V((-.015, .6, .06)), c + V((-.04, 1.2, .16))], [.012, .008, .005], 'dark', 6)

# ---------- Kanone
node('Gun', (0, .42, -.98), 'Turret')
ball((1.0, .62, .62), (0, 0, .02), GREEN, 48, 24)
lathe((0, 0, 0), (0, 0, -1), [(.14, .285), (.24, .28), (.27, .265), (.28, .25)], GREEN, 40)
for i in range(10): a = tau*i/10; bolt((cos(a)*.255, sin(a)*.255, -.275), (0, 0, -1), .017, .016)
lathe((0, 0, 0), (0, 0, -1), [(.27, .235), (.31, .215), (.33, .222), (.37, .195), (.39, .203), (.43, .177), (.45, .184), (.49, .16), (.52, .165), (.54, .15)], 'canvas', 36)  # Faltenbalg
MZ = 2.95
lathe((0, 0, 0), (0, 0, -1), [(.5, .145), (.56, .145), (.57, .135), (1.3, .12), (1.33, .108), (1.36, .1), (1.75, .097), (1.78, .135), (1.82, .142), (2.12, .142), (2.16, .135), (2.19, .094), (2.58, .087)], 'iron', 32)
lathe((0, 0, 0), (0, 0, -1), [(2.5, .09), (2.52, .115), (2.6, .118), (2.61, .135), (2.67, .135), (2.68, .07), (2.755, .07), (2.765, .135), (2.815, .135), (2.825, .07), (2.89, .07), (2.9, .13), (2.935, .13), (MZ, .118), (MZ, .07), (2.9, .066), (2.7, .062)], 'dark', 32)  # Mündungsbremse
for z in (2.717, 2.857):
    for s in (-1, 1): box((.035, .26, .09), (0, 0, -z), 'dark', rot=(0, 0, pi/2*(s > 0)), bevel=.006) if s > 0 else box((.035, .245, .09), (0, 0, -z), 'dark', bevel=.006)
lathe((.3, .04, 0), (0, 0, -1), [(.1, .075), (.26, .065), (.3, .045), (.34, .034), (.56, .03), (.56, .036), (.62, .036), (.62, .016), (.56, .014)], 'iron', 16)  # Turm-MG
lathe((-.3, .07, 0), (0, 0, -1), [(.1, .07), (.25, .06), (.28, .055), (.28, .035), (.26, .033)], 'dark', 16); lathe((-.3, .07, -.262), (0, 0, -1), [(0, .034), (.004, .03)], 'glass', 14)  # Zielfernrohr
save('panzer')

# ---------- Kette samt Rädern; ein Glied weiter dreht jedes Rad um genau eine Teilung
W, LINKS, PHASES = .6, 64, 6
SPROCKET, IDLER = (-2.02, .64, .33), (2.04, .6, .3)
ROLLERS = [(z, .38, .31) for z in (-1.42, -.71, 0, .71, 1.42)]
cloud = sorted({(w[0] + cos(tau*i/48)*(w[2] + .035), w[1] + sin(tau*i/48)*(w[2] + .035)) for w in [SPROCKET, IDLER] + ROLLERS for i in range(48)})


def half(pts):
    out = []
    for p in pts:
        while len(out) > 1 and (out[-1][0]-out[-2][0])*(p[1]-out[-2][1]) - (out[-1][1]-out[-2][1])*(p[0]-out[-2][0]) <= 0: out.pop()
        out.append(p)
    return out[:-1]


loop = half(cloud) + half(cloud[::-1])  # gegen den Uhrzeigersinn in (z, y), Start links unten
loop.append(loop[0])
length = sum(math.dist(a, b) for a, b in zip(loop, loop[1:]))
pitch = length / LINKS


def spot(d):
    d %= length
    for a, b in zip(loop, loop[1:]):
        k = math.dist(a, b)
        if d <= k: return V((0, lerp(a[1], b[1], d/k), lerp(a[0], b[0], d/k)))
        d -= k
    return V((0, loop[0][1], loop[0][0]))


def wheel(w, parts, phase, drive, rubber):
    z, y, r = w
    at = V((0, y, z))
    side = lambda a, rr, x: at + V((x, sin(a)*rr, cos(a)*rr))
    off = tau/parts*phase
    if drive:
        for s in (-1, 1):  # Zahnkränze
            out = []
            for i in range(parts):
                for da, rr in ((-.5, .86), (-.28, .88), (-.13, 1.06), (.13, 1.06), (.28, .88)): a = tau*(i + da)/parts + off; out.append((a, r*rr))
            n = len(out); vs = [side(a, rr, x) for x in (s*.19, s*.235) for a, rr in out]
            add(vs, [tuple(range(n)), tuple(range(n, 2*n))] + [(i, (i+1) % n, n+(i+1) % n, n+i) for i in range(n)], 'steel')
            lathe(at, (s, 0, 0), [(.15, r*.72), (.25, r*.72), (.265, r*.66), (.255, r*.5), (.27, r*.42), (.285, r*.2)], GREEN, 39)
            for i in range(parts): bolt(side(tau*i/parts + off, r*.63, s*.258), (s, 0, 0), .017, .016)
        cyl(at, (1, 0, 0), r*.55, .4, GREEN, 26)
        return
    for s in (-1, 1):  # Doppelrad mit Gummireifen, dazwischen laufen die Führungszähne
        lathe(at, (s, 0, 0), [(.05, r*.8), (.055, r*.97), (.07, r), (.2, r), (.215, r*.97), (.22, r*.82)], 'dark', 28, hollow=True)
        lathe(at, (s, 0, 0), [(.06, r*.8), (.2, r*.83), (.228, r*.83), (.232, r*.78), (.205, r*.74), (.175, r*.42), (.22, r*.34), (.265, r*.32), (.28, r*.27), (.285, r*.1)], GREEN, 24)
        for i in range(parts):
            a = tau*i/parts + off
            d = V((s, 0, 0)); p = side(a, r*.58, s*.1945); nn = (V((s*1.0, sin(a)*.3, cos(a)*.3))).normalized(); lathe(p, nn, [(-.01, r*.085), (.004, r*.085)], 'hole', 7)
            bolt(side(a + pi/parts, r*.26, s*.28), (s, 0, 0), .011, .012)
    cyl(at, (1, 0, 0), r*.3, .2, 'iron', 16)


clear()
for phase in range(PHASES):
    node(f'Kette{phase}')
    for i in range(LINKS):
        d = (i + phase/PHASES)*pitch
        p = spot(d); f = (spot(d + pitch*.45) - spot(d - pitch*.45)).normalized()
        o = V((0, -f.z, f.y))  # nach außen
        m = lambda x, y, z: p + V((x, 0, 0)) + o*y + f*z

        def slab(x0, x1, y0, y1, z0, z1, c, k=.0):
            vs = [m(x, y, lerp(z0, z1, .5) + (z - lerp(z0, z1, .5))*(1 - k*(y == y1))) for y in (y0, y1) for x, z in ((x0, z0), (x1, z0), (x1, z1), (x0, z1))]
            add(vs, [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], c)
        h = pitch*.42
        slab(-W/2, W/2, -.022, .022, -h, h, 'iron')
        slab(-W/2*.95, W/2*.95, .02, .05, -h*.45, h*.1, 'dark', .35)  # Greifer
        for x in (-.2, 0, .2): slab(x - .022, x + .022, .02, .045, h*.05, h*.85, 'dark', .25)
        slab(-.022, .022, -.085, -.02, -h*.5, h*.5, 'steel')  # Führungszahn
        for s in (-1, 1): cyl(m(s*(W/2 - .01), 0, pitch/2), (1, 0, 0), .024, .06, 'steel', 6)
    for w in ROLLERS: wheel(w, 12, phase/PHASES, False, True)
    wheel(IDLER, 12, phase/PHASES, False, True)
    wheel(SPROCKET, 13, phase/PHASES, True, False)
save('panzer_kette')
print('PITCH', pitch)
