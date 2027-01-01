extends Node3D
## Geriggte Figur (models/figuren, Mixamo-Knochen). Die Modelle bringen keine Animationen mit:
## Arme und Beine werden aus Zielpunkten berechnet. Finger bleiben in Ruhestellung.

## Modell ist 1 m hoch; so passt es zur Trefferbox im Server.
const SIZE := 1.85
const CROUCH_DROP := 0.5
const STRIDE := 0.3
const LIFT := 0.14
## Abstand vom Handgelenk zur Handfläche.
const PALM := 0.1
## Beim Schwimmen kippt der Rumpf um diesen Punkt: Kopf und Trefferzone bleiben beisammen.
const NECK := Vector3(0, 1.5, 0)
enum Mode { FOOT, SWIM, CHUTE, PRONE, SIT, LEDGE, FALL }
## Im Liegen: Nacken knapp über dem Boden, die Waffe vor dem Gesicht.
const PRONE_NECK := Vector3(0, 0.44, -0.1)
const PRONE_TILT := 1.28
const PRONE_WEAPON := Vector3(0.0, -0.76, -0.2)

const RECOLOR := "
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 cloth : source_color = vec3(1.0);
uniform float amount = 0.0;
uniform float gain = 2.2;
void fragment() {
	vec3 c = texture(albedo, UV).rgb;
	// Haut ist deutlich röter als grün und behält ihre Farbe, Grau und Schwarz ebenso. Kräftiges Grün (Sanitätskreuz) auch.
	float green = smoothstep(0.0, 0.03, c.g - c.b) * (1.0 - smoothstep(0.02, 0.1, c.r - c.g)) * (1.0 - smoothstep(0.1, 0.16, c.g - c.r));
	float light = dot(c, vec3(0.25, 0.65, 0.1));
	ALBEDO = mix(c, cloth * min(light * gain, 1.0), green * amount);
	ROUGHNESS = 1.0;
}"

static var _materials := {}

## Trägt Rumpf, Ausrüstung und Waffe; senkt sich beim Hinknien, die Füße bleiben stehen.
var upper := Node3D.new()
var _head := -1
var _skeleton: Skeleton3D
var _phase := 0.0
var _gait := 0.0
var _crouch := 0.0
## Laufrichtung als Winkel, 0 = vorwärts.
var _heading := 0.0
var _legs: Array = []
var _arms: Array = []
var _mode := Mode.FOOT
## Auf der Türkante: wohin die Beine zeigen, vom Blick des Oberkörpers aus.
var legs_turn := 0.0
var _legs_turned := 0.0
## 0 = tritt aufrecht Wasser, 1 = schwimmt flach
var _lie := 0.0
var _posed := false
## Hängt an `upper`; im Liegen zeigt sie weiter nach vorn.
var weapon: Node3D
var _hands: Array = []


## `cloth` färbt die Uniform um; ohne Angabe bleibt sie wie im Modell.
func build(figure: PackedScene, cloth: Variant = null, gain := 2.2) -> void:
	name = "Body"
	add_child(upper)
	var model: Node3D = figure.instantiate()
	model.scale = Vector3.ONE * SIZE
	model.rotation.y = PI
	upper.add_child(model)
	_skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	var mesh: MeshInstance3D = _skeleton.find_children("*", "MeshInstance3D", true, false)[0]
	mesh.material_override = _material(mesh, cloth, gain)
	_head = _bone("Head")
	for side: String in ["Left", "Right"]:
		_legs.append(_chain([side + "UpLeg", side + "Leg", side + "Foot"]))
		_arms.append(_chain([side + "Arm", side + "ForeArm", side + "Hand"]))


static func _material(mesh: MeshInstance3D, cloth: Variant, gain: float) -> ShaderMaterial:
	var albedo := (mesh.mesh.surface_get_material(0) as BaseMaterial3D).albedo_texture
	var key := [albedo, cloth, gain]
	if not _materials.has(key):
		var m := ShaderMaterial.new()
		m.shader = Shader.new() if _materials.is_empty() else (_materials.values()[0] as ShaderMaterial).shader
		if _materials.is_empty():
			m.shader.code = RECOLOR
		m.set_shader_parameter("albedo", albedo)
		if cloth != null:
			m.set_shader_parameter("cloth", cloth)
			m.set_shader_parameter("gain", gain)
			m.set_shader_parameter("amount", 1.0)
		_materials[key] = m
	return _materials[key]


static var _arm_meshes := {}


## Ein Arm der Figur für die eigene Sicht, gestreckt nach vorn (-z), Handfläche unten, Ursprung in der Schulter.
## `side`: -1 links, 1 rechts. Die Figuren stehen in Ruhe mit waagerecht ausgestreckten Armen.
static func arm(figure: PackedScene, side: float, cloth: Color, gain := 2.2) -> Node3D:
	var model: Node3D = figure.instantiate()
	var source: MeshInstance3D = model.find_children("*", "MeshInstance3D", true, false)[0]
	var skeleton: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	var bones: Array[int] = []
	var shoulder := Vector3.ZERO
	for i in source.skin.get_bind_count():
		var bone := source.skin.get_bind_bone(i)
		var bone_name := String(source.skin.get_bind_name(i)) if bone < 0 else skeleton.get_bone_name(bone)
		for part: String in ["Arm", "ForeArm", "Hand"]:
			if bone_name.substr(10) == ("Left" if side < 0.0 else "Right") + part:
				bones.append(i)
				if part == "Arm":
					shoulder = source.skin.get_bind_pose(i).affine_inverse().origin
	var key := [figure, side]
	if not _arm_meshes.has(key):
		_arm_meshes[key] = _cut(source.mesh, bones)
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = _arm_meshes[key]
	mi.material_override = _material(source, cloth, gain)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.basis = Basis(Vector3.UP, -side * PI / 2.0) * Basis.from_scale(Vector3.ONE * SIZE)
	mi.position = -(mi.basis * shoulder)
	root.add_child(mi)
	model.free()
	return root


## Nur die Dreiecke, die überwiegend an diesen Knochen hängen.
static func _cut(mesh: Mesh, bones: Array[int]) -> ArrayMesh:
	var from := mesh.surface_get_arrays(0)
	var ids: PackedInt32Array = from[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = from[Mesh.ARRAY_WEIGHTS]
	var count: int = from[Mesh.ARRAY_VERTEX].size()
	var each := ids.size() / count
	var inside := PackedByteArray()
	inside.resize(count)
	for v in count:
		var sum := 0.0
		for k in range(v * each, (v + 1) * each):
			if ids[k] in bones:
				sum += weights[k]
		inside[v] = int(sum > 0.5)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var index: PackedInt32Array = from[Mesh.ARRAY_INDEX]
	for i in range(0, index.size(), 3):
		if inside[index[i]] and inside[index[i + 1]] and inside[index[i + 2]]:
			for v: int in [index[i], index[i + 1], index[i + 2]]:
				tool.set_normal(from[Mesh.ARRAY_NORMAL][v])
				tool.set_uv(from[Mesh.ARRAY_TEX_UV][v])
				tool.add_vertex(from[Mesh.ARRAY_VERTEX][v])
	tool.index()
	return tool.commit()


## Godot ersetzt den Doppelpunkt im Knochennamen beim Import.
func _bone(bone: String) -> int:
	var id := _skeleton.find_bone("mixamorig_" + bone)
	return id if id >= 0 else _skeleton.find_bone("mixamorig:" + bone)


## Knochen und Ruhelage einer Kette aus Ober-, Unterglied und Ende.
func _chain(names: Array) -> Dictionary:
	var ids := names.map(_bone)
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
	_grasp(_arms[1], _hands[0], Vector3(0.5, -1.0, 0.25))
	_grasp(_arms[0], _hands[1], Vector3(-0.5, -1.0, 0.0))


func _grasp(chain: Dictionary, at: Vector3, elbow: Vector3) -> void:
	var shoulder: Vector3 = (chain.parent * chain.rest[0]).origin
	var palm := _to_model(at)
	_reach(chain, palm - (palm - shoulder).normalized() * PALM / SIZE, _to_model(elbow), false)


## Je Bild: `velocity` in Figurkoordinaten (vorn = -z).
func animate(delta: float, velocity: Vector3, crouching: bool, mode := Mode.FOOT) -> void:
	velocity.y = 0.0
	var speed := velocity.length()
	if mode == Mode.PRONE or (_mode == Mode.PRONE and mode == Mode.FOOT and _lie > 0.0):
		_crawl(delta, velocity, speed, mode == Mode.PRONE)
		return
	if mode != _mode:
		if _mode == Mode.PRONE and mode in [Mode.SIT, Mode.LEDGE]:
			# Aus dem Liegen eingestiegen: Waffe, Hände und Kopf wieder aufrichten.
			_lie = 0.0
			_crawl(0.0, Vector3.ZERO, 0.0, false)
		if _mode == Mode.FALL:
			upper.transform = Transform3D.IDENTITY
			_look_ahead(0.0)
		_mode = mode
		_posed = false
	if mode == Mode.SWIM:
		_swim(delta, velocity, speed)
		return
	if mode == Mode.CHUTE:
		_hang(delta)
		return
	if mode == Mode.FALL:
		_dive(delta)
		return
	if mode == Mode.SIT:
		_sit()
		return
	if mode == Mode.LEDGE:
		_dangle()
		return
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


## Hinlegen, kriechen und wieder aufstehen.
func _crawl(delta: float, velocity: Vector3, speed: float, down: bool) -> void:
	_mode = Mode.PRONE
	_posed = false
	_crouch = 0.0
	_gait = 0.0
	_lie = move_toward(_lie, 1.0 if down else 0.0, delta * 3.0)
	var lie := smoothstep(0.0, 1.0, _lie)
	var moving := clampf(speed / 0.6, 0.0, 1.0) * lie
	_phase = fmod(_phase + delta * minf(speed, 2.0) * 4.5, TAU)
	var tilt := Basis(Vector3.UP, sin(_phase) * 0.07 * moving) * Basis(Vector3.RIGHT, -PRONE_TILT * lie)
	upper.transform = Transform3D(tilt, NECK.lerp(PRONE_NECK, lie) - tilt * NECK)
	_look_ahead(1.15 * lie)
	# Waffe und Hände bleiben waagerecht nach vorn gerichtet, egal wie der Rumpf liegt.
	var hold_at := upper.transform.affine_inverse() * Transform3D(Basis.IDENTITY, PRONE_WEAPON * lie)
	if weapon != null:
		weapon.transform = hold_at
	if not _hands.is_empty():
		_grasp(_arms[1], hold_at * (_hands[0] as Vector3), Vector3(0.5, -1.0, 0.25).lerp(Vector3(1.0, -0.4, -0.3), lie))
		_grasp(_arms[0], hold_at * (_hands[1] as Vector3), Vector3(-0.5, -1.0, 0.0).lerp(Vector3(-1.0, -0.4, -0.3), lie))
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		# Abwechselnd ein Knie seitlich anziehen.
		var pull := maxf(0.0, sin(_phase + i * PI)) * moving
		var foot := Vector3(side * (0.1 + 0.12 * pull), 0.03 + 0.32 * pull, 0.0) * lie
		_reach(_legs[i], (_legs[i].end as Transform3D).origin + _to_model(foot), _to_model(Vector3(side * lie, 0, -1.0 + 0.8 * lie)), false)


## Bewegungsablauf beim Brustschwimmen: [Anteil am Zug, Punkt] für die rechte Seite.
## Flach im Wasser zeigt "oben" (y) der Figur nach vorn und -z nach unten.
const ARM_PULL := [[0.0, Vector3(0.08, 1.95, -0.12)], [0.3, Vector3(0.62, 1.6, -0.2)], [0.48, Vector3(0.5, 1.15, -0.32)],
	[0.62, Vector3(0.1, 1.2, -0.32)], [0.85, Vector3(0.08, 1.95, -0.12)], [1.0, Vector3(0.08, 1.95, -0.12)]]
## Fuß gegenüber der gestreckten Lage: anziehen, nach außen treten, schließen.
const LEG_KICK := [[0.0, Vector3(0.0, 0.02, 0.0)], [0.4, Vector3(0.0, 0.02, 0.0)], [0.66, Vector3(0.14, 0.42, 0.05)],
	[0.78, Vector3(0.42, 0.24, 0.0)], [0.92, Vector3(0.0, 0.02, 0.0)], [1.0, Vector3(0.0, 0.02, 0.0)]]


static func along(path: Array, t: float) -> Vector3:
	for k in range(1, path.size()):
		if t <= path[k][0]:
			return (path[k - 1][1] as Vector3).lerp(path[k][1], smoothstep(path[k - 1][0], path[k][0], t))
	return path[-1][1]


## Brustschwimmen in Bewegungsrichtung, im Stand Wassertreten.
func _swim(delta: float, velocity: Vector3, speed: float) -> void:
	_lie = move_toward(_lie, 1.0 if speed > 0.4 else 0.0, delta * 2.5)
	if speed > 0.4:
		_heading = wrapf(lerp_angle(_heading, atan2(-velocity.x, -velocity.z), minf(1.0, delta * 8.0)), -PI, PI)
	_phase = fmod(_phase + delta * lerpf(2.5, 3.0 + minf(speed, 5.0) * 0.8, _lie), TAU)
	var t := _phase / TAU
	# Beim Armzug hebt sich der Oberkörper.
	var rise := smoothstep(0.2, 0.55, t) * (1.0 - smoothstep(0.6, 0.85, t))
	var tilt := Basis(Vector3.UP, _heading * _lie) * Basis(Vector3.RIGHT, -lerpf(0.12, 1.32 - 0.2 * rise, _lie))
	var bob := lerpf(sin(_phase * 2.0) * 0.03, 0.1 * rise - 0.14, _lie)
	upper.transform = Transform3D(tilt, NECK + Vector3(0, bob, 0) - tilt * NECK)
	_look_ahead(0.95 * _lie)
	for i in 2:
		var side := Vector3(-1.0 if i == 0 else 1.0, 1, 1)
		var tread := Vector3(0.45 + 0.15 * sin(_phase), 1.05, -0.35)
		_grasp(_arms[i], tread.lerp(along(ARM_PULL, t), _lie) * side, Vector3(1.0, -0.3, 0.5) * side)
		var paddle := Vector3(0.05, 0.1, sin(_phase + i * PI) * 0.2)
		var foot := paddle.lerp(along(LEG_KICK, t), _lie) * side
		_reach(_legs[i], (_legs[i].end as Transform3D).origin + _to_model(foot), _to_model(Vector3(1.2 * _lie, 0, -1) * side), false)


## Kopf in den Nacken, damit das Gesicht über Wasser nach vorn blickt.
func _look_ahead(angle: float) -> void:
	var rest := _skeleton.get_bone_global_rest(_head)
	var neck := _skeleton.get_bone_global_rest(_skeleton.get_bone_parent(_head)).basis
	_set_rotation(_head, neck, Basis(Vector3.RIGHT, -angle) * rest.basis)


## Auf Bank oder Sitz: Hüfte tief, Füße vorn am Boden. So niedrig wie die Trefferbox im Server.
func _sit() -> void:
	if _posed:
		return
	_posed = true
	upper.transform = Transform3D(Basis.IDENTITY, Vector3(0, -CROUCH_DROP, 0))
	for i in 2:
		_reach(_legs[i], (_legs[i].end as Transform3D).origin + _to_model(Vector3(0, CROUCH_DROP, -0.4)), Vector3(0, 0.3, 1), true)


## Auf der Türkante des Hubschraubers: Oberschenkel nach vorn, Unterschenkel hängen hinaus.
func _dangle() -> void:
	if _posed and absf(angle_difference(legs_turn, _legs_turned)) < 0.01:
		return
	_posed = true
	_legs_turned = legs_turn
	upper.transform = Transform3D(Basis.IDENTITY, Vector3(0, -CROUCH_DROP, 0))
	var turn := Basis(Vector3.UP, legs_turn)
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var foot := turn * Vector3(0.13 * side, -0.09 + 0.05 * i, -0.52 - 0.06 * i) - Vector3(0, -CROUCH_DROP, 0)
		_reach(_legs[i], _to_model(foot), _to_model(turn * Vector3(0.12 * side, 0.9, -1.0)), false)


## Freier Fall vor dem Öffnen des Schirms: bäuchlings, Kopf voraus, die Beine gespreizt und angewinkelt.
func _dive(delta: float) -> void:
	_phase = fmod(_phase + delta * 7.0, TAU)
	var tilt := Basis(Vector3.BACK, sin(_phase) * 0.05) * Basis(Vector3.RIGHT, -1.15 + sin(_phase * 2.0) * 0.03)
	upper.transform = Transform3D(tilt, NECK - tilt * NECK)
	_look_ahead(0.8)
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		_reach(_legs[i], (_legs[i].end as Transform3D).origin + _to_model(Vector3(0.28 * side, 0.25 + sin(_phase + i) * 0.03, 0.3)), _to_model(Vector3(0.6 * side, 0, -1)), false)


## Am Fallschirm baumeln die Beine leicht angewinkelt.
func _hang(delta: float) -> void:
	_phase = fmod(_phase + delta * 1.5, TAU)
	upper.position.y = 0.0
	for i in 2:
		var side := 1.0 if i == 0 else -1.0
		_reach(_legs[i], (_legs[i].end as Transform3D).origin + _to_model(Vector3(0, 0.12, side * 0.08 + sin(_phase) * 0.07)), Vector3(0, 0, 1), true)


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
