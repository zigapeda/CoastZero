class_name Hud
extends CanvasLayer
## Anzeige: Ziele, Nachschub, Leben, Munition, Verbündete, Meldungen, Zielfernrohr.

class Canvas:
	extends Control
	var hud: Hud

	func _draw() -> void:
		hud.paint(self)


const BOARD_WIDTH := 520.0
const CLASS_CARD := Vector2(276, 120)
## Breite des Streifens mit den Klassenkarten rechts neben den Karten.
const CLASS_PANEL := 300.0
const TEAM_CARD := Vector2(340, 184)

var game: Game
var menu_open := false
var _canvas: Canvas
var _menu: PanelContainer
var _admin: PanelContainer
var _admin_button := Button.new()
var report: PanelContainer


func _ready() -> void:
	_canvas = Canvas.new()
	_canvas.hud = self
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	_menu = PanelContainer.new()
	_menu.set_anchors_preset(Control.PRESET_CENTER)
	_menu.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_menu.grow_vertical = Control.GROW_DIRECTION_BOTH
	_menu.visible = false
	var column := VBoxContainer.new()
	column.custom_minimum_size = Vector2(280, 0)
	_menu.add_child(column)
	var resume := Button.new()
	resume.text = "Weiterspielen"
	resume.pressed.connect(toggle_menu)
	column.add_child(resume)
	_admin_button.text = "Serververwaltung"
	_admin_button.pressed.connect(func() -> void:
		_menu.visible = false
		_admin.visible = true)
	column.add_child(_admin_button)
	column.add_child(preload("res://scripts/graphics.gd").new())
	var fault := Button.new()
	fault.text = "Fehler melden (F12)"
	fault.pressed.connect(open_report)
	column.add_child(fault)
	var leave := Button.new()
	leave.text = "Verbindung trennen"
	leave.pressed.connect(func() -> void: game.disconnect_now())
	column.add_child(leave)
	var quit := Button.new()
	quit.text = "Spiel beenden"
	quit.pressed.connect(func() -> void:
		game.disconnect_now()
		get_tree().quit())
	column.add_child(quit)
	add_child(_menu)
	_admin = preload("res://scripts/admin_menu.gd").new(game)
	_admin.visible = false
	_admin.closed.connect(func() -> void:
		_admin.visible = false
		_menu.visible = true)
	add_child(_admin)
	report = preload("res://scripts/bug_report.gd").new(game)
	report.visible = false
	report.closed.connect(func() -> void:
		report.visible = false
		menu_open = true
		toggle_menu())
	add_child(report)


func open_report() -> void:
	if game.latest.is_empty() or report.visible:
		return
	if menu_open:
		_menu.visible = false
		_admin.visible = false
	menu_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	report.visible = true
	report.open()


func toggle_menu() -> void:
	menu_open = not menu_open
	_menu.visible = menu_open
	_admin.visible = false
	_admin_button.visible = game.admin_available
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if menu_open or game._map_open else Input.MOUSE_MODE_CAPTURED


func _process(_delta: float) -> void:
	_canvas.queue_redraw()


func _text(c: Control, at: Vector2, text: String, size := 18, color := Color.WHITE, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var font := ThemeDB.fallback_font
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var x := at.x
	if align == HORIZONTAL_ALIGNMENT_CENTER:
		x -= width / 2.0
	elif align == HORIZONTAL_ALIGNMENT_RIGHT:
		x -= width
	c.draw_string_outline(font, Vector2(x, at.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, Color(0, 0, 0, 0.75))
	c.draw_string(font, Vector2(x, at.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func _bar(c: Control, rect: Rect2, value: float, color: Color) -> void:
	c.draw_rect(rect, Color(0, 0, 0, 0.55))
	c.draw_rect(Rect2(rect.position, Vector2(rect.size.x * clampf(value, 0.0, 1.0), rect.size.y)), color)


## Bildschirmposition eines Weltpunkts; Vector2.INF, wenn er hinter der Kamera liegt.
func _screen(c: Control, world: Vector3) -> Vector2:
	var camera := game.camera
	if camera.is_position_behind(world):
		return Vector2.INF
	return camera.unproject_position(world) * c.get_global_transform_with_canvas().affine_inverse().get_scale()


func paint(c: Control) -> void:
	var size := c.size
	var mid := size / 2.0
	if game.team_screen():
		_teams(c, size)
		return
	if not game.connected or game.latest.is_empty():
		_text(c, mid, "Verbinde mit %s:%d …" % [game.host, game.port], 24, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		return
	var s := game.latest
	var me := game.me
	if game.replay != null:
		_replay_bar(c, size)
	if game._map_open:
		if game.overview:
			_overview(c, size, s)
		else:
			_deploy(c, size, s, me)
		_objectives(c, size, s)
		_team(c)
		return
	if game.scoped:
		_scope(c, size)
	if game.tank_optic():
		_tank_optic(c, size, me)
	_markers(c, size)
	_repair_bars(c)
	_objectives(c, size, s)
	_team(c)
	if me.alive and not game.scoped and not game.tank_optic():
		game.minimap.draw(c, self, Vector2(size.x - 20.0 - game.minimap.RADIUS, 68.0 + game.minimap.RADIUS), get_process_delta_time())
	for i in game.feed.size():
		_text(c, Vector2(size.x - 16, 98.0 + 2.0 * game.minimap.RADIUS + i * 22), game.feed[i].text, 16, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
	_status(c, size, me)
	if me.alive and me.in_vehicle and not game.scoped:
		_seat_plan(c, Vector2(mid.x, size.y - 88.0), me)
	_crosshair(c, mid, me)
	_reload_ring(c, mid, me)

	_damage_numbers(c)
	if game.hit_t > 0.0 or game.kill_t > 0.0:
		var tone := Color(1.0, 0.25, 0.2) if game.kill_t > 0.0 else Color.WHITE
		for d: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			c.draw_line(mid + d * 6, mid + d * (16 if game.kill_t > 0.0 else 13), tone, 2.5)
	if game.damage_t > 0.0 and me.alive:
		var to := game.damage_from - game.camera.position
		var angle := wrapf(atan2(-to.x, -to.z) - game.yaw, -PI, PI)
		var screen_angle := -PI / 2.0 - angle
		c.draw_arc(mid, 90.0, screen_angle - 0.35, screen_angle + 0.35, 12, Color(1.0, 0.15, 0.1, minf(1.0, game.damage_t)), 9.0)

	if game.banner_t > 0.0 and s.phase == 0:
		_text(c, Vector2(mid.x, size.y * 0.24), game.banner, 26, game.banner_color, HORIZONTAL_ALIGNMENT_CENTER)
	_revive_hint(c, size, me)
	_battle_area(c, size, me)
	if game.gliding():
		_text(c, Vector2(mid.x, size.y * 0.66), "Fallschirm – mit WASD lenken", 20, Color(0.7, 0.9, 1.0), HORIZONTAL_ALIGNMENT_CENTER)
	var pickup := game.weapon_in_reach() if game.vehicle_in_reach() < 0 else -1
	if pickup >= 0:
		var kind: int = s.devices[pickup].type - Game.DEV_WEAPON
		_text(c, Vector2(mid.x, size.y * 0.76), "E – %s aufheben (tauscht deine Hauptwaffe)" % Game.GUN_NAMES[kind], 20, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	var reach := game.vehicle_in_reach()
	if reach >= 0:
		var label: String = Game.VEHICLE_NAMES[s.vehicles[reach].type]
		var needs := game.vehicle_locked(reach)
		if needs >= 0:
			_text(c, Vector2(mid.x, size.y * 0.72), "%s gesperrt – erst %s %s erobern" % [label, game.level.labels[needs], game.level.objectives[needs].name], 22, Color(1.0, 0.75, 0.65), HORIZONTAL_ALIGNMENT_CENTER)
		else:
			_text(c, Vector2(mid.x, size.y * 0.72), ("E – %s bemannen" if not Game.mobile(s.vehicles[reach].type) else "E – %s besteigen") % label, 22, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	if not me.alive and s.phase == 0:
		var line := "Warte auf einen Sanitäter – noch %.0f s" % ceilf(me.down)
		if s.tickets == 0:
			line = "Kein Nachschub – nur ein Sanitäter kann dich zurückholen"
		elif not _medic_alive():
			line = "Kein Sanitäter im Einsatz – noch %.0f s" % ceilf(me.down)
		if s.tickets > 0:
			_text(c, Vector2(mid.x, size.y * 0.42 + 74), "Leertaste halten – aufgeben und Einstiegspunkt wählen", 20, Color(1.0, 0.92, 0.6), HORIZONTAL_ALIGNMENT_CENTER)
			_bar(c, Rect2(mid.x - 120, size.y * 0.42 + 86, 240, 6), game.confirm_hold / Game.CONFIRM_SECS, Color(1.0, 0.85, 0.3))
		_text(c, Vector2(mid.x, size.y * 0.42), "Am Boden", 40, Color(1.0, 0.45, 0.4), HORIZONTAL_ALIGNMENT_CENTER)
		_text(c, Vector2(mid.x, size.y * 0.42 + 36), line, 22, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	if s.phase != 0:
		c.draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.45))
		var result: int = clampi(s.phase, 1, 3) - 1
		_text(c, Vector2(mid.x, size.y * 0.17), ["SIEG", "NIEDERLAGE", "UNENTSCHIEDEN"][result], 72, [Color(0.6, 0.9, 1.0), Color(1.0, 0.45, 0.4), Color(1.0, 0.92, 0.6)][result], HORIZONTAL_ALIGNMENT_CENTER)
		_text(c, Vector2(mid.x, size.y * 0.17 + 44), _result_text(s), 24, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		_text(c, Vector2(mid.x, size.y * 0.17 + 84), "Als Nächstes: %s" % game.next_round_text(), 22, Color(1.0, 0.92, 0.6), HORIZONTAL_ALIGNMENT_CENTER)
		_text(c, Vector2(mid.x, size.y * 0.17 + 114), "Enter – weiter (automatisch in %d s)" % s.restart_in, 20, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		_scoreboards(c, Vector2(mid.x, size.y * 0.17 + 160))
	elif Input.is_physical_key_pressed(KEY_TAB):
		_scoreboards(c, Vector2(mid.x, size.y * 0.25))
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and game.autopilot == null and game.replay == null and not menu_open and s.phase == 0:
		_text(c, Vector2(mid.x, size.y * 0.6), "Klicken, um zu steuern · Esc öffnet das Menü", 20, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)


func _replay_bar(c: Control, size: Vector2) -> void:
	var r := game.replay
	_bar(c, Rect2(0, size.y - 6.0, size.x, 6), r.clock / maxf(r.length, 1.0), Color(1.0, 0.85, 0.3))
	var state := "Ende" if r.at_end() else "Pause" if r.paused else "%s×" % String.num(r.speed, 2)
	_text(c, Vector2(size.x / 2.0, size.y - 34.0), "„%s“" % r.text.replace("\n", " ").left(90), 16, Color(1.0, 0.92, 0.6), HORIZONTAL_ALIGNMENT_CENTER)
	_text(c, Vector2(size.x / 2.0, size.y - 14.0), "%.1f s vor der Meldung · Tick %d · %s · Leertaste Pause · ←/→ 5 s · ↑/↓ Tempo · Esc Ende" % [(r.length - r.clock) / 1000.0, game.latest.tick, state], 14, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)


## Warum die Runde so ausging.
func _result_text(s: Dictionary) -> String:
	var all := (1 << game.level.objectives.size()) - 1
	var late: bool = s.time_left == 0
	match game.level.mode:
		LevelData.Mode.ATTACK:
			return "Alle Ziele sind genommen." if s.phase == 1 else "Die Zeit ist um, der Angriff ist gescheitert." if late else "Der Nachschub ist aufgebraucht, der Angriff ist gescheitert."
		LevelData.Mode.DEFEND:
			return "Alle Stellungen sind gefallen." if s.phase == 2 else "Ihr habt bis zum Ende standgehalten." if late else "Der letzte Angreifer ist gefallen."
	if s.phase == 3:
		return "Keine Seite lag vorn."
	if s.done == all or s.theirs == all:
		return "Alle Ziele gehören %s." % ("euch" if s.phase == 1 else "dem Gegner")
	var held := range(game.level.objectives.size()).filter(func(i: int) -> bool: return game.goal_owner(i) == 1).size()
	var lost := range(game.level.objectives.size()).filter(func(i: int) -> bool: return game.goal_owner(i) == -1).size()
	return "Die Zeit ist um: %d zu %d Ziele%s." % [held, lost, ", entschieden durch die längere Führung" if held == lost else ""]


func _crosshair(c: Control, mid: Vector2, me: Dictionary) -> void:
	if not me.alive or game.scoped or game.swimming():
		return
	var outside: bool = me.in_vehicle and not game.rides_ego()
	var opacity := 1.0 if outside else 1.0 - smoothstep(0.0, 0.8, game.ads_blend)
	if opacity <= 0.0:
		return
	var at := mid
	if outside:
		if not game.seat_armed():
			return
		var ray := game.aim_ray()
		var origin: Vector3 = ray[0]
		var dir: Vector3 = ray[1]
		var p := _screen(c, origin + dir * game.aim_range)
		if p == Vector2.INF:
			return
		at = p
		if game.flying():  # Ring: wohin die Maus das Flugzeug lenkt
			var goal := _screen(c, origin + Game.dir_from(game.yaw, game.pitch) * 60.0)
			if goal != Vector2.INF:
				c.draw_arc(goal, 22.0, 0, TAU, 32, Color(1.0, 0.92, 0.6, 0.7), 2.0)
		if game.tank_optic():
			c.draw_circle(at, 1.5, Color.WHITE)
			for d: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
				c.draw_line(at + d * 16.0, at + d * 54.0, OPTIC_COLOR, 1.5)
				c.draw_line(at + d * 16.0 - d.orthogonal() * 6.0, at + d * 16.0 + d.orthogonal() * 6.0, OPTIC_COLOR, 1.5)
			return
		c.draw_arc(at, 10.0, 0, TAU, 24, Color(1, 1, 1, 0.8), 1.5)
	for d: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		c.draw_line(at + d * 4, at + d * 10, Color(1, 1, 1, 0.9 * opacity), 2.0)


## Kurzer Balken, solange Scharfschützengewehr oder Kanone noch nicht schussbereit sind.
func _reload_ring(c: Control, mid: Vector2, me: Dictionary) -> void:
	var v := game.my_vehicle()
	var full := 0.0
	if not v.is_empty():
		full = Game.CRUISER_RELOAD if v.type == Game.CRUISER else 2.5 if v.type in [1, Game.CANNON] and me.seat == 0 else 0.0
	elif me.cls == 1 and game.slot == 0:
		full = 1.2
	if not me.alive or full == 0.0 or me.cooldown <= 0.05:
		return
	_bar(c, Rect2(mid.x - 40, mid.y + 36, 80, 5), 1.0 - me.cooldown / full, Color(1.0, 0.85, 0.3))


const OPTIC_COLOR := Color(1.0, 0.72, 0.42)


## Zieloptik des Panzers: runder Rand, Kompassband, Vergrößerung, Höhenwinkel, Waffen und Sitzplätze.
func _tank_optic(c: Control, size: Vector2, me: Dictionary) -> void:
	_optic_rim(c, size)
	var mid := size / 2.0
	var half := Vector2(size.y * 0.34, size.y * 0.2)
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			var corner := mid + Vector2(half.x * sx, half.y * sy)
			c.draw_line(corner, corner - Vector2(26.0 * sx, 0), OPTIC_COLOR, 2.0)
			c.draw_line(corner, corner - Vector2(0, 26.0 * sy), OPTIC_COLOR, 2.0)
	_compass(c, Vector2(mid.x, mid.y - half.y - 18.0), half.x * 0.95)
	_text(c, mid + Vector2(-half.x - 14.0, -half.y + 14.0), "%d×" % int(Game.OPTIC_POWERS[game.optic]), 20, OPTIC_COLOR, HORIZONTAL_ALIGNMENT_RIGHT)
	_text(c, mid + Vector2(half.x + 14.0, -half.y + 14.0), "%d°" % roundi(rad_to_deg(game.pitch)), 20, OPTIC_COLOR)
	if me.seat == 0:
		var loading: bool = me.cooldown > 0.05
		_text(c, mid + Vector2(half.x + 14.0, half.y - 22.0), "KANONE LÄDT %.1f" % me.cooldown if loading else "KANONE BEREIT", 18, Color(1.0, 0.45, 0.35) if loading else OPTIC_COLOR)
		_text(c, mid + Vector2(half.x + 14.0, half.y), "MG BEREIT", 18, OPTIC_COLOR)


## Dunkler Rand um die runde Linse, nach innen weich.
func _optic_rim(c: Control, size: Vector2) -> void:
	const PARTS := 96
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var dark := Color(0.015, 0.02, 0.02)
	for i in PARTS + 1:
		var a := TAU * i / PARTS
		var way := Vector2(signf(cos(a)) * pow(absf(cos(a)), 0.8), signf(sin(a)) * pow(absf(sin(a)), 0.8))
		for ring: Array in [[0.94, 0.0], [0.975, 0.55], [1.0, 1.0], [2.6, 1.0]]:
			points.append(size / 2.0 + way * Vector2(size.x * 0.475, size.y * 0.62) * float(ring[0]))
			colors.append(Color(dark, ring[1]))
		if i < PARTS:
			for r in 3:
				var k := i * 4 + r
				indices.append_array([k, k + 1, k + 4, k + 1, k + 5, k + 4])
	RenderingServer.canvas_item_add_triangle_array(c.get_canvas_item(), indices, points, colors)


## Kompassband um die Blickrichtung; Norden ist -z.
func _compass(c: Control, at: Vector2, half: float) -> void:
	const SPAN := 75.0
	var bearing := fposmod(-rad_to_deg(game.yaw), 360.0)
	for step in range(ceili((bearing - SPAN) / 3.0), floori((bearing + SPAN) / 3.0) + 1):
		var degrees := step * 3
		var x := at.x + (degrees - bearing) / SPAN * half
		var big := posmod(degrees, 30) == 0
		c.draw_line(Vector2(x, at.y), Vector2(x, at.y - (12.0 if big else 7.0)), OPTIC_COLOR, 2.0 if big else 1.0)
		if big:
			var name: String = {0: "N", 90: "O", 180: "S", 270: "W"}.get(posmod(degrees, 360), str(posmod(degrees, 360)))
			_text(c, Vector2(x, at.y - 18.0), name, 15, OPTIC_COLOR, HORIZONTAL_ALIGNMENT_CENTER)
	c.draw_line(Vector2(at.x, at.y + 3.0), Vector2(at.x, at.y + 9.0), Color.WHITE, 2.0)


## Umriss und Plätze der Fahrzeuge mit mehreren Sitzen von oben, vorn ist -y; Reihenfolge wie F1, F2 …
const SEAT_PLANS := {
	0: [[Vector2(-23, -46), Vector2(23, -46), Vector2(25, 0), Vector2(23, 42), Vector2(18, 47), Vector2(-18, 47), Vector2(-23, 42), Vector2(-25, 0)],
		[Vector2(0, 34), Vector2(0, -31), Vector2(-14, -13), Vector2(14, -13), Vector2(-14, 5), Vector2(14, 5), Vector2(-14, 23), Vector2(14, 23)]],
	1: [[Vector2(-19, 24), Vector2(-19, -20), Vector2(-12, -28), Vector2(12, -28), Vector2(19, -20), Vector2(19, 24), Vector2(14, 29), Vector2(-14, 29)],
		[Vector2(0, -14), Vector2(-9, 11), Vector2(9, 11)]],
	2: [[Vector2(-9, -32), Vector2(9, -32), Vector2(17, -20), Vector2(17, 10), Vector2(8, 20), Vector2(3, 24), Vector2(3, 47), Vector2(-3, 47), Vector2(-3, 24), Vector2(-8, 20), Vector2(-17, 10), Vector2(-17, -20)],
		[Vector2(0, -18), Vector2(-14, 2), Vector2(14, 2)]],
}


## Eigenes Fahrzeug von oben, wie es zur Blickrichtung steht: Plätze grün besetzt, hell der eigene, grau frei.
func _seat_plan(c: Control, at: Vector2, me: Dictionary) -> void:
	var v := game.my_vehicle()
	if not SEAT_PLANS.has(v.get("type", -1)):
		return
	var hull := Transform2D(game.yaw - float(v.yaw), at)
	var line := Color(1, 1, 1, 0.8)
	var outline: PackedVector2Array = hull * PackedVector2Array(SEAT_PLANS[v.type][0])
	c.draw_colored_polygon(outline, Color(0, 0, 0, 0.4))
	outline.append(outline[0])
	c.draw_polyline(outline, line, 1.5, true)
	if v.type == 1:
		var turret := Transform2D(game.yaw - float(v.turret), at)
		c.draw_line(turret * Vector2(0, -14), turret * Vector2(0, -42), line, 3.0, true)
		c.draw_arc(at, 15.0, 0, TAU, 32, Color(line, 0.45), 1.5, true)
	var places: Array = SEAT_PLANS[v.type][1]
	for k in places.size():
		var spot: Vector2 = hull * (places[k] as Vector2)
		var own: bool = me.seat == k
		c.draw_circle(spot, 8.0, Color(0.7, 1.0, 0.65) if own else Color(0.3, 0.72, 0.3) if game.seat_owner(k) != 0 else Color(0.3, 0.33, 0.33, 0.9), true, -1.0, true)
		var font := ThemeDB.fallback_font
		var width := font.get_string_size(str(k + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		c.draw_string(font, spot + Vector2(-width / 2.0, 4.5), str(k + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.BLACK if own else Color.WHITE)


func _scope(c: Control, size: Vector2) -> void:
	var mid := size / 2.0
	var radius := size.y * 0.42
	var width := size.length()
	c.draw_arc(mid, radius + width / 2.0, 0, TAU, 96, Color.BLACK, width)
	c.draw_line(mid - Vector2(radius, 0), mid + Vector2(radius, 0), Color(0, 0, 0, 0.9), 1.0)
	c.draw_line(mid - Vector2(0, radius), mid + Vector2(0, radius), Color(0, 0, 0, 0.9), 1.0)
	c.draw_circle(mid, 2.0, Color(0.9, 0.1, 0.1))


func _objectives(c: Control, size: Vector2, s: Dictionary) -> void:
	var w := 190.0 if game.level.objectives.size() <= 3 else 150.0
	var x := size.x / 2.0 - (w + 10) * game.level.objectives.size() / 2.0 + 5
	for i in game.level.objectives.size():
		var done := game.goal_done(i)
		var active := game.goal_open(i)
		var attacked := game.goal_attacked(i)
		# Blau gehört uns, Rot dem Gegner; noch gesperrte Ziele sind blasser.
		var owner := game.goal_owner(i)
		var color := Color(0.78, 0.78, 0.74) if owner == 0 else Color(0.55, 0.8, 1.0) if done else Color(1.0, 0.55, 0.48)
		if not active:
			color = color.darkened(0.25)
		_text(c, Vector2(x + w / 2.0, 22), "%s  %s" % [game.level.labels[i], game.level.objectives[i].name], 16, color, HORIZONTAL_ALIGNMENT_CENTER)
		var pulse := 0.75 + 0.25 * sin(Time.get_ticks_msec() * 0.012) if attacked else 1.0
		# Leiste: Rot leert sich bis zur Mitte auf Grau, danach füllt sich Blau.
		var p: float = s.progress[i]
		c.draw_rect(Rect2(x, 30, w, 8), Color(0.5 * pulse, 0.5 * pulse, 0.48 * pulse))
		if p < 0.5:
			c.draw_rect(Rect2(x, 30, w * (1.0 - 2.0 * p), 8), Color(0.82 * pulse, 0.2 * pulse, 0.16 * pulse) if active else Color(0.5, 0.2, 0.18))
		else:
			c.draw_rect(Rect2(x, 30, w * (2.0 * p - 1.0), 8), Color(0.25, 0.55, 0.85) if active else Color(0.2, 0.36, 0.52))
		if attacked:
			_text(c, Vector2(x + w / 2.0, 54), "Gegner greift an", 14, Color(1.0, 0.4, 0.35), HORIZONTAL_ALIGNMENT_CENTER)
		elif active and game.goal_contested(i):
			_text(c, Vector2(x + w / 2.0, 54), "umkämpft", 14, Color(1.0, 0.6, 0.3), HORIZONTAL_ALIGNMENT_CENTER)
		elif s.phase == 0 and game.level.section_of(i) > int(s.section):
			_text(c, Vector2(x + w / 2.0, 54), "noch gesperrt", 14, Color(0.7, 0.7, 0.7), HORIZONTAL_ALIGNMENT_CENTER)
		x += w + 10
	_supply(c, s)
	if s.overtime:
		_text(c, Vector2(size.x - 16, 26), "Verlängerung", 20, Color(1.0, 0.6, 0.3), HORIZONTAL_ALIGNMENT_RIGHT)
	else:
		_text(c, Vector2(size.x - 16, 26), "%d:%02d" % [s.time_left / 60, s.time_left % 60], 20, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
	_text(c, Vector2(size.x - 16, 50), "%d FPS" % Engine.get_frames_per_second(), 12, Color(0.8, 0.8, 0.8), HORIZONTAL_ALIGNMENT_RIGHT)


## Links oben: der begrenzte Nachschub der Angreifer, im Gefecht der Zielstand.
func _supply(c: Control, s: Dictionary) -> void:
	var alarm := Color(1.0, 0.55, 0.45)
	if game.limited_supply():
		_text(c, Vector2(16, 26), "Nachschub %d" % s.tickets, 20, Color.WHITE if s.tickets > 0 else alarm)
	elif game.last_wave():
		_text(c, Vector2(16, 26), "Letzte Welle der Gegner!", 20, Color(1.0, 0.92, 0.6))
	elif s.bot_tickets < Net.UNLIMITED:
		_text(c, Vector2(16, 26), "Gegnerischer Nachschub %d" % s.bot_tickets, 20)
	else:
		var held := [0, 0, 0]
		for i in game.level.objectives.size():
			held[game.goal_owner(i) + 1] += 1
		# Gegenstück: SWEEP_SECS im Server.
		if held[2] == game.level.objectives.size():
			_text(c, Vector2(16, 26), "Alle Ziele gehören euch – 30 s halten!", 20, Color(1.0, 0.92, 0.6))
		elif held[0] == game.level.objectives.size():
			_text(c, Vector2(16, 26), "Alle Ziele verloren – holt in 30 s eins zurück!", 20, alarm)
		else:
			_text(c, Vector2(16, 26), "Ziele %d : %d" % [held[2], held[0]], 20)


## Mehr Namen passen links nicht untereinander.
const TEAM_ROWS := 16


func _team(c: Control) -> void:
	var y := 56.0
	var mates := game.mates()
	for id: int in mates.keys().slice(0, TEAM_ROWS):
		var p: Dictionary = mates[id]
		var e: Dictionary = game.latest.entities.get(id, {})
		var color := Color(1.0, 0.92, 0.6) if id == game.my_id else Color.WHITE
		_text(c, Vector2(16, y), "%s · %s" % [p.name, Game.CLASS_NAMES[clampi(p.cls, 0, 3)]], 15, color)
		if not e.is_empty():
			_bar(c, Rect2(16, y + 4, 120, 4), e.hp / 100.0 if e.alive else 0.0, Color(0.35, 0.8, 0.4))
		y += 28
	if mates.size() > TEAM_ROWS:
		_text(c, Vector2(16, y), "und %d weitere" % (mates.size() - TEAM_ROWS), 15)


func _status(c: Control, size: Vector2, me: Dictionary) -> void:
	var y := size.y - 24
	_text(c, Vector2(16, y - 26), "%s · LP %d" % [Game.CLASS_NAMES[clampi(me.cls, 0, 3)], me.hp], 22)
	_bar(c, Rect2(16, y - 16, 240, 12), me.hp / 100.0, Color(0.35, 0.8, 0.4) if me.hp > 35 else Color(0.9, 0.3, 0.25))
	if me.cls == 2:
		var ready: bool = me.ability <= 0.0
		_text(c, Vector2(16, y + 14), "F – Teamheilung bereit" if ready else "Teamheilung in %.0f s" % ceilf(me.ability), 16, Color(0.5, 1.0, 0.6) if ready else Color(0.7, 0.7, 0.7))
	var v := game.my_vehicle()
	if v.is_empty():
		if game.swimming():
			_text(c, Vector2(size.x - 16, y), "Schwimmen – keine Waffen · Umschalt schneller", 17, Color(0.7, 0.9, 1.0), HORIZONTAL_ALIGNMENT_RIGHT)
		elif me.alive:
			_loadout(c, size, me)
		return
	if v.type >= Game.CANNON and v.type != Game.CRUISER and not Game.mobile(v.type):
		_text(c, Vector2(size.x - 16, y - 26), "%s · Zustand %d %%" % [Game.VEHICLE_NAMES[v.type], v.hp], 20, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
		_text(c, Vector2(size.x - 16, y), "Maus zielen · Links feuern · V Ansicht · Rad Zoom · E verlassen", 15, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
		return
	var seat := "Mitfahrer"
	if me.seat == 0:
		seat = "Pilot" if v.type in [2, 3] else "Kapitän" if v.type == Game.CRUISER else "Fahrer"
	elif me.seat == Game.gunner_seat(v.type):
		seat = "Bordschütze"
	var title := "%s · %s · %d an Bord" % [Game.VEHICLE_NAMES[v.type], seat, v.crew] if v.type != 4 else "Flak · Richtschütze"
	_text(c, Vector2(size.x - 16, y - 50), title, 20, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
	var state := "Zustand %d %%" % v.hp
	if v.type == Game.CRUISER:
		state += "  ·  %s" % ("lädt nach %.0f s" % me.cooldown if me.cooldown > 0.05 else "Türme feuerbereit")
	elif v.type != 4:
		state += "  ·  Höhe %.0f m" % maxf(0.0, v.pos.y - maxf(0.0, game.level.surface(v.pos.x, v.pos.z)))
	if v.type == 3 and me.seat == 0:
		state += "  ·  Bomben %d/5" % me.get("bombs", 0)
	_text(c, Vector2(size.x - 16, y - 26), state, 18, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
	var help: String = ["W/S Fahrt · A/D Ruder · E aussteigen", "W/S Fahrt · A/D drehen · Links Kanone · Rechts MG · E aussteigen",
		"WASD fliegen · Leertaste steigen · C sinken · E abspringen", "W Gas (startet selbst) · Maus zurück steigt, vor sinkt · S langsamer · Rechts Bombe · E abspringen",
		"Maus richten · Klick halten feuert · E aussteigen"][v.type] if v.type <= 4 else \
		"W/S Fahrt · A/D Ruder · Maus zielen · Links Salve (beide Türme) · E verlassen"
	if me.seat != 0:
		help = "Geschützt im Panzer – E aussteigen" if v.type == 1 else "Klick schießen · Rechts zielen · R nachladen · 1/2 Waffe · E aussteigen" if game.rides_ego() else "Maus zielen · Klick schießen · E aussteigen"
	if not game.rides_ego():
		help += " · V Ansicht · Rad Zoom"
	_text(c, Vector2(size.x - 16, y), help, 15, Color(0.9, 0.9, 0.9), HORIZONTAL_ALIGNMENT_RIGHT)
	var seats: int = Game.SEAT_COUNT.get(v.type, 0)
	for k in seats:
		var owner := game.seat_owner(k)
		var role := "Mitfahrer"
		if k == 0:
			role = "Pilot" if v.type == 2 else "Fahrer"
		elif k == Game.gunner_seat(v.type):
			role = "Bordschütze"
		var who := "frei" if owner == 0 else game.display_name(owner)
		_text(c, Vector2(size.x - 16, y - 80 - (seats - 1 - k) * 18), "%s: %s  F%d" % [role, who, k + 1], 14, Color(1.0, 0.92, 0.6) if owner == game.my_id else Color(0.6, 0.9, 0.65) if owner == 0 else Color(0.7, 0.7, 0.7), HORIZONTAL_ALIGNMENT_RIGHT)
	if game.rides_ego():
		var spare: String = "∞" if me.reserve == 255 else str(me.reserve)
		var ammo := "lädt nach …" if me.reload > 0.0 else "Munition %d / %s" % [me.ammo, spare]
		_text(c, Vector2(size.x - 16, y - 88 - seats * 18), "%s · %s" % [Game.GUN_NAMES[clampi(me.gun, 0, 3)] if game.slot == 0 else "Pistole", ammo], 20, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
	if game.pilotless():
		_text(c, Vector2(size.x / 2.0, size.y * 0.3), "Kein Pilot! F1 übernehmen · E abspringen", 28, Color(1.0, 0.45, 0.35), HORIZONTAL_ALIGNMENT_CENTER)


func _revive_hint(c: Control, size: Vector2, me: Dictionary) -> void:
	if not me.alive or me.cls != 2 or me.in_vehicle:
		return
	for id: int in game.latest.entities:
		var e: Dictionary = game.latest.entities[id]
		if not game.revivable(e) or e.pos.distance_to(me.pos) > 2.6:
			continue
		_text(c, Vector2(size.x / 2.0, size.y * 0.66), ("Klick – %s wiederbeleben" if game.slot == 2 else "3 – Defibrillator für %s ziehen") % game.display_name(id), 22, Color(0.5, 1.0, 0.6), HORIZONTAL_ALIGNMENT_CENTER)
		return


## Gegenstück: OUTSIDE_SECS in server/src/sim/vehicles.rs; die verstrichene Zeit schickt der Server mit (me.outside).
const OUTSIDE_SECS := 8.0


## Warnung mit Countdown, solange das eigene Flugzeug oder der Hubschrauber außerhalb des Kampfgebiets ist.
func _battle_area(c: Control, size: Vector2, me: Dictionary) -> void:
	var outside: float = me.get("outside", 0.0)
	if not me.alive or not me.in_vehicle or outside <= 0.0:
		return
	var left := maxf(0.0, OUTSIDE_SECS - outside)
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * 8.0)
	c.draw_rect(Rect2(Vector2.ZERO, size), Color(0.8, 0.05, 0.0, 0.10 + 0.08 * pulse))
	_text(c, Vector2(size.x / 2.0, size.y * 0.3), "Du verlässt das Kampfgebiet!", 34, Color(1.0, 0.4, 0.3), HORIZONTAL_ALIGNMENT_CENTER)
	_text(c, Vector2(size.x / 2.0, size.y * 0.3 + 40), "Kehr um – noch %.0f s" % ceilf(left), 26, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)


func _medic_alive() -> bool:
	for id: int in game.latest.entities:
		var e: Dictionary = game.latest.entities[id]
		if id != game.my_id and not e.foe and not e.bot and e.alive and e.cls == 2:
			return true
	return false


## Schaden steigt am getroffenen Ort auf und verblasst.
func _damage_numbers(c: Control) -> void:
	for n: Dictionary in game.damage_numbers:
		var p := _screen(c, n.at)
		if p == Vector2.INF:
			continue
		var fade: float = 1.0 - smoothstep(0.5, 0.9, n.t)
		# Kopftreffer sind größer, gelb und beschriftet.
		var tone := Color(1.0, 0.85, 0.3, fade) if n.head else Color(1.0, 1.0, 1.0, fade)
		var label := "%d Kopf" % n.value if n.head else str(n.value)
		if n.get("vehicle", false):
			# Orange für Fahrzeuge, grau, wenn die Panzerung hält.
			tone = Color(1.0, 0.62, 0.25, fade) if n.value > 0 else Color(0.75, 0.75, 0.75, fade)
			label = str(n.value) if n.value > 0 else "prallt ab"
		_text(c, p + Vector2(n.side + 22.0, -18.0 - n.t * 45.0), label, 25 if n.head else 19, tone, HORIZONTAL_ALIGNMENT_CENTER)


const SPAWN_RADIUS := 15.0


func _map_allies(c: Control, s: Dictionary) -> void:
	for id: int in s.entities:
		var e: Dictionary = s.entities[id]
		if id == game.my_id or e.foe or not (e.alive or e.down):
			continue
		var p := _screen(c, e.pos)
		if e.bot:
			c.draw_circle(p, 3.5, Color(0.4, 0.75, 1.0) if e.alive else Color(1.0, 0.45, 0.4))
			continue
		c.draw_circle(p, 5.0, Color(0.4, 0.75, 1.0) if e.alive else Color(1.0, 0.45, 0.4))
		_text(c, p + Vector2(0, -8), game.display_name(id), 13, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)


## Übersichtskarte (M): Ziele, Verbündete, Fahrzeuge, aufgeklärte Gegner und der eigene Standort.
func _overview(c: Control, size: Vector2, s: Dictionary) -> void:
	for id: int in s.vehicles:
		var v: Dictionary = s.vehicles[id]
		if v.alive and Game.mobile(v.type) and not game.enemy_vehicle(v):
			var p := _screen(c, v.pos)
			c.draw_rect(Rect2(p - Vector2(4, 4), Vector2(8, 8)), Color(0.85, 0.9, 0.8))
			_text(c, p + Vector2(0, 18), Game.VEHICLE_NAMES[v.type], 12, Color(0.85, 0.9, 0.8), HORIZONTAL_ALIGNMENT_CENTER)
	for i in game.level.objectives.size():
		var o: Dictionary = game.level.objectives[i]
		var p := _screen(c, Vector3(o.x, 0, o.z))
		var owner := game.goal_owner(i)
		var color := Color(0.75, 0.75, 0.72) if owner == 0 else Color(0.3, 0.6, 1.0) if game.goal_done(i) else Color(1.0, 0.4, 0.32)
		# Der Kreis zeigt die Einnahmezone.
		c.draw_arc(p, p.distance_to(_screen(c, Vector3(o.x + o.radius, 0, o.z))), 0, TAU, 48, color, 3.0 if game.goal_open(i) else 1.5, true)
		_text(c, p + Vector2(0, 7), game.level.labels[i], 20, color.lightened(0.5), HORIZONTAL_ALIGNMENT_CENTER)
	_map_allies(c, s)
	for e: Dictionary in s.entities.values():
		if e.foe and e.alive and e.spotted:
			c.draw_circle(_screen(c, e.pos), 5.0, Color(1.0, 0.25, 0.2))
	var at := _screen(c, game.my_vehicle().pos if game.me.in_vehicle and not game.my_vehicle().is_empty() else game.predicted_position())
	var ahead := Vector2(-sin(game.yaw), -cos(game.yaw))
	var across := ahead.orthogonal()
	c.draw_colored_polygon(PackedVector2Array([at + ahead * 14.0, at - ahead * 8.0 + across * 8.0, at - ahead * 4.0, at - ahead * 8.0 - across * 8.0]), Color(1.0, 0.9, 0.3))
	_text(c, at + Vector2(0, -18), "Du", 14, Color(1.0, 0.92, 0.6), HORIZONTAL_ALIGNMENT_CENTER)
	_text(c, Vector2((size.x - CLASS_PANEL) / 2.0, size.y - 22), "%s · M schließt die Karte" % game.level.title(), 18, Color(1.0, 0.92, 0.6), HORIZONTAL_ALIGNMENT_CENTER)
	_class_panel(c, size, game.picked_class)
	_redeploy_button(c, size, s)
	_team_button(c, size)


## Einstiegskarte: Verbündete, offene Ziele und wählbare Punkte.
func _deploy(c: Control, size: Vector2, s: Dictionary, me: Dictionary) -> void:
	for i in game.level.objectives.size():
		# Eigene Ziele sind Einstiegspunkte, außer der Gegner steht gerade darin.
		if not game.goal_open(i) or (game.goal_done(i) and not game.goal_contested(i)):
			continue
		var o: Dictionary = game.level.objectives[i]
		var p := _screen(c, Vector3(o.x, 0, o.z))
		c.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -9), p + Vector2(8, 0), p + Vector2(0, 9), p + Vector2(-8, 0)]), Color(1.0, 0.45, 0.35))
		_text(c, p + Vector2(0, 26), "%s %s" % [game.level.labels[i], o.name], 14, Color(1.0, 0.75, 0.65), HORIZONTAL_ALIGNMENT_CENTER)
	_map_allies(c, s)
	var hover := spawn_at(c.get_local_mouse_position())
	for point in game.spawn_points():
		var p := _screen(c, point.pos)
		var chosen: bool = point.id == game.spawn_choice
		c.draw_circle(p, SPAWN_RADIUS + (3.0 if point.id == hover else 0.0), Color(1.0, 0.85, 0.3) if chosen else Color(0.2, 0.5, 0.85))
		c.draw_arc(p, SPAWN_RADIUS + 3.0, 0, TAU, 32, Color.WHITE, 2.0, true)
		_text(c, p + Vector2(0, 6), str(point.id), 17, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		_text(c, p + Vector2(0, 36), point.name, 17, Color(1.0, 0.92, 0.6) if chosen else Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	var line := "Einstiegspunkt anklicken oder Zahl drücken"
	if me.respawn > 0.0:
		line = "Wiedereinstieg in %.0f s – %s" % [ceilf(me.respawn), "Einstiegspunkt wählen" if game.spawn_choice == 0 else "Punkt gewählt"]
	_text(c, Vector2((size.x - CLASS_PANEL) / 2.0, size.y - 32), line, 26, Color(1.0, 0.92, 0.6), HORIZONTAL_ALIGNMENT_CENTER)
	_class_panel(c, size, game.wanted_class)
	_team_button(c, size)


## Streifen rechts neben beiden Karten.
func _class_panel(c: Control, size: Vector2, chosen: int) -> void:
	c.draw_rect(Rect2(size.x - CLASS_PANEL, 0, CLASS_PANEL, size.y), Color(0, 0, 0, 0.45))
	_text(c, Vector2(size.x - CLASS_PANEL / 2.0, 82), "Klasse anklicken", 18, Color(1.0, 0.92, 0.6), HORIZONTAL_ALIGNMENT_CENTER)
	var hover := class_at(c.get_local_mouse_position())
	for k in Game.CLASS_NAMES.size():
		var rect := class_rect(size, k)
		c.draw_rect(rect, Color(0.32, 0.27, 0.1, 0.92) if k == chosen else Color(0.2, 0.27, 0.34, 0.92) if k == hover else Color(0.1, 0.13, 0.16, 0.92))
		c.draw_rect(rect, Color(1.0, 0.85, 0.3) if k == chosen else Color(1, 1, 1, 0.8 if k == hover else 0.3), false, 2.0)
		var at := rect.position + Vector2(12, 0)
		_text(c, at + Vector2(0, 25), Game.CLASS_NAMES[k], 20, Color(1.0, 0.92, 0.6) if k == chosen else Color.WHITE)
		_text(c, at + Vector2(0, 47), "%s · %s" % [Game.GUN_NAMES[k], Game.GUN_SWEET[k]], 14)
		_text(c, at + Vector2(0, 66), "%s · %s" % Game.GADGET_NAMES[k], 14)
		for i in 2:
			_text(c, at + Vector2(0, 90 + i * 18), Game.CLASS_HINTS[k][i], 14, Color(0.75, 0.85, 0.9))


func class_rect(size: Vector2, k: int) -> Rect2:
	return Rect2(Vector2(size.x - (CLASS_PANEL + CLASS_CARD.x) / 2.0, 94 + k * (CLASS_CARD.y + 8)), CLASS_CARD)


## Klasse unter dem Zeiger, sonst -1.
func class_at(at: Vector2) -> int:
	for k in Game.CLASS_NAMES.size():
		if game._map_open and class_rect(_canvas.size, k).has_point(at):
			return k
	return -1


## Knopf unter den Klassenkarten der Übersichtskarte.
func redeploy_rect(size: Vector2) -> Rect2:
	return Rect2(class_rect(size, 4).position + Vector2(0, 4), Vector2(CLASS_CARD.x, 44))


func _redeploy_button(c: Control, size: Vector2, s: Dictionary) -> void:
	var rect := redeploy_rect(size)
	var on := game.can_redeploy()
	var hover := on and rect.has_point(c.get_local_mouse_position())
	c.draw_rect(rect, Color(0.2, 0.6, 0.28) if hover else Color(0.14, 0.45, 0.2) if on else Color(0.2, 0.2, 0.2, 0.8))
	c.draw_rect(rect, Color(1, 1, 1, 0.9 if on else 0.25), false, 2.0)
	_text(c, rect.get_center() + Vector2(0, 7), "Wiedereinstieg", 20, Color.WHITE if on else Color(0.6, 0.6, 0.6), HORIZONTAL_ALIGNMENT_CENTER)
	var note := "" if not game.limited_supply() else "kostet 1 Nachschub" if s.tickets > 0 else "kein Nachschub mehr"
	if game.picked_class == game.me.cls:
		note = "erst eine andere Klasse wählen"
	_text(c, Vector2(rect.get_center().x, rect.end.y + 20), note, 14, Color(0.85, 0.85, 0.85), HORIZONTAL_ALIGNMENT_CENTER)


## Knopf links unten auf beiden Karten.
func team_button(size: Vector2) -> Rect2:
	return Rect2(16, size.y - 124, 210, 44)


func _team_button(c: Control, size: Vector2) -> void:
	var rect := team_button(size)
	var hover := rect.has_point(c.get_local_mouse_position())
	c.draw_rect(rect, Color(0.2, 0.27, 0.34, 0.92) if hover else Color(0.1, 0.13, 0.16, 0.92))
	c.draw_rect(rect, Color(1, 1, 1, 0.8 if hover else 0.3), false, 2.0)
	_text(c, rect.get_center() + Vector2(0, 6), "T – Team wechseln", 18, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)


func team_rect(size: Vector2, t: int) -> Rect2:
	return Rect2(size / 2.0 + Vector2((t - 1) * TEAM_CARD.x + (t - 0.5) * 32.0, -TEAM_CARD.y / 2.0), TEAM_CARD)


## Teamkarte unter dem Zeiger, sonst -1.
func team_at(at: Vector2) -> int:
	for t in 2:
		if team_rect(_canvas.size, t).has_point(at):
			return t
	return -1


## Teamwahl: nach dem Beitritt und später über die Karte. Die Farben sind die der Startseiten auf den Übersichtskarten.
func _teams(c: Control, size: Vector2) -> void:
	c.draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.55))
	var top := size.y / 2.0 - TEAM_CARD.y / 2.0
	_text(c, Vector2(size.x / 2.0, top - 64), "Team wählen", 40, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_text(c, Vector2(size.x / 2.0, top - 28), game.level.title(), 20, Color(1.0, 0.92, 0.6), HORIZONTAL_ALIGNMENT_CENTER)
	var hover := team_at(c.get_local_mouse_position())
	var joined := not game.latest.is_empty()
	for t in 2:
		var rect := team_rect(size, t)
		var info := game.team_info(t)
		var open := game.can_join(t)
		var tone := Color("2f7fd0") if t == 0 else Color("d08a2f")
		var chosen := game.wanted_team == t + 1
		c.draw_rect(rect, Color(0.2, 0.27, 0.34, 0.95) if t == hover and open else Color(0.1, 0.13, 0.16, 0.95))
		c.draw_rect(Rect2(rect.position, Vector2(rect.size.x, 8)), tone)
		c.draw_rect(rect, Color(1.0, 0.85, 0.3) if chosen else Color(1, 1, 1, 0.8 if t == hover and open else 0.3), false, 2.0)
		var mid := Vector2(rect.get_center().x, rect.position.y)
		_text(c, mid + Vector2(0, 56), "Team %d" % (t + 1), 34, Color.WHITE if open else Color(0.6, 0.6, 0.6), HORIZONTAL_ALIGNMENT_CENTER)
		_text(c, mid + Vector2(0, 92), info.task, 18, Color(1.0, 0.92, 0.6), HORIZONTAL_ALIGNMENT_CENTER)
		_text(c, mid + Vector2(0, 128), "%d %s · %d %s" % [info.humans, "Mensch" if info.humans == 1 else "Menschen", info.bots, "Bot" if info.bots == 1 else "Bots"], 18, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		var note := "Taste %d" % (t + 1)
		if joined and t == game.team:
			note = "dein Team"
		elif not open:
			note = "kein Nachschub mehr"
		elif joined and game.alive():
			note = "Wechsel kostet einen Wiedereinstieg"
		_text(c, mid + Vector2(0, 164), note, 15, Color(0.75, 0.85, 0.9), HORIZONTAL_ALIGNMENT_CENTER)


## Kennung des Einstiegspunkts unter dem Zeiger, sonst 0.
func spawn_at(at: Vector2) -> int:
	for point in game.spawn_points():
		if _screen(_canvas, point.pos).distance_to(at) <= SPAWN_RADIUS + 9.0:
			return point.id
	return 0


## Die vier Slots rechts unten; der gewählte ist hervorgehoben.
func _loadout(c: Control, size: Vector2, me: Dictionary) -> void:
	var cls := clampi(me.cls, 0, 3)
	var held := clampi(me.gun, 0, 3)  # Hauptwaffe in der Hand, auch eine aufgehobene
	var names := [Game.GUN_NAMES[held], "Pistole", Game.GADGET_NAMES[cls][0], Game.GADGET_NAMES[cls][1]]
	for i in 4:
		var active := i == game.slot
		var info := ""
		var usable := true
		if i >= 2 and Game.GADGET_MAX[cls][i - 2] > 0:
			var left: int = me.charges[i - 2]
			usable = left > 0
			info = " ×%d" % left
			if left < Game.GADGET_MAX[cls][i - 2]:
				info += " (+1 in %d s)" % me.recharge[i - 2]
		var color := Color(1.0, 0.92, 0.6) if active else Color(0.8, 0.8, 0.8)
		if not usable:
			color = Color(1.0, 0.55, 0.45) if active else Color(0.55, 0.55, 0.55)
		_text(c, Vector2(size.x - 16, size.y - 96 + i * 21), "%s%s  %d" % [names[i], info, i + 1], 18 if active else 15, color, HORIZONTAL_ALIGNMENT_RIGHT)
	if game.slot < 2 and me.slot == game.slot:
		var spare: String = "∞" if me.reserve == 255 else str(me.reserve)
		var text := "lädt nach …" if me.reload > 0.0 else "Munition %d / %s" % [me.ammo, spare]
		var dry: bool = me.ammo == 0 and me.reserve == 0 and me.reload <= 0.0
		if dry:
			text = "Leer – Waffe eines Gefallenen aufheben (E) oder Munitionskiste" if game.slot == 0 else "Pistole leer"
		_text(c, Vector2(size.x - 16, size.y - 126), text, 20 if dry else 24, Color(1.0, 0.55, 0.45) if dry else Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
		_text(c, Vector2(size.x - 16, size.y - 154), "am besten " + Game.GUN_SWEET[held if game.slot == 0 else 4], 14, Color(0.8, 0.8, 0.8), HORIZONTAL_ALIGNMENT_RIGHT)


## Mit gezogenem Schweißgerät: Zustand aller Fahrzeuge in der Nähe.
func _repair_bars(c: Control) -> void:
	if not game.alive() or game.me.in_vehicle or game.me.cls != 3 or game.slot != 2:
		return
	var reach := game.vehicle_in_reach()
	for id: int in game.latest.vehicles:
		var v: Dictionary = game.latest.vehicles[id]
		var at := game.vehicle_position(id)
		if not v.alive or at == Vector3.INF or at.distance_to(game.camera.position) > 80.0:
			continue
		var p := _screen(c, at + Vector3(0, 3.4, 0))
		if p == Vector2.INF:
			continue
		# Dicht am Fahrzeug läge der Balken sonst über dem Bildrand.
		p = p.clamp(Vector2(90, 110), c.size - Vector2(90, 130))
		var near := id == reach
		var w := 160.0 if near else 90.0
		var h := 12.0 if near else 7.0
		var color := Color(0.35, 0.8, 0.4) if v.hp > 50 else (Color(1.0, 0.75, 0.25) if v.hp > 25 else Color(0.9, 0.3, 0.25))
		_bar(c, Rect2(p.x - w / 2.0, p.y, w, h), v.hp / 100.0, color)
		_text(c, p - Vector2(0, 5), "%s %d %%" % [Game.VEHICLE_NAMES[v.type], v.hp], 16 if near else 13, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		if near:
			_text(c, p + Vector2(0, h + 18), "Schießen halten zum Reparieren" if v.hp < 100 else "voll einsatzbereit", 14, Color(1.0, 0.92, 0.6), HORIZONTAL_ALIGNMENT_CENTER)


## So nah sind verbündete Bots gekennzeichnet.
const BOT_MARK_RANGE := 70.0


## Namen der Verbündeten und Richtung zum aktiven Ziel.
func _markers(c: Control, size: Vector2) -> void:
	var s := game.latest
	var aiming := game.scoped or game.ads_blend > 0.5
	for id: int in s.entities:
		var e: Dictionary = s.entities[id]
		if id == game.my_id or e.foe:
			continue
		var pos := game.soldier_position(id)
		if e.bot and (e.seated or not e.alive and not (e.down and game.me.cls == 2) or pos.distance_to(game.camera.position) > BOT_MARK_RANGE):
			continue
		var p := _screen(c, pos + Vector3(0, 2.2, 0))
		if p == Vector2.INF or (aiming and p.distance_to(size * 0.5) < 70.0):
			continue
		if e.bot:
			# Verbündete Bots nur dezent, sonst verdecken sie das Gefecht.
			c.draw_colored_polygon(PackedVector2Array([p + Vector2(-5, -4), p + Vector2(5, -4), p + Vector2(0, 3)]), Color(0.45, 0.75, 1.0, 0.75) if e.alive else Color(0.5, 1.0, 0.6))
			if e.down:
				_text(c, p + Vector2(0, 16), "wiederbeleben", 13, Color(0.5, 1.0, 0.6), HORIZONTAL_ALIGNMENT_CENTER)
			continue
		var letter: String = ["S", "SNP", "✚", "M"][clampi(e.cls, 0, 3)]
		var color := Color(0.6, 0.85, 1.0) if e.hp > 45 else Color(1.0, 0.55, 0.45)
		_text(c, p, "%s %s" % [letter, game.display_name(id)], 14, color, HORIZONTAL_ALIGNMENT_CENTER)
		if not e.alive:
			_text(c, p + Vector2(0, 16), ("wiederbeleben" if game.me.cls == 2 else "am Boden") if e.down else "ausgefallen", 15 if e.down else 12, Color(0.5, 1.0, 0.6) if e.down and game.me.cls == 2 else Color(1.0, 0.5, 0.4), HORIZONTAL_ALIGNMENT_CENTER)
	for i in game.level.objectives.size():
		# Eigene Ziele zählen nur, wo man sie verteidigen muss.
		if game.goal_open(i) and (not game.goal_done(i) or game.goal_attacked(i) or game.level.mode == LevelData.Mode.DEFEND):
			_goal_marker(c, size, i)


func _goal_marker(c: Control, size: Vector2, i: int) -> void:
	var o: Dictionary = game.level.objectives[i]
	var world := Vector3(o.x, game.level.goal_height(o) + 7.0, o.z)
	var p := _screen(c, world)
	if p == Vector2.INF:
		# Im Gefecht wären es am Rand zu viele auf einmal.
		if game.level.mode == LevelData.Mode.BATTLE and not game.goal_attacked(i):
			return
		# Hinter der Kamera: am unteren Rand auf der richtigen Seite anzeigen.
		var local := game.camera.global_transform.affine_inverse() * world
		p = Vector2(size.x * (0.8 if local.x > 0.0 else 0.2), size.y - 90)
	p = p.clamp(Vector2(40, 80), size - Vector2(40, 90))
	if (game.scoped or game.ads_blend > 0.5) and p.distance_to(size * 0.5) < 70.0:
		return
	var meters := Vector2(o.x - game.camera.position.x, o.z - game.camera.position.z).length()
	c.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -9), p + Vector2(8, 0), p + Vector2(0, 9), p + Vector2(-8, 0)]), Color(1.0, 0.3, 0.25) if game.goal_attacked(i) else Color(0.45, 0.75, 1.0, 0.9) if game.goal_done(i) else Color(1.0, 0.85, 0.3, 0.9))
	_text(c, p + Vector2(0, 26), "%s · %d m" % [game.level.labels[i], meters], 14, Color(1.0, 0.92, 0.6), HORIZONTAL_ALIGNMENT_CENTER)


## Meiste Abschüsse zuerst, bei Gleichstand weniger Ausfälle.
static func ranking(roster: Dictionary) -> Array:
	var ids := roster.keys()
	ids.sort_custom(func(a: int, b: int) -> bool:
		var p: Dictionary = roster[a]
		var q: Dictionary = roster[b]
		if p.kills != q.kills:
			return p.kills > q.kills
		return p.deaths < q.deaths if p.deaths != q.deaths else a < b)
	return ids


## Eigene Seite; spielen auch drüben Menschen, stehen beide nebeneinander.
func _scoreboards(c: Control, top: Vector2) -> void:
	var rivals := game.rivals()
	if rivals.is_empty():
		_scoreboard(c, top - Vector2(BOARD_WIDTH / 2.0 - 16, 0), game.mates(), "Name")
		return
	_scoreboard(c, top - Vector2(BOARD_WIDTH - 8, 0), game.mates(), "Eure Seite")
	_scoreboard(c, top + Vector2(24, 0), rivals, "Gegner")


func _scoreboard(c: Control, at: Vector2, players: Dictionary, title: String) -> void:
	# Auch lange Listen sollen unter die Überschrift passen.
	var row := minf(28.0, (c.size.y - at.y - 50.0) / maxi(1, players.size()))
	var font := clampi(int(row), 8, 17)
	var head := Color(0.8, 0.8, 0.8)
	c.draw_rect(Rect2(at - Vector2(16, 24), Vector2(BOARD_WIDTH, 40 + players.size() * row)), Color(0, 0, 0, 0.6))
	_text(c, at + Vector2(40, 0), title, 16, head)
	_text(c, at + Vector2(400, 0), "Abschüsse", 16, head, HORIZONTAL_ALIGNMENT_RIGHT)
	_text(c, at + Vector2(488, 0), "Ausfälle", 16, head, HORIZONTAL_ALIGNMENT_RIGHT)
	var y := row
	var place := 0
	for id: int in ranking(players):
		var p: Dictionary = players[id]
		place += 1
		if id == game.my_id:
			c.draw_rect(Rect2(at.x - 16, at.y + y - row * 0.7, BOARD_WIDTH, row), Color(1, 1, 1, 0.14))
		var color := Color(1.0, 0.85, 0.3) if place == 1 and p.kills > 0 else Color.WHITE
		_text(c, at + Vector2(24, y), "%d." % place, font, color, HORIZONTAL_ALIGNMENT_RIGHT)
		_text(c, at + Vector2(40, y), "%s (%s)" % [p.name, Game.CLASS_NAMES[clampi(p.cls, 0, 3)]], font, color)
		_text(c, at + Vector2(400, y), str(p.kills), font, color, HORIZONTAL_ALIGNMENT_RIGHT)
		_text(c, at + Vector2(488, y), str(p.deaths), font, color, HORIZONTAL_ALIGNMENT_RIGHT)
		y += row
