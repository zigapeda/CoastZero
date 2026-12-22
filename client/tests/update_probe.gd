extends SceneTree

const Store = preload("res://scripts/update_store.gd")
const Menu = preload("res://scripts/update_menu.gd")
const FullUpdate = preload("res://scripts/full_update.gd")


func _initialize() -> void:
	var root_path := ProjectSettings.globalize_path("res://../build/").simplify_path() + "/"
	var index := root_path + "test-update-" + str(OS.get_process_id())
	var source := root_path + Menu.pack_name()
	var temp := index + ".part"
	var version := "999999999.0.0"
	ProjectSettings.set_setting(Store.VERSION, "1.2.9")
	var ok := Store.newer("1.2.10", "1.2.9") and not Store.newer("1.2.9", "1.2.10")
	ok = ok and not Store.valid("../1.2") and not Store.valid("1.2.3-beta")
	ok = ok and DirAccess.copy_absolute(source, temp) == OK
	ok = ok and not Store.stage(temp, version, "0".repeat(64), index)
	ok = ok and Store.stage(temp, version, FileAccess.get_sha256(source), index)
	ok = ok and Store.mount(index) and not Store.mount(index)
	ok = ok and ProjectSettings.get_setting(Store.VERSION) == version
	ok = ok and load("res://menu.tscn") != null
	var full := FullUpdate.new()
	full.archive = index + ".archive"
	if DirAccess.copy_absolute(source, full.archive) == OK:
		var error := await full.prepare(version, "0".repeat(64), self)
		ok = ok and error.begins_with("Prüfsumme") and not FileAccess.file_exists(full.archive)
	else:
		ok = false
	DirAccess.remove_absolute(index)
	DirAccess.remove_absolute(index + "." + version + ".pck")
	print("Update test: ", ok)
	quit(0 if ok else 1)
