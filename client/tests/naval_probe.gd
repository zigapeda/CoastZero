extends "res://tests/gear_probe.gd"
## Prüft die Zielkarte des Kreuzers: ans Steuer gehen, mit der rechten Maustaste öffnen, Ziel verschieben, Bogenschuss.
## Aufruf: ... -- --connect=IP:PORT --class=rifle --input-test=naval [--shots=ORDNER]   (Server mit --map coast --bots off)


func _mouse(by: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.relative = by
	e.screen_relative = by
	Input.parse_input_event(e)


func _walk(to: Vector2, near := 0.6) -> void:
	var until := Time.get_ticks_msec() + 12000
	_key(KEY_W, true)
	while game._pred.distance_to(to) > near and Time.get_ticks_msec() < until:
		game.yaw = atan2(-(to.x - game._pred.x), -(to.y - game._pred.y))
		await get_tree().physics_frame
	_key(KEY_W, false)


var _starts: Array[float] = []


## Merkt sich, wie weit neben einer Rohrmündung jede Granate im ersten Bild zu sehen ist.
func _watch_muzzles() -> void:
	var ship: Node3D = game._vehicles[game.me.vehicle]
	var view: SubViewport
	var eye: Camera3D
	if not _shots.is_empty():
		view = SubViewport.new()
		view.size = Vector2i(1400, 700)
		view.world_3d = game.get_viewport().find_world_3d()
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(view)
		eye = Camera3D.new()
		view.add_child(eye)
		eye.far = 2000.0
		eye.make_current()
	var seen := {}
	var frames := 0
	for i in 90:
		await get_tree().process_frame
		for id: int in game._devices:
			if game._devices[id].type != Game.DEV_SHELL or seen.has(id):
				continue
			seen[id] = true
			var at: Vector3 = game._devices[id].node.global_position
			var away := INF
			for name: String in ["Turret", "Turret2"]:
				for x: float in [-0.5, 0.5]:
					var tip: Vector3 = (ship.get_node("Body/%s/Gun" % name) as Node3D).global_transform * Vector3(x, 0, -5.0)
					if at.distance_to(tip) < away:
						away = at.distance_to(tip)
						if eye != null:
							var ahead: Vector3 = -(ship.get_node("Body/" + name) as Node3D).global_basis.z
							eye.look_at_from_position(tip + ahead.cross(Vector3.UP) * 14.0 + Vector3.UP * 2.0, tip)
			_starts.append(snappedf(away, 0.01))
		if view != null and not seen.is_empty() and frames < 4:
			await RenderingServer.frame_post_draw
			view.get_texture().get_image().save_png(_shots.path_join("muendung_%d.png" % frames))
			frames += 1
	if view != null:
		view.queue_free()


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.substr(8)
	await _wait(2.0)
	# Klassenwechsel, um auf dem Kreuzer neu einzusteigen.
	game.wanted_class = 1
	await _wait(1.0)
	game.choose_spawn(Game.SECOND_BASE)
	var until := Time.get_ticks_msec() + 20000
	while not game.alive() and Time.get_ticks_msec() < until:
		game.press("confirm")
		await _wait(0.5)
	await _wait(0.5)
	await _walk(Vector2(37.4, game._pred.y))
	await _walk(Vector2(37.4, 233.0))
	await _walk(Vector2(42.4, 233.0))
	await _tap(KEY_E)
	await _wait(0.5)
	_check(game.captain(), "am Steuer des Kreuzers (%s)" % game._pred)
	if not game.captain():
		_finish()
		return
	game.yaw = 0.5
	game.pitch = -0.08
	await _wait(1.0)
	var naval := game.naval
	_check(not naval.lob and naval.target != Vector3.ZERO, "kleine Zielkarte zeigt das Fadenkreuz (%s)" % naval.target)
	await _shot("zielkarte_klein")
	var before := naval.target
	_button(MOUSE_BUTTON_RIGHT, true)
	await _wait(0.3)
	_check(naval.lob and naval.target.distance_to(before) < 3.0, "Zielkarte öffnet am selben Ziel (%.1f m daneben)" % naval.target.distance_to(before))
	var ship: Vector3 = game.my_vehicle().pos
	for i in 200:
		if Vector2(naval.target.x - ship.x, naval.target.z - ship.z).length() > 215.0:
			break
		_mouse(Vector2(0, -8))
		await get_tree().process_frame
		await get_tree().process_frame
	var far := Vector2(naval.target.x - ship.x, naval.target.z - ship.z).length()
	_check(far > 210.0 and far < 240.0, "Maus vor schiebt das Ziel weiter weg (%.0f m)" % far)
	until = Time.get_ticks_msec() + 12000
	while not naval.guns.all(func(gun: Dictionary) -> bool: return gun.ready or not gun.reach) and Time.get_ticks_msec() < until:
		await get_tree().process_frame
	await _wait(0.5)
	await _shot("zielkarte_gross")
	var started := Time.get_ticks_usec()
	for i in 80:
		naval.update(game.level, ship, game.my_vehicle().yaw, [0.0, 0.0], Game.CRUISER_EYE, game.yaw, game.pitch, 0.0)
	print("Zielrechnung %.2f ms je Bild (Bogen)" % ((Time.get_ticks_usec() - started) / 80000.0))
	await _wait(0.3)
	var spread: float = naval.guns.map(func(gun: Dictionary) -> float: return gun.get("spread", 0.0)).max()
	var landing: Array = naval.guns.filter(func(gun: Dictionary) -> bool: return gun.reach).map(func(gun: Dictionary) -> Vector3: return gun.at)
	_watch_muzzles()
	await _click()
	await _wait(1.0)
	_check(_starts.size() == landing.size() and _starts.all(func(d: float) -> bool: return d < 1.0), "Granaten kommen aus den Rohren (%s m neben der Mündung)" % str(_starts))
	# Weiterzielen: Der Kreis des Schusses bleibt stehen.
	for i in 6:
		_mouse(Vector2(14, 8))
		await get_tree().process_frame
		await get_tree().process_frame
	await _wait(0.5)
	_check(naval.fired.size() == landing.size(), "Streukreis des Schusses bleibt stehen")
	var rings: Array = naval.fired.duplicate()
	await _shot("zielkarte_flug")
	_check(game.me.cooldown > 6.0 and game.me.cooldown < Game.CRUISER_RELOAD, "lädt nach (noch %.1f s)" % game.me.cooldown)
	until = Time.get_ticks_msec() + 9000
	while naval.hits.size() < landing.size() and Time.get_ticks_msec() < until:
		await get_tree().process_frame
	await _shot("zielkarte_einschlag")
	var off := 0.0
	for hit in naval.hits:
		off = maxf(off, rings.map(func(ring: Dictionary) -> float: return Vector2(ring.at.x - hit.at.x, ring.at.z - hit.at.z).length()).min())
	_check(naval.hits.size() == landing.size() and not landing.is_empty() and off < spread + 1.0, "%d Einschläge im Streukreis (%.1f m daneben, Kreis %.1f m)" % [naval.hits.size(), off, spread])
	# Anzeige der Sperre: ein gedachtes HQ neben dem Ziel, dann darüber
	_check(not naval.closed, "ohne HQ ist nichts gesperrt")
	var at := naval.target
	game.level.hqs.assign([{"team": 1, "area": Rect2(at.x + 12.0, at.z - 60.0, 78.0, 70.0)}])
	await _wait(0.3)
	_check(not naval.closed, "neben dem HQ ist der Schuss frei")
	game.level.hqs[0].area = Rect2(at.x - 5.0, at.z - 60.0, 95.0, 70.0)
	await _wait(0.3)
	_check(naval.closed, "im HQ ist der Schuss gesperrt")
	await _shot("zielkarte_hq")
	game.level.hqs.clear()
	_button(MOUSE_BUTTON_RIGHT, false)
	await _wait(0.3)
	_check(not naval.lob, "Loslassen schließt die Zielkarte")
	started = Time.get_ticks_usec()
	for i in 80:
		naval.update(game.level, ship, game.my_vehicle().yaw, [0.0, 0.0], Game.CRUISER_EYE, game.yaw, game.pitch, 0.0)
	print("Zielrechnung %.2f ms je Bild (Blick)" % ((Time.get_ticks_usec() - started) / 80000.0))
	await _flak()
	_finish()


## Bordflak: mit F3 und F2 ans Geschütz, feuern, über die Mittellinie schweigt sie, F1 zurück ans Steuer.
func _flak() -> void:
	for seat in [2, 1]:
		await _tap(KEY_F1 + seat)
		await _wait(0.5)
		var ship: Dictionary = game.my_vehicle()
		_check(game.me.seat == seat and not game.captain(), "Platz F%d ist die Flak" % (seat + 1))
		var abeam: float = ship.yaw + (PI / 2.0 if seat == 1 else -PI / 2.0)
		game.yaw = abeam + 0.4
		game.pitch = 0.35
		_button(MOUSE_BUTTON_LEFT, true)
		var fired := 0.0
		for i in 30:
			await get_tree().physics_frame
			fired = maxf(fired, game.me.cooldown)
		await _shot("flak_%d" % seat)
		_check(fired > 0.05 and not game.off_arc(), "Flak %d feuert (%.1f s)" % [seat, fired])
		var gun := game._vehicles[game.me.vehicle].get_node("Body/Flak%d/Gun" % seat) as Node3D
		var off := (-gun.global_basis.z).angle_to(Game.dir_from(game.yaw, game.pitch))
		_check(off < 0.05, "Rohre zeigen zum Fadenkreuz (%.3f rad)" % off)
		game.yaw = abeam + PI
		await _wait(0.6)
		_check(game.off_arc() and game.me.cooldown < 0.05, "über die Mittellinie schweigt sie")
		_button(MOUSE_BUTTON_LEFT, false)
		game.yaw = abeam
		game.inside = true
		await _wait(0.4)
		await _shot("flak_%d_innen" % seat)
		game.inside = false
	await _tap(KEY_F1)
	await _wait(0.5)
	_check(game.captain(), "F1 führt zurück ans Steuer")
