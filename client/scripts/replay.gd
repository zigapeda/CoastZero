extends Net
## Spielt die Aufzeichnung eines Fehlerberichts ab: Der Client bekommt dieselben Pakete zur selben Zeit, Kommandos und
## Kamera kommen aus der Datei. `analyse` rechnet dazu jeden eigenen Schuss nach.
## Aufruf: tools/bugreport.sh [--play] DATEI.zip

## Beim Vorspulen bleiben Schüsse und Explosionen aus, die länger zurückliegen.
const FRESH_MS := 1000.0
## Wie im Server (sim/mod.rs, level.rs)
const MAX_REWIND := 8.0
const BODY_HALF := 0.4
const BODY_HEIGHT := 1.85
const DROP_CROUCH := 0.55
const DROP_PRONE := 1.15
## So genau kennt der Client Mündung, Einschlag und Ziel (2-cm-Schritte im Paket).
const EDGE := 0.03
## Reichweite je Hauptwaffe, zuletzt die Pistole (gun in sim/mod.rs)
const RANGES := [150.0, 300.0, 80.0, 170.0, 70.0]

var info := {}
var text := ""
var error := ""
## Je Eintrag {at, data}, Zeit in ms ab Beginn
var packets: Array[Dictionary] = []
## Je Eintrag {at, cmd, eye, turn, body, fov, inside, overview}
var steps: Array[Dictionary] = []
var length := 0.0
var clock := 0.0
var speed := 1.0
var paused := false

var _nonce := 0
var _greeted := false
var _next_packet := 0
var _next_step := 0


func _init(path: String) -> void:
	recorder = null
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		error = "%s ist kein lesbarer Fehlerbericht." % path
		return
	var parsed: Variant = JSON.parse_string(zip.read_file("info.json").get_string_from_utf8())
	text = zip.read_file("beschreibung.txt").get_string_from_utf8()
	var raw := zip.read_file("aufzeichnung.bin")
	zip.close()
	if not parsed is Dictionary:
		error = "%s ist kein lesbarer Fehlerbericht." % path
		return
	info = parsed
	if int(info.get("protocol", 0)) != VERSION:
		error = "Der Bericht stammt aus Version %s (Protokoll %d), dieser Client spricht Protokoll %d. Checke den passenden Stand aus." % [info.get("version", "?"), info.get("protocol", 0), VERSION]
		return
	_read(raw)
	if packets.is_empty() or steps.is_empty():
		error = "Die Aufzeichnung ist leer."


func _read(raw: PackedByteArray) -> void:
	var at := 0
	var start := -1
	while at + 7 <= raw.size():
		var time := raw.decode_u32(at)
		var kind := raw[at + 4]
		var size := raw.decode_u16(at + 5)
		var data := raw.slice(at + 7, at + 7 + size)
		at += 7 + size
		if data.size() < size:
			break
		if start < 0:
			start = time
		length = time - start
		if kind == Recorder.PACKET:
			packets.append({"at": length, "data": data})
		elif kind == Recorder.STEP and size == COMMAND_BYTES + 41:
			var b := StreamPeerBuffer.new()
			b.data_array = data
			var cmd := get_command(b)
			var v: Array[Vector3] = []
			for i in 3:
				var x := b.get_float()
				var y := b.get_float()
				v.append(Vector3(x, y, b.get_float()))
			var fov := b.get_float()
			var flags := b.get_u8()
			steps.append({"at": length, "cmd": cmd, "eye": v[0], "turn": v[1], "body": v[2], "fov": fov, "inside": (flags & 1) != 0, "overview": (flags & 2) != 0})


# ---------------------------------------------------------------- Anstelle der Verbindung

func open(_host: String, _port: int) -> bool:
	return error.is_empty()


func send_hello(nonce: int, _cls: int, _player_name: String, _seal: Seal = null, _challenge := PackedByteArray()) -> void:
	_nonce = nonce


func send_input(_session: int, _cmds: Array) -> void:
	pass


func send_bye(_session: int) -> void:
	pass


func advance(delta: float) -> void:
	clock = minf(clock + delta * 1000.0, length)


func at_end() -> bool:
	return clock >= length


## Springt an eine Stelle; true, wenn es zurückgeht und der Client von vorn beginnen muss.
func seek(to: float) -> bool:
	to = clampf(to, 0.0, length)
	var back := to < clock
	clock = to
	if back:
		_next_packet = 0
		_next_step = 0
	return back


func receive() -> Array:
	if not _greeted:
		for p in packets:
			var first := parse(p.data)
			if first.get("kind", 0) == SNAPSHOT:
				_greeted = true
				return [{"kind": WELCOME, "nonce": _nonce, "session": 0, "player": int(info.player), "level_hash": first.level_hash, "tick_rate": 30, "how": int(first.reversed) | int(first.night) << 1 | int(first.weather) << 2, "admin_available": false, "challenge": PackedByteArray()}]
		return []
	var out: Array = []
	while _next_packet < packets.size() and packets[_next_packet].at <= clock:
		var msg := parse(packets[_next_packet].data)
		if packets[_next_packet].at < clock - FRESH_MS and msg.has("events"):
			msg.events = []
		if not msg.is_empty():
			out.append(msg)
		_next_packet += 1
	return out


## Fällige eigene Schritte; nach einem Sprung nur die, die noch unbestätigt sein können.
func due_steps() -> Array[Dictionary]:
	var from := _next_step
	while _next_step < steps.size() and steps[_next_step].at <= clock:
		_next_step += 1
	return steps.slice(maxi(from, _next_step - 60), _next_step)


## Die beiden Schritte rund um die Uhr und das Mischverhältnis.
func _around() -> Array:
	var i := 0
	var end := steps.size()
	while i < end:
		var mid := (i + end) / 2
		if steps[mid].at <= clock:
			i = mid + 1
		else:
			end = mid
	var a := steps[maxi(i - 1, 0)]
	var b := steps[mini(i, steps.size() - 1)]
	return [a, b, clampf((clock - a.at) / maxf(b.at - a.at, 1.0), 0.0, 1.0)]


func view_tick() -> float:
	var s := _around()
	return lerpf(s[0].cmd.view_tick, s[1].cmd.view_tick, s[2])


## Stellt die Kamera dorthin, wo sie beim Spieler stand.
func aim(camera: Camera3D) -> void:
	var s := _around()
	var a: Dictionary = s[0]
	var b: Dictionary = s[1]
	var t: float = s[2] if a.eye.distance_to(b.eye) < 4.0 else 0.0
	camera.position = a.eye.lerp(b.eye, t)
	camera.rotation = Vector3(lerp_angle(a.turn.x, b.turn.x, t), lerp_angle(a.turn.y, b.turn.y, t), lerp_angle(a.turn.z, b.turn.z, t))
	camera.fov = lerpf(a.fov, b.fov, t)


# ---------------------------------------------------------------- Auswertung

func analyse() -> PackedStringArray:
	var out := PackedStringArray()
	out.append("Bericht von Spieler %d am %s" % [info.player, info.time])
	out.append("Beschreibung: %s" % text)
	out.append("Version %s · %s · %s · %d Bilder/s" % [info.version, info.os, info.gpu, info.fps])
	var me := int(info.player)
	var snaps: Array[Dictionary] = []
	var by_tick := {}
	var gap := 0.0
	var last_at := -1.0
	for p in packets:
		var s := parse(p.data)
		if s.get("kind", 0) != SNAPSHOT or (not snaps.is_empty() and s.tick <= snaps[-1].tick):
			continue
		s.at = p.at
		if last_at >= 0.0:
			gap = maxf(gap, p.at - last_at)
		last_at = p.at
		snaps.append(s)
		by_tick[s.tick] = s
	if snaps.is_empty():
		return out
	var by_seq := {}
	for s in steps:
		by_seq[s.cmd.seq] = s
	var ticks: int = snaps[-1].tick - snaps[0].tick + 1
	out.append("Aufzeichnung: %.0f s, %s · %d von %d Snapshots angekommen, längste Pause %.0f ms" % [length / 1000.0, info.map, snaps.size(), ticks, gap])
	out.append("")
	out.append("Eigene Schüsse (Zeit vor der Meldung, Server-Tick):")
	var seen := {}
	var shots := PackedInt32Array()
	var before: Dictionary = {}
	for s in snaps:
		var fresh: Array = s.events.filter(func(e: Dictionary) -> bool: return s.tick - int(seen.get(e.id, -1000)) > 90)
		for e: Dictionary in s.events:
			seen[e.id] = s.tick
		for e: Dictionary in fresh:
			# Der erste Snapshot wiederholt Ereignisse, deren Tick unbekannt ist.
			if e.type == Game.EV_SHOT and e.a == me and not before.is_empty():
				shots.append(s.tick)
				var line := "  -%5.1f s  %d%s  %s" % [(length - s.at) / 1000.0, s.tick, " (±%d, Paketverlust)" % (s.tick - before.tick - 1) if s.tick > before.tick + 1 else "", _judge(s, before, e, fresh, me, by_tick, by_seq)]
				out.append(line)
		before = s
	if shots.is_empty():
		out.append("  keine")
	var dry := _dry_clicks(snaps, shots)
	if not dry.is_empty():
		out.append("")
		out.append("Klicks ohne Schuss:")
		out.append_array(dry)
	return out


func _name(id: int, e: Dictionary) -> String:
	return "%s %d" % ["Bot" if e.bot else "Spieler", id]


## Was aus einem Schuss wurde und, wenn er niemanden traf, woran es lag.
func _judge(s: Dictionary, before: Dictionary, shot: Dictionary, events: Array, me: int, by_tick: Dictionary, by_seq: Dictionary) -> String:
	var notes := PackedStringArray()
	var from: Vector3 = shot.from
	var path: Vector3 = shot.to - from
	var dir := path.normalized()
	var step: Dictionary = by_seq.get(s.me.ack, {})
	var view: float = s.tick
	if not step.is_empty():
		view = step.cmd.view_tick
		var age: float = s.tick - view
		if age > MAX_REWIND:
			notes.append("Ansicht %.1f Ticks alt, der Server spult nur %.0f zurück" % [age, MAX_REWIND])
		if not s.me.in_vehicle:
			var off := Vector2(from.x - step.body.x, from.z - step.body.z).length()
			if off > 0.3:
				notes.append("eigene Position wich %.2f m vom Server ab" % off)
			var spread := rad_to_deg(dir.angle_to(Game.dir_from(step.cmd.yaw, step.cmd.pitch)))
			notes.append("Streuung %.1f°" % spread)
	view = clampf(view, s.tick - MAX_REWIND, s.tick - 1)
	var tail := " [%s]" % ", ".join(notes) if not notes.is_empty() else ""
	var hits := PackedStringArray()
	for e: Dictionary in events:
		if e.type == Game.EV_HIT and e.b == me and e.a != me:
			var who: Dictionary = s.entities.get(e.a, {"bot": false})
			hits.append("%s, Schaden %d%s" % [_name(e.a, who), e.value, " (Kopf)" if e.head else ""])
		elif e.type == Game.EV_VEHICLE_HIT and e.b == me:
			hits.append("Fahrzeug %d, Schaden %d" % [e.a, e.value])
	if not hits.is_empty():
		return "TREFFER %s%s" % [" + ".join(hits), tail]
	var best := {}
	for id: int in s.entities:
		# Menschen schießen im Takt vor den Bots: Leben und Haltung gelten vom Schritt davor.
		var e: Dictionary = before.entities.get(id, {})
		if e.is_empty() or not e.bot or not e.alive or e.seated:
			continue
		var at := _seen_at(id, view, by_tick, e.pos)
		var height := 0.65 if e.prone else BODY_HEIGHT - (DROP_CROUCH if e.crouching else 0.0)
		var half := 0.9 if e.prone else BODY_HALF  # wer liegt, nur ungefähr
		var body := AABB(at - Vector3(half, 0, half), Vector3(half * 2.0, height, half * 2.0))
		var along := maxf((body.get_center() - from).dot(dir), 0.0)
		var p := from + dir * along
		var miss := p.distance_to(p.clamp(body.position, body.end))
		# Nach Winkel, sonst gewinnt immer der Nächststehende.
		var score := miss / maxf(along, 1.0)
		if along > 0.0 and (best.is_empty() or score < best.score):
			var entry: Variant = body.intersects_segment(from, from + dir * (along + 2.0))
			best = {"front": from.distance_to(entry) if entry != null else along - half, "score": score, "miss": miss, "along": along, "id": id, "e": e, "sure": body.grow(-EDGE).intersects_segment(from, from + dir * (along + 2.0)) != null}
	if best.is_empty() or best.score > 0.2:
		return "daneben, kein Gegner in der Nähe der Schusslinie; Einschlag nach %.1f m%s" % [path.length(), tail]
	var target := "%s in %.1f m" % [_name(best.id, best.e), best.along]
	var gun_range: float = RANGES[4 if s.me.slot == 1 else clampi(s.me.gun, 0, 3)]
	if absf(path.length() - gun_range) < 0.05 and best.along > gun_range:
		return "ZU WEIT: Reichweite %.0f m, %s%s" % [gun_range, target, tail]
	if path.length() < best.front - EDGE:
		return "VERDECKT: Einschlag nach %.1f m bei (%.1f, %.1f, %.1f), dahinter %s (Linie %s)%s" % [path.length(), shot.to.x, shot.to.y, shot.to.z, target, "hätte getroffen" if best.miss < 0.02 else "%.2f m daneben" % best.miss, tail]
	if best.miss < 0.02 and not best.sure:
		return "KNAPP: am Rand von %s vorbei, unter %.0f cm%s" % [target, EDGE * 200.0, tail]
	if best.miss < 0.02:
		return "UNKLAR: Linie geht durch %s, der Server meldet keinen Treffer; Einschlag nach %.1f m bei (%.1f, %.1f, %.1f)%s" % [target, path.length(), shot.to.x, shot.to.y, shot.to.z, tail]
	return "daneben: %.2f m an %s vorbei%s" % [best.miss, target, tail]


## Position einer Figur zum dargestellten Tick, wie der Server sie für den Schuss zurückspult.
func _seen_at(id: int, view: float, by_tick: Dictionary, fallback: Vector3) -> Vector3:
	var a: Dictionary = by_tick.get(floori(view), {})
	var b: Dictionary = by_tick.get(ceili(view), {})
	var known := func(s: Dictionary) -> bool: return not s.is_empty() and s.entities.has(id) and not s.entities[id].seated
	if known.call(a) and known.call(b):
		return a.entities[id].pos.lerp(b.entities[id].pos, view - floorf(view))
	return a.entities[id].pos if known.call(a) else b.entities[id].pos if known.call(b) else fallback


## Klicks mit Schusswaffe zu Fuß, auf die der Server binnen einer halben Sekunde nicht geschossen hat.
func _dry_clicks(snaps: Array[Dictionary], shots: PackedInt32Array) -> PackedStringArray:
	var out := PackedStringArray()
	var k := 0
	for i in range(1, steps.size()):
		var cmd: Dictionary = steps[i].cmd
		if cmd.shot == steps[i - 1].cmd.shot or cmd.slot > 1:
			continue
		while k < snaps.size() and snaps[k].me.ack < cmd.seq:
			k += 1
		if k == snaps.size() or snaps[-1].tick < snaps[k].tick + 15:
			break
		var s := snaps[k]
		if not s.me.alive or s.me.in_vehicle or s.phase != 0:
			continue
		var at := shots.bsearch(s.tick - 1)
		if at < shots.size() and shots[at] <= s.tick + 15:
			continue
		out.append("  -%5.1f s  %d  Munition %d, Nachladen noch %.1f s, Wartezeit %.1f s" % [(length - steps[i].at) / 1000.0, s.tick, s.me.ammo, s.me.reload, s.me.cooldown])
	return out
