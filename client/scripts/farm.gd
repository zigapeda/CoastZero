extends RefCounted
## Zeichnet Bauernhof und Flussbrücken der Küste (`prop` in client/level/coast.txt, erzeugt von tools/make_coast.py).
## Hier entsteht nur, was man sieht; aufgehalten wird man von den Quadern und Decks der Map.

const KINDS := ["farmhouse", "barn", "shed", "tractor", "bale", "bale_upright", "bale_stack", "fence", "bridge", "bridge_broken"]


## Wandhöhe der Häuser, auf der ihr Dachstuhl sitzt
const EAVES := {"farmhouse": 4.0, "barn": 5.4, "shed": 3.0}


## `at` steht am Boden, `turn` ist die Drehung in Grad, `extra` die Länge eines Zauns. `loft` nimmt den Dachstuhl auf,
## der mit dem Haus einstürzt; die Dachflächen stehen darin einzeln in der Gruppe "tiles".
static func build(kind: String, at: Node3D, turn: float, extra: float, level: LevelData, loft: Node3D = null) -> void:
	at.rotation.y = deg_to_rad(turn)
	if loft == null:
		loft = at
	else:
		loft.rotation.y = at.rotation.y
	match kind:
		"farmhouse":
			_gable(loft, 13.0, 9.0, EAVES.farmhouse, "plaster", "tile", false)
			Models.box(at, Vector3(1.1, 8.6, 1.1), Vector3(-3.6, 4.3, -2.4), "brick")
			Models.box(at, Vector3(12.0, 0.08, 8.0), Vector3(0, 0.02, 0), "wood")
		"barn":
			_gable(loft, 17.0, 11.0, EAVES.barn, "wood", "corten", true)
			Models.box(at, Vector3(16.0, 0.08, 10.0), Vector3(0, 0.02, 0), "dark")
		"shed":
			_gable(loft, 7.0, 5.5, EAVES.shed, "wood", "corrugated", false)
		"tractor":
			_tractor(at)
		"bale":
			_bale(at, Vector3(0, 0.8, 0), false)
		"bale_upright":
			_bale(at, Vector3(0, 0.7, 0), true)
		"bale_stack":
			for spot: Vector3 in [Vector3(0, 0.8, -0.86), Vector3(0, 0.8, 0.86), Vector3(0, 2.24, 0)]:
				_bale(at, spot, false)
		"fence":
			_fence(at, extra, level)
		"bridge":
			_bridge(at)
		"bridge_broken":
			_bridge_broken(at)


## Satteldach mit First längs x auf Mauern der Höhe `h`; am Ende +x fehlen Ziegel, dort stehen nur noch Sparren.
static func _gable(at: Node3D, w: float, d: float, h: float, wall: String, cover: String, burnt: bool) -> void:
	var beam := "dark" if burnt else "wood"
	for i in 6:  # Giebel über der heilen Stirnwand
		Models.box(at, Vector3(0.6, d * 0.07, d * (1.0 - (i + 1.0) / 6.0) + 0.3), Vector3(-w / 2.0 + 0.35, h + (i + 0.5) * d * 0.07, 0), wall)
	var rise := d * 0.42
	var pitch := atan2(rise, d / 2.0)
	var reach := sqrt(rise * rise + d * d / 4.0) + 0.5
	var bays := int(w / 1.5)
	for i in bays:
		var x := -w / 2.0 + (i + 0.5) * w / bays
		for side: float in [-1.0, 1.0]:
			Models.box(at, Vector3(0.18, 0.22, reach), Vector3(x, h + rise / 2.0, side * d / 4.0), beam).rotation.x = side * pitch
			var gone := i > bays * 0.55 and side > 0.0 or i > bays * 0.8 or (i * 7 + int(side)) % 9 == 0
			if not gone:
				var tile := Models.pivot(at, Vector3(x, h + rise / 2.0 + 0.15, side * d / 4.0))
				tile.add_to_group("tiles")
				Models.box(tile, Vector3(w / bays + 0.02, 0.14, reach), Vector3.ZERO, cover).rotation.x = side * pitch
	Models.box(at, Vector3(w * 0.6, 0.3, 0.3), Vector3(-w * 0.2, h + rise + 0.1, 0), beam)


static func _wheel(at: Node3D, radius: float, width: float, where: Vector3, color: String) -> void:
	Models.cylinder(at, radius, width, where, color, 14).rotation.z = PI / 2.0


## Ausgebrannter Traktor, Kühler nach -z
static func _tractor(root: Node3D) -> void:
	Models.cylinder(root, 2.9, 0.06, Vector3(0, 0.03, 0), "soot", 20).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var at := Models.pivot(root, Vector3.ZERO)
	at.scale = Vector3.ONE * 1.15
	at.rotation.z = deg_to_rad(4.0)
	Models.box(at, Vector3(0.9, 0.7, 2.0), Vector3(0, 1.15, -0.9), "rust")
	Models.box(at, Vector3(0.8, 0.5, 1.6), Vector3(0, 0.75, 0.4), "iron")
	Models.box(at, Vector3(0.7, 0.55, 0.08), Vector3(0, 1.12, -1.93), "dark")
	Models.box(at, Vector3(0.5, 0.12, 1.2), Vector3(0, 1.55, -0.9), "corten_dark")
	Models.cylinder(at, 0.06, 1.1, Vector3(0.25, 2.0, -1.1), "dark", 8)
	for side: float in [-1.0, 1.0]:
		_wheel(at, 0.85, 0.45, Vector3(side * 0.95, 0.8, 0.9), "dark")
		_wheel(at, 0.4, 0.5, Vector3(side * 0.95, 0.8, 0.9), "rust")
		_wheel(at, 0.42, 0.28, Vector3(side * 0.62, 0.4, -1.6), "dark")
		Models.box(at, Vector3(0.5, 0.1, 1.3), Vector3(side * 0.95, 1.72, 0.9), "corten")
		for z: float in [0.3, 1.5]:
			Models.box(at, Vector3(0.07, 1.3, 0.07), Vector3(side * 0.55, 2.0, z), "iron")
	Models.box(at, Vector3(1.3, 0.07, 1.4), Vector3(0.1, 2.65, 0.9), "corten_dark").rotation.z = deg_to_rad(9.0)
	Models.box(at, Vector3(0.5, 0.1, 0.45), Vector3(0, 1.35, 1.0), "dark")
	Models.box(at, Vector3(0.5, 0.5, 0.08), Vector3(0, 1.6, 1.25), "dark")


## Rundballen: liegend mit der Achse längs x oder stehend
static func _bale(at: Node3D, where: Vector3, upright: bool) -> void:
	var roll := Models.pivot(at, where)
	if not upright:
		roll.rotation.z = PI / 2.0
	Models.cylinder(roll, 0.85, 1.4, Vector3.ZERO, "straw", 18)
	for y: float in [-0.4, 0.4]:
		Models.cylinder(roll, 0.865, 0.06, Vector3(0, y, 0), "burlap", 18)
	for end: float in [-0.7, 0.7]:
		Models.cylinder(roll, 0.5, 0.03, Vector3(0, end, 0), "burlap", 14)


## Weidezaun längs x, der dem Gelände folgt; einige Felder fehlen. Man geht hindurch.
static func _fence(at: Node3D, length: float, level: LevelData) -> void:
	var count := int(length / 2.2)
	var along := at.basis.x
	for i in count:
		if i % 5 == 3:
			continue
		var u := (i + 0.5) / count * length - length / 2.0
		var spot := at.position + along * u
		var field := Models.pivot(at, Vector3(u, level.height(spot.x, spot.z) - at.position.y, 0))
		Models.box(field, Vector3(0.16, 1.2, 0.16), Vector3(-1.1, 0.6, 0), "wood")
		for y: float in [0.5, 0.95]:
			Models.box(field, Vector3(2.2, 0.12, 0.08), Vector3(0, y, 0), "wood").rotation.z = deg_to_rad((i % 3 - 1) * 3.0)


static func _post(at: Node3D, x: float, z: float) -> void:
	Models.box(at, Vector3(0.35, 1.0, 0.35), Vector3(x, 0.5, z), "stone")


## Heile Betonbrücke, 18 x 7 m, Fahrbahn auf Höhe 0
static func _bridge(at: Node3D) -> void:
	Models.box(at, Vector3(18.0, 0.55, 7.0), Vector3(0, -0.275, 0), "church")
	for side: float in [-1.0, 1.0]:
		Models.box(at, Vector3(1.6, 4.4, 6.6), Vector3(side * 5.2, -2.7, 0), "stone")
		Models.box(at, Vector3(14.0, 0.2, 0.3), Vector3(0, 1.0, side * 3.33), "stone")
		for i in 8:
			_post(at, -6.65 + i * 1.9, side * 3.33)


## Eingestürzt: zwei Stümpfe (4 bis 9 m von der Mitte), Platten im Wasser und ein Bohlensteg auf z = +1 oder -1
static func _bridge_broken(at: Node3D) -> void:
	# Bei 90 Grad liegt der Steg der Map (x + 1) auf der anderen Seite.
	var lane := Models.pivot(at, Vector3(0, 0, (Vector3(1, 0, 0) if absf(at.basis.x.x) < 0.5 else Vector3(0, 0, 1)).dot(at.basis.z)))
	var away := -signf(lane.position.z)
	for side: float in [-1.0, 1.0]:
		Models.box(at, Vector3(5.0, 0.55, 6.0), Vector3(side * 6.5, -0.275, 0), "church")
		Models.box(at, Vector3(1.4, 4.4, 5.6), Vector3(side * 5.2, -2.7, 0), "stone")
		for i in 3:
			_post(at, side * (8.6 - i * 1.7), away * 2.8)
		Models.box(at, Vector3(3.6, 0.2, 0.3), Vector3(side * 6.9, 1.0, away * 2.8), "stone")
		for i in 6:  # verbogene Bewehrung an der Bruchkante
			var bar := Models.box(at, Vector3(1.3, 0.05, 0.05), Vector3(side * 3.6, -0.3, -2.6 + i * 1.04), "rust")
			bar.rotation = Vector3(0, deg_to_rad(i * 9.0 - 22.0), side * -deg_to_rad(10.0 + i * 7.0))
		for i in 5:  # Trümmer auf dem Stumpf, passend zum Quader der Map
			var a := i * 2.4
			var s := 0.55 + i * 0.12
			Models.frustum(at, Vector3(s * 1.4, s, s * 1.2), 0.6, Vector3(side * 7.0 + cos(a) * 0.55, s * 0.45, away * 1.8 + sin(a) * 0.55), "rubble").rotation.y = a
	for slab: Array in [[Vector3(3.6, 0.5, 3.0), Vector3(-1.0, -2.0, away * 1.2), Vector3(8, 12, -24)], [Vector3(2.4, 0.5, 2.2), Vector3(1.7, -2.1, away * 1.7), Vector3(-12, -20, 18)],
			[Vector3(1.8, 0.5, 1.4), Vector3(0.4, -2.3, -away * 2.4), Vector3(14, 30, 10)]]:
		Models.box(at, slab[0], slab[1], "church").rotation_degrees = slab[2]
	for i in 4:
		Models.box(lane, Vector3(9.0, 0.12, 0.46), Vector3((i % 2) * 0.3 - 0.15, 0.0, (i - 1.5) * 0.5), "wood")
