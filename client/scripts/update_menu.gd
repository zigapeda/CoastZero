extends VBoxContainer

## Ein Update wartet auf den Spieler, siehe `pending`, oder nicht mehr.
signal pending_changed

const REPO := "zigapeda/CoastZero"
const API := "https://api.github.com/repos/" + REPO + "/releases/latest"
const RELEASES := "https://github.com/" + REPO + "/releases"
const Store = preload("res://scripts/update_store.gd")
const FullUpdate = preload("res://scripts/full_update.gd")

static var path := "user://settings.cfg"

var status := Label.new()
var button := Button.new()
var bar := ProgressBar.new()
var auto := OptionButton.new()
var current := str(ProjectSettings.get_setting(Store.VERSION))
var pending := ""
var _download: HTTPRequest
var _label := ""
var _full: FullUpdate


static func enabled() -> bool:
	return not OS.has_feature("editor") and DisplayServer.get_name() != "headless"


## Von sich aus fragt das Spiel erst bei GitHub an, wenn der Spieler es erlaubt hat.
static func automatic() -> bool:
	var config := ConfigFile.new()
	config.load(path)
	return config.get_value("update", "auto", false) == true


static func _save_automatic(choice: int) -> void:
	var config := ConfigFile.new()
	# Andere Einstellungen stehen in derselben Datei.
	config.load(path)
	config.set_value("update", "auto", choice == 1)
	config.save(path)


func _ready() -> void:
	var choice := HBoxContainer.new()
	add_child(choice)
	var label := Label.new()
	label.text = "Updates"
	label.custom_minimum_size.x = 86
	choice.add_child(label)
	auto.add_item("Nur von Hand suchen")
	auto.add_item("Beim Start automatisch suchen")
	auto.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	auto.tooltip_text = "Fragt bei GitHub nach der neuesten Version. GitHub erfährt dabei deine IP-Adresse."
	auto.select(int(automatic()))
	auto.item_selected.connect(_save_automatic)
	choice.add_child(auto)
	# Eigene Zeile: Neben Balken und Knopf wäre für Version und Megabyte kein Platz.
	# Kein Umbruch: Die Höhe stünde erst beim Anzeigen fest, und die Seite spränge.
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	status.text = "v" + current
	add_child(status)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	add_child(row)
	bar.custom_minimum_size = Vector2(150, 0)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.visible = false
	row.add_child(bar)
	row.add_child(button)
	button.text = "Update suchen"
	button.pressed.connect(_check)
	if enabled() and not OS.get_cmdline_user_args().has("--no-update"):
		if OS.get_cmdline_user_args().has("--update-reverted"):
			status.text = "Update zurückgesetzt · v" + current
		elif automatic() and current != "0.0.0":
			_check()
	else:
		button.disabled = true
		status.text += " · Updates deaktiviert"


func _process(_delta: float) -> void:
	bar.visible = is_instance_valid(_download)
	if bar.visible:
		_show_progress(_download.get_downloaded_bytes(), _download.get_body_size())


## Die Größe ist erst mit der Antwort des Servers bekannt (vorher -1).
func _show_progress(loaded: int, total: int) -> void:
	if total <= 0:
		bar.value = 0.0
		status.text = _label + " …"
		return
	bar.value = minf(100.0, 100.0 * loaded / total)
	status.text = "%s · %d von %d MB" % [_label, roundi(loaded / 1e6), roundi(total / 1e6)]


func _check() -> void:
	if pending == "install":
		if _full.request_install():
			get_tree().quit()
		else:
			status.text = "Update-Hilfsprogramm ist nicht mehr verfügbar."
			pending = ""
			button.text = "Update suchen"
			pending_changed.emit()
		return
	if pending == "manual":
		OS.shell_open(RELEASES + "/latest")
		return
	button.disabled = true
	status.tooltip_text = ""
	status.text = "v" + current + " · Suche nach Updates …"
	await _fetch()
	button.disabled = false
	pending_changed.emit()


func _request(url: String, limit: int, file := "") -> Dictionary:
	var http := HTTPRequest.new()
	add_child(http)
	http.timeout = 10 if file.is_empty() else 600
	http.body_size_limit = limit
	http.download_file = file
	http.accept_gzip = false
	if http.request(url, ["User-Agent: CoastZero"]) != OK:
		http.queue_free()
		return {}
	if not file.is_empty():
		_download = http
	var result: Array = await http.request_completed
	_download = null
	http.queue_free()
	if result[0] != HTTPRequest.RESULT_SUCCESS or result[1] != 200:
		return {}
	return {"body": result[3]}


func _fetch() -> void:
	var response := await _request(API, 1048576)
	var body: PackedByteArray = response.get("body", PackedByteArray())
	var release = JSON.parse_string(body.get_string_from_utf8()) if not body.is_empty() else null
	status.text = "v" + current + " · Updatesuche nicht möglich"
	if not release is Dictionary or release.get("prerelease", true) or release.get("draft", true):
		return
	var tag := str(release.get("tag_name", ""))
	var version := tag.trim_prefix("v")
	if not tag.begins_with("v") or not Store.valid(version):
		return
	if not Store.newer(version, current):
		status.text = "v" + current + " · Aktuell"
		return
	var assets: Array = release.get("assets", [])
	var archive := FullUpdate.archive_name()
	var digest := _asset_sha(assets, archive)
	if not digest.is_empty():
		_full = FullUpdate.new()
		_label = "Lade v" + version
		status.text = _label + " …"
		var result := await _request(_asset_url(tag, archive), 536870912, _full.archive)
		if result.is_empty():
			DirAccess.remove_absolute(_full.archive)
			status.text = "Client-Download fehlgeschlagen · v" + current
			return
		status.text = "Bereite Client v" + version + " vor …"
		var error := await _full.prepare(version, digest, get_tree())
		if error.is_empty():
			status.text = "Client v" + version + " bereit"
			button.text = "Aktualisieren und neu starten"
			pending = "install"
		else:
			status.text = "Update konnte nicht vorbereitet werden"
			status.tooltip_text = error
			button.text = "Vollversion laden"
			pending = "manual"
		return

	if OS.get_name() == "macOS" and not assets.any(
			func(asset: Dictionary) -> bool: return asset.get("name") == archive):
		status.text = "v" + version + " · macOS-Paket ausstehend"
	else:
		status.text = "v" + version + " verfügbar"
		button.text = "Vollversion laden"
		pending = "manual"


static func _asset_url(tag: String, name: String) -> String:
	return RELEASES + "/download/" + tag + "/" + name


static func _asset_sha(assets: Array, name: String) -> String:
	for asset: Dictionary in assets:
		if asset.get("name") == name:
			var digest := str(asset.get("digest", ""))
			if digest.begins_with("sha256:") and digest.length() == 71:
				return digest.substr(7)
			break
	return ""
