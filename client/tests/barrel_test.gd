extends SceneTree
## Leuchtspuren beginnen am sichtbaren Rohr: vergleicht jede Mündung aus barrels.gd mit dem gebauten Modell.
## godot --headless --path client --script res://tests/barrel_test.gd

const Barrels := preload("res://scripts/barrels.gd")
var ok := true


func _init() -> void:
	_run.call_deferred()


## Abstand der Mündung zum nächsten Eckpunkt und wie weit das Modell noch darüber hinausragt.
func _measure(label: String, barrel: Array, whole: bool) -> void:
	var node := barrel[0] as Node3D
	var tip := barrel[1] as Vector3
	var near := INF
	var ahead := 0.0
	for mi: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		var into := node.global_transform.affine_inverse() * mi.global_transform
		for s in mi.mesh.get_surface_count():
			for v: Vector3 in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
				var p := into * v
				near = minf(near, p.distance_to(tip))
				if Vector2(p.x - tip.x, p.y - tip.y).length() < 0.1:
					ahead = maxf(ahead, tip.z - p.z)
	var good := near < 0.3 and (whole or ahead < 0.12)
	ok = ok and good
	print("%s %s: Abstand %.2f m, davor %.2f m" % ["OK  " if good else "FAIL", label, near, ahead])


func _run() -> void:
	for n in 18:
		var kind := n % 9
		Models.Surfaces.refine(n > 8, n > 8)  # erst die Modelle aus dem Spielcode, dann die aus Blender
		var car := Models.vehicle(kind)
		root.add_child(car)
		for turn in 2:
			for heavy: bool in ([true, false] if kind == 1 else [false]):
				var from := Vector3(0, 1, -20 if turn == 0 else 20)
				_measure("Fahrzeug %d Rohr %d%s" % [kind, turn, " Kanone" if heavy else ""], Barrels.of_vehicle(car, kind, heavy, turn, from), kind == 3)
		car.free()
	for cls in 4:
		for slot in 2:
			var hand := Node3D.new()
			root.add_child(hand)
			Models.hold(hand, cls, slot)
			_measure("Klasse %d Waffe %d" % [cls, slot], Barrels.of_soldier(hand, cls, slot, false), false)
			hand.free()
	print("RESULT ", "pass" if ok else "FAIL")
	quit(0 if ok else 1)
