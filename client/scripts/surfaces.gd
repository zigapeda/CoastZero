extends RefCounted
## Pixeltexturen für Boden, Bauten und Fahrzeuge aus images/blocks.png (tools/make_textures.py).
## Die Textur liefert nur die Struktur, der Farbton bleibt der aus Models.COLORS und LevelView.PAINT.
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.

enum {GRASS, SAND, DIRT, ROCK, CONCRETE, ASPHALT, WOOD, BURLAP, ROOF, PLASTER, METAL, LEAF, SANDBAGS, BUSH, BARK, DECK, CORRUGATED, PLATES, PALM, MASONRY, RUST, BASALT}
const NONE := -1
## Kantenlänge einer Kachel in Metern, Reihenfolge wie oben.
const METRES: Array[float] = [5.0, 5.0, 5.0, 4.0, 2.5, 5.0, 1.8, 2.5, 2.2, 4.0, 2.4, 3.2, 2.4, 1.6, 1.4, 8.0, 4.8, 10.0, 1.8, 2.5, 1.2, 4.0]
## Abweichende Maße der feinen Texturen (images/blocks_fein.webp) auf Maps mit `look fein`
const FINE_METRES := {GRASS: 3.0, SAND: 3.0, DIRT: 3.0, ROCK: 3.5, CONCRETE: 2.6, PALM: 1.3, MASONRY: 4.2, RUST: 1.0, BASALT: 4.0,
	ASPHALT: 4.0, PLASTER: 4.0, ROOF: 2.4, WOOD: 1.6}
const LAYERS := {
	"grass": GRASS, "turf": GRASS, "sand": SAND, "rock": ROCK, "boulder": ROCK, "rubble": ROCK,
	"concrete": CONCRETE, "stone": MASONRY, "rust": RUST, "corten": RUST, "corten_dark": RUST, "slab": CONCRETE, "block": CONCRETE, "church": CONCRETE,
	"asphalt": ASPHALT, "wood": WOOD, "deck_wood": WOOD, "sandbag": SANDBAGS, "linen": BURLAP, "canvas": BURLAP, "roof": ROOF, "tile": ROOF,
	"plaster": PLASTER, "facade": PLASTER, "wall_in": PLASTER,
	"hull": METAL, "locker_white": PLASTER, "locker_green": PLASTER, "steel": METAL, "enemy": METAL, "leaf": LEAF, "leaf_dark": LEAF, "bush": BUSH, "bush_dark": BUSH, "bark": BARK,
	"palm_leaf": LEAF, "fir": LEAF, "fir_light": LEAF, "moss": GRASS, "palm_trunk": PALM, "palm_bark": PALM, "adobe": PLASTER, "adobe_dark": PLASTER, "temple": ROCK,
	"cont_red": METAL, "cont_blue": METAL, "cont_green": METAL, "cont_orange": METAL, "crane": METAL, "ship_red": METAL, "ship_blue": METAL, "ship_deck": METAL, "flight_deck": DECK, "corrugated": CORRUGATED, "corrugated_in": CORRUGATED, "ship_panel": METAL, "ship_green": METAL,
}
## Bodenzeichen der Maps wie in LevelView.PAINT.
const GROUND := {"g": GRASS, "h": GRASS, "e": DIRT, "m": DIRT, "d": DIRT, "s": SAND, "b": SAND, "r": ROCK,
	"a": ASPHALT, "k": ASPHALT, "t": ASPHALT, "w": ASPHALT, "y": ASPHALT, "l": CONCRETE,
	"u": SAND, "v": SAND, "q": DIRT, "c": CONCRETE, "z": GRASS, "o": GRASS}

const COMMON := "
shader_type spatial;
uniform sampler2DArray blocks : source_color, repeat_enable, filter_nearest_mipmap_anisotropic;
uniform float metres[22];
varying vec3 spot;
varying vec3 side;

// Je Fläche von der Seite aufgetragen, in die sie am ehesten zeigt; im Mittel genau 1.
vec3 grain(int layer) {
	vec3 a = abs(side);
	vec2 uv = a.y >= max(a.x, a.z) ? spot.xz : (a.x > a.z ? vec2(spot.z, -spot.y) : vec2(spot.x, -spot.y));
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	if (layer < 0) {
		return vec3(1.0);
	}
	float size = metres[layer];
	vec3 mean = textureLod(blocks, vec3(0.5, 0.5, float(layer)), 12.0).rgb;
	return textureGrad(blocks, vec3(uv / size, float(layer)), dx / size, dy / size).rgb / max(mean, vec3(0.01));
}
"
## Höhe an einer Stelle; Gegenstück zu PACK in rain_map.gd: rot ganze Meter ab -60, grün der Rest.
const READ := "
uniform sampler2D heights : repeat_disable, filter_nearest;
uniform vec4 height_area = vec4(0.0, 0.0, 1.0, 1.0);
float height_at(vec2 p) {
	vec2 c = floor(textureLod(heights, (p - height_area.xy) / height_area.zw, 0.0).rg * 255.0 + 0.5);
	return c.r + c.g / 256.0 - 60.0;
}
"
## Nässe bei Regen, Teil nach COMMON: Was unter freiem Himmel liegt, wird dunkler; auf ebenem Grund stehen
## Pfützen, in denen sich der Himmel spiegelt und die Tropfen Ringe ziehen.
const WET := READ + "
uniform float wet = 0.0;
// 0 bei Fahrzeugen: Auf Panzer und Flugzeug steht kein Wasser.
uniform float pools = 1.0;
uniform vec3 wet_sky : source_color;
varying vec3 place;
varying float upward;

float speck(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1137));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x * 7.13);
}
float blotch(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(speck(i), speck(i + vec2(1.0, 0.0)), f.x), mix(speck(i + vec2(0.0, 1.0)), speck(i + vec2(1.0, 1.0)), f.x), f.y);
}
float rings(vec2 p) {
	vec2 cell = floor(p / 0.55);
	float t = TIME * 1.4 + speck(cell) * 9.0;
	vec2 mid = 0.3 + 0.4 * vec2(speck(cell + floor(t)), speck(cell.yx - floor(t)));
	float age = fract(t);
	return smoothstep(0.07, 0.0, abs(length(p / 0.55 - cell - mid) - age * 0.3)) * (1.0 - age);
}
// x: wie nass, y: Pfütze, z: Ringe darin
vec3 soaked(float far) {
	float open = step(height_at(place.xz), place.y + 0.4);
	float flat_ground = smoothstep(0.55, 0.85, upward);
	// Viertelmeter-Raster wie bei den Pixeltexturen; am Bauteil fest, damit auf einem fahrenden Schiff nichts wandert
	vec2 grid = (floor(spot.xz * 4.0) + 0.5) / 4.0;
	float pool = pools * open * step(0.985, upward) * step(0.63, blotch(grid * 0.23) * 0.75 + blotch(grid * 0.9) * 0.25);
	return vec3(open * mix(0.45, 1.0, flat_ground), pool, far < 16.0 ? pool * rings(spot.xz) * (1.0 - far / 16.0) : 0.0);
}
"
const WET_VERTEX := "
	place = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	upward = normalize(mat3(MODEL_MATRIX) * NORMAL).y;
"
const WET_FRAGMENT := "
	if (wet > 0.0 && PROJECTION_MATRIX[3][3] < 0.5) {  // Karten von oben bleiben trocken und gut lesbar
		vec3 s = soaked(length(VERTEX)) * wet;
		float glance = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
		ALBEDO *= mix(1.0, 0.62, s.x) * mix(1.0, 0.7, s.y);
		EMISSION = wet_sky * (s.x * 0.12 * glance + s.y * (0.1 + 0.55 * glance) + s.z * 0.35);
	}
"
const BAKED := COMMON + WET + "
uniform float density = 1.0;
varying flat float layer;
void vertex() {
	spot = VERTEX * density;
	side = NORMAL;
	layer = UV.x;
" + WET_VERTEX + "
	if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
	}
}
void fragment() {
	ALBEDO = COLOR.rgb * grain(int(round(layer)));
	ROUGHNESS = 1.0;
" + WET_FRAGMENT + "
}
"
## Laub und Büsche: beidseitig, die dunklen Lücken der Textur bleiben offen; aus der Ferne (grobe Mipmaps) wird es dicht.
## Teil nach COMMON; Schicht 13 ist BUSH.
const FOLIAGE := "
uniform float cut_leaf = 0.88;
uniform float cut_bush = 0.88;
varying flat float layer;
void vertex() {
	spot = VERTEX;
	side = NORMAL;
	layer = UV.x;
	if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
	}
}
void fragment() {
	int kind = int(round(layer));
	vec3 g = grain(kind);
	if (dot(g, vec3(1.0 / 3.0)) < (kind == 13 ? cut_bush : cut_leaf)) {
		discard;
	}
	ALBEDO = COLOR.rgb * g;
	ROUGHNESS = 1.0;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
"
const PAINTED := COMMON + WET + "
uniform sampler2D paint : source_color, repeat_disable, filter_nearest_mipmap;
uniform sampler2D kinds : repeat_disable, filter_nearest;
uniform sampler2D blend : source_color, repeat_disable, filter_linear_mipmap;
// Größe eines Bodenfelds in UV; 0 lässt die Felder als harte Quadrate stehen.
uniform vec2 soft = vec2(0.0);
// Felder ab diesem Wert (Bahnen und Markierungen) behalten ihre geraden Kanten.
const int CRISP = 100;
// Rollbahnen und Landeplätze mit exakten Kanten statt aus Bodenfeldern
uniform int lanes = 0;
uniform vec4 lane[16];
uniform vec2 lane_look[16];  // Breite, Mittellinie
uniform int pads = 0;
uniform vec2 pad[8];
uniform vec3 plate : source_color;
uniform vec3 chalk : source_color;
uniform vec3 ring : source_color;
uniform bool fine = false;
// Feine Kacheln in zwei Größen gemischt, damit sich auf den weiten Flächen kein Muster wiederholt
vec3 ground_grain(int layer) {
	vec3 near = grain(layer);
	if (!fine || layer < 0 || layer == 17) {
		return near;
	}
	float size = metres[layer] * 2.7;
	vec2 uv = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * spot.xz / size;
	vec3 mean = textureLod(blocks, vec3(0.5, 0.5, float(layer)), 12.0).rgb;
	vec3 wide = texture(blocks, vec3(uv, float(layer))).rgb / max(mean, vec3(0.01));
	return mix(near, wide, smoothstep(0.35, 0.65, blotch(spot.xz * 0.17)) * 0.6) * (0.88 + 0.24 * blotch(spot.xz * 0.06 + 20.0));
}
void vertex() {
	spot = VERTEX;
	side = NORMAL;
" + WET_VERTEX + "
}
void fragment() {
	int kind = int(round(texture(kinds, UV).r * 255.0)) - 1;
	bool crisp = kind >= CRISP;
	kind -= crisp ? CRISP : 0;
	vec3 tint = texture(paint, UV).rgb;
	if (soft.x > 0.0 && !crisp) {
		vec2 fleck = fine ? (floor(spot.xz * 24.0) + 0.5) / 24.0 : (floor(spot.xz * 5.0) + 0.5) / 5.0;
		vec2 shift = vec2(blotch(fleck * 1.1), blotch(fleck.yx * 1.1 + 40.0)) - 0.5;
		shift += (vec2(speck(fleck), speck(fleck.yx + 7.0)) - 0.5) * 0.7;
		vec2 near = UV + shift * soft * 1.5;
		int other = int(round(texture(kinds, near).r * 255.0)) - 1;
		if (other < CRISP) {
			kind = other;
			tint = mix(texture(paint, near).rgb, texture(blend, near).rgb, 0.6);
		}
	}
	vec2 p = spot.xz;
	float worn = blotch(p * 2.3) * 0.7 + blotch(p * 9.0) * 0.3;  // abgeriebene Farbe
	for (int i = 0; i < lanes; i++) {
		vec2 way = lane[i].zw - lane[i].xy;
		float t = dot(p - lane[i].xy, way) / dot(way, way);
		float off = length(p - lane[i].xy - clamp(t, 0.0, 1.0) * way);
		if (off < lane_look[i].x * 0.5) {
			bool dash = mod(t * length(way) / 8.0, 2.0) < 1.0 && t > 0.08 && t < 0.92 && off < 0.35;
			if (kind != 99) {
				kind = 17;
				tint = plate * (0.9 + 0.2 * blotch(p * 0.35));
			}
			if (lane_look[i].y > 0.5 && dash && worn > 0.3) {
				kind = 99;  // Kreide, bleibt über kreuzenden Bahnen sichtbar
				tint = chalk;
			}
		}
	}
	for (int i = 0; i < pads; i++) {
		vec2 q = p - pad[i];
		float far = length(q);
		if (far < 10.0) {
			bool letter = (abs(abs(q.x) - 2.4) < 0.45 && abs(q.y) < 3.6) || (abs(q.x) < 2.4 && abs(q.y) < 0.45);
			kind = 17;
			tint = far > 8.6 && far < 9.2 && worn > 0.25 ? ring : letter && worn > 0.25 ? chalk : plate;
		}
	}
	ALBEDO = COLOR.rgb * tint * ground_grain(kind == 99 ? 17 : kind);
	ROUGHNESS = 1.0;
" + WET_FRAGMENT + "
}
"

static var _baked: ShaderMaterial
static var _fine: ShaderMaterial
static var _outlined: ShaderMaterial
## Seite → Material von `outline`
static var _outlines := {}
const OUTLINES := {"ally": Color(0.25, 0.6, 1.0), "enemy": Color(1.0, 0.2, 0.14)}
## Umriss: dieselbe Form, auf dem Bildschirm rundum gleich breit vergrößert und überall ausgespart, wo `outlined` schon
## gezeichnet hat; so bleibt nur der äußere Rand. Wände verdecken ihn wie das Fahrzeug.
const OUTLINE := "shader_type spatial;
render_mode cull_disabled, shadows_disabled, depth_draw_never;
stencil_mode read, compare_not_equal, 1;
uniform vec4 tone : source_color;
uniform float width = 3.0;
void vertex() {
	vec4 at = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec2 way = (PROJECTION_MATRIX * vec4(MODELVIEW_NORMAL_MATRIX * NORMAL, 0.0)).xy * VIEWPORT_SIZE;
	at.xy += way / max(length(way), 0.0001) * width * 2.0 / VIEWPORT_SIZE * at.w * (VIEWPORT_SIZE.y / 1080.0);
	POSITION = at;
}
void fragment() {
	ALBEDO = tone.rgb;
	EMISSION = tone.rgb * 0.12;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
"
## Werte für WET, auch für Materialien, die erst später entstehen.
static var _soaked := {}


## Nässe für die Map, die gerade entsteht. Die Materialien bleiben über Mapwechsel hinweg dieselben.
static func soak(values: Dictionary) -> void:
	_soaked = values
	for m: ShaderMaterial in [_baked, _fine, _outlined, _sacking]:
		if m != null:
			for key: String in values:
				m.set_shader_parameter(key, values[key])


## Feine oder grobe Texturen für die Map, die gerade entsteht; beide Bögen haben dieselben Schichten.
static func refine(on: bool, blender := false) -> void:
	_refined = on
	_modelled = blender
	for m: ShaderMaterial in [_baked, _fine, _outlined, _sacking, _foliage]:
		if m != null:
			_dress(m)


static var _refined := false


## Modelle aus Blender statt aus dem Spielcode (`look fein blender`)
static var _modelled := false


static func modelled() -> bool:
	return _modelled


static func _dress(m: ShaderMaterial) -> void:
	var metres := PackedFloat32Array(METRES)
	if _refined:
		for layer: int in FINE_METRES:
			metres[layer] = FINE_METRES[layer]
	m.set_shader_parameter("blocks", load("res://images/blocks_fein.webp") if _refined else preload("res://images/blocks.png"))
	m.set_shader_parameter("metres", metres)


static func _material(code: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = code
	_dress(m)
	for key: String in _soaked:
		m.set_shader_parameter(key, _soaked[key])
	return m


static var _sacking: ShaderMaterial


## Sandsäcke (Models.sack): Jutegewebe in echter Größe, dazu eine umlaufende Naht mit Stichen, zu den Enden hin Falten.
## Die Maße kommen aus der Skalierung des einzelnen Sacks, sein Ort verschiebt Gewebe und Falten.
static func sacking() -> ShaderMaterial:
	if _sacking == null:
		_sacking = _material(COMMON + WET + "
uniform sampler2D jute : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
varying vec3 unit;
varying flat vec3 size;
varying flat float own;
void vertex() {
	size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	unit = VERTEX;
	spot = VERTEX * size;
	side = NORMAL;
	own = fract(dot(MODEL_MATRIX[3].xyz, vec3(3.17, 5.31, 7.73)));
" + WET_VERTEX + "
	if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
	}
}
void fragment() {
	vec3 a = abs(side);
	bool top = a.y >= max(a.x, a.z);
	bool end = !top && a.x > a.z;
	vec2 uv = top ? spot.xz : (end ? spot.zy : spot.xy);
	vec3 weave = texture(jute, uv / 0.27 + own * 7.0).rgb / max(textureLod(jute, vec2(0.5), 12.0).rgb, vec3(0.01));
	// Was feiner ist als ein Bildpunkt, blendet aus, sonst flimmert es beim Näherkommen. `dot_size` in Metern.
	vec3 spread = fwidth(spot);
	float dot_size = max(spread.x, max(spread.y, spread.z));
	float fibre = 1.0 - smoothstep(0.004, 0.012, dot_size);
	float fine = 1.0 - smoothstep(0.003, 0.009, dot_size);
	// Nur hell und dunkel aus dem Gewebe, der Sandton bleibt; etwas ausgeblichen.
	vec3 shade = vec3(mix(1.0, dot(weave, vec3(1.0 / 3.0)), 0.62 * fibre)) * vec3(1.12, 1.13, 1.2);
	// Falten laufen von den Enden zur Mitte aus.
	float gather = smoothstep(0.24, 0.48, abs(unit.x));
	float across = top ? spot.z : spot.y + spot.z * 0.6;
	float fold = sin((across + (blotch(vec2(across * 9.0, own * 50.0)) - 0.5) * 0.05) * 70.0 + own * 40.0);
	shade *= 1.0 - gather * 0.42 * mix(0.4, smoothstep(-0.2, 1.0, fold), 1.0 - smoothstep(0.012, 0.03, dot_size));
	// Beulen und Staub
	shade *= 0.86 + 0.28 * blotch(spot.xz * 7.0 + own * 90.0);
	// Grobe Flecken bleiben auch dann, wenn das Gewebe schon ausgeblendet ist.
	shade *= 0.9 + 0.2 * mix(0.5, blotch(vec2(uv.x * 22.0, uv.y * 34.0) + own * 60.0), 1.0 - smoothstep(0.01, 0.025, dot_size));
	// Naht auf halber Höhe, mit hellen Stichen quer darüber
	float seam = abs(unit.y + 0.06) * size.y;
	if (!top) {
		float along = end ? spot.z : spot.x;
		// Kanten mindestens einen Bildpunkt weich, dafür wird die Naht in der Ferne blasser.
		float soft = max(0.007, dot_size * 1.5);
		shade *= 1.0 - 0.4 * (0.007 / soft) * (1.0 - smoothstep(0.002, 0.002 + soft, seam));
		float beat = abs(fract(along / 0.032 + own) - 0.225);
		float edge = max(0.04, dot_size / 0.032);
		float stitch = (1.0 - smoothstep(0.225 - edge, 0.225 + edge, beat)) * (1.0 - smoothstep(0.006, 0.006 + max(0.003, dot_size), seam));
		shade = mix(shade, vec3(1.25, 1.24, 1.2), stitch * 0.6 * fine);
	}
	// Unten liegt der Sack im Schatten des nächsten.
	shade *= mix(0.62, 1.0, smoothstep(-0.5, -0.15, unit.y));
	ALBEDO = COLOR.rgb * shade;
	ROUGHNESS = 1.0;
" + WET_FRAGMENT + "
}
")
		_sacking.set_shader_parameter("jute", preload("res://images/jute.png"))
	return _sacking


static var _foliage: ShaderMaterial
static var _leaves: ShaderMaterial


## Einzelne Blätter (scripts/greenery.gd): beidseitig, Licht nach der Kronenform, leichtes Wiegen im Wind.
static func leaves() -> ShaderMaterial:
	if _leaves == null:
		var shader := Shader.new()
		shader.code = "
shader_type spatial;
render_mode cull_disabled;
void vertex() {
	vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.xz += vec2(sin(TIME * 1.3 + at.x * 0.6 + at.y), cos(TIME * 1.1 + at.z * 0.6 + at.y)) * 0.025 * UV.y;
	if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
	}
}
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
"
		_leaves = ShaderMaterial.new()
		_leaves.shader = shader
	return _leaves


## Material für Laub und Büsche (siehe FOLIAGE).
static func foliage() -> ShaderMaterial:
	if _foliage == null:
		assert(BUSH == 13, "FOLIAGE erwartet BUSH als Schicht 13")
		_foliage = _material(COMMON.replace("shader_type spatial;", "shader_type spatial;\nrender_mode cull_disabled;") + FOLIAGE)
	return _foliage


static func is_foliage(color: String) -> bool:
	return LAYERS.get(color, NONE) in [LEAF, BUSH]


## Für Netze mit Vertexfarben; die Textur steht in UV.x, NONE bleibt glatt.
static func baked() -> ShaderMaterial:
	if _baked == null:
		_baked = _material(BAKED)
	return _baked


## Wie `baked`, aber mit kleineren Feldern für große Fahrzeuge aus der Nähe.
static func fine() -> ShaderMaterial:
	if _fine == null:
		_fine = _material(BAKED)
		_fine.set_shader_parameter("density", 2.6)
		_fine.set_shader_parameter("pools", 0.0)
	return _fine


## Wie `fine`, merkt sich aber im Stencil-Puffer, wo es gezeichnet hat; für Fahrzeuge mit `outline`.
static func outlined() -> ShaderMaterial:
	if _outlined == null:
		_outlined = _material(BAKED.replace("shader_type spatial;", "shader_type spatial;\nstencil_mode write, 1;"))
		_outlined.set_shader_parameter("density", 2.6)
		_outlined.set_shader_parameter("pools", 0.0)
	return _outlined


## Umrisslinie in der Farbe einer Seite ("ally" oder "enemy"), sonst keine.
static func outline(livery: String) -> ShaderMaterial:
	if not OUTLINES.has(livery):
		return null
	if not _outlines.has(livery):
		var m := ShaderMaterial.new()
		m.shader = Shader.new()
		m.shader.code = OUTLINE
		m.set_shader_parameter("tone", OUTLINES[livery])
		_outlines[livery] = m
	return _outlines[livery]


static func layer(color: String) -> Vector2:
	return Vector2(LAYERS.get(color, NONE), 0)


## Wie CRISP in PAINTED
const CRISP := 100


## `paved`: dunkle Flächen sind Asphalt statt Vulkangestein (`look fein blender asphalt`).
## Boden einer Map: `paint` färbt, `codes` wählt je Feld die Textur. Vertexfarben dunkeln ab (Ruß an Trichtern).
static func ground(paint: Texture2D, codes: PackedByteArray, size: Vector2i, plates := false, soft := false, lanes: Array[PackedFloat64Array] = [], pads: PackedVector2Array = [], tints: Array[Color] = [], paved := false) -> ShaderMaterial:
	var kinds := {}
	for key: String in GROUND:
		kinds[key.unicode_at(0)] = GROUND[key] + 1
	if plates:  # Flugplätze: Bahnen und Vorfeld aus Betonplatten statt Asphalt
		for key: String in ["a", "w", "y"]:
			kinds[key.unicode_at(0)] = PLATES + 1
	if _refined:
		kinds["c".unicode_at(0)] = PLATES + 1  # Betonplatten; die Kachel CONCRETE zeigt Schalbretter und gehört an Wände
	if _refined and not paved:  # Vulkanasche und Schotter
		for key: String in ["k", "t"]:
			kinds[key.unicode_at(0)] = BASALT + 1
		kinds["l".unicode_at(0)] = ROCK + 1
	for key: String in ["y", "w"] + (["a"] if plates else []):
		kinds[key.unicode_at(0)] += CRISP
	var bytes := PackedByteArray()
	bytes.resize(codes.size())
	for i in codes.size():
		bytes[i] = kinds.get(codes[i], 0)
	var m := _material(PAINTED)
	assert(PLATES == 17, "PAINTED erwartet PLATES als Schicht 17")
	m.set_shader_parameter("paint", paint)
	m.set_shader_parameter("fine", _refined)
	if not lanes.is_empty():
		assert(lanes.size() <= 16 and pads.size() <= 8)
		m.set_shader_parameter("lanes", lanes.size())
		m.set_shader_parameter("lane", PackedVector4Array(lanes.map(func(l: PackedFloat64Array) -> Vector4: return Vector4(l[0], l[1], l[2], l[3]))))
		m.set_shader_parameter("lane_look", PackedVector2Array(lanes.map(func(l: PackedFloat64Array) -> Vector2: return Vector2(l[4], l[5]))))
		m.set_shader_parameter("pads", pads.size())
		m.set_shader_parameter("pad", pads)
		m.set_shader_parameter("plate", tints[0])
		m.set_shader_parameter("chalk", tints[1])
		m.set_shader_parameter("ring", tints[2])
	if soft:  # eigene Textur: Der Filter gilt je Textur, sonst würden auch die harten Kanten von `paint` weich
		m.set_shader_parameter("blend", ImageTexture.create_from_image(paint.get_image()))
		m.set_shader_parameter("soft", Vector2.ONE / Vector2(size))
	m.set_shader_parameter("kinds", ImageTexture.create_from_image(Image.create_from_data(size.x, size.y, false, Image.FORMAT_R8, bytes)))
	return m
