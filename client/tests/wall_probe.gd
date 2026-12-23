extends SceneTree
## Vergleicht auf einer Map mit Etagen das sichtbare Modell mit der Kollision: Strahlen von
## begehbaren Stellen müssen in beiden etwa gleich weit kommen.
## Aufruf: Godot --headless --path client --script res://tests/wall_probe.gd -- [MAP]

const MATS := ["FACADE", "SLAB", "TILE", "STEP", "TOOTH", "HEDGEHOG", "RUBBLE", "HOUSE", "BRICK", "STONE", "STALL", "SANDBAG", "WRECK", "NEST", "POST"]


func _init() -> void:
	_run.call_deferred()


func _meshes(node: Node, body: StaticBody3D) -> void:
	if node is MeshInstance3D and node.mesh != null and node.is_visible_in_tree():
		var shape := CollisionShape3D.new()
		shape.shape = node.mesh.create_trimesh_shape()
		body.add_child(shape)
		shape.global_transform = node.global_transform
	if node is MultiMeshInstance3D:
		for i in node.multimesh.instance_count:
			var shape := CollisionShape3D.new()
			shape.shape = node.multimesh.mesh.create_trimesh_shape()
			body.add_child(shape)
			shape.global_transform = node.global_transform * node.multimesh.get_instance_transform(i)
	for child in node.get_children():
		_meshes(child, body)


## Dächer der geschlossenen Häuser erreicht niemand.
func _on_roof(level: LevelData, x: float, z: float, feet: float) -> bool:
	for k in level.solid_min.size():
		var lo := level.solid_min[k]
		var hi := level.solid_max[k]
		if int(level.solid_look[k].material) == LevelView.HOUSE and absf(hi.y - feet) < 0.01 and x > lo.x - 0.5 and x < hi.x + 0.5 and z > lo.z - 0.5 and z < hi.z + 0.5:
			return true
	return false


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var level := LevelData.load_map(args[0] if args.size() > 0 else "stadt")
	var view := LevelView.new()
	root.add_child(view)
	view.build(level)
	await process_frame
	var seen := StaticBody3D.new()
	seen.collision_layer = 1
	root.add_child(seen)
	_meshes(view, seen)
	var hard := StaticBody3D.new()
	hard.collision_layer = 2
	root.add_child(hard)
	for k in level.solid_min.size():
		var box := BoxShape3D.new()
		box.size = level.solid_max[k] - level.solid_min[k]
		var shape := CollisionShape3D.new()
		shape.shape = box
		shape.position = (level.solid_min[k] + level.solid_max[k]) / 2.0
		hard.add_child(shape)
	await physics_frame
	await physics_frame
	var space := root.world_3d.direct_space_state
	var found := {}
	var rays := 0
	var x := level.xmin + 0.75
	while x < level.xmax:
		var z := level.zmin + 0.75
		while z < level.zmax:
			for storey in 5:
				var feet := level.height(x, z) + storey * 3.25
				if level.blocked(x, z, feet, 0.4) or absf(level.floor_at(x, z, feet) - feet) > 0.01:
					continue
				if _on_roof(level, x, z, feet):
					continue
				for up: float in [0.7, 1.6]:
					for i in 12:
						var a := i * TAU / 12.0 + 0.13
						var from := Vector3(x, feet + up, z)
						var to := from + Vector3(cos(a), 0, sin(a)) * 12.0
						var query := PhysicsRayQueryParameters3D.create(from, to, 1)
						query.hit_back_faces = false
						var eye := space.intersect_ray(query)
						query.collision_mask = 2
						var wall := space.intersect_ray(query)
						rays += 1
						var de := from.distance_to(eye.position) if eye else 99.0
						var dw := from.distance_to(wall.position) if wall else 99.0
						if absf(de - dw) < 0.6:
							continue
						var kind := "UNSICHTBAR" if dw < de else "OHNE_KOLLISION"
						var name := "-"
						var at: Vector3 = wall.position if dw < de else eye.position
						if dw < de:
							name = MATS[int(level.solid_look[wall.shape].material)] + str(level.solid_min[wall.shape]) + str(level.solid_max[wall.shape])
						else:
							name = str(Vector2i(int(at.x / 2.0) * 2, int(at.z / 2.0) * 2))
						var key := kind + " " + name
						found[key] = found.get(key, 0) + 1
			z += 1.5
		x += 1.5
	var keys := found.keys()
	keys.sort_custom(func(p: String, q: String) -> bool: return found[p] > found[q])
	print("%d Strahlen, %d Stellen" % [rays, keys.size()])
	for key: String in keys.slice(0, 400):
		print("%5d %s" % [found[key], key])
	quit(0 if keys.is_empty() else 1)
