class_name LevelView
extends Node3D
## Sichtbares Level: Gelände, Wasser, Quader, Flaggen, Himmel.

const BOX_COLORS := ["concrete", "wood", "plaster", "sandbag", "boulder"]

var level: LevelData
var flags: Array[Dictionary] = []


func build(data: LevelData) -> void:
	level = data
	_environment()
	var scenery := Node3D.new()
	add_child(scenery)
	_terrain()
	_blocks(scenery)
	# Hunderte unbewegte Quader werden zu einem Mesh.
	Models.bake(scenery)
	for o in level.objectives:
		var x: float = o.x
		var z: float = o.z
		var radius: float = o.radius
		flags.append(Models.flag(self, Vector3(x, level.height(z), z), radius))


func _environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("a9c3d4")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("9fb0bd")
	env.ambient_light_energy = 0.42
	env.fog_enabled = true
	env.fog_light_color = Color("a9c3d4")
	env.fog_density = 0.0028
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.85, 0.65, 0)
	sun.light_energy = 0.62
	sun.shadow_enabled = true
	# Eine Schattenkarte genügt und kostet einen Bruchteil der vier Kaskaden.
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 60.0
	add_child(sun)


## Geländestreifen zwischen zwei z-Werten in einer Farbe.
func _strip(z0: float, z1: float, color: String) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x0 := level.xmin - 60.0
	var x1 := level.xmax + 60.0
	var a := Vector3(x0, level.height(z0), z0)
	var b := Vector3(x1, level.height(z0), z0)
	var c := Vector3(x1, level.height(z1), z1)
	var d := Vector3(x0, level.height(z1), z1)
	var normal := Vector3(0, z1 - z0, -(level.height(z1) - level.height(z0))).normalized()
	for v: Vector3 in [a, b, c, a, c, d]:
		st.set_normal(normal)
		st.add_vertex(v)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = Models.material(color)
	add_child(mi)


func _terrain() -> void:
	var cuts: Array[float] = [level.zmin - 60.0]
	for p in level.heights:
		if p.x > cuts[-1]:
			cuts.append(p.x)
	for extra: float in [-100.0, 18.0, level.zmax + 60.0]:
		if not cuts.has(extra):
			cuts.append(extra)
	cuts.sort()
	for i in range(cuts.size() - 1):
		var mid := (cuts[i] + cuts[i + 1]) / 2.0
		var color := "sand"
		if mid < -100.0:
			color = "rock"
		elif mid < 18.0:
			color = "grass"
		_strip(cuts[i], cuts[i + 1], color)
	var water := PlaneMesh.new()
	water.size = Vector2(level.xmax - level.xmin + 400.0, 300.0)
	water.material = Models.material("water")
	var sea := MeshInstance3D.new()
	sea.mesh = water
	sea.position = Vector3(0, 0, level.waterline + 150.0)
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sea)
	for s in level.strips:
		var x0: float = s.x1
		var x1: float = s.x2
		var z: float = s.z
		var width: float = s.width
		Models.box(self, Vector3(x1 - x0, 0.1, width), Vector3((x0 + x1) / 2.0, level.height(z), z), "asphalt")
		for i in 8:
			Models.box(self, Vector3(3.0, 0.12, 0.3), Vector3(x0 + 4.0 + i * 9.0, level.height(z) + 0.01, z), "white")
	# Kartenrand als Pfosten
	for i in 25:
		var z := lerpf(level.zmin, level.waterline, i / 24.0)
		for x: float in [level.xmin, level.xmax]:
			Models.box(self, Vector3(0.3, 2.0, 0.3), Vector3(x, level.height(z) + 1.0, z), "roof")


func _blocks(scenery: Node3D) -> void:
	for i in level.blocks.size():
		var b: Dictionary = level.blocks[i]
		var lo: Vector3 = b.min
		var hi: Vector3 = b.max
		var size := hi - lo
		var center := (lo + hi) / 2.0
		var mat: int = b.material
		Models.box(scenery, size, center, BOX_COLORS[mat])
		if mat == 2:  # Haus: Dach und Fensterreihe
			Models.box(scenery, Vector3(size.x + 0.7, 0.5, size.z + 0.7), Vector3(center.x, hi.y + 0.25, center.z), "roof")
			Models.box(scenery, Vector3(size.x * 0.6, 0.35, size.z * 0.6), Vector3(center.x, hi.y + 0.65, center.z), "roof")
			var win_y := level.height(center.z) + 2.0
			for dx: float in [-0.25, 0.25]:
				for face: float in [-1.0, 1.0]:
					Models.box(scenery, Vector3(1.0, 1.1, 0.06), Vector3(center.x + dx * size.x, win_y, center.z + face * (size.z / 2.0 + 0.02)), "dark")
			Models.box(scenery, Vector3(0.06, 2.0, 1.2), Vector3(hi.x + 0.02, level.height(center.z) + 1.0, center.z), "wood")
		elif mat == 0 and size.x >= 4.0 and size.z >= 4.0 and center.z < -100.0:
			# Geschützstellung: Sockel mit schrägem Rohr in Richtung Meer
			var mount := Models.pivot(scenery, Vector3(center.x, hi.y + 0.5, center.z))
			Models.box(mount, Vector3(1.6, 1.0, 1.6), Vector3.ZERO, "steel")
			Models.box(mount, Vector3(0.45, 0.45, 4.2), Vector3(0, 0.45, 2.2), "dark").rotation.x = -0.12


func set_stage(stage: int) -> void:
	for i in flags.size():
		var color := "flag_ours" if i < stage else "flag_theirs"
		var cloth: MeshInstance3D = flags[i].cloth
		cloth.material_override = Models.material(color)
		var ring: MeshInstance3D = flags[i].ring
		ring.material_override = Models.material(color, true)
		ring.visible = i == stage or i < stage
