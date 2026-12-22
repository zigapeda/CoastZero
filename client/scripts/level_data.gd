class_name LevelData
extends RefCounted
## Liest level/coast.txt (dieselbe Datei wie der Server) und bildet Kollision und
## Infanteriebewegung exakt wie server/src/level.rs nach.

const PATH := "res://level/coast.txt"
const WALK := 5.0
const SPRINT := 7.5
const WADE_FACTOR := 0.6
const HALF := 0.4
## Bloßes Berühren zählt nicht; so entscheiden f32 (Server) und f64 (Client) gleich.
const SKIN := 0.001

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
var wade := 96.0
var heights: Array[Vector2] = []
## {min: Vector3, max: Vector3, material: int, top: float}
var blocks: Array[Dictionary] = []
var objectives: Array[Dictionary] = []
var vehicle_homes: Array[Dictionary] = []
var strips: Array[Dictionary] = []
var hash_value := 0


static func load_default() -> LevelData:
	var level := LevelData.new()
	var text := FileAccess.get_file_as_string(PATH)
	if text.is_empty():
		push_error("Level fehlt: " + PATH)
		return null
	level.parse(text)
	return level


static func text_hash(text: String) -> int:
	var h := 0x811c9dc5
	for byte in text.to_utf8_buffer():
		if byte != 13:
			h = ((h ^ byte) * 0x01000193) & 0xFFFFFFFF
	return h


func parse(text: String) -> void:
	hash_value = text_hash(text)
	var boxes: Array[PackedStringArray] = []
	for raw in text.split("\n"):
		var line := raw.strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var p := line.split(" ", false)
		match p[0]:
			"bounds":
				xmin = p[1].to_float()
				xmax = p[2].to_float()
				zmin = p[3].to_float()
				zmax = p[4].to_float()
			"waterline":
				waterline = p[1].to_float()
			"wade":
				wade = p[1].to_float()
			"h":
				heights.append(Vector2(p[1].to_float(), p[2].to_float()))
			"box":
				boxes.append(p)
			"obj":
				objectives.append({"x": p[2].to_float(), "z": p[3].to_float(), "radius": p[4].to_float(), "name": " ".join(p.slice(5))})
			"vehicle":
				vehicle_homes.append({"type": p[1].to_int(), "x": p[2].to_float(), "z": p[3].to_float()})
			"strip":
				strips.append({"x1": p[1].to_float(), "x2": p[2].to_float(), "z": p[3].to_float(), "width": p[4].to_float()})
	for p in boxes:
		var cx := p[1].to_float()
		var cz := p[2].to_float()
		var sx := p[3].to_float()
		var sz := p[4].to_float()
		var h := p[5].to_float()
		var base := height(cz)
		var low := minf(height(cz - sz / 2.0), height(cz + sz / 2.0))
		blocks.append({
			"min": Vector3(cx - sx / 2.0, low - 0.5, cz - sz / 2.0),
			"max": Vector3(cx + sx / 2.0, base + h, cz + sz / 2.0),
			"material": p[6].to_int(),
		})


func height(z: float) -> float:
	if z <= heights[0].x:
		return heights[0].y
	for i in range(1, heights.size()):
		if z <= heights[i].x:
			var a := heights[i - 1]
			var b := heights[i]
			return a.y + (b.y - a.y) * (z - a.x) / (b.x - a.x)
	return heights[heights.size() - 1].y


## Liefert (x, z) nach achsweiser Verschiebung mit Quaderkollision.
func slide(x: float, z: float, dx: float, dz: float, half: float) -> Vector2:
	var nx := x + dx
	if dx != 0.0:
		for b in blocks:
			var lo: Vector3 = b.min
			var hi: Vector3 = b.max
			if nx + half > lo.x + SKIN and nx - half < hi.x - SKIN and z + half > lo.z + SKIN and z - half < hi.z - SKIN:
				nx = lo.x - half if dx > 0.0 else hi.x + half
	var nz := z + dz
	if dz != 0.0:
		for b in blocks:
			var lo: Vector3 = b.min
			var hi: Vector3 = b.max
			if nx + half > lo.x + SKIN and nx - half < hi.x - SKIN and nz + half > lo.z + SKIN and nz - half < hi.z - SKIN:
				nz = lo.z - half if dz > 0.0 else hi.z + half
	return Vector2(nx, nz)


## Ein 30-Hz-Schritt der Fußbewegung; pos.x = x, pos.y = z.
func move_infantry(pos: Vector2, yaw: float, buttons: int, dt: float) -> Vector2:
	var mx := float((buttons & BTN_RIGHT) != 0) - float((buttons & BTN_LEFT) != 0)
	var mz := float((buttons & BTN_FWD) != 0) - float((buttons & BTN_BACK) != 0)
	var length := sqrt(mx * mx + mz * mz)
	if length == 0.0:
		return pos
	if (buttons & BTN_UP) != 0:
		buttons &= ~BTN_SPRINT
		dt *= 0.55
	var speed := SPRINT if (buttons & BTN_SPRINT) != 0 and mz > 0.0 else WALK
	if pos.y > waterline:
		speed *= WADE_FACTOR
	var s := sin(yaw)
	var c := cos(yaw)
	var step := speed * dt / length
	var moved := slide(pos.x, pos.y, (-s * mz + c * mx) * step, (-c * mz - s * mx) * step, HALF)
	return Vector2(clampf(moved.x, xmin + HALF, xmax - HALF), clampf(moved.y, zmin + HALF, wade))


## Freie Sicht zwischen zwei Punkten (nur Quader und Gelände).
func line_of_sight(a: Vector3, b: Vector3) -> bool:
	for block in blocks:
		var lo: Vector3 = block.min
		var hi: Vector3 = block.max
		if AABB(lo, hi - lo).intersects_segment(a, b) != null:
			return false
	var steps := int(a.distance_to(b) / 2.0) + 1
	for i in range(1, steps):
		var p := a.lerp(b, float(i) / steps)
		if p.y < height(p.z):
			return false
	return true
