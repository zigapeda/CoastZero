extends "res://tests/gear_probe.gd"
## Ausfall, Aufgeben, Einstiegskarte und Schadenszahlen mit echten Eingaben.
## Aufruf: ... -- --connect=IP:PORT --input-test=death   (Server mit --difficulty 4, coast)

var _fake_done := 0
## Karte ohne echten Ausfall zeigen (nur Anzeige).
var _fake_dead := false


func _process(_delta: float) -> void:
	if _fake_done > 0 and not game.latest.is_empty():
		game.latest.done = _fake_done
	if _fake_dead and not game.latest.is_empty():
		game.me.alive = false
		game.me.down = 0.0
		game.me.respawn = 0.0


func _move_forward_until_down() -> void:
	_key(KEY_W, true)
	_button(MOUSE_BUTTON_LEFT, true)
	var waited := 0.0
	var stalls := 0
	var last: Vector3 = game.me.pos
	while game.alive() and waited < 40.0:
		await _wait(0.5)
		waited += 0.5
		if game.alive() and game.me.pos.distance_to(last) < 0.4:  # Hängt an einer Panzersperre: abwechselnd zu beiden Seiten vorbei, jedes Mal weiter.
			stalls += 1
			var side := KEY_A if stalls % 2 == 1 else KEY_D
			_key(side, true)
			await _wait(0.4 * stalls)
			_key(side, false)
			waited += 0.4 * stalls
		last = game.me.pos
	_button(MOUSE_BUTTON_LEFT, false)
	_key(KEY_W, false)


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.substr(8)
	await _wait(2.0)
	_check(game.alive(), "am Leben")
	if not game.level.vehicle_homes.any(func(v: Dictionary) -> bool: return v.type == 0):
		await _map_only()
		return
	var foe := -1
	for id: int in game.latest.entities:
		if game.latest.entities[id].foe:
			foe = id
	var aim := game.camera.position + Game.dir_from(game.yaw, 0.0) * 14.0
	game._on_event({"id": 0, "type": Game.EV_HIT, "a": foe, "b": game.my_id, "value": 26, "head": false, "from": game.camera.position, "to": aim})
	game._on_event({"id": 0, "type": Game.EV_HIT, "a": foe, "b": game.my_id, "value": 42, "head": true, "from": game.camera.position, "to": aim + Vector3(1.5, 0, 0)})
	_check(game.damage_numbers.size() == 2 and game.hit_t > 0.0, "Treffer zeigt Zahl und Marker")
	await _wait(0.12)
	await _shot("schaden")
	await _wait(1.0)
	_check(game.damage_numbers.is_empty(), "Zahlen verschwinden")

	if not await _board_landing_boat() or not await _land_at_beach():
		_finish()
		return
	game.yaw = -PI / 2.0 if game.me.pos.x < -6.0 else PI / 2.0
	_key(KEY_W, true)
	var waited := 0.0
	while game.alive() and absf(game.me.pos.x + 6.0) > 1.0 and waited < 12.0:
		await _wait(0.1)
		waited += 0.1
	_key(KEY_W, false)
	game.yaw = 0.0
	await _move_forward_until_down()
	await _wait(0.5)
	_check(not game.alive() and game.down() and not game.deploying() and game.me.down > 15.0, "liegt nach dem Ausfall am Boden")
	await _shot("am_boden")
	var before: Vector3 = game.camera.global_position
	var body: float = game.latest.entities[game.my_id].yaw
	var turn := InputEventMouseMotion.new()
	turn.relative = Vector2(500, 0)
	turn.screen_relative = turn.relative
	Input.parse_input_event(turn)
	await _wait(0.6)
	_check(before.distance_to(game.camera.global_position) > 1.0 and is_equal_approx(body, game.latest.entities[game.my_id].yaw), "Umschauen führt die Kamera um die Figur, ohne sie zu drehen")
	await _shot("am_boden_umgeschaut")
	_key(KEY_SPACE, true)
	await _wait(0.15)
	_key(KEY_SPACE, false)
	await _wait(0.4)
	_check(game.down(), "kurzes Antippen gibt nicht auf")
	_key(KEY_SPACE, true)
	await _wait(0.9)
	_key(KEY_SPACE, false)
	_check(game.deploying() and game.camera.projection == Camera3D.PROJECTION_ORTHOGONAL, "Leertaste halten öffnet die Karte")
	_check(game.spawn_points().size() == 2, "ohne erobertes Ziel gibt es nur Träger und Kriegsschiff")
	await _shot("karte_basis")
	_fake_done = 3
	await _wait(0.3)
	_check(game.spawn_points().size() == 4, "eroberte Ziele kommen dazu")
	await _shot("karte_ziele")
	_fake_done = 0
	await _wait(7.0)
	_check(game.deploying() and game.me.respawn == 0.0, "ohne Wahl kein Einstieg")
	# Klick auf den Punkt in Fensterkoordinaten, wie von der Maus.
	var at: Vector2 = game.hud._screen(game.hud._canvas, game.spawn_points()[0].pos)
	_check(game.spawn_points()[0].id == Game.SECOND_BASE, "das Kriegsschiff ist wählbar")
	for down_: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down_
		e.position = get_viewport().get_screen_transform() * at
		e.global_position = e.position
		Input.parse_input_event(e)
	await _wait(0.5)
	_check(game.alive() and game.me.pos.z > 120.0 and game.me.pos.x > 30.0, "Klick auf das Kriegsschiff steigt dort ein")
	_check(game.camera.projection == Camera3D.PROJECTION_PERSPECTIVE and game.view.env.fog_enabled and game.spawn_choice == 0, "Karte ist wieder zu")
	_finish()


## Auf Raster-Maps liegt der erste Gegner nicht in Laufrichtung; hier zählt nur die Karte.
func _map_only() -> void:
	_fake_dead = true
	_fake_done = 7
	await _wait(0.5)
	# Jedes Serverpaket stellt für ein Bild den echten Zustand her; ein Bild mit offener Karte abwarten.
	for i in 60:
		await get_tree().process_frame
		if game.deploying() and game.camera.projection == Camera3D.PROJECTION_ORTHOGONAL and game.camera.position.y == 200.0:
			break
	var seen := get_viewport().get_visible_rect().grow(-30)
	_check(game.deploying() and game.spawn_points().size() == 4, "Karte mit Basis und drei Zielen")
	for p in game.spawn_points():
		var at: Vector2 = game.hud._screen(game.hud._canvas, p.pos)
		_check(seen.has_point(at) and game.hud.spawn_at(at) == p.id, "%s liegt im Bild und ist anklickbar" % p.name)
	await _shot("karte_raster")
	_finish()
