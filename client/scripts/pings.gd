extends RefCounted
## Zielmarken: rundes Auswahlmenü (Taste halten), Marken in der Welt und das Anvisieren einer Marke im Kreuzer.
## Wer eine Marke sieht, entscheidet der Server (server/src/sim/pings.rs).
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.

const Bindings := preload("res://scripts/bindings.gd")
const AIR := 1
const TANK := 2
const CRUISER := 3
const AMMO := 4
const HEAL := 5
## Feld im Menü des Kapitäns: angeforderten Einschlagpunkt anvisieren
const AIM := 0
## Rufe für einen selbst: So weit weg hört sie ein Bot, wie im Server.
const CALL_RANGE := 60.0
## Art -> Titel, Symbol, Farbe, Fahrzeugarten, wer sie liest; bei Rufen die Klasse, die hilft
const KINDS := {
	AIR: {"title": "Luftunterstützung", "icon": "plane", "color": Color(0.5, 0.82, 1.0), "types": [2, 3], "crew": ["Pilot", "Piloten"]},
	TANK: {"title": "Panzerunterstützung", "icon": "tank", "color": Color(1.0, 0.72, 0.3), "types": [1], "crew": ["Panzerfahrer", "Panzerfahrer"]},
	CRUISER: {"title": "Schiffsartillerie", "icon": "target", "color": Color(1.0, 0.45, 0.4), "types": [8], "crew": ["Kapitän", "Kapitäne"]},
	AMMO: {"title": "Brauche Munition", "icon": "ammo", "color": Color(0.95, 0.85, 0.45), "cls": 0, "comes": "bringt Munition"},
	HEAL: {"title": "Brauche Heilung", "icon": "cross", "color": Color(0.5, 1.0, 0.6), "cls": 2, "comes": "kommt zu dir"},
}
const REACH := 600.0
## Innerer und äußerer Rand des Menüs und die Mausstrecke, ab der ein Feld gilt
const INNER := 52.0
const OUTER := 184.0
const DEAD := 34.0

var open := false
## Stelle, auf die man beim Öffnen gezielt hat; INF, wenn dort nur Himmel ist
var spot := Vector3.INF
var pointer := Vector2.ZERO
## Felder im Uhrzeigersinn ab oben: {kind, title, icon, color, note, usable}
var entries: Array[Dictionary] = []
## Marke, auf die der Kapitän die Geschütze hält, sonst 0
var locked := 0
var _known := {}
## Ruf, auf den noch niemand reagiert hat, und seit wann
var _asked := 0
var _asked_at := 0


func begin(game: Game) -> void:
	open = true
	pointer = Vector2.ZERO
	spot = _aimed(game)
	entries = []
	for kind: int in [AIR, TANK, CRUISER]:
		var k: Dictionary = KINDS[kind]
		var on_map: bool = game.latest.vehicles.values().any(func(v: Dictionary) -> bool: return v.type in k.types)
		var crew := readers(game, kind)
		var note := "gibt es hier nicht" if not on_map else "keiner im Einsatz" if crew == 0 else "%d %s" % [crew, k.crew[mini(crew, 2) - 1]]
		entries.append({"kind": kind, "title": k.title, "icon": k.icon, "color": k.color, "note": note if spot != Vector3.INF or not on_map else "kein Boden im Visier", "usable": on_map and spot != Vector3.INF})
	for kind: int in [AMMO, HEAL]:
		var k: Dictionary = KINDS[kind]
		var near := helper_distance(game, kind)
		var why := "nur zu Fuß" if game.me.in_vehicle else "volle Gesundheit" if kind == HEAL and game.me.hp >= 100 else "niemand in der Nähe" if near == INF else ""
		entries.append({"kind": kind, "title": k.title, "icon": k.icon, "color": k.color, "note": why if why != "" else "%s, %.0f m" % [Game.CLASS_NAMES[k.cls], near], "usable": why == ""})
	if game.captain():
		var calls := wanted(game).size()
		entries.append({"kind": AIM, "title": "Marke anvisieren", "icon": "boat", "color": Color(1.0, 0.88, 0.45), "note": "%d angefordert" % calls if calls > 0 else "keine angefordert", "usable": calls > 0})


func move(by: Vector2) -> void:
	pointer = (pointer + by).limit_length(OUTER)


## Gewähltes Feld, -1 für keins.
func chosen() -> int:
	if pointer.length() < DEAD:
		return -1
	var step := TAU / entries.size()
	return int(fposmod(pointer.angle() + PI / 2.0 + step / 2.0, TAU) / step) % entries.size()


## Schließt das Menü und führt die Wahl aus.
func finish(game: Game) -> void:
	open = false
	var n := chosen()
	if n < 0 or not entries[n].usable:
		return
	if entries[n].kind == AIM:
		aim(game)
		return
	game.ping_kind = entries[n].kind
	if entries[n].kind >= AMMO:
		_asked = entries[n].kind
		_asked_at = Time.get_ticks_msec()
	game.ping_at = spot if entries[n].kind < AMMO else game.predicted_position()
	game.press("ping")


## Menschen des eigenen Teams, die eine solche Marke gerade sehen.
static func readers(game: Game, kind: int) -> int:
	var n := 0
	for id: int in game.latest.entities:
		var e: Dictionary = game.latest.entities[id]
		if id != game.my_id and not e.foe and not e.bot and e.alive and e.seated and e.seat == 0 and game.latest.vehicles.get(e.vehicle, {}).get("type", -1) in KINDS[kind].types:
			n += 1
	return n


## Entfernung zum nächsten Verbündeten zu Fuß, dessen Klasse bei diesem Ruf hilft; INF, wenn keiner in Hörweite ist.
static func helper_distance(game: Game, kind: int) -> float:
	var best := INF
	for id: int in game.latest.entities:
		var e: Dictionary = game.latest.entities[id]
		if id != game.my_id and not e.foe and e.alive and not e.seated and e.cls == KINDS[kind].cls:
			best = minf(best, e.pos.distance_to(game.predicted_position()))
	return best if best < CALL_RANGE else INF


## Marken für die Schiffsartillerie, die der Mitte des Blicks nächste zuerst.
static func wanted(game: Game) -> Array:
	var ship: Vector3 = game.my_vehicle().get("pos", Vector3.ZERO)
	var off := func(p: Dictionary) -> float: return absf(wrapf(atan2(ship.x - p.pos.x, ship.z - p.pos.z) - game.yaw, -PI, PI))
	var out: Array = game.latest.pings.filter(func(p: Dictionary) -> bool: return p.kind == CRUISER)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return off.call(a) < off.call(b))
	return out


## Richtet die Geschütze auf eine Marke aus; noch einmal gewählt, kommt die nächste.
func aim(game: Game) -> void:
	var calls := wanted(game).map(func(p: Dictionary) -> int: return p.id)
	calls.sort_custom(func(a: int, b: int) -> bool: return a != locked and b == locked)
	locked = calls[0] if not calls.is_empty() else 0


## Die anvisierte Marke, leer, wenn sie weg ist oder niemand mehr am Steuer sitzt.
func target(game: Game) -> Dictionary:
	if locked == 0 or not game.captain():
		locked = 0
		return {}
	for p: Dictionary in game.latest.pings:
		if p.id == locked and p.kind == CRUISER:
			return p
	locked = 0
	return {}


## Neue Marken anderer melden.
func note(game: Game) -> void:
	var now := {}
	for p: Dictionary in game.latest.pings:
		now[p.id] = true
		if not _known.has(p.id) and game.replay == null and (p.owner != game.my_id or p.kind >= AMMO):
			if p.owner != game.my_id:
				game._notice(KINDS[p.kind].icon, "%s: %s" % [game.display_name(p.owner), KINDS[p.kind].title])
			else:
				game._notice(KINDS[p.kind].icon, "%s %s" % [Game.CLASS_NAMES[KINDS[p.kind].cls], KINDS[p.kind].comes])
				_asked = 0
			game.sound.ping()
	_known = now
	if _asked != 0 and Time.get_ticks_msec() - _asked_at > 2500:
		game._notice(KINDS[_asked].icon, "Kein Schütze kommt – keiner frei oder deine Munition ist voll" if _asked == AMMO else "Gerade kann kein %s kommen" % Game.CLASS_NAMES[KINDS[_asked].cls])
		_asked = 0


## Erste Stelle im Blick: Fahrzeug, Wand, Boden oder Wasser.
static func _aimed(game: Game) -> Vector3:
	if game.captain():
		return game.naval.target
	var level := game.level
	var ray := game.aim_ray()
	var from: Vector3 = ray[0]
	var dir: Vector3 = ray[1]
	var end := REACH
	for id: int in game.latest.vehicles:
		var v: Dictionary = game.latest.vehicles[id]
		if v.alive and not (game.me.in_vehicle and id == game.me.vehicle):
			var half: float = Game.VEHICLE_RADIUS[v.type]
			var hit: Variant = AABB(v.pos - Vector3(half, 0.5, half), Vector3(half * 2.0, Game.VEHICLE_HEIGHT[v.type] + 1.0, half * 2.0)).intersects_segment(from, from + dir * end)
			if hit != null:
				end = from.distance_to(hit)
	var free := end
	if not level.line_of_sight(from, from + dir * end):
		free = 0.0
		for i in 12:
			var mid := (free + end) / 2.0
			if level.line_of_sight(from, from + dir * mid):
				free = mid
			else:
				end = mid
	var along := 0.0
	while along < free:
		var p := from + dir * along
		var sea := level.water(p.x, p.z)
		if p.y < sea:
			return Vector3(p.x, sea, p.z)
		along += 1.0
	var at := from + dir * free
	if free >= REACH or at.x < level.xmin or at.x > level.xmax or at.z < level.zmin or at.z > level.zmax:
		return Vector3.INF
	return at


## Das runde Menü, mittig auf dem Schirm.
func draw(c: Control, hud: Hud, mid: Vector2) -> void:
	var pick := chosen()
	var step := TAU / entries.size()
	for n in entries.size():
		var e: Dictionary = entries[n]
		var from := -PI / 2.0 + (n - 0.5) * step + 0.025
		var to := from + step - 0.05
		var hot: bool = n == pick and e.usable
		var ring := PackedVector2Array()
		for i in 25:
			ring.append(mid + Vector2.from_angle(lerpf(from, to, i / 24.0)) * (OUTER + (8.0 if hot else 0.0)))
		for i in range(24, -1, -1):
			ring.append(mid + Vector2.from_angle(lerpf(from, to, i / 24.0)) * INNER)
		c.draw_colored_polygon(ring, Color(e.color.darkened(0.45), 0.88) if hot else Color(0.05, 0.07, 0.09, 0.74))
		ring.append(ring[0])
		c.draw_polyline(ring, e.color if hot else Color(1, 1, 1, 0.22), 2.0 if hot else 1.0, true)
		var at := mid + Vector2.from_angle((from + to) / 2.0) * (INNER + OUTER) / 2.0
		var tone := Color.WHITE if e.usable else Color(1, 1, 1, 0.35)
		hud.Icons.draw(c, e.icon, at - Vector2(0, 20), 20.0, e.color if e.usable else tone)
		hud._text(c, at + Vector2(0, 12), e.title, 14, tone, HORIZONTAL_ALIGNMENT_CENTER, true)
		hud._text(c, at + Vector2(0, 30), e.note, 13, Color(tone, 0.8 * tone.a), HORIZONTAL_ALIGNMENT_CENTER)
	c.draw_circle(mid, INNER - 5.0, Color(0.05, 0.07, 0.09, 0.8))
	c.draw_circle(mid + pointer.limit_length(INNER - 12.0), 5.0, Color(1.0, 0.9, 0.4))
	hud._text(c, mid + Vector2(0, OUTER + 34.0), "Maus bewegen und loslassen · %s bricht ab" % Bindings.label("aim"), 15, Color(1, 1, 1, 0.85), HORIZONTAL_ALIGNMENT_CENTER)
