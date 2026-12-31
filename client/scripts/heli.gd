## Hubschrauber (Fahrzeugart 2) mit runder Kabine, Glasnase und offenen Türen; Ursprung am Boden, vorn ist -z.
## Maße im Skript vor der Vergrößerung. Kollision und Treffer im Server: footprint_parts (level.rs),
## spec, hull_parts und seat_offset (sim/vehicles.rs); Plätze im Client: SEATS (game.gd).
extends RefCounted

const M := preload("res://scripts/models.gd")
const Shape := preload("res://scripts/tank.gd")
const Surfaces := preload("res://scripts/surfaces.gd")
const Fighter := preload("res://scripts/fighter.gd")

## Etwas kleiner als Panzer und Jäger (1,3), die Besatzung passt trotzdem hinein.
const SCALE := 1.15

const ROTOR := Vector3(0, 3.0, -0.1)
const TAIL := Vector3(0.17, 2.7, 5.12)
const FLOOR := 0.58
const MUZZLE := Vector3(0, 0.3, -3.2)  # Bug-MG

## Glasnase: [z, halbe Breite, breiteste Stelle, oben, unten]. Oben gewölbt, darunter gerade bis in den Rumpf.
const GLASS := [[-2.71, 0.26, 0.74, 0.8, 0.6], [-2.66, 0.4, 0.93, 1.0, 0.55], [-2.5, 0.62, 1.09, 1.32, 0.52], [-2.2, 0.8, 1.26, 1.66, 0.5],
	[-1.85, 0.89, 1.38, 1.9, 0.5], [-1.5, 0.92, 1.45, 2.04, 0.5], [-1.33, 0.925, 1.47, 2.08, 0.5]]


static func build() -> Node3D:
	var root := Node3D.new()
	var body := M.pivot(root, Vector3.ZERO, "Body")
	_cabin(body)
	_boom(body)
	_skids(body)
	var rotor := M.pivot(body, ROTOR, "Rotor")
	M.cylinder(rotor, 0.13, 0.16, Vector3.ZERO, "iron", 14)
	for i in 4:
		var arm := M.pivot(rotor, Vector3.ZERO)
		arm.rotation.y = TAU * i / 4.0
		M.box(arm, Vector3(0.12, 0.07, 0.55), Vector3(0, 0, -0.35), "iron")
		var blade := M.box(arm, Vector3(0.28, 0.035, 3.3), Vector3(0, 0, -2.25), "dark")
		blade.rotation.z = 0.07
		var tip := M.box(arm, Vector3(0.28, 0.037, 0.16), Vector3(0, 0, -3.92), "yellow")
		tip.rotation.z = 0.07
	var tail := M.pivot(body, TAIL, "TailRotor")
	M.cylinder(tail, 0.07, 0.14, Vector3.ZERO, "iron", 10).rotation.z = PI / 2.0
	for side: float in [-1.0, 1.0]:
		M.box(tail, Vector3(0.03, 0.62, 0.13), Vector3(0.03, 0.38 * side, 0), "dark")
		M.box(tail, Vector3(0.032, 0.08, 0.13), Vector3(0.03, 0.72 * side, 0), "yellow")
	M.bake(body, ["Rotor", "TailRotor"], true)
	M.bake(rotor, [], true)
	M.bake(tail, [], true)
	for part: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		part.material_override = Surfaces.fine()
	_glass(body)
	body.scale = Vector3.ONE * SCALE
	return root


## Vollausschlag der Zeiger: Tempo in m/s, Höhe in m
const DIAL_SPEED := 25.0
const DIAL_HEIGHT := 60.0


## Innenansicht an oder aus. Drinnen steht statt des Modells eine offene Glaskanzel um die Augen: Der Pilot zielt meist schräg
## nach unten, deshalb liegt von der Dachkante bis zum Boden nichts in der Mitte.
static func show_cockpit(ride: Node3D, on: bool, speed := 0.0, height := 0.0) -> void:
	var body := ride.get_node("Body") as Node3D
	body.visible = not on
	var office := ride.get_node_or_null("Office") as Node3D
	if office == null:
		if not on:
			return
		office = _office(ride)
	office.visible = on
	# Ein Viertel der Drehzahl: Bei vier Blättern springt es beim Überlauf des Winkels nicht.
	(office.get_node("Blur/Haze") as Node3D).rotation.z = (body.get_node("Rotor") as Node3D).rotation.y / 4.0
	for hand: Array in [["PanelL/Speed", speed / DIAL_SPEED], ["PanelR/Height", height / DIAL_HEIGHT]]:
		(office.get_node(hand[0]) as Node3D).rotation.z = lerpf(2.4, -2.4, clampf(hand[1], 0.0, 1.0))


## Wer selbst fliegt, sieht seinen Rotor nur als Schleier: Sonst drehen sich die Blätter bei nahen Zielen vor dem Fadenkreuz.
static func soften_rotor(ride: Node3D, on: bool) -> void:
	var body := ride.get_node("Body") as Node3D
	var rotor := body.get_node("Rotor") as Node3D
	rotor.visible = not on
	if body.has_node("Disc"):
		(body.get_node("Disc") as Node3D).visible = on
	elif on:
		Fighter.haze(body, "Disc", ROTOR, 4.0, 4)
		(body.get_node("Disc") as Node3D).rotation.x = -PI / 2.0
	if on:
		(body.get_node("Disc/Haze") as Node3D).rotation.z = rotor.rotation.y / 4.0


## Kanzel um die Augen, das Visier davor in Blickrichtung. `eye` ist die Kamera.
static func aim_cockpit(ride: Node3D, eye: Transform3D) -> void:
	var office := ride.get_node_or_null("Office") as Node3D
	if office == null:
		return
	var local := ride.transform.affine_inverse() * eye
	office.position = local.origin
	(office.get_node("Sight") as Node3D).basis = local.basis


## Kanzel mit den Augen im Ursprung: Längsspanten links und rechts der Mitte, Seitenpulte, Bordwände, Dach und Visier am Schwenkarm.
static func _office(ride: Node3D) -> Node3D:
	var office := M.pivot(ride, Vector3.ZERO, "Office")
	# Längsspant von der Dachkante um die Nase bis unter den Sitz: Höhe und z
	var rib: Array[Vector2] = [Vector2(0.68, -0.75), Vector2(0.5, -1.3), Vector2(0.12, -1.68), Vector2(-0.35, -1.86), Vector2(-0.8, -1.78), Vector2(-1.12, -1.45), Vector2(-1.25, -0.9), Vector2(-1.25, 0.6)]
	var at := func(n: int, side: float, outer: bool) -> Vector3:
		return Vector3((1.04 if outer else 0.5) * side, rib[n].x, rib[n].y * (0.7 if outer and n < 7 else 1.0))
	for side: float in [-1.0, 1.0]:
		for outer: bool in [false, true]:
			for n in rib.size() - 1:
				M.rod(office, at.call(n, side, outer), at.call(n + 1, side, outer), 0.03 if outer else 0.02, "dark")
				Fighter.ball(office, 0.03 if outer else 0.02, at.call(n + 1, side, outer), "dark")
		for n: int in [0, 4, 6]:
			M.rod(office, at.call(n, side, false), at.call(n, side, true), 0.02, "dark")
		M.box(office, Vector3(0.05, 0.7, 1.5), Vector3(1.06 * side, -0.95, 0.15), "interior")  # Bordwand
		M.box(office, Vector3(0.54, 0.04, 1.5), Vector3(0.79 * side, -1.27, 0.0), "interior")  # Boden neben der Bodenscheibe
		M.box(office, Vector3(0.56, 0.06, 1.5), Vector3(0.78 * side, 0.72, 0.2), "interior")  # Dach, in der Mitte verglast
		M.rod(office, Vector3(0.5 * side, 0.68, -0.75), Vector3(0.5 * side, 0.68, 0.95), 0.03, "dark")
		M.rod(office, Vector3(1.04 * side, -1.25, -0.45), Vector3(1.04 * side, 0.7, -0.4), 0.035, "dark")  # Türpfosten
	# Seitenpulte, den Augen zugewandt; Tempo (links) und Höhe (rechts) leben.
	for side: float in [-1.0, 1.0]:
		var panel := M.pivot(office, Vector3(0.84 * side, -0.62, -1.02), "PanelL" if side < 0.0 else "PanelR")
		panel.basis = Basis.looking_at(panel.position)
		M.box(panel, Vector3(0.46, 0.4, 0.05), Vector3(0, 0, -0.035), "iron")
		M.box(panel, Vector3(0.5, 0.03, 0.12), Vector3(0, 0.21, 0.0), "dark")
		Fighter.gauge(panel, Vector3(0, 0.06, 0), 0.11, "Speed" if side < 0.0 else "Height")
		for n in 3:
			Fighter.gauge(panel, Vector3((n - 1) * 0.14, -0.125, 0), 0.045, "", (n - 1.3) * side)
		M.bake(panel, ["Speed", "Height"])
		M.rod(office, Vector3(0.95 * side, -1.25, -0.7), panel.position * 1.09, 0.03, "dark")
	# Visier am Schwenkarm: Es folgt dem Blick.
	var sight := M.pivot(office, Vector3.ZERO, "Sight")
	var half := Fighter.SIGHT_HALF
	var mid := Fighter.SIGHT_AT
	var low := mid - Vector3(0, half.y, 0)
	M.rod(sight, low - Vector3(half.x * 0.86, 0, 0), low + Vector3(half.x * 0.86, 0, 0), 0.009, "dark")
	for side: float in [-1.0, 1.0]:
		var head := mid + Vector3(half.x * side, half.y, 0)
		M.rod(sight, low + Vector3(half.x * 0.86 * side, 0, 0), head, 0.011, "dark")
		M.rod(sight, head, Vector3(0.34 * side, 0.85, -0.5), 0.013, "dark")
	M.bake(sight)
	Fighter.sight_pane(sight)
	# Rotor als Schleier über der Dachkante, von unten gesehen
	Fighter.haze(office, "Blur", Vector3(0, 1.6, 1.1), 4.7, 4)
	(office.get_node("Blur") as Node3D).rotation.x = -PI / 2.0
	M.bake(office, ["PanelL", "PanelR", "Sight", "Blur"])
	for m: MeshInstance3D in office.find_children("*", "MeshInstance3D", true, false):
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return office


## Punkt der Scheibe auf der Stützstelle `k`; Winkel 0 = Scheitel, ±90° = breiteste Stelle.
static func _pane(k: Array, angle: float) -> Vector3:
	var p := Shape._round(angle, 3.0)
	return Vector3(p.x * k[1], k[2] + p.y * (k[3] - k[2]), k[0])


static func _glass(body: Node3D) -> void:
	var rings := []
	for k: Array in Shape._smooth(GLASS, 4):
		var ring := [Vector3(-k[1], k[4], k[0])]
		for i in 25:
			ring.append(_pane(k, PI * (i / 24.0 - 0.5)))
		ring.append(Vector3(k[1], k[4], k[0]))
		rings.append(ring)
	var glass := Shape.loft(body, rings, "pane", false, false)
	glass.material_override = M.material("pane")
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _cabin(body: Node3D) -> void:
	# Wanne mit runder Nase, Dach, Triebwerkshaube
	Shape.hull(body, [[-2.78, 0.3, 0.58, 0.8], [-2.62, 0.58, 0.44, 0.95], [-2.25, 0.82, 0.35, 1.0], [-1.9, 0.94, 0.31, 0.94], [-1.62, 0.98, 0.3, 0.68], [-1.4, 0.98, 0.3, FLOOR], [0.5, 0.98, 0.3, FLOOR], [1.5, 0.92, 0.36, 0.62]], 4.0, "hull")
	Shape.hull(body, [[-1.72, 0.62, 1.96, 2.03], [-1.5, 0.86, 1.98, 2.12], [-1.1, 0.95, 1.98, 2.2], [0.5, 0.98, 1.98, 2.28], [1.7, 0.86, 1.95, 2.26]], 4.0, "hull")
	Shape.hull(body, [[-0.85, 0.3, 2.14, 2.4], [-0.65, 0.42, 2.12, 2.56], [0.0, 0.5, 2.12, 2.7], [0.9, 0.47, 2.12, 2.68], [1.6, 0.34, 2.1, 2.54], [2.0, 0.2, 2.1, 2.42]], 3.0, "hull")
	for side: float in [-1.0, 1.0]:
		Shape.tube(body, 0.12, 0.12, -0.9, -0.6, Vector3(0.24 * side, 2.38, 0), "dark", 16)
		# Lüftungsschlitze der Haube
		for i in 4:
			M.box(body, Vector3(0.03, 0.2, 0.05), Vector3(0.485 * side, 2.42, 0.25 + i * 0.13), "dark")
	Shape.tube(body, 0.17, 0.15, 1.85, 2.25, Vector3(0, 2.28, 0), "rust", 16)
	Shape.tube(body, 0.12, 0.12, 2.24, 2.255, Vector3(0, 2.28, 0), "dark", 16)
	M.rod(body, Vector3(0, 2.6, ROTOR.z), ROTOR, 0.06, "iron")
	# Fensterrahmen: Mittelsteg, Seitenstege und Bügel an der Tür
	for angle: float in [0.0, -0.75, 0.75]:
		var last := Vector3.INF
		for k: Array in Shape._smooth(GLASS, 4):
			var at := _pane(k, angle)
			if last != Vector3.INF:
				M.rod(body, last, at + (at - last).normalized() * 0.01, 0.025, "hull")
			last = at
	for side: float in [-1.0, 1.0]:
		M.rod(body, Vector3(0.93 * side, 0.55, -1.34), Vector3(0.93 * side, 2.02, -1.3), 0.045, "hull")
		# Türschiene, Griff und Trittstufe
		M.rod(body, Vector3(0.975 * side, 1.98, -1.25), Vector3(0.975 * side, 1.98, 1.4), 0.022, "iron")
		M.rod(body, Vector3(0.95 * side, 1.1, 0.46), Vector3(0.95 * side, 1.5, 0.46), 0.02, "yellow")
		# Zurückgeschobene Schiebetür mit Fenster
		M.box(body, Vector3(0.05, 1.2, 0.95), Vector3(0.99 * side, 1.35, 1.08), "hull")
		M.box(body, Vector3(0.055, 0.42, 0.55), Vector3(0.992 * side, 1.62, 1.08), "dark")
	# Innen: Boden, Instrumente, Steuerknüppel, Pilotensitz
	M.box(body, Vector3(1.8, 0.02, 2.0), Vector3(0, FLOOR + 0.005, -0.5), "iron")
	M.box(body, Vector3(1.0, 0.2, 0.22), Vector3(0, 0.98, -2.05), "dark")
	for i in 4:
		Shape.tube(body, 0.055, 0.055, -1.945, -1.935, Vector3(-0.33 + i * 0.22, 0.99, 0), "white", 12)
	M.rod(body, Vector3(0, FLOOR, -1.62), Vector3(0, 0.95, -1.52), 0.02, "dark")
	M.box(body, Vector3(0.46, 0.1, 0.44), Vector3(0, 0.82, -1.0), "canvas")
	M.box(body, Vector3(0.46, 0.62, 0.08), Vector3(0, 1.15, -0.76), "canvas")
	M.box(body, Vector3(0.4, 0.2, 0.36), Vector3(0, 0.68, -1.0), "iron")
	# Bug-MG, Landescheinwerfer, Staurohre, Positionslichter
	M.box(body, Vector3(0.2, 0.2, 0.5), Vector3(0, 0.34, -2.2), "dark")
	Shape.tube(body, 0.05, 0.06, -2.85, -2.35, Vector3(0, MUZZLE.y, 0), "dark", 12)
	Shape.tube(body, 0.028, 0.028, MUZZLE.z, -2.8, Vector3(0, MUZZLE.y, 0), "dark", 10)
	Shape.tube(body, 0.09, 0.07, -2.55, -2.35, Vector3(0.45, 0.4, 0), "iron", 14)
	Shape.tube(body, 0.075, 0.075, -2.56, -2.548, Vector3(0.45, 0.4, 0), "white", 14)
	M.box(body, Vector3(0.06, 0.07, 0.12), Vector3(-1.0, 0.75, 0.75), "enemy")
	M.box(body, Vector3(0.06, 0.07, 0.12), Vector3(1.0, 0.75, 0.75), "medic")


static func _boom(body: Node3D) -> void:
	Shape.hull(body, [[0.5, 0.96, 0.32, 2.24], [1.1, 0.94, 0.36, 2.25], [1.6, 0.8, 0.55, 2.22], [2.1, 0.54, 0.92, 2.13], [2.7, 0.34, 1.24, 2.02], [3.8, 0.23, 1.45, 1.95], [4.9, 0.15, 1.6, 1.92], [5.05, 0.1, 1.66, 1.88]], 3.2, "hull")
	# Seitenflosse oben und unten, Höhenflossen, Hecksporn
	_fin(body, [[1.75, 4.45, 5.05], [2.2, 4.72, 5.2], [2.7, 4.92, 5.32], [3.05, 5.04, 5.38], [3.12, 5.12, 5.36]])
	_fin(body, [[1.22, 4.88, 5.04], [1.3, 4.78, 5.06], [1.75, 4.55, 5.0]])
	for side: float in [-1.0, 1.0]:
		M.box(body, Vector3(0.85, 0.05, 0.42), Vector3(0.6 * side, 1.72, 3.9), "hull")
		M.box(body, Vector3(0.05, 0.3, 0.46), Vector3(1.03 * side, 1.76, 3.92), "hull")
	M.rod(body, Vector3(0, 1.6, 4.7), Vector3(0, 1.12, 5.2), 0.025, "iron")
	M.rod(body, Vector3(0, 2.68, 5.12), Vector3(0.17, 2.7, 5.12), 0.05, "iron")
	M.rod(body, Vector3(0, 1.95, 3.0), Vector3(0, 2.5, 3.25), 0.01, "dark")
	M.box(body, Vector3(0.06, 0.06, 0.06), Vector3(0, 3.14, 5.25), "enemy")


## Flosse aus waagerechten Schnitten [y, vorn, hinten].
static func _fin(body: Node3D, keys: Array) -> void:
	var rings := []
	for k: Array in Shape._smooth(keys, 3):
		var ring := []
		for i in 16:
			var a := TAU * i / 16.0
			ring.append(Vector3(sin(a) * 0.05, k[0], (k[1] + k[2]) / 2.0 + cos(a) * (k[2] - k[1]) / 2.0))
		rings.append(ring)
	Shape.loft(body, rings, "hull", true)


static func _skids(body: Node3D) -> void:
	for side: float in [-1.0, 1.0]:
		var x := 1.12 * side
		var line := [Vector3(x, 0.36, -2.3), Vector3(x, 0.17, -2.14), Vector3(x, 0.07, -1.9), Vector3(x, 0.05, -1.6), Vector3(x, 0.05, 1.5)]
		for i in line.size() - 1:
			M.rod(body, line[i], line[i + 1], 0.05, "iron")
			M.cylinder(body, 0.05, 0.02, line[i], "iron", 8)
		for z: float in [-1.0, 0.95]:
			var leg := [Vector3(0.5 * side, 0.36, z), Vector3(0.88 * side, 0.29, z), Vector3(1.05 * side, 0.18, z), Vector3(x, 0.05, z)]
			for i in leg.size() - 1:
				M.rod(body, leg[i], leg[i + 1], 0.045, "iron")
