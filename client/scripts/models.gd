class_name Models
extends RefCounted
## Selbst gebaute Blockmodelle. Alles blickt nach -z, Ursprung am Boden.

const Surfaces = preload("res://scripts/surfaces.gd")
const COLORS := {
	"sand": Color("b59c66"), "grass": Color("5f7040"), "turf": Color("437829"), "rock": Color("77736b"), "water": Color(0.16, 0.36, 0.48, 0.82),
	"concrete": Color("9a9b95"), "wood": Color("7a5636"), "deck_wood": Color("6a6156"), "flight_deck": Color("4c5054"), "plaster": Color("cfc3a8"), "sandbag": Color("927d57"), "linen": Color("a89263"),
	"boulder": Color("5f5c55"), "roof": Color("7d3f33"), "dark": Color("2b2d2f"), "asphalt": Color("4a4a46"),
	"ally": Color("3f6f9e"), "ally_light": Color("8fb8da"), "enemy": Color("8a3a2e"), "enemy_dark": Color("4b2a26"), "mark": Color("c0261d"), "camo_snow": Color("e4ebf0"), "camo_sand": Color("c9a96c"), "camo_urban": Color("878d86"),
	"lamp_open": Color("4be06a"), "lamp_shut": Color("d0392b"), "skin": Color("c8956d"), "medic": Color("2f9e57"), "white": Color("eeeeea"), "locker_white": Color("d3d6cf"), "locker_green": Color("5f6b45"), "hull": Color("5d6b4a"),
	"steel": Color("6c747a"), "glass": Color("9fd0e0"), "pane": Color(0.62, 0.82, 0.88, 0.28), "tracer": Color("ffe08a"), "fire": Color("ff8a2a"), "laser": Color(1.0, 0.12, 0.08, 0.35),
	"stone": Color("8b8a84"), "facade": Color("cbb28b"), "slab": Color("93939a"), "interior": Color("4b4a4b"),
	"tile": Color("9c4636"), "brick": Color("9a6450"), "church": Color("a8a196"), "rust": Color("6b4a3a"), "wall_in": Color("94805f"), "ceiling": Color("dcd8cc"), "chip": Color("a08b6a"), "hole": Color("1d1b1a"), "chip_brick": Color("b98a76"), "chip_stone": Color("7f7a72"), "olive": Color("6b7257"), "corrugated": Color("9aa2a6"), "corrugated_in": Color("6a7176"), "brass": Color("c29a48"), "burlap": Color("b3945f"), "straw": Color("cda94f"), "corten": Color("6e4636"), "corten_dark": Color("55362b"), "block": Color("9f9e9d"), "iron": Color("38383c"), "rubble": Color("938f89"), "leaf": Color("33691a"), "leaf_dark": Color("285614"), "bush": Color("4a8a24"), "bush_dark": Color("336b19"), "bark": Color("6e5238"), "canvas": Color("5b6440"),
	"palm_leaf": Color("4f8f2c"), "palm_trunk": Color("8a6238"), "palm_bark": Color("8d7a62"), "fir": Color("24502f"), "fir_light": Color("2f6339"), "snow": Color("c3ccd6"),
	"cont_red": Color("a83a30"), "cont_blue": Color("2f5c9c"), "cont_green": Color("3f7d3a"), "cont_orange": Color("cf6a26"), "crane": Color("e0741c"),
	"adobe": Color("c79a66"), "adobe_dark": Color("9c5f42"), "temple": Color("7f8279"), "moss": Color("5b7a34"), "ice": Color("6f9fc2"), "ship_red": Color("8c3226"), "ship_blue": Color("26394d"), "ship_deck": Color("5f7466"), "ship_panel": Color("b4bdb8"), "ship_green": Color("5d8271"), "yellow": Color("d9a321"),
	"smoke": Color("b9b6ae"), "haze": Color(0.55, 0.55, 0.53, 0.5), "dust": Color(0.76, 0.71, 0.62, 0.65), "soot": Color(0.1, 0.1, 0.1, 0.7), "blast": Color(0.3, 0.25, 0.2, 0.9), "spray": Color(0.94, 0.97, 0.99, 0.9), "cloud": Color(0.82, 0.83, 0.82, 0.96), "flag_ours": Color("2f7fd0"), "flag_theirs": Color("b33a2c"), "flag_neutral": Color("8c8c86"), "lamplight": Color("fff3cf"), "flarelight": Color("ffb35c"), "heal": Color(0.3, 1.0, 0.5, 0.35),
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


## Quader mit gerundeten Kanten; die Rundung entsteht beim Backen.
static func round_box(parent: Node3D, size: Vector3, at: Vector3, color: String, radius: float) -> MeshInstance3D:
	var mi := box(parent, size, at, color)
	mi.set_meta("round", minf(radius, minf(size.x, minf(size.y, size.z)) * 0.499))
	return mi


static func _round_box_arrays(size: Vector3, radius: float) -> Array:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var order := PackedInt32Array()
	var half := size / 2.0
	var core := half - Vector3.ONE * radius
	for axis in 3:
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		for side: float in [-1.0, 1.0]:
			var base := points.size()
			for a: float in [-half[u], -core[u], core[u], half[u]]:
				for b: float in [-half[v], -core[v], core[v], half[v]]:
					var p := Vector3.ZERO
					p[axis] = side * half[axis]
					p[u] = a
					p[v] = b
					var inner := p.clamp(-core, core)
					var n := (p - inner).normalized()
					points.append(inner + n * radius)
					normals.append(n)
			for i in 3:
				for j in 3:
					var k := base + i * 4 + j
					order.append_array([k, k + 1, k + 4, k + 1, k + 5, k + 4] if side > 0.0 else [k, k + 4, k + 1, k + 1, k + 4, k + 5])
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = points
	out[Mesh.ARRAY_NORMAL] = normals
	out[Mesh.ARRAY_INDEX] = order
	return out


## Rundlicher Klumpen, etwa für Laub.
static func blob(parent: Node3D, size: Vector3, at: Vector3, color: String) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	mesh.radial_segments = 9 if size.y > 1.6 else 8
	mesh.rings = 4
	var mi := _instance(parent, mesh, at, color, false)
	mi.scale = size
	return mi


## Runder Stab zwischen zwei Punkten.
static func rod(parent: Node3D, from: Vector3, to: Vector3, radius: float, color: String) -> MeshInstance3D:
	var mi := cylinder(parent, radius, from.distance_to(to), (from + to) / 2.0, color, 8)
	mi.quaternion = Quaternion(Vector3.UP, (to - from).normalized())
	return mi


static var _sack: ArrayMesh
static var _coarse_sack: ArrayMesh


## Gefüllter Sandsack, 1 x 1 x 1: Kissenform mit flachen Seiten und eingezogenen Ecken.
static func sack(coarse := false) -> ArrayMesh:
	if coarse and _coarse_sack != null:
		return _coarse_sack
	if not coarse and _sack != null:
		return _sack
	var soft := func(v: float, power: float) -> float: return signf(v) * pow(absf(v), power)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var AROUND := 12 if coarse else 16  # grob: für die langen Reihen im Gelände
	var UP := 5 if coarse else 8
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
	tool.set_material(Surfaces.sacking())
	var mesh := tool.commit()
	if coarse:
		_coarse_sack = mesh
	else:
		_sack = mesh
	return mesh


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


## Wie Batch, aber ein Mesh je Kartenfeld: Was hinter der Kamera oder außerhalb des Schattens liegt, wird nicht gezeichnet.
class BatchGrid extends Batch:
	var _cells := {}
	var _size: float

	func _init(cell := 64.0) -> void:
		_size = cell

	func _cell(at: Vector3) -> Batch:
		var key := Vector3i(floori(at.x / _size), floori(at.y / _size), floori(at.z / _size)) if _size < 64.0 else Vector3i(floori(at.x / _size), 0, floori(at.z / _size))
		if not _cells.has(key):
			_cells[key] = Batch.new()
		return _cells[key]

	func box(size: Vector3, at: Vector3, color: String) -> void:
		_cell(at).box(size, at, color)

	func splat(at: Vector3, n: Vector3, u: Vector3, v: Vector3, radius: float, color: String, rng: RandomNumberGenerator, sides := 7) -> void:
		_cell(at).splat(at, n, u, v, radius, color, rng, sides)

	func commit(parent: Node3D, material: Material = null) -> void:
		for part: Batch in _cells.values():
			part.commit(parent, material)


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
		var arrays: Array = _round_box_arrays((mesh as BoxMesh).size, mi.get_meta("round")) if mi.has_meta("round") else mesh.get_mesh_arrays()
		var turn := xf.basis.inverse().transposed()  # richtig auch für gestauchte Teile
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
			normals.append((turn * n).normalized())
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


const Kit := preload("res://scripts/kit.gd")
## Laufende der Hauptwaffen (Punkt_Muendung im Modell) und Länge der Mündungsteile bis zu ihrer Spitze.
const BARREL_ENDS := [Vector3(0, -0.024, -0.5), Vector3(0, 0, -0.88), Vector3(0, 0.03, -0.34), Vector3(0, 0.01, -0.455)]
const MUZZLE_LENGTHS := [0.0, 0.14, 0.24, 0.084, 0.07]
## Ein Laserstrahl reicht sichtbar so weit.
const LASER_REACH := 7.0


## Mündung der Waffe in der Hand.
static func muzzle_offset(cls: int, slot := 0, kit := 0) -> Vector3:
	var end := Kit.number(kit, Kit.MUZZLE)
	if slot == 0 and end > 0 and end < MUZZLE_LENGTHS.size():
		return (BARREL_ENDS[cls] + Vector3.FORWARD * MUZZLE_LENGTHS[end]) * VIEW_SCALE
	if slot == 1:
		return Vector3(0, 0.07, -0.22) * VIEW_SCALE
	if slot > 1:
		return (LAUNCHER_VIEW + LAUNCHER_TIP) * VIEW_SCALE if cls == 3 and slot == 3 else Vector3(0, 0.02, -0.4) * VIEW_SCALE
	match cls:
		1: return Vector3(0, 0.0, -0.98) * VIEW_SCALE
		2: return Vector3(0, 0.03, -0.4) * VIEW_SCALE
		3: return Vector3(0, 0.01, -0.5) * VIEW_SCALE
		_: return Vector3(0, -0.024, -0.56) * VIEW_SCALE


## Waffenmodelle: Lauf nach -z, Ursprung am Abzug, Visierlinie auf SIGHT_HEIGHT.
## Die Hauptwaffen stehen als Platz "modell" in kit/parts.txt, alle mit denselben Befestigungspunkten.
static func gun_scene(cls: int, kit: int) -> PackedScene:
	var gun := Kit.part(cls, kit, Kit.MODEL)
	return load(Kit.GUNS % (gun if not gun.is_empty() else Kit.part(cls, 0, Kit.MODEL)).model)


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
static func weapon(parent: Node3D, cls: int, at: Vector3, first_person := false, slot := 0, kit := 0) -> Node3D:
	var g := pivot(parent, at, "Weapon")
	if slot > 0:
		_held(g, cls, slot, first_person)
	else:
		_fit(_place(g, gun_scene(cls, kit)), cls, kit)
		if first_person and cls == 0 and Kit.number(kit, Kit.SIGHT) == 0 and Kit.number(kit, Kit.MODEL) == 3:
			# Leuchtkorn zwischen den Backen des Korns.
			box(g, Vector3(0.004, 0.014, 0.004), Vector3(0, SIGHT_HEIGHT - 0.007, -0.29), "fire", true)
	if first_person:
		bake(g)
		g.scale = Vector3.ONE * VIEW_SCALE
		# Direkt vor dem Auge immer das volle Netz, nie die vereinfachte Fernstufe.
		for part: GeometryInstance3D in g.find_children("*", "GeometryInstance3D", true, false):
			part.lod_bias = 100.0
	else:
		# In fremden Händen wirft nur die Waffe selbst Schatten, die kleinen Anbauteile gehen darin unter.
		for part: GeometryInstance3D in g.find_children("*", "GeometryInstance3D", true, false):
			if part.name.ends_with("_Standard"):
				part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return g


## Tauscht Standardteile gegen Anbauteile, siehe docs/waffen/neu/LIESMICH.md.
static func _fit(gun: Node3D, cls: int, kit: int) -> void:
	for place in Kit.PLACES.size():
		var part := Kit.part(cls, kit, place)
		if place == Kit.MODEL or part.is_empty() or part.model.is_empty():
			continue
		var plain := gun.find_child(Kit.PLACES[place][5], true, false) if Kit.PLACES[place][5] != "" else null
		if plain != null:
			plain.free()
		var mount := gun.find_child(Kit.PLACES[place][4], true, false) as Node3D
		_place(mount, load(Kit.part_path(cls, kit, part)))
		if place == Kit.SIDE and part.number == Kit.LASER:
			box(mount, Vector3(0.004, 0.004, LASER_REACH), Vector3(-0.018, 0, -0.045 - LASER_REACH / 2.0), "laser", true)


## Pistole oder Ausrüstung in der Hand.
static func _held(g: Node3D, cls: int, slot: int, first_person: bool) -> void:
	if slot == 1:
		_place(g, PISTOL)
		return
	if cls == 1 and slot == 4:
		var tube: Node3D = load("res://scripts/kulisse.gd").part("moerser")
		tube.position = Vector3(0, -0.35, -0.1)
		tube.scale = Vector3.ONE * 0.55
		g.add_child(tube)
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
				_place(g, PADDLE, Vector3(middle + side * PADDLE_GAP, 0, -0.2)).basis = Basis(Vector3.BACK, PI / 2) * Basis(Vector3.RIGHT, PI / 2)
		5:
			_place(g, SMOKE, at, 0.7)
		6:
			var torch := _place(g, TORCH, Vector3.ZERO, 1.2)
			if first_person:  # eingedreht, sonst verdeckt die Flasche die Düse
				torch.position = Vector3(0.02, -0.05, -0.1)
				torch.rotation.y = 0.45
		7:
			# Auf der rechten Schulter: vor dem Auge läuft das Rohr seitlich am Kopf vorbei.
			_place(g, LAUNCHER, LAUNCHER_VIEW if first_person else Vector3.ZERO)
		8:
			var mine: Node3D = load("res://scripts/kulisse.gd").part("panzermine")
			mine.position = at
			mine.scale = Vector3.ONE * 0.5
			g.add_child(mine)


## Was in der Welt liegt oder fliegt; Typen wie in server/src/sim/gear.rs.
## Gelegte Geräte der Bots tragen eine rote Marke, damit man sie von eigenen unterscheidet.
static func device(kind: int, enemy := false) -> Node3D:
	var root := Node3D.new()
	if enemy and kind in [4, 5, 6, 14]:  # Markierung über gegnerischen Kisten, Minen und Sensoren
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
		7, 12, 13 when Surfaces.modelled():
			root.add_child(load("res://scripts/kulisse.gd").part({7: "bombe", 12: "leuchtschirm", 13: "schiffsgranate"}[kind]))
			if kind == 12:
				box(root, Vector3(0.14, 0.14, 0.14), Vector3(0, -0.06, 0), "lamplight", true)
				box(root, Vector3(0.24, 0.08, 0.24), Vector3(0, -0.06, 0), "flarelight", true)
			elif kind == 13:
				box(root, Vector3(0.17, 0.17, 0.3), Vector3(0, 0, 0.5), "fire", true)
			return root
		12:  # Leuchtrakete am kleinen Schirm
			box(root, Vector3(0.3, 0.3, 0.3), Vector3.ZERO, "lamplight", true)
			box(root, Vector3(0.5, 0.18, 0.5), Vector3.ZERO, "flarelight", true)
			box(root, Vector3(1.1, 0.12, 1.1), Vector3(0, 1.7, 0), "white")
			for side: float in [-0.5, 0.5]:
				box(root, Vector3(0.03, 1.6, 0.03), Vector3(side, 0.85, side), "dark")
			return root
		13:  # Schiffsgranate mit glühendem Boden, dünner als die Rohre des Kreuzers (0,32)
			box(root, Vector3(0.24, 0.24, 0.75), Vector3.ZERO, "dark")
			box(root, Vector3(0.15, 0.15, 0.24), Vector3(0, 0, -0.47), "steel")
			box(root, Vector3(0.27, 0.27, 0.08), Vector3(0, 0, 0.2), "brass")
			box(root, Vector3(0.2, 0.2, 0.3), Vector3(0, 0, 0.5), "fire", true)
			return root
		7:  # Fliegerbombe, Nase nach -z; Leitwerk als Kreuz am Heck
			box(root, Vector3(0.34, 0.34, 1.0), Vector3(0, 0, 0), "dark")
			box(root, Vector3(0.24, 0.24, 0.22), Vector3(0, 0, -0.6), "steel")
			box(root, Vector3(0.36, 0.06, 0.06), Vector3(0, 0, -0.2), "brass")
			box(root, Vector3(0.7, 0.04, 0.26), Vector3(0, 0, 0.58), "steel")
			box(root, Vector3(0.04, 0.7, 0.26), Vector3(0, 0, 0.58), "steel")
		15:  # Mörsergranate, Nase nach -z
			box(root, Vector3(0.11, 0.11, 0.26), Vector3.ZERO, "olive")
			box(root, Vector3(0.06, 0.06, 0.12), Vector3(0, 0, -0.18), "brass")
			box(root, Vector3(0.13, 0.02, 0.1), Vector3(0, 0, 0.2), "dark")
			box(root, Vector3(0.02, 0.13, 0.1), Vector3(0, 0, 0.2), "dark")
			return root
		14:
			root.add_child(load("res://scripts/kulisse.gd").part("panzermine"))
			return root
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
## Figur je Klasse, Rucksack und Ausrüstung gehören zum Modell.
const FIGURES := [
	preload("res://models/figuren/schuetze.glb"),
	preload("res://models/figuren/scharfschuetze.glb"),
	preload("res://models/figuren/sanitaeter.glb"),
	preload("res://models/figuren/mechaniker.glb"),
]
const WEAPON_AT := Vector3(0.07, 1.17, -0.42)
const PADDLE_GAP := 0.17
## Werfer vor dem Auge, an der Figur und seine Mündung (im Modell).
const LAUNCHER_VIEW := Vector3(0.16, 0.0, -0.08)
const LAUNCHER_AT := Vector3(0.42, 1.36, -0.36)
const LAUNCHER_SIZE := 1.35
const LAUNCHER_TIP := Vector3(0, 0.07, -0.6)


## Wie eine Figur hält, was sie trägt: [Größe, Ort, rechte Hand, linke Hand].
## Größer als vor dem Auge, sonst wirkt es in den Blockhänden wie Spielzeug.
static func grip(cls: int, slot: int) -> Array:
	var size := 1.5 if slot == 0 and cls == 1 else 1.6
	var right := WEAPON_AT + Vector3(0, -0.05, 0.04) * size
	match [cls, slot]:
		[_, 0]:
			return [size, WEAPON_AT, right, WEAPON_AT + Vector3(-0.04, -0.06, -0.14) * size]
		[0, 2], [2, 3]:  # Granaten in der rechten Hand
			return [1.8, Vector3(0.146, 1.38, -0.42), Vector3(0.2, 1.12, -0.42), Vector3(-0.2, 1.05, -0.36)]
		[0, 3]:  # Munitionskiste zwischen beiden Händen
			return [2.4, Vector3(-0.072, 1.3, -0.42), Vector3(0.27, 1.1, -0.42), Vector3(-0.27, 1.1, -0.42)]
		[1, 2], [1, 3], [1, 4], [3, 4]:  # Claymore, Bewegungsmelder, Mörser, Panzermine
			return [2.4, Vector3(-0.072, 1.26, -0.42), Vector3(0.18, 1.1, -0.42), Vector3(-0.18, 1.1, -0.42)]
		[2, 2]:  # Defibrillator
			return [1.5, Vector3(0, 1.17, -0.25), Vector3(PADDLE_GAP * 1.5, 1.17, -0.5), Vector3(-PADDLE_GAP * 1.5, 1.17, -0.5)]
		[3, 3]:
			return [LAUNCHER_SIZE, LAUNCHER_AT, LAUNCHER_AT + Vector3(0, -0.11, 0.02) * LAUNCHER_SIZE, LAUNCHER_AT + Vector3(0, -0.11, -0.22) * LAUNCHER_SIZE]
	return [size, WEAPON_AT, right, right + Vector3(-0.08, -0.03, 0)]


## Waffe oder Ausrüstung in den Händen einer Figur.
static func hold(parent: Node3D, cls: int, slot: int, kit := 0) -> void:
	var how := grip(cls, slot)
	weapon(parent, cls, how[1], false, slot, kit).scale = Vector3.ONE * (how[0] as float)


## Helligkeit der umgefärbten Kleidung; Schnee, Sand und Beton sind heller als der Stoff im Bild.
const CAMO_GAIN := {"camo_snow": 4.5, "camo_sand": 3.6, "camo_urban": 2.8}


## Geriggte Figur. Das eigene Team trägt Blau, Gegner Tarnfarben: `camo` aus LevelData.camo(), leer für Grün. Die Klassen erkennt man auf beiden Seiten an Kopfbedeckung, Rucksack und Waffe.
static func soldier(foe: bool, cls: int, rocket: bool, slot := 0, armed := true, kit := 0, camo := "") -> Node3D:
	var root := Node3D.new()
	var body := SoldierRig.new()
	root.add_child(body)
	var cloth := camo if foe else "ally"
	body.build(FIGURES[cls], COLORS[cloth] if cloth != "" else null, CAMO_GAIN.get(cloth, 2.2))
	var gear := pivot(body.upper, Vector3.ZERO, "Gear")
	if rocket and slot != 3:
		_place(gear, LAUNCHER, Vector3(0.12, 1.25, 0.56), 0.9).rotation = Vector3(PI / 2, 0, 0.5)
	if armed:
		body.weapon = pivot(body.upper, Vector3.ZERO, "Weapon")
		hold(body.weapon, cls, slot, kit)
		bake(body.weapon)
	bake(gear)
	if armed:
		var how := grip(cls, slot)
		body.hold(how[2], how[3])
	else:
		body.hold(Vector3(0.22, 1.1, -0.42), Vector3(-0.22, 1.1, -0.42))
	return root


## Fallschirm über einer Figur; der Ursprung liegt an ihren Füßen.
static func parachute(enemy: bool, camo := "") -> Node3D:
	var root := Node3D.new()
	var cloth := "ally" if not enemy else camo if camo != "" else "canvas"
	if Surfaces.modelled():
		root.free()
		return load("res://scripts/kulisse.gd").parachute(cloth, cloth if enemy else "white")
	for i in 7:
		var a := (i - 3) * 0.3
		var panel := box(root, Vector3(0.85, 0.1, 2.3 - absf(i - 3) * 0.28), Vector3(sin(a) * 2.6, 3.3 + cos(a) * 2.4, 0), cloth if enemy or i % 2 == 0 else "white")
		panel.rotation.z = -a
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			var from := Vector3(x * 0.24, 1.5, 0.1)
			var way := Vector3(x * 2.0, 4.85, z * 0.7) - from
			var line := box(root, Vector3(0.025, way.length(), 0.025), from + way / 2.0, "white")
			line.quaternion = Quaternion(Vector3.UP, way.normalized())
	bake(root)
	return root


## Eigener Arm beim Schwimmen: der Arm der Figur dieser Klasse, von der Schulter (Ursprung) nach vorn.
static func swim_arm(cls: int, side: float) -> Node3D:
	return SoldierRig.arm(FIGURES[cls], side, COLORS.ally)


## Leiter an einer Bordwand; `at` liegt auf der Deckkante, nach `turn` zeigt +z vom Schiff weg. Oben ragen Haltebügel übers Deck.
static func ship_ladder(parent: Node3D, at: Vector3, turn: float) -> void:
	var ladder := pivot(parent, at)
	ladder.rotation.y = turn
	for side: float in [-0.36, 0.36]:
		box(ladder, Vector3(0.08, 5.6, 0.08), Vector3(side, -1.8, 0.1), "yellow")
		box(ladder, Vector3(0.08, 0.08, 0.6), Vector3(side, 0.96, -0.16), "yellow")
		box(ladder, Vector3(0.08, 0.92, 0.08), Vector3(side, 0.46, -0.42), "yellow")
	for i in 15:
		box(ladder, Vector3(0.66, 0.06, 0.07), Vector3(0, -0.15 - i * 0.3, 0.1), "yellow")


## Schweres MG mit Wassermantel und Gurt an seinem Drehpunkt `mount`; das Rohr hebt sich als "Gun".
static func heavy_gun(mount: Node3D) -> void:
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


## `livery`: "ally", "enemy" oder "neutral" (Anstrich der Flugzeuge); `night` schaltet das Kabinenlicht an.
static func vehicle(kind: int, livery := "ally", night := false) -> Node3D:
	# Nur auf Maps mit `look fein blender`, sonst die Modelle aus dem Spielcode
	if Surfaces.modelled() and load("res://scripts/blender_models.gd").has(kind):
		return load("res://scripts/blender_models.gd").build(kind)
	if kind == 0:
		return load("res://scripts/boat.gd").build()
	if kind == 1:
		return load("res://scripts/tank.gd").build()
	if kind == 2:
		return load("res://scripts/heli.gd").build()
	if kind == 3:
		return load("res://scripts/fighter.gd").build(livery)
	if kind == 8:
		return load("res://scripts/cruiser.gd").build()
	if kind == 9:
		return load("res://scripts/transport.gd").build(livery, night)
	var root := Node3D.new()
	var body := pivot(root, Vector3.ZERO, "Body")
	match kind:
		5, 6:
			load("res://scripts/deck_gun.gd").build(body, kind == 6)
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
			heavy_gun(mount)
		4:  # Feldflak auf Kreuzlafette
			load("res://scripts/deck_gun.gd").build_field(body)
	bake(body, ["Turret"], true)
	var turned := body.get_node_or_null("Turret") as Node3D
	if turned != null:
		bake(turned, ["Gun"], true)
		bake(turned.get_node("Gun"), [], true)
	return root


## Munitions- oder Sanitätsschrank; `at` ist die Mitte am Boden, die Türen zeigen nach `yaw`.
static func locker(parent: Node3D, at: Vector3, yaw: float, medical: bool) -> void:
	var g := pivot(parent, at)
	g.rotation.y = yaw
	var body := "white" if medical else "olive"
	box(g, Vector3(1.0, 1.82, 0.46), Vector3(0, 0.95, 0.02), body)
	box(g, Vector3(0.94, 0.1, 0.42), Vector3(0, 0.05, 0.02), "dark")
	for side: float in [-1.0, 1.0]:
		box(g, Vector3(0.45, 1.62, 0.03), Vector3(side * 0.235, 0.95, -0.225), body)
		box(g, Vector3(0.03, 0.22, 0.03), Vector3(side * 0.05, 0.95, -0.25), "steel")
	box(g, Vector3(0.015, 1.62, 0.02), Vector3(0, 0.95, -0.235), "dark")
	if medical:
		box(g, Vector3(0.36, 0.12, 0.02), Vector3(0, 1.42, -0.25), "medic")
		box(g, Vector3(0.12, 0.36, 0.021), Vector3(0, 1.42, -0.25), "medic")
		return
	box(g, Vector3(0.9, 0.08, 0.02), Vector3(0, 0.6, -0.245), "yellow")
	for i in 3:  # drei Patronen
		var x := (i - 1) * 0.15
		box(g, Vector3(0.08, 0.2, 0.02), Vector3(x, 1.37, -0.25), "brass")
		box(g, Vector3(0.05, 0.09, 0.02), Vector3(x, 1.515, -0.25), "yellow")


static func locker_lamp(parent: Node3D, at: Vector3, yaw: float) -> MeshInstance3D:
	return box(parent, Vector3(0.16, 0.08, 0.16), at + Vector3(-sin(yaw) * 0.15, 1.9, -cos(yaw) * 0.15), "lamp_shut", true)


static func flag(parent: Node3D, at: Vector3, radius: float) -> Dictionary:
	var root := pivot(parent, at)
	var cloth: MeshInstance3D
	if Surfaces.modelled():
		cloth = load("res://scripts/kulisse.gd").flag(root)
	else:
		cylinder(root, 0.08, 6.0, Vector3(0, 3.0, 0), "steel", 6)
		cloth = box(root, Vector3(1.8, 1.1, 0.06), Vector3(0.95, 5.4, 0), "flag_theirs")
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
