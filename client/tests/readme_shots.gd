extends SceneTree
## Bilder für README.md ohne Server: Übersichtskarten, Mapszenen, Fahrzeuge, Geschütze und Klassen.
## Gestellte Szenen aus den echten Maps und Modellen des Spiels, ohne HUD.
## Aufruf: Godot --path client --script res://tests/readme_shots.gd -- ORDNER [NAME …]
## Ohne Namen entstehen alle Bilder. Szenen stehen in SCENES, Karten heißen karte-MAP.

const Fighter := preload("res://scripts/fighter.gd")
const SHOT := Vector2i(1280, 720)
const MAP := Vector2i(900, 900)
const BOAT := 0
const TANK := 1
const HELI := 2
const PLANE := 3

## Kreuzer liegen als Fahrzeug im Wasser und fehlen im Gelände: [x, z, Grad].
const CRUISERS := {"coast": [[43.0, 228.0, 90.0]], "insel": [[142.46, 215.29, 113.0], [229.63, 246.28, 113.0]]}
const FOOT := Models.SoldierRig.Mode.FOOT
const SWIM := Models.SoldierRig.Mode.SWIM
const CHUTE := Models.SoldierRig.Mode.CHUTE
const FALL := Models.SoldierRig.Mode.FALL
const PRONE := Models.SoldierRig.Mode.PRONE
const PORTRAIT := Vector2i(600, 750)

## Kamera ("from") und Blickziel ("to"), Höhe jeweils über Grund oder Wasser.
## Fahrzeuge: [Art, x, z, Grad, Optionen], Soldaten: [Klasse, x, z, Grad, Optionen], Geräte: [Art, x, Höhe, z, Grad].
## Grad 0 blickt nach Norden (-z), positive Werte drehen nach links; "y" hebt über den Grund.
const SCENES := {
	"map-coast": {"map": "coast", "from": Vector3(30, 9, 161), "to": Vector3(-2, 1, 102), "vehicles": [
		[BOAT, 3, 142, 5, {"crew": [0, 1, 2, 3, 4, 5, 6, 7]}], [BOAT, 17, 147, 0, {"crew": [0, 1, 2, 3, 4, 5]}], [TANK, 14, 118, 20, {}],
		[PLANE, -8, 122, -10, {"y": 13.0, "roll": 14.0, "crew": [0]}]],
		"soldiers": [[0, 6, 130, 0, {"speed": 6.0}], [2, 2, 126, 8, {"speed": 6.0, "phase": 5}], [3, 10, 124, 0, {"speed": 6.0, "phase": 9}], [0, -2, 120, 0, {"crouch": true}], [1, 20, 130, 0, {"mode": PRONE}]]},
	"map-flusstal": {"map": "flusstal", "from": Vector3(48, 20, 52), "to": Vector3(6, 6, -10), "vehicles": [
		[HELI, 35, 36, 50, {"y": 17.0, "pitch": -8.0, "crew": [0, 1, 2]}], [TANK, -8, -0.3, -90, {"roof": 6.0}]]},
	"map-flugplatz": {"map": "flugplatz", "from": Vector3(34, 13, 46), "to": Vector3(-30, 1, -8), "vehicles": [
		[PLANE, 9, 20, 0, {"crew": [0]}], [PLANE, 9, -45, 0, {"y": 9.0, "pitch": 12.0, "crew": [0]}], [TANK, -14, 14, 60, {}]],
		"soldiers": [[0, 0, 22, 60, {"speed": 6.0}], [3, 3, 26, 60, {"speed": 6.0, "phase": 6}]]},
	"map-silo": {"map": "silo", "from": Vector3(-39, 3.5, -19), "to": Vector3(4, 4, -34), "vehicles": [
		[HELI, -10, -26, 70, {"y": 12.0, "pitch": -6.0, "crew": [0, 1, 2]}]], "soldiers": [
		[0, -31, -23, -90, {"speed": 6.0}], [2, -34, -20.5, -80, {"speed": 6.0, "phase": 6}], [1, -24, -24.4, -90, {"crouch": true}], [3, -28, -27.5, -70, {"crouch": true}]]},
	"map-stadt": {"map": "stadt", "from": Vector3(11, 3.4, 46), "to": Vector3(-5, 4.2, 26), "soldiers": [
		[0, 5, 38.5, 25, {"speed": 6.0}], [2, 8, 40, 25, {"speed": 6.0, "phase": 6}], [3, 0, 39, 20, {"crouch": true}], [1, 3, 42, 30, {"mode": PRONE}]]},
	"map-insel": {"map": "insel", "from": Vector3(-120, 46, 250), "to": Vector3(-215, 12, 215), "vehicles": [
		[PLANE, -150, 236, 70, {"y": 26.0, "roll": 16.0, "crew": [0]}]]},
	"map-hafen": {"map": "hafen", "from": Vector3(40, 13, 34), "to": Vector3(-4, 4, -40), "vehicles": [
		[TANK, 25, 4, 20, {}], [HELI, 2, -28, 60, {"y": 15.0, "pitch": -6.0, "crew": [0, 1, 2]}]],
		"soldiers": [[0, 28, 12, 10, {"speed": 6.0}], [2, 31, 15, 10, {"speed": 6.0, "phase": 7}], [3, 24, 13, 10, {"speed": 6.0, "phase": 12}]]},
	"map-oelfeld": {"map": "oelfeld", "from": Vector3(24, 9, 68), "to": Vector3(-8, 3, 24), "vehicles": [
		[TANK, 1, 54, 0, {}], [HELI, -16, 46, -30, {"y": 13.0, "pitch": -7.0, "crew": [0, 1, 2]}]],
		"soldiers": [[0, 7, 55, 10, {"speed": 6.0}], [2, 9, 58, 10, {"speed": 6.0, "phase": 7}]]},
	"map-polar": {"map": "polar", "from": Vector3(42, 6, -86), "to": Vector3(16, 2.5, -132), "vehicles": [[TANK, 27, -101, 20, {}]],
		"soldiers": [[0, 33, -100, 20, {"speed": 6.0}], [2, 35.5, -97, 20, {"speed": 6.0, "phase": 7}], [1, 38, -101, 25, {"mode": PRONE}]]},
	"map-staudamm": {"map": "staudamm", "from": Vector3(4, 20, 86), "to": Vector3(-8, 11, 0), "vehicles": [[TANK, 4, 54.5, 80, {"roof": 8.0}]],
		"soldiers": [[0, 11, 53.5, 80, {"roof": 8.0, "speed": 6.0}], [2, 13.5, 56, 80, {"roof": 8.0, "speed": 6.0, "phase": 7}]]},
	"map-dschungel": {"map": "dschungel", "from": Vector3(27, 4.2, 66), "to": Vector3(23, -3.5, 20), "soldiers": [
		[0, 26, 50, 0, {"speed": 6.0}], [2, 23, 53, 0, {"speed": 6.0, "phase": 7}], [3, 29, 54, 0, {"crouch": true}], [1, 31, 52, 10, {"crouch": true}]]},
	"map-bunker": {"map": "bunker", "from": Vector3(38, 56, 78), "to": Vector3(-12, 14, -40), "vehicles": [
		[Game.TRANSPORT, 2, 6, 65, {"y": 50.0, "roll": 9.0, "crew": [0, 1, 2, 3, 4, 5], "guns": [0.0, 0.5]}]], "soldiers": [
		[0, 22, 38, -10, {"y": 40.0, "mode": FALL}], [2, 28, 48, 10, {"y": 45.0, "mode": FALL}], [3, 14, 24, 0, {"y": 24.0, "mode": CHUTE}], [0, 24, 18, 20, {"y": 20.0, "mode": CHUTE}]]},
	"transportflugzeug": {"map": "bunker", "from": Vector3(-17, 76, -9), "to": Vector3(-1, 69.5, 6), "vehicles": [
		[Game.TRANSPORT, 0, 6, 10, {"y": 68.0, "roll": 9.0, "crew": [0, 1, 2, 3, 4, 5, 6, 7], "guns": [0.25, -0.2]}]]},
	"panzer": {"map": "flusstal", "from": Vector3(-1.5, 2.4, 150.5), "to": Vector3(-9.5, 1.3, 145), "vehicles": [[TANK, -9, 145, -80, {"turret": -14.0, "gun": 3.0}], [TANK, -24, 144, -90, {}]],
		"soldiers": [[0, -14, 148.5, -90, {"speed": 5.0}], [3, -17, 149, -90, {"speed": 5.0, "phase": 7}]]},
	"landungsboot": {"map": "coast", "from": Vector3(13, 3.2, 141), "to": Vector3(4, 0.8, 152), "vehicles": [
		[BOAT, 5, 151, -8, {"crew": [0, 1, 2, 3, 4, 5, 6, 7]}], [BOAT, -9, 164, 0, {"crew": [0, 1, 2, 3, 4, 5]}]]},
	"hubschrauber": {"map": "flusstal", "from": Vector3(17, 17.5, 26), "to": Vector3(10.5, 16.6, 17), "vehicles": [[HELI, 10, 16, -70, {"y": 15.0, "pitch": -7.0, "roll": 5.0, "crew": [0, 1, 2]}]]},
	"jaeger": {"map": "insel", "from": Vector3(-24, 40, 125), "to": Vector3(-33.5, 32, 113), "vehicles": [[PLANE, -33, 114, -50, {"y": 28.0, "roll": -28.0, "pitch": 5.0, "crew": [0]}]]},
	"kreuzer": {"map": "coast", "from": Vector3(80, 12, 206), "to": Vector3(44, 5, 227), "vehicles": [[Game.CRUISER, 43, 228, 0, {"y": 2.8, "turret": -60.0, "turret2": -110.0, "gun": 12.0}]]},
	"flak": {"map": "flugplatz", "from": Vector3(142.8, 2.6, 140.6), "to": Vector3(138.2, 1.5, 136.6), "vehicles": [[Game.FLAK, 138.42, 136.87, -20, {"turret": 0.0, "gun": 35.0, "gunner": 0}]]},
	"festgeschuetz": {"map": "coast", "from": Vector3(-95.5, 5.4, 194.1), "to": Vector3(-101.3, 4.0, 189.7), "vehicles": [[Game.CANNON, -101, 190.5, 0, {"roof": 5.0, "turret": -10.0, "gun": 5.0, "gunner": 0}]]},
	"mg": {"map": "stadt", "from": Vector3(6.3, 1.9, 34.6), "to": Vector3(3.4, 1.1, 37.6), "vehicles": [[Game.MG, 3.5, 37.5, 180, {"gunner": 0}]]},
	"klasse-schuetze": {"map": "flusstal", "size": PORTRAIT, "fov": 34.0, "from": Vector3(4.8, 1.5, 116.8), "to": Vector3(4, 0.98, 113), "soldiers": [[0, 4, 113, 225, {}]]},
	"klasse-scharfschuetze": {"map": "flusstal", "size": PORTRAIT, "fov": 34.0, "from": Vector3(4.8, 1.5, 116.8), "to": Vector3(4, 0.98, 113), "soldiers": [[1, 4, 113, 225, {}]]},
	"klasse-sanitaeter": {"map": "flusstal", "size": PORTRAIT, "fov": 34.0, "from": Vector3(4.8, 1.5, 116.8), "to": Vector3(4, 0.98, 113), "soldiers": [[2, 4, 113, 245, {}]]},
	"klasse-mechaniker": {"map": "flusstal", "size": PORTRAIT, "fov": 34.0, "from": Vector3(4.8, 1.5, 116.8), "to": Vector3(4, 0.98, 113), "soldiers": [[3, 4, 113, 235, {"slot": 3}]]},
	"fallschirm": {"map": "flugplatz", "from": Vector3(20, 31, 60), "to": Vector3(6, 27, 40), "vehicles": [[HELI, -8, 22, -60, {"y": 38.0, "crew": [0]}]],
		"soldiers": [[0, 11, 48, -20, {"y": 24.0, "mode": CHUTE}], [2, 2, 38, 10, {"y": 28.0, "mode": CHUTE}], [3, 14, 32, 0, {"y": 19.0, "mode": CHUTE}]]},
	"schwimmen": {"map": "flusstal", "from": Vector3(17, 1.5, 27), "to": Vector3(12, 0.4, 19), "soldiers": [
		[0, 13, 21.5, 15, {"y": LevelData.SWIM_FEET, "mode": SWIM, "speed": 2.5, "phase": 4}], [2, 10, 18, 5, {"y": LevelData.SWIM_FEET, "mode": SWIM, "speed": 2.5, "phase": 14}], [3, 15, 16, 10, {"y": LevelData.SWIM_FEET, "mode": SWIM, "speed": 2.5, "phase": 22}]]},
	"rauch": {"map": "stadt", "from": Vector3(9, 2.6, 43), "to": Vector3(-1, 1.8, 32), "devices": [[Game.DEV_CLOUD, -3, 0, 29, 0]],
		"soldiers": [[2, 2.5, 34, 45, {"speed": 6.0}], [0, 5.5, 36.5, 45, {"speed": 6.0, "phase": 7}], [1, 0.5, 38.5, 40, {"mode": PRONE}]]},
}


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		print("FAIL Aufruf: readme_shots.gd -- ORDNER [NAME …]")
		quit(2)
		return
	var wanted := args.slice(1)
	for map: String in LevelData.TITLES:
		var card := "karte-" + map
		var scenes := SCENES.keys().filter(func(n: String) -> bool: return SCENES[n].map == map and (wanted.is_empty() or n in wanted))
		var with_card := wanted.is_empty() or card in wanted
		if scenes.is_empty() and not with_card:
			continue
		var port := SubViewport.new()
		port.msaa_3d = Viewport.MSAA_4X
		port.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		port.own_world_3d = true
		root.add_child(port)
		var view := LevelView.new()
		port.add_child(view)
		view.build(LevelData.load_map(map))
		for n: String in scenes:
			await _scene(port, view, SCENES[n])
			_save(port, args[0].path_join(n + ".jpg"))
		if with_card:
			await _card(port, view)
			_save(port, args[0].path_join(card + ".jpg"))
		port.queue_free()
		await process_frame
	quit()


func _save(port: SubViewport, path: String) -> void:
	port.get_texture().get_image().save_jpg(path, 0.88)
	print("SHOT ", path)


func _settle(frames := 5) -> void:
	for i in frames:
		await process_frame
	await RenderingServer.frame_post_draw


func _scene(port: SubViewport, view: LevelView, scene: Dictionary) -> void:
	port.size = scene.get("size", SHOT)
	var level := view.level
	view.set_goals(scene.get("done", 0), scene.get("open", 1))
	var stage := Node3D.new()
	port.add_child(stage)
	for v: Array in scene.get("vehicles", []):
		_vehicle(stage, level, v)
	for s: Array in scene.get("soldiers", []):
		_soldier(stage, level, s)
	for d: Array in scene.get("devices", []):
		var thing := Models.device(d[0], false)
		stage.add_child(thing)
		thing.position = Vector3(d[1], level.footing(d[1], d[3], 3.0) + d[2], d[3])
		thing.rotation.y = deg_to_rad(d[4] if d.size() > 4 else 0.0)
		if d[0] == Game.DEV_CLOUD:
			thing.scale = Vector3.ONE
	var camera := Camera3D.new()
	camera.fov = scene.get("fov", 60.0)
	camera.near = 0.05
	camera.far = 900.0
	port.add_child(camera)
	camera.look_at_from_position(_above(level, scene.from), _above(level, scene.to))
	camera.current = true
	await _settle()
	stage.queue_free()
	camera.queue_free()


## Höhe über Boden oder Wasserspiegel; "roof" sucht den Boden von oben statt auf Straßenhöhe.
func _foot(level: LevelData, x: float, z: float, opts: Dictionary) -> float:
	return maxf(0.0, level.footing(x, z, opts.get("roof", level.terrain(x, z) + 1.0))) + opts.get("y", 0.0)


func _above(level: LevelData, at: Vector3) -> Vector3:
	return Vector3(at.x, maxf(0.0, level.terrain(at.x, at.z)) + at.y, at.z)


func _vehicle(stage: Node3D, level: LevelData, v: Array) -> void:
	var opts: Dictionary = v[4] if v.size() > 4 else {}
	var car := Models.vehicle(v[0], opts.get("livery", "ally"))
	stage.add_child(car)
	car.position = Vector3(v[1], _foot(level, v[1], v[2], opts), v[2])
	car.rotation = Vector3(deg_to_rad(opts.get("pitch", 0.0)), deg_to_rad(v[3]), deg_to_rad(opts.get("roll", 0.0)))
	for part: String in ["Body/Turret", "Body/Turret2"]:
		var turret := car.get_node_or_null(part) as Node3D
		if turret == null:
			continue
		turret.rotation.y = deg_to_rad(opts.get("turret2" if part.ends_with("2") else "turret", 0.0))
		(turret.get_node("Gun") as Node3D).rotation.x = deg_to_rad(opts.get("gun", 0.0))
	var rotor := car.get_node_or_null("Body/Rotor") as Node3D
	if rotor != null:
		rotor.rotation.y = 0.5
	if opts.has("gunner"):
		var back := 0.9 if v[0] in [Game.FLAK, Game.MG] else 1.25
		var aim := deg_to_rad(opts.get("turret", 0.0))
		var gunner := Models.soldier(opts.get("enemy", false), opts.gunner, false, 0, false, 0, level.camo())
		car.add_child(gunner)
		gunner.position = Vector3(sin(aim) * back, 0.0 if v[0] == Game.MG else 0.37, cos(aim) * back)
		gunner.rotation.y = aim
	for seat: int in opts.get("crew", []):
		var door: bool = Game.door_gun(v[0], seat)
		var stands: bool = v[0] == BOAT and seat < 2 or door
		var driver: bool = seat in [0, Game.gunner_seat(v[0])] or door
		var aim := 0.0 if driver else (PI / 2 if seat % 2 == (0 if v[0] == BOAT else 1) else -PI / 2)
		if door:
			aim = PI / 2 + opts.get("guns", [0.0, 0.0])[seat]
			Game.Transport.aim(car, seat, Vector2(aim, -0.5), func(turn: float) -> float: return turn)
		elif v[0] == Game.TRANSPORT:  # Springer blicken zur anderen Wand
			aim = -PI / 2 if seat % 2 == 0 else PI / 2
		var man := Models.soldier(opts.get("enemy", false), seat % 4, false, 0, not driver, 0, level.camo())
		car.add_child(man)
		man.transform = Transform3D(Basis(Vector3.UP, aim), Game.seat_place(v[0], seat, aim))
		(man.get_child(0) as Models.SoldierRig).animate(0.0, Vector3.ZERO, not stands, Models.SoldierRig.Mode.FOOT if stands else Models.SoldierRig.Mode.SIT)


func _soldier(stage: Node3D, level: LevelData, s: Array) -> void:
	var opts: Dictionary = s[4] if s.size() > 4 else {}
	var man := Models.soldier(opts.get("enemy", false), s[0], s[0] == 3, opts.get("slot", 0), opts.get("armed", true), 0, level.camo())
	stage.add_child(man)
	man.position = Vector3(s[1], _foot(level, s[1], s[2], opts), s[2])
	man.rotation.y = deg_to_rad(s[3])
	var rig: Models.SoldierRig = man.get_child(0)
	var mode: int = opts.get("mode", Models.SoldierRig.Mode.FOOT)
	for i in 30 + int(opts.get("phase", 0)):
		rig.animate(1.0 / 30.0, Vector3(0, 0, -opts.get("speed", 0.0)), opts.get("crouch", false), mode)
	if mode == Models.SoldierRig.Mode.CHUTE:
		man.add_child(Models.parachute(opts.get("enemy", false), level.camo()))


## Senkrechte Aufnahme der ganzen Map mit Zielen und Startseiten.
func _card(port: SubViewport, view: LevelView) -> void:
	port.size = MAP
	var level := view.level
	view.set_goals(0, 31)
	view.clouds.visible = false
	view.env.fog_enabled = false
	var middle := Vector2(level.xmin + level.xmax, level.zmin + level.zmax) / 2.0
	var extent := maxf(level.xmax - level.xmin, level.zmax - level.zmin)
	for c: Array in CRUISERS.get(level.id, []):
		var ship := Models.vehicle(Game.CRUISER)
		port.add_child(ship)
		ship.position = Vector3(c[0], 2.8, c[1])
		ship.rotation.y = deg_to_rad(c[2])
	for light in view.find_children("*", "DirectionalLight3D", true, false):
		(light as DirectionalLight3D).light_specular = 0.0
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = extent
	camera.near = 1.0
	camera.far = 600.0
	port.add_child(camera)
	camera.position = Vector3(middle.x, 300.0, middle.y)
	camera.rotation.x = -PI / 2.0
	camera.current = true
	var sheet := Control.new()
	sheet.size = MAP
	port.add_child(sheet)
	var to_sheet := func(at: Vector2) -> Vector2: return (at - middle) / extent * MAP.x + Vector2(MAP) / 2.0
	var back := LevelData.load_map(level.id, true)
	var sides: Array = LevelData.SIDES[level.id]
	var lo: Vector2 = to_sheet.call(Vector2(level.xmin, level.zmin))
	var hi: Vector2 = to_sheet.call(Vector2(level.xmax, level.zmax))
	sheet.draw.connect(func() -> void:
		# Außerhalb des Kampfgebiets abdunkeln.
		for rest: Rect2 in [Rect2(0, 0, lo.x, MAP.y), Rect2(hi.x, 0, MAP.x - hi.x, MAP.y), Rect2(0, 0, MAP.x, lo.y), Rect2(0, hi.y, MAP.x, MAP.y - hi.y)]:
			if rest.has_area():
				sheet.draw_rect(rest, Color(0, 0, 0, 0.45))
		for i in level.objectives.size():
			var o: Dictionary = level.objectives[i]
			var p: Vector2 = to_sheet.call(Vector2(o.x, o.z))
			var r := maxf(28.0, float(o.radius) / extent * MAP.x)
			sheet.draw_circle(p, r, Color(0.75, 0.16, 0.12, 0.88))
			sheet.draw_arc(p, r, 0, TAU, 64, Color.WHITE, 4.0, true)
			_label(sheet, p + Vector2(0, 13), level.labels[i], 38)
			_label(sheet, p + Vector2(0, r + 32), o.name, 30)
		for base: Array in [[level.base_center(), sides[0], Color("2f7fd0")], [back.base_center(), sides[1], Color("d08a2f")]]:
			var p: Vector2 = to_sheet.call(base[0])
			for o: Dictionary in level.objectives:  # Basis unter einem Ziel (Bunker): darunter zeichnen
				if p.distance_to(to_sheet.call(Vector2(o.x, o.z))) < 40.0:
					p.y += 88.0
			_base(sheet, p, base[1], base[2]))
	await _settle()


func _base(sheet: Control, p: Vector2, title: String, color: Color) -> void:
	p = p.clamp(Vector2(130, 30), Vector2(MAP) - Vector2(130, 60))
	sheet.draw_rect(Rect2(p - Vector2(17, 17), Vector2(34, 34)), color)
	sheet.draw_rect(Rect2(p - Vector2(17, 17), Vector2(34, 34)), Color.WHITE, false, 4.0)
	_label(sheet, p + Vector2(0, 48), title, 28)


func _label(sheet: Control, at: Vector2, text: String, size: int) -> void:
	var font := ThemeDB.fallback_font
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var from := Vector2(clampf(at.x - width / 2.0, 8.0, MAP.x - width - 8.0), at.y)
	sheet.draw_string_outline(font, from, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 10, Color(0, 0, 0, 0.85))
	sheet.draw_string(font, from, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size)
