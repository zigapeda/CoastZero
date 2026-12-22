extends HBoxContainer

const REPO := "zigapeda/CoastZero"
const API := "https://api.github.com/repos/" + REPO + "/releases/latest"
const RELEASES := "https://github.com/" + REPO + "/releases"
const PACK_DESKTOP := "CoastZero-4.8-Windows-Linux.pck"
const PACK_MACOS := "CoastZero-4.8-macOS.pck"
const INDEX := "user://update-4.8.cfg"
const VERSION := "application/config/version"

var status := Label.new()
var button := Button.new()
var current := str(ProjectSettings.get_setting(VERSION))
var pending := ""


static func pack_name() -> String:
	return PACK_MACOS if OS.get_name() == "macOS" else PACK_DESKTOP


static func enabled() -> bool:
	return not OS.has_feature("editor") and DisplayServer.get_name() != "headless"


static func valid(version: String) -> bool:
	var parts := version.split(".")
	if parts.size() != 3:
		return false
	for part in parts:
		if part.length() > 9 or not part.is_valid_int() or str(int(part)) != part or int(part) < 0:
			return false
	return true


static func newer(candidate: String, installed: String) -> bool:
	if not valid(candidate) or not valid(installed):
		return false
	var a := candidate.split(".")
	var b := installed.split(".")
	for i in 3:
		if a[i] != b[i]:
			return int(a[i]) > int(b[i])
	return false


static func mount(index := INDEX) -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(index) != OK:
		return false
	var version := str(cfg.get_value("update", "version", ""))
	if not newer(version, str(ProjectSettings.get_setting(VERSION))):
		return false
	var path := index + "." + version + ".pck"
	if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != cfg.get_value("update", "sha256", ""):
		return false
	if not ProjectSettings.load_resource_pack(path):
		return false
	ProjectSettings.set_setting(VERSION, version)
	return true


func _ready() -> void:
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.clip_text = true
	status.text = "v" + current
	add_child(status)
	add_child(button)
	button.text = "Update suchen"
	button.pressed.connect(_check)
	if enabled() and not OS.get_cmdline_user_args().has("--no-update"):
		if current != "0.0.0":
			_check()
	else:
		button.disabled = true
		status.text += " · Updates deaktiviert"


func _check() -> void:
	if pending == "restart":
		OS.set_restart_on_exit(true)
		get_tree().quit()
		return
	if pending == "full":
		OS.shell_open(RELEASES + "/latest")
		return
	button.disabled = true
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
	if not tag.begins_with("v") or not valid(version):
		return
	if not newer(version, current):
		status.text = "v" + current + " · Aktuell"
		return
	var pack := pack_name()
	for asset in release.get("assets", []):
		if asset.get("name") != pack:
			continue
		var digest := str(asset.get("digest", ""))
		if not digest.begins_with("sha256:") or digest.length() != 71:
			break
		status.text = "Lade v" + version + " …"
		var temp := INDEX + "." + str(OS.get_process_id()) + ".part"
		var result := await _request(RELEASES + "/download/" + tag + "/" + pack, 268435456, temp)
		if result.is_empty() or not stage(temp, version, digest.substr(7)):
			DirAccess.remove_absolute(temp)
			status.text = "Update fehlgeschlagen · v" + current
			return
		status.text = "v" + version + " bereit"
		button.text = "Neu starten"
		pending = "restart"
		return
	if OS.get_name() == "macOS" and release.get("assets", []).any(
			func(asset: Dictionary) -> bool: return asset.get("name") == PACK_DESKTOP):
		status.text = "v" + version + " · macOS-Paket ausstehend"
	else:
		status.text = "v" + version + " verfügbar"
		button.text = "Vollversion laden"
		pending = "full"


static func stage(temp: String, version: String, sha: String, index := INDEX) -> bool:
	if not valid(version) or sha.length() != 64 or FileAccess.get_sha256(temp) != sha:
		return false
	var cfg := ConfigFile.new()
	cfg.set_value("update", "version", version)
	cfg.set_value("update", "sha256", sha)
	if DirAccess.rename_absolute(temp, index + "." + version + ".pck") != OK:
		return false
	return cfg.save(temp) == OK and DirAccess.rename_absolute(temp, index) == OK
