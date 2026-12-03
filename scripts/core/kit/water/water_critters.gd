class_name WaterCritters
extends MultiMeshInstance3D
## Мелкие обитатели у поверхности воды (WaterKit, v5.3, п.27): мальки, водомерки… — общий тип
## «small water critters». Виды и где живут — в assets/data/kit/water.json (critters, types.*.critters).
## Клетки 8×8 м вокруг камеры: в клетке с водой подходящей глубины — свои особи (число и места
## детерминированы клеткой — вернёшься, а они там же). Бродят у «дома», от ноги/всплеска разбегаются.
## Один MultiMesh, CPU-симуляция в массивах; шейдер shaders/kit/water/surface_critter.gdshader.

const CELL := 8.0
const STRIDE := 20

var cap := 160
var radius := 22.0
## Колбэки мира (ставит WaterKit): depth_fn(x, z) -> float (глубина воды, ≤0 — суша),
## water_fn(x, z) -> float (поверхность), kinds_fn(x, z) -> Array[StringName] (кто живёт тут).
var depth_fn: Callable
var water_fn: Callable
var kinds_fn: Callable
var kinds: Dictionary = {}           # имя вида → данные (из water.json)

var count := 0
var _kind_id: Array[StringName] = []
var _p := PackedVector3Array()
var _v := PackedVector3Array()
var _home := PackedVector3Array()
var _cell := PackedInt64Array()
var _fear := PackedFloat32Array()     # > 0 — бежит (сек)
var _ph := PackedFloat32Array()
var _buf := PackedFloat32Array()
var _cells: Dictionary = {}           # ключ клетки → true (заселена)
var _scan_t := 0.0
var _center := Vector2(INF, INF)

func _init(p_cap: int = 160, shader: Shader = null) -> void:
	cap = p_cap
	name = "KitWaterCritters"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	top_level = true
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	var pm := PlaneMesh.new()
	pm.size = Vector2.ONE
	mm.mesh = pm
	mm.instance_count = cap
	mm.visible_instance_count = 0
	multimesh = mm
	if shader:
		var m := ShaderMaterial.new()
		m.shader = shader
		# рисовать ДО воды: прозрачная гладь ложится сверху и подкрашивает мальков (иначе они
		# «висят» поверх воды неестественного цвета)
		m.render_priority = -1
		material_override = m
	_kind_id.resize(cap)
	_p.resize(cap); _v.resize(cap); _home.resize(cap); _cell.resize(cap)
	_fear.resize(cap); _ph.resize(cap)
	_buf.resize(cap * STRIDE)
	custom_aabb = AABB(Vector3(-4000, -400, -4000), Vector3(8000, 800, 8000))

static func _key(cx: int, cz: int) -> int:
	return (cx + 100000) * 200003 + (cz + 100000)

static func _hash(cx: int, cz: int, salt: int) -> float:
	var h := (cx * 73856093) ^ (cz * 19349663) ^ (salt * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	return float((h ^ (h >> 16)) & 0xFFFF) / 65535.0

func clear() -> void:
	count = 0
	_cells.clear()
	multimesh.visible_instance_count = 0

## Пугнуть всех в радиусе (нога, всплеск, брошенный камень): бегут от точки.
func scare(pos: Vector3, radius_m: float, strength := 1.0) -> int:
	var n := 0
	for i in count:
		var d := Vector2(_p[i].x - pos.x, _p[i].z - pos.z)
		var k: Dictionary = kinds.get(_kind_id[i], {})
		var r := radius_m + float(k.get("flee", 1.0)) * 0.5
		if d.length() < r:
			var dir := d.normalized() if d.length() > 0.01 else Vector2.from_angle(randf() * TAU)
			dir = dir.rotated(randf_range(-0.5, 0.5))
			var sp := float(k.get("flee_speed", 2.0)) * clampf(strength, 0.5, 1.5)
			_v[i] = Vector3(dir.x, 0.0, dir.y) * sp
			_fear[i] = randf_range(0.5, 0.9)
			n += 1
	return n

## Пугалки-«ноги»: позиции ступающих (WaterKit передаёт персонажей в воде у камеры).
func step(dt: float, cam: Vector3, feet: Array) -> void:
	_scan_t -= dt
	var c2 := Vector2(cam.x, cam.z)
	if _scan_t <= 0.0 or c2.distance_to(_center) > CELL * 0.5:
		_scan_t = 0.5
		_center = c2
		_rescan(cam)
	for f: Vector3 in feet:
		for i in count:
			if _fear[i] > 0.0:
				continue
			var k: Dictionary = kinds.get(_kind_id[i], {})
			var d := Vector2(_p[i].x - f.x, _p[i].z - f.z)
			if d.length() < float(k.get("flee", 1.0)):
				var dir := d.normalized() if d.length() > 0.01 else Vector2.RIGHT
				dir = dir.rotated(randf_range(-0.6, 0.6))
				_v[i] = Vector3(dir.x, 0.0, dir.y) * float(k.get("flee_speed", 2.0))
				_fear[i] = randf_range(0.5, 0.9)
	for i in count:
		_sim(i, dt)
	_upload()

func _sim(i: int, dt: float) -> void:
	var k: Dictionary = kinds.get(_kind_id[i], {})
	var p := _p[i]
	var v := _v[i]
	_ph[i] += dt * (3.0 + v.length() * 6.0)
	if _fear[i] > 0.0:
		_fear[i] -= dt
		v *= 1.0 - 1.2 * dt
	else:
		# бродить у дома: мягкий поворот к случайной точке рядом с домом
		var h := _home[i]
		var to := Vector3(h.x - p.x, 0.0, h.z - p.z)
		var wander := Vector3(sin(_ph[i] * 0.37 + i), 0.0, cos(_ph[i] * 0.29 + i * 1.7)) * 0.35
		var want := (to * 0.3 + wander).limit_length(0.35 if not bool(k.get("surface", false)) else 0.22)
		# водомерки двигаются рывками (гребок — скольжение)
		if bool(k.get("surface", false)):
			var pulse := maxf(0.0, sin(_ph[i] * 1.3)) * 2.2
			want *= pulse
		v = v.lerp(want, clampf(dt * 2.0, 0.0, 1.0))
	var np := p + v * dt
	# не выходить на сушу и туда, где мельче/глубже, чем живёт вид
	if depth_fn.is_valid():
		var dmin: float = (k.get("depth", [0.05, 99.0]) as Array)[0]
		var dd: float = depth_fn.call(np.x, np.z)
		if dd < dmin:
			v = -v * 0.6
			np = p
	var ws: float = water_fn.call(np.x, np.z) if water_fn.is_valid() else np.y
	if bool(k.get("surface", false)):
		np.y = ws + 0.004
	else:
		np.y = ws - 0.06 - 0.06 * sin(i * 1.7)
	_p[i] = np
	_v[i] = v

func _rescan(cam: Vector3) -> void:
	var ccx := floori(cam.x / CELL)
	var ccz := floori(cam.z / CELL)
	var rc := ceili(radius / CELL)
	var want := {}
	for dx in range(-rc, rc + 1):
		for dz in range(-rc, rc + 1):
			var cx := ccx + dx
			var cz := ccz + dz
			var cc := Vector2((cx + 0.5) * CELL, (cz + 0.5) * CELL)
			if cc.distance_to(Vector2(cam.x, cam.z)) > radius + CELL * 0.7:
				continue
			want[_key(cx, cz)] = Vector2i(cx, cz)
	# снять ушедшие клетки
	var i := 0
	while i < count:
		if not want.has(_cell[i]):
			_cells.erase(_cell[i])
			_remove(i)
			continue
		i += 1
	for key: int in want:
		if _cells.has(key):
			continue
		_cells[key] = true
		var c: Vector2i = want[key]
		_populate(c.x, c.y, key)

func _populate(cx: int, cz: int, key: int) -> void:
	if not kinds_fn.is_valid() or not depth_fn.is_valid():
		return
	var cc := Vector2((cx + 0.5) * CELL, (cz + 0.5) * CELL)
	var names: Array = kinds_fn.call(cc.x, cc.y)
	var salt := 0
	for kn in names:
		var k: Dictionary = kinds.get(StringName(kn), {})
		if k.is_empty():
			continue
		var dr: Array = k.get("depth", [0.05, 99.0])
		var n := int(float(k.get("per_cell", 2)) * (0.4 + 0.9 * _hash(cx, cz, 7 + salt)))
		# стайка: мальки держатся кучкой у одной точки клетки
		var sx := _hash(cx, cz, 11 + salt) * CELL
		var sz := _hash(cx, cz, 13 + salt) * CELL
		for j in n:
			if count >= cap:
				return
			var ox := sx + (_hash(cx, cz, 100 + j + salt * 31) - 0.5) * 2.4
			var oz := sz + (_hash(cx, cz, 200 + j + salt * 31) - 0.5) * 2.4
			var x := cx * CELL + ox
			var z := cz * CELL + oz
			var d: float = depth_fn.call(x, z)
			if d < float(dr[0]) or d > float(dr[1]):
				continue
			var ws: float = water_fn.call(x, z) if water_fn.is_valid() else 0.0
			var i := count
			count += 1
			_kind_id[i] = StringName(kn)
			_p[i] = Vector3(x, ws, z)
			_home[i] = _p[i]
			_v[i] = Vector3.ZERO
			_cell[i] = key
			_fear[i] = 0.0
			_ph[i] = _hash(cx, cz, 300 + j) * 20.0
		salt += 1

func _remove(i: int) -> void:
	count -= 1
	if i != count:
		_kind_id[i] = _kind_id[count]; _p[i] = _p[count]; _v[i] = _v[count]; _home[i] = _home[count]
		_cell[i] = _cell[count]; _fear[i] = _fear[count]; _ph[i] = _ph[count]

func kind_of(i: int) -> StringName:
	return _kind_id[i]

func position_of(i: int) -> Vector3:
	return _p[i]

func fear_of(i: int) -> float:
	return _fear[i]

func _upload() -> void:
	var mm := multimesh
	if count == 0:
		mm.visible_instance_count = 0
		return
	var b := _buf
	for i in count:
		var k: Dictionary = kinds.get(_kind_id[i], {})
		var s := float(k.get("size", 0.03))
		var surf := bool(k.get("surface", false))
		var v := _v[i]
		var hv := Vector2(v.x, v.z)
		var fwd := Vector2(sin(i * 2.39), cos(i * 2.39)) if hv.length() < 0.02 else hv.normalized()
		# локальная -Z — вперёд; X — поперёк. Водомерка: квад шире (лапки).
		var w := s * (2.6 if surf else 0.55)
		var l := s * (2.2 if surf else 1.0)
		var zx := -fwd.x * l
		var zz := -fwd.y * l
		var xx := fwd.y * w
		var xz := -fwd.x * w
		var o := i * STRIDE
		var p := _p[i]
		b[o] = xx; b[o + 1] = 0.0; b[o + 2] = zx; b[o + 3] = p.x
		b[o + 4] = 0.0; b[o + 5] = s; b[o + 6] = 0.0; b[o + 7] = p.y
		b[o + 8] = xz; b[o + 9] = 0.0; b[o + 10] = zz; b[o + 11] = p.z
		var col: Array = k.get("color", [0.3, 0.3, 0.3])
		b[o + 12] = float(col[0]); b[o + 13] = float(col[1]); b[o + 14] = float(col[2])
		b[o + 15] = 0.9 if not surf else 1.0
		b[o + 16] = 1.0 if surf else 0.0
		b[o + 17] = _ph[i]
		b[o + 18] = clampf(v.length() / 2.0, 0.0, 1.0)
		b[o + 19] = 0.0
	mm.buffer = b
	mm.visible_instance_count = count
