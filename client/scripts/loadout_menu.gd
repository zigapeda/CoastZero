extends VBoxContainer
## Klassen anpassen: je Klasse drei Loadouts, die Waffe drehbar im Bild. Steht im Startmenü und im Esc-Menü.
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.

const Kit := preload("res://scripts/kit.gd")
const MenuStyle := preload("res://scripts/menu_style.gd")
const GROUP := "loadouts"
const GOOD := Color(0.55, 0.9, 0.55)
const BAD := Color(1.0, 0.62, 0.5)
## Kurzfassung der Werte: kleiner ist besser, außer bei „reach“.
const WORDS := {"aim": "Streuung beim Zielen", "hip": "Streuung aus der Hüfte", "prone": "Streuung im Liegen", "reload": "Nachladezeit", "reach": "Reichweite", "kick": "Rückstoß", "ads": "Zeit zum Anlegen"}
## Eigenheiten einer Waffe: Wert, Worte für kleiner und für größer als üblich
const TRAITS := [["aim", "sehr genau", "streut stärker"], ["kick", "wenig Rückstoß", "starker Rückstoß"], ["reach", "kurze Reichweite", "große Reichweite"], ["hip", "gut aus der Hüfte", "schlecht aus der Hüfte"], ["reload", "lädt schnell", "lädt langsam"]]
const TURN_SECS := 24.0

var cls := 0
var _classes: Array[Button] = []
var _slots: Array[Button] = []
var _choices: Array[OptionButton] = []
var _notes: Array[RichTextLabel] = []
var _facts := RichTextLabel.new()
var _view := SubViewport.new()
var _stage := Node3D.new()
var _camera := Camera3D.new()
var _shown := -1
var _dragging := false
var _turn := 0.6


func _ready() -> void:
	add_to_group(GROUP)
	add_theme_constant_override("separation", 6)
	var top := HBoxContainer.new()
	add_child(top)
	for k in Game.CLASS_NAMES.size():
		var button := _toggle(Game.CLASS_NAMES[k])
		button.pressed.connect(func() -> void:
			cls = k
			refresh())
		top.add_child(button)
		_classes.append(button)
	var row := HBoxContainer.new()
	add_child(row)
	for n in Kit.SLOTS:
		var button := _toggle("Loadout %d" % (n + 1))
		button.tooltip_text = "Mit diesem Loadout steigst du als Nächstes ein."
		button.pressed.connect(func() -> void:
			Kit.active[cls] = n
			_changed())
		row.add_child(button)
		_slots.append(button)
	var plain := Button.new()
	plain.text = "Auf Standard"
	plain.pressed.connect(func() -> void: _set_kit(0))
	row.add_child(plain)

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 18)
	columns.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(columns)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = SIZE_EXPAND_FILL
	columns.add_child(left)
	left.add_child(_build_view())
	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 370
	right.add_theme_constant_override("separation", 0)
	columns.add_child(right)
	for place in Kit.PLACES.size():
		# Die Waffe steht unter ihrem Bild, die Anbauteile daneben: So passt die Seite auch in 720 Zeilen.
		var side := left if place == Kit.MODEL else right
		var line := HBoxContainer.new()
		side.add_child(line)
		var caption := Label.new()
		caption.text = Kit.PLACES[place][3]
		caption.custom_minimum_size.x = 92
		line.add_child(caption)
		var choice := OptionButton.new()
		choice.size_flags_horizontal = SIZE_EXPAND_FILL
		choice.item_selected.connect(func(index: int) -> void: _set_kit(Kit.with(Kit.chosen(cls), place, choice.get_item_id(index))))
		line.add_child(choice)
		_choices.append(choice)
		var note := RichTextLabel.new()
		_plain_text(note, 36)
		side.add_child(note)
		_notes.append(note)
	_plain_text(_facts, 128)
	left.add_child(_facts)
	var hint := Label.new()
	hint.text = "Gilt ab dem nächsten Einstieg. Auf der Karte (M) wählst du ein Loadout und steigst neu ein."
	hint.add_theme_font_size_override("font_size", 14)
	hint.add_theme_color_override("font_color", MenuStyle.DIM)
	add_child(hint)
	refresh()


func _toggle(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	return button


## Feste Höhe: Auf der verdeckten Seite wäre ein mitwachsendes Feld riesig und zöge das ganze Menü mit.
func _plain_text(label: RichTextLabel, height: float) -> void:
	label.bbcode_enabled = true
	label.custom_minimum_size.y = height
	label.scroll_active = false
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("normal_font_size", 13)


func _build_view() -> SubViewportContainer:
	var frame := SubViewportContainer.new()
	frame.stretch = true
	frame.custom_minimum_size = Vector2(300, 140)
	frame.size_flags_vertical = SIZE_EXPAND_FILL
	frame.tooltip_text = "Mit der Maus ziehen dreht die Waffe."
	frame.gui_input.connect(func(event: InputEvent) -> void:
		var click := event as InputEventMouseButton
		if click != null and click.button_index == MOUSE_BUTTON_LEFT:
			_dragging = click.pressed
		elif event is InputEventMouseMotion and _dragging:
			_turn += (event as InputEventMouseMotion).relative.x * 0.01)
	_view.own_world_3d = true
	_view.transparent_bg = true
	_view.msaa_3d = Viewport.MSAA_4X
	frame.add_child(_view)
	_view.add_child(_stage)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.6, 0)
	sun.light_energy = 1.2
	_view.add_child(sun)
	var air := WorldEnvironment.new()
	air.environment = Environment.new()
	air.environment.background_mode = Environment.BG_CLEAR_COLOR
	air.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.environment.ambient_light_color = Color.WHITE
	air.environment.ambient_light_energy = 0.7
	_view.add_child(air)
	_camera.fov = 17.0
	_camera.near = 0.01
	_view.add_child(_camera)
	return frame


func _set_kit(kit: int) -> void:
	Kit.saved[cls][Kit.active[cls]] = Kit.fitting(cls, kit)
	_changed()


func _changed() -> void:
	Kit.store()
	get_tree().call_group(GROUP, "refresh")


## Hält auch die Seite im anderen Menü aktuell.
func refresh() -> void:
	var kit: int = Kit.chosen(cls)
	for k in _classes.size():
		_classes[k].set_pressed_no_signal(k == cls)
	for n in _slots.size():
		_slots[n].set_pressed_no_signal(n == Kit.active[cls])
	for place in _choices.size():
		var choice := _choices[place]
		choice.clear()
		var options := Kit.options(cls, place)
		for part: Dictionary in options:
			choice.add_item(part.name, part.number)
			if part.number == Kit.number(kit, place):
				choice.select(choice.item_count - 1)
		choice.disabled = options.size() < 2
		_notes[place].text = describe(Kit.part(cls, kit, place))
	_facts.text = _totals(kit)
	var key := cls << 16 | kit
	if key != _shown:
		_shown = key
		for old in _stage.get_children():
			_stage.remove_child(old)
			old.queue_free()
		Models.weapon(_stage, cls, Vector3.ZERO, false, 0, kit)
		_camera.position = Vector3(0, 0.12, [2.0, 2.7, 1.6, 1.75][cls])
		_camera.look_at_from_position(_camera.position, Vector3(0, -0.03, 0))
		(_stage.get_child(0) as Node3D).position.z = [0.1, 0.35, 0.13, 0.11][cls]


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	if not _dragging:
		_turn += delta * TAU / TURN_SECS
	_stage.rotation.y = PI / 2.0 + _turn


## Vor- und Nachteile eines Teils in Worten.
static func describe(part: Dictionary) -> String:
	if part.get("place", -1) == Kit.MODEL:
		return _describe_gun(part)
	var words := PackedStringArray()
	var values: Dictionary = part.get("values", {})
	if part.get("number", 0) == 0:
		return ""
	for key: String in WORDS:
		var value: float = values.get(key, 1.0)
		if value != 1.0:
			var better := value > 1.0 if key == "reach" else value < 1.0
			var amount := "×%s" % String.num(value, 1).replace(".", ",") if value >= 2.0 else "%+d %%" % roundi((value - 1.0) * 100.0)
			words.append("[color=#%s]%s %s[/color]" % [(GOOD if better else BAD).to_html(false), WORDS[key], amount])
	if values.has("mag"):
		words.append("[color=#%s]%d Schuss[/color]" % [GOOD.to_html(false), values.mag])
	if values.get("quiet", 0.0) != 0.0:
		words.append("[color=#%s]leise, keine Leuchtspur[/color]" % GOOD.to_html(false))
	if values.get("heavy", 0.0) != 0.0:
		words.append("[color=#%s]langsam beim Zielen[/color]" % BAD.to_html(false))
	if part.place == Kit.SIDE:
		if part.number == Kit.LASER:
			words.append("[color=#%s]für Gegner sichtbar[/color]" % BAD.to_html(false))
		elif part.number == Kit.TORCH:
			words.append("[color=#%s]Lampe leuchtet nachts weiter und breiter[/color]" % GOOD.to_html(false))
	return " · ".join(words)


## Werte einer Waffe und darunter, was sie von den anderen ihrer Klasse unterscheidet.
static func _describe_gun(part: Dictionary) -> String:
	var v: Dictionary = part.values
	var base: Array = Game.GUN_BASE[int(part.classes)]
	var traits := PackedStringArray()
	for t: Array in TRAITS:
		var value: float = v.get(t[0], 1.0)
		if (value >= 1.1 or value <= 0.9) and traits.size() < 3:
			var high := value > 1.0
			traits.append("[color=#%s]%s[/color]" % [(GOOD if high == (t[0] == "reach") else BAD).to_html(false), t[2] if high else t[1]])
	return "Schaden %d · %d Schuss/min · Magazin %d\n%s" % [roundi(base[0] * v.get("dmg", 1.0)), roundi(base[1] * v.get("rate", 1.0) * 6.0) * 10, v.get("mag", base[2]), " · ".join(traits) if not traits.is_empty() else "ausgewogen"]


## Alle Teile zusammen gegenüber derselben Waffe ohne Anbauteile.
func _totals(kit: int) -> String:
	var e := Kit.effect(cls, kit)
	var plain := Kit.effect(cls, Kit.with(0, Kit.MODEL, Kit.number(kit, Kit.MODEL)))
	var words := PackedStringArray(["[b]%s[/b] · am besten %s" % [Kit.gun_name(cls, kit, Game.GUN_NAMES[cls]), Game.sweet_text(cls, e.reach)]])
	for key: String in WORDS:
		var change := roundi((e[key] / plain[key] - 1.0) * 100.0)
		if change != 0:
			var better := change > 0 if key == "reach" else change < 0
			words.append("%s [color=#%s]%+d %%[/color]" % [WORDS[key], (GOOD if better else BAD).to_html(false), change])
	return "\n".join(words)
