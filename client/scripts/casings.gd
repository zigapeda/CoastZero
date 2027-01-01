extends MultiMeshInstance3D
## Ausgeworfene Hülsen: alle in einem Netz, damit sie zusammen nur einen Zeichenauftrag kosten.

const MOST := 48
const LIFE := 2.2
const SEEN := 22.0  # Hülsen fremder Waffen nur in der Nähe
const GRAVITY := 9.0
const RIFLE := Vector2(0.0055, 0.045)  # Radius, Länge
const PISTOL := Vector2(0.0052, 0.021)
## Auswurf je Hauptwaffe und Pistole im Modell
const PORTS := [Vector3(0.022, 0.015, -0.055), Vector3(0.018, 0.014, -0.05), Vector3(0.02, 0.036, -0.085), Vector3(0.018, 0.025, -0.07), Vector3(0.013, 0.078, -0.06)]

var _flying: Array[Dictionary] = []


func _init() -> void:
	var brass := StandardMaterial3D.new()
	brass.albedo_color = Color(0.72, 0.5, 0.2)
	brass.metallic = 0.35
	brass.roughness = 0.35
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.82
	mesh.bottom_radius = 1.0
	mesh.height = 1.0
	mesh.radial_segments = 8
	mesh.rings = 0
	mesh.material = brass
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = MOST
	multimesh.visible_instance_count = 0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3.ONE * -2000.0, Vector3.ONE * 4000.0)


## `frame` = Lage am Auswurf (rechts = x), `size` = Maßstab der Waffe im Bild, `floor_y` = Boden unter dem Schützen.
func eject(frame: Transform3D, size: float, small: bool, carried: Vector3, floor_y: float) -> void:
	if _flying.size() >= MOST:
		_flying.pop_front()
	var b := frame.basis.orthonormalized()
	_flying.append({
		"at": frame.origin, "v": b * Vector3(randf_range(1.5, 2.2), randf_range(1.0, 1.7), randf_range(0.1, 0.6)), "carried": carried, "turn": b * Basis(Vector3.RIGHT, PI / 2.0),
		"axis": Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized(), "spin": randf_range(12.0, 24.0),
		"form": PISTOL if small else RIFLE, "size": size, "floor": floor_y + 0.006, "t": 0.0,
	})


func count() -> int:
	return _flying.size()


func clear() -> void:
	_flying.clear()
	multimesh.visible_instance_count = 0


func update(delta: float) -> void:
	if _flying.is_empty():
		return
	_flying = _flying.filter(func(c: Dictionary) -> bool: return c.t < LIFE)
	for i in _flying.size():
		var c := _flying[i]
		c.t += delta
		if c.spin > 0.0:
			# Aus der eigenen, klein gezeichneten Waffe wächst die Hülse im Flug auf wahre Größe.
			c.size = move_toward(c.size, 1.0, delta * 2.2)
			c.v.y -= GRAVITY * delta
			c.at += (c.v * c.size + c.carried) * delta
			c.turn = Basis(c.axis, c.spin * delta) * c.turn
			if c.at.y < c.floor:
				c.at.y = c.floor
				c.v = Vector3(c.v.x * 0.4, -c.v.y * 0.3, c.v.z * 0.4)
				c.carried *= 0.3
				c.spin *= 0.5
				if c.v.y < 0.4:  # liegt
					c.spin = 0.0
					var along: Vector3 = Vector3(c.turn.y.x, 0, c.turn.y.z)
					c.turn = Basis.looking_at(along.normalized() if along.length() > 0.05 else Vector3.RIGHT, Vector3.UP) * Basis(Vector3.RIGHT, PI / 2.0)
		var shown: float = c.size * clampf((LIFE - c.t) * 4.0, 0.0, 1.0)
		multimesh.set_instance_transform(i, Transform3D(c.turn.orthonormalized() * Basis.from_scale(Vector3(c.form.x, c.form.y, c.form.x) * maxf(shown, 0.0001)), c.at))
	multimesh.visible_instance_count = _flying.size()
