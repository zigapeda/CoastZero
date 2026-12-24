extends VBoxContainer
## Eigenes Spiel: Mapreihenfolge mit Startseite je Map, Modus, Bots, Schwierigkeit und Startknopf.

## rotation ist die Liste für `--map` des Servers, etwa "coast:back:both,flusstal:front:once".
signal host_requested(rotation: String, mode: String, bots_per_player: int, difficulty: int, password: String, admin_password: String)

const MODES := ["ordered", "free"]
const LIST_HEIGHT := 76.0
## Wie BOTS_PER_PLAYER im Server.
const DEFAULT_BOTS := 3
const MAX_BOTS_PER_PLAYER := 12
## Reihenfolge wie `--difficulty` des Servers.
const DIFFICULTIES := ["Übung (kein Schaden)", "Normal", "Schwer", "Extrem"]

var _rows := VBoxContainer.new()
var _mode := OptionButton.new()
var _bots := OptionButton.new()
var _difficulty := OptionButton.new()
var _password := _secret("Serverpasswort (optional)", "Wer beitreten will, muss es eingeben. Leer: offen für alle.")
var _admin_password := _secret("Adminpasswort (optional)", "Schaltet im Spiel unter Esc die Serververwaltung frei. Leer: keine Verwaltung.")
var _host := Button.new()


func _init(rotation := "", mode := "ordered", bots_per_player := DEFAULT_BOTS, difficulty := 1) -> void:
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
	scroll.custom_minimum_size.y = LIST_HEIGHT
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	add_child(scroll)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_rows)

	var defence := HBoxContainer.new()
	add_child(defence)
	for n in range(1, MAX_BOTS_PER_PLAYER + 1):
		_bots.add_item("%d %s je Spieler" % [n, "Bot" if n == 1 else "Bots"])
	_bots.select(clampi(bots_per_player, 1, MAX_BOTS_PER_PLAYER) - 1)
	_bots.tooltip_text = "Mit jedem Spieler kommen so viele Bots dazu (höchstens 48 insgesamt)"
	_bots.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	defence.add_child(_bots)
	for level: String in DIFFICULTIES:
		_difficulty.add_item(level)
	_difficulty.select(clampi(difficulty, 0, DIFFICULTIES.size() - 1))
	_difficulty.tooltip_text = "Schwierigkeit: Reaktion, Treffsicherheit und Schaden der Bots"
	_difficulty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	defence.add_child(_difficulty)

	var access := HBoxContainer.new()
	add_child(access)
	access.add_child(_password)
	access.add_child(_admin_password)

	var bottom := HBoxContainer.new()
	add_child(bottom)
	for id: String in MODES:
		_mode.add_item(LevelData.MODE_TITLES[id])
	_mode.select(maxi(0, MODES.find(mode)))
	bottom.add_child(_mode)
	_host.text = "Server starten & beitreten"
	_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_host.pressed.connect(func() -> void: host_requested.emit(rotation_text(), MODES[_mode.selected], _bots.selected + 1, _difficulty.selected, _password.text, _admin_password.text))
	bottom.add_child(_host)

	for entry in rotation.split(",", false):
		var parts := entry.split(":")
		if LevelData.TITLES.has(parts[0]):
			_add(parts[0], parts.has("back"), not parts.has("once"))
	if _rows.get_child_count() == 0:
		_add(LevelData.DEFAULT, false, true)


static func _secret(caption: String, hint: String) -> LineEdit:
	var edit := LineEdit.new()
	edit.secret = true
	edit.max_length = Net.MAX_PASSWORD
	edit.placeholder_text = caption
	edit.tooltip_text = hint
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return edit


func set_busy(busy: bool) -> void:
	_host.disabled = busy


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
	start.tooltip_text = "Hier starten die Menschen"
	start.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(start)
	_fill_sides(start, id, int(back))
	map.item_selected.connect(func(index: int) -> void:
		_fill_sides(start, LevelData.TITLES.keys()[index], start.selected)
		_refresh_modes())
	var twice := CheckBox.new()
	twice.name = "Both"
	twice.text = "Beide Seiten"
	twice.tooltip_text = "Danach folgt eine Runde, in der die Menschen auf der anderen Seite starten"
	twice.button_pressed = both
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
	for side: String in LevelData.SIDES[id]:
		start.add_item("Start: " + side)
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
	_refresh_modes()


## Der Modus gilt für die ganze Reihenfolge; wählbar ist nur, was jede Map erlaubt.
func _refresh_modes() -> void:
	for i in MODES.size():
		var allowed := _rows.get_children().all(func(row: Node) -> bool:
			var map: OptionButton = row.get_node("Map")
			return LevelData.supported_modes(LevelData.TITLES.keys()[map.selected]).has(MODES[i]))
		_mode.set_item_disabled(i, not allowed)
	if _mode.is_item_disabled(_mode.selected):
		_mode.select(_mode.get_selectable_item())
