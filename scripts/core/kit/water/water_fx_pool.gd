class_name WaterFxPool
extends MultiMeshInstance3D
## Пул мелких водных частиц ядра «конструктора» (WaterKit, v5.3): один MultiMesh, симуляция на CPU
## в упакованных массивах (без узлов на частицу), выгрузка одним буфером. Режимы:
##   BUBBLE  — пузырь: всплывает (скорость по размеру), колышется, лопается у поверхности воды;
##   DROPLET — капля: летит по баллистике, падает в воду (гаснет) или на сушу (→ мокрое пятно);
##   SPOT    — мокрое пятно на земле/камне: лежит плоско по нормали, сохнет (размер и сила падают).
## Поведение и цвета задаёт WaterKit по данным (assets/data/kit/water.json); пул ничего не знает
## о моделях и острове — нужен только «пол» и «вода» через колбэки ground_fn / water_fn.

enum { BUBBLE, DROPLET, SPOT }

const STRIDE := 20                     # 12 трансформ + 4 цвет + 4 custom

var mode := BUBBLE
var cap := 256
var count := 0
## Колбэки мира: ground_fn(x, z) -> float, water_fn(x, z) -> float (поверхность воды).
var ground_fn: Callable
var water_fn: Callable
## Капля упала на сушу → spot_fn(pos: Vector3, size: float) (WaterKit ставит пятно).
var spot_fn: Callable
## Пятна: множитель скорости высыхания (солнце/дождь, ставит WaterKit каждый кадр).
var dry_mul := 1.0
var gravity := 12.0

# состояние частиц (структура массивов)
var _p := PackedVector3Array()
var _v := PackedVector3Array()
var _n := PackedVector3Array()        # SPOT: нормаль поверхности
var _life := PackedFloat32Array()
var _max := PackedFloat32Array()
var _size := PackedFloat32Array()
var _seed := PackedFloat32Array()
var _flag := PackedByteArray()         # DROPLET: 1 — оставить пятно на суше
var _col := PackedColorArray()
var _buf := PackedFloat32Array()

func _init(p_mode: int = BUBBLE, p_cap: int = 256, shader: Shader = null) -> void:
	mode = p_mode
	cap = p_cap
	name = ["KitBubbles", "KitDroplets", "KitWetSpots"][mode]
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	top_level = true
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	var mesh: Mesh
	if mode == SPOT:
		var pm := PlaneMesh.new()
		pm.size = Vector2.ONE
		mesh = pm
	else:
		var q := QuadMesh.new()
		q.size = Vector2.ONE
		mesh = q
	mm.mesh = mesh
	mm.instance_count = cap
	mm.visible_instance_count = 0
	multimesh = mm
	if shader:
		var m := ShaderMaterial.new()
		m.shader = shader
		# Пузыри и капли рисуются ПОСЛЕ воды: они не пишут глубину, а сортировка прозрачных
		# по центру AABB (у пула он огромный) ставила гладь океана поверх — частиц не было видно.
		# Пятна — до воды (лежат на земле, под водой их скроет гладь).
		m.render_priority = 10 if mode != SPOT else -1
		material_override = m
	_p.resize(cap); _v.resize(cap); _n.resize(cap); _life.resize(cap); _max.resize(cap)
	_size.resize(cap); _seed.resize(cap); _flag.resize(cap); _col.resize(cap)
	_buf.resize(cap * STRIDE)
	# большие границы: частицы разбросаны вокруг камеры, отсечение по AABB не нужно
	custom_aabb = AABB(Vector3(-4000, -400, -4000), Vector3(8000, 800, 8000))

## Добавить частицу. Пул полон — вытесняется самая старая по доле жизни (случайная из первых).
func add(pos: Vector3, vel: Vector3, size: float, life: float, col: Color, flag := 0, nrm := Vector3.UP) -> int:
	var i := count
	if count >= cap:
		i = randi() % cap
	else:
		count += 1
	_p[i] = pos
	_v[i] = vel
	_n[i] = nrm
	_life[i] = life
	_max[i] = life
	_size[i] = size
	_seed[i] = randf()
	_flag[i] = flag
	_col[i] = col
	return i

func clear() -> void:
	count = 0
	multimesh.visible_instance_count = 0

func position_of(i: int) -> Vector3:
	return _p[i]

func size_of(i: int) -> float:
	return _size[i]

func life_of(i: int) -> float:
	return _life[i]

func _kill(i: int) -> void:
	count -= 1
	if i != count:
		_p[i] = _p[count]; _v[i] = _v[count]; _n[i] = _n[count]; _life[i] = _life[count]
		_max[i] = _max[count]; _size[i] = _size[count]; _seed[i] = _seed[count]
		_flag[i] = _flag[count]; _col[i] = _col[count]

func step(dt: float) -> void:
	var i := 0
	while i < count:
		_life[i] -= dt * (dry_mul if mode == SPOT else 1.0)
		if _life[i] <= 0.0:
			_kill(i)
			continue
		match mode:
			BUBBLE:
				if not _step_bubble(i, dt):
					_kill(i)
					continue
			DROPLET:
				if not _step_droplet(i, dt):
					_kill(i)
					continue
		i += 1
	_upload()

func _step_bubble(i: int, dt: float) -> bool:
	var p := _p[i]
	var s := _size[i]
	# всплытие: мелкие ~0.15 м/с, крупные до ~0.45 м/с; колыхание по спирали
	var rise := clampf(0.12 + s * 9.0, 0.12, 0.45)
	var v := _v[i]
	v = v.lerp(Vector3(0.0, rise, 0.0), clampf(dt * 3.0, 0.0, 1.0))
	var ph := _seed[i] * TAU + (_max[i] - _life[i]) * (7.0 + _seed[i] * 6.0)
	var wob := Vector3(cos(ph), 0.0, sin(ph)) * (0.05 + s * 2.0)
	p += (v + wob) * dt
	_v[i] = v
	_p[i] = p
	if water_fn.is_valid():
		var ws: float = water_fn.call(p.x, p.z)
		if p.y >= ws - s * 0.5:
			return false   # лопнул у поверхности
	return true

func _step_droplet(i: int, dt: float) -> bool:
	var v := _v[i]
	v.y -= gravity * dt
	v *= 1.0 - 0.15 * dt
	var p := _p[i] + v * dt
	_v[i] = v
	_p[i] = p
	if v.y > 0.0:
		return true
	var ws := -INF
	if water_fn.is_valid():
		ws = water_fn.call(p.x, p.z)
	if p.y <= ws:
		return false    # упала в воду
	if ground_fn.is_valid():
		var g: float = ground_fn.call(p.x, p.z)
		if p.y <= g:
			if _flag[i] == 1 and spot_fn.is_valid() and g > ws:
				spot_fn.call(Vector3(p.x, g, p.z), _size[i] * 2.6)
			return false
	return true

func _upload() -> void:
	var mm := multimesh
	if count == 0:
		mm.visible_instance_count = 0
		return
	var b := _buf
	for i in count:
		var o := i * STRIDE
		var p := _p[i]
		var s := _size[i]
		var k := _life[i] / maxf(_max[i], 0.001)
		var c := _col[i]
		if mode == SPOT:
			var n := _n[i]
			var t := Vector3(1, 0, 0) if absf(n.x) < 0.9 else Vector3(0, 0, 1)
			var bx := (t - n * t.dot(n)).normalized()
			var bz := bx.cross(n)
			# поворот пятна по зерну, чтобы лепестки не смотрели одинаково
			var a := _seed[i] * TAU
			var rx := (bx * cos(a) + bz * sin(a)) * s
			var rz := (bz * cos(a) - bx * sin(a)) * s
			var ny := n * s
			b[o] = rx.x; b[o + 1] = ny.x; b[o + 2] = rz.x; b[o + 3] = p.x + n.x * 0.012
			b[o + 4] = rx.y; b[o + 5] = ny.y; b[o + 6] = rz.y; b[o + 7] = p.y + n.y * 0.012
			b[o + 8] = rx.z; b[o + 9] = ny.z; b[o + 10] = rz.z; b[o + 11] = p.z + n.z * 0.012
			# сила: быстро намокает, долго сохнет
			c.a = clampf(minf(k * 1.4, (1.0 - k) * 30.0 + 0.2), 0.0, 1.0)
		else:
			b[o] = s; b[o + 1] = 0.0; b[o + 2] = 0.0; b[o + 3] = p.x
			b[o + 4] = 0.0; b[o + 5] = s; b[o + 6] = 0.0; b[o + 7] = p.y
			b[o + 8] = 0.0; b[o + 9] = 0.0; b[o + 10] = s; b[o + 11] = p.z
			var fade := clampf(k * 6.0, 0.0, 1.0) * clampf((1.0 - k) * 12.0 + 0.3, 0.0, 1.0)
			c.a *= fade
		b[o + 12] = c.r; b[o + 13] = c.g; b[o + 14] = c.b; b[o + 15] = c.a
		if mode == DROPLET:
			var v := _v[i]
			b[o + 16] = v.x; b[o + 17] = v.y; b[o + 18] = v.z; b[o + 19] = 0.035
		elif mode == BUBBLE:
			# x — сплюснутость (крупные пузыри — «шапочки»), y — фаза колыхания формы
			b[o + 16] = clampf((s - 0.012) / 0.03, 0.0, 1.0); b[o + 17] = _seed[i] * 37.0
			b[o + 18] = 0.0; b[o + 19] = 0.0
		else:
			b[o + 16] = _seed[i]; b[o + 17] = 0.0; b[o + 18] = 0.0; b[o + 19] = 0.0
	# хвост буфера не трогаем: видимы только первые count экземпляров
	mm.buffer = b
	mm.visible_instance_count = count
