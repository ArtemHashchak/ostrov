extends Node
## GroundFx (v5.3, агент P) — реакции грунта на шаги, по ТИПАМ поверхности (конструктор).
##
## Слушает SandTracks.stepped (каждый шаг любого персонажа/зверя) и по таблице fx типа поверхности
## (assets/data/surfaces.json → surfaces.<id>.fx) делает:
##   dust          — облачко пыли при беге по сухому грунту (в дождь/сырость нет);
##   splash        — брызги грязи; dirt — грязь на ногах (meta &"dirt" 0..1, смывается водой/дождём);
##   trickle_slope — на склоне сыпучего грунта из-под шага стекает струйка песчинок вниз по склону;
##   pebbles       — на склоне каменистого грунта из-под ног катятся камешки (пул MultiMesh, CPU);
## и раскладывает наземный декор по типам (assets/data/kit/ground_fx.json → decor): норки с
## шариками грунта (крабы — лишь одна запись; любое роющее существо — ещё одна).
## Всё пулами: 3 пула частиц × 4 эмиттера, 1 MultiMesh катящихся, 2 MultiMesh декора на тип.
## API: puff(kind, pos, dir, color), roll(pos, dir, count, kind), burrows_near(pos, r, type),
##      dirt_of(node), decor_types(). Параметры — только в данных.

const DATA := "res://assets/data/kit/ground_fx.json"
const PUFF_POOL := 4

var cfg: Dictionary = {}
var enabled := true
var _world: Node = null
var _tracks: Node = null
var _puffs := {}            # kind -> {"pool": [CPUParticles3D], "next": int}
var _rollers: Array = []    # [pos Vector3, vel Vector3, life, size, color, basis Basis, max_life]
var _roll_mm: MultiMeshInstance3D
var _decor := {}            # type -> {"holes": MMI, "balls": MMI, "list": [Vector3], "center": Vector2}
var _dirt_shader: Shader
var _dirty_nodes := {}      # instance_id -> Node3D
var _rng := RandomNumberGenerator.new()
var emitted := {}           # счётчики для тестов: kind -> n

func _ready() -> void:
	_rng.seed = 5309
	var f := FileAccess.open(DATA, FileAccess.READ)
	if f:
		var d = JSON.parse_string(f.get_as_text())
		if d is Dictionary:
			cfg = d
	for k in (cfg.get("puffs", {}) as Dictionary).keys():
		if not str(k).begins_with("_"):
			_make_puff_pool(StringName(k), cfg.puffs[k])
	_make_rollers()
	for t in (cfg.get("decor", {}) as Dictionary).keys():
		if not str(t).begins_with("_"):
			_make_decor(StringName(t))
	_dirt_shader = Shader.new()
	_dirt_shader.code = DIRT_SHADER

func _process(dt: float) -> void:
	if not enabled:
		return
	if _world == null or not is_instance_valid(_world):
		_world = get_tree().get_first_node_in_group(&"world")
	if _tracks == null:
		_tracks = get_node_or_null(^"/root/SandTracks")
		if _tracks and _tracks.has_signal(&"stepped"):
			_tracks.stepped.connect(_on_step)
	if _world == null:
		return
	_sim_rollers(dt)
	_update_dirt(dt)
	var cam := get_viewport().get_camera_3d()
	if cam:
		for t in _decor.keys():
			_update_decor(t, cam.global_position)

# ---------------------------------------------------------------- шаги

func _on_step(pos: Vector3, dir: Vector2, speed: float, who: Node3D) -> void:
	if not enabled or _world == null:
		return
	var cam := get_viewport().get_camera_3d()
	var near := cam == null or cam.global_position.distance_to(pos) < 45.0
	var surf: StringName = Surfaces.ground_at(pos.x, pos.z, _world)
	var fx: Dictionary = Surfaces.fx(surf)
	if fx.is_empty():
		return
	var gy: float = _world.height_at(pos.x, pos.z)
	var foot := Vector3(pos.x, gy + 0.03, pos.z)
	var d2 := dir.normalized() if dir.length() > 0.01 else Vector2(0, -1)
	var dir3 := Vector3(d2.x, 0, d2.y)
	# [13] грязь: брызги, ноги пачкаются
	if fx.has("dirt") and who:
		who.set_meta(&"dirt", minf(1.0, float(who.get_meta(&"dirt", 0.0)) + float(fx.dirt)))
		_dirty_nodes[who.get_instance_id()] = who
	if near and fx.has("splash") and speed >= _pf(&"splash", "min_speed", 0.4):
		puff(&"splash", foot, dir3 * minf(speed, 4.0) * 0.25, _col(fx, "splash_color", &"splash"), float(fx.splash))
	if not near:
		return
	# [18] пыль при беге по сухому
	if fx.has("dust") and speed >= _pf(&"dust", "min_speed", 3.4) and _dry():
		puff(&"dust", foot + Vector3(0, 0.05, 0), dir3 * 0.4, _col(fx, "dust_color", &"dust"), float(fx.dust))
	# [16]/[17] склон: струйка песка / камешки вниз по склону
	var n: Vector3 = _world.normal_at(pos.x, pos.z)
	var hz := Vector2(n.x, n.z)
	var down := Vector3(hz.x, 0, hz.y).normalized() if hz.length() > 1e-3 else dir3
	if fx.has("trickle_slope") and hz.length() >= float(fx.trickle_slope) and _dry():
		roll(foot + down * 0.15, down, _rng.randi_range(6, 10), &"grain", _col(fx, "trickle_color", &"trickle"))
		puff(&"trickle", foot + down * 0.12, down * 0.6, _col(fx, "trickle_color", &"trickle"), 1.0)
	if fx.has("pebbles") and hz.length() >= float(fx.get("pebble_slope", 0.12)) \
			and speed >= float((cfg.get("pebbles", {}) as Dictionary).get("min_speed", 0.6)):
		var pr: Array = (cfg.get("pebbles", {}) as Dictionary).get("per_step", [1, 3])
		var c := _rng.randi_range(int(pr[0]), int(pr[1]))
		roll(foot + down * 0.1, down + dir3 * 0.3, int(round(c * float(fx.pebbles))), &"pebble",
			_col(fx, "pebble_color", &""))

func _dry() -> bool:
	var wet := 0.0
	if _world.has_method(&"wetness"):
		wet = float(_world.wetness())
	var rain := 0.0
	if _world.has_method(&"rain_factor"):
		rain = float(_world.rain_factor())
	return wet < 0.35 and rain < 0.1

func _pf(kind: StringName, key: String, def: float) -> float:
	return float(((cfg.get("puffs", {}) as Dictionary).get(String(kind), {}) as Dictionary).get(key, def))

func _col(fx: Dictionary, key: String, puff_kind: StringName) -> Color:
	var a = fx.get(key)
	if a is Array and (a as Array).size() >= 3:
		return Color(float(a[0]), float(a[1]), float(a[2]), float(a[3]) if a.size() > 3 else 1.0)
	var pc = ((cfg.get("puffs", {}) as Dictionary).get(String(puff_kind), {}) as Dictionary).get("color")
	if pc is Array:
		return Color(float(pc[0]), float(pc[1]), float(pc[2]), float(pc[3]) if pc.size() > 3 else 1.0)
	return Color(0.45, 0.43, 0.4)

# ---------------------------------------------------------------- облачка (пулы CPUParticles3D)

func _make_puff_pool(kind: StringName, c: Dictionary) -> void:
	var pool: Array = []
	for i in PUFF_POOL:
		var p := CPUParticles3D.new()
		p.name = "Puff_%s_%d" % [kind, i]
		p.emitting = false
		p.one_shot = true
		p.explosiveness = 0.92
		p.amount = int(c.get("amount", 8))
		p.lifetime = float(c.get("life", 1.0))
		p.local_coords = false
		p.direction = Vector3.UP
		p.spread = float(c.get("spread", 45))
		var up: Array = c.get("up", [0.3, 0.8])
		p.initial_velocity_min = float(up[0])
		p.initial_velocity_max = float(up[1])
		p.gravity = Vector3(0, float(c.get("gravity", -9.8)), 0)
		p.damping_min = float(c.get("drag", 0.5))
		p.damping_max = float(c.get("drag", 0.5)) * 1.4
		var sz: Array = c.get("size", [0.05, 0.1])
		p.scale_amount_min = float(sz[0])
		p.scale_amount_max = float(sz[1])
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		p.emission_sphere_radius = 0.08
		var grow := float(c.get("grow", 1.0))
		var curve := Curve.new()
		curve.add_point(Vector2(0, 0.55 if grow > 1.0 else 1.0))
		curve.add_point(Vector2(1, minf(grow, 3.0) * 0.5 if grow > 1.0 else 0.7))
		p.scale_amount_curve = curve
		var ramp := Gradient.new()
		ramp.set_color(0, Color(1, 1, 1, 1))
		ramp.set_color(1, Color(1, 1, 1, 0))
		p.color_ramp = ramp
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.roughness = 0.95
		if grow > 1.0:       # пыль: мягкие билборды
			var q := QuadMesh.new()
			q.size = Vector2(1, 1)
			mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.albedo_texture = _soft_tex()
			q.material = mat
			p.mesh = q
		else:                # капли/песчинки
			var s := SphereMesh.new()
			s.radius = 0.5
			s.height = 1.0
			s.radial_segments = 5
			s.rings = 3
			s.material = mat
			p.mesh = s
		add_child(p)
		pool.append(p)
	_puffs[kind] = {"pool": pool, "next": 0, "alpha": float((c.get("color", [0, 0, 0, 1]) as Array)[3]) if (c.get("color", []) as Array).size() > 3 else 1.0}

static var _soft: Texture2D
static func _soft_tex() -> Texture2D:
	if _soft == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 32
		t.height = 32
		_soft = t
	return _soft

## Облачко kind (dust/splash/trickle — из данных) в точке pos, сдвиг по vel, цвет col, сила 0..2.
func puff(kind: StringName, pos: Vector3, vel: Vector3, col: Color, strength := 1.0) -> void:
	var e: Dictionary = _puffs.get(kind, {})
	if e.is_empty():
		return
	var p: CPUParticles3D = e.pool[int(e.next) % PUFF_POOL]
	e.next = int(e.next) + 1
	p.emitting = false
	p.global_position = pos
	p.direction = (Vector3.UP + vel * 0.8).normalized()
	col.a = float(e.alpha) * clampf(strength, 0.2, 1.5)
	p.color = col
	p.restart()
	p.emitting = true
	emitted[kind] = int(emitted.get(kind, 0)) + 1

# ---------------------------------------------------------------- катящиеся (камешки, песчинки)

func _make_rollers() -> void:
	var pc: Dictionary = cfg.get("pebbles", {})
	var n := int(pc.get("pool", 40)) + 24
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var s := SphereMesh.new()     # приплюснутая «галька»
	s.radius = 1.0
	s.height = 1.5
	s.radial_segments = 6
	s.rings = 4
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.85
	s.material = mat
	mm.mesh = s
	mm.instance_count = n
	mm.visible_instance_count = 0
	_roll_mm = MultiMeshInstance3D.new()
	_roll_mm.name = "Rollers"
	_roll_mm.multimesh = mm
	_roll_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_roll_mm.custom_aabb = AABB(Vector3(-1e5, -1e3, -1e5), Vector3(2e5, 2e3, 2e5))
	add_child(_roll_mm)

## Выпустить count катящихся kind (&"pebble" / &"grain") из pos в направлении dir.
func roll(pos: Vector3, dir: Vector3, count: int, kind := &"pebble", col := Color(0, 0, 0, 0)) -> void:
	var pc: Dictionary = cfg.get("pebbles", {})
	var cap: int = _roll_mm.multimesh.instance_count
	var grain := kind == &"grain"
	for i in count:
		if _rollers.size() >= cap:
			_rollers.remove_at(0)
		var sz: Array = pc.get("size", [0.025, 0.06])
		var r := _rng.randf_range(0.006, 0.011) if grain else _rng.randf_range(float(sz[0]), float(sz[1])) * 0.5
		var c := col
		if c.a <= 0.0:
			var g := _rng.randf_range(0.32, 0.55)
			c = Color(g, g * 0.96, g * 0.9)
		else:
			var j := _rng.randf_range(0.85, 1.1)
			c = Color(c.r * j, c.g * j, c.b * j)
		var v := (dir.normalized() + Vector3(_rng.randf_range(-0.4, 0.4), 0, _rng.randf_range(-0.4, 0.4))) \
			* (_rng.randf_range(0.25, 0.6) if grain else _rng.randf_range(0.6, 1.4))
		var off := Vector3(_rng.randf_range(-0.08, 0.08), 0, _rng.randf_range(-0.08, 0.08))
		var life := _rng.randf_range(0.9, 1.6) if grain else float(pc.get("life", 7.0)) * _rng.randf_range(0.7, 1.0)
		_rollers.append([pos + off, Vector3(v.x, 0, v.z), life, r, c,
			Basis(Vector3(_rng.randf(), _rng.randf(), _rng.randf()).normalized(), _rng.randf() * TAU), life, grain])
	emitted[kind] = int(emitted.get(kind, 0)) + count

func _sim_rollers(dt: float) -> void:
	var mm := _roll_mm.multimesh
	if _rollers.is_empty():
		mm.visible_instance_count = 0
		return
	var pc: Dictionary = cfg.get("pebbles", {})
	var fr := float(pc.get("friction", 0.55))
	var wl: float = _world.water_level() if _world.has_method(&"water_level") else -1e9
	var keep: Array = []
	for r: Array in _rollers:
		r[2] = float(r[2]) - dt
		if float(r[2]) <= 0.0:
			continue
		var p: Vector3 = r[0]
		var v: Vector3 = r[1]
		var n: Vector3 = _world.normal_at(p.x, p.z)
		var mu := fr * (2.4 if bool(r[7]) else 1.0)
		# скатывающая сила вдоль склона минус трение качения
		var a := Vector3(n.x, 0, n.z) * 9.8 * n.y
		var sp := v.length()
		if sp > 1e-3:
			a -= v / sp * mu * 9.8 * n.y * 0.35
		elif a.length() < mu * 9.8 * n.y * 0.35:
			a = Vector3.ZERO      # лежит: склон слишком пологий
		v += a * dt
		if v.length() < 0.02 and a == Vector3.ZERO:
			v = Vector3.ZERO
		v = v.limit_length(4.0)
		p += v * dt
		var rad := float(r[3])
		p.y = float(_world.height_at(p.x, p.z)) + rad * 0.75
		if p.y < wl - 0.05:          # ушёл под воду
			continue
		if v.length() > 1e-3:
			var axis := Vector3.UP.cross(v).normalized()
			r[5] = (Basis(axis, v.length() * dt / maxf(rad, 0.004)) * (r[5] as Basis)).orthonormalized()
		r[0] = p
		r[1] = v
		keep.append(r)
	_rollers = keep
	var i := 0
	for r: Array in _rollers:
		var k := clampf(float(r[2]) / 0.6, 0.0, 1.0)     # в конце жизни утопает/уменьшается
		var rad := float(r[3]) * lerpf(0.4, 1.0, k)
		mm.set_instance_transform(i, Transform3D((r[5] as Basis).scaled(Vector3(rad, rad, rad)), r[0]))
		mm.set_instance_color(i, r[4])
		i += 1
	mm.visible_instance_count = i

func rollers_active() -> int:
	return _rollers.size()

# ---------------------------------------------------------------- грязь на ногах

const DIRT_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
uniform float dirt = 0.0;
uniform float foot_y = 0.0;
uniform float height = 0.55;
uniform vec3 dirt_color : source_color = vec3(0.23, 0.17, 0.11);
varying vec3 wp;
float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float above = wp.y - foot_y;
	float n = vn(wp.xz * 11.0 + vec2(wp.y * 9.0)) * 0.6 + vn(wp.xz * 31.0 - vec2(wp.y * 23.0)) * 0.4;
	// чем больше грязи, тем выше она поднимается по ногам; край — рваный
	float top = height * (0.3 + 0.7 * dirt);
	float k = 1.0 - smoothstep(top * (0.55 + 0.5 * n), top * (0.75 + 0.5 * n), above);
	k *= step(-0.05, above) * clamp(dirt * 1.6, 0.0, 1.0);
	ALBEDO = dirt_color * (0.75 + 0.5 * n);
	ROUGHNESS = mix(0.95, 0.35, step(0.7, dirt));
	ALPHA = k * 0.92;
}
"""

func dirt_of(n: Node) -> float:
	return float(n.get_meta(&"dirt", 0.0)) if n else 0.0

func _update_dirt(dt: float) -> void:
	var dc: Dictionary = cfg.get("dirt", {})
	var rain := float(_world.rain_factor()) if _world.has_method(&"rain_factor") else 0.0
	var cam := get_viewport().get_camera_3d()
	for id in _dirty_nodes.keys():
		var nv = _dirty_nodes[id]
		if not is_instance_valid(nv):
			_dirty_nodes.erase(id)
			continue
		var n := nv as Node3D
		var d := dirt_of(n)
		if n.get("swimming") == true:
			d = 0.0
		else:
			d -= dt / float(dc.get("dry_s", 600.0)) + rain * dt / float(dc.get("wash_rain", 40.0))
		d = maxf(d, 0.0)
		n.set_meta(&"dirt", d)
		var near := cam == null or cam.global_position.distance_to(n.global_position) < float(dc.get("near", 30.0))
		_apply_dirt(n, d if near else 0.0, dc)
		if d <= 0.0:
			_dirty_nodes.erase(id)

func _apply_dirt(n: Node3D, d: float, dc: Dictionary) -> void:
	var mat: ShaderMaterial = n.get_meta(&"_dirt_mat") if n.has_meta(&"_dirt_mat") else null
	if d <= 0.001:
		if mat:
			for m in n.find_children("*", "MeshInstance3D", true, false):
				if (m as MeshInstance3D).material_overlay == mat:
					(m as MeshInstance3D).material_overlay = null
			n.remove_meta(&"_dirt_mat")
		return
	if mat == null:
		mat = ShaderMaterial.new()
		mat.shader = _dirt_shader
		var c: Array = dc.get("color", [0.23, 0.17, 0.11])
		mat.set_shader_parameter(&"dirt_color", Color(float(c[0]), float(c[1]), float(c[2])))
		mat.set_shader_parameter(&"height", float(dc.get("height", 0.55)))
		var k := 0
		for m in n.find_children("*", "MeshInstance3D", true, false):
			var mi := m as MeshInstance3D
			if mi.material_overlay == null and mi.is_visible_in_tree() and k < 24:
				mi.material_overlay = mat
				k += 1
		n.set_meta(&"_dirt_mat", mat)
	mat.set_shader_parameter(&"dirt", d)
	mat.set_shader_parameter(&"foot_y", float(_world.height_at(n.global_position.x, n.global_position.z)))

# ---------------------------------------------------------------- декор: норки

func decor_types() -> Array:
	return _decor.keys()

func _make_decor(t: StringName) -> void:
	var hole := CylinderMesh.new()       # тёмная лунка: низкий конус вглубь
	hole.top_radius = 1.0
	hole.bottom_radius = 0.55
	hole.height = 0.5
	hole.radial_segments = 10
	hole.rings = 1
	hole.cap_bottom = false
	var hm := StandardMaterial3D.new()
	hm.vertex_color_use_as_albedo = true
	hm.roughness = 1.0
	hm.cull_mode = BaseMaterial3D.CULL_DISABLED
	hole.material = hm
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 1.7
	ball.radial_segments = 5
	ball.rings = 3
	var bm := StandardMaterial3D.new()
	bm.vertex_color_use_as_albedo = true
	bm.roughness = 0.95
	ball.material = bm
	var e := {"list": [], "center": Vector2.INF}
	for pair in [["holes", hole], ["balls", ball]]:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = pair[1]
		mm.instance_count = 0
		var mi := MultiMeshInstance3D.new()
		mi.name = "Decor_%s_%s" % [t, pair[0]]
		mi.multimesh = mm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		e[pair[0]] = mi
	_decor[t] = e

static func _hash(ix: int, iz: int, salt: int) -> float:
	var h := (ix * 73856093) ^ (iz * 19349663) ^ (salt * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return float(h & 0xFFFFFF) / float(0xFFFFFF)

func _update_decor(t: StringName, cam: Vector3) -> void:
	var e: Dictionary = _decor[t]
	var c: Dictionary = cfg.decor[String(t)]
	var cell := float(c.get("cell", 3.0))
	var c2 := Vector2(cam.x, cam.z)
	if (e.center as Vector2).distance_to(c2) < cell * 1.5:
		return
	e.center = c2
	var rad := float(c.get("radius", 34.0))
	var surfs: Array = c.get("surfaces", ["sand"])
	var wl: float = _world.water_level() if _world.has_method(&"water_level") else 0.0
	var salt := String(t).hash()
	var list: Array = []
	var holes: Array = []
	var balls: Array = []
	var hr: Array = c.get("hole_r", [0.04, 0.06])
	var br: Array = c.get("ball_r", [0.008, 0.016])
	var rr: Array = c.get("ring_r", [0.08, 0.3])
	var bn: Array = c.get("balls", [5, 12])
	var hc: Array = c.get("hole_color", [0.12, 0.1, 0.08])
	var x0 := int(floor((cam.x - rad) / cell))
	var x1 := int(floor((cam.x + rad) / cell))
	var z0 := int(floor((cam.z - rad) / cell))
	var z1 := int(floor((cam.z + rad) / cell))
	for ix in range(x0, x1 + 1):
		for iz in range(z0, z1 + 1):
			if _hash(ix, iz, salt) > float(c.get("chance", 0.15)):
				continue
			var x := (ix + 0.15 + 0.7 * _hash(ix, iz, salt + 1)) * cell
			var z := (iz + 0.15 + 0.7 * _hash(ix, iz, salt + 2)) * cell
			if Vector2(x, z).distance_to(c2) > rad:
				continue
			var s: StringName = Surfaces.ground_at(x, z, _world)
			if not surfs.has(String(s)):
				continue
			var y: float = _world.height_at(x, z)
			if y < wl + 0.05 or y > wl + float(c.get("max_h_above_water", 2.2)):
				continue
			var n: Vector3 = _world.normal_at(x, z)
			if n.y < 0.9:
				continue
			var p := Vector3(x, y, z)
			list.append(p)
			var r := lerpf(float(hr[0]), float(hr[1]), _hash(ix, iz, salt + 3))
			var up := Basis(Quaternion(Vector3.UP, n))
			holes.append([Transform3D(up.scaled(Vector3(r, r * 0.5, r)), p + n * (0.012 - r * 0.25)), Color(float(hc[0]), float(hc[1]), float(hc[2]))])
			var sand := _sand_color(s, float(c.get("ball_tint", 0.82)))
			var cnt := int(lerpf(float(bn[0]), float(bn[1]) + 0.99, _hash(ix, iz, salt + 4)))
			for k in cnt:
				var a := _hash(ix * 31 + k, iz, salt + 5) * TAU
				var dd := lerpf(float(rr[0]), float(rr[1]), pow(_hash(ix, iz * 17 + k, salt + 6), 0.7))
				var b := lerpf(float(br[0]), float(br[1]), _hash(ix + k, iz - k, salt + 7))
				var q := p + Vector3(cos(a) * dd, 0, sin(a) * dd)
				q.y = float(_world.height_at(q.x, q.z)) + b * 0.45
				var j := 0.9 + 0.2 * _hash(k, ix, iz)
				balls.append([Transform3D(Basis().scaled(Vector3(b, b, b)), q), Color(sand.r * j, sand.g * j, sand.b * j)])
	e.list = list
	_fill(e.holes, holes)
	_fill(e.balls, balls)

func _fill(mi: MultiMeshInstance3D, items: Array) -> void:
	var mm := mi.multimesh
	mm.instance_count = items.size()
	for i in items.size():
		mm.set_instance_transform(i, items[i][0])
		mm.set_instance_color(i, items[i][1])

func _sand_color(s: StringName, tint: float) -> Color:
	var a = Surfaces.fx(&"sand").get("trickle_color", [0.86, 0.76, 0.58])
	var col := Color(float(a[0]), float(a[1]), float(a[2])) * tint
	if s == &"wet_sand":
		col = col * 0.78
	col.a = 1.0
	return col

## Норки типа type (по умолчанию все) в радиусе r от pos — для существ, которые в них прячутся.
func burrows_near(pos: Vector3, r: float, type: StringName = &"") -> Array:
	var out: Array = []
	for t in _decor.keys():
		if type != &"" and t != type:
			continue
		for p: Vector3 in _decor[t].list:
			if Vector2(p.x - pos.x, p.z - pos.z).length() <= r:
				out.append(p)
	return out
