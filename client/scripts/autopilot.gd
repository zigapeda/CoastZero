class_name Autopilot
extends Node
## Skriptgesteuerter Spieler für die Abnahme. Nutzt denselben Eingabeweg wie ein Mensch:
## Tastenbits, Blickrichtung und Aktionszähler. Aktiv nur mit --autopilot=NAME.

const FWD := LevelData.BTN_FWD
const BACK := LevelData.BTN_BACK
const SPRINT := LevelData.BTN_SPRINT
const FIRE := LevelData.BTN_FIRE
const UP := LevelData.BTN_UP

var scenario := "coop_a"
var shots_dir := ""
var report_path := ""

var _game: Game
var _steps: Array = []
var _index := 0
var _t := 0.0
var _data := {}
var _cool := 0.0
var _fired := false
## Beschossener Bot, seine LP und die Zeit ohne Treffer; ignorierte Bots mit Ablaufzeit.
var _foe := -1
var _foe_hp := 0
var _foe_t := 0.0
var _ignored := {}
var _failed := 0
var _lines: PackedStringArray = []
var _astar := AStarGrid2D.new()
var _path: PackedVector2Array = []
var _path_goal := Vector2.INF
var _dodge_t := 0.0
var _dodge_side := LevelData.BTN_RIGHT
var _stuck_t := 0.0
var _stuck_from := Vector2.ZERO
var _stuck_feet := 0.0
var _total := 0.0
var _done := false
var _sampling := false
var _frames: PackedFloat32Array = []
var _draws := 0
## LP nach der Verwundung, danach der jeweils letzte Stand; 0 = nicht verwundet
var _fell_at := Vector2.ZERO
var _hurt_hp := 0
## Erster Anstieg der LP seit der Verwundung
var _healed_to := 0
var _fps: Array[float] = []


func configure(options: Dictionary) -> void:
	scenario = options.get("autopilot", "coop_a")
	shots_dir = options.get("shots", "")
	report_path = options.get("report", "")


func _ready() -> void:
	match scenario:
		"coop_a":
			_steps = [
				["join", 2], ["shot", "01_landung"],
				["board", 2],
				["drive", {"buttons": UP, "secs": 2.5, "yaw": 0.0, "min_alt": 8.0, "name": "Hubschrauber steigt"}],
				["shot", "03_hubschrauber"], ["leave"],
				["board", 3],
				["drive", {"buttons": FWD, "secs": 4.0, "yaw": 0.0, "pitch": 0.3, "min_alt": 8.0, "min_move": 40.0, "name": "Flugzeug startet vom Träger"}],
				["drive", {"buttons": FWD, "secs": 1.0, "yaw": 0.0, "pitch": 0.2, "name": "Flugzeug erreicht den Strand"}],
				["shot", "05_flugzeug"], ["leave"], ["board", 1],
				["drive", {"buttons": FWD, "secs": 2.5, "yaw": 0.0, "min_move": 4.0, "name": "Panzer fährt"}],
				["cannon"], ["shot", "02_panzer"], ["leave"],
				["assault", 3], ["assault", 0], ["shot", "07_ziel_a"], ["assault", 1], ["assault", 2],
				["phase", 1], ["shot", "08_sieg"], ["restart"],
			]
		"coop_b":
			_steps = [
				["join", 2],
				["board", 0],
				["drive", {"buttons": BACK, "secs": 3.0, "min_move": 6.0, "name": "Boot fährt aufs Meer"}],
				["drive", {"buttons": FWD, "secs": 2.5, "min_move": 5.0, "name": "Boot fährt zum Strand"}],
				["shot", "04_boot"], ["land"],
				["assault", 3], ["assault", 0], ["assault", 1], ["assault", 2],
				["phase", 1], ["restart"],
			]
		"heal_medic":
			_steps = [["join", 2], ["board", 0], ["crew", 2], ["land"], ["walk", 8.0, 55.0], ["heal"], ["idle", 3.0]]
		"heal_rifle":
			_steps = [["join", 2], ["board", 0, 1], ["land"], ["get_hurt", 2.0, 13.0], ["walk", 8.0, 55.0], ["be_healed"]]
		"revive_medic":
			_steps = [["join", 2], ["board", 0], ["crew", 2], ["land"], ["walk", 4.0, 34.0], ["revive"], ["idle", 2.0]]
		"revive_down":
			_steps = [["join", 2], ["board", 0, 1], ["land"], ["fall", 2.0, 13.0], ["be_revived"], ["idle", 1.0]]
		"defeat":
			_steps = [["join", 1], ["board", 0], ["land"], ["walk", 10.0, 24.0], ["phase", 2], ["shot", "09_niederlage"], ["restart"]]
		"flusstal":
			_steps = [["join", 1], ["shot", "20_basis"], ["board", 1],
				["drive", {"buttons": FWD, "secs": 2.0, "min_move": 4.0, "name": "Panzer fährt"}], ["leave"], ["board", 2],
				["drive", {"buttons": UP, "secs": 5.0, "yaw": -0.7, "min_alt": 15.0, "name": "Hubschrauber steigt"}],
				["drive", {"buttons": FWD, "secs": 3.0, "yaw": -0.7, "pitch": -0.35, "min_move": 20.0, "name": "Hubschrauber fliegt"}],
				["shot", "21_luftbild"], ["impact"], ["inside", true],
				["drive", {"buttons": FIRE, "secs": 1.5, "yaw": -0.7, "pitch": -0.5, "name": "Hubschrauber feuert aus dem Cockpit"}], ["impact"], ["shot", "21_cockpit"], ["inside", false], ["leave"],
				["assault", 0], ["shot", "22_dorf"], ["assault", 1], ["shot", "23_bruecke"], ["assault", 2], ["shot", "24_burgruine"],
				["assault", 3], ["shot", "25_waldlager"], ["assault", 4], ["shot", "26_depot"], ["phase", 1], ["restart"]]
		"flugplatz":
			_steps = [["join", 1], ["shot", "40_basis"],
				["board", 2],
				["drive", {"buttons": UP, "secs": 4.0, "yaw": -1.57, "min_alt": 12.0, "name": "Hubschrauber steigt"}], ["leave"], ["glide"],
				["assault", 0], ["shot", "44_flak"], ["board", 4],
				["drive", {"buttons": FIRE, "secs": 2.0, "yaw": 0.6, "pitch": 0.5, "name": "Flak feuert"}], ["shot", "48_flakschuetze"], ["leave"], ["assault", 1], ["overview", "62_karte"], ["shot", "45_lager"],
				["assault", 2], ["shot", "46_rollfeld"], ["board", 3], ["shot", "41_startbahn"],
				["drive", {"buttons": FWD, "secs": 5.0, "yaw": 0.0, "pitch": 0.3, "min_alt": 12.0, "min_move": 80.0, "name": "Flugzeug startet"}],
				["shot", "42_luftbild"], ["leave"], ["glide"], ["assault", 3], ["shot", "47_hoehe"], ["phase", 1], ["shot", "49_sieg"], ["restart"]]
		"flug":
			# Maus bis zum Anschlag: Die Kamera muss trotzdem hinter und über dem Flugzeug bleiben.
			_steps = [["join", 1], ["board", 3],
				["drive", {"buttons": FWD, "secs": 4.0, "yaw": -PI / 2.0, "pitch": 1.3, "min_alt": 8.0, "name": "Steigflug"}], ["camera"], ["shot", "50_steigen"],
				["drive", {"buttons": FWD, "secs": 1.5, "yaw": 1.5, "pitch": 0.0, "name": "Kurve"}], ["camera"], ["shot", "51_kurve"],
				["drive", {"buttons": FWD, "secs": 0.8, "yaw": 1.5, "pitch": -1.3, "name": "Sinkflug"}], ["camera"], ["shot", "52_sinken"],
				["inside", true], ["drive", {"buttons": FWD, "secs": 2.0, "yaw": 1.5, "pitch": 0.5, "name": "Cockpit steigt"}], ["shot", "53_cockpit"],
				["drive", {"buttons": FWD | FIRE, "secs": 1.0, "yaw": 1.5, "pitch": -0.35, "name": "Cockpit im Anflug"}], ["shot", "54_cockpit_anflug"], ["inside", false],
				["drive", {"buttons": FWD, "secs": 2.5, "yaw": 1.5, "pitch": 0.4, "name": "Geradeaus"}], ["banked", false], ["levels", false],
				["drive", {"buttons": FWD, "secs": 0.3, "yaw": 1.5, "pitch": 0.2, "name": "Schräglage halten"}],
				["drive", {"buttons": FWD, "secs": 2.5, "yaw": 2.3, "pitch": 0.2, "name": "Kurve gehalten"}], ["banked", true], ["shot", "55_schraeglage"], ["levels", true]]
		"besatzung_fahrer", "besatzung_schuetze", "besatzung_gast":
			# Drei Leute in einem Boot: Der erste fährt, der zweite hat das Buggeschütz, der dritte seine eigene Waffe.
			var seat := ["besatzung_fahrer", "besatzung_schuetze", "besatzung_gast"].find(scenario)
			var name_: String = ["Boot fährt", "Buggeschütz feuert", "Mitfahrer feuert"][seat]
			_steps = [["join", 3], ["board", 0, seat], ["crew", 3],
				["drive", {"buttons": BACK if seat == 0 else FIRE, "secs": 3.0, "yaw": [0.0, 0.5, -1.2][seat], "pitch": -0.05, "min_move": 4.0, "name": name_}],
				["fired", seat > 0], ["shot", "9%d_besatzung" % seat], ["idle", 2.0]]
		"flak":
			_steps = [["join", 1], ["board", 4], ["drive", {"buttons": 0, "secs": 1.5, "yaw": 0.8, "pitch": -0.1, "name": "Flak bemannt"}], ["shot", "60_flak_flach"],
				["drive", {"buttons": FIRE, "secs": 1.5, "yaw": 0.8, "pitch": 0.7, "name": "Flak feuert"}], ["shot", "61_flak_hoch"], ["leave"]]
		"schwimmen_fluss":
			_steps = [["join", 1], ["walk", -27.0, 25.0], ["swim", 13.0, 25.0], ["shot", "70_fluss"], ["swim", 50.0, 25.0, 60]]
		"schwimmen_see":
			# Vom Strand am Westufer in den Stausee und über die Rampe am Damm wieder heraus
			_steps = [["join", 1], ["walk", -90.0, -66.0], ["swim", -66.0, -72.0, 60], ["shot", "72_see"], ["swim", -66.0, -48.0, 90]]
		"schwimmen_meer":
			# Von der Deckkante des Trägers ins Wasser und schwimmend an den Strand
			_steps = [["join", 1], ["walk", -19.0, 200.0], ["swim", 4.0, 200.0, 100], ["shot", "71_meer"], ["swim", 4.0, 144.0, 150]]
		"schwimmen_leiter":
			# Vom Heck des Trägers ins Wasser, auf der Seeseite zur Leiter mittschiffs und wieder an Deck
			_steps = [["join", 1], ["walk", -19.0, 200.0], ["swim", 4.0, 200.0, 100], ["swim", -4.0, 226.0, 60], ["swim", -66.0, 220.0, 60], ["shot", "73_leiter"], ["ladder", -66.0, 209.0]]
		"silo":
			# Vom Leitstand über die Schachttreppen zwei Ebenen hinunter; "go" zählt Etagen zu 3,25 m über dem Schachtgrund.
			_steps = [["join", 1], ["shot", "40_start"], ["assault", 0], ["shot", "41_ostkehre"], ["assault", 1], ["shot", "42_bunkertor"],
				["assault", 2], ["shot", "43_leitstand"], ["walk", -11.25, -72.0], ["go", -11.25, -78.6, 20.0 / 3.25], ["go", -7.0, -79.5, 20.0 / 3.25],
				["go", -7.0, -98.5, 10.0 / 3.25], ["go", -10.0, -98.5, 10.0 / 3.25], ["go", -10.0, -80.0, 10.0 / 3.25], ["go", 7.0, -80.0, 10.0 / 3.25], ["go", 7.0, -98.5, 0],
				["assault", 3], ["shot", "44_raketenschacht"], ["phase", 1], ["restart"]]
		"siloback":
			_steps = [["join", 1], ["level", "silo", true], ["shot", "80_verteidigung"], ["phase", 1], ["shot", "81_gehalten"], ["restart"]]
		"hafenback", "staudammback", "bunkerback":
			# Verteidigen gegen Dummys: Bis zum Ende der Zeit kommt niemand.
			_steps = [["join", 1], ["level", scenario.trim_suffix("back"), true], ["shot", "90_%s_start" % scenario], ["phase", 1], ["restart"]]
		"verlust":
			# Verteidigen, ohne sich zu wehren: Die Bots nehmen Abschnitt für Abschnitt.
			_steps = [["join", 1], ["level", "coast", true, 1], ["shot", "95_verteidigung"], ["lost", 3], ["lost", 0], ["shot", "96_verloren"], ["phase", 2], ["shot", "97_niederlage"], ["restart"]]
		"hafen", "oelfeld", "polar", "staudamm", "dschungel", "oelfeldback", "polarback", "dschungelback":
			# Alle Ziele der Reihe nach zu Fuß erobern, je nach Szenario von der Gegenseite aus.
			var map := scenario.trim_suffix("back")
			_steps = [["join", 1], ["level", map, scenario != map], ["shot", "90_%s_start" % scenario]]
			var order := range(4 if map == "polar" else 5)
			if scenario != map:
				order.reverse()
			for k: int in order:
				if scenario == "hafen" and k == 4:
					# Landgang West, vordere Außentreppe, durchs Kabinendeck und das nördliche Treppenhaus auf die Brücke
					_steps.append(["walk", -42.0, -57.0])
					for at: Array in [[-43.5, -58.75, 3.0], [-50.0, -58.75, 6.0], [-50.0, -65.0, 6.0], [-64.75, -65.0, 6.0], [-64.75, -81.0, 9.25], [-70.25, -81.0, 9.25],
							[-70.25, -71.0, 9.25], [-68.0, -71.0, 9.25], [-68.0, -77.25, 12.5], [-73.0, -77.0, 12.5]]:
						_steps.append(["climb"] + at)
				_steps.append_array([["assault", k], ["shot", "9%d_%s" % [k + 1, scenario]]])
			_steps.append_array([["phase", 1], ["restart"]])
		"bunker":
			# Einstieg im kreisenden Flugzeug, ein Feuerstoß aus der Tür, Absprung; dann die drei Tore und durch den Westeingang in die Halle
			_steps = [["join", 1], ["level", "bunker", false], ["airborne"], ["shot", "90_flugzeug"], ["seat", 0], ["shot", "91_tuergeschuetz"],
				["drive", {"buttons": FIRE, "secs": 2.0, "min_alt": 60.0, "min_move": 40.0, "name": "Türgeschütz feuert"}], ["fired", true], ["leave"], ["glide"], ["airborne"], ["leave"], ["glide", true],
				["assault", 0], ["shot", "92_westtor"], ["assault", 1], ["shot", "93_nordtor"], ["assault", 2], ["shot", "94_osttor"], ["walk", -54.0, -50.0]]
			for at: Array in [[-49.0, -50.0, 20.0], [-36.0, -50.0, 14.0], [-36.0, -45.0, 14.0], [-40.0, -42.0, 14.0], [-40.0, -32.0, 14.0], [-32.0, -32.0, 14.0], [-32.0, -43.5, 8.5], [-19.0, -44.0, 8.5], [-9.0, -44.5, 8.5], [-9.0, -48.0, 8.5]]:
				_steps.append(["climb"] + at)
			_steps.append_array([["assault", 3], ["shot", "95_bunkerhalle"], ["phase", 1], ["restart"]])
		"frei":
			# Im Gefecht sind alle Ziele offen: kreuz und quer statt A bis E
			_steps = [["join", 1], ["assault", 2], ["shot", "30_frei"], ["assault", 0], ["assault", 1], ["assault", 4], ["assault", 3], ["phase", 1], ["restart"]]
		"stadt":
			# Markthalle und Platz, dann die Blickpunkte aus docs/konzepte/map-stadt, zuletzt die Kirche
			_steps = [["join", 1], ["assault", 0], ["shot", "39_markthalle"], ["assault", 1],
				["board", 7], ["drive", {"buttons": FIRE, "secs": 1.5, "yaw": PI, "pitch": 0.0, "name": "MG feuert"}], ["shot", "45_mg"], ["leave"], ["walk", 0.0, 35.0], ["walk", 1.0, 52.0], ["look", 0.0, 6.6, 14.0], ["shot", "40_strasse"],
				["walk", -3.0, 36.0], ["look", 5.0, 6.2, 22.0], ["shot", "41_platz"],
				["walk", 1.0, 53.0], ["go", 1.0, 65.0, 0], ["look", 0.0, 5.5, 20.0], ["shot", "42_haus"], ["go", 1.0, 53.0, 0],
				["walk", -8.0, 24.25], ["go", -14.0, 24.25, 0], ["go", -21.0, 24.25, 0], ["go", -21.0, 37.5, 0],
				["go", -14.0, 37.5, 0], ["go", -14.0, 28.4, 1], ["go", -20.5, 28.4, 1], ["go", -20.5, 37.5, 1],
				["go", -16.0, 37.5, 1], ["go", -16.0, 28.4, 2], ["go", -13.4, 28.4, 2], ["look", 8.0, 5.0, 25.0], ["shot", "43_oben"],
				["go", -8.0, 28.4, 0],
				["assault", 2], ["shot", "44_kirche"], ["phase", 1], ["restart"]]
		"stadtback":
			_steps = [["join", 1], ["level", "stadt", true], ["shot", "83_stuetzpunkt_nord"], ["assault", 2], ["shot", "84_kirche"], ["assault", 1], ["assault", 0],
				["shot", "85_markthalle"], ["phase", 1], ["restart"]]
		"wechsel":
			# Küste bis zum Ende halten, danach geht es auf der nächsten Map weiter.
			_steps = [["join", 1], ["level", "coast", true, 1], ["shot", "70_strandkopf"], ["base"], ["shot", "71_festland"], ["board", 1],
				["drive", {"buttons": FWD, "secs": 2.0, "min_move": 4.0, "name": "Panzer fährt"}], ["leave"], ["phase", 1], ["shot", "72_sieg"], ["restart"],
				["level", "flusstal", true], ["shot", "73_nordostbasis"], ["board", 2],
				["drive", {"buttons": UP, "secs": 3.0, "yaw": 1.57, "min_alt": 8.0, "name": "Hubschrauber steigt"}], ["leave"], ["glide"],
				["assault", 4], ["shot", "74_depot"]]
		"baeume":
			# Insel rückwärts: mit dem Panzer südlich des Plateaus einen Baum umfahren
			_steps = [["join", 1], ["level", "insel", true, 1], ["base"], ["shot", "90_plateau"], ["walk", 146.0, -163.0], ["board", 1],
				["drive", {"buttons": LevelData.BTN_RIGHT, "secs": 1.57, "name": "Panzer dreht"}], ["drive", {"buttons": FWD, "secs": 4.7, "min_move": 25.0, "name": "Panzer fährt"}],
				["felled"], ["shot", "91_baum"], ["drive", {"buttons": 0, "secs": 1.5, "name": "Panzer hält"}], ["shot", "92_stamm"], ["leave"]]
		"seiten_1", "seiten_2":
			# Je ein Mensch in Team 1 und Team 2, Bots füllen beide auf 8 auf; erst vorn, dann an der eigenen Basis.
			_steps = [["join", 1], ["side", int(scenario.right(1)) - 1, 8], ["shot", "98_" + scenario], ["base"], ["shot", "99_" + scenario], ["idle", 5.0]]
		"idle":
			_steps = [["join", 1], ["idle", 600.0]]
		"perf":
			# Blick vom Strand über Stellung und Dorf, während viele Figuren kämpfen.
			_steps = [["join", 1], ["board", 0], ["land"], ["walk", 4.0, 56.0], ["look", 4.0, 3.0, -20.0], ["sample", 20.0], ["shot", "14_volllast"]]
		"tour":
			_steps = [["join", 1], ["idle", 1.0], ["shot", "10_start"], ["board", 0], ["land"], ["walk", -2.0, 48.0], ["look", 8.0, 3.0, 12.0], ["idle", 0.5], ["shot", "11_strand"],
				["scope"], ["shot", "12_zielfernrohr"], ["walk", -53.0, -36.0], ["look", -62.0, 15.0, -74.0], ["idle", 0.8], ["shot", "13_bunker"]]
		_:
			_fail("unbekanntes Szenario " + scenario)
			_finish()


func _check(ok: bool, text: String) -> void:
	var line := "CHECK %s [%s] %s" % ["ok  " if ok else "FAIL", scenario, text]
	print(line)
	_lines.append(line)
	if not ok:
		_failed += 1


func _fail(text: String) -> void:
	_check(false, text)


func _build_grid() -> void:
	var level := _game.level
	var w := int((level.xmax - level.xmin) / 2.0)
	var h := int((level.wade - level.zmin) / 2.0)
	_astar.region = Rect2i(0, 0, w, h)
	_astar.cell_size = Vector2(2, 2)
	_astar.offset = Vector2(level.xmin + 1.0, level.zmin + 1.0)
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar.update()
	for x in w:
		for z in h:
			var p := _astar.get_point_position(Vector2i(x, z))
			if level.too_deep(p.x, p.y) or level.steep_cell(p.x, p.y):
				_astar.set_point_solid(Vector2i(x, z), true)
				continue
			if level.has_floors() and level.blocked(p.x, p.y, level.height(p.x, p.y), 0.75):
				_astar.set_point_solid(Vector2i(x, z), true)
	# Je Quader nur die Zellen darunter; alle Paare zu prüfen dauert auf großen Maps Sekunden.
	for b in level.blocks:
		if b.overhead:
			continue
		var lo: Vector2 = (Vector2(b.min.x, b.min.z) - Vector2(0.8, 0.8) - _astar.offset) / 2.0
		var hi: Vector2 = (Vector2(b.max.x, b.max.z) + Vector2(0.8, 0.8) - _astar.offset) / 2.0
		for x in range(maxi(0, floori(lo.x) + 1), mini(w, ceili(hi.x))):
			for z in range(maxi(0, floori(lo.y) + 1), mini(h, ceili(hi.y))):
				_astar.set_point_solid(Vector2i(x, z), true)


func _cell(p: Vector2) -> Vector2i:
	var level := _game.level
	var c := Vector2i(int((p.x - level.xmin) / 2.0), int((p.y - level.zmin) / 2.0))
	c = c.clamp(Vector2i.ZERO, _astar.region.size - Vector2i.ONE)
	if _astar.is_point_solid(c):
		for r in range(1, 6):
			for dx in range(-r, r + 1):
				for dz in range(-r, r + 1):
					var n := c + Vector2i(dx, dz)
					if _astar.region.has_point(n) and not _astar.is_point_solid(n):
						return n
	return c


## Sperrt Zellen unter stehenden Fahrzeugen und Wracks für die nächste Wegsuche; liefert die neu gesperrten.
func _block_vehicles() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for v: Dictionary in _game.latest.vehicles.values():
		if not LevelData.FOOTPRINTS.has(int(v.type)) or not (v.alive or v.wreck):
			continue
		var at := Vector2(v.pos.x, v.pos.z)
		var middle := Vector2i(((at - _astar.offset) / 2.0).round())
		for part: Array in LevelData.FOOTPRINTS[int(v.type)]:
			var reach := ceili((Vector2(part[0], part[1]).length() + Vector2(part[2], part[3]).length() + 0.8) / 2.0)
			for dx in range(-reach, reach + 1):
				for dz in range(-reach, reach + 1):
					var cell := middle + Vector2i(dx, dz)
					if not _astar.region.has_point(cell) or _astar.is_point_solid(cell):
						continue
					var off := (_astar.get_point_position(cell) - at).rotated(v.yaw) - Vector2(part[0], part[1])
					if absf(off.x) < float(part[2]) + 0.8 and absf(off.y) < float(part[3]) + 0.8:
						_astar.set_point_solid(cell, true)
						cells.append(cell)
	return cells


func _ship_between(a: Vector2, b: Vector2) -> bool:
	for d in _game.level.decks:
		if d.hull:
			var size := _game.level._hull_half(d) + Vector2(0.5, 0.5)
			var box := AABB(Vector3(d.x - size.x, -1.0, d.z - size.y), Vector3(size.x * 2.0, 2.0, size.y * 2.0))
			if box.intersects_segment(Vector3(a.x, 0.0, a.y), Vector3(b.x, 0.0, b.y)) != null:
				return true
	return false


## Hängt oder schwimmt er dicht an einer Bordwand und will woanders hin: ein Punkt gerade weg vom Schiff.
## Sonst dreht ihn die Wegsuche zurück an die Leiter, und er klettert auf und ab.
func _off_the_hull(here: Vector2, goal: Vector2) -> Vector2:
	for d in _game.level.decks:
		if not d.hull or _game._feet > d.y - 0.3:
			continue
		var size := _game.level._hull_half(d)
		var middle := Vector2(d.x, d.z)
		var off := here - middle
		var out := off.abs() - size
		var to := (goal - middle).abs() - size
		if maxf(out.x, out.y) > 1.2 or maxf(to.x, to.y) <= 1.2:
			continue
		if out.x > out.y:
			return here + Vector2(signf(off.x) * 3.0, 0.0)
		return here + Vector2(0.0, signf(off.y) * 3.0)
	return Vector2.INF


## Nächster Punkt auf dem kürzesten Weg im Wasser um die Schiffe herum, über deren Ecken.
func _around_ships(here: Vector2, goal: Vector2) -> Vector2:
	var points: Array[Vector2] = [here, goal]
	for d in _game.level.decks:
		if d.hull:
			var size := _game.level._hull_half(d) + Vector2(1.5, 1.5)
			for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
				points.append(Vector2(d.x, d.z) + corner * size)
	var net := AStar2D.new()
	for i in points.size():
		net.add_point(i, points[i])
		for k in i:
			if not _ship_between(points[i], points[k]):
				net.connect_points(i, k)
	for p in net.get_point_path(0, 1):
		if here.distance_to(p) > 0.5:
			return p
	return goal


## Läuft zum Ziel; true bei Ankunft. Liefert die Tastenbits über _data.buttons.
func _walk_to(goal: Vector2, tolerance := 1.5) -> bool:
	var here := Vector2(_game._pred.x, _game._pred.y)
	if here.distance_to(goal) <= tolerance:
		return true
	if goal.distance_to(_path_goal) > 2.0 or _path.is_empty():
		_path_goal = goal
		var parked := _block_vehicles()
		_path = _astar.get_point_path(_cell(here), _cell(goal))
		for cell in parked:
			_astar.set_point_solid(cell, false)
	while not _path.is_empty() and here.distance_to(_path[0]) < 1.4:
		_path.remove_at(0)
	var next := goal if _path.is_empty() else _path[0]
	if _game.swimming() and (_game.level.too_deep(goal.x, goal.y) or _ship_between(here, goal)):
		next = _around_ships(here, goal)
	var away := _off_the_hull(here, goal)
	if away != Vector2.INF:
		next = away
	_game.yaw = atan2(-(next.x - here.x), -(next.y - here.y))
	_game.pitch = 0.0
	_data.buttons = FWD | SPRINT
	_stuck_t += 1.0 / 30.0
	if _stuck_t > 1.5:
		# Auf einer Schiffsleiter ändert sich nur die Höhe.
		if here.distance_to(_stuck_from) < 0.8 and absf(_game._feet - _stuck_feet) < 0.5:
			# Festgelaufen: abwechselnd nach links und rechts zurücksetzen, dann neu planen.
			_dodge_t = 0.7
			_dodge_side = LevelData.BTN_RIGHT if _dodge_side == LevelData.BTN_LEFT else LevelData.BTN_LEFT
			_path = PackedVector2Array()
		_stuck_from = here
		_stuck_feet = _game._feet
		_stuck_t = 0.0
	if _dodge_t > 0.0 and away == Vector2.INF:
		_dodge_t -= 1.0 / 30.0
		_data.buttons = LevelData.BTN_BACK | _dodge_side
	return false


## Munition ist begrenzt: erst die Pistole, dann eine liegende Waffe holen. true, solange er dafür unterwegs ist.
func _rearm() -> bool:
	var me := _game.me
	if me.in_vehicle or me.ammo > 0 or me.reserve > 0 or me.reload > 0.0 or me.slot != _game.slot:
		return false
	if me.slot == 0:
		_game.select_slot(1)
		return false
	var here := Vector2(_game._pred.x, _game._pred.y)
	var best := Vector2.INF
	for d: Dictionary in _game.latest.devices.values():
		var at := Vector2(d.pos.x, d.pos.z)
		if d.type >= Game.DEV_WEAPON and d.type < Game.DEV_FLARE and here.distance_to(at) < here.distance_to(best):
			best = at
	if best == Vector2.INF:
		return false
	if _walk_to(best, 1.0) and _cool <= 0.0:
		_game.press("use")
		_game.select_slot(0)
		_cool = 0.8
	return true


## Trifft das Feuer auf einen Bot nichts, etwa hinter einer Kuppe, ignoriert ihn der Autopilot kurz und läuft weiter.
func _gives_up_on(id: int) -> bool:
	var hp: int = _game.latest.entities[id].hp
	if id != _foe or hp < _foe_hp:
		_foe_t = 0.0
	_foe = id
	_foe_hp = hp
	_foe_t += 1.0 / 30.0
	if _foe_t < 4.0:
		return false
	_ignored[id] = _total + 3.0
	_foe = -1
	return true


func _nearest_bot(range_m: float) -> int:
	var eye := _game.predicted_position() + Vector3(0, Game.EYE, 0)
	var best := -1
	var best_d := range_m
	# Fahrer sind mit Handwaffen nicht zu treffen.
	var drivers: Array = _game.latest.vehicles.values().map(func(v: Dictionary) -> int: return v.driver)
	for id: int in _game.latest.entities:
		var e: Dictionary = _game.latest.entities[id]
		if not e.foe or not e.alive or id in drivers or _total < _ignored.get(id, 0.0):
			continue
		var p := _game.soldier_position(id) + Vector3(0, 1.1, 0)
		var d := eye.distance_to(p)
		if d < best_d and _game.level.line_of_sight(eye, p):
			best = id
			best_d = d
	return best


## Zielt auf den Bot und schießt wie ein Mensch (Sniper: ein Klick je Schuss).
func _engage(id: int) -> int:
	var eye := _game.predicted_position() + Vector3(0, Game.EYE, 0)
	var d := _game.soldier_position(id) + Vector3(0, 1.1, 0) - eye
	_game.yaw = atan2(-d.x, -d.z)
	_game.pitch = atan2(d.y, Vector2(d.x, d.z).length())
	if _game.me.slot == 1:
		# Die Pistole feuert nur einmal je Klick.
		if _cool <= 0.0:
			_game.press("shot")
			_cool = 0.25
		return UP
	if _game.me.gun == 1:
		if _cool <= 0.0 and _data.get("aimed", 0.0) > 0.25:
			_game.press("shot")
			_cool = 1.3
		_data.aimed = _data.get("aimed", 0.0) + 1.0 / 30.0
		return UP
	return FIRE | UP


func _move_vehicle_done(step: Dictionary) -> bool:
	var v := _game.my_vehicle()
	if v.is_empty():
		_fail(step.name + ": nicht mehr im Fahrzeug")
		return true
	if not _data.has("from"):
		_data.from = v.pos
	if step.has("yaw"):
		_game.yaw = step.yaw
	if step.has("pitch"):
		_game.pitch = step.pitch
	_data.buttons = step.buttons
	if _t < step.secs:
		return false
	var from: Vector3 = _data.from
	var moved := Vector2(v.pos.x - from.x, v.pos.z - from.z).length()
	var alt: float = v.pos.y - maxf(0.0, _game.level.height(v.pos.x, v.pos.z))
	var ok := moved >= float(step.get("min_move", 0.0)) and alt >= float(step.get("min_alt", -100.0))
	_check(ok, "%s: %.1f m gefahren, Höhe %.1f m" % [step.name, moved, alt])
	return true


func _partner() -> Dictionary:
	for id: int in _game.mates():
		if id != _game.my_id and _game.latest.entities.has(id):
			var e: Dictionary = _game.latest.entities[id].duplicate()
			e.id = id
			return e
	return {}


## Führt den aktuellen Schritt aus; true, wenn er erledigt ist.
func _run_step(step: Array) -> bool:
	var me := _game.me
	var kind: String = step[0]
	match kind:
		"join":
			if _game.roster.size() < int(step[1]) or _t < 1.0:
				return false
			if int(step[1]) > 1:
				var p := _partner()
				_check(not p.is_empty() and p.alive, "Mitspieler sichtbar: %d Spieler, %d Figuren in derselben Runde" % [_game.roster.size(), _game.latest.entities.size()])
			return true
		"walk":
			# Ist die Runde schon entschieden, gibt es nichts mehr zu laufen.
			return _game.latest.phase != 0 or _walk_to(Vector2(step[1], step[2]))
		"go":
			# Gerade zum Punkt, auch über Treppen; prüft die Etage bei der Ankunft.
			var way := Vector2(step[1], step[2]) - _game._pred
			if way.length() < 0.4 and _game._vy == 0.0:
				var storey := (_game._feet - _game.level.height(step[1], step[2])) / 3.25
				_check(absf(storey - float(step[3])) < 0.05, "Etage %d bei %.1f/%.1f erreicht (%.2f)" % [step[3], step[1], step[2], storey])
				return true
			if way.length() >= 0.4:
				_game.yaw = atan2(-way.x, -way.y)
				_game.pitch = 0.0
				_data.buttons = FWD
			return false
		"climb":
			# Wie "go", aber mit der Standhöhe statt der Etage: x, z, Höhe
			var leg := Vector2(step[1], step[2]) - _game._pred
			if leg.length() < 0.4 and _game._vy == 0.0:
				_check(absf(_game._feet - float(step[3])) < 0.05, "Höhe %.2f bei %.1f/%.1f erreicht (%.2f)" % [step[3], step[1], step[2], _game._feet])
				return true
			if leg.length() >= 0.4:
				_game.yaw = atan2(-leg.x, -leg.y)
				_game.pitch = 0.0
				_data.buttons = FWD
			return false
		"idle":
			return _t >= float(step[1])
		"sample":
			_sampling = true
			if _t < float(step[1]):
				return false
			_sampling = false
			_report_frames()
			return true
		"look":
			var d := Vector3(step[1], step[2], step[3]) - _game.camera.position
			_game.yaw = atan2(-d.x, -d.z)
			_game.pitch = atan2(d.y, Vector2(d.x, d.z).length())
			return true
		"scope":
			_data.buttons = UP
			return _t > 0.6
		"shot":
			if shots_dir.is_empty() or DisplayServer.get_name() == "headless":
				return true
			if step[1] == "12_zielfernrohr":
				_data.buttons = UP
			if _t > 0.3 and not _data.has("taken"):
				_data.taken = true
				_screenshot(step[1])
			return _t > 0.6
		"board":
			if me.in_vehicle:
				_check(me.seat == (step[2] if step.size() > 2 else 0), "Einsteigen %s (Sitz %d)" % [Game.VEHICLE_NAMES[int(step[1])], me.seat])
				return true
			var target := -1
			var best := INF
			for id: int in _game.latest.vehicles:
				var v: Dictionary = _game.latest.vehicles[id]
				if v.type == int(step[1]) and v.alive and (v.crew == step[2] if step.size() > 2 else v.driver == 0):
					var d := Vector2(v.pos.x - _game._pred.x, v.pos.z - _game._pred.y).length()
					if d < best:
						best = d
						target = id
			if target < 0:
				return false
			if _game.vehicle_in_reach() == target:
				if _cool <= 0.0:
					_game.press("use")
					_cool = 0.8
			else:
				var at: Vector3 = _game.latest.vehicles[target].pos
				var goal := Vector2(at.x, at.z)
				if int(step[1]) == 0:
					# Zu Fuß an die Deckkante neben dem Boot, schwimmend an seine Außenseite.
					for dx: float in [-3.5, 3.5]:
						if _game.level.too_deep(at.x + dx, at.z) == _game.swimming():
							goal.x += dx
							break
				_walk_to(goal, 0.6)
			return false
		"land":
			if not me.in_vehicle:
				_check(me.alive and me.pos.z < 152.0, "Vom Boot am Strand ausgestiegen")
				return true
			# Am Strand sitzt das Boot auf, je nach Stelle etwas früher oder später.
			var bow: float = _game.my_vehicle().get("pos", me.pos).z
			if bow < float(_data.get("bow", INF)) - 0.2:
				_data.bow = bow
				_data.since = _t
			if bow > 134.0 and (bow > 144.0 or _t - float(_data.since) < 1.0):
				_data.buttons = FWD
			elif _cool <= 0.0:
				_game.press("use")
				_cool = 0.8
			return false
		"swim":
			# Geradeaus durchs Wasser, ohne den Umweg über die Brücke.
			var here := Vector2(_game._pred.x, _game._pred.y)
			var goal := Vector2(step[1], step[2])
			_data.wet = int(_data.get("wet", 0)) + int(_game.swimming())
			if here.distance_to(goal) < 1.5:
				var need: int = step[3] if step.size() > 3 else 1
				_check(_data.wet >= need and _game.stats.corrections == 0, "Geschwommen: %d Takte, Korrekturen %d" % [_data.wet, _game.stats.corrections])
				return true
			_game.yaw = atan2(-(goal.x - here.x), -(goal.y - here.y))
			_data.buttons = FWD | SPRINT
			return false
		"ladder":
			# Eine Schiffsleiter hinauf, bis man an Deck steht.
			var here := Vector2(_game._pred.x, _game._pred.y)
			if me.pos.y > 2.75 and _game.level.height(me.pos.x, me.pos.z) > 2.75:
				_check(_game.stats.corrections == 0, "Über die Leiter an Deck, Korrekturen %d" % _game.stats.corrections)
				return true
			_game.yaw = atan2(-(float(step[1]) - here.x), -(float(step[2]) - here.y))
			_data.buttons = FWD
			return false
		"leave":
			if not me.in_vehicle:
				if _t < 0.4:
					return false
				_check(me.alive, "Ausgestiegen, Position %.0f/%.0f" % [me.pos.x, me.pos.z])
				return true
			if _cool <= 0.0:
				_game.press("use")
				_cool = 0.8
			return false
		"overview":
			if not _game.overview and not _data.has("photo"):
				_game.toggle_overview()
			if _t < 0.5:
				return false
			if not _data.has("photo"):
				_data.photo = true
				_check(_game.overview and _game.camera.projection == Camera3D.PROJECTION_ORTHOGONAL, "Übersichtskarte offen")
				_screenshot(step[1])
			if _t < 0.8:
				return false
			_game.overview = false
			return true
		"glide":
			# Mit dem Fallschirm nach vorn steuern, bis der Boden erreicht ist.
			if not _data.has("top"):
				_data.top = me.pos.y
				_data.start = me.pos
				_data.fixes = _game.stats.corrections
				_check(_game.gliding(), "Abgesprungen in %.0f m" % me.pos.y)
			_data.buttons = FWD
			if step.size() > 1 and _t > 1.0 and not _data.has("pulled"):  # Schirm von Hand öffnen
				_data.pulled = true
				_game.press("use")
			if _data.has("pulled") and _t > 1.6 and not _data.has("early"):
				_data.early = true
				_check(_game.gliding() and not _game.diving() and _game.drop_height(me.pos) > Game.CHUTE_OPEN, "Schirm früh geöffnet, %.0f m über dem Boden" % _game.drop_height(me.pos))
			if _game.gliding():
				if _game.diving() and _t > 0.8 and not _data.has("dive"):
					_data.dive = true
					_screenshot("60_freier_fall")
				if not _game.diving() and _t > 0.8 and not _data.has("photo"):
					_data.photo = true
					_game.pitch = 1.0
					_screenshot("61_fallschirm")
				return false
			_check(me.alive and _game.stats.corrections == _data.fixes and _data.start.distance_to(me.pos) > 5.0, "Gelandet nach %.1f s, Korrekturen %d" % [_t, _game.stats.corrections - int(_data.fixes)])
			return true
		"drive":
			# Zwischen zwei Schüssen eines Geschützes ist das Flag kurz aus: über die ganze Fahrt merken.
			_fired = (_fired and _data.has("driven")) or _game.latest.entities.get(_game.my_id, {}).get("firing", false)
			_data.driven = true
			return _move_vehicle_done(step[1])
		"crew":
			if _game.my_vehicle().get("crew", 0) < int(step[1]):
				return false
			# Die Anzeige läuft dem Serverstand kurz hinterher.
			_data.full = _data.get("full", _t)
			if _t < _data.full + 0.5:
				return false
			var mates := 0
			for id: int in _game._soldiers:
				var body: Node3D = _game._soldiers[id].node
				if id != _game.my_id and _game.latest.entities[id].seated and body.visible and body.position.distance_to(_game.vehicle_position(me.vehicle)) < 4.0:
					mates += 1
			_check(mates == int(step[1]) - 1, "%d Mitfahrende sichtbar an Bord" % mates)
			# Wer aus den eigenen Augen schaut, steckt sonst in der eigenen Figur.
			var own: bool = _game._soldiers[_game.my_id].node.visible
			_check(own != _game.rides_ego(), "eigene Figur %s" % ("sichtbar" if own else "ausgeblendet"))
			return true
		"felled":
			var down := _game.level.trees.filter(func(t: Dictionary) -> bool: return t.felled).size()
			_check(down > 0, "%d Baum umgefahren" % down)
			return true
		"fired":
			_check(_fired == step[1], "eigene Waffe %s" % ("feuert" if _fired else "schweigt"))
			return true
		"inside":
			_game.inside = step[1]
			return true
		"impact":  # Das Fadenkreuz liegt dort, wo die Schüsse einschlagen, nicht irgendwo auf dem Weg.
			var ray := _game.aim_ray()
			var end: Vector3 = ray[0] + ray[1] * _game.aim_range
			var above := end.y - maxf(0.0, _game.level.surface(end.x, end.z))
			_check(_game.aim_range < 199.0 and absf(above) < 4.0, "Fadenkreuz am Einschlag: %.0f m weit, %.1f m über Grund" % [_game.aim_range, above])
			return true
		"levels":  # nur für diesen Lauf, nicht gespeichert
			_game.Settings.plane_levels = step[1]
			return true
		"banked":
			var roll: float = _game._vehicles[me.vehicle].rotation.z
			_check(_game.flying() and (roll > 0.5) == step[1] and (absf(roll) < 0.2) != step[1], "Schräglage %.2f" % roll)
			return true
		"camera":
			var plane: Node3D = _game._vehicles[me.vehicle]
			var offset := Basis.from_euler(Vector3(plane.rotation.x, plane.rotation.y, 0)).inverse() * (_game.camera.position - plane.position)
			var tilt := _game.camera.rotation.x - plane.rotation.x
			var seen := _game.get_viewport().get_visible_rect().has_point(_game.camera.unproject_position(plane.position))
			_check(_game.flying() and offset.z > 11.0 and offset.y > 3.5 and absf(tilt + 0.22) < 0.12 and seen, "Kamera fest hinter und über dem Flugzeug (%.1f m, %.1f m, Winkel %.2f)" % [offset.z, offset.y, tilt])
			return true
		"cannon":
			if not _data.has("shots"):
				_data.shots = _game.stats.shots_seen
				_game.press("shot")
			if _t < 0.8:
				return false
			_check(_game.stats.shots_seen > _data.shots, "Panzerkanone feuert")
			return true
		"assault":
			return _assault(int(step[1]))
		"lost":
			if _game.goal_owner(int(step[1])) != -1:
				return false
			_check(true, "%s verloren, Abschnitt %d" % [_game.level.objectives[int(step[1])].name, _game.latest.section + 1])
			return true
		"base":
			# Über die Karte mit einer anderen Klasse an der Basis neu einsteigen.
			_data.spawn = 1
			var at_base := Vector2(me.pos.x, me.pos.z).distance_to(_game.level.base_center()) < 30.0
			if me.alive and at_base:
				_check(true, "an der Basis eingestiegen")
				_game.overview = false
				_path = PackedVector2Array()
				return true
			if me.alive and not _data.has("asked"):
				_data.asked = true
				_game.overview = true
				_game.picked_class = (me.cls + 1) % 4
				_game.redeploy()
			return false
		"airborne":
			# Wie "base", aber über den Einstiegspunkt, der mit dem Transportflugzeug fliegt
			_data.spawn = Game.SECOND_BASE
			if me.alive and me.in_vehicle and _game.my_vehicle().get("type", -1) == Game.TRANSPORT:
				var mark: Vector3 = _game.spawn_points()[0].pos
				_check(me.seat >= Game.TRANSPORT_CABIN and mark.distance_to(_game.my_vehicle().pos) < 1.0, "im Flugzeug eingestiegen, Platz %d in %.0f m" % [me.seat + 1, me.pos.y])
				_game.overview = false
				return true
			if me.alive and not _data.has("asked"):
				_data.asked = true
				_game.overview = true
				_game.picked_class = (me.cls + 1) % 4
				_game.redeploy()
			return false
		"seat":
			if me.in_vehicle and me.seat == int(step[1]):
				if _t < 0.5:
					return false
				_check(_game.door_gun(_game.my_vehicle().type, me.seat) == _game.inside_view(), "Platz %d eingenommen" % (me.seat + 1))
				return true
			if _cool <= 0.0:
				_game._choose_seat(int(step[1]))
				_cool = 0.5
			return false
		"phase":
			if _game.latest.phase == int(step[1]):
				_check(true, "Runde beendet: %s" % ("gemeinsamer Sieg" if int(step[1]) == 1 else "gemeinsame Niederlage"))
				return true
			if _game.latest.phase != 0:
				_fail("falsches Rundenergebnis %d" % _game.latest.phase)
				return true
			return false
		"restart":
			if not _data.has("round"):
				_data.round = _game.latest.round
			if _game.latest.round != _data.round and _game.latest.phase == 0:
				var fresh: float = [0.0, 1.0, 0.5][_game.level.mode]
				_check(me.alive and _game.latest.section == 0 and absf(_game.latest.progress[0] - fresh) < 0.01, "Neustart: Runde %d, Ziele zurückgesetzt" % _game.latest.round)
				return true
			# Der Server sperrt den Neustart kurz; der erste Client, der drückt, startet für alle.
			if _t > 4.0 and _cool <= 0.0 and _game.latest.phase != 0:
				_game.press("restart")
				_cool = 1.0
			return false
		"level":
			if _t < 1.0:
				return false
			# Verteidiger beginnen vorn an einem Ziel, bei einem ungedeckten Vorposten im Abschnitt dahinter (step[3]), alle anderen an der Basis.
			var places: Array[Vector2] = [_game.level.base_center()]
			if _game.level.mode == LevelData.Mode.DEFEND:
				places.clear()
				for k in _game.level.objectives.size():
					if _game.level.section_of(k) == (step[3] if step.size() > 3 else int(_game.latest.section)):
						places.append(Vector2(_game.level.objectives[k].x, _game.level.objectives[k].z))
			var at := Vector2(me.pos.x, me.pos.z)
			_check(_game.level.id == step[1] and _game.level.reversed == step[2] and places.any(func(p: Vector2) -> bool: return at.distance_to(p) < 20.0), "Start auf %s, %s" % [_game.level.title(), _game.level.start_side()])
			_path = PackedVector2Array()
			_build_grid()
			return true
		"side":
			if _t < 1.5 or _game.rivals().is_empty():
				return false
			var others: Array = _game.latest.entities.values()
			var foes := others.filter(func(e: Dictionary) -> bool: return e.foe).size()
			# Ein überzähliger Bot je Seite geht erst, wenn er fällt.
			var own := others.size() - foes
			_check(_game.team == step[1] and foes in [step[2], step[2] + 1] and own in [step[2], step[2] + 1], "Team %d, %d Gegner unter %d Figuren" % [_game.team + 1, foes, others.size()])
			var rival: Array = _game.rivals().keys()
			_check(_partner().is_empty() and rival.size() == 1 and _game.latest.entities[rival[0]].foe and not _game.latest.entities[rival[0]].bot, "der andere Mensch ist ein Gegner")
			var homes := _game.level.vehicle_homes
			var wrong: Array = _game.latest.vehicles.keys().filter(func(id: int) -> bool: return id >= homes.size() or homes[id].type != _game.latest.vehicles[id].type)
			_check(wrong.is_empty(), "%d Fahrzeuge wie auf dem Server%s" % [homes.size(), "" if wrong.is_empty() else ", falsch: " + str(wrong.map(func(id: int) -> Array: return [id, _game.latest.vehicles[id].type]))])
			var places := _game.spawn_points().map(func(p: Dictionary) -> float: return Vector2(p.pos.x, p.pos.z).distance_to(Vector2(me.pos.x, me.pos.z)))
			_check(places.min() < 40.0, "Start an einem eigenen Einstiegspunkt (%.0f m)" % places.min())
			return true
		"get_hurt":
			if me.alive and me.hp < 100:
				_hurt_hp = me.hp
				_check(true, "von Bots getroffen: LP %d" % me.hp)
				return true
			_seek_fire(Vector2(step[1], step[2]))
			return false
		"heal":
			# Warten, bis der verwundete Mitspieler nah genug ist, dann heilen.
			var p := _partner()
			if p.is_empty():
				return false
			if not _data.has("before"):
				var near: bool = Vector2(p.pos.x - me.pos.x, p.pos.z - me.pos.z).length() < 6.0
				if near and p.alive and p.hp < 100 and me.ability <= 0.0:
					_data.before = p.hp
					_data.at = _t
					_game.press("ability")
				elif not near:
					# Nach einem Ausfall wieder zum Treffpunkt.
					_walk_to(Vector2(8.0, 55.0))
				return false
			if p.hp > _data.before:
				_check(true, "Teamheilung: Mitspieler von %d auf %d LP" % [_data.before, p.hp])
				return true
			if _t - _data.at > Game.WORK_SECS + 2.0:
				_fail("Teamheilung ohne Wirkung")
				return true
			return false
		"fall":
			if not me.alive:
				_check(me.down > 0.0 and not _game.deploying(), "liegt am Boden, noch %.0f s Zeit" % me.down)
				_fell_at = Vector2(me.pos.x, me.pos.z)
				return true
			_seek_fire(Vector2(step[1], step[2]))
			return false
		"be_revived":
			if me.alive:
				_check(me.hp > 0 and Vector2(me.pos.x, me.pos.z).distance_to(_fell_at) < 3.0, "am Ort des Ausfalls wiederbelebt, LP %d" % me.hp)
				return true
			if _t > 24.0:  # 20 s am Boden, während jemand hilft, steht die Zeit
				_fail("nicht rechtzeitig wiederbelebt")
				return true
			return false
		"revive":
			var p := _partner()
			if p.is_empty():
				return false
			if _data.has("went") and p.alive:
				_check(true, "Mitspieler wiederbelebt")
				_check(_game._called.is_empty(), "danach endet der Ruf")
				return true
			if p.alive and me.alive:
				_walk_to(Vector2(p.pos.x, p.pos.z), 14.0)  # in der Nähe bleiben, die Zeit am Boden ist knapp
				if me.hp < 60 and me.ability <= 0.0:
					_game.press("ability")
			if p.alive or not me.alive:
				return false
			if not _data.has("went"):
				_check(not _game._called.is_empty(), "der Gefallene ruft den Sanitäter")
			_data.went = true
			# Der Weg führt durchs Feuer. Beim Gefallenen nicht mehr heilen: Das belegt die Hände.
			if me.hp < 60 and me.ability <= 0.0 and Vector2(p.pos.x - me.pos.x, p.pos.z - me.pos.z).length() > 6.0:
				_game.press("ability")
			var bot := _nearest_bot(40.0)
			if bot >= 0:
				_game.select_slot(0)
				_data.buttons = _engage(bot)
				return false
			_game.select_slot(2)
			if _walk_to(Vector2(p.pos.x, p.pos.z), 1.5) and _cool <= 0.0:
				_game.press("shot")
				_cool = 0.6
			return false
		"be_healed":
			# Die Heilung kann schon auf dem Rückweg angekommen und durch neue Treffer wieder aufgezehrt sein.
			if _healed_to > 0:
				_check(true, "Teamheilung empfangen: %d → %d LP" % [_hurt_hp, _healed_to])
				return true
			return false
	_fail("unbekannter Schritt " + kind)
	return true


## An einen Ort und, wenn dort niemand schießt, dem Gegner entgegen.
func _seek_fire(at: Vector2) -> void:
	_data.there = _data.get("there", false) or _walk_to(at, 1.0)
	if _data.there:
		var foes: Array = _game.latest.entities.values().filter(func(e: Dictionary) -> bool: return e.foe and e.alive)
		if not foes.is_empty():
			_walk_to(Vector2(foes[0].pos.x, foes[0].pos.z), 6.0)


## Zum Ziel vorrücken, sichtbare Bots bekämpfen, bis das Ziel eingenommen ist.
func _assault(objective: int) -> bool:
	if _game.goal_done(objective) or _game.latest.phase == 1:
		_check(true, "Ziel %s eingenommen (Abschnitt %d)" % [_game.level.objectives[objective].name, _game.latest.section + 1])
		return true
	var me := _game.me
	if not me.alive:
		return false
	var o: Dictionary = _game.level.objectives[objective]
	var offset := Vector2(2.0 if _game.my_id % 2 == 0 else -2.0, 3.0)
	var goal := Vector2(o.x, o.z) + offset
	if me.cls == 2 and me.ability <= 0.0 and me.hp < 100:
		_game.press("ability")
	if _rearm():
		return false
	var bot := _nearest_bot(55.0)
	# Ohne einen Schuss läuft er weiter zum Ziel, statt mit leerer Waffe zu zielen.
	var dry: bool = me.ammo == 0 and me.reserve == 0 and me.reload <= 0.0
	if bot >= 0 and not dry and not _gives_up_on(bot):
		if not _data.has("scoped") and me.cls == 1 and _data.get("aimed", 0.0) > 0.5:
			_data.scoped = true
			_screenshot("06_zielfernrohr")
		_data.buttons = _engage(bot)
		return false
	_data.aimed = 0.0
	# Ohne sichtbare Gegner im Ziel: verbliebene Bots aufsuchen, sonst halten. Der Bot bleibt das
	# Ziel, bis er fällt; sonst pendelt die Figur zwischen Flagge und Deckung.
	var here := _game._pred
	if _game.latest.contested & (1 << objective) and here.distance_to(Vector2(o.x, o.z)) <= float(o.radius) + 6.0:
		for id: int in _game.latest.entities:
			var e: Dictionary = _game.latest.entities[id]
			if e.foe and e.alive and Vector2(e.pos.x - o.x, e.pos.z - o.z).length() <= float(o.radius):
				var way := Vector2(e.pos.x, e.pos.z) - here
				if way.length() < 4.0:
					# Hinter einer Ecke: seitlich ausweichen, bis er zu sehen ist.
					_game.yaw = atan2(-way.x, -way.y)
					_data.buttons = LevelData.BTN_LEFT if int(_t / 2.0) % 2 == 0 else LevelData.BTN_RIGHT
				else:
					_walk_to(Vector2(e.pos.x, e.pos.z), 0.8)
				return false
	_walk_to(goal, 1.0)
	return false


func _process(delta: float) -> void:
	if _sampling:
		_frames.append(delta * 1000.0)
		_draws = maxi(_draws, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))


func _report_frames() -> void:
	if _frames.size() < 2:
		return
	var sorted := _frames.duplicate()
	sorted.sort()
	var total := 0.0
	for f in sorted:
		total += f
	var line := "PERF frames=%d mittel=%.2fms p99=%.2fms max=%.2fms fps=%.0f draw_calls_max=%d figuren=%d" % [sorted.size(), total / sorted.size(), sorted[int((sorted.size() - 1) * 0.99)], sorted[sorted.size() - 1], 1000.0 * sorted.size() / total, _draws, _game.latest.entities.size()]
	print(line)
	_lines.append(line)


func _screenshot(file_name: String) -> void:
	if shots_dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var path := shots_dir.path_join(file_name + ".png")
	var error := get_viewport().get_texture().get_image().save_png(path)
	print("SHOT ", path, " ", error_string(error), " fps=", Engine.get_frames_per_second())


## Von Game vor jedem Eingabekommando aufgerufen; liefert die Tastenbits.
func control(game: Game) -> int:
	if _game == null:
		_game = game
		_build_grid()
	var dt := 1.0 / 30.0
	_total += dt
	_cool -= dt
	if _done:
		return 0
	if Engine.get_physics_frames() % 30 == 0 and _total > 3.0:
		_fps.append(Engine.get_frames_per_second())
	if _total > 280.0:
		_fail("Zeitlimit im Schritt %s" % str(_steps[_index]))
		_finish()
		return 0
	_data.buttons = 0
	if not game.me.alive and game.playing() and game.latest.tickets > 0 and scenario != "revive_down":
		# Aufgeben und am vordersten Punkt einsteigen.
		if game.me.down > 0.0 and _cool <= 0.0:
			game.press("confirm")
			_cool = 0.5
		game.choose_spawn(_data.get("spawn", game.spawn_points()[-1].id))
	if scenario == "heal_rifle" and _healed_to == 0 and _index > 3 and not game.me.alive:
		# Vor der Heilung ausgefallen: noch einmal nach vorn und treffen lassen.
		_index = 3
		_t = 0.0
		_data = {}
		_path = PackedVector2Array()
		_hurt_hp = 0
	if _hurt_hp > 0 and _healed_to == 0:
		if game.me.alive and game.me.hp > _hurt_hp:
			_healed_to = game.me.hp
		else:
			_hurt_hp = game.me.hp
	var step: Array = _steps[_index]
	var kind: String = step[0]
	if not game.me.alive and kind in ["walk", "board", "drive", "leave", "land", "cannon"] and scenario.begins_with("coop"):
		return 0
	_t += dt
	var buttons_done := _run_step(step)
	var buttons: int = _data.get("buttons", 0)
	if buttons_done:
		print("STEP [%s] %s fertig nach %.1f s" % [scenario, str(step[0]), _t])
		_index += 1
		_t = 0.0
		_data = {}
		_path = PackedVector2Array()
		_path_goal = Vector2.INF
		if _index >= _steps.size():
			_finish()
	elif _t > (180.0 if kind == "phase" else 120.0) and kind != "idle":
		var target := _nearest_bot(55.0) if kind == "assault" else -1
		_fail("Schritt %s hängt bei %.0f/%.0f, Ziel im Visier: %s" % [str(step), game.me.pos.x, game.me.pos.z, str(_game.soldier_position(target)) if target >= 0 else "keins"])
		_finish()
	return buttons


func _finish() -> void:
	_done = true
	var s := _game.stats if _game != null else {}
	var fps := 0.0
	for f in _fps:
		fps += f
	var summary := "RESULT %s [%s] fehler=%d dauer=%.1fs fps_mittel=%.0f stats=%s" % ["pass" if _failed == 0 else "FAIL", scenario, _failed, _total, fps / maxi(1, _fps.size()), JSON.stringify(s)]
	print(summary)
	_lines.append(summary)
	if not report_path.is_empty():
		var file := FileAccess.open(report_path, FileAccess.WRITE)
		if file != null:
			file.store_string("\n".join(_lines) + "\n")
	# Kurz weiterlaufen, damit der Partner den Endstand noch sieht.
	await get_tree().create_timer(2.0).timeout
	_game.disconnect_now()
	get_tree().quit(0 if _failed == 0 else 1)
