extends Node3D
## Blockwolken über der Flughöhe (PLANE_CEILING in server/src/sim/vehicles.rs); ziehen langsam nach Osten. Zwei gleiche Felder hintereinander
## ergeben eine endlose Schleife.

const PERIOD := 1300.0
const DEPTH := 1100.0
const COUNT := 34
const WIND := 2.5


var _material := StandardMaterial3D.new()
## Runde Ballen statt Quader (`look fein`); vor dem Einhängen setzen.
var puffy := false


func shade(by: Color) -> void:
	_material.albedo_color = by


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var parts: Array = []
	for i in COUNT:
		var at := Vector3(rng.randf() * PERIOD, rng.randf_range(168.0, 215.0), (rng.randf() - 0.5) * DEPTH)
		var width := rng.randf_range(24.0, 58.0)
		var depth := width * rng.randf_range(0.45, 0.8)
		# Graue Unterseite, darüber zwei bis vier weiße Ballen
		parts.append([at, Vector3(width, 4.0, depth), Color("cfdbe4")])
		for k in rng.randi_range(2, 4):
			var size := Vector3(width * rng.randf_range(0.35, 0.65), rng.randf_range(6.0, 12.0), depth * rng.randf_range(0.5, 0.85))
			var off := Vector3((width - size.x) * (rng.randf() - 0.5), size.y / 2.0 + 0.5, (depth - size.z) * (rng.randf() - 0.5))
			parts.append([at + off, size, Color("f4f8fb")])
	var material := _material
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.disable_fog = true
	var cube: PrimitiveMesh = BoxMesh.new()
	if puffy:
		cube = SphereMesh.new()
		cube.radius = 0.62
		cube.height = 1.24
		cube.radial_segments = 14
		cube.rings = 6
	cube.material = material
	var field := MultiMesh.new()
	field.transform_format = MultiMesh.TRANSFORM_3D
	field.use_colors = true
	field.mesh = cube
	field.instance_count = parts.size()
	for i in parts.size():
		field.set_instance_transform(i, Transform3D(Basis.from_scale(parts[i][1]), parts[i][0]))
		field.set_instance_color(i, parts[i][2])
	for offset: float in [-PERIOD, 0.0]:
		var layer := MultiMeshInstance3D.new()
		layer.multimesh = field
		layer.position.x = offset
		layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(layer)


func _process(delta: float) -> void:
	position.x = fposmod(position.x + WIND * delta, PERIOD)
