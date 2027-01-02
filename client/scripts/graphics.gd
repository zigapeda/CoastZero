extends GridContainer
## Anzeigemodus, Auflösung, Grafikqualität und Bildratenanzeige, als Feld im Startmenü und im Esc-Menü.
## Im Fenster ist die Auflösung die Fenstergröße. Im Vollbild bleibt der Desktop, wie er ist;
## dann bestimmt sie, wie fein die 3D-Ansicht gerechnet wird, die Anzeige bleibt scharf.
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.

const GROUP := "grafik"
const SIZES: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900), Vector2i(1920, 1080),
	Vector2i(1920, 1200), Vector2i(2560, 1440), Vector2i(3440, 1440), Vector2i(3840, 2160)]

## Was die Stufen „Niedrig“, „Mittel“ und „Hoch“ ausmacht. `lod`: So viele Pixel darf ein vereinfachtes Modell abweichen.
## `leaves`: Anteil der Entfernung, bis zu der Bäume und Büsche einzelne Blätter haben; dahinter steht ihr dichter Kern,
## niemand sieht also durch einen Busch, hinter dem sich ein anderer versteckt glaubt.
const LEVELS: Array[Dictionary] = [
	{"name": "Niedrig", "msaa": Viewport.MSAA_DISABLED, "shadow": 0.0, "lod": 5.0, "leaves": 0.2},
	{"name": "Mittel", "msaa": Viewport.MSAA_DISABLED, "shadow": 80.0, "lod": 2.5, "leaves": 0.45},
	{"name": "Hoch", "msaa": Viewport.MSAA_2X, "shadow": 160.0, "lod": 1.0, "leaves": 1.0},
]
## Gruppen der Knoten, die `tune` anpasst.
const SUN := "sonne"
const LEAVES := "laub"

static var path := "user://settings.cfg"
static var fullscreen := false
static var resolution := Vector2i(1280, 720)
## Bilder pro Sekunde oben rechts im Spiel.
static var show_fps := true
## Stufe aus LEVELS
static var quality := 2

var _mode := OptionButton.new()
var _size := OptionButton.new()
var _fps := CheckBox.new()
var _quality := OptionButton.new()


static func restore() -> void:
	var config := ConfigFile.new()
	config.load(path)
	fullscreen = config.get_value("graphics", "fullscreen", false) == true
	show_fps = config.get_value("graphics", "show_fps", true) != false
	var level: Variant = config.get_value("graphics", "quality", 2)
	quality = clampi(level, 0, LEVELS.size() - 1) if level is int else 2
	var saved: Variant = config.get_value("graphics", "resolution", resolution)
	if saved is Vector2i and saved.x >= 640 and saved.y >= 360:
		resolution = saved
	if config.has_section("graphics"):
		apply()


static func _save() -> void:
	var config := ConfigFile.new()
	config.load(path)
	config.set_value("graphics", "fullscreen", fullscreen)
	config.set_value("graphics", "resolution", resolution)
	config.set_value("graphics", "show_fps", show_fps)
	config.set_value("graphics", "quality", quality)
	config.save(path)


## Stellt Fenster und laufende Map auf die gewählte Stufe; nach jedem Aufbau einer Map nötig.
static func tune() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var now := LEVELS[quality]
	tree.root.msaa_3d = now.msaa
	tree.root.mesh_lod_threshold = now.lod
	for sun: DirectionalLight3D in tree.get_nodes_in_group(SUN):
		sun.shadow_enabled = now.shadow > 0.0
		sun.directional_shadow_max_distance = maxf(now.shadow, 1.0)
	for crown: GeometryInstance3D in tree.get_nodes_in_group(LEAVES):
		if not crown.has_meta("reach"):
			crown.set_meta("reach", crown.visibility_range_end)
		crown.visibility_range_end = crown.get_meta("reach") * now.leaves


static func apply() -> void:
	tune()
	if DisplayServer.get_name() == "headless":
		return
	var window := (Engine.get_main_loop() as SceneTree).root
	var screen := DisplayServer.screen_get_size(window.current_screen)
	if fullscreen:
		window.mode = Window.MODE_FULLSCREEN
		window.scaling_3d_scale = clampf(minf(float(resolution.x) / screen.x, float(resolution.y) / screen.y), 0.25, 1.0)
		return
	window.scaling_3d_scale = 1.0
	window.mode = Window.MODE_WINDOWED
	var area := DisplayServer.screen_get_usable_rect(window.current_screen)
	window.size = resolution.min(area.size)
	# Titelleiste im Bild halten.
	window.position = area.position + ((area.size - window.size) / 2).max(Vector2i(0, 32))


static func toggle_fullscreen() -> void:
	change(not fullscreen, resolution)


static func change(full: bool, size_: Vector2i) -> void:
	fullscreen = full
	resolution = size_
	apply()
	_save()
	(Engine.get_main_loop() as SceneTree).call_group(GROUP, "refresh")


func _ready() -> void:
	columns = 2
	add_to_group(GROUP)
	add_theme_constant_override("h_separation", 12)
	_row("Anzeige", _mode)
	_mode.add_item("Fenster")
	_mode.add_item("Vollbild (F11)")
	_row("Auflösung", _size)
	_row("Grafikqualität", _quality)
	_quality.tooltip_text = "Ruckelt das Spiel, hilft eine niedrigere Stufe: weniger Schatten, glatte Kanten und Blätter in der Ferne."
	for level: Dictionary in LEVELS:
		_quality.add_item(level.name)
	_quality.item_selected.connect(func(i: int) -> void:
		quality = i
		tune()
		_save()
		get_tree().call_group(GROUP, "refresh"))
	_fps.text = "Bildrate anzeigen (FPS)"
	_fps.tooltip_text = "Bilder pro Sekunde oben rechts im Spiel. Mehr als dein Monitor zeigen kann, zeichnet das Spiel nicht."
	add_child(Control.new())
	add_child(_fps)
	_fps.toggled.connect(func(on: bool) -> void:
		show_fps = on
		_save()
		get_tree().call_group(GROUP, "refresh"))
	_mode.item_selected.connect(func(i: int) -> void: change(i == 1, resolution))
	_size.item_selected.connect(func(i: int) -> void: change(fullscreen, _size.get_item_metadata(i)))
	refresh()


func _row(caption: String, field: OptionButton) -> void:
	var label := Label.new()
	label.text = caption
	add_child(label)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(field)


func refresh() -> void:
	_mode.select(1 if fullscreen else 0)
	_quality.select(quality)
	_fps.set_pressed_no_signal(show_fps)
	var screen := DisplayServer.screen_get_size(get_window().current_screen)
	var sizes := SIZES.filter(func(s: Vector2i) -> bool: return s.x <= screen.x and s.y <= screen.y)
	for extra: Vector2i in [screen, resolution]:
		if extra.x > 0 and not sizes.has(extra):
			sizes.append(extra)
	sizes.sort()
	_size.clear()
	for s: Vector2i in sizes:
		_size.add_item("%d × %d%s" % [s.x, s.y, " (Bildschirm)" if s == screen else ""])
		_size.set_item_metadata(_size.item_count - 1, s)
		if s == resolution:
			_size.select(_size.item_count - 1)
