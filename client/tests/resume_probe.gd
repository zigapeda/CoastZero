extends "res://tests/gear_probe.gd"
## Kappt die Leitung zum Server und prüft, dass der Client in dieselbe Runde zurückkehrt.
## Aufruf: ... -- --connect=IP:PORT --class=medic --input-test=resume [--shots=ORDNER]


## Tote Leitung: nichts geht hinaus, nichts kommt an.
class DeadLine:
	extends Net

	func open(_host: String, _port: int) -> bool:
		return true

	func receive() -> Array:
		return []

	func send_input(_session: int, _cmds: Array) -> void:
		pass

	func send_resume(_nonce: int, _session: int) -> void:
		pass


func _cut(secs: float) -> void:
	var line := game.net
	game.net = DeadLine.new()
	await _wait(secs)
	line.close()  # wie nach einem Netzwechsel: Der alte Port ist weg.
	game.net = line


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.substr(8)
	await _wait(2.0)
	_check(game.connected and game.alive(), "verbunden und im Einsatz")
	var before := [game.my_id, game.session, game.latest.round, game.me.cls]
	var at: Vector3 = game.me.pos
	await _cut(3.6)
	_check(game.interrupted(), "kurzer Abbruch wird angezeigt")
	await _wait(1.5)
	_check(not game.interrupted() and game.alive(), "kurzer Abbruch: weiter in derselben Sitzung")
	await _cut(7.0)
	_check(game.interrupted() and game.resume_left() < 60, "langer Abbruch zeigt die Frist")
	await _shot("abbruch")
	await _wait(2.5)
	_check(not game.interrupted() and game.alive(), "langer Abbruch: der Server gibt den Platz zurück")
	_check([game.my_id, game.session, game.latest.round, game.me.cls] == before, "gleiche Nummer, Sitzung, Runde und Klasse")
	_check(at.distance_to(game.me.pos) < 1.0, "steht noch dort")
	var from: Vector3 = game.me.pos
	_key(KEY_S, true)
	await _wait(1.0)
	_key(KEY_S, false)
	_check(from.distance_to(game.me.pos) > 1.0, "Eingaben kommen wieder an")
	_finish()
