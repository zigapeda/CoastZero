## Zerstörte Panzer als Kulisse der Maps: das Modell aus tank.gd, ausgebrannt und verrostet.
## Ein Netz je Zerstörungsbild, das sich alle Wracks teilen; vorn ist -z wie beim fahrbaren Panzer.
## Die Kollision steht als Quader in der Map (tank_wreck in tools/make_stadt.gd).
extends RefCounted

const M := preload("res://scripts/models.gd")
const Tank := preload("res://scripts/tank.gd")
const Surfaces := preload("res://scripts/surfaces.gd")

## Turm verdreht mit hängendem Rohr, Turm abgesprengt daneben, Kette abgeworfen und eingesackt.
enum {ASKEW, BLOWN, TRACK}

static var _meshes := {}


static func build(kind: int) -> MeshInstance3D:
	if not _meshes.has(kind):
		_meshes[kind] = _bake(kind)
	var out := MeshInstance3D.new()
	out.mesh = _meshes[kind]
	out.material_override = Surfaces.fine()
	return out


static func _bake(kind: int) -> ArrayMesh:
	var root := Tank.build()
	var body := root.get_node("Body") as Node3D
	var turret := body.get_node("Turret") as Node3D
	var gun := turret.get_node("Gun") as Node3D
	var extra := M.pivot(root, Vector3.ZERO)
	match kind:
		ASKEW:
			turret.rotation = Vector3(0.05, 0.42, 0.1)
			gun.rotation.x = -0.17
			body.rotation = Vector3(0.0, 0.0, 0.035)
		BLOWN:
			# Der Turm liegt kopfüber rechts neben der Wanne, im Drehkranz klafft das Loch.
			body.remove_child(turret)
			root.add_child(turret)
			turret.scale = Vector3.ONE * Tank.SCALE
			turret.position = Vector3(4.1, 1.12, 1.4)
			turret.rotation = Vector3(0.06, 0.0, PI - 0.16)
			gun.rotation.x = 0.03
			M.cylinder(extra, 1.2, 0.06, Vector3(0, 2.0, 0.2), "hole", 24)
			var rim := RandomNumberGenerator.new()
			rim.seed = 7
			for i in 14:
				var a := TAU * i / 14.0
				var shard := M.box(extra, Vector3(0.42, rim.randf_range(0.1, 0.34), 0.06), Vector3(sin(a) * 1.22, 2.05, 0.2 + cos(a) * 1.22), "iron")
				shard.rotation = Vector3(rim.randf_range(-0.5, 0.2), a, 0.0)
		TRACK:
			turret.rotation = Vector3(0.0, -0.9, 0.0)
			gun.rotation.x = -0.1
			body.rotation = Vector3(-0.03, 0.0, 0.06)
			body.position.y = -0.06
			# Die gerissene Kette liegt vor dem Antriebsrad ausgerollt.
			for i in 17:
				var bend := i * 0.035
				var link := M.box(extra, Vector3(0.78, 0.07, 0.15), Vector3(-1.87 - bend * bend * 1.6, 0.045, -2.9 - i * 0.18), "iron")
				link.rotation.y = bend * 0.55
	# Einschusslöcher von der Panzerabwehr in den Flanken und am Bug
	for at: Array in [[Vector3(2.3, 1.62, -0.7), Vector3.RIGHT], [Vector3(-2.3, 1.66, 0.9), Vector3.LEFT], [Vector3(-0.35, 1.12, -3.12), Vector3.FORWARD]]:
		var hole := M.cylinder(extra, 0.13, 0.12, at[0], "hole", 9)
		hole.basis = Basis(Quaternion(Vector3.UP, at[1]))
	M.bake(extra, [], true)
	var mesh := _merge(root)
	root.free()
	return mesh


## Alle Teile in ein Netz, je Dreieck mit Ruß und Rost überzogen.
static func _merge(root: Node3D) -> ArrayMesh:
	var grime := FastNoiseLite.new()
	grime.seed = 1944
	grime.frequency = 0.55
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var layers := PackedVector2Array()
	var indices := PackedInt32Array()
	var known := {}
	for part: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var xf := part.transform
		var up := part.get_parent() as Node3D
		while up != root:
			xf = up.transform * xf
			up = up.get_parent() as Node3D
		var turn := xf.basis.inverse().transposed()
		for s in part.mesh.get_surface_count():
			var a := part.mesh.surface_get_arrays(s)
			var points: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var flat: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
			var paint: PackedColorArray = a[Mesh.ARRAY_COLOR]
			var base := vertices.size()
			if a[Mesh.ARRAY_INDEX] == null:
				indices.append_array(PackedInt32Array(range(base, base + points.size())))
			else:
				for i: int in a[Mesh.ARRAY_INDEX]:
					indices.append(base + i)
			var moved := xf * points
			vertices.append_array(moved)
			layers.append_array(a[Mesh.ARRAY_TEX_UV])
			for i in points.size():
				normals.append((turn * flat[i]).normalized())
				# Benachbarte Ecken liegen oft auf demselben Punkt
				var key := Vector4(moved[i].x, moved[i].y, moved[i].z, paint[i].to_rgba32())
				if not known.has(key):
					known[key] = _burnt(paint[i], moved[i], grime)
				colors.append(known[key])
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = vertices
	data[Mesh.ARRAY_NORMAL] = normals
	data[Mesh.ARRAY_COLOR] = colors
	data[Mesh.ARRAY_TEX_UV] = layers
	data[Mesh.ARRAY_INDEX] = indices
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	return out


static func _burnt(paint: Color, at: Vector3, grime: FastNoiseLite) -> Color:
	var rust := smoothstep(-0.12, 0.2, grime.get_noise_3dv(at))
	var soot := smoothstep(0.02, 0.28, grime.get_noise_3dv(at * 1.3 + Vector3(40, 0, 0)))
	# Der Lack ist verbrannt: Es bleibt aschgraues Blech mit einem Rest vom Farbton.
	var out := Color("4d4742").lerp(paint, 0.18).darkened(0.35 - paint.get_luminance() * 0.35)
	return out.lerp(Color("7d4326"), rust * 0.75).lerp(Color("191716"), soot * 0.9)
