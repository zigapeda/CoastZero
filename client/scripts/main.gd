extends Node
## Startmenü, Kommandozeile und Wechsel zwischen Menü und Spiel.

const Graphics = preload("res://scripts/graphics.gd")
const MenuStyle = preload("res://scripts/menu_style.gd")
const Settings = preload("res://scripts/settings.gd")
const Bindings := preload("res://scripts/bindings.gd")
const Kit = preload("res://scripts/kit.gd")
const LoadoutMenu = preload("res://scripts/loadout_menu.gd")
const UpdateMenu = preload("res://scripts/update_menu.gd")
const LanBrowser = preload("res://scripts/lan_browser.gd")
const HostedServer = preload("res://scripts/hosted_server.gd")
const HostMenu = preload("res://scripts/host_menu.gd")
const Music = preload("res://scripts/music.gd")
const LicenseDialog = preload("res://scripts/license_dialog.gd")
const AgeLabel = preload("res://scripts/age_label.gd")
const PrivacyDialog = preload("res://scripts/privacy_dialog.gd")
const ServerPrivacy = preload("res://scripts/server_privacy.gd")
const KeepBox = preload("res://scripts/keep_box.gd")
const Seal = preload("res://scripts/seal.gd")
const MenuBackdrop := preload("res://menu_backdrop.tscn")
const MenuBackground := preload("res://images/menu.jpg")
const SETTINGS := "user://settings.cfg"
enum Tab {JOIN, HOST, CLASSES, SETTINGS}
const TAB_TITLES := ["Spiel beitreten", "Spiel hosten", "Klassen", "Einstellungen"]
const TAB_ICONS := ["play", "servers", "rifleman", "gear"]

var _options := {}
var _menu: CanvasLayer
var _menu_background: TextureRect
var _backdrop_viewport: SubViewport
var _ip: LineEdit
var _name: LineEdit
## Seiten des Menüs; gewählt wird links, nicht über Reiter.
var _tabs := TabContainer.new()
var _nav: Array[Button] = []
var _updates: UpdateMenu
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
		Settings.restore()
		Bindings.restore()
		Kit.restore()
	Kit.frozen = _scripted()
	_build_menu()
	_show_menu_backdrop.call_deferred()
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


## Eigene 3D-Welt, damit Kamera und Beleuchtung nicht ins Spiel oder in die Klassenvorschau wirken.
func _show_menu_backdrop() -> void:
	if _game != null or not _menu.visible or _backdrop_viewport != null:
		return
	if DisplayServer.get_name() == "headless" or _scripted() or _options.has("graphics-test"):
		return
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_backdrop_viewport = viewport
	_resize_menu_backdrop()
	_menu_background.add_child(viewport)
	viewport.add_child(MenuBackdrop.instantiate())
	await RenderingServer.frame_post_draw
	if is_instance_valid(viewport) and viewport == _backdrop_viewport:
		_menu_background.texture = viewport.get_texture()
		viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE


func _resize_menu_backdrop() -> void:
	if _backdrop_viewport != null:
		# Fensterpixel statt logischer UI-Größe (1280 × 720 als Layoutbasis).
		_backdrop_viewport.size = get_window().size.max(Vector2i(2, 2))


func _hide_menu_backdrop() -> void:
	if _backdrop_viewport == null:
		return
	_menu_background.texture = MenuBackground
	_backdrop_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_backdrop_viewport.process_mode = Node.PROCESS_MODE_DISABLED
	_backdrop_viewport.queue_free()
	_backdrop_viewport = null


func _build_menu() -> void:
	var config := ConfigFile.new()
	config.load(SETTINGS)
	_menu = CanvasLayer.new()
	add_child(_menu)
	# Füllt jedes Bildformat; was übersteht, wird abgeschnitten.
	_menu_background = TextureRect.new()
	_menu_background.texture = MenuBackground
	_menu_background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_menu_background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_menu_background.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_background.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	get_window().size_changed.connect(_resize_menu_backdrop)
	_menu.add_child(_menu_background)
	# Hinter Logo und Navigation dunkler, damit sie sich vom Bild abheben.
	var shade := TextureRect.new()
	var fade := GradientTexture1D.new()
	fade.gradient = Gradient.new()
	fade.gradient.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	fade.gradient.colors = PackedColorArray([Color(0.03, 0.05, 0.08, 0.88), Color(0.03, 0.05, 0.08, 0.74), Color(0.03, 0.05, 0.08, 0.0)])
	shade.texture = fade
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	shade.offset_right = 520
	_menu.add_child(shade)
	MenuStyle.apply()
	var frame := MenuStyle.margins(36, 30)
	_menu.add_child(frame)
	var sides := HBoxContainer.new()
	frame.add_child(sides)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 10)
	sides.add_child(left)
	left.add_child(MenuStyle.logo(228))
	var sub := _label("LAN-Gefechte · v%s" % ProjectSettings.get_setting("application/config/version"))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_outline(sub, 6)
	left.add_child(sub)
	var gap := Control.new()
	gap.custom_minimum_size.y = 14
	left.add_child(gap)
	for i in TAB_TITLES.size():
		var button := MenuStyle.nav(TAB_TITLES[i], TAB_ICONS[i])
		button.toggle_mode = true
		button.pressed.connect(func() -> void:
			_tabs.current_tab = i
			_show_choice())
		left.add_child(button)
		_nav.append(button)
	var quit := MenuStyle.nav("Beenden", "power")
	quit.pressed.connect(func() -> void: get_tree().quit())
	left.add_child(quit)
	left.add_child(AgeLabel.new())

	var middle := Control.new()
	middle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sides.add_child(middle)
	var layout := VBoxContainer.new()
	var panels := Theme.new()
	panels.set_stylebox("panel", "PanelContainer", MenuStyle.box(Color(MenuStyle.DARK, 0.66), MenuStyle.LINE, 20, 16))
	panels.set_stylebox("panel", "TabContainer", panels.get_stylebox("panel", "PanelContainer"))
	panels.set_stylebox("panel", "ItemList", MenuStyle.box(Color(0.04, 0.07, 0.1, 0.44), MenuStyle.LINE, 10, 8))
	layout.theme = panels
	layout.add_theme_constant_override("separation", 12)
	layout.custom_minimum_size.x = 860
	sides.add_child(layout)

	# Der Name gilt fürs Beitreten und fürs Hosten, also steht er über den Seiten.
	var card := PanelContainer.new()
	layout.add_child(card)
	var player := HBoxContainer.new()
	player.add_theme_constant_override("separation", 12)
	card.add_child(player)
	player.add_child(_label("Name"))
	_name = LineEdit.new()
	_name.text = config.get_value("player", "name", "Rekrut")
	_name.max_length = 16
	_name.custom_minimum_size.x = 220
	player.add_child(_name)
	var hint := _label("Team und Klasse wählst du nach dem Beitritt.")
	hint.add_theme_color_override("font_color", MenuStyle.DIM)
	player.add_child(hint)

	_tabs.tabs_visible = false
	# Alle Seiten gleich groß, sonst springt das Menü beim Wechseln.
	_tabs.use_hidden_tabs_for_min_size = true
	layout.add_child(_tabs)
	_build_join(_page(Tab.JOIN), config)
	_build_host(_page(Tab.HOST), config)
	var loadouts := LoadoutMenu.new()
	loadouts.cls = _saved_class()
	loadouts.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page(Tab.CLASSES).add_child(loadouts)
	_build_settings(_page(Tab.SETTINGS))

	_show_choice()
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
	if not _scripted() and not _options.has("connect"):
		_browser.set_active(true)
		_music.play()


func _show_choice() -> void:
	for i in _nav.size():
		_nav[i].set_pressed_no_signal(i == _tabs.current_tab)
		_nav[i].queue_redraw()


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


func _page(tab: Tab) -> VBoxContainer:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 10)
	_tabs.add_child(page)
	page.add_child(MenuStyle.heading(TAB_TITLES[tab]))
	return page


func _build_settings(page: VBoxContainer) -> void:
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 24)
	page.add_child(columns)
	var left := VBoxContainer.new()
	var right := VBoxContainer.new()
	for side: VBoxContainer in [left, right]:
		side.add_theme_constant_override("separation", 8)
		side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		columns.add_child(side)
	var settings := Settings.new()
	left.add_child(settings)
	var sound := HBoxContainer.new()
	sound.add_theme_constant_override("separation", 12)
	sound.add_child(_label("Titelmusik"))
	_music = Music.new()
	_music.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_music.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sound.add_child(_music)
	left.add_child(sound)
	left.add_child(Graphics.new())

	_updates = UpdateMenu.new()
	_updates.pending_changed.connect(func() -> void:
		_nav[Tab.SETTINGS].text = (TAB_TITLES[Tab.SETTINGS] + (" (Update)" if not _updates.pending.is_empty() else "")).to_upper())
	right.add_child(_updates)
	_forget.text = "Gemerkte Passwörter löschen"
	_forget.disabled = not Seal.any_stored()
	_forget.pressed.connect(func() -> void:
		Seal.forget_all()
		_seals.clear()
		_forget.disabled = not Seal.any_stored()
		_message.text = "Passwörter konnten nicht gelöscht werden." if Seal.any_stored() else "Gemerkte Passwörter gelöscht.")
	right.add_child(_forget)
	var actions := HBoxContainer.new()
	right.add_child(actions)
	for entry: Array in [["Lizenzen", LicenseDialog.new()], ["Datenschutz", PrivacyDialog.new()]]:
		var dialog: Window = entry[1]
		_menu.add_child(dialog)
		var button := Button.new()
		button.text = entry[0]
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(func() -> void: dialog.popup_centered_clamped(Vector2i(850, 580)))
		actions.add_child(button)

	page.add_child(HSeparator.new())
	page.add_child(MenuStyle.heading("Tasten", 16))
	var help := _label(_key_help())
	settings.keys_changed.connect(func() -> void: help.text = _key_help())
	help.add_theme_font_size_override("font_size", 14)
	page.add_child(help)


func _key_help() -> String:
	var k := Bindings.label
	return "%s laufen · %s sprinten · %s springen · %s ducken · %s hinlegen\n%s schießen · %s zielen\n%s, %s, %s, %s: Hauptwaffe, Pistole, Ausrüstung · %s Karte mit Klasse und Team\n%s ein-/aussteigen · %s heilen · %s nachladen · %s Liste · Esc Menü · F11 Vollbild" % [
		Bindings.moves(), k.call("sprint"), k.call("jump"), k.call("crouch"), k.call("prone"), k.call("fire"), k.call("aim"),
		k.call("slot1"), k.call("slot2"), k.call("slot3"), k.call("slot4"), k.call("map"), k.call("use"), k.call("ability"), k.call("reload"), k.call("score")]


func _build_join(column: VBoxContainer, config: ConfigFile) -> void:
	_browser = LanBrowser.new()
	_browser.join_requested.connect(_connect_to)
	_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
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


func _build_host(column: VBoxContainer, config: ConfigFile) -> void:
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
	host.size_flags_vertical = Control.SIZE_EXPAND_FILL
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


func _outline(label: Label, size: int) -> void:
	label.add_theme_constant_override("outline_size", size)
	label.add_theme_color_override("font_outline_color", Color(0.03, 0.06, 0.08, 0.85))


func _label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	return l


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
	_game.forced_kit = int(_options.get("kit", "0" if _scripted() else "-1"))
	if _scripted():
		_game.wanted_team = int(_options.get("side", "1"))
		_game.quick_start = true
	if scripted:
		_game.autopilot = Autopilot.new()
		_game.autopilot.configure(_options)
		_game.add_child(_game.autopilot)
	_game.left.connect(_on_left)
	_browser.set_active(false)
	_music.fade_out()
	_menu.visible = false
	_hide_menu_backdrop()
	add_child(_game)
	if _options.has("input-test"):
		_game.force_captured = true
		var probe: Node = load({"gear": "res://tests/gear_probe.gd", "locker": "res://tests/locker_probe.gd", "death": "res://tests/death_probe.gd", "self": "res://tests/self_probe.gd", "seat": "res://tests/seat_probe.gd", "report": "res://tests/report_probe.gd", "night": "res://tests/night_probe.gd", "weather": "res://tests/weather_probe.gd", "hud": "res://tests/hud_probe.gd", "naval": "res://tests/naval_probe.gd", "keys": "res://tests/keys_probe.gd", "kit": "res://tests/kit_probe.gd", "highlights": "res://tests/highlights_probe.gd"}.get(_options["input-test"], "res://tests/input_probe.gd")).new()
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
	_hide_menu_backdrop()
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
	_show_menu_backdrop.call_deferred()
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
