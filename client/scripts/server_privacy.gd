extends ConfirmationDialog
## Datenschutzerklärung des Servers: vor dem Beitritt zur Kenntnis, im Spiel über das Esc-Menü zum Nachlesen.

## Prüfsummen der gelesenen Erklärungen, ohne Serveradresse; Tests nehmen eine eigene Datei.
static var path := "user://datenschutz.cfg"
## Bis zum Beenden, falls sich die Datei nicht schreiben lässt
static var _confirmed: Array[String] = []

var _intro := Label.new()
var _text := RichTextLabel.new()


func _init() -> void:
	title = "Datenschutzerklärung des Servers"
	ok_button_text = "Gelesen, beitreten"
	cancel_button_text = "Nicht beitreten"
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 10)
	add_child(layout)
	_intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_intro.custom_minimum_size.x = 400
	layout.add_child(_intro)
	# Der Text kommt von einem fremden Server: kein BBCode, damit er nur Text bleibt.
	_text.bbcode_enabled = false
	_text.selection_enabled = true
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(_text)


func ask(address: String, statement: String) -> void:
	_intro.text = "Das schreibt der Betreiber von %s. Dein Spielername wurde noch nicht gesendet, der Server kennt bisher nur deine IP-Adresse. Nach dem Beitritt findest du den Text im Esc-Menü." % address
	_open(statement)


func show_again(statement: String) -> void:
	_intro.text = "Das schreibt der Betreiber dieses Servers."
	ok_button_text = "Schließen"
	get_cancel_button().visible = false
	_open(statement)


func _open(statement: String) -> void:
	_text.text = statement
	_text.scroll_to_line(0)
	popup_centered_clamped(Vector2i(850, 580))


static func _read() -> Array:
	var config := ConfigFile.new()
	config.load(path)
	var sums: Variant = config.get_value("server", "gelesen", [])
	return sums if sums is Array else []


static func known(statement: String) -> bool:
	return _confirmed.has(statement.sha256_text()) or _read().has(statement.sha256_text())


static func remember(statement: String) -> void:
	if known(statement):
		return
	_confirmed.append(statement.sha256_text())
	var sums := _read()
	sums.append(statement.sha256_text())
	var config := ConfigFile.new()
	config.set_value("server", "gelesen", sums)
	if config.save(path) != OK:
		push_warning("Gelesene Datenschutzerklärung konnte nicht gemerkt werden: " + path)
