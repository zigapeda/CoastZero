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
	(rows.get_child(1).get_child(-3) as Button).pressed.emit()  # nach oben
	_expect(menu.rotation_text(), "flusstal:back:once,coast:front:both")
	(rows.get_child(1).get_child(-1) as Button).pressed.emit()  # entfernen
	_expect(menu.rotation_text(), "flusstal:back:once")
	if not (rows.get_child(0).get_child(-1) as Button).disabled:
		_expect("letzte Map entfernbar", "gesperrt")
	# Gespeicherte Listen kommen unverändert zurück, unbekannte Maps fallen weg.
	var saved: Node = script.new("flugplatz:back:both,mond:front:both,coast:front:once", {"players": 48, "ratio": "1:3", "difficulty": 2, "supply": 40, "time": 20})
	root.add_child(saved)
	_expect(saved.rotation_text(), "flugplatz:back:both,coast:front:once")
	var sent := []
	saved.host_requested.connect(func(rotation: String, settings: Dictionary, password: String) -> void: sent.append_array([rotation, settings, password]))
	saved._password.text = "geheim"
	saved._host.pressed.emit()
	_expect(str(sent), str(["flugplatz:back:both,coast:front:once", {"supply": 40, "time": 20, "players": 48, "bots": "on", "ratio": "12:36", "difficulty": 2}, "geheim"]))
	# Andere Plätze behalten das Verhältnis; ohne Bots gibt es weder Verhältnis noch Stärke.
	var crew: Node = saved._crew
	crew._players.value = 16
	_expect(str(crew.settings()), str({"players": 16, "bots": "on", "ratio": "4:12"}))
	crew._ratio.value = 0
	crew._players.value = 64
	_expect(str(crew.settings()) + crew._split.text, str({"players": 64, "bots": "on", "ratio": "0:64"}) + "0 : 64")
	crew._bots.button_pressed = false
	_expect(str([crew.settings().bots, crew._ratio.visible, saved._difficulty.disabled]), str(["off", false, true]))
	_expect(str(menu._crew.settings()), str({"players": 32, "bots": "on", "ratio": "16:16"}))
	# Nacht nur auf dem Flugplatz; beim Wechsel der Map fällt sie weg.
	var dark: Node = script.new("flugplatz:front:once:night,coast:front:once:night", {})
	root.add_child(dark)
	_expect(dark.rotation_text(), "flugplatz:front:once:night,coast:front:once")
	var map: OptionButton = dark._rows.get_child(0).get_node("Map")
	map.select(0)
	map.item_selected.emit(0)
	_expect(dark.rotation_text(), "coast:front:once,coast:front:once")
	# Wetter gibt es überall, auch zusammen mit der Nacht; beim Wechsel der Map bleibt es.
	var wet: Node = script.new("flugplatz:front:once:night:rain,insel:front:both:random,insel:back:once:fog,coast:front:once:clear", {})
	root.add_child(wet)
	_expect(wet.rotation_text(), "flugplatz:front:once:night:rain,insel:front:both:random,insel:back:once:fog,coast:front:once")
	map = wet._rows.get_child(0).get_node("Map")
	map.select(0)
	map.item_selected.emit(0)
	(wet._rows.get_child(3).get_node("Weather") as OptionButton).select(LevelData.Weather.RANDOM)
	_expect(wet.rotation_text(), "coast:front:once:rain,insel:front:both:random,insel:back:once:fog,coast:front:once:random")
	var start: OptionButton = saved._rows.get_child(1).get_node("Start")
	_expect(start.get_item_text(0) + ", " + start.get_item_text(1), "Angreifen: Flugzeugträger, Verteidigen: Festland")
	if not _failed:
		print("ok   Mapreihenfolge im Hostmenü")
	quit(1 if _failed else 0)
