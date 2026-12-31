extends RefCounted
## Flugzeugträger als Teil der Karte: Ursprung in Deckmitte auf Deckhöhe, Bug nach -z.
## Nur Optik; Deck, Bordwand und Turm hält die Kartenkollision auf (`deck … carrier` und drei `box`).
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.
const M := preload("res://scripts/models.gd")
const T := preload("res://scripts/tank.gd")
const C := preload("res://scripts/cruiser.gd")

## Länge, über die der Rumpf unter dem Flugdeck zum Bug hin schmaler wird. Schwimmer hält weiter die
## rechteckige Deckkante auf, deshalb kurz.
const TAPER := 14.0
## Mitte der Landebahn neben dem Turm und ihre halbe Breite
const LANE := 3.2
const LANE_HALF := 9.4


## Halbe Rumpfbreite an der Station z in der Höhe y
static func hull_w(z: float, y: float, l: float, w: float) -> float:
	var t := clampf((-y - 0.5) / 4.3, 0.0, 1.0)
	var fore := clampf((-l + TAPER - z) / TAPER, 0.0, 1.0)
	var aft := clampf((z - l + 12.0) / 12.0, 0.0, 1.0)
	var half := (w - 0.3) * (1.0 - pow(fore, 2.2) * lerpf(0.4, 0.985, sqrt(t))) * (1.0 - 0.3 * aft * aft)
	return maxf(0.05, half * (1.0 if t < 0.6 else sqrt(maxf(0.0, 1.0 - pow((t - 0.6) / 0.42, 2.0)))))


## `tower`: Quader des Kommandoturms als {at, half, top}, der längste zuerst: Sockel, Brücke, Schornstein. `guns`: Geschütze an Deck, `pads`: Hubschrauberplätze, alles als (quer, längs).
static func build(l: float, w: float, tower: Array, guns: Array, pads: Array, flag: String) -> Node3D:
	var root := Node3D.new()
	var b := M.pivot(root, Vector3.ZERO, "Body")
	var wide := func(z: float, y: float) -> float: return hull_w(z, y, l, w)
	var lean := func(z: float, y: float) -> float: return -(y + 0.5) * 0.9 * clampf((-l + 9.0 - z) / 9.0, 0.0, 1.0)
	var zs := []
	for i in 49:
		zs.append(-l + 1.0 + i * (l * 2.0 - 1.6) / 48.0)
	for part: Array in [[-0.4, -2.45, "steel", 6], [-2.45, -2.85, "dark", 1], [-2.85, -4.75, "ship_red", 8]]:
		C.band(b, zs, func(_z: float) -> float: return part[0], func(_z: float) -> float: return part[1], wide, part[2], part[3], lean)
	# Flugdeck: Stahlrahmen mit gerundeten Enden, darauf der raue Belag
	M.box(b, Vector3(w * 2.0, 0.42, l * 2.0 - 0.42), Vector3(0, -0.21, 0), "steel")
	for e: float in [-1.0, 1.0]:
		M.cylinder(b, 0.21, w * 2.0, Vector3(0, -0.21, e * (l - 0.21)), "steel", 16).rotation.z = PI / 2.0
	M.box(b, Vector3(w * 2.0 - 0.7, 0.02, l * 2.0 - 0.9), Vector3(0, 0.0, 0), "flight_deck")
	_lane(b, l, -LANE * signf(tower[0].at.x))
	for p: Vector2 in pads:
		_pad(b, p)
	for p: Vector2 in guns:  # Drehkranz mit gelbem Rand, darunter die Stütze an der Bordwand
		M.cylinder(b, 2.15, 0.03, Vector3(p.x, 0.012, p.y), "yellow", 36)
		M.cylinder(b, 1.95, 0.05, Vector3(p.x, 0.02, p.y), "iron", 36)
	for s: float in [-1.0, 1.0]:
		var ladders: Array[float] = LevelData.ship_ladders(l, 0.0)
		for at in ladders:
			M.ship_ladder(b, Vector3(s * w, 0, at), s * PI / 2.0)
		for z in range(int(-l) + 6, int(l) - 2, 4):  # Stützen unter der Deckkante
			M.rod(b, Vector3(s * hull_w(z, -1.9, l, w), -1.9, z), Vector3(s * (w - 0.15), -0.42, z), 0.09, "steel")
		for z in range(int(-l) + 16, int(l) - 6, 3):
			if not ladders.any(func(at: float) -> bool: return absf(at - z) < 0.8):
				C.porthole(b, Vector3(s * hull_w(z, -1.4, l, w), -1.4, z), Vector3(s, 0, 0), 0.2)
		for i in int(l / 4.0):
			var z := -l + 5.0 + i * 8.0
			if not guns.any(func(p: Vector2) -> bool: return signf(p.x) == s and absf(p.y - z) < 2.8):
				C.bollard(b, Vector3(s * (w - 0.4), 0, z))
	_tower(b, tower, flag)
	C.fuse(b, [])
	return root


## Landebahn: Mittellinie, Ränder, Schwellen, Fangseile und Aufzüge
static func _lane(b: Node3D, l: float, x: float) -> void:
	for i in 12:
		M.box(b, Vector3(0.35, 0.03, 4.2), Vector3(x, 0.012, -l + 7.0 + i * 7.5), "white")
	for s: float in [-1.0, 1.0]:
		M.box(b, Vector3(0.22, 0.03, l * 2.0 - 4.0), Vector3(x + s * LANE_HALF, 0.012, 0), "white")
	for e: float in [-1.0, 1.0]:
		for i in 9:
			M.box(b, Vector3(0.7, 0.03, 3.0), Vector3(x - 7.6 + i * 1.9, 0.014, e * (l - 3.4)), "white" if e > 0 else "yellow")
	for i in 5:
		var z := 20.0 + i * 3.4
		M.rod(b, Vector3(x - 9.0, 0.06, z), Vector3(x + 9.0, 0.06, z), 0.025, "iron")
		for s: float in [-9.1, 9.1]:
			M.cylinder(b, 0.2, 0.12, Vector3(x + s, 0.06, z), "iron", 14)
	for z: float in [-22.0, 9.0]:
		for s: float in [-1.0, 1.0]:
			M.box(b, Vector3(0.12, 0.03, 9.0), Vector3(x + s * 4.5, 0.016, z), "yellow")
			M.box(b, Vector3(9.0, 0.03, 0.12), Vector3(x, 0.016, z + s * 4.5), "yellow")


static func _pad(b: Node3D, p: Vector2) -> void:
	for i in 32:
		var a := TAU * i / 32.0
		M.box(b, Vector3(0.18, 0.03, 0.88), Vector3(p.x + cos(a) * 4.4, 0.02, p.y + sin(a) * 4.4), "white").rotation.y = -a
	for s: float in [-1.0, 1.0]:
		M.box(b, Vector3(0.3, 0.03, 3.6), Vector3(p.x + s * 1.2, 0.022, p.y), "white")
	M.box(b, Vector3(2.4, 0.03, 0.3), Vector3(p.x, 0.022, p.y), "white")


## Kommandoturm genau auf seinen Quadern: langer Sockel mit zwei Decks, darauf vorn die Brücke, hinten der Schornstein.
static func _tower(b: Node3D, parts: Array, flag: String) -> void:
	var c: Vector2 = parts[0].at
	var half: Vector2 = parts[0].half
	var top: float = parts[0].top
	var deck := -signf(c.x)  # Seite zur Landebahn
	var mid := top / 2.0
	C.house(b, c, half, 0, mid, "steel")
	C.house(b, c, half + Vector2(0.06, 0.06), mid - 0.05, mid + 0.12, "iron")
	C.house(b, c, half - Vector2(0.1, 0.2), mid + 0.1, top, "steel")
	C.house(b, c, half + Vector2(0.1, 0.0), top - 0.05, top + 0.1, "iron")
	var doors: Array[float] = [c.y - half.y * 0.5, c.y + half.y * 0.5]
	for i in int((half.y * 2.0 - 2.0) / 1.85):
		var z := c.y - half.y + 1.6 + i * 1.85
		for s: float in [-1.0, 1.0]:
			if s != deck or not doors.any(func(at: float) -> bool: return absf(at - z) < 1.0):
				C.porthole(b, Vector3(c.x + s * half.x, 1.7, z), Vector3(s, 0, 0), 0.2)
			C.porthole(b, Vector3(c.x + s * (half.x - 0.1), mid + 1.6, z), Vector3(s, 0, 0), 0.2)
	for z in doors:
		M.box(b, Vector3(0.06, 2.0, 1.0), Vector3(c.x + deck * half.x, 1.02, z), "iron")
	_edge(b, c, half - Vector2(0.2, 0.4), top + 0.1)
	_bridge(b, parts[1], top, flag)
	_funnel(b, parts[2], top)
	var n := Label3D.new()
	n.text = "7"
	n.font_size = 220
	n.pixel_size = 0.016
	n.modulate = Color("eeeeea")
	n.outline_size = 0
	n.position = Vector3(c.x + deck * (half.x + 0.02), mid + 1.5, c.y + half.y * 0.75)
	n.rotation.y = deck * PI / 2.0
	b.add_child(n)


static func _edge(b: Node3D, c: Vector2, half: Vector2, y: float) -> void:
	var at := func(x: float, z: float) -> Vector3: return Vector3(c.x + x * half.x, y, c.y + z * half.y)
	C.rail(b, [at.call(-1, -1), at.call(1, -1), at.call(1, 1), at.call(-1, 1), at.call(-1, -1)], [])


## Brücke mit umlaufendem Fensterband, darauf Mast, Radar und Flagge
static func _bridge(b: Node3D, part: Dictionary, low: float, flag: String) -> void:
	var c: Vector2 = part.at
	var half: Vector2 = part.half
	var top: float = part.top
	var y := top - 1.5
	C.house(b, c, half, low, top, "steel")
	C.house(b, c, half + Vector2(0.03, 0.03), y - 0.45, y + 0.45, "dark", 0.0, 12.0)
	C.house(b, c, half + Vector2(0.15, 0.15), top - 0.05, top + 0.15, "iron")
	for i in 6:
		for s: float in [-1.0, 1.0]:
			M.box(b, Vector3(0.62, 0.6, 0.06), Vector3(c.x - 1.75 + i * 0.7, y, c.y + s * (half.y + 0.03)), "glass")
	var along := int((half.y * 2.0 - 1.4) / 0.95)
	for i in along:
		for s: float in [-1.0, 1.0]:
			M.box(b, Vector3(0.06, 0.6, 0.75), Vector3(c.x + s * (half.x + 0.03), y, c.y + (i - (along - 1) / 2.0) * 0.95), "glass")
	_edge(b, c, half - Vector2(0.2, 0.2), top + 0.1)
	var m := Vector3(c.x, top, c.y)
	M.rod(b, m, m + Vector3(0, 8.0, 0), 0.16, "steel")
	for s: float in [-1.0, 1.0]:
		M.rod(b, m + Vector3(s * 1.2, 0, 1.0), m + Vector3(0, 4.8, 0), 0.09, "steel")
		M.rod(b, m + Vector3(0, 6.2, 0), m + Vector3(s * 2.0, 6.1, 0), 0.05, "steel")
	M.box(b, Vector3(3.0, 1.1, 0.08), m + Vector3(0, 5.2, -0.3), "iron")
	M.box(b, Vector3(0.03, 1.1, 1.8), m + Vector3(0, 7.3, 0.95), flag)
	for z: float in [-0.65, 0.65]:
		M.cylinder(b, 0.75, 1.0, Vector3(c.x, top + 0.5, c.y + z * half.y), "white", 20)


static func _funnel(b: Node3D, part: Dictionary, low: float) -> void:
	var x: float = part.half.x
	var z: float = part.half.y
	var top: float = part.top
	var f := M.pivot(b, Vector3(part.at.x, 0, part.at.y))
	T.dome(f, [[low, x, z, z], [top - 0.9, x * 0.93, z * 0.96, z]], 2.6, "steel", 36)
	T.dome(f, [[top - 1.0, x * 0.97, z, z], [top - 0.2, x * 0.97, z, z], [top, x * 0.9, z * 0.93, z * 0.96]], 2.6, "dark", 36)
	T.dome(f, [[top - 3.0, x * 0.98, z, z], [top - 2.1, x * 0.97, z, z]], 2.6, "ship_blue", 36)
