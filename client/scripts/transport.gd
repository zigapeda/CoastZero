## Transportflugzeug der Angreifer (Fahrzeugart 9): Schulterdecker mit zwei Motoren und zwei offenen Türen links, an denen
## je ein Geschütz steht. Ursprung unter dem Rumpf, vorn ist -z. Treffer und Plätze im Server: TRANSPORT und seat_offset
## (sim/vehicles.rs), DOORS (sim/transport.rs); Plätze im Client: TRANSPORT_* (game.gd).
extends RefCounted

const M := preload("res://scripts/models.gd")
const Shape := preload("res://scripts/tank.gd")
const Fighter := preload("res://scripts/fighter.gd")
const Surfaces := preload("res://scripts/surfaces.gd")

## Drehpunkte der Türgeschütze, wie TRANSPORT_DOORS und TRANSPORT_GUN_Y in game.gd
const GUNS := [Vector3(-1.45, 1.6, -3.5), Vector3(-1.45, 1.6, 4.0)]
## Türöffnungen in der linken Wand: z von bis, dazu Schwelle und Sturz
const OPENINGS := [Vector2(-4.6, -2.4), Vector2(2.9, 5.1)]
const SILL := 1.1
const LINTEL := 2.8
const FLOOR := 0.45
## Rumpf: [z, halbe Breite, unten, oben]
const HULL := [[-11.7, 0.25, 1.15, 1.6], [-11.5, 0.62, 0.75, 1.95], [-11.0, 1.02, 0.42, 2.35], [-10.2, 1.36, 0.16, 2.95], [-9.2, 1.58, 0.03, 3.32], [-8.0, 1.65, 0.0, 3.4],
	[-4.6, 1.65, 0.0, 3.4], [-2.4, 1.65, 0.0, 3.4], [2.9, 1.65, 0.0, 3.4], [5.1, 1.65, 0.0, 3.4], [7.0, 1.65, 0.0, 3.4], [9.0, 1.5, 0.35, 3.38], [11.0, 1.1, 1.15, 3.3], [13.0, 0.55, 1.95, 3.15], [14.2, 0.12, 2.5, 2.95]]
const AROUND := 44
const POWER := 4.0
## Motorachsen: Abstand von der Mitte, Höhe, z des Propellers
const ENGINE := Vector3(6.6, 3.0, -4.3)
const PROP := 1.75


static func build(livery := "ally", night := false) -> Node3D:
	var root := Node3D.new()
	var body := M.pivot(root, Vector3.ZERO, "Body")
	_skin(body, HULL, "olive", 1.0, false)
	_skin(body, HULL.slice(4, 12), "olive", 0.955, true)
	_cockpit_glass(body)
	_wings(body)
	_tail(body, livery)
	_cabin(body)
	for side: float in [-1.0, 1.0]:
		_engine(body, side)
	for n in 2:
		var door := M.pivot(body, GUNS[n], "Door%d" % (n + 1))
		door.rotation.y = PI / 2.0
		M.heavy_gun(door)
		M.box(body, Vector3(0.09, GUNS[n].y - FLOOR - 0.06, 0.09), Vector3(GUNS[n].x, (GUNS[n].y + FLOOR) / 2.0 - 0.03, GUNS[n].z), "iron")
		M.box(body, Vector3(0.2, 0.05, 0.5), Vector3(GUNS[n].x + 0.1, FLOOR + 0.03, GUNS[n].z), "iron")
		M.bake(door.get_node("Gun"), [], true)
		M.bake(door, ["Gun"], true)
	M.bake(body, ["Door1", "Door2", "PropL", "PropR", "Glass"], true)
	# Rotlicht in der Kabine, es scheint nur nachts, und Positionslichter: links rot, rechts grün, am Heck weiß
	for z: float in [-3.5, 3.0]:
		M.box(body, Vector3(0.3, 0.06, 0.12), Vector3(0.3, 3.05, z), "flag_theirs", true)
		var light := OmniLight3D.new()
		light.position = Vector3(0.3, 2.7, z)
		light.light_color = Color(1.0, 0.35, 0.25)
		light.light_energy = 0.9
		light.visible = night
		light.omni_range = 6.0
		body.add_child(light)
	for lamp: Array in [[Vector3(-14.5, 3.37, -0.9), "lamp_shut"], [Vector3(14.5, 3.37, -0.9), "lamp_open"], [Vector3(0, 5.2, 14.65), "white"]]:
		M.box(body, Vector3(0.16, 0.12, 0.3), lamp[0], lamp[1], true)
	return root


## Beide Propeller drehen; der Schleier davor bleibt stehen.
static func spin(plane: Node3D, delta: float) -> void:
	for part in ["PropL", "PropR"]:
		(plane.get_node("Body/" + part) as Node3D).rotate_z(delta * 33.0)


## Richtet ein Türgeschütz auf `look` (yaw, pitch in der Welt); `turn` begrenzt es auf den Türausschnitt.
static func aim(plane: Node3D, n: int, look: Vector2, turn: Callable) -> void:
	var door := plane.get_node("Body/Door%d" % (n + 1)) as Node3D
	# Das Flugzeug liegt schräg, gezielt wird aber waagerecht: erst in die Lage des Rumpfs umrechnen.
	var way := plane.basis.inverse() * Vector3(-sin(look.x) * cos(look.y), sin(look.y), -cos(look.x) * cos(look.y))
	door.rotation.y = turn.call(atan2(-way.x, -way.z))
	(door.get_node("Gun") as Node3D).rotation.x = asin(clampf(way.y, -1.0, 1.0))


## Punkt der Haut: Stelle `k` rundum, 0 = rechts, weiter über oben. Links liegen je zwei Ecken genau auf Schwelle und Sturz.
static func _at(section: Array, k: int, grow: float) -> Vector3:
	var a := TAU * k / AROUND
	var y := signf(sin(a)) * pow(absf(sin(a)), 2.0 / POWER)
	if posmod(k, AROUND) == _sill_index():
		y = _share(SILL)
	elif posmod(k, AROUND) == _lintel_index():
		y = _share(LINTEL)
	var x := signf(cos(a)) * pow(1.0 - pow(absf(y), POWER), 1.0 / POWER)
	var half: float = (section[3] - section[2]) / 2.0
	return Vector3(x * section[1] * grow, (section[3] + section[2]) / 2.0 + y * half * grow, section[0])


static func _share(y: float) -> float:
	return (y - 1.7) / 1.7


## Ecke der linken Seite, die der Höhe am nächsten liegt
static func _nearest(share: float) -> int:
	var angle := asin(signf(share) * pow(absf(share), POWER / 2.0))
	return roundi((PI - angle) / TAU * AROUND)


static func _sill_index() -> int:
	return _nearest(_share(SILL))


static func _lintel_index() -> int:
	return _nearest(_share(LINTEL))


static func _skin(parent: Node3D, sections: Array, color: String, grow: float, inside: bool) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(M.COLORS[color])
	st.set_uv(Surfaces.layer(color))
	for i in sections.size() - 1:
		var mid: float = (sections[i][0] + sections[i + 1][0]) / 2.0
		var door: bool = OPENINGS.any(func(o: Vector2) -> bool: return mid > o.x and mid < o.y)
		for k in AROUND:
			if door and k >= _lintel_index() and k < _sill_index():
				continue
			var a0 := _at(sections[i], k, grow)
			var a1 := _at(sections[i], k + 1, grow)
			var b0 := _at(sections[i + 1], k, grow)
			var b1 := _at(sections[i + 1], k + 1, grow)
			for v: Vector3 in ([a0, b1, b0, a0, a1, b1] if inside else [a0, b0, b1, a0, b1, a1]):
				st.add_vertex(v)
	if not inside:  # Bug und Heck schließen
		for end: Array in [sections[0], sections[-1]]:
			var c := Vector3(0, (end[2] + end[3]) / 2.0, end[0])
			for k in AROUND:
				var p := _at(end, k, grow)
				var q := _at(end, k + 1, grow)
				for v: Vector3 in ([c, p, q] if end[0] < 0.0 else [c, q, p]):
					st.add_vertex(v)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = Surfaces.fine()
	parent.add_child(mi)


## Querschnitt zwischen den Stützstellen `i` und `i + 1`
static func _between(i: int, share: float) -> Array:
	return range(4).map(func(n: int) -> float: return lerpf(HULL[i][n], HULL[i + 1][n], share))


## Kanzelscheiben: dunkles Glas auf der oberen Hälfte des Bugs, in Felder geteilt
static func _cockpit_glass(body: Node3D) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(Color("26333a"))
	st.set_uv(Surfaces.layer("steel"))
	# Genau auf den Feldern der Haut, sonst stäche sie hindurch
	var bands := [[_between(2, 0.15), _between(2, 0.97)], [_between(3, 0.06), _between(3, 0.55)]]
	var edge := AROUND / 2
	for band: Array in bands:
		for k in range(3, edge - 3):
			if k in [6, edge / 2 - 1, edge / 2, edge - 7]:
				continue  # Streben
			var a0 := _at(band[0], k, 1.012)
			var a1 := _at(band[0], k + 1, 1.012)
			var b0 := _at(band[1], k, 1.012)
			var b1 := _at(band[1], k + 1, 1.012)
			for v: Vector3 in [a0, b0, b1, a0, b1, a1]:
				st.add_vertex(v)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = Surfaces.fine()
	body.add_child(mi)


## Tragfläche aus Rippen entlang x: [x, z vorn, z hinten, Unterkante, Dicke]
static func _plank(parent: Node3D, ribs: Array, color: String, upright := false) -> void:
	var rings := []
	for r: Array in ribs:
		var ring := []
		for i in 20:
			var a := TAU * i / 20.0
			var along := (1.0 - cos(a)) / 2.0  # 0 = Vorderkante
			var thick := sin(a) * sqrt(along) * (1.0 - along) * 2.6 / 2.0
			var z := lerpf(r[1], r[2], along)
			var y: float = r[3] + r[4] / 2.0 + thick * r[4]
			ring.append(Vector3(y, r[0], z) if upright else Vector3(r[0], y, z))
		rings.append(ring)
	var mi := Shape.loft(parent, rings, color, not upright)
	mi.material_override = Surfaces.fine()


static func _wings(body: Node3D) -> void:
	_plank(body, [[-14.5, -1.2, 0.5, 3.3, 0.14], [-14.0, -1.7, 0.7, 3.25, 0.22], [-7.0, -2.4, 0.95, 3.08, 0.4], [0.0, -2.8, 1.1, 3.0, 0.52], [7.0, -2.4, 0.95, 3.08, 0.4], [14.0, -1.7, 0.7, 3.25, 0.22], [14.5, -1.2, 0.5, 3.3, 0.14]], "olive")
	for side: float in [-1.0, 1.0]:
		# Streifen für die eigene Seite, unter und auf den Flächen
		for n in 3:
			var x := (9.6 + n * 0.55) * side
			M.box(body, Vector3(0.5, 0.012, 2.1), Vector3(x, 3.43, -0.75), "white" if n != 1 else "dark")
			M.box(body, Vector3(0.5, 0.012, 2.1), Vector3(x, 3.09, -0.75), "white" if n != 1 else "dark")
		# Strebe zum Rumpf
		M.rod(body, Vector3(1.6 * side, 1.5, -0.6), Vector3(5.0 * side, 3.12, -0.8), 0.06, "olive")


static func _tail(body: Node3D, livery: String) -> void:
	_plank(body, [[-5.0, 12.4, 13.5, 2.68, 0.1], [-4.6, 12.1, 13.7, 2.66, 0.14], [0.0, 11.4, 14.0, 2.6, 0.24], [4.6, 12.1, 13.7, 2.66, 0.14], [5.0, 12.4, 13.5, 2.68, 0.1]], "olive")
	_plank(body, [[2.9, 10.6, 14.4, -0.14, 0.28], [4.6, 11.9, 14.6, -0.1, 0.2], [5.9, 12.7, 14.6, -0.07, 0.14], [6.2, 13.1, 14.4, -0.04, 0.08]], "olive", true)
	var band := "enemy" if livery == "enemy" else "ally"
	for side: float in [-1.0, 1.0]:
		M.box(body, Vector3(0.02, 0.5, 1.7), Vector3(0.115 * side, 4.7, 13.35), band)
		M.box(body, Vector3(0.02, 0.12, 1.7), Vector3(0.12 * side, 4.36, 13.3), "white")


static func _engine(body: Node3D, side: float) -> void:
	var at := Vector3(ENGINE.x * side, ENGINE.y, 0)
	Shape.tube(body, 0.72, 0.8, -4.0, -3.6, at, "dark", 24)
	Shape.tube(body, 0.8, 0.78, -3.6, -2.2, at, "olive", 24)
	Shape.tube(body, 0.78, 0.3, -2.2, 1.6, at, "olive", 24)
	M.box(body, Vector3(0.14, 0.14, 0.9), at + Vector3(0.62, -0.42, -1.9), "rust")
	var prop := M.pivot(body, Vector3(at.x, at.y, ENGINE.z), "PropL" if side < 0.0 else "PropR")
	Shape.tube(prop, 0.08, 0.26, -0.35, 0.3, Vector3.ZERO, "iron", 16)
	for n in 3:
		var arm := M.pivot(prop, Vector3.ZERO)
		arm.rotation.z = TAU * n / 3.0
		M.box(arm, Vector3(0.2, PROP - 0.1, 0.04), Vector3(0, PROP / 2.0, 0), "dark")
		M.box(arm, Vector3(0.2, 0.12, 0.042), Vector3(0, PROP - 0.02, 0), "yellow")
	M.bake(prop, [], true)
	Fighter.haze(body, "BlurL" if side < 0.0 else "BlurR", Vector3(at.x, at.y, ENGINE.z), PROP + 0.05, 3)


static func _cabin(body: Node3D) -> void:
	M.box(body, Vector3(2.86, 0.08, 15.0), Vector3(0, FLOOR - 0.04, -0.5), "deck_wood")
	for z: float in [-8.0, 7.0]:  # Schotten
		M.box(body, Vector3(2.95, 2.75, 0.08), Vector3(0, 1.75, z), "hull")
	M.box(body, Vector3(0.8, 1.9, 0.02), Vector3(0, 1.4, -7.95), "dark")
	# Spanten, Fenster und Bänke der Springer
	for z: float in [-6.6, -5.2, -1.9, -0.4, 1.1, 2.4, 5.7]:
		for side: float in [-1.0, 1.0]:
			M.box(body, Vector3(0.07, 2.0, 0.08), Vector3(1.51 * side, 1.7, z), "olive")
		M.box(body, Vector3(2.4, 0.07, 0.08), Vector3(0, 3.14, z), "olive")
	for side: float in [-1.0, 1.0]:
		for z: float in ([-1.15, 0.35, 1.75] if side < 0.0 else [-5.9, -4.0, -2.7, -1.15, 0.35, 1.75, 4.0]):
			M.box(body, Vector3(0.05, 0.42, 0.42), Vector3(1.645 * side, 2.05, z), "glass")
			M.box(body, Vector3(0.05, 0.42, 0.42), Vector3(1.56 * side, 2.05, z), "glass")
		var length := 4.6 if side < 0.0 else 9.0
		M.box(body, Vector3(0.5, 0.06, length), Vector3(1.2 * side, 0.72, 0.25), "canvas")
		for n in roundi(length / 1.15) + 1:
			M.rod(body, Vector3(0.98 * side, FLOOR, 0.25 - length / 2.0 + n * length / roundi(length / 1.15)), Vector3(0.98 * side, 0.7, 0.25 - length / 2.0 + n * length / roundi(length / 1.15)), 0.02, "iron")
	# Reißleinenkabel unter der Decke
	M.rod(body, Vector3(-0.45, 2.75, -7.9), Vector3(-0.45, 2.75, 6.9), 0.012, "iron")
	for n in 2:
		var o: Vector2 = OPENINGS[n]
		var mid := (o.x + o.y) / 2.0
		for z: float in [o.x, o.y]:
			M.box(body, Vector3(0.16, LINTEL - SILL + 0.1, 0.08), Vector3(-1.58, (SILL + LINTEL) / 2.0, z), "iron")
		M.box(body, Vector3(0.18, 0.08, o.y - o.x + 0.08), Vector3(-1.58, SILL, mid), "iron")
		M.box(body, Vector3(0.18, 0.08, o.y - o.x + 0.08), Vector3(-1.53, LINTEL, mid), "iron")
		M.box(body, Vector3(0.2, 0.3, 0.3), Vector3(-1.25, FLOOR + 0.15, mid + 0.75), "slab")  # Munitionskiste
		# Sprungampel: grün, es darf jederzeit gesprungen werden
		M.box(body, Vector3(0.04, 0.16, 0.1), Vector3(-1.44, 2.35, o.y + 0.16), "dark")
		M.box(body, Vector3(0.02, 0.07, 0.07), Vector3(-1.42, 2.31, o.y + 0.16), "lamp_open", true)
