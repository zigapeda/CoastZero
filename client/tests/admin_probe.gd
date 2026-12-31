extends SceneTree
## Hostet mit Serverpasswort und bedient die Serververwaltung über ihre Knöpfe; meldet sich dann an einem
## eigenständigen Server mit Adminpasswort an.
## Aufruf: Godot --headless --path client --script res://tests/admin_probe.gd [-- PAKET.pck | --shots=ORDNER]

const Seal := preload("res://scripts/seal.gd")
const HostedServer := preload("res://scripts/hosted_server.gd")
const PORT := 47800
var _menu: Node
var _guest := Net.new()
var _failed := false
var _shots := ""


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> bool:
	print("CHECK %s %s" % ["OK" if ok else "FAIL", what])
	_failed = _failed or not ok
	return ok


func _until(done: Callable, secs := 5.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(secs * 1000)
	while not done.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await create_timer(0.05).timeout
	return true


func _click(at: Vector2) -> void:
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.position = at
		event.global_position = at
		root.push_input(event, true)
	await process_frame


func _shot(name: String) -> void:
	if not _shots.is_empty():
		await create_timer(0.3).timeout
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(_shots.path_join(name + ".png"))


## Tritt als Gast bei und liefert die Antwort des Servers.
func _join(nonce: int, password: String) -> Dictionary:
	var challenge := PackedByteArray()
	var seal: Seal = null if password.is_empty() else Seal.create(password, Seal.JOIN)
	while seal != null and seal.key().is_empty():
		await create_timer(0.05).timeout
	for i in 30:
		_guest.send_hello(nonce, "Gast", seal, challenge)
		await create_timer(0.1).timeout
		for msg: Dictionary in _guest.receive():
			if msg.get("nonce") != nonce:
				continue
			if msg.kind == Net.CHALLENGE and not password.is_empty():
				challenge = msg.challenge
			elif msg.kind in [Net.WELCOME, Net.REJECT, Net.CHALLENGE]:
				return msg
	return {}


## Befehl des Gastes, der nur Team 2 wählt.
func _choice() -> Dictionary:
	var cmd := {"seq": Time.get_ticks_msec(), "stance": 0, "buttons": 0, "yaw": 0.0, "pitch": 0.0, "view_tick": 0.0, "cls": 0, "slot": 0, "spawn": 0, "team": 2, "kit": 0, "ping": 0, "ping_kind": 0, "ping_at": Vector3.ZERO}
	for key: String in Net.COUNTERS:
		cmd[key] = cmd.get(key, 0)
	return cmd


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.substr(8)
		elif arg.ends_with(".pck"):
			_check(ProjectSettings.load_resource_pack(arg), "Testpaket geladen")
	Seal.path = "user://siegel-test.cfg"
	Seal.forget_all()
	_check(Seal.pbkdf2("password".to_utf8_buffer(), "salt".to_utf8_buffer(), 4096).hex_encode() == "c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a", "PBKDF2 wie im Server")
	_menu = load("res://menu.tscn").instantiate()
	root.add_child(_menu)
	await _shot("menue")
	await _menu._start_host("coast:once,flusstal:once", {"players": 8, "ratio": "0:8", "difficulty": 0, "supply": 44, "time": 12}, "geheim")
	var game: Game = _menu._game
	if not _check(game != null, "Host gestartet"):
		quit(1)
		return
	_check(await _until(func() -> bool: return game.admin.get("admin", false) and not game.lobby.is_empty()), "Host ist sofort Admin")
	var hud := game.hud
	_check(game.team_screen() and game.latest.is_empty() and game.team_info(1).bots == 8 and game.team_info(0).bots == 0, "erst die Teamwahl, mit den Bots beider Teams")
	await _shot("team")
	await _click(hud.team_rect(hud._canvas.size, 0).get_center())
	_check(await _until(func() -> bool: return not game.latest.is_empty() and game.deploying()) and game.team == 0 and not game.alive(), "Team 1 gewählt, jetzt Klasse und Einstiegspunkt")
	await _shot("einstieg")
	await _click(hud.class_rect(hud._canvas.size, 2).get_center())
	game.choose_spawn(game.spawn_points()[-1].id)
	_check(await _until(func() -> bool: return game.alive()) and game.me.cls == 2, "als Sanitäter im Einsatz")
	game.toggle_overview()
	await _until(func() -> bool: return game._map_open)
	await _shot("karte")
	await _click(hud.team_button(hud._canvas.size).get_center())
	_check(game.team_screen(), "Teamwechsel über die Karte")
	await _shot("teamwechsel")
	var supply: int = game.latest.tickets
	await _click(hud.team_rect(hud._canvas.size, 1).get_center())
	_check(await _until(func() -> bool: return game.team == 1) and game.deploying() and game.level.team == 1, "in Team 2, wieder auf der Einstiegskarte")
	_check(game.latest.bot_tickets <= supply, "Wechsel kostet das alte Team höchstens Nachschub")
	game.open_teams()
	game.choose_team(0)
	_check(await _until(func() -> bool: return game.team == 0), "zurück in Team 1")
	game.choose_spawn(game.spawn_points()[-1].id)
	await _until(func() -> bool: return game.alive(), 15.0)
	hud.toggle_menu()
	_check(hud._admin_button.visible, "Verwaltung im Menü")
	await _shot("esc")
	hud._admin_button.pressed.emit()
	var panel: Node = hud._admin

	_guest.open("127.0.0.1", PORT)
	_check((await _join(1, "")).get("kind") == Net.CHALLENGE, "ohne Passwort kein Beitritt")
	_check((await _join(2, "falsch")).get("reason") == Net.REJECT_PASSWORD, "mit falschem Passwort abgelehnt")
	var welcome := await _join(3, "geheim")
	if _check(welcome.get("kind") == Net.WELCOME, "mit Passwort beigetreten"):
		_check(not welcome.admin_available, "Gast im gehosteten Spiel ohne Verwaltung")
		var guest_id := [0]
		await _until(func() -> bool:
			_guest.send_input(welcome.session, [_choice()])
			for m: Dictionary in _guest.receive():
				if m.kind == Net.SNAPSHOT:
					guest_id[0] = m.id
			return guest_id[0] != 0)
		var path := "Player%d" % guest_id[0]
		_check(await _until(func() -> bool: return panel._players.has_node(path)), "Gast steht in der Liste")
		await _shot("verwaltung")
		(panel._players.get_node(path + "/Kick") as Button).pressed.emit()
		var kicked := await _until(func() -> bool:
			_guest.send_input(welcome.session, [])
			return _guest.receive().any(func(m: Dictionary) -> bool: return m.kind == Net.REJECT and m.reason == Net.REJECT_KICKED))
		_check(kicked, "Gast hinausgeworfen")

	panel._map.select(LevelData.TITLES.keys().find("silo"))
	panel._map.item_selected.emit(panel._map.selected)
	_check(panel._start.get_item_text(1) == "Verteidigen: Silokammer", "Startseite nennt den Auftrag")
	panel._start.select(1)
	panel._change.pressed.emit()
	_check(await _until(func() -> bool: return game.level.id == "silo" and game.level.reversed), "Map gewechselt")
	panel._difficulty.item_selected.emit(2)
	panel._crew._players.value = 10
	_check(await _until(func() -> bool: return game.admin.difficulty == 2 and game.admin.players == 10 and game.admin.team_one == 0), "Bots eingestellt")
	_check(game.latest.tickets == Net.UNLIMITED and game.latest.bot_tickets < Net.UNLIMITED, "als Verteidiger unbegrenzter Nachschub")
	_check(panel._rules.values() == {"supply": 44, "time": 12}, "Regeln vom Hoststart")
	panel._rules._boxes.time.value = 7
	_check(await _until(func() -> bool: return game.admin.rules == [44, 7]), "Regeln geändert")
	panel._crew._players.value = 64
	panel._crew._ratio.value = 40
	_check(await _until(func() -> bool: return game.admin.players == 64 and game.admin.team_one == 40 and game.latest.entities.size() == 64), "40 : 24 mit 64 Figuren")
	_check(game.latest.entities.values().filter(func(e: Dictionary) -> bool: return e.foe).size() == 24, "24 Gegner")
	await _shot("seiten")
	panel._crew._bots.button_pressed = false
	_check(await _until(func() -> bool: return not game.admin.bots and not panel._crew._ratio.visible), "Bots aus")
	panel._crew._bots.button_pressed = true
	_check(await _until(func() -> bool: return game.admin.bots), "Bots wieder an")
	panel._next.pressed.emit()
	_check(await _until(func() -> bool: return game.level.id == "flusstal" and game.latest.time_left in [419, 420]), "nächste Map der Reihenfolge, mit neuer Zeit")
	var before: int = game.latest.round
	panel._restart.pressed.emit()
	_check(await _until(func() -> bool: return game.latest.round == before + 1), "Runde neu gestartet")

	game.disconnect_now()
	await create_timer(0.5).timeout
	OS.set_environment("COASTZERO_PASSWORD", "geheim")
	OS.set_environment("COASTZERO_ADMIN_PASSWORD", "chef")
	var dedicated := OS.create_process(HostedServer.executable_path("user://admin-probe.tmp"), ["--map", "flusstal", "--difficulty", "0", "--port", str(PORT)])
	OS.unset_environment("COASTZERO_PASSWORD")
	OS.unset_environment("COASTZERO_ADMIN_PASSWORD")
	_check(dedicated > 0, "eigenständiger Server gestartet")
	await create_timer(1.0).timeout

	# Über das Startmenü beitreten: Der Server fragt nach, ein falsches Passwort führt zur zweiten Frage.
	var second: Node = load("res://menu.tscn").instantiate()
	root.add_child(second)
	var asked := func() -> bool: return second._password_dialog.visible
	second._connect_to("127.0.0.1", false)
	_check(await _until(asked) and second._password_dialog.title.begins_with("Der Server"), "Startmenü fragt nach dem Passwort")
	await _shot("passwort")
	for attempt: String in ["falsch", "geheim"]:
		second._password.text = attempt
		second._password_dialog.hide()
		second._password_dialog.confirmed.emit()
		if attempt == "falsch":
			_check(await _until(asked) and second._password_dialog.title.begins_with("Falsch"), "falsches Passwort: zweite Frage")
	_check(await _until(func() -> bool: return second._game != null and second._game.connected), "zweiter Versuch klappt")
	if second._game != null:
		var other: Game = second._game
		_check(other.admin_available and not other.admin.get("admin", false), "Gast ist kein Admin")
		other.hud.toggle_menu()
		other.hud._admin_button.pressed.emit()
		var guest_panel: Node = other.hud._admin
		_check(guest_panel._login.visible and not guest_panel._controls.visible, "Gast sieht nur die Anmeldung")
		for attempt: String in ["falsch", "chef"]:
			var answers: Array = []
			other.admin_answered.connect(func(_action: int, result: int) -> void: answers.append(result), CONNECT_ONE_SHOT)
			guest_panel._password.text = attempt
			if attempt == "falsch":
				_check(not guest_panel._keep.button_pressed, "Adminpasswort wird nur auf Wunsch gemerkt")
			guest_panel._keep.button_pressed = true
			guest_panel._log_in()
			var wanted := Net.ADMIN_OK if attempt == "chef" else Net.ADMIN_WRONG_PASSWORD
			_check(await _until(func() -> bool: return answers == [wanted]), "Anmeldung im Spiel mit „%s“" % attempt)
		_check(await _until(func() -> bool: return guest_panel._controls.visible), "Gast ist jetzt Admin")
		var browser: Node = second._browser
		browser.set_active(true)
		_check(await _until(func() -> bool: return browser._found.get("127.0.0.1:%d" % PORT, {}).get("line", "").contains("(Passwort)")), "LAN-Liste zeigt das Passwort")
		browser.set_active(false)
		other.disconnect_now()
		await _check_seals(second)

	# Der Host braucht kein Passwort, um Admin zu sein.
	OS.kill(dedicated)
	await create_timer(0.5).timeout
	await _menu._start_host("coast")
	var plain: Game = _menu._game
	if _check(plain != null and await _until(func() -> bool: return plain.connected), "Host ohne Passwörter"):
		_check(await _until(func() -> bool: return plain.admin.get("admin", false)), "auch ohne Passwort Admin")
		plain.hud.toggle_menu()
		_check(plain.hud._admin_button.visible, "Verwaltung im Menü ohne Passwort")
		plain.disconnect_now()
	Seal.forget_all()
	quit(1 if _failed else 0)


## Nach dem ersten Mal geht es ohne Tippen, auch nach einem Neustart; ein altes Siegel führt zur Nachfrage.
func _check_seals(menu: Node) -> void:
	var address := "127.0.0.1:%d" % PORT
	var text := FileAccess.get_file_as_string(Seal.path)
	_check(text.contains(address) and not text.contains("geheim") and not text.contains("chef"), "Siegel statt Passwort gespeichert")
	if OS.get_name() != "Windows":
		_check(FileAccess.get_unix_permissions(Seal.path) == FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER, "nur für den Benutzer lesbar")
	var asked := func() -> bool: return menu._password_dialog.visible
	menu._seals.clear()
	menu._connect_to(address, false)
	_check(await _until(func() -> bool: return menu._game != null and menu._game.admin.get("admin", false)), "ohne Tippen beigetreten und Admin")
	if menu._game != null:
		menu._game.disconnect_now()

	var config := ConfigFile.new()
	config.load(Seal.path)
	for purpose: String in [Seal.JOIN, Seal.ADMIN]:
		config.set_value(purpose, address, "00".repeat(16) + " " + "11".repeat(32))
	config.save(Seal.path)
	menu._connect_to(address, false)
	_check(await _until(asked) and menu._password_dialog.title.begins_with("Gemerktes") and menu._keep.button_pressed, "altes Siegel: Nachfrage")
	await _shot("gemerkt")
	menu._password.text = "geheim"
	menu._keep.button_pressed = false
	menu._password_dialog.hide()
	menu._password_dialog.confirmed.emit()
	if _check(await _until(func() -> bool: return menu._game != null and menu._game.connected), "neues Passwort klappt"):
		_check(Seal.recall(address, Seal.JOIN) == null, "ohne Merken bleibt kein Siegel")
		_check(await _until(func() -> bool: return menu._game.admin.get("result") == Net.ADMIN_WRONG_PASSWORD), "altes Adminsiegel abgelehnt")
		menu._game.hud.toggle_menu()
		menu._game.hud._admin_button.pressed.emit()
		_check(menu._game.hud._admin._status.text.contains("passt nicht mehr"), "Verwaltung sagt warum")
		await _shot("anmeldung")
		menu._game.disconnect_now()
	_check(not menu._forget.disabled, "Löschen möglich")
	menu._forget.pressed.emit()
	_check(not FileAccess.file_exists(Seal.path) and menu._forget.disabled, "gemerkte Passwörter gelöscht")
	var kept := Seal.create("x", Seal.JOIN, true)
	await _until(func() -> bool: return not kept.key().is_empty())
	kept.settle("fe80::1%en0:47800")
	var back := Seal.recall("fe80::1%en0:47800", Seal.JOIN)
	_check(back != null and back.key() == kept.key() and back.id == kept.id, "IPv6-Adresse als Schlüssel")
	Seal.forget_all()
