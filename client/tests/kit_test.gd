extends SceneTree
## Prüft Tabelle, Modelle und Speichern der Loadouts. Aufruf: godot --headless --path client --script res://tests/kit_test.gd

const Kit := preload("res://scripts/kit.gd")
var failed := false


func check(ok: bool, text: String) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", text])
	failed = failed or not ok


func _init() -> void:
	run.call_deferred()


func run() -> void:
	var models: GDScript = load("res://scripts/models.gd")
	for cls in 4:
		for place in Kit.PLACES.size() * 2:
			var modern: bool = place >= Kit.PLACES.size()
			place %= Kit.PLACES.size()
			for part: Dictionary in Kit.options(cls, place):
				var holder := Node3D.new()
				root.add_child(holder)
				var gun: Node3D = models.weapon(holder, cls, Vector3.ZERO, false, 0, Kit.with(3 << 12 if modern and place != Kit.MODEL else 0, place, part.number))
				var mount := gun.find_child(Kit.PLACES[place][4], true, false) if place != Kit.MODEL else null
				if place == Kit.MODEL:
					for point in Kit.PLACES.slice(0, Kit.MODEL):
						check(gun.find_child(point[4], true, false) != null, "Klasse %d: %s hat %s" % [cls, part.name, point[4]])
					var end := gun.find_child("Punkt_Muendung", true, false) as Node3D
					check(end.position.distance_to(models.BARREL_ENDS[cls]) < 0.001, "Klasse %d: Lauf von %s endet an der Mündung" % [cls, part.name])
				elif part.model != "" and not modern:
					check((load(Kit.part_path(cls, 0, part)) as PackedScene).can_instantiate() and "historisch" in Kit.part_path(cls, 0, part), "Klasse %d: %s gibt es auch alt" % [cls, part.name])
				if part.model != "" and place != Kit.MODEL:
					check(mount != null and mount.get_child_count() > 0, "Klasse %d: %s steckt am %s" % [cls, part.name, Kit.PLACES[place][3]])
				if place == Kit.MUZZLE and part.number > 0:
					var tip := mount.find_child("Spitze", true, false) as Node3D
					check(tip != null and (tip.global_position * models.VIEW_SCALE).distance_to(holder.global_transform * models.muzzle_offset(cls, 0, Kit.with(3 << 12 if modern else 0, place, part.number))) < 0.01, "Klasse %d: Schuss kommt aus der Spitze von %s" % [cls, part.name])
				holder.free()
	check(Kit.fitting(1, 1 << 3 | 3 << 6 | 2 << 8) == 1 << 3, "Unpassende Teile werden zum Standard")
	check(Kit.effect(0, 0).fov == 0.0 and Kit.effect(1, 0).fov == 16.0 and Kit.effect(3, 0).fov == 34.0, "Zielfernrohre ohne Teile wie bisher")
	Kit.path = "user://kit_test.cfg"
	Kit.saved[2][1] = 1
	Kit.active[2] = 1
	Kit.store()
	Kit.saved[2][1] = 0
	Kit.active[2] = 0
	Kit.restore()
	check(Kit.chosen(2) == 1, "Loadout bleibt gespeichert")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Kit.path))
	print("RESULT ", "fail" if failed else "ok")
	quit(1 if failed else 0)
