extends RefCounted
## Einstürzende Dächer und Türme: Das Bauteil bricht an unregelmäßigen Rissen, die Stücke fallen mit echter Schwerkraft
## und bleiben liegen, wo sie aufschlagen. Der Plan hängt nur von Map und Dach ab: Alle Clients sehen denselben Einsturz,
## und wer später beitritt, sieht dieselben Trümmer. Nur Optik, nichts davon hält auf; deshalb liegt alles flach.
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.

const M := preload("res://scripts/models.gd")
const Surfaces := preload("res://scripts/surfaces.gd")
const G := 9.8
## Farben, die als Blech brechen statt als Platte
const SHEETS := ["corrugated", "steel", "hull"]
const WOODEN := ["wood", "deck_wood"]

var level: LevelData
var _plans := {}
var _meshes := {}
var _rng := RandomNumberGenerator.new()


## Einsturz von Dach `roof`: {pieces, length, crash, tip}. `top` ist das Turm- oder Hallenmodell oder null.
## Ein Stück: mesh, from (Lage am Bau), loose (Lage beim Losbrechen), to (Endlage), start, secs, rise, flutter, late.
func plan(roof: int, color: String, top: Node3D) -> Dictionary:
	if _plans.has(roof):
		return _plans[roof]
	_rng.seed = 7001 + roof
	var w: Dictionary = level.walls[roof]
	var out := {"pieces": [], "crash": 0.0, "length": 0.0, "tip": Vector3.ZERO, "tower": false}
	if top != null and w.max.x - w.min.x < 20.0:
		_tower(out, roof, top)
	elif top != null:
		_arch(out, top.position)
	else:
		_flat(out, w.min, w.max, color)
	for p: Dictionary in out.pieces:
		out.length = maxf(out.length, p.start + p.secs)
	_plans[roof] = out
	return out


## Lage eines Stücks `t` Sekunden nach Beginn.
func pose(plan_: Dictionary, p: Dictionary, t: float) -> Transform3D:
	if t <= p.start:
		return tilt(plan_, t) * (p.from as Transform3D) if plan_.tower and not p.late else p.from
	var s := minf(t - p.start, p.secs)
	var k: float = s / p.secs
	var a: Vector3 = p.loose.origin
	var b: Vector3 = p.to.origin
	var at := a.lerp(b, k)
	at.y = a.y + p.rise * s - 0.5 * G * s * s
	at.y += (b.y - (a.y + p.rise * p.secs - 0.5 * G * p.secs * p.secs)) * k
	var turn := Quaternion(p.loose.basis).slerp(Quaternion(p.to.basis), smoothstep(0.0, 1.0, k))
	var basis := Basis(turn)
	if p.flutter > 0.0:  # Bleche segeln
		basis = basis * Basis(Vector3.RIGHT, sin(k * 9.0) * p.flutter * (1.0 - k)) * Basis(Vector3.BACK, cos(k * 7.0) * p.flutter * (1.0 - k) * k)
	return Transform3D(basis, at)


## Bewegung eines Turms, solange er noch zusammenhält: Er sackt in den weggebrochenen Fuß und kippt immer schneller.
func tilt(plan_: Dictionary, t: float) -> Transform3D:
	var foot: Vector3 = plan_.foot
	var sink := minf(plan_.sink, 0.5 * G * t * t)
	var turn := Basis(plan_.axis, 1.5 * pow(t / plan_.fall, 2.4))
	return Transform3D(Basis.IDENTITY, foot) * Transform3D(turn, Vector3.ZERO) * Transform3D(Basis.IDENTITY, -foot - Vector3(0, sink, 0))


## Alle Stücke in Endlage als ein Mesh.
func ruin(plan_: Dictionary) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p: Dictionary in plan_.pieces:
		st.append_from(p.mesh, 0, p.to)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = Surfaces.baked()
	return mi


## Zeigt den Einsturz unter `parent`; am Ende verschwinden die Stücke, dann stehen die Trümmer in der Map.
## Wo schon vorher ein Loch im Dach war (`gaps`), sieht man die Stücke erst kurz vor dem Aufschlag.
func play(parent: Node3D, plan_: Dictionary, top: Node3D, gaps: Array[Rect2] = []) -> void:
	var root := Node3D.new()
	parent.add_child(root)
	var cabin: Node3D = null
	if plan_.tower:
		cabin = top.duplicate()
		cabin.visible = true
		root.add_child(cabin)
	var nodes: Array[MeshInstance3D] = []
	var gone: Array[bool] = []
	for p: Dictionary in plan_.pieces:
		var mi := MeshInstance3D.new()
		mi.mesh = p.mesh
		mi.material_override = Surfaces.baked()
		root.add_child(mi)
		nodes.append(mi)
		var over := Vector2(p.from.origin.x, p.from.origin.z)
		gone.append(gaps.any(func(r: Rect2) -> bool: return r.has_point(over)))
	var step := func(t: float) -> void:
		for i in nodes.size():
			var p: Dictionary = plan_.pieces[i]
			nodes[i].visible = (t >= p.start or not p.late) and (not gone[i] or t > p.start + p.secs * 0.75)
			nodes[i].transform = pose(plan_, p, t)
		if cabin != null:
			cabin.visible = t < plan_.crash
			cabin.transform = tilt(plan_, t) * top.transform
	step.call(0.0)
	var tw := root.create_tween()
	tw.tween_method(step, 0.0, plan_.length, plan_.length)
	tw.tween_interval(0.05)
	tw.tween_callback(root.queue_free)


## --- Löcher im Dach ---

## Dach mit Löchern zu Dach `roof` oder null, solange es heil ist oder ganz liegt. `falling`: Felder, deren Stück noch fällt.
func broken(roof: int, color: String, falling: Dictionary) -> MeshInstance3D:
	var c := ceiling(roof)
	if c.is_empty() or level.walls[roof].felled or gaps(c).is_empty():
		return null
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k: int in c.count.x * c.count.y:
		var n: int = c.wall + k
		if level.walls[n].felled:
			if not falling.has(n):
				var p := panel_piece(n, color)
				st.append_from(p.mesh, 0, p.to)
		else:
			_panel(st, c, Vector2i(k % c.count.x, k / c.count.x), color)
	_beams(st, c, color)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = Surfaces.baked()
	return mi


func ceiling(roof: int) -> Dictionary:
	for c in level.ceilings:
		if c.roof == roof:
			return c
	return {}


## Grundrisse der fehlenden Felder
func gaps(c: Dictionary) -> Array[Rect2]:
	var out: Array[Rect2] = []
	if c.is_empty():
		return out
	for n in range(c.wall, c.wall + c.count.x * c.count.y):
		var w := level.walls[n]
		if w.felled:
			out.append(Rect2(w.min.x, w.min.z, w.max.x - w.min.x, w.max.z - w.min.z))
	return out


## Stück aus Dachfeld `n`: fällt ins Haus und bleibt dort liegen.
func panel_piece(n: int, color: String) -> Dictionary:
	var w := level.walls[n]
	_rng.seed = 9001 + n
	var size: Vector3 = w.max - w.min
	var at: Vector3 = (w.min + w.max) / 2.0
	at.y = w.max.y - 0.1
	var sheet := color in SHEETS
	var thick := 0.1 if sheet or color in WOODEN else minf(size.y, 0.42)
	var mesh: Mesh
	if sheet:
		mesh = _sheet(Vector2(size.x, size.z) * 0.95, color, n % 4)
	else:
		var flat := Vector2(size.x, size.z) * _rng.randf_range(0.7, 0.95)
		mesh = _slab(_crack(flat, Vector2i.ONE, 0.25)[0][1], thick, color, "turf" if level.fine_look and color == "concrete" else color, color in ["concrete", "stone"])
	var to := _lie(at.x + _rng.randf_range(-0.6, 0.6), at.z + _rng.randf_range(-0.6, 0.6), thick, 1.6, 0.15)
	var out := {"pieces": []}
	var from := Transform3D(Basis.IDENTITY, at)
	_add(out, mesh, from, from, to, _rng.randf_range(0.0, 0.08), 0.0, 0.3 if sheet else 0.0)
	return out.pieces[0]


func _stands(c: Dictionary, cell: Vector2i) -> bool:
	return Rect2i(Vector2i.ZERO, c.count).has_point(cell) and not level.walls[c.wall + cell.y * c.count.x + cell.x].felled


func _inside(c: Dictionary, cell: Vector2i) -> bool:
	return Rect2i(Vector2i.ZERO, c.count).has_point(cell)


## Oberfläche des Dachs an einer Stelle: [Höhe, Normale]
func _skin(c: Dictionary, z: float) -> Array:
	var r: Dictionary = level.walls[c.roof]
	if not c.arched:
		return [r.max.y, Vector3.UP]
	var foot: float = r.min.y - LevelData.BUILDINGS.hangar.lift
	var middle: float = (r.min.z + r.max.z) / 2.0
	var u := clampf((z - middle) / 22.0, -1.0, 1.0)
	return [foot + maxf(LevelData.hangar_arch(u), 9.62) + 0.25, Vector3(0, 1, 0.23 * u / sqrt(1.0 - u * u * 0.92))]


const CUTS := 4


## Punkt am Rand eines Felds (in Viertelschritten); grenzt ein Loch an, ist er für alle Felder gleich ausgefranst.
func _knot(c: Dictionary, at: Vector2i) -> Vector2:
	var r: Dictionary = level.walls[c.roof]
	var span := Vector2((r.max.x - r.min.x) / c.count.x, (r.max.z - r.min.z) / c.count.y)
	var p := Vector2(r.min.x, r.min.z) + Vector2(at) / CUTS * span
	var stand := 0
	var open := 0
	for dx: int in ([-1, 0] if at.x % CUTS == 0 else [0]):
		for dy: int in ([-1, 0] if at.y % CUTS == 0 else [0]):
			var cell := Vector2i(floori(float(at.x) / CUTS) + dx, floori(float(at.y) / CUTS) + dy)
			if _inside(c, cell):
				if _stands(c, cell):
					stand += 1
				else:
					open += 1
	if open == 0 or stand == 0:
		return p
	var h := hash([c.roof, at.x, at.y])
	var shift := Vector2(((h & 255) / 255.0 - 0.5), ((h >> 8 & 255) / 255.0 - 0.5)) * 0.55
	# Der Umriss des Dachs bleibt gerade.
	if at.x == 0 or at.x == c.count.x * CUTS:
		shift.x = 0.0
	if at.y == 0 or at.y == c.count.y * CUTS:
		shift.y = 0.0
	return p + shift


## Ein stehendes Feld: oben, unten und dort, wo ein Loch oder der Dachrand ist, die Seite.
func _panel(st: SurfaceTool, c: Dictionary, cell: Vector2i, color: String) -> void:
	var r: Dictionary = level.walls[c.roof]
	var sheet := color in SHEETS
	var bunker: bool = level.fine_look and color == "concrete" and minf(r.max.x - r.min.x, r.max.z - r.min.z) > 4.0
	var thick: float = 0.06 if sheet else 0.12 if color in WOODEN else r.max.y - r.min.y
	var ring: Array[Vector2] = []
	var beside: Array[Vector2i] = []  # Nachbarfeld hinter der Kante, die hier beginnt
	var base := cell * CUTS
	var torn := false
	for dx: int in [-1, 0, 1]:
		for dy: int in [-1, 0, 1]:
			var next := cell + Vector2i(dx, dy)
			torn = torn or _inside(c, next) and not _stands(c, next)
	var steps := range(0, CUTS, 1 if torn else CUTS)  # Fern vom Loch genügen die Ecken.
	for k: int in steps:
		ring.append(_knot(c, base + Vector2i(k, 0)))
		beside.append(cell + Vector2i(0, -1))
	for k: int in steps:
		ring.append(_knot(c, base + Vector2i(CUTS, k)))
		beside.append(cell + Vector2i(1, 0))
	for k: int in steps:
		ring.append(_knot(c, base + Vector2i(CUTS - k, CUTS)))
		beside.append(cell + Vector2i(0, 1))
	for k: int in steps:
		ring.append(_knot(c, base + Vector2i(0, CUTS - k)))
		beside.append(cell + Vector2i(-1, 0))
	if bunker:  # wie das heile Dach: Beton steht über, darauf liegt Erde
		var earth: Array[Vector2] = []
		for p in ring:
			earth.append(p.clamp(Vector2(r.min.x, r.min.z) + Vector2(0.5, 0.5), Vector2(r.max.x, r.max.z) - Vector2(0.5, 0.5)))
		_plate(st, c, earth, beside, 0.18, 0.2, "turf", "adobe_dark", "adobe_dark")
		for k in ring.size():
			var out := Vector2(0.12, 0.12)
			var p := ring[k]
			ring[k] += Vector2(out.x if is_equal_approx(p.x, r.max.x) else -out.x if is_equal_approx(p.x, r.min.x) else 0.0, out.y if is_equal_approx(p.y, r.max.z) else -out.y if is_equal_approx(p.y, r.min.z) else 0.0)
	_plate(st, c, ring, beside, 0.0, thick, color, "corrugated_in" if color == "corrugated" else color, color if sheet or color in WOODEN else "rubble")
	var h := hash([c.roof, cell.x, cell.y, 5])
	for k in ring.size():
		if not _inside(c, beside[k]):
			if sheet and not c.arched:  # Traufe bis auf die Wand hinab
				_paint(st, color)
				var a := ring[k]
				var b := ring[(k + 1) % ring.size()]
				_quad(st, Vector3(a.x, r.max.y, a.y), Vector3(a.x, r.min.y, a.y), Vector3(b.x, r.min.y, b.y), Vector3(b.x, r.max.y, b.y))
			continue
		if _stands(c, beside[k]):
			continue
		var a := ring[k]
		var b := ring[(k + 1) % ring.size()]
		var out := Vector2(beside[k] - cell)
		var top: Array = _skin(c, (a.y + b.y) / 2.0)
		if sheet:  # aufgebogene und herabhängende Blechfetzen
			var long := 0.15 + 0.5 * ((h >> (k % 12)) & 7) / 7.0
			var dip := long * (0.9 if (h >> k) & 3 else -0.5)
			var tip := (a + b) / 2.0 + out * long
			var y: float = top[0]
			_paint(st, color)
			for flip: bool in [false, true]:
				var tri := [Vector3(a.x, _skin(c, a.y)[0], a.y), Vector3(b.x, _skin(c, b.y)[0], b.y), Vector3(tip.x, y - dip, tip.y)]
				if flip:
					tri.reverse()
				_triangle(st, tri[0], tri[1], tri[2])
		elif color in ["concrete", "stone"] and (h >> k) & 1 == 0:  # Bewehrung
			_paint(st, "rust")
			var m := (a + b) / 2.0
			var y: float = r.max.y - 0.14 - 0.2 * ((h >> k) & 2)/2.0 * minf(thick, 0.5)
			var reach := 0.3 + 0.6 * ((h >> (k % 9)) & 7) / 7.0
			_stick(st, Vector3(m.x - out.x * 0.2, y, m.y - out.y * 0.2), Vector3(m.x + out.x * reach, y - reach * 0.35, m.y + out.y * reach), 0.018)


## Platte über dem Umriss `ring` (Uhrzeigersinn von oben), `lift` über dem Dach; Seiten nur an Löchern und am Rand.
func _plate(st: SurfaceTool, c: Dictionary, ring: Array[Vector2], beside: Array[Vector2i], lift: float, thick: float, upper: String, lower: String, edge: String) -> void:
	var mid := Vector2.ZERO
	for p in ring:
		mid += p / ring.size()
	var down := Vector3(0, thick, 0)
	var tops: Array[Vector3] = []
	var normals: Array[Vector3] = []
	for p: Vector2 in ring + ([mid] as Array[Vector2]):
		var s := _skin(c, p.y)
		tops.append(Vector3(p.x, s[0] + lift, p.y))
		normals.append((s[1] as Vector3).normalized())
	var last := ring.size()
	_paint(st, upper)
	for k in last:
		for i: int in [last, k, (k + 1) % last]:
			st.set_normal(normals[i])
			st.add_vertex(tops[i])
	_paint(st, lower)
	for k in last:
		for i: int in [last, (k + 1) % last, k]:
			st.set_normal(-normals[i])
			st.add_vertex(tops[i] - down)
	for k in last:
		if not _stands(c, beside[k]):
			_paint(st, edge if _inside(c, beside[k]) else upper if upper != "turf" else edge)
			var next := (k + 1) % last
			_quad(st, tops[k], tops[k] - down, tops[next] - down, tops[next])


func _triangle(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.set_normal((c - a).cross(b - a).normalized())
	for v: Vector3 in [a, b, c]:
		st.add_vertex(v)


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_triangle(st, a, b, c)
	_triangle(st, a, c, d)


## Stab mit Normalen; `_bar` überlässt sie generate_normals.
func _stick(st: SurfaceTool, a: Vector3, b: Vector3, half: float, tall := 0.0) -> void:
	var way := (b - a).normalized()
	var side := way.cross(Vector3.UP).normalized() * half
	var up := side.normalized().cross(way) * (tall if tall > 0.0 else half)
	var ring := [side + up, side - up, -side - up, -side + up]
	for k in 4:
		_quad(st, a + ring[k], b + ring[k], b + ring[(k + 1) % 4], a + ring[(k + 1) % 4])
	_quad(st, b + ring[0], b + ring[1], b + ring[2], b + ring[3])
	_quad(st, a + ring[3], a + ring[2], a + ring[1], a + ring[0])


## Träger unter Blechdächern: Über einem Loch sind sie abgebrochen und hängen ein Stück hinein.
func _beams(st: SurfaceTool, c: Dictionary, color: String) -> void:
	if not color in SHEETS and not color in WOODEN:
		return
	var r: Dictionary = level.walls[c.roof]
	var size: Vector3 = r.max - r.min
	var along: int = 1 if c.arched or size.z <= size.x else 0  # 1: laufen in z
	var wide: float = size.x if along == 1 else size.z
	var count := 11 if c.arched else clampi(roundi(wide / 2.4) + 1, 2, 12)
	var cells: int = c.count[along]
	var step: float = (size.z if along == 1 else size.x) / cells
	_paint(st, "iron" if c.arched else "deck_wood")
	var half := 0.16 if c.arched else 0.08
	for i in count:
		var u := i / (count - 1.0) if c.arched else lerpf(0.02, 0.98, i / (count - 1.0))
		var lane := clampi(int(u * c.count[1 - along]), 0, c.count[1 - along] - 1)
		var point := func(s: float) -> Vector3:
			var p := Vector3(r.min.x + u * size.x, 0, r.min.z + s) if along == 1 else Vector3(r.min.x + s, 0, r.min.z + u * size.z)
			p.y = _skin(c, p.z)[0] - (0.07 if c.arched else 0.22)
			return p
		var whole := func(j: int) -> bool: return _stands(c, Vector2i(lane, j) if along == 1 else Vector2i(j, lane))
		for j in cells:
			if whole.call(j):
				_stick(st, point.call(j * step), point.call((j + 1) * step), half, 0.14)
			else:
				for side: int in [-1, 1]:
					if j + side >= 0 and j + side < cells and whole.call(j + side):
						var stub := 0.35 + 0.35 * (hash([c.roof, i, j, side]) % 100) / 100.0
						var a: Vector3 = point.call((j + (0 if side < 0 else 1)) * step)
						var b: Vector3 = point.call((j + (stub if side < 0 else 1.0 - stub)) * step)
						_stick(st, a, b - Vector3(0, stub * 0.5, 0), half * 0.9, 0.12)


## --- Pläne ---

func _add(out: Dictionary, mesh: Mesh, from: Transform3D, loose: Transform3D, to: Transform3D, start: float, rise := 0.0, flutter := 0.0, late := false) -> void:
	var drop := maxf(loose.origin.y - to.origin.y, 0.0)
	var secs := maxf((rise + sqrt(rise * rise + 2.0 * G * drop)) / G, 0.22)
	out.pieces.append({"mesh": mesh, "from": from, "loose": loose, "to": to, "start": start, "secs": secs, "rise": rise, "flutter": flutter, "late": late})


## Liegend auf dem Boden, dem Gelände angepasst. `reach` ist die größte Ausdehnung: Lange Stücke liegen flacher.
func _lie(x: float, z: float, thick: float, reach: float, stack := 0.25) -> Transform3D:
	var n := Vector3(level.height(x - 1.0, z) - level.height(x + 1.0, z), 2.0, level.height(x, z - 1.0) - level.height(x, z + 1.0)).normalized()
	var lean := minf(0.32, 0.55 / maxf(reach, 0.5))
	var basis := Basis(Quaternion(Vector3.UP, n)) * Basis(Vector3.UP, _rng.randf() * TAU)
	basis = basis * Basis(Vector3.RIGHT, _rng.randf_range(-lean, lean)) * Basis(Vector3.BACK, _rng.randf_range(-lean, lean))
	if _rng.randf() < 0.4:
		basis = basis * Basis(Vector3.RIGHT, PI)
	return Transform3D(basis, Vector3(x, level.height(x, z) + thick * 0.4 + _rng.randf_range(0.0, stack), z))


## Flaches Dach: bricht in der Mitte zuerst durch.
func _flat(out: Dictionary, lo: Vector3, hi: Vector3, color: String) -> void:
	var size := hi - lo
	var c := (lo + hi) / 2.0
	var sheet := color in SHEETS
	var wooden := color in WOODEN
	var cell := Vector2(0.95, 2.8) if wooden else Vector2(2.7, 2.7) if sheet else Vector2(2.1, 2.1)
	if wooden and size.x > size.z:
		cell = Vector2(cell.y, cell.x)
	var count := Vector2i(clampi(roundi(size.x / cell.x), 2, 14), clampi(roundi(size.z / cell.y), 2, 14))
	var thick := 0.12 if wooden else minf(size.y, 0.42)
	var green := level.fine_look and color == "concrete"
	var delay := func(at: Vector3) -> float:
		return 0.04 + 0.32 * Vector2((at.x - c.x) / size.x, (at.z - c.z) / size.z).length() * 1.4 + _rng.randf_range(0.0, 0.1)
	if sheet:
		var span := Vector2(size.x / count.x, size.z / count.y)
		for i in count.x:
			for j in count.y:
				var at := Vector3(lo.x + (i + 0.5) * span.x, hi.y - 0.08, lo.z + (j + 0.5) * span.y)
				_loose_roof(out, _sheet(span * 1.04, color, _rng.randi() % 4), Transform3D(Basis.IDENTITY, at), c, 0.1, span.length(), delay.call(at), 0.35)
	else:
		for part: Array in _crack(Vector2(size.x, size.z), count, 0.1 if wooden else 0.34):
			var at := Vector3(c.x + part[0].x, hi.y - thick / 2.0, c.z + part[0].y)
			var mesh := _slab(part[1], thick, color, "turf" if green else color, color == "concrete" or color == "stone")
			_loose_roof(out, mesh, Transform3D(Basis.IDENTITY, at), c, thick, cell.length(), delay.call(at), 0.0)
	# Balken unter dem Dach, in der Mitte durchgebrochen
	if sheet or wooden:
		var long_x := size.x >= size.z
		var half := (size.z if long_x else size.x) / 2.0
		var n := clampi(roundi(maxf(size.x, size.z) / 2.4), 2, 10)
		for i in n:
			for side: float in [-0.5, 0.5]:
				var along := (float(i) + 0.5) / n - 0.5
				var at := c + (Vector3(along * size.x, 0, side * half) if long_x else Vector3(side * half, 0, along * size.z))
				at.y = lo.y - 0.05
				_loose_roof(out, _beam(half * _rng.randf_range(0.86, 0.98), "deck_wood" if not wooden else "wood", 0.0), Transform3D(Basis(Vector3.UP, PI / 2.0) if long_x else Basis.IDENTITY, at), c, 0.18, half, delay.call(at), 0.0)
	out.crash = sqrt(2.0 * maxf(lo.y - level.height(c.x, c.z), 0.5) / G) + 0.15


func _loose_roof(out: Dictionary, mesh: Mesh, from: Transform3D, c: Vector3, thick: float, reach: float, start: float, flutter: float) -> void:
	var away := Vector3(from.origin.x - c.x, 0, from.origin.z - c.z)
	var shift := away.normalized() * _rng.randf_range(-0.7, 0.9) + Vector3(_rng.randf_range(-0.5, 0.5), 0, _rng.randf_range(-0.5, 0.5))
	var spot := from.origin + shift
	_add(out, mesh, from, from, _lie(spot.x, spot.z, thick, reach), start, 0.0, flutter)


## Bogendach einer Halle: Bleche und die Rippen darunter, der Einsturz läuft von der Mitte nach außen.
func _arch(out: Dictionary, base: Vector3) -> void:
	const HALF := Vector2(21.5, 22.0)
	const COLUMNS := 7
	const ROWS := 8
	var crown := func(u: float) -> Vector3: return Vector3(0, maxf(LevelData.hangar_arch(clampf(u, -1.0, 1.0)), 9.62), u * HALF.y)
	var c := base
	var wait := func(at: Vector3) -> float: return 0.05 + Vector2(at.x - c.x, at.z - c.z).length() * 0.009 + _rng.randf_range(0.0, 0.14)
	for j in ROWS:
		var p: Vector3 = crown.call(float(j) / ROWS * 2.0 - 1.0)
		var q: Vector3 = crown.call(float(j + 1) / ROWS * 2.0 - 1.0)
		var lean := Basis(Vector3.RIGHT, -atan2(q.y - p.y, q.z - p.z))
		for i in COLUMNS:
			var at := base + (p + q) / 2.0 + Vector3(((i + 0.5) / COLUMNS * 2.0 - 1.0) * HALF.x, 0.25, 0)
			# Jede Bahn reißt noch einmal quer, sonst wären die Bleche zu groß.
			for part: float in [-0.25, 0.25]:
				var width := HALF.x * 2.0 / COLUMNS
				var spot := at + Vector3(part * width, 0, 0)
				_loose_roof(out, _sheet(Vector2(width / 2.0, p.distance_to(q)), "corrugated", _rng.randi() % 4), Transform3D(lean, spot), c, 0.12, 5.5, wait.call(spot), 0.3)
	for i in 11:
		var x := (i / 10.0 * 2.0 - 1.0) * HALF.x
		for j in 6:
			var p: Vector3 = crown.call(j / 3.0 - 1.0)
			var q: Vector3 = crown.call((j + 1) / 3.0 - 1.0)
			var at := base + (p + q) / 2.0 + Vector3(x, 0.1, 0)
			var beam := _beam(p.distance_to(q) * 0.97, "iron", 0.55)
			var from := Transform3D(Basis(Vector3.RIGHT, -atan2(q.y - p.y, q.z - p.z)), at)
			var to := _lie(at.x + _rng.randf_range(-1.5, 1.5), at.z + _rng.randf_range(-1.5, 1.5), 0.3, 9.0)
			to.basis = to.basis * Basis(Vector3.BACK, PI / 2.0)  # Der Bogen liegt auf der Seite.
			_add(out, beam, from, from, to, wait.call(at) + 0.1)
	out.crash = 1.5


## Turm: Der Fuß bricht weg, er sackt ab, kippt und zerbricht im Fallen von unten nach oben. Die Kanzel zerschellt am Boden.
func _tower(out: Dictionary, roof: int, top: Node3D) -> void:
	var w: Dictionary = level.walls[roof]
	var foot := top.position
	var shaft := {}
	for part: Dictionary in level.walls:
		if part.roof == roof and part.frame and part.max.y - part.min.y > 10.0:
			shaft = part
	var stone := not shaft.is_empty()
	var cab: float = (w.min.y + w.max.y) / 2.0 - foot.y
	var way := _free_way(foot, cab + 6.0, 6.5 if stone else 2.6, roof)
	out.tower = true
	out.foot = foot
	out.axis = Vector3.UP.cross(way)
	out.sink = shaft.min.y - foot.y if stone else 0.0
	out.fall = 0.66 * sqrt(cab)
	var t := 0.0
	var low := 3.6 if stone else 1.3
	while t < out.fall * 1.3:
		t += 1.0 / 60.0
		var at := tilt(out, t) * (foot + Vector3(0, cab, 0))
		if at.y - level.height(at.x, at.z) < low:
			break
	out.crash = t
	out.tip = way * (cab - out.sink)
	if stone:
		_shaft(out, shaft)
	# Kanzel: beim Aufschlag geplatzte Einzelteile
	var here := tilt(out, t)
	var speed: Vector3 = (here * (foot + Vector3(0, cab, 0)) - tilt(out, t - 0.05) * (foot + Vector3(0, cab, 0))) / 0.05
	var burst := func(mesh: Mesh, local: Transform3D, thick: float, reach: float) -> void:
		var from := here * Transform3D(local.basis, foot + local.origin)
		var rise := _rng.randf_range(0.0, 3.2)
		var fly := Vector3(speed.x, 0, speed.z) * _rng.randf_range(0.1, 0.45) + Vector3(_rng.randf_range(-2.5, 2.5), 0, _rng.randf_range(-2.5, 2.5))
		var spot := from.origin + fly * 0.7
		from.origin.y = maxf(from.origin.y, level.height(from.origin.x, from.origin.z) + 0.3)
		_add(out, mesh, from, from, _lie(spot.x, spot.z, thick, reach), t, rise, 0.0, true)
	var wide: float = w.max.x - w.min.x
	if stone:
		for deck: Array in [[19.6, 0.5, "stone"], [22.9, 0.45, "concrete"]]:
			for part: Array in _crack(Vector2(wide, wide), Vector2i(4, 4), 0.34):
				burst.call(_slab(part[1], deck[1], deck[2], deck[2], true), Transform3D(Basis.IDENTITY, Vector3(part[0].x, deck[0], part[0].y)), deck[1], 3.4)
		for k in 22:  # Glas und Fensterrahmen
			var a := k * TAU / 22.0
			var at := Vector3(cos(a) * 5.2, 21.3, sin(a) * 5.2)
			burst.call(_slab(_crack(Vector2(1.6, 1.3), Vector2i.ONE, 0.3)[0][1], 0.05, "glass", "glass", false), Transform3D(Basis(Vector3.BACK, PI / 2.0), at), 0.05, 1.5)
			if k % 2 == 0:
				burst.call(_beam(2.6, "iron", 0.0), Transform3D(Basis(Vector3.RIGHT, PI / 2.0), at), 0.15, 2.6)
			if k % 4 == 0:
				burst.call(_beam(3.6, "yellow", 0.12), Transform3D(Basis.IDENTITY, at), 0.15, 3.6)
		for k in 5:
			burst.call(_slab(_crack(Vector2(2.4, 2.4), Vector2i.ONE, 0.3)[0][1], 0.2, "white", "white", false), Transform3D(Basis.IDENTITY, Vector3(k * 0.7 - 1.4, 24.4, 0)), 0.2, 2.4)
	else:
		for k in 26:  # Wachturm: Bretter und Balken
			var at := Vector3(_rng.randf_range(-0.5, 0.5) * wide, cab + _rng.randf_range(-1.2, 1.0), _rng.randf_range(-0.5, 0.5) * wide)
			var turn := Basis(Vector3.UP, (k % 2) * PI / 2.0)
			if k % 3 == 0:
				burst.call(_beam(_rng.randf_range(1.6, 2.8), "wood", 0.0), Transform3D(turn, at), 0.18, 2.6)
			else:
				var board := Vector2(0.34, _rng.randf_range(1.1, 2.4))
				burst.call(_slab(_crack(board, Vector2i.ONE, 0.12)[0][1], 0.07, "wood", "wood", false), Transform3D(turn, at), 0.07, 2.0)


## Schaft als vier Wände, die im Rissmuster zusammenpassen, bis jedes Stück für sich fällt.
func _shaft(out: Dictionary, shaft: Dictionary) -> void:
	const THICK := 0.5
	var size: Vector3 = shaft.max - shaft.min
	var c: Vector3 = (shaft.min + shaft.max) / 2.0
	for side in 4:
		var face := Vector3.FORWARD.rotated(Vector3.UP, side * PI / 2.0).round()
		var across := Vector3.UP.cross(face)
		var width := absf(across.dot(size))
		var deep := absf(face.dot(size)) / 2.0 - THICK / 2.0
		var stand := Basis(across, face, across.cross(face))
		for part: Array in _crack(Vector2(width, size.y), Vector2i(3, 5), 0.36):
			var from := Transform3D(stand, c + face * deep + across * part[0].x + stand.z * part[0].y)
			var up: float = (from.origin.y - shaft.min.y) / size.y
			var start: float = lerpf(0.4, out.crash * 0.94, pow(up, 0.75)) + _rng.randf_range(-0.05, 0.12)
			var loose := tilt(out, start) * from
			var speed := (loose.origin - (tilt(out, start - 0.05) * from).origin) / 0.05
			loose.origin.y = maxf(loose.origin.y, level.height(loose.origin.x, loose.origin.z) + 0.3)
			var secs := sqrt(2.0 * maxf(loose.origin.y - level.height(loose.origin.x, loose.origin.z), 0.1) / G)
			var spot := loose.origin + Vector3(speed.x, 0, speed.z) * secs * 0.8 + face * _rng.randf_range(0.2, 1.6)
			_add(out, _slab(part[1], THICK, "concrete" if level.fine_look else "stone", "stone", true), from, loose, _lie(spot.x, spot.z, THICK, 4.2, 0.3), start)
	for k in 46:  # Brocken entlang der Falllinie
		var up := _rng.randf()
		var from := Transform3D(Basis.IDENTITY, Vector3(c.x + _rng.randf_range(-0.35, 0.35) * size.x, shaft.min.y + up * size.y, c.z + _rng.randf_range(-0.35, 0.35) * size.z))
		var start: float = lerpf(0.4, out.crash * 0.94, pow(up, 0.75))
		var loose := tilt(out, start) * from
		loose.origin.y = maxf(loose.origin.y, level.height(loose.origin.x, loose.origin.z) + 0.3)
		var spot := loose.origin + Vector3(_rng.randf_range(-3.5, 3.5), 0, _rng.randf_range(-3.5, 3.5))
		_add(out, _lump(k % 5), from, loose, _lie(spot.x, spot.z, 0.35, 0.6, 0.1), start, _rng.randf_range(0.0, 1.5), 0.0, true)


## Richtung, in der am wenigsten im Weg steht. Zählt nur, was am Anfang der Runde steht: So kippt er überall gleich.
func _free_way(foot: Vector3, reach: float, half: float, roof: int) -> Vector3:
	var turn := _rng.randi() % 16
	var best := Vector3.RIGHT
	var least := INF
	for k in 16:
		var way := Vector3.RIGHT.rotated(Vector3.UP, (k + turn) * TAU / 16.0)
		var cost := 0.0
		for w: Dictionary in level.walls:
			if w.roof == roof:
				continue
			var d: Vector3 = (w.min + w.max) / 2.0 - foot
			d.y = 0.0
			var along := d.dot(way)
			if along > 0.0 and along < reach + 2.0 and absf(d.dot(way.cross(Vector3.UP))) < half + 1.5:
				cost += 1.0
		for s: float in [0.4, 0.7, 1.0]:  # nicht den Hang hinauf
			var p := foot + way * reach * s
			cost += absf(level.height(p.x, p.z) - foot.y) * 0.2
		if cost < least - 0.001:
			least = cost
			best = way
	return best


## --- Meshes: Platte liegt in XZ, Dicke in Y, Mittelpunkt im Ursprung ---

## Zerlegt eine Fläche in Stücke, deren gezackte Ränder genau aneinander passen: [Mittelpunkt, Umriss um ihn].
func _crack(size: Vector2, count: Vector2i, rough: float) -> Array:
	var cell := size / Vector2(count)
	var knot := {}
	# Doppelt feines Raster: gerade Stellen sind Ecken, dazwischen liegen Knicke in den Kanten.
	for i in count.x * 2 + 1:
		for j in count.y * 2 + 1:
			var p := Vector2(i, j) * cell / 2.0 - size / 2.0
			if i > 0 and i < count.x * 2:
				p.x += _rng.randf_range(-0.5, 0.5) * rough * cell.x
			if j > 0 and j < count.y * 2:
				p.y += _rng.randf_range(-0.5, 0.5) * rough * cell.y
			if count == Vector2i.ONE:  # Einzelstück: rundum ausgebrochen
				p *= _rng.randf_range(1.0 - rough, 1.0)
			knot[Vector2i(i, j)] = p
	var out := []
	for i in count.x:
		for j in count.y:
			var ring := PackedVector2Array()
			var mid := Vector2.ZERO
			for step: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(2, 1), Vector2i(2, 2), Vector2i(1, 2), Vector2i(0, 2), Vector2i(0, 1)]:
				var p: Vector2 = knot[Vector2i(i, j) * 2 + step]
				ring.append(p)
				mid += p / 8.0
			for k in ring.size():
				ring[k] -= mid
			out.append([mid, ring])
	return out


func _tool() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	return st


func _paint(st: SurfaceTool, color: String) -> void:
	st.set_color(M.COLORS[color])
	st.set_uv(Surfaces.layer(color))


func _slab(ring: PackedVector2Array, thick: float, color: String, upper: String, rods: bool) -> ArrayMesh:
	var st := _tool()
	var n := ring.size()
	var h := thick / 2.0
	for face: float in [1.0, -1.0]:
		_paint(st, upper if face > 0.0 else color)
		for k in n:
			var a := ring[k]
			var b := ring[(k + 1) % n]
			st.add_vertex(Vector3(0, h * face, 0))
			for p: Vector2 in ([a, b] if face > 0.0 else [b, a]):
				st.add_vertex(Vector3(p.x, h * face, p.y))
	_paint(st, "rubble" if thick > 0.15 else color)  # Bruchkanten
	for k in n:
		var a := ring[k]
		var b := ring[(k + 1) % n]
		var q := [Vector3(a.x, h, a.y), Vector3(a.x, -h, a.y), Vector3(b.x, -h, b.y), Vector3(b.x, h, b.y)]
		for i: int in [0, 1, 2, 0, 2, 3]:
			st.add_vertex(q[i])
	if rods:  # Bewehrung ragt aus dem Bruch
		_paint(st, "rust")
		for k in 3:
			var p := ring[_rng.randi() % n] * 0.9
			var out := p.normalized() * _rng.randf_range(0.35, 0.8)
			_bar(st, Vector3(p.x, 0, p.y), Vector3(p.x + out.x, _rng.randf_range(-0.12, 0.2), p.y + out.y), 0.02, 0.02)
	st.generate_normals()
	return st.commit()


## Vierkantstab zwischen zwei Punkten
func _bar(st: SurfaceTool, a: Vector3, b: Vector3, half_w: float, half_h: float) -> void:
	var way := (b - a).normalized()
	var side := way.cross(Vector3.UP).normalized() * half_w
	var up := side.normalized().cross(way) * half_h
	var ring := [side + up, side - up, -side - up, -side + up]
	for k in 4:
		var r: Vector3 = ring[k]
		var s: Vector3 = ring[(k + 1) % 4]
		for v: Vector3 in [a + r, b + r, b + s, a + r, b + s, a + s]:
			st.add_vertex(v)
	for i: int in [1, 0, 2, 2, 0, 3]:
		st.add_vertex(a + ring[i])
	for i: int in [0, 1, 2, 0, 2, 3]:
		st.add_vertex(b + ring[i])


## Verbogenes Blech, von beiden Seiten sichtbar; vier Formen je Größe.
func _sheet(size: Vector2, color: String, form: int) -> ArrayMesh:
	size = size.snapped(Vector2(0.05, 0.05))  # Das Mesh hängt nur vom Schlüssel ab, nicht vom ersten Aufruf.
	var key := [size, color, form]
	if _meshes.has(key):
		return _meshes[key]
	var rng := RandomNumberGenerator.new()
	rng.seed = 40 + form
	const NX := 4
	const NZ := 5
	var bend := rng.randf_range(-0.35, 0.35)
	var points := []
	for i in NX + 1:
		for j in NZ + 1:
			var u := Vector2(float(i) / NX - 0.5, float(j) / NZ - 0.5)
			var rim := 1.0 if i % NX == 0 or j % NZ == 0 else 0.3
			var torn := Vector2(rng.randf_range(-0.05, 0.05), rng.randf_range(-0.05, 0.05)) * rim
			points.append(Vector3((u.x + torn.x) * size.x, bend * (4.0 * u.y * u.y - 0.4) + rng.randf_range(-0.1, 0.1) * rim, (u.y + torn.y) * size.y))
	var st := _tool()
	for flip: bool in [false, true]:
		_paint(st, "corrugated_in" if flip and color == "corrugated" else color)
		for i in NX:
			for j in NZ:
				var k := i * (NZ + 1) + j
				var order := [k, k + NZ + 1, k + NZ + 2, k, k + NZ + 2, k + 1]
				if flip:
					order.reverse()
				for v: int in order:
					st.add_vertex(points[v] - Vector3(0, 0.015 if flip else 0.0, 0))
	st.generate_normals()
	_meshes[key] = st.commit()
	return _meshes[key]


## Balken oder Träger längs Z, `sag` wölbt ihn.
func _beam(length: float, color: String, sag: float) -> ArrayMesh:
	length = snappedf(length, 0.1)
	var key := [length, color, sag]
	if _meshes.has(key):
		return _meshes[key]
	var st := _tool()
	_paint(st, color)
	var half := {"iron": Vector2(0.09, 0.13), "yellow": Vector2(0.04, 0.04)}.get(color, Vector2(0.08, 0.11)) as Vector2
	var parts := 1 if sag == 0.0 else 4
	var at := func(k: int) -> Vector3:
		var u := float(k) / parts - 0.5
		return Vector3(0, sag * (0.5 - 4.0 * u * u), u * length)
	for k in parts:
		_bar(st, at.call(k), at.call(k + 1), half.x, half.y)
	st.generate_normals()
	_meshes[key] = st.commit()
	return _meshes[key]


func _lump(form: int) -> ArrayMesh:
	var key := ["lump", form]
	if not _meshes.has(key):
		# Der Zwischenspeicher darf die Zufallsfolge des Plans nicht verschieben, sonst hinge er von früheren Einstürzen ab.
		var before := _rng.state
		_rng.seed = 60 + form
		_meshes[key] = _slab(_crack(Vector2(0.9, 0.8) * (0.7 + form * 0.14), Vector2i.ONE, 0.35)[0][1], 0.3 + form * 0.05, "rubble" if form % 2 == 0 else "stone", "stone", false)
		_rng.state = before
	return _meshes[key]
