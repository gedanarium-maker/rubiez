extends Node3D
## Scena testowa prototypu: wieś nad rzeką o zmierzchu.
## Świat jest budowany w kodzie z prostych brył, żeby szybko sprawdzać styl i ruch.

const ToonShader := preload("res://shaders/toon.gdshader")
const InkShader := preload("res://shaders/ink_outline.gdshader")
const FlameShader := preload("res://shaders/flame.gdshader")
const PlayerScript := preload("res://scripts/player.gd")
const CameraScript := preload("res://scripts/iso_camera.gd")

var _materials := {}


func _ready() -> void:
	_build_environment()
	_build_ground()
	_build_hut(Vector3(-3.0, 0.0, -3.0))
	_build_well(Vector3(3.5, 0.0, -2.5))
	_build_fence(Vector3(-6.0, 0.0, 1.2), 8, Vector3.RIGHT)
	_build_campfire(Vector3(-0.5, 0.0, 2.5))
	_build_haystack(Vector3(4.5, 0.0, 1.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 26:
		var p := Vector3(rng.randf_range(-14, 14), 0, rng.randf_range(-14, 14))
		if p.length() < 7.5:
			continue
		_build_pine(p, rng.randf_range(0.8, 1.3))
	var player: CharacterBody3D = _build_player(Vector3(1.5, 0, 3.5))
	var cam := Camera3D.new()
	cam.set_script(CameraScript)
	cam.target = player
	add_child(cam)
	player.camera = cam
	_add_ink_outline(cam)


# --- materiały -----------------------------------------------------------

func toon(color: Color) -> ShaderMaterial:
	var key := color.to_html()
	if _materials.has(key):
		return _materials[key]
	var m := ShaderMaterial.new()
	m.shader = ToonShader
	m.set_shader_parameter("albedo", color)
	_materials[key] = m
	return m


func mesh(m: Mesh, color: Color, pos: Vector3, parent: Node = self, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = toon(color)
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


func box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


func cone(radius: float, height: float, sides := 7) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = 0.0
	c.bottom_radius = radius
	c.height = height
	c.radial_segments = sides
	c.rings = 1
	return c


func cylinder(radius: float, height: float, sides := 8) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = height
	c.radial_segments = sides
	c.rings = 1
	return c


func solid(size: Vector3, pos: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	shape.shape = b
	body.add_child(shape)
	body.position = pos
	add_child(body)


# --- świat ---------------------------------------------------------------

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Palette.SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("6b5d50")
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color("3a3028")
	env.fog_density = 0.012
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()  # zachodzące słońce, chłodne i niskie
	sun.light_color = Color("c9b8a0")
	sun.light_energy = 0.9
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-38, -60, 0)
	add_child(sun)


func _build_ground() -> void:
	var g := mesh(box(Vector3(32, 0.4, 32)), Palette.GRASS, Vector3(0, -0.2, 0))
	g.name = "Ground"
	# błotnista droga przez wieś
	mesh(box(Vector3(2.2, 0.42, 30)), Palette.MUD, Vector3(1.2, -0.19, 0))
	mesh(box(Vector3(14, 0.42, 2.0)), Palette.MUD, Vector3(-5.0, -0.19, 0.0))


func _build_hut(at: Vector3) -> void:
	var size := Vector3(5.0, 2.2, 3.4)
	mesh(box(size), Palette.DAUB, at + Vector3(0, size.y / 2, 0))
	# podwalina i belki szkieletu
	mesh(box(Vector3(size.x + 0.1, 0.35, size.z + 0.1)), Palette.STONE, at + Vector3(0, 0.17, 0))
	for x in [-2.45, 0.0, 2.45]:
		mesh(box(Vector3(0.18, size.y, 0.18)), Palette.WOOD, at + Vector3(x, size.y / 2, size.z / 2))
	mesh(box(Vector3(size.x, 0.18, 0.18)), Palette.WOOD, at + Vector3(0, size.y - 0.1, size.z / 2))
	# dach kryty strzechą, stromy
	var roof := PrismMesh.new()
	roof.size = Vector3(size.z + 0.9, 2.4, size.x + 0.6)
	mesh(roof, Palette.THATCH, at + Vector3(0, size.y + 1.2, 0), self, Vector3(0, 90, 0))
	# drzwi i okienko
	mesh(box(Vector3(0.9, 1.6, 0.1)), Palette.WOOD, at + Vector3(-0.9, 0.8, size.z / 2 + 0.05))
	mesh(box(Vector3(0.5, 0.4, 0.1)), Palette.FIRE, at + Vector3(1.3, 1.3, size.z / 2 + 0.05))
	solid(size, at + Vector3(0, size.y / 2, 0))


func _build_well(at: Vector3) -> void:
	mesh(cylinder(0.8, 0.8, 10), Palette.STONE, at + Vector3(0, 0.4, 0))
	mesh(box(Vector3(0.15, 1.8, 0.15)), Palette.WOOD, at + Vector3(-0.7, 0.9, 0))
	mesh(box(Vector3(0.15, 1.8, 0.15)), Palette.WOOD, at + Vector3(0.7, 0.9, 0))
	mesh(box(Vector3(1.7, 0.15, 0.15)), Palette.WOOD, at + Vector3(0, 1.75, 0))
	solid(Vector3(1.6, 1.0, 1.6), at + Vector3(0, 0.5, 0))


func _build_fence(start: Vector3, posts: int, dir: Vector3) -> void:
	for i in posts:
		mesh(box(Vector3(0.14, 0.9, 0.14)), Palette.WOOD, start + dir * i * 0.9 + Vector3(0, 0.45, 0))
	var length := (posts - 1) * 0.9
	var mid := start + dir * length / 2
	for h in [0.35, 0.7]:
		mesh(box(Vector3(length, 0.08, 0.06)), Palette.WOOD, mid + Vector3(0, h, 0))
	solid(Vector3(length, 1.0, 0.2), mid + Vector3(0, 0.5, 0))


func _build_pine(at: Vector3, s: float) -> void:
	mesh(cylinder(0.15 * s, 0.9 * s, 6), Palette.TRUNK, at + Vector3(0, 0.45 * s, 0))
	for i in 3:
		var r := (1.2 - i * 0.3) * s
		mesh(cone(r, 1.6 * s), Palette.PINE, at + Vector3(0, (1.3 + i * 0.85) * s, 0))
	solid(Vector3(0.4, 2.0, 0.4) * s, at + Vector3(0, 1.0 * s, 0))


func _build_haystack(at: Vector3) -> void:
	mesh(cone(1.1, 1.8, 9), Palette.HAY, at + Vector3(0, 0.9, 0))
	solid(Vector3(1.6, 1.8, 1.6), at + Vector3(0, 0.9, 0))


func _build_campfire(at: Vector3) -> void:
	for i in 7:
		var a := TAU * i / 7.0
		mesh(box(Vector3(0.3, 0.22, 0.3)), Palette.STONE, at + Vector3(cos(a) * 0.55, 0.11, sin(a) * 0.55), self, Vector3(0, rad_to_deg(a), 0))
	var flame_mat := ShaderMaterial.new()
	flame_mat.shader = FlameShader
	for f in [[Vector3(0, 0.45, 0), 0.32, 0.9], [Vector3(0.12, 0.35, 0.1), 0.22, 0.65]]:
		var mi := MeshInstance3D.new()
		mi.mesh = cone(f[1], f[2], 6)
		mi.material_override = flame_mat
		mi.position = at + f[0]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	var light := OmniLight3D.new()
	light.light_color = Color("ff9a45")
	light.light_energy = 3.0
	light.omni_range = 7.0
	light.shadow_enabled = true
	light.position = at + Vector3(0, 1.0, 0)
	light.set_script(preload("res://scripts/flicker.gd"))
	add_child(light)


func _build_player(at: Vector3) -> CharacterBody3D:
	var p := CharacterBody3D.new()
	p.set_script(PlayerScript)
	p.position = at
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	shape.shape = cap
	shape.position = Vector3(0, 0.9, 0)
	p.add_child(shape)
	var model := Node3D.new()
	model.name = "Model"
	p.add_child(model)
	# zbrojny w kapalinie: przeszywanica, nogawice, hełm z szerokim rondem, sulica
	mesh(box(Vector3(0.22, 0.8, 0.24)), Palette.WOOD, Vector3(-0.14, 0.4, 0), model)
	mesh(box(Vector3(0.22, 0.8, 0.24)), Palette.WOOD, Vector3(0.14, 0.4, 0), model)
	mesh(box(Vector3(0.6, 0.75, 0.36)), Palette.CLOTH, Vector3(0, 1.17, 0), model)
	mesh(box(Vector3(0.3, 0.3, 0.3)), Palette.SKIN, Vector3(0, 1.72, 0), model)
	mesh(cylinder(0.36, 0.05, 10), Palette.IRON, Vector3(0, 1.86, 0), model)
	mesh(cylinder(0.17, 0.2, 10), Palette.IRON, Vector3(0, 1.96, 0), model)
	mesh(cylinder(0.03, 2.4, 5), Palette.WOOD, Vector3(0.42, 1.2, 0.1), model)
	mesh(cone(0.07, 0.3, 4), Palette.IRON, Vector3(0.42, 2.55, 0.1), model)
	add_child(p)
	return p


func _add_ink_outline(cam: Camera3D) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	var mat := ShaderMaterial.new()
	mat.shader = InkShader
	mat.set_shader_parameter("ink", Palette.INK)
	var mi := MeshInstance3D.new()
	mi.mesh = quad
	mi.material_override = mat
	mi.extra_cull_margin = 16384.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cam.add_child(mi)


# --- zrzut ekranu do testów: godot --path . -- --screenshot=plik.png -------

func _process(_delta: float) -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			if Engine.get_process_frames() == 90:
				var img := get_viewport().get_texture().get_image()
				img.save_png(arg.get_slice("=", 1))
				get_tree().quit()
