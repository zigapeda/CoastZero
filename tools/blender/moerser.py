"""Leichter Mörser des Scharfschützen: Rohr, Bodenplatte, Zweibein. Mündung nach vorn oben (-z). Aufruf:

blender -b --factory-startup --python-exit-code 1 -P tools/blender/moerser.py -- client/models/kulisse [ORDNER_FÜR_BLEND]
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import *

clear(); node('Netz')
LIFT = 1.1
way = (0, sin(LIFT), -cos(LIFT))
foot = (0, .07, .22)
at = lambda t: tuple(foot[k] + way[k]*t for k in range(3))
# Bodenplatte mit Rippen und Kugelpfanne
lathe((0, 0, .22), (0, 1, 0), [(0, .17), (.012, .19), (.03, .19), (.038, .17), (.042, .05), (.07, .045)], 'olive', 32)
for k in range(6):
    a = tau*k/6
    box((.014, .014, .11), (sin(a)*.11, .044, .22 + cos(a)*.11), 'iron', (0, a, 0), .003)
# Rohr mit Verschluss, Ringen und Mündungswulst
lathe(at(0), way, [(0, .03), (.02, .052), (.1, .052), (.11, .044), (.78, .044), (.79, .05), (.83, .05), (.84, .044)], 'olive', 32)
cyl(at(.8405), way, .036, .004, 'dark', 24)
for t in (.5, .56): ring(at(t), way, .046, .007, 'iron', 32, 8)
# Zweibein mit Spindel und Querstrebe
top = at(.53)
def leg(s, t):  # Punkt auf einem Bein, 0 oben an der Schelle, 1 am Fuß
    a, b = (s*.05, top[1] - .01, top[2] - .03), (s*.2, .012, -.36)
    return tuple(a[k] + (b[k] - a[k])*t for k in range(3))
for s in (-1, 1):
    end = leg(s, 1)
    tube([leg(s, 0), end], .012, 'iron', 10)
    ring(leg(s, .6), tuple(leg(s, 1)[k] - leg(s, 0)[k] for k in range(3)), .012, .005, 'iron', 16, 6)
    lathe((end[0], 0, end[2]), (0, 1, 0), [(0, .03), (.012, .03), (.018, .015)], 'iron', 16)
tube([leg(-1, .6), leg(1, .6)], .008, 'iron', 8)  # Querstrebe von Bein zu Bein
box((.13, .035, .04), (0, top[1] - .01, top[2] - .04), 'iron', bevel=.006)
# Richtaufsatz und Trageriemen
box((.03, .06, .035), (-.075, top[1] + .03, top[2]), 'dark', bevel=.005)
save('moerser')
