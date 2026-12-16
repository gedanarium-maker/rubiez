class_name Village
extends RefCounted
## Wieś kaszubska ok. 1461, owalnica: zagrody wokół owalnego nawsia ze stawem i kościołem,
## karczma przy drodze na południe, kuźnia na północnym skraju, za stodołami pasy pól
## (trójpolówka: zaorane pod ozimine, ściernisko po życie ze snopkami, ugór), dalej las.
## Jedna zagroda spalona przez najemników zakonu: wojna przyszła tu przed graczem.
##
## Układ: x na wschód, z na południe. Kamera patrzy z południowego wschodu.

const OVAL_A := 16.0  # półoś nawsia w kierunku x
const OVAL_B := 30.0  # półoś w kierunku z
const POND := Vector2(0.0, -8.0)
const POND_R := Vector2(5.5, 7.0)
const WATER_Y := -0.45
const FIELD_X := 42.0  # od tej odległości od osi zaczynają się pola
const FOREST_R := 70.0

var m: Node3D  # main.gd: pomocnicze funkcje part(), box(), prop(), solid() ...
var rng := RandomNumberGenerator.new()
var blocked: Array[Rect2] = []  # miejsca zajęte przez budynki (bez trawy i drzew)
var roads: Array = []  # polilinie dróg [punkty, szerokość]
var yards: Array = []  # [środek, promień] klepiska i podwórza
var gardens: Array[Rect2] = []
var scorched: Array = []  # [środek, promień] pogorzelisko
var strips: Array = []  # [Rect2, typ] pasy pól: 0 zaorane, 0.5 ściernisko, 1 ugór

# zagrody: [pozycja chałupy, strona (+1 wschód, -1 zachód), rodzaj]
var farms := [
	[Vector2(22, -24), 1, "spalona"], [Vector2(25, -8), 1, ""], [Vector2(25, 8), 1, ""], [Vector2(22, 24), 1, ""],
	[Vector2(-22, -24), -1, ""], [Vector2(-25, -8), -1, ""], [Vector2(-25, 8), -1, "soltys"], [Vector2(-22, 24), -1, ""],
]


func _init(main: Node3D) -> void:
	m = main
	rng.seed = 1461
	_plan()


# --- plan: drogi, podwórza, pola (potrzebne przed terenem) ---------------------

func _plan() -> void:
	var oval := []
	for i in 49:
		var a := i / 48.0 * TAU
		oval.append(Vector2(cos(a) * (OVAL_A + 1.2), sin(a) * (OVAL_B + 1.2)))
	roads.append([oval, 2.2])
	roads.append([[Vector2(0, -31), Vector2(-3, -48), Vector2(-7, -62), Vector2(-6, -80)], 2.0])  # na Żarnowiec
	roads.append([[Vector2(0, 31), Vector2(4, 44), Vector2(3, 60), Vector2(6, 80)], 2.0])  # na Gdańsk
	roads.append([[Vector2(-17, 0), Vector2(-30, 1), Vector2(-42, 0.5), Vector2(-72, 2)], 1.3])  # miedza w pola
	roads.append([[Vector2(17, 0), Vector2(30, -0.5), Vector2(42, 0), Vector2(72, -3)], 1.3])
	for f in farms:
		var p: Vector2 = f[0]
		var s: int = f[1]
		yards.append([p + Vector2(s * 5.5, 0), 4.5])
		gardens.append(Rect2(p.x + s * 9.0 - (6.0 if s < 0 else 0.0), p.y + 2.5, 6.0, 3.5))
	yards.append([Vector2(4, 40), 5.0])  # przed karczmą
	yards.append([Vector2(-6, -40), 4.0])  # przed kuźnią
	scorched.append([Vector2(22, -24), 5.5])
	# pasy pól po obu stronach wsi, każdy ok. 6 m szerokości i kilkadziesiąt długości
	var types := [0.0, 0.5, 0.5, 1.0, 0.0, 0.5, 1.0, 0.0, 0.5, 0.0, 1.0, 0.5]
	var k := 0
	for side in [-1, 1]:
		var z := -40.0
		while z < 40.0:
			var wdt := rng.randf_range(5.0, 7.5)
			var x0 := FIELD_X if side > 0 else -FIELD_X - 24.0
			strips.append([Rect2(x0, z, 24.0, wdt - 0.6), types[k % types.size()]])
			k += 1
			z += wdt


## Maska terenu: R błoto (drogi, podwórza), G ściółka leśna, B pole, A rodzaj pola.
func paint_mask(n: int, world: float) -> Image:
	var mud := PackedFloat32Array()
	mud.resize(n * n)
	var px := n / world
	# drogi: stemplujemy koła wzdłuż polilinii
	for r in roads:
		var pts: Array = r[0]
		var half: float = r[1]
		for i in pts.size() - 1:
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var steps := int(a.distance_to(b) / 0.3) + 1
			for s in steps + 1:
				_stamp(mud, n, world, a.lerp(b, float(s) / steps), half, px)
	for y in yards:
		_stamp(mud, n, world, y[0], y[1], px, 0.85)
	for s in scorched:
		_stamp(mud, n, world, s[0], s[1], px, 1.0)
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var wobble := FastNoiseLite.new()
	wobble.seed = 5
	wobble.frequency = 0.08
	for iz in n:
		for ix in n:
			var p := Vector2((ix + 0.5) / n - 0.5, (iz + 0.5) / n - 0.5) * world
			var w := wobble.get_noise_2d(p.x, p.y)
			var mu := clampf(mud[iz * n + ix] + w * 0.25, 0.0, 1.0)
			for g in gardens:
				if g.grow(0.2).has_point(p):
					mu = max(mu, 0.75)
			var forest := smoothstep(FOREST_R - 6.0, FOREST_R + 2.0, _forest_dist(p) + w * 5.0)
			var field := 0.0
			var ftype := 0.0
			for st in strips:
				var rect: Rect2 = st[0]
				if rect.has_point(p):
					field = clampf(_rect_inside(rect, p) / 0.8, 0.0, 1.0)
					ftype = st[1]
			img.set_pixel(ix, iz, Color(mu, forest, field * (1.0 - forest), ftype))
	return img


func _stamp(buf: PackedFloat32Array, n: int, world: float, c: Vector2, radius: float, px: float, strength := 1.0) -> void:
	var cx := (c.x / world + 0.5) * n
	var cz := (c.y / world + 0.5) * n
	var rp := radius * px + 2.0
	for iz in range(int(cz - rp), int(cz + rp) + 1):
		for ix in range(int(cx - rp), int(cx + rp) + 1):
			if ix < 0 or iz < 0 or ix >= n or iz >= n:
				continue
			var d := Vector2(ix + 0.5 - cx, iz + 0.5 - cz).length() / px
			var v := (1.0 - smoothstep(radius - 0.6, radius + 0.4, d)) * strength
			var i := iz * n + ix
			if v > buf[i]:
				buf[i] = v


func _rect_inside(r: Rect2, p: Vector2) -> float:
	return min(min(p.x - r.position.x, r.end.x - p.x), min(p.y - r.position.y, r.end.y - p.y))


## odległość "leśna": las otacza polanę wsi, nieco wydłużoną wzdłuż drogi
func _forest_dist(p: Vector2) -> float:
	return Vector2(p.x, p.y * 0.85).length()


## wysokość terenu: płasko we wsi, łagodne pagórki dalej, niecka stawu
func height(x: float, z: float, noise: FastNoiseLite) -> float:
	var r := _forest_dist(Vector2(x, z))
	var hills := smoothstep(34.0, 64.0, r)
	var h := noise.get_noise_2d(x, z) * 2.2 * hills + noise.get_noise_2d(x * 4.0, z * 4.0) * 0.06
	var pd := Vector2((x - POND.x) / POND_R.x, (z - POND.y) / POND_R.y).length()
	h -= 1.3 * (1.0 - smoothstep(0.55, 1.15, pd))
	return h


func in_pond(p: Vector2, margin := 0.0) -> bool:
	return Vector2((p.x - POND.x) / (POND_R.x + margin), (p.y - POND.y) / (POND_R.y + margin)).length() < 1.0


# --- budowa --------------------------------------------------------------------

func build() -> void:
	_build_pond()
	_build_church(Vector2(0, 12))
	for i in farms.size():
		_build_farm(i)
	_build_tavern(Vector2(10, 40))
	_build_smithy(Vector2(-12, -41))
	_wayside_cross(Vector2(-5.0, -53))
	_wayside_cross(Vector2(6.5, 53))
	_build_fields()
	_build_forest()
	_scatter_plants()


func _block(center: Vector2, size: Vector2) -> void:
	blocked.append(Rect2(center - size / 2.0, size))


func _is_blocked(p: Vector2, margin := 0.0) -> bool:
	for b in blocked:
		if b.grow(margin).has_point(p):
			return true
	return false


func _at(p: Vector2, dy := 0.0) -> Vector3:
	return Vector3(p.x, m.height_at(p.x, p.y) + dy, p.y)


func _wood(tint := Color(0.78, 0.72, 0.64), s := 0.9) -> Material:
	return bmat("medieval_wood", s, tint)


## materiał budynku z prześwitem nad graczem (shaders/building.gdshader)
var _bmats := {}
func bmat(tex: String, s: float, tint := Color(1, 1, 1), normal := 1.0, roof := false) -> ShaderMaterial:
	var key := "%s|%s|%s|%s|%s" % [tex, s, tint, normal, roof]
	if _bmats.has(key):
		return _bmats[key]
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://shaders/building.gdshader")
	sm.set_shader_parameter("albedo_tex", load(m.TEX + tex + "/albedo.jpg"))
	sm.set_shader_parameter("normal_tex", load(m.TEX + tex + "/normal.jpg"))
	sm.set_shader_parameter("rough_tex", load(m.TEX + tex + "/rough.jpg"))
	sm.set_shader_parameter("tint", tint)
	sm.set_shader_parameter("scale", s)
	sm.set_shader_parameter("normal_strength", normal)
	# odpowiednik malowany (tryb iluminacji)
	var ilu := {"medieval_wood": ["ilu_drewno", 0.45], "dark_wooden_planks": ["ilu_deski", 0.55],
		"thatch_roof_angled": ["ilu_strzecha", 0.5], "rustic_stone_wall": ["ilu_kamien", 0.6]}
	var pick: Array = ilu.get(tex, ["ilu_drewno", 0.45])
	if roof and tex == "dark_wooden_planks":
		pick = ["ilu_gont", 0.7]
	sm.set_shader_parameter("ilu_tex", load("res://assets/textures/iluminacja/%s.png" % pick[0]))
	sm.set_shader_parameter("ilu_scale", pick[1])
	sm.set_shader_parameter("mapping", 1 if roof else 0)
	var dark := tint.get_luminance() < 0.3
	sm.set_shader_parameter("ilu_tint", tint * 1.2 if dark else Color(1, 1, 1))
	_bmats[key] = sm
	return sm


## Budynek zrębowy: bale na obłap, podmurówka z polnych kamieni, dach dwuspadowy.
## w wzdłuż lokalnego x (kalenica), d wzdłuż z; drzwi w ścianie +z.
func log_building(at: Vector2, yaw: float, w: float, d: float, layers: int, roof_mat: Material,
		roof_deg := 50.0, smoke := true, char := false) -> Node3D:
	var b := Node3D.new()
	b.position = _at(at)
	b.rotation_degrees.y = yaw
	m.add_child(b)
	var r := 0.15
	var wood := _wood(Color(0.16, 0.13, 0.11) if char else Color(rng.randf_range(0.7, 0.82), 0.7, 0.62))
	var stone := bmat("rustic_stone_wall", 0.8)
	var planks := bmat("dark_wooden_planks", 0.7, Color(0.8, 0.75, 0.68))
	m.part(m.box(Vector3(w + 0.3, 0.4, d + 0.3)), stone, Vector3(0, 0.0, 0), Vector3.ZERO, b)
	var wall_h := 0.2 + layers * r * 1.8
	for i in layers:
		var y := 0.3 + r + i * r * 1.8
		var j := rng.randf_range(-0.04, 0.04)
		for side in [-1, 1]:
			m.part(m.log_mesh(r, w + 0.6 + j), wood, Vector3(0, y + (0.0 if i % 2 == 0 else r * 0.9), side * d / 2), Vector3(0, 0, 90), b)
			m.part(m.log_mesh(r, d + 0.6 - j), wood, Vector3(side * w / 2, y + (r * 0.9 if i % 2 == 0 else 0.0), 0), Vector3(90, 0, 0), b)
	if char:
		# popiół i węgle na podmurówce
		var soot := StandardMaterial3D.new()
		soot.albedo_color = Color(0.05, 0.045, 0.04)
		soot.roughness = 1.0
		m.part(m.box(Vector3(w + 0.32, 0.03, d + 0.32)), soot, Vector3(0, 0.205, 0), Vector3.ZERO, b)
		return b
	m.part(m.box(Vector3(w - 0.2, wall_h, d - 0.2)), planks, Vector3(0, wall_h / 2 + 0.2, 0), Vector3.ZERO, b)
	m.part(m.box(Vector3(1.0, 1.7, 0.12)), planks, Vector3(-w * 0.18, 1.15, d / 2 + 0.12), Vector3.ZERO, b)
	m.part(m.box(Vector3(1.2, 0.14, 0.2)), wood, Vector3(-w * 0.18, 2.05, d / 2 + 0.12), Vector3.ZERO, b)
	m.part(m.box(Vector3(0.45, 0.35, 0.1)), m._dark(), Vector3(w * 0.25, 1.45, d / 2 + 0.16), Vector3.ZERO, b)
	var top := wall_h + 0.3
	var half := d / 2 + 0.7
	var rise := tan(deg_to_rad(roof_deg)) * half
	var roof := PrismMesh.new()
	roof.size = Vector3(half * 2.0, rise, w + 1.2)
	m.part(roof, roof_mat, Vector3(0, top + rise / 2 - 0.15, 0), Vector3(0, 90, 0), b)
	# grubość strzechy (ok. 30 cm) widoczna na okapie i szczytach
	var under := PrismMesh.new()
	under.size = Vector3(half * 2.0 + 0.3, rise + 0.2, w + 1.35)
	m.part(under, roof_mat, Vector3(0, top + rise / 2 - 0.45, 0), Vector3(0, 90, 0), b)
	m.part(m.log_mesh(0.09, w + 1.3), wood, Vector3(0, top + rise + 0.12, 0), Vector3(0, 0, 90), b)
	# kalenica strzechy dociśnięta parami skrzyżowanych żerdzi (koźlin)
	var n_pairs := int(w / 1.2)
	for i in n_pairs + 1:
		var x := -w / 2 + i * (w / n_pairs)
		for sgn in [-1, 1]:
			var rider: MeshInstance3D = m.part(m.log_mesh(0.04, 1.3), wood, Vector3(x, top + rise - 0.05, 0), Vector3(0, 0, 0), b)
			rider.rotation_degrees = Vector3(sgn * 40.0, 0, 0)
	m.solid(Vector3(w + 0.5, 3.0, d + 0.5), b.position + Vector3(0, 1.5, 0), yaw)
	var size := Vector2(w + 1.5, d + 1.5) if int(abs(yaw)) % 180 == 0 else Vector2(d + 1.5, w + 1.5)
	_block(at, size)
	if smoke:
		# chałupa kurna: dym uchodzi przez strzechę, nie kominem
		m._add_smoke(b.position + Vector3(0.6, top + rise + 0.3, 0))
	return b


func thatch(tint := Color(1.2, 1.02, 0.78)) -> Material:
	return bmat("thatch_roof_angled", 1.6, tint, 2.2, true)


func shingles() -> Material:
	# gont: dachówki z łupanego drewna, szarzejące z wiekiem
	return bmat("dark_wooden_planks", 1.6, Color(0.62, 0.6, 0.58), 1.5, true)


func barn(at: Vector2, yaw: float, w := 7.0, d := 5.0) -> void:
	var b := Node3D.new()
	b.position = _at(at)
	b.rotation_degrees.y = yaw
	m.add_child(b)
	var h := 2.6
	var wood := _wood(Color(0.7, 0.64, 0.56))
	var planks := bmat("dark_wooden_planks", 0.6, Color(0.72, 0.66, 0.58))
	m.part(m.box(Vector3(w, 0.3, d)), bmat("rustic_stone_wall", 0.8), Vector3.ZERO, Vector3.ZERO, b)
	m.part(m.box(Vector3(w - 0.1, h, d - 0.1)), planks, Vector3(0, h / 2 + 0.15, 0), Vector3.ZERO, b)
	for x in [-w / 2, -w / 6, w / 6, w / 2]:
		for z in [-d / 2, d / 2]:
			m.part(m.box(Vector3(0.24, h + 0.1, 0.24)), wood, Vector3(x, h / 2 + 0.15, z), Vector3.ZERO, b)
	for z in [-d / 2, d / 2]:
		m.part(m.box(Vector3(w + 0.3, 0.22, 0.26)), wood, Vector3(0, h + 0.2, z), Vector3.ZERO, b)
	m.part(m.box(Vector3(2.2, 2.2, 0.1)), planks, Vector3(0, 1.25, d / 2 + 0.1), Vector3.ZERO, b)
	m.part(m.box(Vector3(0.12, 2.2, 0.14)), wood, Vector3(0, 1.25, d / 2 + 0.14), Vector3.ZERO, b)
	var top := h + 0.3
	var half := d / 2 + 0.6
	var roof := PrismMesh.new()
	roof.size = Vector3(half * 2.0, half, w + 1.0)
	m.part(roof, thatch(Color(1.05, 0.92, 0.74)), Vector3(0, top + half / 2 - 0.15, 0), Vector3(0, 90, 0), b)
	m.solid(Vector3(w + 0.4, 3.0, d + 0.4), b.position + Vector3(0, 1.5, 0), yaw)
	_block(at, Vector2(d + 1.5, w + 1.5) if int(abs(yaw)) % 180 == 90 else Vector2(w + 1.5, d + 1.5))


## Płot z żerdzi: słupki co ok. 2 m, dwie żerdzie
func fence(pts: Array, gap_at := -1) -> void:
	var wood := _wood(Color(0.66, 0.6, 0.52), 1.2)
	for i in pts.size() - 1:
		if i == gap_at:
			continue
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var len := a.distance_to(b)
		var n := maxi(1, int(len / 2.0))
		for k in n + 1:
			var p := a.lerp(b, float(k) / n)
			m.part(m.log_mesh(0.06, 1.25), wood, _at(p, 0.55), Vector3(rng.randf_range(-4, 4), 0, rng.randf_range(-5, 5)))
		var mid := (a + b) / 2.0
		var yaw := rad_to_deg(atan2(b.x - a.x, b.y - a.y))
		for hgt in [0.45, 0.9]:
			var rail: MeshInstance3D = m.part(m.log_mesh(0.045, len + 0.2), wood, _at(mid, hgt), Vector3(90, yaw, 0))
			rail.rotation_degrees = Vector3(90, 0, 0)
			rail.rotate_y(deg_to_rad(yaw))
		m.solid(Vector3(0.3, 1.2, len), _at(mid, 0.6), yaw)


## Studnia z żurawiem: cembrowina z bali, słup z widłami, długa tyka z wiadrem
func well(at: Vector2, yaw: float) -> void:
	var wood := _wood(Color(0.68, 0.62, 0.54))
	var base := _at(at)
	var root := Node3D.new()
	root.position = base
	root.rotation_degrees.y = yaw
	m.add_child(root)
	for i in 4:
		for side in [-1, 1]:
			m.part(m.log_mesh(0.11, 1.5), wood, Vector3(0, 0.12 + i * 0.2, side * 0.65), Vector3(0, 0, 90), root)
			m.part(m.log_mesh(0.11, 1.5), wood, Vector3(side * 0.65, 0.22 + i * 0.2, 0), Vector3(90, 0, 0), root)
	var water := StandardMaterial3D.new()
	water.albedo_color = Color(0.02, 0.03, 0.03)
	water.roughness = 0.05
	m.part(m.box(Vector3(1.1, 0.05, 1.1)), water, Vector3(0, 0.6, 0), Vector3.ZERO, root)
	# słup żurawia stoi z boku, tyka przechylona ku studni
	m.part(m.log_mesh(0.13, 3.4), wood, Vector3(2.6, 1.7, 0), Vector3.ZERO, root)
	var pole: MeshInstance3D = m.part(m.log_mesh(0.07, 7.0), wood, Vector3(2.6, 3.4, 0), Vector3(0, 0, 0), root)
	pole.rotation_degrees = Vector3(0, 0, 90 - 24)
	# ciężarek (kamień) na krótszym końcu i drążek z wiadrem na dłuższym
	var tip := Vector3(2.6, 3.4, 0) + Vector3(-cos(deg_to_rad(24)), sin(deg_to_rad(24)), 0) * 3.4
	m.part(m.log_mesh(0.025, tip.y - 0.9), wood, Vector3(tip.x, (tip.y + 0.9) / 2.0, 0), Vector3.ZERO, root)
	var bucket: Node3D = m.prop("wooden_bucket_01", 0, Vector3.ZERO, 0.0, 0.8)
	bucket.reparent(root, false)
	bucket.position = Vector3(tip.x, 0.75, 0)
	var stone_end := Vector3(2.6, 3.4, 0) - Vector3(-cos(deg_to_rad(24)), sin(deg_to_rad(24)), 0) * 3.2
	var stone := SphereMesh.new()
	stone.radius = 0.25
	stone.height = 0.4
	m.part(stone, m.pbr("rustic_stone_wall", 1.5), stone_end, Vector3.ZERO, root)
	m.solid(Vector3(1.6, 1.0, 1.6), base + Vector3(0, 0.5, 0), yaw)
	_block(at, Vector2(2.5, 2.5))


## Stóg siana na żerdzi
func haystack(at: Vector2, s := 1.0) -> void:
	var c := CylinderMesh.new()
	c.top_radius = 0.25 * s
	c.bottom_radius = 1.7 * s
	c.height = 3.0 * s
	c.radial_segments = 14
	var mat := thatch(Color(1.25, 1.1, 0.8))
	m.part(c, mat, _at(at, 1.5 * s - 0.1), Vector3(0, rng.randf() * 360, rng.randf_range(-3, 3)))
	m.part(m.log_mesh(0.05, 4.2 * s), _wood(), _at(at, 2.0 * s), Vector3.ZERO)
	m.solid(Vector3(2.6 * s, 2.5, 2.6 * s), _at(at, 1.25))
	_block(at, Vector2(3.5, 3.5) * s)


## Sąg drewna na opał pod ścianą
func woodpile(at: Vector2, yaw: float) -> void:
	var root := Node3D.new()
	root.position = _at(at)
	root.rotation_degrees.y = yaw
	m.add_child(root)
	var wood := _wood(Color(0.85, 0.75, 0.62), 2.0)
	for row in 4:
		for i in 7 - row % 2:
			m.part(m.log_mesh(0.1, 1.0), wood, Vector3(-1.2 + i * 0.4 + (row % 2) * 0.2, 0.1 + row * 0.18, 0), Vector3(90, 0, 0), root)
	m.solid(Vector3(3.0, 0.8, 1.1), root.position + Vector3(0, 0.4, 0), yaw)


func _build_farm(idx: int) -> void:
	var hut_at: Vector2 = farms[idx][0]
	var side: int = farms[idx][1]
	var kind: String = farms[idx][2]
	var yard_at := hut_at + Vector2(side * 5.5, 0)
	var barn_at := hut_at + Vector2(side * 11.0, 0)
	var hut_yaw := 0.0 if side > 0 else 180.0
	match kind:
		"spalona":
			_burned_hut(hut_at)
		"soltys":
			log_building(hut_at, hut_yaw, 8.0, 5.0, 10, thatch())
		_:
			log_building(hut_at, hut_yaw, 6.0 + rng.randf_range(-0.4, 0.6), 4.4, 9, thatch(Color(rng.randf_range(1.1, 1.25), 1.0, 0.75)))
	barn(barn_at, -90.0 if side > 0 else 90.0, 7.0 if kind != "soltys" else 9.0)
	well(yard_at + Vector2(side * -0.5, 4.2), 90.0 * side)
	woodpile(hut_at + Vector2(0, -3.4), 0.0)
	if rng.randf() < 0.7 or kind == "soltys":
		haystack(barn_at + Vector2(side * 1.0, -6.5), rng.randf_range(0.8, 1.0))
	# rekwizyty na podwórzu
	m.prop("wooden_bucket_01", 0, Vector3(yard_at.x + rng.randf_range(-1, 1), 0, yard_at.y - 2.0), rng.randf() * 360, 0.9)
	if kind != "spalona":
		m.prop("wicker_basket_01", 0, Vector3(hut_at.x - 2.5, 0, hut_at.y + 2.8), rng.randf() * 360, 1.1)
		m.prop("wine_barrel_01", 0, Vector3(hut_at.x + 2.6, 0, hut_at.y + 2.9), 10.0, 0.85, Vector3(0.6, 0.9, 0.6))
	else:
		m.prop("wooden_crate_01", 1, Vector3(yard_at.x, 0, yard_at.y + 1.5), 70.0, 1.0)
	# płot zagrody z bramą od strony nawsia
	var x0 := hut_at.x - side * 4.5
	var x1 := barn_at.x + side * 3.6
	var z0 := hut_at.y - 6.2
	var z1 := hut_at.y + 6.2
	fence([Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1)])
	fence([Vector2(x0, z1), Vector2(x0, hut_at.y + 3.2)])
	fence([Vector2(x0, hut_at.y - 3.2), Vector2(x0, z0)])
	# ogród warzywny (kapusta, rzepa, len) za płotem z grządkami
	var g: Rect2 = gardens[idx]
	for i in 5:
		var row_z := g.position.y + 0.4 + i * 0.65
		var row := BoxMesh.new()
		row.size = Vector3(g.size.x - 0.6, 0.12, 0.35)
		m.part(row, m.pbr("brown_mud_02", 1.5), _at(Vector2(g.get_center().x, row_z), 0.0))


func _burned_hut(at: Vector2) -> void:
	# pogorzelisko: osmalone dolne wieńce, przewrócone bale, kłęby dymu
	log_building(at, 0.0, 6.0, 4.4, 3, null, 50.0, false, true)
	var charm := _wood(Color(0.13, 0.11, 0.1))
	for i in 7:
		var p := at + Vector2(rng.randf_range(-4, 4), rng.randf_range(-3.5, 3.5))
		m.part(m.log_mesh(0.14, rng.randf_range(2.0, 4.5)), charm, _at(p, 0.15),
			Vector3(rng.randf_range(80, 100), rng.randf() * 180, rng.randf_range(-10, 10)))
	for p in [Vector2(-2.9, -2.1), Vector2(2.9, 2.1)]:
		m.part(m.log_mesh(0.13, 2.8), charm, _at(at + p, 1.2), Vector3(rng.randf_range(-15, 15), 0, rng.randf_range(10, 25)))
	# zgliszcza: popiół i węgle na ziemi, poszarpany brzeg z maski szumu
	var ash := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D n : repeat_enable;
void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float k = texture(n, UV * 1.5).r;
	ALBEDO = vec3(0.06, 0.055, 0.05) * (0.7 + 0.6 * k);
	ROUGHNESS = 1.0;
	ALPHA = 1.0 - r + (k - 0.5) * 0.9;
	ALPHA_SCISSOR_THRESHOLD = 0.2;
}
"""
	ash.shader = sh
	var edge := NoiseTexture2D.new()
	edge.seamless = true
	var en := FastNoiseLite.new()
	en.frequency = 0.03
	edge.noise = en
	ash.set_shader_parameter("n", edge)
	var plane := PlaneMesh.new()
	plane.size = Vector2(11, 10)
	m.part(plane, ash, _at(at, 0.04))
	m._add_smoke(_at(at, 0.6))
	var ember := OmniLight3D.new()
	ember.light_color = Color("ff5a20")
	ember.light_energy = 1.2
	ember.omni_range = 3.5
	ember.position = _at(at, 0.4)
	ember.set_script(preload("res://scripts/flicker.gd"))
	m.add_child(ember)
	m.solid(Vector3(6.5, 1.2, 5.0), _at(at, 0.6))
	_block(at, Vector2(7.5, 6.0))


## Kościół drewniany: nawa zrębowa, węższe prezbiterium od wschodu, osobna dzwonnica
## na słupach, cmentarz przykościelny w płocie.
func _build_church(at: Vector2) -> void:
	log_building(at, 0.0, 11.0, 7.0, 13, shingles(), 55.0, false)
	log_building(at + Vector2(7.6, 0), 0.0, 4.2, 5.0, 12, shingles(), 55.0, false)
	var wood := _wood(Color(0.6, 0.55, 0.5))
	# krzyż na kalenicy od zachodu
	var top := 0.5 + 13 * 0.27 + tan(deg_to_rad(55.0)) * 4.2
	m.part(m.box(Vector3(0.12, 1.4, 0.12)), wood, _at(at + Vector2(-5.0, 0), top + 0.6))
	m.part(m.box(Vector3(0.12, 0.12, 0.8)), wood, _at(at + Vector2(-5.0, 0), top + 0.95))
	# dzwonnica: cztery słupy z zastrzałami, izba dzwonów z desek, dach namiotowy
	var bt := at + Vector2(-9.5, -1.0)
	var planks := bmat("dark_wooden_planks", 0.7, Color(0.7, 0.66, 0.6))
	for dx in [-1.4, 1.4]:
		for dz in [-1.4, 1.4]:
			var post: MeshInstance3D = m.part(m.box(Vector3(0.28, 7.5, 0.28)), wood, _at(bt + Vector2(dx, dz), 3.6))
			post.rotation_degrees = Vector3(-dz * 2.0, 0, dx * 2.0)
	m.part(m.box(Vector3(3.4, 2.2, 3.4)), planks, _at(bt, 6.6))
	var spire := CylinderMesh.new()
	spire.top_radius = 0.0
	spire.bottom_radius = 2.8
	spire.height = 3.6
	spire.radial_segments = 4
	m.part(spire, shingles(), _at(bt, 9.5), Vector3(0, 45, 0))
	for dz in [-1.0, 1.0]:
		var brace: MeshInstance3D = m.part(m.box(Vector3(0.16, 4.0, 0.16)), wood, _at(bt + Vector2(0, dz * 1.4), 2.5))
		brace.rotation_degrees = Vector3(0, 0, 38)
	m.solid(Vector3(3.2, 4.0, 3.2), _at(bt, 2.0))
	_block(bt, Vector2(4, 4))
	# cmentarz: płot i drewniane krzyże z mogiłami, wokół kościoła
	var c0 := at + Vector2(-12.0, -7.0)
	var c1 := at + Vector2(11.0, 9.0)
	fence([Vector2(c0.x, c0.y), Vector2(c1.x, c0.y), Vector2(c1.x, c1.y)])
	fence([Vector2(c0.x, c1.y), Vector2(c0.x, c0.y)])
	fence([Vector2(c1.x, c1.y), Vector2(at.x + 1.5, c1.y)])
	fence([Vector2(at.x - 1.5, c1.y), Vector2(c0.x, c1.y)])
	var earth: StandardMaterial3D = m.tinted("brown_mud_02", 1.5, Color(0.55, 0.45, 0.38))
	var placed := 0
	var tries := 0
	while placed < 16 and tries < 300:
		tries += 1
		var p := Vector2(rng.randf_range(c0.x + 1.0, c1.x - 1.0), rng.randf_range(c0.y + 1.0, c1.y - 1.6))
		var rel := p - at
		if rel.x > -6.5 and rel.x < 10.5 and abs(rel.y) < 4.6:
			continue  # kościół
		if p.distance_to(bt) < 3.2 or abs(rel.x) < 1.6 and rel.y > 4.0:
			continue  # dzwonnica i ścieżka do drzwi
		placed += 1
		var yaw := rng.randf_range(-6, 6)
		var tilt := Vector3(rng.randf_range(-6, 6), yaw, rng.randf_range(-6, 6))
		m.part(m.box(Vector3(0.09, 1.1, 0.09)), wood, _at(p, 0.5), tilt)
		m.part(m.box(Vector3(0.55, 0.08, 0.08)), wood, _at(p, 0.78), tilt)
		var mound := SphereMesh.new()
		mound.radius = 0.4
		mound.height = 0.22
		var mi: MeshInstance3D = m.part(mound, earth, _at(p + Vector2(0, 0.85), 0.0))
		mi.scale = Vector3(1.0, 1.0, 2.2)


func _build_tavern(at: Vector2) -> void:
	# karczma przy trakcie: większa izba, zajazd dla wozów, ławy i beczki przed wejściem
	log_building(at, 90.0, 10.0, 6.0, 10, thatch(Color(1.05, 1.0, 0.9)), 48.0, true)
	for i in 3:
		m.prop("wine_barrel_01", 0, Vector3(at.x - 4.2, 0, at.y - 2.0 + i * 0.75), rng.randf() * 360, 0.9, Vector3(0.6, 0.9, 0.6))
	m.prop("wooden_barrels_01", 0, Vector3(at.x - 4.4, 0, at.y + 3.4), 20.0, 1.0, Vector3(0.8, 0.9, 0.8))
	var bench := _wood(Color(0.6, 0.52, 0.44), 1.2)
	for dz in [-1.0, 1.4]:
		m.part(m.box(Vector3(0.45, 0.08, 2.0)), bench, _at(at + Vector2(-4.8, dz), 0.45))
		for e in [-0.8, 0.8]:
			m.part(m.box(Vector3(0.08, 0.45, 0.08)), bench, _at(at + Vector2(-4.8, dz + e), 0.22))
	# szyld: wiecha z gałęzi świerka nad wejściem, znak karczmy
	var sign := SphereMesh.new()
	sign.radius = 0.35
	sign.height = 0.6
	var green := StandardMaterial3D.new()
	green.albedo_color = Color(0.12, 0.2, 0.1)
	green.roughness = 1.0
	m.part(sign, green, _at(at + Vector2(-3.6, -1.2), 2.6))
	m.part(m.log_mesh(0.03, 1.2), bench, _at(at + Vector2(-3.4, -1.2), 2.9), Vector3(0, 0, 90))


func _build_smithy(at: Vector2) -> void:
	# kuźnia na skraju wsi (ogień z dala od strzech): mała izba i otwarta wiata z paleniskiem
	log_building(at, 0.0, 4.5, 4.0, 8, shingles(), 40.0, false)
	var wood := _wood(Color(0.55, 0.5, 0.45))
	var shed := at + Vector2(0, 4.2)
	for dx in [-2.0, 2.0]:
		m.part(m.box(Vector3(0.22, 2.4, 0.22)), wood, _at(shed + Vector2(dx, 1.6), 1.2))
	var roof: MeshInstance3D = m.part(m.box(Vector3(4.8, 0.12, 4.0)), shingles(), _at(shed, 2.6))
	roof.rotation_degrees = Vector3(-14, 0, 0)
	var forge_at := shed + Vector2(-1.0, -0.6)
	m.part(m.box(Vector3(1.4, 0.8, 1.2)), m.pbr("rustic_stone_wall", 1.2), _at(forge_at, 0.4))
	m._add_fire(_at(forge_at, 0.85))
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.18, 0.18, 0.19)
	iron.metallic = 0.9
	iron.roughness = 0.45
	m.prop("tree_stump_01", 0, Vector3(shed.x + 1.0, 0, shed.y + 0.3), 0.0, 0.55)
	m.part(m.box(Vector3(0.55, 0.22, 0.22)), iron, _at(shed + Vector2(1.0, 0.3), 0.62))
	m.solid(Vector3(1.5, 1.0, 1.3), _at(forge_at, 0.5))
	m.solid(Vector3(0.7, 0.8, 0.7), _at(shed + Vector2(1.0, 0.3), 0.4))
	_block(shed, Vector2(5, 4.5))


func _wayside_cross(at: Vector2) -> void:
	var wood := _wood(Color(0.5, 0.45, 0.4))
	m.part(m.box(Vector3(0.18, 3.6, 0.18)), wood, _at(at, 1.7))
	m.part(m.box(Vector3(1.4, 0.16, 0.16)), wood, _at(at, 2.7))
	var cap := PrismMesh.new()
	cap.size = Vector3(0.7, 0.3, 0.4)
	m.part(cap, shingles(), _at(at, 3.6))
	m.solid(Vector3(0.3, 3.0, 0.3), _at(at, 1.5))


func _build_pond() -> void:
	var water := PlaneMesh.new()
	water.size = Vector2(POND_R.x * 2.6, POND_R.y * 2.6)
	var mat := StandardMaterial3D.new()
	# nieprzezroczysta: filtr malarski czyta obraz sprzed przebiegu przezroczystości
	mat.albedo_color = Color(0.2, 0.25, 0.26)
	mat.roughness = 0.12
	mat.metallic = 0.35
	mat.metallic_specular = 1.0
	# drobne zmarszczki na wodzie
	var ripples := NoiseTexture2D.new()
	ripples.seamless = true
	ripples.as_normal_map = true
	ripples.bump_strength = 3.0
	var rn := FastNoiseLite.new()
	rn.frequency = 0.06
	ripples.noise = rn
	mat.normal_enabled = true
	mat.normal_texture = ripples
	mat.normal_scale = 0.35
	mat.uv1_scale = Vector3(3, 3, 3)
	m.part(water, mat, Vector3(POND.x, WATER_Y, POND.y))
	# staw jest przeszkodą: nie wchodzimy do wody
	m.solid(Vector3(POND_R.x * 1.5, 2.0, POND_R.y * 1.5), Vector3(POND.x, 0.0, POND.y))
	_block(POND, POND_R * 2.3)
	# trzcina na brzegu (w iluminacji malowane kępy)
	var reeds: Array = []
	for i in 26:
		var a := rng.randf() * TAU
		var p := POND + Vector2(cos(a) * POND_R.x, sin(a) * POND_R.y) * rng.randf_range(0.95, 1.12)
		var reed: Node3D = m.prop("grass_medium_01", rng.randi(), Vector3(p.x, 0, p.y), rng.randf() * 360.0, rng.randf_range(2.2, 3.0))
		reed.add_to_group("drzewa_3d")
		reeds.append([_at(p), rng.randf_range(0.9, 1.3)])
	_cards("trawa_%d" % rng.randi_range(0, 2), reeds, 1.0)


func _build_fields() -> void:
	# snopki żyta ustawione w mendle na ściernisku
	var stook := CylinderMesh.new()
	stook.top_radius = 0.05
	stook.bottom_radius = 0.38
	stook.height = 1.1
	stook.radial_segments = 7
	var xs: Array[Transform3D] = []
	for st in strips:
		if st[1] != 0.5:
			continue
		var r: Rect2 = st[0]
		var x := r.position.x + 1.5
		while x < r.end.x - 1.0:
			var z := r.get_center().y + rng.randf_range(-1.0, 1.0)
			var p := Vector2(x, z)
			var t := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).rotated(Vector3.RIGHT, rng.randf_range(-0.08, 0.08)), _at(p, 0.5))
			xs.append(t)
			x += rng.randf_range(2.5, 4.0)
	_multimesh(stook, thatch(Color(1.3, 1.12, 0.7)), xs)


func _multimesh(mesh: Mesh, mat: Material, xs: Array[Transform3D]) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xs.size()
	for i in xs.size():
		mm.set_instance_transform(i, xs[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	if mat:
		mmi.material_override = mat
	m.add_child(mmi)
	return mmi


func _build_forest() -> void:
	var bark: StandardMaterial3D = m.pbr("bark_brown_02", 1.2, false)
	var variants := []
	for i in 4:
		variants.append(FirBuilder.build(100 + i, 10.0 + i * 1.8, bark))
	var young := []
	for i in 3:
		young.append(FirBuilder.build(200 + i, 2.2 + i * 0.9, bark))
	var per: Array = [[], [], [], []]
	var per_young: Array = [[], [], []]
	for i in 2600:
		var p := Vector2(rng.randf_range(-75, 75), rng.randf_range(-75, 75))
		var d := _forest_dist(p)
		if d < FOREST_R - 2.0 or _on_road(p, 3.0):
			continue
		var t := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.8, 1.2)), _at(p, -0.1))
		(per[rng.randi() % 4] as Array).append(t)
		m.solid(Vector3(0.5, 3.0, 0.5), _at(p, 1.5))
	# młodnik i pojedyncze świerki na skraju pól
	for i in 160:
		var p := Vector2(rng.randf_range(-72, 72), rng.randf_range(-72, 72))
		var d := _forest_dist(p)
		if d < FOREST_R - 10.0 or d > FOREST_R + 2.0 or _on_road(p, 2.5):
			continue
		(per_young[rng.randi() % 3] as Array).append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU), _at(p, -0.05)))
	var cards: Array = [[], [], []]
	for i in 4:
		var arr: Array[Transform3D] = []
		arr.assign(per[i])
		_multimesh(variants[i], null, arr).add_to_group("drzewa_3d")
		for t in arr:
			(cards[i % 3] as Array).append([t.origin, (10.0 + i * 1.8) * t.basis.get_scale().y])
	for i in 3:
		var arr: Array[Transform3D] = []
		arr.assign(per_young[i])
		_multimesh(young[i], null, arr).add_to_group("drzewa_3d")
		for t in arr:
			(cards[i] as Array).append([t.origin, 2.2 + i * 0.9])
	# te same świerki w wersji malowanej, do trybu iluminacji
	for i in 3:
		_cards("swierk_%d" % i, cards[i], 0.62)
	# drzewa liściaste we wsi (lipy przy kościele, jabłonie w ogrodach): tylko w iluminacji, test stylu
	var leafy: Array = [[], [], []]
	for i in 60:
		var p := Vector2(rng.randf_range(-40, 40), rng.randf_range(-45, 45))
		if _on_road(p, 1.5) or _is_blocked(p, 1.0) or in_pond(p, 1.5) or _in_field(p) or _in_yard(p):
			continue
		var k := rng.randi() % 3
		(leafy[k] as Array).append([_at(p), rng.randf_range(6.5, 9.0)])
	for g in gardens:
		(leafy[2] as Array).append([_at(g.get_center() + Vector2(0, -2.5)), 5.5])
	for i in 3:
		_cards("lisciaste_%d" % i, leafy[i], 0.66)


## karty z malowanymi drzewami: wysokość z danych, szerokość wg proporcji obrazka
func _cards(tex: String, items: Array, aspect: float) -> void:
	if items.is_empty():
		return
	var quad := QuadMesh.new()
	quad.size = Vector2(aspect, 1.0)
	quad.center_offset = Vector3(0, 0.5, 0)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/painted_card.gdshader")
	mat.set_shader_parameter("tex", load("res://assets/textures/iluminacja/%s.png" % tex))
	mat.render_priority = 10
	var xs: Array[Transform3D] = []
	for it in items:
		# karta pionowa oglądana z góry pod kątem 35 stopni: wydłużamy ją, by wyglądała jak rysunek
		var h: float = it[1] * 1.15
		xs.append(Transform3D(Basis.from_scale(Vector3(h, h, h)), (it[0] as Vector3) - Vector3(0, 0.15, 0)))
	var mmi := _multimesh(quad, mat, xs)
	mmi.add_to_group("drzewa_iluminacja")
	mmi.visible = false
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _on_road(p: Vector2, margin: float) -> bool:
	for r in roads:
		var pts: Array = r[0]
		for i in pts.size() - 1:
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var t := clampf((p - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
			if p.distance_to(a + (b - a) * t) < r[1] + margin:
				return true
	return false


func _in_field(p: Vector2) -> bool:
	for st in strips:
		if (st[0] as Rect2).grow(0.5).has_point(p):
			return true
	return false


func _in_yard(p: Vector2) -> bool:
	for y in yards:
		if p.distance_to(y[0]) < y[1]:
			return true
	for s in scorched:
		if p.distance_to(s[0]) < s[1]:
			return true
	for g in gardens:
		if g.grow(0.3).has_point(p):
			return true
	return false


## Trawa, paprocie i krzewy jako MultiMesh (tysiące kęp bez tysięcy węzłów)
func _scatter_plants() -> void:
	var kinds := [["grass_medium_01", 0, 0.62, 1.3, 2.1], ["grass_medium_01", 1, 0.2, 1.3, 2.1],
		["fern_02", 0, 0.08, 0.7, 1.1], ["shrub_01", 0, 0.1, 0.8, 1.3]]
	var buckets: Array = []
	for k in kinds:
		buckets.append([])
	for i in 14000:
		var p := Vector2(rng.randf_range(-70, 70), rng.randf_range(-70, 70))
		var d := _forest_dist(p)
		if d > FOREST_R + 6.0 or _on_road(p, 0.4) or _in_yard(p) or in_pond(p, 0.6) or _is_blocked(p, 0.3):
			continue
		if _in_field(p) and rng.randf() < 0.85:
			continue
		var r := rng.randf()
		for ki in kinds.size():
			r -= kinds[ki][2]
			if r <= 0.0 or ki == kinds.size() - 1:
				var s := rng.randf_range(kinds[ki][3], kinds[ki][4])
				(buckets[ki] as Array).append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s), _at(p)))
				break
	var painted := {}
	for ki in kinds.size():
		var src := _prop_mesh(kinds[ki][0], kinds[ki][1])
		var arr: Array[Transform3D] = []
		for t in buckets[ki]:
			arr.append((t as Transform3D) * src[1])
			# odpowiednik malowany do trybu iluminacji
			var name: String = ["trawa_%d" % rng.randi_range(0, 2), "trawa_%d" % rng.randi_range(0, 2),
				"ziele_%d" % rng.randi_range(0, 2), "krzak_0"][ki]
			var hgt: float = [0.55, 0.5, 0.7, 1.1][ki] * rng.randf_range(0.8, 1.2)
			if not painted.has(name):
				painted[name] = []
			(painted[name] as Array).append([(t as Transform3D).origin, hgt])
		_multimesh(src[0], null, arr).add_to_group("drzewa_3d")
	for name in painted:
		_cards(name, painted[name], 1.0)


## siatka wariantu z pliku Poly Haven i przesunięcie, które stawia ją na środku podstawy
func _prop_mesh(file: String, variant: int) -> Array:
	var scene: PackedScene = load(m.MOD + file + ".glb")
	var src := scene.instantiate()
	var meshes := src.find_children("*", "MeshInstance3D", true, false)
	var mi := meshes[variant % meshes.size()] as MeshInstance3D
	var aabb := mi.get_aabb()
	var basis := mi.transform.basis
	var c := basis * aabb.get_center()
	var out := [mi.mesh, Transform3D(basis, Vector3(-c.x, 0, -c.z))]
	src.free()
	return out
