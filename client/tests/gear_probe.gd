extends "res://tests/input_probe.gd"
## Prüft Waffenwechsel und Ausrüstung mit echten Tasten gegen den Server.
## Aufruf: ... -- --connect=IP:PORT --class=engineer --input-test=gear [--shots=ORDNER]

const SMOKE_HP := [45, 15]

var _shots := ""
## Fahrzeugzustand nur in der Anzeige überschreiben (-1 = aus).
var _fake_hp := -1


func _process(_delta: float) -> void:
	if _fake_hp >= 0 and not game.snapshots.is_empty():
		for s: Dictionary in game.snapshots:
			for id: int in s.vehicles:
				s.vehicles[id].hp = _fake_hp


func _click(hold := 0.1) -> void:
	_button(MOUSE_BUTTON_LEFT, true)
	await _wait(hold)
	_button(MOUSE_BUTTON_LEFT, false)
	await _wait(0.3)


## Geradeaus zu einem Punkt (x, z); Hindernissen weicht es nicht aus.
func _walk(to: Vector2, near := 0.6) -> void:
	var until := Time.get_ticks_msec() + 12000
	_key(KEY_W, true)
	while game._pred.distance_to(to) > near and Time.get_ticks_msec() < until:
		game.yaw = atan2(-(to.x - game._pred.x), -(to.y - game._pred.y))
		await get_tree().physics_frame
	_key(KEY_W, false)


func _shot(file: String) -> void:
	if _shots.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_shots.path_join(file + ".png"))


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.substr(8)
	await _wait(2.0)
	var cls: int = game.me.cls
	_check(game.connected and game.alive(), "verbunden als " + Game.CLASS_NAMES[cls])
	if cls == 3:  # Panzerfaust und Panzer brauchen Platz: durchs Nordtor aus der Halle von Flusstal, um die Blende herum ins Freie
		for at: Vector2 in [Vector2(-88, 168), Vector2(-88, 162.2), Vector2(-76, 162.2), Vector2(-76, 154)]:
			await _walk(at)
	game.pitch = 0.0
	await _shot("k%d_1" % cls)

	await _tap(KEY_2)
	_check(game.me.slot == 1 and game.me.ammo == 12, "2 zieht die Pistole")
	await _click()
	_check(game.me.ammo == 11, "Pistole schießt einmal je Klick")
	_button(MOUSE_BUTTON_RIGHT, true)
	await _wait(0.4)
	_check(game.ads_blend == 1.0 and not game.scoped, "Pistole zielt über Kimme und Korn")
	await _shot("k%d_2_ziel" % cls)
	_button(MOUSE_BUTTON_RIGHT, false)
	await _wait(0.3)
	await _tap(KEY_R)
	_check(game.me.reload > 0.0, "Pistole lädt nach")

	await _tap(KEY_3)
	_check(game.me.slot == 2, "3 zieht " + Game.GADGET_NAMES[cls][0])
	await _shot("k%d_3" % cls)
	if Game.GADGET_MAX[cls][0] > 0:
		await _use(0)
	if cls == 0:
		await _hold_throw()
	await _tap(KEY_4)
	_check(game.me.slot == 3, "4 zieht " + Game.GADGET_NAMES[cls][1])
	await _shot("k%d_4" % cls)
	await _use(1)
	if cls == 3:
		await _tap(KEY_5)
		_check(game.me.slot == 4, "5 zieht " + Game.GADGET_NAMES[cls][2])
		await _shot("k3_5")
		await _use(2)
	if cls == 1:  # den Schuss prüft mortar_probe
		await _tap(KEY_5)
		_check(game.me.slot == 4 and game.naval.mortar, "5 zieht " + Game.GADGET_NAMES[cls][2])
	_button(MOUSE_BUTTON_WHEEL_DOWN, true)
	_button(MOUSE_BUTTON_WHEEL_DOWN, false)
	await _wait(0.4)
	_check(game.slot == 0 and game.me.slot == 0, "Mausrad wechselt zur Hauptwaffe")
	if cls == 3:
		await _vehicle_smoke_and_bar()
	await _switch_class(cls)
	_check(game.stats.corrections == 0, "keine Korrekturen der Vorhersage")
	_finish()


## Granate: Halten holt aus, erst Loslassen wirft.
func _hold_throw() -> void:
	await _wait(1.0)
	var had: int = game.me.charges[0]
	_button(MOUSE_BUTTON_LEFT, true)
	await _wait(0.7)
	_check(had > 0 and game.throw_t > 0.4 and game.me.charges[0] == had, "Halten holt aus, die Granate bleibt in der Hand (%.1f s)" % game.throw_t)
	await _shot("k0_3_wurf")
	_button(MOUSE_BUTTON_LEFT, false)
	await _wait(0.3)
	_check(game.throw_t < 0.0 and game.me.charges[0] == had - 1, "Loslassen wirft")


## Mausklick auf einen Punkt der Anzeige, in Fensterkoordinaten wie vom Betriebssystem.
func _click_at(at: Vector2) -> void:
	for pressed: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = get_viewport().get_screen_transform() * at
		e.global_position = e.position
		Input.parse_input_event(e)
	await _wait(0.3)


func _click_class(k: int) -> void:
	await _click_at(game.hud.class_rect(game.hud._canvas.size, k).get_center())


## Klasse mitten im Spiel per Karte wechseln, sich umentscheiden und neu einsteigen.
func _switch_class(cls: int) -> void:
	var tickets: int = game.latest.tickets
	await _tap(KEY_M)
	_check(game.overview, "M öffnet die Karte mit den Klassen")
	var button: Vector2 = game.hud.redeploy_rect(game.hud._canvas.size).get_center()
	await _click_at(button)
	_check(game.alive() and game.overview, "ohne neue Klasse ist der Knopf gesperrt")
	await _click_class((cls + 1) % 4)
	_check(game.alive() and game.picked_class == (cls + 1) % 4, "eine Klasse anklicken wählt nur vor")
	await _shot("k%d_klassen" % cls)
	await _tap(KEY_M)
	await _tap(KEY_M)
	_check(game.alive() and game.picked_class == cls, "Karte schließen verwirft die Wahl")
	await _click_class((cls + 1) % 4)
	await _click_at(button)
	await _wait(0.3)
	_check(game.deploying() and game.me.cls == cls and not game.me.in_vehicle, "der Knopf Wiedereinstieg führt zur Einstiegskarte")
	await _click_class((cls + 2) % 4)
	_check(game.wanted_class == (cls + 2) % 4 and game.deploying(), "auf der Karte lässt sich die Klasse noch ändern")
	await _shot("k%d_einstieg" % cls)
	var p: Dictionary = game.spawn_points()[0]
	await _click_at(game.hud._screen(game.hud._canvas, p.pos))
	_check(game.spawn_choice == p.id, "Klick wählt den Einstiegspunkt")
	var waited := 0.0
	while not game.alive() and waited < 9.0:
		await _wait(0.1)
		waited += 0.1
	_check(game.alive() and game.me.cls == (cls + 2) % 4 and game.latest.tickets == tickets - int(game.limited_supply()), "steigt mit der neuen Klasse ein")


func _use(k: int) -> void:
	var before: int = game.me.charges[k]
	var name_: String = Game.GADGET_NAMES[game.me.cls][k]
	game.pitch = 0.6 if name_ == "Panzerfaust" else 0.1  # über den Wall vor den Startplätzen
	await _click()
	_check(game.me.charges[k] == before - 1, "%s verbraucht ein Stück" % name_)
	_check(not game.latest.devices.is_empty() and not game._devices.is_empty(), "%s ist in der Welt zu sehen" % name_)
	await _wait(2.2)
	await _shot("k%d_%d_welt" % [game.me.cls, k + 3])


## Rauch und Balken: der Zustand wird nur in der Anzeige gesenkt.
func _vehicle_smoke_and_bar() -> void:
	await _tap(KEY_3)
	var best := -1
	for id: int in game.latest.vehicles:
		var v: Dictionary = game.latest.vehicles[id]
		if v.type == 1 and (best < 0 or v.pos.distance_to(game.me.pos) < game.latest.vehicles[best].pos.distance_to(game.me.pos)):
			best = id
	var at: Vector3 = game.latest.vehicles[best].pos
	var waited := 0.0
	_key(KEY_W, true)
	while game.vehicle_in_reach() != best and waited < 20.0:
		game.yaw = atan2(game.me.pos.x - at.x, game.me.pos.z - at.z)
		await _wait(0.05)
		waited += 0.05
		if waited > 1.0 and Vector2(at.x - game.me.pos.x, at.z - game.me.pos.z).length() < 12.0 and _fake_hp < 0:
			_key(KEY_W, false)
			game.pitch = 0.0
			for hp: int in SMOKE_HP:
				_fake_hp = hp
				game._effects_seen = 0
				await _wait(2.5)
				_check(game._effects_seen > 4, "Fahrzeug raucht bei %d %%" % hp)
				await _shot("rauch_%d" % hp)
			_key(KEY_W, true)
	_key(KEY_W, false)
	_check(game.vehicle_in_reach() == best, "am Panzer angekommen")
	await _shot("schweissen_balken")
	_fake_hp = -1
	await _wait(0.5)
	game._effects_seen = 0
	await _wait(1.5)
	_check(game._effects_seen == 0, "unbeschädigt raucht nichts")
	await _tap(KEY_E)
	_check(game.my_vehicle().get("type", -1) == 1, "E steigt in den Panzer")
	_check(game.sound._loops.has("engine%d" % game.me.vehicle), "Panzermotor läuft")
	await _tap(KEY_F3)
	await _wait(0.2)
	_check(game.me.seat == 2 and game.seat_owner(0) == 0, "F3 wechselt auf den dritten Platz")
	await _shot("sitzplatz")
	await _tap(KEY_F8)
	await _wait(0.2)
	_check(game.me.seat == 2, "F8 gibt es im Panzer nicht")
	await _tap(KEY_F1)
	await _wait(0.2)
	_check(game.me.seat == 0, "F1 setzt sich wieder ans Steuer")
	var shots: int = game.stats.shots_seen
	_button(MOUSE_BUTTON_RIGHT, true)
	await _wait(1.0)
	await _shot("panzer_mg")
	_button(MOUSE_BUTTON_RIGHT, false)
	await _wait(0.3)
	var fired: int = game.stats.shots_seen - shots
	_check(fired >= 7 and game.me.cooldown == 0.0, "Rechtsklick feuert das Turm-MG, Kanone bleibt bereit (%d Schuss)" % fired)
	shots = game.stats.shots_seen
	await _wait(0.5)
	_check(game.stats.shots_seen == shots, "Loslassen beendet das Feuer")
	await _tap(KEY_V)
	await _wait(0.6)
	_check(game.tank_optic() and is_equal_approx(game.camera.fov, 78.0), "V zeigt die Zieloptik des Panzers")
	await _shot("optik_1")
	for i in 2:
		_button(MOUSE_BUTTON_WHEEL_UP, true)
		_button(MOUSE_BUTTON_WHEEL_UP, false)
	await _wait(0.8)
	_check(game.optic == 2 and game.camera.fov < 35.0, "Mausrad vergrößert dreifach (Bildwinkel %.0f°)" % game.camera.fov)
	await _shot("optik_3")
	game.yaw = wrapf(game.yaw + 0.9, -PI, PI)
	_key(KEY_W, true)
	await _click()
	_check(game.me.cooldown > 1.0, "Kanone schießt aus der Optik")
	await _shot("optik_schuss")
	_key(KEY_W, false)
	await _tap(KEY_F2)
	await _wait(0.3)
	await _shot("optik_mitfahrer")
	await _tap(KEY_F1)
	await _tap(KEY_V)
	await _wait(0.2)
	_check(not game.inside_view() and is_equal_approx(game.camera.fov, 78.0), "V wieder von außen")
