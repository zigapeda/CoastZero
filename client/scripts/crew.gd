extends HBoxContainer
## Wer mitspielt: Plätze für alle, Bots ja oder nein und das Verhältnis der Teams, an das sich nur die Bots halten.

signal changed

## Wie `Config` und MIN_PLAYERS bis MAX_SOLDIERS im Server.
const DEFAULT_PLAYERS := 32
const MIN_PLAYERS := 2
const MAX_PLAYERS := 64

var _players := SpinBox.new()
var _bots := CheckBox.new()
var _ratio := HSlider.new()
var _split := Label.new()
## Anteil von Team 1; bleibt beim Ändern der Plätze erhalten.
var _share := 0.5
var _dragging := false


func _init(saved := {}) -> void:
	_players.min_value = MIN_PLAYERS
	_players.max_value = MAX_PLAYERS
	_players.prefix = "Plätze:"
	_players.custom_minimum_size.x = 124
	_players.tooltip_text = "Menschen und Bots zusammen. Voll ist der Server erst, wenn so viele Menschen mitspielen."
	_players.value_changed.connect(func(_value: float) -> void:
		_fit()
		changed.emit())
	add_child(_players)
	_bots.text = "Bots"
	_bots.tooltip_text = "Bots füllen freie Plätze und machen Menschen Platz.\nIst kein Mensch auf dem Server, ruht das Gefecht."
	_bots.toggled.connect(func(_on: bool) -> void:
		_fit()
		changed.emit())
	add_child(_bots)
	_ratio.tooltip_text = "Verhältnis von Team 1 zu Team 2. Daran halten sich nur die Bots, Menschen wählen ihr Team frei.\nGanz links spielt Team 1 ohne Bots: ihr gemeinsam gegen alle."
	_ratio.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ratio.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_ratio.value_changed.connect(func(value: float) -> void:
		_share = value / _players.value
		_label()
		changed.emit())
	_ratio.drag_started.connect(func() -> void: _dragging = true)
	_ratio.drag_ended.connect(func(_moved: bool) -> void: _dragging = false)
	add_child(_ratio)
	_split.custom_minimum_size.x = 64
	_split.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_split)
	var players := clampi(saved.get("players", DEFAULT_PLAYERS), MIN_PLAYERS, MAX_PLAYERS)
	var parts: PackedStringArray = str(saved.get("ratio", "")).split(":")
	var one := players / 2
	if parts.size() == 2 and parts[0].to_int() + parts[1].to_int() > 0:
		one = roundi(float(players) * parts[0].to_int() / (parts[0].to_int() + parts[1].to_int()))
	take(players, saved.get("bots", "on") != "off", one)


func players() -> int:
	return int(_players.value)


func bots() -> bool:
	return _bots.button_pressed


## Plätze von Team 1.
func team_one() -> int:
	return int(_ratio.value)


## Für den Serverstart.
func settings() -> Dictionary:
	return {"players": players(), "bots": "on" if bots() else "off", "ratio": "%d:%d" % [team_one(), players() - team_one()]}


## Übernimmt einen Stand, ohne ihn als Änderung zu melden.
func take(count: int, with_bots: bool, one: int) -> void:
	_players.set_value_no_signal(count)
	_bots.set_pressed_no_signal(with_bots)
	_share = float(one) / count
	_fit()


## Tippt oder zieht gerade jemand?
func editing() -> bool:
	return _dragging or _players.get_line_edit().has_focus()


func _fit() -> void:
	_ratio.set_block_signals(true)
	_ratio.max_value = _players.value
	_ratio.value = roundf(_share * _players.value)
	_ratio.set_block_signals(false)
	_ratio.visible = bots()
	_split.visible = bots()
	_label()


func _label() -> void:
	_split.text = "%d : %d" % [team_one(), players() - team_one()]
