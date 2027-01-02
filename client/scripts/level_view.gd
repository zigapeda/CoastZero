class_name LevelView
extends Node3D
## Sichtbares Level: Gelände, Wasser, Quader, Flaggen, Himmel.

const BOX_COLORS := ["concrete", "wood", "plaster", "sandbag", "boulder", "bark", "canvas", "stone", "stone", "hull", "stone",
	"steel", "enemy", "concrete", "dark", "", "",
	"palm_trunk", "wood", "wood", "cont_blue", "cont_green", "cont_orange", "adobe", "temple", "ice", "white", "cont_red", "steel", "palm_trunk", "crane", "white", "cont_red"]
## Material ohne eigenen Quader: abgestelltes Flugzeug
const PARKED_PLANE := 15
const TRUCK := 9
const Truck := preload("res://scripts/truck.gd")
const Locker := preload("res://scripts/locker.gd")
const Graphics := preload("res://scripts/graphics.gd")
const FENCE := 14
## Panzersperre aus einem `box`-Quader; ohne eigenen Quader gezeichnet
const BOX_HEDGEHOG := 16
## Weitere Bauten der Raster-Maps, Reihenfolge wie in tools/mapkit.py
enum {PALM = 17, FIR, SNOWFIR, CONT_BLUE, CONT_GREEN, CONT_ORANGE, ADOBE, TEMPLE, ICE, TANK, MODULE, PIPE, JUNGLE, ORANGE, WHITE, CONT_RED}
## Bauteile der Maps mit Etagen (`solid` und `deco`), Reihenfolge wie in tools/make_stadt.gd
enum {FACADE, SLAB, TILE, STEP, TOOTH, HEDGEHOG, RUBBLE, HOUSE, BRICK, STONE, STALL, SANDBAG, WRECK, NEST, POST, POOL, BUNKER, PLATE, LAMP, TURF}
## Bauteile des Frachters (`solid` und `deco`), Reihenfolge wie in tools/mapkit.py
enum {SHIP_HULL = 40, SHIP_DECK, SHIP_CABIN, SHIP_STEEL, SHIP_ENGINE, SHIP_GRATE, SHIP_RAIL, SHIP_CARGO, SHIP_PANEL, SHIP_LAMP, SHIP_GLASS, SHIP_FUNNEL}
## Stacheldrahtverhau und die unsichtbare Kollision eines Panzerwracks (`deco` mit WRECK) aus `box`-Quadern
const BOX_WIRE := 34
const BOX_WRECK := 35
## Schränke an den Zielen; gezeichnet in build() und locker.gd
const BOX_LOCKER := LevelData.MAT_LOCKER
## Bodenfarben der Raster-Maps
const PAINT := {"g": Color("456b1f"), "h": Color("3b5f1a"), "e": Color("634222"), "s": Color("c4b27c"), "b": Color("4d5a50"),
	"m": Color("4a3320"), "d": Color("7d4a28"), "a": Color("6c6c68"), "w": Color("e6e6e0"), "y": Color("c79a34"),
	"k": Color("45454b"), "l": Color("7d7c81"), "t": Color("5d5c61"), "r": Color("77736b"),
	"n": Color("b3bcc6"), "j": Color("9fabb8"), "i": Color("7ea9c0"), "f": Color("5f93b8"), "u": Color("a98748"), "v": Color("967339"), "q": Color("35302c"),
	"c": Color("92938e"), "z": Color("2c4a18"), "o": Color("66763f")}
const BORDER := 80.0
const BUNKER_CELL := 12.0
## So weit reichen Boden und Meer, etwa die Sichtweite.
const HORIZON := 1000.0
## Halbe Kante des Quadrats um einen Trichter, in Radien
const CRATER_REACH := 2.25

const TankWreck := preload("res://scripts/tank_wreck.gd")
const Tank := preload("res://scripts/tank.gd")
const Greenery := preload("res://scripts/greenery.gd")
const Kulisse := preload("res://scripts/kulisse.gd")
const Farm := preload("res://scripts/farm.gd")

var level: LevelData
var flags: Array[Dictionary] = []
## Lampe je Schrank: grün, solange er das eigene Team versorgt
var _locker_lamps: Array[MeshInstance3D] = []
var _batch: Models.Batch
var _masonry: Models.Batch
## Bunker mit Deckenleuchten: Je Mesh wirken höchstens acht Lampen, darum kleine Stücke.
var _bunker: Models.Batch
var _scars := RandomNumberGenerator.new()
var _hedgehogs: Array[Transform3D] = []
var _sacks: Array[Transform3D] = []
var _wires: Array[Transform3D] = []
## Modelle aus Blender, die oft vorkommen: [Modell, Netz] -> Lagen (Kulisse.scatter)
var _spots := {}


## Kommt während `build` immer wieder, damit der Aufbau großer Maps die Verbindung nicht abreißen lässt.
signal building


func build(data: LevelData) -> void:
	level = data
	Models.Surfaces.refine(level.fine_look, level.blender_look)
	_environment()
	clouds.puffy = level.fine_look
	add_child(clouds)
	add_child(_debris)
	var scenery := Node3D.new()
	add_child(scenery)
	if level.has_grid():
		_grid_terrain()
		building.emit()
		_decks(scenery)
		_props(scenery)
		building.emit()
	else:
		_terrain()
	_blocks(scenery)
	for l in level.lockers:
		if level.blender_look:
			_put("schrank_verband" if l.medical else "schrank_munition", Transform3D(Basis(Vector3.UP, l.yaw), l.pos))
			_locker_lamps.append(Locker.lamp(self, l.pos))
			continue
		if level.fine_look:
			Locker.build(scenery, l.pos, l.yaw, l.medical)
			_locker_lamps.append(Locker.lamp(self, l.pos))
			continue
		Models.locker(scenery, l.pos, l.yaw, l.medical)
		_locker_lamps.append(Models.locker_lamp(self, l.pos, l.yaw))
	for n in level.walls.size():
		if level.walls[n].has("panel"):
			continue  # Dachfelder zeichnet ihr Dach.
		var key := _bay_of(n)
		_bays.get_or_add(key, {"walls": [], "node": null}).walls.append(n)
	_batch = Models.BatchGrid.new()
	_masonry = Models.BatchGrid.new()
	_bunker = Models.BatchGrid.new(BUNKER_CELL)
	_scars.seed = 1944
	for k in level.solid_min.size():
		if not level.solid_look[k].wall:  # _bake_bay
			_solid(scenery, k, level.solid_min[k], level.solid_max[k], level.solid_look[k])
	building.emit()
	for k in level.decos.size():
		_solid(scenery, k, level.decos[k].min, level.decos[k].max, level.decos[k])
		building.emit()
	_batch.commit(self)
	_masonry.commit(self, Models.brick_material())
	_bunker.commit(self)
	_place_hedgehogs()
	_place_many(_wire_fence, _wires)
	_place_sacks()
	_lay_bags()
	_plant_shrubs()
	Kulisse.scatter(self, _spots)
	# Hunderte unbewegte Quader werden zu einem Mesh.
	building.emit()
	if level.night:
		_bake_tiles(scenery)
	else:
		Models.bake(scenery, [], true)
	building.emit()
	for top: Node3D in _tops.values():
		Models.bake(top, [], true)
	_bake_fittings()
	_plant_trees()
	for key: Vector2i in _bays:
		_bake_bay(key)
		building.emit()
	for o in level.objectives:
		var x: float = o.x
		var z: float = o.z
		var radius: float = o.radius
		flags.append(Models.flag(self, Vector3(x, level.goal_height(o), z), radius))


var env := Environment.new()
## Dächer und Wandstücke, die gerade einstürzen: Ihre Trümmer erscheinen erst beim Aufschlag.
var _falling := {}
## Hält alles, was zu laufenden Einstürzen gehört; stehen die Häuser wieder, verschwindet es mit einem Schlag.
var _debris := Node3D.new()
## Wasserfläche (water.gd) oder null auf trockenen Maps.
var water: MeshInstance3D
var clouds: Node3D = preload("res://scripts/clouds.gd").new()
## Regen (rain.gd) oder null.
var rain: Node3D


## Himmel: Verlauf vom Horizont nach oben, dazu eine eckige Sonne wie die Blockwolken mit warmem Schein.
## Lichtkreis einer Lampe am Boden, wie LAMP_RADIUS in server/src/sim/night.rs
const LAMP_RADIUS := 14.0
const SMOKES: Array[String] = ["cloud", "smoke", "haze", "dust", "blast", "spray", "soot"]
## Kantenlänge der Geländekacheln bei Nacht: Je Netz wirken höchstens acht Lampen.
const NIGHT_TILE := 40.0
## Ebene des Geländes: Die Lampen unter Tage lassen es aus und nehmen denen darüber so keinen der acht Plätze weg.
const GROUND_LAYER := 1 << 2
const NIGHT_GLOW := Color("5f7aa8")
const NIGHT_AMBIENT := 0.17
## Dichte des Dunstes: Bei Nebel verschwindet eine Figur nach etwa 80 m, passend zu FOG_SIGHT in server/src/sim/night.rs.
const FOG := 0.026
const RAIN_HAZE := 0.011

const SKY_SHADER := """
shader_type sky;
uniform vec3 top_color : source_color;
uniform vec3 horizon_color : source_color;
uniform float sun_size = 0.045;
uniform bool night = false;
uniform bool overcast = false;

void sky() {
	float up = clamp(EYEDIR.y, 0.0, 1.0);
	vec3 color = mix(horizon_color, top_color, 1.0 - pow(1.0 - up, 6.0));
	if (night && !overcast && EYEDIR.y > 0.02) {
		// Sterne: je Himmelszelle höchstens einer
		vec3 cell = floor(EYEDIR * 90.0);
		float pick = fract(sin(dot(cell, vec3(12.99, 78.23, 37.72))) * 43758.5);
		float near = length(fract(EYEDIR * 90.0) - 0.5);
		color += vec3(0.75, 0.82, 1.0) * step(0.985, pick) * step(near, 0.22) * clamp(EYEDIR.y * 4.0, 0.0, 1.0) * fract(pick * 713.0);
	}
	if (LIGHT0_ENABLED && !overcast) {
		vec3 s = LIGHT0_DIRECTION;
		vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), s));
		vec3 above = cross(s, right);
		float facing = dot(EYEDIR, s);
		vec2 q = vec2(dot(EYEDIR, right), dot(EYEDIR, above)) / max(facing, 0.001);
		float edge = max(abs(q.x), abs(q.y));
		if (facing > 0.0) {
			// Warmweiße Scheibe, außen ein weicher, goldener Schein
			vec3 sun = vec3(1.0, 0.95, 0.78);
			float r = length(q);
			vec3 glow = vec3(0.95, 0.7, 0.35) * exp(-r * 30.0) + vec3(0.32, 0.24, 0.12) * exp(-r * 5.0);
			if (night) {
				sun = vec3(0.86, 0.9, 1.0);
				glow *= vec3(0.12, 0.2, 0.45);
			}
			color = edge < sun_size ? sun : color + glow * facing;
		}
	}
	COLOR = color;
}
"""


func _environment() -> void:
	var horizon := Color("a9c3d4")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("9fb0c4")
	env.ambient_light_energy = 0.36
	env.fog_density = 0.0032
	if level.sky.size() >= 2:
		horizon = Color(level.sky[0])
		env.fog_density = level.sky[1].to_float()
		env.ambient_light_color = Color("b9bac2")
		env.ambient_light_energy = 0.45
	if level.night:
		horizon = Color("141d2c")
		env.fog_density = 0.0045
		env.ambient_light_color = NIGHT_GLOW
		env.ambient_light_energy = NIGHT_AMBIENT
	var overcast := level.weather != LevelData.Weather.CLEAR
	horizon = level.air(horizon)
	if overcast:
		env.fog_density = FOG if level.weather == LevelData.Weather.FOG else maxf(env.fog_density, RAIN_HAZE)
		if not level.night:  # Graues Licht von überall statt Sonne
			env.ambient_light_color = Color("b4bcc4")
			env.ambient_light_energy = 0.62
	for key in SMOKES:  # Rauch leuchtet nicht von selbst; das Material teilen sich alle Maps.
		Models.material(key, true).albedo_color = dimmed(key)
	var shade := Color(0.075, 0.095, 0.15) if level.night else Color.WHITE
	clouds.shade(shade * Color(0.52, 0.56, 0.61) if overcast else shade)
	clouds.visible = level.weather != LevelData.Weather.FOG
	# Himmel mit Verlauf: oben tiefer blau, am Horizont in der Farbe des Dunstes, damit die Ferne in ihm aufgeht.
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = Shader.new()
	sky_mat.shader.code = SKY_SHADER
	var top := Color("060b18") if level.night else Color("5d8fc4")
	sky_mat.set_shader_parameter("top_color", horizon if level.weather == LevelData.Weather.FOG else horizon.darkened(0.22) if overcast else top)
	sky_mat.set_shader_parameter("overcast", overcast)
	sky_mat.set_shader_parameter("night", level.night)
	sky_mat.set_shader_parameter("horizon_color", horizon)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.process_mode = Sky.PROCESS_MODE_QUALITY  # nur einmal berechnet, der Himmel steht still
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.background_color = horizon
	# Luftperspektive: Je weiter weg, desto heller und blasser; zur Sonne hin leuchtet der Dunst.
	env.fog_enabled = true
	env.fog_light_color = horizon
	env.fog_sun_scatter = 0.18
	env.fog_sky_affect = 0.0
	# Filmisches Tonemapping hebt Licht und Schatten voneinander ab, ohne dass Helles ausbrennt.
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.9
	env.tonemap_white = 6.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.15
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.85, 0.65, 0)
	sun.light_color = Color("ffe8c6")  # warme Sonne, kühle Schatten
	sun.light_energy = 0.85
	sun.shadow_enabled = true
	# Zwei Schattenkarten: scharf in der Nähe, dazu Schatten bis weit ins Gelände für die Tiefe.
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_split_1 = 0.25
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_max_distance = 160.0
	sun.directional_shadow_fade_start = 0.85
	sun.add_to_group(Graphics.SUN)
	if level.id == "stadt":
		# Stadt: Sonne von vorn links, damit die Hoffassaden Licht bekommen
		sun.rotation = Vector3(-0.8, -0.4, 0)
		sun.light_energy = 0.85
	if level.night:  # Mond
		sun.light_color = Color("a9c0ea")
		sun.light_energy = 0.17
		env.adjustment_saturation = 0.85
		env.fog_sun_scatter = 0.0
	if overcast:
		sun.light_color = sun.light_color.lerp(Color("c4ccd4"), 0.8)
		sun.light_energy *= 0.35
		sun.shadow_opacity = 0.45
		env.fog_sun_scatter = 0.0
		env.adjustment_saturation = 0.9
	add_child(sun)
	if level.weather == LevelData.Weather.RAIN:
		rain = preload("res://scripts/rain.gd").new()
		rain.level = level
		add_child(rain)
		Models.Surfaces.soak(rain.map.parameters().merged({"wet": 0.55 if level.night else 1.0, "wet_sky": horizon}))
	else:
		Models.Surfaces.soak({"wet": 0.0, "heights": null})


## Die Übersichtskarte zeigt alles ohne Dunst und auch bei Nacht hell.
func show_from_above(on: bool) -> void:
	env.fog_enabled = not on
	if rain != null:
		rain.visible = not on
	if level.night:
		env.ambient_light_color = Color.WHITE if on else NIGHT_GLOW
		env.ambient_light_energy = 0.85 if on else NIGHT_AMBIENT


## Farbe selbstleuchtender Teile: Rauch und Staub sind nachts dunkel, Feuer nicht.
func dimmed(key: String) -> Color:
	var color: Color = Models.COLORS[key]
	return Color(color.r * 0.16, color.g * 0.19, color.b * 0.26, color.a) if level.night and key in SMOKES else color


## Lampe der Map: leuchtet nur bei Nacht. `at` trägt die Birne, das Licht fällt nach unten.
func _lamp(at: Node3D, head: Vector3, wide: float) -> void:
	Models.box(at, Vector3(wide, 0.14, 0.4), head, "lamplight" if level.night else "white", level.night)
	if not level.night:
		return
	var light := OmniLight3D.new()
	light.position = head - Vector3(0, 0.5, 0)
	light.light_color = Color("ffd9a0")
	light.light_energy = 11.0
	light.omni_range = LAMP_RADIUS + 5.0
	light.omni_attenuation = 1.1
	at.add_child(light)


## Licht einer Deckenleuchte, Tag und Nacht; aus der Ferne spart es sich die Grafikkarte.
func _ceiling_light(at: Node3D, where: Vector3, energy := 2.4) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.position = where
	light.light_color = Color("ffe9c4")
	light.light_energy = energy
	light.omni_range = 13.0
	light.distance_fade_enabled = true
	light.distance_fade_begin = 45.0
	light.distance_fade_length = 15.0
	at.add_child(light)
	return light


## Wellenhöhe an einer Stelle, 0 an Land.
func swell(at: Vector3) -> float:
	return 0.0 if water == null else water.lift(at.x, at.z)


## Geländestreifen zwischen zwei z-Werten in einer Farbe.
func _strip(z0: float, z1: float, color: String) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x0 := level.xmin - HORIZON
	var x1 := level.xmax + HORIZON
	var a := Vector3(x0, level.height(0.0, z0), z0)
	var b := Vector3(x1, level.height(0.0, z0), z0)
	var c := Vector3(x1, level.height(0.0, z1), z1)
	var d := Vector3(x0, level.height(0.0, z1), z1)
	var normal := Vector3(0, z1 - z0, -(level.height(0.0, z1) - level.height(0.0, z0))).normalized()
	for v: Vector3 in [a, b, c, a, c, d]:
		st.set_normal(normal)
		st.add_vertex(v)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = Models.material(color)
	add_child(mi)


func _terrain() -> void:
	var cuts: Array[float] = [level.zmin - HORIZON]
	for p in level.heights:
		if p.x > cuts[-1]:
			cuts.append(p.x)
	for extra: float in [-100.0, 18.0, level.zmax + HORIZON]:
		if not cuts.has(extra):
			cuts.append(extra)
	cuts.sort()
	for i in range(cuts.size() - 1):
		var mid := (cuts[i] + cuts[i + 1]) / 2.0
		var color := "sand"
		if mid < -100.0:
			color = "rock"
		elif mid < 18.0:
			color = "grass"
		_strip(cuts[i], cuts[i + 1], color)
	var water := PlaneMesh.new()
	water.size = Vector2(level.xmax - level.xmin + HORIZON * 2.0, level.zmax - level.waterline + HORIZON)
	water.material = Models.material("water")
	var sea := MeshInstance3D.new()
	sea.mesh = water
	sea.position = Vector3((level.xmin + level.xmax) / 2.0, 0, level.waterline + water.size.y / 2.0)
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sea)
	for s in level.strips:
		var x0: float = s.x1
		var x1: float = s.x2
		var z: float = s.z
		var width: float = s.width
		Models.box(self, Vector3(x1 - x0, 0.1, width), Vector3((x0 + x1) / 2.0, level.height(x0, z), z), "asphalt")
		for i in 8:
			Models.box(self, Vector3(3.0, 0.12, 0.3), Vector3(x0 + 4.0 + i * 9.0, level.height(x0, z) + 0.01, z), "white")
	# Kartenrand als Pfosten
	for i in 25:
		var z := lerpf(level.zmin, level.waterline, i / 24.0)
		for x: float in [level.xmin, level.xmax]:
			Models.box(self, Vector3(0.3, 2.0, 0.3), Vector3(x, level.height(x, z) + 1.0, z), "roof")


## Fensterreihe auf beiden Seiten eines Wandstücks begehbarer Häuser und Baracken, etwa alle 3,5 m.
func _wall_windows(scenery: Node3D, lo: Vector3, hi: Vector3) -> void:
	var along_x := hi.x - lo.x >= hi.z - lo.z
	var length := (hi.x - lo.x) if along_x else (hi.z - lo.z)
	var count := int(length / 3.5)
	if count < 1:
		return
	var c := (lo + hi) / 2.0
	var y := level.height(c.x, c.z) + 1.9
	if y + 0.5 > hi.y:
		return
	for k in count:
		var t := (k + 0.5) / count - 0.5
		for side: float in [-1.0, 1.0]:
			if along_x:
				Models.box(scenery, Vector3(1.3, 0.9, 0.06), Vector3(c.x + t * length, y, c.z + side * ((hi.z - lo.z) / 2.0 + 0.02)), "dark")
			else:
				Models.box(scenery, Vector3(0.06, 0.9, 1.3), Vector3(c.x + side * ((hi.x - lo.x) / 2.0 + 0.02), y, c.z + t * length), "dark")


func _blocks(scenery: Node3D) -> void:
	var fields := {}
	for w in level.walls:
		if not w.solid:
			fields[w.index] = true
	for i in level.blocks.size():
		var b: Dictionary = level.blocks[i]
		var lo: Vector3 = b.min
		var hi: Vector3 = b.max
		var size := hi - lo
		var center := (lo + hi) / 2.0
		var mat: int = b.material
		if mat in LevelData.TREES and not b.overhead:
			continue  # _plant_trees
		if not _on_carrier(b).is_empty():
			continue  # _carrier
		if b.has("wall"):
			if not fields.has(i) and not b.has("hollow"):  # Die herausreißbaren Felder zeichnet _bake_bay.
				_part(scenery, size, center, _look(mat))
			continue
		if mat == BOX_HEDGEHOG:
			# Derselbe Igel wie in der Stadt, passend zum Quader; nur die Spitzen ragen etwas heraus.
			var fit := size.x / 2.2
			var turn := Basis(Vector3.UP, deg_to_rad(fposmod(center.x * 37.0 + center.z * 53.0, 120.0)))
			_hedgehogs.append(Transform3D(turn.scaled(Vector3.ONE * fit), Vector3(center.x, level.height(center.x, center.z) + 0.95 * fit, center.z)))
			continue
		if mat == BOX_WIRE:
			_wires.append(_on_slope(center, Vector3.RIGHT if size.x >= size.z else Vector3.BACK, maxf(size.x, size.z)))
			continue
		if mat == BOX_WRECK or mat == BOX_LOCKER:
			continue
		if level.fine_look and _fine_block(scenery, mat, i, lo, hi):
			continue
		if mat == FENCE:  # Gezeichnet wird er dünner als sein Kollisionsquader.
			size = Vector3(maxf(size.x - 0.7, 0.2), size.y, maxf(size.z - 0.7, 0.2))
		if mat in [TANK, PIPE]:
			_round_box(scenery, mat, center, size, b.overhead)
			continue
		if b.overhead and mat in [MODULE, ORANGE]:
			_station_module(scenery, center, size)
		if mat != PARKED_PLANE and mat != TRUCK:
			Models.box(scenery, size, center, BOX_COLORS[mat])
		# Wände begehbarer Häuser und Baracken (tools/rooms.py) bekommen keine Dach- und Torteile
		var wall_piece: bool = mat in [2, 8, ADOBE] and not b.overhead and minf(size.x, size.z) < 1.0
		if not b.overhead and (mat >= 5 or level.has_grid()) and not wall_piece:
			_detail(scenery, mat, i, lo, hi)
		if wall_piece:
			_wall_windows(scenery, lo, hi)
		if mat == 2 and not wall_piece:  # Haus: Dach und Fensterreihe
			Models.box(scenery, Vector3(size.x + 0.7, 0.5, size.z + 0.7), Vector3(center.x, hi.y + 0.25, center.z), "roof")
			Models.box(scenery, Vector3(size.x * 0.6, 0.35, size.z * 0.6), Vector3(center.x, hi.y + 0.65, center.z), "roof")
			var win_y := level.height(center.x, center.z) + 2.0
			for dx: float in [-0.25, 0.25]:
				for face: float in [-1.0, 1.0]:
					Models.box(scenery, Vector3(1.0, 1.1, 0.06), Vector3(center.x + dx * size.x, win_y, center.z + face * (size.z / 2.0 + 0.02)), "dark")
			Models.box(scenery, Vector3(0.06, 2.0, 1.2), Vector3(hi.x + 0.02, level.height(center.x, center.z) + 1.0, center.z), "wood")
		elif not level.has_grid() and mat == 0 and size.x >= 4.0 and size.z >= 4.0 and center.z < -100.0:
			# Geschützstellung: Sockel mit schrägem Rohr in Richtung Meer
			var mount := Models.pivot(scenery, Vector3(center.x, hi.y + 0.5, center.z))
			Models.box(mount, Vector3(1.6, 1.0, 1.6), Vector3.ZERO, "steel")
			Models.box(mount, Vector3(0.45, 0.45, 4.2), Vector3(0, 0.45, 2.2), "dark").rotation.x = -0.12


## Aufbau zerstörbarer Türme und Hangars, nach der Nummer ihres Dachs in `level.walls`; verschwindet mit dem Einsturz.
var _tops := {}


## Was an einem einstürzenden Haus hängt (Dachstuhl, Lampen), nach der Nummer seines Dachs; steht für sich und verschwindet mit ihm.
var _fittings := {}


## Nummer des Dachs, unter dem diese Stelle liegt, sonst -1.
func _house_at(x: float, z: float) -> int:
	for n in level.walls.size():
		var w := level.walls[n]
		if w.roof == n and x > w.min.x and x < w.max.x and z > w.min.z and z < w.max.z:
			return n
	return -1


func _fitting(roof: int, at: Vector3) -> Node3D:
	var node := Models.pivot(self, at)
	_fittings.get_or_add(roof, []).append(node)
	return node


func _bake_fittings() -> void:
	for nodes: Array in _fittings.values():
		for node: Node3D in nodes:
			var tiles := node.get_children().filter(func(c: Node) -> bool: return c.is_in_group("tiles"))
			var names := []
			for tile: Node in tiles:
				tile.name = "Ziegel%d" % names.size()
				names.append(String(tile.name))
			Models.bake(node, names, true)
			for tile: Node3D in tiles:
				Models.bake(tile, [], true)


## Über Löchern im Dach fehlen auch die Ziegel; nach dem Einsturz ist alles weg.
func _update_fittings(roof: int) -> void:
	collapse.level = level
	var holes := collapse.gaps(collapse.ceiling(roof))
	for node: Node3D in _fittings[roof]:
		node.visible = not level.walls[roof].felled
		for tile: Node in node.get_children():
			if tile.is_in_group("tiles"):
				var middle: Vector3 = node.transform * (tile as Node3D).position
				(tile as Node3D).visible = not holes.any(func(r: Rect2) -> bool: return r.grow(0.4).has_point(Vector2(middle.x, middle.z)))


## Der Dachstuhl sackt zwischen die Mauern und bricht dort zusammen; die Trümmer legt collapse.gd.
func _drop_loft(node: Node3D, eaves: float) -> void:
	var copy := node.duplicate() as Node3D
	copy.visible = true
	_debris.add_child(copy)
	var ground := node.position.y
	var fall := func(t: float) -> void:
		var flat := 1.0 - 0.85 * smoothstep(0.7, 1.0, t)
		copy.scale.y = flat
		copy.position.y = ground - eaves * flat * minf(1.0, pow(t / 0.75, 2.0))
	var tw := copy.create_tween()
	tw.tween_method(fall, 0.0, 1.0, 1.1)
	tw.tween_callback(copy.queue_free)


## Nummer des Dachs, das zu einem Turm oder Hangar gehört, sonst -1.
func _roof_of(p: Dictionary) -> int:
	if LevelData.BUILDINGS.has(p.kind):
		for n in level.walls.size():
			var w := level.walls[n]
			if w.frame and level.blocks[w.index].has("hollow") and absf((w.min.x + w.max.x) / 2.0 - p.x) < 0.1 and absf((w.min.z + w.max.z) / 2.0 - p.z) < 0.1:
				return n
	return -1


## Wie Models.bake, aber ein Netz je Kachel: Auf eines wirken höchstens 32 Lampen, in einem für die ganze Map blieben Hallen dunkel.
func _bake_tiles(scenery: Node3D) -> void:
	var tiles := {}
	for part: Node in scenery.get_children():
		if not part is Node3D:
			continue
		var at: Vector3 = part.position
		var key := Vector2i(floori(at.x / NIGHT_TILE), floori(at.z / NIGHT_TILE))
		if not tiles.has(key):
			tiles[key] = Node3D.new()
			scenery.add_child(tiles[key])
		part.reparent(tiles[key], false)
	for tile: Node3D in tiles.values():
		Models.bake(tile, [], true)


## Kachel, in der herausreißbare Wandstücke zu einem Netz verbunden sind.
const BAY := 16.0
var _bays := {}


func _bay_of(n: int) -> Vector2i:
	var lo: Vector3 = level.walls[n].min
	return Vector2i(floori(lo.x / BAY), floori(lo.z / BAY))


func _bake_bay(key: Vector2i) -> void:
	var bay: Dictionary = _bays[key]
	if bay.node != null:
		bay.node.queue_free()
	var node := Node3D.new()
	add_child(node)
	var boxes := Node3D.new()
	node.add_child(boxes)
	_batch = Models.Batch.new()
	_masonry = Models.Batch.new()
	for n: int in bay.walls:
		var w := level.walls[n]
		if w.felled and w.frame:
			if w.roof == n and not _falling.has(n):
				_ruin(boxes, n)
		elif w.felled:
			_breach_edge(boxes, n)
		elif w.solid:
			_scars.seed = 1944 + n
			_solid(boxes, w.index, w.min, w.max, level.solid_look[w.index])
		elif w.frame and w.roof == n and _holed(node, boxes, n):
			pass
		elif w.frame and _tops.has(n):
			pass  # Das Dach eines Turms oder Hangars steht für sich.
		elif w.frame:
			_part(boxes, w.max - w.min, (w.min + w.max) / 2.0, _wall_color(w))
			if _wall_color(w) == "corrugated":
				_tin_roof(boxes, w.min, w.max)
			elif level.fine_look and _wall_color(w) == "concrete" and minf(w.max.x - w.min.x, w.max.z - w.min.z) > 4.0:
				_bunker_roof(boxes, w.min, w.max)
		else:
			_wall_field(boxes, w)
	_batch.commit(node)
	_masonry.commit(node, Models.brick_material())
	Models.bake(boxes, [], true)
	bay.node = node
	for n: int in bay.walls:
		_glaze(node, n)


## Zeichnet ein Dach, in dem schon Felder fehlen; false, wenn es heil ist. Dann gilt das normale Aussehen.
func _holed(node: Node3D, boxes: Node3D, roof: int) -> bool:
	collapse.level = level
	var w := level.walls[roof]
	var color := _wall_color(w)
	var broken := collapse.broken(roof, color, _falling)
	if _tops.has(roof) and _tops[roof].has_node("Dach"):
		_tops[roof].get_node("Dach").visible = broken == null
	if broken == null:
		return false
	node.add_child(broken)
	if not _tops.has(roof):
		var gaps := collapse.gaps(collapse.ceiling(roof))
		if color == "corrugated":
			_tin_roof(boxes, w.min, w.max, gaps)
		elif level.fine_look and color == "concrete" and minf(w.max.x - w.min.x, w.max.z - w.min.z) > 4.0:
			_roof_pipes(boxes, w.min, w.max, gaps)
	return true


## Ein Wandfeld mit seinem Anteil an den Fenstern, die sich etwa alle 3,5 m über die ganze Wand verteilen.
func _wall_field(parent: Node3D, w: Dictionary) -> void:
	var size: Vector3 = w.max - w.min
	var c: Vector3 = (w.min + w.max) / 2.0
	var mat: int = level.blocks[w.index].material
	_part(parent, size, c, _look(mat))
	if level.fine_look and mat in [0, 7]:
		_wall_trim(parent, w, size, c, mat)
	if level.windows and mat in LevelData.WINDOW_WALLS and LevelData.window_bay(w.bay, w.bays):
		_open_window(parent, w, size, c)
	if level.windows or not mat in [2, 8, ADOBE] or w.width < 3.5:  # sonst nur aufgemalte Scheiben
		return
	var axis := 0 if size.x >= size.z else 2
	var start: float = LevelData.WALL_POST + w.bay * size[axis]
	var count := int(w.width / 3.5)
	for k in count:
		var middle: float = (k + 0.5) / count * w.width
		var from := maxf(middle - 0.65, start)
		var to := minf(middle + 0.65, start + size[axis])
		if to - from < 0.02:
			continue
		var pane := Vector3(size.x + 0.1, 0.9, size.z + 0.1)
		pane[axis] = to - from
		var at := Vector3(c.x, w.base + 1.9, c.z)
		at[axis] = w.min[axis] + (from + to) / 2.0 - start
		_window(parent, pane, at, axis, from <= middle - 0.64, to >= middle + 0.64)


func _wall_color(w: Dictionary) -> String:
	if w.solid:
		return {SLAB: "slab", FACADE: "facade", BRICK: "brick", STONE: "church"}[int(level.solid_look[w.index].material)]
	return _look(level.blocks[w.index].material)


## Maps mit Flugzeughallen: Blech ist dort Wellblech, die Bahnen sind aus Betonplatten.
func _has_halls() -> bool:
	return level.props.any(func(p: Dictionary) -> bool: return p.kind == "hangar")


func _look(mat: int) -> String:
	return "corrugated" if mat == 11 and _has_halls() else BOX_COLORS[mat]


func _over_gap(gaps: Array[Rect2], x: float, z: float) -> bool:
	return gaps.any(func(r: Rect2) -> bool: return r.grow(0.2).has_point(Vector2(x, z)))


## Blechdach: Traufe und Lüfter; gehört zum Dachstück und fällt mit ihm.
func _tin_roof(parent: Node3D, lo: Vector3, hi: Vector3, gaps: Array[Rect2] = []) -> void:
	var c := (lo + hi) / 2.0
	var size := hi - lo
	for side: float in [-1.0, 1.0]:
		Models.box(parent, Vector3(size.x + 0.3, 0.22, 0.18), Vector3(c.x, hi.y - 0.06, c.z + side * (size.z / 2.0 + 0.06)), "iron")
		Models.box(parent, Vector3(0.18, 0.22, size.z + 0.3), Vector3(c.x + side * (size.x / 2.0 + 0.06), hi.y - 0.06, c.z), "iron")
		var along := Vector3(side * size.x * 0.28, 0, 0) if size.x >= size.z else Vector3(0, 0, side * size.z * 0.28)
		if _over_gap(gaps, c.x + along.x, c.z + along.z):
			continue
		Models.box(parent, Vector3(0.7, 0.5, 0.7), Vector3(c.x, hi.y + 0.25, c.z) + along, "steel")
		Models.box(parent, Vector3(1.0, 0.12, 1.0), Vector3(c.x, hi.y + 0.56, c.z) + along, "iron")


## Fenster in einer Wand: Scheibe, Rahmen und Fensterbank; `axis` ist die Laufrichtung der Wand. Liegt es auf einer
## Feldgrenze, zeichnet jedes Feld seinen Teil, und der seitliche Rahmen steht nur am echten Rand (`left`, `right`).
func _window(parent: Node3D, pane: Vector3, at: Vector3, axis: int, left: bool, right: bool) -> void:
	Models.box(parent, pane, at, "dark")
	var deep := pane + Vector3(0.08, 0, 0.08)
	var wide: float = pane[axis]
	for side: float in [-1.0, 1.0]:
		if left if side < 0.0 else right:
			var post := deep
			post[axis] = 0.1
			var shift := Vector3.ZERO
			shift[axis] = side * (wide / 2.0 - 0.05)
			Models.box(parent, post, at + shift, "wood")
		var beam := deep
		beam[axis] = wide
		beam.y = 0.1
		Models.box(parent, beam, at + Vector3(0, side * pane.y / 2.0, 0), "wood")
	var sill := deep + Vector3(0.2, 0, 0.2)
	sill[axis] = wide
	sill.y = 0.1
	Models.box(parent, sill, at - Vector3(0, pane.y / 2.0 + 0.1, 0), "concrete")


## Rand eines Lochs: gezackte Reste am Sturz und an stehenden Nachbarn, Schutt am Boden. Nur Optik, nichts davon hält auf.
func _breach_edge(parent: Node3D, n: int) -> void:
	var w := level.walls[n]
	var color := _wall_color(w)
	var axis := 0 if w.max.x - w.min.x >= w.max.z - w.min.z else 2
	var length: float = w.max[axis] - w.min[axis]
	var c: Vector3 = (w.min + w.max) / 2.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 77 + n
	var foot: float = w.min.y if w.solid else w.base
	# Schutt liegt nur, wo darunter etwas trägt.
	if not _falling.has(n) and (not w.solid or level.floor_at(c.x, c.z, foot) > foot - 0.1):
		for k in 3:
			var size := Vector3(rng.randf_range(0.25, 0.6), rng.randf_range(0.12, 0.3), rng.randf_range(0.25, 0.6))
			var at := Vector3(c.x, foot + size.y / 2.0, c.z)
			at[axis] += rng.randf_range(-0.45, 0.45) * length
			at[2 - axis] += rng.randf_range(-0.8, 0.8)
			Models.box(parent, size, at, color if k % 2 == 0 else "rubble").rotation.y = rng.randf() * TAU
	if w.get("width", 9.0) < 1.0 or w.roof >= 0 and level.walls[w.roof].felled:
		return  # Pfosten und Schaftblöcke haben keinen Rand. Eingestürzt: Es steht nichts mehr, woran Zacken hängen könnten.
	var tooth := func(along: float, y: float, wide: float, tall: float) -> void:
		var size := Vector3(0.44, tall, 0.44)
		size[axis] = wide
		var at := Vector3(c.x, y, c.z)
		at[axis] = along
		Models.box(parent, size, at, color)
	# Zacken entlang der Oberkante, bei Etagen auch der Unterkante, soweit dort noch Wand steht
	var top: float = w.max.y
	if level.windows and not w.solid and level.blocks[w.index].material in LevelData.WINDOW_WALLS and LevelData.window_bay(w.bay, w.bays):
		top = w.base + LevelData.WINDOW_HIGH  # Über der Brüstung ist das Fenster, die Zacken hängen am Sturz darüber.
	for up: int in ([1, -1] if w.solid else [1]):
		var edge: float = top if up > 0 else w.min.y
		if w.solid and not _wall_stands(Vector3(c.x, edge + up * 0.1, c.z)):
			continue
		var x: float = w.min[axis]
		while x < w.max[axis] - 0.1:
			var wide := minf(rng.randf_range(0.2, 0.5), w.max[axis] - x)
			var tall := rng.randf_range(0.0, 0.32)
			if tall > 0.08:
				tooth.call(x + wide / 2.0, edge - up * tall / 2.0, wide, tall)
			x += wide
	for side: int in [-1, 1]:
		if w.solid:
			var beside := c
			beside[axis] += side * (length / 2.0 + 0.1)
			if not _wall_stands(beside):
				continue
		else:
			var next: int = w.bay + side
			if next >= 0 and next < w.bays and level.walls[n + side].felled:
				continue
		var y := foot
		while y < w.max.y - 0.1:
			var tall := minf(rng.randf_range(0.2, 0.5), w.max.y - y)
			var wide := rng.randf_range(0.0, 0.34)
			if wide > 0.08:
				tooth.call(w.min[axis] + wide / 2.0 if side < 0 else w.max[axis] - wide / 2.0, y + tall / 2.0, wide, tall)
			y += tall


## Trümmer eines eingestürzten Hauses: Dachstücke dort, wo sie aufschlugen (collapse.gd), und Brocken, flach genug zum Darüberlaufen. Nur Optik.
func _ruin(parent: Node3D, n: int) -> void:
	var w := level.walls[n]
	var size: Vector3 = w.max - w.min
	var c: Vector3 = (w.min + w.max) / 2.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 991 + n
	var area := size.x * size.z
	parent.get_parent().add_child(collapse.ruin(_collapse_plan(n)))
	for k in clampi(int(area / 5.0), 8, 60 if area < 900.0 else 140):
		var lump := Vector3(rng.randf_range(0.3, 0.8), rng.randf_range(0.2, 0.45), rng.randf_range(0.3, 0.8))
		var at := Vector3(c.x + rng.randf_range(-0.52, 0.52) * size.x, 0, c.z + rng.randf_range(-0.52, 0.52) * size.z)
		at.y = level.height(at.x, at.z) + lump.y * 0.4
		Models.box(parent, lump, at, "rubble" if k % 3 == 0 else "stone").rotation = Vector3(rng.randf_range(-0.3, 0.3), rng.randf() * TAU, 0)
	# Umgekippte Wandstücke rund um den Grundriss
	for k in clampi(int((size.x + size.z) / 3.0), 4, 16):
		var side := rng.randi_range(0, 3)
		var along := rng.randf_range(-0.45, 0.45)
		var at := Vector3(c.x + (along * size.x if side < 2 else (side * 2 - 5) * (size.x * 0.5 + 0.5)), 0, c.z + (along * size.z if side >= 2 else (side * 2 - 1) * (size.z * 0.5 + 0.5)))
		at.y = level.height(at.x, at.z) + rng.randf_range(0.1, 0.22)
		var slab := Vector3(rng.randf_range(0.9, 1.8), 0.24, rng.randf_range(0.8, 1.5))
		Models.box(parent, slab, at, _ruin_wall(n)).rotation = Vector3(rng.randf_range(-0.2, 0.2), rng.randf() * TAU, rng.randf_range(-0.2, 0.2))


## Farbe der Wände unter Dach `roof`
func _ruin_wall(roof: int) -> String:
	for w in level.walls:
		if w.roof == roof:
			return _wall_color(w)
	return "stone"


## Merkt gerade gefallene Teile eingestürzter Häuser: Ihre Trümmer erscheinen erst beim Aufschlag.
func hold_ruins(walls: PackedInt32Array) -> void:
	var held := PackedInt32Array()
	_break_roofs(walls)
	for n in walls:
		var w := level.walls[n]
		if w.has("panel"):
			continue
		if w.felled and w.roof >= 0 and level.walls[w.roof].felled:
			_falling[n] = true
			if w.roof == n:  # Die Dachstücke bleiben als Trümmer liegen, sobald das letzte unten ist.
				after(_collapse_plan(n).length, func() -> void:
					_falling.erase(n)
					refresh_walls(PackedInt32Array([n])))
			else:
				held.append(n)
	if held.is_empty():
		return
	after(0.75, func() -> void:
		for n in held:
			_falling.erase(n)
		refresh_walls(held))


## Löcher, die im Dach waren, bevor das Haus einstürzte: Dach → Grundrisse
var _gaps := {}


## Herausgebrochene Dachfelder stehender Häuser fallen hinein; liegen bleiben sie nach dem Aufschlag.
func _break_roofs(walls: PackedInt32Array) -> void:
	collapse.level = level
	var fresh := {}
	for n in walls:
		var w := level.walls[n]
		if w.has("panel") and w.felled and not level.walls[w.roof].felled:
			fresh.get_or_add(w.roof, []).append(n)
	for roof: int in fresh:
		_gaps[roof] = collapse.gaps(collapse.ceiling(roof))
		var color := _wall_color(level.walls[roof])
		var plan := {"pieces": [], "tower": false, "length": 0.0}
		for n: int in fresh[roof]:
			var p := collapse.panel_piece(n, color)
			plan.pieces.append(p)
			plan.length = maxf(plan.length, p.start + p.secs)
			_falling[n] = true
		collapse.play(_debris, plan, null)
		after(plan.length, func() -> void:
			for n: int in fresh[roof]:
				_falling.erase(n)
			refresh_walls(PackedInt32Array([roof])))


## Ruft `what` in `secs` Sekunden auf, solange der Einsturz bis dahin nicht verworfen ist.
func after(secs: float, what: Callable) -> void:
	_debris.create_tween().tween_callback(what).set_delay(secs)


## Die Häuser stehen wieder: laufende Einstürze samt fallender Teile verwerfen.
func drop_collapses() -> void:
	_falling.clear()
	_gaps.clear()
	_debris.free()
	_debris = Node3D.new()
	add_child(_debris)


## Pläne für Dächer und Türme, siehe collapse.gd
var collapse := preload("res://scripts/collapse.gd").new()


func _collapse_plan(roof: int) -> Dictionary:
	collapse.level = level
	return collapse.plan(roof, _wall_color(level.walls[roof]), _tops.get(roof))


## Einsturz eines Dachs oder Turms. Kippt ein Turm um, kommt zurück, wohin seine Spitze fällt, sonst der Nullvektor.
func drop_roof(roof: int) -> Vector3:
	var plan := _collapse_plan(roof)
	var gaps: Array[Rect2] = []
	gaps.assign(_gaps.get(roof, []))
	collapse.play(_debris, plan, _tops.get(roof), gaps)
	for node: Node3D in _fittings.get(roof, []):
		if node.has_meta("eaves"):
			_drop_loft(node, node.get_meta("eaves"))
	return plan.tip


## Sekunden, bis ein einstürzendes Dach oder ein Turm am Boden aufschlägt
func crash_time(roof: int) -> float:
	return _collapse_plan(roof).crash


## Ein Wandstück eines einstürzenden Hauses kippt nach außen.
func drop_wall(n: int) -> void:
	var part := level.walls[n]
	if part.has("panel"):
		return  # Das Dach fällt als Ganzes, siehe drop_roof.
	if part.frame and _tops.has(part.roof) and part.max.y - part.min.y > 10.0:
		return  # Der Schaft fällt mit der Kanzel, siehe collapse.gd.
	var house := level.walls[part.roof]
	var middle: Vector3 = (house.min + house.max) / 2.0
	var span: Vector3 = part.max - part.min
	var foot := Vector3((part.min.x + part.max.x) / 2.0, part.min.y, (part.min.z + part.max.z) / 2.0)
	var out := Vector3(signf(foot.x - middle.x), 0, 0) if span.x < span.z else Vector3(0, 0, signf(foot.z - middle.z))
	if out == Vector3.ZERO:
		out = Vector3.RIGHT
	var lean := Vector3.UP.cross(out) * randf_range(1.35, 1.6)
	_drop(span, _wall_color(part), foot, Vector3(0, span.y / 2.0, 0), lean, randf_range(0.1, 0.3), randf_range(0.6, 0.85))


## Ein fallendes Bauteil: dreht sich um `at`, sein Mittelpunkt liegt um `middle` daneben.
func _drop(size: Vector3, color: String, at: Vector3, middle: Vector3, lean: Vector3, delay: float, secs: float) -> void:
	var piece := Node3D.new()
	piece.position = at
	Models.box(piece, size, middle, color)
	Models.bake(piece, [], true)
	_debris.add_child(piece)
	var ground := level.height(at.x, at.z) + (size.y / 2.0 if middle == Vector3.ZERO else minf(size.x, size.z) / 2.0)
	var fall := func(t: float) -> void:
		piece.position.y = lerpf(at.y, minf(at.y, ground), t * t)
		var turn := lean * t * t
		piece.basis = Basis.IDENTITY if turn.length() < 0.001 else Basis(turn.normalized(), turn.length())
	var tw := piece.create_tween()
	tw.tween_interval(delay)
	tw.tween_method(fall, 0.0, 1.0, secs)
	tw.tween_interval(randf_range(0.9, 1.6))
	tw.tween_property(piece, "position:y", ground - 0.7, 0.9)
	tw.tween_callback(piece.queue_free)


func _wall_stands(at: Vector3) -> bool:
	for k in level._solids_near(at.x, at.z):
		if AABB(level.solid_min[k], level.solid_max[k] - level.solid_min[k]).has_point(at):
			return true
	return false


## Zeichnet die Kacheln der geänderten Wandstücke neu.
func refresh_walls(changed: PackedInt32Array) -> void:
	var keys := {}
	var all := changed.duplicate()
	for n in changed:
		# Fällt das Dach, verlieren auch Löcher aus früheren Paketen und Treffern ihren Rand.
		if level.walls[n].roof == n:
			for k in level.walls.size():
				if level.walls[k].roof == n:
					all.append(k)
		elif level.walls[n].has("panel"):
			all.append(level.walls[n].roof)
	for n in all:
		if _tops.has(n):
			_tops[n].visible = not level.walls[n].felled
		if _fittings.has(n):
			_update_fittings(n)
		# Der Rand eines Lochs hängt vom Nachbarn ab, und der kann in der nächsten Kachel liegen.
		for near: Vector3 in [level.walls[n].min - Vector3(0.6, 0, 0.6), level.walls[n].max + Vector3(0.6, 0, 0.6), level.walls[n].min]:
			var key := Vector2i(floori(near.x / BAY), floori(near.z / BAY))
			if _bays.has(key):
				keys[key] = true
	for key: Vector2i in keys:
		_bake_bay(key)


## Brocken fliegen aus der Wand und verschwinden nach kurzer Zeit.
func scatter_wall(n: int) -> void:
	var w := level.walls[n]
	if w.has("panel"):
		return  # Dachstücke fallen ins Haus, siehe _break_roofs.
	var size: Vector3 = w.max - w.min
	for k in 3:
		var from := Vector3(randf_range(w.min.x, w.max.x), randf_range(maxf(w.min.y, w.max.y - 2.6), w.max.y), randf_range(w.min.z, w.max.z))
		var chunk := Models.box(self, Vector3.ONE * randf_range(0.18, 0.42), from, _wall_color(w))
		var out := Vector3(randf_range(-1.5, 1.5), 0, randf_range(-1.5, 1.5))
		out[2 if size.x >= size.z else 0] *= 2.5
		var ground: float = (level.floor_at(from.x + out.x * 0.5, from.z + out.z * 0.5, w.min.y) if w.solid else w.base) + 0.12
		var spin := Vector3(randf_range(-9, 9), randf_range(-9, 9), randf_range(-9, 9))
		var fly := func(t: float) -> void:
			chunk.position = Vector3(from.x + out.x * t, maxf(from.y + 2.5 * t - 7.0 * t * t, ground), from.z + out.z * t)
			chunk.rotation = spin * minf(t, 0.8)
		var tw := chunk.create_tween()
		tw.tween_method(fly, 0.0, 1.0, 1.0)
		tw.tween_interval(1.5)
		tw.tween_property(chunk, "scale", Vector3.ONE * 0.01, 0.4)
		tw.tween_callback(chunk.queue_free)


## Bauteil einer Map mit Etagen. Wände und Decken sind zur Raumseite dunkel verkleidet.
func _solid(scenery: Node3D, index: int, lo: Vector3, hi: Vector3, look: Dictionary) -> void:
	if look.side == "c":
		return  # Kollision zu einem Bauteil, das als deco gezeichnet wird
	var size := hi - lo
	var c := (lo + hi) / 2.0
	match int(look.material):
		FACADE, BRICK, STONE:
			var skin := 0.1
			var inner_lo := lo
			var inner_hi := hi
			match look.side:
				"n":
					lo.z += skin
					inner_hi.z = lo.z
				"s":
					hi.z -= skin
					inner_lo.z = hi.z
				"w":
					lo.x += skin
					inner_hi.x = lo.x
				"o":
					hi.x -= skin
					inner_lo.x = hi.x
			var outside := _masonry if int(look.material) == BRICK else _batch
			outside.box(hi - lo, (lo + hi) / 2.0, {FACADE: "facade", BRICK: "brick", STONE: "church"}[int(look.material)])
			if look.side != "":
				_batch.box(inner_hi - inner_lo, (inner_lo + inner_hi) / 2.0, "wall_in")
				var out: Vector3 = {"n": Vector3.BACK, "s": Vector3.FORWARD, "w": Vector3.RIGHT, "o": Vector3.LEFT}[look.side]
				_bullet_holes(lo, hi, out, int(look.material), [])
		SLAB:
			if size.y > 1.0:
				_batch.box(size, c, "slab" if look.side == "" else "wall_in")
			else:
				_batch.box(size - Vector3(0, 0.05, 0), c + Vector3(0, 0.025, 0), "slab")
				_batch.box(Vector3(size.x, 0.05, size.z), Vector3(c.x, lo.y + 0.025, c.z), "ceiling" if lo.y > 2.5 else "slab")
		TILE:
			_batch.box(size, c, "tile")
		STEP:
			_indoors().box(size, c, "slab")
		TOOTH:
			Models.frustum(scenery, Vector3(size.x * 1.15, size.y, size.z * 1.15), 0.55, c, "block")
		HEDGEHOG:
			_hedgehogs.append(Transform3D(Basis(Vector3.UP, deg_to_rad(look.side.to_int())), Vector3(c.x, lo.y + 0.95, c.z)))
		RUBBLE:
			var stone := Models.frustum(scenery, Vector3(size.x * 1.15, size.y, size.z * 1.15), 0.62, c, "rubble")
			stone.basis = Basis(Vector3.UP, index * 0.37) * stone.basis
		HOUSE:
			_house(index, lo, hi)
		STALL:
			_batch.box(Vector3(size.x, 0.125, size.z), Vector3(c.x, hi.y - 0.0625, c.z), "linen")
			_batch.box(Vector3(size.x - 0.2, size.y - 0.125, size.z - 0.2), c - Vector3(0, 0.0625, 0), "wood")
		SANDBAG:
			_batch.box(size, c, "sandbag")
		WRECK:  # Drehung in Grad, je volle Umdrehung mehr das nächste Zerstörungsbild
			var turn: int = look.side.to_int()
			var tank := TankWreck.build(turn / 360)
			tank.position = Vector3(c.x, lo.y, c.z)
			tank.rotation.y = deg_to_rad(turn % 360)
			if level.has_grid():
				tank.transform = _on_slope(c, tank.basis.x, 4.4, 6.0)
			add_child(TankWreck.scorch(tank.position, level.height if level.has_grid() else func(_x: float, _z: float) -> float: return lo.y))
			add_child(tank)
		POOL:  # Wasserfläche über dem Meeresspiegel, etwa ein Stausee
			var sheet := PlaneMesh.new()
			sheet.size = Vector2(size.x, size.z)
			sheet.material = preload("res://scripts/lake.gd").material()
			var pool := MeshInstance3D.new()
			pool.mesh = sheet
			pool.position = Vector3(c.x, hi.y, c.z)
			pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(pool)
		POST:
			_indoors().box(size, c, "wood")
		SHIP_HULL:  # unter der Wasserlinie rot, darüber dunkel mit hellem Streifen
			var sea := clampf(1.0, lo.y, hi.y)
			if sea > lo.y:
				_batch.box(Vector3(size.x, sea - lo.y, size.z), Vector3(c.x, (lo.y + sea) / 2.0, c.z), "ship_red")
			if hi.y > sea:
				_batch.box(Vector3(size.x, hi.y - sea, size.z), Vector3(c.x, (hi.y + sea) / 2.0, c.z), "ship_blue")
		SHIP_DECK:
			_batch.box(size, c, "ship_deck")
		SHIP_CABIN:
			_batch.box(size, c, "white")
		SHIP_STEEL:
			_batch.box(size, c, "steel")
		SHIP_ENGINE:
			_ship_engine(lo, hi)
		SHIP_GRATE:
			_batch.box(size, c, "steel")
			_batch.box(Vector3(size.x + 0.04, 0.08, size.z + 0.04), Vector3(c.x, hi.y - 0.1, c.z), "yellow")
		SHIP_RAIL:
			_ship_rail(lo, hi)
		SHIP_CARGO:
			_ship_cargo(lo, hi, look.side.to_int())
		SHIP_PANEL:
			_batch.box(size, c, "ship_panel")
		SHIP_LAMP:
			Models.box(scenery, size, c, "white", true)
		SHIP_GLASS:
			Models.box(scenery, size, c, "pane")
		SHIP_FUNNEL:
			_batch.box(size, c, "dark")
			_batch.box(Vector3(size.x + 0.1, size.y * 0.35, size.z + 0.1), c + Vector3(0, size.y * 0.1, 0), "cont_orange")
		BUNKER:
			_bunker_box(lo, hi, "concrete")
		PLATE:
			_bunker_box(lo, hi, "steel")
		TURF:
			_batch.box(size, c, "turf")
		LAMP:
			Models.box(scenery, size, c, "white", true)
			if size.y < 0.2:  # Deckenleuchte; Bildschirme leuchten nur selbst
				# Nachts fehlt das Umgebungslicht
				_ceiling_light(self, c - Vector3(0, 0.6, 0), 5.0 if level.night else 2.4).light_cull_mask &= ~GROUND_LAYER
		NEST:
			_nest(Vector3(c.x, lo.y, c.z), deg_to_rad(look.side.to_float()))
		_:
			# Lieber falsch gefärbt als eine unsichtbare Wand
			_batch.box(size, c, "facade")


## Schiffsdiesel: Block mit Zylinderköpfen, Handläufen und Wartungsklappen.
func _ship_engine(lo: Vector3, hi: Vector3) -> void:
	var size := hi - lo
	var c := (lo + hi) / 2.0
	_batch.box(Vector3(size.x, size.y - 0.6, size.z), c - Vector3(0, 0.3, 0), "ship_green")
	_batch.box(Vector3(size.x + 0.1, 0.4, size.z + 0.1), Vector3(c.x, lo.y + 0.2, c.z), "dark")
	var n := maxi(1, roundi(size.x / 1.6))
	for i in n:
		var x := lo.x + (i + 0.5) * size.x / n
		_batch.box(Vector3(1.0, 0.6, size.z * 0.7), Vector3(x, hi.y - 0.3, c.z), "steel")
		_batch.box(Vector3(0.8, 0.8, size.z + 0.08), Vector3(x, lo.y + 1.3, c.z), "ship_panel")
	_batch.box(Vector3(size.x, 0.12, size.z + 0.16), Vector3(c.x, lo.y + 2.3, c.z), "brass")


## Schanzkleid: Blech mit hellem Handlauf.
func _ship_rail(lo: Vector3, hi: Vector3) -> void:
	var size := hi - lo
	var c := (lo + hi) / 2.0
	_batch.box(size - Vector3(0, 0.1, 0), c - Vector3(0, 0.05, 0), "ship_blue")
	_batch.box(Vector3(size.x + 0.06, 0.1, size.z + 0.06), Vector3(c.x, hi.y - 0.05, c.z), "white")


## Containerstapel an Deck oder im Laderaum; die Farbe wechselt je Lage, darunter bleibt der Lukenrand sichtbar.
func _ship_cargo(lo: Vector3, hi: Vector3, tint: int) -> void:
	const TINTS := ["cont_red", "cont_blue", "cont_green", "cont_orange"]
	const HIGH := 2.625
	var size := hi - lo
	var c := (lo + hi) / 2.0
	var layers := maxi(1, int(size.y / HIGH))
	var foot := size.y - layers * HIGH
	if foot > 0.01:
		_batch.box(Vector3(size.x, foot, size.z), Vector3(c.x, lo.y + foot / 2.0, c.z), "steel")
	var along := size.x > size.z
	for k in layers:
		var y := lo.y + foot + k * HIGH
		var color: String = TINTS[(tint + k) % TINTS.size()]
		_batch.box(Vector3(size.x - 0.06, HIGH, size.z - 0.06), Vector3(c.x, y + HIGH / 2.0, c.z), color)
		_batch.box(Vector3(size.x, 0.12, size.z), Vector3(c.x, y + HIGH - 0.08, c.z), "dark")  # knapp unter dem Dach, sonst flimmern beide Flächen
		_batch.box(Vector3(size.x, 0.12, size.z), Vector3(c.x, y + 0.06, c.z), "dark")
		var ribs := int(maxf(size.x, size.z) / 1.0)
		for i in ribs:
			var u := (i + 0.5) / ribs - 0.5
			_batch.box(Vector3(0.4, HIGH - 0.4, size.z) if along else Vector3(size.x, HIGH - 0.4, 0.4),
				Vector3(c.x + (u * size.x if along else 0.0), y + HIGH / 2.0, c.z + (0.0 if along else u * size.z)), color)


## Quader an den Rändern der Bunkerstücke zerteilt zeichnen.
## Stufen und Kisten: Nachts brauchen auch sie kleine Netze, sonst reichen die acht Lampen je Netz nicht bis zu ihnen.
func _indoors() -> Models.Batch:
	return _bunker if level.night else _batch


func _bunker_box(lo: Vector3, hi: Vector3, color: String) -> void:
	var x := lo.x
	while x < hi.x:
		var x1 := minf(hi.x, (floorf(x / BUNKER_CELL) + 1.0) * BUNKER_CELL)
		var z := lo.z
		while z < hi.z:
			var z1 := minf(hi.z, (floorf(z / BUNKER_CELL) + 1.0) * BUNKER_CELL)
			var a := Vector3(x, lo.y, z)
			var b := Vector3(x1, hi.y, z1)
			_bunker.box(b - a, (a + b) / 2.0, color)
			z = z1
		x = x1


## Tschechenigel aus drei Winkeleisen, die paarweise senkrecht stehen. Im gekippten System
## liegen sie auf den Achsen; jeder Arm ist derselbe Bausatz, nur mit vertauschten Achsen.
func _hedgehog(parent: Node3D) -> void:
	var axes: Array[Vector3] = []
	for arm in 3:
		var a := deg_to_rad(arm * 120.0)
		axes.append(Vector3(cos(a) * sqrt(2.0 / 3.0), sqrt(1.0 / 3.0), -sin(a) * sqrt(2.0 / 3.0)))
	var root := Models.pivot(parent, Vector3.ZERO)
	root.basis = Basis(axes[0], axes[1], axes[2])
	for arm: Basis in [Basis.IDENTITY, Basis(Vector3.UP, Vector3.BACK, Vector3.RIGHT), Basis(Vector3.BACK, Vector3.RIGHT, Vector3.UP)]:
		var part := Models.pivot(root, arm * Vector3(0.1, 0, 0))
		part.basis = arm
		# L-Profil: zwei Schenkel über die ganze Länge
		Models.box(part, Vector3(0.32, 3.1, 0.05), Vector3(0, 0, -0.135), "corten")
		Models.box(part, Vector3(0.05, 3.1, 0.32), Vector3(-0.135, 0, 0), "corten_dark")
		# Knotenblech mit Nieten, die auf beiden Seiten herausstehen
		Models.box(part, Vector3(0.05, 0.85, 0.85), Vector3(0.05, 0, 0), "corten_dark").rotation.x = 0.35
		for rivet: Vector2 in [Vector2(-0.24, -0.1), Vector2(-0.24, 0.1), Vector2(0.24, -0.1), Vector2(0.24, 0.1), Vector2(0.0, 0.3), Vector2(0.0, -0.3)]:
			Models.box(part, Vector3(0.13, 0.055, 0.055), Vector3(0.05, rivet.x, rivet.y), "rust")


## Lose Rolle Stacheldraht, die um einen Igel hängt.
func _barbed_wire(parent: Node3D) -> void:
	var wire := Models.pivot(parent, Vector3(0, 0.1, 0))
	wire.rotation = Vector3(0.35, 0, 0.2)
	var points: Array[Vector3] = []
	for i in 29:
		var a := i * TAU / 14.0
		var r := 0.95 + 0.09 * sin(i * 2.3)
		points.append(Vector3(cos(a) * r, sin(a) * r * 0.8, 0.12 * sin(i * 1.1) + i * 0.012))
	for i in 28:
		var step := points[i + 1] - points[i]
		var basis_along := Basis.looking_at(step.normalized(), Vector3.BACK)
		Models.box(wire, Vector3(0.022, 0.022, step.length() + 0.01), (points[i] + points[i + 1]) / 2.0, "iron").basis = basis_along
		Models.box(wire, Vector3(0.13, 0.016, 0.016), points[i], "iron").rotation = Vector3(0, i * 0.9, i * 1.3)


## Alle Igel sind gleich: ein Mesh, an jeder Stelle gedreht gezeichnet. Jeder dritte trägt Draht.
func _place_hedgehogs() -> void:
	if level.blender_look:
		for at in _hedgehogs:
			_put("igel", at)
		return
	if _hedgehogs.is_empty():
		return
	var wired: Array[Transform3D] = []
	for i in range(0, _hedgehogs.size(), 3):
		wired.append(_hedgehogs[i])
	_place_many(_hedgehog, _hedgehogs)
	_place_many(_barbed_wire, wired)


## Zeichnet das Modell, das `make` baut, als ein Mesh an allen Stellen.
func _place_many(make: Callable, spots: Array[Transform3D]) -> void:
	if spots.is_empty():
		return
	var model := Node3D.new()
	make.call(model)
	Models.bake(model, [], level.fine_look)
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.mesh = (model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
	many.instance_count = spots.size()
	for i in many.instance_count:
		many.set_instance_transform(i, spots[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = many
	add_child(node)
	model.free()


## Lage auf dem Gelände: `along` ist die eigene x-Achse mit der Spannweite `width`, quer dazu wird bei
## `depth` > 0 ebenfalls geneigt.
func _on_slope(at: Vector3, along: Vector3, width: float, depth := 0.0) -> Transform3D:
	var ground := func(p: Vector3) -> Vector3:
		return Vector3(p.x, level.height(p.x, p.z), p.z)
	var across := along.cross(Vector3.UP)
	var side: Vector3 = ground.call(at + along * width / 2.0) - ground.call(at - along * width / 2.0)
	var back := across
	if depth > 0.0:
		back = ground.call(at + across * depth / 2.0) - ground.call(at - across * depth / 2.0)
	var up := back.cross(side).normalized()
	var x := side.normalized()
	return Transform3D(Basis(x, up, x.cross(up)), ground.call(at))


const WIRE_SPAN := 2.0
## Ein Feld Stacheldrahtverhau: schiefe Pfosten an beiden Enden, dazwischen eine Drahtwendel und drei Spanndrähte.
func _wire_fence(parent: Node3D) -> void:
	for end: float in [-1.0, 1.0]:
		var post := Models.box(parent, Vector3(0.1, 1.35, 0.1), Vector3(end * WIRE_SPAN / 2.0, 0.45, 0), "wood")
		post.rotation = Vector3(0.06, 0.3, 0.07)
	var strand := func(from: Vector3, to: Vector3) -> void:
		var step := to - from
		Models.box(parent, Vector3(0.024, 0.024, step.length() + 0.01), (from + to) / 2.0, "iron").basis = Basis.looking_at(step.normalized(), Vector3(0.3, 0.2, 0.9).normalized())
	for y: float in [0.28, 0.62, 0.98]:
		strand.call(Vector3(-WIRE_SPAN / 2.0, y, 0), Vector3(WIRE_SPAN / 2.0, y, 0))
	# Drei volle Windungen je Feld, damit die Wendel am nächsten Pfosten anschließt
	var turns := 3
	var steps := 12 * turns
	var last := Vector3.ZERO
	for i in steps + 1:
		var a := TAU * turns * i / steps
		var at := Vector3((float(i) / steps - 0.5) * WIRE_SPAN + 0.16 * sin(a * 2.0), 0.56 + sin(a) * 0.46, cos(a) * 0.34)
		if i > 0:
			strand.call(last, at)
		if i % 2 == 0:  # Stacheln
			Models.box(parent, Vector3(0.14, 0.018, 0.018), at, "iron").rotation = Vector3(0, i * 0.9, i * 1.3)
			Models.box(parent, Vector3(0.018, 0.14, 0.018), at, "iron").rotation = Vector3(i * 0.7, 0, i * 1.1)
		last = at


## MG-Stellung: Bogen aus drei Lagen Sandsäcken, vorn geschlossen und hinten offen. Das MG selbst
## kommt als Geschütz vom Server; die Kollision steht als "c"-Quader in der Map.
func _nest(at: Vector3, yaw: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(at.x * 8.0) + 1944
	for layer in 3:
		var reach := deg_to_rad([102.0, 96.0, 80.0][layer])
		var count: int = [10, 9, 8][layer]
		for i in count:
			var a := yaw + lerpf(-reach, reach, (i + 0.5) / count) + rng.randf_range(-0.03, 0.03)
			var r := 1.9 + rng.randf_range(-0.05, 0.05)
			var spot := at + Vector3(-sin(a) * r, 0.15 + layer * 0.27, -cos(a) * r)
			var turn := Basis.from_euler(Vector3(rng.randf_range(-0.08, 0.08), a + rng.randf_range(-0.12, 0.12), rng.randf_range(-0.07, 0.07)))
			_sacks.append(Transform3D(turn * Basis.from_scale(Vector3(0.76, 0.34, 0.5)), spot))
	# An den Enden sind ein paar Säcke heruntergerutscht.
	for side: float in [-1.0, 1.0]:
		var a := yaw + side * deg_to_rad(112.0)
		_sacks.append(Transform3D(Basis.from_euler(Vector3(0.0, a + 1.2, 0.12 * side)) * Basis.from_scale(Vector3(0.76, 0.3, 0.5)), at + Vector3(-sin(a) * 2.2, 0.14, -cos(a) * 2.2)))


func _place_sacks() -> void:
	if _sacks.is_empty():
		return
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_colors = true
	many.mesh = Models.sack()
	many.instance_count = _sacks.size()
	for i in _sacks.size():
		many.set_instance_transform(i, _sacks[i])
		many.set_instance_color(i, (Models.COLORS.burlap as Color).darkened(0.16 * absf(sin(i * 2.7))))
	var node := MultiMeshInstance3D.new()
	node.multimesh = many
	add_child(node)


## Einschusslöcher auf der Außenseite eines Wandstücks: Garben kleiner Löcher und einzelne
## größere Abplatzungen, unter denen beim Putz die Ziegel liegen. `grid` (Etage, Fensterabstand)
## lässt bei geschlossenen Häusern die Fenster frei.
func _bullet_holes(lo: Vector3, hi: Vector3, out: Vector3, material: int, grid: Array) -> void:
	var u := Vector3(absf(out.z), 0, absf(out.x))
	var size := hi - lo
	var width := size.dot(u)
	var c := (lo + hi) / 2.0 + out * (absf(size.dot(out)) / 2.0)
	var area := width * size.y
	var chip: String = {FACADE: "chip", BRICK: "chip_brick", STONE: "chip_stone"}[material]
	var free := func(a: float, b: float, r: float) -> bool:
		if absf(a) > width / 2.0 - r or absf(b) > size.y / 2.0 - r:
			return false
		if grid.is_empty():
			return true
		var count := int(width / grid[1])
		var pitch := width / count
		var du := absf(fposmod(a + width / 2.0, pitch) - pitch / 2.0)
		var dv := absf(fposmod(b + size.y / 2.0, grid[0]) - 1.75)
		return du > 0.7 + r or dv > 0.75 + r
	var bursts := int(area * 0.1 + _scars.randf())
	for k in bursts:
		var a := _scars.randf_range(-0.5, 0.5) * width
		var b := _scars.randf_range(-0.5, 0.5) * size.y
		if _scars.randf() < 0.3:
			var r := _scars.randf_range(0.25, 0.6)
			if free.call(a, b, r * 1.15):
				var at := c + u * a + Vector3.UP * b
				_batch.splat(at + out * 0.006, out, u, Vector3.UP, r, chip, _scars, 11)
				if material == FACADE:
					_masonry.splat(at + out * 0.012, out, u, Vector3.UP, r * 0.8, chip, _scars, 11)
		var slope := _scars.randf_range(-0.4, 0.4)
		for i in _scars.randi_range(3, 9):
			a += _scars.randf_range(0.12, 0.45)
			b += slope * 0.3 + _scars.randf_range(-0.14, 0.14)
			var r := _scars.randf_range(0.05, 0.1)
			if free.call(a, b, r * 2.0):
				var at := c + u * a + Vector3.UP * b
				_batch.splat(at + out * 0.018, out, u, Vector3.UP, r * 1.7, chip, _scars)
				_batch.splat(at + out * 0.024, out, u, Vector3.UP, r * 0.75, "hole", _scars, 6)


## Nicht betretbares Haus: Fassade mit Fensterreihen, Dachkante und Schornsteinen.
func _house(index: int, lo: Vector3, hi: Vector3) -> void:
	var size := hi - lo
	var c := (lo + hi) / 2.0
	# Jedes vierte geschlossene Haus ist unverputzt
	var brick := index % 4 == 1
	(_masonry if brick else _batch).box(size, c, "facade")
	for out: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
		_bullet_holes(lo, hi, out, BRICK if brick else FACADE, [3.25, 3.5])
	_batch.box(Vector3(size.x + 0.1, 0.5, size.z + 0.1), Vector3(c.x, lo.y + 0.25, c.z), "slab")
	_batch.box(Vector3(size.x + 0.8, 0.7, size.z + 0.8), Vector3(c.x, hi.y + 0.35, c.z), "tile")
	for k in 2:
		_batch.box(Vector3(1.0, 1.8, 1.0), Vector3(c.x + (k - 0.5) * size.x * 0.45, hi.y + 1.5, c.z + (index % 3 - 1) * size.z * 0.2), "tile")
	for storey in int(size.y / 3.25):
		var y := lo.y + storey * 3.25 + 1.75
		for along_x: bool in [true, false]:
			var width := size.x if along_x else size.z
			var count := int(width / 3.5)
			for i in count:
				var u := (i + 0.5) * width / count - width / 2.0
				for side: float in [-1.0, 1.0]:
					if along_x:
						_batch.box(Vector3(1.4, 1.5, 0.06), Vector3(c.x + u, y, c.z + side * (size.z / 2.0 + 0.01)), "interior")
					else:
						_batch.box(Vector3(0.06, 1.5, 1.4), Vector3(c.x + side * (size.x / 2.0 + 0.01), y, c.z + u), "interior")


## Gelände aus dem Höhenraster als ein Mesh; Bodenfarben als grob gerasterte Textur.
func _grid_terrain() -> void:
	# Außen eine Reihe bis zum Horizont, damit man aus der Luft auch jenseits des Kampfgebiets Boden sieht.
	var xs := PackedFloat32Array([level.xmin - HORIZON, level.xmin - BORDER])
	var zs := PackedFloat32Array([level.zmin - HORIZON, level.zmin - BORDER])
	for i in level.grid_nx:
		xs.append(level.grid_origin.x + i * level.grid_cell)
	for i in level.grid_nz:
		zs.append(level.grid_origin.y + i * level.grid_cell)
	xs.append(level.xmax + BORDER)
	zs.append(level.zmax + BORDER)
	xs.append(level.xmax + HORIZON)
	zs.append(level.zmax + HORIZON)
	# Rund um Trichter bleibt ein Quadrat frei, das `_craters` füllt.
	var holes: Array[Rect2] = []
	for c in level.craters:
		var half := c.z * CRATER_REACH
		holes.append(Rect2(c.x - half, c.y - half, half * 2.0, half * 2.0))
		for side: float in [-half, half]:
			if not xs.has(c.x + side):
				xs.append(c.x + side)
			if not zs.has(c.y + side):
				zs.append(c.y + side)
	xs.sort()
	zs.sort()
	var extent := Vector2(level.xmax - level.xmin, level.zmax - level.zmin)
	var points := PackedVector3Array()
	var rounded := PackedVector3Array()  # Normalen je Punkt für `look fein`
	var uvs := PackedVector2Array()
	for z in zs:
		for x in xs:
			points.append(Vector3(x, level.ground(x, z), z))
			if level.fine_look:
				var e := level.grid_cell * 0.6
				rounded.append(Vector3(level.ground(x - e, z) - level.ground(x + e, z), e * 2.0, level.ground(x, z - e) - level.ground(x, z + e)).normalized())
			uvs.append(Vector2((x - level.xmin) / extent.x, (z - level.zmin) / extent.y))
	# Eigene Ecken je Dreieck: kantige Schattierung, passend zu den Blockmodellen.
	var tiles := {}
	var row := xs.size()
	for j in zs.size() - 1:
		for i in row - 1:
			var a := j * row + i
			var middle := Vector2(xs[i] + xs[i + 1], zs[j] + zs[j + 1]) / 2.0
			if holes.any(func(h: Rect2) -> bool: return h.has_point(middle)):
				continue
			var key := Vector2i((middle / NIGHT_TILE).floor()) if level.night else Vector2i.ZERO
			if not tiles.has(key):
				tiles[key] = [PackedVector3Array(), PackedVector3Array(), PackedVector2Array()]
			var tile: Array = tiles[key]
			for t: Array in [[a, a + 1, a + row], [a + 1, a + row + 1, a + row]]:
				var normal := (points[t[2]] - points[t[0]]).cross(points[t[1]] - points[t[0]]).normalized()
				for v: int in t:
					tile[0].append(points[v])
					tile[1].append(rounded[v] if level.fine_look else normal)
					tile[2].append(uvs[v])
	var codes := level.paint
	if not level.lanes.is_empty():  # Bahnen zeichnet der Shader als Strecken, darunter liegt Gras
		codes = level.paint.duplicate()
		for i in codes.size():
			if codes[i] in [97, 119, 121]:  # a, w, y
				codes[i] = 103  # g
	var mat := Models.Surfaces.ground(ImageTexture.create_from_image(_paint_image(codes)), codes, level.paint_size, _has_halls(), level.fine_look, level.lanes, level.pads, [PAINT.a, PAINT.w, PAINT.y], level.asphalt_look)
	for tile: Array in tiles.values():
		var data := []
		data.resize(Mesh.ARRAY_MAX)
		data[Mesh.ARRAY_VERTEX] = tile[0]
		data[Mesh.ARRAY_NORMAL] = tile[1]
		data[Mesh.ARRAY_TEX_UV] = tile[2]
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
		mesh.surface_set_material(0, mat)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.layers = GROUND_LAYER
		add_child(mi)
	_craters(mat, extent)

	if Array(level.grid).min() > 0.0:
		return  # Stadt ohne Wasser; den Rand bilden Häuser
	water = preload("res://scripts/water.gd").new()
	water.setup(level, BORDER)
	add_child(water)
	# Kartenrand als Pfosten
	for i in 33:
		var t := i / 32.0
		var x := lerpf(level.xmin, level.xmax, t)
		var z := lerpf(level.zmin, level.zmax, t)
		for at: Vector2 in [Vector2(x, level.zmin), Vector2(x, level.zmax), Vector2(level.xmin, z), Vector2(level.xmax, z)]:
			var y := level.ground(at.x, at.y)
			for look in level.decos:  # im Stausee ragen sie aus dem Wasser
				if look.material == POOL and at.x > look.min.x and at.x < look.max.x and at.y > look.min.z and at.y < look.max.z:
					y = maxf(y, look.max.y - 1.4)
			if y > 0.0:
				Models.box(self, Vector3(0.3, 2.0, 0.3), Vector3(at.x, y + 1.0, at.y), "roof")


## Granattrichter: Mulde aus aufgerissener Erde, darum rußgeschwärzte Straße und Asphaltbrocken.
func _craters(road: Material, extent: Vector2) -> void:
	if level.craters.is_empty():
		return
	const AROUND := 32
	const RINGS := [0.0, 0.3, 0.55, 0.78, 0.94, 1.08, 1.25, 1.5, 1.85]
	const INNER := 5
	var rng := RandomNumberGenerator.new()
	rng.seed = 1916
	var soil := SurfaceTool.new()
	soil.begin(Mesh.PRIMITIVE_TRIANGLES)
	var street := SurfaceTool.new()
	street.begin(Mesh.PRIMITIVE_TRIANGLES)
	var debris := Node3D.new()
	add_child(debris)
	for c in level.craters:
		var points: Array[PackedVector3Array] = []
		var shades: Array[PackedFloat32Array] = []
		# Rußstreifen strahlen unterschiedlich weit aus.
		var streak := PackedFloat32Array()
		for i in AROUND:
			streak.append(rng.randf_range(0.0, 1.0))
		for k in RINGS.size() + 1:
			var line := PackedVector3Array()
			var shade := PackedFloat32Array()
			for i in AROUND:
				var a := i * TAU / AROUND
				var way := Vector2(cos(a), sin(a))
				var r: float
				if k < RINGS.size():
					r = c.z * RINGS[k]
					if k > 0:
						r *= rng.randf_range(0.9, 1.08)
				else:  # Rand des Quadrats, bündig mit der übrigen Straße
					r = c.z * CRATER_REACH / maxf(absf(way.x), absf(way.y))
				var x := c.x + way.x * r
				var z := c.y + way.y * r
				line.append(Vector3(x, level.ground(x, z), z))
				var soot: float = 0.0 if k < INNER else [0.72, 0.68, 0.6, 0.45, 0.0][k - INNER]
				shade.append(1.0 - soot * (0.3 + 0.7 * streak[i] if k > INNER else 1.0))
			points.append(line)
			shades.append(shade)
		for k in RINGS.size():
			for i in AROUND:
				var n := (i + 1) % AROUND
				var inside := k + 1 < INNER
				var tool := soil if inside else street
				var tint := Color("352b24").lerp(Color("6a5443"), (RINGS[k] as float) * rng.randf_range(0.75, 1.1)) if inside else Color.WHITE
				if k + 2 == INNER:
					tint = Color("4b4844").lightened(rng.randf_range(0.0, 0.1))
				for t: Array in [[[k, i], [k + 1, i], [k + 1, n]], [[k, i], [k + 1, n], [k, n]]]:
					var p: Vector3 = points[t[0][0]][t[0][1]]
					var q: Vector3 = points[t[1][0]][t[1][1]]
					var s: Vector3 = points[t[2][0]][t[2][1]]
					var normal := (q - p).cross(s - p)
					if normal.length() < 0.00001:
						continue
					# Oberseite nach oben; Godot zeichnet Dreiecke im Uhrzeigersinn.
					var up := normal.normalized() * signf(normal.y)
					for id: Array in (t if normal.y < 0.0 else [t[0], t[2], t[1]]):
						var at: Vector3 = points[id[0]][id[1]]
						tool.set_normal(up)
						tool.set_uv(Vector2((at.x - level.xmin) / extent.x, (at.z - level.zmin) / extent.y))
						var dark: float = shades[id[0]][id[1]]
						tool.set_color(tint if inside else Color(dark, dark, dark))
						tool.add_vertex(at)
		# Aufgebrochene Platten am Rand, weiter draußen und in der Mulde kleine Brocken
		for i in 9:
			var a := rng.randf() * TAU
			var r := c.z * rng.randf_range(0.92, 1.25)
			var at := Vector3(c.x + cos(a) * r, 0, c.y + sin(a) * r)
			at.y = level.ground(at.x, at.z) + 0.02
			var plate := Models.box(debris, Vector3(rng.randf_range(0.2, 0.55), 0.09, rng.randf_range(0.2, 0.7)), at, "asphalt" if i % 4 > 0 else "rubble")
			plate.basis = Basis(Vector3.UP, -a + rng.randf_range(-0.7, 0.7)) * Basis(Vector3.BACK, rng.randf_range(0.2, 0.55))
		for i in 14:
			var a := rng.randf() * TAU
			var r := c.z * (rng.randf_range(0.1, 0.7) if i < 4 else rng.randf_range(1.2, 2.1))
			var size := rng.randf_range(0.08, 0.22)
			var at := Vector3(c.x + cos(a) * r, 0, c.y + sin(a) * r)
			at.y = level.ground(at.x, at.z) + size * 0.25
			var lump := Models.box(debris, Vector3(size, size * 0.7, size * 0.8), at, "asphalt" if i % 3 > 0 else "rubble")
			lump.rotation = Vector3(rng.randf_range(-0.3, 0.3), a, rng.randf_range(-0.3, 0.3))
	Models.bake(debris)
	var mesh := soil.commit()
	mesh.surface_set_material(0, Models._vertex_color_material())
	street.commit(mesh)
	mesh.surface_set_material(1, road)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	add_child(mi)


func _paint_image(codes: PackedByteArray) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1944
	var bytes := PackedByteArray()
	var palette := {}
	for key: String in PAINT:
		palette[key.unicode_at(0)] = PAINT[key]
	if level.fine_look:  # schwarzer Lavasand statt Graugrün
		palette["b".unicode_at(0)] = Color("4b4947")
	for code in codes:
		var color: Color = palette[code]
		var shade := rng.randf_range(0.985, 1.015) if level.id == "stadt" else rng.randf_range(0.93, 1.07)
		bytes.append(int(minf(color.r * shade, 1.0) * 255.0))
		bytes.append(int(minf(color.g * shade, 1.0) * 255.0))
		bytes.append(int(minf(color.b * shade, 1.0) * 255.0))
	var image := Image.create_from_data(level.paint_size.x, level.paint_size.y, false, Image.FORMAT_RGB8, bytes)
	image.generate_mipmaps()
	return image


## Brücken: Fahrbahn, bei Holz mit Bohlen und Geländer, dazu Pfeiler bis zum Flussbett.
func _decks(scenery: Node3D) -> void:
	for d in level.decks:
		if d.cruiser >= 0:  # Kreuzer zeichnet sein Fahrzeugmodell, das Deck fährt mit
			continue
		var length: float = d.half_len * 2.0
		var width: float = d.half_width * 2.0
		var stone := width > 10.0
		var root := Models.pivot(scenery, Vector3(d.x, d.y, d.z))
		root.rotation.y = -d.angle
		if d.hull:
			if d.style == "carrier":
				_carrier(d)
			else:
				_ship(root, length, width, d.bow)
			continue
		if d.style == "hidden":  # gezeichnet wird das Bauteil (`solid`) darunter
			continue
		if d.style == "gang":  # Landgang: Stahlplatte mit Geländer
			Models.box(root, Vector3(length, 0.25, width), Vector3(0, -0.125, 0), "steel")
			for side: float in [-1.0, 1.0]:
				Models.box(root, Vector3(length, 0.1, 0.1), Vector3(0, 1.0, side * width / 2.0), "yellow")
				for i in 5:
					Models.box(root, Vector3(0.1, 1.0, 0.1), Vector3((i / 4.0 - 0.5) * length, 0.5, side * width / 2.0), "yellow")
			continue
		Models.box(root, Vector3(length, 0.6, width), Vector3(0, -0.3, 0), "stone" if stone else "wood")
		var piers := maxi(2, int(length / 11.0))
		for i in piers:
			var u := lerpf(-0.34, 0.34, i / float(piers - 1)) * length
			for side: float in [-1.0, 1.0]:
				var size := Vector3(2.2, 7.5, width * 0.5) if stone else Vector3(0.6, 7.5, 0.6)
				Models.box(root, size, Vector3(u, -0.3 - size.y / 2.0, side * (width / 2.0 - size.z / 2.0 - 0.1)), "stone" if stone else "wood")
		if stone:
			continue
		for i in int(length / 1.4):
			Models.box(root, Vector3(0.9, 0.06, width - 0.3), Vector3(-length / 2.0 + 0.7 + i * 1.4, 0.0, 0), "linen" if i % 3 == 0 else "wood")
		if width < 5.0:
			continue
		for side: float in [-1.0, 1.0]:
			Models.box(root, Vector3(length, 0.14, 0.14), Vector3(0, 1.0, side * (width / 2.0 - 0.1)), "wood")
			for i in int(length / 4.0) + 1:
				Models.box(root, Vector3(0.18, 1.1, 0.18), Vector3(-length / 2.0 + i * 4.0, 0.5, side * (width / 2.0 - 0.1)), "wood")


## Eine Lage des Schiffsrumpfs: hinten gerade, am Bug (Länge `bow`, Fahrtrichtung +x) in Stufen spitz zulaufend
## wie die Kollision (LevelData.half_width_at).
func _hull_layer(root: Node3D, length: float, width: float, y: float, h: float, color: String, bow: float) -> void:
	if bow <= 0.0:
		Models.box(root, Vector3(length, h, width), Vector3(0, y, 0), color)
		return
	var straight := length - bow
	Models.box(root, Vector3(straight, h, width), Vector3(-bow / 2.0, y, 0), color)
	var steps := int(ceil(bow / 1.2))
	for i in steps:
		var a := -length / 2.0 + straight + bow * i / steps
		var b := -length / 2.0 + straight + bow * (i + 1) / steps
		var w := width * (1.0 - (i + 0.5) / steps)
		Models.box(root, Vector3(b - a, h, maxf(w, 0.2)), Vector3((a + b) / 2.0, y, 0), color)


## Träger (carrier.gd): Turm, Geschütze und Hubschrauber stehen, wo die Karte sie hat.
func _carrier(d: Dictionary) -> void:
	var spot := func(x: float, z: float) -> Vector2:
		var at: Vector2 = level._in_ship(d, Vector2(x, z))
		return Vector2(-at.y, at.x)
	var tower := []
	for b in level.blocks:
		if _on_carrier(b) == d:
			var half: Vector2 = (spot.call(b.max.x, b.max.z) - spot.call(b.min.x, b.min.z)).abs() / 2.0
			tower.append({"at": spot.call((b.min.x + b.max.x) / 2.0, (b.min.z + b.max.z) / 2.0), "half": half, "top": b.max.y - d.y})
	if LevelData.slanted(d):
		tower = _whole_tower(tower)
	tower.sort_custom(func(p: Dictionary, q: Dictionary) -> bool: return p.half.y > q.half.y)
	var guns := []
	var pads := []
	for v in level.vehicle_homes:
		if level._on_deck(d, v.x, v.z):
			if v.type in [5, 6]:
				guns.append(spot.call(v.x, v.z))
			elif v.type == 2:
				pads.append(spot.call(v.x, v.z))
	var flag := "flag_theirs" if level.from_back else "flag_ours"
	var ship: Node3D
	if level.blender_look:
		ship = preload("res://scripts/blender_models.gd").carrier(flag)
	else:
		ship = preload("res://scripts/carrier.gd").build(d.half_len, d.half_width, tower, guns, pads, flag)
	ship.position = Vector3(d.x, d.y, d.z)
	ship.rotation.y = PI / 2.0 - d.angle  # Bug am Ende -x, dorthin starten die Jäger
	add_child(ship)


## Auf einem schrägen Träger besteht der Turm aus vielen achsparallelen Scheiben (`slices` in tools/schutz.py). Gleich hohe
## ergeben zusammen wieder Sockel, Brücke und Schornstein; deren Maße stehen wie dort in `carrier_tower`.
func _whole_tower(slices: Array) -> Array:
	var lowest_first := {}
	for s: Dictionary in slices:
		lowest_first.get_or_add(snappedf(s.top, 0.1), []).append(s.at)
	var tops := lowest_first.keys()
	tops.sort()
	var tower := []
	for i in tops.size():
		var at: Array = lowest_first[tops[i]]
		var middle: Vector2 = at.reduce(func(sum: Vector2, p: Vector2) -> Vector2: return sum + p, Vector2.ZERO) / at.size()
		tower.append({"at": middle, "half": [Vector2(2.8, 17.0), Vector2(2.5, 7.5), Vector2(1.8, 3.5)][i], "top": tops[i]})
	return tower


## Träger, zu dessen Turm dieser Quader gehört, sonst leer. Gezeichnet wird er mit dem Schiff.
func _on_carrier(b: Dictionary) -> Dictionary:
	if b.material in [7, 8] and not b.overhead:
		for d in level.decks:
			if d.style == "carrier" and level._on_deck(d, (b.min.x + b.max.x) / 2.0, (b.min.z + b.max.z) / 2.0):
				return d
	return {}


func _ship(root: Node3D, length: float, width: float, bow: float) -> void:
	# Bei spitzem Bug kürzen die inneren Lagen vorn mit, damit sie nicht aus der schrägen Bordwand ragen.
	_hull_layer(root, length, width, -0.25, 0.5, "steel", bow)
	# Die Bordwand steht fast senkrecht unter der Deckkante, genau dort hält der Rumpf Schwimmer auf.
	_hull_layer(root, length - 0.4, width - 0.4, -1.45, 2.0, "steel", bow)
	_hull_layer(root, length - 0.6, width - 0.6, -2.72, 1.0, "enemy_dark", bow)
	_hull_layer(root, length * 0.93, width * 0.86, -3.9, 1.8, "dark", bow * 0.93)
	var rail := length - 2 - bow  # Deckslinie und Poller nur am geraden Teil
	for side: float in [-1.0, 1.0]:
		Models.box(root, Vector3(rail, 0.035, 0.16), Vector3(-bow / 2.0, 0.02, side * (width / 2 - 0.85)), "white")
		for i in int((length - bow) / 6):
			Models.box(root, Vector3(0.36, 0.38, 0.42), Vector3(-length / 2 + 3 + i * 6, 0.19, side * (width / 2 - 0.37)), "dark")
		for ladder in LevelData.ship_ladders(length / 2.0, bow):
			Models.ship_ladder(root, Vector3(ladder, 0, side * width / 2.0), 0.0 if side > 0.0 else PI)
	for side: float in [-1.0, 1.0]:
		Models.box(root, Vector3(17, 0.75, 0.17), Vector3(0, 0.37, side * (width / 2 - 0.3)), "steel")


## Bauten, die mit `look fein blender` aus Blender kommen
const BUILT := {"tower": "wachturm", "mast": "funkmast", "control": "kontrollturm", "hangar": "hangar"}


func _put(model: String, at: Transform3D, part := "Netz") -> void:
	_spots.get_or_add([model, part], []).append(at)


func _props(scenery: Node3D) -> void:
	for p in level.props:
		# Auf Bauteilen, etwa einem Bunkerdach, steht die Höhe in der Map.
		var y: float = level.height(p.x, p.z) if is_nan(p.y) else p.y
		var at := Models.pivot(scenery, Vector3(p.x, y, p.z))
		var roof := _roof_of(p)
		if roof >= 0:
			scenery.remove_child(at)
			add_child(at)
			_tops[roof] = at
		# Die Basen wechseln mit der Richtung den Besitzer.
		var flag := "flag_ours" if (p.team == 0) != level.from_back else "flag_theirs"
		var house := _house_at(p.x, p.z) if Farm.EAVES.has(p.kind) or p.kind in ["lamps", "lampsz"] else -1
		if p.kind in Farm.KINDS:
			var loft: Node3D = null
			if house >= 0:
				loft = _fitting(house, at.position)
				loft.set_meta("eaves", Farm.EAVES[p.kind])
			Farm.build(p.kind, at, p.team, 0.0 if is_nan(p.y) else p.y, level, loft)
			continue
		if house >= 0:
			at = _fitting(house, at.position)
		if level.blender_look and BUILT.has(p.kind):
			at.add_child(Kulisse.model(BUILT[p.kind], flag if p.kind == "tower" else ""))
			if p.kind == "hangar":
				_hang_lights(at)
				if level.night:
					_lamp(at, Vector3(0, 9.0, 0), 4.0)
			continue
		match p.kind:
			"bush":  # Busch aus Blätterblöcken, `team` ist die Größe (0-3); kein Hindernis
				var r: float = 1.1 + p.team * 0.35
				var turn: float = fmod(p.x * 7.3 + p.z * 3.1, TAU)
				at.rotation.y = turn
				if level.blender_look:
					var spot := Transform3D(Basis(Vector3.UP, turn) * Basis.from_scale(Vector3.ONE * r / Greenery.BUSH), at.position)
					for part: String in ["Holz", "Kern", "Blatt"]:
						_put("busch_%d" % posmod(int(turn * 10.0), Greenery.VARIANTS), spot, part)
					continue
				for k in 3 + p.team % 2:  # Triebe aus dem Boden, im Laub sichtbar
					var a: float = k * TAU / (3 + p.team % 2) + turn
					_branch(at, Vector3(0, 0, 0), Vector3(cos(a) * r * 0.5, r * 0.62, sin(a) * r * 0.4), 0.12)  # endet im unteren Block
				if level.fine_look:
					var kind := int(turn * 10.0) % Greenery.VARIANTS
					var fit := r / Greenery.BUSH
					var part: Array = Greenery.bush_clumps(kind)[0]
					Models.blob(at, part[1] * 1.7 * fit, part[0] * fit, "leaf_dark")
					_shrubs.append([kind, at.transform * Transform3D(Basis.from_scale(Vector3.ONE * fit), Vector3.ZERO)])
					continue
				Models.box(at, Vector3(r * 1.7, r * 0.75, r * 1.3), Vector3(0, r * 0.37, 0), "bush_dark")
				Models.box(at, Vector3(r * 1.1, r * 0.65, r * 1.4), Vector3(r * 0.3, r * 0.8, -r * 0.15), "bush")
				Models.box(at, Vector3(r * 0.7, r * 0.5, r * 0.7), Vector3(-r * 0.35, r * 0.95, r * 0.25), "bush_dark" if int(turn * 10) % 2 == 0 else "bush")
			"tower":
				Models.box(at, Vector3(4.4, 0.3, 4.4), Vector3(0, 5.0, 0), "wood")
				Models.box(at, Vector3(4.4, 1.0, 0.15), Vector3(0, 5.6, 2.1), "wood")
				for side: float in [-1.0, 1.0]:
					Models.box(at, Vector3(1.5, 1.0, 0.15), Vector3(side * 1.45, 5.6, -2.1), "wood")
					Models.box(at, Vector3(0.1, 7.0, 0.12), Vector3(side * 0.4, 2.7, -2.28), "wood")  # Leiter
					Models.box(at, Vector3(0.15, 1.0, 4.4), Vector3(side * 2.1, 5.6, 0), "wood")
					for other: float in [-1.0, 1.0]:
						Models.box(at, Vector3(0.25, 2.4, 0.25), Vector3(side * 1.9, 6.3, other * 1.9), "wood")
				for i in 15:
					Models.box(at, Vector3(0.8, 0.07, 0.09), Vector3(0, -0.4 + i * 0.4, -2.28), "steel")
				Models.box(at, Vector3(5.2, 0.2, 5.2), Vector3(0, 7.6, 0), "wood")
				Models.box(at, Vector3(5.4, 0.12, 5.4), Vector3(0, 7.76, 0), "roof")
				Models.box(at, Vector3(3.4, 0.35, 3.4), Vector3(0, 7.95, 0), "roof")
				for side: float in [-1.0, 1.0]:  # Kreuzstreben an drei Seiten, die Leiter bleibt frei
					Models.rod(at, Vector3(side * 1.6, 0.4, -1.6), Vector3(side * 1.6, 4.7, 1.6), 0.08, "wood")
					Models.rod(at, Vector3(side * 1.6, 0.4, 1.6), Vector3(side * 1.6, 4.7, -1.6), 0.08, "wood")
					Models.rod(at, Vector3(-side * 1.6, 0.4, 1.6), Vector3(side * 1.6, 4.7, 1.6), 0.08, "wood")
				Models.box(at, Vector3(1.4, 2.6, 0.08), Vector3(0, 3.6, 2.25), flag)
			"dish":
				Models.cylinder(at, 2.4, 1.0, Vector3(0, 0.5, 0), "concrete")
				Models.cylinder(at, 0.8, 8.0, Vector3(0, 4.0, 0), "steel")
				var reflector := Models.pivot(at, Vector3(0, 8.0, 0))
				reflector.rotation_degrees = Vector3(27, p.team * 26, -20)
				for band in range(7):
					var radius := 0.8 + band * 0.72
					var rise := 0.075 * radius * radius
					Models.cylinder(reflector, radius, 0.22, Vector3(0, rise, 0), "steel", 28)
				Models.cylinder(reflector, 0.17, 4.0, Vector3(0, 2.0, 0), "dark")
				Models.cylinder(reflector, 0.45, 0.7, Vector3(0, 4.0, 0), "plaster")
			"satdish":  # Satellitenschüssel auf einem Sockel von 1 m
				Models.cylinder(at, 0.35, 2.6, Vector3(0, 1.3, 0), "steel")
				var bowl := Models.pivot(at, Vector3(0, 2.7, 0))
				bowl.rotation_degrees = Vector3(48, p.team * 45, 0)
				for band in 4:
					var wide := 0.5 + band * 0.42
					Models.cylinder(bowl, wide, 0.14, Vector3(0, 0.11 * wide * wide, 0), "white", 20)
				Models.cylinder(bowl, 0.07, 1.7, Vector3(0, 0.85, 0), "dark")
				Models.box(bowl, Vector3(0.3, 0.3, 0.3), Vector3(0, 1.7, 0), "dark")
			"silolid":  # Geschlossener Deckel des Raketenschachts, fast bündig im Dach
				Models.cylinder(at, 7.6, 0.1, Vector3(0, 0.05, 0), "yellow", 32)
				Models.cylinder(at, 7.2, 0.2, Vector3(0, 0.1, 0), "steel", 32)
				Models.box(at, Vector3(0.25, 0.06, 14.2), Vector3(0, 0.22, 0), "dark")
				for side: float in [-1.0, 1.0]:
					for along: float in [-3.6, 0.0, 3.6]:
						Models.box(at, Vector3(1.6, 0.06, 0.5), Vector3(side * 4.2, 0.22, along), "dark")
			"morgenstern":
				Models.cylinder(at, 3.2, 1.8, Vector3(0, 0.9, 0), "dark")
				Models.cylinder(at, 2.2, 16.0, Vector3(0, 9.5, 0), "plaster", 24)
				Models.cylinder(at, 2.24, 1.0, Vector3(0, 14.0, 0), "flag_theirs", 24)
				var nose := Models.cylinder(at, 2.2, 5.3, Vector3(0, 20.15, 0), "steel", 24)
				nose.mesh.top_radius = 0.12
			"barrier":  # Schlagbaum, offen
				Models.box(at, Vector3(0.6, 1.2, 0.6), Vector3(0, 0.6, -7.5), "yellow")
				for i in 6:
					var pole := Models.box(at, Vector3(0.2, 1.6, 0.2), Vector3(0, 1.9 + i * 1.5, -7.3 + i * 0.45), "white" if i % 2 == 0 else "cont_red")
					pole.rotation.x = 0.29
			"lamps", "lampsz":  # Leuchten unter dem Hallendach, z: längs Nord-Süd; statt der Seite steht hier die Wandhöhe in Dezimetern
				at.rotation.y = PI / 2 if p.kind == "lampsz" else 0.0
				for dx: float in [-8.0, 0.0, 8.0]:
					_tube_light(at, Vector3(dx, p.team / 10.0 - 0.1, 0), Vector3(3.0, 0.12, 0.5))
					_ceiling_light(at, Vector3(dx, p.team / 10.0 - 0.7, 0), 4.0)
			"crane":
				_crane(at)
			"pumpjack":
				_pumpjack(at)
			"flare":  # Fackel der Raffinerie
				for i in 9:
					Models.cylinder(at, 0.7, 2.0, Vector3(0, 2.4 + i * 2.0, 0), "white" if i % 2 == 0 else "cont_red")
				Models.cylinder(at, 1.1, 0.5, Vector3(0, 20.4, 0), "dark")
				for i in 3:
					var flame := Models.frustum(at, Vector3(2.0 - i * 0.5, 2.4, 2.0 - i * 0.5), 0.4, Vector3(i * 0.5, 21.6 + i * 1.7, 0), "fire" if i < 2 else "tracer")
					flame.material_override = Models.material("fire" if i < 2 else "tracer", true)
			"derrick":
				_lattice(at, 9.0, 2.4, 34.0, 9, "iron")
				Models.box(at, Vector3(12, 0.4, 12), Vector3(0, 6.0, 0), "steel")
				Models.box(at, Vector3(3.4, 1.4, 3.4), Vector3(0, 34.5, 0), "adobe_dark")
				Models.box(at, Vector3(0.4, 27.0, 0.4), Vector3(0, 20.0, 0), "steel")
			"radiomast":
				_lattice(at, 4.6, 0.8, 30.0, 10, "steel")
				for i in 3:
					Models.box(at, Vector3(3.4 - i * 0.6, 0.2, 0.2), Vector3(0, 24.0 + i * 2.5, 0), "white")
			"pylon":
				_lattice(at, 4.8, 1.0, 22.0, 7, "steel")
				for i in 2:
					Models.box(at, Vector3(11.0 - i * 3.0, 0.4, 0.4), Vector3(0, 16.0 + i * 4.0, 0), "steel")
					for side: float in [-1.0, 1.0]:
						Models.box(at, Vector3(0.25, 1.4, 0.25), Vector3(side * (5.2 - i * 1.5), 15.2 + i * 4.0, 0), "glass")
			"insulators":
				for i in 3:
					Models.cylinder(at, 0.25, 1.8, Vector3((i - 1) * 1.2, 4.2, 0), "adobe_dark")
				Models.box(at, Vector3(4.6, 0.3, 0.3), Vector3(0, 5.1, 0), "steel")
			"turbines":
				for x: float in [-12.0, 0.0, 12.0]:
					Models.cylinder(at, 1.9, 1.2, Vector3(x, 3.2, -2), "cont_blue", 16)
					Models.cylinder(at, 0.7, 1.0, Vector3(x, 4.2, -2), "yellow", 12)
				var front := _house_at(p.x, p.z)  # Die Fensterreihe fällt mit der Wand.
				var panes := _fitting(front, at.position) if front >= 0 else at
				for i in 7:
					Models.box(panes, Vector3(3.4, 2.6, 0.12), Vector3((i - 3) * 5.4, 6.6, 8.03), "glass")
			"gatehouse":  # Haube auf dem Schieberturm, 6 m
				Models.box(at, Vector3(9.4, 0.7, 6.4), Vector3(0, 6.3, 0), "stone")
				for side: float in [-1.0, 1.0]:
					Models.box(at, Vector3(6.0, 1.5, 0.1), Vector3(0, 4.2, side * 2.53), "glass")
			"dam":  # Fugen in der Mauer sind Pfeiler aus Quadern, hier nur die Pegellatte
				Models.box(at, Vector3(0.6, 12.0, 0.2), Vector3(4.5, -7.0, 2.2), "white")
			"intake":  # Einlaufturm im Stausee, 5 x 5 x 18 m: Rechen unter Wasser, Windwerk obenauf
				for turn in 4:
					var side := Models.pivot(at, Vector3.ZERO)
					side.rotation.y = turn * PI / 2.0
					Models.box(side, Vector3(3.6, 7.0, 0.1), Vector3(0, 11.0, 2.52), "dark")
					for k in 7:
						Models.box(side, Vector3(0.14, 7.0, 0.14), Vector3(-1.5 + k * 0.5, 11.0, 2.75), "rust")
					for up: float in [8.8, 11.0, 13.2]:
						Models.box(side, Vector3(3.6, 0.18, 0.12), Vector3(0, up, 2.72), "rust")
					for up: float in [7.2, 14.8]:
						Models.box(side, Vector3(4.6, 0.6, 0.7), Vector3(0, up, 2.75), "concrete")
					for across: float in [-2.05, 2.05]:
						Models.box(side, Vector3(0.5, 7.0, 0.7), Vector3(across, 11.0, 2.75), "concrete")
				for across: float in [-1.6, 1.6]:
					Models.box(at, Vector3(0.25, 2.2, 0.25), Vector3(across, 19.1, 0), "steel")
				Models.box(at, Vector3(3.8, 0.3, 0.4), Vector3(0, 20.3, 0), "steel")
				Models.box(at, Vector3(1.0, 0.7, 0.9), Vector3(0, 19.9, 0), "yellow")
			"radome":  # Kuppel auf dem mittleren Modul
				Models.cylinder(at, 3.4, 1.6, Vector3(0, 9.4, 0), "steel", 12)
				var ball := SphereMesh.new()
				ball.radius = 5.0
				ball.height = 10.0
				ball.radial_segments = 12
				ball.rings = 6
				var dome := Models._instance(at, ball, Vector3(0, 13.6, 0), "white", false)
				dome.set_meta("flat", true)
			"wreck":
				_plane_wreck(at)
			"column":  # Säulenfuß; der Schaft ist der Quader
				Models.box(at, Vector3(3.0, 0.7, 3.0), Vector3(0, 0.35, 0), "temple")
				Models.box(at, Vector3(2.1, 0.5, 2.1), Vector3(0, 1.8, 0), "moss")
			"hut":  # Dach und Tür der Hütte, Wände 3,6 m
				_hut_roof(at, 3.6)
				Models.box(at, Vector3(1.4, 2.1, 0.1), Vector3(0, 1.05, 3.52), "dark")
				for side: float in [-1.0, 1.0]:
					Models.box(at, Vector3(0.1, 1.0, 1.6), Vector3(side * 4.02, 2.0, 0), "dark")
			"stilthut":  # Pfahlbau über dem Wasser, nur Kulisse
				var floor_at := Models.pivot(at, Vector3(0, 3.6 - y, 0))
				for sx: float in [-3.4, 3.4]:
					for sz: float in [-2.9, 2.9]:
						Models.box(floor_at, Vector3(0.4, 7.0, 0.4), Vector3(sx, -3.4, sz), "palm_trunk")
				Models.box(floor_at, Vector3(9.0, 0.3, 8.0), Vector3.ZERO, "wood")
				Models.box(floor_at, Vector3(7.0, 3.0, 6.0), Vector3(0, 1.6, 0), "linen")
				Models.box(floor_at, Vector3(1.4, 2.0, 0.1), Vector3(0, 1.2, 3.02), "dark")
				_hut_roof(floor_at, 3.0)
			"canoe":
				var hull := Models.pivot(at, Vector3(0, 0.15 - y, 0))
				hull.rotation.y = p.x
				Models.box(hull, Vector3(1.1, 0.35, 4.2), Vector3.ZERO, "palm_trunk")
				for side: float in [-1.0, 1.0]:
					Models.box(hull, Vector3(0.12, 0.35, 4.2), Vector3(side * 0.5, 0.3, 0), "wood")
					Models.box(hull, Vector3(0.7, 0.5, 0.7), Vector3(0, 0.25, side * 2.3), "wood")
			"cap":  # Zinnenkranz auf den Brückentürmen
				Models.box(at, Vector3(6.5, 0.6, 6.5), Vector3(0, 7.2, 0), "concrete")
				Models.box(at, Vector3(4.0, 0.8, 4.0), Vector3(0, 7.9, 0), "stone")
			"mast", "mast_roof":
				var foot := 6.0 if p.kind == "mast_roof" else 0.0
				Models.box(at, Vector3(0.5, 9.0, 0.5), Vector3(0, foot + 4.5, 0), "steel")
				for i in 3:
					Models.box(at, Vector3(2.4 - i * 0.6, 0.15, 0.15), Vector3(0, foot + 5.0 + i * 1.6, 0), "steel")
			"lamp":  # Laternenmast; mit `team` 1 hängt sie im Hangar und kommt dort mit dem Dach
				if p.team == 0:
					Models.box(at, Vector3(0.18, 5.6, 0.18), Vector3(0, 2.8, 0), "steel")
					Models.box(at, Vector3(1.5, 0.12, 0.16), Vector3(0, 5.6, 0), "steel")
					_lamp(at, Vector3(0, 5.48, 0), 1.2)
			"hangar":
				_hangar_roof(at)
				if level.night:
					_lamp(at, Vector3(0, 9.0, 0), 4.0)
			"control":  # Kanzel und Radarkugel auf dem Kontrollturm (Schaft: 20 m)
				Models.box(at, Vector3(12.0, 0.8, 12.0), Vector3(0, 19.6, 0), "stone")
				Models.box(at, Vector3(10.6, 2.6, 10.6), Vector3(0, 21.3, 0), "glass")
				for side: float in [-1.0, 1.0]:
					for other: float in [-1.0, 1.0]:
						Models.box(at, Vector3(0.6, 2.6, 0.6), Vector3(side * 5.2, 21.3, other * 5.2), "dark")
				Models.box(at, Vector3(12.4, 0.7, 12.4), Vector3(0, 22.9, 0), "concrete")
				Models.box(at, Vector3(3.4, 2.4, 3.4), Vector3(0, 24.4, 0), "white")
				Models.box(at, Vector3(2.4, 3.2, 2.4), Vector3(0, 24.6, 0), "white")
				Models.box(at, Vector3(0.3, 4.0, 0.3), Vector3(4.4, 25.2, 4.4), "steel")
				for side: float in [-1.0, 1.0]:
					for k in 3:  # Sprossen der Kanzel
						Models.box(at, Vector3(0.16, 2.6, 0.16), Vector3((k - 1) * 2.6, 21.3, side * 5.32), "iron")
						Models.box(at, Vector3(0.16, 2.6, 0.16), Vector3(side * 5.32, 21.3, (k - 1) * 2.6), "iron")
					for ry: float in [20.5, 21.0]:  # Geländer am Umgang
						Models.box(at, Vector3(12.0, 0.08, 0.08), Vector3(0, ry, side * 5.95), "yellow")
						Models.box(at, Vector3(0.08, 0.08, 12.0), Vector3(side * 5.95, ry, 0), "yellow")
					for k in 7:
						Models.box(at, Vector3(0.08, 1.0, 0.08), Vector3((k - 3) * 1.98, 20.5, side * 5.95), "yellow")
						Models.box(at, Vector3(0.08, 1.0, 0.08), Vector3(side * 5.95, 20.5, (k - 3) * 1.98), "yellow")
				for spot: Vector2 in [Vector2(-4.6, 4.6), Vector2(-3.6, 4.8)]:
					Models.cylinder(at, 0.05, 3.4, Vector3(spot.x, 24.9, spot.y), "iron", 6)
				Models.cylinder(at, 0.08, 4.0, Vector3(4.8, 25.2, -4.8), "steel", 8)  # Windsack
				for k in 5:
					var ring := Models.cylinder(at, 0.5 - k * 0.07, 0.6, Vector3(5.2 + k * 0.6, 27.0 - k * 0.08, -4.8), "mark" if k % 2 == 0 else "white", 12)
					ring.rotation.z = PI / 2.0
			"radar":  # Antenne auf dem Flachdach (6 m)
				Models.box(at, Vector3(2.0, 3.0, 2.0), Vector3(0, 7.5, 0), "steel")
				var dish := Models.pivot(at, Vector3(0, 10.4, 0))
				dish.rotation = Vector3(0.35, 0.6, 0)
				Models.box(dish, Vector3(10.0, 0.4, 0.4), Vector3(0, 0, 0.4), "steel")
				for i in 5:
					Models.box(dish, Vector3(10.0 - absf(i - 2.0) * 1.6, 0.8, 0.2), Vector3(0, (i - 2.0) * 0.95, 0), "stone")
				Models.box(dish, Vector3(0.25, 0.25, 2.6), Vector3(0, 0, -1.3), "dark")


## Vierbeiniger Gitterturm, der sich nach oben verjüngt.
func _lattice(at: Node3D, foot: float, head: float, height: float, storeys: int, color: String) -> void:
	for i in storeys:
		var y0 := height * i / storeys
		var y1 := height * (i + 1) / storeys
		var w0 := lerpf(foot, head, float(i) / storeys) / 2.0
		var w1 := lerpf(foot, head, float(i + 1) / storeys) / 2.0
		for turn in 4:
			var side := Models.pivot(at, Vector3.ZERO)
			side.rotation.y = turn * PI / 2.0
			_beam(side, Vector3(-w0, y0, w0), Vector3(-w1, y1, w1), 0.36, color)
			_beam(side, Vector3(-w1, y1, w1), Vector3(w1, y1, w1), 0.2, color)
			if i > 0:
				_beam(side, Vector3(-w0, y0, w0), Vector3(w1, y1, w1), 0.16, color)
				_beam(side, Vector3(w0, y0, w0), Vector3(-w1, y1, w1), 0.16, color)


func _beam(parent: Node3D, a: Vector3, b: Vector3, thick: float, color: String) -> void:
	var along := b - a
	var up := Vector3.UP if absf(along.normalized().y) < 0.95 else Vector3.BACK
	Models.box(parent, Vector3(thick, thick, along.length()), (a + b) / 2.0, color).basis = Basis.looking_at(along.normalized(), up)


## Portalkran; die vier Beine (17 m, bei x = ±8, z = ±8) sind Quader der Map.
func _crane(at: Node3D) -> void:
	for x: float in [-8.0, 8.0]:
		Models.box(at, Vector3(1.6, 1.6, 17.8), Vector3(x, 11.0, 0), "crane")
		Models.box(at, Vector3(2.0, 1.8, 62.0), Vector3(x * 0.4, 18.0, -14.0), "crane")
		Models.box(at, Vector3(0.15, 0.15, 62.0), Vector3(x * 0.55, 19.9, -14.0), "yellow")
		for z: float in [-8.0, 8.0]:
			Models.box(at, Vector3(2.6, 1.0, 3.6), Vector3(x, 0.5, z), "dark")
			_beam(at, Vector3(x, 17.0, z), Vector3(0, 28.0, 0), 0.8, "crane")
		_beam(at, Vector3(0, 28.0, 0), Vector3(x * 0.4, 18.6, -43.0), 0.35, "crane")
		_beam(at, Vector3(0, 28.0, 0), Vector3(x * 0.4, 18.6, 15.0), 0.35, "crane")
	for z: float in [-8.0, 8.0]:
		Models.box(at, Vector3(17.6, 1.8, 1.8), Vector3(0, 17.4, z), "crane")
	Models.box(at, Vector3(2.0, 2.0, 2.0), Vector3(0, 28.0, 0), "crane")
	Models.box(at, Vector3(5.0, 3.0, 5.0), Vector3(0, 20.4, 9.0), "white")
	# Laufkatze mit Container am Haken
	Models.box(at, Vector3(7.6, 1.0, 4.0), Vector3(0, 16.8, -20.0), "dark")
	for x: float in [-2.6, 2.6]:
		Models.box(at, Vector3(0.12, 4.0, 0.12), Vector3(x, 14.4, -20.0), "iron")
	Models.box(at, Vector3(6.4, 0.5, 2.6), Vector3(0, 12.3, -20.0), "yellow")


func _pumpjack(at: Node3D) -> void:
	for z: float in [-1.2, 1.2]:
		_beam(at, Vector3(-1.8, 1.0, z), Vector3(0, 6.6, z * 0.4), 0.45, "iron")
		_beam(at, Vector3(1.8, 1.0, z), Vector3(0, 6.6, z * 0.4), 0.45, "iron")
	var arm := Models.pivot(at, Vector3(0, 6.9, 0))
	arm.rotation.z = 0.2
	Models.box(arm, Vector3(9.0, 0.8, 0.7), Vector3(0.4, 0, 0), "iron")
	Models.box(arm, Vector3(1.1, 2.8, 0.9), Vector3(5.0, -0.5, 0), "cont_orange")
	Models.box(at, Vector3(0.18, 6.0, 0.18), Vector3(5.2, 3.6, 0), "steel")
	Models.box(at, Vector3(1.2, 1.4, 1.2), Vector3(5.2, 0.7, 0), "dark")
	Models.box(at, Vector3(2.4, 1.8, 2.2), Vector3(-4.0, 1.9, 0), "steel")
	_beam(at, Vector3(-3.6, 2.4, 0.9), Vector3(-3.6, 6.2, 0.4), 0.3, "iron")


## Notgelandete Transportmaschine, Nase nach Norden; Rumpf und Flügel haben Quader der Map.
func _plane_wreck(at: Node3D) -> void:
	Models.box(at, Vector3(4.6, 3.8, 20.0), Vector3(0, 2.3, -3.0), "steel")
	Models.box(at, Vector3(3.6, 4.6, 19.0), Vector3(0, 2.4, -3.0), "steel")
	Models.box(at, Vector3(3.6, 2.8, 3.0), Vector3(0, 1.9, -14.0), "steel")
	Models.box(at, Vector3(3.8, 1.0, 1.4), Vector3(0, 3.7, -12.7), "glass")
	Models.box(at, Vector3(3.0, 2.8, 8.0), Vector3(0, 2.8, 10.6), "stone")
	Models.box(at, Vector3(0.4, 6.0, 3.6), Vector3(0, 6.4, 13.0), "steel")
	Models.box(at, Vector3(0.45, 1.4, 3.7), Vector3(0, 8.0, 13.0), "cont_red")
	Models.box(at, Vector3(11.0, 0.35, 2.8), Vector3(0, 4.0, 13.2), "steel")
	for i in 5:
		for side: float in [-1.0, 1.0]:
			Models.box(at, Vector3(0.1, 0.8, 0.9), Vector3(side * 2.32, 3.0, -9.0 + i * 3.2), "dark")
	var left := Models.pivot(at, Vector3(-10.5, 1.1, -3.0))
	left.rotation.z = 0.05
	Models.box(left, Vector3(17.0, 0.6, 4.6), Vector3.ZERO, "steel")
	Models.box(left, Vector3(1.8, 1.7, 4.6), Vector3(1.0, 0.0, -2.0), "dark")
	var right := Models.pivot(at, Vector3(15.0, 0.9, 4.0))
	right.rotation = Vector3(0, -0.12, -0.05)
	Models.box(right, Vector3(14.0, 0.6, 4.4), Vector3.ZERO, "steel")
	Models.box(right, Vector3(1.8, 1.7, 4.6), Vector3(-1.0, 0.0, -2.0), "dark")
	Models.box(at, Vector3(0.3, 4.4, 0.5), Vector3(-9.5, 1.6, -7.6), "iron").rotation.z = 0.6


func _hut_roof(at: Node3D, wall: float) -> void:
	for i in 4:
		Models.box(at, Vector3(9.6 - i * 0.5, 0.55, 8.6 - i * 2.1), Vector3(0, wall + 0.25 + i * 0.5, 0), "adobe_dark" if i % 2 == 0 else "roof")


## Runde Bauten: Öltank als Zylinder, Rohrleitung auf Sockeln oder als Bogen (`raised`), quadratische Rohre stehen senkrecht.
## Kollision ist der Quader.
func _round_box(scenery: Node3D, mat: int, c: Vector3, size: Vector3, raised := false) -> void:
	var foot := level.height(c.x, c.z)
	var top := c.y + size.y / 2.0
	if mat == TANK:
		var r := size.x * 0.53
		Models.cylinder(scenery, r, top - foot + 0.5, Vector3(c.x, (top + foot - 0.5) / 2.0, c.z), "white", 20)
		Models.cylinder(scenery, r + 0.25, 0.4, Vector3(c.x, top - 0.6, c.z), "steel", 20)
		Models.cylinder(scenery, r * 0.55, 0.5, Vector3(c.x, top + 0.2, c.z), "concrete", 16)
		for i in 5:
			Models.box(scenery, Vector3(0.9, 0.12, 0.7), Vector3(c.x + r + 0.2, foot + 1.0 + i * 1.5, c.z + i * 0.5 - 1.0), "yellow")
		return
	if absf(size.x - size.z) < 0.01:  # Steigrohr: senkrecht, mit Fuß und Bogenstück oben
		Models.cylinder(scenery, 0.5, top - 0.5 - foot, Vector3(c.x, (top - 0.5 + foot) / 2.0, c.z), "steel", 16)
		Models.cylinder(scenery, 0.66, 0.16, Vector3(c.x, top - 1.3, c.z), "iron", 16)
		Models.box(scenery, Vector3(1.2, 0.5, 1.2), Vector3(c.x, foot, c.z), "stone")
		Models.blob(scenery, Vector3.ONE * 1.1, Vector3(c.x, top - 0.5, c.z), "steel")
		return
	var along_x := size.x > size.z
	var span := maxf(size.x, size.z)
	var way := Vector3(1, 0, 0) if along_x else Vector3(0, 0, 1)
	var axis := Vector3(c.x, top - 0.5, c.z)
	var turn := Vector3(0, 0, PI / 2.0) if along_x else Vector3(PI / 2.0, 0, 0)
	Models.cylinder(scenery, 0.5, span, axis, "steel", 16).rotation = turn
	for side: float in [-0.5, 0.5]:
		Models.blob(scenery, Vector3.ONE * 1.1, axis + way * side * span, "steel")
	var joints := maxi(1, roundi(span / 5.0))
	for k in joints:
		var at := axis + way * ((k + 0.5) / joints - 0.5) * span
		Models.cylinder(scenery, 0.62, 0.16, at, "iron", 16).rotation = turn
		if not raised:
			var ground := level.height(at.x, at.z)
			Models.box(scenery, Vector3(0.5, top - ground, 1.1) if along_x else Vector3(1.1, top - ground, 0.5), Vector3(at.x, (top + ground) / 2.0 - 0.6, at.z), "stone")


## Schnee, Fensterband und Kanten eines Stationsmoduls.
func _station_module(scenery: Node3D, c: Vector3, size: Vector3) -> void:
	Models.box(scenery, Vector3(size.x + 0.5, 0.5, size.z + 0.5), c + Vector3(0, size.y / 2.0 + 0.25, 0), "snow")
	Models.box(scenery, Vector3(size.x + 0.4, 0.4, size.z + 0.4), c - Vector3(0, size.y / 2.0, 0), "iron")
	Models.box(scenery, Vector3(size.x * 0.76, 1.2, size.z + 0.12), c + Vector3(0, 0.5, 0), "dark")
	Models.box(scenery, Vector3(size.x + 0.12, 1.2, size.z * 0.6), c + Vector3(0, 0.5, 0), "dark")


## Bogendach und Giebel der Halle, 42 x 44 m, Wände 9,5 m hoch, bis unter den äußersten Dachstreifen; Kollision haben nur die Wände.
## Höhe des Bogendachs; `u` läuft quer von -1 bis 1.
## Einschlag auf einem festen Dach: ein verkohltes Loch mit hochgebogenen Blechen. Nur Optik; wann es bricht, sagt der Server.
func scar_roof(at: Vector3, reach: float) -> void:
	for shell in level.shells:
		if level.walls[shell.roof].felled or not _tops.has(shell.roof):
			continue
		var top: Node3D = _tops[shell.roof]
		if not shell.shaft.is_empty():
			# Der Turm zeigt jeden Treffer an der Seite, damit man ihn auch von unten sieht.
			var cab: Dictionary = shell.cover[0]
			var foot: Vector3 = shell.shaft[0]
			foot.y = level.height(top.position.x, top.position.z)
			var far_cab := at.distance_to(at.clamp(cab.lo, cab.hi))
			var far_shaft := at.distance_to(at.clamp(foot, shell.shaft[1]))
			if minf(far_cab, far_shaft) <= reach:
				if far_cab < far_shaft:
					_scar_side(top, cab.lo, cab.hi, at, reach * 0.5)
				else:
					_scar_side(top, foot, shell.shaft[1], at, reach * 0.5)
		var hole: Node3D = null
		for b: Dictionary in shell.cover:
			var size: Vector3 = b.hi - b.lo
			if size.x < 2.0 or size.z < 2.0 or at.y < b.hi.y - 0.6 or at.distance_to(at.clamp(b.lo, b.hi)) > reach:
				continue
			# Der Fleck folgt den Stufen des Bogens: je getroffenem Dachstreifen ein Stück.
			var wide := reach * 0.55
			var lo := Vector2(maxf(at.x - wide, b.lo.x), maxf(at.z - wide, b.lo.z))
			var hi := Vector2(minf(at.x + wide, b.hi.x), minf(at.z + wide, b.hi.z))
			if hi.x - lo.x < 0.3 or hi.y - lo.y < 0.3:
				continue
			if hole == null:
				hole = Node3D.new()
				hole.add_to_group("roof_scars")
				top.add_child(hole)
				hole.global_position = Vector3.ZERO
			var middle := Vector3((lo.x + hi.x) / 2.0, b.hi.y + 0.03, (lo.y + hi.y) / 2.0)
			Models.box(hole, Vector3(hi.x - lo.x, 0.08, hi.y - lo.y), middle, "dark")
			for k in 4:
				var sheet := Models.box(hole, Vector3(randf_range(0.5, 1.1), 0.1, randf_range(0.4, 0.9)) * minf(wide, 1.6), Vector3(lo.x if k % 2 == 0 else hi.x, b.hi.y + 0.2, randf_range(lo.y, hi.y)), "steel" if k < 2 else "rubble")
				sheet.rotation = Vector3(randf_range(-0.5, 0.5), randf() * TAU, randf_range(-0.7, 0.7))
		if hole == null and shell.shaft.is_empty():
			# Giebel und Stufen der Halle: das Loch sitzt in der Seite.
			var nearest := reach
			var side: Dictionary = {}
			for b: Dictionary in shell.cover:
				var far: float = at.distance_to(at.clamp(b.lo, b.hi)) - 0.01 * (b.hi.y - b.lo.y)
				if far <= nearest:
					nearest = far
					side = b
			if not side.is_empty():
				_scar_side(top, side.lo, side.hi, at, reach * 0.5)


## Ausgebrochenes Loch in der nächstgelegenen Seite eines Quaders, mit Brocken am Rand und Bewehrung, die herausragt.
func _scar_side(top: Node3D, lo: Vector3, hi: Vector3, at: Vector3, wide: float) -> void:
	var gaps := [at.x - hi.x, lo.x - at.x, at.z - hi.z, lo.z - at.z]
	var face := gaps.find(gaps.max())
	var out: Vector3 = [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD][face]
	var along := Vector3(absf(out.z), 0, absf(out.x))
	var tall := minf(wide, (hi.y - lo.y) / 2.0)
	var middle := at.clamp(lo + along * wide + Vector3.UP * tall, hi - along * wide - Vector3.UP * tall)
	middle += out * (hi if face % 2 == 0 else lo).dot(out.abs()) * (1.0 if face % 2 == 0 else -1.0) - out.abs() * middle.dot(out.abs())
	var hole := Node3D.new()
	hole.add_to_group("roof_scars")
	top.add_child(hole)
	hole.global_position = middle
	# Drei versetzte Flächen statt eines Rechtecks, jede etwas weiter vorn, damit nichts flimmert.
	for k in 3:
		var size: Vector2 = [Vector2(1.5, 1.2), Vector2(0.9, 1.9), Vector2(2.0, 0.6)][k] * Vector2(wide, tall)
		var shift := along * randf_range(-0.15, 0.15) * wide + Vector3.UP * randf_range(-0.04, 0.04) * tall
		Models.box(hole, along * size.x + Vector3.UP * size.y + out.abs() * (0.16 + k * 0.04), shift, "dark")
	for k in 9:
		var turn := k * TAU / 9.0 + randf_range(-0.2, 0.2)
		var rim := along * cos(turn) * wide * 0.9 + Vector3.UP * sin(turn) * tall * 0.85
		var lump := Models.box(hole, Vector3.ONE * wide * randf_range(0.18, 0.36), rim + out * 0.08, "rubble" if k % 3 else "concrete")
		lump.rotation = Vector3(randf(), randf(), randf()) * TAU
	for k in 4:
		var bar := Models.box(hole, Vector3(0.09, 0.09, wide * 0.55), along * randf_range(-0.6, 0.6) * wide + Vector3.UP * randf_range(-0.5, 0.5) * tall + out * wide * 0.22, "steel")
		bar.basis = Basis.looking_at((out + Vector3(randf_range(-0.4, 0.4), randf_range(-0.5, 0.3), randf_range(-0.4, 0.4))).normalized())


## Neue Runde: Die Dächer sind wieder heil.
func clear_scars() -> void:
	for hole in get_tree().get_nodes_in_group("roof_scars"):
		hole.queue_free()


static func _hangar_arch(u: float) -> float:
	return LevelData.hangar_arch(u)


func _hangar_roof(at: Node3D) -> void:
	var hall := Models.pivot(at, Vector3.ZERO, "Hall")
	const HALF_X := 21.5
	const EAVE := 9.4
	# Am Rand läuft das Dach flach über die 9,5 m hohen Wände aus, sonst stießen deren Ecken hindurch.
	var profile := func(u: float) -> Vector3: return Vector3(0, maxf(_hangar_arch(clampf(u, -1.0, 1.0)), 9.62), u * 22.0)
	var outward := func(u: float) -> Vector3:
		var along: Vector3 = (profile.call(u + 0.01) - profile.call(u - 0.01)).normalized()
		return Vector3(0, along.z, -along.y)
	# Wellblechdach: durchgehende Wölbung, die Wellen laufen über den Bogen (Abstand 0,6 m)
	var steps := 40
	var rings_out := []
	var rings_in := []
	var x := -HALF_X
	while x <= HALF_X + 0.001:
		var ring_o := []
		var ring_i := []
		for k in steps + 1:
			var u := lerpf(-1.02, 1.02, float(k) / steps)
			var p: Vector3 = profile.call(u)
			var normal: Vector3 = outward.call(u)
			ring_o.append(Vector3(x, p.y, p.z) + normal * 0.25)
			ring_i.append(Vector3(x, p.y, p.z) + normal * 0.05)
		rings_out.append(ring_o)
		rings_in.append(ring_i)
		x += 1.0
	# Eigener Knoten: Hat das Dach Löcher, zeichnet es collapse.gd, Giebel und Pfeiler bleiben.
	var skin := Models.pivot(at, Vector3.ZERO, "Dach")
	_sheet(skin, rings_out, "corrugated", true)
	_sheet(skin, rings_in, "corrugated_in", false)
	# Dachkanten rundum schließen, sonst sieht man von unten zwischen den Blechen hindurch
	var edges := [[rings_out[0], rings_in[0]], [rings_out[-1], rings_in[-1]]]
	for k: int in [0, -1]:
		edges.append([rings_out.map(func(r: Array) -> Vector3: return r[k]), rings_in.map(func(r: Array) -> Vector3: return r[k])])
	for edge: Array in edges:
		for flip: bool in [false, true]:
			_sheet(skin, edge, "iron", flip)
	# Bogenrippen mit Nietreihen alle 4,3 m
	var rib_x := -HALF_X
	while rib_x <= HALF_X + 0.001:
		var rib := []
		for k in steps + 1:
			var u := lerpf(-1.02, 1.02, float(k) / steps)
			var p: Vector3 = profile.call(u)
			var lift: Vector3 = outward.call(u)
			var c := Vector3(rib_x, p.y, p.z) + lift * 0.2
			rib.append([c + Vector3(-0.18, 0, 0), c + Vector3(0.18, 0, 0), c + Vector3(0.18, 0, 0) + lift * 0.16, c + Vector3(-0.18, 0, 0) + lift * 0.16])
		Tank.loft(skin, rib, "iron")
		for k in range(1, steps, 2):
			var at_u := lerpf(-1.02, 1.02, float(k) / steps)
			var p: Vector3 = profile.call(at_u)
			var lift: Vector3 = outward.call(at_u)
			for side: float in [-1.0, 1.0]:
				Models.box(skin, Vector3(0.09, 0.09, 0.09), Vector3(rib_x + side * 0.27, p.y, p.z) + lift * 0.27, "steel")
		rib_x += 4.3
	# Giebel unter dem Bogen: glatt statt gestuft, vorn über dem Tor mit Laufschiene
	for side: float in [-1.0, 1.0]:
		var gx := side * 20.5
		var top := []
		var low := []
		for k in steps + 1:
			var p: Vector3 = profile.call(lerpf(-1.02, 1.02, float(k) / steps))
			top.append(Vector3(gx, p.y + 0.1, p.z))
			low.append(Vector3(gx, EAVE, p.z))
		for face: float in [-0.5, 0.5]:
			var shift := Vector3(face, 0, 0)
			var a := []
			var b := []
			for k in top.size():
				a.append(top[k] + shift)
				b.append(low[k] + shift)
			_sheet(hall, [a, b], "corrugated", face > 0.0)
		Models.box(hall, Vector3(1.2, 0.4, 38.0), Vector3(gx + side * 0.2, EAVE - 0.05, 0), "iron")   # Laufschiene der Tore
	# Die Wände sind Quader der Map (_look gibt ihnen das Blech), so verschwindet es mit jedem herausgesprengten Stück.
	for side: float in [-1.0, 1.0]:
		for i in 5:
			var px := (i - 2) * 9.0
			Models.box(hall, Vector3(0.7, 9.4, 0.5), Vector3(px, 4.7, side * 20.8), "stone")
			if i < 4:
				Models.box(hall, Vector3(5.5, 1.3, 1.1), Vector3(px + 4.5, 6.6, side * 21.5), "glass")
				for wy: float in [5.9, 7.3]:
					Models.box(hall, Vector3(5.7, 0.14, 1.2), Vector3(px + 4.5, wy, side * 21.5), "iron")
				for k in 5:
					Models.box(hall, Vector3(0.1, 1.3, 1.16), Vector3(px + 1.75 + k * 1.375, 6.6, side * 21.5), "iron")
	_hang_lights(at)
	Models.bake(hall, [], true)
	Models.bake(skin, [], true)


func _hang_lights(at: Node3D) -> void:
	for side: float in [-1.0, 1.0]:
		for lx: float in [-12.0, 0.0, 12.0]:
			_tube_light(at, Vector3(lx, 10.4, side * 8.0), Vector3(4.0, 0.15, 0.5))


## Leuchte unter einem Hallendach, längs der x-Achse; aus Blender kommt ein Blechschirm mit zwei Röhren.
func _tube_light(at: Node3D, where: Vector3, size: Vector3) -> void:
	if not level.blender_look:
		Models.box(at, size, where, "white", true)
		return
	var shade := Kulisse.part("hallenleuchte")
	shade.position = where
	shade.scale.x = size.x / 3.0
	at.add_child(shade)
	for side: float in [-0.12, 0.12]:
		var tube := Models.cylinder(at, 0.035, size.x * 0.92, where + Vector3(0, 0.05, side), "white", 10)
		tube.rotation.z = PI / 2.0
		tube.material_override = Models.material("white", true)


## Offene Fläche aus Reihen gleich vieler Punkte, ohne die Enden einer Reihe zu verbinden.
func _sheet(parent: Node3D, rings: Array, color: String, flip: bool) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(Models.COLORS[color])
	st.set_uv(Models.Surfaces.layer(color))
	for i in rings.size() - 1:
		for k in rings[i].size() - 1:
			var a0: Vector3 = rings[i][k]
			var a1: Vector3 = rings[i][k + 1]
			var b0: Vector3 = rings[i + 1][k]
			var b1: Vector3 = rings[i + 1][k + 1]
			for v: Vector3 in ([a0, b1, a1, a0, b0, b1] if flip else [a0, a1, b1, a0, b1, b0]):
				st.add_vertex(v)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = Models.Surfaces.baked()
	parent.add_child(mi)


## Tragendes Bauteil: mit `look fein` haben Beton, Stein und Holz gerundete Kanten, Pfosten sind rund. Putz bleibt
## gerade, sonst zeigt die Hauswand an jedem Feld eine Rille.
func _part(parent: Node3D, size: Vector3, c: Vector3, color: String) -> void:
	if not level.fine_look or not color in ["concrete", "stone", "wood"]:
		Models.box(parent, size, c, color)
	elif color == "wood" and maxf(size.x, size.z) < 0.7 and size.y > 1.5:
		Models.cylinder(parent, size.x * 0.5, size.y, c, "wood", 14)
	else:
		Models.round_box(parent, size, c, color, 0.13 if size.x + size.z < 1.6 else 0.07)


## Zersprungene Scheiben; nur Optik, jeder Client führt sie selbst. Zur neuen Runde sind alle wieder heil.
var _shattered := {}
var _panes := {}


func _has_pane(n: int) -> bool:
	var w := level.walls[n]
	return level.windows and not w.solid and not w.frame and not w.felled and level.blocks[w.index].material in LevelData.WINDOW_WALLS and LevelData.window_bay(w.bay, w.bays)


## Die Öffnung über Brüstungsfeld `n`
func _opening(n: int) -> AABB:
	var w := level.walls[n]
	return AABB(w.min + Vector3(0, w.max.y - w.min.y, 0), Vector3(w.max.x - w.min.x, w.base + LevelData.WINDOW_HIGH - w.max.y, w.max.z - w.min.z))


## Scheibe einsetzen, nach einem Treffer nur noch die Zacken am Rahmen.
func _glaze(bay: Node3D, n: int) -> void:
	_panes.erase(n)
	if not _has_pane(n):
		return
	var hole := _opening(n)
	var axis := 0 if hole.size.x >= hole.size.z else 2
	var pane := Node3D.new()
	bay.add_child(pane)
	_panes[n] = pane
	if not _shattered.has(n):
		Models.box(pane, _glass(n).size, hole.get_center(), "pane").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var bar := Vector3(0.05, 0.05, 0.05)
		bar.y = hole.size.y
		Models.box(pane, bar, hole.get_center(), "deck_wood")
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 5000 + n
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := Vector2(hole.size[axis] / 2.0 - 0.07, hole.size.y / 2.0 - 0.07)
	for side in 4:
		var edge := Vector2.RIGHT.rotated(side * PI / 2.0)
		var out := absf(edge.x) * half.x + absf(edge.y) * half.y
		var wide := absf(edge.y) * half.x + absf(edge.x) * half.y
		var at := -wide
		while at < wide - 0.05:
			var to := minf(at + rng.randf_range(0.1, 0.26), wide)
			if rng.randf() < 0.75:
				var tip := edge * (out - rng.randf_range(0.06, 0.24)) + edge.orthogonal() * rng.randf_range(at, to)
				for p: Vector2 in [edge * out + edge.orthogonal() * at, tip, edge * out + edge.orthogonal() * to]:
					var v := Vector3(0, p.y, 0)
					v[axis] = p.x
					st.add_vertex(v)
			at = to
	st.generate_normals()
	var rest := MeshInstance3D.new()
	rest.mesh = st.commit()
	rest.material_override = _shard_material()
	rest.position = hole.get_center()
	rest.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pane.add_child(rest)


static var _shard_look: StandardMaterial3D


static func _shard_material() -> StandardMaterial3D:
	if _shard_look == null:
		_shard_look = StandardMaterial3D.new()
		_shard_look.albedo_color = Color(0.78, 0.92, 0.96, 0.6)
		_shard_look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_shard_look.cull_mode = BaseMaterial3D.CULL_DISABLED
		_shard_look.roughness = 0.1
	return _shard_look


## Die Scheibe selbst, dünn in der Mitte der Öffnung.
func _glass(n: int) -> AABB:
	var hole := _opening(n)
	var size := hole.size - Vector3(0, 0.1, 0)
	size[2 if hole.size.x >= hole.size.z else 0] = 0.02
	return AABB(hole.get_center() - size / 2.0, size)


## Schuss von `from` nach `to`: Jede heile Scheibe auf dem Weg zerspringt. Zurück kommen die Stellen.
func shoot_glass(from: Vector3, to: Vector3) -> PackedVector3Array:
	var hits := PackedVector3Array()
	for n: int in _panes.keys():
		if not _shattered.has(n) and _glass(n).intersects_segment(from, to) != null:
			hits.append(_shatter(n, (to - from).normalized() * 3.0))
	return hits


## Explosion: Scheiben im Umkreis zerspringen, von ihr weg.
func blast_glass(at: Vector3, reach: float) -> PackedVector3Array:
	var hits := PackedVector3Array()
	for n: int in _panes.keys():
		var away := _opening(n).get_center() - at
		if not _shattered.has(n) and away.length() < reach:
			hits.append(_shatter(n, away.normalized() * 5.0))
	return hits


func _shatter(n: int, push: Vector3) -> Vector3:
	_shattered[n] = true
	var hole := _opening(n)
	var old: Node3D = _panes[n]
	var bay: Node3D = old.get_parent()
	old.queue_free()
	_glaze(bay, n)
	var shard := PrismMesh.new()
	shard.size = Vector3(0.12, 0.15, 0.008)
	shard.material = _shard_material()
	var rain := CPUParticles3D.new()
	rain.mesh = shard
	rain.amount = 34
	rain.lifetime = 1.1
	rain.one_shot = true
	rain.explosiveness = 1.0
	rain.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	rain.emission_box_extents = hole.size * 0.42
	rain.direction = push.normalized()
	rain.spread = 40.0
	rain.initial_velocity_min = push.length() * 0.2
	rain.initial_velocity_max = push.length()
	rain.gravity = Vector3(0, -9.8, 0)
	rain.particle_flag_rotate_y = true
	rain.angle_min = 0.0
	rain.angle_max = 360.0
	rain.scale_amount_min = 0.4
	rain.scale_amount_max = 1.3
	rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rain.position = hole.get_center()
	add_child(rain)
	rain.emitting = true
	rain.finished.connect(rain.queue_free)
	return hole.get_center()


## Zur neuen Runde sind alle Scheiben wieder ganz.
func mend_glass() -> void:
	var broken := _shattered.keys()
	_shattered.clear()
	for n: int in broken:
		if _panes.has(n):
			var old: Node3D = _panes[n]
			var bay: Node3D = old.get_parent()
			old.queue_free()
			_glaze(bay, n)


## Offenes Fenster über einem Brüstungsfeld: Holzrahmen und Fensterbank, dazwischen freie Sicht.
func _open_window(parent: Node3D, w: Dictionary, size: Vector3, c: Vector3) -> void:
	var axis := 0 if size.x >= size.z else 2
	var high := LevelData.WINDOW_HIGH - LevelData.WINDOW_LOW
	var deep: float = size[2 - axis] + 0.08
	# Kern hinter den runden Kanten von Sturz und Nachbarfeldern, sonst blitzt in den Ecken der Himmel durch.
	var core := Vector3(size[2 - axis] - 0.12, 0.62, size[2 - axis] - 0.12)
	core[axis] = size[axis] + 0.3
	Models.box(parent, core, Vector3(c.x, w.base + LevelData.WINDOW_HIGH + 0.32, c.z), _look(level.blocks[w.index].material))
	for side: float in [-1.0, 1.0]:
		var post := Vector3(deep, high, deep)
		post[axis] = 0.08
		var at := Vector3(c.x, w.max.y + high / 2.0, c.z)
		at[axis] += side * (size[axis] / 2.0 - 0.04)
		Models.round_box(parent, post, at, "deck_wood", 0.02)
	var beam := Vector3(deep, 0.08, deep)
	beam[axis] = size[axis]
	Models.round_box(parent, beam, Vector3(c.x, w.max.y + high - 0.04, c.z), "deck_wood", 0.02)
	var sill := Vector3(deep + 0.18, 0.09, deep + 0.18)
	sill[axis] = size[axis] + 0.12
	Models.round_box(parent, sill, Vector3(c.x, w.max.y + 0.01, c.z), "concrete", 0.03)


## Sockel an der Außenwand; bei Bunkern dazu eine Stahlkante unter der Schießscharte.
func _wall_trim(parent: Node3D, w: Dictionary, size: Vector3, c: Vector3, mat: int) -> void:
	Models.round_box(parent, Vector3(size.x + 0.14, 0.7, size.z + 0.14), Vector3(c.x, w.base + 0.1, c.z), "rubble" if mat == 7 else "slab", 0.07)
	if mat == 0 and size.y < 1.9:
		var ledge := Vector3(size.x, 0.07, size.z)
		ledge[2 if size.x >= size.z else 0] += 0.12
		Models.box(parent, ledge, Vector3(c.x, w.max.y, c.z), "iron")


## Bunkerdach: dicke gerundete Platte mit Erde und Gras darauf, Lüftungsrohren und Scherenfernrohr.
func _bunker_roof(parent: Node3D, lo: Vector3, hi: Vector3) -> void:
	var c := (lo + hi) / 2.0
	var size := hi - lo
	Models.round_box(parent, Vector3(size.x + 0.24, 0.5, size.z + 0.24), Vector3(c.x, hi.y - 0.26, c.z), "concrete", 0.24)
	Models.round_box(parent, Vector3(size.x - 1.0, 0.36, size.z - 1.0), Vector3(c.x, hi.y, c.z), "turf", 0.17)
	_roof_pipes(parent, lo, hi, [])


func _roof_pipes(parent: Node3D, lo: Vector3, hi: Vector3, gaps: Array[Rect2]) -> void:
	var c := (lo + hi) / 2.0
	var size := hi - lo
	if level.blender_look:
		for spot: Array in [["luefter", -size.x * 0.27, size.z * 0.2], ["luefter", size.x * 0.27, -size.z * 0.2], ["periskop", 0.0, size.z * 0.3]]:
			var at := Vector3(c.x + spot[1], hi.y, c.z + spot[2])
			if not _over_gap(gaps, at.x, at.z):
				var pipe := Kulisse.part(spot[0])
				pipe.position = at
				parent.add_child(pipe)
		return
	for side: float in [-1.0, 1.0]:
		var at := Vector3(c.x + side * size.x * 0.27, hi.y, c.z - side * size.z * 0.2)
		if _over_gap(gaps, at.x, at.z):
			continue
		Models.cylinder(parent, 0.11, 0.9, at + Vector3(0, 0.45, 0), "steel", 14)
		Models.cylinder(parent, 0.2, 0.1, at + Vector3(0, 0.92, 0), "iron", 14)
	if _over_gap(gaps, c.x, c.z + size.z * 0.3):
		return
	Models.cylinder(parent, 0.05, 1.1, Vector3(c.x, hi.y + 0.55, c.z + size.z * 0.3), "olive", 10)
	Models.box(parent, Vector3(0.34, 0.1, 0.12), Vector3(c.x, hi.y + 1.05, c.z + size.z * 0.3), "olive")


## Reihen aus halben Würfeln (tools/make_insel.py) als Lagen echter Säcke; die Kollision bleibt der Quader.
var _bag_spots: Array[Vector3] = []


## Einzelne Quader mit `look fein`; true, wenn der Block damit fertig gezeichnet ist.
func _fine_block(scenery: Node3D, mat: int, index: int, lo: Vector3, hi: Vector3) -> bool:
	var size := hi - lo
	var c := (lo + hi) / 2.0
	var floor_y := level.height(c.x, c.z)
	var rng := RandomNumberGenerator.new()
	rng.seed = index
	if mat == 0:  # Der Block, auf dem eine Flak steht: runder Betonsockel in gleicher Höhe
		for home in level.vehicle_homes:
			if home.type == 4 and Vector2(home.x - c.x, home.z - c.z).length() < 0.6:
				if level.blender_look:
					_put("flaksockel", Transform3D(Basis.IDENTITY, Vector3(c.x, hi.y, c.z)))
					return true
				Models.cylinder(scenery, 1.24, size.y, c, "concrete", 32)
				Models.cylinder(scenery, 1.29, 0.12, Vector3(c.x, hi.y - 0.1, c.z), "iron", 32)
				Models.cylinder(scenery, 1.5, 0.5, Vector3(c.x, floor_y, c.z), "slab", 32)
				return true
	if level.blender_look and _modelled_block(mat, index, lo, hi):
		return true
	match mat:
		12:
			_detail(scenery, CONT_RED, index, lo, hi)
		3:
			if maxf(size.x, size.z) > 0.6:
				return false
			_bag_spots.append(Vector3(c.x, hi.y, c.z))
		4:  # Fels: großer Brocken, der den Quader füllt, mit kleineren daran
			Models.round_box(scenery, size, c, "boulder", minf(size.x, minf(size.y, size.z)) * 0.32)
			for k in 4:
				var a := k * TAU / 4.0 + rng.randf()
				var lump := size * rng.randf_range(0.35, 0.55)
				var at := Vector3(c.x + cos(a) * size.x * 0.4, lerpf(floor_y, hi.y, rng.randf_range(0.1, 0.65)), c.z + sin(a) * size.z * 0.4)
				Models.round_box(scenery, lump, at, "rock" if k % 2 == 0 else "boulder", lump[lump.min_axis_index()] * 0.36).rotation = Vector3(rng.randf_range(-0.4, 0.4), rng.randf() * TAU, rng.randf_range(-0.4, 0.4))
		1:
			if minf(size.x, size.z) < 0.8:
				return false
			# Kiste: Bretter, Eckleisten und Deckelrahmen
			Models.box(scenery, size - Vector3(0.1, 0.06, 0.1), c, "wood")
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					Models.round_box(scenery, Vector3(0.14, size.y, 0.14), Vector3(c.x + sx * (size.x / 2.0 - 0.06), c.y, c.z + sz * (size.z / 2.0 - 0.06)), "deck_wood", 0.03)
				for y: float in [floor_y + 0.1, hi.y - 0.07]:
					Models.round_box(scenery, Vector3(size.x, 0.14, 0.1), Vector3(c.x, y, c.z + sx * (size.z / 2.0 - 0.04)), "deck_wood", 0.03)
					Models.round_box(scenery, Vector3(0.1, 0.14, size.z), Vector3(c.x + sx * (size.x / 2.0 - 0.04), y, c.z), "deck_wood", 0.03)
		6:  # Zelt: gewölbte Plane über Bögen
			var ends := [[lo.z, size.x / 2.0 + 0.1], [hi.z, size.x / 2.0 + 0.1]]
			var rings := []
			for k in 9:  # zwischen den Bögen hängt die Plane leicht durch
				var ring := []
				var sag := 0.07 * absf(sin(k * PI / 2.0))
				for i in 17:
					var a := PI * i / 16.0
					ring.append(Vector3(c.x + cos(a) * (ends[0][1] - sag), floor_y - 0.3 + pow(sin(a), 0.75) * (hi.y - floor_y + 1.2 - sag), lerpf(lo.z, hi.z, k / 8.0)))
				rings.append(ring)
			for up: bool in [false, true]:
				Tank.loft(scenery, rings, "canvas", up, true, true).material_override = Models.Surfaces.baked()
			Models.round_box(scenery, Vector3(1.8, 2.2, 0.12), Vector3(c.x, floor_y + 1.0, hi.z + 0.02), "dark", 0.05)
		FENCE:  # Blechzaun mit runden Pfosten und Rohren als Riegel
			var along := Vector3(1, 0, 0) if size.x >= size.z else Vector3(0, 0, 1)
			var reach := maxf(size.x, size.z)
			Models.box(scenery, Vector3(maxf(size.x - 0.8, 0.08), size.y, maxf(size.z - 0.8, 0.08)), c, "corrugated")
			var posts := maxi(1, roundi(reach / 4.0))
			for k in posts + 1:
				var at := c + along * (k / float(posts) - 0.5) * reach
				Models.cylinder(scenery, 0.09, 2.6, Vector3(at.x, floor_y + 1.2, at.z), "steel", 12)
			for y: float in [hi.y, hi.y - 1.2]:
				Models.rod(scenery, Vector3(c.x, y, c.z) - along * reach / 2.0, Vector3(c.x, y, c.z) + along * reach / 2.0, 0.06, "steel")
		_:
			if mat in [0, 7, 10]:
				_part(scenery, size, c, BOX_COLORS[mat])
				return not (mat == 0 and hi.y - floor_y > 2.4)
			return false
	return true


## Quader, für die es ein Modell aus Blender gibt, auf ihre Maße gebracht; false, wenn es keins gibt.
func _modelled_block(mat: int, index: int, lo: Vector3, hi: Vector3) -> bool:
	var size := hi - lo
	var c := (lo + hi) / 2.0
	var floor_y := level.height(c.x, c.z)
	var lengthwise := size.x >= size.z
	var along := Basis(Vector3.UP, 0.0 if lengthwise else PI / 2.0)
	var reach := maxf(size.x, size.z)
	match mat:
		12:  # zwei Container nebeneinander
			var fit := along * Basis.from_scale(Vector3(reach / 14.0, (hi.y - floor_y) / 3.0, minf(size.x, size.z) / 5.0))
			for side: float in [-1.0, 1.0]:
				_put("container_rot" if side < 0.0 else "container_blau", Transform3D(fit, Vector3(c.x, floor_y, c.z) + fit * Vector3(0, 0, side * 1.26)))
		CONT_RED, CONT_BLUE, CONT_GREEN, CONT_ORANGE:  # Stapel zu je 2,7 m, die Farbe wechselt je Lage wie in _detail
			const TINTS := ["cont_red", "cont_blue", "cont_green", "cont_orange"]
			const STACKS := ["stapel_rot", "stapel_blau", "stapel_gruen", "stapel_orange"]
			var own := TINTS.find(BOX_COLORS[mat])
			var count := maxi(1, roundi((hi.y - floor_y) / 2.7))
			var high := (hi.y - floor_y) / count
			for k in count:
				var turn := along * Basis(Vector3.UP, PI * ((index + k) % 2))
				_put(STACKS[own if k == 0 or own == 3 else (own + k + index) % 3],
					Transform3D(turn * Basis.from_scale(Vector3(reach / 9.6, high / 2.7, minf(size.x, size.z) / 2.9)), Vector3(c.x, floor_y + k * high, c.z)))
		4:  # Fels: vier Formen, in Vierteldrehungen, damit er den Quader füllt
			var quarter := index % 4
			var fit := size if quarter % 2 == 0 else Vector3(size.z, size.y, size.x)
			_put("fels_%d" % (index / 4 % 4), Transform3D(Basis(Vector3.UP, quarter * PI / 2.0) * Basis.from_scale(fit), c))
		1:  # Kisten, bei doppelter Höhe zwei übereinander
			if minf(size.x, size.z) < 0.8:
				return false
			var big := size.x > 1.6
			var own := Vector3(2.0, 1.3, 2.0) if big else Vector3(1.2, 1.0, 1.2)
			var stack := maxi(1, roundi(size.y / own.y))
			for k in stack:
				var turn := Basis(Vector3.UP, (index + k) % 4 * PI / 2.0)
				_put("kiste_gross" if big else "kiste", Transform3D(turn * Basis.from_scale(Vector3(size.x / own.x, size.y / stack / own.y, size.z / own.z)), Vector3(c.x, lo.y + k * size.y / stack, c.z)))
		6:
			_put("zelt", Transform3D(Basis.from_scale(Vector3(size.x / 11.0, (hi.y - floor_y) / 3.0, size.z / 8.0)), Vector3(c.x, floor_y, c.z)))
		FENCE:
			_put("zaun", Transform3D(along * Basis.from_scale(Vector3(reach / 4.0, 1.0, 1.0)), Vector3(c.x, hi.y - 2.2, c.z)))
		TRUCK:  # Fahrtrichtung je nach Ort wie in _detail
			var flip := fposmod(c.x * 13.0 + c.z * 7.0, 2.0) < 1.0
			var truck := Kulisse.part("lastwagen", "Netz", Models.Surfaces.fine())
			truck.transform = Transform3D(Basis(Vector3.UP, (PI / 2.0 if lengthwise else 0.0) + (PI if flip else 0.0)) * Basis.from_scale(Vector3.ONE * reach / Truck.LENGTH), Vector3(c.x, floor_y, c.z))
			add_child(truck)
		_:
			return false
	return true


## Büsche mit `look fein`: [Netz, Lage], kachelweise als MultiMesh
var _shrubs: Array[Array] = []


func _plant_shrubs() -> void:
	var tiles := {}
	for spot: Array in _shrubs:
		var at: Vector3 = spot[1].origin
		tiles.get_or_add(Vector3i(floori(at.x / 60.0), floori(at.z / 60.0), spot[0]), []).append(spot[1])
	for key: Vector3i in tiles:
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.mesh = Greenery.bush(key.z)
		many.instance_count = tiles[key].size()
		for i in many.instance_count:
			many.set_instance_transform(i, tiles[key][i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = many
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)


## Läuferverband: Jede Lage nutzt jeden zweiten Platz der Reihe, die nächste die anderen.
func _lay_bags() -> void:
	const LAYERS := 4
	var tiles := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 1945
	for i in _bag_spots.size():
		var p := _bag_spots[i]
		var way := Vector3.ZERO
		for k: int in [i - 1, i + 1]:
			if k >= 0 and k < _bag_spots.size():
				var d := _bag_spots[k] - p
				d.y = 0.0
				if d.length() < 0.75:
					way += d if k > i else -d
		var step := way.length() / (2.0 if way.length() > 0.75 else 1.0)
		if step < 0.1:
			step = 0.45
			way = Vector3.RIGHT
		var floor_y := level.height(p.x, p.z)
		var high := (p.y - floor_y) / LAYERS
		for layer in LAYERS:
			if (i + layer) % 2 == 0:
				var turn := Basis(Vector3.UP, atan2(-way.z, way.x) + rng.randf_range(-0.09, 0.09)) * Basis(Vector3.RIGHT, rng.randf_range(-0.07, 0.07))
				var at := Vector3(p.x, floor_y + (layer + 0.5) * high, p.z) + Vector3(-way.z, 0, way.x).normalized() * rng.randf_range(-0.03, 0.03)
				tiles.get_or_add(Vector2i((Vector2(p.x, p.z) / 40.0).floor()), []).append(Transform3D(turn * Basis.from_scale(Vector3(step * 2.12, high * 1.3, 0.52)), at))
	for spots: Array in tiles.values():
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.use_colors = true
		many.mesh = Kulisse.mesh("sandsack") if level.blender_look else Models.sack(true)
		many.instance_count = spots.size()
		for i in spots.size():
			many.set_instance_transform(i, spots[i])
			many.set_instance_color(i, (Models.COLORS.burlap as Color).darkened(0.05 + 0.2 * absf(sin(i * 2.7))))
		var node := MultiMeshInstance3D.new()
		node.multimesh = many
		node.material_override = Models.Surfaces.sacking()
		add_child(node)


## Runder Stamm mit Wurzelansatz, oben schlanker.
func _round_trunk(parent: Node3D, width: float, from: Vector3, to: Vector3, color: String) -> void:
	var length := from.distance_to(to)
	for part: Array in [[width * 0.5, width * 0.34, 0.0, 1.0], [width * 0.85, width * 0.47, -0.02, 0.13]]:
		var mesh := CylinderMesh.new()
		mesh.bottom_radius = part[0]
		mesh.top_radius = part[1]
		mesh.height = length * (part[3] - part[2])
		mesh.radial_segments = 14
		mesh.rings = 0
		var mi := Models._instance(parent, mesh, from.lerp(to, (part[2] + part[3]) / 2.0), color, false)
		mi.quaternion = Quaternion(Vector3.UP, (to - from).normalized())


## Aufbauten, die nur zur Optik gehören; die Kollision ist immer der Quader.
## Ast als gedrehter Rindenblock von `from` nach `to`; im Laub durch die Lücken zu sehen.
func _branch(parent: Node3D, from: Vector3, to: Vector3, thick: float) -> void:
	if level.fine_look:
		Models.rod(parent, from, to, thick * 0.5, "bark")
		return
	var part := Models.box(parent, Vector3(thick, thick, from.distance_to(to) + thick), (from + to) / 2.0, "bark")
	part.basis = Basis.looking_at(to - from, Vector3.UP if absf((to - from).normalized().y) < 0.99 else Vector3.RIGHT)


## Kachel, in der die Bäume zu einem Netz verbunden sind; fällt einer, entsteht nur sie neu.
const GROVE := 32.0
var _groves := {}
var _logs := {}


func _grove_of(n: int) -> Vector2i:
	var lo: Vector3 = level.trees[n].min
	return Vector2i(floori(lo.x / GROVE), floori(lo.z / GROVE))


func _plant_trees() -> void:
	for n in level.trees.size():
		var key := _grove_of(n)
		if not _groves.has(key):
			_groves[key] = {"trees": [], "node": null}
		_groves[key].trees.append(n)
	for key: Vector2i in _groves:
		_bake_grove(key)
		building.emit()
	if level.fine_look:
		_gather_crowns()


func _bake_grove(key: Vector2i) -> void:
	var grove: Dictionary = _groves[key]
	if grove.node != null:
		grove.node.queue_free()
	var node := Node3D.new()
	add_child(node)
	for n: int in grove.trees:
		if not level.trees[n].felled:
			_trunk(node, n)
			_crown(node, n)
	Models.bake(node, [], true)
	for part in node.get_children():
		if _canopy.has(part.get_meta("crown", -1)):  # steht schon dort
			node.remove_child(part)
			part.free()
	grove.node = node


static var _cores := {}


## Dunkler Kern einer Laubkrone; ein Netz je Form für alle Bäume.
static func _crown_core(kind: int) -> Mesh:
	if not _cores.has(kind):
		var model := Node3D.new()
		for part: Array in Greenery.clumps(kind):
			Models.blob(model, part[1] * 1.7, part[0], "leaf_dark")
		Models.bake(model, [], true)
		_cores[kind] = (model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
		model.free()
	return _cores[kind]


## Kantenlänge der Kacheln, in denen gleiche Laubkronen gemeinsam gezeichnet werden.
const CANOPY := 96.0
## Weiter weg als das (ab Kachelmitte) genügt der Kern: Einzelne Blätter sieht man dort im Dunst nicht mehr.
const CANOPY_LEAVES := 220.0
## Je Baum seine Plätze darin: [MultiMesh, Nummer, Lage]. Fällt er, verschwindet nur seine Krone.
var _canopy := {}


## Nimmt die Kronen aller Kacheln von `_groves` aus deren Netzen heraus und fasst sie zusammen.
func _gather_crowns() -> void:
	var same := {}
	for grove: Dictionary in _groves.values():
		for part: Node in grove.node.get_children():
			if part.has_meta("crown"):
				var at: Vector3 = part.position
				same.get_or_add([floori(at.x / CANOPY), floori(at.z / CANOPY), part.mesh], []).append(part)
	for key: Array in same:
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.mesh = key[2]
		many.instance_count = same[key].size()
		var all := MultiMeshInstance3D.new()
		all.multimesh = many
		all.cast_shadow = same[key][0].cast_shadow
		all.material_override = same[key][0].material_override
		if key[2] in Greenery._crowns or same[key][0].has_meta("leaves"):
			all.visibility_range_end = CANOPY_LEAVES
			all.add_to_group(Graphics.LEAVES)
		add_child(all)
		for i in many.instance_count:
			var part: MeshInstance3D = same[key][i]
			many.set_instance_transform(i, part.transform)
			_canopy.get_or_add(part.get_meta("crown"), []).append([many, i, part.transform])
			part.get_parent().remove_child(part)
			part.free()


func _show_crown(n: int, shown: bool) -> void:
	for spot: Array in _canopy.get(n, []):
		spot[0].set_instance_transform(spot[1], spot[2] if shown else Transform3D(Basis.from_scale(Vector3.ZERO), spot[2].origin))


func _trunk(parent: Node3D, n: int) -> void:
	var t := level.trees[n]
	var size: Vector3 = t.max - t.min
	var c: Vector3 = (t.min + t.max) / 2.0
	var index: int = t.block
	if level.blender_look and int(level.blocks[index].material) in [FIR, SNOWFIR, JUNGLE]:
		_modelled_tree(parent, n, ["Holz"])
		return
	if level.blender_look and int(level.blocks[index].material) in [5, PALM]:
		var palm := int(level.blocks[index].material) == PALM
		var root := Vector3(c.x, tree_foot(n).y, c.z)
		var wood := Kulisse.part("palme" if palm else "baum_%d" % (index % Greenery.VARIANTS), "Holz")
		if palm:  # 8,5 m hoch gebaut, geneigt bis unter die Krone
			wood.transform = Transform3D(Basis(Vector3.RIGHT, Vector3(_palm_lean(index), t.max.y + 2.5 - root.y, 0) / 8.5, Vector3.BACK), root)
		else:
			wood.transform = Transform3D(Basis(Vector3.UP, _tree_turn(index)), root)
		wood.set_meta("crown", n)  # wird wie die Krone gemeinsam gezeichnet
		parent.add_child(wood)
		return
	if level.fine_look and int(level.blocks[index].material) in [5, PALM]:
		var foot := Vector3(c.x, tree_foot(n).y, c.z)
		if int(level.blocks[index].material) == PALM:
			_round_trunk(parent, size.x * 0.7, foot, Vector3(c.x + _palm_lean(index), t.max.y + 2.5, c.z), "palm_bark")
			for k in 9:  # Blattnarben
				var at := foot.lerp(Vector3(c.x + _palm_lean(index), t.max.y + 2.5, c.z), 0.16 + k * 0.09)
				Models.cylinder(parent, size.x * (0.35 - k * 0.011), 0.09, at, "bark", 14)
		else:
			_round_trunk(parent, size.x, foot, Vector3(c.x, t.max.y, c.z), "bark")
		return
	match int(level.blocks[index].material):
		PALM:
			Models.box(parent, size, c, "palm_trunk")
			Models.box(parent, Vector3(0.6, 3.0, 0.6), Vector3(c.x + _palm_lean(index) * 0.5, t.max.y + 1.0, c.z), "palm_trunk")
		JUNGLE:
			var tall := _jungle_rise(index)
			Models.box(parent, size, c, "palm_trunk")
			Models.box(parent, Vector3(0.8, tall, 0.8), Vector3(c.x, t.max.y + tall / 2.0, c.z), "palm_trunk")
		_:
			Models.box(parent, size, c, "bark")


## Tanne oder Urwaldbaum aus Blender; `parts` sind die Netze, die jetzt gebraucht werden.
func _modelled_tree(parent: Node3D, n: int, parts: Array[String]) -> void:
	var index: int = level.trees[n].block
	var mat := int(level.blocks[index].material)
	var root := tree_foot(n)
	var name := "tanne" if mat == FIR else "tanne_schnee"
	var wide := 0.92 + index % 3 * 0.08
	var fit := Vector3(wide, 0.9 + index % 4 * 0.07, wide)
	if mat == JUNGLE:  # 10 m bis zur Krone gebaut
		name = "urwald_%d" % (index % 2)
		wide = 0.95 + index % 3 * 0.1
		fit = Vector3(wide, (level.trees[n].max.y + _jungle_rise(index) - root.y) / 10.0, wide)
	for part: String in parts:
		var node := Kulisse.part(name, part, {"Blatt": Models.Surfaces.leaves(), "Kern": Models.Surfaces.foliage()}.get(part))
		node.transform = Transform3D(Basis(Vector3.UP, _tree_turn(index)) * Basis.from_scale(fit), root)
		if part == "Blatt":
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # den Schatten wirft der Kern
			node.set_meta("leaves", true)
		node.set_meta("crown", n)
		parent.add_child(node)


static func _tree_turn(index: int) -> float:
	return fmod(index * 2.399, TAU)


## So weit neigt sich die Palme `index` oben zur Seite.
func _palm_lean(index: int) -> float:
	return (index % 5 - 2) * 0.35


## So weit ragt der Dschungelbaum `index` über seinen Kollisionsquader hinaus.
func _jungle_rise(index: int) -> float:
	return 3.0 + index % 4


static var _fronds: ArrayMesh


## Palmkrone aus gebogenen, gefiederten Wedeln; ein Netz für alle Palmen.
static func _palm_fronds() -> ArrayMesh:
	if _fronds != null:
		return _fronds
	const LEAFLETS := 17
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_uv(Vector2(0, 1))
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	# Das Licht fällt auf beide Seiten wie von oben, sonst wäre die Unterseite schwarz.
	var face := func(a: Vector3, b: Vector3, c: Vector3, ca: Color, cc: Color) -> void:
		var n := (b - a).cross(c - a).normalized()
		n = ((n if n.y > 0.0 else -n) + Vector3.UP * 0.6).normalized()
		for v: Vector3 in [a, b, c]:
			st.set_normal(n)
			st.set_color(cc if v == c else ca)
			st.add_vertex(v)
	# Kränze: [Anzahl, Anstieg, Durchhang, Länge, Farbe]; der unterste ist welk
	for ring: Array in [[5, 1.0, 0.27, 3.0, Color("6fa23a")], [7, 0.5, 0.21, 3.7, Color("5b9433")], [6, 0.05, 0.17, 3.5, Color("4a7f2c")], [4, -0.9, 0.12, 2.2, Color("93733c")]]:
		var count: int = ring[0]
		var shift := rng.randf() * TAU
		for k in count:
			var a := shift + (k + rng.randf_range(-0.22, 0.22)) * TAU / count
			var ahead := Vector3(sin(a), 0, cos(a))
			var side := Vector3(ahead.z, 0, -ahead.x)
			var climb: float = ring[1] + rng.randf_range(-0.12, 0.12)
			var reach: float = ring[3] * rng.randf_range(0.9, 1.1)
			var base: Color = ring[4]
			var spine := func(t: float) -> Vector3:
				var s := t * reach
				return ahead * (s * (1.0 - 0.1 * t) + 0.12) + Vector3.UP * (climb * s - ring[2] * s * s)
			for j in 8:  # Mittelrippe
				var p: Vector3 = spine.call(j / 8.0)
				var q: Vector3 = spine.call((j + 1) / 8.0)
				var w0 := side * lerpf(0.07, 0.015, j / 8.0)
				var w1 := side * lerpf(0.07, 0.015, (j + 1) / 8.0)
				var rib := base.lerp(Color("a8a052"), 0.5)
				face.call(p - w0, p + w0, q + w1, rib, rib)
				face.call(p - w0, q - w1, q + w1, rib, rib)
			for j in LEAFLETS:
				var t := lerpf(0.1, 0.99, j / float(LEAFLETS - 1))
				var p: Vector3 = spine.call(t)
				var on: Vector3 = (spine.call(minf(t + 0.03, 1.03)) - p).normalized()
				var long := 0.25 + 0.85 * sin(PI * clampf(t * 0.8 + 0.14, 0.0, 1.0))
				for s: float in [-1.0, 1.0]:
					var way := (side * s * (1.0 - 0.45 * t) + on * (0.45 + 0.5 * t) + Vector3.DOWN * rng.randf_range(0.25, 0.5)).normalized()
					var wide := on * 0.095
					var middle := p + way * long * 0.45 + Vector3.UP * 0.05
					var tint := base.darkened(rng.randf_range(0.0, 0.18))
					face.call(p - wide * 0.6, middle - wide, middle + wide, tint, tint)
					face.call(p - wide * 0.6, p + wide * 0.6, middle + wide, tint, tint)
					face.call(middle - wide, middle + wide, p + way * long + Vector3.DOWN * long * 0.12, tint, base.lightened(0.14))
	for k in 5:  # Kokosnüsse
		var nut := SphereMesh.new()
		nut.radius = 0.15
		nut.height = 0.32
		nut.radial_segments = 8
		nut.rings = 4
		var arrays := nut.get_mesh_arrays()
		var at := Vector3(sin(k * TAU / 5.0) * 0.27, -0.2, cos(k * TAU / 5.0) * 0.27)
		for i: int in arrays[Mesh.ARRAY_INDEX]:
			st.set_normal(arrays[Mesh.ARRAY_NORMAL][i])
			st.set_color(Color("6b4a2a") if k % 2 == 0 else Color("6f7a35"))
			st.add_vertex(arrays[Mesh.ARRAY_VERTEX][i] + at)
	_fronds = st.commit()
	return _fronds


func _palm_crown(parent: Node3D, n: int, index: int, c: Vector3, top: float) -> void:
	if level.blender_look:
		var leaves := Kulisse.part("palme", "Blatt", Models.Surfaces.leaves())
		leaves.transform = Transform3D(Basis(Vector3.UP, index * 0.7) * Basis.from_scale(Vector3.ONE * (0.92 + index % 4 * 0.07)), Vector3(c.x + _palm_lean(index), top + 2.4, c.z))
		leaves.set_meta("crown", n)
		parent.add_child(leaves)
		return
	var crown := Models.pivot(parent, Vector3(c.x + _palm_lean(index), top + 2.4, c.z))
	crown.rotation.y = index * 0.7
	if level.fine_look:
		var fronds := MeshInstance3D.new()
		fronds.mesh = _palm_fronds()
		fronds.material_override = Models.Surfaces.leaves()
		fronds.scale = Vector3.ONE * (0.92 + index % 4 * 0.07)
		crown.add_child(fronds)
		return
	for i in 7:
		var leaf_at := Models.pivot(crown, Vector3.ZERO)
		leaf_at.rotation.y = i * TAU / 7.0
		var inner := Models.box(leaf_at, Vector3(0.9, 0.14, 2.2), Vector3(0, 0.25, -1.1), "palm_leaf" if i % 2 == 0 else "leaf")
		inner.rotation.x = 0.25
		var outer := Models.box(leaf_at, Vector3(0.7, 0.12, 2.0), Vector3(0, 0.05, -2.9), "palm_leaf" if i % 2 == 0 else "leaf")
		outer.rotation.x = -0.55
	Models.box(crown, Vector3(0.9, 0.6, 0.9), Vector3(0, -0.1, 0), "palm_trunk")


func _fir_crown(parent: Node3D, index: int, c: Vector3, floor_y: float, snow: bool) -> void:
	for i in 4:
		var w := 4.8 - i * 1.15 + index % 3 * 0.3
		var y := floor_y + 2.4 + i * 1.7
		Models.frustum(parent, Vector3(w, 2.2, w), 0.4, Vector3(c.x, y, c.z), "fir" if (i + index) % 2 == 0 else "fir_light")
		if snow:
			Models.frustum(parent, Vector3(w * 0.74, 0.95, w * 0.74), 0.5, Vector3(c.x, y + 0.72, c.z), "snow")


## Ausladende, gestufte Krone auf hohem Stamm, unten etwas Gestrüpp.
func _jungle_crown(parent: Node3D, index: int, c: Vector3, floor_y: float, top: float) -> void:
	var r := 6.4 + index % 3 * 0.8
	top += _jungle_rise(index)
	Models.box(parent, Vector3(r, 1.8, r), Vector3(c.x, top, c.z), "leaf_dark")
	Models.box(parent, Vector3(r * 0.72, 1.6, r * 0.8), Vector3(c.x + 0.4, top + 1.6, c.z - 0.3), "leaf")
	Models.box(parent, Vector3(r * 0.5, 1.2, r * 0.42), Vector3(c.x - 1.6, top - 2.2, c.z + 1.2), "leaf")
	Models.box(parent, Vector3(2.4, 1.1, 2.0), Vector3(c.x + 0.8, floor_y + 0.4, c.z + 0.6), "leaf_dark")


## Äste vom Stamm in die Krone, Krone in Blöcken, Größe wechselt mit der Nummer.
func _crown(parent: Node3D, n: int) -> void:
	var index: int = level.trees[n].block
	var c: Vector3 = (level.trees[n].min + level.trees[n].max) / 2.0
	var floor_y := level.height(c.x, c.z)
	var top: float = level.trees[n].max.y
	var mat: int = level.blocks[index].material
	if level.blender_look and mat in [FIR, SNOWFIR, JUNGLE]:
		_modelled_tree(parent, n, ["Kern", "Blatt"])
		return
	match mat:
		PALM:
			_palm_crown(parent, n, index, c, top)
			return
		FIR, SNOWFIR:
			_fir_crown(parent, index, c, floor_y, mat == SNOWFIR)
			return
		JUNGLE:
			_jungle_crown(parent, index, c, floor_y, top)
			return
	var r := 4.6 + (index * 7 % 5) * 0.35
	if level.blender_look:  # Blätter auf Laubballen um die Äste, die zum Stamm gehören
		for name: String in ["Kern", "Blatt"]:
			var part := Kulisse.part("baum_%d" % (index % Greenery.VARIANTS), name, Models.Surfaces.leaves() if name == "Blatt" else Models.Surfaces.foliage())
			part.transform = Transform3D(Basis(Vector3.UP, _tree_turn(index)) * Basis.from_scale(Vector3(r / Greenery.CROWN, 1, r / Greenery.CROWN)), Vector3(c.x, floor_y, c.z))
			if name == "Blatt":
				part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # den Schatten wirft der Kern
				part.set_meta("leaves", true)
			part.set_meta("crown", n)
			parent.add_child(part)
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = index
	var turn := rng.randf() * TAU
	# Äste bleiben in der Hauptkrone (r × 3,4 × r um floor_y + 5), damit nichts herausragt.
	var reach := r / 2.0 - 0.6
	var inside := func(q: Vector3) -> Vector3:
		return Vector3(clampf(q.x, c.x - reach, c.x + reach), minf(q.y, floor_y + 6.2), clampf(q.z, c.z - reach, c.z + reach))
	for k in 5:
		var a := turn + k * TAU / 5.0 + rng.randf_range(-0.3, 0.3)
		var out := Vector3(cos(a), 0, sin(a))
		var from := Vector3(c.x, floor_y + rng.randf_range(3.4, 4.6), c.z)
		var to: Vector3 = inside.call(from + out * r * rng.randf_range(0.3, 0.4) + Vector3(0, rng.randf_range(0.8, 1.4), 0))
		_branch(parent, from, to, 0.3)
		var tip: Vector3 = inside.call(to + out.rotated(Vector3.UP, rng.randf_range(-0.9, 0.9)) * r * 0.15 + Vector3(0, rng.randf_range(0.3, 0.7), 0))
		_branch(parent, to, tip, 0.16)
	var leaf := "leaf" if index % 3 != 0 else "leaf_dark"
	if level.fine_look:  # Blätter auf Laubballen um die Äste
		var kind := index % Greenery.VARIANTS
		var fit := r / Greenery.CROWN
		var spin := Basis(Vector3.UP, turn)
		for mesh: Mesh in [_crown_core(kind), Greenery.crown(kind)]:
			var part := MeshInstance3D.new()
			part.mesh = mesh
			part.transform = Transform3D(spin * Basis.from_scale(Vector3(fit, 1, fit)), Vector3(c.x, floor_y, c.z))
			if mesh == Greenery.crown(kind):
				part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # den Schatten wirft der Kern
			part.set_meta("crown", n)
			parent.add_child(part)
		return
	Models.box(parent, Vector3(r, 3.4, r), Vector3(c.x, floor_y + 5.0, c.z), leaf)
	Models.box(parent, Vector3(r * 0.65, 1.5, r * 0.65), Vector3(c.x + 0.3, floor_y + 7.3, c.z - 0.2), "leaf")
	Models.box(parent, Vector3(r * 1.2, 2.0, r * 0.7), Vector3(c.x, floor_y + 4.6, c.z + 0.2), "leaf_dark")


## Fuß eines Baums auf dem Boden.
func tree_foot(n: int) -> Vector3:
	var c: Vector3 = (level.trees[n].min + level.trees[n].max) / 2.0
	return Vector3(c.x, level.height(c.x, c.z), c.z)


## Baum `n` fällt in Richtung `dir` (waagerecht) um und bleibt ohne Krone als Stamm liegen.
func fell_tree(n: int, dir: Vector3, animate: bool) -> void:
	_bake_grove(_grove_of(n))
	_show_crown(n, false)
	var foot := tree_foot(n)
	var log := Node3D.new()
	add_child(log)
	log.position = foot
	var trunk := Models.pivot(log, -foot)
	_trunk(trunk, n)
	Models.bake(trunk, [], true)
	var crown: Node3D = null
	if animate:
		crown = Models.pivot(log, Vector3(0, 5.0, 0))
		var leaves := Models.pivot(crown, -foot - Vector3(0, 5.0, 0))
		_crown(leaves, n)
		Models.bake(leaves, [], true)
	_logs[n] = log
	# Am Hang liegt der Stamm auf dem Boden auf.
	var far := foot + dir * 5.0
	var angle := PI / 2.0 - clampf(atan2(level.height(far.x, far.z) - foot.y, 5.0), -0.6, 0.6)
	var axis := Vector3.UP.cross(dir).normalized()
	var thick: float = (level.trees[n].max.x - level.trees[n].min.x) * 0.4
	var lean := func(k: float) -> void:
		log.basis = Basis(axis, angle * k)
		log.position.y = foot.y + thick * k
	if not animate:
		lean.call(1.0)
		return
	var tw := log.create_tween()
	tw.tween_method(lean, 0.0, 1.0, 1.0).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_property(crown, "scale", Vector3.ONE * 0.01, 0.45)
	tw.tween_callback(crown.queue_free)


## Zur neuen Runde steht der Baum wieder.
func raise_tree(n: int) -> void:
	if _logs.has(n):
		_logs[n].queue_free()
		_logs.erase(n)
	_bake_grove(_grove_of(n))
	_show_crown(n, true)


func _detail(scenery: Node3D, mat: int, index: int, lo: Vector3, hi: Vector3) -> void:
	var size := hi - lo
	var c := (lo + hi) / 2.0
	var floor_y := level.height(c.x, c.z)
	match mat:
		0 when hi.y - floor_y > 2.4:  # Bunker: umlaufende Brüstung und Sehschlitze; niedrige Sockel bleiben glatt
			Models.box(scenery, Vector3(size.x + 1.0, 0.7, size.z + 1.0), Vector3(c.x, hi.y - 0.2, c.z), "stone")
			for side: float in [-1.0, 1.0]:
				Models.box(scenery, Vector3(size.x * 0.6, 0.6, 0.1), Vector3(c.x, floor_y + 2.0, c.z + side * (size.z / 2.0 + 0.02)), "dark")
				Models.box(scenery, Vector3(0.1, 0.6, size.z * 0.6), Vector3(c.x + side * (size.x / 2.0 + 0.02), floor_y + 2.0, c.z), "dark")
		6:  # Zelt: abgestufter First
			Models.box(scenery, Vector3(size.x * 0.7, 0.6, size.z + 0.2), Vector3(c.x, hi.y + 0.3, c.z), "hull")
			Models.box(scenery, Vector3(size.x * 0.35, 0.5, size.z + 0.3), Vector3(c.x, hi.y + 0.8, c.z), "canvas")
			Models.box(scenery, Vector3(1.8, 2.0, 0.1), Vector3(c.x, floor_y + 1.0, hi.z + 0.02), "dark")
		8:  # Baracke: Wellblechdach, Tor, Fenster
			var along_x := size.x >= size.z
			for i in 3:
				var k := 1.0 - i * 0.3
				var roof := Vector3(size.x + 0.8, 0.55, (size.z + 0.8) * k) if along_x else Vector3((size.x + 0.8) * k, 0.55, size.z + 0.8)
				Models.box(scenery, roof, Vector3(c.x, hi.y + 0.25 + i * 0.5, c.z), "steel" if i % 2 == 0 else "concrete")
			Models.box(scenery, Vector3(0.1, 3.0, 3.2) if along_x else Vector3(3.2, 3.0, 0.1), Vector3(hi.x + 0.02, floor_y + 1.5, c.z) if along_x else Vector3(c.x, floor_y + 1.5, hi.z + 0.02), "dark")
			for i in 4:
				var t := (i - 1.5) * 0.22
				for side: float in [-1.0, 1.0]:
					if along_x:
						Models.box(scenery, Vector3(1.4, 0.9, 0.08), Vector3(c.x + t * size.x, floor_y + 2.6, c.z + side * (size.z / 2.0 + 0.02)), "dark")
					else:
						Models.box(scenery, Vector3(0.08, 0.9, 1.4), Vector3(c.x + side * (size.x / 2.0 + 0.02), floor_y + 2.6, c.z + t * size.z), "dark")
		12:  # Container: Sicken und Tür
			for i in 5:
				Models.box(scenery, Vector3(0.25, size.y * 0.5, size.z + 0.12), Vector3(c.x + (i - 2) * size.x * 0.2, floor_y + 1.5, c.z), "roof")
			Models.box(scenery, Vector3(0.08, 2.2, size.z * 0.8), Vector3(hi.x + 0.02, floor_y + 1.4, c.z), "dark")
		CONT_RED, CONT_BLUE, CONT_GREEN, CONT_ORANGE:  # Stapel zu je 2,7 m, die Farbe wechselt je Lage
			const TINTS := ["cont_red", "cont_blue", "cont_green", "cont_orange"]
			var own := TINTS.find(BOX_COLORS[mat])
			var lagen := maxi(1, roundi((hi.y - floor_y) / 2.7))
			var lang := size.x > size.z
			for k in lagen:
				var tint: String = TINTS[own if k == 0 or own == 3 else (own + k + index) % 3]
				var y := floor_y + k * 2.7
				Models.box(scenery, Vector3(size.x + 0.04, 2.6, size.z + 0.04), Vector3(c.x, y + 1.3, c.z), tint)
				Models.box(scenery, Vector3(size.x + 0.08, 0.12, size.z + 0.08), Vector3(c.x, y + 2.64, c.z), "dark")
				for i in 9:
					var u := (i - 4) * maxf(size.x, size.z) * 0.105
					Models.box(scenery, Vector3(0.3, 2.1, size.z + 0.18) if lang else Vector3(size.x + 0.18, 2.1, 0.3), Vector3(c.x + (u if lang else 0.0), y + 1.3, c.z + (0.0 if lang else u)), tint)
				Models.box(scenery, Vector3(size.x + 0.12, 2.2, 0.1) if lang else Vector3(0.1, 2.2, size.z + 0.12), Vector3(c.x, y + 1.3, c.z), "dark")
		ADOBE:  # Lehmbau: rote Dachkante, bei Türmen und Häusern Fensterluken
			Models.box(scenery, Vector3(size.x + 0.4, 0.5, size.z + 0.4), Vector3(c.x, hi.y + 0.2, c.z), "adobe_dark")
			if minf(size.x, size.z) > 6.0:
				for side: float in [-1.0, 1.0]:
					Models.box(scenery, Vector3(1.0, 1.2, size.z + 0.08), Vector3(c.x + side * size.x * 0.25, hi.y - 1.6, c.z), "dark")
					Models.box(scenery, Vector3(size.x + 0.08, 1.2, 1.0), Vector3(c.x, hi.y - 1.6, c.z + side * size.z * 0.25), "dark")
		TEMPLE:
			if index % 2 == 0:
				Models.box(scenery, Vector3(size.x * 0.6, 0.12, size.z + 0.1), Vector3(c.x + size.x * 0.12, hi.y, c.z), "moss")
		ICE:
			Models.box(scenery, Vector3(size.x * 0.8, 0.4, size.z * 0.8), Vector3(c.x, hi.y + 0.1, c.z), "snow")
		13:  # Treibstofftank: Rundung angedeutet, Ringe, Sockel
			Models.box(scenery, Vector3(size.x - 0.6, 0.7, size.z * 0.6), Vector3(c.x, hi.y + 0.3, c.z), "concrete")
			for i in 3:
				Models.box(scenery, Vector3(0.4, size.y * 0.9, size.z + 0.3), Vector3(c.x + (i - 1) * size.x * 0.36, floor_y + size.y * 0.25, c.z), "steel")
		FENCE:  # Zaun: helle Pfosten und Querriegel
			var flat := size.x >= size.z
			var reach := maxf(size.x, size.z)
			var posts := maxi(1, roundi(reach / 4.0))
			for i in posts + 1:
				var u := (i / float(posts) - 0.5) * reach
				Models.box(scenery, Vector3(0.36, 2.5, 0.36), Vector3(c.x + (u if flat else 0.0), floor_y + 1.2, c.z + (0.0 if flat else u)), "steel")
			Models.box(scenery, Vector3(reach, 0.14, 0.4) if flat else Vector3(0.4, 0.14, reach), Vector3(c.x, hi.y - 0.1, c.z), "steel")
		PARKED_PLANE:  # Abgestelltes Flugzeug ohne Propeller, Nase nach Osten
			var plane := Models.vehicle(3, "neutral")  # Wracks gehören keinem
			plane.get_node("Body/Prop").free()
			plane.position = Vector3(c.x, floor_y, c.z)
			plane.rotation.y = -PI / 2.0
			scenery.add_child(plane)
		TRUCK:  # Abgestellter Lastwagen, auf seinen Quader skaliert; Fahrtrichtung je nach Ort
			var truck := Truck.build()
			var lengthwise := size.z >= size.x
			truck.scale = Vector3.ONE * maxf(size.x, size.z) / Truck.LENGTH
			var flip := fposmod(c.x * 13.0 + c.z * 7.0, 2.0) < 1.0
			truck.rotation.y = (0.0 if lengthwise else PI / 2.0) + (PI if flip else 0.0)
			truck.position = Vector3(c.x, floor_y, c.z)
			scenery.add_child(truck)


## Bitmasken der eroberten und der gerade offenen Ziele.
func set_goals(done: int, open: int, neutral := 0) -> void:
	for i in flags.size():
		var color := "flag_neutral" if neutral & (1 << i) else "flag_ours" if done & (1 << i) else "flag_theirs"
		var cloth: MeshInstance3D = flags[i].cloth
		cloth.material_override = Models.material(color)
		var ring: MeshInstance3D = flags[i].ring
		ring.material_override = Models.material(color, true)
		ring.visible = ((done | open) & (1 << i)) != 0


## Bitmaske der Ziele, deren Schränke das eigene Team gerade versorgen.
func set_lockers(open: int) -> void:
	for i in _locker_lamps.size():
		var l: Dictionary = level.lockers[i]
		var serves: bool = l.hq == level.team if l.hq >= 0 else (open & (1 << int(l.goal))) != 0
		_locker_lamps[i].material_override = Models.material("lamp_open" if serves else "lamp_shut", true)
