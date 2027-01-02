extends SceneTree
## Flugzeuge: Anstrich nach Pilot oder Stützpunkt, und das Hangardach hat dieselbe Form wie das gezeichnete.
## godot --headless --path client --script res://tests/plane_test.gd

var ok := true


func _init() -> void:
	_run.call_deferred()


var checks := 0


func _check(good: bool, what: String) -> void:
	checks += 1
	ok = ok and good
	print("%s %s" % ["ok  " if good else "FAIL", what])


func _run() -> void:
	var level := LevelData.load_map("insel")
	_livery(level)
	_roof(level)
	_tower_scars(level)
	_split_collapse(level)
	_stance()
	_service()
	_check(checks == 36, "alle Prüfungen gelaufen (%d)" % checks)  # Ein Skriptfehler bricht nur seine Funktion ab.
	print("RESULT %s" % ("pass" if ok else "FAIL"))
	quit(0 if ok else 1)


## Servicezonen: dieselben Flächen und Besitzer wie im Server.
func _service() -> void:
	for back in [false, true]:
		var game: Node = load("res://scripts/game.gd").new()
		game.level = LevelData.load_map("insel", back)
		game.latest = {"done": 1 << 2, "theirs": 0, "contested": 0}
		_check(game.own_airfield(Vector3(0, 10, -26)), "eingenommener Flugplatz versorgt")
		_check(not game.own_airfield(Vector3(-80, 6.5, 95)), "fremder Flugplatz nicht")
		_check(not game.own_airfield(Vector3(0, 10, 40)), "freies Gelände nicht")
		_check(game.own_airfield(Vector3(150, 2.8, 340)) != back, "der Träger nur die Seite, die dort beginnt")
		game.free()


func _livery(level: LevelData) -> void:
	var game: Node = load("res://scripts/game.gd").new()
	game.level = level
	var id := -1
	for k in level.vehicle_homes.size():
		if level.vehicle_homes[k].type == 3 and level.vehicle_homes[k].needs >= 0:
			id = k
	var goal: int = level.vehicle_homes[id].needs
	var home: Dictionary = level.vehicle_homes[id]
	var ground := Vector3(home.x, level.height(home.x, home.z), home.z)
	var sky := ground + Vector3(0, 40, 0)
	var see := func(ours: bool, driver: int, at: Vector3, alive: bool, painted: String) -> String:
		game.latest.done = (1 << goal) if ours else 0
		game.latest.theirs = 0 if ours else (1 << goal)
		game.latest.entities = {7: {"foe": false}, 200: {"foe": true}}
		return game.plane_livery(id, {"type": 3, "driver": driver, "pos": at, "alive": alive}, painted)
	_check(see.call(true, 0, ground, true, "enemy") == "ally", "leer am Boden: Farbe des neuen Besitzers (wir)")
	_check(see.call(false, 0, ground, true, "ally") == "enemy", "leer am Boden: Farbe des neuen Besitzers (Gegner)")
	_check(see.call(false, 7, sky, true, "ally") == "ally", "eigener Pilot in der Luft: bleibt blau, wenn der Stützpunkt fällt")
	_check(see.call(true, 200, sky, true, "enemy") == "enemy", "Gegner in der Luft: bleibt rot, wenn wir den Stützpunkt nehmen")
	_check(see.call(false, 7, ground, true, "ally") == "ally", "eigener Pilot beim Rollen: bleibt blau")
	_check(see.call(false, 0, sky, true, "ally") == "ally", "abgesprungen: das Flugzeug behält seine Farbe")
	_check(see.call(false, 0, ground + Vector3(0, 0.7, 0), true, "ally") == "ally", "abgesprungen, knapp über dem Boden: behält seine Farbe")
	_check(see.call(false, 0, ground, false, "ally") == "ally", "Wrack behält seine Farbe")
	_check(see.call(true, 200, sky, true, "") == "enemy", "neu im Spiel: Farbe nach dem Piloten")
	game.free()


## Abgestellt sitzt das Heck auf dem Spornrad, auch auf dem Deck des Flugzeugträgers, wo tief darunter der Meeresgrund liegt.
func _stance() -> void:
	var game: Node = load("res://scripts/game.gd").new()
	var parked := 0
	var on_deck := 0
	var wrong := 0
	for map: String in ["insel", "coast", "flugplatz"]:
		game.level = LevelData.load_map(map)
		for home: Dictionary in game.level.vehicle_homes:
			if home.type != 3:
				continue
			var at := Vector3(home.x, game.level.height(home.x, home.z), home.z)
			parked += 1
			on_deck += int(at.y > game.level.ground(home.x, home.z) + 1.5)
			wrong += int(not is_equal_approx(game.plane_stance(at), 1.0) or game.plane_stance(at + Vector3.UP * 5.0) != 0.0)
	_check(wrong == 0, "%d abgestellte Flugzeuge stehen auf dem Spornrad" % parked)
	_check(on_deck > 0, "davon %d auf einem Schiffsdeck" % on_deck)
	game.free()


## Ein großer Einsturz kommt in mehreren Paketen an, das Dach zuletzt: Danach darf nichts in der Luft hängen.
func _split_collapse(level: LevelData) -> void:
	var view: LevelView = root.get_child(root.get_child_count() - 1)
	for shell in level.shells:
		var roof: Dictionary = level.walls[shell.roof]
		var windows := {}
		for n in level.walls.size():
			if level.walls[n].roof == shell.roof:
				var k := n + level.trees.size()
				windows[k / 64] = windows.get(k / 64, 0) | (1 << (k % 64))
		var order := windows.keys()
		order.sort()
		for win: int in order:
			var walls := PackedInt32Array()
			for n in level.set_fallen(win, windows[win]):
				walls.append(n - level.trees.size())
			view.refresh_walls(walls)
		var ground := level.height((roof.min.x + roof.max.x) / 2.0, (roof.min.z + roof.max.z) / 2.0)
		var floating := 0
		for key: Vector2i in view._bays:
			for m: MeshInstance3D in view._bays[key].node.find_children("*", "MeshInstance3D", true, false):
				if m.is_queued_for_deletion():
					continue
				for v in m.mesh.get_faces():
					var p: Vector3 = m.global_transform * v
					if p.y > ground + 2.5 and p.x > roof.min.x - 1.0 and p.x < roof.max.x + 1.0 and p.z > roof.min.z - 1.0 and p.z < roof.max.z + 1.0:
						floating += 1
		_check(order.size() > 1 or roof.max.x - roof.min.x < 40.0, "Einsturz verteilt sich auf %d Pakete" % order.size())
		_check(floating == 0, "nichts schwebt nach dem Einsturz (%d Ecken)" % floating)


## Treffer am Kontrollturm müssen an der getroffenen Stelle außen zu sehen sein, unten wie oben.
func _tower_scars(level: LevelData) -> void:
	var view: LevelView = root.get_child(root.get_child_count() - 1)
	for shell in level.shells:
		if shell.shaft.is_empty():
			# Giebel der Halle: Treffer von der Seite.
			var top: Dictionary = level.walls[shell.roof]
			for side: float in [-1.0, 1.0]:
				var hit := Vector3((top.min.x + top.max.x) / 2.0 + side * 21.1, level.height(top.min.x + 20.0, top.min.z + 20.0) + 10.2, (top.min.z + top.max.z) / 2.0)
				view.scar_roof(hit, 1.62)
				var close := get_nodes_in_group("roof_scars").filter(func(h: Node3D) -> bool: return h.global_position.distance_to(hit) < 1.5)
				_check(close.size() == 1, "Einschlag sichtbar: Giebel")
				for hole in get_nodes_in_group("roof_scars"):
					hole.free()
			continue
		var lo: Vector3 = shell.shaft[0]
		var hi: Vector3 = shell.shaft[1]
		var c := (lo + hi) / 2.0
		var roof: Dictionary = level.walls[shell.roof]
		var ground := level.height(c.x, c.z)
		for spot: Array in [["Fuß", Vector3(hi.x + 0.5, ground + 0.3, c.z), hi.x, 0], ["Schaft", Vector3(c.x, ground + 11.0, lo.z - 0.1), lo.z, 2], ["Schaft West", Vector3(lo.x - 0.1, ground + 9.0, c.z), lo.x, 0], ["Kanzel", Vector3(c.x + 3.0, roof.max.y + 0.2, c.z), roof.max.x, 0]]:
			for reach: float in [1.62, 4.0]:
				view.scar_roof(spot[1], reach)
				var seen := false
				for hole: Node3D in get_nodes_in_group("roof_scars"):
					if not hole.is_queued_for_deletion() and absf(hole.global_position[spot[3]] - spot[2]) < 0.05 and hole.global_position.distance_to(spot[1]) < 6.0:
						seen = true
				_check(seen, "Einschlag sichtbar: %s, %.1f m" % [spot[0], reach])
				view.clear_scars()
				for hole in get_nodes_in_group("roof_scars"):
					hole.free()


func _roof(level: LevelData) -> void:
	var view := LevelView.new()
	root.add_child(view)
	view.build(level)
	var hangars := 0
	for shell in level.shells:
		var roof: Dictionary = level.walls[shell.roof]
		if roof.max.x - roof.min.x < 40.0:
			continue
		hangars += 1
		var tris := PackedVector3Array()
		for m: MeshInstance3D in view._tops[shell.roof].find_children("*", "MeshInstance3D", true, false):
			for v in m.mesh.get_faces():
				tris.append(m.global_transform * v)
		var worst := 0.0
		var open := 0
		for i in 15:
			for j in 41:
				var x: float = lerpf(roof.min.x + 0.7, roof.max.x - 0.7, i / 14.0)
				var z: float = lerpf(roof.min.z + 0.2, roof.max.z - 0.2, j / 40.0)
				var seen := -INF
				for t in range(0, tris.size(), 3):
					var hit: Variant = Geometry3D.ray_intersects_triangle(Vector3(x, 90, z), Vector3.DOWN, tris[t], tris[t + 1], tris[t + 2])
					if hit != null:
						seen = maxf(seen, hit.y)
				var hard := -INF
				var c: Dictionary = level.ceilings.filter(func(e: Dictionary) -> bool: return e.roof == shell.roof)[0]
				for b: Dictionary in shell.cover + level.blocks.slice(c.block, c.block + c.count.x * c.count.y):
					if x >= b.min.x and x <= b.max.x and z >= b.min.z and z <= b.max.z:
						hard = maxf(hard, b.max.y)
				if seen > -INF and hard == -INF:
					open += 1
				elif seen > -INF:
					worst = maxf(worst, absf(seen - hard))
		_check(tris.size() > 100 and open == 0 and worst < 0.45, "Hangardach fest wie gezeichnet: %d offen, höchstens %.2f m daneben" % [open, worst])
	_check(hangars == 1, "Hangar auf der Insel gefunden")
	var top := level.walls[level.shells[0].roof]
	var c: Vector3 = (top.min + top.max) / 2.0
	_check(not level.line_of_sight(c + Vector3(3, 15, 3), c - Vector3(-3, 7, -3)), "Dach verdeckt die Sicht")
