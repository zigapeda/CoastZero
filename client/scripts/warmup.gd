## Übersetzt die Shader einer frisch geladenen Map über mehrere Bilder verteilt. Der Grafiktreiber braucht
## je Shader bis zu einer Sekunde; alle im selben Bild hielten das Spiel länger an, als der Server auf ein
## Lebenszeichen wartet (TIMEOUT in server/src/server.rs), und er würfe den Spieler hinaus.
## Solange sieht die Kamera nur die Ebene WARM, auf die jedes Bild ein weiteres Material kommt.
## `visible` bleibt unberührt, denn das schalten Bäume, Häuser und Fahrzeuge selbst.
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.
extends Node

const WARM := 1 << 18
## Muss reichen, damit auch Dinge hinter der Kamera gezeichnet werden.
const MARGIN := 16384.0
## Mehr Bilder dauert es nie, auch wenn laufend Neues auftaucht.
const MOST := 60

signal finished

var _camera: Camera3D
var _mask := 0
var _seen := {}
var _shown: Array = []  # [Knoten, vorheriger Rand]
var _lights: Array = []  # [Licht, vorherige Schattenmaske]
var _frames := 0


## Beginnt mit allem unter `root`, was die Kamera zeigen würde.
func begin(root: Node, camera: Camera3D) -> void:
	_camera = camera
	_mask = camera.cull_mask
	camera.cull_mask = WARM
	process_priority = 1000  # nach allem, was noch Knoten anlegt
	for light: Light3D in root.find_children("*", "Light3D", true, false):
		_lights.append([light, light.shadow_caster_mask])
		light.layers |= WARM
		light.shadow_caster_mask = WARM


func _process(_delta: float) -> void:
	_frames += 1
	if _frames > MOST or not _show_next():
		stop()


## Zeigt den ersten Knoten, dessen Material noch nicht an der Reihe war.
func _show_next() -> bool:
	for node: GeometryInstance3D in get_parent().find_children("*", "GeometryInstance3D", true, false):
		if not node.is_visible_in_tree():
			continue
		var key := _key(node)
		if _seen.has(key):
			continue
		_seen[key] = true
		_shown.append([node, node.extra_cull_margin])
		node.layers |= WARM
		node.extra_cull_margin = MARGIN
		return true
	return false


## Gibt Kamera und Lichter wieder frei.
func stop() -> void:
	for entry: Array in _shown:
		if is_instance_valid(entry[0]):
			entry[0].layers &= ~WARM
			entry[0].extra_cull_margin = entry[1]
	for entry: Array in _lights:
		if is_instance_valid(entry[0]):
			entry[0].layers &= ~WARM
			entry[0].shadow_caster_mask = entry[1]
	_camera.cull_mask = _mask
	set_process(false)
	finished.emit()
	queue_free()


## Was denselben Shader braucht, hat denselben Schlüssel; Farben und Texturen zählen nicht.
static func _key(node: GeometryInstance3D) -> String:
	var mesh: Mesh = null
	if node is MeshInstance3D:
		mesh = node.mesh
	elif node is MultiMeshInstance3D and node.multimesh != null:
		mesh = node.multimesh.mesh
	var key := node.get_class()
	if node is MeshInstance3D and node.skin != null:
		key += " skin"
	if mesh == null:
		return key
	for i in mesh.get_surface_count():
		var material: Material = node.material_override
		if material == null and node is MeshInstance3D:
			material = node.get_active_material(i)
		if material == null:
			material = mesh.surface_get_material(i)
		if material is ShaderMaterial:
			key += " %d" % material.shader.get_rid().get_id()
		elif material is BaseMaterial3D:
			key += " %d.%d.%d.%d.%d.%s.%s.%s" % [material.transparency, material.shading_mode, material.cull_mode, material.blend_mode,
				material.billboard_mode, material.vertex_color_use_as_albedo, material.emission_enabled, material.no_depth_test]
	return key
