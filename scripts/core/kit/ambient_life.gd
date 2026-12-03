extends Node
## Набор (docs/CORE_KIT.md): «Живность рядом» — мелкая жизнь вокруг игрока, которая реагирует на
## шаги, неподвижность, раны и выстрелы. Не зависит от сеттинга: типы роёв и опор описаны в
## assets/data/ambient_life.json (зоны, часы, погода, цвета, размеры); о мире система спрашивает
## только AmbientEnv. Рисуется одним MultiMesh на тип (пул), память — сотни байт на особь.
##   hop_burst   — кузнечики выпрыгивают из травы из-под ног (1–2 прыжка и прячутся);
##   rise_burst  — мошкара поднимается столбиком от шага и рассеивается;
##   flutter     — бабочки перелетают и садятся на растения; садятся на долго стоящего игрока,
##                 улетают, когда он двинется или рядом выстрел;
##   glow_drift  — светлячки ночью дрейфуют и мигают, разлетаются от проходящего;
##   orbit       — мухи кружат над раненым, грязным, окровавленным (и над целями группы fly_attractor).
## Пружина опоры (perch): птица садится на ветку/вайю или взлетает — эта часть кроны прогибается
## и качается (shaders/kit/perch_spring.gdshaderinc, глобальные perch_spring_*).

const DATA_PATH := "res://assets/data/ambient_life.json"
const CAM_RANGE := 45.0
const STEP_LEN := 0.75

var data: Dictionary = {}
var enabled := true
## Множитель плотности (пресеты графики, полигон).
var density := 1.0
## Принудительно активный тип в тестах/на полигоне: id -> true (игнорирует часы/погоду/зону).
var force: Dictionary = {}

var _swarms: Dictionary = {}      # id -> {cfg, mmi, items: Array[Dictionary], mesh_kind}
var _root: Node3D
var _rng := RandomNumberGenerator.new()
var _actors: Dictionary = {}      # instance_id -> {last: Vector3, still: float, hp: float, hurt_t: float}
var _clock := 0.0
var _scares: Array = []           # [{pos, r, t}]
var _perch_prev: Dictionary = {}  # instance_id -> {state, pos}
var _springs: Array = [{}, {}]    # {pos, radius, amp, hz, damp, t, dir}
var stats := {"steps": 0, "perch_kicks": 0}
## Что последним передано шейдерам (perch_spring_*) — для тестов и отладки.
var shader_values: Dictionary = {}

func _ready() -> void:
	_rng.randomize()
	_load()
	process_priority = 50
	var per := get_node_or_null(^"/root/Perception")
	if per and per.has_signal(&"stimulus"):
		per.connect(&"stimulus", _on_stimulus)
	var st := get_node_or_null(^"/root/Settings")
	if st and st.has_signal(&"graphics_changed"):
		st.connect(&"graphics_changed", _apply_preset_density)
	_apply_preset_density()

## Плотность живности по пресету графики (data.density_by_preset: [низкий, средний, высокий, ультра]).
func _apply_preset_density() -> void:
	var tbl: Array = data.get("density_by_preset", [])
	var st := get_node_or_null(^"/root/Settings")
	if tbl.is_empty() or st == null:
		return
	var q := clampi(int(st.get(&"graphics_quality")), 0, tbl.size() - 1)
	density = float(tbl[q])

func _load() -> void:
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		push_warning("AmbientLife: нет %s" % DATA_PATH)
		return
	var d: Variant = JSON.parse_string(f.get_as_text())
	if d is Dictionary:
		data = d

func swarm_cfg(id: StringName) -> Dictionary:
	return (data.get("swarms", {}) as Dictionary).get(String(id), {})

func active_count(id: StringName) -> int:
	var s: Dictionary = _swarms.get(id, {})
	return (s.get("items", []) as Array).size()

func items(id: StringName) -> Array:
	var s: Dictionary = _swarms.get(id, {})
	return s.get("items", [])

## Сбросить всех (смена мира, полигон).
func clear() -> void:
	for id in _swarms:
		(_swarms[id].items as Array).clear()
	_actors.clear()
	_perch_prev.clear()
	_springs = [{}, {}]
	_write_springs()

# ---------------------------------------------------------------- кадр

func _process(dt: float) -> void:
	if not enabled or data.is_empty():
		return
	var cam := get_viewport().get_camera_3d() if get_viewport() else null
	if cam == null:
		return
	if not _ensure_root():
		return
	tick(minf(dt, 0.1), cam.global_position)

## Один шаг симуляции (тесты зовут напрямую).
func tick(dt: float, cp: Vector3) -> void:
	_ensure_root()
	_clock += dt
	var hour := AmbientEnv.hour()
	var rain := AmbientEnv.rain()
	var wind := AmbientEnv.wind()
	var actors := AmbientEnv.actors_near(cp, CAM_RANGE)
	_track_actors(dt, actors, hour, rain, wind)
	for id in (data.get("swarms", {}) as Dictionary):
		var sid := StringName(id)
		var cfg: Dictionary = data.swarms[id]
		var ok := _conditions_ok(sid, cfg, hour, rain, wind)
		var s := _swarm(sid)
		match String(cfg.get("behaviour", "")):
			"hop_burst":
				_sim_hop(s, dt)
			"rise_burst":
				_sim_rise(s, dt)
			"flutter":
				_sim_flutter(s, cfg, dt, cp, actors, ok)
			"glow_drift":
				_sim_glow(s, cfg, dt, cp, actors, ok)
			"orbit":
				_sim_orbit(s, cfg, dt, cp, ok)
		_draw(s)
	_tick_perch(dt, cp)
	for i in range(_scares.size() - 1, -1, -1):
		if _clock - float(_scares[i].t) > 0.6:
			_scares.remove_at(i)

func _conditions_ok(id: StringName, cfg: Dictionary, hour: float, rain: float, wind: float) -> bool:
	if force.get(id, false):
		return true
	if not AmbientEnv.in_hours(hour, cfg.get("hours", [])):
		return false
	if rain > float(cfg.get("max_rain", 1.0)) or wind > float(cfg.get("max_wind", 99.0)):
		return false
	return true

func _zone_ok(cfg: Dictionary, id: StringName, p: Vector3) -> bool:
	if force.get(id, false):
		return true
	var zs: Array = cfg.get("zones", [])
	if zs.is_empty():
		return AmbientEnv.is_land(p)
	return String(AmbientEnv.zone_at(p)) in zs

# ---------------------------------------------------------------- актёры: шаги, неподвижность, раны

func _track_actors(dt: float, actors: Array, hour: float, rain: float, wind: float) -> void:
	var seen := {}
	for a in actors:
		var nd: Node3D = a.get("node")
		if nd == null:
			continue
		var id := nd.get_instance_id()
		seen[id] = true
		var st: Dictionary = _actors.get(id, {})
		var p: Vector3 = a.pos
		if st.is_empty():
			st = {"last": p, "still": 0.0, "hurt_t": -999.0, "hp": float(nd.get(&"health")) if nd.get(&"health") != null else -1.0}
			_actors[id] = st
		var hv := Vector2((a.vel as Vector3).x, (a.vel as Vector3).z).length()
		st.still = st.still + dt if hv < 0.12 else 0.0
		st.speed = hv
		if nd.get(&"health") != null:
			var h := float(nd.get(&"health"))
			if h < float(st.hp) - 0.5:
				st.hurt_t = _clock
			st.hp = h
		var last: Vector3 = st.last
		var dd := Vector2(p.x - last.x, p.z - last.z).length()
		if dd > 4.0:
			st.last = p
		elif dd >= STEP_LEN and bool(a.get("ground", true)):
			st.last = p
			on_step(p, hv, a.get("vel", Vector3.ZERO), hour, rain, wind)
	for id in _actors.keys():
		if not seen.has(id):
			_actors.erase(id)

## Шаг актёра в точке p (вызывается автоматически; поле взаимодействия может звать само).
func on_step(p: Vector3, speed: float, vel: Vector3, hour: float = -1.0, rain: float = -1.0, wind: float = -1.0) -> void:
	stats.steps += 1
	if hour < 0.0:
		hour = AmbientEnv.hour()
		rain = AmbientEnv.rain()
		wind = AmbientEnv.wind()
	var run_k := clampf(speed / 3.0, 0.6, 1.8)
	for id in (data.get("swarms", {}) as Dictionary):
		var cfg: Dictionary = data.swarms[id]
		if String(cfg.get("trigger", "")) != "step":
			continue
		var sid := StringName(id)
		if not _conditions_ok(sid, cfg, hour, rain, wind) or not _zone_ok(cfg, sid, p):
			continue
		if _rng.randf() > float(cfg.get("chance", 1.0)) * minf(run_k, 1.2) * density:
			continue
		var rng_n: Array = cfg.get("per_step", [1, 1])
		var n := int(round(_rng.randi_range(int(rng_n[0]), int(rng_n[1])) * run_k * density))
		match String(cfg.behaviour):
			"hop_burst":
				_spawn_hops(_swarm(sid), cfg, p, vel, n)
			"rise_burst":
				_spawn_rise(_swarm(sid), cfg, p, n)

# ---------------------------------------------------------------- кузнечики

func _spawn_hops(s: Dictionary, cfg: Dictionary, p: Vector3, vel: Vector3, n: int) -> void:
	var items_: Array = s.items
	var pool := int(cfg.get("pool", 32))
	var rr: Array = cfg.get("radius", [0.3, 1.2])
	var fwd := Vector3(vel.x, 0, vel.z)
	fwd = fwd.normalized() if fwd.length() > 0.05 else Vector3.FORWARD.rotated(Vector3.UP, _rng.randf() * TAU)
	for i in n:
		if items_.size() >= pool:
			break
		var ang := _rng.randf_range(-1.6, 1.6)
		var dir := fwd.rotated(Vector3.UP, ang)
		var q := p + dir * _rng.randf_range(float(rr[0]), float(rr[1]))
		var g := AmbientEnv.ground(q.x, q.z)
		if g < AmbientEnv.water_level():
			continue
		q.y = g + 0.02
		var hops: Array = cfg.get("hops", [1, 2])
		items_.append({"p": q, "v": Vector3.ZERO, "age": 0.0, "life": _rng.randf_range(float(cfg.life[0]), float(cfg.life[1])),
			"wait": _rng.randf_range(0.0, 0.25), "hops": _rng.randi_range(int(hops[0]), int(hops[1])),
			"away": (q - p).normalized() if (q - p).length() > 0.01 else dir, "air": false,
			"col": _pick_color(cfg), "sc": float(cfg.size) * _rng.randf_range(0.85, 1.15), "ph": _rng.randf() * TAU,
			"hz": 0.0, "glow": 0.0, "rest": 1.0, "yaw": _rng.randf() * TAU, "cfg": cfg})

func _sim_hop(s: Dictionary, dt: float) -> void:
	var items_: Array = s.items
	for i in range(items_.size() - 1, -1, -1):
		var it: Dictionary = items_[i]
		it.age += dt
		if it.age > it.life:
			items_.remove_at(i)
			continue
		if it.air:
			it.v.y -= 9.8 * dt
			it.p += it.v * dt
			var g := AmbientEnv.ground(it.p.x, it.p.z)
			if it.p.y <= g + 0.02 and it.v.y < 0.0:
				it.p.y = g + 0.02
				it.air = false
				it.v = Vector3.ZERO
				it.wait = _rng.randf_range(0.15, 0.45)
		else:
			it.wait -= dt
			if it.wait <= 0.0 and int(it.hops) > 0:
				var cfg: Dictionary = it.cfg
				var vh := _rng.randf_range(float(cfg.hop_v[0]), float(cfg.hop_v[1]))
				var hh := _rng.randf_range(float(cfg.hop_h[0]), float(cfg.hop_h[1]))
				var dir: Vector3 = (it.away as Vector3).rotated(Vector3.UP, _rng.randf_range(-0.6, 0.6))
				var t_air := 2.0 * vh / 9.8
				it.v = dir * (hh / maxf(t_air, 0.1)) + Vector3.UP * vh
				it.air = true
				it.hops = int(it.hops) - 1
				it.yaw = atan2(-dir.x, -dir.z)
			elif int(it.hops) <= 0 and it.wait <= 0.0:
				# спрятался в траве: тает и исчезает
				it.life = minf(it.life, it.age + 0.35)

# ---------------------------------------------------------------- мошкара

func _spawn_rise(s: Dictionary, cfg: Dictionary, p: Vector3, n: int) -> void:
	var items_: Array = s.items
	var pool := int(cfg.get("pool", 128))
	var rr: Array = cfg.get("radius", [0.1, 0.8])
	var c := p + Vector3(_rng.randf_range(-0.3, 0.3), 0, _rng.randf_range(-0.3, 0.3))
	for i in n:
		if items_.size() >= pool:
			break
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(float(rr[0]), float(rr[1]))
		var q := c + Vector3(cos(a) * r, 0, sin(a) * r)
		var g := AmbientEnv.ground(q.x, q.z)
		if g < AmbientEnv.water_level():
			continue
		items_.append({"c": Vector3(c.x, g, c.z), "a": a, "r": r, "y": 0.05, "top": _rng.randf_range(float(cfg.rise[0]), float(cfg.rise[1])),
			"age": 0.0, "life": _rng.randf_range(float(cfg.life[0]), float(cfg.life[1])), "w": _rng.randf_range(1.5, 3.5) * (1 if _rng.randf() < 0.5 else -1),
			"p": q, "col": _pick_color(cfg), "sc": float(cfg.size) * _rng.randf_range(0.8, 1.2), "ph": _rng.randf() * TAU,
			"hz": 200.0, "glow": 0.0, "rest": 0.0, "swirl": float(cfg.get("swirl", 0.5))})

func _sim_rise(s: Dictionary, dt: float) -> void:
	var items_: Array = s.items
	for i in range(items_.size() - 1, -1, -1):
		var it: Dictionary = items_[i]
		it.age += dt
		var k: float = it.age / it.life
		if k >= 1.0:
			items_.remove_at(i)
			continue
		it.a += float(it.w) * dt
		it.r = float(it.r) + float(it.swirl) * dt * 0.6          # столбик расплывается
		it.y = lerpf(float(it.y), float(it.top), 1.0 - exp(-dt * 1.6))
		var c: Vector3 = it.c
		it.p = c + Vector3(cos(it.a) * it.r, it.y + sin(_clock * 7.0 + it.ph) * 0.04, sin(it.a) * it.r)
		it.fade = 1.0 - smoothstep(0.7, 1.0, k)

# ---------------------------------------------------------------- бабочки

func _sim_flutter(s: Dictionary, cfg: Dictionary, dt: float, cp: Vector3, actors: Array, ok: bool) -> void:
	var items_: Array = s.items
	var sid: StringName = s.id
	var cam_zone_ok := ok and _zone_ok(cfg, sid, cp)
	var cr: Array = cfg.get("count", [4, 8])
	var want := int(round(float(cr[1]) * density)) if cam_zone_ok else 0
	var sr: Array = cfg.get("spawn_radius", [6, 24])
	# пополнение: появляются вне ближнего радиуса, на суше, в своей зоне
	var tries := 0
	while items_.size() < want and tries < 6:
		tries += 1
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(float(sr[0]), float(sr[1]))
		var q := cp + Vector3(cos(a) * r, 0, sin(a) * r)
		if not _zone_ok(cfg, sid, q):
			continue
		q.y = AmbientEnv.ground(q.x, q.z) + _rng.randf_range(0.5, 2.2)
		items_.append(_new_butterfly(cfg, q))
	var la: Dictionary = cfg.get("land_on_still_actor", {})
	for i in range(items_.size() - 1, -1, -1):
		var it: Dictionary = items_[i]
		it.age += dt
		var p: Vector3 = it.p
		# уход: условия пропали или далеко от камеры — улетает вверх и исчезает
		if not cam_zone_ok or p.distance_to(cp) > float(sr[1]) * 1.7:
			it.leaving = true
		if it.get("leaving", false):
			it.rest = 0.0
			it.p = p + Vector3(it.v.x, 1.2, it.v.z) * dt
			it.fade = maxf(0.0, float(it.get("fade", 1.0)) - dt * 0.6)
			if float(it.fade) <= 0.0:
				items_.remove_at(i)
			continue
		var on_actor: Node3D = it.get("on_actor")
		if on_actor != null and not is_instance_valid(on_actor):
			on_actor = null
			it.on_actor = null
		# испуг: выстрел рядом или актёр быстро проходит рядом
		var scared := _scared_at(p, float(cfg.get("scared_by_shots", 0.0)))
		for a in actors:
			if a.node == on_actor:
				continue
			if (a.pos as Vector3).distance_to(p) < float(cfg.get("flee_radius", 1.5)) + float(a.radius) \
					and (a.vel as Vector3).length() > 0.4:
				scared = true
		if on_actor:
			var st: Dictionary = _actors.get(on_actor.get_instance_id(), {})
			if scared or float(st.get("speed", 0.0)) > float(la.get("leave_speed", 0.35)):
				it.on_actor = null
				_take_off(it, p + Vector3(0, 0.6, 0) + Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)), true)
			else:
				it.p = _actor_perch_point(on_actor, it)
				it.rest = 1.0
				it.yaw = on_actor.global_rotation.y + float(it.get("yaw_off", 0.0))
			continue
		if scared and it.rest > 0.5:
			_take_off(it, p + Vector3(_rng.randf_range(-3, 3), _rng.randf_range(1.0, 2.0), _rng.randf_range(-3, 3)), true)
		if it.rest > 0.5:
			it.rest_t -= dt
			if it.rest_t <= 0.0:
				_take_off(it, _pick_flower(cfg, sid, p), false)
			# долго стоящий рядом актёр — сесть на него
			elif not la.is_empty() and _rng.randf() < dt * 0.15:
				_maybe_land_on_actor(it, cfg, la)
			continue
		# полёт: к цели «зигзагами»
		var tgt: Vector3 = it.target
		var to := tgt - p
		var dist := to.length()
		var sp: float = it.speed * (1.6 if it.get("panic", false) else 1.0)
		var wob := Vector3(sin(_clock * 3.1 + it.ph) * 0.9, sin(_clock * 4.3 + it.ph * 1.7) * 0.7, cos(_clock * 2.7 + it.ph) * 0.9)
		var dir := (to / maxf(dist, 0.01) + wob * 0.45).normalized()
		it.v = (it.v as Vector3).lerp(dir * sp, 1.0 - exp(-dt * 3.0))
		it.p = p + it.v * dt
		var g := AmbientEnv.ground(it.p.x, it.p.z)
		if it.p.y < g + 0.15:
			it.p.y = g + 0.15
		it.yaw = atan2(-it.v.x, -it.v.z)
		if dist < 0.25:
			it.panic = false
			if bool(it.get("to_actor", false)) and it.get("cand_actor") != null and is_instance_valid(it.cand_actor):
				it.on_actor = it.cand_actor
				it.to_actor = false
				it.rest = 1.0
			elif _rng.randf() < float(cfg.get("land_chance", 0.5)):
				it.rest = 1.0
				var rs: Array = cfg.get("rest", [3, 8])
				it.rest_t = _rng.randf_range(float(rs[0]), float(rs[1]))
			else:
				it.target = _pick_flower(cfg, sid, p)
		elif not la.is_empty() and _rng.randf() < dt * 0.08:
			_maybe_land_on_actor(it, cfg, la)

func _new_butterfly(cfg: Dictionary, q: Vector3) -> Dictionary:
	var spd: Array = cfg.get("speed", [1.0, 1.5])
	var hz: Array = cfg.get("wing_hz", [6.0, 9.0])
	return {"p": q, "v": Vector3.ZERO, "age": 0.0, "target": _pick_flower(cfg, &"butterfly", q), "rest": 0.0, "rest_t": 0.0,
		"speed": _rng.randf_range(float(spd[0]), float(spd[1])), "col": _pick_color(cfg), "sc": float(cfg.size) * _rng.randf_range(0.8, 1.25),
		"ph": _rng.randf() * TAU, "hz": _rng.randf_range(float(hz[0]), float(hz[1])), "glow": 0.0, "yaw": 0.0, "fade": 1.0}

func _take_off(it: Dictionary, target: Vector3, panic: bool) -> void:
	it.rest = 0.0
	it.target = target
	it.panic = panic
	it.to_actor = false

## Место «цветка»: точка на растительности рядом (у сеттинга нет узлов цветов — берём случайную
## точку над землёй в своей зоне; если в сцене есть узлы группы ambient_perch — садимся на них).
func _pick_flower(cfg: Dictionary, sid: StringName, near: Vector3) -> Vector3:
	var tree := get_tree()
	if tree:
		var best: Node3D = null
		var bd := 64.0
		for n in tree.get_nodes_in_group(&"ambient_perch"):
			var nd := n as Node3D
			if nd and _rng.randf() < 0.5:
				var d := nd.global_position.distance_squared_to(near)
				if d < bd:
					bd = d
					best = nd
		if best:
			return best.global_position
	for k in 6:
		var q := near + Vector3(_rng.randf_range(-6, 6), 0, _rng.randf_range(-6, 6))
		if _zone_ok(cfg, sid, q):
			q.y = AmbientEnv.ground(q.x, q.z) + _rng.randf_range(0.25, 1.3)
			return q
	return near + Vector3(_rng.randf_range(-2, 2), _rng.randf_range(-0.3, 0.5), _rng.randf_range(-2, 2))

func _maybe_land_on_actor(it: Dictionary, cfg: Dictionary, la: Dictionary) -> void:
	var p: Vector3 = it.p
	for id in _actors:
		var st: Dictionary = _actors[id]
		if float(st.get("still", 0.0)) < float(la.get("after_s", 7.0)):
			continue
		var nd := instance_from_id(id) as Node3D
		if nd == null or not nd.is_in_group(&"characters"):
			continue
		if nd.global_position.distance_to(p) > float(la.get("radius", 6.0)):
			continue
		if _rng.randf() > float(la.get("chance", 0.5)):
			return
		for other in items(&"butterfly"):
			if other.get("on_actor") == nd or other.get("cand_actor") == nd:
				return
		it.cand_actor = nd
		it.to_actor = true
		it.rest = 0.0
		it.yaw_off = _rng.randf_range(-0.6, 0.6)
		it.target = _actor_perch_point(nd, it)
		return

## Точка на актёре: правое плечо/предплечье — у игрока от первого лица попадает в нижний правый угол кадра.
func _actor_perch_point(nd: Node3D, it: Dictionary) -> Vector3:
	var b := nd.global_transform.basis
	var fwd := -b.z
	var right := b.x
	if nd.is_in_group(&"player"):
		# от первого лица: на предплечье/кисти перед собой, чуть ниже глаз и правее (виден в углу кадра)
		return nd.global_position + Vector3.UP * 1.5 + right * 0.2 + fwd * 0.36
	return nd.global_position + Vector3.UP * 1.42 + right * 0.24 + fwd * 0.02

# ---------------------------------------------------------------- светлячки

func _sim_glow(s: Dictionary, cfg: Dictionary, dt: float, cp: Vector3, actors: Array, ok: bool) -> void:
	var items_: Array = s.items
	var sid: StringName = s.id
	var cam_ok := ok and _zone_ok(cfg, sid, cp)
	var cr: Array = cfg.get("count", [30, 60])
	var want := int(round(float(cr[1]) * density)) if cam_ok else 0
	var sr: Array = cfg.get("spawn_radius", [2, 20])
	var hr: Array = cfg.get("height", [0.3, 2.5])
	var tries := 0
	while items_.size() < want and tries < 24:
		tries += 1
		var a := _rng.randf() * TAU
		var r := sqrt(_rng.randf()) * float(sr[1])
		if r < float(sr[0]):
			continue
		var q := cp + Vector3(cos(a) * r, 0, sin(a) * r)
		if not _zone_ok(cfg, sid, q):
			continue
		var g := AmbientEnv.ground(q.x, q.z)
		q.y = g + _rng.randf_range(float(hr[0]), float(hr[1]))
		var bz: Array = cfg.get("blink_hz", [0.3, 0.8])
		items_.append({"p": q, "home": q, "v": Vector3.ZERO, "age": 0.0, "col": _pick_color(cfg), "sc": float(cfg.size) * _rng.randf_range(0.8, 1.3),
			"ph": _rng.randf() * TAU, "hz": _rng.randf_range(float(bz[0]), float(bz[1])), "glow": 0.0, "rest": 0.0, "flee": 0.0,
			"spd": _rng.randf_range(float(cfg.speed[0]), float(cfg.speed[1])), "fade": 0.0})
	var fr := float(cfg.get("flee_radius", 2.5))
	var fs := float(cfg.get("flee_speed", 2.0))
	for i in range(items_.size() - 1, -1, -1):
		var it: Dictionary = items_[i]
		it.age += dt
		var p: Vector3 = it.p
		var gone := not cam_ok or p.distance_to(cp) > float(sr[1]) * 1.5
		it.fade = clampf(float(it.fade) + (dt * -0.8 if gone else dt * 0.8), 0.0, 1.0)
		if gone and float(it.fade) <= 0.0:
			items_.remove_at(i)
			continue
		# разлёт от проходящих (и от выстрела)
		var push := Vector3.ZERO
		for a in actors:
			var ap: Vector3 = a.pos + Vector3(0, 0.9, 0)
			var d := p.distance_to(ap)
			if d < fr + float(a.radius) and (a.vel as Vector3).length() > 0.25:
				push += (p - ap).normalized() * (1.0 - d / (fr + float(a.radius)))
		if _scared_at(p, float(cfg.get("scared_by_shots", 0.0))):
			push += Vector3(_rng.randf_range(-1, 1), 0.6, _rng.randf_range(-1, 1)).normalized()
		if push.length() > 0.01:
			it.flee = float(cfg.get("calm_s", 4.0))
			it.v = (it.v as Vector3).lerp(push.normalized() * fs, 1.0 - exp(-dt * 8.0))
		else:
			it.flee = maxf(0.0, float(it.flee) - dt)
			var home: Vector3 = it.home
			var wob := Vector3(sin(_clock * 0.5 + it.ph), sin(_clock * 0.37 + it.ph * 2.1) * 0.5, cos(_clock * 0.43 + it.ph * 1.3))
			var to_home := (home - p) * 0.15
			it.v = (it.v as Vector3).lerp(wob * float(it.spd) + to_home, 1.0 - exp(-dt * 1.5))
		it.p = p + it.v * dt
		var g := AmbientEnv.ground(it.p.x, it.p.z)
		it.p.y = clampf(it.p.y, g + 0.15, g + float(hr[1]) + 1.5)
		# мигание: короткие вспышки; пока спасается — гаснет (вспыхивает реже)
		var blink := pow(maxf(0.0, sin(_clock * float(it.hz) * TAU + float(it.ph))), float(cfg.get("blink_sharp", 6.0)))
		var calm := 1.0 - clampf(float(it.flee) / float(cfg.get("calm_s", 4.0)), 0.0, 1.0) * 0.8
		it.glow = blink * calm * float(it.fade)
		if float(it.flee) <= 0.01 and it.p.distance_to(it.home) > 3.0:
			it.home = it.p   # осел на новом месте

# ---------------------------------------------------------------- мухи

## Цели мух: игрок/персонажи — раненые (здоровье ниже доли или недавно ранены), грязные (meta/свойство
## dirt), окровавленные (meta blood); любые узлы группы fly_attractor (meta flies 0..1 — сила).
func fly_targets() -> Array:
	var out: Array = []
	var cfg := swarm_cfg(&"flies")
	var at: Dictionary = cfg.get("attract", {})
	var tree := get_tree()
	if tree == null:
		return out
	for n in tree.get_nodes_in_group(&"characters"):
		var nd := n as Node3D
		if nd == null or not is_instance_valid(nd) or not nd.visible:
			continue
		var k := 0.0
		var hp: Variant = nd.get(&"health")
		var mhp: Variant = nd.get(&"max_health")
		if hp != null and mhp != null and float(mhp) > 0.0:
			if float(hp) <= 0.0:
				continue
			if float(hp) / float(mhp) < float(at.get("wound_hp_frac", 0.75)):
				k = maxf(k, 1.0 - float(hp) / float(mhp))
		var st: Dictionary = _actors.get(nd.get_instance_id(), {})
		if _clock - float(st.get("hurt_t", -999.0)) < float(at.get("bleed_s", 90.0)):
			k = maxf(k, 0.6)
		var dirt := float(nd.get_meta(&"dirt", 0.0))
		if nd.get(&"dirt") != null:
			dirt = maxf(dirt, float(nd.get(&"dirt")))
		if dirt > float(at.get("dirt", 0.35)):
			k = maxf(k, dirt * 0.8)
		var blood := float(nd.get_meta(&"blood", 0.0))
		if blood > float(at.get("blood", 0.2)):
			k = maxf(k, blood)
		if k > 0.05:
			out.append({"node": nd, "k": clampf(k, 0.0, 1.0), "h": float(at.get("head_h", 1.6))})
	for n in tree.get_nodes_in_group(&"fly_attractor"):
		var nd := n as Node3D
		if nd and is_instance_valid(nd):
			out.append({"node": nd, "k": clampf(float(nd.get_meta(&"flies", 0.7)), 0.0, 1.0), "h": float(nd.get_meta(&"flies_h", 0.4))})
	return out

func _sim_orbit(s: Dictionary, cfg: Dictionary, dt: float, cp: Vector3, ok: bool) -> void:
	var items_: Array = s.items
	var targets := fly_targets() if ok or force.get(&"flies", false) else []
	var pt: Array = cfg.get("per_target", [3, 8])
	var pool := int(cfg.get("pool", 64))
	var want := {}
	for t in targets:
		var nd: Node3D = t.node
		if nd.global_position.distance_to(cp) > 30.0:
			continue
		want[nd.get_instance_id()] = int(round(lerpf(float(pt[0]), float(pt[1]), float(t.k)) * density))
	var have := {}
	for it in items_:
		have[it.tid] = int(have.get(it.tid, 0)) + 1
	for tid in want:
		var nd := instance_from_id(tid) as Node3D
		var hh := 1.6
		for t in targets:
			if t.node == nd:
				hh = float(t.h)
		var orr: Array = cfg.get("orbit_r", [0.25, 0.7])
		var sp: Array = cfg.get("speed", [1.4, 2.6])
		while int(have.get(tid, 0)) < int(want[tid]) and items_.size() < pool:
			have[tid] = int(have.get(tid, 0)) + 1
			var c := nd.global_position + Vector3.UP * hh
			items_.append({"tid": tid, "h": hh, "p": c + Vector3(_rng.randf_range(-2, 2), _rng.randf_range(-0.5, 1.0), _rng.randf_range(-2, 2)),
				"v": Vector3.ZERO, "r": _rng.randf_range(float(orr[0]), float(orr[1])), "w": _rng.randf_range(float(sp[0]), float(sp[1])) / 0.45 * (1 if _rng.randf() < 0.5 else -1),
				"a": _rng.randf() * TAU, "tilt": _rng.randf_range(-0.5, 0.5), "col": _pick_color(cfg), "sc": float(cfg.size) * _rng.randf_range(0.85, 1.2),
				"ph": _rng.randf() * TAU, "hz": 200.0, "glow": 0.0, "rest": 0.0, "dart": 0.0, "fade": 1.0})
	for i in range(items_.size() - 1, -1, -1):
		var it: Dictionary = items_[i]
		var nd := instance_from_id(it.tid) as Node3D
		if nd == null or not want.has(it.tid):
			# цель исчезла/поправилась — улетают
			it.fade = float(it.fade) - dt * 1.5
			it.p = (it.p as Vector3) + Vector3(cos(it.a), 0.6, sin(it.a)) * dt * 2.0
			if float(it.fade) <= 0.0:
				items_.remove_at(i)
			continue
		it.a = float(it.a) + float(it.w) * dt
		it.dart = maxf(0.0, float(it.dart) - dt)
		if it.dart <= 0.0 and _rng.randf() < dt * 0.6:
			it.dart = _rng.randf_range(0.15, 0.4)
			it.w = -float(it.w) * _rng.randf_range(0.8, 1.3)
		var c := nd.global_position + Vector3.UP * float(it.h)
		var r := float(it.r) * (1.6 if it.dart > 0.0 else 1.0)
		var goal := c + Vector3(cos(it.a) * r, sin(it.a * 1.7 + it.ph) * 0.18 + float(it.tilt) * sin(it.a) * r, sin(it.a) * r)
		it.p = (it.p as Vector3).lerp(goal, 1.0 - exp(-dt * 9.0))

# ---------------------------------------------------------------- испуг (выстрелы через Perception)

func _on_stimulus(st: Dictionary) -> void:
	if st.get("kind") == &"shot":
		_scares.append({"pos": st.get("pos", Vector3.ZERO), "r": float(st.get("radius", 40.0)), "t": _clock})

func scare(pos: Vector3, r: float) -> void:
	_scares.append({"pos": pos, "r": r, "t": _clock})

func _scared_at(p: Vector3, max_r: float) -> bool:
	if max_r <= 0.0:
		return false
	for s in _scares:
		if (s.pos as Vector3).distance_to(p) < minf(float(s.r), max_r):
			return true
	return false

# ---------------------------------------------------------------- пружина опоры

## Существо село на опору или взлетело с неё: часть кроны прогибается и качается.
## perch_type: branch | frond | leaf | rock (assets/data/ambient_life.json → perch_types).
func perch_kick(pos: Vector3, mass: float = -1.0, perch_type: StringName = &"", landing: bool = true) -> void:
	var det: Dictionary = data.get("perch_detect", {})
	if mass <= 0.0:
		mass = float(det.get("default_mass", 0.4))
	if perch_type == &"":
		var hg := pos.y - AmbientEnv.ground(pos.x, pos.z)
		perch_type = &"frond" if hg > float(det.get("frond_height", 6.0)) else &"branch"
	var pt: Dictionary = (data.get("perch_types", {}) as Dictionary).get(String(perch_type), {})
	var amp := minf(float(pt.get("amp_per_kg", 0.0)) * mass, float(pt.get("amp_max", 0.0)))
	amp *= float(det.get("land_k", 1.0)) if landing else float(det.get("takeoff_k", 0.8))
	if amp <= 0.0005 or float(pt.get("radius", 0.0)) <= 0.0:
		return
	stats.perch_kicks += 1
	# слот: свободный или самый старый/слабый
	var best := 0
	var best_score := INF
	for i in 2:
		var s: Dictionary = _springs[i]
		var sc := 0.0 if s.is_empty() else _spring_amp(s)
		if sc < best_score:
			best_score = sc
			best = i
	_springs[best] = {"pos": pos, "radius": float(pt.radius), "amp": amp, "hz": float(pt.hz), "damp": float(pt.damp), "t": 0.0}

func _spring_amp(s: Dictionary) -> float:
	return float(s.amp) * exp(-float(s.damp) * float(s.t))

## Смещение в точке посадки сейчас (м, вниз положительное прогибание): прогиб и затухающее качание.
func spring_offset(i: int) -> Vector3:
	var s: Dictionary = _springs[i]
	if s.is_empty():
		return Vector3.ZERO
	var t := float(s.t)
	var y := -float(s.amp) * exp(-float(s.damp) * t) * cos(TAU * float(s.hz) * t)
	return Vector3(0, y, 0)

func _tick_perch(dt: float, cp: Vector3) -> void:
	var det: Dictionary = data.get("perch_detect", {})
	var minh := float(det.get("min_height", 1.2))
	var tree := get_tree()
	if tree:
		var seen := {}
		for n in tree.get_nodes_in_group(&"animals"):
			var nd := n as Node3D
			if nd == null or not is_instance_valid(nd):
				continue
			# state у разных существ разный: строка/StringName у птиц, enum (int) или null у прочих —
			# пружина опоры интересует только строковое состояние &"perch".
			var stv: Variant = nd.get(&"state") if &"state" in nd else null
			if not (stv is String or stv is StringName):
				continue
			var p := nd.global_position
			if p.distance_squared_to(cp) > 3600.0:
				continue
			var id := nd.get_instance_id()
			seen[id] = true
			var prev: Dictionary = _perch_prev.get(id, {})
			var st := StringName(stv)
			var hg := p.y - AmbientEnv.ground(p.x, p.z)
			var perching := st == &"perch" and hg > minh
			if not prev.is_empty():
				var was: bool = prev.perching
				if perching and not was:
					perch_kick(p, float(nd.get_meta(&"mass", -1.0)), StringName(nd.get_meta(&"perch_type", &"")), true)
				elif was and not perching:
					perch_kick(prev.pos, float(nd.get_meta(&"mass", -1.0)), StringName(nd.get_meta(&"perch_type", &"")), false)
			_perch_prev[id] = {"perching": perching, "pos": p}
		for id in _perch_prev.keys():
			if not seen.has(id):
				_perch_prev.erase(id)
	for i in 2:
		var s: Dictionary = _springs[i]
		if s.is_empty():
			continue
		s.t = float(s.t) + dt
		if _spring_amp(s) < 0.0008:
			_springs[i] = {}
	_write_springs()

func _write_springs() -> void:
	var names := [[&"perch_spring_a", &"perch_spring_da"], [&"perch_spring_b", &"perch_spring_db"]]
	for i in 2:
		var s: Dictionary = _springs[i]
		var a := Vector4.ZERO
		var d := Vector4.ZERO
		if not s.is_empty():
			var p: Vector3 = s.pos
			a = Vector4(p.x, p.y, p.z, float(s.radius))
			var o := spring_offset(i)
			d = Vector4(o.x, o.y, o.z, 0.0)
		RenderingServer.global_shader_parameter_set(names[i][0], a)
		RenderingServer.global_shader_parameter_set(names[i][1], d)
		shader_values[names[i][0]] = a
		shader_values[names[i][1]] = d

# ---------------------------------------------------------------- отрисовка

func _ensure_root() -> bool:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return false
	if _root and is_instance_valid(_root) and _root.is_inside_tree() and _root.get_parent() == tree.current_scene:
		return true
	_root = Node3D.new()
	_root.name = "AmbientLife"
	tree.current_scene.add_child(_root)
	for id in _swarms:
		_swarms[id].mmi = null
	return true

func _swarm(id: StringName) -> Dictionary:
	if not _swarms.has(id):
		_swarms[id] = {"id": id, "cfg": swarm_cfg(id), "items": [], "mmi": null}
	var s: Dictionary = _swarms[id]
	if (s.mmi == null or not is_instance_valid(s.mmi)) and _root:
		s.mmi = _make_mmi(s.cfg)
		_root.add_child(s.mmi)
	return s

func _make_mmi(cfg: Dictionary) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	var kind := String(cfg.get("mesh", "dot"))
	mm.mesh = _mesh_for(kind)
	mm.instance_count = int(cfg.get("pool", 32))
	mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if kind in ["dot", "dot_wing"] else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var mat := ShaderMaterial.new()
	if float(cfg.get("glow", 0.0)) > 0.0:
		# светящиеся типы (светлячки и др.): аддитивный огонёк с ореолом, без глубины и теней
		mat.shader = preload("res://shaders/kit/ambient_glow.gdshader")
		mat.set_shader_parameter(&"glow_energy", float(cfg.get("glow", 6.0)))
		mat.set_shader_parameter(&"halo", float(cfg.get("halo", 7.0)))
		mat.set_shader_parameter(&"halo_strength", float(cfg.get("halo_strength", 0.35)))
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.material_override = mat
		mmi.extra_cull_margin = 64.0
		mmi.custom_aabb = AABB(Vector3(-4000, -200, -4000), Vector3(8000, 600, 8000))
		return mmi
	mat.shader = preload("res://shaders/kit/ambient_insect.gdshader")
	mat.set_shader_parameter(&"mode", 2 if kind == "butterfly" else (1 if kind == "hopper" else 0))
	mat.set_shader_parameter(&"glow_energy", float(cfg.get("glow", 0.0)))
	var wt := String(cfg.get("wing_texture", ""))
	if wt != "" and ResourceLoader.exists(wt):
		mat.set_shader_parameter(&"use_wing_tex", true)
		mat.set_shader_parameter(&"wing_tex", load(wt))
		mat.set_shader_parameter(&"wing_tint", float(cfg.get("wing_tint", 0.0)))
	mmi.material_override = mat
	mmi.extra_cull_margin = 64.0
	mmi.custom_aabb = AABB(Vector3(-4000, -200, -4000), Vector3(8000, 600, 8000))
	return mmi

static var _meshes: Dictionary = {}

static func _mesh_for(kind: String) -> Mesh:
	if _meshes.has(kind):
		return _meshes[kind]
	var m: Mesh
	match kind:
		"hopper":
			# кузнечик: вытянутое тело, голова, сложенные надкрылья, длинные «коленчатые» задние ноги,
			# две пары передних ножек и усики (UV.y — светлее к спине)
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			_box(st, Vector3(0, 0.16, 0.05), Vector3(0.2, 0.2, 0.86))              # брюшко+грудь
			_box(st, Vector3(0, 0.22, -0.46), Vector3(0.2, 0.24, 0.2), -0.35)      # голова (наклонена)
			_box(st, Vector3(0, 0.27, 0.12), Vector3(0.24, 0.06, 0.82), 0.04)      # надкрылья сверху
			for sx in [-1.0, 1.0]:
				_box(st, Vector3(sx * 0.15, 0.3, 0.22), Vector3(0.06, 0.08, 0.6), -0.55)    # бедро задней ноги (вверх-назад)
				_box(st, Vector3(sx * 0.17, 0.17, 0.48), Vector3(0.035, 0.035, 0.55), 0.6)  # голень (вниз-назад)
				_box(st, Vector3(sx * 0.13, 0.06, -0.22), Vector3(0.03, 0.12, 0.03))        # передняя ножка
				_box(st, Vector3(sx * 0.14, 0.06, -0.02), Vector3(0.03, 0.12, 0.03))        # средняя ножка
				_box(st, Vector3(sx * 0.05, 0.36, -0.78), Vector3(0.015, 0.015, 0.5), 0.45) # усик
			st.generate_normals()
			m = st.commit()
		"butterfly":
			var st2 := SurfaceTool.new()
			st2.begin(Mesh.PRIMITIVE_TRIANGLES)
			_box(st2, Vector3(0, -0.005, 0.03), Vector3(0.04, 0.045, 0.46))   # брюшко
			_box(st2, Vector3(0, 0.0, -0.2), Vector3(0.06, 0.06, 0.12))      # грудь
			_box(st2, Vector3(0, 0.0, -0.29), Vector3(0.05, 0.05, 0.05))     # голова
			for sa in [-1.0, 1.0]:
				_box(st2, Vector3(sa * 0.03, 0.04, -0.4), Vector3(0.008, 0.008, 0.2), 0.5)  # усик
			for sx in [-1.0, 1.0]:
				# крыло: u — от тела (0) к краю (1), v — от головы (0) к хвосту (1)
				var span := 0.5
				var z0 := -0.32
				var z1 := 0.3
				# корень сдвинут на 0,5 мм в свою сторону: шейдер берёт сторону по знаку X у каждой вершины
				var r0: float = sx * 0.0005
				var pts := [Vector3(r0, 0, z0), Vector3(sx * span, 0, z0), Vector3(sx * span, 0, z1), Vector3(r0, 0, z1)]
				var uvs := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
				var idx := [0, 1, 2, 0, 2, 3] if sx > 0 else [0, 2, 1, 0, 3, 2]
				for k in idx:
					st2.set_uv(uvs[k])
					st2.add_vertex(pts[k])
			st2.generate_normals()
			m = st2.commit()
		_:
			var q := QuadMesh.new()
			q.size = Vector2(1, 1)
			m = q
	_meshes[kind] = m
	return m

## UV.x = -1 у всех граней коробки: шейдер насекомых отличает тело от крыла (у крыла UV.x 0..1).
static func _box(st: SurfaceTool, c: Vector3, s: Vector3, rot_x: float = 0.0) -> void:
	var h := s * 0.5
	var b := Basis(Vector3.RIGHT, rot_x)
	var v := []
	for i in 8:
		var p := Vector3(h.x if i & 1 else -h.x, h.y if i & 2 else -h.y, h.z if i & 4 else -h.z)
		v.append(c + b * p)
	var faces := [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]
	for f in faces:
		for k in [0, 1, 2, 0, 2, 3]:
			st.set_uv(Vector2(-1.0, 1.0 if (v[f[k]] as Vector3).y > c.y else 0.0))
			st.add_vertex(v[f[k]])

func _draw(s: Dictionary) -> void:
	var mmi: MultiMeshInstance3D = s.mmi
	if mmi == null or not is_instance_valid(mmi):
		return
	var mm := mmi.multimesh
	var items_: Array = s.items
	var n := mini(items_.size(), mm.instance_count)
	mm.visible_instance_count = n
	for i in n:
		var it: Dictionary = items_[i]
		var sc := float(it.sc) * float(it.get("fade", 1.0))
		var age := float(it.get("age", 1.0))
		var life := float(it.get("life", 1e9))
		if life < 1e8:
			sc *= clampf((life - age) / 0.35, 0.0, 1.0)
		sc = maxf(sc, 0.0001)
		var yaw := float(it.get("yaw", 0.0))
		var b := Basis(Vector3.UP, yaw).scaled(Vector3(sc, sc, sc))
		if it.get("air", false):
			# кузнечик в прыжке: нос по скорости
			var v: Vector3 = it.v
			b = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, clampf(atan2(v.y, Vector2(v.x, v.z).length()), -1.2, 1.2))
			b = b.scaled(Vector3(sc, sc, sc))
		mm.set_instance_transform(i, Transform3D(b, it.p))
		mm.set_instance_color(i, it.col)
		mm.set_instance_custom_data(i, Color(float(it.ph), float(it.hz), float(it.glow), float(it.rest)))

func _pick_color(cfg: Dictionary) -> Color:
	var cs: Array = cfg.get("colors", ["#333333"])
	return Color(String(cs[_rng.randi() % cs.size()]))
