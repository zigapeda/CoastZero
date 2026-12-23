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
	for line in FileAccess.get_file_as_string(args[0]).split("\n", false):
		var p := line.split(" ", false)
		if p[0] == "start":
			pos = Vector2(p[1].to_float(), p[2].to_float())
			feet = p[3].to_float()
			vy = 0.0
		elif p[0] == "boat":
			boats.append({"pos": Vector3(p[1].to_float(), p[2].to_float(), p[3].to_float()), "yaw": p[4].to_float()})
		elif p[0] == "step":
			var moved := level.step_foot(pos, feet, vy, p[1].to_float(), p[2].to_int(), 1.0 / 30.0, 1.0, p[7] == "1", false)
			moved = level.push_from_boats(boats, moved[0], moved[1])
			pos = moved[0]
			var expected := Vector2(p[3].to_float(), p[4].to_float())
			worst = maxf(worst, maxf(pos.distance_to(expected), absf(float(moved[1]) - p[5].to_float())))
			# Jeder Schritt wird gegen den Server geprüft; Folgefehler nicht aufsummieren.
			pos = expected
			feet = p[5].to_float()
			vy = p[6].to_float()
			swum += int(feet < LevelData.DEEP)
			steps += 1
	var ok := steps > 1000 and worst < 0.005
	print("%s Bewegung Client = Server: %d Schritte (%d schwimmend), größte Abweichung %.5f m, Level-Hash %08x" % ["ok  " if ok else "FAIL", steps, swum, worst, level.hash_value])
	quit(0 if ok else 1)
