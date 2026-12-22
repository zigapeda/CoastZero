extends RefCounted

const Helper = preload("res://scripts/hosted_server.gd")
const STATUS_PREFIX := "user://full-update-"

var token := "%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
var archive := STATUS_PREFIX + token + ".part"
var _status_file := STATUS_PREFIX + token + ".status"
var _process := {}


static func archive_name() -> String:
	match OS.get_name():
		"macOS":
			return "CoastZero-macOS.zip"
		"Windows":
			return "CoastZero-Windows.zip"
		"Linux":
			return "CoastZero-Linux.tar.gz"
	return ""


func prepare(version: String, sha: String, tree: SceneTree) -> String:
	if FileAccess.get_sha256(archive) != sha:
		DirAccess.remove_absolute(archive)
		return "Prüfsumme des Client-Archivs stimmt nicht."
	var helper := Helper.executable_path(STATUS_PREFIX + token + ".tmp")
	if helper.is_empty():
		DirAccess.remove_absolute(archive)
		return "Update-Hilfsprogramm fehlt."
	_process = OS.execute_with_pipe(helper, ["--client-update",
		ProjectSettings.globalize_path(archive), OS.get_executable_path(),
		ProjectSettings.globalize_path(_status_file), token, version], false)
	if _process.is_empty():
		DirAccess.remove_absolute(archive)
		return "Update-Hilfsprogramm konnte nicht gestartet werden."

	var deadline := Time.get_ticks_msec() + 180000
	var message := ""
	while OS.is_process_running(_process.pid) and Time.get_ticks_msec() < deadline:
		if FileAccess.file_exists(_status_file):
			message = FileAccess.get_file_as_string(_status_file)
			if message == "prepared":
				DirAccess.remove_absolute(archive)
				return ""
		await tree.create_timer(0.1).timeout

	if OS.is_process_running(_process.pid):
		OS.kill(_process.pid)
	_process.clear()
	if FileAccess.file_exists(_status_file):
		message = FileAccess.get_file_as_string(_status_file)
		DirAccess.remove_absolute(_status_file)
	DirAccess.remove_absolute(archive)
	return message.trim_prefix("error: ") if message.begins_with("error: ") else "Entpacken fehlgeschlagen."


func request_install() -> bool:
	if _process.is_empty() or not OS.is_process_running(_process.pid):
		return false
	var pipe: FileAccess = _process.stdio
	return pipe.store_8(105) # ASCII i
