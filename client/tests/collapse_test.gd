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
	_check(view._falling.size() == house.size() and view._debris.get_child_count() >= house.size(), "alle Teile fallen, Trümmer warten")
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
	await create_timer(0.7).timeout
	_check(view._falling.is_empty(), "Trümmer liegen nach dem Aufschlag")
	await create_timer(3.5).timeout
	_check(view._debris.get_child_count() == 0, "gefallene Teile sind weg")
	print("RESULT ", "pass" if ok else "FAIL")
	quit(0 if ok else 1)
