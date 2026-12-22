extends Node
## Kurze Mono-Samples einmal synthetisieren, im Spiel nur noch abspielen.
## Eigene Aktionen bleiben mittig, fremde Schüsse und Explosionen liegen im Raum.

const RATE := 22050
var _clips := {}
var _rng := RandomNumberGenerator.new()
var _last := Vector3.INF
var _stride := 0.0
var _airborne := false
var _reloading := false
var _voices: Array[AudioStreamPlayer3D] = []


func _ready() -> void:
	_rng.seed = 4267
	# Hüllkurven aus einzelnen Impulsen: Beginn, Abklingzeit, Pegel,
	# Endfrequenz, Frequenzabfall, Rauschanteil und Tiefpassfaktor.
	_make("shot", [
		[0.0, 0.014, 0.7, 900, 600, 0.9, 0.95],
		[0.0, 0.055, 0.65, 87, 190, 0.4, 0.25],
		[0.064, 0.095, 0.34, 120, 0, 1.0, 0.18],
		[0.12, 0.022, 0.14, 1340, 150, 0.83, 0.8],
	])
	_make("blast", [
		[0.0, 0.036, 0.88, 125, 270, 0.8, 0.72],
		[0.008, 0.17, 0.68, 46, 70, 0.45, 0.13],
		[0.045, 0.32, 1.5, 0, 0, 1.0, 0.047],
	])
	_make("step", [
		[0.0, 0.034, 0.68, 76, 80, 0.45, 0.2],
		[0.02, 0.04, 0.54, 0, 0, 1.0, 0.6],
	])
	_make("bolt", [
		[0.0, 0.026, 0.7, 1260, 200, 0.71, 0.9],
		[0.035, 0.025, 0.8, 463, 83, 0.7, 0.68],
	])
	_make("hit", [[0.0, 0.025, 0.74, 1750, 320, 0.45, 0.95]])
	_make("heal", [
		[0.0, 0.09, 0.48, 523, 0, 0.0, 0.0],
		[0.09, 0.11, 0.48, 784, 0, 0.0, 0.0],
	])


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


func _local(key: String, db: float, pitch := 1.0) -> void:
	var voice := AudioStreamPlayer.new()
	voice.stream = _clips[key]
	voice.volume_db = db
	voice.pitch_scale = pitch
	add_child(voice)
	voice.finished.connect(voice.queue_free)
	voice.play()


func _world(key: String, at: Vector3, pitch: float) -> void:
	# Begrenzte Anzahl gleichzeitiger Quellen auch bei vielen Bots.
	var voice: AudioStreamPlayer3D
	for source in _voices:
		if not source.playing:
			voice = source
			break
	if voice == null:
		if _voices.size() >= 24:
			return
		voice = AudioStreamPlayer3D.new()
		voice.unit_size = 12.0
		voice.max_distance = 200.0
		voice.max_db = -10.0
		add_child(voice)
		_voices.append(voice)
	voice.global_position = at
	voice.stream = _clips[key]
	voice.pitch_scale = pitch
	voice.volume_db = -9.0 if key == "blast" else -14.0
	voice.play()


func on_event(e: Dictionary, game: Game) -> void:
	match e.type:
		Game.EV_SHOT:
			var shooter: Dictionary = game.latest.entities.get(e.a, {})
			var pitch := _rng.randf_range(0.95, 1.05)
			if e.b == 1:
				pitch *= 0.52
			elif shooter.get("slot", 0) == 1:
				pitch *= 1.3
			elif shooter.get("cls", 0) == 1:
				pitch *= 0.72
			if e.a == game.my_id:
				_local("shot", -8, pitch)
			else:
				_world("shot", e.from, pitch)
		Game.EV_EXPLOSION:
			_world("blast", e.to, _rng.randf_range(0.88, 1.1))
		Game.EV_HIT:
			if e.a == game.my_id:
				_local("step", -7, 0.68)
			elif e.b == game.my_id:
				_local("hit", -15)
		Game.EV_REPAIR:
			_world("hit", e.from, _rng.randf_range(0.5, 0.7))
		Game.EV_HEAL, Game.EV_REVIVE:
			_world("heal", e.from, 1.0)
		Game.EV_CAPTURE:
			_local("heal", -12, 1.33)


func update_player(game: Game) -> void:
	var me := game.me
	if not me.alive or me.in_vehicle or not game.playing():
		_last = Vector3.INF
		_reloading = false
		return
	if _reloading != (me.reload > 0):
		_reloading = me.reload > 0
		_local("bolt", -13, 0.77 if _reloading else 1.05)
	var pos: Vector3 = me.pos
	var air := pos.y > game.level.floor_at(pos.x, pos.z, pos.y) + 0.04
	if _last.distance_to(pos) > 3.0:
		_stride = 0.0
	elif air != _airborne:
		_stride = 0.0
		_local("step", -16 if air else -10, 1.1 if air else 0.77)
	elif not air:
		_stride += Vector2(pos.x - _last.x, pos.z - _last.z).length()
		if _stride >= 1.65:
			_stride -= 1.65
			_local("step", -18, _rng.randf_range(0.92, 1.12))
	_last = pos
	_airborne = air
