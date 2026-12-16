extends Node3D
## Postać ludzka z pliku .glb (baza MakeHuman, CC0): nadaje materiały i steruje animacjami.

const ClothShader := preload("res://shaders/cloth.gdshader")
const FigureShader := preload("res://shaders/figure.gdshader")
const TEX := "res://assets/textures/"

## "gdansk": zaciężny w służbie Gdańska (czerwone sukno brygantyny, kapalin),
## "zakon": najemnik zakonu (ciemne sukno, salada)
@export var faction := "gdansk"

var anim: AnimationPlayer
var body_root: Node3D
var _attacking := false
var _dead := false


func _ready() -> void:
	var path := "res://assets/characters/zbrojny.glb" if faction == "gdansk" else "res://assets/characters/najemnik_zakonu.glb"
	var model: Node3D = load(path).instantiate()
	body_root = model
	add_child(model)
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		for s in m.mesh.get_surface_count():
			var name := m.mesh.surface_get_material(s).resource_name
			var mat := _material(name)
			if mat == null:
				mat = m.mesh.surface_get_material(s).duplicate()
			if mat is BaseMaterial3D:
				# znacznik w buforze szablonu: filtr iluminacji rozpozna postać i nie rozmyje jej
				var b := mat as BaseMaterial3D
				b.stencil_mode = BaseMaterial3D.STENCIL_MODE_CUSTOM
				b.stencil_flags = BaseMaterial3D.STENCIL_FLAG_WRITE
				b.stencil_compare = BaseMaterial3D.STENCIL_COMPARE_ALWAYS
				b.stencil_reference = 2
			m.set_surface_override_material(s, mat)
	anim = model.find_child("AnimationPlayer", true, false)
	for a in ["idle", "walk", "run"]:
		anim.get_animation(a).loop_mode = Animation.LOOP_LINEAR
	anim.animation_finished.connect(func(_n): _attacking = false)
	anim.play("idle")


## speed w m/s; wybiera chód albo bieg i dopasowuje tempo kroków do prędkości
func set_motion(speed: float) -> void:
	if _attacking or _dead:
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
	if _attacking or _dead:
		return
	_attacking = true
	anim.speed_scale = 1.0
	anim.play("attack", 0.1)


## krótkie zachwianie po trafieniu
func flinch() -> void:
	if _dead:
		return
	var t := create_tween()
	t.tween_property(body_root, "rotation:x", deg_to_rad(-9.0), 0.08)
	t.tween_property(body_root, "rotation:x", 0.0, 0.25)


## upadek na wznak; bez fizyki szmacianej lalki, za to przewidywalnie
func die() -> void:
	_dead = true
	anim.speed_scale = 1.0
	anim.play("idle", 0.15)
	var t := create_tween().set_parallel(true)
	t.tween_property(body_root, "rotation:x", deg_to_rad(-88.0), 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.tween_property(body_root, "position:y", 0.12, 0.7)
	t.chain().tween_callback(anim.pause)


func _cloth(tex: String, tint: Color, uv_scale: float, quilt := 0.0, rivets := 0.0, cut := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = ClothShader
	m.set_shader_parameter("albedo_tex", load(TEX + tex + "/albedo.jpg"))
	m.set_shader_parameter("normal_tex", load(TEX + tex + "/normal.jpg"))
	m.set_shader_parameter("rough_tex", load(TEX + tex + "/rough.jpg"))
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("uv_scale", uv_scale)
	m.set_shader_parameter("quilt_lines", quilt)
	m.set_shader_parameter("rivets", rivets)
	m.set_shader_parameter("ilu_tex", _atlas())
	m.set_shader_parameter("ilu_cut", cut)
	return m


## malowany atlas postaci do trybu iluminacji (tools/paint_figures.py)
func _atlas(what := "postac") -> Texture2D:
	return load(TEX + "iluminacja/%s_%s.webp" % [what, faction])


## kind: 0 malowany atlas, 1 metal, 2 drewno, 3 płaska farba (w trybie iluminacji)
func _figure(kind: int, albedo: Color, ilu: Color, metallic := 0.0, roughness := 0.8) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FigureShader
	m.set_shader_parameter("kind", kind)
	m.set_shader_parameter("albedo", albedo)
	m.set_shader_parameter("ilu_color", ilu)
	m.set_shader_parameter("metallic", metallic)
	m.set_shader_parameter("roughness", roughness)
	if kind == 0:
		m.set_shader_parameter("ilu_tex", _atlas())
	return m


func _material(name: String) -> Material:
	var ours := faction == "gdansk"
	match name:
		"Gambeson":
			return _cloth("rough_linen", Color(1.05, 0.88, 0.62) if ours else Color(0.78, 0.64, 0.5), 7.0, 26.0, 0.0, 0.25)
		"Brigandine":
			# sukno farbowane: czerwień (barwy Gdańska) albo czerń; rzędy nitów płytek
			return _cloth("poly_wool_herringbone", Color(0.95, 0.22, 0.16) if ours else Color(0.2, 0.2, 0.22), 6.0, 0.0, 52.0, 0.75)
		"Hose":
			return _cloth("poly_wool_herringbone", Color(0.62, 0.36, 0.26) if ours else Color(0.85, 0.82, 0.74), 9.0)
		"Leather":
			return _cloth("brown_leather", Color(0.8, 0.7, 0.6), 4.0)
		"Skin":
			var s := _figure(0, Color(0.72, 0.53, 0.42), Color.WHITE, 0.0, 0.6)
			s.set_shader_parameter("sss", 0.25)
			return s
		"Hair":
			return _figure(0, Color(0.16, 0.11, 0.07), Color.WHITE, 0.0, 0.85)
		"Eyes":
			return _figure(0, Color(0.9, 0.88, 0.85), Color.WHITE, 0.0, 0.3)
		"Iron":
			return _figure(1, Color(0.42, 0.42, 0.43), Color(0.55, 0.58, 0.62), 0.85, 0.42)
		"Helmet":
			var hm := _figure(1, Color(0.42, 0.42, 0.43), Color(0.58, 0.61, 0.65), 0.85, 0.42)
			hm.set_shader_parameter("deco", 1 if ours else 2)
			return hm
		"Steel":
			return _figure(1, Color(0.6, 0.6, 0.62), Color(0.62, 0.64, 0.68), 1.0, 0.3)
		"Ash":
			var w := _figure(2, Color(1.1, 1.0, 0.85), Color(0.78, 0.56, 0.3), 0.0, 0.7)
			w.set_shader_parameter("albedo_tex", load(TEX + "medieval_wood/albedo.jpg"))
			w.set_shader_parameter("uv_scale", Vector2(0.3, 4.0))
			return w
		"Belt":
			var b := _figure(0, Color(0.55, 0.4, 0.3), Color.WHITE, 0.0, 0.7)
			b.set_shader_parameter("ilu_tex", _atlas("pas"))
			b.set_shader_parameter("albedo_tex", load(TEX + "brown_leather/albedo.jpg"))
			b.set_shader_parameter("uv_scale", Vector2(8.0, 1.0))
			return b
		"PouchLeather":
			var pl := _figure(3, Color(0.6, 0.45, 0.32), Color(0.5, 0.32, 0.17), 0.0, 0.7)
			pl.set_shader_parameter("albedo_tex", load(TEX + "brown_leather/albedo.jpg"))
			return pl
		"SheathLeather":
			var sl := _figure(3, Color(0.3, 0.22, 0.16), Color(0.24, 0.16, 0.1), 0.0, 0.6)
			sl.set_shader_parameter("albedo_tex", load(TEX + "brown_leather/albedo.jpg"))
			return sl
	return null
