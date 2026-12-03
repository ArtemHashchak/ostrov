extends TestCase
## v5.3 (агент P): поверхности 13–21 как ТИПЫ — Surfaces.fx + SandTracks (тип/возраст/вода у отпечатка)
## + GroundFx (пыль, брызги/грязь, струйки, камешки, норки). Фальшивый мир: x<0 — песчаный склон,
## 0..20 — грязь, 20..40 — галечный склон; вода на y=0.

func _init() -> void:
	scene_path = "res://tests/empty_stage.tscn"

class FakeWorld extends Node3D:
	var rain := 0.0
	var wet := 0.0
	func height_at(x: float, z: float) -> float:
		if x >= 20.0:
			return 2.0 + (x - 20.0) * 0.35          # галечный склон ~19°
		if x < 0.0:
			return 1.0 + absf(x) * 0.25             # песчаный склон
		return 1.0 + z * 0.0
	func normal_at(x: float, z: float) -> Vector3:
		var e := 0.05
		var dx := height_at(x + e, z) - height_at(x - e, z)
		var dz := height_at(x, z + e) - height_at(x, z - e)
		return Vector3(-dx, 2.0 * e, -dz).normalized()
	func zone_at(x: float, _z: float) -> StringName:
		if x >= 20.0:
			return &"volcanic"
		if x < 0.0:
			return &"beach"
		return &"swamp"
	func biome_at(x: float, z: float) -> StringName:
		return zone_at(x, z)
	func water_level() -> float:
		return 0.0
	func rain_factor() -> float:
		return rain
	func wetness() -> float:
		return wet

func run() -> void:
	# --- данные: поверхности несут fx, а не модели
	check(Surfaces.fx(&"sand").has("crumble"), "у песка есть осыпание краёв")
	check(Surfaces.fx(&"mud").has("fill_water") and Surfaces.fx(&"mud").has("dirt"), "у грязи — вода в следах и грязь на ногах")
	check(Surfaces.fx(&"gravel").has("pebbles"), "у гравия — камешки")
	check(Surfaces.fx(&"moss_rock").has("scrape"), "у мохового камня — сдир")
	check(Surfaces.fx(&"dirt").has("dust"), "у сухой земли — пыль")
	var fw := FakeWorld.new()
	fw.add_to_group(&"world")
	scene.add_child(fw)
	check(Surfaces.ground_at(-5, 0, fw) == &"sand", "склон пляжа — песок (%s)" % Surfaces.ground_at(-5, 0, fw))
	check(Surfaces.ground_at(5, 0, fw) == &"mud", "болото — грязь (%s)" % Surfaces.ground_at(5, 0, fw))
	check(Surfaces.ground_at(25, 0, fw) == &"gravel", "вулканический склон — гравий (%s)" % Surfaces.ground_at(25, 0, fw))
	# --- SandTracks: отпечаток в грязи набирает воду, на песке — осыпается
	var st: Node = SandTracks
	st.set(&"_world", fw)
	var prints: Array = st.get(&"prints")
	prints.clear()
	st.call(&"_add", Vector2(5, 0), Vector2(0, -1), 0, 1.0, 0.25, 0, 0.3)
	st.call(&"_add", Vector2(-5, 0), Vector2(0, -1), 1, 1.0, 0.25, 0, 0.3)
	prints = st.get(&"prints")
	check(prints.size() == 2, "два отпечатка (грязь, песок)")
	if prints.size() == 2:
		check(StringName(prints[0][9]) == &"mud" and StringName(prints[1][9]) == &"sand", "у отпечатка записан тип грунта")
		for i in 40:
			st.call(&"_decay", 1.0)
		prints = st.get(&"prints")
		check(prints.size() >= 1 and float(prints[0][11]) > 0.3, "через 40 с след в грязи наполнился водой (%.2f)" % (float(prints[0][11]) if prints.size() else -1.0))
		check(prints.size() >= 2 and float(prints[1][10]) >= 39.0, "возраст отпечатка на песке растёт (для осыпания)")
		check(prints.size() >= 2 and float(prints[1][11]) < 0.05, "в сухом песке воды нет")
	# --- скребок по моховому камню: тип задан объектом, не рельефом
	var n0: int = (st.get(&"prints") as Array).size()
	st.call(&"_add", Vector2(30, 5), Vector2(0, -1), 0, 0.6, 0.3, 0, 0.0, &"moss_rock")
	check((st.get(&"prints") as Array).size() == n0 + 1, "сдир мха пишется в карту следов")
	# --- GroundFx: реакции на шаг по типам
	var gf: Node = GroundFx
	var cam := Camera3D.new()       # эффекты только у камеры (≤45 м)
	scene.add_child(cam)
	cam.global_position = Vector3(5, 6, 10)
	cam.make_current()
	gf.set(&"_world", fw)
	var em: Dictionary = gf.get(&"emitted")
	em.clear()
	var walker := Node3D.new()
	scene.add_child(walker)
	walker.global_position = Vector3(5, 1, 0)
	gf.call(&"_on_step", Vector3(5, 1, 0), Vector2(0, -1), 1.4, walker)
	check(int(em.get(&"splash", 0)) == 1, "шаг по грязи — брызги")
	check(float(walker.get_meta(&"dirt", 0.0)) > 0.05, "ноги испачкались (%.2f)" % float(walker.get_meta(&"dirt", 0.0)))
	gf.call(&"_on_step", Vector3(-5, 2.25, 0), Vector2(1, 0), 1.4, walker)
	check(int(em.get(&"grain", 0)) >= 6, "шаг на песчаном склоне — песок стекает (%d)" % int(em.get(&"grain", 0)))
	gf.call(&"_on_step", Vector3(25, 3.75, 0), Vector2(0, -1), 1.4, walker)
	check(int(em.get(&"pebble", 0)) >= 1, "шаг по галечному склону — камешки (%d)" % int(em.get(&"pebble", 0)))
	# камешки катятся вниз по склону (к -x) и тормозят на ровном
	var r0: Array = (gf.get(&"_rollers") as Array).duplicate(true)
	var x_before := 0.0
	var cnt := 0
	for r: Array in r0:
		if not bool(r[7]):
			x_before += (r[0] as Vector3).x
			cnt += 1
	for i in 30:
		gf.call(&"_sim_rollers", 1.0 / 30.0)
	var x_after := 0.0
	var cnt2 := 0
	for r: Array in gf.get(&"_rollers"):
		if not bool(r[7]):
			x_after += (r[0] as Vector3).x
			cnt2 += 1
	if cnt > 0 and cnt2 > 0:
		check(x_after / cnt2 < x_before / cnt - 0.1, "камешки катятся вниз по склону (%.2f → %.2f)" % [x_before / cnt, x_after / cnt2])
	else:
		check(false, "камешки живы после 1 с (%d/%d)" % [cnt, cnt2])
	for r: Array in gf.get(&"_rollers"):
		var p: Vector3 = r[0]
		check(absf(p.y - (fw.height_at(p.x, p.z) + float(r[3]) * 0.75)) < 0.02, "камешек лежит на рельефе")
		break
	# пыль: только бегом и только сухо
	fw.zone_at(0, 0)
	em.clear()
	var dust_x := -5.0
	gf.call(&"_on_step", Vector3(dust_x, 2.25, 3), Vector2(0, -1), 1.5, walker)
	check(int(em.get(&"dust", 0)) == 0, "шагом пыли нет")
	# сухая земля для пыли: делаем зону dirt через мету таблицы — dry_hollow
	var dw := DirtWorld.new()
	scene.add_child(dw)
	gf.set(&"_world", dw)
	gf.call(&"_on_step", Vector3(0, 1, 0), Vector2(0, -1), 5.0, walker)
	check(int(em.get(&"dust", 0)) == 1, "бег по сухой земле — пыль")
	dw.rain = 0.6
	gf.call(&"_on_step", Vector3(0, 1, 0), Vector2(0, -1), 5.0, walker)
	check(int(em.get(&"dust", 0)) == 1, "в дождь пыли нет")
	# грязь смывается в дождь
	walker.set_meta(&"dirt", 0.5)
	(gf.get(&"_dirty_nodes") as Dictionary)[walker.get_instance_id()] = walker
	gf.call(&"_update_dirt", 10.0)
	check(float(walker.get_meta(&"dirt", 0.0)) < 0.45, "дождь смывает грязь (%.2f)" % float(walker.get_meta(&"dirt", 0.0)))
	# --- норки: детерминированные, только на песке, у воды
	gf.set(&"_world", fw)
	var dec: Dictionary = gf.get(&"_decor")
	check(dec.has(&"crab_burrow"), "тип декора «норка краба» из данных")
	if dec.has(&"crab_burrow"):
		dec[&"crab_burrow"].center = Vector2.INF
		gf.call(&"_update_decor", &"crab_burrow", Vector3(-4, 2, 0))
		var l1: Array = (dec[&"crab_burrow"].list as Array).duplicate()
		check(l1.size() > 0, "на песчаном склоне есть норки (%d)" % l1.size())
		var ok := true
		for p: Vector3 in l1:
			if Surfaces.ground_at(p.x, p.z, fw) != &"sand" or p.y > 2.2 + 0.01:
				ok = false
		check(ok, "норки только на песке и не выше 2,2 м над водой")
		var balls: MultiMesh = (dec[&"crab_burrow"].balls as MultiMeshInstance3D).multimesh
		check(balls.instance_count >= l1.size() * 5, "вокруг норок шарики грунта (%d)" % balls.instance_count)
		dec[&"crab_burrow"].center = Vector2.INF
		gf.call(&"_update_decor", &"crab_burrow", Vector3(-4, 2, 0))
		check((dec[&"crab_burrow"].list as Array) == l1, "раскладка детерминирована")
		if l1.size() > 0:
			check(gf.call(&"burrows_near", l1[0], 0.5).size() >= 1, "burrows_near находит норку")
	st.set(&"_world", null)
	gf.set(&"_world", null)

class DirtWorld extends Node3D:
	var rain := 0.0
	func height_at(_x: float, _z: float) -> float:
		return 1.0
	func normal_at(_x: float, _z: float) -> Vector3:
		return Vector3.UP
	func zone_at(_x: float, _z: float) -> StringName:
		return &"dry_hollow"
	func biome_at(_x: float, _z: float) -> StringName:
		return &"dry_hollow"
	func water_level() -> float:
		return 0.0
	func rain_factor() -> float:
		return rain
	func wetness() -> float:
		return 0.0
