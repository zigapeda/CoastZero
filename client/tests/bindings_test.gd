extends SceneTree
## Prüft die Tastenbelegung: Standard, Konflikte, Speichern, unbrauchbare Dateien und das Fenster dazu.
## Aufruf: Godot --headless --path client --script res://tests/bindings_test.gd

var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, text: String) -> void:
	if not ok:
		_failed = true
		print("FAIL ", text)


func _key(code: Key, down := true) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	return e


func _mouse(index: MouseButton) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = index
	e.pressed = true
	return e


func _run() -> void:
	var settings: GDScript = load("res://scripts/settings.gd")
	settings.path = "user://tastentest.cfg"
	var file := ProjectSettings.globalize_path(settings.path)
	DirAccess.remove_absolute(file)
	var b: GDScript = load("res://scripts/bindings.gd")
	b.restore()
	_check(b.is_standard() and b.matches("forward", _key(KEY_W)) and b.matches("fire", _mouse(MOUSE_BUTTON_LEFT)), "ab Werk die bisherigen Tasten")
	_check(b.matches("ability", _key(KEY_F)) and b.matches("ability", _key(KEY_Q)), "zwei Tasten je Aktion")
	for action: String in b.actions():
		for slot in b.SLOTS:
			_check(b.conflicts(action, slot).is_empty(), "Standard ohne Konflikt: " + action)
			_check(b._valid(action, b.events(action)[slot]), "Standard ist gültig: " + action)
	_check(b.label("jump") == "Leertaste" and b.label("seat1") == "F1" and b.label("score") == "Tab" and b.moves() == "WASD", "Beschriftungen")

	# Dieselbe Taste zu Fuß und im Fahrzeug ist kein Konflikt, zweimal zu Fuß schon.
	b.bind("prone", 0, "key:%d" % KEY_V)
	_check(b.conflicts("prone", 0).is_empty(), "zu Fuß und im Fahrzeug darf dieselbe Taste liegen")
	b.bind("prone", 0, "key:%d" % KEY_R)
	_check(b.conflicts("prone", 0) == ["reload"] and b.conflicts("reload", 0) == ["prone"], "Konflikt mit Nachladen")
	b.bind("prone", 0, "mouse:8")
	_check(b.matches("prone", _mouse(MOUSE_BUTTON_XBUTTON1)) and b.label("prone") == "Maustaste 4", "seitliche Maustasten zählen auch")
	b.bind("ability", 0, "key:%d" % KEY_Q)
	_check(b.events("ability") == ["key:%d" % KEY_Q, ""], "eine Taste steht nicht doppelt in derselben Aktion")
	b.save()
	b.reset()
	b.restore()
	_check(b.matches("ability", _key(KEY_Q)) and not b.matches("ability", _key(KEY_F)) and not b.matches("prone", _key(KEY_C)), "nach dem Neustart wieder geladen")
	var config := ConfigFile.new()
	config.load(settings.path)
	_check(config.get_section_keys(b.SECTION).size() == 2, "gespeichert sind nur Abweichungen")

	# Unbrauchbares aus der Datei ersetzt den Standard nicht.
	config.set_value("player", "name", "Anna")
	config.set_value(b.SECTION, "forward", PackedStringArray(["mouse:4", ""]))
	config.set_value(b.SECTION, "back", "kaputt")
	config.set_value(b.SECTION, "left", PackedStringArray(["key:%d" % KEY_ESCAPE, ""]))
	config.set_value(b.SECTION, "right", PackedStringArray(["pad:1", ""]))
	config.save(settings.path)
	b.restore()
	_check(b.moves() == "WASD", "unbrauchbare Einträge werden übergangen")

	var dialog: AcceptDialog = load("res://scripts/bindings_dialog.gd").new()
	root.add_child(dialog)
	dialog.open()
	await process_frame
	var press := func(action: String, slot: int, event: InputEvent) -> void:
		dialog._fields[[action, slot]].pressed.emit()
		dialog.push_input(event)
	await press.call("use", 0, _key(KEY_G))
	_check(b.matches("use", _key(KEY_G)) and dialog._fields[["use", 0]].text == "G", "Feld anklicken und drücken belegt neu")
	press.call("use", 0, _key(KEY_ESCAPE))
	_check(b.matches("use", _key(KEY_G)) and dialog.visible, "Esc bricht nur die Eingabe ab")
	press.call("use", 0, _key(KEY_F12))
	_check(dialog._page.waiting and b.matches("use", _key(KEY_G)), "feste Tasten werden abgelehnt")
	dialog.push_input(_mouse(MOUSE_BUTTON_MIDDLE))
	_check(b.label("use") == "Mittelklick" and not dialog._page.waiting, "danach zählt die nächste Eingabe")
	press.call("sprint", 0, _mouse(MOUSE_BUTTON_WHEEL_UP))
	_check(dialog._page.waiting and b.label("sprint") == "Shift", "das Mausrad lässt sich nicht halten")
	dialog.push_input(_key(KEY_R))
	_check("Nachladen" in dialog._hint.text and dialog._fields[["reload", 0]].has_theme_color_override("font_color"), "der Konflikt steht da")
	press.call("sprint", 0, _key(KEY_DELETE))
	_check(b.label("sprint") == "–" and not dialog._fields[["reload", 0]].has_theme_color_override("font_color"), "Entf leert das Feld")
	dialog._reset.pressed.emit()
	_check(b.is_standard() and dialog._reset.disabled, "Standard wiederherstellen")
	config = ConfigFile.new()
	config.load(settings.path)
	_check(not config.has_section(b.SECTION) and config.get_value("player", "name") == "Anna", "danach ist nur die Belegung aus der Datei weg")
	dialog.free()
	DirAccess.remove_absolute(file)
	if not _failed:
		print("ok   Tastenbelegung")
	quit(1 if _failed else 0)
