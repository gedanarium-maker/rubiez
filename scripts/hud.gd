extends CanvasLayer
## Interfejs walki: krew, siły, rany i opatrunki gracza, pasek przeciwnika,
## dziennik walki oraz hasła Kroniki odkrywane w trakcie gry (treści z data/kronika).

const INK := Color(0.09, 0.07, 0.05)
const PARCHMENT := Color(0.86, 0.79, 0.64)
const BLOOD := Color(0.55, 0.06, 0.04)
const BREATH := Color(0.78, 0.6, 0.22)

var player: CharacterBody3D
var enemies: Array = []

var _blood_bar: ProgressBar
var _stam_bar: ProgressBar
var _wounds: Label
var _bandages: Label
var _log: Label
var _lines: Array[String] = []
var _foe_box: PanelContainer
var _foe_name: Label
var _foe_bar: ProgressBar
var _kronika: PanelContainer
var _k_title: Label
var _k_text: Label
var _k_time := 0.0
var _seen := {}
var _death: Label


func setup(p: CharacterBody3D, foes: Array) -> void:
	player = p
	enemies = foes
	var pf: Fighter = p.get_node("Fighter")
	for f in [pf] + foes.map(func(e): return e.get_node("Fighter")):
		f.hit_landed.connect(func(_t, r): _add_line(r))
		f.note.connect(_add_line)
		f.armor_tested.connect(_discover)
	for e in foes:
		e.report.connect(_add_line)
	pf.wounded.connect(func(_m): _discover("opatrunek"))
	pf.died.connect(_on_player_died)


func _ready() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# lewy dół: stan gracza
	var box := _panel(root)
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 18)
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(300, 0)
	box.add_child(v)
	_blood_bar = _bar(v, "Krew", BLOOD)
	_stam_bar = _bar(v, "Siły", BREATH)
	_wounds = _label(v, "", 15)
	_bandages = _label(v, "", 14)

	# góra środek: przeciwnik w walce
	_foe_box = _panel(root)
	_foe_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_foe_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 14)
	var fv := VBoxContainer.new()
	fv.custom_minimum_size = Vector2(340, 0)
	_foe_box.add_child(fv)
	_foe_name = _label(fv, "", 17)
	_foe_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_foe_bar = _bar(fv, "", BLOOD)
	_foe_box.visible = false

	# prawy dół: dziennik walki
	_log = Label.new()
	_log.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_log.position = Vector2(-600, -190)
	_log.size = Vector2(580, 170)
	_log.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_log.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log.add_theme_font_size_override("font_size", 15)
	_log.add_theme_color_override("font_color", PARCHMENT)
	_log.add_theme_color_override("font_outline_color", INK)
	_log.add_theme_constant_override("outline_size", 6)
	root.add_child(_log)

	# prawa góra: hasło Kroniki
	_kronika = _panel(root)
	_kronika.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_kronika.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 14)
	var kv := VBoxContainer.new()
	kv.custom_minimum_size = Vector2(400, 0)
	_kronika.add_child(kv)
	_k_title = _label(kv, "", 18)
	_k_text = _label(kv, "", 14)
	_k_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_k_text.custom_minimum_size = Vector2(400, 0)
	_kronika.visible = false

	_death = Label.new()
	_death.set_anchors_preset(Control.PRESET_CENTER)
	_death.position = Vector2(-300, -60)
	_death.size = Vector2(600, 120)
	_death.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_death.add_theme_font_size_override("font_size", 34)
	_death.add_theme_color_override("font_color", Color(0.75, 0.1, 0.07))
	_death.add_theme_color_override("font_outline_color", INK)
	_death.add_theme_constant_override("outline_size", 10)
	_death.text = "Padłeś.\nR: od nowa"
	_death.visible = false
	root.add_child(_death)


func _panel(parent: Control) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.08, 0.06, 0.78)
	sb.border_color = Color(0.45, 0.36, 0.22)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(3)
	sb.set_content_margin_all(10)
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(p)
	return p


func _label(parent: Control, text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", PARCHMENT)
	parent.add_child(l)
	return l


func _bar(parent: Control, title: String, color: Color) -> ProgressBar:
	var h := HBoxContainer.new()
	parent.add_child(h)
	if title != "":
		var l := _label(h, title, 15)
		l.custom_minimum_size = Vector2(46, 0)
	var b := ProgressBar.new()
	b.max_value = 100
	b.show_percentage = false
	b.custom_minimum_size = Vector2(240, 16)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.04, 0.03, 0.02)
	bg.border_color = Color(0.35, 0.28, 0.18)
	bg.set_border_width_all(1)
	b.add_theme_stylebox_override("fill", fill)
	b.add_theme_stylebox_override("background", bg)
	h.add_child(b)
	return b


func _add_line(text: String) -> void:
	if text == "":
		return
	_lines.append(text)
	print("[walka] ", text)
	while _lines.size() > 6:
		_lines.pop_front()
	_log.text = "\n".join(_lines)


## pierwsze zetknięcie z czymś, co ma hasło w Kronice: pokaż je na kilka sekund
func _discover(id: String) -> void:
	if _seen.has(id):
		return
	_seen[id] = true
	var path := "res://data/kronika/%s.json" % id
	if not FileAccess.file_exists(path):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if data == null:
		return
	_k_title.text = "Kronika: " + str(data.get("tytul", id))
	_k_text.text = str(data.get("tekst", ""))
	_kronika.visible = true
	_k_time = 14.0


func _on_player_died() -> void:
	_death.visible = true


func _process(delta: float) -> void:
	if player == null:
		return
	var pf: Fighter = player.get_node("Fighter")
	_blood_bar.value = pf.blood
	_stam_bar.value = pf.stamina
	_wounds.text = pf.wounds_text()
	var bl := pf.bleeding()
	if bl > 0.3:
		_wounds.text += "\nKrwawisz. Opatrz rany: B"
	_bandages.text = "Opatrunki: %d" % pf.bandages + ("   (opatrujesz...)" if pf.bandaging > 0.0 else "")

	# przeciwnik najbliższy i zaangażowany w walkę
	var foe: Node = null
	var best := 15.0
	for e in enemies:
		var d: float = e.global_position.distance_to(player.global_position)
		if e.state != "straż" and d < best:
			best = d
			foe = e
	_foe_box.visible = foe != null
	if foe:
		var ef: Fighter = foe.get_node("Fighter")
		var st: String = foe.state
		_foe_name.text = "%s  (%s)" % [ef.display_name, "nie żyje" if ef.dead else st]
		_foe_bar.value = ef.blood
		if not _seen.has("zaciezni"):
			_discover("zaciezni")

	if _k_time > 0.0:
		_k_time -= delta
		if _k_time <= 0.0:
			_kronika.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.physical_keycode == KEY_R and _death.visible:
		get_tree().reload_current_scene()
