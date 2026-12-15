extends CharacterBody3D
## Postać gracza: ruch kliknięciem (lewy przycisk, można przytrzymać) albo WASD,
## Shift to bieg, prawy przycisk to pchnięcie sulicą.

@export var walk_speed := 1.7
@export var run_speed := 4.5
@export var turn_speed := 12.0

var camera: Camera3D
var _target: Vector3
var _has_target := false

func _ready() -> void:
	_target = global_position


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		_has_target = false
		(get_node("Model") as Node).call("attack")


func _physics_process(delta: float) -> void:
	var model := get_node("Model") as Node3D
	var attacking: bool = model.get("_attacking")
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not attacking:
		_aim_at_mouse()

	var dir := _keyboard_direction()
	if dir != Vector3.ZERO:
		_has_target = false
	elif _has_target:
		var to := _target - global_position
		to.y = 0.0
		if to.length() < 0.1:
			_has_target = false
		else:
			dir = to.normalized()

	var fall := velocity.y - 9.8 * delta if not is_on_floor() else -0.5
	if attacking:
		dir = Vector3.ZERO
	# bieg z wciśniętym Shiftem albo przy dalekim celu kliknięcia
	var far := _has_target and global_position.distance_to(_target) > 6.0
	var speed := run_speed if (Input.is_key_pressed(KEY_SHIFT) or far) else walk_speed
	velocity = dir * speed
	velocity.y = fall
	move_and_slide()
	model.call("set_motion", Vector2(velocity.x, velocity.z).length())

	if dir != Vector3.ZERO:
		var wanted := atan2(dir.x, dir.z)
		model.rotation.y = lerp_angle(model.rotation.y, wanted, clamp(delta * turn_speed, 0.0, 1.0))


func _aim_at_mouse() -> void:
	if camera == null:
		return
	var mouse := get_viewport().get_mouse_position()
	var from := camera.project_ray_origin(mouse)
	var normal := camera.project_ray_normal(mouse)
	var query := PhysicsRayQueryParameters3D.create(from, from + normal * 500.0)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit:
		_target = hit.position
		_has_target = true


func _keyboard_direction() -> Vector3:
	var v := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W): v.y -= 1
	if Input.is_physical_key_pressed(KEY_S): v.y += 1
	if Input.is_physical_key_pressed(KEY_A): v.x -= 1
	if Input.is_physical_key_pressed(KEY_D): v.x += 1
	if v == Vector2.ZERO or camera == null:
		return Vector3.ZERO
	# kierunki względem kamery, żeby "w górę" znaczyło w górę ekranu
	var basis := camera.global_transform.basis
	var forward := -basis.z
	forward.y = 0
	var right := basis.x
	right.y = 0
	return (right.normalized() * v.x - forward.normalized() * v.y).normalized()
