extends "res://tests/gear_probe.gd"
## Spielt mit geänderter Belegung: Neue Tasten wirken, alte nicht mehr, und die Hinweise nennen die neuen.
## Aufruf: ... -- --connect=IP:PORT --class=rifle --input-test=keys [--shots=ORDNER]   (Server mit --map flusstal)


## Weg in einer Sekunde mit gedrückter Taste
func _way(code: Key) -> float:
	var from: Vector3 = game.me.pos
	_key(code, true)
	await _wait(1.0)
	_key(code, false)
	await _wait(0.4)
	return from.distance_to(game.me.pos)


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.substr(8)
	await _wait(2.0)
	var b := Game.Bindings
	_check(game.alive() and b.is_standard(), "im Einsatz, Standardtasten")
	_check(await _way(KEY_W) > 1.0, "W läuft")
	for change: Array in [["forward", KEY_I], ["reload", KEY_P], ["map", KEY_K], ["slot2", KEY_J], ["fire", KEY_O], ["use", KEY_G]]:
		b.bind(change[0], 0, "key:%d" % change[1])
	_check(await _way(KEY_W) < 0.2, "W läuft nicht mehr")
	_check(await _way(KEY_I) > 1.0, "I läuft")
	await _tap(KEY_2)
	_check(game.slot == 0, "2 wechselt nicht mehr")
	await _tap(KEY_J)
	_check(game.me.slot == 1, "J zieht die Pistole")
	await _click()
	_check(game.me.ammo == 12, "Linksklick schießt nicht mehr")
	await _tap(KEY_O)
	_check(game.me.ammo == 11, "O schießt einmal je Druck")
	await _tap(KEY_P)
	_check(game.me.reload > 0.0, "P lädt nach")
	await _shot("tasten_hinweise")
	await _tap(KEY_K)
	_check(game.overview, "K öffnet die Karte")
	var ammo: int = game.me.ammo
	await _tap(KEY_O)
	_check(game.me.ammo >= ammo, "auf der Karte schießt man nicht")
	await _tap(KEY_K)
	_check(not game.overview, "K schließt die Karte")
	b.bind("aim", 1, "mouse:3")
	_button(MOUSE_BUTTON_MIDDLE, true)
	await _wait(0.5)
	_check(game.ads_blend == 1.0, "zweite Taste zielt")
	_button(MOUSE_BUTTON_MIDDLE, false)
	# Die Marken: halten öffnet das Menü, loslassen schließt es, auf jeder Taste und Maustaste.
	b.bind("ping", 0, "key:%d" % KEY_U)
	b.bind("ping", 1, "mouse:8")
	_key(KEY_T, true)
	await _wait(0.2)
	_check(not game.pings.open, "T öffnet das Menü der Marken nicht mehr")
	_key(KEY_T, false)
	_key(KEY_U, true)
	await _wait(0.2)
	_check(game.pings.open, "U öffnet es")
	_key(KEY_U, false)
	await _wait(0.2)
	_check(not game.pings.open, "U loslassen schließt es")
	_button(MOUSE_BUTTON_XBUTTON1, true)
	await _wait(0.2)
	_check(game.pings.open, "die seitliche Maustaste öffnet es")
	_button(MOUSE_BUTTON_XBUTTON1, false)
	await _wait(0.2)
	_check(not game.pings.open, "und schließt es")
	ammo = game.me.ammo
	_key(KEY_U, true)
	await _wait(0.2)
	await _tap(KEY_O)
	_check(not game.pings.open and game.me.ammo == ammo, "die Schusstaste wählt im Menü, statt zu schießen")
	_key(KEY_U, false)
	b.reset()
	await _tap(KEY_M)
	await _tap(KEY_T)
	_check(game.picking_team and not game.pings.open, "auf der Karte wechselt T weiter das Team")
	await _tap(KEY_T)
	if game.overview:
		await _tap(KEY_M)
	_check(await _way(KEY_W) > 1.0, "nach dem Zurücksetzen läuft W wieder")
	_finish()
