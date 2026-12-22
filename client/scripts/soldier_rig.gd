extends Node3D
## Geriggte Figur (models/soldat.glb, Mixamo-Knochen). Das Modell bringt keine Animationen mit:
## Arme und Beine werden aus Zielpunkten berechnet. Finger bleiben in Ruhestellung.

const SCENE := preload("res://models/soldat.glb")
## Modell ist 1 m hoch; so passt es zur Trefferbox im Server.
const SIZE := 1.85
const CROUCH_DROP := 0.5
const STRIDE := 0.3
const LIFT := 0.14
## Abstand vom Handgelenk zur Handfläche.
const PALM := 0.1

const RECOLOR := "
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 cloth : source_color = vec3(1.0);
uniform float amount = 0.0;
void fragment() {
	vec3 c = texture(albedo, UV).rgb;
	// Haut ist deutlich röter als grün und behält ihre Farbe, Grau und Schwarz ebenso.
	float green = smoothstep(0.0, 0.03, c.g - c.b) * (1.0 - smoothstep(0.02, 0.1, c.r - c.g));
	float light = dot(c, vec3(0.25, 0.65, 0.1));
	ALBEDO = mix(c, cloth * light * 3.6, green * amount);
	ROUGHNESS = 1.0;
}"

static var _materials := {}

## Trägt Rumpf, Ausrüstung und Waffe; senkt sich beim Hinknien, die Füße bleiben stehen.
var upper := Node3D.new()
var _skeleton: Skeleton3D
var _phase := 0.0
var _gait := 0.0
var _crouch := 0.0
## Laufrichtung als Winkel, 0 = vorwärts.
var _heading := 0.0
var _legs: Array = []
var _posed := false
var _hands: Array = []


## `cloth` färbt die Uniform um; ohne Angabe bleibt sie wie im Modell.
func build(cloth: Variant = null) -> void:
	name = "Body"
	add_child(upper)
	var model: Node3D = SCENE.instantiate()
	model.scale = Vector3.ONE * SIZE
	model.rotation.y = PI
	upper.add_child(model)
	_skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	var mesh: MeshInstance3D = _skeleton.find_children("*", "MeshInstance3D", true, false)[0]
	mesh.material_override = _material(mesh, cloth)
	for side: String in ["Left", "Right"]:
		_legs.append(_chain([side + "UpLeg", side + "Leg", side + "Foot"]))


static func _material(mesh: MeshInstance3D, cloth: Variant) -> ShaderMaterial:
	if not _materials.has(cloth):
		var m := ShaderMaterial.new()
		m.shader = Shader.new() if _materials.is_empty() else (_materials.values()[0] as ShaderMaterial).shader
		if _materials.is_empty():
			m.shader.code = RECOLOR
		m.set_shader_parameter("albedo", (mesh.mesh.surface_get_material(0) as BaseMaterial3D).albedo_texture)
		if cloth != null:
			m.set_shader_parameter("cloth", cloth)
			m.set_shader_parameter("amount", 1.0)
		_materials[cloth] = m
	return _materials[cloth]


## Knochen und Ruhelage einer Kette aus Ober-, Unterglied und Ende.
func _chain(names: Array) -> Dictionary:
	var ids := names.map(func(n: String) -> int:
		# Godot ersetzt den Doppelpunkt im Knochennamen beim Import.
		var id := _skeleton.find_bone("mixamorig_" + n)
		return id if id >= 0 else _skeleton.find_bone("mixamorig:" + n))
	return {
		"ids": ids,
		"parent": _skeleton.get_bone_global_rest(_skeleton.get_bone_parent(ids[0])),
		"rest": ids.map(func(id: int) -> Transform3D: return _skeleton.get_bone_rest(id)),
		"end": _skeleton.get_bone_global_rest(ids[2]),
	}


## Beide Hände an Punkte in Figurkoordinaten (vorn = -z).
func hold(right: Vector3, left: Vector3) -> void:
	_hands = [right, left]
	if is_inside_tree():
		_ready()


## Knochenposen gelten erst, wenn das Skelett in der Szene ist.
func _ready() -> void:
	animate(0.0, Vector3.ZERO, false)
	if _hands.is_empty():
		return
	for arm: Array in [["Right", _hands[0], Vector3(0.5, -1.0, 0.25)], ["Left", _hands[1], Vector3(-0.5, -1.0, 0.0)]]:
		var chain := _chain([arm[0] + "Arm", arm[0] + "ForeArm", arm[0] + "Hand"])
		var shoulder: Vector3 = (chain.parent * chain.rest[0]).origin
		var palm := _to_model(arm[1])
		_reach(chain, palm - (palm - shoulder).normalized() * PALM / SIZE, _to_model(arm[2]), false)


## Je Bild: `velocity` in Figurkoordinaten (vorn = -z).
func animate(delta: float, velocity: Vector3, crouching: bool) -> void:
	velocity.y = 0.0
	var speed := velocity.length()
	var gait := clampf(speed / 3.0, 0.0, 1.0) if speed > 0.4 else 0.0
	var crouch := 1.0 if crouching else 0.0
	if _posed and gait == 0.0 and _gait == 0.0 and _crouch == crouch:
		return
	_posed = true
	_gait = move_toward(_gait, gait, delta * 6.0)
	_crouch = move_toward(_crouch, crouch, delta * 6.0)
	if speed > 0.4:
		_heading = lerp_angle(_heading, atan2(-velocity.x, -velocity.z), minf(1.0, delta * 12.0))
		_phase = fmod(_phase + delta * minf(speed, 8.0) * 2.2, TAU)
	var drop := CROUCH_DROP * _crouch
	upper.position.y = -drop + absf(sin(_phase)) * 0.03 * _gait
	for i in 2:
		var side := 1.0 if i == 0 else -1.0
		var step := Vector3.FORWARD.rotated(Vector3.UP, _heading) * cos(_phase) * side * STRIDE * _gait
		step.y = maxf(0.0, -sin(_phase) * side) * LIFT * _gait - upper.position.y
		# In der Hocke steht ein Fuß vorn; stünde der andere hinten, läge sein Knie im Boden.
		if i == 0:
			step.z -= 0.25 * _crouch * (1.0 - _gait)
		_reach(_legs[i], (_legs[i].end as Transform3D).origin + _to_model(step), Vector3(0, 0, 1), true)


static func _to_model(v: Vector3) -> Vector3:
	return Vector3(-v.x, v.y, -v.z) / SIZE


## Zwei-Glieder-IK in Skelettkoordinaten; `pole` ist die Richtung von Knie oder Ellbogen.
func _reach(chain: Dictionary, target: Vector3, pole: Vector3, level_end: bool) -> void:
	var parent: Transform3D = chain.parent
	var a: Transform3D = parent * (chain.rest[0] as Transform3D)
	var upper_len: float = chain.rest[1].origin.length()
	var lower_len: float = chain.rest[2].origin.length()
	var way := target - a.origin
	var dist := clampf(way.length(), absf(upper_len - lower_len) + 0.01, upper_len + lower_len - 0.001)
	var dir := way.normalized()
	var bend := (pole - dir * pole.dot(dir)).normalized()
	var along := (upper_len * upper_len + dist * dist - lower_len * lower_len) / (2.0 * dist)
	var joint := a.origin + dir * along + bend * sqrt(maxf(0.0, upper_len * upper_len - along * along))
	a.basis = _aim(a.basis, chain.rest[1].origin, joint - a.origin)
	_set_rotation(chain.ids[0], parent.basis, a.basis)
	var b: Transform3D = a * (chain.rest[1] as Transform3D)
	b.basis = _aim(b.basis, chain.rest[2].origin, a.origin + dir * dist - b.origin)
	_set_rotation(chain.ids[1], a.basis, b.basis)
	if level_end:
		_set_rotation(chain.ids[2], b.basis, chain.end.basis)


static func _aim(basis_now: Basis, child: Vector3, wanted: Vector3) -> Basis:
	return Basis(Quaternion((basis_now * child).normalized(), wanted.normalized())) * basis_now


func _set_rotation(bone: int, parent: Basis, wanted: Basis) -> void:
	_skeleton.set_bone_pose_rotation(bone, (parent.inverse() * wanted).get_rotation_quaternion())
