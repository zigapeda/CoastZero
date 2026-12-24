class_name LevelView
extends Node3D
## Sichtbares Level: Gelände, Wasser, Quader, Flaggen, Himmel.

const BOX_COLORS := ["concrete", "wood", "plaster", "sandbag", "boulder", "bark", "canvas", "stone", "stone", "hull", "stone",
	"steel", "enemy", "concrete", "dark", ""]
## Material ohne eigenen Quader: abgestelltes Flugzeug
const PARKED_PLANE := 15
const FENCE := 14
## Panzersperre aus einem `box`-Quader; ohne eigenen Quader gezeichnet
const BOX_HEDGEHOG := 16
## Bauteile der Maps mit Etagen (`solid` und `deco`), Reihenfolge wie in tools/make_stadt.gd
enum {FACADE, SLAB, TILE, STEP, TOOTH, HEDGEHOG, RUBBLE, HOUSE, BRICK, STONE, STALL, SANDBAG, WRECK, NEST, POST}
## Bodenfarben der Raster-Maps
const PAINT := {"g": Color("456b1f"), "h": Color("3b5f1a"), "e": Color("634222"), "s": Color("c4b27c"), "b": Color("4d5a50"),
	"m": Color("4a3320"), "d": Color("7d4a28"), "a": Color("6c6c68"), "w": Color("e6e6e0"), "y": Color("c79a34"),
	"k": Color("45454b"), "l": Color("7d7c81"), "t": Color("5d5c61"), "r": Color("77736b")}
const BORDER := 80.0
## So weit reichen Boden und Meer, etwa die Sichtweite.
const HORIZON := 1000.0
## Halbe Kante des Quadrats um einen Trichter, in Radien
const CRATER_REACH := 2.25

var level: LevelData
var flags: Array[Dictionary] = []
var _batch: Models.Batch
var _masonry: Models.Batch
var _scars := RandomNumberGenerator.new()
var _hedgehogs: Array[Transform3D] = []
var _sacks: Array[Transform3D] = []


func build(data: LevelData) -> void:
	level = data
	_environment()
	add_child(clouds)
	var scenery := Node3D.new()
	add_child(scenery)
	if level.has_grid():
		_grid_terrain()
		_decks(scenery)
		_props(scenery)
	else:
		_terrain()
	_blocks(scenery)
	_batch = Models.Batch.new()
	_masonry = Models.Batch.new()
	_scars.seed = 1944
	for k in level.solid_min.size():
		_solid(scenery, k, level.solid_min[k], level.solid_max[k], level.solid_look[k])
	for k in level.decos.size():
		_solid(scenery, k, level.decos[k].min, level.decos[k].max, level.decos[k])
	_batch.commit(self)
	_masonry.commit(self, Models.brick_material())
	_place_hedgehogs()
	_place_sacks()
	# Hunderte unbewegte Quader werden zu einem Mesh.
	Models.bake(scenery, [], true)
	_plant_trees()
	for o in level.objectives:
		var x: float = o.x
		var z: float = o.z
		var radius: float = o.radius
		flags.append(Models.flag(self, Vector3(x, level.height(x, z), z), radius))


var env := Environment.new()
## Wasserfläche (water.gd) oder null auf trockenen Maps.
var water: MeshInstance3D
var clouds: Node3D = preload("res://scripts/clouds.gd").new()


## Himmel: Verlauf vom Horizont nach oben, dazu eine eckige Sonne wie die Blockwolken mit warmem Schein.
const SKY_SHADER := """
shader_type sky;
uniform vec3 top_color : source_color;
uniform vec3 horizon_color : source_color;
uniform float sun_size = 0.045;

void sky() {
	float up = clamp(EYEDIR.y, 0.0, 1.0);
	vec3 color = mix(horizon_color, top_color, 1.0 - pow(1.0 - up, 6.0));
	if (LIGHT0_ENABLED) {
		vec3 s = LIGHT0_DIRECTION;
		vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), s));
		vec3 above = cross(s, right);
		float facing = dot(EYEDIR, s);
		vec2 q = vec2(dot(EYEDIR, right), dot(EYEDIR, above)) / max(facing, 0.001);
		float edge = max(abs(q.x), abs(q.y));
		if (facing > 0.0) {
			// Warmweiße Scheibe, außen ein weicher, goldener Schein
			vec3 sun = vec3(1.0, 0.95, 0.78);
			float r = length(q);
			vec3 glow = vec3(0.95, 0.7, 0.35) * exp(-r * 30.0) + vec3(0.32, 0.24, 0.12) * exp(-r * 5.0);
			color = edge < sun_size ? sun : color + glow * facing;
		}
	}
	COLOR = color;
}
"""


func _environment() -> void:
	var horizon := Color("a9c3d4")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("9fb0c4")
	env.ambient_light_energy = 0.36
	env.fog_density = 0.0032
	if level.sky.size() == 2:
		horizon = Color(level.sky[0])
		env.fog_density = level.sky[1].to_float()
		env.ambient_light_color = Color("b9bac2")
		env.ambient_light_energy = 0.45
	# Himmel mit Verlauf: oben tiefer blau, am Horizont in der Farbe des Dunstes, damit die Ferne in ihm aufgeht.
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = Shader.new()
	sky_mat.shader.code = SKY_SHADER
	sky_mat.set_shader_parameter("top_color", Color("5d8fc4"))
	sky_mat.set_shader_parameter("horizon_color", horizon)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.process_mode = Sky.PROCESS_MODE_QUALITY  # nur einmal berechnet, der Himmel steht still
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.background_color = horizon
	# Luftperspektive: Je weiter weg, desto heller und blasser; zur Sonne hin leuchtet der Dunst.
	env.fog_enabled = true
	env.fog_light_color = horizon
	env.fog_sun_scatter = 0.18
	env.fog_sky_affect = 0.0
	# Filmisches Tonemapping hebt Licht und Schatten voneinander ab, ohne dass Helles ausbrennt.
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.9
	env.tonemap_white = 6.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.15
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.85, 0.65, 0)
	sun.light_color = Color("ffe8c6")  # warme Sonne, kühle Schatten
	sun.light_energy = 0.85
	sun.shadow_enabled = true
	# Zwei Schattenkarten: scharf in der Nähe, dazu Schatten bis weit ins Gelände für die Tiefe.
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_split_1 = 0.25
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_max_distance = 160.0
	sun.directional_shadow_fade_start = 0.85
	if level.has_floors():
		# Stadt: Sonne von vorn links, damit die Hoffassaden Licht bekommen
		sun.rotation = Vector3(-0.8, -0.4, 0)
		sun.light_energy = 0.85
	add_child(sun)


## Wellenhöhe an einer Stelle, 0 an Land.
func swell(at: Vector3) -> float:
	return 0.0 if water == null else water.lift(at.x, at.z)


## Geländestreifen zwischen zwei z-Werten in einer Farbe.
func _strip(z0: float, z1: float, color: String) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x0 := level.xmin - HORIZON
	var x1 := level.xmax + HORIZON
	var a := Vector3(x0, level.height(0.0, z0), z0)
	var b := Vector3(x1, level.height(0.0, z0), z0)
	var c := Vector3(x1, level.height(0.0, z1), z1)
	var d := Vector3(x0, level.height(0.0, z1), z1)
	var normal := Vector3(0, z1 - z0, -(level.height(0.0, z1) - level.height(0.0, z0))).normalized()
	for v: Vector3 in [a, b, c, a, c, d]:
		st.set_normal(normal)
		st.add_vertex(v)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = Models.material(color)
	add_child(mi)


func _terrain() -> void:
	var cuts: Array[float] = [level.zmin - HORIZON]
	for p in level.heights:
		if p.x > cuts[-1]:
			cuts.append(p.x)
	for extra: float in [-100.0, 18.0, level.zmax + HORIZON]:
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
	water.size = Vector2(level.xmax - level.xmin + HORIZON * 2.0, level.zmax - level.waterline + HORIZON)
	water.material = Models.material("water")
	var sea := MeshInstance3D.new()
	sea.mesh = water
	sea.position = Vector3((level.xmin + level.xmax) / 2.0, 0, level.waterline + water.size.y / 2.0)
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sea)
	for s in level.strips:
		var x0: float = s.x1
		var x1: float = s.x2
		var z: float = s.z
		var width: float = s.width
		Models.box(self, Vector3(x1 - x0, 0.1, width), Vector3((x0 + x1) / 2.0, level.height(x0, z), z), "asphalt")
		for i in 8:
			Models.box(self, Vector3(3.0, 0.12, 0.3), Vector3(x0 + 4.0 + i * 9.0, level.height(x0, z) + 0.01, z), "white")
	# Kartenrand als Pfosten
	for i in 25:
		var z := lerpf(level.zmin, level.waterline, i / 24.0)
		for x: float in [level.xmin, level.xmax]:
			Models.box(self, Vector3(0.3, 2.0, 0.3), Vector3(x, level.height(x, z) + 1.0, z), "roof")


## Fensterreihe auf beiden Seiten eines Wandstücks begehbarer Häuser und Baracken, etwa alle 3,5 m.
func _wall_windows(scenery: Node3D, lo: Vector3, hi: Vector3) -> void:
	var along_x := hi.x - lo.x >= hi.z - lo.z
	var length := (hi.x - lo.x) if along_x else (hi.z - lo.z)
	var count := int(length / 3.5)
	if count < 1:
		return
	var c := (lo + hi) / 2.0
	var y := level.height(c.x, c.z) + 1.9
	if y + 0.5 > hi.y:
		return
	for k in count:
		var t := (k + 0.5) / count - 0.5
		for side: float in [-1.0, 1.0]:
			if along_x:
				Models.box(scenery, Vector3(1.3, 0.9, 0.06), Vector3(c.x + t * length, y, c.z + side * ((hi.z - lo.z) / 2.0 + 0.02)), "dark")
			else:
				Models.box(scenery, Vector3(0.06, 0.9, 1.3), Vector3(c.x + side * ((hi.x - lo.x) / 2.0 + 0.02), y, c.z + t * length), "dark")


func _blocks(scenery: Node3D) -> void:
	for i in level.blocks.size():
		var b: Dictionary = level.blocks[i]
		var lo: Vector3 = b.min
		var hi: Vector3 = b.max
		var size := hi - lo
		var center := (lo + hi) / 2.0
		var mat: int = b.material
		if mat == LevelData.TREE and not b.overhead:
			continue  # _plant_trees
		if mat == BOX_HEDGEHOG:
			_box_hedgehog(scenery, Vector3(center.x, level.height(center.x, center.z), center.z), Vector3(size.x, hi.y - level.height(center.x, center.z), size.z))
			continue
		if mat == FENCE:  # Gezeichnet wird er dünner als sein Kollisionsquader.
			size = Vector3(maxf(size.x - 0.7, 0.2), size.y, maxf(size.z - 0.7, 0.2))
		if mat != PARKED_PLANE:
			Models.box(scenery, size, center, BOX_COLORS[mat])
		# Wände begehbarer Häuser und Baracken (tools/rooms.py) bekommen keine Dach- und Torteile
		var wall_piece: bool = mat in [2, 8] and not b.overhead and minf(size.x, size.z) < 1.0
		if not b.overhead and (mat >= 5 or level.has_grid()) and not wall_piece:
			_detail(scenery, mat, i, lo, hi)
		if wall_piece:
			_wall_windows(scenery, lo, hi)
		if mat == 2 and not wall_piece:  # Haus: Dach und Fensterreihe
			Models.box(scenery, Vector3(size.x + 0.7, 0.5, size.z + 0.7), Vector3(center.x, hi.y + 0.25, center.z), "roof")
			Models.box(scenery, Vector3(size.x * 0.6, 0.35, size.z * 0.6), Vector3(center.x, hi.y + 0.65, center.z), "roof")
			var win_y := level.height(center.x, center.z) + 2.0
			for dx: float in [-0.25, 0.25]:
				for face: float in [-1.0, 1.0]:
					Models.box(scenery, Vector3(1.0, 1.1, 0.06), Vector3(center.x + dx * size.x, win_y, center.z + face * (size.z / 2.0 + 0.02)), "dark")
			Models.box(scenery, Vector3(0.06, 2.0, 1.2), Vector3(hi.x + 0.02, level.height(center.x, center.z) + 1.0, center.z), "wood")
		elif not level.has_grid() and mat == 0 and size.x >= 4.0 and size.z >= 4.0 and center.z < -100.0:
			# Geschützstellung: Sockel mit schrägem Rohr in Richtung Meer
			var mount := Models.pivot(scenery, Vector3(center.x, hi.y + 0.5, center.z))
			Models.box(mount, Vector3(1.6, 1.0, 1.6), Vector3.ZERO, "steel")
			Models.box(mount, Vector3(0.45, 0.45, 4.2), Vector3(0, 0.45, 2.2), "dark").rotation.x = -0.12


## Bauteil einer Map mit Etagen. Wände und Decken sind zur Raumseite dunkel verkleidet.
func _solid(scenery: Node3D, index: int, lo: Vector3, hi: Vector3, look: Dictionary) -> void:
	if look.side == "c":
		return  # Kollision zu einem Bauteil, das als deco gezeichnet wird
	var size := hi - lo
	var c := (lo + hi) / 2.0
	match int(look.material):
		FACADE, BRICK, STONE:
			var skin := 0.1
			var inner_lo := lo
			var inner_hi := hi
			match look.side:
				"n":
					lo.z += skin
					inner_hi.z = lo.z
				"s":
					hi.z -= skin
					inner_lo.z = hi.z
				"w":
					lo.x += skin
					inner_hi.x = lo.x
				"o":
					hi.x -= skin
					inner_lo.x = hi.x
			var outside := _masonry if int(look.material) == BRICK else _batch
			outside.box(hi - lo, (lo + hi) / 2.0, {FACADE: "facade", BRICK: "brick", STONE: "church"}[int(look.material)])
			if look.side != "":
				_batch.box(inner_hi - inner_lo, (inner_lo + inner_hi) / 2.0, "wall_in")
				var out: Vector3 = {"n": Vector3.BACK, "s": Vector3.FORWARD, "w": Vector3.RIGHT, "o": Vector3.LEFT}[look.side]
				_bullet_holes(lo, hi, out, int(look.material), [])
		SLAB:
			if size.y > 1.0:
				_batch.box(size, c, "slab" if look.side == "" else "wall_in")
			else:
				_batch.box(size - Vector3(0, 0.05, 0), c + Vector3(0, 0.025, 0), "slab")
				_batch.box(Vector3(size.x, 0.05, size.z), Vector3(c.x, lo.y + 0.025, c.z), "ceiling" if lo.y > 2.5 else "slab")
		TILE:
			_batch.box(size, c, "tile")
		STEP:
			_batch.box(size, c, "slab")
		TOOTH:
			Models.frustum(scenery, Vector3(size.x * 1.15, size.y, size.z * 1.15), 0.55, c, "block")
		HEDGEHOG:
			_hedgehogs.append(Transform3D(Basis(Vector3.UP, deg_to_rad(look.side.to_int())), Vector3(c.x, lo.y + 0.95, c.z)))
		RUBBLE:
			var stone := Models.frustum(scenery, Vector3(size.x * 1.15, size.y, size.z * 1.15), 0.62, c, "rubble")
			stone.basis = Basis(Vector3.UP, index * 0.37) * stone.basis
		HOUSE:
			_house(index, lo, hi)
		STALL:
			_batch.box(Vector3(size.x, 0.125, size.z), Vector3(c.x, hi.y - 0.0625, c.z), "linen")
			_batch.box(Vector3(size.x - 0.2, size.y - 0.125, size.z - 0.2), c - Vector3(0, 0.0625, 0), "wood")
		SANDBAG:
			_batch.box(size, c, "sandbag")
		WRECK:
			_wreck(lo, hi)
		POST:
			_batch.box(size, c, "wood")
		NEST:
			_nest(Vector3(c.x, lo.y, c.z), deg_to_rad(look.side.to_float()))
		_:
			# Lieber falsch gefärbt als eine unsichtbare Wand
			_batch.box(size, c, "facade")


## Tschechenigel aus drei Winkeleisen, die paarweise senkrecht stehen. Im gekippten System
## liegen sie auf den Achsen; jeder Arm ist derselbe Bausatz, nur mit vertauschten Achsen.
func _hedgehog(parent: Node3D) -> void:
	var axes: Array[Vector3] = []
	for arm in 3:
		var a := deg_to_rad(arm * 120.0)
		axes.append(Vector3(cos(a) * sqrt(2.0 / 3.0), sqrt(1.0 / 3.0), -sin(a) * sqrt(2.0 / 3.0)))
	var root := Models.pivot(parent, Vector3.ZERO)
	root.basis = Basis(axes[0], axes[1], axes[2])
	for arm: Basis in [Basis.IDENTITY, Basis(Vector3.UP, Vector3.BACK, Vector3.RIGHT), Basis(Vector3.BACK, Vector3.RIGHT, Vector3.UP)]:
		var part := Models.pivot(root, arm * Vector3(0.1, 0, 0))
		part.basis = arm
		# L-Profil: zwei Schenkel über die ganze Länge
		Models.box(part, Vector3(0.32, 3.1, 0.05), Vector3(0, 0, -0.135), "corten")
		Models.box(part, Vector3(0.05, 3.1, 0.32), Vector3(-0.135, 0, 0), "corten_dark")
		# Knotenblech mit Nieten, die auf beiden Seiten herausstehen
		Models.box(part, Vector3(0.05, 0.85, 0.85), Vector3(0.05, 0, 0), "corten_dark").rotation.x = 0.35
		for rivet: Vector2 in [Vector2(-0.24, -0.1), Vector2(-0.24, 0.1), Vector2(0.24, -0.1), Vector2(0.24, 0.1), Vector2(0.0, 0.3), Vector2(0.0, -0.3)]:
			Models.box(part, Vector3(0.13, 0.055, 0.055), Vector3(0.05, rivet.x, rivet.y), "rust")


## Lose Rolle Stacheldraht, die um einen Igel hängt.
func _barbed_wire(parent: Node3D) -> void:
	var wire := Models.pivot(parent, Vector3(0, 0.1, 0))
	wire.rotation = Vector3(0.35, 0, 0.2)
	var points: Array[Vector3] = []
	for i in 29:
		var a := i * TAU / 14.0
		var r := 0.95 + 0.09 * sin(i * 2.3)
		points.append(Vector3(cos(a) * r, sin(a) * r * 0.8, 0.12 * sin(i * 1.1) + i * 0.012))
	for i in 28:
		var step := points[i + 1] - points[i]
		var basis_along := Basis.looking_at(step.normalized(), Vector3.BACK)
		Models.box(wire, Vector3(0.022, 0.022, step.length() + 0.01), (points[i] + points[i + 1]) / 2.0, "iron").basis = basis_along
		Models.box(wire, Vector3(0.13, 0.016, 0.016), points[i], "iron").rotation = Vector3(0, i * 0.9, i * 1.3)


## Alle Igel sind gleich: ein Mesh, an jeder Stelle gedreht gezeichnet. Jeder dritte trägt Draht.
func _place_hedgehogs() -> void:
	if _hedgehogs.is_empty():
		return
	var wired: Array[Transform3D] = []
	for i in range(0, _hedgehogs.size(), 3):
		wired.append(_hedgehogs[i])
	for kind: Array in [[_hedgehog, _hedgehogs], [_barbed_wire, wired]]:
		var model := Node3D.new()
		kind[0].call(model)
		Models.bake(model)
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.mesh = (model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
		many.instance_count = kind[1].size()
		for i in many.instance_count:
			many.set_instance_transform(i, kind[1][i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = many
		add_child(node)
		model.free()


## MG-Stellung: Bogen aus drei Lagen Sandsäcken, vorn geschlossen und hinten offen. Das MG selbst
## kommt als Geschütz vom Server; die Kollision steht als "c"-Quader in der Map.
func _nest(at: Vector3, yaw: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(at.x * 8.0) + 1944
	for layer in 3:
		var reach := deg_to_rad([102.0, 96.0, 80.0][layer])
		var count: int = [10, 9, 8][layer]
		for i in count:
			var a := yaw + lerpf(-reach, reach, (i + 0.5) / count) + rng.randf_range(-0.03, 0.03)
			var r := 1.9 + rng.randf_range(-0.05, 0.05)
			var spot := at + Vector3(-sin(a) * r, 0.15 + layer * 0.27, -cos(a) * r)
			var turn := Basis.from_euler(Vector3(rng.randf_range(-0.08, 0.08), a + rng.randf_range(-0.12, 0.12), rng.randf_range(-0.07, 0.07)))
			_sacks.append(Transform3D(turn * Basis.from_scale(Vector3(0.76, 0.34, 0.5)), spot))
	# An den Enden sind ein paar Säcke heruntergerutscht.
	for side: float in [-1.0, 1.0]:
		var a := yaw + side * deg_to_rad(112.0)
		_sacks.append(Transform3D(Basis.from_euler(Vector3(0.0, a + 1.2, 0.12 * side)) * Basis.from_scale(Vector3(0.76, 0.3, 0.5)), at + Vector3(-sin(a) * 2.2, 0.14, -cos(a) * 2.2)))


func _place_sacks() -> void:
	if _sacks.is_empty():
		return
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_colors = true
	many.mesh = Models.sack()
	many.instance_count = _sacks.size()
	for i in _sacks.size():
		many.set_instance_transform(i, _sacks[i])
		many.set_instance_color(i, (Models.COLORS.burlap as Color).darkened(0.16 * absf(sin(i * 2.7))))
	var node := MultiMeshInstance3D.new()
	node.multimesh = many
	add_child(node)


## Ausgebranntes Fahrzeug: Wagenkasten, dunkles Fensterband, Dach und Räder.
func _wreck(lo: Vector3, hi: Vector3) -> void:
	var size := hi - lo
	var c := (lo + hi) / 2.0
	var part := func(y0: float, y1: float, inset: float, color: String) -> void:
		_batch.box(Vector3(size.x - inset, (y1 - y0) * size.y, size.z - inset), Vector3(c.x, lo.y + (y0 + y1) / 2.0 * size.y, c.z), color)
	part.call(0.15, 0.5, 0.0, "rust")
	part.call(0.5, 0.88, 0.2, "interior")
	part.call(0.88, 1.0, 0.0, "iron")
	var along_x := size.x > size.z
	var span := maxf(size.x, size.z)
	var posts := int(span / 1.6)
	for i in posts + 1:
		var u := -span / 2.0 + 0.1 + i * (span - 0.2) / posts
		var at := Vector3(c.x + u, lo.y + 0.69 * size.y, c.z) if along_x else Vector3(c.x, lo.y + 0.69 * size.y, c.z + u)
		_batch.box(Vector3(0.2, 0.38 * size.y, size.z) if along_x else Vector3(size.x, 0.38 * size.y, 0.2), at, "rust")
	for t: float in [-0.32, 0.32]:
		var at := Vector3(c.x + t * span, lo.y + 0.35, c.z) if along_x else Vector3(c.x, lo.y + 0.35, c.z + t * span)
		_batch.box(Vector3(0.9, 0.7, size.z - 0.1) if along_x else Vector3(size.x - 0.1, 0.7, 0.9), at, "iron")


## Einschusslöcher auf der Außenseite eines Wandstücks: Garben kleiner Löcher und einzelne
## größere Abplatzungen, unter denen beim Putz die Ziegel liegen. `grid` (Etage, Fensterabstand)
## lässt bei geschlossenen Häusern die Fenster frei.
func _bullet_holes(lo: Vector3, hi: Vector3, out: Vector3, material: int, grid: Array) -> void:
	var u := Vector3(absf(out.z), 0, absf(out.x))
	var size := hi - lo
	var width := size.dot(u)
	var c := (lo + hi) / 2.0 + out * (absf(size.dot(out)) / 2.0)
	var area := width * size.y
	var chip: String = {FACADE: "chip", BRICK: "chip_brick", STONE: "chip_stone"}[material]
	var free := func(a: float, b: float, r: float) -> bool:
		if absf(a) > width / 2.0 - r or absf(b) > size.y / 2.0 - r:
			return false
		if grid.is_empty():
			return true
		var count := int(width / grid[1])
		var pitch := width / count
		var du := absf(fposmod(a + width / 2.0, pitch) - pitch / 2.0)
		var dv := absf(fposmod(b + size.y / 2.0, grid[0]) - 1.75)
		return du > 0.7 + r or dv > 0.75 + r
	var bursts := int(area * 0.1 + _scars.randf())
	for k in bursts:
		var a := _scars.randf_range(-0.5, 0.5) * width
		var b := _scars.randf_range(-0.5, 0.5) * size.y
		if _scars.randf() < 0.3:
			var r := _scars.randf_range(0.25, 0.6)
			if free.call(a, b, r * 1.15):
				var at := c + u * a + Vector3.UP * b
				_batch.splat(at + out * 0.006, out, u, Vector3.UP, r, chip, _scars, 11)
				if material == FACADE:
					_masonry.splat(at + out * 0.012, out, u, Vector3.UP, r * 0.8, chip, _scars, 11)
		var slope := _scars.randf_range(-0.4, 0.4)
		for i in _scars.randi_range(3, 9):
			a += _scars.randf_range(0.12, 0.45)
			b += slope * 0.3 + _scars.randf_range(-0.14, 0.14)
			var r := _scars.randf_range(0.05, 0.1)
			if free.call(a, b, r * 2.0):
				var at := c + u * a + Vector3.UP * b
				_batch.splat(at + out * 0.018, out, u, Vector3.UP, r * 1.7, chip, _scars)
				_batch.splat(at + out * 0.024, out, u, Vector3.UP, r * 0.75, "hole", _scars, 6)


## Nicht betretbares Haus: Fassade mit Fensterreihen, Dachkante und Schornsteinen.
func _house(index: int, lo: Vector3, hi: Vector3) -> void:
	var size := hi - lo
	var c := (lo + hi) / 2.0
	# Jedes vierte geschlossene Haus ist unverputzt
	var brick := index % 4 == 1
	(_masonry if brick else _batch).box(size, c, "facade")
	for out: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
		_bullet_holes(lo, hi, out, BRICK if brick else FACADE, [3.25, 3.5])
	_batch.box(Vector3(size.x + 0.1, 0.5, size.z + 0.1), Vector3(c.x, lo.y + 0.25, c.z), "slab")
	_batch.box(Vector3(size.x + 0.8, 0.7, size.z + 0.8), Vector3(c.x, hi.y + 0.35, c.z), "tile")
	for k in 2:
		_batch.box(Vector3(1.0, 1.8, 1.0), Vector3(c.x + (k - 0.5) * size.x * 0.45, hi.y + 1.5, c.z + (index % 3 - 1) * size.z * 0.2), "tile")
	for storey in int(size.y / 3.25):
		var y := lo.y + storey * 3.25 + 1.75
		for along_x: bool in [true, false]:
			var width := size.x if along_x else size.z
			var count := int(width / 3.5)
			for i in count:
				var u := (i + 0.5) * width / count - width / 2.0
				for side: float in [-1.0, 1.0]:
					if along_x:
						_batch.box(Vector3(1.4, 1.5, 0.06), Vector3(c.x + u, y, c.z + side * (size.z / 2.0 + 0.01)), "interior")
					else:
						_batch.box(Vector3(0.06, 1.5, 1.4), Vector3(c.x + side * (size.x / 2.0 + 0.01), y, c.z + u), "interior")


## Tschechenigel: drei gekreuzte Träger, jeder reicht von Bodenecke zu Oberkante und
## bleibt damit im Kollisionsquader.
func _box_hedgehog(scenery: Node3D, foot: Vector3, size: Vector3) -> void:
	const THICK := 0.2
	var root := Models.pivot(scenery, foot + Vector3(0, size.y / 2.0, 0))
	var reach := minf(size.x, size.z) / 2.0 - THICK
	var rise := size.y / 2.0 - THICK / 2.0
	for arm in 3:
		var angle := arm * TAU / 3.0 + 0.3
		var along := Vector3(cos(angle) * reach, rise, sin(angle) * reach)
		var beam := Models.box(root, Vector3(THICK, THICK, along.length() * 2.0), Vector3.ZERO, "steel")
		beam.basis = Basis.looking_at(along)
	Models.box(root, Vector3(0.34, 0.34, 0.34), Vector3.ZERO, "dark")


## Gelände aus dem Höhenraster als ein Mesh; Bodenfarben als grob gerasterte Textur.
func _grid_terrain() -> void:
	# Außen eine Reihe bis zum Horizont, damit man aus der Luft auch jenseits des Kampfgebiets Boden sieht.
	var xs := PackedFloat32Array([level.xmin - HORIZON, level.xmin - BORDER])
	var zs := PackedFloat32Array([level.zmin - HORIZON, level.zmin - BORDER])
	for i in level.grid_nx:
		xs.append(level.grid_origin.x + i * level.grid_cell)
	for i in level.grid_nz:
		zs.append(level.grid_origin.y + i * level.grid_cell)
	xs.append(level.xmax + BORDER)
	zs.append(level.zmax + BORDER)
	xs.append(level.xmax + HORIZON)
	zs.append(level.zmax + HORIZON)
	# Rund um Trichter bleibt ein Quadrat frei, das `_craters` füllt.
	var holes: Array[Rect2] = []
	for c in level.craters:
		var half := c.z * CRATER_REACH
		holes.append(Rect2(c.x - half, c.y - half, half * 2.0, half * 2.0))
		for side: float in [-half, half]:
			if not xs.has(c.x + side):
				xs.append(c.x + side)
			if not zs.has(c.y + side):
				zs.append(c.y + side)
	xs.sort()
	zs.sort()
	var extent := Vector2(level.xmax - level.xmin, level.zmax - level.zmin)
	var points := PackedVector3Array()
	var uvs := PackedVector2Array()
	for z in zs:
		for x in xs:
			points.append(Vector3(x, level.ground(x, z), z))
			uvs.append(Vector2((x - level.xmin) / extent.x, (z - level.zmin) / extent.y))
	# Eigene Ecken je Dreieck: kantige Schattierung, passend zu den Blockmodellen.
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var tex := PackedVector2Array()
	var row := xs.size()
	for j in zs.size() - 1:
		for i in row - 1:
			var a := j * row + i
			var middle := Vector2(xs[i] + xs[i + 1], zs[j] + zs[j + 1]) / 2.0
			if holes.any(func(h: Rect2) -> bool: return h.has_point(middle)):
				continue
			for t: Array in [[a, a + 1, a + row], [a + 1, a + row + 1, a + row]]:
				var normal := (points[t[2]] - points[t[0]]).cross(points[t[1]] - points[t[0]]).normalized()
				for v: int in t:
					vertices.append(points[v])
					normals.append(normal)
					tex.append(uvs[v])
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = vertices
	data[Mesh.ARRAY_NORMAL] = normals
	data[Mesh.ARRAY_TEX_UV] = tex
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	var mat := Models.Surfaces.ground(ImageTexture.create_from_image(_paint_image()), level.paint, level.paint_size)
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	add_child(mi)
	_craters(mat, extent)

	if Array(level.grid).min() > 0.0:
		return  # Stadt ohne Wasser; den Rand bilden Häuser
	water = preload("res://scripts/water.gd").new()
	water.setup(level, BORDER)
	add_child(water)
	# Kartenrand als Pfosten
	for i in 33:
		var t := i / 32.0
		var x := lerpf(level.xmin, level.xmax, t)
		var z := lerpf(level.zmin, level.zmax, t)
		for at: Vector2 in [Vector2(x, level.zmin), Vector2(x, level.zmax), Vector2(level.xmin, z), Vector2(level.xmax, z)]:
			var y := level.ground(at.x, at.y)
			if y > 0.0:
				Models.box(self, Vector3(0.3, 2.0, 0.3), Vector3(at.x, y + 1.0, at.y), "roof")


## Granattrichter: Mulde aus aufgerissener Erde, darum rußgeschwärzte Straße und Asphaltbrocken.
func _craters(road: Material, extent: Vector2) -> void:
	if level.craters.is_empty():
		return
	const AROUND := 32
	const RINGS := [0.0, 0.3, 0.55, 0.78, 0.94, 1.08, 1.25, 1.5, 1.85]
	const INNER := 5
	var rng := RandomNumberGenerator.new()
	rng.seed = 1916
	var soil := SurfaceTool.new()
	soil.begin(Mesh.PRIMITIVE_TRIANGLES)
	var street := SurfaceTool.new()
	street.begin(Mesh.PRIMITIVE_TRIANGLES)
	var debris := Node3D.new()
	add_child(debris)
	for c in level.craters:
		var points: Array[PackedVector3Array] = []
		var shades: Array[PackedFloat32Array] = []
		# Rußstreifen strahlen unterschiedlich weit aus.
		var streak := PackedFloat32Array()
		for i in AROUND:
			streak.append(rng.randf_range(0.0, 1.0))
		for k in RINGS.size() + 1:
			var line := PackedVector3Array()
			var shade := PackedFloat32Array()
			for i in AROUND:
				var a := i * TAU / AROUND
				var way := Vector2(cos(a), sin(a))
				var r: float
				if k < RINGS.size():
					r = c.z * RINGS[k]
					if k > 0:
						r *= rng.randf_range(0.9, 1.08)
				else:  # Rand des Quadrats, bündig mit der übrigen Straße
					r = c.z * CRATER_REACH / maxf(absf(way.x), absf(way.y))
				var x := c.x + way.x * r
				var z := c.y + way.y * r
				line.append(Vector3(x, level.ground(x, z), z))
				var soot: float = 0.0 if k < INNER else [0.72, 0.68, 0.6, 0.45, 0.0][k - INNER]
				shade.append(1.0 - soot * (0.3 + 0.7 * streak[i] if k > INNER else 1.0))
			points.append(line)
			shades.append(shade)
		for k in RINGS.size():
			for i in AROUND:
				var n := (i + 1) % AROUND
				var inside := k + 1 < INNER
				var tool := soil if inside else street
				var tint := Color("352b24").lerp(Color("6a5443"), (RINGS[k] as float) * rng.randf_range(0.75, 1.1)) if inside else Color.WHITE
				if k + 2 == INNER:
					tint = Color("4b4844").lightened(rng.randf_range(0.0, 0.1))
				for t: Array in [[[k, i], [k + 1, i], [k + 1, n]], [[k, i], [k + 1, n], [k, n]]]:
					var p: Vector3 = points[t[0][0]][t[0][1]]
					var q: Vector3 = points[t[1][0]][t[1][1]]
					var s: Vector3 = points[t[2][0]][t[2][1]]
					var normal := (q - p).cross(s - p)
					if normal.length() < 0.00001:
						continue
					# Oberseite nach oben; Godot zeichnet Dreiecke im Uhrzeigersinn.
					var up := normal.normalized() * signf(normal.y)
					for id: Array in (t if normal.y < 0.0 else [t[0], t[2], t[1]]):
						var at: Vector3 = points[id[0]][id[1]]
						tool.set_normal(up)
						tool.set_uv(Vector2((at.x - level.xmin) / extent.x, (at.z - level.zmin) / extent.y))
						var dark: float = shades[id[0]][id[1]]
						tool.set_color(tint if inside else Color(dark, dark, dark))
						tool.add_vertex(at)
		# Aufgebrochene Platten am Rand, weiter draußen und in der Mulde kleine Brocken
		for i in 9:
			var a := rng.randf() * TAU
			var r := c.z * rng.randf_range(0.92, 1.25)
			var at := Vector3(c.x + cos(a) * r, 0, c.y + sin(a) * r)
			at.y = level.ground(at.x, at.z) + 0.02
			var plate := Models.box(debris, Vector3(rng.randf_range(0.2, 0.55), 0.09, rng.randf_range(0.2, 0.7)), at, "asphalt" if i % 4 > 0 else "rubble")
			plate.basis = Basis(Vector3.UP, -a + rng.randf_range(-0.7, 0.7)) * Basis(Vector3.BACK, rng.randf_range(0.2, 0.55))
		for i in 14:
			var a := rng.randf() * TAU
			var r := c.z * (rng.randf_range(0.1, 0.7) if i < 4 else rng.randf_range(1.2, 2.1))
			var size := rng.randf_range(0.08, 0.22)
			var at := Vector3(c.x + cos(a) * r, 0, c.y + sin(a) * r)
			at.y = level.ground(at.x, at.z) + size * 0.25
			var lump := Models.box(debris, Vector3(size, size * 0.7, size * 0.8), at, "asphalt" if i % 3 > 0 else "rubble")
			lump.rotation = Vector3(rng.randf_range(-0.3, 0.3), a, rng.randf_range(-0.3, 0.3))
	Models.bake(debris)
	var mesh := soil.commit()
	mesh.surface_set_material(0, Models._vertex_color_material())
	street.commit(mesh)
	mesh.surface_set_material(1, road)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	add_child(mi)


func _paint_image() -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1944
	var bytes := PackedByteArray()
	var palette := {}
	for key: String in PAINT:
		palette[key.unicode_at(0)] = PAINT[key]
	for code in level.paint:
		var color: Color = palette[code]
		var shade := rng.randf_range(0.985, 1.015) if level.has_floors() else rng.randf_range(0.93, 1.07)
		bytes.append(int(minf(color.r * shade, 1.0) * 255.0))
		bytes.append(int(minf(color.g * shade, 1.0) * 255.0))
		bytes.append(int(minf(color.b * shade, 1.0) * 255.0))
	var image := Image.create_from_data(level.paint_size.x, level.paint_size.y, false, Image.FORMAT_RGB8, bytes)
	image.generate_mipmaps()
	return image


## Brücken: Fahrbahn, bei Holz mit Bohlen und Geländer, dazu Pfeiler bis zum Flussbett.
func _decks(scenery: Node3D) -> void:
	for d in level.decks:
		if d.cruiser >= 0:  # Kreuzer zeichnet sein Fahrzeugmodell, das Deck fährt mit
			continue
		var length: float = d.half_len * 2.0
		var width: float = d.half_width * 2.0
		var stone := width > 10.0
		var root := Models.pivot(scenery, Vector3(d.x, d.y, d.z))
		root.rotation.y = -d.angle
		if d.hull:
			_ship(root, length, width, d.style == "carrier", d.bow)
			continue
		Models.box(root, Vector3(length, 0.6, width), Vector3(0, -0.3, 0), "stone" if stone else "wood")
		var piers := maxi(2, int(length / 11.0))
		for i in piers:
			var u := lerpf(-0.34, 0.34, i / float(piers - 1)) * length
			for side: float in [-1.0, 1.0]:
				var size := Vector3(2.2, 7.5, width * 0.5) if stone else Vector3(0.6, 7.5, 0.6)
				Models.box(root, size, Vector3(u, -0.3 - size.y / 2.0, side * (width / 2.0 - size.z / 2.0 - 0.1)), "stone" if stone else "wood")
		if stone:
			continue
		for i in int(length / 1.4):
			Models.box(root, Vector3(0.9, 0.06, width - 0.3), Vector3(-length / 2.0 + 0.7 + i * 1.4, 0.0, 0), "linen" if i % 3 == 0 else "wood")
		if width < 5.0:
			continue
		for side: float in [-1.0, 1.0]:
			Models.box(root, Vector3(length, 0.14, 0.14), Vector3(0, 1.0, side * (width / 2.0 - 0.1)), "wood")
			for i in int(length / 4.0) + 1:
				Models.box(root, Vector3(0.18, 1.1, 0.18), Vector3(-length / 2.0 + i * 4.0, 0.5, side * (width / 2.0 - 0.1)), "wood")


## Eine Lage des Schiffsrumpfs: hinten gerade, am Bug (Länge `bow`, Fahrtrichtung +x) in Stufen spitz zulaufend
## wie die Kollision (LevelData.half_width_at).
func _hull_layer(root: Node3D, length: float, width: float, y: float, h: float, color: String, bow: float) -> void:
	if bow <= 0.0:
		Models.box(root, Vector3(length, h, width), Vector3(0, y, 0), color)
		return
	var straight := length - bow
	Models.box(root, Vector3(straight, h, width), Vector3(-bow / 2.0, y, 0), color)
	var steps := int(ceil(bow / 1.2))
	for i in steps:
		var a := -length / 2.0 + straight + bow * i / steps
		var b := -length / 2.0 + straight + bow * (i + 1) / steps
		var w := width * (1.0 - (i + 0.5) / steps)
		Models.box(root, Vector3(b - a, h, maxf(w, 0.2)), Vector3((a + b) / 2.0, y, 0), color)


func _ship(root: Node3D, length: float, width: float, carrier: bool, bow: float) -> void:
	# Bei spitzem Bug kürzen die inneren Lagen vorn mit, damit sie nicht aus der schrägen Bordwand ragen.
	_hull_layer(root, length, width, -0.25, 0.5, "asphalt" if carrier else "steel", bow)
	# Die Bordwand steht fast senkrecht unter der Deckkante, genau dort hält der Rumpf Schwimmer auf.
	_hull_layer(root, length - 0.4, width - 0.4, -1.45, 2.0, "steel", bow)
	_hull_layer(root, length - 0.6, width - 0.6, -2.72, 1.0, "enemy_dark", bow)
	_hull_layer(root, length * 0.93, width * 0.86, -3.9, 1.8, "dark", bow * 0.93)
	var rail := length - 2 - bow  # Deckslinie und Poller nur am geraden Teil
	for side: float in [-1.0, 1.0]:
		Models.box(root, Vector3(rail, 0.035, 0.16), Vector3(-bow / 2.0, 0.02, side * (width / 2 - 0.85)), "white")
		for i in int((length - bow) / 6):
			Models.box(root, Vector3(0.36, 0.38, 0.42), Vector3(-length / 2 + 3 + i * 6, 0.19, side * (width / 2 - 0.37)), "dark")
	if carrier:
		for i in 12:
			Models.box(root, Vector3(4.0, 0.035, 0.25), Vector3(-42 + i * 7.5, 0.02, 2), "white")
		for x: float in [-42.0, 40.0]:
			for i in 8:
				Models.box(root, Vector3(1.6, 0.035, 0.26), Vector3(x, 0.02, -7.0 + i * 1.4), "white")
		for side: float in [-1.0, 1.0]:
			Models.box(root, Vector3(9.0, 0.04, 0.16), Vector3(27, 0.02, -8 + side * 4), "white")
			Models.box(root, Vector3(0.16, 0.04, 8.0), Vector3(27 + side * 4.5, 0.02, -8), "white")
			Models.box(root, Vector3(4.0, 0.04, 0.22), Vector3(27, 0.02, -8 + side * 1.8), "white")
		Models.box(root, Vector3(0.22, 0.04, 3.6), Vector3(27, 0.02, -8), "white")
	else:
		for side: float in [-1.0, 1.0]:
			Models.box(root, Vector3(17, 0.75, 0.17), Vector3(0, 0.37, side * (width / 2 - 0.3)), "steel")


func _props(scenery: Node3D) -> void:
	for p in level.props:
		var y := level.height(p.x, p.z)
		var at := Models.pivot(scenery, Vector3(p.x, y, p.z))
		# Die Basen wechseln mit der Richtung den Besitzer.
		var flag := "flag_ours" if (p.team == 0) != level.reversed else "flag_theirs"
		match p.kind:
			"bush":  # Busch aus Blätterblöcken, `team` ist die Größe (0-3); kein Hindernis
				var r: float = 1.1 + p.team * 0.35
				var turn: float = fmod(p.x * 7.3 + p.z * 3.1, TAU)
				at.rotation.y = turn
				for k in 3 + p.team % 2:  # Triebe aus dem Boden, im Laub sichtbar
					var a: float = k * TAU / (3 + p.team % 2) + turn
					_branch(at, Vector3(0, 0, 0), Vector3(cos(a) * r * 0.5, r * 0.62, sin(a) * r * 0.4), 0.12)  # endet im unteren Block
				Models.box(at, Vector3(r * 1.7, r * 0.75, r * 1.3), Vector3(0, r * 0.37, 0), "bush_dark")
				Models.box(at, Vector3(r * 1.1, r * 0.65, r * 1.4), Vector3(r * 0.3, r * 0.8, -r * 0.15), "bush")
				Models.box(at, Vector3(r * 0.7, r * 0.5, r * 0.7), Vector3(-r * 0.35, r * 0.95, r * 0.25), "bush_dark" if int(turn * 10) % 2 == 0 else "bush")
			"tower":
				Models.box(at, Vector3(4.4, 0.3, 4.4), Vector3(0, 5.0, 0), "wood")
				for side: float in [-1.0, 1.0]:
					Models.box(at, Vector3(4.4, 1.0, 0.15), Vector3(0, 5.6, side * 2.1), "wood")
					Models.box(at, Vector3(0.15, 1.0, 4.4), Vector3(side * 2.1, 5.6, 0), "wood")
					for other: float in [-1.0, 1.0]:
						Models.box(at, Vector3(0.25, 2.4, 0.25), Vector3(side * 1.9, 6.3, other * 1.9), "wood")
				Models.box(at, Vector3(5.2, 0.35, 5.2), Vector3(0, 7.6, 0), "stone")
				Models.box(at, Vector3(3.2, 0.35, 3.2), Vector3(0, 7.95, 0), "stone")
				Models.box(at, Vector3(1.4, 2.6, 0.08), Vector3(0, 3.6, 2.25), flag)
			"dish":
				Models.cylinder(at, 2.4, 1.0, Vector3(0, 0.5, 0), "concrete")
				Models.cylinder(at, 0.8, 8.0, Vector3(0, 4.0, 0), "steel")
				var reflector := Models.pivot(at, Vector3(0, 8.0, 0))
				reflector.rotation_degrees = Vector3(27, p.team * 26, -20)
				for band in range(7):
					var radius := 0.8 + band * 0.72
					var rise := 0.075 * radius * radius
					Models.cylinder(reflector, radius, 0.22, Vector3(0, rise, 0), "steel", 28)
				Models.cylinder(reflector, 0.17, 4.0, Vector3(0, 2.0, 0), "dark")
				Models.cylinder(reflector, 0.45, 0.7, Vector3(0, 4.0, 0), "plaster")
			"morgenstern":
				Models.cylinder(at, 3.2, 1.8, Vector3(0, 0.9, 0), "dark")
				Models.cylinder(at, 2.2, 16.0, Vector3(0, 9.5, 0), "plaster", 24)
				Models.cylinder(at, 2.24, 1.0, Vector3(0, 14.0, 0), "flag_theirs", 24)
				var nose := Models.cylinder(at, 2.2, 5.3, Vector3(0, 20.15, 0), "steel", 24)
				nose.mesh.top_radius = 0.12
			"cap":  # Zinnenkranz auf den Brückentürmen
				Models.box(at, Vector3(6.5, 0.6, 6.5), Vector3(0, 7.2, 0), "concrete")
				Models.box(at, Vector3(4.0, 0.8, 4.0), Vector3(0, 7.9, 0), "stone")
			"mast", "mast_roof":
				var foot := 6.0 if p.kind == "mast_roof" else 0.0
				Models.box(at, Vector3(0.5, 9.0, 0.5), Vector3(0, foot + 4.5, 0), "steel")
				for i in 3:
					Models.box(at, Vector3(2.4 - i * 0.6, 0.15, 0.15), Vector3(0, foot + 5.0 + i * 1.6, 0), "steel")
			"hangar":
				_hangar_roof(at)
			"control":  # Kanzel und Radarkugel auf dem Kontrollturm (Schaft: 20 m)
				Models.box(at, Vector3(12.0, 0.8, 12.0), Vector3(0, 19.6, 0), "stone")
				Models.box(at, Vector3(10.6, 2.6, 10.6), Vector3(0, 21.3, 0), "glass")
				for side: float in [-1.0, 1.0]:
					for other: float in [-1.0, 1.0]:
						Models.box(at, Vector3(0.6, 2.6, 0.6), Vector3(side * 5.2, 21.3, other * 5.2), "dark")
				Models.box(at, Vector3(12.4, 0.7, 12.4), Vector3(0, 22.9, 0), "concrete")
				Models.box(at, Vector3(3.4, 2.4, 3.4), Vector3(0, 24.4, 0), "white")
				Models.box(at, Vector3(2.4, 3.2, 2.4), Vector3(0, 24.6, 0), "white")
				Models.box(at, Vector3(0.3, 4.0, 0.3), Vector3(4.4, 25.2, 4.4), "steel")
			"radar":  # Antenne auf dem Flachdach (6 m)
				Models.box(at, Vector3(2.0, 3.0, 2.0), Vector3(0, 7.5, 0), "steel")
				var dish := Models.pivot(at, Vector3(0, 10.4, 0))
				dish.rotation = Vector3(0.35, 0.6, 0)
				Models.box(dish, Vector3(10.0, 0.4, 0.4), Vector3(0, 0, 0.4), "steel")
				for i in 5:
					Models.box(dish, Vector3(10.0 - absf(i - 2.0) * 1.6, 0.8, 0.2), Vector3(0, (i - 2.0) * 0.95, 0), "stone")
				Models.box(dish, Vector3(0.25, 0.25, 2.6), Vector3(0, 0, -1.3), "dark")


## Bogendach und Giebel der Halle, 42 x 44 m, Wände 9,5 m hoch, bis unter den äußersten Dachstreifen; Kollision haben nur die Wände.
func _hangar_roof(at: Node3D) -> void:
	const STRIPS := 11
	for i in STRIPS:
		var u := (i + 0.5) / STRIPS * 2.0 - 1.0
		var y := 7.0 + 5.5 * sqrt(1.0 - u * u * 0.92)
		var z := u * 22.0
		Models.box(at, Vector3(43.0, 0.5, 4.3), Vector3(0, y, z), "steel" if i % 2 == 0 else "stone")
		for side: float in [-1.0, 1.0]:
			Models.box(at, Vector3(1.0, y - 9.4, 4.2), Vector3(side * 20.5, (y + 9.4) / 2.0, z), "steel")
		# Lücke zwischen den gestuften Dachstreifen schließen
		if i > 0:
			var v := (i - 0.5) / STRIPS * 2.0 - 1.0
			var other := 7.0 + 5.5 * sqrt(1.0 - v * v * 0.92)
			Models.box(at, Vector3(43.0, absf(y - other) + 0.4, 0.4), Vector3(0, (y + other) / 2.0, z - 2.0), "steel")
	for side: float in [-1.0, 1.0]:
		for i in 5:
			var x := (i - 2) * 9.0
			Models.box(at, Vector3(0.7, 9.4, 0.5), Vector3(x, 4.7, side * 20.8), "stone")
			if i < 4:
				Models.box(at, Vector3(5.5, 1.3, 1.1), Vector3(x + 4.5, 6.6, side * 21.5), "glass")
		for x: float in [-12.0, 0.0, 12.0]:
			Models.box(at, Vector3(4.0, 0.15, 0.5), Vector3(x, 10.4, side * 8.0), "white", true)


## Aufbauten, die nur zur Optik gehören; die Kollision ist immer der Quader.
## Ast als gedrehter Rindenblock von `from` nach `to`; im Laub durch die Lücken zu sehen.
func _branch(parent: Node3D, from: Vector3, to: Vector3, thick: float) -> void:
	var part := Models.box(parent, Vector3(thick, thick, from.distance_to(to) + thick), (from + to) / 2.0, "bark")
	part.basis = Basis.looking_at(to - from, Vector3.UP if absf((to - from).normalized().y) < 0.99 else Vector3.RIGHT)


## Kachel, in der die Bäume zu einem Netz verbunden sind; fällt einer, entsteht nur sie neu.
const GROVE := 32.0
var _groves := {}
var _logs := {}


func _grove_of(n: int) -> Vector2i:
	var lo: Vector3 = level.trees[n].min
	return Vector2i(floori(lo.x / GROVE), floori(lo.z / GROVE))


func _plant_trees() -> void:
	for n in level.trees.size():
		var key := _grove_of(n)
		if not _groves.has(key):
			_groves[key] = {"trees": [], "node": null}
		_groves[key].trees.append(n)
	for key: Vector2i in _groves:
		_bake_grove(key)


func _bake_grove(key: Vector2i) -> void:
	var grove: Dictionary = _groves[key]
	if grove.node != null:
		grove.node.queue_free()
	var node := Node3D.new()
	add_child(node)
	for n: int in grove.trees:
		if not level.trees[n].felled:
			_trunk(node, n)
			_crown(node, n)
	Models.bake(node, [], true)
	grove.node = node


func _trunk(parent: Node3D, n: int) -> void:
	var t := level.trees[n]
	Models.box(parent, t.max - t.min, (t.min + t.max) / 2.0, "bark")


## Äste vom Stamm in die Krone, Krone in Blöcken, Größe wechselt mit der Nummer.
func _crown(parent: Node3D, n: int) -> void:
	var index: int = level.trees[n].block
	var c: Vector3 = (level.trees[n].min + level.trees[n].max) / 2.0
	var floor_y := level.height(c.x, c.z)
	var r := 4.6 + (index * 7 % 5) * 0.35
	var rng := RandomNumberGenerator.new()
	rng.seed = index
	var turn := rng.randf() * TAU
	# Äste bleiben in der Hauptkrone (r × 3,4 × r um floor_y + 5), damit nichts herausragt.
	var reach := r / 2.0 - 0.6
	var inside := func(q: Vector3) -> Vector3:
		return Vector3(clampf(q.x, c.x - reach, c.x + reach), minf(q.y, floor_y + 6.2), clampf(q.z, c.z - reach, c.z + reach))
	for k in 5:
		var a := turn + k * TAU / 5.0 + rng.randf_range(-0.3, 0.3)
		var out := Vector3(cos(a), 0, sin(a))
		var from := Vector3(c.x, floor_y + rng.randf_range(3.4, 4.6), c.z)
		var to: Vector3 = inside.call(from + out * r * rng.randf_range(0.3, 0.4) + Vector3(0, rng.randf_range(0.8, 1.4), 0))
		_branch(parent, from, to, 0.3)
		var tip: Vector3 = inside.call(to + out.rotated(Vector3.UP, rng.randf_range(-0.9, 0.9)) * r * 0.15 + Vector3(0, rng.randf_range(0.3, 0.7), 0))
		_branch(parent, to, tip, 0.16)
	var leaf := "leaf" if index % 3 != 0 else "leaf_dark"
	Models.box(parent, Vector3(r, 3.4, r), Vector3(c.x, floor_y + 5.0, c.z), leaf)
	Models.box(parent, Vector3(r * 0.65, 1.5, r * 0.65), Vector3(c.x + 0.3, floor_y + 7.3, c.z - 0.2), "leaf")
	Models.box(parent, Vector3(r * 1.2, 2.0, r * 0.7), Vector3(c.x, floor_y + 4.6, c.z + 0.2), "leaf_dark")


## Fuß eines Baums auf dem Boden.
func tree_foot(n: int) -> Vector3:
	var c: Vector3 = (level.trees[n].min + level.trees[n].max) / 2.0
	return Vector3(c.x, level.height(c.x, c.z), c.z)


## Baum `n` fällt in Richtung `dir` (waagerecht) um und bleibt ohne Krone als Stamm liegen.
func fell_tree(n: int, dir: Vector3, animate: bool) -> void:
	_bake_grove(_grove_of(n))
	var foot := tree_foot(n)
	var log := Node3D.new()
	add_child(log)
	log.position = foot
	var trunk := Models.pivot(log, -foot)
	_trunk(trunk, n)
	Models.bake(trunk, [], true)
	var crown: Node3D = null
	if animate:
		crown = Models.pivot(log, Vector3(0, 5.0, 0))
		var leaves := Models.pivot(crown, -foot - Vector3(0, 5.0, 0))
		_crown(leaves, n)
		Models.bake(leaves, [], true)
	_logs[n] = log
	# Am Hang liegt der Stamm auf dem Boden auf.
	var far := foot + dir * 5.0
	var angle := PI / 2.0 - clampf(atan2(level.height(far.x, far.z) - foot.y, 5.0), -0.6, 0.6)
	var axis := Vector3.UP.cross(dir).normalized()
	var thick: float = (level.trees[n].max.x - level.trees[n].min.x) * 0.4
	var lean := func(k: float) -> void:
		log.basis = Basis(axis, angle * k)
		log.position.y = foot.y + thick * k
	if not animate:
		lean.call(1.0)
		return
	var tw := log.create_tween()
	tw.tween_method(lean, 0.0, 1.0, 1.0).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_property(crown, "scale", Vector3.ONE * 0.01, 0.45)
	tw.tween_callback(crown.queue_free)


## Zur neuen Runde steht der Baum wieder.
func raise_tree(n: int) -> void:
	if _logs.has(n):
		_logs[n].queue_free()
		_logs.erase(n)
	_bake_grove(_grove_of(n))


func _detail(scenery: Node3D, mat: int, index: int, lo: Vector3, hi: Vector3) -> void:
	var size := hi - lo
	var c := (lo + hi) / 2.0
	var floor_y := level.height(c.x, c.z)
	match mat:
		0 when hi.y - floor_y > 2.4:  # Bunker: umlaufende Brüstung und Sehschlitze; niedrige Sockel bleiben glatt
			Models.box(scenery, Vector3(size.x + 1.0, 0.7, size.z + 1.0), Vector3(c.x, hi.y - 0.2, c.z), "stone")
			for side: float in [-1.0, 1.0]:
				Models.box(scenery, Vector3(size.x * 0.6, 0.6, 0.1), Vector3(c.x, floor_y + 2.0, c.z + side * (size.z / 2.0 + 0.02)), "dark")
				Models.box(scenery, Vector3(0.1, 0.6, size.z * 0.6), Vector3(c.x + side * (size.x / 2.0 + 0.02), floor_y + 2.0, c.z), "dark")
		6:  # Zelt: abgestufter First
			Models.box(scenery, Vector3(size.x * 0.7, 0.6, size.z + 0.2), Vector3(c.x, hi.y + 0.3, c.z), "hull")
			Models.box(scenery, Vector3(size.x * 0.35, 0.5, size.z + 0.3), Vector3(c.x, hi.y + 0.8, c.z), "canvas")
			Models.box(scenery, Vector3(1.8, 2.0, 0.1), Vector3(c.x, floor_y + 1.0, hi.z + 0.02), "dark")
		8:  # Baracke: Wellblechdach, Tor, Fenster
			var along_x := size.x >= size.z
			for i in 3:
				var k := 1.0 - i * 0.3
				var roof := Vector3(size.x + 0.8, 0.55, (size.z + 0.8) * k) if along_x else Vector3((size.x + 0.8) * k, 0.55, size.z + 0.8)
				Models.box(scenery, roof, Vector3(c.x, hi.y + 0.25 + i * 0.5, c.z), "steel" if i % 2 == 0 else "concrete")
			Models.box(scenery, Vector3(0.1, 3.0, 3.2) if along_x else Vector3(3.2, 3.0, 0.1), Vector3(hi.x + 0.02, floor_y + 1.5, c.z) if along_x else Vector3(c.x, floor_y + 1.5, hi.z + 0.02), "dark")
			for i in 4:
				var t := (i - 1.5) * 0.22
				for side: float in [-1.0, 1.0]:
					if along_x:
						Models.box(scenery, Vector3(1.4, 0.9, 0.08), Vector3(c.x + t * size.x, floor_y + 2.6, c.z + side * (size.z / 2.0 + 0.02)), "dark")
					else:
						Models.box(scenery, Vector3(0.08, 0.9, 1.4), Vector3(c.x + side * (size.x / 2.0 + 0.02), floor_y + 2.6, c.z + t * size.z), "dark")
		12:  # Container: Sicken und Tür
			for i in 5:
				Models.box(scenery, Vector3(0.25, size.y * 0.5, size.z + 0.12), Vector3(c.x + (i - 2) * size.x * 0.2, floor_y + 1.5, c.z), "roof")
			Models.box(scenery, Vector3(0.08, 2.2, size.z * 0.8), Vector3(hi.x + 0.02, floor_y + 1.4, c.z), "dark")
		13:  # Treibstofftank: Rundung angedeutet, Ringe, Sockel
			Models.box(scenery, Vector3(size.x - 0.6, 0.7, size.z * 0.6), Vector3(c.x, hi.y + 0.3, c.z), "concrete")
			for i in 3:
				Models.box(scenery, Vector3(0.4, size.y * 0.9, size.z + 0.3), Vector3(c.x + (i - 1) * size.x * 0.36, floor_y + size.y * 0.25, c.z), "steel")
		FENCE:  # Zaun: helle Pfosten und Querriegel
			var flat := size.x >= size.z
			var reach := maxf(size.x, size.z)
			var posts := maxi(1, roundi(reach / 4.0))
			for i in posts + 1:
				var u := (i / float(posts) - 0.5) * reach
				Models.box(scenery, Vector3(0.36, 2.5, 0.36), Vector3(c.x + (u if flat else 0.0), floor_y + 1.2, c.z + (0.0 if flat else u)), "steel")
			Models.box(scenery, Vector3(reach, 0.14, 0.4) if flat else Vector3(0.4, 0.14, reach), Vector3(c.x, hi.y - 0.1, c.z), "steel")
		PARKED_PLANE:  # Abgestelltes Flugzeug ohne Propeller, Nase nach Osten
			var plane := Models.vehicle(3, "neutral")  # Wracks gehören keinem
			plane.get_node("Body/Prop").free()
			plane.position = Vector3(c.x, floor_y, c.z)
			plane.rotation.y = -PI / 2.0
			scenery.add_child(plane)
		9:  # Lastwagen: Fahrerhaus und Räder
			var along := Vector3(1, 0, 0) if size.x >= size.z else Vector3(0, 0, 1)
			var across := Vector3(along.z, 0, along.x)
			var span := maxf(size.x, size.z)
			var wide := minf(size.x, size.z)
			Models.box(scenery, along * 0.1 + across * wide * 0.8 + Vector3(0, 0.6, 0), Vector3(c.x, floor_y + 1.7, c.z) + along * (span / 2.0 + 0.02), "glass")
			for u: float in [-0.32, 0.32]:
				for side: float in [-1.0, 1.0]:
					Models.box(scenery, along * 0.9 + across * 0.3 + Vector3(0, 0.9, 0), Vector3(c.x, floor_y + 0.45, c.z) + along * u * span + across * side * (wide / 2.0 + 0.05), "dark")


## Bitmasken der eroberten und der gerade offenen Ziele.
func set_goals(done: int, open: int, neutral := 0) -> void:
	for i in flags.size():
		var color := "flag_neutral" if neutral & (1 << i) else "flag_ours" if done & (1 << i) else "flag_theirs"
		var cloth: MeshInstance3D = flags[i].cloth
		cloth.material_override = Models.material(color)
		var ring: MeshInstance3D = flags[i].ring
		ring.material_override = Models.material(color, true)
		ring.visible = ((done | open) & (1 << i)) != 0
