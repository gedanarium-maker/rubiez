extends Node3D
## Postać ludzka z pliku .glb (baza MakeHuman, CC0): nadaje materiały i steruje animacjami.

const ClothShader := preload("res://shaders/cloth.gdshader")
const TEX := "res://assets/textures/"

@export var model_path := "res://assets/characters/zbrojny.glb"

var anim: AnimationPlayer
var _attacking := false


func _ready() -> void:
	var model: Node3D = load(model_path).instantiate()
	add_child(model)
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		for s in m.mesh.get_surface_count():
			var name := m.mesh.surface_get_material(s).resource_name
			var mat := _material(name)
			if mat:
				m.set_surface_override_material(s, mat)
	anim = model.find_child("AnimationPlayer", true, false)
	for a in ["idle", "walk", "run"]:
		anim.get_animation(a).loop_mode = Animation.LOOP_LINEAR
	anim.animation_finished.connect(func(_n): _attacking = false)
	anim.play("idle")


## speed w m/s; wybiera chód albo bieg i dopasowuje tempo kroków do prędkości
func set_motion(speed: float) -> void:
	if _attacking:
		return
	var want := "idle"
	var scale := 1.0
	# prędkości z nagrań motion capture: chód 1,29 m/s, trucht 2,82 m/s
	if speed > 2.2:
		want = "run"
		scale = speed / 2.82
	elif speed > 0.2:
		want = "walk"
		scale = speed / 1.29
	if anim.current_animation != want:
		anim.play(want, 0.2)
	anim.speed_scale = scale


func attack() -> void:
	if _attacking:
		return
	_attacking = true
	anim.speed_scale = 1.0
	anim.play("attack", 0.1)


func _cloth(tex: String, tint: Color, uv_scale: float, quilt := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = ClothShader
	m.set_shader_parameter("albedo_tex", load(TEX + tex + "/albedo.jpg"))
	m.set_shader_parameter("normal_tex", load(TEX + tex + "/normal.jpg"))
	m.set_shader_parameter("rough_tex", load(TEX + tex + "/rough.jpg"))
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("uv_scale", uv_scale)
	m.set_shader_parameter("quilt_lines", quilt)
	return m


func _material(name: String) -> Material:
	match name:
		"Gambeson":
			return _cloth("rough_linen", Color(1.05, 0.88, 0.62), 7.0, 26.0)
		"Hose":
			return _cloth("poly_wool_herringbone", Color(0.62, 0.36, 0.26), 9.0)
		"Leather":
			return _cloth("brown_leather", Color(0.8, 0.7, 0.6), 4.0)
		"Skin":
			var s := StandardMaterial3D.new()
			s.albedo_color = Color(0.72, 0.53, 0.42)
			s.roughness = 0.6
			s.subsurf_scatter_enabled = true
			s.subsurf_scatter_strength = 0.25
			return s
		"Hair":
			var h := StandardMaterial3D.new()
			h.albedo_color = Color(0.16, 0.11, 0.07)
			h.roughness = 0.85
			return h
		"Iron":
			var i := StandardMaterial3D.new()
			i.albedo_color = Color(0.42, 0.42, 0.43)
			i.metallic = 0.85
			i.roughness = 0.42
			return i
		"Steel":
			var t := StandardMaterial3D.new()
			t.albedo_color = Color(0.6, 0.6, 0.62)
			t.metallic = 1.0
			t.roughness = 0.3
			return t
		"Ash":
			var w := StandardMaterial3D.new()
			w.albedo_texture = load(TEX + "medieval_wood/albedo.jpg")
			w.albedo_color = Color(1.1, 1.0, 0.85)
			w.uv1_scale = Vector3(0.3, 4.0, 1.0)
			w.roughness = 0.7
			return w
	return null
