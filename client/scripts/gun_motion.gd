extends RefCounted
## Bewegt die Waffe in der eigenen Hand: Verschluss beim Schuss, Durchladen, Magazinwechsel, leichtes Wippen beim Gehen.
## Nur Anzeige; wie lange Nachladen und Schusspause dauern, sagt der Server.
## Die beweglichen Teile sind eigene Knoten im Modell (Verschluss, Magazin_Standard), siehe tools/blender/waffen.py.

const Kit := preload("res://scripts/kit.gd")
## Weg des Verschlusses nach hinten je Waffe, in Metern im Modell
const TRAVEL := {
	"sturmgewehr_stg44": 0.06, "sturmgewehr_m16": 0.02, "sturmgewehr_ak": 0.045,
	"scharfschuetzengewehr_k98": 0.085, "scharfschuetzengewehr_m40": 0.085, "scharfschuetzengewehr": 0.055,
	"maschinenpistole_mp40": 0.06, "karabiner_m1": 0.05, "karabiner_xm177": 0.02, "pistole": 0.042,
}
const BOLT_HEIGHT := 0.0075  # Achse, um die sich der Kammerstängel dreht
const BOLT_HEIGHT_MODERN := 0.0095  # AXIS in tools/split_bolt.py
const BOLT_TURN := 1.15
const BOLT_WAIT := 0.22  # so lange nach dem Schuss greift die Hand zum Kammerstängel
const BOLT_SECS := 0.62
## Repetiergewehre mit festem Magazin: Patronen kommen schräg von rechts oben in die offene Kammer, am Zielfernrohr vorbei.
## true = alle fünf am Ladestreifen, false = einzeln
const FROM_TOP := {"scharfschuetzengewehr_k98": true, "scharfschuetzengewehr_m40": false}
const ROUND := preload("res://models/waffen/patrone.glb")
const STRIP := preload("res://models/waffen/ladestreifen.glb")
const ROUNDS := 5
const ROUND_GAP := 0.0122
const STRIP_AT := 0.018  # so weit außen sitzt der angesetzte Ladestreifen
const CHAMBER := Vector3(0.003, 0.006, -0.072)
const CHAMBER_TILT := -0.95  # Richtung, aus der geladen wird, um den Lauf gedreht
const SLIDE_SECS := 0.09
const BOB := Vector2(0.007, 0.005)

var _since := 99.0
var _shot_slot := -1
var _left := 0.0
var _total := 0.0
var _step := 0.0
var _walk := 0.0


func shot(slot: int) -> void:
	_since = 0.0
	_shot_slot = slot


## Läuft in jedem Bild weiter, auch wenn die Waffe gerade nicht zu sehen ist.
func tick(delta: float) -> void:
	_since += delta


## Anteil 0…1 eines Abschnitts, weich an beiden Enden.
static func _ease(t: float, from: float, to: float) -> float:
	return smoothstep(from, to, t)


## Hin und zurück: 0 → 1 → 0.
static func _trip(t: float, from: float, top: float, back: float, to: float) -> float:
	return smoothstep(from, top, t) - smoothstep(back, to, t)


## `reload` = Restzeit vom Server, `ammo` = Schuss im Magazin, `interval` = Sekunden je Schuss, `speed` = Tempo zu Fuß, `calm` = 1 beim Zielen, `spare` = Ersatzmunition.
func update(gun: Node3D, delta: float, cls: int, slot: int, kit: int, reload: float, ammo: int, interval: float, speed: float, calm: float, spare := 255) -> void:
	if _shot_slot != slot:  # Der letzte Schuss kam aus der anderen Waffe.
		_since = 99.0
	if reload <= 0.0:
		_left = 0.0
		_total = 0.0
	else:
		_left = maxf(_left - delta, 0.0)
		# Der Server nennt Zehntelsekunden; dazwischen läuft die eigene Uhr.
		if _total == 0.0 or absf(_left - reload) > 0.25:
			_left = reload
		_total = maxf(_total, _left)
	_walk = lerpf(_walk, clampf(speed / 5.0, 0.0, 1.0), 1.0 - exp(-delta * 8.0))
	_step = fmod(_step + delta * (4.0 + speed * 1.3), TAU)
	if gun.get_child_count() == 0:
		return
	var body := gun.get_child(0) as Node3D
	var loading := 1.0 - _left / _total if _total > 0.0 else 0.0
	var bolt_action := slot == 0 and cls == 1
	var model: String = "pistole" if slot == 1 else Kit.part(cls, kit, Kit.MODEL).get("model", "") if slot == 0 else ""
	var plain_mag := body.find_child("Magazin_Standard", true, false) as Node3D
	var from_top: bool = FROM_TOP.has(model) and plain_mag != null  # Mit angebautem Magazin wird dieses gewechselt.
	# Schnelle Repetiergewehre laden auch schneller durch, damit die Bewegung vor dem nächsten Schuss fertig ist.
	var wait := minf(BOLT_WAIT, interval * 0.24)
	var cycle := clampf((_since - wait) / minf(BOLT_SECS, interval * 0.94 - wait), 0.0, 1.0) if bolt_action else 0.0

	# Haltung: beim Nachladen kippt die Waffe zur Seite, beim Durchladen nur wenig.
	var tilt := _trip(loading, 0.0, 0.15, 0.85, 1.0) if slot < 2 else 0.0
	var work := _trip(cycle, 0.0, 0.2, 0.8, 1.0)
	var sway := _walk * (1.0 - calm) * (1.0 - tilt)
	body.position = (Vector3(sin(_step) * BOB.x, -absf(cos(_step)) * BOB.y, 0.0) * sway + Vector3(-0.035, 0.035, -0.03) * tilt + Vector3(0, -0.006, 0.012) * work)
	# Wer von oben lädt, dreht die offene Kammer zu sich; sonst kippt der Magazinschacht herüber.
	var lean := Vector3(0.22, 0.75, 0.3) if from_top else Vector3(0.12, -0.18, -0.62)
	body.rotation = lean * tilt + Vector3(0.03, 0, -0.08) * work
	if slot > 1:
		return

	var pull := 0.0
	var turn := 0.0
	if bolt_action:
		turn = _trip(cycle, 0.0, 0.22, 0.78, 1.0)
		pull = _trip(cycle, 0.2, 0.45, 0.55, 0.8)
		if loading > 0.0 and from_top:  # Zum Laden steht die Kammer offen.
			turn = _trip(loading, 0.05, 0.14, 0.9, 0.97)
			pull = _trip(loading, 0.12, 0.22, 0.8, 0.91)
		elif loading > 0.0:  # Nach dem Magazinwechsel einmal durchladen.
			turn = _trip(loading, 0.68, 0.74, 0.91, 0.97)
			pull = _trip(loading, 0.73, 0.81, 0.84, 0.92)
	else:
		var span := minf(SLIDE_SECS, interval * 0.85)
		if _since < span:
			pull = _trip(_since / span, 0.0, 0.3, 0.4, 1.0)
		if loading > 0.0:
			pull = maxf(pull, _trip(loading, 0.74, 0.83, 0.85, 0.89))
		if slot == 1 and (ammo == 0 and _since > span * 0.3):  # leer: Der Schlitten bleibt hinten.
			pull = 1.0 - _ease(loading, 0.84, 0.88)
	var bolt := body.find_child("Verschluss", true, false) as Node3D
	if bolt != null:
		var axis := Vector3(0, BOLT_HEIGHT_MODERN if model == "scharfschuetzengewehr" else BOLT_HEIGHT, 0)
		var spin := Basis(Vector3.BACK, turn * BOLT_TURN)
		bolt.transform = Transform3D(spin, axis - spin * axis + Vector3(0, 0, pull * TRAVEL.get(model, 0.0)))

	if from_top:
		_feed(body, loading, FROM_TOP[model], clampi(mini(ROUNDS - ammo, spare), 1, ROUNDS))
		return
	# Magazin: altes fällt heraus, neues wird von unten eingeschoben.
	var magazine := plain_mag
	if magazine == null:
		magazine = body.find_child("Punkt_Magazin", true, false) as Node3D
	if magazine != null:
		if not magazine.has_meta("home"):
			magazine.set_meta("home", magazine.position)
		var out := _ease(loading, 0.16, 0.34) if loading < 0.42 else 1.0 - _ease(loading, 0.44, 0.66)
		magazine.position = magazine.get_meta("home") + Vector3(0, -0.42, 0.1) * out
		magazine.visible = out < 0.97


## Patronen von oben in die offene Kammer: am Ladestreifen angesetzt und hineingedrückt oder eine nach der anderen.
## `count` = so viele fehlen im Magazin.
static func _feed(body: Node3D, loading: float, strip: bool, count: int) -> void:
	var hand := body.find_child("Laden", false, false) as Node3D
	if loading <= 0.0:
		if hand != null:
			hand.visible = false
		return
	if hand == null:
		hand = Node3D.new()
		hand.name = "Laden"
		body.add_child(hand)
		hand.transform = Transform3D(Basis(Vector3.BACK, CHAMBER_TILT), CHAMBER)
		for k in ROUNDS:
			hand.add_child(ROUND.instantiate())
		if strip:
			hand.add_child(STRIP.instantiate())
		for part: GeometryInstance3D in hand.find_children("*", "GeometryInstance3D", true, false):
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			part.lod_bias = 100.0
	hand.visible = true
	var near := 0.2 * (1.0 - _ease(loading, 0.22, 0.36))
	var pushed := _ease(loading, 0.4, 0.6) * (count * ROUND_GAP + STRIP_AT)
	var beat := 0.525 / count
	for k in ROUNDS:
		var one := hand.get_child(k) as Node3D
		var from := 0.24 + k * beat
		var high := STRIP_AT + near + k * ROUND_GAP - pushed if strip else 0.17 * (1.0 - _ease(loading, from, from + minf(beat * 0.95, 0.2)))
		one.position = Vector3(0, maxf(high, 0.0), 0)
		one.visible = k < count and high > 0.001 and loading > (0.22 if strip else from)
	if strip:  # Der leere Streifen fliegt nach rechts oben weg.
		var off := _ease(loading, 0.63, 0.76)
		var clip := hand.get_child(ROUNDS) as Node3D
		clip.position = Vector3(0.05 * off, STRIP_AT + near + 0.3 * off, 0.04 * off)
		clip.rotation = Vector3(0, 0, -1.4 * off)
		clip.visible = loading > 0.22 and off < 0.99
