extends SceneTree
## Lage und Drehung der Minimap: Was vor einem liegt, muss oben stehen, was rechts liegt, rechts.
## Aufruf: Godot --headless --path client --script res://tests/minimap_test.gd

func _init() -> void:
	var map := preload("res://scripts/minimap.gd")
	var me := Vector3(20, 0, -35)
	var ok := true
	for k in 16:
		var yaw := k * TAU / 16.0
		var ahead := Basis(Vector3.UP, yaw) * Vector3.FORWARD
		var right := Basis(Vector3.UP, yaw) * Vector3.RIGHT
		ok = ok and map.place(me + ahead * 60.0, me, yaw, 60.0).distance_to(Vector2(0, -map.RADIUS)) < 0.01
		ok = ok and map.place(me + right * 30.0, me, yaw, 60.0).distance_to(Vector2(map.RADIUS / 2.0, 0)) < 0.01
	print("%s Minimap dreht mit der Blickrichtung" % ["ok  " if ok else "FAIL"])
	quit(0 if ok else 1)
