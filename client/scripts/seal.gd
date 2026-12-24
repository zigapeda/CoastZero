extends RefCounted
## Zutrittssiegel, Gegenstück zu server/src/auth.rs: Statt des Passworts behält der Client nur einen daraus
## abgeleiteten Schlüssel, der allein für diesen Zweck und mit dieser Kennung gilt. Das Passwort steht nicht
## darin, aber wer das Siegel hat, kommt damit auf den Server.

const Seal := preload("res://scripts/seal.gd")
const JOIN := "coastzero join"
const ADMIN := "coastzero admin"
const SALT := "coastzero password"
const ROUNDS := 600000
const ID_BYTES := 16
const KEY_BYTES := 32

## Gemerkte Siegel; Tests nehmen eine eigene Datei.
static var path := "user://siegel.cfg"

var purpose := ""
var id := PackedByteArray()
## Nach der ersten erfolgreichen Anmeldung auf diesem Gerät ablegen
var remember := false
## Kommt aus der Datei oder liegt schon darin
var stored := false
var _key := PackedByteArray()
var _task := -1
var _result: Array = []


## Rechnet im Hintergrund, `key` bleibt so lange leer.
static func create(password: String, for_purpose: String, keep := false) -> Seal:
	var seal := Seal.new()
	seal.purpose = for_purpose
	seal.id = Crypto.new().generate_random_bytes(ID_BYTES)
	seal.remember = keep
	seal._task = WorkerThreadPool.add_task(_derive.bind(password.to_utf8_buffer(), for_purpose, seal.id, seal._result))
	return seal


func key() -> PackedByteArray:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		_finish()
	return _key


func _finish() -> void:
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	_key = _result[0]


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)


static func hmac(with_key: PackedByteArray, message: PackedByteArray) -> PackedByteArray:
	return Crypto.new().hmac_digest(HashingContext.HASH_SHA256, with_key, message)


## PBKDF2-HMAC-SHA256, erster Block.
static func pbkdf2(password: PackedByteArray, salt: PackedByteArray, rounds: int) -> PackedByteArray:
	var crypto := Crypto.new()
	var block := salt.duplicate()
	block.append_array([0, 0, 0, 1])
	var u := crypto.hmac_digest(HashingContext.HASH_SHA256, password, block)
	var out := u.duplicate()
	# Einzelne Zahlen statt einer Schleife über Bytes, sonst dauert es ein Vielfaches.
	var a := u.decode_u64(0)
	var b := u.decode_u64(8)
	var c := u.decode_u64(16)
	var d := u.decode_u64(24)
	for i in rounds - 1:
		u = crypto.hmac_digest(HashingContext.HASH_SHA256, password, u)
		a ^= u.decode_u64(0)
		b ^= u.decode_u64(8)
		c ^= u.decode_u64(16)
		d ^= u.decode_u64(24)
	out.encode_u64(0, a)
	out.encode_u64(8, b)
	out.encode_u64(16, c)
	out.encode_u64(24, d)
	return out


static func _derive(password: PackedByteArray, for_purpose: String, for_id: PackedByteArray, result: Array) -> void:
	var message := for_purpose.to_ascii_buffer()
	message.append_array(for_id)
	result.append(hmac(pbkdf2(password, SALT.to_ascii_buffer(), ROUNDS), message))


# ---------------------------------------------------------------- Gemerkte Siegel

static func _config() -> ConfigFile:
	var config := ConfigFile.new()
	config.load(path)
	return config


static func recall(address: String, for_purpose: String) -> Seal:
	var parts := str(_config().get_value(for_purpose, address, "")).split(" ")
	if parts.size() != 2 or parts[0].length() != ID_BYTES * 2 or parts[1].length() != KEY_BYTES * 2 \
			or not parts[0].is_valid_hex_number() or not parts[1].is_valid_hex_number():
		return null
	var seal := Seal.new()
	seal.purpose = for_purpose
	seal.id = parts[0].hex_decode()
	seal._key = parts[1].hex_decode()
	seal.stored = true
	return seal


## Nach erfolgreicher Anmeldung: legt das Siegel ab oder vergisst ein älteres, je nach Wunsch.
func settle(address: String) -> void:
	if address.is_empty() or stored:
		return
	var config := _config()
	if remember:
		config.set_value(purpose, address, id.hex_encode() + " " + key().hex_encode())
	elif config.has_section_key(purpose, address):
		config.erase_section_key(purpose, address)
	else:
		return
	stored = _save(config) and remember


static func _save(config: ConfigFile) -> bool:
	# Erst die Rechte, dann der Inhalt.
	if not FileAccess.file_exists(path):
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file != null:
			file.close()
	if OS.get_name() != "Windows" and FileAccess.set_unix_permissions(path, FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER) != OK \
			or config.save(path) != OK:
		push_warning("Passwort konnte nicht gemerkt werden: " + path)
		return false
	return true


static func any_stored() -> bool:
	return FileAccess.file_exists(path)


static func forget_all() -> void:
	if any_stored():
		DirAccess.remove_absolute(path)
