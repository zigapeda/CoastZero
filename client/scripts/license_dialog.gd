extends AcceptDialog

var _documents := {
	"Übersicht und Artwork": "res://licenses/NOTICE.txt",
	"Godot Engine · MIT": "res://licenses/Godot-LICENSE.txt",
	"Godot · Drittanbieter": "res://licenses/Godot-COPYRIGHT.txt",
}
var _text := RichTextLabel.new()


func _ready() -> void:
	title = "Lizenzen"
	ok_button_text = "Schließen"
	var layout := VBoxContainer.new()
	add_child(layout)
	var selector := OptionButton.new()
	layout.add_child(selector)
	_text.selection_enabled = true
	_text.threaded = true
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(_text)

	var rust_notice := "res://host_bins/%s-rust-std-COPYRIGHT.html" % OS.get_name().to_lower()
	if FileAccess.file_exists(rust_notice):
		_documents["Rust-Standardbibliothek"] = rust_notice
	for name: String in _documents:
		selector.add_item(name)
	selector.item_selected.connect(_show_document)
	_show_document(0)


func _show_document(index: int) -> void:
	var path: String = _documents.values()[index]
	var document := FileAccess.get_file_as_string(path)
	if path.ends_with(".html"):
		# Das originale HTML liegt zusätzlich im Release-Archiv.
		document = document.substr(document.find("<body>") + 6)
		document = RegEx.create_from_string("<[^>]+>").sub(document, "", true).xml_unescape()
		document = RegEx.create_from_string("\\n[ \\t]*\\n(?:[ \\t]*\\n)+").sub(document, "\n\n", true)
	_text.text = document.strip_edges() if not document.is_empty() else "Lizenzdatei konnte nicht geladen werden."
	_text.scroll_to_line(0)
