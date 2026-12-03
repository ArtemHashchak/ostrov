extends TestCase
## v5.3 (агент Q): водный набор ядра «конструктора» WaterKit — по типам, без моделей.
## Мир-заглушка: пологий берег (лагуна до x≈40, дальше пляж), без острова и океана.
## Проверки: классы размеров, блинчики (чистая физика и полёт снаряда), всплески по классам,
## вход в воду узлов групп, капли-пятна с мокрого тела, выдох и пузыри со дна, пузырьки
## от шага на мелководье, мальки/водомерки и испуг, капли с мокрых листьев, отражения по пресетам.

func _init() -> void:
	scene_path = "res://tests/empty_stage.tscn"

class FakeWorld extends Node3D:
	var wet := 0.0
	func height_at(x: float, z: float) -> float:
		return -2.0 + x * 0.05
	func normal_at(_x: float, _z: float) -> Vector3:
		return Vector3.UP
	func water_level() -> float:
		return 0.0
	func wave_height(_x: float, _z: float) -> float:
		return 0.0
	func lake_level_at(_x: float, _z: float) -> float:
		return -INF
	func zone_at(x: float, _z: float) -> StringName:
		return &"lagoon" if x < 40.0 else &"beach"
	func vegetation_drag(_x: float, z: float) -> float:
		return 0.6 if z > 20.0 else 0.0
	func wetness() -> float:
		return wet
	func rain_intensity() -> float:
		return 0.0
	func is_night() -> bool:
		return false
	func storm_intensity() -> float:
		return 0.0

class Walker extends CharacterBody3D:
	var under := false
	func is_underwater() -> bool:
		return under

func run() -> void:
	var k: Node = get_node_or_null(^"/root/WaterKit")
	check(k != null, "автозагрузка WaterKit есть")
	if k == null:
		return
	var w := FakeWorld.new()
	w.add_to_group(&"world")
	scene.add_child(w)
	var cam := Camera3D.new()
	scene.add_child(cam)
	cam.current = true
	cam.global_position = Vector3(20, 3, 0)
	await wait_frames(2)

	# --- типы и классы
	check(k.call(&"type_at", Vector3(20, 0, 0)) == &"lagoon", "лагуна по зоне мира")
	check(k.call(&"type_at", Vector3(60, 0, 0)) == &"", "на суше воды нет")
	check(k.call(&"size_class", 0.08) == &"tiny", "камешек — tiny")
	check(k.call(&"size_class", 0.3) == &"small", "кокос — small")
	check(k.call(&"size_class", 0.8) == &"medium", "ящик — medium")
	check(k.call(&"size_class", 1.8) == &"large", "тело — large")
	check(k.call(&"size_class", 5.0) == &"huge", "лодка — huge")
	check(int(k.call(&"reflect_steps", 0)) == 0 and int(k.call(&"reflect_steps", 3)) > 0, "отражения: выкл на Низком, есть на Ультра")
	check(bool(GraphicsQuality.preset(2).ssr) and bool(GraphicsQuality.preset(3).ssr) and not bool(GraphicsQuality.preset(0).ssr),
		"SSR (лужи) — на Высоком/Ультра")

	# --- блинчики: чистая физика
	var r: Dictionary = k.call(&"skim_bounce", Vector3(12, -1.4, 0), &"stone", 0.9)
	check(bool(r.skip), "плоский камень полого — отскок")
	check((r.vel as Vector3).y > 0.0 and (r.vel as Vector3).x < 12.0 and (r.vel as Vector3).x > 8.0, "после отскока вверх, по горизонтали теряет (%s)" % str(r.vel))
	check(not bool((k.call(&"skim_bounce", Vector3(8, -8, 0), &"stone", 0.9) as Dictionary).skip), "круто (45°) — тонет")
	check(not bool((k.call(&"skim_bounce", Vector3(12, -1.4, 0), &"coconut", 0.9) as Dictionary).skip), "кокос не плоский — не прыгает")
	check(not bool((k.call(&"skim_bounce", Vector3(12, -1.4, 0), &"stone", 0.05) as Dictionary).skip), "на волне (гладь 0.05) — не прыгает")
	check(not bool((k.call(&"skim_bounce", Vector3(2.5, -0.2, 0), &"stone", 0.9) as Dictionary).skip), "медленно — не прыгает")

	# --- блинчики: настоящий бросок (Combat.throw_item → CombatProjectile → хук WaterKit)
	var stats: Dictionary = k.get(&"stats")
	var wakes0: int = (WaterWakes.get(&"pts") as Array).size()
	var thrower := Node3D.new()
	scene.add_child(thrower)
	thrower.global_position = Vector3(2, 0.8, 0)
	var s0 := int(stats.skips)
	var pr: Node = Combat.throw_item(thrower, &"stone", Vector3(2, 0.7, 0), Vector3(1, -0.08, 0).normalized(), 1.0)
	check(pr != null, "камень брошен")
	var max_x := 0.0
	for i in 240:
		await wait_frames(1)
		if not is_instance_valid(pr):
			break
		max_x = maxf(max_x, (pr as Node3D).global_position.x)
	var skips := int(stats.skips) - s0
	check(skips >= 3, "камень прыгнул по воде %d раз" % skips)
	check(max_x > 12.0, "улетел блинчиками дальше 10 м (x=%.1f)" % max_x)
	check((WaterWakes.get(&"pts") as Array).size() > wakes0, "на каждом касании — кольцо на воде (WaterWakes)")
	# не плоский — всплеск и в воду
	var sp0 := int(stats.splash)
	var s1 := int(stats.skips)
	Combat.state(thrower).busy_until = 0.0
	var pr2: Node = Combat.throw_item(thrower, &"coconut", Vector3(2, 0.7, 0), Vector3(1, -0.08, 0).normalized(), 1.0)
	for i in 120:
		await wait_frames(1)
		if not is_instance_valid(pr2) or int(stats.splash) > sp0:
			break
	check(int(stats.splash) > sp0 and int(stats.skips) == s1, "кокос — всплеск без отскоков")

	# --- всплески по классам
	var dp: WaterFxPool = k.get(&"drop_pool")
	var bp: WaterFxPool = k.get(&"bubble_pool")
	dp.clear()
	bp.clear()
	k.call(&"splash", Vector3(15, 0, 3), 0.3, 4.0)
	var n_small := dp.count
	var b_small := bp.count
	dp.clear()
	bp.clear()
	k.call(&"splash", Vector3(15, 0, 3), 1.8, 4.0)
	check(dp.count > n_small * 2, "тело брызгает сильнее кокоса (%d > %d)" % [dp.count, n_small])
	check(bp.count > b_small, "и пузырей больше (%d > %d)" % [bp.count, b_small])
	check(n_small > 4, "у кокоса корона брызг (%d)" % n_small)

	# --- вход узла группы pickups в воду сверху
	var sp1 := int(stats.splash)
	var box := Node3D.new()
	box.add_to_group(&"pickups")
	box.set_meta(&"water_size", 0.3)
	scene.add_child(box)
	box.global_position = Vector3(18, 2.0, 2)
	await wait(0.6)
	for i in 30:
		box.global_position.y -= 0.12
		await wait_frames(1)
	check(int(stats.splash) > sp1, "упавший в воду предмет — всплеск")

	# --- капли с мокрого тела на суше → пятна (п.22)
	var sp := k.get(&"spot_pool") as WaterFxPool
	sp.clear()
	cam.global_position = Vector3(60, 4, 0)
	var walker := Walker.new()
	walker.add_to_group(&"characters")
	scene.add_child(walker)
	walker.global_position = Vector3(60, 1.0, 0)
	walker.set_meta(&"wetness", 1.0)
	for i in 40:
		walker.global_position.x += 0.05
		await wait_frames(1)
	await wait(0.6)
	check(sp.count >= 4, "мокрый оставляет пятна капель (%d)" % sp.count)
	var on_ground := true
	for i in sp.count:
		var p := sp.position_of(i)
		if absf(p.y - w.height_at(p.x, p.z)) > 0.05:
			on_ground = false
	check(on_ground, "пятна лежат на земле")
	var life0 := sp.life_of(0)
	walker.set_meta(&"wetness", 0.0)
	var cnt := sp.count
	await wait(0.5)
	check(sp.count == cnt and sp.life_of(0) < life0 - 0.5, "сухой — новых пятен нет, старые сохнут (на солнце быстрее)")

	# --- выдох под водой (п.23)
	cam.global_position = Vector3(10, -0.5, 0)
	walker.global_position = Vector3(10, -1.4, 0)
	walker.under = true
	var ex0 := int(stats.exhale)
	await wait(5.5)
	check(int(stats.exhale) > ex0, "под водой — пузыри выдоха (%d)" % (int(stats.exhale) - ex0))
	var above := 0
	for i in bp.count:
		if bp.position_of(i).y > 0.02:
			above += 1
	check(above == 0, "пузыри лопаются у поверхности, не вылетают в воздух")
	check(int(stats.vents) > 0, "со дна поднимаются струйки пузырей (%d)" % int(stats.vents))
	walker.under = false

	# --- шаги на мелководье → пузырьки из песка (п.29)
	var sb0 := int(stats.step_bubbles)
	cam.global_position = Vector3(30, 2, 0)
	walker.global_position = Vector3(30, -0.5, 0)  # дно на -0.5, глубина 0.5
	for i in 8:
		walker.global_position.z += 0.7
		await wait_frames(2)
	check(int(stats.step_bubbles) - sb0 >= 4, "шаги по дну — пузырьки (%d)" % (int(stats.step_bubbles) - sb0))

	# --- мальки и водомерки (п.27)
	walker.global_position = Vector3(80, 2, 0)
	var cr := k.get(&"critters") as WaterCritters
	cr.clear()
	cam.global_position = Vector3(30, 2, 0)
	await wait(1.2)
	check(cr.count > 0, "в лагуне живут мелкие обитатели (%d)" % cr.count)
	var kinds := {}
	for i in cr.count:
		kinds[cr.kind_of(i)] = true
	check(kinds.has(&"fry"), "мальки есть")
	if cr.count > 0:
		var tp := cr.position_of(0)
		var d_before := Vector2(tp.x, tp.z)
		var nsc: int = k.call(&"scare", tp + Vector3(0.2, 0, 0), 0.6)
		check(nsc >= 1 and cr.fear_of(0) > 0.0, "испуг от всплеска/ноги")
		await wait(0.4)
		var pa := cr.position_of(0)
		check(Vector2(pa.x, pa.z).distance_to(Vector2(tp.x + 0.2, tp.z)) > d_before.distance_to(Vector2(tp.x + 0.2, tp.z)) + 0.2,
			"разбежались от точки испуга")
	var all_wet := true
	for i in cr.count:
		var p := cr.position_of(i)
		if w.height_at(p.x, p.z) > 0.0:
			all_wet = false
	check(all_wet, "обитатели не выходят на сушу")

	# --- капли с мокрых листьев (п.28)
	check(int(k.call(&"leaf_touch", Vector3(60, 2, 0), 0.5, 0.0)) == 0, "сухая листва — без капель")
	cam.global_position = Vector3(60, 3, 25)
	w.wet = 0.9
	var lf0 := int(stats.leaf)
	walker.global_position = Vector3(60, 1.0, 25)
	walker.velocity = Vector3(2, 0, 0)
	for i in 30:
		walker.global_position.x += 0.06
		await wait_frames(1)
	check(int(stats.leaf) > lf0, "идёшь через мокрую листву — капли падают")
	w.wet = 0.0
	walker.queue_free()
	await wait_frames(2)
