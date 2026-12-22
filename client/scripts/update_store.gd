extends RefCounted

const INDEX := "user://update-4.8.cfg"
const VERSION := "application/config/version"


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



static func stage(temp: String, version: String, sha: String, index := INDEX) -> bool:
	if not valid(version) or sha.length() != 64 or FileAccess.get_sha256(temp) != sha:
		return false
	var cfg := ConfigFile.new()
	cfg.set_value("update", "version", version)
	cfg.set_value("update", "sha256", sha)
	if DirAccess.rename_absolute(temp, index + "." + version + ".pck") != OK:
		return false
	return cfg.save(temp) == OK and DirAccess.rename_absolute(temp, index) == OK
