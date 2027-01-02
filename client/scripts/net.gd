class_name Net
extends RefCounted
## UDP-Protokoll, Gegenstück zu server/src/proto.rs. Alles little-endian.

const Seal := preload("res://scripts/seal.gd")
const Recorder := preload("res://scripts/recorder.gd")
const MAGIC := 0x5A43
const VERSION := 40
## Feste Zahl der Fortschrittswerte im Snapshot (MAX_OBJECTIVES auf dem Server).
const MAX_OBJECTIVES := 6

const HELLO := 1
const INPUT := 2
const BYE := 3
const DISCOVER := 4
const ADMIN := 5
const REPORT := 6
const RESUME := 7
const WELCOME := 10
const REJECT := 11
const SNAPSHOT := 12
const ROSTER := 13
const SERVER_INFO := 14
const ADMIN_STATE := 15
const CHALLENGE := 16
const REPORT_ACK := 17
const PRIVACY := 18
const LOBBY := 19
const DISCOVER_BYTES := 32
## Statt der Klasse im HELLO: erst nach der Datenschutzerklärung fragen (server/src/proto.rs).
const ASK_PRIVACY := 0xFF
const PRIVACY_CHUNK := 1200
const PRIVACY_BYTES := 12 + PRIVACY_CHUNK
const MAX_PRIVACY := 32 * 1024
const CHALLENGE_BYTES := 16

## Ab hier gehören die Nummern den Bots: erst Team 2, dann Team 1 (wie im Server).
const FIRST_BOT_ID := 68
const FIRST_ALLY_ID := 132

## Ein Kommando im INPUT-Paket (CMD_BYTES im Server)
const COMMAND_BYTES := 40
const COUNTERS := ["shot", "use", "ability", "reload", "restart", "cls", "stance", "slot", "confirm", "spawn", "team", "lamp", "flare"]
## Einstiegspunkt nach Wahl des Servers, für Testläufe (SPAWN_ANY im Server)
const SPAWN_ANY := 255
const REPORT_SAVED := 1
const REPORT_REFUSED := 2

const REJECT_VERSION := 1
const REJECT_FULL := 2
const REJECT_PASSWORD := 3
const REJECT_KICKED := 4
const REJECT_BANNED := 5
## Nach einem Verbindungsabbruch: Reservierung verfallen, Runde vorbei
const REJECT_EXPIRED := 6
const REJECT_ROUND_OVER := 7

## Wie MAX_PASSWORD im Server, in Bytes.
const MAX_PASSWORD := 64
const ADMIN_LOGIN := 1
const ADMIN_KICK := 2
const ADMIN_BAN := 3
const ADMIN_UNBAN_ALL := 4
const ADMIN_MAP := 5
const ADMIN_NEXT := 6
const ADMIN_RESTART := 7
const ADMIN_DIFFICULTY := 8
## Plätze, Bots an oder aus, davon Plätze von Team 1
const ADMIN_CREW := 9
## Nachschub je Kopf, Zeitlimit in Minuten; gilt ab der nächsten Runde.
const ADMIN_RULES := 10
## Nachschub ohne Grenze im Snapshot
const UNLIMITED := 0xFFFF
const ADMIN_OK := 0
const ADMIN_WRONG_PASSWORD := 1
const ADMIN_DENIED := 2

## Ein Insasse nennt statt der Position (6 Byte) nur Fahrzeug und Sitz (1 Byte).
const ENTITY_BYTES := 13
const SEATED_BYTES := 9
const VEHICLE_BYTES := 16
## Kreuzer: Fahrzeugart und Bereich der Rohrerhöhung (CRUISER_PITCH im Server)
const CRUISER := 8
const CRUISER_PITCH := Vector2(-0.05, 0.6)
const EVENT_BYTES := 18
const PING_BYTES := 10
const DEVICE_BYTES := 8

var peer := PacketPeerUDP.new()
## Schreibt für Fehlerberichte mit.
var recorder: Recorder = Recorder.new()


func open(host: String, port: int) -> bool:
	var address := host
	if not address.is_valid_ip_address():
		address = IP.resolve_hostname(host, IP.TYPE_IPV4)
		if address.is_empty():
			address = IP.resolve_hostname(host, IP.TYPE_IPV6)
	if address.is_empty():
		return false
	return peer.connect_to_host(address, port) == OK


func close() -> void:
	peer.close()


static func _packet(kind: int) -> StreamPeerBuffer:
	var b := StreamPeerBuffer.new()
	b.put_u16(MAGIC)
	b.put_u8(VERSION)
	b.put_u8(kind)
	return b


static func discovery_query(nonce: int) -> PackedByteArray:
	var b := _packet(DISCOVER)
	b.put_u32(nonce)
	var data := b.data_array
	data.resize(DISCOVER_BYTES)
	return data


## Länge als u8 und UTF-8, wie Reader::str im Server.
static func text_bytes(text: String) -> PackedByteArray:
	var raw := text.to_utf8_buffer().slice(0, 64)
	var out := PackedByteArray([raw.size()])
	out.append_array(raw)
	return out


## Einmaliger Nachweis, dass der Client sein Siegel kennt (server/src/auth.rs).
static func _proof(key: PackedByteArray, nonce: int, challenge: PackedByteArray, command := PackedByteArray()) -> PackedByteArray:
	var message := PackedByteArray([0, 0, 0, 0])
	message.encode_u32(0, nonce)
	message.append_array(challenge)
	message.append_array(command)
	return Seal.hmac(key, message)


## Fragt nach Stück `index` der Datenschutzerklärung, noch ohne Namen. Die Frage ist so groß wie die Antwort.
func ask_privacy(nonce: int, index: int) -> void:
	var b := _packet(HELLO)
	b.put_u32(nonce)
	b.put_u8(ASK_PRIVACY)
	b.put_u16(index)
	var data := b.data_array
	data.resize(PRIVACY_BYTES)
	peer.put_packet(data)


## Weder Passwort noch Siegel gehen über die Leitung; ohne Challenge oder fertiges Siegel fragt der Server danach.
func send_hello(nonce: int, player_name: String, seal: Seal = null, challenge := PackedByteArray()) -> void:
	var b := _packet(HELLO)
	b.put_u32(nonce)
	b.put_data(text_bytes(player_name.substr(0, 16)))
	if seal != null and not seal.key().is_empty() and not challenge.is_empty():
		b.put_data(challenge)
		b.put_data(seal.id)
		b.put_data(_proof(seal.key(), nonce, challenge))
	peer.put_packet(b.data_array)


## Der Nachweis gilt nur für diesen Befehl mit dieser Nummer in dieser Sitzung.
func send_admin(session: int, nonce: int, challenge: PackedByteArray, key: PackedByteArray, number: int, action: int, args: PackedByteArray) -> void:
	var b := _packet(ADMIN)
	b.put_u32(session)
	b.put_u32(number)
	b.put_u8(action)
	if not args.is_empty():
		b.put_data(args)
	b.put_data(_proof(key, nonce, challenge, b.data_array.slice(8)))
	peer.put_packet(b.data_array)


## cmds: die letzten (höchstens 4) Kommandos, ältestes zuerst.
func send_input(session: int, cmds: Array) -> void:
	var b := _packet(INPUT)
	b.put_u32(session)
	b.put_u8(cmds.size())
	for c: Dictionary in cmds:
		put_command(b, c)
	peer.put_packet(b.data_array)


static func put_command(b: StreamPeerBuffer, c: Dictionary) -> void:
	b.put_u32(c.seq)
	b.put_u8(c.buttons)
	b.put_float(c.yaw)
	b.put_float(c.pitch)
	b.put_float(c.view_tick)
	for key: String in COUNTERS:
		b.put_u8(int(c[key]) & 0xFF)
	b.put_u16(c.kit)
	b.put_u8(int(c.ping) & 0xFF)
	b.put_u8(c.ping_kind)
	for axis in 3:
		b.put_16(clampi(roundi(c.ping_at[axis] * 50.0), -32768, 32767))


static func get_command(b: StreamPeerBuffer) -> Dictionary:
	var c := {}
	c.seq = b.get_u32()
	c.buttons = b.get_u8()
	c.yaw = b.get_float()
	c.pitch = b.get_float()
	c.view_tick = b.get_float()
	for key: String in COUNTERS:
		c[key] = b.get_u8()
	c.kit = b.get_u16()
	c.ping = b.get_u8()
	c.ping_kind = b.get_u8()
	c.ping_at = _pos(b)
	return c


## Stück `index` eines Fehlerberichts mit zusammen `total` Bytes.
func send_report(session: int, id: int, total: int, index: int, chunk: PackedByteArray) -> void:
	var b := _packet(REPORT)
	for v: int in [session, id, total, index]:
		b.put_u32(v)
	b.put_data(chunk)
	peer.put_packet(b.data_array)


## Bittet nach einem Verbindungsabbruch um die alte Sitzung.
func send_resume(nonce: int, session: int) -> void:
	var b := _packet(RESUME)
	b.put_u32(nonce)
	b.put_u32(session)
	peer.put_packet(b.data_array)


func send_bye(session: int) -> void:
	var b := _packet(BYE)
	b.put_u32(session)
	peer.put_packet(b.data_array)


## Holt alle wartenden Pakete als Dictionaries ab; ungültige werden verworfen.
func receive() -> Array:
	var out: Array = []
	while peer.get_available_packet_count() > 0:
		var data := peer.get_packet()
		var msg := parse(data)
		if not msg.is_empty():
			# ROSTER nicht: Dort stehen die Namen der Spieler.
			if msg.kind == SNAPSHOT:
				recorder.packet(data)
				msg.raw = data
			out.append(msg)
	return out


static func _left(b: StreamPeerBuffer) -> int:
	return b.get_size() - b.get_position()


## Fahrzeugschaden aus einem Byte: bis 200 genau, darüber in Zehnern. Gegenstück: `hit_byte` in server/src/sim/combat.rs
static func vehicle_damage(byte: int) -> int:
	return byte if byte <= 200 else 200 + (byte - 200) * 10


static func _pos(b: StreamPeerBuffer) -> Vector3:
	var x := b.get_16()
	var y := b.get_16()
	var z := b.get_16()
	return Vector3(x, y, z) / 50.0


static func _angle(b: StreamPeerBuffer) -> float:
	return float(b.get_u16()) / 65536.0 * TAU


static func _tilt(b: StreamPeerBuffer) -> float:
	return float(b.get_8()) / 127.0 * (PI / 2.0)


static func _str(b: StreamPeerBuffer) -> String:
	var n := b.get_u8()
	if n == 0 or _left(b) < n:
		return ""
	var chunk: Array = b.get_data(n)
	var bytes: PackedByteArray = chunk[1]
	return bytes.get_string_from_utf8()


static func parse(data: PackedByteArray) -> Dictionary:
	if data.size() < 4:
		return {}
	var b := StreamPeerBuffer.new()
	b.data_array = data
	if b.get_u16() != MAGIC:
		return {}
	var version := b.get_u8()
	var kind := b.get_u8()
	# Eine Ablehnung wegen falscher Version trägt die Version des Servers.
	if version != VERSION and kind != REJECT:
		return {}
	match kind:
		WELCOME:
			if _left(b) < 15 + CHALLENGE_BYTES:
				return {}
			return {"kind": kind, "nonce": b.get_u32(), "session": b.get_u32(), "level_hash": b.get_u32(), "tick_rate": b.get_u8(), "how": b.get_u8(), "admin_available": b.get_u8() != 0, "challenge": b.get_data(CHALLENGE_BYTES)[1]}
		LOBBY:
			if _left(b) < 9:
				return {}
			var hash_value := b.get_u32()
			var how := b.get_u8()
			return {"kind": kind, "level_hash": hash_value, "reversed": (how & 1) != 0, "night": (how & 2) != 0, "weather": (how >> 2) & 3,
				"teams": [{"humans": b.get_u8(), "bots": b.get_u8()}, {"humans": b.get_u8(), "bots": b.get_u8()}]}
		CHALLENGE:
			if _left(b) < 4 + CHALLENGE_BYTES:
				return {}
			return {"kind": kind, "nonce": b.get_u32(), "challenge": b.get_data(CHALLENGE_BYTES)[1]}
		PRIVACY:
			if _left(b) < 8:
				return {}
			var ask_nonce := b.get_u32()
			var total := b.get_u16()
			var index := b.get_u16()
			# Jedes Stück hat genau die Länge, die aus der Gesamtgröße folgt.
			if total > MAX_PRIVACY or _left(b) != clampi(total - index * PRIVACY_CHUNK, 0, PRIVACY_CHUNK):
				return {}
			return {"kind": kind, "nonce": ask_nonce, "total": total, "index": index, "chunk": data.slice(12)}
		REJECT:
			if _left(b) < 5:
				return {}
			return {"kind": kind, "nonce": b.get_u32(), "reason": b.get_u8()}
		REPORT_ACK:
			if _left(b) < 9:
				return {}
			return {"kind": kind, "id": b.get_u32(), "chunks": b.get_u32(), "state": b.get_u8()}
		ADMIN_STATE:
			if _left(b) < 13:
				return {}
			return {"kind": kind, "ack": b.get_u32(), "result": b.get_u8(), "admin": b.get_u8() != 0, "difficulty": b.get_u8(), "bans": b.get_u8(),
				"players": b.get_u8(), "bots": b.get_u8() != 0, "team_one": b.get_u8(),
				"rules": [b.get_u8(), b.get_u8()]}
		SERVER_INFO:
			if data.size() < 15 or data.size() > DISCOVER_BYTES:
				return {}
			var nonce := b.get_u32()
			var players := b.get_u8()
			var capacity := b.get_u8()
			var bots := b.get_u8() != 0
			var team_one := b.get_u8()
			var mode := b.get_u8()
			var length := b.get_u8()
			if length != _left(b) or capacity < players or capacity < 1 or capacity > 64 or team_one > capacity or mode > 7 or (mode & 3) >= LevelData.MODE_TITLES.size():
				return {}
			var map: String = b.get_data(length)[1].get_string_from_ascii()
			if not map.is_valid_identifier():
				return {}
			return {"kind": kind, "nonce": nonce, "players": players, "capacity": capacity, "bots": bots, "team_one": team_one, "mode": mode & 3, "password": (mode & 4) != 0, "map": map}
		ROSTER:
			return _parse_roster(b)
		SNAPSHOT:
			return _parse_snapshot(b)
	return {}


static func _parse_roster(b: StreamPeerBuffer) -> Dictionary:
	var players := {}
	if _left(b) < 3:
		return {}
	var part := b.get_u8()
	var parts := b.get_u8()
	for i in b.get_u8():
		if _left(b) < 19:
			return {}
		var id := b.get_u8()
		var cls := b.get_u8()
		var kills := b.get_u16()
		var deaths := b.get_u16()
		var assists := b.get_u16()
		var vehicles := b.get_u16()
		var support := b.get_u16()
		var captures := b.get_u16()
		var points := b.get_u16()
		var kit := b.get_u16()
		players[id] = {"cls": cls & 0x7F, "team": cls >> 7, "kills": kills, "deaths": deaths, "assists": assists, "vehicles": vehicles,
			"support": support, "captures": captures, "points": points, "kit": kit, "name": _str(b)}
	return {"kind": ROSTER, "part": part, "parts": parts, "players": players}


static func _parse_snapshot(b: StreamPeerBuffer) -> Dictionary:
	# Kopf (34 + Fortschritt) + Eigenzustand (44) + fünf Zähler + Gerätemaske (8); Fahrzeuge und Geräte sind
	# unvollständig, _complete_snapshot in game.gd ergänzt sie.
	if _left(b) < 91 + MAX_OBJECTIVES:
		return {}
	var s := {"kind": SNAPSHOT}
	s.tick = b.get_u32()
	s.round = b.get_u16()
	s.phase = b.get_u8()
	s.section = b.get_u8()
	s.restart_in = b.get_u8()
	s.time_left = b.get_u16()
	s.tickets = b.get_u16()  # UNLIMITED = ohne Grenze
	s.bot_tickets = b.get_u16()
	s.progress = []
	for i in MAX_OBJECTIVES:
		s.progress.append(b.get_u8() / 255.0)
	s.contested = b.get_u8()  # Bitmaske
	var goals := b.get_u8()
	s.done = goals & 0x3F  # eigene Ziele; der Server schickt alles aus Sicht des Empfängers
	s.reversed = (goals & 0x40) != 0
	s.overtime = (goals & 0x80) != 0
	s.theirs = b.get_u8()  # Ziele der Gegner, Bit 7: Nacht
	s.night = (s.theirs & 0x80) != 0
	s.theirs &= 0x3F
	s.level_hash = b.get_u32()
	var next := b.get_u8()
	s.next_map = (next >> 1) & 0x3F
	s.next_night = (next & 0x80) != 0
	s.next_reversed = (next & 1) != 0
	var sky := b.get_u8()
	s.weather = sky & 3
	s.next_weather = (sky >> 2) & 3
	s.tree_window = b.get_u16()
	s.tree_mask = b.get_u32()
	s.tree_mask |= b.get_u32() << 32

	s.id = b.get_u8()  # eigene Nummer und eigenes Team, 0 = Team 1
	s.team = b.get_u8() & 1
	var me := {}
	me.ack = b.get_u32()
	var x := b.get_float()
	var y := b.get_float()
	var z := b.get_float()
	me.pos = Vector3(x, y, z)
	me.hp = b.get_u8()
	me.ammo = b.get_u8()
	me.reload = b.get_u8() / 10.0
	me.ability = b.get_u8() / 10.0
	me.respawn = b.get_u8() / 10.0
	var flags := b.get_u8()
	me.alive = (flags & 1) != 0
	me.in_vehicle = (flags & 2) != 0
	me.crouching = (flags & 4) != 0
	me.chute = (flags & 8) != 0
	me.prone = (flags & 16) != 0
	me.canopy = (flags & 32) != 0
	me.vehicle = b.get_u8()
	me.seat = b.get_u8()
	me.cls = b.get_u8()
	me.cooldown = b.get_u8() / 10.0
	me.vy = b.get_float()
	me.slot = b.get_u8()
	me.flares = int(me.slot) >> 4
	me.slot = int(me.slot) & 7
	me.charges = [0, 0, 0]
	me.recharge = [0, 0, 0]
	for i in 3:
		me.charges[i] = b.get_u8()
		me.recharge[i] = b.get_u8()
	me.down = b.get_u8() / 10.0
	me.bombs = b.get_u8()  # im Panzer und an der MG-Stellung die Hitze des MGs, siehe Game.mg_heat
	me.outside = b.get_u8() / 10.0
	me.reserve = b.get_u8()  # Ersatzmunition der Waffe in der Hand, 255 = unbegrenzt
	me.gun = b.get_u8()  # Klasse der Hauptwaffe in der Hand; nach dem Aufheben nicht mehr die eigene
	me.kit = b.get_u16()  # Anbauteile daran, siehe kit.gd
	var work := b.get_u8()  # laufende Tätigkeit, siehe WORK_* in game.gd
	me.work = work >> 5
	me.work_left = (work & 31) / 10.0
	s.me = me

	# Marken, die einen angehen, siehe pings.gd
	s.pings = []
	var n := b.get_u8()
	if _left(b) < n * PING_BYTES + 1:
		return {}
	for i in n:
		s.pings.append({"id": b.get_u8(), "kind": b.get_u8(), "owner": b.get_u8(), "left": b.get_u8(), "pos": _pos(b)})
	var entities := {}
	n = b.get_u8()
	for i in n:
		if _left(b) < SEATED_BYTES:
			return {}
		var id := b.get_u8()
		var f := b.get_u8()
		var hp := b.get_u8()
		var mine := (hp & 128) != 0  # drittes Stück Ausrüstung in der Hand, Slot 4
		hp &= 127
		var pos := Vector3.ZERO
		var vehicle := -1
		var seat := 0
		if (f & 64) != 0:
			vehicle = b.get_u8()
			seat = b.get_u8()
		elif _left(b) < ENTITY_BYTES - 3:
			return {}
		else:
			pos = _pos(b)
		var yaw := _angle(b)
		var pitch := _tilt(b)
		var extra := b.get_u8()
		entities[id] = {
			"alive": (f & 1) != 0, "foe": (f & 2) != 0, "cls": (f >> 2) & 3, "firing": (f & 16) != 0,
			"alert": (f & 32) != 0, "seated": vehicle >= 0, "vehicle": vehicle, "seat": seat, "rocket": (f & 128) != 0,
			"hp": hp, "pos": pos, "yaw": yaw, "pitch": pitch, "crouching": (extra & 1) != 0,
			"slot": 4 if mine else (extra >> 1) & 3, "spotted": (extra & 8) != 0, "down": (extra & 16) != 0, "chute": (extra & 32) != 0, "prone": (extra & 96) == 64, "canopy": (extra & 96) == 96, "lamp": (extra & 128) != 0,
			"bot": id >= FIRST_BOT_ID,
		}
	s.entities = entities

	var vehicles := {}
	if _left(b) < 1:
		return {}
	n = b.get_u8()
	if _left(b) < n * VEHICLE_BYTES + 9:
		return {}
	for i in n:
		var id := b.get_u8()
		var vkind := b.get_u8()
		var state := b.get_u8()
		var alive := (state & 1) != 0
		var wreck := (state & 2) != 0  # Ausgebrannter Panzer: liegt noch, steht im Weg
		var hp := b.get_u8()
		var pos := _pos(b)
		var yaw := _angle(b)
		var pitch := 0.0
		var pitch2 := 0.0
		if vkind == CRUISER:  # zwei Rohrerhöhungen zu je 4 Bit (snapshot.rs)
			var both := b.get_u8()
			pitch = CRUISER_PITCH.x + (both >> 4) / 15.0 * (CRUISER_PITCH.y - CRUISER_PITCH.x)
			pitch2 = CRUISER_PITCH.x + (both & 15) / 15.0 * (CRUISER_PITCH.y - CRUISER_PITCH.x)
		else:
			pitch = _tilt(b)
		var roll := _tilt(b)
		var turret := _angle(b)
		vehicles[id] = {"type": vkind, "alive": alive, "wreck": wreck, "hp": hp, "pos": pos, "yaw": yaw, "pitch": pitch, "pitch2": pitch2, "roll": roll, "turret": turret, "driver": 0, "crew": 0, "tick": s.tick}
	s.vehicles = vehicles

	# Bitmaske der belegten Geräteplätze
	s.slots = b.get_64()
	var devices := {}
	n = b.get_u8()
	if _left(b) < n * DEVICE_BYTES + 1:
		return {}
	for i in n:
		var id := b.get_u8()
		var dkind := b.get_u8()
		devices[id] = {"type": dkind & 0x7F, "foe": (dkind & 0x80) != 0, "pos": _pos(b), "tick": s.tick}
	s.devices = devices

	var events: Array = []
	n = b.get_u8()
	if _left(b) < n * EVENT_BYTES:
		return {}
	for i in n:
		var eid := b.get_u16()
		var ekind := b.get_u8()
		var a := b.get_u8()
		var bb := b.get_u8()
		var value := b.get_u8()
		var from := _pos(b)
		var to := _pos(b)
		# Nur Treffer an Figuren kennzeichnen den Kopf in Bit 7.
		var whole := ekind == Game.EV_VEHICLE_HIT
		events.append({"id": eid, "type": ekind, "a": a, "b": bb, "value": vehicle_damage(value) if whole else value & 0x7F, "head": not whole and (value & 0x80) != 0, "from": from, "to": to})
	s.events = events
	return s
