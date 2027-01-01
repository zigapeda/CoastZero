"""Flugzeugträger der Insel (Konzept): traeger.glb (Body, flag_ours, flag_theirs). Ursprung in Deckmitte auf Deckhöhe, Bug nach -z.
Deckmaße, Turmquader und Geschützplätze stehen so in client/level/insel_konzept.txt; ändert sich die Karte, hier mitziehen.
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from schiff import *

L, W, TAPER = 48., 14., 14.
LADDERS = (-.6*L, 0., .6*L)
GUNS = ((11.8, 45.), (11.8, -43.))
TC, TH, TOP = (9.9, 10.), (2.8, 17.), 6.          # Sockel: Mitte, halbe Maße, Höhe
BC, BH, BTOP = (9.9, 3.), (2.5, 7.5), 10.5       # Brücke
FC, FH, FTOP = (9.9, 18.), (1.8, 3.5), 13.       # Schornstein
LANE, LANE_HALF = -3.2, 9.4
clamp = lambda x, a=0., b=1.: max(a, min(b, x))


def wide(z, y):
    t = clamp((-y - .5)/4.3); fore = clamp((-L + TAPER - z)/TAPER); aft = clamp((z - L + 12)/12)
    return max(.05, (W - .3)*(1 - fore**2.2*lerp(.4, .985, math.sqrt(t)))*(1 - .3*aft*aft)*(1 if t < .6 else math.sqrt(max(0, 1 - ((t - .6)/.42)**2))))


lean = lambda z, y: -(y + .5)*.9*clamp((-L + 9 - z)/9)
skin = lambda s, y, z, d=0.: V((s*(wide(z, y) + d), y, z + lean(z, y)))
clear()
node('Body')
zs = [-L + 1 + i*(2*L - 1.6)/120 for i in range(121)]
band(zs, -.4, -2.45, wide, 'steel', 7, lean); band(zs, -2.45, -2.85, wide, 'dark', 1, lean); band(zs, -2.85, -4.75, wide, 'ship_red', 9, lean)
# ---------- Flugdeck mit runden Enden, Belag, Fugen
rows = []
for x in (-W, -W + .05, W - .05, W):
    k = .04 if abs(x) == W else 0; prof = [(-.42 + k, -L + .24), (-.42 + k, L - .24)] + [(-.21 - cos(a)*(.21 - k), L - .21 + sin(a)*(.21 - k)) for a in (pi*i/10 for i in range(1, 10))] + [(-k, L - .24), (-k, -L + .24)] + [(-.21 + cos(a)*(.21 - k), -L + .21 - sin(a)*(.21 - k)) for a in (pi*i/10 for i in range(1, 10))]
    rows.append([(x, y, z) for y, z in prof])
grid(rows, 'steel')
box((2*W - .7, .03, 2*L - .9), (0, -.004, 0), 'flight_deck', bevel=.004)
FLAT = lambda size, x, z, c, rot=0., y=.016: box((size[0], .016, size[1]), (x, y, z), c, rot=(0, rot, 0), bevel=0)
for i in range(12): FLAT((.35, 4.2), LANE, -L + 7 + i*7.5, 'white')
for s in (-1, 1):
    FLAT((.22, 2*L - 4), LANE + s*LANE_HALF, 0, 'white')
    for i in range(9): FLAT((.7, 3.), LANE - 7.6 + i*1.9, s*(L - 3.4), 'white' if s > 0 else 'yellow')
# Große Decksnummer 7 vor der hinteren Schwelle, lesbar im Anflug von achtern
FLAT((3.4, .7), LANE, 36.2, 'white'); plate([(1.7, -.35), (1.0, -.35), (-.9, 4.2), (-.1, 4.2)], .016, 'white', (LANE, .016, 36.2), (pi/2, 0, 0))
for i in range(5):  # Fangseile auf Böcken mit Umlenkrollen
    z = 15. + i*3.9; tube([(LANE - 9, .05, z), (LANE - 8.3, .085, z), (LANE + 8.3, .085, z), (LANE + 9, .05, z)], .024, 'iron', 8)
    for s in (-1, 1):
        lathe((LANE + s*9.1, .01, z), (0, 1, 0), [(0, .26), (.03, .26), (.05, .2), (.07, .2), (.1, .22), (.13, .2), (.14, .08)], 'iron', 24); box((.5, .03, .9), (LANE + s*9.15, .02, z), 'steel', bevel=.008)
        for x in (3., 6.): box((.16, .07, .1), (LANE + s*x, .045, z), 'dark', bevel=.015)
for z in (-22., 9.):  # Aufzüge: Fuge und gelber Rand
    for s in (-1, 1): FLAT((.12, 9.12), LANE + s*4.5, z, 'yellow'); FLAT((9., .12), LANE, z + s*4.5, 'yellow'); FLAT((.05, 8.8), LANE + s*4.36, z, 'hole'); FLAT((8.76, .05), LANE, z + s*4.36, 'hole')
    for x in (-1, 1):
        for q in (-1, 1): lathe((LANE + x*3.9, .01, z + q*3.9), (0, 1, 0), [(0, .13), (.015, .13), (.018, .05)], 'iron', 16)
for x in (LANE - 4.2, LANE + 4.2):  # Katapultschienen am Bug
    FLAT((.34, 24.), x, -33.5, 'steel'); FLAT((.07, 23.6), x, -33.5, 'hole', y=.019)
    for k in range(13): bolt((x - .13, .022, -45 + k*1.95), (0, 1, 0), .018, .006); bolt((x + .13, .022, -45 + k*1.95), (0, 1, 0), .018, .006)
for i in range(6):  # Zurrpunkte
    for j in range(22):
        x, z = -11.2 + i*3.2, -43 + j*4.1
        if abs(x - LANE) > .4 and not any(abs(z - e) < 5 and abs(x - LANE) < 5 for e in (-22, 9)): lathe((x, .008, z), (0, 1, 0), [(0, .09), (.012, .09), (.013, .06), (.006, .05)], 'iron', 12)
for x, z in GUNS:
    lathe((x, 0, z), (0, 1, 0), [(0, 2.15), (.024, 2.15), (.026, 1.98)], 'yellow', 72); lathe((x, 0, z), (0, 1, 0), [(0, 1.97), (.045, 1.97), (.05, 1.9), (.05, 1.3)], 'iron', 72)
    for k in range(24): a = tau*k/24; bolt((x + sin(a)*1.75, .05, z + cos(a)*1.75), (0, 1, 0), .035, .025)
    for d in (-1.5, 0, 1.5): tube([skin(1, -2.2, z + d), (W - .15, -.42, z + d*1.25)], .1, 'steel', 10)
for s in (-1, 1):
    for l in LADDERS: side_ladder(W, l, s)
    # Deckkante: Wassergang, Leuchten, Abwurfrohre; darunter Stützen, Laufgang, Bullaugen, Hangartore
    tube([(s*(W - .2), .03, z) for z in (-L + .4, L - .4)], .05, 'iron', 8)
    for k in range(24):
        z = -L + 2 + k*4.
        lathe((s*(W - .5), .01, z), (0, 1, 0), [(0, .09), (.03, .08), (.035, .06)], 'iron', 14); ball((.09, .06, .09), (s*(W - .5), .045, z), 'lamplight', 12, 6)
    for z in range(-42, 46, 4):
        if all(abs(z - l) > .7 for l in LADDERS): a = skin(s, -1.9, z); tube([a, (s*(W - .15), -.42, z)], .08, 'steel', 10); tube([skin(s, -.9, z), (s*(W - .15), -.45, z)], .05, 'steel', 8); plate([(0, 0), (.5, 0), (0, -.5)], .05, 'steel', (s*(W - .3), -.42, z), (0, 0 if s < 0 else pi, 0))
    tube([skin(s, -.75, z, .04) for z in zs[8:]], .05, 'iron', 8); tube([skin(s, -2.2, z, .02) for z in zs[8:]], .05, 'iron', 8)
    for z in range(-32, 42, 3):
        if all(abs(z - l) > .8 for l in LADDERS) and z % 12 not in (6, 9): hull_porthole(wide, s, -1.4, z + .5, .2)
    for z in range(-30, 40, 12):  # Rolltore des Hangars
        if all(abs(z + 1.2 - l) > 2.2 for l in LADDERS):
            p = skin(s, -1.45, z + 1.2); box((.08, 1.3, 3.), p, 'iron', bevel=.03); [box((.12, .09, 2.7), p + V((0, -.5 + k*.125, 0)), 'dark', bevel=.02) for k in range(9)]
    for z in (-20, 4, 27): q = skin(s, -2.0, z + .7); lathe(q, (s, 0, 0), [(-.05, .16), (.14, .16), (.14, .12), (.05, .11)], 'iron', 18)
    tube([skin(s, -4.15, z, .06) for z in range(-24, 30)], [.03] + [.1]*52 + [.03], 'ship_red', 8)
    n = V((s, -.15, -.6)).normalized(); h = skin(s, -1.3, -40.5); lathe(h - n*.1, n, [(0, .5), (.12, .5), (.2, .42), (.2, .28), (.05, .24)], 'iron', 28)
    yaw = s*-.5; m = Matrix.Rotation(yaw, 3, 'Y'); A = lambda x, y, z: h + n*.15 + m @ V((x*s, y, z))
    tube([A(.05, .3, 0), A(.08, -1.2, 0)], [.09, .11], 'iron', 10); box((.22, .24, .7), A(.1, -1.2, 0), 'iron', rot=(0, yaw, 0), bevel=.06)
    for e in (-1, 1): tube([A(.1, -1.22, e*.25), A(.14, -1.1, e*.55), A(.15, -.7, e*.68), A(.15, -.45, e*.64)], [.1, .12, .1, .02], 'iron', 10)
    for i in range(12):
        z = -L + 5 + i*8
        if not any(g[0]*s > 0 and abs(g[1] - z) < 2.8 for g in GUNS) and z < L - 1 and all(abs(z - l) > 1 for l in LADDERS): bollard((s*(W - .42), .02, z))
    for x in (3.2, 7.): screw((s*x, -3.5, 45.2), 1.0)
    box((.18, 2., 1.8), (s*5.1, -3.4, 46.2), 'ship_red', bevel=.06)
for x in range(-9, 10, 3):  # Heck: Bullaugen und Plattform
    porthole((x, -1.3, zs[-1] + .02), (0, 0, 1), .2)

# ---------- Kommandoturm
MID = TOP/2; UH = (TH[0] - .1, TH[1] - .2)
house(TC, TH, 0, MID, 'steel'); house(TC, (TH[0] + .05, TH[1] + .05), 0, .16, 'iron'); house(TC, (TH[0] + .06, TH[1] + .06), MID - .05, MID + .12, 'iron'); house(TC, UH, MID + .1, TOP, 'steel'); house(TC, (TH[0] + .1, TH[1]), TOP - .05, TOP + .1, 'iron')
DOORS = (1.5, 18.5)
for i in range(17):
    z = TC[1] - TH[1] + 1.6 + i*1.9
    for s in (-1, 1):
        near = s < 0 and (any(abs(d - z) < 1. for d in DOORS) or 20 < z < 26)
        if not near: porthole(*on_wall(TC, TH, (TC[0], 1.75, z), (s, 0, 0)), .2)
        if not (s < 0 and 21.0 < z < 24.5): porthole(*on_wall(TC, UH, (TC[0], MID + 1.6, z), (s, 0, 0)), .2)
for z in DOORS: door(*on_wall(TC, TH, (TC[0], 1.05, z), (-1, 0, 0)), h=1.85, w=.9)
for s in (-1, 1):
    porthole(*on_wall(TC, TH, (TC[0] + s*1.3, 1.75, 0), (0, 0, -1)), .2); porthole(*on_wall(TC, TH, (TC[0] + s*1.3, 1.75, 0), (0, 0, 1)), .2)
    for z in (-2.5, 5., 12.5) if s < 0 else (-3.5, 2., 8., 14., 20.): raft(*on_wall(TC, UH, (TC[0], MID + .75, z), (s, 0, 0)), l=1.5)
    for z in (-4.5, 9., 15.): lifebuoy(*on_wall(TC, TH, (TC[0], 1.15 if s < 0 else 1.1, z), (s, 0, 0)))
    for z in (-5.4, 5.2, 12.4): p, n = on_wall(TC, TH, (TC[0], .9, z), (s, 0, 0)); box((.16, .6, .5), p + n*.07, 'ship_red', bevel=.03); ring(p + n*.17, n, .15, .03, 'linen', 20, 6)  # Feuerlöschschlauch
    tube([on_wall(TC, TH, (TC[0], 2.45, TC[1] - 15 + k*1.5), (s, 0, 0))[0] + V((s*.05, 0, 0)) for k in range(21)], .035, 'iron', 7)  # Leitung
    p, n = on_wall(TC, TH, (TC[0], .4, -3.2 if s > 0 else 26.3), (s, 0, 0)); rungs(p, n, 19)
    # Turmnummer
    x = TC[0] + s*(UH[0] + .03); q = (pi/2)*s; o = [(-.75, 1.0), (.75, 1.0), (.75, .62), (.0, -1.0), (-.42, -1.0), (.28, .62), (-.75, .62)]; plate(o, .05, 'white', (x, MID + 1.45, 22.75), (0, q, 0))
edge = lambda c, h, y: [(c[0] + lerp(a[0], b[0], k/n)*h[0], y, c[1] + lerp(a[1], b[1], k/n)*h[1]) for (a, b, n) in (((-1, -1), (1, -1), 4), ((1, -1), (1, 1), int(h[1]*1.2)), ((1, 1), (-1, 1), 4), ((-1, 1), (-1, -1), int(h[1]*1.2))) for k in range(n)] + [(c[0] - h[0], y, c[1] - h[1])]
rail(edge(TC, (TH[0] - .2, TH[1] - .45), TOP + .1))
# ---------- Brücke mit umlaufendem Fensterband
Y = BTOP - 1.5
house(BC, BH, TOP, BTOP, 'steel'); house(BC, (BH[0] + .03, BH[1] + .03), Y - .45, Y + .45, 'dark', 0, 12.)
for y, d in ((Y - .56, .09), (Y + .44, .09), (TOP + 1.4, .05)): house(BC, (BH[0] + d, BH[1] + d), y, y + .1, 'steel')
house(BC, (BH[0] + .15, BH[1] + .15), BTOP - .05, BTOP + .15, 'iron')
for i in range(6):
    for s in (-1, 1): box((.6, .62, .06), (BC[0] - 1.75 + i*.7, Y, BC[1] + s*(BH[1] + .03)), 'glass', bevel=.012)
for i in range(14):
    for s in (-1, 1): box((.06, .62, .76), (BC[0] + s*(BH[0] + .03), Y, BC[1] + (i - 6.5)*.95), 'glass', bevel=.012)
for s in (-1, 1):
    for z in (-2.5, .5, 3.5, 6.5): porthole(*on_wall(BC, BH, (BC[0], TOP + 2.0, z + .6), (s, 0, 0)), .19)
    lifebuoy(*on_wall(BC, BH, (BC[0], TOP + .9, 1.9), (s, 0, 0))); p, n = on_wall(BC, BH, (BC[0], 5, 9.2), (s, 0, 0)); rungs((p.x, TOP + .3, p.z), n, 14)
    p, n = on_wall(BC, BH, (BC[0], TOP + 2.7, -3.6), (s, 0, 0)); box((.3, .34, .36), p + n*.1, 'iron', bevel=.03); ball((.2, .22, .2), p + n*.28, 'enemy' if s < 0 else 'medic', 14, 8)
door(*on_wall(BC, BH, (BC[0], TOP + 1.05, 20), (0, 0, 1)), h=1.75, w=.85)
rail(edge(BC, (BH[0] - .15, BH[1] - .2), BTOP + .12))
for x, z in ((-1.7, -6.3), (1.7, -6.3), (-1.7, 8.6), (1.7, 8.6)): searchlight((BC[0] + x, BTOP + .15, z + (0 if z > 0 else 2.6)), (x*.4, .05, -1 if z < 0 else 1), .36)
lathe((BC[0], BTOP + .1, -1.6), (0, 1, 0), [(0, .75), (.06, .75), (.1, .62), (.45, .58), (.47, .78), (1.1, .74), (1.2, .6), (1.22, .1)], 'steel', 36); cyl((BC[0], BTOP + .85, -1.6), (1, 0, 0), .15, 3., 'iron', 20, .02)
for s in (-1, 1): box((.32, .36, .38), (BC[0] + s*1.4, BTOP + .85, -1.6), 'iron', bevel=.05); lathe((BC[0] + s*1.4, BTOP + .85, -1.79), (0, 0, -1), [(0, .12), (.05, .12), (.05, .1), (.03, .09)], 'dark', 18); lathe((BC[0] + s*1.4, BTOP + .85, -1.825), (0, 0, -1), [(0, .095), (.005, .08)], 'glass', 16)
# Mast: Dreibein, Rahen, Funkmessgitter, Kugelradar, Antennen
m0 = V((BC[0], BTOP, BC[1])); M = lambda x, y, z: m0 + V((x, y, z))
tube([M(0, 0, 0), M(0, 5, 0), M(0, 8.2, 0)], [.2, .16, .07], 'steel', 18)
for s in (-1, 1):
    tube([M(s*1.2, 0, 1.2), M(0, 4.8, 0)], .09, 'steel', 12); tube([M(s*.6, 2.4, .6), M(0, 2.4, 0)], .05, 'steel', 8)
    for y, l in ((6.2, 2.1), (4.1, 1.5)): tube([M(0, y, 0), M(s*l, y - .08, 0)], [.06, .035], 'steel', 10); tube([M(0, y + .9, 0), M(s*l*.95, y - .03, 0)], .01, 'dark', 5)
    for x in (.9, 1.5, 2.0): tube([M(s*x, 6.14, 0), M(s*(x*.5 + 1.2), .5, 2.2)], .007, 'linen', 4)
    ball((.17, .19, .17), M(s*2.1, 6.22, 0), 'lamplight', 12, 8)
tube([M(-.6, 2.4, .6), M(.6, 2.4, .6)], .05, 'steel', 8)
for y in range(9): tube([M(-1.5, 4.66 + y*.14, -.34 - .16*(1 - ((y - 4)/4)**2)), M(1.5, 4.66 + y*.14, -.34 - .16*(1 - ((y - 4)/4)**2))], .015, 'iron', 6)
for x in range(-6, 7): tube([M(x*.25, 4.66 + y*.14, -.34 - .16*(1 - ((y - 4)/4)**2)) for y in range(9)], .013, 'iron', 6)
tube([M(0, 5.2, 0), M(0, 5.2, -.5)], .07, 'iron', 10); tube([M(0, 5.2, -.5), M(0, 5.2, -1.15)], .02, 'steel', 6); box((.2, .12, .12), M(0, 5.2, -1.15), 'iron', bevel=.02)
lathe(M(0, 3.3, 0), (0, 1, 0), [(0, .25), (.05, .85), (.1, .87), (.9, .87), (.94, .9), (.97, .85), (.95, .8), (.2, .78)], 'steel', 32)
rungs(M(0, .4, -.19), (0, 0, -1), 10)
for z in (-5., 5.): lathe(M(0, .1, z + .3), (0, 1, 0), [(0, .35), (.25, .3), (.3, .5)], 'iron', 24); ball((1.45, 1.35, 1.45), M(0, 1.0, z + .3), 'white', 36, 20); ring(M(0, .62, z + .3), (0, 1, 0), .6, .035, 'steel', 32, 6)
for x, z, h in ((-2., 6.6, 3.2), (2., 6.6, 3.2), (-2., -5.9, 2.4), (2., -5.9, 2.4)): lathe(M(x, .1, z), (0, 1, 0), [(0, .07), (.2, .06), (.25, .02)], 'iron', 12); tube([M(x, .3, z), M(x*1.05, h, z)], [.018, .005], 'dark', 6)
ball((.16, .22, .16), M(0, 8.3, 0), 'enemy', 12, 8)
# ---------- Schornstein
F = (FC[0], 0, FC[1]); X, Z = FH
fd = lambda keys, c: dome(keys, 2.6, c, at=F, n=72, steps=1)
fd([[TOP, X, Z, Z], [FTOP - .9, X*.93, Z*.96, Z]], 'steel'); fd([[TOP + .05, X + .08, Z + .08, Z + .08], [TOP + .3, X + .06, Z + .06, Z + .06]], 'iron')
fd([[FTOP - 1., X*.96, Z*.985, Z*1.0], [FTOP - .95, X*.985, Z*1.01, Z*1.02], [FTOP - .15, X*.985, Z*1.01, Z*1.02], [FTOP - .05, X*.95, Z*.97, Z*.98]], 'dark'); fd([[FTOP - .1, X*.86, Z*.9, Z*.92], [FTOP - .035, X*.86, Z*.9, Z*.92]], 'hole'); fd([[FTOP - 3., X*.985, Z*1.0, Z*1.005], [FTOP - 2.1, X*.975, Z*.99, Z*1.005]], 'ship_blue')
for y in (TOP + 1.6, TOP + 2.9, FTOP - 1.5): k = lerp(1, .93, (y - TOP)/(FTOP - .9 - TOP)); fd([[y, X*k + .05, Z*k + .15, Z + .05], [y + .09, X*k + .05, Z*k + .15, Z + .05]], 'iron')
for k in range(-5, 6): h = (1 - abs(k/6)**2.6)**(1/2.6); tube([(FC[0] - X*.88*h, FTOP - .06, FC[1] + k*.55), (FC[0], FTOP + .14, FC[1] + k*.55), (FC[0] + X*.88*h, FTOP - .06, FC[1] + k*.55)], .028, 'iron', 6)
tube([(FC[0], FTOP - .04, FC[1] - Z*.9), (FC[0], FTOP + .15, FC[1] - 2.4), (FC[0], FTOP + .15, FC[1] + 2.4), (FC[0], FTOP - .04, FC[1] + Z*.92)], .035, 'iron', 7)
rungs((FC[0], TOP + .4, FC[1] + Z + .02), (0, 0, 1), 20)
for x in (-.7, 0, .7): tube([(FC[0] + x, TOP, FC[1] - Z - .12), (FC[0] + x, FTOP - .2, FC[1] - Z - .05), (FC[0] + x, FTOP + .35, FC[1] - Z - .05)], .09, 'iron', 12)
for x, z in ((-1.5, 12.2), (1.5, 12.2), (-1.5, 23.4), (1.5, 23.4)): vent((TC[0] + x, TOP + .08, z), 1.0, (0, 0, -1 if z < 15 else 1))
for s in (-1, 1): tube([(FC[0] + s*X*.8, FTOP - 1.2, FC[1]), (TC[0] + s*2.4, TOP + .2, FC[1] + 5)], .012, 'dark', 5); tube([M(s*.1, 7.9, 0), (FC[0] + s*.5, FTOP + .1, FC[1] - 2)], .01, 'dark', 5)
hatch((TC[0], TOP + .08, 25.2), (1.2, 1.2))
for c in ('flag_ours', 'flag_theirs'): node(c, (0, 0, 0), 'Body'); flag(M(0, 7.85, .06), 2.0, 1.2, c)
save('traeger')
