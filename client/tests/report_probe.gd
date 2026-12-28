extends Node
## Trifft einen Gegner, meldet mit F12 einen Fehler und spielt den abgelegten Bericht wieder ab.
## Aufruf: ... -- --connect=IP:PORT --class=rifle --input-test=report [--shots=ORDNER]

var game: Game
var failed := 0
var _shots := ""


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.substr(8)
	# Ein Skriptfehler bricht _run ab, ohne den Lauf zu beenden.
	get_tree().create_timer(55.0, true, false, true).timeout.connect(func() -> void:
		print("CHECK FAIL [bericht] nicht fertig geworden")
		get_tree().quit(1))
	_run.call_deferred()


func _check(ok: bool, text: String) -> void:
	print("CHECK %s [bericht] %s" % ["ok  " if ok else "FAIL", text])
	failed += int(not ok)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _until(done: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while not done.call():
		if Time.get_ticks_msec() > end:
			return false
		await get_tree().process_frame
	return true


func _key(code: Key, down := true) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _tap(code: Key) -> void:
	_key(code)
	_key(code, false)


func _shot(title: String) -> void:
	if not _shots.is_empty():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(_shots.path_join(title + ".png"))


func _click(down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	Input.parse_input_event(e)


## Zielt auf den nächsten Gegner und schießt.
func _shoot() -> void:
	var best := INF
	var goal := Vector3.ZERO
	for id: int in game.latest.entities:
		var e: Dictionary = game.latest.entities[id]
		var d: float = e.pos.distance_to(game.me.pos)
		if e.foe and e.alive and not e.seated and d < best:
			best = d
			goal = e.pos + Vector3.UP
	var way := goal - (game.predicted_position() + Vector3.UP * Game.EYE)
	game.yaw = atan2(-way.x, -way.z)
	game.pitch = atan2(way.y, Vector2(way.x, way.z).length())
	_click(true)
	await _wait(0.4)
	_click(false)


func _run() -> void:
	_check(await _until(func() -> bool: return game.connected and not game.latest.is_empty() and game.me.alive, 10.0), "verbunden")
	if game.autopilot != null:
		await _check_fight()
		return
	for i in 4:
		await _shoot()
		await _wait(0.3)
	_key(KEY_W)
	await _wait(1.5)
	_key(KEY_W, false)
	var report: PanelContainer = game.hud.report
	_key(KEY_F12)
	_key(KEY_F12, false)
	await _wait(0.3)
	_check(report.visible and game.hud.menu_open, "F12 öffnet den Dialog")
	var uses: int = game._counters.use
	_tap(KEY_E)
	_check(game._counters.use == uses, "Tippen steuert die Figur nicht")
	_check(report._send.disabled, "ohne Beschreibung kein Senden")
	report._text.text = "mensch: Gegner X ließ sich nicht treffen, Menschen schon"
	report._text.text_changed.emit()
	await _wait(0.3)
	await _shot("dialog")
	_tap(KEY_ENTER)
	_check(not report.visible and not game.hud.menu_open, "Enter schließt den Dialog")
	var path_known := await _until(func() -> bool: return not report._path.is_empty() and FileAccess.file_exists(report._path) and not report._data.is_empty(), 5.0)
	var copy := "user://bericht-test.zip"
	if path_known:
		DirAccess.copy_absolute(report._path, copy)
	print("Bericht: %d Bytes" % report._data.size())
	_check(await _until(func() -> bool: return not report.busy(), 20.0) and not FileAccess.file_exists(report._path), "Server bestätigt, lokale Datei ist weg")
	_check(game.feed.any(func(f: Dictionary) -> bool: return String(f.get("text", "")).contains("gesendet")), "Meldung im Spiel")

	var zip := ZIPReader.new()
	zip.open(copy)
	_check(Array(zip.get_files()) == ["beschreibung.txt", "info.json", "aufzeichnung.bin"], "nur Text und Aufzeichnung, kein Bild")
	var needle := "Mensch".to_utf8_buffer().hex_encode()
	_check(Array(zip.get_files()).all(func(f: String) -> bool: return f == "beschreibung.txt" or not zip.read_file(f).hex_encode().contains(needle)), "Spielername steht in keiner Datei")
	zip.close()
	_check(preload("res://scripts/bug_report.gd").without_names("Jörg+ und A.B trafen AxB", {1: {"name": "Jörg+"}, 2: {"name": "A.B"}}) == "[Spieler 1] und [Spieler 2] trafen AxB", "Namen mit Sonderzeichen")
	var live := game.latest.tick as int
	var replay := Game.Replay.new(copy)
	_check(replay.error.is_empty() and replay.text == "[Spieler %d]: Gegner X ließ sich nicht treffen, Menschen schon" % game.my_id, "Bericht lesbar %s" % replay.error)
	_check(replay.packets.size() > 60 and replay.steps.size() > 60, "%d Pakete, %d Schritte" % [replay.packets.size(), replay.steps.size()])
	var again := Game.new()
	again.replay = replay
	again.force_captured = true
	get_tree().root.add_child(again)
	_check(await _until(func() -> bool: return again.connected and again.snapshots.size() > 10 and again.latest.tick < live, 10.0), "Wiedergabe läuft")
	again.seek_replay(replay.length - 1200.0)
	await _wait(0.5)
	await _shot("wiedergabe")
	var at := replay.clock
	var near := replay._around()
	_check(near[0].at <= at and at <= near[1].at and near[1].at - near[0].at < 200.0 and near[0].eye.distance_to(replay.steps[0].eye) > 1.0, "mitten im Laufen")
	_check(again.camera.position.distance_to(near[0].eye) < 0.5, "Kamera wie beim Spieler")
	_check(again.predicted_position().distance_to(near[0].body) < 0.3, "Figur wie beim Spieler (%.2f m)" % again.predicted_position().distance_to(near[0].body))
	_check(absf(again.render_tick - near[0].cmd.view_tick) < 1.5, "Darstellungszeit wie beim Spieler (%.1f, dort %.1f)" % [again.render_tick, near[0].cmd.view_tick])
	again.seek_replay(at - 1500.0)
	await _wait(0.2)
	_check(replay.clock < at and again.latest.tick <= live and again.snapshots.size() > 5, "Zurückspringen")
	await _until(func() -> bool: return replay.at_end(), 10.0)
	await _wait(0.2)
	_check(again.connected, "am Ende bleibt das Bild stehen")
	again.queue_free()
	DirAccess.remove_absolute(copy)
	print("RESULT ", "ok" if failed == 0 else "FAIL")
	game.disconnect_now()
	get_tree().quit(int(failed > 0))


## Der Autopilot kämpft; danach muss die Auswertung zu jedem Schuss dasselbe sagen wie der Server.
func _check_fight() -> void:
	await _until(func() -> bool: return game.stats.hits >= 12, 40.0)
	await _wait(1.0)
	var copy := "user://bericht-kampf.zip"
	preload("res://scripts/bug_report.gd")._pack(copy, "Kampf", {"protocol": Net.VERSION, "player": game.my_id, "team": game.team, "time": "", "version": "", "os": "", "gpu": "", "fps": 0, "map": game.level.id}, game.net.recorder.cut())
	var replay := Game.Replay.new(copy)
	DirAccess.remove_absolute(copy)
	var lines := replay.analyse()
	print("\n".join(lines))
	var count := func(word: String) -> int: return Array(lines).filter(func(l: String) -> bool: return l.contains(word)).size()
	_check(count.call("TREFFER") >= 5, "%d Treffer erkannt" % count.call("TREFFER"))
	_check(count.call("UNKLAR") == 0, "kein Schuss widerspricht dem Server (%d)" % count.call("UNKLAR"))
	# Dieser Server nimmt keine Berichte an: Die Datei muss hier liegen bleiben.
	var report: PanelContainer = game.hud.report
	game.hud.toggle_menu()
	game.hud.open_report()
	_check(await _until(func() -> bool: return report.visible and not game.hud._menu.visible, 3.0), "Dialog aus dem Menü")
	report._text.text = "Test"
	report._refresh()
	report._submit()
	_check(await _until(func() -> bool: return not report.busy(), 10.0) and FileAccess.file_exists(report._path), "abgelehnter Bericht bleibt auf dem Rechner")
	_check(game.feed.any(func(f: Dictionary) -> bool: return String(f.get("text", "")).contains("Er liegt unter")), "Meldung nennt die Datei")
	DirAccess.remove_absolute(report._path)
	print("RESULT ", "ok" if failed == 0 else "FAIL")
	get_tree().quit(int(failed > 0))
