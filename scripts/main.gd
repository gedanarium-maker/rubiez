extends Node3D
## Scena prototypu: wieś kaszubska jesienią 1461 roku, o zachodzie słońca (układ w village.gd).
## Świat składa się z tekstur i modeli CC0 (Poly Haven) oraz budynków składanych w kodzie
## według rzeczywistej konstrukcji: chałupa zrębowa kryta strzechą, bez komina (kurna).

const InkShader := preload("res://shaders/ink_outline.gdshader")
const PaintShader := preload("res://shaders/painterly.gdshader")
const GroundShader := preload("res://shaders/ground.gdshader")
const PlayerScript := preload("res://scripts/player.gd")
const CameraScript := preload("res://scripts/iso_camera.gd")
const EnemyScript := preload("res://scripts/enemy.gd")
const FighterScript := preload("res://scripts/fighter.gd")
const HudScript := preload("res://scripts/hud.gd")

const WORLD := 150.0  # bok mapy w metrach
const TEX := "res://assets/textures/"
const MOD := "res://assets/models/"

var _mats := {}
var _scenes := {}
var rng := RandomNumberGenerator.new()
var noise := FastNoiseLite.new()
var road_mask: Image
var village: Village
var _env: Environment
var _sun: DirectionalLight3D


func _ready() -> void:
	rng.seed = 1408
	noise.seed = 1410
	noise.frequency = 0.035
	_build_environment()
	village = Village.new(self)
	road_mask = village.paint_mask(384, WORLD)
	_build_terrain()
	village.build()
	# ognisko na nawsiu, przy którym zaczyna gracz
	var fire_at := Vector3(4.5, 0, 25.5)
	prop("stone_fire_pit", 0, fire_at, 20.0, 0.75)
	_add_fire(Vector3(fire_at.x, height_at(fire_at.x, fire_at.z) + 0.15, fire_at.z))
	solid(Vector3(1.0, 0.5, 1.0), Vector3(fire_at.x, height_at(fire_at.x, fire_at.z) + 0.25, fire_at.z))
	var start := Vector3(2.0, 0, 26.5)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--spawn="):
			var xz := arg.get_slice("=", 1).split(",")
			start = Vector3(float(xz[0]), 0, float(xz[1]))
	var player := _build_player(start)
	var cam := Camera3D.new()
	cam.set_script(CameraScript)
	cam.target = player
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--zoom="):
			cam.zoom = float(arg.get_slice("=", 1))
	add_child(cam)
	player.camera = cam
	_add_post(cam)
	# najemnicy zakonu w okolicy wsi
	var foes := []
	# rekwizycja: dwaj najemnicy przy spalonej zagrodzie
	var spots := [Vector3(16.5, 0, -19.0), Vector3(18.5, 0, -15.5)]
	if "--demo" in OS.get_cmdline_user_args():
		spots = [start + Vector3(1.6, 0, -1.6), start + Vector3(-3.0, 0, -2.5)]
	for i in spots.size():
		var e := _build_enemy(spots[i], ["Najemnik zakonu", "najemnika zakonu"] if i == 0 else ["Czeski zaciężny", "czeskiego zaciężnego"])
		e.player = player
		foes.append(e)
	var hud := CanvasLayer.new()
	hud.set_script(HudScript)
	add_child(hud)
	hud.setup(player, foes)


# --- pomocnicze: materiały i modele -------------------------------------------

func pbr(name: String, scale := 1.0, triplanar := true) -> StandardMaterial3D:
	var key := "%s@%s" % [name, scale]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(TEX + name + "/albedo.jpg")
	m.normal_enabled = true
	m.normal_texture = load(TEX + name + "/normal.jpg")
	m.roughness_texture = load(TEX + name + "/rough.jpg")
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.uv1_triplanar = triplanar
	m.uv1_world_triplanar = triplanar
	m.uv1_scale = Vector3.ONE * scale
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mats[key] = m
	return m


func tinted(name: String, scale: float, tint: Color) -> StandardMaterial3D:
	var m := pbr(name, scale).duplicate() as StandardMaterial3D
	m.albedo_color = tint
	return m


func part(m: Mesh, mat: Material, pos: Vector3, rot_deg := Vector3.ZERO, parent: Node = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


func box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


func log_mesh(radius: float, length: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius * 1.04
	c.height = length
	c.radial_segments = 10
	c.rings = 1
	return c


## Jeden wariant z pliku modelu (pliki Poly Haven trzymają kilka wariantów obok siebie).
func prop(file: String, variant: int, pos: Vector3, yaw := 0.0, s := 1.0, collide := Vector3.ZERO) -> Node3D:
	if not _scenes.has(file):
		_scenes[file] = load(MOD + file + ".glb")
	var src: Node = _scenes[file].instantiate()
	var meshes := src.find_children("*", "MeshInstance3D", true, false)
	var mi := (meshes[variant % meshes.size()] as MeshInstance3D).duplicate() as MeshInstance3D
	src.free()
	var root := Node3D.new()
	var center := mi.get_aabb().get_center() * mi.transform.basis.get_scale()
	mi.transform = Transform3D(mi.transform.basis, Vector3(-center.x, 0, -center.z))
	root.add_child(mi)
	root.position = Vector3(pos.x, height_at(pos.x, pos.z) + pos.y, pos.z)
	root.rotation_degrees.y = yaw
	root.scale = Vector3.ONE * s
	add_child(root)
	if collide != Vector3.ZERO:
		solid(collide, root.position + Vector3(0, collide.y / 2, 0))
	return root


func solid(size: Vector3, pos: Vector3, yaw := 0.0) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	shape.shape = b
	body.add_child(shape)
	body.position = pos
	body.rotation_degrees.y = yaw
	add_child(body)


# --- teren -------------------------------------------------------------------

func height_at(x: float, z: float) -> float:
	var road := _mask_at(x, z).r
	return village.height(x, z, noise) - road * 0.08


func _mask_at(x: float, z: float) -> Color:
	var px := int(clamp((x / WORLD + 0.5) * road_mask.get_width(), 0, road_mask.get_width() - 1))
	var pz := int(clamp((z / WORLD + 0.5) * road_mask.get_height(), 0, road_mask.get_height() - 1))
	return road_mask.get_pixel(px, pz)


func _build_terrain() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(WORLD, WORLD)
	plane.subdivide_width = 230
	plane.subdivide_depth = 230
	var st := SurfaceTool.new()
	st.create_from(plane, 0)
	var arr := st.commit_to_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for i in verts.size():
		var v := verts[i]
		v.y = height_at(v.x, v.z)
		verts[i] = v
	arr[Mesh.ARRAY_VERTEX] = verts
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	st.create_from(am, 0)
	st.generate_normals()
	st.generate_tangents()
	var mesh := st.commit()

	var mat := ShaderMaterial.new()
	mat.shader = GroundShader
	for layer in [["grass", "sparse_grass"], ["mud", "brown_mud_02"], ["forest", "forest_ground_04"]]:
		mat.set_shader_parameter(layer[0] + "_albedo", load(TEX + layer[1] + "/albedo.jpg"))
		mat.set_shader_parameter(layer[0] + "_normal", load(TEX + layer[1] + "/normal.jpg"))
		mat.set_shader_parameter(layer[0] + "_rough", load(TEX + layer[1] + "/rough.jpg"))
	mat.set_shader_parameter("mask", ImageTexture.create_from_image(road_mask))
	mat.set_shader_parameter("world_size", WORLD)
	var mi := part(mesh, mat, Vector3.ZERO)
	mi.name = "Terrain"
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = mesh.create_trimesh_shape()
	body.add_child(shape)
	add_child(body)


func _dark() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.05, 0.04, 0.03)
	m.roughness = 1.0
	return m


# --- ogień, dym, światło ---------------------------------------------------------

func _add_fire(at: Vector3) -> void:
	var flames := GPUParticles3D.new()
	flames.amount = 48
	flames.lifetime = 0.7
	flames.position = at
	flames.preprocess = 1.0
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.18
	pm.direction = Vector3.UP
	pm.spread = 12.0
	pm.initial_velocity_min = 0.6
	pm.initial_velocity_max = 1.2
	pm.gravity = Vector3(0, 0.6, 0)
	pm.scale_min = 0.5
	pm.scale_max = 0.9
	var curve := CurveTexture.new()
	var c := Curve.new()
	c.add_point(Vector2(0, 0.6))
	c.add_point(Vector2(0.3, 1.0))
	c.add_point(Vector2(1, 0.0))
	curve.curve = c
	pm.scale_curve = curve
	var grad := GradientTexture1D.new()
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.85, 0.45, 1.0))
	g.set_color(1, Color(0.9, 0.25, 0.05, 0.0))
	grad.gradient = g
	pm.color_ramp = grad
	flames.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.45, 0.6)
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	fm.vertex_color_use_as_albedo = true
	fm.albedo_texture = _soft_dot()
	quad.material = fm
	flames.draw_pass_1 = quad
	add_child(flames)

	var core := StandardMaterial3D.new()
	core.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	core.albedo_color = Color(1.0, 0.62, 0.22)
	for f in [[Vector3(0, 0.22, 0), 0.16, 0.5], [Vector3(0.08, 0.16, 0.06), 0.11, 0.36], [Vector3(-0.07, 0.15, -0.05), 0.1, 0.3]]:
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = f[1]
		cone.height = f[2]
		cone.radial_segments = 6
		var cm := part(cone, core, at + f[0])
		cm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var light := OmniLight3D.new()
	light.light_color = Color("ff9040")
	light.light_energy = 4.0
	light.omni_range = 9.0
	light.omni_attenuation = 1.6
	light.shadow_enabled = true
	light.position = at + Vector3(0, 0.7, 0)
	light.set_script(preload("res://scripts/flicker.gd"))
	add_child(light)
	_add_smoke(at + Vector3(0, 0.8, 0))


func _add_smoke(at: Vector3) -> void:
	var smoke := GPUParticles3D.new()
	smoke.amount = 24
	smoke.lifetime = 5.0
	smoke.position = at
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0.3, 1, 0.1)
	pm.spread = 10.0
	pm.initial_velocity_min = 0.3
	pm.initial_velocity_max = 0.6
	pm.gravity = Vector3(0.25, 0.15, 0.05)
	pm.scale_min = 1.0
	pm.scale_max = 2.2
	var curve := CurveTexture.new()
	var c := Curve.new()
	c.add_point(Vector2(0, 0.3))
	c.add_point(Vector2(1, 1.0))
	curve.curve = c
	pm.scale_curve = curve
	var grad := GradientTexture1D.new()
	var g := Gradient.new()
	g.set_color(0, Color(0.35, 0.33, 0.3, 0.35))
	g.set_color(1, Color(0.35, 0.33, 0.3, 0.0))
	grad.gradient = g
	pm.color_ramp = grad
	smoke.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(1.2, 1.2)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _soft_dot()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	quad.material = m
	smoke.draw_pass_1 = quad
	smoke.preprocess = 5.0
	add_child(smoke)


var _dot_tex: Texture2D

func _soft_dot() -> Texture2D:
	if _dot_tex:
		return _dot_tex
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 64
	t.height = 64
	_dot_tex = t
	return t


func _build_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("4a5466")
	sky_mat.sky_horizon_color = Color("b9a38a")
	sky_mat.ground_horizon_color = Color("6b5a48")
	sky_mat.ground_bottom_color = Color("2a241e")
	sky_mat.sun_angle_max = 20.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("1e1a16")
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.15
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 2.5
	env.ssil_enabled = true
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_bloom = 0.05
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.004
	env.volumetric_fog_albedo = Color("c8c2b8")
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.92
	env.adjustment_contrast = 1.08
	_env = env
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()  # nisko stojące słońce przed zachodem
	sun.light_color = Color("ffd9b0")
	sun.light_energy = 2.2
	sun.shadow_enabled = true
	sun.shadow_blur = 1.5
	sun.directional_shadow_max_distance = 60.0
	sun.light_volumetric_fog_energy = 0.6
	sun.rotation_degrees = Vector3(-34, 70, 0)
	add_child(sun)
	_sun = sun


## Iluminacja nie zna cieni rzucanych ani światła pory dnia: płaskie, równe oświetlenie,
## żeby filtr dostał czyste barwy przedmiotów. Styl malarski wraca do zachodu słońca.
func _set_lighting(illum: bool) -> void:
	_env.tonemap_mode = Environment.TONE_MAPPER_LINEAR if illum else Environment.TONE_MAPPER_AGX
	_env.tonemap_exposure = 1.0 if illum else 1.15
	_env.ssao_enabled = not illum
	_env.ssil_enabled = not illum
	_env.glow_enabled = not illum
	_env.volumetric_fog_enabled = not illum
	_env.adjustment_enabled = not illum
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR if illum else Environment.AMBIENT_SOURCE_SKY
	_env.ambient_light_color = Color(1, 1, 1)
	_env.ambient_light_energy = 0.75 if illum else 0.9
	_sun.light_color = Color(1, 1, 1) if illum else Color("ffd9b0")
	_sun.light_energy = 0.55 if illum else 2.2
	_sun.shadow_enabled = not illum
	RenderingServer.global_shader_parameter_set("illum_mode", 1.0 if illum else 0.0)
	for n in get_tree().get_nodes_in_group("drzewa_3d"):
		n.visible = not illum
	for n in get_tree().get_nodes_in_group("drzewa_iluminacja"):
		n.visible = illum


# --- postać ------------------------------------------------------------------

func _build_player(at: Vector3) -> CharacterBody3D:
	var p := CharacterBody3D.new()
	p.set_script(PlayerScript)
	p.position = Vector3(at.x, height_at(at.x, at.z) + 0.1, at.z)
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.8
	shape.shape = cap
	shape.position = Vector3(0, 0.9, 0)
	p.add_child(shape)
	# zbrojny z sulicą: model człowieka z animacjami (baza MakeHuman, CC0)
	var model := Node3D.new()
	model.name = "Model"
	model.set_script(preload("res://scripts/character.gd"))
	p.add_child(model)
	var f := Node.new()
	f.name = "Fighter"
	f.set_script(FighterScript)
	f.set("display_name", "Ty")
	p.add_child(f)
	add_child(p)
	return p


func _build_enemy(at: Vector3, title: Array) -> CharacterBody3D:
	var e := CharacterBody3D.new()
	e.set_script(EnemyScript)
	e.position = Vector3(at.x, height_at(at.x, at.z) + 0.1, at.z)
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.8
	shape.shape = cap
	shape.position = Vector3(0, 0.9, 0)
	e.add_child(shape)
	var model := Node3D.new()
	model.name = "Model"
	model.set_script(preload("res://scripts/character.gd"))
	model.set("faction", "zakon")
	e.add_child(model)
	var f := Node.new()
	f.name = "Fighter"
	f.set_script(FighterScript)
	f.set("display_name", title[0])
	f.set("name_acc", title[1])
	f.set("helmet", "salada")
	e.add_child(f)
	add_child(e)
	return e


# --- efekty ekranowe -----------------------------------------------------------

func _add_post(cam: Camera3D) -> void:
	# styl główny (filtr malarski + tusz) i eksperymentalny "iluminacja" (rękopis z XV w.);
	# F2 przełącza, --styl=iluminacja włącza od startu
	var illum := "--styl=iluminacja" in OS.get_cmdline_user_args()
	for spec in [[PaintShader, 0, "styl_malarski"], [InkShader, 1, "styl_malarski"],
			[preload("res://shaders/illumination.gdshader"), 0, "styl_iluminacja"],
			[preload("res://shaders/illumination_buildings.gdshader"), 0, "styl_iluminacja"],
			[preload("res://shaders/illumination_figures.gdshader"), 0, "styl_iluminacja"]]:
		var quad := QuadMesh.new()
		quad.size = Vector2(2, 2)
		var mat := ShaderMaterial.new()
		mat.shader = spec[0]
		mat.render_priority = spec[1]
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		mi.material_override = mat
		mi.extra_cull_margin = 16384.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.add_to_group(spec[2])
		mi.visible = (spec[2] == "styl_iluminacja") == illum
		cam.add_child(mi)
	_set_lighting(illum)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F2:
		for g in ["styl_malarski", "styl_iluminacja"]:
			for n in get_tree().get_nodes_in_group(g):
				n.visible = not n.visible
		_set_lighting(_env.tonemap_mode == Environment.TONE_MAPPER_AGX)


# --- zrzut ekranu do testów: godot --path . -- --screenshot=plik.png -------

func _process(_delta: float) -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--quit-after="):
			if Time.get_ticks_msec() > 1000 * int(arg.get_slice("=", 1)):
				get_tree().quit()
		if arg.begins_with("--screenshot="):
			var at := 12
			for a in OS.get_cmdline_user_args():
				if a.begins_with("--shot-frame="):
					at = int(a.get_slice("=", 1))
			if Engine.get_process_frames() == at:
				var img := get_viewport().get_texture().get_image()
				img.save_png(arg.get_slice("=", 1))
				get_tree().quit()
