## Landungsboot (Fahrzeugart 0) mit rundem Rumpf und Bugklappe; Ursprung auf der Wasserlinie, vorn ist -z.
## Kollision und Treffer im Server: footprint_parts (level.rs), hull_parts, BOAT_GUN und seat_offset
## (sim/vehicles.rs); Plätze im Client: SEATS und BOAT_GUN (game.gd).
extends RefCounted

const M := preload("res://scripts/models.gd")
const Shape := preload("res://scripts/tank.gd")
const Surfaces := preload("res://scripts/surfaces.gd")

const DECK := 0.4
const WALL := 0.16
const GUN := Vector3(0, 1.6, -1.8)
const RAKE := 0.25  # Neigung der Bugklappe nach vorn
## Rumpf: [z, halbe Breite oben, halbe Breite am Boden, Boden, Bordkante]
const HULL := [[-3.33, 1.6, 1.5, 0.12, 1.46], [-2.8, 1.62, 1.46, -0.08, 1.43], [-2.0, 1.64, 1.4, -0.3, 1.4], [0.0, 1.65, 1.38, -0.38, 1.38],
	[2.2, 1.64, 1.36, -0.36, 1.38], [3.1, 1.58, 1.3, -0.3, 1.4], [3.45, 1.48, 1.22, -0.24, 1.42]]


static func build() -> Node3D:
	var root := Node3D.new()
	var body := M.pivot(root, Vector3.ZERO, "Body")
	_hull(body)
	_ramp(body)
	_inside(body)
	var mount := M.pivot(body, GUN, "Turret")
	var gun := M.pivot(mount, Vector3.ZERO, "Gun")
	_gun(mount, gun)
	M.bake(body, ["Turret"], true)
	M.bake(mount, ["Gun"], true)
	M.bake(gun, [], true)
	for part: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		part.material_override = Surfaces.fine()
	return root


## Am Bug sind die Bordwände schräg abgeschnitten wie die Klappe davor.
static func _raked(p: Vector3) -> Vector3:
	return p - Vector3(0, 0, RAKE * maxf(p.y - 0.2, 0.0) * clampf((-1.8 - p.z) / 1.53, 0.0, 1.0))


static func _hull(body: Node3D) -> void:
	var rings := []
	var keys := Shape._smooth(HULL, 4)
	for k: Array in keys:
		# Rechte Hälfte des Querschnitts von der Bordkante außen hinab zum Kiel und innen von der Kante zum Deck
		var out := [Vector2(k[1] - 0.03, k[4]), Vector2(k[1], k[4] - 0.03), Vector2(k[1], k[4] - 0.3), Vector2(lerpf(k[1], k[2], 0.35), 0.45)]
		for i in 6:
			var a := PI / 2.0 * i / 5.0
			out.append(Vector2(k[2] - 0.3 + cos(a) * 0.36, k[3] + 0.3 - sin(a) * 0.3))
		var inner := [Vector2(k[1] - WALL + 0.03, k[4]), Vector2(k[1] - WALL, k[4] - 0.03), Vector2(k[1] - WALL, DECK + 0.02), Vector2(k[1] - WALL - 0.02, DECK)]
		var half := out.duplicate()
		var ring := []
		for p: Vector2 in half:
			ring.append(Vector3(p.x, p.y, k[0]))
		half.reverse()
		for p: Vector2 in half:
			ring.append(Vector3(-p.x, p.y, k[0]))
		for p: Vector2 in inner:
			ring.append(Vector3(-p.x, p.y, k[0]))
		inner.reverse()
		for p: Vector2 in inner:
			ring.append(Vector3(p.x, p.y, k[0]))
		rings.append(ring.map(_raked))
	Shape.loft(body, rings, "hull", false, false)
	# Heckspiegel
	Shape.hull(body, [[3.33, 1.44, -0.24, 1.42], [3.5, 1.46, -0.24, 1.43], [3.56, 1.38, -0.18, 1.38]], 9.0, "hull")
	for side: float in [-1.0, 1.0]:
		# Reling, Scheuerleiste und Spanten
		for i in keys.size() - 1:
			var a := _raked(Vector3(side * (float(keys[i][1]) - WALL / 2.0), float(keys[i][4]) + 0.02, keys[i][0]))
			var b := _raked(Vector3(side * (float(keys[i + 1][1]) - WALL / 2.0), float(keys[i + 1][4]) + 0.02, keys[i + 1][0]))
			M.rod(body, a, b, 0.05, "iron")
			a = _raked(Vector3(side * float(keys[i][1]), 0.95, keys[i][0]))
			b = _raked(Vector3(side * float(keys[i + 1][1]), 0.95, keys[i + 1][0]))
			M.rod(body, a, b, 0.045, "wood")
		for z: float in [-2.3, -1.2, 1.9, 2.8]:
			M.box(body, Vector3(0.05, 0.92, 0.09), Vector3(1.455 * side, 0.88, z), "hull")
		# Reifen als Fender an Tauen
		for z: float in [-1.9, 0.2, 2.3]:
			var tyre := TorusMesh.new()
			tyre.inner_radius = 0.14
			tyre.outer_radius = 0.3
			tyre.rings = 20
			tyre.ring_segments = 10
			var mi := M._instance(body, tyre, Vector3(1.7 * side, 0.72, z), "dark", false)
			mi.rotation.z = PI / 2.0
			M.rod(body, Vector3(1.7 * side, 0.98, z), Vector3(1.58 * side, 1.42, z), 0.015, "linen")
		# Poller am Heck
		M.cylinder(body, 0.05, 0.16, Vector3(1.2 * side, 1.5, 3.42), "iron", 10)
		M.cylinder(body, 0.075, 0.03, Vector3(1.2 * side, 1.59, 3.42), "iron", 10)
	# Ruder unter Wasser
	M.box(body, Vector3(0.05, 0.4, 0.3), Vector3(0, -0.3, 3.6), "iron")


static func _ramp(body: Node3D) -> void:
	var ramp := M.pivot(body, Vector3(0, 0.16, -3.32))
	ramp.rotation.x = -atan(RAKE)
	Shape.dome(ramp, [[0.0, 1.5, 0.05, 0.05], [0.06, 1.57, 0.07, 0.05], [1.3, 1.6, 0.07, 0.05], [1.38, 1.55, 0.05, 0.05]], 12.0, "hull")
	for x: float in [-1.15, -0.4, 0.4, 1.15]:  # Rippen außen
		M.box(ramp, Vector3(0.09, 1.2, 0.07), Vector3(x, 0.68, -0.09), "hull")
	for y: float in [0.3, 1.1]:
		M.box(ramp, Vector3(2.9, 0.08, 0.06), Vector3(0, y, -0.085), "hull")
	for i in 5:  # Trittleisten innen
		M.box(ramp, Vector3(2.4, 0.05, 0.05), Vector3(0, 0.38 + i * 0.2, 0.06), "wood")
	M.rod(body, Vector3(-1.45, 0.16, -3.32), Vector3(1.45, 0.16, -3.32), 0.06, "iron")
	for side: float in [-1.0, 1.0]:  # Seile zum Herablassen
		M.rod(body, Vector3(1.38 * side, 1.38, -3.55), Vector3(1.4 * side, 1.12, -2.3), 0.015, "iron")
		M.cylinder(body, 0.07, 0.05, Vector3(1.4 * side, 1.12, -2.3), "iron", 12).rotation.z = PI / 2.0


static func _inside(body: Node3D) -> void:
	for i in 9:  # Rutschleisten auf dem Deck
		M.box(body, Vector3(0.9 if i > 2 else 2.4, 0.02, 0.05), Vector3(0, DECK + 0.01, -2.9 + i * 0.5), "iron")
	for side: float in [-1.0, 1.0]:
		# Podest und Bank mit Latten auf Bügeln
		Shape.hull(body, [[-1.25, 0.43, DECK - 0.05, 0.64], [-1.2, 0.45, DECK - 0.05, 0.65], [1.6, 0.45, DECK - 0.05, 0.65], [1.65, 0.43, DECK - 0.05, 0.64]], 14.0, "steel").position.x = side
		for x: float in [0.82, 0.97, 1.12]:
			M.box(body, Vector3(0.13, 0.05, 2.5), Vector3(x * side, 1.005, 0.4), "wood")
		for z: float in [-0.75, 0.4, 1.55]:
			M.rod(body, Vector3(0.79 * side, 0.65, z), Vector3(0.79 * side, 0.98, z), 0.025, "iron")
			M.rod(body, Vector3(1.15 * side, 0.65, z), Vector3(1.15 * side, 0.98, z), 0.025, "iron")
			M.rod(body, Vector3(0.79 * side, 0.965, z), Vector3(1.15 * side, 0.965, z), 0.025, "iron")
	# Steuerstand mit Rad, Uhren und Gashebel
	Shape.dome(body, [[DECK, 0.42, 0.13, 0.13], [0.5, 0.4, 0.12, 0.12], [1.2, 0.4, 0.12, 0.12], [1.36, 0.42, 0.12, 0.16], [1.4, 0.38, 0.1, 0.13]], 7.0, "hull").position.z = 1.87
	for i in 3:
		Shape.tube(body, 0.055, 0.055, 2.02, 2.035, Vector3(-0.22 + i * 0.22, 1.32, 0), "white", 12)
	var wheel := M.pivot(body, Vector3(0, 1.12, 2.1))
	wheel.rotation.x = PI / 2.0
	var rim := TorusMesh.new()
	rim.inner_radius = 0.15
	rim.outer_radius = 0.185
	rim.rings = 20
	rim.ring_segments = 8
	M._instance(wheel, rim, Vector3.ZERO, "dark", false)
	for i in 3:
		var a := PI * i / 3.0
		M.rod(wheel, Vector3(cos(a), 0, sin(a)) * 0.165, Vector3(cos(a), 0, sin(a)) * -0.165, 0.012, "iron")
	M.rod(body, Vector3(0, 1.12, 1.95), Vector3(0, 1.12, 2.1), 0.025, "iron")
	M.rod(body, Vector3(0.34, 1.36, 1.9), Vector3(0.34, 1.52, 1.97), 0.014, "iron")
	Shape.ball(body, Vector3.ONE * 0.06, Vector3(0.34, 1.53, 1.97), "enemy")
	# Motorhaube mit Lüftung und Auspuff
	Shape.hull(body, [[2.9, 0.68, DECK - 0.05, 0.98], [2.96, 0.78, DECK - 0.05, 1.08], [3.4, 0.8, DECK - 0.05, 1.1]], 5.0, "hull")
	for i in 5:
		M.box(body, Vector3(0.9, 0.025, 0.035), Vector3(0, 1.1, 3.03 + i * 0.075), "dark")
	for side: float in [-1.0, 1.0]:
		Shape.tube(body, 0.07, 0.07, 3.5, 3.66, Vector3(0.75 * side, 0.55, 0), "rust", 12)
		Shape.tube(body, 0.045, 0.045, 3.655, 3.665, Vector3(0.75 * side, 0.55, 0), "dark", 12)
	# Funkantenne und Taurolle am Heck
	M.rod(body, Vector3(-1.32, 1.4, 2.95), Vector3(-1.38, 2.7, 3.1), 0.012, "dark")
	for i in 3:
		var rope := TorusMesh.new()
		rope.inner_radius = 0.1
		rope.outer_radius = 0.2
		rope.rings = 18
		rope.ring_segments = 8
		M._instance(body, rope, Vector3(1.12, DECK + 0.05 + i * 0.07, 2.85), "linen", false)


## Schweres MG auf Säule; der Schütze steht dahinter und hält die Griffe.
static func _gun(mount: Node3D, gun: Node3D) -> void:
	Shape.dome(mount, [[DECK - GUN.y, 0.24, 0.24, 0.24], [DECK - GUN.y + 0.05, 0.22, 0.22, 0.22], [DECK - GUN.y + 0.12, 0.09, 0.09, 0.09], [-0.2, 0.065, 0.065, 0.065], [-0.12, 0.09, 0.09, 0.09]], 2.0, "iron", 16)
	for side: float in [-1.0, 1.0]:
		M.box(mount, Vector3(0.025, 0.2, 0.14), Vector3(0.11 * side, -0.05, -0.05), "iron")
		M.rod(gun, Vector3(0.09 * side, -0.07, 0.38), Vector3(0.09 * side, 0.09, 0.38), 0.022, "wood")
	M.box(gun, Vector3(0.15, 0.19, 0.66), Vector3(0, 0.01, -0.02), "dark")
	M.box(gun, Vector3(0.13, 0.04, 0.4), Vector3(0, 0.12, -0.08), "iron")
	M.box(gun, Vector3(0.24, 0.03, 0.05), Vector3(0, 0.01, 0.35), "dark")
	Shape.tube(gun, 0.05, 0.055, -0.85, -0.33, Vector3(0, 0.03, 0), "iron", 14)
	for i in 5:
		Shape.tube(gun, 0.06, 0.06, -0.8 + i * 0.1, -0.77 + i * 0.1, Vector3(0, 0.03, 0), "dark", 14)
	Shape.tube(gun, 0.028, 0.028, -1.35, -0.84, Vector3(0, 0.03, 0), "dark", 12)
	Shape.tube(gun, 0.042, 0.036, -1.36, -1.24, Vector3(0, 0.03, 0), "dark", 12)
	M.box(gun, Vector3(0.015, 0.07, 0.02), Vector3(0, 0.1, -0.8), "dark")
	M.box(gun, Vector3(0.06, 0.06, 0.015), Vector3(0, 0.17, 0.2), "dark")
	# Munitionskasten mit Gurt
	M.box(gun, Vector3(0.17, 0.2, 0.28), Vector3(0.21, -0.06, -0.08), "olive")
	for i in 4:
		M.box(gun, Vector3(0.03, 0.025, 0.12), Vector3(0.09 + i * 0.033, 0.075 - i * 0.006, -0.08), "brass")
