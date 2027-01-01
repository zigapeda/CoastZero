extends SceneTree
## Prüft die Einstellungen aus Start- und Esc-Menü: sofort gültig, gespeichert, in beiden Menüs gleich; dazu die Seiten.
## Aufruf: Godot --headless --path client --script res://tests/settings_test.gd

var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, text: String) -> void:
	if not ok:
		_failed = true
		print("FAIL ", text)


func _run() -> void:
	var script: GDScript = load("res://scripts/settings.gd")
	script.path = "user://einstellungstest.cfg"
	var file := ProjectSettings.globalize_path(script.path)
	DirAccess.remove_absolute(file)
	var config := ConfigFile.new()
	config.set_value("player", "name", "Anna")
	config.set_value("graphics", "fov", "kaputt")
	config.set_value("player", "sensitivity", 99.0)
	config.save(script.path)
	script.restore()
	_check(script.fov == 78.0 and script.sensitivity == 0.006, "unbrauchbare Werte werden ersetzt oder begrenzt")
	_check(absf(script.aimed_fov() - 62.0) < 0.001, "Kimme und Korn wie bisher")
	var one: Control = script.new()
	var two: Control = script.new()
	root.add_child(one)
	root.add_child(two)
	var bus := AudioServer.get_bus_index(script.BUS)
	_check(bus > 0 and AudioServer.get_bus_volume_db(bus) == 0.0, "Effekte ab Werk in voller Lautstärke")
	one._mouse.value = 0.003
	one._view.value = 90.0
	one._loudness.value = 0.5
	_check(not script.invert and script.invert_plane and one._invert_plane.button_pressed, "ab Werk ist die Maus nur im Flugzeug umgekehrt")
	_check(script.plane_levels and one._plane_levels.button_pressed, "ab Werk richtet sich das Flugzeug selbst auf")
	one._plane_levels.button_pressed = false
	_check(not script.plane_levels and not two._plane_levels.button_pressed, "Schräglage halten gilt sofort in beiden Menüs")
	one._invert.button_pressed = true
	_check(script.invert_plane, "der allgemeine Schalter lässt das Flugzeug in Ruhe")
	one._invert_plane.button_pressed = false
	_check(script.invert and not script.invert_plane and not two._invert_plane.button_pressed, "das Flugzeug hat einen eigenen Schalter")
	_check(absf(script.sensitivity - 0.003) < 0.00001 and script.fov == 90.0 and script.invert, "Änderungen gelten sofort")
	_check(script.aimed_fov() > 72.0 and script.aimed_fov() < 76.0, "Zielen vergrößert auch bei weitem Sichtfeld (%.1f°)" % script.aimed_fov())
	_check(absf(AudioServer.get_bus_volume_db(bus) - linear_to_db(0.25)) < 0.01, "Regler ändert die Effektlautstärke")
	_check(two._view.value == 90.0 and two._invert.button_pressed and absf(two._mouse.value - 0.003) < 0.00001, "das andere Menü zieht mit")
	one._loudness.value = 0.0
	_check(AudioServer.is_bus_mute(bus), "ganz links sind Effekte aus")
	script.fov = 78.0
	script.invert = false
	script.invert_plane = true
	script.plane_levels = true
	script.effects = 1.0
	script.restore()
	_check(script.fov == 90.0 and script.invert and not script.invert_plane and not script.plane_levels and script.effects == 0.0, "nach dem Neustart wieder geladen")
	var graphics: GDScript = load("res://scripts/graphics.gd")
	graphics.path = script.path
	graphics.restore()
	var three: Control = graphics.new()
	var four: Control = graphics.new()
	root.add_child(three)
	root.add_child(four)
	_check(graphics.show_fps and three._fps.button_pressed, "ab Werk steht die Bildrate im Spiel")
	three._fps.button_pressed = false
	_check(not graphics.show_fps and not four._fps.button_pressed, "die Bildrate lässt sich in beiden Menüs ausschalten")
	graphics.show_fps = true
	graphics.restore()
	_check(not graphics.show_fps, "die Bildrate bleibt nach dem Neustart aus")
	config = ConfigFile.new()
	config.load(script.path)
	_check(config.get_value("player", "name") == "Anna", "andere Einstellungen bleiben stehen")
	var sound: Node = load("res://scripts/sound.gd").new()
	root.add_child(sound)
	sound._world("rifle", Vector3.ZERO)
	sound._local("hit", -20.0)
	sound._loop("x", "tank", Vector3.ZERO, -20.0, 1.0, 1.0)
	var players := sound.get_children().filter(func(n: Node) -> bool: return n is AudioStreamPlayer or n is AudioStreamPlayer3D)
	_check(players.size() == 3 and players.all(func(n: Node) -> bool: return n.bus == script.BUS), "alle Effekte hängen am Regler")
	for n: Node in players:
		n.stop()

	var menu: Node = load("res://menu.tscn").instantiate()
	root.add_child(menu)
	var tabs: TabContainer = menu._tabs
	_check(tabs.get_tab_count() == 4 and tabs.current_tab == 0, "das Menü öffnet mit „Spiel beitreten“")
	await process_frame
	await process_frame
	var size := tabs.size
	_check(tabs.get_global_rect().end.y + 30 <= root.get_visible_rect().size.y, "die Seiten passen ins Fenster")
	for i in 4:
		tabs.current_tab = i
		await process_frame
		await process_frame
		_check(tabs.size == size, "Seite %d ist gleich groß" % i)
		if i >= 2:  # Klassen und Einstellungen
			var scroll: ScrollContainer = tabs.get_child(i).get_child(1)
			_check(scroll.get_child(0).get_combined_minimum_size().y <= scroll.size.y, "Seite %d passt ohne Rollen" % i)
	menu._updates.pending = "manual"
	menu._updates.pending_changed.emit()
	_check(menu._nav[3].text.contains("UPDATE"), "ein gefundenes Update steht am Knopf")
	menu._nav[1].pressed.emit()
	_check(tabs.current_tab == 1 and menu._nav[1].button_pressed and not menu._nav[0].button_pressed, "die Knöpfe links wechseln die Seite")
	for n: Node in [one, two, three, four, sound, menu]:
		n.free()
	DirAccess.remove_absolute(file)
	await create_timer(0.2).timeout
	if not _failed:
		print("ok   Einstellungen und Menüseiten")
	quit(1 if _failed else 0)
