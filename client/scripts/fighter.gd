## Jäger mit Möwenflügeln als Flugzeugmodell (Fahrzeugart 3), aus runden Netzen statt Quadern.
## Kollision und Trefferfläche im Server: footprint_parts (level.rs), PLANE_PARTS und PLANE_EDGES (sim/vehicles.rs).
extends RefCounted

const M := preload("res://scripts/models.gd")

## Das Modell ist auf Figurengröße gebaut, aber die blockigen Figuren mit großem Kopf brauchen ein größeres Flugzeug.
const SCALE := 1.3
## Füße des Piloten im Cockpit, in Modellkoordinaten vor der Vergrößerung (Gegenstück zu SEATS in game.gd).
const PILOT_SEAT := Vector3(0, 0.9, 0.55)  # sitzend ragt die Figur 1,35 m auf: Kopf knapp unter dem Glas
## So viel tiefer wird die Figur gezeichnet, damit Helme und Hüte unter die Haube passen; der Blick des Piloten bleibt.
const PILOT_DROP := 0.1
## Haltung am Boden: Die Räder stehen 0,21 m unter dem Modellursprung, das Heck sitzt auf dem Spornrad.
const WHEEL_DROP := 0.21
const CONTACT := Vector3(0, -0.21, -0.62)
const TAIL_WHEEL_LOW := Vector2(2.7, 0.48)  # z und Unterkante des Spornrads


## Lage des Rumpfs samt Vergrößerung: `ground` 1 = steht auf den Rädern (Nase hoch), 0 = waagerecht im Flug.
static func stance(ground: float) -> Transform3D:
	var tilt := atan2(TAIL_WHEEL_LOW.y - CONTACT.y, TAIL_WHEEL_LOW.x - CONTACT.z) * ground
	var lift := Transform3D(Basis.IDENTITY, Vector3(0, WHEEL_DROP * SCALE, 0))
	var contact := CONTACT * SCALE
	var turn := Transform3D(Basis(Vector3.RIGHT, tilt), contact) * Transform3D(Basis.IDENTITY, -contact)
	return lift * turn * Transform3D(Basis.from_scale(Vector3.ONE * SCALE), Vector3.ZERO)


## Wo der Pilot sitzt, ohne die Vergrößerung auf die Figur zu übertragen.
static func pilot(hull: Transform3D, aim: float) -> Transform3D:
	return Transform3D(hull.basis.orthonormalized() * Basis(Vector3.UP, aim), hull * PILOT_SEAT)


## Augen in der Innenansicht über den Füßen des Piloten: so hoch, dass die Motorhaube unter der Schusslinie bleibt.
const VIEW_EYE := Vector3(0, 1.72, 0)
## Scheibe des Reflexvisiers vor den Augen, durch die man zielt: Mitte und halbe Größe.
const SIGHT_AT := Vector3(0, 0.02, -0.85)
const SIGHT_HALF := Vector2(0.27, 0.25)
const OFFICE_SCALE := 0.6
## Vollausschlag der Zeiger: Tempo in m/s, Höhe in m
const DIAL_SPEED := 40.0
const DIAL_HEIGHT := 160.0


## Kamera der Innenansicht, fest mit dem Rumpf verbunden und genau in Flugrichtung. `body` ist die Lage von "Body".
static func view(ride: Transform3D, body: Transform3D) -> Transform3D:
	return ride * pilot(body, 0.0) * Transform3D(Basis.IDENTITY, VIEW_EYE)


## Innenansicht an oder aus. Das Modell von außen ist für den Blick von innen zu eng: Drinnen steht ein eigenes Cockpit
## vor den Augen, und statt der Propellerblätter dreht sich nur ein durchsichtiger Schleier.
static func show_cockpit(plane: Node3D, on: bool, speed := 0.0, height := 0.0) -> void:
	var body := plane.get_node("Body") as Node3D
	var prop := body.get_node("Prop") as Node3D
	prop.visible = not on
	for hood in body.find_children("Hood*", "MeshInstance3D", true, false):
		(hood as Node3D).visible = not on
	var office := plane.get_node_or_null("Office") as Node3D
	if office == null:
		if not on:
			return
		office = _office(plane)
	office.visible = on
	# Ein Drittel der Drehzahl: ruhig genug zum Zielen, und bei drei Blättern springt es beim Überlauf des Winkels nicht.
	(office.get_node("Blur") as Node3D).rotation.z = prop.rotation.z / 3.0
	# Verkleinert auf die Augen zu: Das Bild bleibt gleich, aber der Rumpf ragt nicht durch das Brett.
	office.transform = view(Transform3D.IDENTITY, body.transform) * Transform3D(Basis.from_scale(Vector3.ONE * OFFICE_SCALE), Vector3.ZERO)
	for hand: Array in [["Speed", speed / DIAL_SPEED], ["Height", height / DIAL_HEIGHT]]:
		(office.get_node(hand[0]) as Node3D).rotation.z = lerpf(2.4, -2.4, clampf(hand[1], 0.0, 1.0))


## Cockpit in Kamerakoordinaten: Instrumentenbrett, Reflexvisier mit Glasscheibe, Rahmen der Frontscheibe, Bordwände.
static func _office(plane: Node3D) -> Node3D:
	var office := M.pivot(plane, Vector3.ZERO, "Office")
	# Instrumentenbrett mit gewölbter Blende darüber
	var rim := func(t: float) -> Vector3: return Vector3(1.15 * t, -0.42 - 0.22 * pow(absf(t), 2.5), -0.9)
	var front := SurfaceTool.new()
	front.begin(Mesh.PRIMITIVE_TRIANGLES)
	front.set_normal(Vector3.BACK)
	for n in 24:
		var a: Vector3 = rim.call(n / 12.0 - 1.0)
		var b: Vector3 = rim.call((n + 1) / 12.0 - 1.0)
		M.rod(office, a, b, 0.03, "dark")
		ball(office, 0.03, b, "dark")
		var back := Vector3(0, 0, -0.04)
		var deep := Vector3(0, -0.8, 0)
		for v: Vector3 in [a, b, b + deep, a, b + deep, a + deep]:
			front.add_vertex(v + back)
	var board := MeshInstance3D.new()
	board.mesh = front.commit()
	board.material_override = M.material("iron")
	office.add_child(board)
	# Runde Anzeigen; Tempo (links) und Höhe (rechts) leben, die kleinen sind Zierde.
	for dial: Array in [[-0.3, -0.6, 0.1, "Speed"], [0.3, -0.6, 0.1, "Height"], [0.0, -0.61, 0.09, ""], [-0.56, -0.62, 0.065, ""], [0.56, -0.62, 0.065, ""]]:
		gauge(office, Vector3(dial[0], dial[1], -0.925), dial[2], dial[3], dial[0] * 2.0)
	# Reflexvisier: Gehäuse auf dem Brett, zwei Streben, dazwischen die Scheibe
	M.box(office, Vector3(0.2, 0.13, 0.12), Vector3(0, -0.38, -0.85), "dark")
	M.cylinder(office, 0.05, 0.03, Vector3(0, -0.3, -0.85), "glass", 14)
	var low := SIGHT_AT.y - SIGHT_HALF.y
	for side: float in [-1.0, 1.0]:
		var foot := Vector3(SIGHT_HALF.x * 0.86 * side, low, SIGHT_AT.z)
		var head := Vector3(SIGHT_HALF.x * side, SIGHT_AT.y + SIGHT_HALF.y, SIGHT_AT.z)
		M.rod(office, foot, head, 0.011, "dark")
		M.rod(office, foot, Vector3(0.09 * side, -0.4, SIGHT_AT.z), 0.014, "dark")
	M.rod(office, Vector3(-SIGHT_HALF.x * 0.86, low, SIGHT_AT.z), Vector3(SIGHT_HALF.x * 0.86, low, SIGHT_AT.z), 0.009, "dark")
	sight_pane(office)
	# Frontscheibe: Bogen über dem Brett, davor zwei schräge Streben; dazwischen ist alles frei.
	var bow := func(t: float) -> Vector3: return Vector3(-cos(t) * 1.12, -0.55 + sin(t) * 1.2, -0.8)
	for n in 24:
		M.rod(office, bow.call(PI * n / 24.0), bow.call(PI * (n + 1) / 24.0), 0.028, "dark")
		ball(office, 0.028, bow.call(PI * (n + 1) / 24.0), "dark")
	for side: float in [-1.0, 1.0]:
		M.rod(office, Vector3(0.74 * side, -0.48, -0.9), bow.call(PI / 2.0 + side * 0.46), 0.016, "dark")
		M.box(office, Vector3(0.06, 0.5, 1.2), Vector3(1.05 * side, -0.85, -0.4), "interior")  # Bordwand
	_cowl(office)
	haze(office, "Blur", BLUR_AT, BLUR_RADIUS, 3)
	M.bake(office, ["Speed", "Height", "Cowl", "Blur"])
	for m: MeshInstance3D in office.find_children("*", "MeshInstance3D", true, false):
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return office


## Scheibe des Reflexvisiers; das Leuchtbild darauf zeichnet hud.gd.
static func sight_pane(parent: Node3D) -> void:
	var pane := MeshInstance3D.new()
	pane.name = "Pane"
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corner := func(x: float, y: float) -> Vector3: return SIGHT_AT + Vector3(SIGHT_HALF.x * x * (1.0 if y > 0.0 else 0.86), SIGHT_HALF.y * y, 0)
	for v: Vector3 in [corner.call(-1, -1), corner.call(-1, 1), corner.call(1, 1), corner.call(-1, -1), corner.call(1, 1), corner.call(1, -1)]:
		st.add_vertex(v)
	pane.mesh = st.commit()
	var tint := StandardMaterial3D.new()
	tint.albedo_color = Color(0.55, 0.85, 0.75, 0.1)
	tint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tint.cull_mode = BaseMaterial3D.CULL_DISABLED
	pane.material_override = tint
	parent.add_child(pane)


## Runde Anzeige, zum Betrachter (+z) gewandt. Der Zeiger heißt `hand_name`; ohne Namen steht er fest auf `rest`.
static func gauge(parent: Node3D, at: Vector3, r: float, hand_name := "", rest := 0.0) -> void:
	disc(parent, r + 0.012, 0.012, at, "steel").rotation.x = PI / 2.0
	disc(parent, r, 0.016, at, "dark").rotation.x = PI / 2.0
	for n in 9:
		var a := lerpf(2.4, -2.4, n / 8.0)
		var mark := M.box(parent, Vector3(0.006, r * 0.22, 0.004), at + Vector3(-sin(a), cos(a), 0) * r * 0.82 + Vector3(0, 0, 0.01), "white")
		mark.rotation.z = a
	var hand := M.pivot(parent, at + Vector3(0, 0, 0.014), hand_name if hand_name != "" else "Dial")
	M.box(hand, Vector3(0.01, r * 0.75, 0.004), Vector3(0, r * 0.32, 0), "brass")
	hand.rotation.z = 0.0 if hand_name != "" else rest


## Motorhaube für den Blick von innen: beginnt so breit wie das Instrumentenbrett zwischen den Streben und läuft nach vorn
## über die Schnauze des Modells. Oben bleibt sie so flach, dass die Schusslinie frei ist.
static func _cowl(office: Node3D) -> void:
	const RINGS := 14
	const FIELDS := 28
	var at := func(ring: int, field: int) -> Vector3:
		var t := float(ring) / RINGS
		var u := 2.0 * field / FIELDS - 1.0
		u = signf(u) * (1.0 - pow(1.0 - absf(u), 1.6))  # an den Seiten dichter
		var p := lerpf(6.0, 2.2, t)
		var drop := lerpf(0.5, 1.6, t) * (1.0 - pow(maxf(0.0, 1.0 - pow(absf(u), p)), 1.0 / p))
		return Vector3(lerpf(1.0, 1.95, t) * u, lerpf(-0.455, -1.1, t) - drop, lerpf(-0.97, -6.95, t))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring in RINGS:
		for field in FIELDS:
			var a: Vector3 = at.call(ring, field)
			var b: Vector3 = at.call(ring, field + 1)
			var c: Vector3 = at.call(ring + 1, field + 1)
			var d: Vector3 = at.call(ring + 1, field)
			for v: Vector3 in [a, d, c, a, c, b]:
				st.add_vertex(v)
	st.index()
	st.generate_normals()
	var skin := MeshInstance3D.new()
	skin.mesh = st.commit()
	# Wer selbst fliegt, sieht sein Flugzeug immer in der eigenen Farbe (plane_livery in game.gd).
	var paint := M.material("ally").duplicate() as StandardMaterial3D
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	skin.material_override = paint
	M.pivot(office, Vector3.ZERO, "Cowl").add_child(skin)


## Drehender Propeller oder Rotor von innen: eine fast klare Scheibe mit einer weichen Schliere je Blatt und einem Hauch Gelb
## von den Blattspitzen. Beim Jäger größer als das Modell, damit ihr Rand nicht am Fadenkreuz liegt.
const BLUR_AT := Vector3(0, -2.4, -7.2)
const BLUR_RADIUS := 5.0
const BLUR_ALPHA := Vector2(0.03, 0.13)  # zwischen und in den Schlieren


static func haze(office: Node3D, node_name: String, at: Vector3, radius: float, blades: int) -> void:
	const FIELDS := 72
	# Radius und Stärke; der Rand läuft weich aus
	var rings: Array[Vector2] = [Vector2(0.12, 0.0), Vector2(0.3, 1.0), Vector2(0.86, 1.0), Vector2(0.93, 0.9), Vector2(1.0, 0.0)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var add := func(ring: int, field: int) -> void:
		var a := TAU * field / FIELDS
		var smear := pow(0.5 + 0.5 * cos(blades * a), 3.0)
		var tint := Color(0.75, 0.6, 0.2) if ring == 3 else Color(0.08, 0.08, 0.1)
		tint.a = lerpf(BLUR_ALPHA.x, BLUR_ALPHA.y, smear) * rings[ring].y
		st.set_color(tint)
		st.add_vertex(Vector3(cos(a), sin(a), 0) * rings[ring].x * radius)
	for ring in rings.size() - 1:
		for field in FIELDS:
			for v: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				add.call(ring + v.x, field + v.y)
	var veil := MeshInstance3D.new()
	veil.name = "Haze"
	veil.mesh = st.commit()
	var look := StandardMaterial3D.new()
	look.vertex_color_use_as_albedo = true
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.cull_mode = BaseMaterial3D.CULL_DISABLED
	veil.material_override = look
	M.pivot(office, at, node_name).add_child(veil)


## Verjüngtes Rundteil entlang z: vorn Radius `front`, hinten `back`.
static func taper(parent: Node3D, front: float, back: float, z0: float, z1: float, y: float, color: String, sides := 16) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = back
	mesh.bottom_radius = front
	mesh.height = z1 - z0
	mesh.radial_segments = sides
	mesh.rings = 1
	var mi := M._instance(parent, mesh, Vector3(0, y, (z0 + z1) / 2.0), color, false)
	mi.rotation.x = PI / 2.0
	return mi


## Flache runde Scheibe (Flügelspitze, Abzeichen), Achse nach oben.
static func disc(parent: Node3D, radius: float, thick: float, at: Vector3, color: String) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = thick
	mesh.radial_segments = 20
	mesh.rings = 0
	return M._instance(parent, mesh, at, color, false)


static func ball(parent: Node3D, radius: float, at: Vector3, color: String) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 16
	mesh.rings = 8
	return M._instance(parent, mesh, at, color, false)


## Höhe der Möwenflügel über der Spannweite x (0 = Rumpfmitte): fließend nach unten zum Knick, dann wieder hoch.
static func gull_y(x: float) -> float:
	var knick := 1.55
	if x < knick:
		var t := x / knick
		return lerpf(1.05, 0.72, t * t * (3.0 - 2.0 * t))
	var u := (x - knick) / (3.95 - knick)
	return 0.72 + 0.34 * sin(u * PI / 2.0)


const WING_TIP := 3.95
const WING_TOP: Array[Vector2] = [Vector2(0, 0), Vector2(0.06, 0.55), Vector2(0.25, 0.62), Vector2(0.6, 0.4), Vector2(1, 0.04)]


## Sehne, Vorderkante (z) und Dicke der Tragfläche an der Spannweite x.
static func wing_at(x: float) -> Vector3:
	var f := (x - 0.3) / (WING_TIP - 0.3)
	var chord := lerpf(1.85, 1.3, f)
	if x > 2.8:
		var e := (x - 2.8) / (WING_TIP - 2.8)
		chord *= sqrt(maxf(0.0, 1.0 - e * e))
	chord = maxf(chord, 0.04)
	return Vector3(chord, -0.4 - 0.3 * chord, lerpf(0.3, 0.12, f))


## Höhe der Flügeloberseite über (x, z).
static func wing_top(x: float, z: float) -> float:
	var w := wing_at(absf(x))
	var u := clampf((z - w.y) / w.x, 0.0, 1.0)
	for i in WING_TOP.size() - 1:
		var a := WING_TOP[i]
		var b := WING_TOP[i + 1]
		if u <= b.x:
			return gull_y(absf(x)) + lerpf(a.y, b.y, (u - a.x) / (b.x - a.x)) * w.z
	return gull_y(absf(x))


## Abzeichen als dünne Folie auf der Flügeloberseite: Ring in Weiß, Mitte in Teamfarbe.
## Gegner: rote Raute auf weißem Flügel (bewusst kein Kreuz und kein Kreis, also kein echtes Zeichen).
static func roundel(parent: Node3D, center: Vector2, enemy := false) -> void:
	var layers: Array = [[0.36, "mark", 0.006, 4]] if enemy else [[0.3, "white", 0.006, 24], [0.13, "ally", 0.009, 24]]
	for layer: Array in layers:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var r: float = layer[0]
		var lift: float = layer[2]
		var mid := Vector3(center.x, wing_top(center.x, center.y) + lift, center.y)
		var n: int = layer[3]
		for i in n:
			var a := TAU * i / n
			var b := TAU * (i + 1) / n
			var pa := Vector2(center.x + cos(a) * r, center.y + sin(a) * r)
			var pb := Vector2(center.x + cos(b) * r, center.y + sin(b) * r)
			st.set_normal(Vector3.UP)
			st.add_vertex(mid)
			st.add_vertex(Vector3(pa.x, wing_top(pa.x, pa.y) + lift, pa.y))
			st.add_vertex(Vector3(pb.x, wing_top(pb.x, pb.y) + lift, pb.y))
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = M.material(layer[1])
		parent.add_child(mi)


## Leitwerksfläche als ein Netz mit elliptischem Umriss und symmetrischem Profil.
## Waagerecht: Spannweite entlang x (beide Seiten). Senkrecht: Höhe entlang y (nur nach oben).
static func tail_surface(parent: Node3D, half: float, root: float, thick: float, at: Vector3, vertical: bool, color: String) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var profile: Array[Vector2] = [Vector2(0, 0), Vector2(0.15, 0.5), Vector2(0.45, 0.45), Vector2(1, 0.02),
		Vector2(1, -0.02), Vector2(0.45, -0.45), Vector2(0.15, -0.5)]
	var steps := 16
	var sides: Array = [1.0] if vertical else [-1.0, 1.0]
	for side: float in sides:
		var rings: Array = []
		for i in steps + 1:
			var f := sin(float(i) / steps * PI / 2.0)  # zur Spitze dichter
			var chord := maxf(root * sqrt(maxf(0.0, 1.0 - f * f)), 0.03)
			# hinten gerade Kante, vorn elliptisch gepfeilt
			var lead := root * 0.75 - chord
			var ring: Array[Vector3] = []
			# Dicke schrumpft mit der Sehne und ist an der Spitze null: Die Spitze ist geschlossen.
			var taper_thick := thick * (1.0 - 0.6 * f) * minf(1.0, chord / (root * 0.6))
			if i == steps:
				taper_thick = 0.0
			for q in profile:
				var across := q.y * taper_thick
				var p := Vector3(across, f * half, lead + q.x * chord) if vertical else Vector3(f * half * side, across, lead + q.x * chord)
				ring.append(at + p - Vector3(0, 0, root * 0.75))
			rings.append(ring)
		for i in steps:
			for j in profile.size():
				var a: Vector3 = rings[i][j]
				var b: Vector3 = rings[i][(j + 1) % profile.size()]
				var c: Vector3 = rings[i + 1][(j + 1) % profile.size()]
				var d: Vector3 = rings[i + 1][j]
				var flip := side > 0.0 if not vertical else false  # Vorderseite nach außen
				var tri := [a, c, b, a, d, c] if flip else [a, b, c, a, c, d]
				for v: Vector3 in tri:
					st.add_vertex(v)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = M.material(color)
	parent.add_child(mi)
	return mi


## Rumpfquerschnitt an z: Radius und Höhe der Mitte (vorn Motorhaube, hinten spitz).
static func hull_at(z: float) -> Vector2:
	var keys: Array[Vector3] = [Vector3(-2.65, 0.6, 1.1), Vector3(-1.85, 0.66, 1.1), Vector3(0.3, 0.58, 1.12), Vector3(2.92, 0.14, 1.18)]
	for i in keys.size() - 1:
		var a := keys[i]
		var b := keys[i + 1]
		if z <= b.x:
			var t := clampf((z - a.x) / (b.x - a.x), 0.0, 1.0)
			return Vector2(lerpf(a.y, b.y, t), lerpf(a.z, b.z, t))
	return Vector2(keys[-1].y, keys[-1].z)


const COCKPIT := Vector2(-0.15, 1.05)  # Öffnung längs (z von, bis)
const COCKPIT_HALF := 0.3  # halbe Breite der Öffnung


## Querschnitte des Rumpfs entlang z; Rumpfhaut und Cockpitwanne nutzen dieselben, damit ihre Kanten übereinander liegen.
static func stations() -> Array[float]:
	var zs: Array[float] = []
	var z := -2.65
	while z < 2.92:
		zs.append(z)
		z += 0.15
	zs.append(2.92)
	for c: float in [COCKPIT.x, COCKPIT.y]:  # Kanten der Öffnung genau treffen
		if not zs.has(c):
			zs.append(c)
	zs.sort()
	return zs


const AROUND := 28


## Felder rundum je Seite der Rumpfoberkante, die zur Cockpitöffnung gehören.
const OPENING_FIELDS := 2


## Ist das Feld k (rundum, 0 = ab der Oberkante nach rechts) zwischen z0 und z1 Teil der Cockpitöffnung?
## Fester Winkel statt fester Breite: Sonst würde die Öffnung hinten, wo der Rumpf schmaler wird, tiefer in die Seite geschnitten.
static func opening(z0: float, z1: float, k: int) -> bool:
	var mid := (z0 + z1) / 2.0
	if mid <= COCKPIT.x or mid >= COCKPIT.y:
		return false
	var field := posmod(k, AROUND)
	return field < OPENING_FIELDS or field >= AROUND - OPENING_FIELDS


## Rumpf als ein Netz mit der Cockpitöffnung oben unter der Haube.
static func fuselage(parent: Node3D, color: String) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var around := AROUND
	var zs := stations()
	var ring := func(zz: float, k: int) -> Vector3:
		var h := hull_at(zz)
		var a := TAU * k / around
		return Vector3(sin(a) * h.x, h.y + cos(a) * h.x, zz)
	for i in zs.size() - 1:
		for k in around:
			var a0: Vector3 = ring.call(zs[i], k)
			var a1: Vector3 = ring.call(zs[i], k + 1)
			if opening(zs[i], zs[i + 1], k):
				continue  # hier ist das Cockpit offen
			var b0: Vector3 = ring.call(zs[i + 1], k)
			var b1: Vector3 = ring.call(zs[i + 1], k + 1)
			for v: Vector3 in [a0, a1, b1, a0, b1, b0]:
				st.add_vertex(v)
	# Stirn- und Heckdeckel
	for end: float in [zs[0], zs[-1]]:
		var h := hull_at(end)
		for k in around:
			var p0: Vector3 = ring.call(end, k)
			var p1: Vector3 = ring.call(end, k + 1)
			var c := Vector3(0, h.y, end)
			for v: Vector3 in ([c, p1, p0] if end < 0 else [c, p0, p1]):  # Deckel zeigen nach außen
				st.add_vertex(v)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	# Beidseitig: Durch die Cockpitöffnung sieht man sonst über den Wannenrand hinweg durch die Haut nach draußen.
	var skin := M.material(color).duplicate() as StandardMaterial3D
	skin.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = skin
	parent.add_child(mi)
	return mi


## Cockpitwanne unter der Öffnung: Boden, Seitenwände, Instrumentenbrett, Rückwand, Sitz, Knüppel, Rand.
static func cockpit(parent: Node3D) -> void:
	var floor_y := 1.18
	var top := 1.54  # unter der Haut, damit die Wanne nirgends heraussteht
	var length := COCKPIT.y - COCKPIT.x
	var mid := (COCKPIT.x + COCKPIT.y) / 2.0
	# Wanne als Innenhaut: dieselbe Röhre wie der Rumpf, nur 4 cm enger, von innen sichtbar.
	# So folgt sie überall der Rumpfform und kann nirgends heraus stehen.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var around := AROUND
	var inner := func(zz: float, k: int) -> Vector3:
		var h := hull_at(zz)
		var a := TAU * k / around
		return Vector3(sin(a) * (h.x - 0.01), h.y + cos(a) * (h.x - 0.01), zz)
	var zs: Array[float] = []
	for z: float in stations():
		if z >= COCKPIT.x - 0.001 and z <= COCKPIT.y + 0.001:
			zs.append(z)
	for i in zs.size() - 1:
		var z0 := zs[i]
		var z1 := zs[i + 1]
		for k in around:
			var a0: Vector3 = inner.call(z0, k)
			var a1: Vector3 = inner.call(z0, k + 1)
			var b0: Vector3 = inner.call(z1, k)
			var b1: Vector3 = inner.call(z1, k + 1)
			# Oben genau dort offen, wo die Rumpfhaut offen ist (gleiche Regel wie in fuselage()), 1 cm darunter:
			# Die Wanne schließt den hohlen Rumpf an der Kante der Öffnung ab.
			if opening(z0, z1, k):
				continue
			for v: Vector3 in [a0, b1, a1, a0, b0, b1]:  # nach innen gewandt
				st.add_vertex(v)
	for end: float in [COCKPIT.x, COCKPIT.y]:  # Stirnwand vorn, Rückwand hinten
		var c := Vector3(0, hull_at(end).y, end)
		for k in around:
			var p0: Vector3 = inner.call(end, k)
			var p1: Vector3 = inner.call(end, k + 1)
			for v: Vector3 in ([c, p0, p1] if end < 0 else [c, p1, p0]):
				st.add_vertex(v)
	st.generate_normals()
	var tub := MeshInstance3D.new()
	tub.mesh = st.commit()
	# Beidseitig: Zwischen dem Rand der Öffnung in der Rumpfhaut und der 4 cm tieferen Wanne bliebe sonst
	# ein schmaler Spalt, durch den man bei flachem Blick durch den Rumpf sieht.
	var inside := M.material("interior").duplicate() as StandardMaterial3D
	inside.cull_mode = BaseMaterial3D.CULL_DISABLED
	tub.material_override = inside
	parent.add_child(tub)
	M.box(parent, Vector3(0.6, 0.04, length), Vector3(0, floor_y, mid), "interior")
	# Instrumentenbrett mit Anzeigen und Haube darüber
	M.box(parent, Vector3(COCKPIT_HALF * 2.0, 0.32, 0.04), Vector3(0, top - 0.2, COCKPIT.x), "dark")
	for i in 5:
		var at := Vector3(-0.2 + i * 0.1, top - 0.16 - (i % 2) * 0.1, COCKPIT.x + 0.025)
		var dial := disc(parent, 0.035, 0.01, at, "white")
		dial.rotation.x = PI / 2.0
	# Sitz mit Lehne, Steuerknüppel
	M.box(parent, Vector3(0.36, 0.08, 0.36), Vector3(0, floor_y + 0.25, 0.7), "canvas")
	M.box(parent, Vector3(0.3, 0.4, 0.06), Vector3(0, floor_y + 0.27, 0.88), "dark")  # Lehne bleibt unter der Haube
	M.rod(parent, Vector3(0, floor_y, 0.3), Vector3(0, floor_y + 0.32, 0.25), 0.015, "dark")
	ball(parent, 0.03, Vector3(0, floor_y + 0.33, 0.25), "dark")


## Beide Tragflächen als ein Netz: gewölbtes Profil, Knick als Kurve, elliptisch auslaufende Spitzen.
static func gull_wings(parent: Node3D, color: String) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	# Profil: u entlang der Sehne (0 vorn, 1 hinten), Dicke oben und unten
	var profile: Array[Vector2] = [Vector2(0, 0), Vector2(0.06, 0.55), Vector2(0.25, 0.62), Vector2(0.6, 0.4), Vector2(1, 0.04),
		Vector2(1, -0.02), Vector2(0.6, -0.2), Vector2(0.25, -0.32), Vector2(0.06, -0.3)]
	var stations := 28
	var tip := 3.95
	for side: float in [-1.0, 1.0]:
		var rings: Array = []
		for i in stations + 1:
			var f := float(i) / stations
			var x := 0.3 + (tip - 0.3) * (1.0 - pow(1.0 - f, 1.6))  # zur Spitze dichter
			var w := wing_at(x)
			var chord := w.x
			# Zur Spitze wird das Profil mit der Sehne dünner und endet in einer Kante: Die Spitze ist geschlossen.
			var thick := w.z * minf(1.0, chord / 0.7)
			if i == stations:
				thick = 0.0
			var lead := w.y
			var ring: Array[Vector3] = []
			for q in profile:
				ring.append(Vector3(x * side, gull_y(x) + q.y * thick, lead + q.x * chord))
			rings.append(ring)
		for i in stations:
			for j in profile.size():
				var a: Vector3 = rings[i][j]
				var b: Vector3 = rings[i][(j + 1) % profile.size()]
				var c: Vector3 = rings[i + 1][(j + 1) % profile.size()]
				var d: Vector3 = rings[i + 1][j]
				var tri := [a, c, b, a, d, c] if side > 0 else [a, b, c, a, c, d]  # Vorderseite nach außen
				for v: Vector3 in tri:
					st.add_vertex(v)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = M.material(color)
	parent.add_child(mi)
	return mi


## Einmotoriger Jäger mit Möwenflügeln; Ursprung am Boden unter der Flügelmitte, Nase nach -z.
## Die Teile hängen an "Body", der Propeller an "Body/Prop" wie beim Doppeldecker.
## `livery`: "ally" blau mit Kokarden, "enemy" weiß mit roten Rauten, "neutral" olivgrau ohne Abzeichen.
static func build(livery := "ally") -> Node3D:
	var enemy := livery == "enemy"
	var neutral := livery == "neutral"
	var paint: String = {"ally": "ally", "enemy": "white"}.get(livery, "olive")
	var root := Node3D.new()
	var body := M.pivot(root, Vector3.ZERO, "Body")
	# Rumpf: runde Motorhaube, dann schlanker werdend bis zum Heck
	fuselage(body, paint)
	cockpit(body)
	taper(body, 0.5, 0.5, -2.68, -2.62, 1.1, "dark")  # Kühlring
	for n in 8:  # Auspuffstutzen rundum hinter der Haube
		var a := TAU * n / 8.0
		if sin(a) < 0.3:
			taper(body, 0.05, 0.05, -1.8, -1.55, 0.0, "dark", 6).position = Vector3(cos(a) * 0.6, 1.1 + sin(a) * 0.6, -1.7)
	# Kanzel: runde Glashaube mit Rahmen, dahinter der Rücken
	# Die Spielfigur erscheint erst beim Einsteigen (game.gd, Sitz des Flugzeugs).
	# Durchsichtige Haube, die Rahmen liegen als Ringe auf ihrer Wölbung
	# Haube reicht vorn bis über das Instrumentenbrett, damit sie die ganze Wanne überdeckt
	var hood_z := 0.35
	var hood_len := 2.7
	var hood := ball(body, 0.36, Vector3(0, 1.58, hood_z), "pane")
	hood.name = "Hood"
	hood.scale = Vector3(1, 0.95, hood_len)
	for dz: float in [-0.45, -0.05, 0.4]:
		var r := 0.36 * sqrt(1.0 - pow(dz / (0.36 * hood_len), 2.0))
		# Nur der Bogen über dem Rumpf: Ein ganzer Ring läge mit der unteren Hälfte im Cockpit und im Rumpf.
		# Nach hinten wird der Rumpf schmaler und niedriger: Der Bogen läuft beidseits genau bis auf die Rumpfhaut
		# (Abstand zur Rumpfachse = Rumpfradius) und steht dort auf einem kleinen Fuß. Tiefer im Rumpf wäre sein Ende
		# im Cockpit zu sehen, kürzer hinge es in der Luft.
		var z := hood_z + dz
		var h := hull_at(z)
		var point := func(t: float) -> Vector3: return Vector3(r * cos(t), 1.58 + 0.95 * r * sin(t), z)
		# Von unten her der erste Winkel, an dem der Bogen aus der Haut tritt (beim vorderen liegt er über der Waagerechten).
		var start := -PI / 2.0
		while start < PI / 2.0:
			var p: Vector3 = point.call(start)
			if Vector2(p.x, p.y - h.y).length() >= h.x:
				break
			start += 0.005
		var arc := 14
		for n in arc:
			var t0 := lerpf(start, PI - start, float(n) / arc)
			var t1 := lerpf(start, PI - start, float(n + 1) / arc)
			M.rod(body, point.call(t0), point.call(t1), 0.014, "dark")
		for t: float in [start, PI - start]:
			var foot: Vector3 = point.call(t)
			var mount := ball(body, 0.03, foot, "dark")
			# flach an die Haut gelegt: Achse vom Rumpfmittelpunkt nach außen
			mount.quaternion = Quaternion(Vector3.UP, Vector3(foot.x, foot.y - h.y, 0).normalized())
			mount.scale = Vector3(1.0, 0.45, 1.0)

	# Rücken hinter der Haube: beginnt unter dem Glas und läuft flach zum Leitwerk aus
	taper(body, 0.3, 0.1, COCKPIT.y + 0.01, 2.45, 1.5, paint, 14)  # 1 cm hinter der Rückwand, sonst flimmern beide Flächen
	# Möwenflügel: inneres Stück nach unten geknickt, äußeres wieder hoch
	gull_wings(body, paint)
	for side: float in [-1.0, 1.0]:
		var knick := Vector3(1.55 * side, gull_y(1.55), -0.4)
		# Abzeichen mittig auf dem Außenflügel: halbe Strecke zwischen Knick und Spitze, halbe Sehne
		var mark_x := (1.55 + WING_TIP) / 2.0
		var mark := wing_at(mark_x)
		if not neutral:
			roundel(body, Vector2(mark_x * side, mark.y + mark.x / 2.0), enemy)
		# Bordwaffen in der Vorderkante
		taper(body, 0.04, 0.04, -1.4, -0.9, 0.0, "dark", 6).position = Vector3(2.1 * side, gull_y(2.1), -1.05)
		# Fahrwerk unter dem Knick: Federbein, Abdeckung, senkrechtes Rad mit Nabe
		# Unterseite des Flügels liegt am Knick bei etwa 0,64 m: Rad und Klappe bleiben darunter.
		# Federbein, Klappe und Strebe reichen bis in den Flügel hinein (bis zur Profilmitte), damit nichts frei hängt.
		var foot := Vector3(knick.x + 0.08 * side, 0.06, -0.62)
		M.rod(body, Vector3(knick.x, gull_y(1.55), -0.45), foot, 0.05, "steel")
		var door_x := knick.x - 0.1 * side
		var door_top := gull_y(absf(door_x))
		M.box(body, Vector3(0.04, door_top - 0.12, 0.42), Vector3(door_x, (door_top + 0.12) / 2.0, -0.55), paint)
		M.rod(body, Vector3(knick.x - 0.05 * side, gull_y(1.5), -0.3), foot + Vector3(0, 0.15, 0.05), 0.025, "steel")  # Strebe
		var tyre := M.cylinder(body, 0.27, 0.14, foot + Vector3(0.1 * side, 0, 0), "dark", 16)
		tyre.rotation.z = PI / 2.0
		M.cylinder(body, 0.1, 0.16, foot + Vector3(0.1 * side, 0, 0), "steel", 10).rotation.z = PI / 2.0
	# Leitwerk: breites, elliptisches Höhenleitwerk und schlanke Flosse, die in den Rücken übergeht
	tail_surface(body, 1.5, 0.95, 0.1, Vector3(0, 1.2, 2.95), false, paint)
	tail_surface(body, 1.05, 1.1, 0.12, Vector3(0, 1.25, 3.0), true, paint)
	# Rückenkamm vor der Flosse: Länge entlang z bleibt, nur die Höhe (lokale z-Achse nach der Drehung) wird gestreckt
	var fillet := taper(body, 0.04, 0.04, 1.9, 2.5, 1.38, paint, 6)
	fillet.scale = Vector3(1, 1, 3.0)
	# Seitenruder in Teamfarbe: dünne Flächen beidseits der Flosse
	for side: float in [-1.0, 1.0]:
		M.box(body, Vector3(0.01, 0.55, 0.28), Vector3(0.035 * side, 1.7, 2.82), "mark" if enemy else paint if neutral else "enemy")
	# Spornrad: Federbein aus dem Rumpfboden, Gabel, Rad quer zur Flugrichtung
	# kurzes Federbein: Das Rad hängt gut eine Radbreite unter dem Rumpfboden (dort etwa 0,9 m hoch)
	var tail_wheel := Vector3(0, 0.62, 2.7)
	# Federbein beginnt in der Rumpfmitte, damit es sichtbar aus dem Rumpfboden kommt
	M.rod(body, Vector3(0, hull_at(2.55).y, 2.55), tail_wheel + Vector3(0, 0.12, -0.03), 0.035, "steel")
	for side: float in [-1.0, 1.0]:
		M.box(body, Vector3(0.02, 0.2, 0.08), tail_wheel + Vector3(0.06 * side, 0.08, 0), "steel")
	var tw := M.cylinder(body, 0.14, 0.07, tail_wheel, "dark", 14)
	tw.rotation.z = PI / 2.0
	M.cylinder(body, 0.05, 0.09, tail_wheel, "steel", 8).rotation.z = PI / 2.0
	# Dreiblattpropeller mit spitzem Spinner
	var prop := M.pivot(body, Vector3(0, 1.1, -2.75), "Prop")
	var spinner := taper(prop, 0.02, 0.22, -0.45, 0.0, 0.0, "mark" if enemy else "steel", 12)
	spinner.position.z = -0.2
	for n in 3:
		var arm := Node3D.new()
		prop.add_child(arm)
		arm.rotation.z = TAU * n / 3.0
		var blade := ball(arm, 0.5, Vector3(0, 0.75, 0), "dark")
		blade.scale = Vector3(0.24, 1.4, 0.06)
		var tip := ball(arm, 0.5, Vector3(0, 1.33, 0), "brass")
		tip.scale = Vector3(0.2, 0.3, 0.065)
	M.bake(body, ["Prop"], true)
	body.transform = stance(1.0)
	return root
