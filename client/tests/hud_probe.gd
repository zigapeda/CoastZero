extends "res://tests/gear_probe.gd"
## Zeichnet die Anzeige in nachgestellten Lagen (Kampf um Ziele, volles Team, Abschüsse, Fahrzeug) und prüft ihre Werte.
## Aufruf: ... -- --connect=IP:PORT --class=medic --input-test=hud [--shots=ORDNER]   (Server mit --map flusstal)

const NAMES := ["Anna", "Ben", "Chris", "Dora", "Emil", "Frieda", "Gustav der Große", "Hanna", "Ida"]

var _staged := false
var _rivals := false


func _process(_delta: float) -> void:
	if not _staged or game.latest.is_empty():
		return
	var s := game.latest
	s.done = 0b00011
	s.theirs = 0b01000
	s.contested = 0b00010
	s.progress = [1.0, 0.72, 0.4, 0.0, 0.5]
	for i in NAMES.size():
		var id := 10 + i
		game.roster[id] = {"name": NAMES[i], "cls": i % 4, "team": 1 - game.team if _rivals and i % 2 == 1 else game.team, "kills": 9 - i, "deaths": i,
			"assists": i % 3, "vehicles": i / 3, "support": i * 2, "captures": i % 4, "points": 400 + i * 150}
		s.entities[id] = s.entities[game.my_id].duplicate()
		s.entities[id].merge({"hp": 100 - i * 13, "alive": i != 7, "down": i == 7, "pos": s.entities[game.my_id].pos + Vector3(4 + i * 5, 0, -14)}, true)


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.substr(8)
	await _wait(2.0)
	var hud: Hud = game.hud
	_check(game.connected and hud._focus_goal() == -1, "Am Anfang steht man in keinem Ziel")
	_check(hud._order_goal() >= 0, "Der Auftrag nennt ein Ziel")
	game.pitch = -0.02
	_staged = true
	await _wait(0.2)
	_check(hud._focus_goal() == 1, "Oben steht das angegriffene Ziel")
	_check(hud._order_goal() == 1, "Der Auftrag ist, es zu verteidigen")
	game.notices.clear()
	_process(0.0)
	game._hear_calls()
	game._hear_calls()
	_check(game.notices.size() == 1 and "Hanna" in game.notices[0].text, "Der Sanitäter hört den Ruf der Gefallenen genau einmal")
	game.me.cls = 0
	game._called.clear()
	game._hear_calls()
	_check(game.notices.size() == 1, "Andere Klassen hören ihn nicht")
	game.me.cls = 2
	game.notices.clear()
	game.feed.clear()
	game._report(10, "sniper", 40)
	game._report(41, "tank", 11)
	game._report(game.my_id, "cross", 12)
	game._report(game.my_id, "smg", 45)
	game.feed.append({"text": "Fehlerbericht gesendet", "at": Time.get_ticks_msec()})
	_check(game.feed.size() == 5, "Fünf Zeilen in der Abschussliste")
	game._notice("skull", "Garde 14 ausgeschaltet")
	game._notice("cross", "Chris wiederbelebt")
	await _wait(0.2)
	await _shot("hud_kampf")
	await _wait(2.8)
	_check(game.notices.is_empty(), "Erfolge verschwinden wieder")
	for id: int in game.latest.entities:
		var e: Dictionary = game.latest.entities[id]
		for shape: String in [hud.Icons.weapon_of(e, game.latest.vehicles), hud.Icons.CLASSES[e.cls]]:
			if not hud.Icons.SHAPES.has(shape):
				_check(false, "Symbol " + shape)
	var names: Array = Game.GUN_NAMES + ["Pistole"]
	for pair: Array in Game.GADGET_NAMES:
		names.append_array(pair)
	for title: String in names:
		if hud._width(title.to_upper(), 16, true) > hud.WEAPON_BOX.x - 20.0:
			_check(false, title + " passt in den Waffenkasten")
	var map_button: Button = hud._map_button
	_check(map_button.get_theme_stylebox("disabled").content_margin_left == map_button.get_theme_stylebox("normal").content_margin_left,
		"Gesperrter Menüknopf rückt den Text nicht unter das Symbol")
	hud.toggle_menu()
	map_button.disabled = true
	await _wait(0.2)
	await _shot("hud_menue")
	hud.toggle_menu()
	_check(hud.ranking(game.mates())[0] == 10 + NAMES.size() - 1, "Die Rangliste ordnet nach Punkten, nicht nach Abschüssen")
	_key(KEY_TAB, true)
	await _wait(0.3)
	await _shot("hud_rangliste")
	_rivals = true
	await _wait(0.2)
	_check(game.rivals().size() == 4, "Gegner stehen in einer eigenen Tabelle")
	await _shot("hud_rangliste_beide")
	_key(KEY_TAB, false)
	_finish()
