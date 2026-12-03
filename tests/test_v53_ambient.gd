## test-timeout: 600
extends TestCase
## v5.3 (агент R): набор «Живность рядом» (AmbientLife, docs/CORE_KIT.md). Кузнечики и мошкара
## от шагов (зоны/часы/погода), бабочки садятся на растения и на долго стоящего игрока и улетают,
## когда он двинется или рядом выстрел; светлячки ночью мигают и разлетаются от проходящего;
## мухи кружат над раненым/грязным; пружина опоры (птица садится на ветку → крона качается).

class Perch extends Node3D:
	var state: StringName = &"fly"

var AL: Node
var p: Player

func _sim(sec: float, cp: Vector3, dt := 0.05) -> void:
	var t := 0.0
	while t < sec:
		AL.tick(dt, cp)
		t += dt

func run() -> void:
	await wait(0.5)
	AL = get_tree().root.get_node_or_null(^"AmbientLife")
	check(AL != null, "автозагрузка AmbientLife есть")
	if AL == null:
		return
	AL.enabled = false        # шаги симуляции — вручную
	p = get_tree().get_first_node_in_group(&"player") as Player
	check(p != null, "игрок есть")
	var sw: Dictionary = AL.data.get("swarms", {})
	check(sw.size() >= 5, "типов роёв в данных: %d" % sw.size())
	for id in ["grasshopper", "midges", "butterfly", "firefly", "flies"]:
		check(sw.has(id), "тип %s описан данными" % id)
	var base := p.global_position
	var g := BuildEnv.height_at(base.x, base.z)
	AmbientEnv.override = {"hour": 12.0, "rain": 0.0, "wind": 1.0, "zone": "meadow", "ground": g, "water": g - 5.0}
	AL.clear()

	# ---------- кузнечики и мошкара из-под ног ----------
	for i in 30:
		AL.on_step(base + Vector3(i * 0.75, 0, 0), 3.0, Vector3(3.0, 0, 0))
	var hop0: int = AL.active_count(&"grasshopper")
	var mid0: int = AL.active_count(&"midges")
	check(hop0 >= 6, "кузнечики выпрыгивают от шагов: %d" % hop0)
	check(mid0 >= 20, "мошкара поднимается от шагов: %d" % mid0)
	var max_h := 0.0
	var max_m := 0.0
	var t := 0.0
	while t < 1.2:
		AL.tick(0.05, base)
		t += 0.05
		for it in AL.items(&"grasshopper"):
			max_h = maxf(max_h, (it.p as Vector3).y - g)
		for it in AL.items(&"midges"):
			max_m = maxf(max_m, (it.p as Vector3).y - g)
	check(max_h > 0.12, "кузнечик подпрыгивает: %.2f м" % max_h)
	check(max_m > 0.3, "мошкара поднимается столбиком: %.2f м" % max_m)
	_sim(4.0, base)
	check(AL.active_count(&"grasshopper") == 0, "кузнечики спрятались в траве")
	check(AL.active_count(&"midges") == 0, "мошкара рассеялась")
	# ночью, в дождь и не в своей зоне — нет
	AmbientEnv.override.hour = 1.0
	for i in 20:
		AL.on_step(base, 2.0, Vector3.ZERO)
	check(AL.active_count(&"grasshopper") == 0, "ночью кузнечиков нет")
	AmbientEnv.override.hour = 12.0
	AmbientEnv.override.rain = 0.9
	for i in 20:
		AL.on_step(base, 2.0, Vector3.ZERO)
	check(AL.active_count(&"midges") == 0, "в ливень мошкары нет")
	AmbientEnv.override.rain = 0.0
	AmbientEnv.override.zone = "beach"
	for i in 20:
		AL.on_step(base, 2.0, Vector3.ZERO)
	check(AL.active_count(&"grasshopper") == 0, "на пляже кузнечиков нет (зоны из данных)")

	# ---------- бабочки ----------
	AmbientEnv.override.zone = "forest_edge"
	var bcfg: Dictionary = AL.swarm_cfg(&"butterfly")
	bcfg.land_chance = 1.0
	(bcfg.land_on_still_actor as Dictionary).chance = 1.0
	(bcfg.land_on_still_actor as Dictionary).after_s = 3.0
	_sim(1.0, base)
	var nb: int = AL.active_count(&"butterfly")
	check(nb >= 4, "бабочки летают вокруг: %d" % nb)
	var rested := false
	t = 0.0
	while t < 40.0 and not rested:
		AL.tick(0.05, base)
		t += 0.05
		for it in AL.items(&"butterfly"):
			if float(it.rest) > 0.5 and it.get("on_actor") == null:
				rested = true
	check(rested, "бабочка села на растение (за %.1f с)" % t)
	# игрок стоит — бабочка садится на него
	p.velocity = Vector3.ZERO
	for it in AL.items(&"butterfly"):
		it.p = p.global_position + Vector3(1.5, 1.2, 0)
	var on_p := false
	t = 0.0
	while t < 60.0 and not on_p:
		AL.tick(0.05, p.global_position)
		t += 0.05
		for it in AL.items(&"butterfly"):
			if it.get("on_actor") == p:
				on_p = true
	check(on_p, "бабочка села на неподвижного игрока (за %.1f с)" % t)
	# игрок пошёл — улетает
	p.velocity = Vector3(1.5, 0, 0)
	_sim(0.6, p.global_position)
	var still_on := 0
	for it in AL.items(&"butterfly"):
		if it.get("on_actor") == p:
			still_on += 1
	check(still_on == 0, "игрок двинулся — бабочка улетела")
	p.velocity = Vector3.ZERO
	# выстрел рядом — сидящие взлетают
	for it in AL.items(&"butterfly"):
		it.rest = 1.0
		it.rest_t = 30.0
	AL.scare(base, 40.0)
	AL.tick(0.05, base)
	var resting := 0
	for it in AL.items(&"butterfly"):
		if float(it.rest) > 0.5:
			resting += 1
	check(resting == 0, "выстрел — все бабочки взлетели")
	# ночью улетают
	AmbientEnv.override.hour = 22.0
	_sim(4.0, base)
	check(AL.active_count(&"butterfly") == 0, "ночью бабочек нет")

	# ---------- светлячки ----------
	AmbientEnv.override.zone = "jungle"
	_sim(2.0, base)
	var nf: int = AL.active_count(&"firefly")
	check(nf >= 20, "ночью в джунглях светлячки: %d" % nf)
	var max_glow := 0.0
	var min_glow := 1.0
	t = 0.0
	while t < 4.0:
		AL.tick(0.05, base)
		t += 0.05
		for it in AL.items(&"firefly"):
			max_glow = maxf(max_glow, float(it.glow))
			min_glow = minf(min_glow, float(it.glow))
	check(max_glow > 0.7 and min_glow < 0.1, "мигают: %.2f..%.2f" % [min_glow, max_glow])
	# игрок проходит сквозь стайку — разлетаются
	var near := []
	var cpos := p.global_position + Vector3(0, 0.9, 0)
	for it in AL.items(&"firefly"):
		it.p = cpos + Vector3(randf_range(-1.2, 1.2), randf_range(-0.4, 0.6), randf_range(-1.2, 1.2))
		it.home = it.p
		near.append(it)
	var d0 := 0.0
	for it in near:
		d0 += (it.p as Vector3).distance_to(cpos)
	p.velocity = Vector3(1.6, 0, 0)
	_sim(1.0, base)
	p.velocity = Vector3.ZERO
	var d1 := 0.0
	for it in near:
		d1 += (it.p as Vector3).distance_to(cpos)
	check(d1 > d0 * 1.6, "разлетелись от проходящего: ср. %.2f → %.2f м" % [d0 / near.size(), d1 / near.size()])
	AmbientEnv.override.hour = 12.0
	_sim(4.0, base)
	check(AL.active_count(&"firefly") == 0, "днём светлячков нет")

	# ---------- мухи над раненым/грязным ----------
	check(AL.active_count(&"flies") == 0, "здоровый чистый игрок — мух нет")
	p.health = p.max_health * 0.4
	_sim(1.5, p.global_position)
	var nfl: int = AL.active_count(&"flies")
	check(nfl >= 3, "раненый игрок — мухи кружат: %d" % nfl)
	var head := p.global_position + Vector3.UP * 1.6
	var far := 0.0
	for it in AL.items(&"flies"):
		far = maxf(far, (it.p as Vector3).distance_to(head))
	check(far < 1.6, "мухи держатся у головы: до %.2f м" % far)
	p.health = p.max_health
	AL._actors.clear()
	_sim(2.0, p.global_position)
	check(AL.active_count(&"flies") == 0, "вылечился — мухи улетели")
	p.set_meta(&"dirt", 0.8)
	_sim(1.0, p.global_position)
	check(AL.active_count(&"flies") >= 3, "грязный — тоже мухи")
	p.remove_meta(&"dirt")
	_sim(2.0, p.global_position)

	# ---------- пружина опоры ----------
	var bird := Perch.new()
	bird.add_to_group(&"animals")
	scene.add_child(bird)
	bird.global_position = base + Vector3(3, 3.5, 0)
	var k0: int = AL.stats.perch_kicks
	_sim(0.1, base)
	bird.state = &"perch"
	_sim(0.05, base)
	check(AL.stats.perch_kicks == k0 + 1, "посадка на ветку — пружина")
	var gv: Vector4 = AL.shader_values.get(&"perch_spring_a", Vector4.ZERO)
	var gv2: Vector4 = AL.shader_values.get(&"perch_spring_b", Vector4.ZERO)
	check(gv.w > 0.0 or gv2.w > 0.0, "шейдерам передана точка и радиус пружины")
	var ys: Array = []
	for i in 20:
		AL.tick(0.03, base)
		ys.append(AL.spring_offset(0).y + AL.spring_offset(1).y)
	var mn: float = ys.min()
	var mx: float = ys.max()
	check(mn < -0.01, "ветка прогибается вниз: %.3f м" % mn)
	check(mx > 0.0, "и отпружинивает вверх: %.3f м" % mx)
	_sim(4.0, base)
	check(absf(AL.spring_offset(0).y) + absf(AL.spring_offset(1).y) < 0.001, "качание затухло")
	bird.state = &"fly"
	_sim(0.05, base)
	check(AL.stats.perch_kicks == k0 + 2, "взлёт — тоже пружина")
	# на земле (камень) — без пружины
	bird.global_position = Vector3(base.x, g + 0.2, base.z)
	_sim(0.1, base)
	bird.state = &"perch"
	_sim(0.05, base)
	check(AL.stats.perch_kicks == k0 + 2, "сел на землю — пружины нет")
	bird.queue_free()
	AmbientEnv.override = {}
	AL.clear()
	AL.enabled = true
	# плотность по пресету графики (density_by_preset)
	var tbl: Array = AL.data.get("density_by_preset", [])
	check(tbl.size() == 4, "плотность по пресетам задана в данных")
	var q0: int = Settings.graphics_quality
	for q in 4:
		Settings.graphics_quality = q
		AL._apply_preset_density()
		check(is_equal_approx(AL.density, float(tbl[q])), "пресет %d → плотность %.2f" % [q, AL.density])
	Settings.graphics_quality = q0
	AL._apply_preset_density()
	# крылья бабочки: у тела UV.x = -1, у крыльев 0..1 (шейдер различает по UV, а не по X вершины)
	var bm: Mesh = AL._mesh_for("butterfly")
	var arr: Array = bm.surface_get_arrays(0)
	var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var body := 0
	var wing := 0
	for uv in uvs:
		if uv.x < -0.5:
			body += 1
		elif uv.x >= 0.0 and uv.x <= 1.0:
			wing += 1
	check(body > 0 and wing == 12, "меш бабочки: тело %d вершин, крылья %d" % [body, wing])
