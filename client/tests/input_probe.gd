extends Node
## Prüft den Weg eines Menschen: echte Tasten- und Mausereignisse statt Autopilot.
## Aufruf: ... -- --connect=IP:PORT --class=sniper --input-test=1

var game: Game
var failed := 0


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, text: String) -> void:
	print("CHECK %s [eingabe] %s" % ["ok  " if ok else "FAIL", text])
	if not ok:
		failed += 1


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)


## Zu Fuß und im Flugzeug zählt je ein eigener Schalter. Ins Flugzeug setzt sich die Probe nur zum Schein, innerhalb eines Bilds.
func _check_plane_mouse(pull_back: InputEventMouseMotion) -> void:
	var id: int = game.latest.vehicles.keys()[0]
	var type: int = game.latest.vehicles[id].type
	var me: Dictionary = game.me
	var right := true
	for plane: bool in [false, true]:
		for general: bool in [false, true]:
			for own: bool in [false, true]:
				Game.Settings.invert = general
				Game.Settings.invert_plane = own
				if plane:
					game.latest.vehicles[id].type = 3
					game.me = me.merged({"in_vehicle": true, "vehicle": id, "seat": 0}, true)
				right = right and game.flying() == plane
				game.pitch = 0.0
				game._unhandled_input(pull_back)
				right = right and game.pitch != 0.0 and (game.pitch > 0.0) == (own if plane else general)
				game.me = me
				game.latest.vehicles[id].type = type
	Game.Settings.invert_plane = true
	_check(right, "umgekehrte Maus: im Flugzeug gilt nur dessen Schalter, sonst nur der allgemeine")


## Beim Schießen im Laufen beginnt die eigene Leuchtspur in jedem Bild an der Mündung.
func _check_tracer() -> void:
	# In Blickrichtung des Startplatzes längs übers Deck und wieder zurück, sonst läuft man gegen den Turm oder fällt vom Träger.
	var heading: float = game.yaw
	_key(KEY_W, true)
	await _wait(0.3)
	_button(MOUSE_BUTTON_LEFT, true)
	var seen := 0
	var gap := 0.0
	var passed := 0.0
	var until := Time.get_ticks_msec() + 400
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
		for fx: Dictionary in game._effects:
			if fx.get("own", false):
				seen += 1
				var start: Vector3 = fx.node.transform * Vector3(0, 0, 0.5)
				gap = maxf(gap, start.distance_to(game.muzzle()))
				passed = maxf(passed, fx.from.distance_to(game.muzzle()))
	_button(MOUSE_BUTTON_LEFT, false)
	_key(KEY_W, false)
	_key(KEY_S, true)
	await _wait(0.7)
	_key(KEY_S, false)
	game.yaw = heading
	_check(seen > 0 and gap < 0.02, "Leuchtspur bleibt im Laufen an der Mündung (%.2f m, vorher %.2f m)" % [gap, passed])


func _tap(code: Key) -> void:
	_key(code, true)
	await _wait(0.1)
	_key(code, false)
	await _wait(0.4)


func _button(index: MouseButton, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = index
	e.pressed = down
	Input.parse_input_event(e)


func _run() -> void:
	await _wait(2.0)
	_check(game.connected and game.alive(), "verbunden und am Leben")

	var floor_y := game.level.height(game.me.pos.x, game.me.pos.z)
	_key(KEY_SPACE, true)
	await _wait(0.3)
	_check(game.me.pos.y > floor_y + 0.5 and game.camera.position.y > floor_y + 2.1, "Sprung auf Server und Client")
	await _wait(0.65)
	_key(KEY_SPACE, false)
	_check(absf(game.me.pos.y - floor_y) < 0.01, "Landung ohne erneuten Sprung")
	_key(KEY_CTRL, true)
	await _wait(0.3)
	_check(game.me.crouching and game.camera.position.y < floor_y + 1.15, "Strg duckt die Figur")
	_key(KEY_CTRL, false)
	await _wait(0.3)
	_check(not game.me.crouching and game.camera.position.y > floor_y + 1.5, "Aufstehen")
	await _tap(KEY_C)
	_check(game.me.prone and game.camera.position.y < floor_y + 0.6, "C legt die Figur hin")
	var lying: Vector3 = game.me.pos
	_key(KEY_W, true)
	await _wait(0.6)
	_key(KEY_W, false)
	var crawled: float = (game.me.pos - lying).length()
	_check(crawled > 0.2 and crawled < 1.2, "kriechen (%.2f m)" % crawled)
	await _tap(KEY_SPACE)
	_check(not game.me.prone and absf(game.me.pos.y - floor_y) < 0.2, "Leertaste lässt aufstehen, ohne zu springen")
	await _tap(KEY_C)
	await _tap(KEY_C)
	_check(not game.me.prone and game.camera.position.y > game.me.pos.y + 1.5, "C lässt wieder aufstehen")
	await _check_tracer()
	await _wait(1.3)

	_button(MOUSE_BUTTON_RIGHT, true)
	await _wait(0.3)
	var start: Vector3 = game.me.pos
	_key(KEY_SHIFT, true)
	_key(KEY_W, true)
	if game.me.cls == 1:
		_key(KEY_SPACE, true)
	var shaken := 0.0
	var until := Time.get_ticks_msec() + 450
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
		shaken = maxf(shaken, game.sway.length())
	_key(KEY_SPACE, false)
	_key(KEY_W, false)
	_key(KEY_SHIFT, false)
	await _wait(0.15)
	var distance := start.distance_to(game.me.pos)
	if game.me.cls == 1:
		_check(distance > 0.15 and distance < 0.9 and game.scoped, "im Zielfernrohr nur ganz langsam (%.2f m)" % distance)
		_check(absf(game.me.pos.y - start.y) < 0.3, "kein Sprung im Zielfernrohr")
		_check(shaken > 0.003, "Zielfernrohr wackelt beim Laufen (%.4f)" % shaken)
		await _wait(0.5)
		_check(game.sway.length() < 0.0001, "im Stehen ist es ruhig")
	else:
		if game.me.cls == 3:
			_check(game.scoped and absf(game.camera.fov - 34.0) < 0.1 and not game.gun.visible, "Karabiner mit kleinem Zielfernrohr")
			_check(shaken == 0.0, "Karabiner bleibt beim Laufen ruhig")
		else:
			_check(game.ads_blend == 1.0 and absf(game.camera.fov - 62.0) < 0.1, "Kimme und Korn mit Zoom")
		_check(distance > 0.2 and distance < 1.6, "langsamer trotz Shift (%.2f m)" % distance)
	_button(MOUSE_BUTTON_RIGHT, false)
	await _wait(0.3)
	_check(game.camera.fov == 78.0, "Zoom endet beim Loslassen")
	Game.Settings.fov = 95.0
	Game.Settings.invert = true
	await _wait(0.1)
	var tilt := game.pitch
	var pull_back := InputEventMouseMotion.new()
	pull_back.screen_relative = Vector2(0, 40)
	game._unhandled_input(pull_back)
	_check(game.camera.fov == 95.0 and game.pitch > tilt, "Sichtfeld und umgekehrte Maus gelten sofort")
	_check_plane_mouse(pull_back)
	Game.Settings.fov = Game.Settings.FOV
	Game.Settings.invert = false
	game.pitch = tilt
	await _wait(0.1)
	if game.me.cls != 1:
		_finish()
		return

	var yaw := game.yaw
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(150, 0)
	motion.screen_relative = Vector2(150, 0)
	Input.parse_input_event(motion)
	await _wait(0.2)
	_check(game.yaw < yaw - 0.1, "Maus nach rechts dreht nach rechts (%.2f → %.2f)" % [yaw, game.yaw])
	game.yaw = 0.0

	var z: float = game.me.pos.z
	_key(KEY_W, true)
	await _wait(1.0)
	_key(KEY_W, false)
	await _wait(0.3)
	_check(z - float(game.me.pos.z) > 1.5, "W läuft landeinwärts (%.1f m)" % (z - float(game.me.pos.z)))

	var ammo: int = game.me.ammo
	_button(MOUSE_BUTTON_LEFT, true)
	var kicked := 0.0
	until = Time.get_ticks_msec() + 500
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
		kicked = maxf(kicked, game.kick.y)
		if until - Time.get_ticks_msec() < 400:
			_button(MOUSE_BUTTON_LEFT, false)
	_check(int(game.me.ammo) == ammo - 1, "ein Klick, ein Schuss (%d → %d)" % [ammo, game.me.ammo])
	_check(kicked > 0.025, "Rückstoß hebt den Lauf (%.3f)" % kicked)
	await _wait(0.6)
	_check(game.kick.length() < 0.003, "der Lauf kommt zurück (%.4f)" % game.kick.length())

	_button(MOUSE_BUTTON_RIGHT, true)
	await _wait(0.3)
	_check(game.scoped and game.camera.fov < 30.0, "rechte Taste öffnet das Zielfernrohr")
	_button(MOUSE_BUTTON_RIGHT, false)
	await _wait(0.3)
	_check(not game.scoped, "Loslassen schließt es")

	await _tap(KEY_R)
	_check(float(game.me.reload) > 0.0, "R lädt nach")

	await _wait(2.5)
	ammo = game.me.ammo
	var heading: float = game.yaw
	await _tap(KEY_M)
	await _wait(0.2)
	_check(game.overview and game.camera.projection == Camera3D.PROJECTION_ORTHOGONAL, "M öffnet die Karte")
	var nudge := InputEventMouseMotion.new()
	nudge.screen_relative = Vector2(60, 0)
	game._unhandled_input(nudge)
	_button(MOUSE_BUTTON_LEFT, true)
	await _wait(0.3)
	_button(MOUSE_BUTTON_LEFT, false)
	_check(game.yaw == heading and int(game.me.ammo) == ammo, "auf der Karte wird weder gezielt noch geschossen")
	await _tap(KEY_M)
	await _wait(0.2)
	_check(not game.overview and game.camera.projection == Camera3D.PROJECTION_PERSPECTIVE, "M schließt sie wieder")

	# Befund aus dem Review: Feuer halten, Menü öffnen, loslassen, weiterspielen.
	await _wait(3.0)
	_button(MOUSE_BUTTON_LEFT, true)
	await _wait(0.3)
	await _tap(KEY_ESCAPE)
	_check(game.hud.menu_open, "Esc öffnet das Menü")
	_button(MOUSE_BUTTON_LEFT, false)
	game.hud.toggle_menu()
	game.force_captured = true
	await _wait(2.0)
	ammo = game.me.ammo
	await _wait(1.5)
	_check(not game.hud.menu_open and int(game.me.ammo) == ammo, "kein hängendes Dauerfeuer nach dem Menü")

	if await _board_landing_boat():
		# Kurz als Flugzeug ausgeben: dort ist die Maus senkrecht umgekehrt.
		var kind: int = game.my_vehicle().type
		var pull := InputEventMouseMotion.new()
		pull.screen_relative = Vector2(0, 40)
		var turned: Array[float] = []
		for as_type: int in [kind, 3]:
			game.my_vehicle().type = as_type
			game.pitch = 0.0
			game._unhandled_input(pull)
			turned.append(game.pitch)
		game.my_vehicle().type = kind
		game.pitch = 0.0
		_check(turned[0] < 0.0 and turned[1] > 0.0, "Maus zurückziehen hebt nur im Flugzeug die Nase")
		var from: Vector3 = game.my_vehicle().pos
		_key(KEY_S, true)
		await _wait(2.0)
		_key(KEY_S, false)
		var to: Vector3 = game.my_vehicle().pos
		_check(from.distance_to(to) > 3.0, "Tasten steuern das Boot (%.1f m)" % from.distance_to(to))
		await _land_at_beach()

	_finish()


## Unter Last braucht die Antwort des Servers länger als ein Tastendruck.
func _until_seated(seated: bool) -> void:
	var waited := 0.0
	while bool(game.me.in_vehicle) != seated and waited < 3.0:
		await _wait(0.1)
		waited += 0.1


## Läuft mit echten Tasten geradeaus zu einer Stelle.
func _walk_to(x: float, z: float) -> void:
	_key(KEY_W, true)
	var waited := 0.0
	while waited < 10.0:
		var way := Vector2(x - game.me.pos.x, z - game.me.pos.z)
		if way.length() < 0.8:
			break
		game.yaw = atan2(-way.x, -way.y)
		await _wait(0.05)
		waited += 0.05
	_key(KEY_W, false)


func _board_landing_boat() -> bool:
	var boat := -1
	var nearest := INF
	for id: int in game.latest.vehicles:
		var v: Dictionary = game.latest.vehicles[id]
		if v.type == 0 and v.alive and v.pos.distance_to(game.me.pos) < nearest:
			nearest = v.pos.distance_to(game.me.pos)
			boat = id
	_check(boat >= 0, "Landungsboot am Träger verfügbar")
	if boat < 0:
		return false
	var berth: Vector3 = game.latest.vehicles[boat].pos
	_key(KEY_W, true)
	var waited := 0.0
	while game.vehicle_in_reach() != boat and waited < 16.0:  # bis zu 50 m übers Deck
		var to_berth: Vector3 = berth - game.me.pos
		game.yaw = atan2(-to_berth.x, -to_berth.z)
		await _wait(0.1)
		waited += 0.1
	_key(KEY_W, false)
	await _wait(0.3)
	await _tap(KEY_E)
	await _until_seated(true)
	_check(bool(game.me.in_vehicle), "E steigt ein")
	return game.me.in_vehicle


func _land_at_beach() -> bool:
	_key(KEY_W, true)
	var waited := 0.0
	while game.my_vehicle().get("pos", game.me.pos).z > 134.0 and waited < 12.0:
		if not Input.is_physical_key_pressed(KEY_W):  # Verliert das Fenster den Fokus, lässt Godot die Taste los.
			_key(KEY_W, true)
		await _wait(0.1)
		waited += 0.1
	_key(KEY_W, false)
	await _wait(0.4)
	await _tap(KEY_E)
	await _until_seated(false)
	var landed: bool = not game.me.in_vehicle and float(game.me.pos.z) < 152.0
	_check(landed, "E steigt am Ufer aus" if landed else "E steigt am Ufer aus (z %.1f nach %.1f s, LP %d, lebt %s, im Boot %s)" % [game.me.pos.z, waited, game.me.hp, game.me.alive, game.me.in_vehicle])
	return landed


func _finish() -> void:
	print("RESULT %s [eingabe] fehler=%d" % ["pass" if failed == 0 else "FAIL", failed])
	game.disconnect_now()
	get_tree().quit(0 if failed == 0 else 1)
