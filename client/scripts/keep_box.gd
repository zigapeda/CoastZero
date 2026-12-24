extends CheckBox
## „Auf diesem Gerät merken“ an den Passwortfeldern.


func _init(allows: String) -> void:
	text = "Auf diesem Gerät merken"
	tooltip_text = "Speichert nicht das Passwort, sondern ein Siegel dafür. Wer die Datei kopiert, kann " + allows
	# Das leere Kästchen des Standardthemas ist auf dunklem Grund nicht zu sehen.
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	image.fill_rect(Rect2i(1, 1, 14, 14), Color(0.75, 0.8, 0.82))
	image.fill_rect(Rect2i(2, 2, 12, 12), Color(0.1, 0.13, 0.15))
	add_theme_icon_override("unchecked", ImageTexture.create_from_image(image))
