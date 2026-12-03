extends Node
## WaterKit — водные мелочи ядра «конструктора» (v5.3, агент Q). Автозагрузка.
## Всё по ТИПАМ из assets/data/kit/water.json: тип водоёма (ocean, lagoon, tide_pool, mangrove, pond,
## puddle, river), класс размера падающего предмета (tiny…huge), виды мелких обитателей. Ни строчки
## «под модель» или «под остров»: мир даёт только высоту, поверхность воды и зону (BuildEnv / world).
##
## Что делает (пункты v5.3):
##   22 — мокрое тело на суше оставляет тёмные пятна капель (сохнут, на солнце быстрее);
##   23 — пузыри выдоха под водой + струйки пузырей со дна (по типу водоёма);
##   24 — блинчики: плоский предмет, брошенный полого на гладь, прыгает по физике (угол/скорость);
##   25 — падение в воду: кольца + корона брызг + пузыри по классу размера (кокос, тело, камень, ящик);
##   26 — отражения (шейдер океана, water_ssr_steps по пресету) — reflect_steps();
##   27 — мальки/водомерки разбегаются от ноги и всплеска;
##   28 — капли с мокрых листьев при касании (дождь/роса) → падают, оставляют пятнышки;
##   29 — мелководье: из песка от шага выходят пузырьки.
## Готовое ядро не дублируется: кольца/пена — WaterWakes.splash, сырость тела — WetBody (meta wetness),
## нажим/вода в поле — InteractionField (виды splash/wet_step), шум для зверей — Perception.
##
## API:
##   type_at(pos) -> StringName, type_props(t) -> Dictionary, size_class(size_m) -> StringName
##   splash(pos, size_m, speed := 3.0, source := null) -> StringName  (класс)
##   bubbles(pos, n, size_min, size_max, spread := 0.05)
##   droplets(pos, n, speed, up := 0.6, col := Color(), spot := true, spread := 0.0)
##   wet_spot(pos, size, nrm := UP)
##   skim_bounce(vel, item, calm) -> Dictionary {skip: bool, vel: Vector3}   (чистая функция)
##   on_projectile_water(proj, wp) -> bool  (CombatProjectile: true — блинчик, полёт продолжается)
##   leaf_touch(pos, radius, wet := -1)  (флора/поле взаимодействия: касание мокрых листьев)
##   scare(pos, radius), reflect_steps(q), throw_params()

const DATA_PATH := "res://assets/data/kit/water.json"
const BUBBLE_SH := preload("res://shaders/kit/water/bubble.gdshader")
const DROP_SH := preload("res://shaders/kit/water/droplet.gdshader")
const SPOT_SH := preload("res://shaders/kit/water/wet_spot.gdshader")
const CRIT_SH := preload("res://shaders/kit/water/surface_critter.gdshader")
const NEAR := 40.0              # дальше от камеры мелочи не рождаются

var enabled := true
var data: Dictionary = {}
var bubble_pool: WaterFxPool
var drop_pool: WaterFxPool
var spot_pool: WaterFxPool
var critters: WaterCritters
## счётчики (тесты/отладка)
var stats := {"splash": 0, "skips": 0, "spots": 0, "exhale": 0, "step_bubbles": 0, "leaf": 0, "vents": 0}

var _world: Node
var _classes: Array = []               # [[имя, max_m]] по возрастанию
var _watch: Dictionary = {}            # id → {node, y, ws, size}
var _watch_t := 0.0
var _chars: Dictionary = {}            # id → {drip_acc, exhale_t, step_pos, leaf_cd}
var _vents: Array = []                 # [pos: Vector3, rate, acc]
var _vent_center := Vector2(INF, INF)
var _skims: Dictionary = {}            # id снаряда → число отскоков
var _size_cache: Dictionary = {}

func _ready() -> void:
	process_priority = 20
	_load()
	bubble_pool = WaterFxPool.new(WaterFxPool.BUBBLE, 384, BUBBLE_SH)
	drop_pool = WaterFxPool.new(WaterFxPool.DROPLET, 384, DROP_SH)
	spot_pool = WaterFxPool.new(WaterFxPool.SPOT, int(_d("drips", "max", 420)), SPOT_SH)
	critters = WaterCritters.new(160, CRIT_SH)
	critters.kinds = _kinds_table()
	for p in [bubble_pool, drop_pool, spot_pool]:
		(p as WaterFxPool).ground_fn = ground_at
		(p as WaterFxPool).water_fn = water_at
	drop_pool.spot_fn = func(pos: Vector3, s: float) -> void: wet_spot(pos, s)
	critters.depth_fn = depth_at
	critters.water_fn = water_at
	critters.kinds_fn = _critters_at
	for n in [bubble_pool, drop_pool, spot_pool, critters]:
		add_child(n)

func _load() -> void:
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f:
		var j = JSON.parse_string(f.get_as_text())
		if j is Dictionary:
			data = j
	_classes.clear()
	var sc: Dictionary = data.get("size_classes", {})
	for k: String in sc:
		if k.begins_with("_"):
			continue
		_classes.append([StringName(k), float(sc[k].get("max_m", 1.0))])
	_classes.sort_custom(func(a, b): return a[1] < b[1])

func _d(sec: String, key: String, def = null):
	var s = data.get(sec, {})
	return s.get(key, def) if s is Dictionary else def

func _kinds_table() -> Dictionary:
	var out := {}
	var c: Dictionary = data.get("critters", {})
	for k: String in c:
		if not k.begins_with("_"):
			out[StringName(k)] = c[k]
	return out

func _rng2(v) -> Vector2:
	var a: Array = v if v is Array else [v, v]
	return Vector2(float(a[0]), float(a[1]))

# ------------------------------------------------------------------ мир (через общий BuildEnv)

func world() -> Node:
	if _world == null or not is_instance_valid(_world):
		_world = get_tree().get_first_node_in_group(&"world") if is_inside_tree() else null
	return _world

func ground_at(x: float, z: float) -> float:
	var w := world()
	if w and w.has_method(&"height_at"):
		return float(w.call(&"height_at", x, z))
	return -1000.0

func water_at(x: float, z: float) -> float:
	var w := world()
	if w == null:
		return -INF
	if w.has_method(&"lake_level_at"):
		var lk := float(w.call(&"lake_level_at", x, z))
		if lk > -100.0 and lk > BuildEnv.water_level() + 0.05:
			return lk
	return BuildEnv.water_surface(x, z)

func depth_at(x: float, z: float) -> float:
	return water_at(x, z) - ground_at(x, z)

## Тип водоёма в точке: по зоне мира (zone_to_type); пресное озеро — pond; без воды — &"".
func type_at(pos: Vector3) -> StringName:
	var w := world()
	if depth_at(pos.x, pos.z) <= 0.0:
		return &""
	if w and w.has_method(&"lake_level_at"):
		var lk := float(w.call(&"lake_level_at", pos.x, pos.z))
		if lk > BuildEnv.water_level() + 0.05 and lk > ground_at(pos.x, pos.z):
			return &"pond"
	var zt: Dictionary = data.get("zone_to_type", {})
	if w and w.has_method(&"zone_at"):
		var z := String(w.call(&"zone_at", pos.x, pos.z))
		if zt.has(z):
			return StringName(zt[z])
	# мелко у суши — лагуна-подобная гладь, иначе океан
	return &"lagoon" if depth_at(pos.x, pos.z) < 1.5 else &"ocean"

func type_props(t: StringName) -> Dictionary:
	var ty: Dictionary = data.get("types", {})
	return ty.get(String(t), ty.get("ocean", {}))

## Гладкость воды сейчас: тип × погода (ветер, шторм).
func calm_at(pos: Vector3) -> float:
	var t := type_at(pos)
	if t == &"":
		return 0.0
	var c := float(type_props(t).get("calm", 0.5))
	var w := world()
	if w and w.has_method(&"storm_intensity"):
		c *= 1.0 - clampf(float(w.call(&"storm_intensity")), 0.0, 1.0)
	if w and w.has_method(&"wind_speed"):
		c *= 1.0 - clampf((float(w.call(&"wind_speed")) - 3.0) / 14.0, 0.0, 0.7)
	return c

func _droplet_color(t: StringName) -> Color:
	var a: Array = type_props(t).get("droplet", [0.85, 0.95, 1.0])
	return Color(float(a[0]), float(a[1]), float(a[2]), 0.9)

func _critters_at(x: float, z: float) -> Array:
	var t := type_at(Vector3(x, 0.0, z))
	if t == &"":
		return []
	return type_props(t).get("critters", [])

# ------------------------------------------------------------------ классы размеров

func size_class(size_m: float) -> StringName:
	for c in _classes:
		if size_m <= float(c[1]):
			return c[0]
	return _classes.back()[0] if not _classes.is_empty() else &"medium"

func class_props(c: StringName) -> Dictionary:
	return (data.get("size_classes", {}) as Dictionary).get(String(c), {})

## Габарит узла (м): meta water_size / water_size_class, иначе по AABB видимых мешей (кэш).
func size_of(n: Node) -> float:
	if n.has_meta(&"water_size"):
		return float(n.get_meta(&"water_size"))
	var id := n.get_instance_id()
	if _size_cache.has(id):
		return _size_cache[id]
	var s := 0.5
	var ab := AABB()
	var found := false
	for vi in n.find_children("*", "VisualInstance3D", true, false):
		var v := vi as VisualInstance3D
		if v is MultiMeshInstance3D or v is GPUParticles3D or v is CPUParticles3D:
			continue
		var a := v.global_transform * v.get_aabb()
		ab = a if not found else ab.merge(a)
		found = true
	if found:
		s = maxf(ab.size.x, maxf(ab.size.y, ab.size.z))
	_size_cache[id] = s
	return s

# ------------------------------------------------------------------ эффекты

## Падение/удар в воду (п.25): кольцо, корона брызг, столб, пузыри — по классу размера.
func splash(pos: Vector3, size_m: float, speed := 3.0, source: Node = null) -> StringName:
	var cls := size_class(size_m)
	var cp := class_props(cls)
	if cp.is_empty():
		return cls
	stats.splash += 1
	var t := type_at(pos)
	var col := _droplet_color(t)
	var k := clampf(speed / 6.0, 0.4, 1.6)
	var ws := water_at(pos.x, pos.z)
	var sp := Vector3(pos.x, ws if ws > -1e6 else pos.y, pos.z)
	if WaterWakes and WaterWakes.has_method(&"splash"):
		WaterWakes.splash(sp, float(cp.get("ring", 0.5)) * k)
	if _near_cam(sp):
		var nd := int(float(cp.get("drops", 10)) * clampf(k, 0.5, 1.3))
		# корона: капли крупнее у крупных предметов (видимые «комки» брызг, а не пыль)
		var dsz := clampf(0.016 + size_m * 0.022, 0.016, 0.06)
		droplets(sp + Vector3.UP * 0.02, nd, float(cp.get("drop_speed", 2.0)) * k, 0.75, col, true, size_m * 0.35, dsz)
		var colh := float(cp.get("column", 0.0)) * k
		if colh > 0.05:
			# столб: капли почти вертикально, скорость под высоту столба (v = √(2gh))
			var v := sqrt(2.0 * 12.0 * colh)
			for i in int(6 + colh * 10.0):
				drop_pool.add(sp + Vector3(randf_range(-0.05, 0.05), 0.0, randf_range(-0.05, 0.05)) * (1.0 + size_m),
					Vector3(randf_range(-0.4, 0.4), v * randf_range(0.6, 1.0), randf_range(-0.4, 0.4)),
					randf_range(0.025, 0.05) * (1.0 + size_m * 0.3), 2.0, col, 1)
		bubbles(sp - Vector3.UP * (0.15 + size_m * 0.4), int(cp.get("bubbles", 6)), 0.008, 0.016 + size_m * 0.02, 0.1 + size_m * 0.3)
	if InteractionField and InteractionField.has_method(&"stamp"):
		InteractionField.stamp(sp, 0.4 + size_m, &"splash", clampf(k, 0.3, 1.0))
	if Perception and Perception.has_method(&"emit"):
		Perception.emit(&"step", sp, float(cp.get("perceive", 8.0)) * clampf(k, 0.5, 1.2), 0.6, source)
	scare(sp, 1.0 + size_m * 3.0 + float(cp.get("ring", 0.5)) * 2.0)
	return cls

func bubbles(pos: Vector3, n: int, size_min := 0.004, size_max := 0.014, spread := 0.05) -> void:
	var col := Color(0.82, 0.93, 0.98, 0.85)
	for i in n:
		var s := randf_range(size_min, size_max)
		bubble_pool.add(pos + Vector3(randf_range(-spread, spread), randf_range(-spread, spread) * 0.5, randf_range(-spread, spread)),
			Vector3(randf_range(-0.15, 0.15), randf_range(0.05, 0.25), randf_range(-0.15, 0.15)),
			s, 12.0, col)

func droplets(pos: Vector3, n: int, speed: float, up := 0.6, col := Color(0.85, 0.95, 1.0, 0.9), spot := true, spread := 0.0, size := 0.02) -> void:
	for i in n:
		var a := randf() * TAU
		var hz := Vector3(cos(a), 0.0, sin(a))
		var dir := (hz * (1.0 - up) + Vector3.UP * up * randf_range(0.7, 1.2)).normalized()
		drop_pool.add(pos + hz * spread * randf(), dir * speed * randf_range(0.5, 1.1),
			size * randf_range(0.5, 1.3), 3.0, col, 1 if spot else 0)

## Тёмное мокрое пятно (п.22, капли на земле): плоско по нормали, сохнет.
func wet_spot(pos: Vector3, size: float, nrm := Vector3.UP) -> void:
	if not _near_cam(pos):
		return
	stats.spots += 1
	var life := float(_d("drips", "life", 45.0)) * randf_range(0.7, 1.2)
	spot_pool.add(pos, Vector3.ZERO, clampf(size, 0.01, 0.4), life, Color(0.92, 0.88, 0.84, 1.0), 0, nrm)

## Пугнуть мелких обитателей (нога, всплеск).
func scare(pos: Vector3, radius: float, strength := 1.0) -> int:
	return critters.scare(pos, radius, strength) if critters else 0

## Касание мокрых листьев (п.28): капли скатываются с высоты листвы и падают (оставляя пятнышки).
## wet < 0 — взять сырость листвы из погоды (дождь, роса).
func leaf_touch(pos: Vector3, radius := 0.6, wet := -1.0) -> int:
	if wet < 0.0:
		wet = foliage_wetness()
	if wet < float(_d("leaf_drops", "wet_min", 0.25)) or not _near_cam(pos):
		return 0
	var cr := _rng2(_d("leaf_drops", "count", [8, 22]))
	var n := int(lerpf(cr.x, cr.y, clampf(wet, 0.0, 1.0)))
	for i in n:
		var a := randf() * TAU
		var r := radius * sqrt(randf())
		var p := pos + Vector3(cos(a) * r, randf_range(-0.3, 0.5), sin(a) * r)
		# скатывание по листу — небольшая горизонтальная скорость, потом свободное падение
		drop_pool.add(p, Vector3(cos(a), -0.2, sin(a)) * randf_range(0.15, 0.5), randf_range(0.01, 0.02), 3.0,
			Color(0.88, 0.95, 1.0, 0.9), 1)
	stats.leaf += 1
	return n

## Сырость листвы: дождь/мокрая погода, роса (AfterRainFx) — 0..1.
func foliage_wetness() -> float:
	var w := world()
	var v := 0.0
	if w and w.has_method(&"wetness"):
		v = float(w.call(&"wetness"))
	if w and w.has_method(&"rain_intensity"):
		v = maxf(v, float(w.call(&"rain_intensity")))
	var arf := get_tree().get_first_node_in_group(&"after_rain_fx") if is_inside_tree() else null
	if arf and arf.get(&"dew") != null:
		v = maxf(v, float(arf.get(&"dew")))
	return clampf(v, 0.0, 1.0)

func reflect_steps(q: int) -> int:
	return int((data.get("reflect_steps", {}) as Dictionary).get(str(clampi(q, 0, 3)), 0))

func throw_params() -> Dictionary:
	return data.get("throw", {"hold_s": 0.28, "max_mass": 2.0})

# ------------------------------------------------------------------ блинчики (п.24)

func flatness(item: StringName) -> float:
	return float((_d("skim", "items", {}) as Dictionary).get(String(item), 0.0))

## Чистая физика отскока: угол к воде мал (порог × плоскость предмета), скорость по горизонтали
## достаточна, вода гладкая. Отскок: вертикаль × restitution вверх, горизонталь × keep.
func skim_bounce(vel: Vector3, item: StringName, calm: float) -> Dictionary:
	var fl := flatness(item)
	var hv := Vector2(vel.x, vel.z).length()
	if fl <= 0.0 or vel.y >= 0.0 or hv < 0.01:
		return {"skip": false, "vel": vel}
	var ang := rad_to_deg(atan2(-vel.y, hv))
	var max_ang := float(_d("skim", "max_angle_deg", 30.0)) * fl
	# волнение уменьшает допустимый угол (камень «зарывается» в волну)
	max_ang *= clampf(calm, 0.0, 1.0) * 0.5 + 0.5
	if calm < float(_d("skim", "calm_min", 0.15)) or ang > max_ang or hv < float(_d("skim", "min_speed", 4.0)):
		return {"skip": false, "vel": vel}
	var keep := float(_d("skim", "keep", 0.8))
	var rest := float(_d("skim", "restitution", 0.6))
	var nv := Vector3(vel.x * keep, -vel.y * rest, vel.z * keep)
	# лёгкий увод в сторону (неровность удара)
	var yaw := randf_range(-0.05, 0.05) * (1.0 - fl * 0.5)
	var h := Vector2(nv.x, nv.z).rotated(yaw)
	nv.x = h.x
	nv.z = h.y
	nv.y = maxf(nv.y, 0.6)
	return {"skip": true, "vel": nv}

## Хук CombatProjectile при входе в воду. true — предмет отскочил (блинчик), полёт продолжается.
## Иначе — всплеск по классу размера, обычная логика снаряда.
func on_projectile_water(proj: Node, wp: Vector3) -> bool:
	if not enabled or proj == null:
		return false
	var item: StringName = proj.get(&"ammo_id") if proj.get(&"ammo_id") != null else &""
	var vel: Vector3 = proj.get(&"velocity") if proj.get(&"velocity") != null else Vector3.ZERO
	var thrown := bool(proj.get(&"thrown")) if proj.get(&"thrown") != null else false
	var id := proj.get_instance_id()
	var n := int(_skims.get(id, 0))
	if thrown and n < int(_d("skim", "max_skips", 24)):
		var r := skim_bounce(vel, item, calm_at(wp))
		if r.skip:
			_skims[id] = n + 1
			stats.skips += 1
			proj.set(&"velocity", r.vel)
			# маленький всплеск-кольцо на каждом касании (сила падает со скоростью)
			var hv := Vector2(vel.x, vel.z).length()
			if WaterWakes and WaterWakes.has_method(&"splash"):
				WaterWakes.splash(wp, clampf(0.15 + hv * 0.03, 0.15, 0.6))
			if _near_cam(wp):
				droplets(wp, 5 + int(hv * 0.6), 1.2 + hv * 0.12, 0.55, _droplet_color(type_at(wp)), false, 0.03, 0.018)
			scare(wp, 1.2)
			if Perception and Perception.has_method(&"emit"):
				Perception.emit(&"step", wp, 5.0, 0.3, proj.get(&"shooter") as Node)
			if ShowBus and n + 1 == 5:
				ShowBus.emit_event(proj.get(&"shooter") as Node, &"stone_skim", [&"skill", &"fun"], {"skips": n + 1})
			return true
	_skims.erase(id)
	var sz := 0.06
	if item == &"bullet" or item == &"musket_ball":
		sz = 0.02
	elif thrown:
		var dd := Items.get_item(item) if Items else null
		sz = clampf(0.08 + (dd.weight if dd else 0.5) * 0.12, 0.05, 0.9)
	splash(wp, sz, vel.length(), proj.get(&"shooter") as Node)
	return false

## Сколько раз снаряд уже отскочил (тест/HUD).
func skips_of(proj: Node) -> int:
	return int(_skims.get(proj.get_instance_id(), 0)) if proj else 0

# ------------------------------------------------------------------ кадр

func _near_cam(p: Vector3) -> bool:
	var vp := get_viewport() if is_inside_tree() else null
	var cam := vp.get_camera_3d() if vp else null
	if cam == null:
		return true
	return cam.global_position.distance_squared_to(p) < NEAR * NEAR

func _process(dt: float) -> void:
	if not enabled:
		return
	var w := world()
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp else null
	if w == null or cam == null:
		bubble_pool.step(dt)
		drop_pool.step(dt)
		spot_pool.step(dt)
		return
	var cp := cam.global_position
	spot_pool.dry_mul = _dry_mul(w)
	var bm := bubble_pool.material_override as ShaderMaterial
	if bm:
		bm.set_shader_parameter(&"seen_through_surface", 0.0 if cp.y < water_at(cp.x, cp.z) else 1.0)
	_track_bodies(dt, cp)
	var feet := _track_characters(dt, cp)
	_vents_step(dt, cp)
	bubble_pool.step(dt)
	drop_pool.step(dt)
	spot_pool.step(dt)
	critters.step(dt, cp, feet)

func _dry_mul(w: Node) -> float:
	var sun := 0.0
	if w.has_method(&"is_night") and not bool(w.call(&"is_night")):
		sun = 1.0
	var rain := float(w.call(&"rain_intensity")) if w.has_method(&"rain_intensity") else 0.0
	if rain > 0.05:
		return 0.15    # под дождём пятна не сохнут
	return 1.0 + float(_d("drips", "sun_dry", 2.0)) * sun

## П.25: узлы групп watch_groups — вход в воду сверху со скоростью → всплеск по размеру.
func _track_bodies(dt: float, cp: Vector3) -> void:
	_watch_t -= dt
	if _watch_t <= 0.0:
		_watch_t = 0.4
		var groups: Dictionary = data.get("watch_groups", {})
		var seen := {}
		for g: String in groups:
			if g.begins_with("_"):
				continue
			for n in get_tree().get_nodes_in_group(StringName(g)):
				var nd := n as Node3D
				if nd == null or nd.global_position.distance_squared_to(cp) > 3600.0:
					continue
				var id := nd.get_instance_id()
				seen[id] = true
				if not _watch.has(id):
					var cls = groups[g]
					var p := nd.global_position
					_watch[id] = {"node": nd, "y": p.y, "ws": water_at(p.x, p.z), "cls": cls}
				if seen.size() > 96:
					break
		for id in _watch.keys():
			if not seen.has(id):
				_watch.erase(id)
	var emin := float(data.get("entry_min_speed", 1.2))
	for id in _watch.keys():
		var e: Dictionary = _watch[id]
		if not is_instance_valid(e.node):
			_watch.erase(id)
			continue
		var nd := e.node as Node3D
		var p := nd.global_position
		var ws := water_at(p.x, p.z)
		var py: float = e.y
		var pws: float = e.ws
		var vy := (py - p.y) / maxf(dt, 0.001)
		if py >= pws - 0.02 and p.y < ws and vy > emin and ws > ground_at(p.x, p.z) + 0.05:
			var sz := size_of(nd)
			var cls = nd.get_meta(&"water_size_class", e.cls)
			if String(cls) != "auto":
				sz = minf(sz, float(class_props(StringName(cls)).get("max_m", sz)))
			splash(Vector3(p.x, ws, p.z), sz, vy, nd)
		e.y = p.y
		e.ws = ws

## П.22, 23, 27, 28, 29: персонажи у камеры. Возвращает «ноги» в воде (для испуга обитателей).
func _track_characters(dt: float, cp: Vector3) -> Array:
	var feet: Array = []
	var seen := {}
	for n in get_tree().get_nodes_in_group(&"characters"):
		var ch := n as Node3D
		if ch == null or ch.global_position.distance_squared_to(cp) > NEAR * NEAR:
			continue
		var id := ch.get_instance_id()
		seen[id] = true
		var st: Dictionary = _chars.get(id, {})
		if st.is_empty():
			st = {"drip": 0.0, "exhale": randf_range(1.0, 3.0), "step": ch.global_position, "leaf": 0.0}
			_chars[id] = st
		var p := ch.global_position
		var ws := water_at(p.x, p.z)
		var g := ground_at(p.x, p.z)
		var depth := ws - maxf(g, p.y)
		var in_water := p.y < ws - 0.02
		if in_water:
			feet.append(p)
		_drips(ch, st, dt, in_water)
		_exhale(ch, st, dt)
		_step_bubbles(ch, st, p, ws, g, depth, in_water)
		_leaf(ch, st, dt, p)
	for id in _chars.keys():
		if not seen.has(id):
			_chars.erase(id)
	return feet

func _drips(ch: Node3D, st: Dictionary, dt: float, in_water: bool) -> void:
	var wet := float(ch.get_meta(&"wetness", 0.0))
	if in_water or ch.get(&"swimming") == true or wet < float(_d("drips", "min_wetness", 0.12)):
		st.drip = 0.0
		return
	st.drip = float(st.drip) + float(_d("drips", "rate", 9.0)) * wet * wet * dt
	var sz := _rng2(_d("drips", "size", [0.025, 0.07]))
	while float(st.drip) >= 1.0:
		st.drip = float(st.drip) - 1.0
		var a := randf() * TAU
		var r := randf_range(0.05, 0.35)
		var p := ch.global_position + Vector3(cos(a) * r, 0.6, sin(a) * r)
		var hit := _ground_hit(p, ch)
		wet_spot(hit[0], randf_range(sz.x, sz.y) * lerpf(0.6, 1.0, wet), hit[1])

## Луч вниз (камни, доски, рельеф); иначе высота рельефа. → [точка, нормаль]
func _ground_hit(p: Vector3, exclude: Node) -> Array:
	var w3 := get_viewport().world_3d if is_inside_tree() else null
	if w3:
		var q := PhysicsRayQueryParameters3D.create(p, p + Vector3.DOWN * 2.5)
		if exclude is CollisionObject3D:
			q.exclude = [(exclude as CollisionObject3D).get_rid()]
		var hit := w3.direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			return [hit.position, hit.normal]
	var g := ground_at(p.x, p.z)
	var w := world()
	var nrm := Vector3.UP
	if w and w.has_method(&"normal_at"):
		nrm = w.call(&"normal_at", p.x, p.z)
	return [Vector3(p.x, g, p.z), nrm]

func _head_under(ch: Node) -> bool:
	if ch.has_method(&"is_underwater"):
		return bool(ch.call(&"is_underwater"))
	var nd := ch as Node3D
	var hp := nd.global_position + Vector3.UP * 1.6
	return hp.y < water_at(hp.x, hp.z) - 0.05

func _head_pos(ch: Node3D) -> Vector3:
	var cam = ch.get(&"camera")
	if cam is Camera3D:
		var c := cam as Camera3D
		return c.global_position - c.global_transform.basis.z * 0.18 - c.global_transform.basis.y * 0.08
	return ch.global_position + Vector3.UP * 1.55

func _exhale(ch: Node3D, st: Dictionary, dt: float) -> void:
	if not _head_under(ch):
		st.exhale = randf_range(0.6, 1.4)
		return
	st.exhale = float(st.exhale) - dt
	if float(st.exhale) > 0.0:
		return
	var per := _rng2(_d("exhale", "period", [2.6, 4.8]))
	var cnt := _rng2(_d("exhale", "count", [6, 12]))
	st.exhale = randf_range(per.x, per.y)
	stats.exhale += 1
	var hp := _head_pos(ch)
	# выдох: пара крупных «шапочек» и россыпь мелких, вылетают вперёд-вверх
	bubbles(hp, int(randf_range(cnt.x, cnt.y)), 0.006, 0.02, 0.05)
	bubble_pool.add(hp, Vector3(0, 0.2, 0), randf_range(0.026, 0.038), 12.0, Color(0.85, 0.95, 1.0, 0.9))

func _step_bubbles(ch: Node3D, st: Dictionary, p: Vector3, ws: float, g: float, depth: float, in_water: bool) -> void:
	var dr := _rng2(_d("step_bubbles", "depth", [0.08, 1.2]))
	var prev: Vector3 = st.step
	var d := Vector2(p.x - prev.x, p.z - prev.z).length()
	if d < float(_d("step_bubbles", "stride", 0.65)):
		return
	st.step = p
	if not in_water or ch.get(&"swimming") == true or depth < dr.x or depth > dr.y:
		return
	if p.y > g + 0.25:
		return   # не стоит на дне
	stats.step_bubbles += 1
	var cnt := _rng2(_d("step_bubbles", "count", [2, 6]))
	var fp := Vector3(p.x, g + 0.02, p.z)
	bubbles(fp, int(randf_range(cnt.x, cnt.y)), 0.005, 0.012, 0.08)
	scare(fp, 0.6, 0.6)
	if InteractionField and InteractionField.has_method(&"stamp"):
		InteractionField.stamp(fp, 0.25, &"wet_step", 0.6)

func _leaf(ch: Node3D, st: Dictionary, dt: float, p: Vector3) -> void:
	st.leaf = maxf(0.0, float(st.leaf) - dt)
	if float(st.leaf) > 0.0:
		return
	var v: Vector3 = ch.get(&"velocity") if ch.get(&"velocity") is Vector3 else Vector3.ZERO
	if Vector2(v.x, v.z).length() < 0.8:
		return
	var w := world()
	if w == null or not w.has_method(&"vegetation_drag"):
		return
	# касание листвы — по густоте растительности под ногами (общий запрос мира)
	var veg := float(w.call(&"vegetation_drag", p.x, p.z))
	if veg < 0.15:
		return
	if leaf_touch(p + Vector3(v.x, 0.0, v.z).normalized() * 0.4 + Vector3.UP * 1.0, 0.55) > 0:
		st.leaf = float(_d("leaf_drops", "cooldown", 2.5)) * randf_range(0.7, 1.3)

## П.23: струйки пузырей со дна у камеры (сетка 6 м, детерминированно по клетке; плотность — тип).
func _vents_step(dt: float, cp: Vector3) -> void:
	var c2 := Vector2(cp.x, cp.z)
	if c2.distance_to(_vent_center) > 6.0:
		_vent_center = c2
		_vents.clear()
		var cs := 6.0
		var cx0 := floori(cp.x / cs)
		var cz0 := floori(cp.z / cs)
		for dx in range(-3, 4):
			for dz in range(-3, 4):
				var cx := cx0 + dx
				var cz := cz0 + dz
				var x := (cx + WaterCritters._hash(cx, cz, 41)) * cs
				var z := (cz + WaterCritters._hash(cx, cz, 43)) * cs
				var dep := depth_at(x, z)
				if dep < 0.6:
					continue
				var t := type_at(Vector3(x, 0, z))
				var rate := float(type_props(t).get("vent_rate", 0.0))
				# vent_rate — струек на 100 м²; клетка 36 м²
				if WaterCritters._hash(cx, cz, 47) > rate * 0.36:
					continue
				_vents.append([Vector3(x, ground_at(x, z) + 0.02, z), 0.25 + 0.9 * WaterCritters._hash(cx, cz, 53), 0.0])
	var under := cp.y < water_at(cp.x, cp.z)
	for v: Array in _vents:
		var vp: Vector3 = v[0]
		if not under and vp.distance_squared_to(cp) > 400.0:
			continue
		v[2] = float(v[2]) + float(v[1]) * dt
		while float(v[2]) >= 1.0:
			v[2] = float(v[2]) - 1.0
			stats.vents += 1
			bubble_pool.add(vp + Vector3(randf_range(-0.02, 0.02), 0.0, randf_range(-0.02, 0.02)),
				Vector3(0, 0.1, 0), randf_range(0.005, 0.012), 30.0, Color(0.8, 0.92, 0.98, 0.8))
