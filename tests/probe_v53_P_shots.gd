## test-timeout: 2400
extends TestCase
## test-class: render
## Снимки v5.3 (агент P): грунт как ТИПЫ поверхностей (13–21). Каждый кадр «до/после» — отдельный файл
## /mnt/user-data/outputs/v53_P_<имя>_{before,after}.png. P_ONLY — фильтр по имени.

func _init() -> void:
	OS.set_environment("OSTROVA_GEN", "5")
	scene_path = "res://scenes/world/world_view.tscn"
	timeout_sec = 2350.0

var cam: Camera3D
var w: World
var st: Node
var gf: Node
var a: ArchipelagoV5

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
	w.set_time_of_day(10.5)
	st = get_tree().root.get_node(^"SandTracks")
	gf = get_tree().root.get_node(^"GroundFx")
	cam = Camera3D.new()
	cam.far = 4000.0
	cam.fov = 55.0
	cam.near = 0.03
	w.add_child(cam)
	cam.current = true
	for pl in get_tree().get_nodes_in_group(&"player"):
		(pl as Node).process_mode = Node.PROCESS_MODE_DISABLED
		(pl as Node3D).global_position = Vector3(0, -500, 0)
	for b in get_tree().get_nodes_in_group(&"characters"):
		if not (b as Node).is_in_group(&"player"):
			(b as Node).process_mode = Node.PROCESS_MODE_DISABLED
			(b as Node3D).global_position = Vector3(0, -600, 0)
	a = w.arch as ArchipelagoV5
	var only := OS.get_environment("P_ONLY")

	# 13) грязь: глубокие следы, вода сочится в них, брызги, грязные ноги
	if only == "" or only.contains("mud"):
		var p := _find(ZoneMap.Z_MANGROVE, 0.97, 0.3)
		if p != Vector3.INF:
			print("[probe] грязь ", p, " ", Surfaces.ground_at(p.x, p.z, w))
			await _frame(p, Vector3(1, 0, 0.3), 2.4, 1.3)
			await _save("mud_prints_before")
			_walk(p - Vector3(1.6, 0, 0.5), Vector2(1, 0.3), 7)
			for i in 60:
				st.call(&"_decay", 1.0)
			st.set(&"_dirty", true)
			var legs := _legs(p + Vector3(0.9, 0, -0.35))
			legs.set_meta(&"dirt", 0.8)
			(gf.get(&"_dirty_nodes") as Dictionary)[legs.get_instance_id()] = legs
			await wait(0.4)
			gf.call(&"_on_step", p + Vector3(0.6, 0, 0.2), Vector2(1, 0.3), 2.5, null)
			await wait(0.12)
			print("[probe] отпечатков: ", (st.get(&"prints") as Array).size(), " вода: ", (st.get(&"prints") as Array).map(func(q): return snappedf(float(q[11]), 0.01)))
			var ov := 0
			for m in legs.find_children("*", "MeshInstance3D", true, false):
				if (m as MeshInstance3D).material_overlay:
					ov += 1
			print("[probe] ноги: оверлеев ", ov, " dirt ", legs.get_meta(&"dirt", 0.0))
			await _save("mud_prints_after")
			legs.queue_free()
		else:
			print("[probe] нет мангровой грязи")
	# 14) мокрый песок светлеет вокруг стопы (поле взаимодействия: нажим)
	if only == "" or only.contains("wet"):
		var p := _find_shore()
		if p != Vector3.INF:
			st.call(&"clear")
			await _frame(p, Vector3(0, 0, 1))
			await _save("wet_sand_before")
			for i in 2:
				InteractionField.stamp(p + Vector3(-0.12 + i * 0.26, 0, 0.1 + i * 0.36), 0.16, &"step", 1.0)
			_walk(p + Vector3(-0.1, 0, 0.0), Vector2(0, 1), 2)
			await wait(0.2)
			print("[probe] поле у стопы ", InteractionField.sample(p + Vector3(-0.12, 0, 0.1)))
			var ia := (InteractionField.get(&"_vp_a") as SubViewport).get_texture().get_image()
			var mx := 0.0
			for yy in range(0, ia.get_height(), 2):
				for xx in range(0, ia.get_width(), 2):
					mx = maxf(mx, ia.get_pixel(xx, yy).r)
			print("[probe] текстура поля: max R ", mx)
			var sm := (st.get(&"_vp") as SubViewport).get_texture().get_image()
			var mb := 0.0
			var mr := 0.0
			for yy in range(0, sm.get_height(), 4):
				for xx in range(0, sm.get_width(), 4):
					var c := sm.get_pixel(xx, yy)
					mb = maxf(mb, c.b)
					mr = maxf(mr, c.r)
			print("[probe] карта следов: max R ", mr, " max B ", mb, " surf ", (st.get(&"prints") as Array).map(func(q): return q[9]))
			await _save("wet_sand_after")
	# 15) сухой песок: свежие следы с острыми краями → через 3 мин края осыпались, следы мягче
	if only == "" or only.contains("crumble"):
		var p := _find(ZoneMap.Z_BEACH, 0.97, 1.0)
		if p != Vector3.INF:
			st.call(&"clear")
			await _frame(p, Vector3(1, 0, 0))
			_walk(p - Vector3(1.4, 0, 0.1), Vector2(1, 0), 5)
			await wait(0.3)
			await _save("dry_sand_crumble_before")
			for pr: Array in st.get(&"prints"):
				pr[10] = 200.0
			st.set(&"_dirty", true)
			await wait(0.3)
			await _save("dry_sand_crumble_after")
	# 16) склон дюны: из-под шага стекает струйка песка
	if only == "" or only.contains("dune"):
		var p := _find_slope([ZoneMap.Z_DUNES, ZoneMap.Z_BEACH, ZoneMap.Z_PALM_BELT], 0.2, 0.5, true, 0.6)
		if p != Vector3.INF:
			st.call(&"clear")
			var n := w.normal_at(p.x, p.z)
			var down := Vector3(n.x, 0, n.z).normalized()
			await _frame(p, Vector3(-down.z, 0, down.x), 1.3)
			await _save("dune_trickle_before")
			for i in 3:
				gf.call(&"_on_step", p + Vector3(-down.z, 0, down.x) * (i * 0.3 - 0.3), Vector2(-down.z, down.x), 1.5, null)
			await wait(0.35)
			await _save("dune_trickle_after")
	# 17) каменистый склон: из-под ног катятся камешки
	if only == "" or only.contains("pebble"):
		var p := _find_slope([ZoneMap.Z_VOLCANIC, ZoneMap.Z_ROCKS], 0.15, 0.5, false, 6.0)
		if p != Vector3.INF:
			var n := w.normal_at(p.x, p.z)
			var down := Vector3(n.x, 0, n.z).normalized()
			await _frame(p + down * 0.8, Vector3(-down.z, 0, down.x), 1.5)
			await _save("pebbles_before")
			for i in 4:
				gf.call(&"_on_step", p + Vector3(-down.z, 0, down.x) * (i * 0.35 - 0.5), Vector2(-down.z, down.x), 2.0, null)
			await wait(0.7)
			await _save("pebbles_after")
			var rl: Array = gf.get(&"_rollers")
			if rl.size() > 0:
				var q: Vector3 = rl[0][0]
				cam.global_position = q + Vector3(0.35, 0.25, 0.35)
				cam.look_at(q, Vector3.UP)
				await wait(0.05)
				await _save("pebbles_closeup")
				print("[probe] камешек цвет ", rl[0][4], " r ", rl[0][3])
		else:
			print("[probe] нет вулканического склона")
	# 18) пыль при беге по сухой земле
	if only == "" or only.contains("dust"):
		var p := _find(ZoneMap.Z_DRY_HOLLOW, 0.95, 1.0)
		if p == Vector3.INF:
			p = _find(ZoneMap.Z_VOLCANIC, 0.95, 1.0)
		if p != Vector3.INF:
			await _frame(p, Vector3(1, 0, 0), 1.4, 3.0)
			await _save("dust_run_before")
			for i in 3:
				gf.call(&"_on_step", p + Vector3(-0.9 + i * 1.3, 0, 0), Vector2(1, 0), 5.5, null)
				await wait(0.12)
			await wait(0.15)
			await _save("dust_run_after")
	# 19) борозда от волока в дождь наполняется водой
	if only == "" or only.contains("furrow"):
		var p := _find(ZoneMap.Z_LOWLAND_FOREST, 0.97, 1.0)
		if p == Vector3.INF:
			p = _find(ZoneMap.Z_MEADOW, 0.97, 1.0)
		if p != Vector3.INF:
			st.call(&"clear")
			await _frame(p, Vector3(1, 0, 0.2))
			st.call(&"drag_mark", p - Vector3(1.5, 0, 0.3), p + Vector3(1.5, 0, 0.3), 0.35, 1.0)
			await wait(0.3)
			await _save("furrow_rain_before")
			w.set_weather(&"rain", true)
			await wait(0.5)
			for i in 40:
				st.call(&"_decay", 1.0)
			st.set(&"_dirty", true)
			await wait(0.4)
			await _save("furrow_rain_after")
			w.set_weather(&"clear", true)
			await wait(0.3)
	# 20) мох содран с камня там, где наступили (свой валун «во мху» на открытом месте — тип moss_rock)
	if only == "" or only.contains("moss"):
		var p := _find(ZoneMap.Z_MEADOW, 0.96, 1.5)
		if p == Vector3.INF:
			p = _find(ZoneMap.Z_LOWLAND_FOREST, 0.96, 1.5)
		var r: Node3D = null
		if p != Vector3.INF and UserRocks.available():
			var sp := UserRocks.DIR + "boulder_split.glb"
			r = (load(sp) as PackedScene).instantiate() as Node3D
			w.add_child(r)
			r.global_position = p
			UserRocks.dress(r, sp)
			var ab0 := _aabb(r)
			r.scale = Vector3.ONE * (1.2 / maxf(ab0.size.x, 0.1))
			print("[probe] камень ", r.get_meta(&"surface", ""), " ", _aabb(r))
		if r:
			st.call(&"clear")
			var ab := _aabb(r)
			var top := Vector3(ab.get_center().x, ab.end.y, ab.get_center().z)
			cam.global_position = top + Vector3(0, 0.9, 1.1)
			cam.look_at(top - Vector3(0, 0.1, 0), Vector3.UP)
			w.terrain.focus_override = [cam.global_position] as Array[Vector3]
			await wait(1.2)
			await _save("moss_scrape_before")
			for i in 3:
				var q := Vector2(top.x - 0.22 + i * 0.2, top.z - 0.12 + i * 0.1)
				st.call(&"_add", q, Vector2(1, 0.4), i % 2, 0.7, 0.3, 0, 0.0, &"moss_rock")
			st.set(&"_dirty", true)
			await wait(0.4)
			await _save("moss_scrape_after")
			r.queue_free()
		else:
			print("[probe] мохового камня нет")
	# 21) норки крабов с шариками песка
	if only == "" or only.contains("burrow"):
		var p := _find(ZoneMap.Z_BEACH, 0.97, 1.6)
		if p != Vector3.INF:
			st.call(&"clear")
			var dec: Dictionary = gf.get(&"_decor")
			await _frame(p, Vector3(1, 0, 0), 1.2, 1.4)
			(dec[&"crab_burrow"].holes as Node3D).visible = false
			(dec[&"crab_burrow"].balls as Node3D).visible = false
			await wait(0.2)
			await _save("crab_burrows_before")
			(dec[&"crab_burrow"].holes as Node3D).visible = true
			(dec[&"crab_burrow"].balls as Node3D).visible = true
			var near: Array = gf.call(&"burrows_near", p, 6.0)
			print("[probe] норок рядом: ", near.size())
			if near.size() > 0:
				var b: Vector3 = near[0]
				cam.global_position = b + Vector3(-0.9, 0.7, 0.0)
				cam.look_at(b + Vector3(0.1, 0, 0), Vector3.UP)
				await wait(0.6)
				await _save("crab_burrows_closeup")
			await _frame(p, Vector3(1, 0, 0), 1.2, 1.4)
			await wait(0.2)
			await _save("crab_burrows_after")
	check(true, "снимки сделаны")

# ---------------------------------------------------------------- помощники

func _frame(p: Vector3, fwd: Vector3, h := 1.5, back := 2.2) -> void:
	var f := fwd.normalized()
	var e := p - f * back + Vector3(0, h, 0)
	e.y = maxf(e.y, w.height_at(e.x, e.z) + 0.6)
	cam.global_position = e
	cam.look_at(p + f * 0.4, Vector3.UP)
	w.terrain.focus_override = [e] as Array[Vector3]
	await wait(1.4)

func _walk(start: Vector3, dir: Vector2, n: int) -> void:
	var g: Dictionary = (st.get(&"GAITS") as Dictionary)[&"human"]
	var wd := {"side": 0, "last": Vector2(start.x, start.z), "phase": 0.0}
	var d := dir.normalized()
	for i in n:
		var q := Vector2(start.x, start.z) + d * (0.72 * i)
		st.call(&"_step", g, wd, q, d * 0.72, 1.0)
		wd.side = 1 - int(wd.side)
	st.set(&"_dirty", true)

func _legs(p: Vector3) -> Node3D:
	# Заглушка «ноги» (два цилиндра) — грязь ложится оверлеем на ЛЮБУЮ модель персонажа одинаково.
	var root := Node3D.new()
	w.add_child(root)
	var y := w.height_at(p.x, p.z)
	root.global_position = Vector3(p.x, y, p.z)
	for s in [-0.11, 0.11]:
		var mi := MeshInstance3D.new()
		var c := CapsuleMesh.new()
		c.radius = 0.07
		c.height = 0.95
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.72, 0.55, 0.42)
		c.material = m
		mi.mesh = c
		root.add_child(mi)
		mi.position = Vector3(0, 0.47, s)
	return root

func _find(z: int, min_ny: float, min_h: float) -> Vector3:
	var wl := w.water_level()
	for I in a.islands:
		var c: Vector2 = I.center
		var r: float = I.radius
		for k in 96:
			var dirv := Vector2.from_angle(k * TAU / 96.0)
			for s in 50:
				var q := c + dirv * r * (1.25 - s * 0.025)
				if w.zones.zone_at(q.x, q.y) != z:
					continue
				var y := w.height_at(q.x, q.y)
				if w.normal_at(q.x, q.y).y < min_ny or y < wl + min_h * 0.3 or (min_h >= 1.0 and y < wl + min_h):
					continue
				return Vector3(q.x, y, q.y)
	return Vector3.INF

func _find_shore() -> Vector3:
	var wl := w.water_level()
	for I in a.islands:
		var c: Vector2 = I.center
		var r: float = I.radius
		for k in 96:
			var dirv := Vector2.from_angle(k * TAU / 96.0)
			for s in 80:
				var q := c + dirv * r * (1.3 - s * 0.012)
				var y := w.height_at(q.x, q.y)
				if y > wl + 0.15 and y < wl + 0.45 and w.zones.zone_at(q.x, q.y) == ZoneMap.Z_BEACH \
						and w.normal_at(q.x, q.y).y > 0.97 and Surfaces.ground_at(q.x, q.y, w) == &"wet_sand":
					return Vector3(q.x, y, q.y)
	return Vector3.INF

func _find_slope(zs: Array, min_hz: float, max_hz: float, need_sand := false, min_h := 0.7) -> Vector3:
	var wl := w.water_level()
	var best := Vector3.INF
	for I in a.islands:
		var c: Vector2 = I.center
		var r: float = I.radius
		for k in 128:
			var dirv := Vector2.from_angle(k * TAU / 128.0)
			for s in 60:
				var q := c + dirv * r * (1.2 - s * 0.02)
				if not zs.has(w.zones.zone_at(q.x, q.y)):
					continue
				var n := w.normal_at(q.x, q.y)
				var hz := Vector2(n.x, n.z).length()
				var y := w.height_at(q.x, q.y)
				if hz >= min_hz and hz <= max_hz and y > wl + min_h:
					var sid := Surfaces.ground_at(q.x, q.y, w)
					if need_sand and sid == &"sand":
						return Vector3(q.x, y, q.y)
					if not need_sand and sid == &"gravel" and (best == Vector3.INF or y > best.y):
						best = Vector3(q.x, y, q.y)
	return best

func _find_moss_rock() -> Node3D:
	var best: Node3D = null
	for n in get_tree().root.find_children("*", "Node3D", true, false):
		if n.has_meta(&"surface") and str(n.get_meta(&"surface")) == "moss_rock" and float(n.get_meta(&"moss", 0.0)) >= 0.5:
			var ab := _aabb(n)
			if ab.size.y > 0.5 and ab.size.x > 1.0 and ab.size.y < 2.5 and ab.position.y > w.water_level() + 1.0:
				return n
			if best == null:
				best = n
	return best

func _aabb(n: Node3D) -> AABB:
	var out := AABB(n.global_position, Vector3.ZERO)
	for m in n.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		out = out.merge(mi.global_transform * mi.get_aabb())
	return out

func _save(nm: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img and not img.is_empty():
		var out := "/mnt/user-data/outputs/v53_P_%s.png" % nm
		img.save_png(out)
		print("[test] shot ", out)
