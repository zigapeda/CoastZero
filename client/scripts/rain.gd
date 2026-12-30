extends Node3D
## Regen rund um die Kamera: Tropfen, Aufschläge und das Rauschen. Jeder Tropfen fällt in einer festen Säule der
## Welt und endet am obersten sichtbaren Bauteil (rain_map.gd), drinnen bleibt es trocken. Alles rechnet der Shader.
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.

const Settings := preload("res://scripts/settings.gd")
const RainMap := preload("res://scripts/rain_map.gd")
const DROPS := 1300
const SPLASHES := 900
## Kantenlänge des Quadrats um die Kamera, in dem es regnet und spritzt.
const SPAN := 34.0
const SPLASH_SPAN := 26.0
const RATE := 22050
const LOOP_SECS := 4.0
const FADE_SECS := 0.5
const OUTSIDE_DB := -21.0
const INSIDE_DB := -31.0
const LISTEN_SECS := 0.2

const COMMON := "
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never, skip_vertex_transform;
uniform vec4 tint : source_color;
uniform float span;
varying float strength;
// Fester Platz in der Welt; wer aus dem Umkreis der Kamera gerät, taucht gegenüber wieder auf.
vec2 around(vec2 home, vec2 eye) {
	return eye + mod(home - eye, span) - span / 2.0;
}
" + preload("res://scripts/surfaces.gd").READ + "
// Decks der Kreuzer: Sie fahren und stehen deshalb nicht in der Höhenkarte.
uniform vec4 ships[4];  // x, z, Cosinus, Sinus
uniform vec4 ship_sizes[4];  // halbe Länge, halbe Breite, Höhe, Länge des Bugs
uniform int ship_count = 0;
float ends_at(vec2 p) {
	float y = height_at(p);
	for (int i = 0; i < ship_count; i++) {
		vec2 d = p - ships[i].xy;
		vec2 along = vec2(d.x * ships[i].z + d.y * ships[i].w, abs(d.y * ships[i].z - d.x * ships[i].w));
		vec4 size = ship_sizes[i];
		float wide = size.y * clamp((size.x - along.x) / max(size.w, 0.01), 0.0, 1.0);
		if (abs(along.x) < size.x && along.y < wide) {
			y = max(y, size.z);
		}
	}
	return y;
}
"
const FALLING := COMMON + "
const float TALL = 22.0;
const float BELOW = 9.0;
void vertex() {
	vec3 eye = INV_VIEW_MATRIX[3].xyz;
	vec3 at = vec3(0.0);
	at.xz = around(MODEL_MATRIX[3].xz, eye.xz);
	float ends = ends_at(at.xz);
	float low = eye.y - BELOW;
	// Höhe fest in der Welt, nur ihr Ausschnitt wandert mit der Kamera.
	at.y = low + mod(INSTANCE_CUSTOM.x * TALL - TIME * (15.0 + 4.0 * INSTANCE_CUSTOM.y) - low, TALL);
	vec2 away = at.xz - eye.xz;
	float d = max(length(away), 0.001);
	// In der Ferne etwas breiter, sonst flimmern die Striche.
	vec3 world = at + vec3(-away.y, 0.0, away.x) / d * VERTEX.x * (0.011 + d * 0.0011) + vec3(0.0, VERTEX.y * 0.55, 0.0);
	world.y = max(world.y, ends);
	strength = smoothstep(0.6, 2.5, d) * (1.0 - smoothstep(12.0, 17.0, d)) * step(ends, at.y);
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
}
void fragment() {
	ALBEDO = tint.rgb;
	ALPHA = tint.a * strength * (1.0 - UV.y * 0.6);
}
"
## Aufschlag: ein kurzer Ring auf der Fläche und darüber ein paar Spritzer.
const SPLASHING := COMMON + "
varying float age;
varying flat float upright;
void vertex() {
	vec3 eye = INV_VIEW_MATRIX[3].xyz;
	float t = TIME * (2.2 + INSTANCE_CUSTOM.y) + INSTANCE_CUSTOM.x * 7.0;
	age = fract(t);
	// Jeder Durchlauf trifft eine andere Stelle.
	vec2 jump = fract(vec2(sin(floor(t) * 12.9898), cos(floor(t) * 78.233)) * 43.7585) * span;
	vec2 at = around(MODEL_MATRIX[3].xz + jump, eye.xz);
	float y = ends_at(at);
	float d = distance(vec3(at.x, y, at.y), eye);
	upright = INSTANCE_CUSTOM.z;
	vec3 world = vec3(at.x, y + 0.025, at.y);
	if (upright > 0.5) {
		vec2 away = normalize(at - eye.xz + vec2(0.0001));
		world += vec3(-away.y, 0.0, away.x) * VERTEX.x * 0.13 + vec3(0.0, (VERTEX.y + 0.5) * 0.13, 0.0);
	} else {
		world.xz += VERTEX.xy * (0.05 + 0.2 * age);
	}
	// Liegt die Fläche über den Augen, etwa ein Dach, ist nichts zu sehen.
	strength = smoothstep(0.5, 1.5, d) * (1.0 - smoothstep(8.0, 13.0, d)) * (1.0 - age) * step(y, eye.y + 6.0);
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
}
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float shape;
	if (upright > 0.5) {
		// Drei Tröpfchen steigen auf und fallen zurück.
		shape = 0.0;
		for (int i = -1; i < 2; i++) {
			vec2 dot_at = vec2(float(i) * (0.2 + 0.6 * age), 0.9 - 3.4 * age * (1.0 - age) - 0.3 * float(i == 0));
			shape = max(shape, step(max(abs(p.x - dot_at.x), abs(p.y - dot_at.y)), 0.11));
		}
	} else {
		shape = smoothstep(0.35, 0.1, abs(length(p) - 0.72));
	}
	ALBEDO = tint.rgb;
	ALPHA = tint.a * strength * shape;
}
"

var level: LevelData
var map := RainMap.new()
var _voice := AudioStreamPlayer.new()
var _overhead: Array[Dictionary] = []
var _listen := 0.0
var _inside := false
var _materials: Array[ShaderMaterial] = []


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 911
	map.setup(level)
	add_child(map)
	var tint := Color(0.42, 0.5, 0.64, 0.3) if level.night else Color(0.86, 0.91, 0.96, 0.42)
	_field(FALLING, DROPS, SPAN, tint, rng)
	_field(SPLASHING, SPLASHES, SPLASH_SPAN, Color(tint, tint.a * 1.3), rng)
	for b in level.blocks:
		if b.overhead:
			_overhead.append(b)
	Settings.apply_volume()  # legt die Tonspur an
	_voice.bus = Settings.BUS
	_voice.stream = _noise(rng)
	_voice.volume_db = -60.0
	add_child(_voice)
	_voice.play()


func _field(code: String, count: int, span: float, tint: Color, rng: RandomNumberGenerator) -> void:
	var material := ShaderMaterial.new()
	material.shader = Shader.new()
	material.shader.code = code
	material.set_shader_parameter("tint", tint)
	material.set_shader_parameter("span", span)
	var known := map.parameters()
	for key: String in known:
		material.set_shader_parameter(key, known[key])
	_materials.append(material)
	var quad := QuadMesh.new()
	quad.material = material
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_custom_data = true
	many.mesh = quad
	many.instance_count = count
	for i in count:
		many.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(rng.randf() * span, 0.0, rng.randf() * span)))
		many.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), float(i % 2), 0.0))
	var field := MultiMeshInstance3D.new()
	field.multimesh = many
	field.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	field.custom_aabb = AABB(Vector3.ONE * -5000.0, Vector3.ONE * 10000.0)
	add_child(field)


func _process(delta: float) -> void:
	_follow_ships()
	_listen -= delta
	var camera := get_viewport().get_camera_3d()
	if _listen <= 0.0 and camera != null:
		_listen = LISTEN_SECS
		_inside = covered(camera.global_position)
	_voice.volume_db = move_toward(_voice.volume_db, INSIDE_DB if _inside else OUTSIDE_DB, delta * 30.0)


func _follow_ships() -> void:
	var at := PackedVector4Array()
	var sizes := PackedVector4Array()
	for d in level.decks:
		if d.cruiser >= 0 and d.active and at.size() < 4:
			at.append(Vector4(d.x, d.z, d.cos, d.sin))
			sizes.append(Vector4(d.half_len, d.half_width, d.y, d.bow))
	for m in _materials:
		m.set_shader_parameter("ship_count", at.size())
		if not at.is_empty():
			m.set_shader_parameter("ships", at)
			m.set_shader_parameter("ship_sizes", sizes)


## Ist hier ein Dach oder eine Decke darüber? Nur für das Geräusch; eingestürzte Dächer liegen außerhalb der Map.
func covered(at: Vector3) -> bool:
	if level.top_at(at.x, at.z) > at.y:
		return true
	return _overhead.any(func(b: Dictionary) -> bool:
		return b.max.y > at.y and at.x >= b.min.x and at.x <= b.max.x and at.z >= b.min.z and at.z <= b.max.z)


## Gleichmäßiges Rauschen; das Ende blendet in den Anfang über, damit die Schleife nicht hörbar ist.
func _noise(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var count := int(LOOP_SECS * RATE)
	var fade := int(FADE_SECS * RATE)
	var samples := PackedFloat32Array()
	samples.resize(count + fade)
	var low := 0.0
	var deep := 0.0
	for i in count + fade:
		var white := rng.randf_range(-1.0, 1.0)
		low += (white - low) * 0.45
		deep += (low - deep) * 0.06
		samples[i] = (low - deep) * 0.5 + deep * 1.2
	var pcm := PackedByteArray()
	pcm.resize(count * 2)
	for i in count:
		var value := samples[i]
		if i < fade:
			var t := float(i) / fade
			value = value * sqrt(t) + samples[count + i] * sqrt(1.0 - t)
		pcm.encode_s16(i * 2, int(clampf(value, -1.0, 1.0) * 32767.0))
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate = RATE
	clip.data = pcm
	clip.loop_mode = AudioStreamWAV.LOOP_FORWARD
	clip.loop_end = count
	return clip
