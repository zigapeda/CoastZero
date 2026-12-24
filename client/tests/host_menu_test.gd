extends SceneTree
## Bedient die Mapreihenfolge im Hostmenü und prüft die Liste für den Server.
## Aufruf: Godot --headless --path client --script res://tests/host_menu_test.gd

var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _expect(got: String, wanted: String) -> void:
	if got != wanted:
		_failed = true
		print("FAIL %s statt %s" % [got, wanted])


func _run() -> void:
	var script: GDScript = load("res://scripts/host_menu.gd")
	var menu: Node = script.new()
	root.add_child(menu)
	_expect(menu.rotation_text(), "coast:front:both")
	menu._add_next()
	await process_frame
	await process_frame
	var rows: Node = menu._rows
	(rows.get_child(1).get_node("Start") as OptionButton).select(1)
	(rows.get_child(1).get_node("Both") as CheckBox).button_pressed = false
	_expect(menu.rotation_text(), "coast:front:both,flusstal:back:once")
	(rows.get_child(1).get_child(3) as Button).pressed.emit()  # nach oben
	_expect(menu.rotation_text(), "flusstal:back:once,coast:front:both")
	(rows.get_child(1).get_child(5) as Button).pressed.emit()  # entfernen
	_expect(menu.rotation_text(), "flusstal:back:once")
	if not (rows.get_child(0).get_child(5) as Button).disabled:
		_expect("letzte Map entfernbar", "gesperrt")
	# Gespeicherte Listen kommen unverändert zurück, unbekannte Maps fallen weg.
	var saved: Node = script.new("flugplatz:back:both,mond:front:both,coast:front:once", "free", 5, 2)
	root.add_child(saved)
	_expect(saved.rotation_text(), "flugplatz:back:both,coast:front:once")
	var sent := []
	saved.host_requested.connect(func(rotation: String, mode: String, bots: int, difficulty: int, password: String, admin_password: String) -> void: sent.append_array([rotation, mode, bots, difficulty, password, admin_password]))
	saved._password.text = "geheim"
	saved._admin_password.text = "chef"
	saved._host.pressed.emit()
	_expect(str(sent), str(["flugplatz:back:both,coast:front:once", "free", 5, 2, "geheim", "chef"]))
	# Erlaubt eine Map "frei" nicht, gilt für alle die feste Reihenfolge.
	var fixed: Node = script.new("coast:front:both,silo:back:once", "free")
	root.add_child(fixed)
	sent.clear()
	fixed.host_requested.connect(func(rotation: String, mode: String, bots: int, difficulty: int, password: String, admin_password: String) -> void: sent.append_array([rotation, mode, bots, difficulty, password, admin_password]))
	fixed._host.pressed.emit()
	_expect(str(sent), str(["coast:front:both,silo:back:once", "ordered", 3, 1, "", ""]))
	if not _failed:
		print("ok   Mapreihenfolge im Hostmenü")
	quit(1 if _failed else 0)
