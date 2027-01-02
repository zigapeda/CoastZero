extends SceneTree
## Vergleicht, woran der Regen stoppt, mit den gezeichneten Flächen: Kein sichtbares Dach darf ihn durchlassen.
## Braucht die Grafikkarte, also ohne --headless.
## Aufruf: Godot --path client --script res://tests/rain_test.gd [-- MAP …]

const STEP := 1.0
## So viel höher darf Gezeichnetes liegen: Kanten, Antennen und Verzierungen.
const SLACK := 0.9
const EDGE := 0.35


var _image: Image


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var maps := OS.get_cmdline_user_args()
	if DisplayServer.get_name() == "headless":
		print("FAIL braucht die Grafikkarte")
		quit(1)
		return
	if maps.is_empty():
		maps = PackedStringArray(LevelData.TITLES.keys())
	var failed := false
	for id in maps:
		var level := LevelData.load_map(id, false, false, 0, LevelData.Weather.RAIN)
		var view := LevelView.new()
		root.add_child(view)
		view.build(level)
		var minimap: Node = load("res://scripts/minimap.gd").new()
		root.add_child(minimap)
		minimap.show_level(level, view)
		for i in 4:
			await RenderingServer.frame_post_draw
		_image = view.rain.map.get_texture().get_image()
		var leaks := _leaks(level, view)
		failed = failed or not leaks.is_empty()
		print("%s Regen und Dächer auf %s: %d undichte Stellen %s" % ["FAIL" if not leaks.is_empty() else "ok  ", id, leaks.size(), str(leaks.slice(0, 12)) if not leaks.is_empty() else ""])
		minimap.free()
		view.free()
	quit(1 if failed else 0)


## Stellen, an denen eine gezeichnete Fläche deutlich über dem Ende der Tropfen liegt und darunter jemand stehen kann.
func _leaks(level: LevelData, view: Node3D) -> Array:
	var tops := {}
	for node: MeshInstance3D in view.find_children("*", "MeshInstance3D", true, false):
		if not node.is_visible_in_tree() or node.mesh == null or view.clouds.is_ancestor_of(node) or view.rain.is_ancestor_of(node) or node == view.water:
			continue
		if node.get_parent().has_meta("eaves"):
			continue  # Offener Dachstuhl: Wo Ziegel fehlen, regnet es zwischen den Sparren hindurch.
		var box := node.global_transform * node.get_aabb()
		if box.size.x > 90.0 or box.size.z > 90.0 or box.size.x < 2.5 or box.size.z < 2.5 or box.size.y > 40.0:
			continue
		var tris := node.mesh.generate_triangle_mesh()
		if tris == null:
			continue
		var back := node.global_transform.affine_inverse()
		for i in range(ceili(box.position.x / STEP), ceili(box.end.x / STEP)):
			for k in range(ceili(box.position.z / STEP), ceili(box.end.z / STEP)):
				var at := Vector3(i * STEP + 0.013, box.end.y + 1.0, k * STEP + 0.017)
				var hit := tris.intersect_ray(back * at, (back.basis * Vector3.DOWN).normalized())
				if hit.is_empty():
					continue
				var y: float = (node.global_transform * (hit.position as Vector3)).y
				var key := Vector2i(i, k)
				if not tops.has(key) or tops[key][0] < y:
					tops[key] = [y, node]
	var open := {}
	for key: Vector2i in tops:
		var x := key.x * STEP + 0.013
		var z := key.y * STEP + 0.017
		if x < level.xmin or x > level.xmax or z < level.zmin or z > level.zmax:
			continue
		# Genau auf einer Kante darf der benachbarte Bildpunkt entscheiden.
		var held := -INF
		for by: Vector2 in [Vector2.ZERO, Vector2(EDGE, 0), Vector2(-EDGE, 0), Vector2(0, EDGE), Vector2(0, -EDGE)]:
			held = maxf(held, view.rain.map.read(_image, x + by.x, z + by.y))
		if tops[key][0] > held + SLACK and tops[key][0] > level.floor_at(x, z, held) + 1.8:
			var node: Node = tops[key][1]
			open[key] = "(%d|%d) %.1f statt %.1f %s/%s" % [key.x, key.y, held, tops[key][0], node.get_parent().name, node.mesh.get_class()]
	# Einzelne Punkte sind Lücken im Laub oder dünne Ringe; ein Dach fällt als Fläche auf.
	var out := []
	for key: Vector2i in open:
		var around := 0
		for by: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			around += int(open.has(key + by))
		if around >= 2:
			out.append(open[key])
	return out
