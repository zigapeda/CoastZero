class_name LevelView
extends Node3D
## Sichtbares Level: Gelände, Wasser, Quader, Flaggen, Himmel.

const BOX_COLORS := ["concrete", "wood", "plaster", "sandbag", "boulder", "wood", "canvas", "stone", "stone", "hull", "stone",
	"steel", "enemy", "concrete", "dark", ""]
## Material ohne eigenen Quader: abgestelltes Flugzeug
const PARKED_PLANE := 15
const FENCE := 14
## Bauteile der Maps mit Etagen (`solid` und `deco`), Reihenfolge wie in tools/make_stadt.gd
enum {FACADE, SLAB, TILE, STEP, TOOTH, HEDGEHOG, RUBBLE, HOUSE}
## Bodenfarben der Raster-Maps
const PAINT := {"g": Color("456b1f"), "h": Color("3b5f1a"), "e": Color("634222"), "s": Color("c4b27c"), "b": Color("4d5a50"),
	"m": Color("4a3320"), "d": Color("7d4a28"), "a": Color("6c6c68"), "w": Color("e6e6e0"), "y": Color("c79a34"),
	"k": Color("45454b"), "l": Color("7d7c81"), "t": Color("5d5c61")}
const BORDER := 80.0

var level: LevelData
var flags: Array[Dictionary] = []
var _batch: Models.Batch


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
	for k in level.solid_min.size():
		_solid(scenery, k, level.solid_min[k], level.solid_max[k], level.solid_look[k])
	for k in level.decos.size():
		_solid(scenery, k, level.decos[k].min, level.decos[k].max, level.decos[k])
	_batch.commit(self)
	# Hunderte unbewegte Quader werden zu einem Mesh.
	Models.bake(scenery)
	for o in level.objectives:
		var x: float = o.x
		var z: float = o.z
		var radius: float = o.radius
		flags.append(Models.flag(self, Vector3(x, level.height(x, z), z), radius))


var env := Environment.new()
var clouds: Node3D = preload("res://scripts/clouds.gd").new()


func _environment() -> void:
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("a9c3d4")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("9fb0bd")
	env.ambient_light_energy = 0.42
	env.fog_enabled = true
	env.fog_light_color = Color("a9c3d4")
	env.fog_density = 0.0028
	if level.sky.size() == 2:
		env.background_color = Color(level.sky[0])
		env.fog_light_color = Color(level.sky[0])
		env.fog_density = level.sky[1].to_float()
		env.ambient_light_color = Color("b9bac2")
		env.ambient_light_energy = 0.5
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.85, 0.65, 0)
	sun.light_energy = 0.62
	sun.shadow_enabled = true
	# Eine Schattenkarte genügt und kostet einen Bruchteil der vier Kaskaden.
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 90.0 if level.has_floors() else 60.0
	if level.has_floors():
		# Stadt: Sonne von vorn links, damit die Hoffassaden Licht bekommen
		sun.rotation = Vector3(-0.8, -0.4, 0)
		sun.light_energy = 0.55
	add_child(sun)


## Geländestreifen zwischen zwei z-Werten in einer Farbe.
func _strip(z0: float, z1: float, color: String) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x0 := level.xmin - 60.0
	var x1 := level.xmax + 60.0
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
		Models.box(self, Vector3(x1 - x0, 0.1, width), Vector3((x0 + x1) / 2.0, level.height(x0, z), z), "asphalt")
		for i in 8:
			Models.box(self, Vector3(3.0, 0.12, 0.3), Vector3(x0 + 4.0 + i * 9.0, level.height(x0, z) + 0.01, z), "white")
	# Kartenrand als Pfosten
	for i in 25:
		var z := lerpf(level.zmin, level.waterline, i / 24.0)
		for x: float in [level.xmin, level.xmax]:
			Models.box(self, Vector3(0.3, 2.0, 0.3), Vector3(x, level.height(x, z) + 1.0, z), "roof")


func _blocks(scenery: Node3D) -> void:
	for i in level.blocks.size():
		var b: Dictionary = level.blocks[i]
		var lo: Vector3 = b.min
		var hi: Vector3 = b.max
		var size := hi - lo
		var center := (lo + hi) / 2.0
		var mat: int = b.material
		if mat == FENCE:  # Gezeichnet wird er dünner als sein Kollisionsquader.
			size = Vector3(maxf(size.x - 0.7, 0.2), size.y, maxf(size.z - 0.7, 0.2))
		if mat != PARKED_PLANE:
			Models.box(scenery, size, center, BOX_COLORS[mat])
		if mat >= 5 or level.has_grid():
			_detail(scenery, mat, i, lo, hi)
		if mat == 2:  # Haus: Dach und Fensterreihe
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
	var size := hi - lo
	var c := (lo + hi) / 2.0
	match int(look.material):
		FACADE:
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
			_batch.box(hi - lo, (lo + hi) / 2.0, "facade")
			if look.side != "":
				_batch.box(inner_hi - inner_lo, (inner_lo + inner_hi) / 2.0, "interior")
		SLAB:
			if size.y > 1.0:
				_batch.box(size, c, "slab" if look.side == "" else "interior")
			else:
				_batch.box(size - Vector3(0, 0.05, 0), c + Vector3(0, 0.025, 0), "slab")
				_batch.box(Vector3(size.x, 0.05, size.z), Vector3(c.x, lo.y + 0.025, c.z), "interior")
		TILE:
			_batch.box(size, c, "tile")
		STEP:
			_batch.box(size, c, "slab")
		TOOTH:
			Models.frustum(scenery, Vector3(size.x * 1.15, size.y, size.z * 1.15), 0.55, c, "block")
		HEDGEHOG:
			# Drei gekreuzte Träger, etwas größer als der Kollisionsquader
			var at := Models.pivot(scenery, Vector3(c.x, lo.y + 1.1, c.z))
			at.rotation.y = index * 0.7
			for turn: Vector3 in [Vector3(0, 0, PI / 4.0), Vector3(0, 0, -PI / 4.0), Vector3(PI / 4.0, PI / 2.0, 0)]:
				Models.box(at, Vector3(0.36, 3.1, 0.36), Vector3.ZERO, "iron").rotation = turn
		RUBBLE:
			var stone := Models.frustum(scenery, Vector3(size.x * 1.15, size.y, size.z * 1.15), 0.62, c, "rubble")
			stone.basis = Basis(Vector3.UP, index * 0.37) * stone.basis
		HOUSE:
			_house(index, lo, hi)


## Nicht betretbares Haus: Fassade mit Fensterreihen, Dachkante und Schornsteinen.
func _house(index: int, lo: Vector3, hi: Vector3) -> void:
	var size := hi - lo
	var c := (lo + hi) / 2.0
	_batch.box(size, c, "facade")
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


## Gelände aus dem Höhenraster als ein Mesh; Bodenfarben als grob gerasterte Textur.
func _grid_terrain() -> void:
	var xs := PackedFloat32Array([level.xmin - BORDER])
	var zs := PackedFloat32Array([level.zmin - BORDER])
	for i in level.grid_nx:
		xs.append(level.grid_origin.x + i * level.grid_cell)
	for i in level.grid_nz:
		zs.append(level.grid_origin.y + i * level.grid_cell)
	xs.append(level.xmax + BORDER)
	zs.append(level.zmax + BORDER)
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
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(_paint_image())
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	mat.texture_repeat = false
	mat.roughness = 1.0
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	add_child(mi)

	if Array(level.grid).min() > 0.0:
		return  # Stadt ohne Wasser; den Rand bilden Häuser
	var water := PlaneMesh.new()
	water.size = extent + Vector2.ONE * BORDER * 2.0
	water.material = Models.material("water")
	var river := MeshInstance3D.new()
	river.mesh = water
	river.position = Vector3((level.xmin + level.xmax) / 2.0, 0, (level.zmin + level.zmax) / 2.0)
	river.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(river)
	# Kartenrand als Pfosten
	for i in 33:
		var t := i / 32.0
		var x := lerpf(level.xmin, level.xmax, t)
		var z := lerpf(level.zmin, level.zmax, t)
		for at: Vector2 in [Vector2(x, level.zmin), Vector2(x, level.zmax), Vector2(level.xmin, z), Vector2(level.xmax, z)]:
			var y := level.ground(at.x, at.y)
			if y > 0.0:
				Models.box(self, Vector3(0.3, 2.0, 0.3), Vector3(at.x, y + 1.0, at.y), "roof")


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
		var length: float = d.half_len * 2.0
		var width: float = d.half_width * 2.0
		var stone := width > 10.0
		var root := Models.pivot(scenery, Vector3(d.x, d.y, d.z))
		root.rotation.y = -d.angle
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
			Models.box(root, Vector3(0.9, 0.06, width - 0.3), Vector3(-length / 2.0 + 0.7 + i * 1.4, 0.0, 0), "sandbag" if i % 3 == 0 else "wood")
		if width < 5.0:
			continue
		for side: float in [-1.0, 1.0]:
			Models.box(root, Vector3(length, 0.14, 0.14), Vector3(0, 1.0, side * (width / 2.0 - 0.1)), "wood")
			for i in int(length / 4.0) + 1:
				Models.box(root, Vector3(0.18, 1.1, 0.18), Vector3(-length / 2.0 + i * 4.0, 0.5, side * (width / 2.0 - 0.1)), "wood")


func _props(scenery: Node3D) -> void:
	for p in level.props:
		var y := level.height(p.x, p.z)
		var at := Models.pivot(scenery, Vector3(p.x, y, p.z))
		var flag := "flag_ours" if p.team == 0 else "flag_theirs"
		match p.kind:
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
		5:  # Baum: Krone in Blöcken, Größe wechselt mit der Nummer
			var r := 4.6 + (index * 7 % 5) * 0.35
			var leaf := "leaf" if index % 3 != 0 else "leaf_dark"
			Models.box(scenery, Vector3(r, 3.4, r), Vector3(c.x, floor_y + 5.0, c.z), leaf)
			Models.box(scenery, Vector3(r * 0.65, 1.5, r * 0.65), Vector3(c.x + 0.3, floor_y + 7.3, c.z - 0.2), "leaf")
			Models.box(scenery, Vector3(r * 1.2, 2.0, r * 0.7), Vector3(c.x, floor_y + 4.6, c.z + 0.2), "leaf_dark")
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
			var plane := Models.vehicle(3)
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
func set_goals(done: int, open: int) -> void:
	for i in flags.size():
		var color := "flag_ours" if done & (1 << i) else "flag_theirs"
		var cloth: MeshInstance3D = flags[i].cloth
		cloth.material_override = Models.material(color)
		var ring: MeshInstance3D = flags[i].ring
		ring.material_override = Models.material(color, true)
		ring.visible = ((done | open) & (1 << i)) != 0
