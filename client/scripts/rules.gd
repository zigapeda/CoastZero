extends VBoxContainer
## Regler für Nachschub und Rundenzeit; gelten für den ganzen Server, egal welche Map läuft.

signal changed

## Name, Standard wie im Server, Höchstwert, Beschriftung davor und dahinter, Erklärung.
const FIELDS := [
	["supply", 5, 50, "", "je Kopf", "Nachschub der Angreifer: so oft kommt jeder im Schnitt zurück, Menschen und Bots gemeinsam.\nGerechnet wird mit der Größe ihres Teams, mindestens mit 6. Jeder eroberte Abschnitt bringt mehr.\nVerteidiger und beide Teams im Gefecht haben unbegrenzt Nachschub."],
	["attack", 10, 240, "Angriff:", "min", "So lange hat Team 1 beim Angreifen, um alle Ziele zu nehmen; +40 % je Abschnitt"],
	["defend", 8, 240, "Vert.:", "min", "So lange muss Team 1 beim Verteidigen standhalten; +40 % je Abschnitt, den die Gegner nehmen"],
	["battle", 15, 240, "Gefecht:", "min", "Danach gewinnt, wer mehr Ziele hält"],
]

var _boxes := {}


func _init(saved := {}) -> void:
	for row: Array in [["Nachschub", FIELDS.slice(0, 1)], ["Zeit", FIELDS.slice(1)]]:
		var line := HBoxContainer.new()
		add_child(line)
		var label := Label.new()
		label.text = row[0]
		label.custom_minimum_size.x = 84
		line.add_child(label)
		for field: Array in row[1]:
			var box := SpinBox.new()
			box.min_value = 0 if field[0] == "supply" else 1
			box.max_value = field[2]
			box.prefix = field[3]
			box.suffix = field[4]
			box.tooltip_text = field[5]
			box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			box.value = saved.get(field[0], field[1])
			box.value_changed.connect(func(_value: float) -> void: changed.emit())
			line.add_child(box)
			_boxes[field[0]] = box


func values() -> Dictionary:
	var out := {}
	for field: Array in FIELDS:
		out[field[0]] = int(_boxes[field[0]].value)
	return out


## Übernimmt einen Stand in der Reihenfolge von `FIELDS`, ohne ihn als Änderung zu melden.
func take(numbers: Array) -> void:
	for i in FIELDS.size():
		_boxes[FIELDS[i][0]].set_value_no_signal(numbers[i])


## Tippt gerade jemand eine Zahl ein?
func editing() -> bool:
	return _boxes.values().any(func(box: SpinBox) -> bool: return box.get_line_edit().has_focus())
