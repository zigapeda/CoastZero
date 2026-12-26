extends PanelContainer
## Serververwaltung im Spiel: Anmeldung, Spieler, Mapwechsel und Bots. Gibt es nur, wenn der Server ein
## Adminpasswort hat; was erlaubt ist, entscheidet immer der Server.

signal closed

const KeepBox := preload("res://scripts/keep_box.gd")
const HostMenu := preload("res://scripts/host_menu.gd")
const Crew := preload("res://scripts/crew.gd")
const Rules := preload("res://scripts/rules.gd")
const DONE := {
	Net.ADMIN_LOGIN: "Angemeldet.",
	Net.ADMIN_KICK: "Spieler hinausgeworfen.",
	Net.ADMIN_BAN: "Spieler gesperrt, bis der Server endet.",
	Net.ADMIN_UNBAN_ALL: "Alle Sperren aufgehoben.",
	Net.ADMIN_MAP: "Map gewechselt.",
	Net.ADMIN_NEXT: "Weiter in der Mapreihenfolge.",
	Net.ADMIN_RESTART: "Runde neu gestartet.",
	Net.ADMIN_DIFFICULTY: "Schwierigkeit geändert.",
	Net.ADMIN_BOTS: "Zahl der Bots geändert.",
	Net.ADMIN_SIDES: "Größe der Seiten geändert.",
	Net.ADMIN_RULES: "Gilt ab der nächsten Runde.",
}

var game: Game
var _login := VBoxContainer.new()
var _password := LineEdit.new()
var _keep := KeepBox.new("diesen Server verwalten.")
var _controls := VBoxContainer.new()
var _players := VBoxContainer.new()
var _listed := {}
var _unban := Button.new()
var _map := OptionButton.new()
var _start := OptionButton.new()
var _change := Button.new()
var _next := Button.new()
var _restart := Button.new()
var _difficulty := OptionButton.new()
var _crew := Crew.new()
## Verzögert wie die Regeln.
var _crew_t := 0.0
var _rules := Rules.new()
## Verzögert, damit nicht jeder Klick auf den Pfeil einen Befehl schickt.
var _rules_t := 0.0
var _status := Label.new()


func _init(for_game: Game) -> void:
	game = for_game
	game.admin_answered.connect(_on_answer)
	set_anchors_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.09, 0.11, 0.88)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(12)
	add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 600
	add_child(column)
	column.add_child(_heading("Serververwaltung", 22))

	column.add_child(_login)
	_password.secret = true
	_password.max_length = Net.MAX_PASSWORD
	_password.placeholder_text = "Adminpasswort"
	_password.text_submitted.connect(func(_text: String) -> void: _log_in())
	_login.add_child(_password)
	_keep.visible = not game.seal_address.is_empty()
	_login.add_child(_keep)
	_login.add_child(_button(Button.new(), "Anmelden", _log_in))

	column.add_child(_controls)
	_build_controls()

	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_color_override("font_color", Color(1.0, 0.92, 0.6))
	column.add_child(_status)
	column.add_child(_button(Button.new(), "Zurück", func() -> void: closed.emit()))
	visibility_changed.connect(func() -> void:
		if visible:
			_open())


func _build_controls() -> void:
	_controls.add_child(_heading("Spieler"))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 170
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_controls.add_child(scroll)
	_players.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_players)
	_controls.add_child(_button(_unban, "", func() -> void: game.admin_command(Net.ADMIN_UNBAN_ALL)))

	_controls.add_child(_heading("Map"))
	var choice := HBoxContainer.new()
	_controls.add_child(choice)
	for title: String in LevelData.TITLES.values():
		_map.add_item(title)
	_start.tooltip_text = "Hier startet Team 1; im Koop sind das alle Menschen"
	for option: OptionButton in [_map, _start]:
		option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		choice.add_child(option)
	_map.item_selected.connect(func(_index: int) -> void: _refresh_map(_start.selected))
	_controls.add_child(_button(_change, "Jetzt auf diese Map wechseln", func() -> void:
		game.admin_command(Net.ADMIN_MAP, PackedByteArray([_map.selected, _start.selected]))))
	var round_row := HBoxContainer.new()
	_controls.add_child(round_row)
	round_row.add_child(_button(_restart, "Runde neu starten", func() -> void: game.admin_command(Net.ADMIN_RESTART)))
	round_row.add_child(_button(_next, "Nächste der Reihenfolge", func() -> void: game.admin_command(Net.ADMIN_NEXT)))

	_controls.add_child(_heading("Bots"))
	var bots := HBoxContainer.new()
	_controls.add_child(bots)
	for level: String in HostMenu.DIFFICULTIES:
		_difficulty.add_item(level)
	_difficulty.item_selected.connect(func(index: int) -> void: game.admin_command(Net.ADMIN_DIFFICULTY, PackedByteArray([index])))
	_crew.tooltip_text = "Überzählige Bots verschwinden erst, wenn sie gefallen sind.\nDer Wechsel zwischen Koop und festen Seiten beginnt die Runde neu."
	_crew.changed.connect(func(_bots: int, _sides: Array) -> void: _crew_t = 0.6)
	_difficulty.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	for option: Control in [_difficulty, _crew]:
		option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bots.add_child(option)

	_controls.add_child(_heading("Regeln ab der nächsten Runde"))
	_controls.add_child(_rules)
	_rules.changed.connect(func() -> void: _rules_t = 0.6)


func _heading(text: String, size := 17) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	return label


func _button(button: Button, text: String, action: Callable) -> Button:
	button.text = text
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(action)
	return button


func _open() -> void:
	var outdated: bool = game.admin_seal != null and game.admin_seal.stored and not game.admin.get("admin", false) and not game.admin_login_pending()
	_status.text = "Das gemerkte Adminpasswort passt nicht mehr." if outdated else ""
	if game.level != null:
		_map.select(LevelData.TITLES.keys().find(game.level.id))
		_refresh_map(int(game.level.reversed))
	_process(0.0)
	if _login.visible:
		_password.grab_focus()


func _log_in() -> void:
	if not _password.text.is_empty() and not game.admin_login_pending():
		_status.text = "Anmeldung läuft …"
		game.admin_login(_password.text, _keep.button_pressed)
		_password.clear()


func _on_answer(action: int, result: int) -> void:
	match result:
		Net.ADMIN_OK:
			_status.text = DONE.get(action, "")
		Net.ADMIN_WRONG_PASSWORD:
			_status.text = "Falsches Adminpasswort."
		Net.ADMIN_DENIED:
			_status.text = "Bitte zuerst anmelden."
		_:
			_status.text = "Nicht möglich: Der Spieler ist weg oder teilt deine Adresse." if action in [Net.ADMIN_KICK, Net.ADMIN_BAN] \
					else "Nicht möglich: Auf einer Seite spielen schon mehr Menschen." if action in [Net.ADMIN_BOTS, Net.ADMIN_SIDES] \
					else "Der Server hat das abgelehnt."


## Startseiten der gewählten Map.
func _refresh_map(side: int) -> void:
	var id: String = LevelData.TITLES.keys()[_map.selected]
	_start.clear()
	for back: bool in [false, true]:
		_start.add_item(LevelData.side_title(id, back))
	_start.select(maxi(0, side))


func _process(delta: float) -> void:
	if _rules_t > 0.0:
		_rules_t -= delta
		if _rules_t <= 0.0:
			game.admin_command(Net.ADMIN_RULES, PackedByteArray(_rules.values().values()))
	if _crew_t > 0.0:
		_crew_t -= delta
		if _crew_t <= 0.0:
			var sides := _crew.sides()
			if sides.is_empty():
				game.admin_command(Net.ADMIN_BOTS, PackedByteArray([_crew.settings().bots_per_player]))
			else:
				game.admin_command(Net.ADMIN_SIDES, PackedByteArray(sides))
	if not visible:
		return
	var admin: bool = game.admin.get("admin", false)
	_login.visible = not admin
	_controls.visible = admin
	if not admin:
		return
	_list_players()
	_unban.visible = game.admin.bans > 0
	_unban.text = "Sperren aufheben (%d)" % game.admin.bans
	# Solange ein Befehl unterwegs ist, gilt noch die eigene Auswahl.
	if game._admin_queue.is_empty():
		if _rules_t <= 0.0 and not _rules.editing():
			_rules.take(game.admin.rules)
		if not _difficulty.get_popup().visible and _difficulty.selected != game.admin.difficulty:
			_difficulty.select(game.admin.difficulty)
		if _crew_t <= 0.0 and not _crew.editing():
			_crew.take(game.admin.bots_per_player, [] if game.admin.sides[0] == 0 else game.admin.sides)


func _list_players() -> void:
	var names := {}
	for id: int in game.roster:
		names[id] = game.roster[id].name + ("" if game.rivals().is_empty() else " · Team %d" % (game.roster[id].team + 1))
	if names == _listed:
		return
	_listed = names
	for row in _players.get_children():
		_players.remove_child(row)
		row.queue_free()
	for id: int in names:
		var row := HBoxContainer.new()
		row.name = "Player%d" % id
		var label := Label.new()
		label.text = names[id] + (" (du)" if id == game.my_id else "")
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		if id != game.my_id:
			for entry: Array in [["Kick", "Darf wieder beitreten", Net.ADMIN_KICK], ["Sperren", "Sperrt die IP-Adresse, bis der Server endet", Net.ADMIN_BAN]]:
				var button := Button.new()
				button.name = entry[0]
				button.text = entry[0]
				button.tooltip_text = entry[1]
				button.pressed.connect(func() -> void: game.admin_command(entry[2], PackedByteArray([id])))
				row.add_child(button)
		_players.add_child(row)
