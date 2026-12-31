extends "res://tests/gear_probe.gd"
## Prüft das Beiboot: Es hängt am Kreuzer, fährt mit, fällt beim Losfahren ins Wasser und löst sich.
## Aufruf: ... -- --connect=IP:PORT --class=rifle --input-test=davit [--shots=ORDNER]   (Server mit --map coast oder insel, --bots off)

var _ship := -1
var _boat := -1


func _local(at: Vector2) -> Vector2:
	var v: Dictionary = game.latest.vehicles[_ship]
	var p := Vector3(at.x - v.pos.x, 0, at.y - v.pos.z).rotated(Vector3.UP, -v.yaw)
	return Vector2(p.x, p.z)


## Geradeaus zu einer Stelle an Deck, auch wenn das Schiff fährt.
func _go(to: Vector2) -> void:
	var until := Time.get_ticks_msec() + 12000
	_key(KEY_W, true)
	while _local(game._pred).distance_to(to) > 0.6 and Time.get_ticks_msec() < until:
		var way := (to - _local(game._pred))
		game.yaw = atan2(-way.x, -way.y) + game.latest.vehicles[_ship].yaw
		await get_tree().physics_frame
	_key(KEY_W, false)


## So weit liegt das gezeichnete Boot neben seinem Platz am gezeichneten Schiff.
func _off() -> float:
	var ship: Node3D = game._vehicles[_ship]
	return (ship.position + (game.level.davits[_boat].at as Vector3).rotated(Vector3.UP, ship.rotation.y)).distance_to(game._vehicles[_boat].position)


func _view(file: String) -> void:
	if _shots.is_empty() or DisplayServer.get_name() == "headless":
		return
	var view := SubViewport.new()
	view.size = Vector2i(1280, 720)
	view.world_3d = game.get_viewport().find_world_3d()
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(view)
	var eye := Camera3D.new()
	view.add_child(eye)
	eye.far = 2000.0
	var ship: Node3D = game._vehicles[_ship]
	var at: Vector3 = game.level.davits[_boat].at
	eye.look_at_from_position(ship.transform * (at + Vector3(signf(at.x) * 9.0, 3.2, -10.0)), ship.transform * at)
	eye.make_current()
	for i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	view.get_texture().get_image().save_png(_shots.path_join(file + ".png"))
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
	_ship = game.level.deck_under(game._pred, game._feet).get("cruiser", -1)
	for id: int in game.level.davits:
		if game.level.davits[id].ship == _ship:
			_boat = id
	_check(_boat >= 0, "auf Kreuzer %d mit Boot %d" % [_ship, _boat])
	if _boat < 0:
		_finish()
		return
	var falls: Node3D = game._vehicles[_ship].get_node("Falls%d" % _boat)
	_check(falls.visible and _off() < 0.01, "Boot hängt am Liegeplatz (%.2f m daneben)" % _off())
	await _view("boot_haengt")
	var side := signf(_local(game._pred).x)
	await _go(Vector2(side * 6.0, _local(game._pred).y))
	await _go(Vector2(side * 6.0, -4.2))
	await _go(Vector2(0.6, -3.6))
	await _tap(KEY_E)
	await _wait(0.5)
	_check(game.captain(), "am Steuer (%s)" % _local(game._pred))
	var start: Vector3 = game.latest.vehicles[_ship].pos
	_key(KEY_W, true)
	var worst := 0.0
	for i in 60 * 7:
		await get_tree().process_frame
		worst = maxf(worst, _off())
	_key(KEY_W, false)
	var way: float = game.latest.vehicles[_ship].pos.distance_to(start)
	_check(way > 8.0 and worst < 0.01 and falls.visible, "Boot fährt %.0f m mit (%.2f m daneben)" % [way, worst])
	await _view("boot_faehrt_mit")
	await _tap(KEY_E)
	await _wait(0.3)
	var at: Vector3 = game.level.davits[_boat].at
	var rail := signf(at.x) * 7.3
	await _go(Vector2(rail * 0.82, -4.2))
	await _go(Vector2(rail, at.z))
	await _shot("boot_vom_deck")
	await _tap(KEY_E)
	await _wait(0.5)
	_check(game.me.in_vehicle and game.me.vehicle == _boat and falls.visible, "vom Deck ins hängende Boot gestiegen")
	await _shot("boot_an_bord")
	_key(KEY_W, true)
	await _wait(0.45)
	await _view("boot_faellt")
	await _wait(3.0)
	_key(KEY_W, false)
	var v: Dictionary = game.latest.vehicles[_boat]
	_check(not falls.visible and v.pos.y < 0.05 and _off() > 8.0, "Boot im Wasser und gelöst (Höhe %.2f, %.0f m weg)" % [v.pos.y, _off()])
	await _view("boot_weg")
	_finish()
