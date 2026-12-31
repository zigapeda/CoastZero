extends AcceptDialog
## Fenster zum Belegen der Tasten: Feld anklicken, Taste oder Maustaste drücken. Änderungen gelten sofort.

const Bindings := preload("res://scripts/bindings.gd")
const MenuStyle := preload("res://scripts/menu_style.gd")
const CLASH := Color(1.0, 0.5, 0.4)
const WAITING := "Taste drücken …"


## Fängt die nächste Eingabe des Fensters ab, bevor Knöpfe und Tasten des Dialogs sie bekommen.
class Catcher:
	extends VBoxContainer
	signal caught(event: InputEvent)
	var waiting := false

	func _input(event: InputEvent) -> void:
		if not waiting or not (event is InputEventKey or event is InputEventMouseButton):
			return
		get_viewport().set_input_as_handled()
		if event.is_pressed() and not event.is_echo():
			caught.emit(event)


var _page := Catcher.new()
## [Aktion, Platz] -> Knopf
var _fields := {}
var _hint := Label.new()
var _reset: Button
## Feld, das auf eine Eingabe wartet
var _asking: Array = []


func _ready() -> void:
	title = "Tastenbelegung"
	ok_button_text = "Schließen"
	_reset = add_button("Standard wiederherstellen", true)
	_reset.pressed.connect(func() -> void:
		Bindings.reset()
		_changed("Alle Tasten stehen wieder auf Standard."))
	_page.add_theme_constant_override("separation", 6)
	add_child(_page)
	_page.caught.connect(_take)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_page.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for group: String in Bindings.GROUPS:
		list.add_child(MenuStyle.heading(group, 16))
		var grid := GridContainer.new()
		grid.columns = 1 + Bindings.SLOTS
		grid.add_theme_constant_override("h_separation", 10)
		list.add_child(grid)
		for entry: Array in Bindings.GROUPS[group]:
			var name_ := Label.new()
			name_.text = entry[1]
			name_.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(name_)
			for slot in Bindings.SLOTS:
				var field := Button.new()
				field.custom_minimum_size.x = 175
				field.focus_mode = Control.FOCUS_NONE
				field.pressed.connect(_ask.bind(entry[0], slot))
				grid.add_child(field)
				_fields[[entry[0], slot]] = field
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size = Vector2(780, 50)  # ohne feste Breite rechnet der Umbruch mit einer endlosen Höhe
	_page.add_child(_hint)
	visibility_changed.connect(_stop)
	refresh()


func open() -> void:
	_say("Feld anklicken und Taste oder Maustaste drücken. Entf leert das Feld, Esc bricht ab. Esc, Enter, F11 und F12 sind fest vergeben.")
	refresh()
	popup_centered_clamped(Vector2i(820, 600))


func _say(text: String, color := Color.WHITE) -> void:
	_hint.text = text
	_hint.modulate = color


func _stop() -> void:
	_asking = []
	_page.waiting = false
	if not _fields.is_empty():
		refresh()


func _ask(action: String, slot: int) -> void:
	_asking = [action, slot]
	_page.waiting = true
	refresh()
	_say("%s: Taste oder Maustaste drücken. Entf leert das Feld, Esc bricht ab." % Bindings.title(action))


func _take(event: InputEvent) -> void:
	var action: String = _asking[0]
	var slot: int = _asking[1]
	var key := event as InputEventKey
	if key != null and key.physical_keycode == KEY_ESCAPE:
		_say("Nichts geändert.")
		_stop()
		return
	var code := Bindings.NONE
	if key == null or key.physical_keycode != KEY_DELETE:
		code = Bindings.code_of(event)
		if code == Bindings.NONE:
			_say("Diese Taste ist fest vergeben. Bitte eine andere drücken.", CLASH)
			return
		if not Bindings.fits(action, code):
			_say("„%s“ wird gehalten, das geht mit dem Mausrad nicht. Bitte eine Taste drücken." % Bindings.title(action), CLASH)
			return
	Bindings.bind(action, slot, code)
	_stop()
	var others := Bindings.conflicts(action, slot).map(Bindings.title)
	if others.is_empty():
		_changed("%s: %s" % [Bindings.title(action), Bindings.name_of(code) if code != Bindings.NONE else "leer"])
	else:
		_changed("%s ist doppelt belegt, auch mit: %s. Beides wird ausgelöst." % [Bindings.name_of(code), ", ".join(others)], CLASH)


func _changed(text: String, color := Color.WHITE) -> void:
	Bindings.save()
	refresh()
	_say(text, color)


func refresh() -> void:
	for spot: Array in _fields:
		var field: Button = _fields[spot]
		var code: String = Bindings.events(spot[0])[spot[1]]
		var others := Bindings.conflicts(spot[0], spot[1])
		field.text = WAITING if spot == _asking else Bindings.name_of(code)
		field.tooltip_text = "" if others.is_empty() else "Doppelt belegt mit: %s" % ", ".join(others.map(Bindings.title))
		for state: String in ["font_color", "font_hover_color", "font_pressed_color"]:
			if others.is_empty() or spot == _asking:
				field.remove_theme_color_override(state)
			else:
				field.add_theme_color_override(state, CLASH)
	_reset.disabled = Bindings.is_standard()
