extends "res://tests/gear_probe.gd"
## Sieht man sich in jeder Außenansicht selbst? Setzt die eigene Figur nur in der Anzeige nacheinander auf
## jeden Platz jedes Fahrzeugs der Map und lässt sie zuletzt fallen. Das Spiel selbst steht dabei still.
## Aufruf: ... -- --connect=IP:PORT --input-test=self [--shots=ORDNER]

const SEAT_COUNT := {0: 8, 1: 3, 2: 3, 3: 1, 4: 1, 5: 1, 6: 1, 7: 1, 8: 1}
const PITCHES := {Game.FLAK: [0.0, -0.12, 0.3], Game.CANNON: [0.0, -0.3, 0.3], Game.AA: [0.0, -0.15, 0.3], Game.MG: [0.0, -0.3, 0.3]}


func _process(_delta: float) -> void:
	pass


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.substr(8)
	await _wait(2.0)
	_check(game.connected and game.alive(), "verbunden")
	game.set_process(false)
	game.set_physics_process(false)
	_check(not _own().visible, "zu Fuß ist die eigene Figur ausgeblendet")
	var s: Dictionary = game.latest.duplicate(true)
	game.me = s.me
	game.latest = s
	game.snapshots.assign([s])
	var free: Dictionary = s.entities[game.my_id].duplicate()
	for id: int in s.vehicles:
		var v: Dictionary = s.vehicles[id]
		v.alive = true
		for seat: int in SEAT_COUNT[v.type]:
			await _seat(s, id, seat)
		v.driver = 0
	s.entities[game.my_id] = free
	game.me.in_vehicle = false
	_draw()
	_check(not _own().visible, "nach dem Aussteigen wieder ausgeblendet")
	free.alive = false
	game.me.alive = false
	game.me.down = 10.0
	for i in 90:
		_draw()
	_check(_own().visible and _in_view(_own().position), "gefallen: eigene Figur ist zu sehen")
	await _shot("gefallen")
	_finish()


func _own() -> Node3D:
	return game._soldiers[game.my_id].node


func _draw() -> void:
	game._update_vehicles(0.05)
	game._update_soldiers(0.05)
	game._update_deploy(0.05)
	game._update_camera(0.05)


func _in_view(at: Vector3) -> bool:
	return not game.camera.is_position_behind(at) and get_viewport().get_visible_rect().has_point(game.camera.unproject_position(at))


func _seat(s: Dictionary, id: int, seat: int) -> void:
	var v: Dictionary = s.vehicles[id]
	var e: Dictionary = s.entities[game.my_id]
	e.merge({"seated": true, "vehicle": id, "seat": seat, "alive": true, "prone": false, "chute": false, "crouching": Game.open_crew(v.type) and not (v.type == 0 and seat < 2)}, true)
	game.me.merge({"in_vehicle": true, "vehicle": id, "seat": seat}, true)
	v.driver = game.my_id if seat == 0 else 0
	v.crew = 1
	var fixed: bool = v.type != Game.CRUISER and not Game.mobile(v.type)
	# Im Panzer und im Brückenhaus des Kreuzers steht die Besatzung unsichtbar im Inneren.
	var closed: bool = v.type in [1, Game.CRUISER]
	var name_ := "%s %d, Platz %d" % [Game.VEHICLE_NAMES[v.type], id, seat]
	var seen := true
	var clear := true
	var open := true
	var worst := INF
	for turn in (8 if fixed else 1):
		for pitch: float in PITCHES.get(v.type, [-0.1]):
			game.yaw = wrapf(v.yaw + turn * PI / 4.0, -PI, PI)
			game.pitch = pitch
			e.yaw = game.yaw
			if fixed:
				v.turret = game.yaw
				v.pitch = pitch
			e.pos = v.pos + Game._seat_offset(v, seat, e.yaw)
			_draw()
			if closed:
				continue
			var node := _own()
			var head := node.global_transform * Vector3(0, 1.1 if e.crouching else 1.6, 0)
			seen = seen and node.visible and _in_view(head)
			open = open and game.level.line_of_sight(game.camera.position, head)
			if fixed:
				var ray := game.aim_ray()
				var cross := game.camera.unproject_position(ray[0] + ray[1] * game.aim_range)
				var size := get_viewport().get_visible_rect().size.y
				for y: float in [0.9, 1.3, 1.65]:
					var gap := game.camera.unproject_position(node.global_transform * Vector3(0, y, 0)).distance_to(cross) / size
					worst = minf(worst, gap)
				clear = clear and worst > 0.12
			if turn == 0 and pitch == PITCHES.get(v.type, [-0.1])[0] or turn == 3 and pitch == 0.3:
				await _shot("fahrzeug%d_%d_platz%d_%d" % [v.type, id, seat, turn])
	if closed:
		_check(not _own().visible, name_ + ": geschlossen, niemand zu sehen")
		return
	if game.rides_ego():
		_check(not _own().visible and game.gun.visible, name_ + ": Blick aus den eigenen Augen mit Waffe")
		return
	_check(seen, name_ + ": eigene Figur im Bild")
	_check(open, name_ + ": Wände verdecken sie nicht")
	if fixed:
		_check(clear, name_ + ": Fadenkreuz frei (Abstand %.2f Bildhöhen)" % worst)
