extends OmniLight3D
## Migotanie ognia: energia światła lekko faluje.

var _base := 0.0
var _t := 0.0


func _ready() -> void:
	_base = light_energy


func _process(delta: float) -> void:
	_t += delta
	light_energy = _base * (0.85 + 0.1 * sin(_t * 11.0) + 0.05 * sin(_t * 23.0 + 1.3))
