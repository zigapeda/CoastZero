extends HSlider
## Titelmusik im Hauptmenü samt Lautstärkeregler; im Spiel ist sie ausgeblendet und pausiert.
## Ohne class_name, damit auch per Update nachgeladene Pakete das Skript finden.

const FADE := 1.2
const SILENT_DB := -50.0

static var path := "user://settings.cfg"

var player := AudioStreamPlayer.new()
var _wanted := false
var _fade: Tween


func _init() -> void:
	max_value = 1.0
	step = 0.05
	tooltip_text = "Ganz links ist die Musik aus"
	var config := ConfigFile.new()
	config.load(path)
	value = clampf(float(config.get_value("audio", "music", 0.5)), 0.0, 1.0)
	var stream: AudioStreamOggVorbis = load("res://sounds/title.ogg")
	stream.loop = true
	player.stream = stream
	add_child(player)
	value_changed.connect(_on_changed)


func _on_changed(_value: float) -> void:
	_apply()
	var config := ConfigFile.new()
	config.load(path)
	config.set_value("audio", "music", value)
	config.save(path)


## Setzt an der Stelle fort, an der die Musik ausgeblendet wurde.
func play() -> void:
	_wanted = true
	_apply()


func fade_out() -> void:
	_wanted = false
	if not player.playing or player.stream_paused:
		return
	_stop_fade()
	_fade = create_tween()
	_fade.tween_property(player, "volume_db", SILENT_DB, FADE)
	_fade.tween_callback(func() -> void: player.stream_paused = true)


func _apply() -> void:
	if not _wanted:
		return
	_stop_fade()
	# Quadratisch, damit der Regler gleichmäßig wirkt.
	player.volume_db = maxf(SILENT_DB, linear_to_db(value * value))
	if value > 0.0 and not player.playing and not player.stream_paused:
		player.play()
	player.stream_paused = value == 0.0


func _stop_fade() -> void:
	if _fade != null:
		_fade.kill()
		_fade = null
