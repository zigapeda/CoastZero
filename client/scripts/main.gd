extends Node
## Startmenü, Kommandozeile und Wechsel zwischen Menü und Spiel.

const Graphics = preload("res://scripts/graphics.gd")
const LanBrowser = preload("res://scripts/lan_browser.gd")
const HostedServer = preload("res://scripts/hosted_server.gd")
const HostMenu = preload("res://scripts/host_menu.gd")
const Music = preload("res://scripts/music.gd")
const LicenseDialog = preload("res://scripts/license_dialog.gd")
const PrivacyDialog = preload("res://scripts/privacy_dialog.gd")
const ServerPrivacy = preload("res://scripts/server_privacy.gd")
const KeepBox = preload("res://scripts/keep_box.gd")
const Seal = preload("res://scripts/seal.gd")
const SETTINGS := "user://settings.cfg"

var _options := {}
var _menu: CanvasLayer
var _ip: LineEdit
var _name: LineEdit
var _sensitivity: HSlider
var _message: Label
var _music: Music
var _game: Game
var _browser: LanBrowser
var _hosted := HostedServer.new()
var _starting_host := false
## Siegel eingegebener Serverpasswörter je Adresse, nur bis zum Beenden.
var _seals := {}
var _forget := Button.new()
var _password_dialog := ConfirmationDialog.new()
var _password := LineEdit.new()
var _keep := KeepBox.new("diesem Server beitreten.")
var _server_privacy := ServerPrivacy.new()
var _privacy_address := ""
var _privacy_text := ""
var _password_address := ""
var _password_key := ""


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and arg.contains("="):
			var eq := arg.find("=")
			_options[arg.substr(2, eq - 2)] = arg.substr(eq + 1)
	# Testläufe behalten ihr Fenster und fassen die Einstellungen nicht an.
	if _options.has("graphics-test"):
		Graphics.path = "user://grafiktest.cfg"
	elif not _scripted() and not _options.has("menu-shot"):
		Graphics.restore()
	_build_menu()
	if _options.has("graphics-test"):
		var probe: Node = load("res://tests/graphics_probe.gd").new()
		probe.set("out", _options["graphics-test"])
		add_child(probe)
	if _options.has("menu-shot"):
		_menu_shot.call_deferred(_options["menu-shot"])
	elif _options.has("connect"):
		_connect_to(_options.connect)
	elif _options.has("replay-check"):
		var report := Game.Replay.new(_options["replay-check"])
		print("\n".join(report.analyse()) if report.error.is_empty() else report.error)
		get_tree().quit(int(not report.error.is_empty()))
	elif _options.has("replay"):
		_start_replay(_options.replay)


func _scripted() -> bool:
	return _options.has("autopilot") or _options.has("input-test")


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed:
		return
	if _game != null and _game.replay != null and _steer_replay(key.physical_keycode):
		get_viewport().set_input_as_handled()
		return
	if key.echo:
		return
	if key.keycode == KEY_F11 or (key.alt_pressed and key.keycode in [KEY_ENTER, KEY_KP_ENTER]):
		get_viewport().set_input_as_handled()
		Graphics.toggle_fullscreen()


## Nur für die Abnahme: Startmenü als Bild speichern und beenden.
func _menu_shot(path: String) -> void:
	await get_tree().create_timer(0.5).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	get_tree().quit()


func _build_menu() -> void:
	var config := ConfigFile.new()
	config.load(SETTINGS)
	_menu = CanvasLayer.new()
	add_child(_menu)
	# Füllt jedes Bildformat; was übersteht, wird abgeschnitten.
	var back := TextureRect.new()
	back.texture = preload("res://images/menu.jpg")
	back.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	back.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu.add_child(back)
	_solid_tooltips()
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu.add_child(center)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 6)
	center.add_child(layout)
	var header := VBoxContainer.new()
	layout.add_child(header)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 24)
	layout.add_child(columns)
	var column := VBoxContainer.new()
	column.custom_minimum_size = Vector2(520, 0)
	column.add_theme_constant_override("separation", 5)
	_panel(columns).add_child(column)

	var title := Label.new()
	title.text = "COAST ZERO"
	title.add_theme_font_size_override("font_size", 44)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_outline(title, 10)
	header.add_child(title)
	var sub := Label.new()
	sub.text = "LAN-Gefechte: gemeinsam gegen Bots oder in zwei Teams"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_outline(sub, 6)
	header.add_child(sub)

	_name = _field(column, "Name", config.get_value("player", "name", "Rekrut"))
	_name.max_length = 16

	column.add_child(_label("Mausempfindlichkeit"))
	_sensitivity = HSlider.new()
	_sensitivity.min_value = 0.0008
	_sensitivity.max_value = 0.006
	_sensitivity.step = 0.0001
	_sensitivity.value = config.get_value("player", "sensitivity", 0.0022)
	column.add_child(_sensitivity)

	column.add_child(_label("Musik"))
	_music = Music.new()
	column.add_child(_music)

	column.add_child(Graphics.new())

	var actions := HBoxContainer.new()
	column.add_child(actions)
	var licenses := LicenseDialog.new()
	_menu.add_child(licenses)
	var license_button := Button.new()
	license_button.text = "Lizenzen"
	license_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	license_button.pressed.connect(func() -> void: licenses.popup_centered_clamped(Vector2i(850, 580)))
	actions.add_child(license_button)
	var privacy := PrivacyDialog.new()
	_menu.add_child(privacy)
	var privacy_button := Button.new()
	privacy_button.text = "Datenschutz"
	privacy_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	privacy_button.pressed.connect(func() -> void: privacy.popup_centered_clamped(Vector2i(850, 580)))
	actions.add_child(privacy_button)
	_forget.text = "Gemerkte Passwörter löschen"
	_forget.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_forget.disabled = not Seal.any_stored()
	_forget.pressed.connect(func() -> void:
		Seal.forget_all()
		_seals.clear()
		_forget.disabled = not Seal.any_stored()
		_message.text = "Passwörter konnten nicht gelöscht werden." if Seal.any_stored() else "Gemerkte Passwörter gelöscht.")
	actions.add_child(_forget)
	column.add_child(preload("res://scripts/update_menu.gd").new())

	_build_quit()
	_build_multiplayer(columns, config)
	_build_password_dialog()
	_server_privacy.confirmed.connect(func() -> void:
		ServerPrivacy.remember(_privacy_text)
		# Gemerkt hat sich die Adresse schon der erste Versuch.
		_connect_to(_privacy_address, false))
	_menu.add_child(_server_privacy)
	_message = Label.new()
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.add_theme_color_override("font_color", Color(1.0, 0.7, 0.5))
	_outline(_message, 6)
	layout.add_child(_message)

	var help := _label("WASD laufen · Shift sprinten · Leertaste springen · Strg ducken · C hinlegen\nLinksklick schießen · Rechts halten zum Zielen\n1–4 oder Mausrad: Hauptwaffe, Pistole, Ausrüstung · M Karte mit Klasse und Team\nE ein-/aussteigen · F1–F8 Sitzplatz · F heilen · R nachladen · Tab Liste · Esc Menü · F11 Vollbild")
	help.add_theme_font_size_override("font_size", 13)
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_outline(help, 6)
	layout.add_child(help)
	if not _scripted() and not _options.has("connect"):
		_browser.set_active(true)
		_music.play()


## Für sich in der Ecke oben rechts, abseits der Einstellungen.
func _build_quit() -> void:
	var quit := Button.new()
	quit.text = "Beenden"
	quit.custom_minimum_size = Vector2(120, 40)
	quit.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	quit.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	quit.pressed.connect(func() -> void: get_tree().quit())
	_menu.add_child(quit)


## Deckend, sonst mischt sich der Hinweis mit der Schrift dahinter. Im Standard-Theme gilt es auch in Dialogen
## und im Spiel.
func _solid_tooltips() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.13, 0.16)
	style.border_color = Color(0.45, 0.55, 0.6)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(8)
	ThemeDB.get_default_theme().set_stylebox("panel", "TooltipPanel", style)


func _build_password_dialog() -> void:
	_password.secret = true
	_password.max_length = Net.MAX_PASSWORD
	_password.custom_minimum_size.x = 320
	_password_dialog.ok_button_text = "Beitreten"
	_password_dialog.cancel_button_text = "Abbrechen"
	var fields := VBoxContainer.new()
	fields.add_child(_password)
	fields.add_child(_keep)
	_password_dialog.add_child(fields)
	_password_dialog.register_text_enter(_password)
	_password_dialog.confirmed.connect(func() -> void:
		if not _password.text.is_empty():
			_seals[_password_key] = Seal.create(_password.text, Seal.JOIN, _keep.button_pressed)
		# Gemerkt hat sich die Adresse schon der erste Versuch.
		_connect_to(_password_address, false))
	_menu.add_child(_password_dialog)


func _ask_privacy(address: String, statement: String) -> void:
	_privacy_address = address
	_privacy_text = statement
	_server_privacy.ask(address, statement)


func _ask_password(address: String, key: String, title: String) -> void:
	_password_address = address
	_password_key = key
	_keep.button_pressed = true
	_password.clear()
	_password_dialog.title = title
	_password_dialog.popup_centered()
	_password.grab_focus()


func _build_multiplayer(parent: HBoxContainer, config: ConfigFile) -> void:
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 490
	column.add_theme_constant_override("separation", 6)
	_panel(parent).add_child(column)
	_browser = LanBrowser.new()
	_browser.join_requested.connect(_connect_to)
	column.add_child(_browser)

	column.add_child(_label("Direkt beitreten"))
	var direct := HBoxContainer.new()
	column.add_child(direct)
	_ip = LineEdit.new()
	_ip.text = config.get_value("net", "server", "")
	_ip.placeholder_text = "IP oder Hostname, optional mit Port"
	_ip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	direct.add_child(_ip)
	var join := Button.new()
	join.text = "Beitreten"
	join.pressed.connect(func() -> void: _connect_to(_ip.text))
	_ip.text_submitted.connect(_connect_to)
	direct.add_child(join)

	var kept := {"difficulty": _saved_difficulty(config)}
	for key: String in HostedServer.OPTIONS:
		if key != "difficulty" and config.has_section_key("host", key):
			kept[key] = config.get_value("host", key)
	var host := HostMenu.new(config.get_value("host", "rotation", ""), kept)
	host.host_requested.connect(func(rotation: String, settings: Dictionary, password: String) -> void:
		var saved := ConfigFile.new()
		saved.load(SETTINGS)
		saved.set_value("host", "rotation", rotation)
		for key: String in settings:
			saved.set_value("host", "level" if key == "difficulty" else key, settings[key])
		saved.save(SETTINGS)
		host.set_busy(true)
		await _start_host(rotation, settings, password)
		host.set_busy(false))
	column.add_child(host)


## Früher gab es nur vier Stufen unter `difficulty`: stehende Bots, Normal, Schwer und Extrem.
static func _saved_difficulty(config: ConfigFile) -> int:
	var old: int = config.get_value("host", "difficulty", 1)
	return config.get_value("host", "level", old + 2 if old > 0 else 0)


## rotation: eine Map oder die ganze Mapreihenfolge, wie sie `--map` des Servers erwartet.
func _start_host(rotation: String, settings := {}, password := "") -> void:
	if _game != null or _starting_host:
		return
	if password.to_utf8_buffer().size() > Net.MAX_PASSWORD:
		_message.text = "Das Passwort ist zu lang."
		return
	# Der Host ist immer Admin, und nur er: Das Passwort dafür kennt niemand sonst.
	var admin_password := Crypto.new().generate_random_bytes(16).hex_encode()
	var port := LanBrowser.DEFAULT_PORT
	var error := _hosted.start(rotation, settings, port, password, admin_password)
	if not error.is_empty():
		_message.text = error
		return

	_starting_host = true
	_message.text = "Lokaler Server startet …"
	var deadline := Time.get_ticks_msec() + 10000
	while _hosted.running() and not _hosted.is_ready() and Time.get_ticks_msec() < deadline:
		await get_tree().create_timer(0.05).timeout
	_starting_host = false
	if _hosted.running() and _hosted.is_ready():
		_connect_to("127.0.0.1", false)
		# Der Host tippt sein Passwort beim Start ein, gemerkt wird davon nichts.
		_game.seal_address = ""
		_game.is_host = true
		_game.join_seal = null if password.is_empty() else Seal.create(password, Seal.JOIN)
		_game.admin_seal = Seal.create(admin_password, Seal.ADMIN)
	else:
		_hosted.stop()
		_message.text = "Serverstart fehlgeschlagen. Prüfe, ob UDP-Port %d bereits belegt ist." % port


func _exit_tree() -> void:
	_save_class()
	_hosted.stop()


## Halbdurchsichtige Fläche, damit die Felder vor dem Hintergrundbild lesbar bleiben.
func _panel(parent: Node) -> PanelContainer:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.09, 0.11, 0.62)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(8)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	return panel


func _outline(label: Label, size: int) -> void:
	label.add_theme_constant_override("outline_size", size)
	label.add_theme_color_override("font_outline_color", Color(0.03, 0.06, 0.08, 0.85))


func _label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	return l


func _field(parent: Node, caption: String, value: String) -> LineEdit:
	parent.add_child(_label(caption))
	var edit := LineEdit.new()
	edit.text = value
	parent.add_child(edit)
	return edit


func _connect_to(address: String, remember_address := true) -> void:
	if _game != null or _starting_host:
		return
	address = address.strip_edges()
	var host := address
	var port_text := str(LanBrowser.DEFAULT_PORT)
	if address.begins_with("["):
		var close := address.find("]")
		host = address.substr(1, close - 1) if close > 1 else ""
		if close >= 0 and close + 1 < address.length():
			port_text = address.substr(close + 2) if address[close + 1] == ":" else ""
	elif address.count(":") == 1:
		host = address.get_slice(":", 0)
		port_text = address.get_slice(":", 1)
	var port := port_text.to_int()
	if host.is_empty() or (host.contains(":") and not host.is_valid_ip_address()) \
			or not port_text.is_valid_int() or port < 1 or port > 65535:
		_message.text = "Gib eine IP oder einen Hostnamen ein, etwa 192.168.1.20:47800."
		return
	var scripted := _options.has("autopilot")
	if not _scripted():
		var config := ConfigFile.new()
		# Die Grafikeinstellungen stehen in derselben Datei.
		config.load(SETTINGS)
		if remember_address:
			config.set_value("net", "server", address)
		config.set_value("player", "name", _name.text)
		config.set_value("player", "sensitivity", _sensitivity.value)
		config.save(SETTINGS)

	_game = Game.new()
	_game.host = host
	_game.port = port
	_game.address = address
	if _options.has("password"):
		_game.join_seal = Seal.create(_options.password, Seal.JOIN)
	if _options.has("admin-password"):
		_game.admin_seal = Seal.create(_options["admin-password"], Seal.ADMIN)
	if not _scripted() and _game.join_seal == null and _game.admin_seal == null:
		var key := "%s:%d" % [host.to_lower(), port]
		_game.seal_address = key
		_game.join_seal = _seals[key] if _seals.has(key) else Seal.recall(key, Seal.JOIN)
		_game.admin_seal = Seal.recall(key, Seal.ADMIN)
	_game.skip_privacy = _scripted()
	_game.player_name = _options.get("name", _name.text)
	var classes := {"rifle": 0, "sniper": 1, "medic": 2, "engineer": 3}
	_game.wanted_class = classes.get(_options.get("class", ""), _saved_class())
	if _scripted():
		_game.wanted_team = int(_options.get("side", "1"))
		_game.quick_start = true
	_game.sensitivity = _sensitivity.value
	if scripted:
		_game.autopilot = Autopilot.new()
		_game.autopilot.configure(_options)
		_game.add_child(_game.autopilot)
	_game.left.connect(_on_left)
	_browser.set_active(false)
	_music.fade_out()
	_menu.visible = false
	add_child(_game)
	if _options.has("input-test"):
		_game.force_captured = true
		var probe: Node = load({"gear": "res://tests/gear_probe.gd", "death": "res://tests/death_probe.gd", "self": "res://tests/self_probe.gd", "seat": "res://tests/seat_probe.gd", "report": "res://tests/report_probe.gd", "night": "res://tests/night_probe.gd", "hud": "res://tests/hud_probe.gd", "highlights": "res://tests/highlights_probe.gd"}.get(_options["input-test"], "res://tests/input_probe.gd")).new()
		probe.set("game", _game)
		_game.add_child(probe)


## Die zuletzt gespielte Klasse ist auf der Einstiegskarte vorausgewählt.
func _saved_class() -> int:
	var config := ConfigFile.new()
	config.load(SETTINGS)
	return clampi(config.get_value("player", "class", 0), 0, 3)


func _save_class() -> void:
	if _game == null or _game.replay != null or _scripted():
		return
	var config := ConfigFile.new()
	config.load(SETTINGS)
	config.set_value("player", "class", _game.wanted_class)
	config.save(SETTINGS)


const REPLAY_SPEEDS := [0.1, 0.25, 0.5, 1.0, 2.0, 4.0]


## Fehlerbericht ansehen (tools/bugreport.sh --play)
func _start_replay(path: String) -> void:
	var replay := Game.Replay.new(path)
	if not replay.error.is_empty():
		_message.text = replay.error
		return
	print("\n".join(replay.analyse()))
	_game = Game.new()
	_game.replay = replay
	_game.force_captured = true
	_game.left.connect(_on_left)
	_browser.set_active(false)
	_music.fade_out()
	_menu.visible = false
	add_child(_game)


func _steer_replay(key: Key) -> bool:
	var replay := _game.replay
	match key:
		KEY_SPACE:
			replay.paused = not replay.paused
		KEY_LEFT, KEY_RIGHT:
			_game.seek_replay(replay.clock + (5000.0 if key == KEY_RIGHT else -5000.0))
		KEY_UP, KEY_DOWN:
			replay.speed = REPLAY_SPEEDS[clampi(REPLAY_SPEEDS.find(replay.speed) + (1 if key == KEY_UP else -1), 0, REPLAY_SPEEDS.size() - 1)]
		KEY_ESCAPE:
			_game.disconnect_now()
			return true
		_:
			return false
	Engine.time_scale = 0.0 if replay.paused else replay.speed
	return true


func _on_left(reason: String) -> void:
	Engine.time_scale = 1.0
	_save_class()
	var address := _game.address
	var password_needed := _game.password_needed
	var statement := _game.privacy_text if _game.privacy_needed else ""
	var key := _game.seal_address
	var seal := _game.join_seal
	_game.queue_free()
	_game = null
	_hosted.stop()
	_menu.visible = true
	if not _scripted():
		_browser.set_active(true)
		_music.play()
	_message.text = reason
	_forget.disabled = not Seal.any_stored()
	if _options.has("autopilot") and not reason.is_empty():
		print("CHECK FAIL Verbindung: ", reason)
		get_tree().quit(1)
	elif not statement.is_empty():
		_ask_privacy(address, statement)
	elif password_needed and not _scripted():
		_seals.erase(key)
		var title := "Der Server verlangt ein Passwort"
		if seal != null:
			title = "Gemerktes Passwort passt nicht mehr" if seal.stored else "Falsches Passwort – noch einmal"
		_ask_password(address, key, title)
