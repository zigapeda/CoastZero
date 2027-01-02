extends RefCounted
## Zielrechnung des Kapitäns für die Zielkarte: Zielpunkt, Flugbahn und Einschlag beider Türme.
## Gegenstück: aim_cruiser, naval_aim und step_shell in server/src/sim/vehicles.rs; hier nur zur Anzeige.
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.

const SPEED := 110.0
const FALL := 14.0
const LIFT := 0.6
const NEAR := 45.0
const FAR := 500.0
const LOOK_LOW := -0.6
const LOOK_HIGH := 0.3
const TURRETS: Array[float] = [-16.0, 20.2]
const GUN_Y := 1.3
const ARC := 2.6
const PITCH_LOW := -0.05
## Wirkungskreis der Granate (CRUISER_SPLASH)
const SPLASH := 8.0
## Streukreis als Anteil der Entfernung (CRUISER_SPREAD)
const SPREAD := 0.025
## Schrittweite der Abtastung in Metern
const STEP := 3.0
const HIT_SECS := 4.0
## Mörser des Scharfschützen. Gegenstück: server/src/sim/mortar.rs
const MORTAR_NEAR := 20.0
const MORTAR_FAR := 150.0
const MORTAR_LIFT := 1.1
const MORTAR_Y := 1.0
const MORTAR_SAFE := 10.0

## Bogenschuss über die Zielkarte, solange die rechte Maustaste gehalten wird
var lob := false
var target := Vector3.ZERO
## Die Karte gehört gerade zum Mörser, nicht zum Kreuzer.
var mortar := false
## Je Turm: {reach: kommt hin, ready: zeigt darauf, at: Einschlag, spread: Streukreis in Metern, blocked: vorher aufgehalten, secs: Flugzeit}
var guns: Array[Dictionary] = [{}, {}]
## Ziel im gegnerischen HQ: Der Server lässt den Schuss nicht zu.
var closed := false
## Letzte Einschläge: {at, t}
var hits: Array[Dictionary] = []
## Streukreise der Granaten, die noch fliegen: {at, spread, t}
var fired: Array[Dictionary] = []
var _on_foe := false
var _next := 0


static func distance_of(pitch: float) -> float:
	return remap(clampf(pitch, LOOK_LOW, LOOK_HIGH), LOOK_LOW, LOOK_HIGH, NEAR, FAR)


static func pitch_of(distance: float) -> float:
	return remap(clampf(distance, NEAR, FAR), NEAR, FAR, LOOK_LOW, LOOK_HIGH)


## [Richtung, Erhöhung, Geschwindigkeit]
static func naval_aim(from: Vector3, to: Vector3, high: bool, lift := LIFT) -> Array:
	var way := to - from
	var yaw := atan2(-way.x, -way.z)
	var d := maxf(Vector2(way.x, way.z).length(), 0.1)
	if high:
		var rise := maxf(d * tan(lift) - way.y, 1.0)
		return [yaw, lift, minf(sqrt(FALL * d * d / (2.0 * pow(cos(lift), 2.0) * rise)), SPEED)]
	var v2 := SPEED * SPEED
	var root := v2 * v2 - FALL * (FALL * d * d + 2.0 * way.y * v2)
	return [yaw, PI / 4.0 if root < 0.0 else atan((v2 - sqrt(root)) / (FALL * d)), SPEED]


## Schaltet um und liefert die Blickhöhe, bei der das Ziel stehen bleibt.
func switch_lob(on: bool, ship: Vector3, eye: float, pitch: float) -> float:
	lob = on
	var flat := Vector2(target.x - ship.x, target.z - ship.z).length()
	if on:
		return pitch_of(flat)
	return clampf(atan2(target.y - ship.y - eye, flat), LOOK_LOW, LOOK_HIGH) if flat > 1.0 else pitch


## Eigener Schuss: Der Server nennt die Mitte des Streukreises. Der Kreis bleibt stehen, auch wenn das Ziel weiterwandert.
func shot(from: Vector3, at: Vector3) -> void:
	fired.append({"at": at, "spread": Vector2(at.x - from.x, at.z - from.z).length() * SPREAD, "t": 0.0})


## `others`: Fahrzeuge als [AABB, feindlich besetzt]; nur besetzte halten die Granate auf.
## Je Bild: Ziel neu bestimmen, dazu reihum die Bahn eines Turms.
func update(level: LevelData, ship: Vector3, ship_yaw: float, towers: Array, eye: float, yaw: float, pitch: float, delta: float, flying := false, others: Array = []) -> void:
	_age(delta, flying)
	_on_foe = false
	if lob:
		var far := distance_of(pitch)
		target = Vector3(ship.x - sin(yaw) * far, 0, ship.z - cos(yaw) * far)
		target.y = level.top_at(target.x, target.z)
	else:
		var from := ship + Vector3(0, eye, 0)
		var dir := Game.dir_from(yaw, clampf(pitch, LOOK_LOW, LOOK_HIGH))
		target = from + dir * FAR
		var t := 0.0
		while t < FAR:
			t += STEP
			var p := from + dir * t
			if p.y <= level.top_at(p.x, p.z):
				target = _edge(level, from + dir * (t - STEP), p)
				break
		for other: Array in others:
			var hit: Variant = other[0].intersects_segment(from, target)
			if hit != null:
				target = hit
				_on_foe = other[1]
	closed = level.hq_closed(target, SPLASH) or guns.any(func(gun: Dictionary) -> bool: return gun.get("reach", false)) and guns.all(func(gun: Dictionary) -> bool: return not gun.get("reach", false) or level.hq_closed(gun.at, SPLASH))
	_next = (_next + 1) % 8
	if _next % 4 == 0:
		var n := _next / 4
		guns[n] = _track(level, ship + Vector3(0, GUN_Y, TURRETS[n]).rotated(Vector3.UP, ship_yaw), ship_yaw + (0.0 if n == 0 else PI), towers[n])


func _age(delta: float, flying: bool) -> void:
	for ring in fired:
		ring.t = minf(ring.t + delta, 0.5) if flying else ring.t + delta
	fired = fired.filter(func(ring: Dictionary) -> bool: return ring.t < 2.0)
	for hit in hits:
		hit.t += delta
	hits = hits.filter(func(hit: Dictionary) -> bool: return hit.t < HIT_SECS)


static func mortar_distance(pitch: float) -> float:
	return remap(clampf(pitch, LOOK_LOW, LOOK_HIGH), LOOK_LOW, LOOK_HIGH, MORTAR_NEAR, MORTAR_FAR)


## Wie `update` für den Mörser: `feet` ist der Standort des Schützen, ein einziges Rohr, das sofort ausgerichtet ist.
func update_mortar(level: LevelData, feet: Vector3, yaw: float, pitch: float, delta: float, flying: bool) -> void:
	_age(delta, flying)
	_on_foe = false
	var from := feet + Vector3(0, MORTAR_Y, 0)
	target = from + Game.dir_from(yaw, 0.0) * mortar_distance(pitch)
	target.y = level.top_at(target.x, target.z)
	# Die Bahn nur in jedem dritten Bild, sie tastet viele Punkte ab.
	_next = (_next + 1) % 3
	if _next != 0 and guns[0].has("roofed"):
		return
	var aim := naval_aim(from, target, true, MORTAR_LIFT)
	var gun := {"reach": true, "ready": true, "at": target, "spread": 0.0, "blocked": false, "secs": 0.0}
	_fly(level, from, aim, gun)
	# `top_at` kennt keine Hausdächer, deshalb der Blick das Rohr entlang.
	var open := MORTAR_SAFE / cos(MORTAR_LIFT)
	gun["roofed"] = level.shot_reach(from, Game.dir_from(yaw, MORTAR_LIFT), open) < open - 0.1 or Vector2(gun.at.x - from.x, gun.at.z - from.z).length() < MORTAR_SAFE
	guns = [gun, {}]
	closed = level.hq_closed(target, SPLASH) or level.hq_closed(gun.at, SPLASH)


## Genaue Stelle zwischen einem freien und einem verdeckten Punkt
func _edge(level: LevelData, free: Vector3, shut: Vector3) -> Vector3:
	for i in 5:
		var mid := (free + shut) / 2.0
		if mid.y <= level.top_at(mid.x, mid.z):
			shut = mid
		else:
			free = mid
	return shut


func _track(level: LevelData, from: Vector3, rest: float, tower: float) -> Dictionary:
	var aim := naval_aim(from, target, lob)
	var reach: bool = absf(wrapf(aim[0] - rest, -PI, PI)) <= ARC and aim[1] >= PITCH_LOW - 0.05 and aim[1] <= LIFT + 0.05
	var out := {"reach": reach, "ready": reach and absf(wrapf(aim[0] - tower, -PI, PI)) < 0.05 and absf(wrapf(tower - rest, -PI, PI)) <= ARC + 0.001, "at": target, "spread": 0.0, "blocked": false, "secs": 0.0}
	if not reach:
		return out
	aim[1] = clampf(aim[1], PITCH_LOW, LIFT)
	_fly(level, from, aim, out)
	return out


## Verfolgt die Bahn bis zum Einschlag und trägt ihn in `out` ein.
func _fly(level: LevelData, from: Vector3, aim: Array, out: Dictionary) -> void:
	var flat: float = aim[2] * cos(aim[1])
	var far := Vector2(target.x - from.x, target.z - from.z).length()
	out.secs = far / flat
	out.spread = far * SPREAD
	var last := from
	var way := Vector3(-sin(aim[0]), 0, -cos(aim[0]))
	# Bis zum Einschlag, auch hinter dem Ziel: am Himmel vorbei oder wenn das Rohr nicht tief genug kommt.
	var end := far - 4.0 if _on_foe else 900.0
	var along := 1.0 if mortar else 9.0
	while along < end:
		var t := along / flat
		var p := from + way * along + Vector3(0, aim[2] * sin(aim[1]) * t - FALL * t * t / 2.0, 0)
		if p.y <= level.top_at(p.x, p.z):
			out.at = _edge(level, last, p)
			out.blocked = along < far - 4.0 and out.at.distance_to(target) > SPLASH
			var reached := Vector2(out.at.x - from.x, out.at.z - from.z).length()
			out.secs = reached / flat
			out.spread = reached * SPREAD
			break
		last = p
		along += 1.0 if mortar else STEP
