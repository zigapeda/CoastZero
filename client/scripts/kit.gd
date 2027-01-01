extends RefCounted
## Anbauteile der Hauptwaffen und die gespeicherten Loadouts. Werte aus kit/parts.txt wie im Server (sim/kit.rs).
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.

## Plätze in der Reihenfolge ihrer Bits: Name, erstes Bit, Zahl der Bits, Aufschrift, Punkt und Standardteil im Modell.
const PLACES := [
	["visier", 0, 3, "Visier", "Punkt_Visier", "Visier_Standard"],
	["muendung", 3, 3, "Mündung", "Punkt_Muendung", "Muendung_Standard"],
	["unterlauf", 6, 2, "Unterlauf", "Punkt_Unterlauf", "Unterlauf_Standard"],
	["magazin", 8, 2, "Magazin", "Punkt_Magazin", "Magazin_Standard"],
	["seite", 10, 2, "Seite", "Punkt_Seite", ""],
	["modell", 12, 2, "Waffe", "", ""],  # die Waffe selbst mit eigenen Werten
]
const SIGHT := 0
const MUZZLE := 1
const SIDE := 4
const MODEL := 5
const LASER := 1
const TORCH := 2
const MODELS := "res://models/waffen/teile/%s.glb"
const OLD_MODELS := "res://models/waffen/teile/historisch/%s.glb"
const GUNS := "res://models/waffen/%s.glb"
const FACTORS := ["dmg", "rate", "aim", "hip", "prone", "reload", "reach", "kick", "ads"]
## Damit gleich neu einsteigen (KIT_NOW im Server)
const NOW := 1 << 15
## Loadout-Plätze je Klasse
const SLOTS := 3
const SECTION := "loadouts"

static var _parts: Array = []
static var _effects := {}
static var path := "user://settings.cfg"
## Testläufe lesen und schreiben keine Einstellungen.
static var frozen := false
## Je Klasse die gespeicherten Loadouts und der gewählte Platz.
static var saved := [[0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0]]
static var active := [0, 0, 0, 0]


static func _all() -> Array:
	if _parts.is_empty():
		for line in FileAccess.get_file_as_string("res://kit/parts.txt").split("\n"):
			var words := line.strip_edges().split(" ", false)
			if words.size() < 5 or words[0].begins_with("#"):
				continue
			var place := PLACES.find_custom(func(p: Array) -> bool: return p[0] == words[0])
			var part := {"place": place, "number": int(words[1]), "model": "" if words[2] == "-" else words[2], "classes": words[3], "name": words[4].replace("_", " "), "values": {}}
			for word in words.slice(5):
				part.values[word.get_slice("=", 0)] = word.get_slice("=", 1).to_float()
			_parts.append(part)
	return _parts


## Was an diesem Platz der Waffe wählbar ist, das Standardteil zuerst.
static func options(cls: int, place: int) -> Array:
	return _all().filter(func(p: Dictionary) -> bool: return p.place == place and str(cls) in p.classes)


static func number(kit: int, place: int) -> int:
	return kit >> int(PLACES[place][1]) & ((1 << int(PLACES[place][2])) - 1)


static func with(kit: int, place: int, to: int) -> int:
	var mask := ((1 << int(PLACES[place][2])) - 1) << int(PLACES[place][1])
	return kit & ~mask | to << int(PLACES[place][1])


## Gewähltes Teil, leer, wenn es nicht an diese Waffe passt.
static func part(cls: int, kit: int, place: int) -> Dictionary:
	for p: Dictionary in options(cls, place):
		if p.number == number(kit, place):
			return p
	return {}


## Nur Teile, die an diese Waffe passen; alles andere wird zum Standard (wie Kit::fitting im Server).
static func fitting(cls: int, kit: int) -> int:
	var out := 0
	for place in PLACES.size():
		if not part(cls, kit, place).is_empty():
			out = with(out, place, number(kit, place))
	return out


## Wirkung der Waffe und aller Teile zusammen; fov 0 = ohne Zielfernrohr, mag 0 = wie Standard.
static func effect(cls: int, kit: int) -> Dictionary:
	var key := cls << 16 | kit
	if not _effects.has(key):
		var e := {"mag": 0, "fov": 0.0, "heavy": false, "quiet": false}
		for f: String in FACTORS:
			e[f] = 1.0
		for place in range(PLACES.size() - 1, -1, -1):  # Die Waffe zuerst: Ein Magazin als Anbauteil geht vor.
			var values: Dictionary = part(cls, kit, place).get("values", {})
			for f: String in values:
				if f in FACTORS:
					e[f] *= values[f]
				elif f in ["heavy", "quiet"]:
					e[f] = e[f] or values[f] != 0.0
				else:
					e[f] = values[f]
		_effects[key] = e
	return _effects[key]


## Kurzfassung für die Klassenkarten.
static func summary(cls: int, kit: int) -> String:
	var names := PackedStringArray()
	for place in PLACES.size():
		var p := part(cls, kit, place)
		if not p.is_empty() and p.number > 0 and place != MODEL:
			names.append(p.name)
	return gun_name(cls, kit) + (" · " + ", ".join(names) if not names.is_empty() else "")


## Modell eines Anbauteils: An Waffen aus dem Weltkrieg und Vietnam sitzen passende alte Teile.
static func part_path(cls: int, kit: int, piece: Dictionary) -> String:
	return (MODELS if part(cls, kit, MODEL).get("name", "") == "Modern" else OLD_MODELS) % piece.model


## Wie die Hauptwaffe mit diesem Modell heißt; das moderne hat keinen eigenen Namen.
static func gun_name(cls: int, kit: int, plain := "Standard") -> String:
	var gun := part(cls, kit, MODEL)
	return plain if gun.is_empty() or gun.name == "Modern" else gun.name


## Das gewählte Loadout dieser Klasse.
static func chosen(cls: int) -> int:
	return saved[cls][active[cls]]


static func restore() -> void:
	var config := ConfigFile.new()
	config.load(path)
	for cls in saved.size():
		for n in SLOTS:
			var value: Variant = config.get_value(SECTION, "kit_%d_%d" % [cls, n], 0)
			saved[cls][n] = fitting(cls, value) if value is int and value >= 0 and value <= 0xFFFF else 0
		var slot: Variant = config.get_value(SECTION, "slot_%d" % cls, 0)
		active[cls] = clampi(slot, 0, SLOTS - 1) if slot is int else 0


static func store() -> void:
	if frozen:
		return
	var config := ConfigFile.new()
	config.load(path)
	for cls in saved.size():
		for n in SLOTS:
			config.set_value(SECTION, "kit_%d_%d" % [cls, n], saved[cls][n])
		config.set_value(SECTION, "slot_%d" % cls, active[cls])
	config.save(path)
