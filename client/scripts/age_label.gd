extends HBoxContainer
## Alterskennzeichnung nach § 5c Abs. 3 JMStV: im Startmenü ohne Klick sichtbar, die Gründe direkt daneben.
## Eigene Einstufung, deshalb kein USK-Zeichen. Dieselben Angaben stehen in README.md und .github/workflows/release.yml.

const MenuStyle := preload("res://scripts/menu_style.gd")
const AGE := 16
const REASONS := "Gewalt, Kriegsthematik"


func _init() -> void:
	add_theme_constant_override("separation", 12)
	var badge := PanelContainer.new()
	badge.custom_minimum_size = Vector2(58, 58)
	var style := MenuStyle.box(Color.WHITE, Color("0069b4"), 4, 0)
	style.set_border_width_all(4)
	style.set_corner_radius_all(10)
	badge.add_theme_stylebox_override("panel", style)
	var number := _line(str(AGE), 32, Color.BLACK)
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_child(number)
	add_child(badge)

	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", -2)
	lines.alignment = BoxContainer.ALIGNMENT_CENTER
	lines.add_child(_line("Ab %d Jahren" % AGE, 17))
	lines.add_child(_line(REASONS, 14))
	lines.add_child(_line("Einstufung durch Anbieter", 14))
	add_child(lines)


func _line(text: String, size: int, color := Color.WHITE) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	if color == Color.WHITE:
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		label.add_theme_constant_override("outline_size", 6)
	return label
