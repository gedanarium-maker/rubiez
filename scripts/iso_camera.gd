extends Camera3D
## Kamera izometryczna (rzut ortogonalny), która płynnie podąża za postacią.

@export var target: Node3D
@export var distance := 30.0
@export var zoom := 13.0
@export var follow_speed := 6.0

const PITCH := -35.264  # klasyczny kąt izometrii
const YAW := 45.0


func _ready() -> void:
	projection = PROJECTION_ORTHOGONAL
	size = zoom
	rotation_degrees = Vector3(PITCH, YAW, 0)
	near = 0.1
	far = 200.0
	current = true
	if target:
		global_position = _wanted_position()


func _wanted_position() -> Vector3:
	return target.global_position + global_transform.basis.z * distance


func _process(delta: float) -> void:
	if target:
		global_position = global_position.lerp(_wanted_position(), clamp(delta * follow_speed, 0.0, 1.0))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			size = max(7.0, size - 1.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			size = min(24.0, size + 1.0)
