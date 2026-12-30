extends RefCounted
## Worauf jemand steht, für die Schrittgeräusche in sound.gd: Bodenfarbe der Map, Bauteil, Deck oder Pfütze.
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.

const Surfaces := preload("res://scripts/surfaces.gd")
## Textur eines Bodens oder Quaders -> Geräusch
const BY_LAYER := {
	Surfaces.GRASS: "grass", Surfaces.SAND: "sand", Surfaces.DIRT: "dirt", Surfaces.ROCK: "gravel",
	Surfaces.CONCRETE: "concrete", Surfaces.ASPHALT: "concrete", Surfaces.WOOD: "wood", Surfaces.BURLAP: "sand",
	Surfaces.ROOF: "concrete", Surfaces.PLASTER: "concrete", Surfaces.METAL: "metal", Surfaces.LEAF: "grass",
	Surfaces.SANDBAGS: "sand", Surfaces.BUSH: "grass", Surfaces.BARK: "wood",
	Surfaces.PALM: "wood", Surfaces.MASONRY: "concrete", Surfaces.RUST: "metal", Surfaces.BASALT: "gravel",
}
## Schnee und Eis haben keine Textur in Surfaces.GROUND.
const FROZEN := "njif"
## Bauteile mit Etagen (`solid`), alles andere ist Beton oder Stein.
const BY_SOLID := {
	LevelView.RUBBLE: "gravel", LevelView.STALL: "wood", LevelView.SANDBAG: "sand", LevelView.NEST: "sand",
	LevelView.WRECK: "metal", LevelView.HEDGEHOG: "metal", LevelView.PLATE: "metal", LevelView.TURF: "grass",
}
## Steiler als das hält keine Pfütze: aus `upward` in surfaces.gd, Höhenunterschied je Meter.
const POOL_SLOPE := 0.17


static func at(game: Game, pos: Vector3) -> String:
	if _wading(game.level, pos):
		return "wade"
	return "puddle" if _in_puddle(game, pos) else _dry(game.level, pos)


## Der Boden liegt unter Wasser und die Füße auch, also nicht auf einem Deck oder Bauteil darüber.
static func _wading(level: LevelData, pos: Vector3) -> bool:
	if not level.has_grid():
		return pos.z > level.waterline and pos.y < 0.3
	var top := level.water(pos.x, pos.z)
	return level.height(pos.x, pos.z) < top and pos.y < top + 0.05


static func _dry(level: LevelData, pos: Vector3) -> String:
	if not level.deck_under(Vector2(pos.x, pos.z), pos.y).is_empty():
		return "wood"  # Kreuzer; der Träger ist weiter unten Metall
	for t in level.lookouts:
		if absf(pos.x - t.x) < 2.3 and absf(pos.z - t.z) < 2.3 and pos.y > t.deck - 0.3:
			return "wood"
	# Das höchste Bauteil unter den Füßen
	var y := level.footing(pos.x, pos.z, pos.y) + 0.02
	for d in level.decks:
		# Unsichtbares Hilfsdeck, etwa im Frachter: Gezeichnet ist das Bauteil auf gleicher Höhe.
		if d.style == "hidden" and level._on_deck(d, pos.x, pos.z):
			y = level.ground(pos.x, pos.z) + 0.02
	var kind := ""
	for k in level._solids_near(pos.x, pos.z):
		var top := level.solid_max[k].y
		if top > y and top <= pos.y + 0.1 and level._overlaps(k, pos.x, pos.z, LevelData.HALF):
			y = top
			var material: int = level.solid_look[k].material
			kind = "metal" if material >= LevelView.SHIP_HULL else BY_SOLID.get(material, "concrete")
	for b: Dictionary in level._buckets.get(Vector2i(floori(pos.x / LevelData.BUCKET), floori(pos.z / LevelData.BUCKET)), []):
		var lo: Vector3 = b.min
		var hi: Vector3 = b.max
		if hi.y > y and hi.y <= pos.y + 0.1 and pos.x > lo.x - LevelData.HALF and pos.x < hi.x + LevelData.HALF and pos.z > lo.z - LevelData.HALF and pos.z < hi.z + LevelData.HALF:
			y = hi.y
			var color: String = LevelView.BOX_COLORS[b.material] if b.material < LevelView.BOX_COLORS.size() else ""
			kind = BY_LAYER.get(Surfaces.LAYERS.get(color, Surfaces.CONCRETE), "concrete")
	if not kind.is_empty():
		return kind
	for d in level.decks:
		if d.active and d.style != "hidden" and absf(pos.y - d.y) < 0.4 and level._on_deck(d, pos.x, pos.z):
			return "metal" if d.hull or d.style == "gang" else "concrete" if d.half_width > 5.0 else "wood"
	return _ground(level, pos.x, pos.z)


static func _ground(level: LevelData, x: float, z: float) -> String:
	if level.paint.is_empty():
		return "sand"
	var i := clampi(int((x - level.xmin) / (level.xmax - level.xmin) * level.paint_size.x), 0, level.paint_size.x - 1)
	var j := clampi(int((z - level.zmin) / (level.zmax - level.zmin) * level.paint_size.y), 0, level.paint_size.y - 1)
	var code := char(level.paint[j * level.paint_size.x + i])
	if code in FROZEN:
		return "snow"
	return BY_LAYER.get(Surfaces.GROUND.get(code, Surfaces.DIRT), "dirt")


## Steht hier eine der gezeichneten Pfützen? Rechnet `soaked` in surfaces.gd nach.
static func _in_puddle(game: Game, pos: Vector3) -> bool:
	if game.view == null or game.view.rain == null:
		return false
	var spot := Vector2(pos.x, pos.z)
	var deck := game.level.deck_under(spot, pos.y)
	if not deck.is_empty():  # Auf dem Kreuzer fahren die Pfützen mit.
		var ship: Node3D = game._vehicles.get(deck.cruiser)
		if ship == null:
			return false
		var local := ship.global_transform.affine_inverse() * pos
		spot = Vector2(local.x, local.z)
	if not pooled(spot):
		return false
	var level := game.level
	for by: Vector2 in [Vector2(0.4, 0), Vector2(0, 0.4)]:
		if deck.is_empty() and absf(level.floor_at(pos.x + by.x, pos.z + by.y, pos.y) - level.floor_at(pos.x - by.x, pos.z - by.y, pos.y)) > 0.8 * POOL_SLOPE:
			return false
	return not game.view.rain.covered(pos + Vector3.UP)


static func pooled(spot: Vector2) -> bool:
	var grid := ((spot * 4.0).floor() + Vector2.ONE * 0.5) / 4.0
	return _blotch(grid * 0.23) * 0.75 + _blotch(grid * 0.9) * 0.25 >= 0.63


static func _speck(p: Vector2) -> float:
	p = Vector2(fposmod(p.x * 0.1031, 1.0), fposmod(p.y * 0.1137, 1.0))
	p += Vector2.ONE * p.dot(Vector2(p.y, p.x) + Vector2.ONE * 33.33)
	return fposmod((p.x + p.y) * p.x * 7.13, 1.0)


static func _blotch(p: Vector2) -> float:
	var i := p.floor()
	var f := p - i
	f = f * f * (Vector2.ONE * 3.0 - 2.0 * f)
	return lerpf(lerpf(_speck(i), _speck(i + Vector2(1, 0)), f.x), lerpf(_speck(i + Vector2(0, 1)), _speck(i + Vector2(1, 1)), f.x), f.y)
