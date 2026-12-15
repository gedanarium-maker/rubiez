extends CharacterBody3D
## Postać gracza: ruch kliknięciem (lewy przycisk, można przytrzymać) albo WASD,
## Shift to bieg, prawy przycisk to pchnięcie sulicą w stronę kursora, B to opatrzenie ran.

@export var walk_speed := 1.4
@export var run_speed := 3.4
@export var turn_speed := 12.0

var camera: Camera3D
var _target: Vector3
var _has_target := false
var _enemy: CharacterBody3D  # przeciwnik wskazany kliknięciem: podejdź i pchnij

func _ready() -> void:
	_target = global_position


func fighter() -> Fighter:
	return get_node("Fighter") as Fighter


func _unhandled_input(event: InputEvent) -> void:
	if fighter().dead:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		_has_target = false
		var p = _mouse_point()
		if p != null and not fighter().is_busy():
			var to: Vector3 = p - global_position
			if Vector2(to.x, to.z).length() > 0.2:
				(get_node("Model") as Node3D).rotation.y = atan2(to.x, to.z)
		fighter().try_attack()
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_B:
		_has_target = false
		fighter().start_bandage()


var _auto := "--autofight" in OS.get_cmdline_user_args()


func _physics_process(delta: float) -> void:
	var model := get_node("Model") as Node3D
	var f := fighter()
	RenderingServer.global_shader_parameter_set("player_pos", global_position)
	# test automatyczny: gracz pcha najbliższego wroga w zasięgu
	if _auto and not f.dead and not f.is_busy():
		for o in get_tree().get_nodes_in_group("fighters"):
			var of := o as Fighter
			if of != f and not of.dead:
				var to := of.body().global_position - global_position
				to.y = 0
				if to.length() < Fighter.REACH - 0.2:
					model.rotation.y = atan2(to.x, to.z)
					f.try_attack()
					break
	if f.dead:
		velocity = Vector3.ZERO
		return
	var attacking: bool = model.get("_attacking") or f.bandaging > 0.0
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not attacking:
		_aim_at_mouse()

	var dir := _keyboard_direction()
	if _enemy and is_instance_valid(_enemy) and not (_enemy.get_node("Fighter") as Fighter).dead and _has_target:
		_target = _enemy.global_position
		var to := _target - global_position
		to.y = 0.0
		if to.length() < Fighter.REACH - 0.3:
			_has_target = false
			_enemy = null
			if not f.is_busy():
				model.rotation.y = atan2(to.x, to.z)
				f.try_attack()
	if dir != Vector3.ZERO:
		_has_target = false
		_enemy = null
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
	var run := (Input.is_key_pressed(KEY_SHIFT) or far) and f.can_run()
	var speed := (run_speed if run else walk_speed) * f.speed_factor()
	f.running = run and dir != Vector3.ZERO
	velocity = dir * speed
	velocity.y = fall
	move_and_slide()
	model.call("set_motion", Vector2(velocity.x, velocity.z).length())

	if dir != Vector3.ZERO:
		var wanted := atan2(dir.x, dir.z)
		model.rotation.y = lerp_angle(model.rotation.y, wanted, clamp(delta * turn_speed, 0.0, 1.0))


func _aim_at_mouse() -> void:
	var hit := _mouse_hit()
	if hit.is_empty():
		return
	# kliknięcie w przeciwnika: podejdź na długość drzewca i pchnij
	var col = hit.collider
	if col is CharacterBody3D and col.has_node("Fighter") and not (col.get_node("Fighter") as Fighter).dead:
		var to: Vector3 = col.global_position - global_position
		to.y = 0.0
		if to.length() < Fighter.REACH - 0.3:
			_has_target = false
			if not fighter().is_busy():
				(get_node("Model") as Node3D).rotation.y = atan2(to.x, to.z)
				fighter().try_attack()
			return
		_enemy = col
	else:
		_enemy = null
	_target = hit.position
	_has_target = true


func _mouse_point():
	var hit := _mouse_hit()
	return null if hit.is_empty() else hit.position


func _mouse_hit() -> Dictionary:
	if camera == null:
		return {}
	var mouse := get_viewport().get_mouse_position()
	var from := camera.project_ray_origin(mouse)
	var normal := camera.project_ray_normal(mouse)
	var query := PhysicsRayQueryParameters3D.create(from, from + normal * 500.0)
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)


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
