extends SceneTree
## Prüft den Untergrund für die Schrittgeräusche auf allen Maps und ob alle Aufnahmen da sind.
## Aufruf: godot --headless --path client --script res://tests/underfoot_test.gd

const Underfoot := preload("res://scripts/underfoot.gd")
const Sound := preload("res://scripts/sound.gd")
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, text: String) -> void:
	print("ok   " if ok else "FAIL ", text)
	failed = failed or not ok


func _kind(level: LevelData, pos: Vector3) -> String:
	return "wade" if Underfoot._wading(level, pos) else Underfoot._dry(level, pos)


func _run() -> void:
	var walker := Sound.aboard(Vector3(12, 3, 5), Vector3(10, 0, 0), 0.0)
	var turned := Vector3(2, 0, 5).rotated(Vector3.UP, 0.7) + Vector3(40, 3, -9)
	_check(walker.distance_to(Sound.aboard(turned, Vector3(40, 0, -9), 0.7)) < 0.001, "stehen auf fahrendem und drehendem Schiff ist kein Weg")
	_check(_kind(LevelData.load_map("hafen"), Vector3(85.5, 6, -81)) == "metal", "Frachterdeck im Hafen ist metal")
	for set: Array in Sound.SURFACES.values():
		for i: int in set[1]:
			if not ResourceLoader.exists("res://sounds/%s%d.wav" % [set[0], i + 1]):
				_check(false, "Aufnahme %s%d fehlt" % [set[0], i + 1])
	var expected := {"insel": ["grass", "sand", "metal", "wade"], "flugplatz": ["grass", "concrete"], "polar": ["snow"], "flusstal": ["wood"]}
	for file in DirAccess.get_files_at("res://level"):
		if not file.ends_with(".txt"):
			continue
		var id := file.get_basename()
		var level := LevelData.load_map(id)
		var seen := {}
		var wrong := 0
		var x := level.xmin + 1.0
		while x < level.xmax:
			var z := level.zmin + 1.0
			while z < level.zmax:
				for from: float in [100.0, level.height(x, z)]:
					var feet := level.floor_at(x, z, from)
					if level.swims(x, z, feet):
						continue
					var kind := _kind(level, Vector3(x, feet, z))
					seen[kind] = seen.get(kind, 0) + 1
					wrong += int(not Sound.SURFACES.has(kind))
				z += 3.0
			x += 3.0
		_check(wrong == 0, "%s: %s" % [id, seen])
		for kind: String in expected.get(id, []):
			_check(seen.has(kind), "%s hat %s" % [id, kind])
		for d in level.decks:
			if d.hull and d.active:
				var kind := _kind(level, Vector3(d.x, d.y, d.z))
				_check(kind == ("wood" if d.cruiser >= 0 else "metal"), "%s: Schiffsdeck ist %s" % [id, kind])
	quit(1 if failed else 0)
