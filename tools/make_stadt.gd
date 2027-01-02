extends SceneTree
## Erzeugt client/level/stadt.txt nach docs/konzepte/map-stadt/.
##
## Aufruf: Godot --headless --path client --script ../tools/make_stadt.gd
##
## Maße in Metern: x nach Osten, z nach Süden, Boden auf G. Der Block am Platz ist die
## Vorlage aus konzept.png. Stützpunkte liegen im Süden (Spieler) und Norden (Verteidiger), dazwischen
## von West nach Ost: Markthalle (A), zwei Häuserreihen, Platz (B), zwei Häuserreihen, Kirche (C).
## Zwischen dieser Mitte und jedem Stützpunkt stehen ebenfalls zwei Häuserreihen.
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

const XMIN := -130
const XMAX := 130
const ZMIN := -80
const ZMAX := 140

## Reihenfolge wie in level_view.gd
enum {FACADE, SLAB, TILE, STEP, TOOTH, HEDGEHOG, RUBBLE, HOUSE, BRICK, STONE, STALL, SANDBAG, WRECK, NEST, POST}

const FLIP := {"n": "s", "s": "n", "o": "o", "w": "w", "x": "x", "c": "c", "": ""}

var out: PackedStringArray = []
var paint: Array[PackedByteArray] = []
var rng := RandomNumberGenerator.new()
var solids := 0
## Spiegelachse in z (Summe zweier gespiegelter Werte); NAN = nicht gespiegelt
var mirror := NAN
## Verschiebung (x, z) ganzer Bauten, die in eigenen Koordinaten beschrieben sind
var shift := Vector2.ZERO
## Wandmaterial für Fassaden ohne eigene Angabe
var wall := FACADE


## Halbe Millimeter immer vom Nullpunkt weg, sonst runden Mac und Windows verschieden.
func num(v: float) -> String:
	return String.num(signf(v) * floorf(absf(v) * 1000.0 + 0.5) / 1000.0, 3)


func solid(x0: float, y0: float, z0: float, x1: float, y1: float, z1: float, mat: int, side := "", kind := "solid") -> void:
	if not is_nan(mirror):
		var t := z0
		z0 = mirror - z1
		z1 = mirror - t
		side = FLIP[side]
	x0 += shift.x
	x1 += shift.x
	z0 += shift.y
	z1 += shift.y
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
## hole (Liste [v0, v1, u0, u1] über dem Boden), mat (Wandmaterial, sonst FACADE).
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
	for part: Array in [[mask.slice(0, base), 0, SLAB], [mask.slice(base), base, opt.get("mat", wall)]]:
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


## Eine Decke von `lo` bis `hi` über dem Boden; `cuts` sind offene Stellen [x0, x1, z0, z1].
func layer(x0: float, z0: float, x1: float, z1: float, lo: float, hi: float, cuts: Array, mat := SLAB) -> void:
	var mask: Array[PackedByteArray] = []
	for j in int((z1 - z0) / CELL_U):
		var row := PackedByteArray()
		row.resize(int((x1 - x0) / CELL_U))
		for i in row.size():
			var x := x0 + (i + 0.5) * CELL_U
			var z := z0 + (j + 0.5) * CELL_U
			var full := true
			for c: Array in cuts:
				full = full and not (x > c[0] and x < c[1] and z > c[2] and z < c[3])
			row[i] = int(full)
		mask.append(row)
	for r: Array in rects(mask):
		solid(maxf(x0 + r[0] * CELL_U, x0 + 0.125), G + lo, maxf(z0 + r[1] * CELL_U, z0 + 0.125),
			minf(x0 + r[2] * CELL_U, x1 - 0.125), G + hi, minf(z0 + r[3] * CELL_U, z1 - 0.125), mat)


## Decken aller Etagen und das Dach. `cuts`: Etage -> Liste [x0, x1, z0, z1] offener Stellen.
func slabs(x0: float, z0: float, x1: float, z1: float, floors: int, cuts: Dictionary) -> void:
	for k in range(1, floors + 1):
		layer(x0, z0, x1, z1, k * STOREY - SLAB_H, k * STOREY, cuts.get(k, []))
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
	x0 += shift.x
	x1 += shift.x
	z0 += shift.y
	z1 += shift.y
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


## Tschechenigel: drei rechtwinklig verschraubte Winkeleisen auf drei Füßen. Gezeichnet wird er
## in level_view.gd aus dem deco-Quader (letztes Feld: Drehung in Grad); die Kollision folgt den
## Balken, durch die Lücken kann man schießen. "c" heißt: nur Kollision, wird nicht gezeichnet.
func hedgehog(x: float, z: float, scenery := false) -> void:
	var turn := roundi(fposmod(x * 37.0 + z * 53.0, 120.0))
	solid(x - 1.25, G, z - 1.25, x + 1.25, G + 1.875, z + 1.25, HEDGEHOG, str(turn), "deco")
	if scenery:
		return  # jenseits des Kartenrands
	var grid := func(v: float) -> float: return snappedf(v - 0.0625, 0.125) + 0.0625
	var placed := {}
	var axis := func(arm: int) -> Vector3:
		var a := deg_to_rad(turn + arm * 120.0)
		return Vector3(cos(a) * sqrt(2.0 / 3.0), sqrt(1.0 / 3.0), -sin(a) * sqrt(2.0 / 3.0))
	for arm in 3:
		# Die Balken liegen aneinander vorbei, jeder um 10 cm zum vorigen versetzt.
		var middle: Vector3 = Vector3(x, G + 0.95, z) + axis.call(arm + 2) * 0.1
		var along: Vector3 = axis.call(arm)
		for k in range(-4, 5):
			var at := middle + along * k * 0.35
			at = Vector3(grid.call(at.x), grid.call(at.y), grid.call(at.z))
			# Die flachen Fußspitzen fehlen, sonst wäre der Balken eine Treppe.
			if at.y + 0.1875 < G + 0.5 or placed.has(at):
				continue
			placed[at] = true
			solid(at.x - 0.1875, at.y - 0.1875, at.z - 0.1875, at.x + 0.1875, at.y + 0.1875, at.z + 0.1875, HEDGEHOG, "c")


## Zwei Igel versetzt hintereinander.
func double_x(x: float, z: float, side := 1.0) -> void:
	hedgehog(x, z)
	hedgehog(x + side * 2.0, z + 2.0)


## Sperren und Granattrichter lose über alle Straßen verteilen. Von mehreren zufälligen Plätzen gewinnt jeweils
## der, der am weitesten von seinesgleichen liegt: Alles ist gestreut, aber nirgends gehäuft oder in einer Reihe.
func scatter() -> void:
	var dice := RandomNumberGenerator.new()
	dice.seed = 1945
	# Vor dem Platz stehen die Sperren aus konzept.png, dort kommt nichts dazu.
	var taken: Array[Rect2] = [Rect2(-22, 40, 44, 12)]
	for line in out:
		var f := line.split(" ")
		if f[0] in ["solid", "deco"] and int(f[7]) in [TOOTH, HEDGEHOG, RUBBLE, STALL, SANDBAG, WRECK, NEST]:
			taken.append(Rect2(float(f[1]), float(f[3]), float(f[4]) - float(f[1]), float(f[6]) - float(f[3])))
		elif "guard" in f or "spawn" in f:
			var k := f.find("guard") + f.find("spawn") + 1
			taken.append(Rect2(float(f[k + 2]) - 0.5, float(f[k + 3]) - 0.5, 1, 1))
	var craters: Array[Vector2] = []
	for i in 40:
		var radius := snappedf(dice.randf_range(1.5, 2.2), 0.1)
		var reach := Vector2.ONE * (radius * 1.5 + 0.1)
		var at := _loosest(dice, craters, taken, reach, 1.0)
		if is_nan(at.x):
			continue
		craters.append(at)
		taken.append(Rect2(at - reach, reach * 2.0))
		out.append("crater %s %s %s %s" % [num(at.x), num(at.y), num(radius), num(snappedf(radius * 0.35, 0.05))])
	# Gruppen aus Höckern (t) und Igeln (x), Lage gegenüber der Mitte
	var groups := [[["t", 0, 0]], [["x", 0, 0]], [["x", -1, -1], ["x", 1, 1]], [["t", -1.25, 0.75], ["t", 1.25, -0.5]],
		[["t", -2.25, -1], ["t", 0.25, 0.75], ["t", 2.5, -0.5]], [["x", -1.5, 0.5], ["t", 1.25, -0.75]], [["x", -1.75, -0.75], ["x", 0.5, 1], ["t", 2.75, -0.5]]]
	var placed: Array[Vector2] = []
	for i in 64:
		var parts: Array = []
		var half := Vector2.ZERO
		var quarter := dice.randi() % 4
		for p: Array in groups[i % groups.size()]:
			var d := Vector2(p[1], p[2])
			for q in quarter:
				d = Vector2(d.y, -d.x)
			parts.append([p[0], d])
			half = half.max(d.abs() + Vector2.ONE * (1.25 if p[0] == "x" else 0.75))
		var at := _loosest(dice, placed, taken, half, 2.5)
		if is_nan(at.x):
			continue
		placed.append(at)
		taken.append(Rect2(at - half, half * 2.0))
		for p: Array in parts:
			if p[0] == "x":
				hedgehog(at.x + p[1].x, at.y + p[1].y)
			else:
				tooth(at.x + p[1].x, at.y + p[1].y)
	print("%d Trichter, %d Sperren" % [craters.size(), placed.size()])


## Freier Platz auf der Straße mit dem größten Abstand zu `others`; NAN, wenn keiner passt.
func _loosest(dice: RandomNumberGenerator, others: Array[Vector2], taken: Array[Rect2], half: Vector2, gap: float) -> Vector2:
	var best := Vector2(NAN, NAN)
	var best_far := -1.0
	var found := 0
	for attempt in 4000:
		var at := Vector2(snappedf(dice.randf_range(XMIN + 3, XMAX - 3), 0.25), snappedf(dice.randf_range(ZMIN + 3, ZMAX - 3), 0.25))
		var area := Rect2(at - half, half * 2.0)
		if not _on_street(area) or taken.any(func(r: Rect2) -> bool: return r.grow(gap).intersects(area)):
			continue
		var far := INF
		for o in others:
			far = minf(far, at.distance_to(o))
		if far > best_far:
			best = at
			best_far = far
		found += 1
		if found == 14:
			break
	return best


## Nur Pflaster, keine Gehwege: So bleiben Häuser und ihre Türen frei.
func _on_street(area: Rect2) -> bool:
	for j in range(floori(area.position.y) - ZMIN, ceili(area.end.y) - ZMIN):
		for i in range(floori(area.position.x) - XMIN, ceili(area.end.x) - XMIN):
			if j < 0 or i < 0 or j >= paint.size() or i >= paint[j].size() or paint[j][i] != "k".unicode_at(0):
				return false
	return true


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


## Ausgebrannte Ruine ohne Decken: Mauern mit gezackter Oberkante, Türen nach allen Seiten.
func shell(x0: float, z0: float, x1: float, z1: float) -> void:
	for face: String in ["n", "s", "w", "o"]:
		var along_x := face == "n" or face == "s"
		var u0 := x0 if along_x else z0 + WALL
		var u1 := x1 if along_x else z1 - WALL
		var mid := snappedf((u0 + u1) / 2.0, 1.0)
		var hole := []
		var top := rng.randf_range(3.0, 6.0)
		var u := u0
		while u < u1:
			top = clampf(top + rng.randf_range(-1.5, 1.5), 1.0 if absf(u - mid) > 3.0 else 3.25, 6.5)
			if top < 6.5:
				hole.append([snappedf(top, 0.5), 6.5, u, minf(u + 1.0, u1)])
			u += 1.0
		facade(face, {"n": z0, "s": z1, "w": x0, "o": x1}[face], u0, u1, 2,
			{"windows": [mid - 4.0, mid + 4.0], "doors": [mid], "hole": hole})
	building_floor(x0, z0, x1, z1)
	for k in 5:
		rubble(rng.randf_range(x0 + 2.5, x1 - 2.5), rng.randf_range(z0 + 2.5, z1 - 2.5), rng.randf_range(0.8, 1.8))


## Ziel A: Markthalle mit umlaufender Galerie, zwei Treppen und eingestürztem Dach.
func market_hall() -> void:
	var gates := [-9.0, -1.0, 1.0, 9.0]
	facade("n", 112, -16, 16, 2, {"mat": BRICK, "windows": [-13.0, -9.0, 9.0, 13.0], "doors": gates,
		"hole": [[3.25, 4.25, -4.0, 3.0], [4.25, 5.25, -5.0, 4.0], [5.25, 6.25, -5.5, 5.0]]})
	facade("s", 138, -16, 16, 2, {"mat": BRICK, "windows": [-13.0, -9.0, -5.0, 0.0, 5.0, 9.0, 13.0], "doors": gates})
	facade("w", -16, 112.5, 137.5, 2, {"mat": BRICK, "windows": [115.0, 119.0, 123.0], "doors": [133.0], "hole": torn_wall(124.0, 2)})
	facade("o", 16, 112.5, 137.5, 2, {"mat": BRICK, "windows": [121.0, 125.0, 129.0, 133.0], "doors": [117.0]})
	var gallery: Array = [[-11.0, 11.0, 116.0, 134.0]]
	gallery.append_array(stairs("z", 120.0, 1, [[-15.5, -13.5]], 2)[1])
	gallery.append_array(stairs("z", 130.0, -1, [[13.5, 15.5]], 2)[1])
	layer(-16, 112, 16, 138, STOREY - SLAB_H, STOREY, gallery)
	var sky := [[-8.0, 7.0, 119.0, 131.0], [-9.5, 4.0, 121.0, 128.0], [-3.0, 9.0, 123.0, 132.5], [-5.0, 2.0, 117.5, 122.0]]
	layer(-16, 112, 16, 138, 2 * STOREY - SLAB_H, 2 * STOREY, sky)
	layer(-16.5, 111.5, 16.5, 138.5, 2 * STOREY, 2 * STOREY + 0.625, sky, TILE)
	for side: float in [-1.0, 1.0]:
		for z: float in [116.5, 122.0, 128.0, 133.5]:
			solid(side * 10.5 - 0.25, G, z - 0.25, side * 10.5 + 0.25, G + 2 * STOREY - SLAB_H, z + 0.25, SLAB, "x")
		for stall: Array in [[2.0, 4.5, 123.5, 125.0], [7.0, 8.5, 123.5, 126.5], [2.5, 5.0, 126.5, 127.75]]:
			box_at(side, stall, 1.0, STALL)
		rubble(side * 5.0, 132.5, 1.4)
		rubble(side * 3.5, 117.75, 1.2)
	building_floor(-16, 112, 16, 138)
	ground(-15, 113, 15, 137, "l")


## Quader [x0, x1, z0, z1] am Boden, mit side = -1 auf die Westseite gespiegelt.
func box_at(side: float, r: Array, height: float, mat: int) -> void:
	solid(minf(side * r[0], side * r[1]), G, r[2], maxf(side * r[0], side * r[1]), G + height, r[3], mat)


## Ziel C: Kirchenruine. Vorn der Turm mit fünf Etagen, dahinter das Schiff mit Empore;
## Empore und erste Turmetage sind verbunden.
func church() -> void:
	# Turm: Treppen im Westen, Gang im Osten
	var passage := [[0.0, 2.5, 1.0, 3.0], [STOREY, STOREY + 2.5, 1.0, 3.0]]
	facade("s", -46, -4, 4, 5, {"mat": STONE, "windows": [-2.0, 2.0], "doors": [2.0]})
	facade("n", -56, -4, 4, 5, {"mat": STONE, "hole": passage + [[10.75, 12.25, -0.75, 0.75], [14.0, 15.5, -0.75, 0.75]]})
	facade("w", -4, -55.5, -46.5, 5, {"mat": STONE, "windows": [-51.0]})
	facade("o", 4, -55.5, -46.5, 5, {"mat": STONE, "windows": [-51.0]})
	slabs(-4, -56, 4, -46, 5, stairs("z", -48.5, -1, [[-3.5, -1.5], [-1.5, 0.5]], 5))
	var y := G + 5 * STOREY + 0.625
	for k in 5:
		var half := 3.75 - k * 0.75
		solid(-half, y + k * 1.5, -51.0 - half, half, y + (k + 1) * 1.5, -51.0 + half, TILE)
	building_floor(-4, -56, 4, -46)

	# Schiff: hohe Fenster, Osten über der Empore aufgerissen
	var tall := func(centers: Array, from: float) -> Array:
		return centers.map(func(c: float) -> Array: return [from, 8.0, c - 0.75, c + 0.75])
	facade("s", -56, -12, 12, 3, {"mat": STONE, "doors": [-9.0, 9.0], "hole": passage + tall.call([-9.0, 9.0], 4.5)})
	facade("n", -88, -12, 12, 3, {"mat": STONE, "doors": [-1.0, 1.0], "hole": tall.call([-8.0, 8.0], 1.5) + tall.call([-3.0, 0.0, 3.0], 4.5)})
	facade("w", -12, -87.5, -56.5, 3, {"mat": STONE, "doors": [-65.0], "hole": tall.call([-60.0, -70.0, -75.0, -80.0, -85.0], 1.5) + tall.call([-65.0], 4.5)})
	facade("o", 12, -87.5, -56.5, 3, {"mat": STONE, "doors": [-79.0], "hole": tall.call([-60.0, -66.0, -72.0, -85.0], 1.5)
		+ [[3.75, 5.0, -81.0, -75.0], [5.0, 6.5, -82.0, -74.0], [6.5, 8.0, -82.5, -73.0], [8.0, 9.5, -83.5, -74.5]]})
	var loft: Array = [[-7.0, 7.0, -88.0, -60.0]]
	loft.append_array(stairs("z", -78.0, -1, [[-11.5, -9.5]], 2)[1])
	loft.append_array(stairs("z", -70.0, 1, [[9.5, 11.5]], 2)[1])
	layer(-12, -88, 12, -56, STOREY - SLAB_H, STOREY, loft)
	var sky := [[-5.0, 6.0, -77.0, -64.0], [-3.0, 9.0, -80.0, -70.0], [1.0, 12.5, -82.0, -74.0], [-6.5, 0.0, -73.0, -67.0]]
	layer(-12, -88, 12, -56, 3 * STOREY - SLAB_H, 3 * STOREY, sky)
	layer(-12.5, -88.5, 12.5, -56, 3 * STOREY, 3 * STOREY + 0.625, sky, TILE)
	for side: float in [-1.0, 1.0]:
		for z: float in [-61.0, -67.0, -73.0, -79.0, -85.0]:
			solid(side * 6.5 - 0.375, G, z - 0.375, side * 6.5 + 0.375, G + 3 * STOREY - SLAB_H, z + 0.375, STONE)
		# Bankreihen als Deckung, der Mittelgang bleibt frei
		for z: float in [-66.5, -72.5, -75.0]:
			box_at(side, [2.0, 5.0, z, z + 0.625], 0.875, STALL)
		rubble(side * 3.5, -80.0, 1.6)
		box_at(side, [8.0, 13.0, -43.0, -42.0], 1.0, SANDBAG)
	building_floor(-12, -88, 12, -56)
	ground(-11, -87, 11, -57, "l")
	# Friedhof an der Ostseite
	for z in range(-84, -58, 4):
		for x: float in [16.0, 19.5]:
			if rng.randf() < 0.8:
				box_at(1.0, [x, x + 1.0, z, z + 0.375], 1.25, STONE)
	ground(13.5, -86, 21.5, -58, "e")


## Stützpunkt am Südrand (der nördliche ist gespiegelt): Bunker, Sandsackring und zwei Türme.
func base(team: int) -> void:
	facade("n", 98, -7, 7, 1, {"mat": STONE, "windows": [-4.0, 4.0], "doors": [-1.0, 1.0]})
	facade("s", 106, -7, 7, 1, {"mat": STONE})
	facade("w", -7, 98.5, 105.5, 1, {"mat": STONE, "doors": [102.0]})
	facade("o", 7, 98.5, 105.5, 1, {"mat": STONE, "doors": [102.0]})
	layer(-7.5, 97.5, 7.5, 106.5, STOREY - SLAB_H, STOREY + 0.25, [])
	box_at(1.0, [-6.0, -3.5, 104.0, 105.25], 1.0, STALL)
	box_at(1.0, [3.5, 6.0, 104.0, 105.25], 1.0, STALL)
	building_floor(-7, 98, 7, 106)
	for side: float in [-1.0, 1.0]:
		for r: Array in [[3.0, 9.0, 86.0, 87.0], [12.0, 20.0, 86.0, 87.0], [21.0, 22.0, 89.0, 95.0], [21.0, 22.0, 98.0, 104.0]]:
			box_at(side, r, 1.0, SANDBAG)
		box_at(side, [12.0, 13.5, 93.0, 94.5], 1.25, STALL)
		box_at(side, [14.0, 15.5, 93.5, 95.0], 1.0, STALL)
		box_at(side, [13.5, 18.5, 98.5, 103.5], 1.0, SANDBAG)
		# Stelzen des Turms: vom Sandsacksockel bis unter die Plattform
		for x: float in [14.375, 17.625]:
			for pz: float in [99.375, 102.625]:
				solid(side * x - 0.25, G + 1.0, pz - 0.25, side * x + 0.25, G + 4.875, pz + 0.25, POST)
		var z := 101.0 if is_nan(mirror) else mirror - 101.0
		out.append("prop tower %s %s %d" % [num(side * 16.0 + shift.x), num(z + shift.y), team])
	ground(-23, 85, 23, 107, "e")


## Reihe aus Betonplatten, `r` = [x0, x1, z0, z1], auf der anderen Seite des Stützpunkts gespiegelt. Die Fugen
## liegen etwa alle 2,5 m, jede zweite Platte ist etwas höher.
func panels(side: float, r: Array) -> void:
	var along_x: bool = r[1] - r[0] > r[3] - r[2]
	var from: float = r[0] if along_x else r[2]
	var length: float = (r[1] if along_x else r[3]) - from
	var count := maxi(roundi(length / 2.5), 1)
	for i in count:
		var a := from + snappedf(length * i / count, 0.125)
		var b := from + snappedf(length * (i + 1) / count, 0.125)
		box_at(side, [a, b, r[2], r[3]] if along_x else [r[0], r[1], a, b], 2.5 + 0.25 * (i % 2), SLAB)


## Sichtschutz des Stützpunkts: Betonplatten außen vor dem Sandsackring. Hinaus geht es vorn in der Mitte und an
## beiden Seiten; hinter jeder Lücke steht eine Blende, um die man links oder rechts herumläuft.
func screens() -> void:
	for side: float in [-1.0, 1.0]:
		for r: Array in [[3.0, 22.5, 85.5, 86.0], [22.0, 22.5, 86.0, 95.0], [22.0, 22.5, 98.0, 104.0], [18.5, 19.0, 93.0, 98.5]]:
			panels(side, r)
	panels(1.0, [-5.0, 5.0, 89.5, 90.0])


## MG-Stellung mit Blick nach Süden: Sandsackbogen (gezeichnet in level_view.gd), Kollision
## aus kleinen Quadern und das Geschütz, das Bots und Spieler bemannen können.
func mg_nest(x: float, z: float) -> void:
	solid(x - 2.25, G, z - 2.25, x + 2.25, G + 0.875, z + 2.25, NEST, "180", "deco")
	var placed := {}
	for k in range(-11, 12):
		var a := deg_to_rad(k * 9.0)
		var at := Vector2(snappedf(x + sin(a) * 1.9, 0.125), snappedf(z + cos(a) * 1.9, 0.125))
		if not placed.has(at):
			placed[at] = true
			solid(at.x - 0.25, G, at.y - 0.25, at.x + 0.25, G + 0.875, at.y + 0.25, SANDBAG, "c")
	out.append("botvehicle 7 %s %s 180" % [num(x), num(z)])


## Zerstörter Panzer, gezeichnet von tank_wreck.gd aus dem deco-Quader (letztes Feld: Drehung in Grad
## plus 360 je Zerstörungsbild). Kollision: Wanne, Turm und bei Bild 1 der abgesprengte Turm samt Rohr.
## `yaw` nur in Vierteldrehungen, 0 blickt nach Norden.
func tank_wreck(x: float, z: float, yaw: int, look: int) -> void:
	var parts := [[-2.25, -3.25, 2.25, 3.25, 0.0, 2.0]]
	if look == 1:
		parts.append_array([[2.75, 0.0, 5.5, 3.0, 0.0, 1.125], [3.875, -3.5, 4.375, 0.0, 0.0, 0.875]])
	else:
		parts.append([-1.375, -1.25, 1.375, 1.875, 2.0, 3.0])
	solid(x - 2.25, G, z - 2.25, x + 2.25, G + 2.0, z + 2.25, WRECK, str(yaw + 360 * look), "deco")
	for p: Array in parts:
		var a := Vector2(p[0], p[1])
		var b := Vector2(p[2], p[3])
		for i in yaw / 90:
			a = Vector2(a.y, -a.x)
			b = Vector2(b.y, -b.x)
		solid(x + minf(a.x, b.x), G + p[4], z + minf(a.y, b.y), x + maxf(a.x, b.x), G + p[5], z + maxf(a.y, b.y), WRECK, "c")


## Kartengrenze quer über eine Straße: lückenlose Panzersperren, dahinter eine zweite Reihe.
## axis "x": Riegel läuft in x bei z = at; `away` (-1/1) zeigt aus der Karte hinaus.
func border(axis: String, u0: float, u1: float, at: float, away: float) -> void:
	var count := int((u1 - u0) / 2.0)
	var first := (u0 + u1) / 2.0 - (count - 1)
	for row in 2:
		for i in count:
			var u := first + i * 2.0
			var v := at + away * (row * 3.0 - 1.25)
			var x := u if axis == "x" else v
			var z := v if axis == "x" else u
			if row == 1 and i % 2 == 1:
				hedgehog(x, z, true)
				continue
			var kind := "solid" if row == 0 else "deco"
			solid(x - 0.75, G, z - 0.75, x + 0.75, G + 1.375, z + 0.75, TOOTH, "", kind)


func house(x0: float, z0: float, x1: float, z1: float, storeys: int, kind := "solid") -> void:
	solid(x0, G, z0, x1, G + storeys * STOREY, z1, HOUSE, "", kind)
	building_floor(x0, z0, x1, z1)


func spots(kind: String, stage: int, list: Array, look: Vector2) -> void:
	for p: Array in list:
		var at := Vector2(p[0], p[1])
		var line := "%s %d %s %s" % [kind, stage, num(at.x), num(at.y)]
		if not kind.ends_with("botspawn"):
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

	# Mitte, von West nach Ost: Markthalle (A), zwei Wohnhäuser, Platz (B), zwei Wohnhäuser, Kirche (C)
	ublock()
	shift = Vector2(-104, -96)
	market_hall()
	shift = Vector2(104, 98)
	church()
	shift = Vector2.ZERO
	wing(-50, 20, -36, 3, "o", -1, true, true)
	wall = BRICK
	wing(36, 20, 50, 3, "w", 1, true, true)
	wall = FACADE

	# Erste Häuserzeile zwischen den Einnahmepunkten und den Stützpunkten
	south_house()
	mirror = 52.0
	south_house()
	mirror = NAN
	for side: float in [-1.0, 1.0]:
		var row := func(a: float, b: float, z0: float, z1: float, storeys: int) -> void:
			house(minf(side * a, side * b), z0, maxf(side * a, side * b), z1, storeys)
		row.call(16, 22, 56, 70, 3)
		row.call(16, 22, -18, -4, 3)
		row.call(106, 120, 58, 74, 4 if side < 0 else 3)
		row.call(106, 120, -20, -4, 3 if side < 0 else 4)
		wall = BRICK if side > 0 else FACADE
		shell(minf(side * 88, side * 103), 60, maxf(side * 88, side * 103), 74)
		wall = FACADE
		shell(minf(side * 88, side * 103), -20, maxf(side * 88, side * 103), -6)
		# Häuser neben den Stützpunkten
		for z: Array in [[118, 137], [-77, -62]]:
			row.call(36, 50, z[0], z[1], 3)
			row.call(62, 80, z[0], z[1], 3 if side * z[0] > 0 else 4)
			row.call(92, 120, z[0], z[1], 4)
	for z: float in [56.0, -24.0]:
		wall = BRICK if z > 0 else FACADE
		wing(-50, z, -36, 3, "o", -1, true, false)
		wall = FACADE
		wing(36, z, 50, 3, "w", 1, true, false)

	# Zweite Häuserreihe zwischen den Einnahmepunkten, offen zu Markthalle und Kirche hin. Im Norden
	# und Süden steht je ein begehbares Haus und schräg gegenüber eine Ruine.
	wall = BRICK
	wing(-80, 20, -62, 4, "w", 1, true, true)
	wing(-80, -24, -62, 3, "w", 1, true, true)
	shell(62, -22, 80, -6)
	wall = FACADE
	wing(62, 20, 80, 4, "o", -1, true, true)
	wing(62, 56, 80, 3, "o", -1, true, true)
	shell(-80, 58, -62, 74)

	# Zweite Häuserzeile vor den Stützpunkten: in der Mitte eine zerschossene Gasse zwischen zwei begehbaren
	# Häusern, daneben je ein begehbares Haus gegenüber einer Ruine, im Norden seitenverkehrt zum Süden.
	for north: bool in [false, true]:
		mirror = 58.0 if north else NAN
		wing(-22, 86, -8, 3, "o", -1, true, true)
		wall = BRICK
		wing(8, 86, 22, 3, "w", 1, true, true)
		wall = FACADE
		for x: float in [-6.5, 6.25]:
			for z: float in [93.0, 95.5, 98.5, 101.0]:
				rubble(x + rng.randf_range(-0.4, 0.4), z, rng.randf_range(0.8, 1.6))
		mirror = NAN
		var z0 := -54.0 if north else 86.0
		var side := -1.0 if north else 1.0
		shell(minf(side * 36, side * 50), z0 + 2, maxf(side * 36, side * 50), z0 + 18)
		shell(minf(side * 62, side * 80), z0 + 2, maxf(side * 62, side * 80), z0 + 18)
		wall = BRICK if north else FACADE
		wing(minf(side * -36, side * -50), z0, maxf(side * -36, side * -50), 3, "w" if north else "o", -1, true, true)
		wall = FACADE if north else BRICK
		wing(minf(side * -62, side * -80), z0, maxf(side * -62, side * -80), 4, "o" if north else "w", 1, true, true)
		wall = FACADE
		for s: float in [-1.0, 1.0]:
			house(minf(s * 88, s * 102), z0 + 2, maxf(s * 88, s * 102), z0 + 18, 3 if s == side else 4)
			shell(minf(s * 105, s * 120), z0 + 2, maxf(s * 105, s * 120), z0 + 17)

	# Stützpunkte: Süden Spieler, Norden Verteidiger
	shift = Vector2(0, 30)
	base(0)
	shift = Vector2(0, -30)
	mirror = 60.0
	base(1)
	mirror = NAN
	shift = Vector2.ZERO

	# Rand: Häuserfronten und dazwischen auf jeder Straße Panzersperren
	var fronts_x := [[-120, -88], [-80, -62], [-50, -36], [-24, 24], [36, 50], [62, 80], [88, 120]]
	var fronts_z := [[-92, -61], [-53, -34], [-23, -4], [9, 43], [56, 75], [87, 105], [117, 152]]
	for k in 3:
		# Dahinter läuft die Stadt als Kulisse im Dunst weiter.
		var kind := "solid" if k == 0 else "deco"
		var gap := k * 19.0
		for i in fronts_x.size():
			var fx: Array = fronts_x[i]
			house(fx[0], ZMIN - 12 - gap, fx[1], ZMIN + 2 - gap, 3 + (i + k) % 2, kind)
			house(fx[0], ZMAX - 2 + gap, fx[1], ZMAX + 12 + gap, 4 - (i + k) % 2, kind)
		for i in fronts_z.size():
			var fz: Array = fronts_z[i]
			house(XMIN - 12 - gap, fz[0], XMIN + 2 - gap, fz[1], 4 - (i + k) % 2, kind)
			house(XMAX - 2 + gap, fz[0], XMAX + 12 + gap, fz[1], 3 + (i + k) % 2, kind)
	for u: Array in [[-128, -120], [-88, -80], [-62, -50], [-36, -24], [24, 36], [50, 62], [80, 88], [120, 128]]:
		border("x", u[0], u[1], ZMIN, -1.0)
		border("x", u[0], u[1], ZMAX, 1.0)
	for u: Array in [[-61, -53], [-34, -23], [-4, 9], [43, 56], [75, 87], [105, 117]]:
		border("z", u[0], u[1], XMIN, -1.0)
		border("z", u[0], u[1], XMAX, 1.0)

	# Panzersperren vor dem Platz wie in konzept.png
	for side: float in [-1.0, 1.0]:
		tooth(side * 5.0, 42.5)
		tooth(side * 6.5, 44.75)
		tooth(side * 8.0, 47.0)
		double_x(side * 11.0, 43.5, side)
		tooth(side * 11.5, 48.5)
		double_x(side * 16.5, 44.0, side)
		tooth(side * 20.0, 47.0)

	# Zerstörte Panzer auf den Straßen: x, z, Blickrichtung, Zerstörungsbild
	for w: Array in [[-31, 67, 180, 0], [29.75, -11.5, 0, 2], [-95, 52, 90, 2], [45.5, 48, 270, 0], [-85, 17, 0, 0], [85, 25.5, 180, 2],
			[-94.5, 2, 270, 1], [99.5, 0, 90, 0], [-57.5, 63.5, 0, 2], [58, -8.5, 180, 0], [-71.5, 9, 270, 1], [71.5, 49, 90, 1],
			[1.5, 97, 180, 2], [-1.5, -38, 0, 0], [-30.5, 96, 0, 1], [84, 96, 180, 0], [30.5, -43, 180, 0], [-84, -46, 0, 2], [70, 111, 90, 2], [-70, -58, 270, 0]]:
		tank_wreck(w[0], w[1], w[2], w[3])
	# Sandsäcke
	for p: Array in [[-114, -109, 46], [-99, -94, 46], [-46, -41, 44], [40, 45, 43.5], [-114, -109, 11], [-98, -93, 11], [94, 99, 5], [109, 114, 5],
			[-46, -41, 14], [40, 45, 14], [-96, -91, 80], [91, 96, 80],
			[-77, -72, 44], [72, 77, 14], [-70, -65, -2], [65, 70, 80],
			[-46, -41, 110], [41, 46, 110], [-75, -70, 82], [-100, -95, 110], [95, 100, 110], [41, 46, -29], [-46, -41, -30], [70, 75, -29], [-112, -107, -29], [95, 100, -58]]:
		solid(p[0], G, p[2], p[1], G + 1.0, p[2] + 1.0, SANDBAG)

	# Je Einnahmepunkt eine MG-Stellung im Kreis, mit Schussfeld nach Süden
	mg_nest(-104.0, 36.5)
	mg_nest(3.5, 37.5)
	mg_nest(104.0, 36.0)

	# Posten: [x, z] am Boden oder [x, z, Etage]
	var south := Vector2(0, 122)
	spots("spawn", 0, [[-8, 121], [-5, 123], [-2, 121], [1, 123], [4, 121], [7, 123], [10, 121], [-10, 124]], Vector2(0, 30))
	spots("spawn", 1, [[-104, 33.5], [-111, 33], [-97, 33], [-110, 25], [-98, 25], [-104, 23]], Vector2(0, 30))
	spots("spawn", 2, [[-3, 28], [0, 32], [3, 28], [-5, 31], [-2, 34], [2, 34], [5, 31], [-4, 37]], Vector2(104, 30))
	for stage in 3:
		spots("botspawn", stage, [[-10, -63], [0, -61], [10, -63]], Vector2.ZERO)
	spots("guard", 0, [[-104, 33.5], [-109, 39.5, 1], [-98, 39.5, 1], [-111, 33], [-97, 33], [-78.5, 34.5, 1], [-104, 45], [-110, 25],
		[-98, 25], [-104, 23], [-109, 39.5], [-78.5, 34.5, 2]], south)
	spots("guard", 1, [[0, 26], [-1.5, 18.5, 2], [-6, 31], [6, 31], [-17.5, 38.5, 1], [17.5, 38.5, 1], [0.5, 53], [0, 22.5],
		[0.5, 18.5, 1], [-13.5, 28.5, 1], [13.5, 34.5, 1], [3, 46], [17.5, 38.5, 2], [-17.5, 38.5, 2]], south)
	spots("guard", 2, [[104, 33], [106, 50.5, 2], [99, 28], [109, 28], [98, 40, 1], [112, 40, 1], [106, 50.5, 3], [78.5, 28.5, 1],
		[89, 48], [119, 48], [104, 22], [78.5, 28.5, 2]], south)
	# Gegenrichtung (spots an z = 30 gespiegelt): Start im Norden, Nachschub der Verteidiger aus dem Süden
	spots("rev spawn", 2, [[-8, -61], [-5, -63], [-2, -61], [1, -63], [4, -61], [7, -63], [10, -61], [-10, -64]], Vector2(0, 30))
	for stage in 3:
		spots("rev botspawn", stage, [[-10, 123], [0, 121], [10, 123]], Vector2.ZERO)

	scatter()

	# Erst jetzt, damit der Sichtschutz die verstreuten Sperren und Trichter nicht verschiebt
	shift = Vector2(0, 30)
	screens()
	shift = Vector2(0, -30)
	mirror = 60.0
	screens()
	mirror = NAN
	shift = Vector2.ZERO

	var head := PackedStringArray([
		"# Coast Zero – Level \"Stadt\". Erzeugt von tools/make_stadt.gd, nicht von Hand ändern.", "look fein blender asphalt",
		"bounds %d %d %d %d" % [XMIN, XMAX, ZMIN, ZMAX], "labels A B C", "sky 9cc3e2 0.005",
		"# grid x0 z0 abstand spalten zeilen, danach je Zeile r: Höhen in Dezimetern",
		"grid %d %d 10 %d %d" % [XMIN, ZMIN, (XMAX - XMIN) / 10 + 1, (ZMAX - ZMIN) / 10 + 1]])
	for j in (ZMAX - ZMIN) / 10 + 1:
		head.append("r" + " 20".repeat((XMAX - XMIN) / 10 + 1))
	head.append("# paint kantenlänge spalten zeilen, danach je Zeile p: ein Zeichen je Bodenfeld (nur Optik)")
	head.append("paint 1 %d %d" % [XMAX - XMIN, ZMAX - ZMIN])
	for row in paint:
		head.append("p " + row.get_string_from_ascii())
	head.append("# solid x0 y0 z0 x1 y1 z1 material [dunkle Seite, c = nur Kollision, Zahl = Drehung]: Quader mit Ober- und Unterseite; deco ohne Kollision")
	head.append("obj 0 -104 29 9 Markthalle")
	head.append("obj 1 0 30 8.5 Platz")
	head.append("obj 2 104 28 9 Kirche")
	var path := "res://level/stadt.txt"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("\n".join(head) + "\n" + "\n".join(out) + "\n")
	file.close()
	# Schränke an den Zielen (tools/lockers.py, nur Python-Standardbibliothek)
	OS.execute("python3", [ProjectSettings.globalize_path("res://").path_join("../tools/lockers.py"), ProjectSettings.globalize_path(path)])
	print("%d Quader mit Kollision, %d KB" % [solids, FileAccess.get_file_as_bytes(path).size() / 1024])
	quit()
