class_name FirBuilder
## Świerk złożony jak drzewa w grach: pień z teksturą kory i gałęzie z płaszczyzn
## z teksturą igliwia (rysowaną w kodzie, z przezroczystością).

static var _needle_tex: ImageTexture


static func needle_texture() -> ImageTexture:
	if _needle_tex:
		return _needle_tex
	var w := 256
	var h := 512
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.1, 0.13, 0.08, 0.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	# gałązka główna od podstawy (dół) do czubka (góra), z bocznymi gałązkami
	var twigs := [[Vector2(w * 0.5, h - 4), Vector2(w * 0.5, 8), 1.0]]
	for i in 9:
		var y := h - 40 - i * 50.0
		for side in [-1, 1]:
			var len := (w * 0.42) * (1.0 - i / 11.0)
			twigs.append([Vector2(w * 0.5, y), Vector2(w * 0.5 + side * len, y - len * 0.55), 0.7])
	for t in twigs:
		var a: Vector2 = t[0]
		var b: Vector2 = t[1]
		var steps := int(a.distance_to(b))
		var dir := (b - a).normalized()
		var nrm := Vector2(-dir.y, dir.x)
		for s in steps:
			var p := a.lerp(b, float(s) / steps)
			_dot(img, p, 1.6 * t[2], Color(0.22, 0.16, 0.1, 1))
			if s % 3 == 0:
				for side in [-1, 1]:
					var nl: float = rng.randf_range(9.0, 16.0) * t[2]
					var nd: Vector2 = (nrm * side * 0.8 + dir * 0.6).normalized()
					var shade := rng.randf_range(0.6, 1.1)
					var col := Color(0.16 * shade, 0.24 * shade, 0.12 * shade, 1)
					for k in int(nl):
						_dot(img, p + nd * k, 0.9, col)
	img.generate_mipmaps()
	_needle_tex = ImageTexture.create_from_image(img)
	return _needle_tex


static func _dot(img: Image, p: Vector2, r: float, c: Color) -> void:
	for y in range(int(p.y - r), int(p.y + r) + 1):
		for x in range(int(p.x - r), int(p.x + r) + 1):
			if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
				if Vector2(x, y).distance_to(p) <= r:
					img.set_pixel(x, y, c)


static func build(seed: int, height: float, bark: Material) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var mesh := ArrayMesh.new()

	# pień
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.04
	trunk.bottom_radius = height * 0.022
	trunk.height = height
	trunk.radial_segments = 8
	var st := SurfaceTool.new()
	st.append_from(trunk, 0, Transform3D(Basis(), Vector3(0, height / 2, 0)))
	st.commit(mesh)
	mesh.surface_set_material(0, bark)

	# gałęzie w okółkach, coraz krótsze ku górze, opadające
	var ns := SurfaceTool.new()
	ns.begin(Mesh.PRIMITIVE_TRIANGLES)
	var y := height * 0.18
	var level := 0
	while y < height * 0.97:
		var t := (y - height * 0.18) / (height * 0.8)
		var reach: float = lerp(height * 0.28, height * 0.05, t) * rng.randf_range(0.85, 1.1)
		var count := rng.randi_range(6, 8)
		var phase := rng.randf() * TAU
		for i in count:
			var a := phase + TAU * i / count + rng.randf_range(-0.2, 0.2)
			var droop := deg_to_rad(rng.randf_range(15, 32))
			_branch(ns, Vector3(0, y, 0), a, reach, droop, rng)
		y += lerp(0.55, 0.3, t) * height / 12.0
		level += 1
	# czubek
	_branch(ns, Vector3(0, height * 0.94, 0), 0.0, height * 0.08, deg_to_rad(-80), rng)
	ns.generate_normals()
	ns.generate_tangents()
	ns.commit(mesh)
	var needles := StandardMaterial3D.new()
	needles.albedo_texture = needle_texture()
	needles.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	needles.alpha_scissor_threshold = 0.4
	needles.cull_mode = BaseMaterial3D.CULL_DISABLED
	needles.roughness = 0.9
	needles.backlight_enabled = true
	needles.backlight = Color(0.15, 0.2, 0.08)
	needles.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mesh.surface_set_material(1, needles)
	return mesh


## Gałąź z dwóch skrzyżowanych płaszczyzn: poziomej i pionowej.
static func _branch(st: SurfaceTool, base: Vector3, yaw: float, length: float, droop: float, rng: RandomNumberGenerator) -> void:
	var out := Vector3(cos(yaw), 0, sin(yaw))
	var dir := (out * cos(droop) - Vector3.UP * sin(droop)).normalized()
	var side := out.cross(Vector3.UP).normalized()
	var up := side.cross(dir).normalized()
	var width := length * 0.55
	for axis in [side, up]:
		var p0: Vector3 = base - axis * width * 0.5
		var p1: Vector3 = base + axis * width * 0.5
		var p2: Vector3 = p1 + dir * length
		var p3: Vector3 = p0 + dir * length
		# tekstura: podstawa gałązki u dołu obrazka (v = 1), czubek u góry (v = 0)
		st.set_uv(Vector2(0, 1)); st.add_vertex(p0)
		st.set_uv(Vector2(1, 1)); st.add_vertex(p1)
		st.set_uv(Vector2(1, 0)); st.add_vertex(p2)
		st.set_uv(Vector2(0, 1)); st.add_vertex(p0)
		st.set_uv(Vector2(1, 0)); st.add_vertex(p2)
		st.set_uv(Vector2(0, 0)); st.add_vertex(p3)
