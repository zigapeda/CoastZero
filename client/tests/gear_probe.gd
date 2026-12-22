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
	await _tap(KEY_4)
	_check(game.me.slot == 3, "4 zieht " + Game.GADGET_NAMES[cls][1])
	await _shot("k%d_4" % cls)
	await _use(1)
	_button(MOUSE_BUTTON_WHEEL_DOWN, true)
	_button(MOUSE_BUTTON_WHEEL_DOWN, false)
	await _wait(0.4)
	_check(game.slot == 0 and game.me.slot == 0, "Mausrad wechselt zur Hauptwaffe")
	await _tap(KEY_F1 if cls != 0 else KEY_F2)
	await _wait(0.3)
	_check(game.me.cls == (0 if cls != 0 else 1), "F-Taste wechselt die Klasse am Sammelpunkt")
	if cls == 3:
		await _tap(KEY_F4)
		await _vehicle_smoke_and_bar()
	_check(game.stats.corrections == 0, "keine Korrekturen der Vorhersage")
	_finish()


func _use(k: int) -> void:
	var before: int = game.me.charges[k]
	var name_: String = Game.GADGET_NAMES[game.me.cls][k]
	game.pitch = 0.1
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
