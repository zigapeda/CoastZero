extends "res://tests/gear_probe.gd"
## Läuft als Verteidiger vom eigenen Ziel zu dessen Schränken und benutzt sie mit E.
## Aufruf: ... -- --connect=IP:PORT --class=rifle --input-test=locker [--shots=ORDNER]   (Server mit --map coast:back --bots off)


func _spot() -> Vector2:
	return game._pred


## Geradeaus zu einem Punkt, an Hindernissen seitlich vorbei; true, wenn er ankommt.
func _walk_to(goal: Vector2, near: float) -> bool:
	var until := Time.get_ticks_msec() + 25000
	var last := Vector2.INF
	var side := KEY_D
	_key(KEY_W, true)
	while Time.get_ticks_msec() < until and _spot().distance_to(goal) > near:
		var way := goal - _spot()
		game.yaw = atan2(-way.x, -way.y)
		if last.distance_to(_spot()) < 0.3:
			_key(side, true)
			await _wait(0.8)
			_key(side, false)
			side = KEY_A if side == KEY_D else KEY_D
		last = _spot()
		await _wait(0.1)
	_key(KEY_W, false)
	await _wait(0.3)
	return _spot().distance_to(goal) <= near + 0.8


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.substr(8)
	await _wait(2.0)
	_check(game.connected and game.alive(), "verbunden und im Einsatz")
	var mine := []
	for i in game.level.lockers.size():
		var l: Dictionary = game.level.lockers[i]
		if Vector2(l.pos.x, l.pos.z).distance_to(_spot()) < 40.0 and game.locker_open(i):
			mine.append(i)
	_check(mine.size() == 2, "Am eigenen Ziel sind beide Schränke offen")
	for i: int in mine:
		var l: Dictionary = game.level.lockers[i]
		var out := Vector2(-sin(l.yaw), -cos(l.yaw))
		var middle := Vector2(l.pos.x, l.pos.z)
		_check(await _walk_to(middle + out * 4.0, 1.2) and await _walk_to(middle + out * 1.2, 0.4), "Der Weg zum Schrank ist frei")
		game.pitch = -0.1
		game.yaw = atan2(-(middle - _spot()).x, -(middle - _spot()).y)
		await _wait(0.2)
		_check(game.locker_in_reach() == i, "Vor dem Schrank erscheint der Hinweis")
		var name := "schrank_%s" % ("heilung" if l.medical else "munition")
		await _shot(name)
		if not l.medical:
			await _click(0.6)
			await _tap(KEY_R)
			await _wait(0.4)
			await _tap(KEY_E)
			await _wait(0.4)
			_check(game.me.work == 1 and game.me.reload > 0 and not is_instance_valid(game.sound._grab_voice), "Beim Nachladen wartet das Kramen")
			var until := Time.get_ticks_msec() + 4000
			while game.me.reload > 0 and Time.get_ticks_msec() < until:
				await _wait(0.05)
			await _wait(0.3)
			_check(is_instance_valid(game.sound._grab_voice) and game.sound._grab_voice.playing, "Nach dem Nachladen beginnt es")
			await _wait(2.8)
			await _click(0.6)
			await _tap(KEY_R)
			await _wait(3.0)
			var before: int = game.me.reserve
			game.notices.clear()
			var loaded: int = game.me.ammo
			await _tap(KEY_E)
			await _wait(1.0)
			_check(game.me.work == 1 and game.me.reserve == before, "Auffüllen braucht Zeit")
			_check(is_instance_valid(game.sound._grab_voice) and game.sound._grab_voice.playing, "Beim Auffüllen hört man das Kramen")
			await _shot(name + "_balken")
			await _wait(2.2)
			_check(not is_instance_valid(game.sound._grab_voice), "Danach ist es still")
			_check(game.me.ammo == loaded, "Das Magazin bleibt, wie es war")
			_check(game.me.reserve > before, "E füllt die Ersatzmunition auf (%d auf %d)" % [before, game.me.reserve])
		else:
			game.notices.clear()
			await _tap(KEY_E)
			await _wait(1.0)
			_check(game.me.work == 2 and game.notices.is_empty(), "Heilen braucht Zeit")
			await _shot(name + "_balken")
			await _wait(2.2)
		_check(game.me.hp == 100 and game.notices.size() == 1, "Der Server bestätigt die Benutzung")
		game.yaw += PI
		await _wait(0.2)
		_check(game.locker_in_reach() < 0, "Abgewandt kein Hinweis")
	_finish()
