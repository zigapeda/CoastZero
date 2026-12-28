extends RefCounted
## Schreibt laufend mit, was der Client bekommt und tut: die Snapshots des Servers im Original, dazu je
## 30-Hz-Schritt das eigene Kommando und die Kamera. Daraus entsteht der Anhang eines Fehlerberichts (replay.gd liest ihn).
## Spielernamen, Sitzung und Nachweise stehen nicht darin; Snapshots nennen Spieler nur mit Nummer.

const PACKET := 1
const STEP := 2
const BLOCK_MS := 1000
## Davon bleibt höchstens so viel im Speicher: roh gut 7 MB bei vollem Gefecht.
const KEEP_MS := 300_000
## Ein kurzes Leben bringt seine Vorgeschichte mit.
const MIN_MS := 60_000

class Block:
	var at := 0
	var data := PackedByteArray()

var _blocks: Array[Block] = []
var _life := 0


func packet(data: PackedByteArray) -> void:
	_add(PACKET, data)


## `cmd` wie in Net.put_command; `body` ist die vorhergesagte eigene Position.
func step(cmd: Dictionary, camera: Camera3D, body: Vector3, inside: bool, overview: bool) -> void:
	var b := StreamPeerBuffer.new()
	Net.put_command(b, cmd)
	for v: Vector3 in [camera.position, camera.rotation, body]:
		b.put_float(v.x)
		b.put_float(v.y)
		b.put_float(v.z)
	b.put_float(camera.fov)
	b.put_u8(int(inside) | int(overview) << 1)
	_add(STEP, b.data_array)


## Hier beginnt ein neues Leben.
func mark_life() -> void:
	_life = Time.get_ticks_msec()


## Dieses Leben, mindestens MIN_MS und höchstens KEEP_MS.
func cut() -> PackedByteArray:
	var from := mini(_life, Time.get_ticks_msec() - MIN_MS)
	var out := PackedByteArray()
	for block in _blocks:
		if block.at + BLOCK_MS > from:
			out.append_array(block.data)
	return out


func _add(kind: int, data: PackedByteArray) -> void:
	var now := Time.get_ticks_msec()
	if _blocks.is_empty() or now - _blocks[-1].at >= BLOCK_MS:
		var block := Block.new()
		block.at = now
		_blocks.append(block)
		while now - _blocks[0].at > KEEP_MS:
			_blocks.pop_front()
	# Zeit in ms u32, Art u8, Länge u16, Daten
	var head := PackedByteArray([0, 0, 0, 0, kind, 0, 0])
	head.encode_u32(0, now)
	head.encode_u16(5, data.size())
	_blocks[-1].data.append_array(head)
	_blocks[-1].data.append_array(data)
