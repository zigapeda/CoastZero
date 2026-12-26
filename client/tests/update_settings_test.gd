extends SceneTree
## Prüft, dass die Updatesuche beim Start ab Werk aus ist und nur auf Wunsch läuft; ohne Netzzugriff.
## Aufruf: Godot --headless --path client --script res://tests/update_settings_test.gd

var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, text: String) -> void:
	if not ok:
		_failed = true
		print("FAIL ", text)


## Das echte Menü, nur gilt es als exportiertes Spiel und zählt Suchen, statt GitHub zu fragen.
func _menu() -> Node:
	var source: String = load("res://scripts/update_menu.gd").source_code
	var fake := GDScript.new()
	fake.source_code = source.replace('return not OS.has_feature("editor") and DisplayServer.get_name() != "headless"', "return true") \
			.replace("	var response := await _request(API, 1048576)", "	set_meta(\"searches\", get_meta(\"searches\", 0) + 1)\n	return\n	var response := {}")
	_check(fake.source_code.count("return true") == 1 and fake.source_code.contains("searches"), "Attrappe passt zum Skript")
	_check(fake.reload() == OK, "Attrappe lädt")
	fake.set("path", "user://updatetest.cfg")
	var menu: Node = fake.new()
	menu.current = "1.0.0"
	root.add_child(menu)
	return menu


func _run() -> void:
	var file := ProjectSettings.globalize_path("user://updatetest.cfg")
	var config := ConfigFile.new()
	config.set_value("player", "name", "Anna")
	config.save(file)

	var menu := _menu()
	await process_frame
	_check(menu.auto.selected == 0 and menu.get_meta("searches", 0) == 0, "ab Werk keine Suche beim Start")
	_check(not menu.button.disabled, "Suche von Hand bleibt möglich")
	menu.button.pressed.emit()
	_check(menu.get_meta("searches", 0) == 1, "Knopf sucht")
	menu.auto.select(1)
	menu.auto.item_selected.emit(1)
	_check(menu.get_meta("searches", 0) == 1, "Einschalten allein sucht noch nicht")
	config = ConfigFile.new()
	config.load(file)
	_check(config.get_value("player", "name", "") == "Anna", "andere Einstellungen bleiben")

	menu = _menu()
	await process_frame
	_check(menu.auto.selected == 1 and menu.get_meta("searches", 0) == 1, "eingeschaltet sucht der nächste Start")
	menu.auto.select(0)
	menu.auto.item_selected.emit(0)
	menu = _menu()
	await process_frame
	_check(menu.auto.selected == 0 and menu.get_meta("searches", 0) == 0, "wieder ausgeschaltet")

	DirAccess.remove_absolute(file)
	print("RESULT ", "FAIL" if _failed else "ok")
	quit(1 if _failed else 0)
