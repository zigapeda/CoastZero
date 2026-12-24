extends "res://tests/gear_probe.gd"
## Hubschrauber: Platz wechseln, als Mitfahrer aus den eigenen Augen schießen, den Sturz ohne Pilot abfangen.
## Aufruf: ... -- --connect=IP:PORT --input-test=seat [--shots=ORDNER]   (Server mit --map flusstal)


func _height() -> float:
	var at: Vector3 = game.my_vehicle().pos
	return at.y - game.level.height(at.x, at.z)


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.substr(8)
	await _wait(2.0)
	var best := -1
	for id: int in game.latest.vehicles:
		var v: Dictionary = game.latest.vehicles[id]
		if v.type == 2 and (best < 0 or v.pos.distance_to(game.me.pos) < game.latest.vehicles[best].pos.distance_to(game.me.pos)):
			best = id
	_check(best >= 0, "Hubschrauber auf der Map")
	if best < 0:
		_finish()
		return
	var at: Vector3 = game.latest.vehicles[best].pos
	var waited := 0.0
	# Der Hubschrauber steht gut 100 m vom Einstieg: sprinten und Hindernissen ausweichen.
	_key(KEY_W, true)
	_key(KEY_SHIFT, true)
	var dodge := 0.0
	var stalls := 0
	var last: Vector3 = game.me.pos
	while game.vehicle_in_reach() != best and waited < 45.0:
		game.yaw = wrapf(atan2(game.me.pos.x - at.x, game.me.pos.z - at.z) + ((1.5 if stalls % 4 < 2 else -1.5) if dodge > 0.0 else 0.0), -PI, PI)
		await _wait(0.25)
		waited += 0.25
		dodge -= 0.25
		if game.me.pos.distance_to(last) < 0.4:  # Erst zweimal rechts, dann links vorbei, jedes Mal weiter.
			stalls += 1
			dodge = minf(0.75 + 0.25 * stalls, 2.5)
		last = game.me.pos
	_key(KEY_SHIFT, false)
	_key(KEY_W, false)
	await _tap(KEY_E)
	await _wait(0.3)
	var flies: bool = game.me.in_vehicle and game.my_vehicle().get("type", -1) == 2 and game.me.seat == 0
	_check(flies, "E steigt als Pilot ein (%.0f m entfernt nach %.0f s)" % [game.me.pos.distance_to(at), waited])
	if not flies:
		_finish()
		return
	_key(KEY_SPACE, true)
	await _wait(5.5)
	_key(KEY_SPACE, false)
	await _wait(0.4)
	var top := _height()
	_check(top > 25.0 and not game.rides_ego() and not game.gun.visible, "Pilot steigt, Kamera außen (%.0f m)" % top)
	await _tap(KEY_F3)
	await _wait(0.15)
	var side: float = game.my_vehicle().yaw - PI / 2.0
	game.yaw = wrapf(side, -PI, PI)
	game.pitch = -0.3
	await _wait(0.1)
	var eye: float = game.camera.position.distance_to(game._ride_eye(game._vehicles[game.me.vehicle], 2))
	_check(game.me.seat == 2 and game.rides_ego() and game.gun.visible and eye < 0.3, "F3: Blick aus den eigenen Augen mit Waffe")
	_check(game.pilotless(), "Warnung ohne Pilot")
	var ammo: int = game.me.ammo
	_button(MOUSE_BUTTON_LEFT, true)
	await _wait(0.35)
	game.yaw = wrapf(game.my_vehicle().yaw - PI / 2.0, -PI, PI)  # Ohne Pilot dreht er sich weiter.
	await _shot("mitfahrer")
	_button(MOUSE_BUTTON_LEFT, false)
	await _wait(0.15)
	_check(game.me.ammo < ammo, "schießt im Flug mit der eigenen Waffe (%d → %d)" % [ammo, game.me.ammo])
	await _tap(KEY_F1)
	_key(KEY_SPACE, true)
	await _wait(1.6)
	_check(game.me.in_vehicle and game.me.seat == 0 and _height() > 3.0, "F1 fängt den Sturz ab (%.0f m)" % _height())
	await _wait(2.5)
	_key(KEY_SPACE, false)
	await _tap(KEY_F2)
	await _wait(0.2)
	game.yaw = wrapf(game.my_vehicle().yaw + PI / 2.0, -PI, PI)
	_button(MOUSE_BUTTON_RIGHT, true)
	await _wait(0.4)
	_check(game.me.seat == 1 and game.ads_blend == 1.0, "F2: Zielen mit rechter Maustaste")
	game.yaw = wrapf(game.my_vehicle().yaw + PI / 2.0, -PI, PI)  # Ohne Pilot dreht er sich weiter.
	await _shot("mitfahrer_zielt")
	_button(MOUSE_BUTTON_RIGHT, false)
	game.yaw = game.my_vehicle().yaw
	await _wait(0.2)
	await _shot("mitfahrer_vorn")
	await _tap(KEY_E)
	await _wait(0.3)
	_check(not game.me.in_vehicle and game.alive(), "E springt ab")
	_finish()
