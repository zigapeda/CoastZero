extends SceneTree
## Bilder voll besetzter Fahrzeuge ohne Server: sitzen die Figuren richtig im Modell?
## Aufruf: Godot --path client --script res://tests/crew_shots.gd -- ORDNER

const NAMES := {0: "boot", 1: "panzer", 2: "hubschrauber", 3: "flugzeug"}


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
	root.add_child(camera)
	camera.current = true
	for kind: int in NAMES:
		var car := Models.vehicle(kind)
		root.add_child(car)
		for seat in Game.SEATS.get(kind, []).size():  # Panzer: Besatzung unsichtbar im Inneren
			var stands: bool = kind == 0 and seat < 2
			var crew: bool = seat in [0, Game.gunner_seat(kind)]
			var aim := 0.0 if crew else (PI / 2 if seat % 2 == (0 if kind == 0 else 1) else -PI / 2)
			var man := Models.soldier(false, seat % 4, false, 0, not crew)
			car.add_child(man)
			var ledge := Game.on_ledge(kind, seat)
			if ledge:  # leicht schräg nach vorn gedreht
				aim = Game.ledge_aim(seat, aim * 0.6)
				(man.get_node("Body") as Models.SoldierRig).legs_turn = Game.ledge_side(seat) - aim
			man.transform = Transform3D(Basis(Vector3.UP, aim), Game.seat_place(kind, seat, aim))
			(man.get_node("Body") as Models.SoldierRig).animate(0.0, Vector3.ZERO, not stands, Models.SoldierRig.Mode.FOOT if stands else Models.SoldierRig.Mode.LEDGE if ledge else Models.SoldierRig.Mode.SIT)
		for view: Array in [["seite", Vector3(-6, 3.2, -4)], ["hinten", Vector3(2.5, 4.5, 7)], ["nah", Vector3(-3.3, 1.7, -2.2)]]:
			camera.look_at_from_position(view[1], Vector3(0, 1.1, 0))
			for i in 4:
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(out.path_join("%s_%s.png" % [NAMES[kind], view[0]]))
		car.queue_free()
		await process_frame
	quit()
