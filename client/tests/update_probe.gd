extends SceneTree

const Updates = preload("res://scripts/updates.gd")


func _initialize() -> void:
	var root_path := ProjectSettings.globalize_path("res://../build/").simplify_path() + "/"
	var index := root_path + "test-update-" + str(OS.get_process_id())
	var source := root_path + Updates.pack_name()
	var temp := index + ".part"
	var version := "999999999.0.0"
	ProjectSettings.set_setting(Updates.VERSION, "1.2.9")
	var ok := Updates.newer("1.2.10", "1.2.9") and not Updates.newer("1.2.9", "1.2.10")
	ok = ok and not Updates.valid("../1.2") and not Updates.valid("1.2.3-beta")
	ok = ok and DirAccess.copy_absolute(source, temp) == OK
	ok = ok and not Updates.stage(temp, version, "0".repeat(64), index)
	ok = ok and Updates.stage(temp, version, FileAccess.get_sha256(source), index)
	ok = ok and Updates.mount(index) and not Updates.mount(index)
	ok = ok and ProjectSettings.get_setting(Updates.VERSION) == version
	ok = ok and load("res://menu.tscn") != null
	DirAccess.remove_absolute(index)
	DirAccess.remove_absolute(index + "." + version + ".pck")
	print("Update test: ", ok)
	quit(0 if ok else 1)
