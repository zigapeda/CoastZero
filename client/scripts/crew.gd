extends VBoxContainer
## Wer mitspielt: Bots je Spieler im Koop oder zwei feste Seiten, die Bots auffüllen.

## bots_per_player im Koop, sonst 0; sides leer im Koop, sonst die Größen von Team 1 und Team 2.
signal changed(bots_per_player: int, sides: Array)

## Wie BOTS_PER_PLAYER im Server.
const DEFAULT_BOTS := 3
const MAX_BOTS_PER_PLAYER := 12
## Wie MAX_SOLDIERS im Server.
const MAX_SOLDIERS := 64

var _choice := OptionButton.new()
var _row := HBoxContainer.new()
var _boxes: Array[SpinBox] = []


func _init(bots_per_player := DEFAULT_BOTS, saved_sides := "") -> void:
	for n in range(1, MAX_BOTS_PER_PLAYER + 1):
		_choice.add_item("%d %s je Spieler" % [n, "Bot" if n == 1 else "Bots"])
	_choice.add_item("Feste Seiten")
	_choice.tooltip_text = "Koop: Mit jedem Spieler kommen so viele Bots dazu (höchstens 48 insgesamt).\nFeste Seiten: Beide Seiten sind immer voll, Bots füllen sie auf. Menschen können auf beiden Seiten spielen."
	_choice.clip_text = true
	_choice.item_selected.connect(func(_index: int) -> void:
		_row.visible = fixed()
		_report())
	add_child(_choice)
	add_child(_row)
	for team in 2:
		var box := SpinBox.new()
		box.min_value = 1
		box.max_value = MAX_SOLDIERS - 1
		box.value = MAX_SOLDIERS / 2
		box.prefix = "Team %d:" % (team + 1)
		box.tooltip_text = "Menschen und Bots zusammen, beide Seiten höchstens %d.\nTeam 1 beginnt auf der Startseite der Map, Team 2 gegenüber." % MAX_SOLDIERS
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.value_changed.connect(func(value: float) -> void:
			# Was über die Obergrenze geht, fehlt der anderen Seite.
			var other := _boxes[1 - team]
			other.set_value_no_signal(minf(other.value, MAX_SOLDIERS - value))
			_report())
		_boxes.append(box)
		_row.add_child(box)
	var parts := saved_sides.split(":")
	take(bots_per_player, [parts[0].to_int(), parts[1].to_int()] if parts.size() == 2 else [])


func fixed() -> bool:
	return _choice.selected == MAX_BOTS_PER_PLAYER


func sides() -> Array:
	return [int(_boxes[0].value), int(_boxes[1].value)] if fixed() else []


## Für den Serverstart: entweder Bots je Spieler oder feste Seiten.
func settings() -> Dictionary:
	return {"sides": "%d:%d" % sides()} if fixed() else {"bots_per_player": _choice.selected + 1}


## Übernimmt einen Stand, ohne ihn als Änderung zu melden.
func take(bots_per_player: int, wanted: Array) -> void:
	if wanted.size() == 2:
		_choice.select(MAX_BOTS_PER_PLAYER)
		var one := clampi(wanted[0], 1, MAX_SOLDIERS - 1)
		_boxes[0].set_value_no_signal(one)
		_boxes[1].set_value_no_signal(clampi(wanted[1], 1, MAX_SOLDIERS - one))
	elif bots_per_player >= 1 and bots_per_player <= MAX_BOTS_PER_PLAYER:
		_choice.select(bots_per_player - 1)
	else:
		_choice.select(-1)
		_choice.text = "Feste Zahl Bots" if bots_per_player < 1 else "%d Bots je Spieler" % bots_per_player
	_row.visible = fixed()


## Wählt oder tippt gerade jemand?
func editing() -> bool:
	return _choice.get_popup().visible or _boxes.any(func(box: SpinBox) -> bool: return box.get_line_edit().has_focus())


func _report() -> void:
	changed.emit(0 if fixed() else _choice.selected + 1, sides())
