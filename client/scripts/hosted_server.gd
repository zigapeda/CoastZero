extends RefCounted

const OPTIONS := {"bots_per_player": "--bots-per-player", "sides": "--sides", "difficulty": "--difficulty", "tickets": "--tickets", "bot_tickets": "--bot-tickets",
	"attack": "--time-attack", "defend": "--time-defend", "battle": "--time-battle"}

var _process := {}
var _ready_file := ""


## settings wie `HostMenu.settings()`; was fehlt, bleibt beim Standard des Servers.
func start(rotation: String, settings: Dictionary, port: int, password: String, admin_password: String) -> String:
	var instance := "user://host-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var executable := executable_path(instance + ".tmp")
	if executable.is_empty():
		return "Serverdatei fehlt oder konnte nicht vorbereitet werden."
	_ready_file = instance + ".ready"

	# Über die Umgebung, damit die Passwörter nicht in der Prozessliste stehen.
	OS.set_environment("COASTZERO_PASSWORD", password)
	OS.set_environment("COASTZERO_ADMIN_PASSWORD", admin_password)
	var args := ["--map", rotation, "--port", str(port), "--hosted-ready", ProjectSettings.globalize_path(_ready_file),
			"--bug-reports", ProjectSettings.globalize_path("user://bugreports")]
	for key: String in OPTIONS:
		if settings.has(key):
			args.append_array([OPTIONS[key], str(settings[key])])
	_process = OS.execute_with_pipe(executable, args, false)
	OS.unset_environment("COASTZERO_PASSWORD")
	OS.unset_environment("COASTZERO_ADMIN_PASSWORD")
	if _process.is_empty():
		stop()
		return "Serverprozess konnte nicht gestartet werden."
	return ""


func running() -> bool:
	return not _process.is_empty() and OS.is_process_running(_process.pid)


func is_ready() -> bool:
	return FileAccess.file_exists(_ready_file) and FileAccess.get_file_as_string(_ready_file) == "ready"


func stop() -> void:
	if running():
		OS.kill(_process.pid)
	_process.clear()
	if not _ready_file.is_empty():
		DirAccess.remove_absolute(_ready_file)
		_ready_file = ""


static func executable_path(temp: String) -> String:
	var path := _executable()
	return _unpack(path, temp) if path.begins_with("res://") else path


static func _binary_name() -> String:
	return "coastzero-server.exe" if OS.get_name() == "Windows" else "coastzero-server"


static func _unpack(packed: String, temp: String) -> String:
	# Immer derselbe Pfad: Die Windows-Firewall merkt sich Freigaben pro Pfad, auch über Updates hinweg.
	var digest := FileAccess.get_sha256(packed)
	if digest.is_empty():
		return ""
	var windows := OS.get_name() == "Windows"
	var path := "user://" + _binary_name()
	if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != digest:
		var file := FileAccess.open(temp, FileAccess.WRITE)
		if file == null:
			return ""
		var written := file.store_buffer(FileAccess.get_file_as_bytes(packed))
		file.close()
		var result := DirAccess.rename_absolute(temp, path) if written else FAILED
		if result != OK:
			DirAccess.remove_absolute(temp)
			if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != digest:
				return ""
		_remove_versioned()
	if not windows and FileAccess.set_unix_permissions(
			path, FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER | FileAccess.UNIX_EXECUTE_OWNER) != OK:
		return ""
	return ProjectSettings.globalize_path(path)


## Räumt Serverdateien älterer Clients weg, die die Prüfsumme im Namen trugen.
static func _remove_versioned() -> void:
	for name in DirAccess.get_files_at("user://"):
		if name.begins_with("coastzero-server-"):
			DirAccess.remove_absolute("user://" + name)


static func _executable() -> String:
	var platform := OS.get_name().to_lower()
	var packed := "res://host_bins/%s.bin" % platform
	if FileAccess.file_exists(packed):
		return packed
	if OS.has_feature("editor"):
		var name := _binary_name()
		for dir in ["../server/target/release", "../server/target/debug", "../build/server"]:
			var candidate := ProjectSettings.globalize_path("res://%s/%s" % [dir, name]).simplify_path()
			if FileAccess.file_exists(candidate):
				return candidate
	return ""
