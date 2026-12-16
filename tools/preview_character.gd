extends SceneTree
## Podgląd postaci: cztery kopie w różnych animacjach, zrzut ekranu i wyjście.
## godot --path . -s res://tools/preview_character.gd -- --out=plik.png [--yaw=90] [--iluminacja]
##   [--blisko=glowa|tulow|cala] [--izo]   (zbliżenie jednej postaci albo widok z kamery gry)

var frames := 0
var chars := []
var out := "/tmp/char.png"

func _init() -> void:
	var yaw := 30.0
	var illum := false
	var close := ""
	var iso := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out = a.get_slice("=", 1)
		if a.begins_with("--yaw="): yaw = float(a.get_slice("=", 1))
		if a == "--iluminacja": illum = true
		if a.begins_with("--blisko="): close = a.get_slice("=", 1)
		if a == "--izo": iso = true
	RenderingServer.global_shader_parameter_set("illum_mode", 1.0 if illum else 0.0)
	var root := Node3D.new()
	get_root().add_child(root)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.86, 0.8, 0.66) if illum else Color(0.55, 0.55, 0.58)
	env.environment.ambient_light_color = Color(1, 1, 1) if illum else Color(0.6, 0.6, 0.6)
	env.environment.ambient_light_energy = 0.75 if illum else 1.0
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-34, 70, 0) if illum else Vector3(-40, 30, 0)
	sun.shadow_enabled = not illum
	sun.light_energy = 0.55 if illum else 1.0
	root.add_child(sun)
	var CharScript = load("res://scripts/character.gd")
	var anims := ["idle", "walk", "run", "attack"]
	var times := [0.5, 0.2, 0.15, 0.48]
	var n := 1 if close != "" else 4
	for i in n:
		var c := Node3D.new()
		c.set_script(CharScript)
		c.set("faction", "gdansk" if i % 2 == 0 else "zakon")
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--strona="): c.set("faction", a.get_slice("=", 1))
		c.position = Vector3(-3.0 + i * 2.0, 0, 0) if n > 1 else Vector3.ZERO
		c.rotation_degrees.y = yaw
		root.add_child(c)
		chars.append([c, anims[i] if n > 1 else "idle", times[i]])
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.4, 6.5)
	cam.rotation_degrees = Vector3(-8, 0, 0)
	cam.fov = 50
	if close == "glowa":
		cam.position = Vector3(0, 0.74, 0.85)
		cam.rotation_degrees = Vector3(8, 0, 0)
		cam.fov = 30
	elif close == "tulow":
		cam.position = Vector3(0, 0.45, 1.7)
		cam.rotation_degrees = Vector3(-6, 0, 0)
		cam.fov = 32
	elif close == "cala":
		cam.position = Vector3(0, 0.05, 4.4)
		cam.rotation_degrees = Vector3(0, 0, 0)
		cam.fov = 32
	if iso:
		# rzut jak w grze: ortogonalny, izometria, ten sam rozmiar kadru co domyślny zoom
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.size = 13.0 if close == "" else 4.0
		cam.rotation_degrees = Vector3(-35.264, 45, 0)
		cam.position = Vector3(0, 0.9, 0) + cam.basis.z * 30.0
	root.add_child(cam)
	cam.current = true
	if illum:
		# filtr iluminacji jak w grze: kontur atramentem i pergamin na pikselach postaci
		var quad := QuadMesh.new()
		quad.size = Vector2(2, 2)
		var mat := ShaderMaterial.new()
		mat.shader = load("res://shaders/illumination_figures.gdshader")
		mat.set_shader_parameter("frame", 0.0)
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		mi.material_override = mat
		mi.extra_cull_margin = 16384.0
		cam.add_child(mi)

func _process(_d: float) -> bool:
	frames += 1
	if frames == 2:
		for e in chars:
			var ap: AnimationPlayer = e[0].anim
			ap.play(e[1])
			ap.seek(e[2], true)
			ap.pause()
	if frames == 8:
		get_root().get_texture().get_image().save_png(out)
		return true
	return false
