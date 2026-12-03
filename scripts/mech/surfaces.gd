extends Node
## Поверхности, этап 1 (A3) — автозагрузка Surfaces. Материал под ногами → скорость,
## громкость шагов (для Perception), глубина следа (для SandTracks агента D).
##   Surfaces.at(pos) -> StringName (sand, wet_sand, dirt, mud, grass, forest, jungle, stone,
##                                    pebbles, coral, shallow_water, wood, metal, leaves_dry)
##   Surfaces.props(id) -> {speed, loud, track}
##   Surfaces.speed_mul_at(pos), loud_at(pos), track_at(pos)
## Источник: коллайдер под ногой (meta "surface" / группы, как GunFx.surface_of) или зона
## мира (World.zone_at / biome_at) → таблица assets/data/surfaces.json.

var _cache_pos := Vector3(INF, INF, INF)
var _cache_id: StringName = &"dirt"
var _cache_t := -1.0

func props(id: StringName) -> Dictionary:
	return (DataTables.get_value("surfaces", "surfaces", {}) as Dictionary).get(String(id), {"speed": 1.0, "loud": 0.4, "track": 0.5})

func at(pos: Vector3) -> StringName:
	var now := Time.get_ticks_msec() * 0.001
	if pos.distance_squared_to(_cache_pos) < 0.09 and now - _cache_t < 0.3:
		return _cache_id
	_cache_pos = pos
	_cache_t = now
	_cache_id = _compute(pos)
	return _cache_id

func _compute(pos: Vector3) -> StringName:
	var wl := BuildEnv.water_level()
	if pos.y < wl - 0.05:
		return &"shallow_water"
	var tree := get_tree()
	var vp := tree.root if tree else null
	if vp and vp.world_3d:
		var space := vp.world_3d.direct_space_state
		var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.3, pos + Vector3.DOWN * 0.6)
		var pl := tree.get_first_node_in_group(&"player")
		if pl is CollisionObject3D:
			q.exclude = [(pl as CollisionObject3D).get_rid()]
		var hit := space.intersect_ray(q)
		if not hit.is_empty() and hit.collider is Node:
			var c := hit.collider as Node
			if not _is_terrain(c):
				var s := GunFx.surface_of(c, hit.position, hit.normal)
				match s:
					&"wood", &"metal", &"stone":
						return s
	var w := BuildEnv.world()
	var zone: StringName = &""
	if w and w.has_method(&"zone_at"):
		zone = w.call(&"zone_at", pos.x, pos.z)
	elif w and w.has_method(&"biome_at"):
		zone = w.call(&"biome_at", pos.x, pos.z)
	var map: Dictionary = DataTables.get_value("surfaces", "zone_to_surface", {})
	var sid := StringName(map.get(String(zone), "dirt"))
	if sid == &"sand" and pos.y < wl + 0.55:
		sid = &"wet_sand"
	if sid == &"sand" and w and w.has_method(&"wetness") and float(w.call(&"wetness")) > 0.6:
		sid = &"wet_sand"
	return sid

static func _is_terrain(c: Node) -> bool:
	var cur := c
	for i in 4:
		if cur == null:
			return false
		if cur.is_in_group(&"terrain"):
			return true
		cur = cur.get_parent()
	return false

## Множитель скорости ходьбы (мелководье не считаем — у игрока свой WADE_MUL).
func speed_mul_at(pos: Vector3) -> float:
	var s := at(pos)
	if s == &"shallow_water":
		return 1.0
	return float(props(s).get("speed", 1.0))

func loud_at(pos: Vector3) -> float:
	return float(props(at(pos)).get("loud", 0.4))

func track_at(pos: Vector3) -> float:
	return float(props(at(pos)).get("track", 0.5))

# ---------------------------------------------------------------- v5.3 (ядро конструктора)
## Тип поверхности грунта в точке (x, z) только по зоне мира и рельефу — без луча (дёшево, для многих
## ходоков/эффектов). Песок у воды — wet_sand; песок/пепел на склоне остаётся песком (сползает, см. fx).
func ground_at(x: float, z: float, world: Node = null) -> StringName:
	var w: Node = world if world else BuildEnv.world()
	if w == null:
		return &"dirt"
	var wl := float(w.call(&"water_level")) if w.has_method(&"water_level") else BuildEnv.water_level()
	var h := float(w.call(&"height_at", x, z)) if w.has_method(&"height_at") else 0.0
	if h < wl - 0.05:
		# кромка прибоя (чуть ниже среднего уровня) — мокрый песок: там следы видны лучше всего
		return &"wet_sand" if h > wl - 0.4 and h < 1.0 and _sandy_zone(w, x, z) else &"shallow_water"
	var zone: StringName = &""
	if w.has_method(&"zone_at"):
		zone = w.call(&"zone_at", x, z)
	elif w.has_method(&"biome_at"):
		zone = w.call(&"biome_at", x, z)
	var map: Dictionary = DataTables.get_value("surfaces", "zone_to_surface", {})
	var sid := StringName(map.get(String(zone), "dirt"))
	if (sid == &"stone" or sid == &"gravel") and w.has_method(&"normal_at"):
		var n: Vector3 = w.call(&"normal_at", x, z)
		# пологая каменистая земля — щебень (камешки катятся), круча — скала
		sid = &"gravel" if n.y > 0.82 else &"stone"
	# выше «верха песка» рельеф рисует траву (terrain: sand_top..grass_start) — и ведёт себя как трава
	if sid == &"sand" and h > _grass_line(w):
		sid = &"grass"
	if sid == &"sand" and h < wl + 0.55:
		sid = &"wet_sand"
	if (sid == &"sand" or sid == &"dirt") and w.has_method(&"wetness") and float(w.call(&"wetness")) > 0.6:
		sid = &"wet_sand" if sid == &"sand" else &"mud"
	return sid

## Мелочи поверхности (fx) из таблицы: crumble, lighten, fill_water, fill_rain, splash, dirt, sink, fade,
## dust, trickle_slope, pebbles, scrape (+ цвета). Нет записи — пустой словарь.
func fx(id: StringName) -> Dictionary:
	return props(id).get("fx", {})

## Глубина следа (track) для типа: 0 — следов нет.
func track_of(id: StringName) -> float:
	return float(props(id).get("track", 0.0))

var _gl_world := 0
var _gl := INF
## Высота, выше которой песчаная зона на вид — трава (середина перехода в шейдере рельефа).
func _grass_line(w: Node) -> float:
	var id := w.get_instance_id()
	if id != _gl_world:
		_gl_world = id
		_gl = INF
		var m = w.get(&"terrain_material")
		if m is ShaderMaterial:
			var a = _param(m, &"sand_top")
			var b = _param(m, &"grass_start")
			if a != null and b != null:
				_gl = (float(a) + float(b)) * 0.5
	return _gl

## Параметр материала или значение по умолчанию из шейдера (незаданные get_shader_parameter даёт null).
static func _param(m: ShaderMaterial, n: StringName) -> Variant:
	var v = m.get_shader_parameter(n)
	if v == null and m.shader:
		v = RenderingServer.shader_get_parameter_default(m.shader.get_rid(), n)
	return v

static func _sandy_zone(w: Node, x: float, z: float) -> bool:
	var zone: StringName = &""
	if w.has_method(&"zone_at"):
		zone = w.call(&"zone_at", x, z)
	elif w.has_method(&"biome_at"):
		zone = w.call(&"biome_at", x, z)
	return zone in [&"beach", &"water", &"shallows", &"dunes", &"palm_belt", &"reef_flat", &"lagoon"]
