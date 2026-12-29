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


## Beim Herunterladen bleibt der ganze Text lesbar, auch in einer schmalen Spalte.
func _fits(menu: Node) -> void:
	menu.set_process(false)
	menu.bar.visible = true
	menu._label = "Lade v10.33.10"
	menu._show_progress(123_000_000, 456_000_000)
	_check(menu.status.text == "Lade v10.33.10 · 123 von 456 MB", "Text nennt Version und Megabyte")
	menu.size = Vector2(420, 0)
	await process_frame
	await process_frame
	var label: Label = menu.status
	for text: String in [label.text, "Update-Hilfsprogramm ist nicht mehr verfügbar.", "Client-Download fehlgeschlagen · v10.33.10", "v10.33.10 · Updatesuche nicht möglich"]:
		var wide := label.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
		_check(label.size.x >= wide, "„%s“ passt in die Zeile: %d von %d Pixeln" % [text, wide, label.size.x])
	_check(not label.get_global_rect().intersects(menu.bar.get_global_rect()) and menu.bar.size.x >= 150.0, "Balken steht darunter")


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

	await _fits(menu)

	DirAccess.remove_absolute(file)
	print("RESULT ", "FAIL" if _failed else "ok")
	quit(1 if _failed else 0)
