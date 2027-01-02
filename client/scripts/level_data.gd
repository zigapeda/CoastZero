class_name LevelData
extends RefCounted
## Liest eine Map aus level/ (dieselbe Datei wie der Server) und bildet Kollision und
## Infanteriebewegung exakt wie server/src/level.rs nach.

const DIR := "res://level"
const DEFAULT := "coast"
## Anzeigenamen; Reihenfolge wie MAPS im Server.
const TITLES := {"coast": "Küste", "flusstal": "Flusstal", "flugplatz": "Flugplatz", "silo": "Letztes Signal", "stadt": "Stadt", "insel": "Insel",
	"hafen": "Hafen", "oelfeld": "Ölfeld", "polar": "Polarstation", "staudamm": "Staudamm", "dschungel": "Dschungel", "bunker": "Bunker", "insel_konzept": "Insel (Konzept)"}
## Startseiten von Team 1, vorwärts und in Gegenrichtung; wie `sides` im Server.
const SIDES := {"coast": ["Flugzeugträger", "Festland"], "flusstal": ["Südwestbasis", "Nordostbasis"], "flugplatz": ["Südwestbasis", "Nordostbasis"],
	"silo": ["Westkehre", "Silokammer"], "stadt": ["Stützpunkt Süd", "Stützpunkt Nord"], "insel": ["Flugzeugträger", "Nordplateau"],
	"hafen": ["Landseite", "Hafenamt"], "oelfeld": ["Südlager", "Nordlager"], "polar": ["Südlager", "Nordlager"], "staudamm": ["Tal", "Westplateau"], "dschungel": ["Südwestbasis", "Nordostbasis"],
	"bunker": ["Südlager", "Sperrzone"],
	"insel_konzept": ["Flugzeugträger", "Nordplateau"]}
## Spielmodi aus Sicht einer Seite, Reihenfolge wie `level::Mode` im Server.
enum Mode { ATTACK, DEFEND, BATTLE }
const MODE_TITLES := ["Angriff", "Verteidigung", "Gefecht"]
## Fahrzeugarten, die fest an einem Ziel stehen: Kanone, Flak, MG.
const FIXED_GUNS := [4, 5, 7]
## Tiefer kommt niemand zu Fuß (Maps mit Höhenraster).
const DEEP := -1.2
const SWIM_FEET := -1.3
## Uferböschung von Seen (wie im Server).
const BANK := 2.0
const BANK_CREEP := 0.02
const UNDER_DECK := -0.6
const SWIM_SPEED := 2.8
const SWIM_SPRINT := 4.0
## Von höheren Kanten, etwa Brücken, fällt man (wie im Server).
const MAX_STEP_DOWN := 0.7
## Breite, Höhe und Tiefe eines Schranks, Reichweite und Blickwinkel zum Benutzen, Material (wie im Server)
const LOCKER_SIZE := Vector3(1.0, 1.9, 0.5)
const LOCKER_REACH := 2.0
const LOCKER_VIEW := 1.0
const MAT_LOCKER := 36
## Kantenlänge der Suchfelder für Quader und ihr Rand.
const BUCKET := 16.0
const BUCKET_MARGIN := 1.0
const WALK := 5.0
const SPRINT := 7.5
const WADE_FACTOR := 0.6
const HALF := 0.4
## Körpergröße für Decken und Stürze; so hohe Stufen steigt man ohne Sprung.
const BODY_HEIGHT := 1.8
const TUCK_HEIGHT := 1.3
const STEP_UP := 0.45
## So niedrige Quader (`box`) überspringt man wie ein Fenster; wie VAULT_HEIGHT im Server.
const VAULT_HEIGHT := 1.2
const SCOPE_PACE := 0.45
const JUMP_SPEED := 5.5
## Rumpf eines Landungsboots, wie `Boat` im Server.
const BOAT_HALF_WIDTH := 1.65
const BOAT_HALF_LEN := 3.6
const BOAT_TOP := 1.4
## Material der Bäume; umgefallen liegt ihr Quader außerhalb der Welt.
## Baum, Palme, Tanne, verschneite Tanne, Dschungelbaum; wie MAT_TREES im Server.
const TREES: Array[int] = [5, 17, 18, 19, 29]
const TREE_WINDOW := 64
const NOWHERE := Vector3(1e6, -1e6, 1e6)
const BOAT_PUSH := 0.5
const GRAVITY := 15.0
## Suchfelder für `solid`-Quader; der Rand deckt Körper und einen Schritt ab.
const SOLID_BUCKET := 2.0
const SOLID_MARGIN := 0.8
## Bloßes Berühren zählt nicht; so entscheiden f32 (Server) und f64 (Client) gleich.
const SKIN := 0.001
## Wie HELD_SLACK im Server: Spielraum an der Naht zwischen Bauteil und Gelände.
const HELD_SLACK := 0.05
## Anteil des spitzen Bugs an der Länge eines Kriegsschiffs (BOW_SHARE im Server)
const BOW_SHARE := 0.3
## Fahrzeugart Kreuzer (KIND_CRUISER im Server)
const CRUISER := 8
## Transportflugzeug (KIND_TRANSPORT im Server)
const TRANSPORT := 9
## Beiboote: Abstand des Startplatzes zur Bordwand und Höhe über dem Wasser, wie DAVIT_REACH und DAVIT_HEIGHT im Server.
const DAVIT_REACH := 4.0
const DAVIT_HEIGHT := 1.4

const BTN_FWD := 1
const BTN_BACK := 2
const BTN_LEFT := 4
const BTN_RIGHT := 8
const BTN_SPRINT := 16
const BTN_FIRE := 32
const BTN_UP := 64
const BTN_DOWN := 128

var xmin := -100.0
var xmax := 100.0
var zmin := -100.0
var zmax := 100.0
var waterline := 80.0
## Seen über dem Meeresspiegel: Rechteck x0, z0, x1, z1 und Wasserspiegel `y`, wie Lake im Server.
var lakes: Array[Dictionary] = []
var wade := 96.0
var heights: Array[Vector2] = []
## Steilere Hänge sind zu Fuß gesperrt (Höhenmeter je Meter).
var climb := INF
## Höhenraster; leer bei Maps mit reinem z-Profil.
var grid := PackedFloat32Array()
var grid_origin := Vector2.ZERO
var grid_cell := 1.0
var grid_nx := 0
var grid_nz := 0
## Granattrichter: x, z, Radius, Tiefe
var craters: Array[Vector4] = []
## {x, z, half_len, half_width, cos, sin, y, angle}
var decks: Array[Dictionary] = []
## Bodenfarben, ein Byte je Feld
var paint := PackedByteArray()
var paint_size := Vector2i.ZERO
## {kind: String, x, z, team}
## `look fein`: rund schattiertes Gelände, weiche Bodenübergänge, runde Kronen (nur Optik).
var fine_look := false
## `look fein blender`: Fahrzeuge, Kulisse und Pflanzen aus Blender statt aus dem Spielcode (nur Optik).
var blender_look := false
## `look fein blender asphalt`: Dunkle Bodenfelder sind Straßen statt Vulkangestein.
var asphalt_look := false
var windows := false
## Bahnen [x1, z1, x2, z2, Breite, Mittellinie] und Landeplätze für den Bodenshader (nur Optik)
var lanes: Array[PackedFloat64Array] = []
var pads: PackedVector2Array = []
var props: Array[Dictionary] = []
var labels := PackedStringArray(["A", "B", "C", "D", "E"])
## Bäume, die ein Panzer umfahren kann: {block, min, max, felled}; Gegenstück zu Level::trees im Server.
var trees: Array[Dictionary] = []
## Wandstücke, die Explosionen herausreißen: {solid, index, min, max, felled, bay, bays, width, base}; wie Level::walls im Server.
## Pfosten, Stürze und Dächer (`frame`) fallen nur mit dem ganzen Haus; `roof` ist die Nummer seines Dachs in `walls` oder -1.
## `bay` zählt die Felder einer Wand, `width` ist deren ganze Länge. Dachfelder haben `panel`: ihr Platz (Spalte, Reihe) im Dach.
var walls: Array[Dictionary] = []
## Wachtürme: x, z, deck (Oberkante des Bodens), roof (Dach in `walls`)
var lookouts: Array[Dictionary] = []
## Feste Dächer von Hangar und Kontrollturm: roof (Dach in `walls`), cover (Quader gegen Schüsse und Sicht)
var shells: Array[Dictionary] = []
const MAT_WALLS := [0, 1, 2, 7, 8, 10, 23]
const SOLID_WALLS := [0, 8, 9]
const SOLID_SLAB := 1
## Bunker mit Schießscharten, siehe split_box im Server; wie viele Treffer sie aushalten, weiß nur er.
const SLIT_WALL := 5.0
const SLIT_LOW := 1.3
const SLIT_HIGH := 1.85
## Offene Fenster (`fenster`), wie WINDOW und MAT_WINDOWS im Server
const WINDOW_LOW := 1.1
const WINDOW_HIGH := 2.1
const WINDOW_WALLS := [2, 7, 8, 23]
const WALL_BAY := 1.0
const WALL_POST := 0.4
const WALL_HOLE := 2.6
const HOUSE_FIELDS := 4
## Türme und Hangars: wie BUILDINGS im Server. half: halbe Grundfläche, tall und mat: Quader, die dazugehören,
## roof: Größe des Dachs, lift: seine Unterkante. Das Dach zeichnet level_view.gd; was es aufhält, steht in `shells` und `lookouts`.
const HANGAR_HOLE := 6.0
const BUILDINGS := {
	"tower": {"half": Vector2(2.0, 2.0), "tall": 5.0, "mat": 1, "roof": Vector3(4.4, 1.25, 4.4), "lift": 4.85},
	"hangar": {"half": Vector2(21.1, 22.1), "tall": 9.5, "mat": 11, "roof": Vector3(43.0, 0.5, 44.0), "lift": 10.5},
	"control": {"half": Vector2(1.0, 1.0), "tall": 20.0, "mat": 0, "roof": Vector3(12.4, 4.0, 12.4), "lift": 19.2},
}
const SHAFT_FOOT := 4.0
## Dachfelder, siehe roof_panels im Server
const PANEL := 1.5
const ARCH_PANELS := Vector2i(14, 22)
## Dächer mit Feldern: roof (Nummer in `walls`), count (Spalten, Reihen), wall und block (erste Nummer), lo und hi (Umriss)
var ceilings: Array[Dictionary] = []
## Wachtürme zum Hinaufklettern; Gegenstück: `Lookout` in server/src/level.rs
const LOOKOUT_DECK := 5.15
const LOOKOUT_HALF := 2.3
const LOOKOUT_RAIL := 1.62
const LOOKOUT_HEADROOM := 2.27
const LADDER_HALF := 0.7
const LADDER_NEAR := 2.2
const LADDER_FAR := 3.0
const LADDER_Z := 2.6
const LADDER_SPEED := 2.4
## Leitern an beiden Bordwänden: Lage längs als Anteil der halben Schiffslänge, wie im Server.
const CARRIER_LADDERS: Array[float] = [-0.6, 0.0, 0.6]
const WARSHIP_LADDERS: Array[float] = [-0.6, 0.372]
const SHIP_LADDER_REACH := 0.9
const SHIP_LADDER_HANG := 0.42
const STURDY_ROOFS := [27, 30]
## {min: Vector3, max: Vector3, material: int, top: float}
var blocks: Array[Dictionary] = []
## Freistehende Quader (Wände, Decken, Stufen): man kann auf, unter und über ihnen sein.
var solid_min := PackedVector3Array()
var solid_max := PackedVector3Array()
## {material, side}: side ist die dunkle Innenseite einer Wand (n, o, s, w) oder leer.
var solid_look: Array[Dictionary] = []
## {min, max, material, side}: Kulisse ohne Kollision
var decos: Array[Dictionary] = []
## Himmelsfarbe, Nebeldichte und wahlweise Wasserfarbe der Map; leer = Standard
var sky := PackedStringArray()
var objectives: Array[Dictionary] = []
## Schränke (`locker`): {medical, goal, hq, pos, yaw}; hq ist das Team des Hauptquartiers oder -1 an einem Ziel; Gegenstück: `Locker` in server/src/level.rs
var lockers: Array[Dictionary] = []
## Flugplätze (`airfield`) und Träger: {goal, hq, from, to, width, margin}; hq ist das Team, dem er immer gehört, oder -1 an einem Ziel.
## Gegenstück: `Airfield` in server/src/airfield.rs
var airfields: Array[Dictionary] = []
var vehicle_homes: Array[Dictionary] = []
## Boot -> {ship, at, yaw}: sein Kreuzer und seine Lage daran (rechts, Höhe zum Deck, hinten), wie World::davit im Server.
var davits := {}
var strips: Array[Dictionary] = []
## Gesperrte Hauptquartiere als {team, area, top}, höchstens eines je Team: aus den Zeilen "hq", sonst aus den
## Startplätzen. Nur wer mit den Füßen unter `top` ist, steht darin (Bunker: unterstes Geschoss).
var hqs: Array[Dictionary] = []
## Rand der Sperrzone um die Startplätze und Mindestabstand zum Kreis eines Ziels (wie in server/src/level.rs)
const HQ_MARGIN := 15.0
const HQ_CLEARANCE := 20.0
## Startplätze beider Teams, nur für die Sperrzonen
var _starts: Array[PackedVector2Array] = [PackedVector2Array(), PackedVector2Array()]


## Dürfen eigene Schiffsgranaten hier nicht einschlagen? Gegnerisches HQ samt Splitterrand.
## Gegenstück: hq_closed in server/src/sim/vehicles.rs
func hq_closed(at: Vector3, margin: float) -> bool:
	return enemy_hqs().any(func(area: Rect2) -> bool: return area.grow(margin).has_point(Vector2(at.x, at.z)))


## Flächen, die für das eigene Team gesperrt sind.
func enemy_hqs() -> Array:
	return hqs.filter(func(hq: Dictionary) -> bool: return hq.team != team).map(func(hq: Dictionary) -> Rect2: return hq.area)


func in_enemy_hq(feet: Vector3) -> bool:
	return hqs.any(func(hq: Dictionary) -> bool: return hq.team != team and feet.y < hq.top and hq.area.has_point(Vector2(feet.x, feet.z)))


## Ohne eigene Zeile "hq" ist jede Basis an Land gesperrt; Schiffe nicht, und neben einem Ziel bleibt der Weg frei.
## Gegenstück: fence_bases in server/src/level.rs
func _fence_bases() -> void:
	for t in 2:
		if Array(_starts[t]).any(func(at: Vector2) -> bool: return decks.any(func(d: Dictionary) -> bool: return _on_deck(d, at.x, at.y))):
			continue
		var area := Rect2(_starts[t][0], Vector2.ZERO)
		for at in _starts[t]:
			area = area.expand(at)
		area = area.grow(HQ_MARGIN)
		var beside := func(o: Dictionary) -> bool:
			var middle := Vector2(o.x, o.z)
			return middle.distance_to(middle.clamp(area.position, area.end)) < o.radius + HQ_CLEARANCE
		if not objectives.any(beside):
			hqs.append({"team": t, "area": area, "top": INF})
var hash_value := 0
## Dateiname ohne Endung
var id := ""
## Team 1 beginnt auf der Gegenseite.
var reversed := false
## Eigene Seite: 0 = Team 1, 1 = Team 2
var team := 0
## Eigene Startseite, wie `reversed` für Team 1.
var from_back: bool:
	get: return reversed != (team == 1)
var night := false
var weather := Weather.CLEAR
## Aus eigener Sicht
var mode := Mode.BATTLE
## Abschnitt je Ziel, ab 0; leer im Gefecht.
var sections := PackedInt32Array()
## Plätze in der Basis, nur für die Einstiegskarte.
var base_spots: Array[Vector2] = []
## Zweite Basis, etwa das Kriegsschiff der Küste; ohne sie leer.
var second_base_spots: Array[Vector2] = []
var second_base_name := ""
var _buckets := {}
var _solid_buckets := {}
var _no_solids := PackedInt32Array()


## Prüfsumme der Skripte beim Programmstart, siehe `code_changed`.
static var _started_with := _code_stamp()


static func _code_stamp() -> int:
	var all := ""
	for file in DirAccess.get_files_at("res://scripts"):
		if file.ends_with(".gd"):
			all += FileAccess.get_md5("res://scripts".path_join(file))
	return all.hash()


## Wurde das Projekt geändert, während das Spiel läuft? Dann passt der geladene Code nicht mehr
## zu den Maps auf der Festplatte, und Bauteile könnten fehlen. Im fertigen Export nie der Fall.
static func code_changed() -> bool:
	return _code_stamp() != _started_with


static var _with_sections := {}


## Maps mit Abschnitten kennen Angreifer und Verteidiger, auf den anderen beginnen beide Seiten zugleich.
static func mode_of(map: String, from_back: bool) -> Mode:
	if not _with_sections.has(map):
		_with_sections[map] = FileAccess.get_file_as_string(DIR.path_join(map + ".txt")).contains("\nsections ")
	return Mode.BATTLE if not _with_sections[map] else Mode.DEFEND if from_back else Mode.ATTACK


## Was eine Seite auf dieser Startseite tut, für Menüs und Ankündigungen.
static func side_title(map: String, from_back: bool) -> String:
	var side: String = SIDES[map][int(from_back)] if SIDES.has(map) else "Basis"
	return "%s: %s" % [["Angreifen", "Verteidigen", "Gefecht"][mode_of(map, from_back)], side]


## Maps mit Lampen, auf denen es eine Nacht gibt (NIGHT_MAPS in server/src/rotation.rs).
const NIGHT_MAPS: Array[String] = ["flugplatz", "bunker"]


## Wetter wie `Weather` in server/src/rotation.rs. RANDOM gibt es nur in der Reihenfolge, gespielt wird eines der anderen.
enum Weather {CLEAR, FOG, RAIN, RANDOM}
const WEATHER_IDS: Array[String] = ["clear", "fog", "rain", "random"]
const WEATHER_TITLES: Array[String] = ["Klar", "Nebel", "Regen", "Zufällig"]


## Farbe von Horizont und Dunst; `clear` gilt bei klarer Luft.
func air(clear: Color) -> Color:
	match weather:
		Weather.FOG:
			return Color("1c232d") if night else Color("b2babf")
		Weather.RAIN:
			return Color("111821") if night else Color("8b98a3")
	return clear


static func load_map(map: String, back := false, at_night := false, own_team := 0, in_weather := Weather.CLEAR) -> LevelData:
	var path := DIR.path_join(map + ".txt")
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("Level fehlt: " + path)
		return null
	var level := LevelData.new()
	level.id = map
	level.reversed = back
	level.team = own_team
	level.night = at_night
	level.weather = in_weather
	level.parse(text)
	return level


## Tarnfarbe der Gegner, passend zum Gelände; leer für das Grün der Figuren.
func camo() -> String:
	return {"polar": "camo_snow", "oelfeld": "camo_sand", "stadt": "camo_urban", "hafen": "camo_urban"}.get(id, "")


## Die Map, die der Server gerade spielt; null, wenn sie hier fehlt oder abweicht.
static func load_by_hash(wanted: int, back := false, at_night := false, own_team := 0, in_weather := Weather.CLEAR) -> LevelData:
	for file in DirAccess.get_files_at(DIR):
		if file.ends_with(".txt") and text_hash(FileAccess.get_file_as_string(DIR.path_join(file))) == wanted:
			return load_map(file.get_basename(), back, at_night, own_team, in_weather)
	return null


static func text_hash(text: String) -> int:
	var h := 0x811c9dc5
	for byte in text.to_utf8_buffer():
		if byte != 13:
			h = ((h ^ byte) * 0x01000193) & 0xFFFFFFFF
	return h


func parse(text: String) -> void:
	hash_value = text_hash(text)
	var staged := text.contains("\nsections ")
	mode = Mode.BATTLE if not staged else Mode.DEFEND if from_back else Mode.ATTACK
	var boxes: Array[PackedStringArray] = []
	for raw in text.split("\n"):
		var line := raw.strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var p := line.split(" ", false)
		# "fwd" und "rev" gelten nur in einer Richtung, Startplätze ohne Zusatz nur vorwärts. Fahrzeuge der
		# Gegenrichtung gehören Team 2; verteidigt es, hat es dort keine. Die Nummern müssen zum Server passen.
		var theirs := false
		if p[0] == "spawn" or p.slice(1, 2) == PackedStringArray(["spawn"]):
			# Vorwärts zählt nur der Start; weiter vorn steigt man an den Zielen selbst ein.
			var back := p[0] == "rev"
			p = p.slice(int(p[0] != "spawn"))
			if back or p[1].to_int() == 0:
				_starts[int(back != reversed)].append(Vector2(p[2].to_float(), p[3].to_float()))
			if back != from_back or not back and p[1].to_int() != 0:
				continue
		if p[0] in ["fwd", "rev"]:
			theirs = (p[0] == "rev") != reversed
			p = p.slice(1)
			if theirs and (staged and not reversed or not p[0] in ["vehicle", "reservevehicle"]):
				continue
		match p[0]:
			"hq":
				var corner := Vector2(p[2].to_float(), p[3].to_float())
				hqs.append({"team": p[1].to_int(), "area": Rect2(corner, Vector2(p[4].to_float(), p[5].to_float()) - corner).abs(),
					"top": p[6].to_float() if p.size() > 6 else INF})
			"bounds":
				xmin = p[1].to_float()
				xmax = p[2].to_float()
				zmin = p[3].to_float()
				zmax = p[4].to_float()
			"lake":
				lakes.append({"x0": p[1].to_float(), "z0": p[2].to_float(), "x1": p[3].to_float(), "z1": p[4].to_float(), "y": p[5].to_float()})
			"waterline":
				waterline = p[1].to_float()
			"climb":
				climb = p[1].to_float()
			"wade":
				wade = p[1].to_float()
			"h":
				heights.append(Vector2(p[1].to_float(), p[2].to_float()))
			"grid":
				grid_origin = Vector2(p[1].to_float(), p[2].to_float())
				grid_cell = p[3].to_float()
				grid_nx = p[4].to_int()
				grid_nz = p[5].to_int()
			"r":
				for i in range(1, p.size()):
					grid.append(p[i].to_float() / 10.0)
			"crater":
				craters.append(Vector4(p[1].to_float(), p[2].to_float(), p[3].to_float(), p[4].to_float()))
			"paint":
				paint_size = Vector2i(p[2].to_int(), p[3].to_int())
			"p":
				paint.append_array(p[1].to_ascii_buffer())
			"deck":
				var angle := deg_to_rad(p[5].to_float())
				decks.append({"x": p[1].to_float(), "z": p[2].to_float(), "half_len": p[3].to_float() / 2.0, "half_width": p[4].to_float() / 2.0,
					"cos": cos(angle), "sin": sin(angle), "y": p[6].to_float(), "angle": angle, "style": p[7] if p.size() > 7 else "",
					"hull": p.size() > 7 and p[7] in ["carrier", "warship"],
					"bow": p[3].to_float() * BOW_SHARE if p.size() > 7 and p[7] == "warship" else 0.0,
					"active": true, "cruiser": -1})
			"prop":
				props.append({"kind": p[1], "x": p[2].to_float(), "z": p[3].to_float(), "team": p[4].to_int(),
					"y": p[5].to_float() if p.size() > 5 else NAN})
			"sections":
				for i in range(1, p.size()):
					sections.append(p[i].to_int() - 1)
			"labels":
				labels = p.slice(1)
			"box", "roof":
				boxes.append(p)
			"solid", "deco":
				var lo := Vector3(p[1].to_float(), p[2].to_float(), p[3].to_float())
				var hi := Vector3(p[4].to_float(), p[5].to_float(), p[6].to_float())
				var look := {"material": p[7].to_int(), "side": p[8] if p.size() > 8 else ""}
				if p[0] == "deco":
					look.merge({"min": lo, "max": hi})
					decos.append(look)
				else:
					_split_solid(lo, hi, look)
			"bahn":
				lanes.append(PackedFloat64Array(Array(p.slice(1)).map(func(v: String) -> float: return v.to_float())))
			"pad":
				pads.append(Vector2(p[1].to_float(), p[2].to_float()))
			"fenster":
				windows = true
			"look":
				fine_look = p[1] == "fein"
				blender_look = "blender" in p
				asphalt_look = "asphalt" in p
			"sky":
				sky = p.slice(1)
			"obj":
				objectives.append({"x": p[2].to_float(), "z": p[3].to_float(), "radius": p[4].to_float(), "name": " ".join(p.slice(5)), "floor": NAN})
			"locker":
				# hq0: das Hauptquartier, in dem vorwärts Team 0 beginnt
				var hq_of := (int(p[2] == "hq1") ^ int(reversed)) if p[2].begins_with("hq") else -1
				var turn := p[5].to_float()
				var across := absf(sin(deg_to_rad(turn))) >= 0.7  # schräg nur an Bord eines schrägen Schiffs, der Quader bleibt achsparallel
				var size := Vector3(LOCKER_SIZE.z, LOCKER_SIZE.y, LOCKER_SIZE.x) if across else LOCKER_SIZE
				var at := Vector3(p[3].to_float(), p[6].to_float() if p.size() > 6 else NAN, p[4].to_float())
				if p.size() > 6:  # `c`: Kollision, gezeichnet wird der Schrank selbst
					_add_solid(at - Vector3(size.x / 2.0, 0, size.z / 2.0), at + Vector3(size.x / 2.0, size.y, size.z / 2.0), {"material": SOLID_SLAB, "side": "c"}, false)
				else:
					boxes.append(PackedStringArray(["box", p[3], p[4], str(size.x), str(size.z), str(size.y), str(MAT_LOCKER)]))
				lockers.append({"medical": p[1] == "med", "goal": p[2].to_int() if hq_of < 0 else 0, "hq": hq_of, "pos": at, "yaw": deg_to_rad(turn)})
			"airfield":
				var side := (int(p[1] == "hq1") ^ int(reversed)) if p[1].begins_with("hq") else -1
				airfields.append({"goal": p[1].to_int() if side < 0 else 0, "hq": side, "from": Vector2(p[2].to_float(), p[3].to_float()),
					"to": Vector2(p[4].to_float(), p[5].to_float()), "width": p[6].to_float(), "margin": 2.0})
			"objfloor":
				objectives[p[1].to_int()].floor = p[2].to_float()
			"spawn":
				if p.size() > 5:
					second_base_name = " ".join(p.slice(5))
					second_base_spots.append(Vector2(p[2].to_float(), p[3].to_float()))
				else:
					base_spots.append(Vector2(p[2].to_float(), p[3].to_float()))
			"vehicle", "botvehicle", "reservevehicle":
				vehicle_homes.append({"type": p[1].to_int(), "x": p[2].to_float(), "z": p[3].to_float(), "yaw": deg_to_rad(p[4].to_float()), "foe": p[0] == "botvehicle" or theirs, "holder": -1, "reserve": p[0] == "reservevehicle",
					"needs": p[5].to_int() if p[0] == "vehicle" and p.size() > 5 else -1})
			"strip":
				strips.append({"x1": p[1].to_float(), "x2": p[2].to_float(), "z": p[3].to_float(), "width": p[4].to_float()})
	if hqs.is_empty():
		_fence_bases()
	_hand_out_vehicles()
	for d in decks:
		if d.hull and d.bow == 0.0:  # Träger gehören immer der ersten Startseite, wie ihre Fahrzeuge
			var along: Vector2 = Vector2(d.cos, d.sin) * d.half_len
			airfields.append({"goal": 0, "hq": int(reversed and not sections.is_empty()), "from": Vector2(d.x, d.z) + along, "to": Vector2(d.x, d.z) - along, "width": d.half_width * 2.0, "margin": 0.0})
	_bind_cruisers()
	for l in lockers:
		if is_nan(l.pos.y):
			l.pos.y = height(l.pos.x, l.pos.z)
	if has_grid():
		wade = zmax - HALF
	for p in boxes:
		var cx := p[1].to_float()
		var cz := p[2].to_float()
		var sx := p[3].to_float()
		var sz := p[4].to_float()
		var h := p[5].to_float()
		var base := height(cx, cz)
		var low := INF
		for dx: float in [-sx / 2.0, sx / 2.0]:
			for dz: float in [-sz / 2.0, sz / 2.0]:
				low = minf(low, height(cx + dx, cz + dz))
		var overhead := p[0] == "roof"
		var clearance := p[7].to_float() if overhead else 0.0
		_split_box(base, h, {
			"min": Vector3(cx - sx / 2.0, base + clearance if overhead else low - 0.5, cz - sz / 2.0),
			"max": Vector3(cx + sx / 2.0, base + clearance + h, cz + sz / 2.0),
			"material": p[6].to_int(),
			"overhead": overhead,
			"vault": not overhead and h <= VAULT_HEIGHT,
		}, not overhead and _in_building(cx, cz, h, p[6].to_int()))
		if p[0] == "box" and p[6].to_int() in TREES:
			trees.append({"block": blocks.size() - 1, "min": blocks[-1].min, "max": blocks[-1].max, "felled": false})
	for p in props:
		if BUILDINGS.has(p.kind):
			var kind: Dictionary = BUILDINGS[p.kind]
			var half: Vector3 = kind.roof / 2.0
			var c := Vector3(p.x, height(p.x, p.z) + kind.lift + half.y, p.z)
			blocks.append({"min": c - half, "max": c + half, "material": kind.mat, "overhead": true, "vault": false, "hollow": true})
	_found_houses()
	for p in props:
		if p.kind == "tower":
			for w in walls:
				if w.frame and w.roof >= 0 and walls[w.roof] == w and absf(w.min.x + w.max.x - 2.0 * p.x) < 0.01 and absf(w.min.z + w.max.z - 2.0 * p.z) < 0.01:
					lookouts.append({"x": p.x, "z": p.z, "deck": height(p.x, p.z) + LOOKOUT_DECK, "roof": w.roof, "cover": _lookout_cover(Vector3(p.x, height(p.x, p.z), p.z))})
					break
	for p in props:
		if p.kind in ["hangar", "control"]:
			for w in walls:
				if w.frame and w.roof >= 0 and walls[w.roof] == w and absf(w.min.x + w.max.x - 2.0 * p.x) < 0.01 and absf(w.min.z + w.max.z - 2.0 * p.z) < 0.01:
					var shaft: Array[Vector3] = []
					if p.kind == "control":
						for part in walls:
							if part.roof == w.roof and part != w:
								if shaft.is_empty():
									shaft.assign([part.min, part.max])
								shaft.assign([shaft[0].min(part.min), shaft[1].max(part.max)])
					shells.append({"roof": w.roof, "shaft": shaft, "cover": _roof_cover(p.kind, Vector3(p.x, height(p.x, p.z), p.z), w)})
					break
	for b in blocks:
		if b.has("hollow"):
			b.min = NOWHERE
			b.max = NOWHERE
	for t in shells + lookouts:
		blocks.append_array(t.cover)
	_fill_buckets()
	for k in solid_min.size():
		var lo := solid_min[k]
		var hi := solid_max[k]
		for i in range(floori((lo.x - SOLID_MARGIN) / SOLID_BUCKET), floori((hi.x + SOLID_MARGIN) / SOLID_BUCKET) + 1):
			for j in range(floori((lo.z - SOLID_MARGIN) / SOLID_BUCKET), floori((hi.z + SOLID_MARGIN) / SOLID_BUCKET) + 1):
				var key := Vector2i(i, j)
				if not _solid_buckets.has(key):
					_solid_buckets[key] = PackedInt32Array()
				_solid_buckets[key].append(k)


func has_floors() -> bool:
	return not solid_min.is_empty()


## Bodenhöhe eines Ziels: seine Etage (`objfloor`) oder das Gelände.
func goal_height(o: Dictionary) -> float:
	return height(o.x, o.z) if is_nan(o.floor) else float(o.floor)


func _solids_near(x: float, z: float) -> PackedInt32Array:
	return _solid_buckets.get(Vector2i(floori(x / SOLID_BUCKET), floori(z / SOLID_BUCKET)), _no_solids)


func _overlaps(k: int, x: float, z: float, half: float) -> bool:
	var lo := solid_min[k]
	var hi := solid_max[k]
	return x + half > lo.x + SKIN and x - half < hi.x - SKIN and z + half > lo.z + SKIN and z - half < hi.z - SKIN


func _obstructs(k: int, feet: float, body: float) -> bool:
	return solid_max[k].y > feet + STEP_UP and solid_min[k].y < feet + body - SKIN


## Boden unter jemandem, dessen Füße auf Höhe `feet` sind.
func floor_at(x: float, z: float, feet: float) -> float:
	var y := footing(x, z, feet)
	for b: Dictionary in _buckets.get(Vector2i(floori(x / BUCKET), floori(z / BUCKET)), []):
		var hi: Vector3 = b.max
		var lo: Vector3 = b.min
		if b.vault and hi.y > y and hi.y <= feet + STEP_UP + SKIN \
				and x + HALF > lo.x + SKIN and x - HALF < hi.x - SKIN and z + HALF > lo.z + SKIN and z - HALF < hi.z - SKIN:
			y = hi.y
	for k in _solids_near(x, z):
		var top := solid_max[k].y
		if top > y and top <= feet + STEP_UP and _overlaps(k, x, z, HALF):
			y = top
	return y


## Kein Platz zum Stehen auf Höhe `feet`.
func blocked(x: float, z: float, feet: float, half: float, body := BODY_HEIGHT) -> bool:
	for k in _solids_near(x, z):
		if _obstructs(k, feet, body) and _overlaps(k, x, z, half):
			return true
	return false


## Ein 30-Hz-Schritt zu Fuß samt Springen, Fallen, Stufen und Decken.
## Liefert [Vector2(x, z), Fußhöhe, vy]; Gegenstück: step_foot in server/src/level.rs
func step_foot(pos: Vector2, feet: float, vy: float, yaw: float, buttons: int, dt: float, pace: float, jump: bool) -> Array:
	for t in lookouts:
		if absf(pos.x - t.x) < 4.0 and absf(pos.y - t.z) < 4.0 and not walls[t.roof].felled:
			var done := _step_lookout(t, pos, feet, vy, yaw, buttons, dt, pace, jump)
			if not done.is_empty():
				return done
	for d in decks:
		if d.hull:
			var done := _step_ship_ladder(d, pos, feet, vy, yaw, buttons, dt, pace, jump)
			if not done.is_empty():
				return done
	# In der Luft und in engen Öffnungen zieht man die Beine an, so geht es durch Fenster.
	var body := TUCK_HEIGHT if vy != 0.0 or blocked(pos.x, pos.y, feet, HALF) else BODY_HEIGHT
	var grounded := vy == 0.0 and feet <= floor_at(pos.x, pos.y, feet) + 0.001
	if swims(pos.x, pos.y, feet):
		jump = false
	var to := move_infantry(pos, feet, yaw, buttons, dt * pace, body)
	var ground_y := floor_at(to.x, to.y, feet)
	if ground_y > feet and blocked(to.x, to.y, ground_y, HALF, body):
		to = pos
		ground_y = floor_at(to.x, to.y, feet)
	if grounded:
		if jump:
			vy = JUMP_SPEED
		elif feet - ground_y <= (STEP_UP if has_floors() else MAX_STEP_DOWN):
			return [to, ground_y, 0.0]
	vy -= GRAVITY * dt
	var y := feet + vy * dt
	if vy > 0.0:
		for k in _solids_near(to.x, to.y):
			var under := solid_min[k].y
			if solid_max[k].y > feet + BODY_HEIGHT and under > feet + 1.0 and y + BODY_HEIGHT > under and _overlaps(k, to.x, to.y, HALF):
				y = maxf(under - BODY_HEIGHT, feet)
				vy = -SKIN
	if y <= ground_y:
		return [to, ground_y, 0.0]
	return [to, y, vy]


## Grundriss je Fahrzeugtyp: [Mitte quer, Mitte längs, halbe Breite, halbe Länge, Höhe von, bis]; vorn ist -z.
## Gegenstück: footprint_parts in server/src/level.rs
const FOOTPRINTS := {
	0: [[0.0, 0.0, BOAT_HALF_WIDTH, BOAT_HALF_LEN, 0.0, BOAT_TOP]],
	1: [[0.0, 0.0, 2.34, 3.25, 0.0, 2.7]],
	2: [[0.0, -0.58, 1.15, 2.43, 0.0, 2.6], [0.0, 3.98, 0.29, 2.12, 1.4, 3.55]],
	3: [[0.0, -1.55, 0.8, 2.05, 0.0, 2.5], [0.0, 2.15, 0.45, 1.65, 0.0, 2.2], [0.0, -0.05, 5.1, 1.15, 0.7, 1.9], [0.0, 3.2, 1.95, 0.6, 0.8, 1.9]],
	# Flugplatz-Flak auf ihrem Sockel: Lafette in jeder Drehung
	4: [[0.0, 0.0, 0.8, 0.8, 0.0, 1.11]],
	# Festgeschütz und Küstenflak: Bodenplatte bis zur Oberkante des Verschlusses
	5: [[0.0, 0.0, 1.25, 1.25, 0.0, 1.68]],
	6: [[0.0, 0.0, 1.25, 1.25, 0.0, 1.68]],
	# MG-Stellung: Dreibein und Gehäuse, schmaler als die Füße, damit der Schütze dahinter Platz hat
	7: [[0.0, 0.0, 0.45, 0.45, 0.0, 1.37]],
	# Kreuzer: Brücke, Brückenhaus, Schornstein, Mast, Geschütztürme, Ankerspill (footprint_parts im Server)
	8: [[0.0, 3.48, 4.0, 5.8, 0.0, 4.5], [0.0, 1.98, 2.56, 1.5, 0.0, 7.0], [0.0, 11.6, 1.5, 1.5, 0.0, 8.5], [0.0, -4.64, 0.3, 0.3, 0.0, 12.0],
		[0.0, -16.0, 2.1, 2.1, 0.0, 1.8], [0.0, 20.2, 2.1, 2.1, 0.0, 1.8], [0.0, -24.0, 1.6, 0.8, 0.0, 1.0]],
}


## Schiebt jemanden zu Fuß oder schwimmend aus Bootsrümpfen; `boats` enthält {pos, yaw}.
func push_from_boats(boats: Array, pos: Vector2, feet: float) -> Array:
	return push_from_vehicles(boats, pos, feet)


## Schiebt jemanden zu Fuß oder schwimmend aus Fahrzeugen; `vehicles` enthält {pos, yaw, type} (ohne type: Boot).
## Liefert [Vector2(x, z), Fußhöhe]; Gegenstück: push_from_vehicles in server/src/level.rs
func push_from_vehicles(vehicles: Array, pos: Vector2, feet: float) -> Array:
	for v: Dictionary in vehicles:
		var at: Vector3 = v.pos
		var s := sin(v.yaw as float)
		var c := cos(v.yaw as float)
		var dx := pos.x - at.x
		var dz := pos.y - at.z
		var across := c * dx - s * dz
		var along := s * dx + c * dz
		for part: Array in FOOTPRINTS.get(int(v.get("type", 0)), []):
			if feet + STEP_UP >= at.y + float(part[5]) or feet + BODY_HEIGHT <= at.y + float(part[4]):
				continue
			var off_x: float = across - float(part[0])
			var off_z: float = along - float(part[1])
			var deep_x: float = float(part[2]) + HALF - absf(off_x)
			var deep_z: float = float(part[3]) + HALF - absf(off_z)
			if deep_x <= SKIN or deep_z <= SKIN:
				continue
			var px := 0.0
			var pz := 0.0
			if deep_x <= deep_z:
				px = minf(deep_x, BOAT_PUSH) * (1.0 if off_x >= 0.0 else -1.0)
			else:
				pz = minf(deep_z, BOAT_PUSH) * (1.0 if off_z >= 0.0 else -1.0)
			pos = _inside(slide(pos.x, pos.y, feet, c * px + s * pz, c * pz - s * px, HALF))
			feet = maxf(feet, floor_at(pos.x, pos.y, feet))
			break
	return [pos, feet]


## Feste Geschütze an einem Ziel gehören dem, der es hält. Was auf See liegt, gehört immer der ersten
## Startseite. Gegenstück: `hand_out_vehicles` in server/src/level.rs
func _hand_out_vehicles() -> void:
	for home in vehicle_homes:
		if home.type in [CRUISER, TRANSPORT] or decks.any(func(d: Dictionary) -> bool: return d.hull and _on_deck(d, home.x, home.z)):
			home.foe = not sections.is_empty() and reversed
		elif home.type in FIXED_GUNS:
			home.foe = false
			var nearest := INF
			for k in objectives.size():
				var far := Vector2(objectives[k].x - home.x, objectives[k].z - home.z).length()
				if far < nearest:
					nearest = far
					home.holder = k
		elif home.needs >= 0:
			home.foe = false
		if team == 1:
			home.foe = not home.foe
	# Zu jedem Nachschubfahrzeug gehört ein zweites, hinten angehängt wie im Server.
	vehicle_homes.append_array(vehicle_homes.filter(func(h: Dictionary) -> bool: return h.reserve))


func section_of(goal: int) -> int:
	return sections[goal] if goal < sections.size() else 0


## Namen der Ziele eines Abschnitts, etwa "Containerlager und Lagerhalle".
func section_names(section: int) -> String:
	var names := PackedStringArray()
	for k in objectives.size():
		if section_of(k) == section:
			names.append(objectives[k].name)
	return names[0] if names.size() == 1 else "%s und %s" % [", ".join(names.slice(0, -1)), names[-1]]


## Name der eigenen Startseite.
func start_side() -> String:
	return SIDES[id][int(from_back)] if SIDES.has(id) else "Basis"


func title() -> String:
	return TITLES.get(id, id)


func has_grid() -> bool:
	return grid_nx > 0


## Gehört ein Quader zu einem Turm oder Hangar?
func _in_building(x: float, z: float, h: float, mat: int) -> bool:
	for p in props:
		if BUILDINGS.has(p.kind):
			var kind: Dictionary = BUILDINGS[p.kind]
			if absf(h - kind.tall) < 0.01 and mat == kind.mat and absf(x - p.x) < kind.half.x and absf(z - p.z) < kind.half.y:
				return true
	return false


## Hauswand in Pfosten, Sturz und herausreißbare Felder teilen; Gegenstück zu split_box im Server.
func _split_box(base: float, h: float, b: Dictionary, building: bool) -> void:
	var lo: Vector3 = b.min
	var hi: Vector3 = b.max
	var axis := 0 if hi.x - lo.x >= hi.z - lo.z else 2
	var length := hi[axis] - lo[axis]
	var thick := hi[2 - axis] - lo[2 - axis]
	if building and length < 1.93:
		b.wall = true
		blocks.append(b)
		walls.append({"solid": false, "index": blocks.size() - 1, "min": lo, "max": hi, "felled": false,
			"bay": 0, "bays": 1, "width": length, "base": base, "frame": false, "roof": -1})
		return
	if building and thick > 2.0:  # Schaft eines Kontrollturms: unten 3 x 3 Blöcke, darüber ein Stück
		var third := (hi - lo) / 3.0
		for k in 9:
			var cell := b.duplicate()
			cell.min = Vector3(lo.x + (k % 3) * third.x, lo.y, lo.z + (k / 3) * third.z)
			cell.max = Vector3(cell.min.x + third.x, base + SHAFT_FOOT, cell.min.z + third.z)
			cell.wall = true
			blocks.append(cell)
			walls.append({"solid": false, "index": blocks.size() - 1, "min": cell.min, "max": cell.max, "felled": false,
				"bay": 0, "bays": 1, "width": 0.0, "base": base, "frame": false, "roof": -1})
		b.min.y = base + SHAFT_FOOT
		b.overhead = true
		b.wall = true
		blocks.append(b)
		return
	var bunker: bool = b.material == 0 and not b.overhead and thick >= 0.7 and thick < 0.9
	if not building and (b.overhead or not b.material in MAT_WALLS or (thick > 0.62 and not bunker) or length < 1.93 or h < 2.23):
		blocks.append(b)
		return
	_piece(b, axis, 0.0, WALL_POST)
	_piece(b, axis, length - WALL_POST, length)
	var field := b.duplicate()
	var hole := HANGAR_HOLE if building else WALL_HOLE
	if hi.y - (base + hole) > 0.29:
		field.max.y = base + hole
		var lintel := b.duplicate()
		lintel.min.y = base + hole
		lintel.overhead = true
		_piece(lintel, axis, WALL_POST, length - WALL_POST)
	var n := maxi(1, roundi((length - 2.0 * WALL_POST) / WALL_BAY + 0.01))
	var w := (length - 2.0 * WALL_POST) / n
	var slit := bunker and length > SLIT_WALL
	var top: float = field.max.y
	if slit:
		var lintel := b.duplicate()
		lintel.min.y = base + SLIT_HIGH
		lintel.overhead = true
		_piece(lintel, axis, WALL_POST + w, length - WALL_POST - w)
	for k in n:
		field.max.y = base + SLIT_LOW if slit and k > 0 and k < n - 1 else minf(hi.y, field.max.y) if not slit else hi.y
		if windows and b.material in WINDOW_WALLS and not building and window_bay(k, n):
			var lintel := field.duplicate()
			lintel.min.y = base + WINDOW_HIGH
			lintel.overhead = true
			_piece(lintel, axis, WALL_POST + k * w, WALL_POST + (k + 1) * w)
			field.max.y = base + WINDOW_LOW
		_piece(field, axis, WALL_POST + k * w, WALL_POST + (k + 1) * w)
		field.max.y = top
		walls.append({"solid": false, "index": blocks.size() - 1, "min": blocks[-1].min, "max": blocks[-1].max, "felled": false,
			"bay": k, "bays": n, "width": length, "base": base, "frame": false, "roof": -1})


## Jedes dritte Feld einer Wand ist ein Fenster, die äußeren bleiben zu; wie im Server.
static func window_bay(k: int, n: int) -> bool:
	return k % 3 == 1 and k + 1 < n


## Wandfelder, Pfosten und Stürze dem Dach zuordnen, unter dem sie stehen; Gegenstück zu found_houses im Server.
func _found_houses() -> void:
	var taken := {}
	var fields := {}
	for w in walls:
		if not w.solid:
			fields[w.index] = true
	for r in blocks.size():
		var roof := blocks[r]
		if not roof.overhead or roof.has("wall") or roof.material in STURDY_ROOFS:
			continue
		var under := func(b: Dictionary) -> bool:
			var c: Vector3 = (b.min + b.max) / 2.0
			return c.x > roof.min.x - 0.6 and c.x < roof.max.x + 0.6 and c.z > roof.min.z - 0.6 and c.z < roof.max.z + 0.6
		var own: Array[Dictionary] = []
		for w in walls:
			if not w.solid and not w.frame and w.roof < 0 and under.call(w):
				own.append(w)
		if own.size() < HOUSE_FIELDS:
			continue
		var base: float = own[0].base
		var cover := _roof_panels(roof)
		for i in blocks.size():
			if blocks[i].has("wall") and not fields.has(i) and not taken.has(i) and under.call(blocks[i]):
				taken[i] = true
				own.append(_frame(i, base))
		if not cover.is_empty():
			roof["hollow"] = true
			var count: Vector2i = cover.count
			var lo: Vector3 = roof.min
			var hi: Vector3 = roof.max
			ceilings.append({"roof": walls.size() + cover.blocks.size(), "count": count, "wall": walls.size(), "block": blocks.size(), "arched": cover.arched})
			for k: int in cover.blocks.size():
				var b: Dictionary = cover.blocks[k]
				taken[blocks.size()] = true
				lo = lo.min(b.min)
				hi = hi.max(b.max)
				walls.append({"solid": false, "index": blocks.size(), "min": b.min, "max": b.max, "felled": false, "base": base, "frame": false, "roof": -1,
					"panel": Vector2i(k % count.x, k / count.x)})
				blocks.append(b)
				own.append(walls[-1])
			ceilings[-1].merge({"lo": lo, "hi": hi})
		own.append(_frame(r, base))
		roof["wall"] = true
		taken[r] = true
		for w in own:
			w.roof = walls.size() - 1


## Ein Dach in Felder teilen, den Hangar entlang seines Bogens; Gegenstück zu roof_panels im Server.
func _roof_panels(roof: Dictionary) -> Dictionary:
	var size: Vector3 = roof.max - roof.min
	var arched: bool = roof.has("hollow") and size.x > 40.0
	if roof.has("hollow") and not arched:
		return {}
	var count := ARCH_PANELS if arched else Vector2i(maxi(1, int(size.x / PANEL + 0.51)), maxi(1, int(size.z / PANEL + 0.51)))
	var foot: float = roof.min.y - BUILDINGS.hangar.lift
	var crest := func(j: int) -> float: return maxf(hangar_arch((clampi(j, 0, count.y - 1) + 0.5) / count.y * 2.0 - 1.0), 9.62)
	var out: Array[Dictionary] = []
	for j in count.y:
		var low: float = roof.min.y
		var high: float = roof.max.y
		if arched:
			var top: float = crest.call(j)
			low = foot + minf(top, minf(crest.call(j - 1), crest.call(j + 1))) - 0.25
			high = foot + top + 0.25
		for i in count.x:
			out.append({"min": Vector3(roof.min.x + size.x * i / count.x, low, roof.min.z + size.z * j / count.y),
				"max": Vector3(roof.min.x + size.x * (i + 1) / count.x, high, roof.min.z + size.z * (j + 1) / count.y),
				"material": roof.material, "overhead": true, "vault": false, "wall": true})
	return {"count": count, "blocks": out, "arched": arched}


func _frame(index: int, base: float) -> Dictionary:
	var b := blocks[index]
	walls.append({"solid": false, "index": index, "min": b.min, "max": b.max, "felled": false, "base": base, "frame": true, "roof": -1})
	return walls[-1]


func _piece(b: Dictionary, axis: int, from: float, to: float) -> void:
	var piece := b.duplicate()
	piece.min[axis] = b.min[axis] + from
	piece.max[axis] = b.min[axis] + to
	piece.wall = true
	blocks.append(piece)


## Wandstücke der Etagen-Maps; Gegenstück zu split_solid im Server.
func _split_solid(lo: Vector3, hi: Vector3, look: Dictionary) -> void:
	var axis := 0 if hi.x - lo.x >= hi.z - lo.z else 2
	var length := hi[axis] - lo[axis]
	var h := hi.y - lo.y
	var plinth: bool = look.material == SOLID_SLAB and h >= 0.44 and h < 0.56
	if not (plinth or look.material in SOLID_WALLS) or look.side == "c" or hi[2 - axis] - lo[2 - axis] > 0.62 or length < 0.89 or h < 0.19 or h >= 2.09:
		_add_solid(lo, hi, look, false)
		return
	if h >= 1.69 and h < 1.81:
		var floor_y := hi.y - 1.0
		_add_solid(lo, Vector3(hi.x, floor_y, hi.z), look, false)
		_split_solid(Vector3(lo.x, floor_y, lo.z), hi, look)
		return
	var n := maxi(1, roundi(length / WALL_BAY + 0.01))
	var rows := 2 if h > 1.09 else 1
	for r in rows:
		for k in n:
			var a := lo
			var b := hi
			a[axis] = lo[axis] + k * length / n
			b[axis] = lo[axis] + (k + 1) * length / n
			a.y = lo.y + r * h / rows
			b.y = lo.y + (r + 1) * h / rows
			walls.append({"solid": true, "index": solid_min.size(), "min": a, "max": b, "felled": false, "frame": false, "roof": -1})
			_add_solid(a, b, look, true)


func _add_solid(lo: Vector3, hi: Vector3, look: Dictionary, wall: bool) -> void:
	solid_min.append(lo)
	solid_max.append(hi)
	solid_look.append(look.merged({"wall": wall}))


## Bewegung prüft nur die Quader der Umgebung; die Reihenfolge bleibt wie beim Server.
func _fill_buckets() -> void:
	for b in blocks:
		if b.overhead:
			continue
		var lo: Vector3 = b.min
		var hi: Vector3 = b.max
		for i in range(floori((lo.x - BUCKET_MARGIN) / BUCKET), floori((hi.x + BUCKET_MARGIN) / BUCKET) + 1):
			for j in range(floori((lo.z - BUCKET_MARGIN) / BUCKET), floori((hi.z + BUCKET_MARGIN) / BUCKET) + 1):
				var key := Vector2i(i, j)
				if not _buckets.has(key):
					_buckets[key] = []
				_buckets[key].append(b)


## Stand der Bäume und der dahinter gezählten Wandstücke aus einem Snapshot übernehmen; liefert die Nummern der geänderten.
func set_fallen(window: int, mask: int) -> PackedInt32Array:
	var changed := PackedInt32Array()
	var start := window * TREE_WINDOW
	for n in range(start, mini(start + TREE_WINDOW, trees.size() + walls.size())):
		var t := trees[n] if n < trees.size() else walls[n - trees.size()]
		var down := (mask >> (n - start)) & 1 == 1
		if t.felled != down:
			t.felled = down
			if t.get("solid", false):
				solid_min[t.index] = NOWHERE if down else t.min
				solid_max[t.index] = NOWHERE if down else t.max
			else:
				# Dasselbe Dictionary steht auch in _buckets.
				var block := blocks[t.get("index", t.get("block"))]
				var gone: bool = down or block.has("hollow")
				block.min = NOWHERE if gone else t.min
				block.max = NOWHERE if gone else t.max
				if block.has("hollow"):
					for tower: Dictionary in shells + lookouts:
						if walls[tower.roof] == t:
							for part: Dictionary in tower.cover:
								part.min = NOWHERE if down else part.lo
								part.max = NOWHERE if down else part.hi
			changed.append(n)
	return changed


## Neue Runde: Alles steht wieder. Liefert die Nummern wie `set_fallen`.
func rebuild() -> PackedInt32Array:
	var changed := PackedInt32Array()
	for window in ceili((trees.size() + walls.size()) / float(TREE_WINDOW)):
		changed.append_array(set_fallen(window, 0))
	return changed


func base_center() -> Vector2:
	return _center(base_spots)


func second_base_center() -> Vector2:
	return _center(second_base_spots)


func _center(spots: Array[Vector2]) -> Vector2:
	var sum := Vector2.ZERO
	for at in spots:
		sum += at
	return sum / maxi(1, spots.size())


## Begehbare Höhe: Gelände oder Brücke darüber.
func height(x: float, z: float) -> float:
	var y := ground(x, z)
	for d in decks:
		if d.active and _on_deck(d, x, z):
			y = maxf(y, d.y)
	return y


func _on_deck(d: Dictionary, x: float, z: float) -> bool:
	var dx: float = x - d.x
	var dz: float = z - d.z
	var u: float = dx * d.cos + dz * d.sin
	return absf(u) <= d.half_len and absf(dz * d.cos - dx * d.sin) <= half_width_at(d, u)


## Jeder Kreuzer (Fahrzeug 8) gehört zum nächsten Kriegsschiffdeck, wie im Server (`Vehicle::new`).
## Das Deck fährt dann mit ihm (`move_deck`) und wird mit ihm gezeichnet, nicht als feste Kulisse.
func _bind_cruisers() -> void:
	for id in vehicle_homes.size():
		var home: Dictionary = vehicle_homes[id]
		if home.type != CRUISER:
			continue
		var best := -1
		var nearest := INF
		for n in decks.size():
			var gap := Vector2(decks[n].x - home.x, decks[n].z - home.z).length()
			if decks[n].bow > 0.0 and gap < nearest:
				best = n
				nearest = gap
		if best >= 0:
			decks[best].cruiser = id
			_bind_boats(id, decks[best])


func _bind_boats(ship: int, d: Dictionary) -> void:
	var berth: Dictionary = vehicle_homes[ship]
	for id in vehicle_homes.size():
		var home: Dictionary = vehicle_homes[id]
		if home.type != 0 or davits.has(id):
			continue
		var at := _in_ship(d, Vector2(home.x, home.z))
		if absf(at.x) <= d.half_len + DAVIT_REACH and absf(at.y) <= half_width_at(d, at.x) + DAVIT_REACH:
			var off := Vector3(home.x - berth.x, DAVIT_HEIGHT - d.y, home.z - berth.z).rotated(Vector3.UP, -berth.yaw)
			davits[id] = {"ship": ship, "at": off, "yaw": home.yaw - berth.yaw}


## Deck eines Kreuzers auf seine Lage setzen; `yaw` wie beim Fahrzeug (vorn = -z).
func move_deck(vehicle: int, pos: Vector2, yaw: float, active: bool) -> void:
	for d in decks:
		if d.cruiser == vehicle:
			var a := -yaw - PI / 2.0
			d.x = pos.x
			d.z = pos.y
			d.cos = cos(a)
			d.sin = sin(a)
			d.angle = a
			d.active = active


## Längslagen der Leitern eines Schiffs (halbe Länge, Buglänge).
static func ship_ladders(half_len: float, bow: float) -> Array[float]:
	var at: Array[float] = []
	for share in WARSHIP_LADDERS if bow > 0.0 else CARRIER_LADDERS:
		at.append(share * half_len)
	return at


## Längs- und Querlage im Schiff (Deck::local).
func _in_ship(d: Dictionary, pos: Vector2) -> Vector2:
	var dx: float = pos.x - d.x
	var dz: float = pos.y - d.z
	return Vector2(dx * d.cos + dz * d.sin, dz * d.cos - dx * d.sin)


## Längslage der Leiter, vor der dieser Punkt außen an der Bordwand liegt, sonst NAN (Deck::ladder_at).
func _ladder_at(d: Dictionary, pos: Vector2) -> float:
	if not d.hull or not d.active:
		return NAN
	var at := _in_ship(d, pos)
	var out: float = absf(at.y) - d.half_width
	if out > 0.0 and out <= SHIP_LADDER_REACH:
		for ladder in ship_ladders(d.half_len, d.bow):
			if absf(at.x - ladder) <= LADDER_HALF:
				return ladder
	return NAN


## Klettern an der Bordwand; leer, wenn hier keine Leiter ist. Gegenstück: step_ship_ladder im Server.
func _step_ship_ladder(d: Dictionary, pos: Vector2, feet: float, vy: float, yaw: float, buttons: int, dt: float, pace: float, jump: bool) -> Array:
	if feet > d.y + 0.02 or (jump and not swims(pos.x, pos.y, feet)):
		return []
	var ladder := _ladder_at(d, pos)
	if is_nan(ladder):
		return []
	var at := _in_ship(d, pos)
	var side := signf(at.y)
	var move := _stride(pos, feet, yaw, buttons, dt * pace)
	var toward: float = -side * (move.y * d.cos - move.x * d.sin) / maxf(move.length(), 1e-6)
	var low := floor_at(pos.x, pos.y, feet)
	# Wer eben über die Deckkante getreten ist, fällt schon einen Takt und greift trotzdem noch zu.
	var slipped: bool = vy < 0.0 and vy > -0.6 and feet > d.y - 0.1
	var above := (vy == 0.0 or slipped) and feet > low + 0.001
	var step := LADDER_SPEED * pace * dt
	var y := feet
	var out := SHIP_LADDER_HANG
	if toward > 0.3:
		y = minf(feet + step, d.y)
		if feet >= d.y - 0.001:  # oben angekommen über die Kante aufs Deck
			out = -0.05
	elif toward < -0.3 and above:
		y = maxf(feet - step, low)
	elif above and not slipped:
		return [pos, feet, 0.0]
	else:
		return []
	var u := at.x + clampf(ladder - at.x, -step, step)
	var v: float = at.y + clampf(side * (d.half_width + out) - at.y, -step, step)
	return [Vector2(d.x + u * d.cos - v * d.sin, d.z + u * d.sin + v * d.cos), y, 0.0]


## Deck des Kreuzers, der jemanden mit Füßen auf `feet` mitnimmt: an Deck, im Sprung darüber oder über dem Wasser
## an einer Leiter; sonst {}. Gegenstück: Deck::carries im Server.
func deck_under(pos: Vector2, feet: float) -> Dictionary:
	for d in decks:
		if d.cruiser >= 0 and d.active and feet > d.y - 0.3 and feet < d.y + 4.0 and on_deck(d, pos.x, pos.y, 0.3):
			return d
		if d.cruiser >= 0 and feet > SWIM_FEET + 0.01 and feet <= d.y and not is_nan(_ladder_at(d, pos)):
			return d
	return {}


## Liegt der Punkt auf dem Deck (wie Deck::contains im Server)?
func on_deck(d: Dictionary, x: float, z: float, margin: float) -> bool:
	if not d.active:
		return false
	var dx: float = x - d.x
	var dz: float = z - d.z
	var u: float = dx * d.cos + dz * d.sin
	return absf(u) <= d.half_len + margin and absf(dz * d.cos - dx * d.sin) <= half_width_at(d, u) + margin


## Halbe Deckbreite an der Längslage `u`; am Bug von Kriegsschiffen läuft sie spitz zu (Deck::half_width_at).
static func half_width_at(d: Dictionary, u: float) -> float:
	if d.bow > 0.0 and u > d.half_len - d.bow:
		return d.half_width * maxf((d.half_len - u) / d.bow, 0.0)
	return d.half_width


func _lake(x: float, z: float) -> Dictionary:
	for w in lakes:
		if x > w.x0 and x < w.x1 and z > w.z0 and z < w.z1:
			return w
	return {}


## Wasserspiegel an dieser Stelle: 0, in einem See dessen Höhe. Ob dort Wasser steht, entscheidet das Gelände.
func water(x: float, z: float) -> float:
	return _lake(x, z).get("y", 0.0)


## Schwimmt jemand mit Füßen auf dieser Höhe?
func swims(x: float, z: float, feet: float) -> bool:
	return feet < water(x, z) + DEEP


## Uferböschung eines Sees: Hier geht es auch steil hinab ins Wasser, aber nur flach wieder hinauf.
func _on_bank(x: float, z: float) -> bool:
	var lake := _lake(x, z)
	return not lake.is_empty() and ground(x, z) <= lake.y + BANK


## Hält steiler Fels einen Schritt von `from` nach (x, z) auf? Gegenstück: shift_infantry im Server.
func _rock_bars(from: Vector2, on_rock: bool, x: float, z: float, feet: float) -> bool:
	if not too_steep(x, z) or _held(x, z, feet):
		return false
	if _on_bank(x, z):
		return ground(x, z) > ground(from.x, from.y) + BANK_CREEP
	return not on_rock or _on_bank(from.x, from.y)


## Oberste Fläche von oben gesehen, auch ein Bunkerdach. Gegenstück: Level::surface im Server.
func surface(x: float, z: float) -> float:
	var y := height(x, z)
	for k in _solids_near(x, z):
		if solid_max[k].y > y and _overlaps(k, x, z, HALF):
			y = solid_max[k].y
	return y


## Was eine Granate hier von oben zuerst trifft: Boden, Wasser, Deck, Dach oder Quader.
func top_at(x: float, z: float) -> float:
	var y := maxf(surface(x, z), water(x, z))
	for b: Dictionary in _buckets.get(Vector2i(floori(x / BUCKET), floori(z / BUCKET)), []):
		var lo: Vector3 = b.min
		var hi: Vector3 = b.max
		if hi.y > y and x > lo.x and x < hi.x and z > lo.z and z < hi.z:
			y = hi.y
	return y


## Trägt jemanden mit Füßen auf Höhe `feet` hier ein Bauteil statt des Geländes? Dann stört steiler Fels
## darunter nicht. Gegenstück: Level::held im Server.
func _held(x: float, z: float, feet: float) -> bool:
	var level_ground := ground(x, z) - HELD_SLACK
	for k in _solids_near(x, z):
		var top := solid_max[k].y
		if top >= level_ground and top <= feet + STEP_UP and _overlaps(k, x, z, HALF):
			return true
	return false


## Worauf Menschen stehen oder schwimmen, abhängig von ihrer jetzigen Fußhöhe.
func footing(x: float, z: float, feet: float) -> float:
	return maxf(ground(x, z) if feet < UNDER_DECK else height(x, z), water(x, z) + SWIM_FEET)


func too_deep(x: float, z: float) -> bool:
	return z > wade or (has_grid() and (height(x, z) < water(x, z) + DEEP or too_steep(x, z)))


## Fels statt Weg: Steigung des Rasterdreiecks über der Grenze der Map. Brücken führen darüber hinweg.
func too_steep(x: float, z: float) -> bool:
	if climb == INF or (not decks.is_empty() and height(x, z) > ground(x, z)):
		return false
	# Über tiefem Seegrund schwimmt man, er hält niemanden auf.
	var lake := _lake(x, z)
	if not lake.is_empty() and ground(x, z) < lake.y + SWIM_FEET:
		return false
	var fx := clampf((x - grid_origin.x) / grid_cell, 0.0, grid_nx - 1)
	var fz := clampf((z - grid_origin.y) / grid_cell, 0.0, grid_nz - 1)
	var ix := mini(int(fx), grid_nx - 2)
	var iz := mini(int(fz), grid_nz - 2)
	var at := iz * grid_nx + ix
	var b := grid[at + 1]
	var c := grid[at + grid_nx]
	var lower := fx - ix + fz - iz <= 1.0
	var corner := grid[at] if lower else grid[at + grid_nx + 1]
	return Vector2(b - corner, c - corner).length() > climb * grid_cell


## Steilkante irgendwo in einem 2-m-Feld der Wegsuche (wie im Server).
func steep_cell(x: float, z: float) -> bool:
	if climb == INF:
		return false
	for dx: float in [-0.9, 0.0, 0.9]:
		for dz: float in [-0.9, 0.0, 0.9]:
			if too_steep(x + dx, z + dz):
				return true
	return false


## Geländehöhe samt Granattrichtern, dieselbe Formel wie Crater::offset im Server.
func ground(x: float, z: float) -> float:
	var y := terrain(x, z)
	for c in craters:
		var dx := x - c.x
		var dz := z - c.y
		if absf(dx) >= c.z * 1.5 or absf(dz) >= c.z * 1.5:
			continue
		var d := Vector2(dx, dz).length() / c.z
		var lip := c.w * 0.2
		if d < 1.0:
			y += (c.w + lip) * d * d - c.w
		elif d < 1.5:
			y += lip * (3.0 - 2.0 * d) * (3.0 - 2.0 * d)
	return y


func terrain(x: float, z: float) -> float:
	if has_grid():
		var fx := clampf((x - grid_origin.x) / grid_cell, 0.0, grid_nx - 1)
		var fz := clampf((z - grid_origin.y) / grid_cell, 0.0, grid_nz - 1)
		var ix := mini(int(fx), grid_nx - 2)
		var iz := mini(int(fz), grid_nz - 2)
		var tx := fx - ix
		var tz := fz - iz
		var at := iz * grid_nx + ix
		var right := grid[at + 1]
		var below := grid[at + grid_nx]
		# Dieselbe Diagonale wie im Mesh und auf dem Server.
		if tx + tz <= 1.0:
			var a := grid[at]
			return a + (right - a) * tx + (below - a) * tz
		var d := grid[at + grid_nx + 1]
		return d + (below - d) * (1.0 - tx) + (right - d) * (1.0 - tz)
	if z <= heights[0].x:
		return heights[0].y
	for i in range(1, heights.size()):
		if z <= heights[i].x:
			var a := heights[i - 1]
			var b := heights[i]
			return a.y + (b.y - a.y) * (z - a.x) / (b.x - a.x)
	return heights[heights.size() - 1].y


## Bordwand nicht längs einer Achse: am spitzen Bug oder wenn das Schiff schräg liegt (Deck::slanted).
static func slanted(d: Dictionary) -> bool:
	return d.bow > 0.0 or absf(d.cos * d.sin) > 0.001


## Halbe Kantenlängen des Schiffsrumpfs in x und z.
func _hull_half(d: Dictionary) -> Vector2:
	var c := absf(d.cos)
	var s := absf(d.sin)
	return Vector2(c * d.half_len + s * d.half_width, s * d.half_len + c * d.half_width)


## Wie tief ein Grundriss im Schiffsrumpf steckt (Deck::hull_depth); negativ heißt daneben.
func _hull_depth(d: Dictionary, x: float, z: float, half: float) -> float:
	if not d.active:
		return -1.0
	if slanted(d):
		var dx: float = x - d.x
		var dz: float = z - d.z
		var u: float = dx * d.cos + dz * d.sin
		var v: float = dz * d.cos - dx * d.sin
		return minf(d.half_len + half - absf(u), half_width_at(d, u - half) + half - absf(v))  # hintere Kante zählt
	var size := _hull_half(d)
	return minf(size.x + half - absf(x - d.x), size.y + half - absf(z - d.z))


## Hält einen Schritt entlang einer Achse am Schiffsrumpf auf (Deck::hull_stop).
func _hull_stop(old: Vector2, new: Vector2, feet: float, half: float) -> Vector2:
	for d in decks:
		if not d.hull or feet + STEP_UP >= d.y:
			continue
		var before := _hull_depth(d, old.x, old.y, half)
		var after := _hull_depth(d, new.x, new.y, half)
		if after <= SKIN or after <= before + 0.0001:
			continue
		if before > SKIN:
			new = old
			continue
		if slanted(d):  # schräge Bordwand: halbierend suchen wie Deck::hull_stop
			var lo := 0.0
			var hi := 1.0
			for i in 24:
				var t := (lo + hi) / 2.0
				var at: Vector2 = old + (new - old) * t  # in Vector2 gerundet wie im Server
				if _hull_depth(d, at.x, at.y, half) > SKIN:
					hi = t
				else:
					lo = t
			new = old + (new - old) * lo
			continue
		var size := _hull_half(d)
		if new.x != old.x:
			new.x = d.x + signf(old.x - d.x) * (size.x + half)
		if new.y != old.y:
			new.y = d.z + signf(old.y - d.z) * (size.y + half)
	return new


## Niedrige Quader halten nur auf, solange die Füße tiefer sind (wie `stops` im Server).
func _stops(b: Dictionary, feet: float) -> bool:
	return not b.vault or (b.max as Vector3).y > feet + STEP_UP + SKIN


## Liefert (x, z) nach achsweiser Verschiebung mit Quaderkollision.
func slide(x: float, z: float, feet: float, dx: float, dz: float, half: float, body := BODY_HEIGHT) -> Vector2:
	var near: Array = _buckets.get(Vector2i(floori(x / BUCKET), floori(z / BUCKET)), [])
	# Steiler Fels hält auf; wer schon darauf steht, kommt herunter.
	var on_rock := too_steep(x, z) and not _held(x, z, feet)
	var solids := _solids_near(x, z)
	var nx := x + dx
	if dx != 0.0:
		for b: Dictionary in near:
			var lo: Vector3 = b.min
			var hi: Vector3 = b.max
			if _stops(b, feet) and nx + half > lo.x + SKIN and nx - half < hi.x - SKIN and z + half > lo.z + SKIN and z - half < hi.z - SKIN:
				nx = lo.x - half if dx > 0.0 else hi.x + half
		for k in solids:
			if _obstructs(k, feet, body) and _overlaps(k, nx, z, half) and not _overlaps(k, x, z, half):
				nx = solid_min[k].x - half if dx > 0.0 else solid_max[k].x + half
	nx = _hull_stop(Vector2(x, z), Vector2(nx, z), feet, half).x
	if _rock_bars(Vector2(x, z), on_rock, nx, z, feet):
		nx = x
	var nz := z + dz
	if dz != 0.0:
		for b: Dictionary in near:
			var lo: Vector3 = b.min
			var hi: Vector3 = b.max
			if _stops(b, feet) and nx + half > lo.x + SKIN and nx - half < hi.x - SKIN and nz + half > lo.z + SKIN and nz - half < hi.z - SKIN:
				nz = lo.z - half if dz > 0.0 else hi.z + half
		for k in solids:
			if _obstructs(k, feet, body) and _overlaps(k, nx, nz, half) and not _overlaps(k, nx, z, half):
				nz = solid_min[k].z - half if dz > 0.0 else solid_max[k].z + half
	nz = _hull_stop(Vector2(nx, z), Vector2(nx, nz), feet, half).y
	if _rock_bars(Vector2(x, z), on_rock, nx, nz, feet):
		nz = z
	return Vector2(nx, nz)


## Boden und Brüstung halten Schüsse und Sicht auf wie `Lookout::cover` im Server; beim Gehen rechnet _step_lookout.
static func hangar_arch(u: float) -> float:
	return 7.0 + 5.5 * sqrt(1.0 - u * u * 0.92)


## Beim Hangar nur die Giebel, das Dach selbst sind seine Felder. Gegenstück: `roof_cover` im Server; die Maße sind die von `_hangar_roof` in level_view.gd.
func _roof_cover(kind: String, foot: Vector3, roof: Dictionary) -> Array[Dictionary]:
	if kind != "hangar":
		return [_cover_part(roof.min, roof.max)]
	var cover: Array[Dictionary] = []
	var part := func(at: Vector3, size: Vector3) -> void:
		cover.append(_cover_part(foot + at - size / 2.0, foot + at + size / 2.0))
	for i in 11:
		var u := (i + 0.5) / 11.0 * 2.0 - 1.0
		var y := hangar_arch(u)
		for side: float in [-20.5, 20.5]:
			part.call(Vector3(side, (y + 9.4) / 2.0, u * 22.0), Vector3(1.0, absf(y - 9.4), 4.2))
	return cover


func _cover_part(lo: Vector3, hi: Vector3) -> Dictionary:
	return {"min": lo, "max": hi, "lo": lo, "hi": hi, "material": 1, "overhead": true, "vault": false, "hollow": true, "wall": true}


func _lookout_cover(foot: Vector3) -> Array[Dictionary]:
	var cover: Array[Dictionary] = []
	for part: Array in [[Vector3(0, 5.0, 0), Vector3(4.4, 0.3, 4.4)], [Vector3(0, 5.6, 2.1), Vector3(4.4, 1.0, 0.15)],
			[Vector3(-2.1, 5.6, 0), Vector3(0.15, 1.0, 4.4)], [Vector3(2.1, 5.6, 0), Vector3(0.15, 1.0, 4.4)],
			[Vector3(-1.45, 5.6, -2.1), Vector3(1.5, 1.0, 0.15)], [Vector3(1.45, 5.6, -2.1), Vector3(1.5, 1.0, 0.15)]]:
		var lo: Vector3 = foot + part[0] - part[1] / 2.0
		var hi: Vector3 = foot + part[0] + part[1] / 2.0
		cover.append(_cover_part(lo, hi))
	return cover


## Über dem Boden der Kanzel oder oben an der Leiter.
func _over_lookout(t: Dictionary, x: float, z: float) -> bool:
	var dx: float = absf(x - t.x)
	var dz: float = z - t.z
	return dx <= LOOKOUT_HALF and dz <= LOOKOUT_HALF and (dz >= -LOOKOUT_HALF or (dz >= -LADDER_FAR and dx <= LADDER_HALF))


## Klettern an der Leiter und Gehen in der Kanzel; leer, wenn der Turm gerade keine Rolle spielt.
func _step_lookout(t: Dictionary, pos: Vector2, feet: float, vy: float, yaw: float, buttons: int, dt: float, pace: float, jump: bool) -> Array:
	var deck: float = t.deck
	if not _over_lookout(t, pos.x, pos.y) or feet > deck + LOOKOUT_HEADROOM:
		return []
	var up := feet >= deck - 0.02
	var move := _stride(pos, feet, yaw, buttons, dt * pace)
	var toward := move.y / maxf(move.length(), 1e-6)
	var off: float = t.z - pos.y
	if absf(pos.x - t.x) <= LADDER_HALF and off >= LADDER_NEAR and off <= LADDER_FAR and not jump:
		var low := floor_at(pos.x, pos.y, feet)
		var climbs := toward > 0.3 and not up
		var sinks := toward < -0.3 and vy == 0.0 and feet > low + 0.001 and feet <= deck + 0.02
		if climbs or sinks or (vy == 0.0 and not up and feet > low + 0.001):
			var step := LADDER_SPEED * pace * dt
			var at := pos
			if climbs or sinks:
				at += Vector2(clampf(t.x - pos.x, -step, step), clampf(t.z - LADDER_Z - pos.y, -step, step))
			return [at, minf(feet + step, deck) if climbs else maxf(feet - step, low) if sinks else feet, 0.0]
	if not up:
		return []
	var to := _rail(t, pos, feet, pos + move)
	var stands := _over_lookout(t, to.x, to.y)
	if vy == 0.0 and feet <= deck + 0.02:
		if jump:
			vy = JUMP_SPEED
		elif stands:
			return [to, deck, 0.0]
	vy -= GRAVITY * dt
	var y := feet + vy * dt
	var ceiling := deck + LOOKOUT_HEADROOM - BODY_HEIGHT
	if vy > 0.0 and y > ceiling:
		y = maxf(ceiling, feet)
		vy = -SKIN
	if stands and y <= deck:
		# Wer auf der Brüstung landet, rutscht nach innen; an der Leiter bleibt es offen.
		var front := LADDER_FAR if absf(to.x - t.x) <= LADDER_HALF else LOOKOUT_RAIL
		to = Vector2(clampf(to.x, t.x - LOOKOUT_RAIL, t.x + LOOKOUT_RAIL), clampf(to.y, t.z - front, t.z + LOOKOUT_RAIL))
		return [to, deck, 0.0]
	return [to, y, vy]


## Die Brüstung hält auf, wer in der Kanzel steht; nur zur Leiter ist sie offen.
func _rail(t: Dictionary, from: Vector2, feet: float, to: Vector2) -> Vector2:
	var mid := Vector2(t.x, t.z)
	var o := from - mid
	var d := to - mid
	if feet > t.deck + 0.5 or absf(o.x) > LOOKOUT_RAIL + 0.01 or o.y > LOOKOUT_RAIL + 0.01:
		return to
	if o.y < -LOOKOUT_RAIL - 0.01:
		if absf(o.x) <= LADDER_HALF:
			d.x = clampf(d.x, -LADDER_HALF, LADDER_HALF)
		return mid + d
	d.x = clampf(d.x, -LOOKOUT_RAIL, LOOKOUT_RAIL)
	d.y = minf(d.y, LOOKOUT_RAIL)
	if absf(d.x) > LADDER_HALF:
		d.y = maxf(d.y, -LOOKOUT_RAIL)
	return mid + d


## Waagerechter Teil eines 30-Hz-Schritts der Fußbewegung; pos.x = x, pos.y = z.
func move_infantry(pos: Vector2, feet: float, yaw: float, buttons: int, dt: float, body := BODY_HEIGHT) -> Vector2:
	var move := _stride(pos, feet, yaw, buttons, dt)
	if move == Vector2.ZERO:
		return pos
	return _inside(slide(pos.x, pos.y, feet, move.x, move.y, HALF, body))


## Was die Tasten in `dt` an Weg ergeben, ohne Hindernisse.
func _stride(pos: Vector2, feet: float, yaw: float, buttons: int, dt: float) -> Vector2:
	var mx := float((buttons & BTN_RIGHT) != 0) - float((buttons & BTN_LEFT) != 0)
	var mz := float((buttons & BTN_FWD) != 0) - float((buttons & BTN_BACK) != 0)
	var length := sqrt(mx * mx + mz * mz)
	if length == 0.0:
		return Vector2.ZERO
	var swimming := swims(pos.x, pos.y, feet)
	if (buttons & BTN_UP) != 0 and not swimming:
		buttons &= ~BTN_SPRINT
		dt *= 0.55
	var speed := SPRINT if (buttons & BTN_SPRINT) != 0 and mz > 0.0 else WALK
	if swimming:
		speed = SWIM_SPRINT if (buttons & BTN_SPRINT) != 0 and mz > 0.0 else SWIM_SPEED
	elif (height(pos.x, pos.y) < water(pos.x, pos.y)) if has_grid() else (pos.y > waterline):
		speed *= WADE_FACTOR
	var s := sin(yaw)
	var c := cos(yaw)
	var step := speed * dt / length
	return Vector2((-s * mz + c * mx) * step, (-c * mz - s * mx) * step)


func _inside(at: Vector2) -> Vector2:
	return Vector2(clampf(at.x, xmin + HALF, xmax - HALF), clampf(at.y, zmin + HALF, zmax - HALF))


func _blocks_open(from: int, to: int, a: Vector3, b: Vector3) -> bool:
	for i in range(from, to):
		var lo: Vector3 = blocks[i].min
		if AABB(lo, blocks[i].max - lo).intersects_segment(a, b) != null:
			return false
	return true


## Freie Sicht zwischen zwei Punkten (nur Quader und Gelände).
func line_of_sight(a: Vector3, b: Vector3) -> bool:
	# Dächer bestehen aus vielen Feldern: nur prüfen, wo die Linie das ganze Dach trifft.
	var from := 0
	for c in ceilings:
		if not _blocks_open(from, c.block, a, b):
			return false
		from = c.block + c.count.x * c.count.y
		if not walls[c.roof].felled and AABB(c.lo, c.hi - c.lo).grow(0.01).intersects_segment(a, b) != null and not _blocks_open(c.block, from, a, b):
			return false
	if not _blocks_open(from, blocks.size(), a, b):
		return false
	if has_floors():
		# Der Rand der Suchfelder deckt die Lücken zwischen den Abtastpunkten.
		var seen := {}
		var cells := int(a.distance_to(b)) + 1
		for i in cells + 1:
			var p := a.lerp(b, float(i) / cells)
			for k in _solids_near(p.x, p.z):
				if not seen.has(k):
					seen[k] = true
					if AABB(solid_min[k], solid_max[k] - solid_min[k]).intersects_segment(a, b) != null:
						return false
	# Dieselben Stellen wie Level::raycast auf dem Server, sonst verdeckt eine Kuppe nur dort den Schuss.
	var length := a.distance_to(b)
	for i in range(1, ceili(length / 2.0)):
		var p := a.lerp(b, i * 2.0 / length)
		if p.y < height(p.x, p.z):
			return false
	return true


## So weit fliegt ein Schuss, bis er Boden oder Wand trifft, höchstens `far`; ungefähr wie Level::raycast im Server.
func shot_reach(from: Vector3, dir: Vector3, far: float) -> float:
	var to := from + dir * far
	# Erst das Gelände: Es verkürzt den Strahl für alles Weitere.
	var t := 0.0
	while t < far:
		var next := minf(t + 2.0, far)
		var p := from + dir * next
		if p.y < height(p.x, p.z):
			for i in 5:
				var mid := (t + next) / 2.0
				p = from + dir * mid
				if p.y < height(p.x, p.z):
					next = mid
				else:
					t = mid
			far = next
			to = from + dir * far
			break
		t = next
	var skip := {}  # Felder von Dächern, die der Strahl gar nicht berührt
	for c in ceilings:
		if walls[c.roof].felled or AABB(c.lo, c.hi - c.lo).grow(0.01).intersects_segment(from, to) == null:
			skip[c.block] = c.block + c.count.x * c.count.y
	var k := 0
	while k < blocks.size():
		if skip.has(k):
			k = skip[k]
			continue
		var b: Dictionary = blocks[k]
		k += 1
		var hit: Variant = AABB(b.min, b.max - b.min).intersects_segment(from, to)
		if hit != null:
			far = from.distance_to(hit)
			to = hit
	if has_floors():
		var seen := {}
		var cells := int(far) + 1
		for i in cells + 1:
			var p := from + dir * minf(i, far)
			for n in _solids_near(p.x, p.z):
				if not seen.has(n):
					seen[n] = true
					var hit: Variant = AABB(solid_min[n], solid_max[n] - solid_min[n]).intersects_segment(from, to)
					if hit != null:
						far = from.distance_to(hit)
						to = hit
	return far


## Liegt der Ort auf dieser Fläche? Gegenstück: Airfield::contains in server/src/airfield.rs
static func on_airfield(f: Dictionary, at: Vector3) -> bool:
	var line: Vector2 = f.to - f.from
	var off := Vector2(at.x, at.z) - (f.from as Vector2)
	var along := off.dot(line.normalized())
	return along >= -f.margin and along <= line.length() + f.margin and absf(off.cross(line.normalized())) <= f.width / 2.0 + f.margin


## Steht jemand davor und sieht hin? Gegenstück: Locker::serves in server/src/level.rs
static func locker_serves(l: Dictionary, at: Vector3, yaw: float) -> bool:
	var d: Vector3 = at - l.pos
	return Vector2(d.x, d.z).length() <= LOCKER_REACH and absf(d.y) < 1.2 and -d.x * sin(l.yaw) - d.z * cos(l.yaw) > 0.0 \
			and absf(wrapf(atan2(d.x, d.z) - yaw, -PI, PI)) < LOCKER_VIEW
