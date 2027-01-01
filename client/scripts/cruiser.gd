## Kreuzer (Fahrzeugart 8), 58 × 16 m aus runden Netzen; Ursprung mittschiffs auf Deckhöhe, Bug nach -z.
## Deckkante, Aufbauten und Türme decken sich mit dem Server: Deck::half_width_at_bow, footprint_parts(8), CRUISER_TURRETS, CRUISER_AA.
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.
extends RefCounted

const M := preload("res://scripts/models.gd")
const T := preload("res://scripts/tank.gd")
const Surfaces := preload("res://scripts/surfaces.gd")

## Rumpfband zwischen zwei Höhen; wide(z, y) = halbe Breite, zs = Stationen von vorn nach hinten.

static func band(p: Node3D, zs: Array, y0: Callable, y1: Callable, wide: Callable, color: String, rows := 5, shift := Callable()) -> void:
	var rings := []
	for z: float in zs:
		var half := []
		for i in rows + 1:
			var y := lerpf(y0.call(z), y1.call(z), float(i) / rows)
			var zz: float = z + (shift.call(z, y) if shift.is_valid() else 0.0)
			half.append(Vector3(wide.call(z, y), y, zz))
		var ring := half.duplicate()
		half.reverse()
		for v: Vector3 in half:
			ring.append(Vector3(-v.x, v.y, v.z))
		rings.append(ring)
	T.loft(p, rings, color, false, true)


static func rail(p: Node3D, points: Array, gaps: Array, h := 0.95) -> void:
	for i in points.size() - 1:
		var a: Vector3 = points[i]
		var b: Vector3 = points[i + 1]
		var mid := (a + b) / 2.0
		if gaps.any(func(g: Vector3) -> bool: return g.distance_to(mid) < 1.3):
			continue
		for y: float in [h, h * 0.55]:
			M.rod(p, a + Vector3.UP * y, b + Vector3.UP * y, 0.022, "steel")
		M.rod(p, a, a + Vector3.UP * h, 0.03, "steel")
		M.rod(p, b, b + Vector3.UP * h, 0.03, "steel")

const HOUSE_SIDES := 28
## Aufbau mit gerundeten Ecken: Mitte, halbe Maße, Höhe von/bis.

static func house(p: Node3D, c: Vector2, half: Vector2, y0: float, y1: float, color: String, slope := 0.0, power := 7.0) -> void:
	var n := Node3D.new(); p.add_child(n); n.position = Vector3(c.x, 0, c.y)
	T.dome(n, [[y0, half.x, half.y, half.y], [y1 - 0.12, half.x - slope, half.y - slope, half.y - slope], [y1, half.x - slope - 0.12, half.y - slope - 0.12, half.y - slope - 0.12]], power, color, HOUSE_SIDES)


static func porthole(p: Node3D, at: Vector3, out: Vector3, r := 0.17) -> void:
	var ring := M.cylinder(p, r * 1.35, 0.06, at, "iron", 10)
	ring.quaternion = Quaternion(Vector3.UP, out)
	var g := M.cylinder(p, r, 0.08, at + out * 0.01, "glass", 10)
	g.quaternion = Quaternion(Vector3.UP, out)


## Stelle auf der gezeichneten Wand eines `house` (Mitte, halbe Maße, Form), von `at` aus in Richtung `out` gesehen: [Ort, Richtung der Wand].
## Die Wände sind leicht gewölbt und aus ebenen Stücken; `r` hält so viel Abstand von den Kanten dazwischen, wie das Stück hergibt.
static func on_wall(c: Vector2, half: Vector2, at: Vector3, out: Vector3, r: float, power := 7.0) -> Array:
	var way := Vector2(out.x, out.z)
	var from := Vector2(at.x, at.z) - c
	from -= way * from.dot(way)
	for i in HOUSE_SIDES:
		var a := T._round(TAU * i / HOUSE_SIDES, power) * half
		var b := T._round(TAU * (i + 1) / HOUSE_SIDES, power) * half
		var hit: Variant = Geometry2D.segment_intersects_segment(from, from + way * 100.0, a, b)
		if hit != null:
			var long := a.distance_to(b)
			var p := a + (b - a) / long * clampf(a.distance_to(hit), minf(r, long / 2.0), maxf(long - r, long / 2.0))
			var normal := (b - a).orthogonal().normalized()
			normal *= signf(normal.dot(way))
			return [Vector3(c.x + p.x, at.y, c.y + p.y), Vector3(normal.x, 0, normal.y)]
	return [at, out]


static func house_porthole(p: Node3D, c: Vector2, half: Vector2, at: Vector3, out: Vector3, r: float) -> void:
	var place := on_wall(c, half, at, out, r * 1.35)
	porthole(p, place[0], place[1], r)


## Bullauge auf der Bordwand; wide(z, y) = halbe Breite wie bei `band`, `s` = Seite.
static func hull_porthole(p: Node3D, wide: Callable, s: float, y: float, z: float, r := 0.17) -> void:
	var along: float = (wide.call(z + 0.3, y) - wide.call(z - 0.3, y)) / 0.6
	var up: float = (wide.call(z, y + 0.3) - wide.call(z, y - 0.3)) / 0.6
	porthole(p, Vector3(s * wide.call(z, y), y, z), Vector3(s, -up, -along).normalized(), r)

## Bordflak: feste Wanne im Rumpf, darauf das drehbare Geschütz mit "Gun" (Rohre nach -z).

static func flak(p: Node3D, at: Vector3, name: String) -> Node3D:
	M.cylinder(p, 1.08, 0.1, at - Vector3(0, 0.05, 0), "iron", 20)
	var low := []
	for a in 20:
		var w := TAU * a / 20.0
		low.append(Vector3(sin(w) * 1.1, 0, cos(w) * 1.1))
	var ring := func(scale: float, y: float) -> Array:
		return low.map(func(v: Vector3) -> Vector3: return at + Vector3(v.x * scale, y, v.z * scale))
	T.loft(p, [ring.call(1.0, -0.1), ring.call(1.0, 0.8), ring.call(0.94, 0.8), ring.call(0.94, 0.0)], "steel", true, false)
	var mount := M.pivot(p, at, name)
	M.cylinder(mount, 0.13, 1.1, Vector3(0, 0.55, 0), "iron", 10)
	var gun := M.pivot(mount, Vector3(0, AA_GUN_Y, 0), "Gun")
	for s: float in [-AA_BARREL, AA_BARREL]:
		T.tube(gun, 0.035, 0.05, -1.9, 0.2, Vector3(s, 0, 0), "iron", 8)
		T.tube(gun, 0.065, 0.065, -1.95, -1.75, Vector3(s, 0, 0), "dark", 8)
		M.box(gun, Vector3(0.05, 0.3, 0.16), Vector3(s, 0.22, -0.05), "dark")
	T.hull(gun, [[-0.35, 0.16, -0.12, 0.1], [0.0, 0.24, -0.16, 0.13], [0.3, 0.18, -0.12, 0.1]], 4.0, "steel", 12)
	for s: float in [-1.0, 1.0]:  # Schutzschilde links und rechts der Rohre
		var shield := M.box(gun, Vector3(0.42, 0.62, 0.04), Vector3(s * 0.43, 0.02, -0.42), "steel")
		shield.rotation.y = s * -0.25
		M.rod(gun, Vector3(s * 0.12, -0.06, 0.25), Vector3(s * 0.2, -0.1, 0.42), 0.025, "wood")
	return mount


static func boat(p: Node3D, at: Vector3) -> void:
	var n := M.pivot(p, at)
	T.hull(n, [[-2.0, 0.05, 0.35, 0.6], [-1.6, 0.4, 0.1, 0.62], [-0.6, 0.62, 0.0, 0.58], [0.8, 0.62, 0.0, 0.58], [1.7, 0.42, 0.08, 0.6], [2.0, 0.12, 0.3, 0.6]], 2.4, "white", 24)
	T.hull(n, [[-1.8, 0.1, 0.58, 0.64], [-0.8, 0.55, 0.56, 0.78], [0.8, 0.57, 0.56, 0.8], [1.8, 0.2, 0.58, 0.66]], 2.4, "canvas", 24)
	for z: float in [-1.2, 1.2]:
		M.box(n, Vector3(1.0, 0.12, 0.14), Vector3(0, -0.02, z), "iron")
		M.rod(n, Vector3(0.72, -0.05, z), Vector3(0.72, 1.2, z), 0.05, "steel")
		M.rod(n, Vector3(0.72, 1.2, z), Vector3(0.1, 1.45, z), 0.05, "steel")
		M.rod(n, Vector3(0.1, 1.45, z), Vector3(0.1, 0.7, z), 0.015, "linen")


static func bollard(p: Node3D, at: Vector3) -> void:
	for d: float in [-0.25, 0.25]:
		M.cylinder(p, 0.12, 0.4, at + Vector3(0, 0.2, d), "iron", 12)
		M.cylinder(p, 0.16, 0.07, at + Vector3(0, 0.42, d), "iron", 12)
	M.box(p, Vector3(0.36, 0.05, 0.9), at + Vector3(0, 0.025, 0), "iron")


const AA_GUN_Y := 1.25
const AA_BARREL := 0.13
## Unbesetzt schaut die Flak schräg nach vorn, Rohre hoch.
const AA_REST := 0.9
const AA_REST_UP := 0.45

const L := 29.0
const W := 8.0
const BOW := 17.4
## Deckkante genau wie die begehbare Fläche: gerade, dann spitz zulaufend.

static func deck_w(z: float) -> float:
	return W if z >= -L + BOW else W * maxf(0.012, (z + L) / BOW)


static func cruiser_w(z: float, y: float) -> float:
	var top := deck_w(z)
	var t := clampf(-y / 4.8, 0.0, 1.0)
	var fore := clampf((-L + BOW + 4.0 - z) / (BOW + 4.0), 0.0, 1.0)
	var aft := clampf((z - 17.0) / 12.0, 0.0, 1.0)
	var flare := lerpf(1.0, 1.0 - 0.42 * fore, sqrt(t))
	var bilge := 1.0 if t < 0.62 else sqrt(maxf(0.0, 1.0 - pow((t - 0.62) / 0.40, 2.0)))
	return maxf(0.03, top * flare * bilge * (1.0 - 0.35 * aft * t))

## Vorsteven unten nach hinten geneigt.

static func rake(z: float, y: float) -> float:
	var fore := clampf((-L + 6.0 - z) / 6.0, 0.0, 1.0)
	var aft := clampf((z - L + 3.0) / 3.0, 0.0, 1.0)
	return -y * (0.62 * fore - 0.35 * aft)


static func build() -> Node3D:
	var root := Node3D.new()
	var b := M.pivot(root, Vector3.ZERO, "Body")
	var zs := []
	for i in 59:
		zs.append(-L + i)
	band(b, zs, func(_z: float) -> float: return 0.0, func(_z: float) -> float: return -2.45, cruiser_w, "steel", 6, rake)
	band(b, zs, func(_z: float) -> float: return -2.45, func(_z: float) -> float: return -2.85, cruiser_w, "dark", 1, rake)
	band(b, zs, func(_z: float) -> float: return -2.85, func(_z: float) -> float: return -4.75, cruiser_w, "ship_red", 8, rake)
	# Holzdeck mit dunklem Wassergang
	for i in zs.size() - 1:
		var w := (deck_w(zs[i]) + deck_w(zs[i + 1])) / 2.0
		if w > 0.6:
			M.box(b, Vector3((w - 0.45) * 2.0, 0.03, 1.0), Vector3(0, 0.012, (zs[i] + zs[i + 1]) / 2.0), "deck_wood")
	var ladders: Array[float] = LevelData.ship_ladders(L, BOW)
	for s: float in [-1.0, 1.0]:
		var gaps := []
		for l in ladders:
			gaps.append(Vector3(s * (W - 0.12), 0, -l))
			M.ship_ladder(b, Vector3(s * W, 0, -l), s * PI / 2.0)
		var line := []
		for z in range(-28, 30, 2):
			line.append(Vector3(s * maxf(deck_w(z) - 0.12, 0.05), 0, minf(z, 28.8)))
		rail(b, line, gaps)
		# Scheuerleiste, Bullaugen, Anker mit Klüse
		for z in range(-11, 27, 1):
			if z % 3 == 0:
				hull_porthole(b, cruiser_w, s, -1.15, z)
		for i in zs.size() - 1:
			M.rod(b, Vector3(s * (cruiser_w(zs[i], -0.32) + 0.02), -0.32, zs[i] + rake(zs[i], -0.32)), Vector3(s * (cruiser_w(zs[i + 1], -0.32) + 0.02), -0.32, zs[i + 1] + rake(zs[i + 1], -0.32)), 0.07, "iron")
		var az := -24.0
		var aw := cruiser_w(az, -1.0) + 0.08
		var anchor := M.pivot(b, Vector3(s * aw, -1.0, az + 0.1)); anchor.rotation.y = s * -0.35
		M.box(anchor, Vector3(0.14, 1.1, 0.16), Vector3.ZERO, "iron")
		M.box(anchor, Vector3(0.16, 0.2, 1.0), Vector3(0, -0.5, 0), "iron")
		for e: float in [-0.45, 0.45]:
			M.rod(anchor, Vector3(0, -0.5, e), Vector3(0.04 * s, 0.0, e * 1.25), 0.07, "iron")
		for z: float in [-19.5, -9.0, 14.8, 25.0]:
			bollard(b, Vector3(s * (deck_w(z) - 0.8), 0, z))
		# Ankerketten vom Spill nach vorn
		for i in 9:
			M.box(b, Vector3(0.12, 0.08, 0.26) if i % 2 == 0 else Vector3(0.2, 0.06, 0.2), Vector3(s * (0.75 - i * 0.035), 0.06, -24.8 - i * 0.26), "iron")
		boat(b, Vector3(s * 1.45, 4.62, 6.6))
	# Ankerspill (1,6 × 0,8, 1 m hoch)
	house(b, Vector2(0, -24), Vector2(1.5, 0.75), 0, 0.3, "steel")
	for s: float in [-0.8, 0.8]:
		M.cylinder(b, 0.42, 0.6, Vector3(s, 0.55, -24), "iron", 18)
		M.cylinder(b, 0.55, 0.12, Vector3(s, 0.92, -24), "steel", 18)
	# Wellenbrecher als niedriges V
	for s: float in [-1.0, 1.0]:
		var v := M.box(b, Vector3(3.6, 0.45, 0.08), Vector3(s * 1.7, 0.2, -20.6), "steel"); v.rotation.y = s * -0.35
	# Deckshaus in zwei Stufen, Brücke, Peildeck
	house(b, Vector2(0, 3.48), Vector2(4.0, 5.8), 0, 2.45, "steel")
	house(b, Vector2(0, 3.48), Vector2(4.06, 5.86), 2.4, 2.58, "iron")
	house(b, Vector2(0, 3.6), Vector2(3.8, 5.6), 2.55, 4.5, "steel")
	house(b, Vector2(0, 1.98), Vector2(2.5, 1.5), 4.45, 6.75, "steel", 0.05, 5.0)
	house(b, Vector2(0, 1.98), Vector2(2.56, 1.56), 5.55, 6.2, "dark", 0.0, 5.0)
	for i in 7:
		var x := -1.95 + i * 0.65
		M.box(b, Vector3(0.5, 0.42, 0.06), Vector3(x, 5.88, 1.96 - 1.56 * pow(1.0 - pow(absf(x) / 2.56, 5.0), 0.2)), "glass")
	for s: float in [-1.0, 1.0]:
		for z: float in [1.3, 2.0, 2.7]:
			M.box(b, Vector3(0.06, 0.42, 0.5), Vector3(s * 2.55, 5.88, z), "glass")
	house(b, Vector2(0, 1.98), Vector2(2.6, 1.7), 6.72, 6.86, "iron", 0.0, 5.0)
	for s: float in [-1.0, 1.0]:
		for z in 4:
			house_porthole(b, Vector2(0, 3.48), Vector2(4.0, 5.8), Vector3(0, 1.5, -0.6 + z * 2.6), Vector3(s, 0, 0), 0.2)
			house_porthole(b, Vector2(0, 3.6), Vector2(3.8, 5.6), Vector3(0, 3.6, z * 2.4), Vector3(s, 0, 0), 0.17)
		var door := on_wall(Vector2(0, 3.48), Vector2(4.0, 5.8), Vector3(0, 1.0, 8.2), Vector3(s, 0, 0), 0.45)
		M.box(b, Vector3(0.9, 1.9, 0.06), door[0], "iron").rotation.y = atan2(door[1].x, door[1].z)
		for f in 3:
			house_porthole(b, Vector2(0, 3.48), Vector2(4.0, 5.8), Vector3(s * (0.8 + f * 1.05), 1.55, 0), Vector3(0, 0, -1), 0.2)
		# Scheinwerfer
		M.cylinder(b, 0.08, 0.5, Vector3(s * 2.0, 7.0, 3.1), "iron", 10)
		T.tube(b, 0.32, 0.26, 2.8, 3.3, Vector3(s * 2.0, 7.4, 0), "steel", 18)
		T.tube(b, 0.28, 0.28, 2.77, 2.82, Vector3(s * 2.0, 7.4, 0), "lamplight", 18)
	# Entfernungsmesser
	M.cylinder(b, 0.5, 0.5, Vector3(0, 7.05, 2.3), "steel", 18)
	M.box(b, Vector3(2.6, 0.26, 0.3), Vector3(0, 7.35, 2.3), "iron")
	var top := []
	for q: Vector2 in [Vector2(-3.7, -1.7), Vector2(3.7, -1.7), Vector2(3.7, 9.1), Vector2(-3.7, 9.1), Vector2(-3.7, -1.7)]:
		top.append(Vector3(q.x, 4.5, q.y))
	var fine := []
	for i in 4:
		for k in 5:
			fine.append(top[i].lerp(top[i + 1], k / 5.0))
	fine.append(top[4])
	rail(b, fine, [], 0.8)
	# Ovaler Schornstein mit Kappe, Ringen und Dampfrohr
	var f := M.pivot(b, Vector3(0, 0, 11.6))
	T.dome(f, [[0, 1.42, 1.5, 1.5], [0.9, 1.4, 1.48, 1.48], [1.0, 1.18, 1.42, 1.42], [7.6, 1.08, 1.32, 1.42]], 2.3, "steel", 36)
	T.dome(f, [[7.55, 1.16, 1.4, 1.48], [8.35, 1.16, 1.4, 1.48], [8.5, 1.1, 1.34, 1.42]], 2.3, "dark", 36)
	T.dome(f, [[5.6, 1.13, 1.39, 1.46], [6.3, 1.12, 1.38, 1.46]], 2.3, "ship_red", 36)
	for y: float in [2.6, 4.2]:
		T.dome(f, [[y, 1.2, 1.44, 1.46], [y + 0.1, 1.2, 1.44, 1.46]], 2.3, "iron", 36)
	for s: float in [-0.5, 0.5]:
		M.rod(f, Vector3(s, 0.9, -1.42), Vector3(s, 8.3, -1.38), 0.07, "iron")
	# Dreibeinmast mit Ausguck und Rah
	var m := M.pivot(b, Vector3(0, 0, -4.64))
	M.rod(m, Vector3(0, 0, 0), Vector3(0, 11.9, 0), 0.17, "steel")
	for s: float in [-1.0, 1.0]:
		M.rod(m, Vector3(s * 0.28, 0, 0.28), Vector3(0, 7.4, 0.05), 0.09, "steel")
		M.rod(m, Vector3(0, 10.4, 0), Vector3(s * 2.5, 10.2, 0), 0.06, "steel")
		M.rod(m, Vector3(s * 2.4, 10.2, 0), Vector3(s * 4.2, 0.0, -1.6), 0.012, "dark")
	T.dome(m, [[7.3, 0.35, 0.35, 0.35], [7.5, 0.78, 0.78, 0.78], [8.35, 0.82, 0.82, 0.82]], 2.0, "steel", 24)
	M.rod(m, Vector3(0, 11.7, 0), Vector3(0, 8.6, 16.2), 0.014, "dark")
	M.box(m, Vector3(1.5, 0.5, 0.06), Vector3(0, 9.4, -0.2), "iron")
	# Lüfter
	for at: Vector3 in [Vector3(-2.6, 0, 13.3), Vector3(2.6, 0, 13.3), Vector3(-3.2, 0, 10.6), Vector3(3.2, 0, 10.6)]:
		M.cylinder(b, 0.2, 1.1, at + Vector3(0, 0.55, 0), "steel", 14)
		T.ball(b, Vector3(0.62, 0.6, 0.62), at + Vector3(0, 1.2, 0), "steel")
		T.tube(b, 0.27, 0.24, at.z - 0.36, at.z - 0.28, Vector3(at.x, at.y + 1.2, 0), "dark", 16)
	for n in 2:
		var t := M.pivot(b, Vector3(0, 0, -16.0 if n == 0 else 20.2), "Turret" if n == 0 else "Turret2")
		turret(t)
		if n == 1:
			t.rotation.y = PI
	for n in 2:
		var mount := flak(b, Vector3(-2.9 if n == 0 else 2.9, 4.6, -0.9), "Flak%d" % (n + 1))
		mount.rotation.y = AA_REST * (1.0 if n == 0 else -1.0)
	# Heckflagge
	M.rod(b, Vector3(0, 0, 28.6), Vector3(0, 3.0, 29.2), 0.04, "wood")
	M.box(b, Vector3(0.03, 0.9, 1.5), Vector3(0, 2.4, 29.9), "linen")
	for name: String in ["Turret", "Turret2", "Flak1", "Flak2"]:
		var mount := b.get_node(name) as Node3D
		fuse(mount.get_node("Gun"), [])
		fuse(mount, ["Gun"])
	fuse(b, ["Turret", "Turret2", "Flak1", "Flak2"])
	return root


## Zwei Davits an der Bordwand für ein Beiboot, dessen Mitte bei `at` hängt; die Taue heißen `falls`.
static func davit(ship: Node3D, at: Vector3, falls: String) -> void:
	if Surfaces.modelled():
		load("res://scripts/blender_models.gd").davit(ship, at, falls)
		return
	var arms := M.pivot(ship, Vector3.ZERO, "Davits" + falls)
	var ropes := M.pivot(ship, Vector3.ZERO, falls)
	var side := signf(at.x)
	for e: float in [-2.4, 2.4]:
		var z := at.z + e
		var foot := Vector3(side * (deck_w(z) - 0.35), 0, z)
		var tip := Vector3(at.x, 2.3, z)
		var bend := [foot, foot + Vector3(0, 1.7, 0), Vector3(lerpf(foot.x, tip.x, 0.2), 2.3, z), Vector3(lerpf(foot.x, tip.x, 0.55), 2.5, z), tip]
		M.cylinder(arms, 0.2, 0.12, foot + Vector3(0, 0.06, 0), "iron", 14)
		for i in bend.size() - 1:
			M.rod(arms, bend[i], bend[i + 1], 0.09, "steel")
		M.cylinder(arms, 0.11, 0.2, tip - Vector3(0, 0.12, 0), "iron", 10)
		for x: float in [-0.05, 0.05]:
			M.rod(ropes, tip + Vector3(x, -0.2, 0), Vector3(at.x + x, at.y + 0.75, z), 0.018, "dark")


## Alle Teile unter `root` in zwei Netze, eines aus Quadern und Zylindern und eines aus den runden Netzen; `keep` dreht sich eigenständig.

static func fuse(root: Node3D, keep: Array) -> void:
	M.bake(root, keep, true)
	var st := SurfaceTool.new()
	var parts: Array = []
	_lofts(root, Transform3D.IDENTITY, keep, parts)
	for part: Array in parts:
		st.append_from((part[0] as MeshInstance3D).mesh, 0, part[1])
	for part: Array in parts:
		(part[0] as Node).free()
	if parts.is_empty():
		return
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = Surfaces.fine()
	root.add_child(mi)


static func _lofts(node: Node3D, xf: Transform3D, keep: Array, parts: Array) -> void:
	for child in node.get_children():
		if not child is Node3D or keep.has(String(child.name)):
			continue
		var at: Transform3D = xf * (child as Node3D).transform
		if child is MeshInstance3D and (child as MeshInstance3D).material_override == Surfaces.fine():
			parts.append([child, at])
		_lofts(child as Node3D, at, keep, parts)


static func turret(t: Node3D) -> void:
	M.cylinder(t, 2.15, 0.35, Vector3(0, 0.17, 0), "iron", 36)
	# Gehäuse mit schräger Stirn: Ringe entlang z, Stützstellen [z, halbe Breite, unten, oben]
	T.hull(t, [[-2.15, 1.35, 0.35, 1.25], [-1.3, 1.75, 0.33, 1.82], [0.0, 2.05, 0.32, 1.95], [1.3, 1.95, 0.32, 1.92], [2.05, 1.5, 0.35, 1.7]], 5.0, "steel", 32)
	for s: float in [-1.0, 1.0]:
		T.ball(t, Vector3(0.7, 0.4, 0.8), Vector3(s * 1.05, 1.98, 0.5), "steel")
		M.box(t, Vector3(0.3, 0.1, 0.06), Vector3(s * 1.05, 2.03, 0.1), "dark")
		var hatch := M.cylinder(t, 0.3, 0.16, Vector3(s * 0.6, 1.85, 1.3), "iron", 16)
		hatch.rotation.x = 0.1
	var gun := M.pivot(t, Vector3(0, 1.3, -1.6), "Gun")
	for s: float in [-0.5, 0.5]:
		T.ball(gun, Vector3(0.62, 0.62, 1.0), Vector3(s, 0, -0.35), "canvas")
		T.tube(gun, 0.17, 0.23, -2.2, -0.3, Vector3(s, 0, 0), "steel", 20)
		T.tube(gun, 0.13, 0.17, -5.0, -2.2, Vector3(s, 0, 0), "steel", 20)
		T.tube(gun, 0.165, 0.165, -5.05, -4.75, Vector3(s, 0, 0), "iron", 20)
		T.tube(gun, 0.1, 0.1, -5.07, -5.04, Vector3(s, 0, 0), "dark", 16)
