class_name Game
extends Node3D
## Verbindung, Eingabe, Vorhersage der eigenen Figur und Darstellung des Serverzustands.

signal left(reason: String)
## Antwort des Servers auf einen Adminbefehl (Net.ADMIN_…).
signal admin_answered(action: int, result: int)

const Fighter := preload("res://scripts/fighter.gd")
const Cruiser := preload("res://scripts/cruiser.gd")
const Tank := preload("res://scripts/tank.gd")
const Heli := preload("res://scripts/heli.gd")
const Transport := preload("res://scripts/transport.gd")
const DT := 1.0 / 30.0
const EYE := 1.6
## Darstellungsverzug in Server-Ticks (ca. 100 ms).
const INTERP_TICKS := 3.0
const CLASS_NAMES := ["Schütze", "Scharfschütze", "Sanitäter", "Mechaniker"]
## Entfernung mit vollem Schaden in Metern, wie `sweet` in server/src/sim/mod.rs; zuletzt die Pistole.
const GUN_SWEET := [Vector2(10, 55), Vector2(0, 140), Vector2(0, 18), Vector2(35, 90), Vector2(0, 15)]
## Schaden, Schüsse je Sekunde und Magazin der Hauptwaffen wie in weapon() im Server, nur für die Anzeige
const GUN_BASE := [[26.0, 1.0 / 0.13, 30], [80.0, 1.0 / 1.2, 5], [20.0, 10.0, 32], [20.0, 1.0 / 0.115, 25]]
## Schuss mit Schalldämpfer (SHOT_QUIET im Server)
const SHOT_QUIET := 4
const GUN_NAMES := ["Sturmgewehr", "Scharfschützengewehr", "Maschinenpistole", "Karabiner"]
## Ausrüstung je Klasse (ab Taste 3) und ihr Vorrat; 0 = unbegrenzt. Gegenstück: server/src/sim/gear.rs
const GADGET_NAMES := [["Splittergranate", "Munitionskiste"], ["Claymore", "Bewegungssensor", "Mörser"], ["Defibrillator", "Rauchgranate"], ["Schweißgerät", "Panzerfaust", "Panzermine"]]
## Kurzbeschreibung auf den Klassenkarten, zwei Zeilen.
const CLASS_HINTS := [["Allrounder für mittlere Entfernung,", "versorgt andere mit Munition"], ["Trifft sehr weit und durchschlägt,", "sichert Wege ab"],
	["Heilt das Team mit F und holt", "Gefallene zurück"], ["Repariert Fahrzeuge und", "knackt Panzer"]]
const GADGET_MAX := [[2, 1], [2, 1, 3], [0, 2], [0, 2, 2]]
const FLAK := 4
const CANNON := 5
const AA := 6
const MG := 7
## Neigung der MG-Stellung (wie im Server).
const MG_ARC := Vector2(-0.5, 0.9)
const CRUISER := 8
const VEHICLE_NAMES := ["Landungsboot", "Panzer", "Hubschrauber", "Flugzeug", "Flak", "Festgeschütz", "Flak", "MG", "Kreuzer", "Transportflugzeug"]
## Fahrzeuge mit mehreren Plätzen (F1, F2 …), wie `seats` im Server.
const SEAT_COUNT := {0: 8, 1: 3, 2: 3, 8: 3, 9: 8}
const VEHICLE_RADIUS := [2.4, 3.0, 2.5, 2.4, 1.4, 1.5, 1.5, 0.6, 2.5, 3.0]
## Kreuzer (wie im Server): Steuerstand vor der Brücke, Kamera über dem Schiff, Nachladezeit der Türme.
const VEHICLE_HEIGHT := [1.8, 3.2, 3.0, 2.9, 1.8, 2.0, 2.0, 1.3, 8.5, 3.4]
## Transportflugzeug der Angreifer: kreist unverwundbar über der Map; Plätze 0 und 1 stehen an den Türgeschützen, dahinter
## sitzen die Springer. Gegenstücke in server/src/sim/transport.rs (CABIN, DOORS, DOOR_*).
const TRANSPORT := LevelData.TRANSPORT
const TRANSPORT_CABIN := 2
const TRANSPORT_DOORS := [Vector3(-1.45, 0.5, -3.5), Vector3(-1.45, 0.5, 4.0)]
const TRANSPORT_GUN_Y := 1.1
const TRANSPORT_GUN_BACK := 0.8
const TRANSPORT_ARC := 1.15
const TRANSPORT_PITCH := Vector2(-1.3, 0.3)
## Augen des Bordschützen über und hinter dem Drehpunkt; sie schwenken mit, nach unten lehnt man sich so aus der Tür.
const TRANSPORT_EYE := Vector3(0, 0.42, 0.75)
const CRUISER_HELM := Vector3(0, 0, -3.3)
const CRUISER_EYE := 14.0
const CRUISER_RELOAD := 9.0
## Bordflak des Kreuzers auf Sitz 1 und 2 (wie im Server): Standfläche, Rohrhöhe, Schütze dahinter, Schwenk ab querab, Neigung.
const CRUISER_AA := [Vector3(-2.9, 4.6, -0.9), Vector3(2.9, 4.6, -0.9)]
const CRUISER_AA_GUN_Y := 1.25
const CRUISER_AA_BACK := 0.7
const CRUISER_AA_ARC := 1.55
const CRUISER_AA_PITCH := Vector2(-0.25, 1.4)
## Kamera dicht hinter dem Schützen und außenbords versetzt, sonst steht sie in der Brücke (steuerbord; backbord gespiegelt).
const CRUISER_AA_CAM := Vector3(0.6, 2.3, 2.0)
const VEHICLE_CAM := [11.0, 12.5, 15.0, 14.0]
## Mausrad im Fahrzeug: Kameraabstand als Vielfaches des üblichen, eine Raste ändert ihn um ZOOM_STEP.
const ZOOM_STEP := 1.12
const ZOOM_NEAR := 0.5
const ZOOM_NEAR_GUN := 0.75  # an festen Geschützen, sonst steckt sie im Schützen
const ZOOM_FAR := 1.7
## Zieloptik des Panzers im Turm: rechts unter dem Rohr, das oben links ins Bild ragt. Das Mausrad wählt die Vergrößerung.
const OPTIC := Vector3(0.36, 0.2, -1.2)
const OPTIC_POWERS := [1.0, 2.0, 3.0, 4.0]
const MUZZLE_HEIGHT := [1.6, 2.45, 0.4, 1.4, 0.9, 1.7, 1.7, 1.25, CRUISER_EYE, 1.6]
## Kamera schräg hinter dem Richtschützen: (rechts, hoch, zurück). Rechts vorbei, damit er das Fadenkreuz nie verdeckt.
const GUNNER_CAM := {FLAK: Vector3(0.9, 2.7, 4.2), CANNON: Vector3(1.0, 3.0, 4.6), AA: Vector3(1.0, 3.0, 4.6), MG: Vector3(0.75, 2.0, 2.7)}

const EV_SHOT := 1
const EV_HIT := 2
const EV_DEATH := 3
const EV_EXPLOSION := 4
const EV_HEAL := 5
const EV_CAPTURE := 6
const EV_MESSAGE := 7
const EV_REVIVE := 8
const EV_REPAIR := 9
const EV_VEHICLE_HIT := 10
const EV_LOCKER := 11
## Tätigkeiten, die Zeit kosten. Gegenstück: server/src/sim/work.rs
const WORK_SECS := 2.5
const WORK_AMMO := 1
const WORK_REVIVE := 4
const WORK_BEING_REVIVED := 5
const WORK_NAMES := ["", "Munition auffüllen", "Heilen", "Team heilen", "Wiederbeleben", "Ein Sanitäter hilft dir"]

const REJECTIONS := {
	Net.REJECT_FULL: "Server ist voll.",
	Net.REJECT_PASSWORD: "Der Server verlangt das richtige Passwort.",
	Net.REJECT_KICKED: "Ein Admin hat dich vom Server geworfen.",
	Net.REJECT_BANNED: "Ein Admin hat dich auf diesem Server gesperrt.",
	Net.REJECT_EXPIRED: "Verbindung wieder da, aber dein Platz war nicht mehr reserviert. Du kannst neu beitreten.",
	Net.REJECT_ROUND_OVER: "Verbindung wieder da, aber deine Runde ist inzwischen vorbei. Du kannst neu beitreten.",
}

const DEV_CLOUD := 2
const DEV_ROCKET := 3
const DEV_BOMB := 7
const DEV_FLARE := 12
const DEV_SHELL := 13
const DEV_MORTAR := 15
const SHOT_MORTAR := 5
## So nah an der Mündung taucht eine gerade abgefeuerte Schiffsgranate auf; weiter weg fliegt sie schon.
const SHELL_NEAR := 10.0
## Liegende Hauptwaffe eines Gefallenen: DEV_WEAPON + Klasse der Waffe (DEV_WEAPON in server/src/sim/gear.rs)
const DEV_WEAPON := 8

var host := "127.0.0.1"
var port := 47800
## Adresse, wie sie eingegeben wurde
var address := ""
const Seal := preload("res://scripts/seal.gd")
const Settings = preload("res://scripts/settings.gd")
const Bindings := preload("res://scripts/bindings.gd")
const ServerPrivacy := preload("res://scripts/server_privacy.gd")
## Siegel des Serverpassworts, null ohne Passwort
var join_seal: Seal
## Meldet gleich nach dem Beitritt als Admin an und weist jeden Adminbefehl nach.
var admin_seal: Seal
## Unter dieser Adresse werden Siegel gemerkt; leer: gar nicht, etwa als Host.
var seal_address := ""
## Der Server hat das Passwort abgelehnt oder verlangt eins.
var password_needed := false
## Der Spieler muss erst die Datenschutzerklärung des Servers lesen.
var privacy_needed := false
## Datenschutzerklärung des Servers, leer ohne
var privacy_text := ""
## Testläufe treten ohne Rückfrage bei.
var skip_privacy := false
## Selbst gehostet: Der Server bietet die Verwaltung dann nur uns an, ohne sie in WELCOME zu nennen.
var is_host := false
## Der Server lässt sich im Spiel verwalten: Er hat ein Adminpasswort, oder es ist der eigene.
var admin_available := false
## Letzter ADMIN_STATE des Servers
var admin := {}
var player_name := "Rekrut"
var wanted_class := 0
## Per F-Taste gewünschter Platz im Fahrzeug (ab 1) und wie lange er noch gesendet wird.
var _seat_wish := 0
var _seat_wish_t := 0.0
## Auf der Übersichtskarte (M) angeklickte Klasse; sie gilt erst mit dem Knopf „Wiedereinstieg“.
var picked_class := 0
var autopilot: Autopilot = null
## Nur für den Eingabetest: ohne Fenster lässt sich die Maus nicht fangen.
var force_captured := false
## Baumfenster, deren Stand auf dieser Map schon einmal ankam.
var _tree_windows := {}

## Größter Steig- und Sinkwinkel wie im Server; so weit eilt die Maus dem Flugzeug höchstens voraus.
const PLANE_PITCH := 1.2
const PLANE_LEAD := 1.2
## Fester Kameraplatz hinter und über dem Flugzeug und Neigung gegen den Rumpf.
const PLANE_CAM := Vector3(0, 5.5, 14.0)
## Der Hubschrauber hängt so weit unter der Blicklinie, dass sein Rumpf nie vor dem Fadenkreuz liegt; ganz herangeholt etwas weniger.
const HELI_BELOW := Vector2(5.8, 7.5)
## So weit schießt das Bord-MG.
const HELI_RANGE := 200.0
const PLANE_TILT := -0.22
var _plane_look := Vector2.INF
var sound := preload("res://scripts/sound.gd").new()
const Replay := preload("res://scripts/replay.gd")
var net := Net.new()
## Wiedergabe eines Fehlerberichts statt einer Verbindung
var replay: Replay = null
var level: LevelData
var view: LevelView
const Pings := preload("res://scripts/pings.gd")
var pings := Pings.new()
## Art und Ort der zuletzt gesetzten Marke
var ping_kind := 0
var ping_at := Vector3.ZERO
## Gefallene Mitspieler, die dem Sanitäter schon gemeldet sind
var _called := {}
const Barrels := preload("res://scripts/barrels.gd")
const Warmup := preload("res://scripts/warmup.gd")
var minimap := preload("res://scripts/minimap.gd").new()
const Naval := preload("res://scripts/naval.gd")
## Zielkarte des Kapitäns
var naval := Naval.new()
var camera: Camera3D
## Entfernung, in der das Fadenkreuz eines Fahrzeugs auf der Schusslinie liegt.
const AIM_RANGE := 60.0
var aim_range := AIM_RANGE
## Einschlag des Hubschraubers: zuletzt berechnete und weich gezeigte Entfernung, Zeit bis zur nächsten Rechnung
var _impact := AIM_RANGE
var _impact_shown := AIM_RANGE
var _impact_t := 0.0
var zoom := 1.0  # gewählter Kameraabstand im Fahrzeug
var _zoomed := 1.0  # läuft weich hinterher
var optic := 0  # gewählte Stufe aus OPTIC_POWERS
var _magnified := 1.0  # läuft weich hinterher
var inside := false  # V: im Fahrzeug aus den eigenen Augen sehen
var hud: Hud
var gun: Node3D

var connected := false
var session := 0
var my_id := 0
var _nonce := 0
var _hello_t := 0.0
## Sekunden seit dem letzten Lebenszeichen des Servers
var _silence := 0.0
## Ab so viel Stille gilt die Verbindung als unterbrochen, und der Client bittet um seine alte Sitzung.
const OUTAGE_SECS := 3.0
## So lange reserviert der Server den Platz (RESERVED in server/src/server.rs), nachdem er 5 s nichts gehört hat.
const RESUME_SECS := 60.0
const GIVE_UP_SECS := 5.0 + RESUME_SECS
var _resume_t := 0.0
var _resume_tries := 0
var _warmup: Warmup
## Angekommene Stücke der Datenschutzerklärung und ihre Gesamtgröße, -1 bis zur ersten Antwort
var _privacy := {}
var _privacy_size := -1
var _privacy_done := false
## Adminbefehle [Nummer, Aktion, Daten]; der vorderste wird wiederholt, bis der Server ihn bestätigt.
## Vom Server: vor dem Beitritt für das Serverpasswort, danach für die Adminbefehle dieser Sitzung
var _challenge := PackedByteArray()
## Der Nachweis zur jetzigen Challenge ging schon hinaus.
var _proven := false
var _admin_queue: Array = []
var _admin_number := 0
var _admin_t := 0.0

var snapshots: Array[Dictionary] = []
var highlights := preload("res://scripts/highlights.gd").new()
var latest: Dictionary = {}
var me: Dictionary = {}
## Alle Menschen beider Seiten; lange Listen kommen in mehreren Teilen.
var roster: Dictionary = {}
var _roster_parts := {}
## Eigenes Team: 0 = Team 1, 1 = Team 2
var team := 0
## Gewünschtes Team: 1 oder 2, 0 = noch nicht gewählt.
var wanted_team := 0
## Letzter Stand beider Teams, solange noch keins gewählt ist.
var lobby := {}
## Die Teamwahl liegt über der Karte.
var picking_team := false
## Testläufe steigen beim ersten Mal ohne Karte ein, am Platz nach Wahl des Servers.
var quick_start := false
var render_tick := 0.0

var yaw := 0.0
var pitch := 0.0
var scoped := false
const Kit := preload("res://scripts/kit.gd")
const Casings := preload("res://scripts/casings.gd")
const LoadoutMenu := preload("res://scripts/loadout_menu.gd")
## Anbauteile für Testläufe (--kit), sonst gilt das gewählte Loadout.
var forced_kit := -1
## So lange bittet das Spiel um den Wiedereinstieg mit neuem Loadout.
var _kit_now_until := 0
## Gewählter Slot: 0 Hauptwaffe, 1 Pistole, ab 2 Ausrüstung.
var slot := 0
var _was_alive := false
## Gewählter Einstiegspunkt: 1 Basis, k + 2 erobertes Ziel k, 0 noch keiner.
var spawn_choice := 0
## Kennungen der Einstiegspunkte, zugleich ihre Zifferntasten: 1 ist die Basis, danach siehe first_goal().
const SECOND_BASE := 2
## Fortschritt beim Halten der Leertaste, um den Ausfall zu bestätigen.
var confirm_hold := 0.0
const CONFIRM_SECS := 0.5
var _map_open := false
## Übersichtskarte während des Spiels (Taste M); Laufen geht weiter, Zielen und Schießen nicht.
var overview := false
## Schadenszahlen: Ort, Wert, Alter, seitlicher Versatz.
var damage_numbers: Array[Dictionary] = []
var kill_t := 0.0
var ads_blend := 0.0
## Schwanken des Zielfernrohrs beim Laufen (x zur Seite, y hoch); zählt auch für den Schuss.
const SWAY := Vector2(0.007, 0.0045)
var sway := Vector2.ZERO
## Rückstoß als Winkel (seitlich, hoch), je Schuss für die vier Hauptwaffen und die Pistole.
## Er verreißt wirklich den Schuss; gegenhalten mit der Maus baut ihn ab.
const KICK := [Vector2(0.0035, 0.0075), Vector2(0.008, 0.04), Vector2(0.003, 0.0038), Vector2(0.0015, 0.0035), Vector2(0.004, 0.013)]
const KICK_CALM := 7.0
var kick := Vector2.ZERO
var _sway_t := 0.0
var _sway_blend := 0.0
var _aiming := false
var _jump_requested := false
var _feet := 0.0
var _prev_feet := 0.0
## Gleicht Treppenstufen in der Kamera aus.
var _step_offset := 0.0
var _vy := 0.0
var _eye := EYE
## Abstand und anfängliche Neigung der Kamera um die eigene gefallene Figur, `_orbit` läuft beim Herausfahren von 0 bis 1.
const FALLEN_CAM := 5.0
const FALLEN_PITCH := -0.35
var _orbit := 0.0
const JUMP := 1
const CROUCH := 2
## Am Steuer eines Flugzeugs: Der Server hält die Schräglage, bis die Maus sie ändert.
const BANK := 8
const PRONE := 4
const PRONE_PACE := 0.25
const PRONE_MIN := -0.15
## C legt hin und lässt wieder aufstehen.
var _prone := false
## Sinkgeschwindigkeit am Fallschirm (wie im Server).
const CHUTE_SINK := 6.0
## Erst so tief über Boden oder Wasser öffnet sich der Schirm, vorher fällt man frei (`glide` in server/src/sim/mod.rs):
## bremsen am Schirm, Falltempo und Lenktempo im freien Fall
const CHUTE_OPEN := 24.0
const CHUTE_BRAKE := 60.0
const DIVE_MAX := 38.0
const DIVE_PACE := 2.4
## Im Flugzeug lenkt die Maus nur grob vor und ist deshalb träger.
const PLANE_MOUSE := 0.45
var _chute := false
## Schirm in diesem Sprung von Hand geöffnet, mit der Taste zum Ein- und Aussteigen
var _canopy := false
var _last_use := -1
## Offene Fallschirme je Figur
var _chutes := {}
var _swim_arms: Array[Node3D] = []
var _swim_class := -1
var _stroke := 0.0
var _fire_held := false
## So lange (s) wächst die Wurfweite einer Granate beim Halten. Gegenstück: THROW_SECS in server/src/sim/gear.rs
const THROW_SECS := 1.0
## Sekunden, die schon ausgeholt wird; -1 = gar nicht. Nur für die Anzeige, der Server rechnet selbst.
var throw_t := -1.0
## Tempo des eigenen Flugzeugs in m/s, für die Anzeigen im Cockpit
var air_speed := 0.0
var _throw_shot := 0
var _aim_held := false
var _counters := {"shot": 0, "use": 0, "ability": 0, "reload": 0, "restart": 0, "confirm": 0, "flare": 0, "ping": 0}
## Eigene Taschenlampe, nur in der Nacht
var lamp := false
var _lights: Node3D
var _seq := 0
var _history: Array = []
var _pending: Array = []
var _pred := Vector2.ZERO
var _prev_pred := Vector2.ZERO
var _smooth := Vector2.ZERO
var _was_predicting := false
var _was_vehicle := 255
var _was_at_door := false
## Kurs des Transportflugzeugs im letzten Bild: Wer mitfliegt, dreht sich mit ihm.
var _ride_yaw := 0.0

var _soldiers := {}
var _vehicles := {}
var _vehicle_smoke := {}
## Wrack je Panzer, solange der Server es meldet (Snapshot-Bit „Wrack“).
var _wreck_of := {}
## Ausgebrannte Panzerwracks: {node, turret, t, puff}. Nur Kulisse, ohne Kollision.
var _wrecks: Array[Dictionary] = []
const WRECK_TIME := 10.0
## Letzte Fahrt (m/s) und Drehung (rad/s) jedes Kreuzers, für das Mitfahren an Deck.
var _ship_motion := {}
## Neueste Lage jedes Kreuzers: [Mitte (x, z), Drehung, schwimmt].
var _ship_base := {}
var _devices := {}
var _effects: Array[Dictionary] = []
## Zählt erzeugte Wolken; nur für den Ausrüstungstest.
var _effects_seen := 0
var _seen_events := {}
var _recoil := 0.0
var _steam_t := -1.0
## Hülsen, die erst beim Durchladen fliegen: Schuss, eigener?, Ort des Schützen dabei, Restzeit
var _ejecting: Array[Dictionary] = []
var motion := preload("res://scripts/gun_motion.gd").new()
var casings := preload("res://scripts/casings.gd").new()
var _tracer_mesh: BoxMesh

# Anzeigezustand für das HUD
var feed: Array[Dictionary] = []
## Eigene Erfolge für die Anzeige: {icon, text, at}
var notices: Array[Dictionary] = []
var banner := ""
var banner_t := 0.0
var banner_color := Color.WHITE
var hit_t := 0.0
var damage_t := 0.0
var damage_from := Vector3.ZERO
var stats := {"corrections": 0, "max_error": 0.0, "snapshots": 0, "shots_seen": 0, "hits": 0, "kills": 0, "heals": 0, "deaths": 0, "captures": 0, "repairs": 0}


func _ready() -> void:
	add_child(sound)
	_lights = preload("res://scripts/night_lights.gd").new()
	add_child(_lights)
	camera = Camera3D.new()
	camera.fov = Settings.fov
	camera.near = 0.04
	camera.far = 1100.0
	camera.position = Vector3(0, 30, 130)
	camera.rotation.x = -0.25
	add_child(camera)
	add_child(casings)
	camera.current = true
	gun = Models.pivot(camera, Vector3(0.2, -0.17, -0.42))
	gun.visible = false
	add_child(minimap)
	hud = Hud.new()
	hud.game = self
	add_child(hud)
	_nonce = randi()
	if replay != null:
		net = replay
		_privacy_done = true  # kein Server, der antworten könnte
	if not net.open(host, port):
		_leave.call_deferred("Adresse %s ist nicht erreichbar" % host)


## Der Server bestimmt Map und Richtung; der Client erkennt die Map am Hash.
func _load_level(wanted: int, from_back: bool, at_night: bool, weather: int) -> bool:
	var loaded := LevelData.load_by_hash(wanted, from_back, at_night, team, weather as LevelData.Weather)
	if loaded == null:
		return false
	level = loaded
	if view != null:
		remove_child(view)
		view.queue_free()
	view = LevelView.new()
	add_child(view)
	view.building.connect(_stay_connected)
	view.build(level)
	hud.Graphics.tune()
	if _map_open:
		view.show_from_above(true)
		view.clouds.visible = false
	view.set_goals(0, 0)
	minimap.show_level(level, view)
	_warm_up()
	return true


var _stayed := 0


## Leeres Lebenszeichen, höchstens alle halbe Sekunde: Der Server trennt nach 5 Sekunden Stille.
func _stay_connected() -> void:
	if replay == null and Time.get_ticks_msec() - _stayed > 500:
		_stayed = Time.get_ticks_msec()
		net.send_input(session, [])


## Verteilt das Übersetzen der Shader auf mehrere Bilder, damit die Verbindung dabei nicht abreißt.
func _warm_up() -> void:
	if _warmup != null:  # Mapwechsel, bevor die letzte Map fertig war
		_warmup.stop()
	minimap.hold(true)  # Ihr Bild bräuchte sonst alle Shader auf einmal.
	_warmup = Warmup.new()
	add_child(_warmup)
	_warmup.finished.connect(func() -> void:
		_warmup = null
		minimap.hold(false))
	_warmup.begin(self, camera)


## Nächste Map der Reihenfolge: alles verwerfen, was sich auf die alte bezieht.
func _change_level(s: Dictionary) -> bool:
	if not _load_level(s.level_hash, s.reversed, s.night, s.weather):
		return false
	for node: Node3D in _vehicles.values():
		node.queue_free()
	_vehicles.clear()
	_vehicle_smoke.clear()
	_tree_windows.clear()
	_clear_wrecks()
	for chute: Node3D in _chutes.values():  # Farbe der alten Map
		chute.queue_free()
	_chutes.clear()
	for fx in _effects:
		fx.node.queue_free()
	_effects.clear()
	casings.clear()
	_ejecting.clear()
	damage_numbers.clear()
	snapshots.clear()
	_pending.clear()
	_was_vehicle = 255
	_plane_look = Vector2.INF
	spawn_choice = 0
	return true


func _leave(reason: String) -> void:
	if connected:
		net.send_bye(session)
		connected = false
	net.close()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	left.emit(reason)


func disconnect_now() -> void:
	_leave("")


func _exit_tree() -> void:
	if connected:
		net.send_bye(session)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and connected:
		net.send_bye(session)


func playing() -> bool:
	return not latest.is_empty() and latest.phase == 0


## Map und Startseite der nächsten Runde; auf derselben Map als Seitenwechsel.
func next_round_text() -> String:
	var id: String = LevelData.TITLES.keys()[clampi(latest.next_map, 0, LevelData.TITLES.size() - 1)]
	var text := "%s · %s" % [LevelData.TITLES[id], LevelData.side_title(id, latest.next_reversed != (team == 1))]
	if latest.next_night:
		text += " · bei Nacht"
	if latest.next_weather != LevelData.Weather.CLEAR:
		text += ["", " · Nebel", " · Regen", " · zufälliges Wetter"][latest.next_weather]
	if id == level.id and latest.next_reversed != level.reversed:
		return "Seitenwechsel – " + text
	return text


## Gehört das Ziel uns?
func goal_done(i: int) -> bool:
	return (latest.done & (1 << i)) != 0


## Wem ein Ziel gerade gehört: 1 uns (blau), -1 dem Gegner (rot), 0 keinem.
func goal_owner(i: int) -> int:
	return 1 if goal_done(i) else -1 if latest.theirs & (1 << i) else 0


## Anstrich eines Fahrzeugs: Flugzeuge mit Zielbindung zeigen den Besitzer ihres Stützpunkts.
func vehicle_livery(id: int) -> String:
	if id >= level.vehicle_homes.size():
		return "ally"
	var home: Dictionary = level.vehicle_homes[id]
	var bound: int = home.holder if home.holder >= 0 else home.needs
	if bound >= 0:
		return ["enemy", "neutral", "ally"][goal_owner(bound) + 1]
	if home.foe:
		return "enemy"
	return "ally"


## Anstrich eines Flugzeugs: mit Pilot die Farbe seiner Seite, auch wenn der Stützpunkt inzwischen fällt. Leer in der
## Luft oder als Wrack bleibt es, wie es war; nur am Boden abgestellte zeigen den Besitzer.
func plane_livery(id: int, v: Dictionary, painted: String) -> String:
	if v.driver != 0:
		if me.get("in_vehicle", false) and me.vehicle == id:
			return "ally"
		if latest.entities.has(v.driver):
			return "enemy" if enemy_vehicle(v) else "ally"
		return painted if painted != "" else vehicle_livery(id)
	var parked: bool = v.alive and v.pos.y < maxf(level.height(v.pos.x, v.pos.z), 0.0) + 0.4  # wie `airborne` im Server
	return vehicle_livery(id) if parked or painted == "" else painted


## Wird um das Ziel gerade gekämpft? Beide Seiten können es einnehmen; frühere Abschnitte sind entschieden,
## spätere noch gesperrt.
func goal_open(i: int) -> bool:
	return latest.phase == 0 and level.section_of(i) == int(latest.section)


func goal_contested(i: int) -> bool:
	return (latest.contested & (1 << i)) != 0


func limited_supply() -> bool:
	return latest.tickets < Net.UNLIMITED


## Den angreifenden Bots ist der Nachschub ausgegangen: Wer noch steht, stürmt.
func last_wave() -> bool:
	return playing() and latest.bot_tickets == 0


## Im tiefen Wasser: keine Waffen, kein Ducken und Springen.
func swimming() -> bool:
	return alive() and not me.in_vehicle and level.swims(_pred.x, _pred.y, _feet)


## Abgesprungen und noch nicht gelandet, ob im freien Fall oder am Schirm.
func gliding() -> bool:
	return alive() and not me.in_vehicle and _chute


## Höhe eines Springers über dem, worauf er landen würde
func drop_height(at: Vector3) -> float:
	return at.y - maxf(level.floor_at(at.x, at.z, at.y), level.water(at.x, at.z))


## Fällt frei, weil der Schirm weder von Hand noch von selbst offen ist.
func diving() -> bool:
	return gliding() and not _canopy and drop_height(predicted_position()) > CHUTE_OPEN


## Nimmt der Gegner dieses Ziel von uns gerade ein?
func goal_attacked(i: int) -> bool:
	return goal_open(i) and goal_done(i) and goal_contested(i)


func alive() -> bool:
	return not me.is_empty() and me.alive


## Liegt am Boden und kann noch wiederbelebt werden.
func down() -> bool:
	return playing() and not me.alive and (me.down > 0.0 or latest.tickets == 0)


## Wartet auf den Wiedereinstieg und sieht die Karte.
func deploying() -> bool:
	return connected and playing() and not me.alive and not down()


## Wählbare Einstiegspunkte als {id, name, pos}; Gegenstück zu rally_groups auf dem Server.
## Die vordersten stehen hinten.
func spawn_points() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var base := level.base_center()
	var two := not level.second_base_spots.is_empty()
	if two:
		var other := level.second_base_center()
		var plane := transport_plane()  # dieser Startplatz fliegt
		out.append({"id": SECOND_BASE, "name": level.second_base_name, "pos": Vector3(other.x, level.height(other.x, other.y), other.y) if plane.is_empty() else plane.pos})
	out.append({"id": 1, "name": level.start_side() if two else "Basis", "pos": Vector3(base.x, level.height(base.x, base.y), base.y)})
	for i in level.objectives.size():
		if not goal_done(i) or goal_contested(i):
			continue
		var o: Dictionary = level.objectives[i]
		out.append({"id": i + first_goal(), "name": "%s %s" % [level.labels[i], o.name], "pos": Vector3(o.x, level.goal_height(o), o.z)})
	return out


## Kennung des ersten Ziels: gleich hinter der letzten Basis.
func first_goal() -> int:
	return 2 if level.second_base_spots.is_empty() else SECOND_BASE + 1



func choose_spawn(id: int) -> void:
	for p in spawn_points():
		if p.id == id:
			spawn_choice = id


## Stand des Transportflugzeugs, leer auf Maps ohne eins.
func transport_plane() -> Dictionary:
	for v: Dictionary in latest.get("vehicles", {}).values():
		if v.type == TRANSPORT:
			return v
	return {}


func my_vehicle() -> Dictionary:
	if me.is_empty() or not me.in_vehicle or latest.is_empty():
		return {}
	return latest.vehicles.get(me.vehicle, {})


# ---------------------------------------------------------------- Netzwerk

func _process(delta: float) -> void:
	if replay != null:
		replay.advance(delta)
		_silence = 0.0
	_receive(delta)
	if not connected:
		return
	if latest.is_empty():
		if replay == null:
			_open_map(true)
			_map_camera()
		return
	_advance_clock(delta)
	_update_deploy(delta)
	var scene := highlights.index
	var filmed := replay == null and highlights.advance(delta, self)
	if scene != highlights.index:
		_clear_wrecks()  # Jede Szene und danach die Runde haben ihre eigenen.
	if filmed:
		_show_highlight(delta)
	else:
		_update_vehicles(delta)
		if naval.mortar:
			naval.update_mortar(level, predicted_position(), yaw, pitch, delta, latest.devices.values().any(func(d: Dictionary) -> bool: return d.type == DEV_MORTAR))
		_update_soldiers(delta)
		_update_devices(delta)
		_update_camera(delta)
		_update_lights()
	if replay != null and not _map_open:
		replay.aim(camera)
	if not highlights.showing():
		sound.update_player(self)
	sound.update_loops(delta)
	_update_effects(delta)
	banner_t -= delta
	hit_t -= delta
	damage_t -= delta
	kill_t -= delta
	for i in range(damage_numbers.size() - 1, -1, -1):
		damage_numbers[i].t += delta
		if damage_numbers[i].t > 0.9:
			damage_numbers.remove_at(i)
	while not feed.is_empty() and Time.get_ticks_msec() - int(feed[0].at) > 6000:
		feed.pop_front()
	while not notices.is_empty() and Time.get_ticks_msec() - int(notices[0].at) > 2500:
		notices.pop_front()


## Zeigt eine Szene vom Rundenende: Nur für die Darstellung gilt so lange ihr Zustand statt des laufenden.
func _show_highlight(delta: float) -> void:
	var live := [latest, me, snapshots, render_tick, my_id]
	snapshots = highlights.window
	render_tick = highlights.tick
	my_id = -1
	me = me.duplicate()
	me.alive = false
	me.in_vehicle = false
	while true:
		var s := highlights.due()
		if s.is_empty():
			break
		_complete_snapshot(s)
		snapshots.append(s)
		while snapshots.size() > 30:
			snapshots.pop_front()
	if not snapshots.is_empty():
		latest = _bracket()[0]
		gun.visible = false
		_update_swim_arms(delta)
		_update_vehicles(delta)
		_update_soldiers(delta)
		_update_devices(delta)
		for e: Dictionary in highlights.due_events():
			_on_event(e)
		highlights.aim(camera, self)
		_update_lights()
	latest = live[0]
	me = live[1]
	snapshots = live[2]
	render_tick = live[3]
	my_id = live[4]


func _receive(delta: float) -> void:
	_silence += delta
	if not connected:
		_hello_t -= delta
		var sealing := join_seal != null and join_seal.key().is_empty()
		if sealing:
			_silence = 0.0
		elif join_seal != null and not _challenge.is_empty() and not _proven:
			_proven = true
			_hello_t = 0.0
		if _hello_t <= 0.0:
			_hello_t = 0.5
			if _privacy_done:
				net.send_hello(_nonce, player_name, join_seal, _challenge)
			else:
				_ask_privacy()
		if _silence > 6.0:
			_leave("Keine Antwort von %s:%d – läuft der Server, stimmt die IP, blockt die Firewall?" % [host, port])
			return
	for msg: Dictionary in net.receive():
		match msg.kind:
			Net.WELCOME:
				if msg.nonce == _nonce and connected and msg.session == session:
					_silence = 0.0
				if msg.nonce == _nonce and not connected:
					if LevelData.code_changed():
						net.send_bye(msg.session)
						_leave("Das Spiel wurde aktualisiert – bitte ganz schließen und neu starten.")
						return
					session = msg.session
					if not _load_level(msg.level_hash, (msg.how & 1) != 0, (msg.how & 2) != 0, (msg.how >> 2) & 3):
						# Abmelden, damit der Platz auf dem Server sofort frei wird.
						net.send_bye(msg.session)
						_leave("Die Map des Servers fehlt hier – Client und Server aus demselben Stand bauen.")
						return
					connected = true
					_silence = 0.0
					if join_seal != null and not _challenge.is_empty():
						join_seal.settle(seal_address)
					_challenge = msg.challenge
					admin_available = msg.admin_available or is_host
					if admin_available and admin_seal != null:
						admin_command(Net.ADMIN_LOGIN, admin_seal.id)
			Net.LOBBY:
				if connected and latest.is_empty():
					_silence = 0.0
					if (msg.level_hash != level.hash_value or msg.reversed != level.reversed or msg.night != level.night or msg.weather != level.weather) and not _load_level(msg.level_hash, msg.reversed, msg.night, msg.weather):
						_leave("Die nächste Map des Servers fehlt hier – Client und Server aus demselben Stand bauen.")
						return
					lobby = msg
			Net.PRIVACY:
				if msg.nonce == _nonce and not connected and not _privacy_done:
					_take_privacy(msg)
					if privacy_needed:
						_leave("")
						return
			Net.CHALLENGE:
				if msg.nonce == _nonce and not connected:
					if join_seal == null:
						password_needed = true
						_leave(REJECTIONS[Net.REJECT_PASSWORD])
						return
					if msg.challenge != _challenge:
						_challenge = msg.challenge
						_proven = false
			Net.REJECT:
				if msg.nonce == _nonce:
					password_needed = msg.reason == Net.REJECT_PASSWORD
					# Der Server führt diese Sitzung nicht mehr, Abmelden erübrigt sich.
					connected = false
					_leave(REJECTIONS.get(msg.reason, "Protokollversion passt nicht zum Server."))
					return
			Net.ADMIN_STATE:
				admin = msg
				if not _admin_queue.is_empty() and msg.ack == _admin_queue[0][0]:
					_admin_t = 0.0
					var action: int = _admin_queue.pop_front()[1]
					if action == Net.ADMIN_LOGIN and msg.result == Net.ADMIN_OK:
						admin_seal.settle(seal_address)
					admin_answered.emit(action, msg.result)
			Net.REPORT_ACK:
				hud.report.answer(msg)
			Net.ROSTER:
				_take_roster(msg)
			Net.SNAPSHOT:
				if connected:
					_on_snapshot(msg)
					# Beim Mapwechsel kann die Verbindung enden.
					if not connected:
						return
	_admin_t -= delta
	if connected and not _admin_queue.is_empty() and _admin_t <= 0.0 and not admin_seal.key().is_empty():
		_admin_t = 0.3
		net.send_admin.callv([session, _nonce, _challenge, admin_seal.key()] + _admin_queue[0])
	if interrupted():
		# Den eigenen Server gibt es nach einem Absturz nicht mehr, da lohnt das Warten nicht.
		if _silence > (5.0 if is_host else GIVE_UP_SECS):
			_leave("Verbindung zum Server verloren.")
			return
		_ask_resume(delta)
	else:
		_resume_t = 0.0
		_resume_tries = 0


## Kommt gerade nichts mehr vom Server? Der Client versucht dann, seine Sitzung fortzusetzen.
func interrupted() -> bool:
	return connected and replay == null and _silence > OUTAGE_SECS


## Sekunden, die der Platz noch reserviert ist.
func resume_left() -> int:
	return ceili(maxf(0.0, GIVE_UP_SECS - _silence))


func _ask_resume(delta: float) -> void:
	_resume_t -= delta
	if _resume_t > 0.0:
		return
	_resume_t = 0.5
	# Nach einem Netzwechsel hängt der alte Socket an einer Adresse, die es nicht mehr gibt.
	if _resume_tries % 2 == 0:
		net.close()
		net.open(host, port)
	_resume_tries += 1
	net.send_resume(_nonce, session)


func _take_roster(msg: Dictionary) -> void:
	_roster_parts[msg.part] = msg.players
	roster = {}
	for part: int in _roster_parts.keys():
		if part < msg.parts:
			roster.merge(_roster_parts[part], true)
		else:
			_roster_parts.erase(part)


## Menschen der eigenen Seite.
func mates() -> Dictionary:
	var out := {}
	for id: int in roster:
		if roster[id].team == team:
			out[id] = roster[id]
	return out


## Menschen der anderen Seite.
func rivals() -> Dictionary:
	var out := roster.duplicate()
	for id: int in mates():
		out.erase(id)
	return out


## Team einer Figur nach Liste oder Nummer; -1, wenn unbekannt.
func team_of(id: int) -> int:
	if roster.has(id):
		return roster[id].team
	return 0 if id >= Net.FIRST_ALLY_ID else 1 if id >= Net.FIRST_BOT_ID else -1


## Lässt sich dieser Verbündete noch wiederbeleben? Ohne Nachschub gilt das für Menschen bis zum Schluss.
func revivable(e: Dictionary) -> bool:
	return not e.foe and not e.alive and (e.down or not e.bot and latest.tickets == 0)


## Fragt nach allen fehlenden Stücken. Erst danach geht der Name an den Server.
func _ask_privacy() -> void:
	for i in maxi(1, ceili(_privacy_size / float(Net.PRIVACY_CHUNK))):
		if not _privacy.has(i):
			net.ask_privacy(_nonce, i)


func _take_privacy(msg: Dictionary) -> void:
	if _privacy_size < 0:
		_privacy_size = msg.total
		_hello_t = 0.0  # die übrigen Stücke gleich holen
	if msg.total != _privacy_size or _privacy.has(msg.index) or msg.index * Net.PRIVACY_CHUNK > _privacy_size:
		return
	_privacy[msg.index] = msg.chunk
	_silence = 0.0
	var all := PackedByteArray()
	for i in ceili(_privacy_size / float(Net.PRIVACY_CHUNK)):
		if not _privacy.has(i):
			return
		all.append_array(_privacy[i])
	privacy_text = all.get_string_from_utf8()
	_privacy_done = true
	_hello_t = 0.0
	privacy_needed = not privacy_text.is_empty() and not skip_privacy and not ServerPrivacy.known(privacy_text)


func admin_login(password: String, keep: bool) -> void:
	admin_seal = Seal.create(password, Seal.ADMIN, keep)
	admin_command(Net.ADMIN_LOGIN, admin_seal.id)


## Solange eine Anmeldung läuft, würde eine zweite deren Siegel ersetzen.
func admin_login_pending() -> bool:
	return _admin_queue.any(func(entry: Array) -> bool: return entry[1] == Net.ADMIN_LOGIN)


func admin_command(action: int, args := PackedByteArray()) -> void:
	# Ohne Anmeldung gibt es nichts, womit sich ein Befehl nachweisen ließe.
	if admin_seal == null:
		return
	_admin_number += 1
	_admin_queue.append([_admin_number, action, args])


func _on_snapshot(s: Dictionary) -> void:
	if not latest.is_empty() and s.tick <= latest.tick:
		return
	var new_round: bool = not latest.is_empty() and latest.round != s.round
	var first := latest.is_empty()
	_silence = 0.0
	stats.snapshots += 1
	my_id = s.id
	# Mit dem Team dreht sich die Sicht auf die ganze Map.
	var new_team: bool = s.team != team
	team = s.team
	if (new_team or s.level_hash != level.hash_value or s.reversed != level.reversed or s.night != level.night or s.weather != level.weather) and not _change_level(s):
		_leave("Die nächste Map des Servers fehlt hier – Client und Server aus demselben Stand bauen.")
		return
	_complete_snapshot(s)
	if new_round:
		_rebuild()
	_update_trees(s, first)
	var last_stand: bool = not first and not new_round and not new_team and latest.bot_tickets > 0 and s.bot_tickets == 0
	latest = s
	me = s.me
	snapshots.append(s)
	while snapshots.size() > 30:
		snapshots.pop_front()
	var open := 0
	var neutral := 0
	for i in level.objectives.size():
		open |= int(goal_open(i)) << i
		neutral |= int(goal_owner(i) == 0) << i
	view.set_goals(s.done, open, neutral)
	view.set_lockers(s.done & ~int(s.contested))
	if first or new_round or new_team:
		render_tick = s.tick - INTERP_TICKS
		_smooth = Vector2.ZERO
		_was_predicting = false
		var mine: Dictionary = s.entities.get(my_id, {})
		if not mine.is_empty():
			yaw = mine.yaw
			pitch = 0.0
		if new_round:
			feed.clear()
		if new_round or new_team:
			if highlights.index >= 0:
				_clear_wrecks()
			highlights.reset()
		show_banner("Team %d · %s · %s – %s" % [team + 1, level.title(), LevelData.MODE_TITLES[level.mode], order_text()])
	elif last_stand and s.phase == 0:
		show_banner("Gegnerischer Nachschub erschöpft – letzte Welle!")
	# Wiedereinstieg und Einsteigen beginnen mit der Hauptwaffe.
	# Kurz nach dem Einstieg wechselt der Server die Klasse ohne Umweg; die neue hat vielleicht weniger Ausrüstung.
	if (me.alive and not _was_alive) or (me.in_vehicle and slot > 1) or slot >= slot_count():
		slot = 0
	if me.alive and not _was_alive and replay == null:
		net.recorder.mark_life()
	if me.alive and not _was_alive and s.entities.has(my_id):
		yaw = s.entities[my_id].yaw
		pitch = 0.0
	_was_alive = me.alive
	pings.note(self)
	_hear_calls()
	quick_start = quick_start and not me.alive
	_reconcile()
	for e: Dictionary in s.events:
		if not _seen_events.has(e.id):
			_seen_events[e.id] = s.tick
			_on_event(e)
			if replay == null:
				highlights.note(e, self)
	if s.has("raw"):
		highlights.watch(s.raw, self)
		s.erase("raw")
	if _seen_events.size() > 600:
		for id: int in _seen_events.keys():
			if s.tick - int(_seen_events[id]) > 90:
				_seen_events.erase(id)


## Worum es im laufenden Abschnitt geht.
func order_text() -> String:
	match level.mode:
		LevelData.Mode.ATTACK:
			return "%s einnehmen" % level.section_names(latest.section)
		LevelData.Mode.DEFEND:
			return "%s halten" % level.section_names(latest.section)
	return "mehr Ziele halten als der Gegner"


## Meldung, wenn ein Ziel ganz an eine Seite gefallen ist; der Abschnitt steht schon auf dem neuen Stand.
func _capture_banner(i: int, ours: bool) -> void:
	var goal: String = level.objectives[i].name
	var closed := level.section_of(i) < int(latest.section)
	var text := ""
	match level.mode:
		LevelData.Mode.ATTACK when ours:
			text = "%s eingenommen" % goal
			if closed and latest.phase == 0:
				text = "%s eingenommen – jetzt %s" % [goal, order_text()]
		LevelData.Mode.DEFEND when not ours:
			text = "%s verloren – %s" % [goal, order_text() if closed and latest.phase == 0 else "holt es zurück!"]
		LevelData.Mode.BATTLE:
			var held := range(level.objectives.size()).filter(goal_done).size()
			text = "%s %s – ihr haltet %d von %d" % [goal, "eingenommen" if ours else "verloren", held, level.objectives.size()]
		_:
			text = ("%s zurückerobert" if ours else "Gegner hat %s zurückerobert") % goal
	show_banner(text, Color(1.0, 0.92, 0.6) if ours else Color(1.0, 0.45, 0.4))


## Unverändertes schickt der Server nur ab und zu: aus dem vorigen Stand ergänzen, Insassen auf ihre Plätze setzen.
## Umgefahrene Bäume fallen vom Panzer weg, gesprengte Wände zerspringen; wer später beitritt, sieht beides schon liegen.
## Der Server stellt zur neuen Runde alles wieder hin, ohne es einzeln zu melden.
func _rebuild() -> void:
	var walls := PackedInt32Array()
	view.clear_scars()
	for n in level.rebuild():
		if n < level.trees.size():
			view.raise_tree(n)
		else:
			walls.append(n - level.trees.size())
	view.drop_collapses()
	view.mend_glass()
	view.refresh_walls(walls)
	minimap.changed()


func _update_trees(s: Dictionary, first: bool) -> void:
	var known: bool = not first and _tree_windows.has(s.tree_window)
	_tree_windows[s.tree_window] = true
	var walls := PackedInt32Array()
	for n in level.set_fallen(s.tree_window, s.tree_mask):
		if n >= level.trees.size():
			walls.append(n - level.trees.size())
			continue
		if not level.trees[n].felled:
			view.raise_tree(n)
			continue
		var foot := view.tree_foot(n)
		var dir := Vector3.FORWARD.rotated(Vector3.UP, n * 2.4)
		var nearest := 9.0
		for v: Dictionary in s.vehicles.values():
			var away := Vector3(foot.x - v.pos.x, 0, foot.z - v.pos.z)
			if v.type == 1 and v.alive and away.length() < nearest and away.length() > 0.1:
				nearest = away.length()
				dir = away.normalized()
		view.fell_tree(n, dir, known)
		minimap.changed()
		if known:
			sound.tree_falls(foot + Vector3.UP)
			_burst(foot + Vector3(0, 1.0, 0), 1.4, "haze", 1.2)
	if walls.is_empty():
		return
	if known:
		view.hold_ruins(walls)
	view.refresh_walls(walls)
	minimap.changed()
	var heard := false
	for n in walls:
		var w := level.walls[n]
		if not known or not w.felled:
			continue
		var at: Vector3 = (w.min + w.max) / 2.0
		if w.frame and w.roof == n:
			_house_falls(n, at)
			continue
		if w.roof >= 0 and level.walls[w.roof].felled:
			view.drop_wall(n)
			continue
		if w.frame:
			continue
		view.scatter_wall(n)
		_burst(at, 1.5, "haze", 1.4)
		if not heard:
			sound.wall_breaks(at)
			heard = true


func _house_falls(roof: int, at: Vector3) -> void:
	var tip := view.drop_roof(roof)
	sound.house_falls(at)
	var crash := view.crash_time(roof)
	if tip != Vector3.ZERO:
		view.after(crash, func() -> void: sound.house_falls(at + tip))
	# Ein umgekippter Turm wirbelt auf ganzer Länge Staub auf, wenn er aufschlägt.
	for k in int(tip.length() / 2.5):
		var spot := at + tip * ((k + 1) * 2.5 / tip.length())
		spot.y = level.height(spot.x, spot.z) + 0.8
		view.after(crash * (0.75 + 0.25 * k * 2.5 / tip.length()), func() -> void: _burst(spot, randf_range(1.8, 3.0), "dust", randf_range(1.8, 2.8), 0.4))
	var size: Vector3 = level.walls[roof].max - level.walls[roof].min
	var wide := minf(size.x, size.z)
	# Erst quillt Staub aus den Wänden, dann steigt beim Aufschlag die Wolke auf und wälzt sich nach außen.
	for k in 26:
		var angle := k * TAU / 14.0 + randf_range(-0.2, 0.2)
		var edge := Vector3(cos(angle) * size.x, 0, sin(angle) * size.z) * (0.52 if k < 14 else randf_range(0.0, 0.4))
		var spot := at + edge
		spot.y = level.height(spot.x, spot.z) + (0.7 if k < 14 else 1.4)
		var out := edge.normalized() * randf_range(1.0, 2.2) if k < 14 else Vector3.ZERO
		var puff := func() -> void: _burst(spot, wide * randf_range(0.22, 0.34) + 0.7, "dust", randf_range(2.2, 3.6), randf_range(0.3, 0.9), out)
		view.after(0.05 + (k % 7) * 0.05 if k < 14 else crash + randf_range(-0.15, 0.35), puff)


func _complete_snapshot(s: Dictionary) -> void:
	if not snapshots.is_empty():
		var before: Dictionary = snapshots[-1]
		for id: int in before.vehicles:
			if not s.vehicles.has(id):
				s.vehicles[id] = before.vehicles[id]
		for id: int in before.devices:
			if not s.devices.has(id) and ((s.slots >> id) & 1) != 0:
				s.devices[id] = before.devices[id]
	var drivers := {}
	var crews := {}
	for id: int in s.entities:
		var e: Dictionary = s.entities[id]
		if not e.seated:
			continue
		crews[e.vehicle] = int(crews.get(e.vehicle, 0)) + 1
		if e.seat == 0:
			drivers[e.vehicle] = id
		if s.vehicles.has(e.vehicle):
			var v: Dictionary = s.vehicles[e.vehicle]
			e.pos = v.pos + _seat_offset(v, e.seat, e.yaw)
	for id: int in s.vehicles:
		var v: Dictionary = s.vehicles[id]
		var driver := int(drivers.get(id, 0))
		var crew := int(crews.get(id, 0))
		if v.driver != driver or v.crew != crew:
			# Ältere Snapshots teilen sich den Eintrag.
			v = v.duplicate()
			v.driver = driver
			v.crew = crew
			s.vehicles[id] = v


## Gegenstück zu Vehicle::seat_offset auf dem Server: Füße in Fahrzeugkoordinaten, vorn = -z.
const SEATS := {
	0: [Vector3(0, 0.4, 2.4), Vector3.ZERO, Vector3(-0.95, 0.65, -0.5), Vector3(0.95, 0.65, -0.5), Vector3(-0.95, 0.65, 0.4), Vector3(0.95, 0.65, 0.4), Vector3(-0.95, 0.65, 1.3), Vector3(0.95, 0.65, 1.3)],
	2: [Vector3(0, 0.67, -1.24), Vector3(-0.84, 0.62, -0.45), Vector3(0.84, 0.62, -0.45)],
	3: [Vector3(0, 1.44, 0.72)],
	9: [Vector3.ZERO, Vector3.ZERO, Vector3(-0.95, 0.75, -1.2), Vector3(0.95, 0.75, -1.2), Vector3(-0.95, 0.75, 0.1), Vector3(0.95, 0.75, 0.1), Vector3(-0.95, 0.75, 1.4), Vector3(0.95, 0.75, 1.4)],
}
## Drehpunkt des Buggeschützes im Boot; der Schütze steht dahinter.
const BOAT_GUN := Vector3(0, 1.6, -1.8)
const BOAT_GUNNER_BACK := 0.75


## Bedient dieser Platz eine Flak des Kreuzers oder ein Türgeschütz des Transportflugzeugs?
static func deck_flak(kind: int, seat: int) -> bool:
	return kind == CRUISER and seat in [1, 2] or door_gun(kind, seat)


static func door_gun(kind: int, seat: int) -> bool:
	return kind == TRANSPORT and seat < TRANSPORT_CABIN


## Richtung der Bordflak gegenüber dem Rumpf, begrenzt auf ihre Seite. Beide Türen des Flugzeugs liegen links.
static func flak_turn(kind: int, seat: int, aim: float) -> float:
	var abeam := PI / 2.0 if seat == 1 or kind == TRANSPORT else -PI / 2.0
	var arc := TRANSPORT_ARC if kind == TRANSPORT else CRUISER_AA_ARC
	return abeam + clampf(angle_difference(abeam, aim), -arc, arc)


## `aim` ist die Blickrichtung gegenüber dem Fahrzeug.
static func seat_place(kind: int, seat: int, aim: float) -> Vector3:
	if deck_flak(kind, seat):
		var turn := flak_turn(kind, seat, aim)
		if kind == TRANSPORT:
			return TRANSPORT_DOORS[seat] + Vector3(sin(turn), 0, cos(turn)) * TRANSPORT_GUN_BACK
		return CRUISER_AA[seat - 1] + Vector3(sin(turn), 0, cos(turn)) * CRUISER_AA_BACK
	if kind == 0 and seat == 1:
		return Vector3(BOAT_GUN.x + sin(aim) * BOAT_GUNNER_BACK, 0.4, BOAT_GUN.z + cos(aim) * BOAT_GUNNER_BACK)
	var places: Array = SEATS.get(kind, [])
	return places[seat] if seat < places.size() else Vector3(0, 1.2, 0)


static func _seat_offset(v: Dictionary, seat: int, aim_yaw: float) -> Vector3:
	if v.type == CRUISER and deck_flak(v.type, seat):
		return seat_place(CRUISER, seat, aim_yaw - v.yaw).rotated(Vector3.UP, v.yaw)
	if v.type == CRUISER:
		return Vector3(0, 4.6, 1.98).rotated(Vector3.UP, v.yaw)
	if v.type == MG:
		return Vector3(sin(v.turret) * 0.9, 0.0, cos(v.turret) * 0.9)
	if not mobile(v.type):
		var back := 0.9 if v.type == FLAK else 1.25
		return Vector3(sin(v.turret) * back, 0.37, cos(v.turret) * back)
	return Basis.from_euler(Vector3(v.pitch, v.yaw, v.roll)) * seat_place(v.type, seat, aim_yaw - v.yaw)


## Mitfahrer im Hubschrauber sitzen auf der Türkante, die Beine hängen hinaus.
static func on_ledge(kind: int, seat: int) -> bool:
	return kind == 2 and seat > 0


static func ledge_side(seat: int) -> float:
	return PI / 2.0 if seat == 1 else -PI / 2.0


## Der Oberkörper folgt dem Blick nur so weit, wie man sich im Sitzen drehen kann.
static func ledge_aim(seat: int, aim: float) -> float:
	return ledge_side(seat) + clampf(angle_difference(ledge_side(seat), aim), -1.2, 1.2)


## Fährt, schwimmt oder fliegt; Geschütze stehen fest, der Kreuzer wird gesondert behandelt.
static func mobile(kind: int) -> bool:
	return kind < FLAK or kind == TRANSPORT


## Boote, Hubschrauber, Flugzeuge und die Bordflak sind offen; im Panzer und in der Brücke sieht man niemanden.
static func open_crew(kind: int, seat := 0) -> bool:
	return kind in [0, 2, 3, TRANSPORT] or deck_flak(kind, seat)


## Im Boot schießt der zweite Mann mit der Bordwaffe, sonst der Fahrer.
static func gunner_seat(kind: int) -> int:
	return 1 if kind == 0 else 0


## Mitfahrer im Hubschrauber und auf den Bänken im Boot sehen durch die eigenen Augen und schießen mit der
## eigenen Waffe hinaus. Springer im Transportflugzeug schauen nur.
func rides_ego() -> bool:
	if not alive() or not me.in_vehicle:
		return false
	var kind: int = my_vehicle().get("type", -1)
	return (kind == 2 and me.seat > 0) or (kind == 0 and me.seat > 1) or (kind == TRANSPORT and me.seat >= TRANSPORT_CABIN)


## Schießt die eigene Figur vom Platz aus mit der eigenen Waffe?
func rides_armed() -> bool:
	return rides_ego() and seat_armed()


## Innenansicht für alle, die sonst von außen auf ihr Fahrzeug sehen. An der Tür des Transportflugzeugs gibt es nur sie.
func inside_view() -> bool:
	return (inside or door_gun(my_vehicle().get("type", -1), me.get("seat", 0))) and alive() and me.in_vehicle and not rides_ego() and _vehicles.has(me.vehicle)


func tank_optic() -> bool:
	return inside_view() and my_vehicle().get("type", -1) == 1


## Augen auf dem eigenen Platz; gezielt wird wie von außen, nur der Standort der Kamera ist ein anderer.
func _inside_camera(kind: int) -> void:
	var ride: Node3D = _vehicles[me.vehicle]
	match kind:
		0:  # Steuermann und MG-Schütze stehen.
			camera.position = ride.transform * seat_place(0, me.seat, yaw - ride.rotation.y) + Vector3(0, EYE, 0)
		1:
			camera.position = (ride.get_node("Body/Turret") as Node3D).global_transform * OPTIC
			# Nah am Rohr: Das Fadenkreuz gilt für die Entfernung des anvisierten Ziels.
			aim_range = _find_aim_range()
		2:
			camera.position = _ride_eye(ride, 2) + ride.basis * Vector3(0, 0.14, 0)
			Heli.aim_cockpit(ride, camera.transform)
		3:  # Der Blick ist fest mit dem Cockpit verbunden.
			camera.transform = Fighter.view(ride.transform, (ride.get_node("Body") as Node3D).transform)
			# Die Augen sitzen über den Bordwaffen: Das Fadenkreuz gilt für die Entfernung des anvisierten Ziels.
			aim_range = _find_aim_range()
		CRUISER when me.seat > 0:
			camera.position = ride.transform * seat_place(CRUISER, me.seat, yaw - ride.rotation.y) + Vector3(0, EYE, 0)
		CRUISER:  # Ausguck über der Brücke, genau auf dem Zielstrahl
			camera.position = ride.position + Vector3(0, CRUISER_EYE, 0)
		TRANSPORT:
			var turn := ride.rotation.y + flak_turn(TRANSPORT, me.seat, yaw - ride.rotation.y)
			camera.position = _door_pivot(ride.transform, me.seat) + Basis.from_euler(Vector3(pitch, turn, 0)) * TRANSPORT_EYE
		_:
			var facing := ride.rotation.y + (ride.get_node("Body/Turret") as Node3D).rotation.y
			camera.position = ride.position + _seat_offset({"type": kind, "turret": facing}, 0, facing) + Vector3(0, EYE, 0)


## Drehpunkt eines Türgeschützes in der Welt
static func _door_pivot(ride: Transform3D, seat: int) -> Vector3:
	return ride * (TRANSPORT_DOORS[seat] + Vector3(0, TRANSPORT_GUN_Y, 0))


## Augen des Mitfahrers im gezeichneten Fahrzeug; Gegenstück zum Schussursprung im Server (`seat_offset`).
func _ride_eye(ride: Node3D, kind: int) -> Vector3:
	var middle := Vector3(0, (LevelData.BODY_HEIGHT - 0.55) / 2.0, 0)
	return ride.transform * (seat_place(kind, me.seat, 0.0) + middle) - middle + Vector3(0, EYE - 0.55, 0)


## Zeigt der Blick an der Bordflak über deren Schwenkbereich hinaus? Dann schweigt sie.
func off_arc() -> bool:
	var v := my_vehicle()
	return not v.is_empty() and deck_flak(v.type, me.seat) and absf(angle_difference(flak_turn(v.type, me.seat, yaw - v.yaw), yaw - v.yaw)) > 0.001


## Hat die eigene Figur auf ihrem Platz etwas zum Schießen?
func seat_armed() -> bool:
	var kind: int = my_vehicle().get("type", -1)
	return not (kind == 0 and me.seat == 0) and not (kind == 1 and me.seat > 0) and not (kind == TRANSPORT and me.seat >= TRANSPORT_CABIN)


## Serverstand übernehmen und unbestätigte Kommandos neu abspielen.
func _reconcile() -> void:
	while not _pending.is_empty() and _pending[0].seq <= me.ack:
		_pending.pop_front()
	var server_pos: Vector3 = me.pos
	var predicting: bool = me.alive and not me.in_vehicle and playing()
	# Beim Ein- und Aussteigen die Blickrichtung ans Fahrzeug anpassen.
	var vehicle_id: int = me.vehicle
	if vehicle_id != _was_vehicle:
		if me.in_vehicle and latest.vehicles.has(vehicle_id):
			yaw = latest.vehicles[vehicle_id].yaw
			pitch = 0.0
			_ride_yaw = yaw
		_was_vehicle = vehicle_id
		optic = 0
	var at_door: bool = me.in_vehicle and door_gun(latest.vehicles.get(vehicle_id, {}).get("type", -1), me.seat)
	if at_door and not _was_at_door:  # Der Bordschütze blickt zur Tür hinaus auf die Basis.
		yaw = wrapf(latest.vehicles[vehicle_id].yaw + PI / 2.0, -PI, PI)
		pitch = -0.5
	_was_at_door = at_door
	var replay := Vector2(server_pos.x, server_pos.z)
	_feet = server_pos.y
	_vy = me.vy
	_chute = me.chute
	_canopy = me.canopy
	if predicting:
		for k in _pending.size():
			_decks_ahead(k)
			replay = _carry(_predict_step(replay, _pending[k]))
	if not predicting or not _was_predicting:
		_pred = replay
		_prev_feet = _feet
		_prev_pred = replay
		_smooth = Vector2.ZERO
	else:
		var error := _pred - replay
		var size := error.length()
		if size > 0.02:
			stats.corrections += 1
			stats.max_error = maxf(stats.max_error, size if size < 3.0 else 0.0)
		if size < 3.0:
			_smooth += error
			_prev_pred -= error
		else:
			_prev_pred = replay
			_smooth = Vector2.ZERO
		_pred = replay
	_was_predicting = predicting


## Decks der Kreuzer so viele Ticks nach dem neuesten Snapshot, wie die Vorhersage voraus ist.
func _decks_ahead(ahead: int) -> void:
	for id: int in _ship_base:
		var base: Array = _ship_base[id]
		var motion: Array = _ship_motion.get(id, [Vector2.ZERO, 0.0])
		level.move_deck(id, base[0] + motion[0] * DT * ahead, base[1] + motion[1] * DT * ahead, base[2])


## Ein fahrender Kreuzer nimmt mit, wer an Deck steht (move_deck im Server), hier mit seiner letzten Fahrt und Drehung.
func _carry(pos: Vector2) -> Vector2:
	var deck := level.deck_under(pos, _feet)
	if deck.is_empty() or not _ship_motion.has(deck.cruiser):
		return pos
	var motion: Array = _ship_motion[deck.cruiser]
	var turn: float = motion[1] * DT
	var r := pos - Vector2(deck.x, deck.z)
	var to: Vector2 = Vector2(deck.x, deck.z) + motion[0] * DT
	return to + Vector2(cos(turn) * r.x + sin(turn) * r.y, -sin(turn) * r.x + cos(turn) * r.y)


## Gleiche Reihenfolge wie auf dem Server, auch beim Wiederholen offener Eingaben.
func _predict_step(pos: Vector2, cmd: Dictionary) -> Vector2:
	var buttons: int = cmd.buttons
	var aiming := (buttons & LevelData.BTN_UP) != 0
	var swims := level.swims(pos.x, pos.y, _feet)
	var locked: bool = aiming and cmd.slot == 0 and not swims and gun_effect().heavy
	var prone: bool = (cmd.stance & PRONE) != 0 and (cmd.stance & JUMP) == 0 and not _chute and _vy == 0.0 and _feet > level.water(pos.x, pos.y) + PRONE_MIN
	var crouching: bool = (cmd.stance & CROUCH) != 0 and not swims and not _chute and not prone
	var dives := _chute and not _canopy and drop_height(Vector3(pos.x, _feet, pos.y)) > CHUTE_OPEN
	if dives and cmd.pulls:
		_canopy = true
		dives = false
	if _chute:
		buttons &= ~LevelData.BTN_SPRINT
		_vy = maxf(_vy, LevelData.GRAVITY * DT - DIVE_MAX) if dives else maxf(minf(_vy + CHUTE_BRAKE * DT, LevelData.GRAVITY * DT - CHUTE_SINK), _vy)
	if crouching or prone:
		buttons &= ~LevelData.BTN_SPRINT
	var pace := (PRONE_PACE if prone else 0.5 if crouching else 1.0) * (LevelData.SCOPE_PACE if locked else DIVE_PACE if dives else 1.0)
	var moved := level.step_foot(pos, _feet, _vy, cmd.yaw, buttons, DT, pace, (cmd.stance & JUMP) != 0 and not _chute and not locked)
	_feet = moved[1]
	_vy = moved[2]
	_chute = _chute and _vy != 0.0
	var parked: Array = latest.vehicles.values().filter(func(v: Dictionary) -> bool: return LevelData.FOOTPRINTS.has(int(v.type)) and (v.alive or v.wreck))
	moved = level.push_from_vehicles(parked, moved[0], _feet)
	_feet = moved[1]
	return moved[0]


func predicted_position() -> Vector3:
	return Vector3(_pred.x, _feet, _pred.y)


# ---------------------------------------------------------------- Eingabe

func _unhandled_input(event: InputEvent) -> void:
	if autopilot != null or replay != null or not connected or hud.report.visible:
		return
	if team_screen():
		_choose_by(event)
		return
	var captured := _captured()
	if pings.open and _ping_input(event):
		return
	if _map_open and not hud.menu_open and event is InputEventMouseButton and event.pressed and event.button_index != MOUSE_BUTTON_LEFT:
		# Links wählt auf der Karte aus; liegen Karte oder Teamwahl auf einer anderen Maustaste, gilt sie auch hier.
		if Bindings.matches("map", event):
			toggle_overview()
		elif Bindings.matches("team", event):
			open_teams()
		return
	if overview and event is InputEventMouse:
		var click := event as InputEventMouseButton
		if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT and not hud.menu_open:
			var card := hud.class_at(click.position)
			hud.pick_loadout(click.position)
			if card >= 0:
				picked_class = card
			elif hud.loadout_button(hud._canvas.size).has_point(click.position):
				hud.open_loadouts(picked_class)
			elif hud.team_button(hud._canvas.size).has_point(click.position):
				open_teams()
			elif hud.redeploy_rect(hud._canvas.size).has_point(click.position):
				redeploy()
		return
	if event is InputEventMouseMotion and captured and pings.locked == 0:
		var motion := event as InputEventMouseMotion
		var factor: float = Settings.sensitivity * (0.028 + 0.0139 * gun_effect().fov if scoped else (PLANE_MOUSE if flying() else 1.0 / _magnified if tank_optic() else 1.0))
		yaw = wrapf(yaw - motion.screen_relative.x * factor, -PI, PI)
		var stick := -1.0 if (Settings.invert_plane if flying() else Settings.invert) else 1.0
		var turn: float = -motion.screen_relative.y * factor * stick
		if turn < 0.0 and kick.y > 0.0:
			var held := minf(kick.y, -turn)
			kick.y -= held
			turn += held
		if naval.lob:  # Maus vor heißt weiter weg, in Metern so schnell wie zur Seite
			var far := Naval.mortar_distance(pitch) / (Naval.MORTAR_FAR - Naval.MORTAR_NEAR) if naval.mortar else Naval.distance_of(pitch) / (Naval.FAR - Naval.NEAR)
			turn = -motion.screen_relative.y * factor * clampf(far * (Naval.LOOK_HIGH - Naval.LOOK_LOW), 0.15, 1.0)
		pitch = clampf(pitch + turn, -1.35, 1.35)
		if naval.mortar:
			pitch = clampf(pitch, Naval.LOOK_LOW, Naval.LOOK_HIGH)
	elif event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if not captured:
			if button.pressed and button.button_index == MOUSE_BUTTON_LEFT and not hud.menu_open:
				var card := hud.class_at(button.position)
				hud.pick_loadout(button.position)
				if hud.loadout_button(hud._canvas.size).has_point(button.position) and _map_open:
					hud.open_loadouts(wanted_class)
					return
				if card >= 0:
					wanted_class = card
				elif _map_open and hud.team_button(hud._canvas.size).has_point(button.position):
					open_teams()
				elif deploying():
					choose_spawn(hud.spawn_at(button.position))
				else:
					Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		_act(event, true)
	elif event is InputEventKey and not event.echo and not _fixed_key(event):
		_act(event, captured)


## Tasten, die sich nicht umbelegen lassen. true: erledigt.
func _fixed_key(event: InputEventKey) -> bool:
	if not event.pressed:
		return false
	var key := event.physical_keycode
	if key == KEY_SPACE and highlights.showing():
		highlights.skip()
	elif key == KEY_F12:
		hud.open_report()
	elif key == KEY_ESCAPE:
		hud.toggle_menu()
	elif key in [KEY_ENTER, KEY_KP_ENTER]:
		_counters.restart += 1
	elif key >= KEY_1 and key <= KEY_7 and deploying():
		choose_spawn(key - KEY_1 + 1)
	else:
		return false
	return true


## Führt alles aus, was auf dieser Taste oder Maustaste liegt (siehe bindings.gd). `captured`: Die Maus gehört dem Spiel.
func _act(event: InputEvent, captured: bool) -> void:
	var pressed := event.is_pressed()
	var armed := captured and not overview
	if Bindings.matches("fire", event) and (armed or not pressed):
		_fire_held = pressed
		if pressed:
			_counters.shot += 1
	if Bindings.matches("aim", event) and (armed or not pressed):
		if pressed and pings.locked != 0:
			pings.locked = 0
		else:
			_aim_held = pressed
	if not pressed:
		return
	if Bindings.matches("jump", event):
		# Im Liegen steht man damit erst einmal auf.
		_jump_requested = captured and alive() and not me.in_vehicle and not _prone
		_prone = false
	if Bindings.matches("prone", event):
		_prone = not _prone and captured and alive() and not me.in_vehicle
	if Bindings.matches("map", event):
		toggle_overview()
	if Bindings.matches("team", event):
		open_teams()
	if Bindings.matches("ping", event) and armed and not _map_open and playing() and alive():
		pings.begin(self)
	if Bindings.matches("view", event) and alive() and me.in_vehicle and not rides_ego():
		inside = not inside
	if Bindings.matches("lamp", event):
		lamp = not lamp and level.night
	for counter: String in ["flare", "use", "ability", "reload"]:
		if Bindings.matches(counter, event):
			_counters[counter] += 1
	for i in 5:
		if Bindings.matches("slot%d" % (i + 1), event):
			select_slot(i)
	for i in 8:
		if Bindings.matches("seat%d" % (i + 1), event):
			_choose_seat(i)
	if not captured:
		return
	if me.in_vehicle and not rides_ego():
		if Bindings.matches("zoom_in", event):
			_zoom_by(1)
		if Bindings.matches("zoom_out", event):
			_zoom_by(-1)
	else:
		if Bindings.matches("previous", event):
			select_slot(posmod(slot - 1, slot_count()))
		if Bindings.matches("next", event):
			select_slot(posmod(slot + 1, slot_count()))


## Kamera hinter dem Fahrzeug näher (1) oder weiter weg (-1), in der Optik des Panzers die Vergrößerung.
func _zoom_by(way: int) -> void:
	if tank_optic():
		optic = clampi(optic + way, 0, OPTIC_POWERS.size() - 1)
	elif not inside:
		var kind: int = my_vehicle().get("type", 0)
		zoom = clampf(zoom / ZOOM_STEP if way > 0 else zoom * ZOOM_STEP, ZOOM_NEAR if mobile(kind) or captain() else ZOOM_NEAR_GUN, ZOOM_FAR)


## Solange das Menü der Marken offen ist, gehört ihm die Maus. Losgelassene Tasten gehen weiter an das Spiel.
func _ping_input(event: InputEvent) -> bool:
	var motion := event as InputEventMouseMotion
	var button := event as InputEventMouseButton
	if motion != null:
		pings.move(motion.screen_relative)
	elif Bindings.matches("ping", event):
		if not event.is_pressed():
			pings.finish(self)
	elif not event.is_pressed():
		return false
	elif Bindings.matches("fire", event) or button != null and button.button_index == MOUSE_BUTTON_LEFT:
		pings.finish(self)
	elif Bindings.matches("aim", event) or button != null and button.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
		pings.open = false
	else:
		return button != null
	return true


## Hält Blick und Zielkarte des Kapitäns auf der gewählten Marke, auch während das Schiff fährt.
func _aim_at_ping() -> int:
	var ping := pings.target(self)
	if ping.is_empty():
		return 0
	var center := vehicle_position(me.vehicle)
	if center == Vector3.INF:
		center = my_vehicle().pos
	yaw = atan2(center.x - ping.pos.x, center.z - ping.pos.z)
	pitch = Naval.pitch_of(Vector2(ping.pos.x - center.x, ping.pos.z - center.z).length())
	naval.lob = true
	return LevelData.BTN_UP


## Ruf an den Sanitäter: Wer im eigenen Team neu am Boden liegt. Bots rufen nicht.
func _hear_calls() -> void:
	var now := {}
	for id: int in latest.entities:
		var e: Dictionary = latest.entities[id]
		if id != my_id and not e.bot and revivable(e):
			now[id] = true
			if me.cls == 2 and me.alive and not _called.has(id) and replay == null:
				_notice("cross", "%s braucht einen Sanitäter" % display_name(id))
				sound.ping(true)
	_called = now


## Entfernung zum nächsten Sanitäter des Teams, INF ohne einen.
func medic_distance() -> float:
	var best := INF
	for id: int in latest.entities:
		var e: Dictionary = latest.entities[id]
		if id != my_id and not e.foe and not e.bot and e.alive and e.cls == 2:
			best = minf(best, e.pos.distance_to(me.pos))
	return best


## Steht gerade die Teamwahl auf dem Schirm?
func team_screen() -> bool:
	return connected and replay == null and (latest.is_empty() or picking_team)


## Menschen und Bots eines Teams und dessen Aufgabe auf dieser Map.
func team_info(t: int) -> Dictionary:
	var out := {"task": LevelData.side_title(level.id, level.reversed != (t == 1)), "humans": 0, "bots": 0}
	if latest.is_empty():
		if not lobby.is_empty():
			out.merge(lobby.teams[t], true)
		return out
	for e: Dictionary in latest.entities.values():
		if e.foe == (t != team):
			out["bots" if e.bot else "humans"] += 1
	return out


func open_teams() -> void:
	if not _map_open or not playing():
		return
	picking_team = true
	# Eine abgelehnte Wahl verwerfen: Der Server reagiert nur auf Änderungen.
	wanted_team = team + 1


## Wer schon im Einsatz ist, wechselt wie bei der Klasse: Der Server nimmt ihn heraus, die Karte bleibt offen.
func choose_team(t: int) -> void:
	if not can_join(t):
		return
	wanted_team = t + 1
	picking_team = false


## Zum Gegner geht es nur, solange der noch Nachschub hat.
func can_join(t: int) -> bool:
	return latest.is_empty() or t == team or latest.bot_tickets > 0


func _choose_by(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	var key := event as InputEventKey
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT and not hud.menu_open:
		var t := hud.team_at(click.position)
		if t >= 0:
			choose_team(t)
	elif key != null and key.pressed and not key.echo:
		match key.physical_keycode:
			KEY_1, KEY_2:
				if not hud.menu_open:
					choose_team(key.physical_keycode - KEY_1)
			KEY_ESCAPE when hud.menu_open or latest.is_empty():
				hud.toggle_menu()
			KEY_ESCAPE:
				picking_team = false
			_ when Bindings.matches("team", key) or Bindings.matches("map", key):
				picking_team = false


func toggle_overview() -> void:
	if not alive():  # Auf der Einstiegskarte gilt die dort gewählte Klasse weiter.
		overview = false
		return
	overview = not overview and playing()
	picked_class = me.cls
	# Eine nach einer Wiederbelebung übrige Wahl verwerfen: Der Server reagiert nur auf Änderungen.
	wanted_class = me.cls
	_fire_held = false
	_aim_held = false


func _choose_seat(seat: int) -> void:
	if not alive() or not me.in_vehicle or seat >= int(SEAT_COUNT.get(my_vehicle().get("type", -1), 1)) or seat == me.seat:
		return
	# Auf dem Kreuzer macht ein Bot Platz; Bots haben Nummern ab 65.
	var yields: bool = my_vehicle().get("type", -1) == 8 and seat_owner(seat) > 64
	if seat_owner(seat) != 0 and not yields:
		show_banner("Platz ist besetzt")
		return
	_seat_wish = seat + 1
	_seat_wish_t = 0.4


## Wer im eigenen Fahrzeug auf diesem Platz sitzt, sonst 0.
func seat_owner(seat: int) -> int:
	if seat == me.seat:
		return my_id
	for id: int in latest.entities:
		var e: Dictionary = latest.entities[id]
		if id != my_id and e.alive and e.seated and e.vehicle == me.vehicle and e.seat == seat:
			return id
	return 0


## Der Hubschrauber stürzt ab, weil niemand am Steuer sitzt.
func pilotless() -> bool:
	var v := my_vehicle()
	return not v.is_empty() and v.type == 2 and seat_owner(0) == 0 and _aloft(v)


## Wirkung der Teile an der Hauptwaffe in der Hand.
func gun_effect() -> Dictionary:
	return Kit.effect(me.gun, me.kit)


## Anbauteile für den nächsten Einstieg.
func wanted_kit() -> int:
	var kit: int = Kit.fitting(wanted_class, forced_kit) if forced_kit >= 0 else Kit.chosen(wanted_class)
	return kit | Kit.NOW if Time.get_ticks_msec() < _kit_now_until else kit


## Entfernung mit vollem Schaden als Text, `reach` vom Schalldämpfer.
static func sweet_text(gun_: int, reach := 1.0) -> String:
	var far := roundi(GUN_SWEET[gun_].y * reach)
	return "bis %d m" % far if GUN_SWEET[gun_].x == 0.0 else "%d–%d m" % [GUN_SWEET[gun_].x, far]


func can_redeploy() -> bool:
	return overview and (picked_class != me.cls or other_loadout()) and latest.tickets > 0


## Ist für die eigene Klasse ein anderes Loadout gewählt, als man gerade trägt?
func other_loadout() -> bool:
	return me.gun != me.cls or Kit.fitting(me.cls, Kit.chosen(me.cls) if forced_kit < 0 else forced_kit) != me.kit


## Mit der angeklickten Klasse neu einsteigen: Der Server nimmt den Spieler heraus, die Karte bleibt offen.
func redeploy() -> void:
	if can_redeploy():
		if picked_class == me.cls:
			_kit_now_until = Time.get_ticks_msec() + 1000
		wanted_class = picked_class


## Waffen und Ausrüstung der eigenen Klasse, wie `slots` im Server.
func slot_count() -> int:
	return 2 + (GADGET_MAX[me.cls] as Array).size()


func select_slot(to: int) -> void:
	# Im Fahrzeug bleiben nur die Schusswaffen.
	if alive() and to < slot_count() and (to < 2 or not me.in_vehicle):
		slot = to


func press(action: String) -> void:
	_counters[action] += 1


func _captured() -> bool:
	if deploying():
		return false
	if overview:
		return not hud.menu_open  # die Maus ist frei, laufen geht weiter
	if force_captured:
		return not hud.menu_open
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


func _keys() -> int:
	if not _captured():
		# Das Loslassen kommt bei freier Maus nicht an (Esc, Fensterwechsel).
		_fire_held = false
		_aim_held = false
		return 0
	var b := 0
	if Bindings.held("forward"):
		b |= LevelData.BTN_FWD
	if Bindings.held("back"):
		b |= LevelData.BTN_BACK
	if Bindings.held("left"):
		b |= LevelData.BTN_LEFT
	if Bindings.held("right"):
		b |= LevelData.BTN_RIGHT
	if Bindings.held("sprint"):
		b |= LevelData.BTN_SPRINT
	if _fire_held:
		b |= LevelData.BTN_FIRE
	if not me.is_empty() and me.in_vehicle:
		# Im Panzer feuert dasselbe Bit das Turm-MG, im Flugzeug klinkt es eine Bombe aus, im Kreuzer öffnet es die Zielkarte.
		var by_mouse: bool = int(my_vehicle().get("type", -1)) in [1, 3, CRUISER]
		if _aim_held if by_mouse or rides_ego() else Bindings.held("up"):
			b |= LevelData.BTN_UP
		if Bindings.held("down"):
			b |= LevelData.BTN_DOWN
	elif _aim_held and slot < 2:
		b |= LevelData.BTN_UP
	return b


## Ein Kommando je 30-Hz-Schritt; dieselben Werte speisen die Vorhersage.
func _physics_process(_delta: float) -> void:
	# Bei unterbrochener Verbindung liefe die Vorhersage dem Server nur davon.
	if not connected or interrupted():
		pings.open = false
		return
	if latest.is_empty():
		if replay == null:
			_send_choice()
		return
	if replay != null:
		for step in replay.due_steps():
			_repeat_step(step)
		return
	var buttons := 0
	if autopilot != null:
		buttons = autopilot.control(self)
	else:
		buttons = _keys()
	if not _captured() or not alive() or not playing():
		pings.open = false
	buttons |= _aim_at_ping()
	var on_foot: bool = playing() and alive() and not me.in_vehicle
	_aiming = (on_foot and not swimming() or rides_armed()) and (buttons & LevelData.BTN_UP) != 0
	scoped = _aiming and slot == 0 and gun_effect().fov > 0.0
	_charge_throw(on_foot and not swimming(), (buttons & LevelData.BTN_FIRE) != 0)
	_switch_lob((buttons & LevelData.BTN_UP) != 0)
	var stance := 0
	if on_foot:
		_seat_wish_t = 0.0  # Der Wunsch gilt nur für das Fahrzeug, in dem er fiel.
	if on_foot and _captured() and autopilot == null:
		if _jump_requested:
			stance |= JUMP
		if Bindings.held("crouch"):
			stance |= CROUCH
		if stance != 0 or Bindings.held("sprint") or swimming():
			_prone = false
		if _prone:
			stance |= PRONE
	elif not on_foot:
		_prone = false
		_seat_wish_t -= _delta
		if _seat_wish_t > 0.0 and me.in_vehicle and me.seat != _seat_wish - 1:
			stance = _seat_wish << 4
		if flying() and not Settings.plane_levels:
			stance |= BANK
	_jump_requested = false
	_seq += 1
	var f32 := PackedFloat32Array([yaw + sway.x + kick.x, clampf(pitch + sway.y + kick.y, -1.5, 1.5)])
	var cmd := {"seq": _seq, "stance": stance, "buttons": buttons, "yaw": f32[0], "pitch": f32[1], "view_tick": render_tick, "cls": wanted_class, "slot": slot, "spawn": _wanted_spawn(), "team": wanted_team, "kit": wanted_kit(), "lamp": int(lamp and level.night), "ping_kind": ping_kind, "ping_at": ping_at}
	cmd.merge(_counters)
	_history.append(cmd)
	while _history.size() > 4:
		_history.pop_front()
	net.send_input(session, _history)
	_run_command(cmd)
	net.recorder.step(cmd, camera, predicted_position(), inside, overview)


## Zählt wie der Server (`charge_throw`), wie weit für den Granatenwurf ausgeholt ist.
func _charge_throw(free: bool, held: bool) -> void:
	var pressed: bool = _counters.shot != _throw_shot
	_throw_shot = _counters.shot
	var grenade: bool = free and slot >= 2 and [int(me.cls), slot] in [[0, 2], [2, 3]] and me.charges[slot - 2] > 0
	if not grenade or not held:
		throw_t = -1.0
		return
	if pressed:
		throw_t = 0.0
	if throw_t >= 0.0 and me.cooldown <= 0.05:
		throw_t = minf(throw_t + DT, THROW_SECS)


## Vor dem ersten Snapshot: hält die Verbindung wach und überbringt die Teamwahl.
func _send_choice() -> void:
	_seq += 1
	var cmd := {"seq": _seq, "stance": 0, "buttons": 0, "yaw": 0.0, "pitch": 0.0, "view_tick": 0.0, "cls": wanted_class, "slot": 0, "spawn": _wanted_spawn(), "team": wanted_team, "kit": wanted_kit(), "lamp": 0, "ping_kind": 0, "ping_at": Vector3.ZERO}
	cmd.merge(_counters)
	_history.append(cmd)
	while _history.size() > 4:
		_history.pop_front()
	net.send_input(session, _history)


func _wanted_spawn() -> int:
	return Net.SPAWN_ANY if quick_start else spawn_choice


## Steht man am Steuer eines Kreuzers?
func captain() -> bool:
	return playing() and alive() and me.in_vehicle and me.seat == 0 and my_vehicle().get("type", -1) == CRUISER


## Mörser in der Hand: Statt des Fadenkreuzes zielt man auf der Karte.
func mortar() -> bool:
	return playing() and alive() and not me.in_vehicle and me.cls == 1 and slot == 4 and not swimming()


## Blickhöhe vor dem Mörser; danach schaut man wieder dorthin.
var _level_pitch := 0.0


func _switch_mortar() -> void:
	var on := mortar()
	if on == naval.mortar:
		return
	naval.mortar = on
	naval.lob = on
	naval.hits.clear()
	naval.fired.clear()
	naval.guns = [{}, {}]
	if on:
		_level_pitch = pitch
		pitch = -0.25
	elif alive():
		pitch = _level_pitch


## Fahrzeuge, an denen das Fadenkreuz des Kapitäns hängen bleibt (hit_box im Server); Kreuzer zählen als Deck.
func _naval_targets() -> Array:
	var out: Array = []
	for id: int in latest.vehicles:
		var v: Dictionary = latest.vehicles[id]
		if v.alive and not v.type in [CRUISER, TRANSPORT] and id != me.vehicle:
			var half: float = VEHICLE_RADIUS[v.type] * 0.85
			out.append([AABB(v.pos - Vector3(half, 0, half), Vector3(half * 2.0, VEHICLE_HEIGHT[v.type], half * 2.0)), enemy_vehicle(v)])
	return out


func _switch_lob(on: bool) -> void:
	_switch_mortar()
	if naval.mortar:
		return
	if not captain():
		naval.lob = false
		naval.hits.clear()
		naval.fired.clear()
	elif on != naval.lob:
		pitch = naval.switch_lob(on, my_vehicle().pos, CRUISER_EYE, pitch)


## Schritt aus einem Fehlerbericht statt von Maus und Tastatur
func _repeat_step(step: Dictionary) -> void:
	var cmd: Dictionary = step.cmd
	yaw = cmd.yaw
	pitch = cmd.pitch
	slot = cmd.slot
	wanted_class = cmd.cls
	spawn_choice = cmd.spawn
	lamp = cmd.lamp != 0
	inside = step.inside
	overview = step.overview
	_aiming = alive() and (not me.in_vehicle and not swimming() or rides_armed()) and (int(cmd.buttons) & LevelData.BTN_UP) != 0
	scoped = _aiming and slot == 0 and gun_effect().fov > 0.0
	_run_command(cmd)


## Springt in der Wiedergabe; rückwärts beginnt der Client mit dem ersten Paket neu.
func seek_replay(to: float) -> void:
	if not replay.seek(to):
		return
	latest = {}
	snapshots.clear()
	_pending.clear()
	_seen_events.clear()
	_tree_windows.clear()
	feed.clear()
	damage_numbers.clear()
	_was_alive = false
	_rebuild()


## Rechnet ein Kommando in der Vorhersage mit.
func _run_command(cmd: Dictionary) -> void:
	cmd.pulls = _last_use >= 0 and cmd.use != _last_use
	_last_use = cmd.use
	_pending.append(cmd)
	while _pending.size() > 60:
		_pending.pop_front()
	_prev_pred = _pred
	if _was_predicting:
		_prev_feet = _feet
		var walking := _vy == 0.0
		_decks_ahead(_pending.size() - 1)
		_pred = _carry(_predict_step(_pred, cmd))
		# Stufen und der Tritt auf eine Fensterbrüstung heben den Blick weich an.
		if level.has_floors() and _vy == 0.0 and (walking or _feet > _prev_feet):
			_step_offset = clampf(_step_offset + _prev_feet - _feet, -0.6, 0.6)
			_prev_feet = _feet


# ---------------------------------------------------------------- Darstellung

func _advance_clock(delta: float) -> void:
	if replay != null:
		render_tick = replay.view_tick()
		return
	var target: float = latest.tick - INTERP_TICKS
	render_tick += delta * 30.0
	if absf(target - render_tick) > 8.0:
		render_tick = target
	else:
		render_tick += (target - render_tick) * minf(1.0, delta * 3.0)


## Die zwei Snapshots rund um die Darstellungszeit und das Mischverhältnis.
func _bracket() -> Array:
	var older: Dictionary = snapshots[0]
	var newer: Dictionary = snapshots[-1]
	for i in range(snapshots.size() - 1, -1, -1):
		if snapshots[i].tick <= render_tick:
			older = snapshots[i]
			newer = snapshots[mini(i + 1, snapshots.size() - 1)]
			break
		newer = snapshots[i]
	var span: float = newer.tick - older.tick
	var t := 0.0 if span <= 0.0 else clampf((render_tick - older.tick) / span, 0.0, 1.0)
	return [older, newer, t]


## Wie _bracket, aber für ein einzelnes Fahrzeug oder Gerät: der letzte echte Stand vor render_tick
## und der nächste danach. Dazwischen liegende Snapshots können ihn nur wiederholen.
func _samples(field: String, id: int, older: Dictionary, newer: Dictionary) -> Array:
	var a: Dictionary = older[field].get(id, newer[field][id])
	for s: Dictionary in snapshots:
		if s.tick < newer.tick:
			continue
		if not s[field].has(id):
			break
		var b: Dictionary = s[field][id]
		if b.tick > a.tick:
			return [a, b, clampf((render_tick - a.tick) / float(b.tick - a.tick), 0.0, 1.0)]
	return [a, a, 0.0]


func _lerp_pos(a: Vector3, b: Vector3, t: float) -> Vector3:
	# Große Sprünge (Wiedereinstieg) nicht überblenden.
	return b if a.distance_to(b) > 8.0 else a.lerp(b, t)


func _update_soldiers(delta: float) -> void:
	var br := _bracket()
	var older: Dictionary = br[0]
	var newer: Dictionary = br[1]
	var t: float = br[2]
	var gunners := {}
	for v: Dictionary in newer.vehicles.values():
		if v.alive and not mobile(v.type) and v.type != CRUISER and v.driver != 0:
			gunners[v.driver] = v
	for id: int in newer.entities:
		var b: Dictionary = newer.entities[id]
		var a: Dictionary = older.entities.get(id, b)
		var gunner := gunners.has(id)
		var swims: bool = b.alive and not b.seated and level.swims(b.pos.x, b.pos.z, b.pos.y)
		var ride := _open_ride(newer, b)
		var kind: int = newer.vehicles[b.vehicle].type if ride != null else -1
		var armed: bool = not gunner and not swims and not (ride != null and (b.seat in [0, gunner_seat(kind)] or deck_flak(kind, b.seat)))
		var kit: int = roster.get(id, {}).get("kit", 0)
		var rec: Dictionary = _soldiers.get(id, {})
		if rec.is_empty() or rec.cls != b.cls or rec.foe != b.foe or rec.rocket != b.rocket or rec.slot != b.slot or rec.armed != armed or rec.kit != kit or rec.camo != level.camo():
			if not rec.is_empty():
				rec.node.queue_free()
			var node := Models.soldier(b.foe, b.cls, b.rocket, b.slot, armed, kit, level.camo())
			add_child(node)
			var spot := Label3D.new()
			spot.text = "◆"
			spot.font_size = 64
			spot.pixel_size = 0.01
			spot.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			spot.no_depth_test = true
			spot.fixed_size = false
			spot.modulate = Color(1.0, 0.3, 0.2)
			spot.position = Vector3(0, 1.2, 0)
			node.add_child(spot)
			rec = {"node": node, "slot": b.slot, "spot": spot, "cls": b.cls, "foe": b.foe, "rocket": b.rocket, "armed": armed, "kit": kit, "camo": level.camo(), "last": b.pos}
			_soldiers[id] = rec
		var node: Node3D = rec.node
		var pos := _lerp_pos(a.pos, b.pos, t)
		# Von oben sind nur aufgeklärte Gegner zu sehen.
		var shown: bool = ride != null or gunner or not b.seated
		if id == my_id:  # Sich selbst sieht man, sobald die Kamera außerhalb der Figur steht.
			shown = not me.alive or me.in_vehicle and (ride != null or gunner) and not rides_ego() and not inside_view()
		node.visible = shown and not (_map_open and b.foe and not b.spotted)
		node.position = pos + Vector3(0, view.swell(pos) if swims else 0.0, 0)
		var heading := lerp_angle(a.yaw, b.yaw, t)
		node.rotation = Vector3(0, heading, 0)
		if ride != null:
			# Fahrer blicken nach vorn, alle anderen dorthin, wohin sie zielen; das Fahrzeug nimmt sie samt Neigung mit.
			var aim := 0.0 if b.seat == 0 and kind != TRANSPORT else (yaw if id == my_id else heading) - ride.rotation.y
			# Der Rumpf kann im Modell geneigt sein (Jäger am Boden): Die Figur sitzt mit ihm.
			if kind == 3:
				node.transform = ride.transform * Fighter.pilot((ride.get_node("Body") as Node3D).transform, aim).translated_local(Vector3.DOWN * Fighter.PILOT_DROP)
			else:
				if deck_flak(kind, b.seat):
					aim = flak_turn(kind, b.seat, aim)
				if on_ledge(kind, b.seat):
					aim = ledge_aim(b.seat, aim)
					(node.get_node("Body") as Models.SoldierRig).legs_turn = ledge_side(b.seat) - aim
				node.transform = ride.transform * Transform3D(Basis(Vector3.UP, aim), seat_place(kind, b.seat, aim))
			pos = node.position
		elif gunner and _vehicles.has(b.vehicle):
			# Der Schütze steht fest hinter dem gezeichneten Geschütz und schwenkt mit ihm.
			var mount: Node3D = _vehicles[b.vehicle]
			var facing := mount.rotation.y + (mount.get_node("Body/Turret") as Node3D).rotation.y
			pos = mount.position + _seat_offset({"type": gunners[id].type, "turret": facing}, 0, facing)
			node.position = pos
			node.rotation.y = facing
		var body: Models.SoldierRig = node.get_node("Body")
		var lies: bool = b.prone and b.alive
		body.rotation.x = _slope_under(pos, node.rotation.y) if lies else 0.0 if b.alive else PI / 2.0
		body.position.y = 0.0 if b.alive else 0.2
		rec.spot.visible = b.alive and b.spotted
		var moved: Vector3 = (pos - rec.last) / maxf(delta, 0.001)
		rec.last = pos
		if not b.alive or gunner or ride != null or moved.length() > 30.0:
			moved = Vector3.ZERO
		if node.visible:
			var mode := Models.SoldierRig.Mode.FALL if b.chute and b.alive and not b.seated and not _opened(b, pos) else Models.SoldierRig.Mode.LEDGE if ride != null and on_ledge(kind, b.seat) else Models.SoldierRig.Mode.SIT if ride != null and b.crouching else Models.SoldierRig.Mode.SWIM if swims else (Models.SoldierRig.Mode.CHUTE if b.chute and b.alive else Models.SoldierRig.Mode.PRONE if lies else Models.SoldierRig.Mode.FOOT)
			body.animate(delta, node.basis.inverse() * moved, b.crouching and b.alive, mode)
		_show_chute(id, b.chute and not b.seated and _opened(b, pos), b.foe, pos, node.rotation.y)
	for id: int in _soldiers.keys():
		if not newer.entities.has(id):
			_soldiers[id].node.queue_free()
			_soldiers.erase(id)
			_show_chute(id, false, false, Vector3.ZERO, 0.0)


## Neigung des Bodens unter einem Liegenden, damit die Beine am Hang nicht schweben.
func _slope_under(at: Vector3, heading: float) -> float:
	var ahead := dir_from(heading, 0.0)
	var front := level.floor_at(at.x + ahead.x * 0.4, at.z + ahead.z * 0.4, at.y)
	var back := level.floor_at(at.x - ahead.x * 1.1, at.z - ahead.z * 1.1, at.y)
	return clampf(atan2(front - back, 1.5), -0.5, 0.5)


## Das Fahrzeugmodell, in dem die Figur sichtbar mitfährt, sonst null.
func _open_ride(s: Dictionary, e: Dictionary) -> Node3D:
	if not e.seated or not e.alive or not s.vehicles.has(e.vehicle) or not open_crew(s.vehicles[e.vehicle].type, e.seat):
		return null
	return _vehicles.get(e.vehicle)


## Hängt dieser Springer schon am offenen Schirm?
func _opened(b: Dictionary, at: Vector3) -> bool:
	return b.get("canopy", false) or drop_height(at) <= CHUTE_OPEN


func _show_chute(id: int, open: bool, enemy: bool, at: Vector3, heading: float) -> void:
	if id == my_id:
		open = gliding() and not diving()
	if not open:
		if _chutes.has(id):
			_chutes[id].queue_free()
			_chutes.erase(id)
		return
	if not _chutes.has(id):
		_chutes[id] = Models.parachute(enemy, level.camo())
		add_child(_chutes[id])
		_chutes[id].scale = Vector3(0.2, 0.5, 0.2)
		create_tween().tween_property(_chutes[id], "scale", Vector3.ONE, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# Den eigenen führt die Kamera nach.
	if id != my_id:
		_chutes[id].position = at
		_chutes[id].rotation.y = heading


## Die eigenen Arme beim Brustschwimmen: [Anteil am Zug, Ort der rechten Schulter], dazu die Drehung um x und y.
const SWIM_AT := [[0.0, Vector3(0.24, -0.3, -0.16)], [0.3, Vector3(0.28, -0.3, -0.06)], [0.5, Vector3(0.3, -0.34, 0.02)], [0.62, Vector3(0.26, -0.36, 0.02)], [0.85, Vector3(0.24, -0.3, -0.16)], [1.0, Vector3(0.24, -0.3, -0.16)]]
const SWIM_TURN := [[0.0, Vector3(0.06, 0.16, 0)], [0.3, Vector3(0.06, -0.7, 0)], [0.5, Vector3(-0.3, -0.75, 0)], [0.62, Vector3(-0.25, 0.1, 0)], [0.85, Vector3(0.06, 0.16, 0)], [1.0, Vector3(0.06, 0.16, 0)]]


## Brustschwimmen in Bewegung, sonst ruhiges Wassertreten.
func _update_swim_arms(delta: float) -> void:
	var show := swimming() and not _map_open
	if show and _swim_class != me.cls:
		_swim_class = me.cls
		for arm in _swim_arms:
			arm.queue_free()
		_swim_arms.clear()
		for side: float in [-1.0, 1.0]:
			var arm := Models.swim_arm(me.cls, side)
			camera.add_child(arm)
			_swim_arms.append(arm)
	var speed := (_pred - _prev_pred).length() / DT
	_stroke = fmod(_stroke + delta * (2.5 if speed <= 0.4 else 3.0 + speed * 0.8), TAU)
	for i in _swim_arms.size():
		var side := -1.0 if i == 0 else 1.0
		var arm := _swim_arms[i]
		arm.visible = show
		if speed > 0.4:
			var at := Models.SoldierRig.along(SWIM_AT, _stroke / TAU)
			var bend := Models.SoldierRig.along(SWIM_TURN, _stroke / TAU)
			arm.position = Vector3(side * at.x, at.y, at.z)
			arm.rotation = Vector3(bend.x, side * bend.y, 0)
		else:
			arm.position = Vector3(side * 0.28, -0.32, -0.08)
			arm.rotation = Vector3(0.04, side * (-0.2 - 0.25 * sin(_stroke)), 0)


func soldier_position(id: int) -> Vector3:
	var rec: Dictionary = _soldiers.get(id, {})
	return Vector3.INF if rec.is_empty() else (rec.node as Node3D).position


func enemy_vehicle(v: Dictionary) -> bool:
	if v.type == TRANSPORT:  # gehört immer den Angreifern, auch leer
		return level.mode == LevelData.Mode.DEFEND
	return v.driver != 0 and latest.entities.get(v.driver, {}).get("foe", false)


## Auf welcher Seite ein Panzer steht: besetzt die seiner Leute, leer die des Besitzers.
func tank_livery(id: int, v: Dictionary) -> String:
	if me.get("in_vehicle", false) and me.vehicle == id:
		return "ally"
	if v.crew > 0:
		for e: Dictionary in latest.entities.values():
			if e.seated and e.vehicle == id:
				return "enemy" if e.foe else "ally"
	return vehicle_livery(id)


func _update_vehicles(delta: float) -> void:
	var boats: Array[Node3D] = []
	_update_wrecks(delta)
	var br := _bracket()
	var older: Dictionary = br[0]
	var newer: Dictionary = br[1]
	for id: int in newer.vehicles:
		# `now` gilt für Zustand und Besatzung, a und b nur für die Bewegung.
		var now: Dictionary = newer.vehicles[id]
		var pair := _samples("vehicles", id, older, newer)
		var a: Dictionary = pair[0]
		var b: Dictionary = pair[1]
		var t: float = pair[2]
		var paint := vehicle_livery(id)
		if b.type == 3:
			paint = plane_livery(id, now, _vehicles[id].get_meta("livery", "") if _vehicles.has(id) else "")
		if not _vehicles.has(id):
			var node := Models.vehicle(b.type, paint, level.night)
			node.set_meta("livery", paint)
			if b.type == CRUISER:
				for boat: int in level.davits:
					if level.davits[boat].ship == id:
						Cruiser.davit(node, level.davits[boat].at, "Falls%d" % boat)
			add_child(node)
			_vehicles[id] = node
		elif b.type == 3 and _vehicles[id].get_meta("livery", "") != paint:
			# Stützpunkt hat den Besitzer gewechselt: abgestelltes Flugzeug neu anstreichen.
			var old: Node3D = _vehicles[id]
			var node := Models.vehicle(b.type, paint)
			node.set_meta("livery", paint)
			add_child(node)
			node.transform = old.transform
			old.queue_free()
			_vehicles[id] = node
		var node: Node3D = _vehicles[id]
		node.visible = now.alive and not (_map_open and enemy_vehicle(now))
		if b.type == 1:
			Tank.mark(node, tank_livery(id, now))
		# Was unbemannt steht, steht schon richtig. Boote schaukeln immer, Schiffe tragen andere.
		var pose: Array = [b.pos, b.yaw, b.pitch, b.roll, b.turret]
		var rests: bool = b.type not in [0, CRUISER] and now.driver == 0 and not (me.in_vehicle and me.vehicle == id) \
			and pose == [a.pos, a.yaw, a.pitch, a.roll, a.turret] and not (b.type in [2, 3] and _aloft(now))
		if rests and node.get_meta("rests", []) == pose:
			_sync_wreck(id, node, now.get("wreck", false), b.type)
			_smoke_vehicle(id, now, delta)
			continue
		node.set_meta("rests", pose if rests else [])
		node.position = _lerp_pos(a.pos, b.pos, t)
		if now.alive and (now.driver != 0 or b.type == TRANSPORT) and mobile(b.type):
			var span := maxf(1.0, b.tick - a.tick) / 30.0
			sound.engine(id, b.type, node.position, a.pos.distance_to(b.pos) / span, me.in_vehicle and me.vehicle == id)
		node.rotation = Vector3(0.0 if not mobile(b.type) else lerp_angle(a.pitch, b.pitch, t), lerp_angle(a.yaw, b.yaw, t), 0.0 if b.type == CRUISER else lerp_angle(a.roll, b.roll, t))
		if b.type == 0 and view.water != null:  # Das Boot liegt auf der Welle, der Server kennt nur ruhiges Wasser.
			node.quaternion = Quaternion(Vector3.UP, view.water.slope(node.position.x, node.position.z)) * node.quaternion
			# Ein sinkendes Wrack spürt die Wellen immer weniger.
			node.position.y += view.swell(node.position) * clampf(1.0 + node.position.y, 0.0, 1.0)
			if now.alive and lerpf(a.pos.y, b.pos.y, t) < 0.4:  # nicht, solange es vom Kreuzer fällt
				boats.append(node)
		_sync_wreck(id, node, now.get("wreck", false), b.type)
		_smoke_vehicle(id, now, delta)
		var body: Node3D = node.get_node("Body")
		match b.type:
			0:
				var mount: Node3D = body.get_node("Turret")
				var gunner := _crew_view(older, newer, id, 1, t)
				mount.rotation.y = gunner.x - node.rotation.y if gunner != Vector2.INF else 0.0
				(mount.get_node("Gun") as Node3D).rotation.x = clampf(gunner.y, -0.5, 1.0) if gunner != Vector2.INF else 0.0
			MG:
				# Der eigene Schütze sieht das MG ohne Verzögerung der Maus folgen.
				var own_gun: bool = me.in_vehicle and me.vehicle == id
				var mg: Node3D = body.get_node("Turret")
				mg.rotation.y = (yaw if own_gun else lerp_angle(a.turret, b.turret, t)) - node.rotation.y
				(mg.get_node("Gun") as Node3D).rotation.x = clampf(pitch, MG_ARC.x, MG_ARC.y) if own_gun else lerp_angle(a.pitch, b.pitch, t)
			1, FLAK, CANNON, AA:
				var turret: Node3D = body.get_node("Turret")
				turret.rotation.y = lerp_angle(a.turret, b.turret, t) - node.rotation.y
				if b.type >= FLAK:
					(turret.get_node("Gun") as Node3D).rotation.x = lerp_angle(a.pitch, b.pitch, t)
				else:
					Tank.roll(node)
				if b.type == 1 and me.in_vehicle and me.vehicle == id and me.seat == 0:
					(turret.get_node("Gun") as Node3D).rotation.x = clampf(pitch, -0.2, 0.45)
			4:
				# Der Sockel steht fest; Neigung und Turmrichtung gelten nur für das Geschütz.
				node.rotation = Vector3.ZERO
				var mount: Node3D = body.get_node("Turret")
				var own: bool = me.in_vehicle and me.vehicle == id
				mount.rotation.y = lerp_angle(a.turret, b.turret, t)
				(mount.get_node("Gun") as Node3D).rotation.x = clampf(pitch, -0.12, 1.4) if own else lerp_angle(a.pitch, b.pitch, t)
			CRUISER:
				node.rotation.x = 0.0
				# Begehbar ist das Deck an der neuesten Lage, wie beim Server; wer darauf steht, sieht das Schiff auch dort.
				var span := maxf(1.0, b.tick - a.tick) * DT
				_ship_motion[id] = [Vector2(b.pos.x - a.pos.x, b.pos.z - a.pos.z) / span, wrapf(b.yaw - a.yaw, -PI, PI) / span]
				_ship_base[id] = [Vector2(now.pos.x, now.pos.z), float(now.yaw), bool(now.alive)]
				level.move_deck(id, Vector2(now.pos.x, now.pos.z), now.yaw, now.alive)
				var latest_pose: bool = (me.in_vehicle and me.vehicle == id) or level.deck_under(_pred, _feet).get("cruiser", -1) == id
				if latest_pose:
					node.position = now.pos
					node.rotation.y = now.yaw
				# Beide Türme: der vordere absolut, der hintere halbiert relativ zur Gegenrichtung (siehe snapshot.rs).
				# Den hinteren Turm je Snapshot entschlüsseln, erst dann interpolieren.
				var rear := func(v: Dictionary) -> float: return v.turret + v.roll * 2.0 + PI
				# Ungetypt: Ein Wenn-Ausdruck mit Array-Literalen ergibt kein Array[float].
				var yaws: Array = [now.turret, rear.call(now)] if latest_pose else [lerp_angle(a.turret, b.turret, t), lerp_angle(rear.call(a), rear.call(b), t)]
				var lifts: Array = [now.pitch, now.pitch2] if latest_pose else [lerpf(a.pitch, b.pitch, t), lerpf(a.pitch2, b.pitch2, t)]
				for n in 2:
					var tower: Node3D = body.get_node("Turret" if n == 0 else "Turret2")
					tower.rotation.y = yaws[n] - node.rotation.y
					(tower.get_node("Gun") as Node3D).rotation.x = lifts[n]
				for n in 2:
					var mount: Node3D = body.get_node("Flak%d" % (n + 1))
					var look := _crew_view(older, newer, id, n + 1, t)
					var manned := look != Vector2.INF
					mount.rotation.y = flak_turn(CRUISER, n + 1, look.x - node.rotation.y) if manned else Cruiser.AA_REST * (1.0 if n == 0 else -1.0)
					(mount.get_node("Gun") as Node3D).rotation.x = clampf(look.y, CRUISER_AA_PITCH.x, CRUISER_AA_PITCH.y) if manned else Cruiser.AA_REST_UP
			2:
				if now.driver != 0 or _aloft(now):
					(body.get_node("Rotor") as Node3D).rotate_y(delta * 22.0)
					(body.get_node("TailRotor") as Node3D).rotate_x(delta * 30.0)
				var mine: bool = me.in_vehicle and me.vehicle == id
				if mine:
					air_speed = lerpf(air_speed, a.pos.distance_to(b.pos) / (maxf(1.0, b.tick - a.tick) * DT), minf(1.0, delta * 6.0))
				Heli.soften_rotor(node, mine and me.seat == 0)
				Heli.show_cockpit(node, mine and inside_view(), air_speed, air_height(node.position))
			3:
				if now.driver != 0 or _aloft(now):
					var idle: bool = me.in_vehicle and me.vehicle == id and not Bindings.held("forward")
					var spin := move_toward(node.get_meta("spin", 35.0), 12.0 if idle else 35.0, delta * 30.0)
					node.set_meta("spin", spin)
					(body.get_node("Prop") as Node3D).rotate_z(delta * spin)
				# Am Boden auf dem Spornrad mit hoher Nase, ab gut einem Meter Höhe waagerecht.
				# Weich, denn an der Deckkante des Trägers liegt der Boden plötzlich viel tiefer.
				var want := plane_stance(node.position)
				var stands := move_toward(node.get_meta("stands", want), want, delta * 2.5)
				node.set_meta("stands", stands)
				if stands != want:
					node.set_meta("rests", [])
				body.transform = Fighter.stance(stands)
				if me.in_vehicle and me.vehicle == id:
					air_speed = lerpf(air_speed, a.pos.distance_to(b.pos) / (maxf(1.0, b.tick - a.tick) * DT), minf(1.0, delta * 6.0))
				Fighter.show_cockpit(node, inside_view() and me.vehicle == id, air_speed, air_height(node.position))
			TRANSPORT:
				Transport.spin(node, delta)
				for n in TRANSPORT_CABIN:
					var look := _crew_view(older, newer, id, n, t)
					if look == Vector2.INF:  # unbesetzt hängt das Rohr nach unten
						look = Vector2(node.rotation.y + PI / 2.0, -0.6)
					look.y = clampf(look.y, TRANSPORT_PITCH.x, TRANSPORT_PITCH.y)
					Transport.aim(node, n, look, func(aim: float) -> float: return flak_turn(TRANSPORT, n, aim))
	_hang_boats(newer, boats)
	if view.water != null:
		view.water.keep_dry(boats)


## Beiboote am Kreuzer folgen dem gezeichneten Schiff statt den Wellen; ihre Taue sieht man nur, solange sie hängen.
func _hang_boats(newer: Dictionary, boats: Array[Node3D]) -> void:
	for id: int in level.davits:
		var davit: Dictionary = level.davits[id]
		if not _vehicles.has(davit.ship):
			continue
		var ship: Node3D = _vehicles[davit.ship]
		var now: Dictionary = newer.vehicles.get(id, {})
		var base: Dictionary = newer.vehicles.get(davit.ship, {})
		# Beide Lagen können aus verschiedenen Snapshots stammen, sicher zeigt es nur die Höhe.
		var hangs: bool = not now.is_empty() and not base.is_empty() and now.alive and base.alive and now.pos.y > LevelData.DAVIT_HEIGHT - 0.05 \
			and (base.pos + (davit.at as Vector3).rotated(Vector3.UP, base.yaw)).distance_to(now.pos) < 3.0
		(ship.get_node("Falls%d" % id) as Node3D).visible = hangs
		if hangs and _vehicles.has(id):
			var node: Node3D = _vehicles[id]
			node.position = ship.position + (davit.at as Vector3).rotated(Vector3.UP, ship.rotation.y)
			node.rotation = Vector3(0, ship.rotation.y + davit.yaw, 0)
			boats.erase(node)


## Höhe über Boden, Dach oder Wasser
func air_height(at: Vector3) -> float:
	return maxf(0.0, at.y - maxf(0.0, level.surface(at.x, at.z)))


## 1 = steht auf dem Boden oder einem Deck, 0 = fliegt.
func plane_stance(at: Vector3) -> float:
	return clampf(1.0 - (at.y - maxf(0.0, level.height(at.x, at.z))) / 1.5, 0.0, 1.0)


## Verlassen in der Luft: Rotor und Propeller drehen im Sturz weiter.
func _aloft(v: Dictionary) -> bool:
	return v.alive and v.pos.y > maxf(0.0, level.surface(v.pos.x, v.pos.z)) + 1.0


## Blickrichtung (yaw, pitch) des Insassen auf einem Platz, ohne ihn Vector2.INF.
func _crew_view(older: Dictionary, newer: Dictionary, vehicle: int, seat: int, t: float) -> Vector2:
	if me.in_vehicle and me.vehicle == vehicle and me.seat == seat:
		return Vector2(yaw, pitch)
	for id: int in newer.entities:
		var e: Dictionary = newer.entities[id]
		if e.seated and e.vehicle == vehicle and e.seat == seat:
			var a: Dictionary = older.entities.get(id, e)
			return Vector2(lerp_angle(a.yaw, e.yaw, t), lerpf(a.pitch, e.pitch, t))
	return Vector2.INF


## Das Wrack folgt dem Bit des Servers: Es erscheint auch für Spieler, die erst später beitreten,
## und sinkt ein, sobald der Server es entfernt hat.
## Bis dahin liegt es, wo der Server es fallen, liegen oder untergehen lässt.
func _sync_wreck(id: int, node: Node3D, wreck: bool, kind: int) -> void:
	var w: Dictionary = _wreck_of.get(id, {})
	if wreck and w.is_empty():
		_wreck_of[id] = _leave_wreck(node, kind == 1)
	elif wreck and w.t > 1.5:
		(w.node as Node3D).transform = node.transform
	elif not wreck and not w.is_empty():
		_wreck_of.erase(id)
		w.t = minf(w.t, 1.5)


## Zerstörtes Fahrzeug: Kopie des Modells, verkohlt; beim Panzer fliegt der Turm ab und landet daneben.
## Das Wrack brennt WRECK_TIME Sekunden, sinkt zuletzt ein und verschwindet.
func _leave_wreck(node: Node3D, loses_turret: bool) -> Dictionary:
	var wreck := node.duplicate() as Node3D
	add_child(wreck)
	wreck.global_transform = node.global_transform
	wreck.visible = true
	for part: MeshInstance3D in wreck.find_children("*", "MeshInstance3D", true, false):
		part.material_overlay = null  # Umriss des Panzers
	var burnt := StandardMaterial3D.new()
	burnt.albedo_color = Color(0.1, 0.095, 0.09)
	burnt.roughness = 1.0
	_char(wreck, burnt)
	var body: Node3D = wreck.get_node("Body")
	var turret := body.get_node_or_null("Turret") as Node3D if loses_turret else null
	if turret != null:
		var start := turret.global_transform
		body.remove_child(turret)
		wreck.add_child(turret)
		turret.global_transform = start
		var away := Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0)).normalized()
		var from := turret.position
		var to := Vector3(from.x, 0.25, from.z) + away * randf_range(4.0, 5.2)
		var tumble := Vector3(randf_range(0.5, 1.3) * signf(randf() - 0.5), randf_range(-2.0, 2.0), randf_range(0.3, 0.9))
		var spin := turret.rotation
		var tw := create_tween()
		tw.tween_method(func(k: float) -> void:
			if is_instance_valid(turret):
				turret.position = from.lerp(to, k) + Vector3.UP * sin(k * PI) * 4.5
				turret.rotation = spin + tumble * k, 0.0, 1.0, 1.1).set_trans(Tween.TRANS_LINEAR)
	var rec := {"node": wreck, "turret": turret, "t": WRECK_TIME + 2.0, "puff": 0.0}
	_wrecks.append(rec)
	return rec


static func _char(n: Node, mat: Material) -> void:
	if n is MeshInstance3D:
		(n as MeshInstance3D).material_override = mat
	for c in n.get_children():
		_char(c, mat)


func _clear_wrecks() -> void:
	for w: Dictionary in _wrecks:
		w.node.queue_free()
	_wrecks.clear()
	_wreck_of.clear()


func _update_wrecks(delta: float) -> void:
	for w: Dictionary in _wrecks.duplicate():
		var node: Node3D = w.node
		w.t -= delta
		if w.t <= 0.0:
			node.queue_free()
			_wrecks.erase(w)
			continue
		if w.t < 1.5:
			node.position.y -= delta * 1.2
		w.puff -= delta
		if w.puff > 0.0 or w.t < 1.0:
			continue
		var strong: bool = w.t > WRECK_TIME * 0.4
		w.puff = 0.12 if strong else 0.25
		var at := node.global_transform * Vector3(randf_range(-0.8, 0.8), 1.4, randf_range(-1.2, 1.2))
		if view.water != null and at.y < 0.2:
			continue  # untergegangen
		_burst(at, 1.6 if strong else 1.1, "soot", 2.4, 2.2)
		if strong:
			_burst(at, 0.6, "fire", 0.4, 1.6)
		var turret := w.turret as Node3D
		if is_instance_valid(turret) and randf() < 0.4:
			_burst(turret.global_position + Vector3.UP * 0.5, 0.7, "haze", 1.6, 1.4)


## Ab halber Kraft raucht ein Fahrzeug, unter einem Viertel dichter, dunkel und mit Flammen.
func _smoke_vehicle(id: int, v: Dictionary, delta: float) -> void:
	if not v.alive or v.hp > 50:
		return
	_vehicle_smoke[id] = float(_vehicle_smoke.get(id, 0.0)) - delta
	if _vehicle_smoke[id] > 0.0:
		return
	var critical: bool = v.hp <= 25
	_vehicle_smoke[id] = 0.14 if critical else 0.3
	var node: Node3D = _vehicles[id]
	var at := node.global_transform * Vector3(randf_range(-0.4, 0.4), 1.7, 1.3)
	_burst(at, 1.5 if critical else 0.9, "soot" if critical else "haze", 2.0, 1.8)
	if critical:
		_burst(at, 0.45, "fire", 0.35, 1.5)


func _update_devices(_delta: float) -> void:
	var br := _bracket()
	var newer: Dictionary = br[1].devices
	for id: int in newer:
		var b: Dictionary = newer[id]
		var rec: Dictionary = _devices.get(id, {})
		if rec.is_empty() or rec.type != b.type:
			if not rec.is_empty():
				rec.node.queue_free()
			var node := Models.device(b.type, b.foe)
			add_child(node)
			node.position = b.pos
			rec = {"node": node, "type": b.type, "shift": Vector3.ZERO, "size": 1.0, "age": 0.0}
			if b.type == DEV_ROCKET:
				_leave_tube(rec, b.pos)
			elif b.type == DEV_SHELL:
				_leave_turret(rec, b.pos)
			elif b.type == DEV_FLARE and br[0].devices.has(id):
				# Brannte schon, bevor wir dazukamen: Nach 2 s steht sie 25,6 m hoch und sinkt dann 1,1 m/s.
				rec.age = clampf(2.0 + (level.surface(b.pos.x, b.pos.z) + 25.6 - b.pos.y) / 1.1, 2.0, 25.0)
			_devices[id] = rec
			sound.on_device(b.type, b.pos)
		var node: Node3D = rec.node
		rec.age += _delta
		var pair := _samples("devices", id, br[0], br[1])
		var to: Vector3 = _lerp_pos(pair[0].pos, pair[1].pos, pair[2]) + rec.shift
		rec.shift *= exp(-_delta * 6.0)
		rec.size = lerpf(1.0, rec.size, exp(-_delta * 10.0))
		if (b.type in [DEV_ROCKET, DEV_BOMB, DEV_SHELL, DEV_MORTAR]) and node.position.distance_to(to) > 0.05:
			# Raketen, Bomben und Schiffsgranaten zeigen in Flugrichtung.
			var way := to - node.position
			node.look_at_from_position(to, to + way, Vector3.RIGHT if absf(way.normalized().y) > 0.99 else Vector3.UP)
			node.scale = Vector3.ONE * rec.size
			if b.type == DEV_ROCKET and camera.position.distance_to(to) > 3.0:
				_burst(to, 0.35, "haze", 0.5)
			elif b.type == DEV_SHELL:
				_burst(to, 0.3, "smoke", 0.8)
			elif b.type == DEV_MORTAR:
				_burst(to, 0.14, "haze", 0.4)
		node.position = to
		if b.type == DEV_CLOUD:
			node.scale = Vector3.ONE * move_toward(node.scale.x, 1.0, _delta * 0.8)
	for id: int in _devices.keys():
		if not newer.has(id):
			_devices[id].node.queue_free()
			_devices.erase(id)


## Taschenlampen und Leuchtraketen; im Fahrzeug scheint die Lampe von seinem Bug.
func _update_lights() -> void:
	if not level.night or _map_open:
		_lights.dark()
		return
	var others: Array[Transform3D] = []
	for id: int in latest.entities:
		var e: Dictionary = latest.entities[id]
		if e.lamp and id != my_id and _soldiers.has(id):
			var node: Node3D = _soldiers[id].node
			var drop := 1.0 if e.prone else 0.5 if e.crouching else 0.0
			others.append(_lamp_at(node.position + Vector3(0, 1.35 - drop, 0), node.rotation.y, e.pitch, e.vehicle if e.seated else -1))
	var own: Variant = null
	if lamp and alive():
		own = _lamp_at(camera.position, yaw, pitch, me.vehicle) if me.in_vehicle else camera.global_transform.translated_local(Vector3(-0.25, -0.2, -0.1))
	var flares := []
	for rec: Dictionary in _devices.values():
		if rec.type == DEV_FLARE:
			flares.append([rec.node.position, rec.age])
	_lights.mounted(not me.in_vehicle and slot == 0 and Kit.number(me.kit, Kit.SIDE) == Kit.TORCH)
	_lights.show_lights(camera.position, own, others, flares)


func _lamp_at(at: Vector3, heading: float, tilt: float, vehicle: int) -> Transform3D:
	var turn := Basis.from_euler(Vector3(tilt, heading, 0))
	if vehicle >= 0 and _vehicles.has(vehicle):
		at = (_vehicles[vehicle] as Node3D).position + Vector3(0, 1.6, 0)
		return Transform3D(turn, at - turn.z * 4.0)
	return Transform3D(turn, at - turn.z * 0.45)


## Der Server startet Raketen vor dem Auge; gezeigt wird der Start an der Mündung des Werfers.
func _leave_tube(rec: Dictionary, start: Vector3) -> void:
	var tip := Vector3.INF
	if me.alive and me.cls == 3 and slot == 3 and camera.position.distance_to(start) < 2.5:
		tip = camera.global_transform * (Models.gun_position(0.0, 0.0) + Models.muzzle_offset(3, 3))
		rec.node.rotation = Vector3(pitch, yaw, 0)
		# Wie die Waffe vor dem Auge verkleinert, wächst sie im Flug auf ihr echtes Maß.
		rec.size = Models.VIEW_SCALE * 0.75
		rec.node.scale = Vector3.ONE * rec.size
	else:
		for id: int in _soldiers:
			var other: Dictionary = _soldiers[id]
			if id != my_id and other.cls == 3 and other.slot == 3 and other.node.position.distance_to(start) < 3.0:
				tip = other.node.transform * (Models.LAUNCHER_AT + Models.LAUNCHER_TIP * Models.LAUNCHER_SIZE)
				rec.node.rotation.y = other.node.rotation.y
	if tip != Vector3.INF:
		rec.shift = tip - start
		rec.node.position = tip


## Schiffsgranaten beginnen auf der Bahn durch die Turmmitte; gezeigt wird der Start an einem der beiden Rohre.
func _leave_turret(rec: Dictionary, start: Vector3) -> void:
	for id: int in _vehicles:
		if latest.vehicles.get(id, {}).get("type", -1) != 8:
			continue
		var barrel: Array = Barrels.of_vehicle(_vehicles[id], 8, true, 0, start)
		var tip: Vector3 = (barrel[0] as Node3D).global_transform * (barrel[1] as Vector3)
		if tip.distance_to(start) < SHELL_NEAR:
			rec.shift = tip - start
			rec.node.position = tip
			return


func vehicle_position(id: int) -> Vector3:
	return Vector3.INF if not _vehicles.has(id) else (_vehicles[id] as Node3D).position


## Kurs, auf den die Schräglage ein Flugzeug zieht, für den Ring vor der Nase.
func vehicle_turn(id: int) -> float:
	var ride: Node3D = _vehicles.get(id)
	return yaw if ride == null else ride.rotation.y + ride.rotation.z


## Ursprung und Richtung, mit denen der Server aus dem Fahrzeug bzw. Sitz schießt.
func aim_ray() -> Array:
	var v := my_vehicle()
	if v.is_empty():
		return [camera.position, dir_from(yaw, pitch)]
	var origin := vehicle_position(me.vehicle)
	if origin == Vector3.INF:
		origin = v.pos
	if v.type == 0 and me.seat == 1:
		return [origin + BOAT_GUN.rotated(Vector3.UP, v.yaw), dir_from(yaw, clampf(pitch, -0.5, 1.0))]
	if door_gun(v.type, me.seat):
		var ride: Node3D = _vehicles.get(me.vehicle)
		var lies := ride.transform if ride != null else Transform3D(Basis.from_euler(Vector3(v.pitch, v.yaw, v.roll)), v.pos)
		return [_door_pivot(lies, me.seat), dir_from(yaw, clampf(pitch, TRANSPORT_PITCH.x, TRANSPORT_PITCH.y))]
	if deck_flak(v.type, me.seat):
		var mount: Vector3 = CRUISER_AA[me.seat - 1] + Vector3(0, CRUISER_AA_GUN_Y, 0)
		return [origin + mount.rotated(Vector3.UP, v.yaw), dir_from(yaw, clampf(pitch, CRUISER_AA_PITCH.x, CRUISER_AA_PITCH.y))]
	if me.seat != 0:
		return [me.pos + Vector3(0, EYE - 0.55, 0), dir_from(yaw, pitch)]
	var dir := dir_from(yaw, pitch)
	if v.type == 1:
		dir = dir_from(v.turret, clampf(pitch, -0.2, 0.45))
	elif v.type == FLAK:
		dir = dir_from(v.turret, clampf(pitch, -0.12, 1.4))
	elif v.type == MG:
		dir = dir_from(yaw, clampf(pitch, MG_ARC.x, MG_ARC.y))
	elif v.type == CRUISER:
		dir = dir_from(yaw, clampf(pitch, -0.6, 0.3))
	elif v.type >= CANNON:
		dir = dir_from(v.turret, v.pitch)
	elif v.type == 3:
		dir = dir_from(v.yaw, v.pitch)
	return [origin + Vector3(0, MUZZLE_HEIGHT[v.type], 0), dir]


## Abstand zum Einsteigen wie Vehicle::reach_from im Server: beim Kreuzer zum Steuerstand.
func reach_from(v: Dictionary, at: Vector2) -> float:
	if v.type == CRUISER:
		var helm: Vector3 = v.pos + CRUISER_HELM.rotated(Vector3.UP, v.yaw)
		return Vector2(helm.x - at.x, helm.z - at.y).length()
	return Vector2(v.pos.x - at.x, v.pos.z - at.y).length() - float(VEHICLE_RADIUS[v.type])


## So weit vor der Mündung liegt das Fadenkreuz. Die Kamera steht neben dem Geschütz, auf nahe
## Ziele zeigt es deshalb nur richtig, wenn es in deren Entfernung liegt.
func _find_aim_range(otherwise := AIM_RANGE) -> float:
	var nearest := otherwise
	var hit := false
	var ray := aim_ray()
	var targets: Array = []
	for e: Dictionary in latest.entities.values():
		if e.foe and e.alive and not e.seated:
			targets.append([e.pos + Vector3(0, 0.9, 0), 1.3])
	for id: int in latest.vehicles:
		var v: Dictionary = latest.vehicles[id]
		if v.alive and v.type != TRANSPORT and (enemy_vehicle(v) or v.driver == 0 and id != me.vehicle):  # auch leere lassen sich zerstören
			targets.append([v.pos + Vector3(0, 1.2, 0), VEHICLE_RADIUS[v.type] + 1.0])
	for target: Array in targets:
		var way: Vector3 = target[0] - ray[0]
		var along: float = way.dot(ray[1])
		if along > 2.0 and (along < nearest or not hit) and way.distance_to(ray[1] * along) < target[1]:
			nearest = along
			hit = true
	return nearest


## Entfernung, in der die Schüsse des Hubschraubers wirklich einschlagen: Ziel, Boden, Wand oder Wasser. Das MG sitzt weit unter
## der Kamera, nur dort zeigt das Fadenkreuz auf die richtige Stelle.
func _impact_range() -> float:
	var ray := aim_ray()
	var from: Vector3 = ray[0]
	var dir: Vector3 = ray[1]
	var far := HELI_RANGE
	if dir.y < 0.0 and from.y > 0.0:
		far = minf(far, from.y / -dir.y)
	far = level.shot_reach(from, dir, far)
	return maxf(4.0, minf(_find_aim_range(far), far))


## Beim Blick nach oben rückt das Heck in die Blicklinie, dann hängt er noch tiefer.
static func heli_below(look: float, zoomed: float) -> float:
	return lerpf(HELI_BELOW.x, HELI_BELOW.y, clampf(inverse_lerp(ZOOM_NEAR, 1.0, zoomed), 0.0, 1.0)) + 10.0 * maxf(0.0, sin(look))


## Hinter dem Richtschützen; vor Wänden und Gelände rückt die Kamera näher heran.
func _gunner_camera(center: Vector3, behind: Vector3) -> void:
	var offset := behind * Vector3(1, 1, maxf(_zoomed, ZOOM_NEAR_GUN))
	var top := center + Vector3(0, offset.y, 0)
	camera.position = _clear_spot(top, top + Basis(Vector3.UP, yaw) * Vector3(offset.x, 0, offset.z))
	camera.rotation = Vector3(pitch, yaw, 0)


## Der Punkt am weitesten auf dem Weg von `from` nach `to`, vor dem weder Wand noch Gelände liegt.
func _clear_spot(from: Vector3, to: Vector3) -> Vector3:
	var margin := (to - from).normalized() * 0.25
	for i in range(10, 0, -1):
		var at := from.lerp(to, i / 10.0)
		if at.y > level.height(at.x, at.z) + 0.3 and level.line_of_sight(from, at + margin):
			return at
	return from


## Steuert die eigene Figur gerade ein Flugzeug?
func flying() -> bool:
	return my_vehicle().get("type", -1) == 3


## Fest am Flugzeug: immer derselbe Winkel von hinten oben, im Steig- wie im Sinkflug.
func _plane_camera(delta: float) -> void:
	var plane: Node3D = _vehicles[me.vehicle]
	var heading := plane.rotation.y
	# Die Maus gibt nur die Richtung vor; weiter als hier darf sie dem Flugzeug nicht vorauseilen.
	pitch = clampf(pitch, -PLANE_PITCH, PLANE_PITCH)
	if Settings.plane_levels:  # sonst zählt nur die Bewegung der Maus, nicht ihre Richtung
		yaw = wrapf(heading + clampf(wrapf(yaw - heading, -PI, PI), -PLANE_LEAD, PLANE_LEAD), -PI, PI)
	var turn := 1.0 if _plane_look == Vector2.INF else minf(1.0, delta * 12.0)
	_plane_look = Vector2(lerp_angle(_plane_look.x, plane.rotation.x, turn), lerp_angle(_plane_look.y, heading, turn)) if turn < 1.0 else Vector2(plane.rotation.x, heading)
	var at := plane.position + Basis.from_euler(Vector3(_plane_look.x, _plane_look.y, 0)) * PLANE_CAM * _zoomed
	at.y = maxf(at.y, maxf(level.height(at.x, at.z), level.water(at.x, at.z)) + 2.0)
	# Im Hangar darf sie nicht in der Wand stecken.
	camera.position = _clear_spot(plane.position + Vector3(0, 2.6, 0), at)
	camera.rotation = Vector3(_plane_look.x + PLANE_TILT, _plane_look.y, 0)


static func dir_from(y: float, p: float) -> Vector3:
	return Vector3(-sin(y) * cos(p), sin(p), -cos(y) * cos(p))


## Ausfall bestätigen, Karte öffnen und schließen, Maus freigeben.
func _update_deploy(delta: float) -> void:
	var goal := spawn_choice - first_goal()
	if me.alive or (goal >= 0 and (not goal_done(goal) or goal_contested(goal))):
		spawn_choice = 0
	var holding: bool = autopilot == null and down() and latest.tickets > 0 and not hud.menu_open and Bindings.held("jump")
	if not holding:
		confirm_hold = 0.0
	elif confirm_hold < CONFIRM_SECS:
		confirm_hold += delta
		if confirm_hold >= CONFIRM_SECS:
			press("confirm")
	overview = overview and playing() and alive()
	_open_map(deploying() or overview)
	picking_team = picking_team and _map_open


func _open_map(open: bool) -> void:
	if open == _map_open:
		return
	_map_open = open
	view.show_from_above(_map_open)
	view.clouds.visible = not _map_open and level.weather != LevelData.Weather.FOG
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL if _map_open else Camera3D.PROJECTION_PERSPECTIVE
	if autopilot == null and not force_captured:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _map_open or hud.menu_open else Input.MOUSE_MODE_CAPTURED


## Ganze Map senkrecht von oben, Norden (-z) oben.
func _map_camera() -> void:
	var window := get_viewport().get_visible_rect().size
	var width := level.xmax - level.xmin
	var depth := level.zmax - level.zmin
	# Rechts stehen die Klassenkarten.
	var panel := Hud.CLASS_PANEL
	camera.size = maxf(depth * 1.25, width * 1.08 * window.y / (window.x - panel))
	# Etwas nach unten gerückt, damit die Zielleiste oben nichts verdeckt.
	camera.position = Vector3((level.xmin + level.xmax) / 2.0 + panel / 2.0 * camera.size / window.y, 200.0, (level.zmin + level.zmax) / 2.0 - camera.size * 0.03)
	camera.rotation = Vector3(-PI / 2.0, 0, 0)


func _update_camera(delta: float) -> void:
	_smooth *= exp(-delta * 12.0)
	_recoil = move_toward(_recoil, 0.0, delta * 0.6)
	kick *= exp(-delta * KICK_CALM)
	_zoomed = lerpf(zoom, _zoomed, exp(-delta * 12.0))
	var mine: Dictionary = latest.entities.get(my_id, {})
	var v := my_vehicle()
	var fov := Settings.fov
	if (me.in_vehicle and not rides_armed()) or not me.alive or slot > 1 or (slot == 0 and gun_effect().fov > 0.0):
		ads_blend = 0.0
	else:
		ads_blend = move_toward(ads_blend, 1.0 if _aiming else 0.0, delta * 6.0 / (gun_effect().ads if slot == 0 else 1.0))
	gun.visible = false
	_turn_along()
	_update_swim_arms(delta)
	if _map_open:
		_map_camera()
		return
	if not flying():
		if _plane_look != Vector2.INF and not Settings.plane_levels:
			yaw = _plane_look.y  # Nach dem Absprung geht der Blick in Flugrichtung weiter.
		_plane_look = Vector2.INF
	if flying() and _vehicles.has(me.vehicle):
		_plane_camera(delta)
		aim_range = AIM_RANGE
	elif rides_ego() and _vehicles.has(me.vehicle):
		sway = Vector2.ZERO
		camera.position = _ride_eye(_vehicles[me.vehicle], v.type)
		camera.rotation = Vector3(pitch + kick.y, yaw + kick.x, 0)
		if seat_armed():
			fov = _hold_gun()
	elif not v.is_empty():
		var center := vehicle_position(me.vehicle)
		if center == Vector3.INF:
			center = v.pos
		if door_gun(v.type, me.seat):  # den Standort bestimmt _inside_camera
			pitch = clampf(pitch, TRANSPORT_PITCH.x, TRANSPORT_PITCH.y)
			camera.rotation = Vector3(pitch, yaw, 0)
			aim_range = 1.0 / lerpf(1.0 / aim_range, 1.0 / _find_aim_range(level.shot_reach(aim_ray()[0], aim_ray()[1], 240.0)), minf(1.0, delta * 15.0))
		elif deck_flak(v.type, me.seat):
			pitch = clampf(pitch, CRUISER_AA_PITCH.x, CRUISER_AA_PITCH.y)
			_gunner_camera(center + CRUISER_AA[me.seat - 1].rotated(Vector3.UP, v.yaw), CRUISER_AA_CAM * Vector3(-1.0 if me.seat == 1 else 1.0, 1, 1))
			aim_range = 1.0 / lerpf(1.0 / aim_range, 1.0 / _find_aim_range(), minf(1.0, delta * 15.0))
		elif v.type == CRUISER:
			# Kapitän: hoch über dem Schiff, hinter dem Fadenkreuz; beide Türme richten sich auf dessen Ziel.
			# Die Kamera liegt auf dem Zielstrahl des Servers; flacher als 0,3 bleibt sie über dem Deck.
			pitch = clampf(pitch, -0.6, 0.3)
			camera.position = center + Vector3(0, CRUISER_EYE, 0) - dir_from(yaw, pitch) * minf(34.0 * _zoomed, 34.0 * sin(0.3) / maxf(sin(pitch), 0.01))
			camera.rotation = Vector3(pitch, yaw, 0)
			aim_range = AIM_RANGE
			naval.update(level, center, v.yaw, [v.turret, v.turret + v.roll * 2.0 + PI], CRUISER_EYE, yaw, pitch, delta, latest.devices.values().any(func(d: Dictionary) -> bool: return d.type == DEV_SHELL), _naval_targets())
		elif not mobile(v.type):
			if v.type == MG:
				pitch = clampf(pitch, MG_ARC.x, MG_ARC.y)
			_gunner_camera(center, GUNNER_CAM[v.type])
			aim_range = 1.0 / lerpf(1.0 / aim_range, 1.0 / _find_aim_range(), minf(1.0, delta * 15.0))
		else:
			if tank_optic() and me.seat == 0:  # Das Rohr hebt und senkt sich nur so weit.
				pitch = clampf(pitch, -0.2, 0.45)
			var dir := dir_from(yaw, pitch)
			var over := center + Vector3(0, [3.6, 4.4, 4.1][v.type], 0)
			var at: Vector3 = over - dir * float(VEHICLE_CAM[v.type]) * _zoomed
			if v.type == 2:  # quer zum Blick versetzt, damit er auch beim Schuss nach unten nicht ins Bild steigt
				at += dir_from(yaw, pitch + PI / 2.0) * heli_below(pitch, _zoomed) - Vector3(0, 4.1, 0)
			at.y = maxf(at.y, maxf(level.height(at.x, at.z), level.water(at.x, at.z) + view.swell(at)) + 1.0)
			# Vor Häusern und Felsen rückt sie näher heran, statt darin zu stecken.
			camera.position = _clear_spot(over, at)
			camera.rotation = Vector3(pitch, yaw, 0)
			aim_range = AIM_RANGE
			if v.type == 2:
				_impact_t -= delta
				if _impact_t <= 0.0:  # zehnmal je Sekunde reicht, dazwischen läuft es weich nach
					_impact_t = 0.1
					_impact = _impact_range()
				_impact_shown = 1.0 / lerpf(1.0 / _impact_shown, 1.0 / _impact, minf(1.0, delta * 15.0))
				aim_range = _impact_shown
	elif me.alive:
		_orbit = 0.0
		var p := _prev_pred.lerp(_pred, Engine.get_physics_interpolation_fraction()) + _smooth
		var feet := lerpf(_prev_feet, _feet, Engine.get_physics_interpolation_fraction())
		_eye = move_toward(_eye, 0.45 if me.prone else 1.05 if me.crouching or _ducks_through(p, feet) else EYE, delta * 5.0)
		_update_sway(delta)
		_step_offset *= exp(-delta * 14.0)
		camera.position = Vector3(p.x, feet + _eye + _step_offset, p.y)
		if swimming():
			camera.position.y += view.swell(camera.position)
		camera.rotation = Vector3(pitch + sway.y + kick.y, yaw + sway.x + kick.x, 0)
		if _chutes.has(my_id):
			_chutes[my_id].position = Vector3(p.x, feet, p.y)
			_chutes[my_id].rotation.y = yaw
		fov = _hold_gun()
	else:
		# Gefallen: Umschauen um die eigene liegende Figur. Die Kamera fährt aus ihr heraus nach hinten.
		if _orbit == 0.0:
			pitch = minf(pitch, FALLEN_PITCH)
		_orbit = move_toward(_orbit, 1.0, delta * 1.6)
		var over: Vector3 = mine.get("pos", me.pos) + Vector3(0, 1.1, 0)
		camera.position = _clear_spot(over, over - dir_from(yaw, pitch) * lerpf(0.6, FALLEN_CAM, smoothstep(0.0, 1.0, _orbit)))
		camera.rotation = Vector3(pitch, yaw, 0)
	if inside_view():
		_inside_camera(v.type)
	_magnified = lerpf(OPTIC_POWERS[optic], _magnified, exp(-delta * 14.0)) if tank_optic() else 1.0
	if tank_optic():  # Die Vergrößerung der Optik hängt nicht am eingestellten Sichtfeld.
		fov = Settings.FOV
	if _magnified > 1.0:
		fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(fov) / 2.0) / _magnified))
	camera.fov = fov


## Im Transportflugzeug dreht sich der Blick mit dem Rumpf: Es fliegt eine stete Kurve um die Basis.
func _turn_along() -> void:
	var ride: Node3D = _vehicles.get(me.vehicle) if alive() and me.in_vehicle else null
	if ride == null or my_vehicle().get("type", -1) != TRANSPORT or replay != null:
		return
	yaw = wrapf(yaw + angle_difference(_ride_yaw, ride.rotation.y), -PI, PI)
	_ride_yaw = ride.rotation.y


## Zeigt die Waffe aus der eigenen Sicht und liefert den Bildwinkel.
func _hold_gun() -> float:
	_show_gun(me.gun if slot == 0 else me.cls, slot, me.kit if slot == 0 else 0)  # Ausrüstung bleibt die der Klasse
	var empty: bool = slot > 1 and GADGET_MAX[me.cls][slot - 2] > 0 and me.charges[slot - 2] == 0
	gun.visible = not scoped and not empty and not swimming()
	gun.position = Models.gun_position(ads_blend, _recoil)
	if gun.visible:
		var walking := (_pred - _prev_pred).length() / DT if me.alive and not me.in_vehicle else 0.0
		motion.update(gun, get_process_delta_time(), me.gun if slot == 0 else me.cls, slot, me.kit, me.reload, me.ammo, _gun_interval(), walking, ads_blend, me.reserve)
	return gun_effect().fov if scoped else lerpf(Settings.fov, Settings.aimed_fov(), ads_blend)


## Hitze des MGs, an dem man sitzt: 0 bis 1, negativ = überhitzt und gesperrt.
func mg_heat() -> float:
	var v := my_vehicle()
	if v.is_empty() or not v.type in [1, MG] or me.seat != 0:
		return 0.0
	return (me.bombs & 127) / 100.0 * (-1.0 if me.bombs & 128 else 1.0)


## Aus dem überhitzten eigenen MG steigt Dampf, bis es ausgekühlt ist.
func _steam(delta: float) -> void:
	_steam_t -= delta
	if mg_heat() >= 0.0 or not me.alive:
		_steam_t = -1.0
		return
	if _steam_t > 0.0:
		return
	if _steam_t <= -1.0:
		sound.hiss()
	_steam_t = 0.3
	var barrel := _barrel_of(my_id, false, camera.global_position)
	if not barrel.is_empty():
		_burst(_tip(barrel), 0.28, "haze", 0.9, 0.9)


## Sekunden zwischen zwei Schüssen der Waffe in der Hand.
func _gun_interval() -> float:
	return 1.0 / (GUN_BASE[me.gun][1] * gun_effect().rate) if slot == 0 else 0.18


## Wirft nach einem Schuss die Hülse aus, beim Repetiergewehr erst beim Durchladen.
func _eject(e: Dictionary, own: bool) -> void:
	var shooter: Dictionary = latest.entities.get(e.a, {})
	if highlights.showing() or not e.b in [0, SHOT_QUIET] or shooter.is_empty() or shooter.get("slot", 0) > 1:
		return
	if (me.gun if own else shooter.get("cls", 0)) == 1 and (slot if own else shooter.get("slot", 0)) == 0:
		_ejecting.append({"e": e, "own": own, "pos": shooter.pos, "t": 0.45})
	else:
		_throw_casing(e, own, shooter.pos)


## `pos` = Ort des Schützen beim Schuss; seitdem kann er weitergelaufen sein.
func _throw_casing(e: Dictionary, own: bool, pos: Vector3) -> void:
	var shooter: Dictionary = latest.entities.get(e.a, {})
	if shooter.is_empty() or not shooter.get("alive", false):
		return
	var pistol: bool = (slot if own else shooter.get("slot", 0)) == 1
	var cls: int = me.gun if own else clampi(shooter.get("cls", 0), 0, 3)
	var port: Vector3 = Casings.PORTS[4 if pistol else cls]
	if own:
		if not gun.visible or slot > 1 or me.in_vehicle and not rides_ego():
			return
		casings.eject(camera.global_transform * Transform3D(Basis.IDENTITY, gun.position + port * Models.VIEW_SCALE), Models.VIEW_SCALE, pistol or cls == 2, Vector3(_pred.x - _prev_pred.x, 0, _pred.y - _prev_pred.y) / DT, _feet)
	elif not shooter.get("seated", false) and camera.global_position.distance_to(e.from) < Casings.SEEN and e.from.distance_to(e.to) > 0.3:
		var hold := Basis.looking_at((e.to - e.from).normalized(), Vector3.UP if absf((e.to - e.from).normalized().y) < 0.99 else Vector3.RIGHT)
		casings.eject(Transform3D(hold, e.from + shooter.pos - pos + hold * Vector3(0.18, -0.16, -0.35)), 1.0, pistol or cls == 2, Vector3.ZERO, shooter.pos.y)


## Im Fenster oder im Sprung kurz davor: Kopf rechtzeitig einziehen.
func _ducks_through(at: Vector2, feet: float) -> bool:
	if not level.has_floors():
		return false
	if level.blocked(at.x, at.y, feet, LevelData.HALF):
		return true
	var ahead := at + (_pred - _prev_pred).normalized() * 0.7
	return _vy != 0.0 and level.blocked(ahead.x, ahead.y, feet, 0.2) and not level.blocked(ahead.x, ahead.y, feet, 0.2, LevelData.TUCK_HEIGHT)


## Wer im Scharfschützen-Zoom läuft, zielt unruhig; im Stehen beruhigt es sich wieder.
func _update_sway(delta: float) -> void:
	var speed := (_pred - _prev_pred).length() / DT if scoped and gun_effect().heavy else 0.0
	_sway_blend = move_toward(_sway_blend, clampf(speed / 1.2, 0.0, 1.0), delta * 3.0)
	_sway_t = fmod(_sway_t + delta * 5.5, TAU)
	sway = Vector2(sin(_sway_t), sin(_sway_t * 2.0 + 0.6)) * SWAY * _sway_blend


func _show_gun(cls: int, at_slot: int, kit: int) -> void:
	var key := (cls * 4 + at_slot) << 16 | kit
	if gun.get_child_count() > 0 and gun.get_meta("key", -1) == key:
		return
	for c in gun.get_children():
		gun.remove_child(c)
		c.queue_free()
	Models.weapon(gun, cls, Vector3.ZERO, true, at_slot, kit)
	gun.set_meta("key", key)


func _on_event(e: Dictionary) -> void:
	sound.on_event(e, self)
	match e.type:
		EV_SHOT:
			if not highlights.showing():
				stats.shots_seen += 1
			var from: Vector3 = e.from
			var heavy: bool = e.b == 1 or e.b == 3
			var own: bool = e.a == my_id and (not me.in_vehicle or rides_armed())
			if own:
				from = muzzle()
				motion.shot(slot)
				_recoil = 0.12 if me.gun == 1 and slot == 0 else 0.035
				if autopilot == null:
					var push: Vector2 = KICK[me.gun if slot == 0 else 4]
					kick += Vector2(randf_range(-push.x, push.x), push.y) * (0.5 if me.prone else 0.75 if me.crouching else 1.0) * (gun_effect().kick if slot == 0 else 1.0)
			_eject(e, own)
			var barrel: Array = [] if own else _barrel_of(e.a, heavy, from)
			if not barrel.is_empty():
				from = _tip(barrel)
				if _driven_by(e.a, 1) != null and heavy:
					_burst(from, 0.9, "fire", 0.12)
					_burst(from, 1.5, "haze", 0.7, 0.6)
			elif not own and from.y < 2.6:  # Schüsse vom Boot beginnen auf der Welle.
				from.y += view.swell(from)
			if not highlights.showing() and e.b != 3 and e.b != SHOT_MORTAR:
				sound.glass(view.shoot_glass(e.from, e.to))
			if e.b == 3:  # Schiffsgeschütz: Die Granate fliegt als Gerät, hier nur das Mündungsfeuer.
				var out: Vector3 = (e.to - e.from).normalized()
				if e.a == my_id and not highlights.showing():
					naval.shot(e.from, e.to)
				_burst(from, 2.4, "fire", 0.16)
				_burst(from + out * 2.0, 3.0, "haze", 1.1, 0.5)
				return
			if e.b == SHOT_MORTAR:  # Die Granate fliegt als Gerät.
				if e.a == my_id and not highlights.showing():
					naval.shot(e.from, e.to)
				_burst(e.from + Vector3(0, 0.5, 0), 0.7, "fire", 0.1)
				_burst(e.from + Vector3(0, 0.9, 0), 1.0, "haze", 0.8, 0.5)
				return
			if e.b != SHOT_QUIET or own:  # Mit Schalldämpfer sehen andere keine Leuchtspur.
				_tracer(from, e.to, heavy, own, barrel)
			if e.b == 2:  # Sprengwolke der Flak
				_burst(e.to, 1.1, "soot", 0.9, 0.4)
		EV_HIT:
			if e.b == my_id:
				hit_t = 0.22
				stats.hits += 1
				if e.a != my_id:
					damage_numbers.append({"at": e.to, "value": e.value, "head": e.head, "t": 0.0, "side": randf_range(-26.0, 26.0)})
					while damage_numbers.size() > 24:
						damage_numbers.pop_front()
			if e.a == my_id:
				damage_t = 1.2
				damage_from = e.from
		EV_VEHICLE_HIT:
			if e.b == my_id:
				if e.value > 0:
					hit_t = 0.22
				stats.hits += 1
				damage_numbers.append({"at": e.to, "value": e.value, "head": false, "vehicle": true, "t": 0.0, "side": randf_range(-26.0, 26.0)})
				while damage_numbers.size() > 24:
					damage_numbers.pop_front()
		EV_DEATH:
			if e.a == my_id:
				stats.deaths += 1
			if e.b == my_id:
				stats.kills += 1
				kill_t = 0.4
				_notice("skull", "%s ausgeschaltet" % display_name(e.a))
			var tool: String = hud.Icons.weapon_of(latest.entities.get(e.b, {}), latest.vehicles) if e.b != 0 and e.b != e.a else "skull"
			_report(0 if e.b == e.a else e.b, tool, e.a)
		EV_EXPLOSION:
			# `value` ist der Radius; über dem der Handgranate (5 m) wächst der Feuerball mit, bis gut doppelt so groß (Bombe, 15 m).
			var big := clampf(float(e.value) / 5.0, 1.0, 2.3)
			if e.value > 0 and not highlights.showing():  # Ohne Radius ist es nur Schein, etwa ein Wrack oder eine Rakete in der Übung.
				sound.glass(view.blast_glass(e.to, float(e.value) + 2.0))
				view.scar_roof(e.to, 4.0 if e.b == 3 else clampf(float(e.value) * 0.27, 1.2, 4.0))
			_burst(e.to, 3.2 * big, "fire", 0.45 * sqrt(big))
			_burst(e.to + Vector3(0, 1.0 * big, 0), 2.0 * big, "smoke", 0.8 * sqrt(big))
			if naval.mortar and e.a == my_id and e.b != 3:
				naval.hits.append({"at": e.to, "t": 0.0})
			if e.b == 3:
				if captain():
					naval.hits.append({"at": e.to, "t": 0.0})
				# Schiffsgranate: hohe Wolke aus Staub oder Gischt, damit der Schütze den Einschlag von weitem sieht
				var wet: bool = e.to.y < 1.5 and level.height(e.to.x, e.to.z) < level.water(e.to.x, e.to.z)
				var cloud := "spray" if wet else "blast"  # hell auf dem Wasser, dunkel auf Sand und Gras
				for puff: Array in [[Vector3(0, 1.5, 0), 7.0, 2.6], [Vector3(2.4, 2.5, 1.2), 5.5, 2.8], [Vector3(-2.6, 3.0, -1.0), 5.2, 2.7],
						[Vector3(0.6, 5.0, -0.8), 5.6, 3.0], [Vector3(-0.8, 8.0, 0.6), 4.6, 3.2]]:  # Ort, Radius, Dauer
					_burst(e.to + puff[0], puff[1], cloud, puff[2], puff[0].y * 0.15)
		EV_HEAL:
			stats.heals += 1
			if e.a == my_id:
				_notice("cross", "Team geheilt")
			_burst(e.from + Vector3(0, 0.5, 0), 9.0, "heal", 0.6)
		EV_LOCKER:
			if e.b == 1:
				_burst(e.from + Vector3(0, 1.0, 0), 1.2, "heal", 0.5)
			if e.a == my_id:
				_notice("cross" if e.b == 1 else "ammo", "Geheilt" if e.b == 1 else "Munition aufgefüllt")
		EV_REVIVE:
			_burst(e.from + Vector3(0, 0.6, 0), 1.6, "heal", 0.5)
			_report(e.a, "cross", e.b)
			if e.a == my_id:
				_notice("cross", "%s wiederbelebt" % display_name(e.b))
			if e.b == my_id:
				show_banner("Wiederbelebt von %s" % display_name(e.a))
		EV_REPAIR:
			stats.repairs += 1
			var tip: Vector3 = e.from.lerp(e.to, 0.45)
			if e.a == my_id:
				tip = muzzle()
			for i in 3:
				_burst(tip + Vector3(randf_range(-0.12, 0.12), randf_range(-0.1, 0.12), randf_range(-0.12, 0.12)), 0.06, "tracer", 0.18)
		EV_CAPTURE:
			stats.captures += int(e.b == 0)
			_capture_banner(e.a, e.b == 0)
		EV_MESSAGE:
			if e.a == my_id:
				show_banner(["", "Zu tief zum Aussteigen – näher ans Ufer", "Kein Nachschub mehr", "Alle Plätze belegt", "Noch gesperrt – erst das zugehörige Ziel erobern"][clampi(e.b, 0, 4)])


## Zeile rechts oben: `who` (0 niemand) mit `icon` gegen oder für `whom`.
func _report(who: int, icon: String, whom: int) -> void:
	feed.append({"who": display_name(who), "who_id": who, "icon": icon, "whom": display_name(whom), "whom_id": whom, "at": Time.get_ticks_msec()})
	while feed.size() > 5:
		feed.pop_front()


func _notice(icon: String, text: String) -> void:
	notices.append({"icon": icon, "text": text, "at": Time.get_ticks_msec()})
	while notices.size() > 3:
		notices.pop_front()


func display_name(id: int) -> String:
	if roster.has(id):
		return roster[id].name
	if id >= Net.FIRST_ALLY_ID:
		return "Miliz %d" % (id - Net.FIRST_ALLY_ID + 1)
	if id >= Net.FIRST_BOT_ID:
		return "Garde %d" % (id - Net.FIRST_BOT_ID + 1)
	return "Spieler %d" % id


func show_banner(text: String, color := Color(1.0, 0.92, 0.6)) -> void:
	banner = text
	banner_color = color
	banner_t = 3.5


## Gezeichnetes Fahrzeug dieser Art, das die Figur steuert, sonst null.
func _driven_by(id: int, kind: int) -> Node3D:
	for k: int in latest.get("vehicles", {}):
		var v: Dictionary = latest.vehicles[k]
		if v.type == kind and v.alive and v.driver == id and _vehicles.has(k):
			return _vehicles[k]
	return null


## Mündung der eigenen Waffe in der Welt.
func muzzle() -> Vector3:
	return camera.global_transform * (gun.position + Models.muzzle_offset(me.gun if slot == 0 else me.cls, slot, me.kit))


## Rohr, aus dem `id` gerade schießt, als [Knoten, Mündung darin]; leer, wenn es nicht zu sehen ist.
func _barrel_of(id: int, heavy: bool, from: Vector3) -> Array:
	var e: Dictionary = latest.entities.get(id, {})
	if e.is_empty():
		return []
	if e.seated and latest.vehicles.has(e.vehicle) and _vehicles.has(e.vehicle):
		var kind: int = latest.vehicles[e.vehicle].type
		if e.seat == gunner_seat(kind) or deck_flak(kind, e.seat):
			return Barrels.of_vehicle(_vehicles[e.vehicle], kind, heavy, stats.shots_seen, from, e.seat)
	var rec: Dictionary = _soldiers.get(id, {})
	if rec.is_empty() or not rec.node.visible:
		return []
	var held: Node3D = (rec.node.get_node("Body") as Models.SoldierRig).weapon
	return [] if held == null else Barrels.of_soldier(held, rec.cls, rec.slot, heavy, rec.kit)


static func _tip(barrel: Array) -> Vector3:
	return (barrel[0] as Node3D).global_transform * (barrel[1] as Vector3)


## Leuchtspur; die eigene (`own`) und die aus einem sichtbaren Rohr (`barrel`) bleiben an der Mündung,
## sonst überholt man sie im Laufen und Fahren.
func _tracer(from: Vector3, to: Vector3, heavy: bool, own := false, barrel: Array = []) -> void:
	if from.distance_to(to) < 0.3:
		return
	# Alle Leuchtspuren teilen sich einen Einheitsquader, der gestreckt wird.
	if _tracer_mesh == null:
		_tracer_mesh = BoxMesh.new()
		_tracer_mesh.size = Vector3.ONE
		_tracer_mesh.material = Models.material("tracer", true)
	var width := 0.16 if heavy else 0.025
	var mi := MeshInstance3D.new()
	mi.mesh = _tracer_mesh
	mi.transform = _stretch(from, to, width)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_effects.append({"node": mi, "t": 0.0, "life": 0.18 if heavy else 0.07, "size": 0.0, "own": own, "from": from, "to": to, "width": width, "barrel": barrel})


## Einheitsquader als Strich zwischen zwei Punkten.
static func _stretch(from: Vector3, to: Vector3, width: float) -> Transform3D:
	var span := to - from
	var length := span.length()
	var dir := span / length
	var up := Vector3.RIGHT if absf(dir.y) > 0.99 else Vector3.UP
	return Transform3D(Basis.looking_at(dir, up) * Basis.from_scale(Vector3(width, width, length)), from + span / 2.0)


func _burst(at: Vector3, radius: float, color: String, life: float, rise := 0.0, drift := Vector3.ZERO) -> void:
	_effects_seen += 1
	var mesh := SphereMesh.new()
	mesh.radius = 1.0
	mesh.height = 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = view.dimmed(color)
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = at
	mi.scale = Vector3.ONE * minf(0.1, radius)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_effects.append({"node": mi, "t": 0.0, "life": life, "size": radius, "alpha": mat.albedo_color.a, "rise": rise, "drift": drift})


func _update_effects(delta: float) -> void:
	motion.tick(delta)
	casings.update(delta)
	for i in range(_ejecting.size() - 1, -1, -1):
		_ejecting[i].t -= delta
		if _ejecting[i].t <= 0.0:
			_throw_casing(_ejecting[i].e, _ejecting[i].own, _ejecting[i].pos)
			_ejecting.remove_at(i)
	_steam(delta)
	for i in range(_effects.size() - 1, -1, -1):
		var fx: Dictionary = _effects[i]
		fx.t += delta
		var node: MeshInstance3D = fx.node
		if fx.t >= fx.life:
			node.queue_free()
			_effects.remove_at(i)
		elif fx.get("own", false):
			# Läuft man in den Treffpunkt hinein, bleibt der letzte Strich stehen.
			if alive() and (not me.in_vehicle or rides_ego()) and muzzle().distance_to(fx.to) > 0.3:
				node.transform = _stretch(muzzle(), fx.to, fx.width)
		elif not fx.get("barrel", []).is_empty():
			if is_instance_valid(fx.barrel[0]) and _tip(fx.barrel).distance_to(fx.to) > 0.3:
				node.transform = _stretch(_tip(fx.barrel), fx.to, fx.width)
		elif fx.size > 0.0:
			var k: float = fx.t / fx.life
			node.scale = Vector3.ONE * maxf(minf(0.1, fx.size), fx.size * sqrt(k))
			node.position += (fx.drift as Vector3 + Vector3(0, fx.rise, 0)) * delta
			var mat: StandardMaterial3D = (node.mesh as PrimitiveMesh).material
			mat.albedo_color.a = fx.alpha * (1.0 - k)


## Ziel, das für dieses Fahrzeug noch erobert werden muss, sonst -1. Neutral gesperrt wie im Server (`blue_holds`).
func vehicle_locked(id: int) -> int:
	var needs: int = level.vehicle_homes[id].needs
	return needs if needs >= 0 and goal_owner(needs) != 1 else -1


## Fahrzeug in Einstiegsreichweite (für den Hinweis), sonst -1.
## Schrank, vor dem man steht und auf den man sieht, sonst -1; einer, der gerade versorgt, geht vor.
## Gegenstück: use_locker in server/src/sim/gear.rs
func locker_in_reach() -> int:
	if not alive() or me.in_vehicle or vehicle_in_reach() >= 0:
		return -1
	var shut := -1
	for i in level.lockers.size():
		if LevelData.locker_serves(level.lockers[i], Vector3(_pred.x, _feet, _pred.y), yaw):
			if locker_open(i):
				return i
			shut = i
	return shut


## Gehört der Flugplatz oder Träger an dieser Stelle uns? Dort werden Jäger und Hubschrauber im Stand versorgt.
## Gegenstück: World::at_service im Server
func own_airfield(at: Vector3) -> bool:
	return level.airfields.any(func(f: Dictionary) -> bool:
		return LevelData.on_airfield(f, at) and (f.hq == level.team if f.hq >= 0 else goal_done(f.goal) and not goal_contested(f.goal)))


func locker_open(i: int) -> bool:
	if level.lockers[i].hq >= 0:
		return level.lockers[i].hq == level.team
	var goal: int = level.lockers[i].goal
	return goal_done(goal) and not goal_contested(goal)


## Nächste liegende Waffe in Reichweite zum Aufheben (wie PICKUP_REACH im Server), sonst -1.
func weapon_in_reach() -> int:
	if not alive() or me.in_vehicle:
		return -1
	var best := -1
	var nearest := 2.0
	for id: int in latest.devices:
		var d: Dictionary = latest.devices[id]
		if d.type < DEV_WEAPON or d.type >= DEV_WEAPON + 4:
			continue
		var gap := Vector2(d.pos.x - _pred.x, d.pos.z - _pred.y).length()
		if gap <= nearest and absf(d.pos.y - me.pos.y) < 2.0:
			best = id
			nearest = gap
	return best


func vehicle_in_reach() -> int:
	if not alive() or me.in_vehicle or diving():  # Im freien Fall öffnet die Taste den Schirm.
		return -1
	var best := -1
	var nearest := INF
	for id: int in latest.vehicles:
		var v: Dictionary = latest.vehicles[id]
		if not v.alive or v.type == TRANSPORT or latest.entities.get(v.driver, {}).get("foe", false):
			continue
		var d := reach_from(v, _pred)
		if d <= 2.2 and d < nearest and absf(v.pos.y - me.pos.y) < (1.5 if v.type == MG else 3.5):
			best = id
			nearest = d
	return best
