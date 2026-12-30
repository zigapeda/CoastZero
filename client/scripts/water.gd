extends MeshInstance3D
## Wasseroberfläche: Dünung, Brandung und Schaum am Ufer, im Flachen heller. Nur Optik – Server und
## Schwimmen rechnen weiter mit dem ruhigen Wasserspiegel bei 0. Boote und Schwimmer hebt nur die
## Anzeige mit an (`lift`, `slope`).
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.

const CELL := 3.0
## Wasser reicht so weit über die feine Fläche hinaus, mit diesem gröberen Raster.
const HORIZON := 1000.0
const OUTER_CELL := 40.0
## Ab diesem Wasseranteil gilt die Map als Meer, sonst als Fluss.
const SEA_SHARE := 0.2
## Dünung: Richtung in x und z (Bogenmaß je Meter), Höhe in Metern, Tempo. Der Shader bekommt dieselben Werte.
const SWELL: Array[Vector4] = [Vector4(0.05, 0.2, 0.42, 1.25), Vector4(-0.23, 0.13, 0.22, 1.55), Vector4(0.42, 0.33, 0.08, 2.2)]
const RIVER := 0.12

var _level: LevelData
var _strength := 1.0
var _clock := 0.0

const CODE := "
shader_type spatial;
render_mode depth_draw_opaque;
uniform sampler2D ground : repeat_disable, filter_linear;
uniform vec2 origin;
uniform float cell;
uniform float sea = 1.0;
uniform float strength = 1.0;
uniform float clock = 0.0;
uniform vec4 swell[3];
uniform vec3 deep : source_color;
uniform vec3 shallow : source_color;
uniform vec3 sky : source_color;
// Schwimmende Boote (x, z, Sinus, Cosinus der Drehung): Im Rumpf steht kein Wasser.
uniform vec4 hulls[8];
uniform int hull_count = 0;
varying vec3 world;

float depth_at(vec2 p) {
	return -textureLod(ground, ((p - origin) / cell + 0.5) / vec2(textureSize(ground, 0)), 0.0).r;
}
float hash(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1137));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x * 7.13);
}
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
// Brandung: Kämme laufen vom Tiefen ins Flache, weil die Tiefe selbst die Phase vorgibt.
float surf(vec2 p, float depth) {
	float crest = sin(depth * 5.5 + TIME * 1.1 + noise(p * 0.07) * 5.0);
	return pow(max(crest, 0.0), 5.0) * smoothstep(0.0, 0.25, depth) * (1.0 - smoothstep(1.2, 2.4, depth));
}
float wave(vec2 p, float depth) {
	float h = 0.0;
	for (int i = 0; i < 3; i++) {
		// Spitze Kämme, breite Täler
		h += (pow(0.5 + 0.5 * sin(dot(p, swell[i].xy) + clock * swell[i].w), 1.5) * 2.0 - 1.0) * swell[i].z;
	}
	return h * smoothstep(0.2, 3.5, depth) * strength + surf(p, depth) * 0.16 * sea;
}
void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += wave(world.xz, depth_at(world.xz));
	world.y = VERTEX.y;
}
void fragment() {
	// Die Minimap (nur Ebene 10) zeigt keine Boote und braucht deshalb auch keine Lücken für sie.
	int holes = (CAMERA_VISIBLE_LAYERS & 1u) == 1u ? hull_count : 0;
	for (int i = 0; i < holes; i++) {
		vec2 d = world.xz - hulls[i].xy;
		vec2 at = vec2(d.x * hulls[i].w - d.y * hulls[i].z, d.x * hulls[i].z + d.y * hulls[i].w);
		if (abs(at.x) < 1.42 && abs(at.y) < 3.3) {
			discard;
		}
	}
//FRAGMENT
	// Halbmeter-Raster wie bei den Pixeltexturen; in der Ferne gröber, damit nichts flimmert.
	float far = length(VERTEX);
	float px = far < 45.0 ? 0.25 : (far < 110.0 ? 0.5 : 1.0);
	vec2 p = (floor(world.xz / px) + 0.5) * px;
	float depth = depth_at(p);
	float t = TIME;
	float ripple = noise(p * 0.9 + vec2(t * 0.35, t * 0.5)) + noise(p * 1.7 - vec2(t * 0.5, t * 0.2)) * 0.6;
	vec3 color = mix(shallow, deep, smoothstep(0.1, 3.0, depth));
	color *= 0.86 + floor(ripple * 5.0) * 0.05;
	float crest = wave(p, depth);
	// Kämme heller und grünlicher, Täler dunkler; die Flanken zum Betrachter hin leicht schattiert.
	float rise = wave(p + vec2(0.0, 1.5), depth) - wave(p - vec2(0.0, 1.5), depth);
	color = mix(color, shallow, clamp(crest * 0.9, 0.0, 0.4)) * (1.0 + clamp(crest * 0.45, -0.22, 0.2) + clamp(rise * 0.6, -0.18, 0.18));
	color += vec3(0.10, 0.12, 0.12) * step(1.32, ripple) * (1.0 - smoothstep(60.0, 160.0, far));
	float lace = noise(p * 1.3 + vec2(0.0, t * 0.25));
	float reach = mix(0.1, 0.2, sea) * (1.0 + 0.6 * sin(t * 0.8 + noise(p * 0.08) * 6.0));
	float edge = 1.0 - smoothstep(0.0, reach, depth);
	float foam = step(0.66, edge * 0.5 + lace * 0.6);
	foam = max(foam, step(0.6, surf(p, depth) * (0.45 + lace)) * step(0.5, sea));
	foam = max(foam, step(0.36, crest) * step(1.05, lace + crest * 0.65) * step(0.5, sea) * step(2.0, depth));
	vec3 n = normalize(cross(dFdy(VERTEX), dFdx(VERTEX)));
	NORMAL = dot(n, VIEW) < 0.0 ? -n : n;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	color = mix(color, sky, rim * 0.45);
	ALBEDO = mix(color, vec3(0.93, 0.97, 0.98), foam);
	ALPHA = max(mix(0.55, 0.9, smoothstep(0.0, 2.2, depth)), foam * 0.92);
	ROUGHNESS = mix(0.3, 1.0, foam);
	SPECULAR = 0.2;
}
"

## Feines Wasser für Maps mit `look fein`, ersetzt den Teil von CODE hinter //FRAGMENT: Kräuselwellen und Schaumnetz aus
## images/wasser.png, Spiegelung des Himmels, klares Flachwasser mit Lichtnetz am Grund. Die Dünung bleibt dieselbe.
const FINE_HEAD := "
uniform sampler2D ripples : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 zenith : source_color;
uniform bool boat_foam = false;
"
const FINE := "
	float far = length(VERTEX);
	vec2 p = world.xz;
	float t = TIME;
	float depth = depth_at(p);
	float open = smoothstep(0.1, 2.5, depth);
	vec3 a = texture(ripples, p / 9.0 + vec2(0.016, 0.03) * t).rgb;
	vec3 b = texture(ripples, p.yx / 3.7 + vec2(-0.045, 0.028) * t).rgb;
	vec3 c = texture(ripples, p / 41.0 + vec2(0.006, 0.009) * t).rgb;
	// Neigung: Dünung, darüber drei Größen von Kräuselwellen; in der Ferne ruhiger, damit nichts flimmert
	float e = 0.6;
	float crest = wave(p, depth);
	vec2 tilt = vec2(wave(p + vec2(e, 0.0), depth) - crest, wave(p + vec2(0.0, e), depth) - crest) / e;
	vec2 small = (a.rg - 0.5) * 0.42 + (b.gr - 0.5) * 0.3 * (1.0 - smoothstep(20.0, 90.0, far)) + (c.rg - 0.5) * 0.4;
	tilt += small * mix(0.45, 1.0, open) * mix(0.35, 1.0, sea) * mix(1.0, 0.22, smoothstep(15.0, 220.0, far));
	vec3 up = normalize(vec3(-tilt.x, 1.0, -tilt.y));
	vec3 n = (VIEW_MATRIX * vec4(up, 0.0)).xyz * (CAMERA_POSITION_WORLD.y < world.y ? -1.0 : 1.0);
	// Flach gesehen kippen Rückseiten kleiner Wellen vom Betrachter weg: gerade noch sichtbar biegen statt umklappen
	n = normalize(n + VIEW * max(0.06 - dot(n, VIEW), 0.0));
	NORMAL = n;
	// Farbe nach Tiefe; Wellenkämme lassen Licht durch
	float murk = 1.0 - exp(-max(depth, 0.0) * 0.75);
	vec3 color = mix(shallow * 1.12, deep, smoothstep(0.15, 1.0, murk));
	color = mix(color, shallow, clamp(crest * 0.55 + tilt.y * 0.25, 0.0, 0.32) * open);
	// Lichtnetz auf dem Grund
	float net = texture(ripples, p / 5.0 + small * 0.12 + vec2(0.012, -0.018) * t).b * texture(ripples, p.yx / 6.3 - vec2(0.017, 0.011) * t).b;
	color += shallow * pow(net, 3.0) * 0.7 * smoothstep(0.1, 0.5, depth) * (1.0 - smoothstep(0.8, 2.6, depth)) * (1.0 - smoothstep(25.0, 70.0, far));
	// Himmel: flach gesehen heller Horizont, steil gesehen das Blau darüber
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float mirror = 0.02 + 0.98 * pow(1.0 - facing, 5.0);
	vec3 bounce = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz;
	color = mix(color, mix(sky, zenith, smoothstep(0.0, 0.55, bounce.y)), clamp(mirror, 0.0, mix(0.66, 0.5, smoothstep(40.0, 250.0, far))));
	// Schaum: `cover` ist der bedeckte Anteil, das Netz macht daraus Fäden und Flocken
	float lace = texture(ripples, p / 4.2 + small * 0.1 + vec2(0.0, 0.012) * t).b * 0.65 + texture(ripples, p.yx / 1.9 + vec2(0.01, 0.0) * t).b * 0.35;
	float breath = 1.0 + 0.6 * sin(t * 0.8 + noise(p * 0.08) * 6.0);
	float shore = 1.0 - smoothstep(0.0, mix(0.1, 0.26, sea) * breath, depth);
	float roll = surf(p, depth);
	// Hinter dem Kamm zerfällt der Schaum langsam
	float wake = pow(max(sin(depth * 5.5 + t * 1.1 + noise(p * 0.07) * 5.0 - 0.9), 0.0), 2.0) * smoothstep(0.1, 0.4, depth) * (1.0 - smoothstep(0.9, 2.0, depth));
	float cover = max(shore * 0.72, max(roll * 0.86, wake * 0.36) * sea);
	// Schaumkronen nur auf einzelnen Kämmen: Böen (langsam ziehendes Rauschen) brechen das Muster der Dünung auf.
	float gust = noise(p * 0.031 + vec2(t * 0.05, 3.0)) * 0.6 + noise(p * vec2(0.13, 0.06) - vec2(t * 0.08, 0.0)) * 0.4;
	cover = max(cover, smoothstep(0.3, 0.6, crest) * smoothstep(0.56, 0.74, gust) * 0.42 * step(0.5, sea) * smoothstep(1.8, 2.4, depth));
	// Im Menü brechen die Wellen zusätzlich an den beiden Landungsbooten.
	if (boat_foam) {
		for (int i = 0; i < holes; i++) {
			vec2 d = p - hulls[i].xy;
			vec2 at = vec2(d.x * hulls[i].w - d.y * hulls[i].z, d.x * hulls[i].z + d.y * hulls[i].w);
			float along = at.y + 3.2;
			float spread = 1.45 + max(along, 0.0) * 0.19;
			float ribbon = 1.0 - smoothstep(0.25, 0.85, abs(abs(at.x) - spread));
			float fade = smoothstep(-1.1, 0.3, along) * (1.0 - smoothstep(4.0, 12.0, along));
			cover = max(cover, ribbon * fade * (0.32 + 0.39 * noise(p * 0.9 + vec2(t * 0.38, 0.0))));
		}
	}
	float soft = 0.1 + 0.25 * smoothstep(15.0, 120.0, far);
	float foam = smoothstep(1.0 - cover - soft, 1.0 - cover + soft, lace) * smoothstep(0.02, 0.16, cover);
	ALBEDO = mix(color, vec3(0.93, 0.97, 0.98) * mix(0.86, 1.04, lace), foam * 0.95);
	// Am Ufer läuft das Wasser ohne harte Kante aus.
	float brim = smoothstep(-0.02, 0.1, depth);
	ALPHA = max(mix(0.28, 0.95, murk) * brim, max(foam * 0.92 * smoothstep(-0.03, 0.03, depth), mirror * brim * 0.8));
	ROUGHNESS = mix(mix(0.09, 0.3, smoothstep(30.0, 300.0, far)), 1.0, foam);
	SPECULAR = 0.5 * (1.0 - foam);
}
"


func setup(level: LevelData, border: float) -> void:
	_level = level
	var heights: PackedFloat32Array = PackedFloat32Array(Array(level.grid))
	var wet := 0
	for h in heights:
		wet += int(h < 0.0)
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	if level.fine_look:
		m.shader.code = CODE.get_slice("//FRAGMENT", 0).replace("varying vec3 world;", FINE_HEAD + "varying vec3 world;") + FINE
		m.set_shader_parameter("ripples", preload("res://images/wasser.png"))
		m.set_shader_parameter("zenith", level.air(Color("0c1626") if level.night else Color("4f86b8")))
	else:
		m.shader.code = CODE
	m.set_shader_parameter("ground", ImageTexture.create_from_image(
		Image.create_from_data(level.grid_nx, level.grid_nz, false, Image.FORMAT_RF, heights.to_byte_array())))
	m.set_shader_parameter("origin", level.grid_origin)
	m.set_shader_parameter("cell", level.grid_cell)
	var sea := wet > heights.size() * SEA_SHARE
	_strength = 1.0 if sea else RIVER
	m.set_shader_parameter("sea", 1.0 if sea else 0.0)
	m.set_shader_parameter("strength", _strength)
	m.set_shader_parameter("swell", SWELL)
	var tint := Color(level.sky[2]) if level.sky.size() == 3 else Color("1f4f6b")
	m.set_shader_parameter("deep", Color(tint, 1.0))
	m.set_shader_parameter("shallow", Color("4f9da3") if level.sky.size() < 3 else Color(tint, 1.0).lightened(0.25))
	m.set_shader_parameter("sky", level.air(Color("1a2536") if level.night else Color("a9c3d4")))
	var plane := PlaneMesh.new()
	plane.size = Vector2(level.xmax - level.xmin, level.zmax - level.zmin) + Vector2.ONE * border * 2.0
	plane.subdivide_width = int(plane.size.x / CELL)
	plane.subdivide_depth = int(plane.size.y / CELL)
	plane.material = m
	mesh = plane
	position = Vector3((level.xmin + level.xmax) / 2.0, 0, (level.zmin + level.zmax) / 2.0)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_horizon(plane.size, m)


## Bis zum Horizont: ein Ring aus vier grob unterteilten Flächen um das feine Wasser, damit man beim
## Fliegen außerhalb des Kampfgebiets Meer sieht statt Leere. Weit draußen sieht man von der Dünung nichts mehr.
func _horizon(inner: Vector2, m: ShaderMaterial) -> void:
	var outer := inner + Vector2.ONE * HORIZON * 2.0
	var side := (outer.y - inner.y) / 2.0
	for piece: Array in [
		[Vector2(outer.x, side), Vector2(0, -(inner.y + side) / 2.0)],
		[Vector2(outer.x, side), Vector2(0, (inner.y + side) / 2.0)],
		[Vector2(side, inner.y), Vector2(-(inner.x + side) / 2.0, 0)],
		[Vector2(side, inner.y), Vector2((inner.x + side) / 2.0, 0)],
	]:
		var plane := PlaneMesh.new()
		plane.size = piece[0]
		plane.subdivide_width = int(plane.size.x / OUTER_CELL)
		plane.subdivide_depth = int(plane.size.y / OUTER_CELL)
		plane.material = m
		var far := MeshInstance3D.new()
		far.mesh = plane
		far.position = Vector3(piece[1].x, 0, piece[1].y)
		far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(far)


func _process(delta: float) -> void:
	_clock += delta
	((mesh as PlaneMesh).material as ShaderMaterial).set_shader_parameter("clock", _clock)


## Wasserfarben und Schaumstreifen der inszenierten Landung.
func set_menu_look(horizon_color: Color, zenith_color: Color) -> void:
	_strength = 1.0
	var m := (mesh as PlaneMesh).material as ShaderMaterial
	m.set_shader_parameter("sky", horizon_color)
	m.set_shader_parameter("zenith", zenith_color)
	m.set_shader_parameter("sea", 1.0)
	m.set_shader_parameter("strength", _strength)
	m.set_shader_parameter("boat_foam", true)


## Boote, in deren Rumpf kein Wasser zu sehen sein darf.
func keep_dry(boats: Array[Node3D]) -> void:
	var hulls: Array[Vector4] = []
	for boat in boats.slice(0, 8):
		hulls.append(Vector4(boat.position.x, boat.position.z, sin(boat.rotation.y), cos(boat.rotation.y)))
	var count := hulls.size()
	hulls.resize(8)
	var m := (mesh as PlaneMesh).material as ShaderMaterial
	m.set_shader_parameter("hulls", hulls)
	m.set_shader_parameter("hull_count", count)


## Höhe der Dünung über dem ruhigen Wasserspiegel; an Land und am Ufer 0.
func lift(x: float, z: float) -> float:
	var calm := smoothstep(0.2, 3.5, -_level.ground(x, z)) * _strength
	if calm <= 0.0:
		return 0.0
	var h := 0.0
	for s in SWELL:
		h += (pow(0.5 + 0.5 * sin(x * s.x + z * s.y + _clock * s.w), 1.5) * 2.0 - 1.0) * s.z
	return h * calm


## Nach oben zeigende Richtung der Wasserfläche unter einem etwa fünf Meter langen Boot.
func slope(x: float, z: float) -> Vector3:
	const R := 2.5
	return Vector3(lift(x - R, z) - lift(x + R, z), 2.0 * R, lift(x, z - R) - lift(x, z + R)).normalized()
