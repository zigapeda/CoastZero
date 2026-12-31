extends Node3D
## Inszenierte Landung für das Hauptmenü. Die Figuren und Fahrzeuge sind reine Kulisse.

const EveningSky := preload("res://scripts/menu_sky.gdshader")
const SUN := Vector3(-0.963, 0.08, 0.257)
const SHOT_INTERVAL := 8.0
const FLYBY_INTERVAL := 17.0
const FLYBY_DURATION := 5.0

var _view := LevelView.new()
var _boats: Array[Node3D] = []
var _boat_yaws: Array[float] = []
var _planes: Array[Node3D] = []
var _props: Array[Node3D] = []
var _flash: MeshInstance3D
var _smoke: MeshInstance3D
var _smoke_material: StandardMaterial3D
var _muzzle: Node3D
var _clock := 0.0


func _ready() -> void:
	add_child(_view)
	_view.build(LevelData.load_map("coast"))
	_view.water.process_priority = -1
	for flag in _view.flags:
		(flag.cloth as Node3D).get_parent().hide()
	$Camera3D.look_at(Vector3(0, 7.0, 163.0))
	_set_evening()

	_launch(Vector3(101, 0, 169), 1.12, 8)
	_launch(Vector3(98, 0, 155), 1.88, 6)
	_view.water.keep_dry(_boats)

	var cruiser := Models.vehicle(Game.CRUISER)
	add_child(cruiser)
	cruiser.position = Vector3(-28, 2.4, 232)
	cruiser.scale.y = 1.28
	cruiser.rotation.y = -0.1
	var turret := cruiser.get_node("Body/Turret") as Node3D
	turret.rotation.y = 1.1
	var gun := turret.get_node("Gun") as Node3D
	gun.rotation.x = 0.12
	_muzzle = Models.pivot(gun, Vector3(0, 0, -5.07))
	_build_shot()

	var carrier := _view.get_node("AircraftCarrier") as Node3D
	carrier.position = Vector3(-123, 4.2, 202)
	carrier.scale.y = 1.48
	carrier.rotation.y = -1.35

	var shore_gun := Models.vehicle(Game.CANNON)
	add_child(shore_gun)
	shore_gun.position = Vector3(61, _view.level.terrain(61, 129), 129)
	shore_gun.rotation.y = PI

	for livery in ["ally", "enemy"]:
		var plane := Models.vehicle(3, livery)
		add_child(plane)
		_planes.append(plane)
		_props.append(plane.get_node("Body/Prop"))
	_process(0.0)


func _set_evening() -> void:
	_view.clouds.hide()
	var sky := ShaderMaterial.new()
	sky.shader = EveningSky
	sky.set_shader_parameter("sun_dir", SUN.normalized())
	_view.env.sky.sky_material = sky
	_view.env.fog_light_color = Color("c29b80")
	_view.env.fog_density = 0.0019
	_view.env.ambient_light_color = Color("8ba3c5")
	_view.env.ambient_light_energy = 0.54
	_view.water.set_menu_look(Color("b59278"), Color("344d64"))
	for child in _view.get_children():
		if child is DirectionalLight3D:
			child.look_at_from_position(Vector3.ZERO, -SUN.normalized())
			child.light_color = Color("ffc18c")
			child.light_energy = 1.16


func _launch(at: Vector3, yaw: float, count: int) -> void:
	var boat := Models.vehicle(0)
	add_child(boat)
	boat.position = at
	boat.rotation.y = yaw
	_boats.append(boat)
	_boat_yaws.append(yaw)
	for seat in count:
		var helm := seat < 2
		var aim := 0.0 if helm else PI / 2.0 * (1.0 if seat % 2 == 0 else -1.0)
		var figure := Models.soldier(true, seat % 4, false, 0, not helm, 0, "canvas")
		boat.add_child(figure)
		figure.transform = Transform3D(Basis(Vector3.UP, aim), Game.seat_place(0, seat, aim))
		var rig := figure.get_child(0) as Models.SoldierRig
		rig.animate(0.0, Vector3.ZERO, not helm, Models.SoldierRig.Mode.FOOT if helm else Models.SoldierRig.Mode.SIT)


func _build_shot() -> void:
	var fire := StandardMaterial3D.new()
	fire.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fire.albedo_color = Color("ffd16b")
	_flash = _puff(fire)
	_muzzle.add_child(_flash)
	_flash.position.z = -1.2

	_smoke_material = StandardMaterial3D.new()
	_smoke_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_smoke_material.albedo_color = Color(0.29, 0.28, 0.31, 0.5)
	_smoke = _puff(_smoke_material)
	add_child(_smoke)


func _puff(material: Material) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radial_segments = 10
	mesh.rings = 5
	mesh.material = material
	var puff := MeshInstance3D.new()
	puff.mesh = mesh
	puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return puff


func _process(delta: float) -> void:
	_clock += delta
	for i in _boats.size():
		var boat := _boats[i]
		var at := boat.position
		boat.position.y = _view.swell(at)
		boat.quaternion = Quaternion(Vector3.UP, _view.water.slope(at.x, at.z)) * Quaternion(Vector3.UP, _boat_yaws[i])

	# Jeder Jäger setzt außerhalb des Bildes zurück.
	_flyby(0, 1.5, Vector3(52, 15, 221), Vector3(62, 18, 110), -0.21, delta)
	_flyby(1, 4.0, Vector3(-37, 21, 22), Vector3(-46, 26, 307), 0.12, delta)

	var since_shot := fposmod(_clock + 5.3, SHOT_INTERVAL)
	_flash.visible = since_shot < 0.20
	if _flash.visible:
		_flash.scale = Vector3(2.4, 2.4, 5.0) * (1.0 - since_shot * 3.0)
	_smoke.visible = since_shot < 2.2
	if _smoke.visible:
		_smoke.global_position = _muzzle.to_global(Vector3(0, 0, -2.0)) + Vector3(-1.6, 1.2, -0.6) * since_shot
		_smoke.scale = Vector3(1.0, 0.8, 1.0) * (3.4 + since_shot * 3.1)
		_smoke_material.albedo_color.a = 0.55 * (1.0 - since_shot / 2.2)


func _flyby(index: int, offset: float, start: Vector3, end: Vector3, bank: float, delta: float) -> void:
	var phase := fposmod(_clock + offset, FLYBY_INTERVAL)
	var plane := _planes[index]
	plane.visible = phase < FLYBY_DURATION
	if plane.visible:
		plane.position = start.lerp(end, phase / FLYBY_DURATION)
		plane.look_at(plane.position + end - start)
		plane.rotate_object_local(Vector3.BACK, bank)
		_props[index].rotate_z(delta * 38.0)
