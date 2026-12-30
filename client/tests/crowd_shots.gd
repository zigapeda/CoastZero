extends SceneTree
## Bilder zur Frage, wie voll eine Map wird: je Besetzung drei Zeitpunkte von oben und aus Augenhöhe.
## Die Aufstellungen stammen aus server/examples/crowd.rs.   Alles zusammen: tools/crowd_shots.sh
## Aufruf: Godot --path client --script res://tests/crowd_shots.gd -- DATENORDNER BILDORDNER MAP …

const TOP := Vector2i(900, 900)
const EYE := Vector2i(900, 506)
const HEAD := 44
const BLUE := Color("3aa0ff")
const RED := Color("ff3b30")


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	for map in args.slice(2):
		var port := SubViewport.new()
		port.msaa_3d = Viewport.MSAA_4X
		port.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		port.own_world_3d = true
		root.add_child(port)
		var view := LevelView.new()
		port.add_child(view)
		view.build(LevelData.load_map(map))
		for crowd: String in ["64", "16"]:
			var path := args[0].path_join("%s-%s.txt" % [map, crowd])
			var frames := _read(path)
			if frames.is_empty():
				print("FAIL ", path)
				quit(1)
				return
			var sheet := Image.create(TOP.x * frames.size(), HEAD * 2 + TOP.y + EYE.y, false, Image.FORMAT_RGB8)
			for i in frames.size():
				var f: Dictionary = frames[i]
				var title := "%s · %s Figuren · nach %d s" % [LevelData.TITLES[map].get_slice(" – ", 0), crowd, f.secs]
				var alive: Array = f.men.filter(func(m: Dictionary) -> bool: return m.alive)
				var blue: int = alive.filter(func(m: Dictionary) -> bool: return m.team == 0).size()
				var top := await _shot(port, view, f, true, "%s · %d Menschen, %d Bots am Leben" % [title, blue, alive.size() - blue] + (" · gewonnen" if f.won else ""))
				var eye := await _shot(port, view, f, false, "Belebtester Blick eines Spielers: %d Figuren in Sichtlinie" % f.seen if f.who >= 0 else "Kein freier Blick: alle stehen dicht beisammen")
				if f.who < 0:
					eye.fill_rect(Rect2i(0, HEAD, EYE.x, EYE.y), Color("14181c"))
				sheet.blit_rect(top, Rect2i(Vector2i.ZERO, top.get_size()), Vector2i(TOP.x * i, 0))
				sheet.blit_rect(eye, Rect2i(Vector2i.ZERO, eye.get_size()), Vector2i(TOP.x * i, HEAD + TOP.y))
				if f.secs == 90:
					top.save_jpg(args[1].path_join("%s-%s-oben.jpg" % [map, crowd]), 0.88)
			sheet.save_jpg(args[1].path_join("%s-%s.jpg" % [map, crowd]), 0.88)
			print("SHOT %s-%s" % [map, crowd])
		port.queue_free()
		await process_frame
	quit()


func _read(path: String) -> Array[Dictionary]:
	var frames: Array[Dictionary] = []
	for line in FileAccess.get_file_as_string(path).split("\n", false):
		var p := line.split(" ")
		match p[0]:
			"frame":
				frames.append({"secs": int(p[1]), "ours": int(p[2]), "open": int(p[3]), "neutral": int(p[4]), "won": p[5] == "1", "men": [], "cars": [], "seen": 0, "cam": Vector3.ZERO, "yaw": 0.0, "who": -1})
			"cam":
				frames[-1].merge({"cam": _v(p, 1), "yaw": float(p[4]), "seen": int(p[5]), "who": int(p[6])}, true)
			"man":
				frames[-1].men.append({"id": int(p[1]), "team": int(p[2]), "class": int(p[3]), "pos": _v(p, 4), "yaw": float(p[7]), "alive": p[8] == "1", "rides": p[9] == "1", "stance": int(p[10])})
			"car":
				frames[-1].cars.append({"kind": int(p[1]), "pos": _v(p, 2), "yaw": float(p[5]), "pitch": float(p[6]), "roll": float(p[7])})
	return frames


func _v(p: PackedStringArray, at: int) -> Vector3:
	return Vector3(float(p[at]), float(p[at + 1]), float(p[at + 2]))


func _shot(port: SubViewport, view: LevelView, f: Dictionary, top: bool, title: String) -> Image:
	var size := TOP if top else EYE
	port.size = size + Vector2i(0, HEAD)
	view.set_goals(f.ours, f.open, f.neutral)
	view.clouds.visible = not top
	view.env.fog_enabled = not top
	var level := view.level
	var stage := Node3D.new()
	port.add_child(stage)
	for c: Dictionary in f.cars:
		var car := Models.vehicle(c.kind, "ally")
		stage.add_child(car)
		car.position = c.pos
		car.rotation = Vector3(c.pitch, c.yaw, c.roll)
	for m: Dictionary in f.men:
		if top or not m.alive or m.rides or m.id == f.who:
			continue
		var man := Models.soldier(m.team != 0, m.class, false, 0, true, 0, level.camo())
		stage.add_child(man)
		man.position = m.pos
		man.rotation.y = m.yaw
		for i in 10:
			(man.get_child(0) as Models.SoldierRig).animate(1.0 / 30.0, Vector3.ZERO, m.stance == 1, Models.SoldierRig.Mode.PRONE if m.stance == 2 else Models.SoldierRig.Mode.FOOT)
	var camera := Camera3D.new()
	port.add_child(camera)
	var middle := Vector2(level.xmin + level.xmax, level.zmin + level.zmax) / 2.0
	var extent := maxf(level.xmax - level.xmin, level.zmax - level.zmin)
	if top:
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		# Die Kopfzeile liegt über dem Bild: Der Ausschnitt ist um sie höher und nach oben verschoben.
		camera.size = extent * port.size.y / size.y
		camera.near = 1.0
		camera.far = 600.0
		camera.position = Vector3(middle.x, 300.0, middle.y - extent * HEAD / size.y / 2.0)
		camera.rotation.x = -PI / 2.0
	else:
		camera.fov = 78.0
		camera.near = 0.05
		camera.far = 900.0
		camera.position = f.cam
		camera.rotation.y = f.yaw
	camera.current = true
	var sheet := Control.new()
	sheet.size = port.size
	port.add_child(sheet)
	var spot := func(at: Vector3) -> Vector2: return (Vector2(at.x, at.z) - middle) / extent * size.x + Vector2(size) / 2.0 + Vector2(0, HEAD)
	sheet.draw.connect(func() -> void:
		var font := ThemeDB.fallback_font
		if top:
			for i in level.objectives.size():
				var o: Dictionary = level.objectives[i]
				var p: Vector2 = spot.call(Vector3(o.x, 0, o.z))
				var open: bool = f.open & (1 << i)
				sheet.draw_arc(p, float(o.radius) / extent * size.x, 0, TAU, 64, Color.YELLOW if open else Color(1, 1, 1, 0.45), 3.0 if open else 2.0, true)
				sheet.draw_string_outline(font, p + Vector2(-9, 10), level.labels[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 28, 8, Color.BLACK)
				sheet.draw_string(font, p + Vector2(-9, 10), level.labels[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 28)
			for m: Dictionary in f.men:
				if m.alive:
					var p: Vector2 = spot.call(m.pos)
					sheet.draw_circle(p, 7.0, Color.BLACK)
					sheet.draw_circle(p, 5.5, BLUE if m.team == 0 else RED)
		sheet.draw_rect(Rect2(0, 0, size.x, HEAD), Color("14181c"))
		sheet.draw_string(font, Vector2(14, 30), title, HORIZONTAL_ALIGNMENT_LEFT, size.x - 28, 22))
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := port.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	for node: Node in [stage, camera, sheet]:
		node.queue_free()
	await process_frame
	return image
