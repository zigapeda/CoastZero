extends RefCounted
## Baumkronen und Büsche aus einzelnen Blättern (`look fein`). Wenige Netze, die sich alle Pflanzen teilen;
## der lockere Kern darunter kommt aus Models.blob, damit man wie bisher etwas hindurchsieht.

const VARIANTS := 4
## Für diese Größen sind die Netze gebaut, die Pflanze skaliert sie.
const CROWN := 5.3
const BUSH := 1.5

static var _crowns: Array[ArrayMesh] = []
static var _bushes: Array[ArrayMesh] = []


## Ballen der Krone um den Stammfuß: [Mitte, Halbachsen]
static func clumps(variant: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 900 + variant
	var out := [[Vector3(0, 5.6, 0), Vector3(2.35, 1.75, 2.35)], [Vector3(rng.randf_range(-0.5, 0.5), 7.2, rng.randf_range(-0.5, 0.5)), Vector3(1.75, 1.25, 1.75)]]
	var turn := rng.randf() * TAU
	for k in 6:
		var a := turn + k * TAU / 6.0 + rng.randf_range(-0.25, 0.25)
		var w := rng.randf_range(1.15, 1.6)
		out.append([Vector3(cos(a) * 2.15, rng.randf_range(4.5, 6.3), sin(a) * 2.15), Vector3(w, w * 0.75, w)])
	return out


static func bush_clumps(variant: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 300 + variant
	var out := [[Vector3(0, 0.75, 0), Vector3(1.05, 0.9, 0.95)]]
	var turn := rng.randf() * TAU
	for k in 4:
		var a := turn + k * TAU / 4.0 + rng.randf_range(-0.4, 0.4)
		var w := rng.randf_range(0.6, 0.85)
		out.append([Vector3(cos(a) * 0.8, rng.randf_range(0.4, 0.75), sin(a) * 0.8), Vector3(w, w * 0.9, w)])
	return out


static func crown(variant: int) -> ArrayMesh:
	if _crowns.is_empty():
		for k in VARIANTS:
			_crowns.append(_foliage(clumps(k), 1050, 0.62, [Color("1f4712"), Color("3b7420"), Color("74a63a")] if k % 2 == 0 else [Color("1d4016"), Color("306424"), Color("5f9138")], k))
	return _crowns[variant % VARIANTS]


static func bush(variant: int) -> ArrayMesh:
	if _bushes.is_empty():
		for k in VARIANTS:
			_bushes.append(_foliage(bush_clumps(k), 430, 0.3, [Color("2c6419"), Color("52942c"), Color("8fc04c")] if k % 2 == 0 else [Color("2f6320"), Color("478433"), Color("7bab4d")], 50 + k))
	return _bushes[variant % VARIANTS]


## Blätter auf den Oberflächen der Ballen, `tints` von innen und unten nach oben und außen.
static func _foliage(parts: Array, count: int, long: float, tints: Array, seed_: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var weights := PackedFloat32Array()
	var low := INF
	var high := -INF
	for part: Array in parts:
		weights.append(part[1].x * part[1].y)
		low = minf(low, part[0].y - part[1].y)
		high = maxf(high, part[0].y + part[1].y)
	var placed := 0
	while placed < count:
		var part: Array = parts[rng.rand_weighted(weights)]
		var out := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		var p: Vector3 = part[0] + out * part[1] * rng.randf_range(0.86, 1.06)
		if p.y < 0.03 or parts.any(func(q: Array) -> bool: return q != part and ((p - q[0]) / q[1]).length() < 0.85):
			continue
		placed += 1
		# Blatt liegt schräg auf der Oberfläche, die Spitze zeigt nach außen und unten.
		var along := (out.cross(Vector3(rng.randfn(), rng.randfn(), rng.randfn())).normalized() + out * rng.randf_range(0.1, 0.7) + Vector3.DOWN * 0.35).normalized()
		var wide := along.cross(out).normalized().rotated(along, rng.randf_range(-0.6, 0.6))
		var size := long * rng.randf_range(0.75, 1.25)
		var light := clampf((p.y - low) / (high - low) * 0.55 + maxf(out.y, 0.0) * 0.45 + rng.randf_range(-0.16, 0.16), 0.0, 1.0)
		var tint: Color = tints[0].lerp(tints[1], light * 2.0) if light < 0.5 else tints[1].lerp(tints[2], light * 2.0 - 1.0)
		var base := p - along * size * 0.5
		var tip := p + along * size * 0.5
		var fold := out * size * 0.06
		var left := p - wide * size * 0.27 - along * size * 0.06 + fold
		var right := p + wide * size * 0.27 - along * size * 0.06 + fold
		var normal := (out + Vector3.UP * 0.35).normalized()
		for corner: Array in [[base, 0.82], [left, 1.0], [tip, 1.12], [base, 0.82], [tip, 1.12], [right, 0.94]]:
			st.set_normal(normal)
			st.set_uv(Vector2(0, 1))
			st.set_color(Color(tint.r * corner[1], tint.g * corner[1], tint.b * corner[1]))
			st.add_vertex(corner[0])
	st.set_material(preload("res://scripts/surfaces.gd").leaves())
	return st.commit()
