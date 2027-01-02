"""Panzermine des Mechanikers, liegt flach auf dem Boden. Aufruf:

blender -b --factory-startup --python-exit-code 1 -P tools/blender/panzermine.py -- client/models/kulisse [ORDNER_FÜR_BLEND]
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import *

UP = (0, 1, 0)
clear(); node('Netz')
# Gehäuse mit Falz, darauf die gewölbte Druckplatte mit Rippen und der Zünder
lathe((0, 0, 0), UP, [(0, .165), (.008, .178), (.035, .18), (.04, .188), (.048, .188), (.053, .18), (.078, .176), (.09, .162), (.092, .14)], 'olive', 40)
lathe((0, .088, 0), UP, [(0, .134), (.012, .134), (.02, .126), (.024, .06), (.024, .0)], 'canvas', 40)
for k in range(8):
    a = tau*k/8
    box((.012, .008, .062), (sin(a)*.09, .111, cos(a)*.09), 'olive', (0, a, 0), .003)
lathe((0, .108, 0), UP, [(0, .042), (.012, .042), (.016, .036)], 'iron', 24)
box((.05, .005, .008), (0, .125, 0), 'dark', bevel=.001)
ring((0, .0665, 0), UP, .1795, .0035, 'yellow', 40, 6)
# Tragegriff an der Seite
for s in (-1, 1): box((.018, .022, .014), (.184, .03, s*.045), 'iron', bevel=.003)
tube([(.188, .03, -.045), (.212, .028, -.04), (.222, .027, -.02), (.222, .027, .02), (.212, .028, .04), (.188, .03, .045)], .0045, 'iron', 8)
save('panzermine')
