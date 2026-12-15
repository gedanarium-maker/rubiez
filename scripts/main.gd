extends Node3D
## Scena testowa prototypu: wieś na pograniczu o zachodzie słońca.
## Świat składa się z tekstur i modeli CC0 (Poly Haven) oraz budynków składanych w kodzie
## według rzeczywistej konstrukcji: chałupa zrębowa kryta strzechą, bez komina (kurna).

const InkShader := preload("res://shaders/ink_outline.gdshader")
const PaintShader := preload("res://shaders/painterly.gdshader")
const GroundShader := preload("res://shaders/ground.gdshader")
const PlayerScript := preload("res://scripts/player.gd")
const CameraScript := preload("res://scripts/iso_camera.gd")

const WORLD := 64.0  # bok mapy testowej w metrach
const TEX := "res://assets/textures/"
const MOD := "res://assets/models/"

var _mats := {}
var _scenes := {}
var rng := RandomNumberGenerator.new()
var noise := FastNoiseLite.new()
var road_mask: Image


func _ready() -> void:
	rng.seed = 1408
	noise.seed = 1410
	noise.frequency = 0.035
	_build_environment()
	_build_road_mask()
	_build_terrain()
	_build_log_hut(Vector3(-4.0, 0, -4.5), 0.0)
	_build_barn(Vector3(6.5, 0, -6.0), -90.0)
	_build_yard()
	_build_forest()
	var player := _build_player(Vector3(0.6, 0, 0.2))
	var cam := Camera3D.new()
	cam.set_script(CameraScript)
	cam.target = player
	add_child(cam)
	player.camera = cam
	_add_post(cam)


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
	var r := Vector2(x, z).length()
	var village := smoothstep(11.0, 20.0, r)  # wieś stoi na wyrównanym placu
	var h := noise.get_noise_2d(x, z) * 1.6 * village + noise.get_noise_2d(x * 4.0, z * 4.0) * 0.06
	var road := _mask_at(x, z).r
	return h - road * 0.08


func _mask_at(x: float, z: float) -> Color:
	var px := int(clamp((x / WORLD + 0.5) * road_mask.get_width(), 0, road_mask.get_width() - 1))
	var pz := int(clamp((z / WORLD + 0.5) * road_mask.get_height(), 0, road_mask.get_height() - 1))
	return road_mask.get_pixel(px, pz)


func _build_road_mask() -> void:
	var n := 256
	road_mask = Image.create(n, n, false, Image.FORMAT_RGBA8)
	var road := [Vector2(1.5, -32), Vector2(2.2, -12), Vector2(1.0, 0), Vector2(2.8, 12), Vector2(1.5, 32)]
	var lane := [Vector2(1.0, 0.5), Vector2(-4.0, -0.8), Vector2(-14, 1.5), Vector2(-32, 0.5)]
	var yard := [Vector2(-3.8, -1.5), Vector2(-1.0, 2.0), Vector2(5.0, -5.5)]
	var wobble := FastNoiseLite.new()
	wobble.seed = 5
	wobble.frequency = 0.08
	for iz in n:
		for ix in n:
			var p := Vector2((ix + 0.5) / n - 0.5, (iz + 0.5) / n - 0.5) * WORLD
			var w := wobble.get_noise_2d(p.x, p.y)
			var d: float = min(_dist_poly(p, road) - 1.4, _dist_poly(p, lane) - 1.0)
			var mud := 1.0 - smoothstep(-0.3, 0.6, d + w * 0.9)
			for c in yard:
				mud = max(mud, 1.0 - smoothstep(1.5, 3.2, p.distance_to(c) + w * 1.2))
			var forest := smoothstep(15.0, 22.0, p.length() + w * 4.0)
			road_mask.set_pixel(ix, iz, Color(mud, forest, 0, 1))


func _dist_poly(p: Vector2, pts: Array) -> float:
	var best := 1e9
	for i in pts.size() - 1:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var t: float = clamp((p - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
		best = min(best, p.distance_to(a + (b - a) * t))
	return best


func _build_terrain() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(WORLD, WORLD)
	plane.subdivide_width = 160
	plane.subdivide_depth = 160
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


# --- budynki -----------------------------------------------------------------

## Chałupa zrębowa: ściany z poziomych bali łączonych na obłap, strzecha, brak komina.
func _build_log_hut(at: Vector3, yaw: float) -> void:
	var hut := Node3D.new()
	hut.position = Vector3(at.x, height_at(at.x, at.z), at.z)
	hut.rotation_degrees.y = yaw
	add_child(hut)
	var w := 6.0  # wzdłuż x
	var d := 4.4  # wzdłuż z
	var r := 0.15
	var layers := 9
	var wood := tinted("medieval_wood", 0.9, Color(0.78, 0.72, 0.64))
	var stone := pbr("rustic_stone_wall", 0.8)
	var planks := tinted("dark_wooden_planks", 0.7, Color(0.8, 0.75, 0.68))
	var thatch := tinted("thatch_roof_angled", 1.1, Color(1.15, 1.08, 0.95))

	# podmurówka z polnych kamieni
	part(box(Vector3(w + 0.3, 0.4, d + 0.3)), stone, Vector3(0, 0.0, 0), Vector3.ZERO, hut)
	var wall_h := 0.2 + layers * r * 1.8
	for i in layers:
		var y := 0.3 + r + i * r * 1.8
		var j := rng.randf_range(-0.04, 0.04)
		for side in [-1, 1]:
			# bale podłużne i poprzeczne, z wystającymi końcami na narożnikach
			part(log_mesh(r, w + 0.6 + j), wood, Vector3(0, y + (0.0 if i % 2 == 0 else r * 0.9), side * d / 2), Vector3(0, 0, 90), hut)
			part(log_mesh(r, d + 0.6 - j), wood, Vector3(side * w / 2, y + (r * 0.9 if i % 2 == 0 else 0.0), 0), Vector3(90, 0, 0), hut)
	# wnętrze zamyka bryła, żeby przez szpary nie było widać tła
	part(box(Vector3(w - 0.2, wall_h, d - 0.2)), planks, Vector3(0, wall_h / 2 + 0.2, 0), Vector3.ZERO, hut)
	# drzwi z desek i małe okienko zasuwane deską
	part(box(Vector3(1.0, 1.7, 0.12)), planks, Vector3(-1.0, 1.15, d / 2 + 0.12), Vector3.ZERO, hut)
	part(box(Vector3(1.2, 0.14, 0.2)), wood, Vector3(-1.0, 2.05, d / 2 + 0.12), Vector3.ZERO, hut)
	part(box(Vector3(0.45, 0.35, 0.1)), _dark(), Vector3(1.4, 1.45, d / 2 + 0.16), Vector3.ZERO, hut)

	# dach: stroma strzecha (ok. 50 stopni) z okapem, naczółki też kryte słomą
	var top := wall_h + 0.3
	var half := d / 2 + 0.7
	var rise := tan(deg_to_rad(50.0)) * half
	var roof := PrismMesh.new()
	roof.size = Vector3(half * 2.0, rise, w + 1.2)
	part(roof, thatch, Vector3(0, top + rise / 2 - 0.15, 0), Vector3(0, 90, 0), hut)
	# kalenica przyciśnięta żerdziami
	part(log_mesh(0.09, w + 1.3), wood, Vector3(0, top + rise + 0.12, 0), Vector3(0, 0, 90), hut)
	solid(Vector3(w + 0.5, 3.0, d + 0.5), hut.position + Vector3(0, 1.5, 0), yaw)
	_add_smoke(hut.position + Vector3(0.6, top + rise + 0.3, 0))


## Stodoła sumikowo-łątkowa: słupy z wpuszczonymi poziomymi deskami.
func _build_barn(at: Vector3, yaw: float) -> void:
	var barn := Node3D.new()
	barn.position = Vector3(at.x, height_at(at.x, at.z), at.z)
	barn.rotation_degrees.y = yaw
	add_child(barn)
	var w := 7.0
	var d := 5.0
	var h := 2.6
	var wood := tinted("medieval_wood", 0.9, Color(0.7, 0.64, 0.56))
	var planks := tinted("dark_wooden_planks", 0.6, Color(0.72, 0.66, 0.58))
	var thatch := tinted("thatch_roof_angled", 1.1, Color(0.95, 0.9, 0.84))
	part(box(Vector3(w, 0.3, d)), pbr("rustic_stone_wall", 0.8), Vector3(0, 0.0, 0), Vector3.ZERO, barn)
	part(box(Vector3(w - 0.1, h, d - 0.1)), planks, Vector3(0, h / 2 + 0.15, 0), Vector3.ZERO, barn)
	for x in [-w / 2, -w / 6, w / 6, w / 2]:
		for z in [-d / 2, d / 2]:
			part(box(Vector3(0.24, h + 0.1, 0.24)), wood, Vector3(x, h / 2 + 0.15, z), Vector3.ZERO, barn)
	for z in [-d / 2, d / 2]:
		part(box(Vector3(w + 0.3, 0.22, 0.26)), wood, Vector3(0, h + 0.2, z), Vector3.ZERO, barn)
	# wrota
	part(box(Vector3(2.2, 2.2, 0.1)), planks, Vector3(0, 1.25, d / 2 + 0.1), Vector3.ZERO, barn)
	part(box(Vector3(0.12, 2.2, 0.14)), wood, Vector3(0, 1.25, d / 2 + 0.14), Vector3.ZERO, barn)
	var top := h + 0.3
	var half := d / 2 + 0.6
	var rise := half
	var roof := PrismMesh.new()
	roof.size = Vector3(half * 2.0, rise, w + 1.0)
	part(roof, thatch, Vector3(0, top + rise / 2 - 0.15, 0), Vector3(0, 90, 0), barn)
	solid(Vector3(w + 0.4, 3.0, d + 0.4), barn.position + Vector3(0, 1.5, 0), yaw)


func _dark() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.05, 0.04, 0.03)
	m.roughness = 1.0
	return m


# --- podwórze, rekwizyty, roślinność -------------------------------------------

func _build_yard() -> void:
	# ognisko w kamiennym kręgu
	var fire_at := Vector3(-0.8, 0, 2.2)
	prop("stone_fire_pit", 0, fire_at, 20.0, 0.75)
	_add_fire(Vector3(fire_at.x, height_at(fire_at.x, fire_at.z) + 0.15, fire_at.z))
	solid(Vector3(1.0, 0.5, 1.0), Vector3(fire_at.x, 0.25, fire_at.z))
	prop("dead_tree_trunk", 0, Vector3(-2.3, 0.1, 3.0), 75.0, 0.6)
	prop("tree_stump_01", 0, Vector3(-6.0, 0, 0.6), 0.0, 0.7, Vector3(0.8, 0.5, 0.8))
	prop("wooden_axe", 0, Vector3(-6.0, 0.55, 0.6), 30.0, 1.0)
	prop("dry_branches_medium_01", 0, Vector3(-7.4, 0, 0.0), 40.0, 1.0)
	prop("dry_branches_medium_01", 1, Vector3(-7.0, 0, -1.2), 120.0, 1.0)
	# przy chałupie: beczki na deszczówkę, cebrzyk, kosz, drabina
	prop("wine_barrel_01", 0, Vector3(-0.3, 0, -1.6), 10.0, 0.9, Vector3(0.6, 0.9, 0.6))
	prop("wooden_bucket_01", 0, Vector3(0.4, 0, -1.3), 0.0, 0.9)
	prop("wicker_basket_01", 0, Vector3(-2.6, 0, -1.4), 30.0, 1.2)
	var ladder := prop("wooden_ladder", 0, Vector3(-7.3, 0, -2.0), 90.0, 1.6)
	ladder.rotation_degrees.z = -18.0
	# przy stodole: skrzynie i beczki
	prop("wooden_crate_01", 0, Vector3(3.6, 0, -3.0), 15.0, 1.0, Vector3(0.9, 0.4, 0.5))
	prop("wooden_crate_01", 1, Vector3(3.8, 0.36, -3.1), 40.0, 1.0)
	prop("wooden_barrels_01", 0, Vector3(3.2, 0, -4.4), 0.0, 1.0, Vector3(0.8, 0.9, 0.8))
	# kamienie i głazy
	prop("boulder_01", 0, Vector3(8.5, -0.1, 3.5), 40.0, 0.8, Vector3(1.0, 0.8, 1.4))
	prop("rock_moss_set_01", 0, Vector3(-15.0, 0, -9.0), 0.0, 1.0)
	# płot z żerdzi wzdłuż drogi
	var wood := tinted("medieval_wood", 1.2, Color(0.72, 0.66, 0.58))
	for i in 9:
		var p := Vector3(-11.0 + i * 1.4, 0, 4.6 + sin(i * 0.9) * 0.1)
		part(log_mesh(0.06, 1.2), wood, Vector3(p.x, height_at(p.x, p.z) + 0.55, p.z), Vector3(rng.randf_range(-4, 4), 0, rng.randf_range(-5, 5)))
	for hgt in [0.45, 0.9]:
		var mid := Vector3(-5.4, 0, 4.6)
		part(log_mesh(0.045, 11.6), wood, Vector3(mid.x, height_at(mid.x, mid.z) + hgt, mid.z), Vector3(0, 0, 90))
	solid(Vector3(11.6, 1.2, 0.3), Vector3(-5.4, 0.6, 4.6))
	# kępy trawy, paproci i krzewów poza drogą
	for i in 420:
		var p := Vector3(rng.randf_range(-24, 24), 0, rng.randf_range(-24, 24))
		if _mask_at(p.x, p.z).r > 0.25 or _near_building(p):
			continue
		var pick := rng.randf()
		if pick < 0.7:
			prop("grass_medium_01", rng.randi(), p, rng.randf() * 360.0, rng.randf_range(1.2, 2.0))
		elif pick < 0.85:
			prop("fern_02", rng.randi(), p, rng.randf() * 360.0, rng.randf_range(0.7, 1.1))
		else:
			prop("shrub_01", rng.randi(), p, rng.randf() * 360.0, rng.randf_range(0.8, 1.3))


func _near_building(p: Vector3) -> bool:
	return Rect2(-8.0, -8.0, 9.0, 7.0).has_point(Vector2(p.x, p.z)) or Rect2(2.5, -10.5, 8.0, 9.0).has_point(Vector2(p.x, p.z)) \
		or p.distance_to(Vector3(-0.8, 0, 2.2)) < 2.0


func _build_forest() -> void:
	var bark := pbr("bark_brown_02", 1.2, false)
	var variants := []
	for i in 4:
		variants.append(FirBuilder.build(100 + i, 9.0 + i * 1.6, bark))
	var young := []
	for i in 3:
		young.append(FirBuilder.build(200 + i, 2.2 + i * 0.9, bark))
	for i in 90:
		var a := rng.randf() * TAU
		var p := Vector3(cos(a), 0, sin(a)) * rng.randf_range(14.0, 30.0)
		if not _forest_ok(p):
			continue
		var t := part(variants[rng.randi() % variants.size()], null, Vector3(p.x, height_at(p.x, p.z) - 0.1, p.z), Vector3(0, rng.randf() * 360.0, 0))
		t.scale = Vector3.ONE * rng.randf_range(0.8, 1.15)
		solid(Vector3(0.5, 3.0, 0.5), t.position + Vector3(0, 1.5, 0))
	for i in 40:
		var a := rng.randf() * TAU
		var p := Vector3(cos(a), 0, sin(a)) * rng.randf_range(10.0, 18.0)
		if not _forest_ok(p) and p.x + p.z > 9.0:
			continue
		if abs(p.x - 1.5) < 3.0 or _near_building(p):
			continue
		part(young[rng.randi() % young.size()], null, Vector3(p.x, height_at(p.x, p.z) - 0.05, p.z), Vector3(0, rng.randf() * 360.0, 0))


## Drzewa nie stoją na drogach ani między kamerą a wsią (kamera patrzy od strony +x +z).
func _forest_ok(p: Vector3) -> bool:
	if abs(p.x - 1.5) < 3.5 or (abs(p.z - 0.5) < 3.0 and p.x < 0):
		return false
	return p.x + p.z < 2.0 or p.length() > 26.0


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
	env.tonemap_exposure = 1.0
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
	var model := Node3D.new()
	model.name = "Model"
	p.add_child(model)
	# Tymczasowy manekin w proporcjach człowieka: przeszywanica, nogawice, kapalin, sulica.
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color("5a6272")
	cloth.roughness = 0.95
	var hose := StandardMaterial3D.new()
	hose.albedo_color = Color("4a3a2c")
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color("b38a6c")
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color("8d8f92")
	iron.metallic = 0.85
	iron.roughness = 0.45
	var wood := pbr("medieval_wood", 3.0)
	for x in [-0.11, 0.11]:
		var leg := CapsuleMesh.new()
		leg.radius = 0.08
		leg.height = 0.92
		part(leg, hose, Vector3(x, 0.46, 0), Vector3.ZERO, model)
	var torso := CylinderMesh.new()
	torso.top_radius = 0.2
	torso.bottom_radius = 0.27
	torso.height = 0.78
	part(torso, cloth, Vector3(0, 1.22, 0), Vector3.ZERO, model)
	for x in [-0.26, 0.26]:
		var arm := CapsuleMesh.new()
		arm.radius = 0.065
		arm.height = 0.66
		part(arm, cloth, Vector3(x, 1.25, 0.02), Vector3(0, 0, sign(x) * 8.0), model)
	var head := SphereMesh.new()
	head.radius = 0.12
	head.height = 0.26
	part(head, skin, Vector3(0, 1.75, 0), Vector3.ZERO, model)
	var brim := CylinderMesh.new()
	brim.top_radius = 0.3
	brim.bottom_radius = 0.33
	brim.height = 0.025
	brim.radial_segments = 24
	part(brim, iron, Vector3(0, 1.82, 0), Vector3.ZERO, model)
	var dome := SphereMesh.new()
	dome.radius = 0.15
	dome.height = 0.3
	dome.is_hemisphere = true
	part(dome, iron, Vector3(0, 1.83, 0), Vector3.ZERO, model)
	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.018
	shaft.bottom_radius = 0.02
	shaft.height = 2.3
	part(shaft, wood, Vector3(0.33, 1.15, 0.08), Vector3.ZERO, model)
	var tip := CylinderMesh.new()
	tip.top_radius = 0.0
	tip.bottom_radius = 0.035
	tip.height = 0.32
	tip.radial_segments = 4
	part(tip, iron, Vector3(0.33, 2.45, 0.08), Vector3.ZERO, model)
	add_child(p)
	return p


# --- efekty ekranowe -----------------------------------------------------------

func _add_post(cam: Camera3D) -> void:
	for spec in [[PaintShader, 0], [InkShader, 1]]:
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
		cam.add_child(mi)


# --- zrzut ekranu do testów: godot --path . -- --screenshot=plik.png -------

func _process(_delta: float) -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			if Engine.get_process_frames() == 12:
				var img := get_viewport().get_texture().get_image()
				img.save_png(arg.get_slice("=", 1))
				get_tree().quit()
