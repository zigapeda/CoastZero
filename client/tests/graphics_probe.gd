extends Node
## Prüft Fenster, Vollbild, Auflösung und Speichern. Braucht einen Bildschirm.
## Aufruf: ... -- --graphics-test=ORDNER   (eigene Einstellungsdatei, die echte bleibt unberührt)

const Graphics = preload("res://scripts/graphics.gd")
var out := ""
var failed := 0


func _check(ok: bool, text: String) -> void:
	print("CHECK %s [grafik] %s" % ["ok  " if ok else "FAIL", text])
	failed += int(not ok)


func _settle() -> void:
	await get_tree().create_timer(0.8).timeout


func _shot(file: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(file + ".png"))


func _key(code: Key, alt := false) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.alt_pressed = alt
		e.pressed = down
		Input.parse_input_event(e)
	await _settle()


func _ready() -> void:
	var w := get_window()
	var screen := DisplayServer.screen_get_size(w.current_screen)
	await _settle()
	Graphics.change(false, Vector2i(1600, 900))
	await _settle()
	_check(w.mode == Window.MODE_WINDOWED and w.size == Vector2i(1600, 900), "Fenster 1600 × 900 (%s)" % w.size)
	await _shot("menue_fenster")
	await _key(KEY_F11)
	_check(w.mode == Window.MODE_FULLSCREEN and w.size == screen, "F11 schaltet auf Vollbild (%s)" % w.size)
	_check(absf(w.scaling_3d_scale - minf(1600.0 / screen.x, 900.0 / screen.y)) < 0.001, "3D-Ansicht rechnet in 1600 × 900 (%.3f)" % w.scaling_3d_scale)
	await _shot("menue_vollbild")
	Graphics.change(true, screen)
	await _settle()
	_check(w.scaling_3d_scale == 1.0, "volle Auflösung im Vollbild")
	Graphics.fullscreen = false
	Graphics.resolution = Vector2i(1280, 720)
	Graphics.restore()
	await _settle()
	_check(Graphics.fullscreen and Graphics.resolution == screen, "Einstellungen werden gespeichert und geladen")
	await _key(KEY_ENTER, true)
	_check(w.mode == Window.MODE_WINDOWED and w.scaling_3d_scale == 1.0, "Alt+Enter schaltet zurück ins Fenster")
	Graphics.change(false, Vector2i(1280, 720))
	await _settle()
	_check(w.size == Vector2i(1280, 720), "zurück auf 1280 × 720 (%s)" % w.size)
	var hud := Hud.new()
	get_parent().add_child(hud)
	hud._canvas.visible = false
	(get_parent().get("_menu") as CanvasLayer).visible = false
	hud._menu.visible = true
	await _settle()
	await _shot("esc_menue")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Graphics.path))
	print("RESULT %s [grafik] fehler=%d" % ["pass" if failed == 0 else "FAIL", failed])
	get_tree().quit(int(failed > 0))
