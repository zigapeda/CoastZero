extends RefCounted
## Gemeinsames Aussehen von Startmenü, Esc-Menü und Dialogen, passend zur Anzeige im Spiel.
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.

const Icons := preload("res://scripts/hud_icons.gd")
const DARK := Color(0.075, 0.115, 0.155, 0.86)
const FIELD := Color(0.13, 0.19, 0.25, 0.9)
const LINE := Color(0.36, 0.47, 0.57, 0.75)
const BLUE := Color(0.13, 0.36, 0.55, 0.92)
const GLOW := Color(0.42, 0.76, 1.0)
const DIM := Color(0.68, 0.75, 0.81)
const NAV_SIZE := Vector2(268, 46)

static var _applied := false


static func box(fill: Color, line: Color, across: float, down: float) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = line
	style.set_border_width_all(1)
	style.content_margin_left = across
	style.content_margin_right = across
	style.content_margin_top = down
	style.content_margin_bottom = down
	return style


## Gilt über das Standard-Theme auch in Dialogen, im Esc-Menü und in der Serververwaltung.
static func apply() -> void:
	if _applied:
		return
	_applied = true
	var theme := ThemeDB.get_default_theme()
	for type: String in ["Button", "OptionButton"]:
		for state: Array in [["normal", FIELD, LINE], ["hover", BLUE, GLOW], ["pressed", BLUE, GLOW], ["hover_pressed", BLUE, GLOW],
				["disabled", Color(FIELD, 0.4), Color(LINE, 0.3)]]:
			theme.set_stylebox(state[0], type, box(state[1], state[2], 12, 5))
	theme.set_stylebox("normal", "LineEdit", box(Color(0.04, 0.07, 0.1, 0.85), LINE, 10, 5))
	theme.set_stylebox("read_only", "LineEdit", box(Color(0.04, 0.07, 0.1, 0.5), Color(LINE, 0.4), 10, 5))
	theme.set_stylebox("normal", "TextEdit", box(Color(0.04, 0.07, 0.1, 0.85), LINE, 10, 8))
	theme.set_stylebox("panel", "ItemList", box(Color(0.04, 0.07, 0.1, 0.7), LINE, 10, 8))
	theme.set_stylebox("panel", "PanelContainer", box(DARK, LINE, 20, 16))
	theme.set_stylebox("panel", "TabContainer", box(DARK, LINE, 20, 16))
	# Deckend, sonst mischt sich der Hinweis mit der Schrift dahinter.
	theme.set_stylebox("panel", "TooltipPanel", box(Color(0.075, 0.115, 0.155), LINE, 10, 8))
	# Das leere Kästchen des Standard-Themes ist auf dunklem Grund kaum zu sehen.
	var empty := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	empty.fill(DIM)
	empty.fill_rect(Rect2i(2, 2, 12, 12), Color(0.04, 0.07, 0.1))
	theme.set_icon("unchecked", "CheckBox", ImageTexture.create_from_image(empty))
	theme.set_constant("separation", "VBoxContainer", 8)
	theme.set_constant("separation", "HBoxContainer", 8)


static func font(weight: float) -> FontVariation:
	var narrow := FontVariation.new()
	narrow.base_font = ThemeDB.fallback_font
	narrow.variation_transform = Transform2D(Vector2(0.88, 0), Vector2(0, 1), Vector2.ZERO)
	narrow.variation_embolden = weight
	narrow.spacing_glyph = -1
	return narrow


static func heading(text: String, size := 20) -> Label:
	var label := Label.new()
	label.text = text.to_upper()
	label.add_theme_font_override("font", font(0.7))
	label.add_theme_font_size_override("font_size", size)
	return label


## Großer Knopf der linken Leiste mit Symbol; gewählt oder unter der Maus leuchten seine Ecken.
static func nav(text: String, icon: String) -> Button:
	var button := Button.new()
	button.text = text.to_upper()
	button.custom_minimum_size = NAV_SIZE
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_theme_font_override("font", font(0.7))
	button.add_theme_font_size_override("font_size", 19)
	for state: Array in [["normal", DARK, LINE], ["hover", BLUE, LINE], ["pressed", BLUE, GLOW], ["hover_pressed", BLUE, GLOW],
			["disabled", Color(DARK, 0.4), Color(LINE, 0.3)]]:
		var style := box(state[1], state[2], 14, 6)
		style.content_margin_left = 56
		button.add_theme_stylebox_override(state[0], style)
	button.draw.connect(func() -> void:
		var lit := not button.disabled and (button.button_pressed or button.is_hovered())
		var tall := minf(18.0, 26.0 * 18.0 / Icons.width(icon, 18.0))
		Icons.draw(button, icon, Vector2(29, button.size.y / 2.0), tall, Color.WHITE if lit else Color(DIM, 0.5) if button.disabled else DIM)
		if lit:
			for corner: Vector2 in [Vector2.ZERO, Vector2(1, 0), Vector2(0, 1), Vector2.ONE]:
				var at := corner * button.size + (corner * 2.0 - Vector2.ONE) * 3.0
				var inward := Vector2.ONE - corner * 2.0
				button.draw_line(at, at + Vector2(12.0 * inward.x, 0), GLOW, 2.0)
				button.draw_line(at, at + Vector2(0, 12.0 * inward.y), GLOW, 2.0))
	return button


## Logo des Spiels, `height` Pixel hoch.
static func logo(height: float) -> TextureRect:
	var picture := TextureRect.new()
	picture.texture = load("res://images/logo.png")
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	picture.custom_minimum_size.y = height
	return picture


static func margins(across: int, down: int) -> MarginContainer:
	var frame := MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right"]:
		frame.add_theme_constant_override("margin_" + side, across)
	for side: String in ["top", "bottom"]:
		frame.add_theme_constant_override("margin_" + side, down)
	return frame
