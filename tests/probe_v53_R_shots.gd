## test-timeout: 2400
extends TestCase
## test-class: render
## Снимки v5.3 (агент R): «Живность рядом» — кузнечики и мошкара из-под ног, бабочки на растениях
## и на руке стоящего игрока, светлячки ночью в джунглях, мухи над раненым, ветка под птицей.
## Каждый кадр — отдельный файл /mnt/user-data/outputs/v53_R_<имя>.png. R_ONLY — фильтр.

class FakePlayer extends Node3D:
	var health := 100.0
	var max_health := 100.0

func _init() -> void:
	OS.set_environment("OSTROVA_GEN", "5")
	scene_path = "res://scenes/world/world_view.tscn"
	timeout_sec = 2350.0

var cam: Camera3D
var w: World
var AL: Node

func run() -> void:
	await wait(2.0)
	w = get_tree().get_first_node_in_group(&"world") as World
	if w == null or not w.is_ready:
		check(false, "мир готов")
		return
	var fl := Flora.new()
	w.get_parent().add_child(fl)
	if not fl.populated:
		await fl.flora_ready
	w.set_weather(&"clear", true)
	if w.has_method(&"set_time_paused"):
		w.set_time_paused(true)
	AL = get_tree().root.get_node(^"AmbientLife")
	cam = Camera3D.new()
	cam.far = 4000.0
	cam.fov = 60.0
	cam.near = 0.03
	w.add_child(cam)
	cam.current = true
	for pl in get_tree().get_nodes_in_group(&"player"):
		(pl as Node).process_mode = Node.PROCESS_MODE_DISABLED
		(pl as Node3D).global_position = Vector3(0, -500, 0)
	var only := OS.get_environment("R_ONLY")
	var a := w.arch as ArchipelagoV5
	var st: Dictionary = a.islands[0]
	for I in a.islands:
		if a.class_of(I) == &"start":
			st = I
			break
	var sc: Vector2 = st.center
	var meadow := _find_open(sc, float(st.radius))
	var my := w.height_at(meadow.x, meadow.y)
	var mp := Vector3(meadow.x, my, meadow.y)
	print("[probe] meadow ", mp, " zone ", w.zone_at(mp.x, mp.z))

	# 1) кузнечики из-под ног: камера низко, смотрит на траву, по которой «идёт» невидимый шаг
	if only == "" or only.contains("hop"):
		w.set_time_of_day(11.0)
		AmbientEnv.override = {"zone": "meadow"}
		AL.clear()
		var e := mp + Vector3(-0.75, 0.42, 0.25)
		cam.global_position = e
		cam.fov = 50.0
		cam.look_at(mp + Vector3(0.35, 0.02, 0.0), Vector3.UP)
		w.terrain.focus_override = [e] as Array[Vector3]
		await wait(1.5)
		for i in 6:
			AL.on_step(mp + Vector3(0.12 * i, 0, 0.05 * i), 2.6, Vector3(2.6, 0, 0))
		await wait(0.28)
		await _save("grasshoppers_jump")
		AL.clear()
		cam.look_at(mp + Vector3(0.3, 0.35, 0.0), Vector3.UP)
		for i in 5:
			AL.on_step(mp + Vector3(0.12 * i, 0, 0), 2.0, Vector3(2.0, 0, 0))
		await wait(0.9)
		await _save("midges_rise")
		cam.fov = 60.0
		AmbientEnv.override = {}
	# 2) бабочки: перелетают и сидят на растениях (опушка/луг днём)
	if only == "" or only.contains("butter"):
		w.set_time_of_day(10.5)
		AmbientEnv.override = {"zone": "forest_edge"}
		AL.clear()
		var cfg: Dictionary = AL.swarm_cfg(&"butterfly")
		cfg.spawn_radius = [1.5, 6.0]
		cfg.count = [10, 14]
		var e2 := mp + Vector3(-2.5, 1.2, 0.5)
		cam.global_position = e2
		cam.look_at(mp + Vector3(1.0, 0.8, 0.0), Vector3.UP)
		w.terrain.focus_override = [e2] as Array[Vector3]
		await wait(4.0)
		await _save("butterflies")
		# одна крупным планом: ставим рядом с камерой, сидит
		var its: Array = AL.items(&"butterfly")
		if its.size() > 0:
			var it: Dictionary = its[0]
			it.p = e2 + (cam.global_basis * Vector3(0.05, -0.12, -0.55))
			it.rest = 1.0
			it.rest_t = 30.0
			it.yaw = cam.global_rotation.y + 1.2
			if its.size() > 1:
				var it2: Dictionary = its[1]
				it2.p = e2 + (cam.global_basis * Vector3(-0.25, 0.05, -0.8))
				it2.rest = 0.0
				it2.target = it2.p + Vector3(0, 0.5, 0)
			await wait(0.25)
			await _save("butterfly_close")
		cfg.spawn_radius = [6.0, 24.0]
		cfg.count = [4, 10]
		AmbientEnv.override = {}
	# 3) бабочка села на плечо стоящего персонажа (модель пользователя, вид со стороны)
	if only == "" or only.contains("onplayer"):
		w.set_time_of_day(10.5)
		AmbientEnv.override = {"zone": "forest_edge"}
		AL.clear()
		var fp := _person(mp + Vector3(0, 0.02, 0), 0.0)
		var bcfg: Dictionary = AL.swarm_cfg(&"butterfly")
		(bcfg.land_on_still_actor as Dictionary).chance = 1.0
		(bcfg.land_on_still_actor as Dictionary).after_s = 1.0
		bcfg.spawn_radius = [1.5, 4.0]
		var sh := fp.global_position + Vector3.UP * 1.42 + fp.global_basis.x * 0.24
		var eye := sh + fp.global_basis.x * 0.75 - fp.global_basis.z * 0.55 + Vector3.UP * 0.12
		cam.global_position = eye
		cam.fov = 45.0
		cam.look_at(sh + Vector3(0, -0.05, 0), Vector3.UP)
		w.terrain.focus_override = [eye] as Array[Vector3]
		var landed := false
		var t := 0.0
		while t < 40.0 and not landed:
			await wait(0.25)
			t += 0.25
			for it in AL.items(&"butterfly"):
				if it.get("on_actor") == fp:
					landed = true
		check(landed, "бабочка села на персонажа для снимка (%.1f с)" % t)
		await wait(1.2)
		await _save("butterfly_on_shoulder")
		cam.fov = 60.0
		(bcfg.land_on_still_actor as Dictionary).chance = 0.5
		(bcfg.land_on_still_actor as Dictionary).after_s = 7.0
		bcfg.spawn_radius = [6.0, 24.0]
		fp.queue_free()
		AmbientEnv.override = {}
	# 4) светлячки ночью в джунглях
	if only == "" or only.contains("fire"):
		var jp := _find_zone(sc, float(st.radius), ZoneMap.Z_JUNGLE, 0.35)
		var jy := w.height_at(jp.x, jp.y)
		w.set_time_of_day(22.5)
		AmbientEnv.override = {"zone": "jungle", "hour": 22.5}
		AL.clear()
		var e4 := Vector3(jp.x, jy + 1.4, jp.y)
		cam.global_position = e4
		cam.global_rotation = Vector3(-0.08, 0.6, 0)
		w.terrain.focus_override = [e4] as Array[Vector3]
		await wait(9.0)
		check(AL.active_count(&"firefly") > 0, "светлячки вокруг: %d" % AL.active_count(&"firefly"))
		var inview := 0
		var mg := 0.0
		for it in AL.items(&"firefly"):
			if cam.is_position_in_frustum(it.p):
				inview += 1
				mg = maxf(mg, float(it.glow))
		print("[probe] fireflies in view ", inview, " max glow ", mg)
		await _save("fireflies_night")
		# крупнее: несколько огоньков перед камерой (2–6 м), все горят (blink_sharp 0 — без пауз)
		var fcfg: Dictionary = AL.swarm_cfg(&"firefly")
		fcfg.blink_sharp = 0.0
		var k := 0
		for it in AL.items(&"firefly"):
			if k >= 14:
				break
			var off := Vector3(randf_range(-2.2, 2.2), randf_range(-0.6, 0.9), -randf_range(2.0, 6.0))
			it.p = e4 + cam.global_basis * off
			it.home = it.p
			k += 1
		await wait(1.0)
		await _save("fireflies_close")
		fcfg.blink_sharp = 3.0
		AmbientEnv.override = {}
	# 5) мухи вьются над раненым и грязным персонажем (модель пользователя)
	if only == "" or only.contains("flies"):
		w.set_time_of_day(13.0)
		AL.clear()
		var hurt := _person(mp + Vector3(0.6, 0.02, 0.2), 2.4)
		hurt.health = 35.0
		hurt.set_meta(&"dirt", 0.8)
		hurt.set_meta(&"blood", 0.6)
		var head := hurt.global_position + Vector3.UP * 1.55
		var e5 := head + Vector3(-0.9, 0.05, 0.9)
		cam.global_position = e5
		cam.fov = 40.0
		cam.look_at(head, Vector3.UP)
		w.terrain.focus_override = [e5] as Array[Vector3]
		await wait(3.0)
		check(AL.active_count(&"flies") > 0, "мухи вьются над раненым: %d" % AL.active_count(&"flies"))
		await _save("flies_over_wounded")
		cam.fov = 60.0
		hurt.queue_free()
	# 6) прогиб ветки проверяется численно в tests/test_v53_ambient.gd (на снимке смещение в сантиметры не читается)
	AmbientEnv.override = {}

## Стоящий персонаж: модель пользователя (BotModel) на узле в группе characters — для посадки бабочек и мух.
func _person(pos: Vector3, yaw: float) -> FakePlayer:
	var fp := FakePlayer.new()
	fp.add_to_group(&"characters")
	w.add_child(fp)
	fp.global_position = pos
	fp.rotation.y = yaw
	var bm := BotModel.new().setup(0, 3)
	fp.add_child(bm)
	return fp

func _find_open(c: Vector2, r: float) -> Vector2:
	for zz in [ZoneMap.Z_MEADOW, ZoneMap.Z_PALM_BELT, ZoneMap.Z_LOWLAND_FOREST]:
		var q := _find_zone(c, r, zz, 0.0)
		if w.zones.zone_at(q.x, q.y) == zz and w.normal_at(q.x, q.y).y > 0.93:
			return q
	return c

func _find_zone(c: Vector2, r: float, z: int, min_jungle: float) -> Vector2:
	for k in 128:
		var p := c + Vector2.from_angle(k * TAU / 128.0) * r
		for s in 40:
			var q := c + (p - c) * (1.0 - s * 0.024)
			if w.zones.zone_at(q.x, q.y) == z and w.normal_at(q.x, q.y).y > 0.9 \
					and (min_jungle <= 0.0 or w.jungle_density(q.x, q.y) >= min_jungle):
				return q
	return c

func _save(nm: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img and not img.is_empty():
		var out := "/mnt/user-data/outputs/v53_R_%s.png" % nm
		img.save_png(out)
		print("[test] shot ", out)
