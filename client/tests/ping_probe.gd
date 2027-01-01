extends "res://tests/naval_probe.gd"
## Zwei Mitspieler und die Marken: Der Sanitäter fordert mit T Schiffsartillerie an, der andere am Steuer des
## Kreuzers visiert die Marke an und feuert.
## Aufruf: ... -- --connect=IP:PORT --class=medic|sniper --input-test=ping [--shots=ORDNER]   (Server mit --map coast --bots off)

const Pings := preload("res://scripts/pings.gd")


## Wählt im runden Menü ein Feld: T halten, Maus dorthin, loslassen.
func _pick(kind: int, shot := "") -> void:
	_key(KEY_T, true)
	await _wait(0.2)
	_check(game.pings.open, "T öffnet das runde Menü")
	var n := game.pings.entries.find_custom(func(e: Dictionary) -> bool: return e.kind == kind)
	_mouse(Vector2.from_angle(-PI / 2.0 + TAU * n / game.pings.entries.size()) * 110.0)
	await _wait(0.2)
	_check(n >= 0 and game.pings.chosen() == n and game.pings.entries[n].usable, "die Maus wählt das Feld")
	if not shot.is_empty():
		await _shot(shot)
	_key(KEY_T, false)
	await _wait(0.4)
	_check(not game.pings.open, "Loslassen schließt das Menü")


func _until(done: Callable, secs: float) -> bool:
	var end := Time.get_ticks_msec() + int(secs * 1000.0)
	while not done.call() and Time.get_ticks_msec() < end:
		await get_tree().process_frame
	return done.call()


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.substr(8)
	await _wait(2.0)
	if game.me.cls == 2:
		await _caller()
	else:
		await _captain()
	_finish()


func _caller() -> void:
	game.yaw = PI  # zur See, auf der Landseite steht die Brücke des Trägers
	game.pitch = 0.6
	await _wait(0.2)
	_key(KEY_T, true)
	await _wait(0.2)
	_check(game.pings.open and game.pings.entries.all(func(e: Dictionary) -> bool: return not e.usable), "in den Himmel geht keine Marke")
	_button(MOUSE_BUTTON_RIGHT, true)
	_button(MOUSE_BUTTON_RIGHT, false)
	await _wait(0.2)
	_key(KEY_T, false)
	_check(not game.pings.open, "Rechtsklick bricht ab")
	_check(await _until(func() -> bool: return Pings.readers(game, Pings.CRUISER) == 1, 60.0), "der Kreuzer hat einen Kapitän")
	game.pitch = -0.035
	game.yaw = 0.0
	await _wait(0.3)
	var yaw := game.yaw
	await _pick(Pings.CRUISER, "ping_menue")
	_check(is_equal_approx(yaw, game.yaw), "der Blick dreht sich dabei nicht")
	_check(game.latest.pings.size() == 1 and game.latest.pings[0].pos.distance_to(game.ping_at) < 0.1, "eigene Marke steht am anvisierten Ort (%s)" % game.ping_at)
	await _shot("ping_eigene")
	# Mit dem Rufer verschwände seine Marke.
	await _until(func() -> bool: return Pings.readers(game, Pings.CRUISER) == 0, 50.0)


func _captain() -> void:
	game.wanted_class = 0
	await _wait(1.0)
	game.choose_spawn(Game.SECOND_BASE)
	await _until(func() -> bool:
		game.press("confirm")
		return game.alive(), 20.0)
	await _wait(0.5)
	await _walk(Vector2(37.4, game._pred.y))
	await _walk(Vector2(37.4, 233.0))
	await _walk(Vector2(42.4, 233.0))
	await _tap(KEY_E)
	await _wait(0.5)
	_check(game.captain(), "am Steuer des Kreuzers")
	_check(await _until(func() -> bool: return not game.latest.pings.is_empty(), 20.0), "die Marke erscheint beim Kapitän")
	if not game.captain() or game.latest.pings.is_empty():
		return
	var ping: Dictionary = game.latest.pings[0]
	_check(ping.kind == Pings.CRUISER and ping.owner != game.my_id, "sie fordert Schiffsartillerie an")
	await _shot("ping_kapitaen")
	await _pick(Pings.AIM)
	var naval := game.naval
	var off := func() -> float: return Vector2(naval.target.x - ping.pos.x, naval.target.z - ping.pos.z).length()
	_check(game.pings.locked == ping.id and naval.lob and off.call() < 1.5, "die Zielkarte liegt auf der Marke (%.1f m daneben)" % off.call())
	var from: Vector3 = game.my_vehicle().pos
	_key(KEY_W, true)
	await _wait(3.0)
	_key(KEY_W, false)
	_check(from.distance_to(game.my_vehicle().pos) > 3.0 and off.call() < 1.5, "auch nach %.0f m Fahrt (%.1f m daneben)" % [from.distance_to(game.my_vehicle().pos), off.call()])
	_check(await _until(func() -> bool: return naval.guns.any(func(gun: Dictionary) -> bool: return gun.get("ready", false)) and naval.guns.all(func(gun: Dictionary) -> bool: return gun.ready or not gun.reach), 20.0), "die Türme zeigen auf die Marke")
	await _wait(0.5)
	await _shot("ping_zielkarte")
	_check(naval.fired.is_empty(), "von selbst fällt kein Schuss")
	for i in 4:  # Das Schiff treibt noch; ein Klick, während die Türme nachdrehen, verfällt.
		if naval.fired.is_empty():
			await _click(0.6)
	_check(not naval.fired.is_empty() and naval.fired[0].at.distance_to(ping.pos) < 6.0, "Linksklick feuert auf die Marke")
	_button(MOUSE_BUTTON_RIGHT, true)
	_button(MOUSE_BUTTON_RIGHT, false)
	await _wait(0.4)
	_check(game.pings.locked == 0 and not naval.lob, "Rechtsklick löst die Marke")
