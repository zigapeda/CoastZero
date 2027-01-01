## Jäger mit Möwenflügeln als Flugzeugmodell (Fahrzeugart 3), gebaut in Blender (tools/make_fighter.py).
## Kollision und Trefferfläche im Server: footprint_parts (level.rs), PLANE_PARTS und PLANE_EDGES (sim/vehicles.rs).
extends RefCounted

const M := preload("res://scripts/models.gd")

## Das Modell ist auf Figurengröße gebaut, aber die blockigen Figuren mit großem Kopf brauchen ein größeres Flugzeug.
const SCALE := 1.3
## Füße des Piloten im Cockpit, in Modellkoordinaten vor der Vergrößerung (Gegenstück zu SEATS in game.gd).
const PILOT_SEAT := Vector3(0, 0.9, 0.55)  # sitzend ragt die Figur 1,35 m auf: Kopf knapp unter dem Glas
## So viel tiefer wird die Figur gezeichnet, damit Helme und Hüte unter die Haube passen; der Blick des Piloten bleibt.
const PILOT_DROP := 0.1
## Haltung am Boden: Die Räder stehen 0,21 m unter dem Modellursprung, das Heck sitzt auf dem Spornrad.
const WHEEL_DROP := 0.21
const CONTACT := Vector3(0, -0.21, -0.62)
const TAIL_WHEEL_LOW := Vector2(2.7, 0.48)  # z und Unterkante des Spornrads


## Lage des Rumpfs samt Vergrößerung: `ground` 1 = steht auf den Rädern (Nase hoch), 0 = waagerecht im Flug.
static func stance(ground: float) -> Transform3D:
	var tilt := atan2(TAIL_WHEEL_LOW.y - CONTACT.y, TAIL_WHEEL_LOW.x - CONTACT.z) * ground
	var lift := Transform3D(Basis.IDENTITY, Vector3(0, WHEEL_DROP * SCALE, 0))
	var contact := CONTACT * SCALE
	var turn := Transform3D(Basis(Vector3.RIGHT, tilt), contact) * Transform3D(Basis.IDENTITY, -contact)
	return lift * turn * Transform3D(Basis.from_scale(Vector3.ONE * SCALE), Vector3.ZERO)


## Wo der Pilot sitzt, ohne die Vergrößerung auf die Figur zu übertragen.
static func pilot(hull: Transform3D, aim: float) -> Transform3D:
	return Transform3D(hull.basis.orthonormalized() * Basis(Vector3.UP, aim), hull * PILOT_SEAT)


## Augen in der Innenansicht über den Füßen des Piloten: so hoch, dass die Motorhaube unter der Schusslinie bleibt.
const VIEW_EYE := Vector3(0, 1.72, 0)
## Scheibe des Reflexvisiers vor den Augen, durch die man zielt: Mitte und halbe Größe.
const SIGHT_AT := Vector3(0, 0.02, -0.85)
const SIGHT_HALF := Vector2(0.27, 0.25)
const OFFICE_SCALE := 0.6
## Vollausschlag der Zeiger: Tempo in m/s, Höhe in m
const DIAL_SPEED := 40.0
const DIAL_HEIGHT := 160.0


## Kamera der Innenansicht, fest mit dem Rumpf verbunden und genau in Flugrichtung. `body` ist die Lage von "Body".
static func view(ride: Transform3D, body: Transform3D) -> Transform3D:
	return ride * pilot(body, 0.0) * Transform3D(Basis.IDENTITY, VIEW_EYE)


## Innenansicht an oder aus. Das Modell von außen ist für den Blick von innen zu eng: Drinnen steht ein eigenes Cockpit
## vor den Augen, und statt der Propellerblätter dreht sich nur ein durchsichtiger Schleier.
static func show_cockpit(plane: Node3D, on: bool, speed := 0.0, height := 0.0) -> void:
	var body := plane.get_node("Body") as Node3D
	var prop := body.get_node("Prop") as Node3D
	prop.visible = not on
	for hood in body.find_children("Hood*", "MeshInstance3D", true, false):
		(hood as Node3D).visible = not on
	var office := plane.get_node_or_null("Office") as Node3D
	if office == null:
		if not on:
			return
		office = _office(plane)
	office.visible = on
	# Ein Drittel der Drehzahl: ruhig genug zum Zielen, und bei drei Blättern springt es beim Überlauf des Winkels nicht.
	(office.get_node("Blur") as Node3D).rotation.z = prop.rotation.z / 3.0
	# Verkleinert auf die Augen zu: Das Bild bleibt gleich, aber der Rumpf ragt nicht durch das Brett.
	office.transform = view(Transform3D.IDENTITY, body.transform) * Transform3D(Basis.from_scale(Vector3.ONE * OFFICE_SCALE), Vector3.ZERO)
	for hand: Array in [["Speed", speed / DIAL_SPEED], ["Height", height / DIAL_HEIGHT]]:
		(office.get_node(hand[0]) as Node3D).rotation.z = lerpf(2.4, -2.4, clampf(hand[1], 0.0, 1.0))


## Cockpit in Kamerakoordinaten: Instrumentenbrett, Reflexvisier mit Glasscheibe, Rahmen der Frontscheibe, Bordwände.
static func _office(plane: Node3D) -> Node3D:
	var office := M.pivot(plane, Vector3.ZERO, "Office")
	# Instrumentenbrett mit gewölbter Blende darüber
	var rim := func(t: float) -> Vector3: return Vector3(1.15 * t, -0.42 - 0.22 * pow(absf(t), 2.5), -0.9)
	var front := SurfaceTool.new()
	front.begin(Mesh.PRIMITIVE_TRIANGLES)
	front.set_normal(Vector3.BACK)
	for n in 24:
		var a: Vector3 = rim.call(n / 12.0 - 1.0)
		var b: Vector3 = rim.call((n + 1) / 12.0 - 1.0)
		M.rod(office, a, b, 0.03, "dark")
		ball(office, 0.03, b, "dark")
		var back := Vector3(0, 0, -0.04)
		var deep := Vector3(0, -0.8, 0)
		for v: Vector3 in [a, b, b + deep, a, b + deep, a + deep]:
			front.add_vertex(v + back)
	var board := MeshInstance3D.new()
	board.mesh = front.commit()
	board.material_override = M.material("iron")
	office.add_child(board)
	# Runde Anzeigen; Tempo (links) und Höhe (rechts) leben, die kleinen sind Zierde.
	for dial: Array in [[-0.3, -0.6, 0.1, "Speed"], [0.3, -0.6, 0.1, "Height"], [0.0, -0.61, 0.09, ""], [-0.56, -0.62, 0.065, ""], [0.56, -0.62, 0.065, ""]]:
		gauge(office, Vector3(dial[0], dial[1], -0.925), dial[2], dial[3], dial[0] * 2.0)
	# Reflexvisier: Gehäuse auf dem Brett, zwei Streben, dazwischen die Scheibe
	M.box(office, Vector3(0.2, 0.13, 0.12), Vector3(0, -0.38, -0.85), "dark")
	M.cylinder(office, 0.05, 0.03, Vector3(0, -0.3, -0.85), "glass", 14)
	var low := SIGHT_AT.y - SIGHT_HALF.y
	for side: float in [-1.0, 1.0]:
		var foot := Vector3(SIGHT_HALF.x * 0.86 * side, low, SIGHT_AT.z)
		var head := Vector3(SIGHT_HALF.x * side, SIGHT_AT.y + SIGHT_HALF.y, SIGHT_AT.z)
		M.rod(office, foot, head, 0.011, "dark")
		M.rod(office, foot, Vector3(0.09 * side, -0.4, SIGHT_AT.z), 0.014, "dark")
	M.rod(office, Vector3(-SIGHT_HALF.x * 0.86, low, SIGHT_AT.z), Vector3(SIGHT_HALF.x * 0.86, low, SIGHT_AT.z), 0.009, "dark")
	sight_pane(office)
	# Frontscheibe: Bogen über dem Brett, davor zwei schräge Streben; dazwischen ist alles frei.
	var bow := func(t: float) -> Vector3: return Vector3(-cos(t) * 1.12, -0.55 + sin(t) * 1.2, -0.8)
	for n in 24:
		M.rod(office, bow.call(PI * n / 24.0), bow.call(PI * (n + 1) / 24.0), 0.028, "dark")
		ball(office, 0.028, bow.call(PI * (n + 1) / 24.0), "dark")
	for side: float in [-1.0, 1.0]:
		M.rod(office, Vector3(0.74 * side, -0.48, -0.9), bow.call(PI / 2.0 + side * 0.46), 0.016, "dark")
		M.box(office, Vector3(0.06, 0.5, 1.2), Vector3(1.05 * side, -0.85, -0.4), "interior")  # Bordwand
	_cowl(office)
	haze(office, "Blur", BLUR_AT, BLUR_RADIUS, 3)
	M.bake(office, ["Speed", "Height", "Cowl", "Blur"])
	for m: MeshInstance3D in office.find_children("*", "MeshInstance3D", true, false):
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return office


## Scheibe des Reflexvisiers; das Leuchtbild darauf zeichnet hud.gd.
static func sight_pane(parent: Node3D) -> void:
	var pane := MeshInstance3D.new()
	pane.name = "Pane"
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corner := func(x: float, y: float) -> Vector3: return SIGHT_AT + Vector3(SIGHT_HALF.x * x * (1.0 if y > 0.0 else 0.86), SIGHT_HALF.y * y, 0)
	for v: Vector3 in [corner.call(-1, -1), corner.call(-1, 1), corner.call(1, 1), corner.call(-1, -1), corner.call(1, 1), corner.call(1, -1)]:
		st.add_vertex(v)
	pane.mesh = st.commit()
	var tint := StandardMaterial3D.new()
	tint.albedo_color = Color(0.55, 0.85, 0.75, 0.1)
	tint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tint.cull_mode = BaseMaterial3D.CULL_DISABLED
	pane.material_override = tint
	parent.add_child(pane)


## Runde Anzeige, zum Betrachter (+z) gewandt. Der Zeiger heißt `hand_name`; ohne Namen steht er fest auf `rest`.
static func gauge(parent: Node3D, at: Vector3, r: float, hand_name := "", rest := 0.0) -> void:
	disc(parent, r + 0.012, 0.012, at, "steel").rotation.x = PI / 2.0
	disc(parent, r, 0.016, at, "dark").rotation.x = PI / 2.0
	for n in 9:
		var a := lerpf(2.4, -2.4, n / 8.0)
		var mark := M.box(parent, Vector3(0.006, r * 0.22, 0.004), at + Vector3(-sin(a), cos(a), 0) * r * 0.82 + Vector3(0, 0, 0.01), "white")
		mark.rotation.z = a
	var hand := M.pivot(parent, at + Vector3(0, 0, 0.014), hand_name if hand_name != "" else "Dial")
	M.box(hand, Vector3(0.01, r * 0.75, 0.004), Vector3(0, r * 0.32, 0), "brass")
	hand.rotation.z = 0.0 if hand_name != "" else rest


## Motorhaube für den Blick von innen: beginnt so breit wie das Instrumentenbrett zwischen den Streben und läuft nach vorn
## über die Schnauze des Modells. Oben bleibt sie so flach, dass die Schusslinie frei ist.
static func _cowl(office: Node3D) -> void:
	const RINGS := 14
	const FIELDS := 28
	var at := func(ring: int, field: int) -> Vector3:
		var t := float(ring) / RINGS
		var u := 2.0 * field / FIELDS - 1.0
		u = signf(u) * (1.0 - pow(1.0 - absf(u), 1.6))  # an den Seiten dichter
		var p := lerpf(6.0, 2.2, t)
		var drop := lerpf(0.5, 1.6, t) * (1.0 - pow(maxf(0.0, 1.0 - pow(absf(u), p)), 1.0 / p))
		return Vector3(lerpf(1.0, 1.95, t) * u, lerpf(-0.455, -1.1, t) - drop, lerpf(-0.97, -6.95, t))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring in RINGS:
		for field in FIELDS:
			var a: Vector3 = at.call(ring, field)
			var b: Vector3 = at.call(ring, field + 1)
			var c: Vector3 = at.call(ring + 1, field + 1)
			var d: Vector3 = at.call(ring + 1, field)
			for v: Vector3 in [a, d, c, a, c, b]:
				st.add_vertex(v)
	st.index()
	st.generate_normals()
	var skin := MeshInstance3D.new()
	skin.mesh = st.commit()
	# Wer selbst fliegt, sieht sein Flugzeug immer in der eigenen Farbe (plane_livery in game.gd).
	var paint := M.material("ally").duplicate() as StandardMaterial3D
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	skin.material_override = paint
	M.pivot(office, Vector3.ZERO, "Cowl").add_child(skin)


## Drehender Propeller oder Rotor von innen: eine fast klare Scheibe mit einer weichen Schliere je Blatt und einem Hauch Gelb
## von den Blattspitzen. Beim Jäger größer als das Modell, damit ihr Rand nicht am Fadenkreuz liegt.
const BLUR_AT := Vector3(0, -2.4, -7.2)
const BLUR_RADIUS := 5.0
const BLUR_ALPHA := Vector2(0.03, 0.13)  # zwischen und in den Schlieren


static func haze(office: Node3D, node_name: String, at: Vector3, radius: float, blades: int) -> void:
	const FIELDS := 72
	# Radius und Stärke; der Rand läuft weich aus
	var rings: Array[Vector2] = [Vector2(0.12, 0.0), Vector2(0.3, 1.0), Vector2(0.86, 1.0), Vector2(0.93, 0.9), Vector2(1.0, 0.0)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var add := func(ring: int, field: int) -> void:
		var a := TAU * field / FIELDS
		var smear := pow(0.5 + 0.5 * cos(blades * a), 3.0)
		var tint := Color(0.75, 0.6, 0.2) if ring == 3 else Color(0.08, 0.08, 0.1)
		tint.a = lerpf(BLUR_ALPHA.x, BLUR_ALPHA.y, smear) * rings[ring].y
		st.set_color(tint)
		st.add_vertex(Vector3(cos(a), sin(a), 0) * rings[ring].x * radius)
	for ring in rings.size() - 1:
		for field in FIELDS:
			for v: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				add.call(ring + v.x, field + v.y)
	var veil := MeshInstance3D.new()
	veil.name = "Haze"
	veil.mesh = st.commit()
	var look := StandardMaterial3D.new()
	look.vertex_color_use_as_albedo = true
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.cull_mode = BaseMaterial3D.CULL_DISABLED
	veil.material_override = look
	M.pivot(office, at, node_name).add_child(veil)


## Flache runde Scheibe (Flügelspitze, Abzeichen), Achse nach oben.
static func disc(parent: Node3D, radius: float, thick: float, at: Vector3, color: String) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = thick
	mesh.radial_segments = 20
	mesh.rings = 0
	return M._instance(parent, mesh, at, color, false)


static func ball(parent: Node3D, radius: float, at: Vector3, color: String) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 16
	mesh.rings = 8
	return M._instance(parent, mesh, at, color, false)


## Höhe der Möwenflügel über der Spannweite x (0 = Rumpfmitte): fließend nach unten zum Knick, dann wieder hoch.
static func gull_y(x: float) -> float:
	var knick := 1.55
	if x < knick:
		var t := x / knick
		return lerpf(1.05, 0.72, t * t * (3.0 - 2.0 * t))
	var u := (x - knick) / (3.95 - knick)
	return 0.72 + 0.34 * sin(u * PI / 2.0)


const MODEL := preload("res://models/fahrzeuge/jaeger.glb")
## Farben je Anstrich: Lack, Unterseite, Blechfugen, Seitenruder samt Propellernabe. Alles Übrige bleibt wie im Modell.
const LIVERIES := {
	"ally": {"paint": Color("3f6f9e"), "belly": Color("8fa3b5"), "rudder": Color("b3322a")},
	"enemy": {"paint": Color("e2e2dd"), "belly": Color("b9bcbb"), "seam": Color("55585a"), "rudder": Color("c0261d")},
	"neutral": {"paint": Color("6b6b47"), "belly": Color("a3a48f"), "seam": Color("35351f"), "rudder": Color("6b6b47")},
}
static var _paints := {}
static var _shader: Shader
## Alle undurchsichtigen Stoffe in einer Fläche (tools/merge_surfaces.py): UV.x ist die Nummer des Stoffs.
const PARTS := "
shader_type spatial;
render_mode cull_disabled;
uniform vec3 tint[%d] : source_color;
uniform vec2 finish[%d];
uniform vec3 glow[%d];
varying flat int part;
void vertex() {
	part = int(round(UV.x));
}
void fragment() {
	ALBEDO = tint[part];
	ROUGHNESS = finish[part].x;
	METALLIC = finish[part].y;
	EMISSION = glow[part];
}
"


## Gemeinsames Material des Modells mit den Farben des Anstrichs.
static func _paint(livery: String, from: Material) -> ShaderMaterial:
	if not _paints.has(livery):
		var parts: Array = from.get_meta("extras").parts
		var tint := PackedColorArray()
		var finish := PackedVector2Array()
		var glow := PackedVector3Array()
		for part: Dictionary in parts:
			var own := Color(part.color[0], part.color[1], part.color[2]).linear_to_srgb()
			tint.append((LIVERIES[livery] as Dictionary).get(part.name, own))
			finish.append(Vector2(part.rough, part.metal))
			glow.append(Vector3(part.glow[0], part.glow[1], part.glow[2]))
		var coat := ShaderMaterial.new()
		if _shader == null:
			_shader = Shader.new()
			_shader.code = PARTS % [parts.size(), parts.size(), parts.size()]
		coat.shader = _shader
		coat.set_shader_parameter("tint", tint)
		coat.set_shader_parameter("finish", finish)
		coat.set_shader_parameter("glow", glow)
		_paints[livery] = coat
	return _paints[livery]


## Einmotoriger Jäger mit Möwenflügeln; Ursprung am Boden unter der Flügelmitte, Nase nach -z.
## Die Teile hängen an "Body", der Propeller an "Body/Prop", die Haube an "Body/Hood".
## `livery`: "ally" blau mit Kokarden, "enemy" weiß mit roten Rauten (bewusst kein echtes Zeichen), "neutral" olivgrau ohne Abzeichen.
static func build(livery := "ally") -> Node3D:
	if not LIVERIES.has(livery):
		livery = "neutral"
	var root := Node3D.new()
	var body := M.pivot(root, Vector3.ZERO, "Body")
	var model := MODEL.instantiate() as Node3D
	var source := model.find_child("Body", true, false) as Node3D
	if source == null:
		source = model  # Ein einzelner Wurzelknoten geht beim Import in der Szene auf.
	for part in source.get_children():
		source.remove_child(part)
		part.owner = null
		if (part.name == "Ours" and livery != "ally") or (part.name == "Theirs" and livery != "enemy"):
			part.free()
		else:
			body.add_child(part)
	model.free()
	for mi: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		if mi.name in ["Inlay", "Ours", "Theirs"]:
			# Cockpitwanne, Fugen und Abzeichen liegen dicht an der Außenhaut: Ihr Schatten gäbe dort Streifen.
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.lod_bias = 8.0  # dünne Linien nicht schon aus der Nähe ausdünnen
		for n in mi.mesh.get_surface_count():
			var from := mi.mesh.surface_get_material(n)
			if from.resource_name == "parts":
				mi.set_surface_override_material(n, _paint(livery, from))
	body.transform = stance(1.0)
	return root
