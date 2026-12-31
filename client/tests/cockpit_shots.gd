extends SceneTree
## Bilder aus dem Cockpit ohne Server: Ist der Zielbereich frei? Rot = Schusslinie in 60 m, gelb = in 150 m.
## Prüft auch, dass kein Teil des Flugzeugs den Kreis um das Fadenkreuz verdeckt.
## Aufruf: Godot --path client --script res://tests/cockpit_shots.gd -- ORDNER

## So viel Grad rund um die Schussrichtung bleiben frei.
const CLEAR := 6.0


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
	ground.position.y = -40.0
	ground.material_override = Models.material("olive")
	root.add_child(ground)
	var ok := true
	for view: Array in [["waagerecht", 0.0, 0.0], ["sturzflug", -1.2, 0.0], ["kurve", 0.0, 1.2]]:
		var plane := Models.vehicle(3)
		root.add_child(plane)
		plane.rotation = Vector3(view[1], 0.0, view[2])
		var body: Node3D = plane.get_node("Body")
		body.transform = Game.Fighter.stance(0.0)
		camera.global_transform = Game.Fighter.view(plane.transform, body.transform)
		Game.Fighter.show_cockpit(plane, true, 30.0, 90.0)
		var marks := Node3D.new()
		root.add_child(marks)
		var origin := Vector3(0, Game.MUZZLE_HEIGHT[3], 0)
		var dir := Game.dir_from(0.0, view[1])
		for mark: Array in [[60.0, "enemy"], [150.0, "brass"]]:
			Game.Fighter.ball(marks, mark[0] * 0.006, origin + dir * mark[0], mark[1])
		var blocked := _blocked(plane, camera.global_position, (origin + dir * 60.0 - camera.global_position).normalized())
		print("%s %s: %d Sichtlinien verdeckt" % ["ok  " if blocked == 0 else "FAIL", view[0], blocked])
		ok = ok and blocked == 0
		for i in 4:
			await process_frame
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(out.path_join("cockpit_%s.png" % view[0]))
		plane.free()
		marks.free()
	print("RESULT %s" % ("pass" if ok else "FAIL"))
	quit(0 if ok else 1)


## Sichtlinien in Ringen um die Schussrichtung, die ein sichtbares Teil des Flugzeugs trifft.
func _blocked(plane: Node3D, eye: Vector3, dir: Vector3) -> int:
	var tris := PackedVector3Array()
	for m: MeshInstance3D in plane.find_children("*", "MeshInstance3D", true, false):
		if m.is_visible_in_tree() and m.name not in ["Pane", "Haze"]:  # durch die Scheibe des Visiers und den Propellerschleier sieht man hindurch
			for v in m.mesh.get_faces():
				tris.append(m.global_transform * v)
	var side := dir.cross(Vector3.UP).normalized()
	var up := side.cross(dir)
	var count := 0
	for ring in 4:
		for n in 12:
			var a := TAU * n / 12.0
			var ray := (dir + (side * cos(a) + up * sin(a)) * tan(deg_to_rad(CLEAR * ring / 3.0))).normalized()
			for t in range(0, tris.size(), 3):
				if Geometry3D.ray_intersects_triangle(eye, ray, tris[t], tris[t + 1], tris[t + 2]) != null:
					count += 1
					break
	return count
