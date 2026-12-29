extends Node3D
## Lichter der Nacht: Taschenlampen aller Figuren und die Leuchtraketen am Himmel.

## Das eigene Licht wirft Schatten, dazu leuchten die nächsten fremden; alle anderen sieht man nur als hellen Punkt.
const OTHERS := 2
const SHOWN := 24
const BEAM := 48.0
const FLARE := 12
## Wie FLARE_LIT, FLARE_SECS und FLARE_RADIUS in server/src/sim/night.rs
const FLARE_LIT := 1.0
const FLARE_SECS := 26.0
const FLARE_RADIUS := 40.0
const FLARES := 3

var _own: SpotLight3D
var _beams: Array[SpotLight3D] = []
var _bulbs: Array[MeshInstance3D] = []
var _flares: Array[OmniLight3D] = []


func _init() -> void:
	_own = _beam(true)
	for i in OTHERS:
		_beams.append(_beam(false))
	for i in SHOWN:
		var bulb := Models.box(self, Vector3(0.09, 0.09, 0.05), Vector3.ZERO, "lamplight", true)
		bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_bulbs.append(bulb)
	for i in FLARES:
		var light := OmniLight3D.new()
		light.light_color = Color("ffd2a0")
		light.omni_range = FLARE_RADIUS * 1.7
		light.omni_attenuation = 0.7
		add_child(light)
		_flares.append(light)
	dark()


func _beam(shadow: bool) -> SpotLight3D:
	var light := SpotLight3D.new()
	light.light_color = Color("fff0d2")
	light.light_energy = 10.0
	light.spot_range = BEAM
	light.spot_angle = 24.0
	light.spot_angle_attenuation = 0.7
	light.spot_attenuation = 0.8
	light.shadow_enabled = shadow
	add_child(light)
	return light


## Alles aus, etwa am Tag oder auf der Karte.
func dark() -> void:
	for light: Node3D in [_own] + _beams + _bulbs + _flares:
		light.visible = false


## Lampe an der Waffe statt in der Hand: leuchtet weiter und breiter.
func mounted(on: bool) -> void:
	_own.spot_range = BEAM * (1.5 if on else 1.0)
	_own.spot_angle = 32.0 if on else 24.0
	_own.light_energy = 14.0 if on else 10.0


## `own`: Lage der eigenen Lampe oder null. `others`: Lagen der fremden Lampen, `flares`: [Ort, Alter].
func show_lights(eye: Vector3, own: Variant, others: Array[Transform3D], flares: Array) -> void:
	_own.visible = own != null
	if own != null:
		_own.global_transform = own
	others.sort_custom(func(a: Transform3D, b: Transform3D) -> bool: return a.origin.distance_squared_to(eye) < b.origin.distance_squared_to(eye))
	for i in SHOWN:
		_bulbs[i].visible = i < others.size()
		if i < others.size():
			_bulbs[i].global_transform = others[i]
	for i in OTHERS:
		_beams[i].visible = i < others.size()
		if i < others.size():
			_beams[i].global_transform = others[i]
	flares = flares.filter(func(f: Array) -> bool: return f[1] > FLARE_LIT * 0.6)  # ungezündete belegen keinen Platz
	flares.sort_custom(func(a: Array, b: Array) -> bool: return a[0].distance_squared_to(eye) < b[0].distance_squared_to(eye))
	for i in FLARES:
		_flares[i].visible = i < flares.size()
		if _flares[i].visible:
			var age: float = flares[i][1]
			_flares[i].global_position = flares[i][0]
			var glow := clampf((age - FLARE_LIT * 0.6) / 0.6, 0.0, 1.0) * clampf((FLARE_SECS - age) / 3.0, 0.1, 1.0)
			_flares[i].light_energy = 26.0 * glow * (1.0 + 0.07 * sin(age * 23.0) + 0.05 * sin(age * 37.0))
