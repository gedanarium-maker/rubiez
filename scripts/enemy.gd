extends CharacterBody3D
## Najemnik zakonu: pilnuje miejsca, ściga gracza, trzyma dystans drzewca i pcha.
## Walczy za żołd, nie za sprawę: morale spada z każdą raną i utratą krwi,
## a gdy pęknie, najemnik ucieka. Ranny i krwawiący może paść w ucieczce.

signal report(text: String)

@export var walk_speed := 1.3
@export var run_speed := 3.0
@export var sight := 13.0
@export var courage := 70.0  # morale na start; zaciężny bez żołdu ma go mniej

var player: CharacterBody3D
var home: Vector3
var state := "straż"  # straż, pościg, walka, ucieczka, martwy
var morale := 70.0
var _think := 0.0
var _strafe := 1.0
var _rng := RandomNumberGenerator.new()
var _wander_to: Vector3


func fighter() -> Fighter:
	return get_node("Fighter") as Fighter


func model() -> Node3D:
	return get_node("Model") as Node3D


func _ready() -> void:
	_rng.randomize()
	home = global_position
	_wander_to = home
	morale = courage
	var f := fighter()
	f.wounded.connect(_on_wounded)
	f.died.connect(_on_died)


func _on_wounded(_msg: String) -> void:
	# rana i widok własnej krwi łamią ducha bardziej niż sam ból
	morale -= 18.0 + (100.0 - fighter().blood) * 0.15
	if morale < 25.0 and state != "ucieczka" and not fighter().dead:
		state = "ucieczka"
		report.emit("%s rzuca się do ucieczki." % fighter().display_name)


func _on_died() -> void:
	state = "martwy"
	collision_layer = 0
	report.emit("%s pada." % fighter().display_name)


func _physics_process(delta: float) -> void:
	var f := fighter()
	if f.dead:
		velocity = Vector3.ZERO
		return
	var pf: Fighter = player.get_node("Fighter") if player else null
	var to := Vector3.ZERO
	var dist := 1e9
	if player:
		to = player.global_position - global_position
		to.y = 0.0
		dist = to.length()

	_think -= delta
	var dir := Vector3.ZERO
	var speed := walk_speed
	var face := Vector3.ZERO
	match state:
		"straż":
			# powolny obchód wokół miejsca postoju
			if global_position.distance_to(_wander_to) < 0.4 or _think < -6.0:
				_wander_to = home + Vector3(_rng.randf_range(-3, 3), 0, _rng.randf_range(-3, 3))
				_think = 0.0
			var w := _wander_to - global_position
			w.y = 0.0
			if w.length() > 0.4:
				dir = w.normalized() * 0.6
			if pf and not pf.dead and dist < sight:
				state = "pościg"
				report.emit("%s zauważa cię i bierze drzewce do ręki." % f.display_name)
		"pościg":
			if pf == null or pf.dead or dist > sight * 1.6:
				state = "straż"
			elif dist > 2.2:
				dir = to / dist
				speed = run_speed if (dist > 5.0 and f.can_run()) else walk_speed
			else:
				state = "walka"
			face = to
		"walka":
			face = to
			if pf == null or pf.dead:
				state = "straż"
			elif dist > 3.0:
				state = "pościg"
			else:
				# trzyma dystans drzewca: za blisko cofa się, z boku krąży
				if _think <= 0.0:
					_think = _rng.randf_range(0.6, 1.4)
					_strafe = -_strafe if _rng.randf() < 0.4 else _strafe
				var side := Vector3(to.z, 0, -to.x).normalized() * _strafe * 0.35
				if dist < 1.6:
					dir = -to / dist + side
				elif dist > 2.3:
					dir = to / dist * 0.8
				else:
					dir = side
				# pcha, gdy ma siły; zmęczony czeka, aż złapie oddech
				if dist < Fighter.REACH - 0.2 and not f.is_busy() and f.stamina > 35.0 and _rng.randf() < delta * 1.6:
					model().rotation.y = atan2(to.x, to.z)
					f.try_attack()
		"ucieczka":
			if player:
				dir = -to.normalized()
				face = dir
			speed = run_speed if f.can_run() else walk_speed
			if dist > sight * 2.0:
				dir = Vector3.ZERO
				# z dala od wroga opatruje się, jeśli może
				if f.bleeding() > 0.3:
					f.start_bandage()

	if model().get("_attacking") or f.bandaging > 0.0:
		dir = Vector3.ZERO
	if dir.length() > 1.0:
		dir = dir.normalized()
	speed *= f.speed_factor()
	f.running = speed > walk_speed + 0.1 and dir != Vector3.ZERO
	var fall := velocity.y - 9.8 * delta if not is_on_floor() else -0.5
	velocity = dir * speed
	velocity.y = fall
	move_and_slide()
	model().call("set_motion", Vector2(velocity.x, velocity.z).length())
	if face == Vector3.ZERO:
		face = dir
	if face.length() > 0.01 and not model().get("_attacking"):
		model().rotation.y = lerp_angle(model().rotation.y, atan2(face.x, face.z), clamp(delta * 8.0, 0.0, 1.0))


## krótki stan do interfejsu
func state_text() -> String:
	return state
