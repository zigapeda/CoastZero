## Fahrzeuge und Geschütze aus Blender (tools/blender), vorerst nur auf Maps mit `look fein blender`.
## Knoten, Drehpunkte und Mündungen sind dieselben wie bei den Modellen aus dem Spielcode (boat.gd, tank.gd, heli.gd,
## deck_gun.gd, cruiser.gd). Farbe und Textur stehen wie bei Models.bake in Vertexfarbe und UV.x.
extends RefCounted

const M := preload("res://scripts/models.gd")
const Surfaces := preload("res://scripts/surfaces.gd")
const Tank := preload("res://scripts/tank.gd")
const Heli := preload("res://scripts/heli.gd")

const SCENES := {
	0: "res://models/fahrzeuge/boot.glb",
	1: "res://models/fahrzeuge/panzer.glb",
	2: "res://models/fahrzeuge/hubschrauber.glb",
	4: "res://models/fahrzeuge/feldflak.glb",
	5: "res://models/fahrzeuge/kuestengeschuetz.glb",
	6: "res://models/fahrzeuge/zwillingsflak.glb",
	7: "res://models/fahrzeuge/mg.glb",
	8: "res://models/fahrzeuge/kreuzer.glb",
}
const TRACK := "res://models/fahrzeuge/panzer_kette.glb"
const DAVIT := "res://models/fahrzeuge/davit.glb"
const CARRIER := "res://models/fahrzeuge/traeger.glb"

static var _tracks: Array[Mesh] = []


static func has(kind: int) -> bool:
	return SCENES.has(kind)


static func build(kind: int) -> Node3D:
	var root := _scene(SCENES[kind])
	var body := root.get_node("Body") as Node3D
	if kind == 1:
		for side: float in [-1.0, 1.0]:
			var track := MeshInstance3D.new()
			track.name = "TrackL" if side < 0.0 else "TrackR"
			track.mesh = tracks()[0]
			track.set_meta("phases", tracks())
			track.material_override = Surfaces.fine()
			track.position.x = side * Tank.TRACK_X
			body.add_child(track)
		body.scale = Vector3.ONE * Tank.SCALE
	elif kind == 2:
		var glass := body.get_node("Glass/GlassMesh") as MeshInstance3D
		glass.material_override = M.material("pane")
		glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.scale = Vector3.ONE * Heli.SCALE
	elif kind == 8:
		for mount: String in ["Turret", "Turret2", "Flak1", "Flak2"]:  # Knotennamen sind in Blender eindeutig
			body.get_node("%s/%sGun" % [mount, mount]).name = "Gun"
	return root


static func _scene(path: String) -> Node3D:
	var root := (load(path) as PackedScene).instantiate() as Node3D
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		mi.material_override = Surfaces.fine()
	return root


## Davits am Kreuzer wie Cruiser.davit; gebaut für die rechte Seite, links um die Hochachse gedreht.
static func davit(ship: Node3D, at: Vector3, falls: String) -> void:
	var model := _scene(DAVIT)
	for part: String in ["Davits", "Falls"]:
		var node := model.get_node(part) as Node3D
		model.remove_child(node)
		node.owner = null
		node.name = "Davits" + falls if part == "Davits" else falls
		node.position.z = at.z
		node.rotation.y = 0.0 if at.x > 0.0 else PI
		ship.add_child(node)
	model.free()


## Der Träger der Insel (Konzept); Deck, Turm und Geschützplätze stehen in tools/blender/traeger.py wie in der Karte.
static func carrier(flag: String) -> Node3D:
	var root := _scene(CARRIER)
	for cloth: String in ["flag_ours", "flag_theirs"]:
		if cloth != flag:
			root.find_child(cloth, true, false).free()
	return root


## Kette samt Rädern in allen Phasen, ein Netz je Phase für alle Panzer.
static func tracks() -> Array[Mesh]:
	if _tracks.is_empty():
		Tank.measure()
		var model := (load(TRACK) as PackedScene).instantiate()
		for phase in Tank.PHASES:
			_tracks.append((model.find_child("Kette%dMesh" % phase, true, false) as MeshInstance3D).mesh)
		model.free()
	return _tracks
