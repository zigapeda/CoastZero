extends RefCounted
## Szenen fürs Rundenende: weitester Treffer, zerstörtes Fahrzeug und entscheidende Eroberung.
## Während der Runde bleiben die Snapshots der letzten Sekunden im Original liegen; wird es spannend,
## behält die Szene ihre eigenen. Beim Zeigen tauscht game.gd nur für die Darstellung den Zustand aus.

enum { SHOT, WRECK, GOAL }

const BEFORE := 105
const AFTER := 60
## So viel früher beginnt die Aufzeichnung: Fahrzeuge stehen nicht in jedem Snapshot.
const LEAD := 30
## Erst steht das Ergebnis eine Weile da.
const PAUSE := 3.0
## Kürzere Treffer sind nichts Besonderes.
const MIN_RANGE := 40.0
## Punkte je zerstörtem Fahrzeug: Panzer, Hubschrauber, Jäger.
const WORTH := {1: 1, 2: 2, 3: 3}
const WRECK_TITLES := {1: "Panzer zerstört", 2: "Hubschrauber abgeschossen", 3: "Flugzeug abgeschossen"}

class Scene:
	var kind := 0
	var score := 0.0
	var tick := 0
	var title := ""
	var line := ""
	## Wer im Bild steht, 0 = niemand
	var actor := 0
	var actor_name := ""
	var vehicle := -1
	var from := Vector3.ZERO
	var at := Vector3.ZERO
	var radius := 0.0
	var team := 0
	var packets: Array = []

var _ring: Array = []
var _best := {}
## Letzter Treffer je Opfer: von wem, wann und ob aus der Waffe
var _struck := {}
var _hits := {}
## Tick, in dem ein Fahrzeug zuletzt von Gegnern besetzt war
var _manned := {}
var _deaths: Array[Dictionary] = []
var _alive := {}
var _wait := 0.0

## Szenen dieser Runde in der Reihenfolge des Zeigens; `index` ist die laufende.
var scenes: Array = []
var index := -1
var tick := 0.0
var window: Array[Dictionary] = []
var _next := 0
var _played := {}


func reset() -> void:
	_ring.clear()
	_best.clear()
	_struck.clear()
	_hits.clear()
	_manned.clear()
	_deaths.clear()
	_alive.clear()
	scenes.clear()
	window.clear()
	index = -1
	_wait = 0.0


func showing() -> bool:
	return index >= 0 and index < scenes.size()


func current() -> Scene:
	return scenes[index]


## Ereignisse kommen einzeln, ausgewertet wird am Ende des Snapshots.
func note(e: Dictionary, game: Game) -> void:
	var now: int = game.latest.tick
	match e.type:
		Game.EV_HIT:
			# Kugeln beginnen beim Schützen, Explosionen dort, wo es knallt.
			var by: Dictionary = game.latest.entities.get(e.b, {})
			_struck[e.a] = {"by": e.b, "tick": now, "gun": not by.is_empty() and e.from.distance_to(by.pos) < 4.0}
		Game.EV_VEHICLE_HIT:
			# Der Treffer, der es zerstört, wirft auch die Besatzung hinaus: Es zählt, wer eben noch darin saß.
			if e.value > 0 and now - int(_manned.get(e.a, -1000)) < 90:
				_hits[e.a] = {"by": e.b, "tick": now}
		Game.EV_DEATH:
			_deaths.append(e)
		Game.EV_CAPTURE:
			_goal(e.a, e.b, game)


func watch(raw: PackedByteArray, game: Game) -> void:
	var s := game.latest
	for scene: Scene in _best.values():
		if s.tick <= scene.tick + AFTER + 6:
			scene.packets.append([s.tick, raw])
	if s.phase != 0:
		_deaths.clear()
		return
	_ring.append([s.tick, raw])
	while _ring[0][0] < s.tick - BEFORE - LEAD:
		_ring.pop_front()
	for e in _deaths:
		_shot(e, game)
	_deaths.clear()
	for id: int in s.vehicles:
		var v: Dictionary = s.vehicles[id]
		if _alive.get(id, false) and not v.alive and WORTH.has(v.type):
			_wreck(id, v, game)
		_alive[id] = v.alive
		if v.alive and v.type != Game.TRANSPORT and game.enemy_vehicle(v):
			_manned[id] = s.tick


func _shot(e: Dictionary, game: Game) -> void:
	var by: Dictionary = game.latest.entities.get(e.b, {})
	var whom: Dictionary = game.latest.entities.get(e.a, {})
	if by.is_empty() or whom.is_empty() or by.bot or by.foe or not whom.foe or by.seated or by.slot > 1:
		return
	# Granaten und Minen zählen nicht.
	var hit: Dictionary = _struck.get(e.a, {})
	if hit.is_empty() or not hit.gun or hit.by != e.b or game.latest.tick - int(hit.tick) > 10:
		return
	var span: float = by.pos.distance_to(whom.pos)
	if span < MIN_RANGE:
		return
	var scene := _offer(SHOT, span, game)
	if scene != null:
		scene.title = "Weitester Treffer"
		scene.line = "%d m" % roundi(span)
		_cast(scene, e.b, game)
		scene.from = by.pos
		scene.at = whom.pos


func _wreck(id: int, v: Dictionary, game: Game) -> void:
	var hit: Dictionary = _hits.get(id, {})
	_hits.erase(id)
	if hit.is_empty() or game.latest.tick - int(hit.tick) > 60:
		return
	var by: Dictionary = game.latest.entities.get(hit.by, {})
	if by.is_empty() or by.bot or by.foe:
		return
	var scene := _offer(WRECK, WORTH[v.type], game)
	if scene != null:
		scene.title = WRECK_TITLES[v.type]
		_cast(scene, hit.by, game)
		scene.vehicle = id
		scene.from = by.pos
		scene.at = v.pos


func _goal(goal: int, team: int, game: Game) -> void:
	# Die letzte zählt; ob sie entschied, zeigt erst das Ergebnis.
	var scene := _offer(GOAL, game.latest.tick, game)
	if scene == null:
		return
	var spot: Dictionary = game.level.objectives[goal]
	scene.title = "Entscheidende Eroberung"
	scene.line = spot.name
	scene.team = team
	scene.radius = spot.radius
	scene.at = Vector3(spot.x, game.level.surface(spot.x, spot.z), spot.z)
	var near := INF
	for id: int in game.latest.entities:
		var e: Dictionary = game.latest.entities[id]
		var away: float = e.pos.distance_to(scene.at)
		if e.foe == (team != 0) and not e.bot and e.alive and away < minf(near, spot.radius * 1.5):
			near = away
			_cast(scene, id, game)


func _cast(scene: Scene, id: int, game: Game) -> void:
	scene.actor = id
	scene.actor_name = game.display_name(id)


## Eine neue Szene, falls sie die bisherige ihrer Art übertrifft.
func _offer(kind: int, score: float, game: Game) -> Scene:
	if _best.has(kind) and _best[kind].score > score:
		return null
	var scene := Scene.new()
	scene.kind = kind
	scene.score = score
	scene.tick = game.latest.tick
	scene.packets = _ring.duplicate()
	_best[kind] = scene
	return scene


## Läuft je Bild. Liefert, ob gerade eine Szene zu zeigen ist.
func advance(delta: float, game: Game) -> bool:
	if game.latest.phase == 0:
		return false
	_wait += delta
	if index < 0:
		if _wait < PAUSE:
			return false
		for kind: int in [SHOT, WRECK, GOAL]:
			var scene: Scene = _best.get(kind)
			# Den Ausschlag gibt nur die Eroberung der Sieger: Phase 1 = wir, 2 = Gegner.
			if scene != null and scene.packets.size() > 30 and (kind != GOAL or game.latest.phase == scene.team + 1):
				scenes.append(scene)
		index = 0
		_open()
	elif showing():
		tick += delta * 30.0
		if tick > current().tick + AFTER:
			skip()
	return showing()


func skip() -> void:
	index += 1
	_open()


func _open() -> void:
	window.clear()
	_played.clear()
	_next = 0
	if showing():
		tick = maxf(current().tick - BEFORE, current().packets[0][0] + 1.0)


## Der nächste noch nicht gelesene Snapshot, sobald er gebraucht wird, sonst leer.
func due() -> Dictionary:
	while _next < current().packets.size() and current().packets[_next][0] <= tick + 6.0:
		_next += 1
		var s := Net.parse(current().packets[_next - 1][1])
		if not s.is_empty():
			return s
	return {}


## Ereignisse, die jetzt zu sehen und zu hören sind.
func due_events() -> Array:
	var out := []
	for s in window:
		if s.tick > tick:
			break
		for e: Dictionary in s.events:
			if not _played.has(e.id):
				_played[e.id] = true
				if s.tick > tick - 6.0 and e.type in [Game.EV_SHOT, Game.EV_EXPLOSION]:
					out.append(e)
	return out


## Stellt die Kamera auf die laufende Szene.
func aim(camera: Camera3D, game: Game) -> void:
	var scene := current()
	var t := (tick - scene.tick) / 30.0
	var to := scene.at
	var from: Vector3
	camera.fov = 60.0
	match scene.kind:
		SHOT:
			var flat := Vector3(scene.at.x - scene.from.x, 0, scene.at.z - scene.from.z).normalized()
			var side := flat.cross(Vector3.UP)
			if t < -0.2:
				# Über die Schulter des Schützen
				var body := game.soldier_position(scene.actor)
				if body == Vector3.INF:
					body = scene.from
				var head := body + Vector3(0, 1.7, 0)
				to = body.lerp(scene.at, 0.5) + Vector3(0, 1.2, 0)
				if game.latest.entities.get(scene.actor, {}).get("seated", false):  # Sitzt er noch im Fahrzeug, muss das mit aufs Bild.
					from = game._clear_spot(head, head - flat * 11.0 + side * 4.0 + Vector3(0, 3.5, 0))
				else:
					from = game._clear_spot(head, head - flat * 3.2 + side * 1.1 + Vector3(0, 0.5, 0))
			else:
				# Schnitt zum Getroffenen, Blick zurück zum Schützen
				var chest := scene.at + Vector3(0, 1.0, 0)
				to = chest
				from = game._clear_spot(chest, chest + flat * 5.0 + side * (2.5 + t * 0.5) + Vector3(0, 1.4, 0))
		WRECK:
			var body := game.vehicle_position(scene.vehicle)
			if body != Vector3.INF and body.distance_to(scene.at) < 400.0:
				to = body
			var away := scene.from - to
			away.y = 0.0
			away = away.normalized() if away.length() > 1.0 else Vector3.BACK
			to += Vector3(0, 1.0, 0)
			from = game._clear_spot(to, to + away.rotated(Vector3.UP, 0.5 + t * 0.08) * 17.0 + Vector3(0, 6.0, 0))
		_:
			var turn := t * 0.12
			var wide := clampf(scene.radius * 1.5, 14.0, 30.0)
			to = scene.at + Vector3(0, 1.5, 0)
			from = to + Vector3(sin(turn) * wide, wide * 0.55, cos(turn) * wide)
	from.y = maxf(from.y, maxf(game.level.height(from.x, from.z), game.level.water(from.x, from.z)) + 0.8)
	if from.distance_to(to) > 0.1:
		camera.look_at_from_position(from, to)
