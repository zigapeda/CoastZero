extends Node
## Startmenü, Kommandozeile und Wechsel zwischen Menü und Spiel.

const Graphics = preload("res://scripts/graphics.gd")
const SETTINGS := "user://settings.cfg"

var _options := {}
var _menu: CanvasLayer
var _ip: LineEdit
var _name: LineEdit
var _class: OptionButton
var _sensitivity: HSlider
var _message: Label
var _game: Game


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


func _scripted() -> bool:
	return _options.has("autopilot") or _options.has("input-test")


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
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
	var back := ColorRect.new()
	back.color = Color("1f3038")
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu.add_child(back)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu.add_child(center)
	var column := VBoxContainer.new()
	column.custom_minimum_size = Vector2(520, 0)
	column.add_theme_constant_override("separation", 5)
	center.add_child(column)

	var title := Label.new()
	title.text = "COAST ZERO"
	title.add_theme_font_size_override("font_size", 44)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var sub := Label.new()
	sub.text = "LAN-Koop: gemeinsam von der Küste zur Höhenbatterie"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(sub)

	_ip = _field(column, "Server (IP oder IP:Port)", config.get_value("net", "server", "127.0.0.1"))
	_name = _field(column, "Name", config.get_value("player", "name", "Rekrut"))
	_name.max_length = 16

	column.add_child(_label("Klasse"))
	_class = OptionButton.new()
	for entry: String in ["Schütze – Sturmgewehr, Granaten, Munitionskiste", "Scharfschütze – Zielfernrohr, Claymore, Sensor",
			"Sanitäter – Teamheilung, Defibrillator, Rauch", "Mechaniker – Karabiner, Schweißgerät, Panzerfaust"]:
		_class.add_item(entry)
	_class.select(config.get_value("player", "class", 0))
	column.add_child(_class)

	column.add_child(_label("Mausempfindlichkeit"))
	_sensitivity = HSlider.new()
	_sensitivity.min_value = 0.0008
	_sensitivity.max_value = 0.006
	_sensitivity.step = 0.0001
	_sensitivity.value = config.get_value("player", "sensitivity", 0.0022)
	column.add_child(_sensitivity)

	column.add_child(Graphics.new())

	var join := Button.new()
	join.text = "Beitreten"
	join.pressed.connect(func() -> void: _connect_to(_ip.text))
	_ip.text_submitted.connect(func(t: String) -> void: _connect_to(t))
	column.add_child(join)
	var quit := Button.new()
	quit.text = "Beenden"
	quit.pressed.connect(func() -> void: get_tree().quit())
	column.add_child(quit)
	column.add_child(preload("res://scripts/updates.gd").new())

	_message = Label.new()
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.add_theme_color_override("font_color", Color(1.0, 0.7, 0.5))
	column.add_child(_message)

	var help := _label("WASD laufen · Shift sprinten · Leertaste springen · C/Strg ducken\nLinksklick schießen · Rechts halten zum Zielen (Scharfschütze steht still)\n1–4 oder Mausrad: Hauptwaffe, Pistole, Ausrüstung · F1–F4 Klasse\nE ein-/aussteigen · F heilen · R nachladen · Tab Liste · Esc Menü · F11 Vollbild")
	help.add_theme_font_size_override("font_size", 13)
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(help)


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


func _connect_to(address: String) -> void:
	if _game != null:
		return
	var parts := address.strip_edges().split(":")
	var host := parts[0]
	var port := 47800
	if parts.size() == 2 and parts[1].is_valid_int():
		port = parts[1].to_int()
	if host.is_empty() or parts.size() > 2 or port < 1 or port > 65535:
		_message.text = "Bitte eine IP wie 192.168.1.20 oder 192.168.1.20:47800 eingeben."
		return
	var scripted := _options.has("autopilot")
	if not _scripted():
		var config := ConfigFile.new()
		# Die Grafikeinstellungen stehen in derselben Datei.
		config.load(SETTINGS)
		config.set_value("net", "server", address.strip_edges())
		config.set_value("player", "name", _name.text)
		config.set_value("player", "class", _class.selected)
		config.set_value("player", "sensitivity", _sensitivity.value)
		config.save(SETTINGS)

	_game = Game.new()
	_game.host = host
	_game.port = port
	_game.player_name = _options.get("name", _name.text)
	var classes := {"rifle": 0, "sniper": 1, "medic": 2, "engineer": 3}
	_game.wanted_class = classes.get(_options.get("class", ""), _class.selected)
	_game.sensitivity = _sensitivity.value
	if scripted:
		_game.autopilot = Autopilot.new()
		_game.autopilot.configure(_options)
		_game.add_child(_game.autopilot)
	_game.left.connect(_on_left)
	_menu.visible = false
	add_child(_game)
	if _options.has("input-test"):
		_game.force_captured = true
		var probe: Node = load({"gear": "res://tests/gear_probe.gd", "death": "res://tests/death_probe.gd"}.get(_options["input-test"], "res://tests/input_probe.gd")).new()
		probe.set("game", _game)
		_game.add_child(probe)
	if not scripted:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_left(reason: String) -> void:
	_game.queue_free()
	_game = null
	_menu.visible = true
	_message.text = reason
	if _options.has("autopilot") and not reason.is_empty():
		print("CHECK FAIL Verbindung: ", reason)
		get_tree().quit(1)
