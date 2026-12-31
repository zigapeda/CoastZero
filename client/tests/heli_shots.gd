extends SceneTree
## Hubschrauber ohne Server: Liegt innen wie außen nichts vom eigenen Hubschrauber vor dem Fadenkreuz? Dazu Bilder.
## Aufruf: Godot --path client --script res://tests/heli_shots.gd -- ORDNER

## So viel Grad rund um das Fadenkreuz bleiben frei.
const CLEAR := 2.5
const RANGES: Array[float] = [25.0, 60.0, 200.0]


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := OS.get_cmdline_user_args()[0]
	var light := DirectionalLight3D.new()
	light.rotation = Vector3(-0.9, 0.6, 0)
	root.add_child(light)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("a8c4d6")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color.WHITE
	env.environment.ambient_light_energy = 0.5
	root.add_child(env)
	var camera := Camera3D.new()
	camera.near = 0.04
	camera.fov = Game.Settings.FOV
	root.add_child(camera)
	camera.current = true
	var ground := MeshInstance3D.new()
	var plate := PlaneMesh.new()
	plate.size = Vector2(4000, 4000)
	ground.mesh = plate
	ground.position.y = -30.0
	ground.material_override = Models.material("olive")
	root.add_child(ground)
	var ride := Models.vehicle(2)
	root.add_child(ride)
	Game.Heli.soften_rotor(ride, true)
	var ok := true
	for inside: bool in [true, false]:
		for tilt: float in [-0.25, 0.0]:
			ride.rotation.x = tilt
			Game.Heli.show_cockpit(ride, inside, 15.0, 30.0)
			for look: float in [0.8, 0.3, 0.0, -0.3, -0.6, -1.0]:
				camera.rotation = Vector3(look, 0, 0)
				if inside:
					camera.position = ride.transform * Game.seat_place(2, 0, 0.0) + Vector3(0, Game.EYE - 0.41, 0)
					Game.Heli.aim_cockpit(ride, camera.transform)
				else:
					camera.position = Game.dir_from(0.0, look + PI / 2.0) * Game.heli_below(look, 1.0) - Game.dir_from(0.0, look) * float(Game.VEHICLE_CAM[2])
				var blocked := 0
				var tris := _tris(ride)
				for reach in RANGES:
					var goal := Vector3(0, Game.MUZZLE_HEIGHT[2], 0) + Game.dir_from(0.0, look) * reach
					blocked += _blocked(tris, camera.position, (goal - camera.position).normalized())
				var name_ := "%s_%d_%d" % ["innen" if inside else "aussen", roundi(rad_to_deg(tilt)), roundi(rad_to_deg(look))]
				print("%s %s: %d Sichtlinien verdeckt" % ["ok  " if blocked == 0 else "FAIL", name_, blocked])
				ok = ok and blocked == 0
				if tilt == 0.0 and DisplayServer.get_name() != "headless":
					for i in 3:
						await process_frame
					await RenderingServer.frame_post_draw
					root.get_texture().get_image().save_png(out.path_join("heli_%s.png" % name_))
	print("RESULT %s" % ("pass" if ok else "FAIL"))
	quit(0 if ok else 1)


## Dreiecke aller sichtbaren Teile; durch Scheibe und Rotorschleier sieht man hindurch.
func _tris(ride: Node3D) -> PackedVector3Array:
	var tris := PackedVector3Array()
	for m: MeshInstance3D in ride.find_children("*", "MeshInstance3D", true, false):
		if m.is_visible_in_tree() and m.name not in ["Pane", "Haze"]:
			for v in m.mesh.get_faces():
				tris.append(m.global_transform * v)
	return tris


func _blocked(tris: PackedVector3Array, eye: Vector3, dir: Vector3) -> int:
	var side := dir.cross(Vector3.UP).normalized()
	var up := side.cross(dir)
	var count := 0
	for ring in 2:
		for n in 8:
			var a := TAU * n / 8.0
			var ray := (dir + (side * cos(a) + up * sin(a)) * tan(deg_to_rad(CLEAR * ring))).normalized()
			for t in range(0, tris.size(), 3):
				if Geometry3D.ray_intersects_triangle(eye, ray, tris[t], tris[t + 1], tris[t + 2]) != null:
					count += 1
					break
	return count
