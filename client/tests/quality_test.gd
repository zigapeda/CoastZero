extends SceneTree
## Prüft die Grafikqualität: gilt sofort für Schatten, Kanten und Laub, wird gespeichert und steht in beiden Menüs gleich.
## Aufruf: Godot --headless --path client --script res://tests/quality_test.gd

var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, text: String) -> void:
	print("ok   " if ok else "FAIL ", text)
	_failed = _failed or not ok


func _run() -> void:
	var script: GDScript = load("res://scripts/graphics.gd")
	script.path = "user://qualitaetstest.cfg"
	var file := ProjectSettings.globalize_path(script.path)
	DirAccess.remove_absolute(file)
	var config := ConfigFile.new()
	config.set_value("graphics", "quality", "kaputt")
	config.save(script.path)
	script.restore()
	_check(script.quality == 2, "unbrauchbarer Wert: Hoch")
	var view := LevelView.new()
	root.add_child(view)
	view.build(LevelData.load_map("coast"))
	script.tune()
	var suns := get_nodes_in_group(script.SUN)
	var leaves := get_nodes_in_group(script.LEAVES)
	_check(suns.size() == 1 and leaves.size() > 20, "Sonne und Laub sind angemeldet (%d)" % leaves.size())
	var far: float = leaves[0].visibility_range_end
	var one: Control = script.new()
	var two: Control = script.new()
	root.add_child(one)
	root.add_child(two)
	one._quality.select(0)
	one._quality.item_selected.emit(0)
	_check(not suns[0].shadow_enabled and root.msaa_3d == Viewport.MSAA_DISABLED and leaves[0].visibility_range_end < far * 0.3, "Niedrig gilt sofort")
	_check(two._quality.selected == 0, "das andere Menü zieht mit")
	script.quality = 2
	script.restore()
	_check(script.quality == 0, "nach dem Neustart wieder geladen")
	script.quality = 2
	script.tune()
	_check(suns[0].shadow_enabled and is_equal_approx(leaves[0].visibility_range_end, far), "Hoch sieht aus wie vorher")
	var wood: Mesh = load("res://scripts/kulisse.gd").mesh("baum_0", "Holz")
	_check(wood.get_surface_count() > 0, "Stamm ist da")
	DirAccess.remove_absolute(file)
	print("RESULT ", "FAIL" if _failed else "ok")
	quit(1 if _failed else 0)
