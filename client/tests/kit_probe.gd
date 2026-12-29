extends "res://tests/gear_probe.gd"
## Prüft die Anbauteile: Einstieg mit Teilen, leiser Schuss, Zielen mit Rotpunkt, Loadout-Wahl auf der Karte und im Esc-Menü.
## Aufruf: ... -- --connect=IP:PORT --class=rifle --kit=1353 --input-test=kit [--shots=ORDNER]

const Kit := preload("res://scripts/kit.gd")


func _press_at(at: Vector2) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = at
		e.global_position = at
		Input.parse_input_event(e)
	await _wait(0.3)


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.substr(8)
	await _wait(2.0)
	var wanted: int = game.forced_kit
	_check(game.me.kit == wanted and wanted > 0, "eingestiegen mit %s" % Kit.summary(0, game.me.kit))
	_check(game.me.ammo == 40, "langes Magazin fasst 40 Schuss (%d)" % game.me.ammo)
	_check(game.roster[game.my_id].kit == wanted, "die anderen sehen dieselben Teile")
	game.pitch = 0.0
	await _shot("waffe")
	await _click()
	_check(game.me.ammo < 40, "schießt")
	_button(MOUSE_BUTTON_RIGHT, true)
	await _wait(0.6)
	_check(game.ads_blend == 1.0 and not game.scoped, "zielt über den Rotpunkt")
	await _shot("rotpunkt")
	_button(MOUSE_BUTTON_RIGHT, false)
	await _wait(0.4)

	# Karte: Loadout 2 der Schützen anklicken. Testläufe speichern nichts.
	await _tap(KEY_M)
	await _wait(0.8)
	var size: Vector2 = game.hud._canvas.size
	var to_window := game.hud._canvas.get_viewport_transform()
	await _shot("karte")
	await _press_at(to_window * game.hud.loadout_rect(size, 0, 1).get_center())
	_check(Kit.active[0] == 1 and game.hud._loadout_menu._slots[1].button_pressed, "Loadout 2 auf der Karte gewählt, das Menü zeigt es auch")
	_check(Kit.frozen, "Testläufe speichern keine Loadouts")
	await _press_at(to_window * game.hud.loadout_button(size).get_center())
	_check(game.hud.menu_open and game.hud._loadouts.visible, "Knopf öffnet die Seite mit den Loadouts")
	await _shot("esc_menue")
	_check(game.hud._loadout_menu._slots[1].button_pressed, "die Seite zeigt Loadout 2")
	game.hud.toggle_menu()
	# Wiedereinstieg in derselben Klasse mit anderem Loadout
	game.forced_kit = Kit.with(0, 3, 2)
	_check(game.can_redeploy(), "Wiedereinstieg mit anderem Loadout möglich")
	game.redeploy()
	await _wait(1.0)
	_check(not game.alive(), "der Server nimmt den Spieler heraus")
	var until := Time.get_ticks_msec() + 15000
	while not game.alive() and Time.get_ticks_msec() < until:
		game.choose_spawn(1)
		game.press("confirm")
		await _wait(0.5)
	await _wait(0.6)
	_check(game.alive() and game.me.ammo == 60, "wieder da mit der Trommel (%d Schuss)" % game.me.ammo)
	_check(game.stats.corrections == 0, "keine Korrekturen der Vorhersage")
	_finish()
