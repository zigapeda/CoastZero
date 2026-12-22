extends SceneTree
## Erzeugt client/level/stadt.txt nach docs/konzepte/map-stadt/.
##
## Aufruf: Godot --headless --path client --script ../tools/make_stadt.gd
##
## Maße in Metern: x nach Osten, z nach Süden, Boden auf G. Der südliche Häuserblock ist die
## Vorlage aus konzept.png; der nördliche ist derselbe Block, an der Mittelstraße gespiegelt.
## Alle Höhen sind Vielfache von 1/8 m, damit Server (f32) und Client (f64) gleich rechnen.

const G := 2.0
const STOREY := 3.25
const WALL := 0.5
const SLAB_H := 0.25
const CELL_U := 0.5
const CELL_V := 0.25
## Treppe: 12 Stufen, die Decke ist die dreizehnte.
const STEPS := 12
const RISE := 0.25
const TREAD := 0.375
const FLIGHT := STEPS * TREAD

const XMIN := -50
const XMAX := 50
const ZMIN := -78
const ZMAX := 92

## Reihenfolge wie in level_view.gd
enum {FACADE, SLAB, TILE, STEP, TOOTH, HEDGEHOG, RUBBLE, HOUSE}

const FLIP := {"n": "s", "s": "n", "o": "o", "w": "w", "x": "x", "": ""}

var out: PackedStringArray = []
var paint: Array[PackedByteArray] = []
var rng := RandomNumberGenerator.new()
var solids := 0
## Spiegelachse in z (Summe zweier gespiegelter Werte); NAN = nicht gespiegelt
var mirror := NAN


func num(v: float) -> String:
	return String.num(v, 3)


func solid(x0: float, y0: float, z0: float, x1: float, y1: float, z1: float, mat: int, side := "", kind := "solid") -> void:
	if not is_nan(mirror):
		var t := z0
		z0 = mirror - z1
		z1 = mirror - t
		side = FLIP[side]
	var line := " ".join([kind, num(x0), num(y0), num(z0), num(x1), num(y1), num(z1), str(mat)])
	out.append(line if side == "" else line + " " + side)
	solids += int(kind == "solid")


## Zerlegt ein Raster (true = Material) in möglichst wenige Rechtecke [u0, v0, u1, v1].
func rects(mask: Array[PackedByteArray]) -> Array[Array]:
	var found: Array[Array] = []
	var rows := mask.size()
	var cols := mask[0].size()
	for v in rows:
		var u := 0
		while u < cols:
			if mask[v][u] == 0:
				u += 1
				continue
			var u1 := u
			while u1 < cols and mask[v][u1] == 1:
				u1 += 1
			var v1 := v + 1
			while v1 < rows and _same_run(mask[v1], u, u1):
				v1 += 1
			for j in range(v, v1):
				for i in range(u, u1):
					mask[j][i] = 0
			found.append([u, v, u1, v1])
			u = u1
	return found


func _same_run(row: PackedByteArray, u0: int, u1: int) -> bool:
	for u in range(u0, u1):
		if row[u] == 0:
			return false
	# Nur gleich breite Stücke stapeln, sonst zerfällt die Reihe darüber in Splitter.
	return (u0 == 0 or row[u0 - 1] == 0) and (u1 == row.size() or row[u1] == 0)


## Außenwand. `face`: n, s (läuft in x) oder w, o (läuft in z), `at` ist die Außenkante.
## opt: windows (Mitten), doors (Mitten, Erdgeschoss), links (Durchgänge auf jeder Etage),
## hole (Liste [v0, v1, u0, u1] über dem Boden).
func facade(face: String, at: float, u0: float, u1: float, floors: int, opt: Dictionary) -> void:
	var cols := int((u1 - u0) / CELL_U)
	var rows := int(floors * STOREY / CELL_V)
	var mask: Array[PackedByteArray] = []
	var holes: Array = opt.get("hole", [])
	var windows: Array = []
	for storey in floors:
		for c: float in opt.get("windows", []):
			var free := true
			for h: Array in holes:
				free = free and (h[1] <= storey * STOREY + 0.5 or h[0] >= storey * STOREY + 3.0 or h[3] <= c - 1.25 or h[2] >= c + 1.25)
			for d: float in opt.get("doors", []):
				free = free and (storey > 0 or absf(d - c) >= 2.25)
			if free:
				windows.append([c, storey * STOREY + 1.0])
	for j in rows:
		var row := PackedByteArray()
		row.resize(cols)
		var v := (j + 0.5) * CELL_V
		for i in cols:
			var u := u0 + (i + 0.5) * CELL_U
			var full := true
			for w: Array in windows:
				full = full and not (absf(u - w[0]) < 0.75 and v > w[1] and v < w[1] + 1.5)
			for d: float in opt.get("doors", []):
				full = full and not (absf(u - d) < 1.0 and v < 2.5)
			for d: float in opt.get("links", []):
				full = full and not (absf(u - d) < 1.0 and fmod(v, STOREY) < 2.5)
			for h: Array in holes:
				full = full and not (v > h[0] and v < h[1] and u > h[2] and u < h[3])
			row[i] = int(full)
		mask.append(row)
	# Sockel und Wand getrennt, weil sie verschiedene Farben haben
	var base := int(0.5 / CELL_V)
	for part: Array in [[mask.slice(0, base), 0, SLAB], [mask.slice(base), base, FACADE]]:
		var typed: Array[PackedByteArray] = []
		typed.assign(part[0])
		for r: Array in rects(typed):
			var a: float = u0 + r[0] * CELL_U
			var b: float = u0 + r[2] * CELL_U
			var lo: float = G + (r[1] + part[1]) * CELL_V
			var hi: float = G + (r[3] + part[1]) * CELL_V
			var side := "" if part[2] == SLAB else "x"
			match face:
				"n":
					solid(a, lo, at, b, hi, at + WALL, part[2], "s" if side != "" else "")
				"s":
					solid(a, lo, at - WALL, b, hi, at, part[2], "n" if side != "" else "")
				"w":
					solid(at, lo, a, at + WALL, hi, b, part[2], "o" if side != "" else "")
				"o":
					solid(at - WALL, lo, a, at, hi, b, part[2], "w" if side != "" else "")


## Decken aller Etagen und das Dach. `cuts`: Etage -> Liste [x0, x1, z0, z1] offener Stellen.
func slabs(x0: float, z0: float, x1: float, z1: float, floors: int, cuts: Dictionary) -> void:
	for k in range(1, floors + 1):
		var mask: Array[PackedByteArray] = []
		for j in int((z1 - z0) / CELL_U):
			var row := PackedByteArray()
			row.resize(int((x1 - x0) / CELL_U))
			for i in row.size():
				var x := x0 + (i + 0.5) * CELL_U
				var z := z0 + (j + 0.5) * CELL_U
				var full := true
				for c: Array in cuts.get(k, []):
					full = full and not (x > c[0] and x < c[1] and z > c[2] and z < c[3])
				row[i] = int(full)
			mask.append(row)
		var top := G + k * STOREY
		for r: Array in rects(mask):
			solid(maxf(x0 + r[0] * CELL_U, x0 + 0.125), top - SLAB_H, maxf(z0 + r[1] * CELL_U, z0 + 0.125),
				minf(x0 + r[2] * CELL_U, x1 - 0.125), top, minf(z0 + r[3] * CELL_U, z1 - 0.125), SLAB)
	var roof := G + floors * STOREY
	solid(x0 - 0.375, roof, z0 - 0.375, x1 + 0.375, roof + 0.625, z1 + 0.375, TILE)


## Treppenhaus mit zwei Bahnen, die sich je Etage abwechseln. Liefert die Deckenöffnungen.
## axis "x": Lauf in x, Bahnen sind z-Bereiche; axis "z" umgekehrt.
func stairs(axis: String, start: float, dir: int, lanes: Array, floors: int) -> Dictionary:
	var cuts := {}
	for k in floors - 1:
		var lane: Array = lanes[k % 2]
		var base := G + k * STOREY
		for i in STEPS:
			var a := start + dir * i * TREAD
			var b := a + dir * TREAD
			var top := base + (i + 1) * RISE
			var low := maxf(base, top - 0.5)
			if axis == "x":
				solid(minf(a, b), low, lane[0], maxf(a, b), top, lane[1], STEP)
			else:
				solid(lane[0], low, minf(a, b), lane[1], top, maxf(a, b), STEP)
		var from := start + dir * 0.5
		var to := start + dir * FLIGHT
		var run := [minf(from, to), maxf(from, to)]
		cuts[k + 1] = [run + lane if axis == "x" else lane + run]
	return cuts


func columns(points: Array, floors: int) -> void:
	for p: Array in points:
		for k in floors:
			solid(p[0] - 0.25, G + k * STOREY, p[1] - 0.25, p[0] + 0.25, G + (k + 1) * STOREY - SLAB_H, p[1] + 0.25, SLAB, "x")


## Zwischenwand mit einer 2 m breiten Öffnung je Etage; axis "x" läuft in x bei z = at.
func partition(axis: String, at: float, u0: float, u1: float, door: float, floors: int) -> void:
	for k in floors:
		var lo := G + k * STOREY
		var hi := lo + STOREY - SLAB_H
		for p: Array in [[u0, door - 1.0, lo], [door + 1.0, u1, lo], [door - 1.0, door + 1.0, lo + 2.5]]:
			if p[1] <= p[0]:
				continue
			if axis == "x":
				solid(p[0], p[2], at - 0.125, p[1], hi, at + 0.125, SLAB, "x")
			else:
				solid(at - 0.125, p[2], p[0], at + 0.125, hi, p[1], SLAB, "x")


func chimney(x: float, z: float, floors: int) -> void:
	var y := G + floors * STOREY + 0.625
	solid(x - 0.5, y, z - 0.5, x + 0.5, y + 1.75, z + 0.5, TILE)


## Aufgerissene Wand wie in der Vorlage: Kanten in Absätzen, 10 m breit ab `left`.
func torn_wall(left: float, floors: int) -> Array:
	var edges_l := [2.5, 2.0, 1.5, 2.0, 1.0, 1.0, 0.5, 1.0, 1.5, 1.0, 1.5, 2.0, 2.5]
	var edges_r := [10.0, 9.5, 10.0, 9.5, 10.5, 10.0, 10.5, 10.0, 10.5, 10.5, 10.0, 10.5, 9.5]
	var hole := []
	for i in edges_l.size():
		if i + 1 <= floors * STOREY - 0.25:
			hole.append([i * 1.0, minf(i + 1.0, floors * STOREY - 0.25), left + edges_l[i], left + edges_r[i]])
	return hole


## Seitenflügel, 20 m lang. Die Seite `open` (w oder o) ist aufgerissen, dahinter liegen die
## Treppen; `dir` ist ihre Laufrichtung in z. Fensterachsen lassen die Lücke frei.
func wing(x0: float, z0: float, x1: float, floors: int, open: String, dir: int, north: bool, back_door: bool) -> void:
	var z1 := z0 + 20.0
	var inner := z0 + (WALL if north else 0.0)
	var torn := {"windows": [z0 + 1.75, z0 + 4.25, z0 + 18.0], "doors": [z0 + 4.25], "hole": torn_wall(z0 + 6.0, floors)}
	var closed := {"windows": [z0 + 2.5, z0 + 6.0, z0 + 9.5, z0 + 13.0, z0 + 16.5], "doors": [z0 + 13.0] if back_door else []}
	var gable := {"windows": [x0 + 2.75, (x0 + x1) / 2.0, x1 - 2.75]}
	facade("s", z1, x0, x1, floors, gable)
	if north:
		facade("n", z0, x0, x1, floors, gable)
	facade("w", x0, inner, z1 - WALL, floors, torn if open == "w" else closed)
	facade("o", x1, inner, z1 - WALL, floors, torn if open == "o" else closed)
	# Von der offenen Wand aus nach innen gemessen
	var into := func(d: float) -> float: return x0 + d if open == "w" else x1 - d
	var lane := func(d: float) -> Array: return [minf(into.call(d), into.call(d + 2.0)), maxf(into.call(d), into.call(d + 2.0))]
	var start := z0 + (9.0 if dir > 0 else 14.0)
	slabs(x0, z0, x1, z1, floors, stairs("z", start, dir, [lane.call(1.0), lane.call(3.0)], floors))
	columns([[into.call(6.5), z0 + 7.0], [into.call(6.5), z0 + 16.0]], floors)
	partition("x", z0 + 6.0, x0 + WALL, x1 - WALL, into.call(9.0), floors)
	chimney(into.call(4.0), z0 + 15.0, floors)
	chimney(into.call(8.0), z0 + 4.0, floors)
	building_floor(x0, z0, x1, z1)


func building_floor(x0: float, z0: float, x1: float, z1: float) -> void:
	ground(x0 - 1.5, z0 - 1.5, x1 + 1.5, z1 + 1.5, "t")


func ground(x0: float, z0: float, x1: float, z1: float, key: String) -> void:
	if not is_nan(mirror):
		var t := z0
		z0 = mirror - z1
		z1 = mirror - t
	for j in paint.size():
		for i in paint[j].size():
			var x := XMIN + i + 0.5
			var z := ZMIN + j + 0.5
			if x > x0 and x < x1 and z > z0 and z < z1:
				paint[j][i] = key.unicode_at(0)


## U-förmiger Block: Hinterhaus mit Durchgang, zwei Flügel, Hof (24 x 20 m) nach Süden offen.
func ublock() -> void:
	wing(-24, 20, -12, 4, "o", -1, false, true)
	wing(12, 20, 24, 4, "w", 1, false, true)
	# Trichter in der Hoffassade: oben links aufgerissen, unten spitz
	var crater := [
		[4.25, 5.0, -3.0, 1.0], [5.0, 5.75, -4.0, 2.0], [5.75, 6.5, -5.0, 2.5], [6.5, 7.25, -5.5, 3.0], [7.25, 8.0, -6.5, 3.5],
		[8.0, 8.75, -7.5, -1.5], [8.0, 8.75, 1.5, 4.5], [8.75, 9.5, -8.5, -3.0], [8.75, 9.5, 2.5, 4.5], [9.5, 10.25, -9.5, -5.0],
		[10.25, 11.5, -10.5, -6.5], [11.5, 12.75, -11.5, -8.0]]
	var back := [-21.5, -18.0, -14.5, -11.0, -7.5, -4.0, 4.0, 7.5, 11.0, 14.5, 18.0, 21.5]
	facade("s", 20, -24, 24, 4, {"windows": [-7.0, 0.0, 7.0], "doors": [0.0], "links": [-18.0, 18.0], "hole": crater})
	facade("n", 10, -24, 24, 4, {"windows": back, "doors": [0.0]})
	facade("w", -24, 10.5, 19.5, 4, {"windows": [15.0]})
	facade("o", 24, 10.5, 19.5, 4, {"windows": [15.0]})
	slabs(-24, 10, 24, 20, 4, stairs("x", -20.0, 1, [[11.0, 13.0], [13.0, 15.0]], 4))
	partition("z", -8.0, 10.5, 19.5, 17.0, 4)
	partition("z", 8.0, 10.5, 19.5, 17.0, 4)
	for x: float in [-15.0, 0.0, 14.0]:
		chimney(x, 14.0, 4)
	building_floor(-24, 10, 24, 20)
	ground(-12, 20, 12, 40, "l")
	# Schutt am Fuß der Hoffassaden, die Türen bleiben frei
	for side: float in [-1.0, 1.0]:
		for z: float in [21.6, 26.8, 28.2, 29.8, 31.3, 33.0, 34.6, 36.0, 38.0, 39.6]:
			rubble(side * rng.randf_range(10.3, 11.2), z + rng.randf_range(-0.3, 0.3), rng.randf_range(0.8, 1.8))
		for z: float in [27.6, 32.0, 35.4]:
			rubble(side * rng.randf_range(9.2, 9.8), z, rng.randf_range(0.6, 1.1))
		rubble(side * 9.4, 21.4, 1.2)
		rubble(side * 7.8, 21.0, 0.8)


func rubble(x: float, z: float, size: float) -> void:
	size = snappedf(size, 0.125)
	x = snappedf(x, 0.125)
	z = snappedf(z, 0.125)
	var h := snappedf(size * rng.randf_range(0.5, 0.75), 0.125)
	solid(x - size / 2.0, G, z - size / 2.0, x + size / 2.0, G + h, z + size / 2.0, RUBBLE)


func tooth(x: float, z: float) -> void:
	solid(x - 0.75, G, z - 0.75, x + 0.75, G + 1.375, z + 0.75, TOOTH)


func hedgehog(x: float, z: float) -> void:
	solid(x - 0.75, G, z - 0.75, x + 0.75, G + 1.5, z + 0.75, HEDGEHOG)


## Sperrriegel quer über eine Straße in x-Richtung; `gap` bleibt frei.
func barricade(x0: float, x1: float, z: float, gap: float) -> void:
	var k := 0
	var x := x0
	while x <= x1:
		if absf(x - gap) > 1.8:
			if k % 3 == 1:
				hedgehog(x, z + 0.5)
			else:
				tooth(x, z - 0.5 * (k % 2))
		x += 2.75
		k += 1


## Haus gegenüber dem Platz: Loch in der Nordfassade, Treppe links daneben (spielansicht-haus.png).
func south_house() -> void:
	var hole := [[0.0, 0.75, -2.5, 4.5], [0.75, 1.5, -3.0, 5.0], [1.5, 2.5, -3.5, 5.5], [2.5, 3.5, -3.0, 6.0], [3.5, 4.5, -3.5, 5.5],
		[4.5, 5.25, -2.5, 5.0], [5.25, 6.0, -2.0, 4.0], [6.0, 7.0, -0.5, 3.0]]
	facade("n", 56, -12, 12, 4, {"windows": [-10.0, -6.5, -2.0, 2.0, 6.5, 10.0], "hole": hole})
	facade("s", 70, -12, 12, 4, {"windows": [-9.5, -5.0, 0.0, 5.0, 9.5], "doors": [0.0]})
	facade("w", -12, 56.5, 69.5, 4, {"windows": [59.0, 63.0, 67.0], "doors": [66.0]})
	facade("o", 12, 56.5, 69.5, 4, {"windows": [59.0, 63.0, 67.0], "doors": [66.0]})
	var cuts := stairs("x", -4.0, -1, [[57.0, 59.0], [59.0, 61.0]], 4)
	# Über dem Loch fehlt ein Stück der ersten Decke: freier Blick auf Dächer und Himmel.
	cuts[1].append_array([[-3.0, 5.0, 56.0, 59.0], [-2.0, 4.5, 59.0, 60.0], [-1.0, 3.0, 60.0, 61.0]])
	slabs(-12, 56, 12, 70, 4, cuts)
	columns([[-3.0, 63.0], [7.0, 63.0]], 4)
	chimney(-6.0, 63.0, 4)
	chimney(7.0, 62.0, 4)
	building_floor(-12, 56, 12, 70)
	for p: Array in [[-3.4, 55.3, 1.3], [-2.2, 55.0, 0.9], [4.6, 55.2, 1.5], [6.0, 55.0, 1.1], [3.9, 57.4, 0.9]]:
		rubble(p[0], p[1], p[2])


func house(x0: float, z0: float, x1: float, z1: float, storeys: int, kind := "solid") -> void:
	solid(x0, G, z0, x1, G + storeys * STOREY, z1, HOUSE, "", kind)
	building_floor(x0, z0, x1, z1)


func spots(kind: String, stage: int, list: Array, look: Vector2) -> void:
	for p: Array in list:
		var at := Vector2(p[0], p[1])
		var line := "%s %d %s %s" % [kind, stage, num(at.x), num(at.y)]
		if kind != "botspawn":
			line += " %d" % roundi(rad_to_deg(atan2(-(look.x - at.x), -(look.y - at.y))))
		if p.size() > 2:
			line += " " + num(G + p[2] * STOREY)
		out.append(line)


func _init() -> void:
	rng.seed = 1944
	for j in ZMAX - ZMIN:
		var row := PackedByteArray()
		row.resize(XMAX - XMIN)
		row.fill("k".unicode_at(0))
		paint.append(row)

	# Südlicher Block mit dem Platz, nördlicher mit dem Nordhof
	ublock()
	mirror = 6.0
	ublock()
	mirror = NAN
	south_house()

	# Häuserzeilen an den Seitenstraßen, teils begehbar
	wing(-50, 20, -36, 3, "o", -1, true, false)
	wing(36, -34, 50, 3, "w", 1, true, false)
	house(-50, 10, -36, 19, 4)
	house(36, 26, 50, 40, 4)
	house(36, 10, 50, 25, 3)
	house(-50, -34, -36, -20, 3)
	house(-50, -19, -36, -4, 4)
	house(36, -13, 50, -4, 4)
	for side: float in [-1.0, 1.0]:
		for h: Array in [[56, 73, 3], [74, 92, 4], [-62, -48, 4], [-78, -63, 3]]:
			house(minf(side * 36, side * 50), h[0], maxf(side * 36, side * 50), h[1], h[2] if side < 0 else 7 - h[2])
		house(minf(side * 16, side * 22), 56, maxf(side * 16, side * 22), 70, 3)
		house(minf(side * 4, side * 22), -62, maxf(side * 4, side * 22), -48, 3 if side < 0 else 4)
		# Kulisse jenseits des Kartenrands: Die Straßen laufen im Dunst weiter.
		for k in 3:
			for far: float in [104.0 + k * 19.0, -90.0 - k * 19.0]:
				house(minf(side * 36, side * 50), far - 8, maxf(side * 36, side * 50), far + 8, 3 + (k + int(side)) % 2, "deco")
				house(minf(side * 4, side * 22), far - 8, maxf(side * 4, side * 22), far + 8, 4 - k % 2, "deco")
			for row: Array in [[25, 40], [56, 73], [10, 24], [-18, -4], [-34, -19], [-62, -48]]:
				var x := side * (61.0 + k * 19.0)
				house(x - 8, row[0], x + 8, row[1], 3 + (k + int(row[0])) % 2, "deco")

	# Panzersperren vor dem Platz wie in konzept.png
	for side: float in [-1.0, 1.0]:
		tooth(side * 5.0, 42.5)
		tooth(side * 6.5, 44.75)
		tooth(side * 8.0, 47.0)
		hedgehog(side * 11.0, 43.5)
		hedgehog(side * 11.5, 48.5)
		hedgehog(side * 16.0, 44.0)
		tooth(side * 20.0, 47.0)
		for z: float in [48.0, 16.0, 3.0, -20.0, -41.0, 76.0]:
			barricade(minf(side * 25.5, side * 35.0), maxf(side * 25.5, side * 35.0), z, side * (26.0 if int(z) % 4 == 0 else 32.0))
	barricade(-9.0, 9.0, -38.0, 0.0)
	barricade(-19.0, 19.0, 3.0, 0.0)
	for p: Array in [[-9, 76], [-3, 75], [4, 77], [10, 75], [-13, 73], [14, 74], [-12, -66], [-4, -67], [5, -66], [13, -67]]:
		tooth(p[0], p[1])

	# Posten: [x, z] am Boden oder [x, z, Etage]
	spots("spawn", 0, [[-8, 84], [-5, 86], [-2, 84], [1, 86], [4, 84], [7, 86], [10, 84], [-11, 86]], Vector2(0, 50))
	spots("spawn", 1, [[-8, 72.5], [-5.5, 73], [-1, 72.5], [2, 73], [6, 72.5], [8.5, 73], [11, 72], [-10.5, 73]], Vector2(0, 30))
	spots("spawn", 2, [[-3, 28], [0, 32], [3, 28], [-5, 31], [-2, 34], [2, 34], [5, 31], [-4, 37]], Vector2(0, -24))
	spots("botspawn", 0, [[-29, 7], [29, 7]], Vector2.ZERO)
	spots("botspawn", 1, [[-29, -10], [29, -10]], Vector2.ZERO)
	spots("botspawn", 2, [[-8, -71], [8, -71]], Vector2.ZERO)
	spots("guard", 0, [[-3, 44.5], [-17.5, 38.5, 1], [17.5, 38.5, 1], [3, 46], [9.5, 45], [-9.5, 45], [17.5, 38.5, 2], [-17.5, 38.5, 2],
		[0, 41.5], [-18, 44.5], [18.5, 44.5], [0.5, 53]], Vector2(0, 66))
	spots("guard", 1, [[0, 26], [-1.5, 18.5, 2], [-6, 31], [6, 31], [0.5, 18.5, 1], [-13.5, 28.5, 1], [13.5, 34.5, 1], [0, 22.5],
		[-6, 25], [6, 25], [13.5, 34.5, 2], [-13.5, 28.5, 2]], Vector2(0, 50))
	spots("guard", 2, [[0, -20], [-1.5, -12.5, 2], [-6, -25], [6, -25], [0.5, -12.5, 1], [-13.5, -22.5, 1], [13.5, -28.5, 1], [0, -16.5],
		[-6, -19], [6, -19], [-3, -30], [3, -30]], Vector2(0, -4))

	var head := PackedStringArray([
		"# Coast Zero – Level \"Stadt\". Erzeugt von tools/make_stadt.gd, nicht von Hand ändern.",
		"bounds %d %d %d %d" % [XMIN, XMAX, ZMIN, ZMAX], "labels A B C", "sky 9cc3e2 0.005",
		"# grid x0 z0 abstand spalten zeilen, danach je Zeile r: Höhen in Dezimetern",
		"grid %d %d 10 11 18" % [XMIN, ZMIN]])
	for j in 18:
		head.append("r" + " 20".repeat(11))
	head.append("# paint kantenlänge spalten zeilen, danach je Zeile p: ein Zeichen je Bodenfeld (nur Optik)")
	head.append("paint 1 %d %d" % [XMAX - XMIN, ZMAX - ZMIN])
	for row in paint:
		head.append("p " + row.get_string_from_ascii())
	head.append("# solid x0 y0 z0 x1 y1 z1 material [dunkle Seite]: Quader mit Ober- und Unterseite; deco ohne Kollision")
	head.append("obj 0 0 50 9.5 Südstraße")
	head.append("obj 1 0 30 8.5 Platz")
	head.append("obj 2 0 -24 8.5 Nordhof")
	var path := "res://level/stadt.txt"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("\n".join(head) + "\n" + "\n".join(out) + "\n")
	file.close()
	print("%d Quader mit Kollision, %d KB" % [solids, FileAccess.get_file_as_bytes(path).size() / 1024])
	quit()
