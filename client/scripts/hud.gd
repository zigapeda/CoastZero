class_name Hud
extends CanvasLayer
## Anzeige: Ziele, Nachschub, Leben, Munition, Verbündete, Meldungen, Zielfernrohr.

class Canvas:
	extends Control
	var hud: Hud

	func _draw() -> void:
		hud.paint(self)
		hud._outage(self)


## Felder am Rand: Sie folgen nicht der Kamera, deshalb genügt es, sie CALM_SECS lang stehen zu lassen.
class Calm:
	extends Canvas

	func _draw() -> void:
		if hud._splits():
			hud._panels(self)


const CALM_SECS := 1.0 / 30.0
const Icons := preload("res://scripts/hud_icons.gd")
const MenuStyle := preload("res://scripts/menu_style.gd")
const Bindings := preload("res://scripts/bindings.gd")
const Graphics := preload("res://scripts/graphics.gd")
const BOARD_WIDTH := 600.0
## Spalten der Rangliste: Überschrift, Feld in der Teilnehmerliste, rechter Rand.
const BOARD_COLUMNS := [["Punkte", "points", 262.0], ["Abschüsse", "kills", 336.0], ["Hilfen", "assists", 384.0],
	["Fahrz.", "vehicles", 432.0], ["Versorgt", "support", 492.0], ["Ziele", "captures", 530.0], ["Ausf.", "deaths", 570.0]]
const EDGE := 20.0
const OURS := Color(0.33, 0.69, 0.96)
const THEIRS := Color(0.96, 0.33, 0.28)
const NEUTRAL := Color(0.8, 0.8, 0.76)
const GOLD := Color(1.0, 0.92, 0.6)
const DIM := Color(0.7, 0.73, 0.75)
const GOOD := Color(0.55, 0.88, 0.42)
const PANEL := Color(0.05, 0.065, 0.075, 0.68)
const CLASS_CARD := Vector2(276, 120)
## Breite des Streifens mit den Klassenkarten rechts neben den Karten.
const CLASS_PANEL := 300.0
## Kasten der Waffe unten rechts, so breit wie die Lebensanzeige; fasst auch „Scharfschützengewehr“.
const WEAPON_BOX := Vector2(262, 90)
const TEAM_CARD := Vector2(340, 184)

var game: Game
var menu_open := false
var _canvas: Canvas
var _calm: Calm
var _calm_t := 0.0
var _split := false
var _menu: Control
var _options: PanelContainer
var _options_button: Button
var _loadouts: PanelContainer
var _loadout_menu: Game.LoadoutMenu
var _loadouts_button: Button
var _map_button: Button
var _admin: PanelContainer
var _admin_button := MenuStyle.nav("Serververwaltung", "shield")
var _privacy_button := MenuStyle.nav("Datenschutz", "key")
var report: PanelContainer
var _font := _narrow(0.0)
var _bold := _narrow(0.7)
## Schon belegte Plätze für Zielmarker am Bildrand
var _edge_marks: Array[Vector2] = []
## Oberkante des Team-Kastens
var _team_top := INF
## Höchststand des Nachschubs beider Seiten in dieser Runde, für die Balken oben.
var _peak := {"round": -1, "team": 0, "ours": 1, "theirs": 1}


## Schmale Schrift aus der eingebauten, ohne eigene Datei.
static func _narrow(weight: float) -> FontVariation:
	var font := FontVariation.new()
	font.base_font = ThemeDB.fallback_font
	font.variation_transform = Transform2D(Vector2(0.88, 0), Vector2(0, 1), Vector2.ZERO)
	font.variation_embolden = weight
	font.spacing_glyph = -1  # Die Breite der Zeichen schrumpft, ihr Abstand nicht.
	return font


func _ready() -> void:
	_canvas = Canvas.new()
	_canvas.hud = self
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	_calm = Calm.new()
	_calm.hud = self
	_calm.set_anchors_preset(Control.PRESET_FULL_RECT)
	_calm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.add_child(_calm)
	MenuStyle.apply()
	_menu = Control.new()
	_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu.visible = false
	var frame := MenuStyle.margins(36, 30)
	_menu.add_child(frame)
	var sides := HBoxContainer.new()
	frame.add_child(sides)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	sides.add_child(column)
	column.add_child(MenuStyle.logo(150))
	var gap := Control.new()
	gap.custom_minimum_size.y = 6
	column.add_child(gap)
	var resume := MenuStyle.nav("Weiterspielen", "play")
	resume.pressed.connect(toggle_menu)
	column.add_child(resume)
	_map_button = MenuStyle.nav("Karte, Klasse, Team", "map")
	_map_button.pressed.connect(func() -> void:
		toggle_menu()
		if not game.overview:
			game.toggle_overview())
	column.add_child(_map_button)
	_options_button = MenuStyle.nav("Einstellungen", "gear")
	_options_button.toggle_mode = true
	_options_button.toggled.connect(func(on: bool) -> void:
		_options.visible = on
		if on:
			_loadouts_button.button_pressed = false)
	_loadouts_button = MenuStyle.nav("Klassen anpassen", "rifleman")
	_loadouts_button.toggle_mode = true
	_loadouts_button.toggled.connect(func(on: bool) -> void:
		_loadouts.visible = on
		if on:
			_options_button.button_pressed = false)
	column.add_child(_loadouts_button)
	column.add_child(_options_button)
	_admin_button.pressed.connect(func() -> void:
		_menu.visible = false
		_admin.visible = true)
	column.add_child(_admin_button)
	var fault := MenuStyle.nav("Fehler melden (F12)", "note")
	fault.pressed.connect(open_report)
	column.add_child(fault)
	var privacy := Game.ServerPrivacy.new()
	add_child(privacy)
	_privacy_button.tooltip_text = "Datenschutzerklärung dieses Servers"
	_privacy_button.pressed.connect(func() -> void: privacy.show_again(game.privacy_text))
	column.add_child(_privacy_button)
	var leave := MenuStyle.nav("Zum Hauptmenü", "exit")
	leave.pressed.connect(func() -> void: game.disconnect_now())
	column.add_child(leave)
	var quit := MenuStyle.nav("Spiel beenden", "power")
	quit.pressed.connect(func() -> void:
		game.disconnect_now()
		get_tree().quit())
	column.add_child(quit)
	var middle := Control.new()
	middle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sides.add_child(middle)
	_options = PanelContainer.new()
	_options.custom_minimum_size.x = 500
	_options.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_options.visible = false
	sides.add_child(_options)
	var fields := VBoxContainer.new()
	fields.add_theme_constant_override("separation", 12)
	_options.add_child(fields)
	fields.add_child(MenuStyle.heading("Einstellungen"))
	fields.add_child(Game.Settings.new())
	fields.add_child(Graphics.new())
	_loadouts = PanelContainer.new()
	_loadouts.custom_minimum_size.x = 820
	_loadouts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_loadouts.visible = false
	sides.add_child(_loadouts)
	var page := VBoxContainer.new()
	_loadouts.add_child(page)
	page.add_child(MenuStyle.heading("Klassen anpassen"))
	_loadout_menu = Game.LoadoutMenu.new()
	_loadout_menu.custom_minimum_size.y = 525  # hier ist mehr Platz für das Bild der Waffe
	page.add_child(_loadout_menu)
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


## Öffnet das Esc-Menü gleich auf der Seite mit den Loadouts.
func open_loadouts(cls: int) -> void:
	if not menu_open:
		toggle_menu()
	_loadout_menu.cls = cls
	_loadout_menu.refresh()
	_loadouts_button.button_pressed = true


func toggle_menu() -> void:
	menu_open = not menu_open
	_menu.visible = menu_open
	_admin.visible = false
	_options_button.button_pressed = false
	_loadouts_button.button_pressed = false
	_loadout_menu.cls = game.wanted_class
	_loadout_menu.refresh()
	_map_button.disabled = not (game.alive() and game.playing())
	_admin_button.visible = game.admin_available
	_privacy_button.visible = not game.privacy_text.is_empty()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if menu_open or game._map_open else Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	_canvas.queue_redraw()
	_calm_t -= delta
	if _calm_t <= 0.0 or _splits() != _split:
		_split = _splits()
		_calm_t = clampf(_calm_t + CALM_SECS, 0.0, CALM_SECS)
		_calm.queue_redraw()


## Die Felder am Rand haben eine eigene Fläche, solange nichts über ihnen liegt.
func _splits() -> bool:
	return game.connected and not game.latest.is_empty() and not game.team_screen() and not game.highlights.showing() and not _menu.visible \
		and not game._map_open and not game.pings.open and not game.interrupted() and game.latest.phase == 0 and not Bindings.held("score")


func _panels(c: Control) -> void:
	_objectives(c, c.size, game.latest)
	_team(c, INF)
	if game.me.alive and not game.scoped and not game.tank_optic():
		_order(c, Vector2(EDGE, EDGE + 2.0 * game.minimap.RADIUS + 10.0))
	_feed(c, c.size)
	_status(c, c.size, game.me)


func _text(c: Control, at: Vector2, text: String, size := 18, color := Color.WHITE, align := HORIZONTAL_ALIGNMENT_LEFT, bold := false) -> void:
	var font := _bold if bold else _font
	var width := _width(text, size, bold)
	var x := at.x
	if align == HORIZONTAL_ALIGNMENT_CENTER:
		x -= width / 2.0
	elif align == HORIZONTAL_ALIGNMENT_RIGHT:
		x -= width
	c.draw_string_outline(font, Vector2(x, at.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 3, Color(0, 0, 0, 0.6 * color.a))
	c.draw_string(font, Vector2(x, at.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func _width(text: String, size: int, bold := false) -> float:
	return (_bold if bold else _font).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


func _panel(c: Control, rect: Rect2, fill := PANEL, frame := Color(1, 1, 1, 0.14)) -> void:
	c.draw_rect(rect, fill)
	c.draw_rect(rect, frame, false, 1.0)


func _diamond(c: Control, at: Vector2, r: float, fill: Color, frame := Color(0, 0, 0, 0)) -> void:
	var points := PackedVector2Array([at + Vector2(0, -r), at + Vector2(r, 0), at + Vector2(0, r), at + Vector2(-r, 0)])
	c.draw_colored_polygon(points, fill)
	if frame.a > 0.0:
		points.append(points[0])
		c.draw_polyline(points, frame, 2.0, true)


## Hinweis mit Taste, mittig um `at`.
func _prompt(c: Control, at: Vector2, key: String, text: String, color := Color.WHITE) -> void:
	var cap := maxf(26.0, _width(key, 17, true) + 12.0) if key != "" else 0.0
	var width := cap + 10.0 + _width(text, 18) + 12.0
	var rect := Rect2(at.x - width / 2.0, at.y - 23.0, width, 32)
	_panel(c, rect)
	if key != "":
		c.draw_rect(Rect2(rect.position + Vector2(3, 3), Vector2(cap, 26)), Color(0.92, 0.93, 0.93))
		var w := _width(key, 17, true)
		c.draw_string(_bold, rect.position + Vector2(3.0 + (cap - w) / 2.0, 22), key, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(0.08, 0.09, 0.1))
	_text(c, rect.position + Vector2(cap + 11.0, 22), text, 18, color)


func _bar(c: Control, rect: Rect2, value: float, color: Color) -> void:
	c.draw_rect(rect, Color(0, 0, 0, 0.55))
	c.draw_rect(Rect2(rect.position, Vector2(rect.size.x * clampf(value, 0.0, 1.0), rect.size.y)), color)


## Bildschirmposition eines Weltpunkts; Vector2.INF, wenn er hinter der Kamera liegt.
func _screen(c: Control, world: Vector3) -> Vector2:
	var camera := game.camera
	if camera.is_position_behind(world):
		return Vector2.INF
	return camera.unproject_position(world) * c.get_global_transform_with_canvas().affine_inverse().get_scale()


## Verbindung unterbrochen: liegt über allem anderen, das Bild dahinter steht still.
func _outage(c: Control) -> void:
	if not game.interrupted():
		return
	var mid := c.size / 2.0
	c.draw_rect(Rect2(Vector2.ZERO, c.size), Color(0, 0, 0, 0.45))
	_panel(c, Rect2(mid.x - 290, mid.y - 62, 580, 118))
	_text(c, Vector2(mid.x, mid.y - 20), "Verbindung unterbrochen", 28, Color(1.0, 0.92, 0.6), HORIZONTAL_ALIGNMENT_CENTER, true)
	var line := "Verbinde neu …" if game.is_host else "Verbinde neu … dein Platz ist noch %d s reserviert" % game.resume_left()
	_text(c, Vector2(mid.x, mid.y + 12), line, 20, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_text(c, Vector2(mid.x, mid.y + 40), "Esc – Menü", 16, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)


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
	if game.highlights.showing():
		_highlight(c, size, s)
		return
	if _menu.visible:  # Unter dem Menü nur Spielstand und Rangliste, der Rest störte dahinter.
		c.draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.04, 0.06, 0.55))
		_objectives(c, size, s)
		if not _options.visible:
			_side_boards(c, Vector2(size.x - BOARD_WIDTH - 36.0 + 16.0, 190.0))
		return
	if game._map_open:
		if game.overview:
			_overview(c, size, s)
		else:
			_deploy(c, size, s, me)
		_objectives(c, size, s)
		_team(c, EDGE)
		return
	if game.scoped:
		_scope(c, size)
	if game.tank_optic():
		_tank_optic(c, size, me)
	_markers(c, size)
	_repair_bars(c)
	if not _splits():
		_panels(c)
	if me.alive and not game.scoped and not game.tank_optic():
		game.minimap.draw(c, self, Vector2.ONE * (EDGE + game.minimap.RADIUS), get_process_delta_time())
		if game.captain() or game.naval.mortar:
			_target_map(c, size)
	_notices(c, Vector2(mid.x, size.y * 0.6))  # nicht in _panels: Hinweise für Sanitäter liegen darüber
	if me.alive and me.in_vehicle and not game.scoped:
		_seat_plan(c, Vector2(mid.x, size.y - 88.0), me)
	if not game.naval.mortar:
		_crosshair(c, mid, me)
	_reload_ring(c, mid, me)
	_heat(c, mid, me)
	if game.throw_t > 0.0:  # Wurfweite der Granate
		_bar(c, Rect2(mid.x - 40, mid.y + 36, 80, 5), game.throw_t / Game.THROW_SECS, Color(1.0, 0.85, 0.3))
	if game.pings.open:
		game.pings.draw(c, self, mid)

	_damage_numbers(c)
	if game.hit_t > 0.0 or game.kill_t > 0.0:
		var tone := Color(1.0, 0.25, 0.2) if game.kill_t > 0.0 else Color.WHITE
		for d: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			c.draw_line(mid + d * 7, mid + d * (18 if game.kill_t > 0.0 else 14), tone, 2.5)
	if game.damage_t > 0.0 and me.alive:
		var to := game.damage_from - game.camera.position
		var angle := wrapf(atan2(-to.x, -to.z) - game.yaw, -PI, PI)
		var screen_angle := -PI / 2.0 - angle
		c.draw_arc(mid, 90.0, screen_angle - 0.35, screen_angle + 0.35, 12, Color(1.0, 0.15, 0.1, minf(1.0, game.damage_t)), 9.0)

	if game.banner_t > 0.0 and s.phase == 0:
		_text(c, Vector2(mid.x, size.y * 0.25), game.banner, 26, game.banner_color, HORIZONTAL_ALIGNMENT_CENTER, true)
	_work(c, size, me)
	_revive_hint(c, size, me)
	_battle_area(c, size, me)
	if game.gliding():
		_prompt(c, Vector2(mid.x, size.y * 0.7), Bindings.moves(), "Freier Fall lenken – der Schirm öffnet sich von selbst (%.0f m)" % game.drop_height(game.predicted_position()) if game.diving() else "Fallschirm lenken", Color(0.7, 0.9, 1.0))
		if game.diving():
			_prompt(c, Vector2(mid.x, size.y * 0.76), Bindings.label("use"), "Fallschirm jetzt öffnen", Color(0.7, 0.9, 1.0))
	var pickup := game.weapon_in_reach() if game.vehicle_in_reach() < 0 else -1
	var locker := game.locker_in_reach()
	if me.work in [1, 2]:
		pass  # Der Balken steht schon an dieser Stelle.
	elif locker >= 0 and (game.locker_open(locker) or pickup < 0):
		var medical: bool = game.level.lockers[locker].medical
		if game.locker_open(locker):
			_prompt(c, Vector2(mid.x, size.y * 0.76), Bindings.label("use"), "Heilen" if medical else "Munition auffüllen")
		else:
			_prompt(c, Vector2(mid.x, size.y * 0.76), "", "%s gesperrt – %s" % ["Sanitätsschrank" if medical else "Munitionsschrank",
				"gehört dem Gegner" if game.level.lockers[locker].hq >= 0 else "Ziel umkämpft" if game.goal_done(game.level.lockers[locker].goal) else "Ziel gehört nicht eurem Team"], Color(1.0, 0.75, 0.65))
	elif pickup >= 0:
		var kind: int = s.devices[pickup].type - Game.DEV_WEAPON
		_prompt(c, Vector2(mid.x, size.y * 0.76), Bindings.label("use"), "%s aufheben (tauscht deine Hauptwaffe)" % Game.GUN_NAMES[kind])
	var reach := game.vehicle_in_reach()
	if reach >= 0:
		var label: String = Game.VEHICLE_NAMES[s.vehicles[reach].type]
		var needs := game.vehicle_locked(reach)
		if needs >= 0:
			_prompt(c, Vector2(mid.x, size.y * 0.76), "", "%s gesperrt – erst %s %s erobern" % [label, game.level.labels[needs], game.level.objectives[needs].name], Color(1.0, 0.75, 0.65))
		else:
			_prompt(c, Vector2(mid.x, size.y * 0.76), Bindings.label("use"), ("%s bemannen" if not Game.mobile(s.vehicles[reach].type) else "%s besteigen") % label)
	if not me.alive and s.phase == 0:
		var medic := game.medic_distance()
		var line := "Sanitäter gerufen (%.0f m entfernt) – noch %.0f s" % [medic, ceilf(me.down)]
		if s.tickets == 0:
			line = "Kein Nachschub – nur ein Sanitäter kann dich zurückholen"
		elif medic == INF:
			line = "Kein Sanitäter im Einsatz – noch %.0f s" % ceilf(me.down)
		if s.tickets > 0:
			_text(c, Vector2(mid.x, size.y * 0.42 + 74), "%s halten – aufgeben und Einstiegspunkt wählen" % Bindings.label("jump"), 20, Color(1.0, 0.92, 0.6), HORIZONTAL_ALIGNMENT_CENTER)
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
	elif Bindings.held("score"):
		_scoreboards(c, Vector2(mid.x, size.y * 0.25))
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and game.autopilot == null and game.replay == null and not menu_open and s.phase == 0:
		_text(c, Vector2(mid.x, size.y * 0.6), "Klicken, um zu steuern · Esc öffnet das Menü", 20, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)


## Szene vom Rundenende: schwarze Balken, oben das Ergebnis, unten was zu sehen ist.
func _highlight(c: Control, size: Vector2, s: Dictionary) -> void:
	var show := game.highlights
	var scene := show.current()
	var bar := size.y * 0.11
	c.draw_rect(Rect2(0, 0, size.x, bar), Color(0, 0, 0, 0.85))
	c.draw_rect(Rect2(0, size.y - bar, size.x, bar), Color(0, 0, 0, 0.85))
	var result: int = clampi(s.phase, 1, 3) - 1
	_text(c, Vector2(28, bar * 0.62), ["SIEG", "NIEDERLAGE", "UNENTSCHIEDEN"][result], 28, [Color(0.6, 0.9, 1.0), Color(1.0, 0.45, 0.4), Color(1.0, 0.92, 0.6)][result], HORIZONTAL_ALIGNMENT_LEFT, true)
	_text(c, Vector2(size.x / 2.0, bar * 0.6), "HIGHLIGHT %d VON %d" % [show.index + 1, show.scenes.size()], 20, Color(1.0, 0.85, 0.3), HORIZONTAL_ALIGNMENT_CENTER, true)
	_text(c, Vector2(size.x - 28, bar * 0.6), "Nächste Runde in %d s" % s.restart_in, 16, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
	var line := " · ".join([scene.actor_name, scene.line].filter(func(t: String) -> bool: return t != ""))
	_text(c, Vector2(28, size.y - bar * 0.54), scene.title.to_upper(), 26, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, true)
	_text(c, Vector2(28, size.y - bar * 0.18), line, 18, Color(1.0, 0.92, 0.6))
	_text(c, Vector2(size.x - 28, size.y - bar * 0.4), "Leertaste – überspringen", 16, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
	var body := game.soldier_position(scene.actor)
	# Von Weitem stünde der Name scheinbar über jemand anderem.
	if scene.actor != 0 and body != Vector3.INF and body.distance_to(game.camera.position) < 40.0:
		var at := _screen(c, body + Vector3(0, 2.3, 0))
		if at != Vector2.INF:
			_text(c, at, scene.actor_name, 16, Color(0.6, 0.9, 1.0), HORIZONTAL_ALIGNMENT_CENTER)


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
	if not me.alive or game.scoped or game.swimming() or game.rides_ego() and not game.seat_armed():
		return
	var outside: bool = me.in_vehicle and not game.rides_ego()
	var opacity := 1.0 if outside else 1.0 - smoothstep(0.0, 0.8, game.ads_blend)
	if opacity <= 0.0:
		return
	var at := mid
	if outside:
		if not game.seat_armed() or game.naval.lob:  # Dann zielt man auf der Karte.
			return
		var ray := game.aim_ray()
		var origin: Vector3 = ray[0]
		var dir: Vector3 = ray[1]
		var p := _screen(c, origin + dir * game.aim_range)
		if p == Vector2.INF:
			return
		at = p
		if game.flying():  # Ring: wohin die Maus das Flugzeug lenkt
			var goal := _screen(c, origin + Game.dir_from(game.yaw if Game.Settings.plane_levels else game.vehicle_turn(game.me.vehicle), game.pitch) * 60.0)
			if goal != Vector2.INF:
				c.draw_arc(goal, 22.0, 0, TAU, 32, Color(1.0, 0.92, 0.6, 0.7), 2.0)
		if game.inside_view() and game.my_vehicle().type in [2, 3]:
			_reflector(c, at, me)
			return
		if game.tank_optic():
			c.draw_circle(at, 1.5, Color.WHITE)
			for d: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
				c.draw_line(at + d * 16.0, at + d * 54.0, OPTIC_COLOR, 1.5)
				c.draw_line(at + d * 16.0 - d.orthogonal() * 6.0, at + d * 16.0 + d.orthogonal() * 6.0, OPTIC_COLOR, 1.5)
			return
		c.draw_arc(at, 10.0, 0, TAU, 24, Color(1, 1, 1, 0.8), 1.5)
	for d: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		c.draw_line(at + d * 6, at + d * 18, Color(0, 0, 0, 0.45 * opacity), 4.0)
		c.draw_line(at + d * 7, at + d * 17, Color(1, 1, 1, 0.95 * opacity), 2.0)
	c.draw_rect(Rect2(at - Vector2.ONE, Vector2(2, 2)), Color(1, 1, 1, 0.9 * opacity))


const REFLEX := Color(0.45, 1.0, 0.55, 0.95)


## Leuchtbild auf der Scheibe des Reflexvisiers: Kreis und Punkt dort, wo die Bordwaffen treffen, daneben Tempo, Höhe und Bomben.
func _reflector(c: Control, at: Vector2, me: Dictionary) -> void:
	c.draw_arc(at, 26.0, 0, TAU, 40, REFLEX, 2.0)
	c.draw_circle(at, 2.5, REFLEX)
	for d: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN]:
		c.draw_line(at + d * 26.0, at + d * 42.0, REFLEX, 2.0)
	var office := (game._vehicles[me.vehicle] as Node3D).get_node_or_null("Office") as Node3D
	if office == null:
		return
	var swing := office.get_node_or_null("Sight") as Node3D  # im Hubschrauber folgt die Scheibe dem Blick
	var pane := office.global_transform if swing == null else swing.global_transform  # samt Verkleinerung, die Lage im Bild ändert sich dadurch nicht
	var half := Game.Fighter.SIGHT_HALF
	var left := _screen(c, pane * (Game.Fighter.SIGHT_AT + Vector3(-half.x * 0.9, half.y * 0.8, 0)))
	var right := _screen(c, pane * (Game.Fighter.SIGHT_AT + Vector3(half.x * 0.9, half.y * 0.8, 0)))
	if left == Vector2.INF or right == Vector2.INF:
		return
	_text(c, left, "%.0f km/h" % (game.air_speed * 3.6), 16, REFLEX)
	_text(c, right, "%.0f m" % game.air_height(game.vehicle_position(me.vehicle)), 16, REFLEX, HORIZONTAL_ALIGNMENT_RIGHT)
	if game.flying():
		_text(c, left + Vector2(0, 20), "Bomben %d" % me.get("bombs", 0), 14, REFLEX)


## Kurzer Balken, solange Scharfschützengewehr oder Kanone noch nicht schussbereit sind.
func _reload_ring(c: Control, mid: Vector2, me: Dictionary) -> void:
	var v := game.my_vehicle()
	var full := 0.0
	if not v.is_empty():
		full = Game.CRUISER_RELOAD if v.type == Game.CRUISER and me.seat == 0 else 2.5 if v.type in [1, Game.CANNON] and me.seat == 0 else 0.0
	elif me.cls == 1 and game.slot == 0:
		full = 1.2
	if not me.alive or full == 0.0 or me.cooldown <= 0.05:
		return
	_bar(c, Rect2(mid.x - 40, mid.y + 36, 80, 5), 1.0 - me.cooldown / full, Color(1.0, 0.85, 0.3))


## Wie heiß das eigene MG ist; überhitzt blinkt der Balken, bis es ausgekühlt ist.
func _heat(c: Control, mid: Vector2, me: Dictionary) -> void:
	var heat := game.mg_heat()
	if not me.alive or heat == 0.0:
		return
	var hot := heat < 0.0
	var color := Color(1.0, 0.25, 0.15) if hot or heat > 0.75 else Color(1.0, 0.85, 0.3).lerp(Color(1.0, 0.45, 0.15), heat)
	if hot and Time.get_ticks_msec() % 500 < 250:
		color.a = 0.55
	_bar(c, Rect2(mid.x - 60, mid.y + 48, 120, 6), absf(heat), color)
	if hot or heat > 0.75:
		_text(c, mid + Vector2(0, 74), "MG ÜBERHITZT" if hot else "MG HEISS – PAUSE MACHEN", 16, color, HORIZONTAL_ALIGNMENT_CENTER, true)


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
		_text(c, mid + Vector2(-half.x - 14.0, half.y - 22.0), "KANONE LÄDT %.1f" % me.cooldown if loading else "KANONE BEREIT", 18, Color(1.0, 0.45, 0.35) if loading else OPTIC_COLOR, HORIZONTAL_ALIGNMENT_RIGHT)
		_text(c, mid + Vector2(-half.x - 14.0, half.y), "MG ÜBERHITZT" if game.mg_heat() < 0.0 else "MG BEREIT", 18, Color(1.0, 0.45, 0.35) if game.mg_heat() < 0.0 else OPTIC_COLOR, HORIZONTAL_ALIGNMENT_RIGHT)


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
	9: [[Vector2(0, -50), Vector2(7, -44), Vector2(9, -34), Vector2(9, -16), Vector2(46, -13), Vector2(46, -5), Vector2(9, -1), Vector2(9, 26), Vector2(5, 38), Vector2(18, 41), Vector2(18, 48), Vector2(-18, 48), Vector2(-18, 41), Vector2(-5, 38), Vector2(-9, 26), Vector2(-9, -1), Vector2(-46, -5), Vector2(-46, -13), Vector2(-9, -16), Vector2(-9, -34), Vector2(-7, -44)],
		[Vector2(-17, -27), Vector2(-17, 24), Vector2(-9, -12), Vector2(9, -12), Vector2(-9, 5), Vector2(9, 5), Vector2(-9, 22), Vector2(9, 22)]],
	8: [[Vector2(0, -46), Vector2(10, -29), Vector2(18, -18), Vector2(18, 36), Vector2(12, 44), Vector2(-12, 44), Vector2(-18, 36), Vector2(-18, -18), Vector2(-10, -29)],
		[Vector2(0, 9), Vector2(-9, -8), Vector2(9, -8)]],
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
	if v.type == Game.CRUISER:  # beide Geschütztürme, der hintere wie in game.gd entschlüsselt
		for n in 2:
			var facing: float = v.turret if n == 0 else v.turret + v.roll * 2.0 + PI
			var tower := Transform2D(game.yaw - facing, hull * Vector2(0, -25 if n == 0 else 28))
			c.draw_circle(tower.origin, 5.0, Color(line, 0.45), true, -1.0, true)
			c.draw_line(tower * Vector2(0, -4), tower * Vector2(0, -15), line, 2.5, true)
	var places: Array = SEAT_PLANS[v.type][1]
	for k in places.size():
		var spot: Vector2 = hull * (places[k] as Vector2)
		var own: bool = me.seat == k
		c.draw_circle(spot, 8.0, Color(0.7, 1.0, 0.65) if own else Color(0.3, 0.72, 0.3) if game.seat_owner(k) != 0 else Color(0.3, 0.33, 0.33, 0.9), true, -1.0, true)
		var font := _bold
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


## Oben in der Mitte: Stand beider Seiten, Restzeit und die Ziele als Rauten. Blau gehört uns, Rot dem Gegner.
func _objectives(c: Control, size: Vector2, s: Dictionary) -> void:
	var mid := size.x / 2.0
	_score(c, mid, s)
	var count := game.level.objectives.size()
	var focus := _focus_goal()
	for i in count:
		_goal_diamond(c, Vector2(mid + (i - (count - 1) / 2.0) * 46.0, 66), i, i == focus)
	if Graphics.show_fps:
		_text(c, Vector2(size.x - EDGE, 20), "%d FPS" % Engine.get_frames_per_second(), 15, Color(0.95, 0.95, 0.95, 0.9), HORIZONTAL_ALIGNMENT_RIGHT)
	if game._map_open:
		return
	if focus < 0:
		var line: String = "LETZTE WELLE DER GEGNER" if game.last_wave() else LevelData.MODE_TITLES[game.level.mode].to_upper()
		var tone := GOLD if game.last_wave() else Color.WHITE
		# Gegenstück: SWEEP_SECS im Server.
		if game.level.mode == LevelData.Mode.BATTLE and s.phase == 0:
			if range(count).all(func(i: int) -> bool: return game.goal_owner(i) == 1):
				line = "ALLE ZIELE GEHÖREN EUCH – 30 S HALTEN!"
				tone = GOLD
			elif range(count).all(func(i: int) -> bool: return game.goal_owner(i) == -1):
				line = "ALLE ZIELE VERLOREN – HOLT IN 30 S EINS ZURÜCK!"
				tone = THEIRS.lightened(0.25)
		_text(c, Vector2(mid, 106), line, 15, tone, HORIZONTAL_ALIGNMENT_CENTER)
		return
	var name := "%s · %s" % [game.level.labels[focus], game.level.objectives[focus].name.to_upper()]
	var attacked := game.goal_attacked(focus)
	var state := "GEGNER GREIFT AN" if attacked else "UMKÄMPFT" if game.goal_contested(focus) else "GESICHERT" if game.goal_done(focus) and s.progress[focus] >= 0.99 else "WIRD EROBERT"
	_text(c, Vector2(mid, 106), "%s  –  %s" % [name, state], 15, THEIRS.lightened(0.25) if attacked else Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, true)
	# Rot leert sich bis zur Mitte auf Grau, danach füllt sich Blau.
	var p: float = s.progress[focus]
	var bar := Rect2(mid - 90, 113, 180, 6)
	c.draw_rect(bar.grow(1.0), Color(0, 0, 0, 0.55))
	c.draw_rect(bar, Color(0.5, 0.5, 0.48))
	c.draw_rect(Rect2(bar.position, Vector2(bar.size.x * absf(1.0 - 2.0 * p), bar.size.y)), THEIRS if p < 0.5 else OURS)


## Ziel, um das es für den Spieler gerade geht: in dessen Zone er steht, sonst eines unter Angriff; -1 keines.
func _focus_goal() -> int:
	var me := game.me
	var found := -1
	for i in game.level.objectives.size():
		if not game.goal_open(i):
			continue
		var o: Dictionary = game.level.objectives[i]
		if me.alive and Vector2(o.x - me.pos.x, o.z - me.pos.z).length() < o.radius:
			return i
		if game.goal_attacked(i):
			found = i
	return found


func _goal_diamond(c: Control, at: Vector2, i: int, focused: bool) -> void:
	var s := game.latest
	var open := game.goal_open(i)
	var owner := game.goal_owner(i)
	var tone := NEUTRAL if owner == 0 else OURS if owner == 1 else THEIRS
	if not open and s.phase == 0:
		tone = tone.darkened(0.4)
	if game.goal_attacked(i):
		tone = tone.lerp(THEIRS, 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012))
	_diamond(c, at, 17.0, Color(0.05, 0.065, 0.075, 0.85), tone)
	# Füllstand von unten: wie weit das Ziel schon an eine Seite gefallen ist
	var p: float = s.progress[i]
	var fill := absf(1.0 - 2.0 * p)
	if fill > 0.02:
		var r := 14.0
		var top := r - 2.0 * r * fill
		var half := r - absf(top)
		var points := PackedVector2Array([at + Vector2(0, r)])
		if top < 0.0:
			points.append(at + Vector2(-r, 0))
		points.append(at + Vector2(-half, top))
		if half > 0.1:
			points.append(at + Vector2(half, top))
		if top < 0.0:
			points.append(at + Vector2(r, 0))
		var paint := (THEIRS if p < 0.5 else OURS).darkened(0.35 if open else 0.6)
		if points.size() >= 3:
			c.draw_colored_polygon(points, paint)
	_text(c, at + Vector2(0, 6), game.level.labels[i], 17, Color.WHITE if open else DIM, HORIZONTAL_ALIGNMENT_CENTER, true)
	if focused:
		for d: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var corner := at + d * 20.0
			c.draw_line(corner, corner - Vector2(d.x * 7.0, 0), tone.lightened(0.3), 2.0)
			c.draw_line(corner, corner - Vector2(0, d.y * 7.0), tone.lightened(0.3), 2.0)


## Nachschub beider Seiten, im Gefecht die gehaltenen Ziele; dazwischen die Restzeit.
func _score(c: Control, mid: float, s: Dictionary) -> void:
	const BAR := 140.0
	const BOX := 62.0
	if _peak.round != s.round or _peak.team != game.team:
		_peak = {"round": s.round, "team": game.team, "ours": 1, "theirs": 1}
	var ours := ["∞", 1.0]
	var theirs := ["∞", 1.0]
	if game.limited_supply():
		_peak.ours = maxi(_peak.ours, s.tickets)
		ours = [str(s.tickets), float(s.tickets) / _peak.ours]
	if s.bot_tickets < Net.UNLIMITED:
		_peak.theirs = maxi(_peak.theirs, s.bot_tickets)
		theirs = [str(s.bot_tickets), float(s.bot_tickets) / _peak.theirs]
	var goals := game.level.mode == LevelData.Mode.BATTLE and not game.limited_supply()
	if goals:
		var held := [0, 0, 0]
		for i in game.level.objectives.size():
			held[game.goal_owner(i) + 1] += 1
		var total := float(game.level.objectives.size())
		ours = [str(held[2]), held[2] / total]
		theirs = [str(held[0]), held[0] / total]
	_panel(c, Rect2(mid - 36, 18, 72, 28), Color(0.05, 0.065, 0.075, 0.85), Color(1, 1, 1, 0.3))
	var time := "VERL." if s.overtime else "%d:%02d" % [s.time_left / 60, s.time_left % 60]
	_text(c, Vector2(mid, 39), time, 20, Color(1.0, 0.65, 0.35) if s.overtime else Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, true)
	for side: int in [-1, 1]:
		var data: Array = ours if side < 0 else theirs
		var tone := OURS if side < 0 else THEIRS
		var x := mid + side * 40.0
		var bar := Rect2(minf(x, x + side * BAR), 27, BAR, 9)
		c.draw_rect(bar.grow(1.0), Color(0, 0, 0, 0.5))
		c.draw_rect(bar, tone.darkened(0.65))
		var length: float = BAR * clampf(data[1], 0.0, 1.0)
		# Beide Balken wachsen von außen zur Mitte.
		c.draw_rect(Rect2(bar.position.x if side < 0 else bar.end.x - length, bar.position.y, length, bar.size.y), tone)
		var box := Rect2(minf(x + side * (BAR + 4.0), x + side * (BAR + 4.0 + BOX)), 18, BOX, 28)
		_panel(c, box, tone.darkened(0.6), tone)
		var symbol := box.position.x + (15.0 if side < 0 else BOX - 15.0)
		if goals:
			_diamond(c, Vector2(symbol, 32), 7.0, tone.lightened(0.4))
		else:
			Icons.draw(c, "rifleman", Vector2(symbol, 32), 16.0, tone.lightened(0.4))
		_text(c, Vector2(box.get_center().x - side * 9.0, 39), data[0], 20, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, true)


## Ziel für den eigenen Auftrag: das nächste angegriffene, sonst das nächste, das noch zu holen ist; -1 keines.
func _order_goal() -> int:
	var best := -1
	var near := INF
	for i in game.level.objectives.size():
		var held := game.goal_done(i) and not game.goal_attacked(i)
		if not game.goal_open(i) or held and game.level.mode != LevelData.Mode.DEFEND:
			continue
		var o: Dictionary = game.level.objectives[i]
		var far := Vector2(o.x - game.camera.position.x, o.z - game.camera.position.z).length() - (1000.0 if game.goal_attacked(i) else 0.0)
		if far < near:
			near = far
			best = i
	return best


## Zielkarte des Kapitäns: klein am rechten Rand, beim Bogenschuss groß in der Mitte.
func _target_map(c: Control, size: Vector2) -> void:
	var naval := game.naval
	var big := 1.75 if naval.lob else 1.0
	var half: float = game.minimap.RADIUS * big
	var mid := size / 2.0 if naval.lob else Vector2(size.x - EDGE - half, size.y * 0.27 + half)
	game.minimap.draw_target(c, self, mid, big)
	var note := "Kein Turm kommt dorthin – Schiff drehen"
	var tone := Color(1.0, 0.6, 0.5)
	var able := naval.guns.filter(func(gun: Dictionary) -> bool: return gun.get("reach", false))
	var call := game.pings.target(game)
	if naval.mortar:
		note = ""
	var gap := 0.0 if call.is_empty() else Vector2(call.pos.x - game.my_vehicle().pos.x, call.pos.z - game.my_vehicle().pos.z).length()
	if gap > naval.FAR:
		note = "Marke außer Reichweite – %.0f m näher heran" % (gap - naval.FAR)
	elif gap > 0.0 and gap < naval.NEAR:
		note = "Marke zu nah am Schiff"
	elif naval.mortar and able.any(func(gun: Dictionary) -> bool: return gun.roofed):
		note = "Kein freier Himmel über dir"
	elif naval.mortar and game.me.charges[2] == 0:
		note = "Keine Granaten – die nächste kommt von selbst"
	elif naval.closed:
		note = "Gegnerisches HQ – Beschuss gesperrt"
	elif not able.is_empty():
		if able.all(func(gun: Dictionary) -> bool: return gun.blocked):
			note = "Bahn verdeckt" if naval.lob else "Bahn verdeckt – rechts halten"
		elif not able.all(func(gun: Dictionary) -> bool: return gun.ready):
			note = "Türme drehen …"
			tone = Color.WHITE
		else:
			note = "Flugzeit %.0f s · Streuung %.0f m · %s" % [maxf(1.0, able[0].secs), able[0].spread, "zum Schießen stehen bleiben" if naval.mortar else "beide Türme" if able.size() == 2 else "ein Turm"]
			tone = Color(1.0, 0.88, 0.45)
	var ship: Vector3 = game.predicted_position() if naval.mortar else game.my_vehicle().pos
	var far := Vector2(naval.target.x - ship.x, naval.target.z - ship.z).length()
	_text(c, mid + Vector2(-half, -half - 8.0), "EINSCHLAG", 14, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, true)
	_text(c, mid + Vector2(half, -half - 8.0), "%.0f m" % far, 14, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, true)
	_text(c, mid + Vector2(0, half + 19.0), note, 14, tone, HORIZONTAL_ALIGNMENT_CENTER)
	if not call.is_empty():
		_text(c, mid + Vector2(0, half + 39.0), "Auf der Marke von %s · %s löst" % [game.display_name(call.owner), Bindings.label("aim")], 14, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	elif not naval.lob and not Game.Pings.wanted(game).is_empty():
		_text(c, mid + Vector2(0, half + 39.0), "%s – Marke anvisieren" % Bindings.label("ping"), 14, Color(1.0, 0.88, 0.45), HORIZONTAL_ALIGNMENT_CENTER)


## Auftrag unter der Minimap.
func _order(c: Control, at: Vector2) -> void:
	var goal := _order_goal()
	if goal < 0 and game.latest.phase != 0:
		return
	var tone := OURS if goal < 0 or game.goal_done(goal) else THEIRS if game.goal_owner(goal) < 0 else GOLD
	var text := "ALLE ZIELE HALTEN"
	if goal >= 0:
		text = "%s %s – %s" % [game.level.labels[goal], "VERTEIDIGEN" if game.goal_done(goal) else "EROBERN", game.level.objectives[goal].name.to_upper()]
	var width := maxf(2.0 * game.minimap.RADIUS, _width(text, 16, true) + 42.0)
	_panel(c, Rect2(at, Vector2(width, 28)))
	_diamond(c, at + Vector2(17, 14), 8.0, tone.darkened(0.5), tone)
	_text(c, at + Vector2(32, 20), text, 16, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, true)


## Abschüsse rechts oben: wer, womit, wen.
func _feed(c: Control, size: Vector2) -> void:
	for i in game.feed.size():
		var entry: Dictionary = game.feed[i]
		var y := 44.0 + i * 25.0
		var x := size.x - EDGE
		if entry.has("text"):  # Meldung ohne Beteiligte, etwa zum Fehlerbericht
			_text(c, Vector2(x, y), entry.text, 15, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
			continue
		_text(c, Vector2(x, y), entry.whom, 16, _side_color(entry.whom_id), HORIZONTAL_ALIGNMENT_RIGHT, true)
		x -= _width(entry.whom, 16, true) + 10.0
		var wide := Icons.width(entry.icon, 13.0)
		Icons.draw(c, entry.icon, Vector2(x - wide / 2.0 + 1.0, y - 5.0), 13.0, Color(0, 0, 0, 0.6))
		Icons.draw(c, entry.icon, Vector2(x - wide / 2.0, y - 6.0), 13.0, Color.WHITE)
		if entry.who_id != 0:
			_text(c, Vector2(x - wide - 10.0, y), entry.who, 16, _side_color(entry.who_id), HORIZONTAL_ALIGNMENT_RIGHT, true)


func _side_color(id: int) -> Color:
	return GOLD if id == game.my_id else OURS.lightened(0.2) if game.team_of(id) == game.team else THEIRS.lightened(0.15)


## Eigene Erfolge kurz unter dem Fadenkreuz.
func _notices(c: Control, at: Vector2) -> void:
	if game.notices.is_empty():
		return
	var width := 0.0
	for n: Dictionary in game.notices:
		width = maxf(width, _width(n.text, 17) + 52.0)
	_panel(c, Rect2(at.x - width / 2.0, at.y, width, 8.0 + game.notices.size() * 23.0), Color(PANEL, 0.6))
	for i in game.notices.size():
		var n: Dictionary = game.notices[i]
		var y := at.y + 21.0 + i * 23.0
		Icons.draw(c, n.icon, Vector2(at.x - width / 2.0 + 22.0, y - 6.0), 12.0, GOOD)
		_text(c, Vector2(at.x - width / 2.0 + 42.0, y), n.text, 17)


## Mitspieler mit Klasse und Leben: unten links, auf den Karten oben links (`top`).
func _team(c: Control, top: float) -> void:
	const ROW := 21.0
	const WIDTH := 232.0
	const MOST := 8
	var mates := game.mates()
	var ids := mates.keys()
	ids.erase(game.my_id)
	if mates.has(game.my_id):
		ids.push_front(game.my_id)
	var shown := mini(ids.size(), MOST)
	var more := ids.size() - shown
	var height := 32.0 + (shown + int(more > 0)) * ROW
	var at := Vector2(EDGE, top if top < INF else c.size.y - EDGE - height)
	_team_top = at.y
	c.draw_rect(Rect2(at, Vector2(WIDTH, height)), PANEL)
	c.draw_rect(Rect2(at, Vector2(3, height)), GOOD)
	_text(c, at + Vector2(13, 20), "TEAM", 16, GOOD, HORIZONTAL_ALIGNMENT_LEFT, true)
	for i in shown:
		var id: int = ids[i]
		var p: Dictionary = game.roster[id]
		var e: Dictionary = game.latest.entities.get(id, {})
		var y := at.y + 41.0 + i * ROW
		var alive: bool = not e.is_empty() and e.alive
		var color := Color(DIM, 0.8) if not alive else GOLD if id == game.my_id else Color.WHITE
		Icons.draw(c, Icons.CLASSES[clampi(p.cls, 0, 3)], Vector2(at.x + 21.0, y - 5.0), 13.0, color)
		_text(c, Vector2(at.x + 36.0, y), p.name, 16, color)
		var hp := "–" if e.is_empty() else str(e.hp) if alive else "am Boden" if e.down else "tot"
		_text(c, Vector2(at.x + WIDTH - 10.0, y), hp, 16, color if alive and e.hp > 35 else THEIRS.lightened(0.2), HORIZONTAL_ALIGNMENT_RIGHT, alive)
	if more > 0:
		_text(c, Vector2(at.x + 36.0, at.y + 41.0 + shown * ROW), "und %d weitere (%s)" % [more, Bindings.label("score")], 14, DIM)


## Unten rechts, von unten nach oben: Leben, Ausrüstung, Waffe; im Fahrzeug dazu dessen Zustand.
func _status(c: Control, size: Vector2, me: Dictionary) -> void:
	var right := size.x - EDGE
	var y := _health(c, Vector2(right, size.y - EDGE), me)
	var v := game.my_vehicle()
	if v.is_empty():
		if game.swimming():
			_strip(c, Vector2(right, y), "Schwimmen – keine Waffen · Umschalt schneller", Color(0.7, 0.9, 1.0))
		elif me.alive:
			y = _loadout(c, Vector2(right, y), me)
			_weapon(c, Vector2(right, y), me)
		return
	if game.rides_armed():
		y = _loadout(c, Vector2(right, y), me)
		y = _weapon(c, Vector2(right, y), me)
	_vehicle(c, Vector2(right, y), size, me, v)


## Einzeiler am rechten Rand; `at` ist die untere rechte Ecke. Liefert die Oberkante mit Abstand.
func _strip(c: Control, at: Vector2, text: String, color := Color.WHITE) -> float:
	var width := _width(text, 15) + 20.0
	_panel(c, Rect2(at.x - width, at.y - 26.0, width, 26))
	_text(c, at + Vector2(-10, -8), text, 15, color, HORIZONTAL_ALIGNMENT_RIGHT)
	return at.y - 32.0


func _health(c: Control, at: Vector2, me: Dictionary) -> float:
	const PARTS := 10
	const PART := 15.0
	var rect := Rect2(at.x - 262.0, at.y - 36.0, 262, 36)
	_panel(c, rect)
	var low: bool = me.hp <= 35
	var tone := THEIRS if low else Color.WHITE
	for i in PARTS:
		var part := Rect2(rect.position + Vector2(8.0 + i * PART, 12), Vector2(PART - 2.0, 12))
		c.draw_rect(part, Color(1, 1, 1, 0.16))
		var fill := clampf(me.hp / 100.0 * PARTS - i, 0.0, 1.0)
		if fill > 0.0:
			c.draw_rect(Rect2(part.position, Vector2(part.size.x * fill, part.size.y)), tone)
	_text(c, Vector2(rect.end.x - 44.0, rect.position.y + 24.0), "%d LP" % me.hp, 17, tone, HORIZONTAL_ALIGNMENT_RIGHT, true)
	var badge := Rect2(rect.end.x - 36.0, rect.position.y, 36, 36)
	c.draw_rect(badge, Color(1, 1, 1, 0.1))
	Icons.draw(c, Icons.CLASSES[clampi(me.cls, 0, 3)], badge.get_center(), 19.0, Color.WHITE)
	return rect.position.y - 6.0


## Feld mit Taste, Symbol und Vorrat; der gewählte Slot ist hell gerahmt.
func _slot(c: Control, at: Vector2, key: String, icon: String, info: String, active: bool, usable: bool) -> void:
	var rect := Rect2(at, Vector2(58, 40))
	_panel(c, rect, Color(0.34, 0.31, 0.16, 0.8) if active else PANEL, GOLD if active else Color(1, 1, 1, 0.14))
	var color := GOLD if active else Color.WHITE
	if not usable:
		color = Color(1.0, 0.5, 0.42) if active else Color(0.5, 0.5, 0.5)
	var tall := minf(20.0, 30.0 * 20.0 / Icons.width(icon, 20.0))
	Icons.draw(c, icon, rect.position + Vector2(29.0 if info == "" else 23.0, 24), tall, color)
	_text(c, rect.position + Vector2(4, 12), key, 11, DIM)
	if info != "":
		_text(c, rect.position + Vector2(54, 35), info, 14, color, HORIZONTAL_ALIGNMENT_RIGHT, true)


## Waffen und Ausrüstung, links daneben Teamheilung und bei Nacht die Lichter.
func _loadout(c: Control, at: Vector2, me: Dictionary) -> float:
	var cls := clampi(me.cls, 0, 3)
	var count := game.slot_count()
	var x := at.x - count * 62.0 + 4.0
	var y := at.y - 40.0
	for i in count:
		var icon: String = Icons.GUNS[clampi(me.gun, 0, 3)] if i == 0 else "pistol" if i == 1 else Icons.GADGETS[cls][i - 2]
		var info := ""
		var usable := true
		if i >= 2 and Game.GADGET_MAX[cls][i - 2] > 0:
			usable = me.charges[i - 2] > 0
			info = "×%d" % me.charges[i - 2] if usable else "%d s" % me.recharge[i - 2]
		_slot(c, Vector2(x + i * 62.0, y), Bindings.label("slot%d" % (i + 1)), icon, info, i == game.slot, usable)
	x -= 70.0
	if me.cls == 2:
		var ready: bool = me.ability <= 0.0
		_slot(c, Vector2(x, y), Bindings.label("ability"), "cross", "" if ready else "%d s" % ceili(me.ability), false, ready)
		x -= 62.0
	if game.level.night:
		_slot(c, Vector2(x, y), Bindings.label("flare"), "flare", "×%d" % me.flares, false, me.flares > 0)
		_slot(c, Vector2(x - 62.0, y), Bindings.label("lamp"), "lamp", "", game.lamp, true)
	return y - 6.0


## Munition groß, darunter Name und beste Entfernung der Waffe in der Hand.
func _weapon(c: Control, at: Vector2, me: Dictionary) -> float:
	var cls := clampi(me.cls, 0, 3)
	var held := clampi(me.gun, 0, 3)  # Hauptwaffe in der Hand, auch eine aufgehobene
	var rect := Rect2(at.x - WEAPON_BOX.x, at.y - WEAPON_BOX.y, WEAPON_BOX.x, WEAPON_BOX.y)
	_panel(c, rect)
	var foot := rect.end - Vector2(10, 0)
	if game.slot >= 2:
		var k: int = game.slot - 2
		var most: int = Game.GADGET_MAX[cls][k]
		var icon: String = Icons.GADGETS[cls][k]
		Icons.draw(c, icon, rect.position + Vector2(48, 30), 28.0, Color.WHITE)
		if most > 0:
			_text(c, Vector2(foot.x, rect.position.y + 42.0), "×%d" % me.charges[k], 34, Color.WHITE if me.charges[k] > 0 else THEIRS, HORIZONTAL_ALIGNMENT_RIGHT, true)
		_text(c, foot + Vector2(0, -26), Game.GADGET_NAMES[cls][k].to_upper(), 16, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, true)
		var note := "unbegrenzt" if most == 0 else "voll" if me.charges[k] >= most else "+1 in %d s" % me.recharge[k]
		_text(c, foot + Vector2(0, -9), note, 13, DIM, HORIZONTAL_ALIGNMENT_RIGHT)
		return rect.position.y - 6.0
	var spare: String = "∞" if me.reserve == 255 else str(me.reserve)
	var loading: bool = me.reload > 0.0
	var dry: bool = me.ammo == 0 and me.reserve == 0 and not loading
	if loading:
		_text(c, Vector2(foot.x, rect.position.y + 38.0), "LÄDT NACH", 24, GOLD, HORIZONTAL_ALIGNMENT_RIGHT, true)
	elif me.slot == game.slot:
		var rest := " / " + spare
		_text(c, Vector2(foot.x, rect.position.y + 42.0), rest, 22, Color(0.88, 0.88, 0.88), HORIZONTAL_ALIGNMENT_RIGHT, true)
		_text(c, Vector2(foot.x - _width(rest, 22, true), rect.position.y + 42.0), str(me.ammo), 42, THEIRS if me.ammo == 0 else Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, true)
	_text(c, foot + Vector2(0, -26), ("Colt M1911" if game.slot == 1 else Game.Kit.gun_name(held, me.kit, Game.GUN_NAMES[held])).to_upper(), 16, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, true)
	_text(c, foot + Vector2(0, -9), "am besten " + Game.sweet_text(held if game.slot == 0 else 4, game.gun_effect().reach if game.slot == 0 else 1.0), 13, DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	var top := rect.position.y - 6.0
	if dry:
		top = _strip(c, Vector2(at.x, top), "Leer – Waffe eines Gefallenen aufheben (%s) oder Munition holen" % Bindings.label("use") if game.slot == 0 else "Pistole leer", Color(1.0, 0.6, 0.5))
	return top


func _vehicle(c: Control, at: Vector2, size: Vector2, me: Dictionary, v: Dictionary) -> void:
	var fixed: bool = v.type >= Game.CANNON and v.type != Game.CRUISER and not Game.mobile(v.type)
	var fire := Bindings.brief("fire")
	var aim := Bindings.brief("aim")
	var leave := Bindings.label("use")
	var drive := Bindings.pair("forward", "back")
	var turn := Bindings.pair("left", "right")
	var sight := "%s Ansicht · %s Zoom" % [Bindings.label("view"), Bindings.zoom()]
	var help := "Maus zielen · %s feuern · %s · %s verlassen" % [fire, sight, leave]
	var seat := "Richtschütze"
	if not fixed:
		help = ["%s Fahrt · %s Ruder · %s aussteigen" % [drive, turn, leave], "%s Fahrt · %s drehen · %s Kanone · %s MG · %s aussteigen" % [drive, turn, fire, aim, leave],
			"%s fliegen · %s steigen · %s sinken · %s abspringen" % [Bindings.moves(), Bindings.label("up"), Bindings.label("down"), leave],
			"%s Gas (startet selbst) · Maus %s · ohne %s sinkt es · %s Bombe · %s abspringen" % [Bindings.label("forward"), "zurück steigt, vor sinkt" if Game.Settings.invert_plane else "vor steigt, zurück sinkt", Bindings.label("forward"), aim, leave],
			"Maus richten · %s halten feuert · %s aussteigen" % [fire, leave]][v.type] if v.type <= 4 else \
			"Maus zielen · %s halten feuert · %s abspringen" % [fire, leave] if v.type == Game.TRANSPORT else \
			"%s Fahrt · %s Ruder · %s feuern · %s Zielkarte · %s verlassen" % [drive, turn, fire, aim, leave]
		if v.type == 3:
			# Am Boden und im Tiefflug über Land zählt anderes als hoch in der Luft.
			var ground: float = game.level.height(v.pos.x, v.pos.z)
			var above: float = v.pos.y - maxf(0.0, ground)
			if above < 0.4:
				help = "%s Gas (startet selbst) · %s lenken · %s bremsen, dann rückwärts · %s aussteigen" % [Bindings.label("forward"), turn, Bindings.label("back"), leave]
			elif above < 15.0 and ground > 0.0:
				help = "Landen: %s loslassen, flach aufsetzen, %s bremst · %s durchstarten · %s abspringen" % [Bindings.label("forward"), Bindings.label("back"), Bindings.label("forward"), leave]
		if me.seat != 0:
			help = "Geschützt im Panzer – %s aussteigen" % leave if v.type == 1 else "%s schießen · %s zielen · %s nachladen · %s Waffe · %s aussteigen" % [fire, aim, Bindings.label("reload"), Bindings.pair("slot1", "slot2"), leave] if game.rides_ego() else "Maus zielen · %s schießen · %s aussteigen" % [fire, leave]
			if v.type == Game.TRANSPORT:
				help = "%s abspringen, der Schirm öffnet sich erst kurz vor dem Boden · %s ans Türgeschütz" % [leave, Bindings.pair("seat1", "seat2")] if me.seat >= Game.TRANSPORT_CABIN else "Maus zielen · %s halten feuert · %s abspringen" % [fire, leave]
			elif Game.deck_flak(v.type, me.seat):
				help = "Maus zielen · %s halten feuert · %s Steuer · %s verlassen" % [fire, Bindings.label("seat1"), leave]
			seat = "Bordschütze" if me.seat == Game.gunner_seat(v.type) else "Mitfahrer"
		elif v.type != 4:
			seat = "Pilot" if v.type in [2, 3] else "Kapitän" if v.type == Game.CRUISER else "Fahrer"
		if not game.rides_ego() and v.type != Game.TRANSPORT:
			help += " · " + sight
	var y := _strip(c, at, help, Color(0.88, 0.88, 0.88))
	var facts := PackedStringArray()
	if Game.deck_flak(v.type, me.seat):
		facts.append("außerhalb des Schussfelds" if game.off_arc() else "Geschütz feuerbereit" if v.type == Game.TRANSPORT else "Flak feuerbereit")
	elif v.type == Game.TRANSPORT:
		facts.append("Absprung aus %.0f m" % (v.pos.y - maxf(0.0, game.level.surface(v.pos.x, v.pos.z))))
	elif v.type == Game.CRUISER:
		facts.append("lädt nach %.0f s" % me.cooldown if me.cooldown > 0.05 else "Türme feuerbereit")
	elif v.type in [2, 3]:
		var high := maxf(0.0, v.pos.y - maxf(0.0, game.level.surface(v.pos.x, v.pos.z)))
		var worn: bool = v.hp < 100 or v.type == 3 and me.get("bombs", 0) < 5
		facts.append("Service im Stand" if worn and high < 0.3 and game.own_airfield(v.pos) else "Höhe %.0f m" % high)
	if v.type == 3 and me.seat == 0:
		facts.append("Bomben %d/5" % me.get("bombs", 0))
	var seats: int = Game.SEAT_COUNT.get(v.type, 0)
	var height := 64.0 + (20.0 if not facts.is_empty() else 0.0) + (seats * 19.0 + 6.0 if seats > 0 else 0.0)
	var rect := Rect2(at.x - 262.0, y - height, 262, height)
	_panel(c, rect)
	var icon := Icons.VEHICLES[clampi(v.type, 0, Icons.VEHICLES.size() - 1)]
	Icons.draw(c, icon, rect.position + Vector2(28, 20), 16.0, Color.WHITE)
	_text(c, rect.position + Vector2(54, 26), Game.VEHICLE_NAMES[v.type].to_upper(), 18, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, true)
	if seats == 0:  # sonst zeigt die Sitzliste den eigenen Platz
		_text(c, rect.position + Vector2(252, 26), seat, 15, DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	var tone := GOOD if v.hp > 50 else Color(1.0, 0.75, 0.25) if v.hp > 25 else THEIRS
	if v.type == Game.TRANSPORT:
		_text(c, rect.position + Vector2(10, 51), "unverwundbar", 15, GOOD)
	else:
		_bar(c, Rect2(rect.position + Vector2(10, 42), Vector2(190, 9)), v.hp / 100.0, tone)
		_text(c, rect.position + Vector2(252, 52), "%d %%" % v.hp, 17, tone, HORIZONTAL_ALIGNMENT_RIGHT, true)
	var line := rect.position.y + 72.0
	if not facts.is_empty():
		_text(c, Vector2(rect.position.x + 10.0, line), "  ·  ".join(facts), 15)
		line += 20.0
	for k in seats:
		var owner := game.seat_owner(k)
		var role := "Mitfahrer"
		if v.type == Game.TRANSPORT:
			role = ["Türgeschütz vorn", "Türgeschütz hinten"][k] if k < Game.TRANSPORT_CABIN else "Springer"
		elif k == 0:
			role = "Pilot" if v.type == 2 else "Kapitän" if v.type == Game.CRUISER else "Fahrer"
		elif v.type == Game.CRUISER:
			role = "Flak backbord" if k == 1 else "Flak steuerbord"
		elif k == Game.gunner_seat(v.type):
			role = "Bordschütze"
		var color := GOLD if owner == game.my_id else Color(0.6, 0.9, 0.65) if owner == 0 else DIM
		_text(c, Vector2(rect.position.x + 10.0, line + 4.0 + k * 19.0), "%s  %s" % [Bindings.label("seat%d" % (k + 1)), role], 14, color)
		_text(c, Vector2(rect.end.x - 10.0, line + 4.0 + k * 19.0), "frei" if owner == 0 else game.display_name(owner), 14, color, HORIZONTAL_ALIGNMENT_RIGHT)
	if game.pilotless():
		_text(c, Vector2(size.x / 2.0, size.y * 0.3), "Kein Pilot! %s übernehmen · %s abspringen" % [Bindings.label("seat1"), Bindings.label("use")], 28, Color(1.0, 0.45, 0.35), HORIZONTAL_ALIGNMENT_CENTER, true)


## Balken der laufenden Tätigkeit: Schrank, Teamheilung, Wiederbeleben.
func _work(c: Control, size: Vector2, me: Dictionary) -> void:
	if me.work == 0 or game.latest.phase != 0:
		return
	var at := Vector2(size.x / 2.0, size.y * 0.42 + 130.0 if me.work == Game.WORK_BEING_REVIVED else size.y * 0.76)
	var label: String = Game.WORK_NAMES[me.work]
	if me.reload > 0.0 and me.alive:
		label += " – erst nachladen"
	_prompt(c, at, "", label, Color(0.6, 1.0, 0.65) if me.work != 1 else Color.WHITE)
	_bar(c, Rect2(at.x - 90.0, at.y + 14.0, 180, 7), 1.0 - me.work_left / Game.WORK_SECS, Color(0.6, 1.0, 0.65) if me.work != 1 else GOLD)


func _revive_hint(c: Control, size: Vector2, me: Dictionary) -> void:
	if not me.alive or me.cls != 2 or me.in_vehicle or me.work != 0:
		return
	for id: int in game.latest.entities:
		var e: Dictionary = game.latest.entities[id]
		if not game.revivable(e) or e.pos.distance_to(me.pos) > 2.6:
			continue
		_prompt(c, Vector2(size.x / 2.0, size.y * 0.7), Bindings.label("fire" if game.slot == 2 else "slot3"), ("%s wiederbeleben" if game.slot == 2 else "Defibrillator für %s ziehen") % game.display_name(id), Color(0.6, 1.0, 0.65))
		return


## Gegenstück: OUTSIDE_SECS in server/src/sim/vehicles.rs; die verstrichene Zeit schickt der Server mit (me.outside).
const OUTSIDE_SECS := 8.0


## Warnung mit Countdown, solange der eigene Hubschrauber außerhalb des Kampfgebiets oder das Flugzeug außerhalb seines Flugraums ist,
## oder solange man im gegnerischen Hauptquartier steht (zu Fuß oder im Fahrzeug).
func _battle_area(c: Control, size: Vector2, me: Dictionary) -> void:
	var outside: float = me.get("outside", 0.0)
	if not me.alive or outside <= 0.0:
		return
	var pos: Vector3 = game.my_vehicle().get("pos", game.predicted_position()) if me.in_vehicle else game.predicted_position()
	var in_hq: bool = game.level.in_enemy_hq(pos)
	var left := maxf(0.0, OUTSIDE_SECS - outside)
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * 8.0)
	c.draw_rect(Rect2(Vector2.ZERO, size), Color(0.8, 0.05, 0.0, 0.10 + 0.08 * pulse))
	var title := "Gegnerische Basis – kein Zutritt!" if in_hq else "Du verlässt das Kampfgebiet!"
	_text(c, Vector2(size.x / 2.0, size.y * 0.3), title, 34, Color(1.0, 0.4, 0.3), HORIZONTAL_ALIGNMENT_CENTER)
	_text(c, Vector2(size.x / 2.0, size.y * 0.3 + 40), ("Raus hier – noch %.0f s" if in_hq else "Kehr um – noch %.0f s") % ceilf(left), 26, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)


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
	_closed_bases(c)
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
		_text(c, p + Vector2(0, 7), game.level.labels[i], 20, color.lightened(0.5), HORIZONTAL_ALIGNMENT_CENTER, true)
		_text(c, p + Vector2(0, 24), o.name, 13, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_map_allies(c, s)
	for e: Dictionary in s.entities.values():
		if e.foe and e.alive and e.spotted:
			c.draw_circle(_screen(c, e.pos), 5.0, Color(1.0, 0.25, 0.2))
	for ping: Dictionary in s.pings:
		var kind: Dictionary = Game.Pings.KINDS[ping.kind]
		var p := _screen(c, ping.pos)
		c.draw_circle(p, 13.0, Color(0, 0, 0, 0.75))
		c.draw_arc(p, 13.0, 0, TAU, 28, kind.color, 2.0, true)
		Icons.draw(c, kind.icon, p, 8.0, kind.color)
	var at := _screen(c, game.my_vehicle().pos if game.me.in_vehicle and not game.my_vehicle().is_empty() else game.predicted_position())
	var ahead := Vector2(-sin(game.yaw), -cos(game.yaw))
	var across := ahead.orthogonal()
	c.draw_colored_polygon(PackedVector2Array([at + ahead * 14.0, at - ahead * 8.0 + across * 8.0, at - ahead * 4.0, at - ahead * 8.0 - across * 8.0]), Color(1.0, 0.9, 0.3))
	_text(c, at + Vector2(0, -18), "Du", 14, Color(1.0, 0.92, 0.6), HORIZONTAL_ALIGNMENT_CENTER)
	_text(c, Vector2((size.x - CLASS_PANEL) / 2.0, size.y - 22), "%s · %s schließt die Karte" % [game.level.title(), Bindings.label("map")], 18, Color(1.0, 0.92, 0.6), HORIZONTAL_ALIGNMENT_CENTER)
	_class_panel(c, size, game.picked_class)
	_redeploy_button(c, size, s)
	_team_button(c, size)


## Gesperrte Basis der Gegner auf beiden Karten.
func _closed_bases(c: Control) -> void:
	for area: Rect2 in game.level.enemy_hqs():
		var a := _screen(c, Vector3(area.position.x, 0, area.position.y))
		var b := _screen(c, Vector3(area.end.x, 0, area.end.y))
		var rect := Rect2(a, b - a).abs()
		c.draw_rect(rect, Color(0.9, 0.1, 0.05, 0.25))
		c.draw_rect(rect, Color(1.0, 0.4, 0.32), false, 2.0)
		_text(c, rect.get_center() + Vector2(0, 5), "Gesperrt", 13, Color(1.0, 0.75, 0.65), HORIZONTAL_ALIGNMENT_CENTER)


## Einstiegskarte: Verbündete, offene Ziele und wählbare Punkte.
func _deploy(c: Control, size: Vector2, s: Dictionary, me: Dictionary) -> void:
	_closed_bases(c)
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
		_text(c, at + Vector2(0, 47), "%s · %s" % [Game.GUN_NAMES[k], Game.sweet_text(k, Game.Kit.effect(k, Game.Kit.chosen(k)).reach)], 14)
		_text(c, at + Vector2(0, 66), " · ".join(PackedStringArray(Game.GADGET_NAMES[k])), 14 if Game.GADGET_NAMES[k].size() < 3 else 12)
		var kit: int = Game.Kit.chosen(k)
		if kit != 0:  # Eigene Teile sagen hier mehr als die Beschreibung der Klasse.
			c.draw_multiline_string(_font, at + Vector2(0, 90), Game.Kit.summary(k, kit), HORIZONTAL_ALIGNMENT_LEFT, CLASS_CARD.x - 20.0, 14, 2, Color(1.0, 0.92, 0.6))
		else:
			for i in 2:
				_text(c, at + Vector2(0, 90 + i * 18), Game.CLASS_HINTS[k][i], 14, Color(0.75, 0.85, 0.9))
		for n in Game.Kit.SLOTS:
			var chip := loadout_rect(size, k, n)
			var own: bool = Game.Kit.active[k] == n
			c.draw_rect(chip, Color(1.0, 0.85, 0.3) if own else Color(0.3, 0.38, 0.45) if chip.has_point(c.get_local_mouse_position()) else Color(0.17, 0.21, 0.25))
			_text(c, chip.get_center() + Vector2(0, 5), str(n + 1), 14, Color.BLACK if own else Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)


## Kästchen 1 bis 3 rechts oben auf jeder Klassenkarte: das Loadout, mit dem man einsteigt.
func loadout_rect(size: Vector2, k: int, n: int) -> Rect2:
	var card := class_rect(size, k)
	return Rect2(card.end.x - 86.0 + n * 27.0, card.position.y + 8.0, 24, 22)


func pick_loadout(at: Vector2) -> void:
	for k in Game.CLASS_NAMES.size():
		for n in Game.Kit.SLOTS:
			if game._map_open and loadout_rect(_canvas.size, k, n).has_point(at):
				Game.Kit.active[k] = n
				Game.Kit.store()
				get_tree().call_group(Game.LoadoutMenu.GROUP, "refresh")


## Knopf unter der Teamwahl auf beiden Karten, damit er nicht in die Map ragt.
func loadout_button(size: Vector2) -> Rect2:
	var team := team_button(size)
	return Rect2(team.position + Vector2(0, team.size.y + 10.0), team.size)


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
	if game.picked_class == game.me.cls and not game.other_loadout():
		note = "erst Klasse oder Loadout wechseln"
	_text(c, Vector2(rect.get_center().x, rect.end.y + 20), note, 14, Color(0.85, 0.85, 0.85), HORIZONTAL_ALIGNMENT_CENTER)


## Knopf links unten auf beiden Karten.
func team_button(size: Vector2) -> Rect2:
	return Rect2(16, size.y - 124, 210, 44)


func _team_button(c: Control, size: Vector2) -> void:
	var rect := team_button(size)
	var hover := rect.has_point(c.get_local_mouse_position())
	c.draw_rect(rect, Color(0.2, 0.27, 0.34, 0.92) if hover else Color(0.1, 0.13, 0.16, 0.92))
	c.draw_rect(rect, Color(1, 1, 1, 0.8 if hover else 0.3), false, 2.0)
	_text(c, rect.get_center() + Vector2(0, 6), "%s – Team wechseln" % Bindings.label("team"), 18, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	rect = loadout_button(size)
	hover = rect.has_point(c.get_local_mouse_position())
	c.draw_rect(rect, Color(0.2, 0.27, 0.34, 0.92) if hover else Color(0.1, 0.13, 0.16, 0.92))
	c.draw_rect(rect, Color(1, 1, 1, 0.8 if hover else 0.3), false, 2.0)
	_text(c, rect.get_center() + Vector2(0, 6), "Klassen anpassen", 18, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)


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


## Mit gezogenem Schweißgerät: Zustand aller Fahrzeuge in der Nähe.
func _repair_bars(c: Control) -> void:
	if not game.alive() or game.me.in_vehicle or game.me.cls != 3 or game.slot != 2:
		return
	var reach := game.vehicle_in_reach()
	for id: int in game.latest.vehicles:
		var v: Dictionary = game.latest.vehicles[id]
		var at := game.vehicle_position(id)
		if not v.alive or v.type == Game.TRANSPORT or at == Vector3.INF or at.distance_to(game.camera.position) > 80.0:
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
	# Dicht neben der Kamera liegen Punkte Hunderttausende Pixel außerhalb; dort scheitert das Zeichnen der Dreiecke.
	var visible_area := Rect2(Vector2.ZERO, size).grow(200.0)
	for id: int in s.entities:
		var e: Dictionary = s.entities[id]
		if id == game.my_id or e.foe:
			continue
		var pos := game.soldier_position(id)
		if e.bot and (e.seated or not e.alive and not (e.down and game.me.cls == 2) or pos.distance_to(game.camera.position) > BOT_MARK_RANGE):
			continue
		var p := _screen(c, pos + Vector3(0, 2.2, 0))
		if not visible_area.has_point(p) or (aiming and p.distance_to(size * 0.5) < 70.0):
			continue
		if e.bot:
			# Verbündete Bots nur dezent, sonst verdecken sie das Gefecht.
			c.draw_colored_polygon(PackedVector2Array([p + Vector2(-5, -4), p + Vector2(5, -4), p + Vector2(0, 3)]), Color(0.45, 0.75, 1.0, 0.75) if e.alive else Color(0.5, 1.0, 0.6))
			if e.down:
				_text(c, p + Vector2(0, 16), "wiederbeleben", 13, Color(0.5, 1.0, 0.6), HORIZONTAL_ALIGNMENT_CENTER)
			continue
		if e.down and game.me.cls == 2 and game.me.alive:
			continue  # Ihn zeigt schon der Hilferuf.
		var letter: String = ["S", "SNP", "✚", "M"][clampi(e.cls, 0, 3)]
		var color := Color(0.6, 0.85, 1.0) if e.hp > 45 else Color(1.0, 0.55, 0.45)
		_text(c, p, "%s %s" % [letter, game.display_name(id)], 14, color, HORIZONTAL_ALIGNMENT_CENTER)
		if not e.alive:
			_text(c, p + Vector2(0, 16), "am Boden" if e.down else "ausgefallen", 12, Color(1.0, 0.5, 0.4), HORIZONTAL_ALIGNMENT_CENTER)
	# Verbündete Panzer mit Besatzung: gleiches Zeichen wie bei Soldaten, nur größer. Gegnerische verrät nur ihre Farbe.
	for id: int in s.vehicles:
		var v: Dictionary = s.vehicles[id]
		if v.type != 1 or not v.alive or v.crew == 0 or game.me.in_vehicle and id == game.me.vehicle or game.tank_livery(id, v) != "ally":
			continue
		var at := game.vehicle_position(id)
		var p := _screen(c, at + Vector3(0, 5.6, 0)) if at != Vector3.INF else Vector2.INF
		if visible_area.has_point(p) and not (aiming and p.distance_to(size * 0.5) < 70.0):
			c.draw_colored_polygon(PackedVector2Array([p + Vector2(-11, -9), p + Vector2(11, -9), p + Vector2(0, 7)]), Color(0, 0, 0, 0.6))
			c.draw_colored_polygon(PackedVector2Array([p + Vector2(-8, -7), p + Vector2(8, -7), p + Vector2(0, 4)]), Color(0.45, 0.75, 1.0))
	_edge_marks.clear()
	var order := range(game.level.objectives.size())
	var first := _order_goal()
	if first >= 0:  # Der Auftrag bekommt seinen Platz zuerst.
		order.erase(first)
		order.push_front(first)
	for i: int in order:
		# Eigene Ziele zählen nur, wo man sie verteidigen muss.
		if game.goal_open(i) and (not game.goal_done(i) or game.goal_attacked(i) or game.level.mode == LevelData.Mode.DEFEND):
			_goal_marker(c, size, i)
	_calls(c, size)


## Rückt eine Marke auf den Schirm und weg von den festen Anzeigen am Rand.
func _keep_clear(p: Vector2, size: Vector2, behind := false) -> Vector2:
	p = p.clamp(Vector2(50, 140), size - Vector2(50, 90))
	var corner := EDGE + 2.0 * game.minimap.RADIUS + 60.0
	if p.x < corner and p.y < corner:  # nicht hinter Minimap und Auftrag
		p.y = corner
	# ebenso unten: Team links, Waffen und Fahrzeug rechts
	if p.x < EDGE + 270.0:
		p.y = minf(p.y, _team_top - 60.0)
	elif p.x > size.x - 300.0:
		p.y = minf(p.y, size.y - (290.0 if game.my_vehicle().is_empty() else 390.0))
	if behind or p.x < 51.0 or p.x > size.x - 51.0:  # am Rand übereinander statt aufeinander
		for other in _edge_marks:
			if absf(p.x - other.x) < 40.0 and absf(p.y - other.y) < 64.0:
				p.y = other.y - 64.0
		_edge_marks.append(p)
	return p


## Marke mit Symbol und Entfernung, am Bildrand, wenn der Ort nicht im Bild liegt.
func _call_marker(c: Control, size: Vector2, world: Vector3, icon: String, tone: Color, title: String, fade := 1.0) -> void:
	var p := _screen(c, world)
	var behind := false
	if p == Vector2.INF:
		var local := game.camera.global_transform.affine_inverse() * world
		p = Vector2(size.x * (0.8 if local.x > 0.0 else 0.2), size.y - 90)
		behind = true
	p = _keep_clear(p, size, behind)
	if (game.scoped or game.ads_blend > 0.5) and p.distance_to(size * 0.5) < 40.0:
		fade *= 0.35
	c.draw_circle(p, 16.0, Color(tone.darkened(0.7), 0.85 * fade))
	c.draw_arc(p, 16.0, 0, TAU, 32, Color(tone, fade), 2.0, true)
	Icons.draw(c, icon, p, 14.0 if Icons.width(icon, 14.0) < 24.0 else 10.0, Color(tone.lightened(0.3), fade))
	_text(c, p + Vector2(0, 33), title, 14, Color(tone.lightened(0.4), fade), HORIZONTAL_ALIGNMENT_CENTER, true)
	_text(c, p + Vector2(0, 49), "%.0f m" % world.distance_to(game.camera.position), 13, Color(1, 1, 1, fade), HORIZONTAL_ALIGNMENT_CENTER)


## Zielmarken und, für Sanitäter, die Rufe der Gefallenen.
func _calls(c: Control, size: Vector2) -> void:
	for p: Dictionary in game.latest.pings:
		var kind: Dictionary = Game.Pings.KINDS[p.kind]
		_call_marker(c, size, p.pos + Vector3(0, 1.5, 0), kind.icon, kind.color, (Game.Pings.KINDS[p.kind].get("comes", "Deine Marke") if p.owner == game.my_id else game.display_name(p.owner)), clampf(p.left / 4.0, 0.3, 1.0))
	if game.me.cls != 2 or not game.me.alive:
		return
	for id: int in game.latest.entities:
		var e: Dictionary = game.latest.entities[id]
		if id != game.my_id and not e.bot and game.revivable(e):
			_call_marker(c, size, e.pos + Vector3(0, 1.0, 0), "cross", Color(0.5, 1.0, 0.6), game.display_name(id))


func _goal_marker(c: Control, size: Vector2, i: int) -> void:
	var o: Dictionary = game.level.objectives[i]
	var world := Vector3(o.x, game.level.goal_height(o) + 7.0, o.z)
	var p := _screen(c, world)
	var behind := false
	if p == Vector2.INF:
		# Im Gefecht wären es am Rand zu viele auf einmal.
		if game.level.mode == LevelData.Mode.BATTLE and not game.goal_attacked(i):
			return
		# Hinter der Kamera: am unteren Rand auf der richtigen Seite anzeigen.
		var local := game.camera.global_transform.affine_inverse() * world
		p = Vector2(size.x * (0.8 if local.x > 0.0 else 0.2), size.y - 90)
		behind = true
	p = _keep_clear(p, size, behind)
	if (game.scoped or game.ads_blend > 0.5) and p.distance_to(size * 0.5) < 70.0:
		return
	var meters := Vector2(o.x - game.camera.position.x, o.z - game.camera.position.z).length()
	var attacked := game.goal_attacked(i)
	var ours := game.goal_done(i)
	var tone := THEIRS if attacked or game.goal_owner(i) < 0 else OURS if ours else GOLD
	var main := i == _order_goal()
	_diamond(c, p, 17.0 if main else 13.0, Color(tone.darkened(0.6), 0.8), tone)
	_text(c, p + Vector2(0, 6 if main else 5), game.level.labels[i], 18 if main else 14, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, true)
	var below := 32.0
	if main:
		_text(c, p + Vector2(0, 34), "VERTEIDIGEN" if ours else "EROBERN", 15, tone.lightened(0.3), HORIZONTAL_ALIGNMENT_CENTER, true)
		below = 50.0
	_text(c, p + Vector2(0, below), "%d m" % meters, 14, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)


## Meiste Punkte zuerst, bei Gleichstand mehr Abschüsse, dann weniger Ausfälle.
static func ranking(roster: Dictionary) -> Array:
	var ids := roster.keys()
	ids.sort_custom(func(a: int, b: int) -> bool:
		var p: Dictionary = roster[a]
		var q: Dictionary = roster[b]
		if p.points != q.points:
			return p.points > q.points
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


## Neben dem Esc-Menü ist nur für eine Spalte Platz, dort steht der Gegner darunter.
func _side_boards(c: Control, at: Vector2) -> void:
	var mates := game.mates()
	var rivals := game.rivals()
	if rivals.is_empty():
		_scoreboard(c, at, mates, "Name")
		return
	var row := minf(28.0, (c.size.y - at.y - 116.0) / maxi(1, mates.size() + rivals.size()))
	_scoreboard(c, at, mates, "Eure Seite", row)
	_scoreboard(c, at + Vector2(0, 56.0 + mates.size() * row), rivals, "Gegner", row)


func _scoreboard(c: Control, at: Vector2, players: Dictionary, title: String, highest := 28.0) -> void:
	# Auch lange Listen sollen unter die Überschrift passen.
	var row := minf(highest, (c.size.y - at.y - 50.0) / maxi(1, players.size()))
	var font := clampi(int(row), 8, 17)
	var head := Color(0.8, 0.8, 0.8)
	c.draw_rect(Rect2(at - Vector2(16, 24), Vector2(BOARD_WIDTH, 40 + players.size() * row)), Color(0, 0, 0, 0.6))
	_text(c, at + Vector2(56, 0), title, 16, head)
	for column: Array in BOARD_COLUMNS:
		_text(c, at + Vector2(column[2], 0), column[0], 13, head, HORIZONTAL_ALIGNMENT_RIGHT)
	var y := row
	var place := 0
	for id: int in ranking(players):
		var p: Dictionary = players[id]
		place += 1
		if id == game.my_id:
			c.draw_rect(Rect2(at.x - 16, at.y + y - row * 0.7, BOARD_WIDTH, row), Color(1, 1, 1, 0.14))
		var color := Color(1.0, 0.85, 0.3) if place == 1 and p.points > 0 else Color.WHITE
		_text(c, at + Vector2(24, y), "%d." % place, font, color, HORIZONTAL_ALIGNMENT_RIGHT)
		Icons.draw(c, Icons.CLASSES[clampi(p.cls, 0, 3)], at + Vector2(41, y - font * 0.35), font * 0.75, color)
		var title_size := font
		while title_size > 8 and _width(p.name, title_size) > 152.0:
			title_size -= 1
		_text(c, at + Vector2(56, y), p.name, title_size, color)
		for column: Array in BOARD_COLUMNS:
			_text(c, at + Vector2(column[2], y), str(p[column[1]]), font, color, HORIZONTAL_ALIGNMENT_RIGHT, column[1] == "points")
		y += row
