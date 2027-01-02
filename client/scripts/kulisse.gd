## Kulisse und Ausrüstung aus Blender (tools/blender: kulisse.py, bauten.py, pflanzen.py), nur auf Maps mit `look fein blender`.
## Maße wie bei den Modellen aus dem Spielcode, denn die Kollision bleibt dieselbe. Farbe und Textur stehen wie bei
## Models.bake in Vertexfarbe und UV.x.
extends RefCounted

const M := preload("res://scripts/models.gd")
const Surfaces := preload("res://scripts/surfaces.gd")
const DIR := "res://models/kulisse/%s.glb"
## Kantenlänge der Kacheln, in denen gleiche Modelle gemeinsam gezeichnet werden.
const TILE := 96.0
## Weiter weg als das (ab Kachelmitte) genügt vom Busch der Kern, wie bei den Baumkronen (LevelView.CANOPY_LEAVES).
const SHRUB_DETAIL := 220.0

## Nur Netze, keine Knoten: Die überleben das Beenden und lassen das fertige Spiel dabei abstürzen.
static var _meshes := {}


static func mesh(name: String, part := "Netz") -> Mesh:
	var key := name + "/" + part
	if not _meshes.has(key):
		var model := (load(DIR % name) as PackedScene).instantiate()
		var found := model.find_child(part + "Mesh", true, false)
		_meshes[key] = ((found if found != null else model.find_child(part, true, false)) as MeshInstance3D).mesh
		if part in ["Holz", "Kern"]:
			_meshes[key] = _thin(_meshes[key])
		model.free()
	return _meshes[key]


## Stufen für die Ferne. Pflanzen werden ohne importiert, weil ihre Blätter dabei löchrig würden; Holz und Kern vertragen es.
static func _thin(full: Mesh) -> Mesh:
	var work := ImporterMesh.new()
	for i in full.get_surface_count():
		work.add_surface(Mesh.PRIMITIVE_TRIANGLES, full.surface_get_arrays(i), [], {}, full.surface_get_material(i), "", full.surface_get_format(i))
	work.generate_lods(25.0, 60.0, [])
	return work.get_mesh()


static func part(name: String, node := "Netz", material: Material = null) -> MeshInstance3D:
	var out := MeshInstance3D.new()
	out.mesh = mesh(name, node)
	out.material_override = material if material != null else Surfaces.baked()
	return out


## Modell aus mehreren Knoten; `flag` lässt von den beiden Fahnentüchern nur dieses stehen.
static func model(name: String, flag := "") -> Node3D:
	var root := (load(DIR % name) as PackedScene).instantiate() as Node3D
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		mi.material_override = Surfaces.baked()
	if flag != "":
		for cloth: String in ["flag_ours", "flag_theirs"]:
			if cloth != flag:
				root.find_child(cloth, true, false).free()
	return root


## Zeichnet gleiche Netze kachelweise als MultiMesh. `spots`: [Modell, Netz] -> Lagen.
static func scatter(parent: Node3D, spots: Dictionary) -> void:
	for kind: Array in spots:
		var tiles := {}
		for at: Transform3D in spots[kind]:
			tiles.get_or_add(Vector2i((Vector2(at.origin.x, at.origin.z) / TILE).floor()), []).append(at)
		for tile: Array in tiles.values():
			var many := MultiMesh.new()
			many.transform_format = MultiMesh.TRANSFORM_3D
			many.mesh = mesh(kind[0], kind[1])
			many.instance_count = tile.size()
			for i in tile.size():
				many.set_instance_transform(i, tile[i])
			var node := MultiMeshInstance3D.new()
			node.multimesh = many
			node.material_override = Surfaces.leaves() if kind[1] == "Blatt" else Surfaces.foliage() if kind[1] == "Kern" else Surfaces.baked()
			if kind[1] == "Blatt" or (kind[0] as String).begins_with("busch") and kind[1] != "Kern":
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # den Schatten wirft der Kern
			if (kind[0] as String).begins_with("busch") and kind[1] != "Kern":
				node.visibility_range_end = SHRUB_DETAIL
				node.add_to_group("laub")  # Graphics.LEAVES
			parent.add_child(node)


## Fahnenmast mit Tuch wie Models.flag; das Tuch färbt LevelView.set_goals.
static func flag(parent: Node3D) -> MeshInstance3D:
	parent.add_child(part("fahne", "Mast"))
	var cloth := part("fahne", "Tuch", M.material("flag_theirs"))
	cloth.position = Vector3(0.05, 5.4, 0)
	parent.add_child(cloth)
	return cloth


static func parachute(cloth: String, second: String) -> Node3D:
	var root := Node3D.new()
	root.add_child(part("fallschirm", "Bahn0", M.material(cloth)))
	root.add_child(part("fallschirm", "Bahn1", M.material(second)))
	root.add_child(part("fallschirm", "Leinen"))
	return root
