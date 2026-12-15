extends SceneTree
## Podgląd postaci: cztery kopie w różnych animacjach, zrzut ekranu i wyjście.
## godot --path . -s res://tools/preview_character.gd -- --out=plik.png [--yaw=90]

var frames := 0
var chars := []
var out := "/tmp/char.png"

func _init() -> void:
	var yaw := 30.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out = a.get_slice("=", 1)
		if a.begins_with("--yaw="): yaw = float(a.get_slice("=", 1))
	var root := Node3D.new()
	get_root().add_child(root)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.55, 0.58)
	env.environment.ambient_light_color = Color(0.6, 0.6, 0.6)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 30, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var CharScript = load("res://scripts/character.gd")
	var anims := ["idle", "walk", "run", "attack"]
	var times := [0.5, 0.2, 0.15, 0.48]
	for i in 4:
		var c := Node3D.new()
		c.set_script(CharScript)
		c.set("faction", "gdansk" if i % 2 == 0 else "zakon")
		c.position = Vector3(-3.0 + i * 2.0, 0, 0)
		c.rotation_degrees.y = yaw
		root.add_child(c)
		chars.append([c, anims[i], times[i]])
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.4, 6.5)
	cam.rotation_degrees = Vector3(-8, 0, 0)
	cam.fov = 50
	root.add_child(cam)
	cam.current = true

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
