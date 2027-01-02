extends RefCounted
## Tastenbelegung: ordnet jeder Aktion bis zu zwei Eingaben zu. Das Spiel fragt nur nach Aktionen, nie nach Tasten.
## Eine Eingabe steht als Text "Gerät:Nummer" da ("key:87", "mouse:1"). Weitere Geräte, etwa ein Gamepad, brauchen
## nur eine neue Kennung in code_of, is_down und name_of.
## Fest bleiben Esc, Enter, F11, F12 und auf der Einstiegskarte die Ziffern.
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.

const Settings := preload("res://scripts/settings.gd")
const SECTION := "bindings"
const FOOT := 1
const RIDE := 2
const BOTH := FOOT | RIDE
## Nur auf der offenen Karte
const MAP := 4
const NONE := ""
## Eingaben je Aktion
const SLOTS := 2
const FIXED: Array[Key] = [KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER, KEY_F11, KEY_F12]
const WHEEL: Array[MouseButton] = [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]

## Überschrift -> Aktionen als [Kennung, Titel, wo sie gilt, Standard, wird gehalten]
const GROUPS := {
	"Bewegung und Steuern": [
		["forward", "Vorwärts, Gas", BOTH, ["key:87"], true],
		["back", "Rückwärts, bremsen", BOTH, ["key:83"], true],
		["left", "Links", BOTH, ["key:65"], true],
		["right", "Rechts", BOTH, ["key:68"], true],
	],
	"Zu Fuß und im Fahrzeug": [
		["fire", "Schießen", BOTH, ["mouse:1"], true],
		["aim", "Zielen; Turm-MG, Bombe, Zielkarte", BOTH, ["mouse:2"], true],
		["reload", "Nachladen", BOTH, ["key:82"], false],
		["use", "Ein- und aussteigen, benutzen", BOTH, ["key:69"], false],
		["slot1", "Hauptwaffe", BOTH, ["key:49"], false],
		["slot2", "Pistole", BOTH, ["key:50"], false],
		["lamp", "Taschenlampe", BOTH, ["key:76"], false],
		["flare", "Leuchtrakete", BOTH, ["key:78"], false],
		["ping", "Zielmarke setzen (halten)", BOTH, ["key:84"], true],
		["map", "Karte und Klassenwahl", BOTH | MAP, ["key:77"], false],
		["score", "Rangliste", BOTH, ["key:4194306"], true],
	],
	"Infanterie": [
		["sprint", "Sprinten", FOOT, ["key:4194325"], true],
		["jump", "Springen; am Boden: aufgeben", FOOT, ["key:32"], true],
		["crouch", "Ducken", FOOT, ["key:4194326"], true],
		["prone", "Hinlegen, aufstehen", FOOT, ["key:67"], false],
		["slot3", "Ausrüstung 1", FOOT, ["key:51"], false],
		["slot4", "Ausrüstung 2", FOOT, ["key:52"], false],
		["slot5", "Panzermine / Mörser", FOOT, ["key:53"], false],
		["previous", "Vorige Waffe", FOOT, ["mouse:4"], false],
		["next", "Nächste Waffe", FOOT, ["mouse:5"], false],
		["ability", "Team heilen (Sanitäter)", FOOT, ["key:70", "key:81"], false],
	],
	"Fahrzeuge": [
		["up", "Steigen (Hubschrauber)", RIDE, ["key:32"], true],
		["down", "Sinken (Hubschrauber)", RIDE, ["key:67", "key:4194326"], true],
		["view", "Innen- oder Außenansicht", RIDE, ["key:86"], false],
		["zoom_in", "Kamera näher, Optik stärker", RIDE, ["mouse:4"], false],
		["zoom_out", "Kamera weiter, Optik schwächer", RIDE, ["mouse:5"], false],
		["seat1", "Platz 1 (Steuer)", RIDE, ["key:4194332"], false],
		["seat2", "Platz 2", RIDE, ["key:4194333"], false],
		["seat3", "Platz 3", RIDE, ["key:4194334"], false],
		["seat4", "Platz 4", RIDE, ["key:4194335"], false],
		["seat5", "Platz 5", RIDE, ["key:4194336"], false],
		["seat6", "Platz 6", RIDE, ["key:4194337"], false],
		["seat7", "Platz 7", RIDE, ["key:4194338"], false],
		["seat8", "Platz 8", RIDE, ["key:4194339"], false],
	],
	"Auf der Karte": [
		["team", "Team wechseln", MAP, ["key:84"], false],
	],
}

## Aktion -> [Titel, wo, Standard, gehalten]
static var _actions := {}
## Aktion -> SLOTS Eingaben, NONE für keine
static var _bound := {}
static var _names := {}


static func _static_init() -> void:
	for group: Array in GROUPS.values():
		for a: Array in group:
			_actions[a[0]] = a.slice(1)
	reset()


static func actions() -> Array:
	return _actions.keys()


static func title(action: String) -> String:
	return _actions[action][0]


static func events(action: String) -> Array:
	return _bound[action]


static func _standard(action: String) -> Array:
	var out: Array = _actions[action][2].duplicate()
	while out.size() < SLOTS:
		out.append(NONE)
	return out


## Alles auf die Standardtasten, ohne zu speichern.
static func reset() -> void:
	for action: String in _actions:
		_bound[action] = _standard(action)
	_names.clear()


static func is_standard() -> bool:
	return _actions.keys().all(func(action: String) -> bool: return _bound[action] == _standard(action))


## Eingabe eines Ereignisses als Text; NONE, wenn sie sich nicht belegen lässt.
static func code_of(event: InputEvent) -> String:
	var key := event as InputEventKey
	var button := event as InputEventMouseButton
	if key != null and key.physical_keycode != KEY_NONE and not key.physical_keycode in FIXED:
		return "key:%d" % key.physical_keycode
	if button != null and button.button_index != MOUSE_BUTTON_NONE:
		return "mouse:%d" % button.button_index
	return NONE


## Gehört dieses Ereignis zu der Aktion?
static func matches(action: String, event: InputEvent) -> bool:
	var code := code_of(event)
	return code != NONE and code in _bound[action]


## Wird die Aktion gerade gehalten?
static func held(action: String) -> bool:
	return _bound[action].any(is_down)


static func is_down(code: String) -> bool:
	var number := code.get_slice(":", 1).to_int()
	match code.get_slice(":", 0):
		"key":
			return Input.is_physical_key_pressed(number)
		"mouse":
			return Input.is_mouse_button_pressed(number)
	return false


## Das Mausrad lässt sich nicht halten.
static func fits(action: String, code: String) -> bool:
	return not (_actions[action][3] and code.begins_with("mouse:") and code.get_slice(":", 1).to_int() in WHEEL)


## Andere Aktionen, die in derselben Lage auf dieselbe Eingabe hören.
static func conflicts(action: String, slot: int) -> Array:
	var code: String = _bound[action][slot]
	if code == NONE:
		return []
	return _actions.keys().filter(func(other: String) -> bool: return other != action and _actions[other][1] & _actions[action][1] != 0 and code in _bound[other])


static func bind(action: String, slot: int, code: String) -> void:
	if code != NONE and _bound[action][1 - slot] == code:  # dieselbe Taste nicht doppelt
		_bound[action][1 - slot] = NONE
	_bound[action][slot] = code
	_names.clear()


## Nur Abweichungen vom Standard werden gespeichert.
static func save() -> void:
	var config := ConfigFile.new()
	config.load(Settings.path)
	if config.has_section(SECTION):
		config.erase_section(SECTION)
	for action: String in _actions:
		if _bound[action] != _standard(action):
			config.set_value(SECTION, action, PackedStringArray(_bound[action]))
	config.save(Settings.path)


static func restore() -> void:
	reset()
	var config := ConfigFile.new()
	config.load(Settings.path)
	for action: String in _actions:
		var saved: Variant = config.get_value(SECTION, action, "")
		if saved is PackedStringArray and saved.size() == SLOTS and Array(saved).all(func(code: String) -> bool: return _valid(action, code)):
			_bound[action] = Array(saved)


static func _valid(action: String, code: String) -> bool:
	if code == NONE:
		return true
	var number := code.get_slice(":", 1)
	return code.get_slice_count(":") == 2 and code.get_slice(":", 0) in ["key", "mouse"] and number.is_valid_int() and number.to_int() > 0 \
		and not (code.begins_with("key:") and number.to_int() in FIXED) and fits(action, code)


## Beschriftung der ersten belegten Eingabe für Hinweise im Spiel.
static func label(action: String) -> String:
	if not _names.has(action):
		var codes: Array = _bound[action].filter(func(code: String) -> bool: return code != NONE)
		_names[action] = name_of(codes[0]) if not codes.is_empty() else "–"
	return _names[action]


## Kürzer für Zeilen mit vielen Hinweisen: "Links feuern" statt "Linksklick feuern"
static func brief(action: String) -> String:
	return label(action).trim_suffix("klick")


## Näher und weiter, beim Mausrad einfach "Rad"
static func zoom() -> String:
	return "Rad" if label("zoom_in").begins_with("Rad ") and label("zoom_out").begins_with("Rad ") else pair("zoom_in", "zoom_out")


## Alle vier Richtungen: "WASD" oder, bei längeren Namen, durch Schrägstriche getrennt.
static func moves() -> String:
	return _joined(["forward", "left", "back", "right"])


## Zwei Aktionen als Paar, etwa "W/S".
static func pair(one: String, two: String) -> String:
	return "%s/%s" % [label(one), label(two)]


static func _joined(list: Array) -> String:
	var names := list.map(label)
	return ("" if names.all(func(n: String) -> bool: return n.length() == 1) else "/").join(names)


static func name_of(code: String) -> String:
	var number := code.get_slice(":", 1).to_int()
	match code.get_slice(":", 0):
		"mouse":
			return {1: "Linksklick", 2: "Rechtsklick", 3: "Mittelklick", 4: "Rad hoch", 5: "Rad runter", 6: "Rad links", 7: "Rad rechts"}.get(number, "Maustaste %d" % (number - 4))
		"key":
			var named: String = {KEY_SPACE: "Leertaste", KEY_SHIFT: "Shift", KEY_CTRL: "Strg", KEY_ALT: "Alt", KEY_META: "Cmd" if OS.get_name() == "macOS" else "Win", KEY_TAB: "Tab",
				KEY_LEFT: "←", KEY_RIGHT: "→", KEY_UP: "↑", KEY_DOWN: "↓", KEY_BACKSPACE: "Rücktaste", KEY_DELETE: "Entf", KEY_INSERT: "Einfg", KEY_HOME: "Pos1", KEY_END: "Ende",
				KEY_PAGEUP: "Bild ↑", KEY_PAGEDOWN: "Bild ↓", KEY_CAPSLOCK: "Feststell", KEY_PRINT: "Druck", KEY_MENU: "Menü"}.get(number, "")
			if not named.is_empty():
				return named
			if number >= KEY_KP_0 and number <= KEY_KP_9:
				return "Num %d" % (number - KEY_KP_0)
			# Gespeichert ist die Lage auf der Tastatur, gezeigt die Beschriftung: Z und Y stehen deutsch vertauscht.
			var shown := DisplayServer.keyboard_get_label_from_physical(number) if DisplayServer.get_name() != "headless" else number
			var text := OS.get_keycode_string(shown if shown != KEY_NONE else number)
			return text if not text.is_empty() else "Taste %d" % number
	return "–"
