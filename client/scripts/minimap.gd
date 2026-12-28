extends SubViewport
## Quadratische Karte oben links: Ausschnitt um die eigene Figur, die Blickrichtung zeigt immer nach oben.
## Das Kartenbild entsteht einmal je Map von oben und neu, wenn Wände oder Bäume gefallen sind.
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.

## Halbe Kantenlänge
const RADIUS := 98.0
## Sichtweite in Metern bis zum Rand: zu Fuß, im Fahrzeug, in der Luft
const REACH_FOOT := 60.0
const REACH_VEHICLE := 100.0
const REACH_AIR := 180.0
## Sichtbarkeitsebene, auf der nur die Map liegt, damit keine Figuren im Bild stehen bleiben
const LAYER := 1 << 9
## So lange fliegen nach einer Explosion noch Brocken.
const REDRAW_SECS := 2.5
const OURS := Color(0.35, 0.65, 1.0)
const THEIRS := Color(1.0, 0.3, 0.24)

var _level: LevelData
var _view: LevelView
var _camera := Camera3D.new()
var _stale := 0.0
var _again := false
## Zielringe und Flaggen wechseln die Farbe; die Ziele zeichnet `draw` selbst.
var _skip := {}
var _reach := REACH_FOOT
var _area := Rect2()


func _init() -> void:
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.rotation = Vector3(-PI / 2.0, 0, 0)
	_camera.cull_mask = LAYER
	_camera.far = 600.0
	add_child(_camera)


## Neue Map: Ausschnitt und Bildgröße festlegen und aufnehmen.
func show_level(level: LevelData, view: LevelView) -> void:
	_level = level
	_view = view
	_stale = 0.0
	_again = false
	_area = Rect2(level.xmin, level.zmin, level.xmax - level.xmin, level.zmax - level.zmin)
	var fine := minf(4.0, 2048.0 / maxf(_area.size.x, _area.size.y))
	size = Vector2i(_area.size * fine)
	_camera.size = _area.size.y
	_camera.position = Vector3(_area.get_center().x, 200.0, _area.get_center().y)
	var env: Environment = view.env.duplicate()
	env.fog_enabled = false
	if level.night:  # Die Karte bleibt auch bei Nacht lesbar.
		env.ambient_light_color = Color.WHITE
		env.ambient_light_energy = 0.95
	_camera.environment = env
	_capture()


## Hält das Zeichnen der Karte an und holt es beim Loslassen nach.
func hold(on: bool) -> void:
	set_process(not on)
	render_target_update_mode = SubViewport.UPDATE_DISABLED if on else SubViewport.UPDATE_ONCE


## Wände oder Bäume haben sich geändert.
func changed() -> void:
	# Eine laufende Frist nicht verlängern, sonst bliebe das Bild unter Dauerbeschuss alt.
	if _stale > 0.0:
		_again = true
	else:
		_stale = REDRAW_SECS


func _process(delta: float) -> void:
	if _stale > 0.0:
		_stale -= delta
		if _stale <= 0.0:
			_capture()
			if _again:
				_again = false
				_stale = REDRAW_SECS


func _capture() -> void:
	_skip = {_view.clouds: true}
	for flag: Dictionary in _view.flags:
		_skip[flag.cloth] = true
		_skip[flag.ring] = true
	_mark(_view)
	render_target_update_mode = SubViewport.UPDATE_ONCE


func _mark(node: Node) -> void:
	if _skip.has(node):
		return
	if node is VisualInstance3D:
		node.layers |= LAYER
	for child in node.get_children():
		_mark(child)


## Zieht einen Punkt außerhalb auf den Rand, `gap` Pixel nach innen.
static func _to_edge(p: Vector2, gap: float) -> Vector2:
	var most := maxf(absf(p.x), absf(p.y))
	return p if most <= RADIUS - gap else p * (RADIUS - gap) / most


## Lage auf der Minimap relativ zu ihrer Mitte, in Pixeln.
static func place(world: Vector3, me: Vector3, heading: float, reach: float) -> Vector2:
	return Vector2(world.x - me.x, world.z - me.z).rotated(heading) * RADIUS / reach


func draw(c: Control, hud: Hud, mid: Vector2, delta: float) -> void:
	var game := hud.game
	var s := game.latest
	var ride := game.my_vehicle()
	var me: Vector3 = ride.pos if not ride.is_empty() else game.predicted_position()
	var heading := game.camera.global_rotation.y
	var wide := REACH_FOOT if ride.is_empty() or not Game.mobile(ride.type) else REACH_AIR if ride.type in [2, 3] else REACH_VEHICLE
	_reach = lerpf(wide, _reach, exp(-delta * 4.0))
	var frame := Rect2(mid - Vector2.ONE * RADIUS, Vector2.ONE * RADIUS * 2.0)
	c.draw_rect(frame.grow(2.0), Color(0, 0, 0, 0.6))
	c.draw_rect(frame, Color(0.12, 0.15, 0.17, 0.9))
	_ground(c, mid, me, heading)
	var spot := func(world: Vector3) -> Vector2: return place(world, me, heading, _reach)
	for i in game.level.objectives.size():
		var o: Dictionary = game.level.objectives[i]
		var owner := game.goal_owner(i)
		var tone := Color(0.8, 0.8, 0.76) if owner == 0 else OURS if game.goal_done(i) else THEIRS
		var open: bool = game.goal_open(i) or game.goal_attacked(i)
		var p: Vector2 = spot.call(Vector3(o.x, 0, o.z))
		# Zu weit weg: offene Ziele bleiben am Rand stehen und zeigen die Richtung.
		var inside := _to_edge(p, 13.0)
		if inside != p and not open:
			continue
		var r := 12.0 if inside == p else 9.0
		p = inside
		hud._diamond(c, mid + p, r, Color(tone.darkened(0.6), 0.9 if open else 0.6), tone)
		hud._text(c, mid + p + Vector2(0, 5 if r > 10.0 else 4), game.level.labels[i], 14 if r > 10.0 else 11, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, true)
	for id: int in s.vehicles:
		var v: Dictionary = s.vehicles[id]
		var p: Vector2 = spot.call(v.pos)
		if v.alive and Game.mobile(v.type) and not game.enemy_vehicle(v) and not (game.me.in_vehicle and id == game.me.vehicle) and _to_edge(p, 5.0) == p:
			c.draw_rect(Rect2(mid + p - Vector2(4, 4), Vector2(8, 8)), Color(0, 0, 0, 0.7))
			c.draw_rect(Rect2(mid + p - Vector2(3, 3), Vector2(6, 6)), Color(0.85, 0.92, 0.8))
	for id: int in s.entities:
		var e: Dictionary = s.entities[id]
		if id == game.my_id or (e.bot and not (e.alive and e.spotted)) or not (e.alive or e.down):
			continue
		var p: Vector2 = spot.call(e.pos)
		var inside := _to_edge(p, 6.0)
		if e.bot and inside != p:
			continue
		p = inside
		c.draw_circle(mid + p, 5.0, Color(0, 0, 0, 0.7))
		c.draw_circle(mid + p, 3.8, THEIRS if e.bot else OURS if e.alive else Color(1.0, 0.8, 0.3))
	c.draw_colored_polygon(PackedVector2Array([mid + Vector2(0, -9), mid + Vector2(6, 7), mid + Vector2(0, 3), mid + Vector2(-6, 7)]), Color(1.0, 0.9, 0.3))
	c.draw_rect(frame, Color(0.85, 0.88, 0.9, 0.55), false, 1.5)
	for k in 4:
		var way := Vector2(0, -1).rotated(heading + k * PI / 2.0) * RADIUS * 2.0
		hud._text(c, mid + _to_edge(way, 9.0) + Vector2(0, 5), ["N", "O", "S", "W"][k], 13, Color.WHITE if k == 0 else Color(1, 1, 1, 0.75), HORIZONTAL_ALIGNMENT_CENTER, k == 0)


## Kartenbild, auf das Quadrat und den Rand der Map zugeschnitten.
func _ground(c: Control, mid: Vector2, me: Vector3, heading: float) -> void:
	var window := PackedVector2Array([Vector2(-RADIUS, -RADIUS), Vector2(RADIUS, -RADIUS), Vector2(RADIUS, RADIUS), Vector2(-RADIUS, RADIUS)])
	var sheet := PackedVector2Array()
	for corner: Vector2 in [_area.position, Vector2(_area.end.x, _area.position.y), _area.end, Vector2(_area.position.x, _area.end.y)]:
		sheet.append(place(Vector3(corner.x, 0, corner.y), me, heading, _reach))
	for part in Geometry2D.intersect_polygons(window, sheet):
		var points := PackedVector2Array()
		var uvs := PackedVector2Array()
		for p in part:
			points.append(mid + p)
			uvs.append(((p * _reach / RADIUS).rotated(-heading) + Vector2(me.x, me.z) - _area.position) / _area.size)
		if points.size() >= 3:
			c.draw_polygon(points, PackedColorArray([Color(0.9, 0.9, 0.9)]), uvs, get_texture())
