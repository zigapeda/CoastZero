extends SceneTree
## Prüft Titelmusik, Ausblenden, Fortsetzen und Lautstärke mit eigener Einstellungsdatei.
## Aufruf: Godot --headless --path client --script res://tests/music_test.gd

var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, text: String) -> void:
	if not ok:
		_failed = true
		print("FAIL ", text)


func _run() -> void:
	var script: GDScript = load("res://scripts/music.gd")
	script.path = "user://musiktest.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(script.path))
	var music: HSlider = script.new()
	root.add_child(music)
	var player: AudioStreamPlayer = music.player
	_check(music.value == 0.5 and not player.playing, "startet leise und erst auf Zuruf")
	_check(player.stream.loop and player.stream.get_length() > 60.0, "Stück läuft in Dauerschleife")
	music.play()
	await create_timer(0.6).timeout
	var at := player.get_playback_position()
	_check(player.playing and at > 0.2, "spielt im Menü (%.2f s)" % at)
	music.fade_out()
	await create_timer(1.6).timeout
	_check(player.stream_paused, "im Spiel pausiert")
	var paused := player.get_playback_position()
	music.value = 0.8
	_check(player.stream_paused, "Regler startet die Musik nicht im Spiel")
	music.play()
	await create_timer(0.4).timeout
	_check(not player.stream_paused and player.get_playback_position() > paused, "läuft nach dem Spiel weiter")
	_check(absf(player.volume_db - linear_to_db(0.64)) < 0.01, "Regler ändert die Lautstärke")
	music.value = 0.0
	_check(player.stream_paused, "ganz links ist die Musik aus")
	var again: HSlider = script.new()
	root.add_child(again)
	again.play()
	_check(again.value == 0.0 and not again.player.playing, "Einstellung bleibt gespeichert")
	again.value = 0.5
	_check(again.player.playing and not again.player.stream_paused, "lässt sich wieder einschalten")
	# Erst anhalten und freigeben, sonst meldet Godot beim Beenden belegte Ressourcen.
	for m: HSlider in [music, again]:
		m.player.stop()
		m.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(script.path))
	await create_timer(0.2).timeout
	if not _failed:
		print("ok   Titelmusik")
	quit(1 if _failed else 0)
