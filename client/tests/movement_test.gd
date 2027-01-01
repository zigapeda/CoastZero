extends SceneTree
## Vergleicht die Client-Bewegung mit den Bahnen des Rust-Servers.
## Aufruf: Godot --headless --path client --script res://tests/movement_test.gd -- DATEI [MAP]

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var level := LevelData.load_map(args[1] if args.size() > 1 else LevelData.DEFAULT)
	if args.is_empty() or level == null:
		print("FAIL Aufruf: movement_test.gd -- VEKTORDATEI")
		quit(2)
		return
	var pos := Vector2.ZERO
	var feet := 0.0
	var vy := 0.0
	var swum := 0
	var steps := 0
	var worst := 0.0
	var boats: Array[Dictionary] = []
	var walls := 0
	var wrong := 0
	var zones := 0
	for line in FileAccess.get_file_as_string(args[0]).split("\n", false):
		var p := line.split(" ", false)
		if p[0] == "start":
			pos = Vector2(p[1].to_float(), p[2].to_float())
			feet = p[3].to_float()
			vy = 0.0
		elif p[0] == "wall":
			var w: Dictionary = level.walls[walls] if walls < level.walls.size() else {}
			var lo := Vector3(p[1].to_float(), p[2].to_float(), p[3].to_float())
			var hi := Vector3(p[4].to_float(), p[5].to_float(), p[6].to_float())
			if w.is_empty() or lo.distance_to(w.min) > 0.001 or hi.distance_to(w.max) > 0.001 or w.frame != (p[7] == "1") or w.roof != p[8].to_int():
				wrong += 1
			walls += 1
		elif p[0] == "hq":  # Vektoren gelten vorwärts, dort ist Team 1 die 0.
			var area := Rect2(p[2].to_float(), p[3].to_float(), p[4].to_float() - p[2].to_float(), p[5].to_float() - p[3].to_float()).abs()
			var same := func(hq: Dictionary) -> bool: return hq.team == p[1].to_int() and hq.area.position.distance_to(area.position) < 0.01 and hq.area.end.distance_to(area.end) < 0.01
			wrong += int(not level.hqs.any(same))
			zones += 1
		elif p[0] == "boat":
			boats.append({"pos": Vector3(p[1].to_float(), p[2].to_float(), p[3].to_float()), "yaw": p[4].to_float()})
		elif p[0] == "step":
			var moved := level.step_foot(pos, feet, vy, p[1].to_float(), p[2].to_int(), 1.0 / 30.0, 1.0, p[7] == "1")
			moved = level.push_from_boats(boats, moved[0], moved[1])
			pos = moved[0]
			var expected := Vector2(p[3].to_float(), p[4].to_float())
			worst = maxf(worst, maxf(pos.distance_to(expected), absf(float(moved[1]) - p[5].to_float())))
			# Jeder Schritt wird gegen den Server geprüft; Folgefehler nicht aufsummieren.
			pos = expected
			feet = p[5].to_float()
			vy = p[6].to_float()
			swum += int(level.swims(pos.x, pos.y, feet))
			steps += 1
	var ok := steps > 1000 and worst < 0.005 and wrong == 0 and walls == level.walls.size() and zones == level.hqs.size()
	print("%s Bewegung Client = Server: %d Schritte (%d schwimmend), größte Abweichung %.5f m, %d Wandstücke und %d Sperrzonen (%d falsch), Level-Hash %08x" % ["ok  " if ok else "FAIL", steps, swum, worst, walls, zones, wrong, level.hash_value])
	quit(0 if ok else 1)
