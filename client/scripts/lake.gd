extends RefCounted
## Klares, tiefes Wasser für Seen über dem Meeresspiegel (Stausee). Die Trübung wächst mit der Strecke, die
## der Blick unter Wasser bis zum Grund zurücklegt: Bauten nahe der Oberfläche bleiben sichtbar. Nur Optik.
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.

const CODE := "
shader_type spatial;
render_mode depth_draw_opaque;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec3 deep : source_color;
uniform vec3 shallow : source_color;
uniform vec3 sky : source_color;
// Trübung je Meter Sichtstrecke
uniform float murk = 0.075;
varying vec3 world;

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
void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec3 ndc = vec3(SCREEN_UV, texture(scene_depth, SCREEN_UV).r) * 2.0 - 1.0;
	vec4 behind = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	behind.xyz /= behind.w;
	float path = distance(behind.xyz, VERTEX);
	float depth = world.y - (INV_VIEW_MATRIX * vec4(behind.xyz, 1.0)).y;
	// Halbmeter-Raster wie bei den Pixeltexturen; in der Ferne gröber, damit nichts flimmert.
	float far = length(VERTEX);
	float px = far < 45.0 ? 0.25 : (far < 110.0 ? 0.5 : 1.0);
	vec2 p = (floor(world.xz / px) + 0.5) * px;
	float t = TIME;
	float ripple = noise(p * 0.9 + vec2(t * 0.35, t * 0.5)) + noise(p * 1.7 - vec2(t * 0.5, t * 0.2)) * 0.6;
	float murky = 1.0 - exp(-path * murk);
	vec3 color = mix(shallow, deep, murky) * (0.86 + floor(ripple * 5.0) * 0.05);
	color += vec3(0.10, 0.12, 0.12) * step(1.32, ripple) * (1.0 - smoothstep(60.0, 160.0, far));
	float foam = step(0.66, (1.0 - smoothstep(0.0, 0.25, depth)) * 0.5 + noise(p * 1.3 + vec2(0.0, t * 0.25)) * 0.6);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	color = mix(color, sky, rim * 0.45);
	ALBEDO = mix(color, vec3(0.93, 0.97, 0.98), foam);
	ALPHA = max(clamp(max(murky, rim * 0.8), 0.18, 0.97), foam * 0.92);
	ROUGHNESS = mix(0.3, 1.0, foam);
	SPECULAR = 0.2;
}
"


static func material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = CODE
	m.set_shader_parameter("deep", Color("1f4f6b"))
	m.set_shader_parameter("shallow", Color("4f9da3"))
	m.set_shader_parameter("sky", Color("a9c3d4"))
	return m
