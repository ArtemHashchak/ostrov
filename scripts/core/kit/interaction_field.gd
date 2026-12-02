extends Node
## InteractionField — поле взаимодействия (ядро «конструктора», v5.3, агент P). Автозагрузка InteractionField.
##
## Окно ~64×64 м вокруг камеры (две текстуры 256² RGBA8, ~25 см на пиксель), куда игрок, звери, боты,
## волокуши, снаряды и что угодно ещё пишут «штампы» (позиция, радиус, сила, скорость, вид). Штампы гаснут
## со временем. ЛЮБОЙ шейдер (земля, трава, вода, частицы, камни) читает поле через глобальные uniform:
##   kit_field_map  — RGB: R нажим сейчас (0..1, гаснет за секунды), G примятость (гаснет за десятки
##                    секунд — «тропа» в траве), B вода/брызги (мокрый след);
##   kit_field_vel  — RGB: R, G — скорость x, z в кодировке 0.5 + v/8 (м/с, взвешена нажимом),
##                    B — жар (огонь, взрыв);
##   kit_field_rect — vec4(x0, z0, размер, вкл 0/1).
## Подключение в шейдере: #include "res://shaders/kit/interaction_field.gdshaderinc" и kit_field(wpos.xz).
##
## Источники:
##   — автоматически: узлы групп characters, animals и kit_field_source (каждый кадр обновления —
##     штамп в текущей точке; при движении остаётся след из штампов). Радиус/вид по таблице видов
##     assets/data/kit/interaction_kinds.json; у узла можно задать meta &"field_radius", &"field_kind".
##   — вручную: InteractionField.stamp(pos, radius, kind, strength, vel) и stamp_line(a, b, radius, kind).
## Все «виды» (kind) — данные, а не код: шаг, тело, волокуша, снаряд, всплеск, взрыв, огонь… Новый сеттинг
## добавляет свои виды строкой в таблицу.
##
## CPU-зеркало: sample(pos) → Vector4(нажим, примятость, вода, жар) — для логики (животные, звук, тесты).

const RES := 256
const SIZE := 64.0
const MAX_STAMPS := 640
const UPDATE_HZ := 24.0
const DATA_PATH := "res://assets/data/kit/interaction_kinds.json"

var enabled := true
var origin := Vector2.ZERO          # мир (x, z) угла окна
var stamps: Array = []              # [x, z, radius, kind_idx, strength, vx, vz, age, life_p, life_f]
var stamps_total := 0

var _kinds: Dictionary = {}         # имя → {radius, press, flatten, wet, heat, life, flatten_life, trail}
var _kind_names: Array[StringName] = []
var _vp_a: SubViewport
var _vp_v: SubViewport
var _cv_a: Node2D
var _cv_bg: Node2D
var _cv_v: Node2D
var _cv_vs: Node2D
var _disc: Texture2D
var _t := 0.0
var _sources := {}                  # instance_id → {last: Vector2, r: float}
var _auto := {&"characters": &"step", &"animals": &"small", &"kit_field_source": &"step"}
var _rect_on := false

func _ready() -> void:
	_load_kinds()
	_disc = _make_disc(32)
	_vp_a = _make_vp()
	_vp_v = _make_vp()
	# Режим сложения канвы умножает RGB на альфу источника, поэтому альфа = 1, а данные — только в RGB.
	# Скорость со знаком: серый фон 0.5, положительное прибавляем (ADD), отрицательное вычитаем (SUB).
	_cv_a = _make_canvas(_vp_a, CanvasItemMaterial.BLEND_MODE_ADD)
	_cv_bg = _make_canvas(_vp_v, CanvasItemMaterial.BLEND_MODE_MIX)
	_cv_v = _make_canvas(_vp_v, CanvasItemMaterial.BLEND_MODE_ADD)
	_cv_vs = _make_canvas(_vp_v, CanvasItemMaterial.BLEND_MODE_SUB)
	_cv_a.draw.connect(_draw_a)
	_cv_bg.draw.connect(func() -> void: _cv_bg.draw_rect(Rect2(0, 0, RES, RES), Color(0.5, 0.5, 0.0, 1.0)))
	_cv_v.draw.connect(_draw_v.bind(false))
	_cv_vs.draw.connect(_draw_v.bind(true))
	RenderingServer.global_shader_parameter_set(&"kit_field_map", _vp_a.get_texture())
	RenderingServer.global_shader_parameter_set(&"kit_field_vel", _vp_v.get_texture())
	_set_rect(false)

func _make_vp() -> SubViewport:
	var vp := SubViewport.new()
	vp.size = Vector2i(RES, RES)
	vp.disable_3d = true
	vp.transparent_bg = true
	vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(vp)
	return vp

func _make_canvas(vp: SubViewport, mode: int) -> Node2D:
	var c := Node2D.new()
	var m := CanvasItemMaterial.new()
	m.blend_mode = mode
	c.material = m
	vp.add_child(c)
	return c

## Мягкий диск (гладкий спад к краю) — общий штамп.
static func _make_disc(n: int) -> Texture2D:
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var d := Vector2(x + 0.5 - n * 0.5, y + 0.5 - n * 0.5).length() / (n * 0.5)
			var v := clampf(1.0 - d, 0.0, 1.0)
			v = v * v * (3.0 - 2.0 * v)
			img.set_pixel(x, y, Color(v, v, v, 1.0))
	return ImageTexture.create_from_image(img)

func _load_kinds() -> void:
	var d: Dictionary = {}
	if FileAccess.file_exists(DATA_PATH):
		var j = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
		if j is Dictionary:
			d = (j as Dictionary).get("kinds", {})
			var au: Dictionary = (j as Dictionary).get("auto", {})
			for g in au.keys():
				if not String(g).begins_with("_"):
					_auto[StringName(g)] = StringName(au[g])
	if d.is_empty():
		d = {"step": {"radius": 0.45, "press": 1.0, "flatten": 0.5, "life": 1.6, "flatten_life": 25.0}}
	_kinds.clear()
	_kind_names.clear()
	for k in d.keys():
		var e: Dictionary = d[k]
		_kinds[StringName(k)] = {
			"radius": float(e.get("radius", 0.5)), "press": float(e.get("press", 1.0)),
			"flatten": float(e.get("flatten", 0.0)), "wet": float(e.get("wet", 0.0)),
			"heat": float(e.get("heat", 0.0)), "life": maxf(0.05, float(e.get("life", 1.5))),
			"flatten_life": maxf(0.05, float(e.get("flatten_life", 20.0))),
			"trail": float(e.get("trail", 0.5)), "idx": _kind_names.size()}
		_kind_names.append(StringName(k))

func kinds() -> Array[StringName]:
	return _kind_names

func kind(name: StringName) -> Dictionary:
	return _kinds.get(name, _kinds.get(&"step", {}))

## Штамп в точке. radius < 0 — радиус вида; strength — множитель силы (скорость, масса…); vel — м/с (x, z).
func stamp(pos: Vector3, radius := -1.0, kind_name: StringName = &"step", strength := 1.0, vel := Vector3.ZERO) -> void:
	var k := kind(kind_name)
	if k.is_empty():
		return
	var r := radius if radius > 0.0 else float(k.radius)
	stamps.append([pos.x, pos.z, r, int(k.idx), clampf(strength, 0.0, 4.0), vel.x, vel.z, 0.0,
		float(k.life), float(k.flatten_life)])
	if stamps.size() > MAX_STAMPS:
		stamps.remove_at(0)
	stamps_total += 1

## Цепочка штампов от a до b (волокуша, проползший зверь, прокатившееся бревно).
func stamp_line(a: Vector3, b: Vector3, radius := -1.0, kind_name: StringName = &"drag", strength := 1.0) -> void:
	var k := kind(kind_name)
	var r := radius if radius > 0.0 else float(k.get("radius", 0.5))
	var d := b - a
	var n := maxi(1, int(ceil(d.length() / maxf(r * 0.8, 0.1))))
	var v := d.normalized() * 1.5
	for i in n + 1:
		stamp(a + d * (float(i) / n), r, kind_name, strength, v)

func clear() -> void:
	stamps.clear()
	_sources.clear()

## Значение поля в точке (CPU): Vector4(нажим, примятость, вода, жар), 0..1.
func sample(pos: Vector3) -> Vector4:
	var acc := Vector4.ZERO
	var p := Vector2(pos.x, pos.z)
	for s: Array in stamps:
		var r := float(s[2])
		var d := p.distance_to(Vector2(float(s[0]), float(s[1])))
		if d >= r:
			continue
		var f := 1.0 - d / r
		f = f * f * (3.0 - 2.0 * f)
		var k: Dictionary = _kinds[_kind_names[int(s[3])]]
		var lp := _life_k(float(s[7]), float(s[8]))
		var lf := _life_k(float(s[7]), float(s[9]))
		var st := float(s[4]) * f
		acc += Vector4(st * float(k.press) * lp, st * float(k.flatten) * lf, st * float(k.wet) * lp, st * float(k.heat) * lp)
	return acc.clamp(Vector4.ZERO, Vector4.ONE)

static func _life_k(age: float, life: float) -> float:
	var t := clampf(age / life, 0.0, 1.0)
	return 1.0 - t * t * (3.0 - 2.0 * t)

func _process(dt: float) -> void:
	if not enabled:
		return
	for s: Array in stamps:
		s[7] = float(s[7]) + dt
	_t += dt
	if _t < 1.0 / UPDATE_HZ:
		return
	var step := _t
	_t = 0.0
	_auto_sources(step)
	# выкинуть погасшие
	var keep: Array = []
	for s: Array in stamps:
		if float(s[7]) < maxf(float(s[8]), float(s[9])):
			keep.append(s)
	stamps = keep
	_recenter()
	_cv_a.queue_redraw()
	_cv_bg.queue_redraw()
	_cv_v.queue_redraw()
	_cv_vs.queue_redraw()
	_vp_a.render_target_update_mode = SubViewport.UPDATE_ONCE
	_vp_v.render_target_update_mode = SubViewport.UPDATE_ONCE

func _recenter() -> void:
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp else null
	if cam == null:
		if _rect_on:
			_set_rect(false)
		return
	var c := Vector2(cam.global_position.x, cam.global_position.z)
	var px := SIZE / RES
	var o := c - Vector2(SIZE, SIZE) * 0.5
	# окно целыми пикселями: поле не «плывёт» при сдвиге; перерисовка — в том же кадре
	origin = Vector2(floorf(o.x / px) * px, floorf(o.y / px) * px)
	_set_rect(true)

func _set_rect(on: bool) -> void:
	_rect_on = on
	RenderingServer.global_shader_parameter_set(&"kit_field_rect", Vector4(origin.x, origin.y, SIZE, 1.0 if on else 0.0))

func _auto_sources(dt: float) -> void:
	var tree := get_tree()
	if tree == null:
		return
	var seen := {}
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp else null
	var cpos := cam.global_position if cam else Vector3.ZERO
	for grp in _auto.keys():
		var def_kind: StringName = _auto[grp]
		for n in tree.get_nodes_in_group(grp):
			var nd := n as Node3D
			if nd == null or not is_instance_valid(nd) or not nd.is_inside_tree():
				continue
			var id := nd.get_instance_id()
			if seen.has(id):
				continue
			seen[id] = true
			var g := nd.global_position
			if cam and Vector2(g.x - cpos.x, g.z - cpos.z).length() > SIZE * 0.55:
				continue
			if nd.get("swimming") == true or nd.visible == false:
				continue
			var kn: StringName = StringName(nd.get_meta(&"field_kind", def_kind))
			var k := kind(kn)
			var vel := Vector3.ZERO
			var vv = nd.get("velocity")
			if vv is Vector3:
				vel = vv
			var p := Vector2(g.x, g.z)
			var src: Dictionary = _sources.get(id, {})
			if src.is_empty():
				_sources[id] = {"last": p, "r": float(nd.get_meta(&"field_radius", _radius_of(nd, float(k.get("radius", 0.45)), grp)))}
				src = _sources[id]
			var r := float(src.r)
			var moved := p.distance_to(src.last)
			if moved > 8.0:            # телепорт
				src.last = p
				continue
			# в воздухе не давим (если узел это умеет сообщить)
			if nd.has_method(&"is_on_floor") and not bool(nd.call(&"is_on_floor")) and nd.get("swimming") != true:
				src.last = p
				continue
			var spd := Vector2(vel.x, vel.z).length()
			# стоит — слабый постоянный нажим (лёжка/стойка); идёт — след из штампов через trail·r
			if moved >= r * float(k.get("trail", 0.5)) or spd < 0.2:
				var st := clampf(0.55 + spd * 0.12, 0.55, 1.4) if spd >= 0.2 else 0.5
				stamp(g, r, kn, st, vel)
				src.last = p
	for id in _sources.keys():
		if not seen.has(id):
			_sources.erase(id)

## Радиус давления: у людей — из вида; у зверей — по габариту модели (один раз), с учётом роста.
static func _radius_of(nd: Node3D, def: float, grp: StringName) -> float:
	if grp == &"animals":
		var ab := _aabb_of(nd, 0)
		if ab.size != Vector3.ZERO:
			def = clampf(maxf(ab.size.x, ab.size.z) * 0.35, 0.08, 1.6)
	var gr = nd.get("growth")
	if gr != null and grp != &"animals":
		return def * lerpf(0.5, 1.0, clampf(float(gr), 0.0, 1.0))
	return def

static func _aabb_of(n: Node, depth: int) -> AABB:
	var acc := AABB()
	if n is VisualInstance3D and n is GeometryInstance3D:
		var vi := n as VisualInstance3D
		var a := vi.get_aabb()
		acc = (vi.transform * a) if depth > 0 else a
	if depth < 3:
		for c in n.get_children():
			var a2 := _aabb_of(c, depth + 1)
			if a2.size != Vector3.ZERO:
				acc = a2 if acc.size == Vector3.ZERO else acc.merge(a2)
	return acc

func _draw_a() -> void:
	var px := SIZE / RES
	for s: Array in stamps:
		var k: Dictionary = _kinds[_kind_names[int(s[3])]]
		var lp := _life_k(float(s[7]), float(s[8]))
		var lf := _life_k(float(s[7]), float(s[9]))
		var st := float(s[4])
		var col := Color(st * float(k.press) * lp, st * float(k.flatten) * lf, st * float(k.wet) * lp, 1.0)
		if col.r + col.g + col.b < 0.003:
			continue
		var c := Vector2((float(s[0]) - origin.x) / px, (float(s[1]) - origin.y) / px)
		var rp := maxf(float(s[2]) / px, 0.75)
		_cv_a.draw_texture_rect(_disc, Rect2(c - Vector2(rp, rp), Vector2(rp, rp) * 2.0), false, col)

## Скорость (R, G) со знаком и жар (B): positive — на канве сложения, negative — на канве вычитания.
func _draw_v(neg: bool) -> void:
	var px := SIZE / RES
	var cv := _cv_vs if neg else _cv_v
	for s: Array in stamps:
		var k: Dictionary = _kinds[_kind_names[int(s[3])]]
		var lp := _life_k(float(s[7]), float(s[8]))
		var w := float(s[4]) * float(k.press) * lp / 8.0      # 4 м/с → 0.5 (насыщение)
		var vx := float(s[5]) * w
		var vz := float(s[6]) * w
		var heat := 0.0 if neg else float(s[4]) * float(k.heat) * lp
		var col := Color(maxf(-vx, 0.0), maxf(-vz, 0.0), 0.0, 1.0) if neg else Color(maxf(vx, 0.0), maxf(vz, 0.0), heat, 1.0)
		if col.r + col.g + col.b < 0.003:
			continue
		var c := Vector2((float(s[0]) - origin.x) / px, (float(s[1]) - origin.y) / px)
		var rp := maxf(float(s[2]) / px, 0.75)
		cv.draw_texture_rect(_disc, Rect2(c - Vector2(rp, rp), Vector2(rp, rp) * 2.0), false, col)
