extends RefCounted
## Pixeltexturen für Boden, Bauten und Fahrzeuge aus images/blocks.png (tools/make_textures.py).
## Die Textur liefert nur die Struktur, der Farbton bleibt der aus Models.COLORS und LevelView.PAINT.
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.

enum {GRASS, SAND, DIRT, ROCK, CONCRETE, ASPHALT, WOOD, BURLAP, ROOF, PLASTER, METAL, LEAF, SANDBAGS, BUSH, BARK}
const NONE := -1
## Kantenlänge einer Kachel in Metern, Reihenfolge wie oben.
const METRES: Array[float] = [5.0, 5.0, 5.0, 4.0, 2.5, 5.0, 1.8, 2.5, 2.2, 4.0, 2.4, 3.2, 2.4, 1.6, 1.4]
const LAYERS := {
	"grass": GRASS, "turf": GRASS, "sand": SAND, "rock": ROCK, "boulder": ROCK, "rubble": ROCK,
	"concrete": CONCRETE, "stone": CONCRETE, "slab": CONCRETE, "block": CONCRETE, "church": CONCRETE,
	"asphalt": ASPHALT, "wood": WOOD, "sandbag": SANDBAGS, "linen": BURLAP, "canvas": BURLAP, "roof": ROOF, "tile": ROOF,
	"plaster": PLASTER, "facade": PLASTER, "wall_in": PLASTER,
	"hull": METAL, "steel": METAL, "enemy": METAL, "leaf": LEAF, "leaf_dark": LEAF, "bush": BUSH, "bush_dark": BUSH, "bark": BARK,
	"palm_leaf": LEAF, "fir": LEAF, "fir_light": LEAF, "moss": GRASS, "palm_trunk": WOOD, "adobe": PLASTER, "adobe_dark": PLASTER, "temple": ROCK,
	"cont_red": METAL, "cont_blue": METAL, "cont_green": METAL, "cont_orange": METAL, "crane": METAL, "ship_red": METAL, "ship_blue": METAL, "ship_deck": METAL, "ship_panel": METAL, "ship_green": METAL,
}
## Bodenzeichen der Maps wie in LevelView.PAINT.
const GROUND := {"g": GRASS, "h": GRASS, "e": DIRT, "m": DIRT, "d": DIRT, "s": SAND, "b": SAND, "r": ROCK,
	"a": ASPHALT, "k": ASPHALT, "t": ASPHALT, "w": ASPHALT, "y": ASPHALT, "l": CONCRETE,
	"u": SAND, "v": SAND, "q": DIRT, "c": CONCRETE, "z": GRASS, "o": GRASS}

const COMMON := "
shader_type spatial;
uniform sampler2DArray blocks : source_color, repeat_enable, filter_nearest_mipmap_anisotropic;
uniform float metres[15];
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
const BAKED := COMMON + "
uniform float density = 1.0;
varying flat float layer;
void vertex() {
	spot = VERTEX * density;
	side = NORMAL;
	layer = UV.x;
	if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
	}
}
void fragment() {
	ALBEDO = COLOR.rgb * grain(int(round(layer)));
	ROUGHNESS = 1.0;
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
const PAINTED := COMMON + "
uniform sampler2D paint : source_color, repeat_disable, filter_nearest_mipmap;
uniform sampler2D kinds : repeat_disable, filter_nearest;
void vertex() {
	spot = VERTEX;
	side = NORMAL;
}
void fragment() {
	ALBEDO = COLOR.rgb * texture(paint, UV).rgb * grain(int(round(texture(kinds, UV).r * 255.0)) - 1);
	ROUGHNESS = 1.0;
}
"

static var _baked: ShaderMaterial
static var _fine: ShaderMaterial


static func _material(code: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = code
	m.set_shader_parameter("blocks", preload("res://images/blocks.png"))
	m.set_shader_parameter("metres", PackedFloat32Array(METRES))
	return m


static var _foliage: ShaderMaterial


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
	return _fine


static func layer(color: String) -> Vector2:
	return Vector2(LAYERS.get(color, NONE), 0)


## Boden einer Map: `paint` färbt, `codes` wählt je Feld die Textur. Vertexfarben dunkeln ab (Ruß an Trichtern).
static func ground(paint: Texture2D, codes: PackedByteArray, size: Vector2i) -> ShaderMaterial:
	var kinds := {}
	for key: String in GROUND:
		kinds[key.unicode_at(0)] = GROUND[key] + 1
	var bytes := PackedByteArray()
	bytes.resize(codes.size())
	for i in codes.size():
		bytes[i] = kinds.get(codes[i], 0)
	var m := _material(PAINTED)
	m.set_shader_parameter("paint", paint)
	m.set_shader_parameter("kinds", ImageTexture.create_from_image(Image.create_from_data(size.x, size.y, false, Image.FORMAT_R8, bytes)))
	return m
