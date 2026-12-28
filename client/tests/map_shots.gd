extends SceneTree
## Bilder einer Map ohne Server, zum Vergleich mit docs/konzepte/.
## Aufruf: Godot --path client --script res://tests/map_shots.gd -- ORDNER MAP NAME:x,y,z:zx,zy,zz …
## (Kamerastandort und Blickziel; die Dateien heißen NAME.png)

func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var level := LevelData.load_map(args[1]) if args.size() > 2 else null
	if level == null:
		print("FAIL Aufruf: map_shots.gd -- ORDNER MAP NAME:x,y,z:x,y,z …")
		quit(2)
		return
	var started := Time.get_ticks_msec()
	var view := LevelView.new()
	root.add_child(view)
	view.build(level)
	view.set_goals(0, 1)
	# Fahrzeuge und Geschütze stellt sonst der Server auf; hier stehen sie an ihrem Startplatz.
	for v: Dictionary in level.vehicle_homes:
		if v.type != 8:
			var model := Models.vehicle(v.type)
			model.position = Vector3(v.x, maxf(level.floor_at(v.x, v.z, level.height(v.x, v.z)), 0.0), v.z)
			model.rotation.y = v.yaw
			root.add_child(model)
	print("Aufbau %d ms" % (Time.get_ticks_msec() - started))
	var camera := Camera3D.new()
	camera.fov = 78.0
	camera.near = 0.04
	camera.far = 600.0
	root.add_child(camera)
	camera.current = true
	for shot in args.slice(2):
		var p := shot.split(":")
		var from := p[1].split_floats(",")
		var to := p[2].split_floats(",")
		camera.look_at_from_position(Vector3(from[0], from[1], from[2]), Vector3(to[0], to[1], to[2]))
		for i in 4:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join(p[0] + ".png"))
		print("SHOT %s draw_calls=%d" % [p[0], Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
	quit()
