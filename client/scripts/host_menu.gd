extends VBoxContainer
## Eigenes Spiel: Mapreihenfolge mit Startseite je Map, Bots, Schwierigkeit, Nachschub, Zeit und Startknopf.
## Den Modus gibt die Map vor: Angriff oder Verteidigung je nach Startseite, sonst Gefecht.

## rotation ist die Liste für `--map` des Servers, etwa "coast:back:both,flusstal:front:once".
## settings: bots_per_player oder sides, difficulty und die Werte aus `rules.gd`.
signal host_requested(rotation: String, settings: Dictionary, password: String)

const Rules := preload("res://scripts/rules.gd")
const Crew := preload("res://scripts/crew.gd")
const LIST_HEIGHT := 68.0
## Die Zeile mit den Seitengrößen geht von der Liste ab, sonst passt das Menü nicht auf 720 Punkte.
const SIDES_HEIGHT := 35.0
## Reihenfolge wie `--difficulty` des Servers.
const DIFFICULTIES := ["Dummys (stehen, kein Schaden)", "Übung (kein Schaden)", "Einfach", "Normal", "Schwer", "Extrem"]
const DEFAULT_DIFFICULTY := 3
## Dummys greifen nicht an, also gibt es sie nur im Koop, wo die Menschen angreifen.
const DUMMIES := 0

var _rows := VBoxContainer.new()
var _crew: Crew
var _difficulty := OptionButton.new()
var _rules: Rules
var _password := LineEdit.new()
var _host := Button.new()


func _init(rotation := "", settings := {}) -> void:
	var head := HBoxContainer.new()
	add_child(head)
	var title := Label.new()
	title.text = "Eigenes Spiel: Mapreihenfolge"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var add := Button.new()
	add.text = "+ Map"
	add.pressed.connect(func() -> void: _add_next())
	head.add_child(add)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	add_child(scroll)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_rows)

	var defence := HBoxContainer.new()
	add_child(defence)
	_crew = Crew.new(clampi(settings.get("bots_per_player", Crew.DEFAULT_BOTS), 1, Crew.MAX_BOTS_PER_PLAYER), settings.get("sides", ""))
	_crew.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var fit := func() -> void: scroll.custom_minimum_size.y = LIST_HEIGHT - (SIDES_HEIGHT if _crew.fixed() else 0.0)
	fit.call()
	_crew.changed.connect(func(_bots: int, _sides: Array) -> void:
		fit.call()
		_refresh_dummies())
	defence.add_child(_crew)
	for level: String in DIFFICULTIES:
		_difficulty.add_item(level)
	_difficulty.select(clampi(settings.get("difficulty", DEFAULT_DIFFICULTY), 0, DIFFICULTIES.size() - 1))
	_difficulty.tooltip_text = "Schwierigkeit: Reaktion, Treffsicherheit und Schaden der Bots.\nDummys bleiben auf ihren Posten, in der Übung spielen die Bots normal, aber ohne Schaden.\nDummys gibt es nur im Koop, und nur wenn ihr in jeder Runde angreift."
	_difficulty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_difficulty.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_difficulty.clip_text = true
	defence.add_child(_difficulty)

	_rules = Rules.new(settings)
	add_child(_rules)

	_password.secret = true
	_password.max_length = Net.MAX_PASSWORD
	_password.placeholder_text = "Serverpasswort (optional)"
	_password.tooltip_text = "Wer beitreten will, muss es eingeben. Leer: offen für alle."
	_password.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var bottom := HBoxContainer.new()
	add_child(bottom)
	bottom.add_child(_password)
	_host.text = "Server starten & beitreten"
	_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_host.pressed.connect(func() -> void: host_requested.emit(rotation_text(), settings(), _password.text))
	bottom.add_child(_host)

	for entry in rotation.split(",", false):
		var parts := entry.split(":")
		if LevelData.TITLES.has(parts[0]):
			_add(parts[0], parts.has("back"), not parts.has("once"))
	if _rows.get_child_count() == 0:
		_add(LevelData.DEFAULT, false, true)


func set_busy(busy: bool) -> void:
	_host.disabled = busy


func settings() -> Dictionary:
	return _rules.values().merged(_crew.settings()).merged({"difficulty": _difficulty.selected})


func rotation_text() -> String:
	var out := PackedStringArray()
	for row in _rows.get_children():
		var map: OptionButton = row.get_node("Map")
		var start: OptionButton = row.get_node("Start")
		var both: CheckBox = row.get_node("Both")
		out.append("%s:%s:%s" % [LevelData.TITLES.keys()[map.selected], ["front", "back"][start.selected], "both" if both.button_pressed else "once"])
	return ",".join(out)


## Schlägt die Map nach der letzten der Liste vor.
func _add_next() -> void:
	var maps := LevelData.TITLES.keys()
	var last: OptionButton = _rows.get_child(-1).get_node("Map")
	_add(maps[(last.selected + 1) % maps.size()], false, true)
	await get_tree().process_frame
	(_rows.get_child(-1).get_node("Map") as Control).grab_focus()


func _add(id: String, back: bool, both: bool) -> void:
	var row := HBoxContainer.new()
	var map := OptionButton.new()
	map.name = "Map"
	map.tooltip_text = "Map"
	for title: String in LevelData.TITLES.values():
		map.add_item(title)
	map.select(LevelData.TITLES.keys().find(id))
	row.add_child(map)
	var start := OptionButton.new()
	start.name = "Start"
	start.tooltip_text = "Hier startet Team 1; im Koop sind das alle Menschen"
	start.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(start)
	_fill_sides(start, id, int(back))
	map.item_selected.connect(func(index: int) -> void:
		_fill_sides(start, LevelData.TITLES.keys()[index], start.selected)
		_refresh_dummies())
	start.item_selected.connect(func(_index: int) -> void: _refresh_dummies())
	var twice := CheckBox.new()
	twice.name = "Both"
	twice.text = "Beide Seiten"
	twice.tooltip_text = "Danach folgt eine Runde, in der die Seiten getauscht sind"
	twice.button_pressed = both
	twice.toggled.connect(func(_on: bool) -> void: _refresh_dummies())
	row.add_child(twice)
	row.add_child(_button("↑", "Früher spielen", func() -> void: _move(row, -1)))
	row.add_child(_button("↓", "Später spielen", func() -> void: _move(row, 1)))
	row.add_child(_button("×", "Entfernen", func() -> void: _remove(row)))
	_rows.add_child(row)
	_refresh()


func _button(text: String, hint: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = hint
	b.custom_minimum_size.x = 28
	b.pressed.connect(action)
	return b


func _fill_sides(start: OptionButton, id: String, selected: int) -> void:
	start.clear()
	for back: bool in [false, true]:
		start.add_item(LevelData.side_title(id, back))
	start.select(selected)


func _move(row: Node, by: int) -> void:
	_rows.move_child(row, clampi(row.get_index() + by, 0, _rows.get_child_count() - 1))
	_refresh()


func _remove(row: Node) -> void:
	_rows.remove_child(row)
	row.queue_free()
	_refresh()


## Die letzte Map lässt sich nicht entfernen, die äußeren nicht weiter schieben.
func _refresh() -> void:
	var count := _rows.get_child_count()
	for row in _rows.get_children():
		(row.get_child(3) as Button).disabled = row.get_index() == 0
		(row.get_child(4) as Button).disabled = row.get_index() == count - 1
		(row.get_child(5) as Button).disabled = count == 1
	_refresh_dummies()


func _refresh_dummies() -> void:
	var attacking := not _crew.fixed() and _rows.get_children().all(func(row: Node) -> bool:
		var id: String = LevelData.TITLES.keys()[(row.get_node("Map") as OptionButton).selected]
		var back: bool = (row.get_node("Start") as OptionButton).selected == 1
		return LevelData.mode_of(id, back) == LevelData.Mode.ATTACK and not (row.get_node("Both") as CheckBox).button_pressed)
	_difficulty.set_item_disabled(DUMMIES, not attacking)
	if not attacking and _difficulty.selected == DUMMIES:
		_difficulty.select(DUMMIES + 1)
