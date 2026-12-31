extends GridContainer
## Maus, Sichtfeld und Effektlautstärke, als Feld im Startmenü und im Esc-Menü. Änderungen gelten sofort
## und stehen in derselben Datei wie die übrigen Einstellungen.
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.

const GROUP := "einstellungen"
## Eigene Tonspur für alles außer der Titelmusik.
const BUS := &"Effekte"
const SILENT_DB := -80.0
const SENSITIVITY := 0.0022
## Senkrechter Bildwinkel in Grad.
const FOV := 78.0
## Bildwinkel über Kimme und Korn beim normalen Sichtfeld.
const FOV_AIMED := 62.0

static var path := "user://settings.cfg"
static var sensitivity := SENSITIVITY
static var fov := FOV
static var effects := 1.0
static var invert := false
## Im Flugzeug gilt nur dieser Schalter: an wie ein Steuerknüppel, Maus zurück hebt die Nase.
static var invert_plane := true
## Aus: Das Flugzeug bleibt in der Kurve, bis die Maus es zurückkippt.
static var plane_levels := true

var _mouse := _slider(0.0008, 0.006, 0.0001)
var _view := _slider(60.0, 100.0, 1.0)
var _loudness := _slider(0.0, 1.0, 0.05)
var _invert := CheckBox.new()
var _invert_plane := CheckBox.new()
var _plane_levels := CheckBox.new()
## Eine Taste wurde neu belegt oder das Fenster dafür geschlossen.
signal keys_changed


static func restore() -> void:
	var config := ConfigFile.new()
	config.load(path)
	sensitivity = _number(config, "player", "sensitivity", SENSITIVITY, 0.0008, 0.006)
	fov = _number(config, "graphics", "fov", FOV, 60.0, 100.0)
	effects = _number(config, "audio", "effects", 1.0, 0.0, 1.0)
	invert = _switch(config, "invert", false)
	invert_plane = _switch(config, "invert_plane", true)
	plane_levels = _switch(config, "plane_levels", true)
	apply_volume()


static func _number(config: ConfigFile, section: String, key: String, normal: float, low: float, high: float) -> float:
	var saved: Variant = config.get_value(section, key, normal)
	return clampf(saved, low, high) if (saved is float or saved is int) and is_finite(saved) else normal


static func _switch(config: ConfigFile, key: String, normal: bool) -> bool:
	var saved: Variant = config.get_value("player", key, normal)
	return saved if saved is bool else normal


static func apply_volume() -> void:
	var bus := AudioServer.get_bus_index(BUS)
	if bus < 0:
		bus = AudioServer.bus_count
		AudioServer.add_bus(bus)
		AudioServer.set_bus_name(bus, BUS)
	# Quadratisch wie bei der Musik, damit der Regler gleichmäßig wirkt.
	AudioServer.set_bus_volume_db(bus, maxf(SILENT_DB, linear_to_db(effects * effects)))
	AudioServer.set_bus_mute(bus, effects == 0.0)


## Bildwinkel beim Zielen: vergrößert bei jedem Sichtfeld gleich stark.
static func aimed_fov() -> float:
	var zoom := tan(deg_to_rad(FOV_AIMED) / 2.0) / tan(deg_to_rad(FOV) / 2.0)
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(fov) / 2.0) * zoom))


static func _slider(low: float, high: float, step_: float) -> HSlider:
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = step_
	slider.custom_minimum_size.x = 110
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return slider


func _ready() -> void:
	columns = 3
	add_to_group(GROUP)
	add_theme_constant_override("h_separation", 12)
	_row("Mausempfindlichkeit", _mouse)
	_row("Sichtfeld", _view)
	_row("Effektlautstärke", _loudness)
	_invert.text = "Maus senkrecht umkehren"
	_invert.tooltip_text = "Maus zurückziehen hebt den Blick, zu Fuß und in allen Fahrzeugen außer dem Flugzeug."
	_invert_plane.text = "Maus im Flugzeug umkehren"
	_invert_plane.tooltip_text = "Wie ein Steuerknüppel: Maus zurückziehen hebt die Nase, vorschieben senkt sie."
	_plane_levels.text = "Flugzeug richtet sich selbst auf"
	_plane_levels.tooltip_text = "Aus: Maus zur Seite kippt das Flugzeug, und es bleibt in der Kurve, bis du zurücklenkst."
	var keys := Button.new()
	keys.text = "Tasten belegen …"
	add_child(Control.new())
	add_child(keys)
	add_child(Control.new())
	# Erst hier geladen: Die Belegung braucht ihrerseits dieses Skript.
	var dialog: AcceptDialog = load("res://scripts/bindings_dialog.gd").new()
	add_child(dialog)
	keys.pressed.connect(dialog.open)
	dialog.visibility_changed.connect(func() -> void: keys_changed.emit())
	refresh()
	_mouse.value_changed.connect(func(value: float) -> void:
		sensitivity = value
		_save("player", "sensitivity", value))
	_view.value_changed.connect(func(value: float) -> void:
		fov = value
		_save("graphics", "fov", value))
	_loudness.value_changed.connect(func(value: float) -> void:
		effects = value
		apply_volume()
		_save("audio", "effects", value))
	_invert.toggled.connect(func(on: bool) -> void:
		invert = on
		_save("player", "invert", on))
	_invert_plane.toggled.connect(func(on: bool) -> void:
		invert_plane = on
		_save("player", "invert_plane", on))
	_plane_levels.toggled.connect(func(on: bool) -> void:
		plane_levels = on
		_save("player", "plane_levels", on))


func _row(caption: String, slider: HSlider) -> void:
	var label := Label.new()
	label.text = caption
	add_child(label)
	add_child(slider)
	var shown := Label.new()
	shown.custom_minimum_size.x = 52
	shown.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(shown)
	slider.set_meta("shown", shown)
	if slider == _loudness:
		for box: CheckBox in [_invert, _invert_plane, _plane_levels]:
			add_child(Control.new())
			add_child(box)
			add_child(Control.new())


## Hält auch das Feld im anderen Menü aktuell.
func _save(section: String, key: String, value: Variant) -> void:
	var config := ConfigFile.new()
	config.load(path)
	config.set_value(section, key, value)
	config.save(path)
	get_tree().call_group(GROUP, "refresh")


func refresh() -> void:
	_mouse.set_value_no_signal(sensitivity)
	_view.set_value_no_signal(fov)
	_loudness.set_value_no_signal(effects)
	_invert.set_pressed_no_signal(invert)
	_invert_plane.set_pressed_no_signal(invert_plane)
	_plane_levels.set_pressed_no_signal(plane_levels)
	(_mouse.get_meta("shown") as Label).text = "%d %%" % roundi(100.0 * sensitivity / SENSITIVITY)
	(_view.get_meta("shown") as Label).text = "%d°" % roundi(fov)
	(_loudness.get_meta("shown") as Label).text = "%d %%" % roundi(100.0 * effects) if effects > 0.0 else "aus"
