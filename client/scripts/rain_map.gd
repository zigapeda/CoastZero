extends SubViewport
## Höhenkarte von oben: Für jede Stelle der Map die Höhe des obersten sichtbaren Bauteils, Dächer und Baumkronen
## eingeschlossen. Der Regen endet daran, und nur was selbst oben liegt, wird nass (rain.gd, surfaces.gd).
## Die Grafikkarte zeichnet sie einmal je Map und neu, wenn Wände oder Bäume gefallen sind.
## Zwei Bilder: `_scene` zeichnet die Welt, dieses hier hält die Kopie. Die Bodenmaterialien lesen die Karte und
## stehen selbst darin; aus dem Bild, das gerade entsteht, dürften sie nicht lesen.
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.

## Ebene, auf der nur die Map liegt: LAYER in minimap.gd
const MAP_LAYER := 1 << 9
## Ebene für Wasserspiegel und Auswertung; die Übersichtskarte lässt sie aus.
const HIDDEN := 1 << 17
const PIXELS := 2048.0
const TOP := 200.0

## Verpackt die Höhe, wie READ in surfaces.gd sie liest: rot ganze Meter ab -60, grün der Rest.
const PACK := "
shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled, cull_disabled;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
void vertex() {
	// Nur für die Kamera der Höhenkarte; andere zeigen alle Ebenen, also auch diese.
	POSITION = CAMERA_VISIBLE_LAYERS == uint(%d) ? vec4(VERTEX.xy * 2.0, 0.5, 1.0) : vec4(2.0, 2.0, 2.0, 1.0);
}
void fragment() {
	vec4 at = INV_PROJECTION_MATRIX * vec4(vec3(SCREEN_UV, texture(scene_depth, SCREEN_UV).r) * 2.0 - 1.0, 1.0);
	float h = clamp((INV_VIEW_MATRIX * vec4(at.xyz / at.w, 1.0)).y + 60.0, 0.0, 254.99);
	// Im Compatibility-Renderer kommen genau diese Bytes im Bild an.
	ALBEDO = vec3(floor(h), floor(fract(h) * 256.0), 0.0) / 255.0;
}
"
## Wasserspiegel, ebenfalls nur für diese Kamera.
const LEVEL_WATER := "
shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled;
void vertex() {
	POSITION = CAMERA_VISIBLE_LAYERS == uint(%d) ? PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0) : vec4(2.0, 2.0, 2.0, 1.0);
}
"

var area := Rect2()
var _scene := SubViewport.new()


func setup(level: LevelData) -> void:
	area = Rect2(level.xmin, level.zmin, level.xmax - level.xmin, level.zmax - level.zmin)
	size = Vector2i(area.size * minf(4.0, PIXELS / maxf(area.size.x, area.size.y)))
	disable_3d = true
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	_scene.size = size
	_scene.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_scene.positional_shadow_atlas_size = 0
	add_child(_scene)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.rotation = Vector3(-PI / 2.0, 0, 0)
	camera.position = Vector3(area.get_center().x, TOP, area.get_center().y)
	camera.size = area.size.y
	camera.far = 600.0
	camera.cull_mask = MAP_LAYER | HIDDEN
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	camera.environment = env
	_scene.add_child(camera)
	var quad := QuadMesh.new()
	quad.material = _shader(PACK % (MAP_LAYER | HIDDEN))
	_hidden(quad, camera.position + Vector3.DOWN * 5.0).custom_aabb = AABB(Vector3.ONE * -1000.0, Vector3.ONE * 2000.0)
	# Wasser ist durchsichtig und fehlt in der Tiefe; der Meeresspiegel liegt bei 0.
	if level.has_grid() and Array(level.grid).min() <= 0.0:
		_surface(area.get_center(), area.size, 0.0)
	for lake in level.lakes:
		_surface(Vector2(lake.x0 + lake.x1, lake.z0 + lake.z1) / 2.0, Vector2(lake.x1 - lake.x0, lake.z1 - lake.z0), lake.y)
	var copy := TextureRect.new()
	copy.texture = _scene.get_texture()
	copy.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	copy.size = size
	add_child(copy)


func _shader(code: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = code
	return m


func _surface(center: Vector2, extent: Vector2, y: float) -> void:
	var plane := PlaneMesh.new()
	plane.size = extent
	plane.material = _shader(LEVEL_WATER % (MAP_LAYER | HIDDEN))
	_hidden(plane, Vector3(center.x, y, center.y))


func _hidden(mesh: Mesh, at: Vector3) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	node.layers = HIDDEN
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_scene.add_child(node)
	return node


## Zeichnet die Karte im nächsten Bild neu; ohne `now` bleibt sie bis zum nächsten Aufruf stehen (siehe Minimap.hold).
func capture(now := true) -> void:
	_scene.render_target_update_mode = SubViewport.UPDATE_ONCE if now else SubViewport.UPDATE_DISABLED
	render_target_update_mode = _scene.render_target_update_mode


## Für Materialien, die READ enthalten.
func parameters() -> Dictionary:
	return {"heights": get_texture(), "height_area": Vector4(area.position.x, area.position.y, area.size.x, area.size.y)}


## Höhe aus dem ausgelesenen Bild, nur für Tests.
func read(image: Image, x: float, z: float) -> float:
	var at := (Vector2(x, z) - area.position) / area.size * Vector2(image.get_size())
	var c := image.get_pixelv(Vector2i(at).clamp(Vector2i.ZERO, image.get_size() - Vector2i.ONE))
	return c.r8 + c.g8 / 256.0 - 60.0
