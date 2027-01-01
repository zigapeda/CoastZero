"""Landungsboot: boot.glb (Body, Turret, Gun). Ursprung auf der Wasserlinie; Maße wie in client/scripts/boat.gd,
Plätze und Treffer stehen in game.gd (SEATS, BOAT_GUN) und im Server.
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import *

DECK, WALL, RAKE = .4, .16, .25
GUN = (0, 1.6, -1.8)
# [z, halbe Breite oben, halbe Breite am Boden, Boden, Bordkante]
KEYS = soft([[-3.33, 1.6, 1.5, .12, 1.46], [-2.8, 1.62, 1.46, -.08, 1.43], [-2., 1.64, 1.4, -.3, 1.4], [0, 1.65, 1.38, -.38, 1.38],
             [2.2, 1.64, 1.36, -.36, 1.38], [3.1, 1.58, 1.3, -.3, 1.4], [3.45, 1.48, 1.22, -.24, 1.42]], 7)


def raked(x, y, z):
    """Am Bug sind die Bordwände schräg abgeschnitten wie die Klappe davor."""
    return (x, y, z - RAKE*max(y - .2, 0)*max(0, min(1, (-1.8 - z)/1.53)))


def at(z):
    for a, b in zip(KEYS, KEYS[1:]):
        if z <= b[0]:
            t = max(0, (z - a[0])/(b[0] - a[0])); return [lerp(a[c], b[c], t) for c in range(5)]
    return KEYS[-1]


clear()
node('Body')
rows = []
for z, w, f, lo, hi in KEYS:
    out = [(w - .03, hi), (w, hi - .03), (w, hi - .3), (w - .01, .9), (lerp(w, f, .35), .45)]
    out += [(f - .3 + cos(pi/2*i/8)*.36, lo + .3 - sin(pi/2*i/8)*.3) for i in range(9)]
    inn = [(w - WALL + .03, hi), (w - WALL, hi - .03), (w - WALL, DECK + .02), (w - WALL - .02, DECK)]
    rows.append([raked(x, y, z) for x, y in out] + [raked(-x, y, z) for x, y in out[::-1]] + [raked(-x, y, z) for x, y in inn] + [raked(x, y, z) for x, y in inn[::-1]])
grid(rows, 'hull')
hull([[3.33, 1.44, -.24, 1.42], [3.5, 1.46, -.24, 1.43], [3.56, 1.38, -.18, 1.38]], 9, 'hull')
for s in (-1, 1):
    tube([raked(s*(k[1] - WALL/2), k[4] + .025, k[0]) for k in KEYS], .05, 'iron', 12)
    # Scheuerleiste aus Holz mit Bolzen, darunter eine Blechkante
    grid([[raked(s*(k[1] + d), y, k[0]) for d, y in ((-.02, .9), (.045, .91), (.055, .95), (.045, .99), (-.02, 1.0))] for k in KEYS], 'wood')
    tube([raked(s*(lerp(k[1], k[2], .2) + .004), .62, k[0]) for k in KEYS], .016, 'hull', 8)
    for i in range(15): k = at(-3.0 + i*.44); bolt(raked(s*(k[1] + .052), .95, k[0]), (s, 0, 0), .018, .014)
    for z in (-2.3, -1.5, -.7, .1, .9, 1.9, 2.8):  # Spanten innen und Nietreihe außen
        k = at(z); box((.055, .92, .07), (s*(k[1] - WALL - .02), .88, z), 'hull', bevel=.012)
        box((.16, .05, .09), (s*(k[1] - WALL - .05), 1.3, z), 'hull', bevel=.01)
        for y in (.7, .8, 1.1, 1.2): bolt((s*(k[1] + .0), y, z), (s, 0, 0), .014, .01, 'hull')
    for z in (-1.9, .2, 2.3):  # Reifen als Fender an Tauen
        c = V((1.72*s, .72, z))
        lathe(c, (1, 0, 0), [(-.07, .15), (-.085, .19), (-.08, .25), (-.055, .285), (.055, .285), (.08, .25), (.085, .19), (.07, .15), (.05, .135), (-.05, .135)], 'dark', 36, hollow=True)
        for k in range(24): a = tau*k/24; box((.1, .016, .02), c + V((0, sin(a)*.287, cos(a)*.287)), 'dark', rot=(-a, 0, 0), bevel=.003)
        for d in (-.06, .06): tube([c + V((.0, .14, d*.3)), c + V((.09*s, .2, d*.5)), c + V((.085*s, .28, d*.7)), (1.66*s, 1.3, z + d), (1.57*s, 1.445, z + d)], .014, 'linen', 8)
        ring((1.57*s, 1.41, z), (0, 0, 1), .068, .014, 'linen', 16, 6)
    # Doppelpoller, Klampe und Kette am Heck
    for z in (3.3, 3.48): lathe((1.24*s, 1.42, z), (0, 1, 0), [(0, .05), (.15, .045), (.155, .07), (.185, .07), (.195, .05)], 'iron', 18)
    box((.14, .03, .34), (1.24*s, 1.435, 3.39), 'iron', bevel=.01)
    # Positionslichter vorn
    lathe((1.56*s, 1.47, -2.1), (0, 1, 0), [(0, .05), (.03, .05), (.035, .04)], 'iron', 16); ball((.07, .09, .07), (1.56*s, 1.54, -2.1), 'enemy' if s < 0 else 'medic', 14, 8)
    # Schraube und Welle unter Wasser
    c = V((.62*s, -.3, 3.62)); tube([(.62*s, -.2, 3.0), c], .03, 'steel', 10); lathe(c, (0, 0, 1), [(-.05, .05), (.03, .05), (.09, .015)], 'brass', 14)
    for k in range(3): a = tau*k/3; box((.1, .17, .014), c + V((-sin(a)*.1, cos(a)*.1, 0)), 'brass', rot=(0, .5, a), bevel=.004)
    for z, y in ((3.58, .2), (3.58, .95)): tube([(.95*s, y, 3.55), (.95*s, y, 3.61), (1.2*s, y, 3.61), (1.2*s, y, 3.55)], .016, 'iron', 8)  # Steigbügel
    for y in (.45, .7): tube([(.95*s, y, 3.55), (.95*s, y, 3.61), (1.2*s, y, 3.61), (1.2*s, y, 3.55)], .016, 'iron', 8)
box((.05, .42, .3), (0, -.3, 3.66), 'iron', bevel=.015); tube([(0, -.1, 3.6), (0, .2, 3.6)], .03, 'iron', 10)

# ---------- Bugklappe: Blech mit Rippen außen und Trittleisten innen, unten im Scharnier
M0 = turn((-math.atan(RAKE), 0, 0)); O = V((0, .16, -3.32))
P = lambda x, y, z: M0 @ V((x, y, z)) + O
TILT = (-math.atan(RAKE), 0, 0)
rows = []
for y, w, f, b in soft([[0, 1.5, .05, .05], [.06, 1.57, .07, .05], [1.3, 1.6, .07, .05], [1.38, 1.55, .05, .05]], 4):
    rows.append([P(p[0]*w, y, p[1]*(b if p[1] > 0 else f)) for p in ((math.copysign(abs(sin(a))**(1/6), sin(a)), math.copysign(abs(cos(a))**(1/6), cos(a))) for a in (tau*i/40 for i in range(40)))])
grid(rows, 'hull')
for x in (-1.42, -.95, -.48, 0, .48, .95, 1.42): box((.08, 1.2, .07), P(x, .69, -.09), 'hull', rot=TILT, bevel=.014)
for y in (.16, .68, 1.24): box((2.96, .075, .06), P(0, y, -.088), 'hull', rot=TILT, bevel=.014)
for x in (-1.18, -.71, -.24, .24, .71, 1.18):
    for y in (.28, .56, .8, 1.12): bolt(P(x, y, -.068), M0 @ V((0, 0, -1)), .018, .012, 'hull')
for i in range(8): box((2.4, .035, .045), P(0, .26 + i*.13, .062), 'wood', rot=TILT, bevel=.008)
for x in (-1.25, 1.25): box((.05, 1.1, .03), P(x, .72, .06), 'iron', rot=TILT, bevel=.008)
tube([(-1.47, .16, -3.32), (1.47, .16, -3.32)], .05, 'iron', 14)
for i in range(7): cyl((-1.32 + i*.44, .16, -3.32), (1, 0, 0), .075, .16, 'iron', 16, .012)
for s in (-1, 1):  # Ketten zum Herablassen über Rollen
    a, b = V((1.4*s, 1.36, -3.56)), V((1.4*s, 1.14, -2.35)); n = 24
    d = (b - a).normalized()
    for i in range(n):
        c = a.lerp(b, (i + .5)/n); u = V((1, 0, 0)) if i % 2 else d.cross(V((1, 0, 0))).normalized()
        tube([c + d*.036*cos(t) + u*.02*sin(t) for t in (tau*k/10 for k in range(11))], .007, 'iron', 5)
    lathe((1.43*s, 1.14, -2.3), (1, 0, 0), [(-.035, .08), (-.025, .08), (-.01, .05), (.01, .05), (.025, .08), (.035, .08)], 'iron', 22); box((.11, .2, .05), (1.43*s, 1.1, -2.24), 'hull', bevel=.012)
    box((.07, .08, .06), (1.4*s, 1.34, -3.53), 'iron', bevel=.012)

# ---------- Innen
for i in range(16): box((.9 if i > 5 else 2.4, .014, .035), (0, DECK + .008, -2.95 + i*.28), 'iron', bevel=.005)
for s in (-1, 1):
    hull([[-1.25, .43, DECK - .05, .64], [-1.2, .45, DECK - .05, .65], [1.6, .45, DECK - .05, .65], [1.65, .43, DECK - .05, .64]], 14, 'steel', x=s, steps=2)
    for x in (.81, .93, 1.05, 1.17): box((.1, .045, 2.55), (x*s, 1.005, .4), 'wood', bevel=.01)
    for z in (-.75, .02, .79, 1.55):
        tube([(.79*s, .65, z), (.79*s, .95, z), (.82*s, .972, z), (1.15*s, .972, z), (1.18*s, .95, z), (1.18*s, .65, z)], .022, 'iron', 10)
        for x in (.79, 1.18): cyl((x*s, .655, z), (0, 1, 0), .045, .016, 'iron', 14)
        for x in (.81, .93, 1.05, 1.17): bolt((x*s, 1.027, z), (0, 1, 0), .011, .005)
    # Rettungsringe an der Bordwand hinten, Schöpfeimer, Haken
    c = V((1.38*s, 1.0, 2.35)); rows = []
    for k in range(37):
        a = tau*k/36; o = V((0, sin(a), cos(a))); rows.append([c + o*(.17 + cos(tau*j/12)*.05) + V((sin(tau*j/12)*.045, 0, 0)) for j in range(12)])
    grid(rows, ['linen', 'enemy'], pick=lambda i, j: int(i % 9 < 2), caps=False)
# Steuerstand
dome([[DECK, .42, .13, .13], [.5, .4, .12, .12], [1.2, .4, .12, .12], [1.36, .42, .12, .16], [1.4, .38, .1, .13]], 7, 'hull', at=(0, 0, 1.87))
box((.62, .2, .02), (0, 1.28, 2.0), 'iron', rot=(-.12, 0, 0), bevel=.006)
for x in (-.22, 0, .22):
    lathe((x, 1.3, 2.005), (0, .12, 1), [(0, .07), (.022, .07), (.026, .06), (.016, .056)], 'dark', 22); lathe((x, 1.302, 2.021), (0, .12, 1), [(0, .054), (.003, .05)], 'white', 20)
    tube([(x, 1.305, 2.027), (x + .03, 1.333, 2.027)], .004, 'mark', 5)
lathe((0, 1.12, 1.97), (0, 0, 1), [(0, .06), (.05, .045), (.13, .03), (.15, .04), (.165, .02)], 'iron', 16)
ring((0, 1.12, 2.1), (0, 0, 1), .168, .016, 'wood', 32, 10)
for k in range(6): a = tau*k/6; tube([(0, 1.12, 2.1), (cos(a)*.168, 1.12 + sin(a)*.168, 2.1)], .011, 'iron', 6); tube([(cos(a)*.17, 1.12 + sin(a)*.17, 2.1), (cos(a)*.215, 1.12 + sin(a)*.215, 2.1)], [.01, .014], 'wood', 8)
for x in (.27, .34): box((.03, .02, .14), (x, 1.4, 1.92), 'iron', bevel=.004); tube([(x, 1.39, 1.9), (x, 1.52, 1.97 if x > .3 else 1.9)], .01, 'steel', 8); ball((.05, .05, .05), (x, 1.53, 1.97 if x > .3 else 1.9), 'enemy' if x > .3 else 'dark', 12, 8)
lathe((-.26, 1.4, 1.87), (0, 1, 0), [(0, .07), (.03, .07), (.05, .06), (.06, .045)], 'brass', 20); lathe((-.26, 1.455, 1.87), (0, 1, 0), [(0, .044), (.008, .03)], 'glass', 16)  # Kompass
# Windschutz auf dem Steuerstand
for x in (-.38, .38): tube([(x, 1.38, 1.8), (x, 1.66, 1.77)], .012, 'iron', 8)
tube([(-.38, 1.66, 1.77), (.38, 1.66, 1.77)], .012, 'iron', 8)
# Motorhaube mit Lüftung, Auspuff
hull([[2.9, .68, DECK - .05, .98], [2.96, .78, DECK - .05, 1.08], [3.4, .8, DECK - .05, 1.1]], 5, 'hull')
box((1.04, .025, .44), (0, 1.096, 3.18), 'hull', bevel=.008); box((.94, .01, .36), (0, 1.108, 3.18), 'hole', bevel=0)
for i in range(7): box((.93, .01, .045), (0, 1.12, 3.03 + i*.05), 'hull', rot=(.6, 0, 0), bevel=.002)
for s in (-1, 1):
    for z in (3.0, 3.36): bolt((.56*s, 1.09, z), (0, 1, 0), .02, .016)
    tube([(.56*s, 1.06, 2.93), (.56*s, 1.06, 2.88), (.42*s, 1.06, 2.88), (.42*s, 1.06, 2.94)], .01, 'iron', 6)
    lathe((.75*s, .55, 3.48), (0, 0, 1), [(0, .1), (.085, .1), (.09, .07), (.18, .07), (.18, .055), (.1, .05)], 'rust', 22)
# Antenne, Taurolle, Kisten, Kanister, Anker am Heck
lathe((-1.32, 1.4, 2.95), (0, 1, 0), [(0, .05), (.05, .045), (.08, .025), (.12, .02)], 'iron', 14); tube([(-1.32, 1.5, 2.95), (-1.34, 2.1, 3.0), (-1.38, 2.7, 3.1)], [.012, .009, .005], 'dark', 7)
tube([(1.12 + cos(t*.35)*(.15 + .012*sin(t*.05)), DECK + .035 + .062*(t*.35/tau), 2.72 + sin(t*.35)*.15) for t in range(74)], .03, 'linen', 8)
box((.42, .24, .26), (-1.1, DECK + .12, 2.72), 'locker_green', bevel=.012); box((.44, .03, .28), (-1.1, DECK + .25, 2.72), 'locker_green', bevel=.008)
for x in (-1.22, -.98): box((.03, .07, .015), (x, DECK + .21, 2.585), 'iron', bevel=.004)
tube([(-.2, 1.16, 3.33), (.3, 1.16, 3.33)], .02, 'iron', 8); tube([(.3, 1.16, 3.18), (.33, 1.16, 3.26), (.34, 1.16, 3.33), (.33, 1.16, 3.4), (.3, 1.16, 3.48)], [.008, .02, .024, .02, .008], 'iron', 8); ring((-.23, 1.16, 3.33), (0, 1, 0), .035, .01, 'iron', 14, 6)

# ---------- Schweres MG auf Säule
y0 = DECK - GUN[1]
node('Turret', GUN, 'Body')
lathe((0, 0, 0), (0, 1, 0), [(y0, .25), (y0 + .03, .25), (y0 + .045, .22), (y0 + .06, .11), (y0 + .14, .085), (-.34, .07), (-.33, .09), (-.27, .09), (-.26, .065), (-.16, .065), (-.14, .09), (-.11, .09)], 'iron', 28)
for k in range(8): a = tau*k/8; bolt((cos(a)*.2, y0 + .03, sin(a)*.2), (0, 1, 0), .02, .016)
for k in range(4): a = tau*k/4 + pi/4; m = Matrix.Rotation(a, 3, 'Y'); vs = [m @ V((x, y, z)) for x in (-.01, .01) for z, y in ((.07, y0 + .04), (.2, y0 + .04), (.07, y0 + .24))]; add(vs, [(0, 1, 2), (3, 4, 5), (0, 1, 4, 3), (1, 2, 5, 4), (2, 0, 3, 5)], 'iron')
for s in (-1, 1):
    plate([(-.08, -.13), (.08, -.13), (.07, .0), (.04, .05), (-.04, .05), (-.07, .0)], .022, 'iron', (.11*s, 0, -.05), (0, pi/2, 0)); lathe((.115*s, 0, -.05), (s, 0, 0), [(0, .032), (.02, .032), (.03, .02)], 'steel', 14)
tube([(-.11, -.09, .0), (-.2, -.1, .04)], .01, 'iron', 8); ball((.035, .035, .035), (-.21, -.101, .044), 'dark', 10, 8)
node('Gun', (0, 0, 0), 'Turret')
box((.15, .17, .66), (0, .0, -.02), 'dark', bevel=.01); box((.155, .035, .42), (0, .1, -.08), 'iron', bevel=.01); cyl((0, .1, -.3), (1, 0, 0), .02, .16, 'iron', 12)
for s in (-1, 1):
    for z in (-.25, -.05, .15, .27): bolt((.075*s, .05, z), (s, 0, 0), .009, .006); bolt((.075*s, -.06, z), (s, 0, 0), .009, .006)
    tube([(.05*s, .09, .31), (.09*s, .1, .35), (.09*s, .1, .38)], .012, 'iron', 8); tube([(.05*s, -.07, .31), (.09*s, -.08, .35), (.09*s, -.08, .38)], .012, 'iron', 8)
    lathe((.09*s, -.085, .38), (0, 1, 0), [(0, .016), (.02, .023), (.1, .025), (.16, .022), (.185, .015)], 'wood', 16)
box((.05, .06, .014), (0, .02, .325), 'steel', bevel=.004)
tube([(.076, .02, .1), (.12, .02, .1), (.12, .02, .15)], .011, 'steel', 8)
barrel = lambda prof, c, n=24: lathe((0, .03, 0), (0, 0, -1), prof, c, n)
barrel([(.3, .06), (.34, .062), (.36, .052), (.83, .05), (.86, .05), (.87, .03), (1.24, .027)], 'iron')
for i in range(8):
    for j in range(6): a = tau*(j + .5*(i % 2))/6; lathe((cos(a)*.0505, .03 + sin(a)*.0505, -.41 - i*.054), (cos(a), sin(a), 0), [(-.005, .014), (.0015, .014)], 'hole', 8)
barrel([(1.22, .027), (1.24, .036), (1.3, .038), (1.36, .046), (1.36, .034), (1.3, .016)], 'dark')
box((.008, .05, .012), (0, .1, -.84), 'dark', bevel=.002)
for s in (-1, 1): box((.006, .06, .024), (.018*s, .105, -.84), 'iron', bevel=.002); box((.007, .07, .01), (.02*s, .15, .18), 'dark', bevel=.002)
for y in (.12, .152, .185): box((.046, .007, .01), (0, y, .18), 'dark', bevel=.002)
box((.17, .2, .28), (.21, -.06, -.08), 'olive', bevel=.014); box((.18, .025, .29), (.21, .045, -.08), 'olive', bevel=.008); box((.02, .07, .03), (.3, .01, -.08), 'iron', bevel=.004)
for i in range(5): lathe((.085 + i*.03, .085 - i*.004, -.02), (0, 0, -1), [(0, .011), (.1, .011), (.112, .006), (.14, .002)], 'brass', 9)
save('boot')
