## Panzer (Fahrzeugart 1) mit gegossener, runder Wanne und Turm; Ursprung am Boden, vorn ist -z.
## Maße im Skript vor der Vergrößerung: 3,6 m breit, 5 m lang. Kollision und Treffer im Server:
## footprint_parts (level.rs), spec, muzzle_height und TANK_END (sim/vehicles.rs).
extends RefCounted

const M := preload("res://scripts/models.gd")
const Surfaces := preload("res://scripts/surfaces.gd")

## Wie beim Jäger: Die blockigen Figuren mit großem Kopf brauchen größere Fahrzeuge.
const SCALE := 1.3

const TURRET := Vector3(0, 1.48, 0.15)
const GUN := Vector3(0, 0.42, -0.98)  # Drehpunkt des Rohrs im Turm
const MUZZLE := Vector3(0, 0, -2.95)  # Mündung der Kanone, vom Rohrdrehpunkt aus
const COAX := Vector3(0.3, 0.04, -0.62)  # Mündung des Turm-MGs

const TRACK_X := 1.44
const TRACK_WIDTH := 0.6
## Räder einer Kette: (z, y, Radius). Vorn Antriebsrad, hinten Umlenkrad, dazwischen Laufrollen.
const SPROCKET := Vector3(-2.02, 0.64, 0.33)
const IDLER := Vector3(2.04, 0.6, 0.3)
const ROLLERS := [-1.42, -0.71, 0.0, 0.71, 1.42]
const ROLLER := Vector2(0.38, 0.31)  # Höhe der Achse, Radius
const LINKS := 64
## So viele Bilder zeigen, wie die Kette um ein Glied weiterläuft; danach sieht sie wieder gleich aus.
const PHASES := 6

static var _tracks: Array[Mesh] = []
static var _pitch := 0.0


## Netz aus gleich langen Ringen. `up`: Die Ringe liegen waagerecht übereinander statt hintereinander.
static func loft(parent: Node3D, rings: Array, color: String, up := false, closed := true, crisp := false) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(M.COLORS[color])
	st.set_uv(Surfaces.layer(color))
	var n: int = rings[0].size()
	var tri := func(a: Vector3, b: Vector3, c: Vector3) -> void:
		for v: Vector3 in ([a, c, b] if up else [a, b, c]):
			st.add_vertex(v)
	for i in rings.size() - 1:
		for k in n:
			var a0: Vector3 = rings[i][k]
			var a1: Vector3 = rings[i][(k + 1) % n]
			var b0: Vector3 = rings[i + 1][k]
			var b1: Vector3 = rings[i + 1][(k + 1) % n]
			tri.call(a0, a1, b1)
			tri.call(a0, b1, b0)
	if crisp:  # Stirnflächen mit eigener Normale, sonst verzerrt dort die Textur
		st.set_smooth_group(-1)
	for last: bool in ([false, true] if closed else []):
		var ring: Array = rings[-1] if last else rings[0]
		var mid := Vector3.ZERO
		for v: Vector3 in ring:
			mid += v / n
		for k in n:
			if last:
				tri.call(mid, ring[k], ring[(k + 1) % n])
			else:
				tri.call(mid, ring[(k + 1) % n], ring[k])
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = Surfaces.fine()
	parent.add_child(mi)
	return mi


static func _round(angle: float, power: float) -> Vector2:
	var s := sin(angle)
	var c := cos(angle)
	return Vector2(signf(s) * pow(absf(s), 2.0 / power), signf(c) * pow(absf(c), 2.0 / power))


## Weicher Verlauf durch die Stützstellen (erste Spalte = Laufrichtung), `steps` Schritte je Abschnitt.
static func _smooth(keys: Array, steps: int) -> Array:
	var out := []
	for i in keys.size() - 1:
		for s in steps:
			var t := float(s) / steps
			var row := []
			for c in keys[i].size():
				var p0: float = keys[maxi(i - 1, 0)][c]
				var p3: float = keys[mini(i + 2, keys.size() - 1)][c]
				row.append(lerpf(keys[i][c], keys[i + 1][c], t) if c == 0 else cubic_interpolate(keys[i][c], keys[i + 1][c], p0, p3, t))
			out.append(row)
	out.append(keys[-1])
	return out


## Gerundeter Kasten entlang z aus Stützstellen [z, halbe Breite, unten, oben].
static func hull(parent: Node3D, keys: Array, power: float, color: String, around := 36, closed := true) -> MeshInstance3D:
	var rings := []
	for k: Array in _smooth(keys, 4):
		var ring := []
		for i in around:
			var p := _round(TAU * i / around, power)
			ring.append(Vector3(p.x * k[1], (k[2] + k[3]) / 2.0 + p.y * (k[3] - k[2]) / 2.0, k[0]))
		rings.append(ring)
	return loft(parent, rings, color, false, closed)


## Gegossene Haube aus Stützstellen [y, halbe Breite, nach vorn, nach hinten].
static func dome(parent: Node3D, keys: Array, power: float, color: String, around := 36) -> MeshInstance3D:
	var rings := []
	for k: Array in _smooth(keys, 4):
		var ring := []
		for i in around:
			var p := _round(TAU * i / around, power)
			ring.append(Vector3(p.x * k[1], k[0], p.y * (k[3] if p.y > 0.0 else k[2])))
		rings.append(ring)
	return loft(parent, rings, color, true)


## Rundteil entlang z um die Achse durch `at`, vorn Radius `front`, hinten `back`.
static func tube(parent: Node3D, front: float, back: float, z0: float, z1: float, at: Vector3, color: String, sides := 16) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = back
	mesh.bottom_radius = front
	mesh.height = z1 - z0
	mesh.radial_segments = sides
	mesh.rings = 0
	var mi := M._instance(parent, mesh, at + Vector3(0, 0, (z0 + z1) / 2.0), color, false)
	mi.rotation.x = PI / 2.0
	return mi


## Ellipsoid als eigenes Netz: Beim Backen gestauchter Kugeln stimmten die Normalen nicht.
static func ball(parent: Node3D, size: Vector3, at: Vector3, color: String) -> MeshInstance3D:
	var rings := []
	for j in range(1, 12):
		var b := PI * j / 12.0 - PI / 2.0
		var ring := []
		for i in 24:
			var a := TAU * i / 24.0
			ring.append(at + Vector3(sin(a) * cos(b) * size.x, sin(b) * size.y, cos(a) * cos(b) * size.z) / 2.0)
		rings.append(ring)
	return loft(parent, rings, color, true)


## Umlauf der Kette als gleichmäßig verteilte Punkte (z, y): unten nach hinten, oben nach vorn.
static func _path(count: int) -> PackedVector2Array:
	var cloud := PackedVector2Array()
	var wheels := [SPROCKET, IDLER]
	for z: float in ROLLERS:
		wheels.append(Vector3(z, ROLLER.x, ROLLER.y))
	for w: Vector3 in wheels:
		for i in 48:
			cloud.append(Vector2(w.x, w.y) + Vector2.from_angle(TAU * i / 48.0) * (w.z + 0.035))
	var loop := Geometry2D.convex_hull(cloud)  # letzter Punkt = erster
	var length := 0.0
	for i in loop.size() - 1:
		length += loop[i].distance_to(loop[i + 1])
	_pitch = length / LINKS
	var out := PackedVector2Array()
	var step := length / count
	var gone := 0.0
	var next := 0.0
	for i in loop.size() - 1:
		var part := loop[i].distance_to(loop[i + 1])
		while next < gone + part and out.size() < count:
			out.append(loop[i].lerp(loop[i + 1], (next - gone) / part))
			next += step
		gone += part
	return out


## Kette samt Rädern in allen Phasen. Ein Glied weiter dreht jedes Rad um genau eine seiner Teilungen,
## deshalb genügen wenige Netze, die sich alle Panzer teilen.
static func tracks() -> Array[Mesh]:
	if not _tracks.is_empty():
		return _tracks
	var points := _path(LINKS * PHASES)
	for phase in PHASES:
		var root := Node3D.new()
		for i in LINKS:
			var k := i * PHASES + phase
			var here := points[k % points.size()]
			var ahead := points[(k + (PHASES >> 1)) % points.size()]
			var behind := points[posmod(k - (PHASES >> 1), points.size())]
			var link := M.pivot(root, Vector3(0, here.y, here.x))
			var along := (ahead - behind).normalized()
			# Lokal zeigt y nach außen und z entlang der Kette (Umlauf gegen den Uhrzeigersinn).
			var outward := Vector3(0, -along.x, along.y)
			var forth := Vector3(0, along.y, along.x)
			link.basis = Basis(outward.cross(forth), outward, forth)
			M.box(link, Vector3(TRACK_WIDTH, 0.05, _pitch * 0.84), Vector3.ZERO, "iron")
			M.box(link, Vector3(TRACK_WIDTH * 0.94, 0.035, _pitch * 0.28), Vector3(0, 0.035, 0), "dark")
		var turn := float(phase) / PHASES
		for z: float in ROLLERS:
			_wheel(root, Vector3(z, ROLLER.x, ROLLER.y), 12, turn, true)
		_wheel(root, IDLER, 12, turn, true)
		_wheel(root, SPROCKET, 13, turn, false)
		M.bake(root, [], true)
		for child in root.get_children():
			if child is MeshInstance3D:
				_tracks.append((child as MeshInstance3D).mesh)
				break
		root.free()
	return _tracks


## Rad aus Laufring, Scheibe, Nabe und `parts` Löchern oder Zähnen; `turn` 1 = eine Teilung weiter.
static func _wheel(root: Node3D, w: Vector3, parts: int, turn: float, rubber: bool) -> void:
	var axle := M.pivot(root, Vector3(0, w.y, w.x))
	axle.rotation = Vector3(-TAU / parts * turn, 0, 0)
	var disc := func(radius: float, width: float, color: String, sides: int) -> void:
		M.cylinder(axle, radius, width, Vector3.ZERO, color, sides).rotation.z = PI / 2.0
	disc.call(w.z, TRACK_WIDTH * 0.7, "dark" if rubber else "iron", 20)
	disc.call(w.z * 0.78, TRACK_WIDTH * 0.76, "hull", 20)
	disc.call(w.z * 0.34, TRACK_WIDTH * 0.92, "hull", 12)
	disc.call(w.z * 0.16, TRACK_WIDTH * 0.98, "steel", 8)
	for i in parts:
		var out := Vector2.from_angle(TAU * i / parts)
		for side: float in [-1.0, 1.0]:
			var hole := M.cylinder(axle, w.z * 0.09, 0.02, Vector3(side * TRACK_WIDTH * 0.38, out.y * w.z * 0.57, out.x * w.z * 0.57), "dark", 6)
			hole.rotation.z = PI / 2.0
			if not rubber:
				var tooth := M.box(axle, Vector3(0.05, 0.07, 0.05), Vector3(side * TRACK_WIDTH * 0.36, out.y * w.z, out.x * w.z), "steel")
				tooth.rotation.x = PI / 2.0 - out.angle()


## Länge eines Kettenglieds; ein Netz aus tracks() oder aus Blender rollt damit je Phase um ein Glied geteilt durch PHASES.
static func measure() -> void:
	if _pitch == 0.0:
		_path(LINKS)


## Lässt die Ketten laufen: jede Seite so weit, wie sich ihr Boden unter dem Panzer bewegt hat.
static func roll(tank: Node3D) -> void:
	var sides := {-1.0: tank.get_node_or_null("Body/TrackL") as MeshInstance3D, 1.0: tank.get_node_or_null("Body/TrackR") as MeshInstance3D}
	for side: float in sides:
		var track: MeshInstance3D = sides[side]
		if track == null:
			return
		var at := tank.transform * Vector3(side * TRACK_X * SCALE, 0, 0)
		var last: Vector3 = track.get_meta("at", at)
		track.set_meta("at", at)
		var gone := (at - last).dot(-tank.transform.basis.z) / SCALE
		if absf(gone) > 3.0:  # neu aufgestellt
			continue
		var run := fposmod(float(track.get_meta("run", 0.0)) + gone, _pitch)
		track.set_meta("run", run)
		var phases: Array[Mesh] = track.get_meta("phases") if track.has_meta("phases") else tracks()
		track.mesh = phases[mini(int(run / _pitch * PHASES), PHASES - 1)]


static func build() -> Node3D:
	var root := Node3D.new()
	var body := M.pivot(root, Vector3.ZERO, "Body")
	for side: float in [-1.0, 1.0]:
		var track := MeshInstance3D.new()
		track.name = "TrackL" if side < 0.0 else "TrackR"
		track.mesh = tracks()[0]
		track.position.x = side * TRACK_X
		body.add_child(track)
	_hull_parts(body)
	var turret := M.pivot(body, TURRET, "Turret")
	_turret_parts(turret)
	var gun := M.pivot(turret, GUN, "Gun")
	_gun_parts(gun)
	M.bake(body, ["Turret", "TrackL", "TrackR"], true)
	M.bake(turret, ["Gun"], true)
	M.bake(gun, [], true)
	for part: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		part.material_override = Surfaces.fine()
	body.scale = Vector3.ONE * SCALE
	return root


## Zieht eine Umrisslinie in der Farbe seiner Seite um den Panzer ("ally", "enemy", sonst keine).
static func mark(tank: Node3D, livery: String) -> void:
	if tank.get_meta("outline", "") == livery:
		return
	tank.set_meta("outline", livery)
	for part: MeshInstance3D in tank.get_node("Body").find_children("*", "MeshInstance3D", true, false):
		part.material_override = Surfaces.outlined()
		part.material_overlay = Surfaces.outline(livery)


static func _hull_parts(body: Node3D) -> void:
	# Unterwanne zwischen den Ketten mit runder Nase, darüber die breite gegossene Oberwanne.
	hull(body, [[-2.42, 0.95, 0.66, 0.98], [-2.25, 1.06, 0.48, 1.12], [-1.8, 1.1, 0.4, 1.2], [1.9, 1.1, 0.42, 1.2], [2.3, 1.06, 0.56, 1.2], [2.42, 0.98, 0.72, 1.12]], 5.0, "hull")
	hull(body, [[-2.3, 0.98, 1.04, 1.12], [-2.1, 1.22, 1.07, 1.22], [-1.75, 1.58, 1.08, 1.36], [-1.2, 1.74, 1.08, 1.5], [-0.4, 1.76, 1.08, 1.53],
		[1.2, 1.76, 1.08, 1.52], [2.0, 1.72, 1.08, 1.46], [2.35, 1.6, 1.1, 1.38], [2.44, 1.45, 1.13, 1.31]], 4.0, "hull")
	for side: float in [-1.0, 1.0]:
		# Schutzbleche, vorn um das Antriebsrad gebogen, hinten leicht abgewinkelt
		var lip := [Vector2(2.5, 1.0), Vector2(2.34, 1.08), Vector2(-1.9, 1.09), Vector2(-2.18, 1.07), Vector2(-2.4, 0.96), Vector2(-2.5, 0.8)]
		for i in lip.size() - 1:
			var a: Vector2 = lip[i]
			var b: Vector2 = lip[i + 1]
			var plate := M.box(body, Vector3(0.64, 0.03, a.distance_to(b) + 0.02), Vector3(1.45 * side, (a.y + b.y) / 2.0, (a.x + b.x) / 2.0), "hull")
			plate.rotation.x = atan2(b.y - a.y, a.x - b.x)
		# Scheinwerfer mit Bügel
		tube(body, 0.085, 0.06, -0.09, 0.07, Vector3(1.2 * side, 1.34, -1.98), "hull", 14)
		tube(body, 0.07, 0.07, -0.1, -0.088, Vector3(1.2 * side, 1.34, -1.98), "white", 14)
		M.rod(body, Vector3(1.2 * side, 1.12, -1.96), Vector3(1.2 * side, 1.3, -1.96), 0.025, "dark")
		# Luken von Fahrer und Funker mit Winkelspiegeln
		M.cylinder(body, 0.27, 0.07, Vector3(0.62 * side, 1.53, -1.0), "hull", 20)
		M.box(body, Vector3(0.2, 0.09, 0.08), Vector3(0.62 * side, 1.52, -1.33), "dark")
		# Auspuff, Abschlepphaken, Rücklicht
		tube(body, 0.075, 0.075, 0.0, 0.42, Vector3(0.55 * side, 1.0, 2.26), "rust", 12)
		tube(body, 0.055, 0.055, 0.41, 0.425, Vector3(0.55 * side, 1.0, 2.26), "dark", 12)
		M.box(body, Vector3(0.07, 0.16, 0.16), Vector3(0.6 * side, 0.72, -2.42), "iron")
		M.box(body, Vector3(0.07, 0.16, 0.12), Vector3(0.85 * side, 0.82, 2.44), "iron")
		M.box(body, Vector3(0.12, 0.07, 0.04), Vector3(1.3 * side, 1.2, 2.45), "enemy")
		# Werkzeugkasten und Kanister auf den Blechen
		M.box(body, Vector3(0.16, 0.05, 0.9), Vector3(1.5 * side, 1.51, 0.3), "wood" if side > 0.0 else "steel")
	# Kugelblende mit MG in der Bugplatte
	ball(body, Vector3(0.3, 0.3, 0.26), Vector3(0.6, 1.24, -1.96), "hull")
	tube(body, 0.025, 0.03, -0.34, 0.0, Vector3(0.6, 1.24, -2.02), "dark", 8)
	# Ersatzglieder auf der Bugplatte
	for i in 4:
		var spare := M.box(body, Vector3(0.2, 0.045, 0.15), Vector3(-0.8 + i * 0.25, 1.35, -1.72), "iron")
		spare.rotation.x = -0.3
	# Motordeck: Lüftungsgitter und Deckel
	for i in 7:
		M.box(body, Vector3(1.5, 0.035, 0.05), Vector3(0, 1.515 - i * 0.004, 1.45 + i * 0.1), "dark")
	# Abschleppseil hinten
	var rope := [Vector3(-1.2, 1.4, 2.3), Vector3(-0.5, 1.32, 2.47), Vector3(0.5, 1.32, 2.47), Vector3(1.2, 1.4, 2.3)]
	for i in rope.size() - 1:
		M.rod(body, rope[i], rope[i + 1], 0.025, "steel")


static func _turret_parts(turret: Node3D) -> void:
	M.cylinder(turret, 0.98, 0.1, Vector3(0, 0.03, 0), "dark", 28)
	dome(turret, [[0.05, 0.92, 0.94, 1.02], [0.2, 1.05, 1.06, 1.24], [0.45, 1.03, 1.02, 1.3], [0.66, 0.9, 0.84, 1.18], [0.78, 0.68, 0.6, 0.92], [0.82, 0.4, 0.34, 0.6]], 2.5, "hull")
	# Kommandantenkuppel mit Sehschlitzen und Luke, daneben die flache Luke des Ladeschützen
	var cupola := Vector3(0.4, 0.8, 0.3)
	M.cylinder(turret, 0.33, 0.2, cupola, "hull", 24)
	for i in 6:
		var a := TAU * (i + 0.5) / 6.0
		var slit := M.box(turret, Vector3(0.17, 0.06, 0.04), cupola + Vector3(sin(a) * 0.32, 0.03, cos(a) * 0.32), "dark")
		slit.rotation.y = a
	ball(turret, Vector3(0.6, 0.14, 0.6), cupola + Vector3(0, 0.1, 0), "hull")
	M.box(turret, Vector3(0.2, 0.03, 0.03), cupola + Vector3(0, 0.18, 0.08), "dark")
	M.cylinder(turret, 0.26, 0.08, Vector3(-0.42, 0.79, 0.22), "hull", 20)
	M.box(turret, Vector3(0.18, 0.1, 0.1), Vector3(-0.38, 0.8, -0.28), "dark")
	# Griffe, Stauraum am Heck: Plane und Kanister, Antenne
	for side: float in [-1.0, 1.0]:
		M.rod(turret, Vector3(1.09 * side, 0.4, -0.2), Vector3(1.09 * side, 0.4, 0.3), 0.018, "iron")
		for z: float in [-0.2, 0.3]:
			M.rod(turret, Vector3(0.96 * side, 0.4, z), Vector3(1.09 * side, 0.4, z), 0.018, "iron")
	M.box(turret, Vector3(1.3, 0.04, 0.36), Vector3(0, 0.2, 1.34), "iron")
	var tarp := M.cylinder(turret, 0.15, 1.2, Vector3(0, 0.37, 1.36), "canvas", 14)
	tarp.rotation.z = PI / 2.0
	for x: float in [-0.35, 0.35]:
		M.cylinder(turret, 0.158, 0.05, Vector3(x, 0.37, 1.36), "wood", 14).rotation.z = PI / 2.0
	M.cylinder(turret, 0.05, 0.12, Vector3(-0.62, 0.78, 0.72), "iron", 8)
	M.rod(turret, Vector3(-0.62, 0.8, 0.72), Vector3(-0.66, 1.9, 0.86), 0.012, "dark")


static func _gun_parts(gun: Node3D) -> void:
	# Runde Blende, Rohr mit Verstärkung und Mündungsbremse
	ball(gun, Vector3(1.0, 0.62, 0.62), Vector3(0, 0, 0.02), "hull")
	tube(gun, 0.17, 0.25, -0.5, -0.15, Vector3.ZERO, "dark", 20)
	tube(gun, 0.115, 0.135, -1.35, -0.48, Vector3.ZERO, "dark", 18)
	tube(gun, 0.085, 0.1, -2.6, -1.33, Vector3.ZERO, "dark", 18)
	tube(gun, 0.13, 0.13, -2.7, -2.56, Vector3.ZERO, "dark", 18)
	tube(gun, 0.09, 0.09, -2.84, -2.68, Vector3.ZERO, "dark", 14)
	tube(gun, 0.13, 0.12, MUZZLE.z, -2.82, Vector3.ZERO, "dark", 18)
	tube(gun, 0.065, 0.065, MUZZLE.z - 0.004, MUZZLE.z + 0.01, Vector3.ZERO, "hole", 14)
	tube(gun, 0.03, 0.035, COAX.z, -0.1, Vector3(COAX.x, COAX.y, 0), "dark", 10)


## Mündung von Kanone oder Turm-MG in der Welt.
static func muzzle(tank: Node3D, cannon: bool) -> Vector3:
	return (tank.get_node("Body/Turret/Gun") as Node3D).global_transform * (MUZZLE if cannon else COAX)
