extends SceneTree
## Tritt über das Startmenü einem Server mit Datenschutzerklärung bei: Erst lesen, dann geht der Name hinaus.
## Aufruf: Godot --headless --path client --script res://tests/privacy_probe.gd -- --port=N --text=DATEI [--shots=ORDNER]

const ServerPrivacy := preload("res://scripts/server_privacy.gd")
var _options := {}
var _failed := false
var _menu: Node


func _initialize() -> void:
	create_timer(50.0).timeout.connect(func() -> void:
		print("CHECK FAIL [datenschutz] nicht fertig geworden")
		quit(1))
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("CHECK %s [datenschutz] %s" % ["ok  " if ok else "FAIL", what])
	_failed = _failed or not ok


func _until(done: Callable, secs := 6.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(secs * 1000)
	while not done.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await create_timer(0.05).timeout
	return true


func _shot(name: String) -> void:
	if _options.has("shots"):
		await create_timer(0.3).timeout
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(_options.shots.path_join(name + ".png"))


## Zahl der Spieler laut LAN-Suche
func _players() -> int:
	var net := Net.new()
	net.open("127.0.0.1", int(_options.port))
	for i in 20:
		net.peer.put_packet(Net.discovery_query(5))
		await create_timer(0.1).timeout
		for msg: Dictionary in net.receive():
			if msg.kind == Net.SERVER_INFO:
				net.close()
				return msg.players
	return -1


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		_options[arg.get_slice("=", 0).trim_prefix("--")] = arg.substr(arg.find("=") + 1)
	var text := FileAccess.get_file_as_string(_options.text).strip_edges()
	ServerPrivacy.path = "user://datenschutz-test.cfg"
	DirAccess.remove_absolute(ServerPrivacy.path)
	_menu = load("res://menu.tscn").instantiate()
	root.add_child(_menu)
	await _tooltip()
	var address := "127.0.0.1:" + str(_options.port)
	var dialog: ConfirmationDialog = _menu._server_privacy

	_menu._connect_to(address, false)
	_check(await _until(func() -> bool: return dialog.visible), "Erklärung erscheint vor dem Beitritt")
	_check(dialog._text.text == text, "Text vollständig (%d Bytes)" % text.to_utf8_buffer().size())
	_check(_menu._game == null and await _players() == 0, "noch nicht beigetreten")
	await _shot("erklaerung")
	dialog.hide()
	dialog.canceled.emit()
	_check(not ServerPrivacy.known(text), "Abbrechen merkt sich nichts")

	_menu._connect_to(address, false)
	await _until(func() -> bool: return dialog.visible)
	dialog.hide()
	dialog.confirmed.emit()
	_check(await _joined(), "nach dem Lesen beigetreten")
	if _menu._game != null:
		var hud: Hud = _menu._game.hud
		hud.toggle_menu()
		_check(hud._privacy_button.visible, "Erklärung im Esc-Menü")
		await _shot("esc")
		hud._privacy_button.pressed.emit()
		await _shot("nachlesen")
		_menu._game.disconnect_now()
	_check(FileAccess.get_file_as_string(ServerPrivacy.path).contains(text.sha256_text()), "Prüfsumme gemerkt")

	_menu._connect_to(address, false)
	_check(await _joined() and not dialog.visible, "beim zweiten Mal ohne Rückfrage")
	if _menu._game != null:
		_menu._game.disconnect_now()
	DirAccess.remove_absolute(ServerPrivacy.path)
	_menu.queue_free()
	await create_timer(0.2).timeout
	print("RESULT %s [datenschutz]" % ("FAIL" if _failed else "pass"))
	quit(int(_failed))


func _joined() -> bool:
	return await _until(func() -> bool:
		if _menu._game != null:  # Die Teamwahl prüft admin_probe.gd.
			_menu._game.wanted_team = 1
			_menu._game.quick_start = true
		return _menu._game != null and _menu._game.connected and not _menu._game.latest.is_empty())


## Nur für die Bilder: Startmenü und ein Hinweis über anderer Schrift.
func _tooltip() -> void:
	if not _options.has("shots"):
		return
	await _shot("menue")
	var move := InputEventMouseMotion.new()
	for x in 5:
		move = move.duplicate()
		move.position = _options.get("hover", "900,400").split(",")[0].to_float() * Vector2.RIGHT + _options.get("hover", "900,400").split(",")[1].to_float() * Vector2.DOWN + Vector2(x, 0)
		move.global_position = move.position
		root.push_input(move)
		await process_frame
	await create_timer(1.0).timeout
	await _shot("tooltip")
