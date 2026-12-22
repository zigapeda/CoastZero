extends Node

const Store = preload("res://scripts/update_store.gd")


func _ready() -> void:
	# Erst nach Einbinden des Pakets die Spielskripte laden.
	var installed := str(ProjectSettings.get_setting(Store.VERSION))
	if not OS.has_feature("editor") and DisplayServer.get_name() != "headless" and not OS.get_cmdline_user_args().has("--no-update"):
		Store.mount()
	add_child(load("res://menu.tscn").instantiate())
	await get_tree().process_frame
	_confirm_start(installed)


func _confirm_start(installed: String) -> void:
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--update-ready="):
			continue
		var fields := arg.trim_prefix("--update-ready=").split(":")
		if fields.size() != 2 or fields[1] != installed:
			return
		var id := fields[0].split("-")
		if id.size() != 2 or not id[0].is_valid_int() or not id[1].is_valid_int():
			return
		var path := "user://full-update-" + fields[0] + ".status"
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file != null:
			file.store_string("started")
		return
