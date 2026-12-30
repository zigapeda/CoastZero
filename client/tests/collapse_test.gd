extends SceneTree
## Hauseinsturz: Trümmer erst beim Aufschlag, fallende Teile verschwinden; ein Wiederaufbau mittendrin verwirft alles.
## godot --headless --path client --script res://tests/collapse_test.gd

var ok := true
var level: LevelData
var view: LevelView
var house := PackedInt32Array()


func _init() -> void:
	_run.call_deferred()


func _check(good: bool, what: String) -> void:
	ok = ok and good
	print("%s %s" % ["ok  " if good else "FAIL", what])


func _collapse(roof: int) -> void:
	var masks := {}
	for n in house:
		var k := n + level.trees.size()
		masks[k / 64] = masks.get(k / 64, 0) | (1 << (k % 64))
	for win: int in masks:
		level.set_fallen(win, masks[win])
	view.hold_ruins(house)
	view.refresh_walls(house)
	view.drop_roof(roof)
	for n in house:
		if n != roof:
			view.drop_wall(n)


func _run() -> void:
	level = LevelData.load_map("flusstal")
	view = LevelView.new()
	root.add_child(view)
	view.build(level)
	var roof := -1
	for n in level.walls.size():
		if level.walls[n].frame and level.walls[n].roof == n:
			roof = n
			break
	for n in level.walls.size():
		if level.walls[n].roof == roof:
			house.append(n)
	_collapse(roof)
	var solid := Array(house).filter(func(n: int) -> bool: return not level.walls[n].has("panel"))
	_check(solid.all(func(n: int) -> bool: return view._falling.has(n)) and view._debris.get_child_count() == solid.size(), "alle Teile fallen, Trümmer warten")
	var late := [false]
	view.after(0.3, func() -> void: late[0] = true)
	await create_timer(0.1).timeout
	level.rebuild()
	view.drop_collapses()
	view.refresh_walls(house)
	_check(view._falling.is_empty() and view._debris.get_child_count() == 0, "Wiederaufbau verwirft den Einsturz")
	await create_timer(0.5).timeout
	_check(not late[0], "kein Staub nach dem Wiederaufbau")
	_collapse(roof)
	await create_timer(0.35).timeout
	_check(view._falling.has(roof), "zweiter Einsturz wartet auf den eigenen Aufschlag")
	await create_timer(view._collapse_plan(roof).length).timeout
	_check(view._falling.is_empty(), "Trümmer liegen nach dem Aufschlag")
	await create_timer(3.5).timeout
	_check(view._debris.get_child_count() == 0, "gefallene Teile sind weg")
	# Ein Loch im Dach: Das Stück fällt, danach zeichnet das Dach sich mit Loch; zur neuen Runde ist es heil.
	level.rebuild()
	view.drop_collapses()
	view.refresh_walls(house)
	var c: Dictionary = level.ceilings.filter(func(e: Dictionary) -> bool: return e.roof == roof)[0]
	var hole := PackedInt32Array([c.wall + c.count.x * (c.count.y / 2) + c.count.x / 2])
	var middle: Vector3 = (level.walls[hole[0]].min + level.walls[hole[0]].max) / 2.0
	_check(not level.line_of_sight(middle + Vector3.UP * 5.0, middle - Vector3.UP * 1.5), "heiles Dach verdeckt die Sicht")
	var k := hole[0] + level.trees.size()
	level.set_fallen(k / 64, 1 << (k % 64))
	view.hold_ruins(hole)
	view.refresh_walls(hole)
	_check(view._falling.has(hole[0]) and view._debris.get_child_count() == 1, "Dachstück fällt")
	_check(level.line_of_sight(middle + Vector3.UP * 5.0, middle - Vector3.UP * 1.5), "freie Sicht durch das Loch")
	await create_timer(1.5).timeout
	var broken: Node = view.collapse.broken(roof, "stone", {})
	_check(view._falling.is_empty() and view._debris.get_child_count() == 0 and broken != null, "Dachstück liegt")
	if broken != null:
		broken.free()
	level.rebuild()
	view.drop_collapses()
	view.refresh_walls(hole)
	_check(view.collapse.broken(roof, "stone", {}) == null, "neue Runde, Dach heil")
	print("RESULT ", "pass" if ok else "FAIL")
	quit(0 if ok else 1)
