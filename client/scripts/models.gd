class_name Models
extends RefCounted
## Selbst gebaute Blockmodelle. Alles blickt nach -z, Ursprung am Boden.

const Surfaces = preload("res://scripts/surfaces.gd")
const COLORS := {
	"sand": Color("b59c66"), "grass": Color("5f7040"), "rock": Color("77736b"), "water": Color(0.16, 0.36, 0.48, 0.82),
	"concrete": Color("9a9b95"), "wood": Color("7a5636"), "plaster": Color("cfc3a8"), "sandbag": Color("927d57"), "linen": Color("a89263"),
	"boulder": Color("5f5c55"), "roof": Color("7d3f33"), "dark": Color("2b2d2f"), "asphalt": Color("4a4a46"),
	"ally": Color("3f6f9e"), "ally_light": Color("8fb8da"), "enemy": Color("8a3a2e"), "enemy_dark": Color("4b2a26"), "mark": Color("c0261d"),
	"skin": Color("c8956d"), "medic": Color("2f9e57"), "white": Color("eeeeea"), "hull": Color("5d6b4a"),
	"steel": Color("6c747a"), "glass": Color("9fd0e0"), "pane": Color(0.62, 0.82, 0.88, 0.28), "tracer": Color("ffe08a"), "fire": Color("ff8a2a"),
	"stone": Color("8b8a84"), "facade": Color("cbb28b"), "slab": Color("93939a"), "interior": Color("4b4a4b"),
	"tile": Color("9c4636"), "brick": Color("9a6450"), "church": Color("a8a196"), "rust": Color("6b4a3a"), "wall_in": Color("94805f"), "ceiling": Color("dcd8cc"), "chip": Color("a08b6a"), "hole": Color("1d1b1a"), "chip_brick": Color("b98a76"), "chip_stone": Color("7f7a72"), "olive": Color("6b7257"), "brass": Color("c29a48"), "burlap": Color("b3945f"), "corten": Color("6e4636"), "corten_dark": Color("55362b"), "block": Color("9f9e9d"), "iron": Color("38383c"), "rubble": Color("938f89"), "leaf": Color("33691a"), "leaf_dark": Color("285614"), "bush": Color("4a8a24"), "bush_dark": Color("336b19"), "bark": Color("6e5238"), "canvas": Color("5b6440"),
	"smoke": Color("b9b6ae"), "haze": Color(0.55, 0.55, 0.53, 0.5), "soot": Color(0.1, 0.1, 0.1, 0.7), "cloud": Color(0.82, 0.83, 0.82, 0.96), "flag_ours": Color("2f7fd0"), "flag_theirs": Color("b33a2c"), "flag_neutral": Color("8c8c86"), "heal": Color(0.3, 1.0, 0.5, 0.35),
}

static var _materials := {}


## Ein Material je Farbe, von allen Modellen geteilt.
static func material(key: String, unshaded := false) -> StandardMaterial3D:
	var cache := key + ("!" if unshaded else "")
	if not _materials.has(cache):
		var m := StandardMaterial3D.new()
		m.albedo_color = COLORS[key]
		m.resource_name = key
		m.roughness = 1.0
		if COLORS[key].a < 1.0:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		if unshaded:
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_materials[cache] = m
	return _materials[cache]


static func box(parent: Node3D, size: Vector3, at: Vector3, color: String, unshaded := false) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _instance(parent, mesh, at, color, unshaded)


static func cylinder(parent: Node3D, radius: float, length: float, at: Vector3, color: String, sides := 10) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = length
	mesh.radial_segments = sides
	mesh.rings = 0
	return _instance(parent, mesh, at, color, false)


## Runder Stab zwischen zwei Punkten.
static func rod(parent: Node3D, from: Vector3, to: Vector3, radius: float, color: String) -> MeshInstance3D:
	var mi := cylinder(parent, radius, from.distance_to(to), (from + to) / 2.0, color, 8)
	mi.quaternion = Quaternion(Vector3.UP, (to - from).normalized())
	return mi


static var _sack: ArrayMesh


## Gefüllter Sandsack, 1 x 1 x 1: Kissenform mit flachen Seiten und eingezogenen Ecken.
static func sack() -> ArrayMesh:
	if _sack != null:
		return _sack
	var soft := func(v: float, power: float) -> float: return signf(v) * pow(absf(v), power)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	const AROUND := 16
	const UP := 8
	for j in UP + 1:
		for i in AROUND + 1:
			var a := i * TAU / AROUND
			var b := j * PI / UP - PI / 2.0
			var flat: float = soft.call(cos(b), 0.6)
			tool.add_vertex(Vector3(soft.call(cos(a), 0.55) * flat, soft.call(sin(b), 0.8), soft.call(sin(a), 0.55) * flat) * 0.5)
	for j in UP:
		for i in AROUND:
			var k := j * (AROUND + 1) + i
			for index: int in [k, k + 1, k + AROUND + 1, k + 1, k + AROUND + 2, k + AROUND + 1]:
				tool.add_index(index)
	tool.generate_normals()
	tool.set_material(_vertex_color_material())
	_sack = tool.commit()
	return _sack


## Pyramidenstumpf mit kantiger Schattierung: Panzersperren und Schutt.
static func frustum(parent: Node3D, size: Vector3, taper: float, at: Vector3, color: String) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = sqrt(0.5)
	mesh.top_radius = sqrt(0.5) * taper
	mesh.height = 1.0
	mesh.radial_segments = 4
	mesh.rings = 0
	var mi := _instance(parent, mesh, at, color, false)
	mi.basis = Basis.from_scale(size) * Basis(Vector3.UP, PI / 4.0)
	mi.set_meta("flat", true)
	return mi


static func _instance(parent: Node3D, mesh: PrimitiveMesh, at: Vector3, color: String, unshaded: bool) -> MeshInstance3D:
	mesh.material = material(color, unshaded)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = at
	parent.add_child(mi)
	return mi


static var _baked_material: StandardMaterial3D


static func _vertex_color_material() -> StandardMaterial3D:
	if _baked_material == null:
		_baked_material = StandardMaterial3D.new()
		_baked_material.vertex_color_use_as_albedo = true
		_baked_material.vertex_color_is_srgb = true
		_baked_material.roughness = 1.0
	return _baked_material


static var _bricks: StandardMaterial3D


## Ziegelmauerwerk, in Weltkoordinaten aufgetragen: 4 Steine und 12 Lagen je 1,8 m.
static func brick_material() -> StandardMaterial3D:
	if _bricks != null:
		return _bricks
	var rng := RandomNumberGenerator.new()
	rng.seed = 1944
	var image := Image.create(240, 240, false, Image.FORMAT_RGB8)
	image.fill(Color("a39a8c"))
	for row in 12:
		for i in 4:
			var tint := Color("8f4f3c").lerp(Color("6f3a2e"), rng.randf()).lerp(Color("a9674c"), rng.randf() * 0.5)
			for px in range(2, 60):
				for py in range(2, 20):
					var grain := rng.randf_range(0.94, 1.05)
					image.set_pixel((i * 60 + px + (row % 2) * 30) % 240, row * 20 + py, Color(tint.r * grain, tint.g * grain, tint.b * grain))
	image.generate_mipmaps()
	_bricks = StandardMaterial3D.new()
	_bricks.albedo_texture = ImageTexture.create_from_image(image)
	_bricks.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_bricks.uv1_triplanar = true
	_bricks.uv1_world_triplanar = true
	_bricks.uv1_triplanar_sharpness = 20.0
	_bricks.uv1_scale = Vector3.ONE / 1.8
	_bricks.roughness = 1.0
	return _bricks


## Sammelt achsparallele Quader direkt in einem Mesh. Viel schneller als `bake`, weil je
## Quader kein Knoten entsteht; für Maps mit Tausenden Bauteilen.
class Batch:
	const FACES := [
		[Vector3.RIGHT, Vector3.UP, Vector3.BACK], [Vector3.LEFT, Vector3.UP, Vector3.FORWARD],
		[Vector3.UP, Vector3.BACK, Vector3.RIGHT], [Vector3.DOWN, Vector3.FORWARD, Vector3.RIGHT],
		[Vector3.BACK, Vector3.UP, Vector3.LEFT], [Vector3.FORWARD, Vector3.UP, Vector3.RIGHT]]
	var _vertices := PackedVector3Array()
	var _normals := PackedVector3Array()
	var _colors := PackedColorArray()
	var _layers := PackedVector2Array()
	var _indices := PackedInt32Array()

	func box(size: Vector3, at: Vector3, color: String) -> void:
		var half := size / 2.0
		var tint: Color = COLORS[color]
		var tints := PackedColorArray([tint, tint, tint, tint])
		var layer := Surfaces.layer(color)
		var layers := PackedVector2Array([layer, layer, layer, layer])
		for f: Array in FACES:
			var n: Vector3 = f[0]
			var u: Vector3 = f[1] * half
			var v: Vector3 = f[2] * half
			var c := at + n * half
			var base := _vertices.size()
			_vertices.append_array(PackedVector3Array([c - u - v, c + u - v, c + u + v, c - u + v]))
			_normals.append_array(PackedVector3Array([n, n, n, n]))
			_colors.append_array(tints)
			_layers.append_array(layers)
			# Godot zeichnet Dreiecke im Uhrzeigersinn; die Achsen der Seiten sind gemischt orientiert.
			if (f[1] as Vector3).cross(f[2]).dot(n) > 0.0:
				_indices.append_array(PackedInt32Array([base, base + 2, base + 1, base, base + 3, base + 2]))
			else:
				_indices.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))

	## Unregelmäßiges Vieleck auf einer Wand; `u` und `v` spannen die Wandfläche auf.
	func splat(at: Vector3, n: Vector3, u: Vector3, v: Vector3, radius: float, color: String, rng: RandomNumberGenerator, sides := 7) -> void:
		var base := _vertices.size()
		var tint: Color = COLORS[color]
		var turn := rng.randf() * TAU
		_vertices.append(at)
		for i in sides:
			var a := turn + i * TAU / sides
			var r := radius * rng.randf_range(0.65, 1.15)
			_vertices.append(at + u * cos(a) * r + v * sin(a) * r)
		for i in sides + 1:
			_normals.append(n)
			_colors.append(tint)
			_layers.append(Surfaces.layer(color))
		var flip := u.cross(v).dot(n) > 0.0
		for i in sides:
			var p := base + 1 + i
			var q := base + 1 + (i + 1) % sides
			_indices.append_array(PackedInt32Array([base, q, p] if flip else [base, p, q]))

	func commit(parent: Node3D, material: Material = null) -> void:
		if _vertices.is_empty():
			return
		var data := []
		data.resize(Mesh.ARRAY_MAX)
		data[Mesh.ARRAY_VERTEX] = _vertices
		data[Mesh.ARRAY_NORMAL] = _normals
		data[Mesh.ARRAY_COLOR] = _colors
		data[Mesh.ARRAY_TEX_UV] = _layers
		data[Mesh.ARRAY_INDEX] = _indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
		mesh.surface_set_material(0, material if material != null else Surfaces.baked())
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		parent.add_child(mi)


## Fasst alle undurchsichtigen, beleuchteten Teile unter `root` zu einem Mesh mit
## Vertexfarben zusammen (ein Draw Call statt eines je Quader). Teilbäume in
## `keep` bleiben eigenständig, weil sie sich bewegen. `textured` legt Pixeltexturen auf.
static func bake(root: Node3D, keep: Array = [], textured := false) -> void:
	var parts: Array = []
	_collect(root, Transform3D.IDENTITY, keep, parts)
	if not textured:
		_bake_parts(root, parts, false, null)
		return
	# Laub kommt in ein eigenes, beidseitiges Netz mit Lücken (Surfaces.foliage), der Rest bleibt deckend.
	var solid: Array = []
	var leaves: Array = []
	for part: Array in parts:
		var mi: MeshInstance3D = part[0]
		var mat: StandardMaterial3D = mi.material_override if mi.material_override != null else (mi.mesh as PrimitiveMesh).material
		(leaves if Surfaces.is_foliage(mat.resource_name) else solid).append(part)
	_bake_parts(root, solid, true, null)
	_bake_parts(root, leaves, true, Surfaces.foliage())


static func _bake_parts(root: Node3D, parts: Array, textured: bool, material: Material) -> void:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var layers := PackedVector2Array()
	var indices := PackedInt32Array()
	for part: Array in parts:
		var mi: MeshInstance3D = part[0]
		var xf: Transform3D = part[1]
		var mesh := mi.mesh as PrimitiveMesh
		var mat: StandardMaterial3D = mi.material_override if mi.material_override != null else mesh.material
		var layer := Surfaces.layer(mat.resource_name)
		var arrays := mesh.get_mesh_arrays()
		var base := vertices.size()
		if mi.has_meta("flat"):
			# Eigene Ecken je Dreieck, sonst wirken die Kanten rund.
			var source: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			for i in range(0, order.size(), 3):
				var a := xf * source[order[i]]
				var b := xf * source[order[i + 1]]
				var c := xf * source[order[i + 2]]
				var normal := (c - a).cross(b - a).normalized()
				if normal == Vector3.ZERO:
					continue
				for v: Vector3 in [a, b, c]:
					indices.append(vertices.size())
					vertices.append(v)
					normals.append(normal)
					colors.append(mat.albedo_color)
					layers.append(layer)
			mi.get_parent().remove_child(mi)
			mi.free()
			continue
		for v: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
			vertices.append(xf * v)
		for n: Vector3 in arrays[Mesh.ARRAY_NORMAL]:
			normals.append((xf.basis * n).normalized())
			colors.append(mat.albedo_color)
			layers.append(layer)
		for i: int in arrays[Mesh.ARRAY_INDEX]:
			indices.append(base + i)
		mi.get_parent().remove_child(mi)
		mi.free()
	if vertices.is_empty():
		return
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = vertices
	data[Mesh.ARRAY_NORMAL] = normals
	data[Mesh.ARRAY_COLOR] = colors
	if textured:
		data[Mesh.ARRAY_TEX_UV] = layers
	data[Mesh.ARRAY_INDEX] = indices
	var baked := ArrayMesh.new()
	baked.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	baked.surface_set_material(0, material if material != null else (Surfaces.baked() if textured else _vertex_color_material()))
	var out := MeshInstance3D.new()
	out.mesh = baked
	root.add_child(out)


static func _collect(node: Node3D, xf: Transform3D, keep: Array, parts: Array) -> void:
	for child in node.get_children():
		if not child is Node3D or keep.has(String(child.name)):
			continue
		var at: Transform3D = xf * (child as Node3D).transform
		if child is MeshInstance3D and (child as MeshInstance3D).mesh is PrimitiveMesh:
			var mi := child as MeshInstance3D
			var mat: StandardMaterial3D = mi.material_override if mi.material_override != null else (mi.mesh as PrimitiveMesh).material
			if mat.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and mat.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED:
				parts.append([mi, at])
		_collect(child as Node3D, at, keep, parts)


static func pivot(parent: Node3D, at: Vector3, node_name := "") -> Node3D:
	var n := Node3D.new()
	n.position = at
	if not node_name.is_empty():
		n.name = node_name
	parent.add_child(n)
	return n


# Das Kameramodell bleibt bei gleichem Bildwinkel vor der nächsten Deckung.
const VIEW_SCALE := 0.34
const SIGHT_HEIGHT := 0.096


static func gun_position(ads_blend: float, recoil: float) -> Vector3:
	var hip := Vector3(0.2, -0.17, -0.42)
	var aimed := Vector3(0, -SIGHT_HEIGHT, -0.38)
	return (hip.lerp(aimed, ads_blend) + Vector3.BACK * recoil * 0.4) * VIEW_SCALE


## Mündung der Waffe in der Hand; Maße wie in tools/make_weapons.py.
static func muzzle_offset(cls: int, slot := 0) -> Vector3:
	if slot == 1:
		return Vector3(0, 0.07, -0.22) * VIEW_SCALE
	if slot > 1:
		return (LAUNCHER_VIEW + LAUNCHER_TIP) * VIEW_SCALE if cls == 3 and slot == 3 else Vector3(0, 0.02, -0.4) * VIEW_SCALE
	match cls:
		1: return Vector3(0, 0.0, -0.98) * VIEW_SCALE
		2: return Vector3(0, 0.03, -0.4) * VIEW_SCALE
		3: return Vector3(0, 0.01, -0.5) * VIEW_SCALE
		_: return Vector3(0, -0.024, -0.56) * VIEW_SCALE


## Modelle aus tools/make_weapons.py: Lauf nach -z, Ursprung am Abzug, Visierlinie auf SIGHT_HEIGHT.
const GUNS := [
	preload("res://models/waffen/sturmgewehr.glb"),
	preload("res://models/waffen/scharfschuetzengewehr.glb"),
	preload("res://models/waffen/maschinenpistole.glb"),
	preload("res://models/waffen/karabiner.glb"),
]
const PISTOL := preload("res://models/waffen/pistole.glb")
const LAUNCHER := preload("res://models/waffen/raketenwerfer.glb")
const ROCKET := preload("res://models/waffen/rakete.glb")
const GRENADE := preload("res://models/waffen/granate.glb")
const SMOKE := preload("res://models/waffen/rauchgranate.glb")
const AMMO := preload("res://models/waffen/munitionskiste.glb")
const CLAYMORE := preload("res://models/waffen/claymore.glb")
const SENSOR := preload("res://models/waffen/bewegungsmelder.glb")
const PADDLE := preload("res://models/waffen/defibrillator.glb")
const TORCH := preload("res://models/waffen/schweissgeraet.glb")  # aus tools/make_torch.py


static func _place(parent: Node3D, scene: PackedScene, at := Vector3.ZERO, size := 1.0) -> Node3D:
	var n: Node3D = scene.instantiate()
	n.position = at
	n.scale = Vector3.ONE * size
	parent.add_child(n)
	return n


## Waffenmodell; Ursprung am Abzug.
static func weapon(parent: Node3D, cls: int, at: Vector3, first_person := false, slot := 0) -> Node3D:
	var g := pivot(parent, at, "Weapon")
	if slot > 0:
		_held(g, cls, slot, first_person)
	else:
		_place(g, GUNS[cls])
		if first_person and cls == 0:
			# Leuchtkorn zwischen den Backen des Korns.
			box(g, Vector3(0.004, 0.014, 0.004), Vector3(0, SIGHT_HEIGHT - 0.007, -0.29), "fire", true)
	if first_person:
		bake(g)
		g.scale = Vector3.ONE * VIEW_SCALE
		# Direkt vor dem Auge immer das volle Netz, nie die vereinfachte Fernstufe.
		for part: GeometryInstance3D in g.find_children("*", "GeometryInstance3D", true, false):
			part.lod_bias = 100.0
	return g


## Pistole oder Ausrüstung in der Hand.
static func _held(g: Node3D, cls: int, slot: int, first_person: bool) -> void:
	if slot == 1:
		_place(g, PISTOL)
		return
	# Werfen und Ablegen: verkleinert, damit die Sicht frei bleibt.
	var at := Vector3(0.03, -0.1, -0.1)
	match cls * 2 + slot - 2:
		0:
			_place(g, GRENADE, at, 0.7)
		1:
			_place(g, AMMO, at, 0.3)
		2:
			_place(g, CLAYMORE, at, 0.6)
		3:
			_place(g, SENSOR, at, 0.5)
		4:  # Defibrillator: ein Handgerät je Hand, die Platte zeigt nach vorn
			# Vor dem Auge mittig statt an der rechten Hüfte wie die Gewehre.
			var middle := -gun_position(0.0, 0.0).x / VIEW_SCALE if first_person else 0.0
			for side: float in [-1.0, 1.0]:
				_place(g, PADDLE, Vector3(middle + side * PADDLE_GAP, 0, -0.2)).basis = Basis(Vector3.BACK, -PI / 2) * Basis(Vector3.RIGHT, PI / 2)
		5:
			_place(g, SMOKE, at, 0.7)
		6:
			var torch := _place(g, TORCH, Vector3.ZERO, 1.2)
			if first_person:  # eingedreht, sonst verdeckt die Flasche die Düse
				torch.position = Vector3(0.02, -0.05, -0.1)
				torch.rotation.y = 0.45
		7:
			# Auf der rechten Schulter: vor dem Auge läuft das Rohr seitlich am Kopf vorbei.
			_place(g, LAUNCHER, LAUNCHER_VIEW if first_person else LAUNCHER_AT - WEAPON_AT, 1.0 if first_person else 0.9)


## Was in der Welt liegt oder fliegt; Typen wie in server/src/sim/gear.rs.
## Gelegte Geräte der Bots tragen eine rote Marke, damit man sie von eigenen unterscheidet.
static func device(kind: int, enemy := false) -> Node3D:
	var root := Node3D.new()
	if enemy and kind in [4, 5, 6]:  # Markierung über gegnerischen Kisten, Minen und Sensoren
		box(root, Vector3(0.14, 0.14, 0.14), Vector3(0, 0.75, 0), "enemy", true)
		box(root, Vector3(0.03, 0.7, 0.03), Vector3(0, 0.35, 0), "dark")
	match kind:
		0:
			_place(root, GRENADE)
		1:
			_place(root, SMOKE)
		2:  # Rauchwolke aus mehreren Kugeln, wächst beim Erscheinen
			for at: Vector3 in [Vector3(0, 1.4, 0), Vector3(2.2, 1.2, 0.6), Vector3(-2.0, 1.3, 0.9), Vector3(0.5, 1.2, -2.2), Vector3(-0.6, 1.1, 2.3), Vector3(0.3, 3.0, 0.2)]:
				var ball := SphereMesh.new()
				ball.radius = 2.2
				ball.height = 4.2
				ball.radial_segments = 14
				ball.rings = 7
				_instance(root, ball, at, "cloud", true)
			root.scale = Vector3.ONE * 0.1
		3:
			_place(root, ROCKET)
			box(root, Vector3(0.1, 0.1, 0.08), Vector3(0, 0, 0.28), "fire", true)
			return root
		7:  # Fliegerbombe, Nase nach -z; Leitwerk als Kreuz am Heck
			box(root, Vector3(0.34, 0.34, 1.0), Vector3(0, 0, 0), "dark")
			box(root, Vector3(0.24, 0.24, 0.22), Vector3(0, 0, -0.6), "steel")
			box(root, Vector3(0.36, 0.06, 0.06), Vector3(0, 0, -0.2), "brass")
			box(root, Vector3(0.7, 0.04, 0.26), Vector3(0, 0, 0.58), "steel")
			box(root, Vector3(0.04, 0.7, 0.26), Vector3(0, 0, 0.58), "steel")
		4:
			_place(root, AMMO)
		5:
			_place(root, CLAYMORE)
		8, 9, 10, 11:  # liegende Hauptwaffe, auf der Seite, dazu ein heller Rahmen zum Finden
			var lying := weapon(root, kind - 8, Vector3(0, 0.06, 0))
			lying.rotation = Vector3(0, 0.6, PI / 2.0)
			box(root, Vector3(0.9, 0.02, 0.06), Vector3(0, 0.01, 0.35), "brass")
			box(root, Vector3(0.9, 0.02, 0.06), Vector3(0, 0.01, -0.35), "brass")
			return root
		_:
			_place(root, SENSOR)
	bake(root)
	return root


const SoldierRig := preload("res://scripts/soldier_rig.gd")
const MEDIC_PACK := preload("res://models/rucksack_medic.glb")
const ENGINEER_PACK := preload("res://models/rucksack_mechaniker.glb")
const WEAPON_AT := Vector3(0.12, 1.2, -0.4)
const PADDLE_GAP := 0.17
## Werfer vor dem Auge, an der Figur und seine Mündung (im Modell).
const LAUNCHER_VIEW := Vector3(0.16, 0.0, -0.08)
const LAUNCHER_AT := Vector3(0.36, 1.45, -0.2)
const LAUNCHER_TIP := Vector3(0, 0.07, -0.6)


## Geriggte Figur. Gegner tragen Rostrot, die Klassen erkennt man auf beiden Seiten am Rucksack (Sanitäter, Mechaniker) und an der Waffe.
static func soldier(bot: bool, cls: int, rocket: bool, slot := 0, armed := true) -> Node3D:
	var root := Node3D.new()
	var body := SoldierRig.new()
	root.add_child(body)
	body.build(COLORS["enemy"] if bot else null)
	var gear := pivot(body.upper, Vector3.ZERO, "Gear")
	if rocket and slot != 3:
		_place(gear, LAUNCHER, Vector3(0.12, 1.25, 0.66), 0.9).rotation = Vector3(PI / 2, 0, 0.5)
	match cls:
		2, 3:
			var pack: Node3D = (MEDIC_PACK if cls == 2 else ENGINEER_PACK).instantiate()
			pack.scale = Vector3.ONE * 0.72
			pack.position = Vector3(0, 0.76, 0.38)
			body.upper.add_child(pack)
	if armed:
		body.weapon = pivot(body.upper, Vector3.ZERO, "Weapon")
		weapon(body.weapon, cls, WEAPON_AT, false, slot)
		bake(body.weapon)
	bake(gear)
	var grip := WEAPON_AT + Vector3(0, -0.05, 0.04)
	var front := Vector3(-0.02, -0.02, -0.26)
	if slot == 1:
		front = Vector3(-0.05, -0.05, 0.0)
	elif cls == 2 and slot == 2:
		grip += Vector3(PADDLE_GAP, 0.05, -0.12)
		front = Vector3(-PADDLE_GAP, 0.0, -0.12)
	elif cls == 3 and slot == 3:
		grip = LAUNCHER_AT + Vector3(0, -0.11, 0.05)
		front = LAUNCHER_AT + Vector3(0, -0.11, -0.13) - WEAPON_AT
	elif slot > 1:
		front = Vector3(-0.1, -0.06, -0.06)
	if armed:
		body.hold(grip, WEAPON_AT + front)
	else:
		body.hold(Vector3(0.22, 1.1, -0.42), Vector3(-0.22, 1.1, -0.42))
	return root


## Fallschirm über einer Figur; der Ursprung liegt an ihren Füßen.
static func parachute(enemy: bool) -> Node3D:
	var root := Node3D.new()
	for i in 7:
		var a := (i - 3) * 0.3
		var panel := box(root, Vector3(0.85, 0.1, 2.3 - absf(i - 3) * 0.28), Vector3(sin(a) * 2.6, 3.3 + cos(a) * 2.4, 0), ("enemy" if enemy else "canvas") if i % 2 == 0 else "white")
		panel.rotation.z = -a
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			var from := Vector3(x * 0.24, 1.5, 0.1)
			var way := Vector3(x * 2.0, 4.85, z * 0.7) - from
			var line := box(root, Vector3(0.025, way.length(), 0.025), from + way / 2.0, "white")
			line.quaternion = Quaternion(Vector3.UP, way.normalized())
	bake(root)
	return root


## Eigener Arm beim Schwimmen, vom Ellbogen (Ursprung) nach vorn.
static func swim_arm() -> Node3D:
	var root := Node3D.new()
	box(root, Vector3(0.12, 0.12, 1.1), Vector3(0, 0, 0.05), "hull")
	box(root, Vector3(0.11, 0.07, 0.2), Vector3(0, 0, -0.58), "skin")
	return root


## Eine Lage des Kreuzerrumpfs, vorn (-z) in Stufen spitz wie das Deck (LevelData.half_width_at).
static func _cruiser_layer(body: Node3D, length: float, width: float, y: float, h: float, color: String, bow: float) -> void:
	var straight := length - bow
	box(body, Vector3(width, h, straight), Vector3(0, y, bow / 2.0), color)
	var steps := int(ceil(bow / 1.2))
	for i in steps:
		var a := length / 2.0 - straight - bow * i / steps
		var b := length / 2.0 - straight - bow * (i + 1) / steps
		var w := width * (1.0 - (i + 0.5) / steps)
		box(body, Vector3(maxf(w, 0.2), h, a - b), Vector3(0, y, (a + b) / 2.0), color)


## Kreuzer, 58 × 16 m, Mitte auf Deckhöhe, Bug nach -z. Aufbauten wie footprint_parts(8) im Server.
static func _cruiser(body: Node3D) -> void:
	var length := 58.0
	var width := 16.0
	var bow := length * LevelData.BOW_SHARE
	_cruiser_layer(body, length, width, -0.25, 0.5, "steel", bow)
	_cruiser_layer(body, length - 0.4, width - 0.4, -1.45, 2.0, "steel", bow)
	_cruiser_layer(body, length - 0.6, width - 0.6, -2.72, 1.0, "enemy_dark", bow)
	_cruiser_layer(body, length * 0.93, width * 0.86, -3.9, 1.8, "dark", bow * 0.93)
	for side: float in [-1.0, 1.0]:
		box(body, Vector3(0.16, 0.035, length - 2 - bow), Vector3(side * (width / 2 - 0.85), 0.02, bow / 2.0), "white")
		box(body, Vector3(0.17, 0.75, 17), Vector3(side * (width / 2 - 0.3), 0.37, 6.0), "steel")
	# Brücke, Brückenhaus mit Fenstern, Schornstein, Mast, Ankerspill
	box(body, Vector3(8.0, 4.5, 11.6), Vector3(0, 2.25, 3.48), "stone")
	box(body, Vector3(5.12, 2.5, 3.0), Vector3(0, 5.75, 1.98), "steel")
	box(body, Vector3(4.6, 0.7, 0.06), Vector3(0, 6.2, 0.47), "dark")
	for i in 4:
		box(body, Vector3(1.3, 0.8, 0.06), Vector3(-2.4 + i * 1.6, 3.0, -2.35), "dark")
	box(body, Vector3(3.0, 8.5, 3.0), Vector3(0, 4.25, 11.6), "stone")
	box(body, Vector3(3.2, 0.5, 3.2), Vector3(0, 8.3, 11.6), "dark")
	box(body, Vector3(0.6, 12.0, 0.6), Vector3(0, 6.0, -4.64), "steel")
	box(body, Vector3(5.0, 0.2, 0.2), Vector3(0, 10.5, -4.64), "steel")
	box(body, Vector3(3.2, 1.0, 1.6), Vector3(0, 0.5, -24.0), "steel")
	# Zwei Türme: vorn und achtern, Rohre zeigen in Ruhe nach außen; der Client dreht "Turret" und "Turret2".
	for n in 2:
		var at := -16.0 if n == 0 else 18.56
		var turret := pivot(body, Vector3(0, 0, at), "Turret" if n == 0 else "Turret2")
		box(turret, Vector3(4.2, 1.8, 4.2), Vector3(0, 0.9, 0), "steel")
		box(turret, Vector3(3.4, 0.4, 3.0), Vector3(0, 1.95, 0.2), "dark")
		var gun := pivot(turret, Vector3(0, 1.3, -1.6), "Gun")
		for side: float in [-0.5, 0.5]:
			box(gun, Vector3(0.32, 0.32, 5.0), Vector3(side, 0, -2.5), "dark")


## `plane_model` wählt für Flugzeuge das Modell der Map ("jaeger", sonst Doppeldecker).
## `livery`: "ally", "enemy" oder "neutral" (Anstrich der Flugzeuge).
static func vehicle(kind: int, plane_model := "", livery := "ally") -> Node3D:
	if kind == 3 and plane_model == "jaeger":
		return load("res://scripts/fighter.gd").build(livery)
	var root := Node3D.new()
	var body := pivot(root, Vector3.ZERO, "Body")
	if kind == 8:
		_cruiser(body)
		bake(body, ["Turret", "Turret2"], true)
		for name in ["Turret", "Turret2"]:
			var t := body.get_node(name) as Node3D
			bake(t, ["Gun"], true)
			bake(t.get_node("Gun"), [], true)
		return root
	match kind:
		0:  # Landungsboot: flacher Rumpf, Bugklappe, Bordwände
			box(body, Vector3(3.2, 0.5, 7.0), Vector3(0, 0.15, 0), "steel")
			box(body, Vector3(0.2, 1.0, 6.4), Vector3(-1.55, 0.9, 0.2), "hull")
			box(body, Vector3(0.2, 1.0, 6.4), Vector3(1.55, 0.9, 0.2), "hull")
			var ramp := box(body, Vector3(2.9, 1.4, 0.18), Vector3(0, 0.9, -3.5), "hull")
			ramp.rotation.x = -0.25
			for side: float in [-1.0, 1.0]:
				box(body, Vector3(0.9, 0.25, 2.9), Vector3(1.0 * side, 0.525, 0.2), "steel")
				box(body, Vector3(0.42, 0.38, 2.5), Vector3(0.97 * side, 0.84, 0.4), "wood")
			box(body, Vector3(1.6, 0.7, 0.5), Vector3(0, 0.75, 3.2), "hull")
			box(body, Vector3(0.9, 1.0, 0.25), Vector3(0, 0.9, 1.87), "hull")
			box(body, Vector3(0.6, 0.06, 0.1), Vector3(0, 1.45, 1.98), "dark")
			cylinder(body, 0.07, 1.1, Vector3(0, 0.95, -1.8), "steel", 8)
			var mount := pivot(body, Vector3(0, 1.6, -1.8), "Turret")
			var gun := pivot(mount, Vector3.ZERO, "Gun")
			box(gun, Vector3(0.16, 0.2, 0.7), Vector3(0, 0, -0.05), "dark")
			box(gun, Vector3(0.07, 0.07, 1.0), Vector3(0, 0.03, -0.85), "steel")
			box(gun, Vector3(0.22, 0.2, 0.26), Vector3(0.18, -0.02, -0.1), "hull")
			box(gun, Vector3(0.5, 0.05, 0.05), Vector3(0, -0.05, 0.32), "dark")
		1:  # Panzer
			for side in [-1.0, 1.0]:
				box(body, Vector3(0.8, 0.8, 5.0), Vector3(1.4 * side, 0.4, 0), "dark")
				for i in 5:
					var wheel := cylinder(body, 0.36, 0.84, Vector3(1.4 * side, 0.36, -1.9 + i * 0.95), "steel", 8)
					wheel.rotation.z = PI / 2.0
			box(body, Vector3(2.4, 0.7, 4.6), Vector3(0, 0.95, 0), "hull")
			var turret := pivot(body, Vector3(0, 1.3, 0.2), "Turret")
			# Der Turm sitzt direkt auf dem Wannendeck (Oberkante 1,3 m), die Luke auf dem Turmdach.
			box(turret, Vector3(2.0, 0.8, 2.2), Vector3(0, 0.4, 0), "hull")
			box(turret, Vector3(0.6, 0.25, 0.6), Vector3(0.4, 0.92, 0.3), "dark")
			var gun := pivot(turret, Vector3(0, 0.5, -1.0), "Gun")
			box(gun, Vector3(0.24, 0.24, 2.8), Vector3(0, 0, -1.4), "steel")
			box(gun, Vector3(0.34, 0.34, 0.4), Vector3(0, 0, -2.7), "dark")
		2:  # Hubschrauber
			box(body, Vector3(1.9, 0.2, 3.8), Vector3(0, 0.45, -0.4), "hull")
			box(body, Vector3(1.8, 0.45, 0.4), Vector3(0, 0.73, -2.1), "hull")
			box(body, Vector3(0.8, 0.12, 0.25), Vector3(0, 0.98, -1.85), "dark")
			box(body, Vector3(1.7, 1.05, 0.04), Vector3(0, 1.47, -2.0), "pane")
			box(body, Vector3(0.45, 0.38, 0.42), Vector3(0, 0.74, -0.95), "dark")
			box(body, Vector3(0.45, 0.7, 0.08), Vector3(0, 1.1, -0.66), "dark")
			for side: float in [-1.0, 1.0]:
				box(body, Vector3(0.08, 1.1, 0.08), Vector3(0.88 * side, 1.47, -1.85), "hull")
				box(body, Vector3(0.45, 0.38, 0.42), Vector3(0.6 * side, 0.74, 0.15), "dark")
			box(body, Vector3(1.9, 1.5, 0.9), Vector3(0, 1.3, 0.9), "hull")
			box(body, Vector3(1.9, 0.25, 3.2), Vector3(0, 2.1, -0.3), "hull")
			box(body, Vector3(0.4, 0.4, 3.6), Vector3(0, 1.5, 3.0), "hull")
			box(body, Vector3(0.1, 1.3, 0.6), Vector3(0, 2.0, 4.6), "enemy")
			for side in [-1.0, 1.0]:
				box(body, Vector3(0.12, 0.12, 3.4), Vector3(0.9 * side, 0.06, -0.2), "dark")
				box(body, Vector3(0.1, 0.45, 0.1), Vector3(0.9 * side, 0.25, -0.9), "dark")
				box(body, Vector3(0.1, 0.45, 0.1), Vector3(0.9 * side, 0.25, 0.8), "dark")
			var rotor := pivot(body, Vector3(0, 2.45, -0.2), "Rotor")
			box(rotor, Vector3(8.0, 0.06, 0.3), Vector3.ZERO, "dark")
			box(rotor, Vector3(0.3, 0.06, 8.0), Vector3.ZERO, "dark")
			var tail := pivot(body, Vector3(0.3, 1.6, 4.6), "TailRotor")
			box(tail, Vector3(0.05, 1.5, 0.14), Vector3.ZERO, "dark")
			box(body, Vector3(0.12, 0.12, 0.9), Vector3(0, 0.4, -2.6), "dark")
		5, 6:
			cylinder(body, 1.4, 0.35, Vector3(0, 0.18, 0), "dark", 10)
			cylinder(body, 0.9, 0.95, Vector3(0, 0.65, 0), "steel", 10)
			var turret := pivot(body, Vector3(0, 1.05, 0), "Turret")
			box(turret, Vector3(0.9, 0.14, 1.2), Vector3(0, -0.75, 1.25), "dark")
			box(turret, Vector3(1.8, 0.65, 1.55), Vector3(0, 0.3, 0.18), "hull")
			var gun := pivot(turret, Vector3(0, 0.65, 0), "Gun")
			if kind == 5:
				box(gun, Vector3(0.35, 0.35, 3.7), Vector3(0, 0, -1.85), "steel")
				box(gun, Vector3(0.52, 0.52, 0.45), Vector3(0, 0, -3.55), "dark")
			else:
				for side: float in [-0.38, 0.38]:
					box(gun, Vector3(0.2, 0.2, 2.8), Vector3(side, 0, -1.4), "steel")
		7:  # Schweres MG mit Wassermantel auf Dreibein, daneben die Munitionskiste
			var head := Vector3(0, 1.02, 0)
			for foot: Vector3 in [Vector3(-0.62, 0.04, -0.5), Vector3(0.62, 0.04, -0.5), Vector3(0, 0.04, 0.72)]:
				rod(body, head, foot, 0.035, "olive")
				cylinder(body, 0.09, 0.05, foot - Vector3(0, 0.015, 0), "olive", 8)
			rod(body, Vector3(-0.3, 0.55, -0.24), Vector3(0.3, 0.55, -0.24), 0.018, "olive")
			cylinder(body, 0.09, 0.2, Vector3(0, 1.0, 0), "olive", 10)
			box(body, Vector3(0.52, 0.28, 0.24), Vector3(0.78, 0.14, 0.05), "white")
			box(body, Vector3(0.55, 0.05, 0.27), Vector3(0.78, 0.3, 0.05), "slab")
			box(body, Vector3(0.14, 0.03, 0.03), Vector3(0.78, 0.34, 0.05), "dark")
			var mount := pivot(body, Vector3(0, 1.25, 0), "Turret")
			for side in [-1.0, 1.0]:
				box(mount, Vector3(0.03, 0.22, 0.14), Vector3(0.11 * side, -0.08, 0), "olive")
			# Patronengurt: hängt rechts aus dem Gehäuse zur Kiste hinunter
			for i in 15:
				var f := i / 14.0
				var at := Vector3(0.13 + 0.16 * sin(f * PI * 0.8), -0.02 - f * 0.86, -0.04 - 0.05 * f)
				box(mount, Vector3(0.022, 0.048, 0.15), at, "burlap")
				box(mount, Vector3(0.034, 0.026, 0.2), at, "brass")
			var mg := pivot(mount, Vector3.ZERO, "Gun")
			box(mg, Vector3(0.15, 0.2, 0.56), Vector3(0, -0.01, 0.1), "dark")
			box(mg, Vector3(0.17, 0.05, 0.34), Vector3(0, 0.1, 0.06), "iron")
			box(mg, Vector3(0.24, 0.07, 0.13), Vector3(0.02, 0.05, -0.04), "iron")
			for part: Array in [[0.085, 0.72, -0.54, "iron"], [0.096, 0.05, -0.2, "dark"], [0.096, 0.05, -0.88, "dark"], [0.036, 0.16, -0.97, "dark"], [0.058, 0.05, -1.04, "dark"]]:
				cylinder(mg, part[0], part[1], Vector3(0, 0, part[2]), part[3], 14).rotation.x = PI / 2.0
			box(mg, Vector3(0.012, 0.07, 0.012), Vector3(0, 0.12, -0.86), "dark")
			box(mg, Vector3(0.07, 0.09, 0.012), Vector3(0, 0.165, 0.2), "dark")
			for side in [-1.0, 1.0]:
				cylinder(mg, 0.022, 0.15, Vector3(0.07 * side, -0.01, 0.46), "wood", 8)
				box(mg, Vector3(0.03, 0.02, 0.1), Vector3(0.07 * side, 0.07, 0.42), "dark")
				box(mg, Vector3(0.03, 0.02, 0.1), Vector3(0.07 * side, -0.09, 0.42), "dark")
		4:  # Flak: Zwillingsgeschütz auf drehbarer Lafette
			cylinder(body, 0.8, 0.25, Vector3(0, 0.12, 0), "steel", 10)
			var mount := pivot(body, Vector3(0, 0.25, 0), "Turret")
			for side in [-1.0, 1.0]:
				box(mount, Vector3(0.16, 0.8, 0.7), Vector3(0.62 * side, 0.4, 0), "hull")
			box(mount, Vector3(0.7, 0.12, 0.7), Vector3(0, 0.06, 0.7), "dark")
			var guns := pivot(mount, Vector3(0, 0.65, 0), "Gun")
			box(guns, Vector3(1.0, 0.42, 0.9), Vector3.ZERO, "hull")
			for side in [-0.32, 0.32]:
				box(guns, Vector3(0.14, 0.14, 2.8), Vector3(side, 0.05, -1.7), "dark")
				box(guns, Vector3(0.2, 0.2, 0.35), Vector3(side, 0.05, -3.0), "steel")
				box(guns, Vector3(0.18, 0.4, 0.3), Vector3(side, 0.35, 0.1), "steel")
		_:  # Flugzeug: Doppeldecker-Silhouette
			box(body, Vector3(0.9, 0.9, 4.6), Vector3(0, 1.1, 0.2), "hull")
			# Offenes Cockpit: Rand und Windschutz um den Piloten.
			for side: float in [-1.0, 1.0]:
				box(body, Vector3(0.08, 0.1, 1.0), Vector3(0.38 * side, 1.59, 0.85), "dark")
				box(body, Vector3(0.84, 0.1, 0.08), Vector3(0, 1.59, 0.85 + 0.5 * side), "dark")
			box(body, Vector3(0.6, 0.3, 0.03), Vector3(0, 1.75, 0.36), "pane")
			box(body, Vector3(7.6, 0.14, 1.3), Vector3(0, 0.95, -0.4), "linen")
			box(body, Vector3(7.6, 0.14, 1.3), Vector3(0, 2.0, -0.5), "linen")
			for side in [-1.0, 1.0]:
				box(body, Vector3(0.1, 1.05, 0.1), Vector3(2.6 * side, 1.48, -0.4), "wood")
				cylinder(body, 0.3, 0.14, Vector3(0.9 * side, 0.3, -0.9), "dark", 8).rotation.z = PI / 2.0
				box(body, Vector3(0.08, 0.7, 0.08), Vector3(0.6 * side, 0.6, -0.9), "dark")
			box(body, Vector3(2.8, 0.1, 0.8), Vector3(0, 1.2, 2.4), "linen")
			box(body, Vector3(0.1, 1.1, 0.9), Vector3(0, 1.8, 2.4), {"ally": "ally", "enemy": "enemy"}.get(livery, "olive"))
			var prop := pivot(body, Vector3(0, 1.1, -2.2), "Prop")
			box(prop, Vector3(2.1, 0.16, 0.06), Vector3.ZERO, "dark")
			box(prop, Vector3(0.3, 0.3, 0.2), Vector3.ZERO, "steel")
	bake(body, ["Turret", "Rotor", "TailRotor", "Prop"], true)
	var turned := body.get_node_or_null("Turret") as Node3D
	if turned != null:
		bake(turned, ["Gun"], true)
		bake(turned.get_node("Gun"), [], true)
	return root


static func flag(parent: Node3D, at: Vector3, radius: float) -> Dictionary:
	var root := pivot(parent, at)
	cylinder(root, 0.08, 6.0, Vector3(0, 3.0, 0), "steel", 6)
	var cloth := box(root, Vector3(1.8, 1.1, 0.06), Vector3(0.95, 5.4, 0), "flag_theirs")
	var ring := TorusMesh.new()
	ring.inner_radius = radius - 0.25
	ring.outer_radius = radius
	ring.rings = 48
	ring.ring_segments = 6
	ring.material = material("flag_theirs", true)
	var mi := MeshInstance3D.new()
	mi.mesh = ring
	mi.position = Vector3(0, 0.05, 0)
	mi.scale = Vector3(1, 0.3, 1)
	root.add_child(mi)
	return {"cloth": cloth, "ring": mi}
