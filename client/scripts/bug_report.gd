extends PanelContainer
## Fehler melden (F12): Beschreibung und Aufzeichnung als ZIP an den Server. Bestätigt er sie nicht,
## bleibt die Datei auf diesem Rechner. Spielernamen kommen nicht hinein, darum auch kein Bild des Spiels.

signal closed

const FOLDER := "user://bugreports"
const MAX_TEXT := 1000
## Größe eines Stücks; mit Kopf bleibt das Paket unter 1400 Byte.
const CHUNK := 1200
## So viele Stücke dürfen unbestätigt unterwegs sein.
const WINDOW := 48
## Stücke je Sekunde, knapp 300 KB/s: Das Spiel läuft nebenher weiter.
const RATE := 240.0
const RESEND := 0.25
const GIVE_UP := 5.0

var game: Game
var _kind := OptionButton.new()
var _text := TextEdit.new()
var _send := Button.new()
var _recording := PackedByteArray()
var _info := {}

## Gepackter Bericht auf dem Weg zum Server
var _task := -1
var _path := ""
var _data := PackedByteArray()
var _id := 0
var _acked := 0
var _next := 0
var _budget := 0.0
var _stalled := 0.0
var _silent := 0.0


func _init(for_game: Game) -> void:
	game = for_game
	set_anchors_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.09, 0.11, 0.88)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(12)
	add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 560
	add_child(column)
	var title := Label.new()
	title.text = "Feedback zum Spiel"
	title.add_theme_font_size_override("font_size", 22)
	column.add_child(title)
	_kind.add_item("Fehler melden")
	_kind.add_item("Feature vorschlagen")
	_kind.item_selected.connect(func(_index: int) -> void: _refresh())
	column.add_child(_kind)
	_text.custom_minimum_size.y = 110
	_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_text.text_changed.connect(_refresh)
	column.add_child(_text)
	var note := Label.new()
	note.text = "Mitgeschickt wird die Aufzeichnung dieses Lebens (1 bis 5 Minuten) ohne Spielernamen und ohne Bild. Schreib bitte keine persönlichen Angaben in den Text. Der Bericht geht an den Server, auf dem du spielst. Der Betreiber kann ihn mit einem KI-Assistenten auswerten. Das Spiel läuft weiter."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 14)
	column.add_child(note)
	var row := HBoxContainer.new()
	column.add_child(row)
	var cancel := Button.new()
	cancel.text = "Abbrechen (Esc)"
	cancel.pressed.connect(_close)
	_send.pressed.connect(_submit)
	for button: Button in [cancel, _send]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)


## Hält fest, was bis zu diesem Moment geschah; Tippen verlängert die Aufzeichnung nicht.
func open() -> void:
	_recording = game.net.recorder.cut()
	_kind.select(0)
	_info = {
		"format": 1, "protocol": Net.VERSION, "version": ProjectSettings.get_setting("application/config/version"),
		"time": Time.get_datetime_string_from_system(), "player": game.my_id, "team": game.team,
		"map": game.level.id, "reversed": game.level.reversed, "round": game.latest.round, "tick": game.latest.tick,
		"os": "%s %s" % [OS.get_name(), OS.get_version()], "gpu": RenderingServer.get_video_adapter_name(),
		"fps": Engine.get_frames_per_second(), "stats": game.stats,
	}
	_text.clear()
	_refresh()
	_text.grab_focus()


func _refresh() -> void:
	_text.placeholder_text = "Was würdest du gerne im Spiel ändern oder ergänzen?" if _kind.selected == 1 else "Was ist passiert? Was hättest du erwartet?"
	if _text.text.length() > MAX_TEXT:
		_text.text = _text.text.left(MAX_TEXT)
		_text.set_caret_line(_text.get_line_count() - 1)
		_text.set_caret_column(_text.get_line(_text.get_line_count() - 1).length())
	_send.text = "Der vorige Bericht wird noch gesendet …" if busy() else "Senden (Enter)"
	_send.disabled = busy() or _text.text.strip_edges().is_empty()


func busy() -> bool:
	return _task >= 0 or not _data.is_empty()


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not visible or key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_close()
	elif key.keycode in [KEY_ENTER, KEY_KP_ENTER] and not key.shift_pressed and not key.alt_pressed:
		get_viewport().set_input_as_handled()
		_submit()


func _close() -> void:
	_recording = PackedByteArray()
	closed.emit()


func _submit() -> void:
	if _send.disabled:
		return
	DirAccess.make_dir_recursive_absolute(FOLDER)
	_path = FOLDER.path_join("%s-%d.zip" % [Time.get_datetime_string_from_system().replace(":", "").replace("T", "-"), Time.get_ticks_msec()])
	_info["kind"] = "feature" if _kind.selected == 1 else "bug"
	# Packen dauert bei vollem Gefecht länger als ein Bild.
	_task = WorkerThreadPool.add_task(_pack.bind(_path, without_names(_text.text.strip_edges(), game.roster), _info, _recording))
	_close()


## Ersetzt die Namen der Mitspieler durch ihre Nummer, lange zuerst.
static func without_names(text: String, roster: Dictionary) -> String:
	var ids := roster.keys()
	ids.sort_custom(func(a: int, b: int) -> bool: return roster[a].name.length() > roster[b].name.length())
	for id: int in ids:
		var name: String = roster[id].name.strip_edges()
		if name.is_empty():
			continue
		var special := RegEx.create_from_string("([^\\p{L}\\p{N}\\s])")
		var word := RegEx.create_from_string("(?i)(?<![\\p{L}\\p{N}])%s(?![\\p{L}\\p{N}])" % special.sub(name, "\\$1", true))
		text = word.sub(text, "[Spieler %d]" % id, true)
	return text


static func _pack(path: String, text: String, info: Dictionary, recording: PackedByteArray) -> void:
	var zip := ZIPPacker.new()
	if zip.open(path) != OK:
		return
	var files := {"beschreibung.txt": text.to_utf8_buffer(), "info.json": JSON.stringify(info, "\t").to_utf8_buffer(), "aufzeichnung.bin": recording}
	for name: String in files:
		zip.start_file(name)
		zip.write_file(files[name])
		zip.close_file()
	zip.close()


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)


func _process(delta: float) -> void:
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_data = FileAccess.get_file_as_bytes(_path)
		if _data.is_empty():
			_finish("Der Fehlerbericht ließ sich nicht speichern.")
			return
		_id = randi()
		_acked = 0
		_next = 0
		_budget = 0.0
		_stalled = 0.0
		_silent = 0.0
	if _data.is_empty():
		return
	_silent += delta
	_stalled += delta
	if _silent > GIVE_UP:
		_keep("Der Server antwortet nicht auf den Fehlerbericht")
		return
	if _stalled > RESEND:
		_stalled = 0.0
		_next = _acked
	_budget = minf(_budget + delta * RATE, 16.0)
	while _budget >= 1.0 and _next < _acked + WINDOW and _next * CHUNK < _data.size():
		game.net.send_report(game.session, _id, _data.size(), _next, _data.slice(_next * CHUNK, (_next + 1) * CHUNK))
		_next += 1
		_budget -= 1.0


## Antwort des Servers (REPORT_ACK)
func answer(msg: Dictionary) -> void:
	if _data.is_empty() or msg.id != _id:
		return
	_silent = 0.0
	if msg.state == Net.REPORT_SAVED:
		DirAccess.remove_absolute(_path)
		_finish("Fehlerbericht gesendet – danke!")
	elif msg.state == Net.REPORT_REFUSED:
		_keep("Der Server nimmt den Fehlerbericht nicht an")
	elif msg.chunks > _acked:
		_acked = msg.chunks
		_next = maxi(_next, _acked)
		_stalled = 0.0


func _keep(why: String) -> void:
	print("Fehlerbericht: ", ProjectSettings.globalize_path(_path))
	_finish("%s. Er liegt unter %s" % [why, ProjectSettings.globalize_path(_path)])


func _finish(text: String) -> void:
	_data = PackedByteArray()
	game.feed.append({"text": text, "at": Time.get_ticks_msec()})
	_refresh()
