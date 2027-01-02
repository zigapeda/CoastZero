extends Node
## Aufnahmen aus res://sounds (tools/soundmodell) abspielen; kurze Signaltöne entstehen im Code.
## Eigene Aktionen bleiben mittig, fremde Schüsse und Explosionen liegen im Raum.

const Settings = preload("res://scripts/settings.gd")
const Underfoot = preload("res://scripts/underfoot.gd")
const RATE := 22050
const SOUNDS := [
	"step1", "step2", "step3", "step4", "splash1", "splash2", "hurt", "ammo", "reload",
	"rifle", "sniper", "smg", "carbine", "pistol", "mg", "cannon", "naval", "flak", "flakburst",
	"blast1", "blast2", "wreck", "launch", "throw", "place", "smoke", "zap", "tree", "wall", "collapse", "plunge", "glass",
	"rifle_quiet", "pistol_quiet", "reload_pistol", "charge",
]
## Untergrund aus underfoot.gd -> Name der Aufnahmen und ihre Anzahl
const SURFACES := {
	"sand": ["step", 4], "grass": ["grass", 3], "dirt": ["dirt", 3], "concrete": ["concrete", 3], "gravel": ["gravel", 3],
	"metal": ["metal", 3], "wood": ["wood", 3], "snow": ["snow", 3], "puddle": ["puddle", 3], "wade": ["splash", 2], "swim": ["swim", 3],
}
## Im Wasser gibt es keine eigene Landung, sondern nur den Schritt oder den Sprung hinein.
const NO_LANDING := ["splash", "swim"]
## Weg je Schritt und je Schwimmzug in Metern
const STEP := 1.65
const STROKE := 2.4
const LOOPS := ["weld", "tank", "boat", "heli", "plane"]
const GUNS := ["rifle", "sniper", "smg", "carbine"]
## Klang je Waffe der Klasse (Kit.MODEL), damit man sie am Schuss erkennt
const GUN_PITCH := [[1.0, 1.14, 0.87, 1.06], [1.0, 1.08, 1.0, 1.15], [1.0, 0.85, 1.0, 1.13], [1.0, 1.14, 1.0, 0.9]]
## Tonhöhe des gedämpften Schusses je Waffe, damit sie sich unterscheiden
const QUIET_PITCH := {"rifle": 1.0, "sniper": 0.88, "smg": 1.12, "carbine": 1.05, "pistol": 1.0}
## So weit hört man einen Schuss mit Schalldämpfer.
const QUIET_REACH := 35.0
## Je Fahrzeugtyp: Schleife, Tempo für die volle Drehzahl, Tonhöhe im Stand und bei vollem Tempo.
const ENGINES := {0: ["boat", 9.0, 0.75, 1.1], 1: ["tank", 9.0, 0.7, 1.15], 2: ["heli", 25.0, 0.92, 1.08], 3: ["plane", 50.0, 0.85, 1.1], 9: ["plane", 30.0, 0.6, 0.72]}
const VOICES := 32
var _clips := {}
var _loops := {}
var _next := 0
var _rng := RandomNumberGenerator.new()
var _last := Vector3.INF
## Kreuzer unter den Füßen (-1 = keiner) und die Stelle darauf bei `_last`
var _ship := -1
var _spot := Vector2.ZERO
var _stride := 0.0
var _take := 0
var _airborne := false
var _grabbing := false
var _grab_left := 0.0
## Eigenes Flugzeug und seine Bomben beim letzten Mal
var _bomber := -1
var _bombs := 0
var _grab_voice: AudioStreamPlayer
var _reloading := false
var _charging := false
const GLASS_REACH := 20.0   # Meter, bis zu denen man eine Scheibe klirren hört
var _voices: Array[AudioStreamPlayer3D] = []


func _ready() -> void:
	Settings.apply_volume()  # legt die Tonspur an
	_rng.seed = 4267
	var keys := SOUNDS + LOOPS
	for set: Array in SURFACES.values():
		if not set[0] in NO_LANDING:
			keys.append("land_" + set[0])
		for i: int in set[1]:
			if not "%s%d" % [set[0], i + 1] in keys:
				keys.append("%s%d" % [set[0], i + 1])
	for key: String in keys:
		var clip: AudioStreamWAV = load("res://sounds/%s.wav" % key)
		if key in LOOPS:
			clip.loop_mode = AudioStreamWAV.LOOP_FORWARD
			clip.loop_end = roundi(clip.get_length() * clip.mix_rate)
		_clips[key] = clip
	# Hüllkurven aus einzelnen Impulsen: Beginn, Abklingzeit, Pegel,
	# Endfrequenz, Frequenzabfall, Rauschanteil und Tiefpassfaktor.
	_make("bolt", [
		[0.0, 0.026, 0.7, 1260, 200, 0.71, 0.9],
		[0.035, 0.025, 0.8, 463, 83, 0.7, 0.68],
	])
	_make("hit", [[0.0, 0.025, 0.74, 1750, 320, 0.45, 0.95]])
	_make("heal", [
		[0.0, 0.09, 0.48, 523, 0, 0.0, 0.0],
		[0.09, 0.11, 0.48, 784, 0, 0.0, 0.0],
	])
	_make("ping", [
		[0.0, 0.05, 0.5, 880, 0, 0.0, 0.0],
		[0.11, 0.09, 0.5, 1175, 0, 0.0, 0.0],
	])


## Neue Marke oder Ruf nach einem Sanitäter
func ping(urgent := false) -> void:
	_local("ping", -13, 0.8 if urgent else 1.0)


func _make(key: String, layers: Array) -> void:
	var samples := PackedFloat32Array()
	for layer: Array in layers:
		var start := int(layer[0] * RATE)
		var decay: float = layer[1]
		var count := int(decay * 5.0 * RATE)
		samples.resize(maxi(samples.size(), start + count))
		var low := 0.0
		var phase := 0.0
		for i in count:
			var t := float(i) / RATE
			var env := exp(-t / decay)
			phase += TAU * (layer[3] + layer[4] * env * env) / RATE
			low = lerpf(low, _rng.randf_range(-1, 1), layer[6])
			var wave := lerpf(sin(phase), low, layer[5])
			samples[start + i] += wave * layer[2] * env * minf(1.0, t * 1700)
	var pcm := PackedByteArray()
	pcm.resize(samples.size() * 2)
	for i in samples.size():
		pcm.encode_s16(i * 2, int(clampf(samples[i], -1, 1) * 32767))
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate = RATE
	clip.data = pcm
	_clips[key] = clip


func _local(key: String, db: float, pitch := 1.0) -> AudioStreamPlayer:
	var voice := AudioStreamPlayer.new()
	voice.bus = Settings.BUS
	voice.stream = _clips[key]
	voice.volume_db = db
	voice.pitch_scale = pitch
	add_child(voice)
	voice.finished.connect(voice.queue_free)
	voice.play()
	return voice


func _speaker() -> AudioStreamPlayer3D:
	var voice := AudioStreamPlayer3D.new()
	voice.bus = Settings.BUS
	voice.unit_size = 12.0
	voice.max_distance = 200.0
	voice.max_db = -6.0
	add_child(voice)
	return voice


func _world(key: String, at: Vector3, db := -12.0, pitch := 1.0, unit := 12.0, reach := 200.0) -> void:
	# Begrenzte Anzahl gleichzeitiger Quellen auch bei vielen Bots; sind alle belegt, weicht die älteste.
	var voice: AudioStreamPlayer3D
	for source in _voices:
		if not source.playing:
			voice = source
			break
	if voice == null and _voices.size() < VOICES:
		voice = _speaker()
		_voices.append(voice)
	elif voice == null:
		voice = _voices[_next]
		_next = (_next + 1) % VOICES
	voice.global_position = at
	voice.stream = _clips[key]
	voice.pitch_scale = pitch
	voice.volume_db = db
	voice.unit_size = unit
	voice.max_distance = reach
	voice.play()


## Dauerton starten oder nachführen. Ohne weiteren Aufruf blendet er nach `hold` Sekunden aus.
func _loop(id: String, key: String, at: Vector3, db: float, pitch: float, hold: float) -> void:
	if not _loops.has(id):
		var voice := _speaker()
		voice.stream = _clips[key]
		voice.volume_db = -40.0
		voice.global_position = at
		voice.play(_rng.randf() * _clips[key].get_length())
		_loops[id] = {"voice": voice}
	var rec: Dictionary = _loops[id]
	rec.voice.global_position = at
	rec.pitch = pitch
	rec.db = db
	rec.hold = hold


func update_loops(delta: float) -> void:
	for id: String in _loops.keys():
		var rec: Dictionary = _loops[id]
		var voice: AudioStreamPlayer3D = rec.voice
		rec.hold -= delta
		var ended: bool = rec.hold <= 0.0
		voice.volume_db = move_toward(voice.volume_db, -40.0 if ended else rec.db, delta * 80.0)
		voice.pitch_scale = lerpf(voice.pitch_scale, rec.pitch, minf(1.0, delta * 3.0))
		if ended and voice.volume_db <= -40.0:
			voice.queue_free()
			_loops.erase(id)


## Motor eines besetzten Fahrzeugs; `speed` in Metern je Sekunde.
func engine(id: int, type: int, at: Vector3, speed: float, mine: bool) -> void:
	var e: Array = ENGINES[type]
	var load_level := clampf(speed / e[1], 0.0, 1.0)
	var db := lerpf(-15.0, -9.0, load_level) - (5.0 if mine else 0.0)
	_loop("engine%d" % id, e[0], at, db, lerpf(e[2], e[3], load_level), 0.25)


func tree_falls(at: Vector3) -> void:
	_world("tree", at, -5.0, _rng.randf_range(0.92, 1.08))


func house_falls(at: Vector3) -> void:
	_world("collapse", at, 2.0, _rng.randf_range(0.94, 1.05))


func wall_breaks(at: Vector3) -> void:
	_world("wall", at, -4.0, _rng.randf_range(0.92, 1.08))


## Ein Gerät ist neu in der Welt: geworfen, abgefeuert, aufgestellt oder als Rauchwolke.
func on_device(type: int, at: Vector3) -> void:
	match type:
		0, 1, Game.DEV_BOMB:
			_world("throw", at, -14.0)
		Game.DEV_CLOUD:
			_world("smoke", at, -10.0)
		Game.DEV_ROCKET:
			_world("launch", at, -7.0)
		Game.DEV_FLARE:
			_world("launch", at, -15.0)
		8, 9, 10, 11, Game.DEV_SHELL, Game.DEV_MORTAR:  # Waffe am Boden: kein eigenes Geräusch; Schiffsgranate: knallt schon beim Abschuss
			pass
		_:
			_world("place", at, -12.0)


## Das eigene MG ist überhitzt.
func hiss() -> void:
	_local("smoke", -12, 1.5)


func on_event(e: Dictionary, game: Game) -> void:
	match e.type:
		Game.EV_SHOT:
			var shooter: Dictionary = game.latest.entities.get(e.a, {})
			var mine: bool = e.a == game.my_id
			var key: String = GUNS[clampi(shooter.get("cls", 0), 0, 3)]
			if e.b == 1:
				key = "cannon"
			elif e.b == 3:
				key = "naval"
			elif e.b == Game.SHOT_MORTAR:
				key = "mortar"
			elif e.b == 2:
				key = "flak"
				_world("flakburst", e.to, -7.0, _rng.randf_range(0.88, 1.12))
			elif shooter.get("seated", false) and shooter.seat == Game.gunner_seat(game.latest.vehicles.get(shooter.vehicle, {}).get("type", 0)):
				key = "mg"
			elif shooter.get("slot", 0) == 1:
				key = "pistol"
			var pitch := _rng.randf_range(0.96, 1.04)
			if key in GUNS:
				var kit: int = game.me.get("kit", 0) if mine else game.roster.get(e.a, {}).get("kit", 0)
				pitch *= GUN_PITCH[GUNS.find(key)][Game.Kit.number(kit, Game.Kit.MODEL)]
			if key == "mortar":  # dumpfer Abschuss aus dem Rohr
				_world("launch", e.from, -6.0, pitch * 0.6)
			elif e.b == Game.SHOT_QUIET:  # Schalldämpfer: nur in der Nähe zu hören
				pitch *= QUIET_PITCH.get(key, 1.0)
				key = "pistol_quiet" if key == "pistol" else "rifle_quiet"
				if mine:
					_local(key, -21, pitch)
				elif game.camera.position.distance_to(e.from) < QUIET_REACH:
					_world(key, e.from, -23.0, pitch)
			elif mine:
				_local(key, {"cannon": 0, "naval": -5, "sniper": -5}.get(key, -10), pitch)
			else:
				_world(key, e.from, {"cannon": 0.0, "naval": -3.0, "flak": -8.0, "sniper": -6.0}.get(key, -11.0), pitch)
		Game.EV_EXPLOSION:
			# Ohne Verursacher ist es ein zerstörtes Fahrzeug (destroy_vehicle im Server).
			if e.a == 0:
				_world("wreck", e.to, -1.0, _rng.randf_range(0.94, 1.04))
			else:
				_world("blast%d" % _rng.randi_range(1, 2), e.to, -5.0, _rng.randf_range(0.9, 1.08))
		Game.EV_HIT:
			if e.a == game.my_id:
				_local("hurt", -9, _rng.randf_range(0.94, 1.06))
			elif e.b == game.my_id:
				_local("hit", -11 if e.head else -15, 1.45 if e.head else 1.0)
		Game.EV_VEHICLE_HIT:
			if e.b == game.my_id:
				_local("hit", -15 if e.value > 0 else -20, 0.8 if e.value > 0 else 0.55)
		Game.EV_REPAIR:
			_loop("weld%d" % e.a, "weld", e.from, -12.0, 1.0, 0.4)
		Game.EV_HEAL:
			_world("heal", e.from, -14.0)
		Game.EV_LOCKER:
			if e.b == 1:
				_world("heal", e.from, -14.0)
			elif e.a != game.my_id:  # den eigenen Griff spielt _grab schon während des Auffüllens
				_world("ammo", e.from, -9.0, _rng.randf_range(0.97, 1.03))
		Game.EV_REVIVE:
			_world("zap", e.from, -9.0)
		Game.EV_CAPTURE:
			_local("heal", -12, 0.6 if e.b == 1 else 1.33)


## Zersprungene Scheiben: nur aus der Nähe zu hören, bei einer Explosion klirren höchstens die drei nächsten.
func glass(places: PackedVector3Array) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var ear := camera.global_position
	var near := Array(places).filter(func(at: Vector3) -> bool: return at.distance_to(ear) < GLASS_REACH)
	near.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.distance_squared_to(ear) < b.distance_squared_to(ear))
	for at: Vector3 in near.slice(0, 3):
		_world("glass", at, -8.0, _rng.randf_range(0.9, 1.12), 4.0, GLASS_REACH)


## Der Defibrillator lädt am Ende des Wiederbelebens auf, damit der Stoß (`zap`) auf das Aufstehen fällt.
func _charge(me: Dictionary) -> void:
	var ready: bool = me.work in [Game.WORK_REVIVE, Game.WORK_BEING_REVIVED] and me.work_left <= _clips["charge"].get_length()
	if ready and not _charging:
		_local("charge", -12)
	_charging = ready


## Kramen im Munitionsschrank, solange das Auffüllen läuft; bricht es ab, verstummt auch der Griff.
## Beim Nachladen ruht das Auffüllen (work.rs). Springt die Restzeit zurück, ist es ein neuer Vorgang (Wiederholung).
func _grab(me: Dictionary) -> void:
	var busy: bool = me.work == Game.WORK_AMMO and me.reload <= 0
	var fresh: bool = busy and (not _grabbing or me.work_left > _grab_left + 0.3)
	if _grabbing and (fresh or not busy) and is_instance_valid(_grab_voice):
		var fade := _grab_voice.create_tween()
		fade.tween_property(_grab_voice, "volume_db", -50.0, 0.12)
		fade.tween_callback(_grab_voice.queue_free)
	if fresh:
		_grab_voice = _local("ammo", -9)
	_grabbing = busy
	_grab_left = me.work_left


## Auf dem eigenen Träger oder Flugplatz kommt eine Bombe nach der anderen ans eigene Flugzeug.
func _load_bombs(game: Game) -> void:
	var me := game.me
	var plane: int = me.vehicle if me.alive and me.in_vehicle and me.seat == 0 and game.my_vehicle().get("type", -1) == 3 else -1
	if plane >= 0 and plane == _bomber and me.bombs > _bombs:
		_local("ammo", -9)
	_bomber = plane
	_bombs = me.bombs


func update_player(game: Game) -> void:
	var me := game.me
	_charge(me)
	_grab(me)
	_load_bombs(game)
	if not me.alive or me.in_vehicle or not game.playing():
		_last = Vector3.INF
		_reloading = false
		return
	if _reloading != (me.reload > 0):
		_reloading = me.reload > 0
		if _reloading:
			# Die Aufnahme an die Nachladezeit der Waffe anpassen.
			var key := "reload_pistol" if game.slot == 1 else "reload"
			_local(key, -10, clampf(_clips[key].get_length() / me.reload, 0.6, 1.5))
		else:
			_local("bolt", -15, 1.05)
	var pos: Vector3 = me.pos
	var air := pos.y > game.level.floor_at(pos.x, pos.z, pos.y) + 0.04
	# Auf dem Kreuzer zählt nur der Weg über das Deck, nicht die Fahrt des Schiffs.
	var ship: int = game.level.deck_under(Vector2(pos.x, pos.z), pos.y).get("cruiser", -1)
	var hull: Dictionary = game.latest.vehicles.get(ship, {})
	var spot := Vector2(pos.x, pos.z) if hull.is_empty() else aboard(pos, hull.pos, hull.yaw)
	if ship != _ship:
		_ship = ship
		_spot = spot
	if _last.distance_to(pos) > 3.0:
		_stride = 0.0
	elif air != _airborne:
		_stride = 0.0
		if air:
			_step(game, pos, -18)
		else:
			var ground: String = SURFACES["swim" if game.swimming() else Underfoot.at(game, pos)][0]
			if ground == "splash":
				_step(game, pos, -12)
			else:
				_local("plunge" if ground == "swim" else "land_" + ground, -12, _rng.randf_range(0.95, 1.05))
	elif not air:
		_stride += spot.distance_to(_spot)
		var reach := STROKE if game.swimming() else STEP
		if _stride >= reach:
			_stride = fmod(_stride, reach)
			_step(game, pos, -17)
	_last = pos
	_spot = spot
	_airborne = air


## Stelle auf einem Schiff, die gleich bleibt, solange es nur fährt oder dreht.
static func aboard(pos: Vector3, ship: Vector3, heading: float) -> Vector2:
	return Vector2(pos.x - ship.x, pos.z - ship.z).rotated(heading)


func _step(game: Game, pos: Vector3, db: float) -> void:
	var set: Array = SURFACES["swim" if game.swimming() else Underfoot.at(game, pos)]
	# Nie zweimal dieselbe Aufnahme nacheinander
	_take = (_take + _rng.randi_range(1, set[1] - 1)) % int(set[1])
	_local("%s%d" % [set[0], _take + 1], db, _rng.randf_range(0.93, 1.08))
