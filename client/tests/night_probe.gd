extends "res://tests/gear_probe.gd"
## Prüft Taschenlampe, Leuchtrakete und die dunkle Map mit echten Tasten gegen den Server.
## Aufruf: ... -- --connect=IP:PORT --input-test=night [--shots=ORDNER]
##   (Server mit --map flugplatz:night)


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.substr(8)
	await _wait(2.0)
	_check(game.connected and game.alive() and game.level.night, "Der Flugplatz läuft bei Nacht")
	_check(game.view.env.ambient_light_energy < 0.25, "Es ist dunkel")
	_check(game.latest.next_night and game.next_round_text().ends_with("bei Nacht"), "Auch die nächste Runde ist angekündigt: " + game.next_round_text())
	game.pitch = -0.05
	await _shot("live_aus")
	_check(not game._lights._own.visible, "Die Lampe ist anfangs aus")
	await _tap(KEY_L)
	_check(game.lamp and game._lights._own.visible, "L schaltet die Lampe an")
	await _shot("live_lampe")
	await _tap(KEY_L)
	_check(not game._lights._own.visible, "L schaltet sie wieder aus")
	# Leuchtraketen brauchen freien Himmel: durchs Südtor aus der Halle und neben die Blende.
	for at: Vector2 in [Vector2(-167, 138), Vector2(-167, 142), Vector2(-157, 142.5), Vector2(-152, 146)]:
		await _walk_to(at.x, at.y)
	_check(game.me.flares == 2, "Zwei Leuchtraketen dabei")
	await _tap(KEY_N)
	await _wait(2.5)
	var burning: Array = game._devices.values().filter(func(d: Dictionary) -> bool: return d.type == Game.DEV_FLARE)
	_check(game.me.flares == 1 and burning.size() == 1, "N schießt eine Leuchtrakete ab")
	_check(burning.size() == 1 and burning[0].node.position.y > game.me.pos.y + 15.0, "Sie steigt hoch über die Figur")
	_check(game._lights._flares[0].visible and game._lights._flares[0].light_energy > 15.0, "Sie leuchtet")
	await _shot("live_rakete")
	await _wait(3.0)
	var id: int = game._devices.keys().filter(func(k: int) -> bool: return game._devices[k].type == Game.DEV_FLARE)[0]
	var age: float = game._devices[id].age
	game._devices[id].node.queue_free()
	game._devices.erase(id)
	await _wait(0.2)
	_check(absf(game._devices[id].age - age) < 2.5 and game._lights._flares[0].visible, "Wer später dazukommt, sieht sie im richtigen Alter (%.1f statt %.1f s)" % [game._devices[id].age, age])
	game._lights.show_lights(Vector3.ZERO, null, [] as Array[Transform3D], [[Vector3.ZERO, 0.1], [Vector3.ZERO, 0.1], [Vector3.ZERO, 0.1], [Vector3(0, 0, 50), 9.0]])
	_check(game._lights._flares[0].visible and not game._lights._flares[1].visible, "Ungezündete verdrängen keine brennende")
	await _tap(KEY_M)
	await _wait(0.6)
	_check(not game._lights._flares[0].visible, "Auf der Karte ist kein Licht an")
	await _shot("live_karte")
	await _tap(KEY_M)
	await _wait(0.6)
	_check(game.view.env.ambient_light_energy < 0.25 and game.view.env.fog_enabled, "Nach der Karte ist es wieder dunkel")
	_finish()
