extends RefCounted
## Mündungen aller sichtbaren Waffen: Knoten, an dem das Rohr hängt, und die Mündung darin.
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.

const Tank := preload("res://scripts/tank.gd")
const Heli := preload("res://scripts/heli.gd")
const Fighter := preload("res://scripts/fighter.gd")

## Rohrmündungen in "Body/Turret/Gun"; Maße wie in Models.vehicle, boat.gd und tank.gd.
const TIPS := {
	0: [Vector3(0, 0.03, -1.36)],
	4: [Vector3(-0.32, 0.05, -3.17), Vector3(0.32, 0.05, -3.17)],
	5: [Vector3(0, 0, -3.77)],
	6: [Vector3(-0.38, 0, -2.8), Vector3(0.38, 0, -2.8)],
	7: [Vector3(0, 0, -1.065)],
	8: [Vector3(-0.5, 0, -5.0), Vector3(0.5, 0, -5.0)],
}
## Bordflak des Kreuzers in "Body/Flak1/Gun" und "Body/Flak2/Gun"
const AA_TIPS := [Vector3(-0.13, 0, -1.95), Vector3(0.13, 0, -1.95)]


## Bordwaffe eines Fahrzeugs als [Knoten, Mündung]; `turn` wechselt bei Zwillingen das Rohr, `from` wählt den Turm des Kreuzers.
static func of_vehicle(car: Node3D, kind: int, heavy: bool, turn: int, from: Vector3, seat := 0) -> Array:
	var body := car.get_node("Body") as Node3D
	match kind:
		1:
			return [body.get_node("Turret/Gun"), Tank.MUZZLE if heavy else Tank.COAX]
		2:
			return [body, Heli.MUZZLE]
		3:
			var side := -1.0 if turn % 2 == 0 else 1.0
			return [body, Vector3(2.1 * side, Fighter.gull_y(2.1), -1.4)]
	if kind == 8 and seat > 0:
		return [body.get_node("Flak%d/Gun" % seat), AA_TIPS[turn % 2]]
	if kind == 9:
		return [body.get_node("Door%d/Gun" % (seat + 1)), TIPS[7][0]]
	var tower := body.get_node("Turret") as Node3D
	if kind == 8:
		var aft := body.get_node("Turret2") as Node3D
		if aft.global_position.distance_to(from) < tower.global_position.distance_to(from):
			tower = aft
		turn = int(tower == aft)  # Je Turm immer dasselbe Rohr, dann passen Mündungsfeuer und Granate zusammen.
	var tips: Array = TIPS[kind]
	return [tower.get_node("Gun"), tips[turn % tips.size()]]


## Waffe in den Händen einer Figur als [Knoten, Mündung].
static func of_soldier(weapon: Node3D, cls: int, slot: int, rocket: bool, kit := 0) -> Array:
	if rocket:
		return [weapon, Models.LAUNCHER_AT + Models.LAUNCHER_TIP * Models.LAUNCHER_SIZE]
	var how := Models.grip(cls, slot)
	return [weapon, how[1] + Models.muzzle_offset(cls, slot, kit) / Models.VIEW_SCALE * how[0]]
