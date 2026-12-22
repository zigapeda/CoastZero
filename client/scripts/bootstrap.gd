extends Node

const Updates = preload("res://scripts/updates.gd")


func _ready() -> void:
	# Erst nach Einbinden des Pakets die Spielskripte laden.
	if Updates.enabled() and not OS.get_cmdline_user_args().has("--no-update"):
		Updates.mount()
	add_child(load("res://menu.tscn").instantiate())
