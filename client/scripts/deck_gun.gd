extends RefCounted
## Ortsfeste Geschütze im Stil der Kreuzerflak: Festgeschütz (Art 5) und Zwillingsflak (Art 6).
## Rohrmündungen wie TIPS in barrels.gd; ohne class_name wie cruiser.gd.
const M := preload("res://scripts/models.gd")
const T := preload("res://scripts/tank.gd")
const C := preload("res://scripts/cruiser.gd")


static func build(body: Node3D, twin: bool) -> void:
	M.cylinder(body, 1.4, 0.16, Vector3(0, 0.08, 0), "iron", 28)
	for i in 8:
		var a := TAU * i / 8.0
		M.cylinder(body, 0.07, 0.08, Vector3(sin(a) * 1.22, 0.18, cos(a) * 1.22), "dark", 8)
	T.dome(body, [[0.14, 0.95, 0.95, 0.0], [0.7, 0.62, 0.62, 0.0], [1.02, 0.6, 0.6, 0.0]], 2.0, "steel", 28)
	var turret := M.pivot(body, Vector3(0, 1.05, 0), "Turret")
	M.cylinder(turret, 0.72, 0.12, Vector3(0, 0.02, 0), "iron", 28)
	for s: float in [-1.0, 1.0]:  # Lafettenwangen mit Schildzapfen
		T.hull(turret, [[-0.4, 0.05, 0.05, 0.6], [0.0, 0.07, 0.05, 0.85], [0.5, 0.05, 0.05, 0.5]], 4.0, "steel", 12)
		var cheek := turret.get_child(turret.get_child_count() - 1) as Node3D
		cheek.position.x = s * 0.66
		M.cylinder(turret, 0.12, 0.2, Vector3(s * 0.66, 0.65, 0), "iron", 16).rotation.z = PI / 2.0
		var wheel := M.cylinder(turret, 0.17, 0.04, Vector3(s * 0.8, 0.35, 0.3), "dark", 16)  # Handrad
		wheel.rotation.z = PI / 2.0
	M.box(turret, Vector3(0.9, 0.06, 0.8), Vector3(0, -0.72, 1.25), "iron")  # Tritt und Sitz des Schützen
	M.rod(turret, Vector3(0, 0, 0.5), Vector3(0, -0.72, 1.0), 0.05, "steel")
	var gun := M.pivot(turret, Vector3(0, 0.65, 0), "Gun")
	if twin:
		T.hull(gun, [[-0.6, 0.4, -0.13, 0.12], [0.0, 0.52, -0.18, 0.16], [0.5, 0.42, -0.13, 0.12]], 4.0, "steel", 16)
		for s: float in [-0.38, 0.38]:
			T.tube(gun, 0.05, 0.075, -2.7, -0.5, Vector3(s, 0, 0), "iron", 12)
			T.tube(gun, 0.09, 0.09, -2.8, -2.5, Vector3(s, 0, 0), "dark", 12)
			T.tube(gun, 0.1, 0.1, -1.1, -0.5, Vector3(s, 0, 0), "steel", 12)
			M.box(gun, Vector3(0.08, 0.34, 0.2), Vector3(s, 0.26, -0.05), "dark")
	else:
		T.hull(gun, [[-0.7, 0.24, -0.2, 0.2], [0.0, 0.32, -0.26, 0.24], [0.6, 0.26, -0.2, 0.2]], 4.0, "steel", 16)
		T.tube(gun, 0.13, 0.19, -1.9, -0.6, Vector3.ZERO, "steel", 18)
		T.tube(gun, 0.1, 0.13, -3.6, -1.9, Vector3.ZERO, "steel", 18)
		T.tube(gun, 0.15, 0.15, -3.77, -3.45, Vector3.ZERO, "dark", 18)
	for s: float in [-1.0, 1.0]:  # Schutzschild, in der Mitte offen zum Zielen
		var shield := M.box(turret, Vector3(0.62, 0.95, 0.05), Vector3(s * 0.98, 0.55, -0.42), "steel")
		shield.rotation.y = s * -0.3
	C.fuse(body, ["Turret"])
	C.fuse(turret, ["Gun"])
	C.fuse(gun, [])


## Feldflak (Art 4): Zwillingsrohre auf Kreuzlafette, Sitze und Schild. Sie steht auf einem Block von 1,8 x 1,8 m;
## die Ausleger zeigen in dessen Ecken und bleiben auf ihm.
static func build_field(body: Node3D) -> void:
	for k in 4:  # Ausleger mit Tellerfüßen und Spindeln
		var a := TAU * k / 4.0 + PI / 4.0
		var way := Vector3(sin(a), 0, cos(a))
		M.rod(body, way * 0.4 + Vector3(0, 0.2, 0), way * 1.02 + Vector3(0, 0.14, 0), 0.08, "hull")
		M.cylinder(body, 0.15, 0.05, way * 1.02 + Vector3(0, 0.03, 0), "iron", 16)
		M.cylinder(body, 0.03, 0.3, way * 1.02 + Vector3(0, 0.17, 0), "iron", 10)
	T.dome(body, [[0.04, 0.72, 0.72, 0.0], [0.16, 0.7, 0.7, 0.0], [0.27, 0.5, 0.5, 0.0]], 2.0, "hull", 28)
	var turret := M.pivot(body, Vector3(0, 0.25, 0), "Turret")
	M.cylinder(turret, 0.55, 0.1, Vector3(0, 0.07, 0), "iron", 28)
	for s: float in [-1.0, 1.0]:
		T.hull(turret, [[-0.36, 0.045, 0.1, 0.55], [0.0, 0.06, 0.08, 0.85], [0.42, 0.045, 0.1, 0.5]], 4.0, "hull", 12)
		(turret.get_child(turret.get_child_count() - 1) as Node3D).position.x = s * 0.6
		M.cylinder(turret, 0.11, 0.16, Vector3(s * 0.62, 0.65, 0), "iron", 16).rotation.z = PI / 2.0
		M.cylinder(turret, 0.16, 0.03, Vector3(s * 0.74, 0.42, 0.34), "dark", 16).rotation.z = PI / 2.0  # Handrad
		M.rod(turret, Vector3(s * 0.4, 0.1, 0.3), Vector3(s * 0.42, 0.22, 0.95), 0.03, "iron")
		M.cylinder(turret, 0.19, 0.05, Vector3(s * 0.42, 0.26, 0.98), "dark", 18)  # Sitz
		var shield := M.round_box(turret, Vector3(0.6, 0.85, 0.045), Vector3(s * 0.86, 0.62, -0.5), "hull", 0.02)
		shield.rotation = Vector3(-0.12, s * -0.28, 0)
	var gun := M.pivot(turret, Vector3(0, 0.65, 0), "Gun")
	T.hull(gun, [[-0.5, 0.34, -0.13, 0.15], [0.0, 0.46, -0.18, 0.19], [0.45, 0.38, -0.13, 0.15]], 4.0, "hull", 16)
	for s: float in [-0.32, 0.32]:
		var at := Vector3(s, 0.05, 0)
		T.tube(gun, 0.045, 0.07, -3.0, -0.4, at, "iron", 14)
		T.tube(gun, 0.1, 0.1, -1.05, -0.4, at, "hull", 14)  # Rückholer
		for k in 5:
			T.tube(gun, 0.085, 0.085, -1.5 - k * 0.09, -1.45 - k * 0.09, at, "dark", 14)  # Kühlrippen
		T.tube(gun, 0.075, 0.05, -3.17, -2.95, at, "dark", 14)  # Mündungstrichter
		M.cylinder(gun, 0.17, 0.12, Vector3(s, 0.36, 0.08), "iron", 18).rotation.z = PI / 2.0  # Trommelmagazin
	M.cylinder(gun, 0.1, 0.02, Vector3(0, 0.4, -0.45), "iron", 16).rotation.x = PI / 2.0  # Kreisvisier
	M.rod(gun, Vector3(0, 0.15, -0.4), Vector3(0, 0.32, -0.45), 0.012, "iron")
	C.fuse(body, ["Turret"])
	C.fuse(turret, ["Gun"])
	C.fuse(gun, [])
