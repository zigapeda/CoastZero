## Abgestellter Lastwagen (Kulisse, Quaderart 9): Haube, Fahrerhaus, Pritsche mit Plane, drei Achsen.
## Ursprung am Boden, vorn ist -z; gebaut 6,4 m lang und 2,3 m breit, level_view skaliert auf den Quader.
extends RefCounted

const M := preload("res://scripts/models.gd")
const T := preload("res://scripts/tank.gd")
const Surfaces := preload("res://scripts/surfaces.gd")

const LENGTH := 6.4
const WHEEL := 0.5
const AXLES := [-1.95, 1.1, 2.2]
const TRACK := 0.98

## Netze und ihre Lage. Keine Knoten: Die überleben das Beenden und lassen das fertige Spiel dabei abstürzen.
static var _parts: Array[Array] = []


## Fertiger Lastwagen; alle teilen sich dieselben Netze.
static func build() -> Node3D:
	if _parts.is_empty():
		var made := _make()
		for part: MeshInstance3D in made.find_children("*", "MeshInstance3D", true, false):
			var at := part.transform
			var up := part.get_parent() as Node3D
			while up != made:
				at = up.transform * at
				up = up.get_parent() as Node3D
			_parts.append([part.mesh, part.material_override, at])
		made.free()
	var root := Node3D.new()
	for p in _parts:
		var part := MeshInstance3D.new()
		part.mesh = p[0]
		part.material_override = p[1]
		part.transform = p[2]
		root.add_child(part)
	return root


static func _make() -> Node3D:
	var root := Node3D.new()
	var body := M.pivot(root, Vector3.ZERO, "Body")
	_chassis(body)
	_cab(body)
	_bed(body)
	for z: float in AXLES:
		for side: float in [-1.0, 1.0]:
			_wheel(body, Vector3(side * TRACK, WHEEL, z))
	M.bake(body, [], true)
	for part: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		part.material_override = Surfaces.fine()
	return root


static func _chassis(body: Node3D) -> void:
	for side: float in [-1.0, 1.0]:
		M.box(body, Vector3(0.16, 0.22, 6.1), Vector3(side * 0.45, 0.72, 0.05), "dark")
	M.box(body, Vector3(2.2, 0.2, 0.16), Vector3(0, 0.7, -3.12), "dark")       # Stoßstange vorn
	M.box(body, Vector3(2.1, 0.16, 0.14), Vector3(0, 0.78, 3.18), "dark")      # hinten
	for z: float in AXLES:
		M.rod(body, Vector3(-TRACK, WHEEL, z), Vector3(TRACK, WHEEL, z), 0.07, "dark")
	# Tank unter der Pritsche, Auspuff hinter dem Fahrerhaus
	T.tube(body, 0.24, 0.24, -0.2, 0.7, Vector3(0.82, 0.78, 0), "olive", 14)
	M.rod(body, Vector3(-0.9, 0.75, -0.6), Vector3(-0.9, 2.25, -0.5), 0.05, "dark")


static func _cab(body: Node3D) -> void:
	# Motorhaube: nach vorn leicht abfallend und schmaler
	T.hull(body, [[-3.04, 0.5, 0.86, 1.42], [-2.6, 0.56, 0.86, 1.52], [-1.72, 0.6, 0.86, 1.58]], 4.0, "olive", 28)
	M.box(body, Vector3(0.92, 0.56, 0.05), Vector3(0, 1.12, -3.06), "dark")      # Kühlergrill
	for i in 7:
		M.box(body, Vector3(0.04, 0.5, 0.04), Vector3((i - 3) * 0.12, 1.12, -3.09), "steel")
	# Kotflügel über den Vorderrädern mit Scheinwerfern
	for side: float in [-1.0, 1.0]:
		_guard(body, AXLES[0], side * 0.7, side * 1.24, 0.62, 0.15, PI - 0.15)
		M.box(body, Vector3(0.52, 0.05, 0.9), Vector3(side * 0.97, 0.95, -0.95), "olive")   # Trittbrett
		T.tube(body, 0.14, 0.12, -0.1, 0.06, Vector3(side * 0.82, 1.3, -2.65), "steel", 14)
		M.cylinder(body, 0.11, 0.02, Vector3(side * 0.82, 1.3, -2.76), "glass", 14).rotation.x = PI / 2.0
	# Fahrerhaus mit runden Kanten
	T.hull(body, [[-1.74, 0.98, 0.9, 2.18], [-0.5, 0.98, 0.9, 2.18]], 7.0, "olive", 28)
	M.box(body, Vector3(1.66, 0.5, 0.04), Vector3(0, 1.82, -1.76), "glass")        # Frontscheibe
	M.box(body, Vector3(0.06, 0.52, 0.06), Vector3(0, 1.82, -1.77), "dark")
	for side: float in [-1.0, 1.0]:
		M.box(body, Vector3(0.04, 0.46, 0.62), Vector3(side * 0.99, 1.82, -1.05), "glass")   # Seitenfenster
		M.box(body, Vector3(0.03, 1.02, 0.04), Vector3(side * 0.99, 1.45, -0.62), "dark")    # Türfuge
		M.box(body, Vector3(0.05, 0.04, 0.2), Vector3(side * 1.0, 1.32, -0.85), "steel")     # Griff
		M.rod(body, Vector3(side * 0.98, 1.95, -1.62), Vector3(side * 1.22, 1.95, -1.7), 0.02, "dark")
		M.box(body, Vector3(0.04, 0.22, 0.14), Vector3(side * 1.23, 1.95, -1.7), "dark")     # Spiegel
	# Reserverad hinter dem Fahrerhaus
	var spare := M.pivot(body, Vector3(0, 1.62, -0.36))
	M.cylinder(spare, WHEEL * 0.9, 0.28, Vector3.ZERO, "dark", 20).rotation.x = PI / 2.0
	M.cylinder(spare, WHEEL * 0.55, 0.3, Vector3.ZERO, "olive", 16).rotation.x = PI / 2.0


static func _bed(body: Node3D) -> void:
	M.box(body, Vector3(2.3, 0.12, 3.74), Vector3(0, 1.08, 1.36), "wood")
	for side: float in [-1.0, 1.0]:
		M.box(body, Vector3(0.08, 0.5, 3.74), Vector3(side * 1.11, 1.39, 1.36), "wood")
		for i in 2:
			M.box(body, Vector3(0.09, 0.03, 3.76), Vector3(side * 1.11, 1.26 + i * 0.25, 1.36), "dark")   # Bretterfugen
		for z: float in [0.05, 1.36, 2.67]:
			M.box(body, Vector3(0.1, 0.52, 0.08), Vector3(side * 1.12, 1.39, z), "olive")             # Rungen
		M.box(body, Vector3(0.14, 0.08, 0.1), Vector3(side * 0.95, 0.88, 3.2), "mark")                   # Rücklicht
	M.box(body, Vector3(2.3, 0.5, 0.08), Vector3(0, 1.39, 3.2), "wood")                                   # Bordwand hinten
	# Plane über Spriegel: senkrechte Seiten, oben flach gewölbt, hinten offen bis zur Bordwand
	var rings := []
	for z: float in [-0.48, 3.24]:
		rings.append(_tarp_ring(z, 1.15, 1.6, 2.42))
	T.loft(body, rings, "canvas", true)
	for z: float in [0.3, 1.36, 2.42]:
		T.loft(body, [_tarp_ring(z - 0.05, 1.17, 1.6, 2.44), _tarp_ring(z + 0.05, 1.17, 1.6, 2.44)], "olive", true)
	T.loft(body, [_tarp_ring(3.2, 1.0, 1.66, 2.3), _tarp_ring(3.25, 1.0, 1.66, 2.3)], "dark", true)  # Öffnung hinten


## Querschnitt der Plane: Seiten bis `side_top`, darüber flacher Bogen bis `top`, unten bei `bottom`.
static func _tarp_ring(z: float, half: float, side_top: float, top: float) -> Array:
	var ring := [Vector3(half, side_top - 0.45, z)]
	for i in 13:
		var a := PI * i / 12.0
		var p := T._round(PI / 2.0 - a, 3.0)
		ring.append(Vector3(p.x * half, side_top + maxf(p.y, 0.0) * (top - side_top), z))
	ring.append(Vector3(-half, side_top - 0.45, z))
	return ring


## Gebogener Kotflügel über einem Rad: Bogen um die Achse bei (z, Radhöhe) zwischen den Winkeln a0 und a1.
static func _guard(body: Node3D, z: float, x0: float, x1: float, radius: float, a0: float, a1: float, height := WHEEL) -> void:
	var rings := []
	for i in 13:
		var a := lerpf(a0, a1, i / 12.0)
		var c := Vector3(0, height + sin(a) * radius, z - cos(a) * radius)
		var o := Vector3(0, sin(a), -cos(a)) * 0.05
		rings.append([Vector3(x0, 0, 0) + c, Vector3(x1, 0, 0) + c, Vector3(x1, 0, 0) + c + o, Vector3(x0, 0, 0) + c + o])
	T.loft(body, rings, "olive")
	T.loft(body, rings, "olive", true)  # beidseitig, der Bogen ist dünn


static func _wheel(body: Node3D, at: Vector3) -> void:
	var hub := M.pivot(body, at)
	var disc := func(radius: float, width: float, color: String, sides: int) -> void:
		M.cylinder(hub, radius, width, Vector3.ZERO, color, sides).rotation.z = PI / 2.0
	disc.call(WHEEL, 0.34, "dark", 24)
	disc.call(WHEEL * 0.62, 0.36, "olive", 18)
	disc.call(WHEEL * 0.24, 0.4, "steel", 10)
	for i in 6:
		var out := Vector2.from_angle(TAU * i / 6.0) * WHEEL * 0.44
		for side: float in [-1.0, 1.0]:
			M.cylinder(hub, 0.035, 0.02, Vector3(side * 0.18, out.y, out.x), "dark", 6).rotation.z = PI / 2.0
