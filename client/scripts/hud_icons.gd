extends RefCounted
## Symbole der Anzeige aus Rechtecken, passend zum Blockstil: Name -> [Breite, Höhe, [x, y, b, h] …].

const GUNS: Array[String] = ["rifle", "sniper", "smg", "carbine"]
const CLASSES: Array[String] = ["rifleman", "target", "cross", "wrench"]
const GADGETS := [["grenade", "ammo"], ["mine", "sensor"], ["defib", "smoke"], ["torch", "rocket"]]
const VEHICLES: Array[String] = ["boat", "tank", "heli", "plane", "flak", "cannon", "flak", "mg", "boat"]

const SHAPES := {
	"rifle": [32, 12, [[0, 4, 7, 5], [7, 3, 13, 4], [20, 4, 12, 2], [9, 7, 3, 5], [14, 7, 4, 5], [10, 0, 6, 2], [27, 2, 1, 2]]],
	"sniper": [36, 12, [[0, 5, 8, 5], [8, 4, 12, 4], [20, 5, 16, 2], [10, 8, 3, 4], [9, 0, 11, 2], [11, 2, 2, 2], [17, 2, 2, 2]]],
	"smg": [24, 12, [[0, 3, 2, 5], [2, 4, 5, 1], [7, 2, 12, 5], [19, 3, 5, 2], [8, 7, 3, 5], [13, 7, 3, 5]]],
	"carbine": [30, 12, [[0, 4, 7, 5], [7, 3, 12, 4], [19, 4, 11, 2], [9, 7, 3, 4], [13, 7, 3, 4], [9, 0, 8, 2], [12, 2, 2, 1]]],
	"pistol": [18, 12, [[0, 1, 18, 4], [1, 5, 5, 7], [6, 5, 4, 1], [9, 5, 1, 3]]],
	"grenade": [12, 16, [[4, 0, 4, 3], [8, 1, 3, 2], [10, 3, 2, 5], [2, 4, 7, 1], [1, 5, 9, 9], [3, 14, 5, 2]]],
	"smoke": [12, 16, [[4, 0, 4, 2], [8, 1, 3, 5], [2, 3, 6, 5], [2, 9, 6, 7]]],
	"ammo": [20, 14, [[6, 0, 8, 2], [6, 2, 2, 2], [12, 2, 2, 2], [0, 4, 20, 4], [0, 9, 8, 5], [12, 9, 8, 5], [8, 10, 4, 4]]],
	"mine": [20, 12, [[1, 1, 18, 7], [3, 8, 2, 4], [15, 8, 2, 4]]],
	"sensor": [16, 16, [[7, 8, 2, 8], [4, 14, 8, 2], [5, 5, 6, 4], [1, 2, 2, 8], [13, 2, 2, 8]]],
	"defib": [22, 14, [[0, 4, 7, 10], [2, 0, 3, 4], [15, 4, 7, 10], [17, 0, 3, 4], [11, 3, 2, 4], [9, 6, 3, 2], [9, 8, 2, 4]]],
	"torch": [20, 14, [[0, 8, 5, 6], [4, 5, 10, 3], [13, 2, 3, 4], [17, 0, 3, 2], [18, 4, 2, 2]]],
	"rocket": [34, 12, [[0, 3, 4, 6], [4, 4, 20, 4], [24, 2, 5, 8], [29, 4, 5, 4], [10, 8, 3, 4], [17, 8, 3, 4]]],
	"wrench": [16, 16, [[0, 12, 4, 4], [3, 9, 4, 4], [6, 6, 4, 4], [8, 1, 3, 6], [10, 5, 6, 3], [13, 2, 3, 3]]],
	"cross": [16, 16, [[5, 0, 6, 16], [0, 5, 16, 6]]],
	"target": [16, 16, [[7, 0, 2, 5], [7, 11, 2, 5], [0, 7, 5, 2], [11, 7, 5, 2], [7, 7, 2, 2]]],
	"rifleman": [12, 16, [[3, 0, 6, 5], [1, 6, 10, 6], [2, 12, 3, 4], [7, 12, 3, 4]]],
	"tank": [30, 14, [[8, 0, 10, 5], [18, 1, 12, 2], [2, 5, 22, 4], [0, 9, 26, 5]]],
	"heli": [30, 14, [[2, 0, 22, 2], [12, 2, 2, 2], [6, 4, 12, 7], [18, 5, 10, 2], [27, 2, 3, 5], [5, 12, 14, 2]]],
	"plane": [30, 12, [[0, 4, 26, 4], [26, 1, 1, 10], [9, 8, 10, 3], [0, 0, 4, 4], [12, 2, 6, 2]]],
	"boat": [30, 12, [[0, 5, 30, 4], [3, 9, 24, 3], [4, 0, 7, 5]]],
	"flak": [20, 16, [[4, 12, 14, 4], [7, 8, 7, 4], [11, 5, 3, 3], [14, 2, 3, 3], [17, 0, 3, 2]]],
	"cannon": [30, 12, [[4, 8, 12, 4], [6, 3, 9, 5], [15, 4, 15, 2]]],
	"mg": [28, 14, [[0, 2, 14, 4], [14, 3, 14, 2], [8, 6, 2, 8], [4, 11, 3, 3], [11, 11, 3, 3]]],
	"lamp": [20, 10, [[0, 3, 10, 4], [10, 1, 3, 8], [15, 0, 5, 2], [15, 4, 5, 2], [15, 8, 5, 2]]],
	"flare": [14, 16, [[5, 4, 4, 4], [6, 9, 2, 7], [6, 0, 2, 3], [0, 5, 4, 2], [10, 5, 4, 2], [2, 1, 2, 2], [10, 1, 2, 2]]],
	"skull": [14, 14, [[1, 0, 12, 5], [1, 5, 2, 4], [6, 5, 2, 4], [11, 5, 2, 4], [3, 9, 8, 2], [3, 11, 2, 3], [6, 11, 2, 3], [9, 11, 2, 3]]],
	"star": [14, 14, [[6, 0, 2, 4], [0, 4, 14, 3], [2, 7, 10, 2], [2, 9, 4, 4], [8, 9, 4, 4]]],
}


## Zeichnet mittig um `at`, `height` Pixel hoch.
static func draw(c: Control, shape: String, at: Vector2, height: float, color: Color) -> void:
	var s: Array = SHAPES[shape]
	var scale := height / float(s[1])
	var from := at - Vector2(s[0], s[1]) * scale / 2.0
	for r: Array in s[2]:
		c.draw_rect(Rect2(from + Vector2(r[0], r[1]) * scale, Vector2(r[2], r[3]) * scale), color)


static func width(shape: String, height: float) -> float:
	return float(SHAPES[shape][0]) * height / float(SHAPES[shape][1])


## Womit jemand gerade kämpft: Fahrzeug, Waffe oder Ausrüstung.
static func weapon_of(e: Dictionary, vehicles: Dictionary) -> String:
	if e.is_empty():
		return "skull"
	if e.seated and vehicles.has(e.vehicle):
		return VEHICLES[clampi(vehicles[e.vehicle].type, 0, VEHICLES.size() - 1)]
	var cls := clampi(e.cls, 0, 3)
	if e.rocket:
		return "rocket"
	return GUNS[cls] if e.slot == 0 else "pistol" if e.slot == 1 else GADGETS[cls][e.slot - 2]
