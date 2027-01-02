extends "res://tests/naval_probe.gd"
## Mörser mit echten Tasten: 5 öffnet die Zielkarte, die Maus stellt die Entfernung, Klick schießt, 1 schließt sie wieder.
## Dazu die Rufe im runden Menü und Bilder von Panzern beider Seiten.
## Aufruf: ... -- --connect=IP:PORT --class=sniper --input-test=mortar [--shots=ORDNER]

const Pings := preload("res://scripts/pings.gd")


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.substr(8)
	await _wait(2.5)
	_check(game.connected and game.alive() and game.me.cls == 1, "verbunden als Scharfschütze")
	game.pitch = 0.1
	await _tap(KEY_5)
	_check(game.me.slot == 4 and game.naval.mortar and game.naval.lob, "5 öffnet die Zielkarte des Mörsers")
	var near := Vector2(game.naval.target.x - game._pred.x, game.naval.target.z - game._pred.y).length()
	_mouse(Vector2(0, -200))
	await _wait(0.3)
	var far := Vector2(game.naval.target.x - game._pred.x, game.naval.target.z - game._pred.y).length()
	_check(far > near + 5.0 and far <= 150.5, "Maus nach vorn zielt weiter (%.0f → %.0f m)" % [near, far])
	print("roofed ", game.naval.guns[0].get("roofed"), " closed ", game.naval.closed)
	await _shot("moerser_karte")
	var before: int = game.me.charges[2]
	await _click()
	_check(game.me.charges[2] == before - 1, "Klick verschießt eine Granate")
	_check(game.latest.devices.values().any(func(d: Dictionary) -> bool: return d.type == Game.DEV_MORTAR), "die Granate fliegt")
	await _wait(0.8)
	await _shot("moerser_flug")
	for i in 120:
		if not game.naval.hits.is_empty():
			break
		await _wait(0.1)
	_check(not game.naval.hits.is_empty(), "der Einschlag steht auf der Karte")
	if not game.naval.hits.is_empty():
		var at: Vector3 = game.naval.hits[0].at
		_check(Vector2(at.x - game.naval.target.x, at.z - game.naval.target.z).length() < 9.0, "und liegt beim Ziel")
	await _shot("moerser_einschlag")
	await _tap(KEY_1)
	_check(not game.naval.mortar and not game.naval.lob and is_equal_approx(game.pitch, 0.1), "1 schließt die Karte, der Blick ist wie vorher")
	_key(KEY_T, true)
	await _wait(0.3)
	var n: int = game.pings.entries.find_custom(func(e: Dictionary) -> bool: return e.kind == Pings.AMMO)
	_mouse(Vector2.from_angle(-PI / 2.0 + TAU * n / game.pings.entries.size()) * 110.0)
	await _wait(0.2)
	await _shot("rad")
	_key(KEY_T, false)
	await _wait(1.0)
	await _shot("ruf")
	await _tanks()
	_finish()


## Freie Kamera neben zwei Panzern; der zweite wird für das Bild zum Gegner erklärt.
func _tanks() -> void:
	var seen := 0
	for id: int in game._vehicles:
		if game.latest.vehicles.get(id, {}).get("type", -1) != 1 or not game.latest.vehicles[id].alive or seen > 1:
			continue
		game.set_process(false)
		var node: Node3D = game._vehicles[id]
		_check(node.get_meta("outline", "") == game.tank_livery(id, game.latest.vehicles[id]), "Panzer %d trägt den Rand seiner Seite" % id)
		game.Tank.mark(node, "ally" if seen == 0 else "enemy")
		game.camera.look_at_from_position(node.position + Vector3(7, 3.5, -9), node.position + Vector3(0, 1.3, 0))
		game.gun.visible = false
		await _wait(0.3)
		await _shot("panzer_%d" % seen)
		game.set_process(true)
		seen += 1
