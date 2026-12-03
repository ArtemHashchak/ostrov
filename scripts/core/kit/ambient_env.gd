class_name AmbientEnv
extends RefCounted
## Набор (docs/CORE_KIT.md): единственная точка, через которую системы набора узнают о мире.
## Сеттинг подключается сюда — достаточно, чтобы «мир» (BuildEnv.world()) умел то, что умеет
## (zone_at / time_of_day / rain_intensity / wind_speed / height_at / water_level); чего нет —
## берётся нейтральное значение. Тесты и полигон могут подменить любое значение через override.

static var override: Dictionary = {}

static func world() -> Node:
	return BuildEnv.world()

static func hour() -> float:
	if override.has("hour"):
		return float(override.hour)
	var w := world()
	if w and w.has_method(&"time_of_day"):
		return float(w.call(&"time_of_day"))
	return 12.0

static func rain() -> float:
	if override.has("rain"):
		return float(override.rain)
	var w := world()
	if w and w.has_method(&"rain_intensity"):
		return float(w.call(&"rain_intensity"))
	return 0.0

static func wind() -> float:
	if override.has("wind"):
		return float(override.wind)
	var w := world()
	if w:
		if w.has_method(&"wind_speed"):
			return float(w.call(&"wind_speed"))
		var v: Variant = w.get(&"wind_speed")
		if v is float or v is int:
			return float(v)
	return 2.0

static func zone_at(p: Vector3) -> StringName:
	if override.has("zone"):
		return StringName(override.zone)
	var w := world()
	if w == null:
		return &"grass"
	if w.has_method(&"zone_at"):
		return w.call(&"zone_at", p.x, p.z)
	if w.has_method(&"biome_at"):
		return w.call(&"biome_at", p.x, p.z)
	return &""

static func ground(x: float, z: float) -> float:
	if override.has("ground"):
		return float(override.ground)
	return BuildEnv.height_at(x, z)

static func water_level() -> float:
	if override.has("water"):
		return float(override.water)
	return BuildEnv.water_level()

static func is_land(p: Vector3) -> bool:
	return ground(p.x, p.z) > water_level() + 0.05

## Подходит ли час окну [a, b] (через полночь — a > b).
static func in_hours(h: float, win: Array) -> bool:
	if win.size() < 2:
		return true
	var a := float(win[0])
	var b := float(win[1])
	return (h >= a and h <= b) if a <= b else (h >= a or h <= b)

## Актёры рядом (ходят, касаются, пугают). Если в проекте есть общее поле взаимодействия
## (InteractionField из набора) — берём из него, иначе из групп characters/animals.
## Элемент: {node, pos, vel, radius, ground (стоит ли на земле)}.
static func actors_near(center: Vector3, r: float) -> Array:
	var out: Array = []
	var tree := BuildEnv.tree()
	if tree == null:
		return out
	var field := tree.root.get_node_or_null(^"InteractionField")
	if field and field.has_method(&"actors_near"):
		var got: Variant = field.call(&"actors_near", center, r)
		if got is Array:
			for a in got:
				if a is Dictionary and (a as Dictionary).has("pos"):
					out.append(a)
			return out
	var r2 := r * r
	for grp in [&"characters", &"animals"]:
		for n in tree.get_nodes_in_group(grp):
			var nd := n as Node3D
			if nd == null or not is_instance_valid(nd) or not nd.is_inside_tree() or not nd.visible:
				continue
			var p := nd.global_position
			if p.distance_squared_to(center) > r2:
				continue
			var vel := Vector3.ZERO
			if nd is CharacterBody3D:
				vel = (nd as CharacterBody3D).velocity
			else:
				var sp: Variant = nd.get(&"speed")
				var hd: Variant = nd.get(&"heading")
				if sp != null and hd != null:
					vel = Vector3(-sin(float(hd)), 0.0, -cos(float(hd))) * float(sp)
			var on_ground := true
			if nd is CharacterBody3D:
				on_ground = (nd as CharacterBody3D).is_on_floor() or p.y - ground(p.x, p.z) < 0.25
			else:
				on_ground = p.y - ground(p.x, p.z) < 0.4
			var rad := 0.35 if nd.is_in_group(&"characters") else clampf(float(nd.get_meta(&"push_radius", 0.3)), 0.1, 1.5)
			out.append({"node": nd, "pos": p, "vel": vel, "radius": rad, "ground": on_ground})
	return out
