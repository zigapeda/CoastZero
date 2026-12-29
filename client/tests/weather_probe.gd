extends "res://tests/gear_probe.gd"
## Prüft Nebel und Regen gegen den Server: Der Wechsel kommt über die Reihenfolge an, das Wetter bleibt je Runde gleich.
## Aufruf: ... -- --connect=IP:PORT --input-test=weather [--shots=ORDNER]
##   (Server mit --map insel:once:fog,flugplatz:once:night:rain und einer Minute je Runde)


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.substr(8)
	await _wait(3.0)
	var W := LevelData.Weather
	_check(game.connected and game.alive() and game.level.id == "insel" and game.level.weather == W.FOG, "Die Insel liegt im Nebel")
	_check(game.view.env.fog_density > 0.02 and game.view.rain == null and not game.view.clouds.visible, "Die Sicht ist kurz, es regnet nicht")
	_check(game.next_round_text().ends_with("bei Nacht · Regen"), "Angekündigt: " + game.next_round_text())
	game.pitch = 0.0
	await _shot("nebel")
	await _tap(KEY_M)
	await _wait(0.6)
	_check(not game.view.env.fog_enabled, "Die Karte zeigt alles ohne Nebel")
	await _shot("nebel_karte")
	await _tap(KEY_M)
	await _wait(0.6)
	_check(game.view.env.fog_enabled and not game.view.clouds.visible, "Danach ist der Nebel wieder da")
	await _until("flugplatz")
	_check(game.level.night and game.level.weather == W.RAIN, "Auf dem Flugplatz regnet es bei Nacht")
	game.latest.next_weather = W.RANDOM
	_check(game.next_round_text().ends_with("zufälliges Wetter"), "Angekündigt: " + game.next_round_text())
	var rain: Node3D = game.view.rain
	_check(rain != null and rain.visible and rain._voice.playing, "Regen ist zu sehen und zu hören")
	var hangar: Dictionary = game.level.props.filter(func(p: Dictionary) -> bool: return p.kind == "hangar")[0]
	var floor_y := game.level.height(hangar.x, hangar.z)
	_check(rain.covered(Vector3(hangar.x, floor_y + 1.6, hangar.z)) and not rain.covered(Vector3(hangar.x, floor_y + 60.0, hangar.z)), "Unter dem Hallendach klingt der Regen gedämpft")
	await _shot("regen_nacht")
	_finish()


## Wartet das Ende der Runde und den Wechsel auf diese Map ab.
func _until(map: String) -> void:
	for n in 1000:
		if game.level.id == map and game.playing():
			break
		await _wait(0.1)
	_check(game.level.id == map, "Es geht weiter auf " + map)
	await _wait(3.0)
