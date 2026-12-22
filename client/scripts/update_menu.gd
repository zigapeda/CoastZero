extends HBoxContainer

const REPO := "zigapeda/CoastZero"
const API := "https://api.github.com/repos/" + REPO + "/releases/latest"
const RELEASES := "https://github.com/" + REPO + "/releases"
const PACK_DESKTOP := "CoastZero-4.8-Windows-Linux.pck"
const PACK_MACOS := "CoastZero-4.8-macOS.pck"
const Store = preload("res://scripts/update_store.gd")
const FullUpdate = preload("res://scripts/full_update.gd")

var status := Label.new()
var button := Button.new()
var current := str(ProjectSettings.get_setting(Store.VERSION))
var pending := ""
var _full: FullUpdate


static func pack_name() -> String:
	return PACK_MACOS if OS.get_name() == "macOS" else PACK_DESKTOP


static func enabled() -> bool:
	return not OS.has_feature("editor") and DisplayServer.get_name() != "headless"




func _ready() -> void:
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.clip_text = true
	status.text = "v" + current
	add_child(status)
	add_child(button)
	button.text = "Update suchen"
	button.pressed.connect(_check)
	if enabled() and not OS.get_cmdline_user_args().has("--no-update"):
		if OS.get_cmdline_user_args().has("--update-reverted"):
			status.text = "Update zurückgesetzt · v" + current
		elif current != "0.0.0":
			_check()
	else:
		button.disabled = true
		status.text += " · Updates deaktiviert"


func _check() -> void:
	if pending == "restart":
		OS.set_restart_on_exit(true)
		get_tree().quit()
		return
	if pending == "install":
		if _full.request_install():
			get_tree().quit()
		else:
			status.text = "Update-Hilfsprogramm ist nicht mehr verfügbar."
			pending = ""
			button.text = "Update suchen"
		return
	if pending == "manual":
		OS.shell_open(RELEASES + "/latest")
		return
	button.disabled = true
	status.tooltip_text = ""
	status.text = "v" + current + " · Suche nach Updates …"
	await _fetch()
	button.disabled = false


func _request(url: String, limit: int, file := "") -> Dictionary:
	var http := HTTPRequest.new()
	add_child(http)
	http.timeout = 10 if file.is_empty() else 120
	http.body_size_limit = limit
	http.download_file = file
	http.accept_gzip = false
	if http.request(url, ["User-Agent: CoastZero"]) != OK:
		http.queue_free()
		return {}
	var result: Array = await http.request_completed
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
	var pack := pack_name()
	var digest := _asset_sha(assets, pack)
	if not digest.is_empty():
		status.text = "Lade v" + version + " …"
		var temp := Store.INDEX + "." + str(OS.get_process_id()) + ".part"
		var result := await _request(_asset_url(tag, pack), 268435456, temp)
		if result.is_empty() or not Store.stage(temp, version, digest):
			DirAccess.remove_absolute(temp)
			status.text = "Update fehlgeschlagen · v" + current
			return
		status.text = "v" + version + " bereit"
		button.text = "Neu starten"
		pending = "restart"
		return

	var archive := FullUpdate.archive_name()
	digest = _asset_sha(assets, archive)
	if not digest.is_empty():
		_full = FullUpdate.new()
		status.text = "Lade Client v" + version + " …"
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
