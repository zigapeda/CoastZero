extends RefCounted
## Schränke auf Maps mit `look fein`: Stahlblech mit runden Kanten, Sicken, Scharnieren und Drehstangenverschluss.
## Gleiche Maße wie Models.locker (Kollision 1,0 x 0,5 x 1,9 m); die Türen zeigen nach -z.

const M := preload("res://scripts/models.gd")
const FRONT := -0.21


static func build(parent: Node3D, at: Vector3, yaw: float, medical: bool) -> void:
	var g := M.pivot(parent, at)
	g.rotation.y = yaw
	var paint := "locker_white" if medical else "locker_green"
	var trim := "iron"
	for x: float in [-0.4, 0.4]:  # Füße; sie reichen etwas in den Boden, falls er schräg ist
		for z: float in [-0.14, 0.16]:
			M.round_box(g, Vector3(0.1, 0.24, 0.1), Vector3(x, 0.0, z), "iron", 0.015)
	M.round_box(g, Vector3(0.98, 1.72, 0.42), Vector3(0, 0.96, 0.02), paint, 0.035)
	M.round_box(g, Vector3(1.0, 0.07, 0.48), Vector3(0, 1.82, 0.005), paint, 0.03)  # Deckel mit Tropfkante
	M.round_box(g, Vector3(0.99, 0.06, 0.45), Vector3(0, 0.13, 0.01), trim, 0.02)
	for s: float in [-1.0, 1.0]:
		for y: float in [0.55, 1.35]:  # Sicken und Tragegriffe an den Seiten
			M.round_box(g, Vector3(0.02, 0.5, 0.26), Vector3(s * 0.49, y, 0.03), paint, 0.009)
		M.rod(g, Vector3(s * 0.505, 0.95, -0.07), Vector3(s * 0.505, 0.95, 0.13), 0.014, trim)
		_door(g, s, paint, trim)
	M.box(g, Vector3(0.014, 1.56, 0.02), Vector3(0, 0.98, FRONT + 0.012), "dark")
	if medical:
		_cross(g, Vector3(0, 1.3, FRONT - 0.032))
	else:
		_rounds(g, Vector3(0, 1.3, FRONT - 0.032))
	M.cylinder(g, 0.085, 0.03, Vector3(0, 1.865, 0), "iron", 20)  # Sockel der Lampe


static func _door(g: Node3D, s: float, paint: String, trim: String) -> void:
	M.round_box(g, Vector3(0.45, 1.56, 0.035), Vector3(s * 0.235, 0.98, FRONT), paint, 0.014)
	M.round_box(g, Vector3(0.35, 0.36, 0.02), Vector3(s * 0.235, 0.46, FRONT - 0.018), paint, 0.009)  # geprägtes Feld
	for k in 4:  # Lüftungsschlitze
		M.round_box(g, Vector3(0.24, 0.016, 0.014), Vector3(s * 0.235, 0.37 + k * 0.055, FRONT - 0.029), "dark", 0.006)
	for y: float in [0.34, 0.98, 1.62]:
		M.cylinder(g, 0.016, 0.12, Vector3(s * 0.47, y, FRONT - 0.018), trim, 10)
	# Verschluss: Drehstange mit Führungen, dazu der Griff
	var x := s * 0.052
	M.rod(g, Vector3(x, 0.24, FRONT - 0.03), Vector3(x, 1.72, FRONT - 0.03), 0.009, trim)
	for y: float in [0.27, 0.72, 1.69]:
		M.round_box(g, Vector3(0.045, 0.035, 0.03), Vector3(x, y, FRONT - 0.024), trim, 0.008)
	M.round_box(g, Vector3(0.05, 0.12, 0.03), Vector3(x, 0.93, FRONT - 0.026), trim, 0.01)
	M.rod(g, Vector3(x, 0.96, FRONT - 0.045), Vector3(x + s * 0.13, 0.9, FRONT - 0.05), 0.013, "dark")


## Grünes Kreuz auf weißem Schild mit Rand.
static func _cross(g: Node3D, at: Vector3) -> void:
	M.round_box(g, Vector3(0.5, 0.5, 0.014), at, "medic", 0.006)
	M.round_box(g, Vector3(0.46, 0.46, 0.014), at + Vector3(0, 0, -0.006), "white", 0.006)
	M.round_box(g, Vector3(0.36, 0.12, 0.014), at + Vector3(0, 0, -0.013), "medic", 0.005)
	M.round_box(g, Vector3(0.12, 0.36, 0.014), at + Vector3(0, 0, -0.0131), "medic", 0.005)


## Drei Patronen als Relief auf dunklem Schild, darunter ein gelber Streifen.
static func _rounds(g: Node3D, at: Vector3) -> void:
	M.round_box(g, Vector3(0.5, 0.46, 0.014), at, "yellow", 0.006)
	M.round_box(g, Vector3(0.46, 0.42, 0.014), at + Vector3(0, 0, -0.006), "iron", 0.006)
	for i in 3:
		var p := at + Vector3((i - 1) * 0.135, -0.03, -0.012)
		M.cylinder(g, 0.037, 0.018, p + Vector3(0, -0.125, 0), "brass", 16)
		M.cylinder(g, 0.034, 0.2, p + Vector3(0, -0.015, 0), "brass", 16)
		var tip := M.cylinder(g, 0.027, 0.1, p + Vector3(0, 0.135, 0), "brick", 16)
		(tip.mesh as CylinderMesh).top_radius = 0.006
		(tip.mesh as CylinderMesh).rings = 1


## Signallampe; ihr Material wechselt LevelView.set_lockers.
static func lamp(parent: Node3D, at: Vector3) -> MeshInstance3D:
	var bulb := M.cylinder(parent, 0.06, 0.1, at + Vector3(0, 1.93, 0), "lamp_shut", 20)
	(bulb.mesh as CylinderMesh).top_radius = 0.045
	bulb.material_override = M.material("lamp_shut", true)
	return bulb
