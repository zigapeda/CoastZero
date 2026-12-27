extends "res://tests/gear_probe.gd"
## Prüft die Szenen am Rundenende gegen den Server: sammeln, zeigen, überspringen, aufräumen.
## Aufruf: ... -- --connect=IP:PORT --input-test=highlights [--shots=ORDNER] [--live]
##   --live stellt nichts, sondern wartet auf das Ende einer echten Runde und fotografiert deren Szenen.
##   (Server mit --map flugplatz und --time-battle 1 --time-attack 1 --time-defend 1)


func _process(_delta: float) -> void:
	pass


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.substr(8)
	var show := game.highlights
	if OS.get_cmdline_user_args().has("--live"):
		await _watch_live(show)
		return
	await _wait(6.0)
	_check(game.connected and not show.showing(), "Während der Runde läuft keine Szene")
	# Gestellte Ereignisse auf echten Snapshots: ein weiter Treffer, ein Jäger, eine Eroberung der Bots.
	var far := 0
	var span := 0.0
	for id: int in game.latest.entities:
		var e: Dictionary = game.latest.entities[id]
		var away: float = e.pos.distance_to(game.me.pos)
		if e.bot and e.alive and away > span:
			far = id
			span = away
	for bad: Array in [[game.my_id, far, "Granate"], [far, game.my_id, "Treffer eines Bots"]]:
		show._shot({"b": bad[0], "a": bad[1]}, game)
		_check(show._best.is_empty(), "Zählt nicht: " + bad[2])
	var hit := {"type": Game.EV_HIT, "a": far, "b": game.my_id, "value": 90, "from": game.latest.entities[far].pos}
	show.note(hit, game)
	show._shot({"b": game.my_id, "a": far}, game)
	_check(show._best.is_empty(), "Zählt nicht: Mine beim Opfer")
	hit.from = game.latest.entities[game.my_id].pos + Vector3(0, 1.6, 0)
	show.note(hit, game)
	show._shot({"b": game.my_id, "a": far}, game)
	_check(show._best.has(show.SHOT) and show._best[show.SHOT].line == "%d m" % roundi(span), "Weiter Treffer gemerkt (%d m)" % roundi(span))
	var plane: int = game.latest.vehicles.keys().filter(func(k: int) -> bool: return game.latest.vehicles[k].type == 3)[0]
	var blow := {"type": Game.EV_VEHICLE_HIT, "a": plane, "b": game.my_id, "value": 0}
	show._manned[plane] = game.latest.tick
	show.note(blow, game)
	_check(show._hits.is_empty(), "Zählt nicht: Treffer ohne Schaden")
	blow.value = 40
	show.note(blow, game)
	show._wreck(plane, game.latest.vehicles[plane], game)
	show._goal(0, 1, game)
	_check(show._best.size() == 3, "Drei Szenen gemerkt")
	var limit := Time.get_ticks_msec() + 80_000
	while game.latest.phase == 0 and Time.get_ticks_msec() < limit:
		await _wait(0.2)
	_check(game.latest.phase != 0, "Die Runde ist zu Ende")
	# Den Ausschlag gibt, wer gewonnen hat.
	if show._best.has(show.GOAL):
		show._best[show.GOAL].team = game.latest.phase - 1
	_check(show._ring.size() <= 140, "Der Vorrat bleibt klein (%d)" % show._ring.size())
	await _wait(1.0)
	_check(not show.showing(), "Erst steht das Ergebnis da")
	await _wait(2.6)
	_check(show.showing() and show.index == 0 and show.scenes.size() == 3, "Dann laufen die Szenen (%d)" % show.scenes.size())
	if not show.showing():
		_finish()
		return
	var round_no: int = game.latest.round
	var shots: int = game.stats.shots_seen
	for i in 3:
		var scene = show.current()
		for part in 2:
			await _wait(1.6)
			_check(show.index == i and game.snapshots != show.window and game.my_id > 0, "Szene %d läuft, der laufende Zustand bleibt" % (i + 1))
			_check(not show.window.is_empty() and absf(show.window[-1].tick - show.tick) < 12.0, "Sie zeigt ihre eigene Zeit")
			await _shot("szene_%d_%d" % [i, part])
			if i == 0 and part == 0:
				_check(game.camera.position.distance_to(scene.from) < 8.0, "Kamera an der Schulter des Schützen (%.1f m)" % game.camera.position.distance_to(scene.from))
				_check(game._soldiers[game.my_id].node.visible, "Die eigene Figur ist zu sehen")
		if i == 0:
			await _wait(1.0)
			_check(game.camera.position.distance_to(scene.at) < 8.0, "Schnitt zum Getroffenen (%.1f m)" % game.camera.position.distance_to(scene.at))
			await _shot("szene_0_2")
		await _tap(KEY_SPACE)
		_check(show.index == i + 1, "Leertaste überspringt")
	await _wait(0.3)
	_check(not show.showing() and game.latest.phase != 0, "Danach steht wieder das Ergebnis da")
	await _shot("ergebnis")
	_check(game.stats.shots_seen == shots and game._wrecks.size() == game._wreck_of.size(), "Keine Spuren der Szenen in Statistik und Wracks")
	await _tap(KEY_ENTER)
	await _wait(1.5)
	_check(game.latest.round != round_no and game.latest.phase == 0 and show.scenes.is_empty() and show._best.is_empty(), "Neue Runde, alles aufgeräumt")
	_check(game.camera.projection == Camera3D.PROJECTION_PERSPECTIVE and game.camera.position.distance_to(game.me.pos) < 12.0, "Die Kamera ist wieder bei der Figur")
	_finish()


func _watch_live(show: RefCounted) -> void:
	var limit := Time.get_ticks_msec() + 240_000
	while (game.latest.is_empty() or game.latest.phase == 0) and Time.get_ticks_msec() < limit:
		await _wait(0.2)
	await _wait(4.0)
	_check(show.showing(), "Szenen einer echten Runde: %d" % show.scenes.size())
	var n := 0
	while show.showing():
		print("SZENE %d: %s · %s · %s" % [show.index + 1, show.current().title, show.current().actor_name, show.current().line])
		await _shot("live_%02d" % n)
		n += 1
		await _wait(0.8)
	_finish()
