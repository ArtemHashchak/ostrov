## test-timeout: 2400
extends TestCase
## test-class: render
## Проба агента Q (v5.3): водный набор WaterKit на настоящем архипелаге — блинчики, всплески
## по классам, мокрые пятна капель на песке, выдох и пузыри со дна, мальки/водомерки, отражения
## на глади лагуны, капли с листьев, пузырьки от шагов. Кадры — отдельные файлы
## /mnt/user-data/outputs/v53_Q_<имя>.png.

func _init() -> void:
	OS.set_environment("OSTROVA_GEN", "5")
	scene_path = "res://scenes/world/world_view.tscn"
	timeout_sec = 2350.0

class Dummy extends CharacterBody3D:
	var under := false
	func is_underwater() -> bool:
		return under

var cam: Camera3D
var w: World
var kit: Node

func run() -> void:
	await wait(2.0)
	w = get_tree().get_first_node_in_group(&"world") as World
	kit = get_node_or_null(^"/root/WaterKit")
	if w == null or not w.is_ready or kit == null:
		check(false, "мир и WaterKit готовы")
		return
	w.set_weather(&"clear", true)
	if w.has_method(&"set_time_paused"):
		w.set_time_paused(true)
	w.set_time_of_day(10.5)
	cam = Camera3D.new()
	cam.far = 3000.0
	cam.fov = 60.0
	w.add_child(cam)
	cam.current = true
	for pl in get_tree().get_nodes_in_group(&"player"):
		(pl as Node).process_mode = Node.PROCESS_MODE_DISABLED
		(pl as Node3D).global_position = Vector3(0, -500, 0)
	# пляж у лагуны: впереди гладкая мелкая вода 0,4–1,6 м
	var spot := _find_lagoon()
	check(spot.size() == 2, "нашли пляж у лагуны")
	if spot.size() != 2:
		return
	var beach: Vector2 = spot[0]
	var dd: Vector2 = spot[1]
	var side := Vector2(-dd.y, dd.x)
	var by := w.height_at(beach.x, beach.y)
	print("[probe] пляж ", beach, " h=", by, " тип=", kit.call(&"type_at", Vector3(beach.x + dd.x * 8, 0, beach.y + dd.y * 8)))
	RenderingServer.global_shader_parameter_set(&"water_ssr_steps", 28.0)

	# 1) блинчики: камень полого над лагуной
	var eye := Vector3(beach.x - dd.x * 1.0 + side.x * 3.0, by + 1.6, beach.y - dd.y * 1.0 + side.y * 3.0)
	var look := Vector3(beach.x + dd.x * 12.0, w.water_level(), beach.y + dd.y * 12.0)
	await _place(eye, look)
	var thrower := Node3D.new()
	w.add_child(thrower)
	thrower.global_position = Vector3(beach.x, by + 1.2, beach.y)
	var o := Vector3(beach.x + dd.x * 0.5, w.water_level() + 0.6, beach.y + dd.y * 0.5)
	var dir := Vector3(dd.x, -0.07, dd.y).normalized()
	var st: Dictionary = kit.get(&"stats")
	var s0 := int(st.skips)
	Combat.throw_item(thrower, &"stone", o, dir, 1.0)
	await wait(0.9)
	await _shot("skim_rings")
	await wait(0.8)
	await _shot("skim_rings_late")
	check(int(st.skips) - s0 >= 2, "камень прыгал блинчиками (%d)" % (int(st.skips) - s0))

	# 2) всплески по классам: камешек, кокос, тело (слева направо)
	var base := Vector3(beach.x + dd.x * 7.0, w.water_level(), beach.y + dd.y * 7.0)
	await _place(base - Vector3(dd.x, 0, dd.y) * 7.0 + Vector3(0, 1.4, 0), base)
	kit.call(&"splash", base - Vector3(side.x, 0, side.y) * 2.2, 0.08, 4.0)
	kit.call(&"splash", base, 0.3, 5.0)
	kit.call(&"splash", base + Vector3(side.x, 0, side.y) * 2.4, 1.8, 6.0)
	await wait(0.18)
	await _shot("splash_classes")

	# 3) мокрые пятна: персонаж вышел из воды и прошёл по песку
	var dm := _dummy(Color(0.85, 0.45, 0.2))
	var p0 := Vector3(beach.x + dd.x * 0.5, 0, beach.y + dd.y * 0.5)
	dm.set_meta(&"wetness", 1.0)
	for i in 50:
		var q := p0 - Vector3(dd.x, 0, dd.y) * (i * 0.08)
		q.y = w.height_at(q.x, q.z) + 0.02
		dm.global_position = q
		await wait_frames(1)
	var foot := dm.global_position
	dm.global_position = foot - Vector3(dd.x, 0, dd.y) * 1.6
	dm.global_position.y = w.height_at(dm.global_position.x, dm.global_position.z)
	await _place(foot + Vector3(side.x * 1.6, 1.3, side.y * 1.6), foot + Vector3(dd.x, 0, dd.y) * 1.2, false)
	await wait(0.4)
	check(int((kit.get(&"spot_pool") as WaterFxPool).count) > 10, "на песке пятна капель")
	await _shot("drip_spots_sand")
	dm.set_meta(&"wetness", 0.0)

	# 4) под водой: выдох и струйки со дна (точка поглубже — голова под водой)
	var uw := Vector3(beach.x + dd.x * 14.0, 0, beach.y + dd.y * 14.0)
	for s2 in range(6, 40):
		var q := Vector3(beach.x + dd.x * s2 * 2.0, 0, beach.y + dd.y * s2 * 2.0)
		if w.water_level() - w.height_at(q.x, q.z) > 2.3:
			uw = q
			break
	var ufl := w.height_at(uw.x, uw.z)
	dm.global_position = Vector3(uw.x, ufl, uw.z)
	dm.under = true
	var ce := Vector3(uw.x + side.x * 1.3, ufl + 1.5, uw.z + side.y * 1.3)
	await _place(ce, Vector3(uw.x, ufl + 2.0, uw.z), false)
	# снимок сразу после настоящего выдоха (пузыри у головы и над ней)
	var ex0 := int((kit.get(&"stats") as Dictionary).exhale)
	for k in 80:
		await wait(0.1)
		if int((kit.get(&"stats") as Dictionary).exhale) > ex0:
			break
	await wait(0.45)
	await _shot("underwater_bubbles")
	dm.under = false

	# 5) мальки и водомерки у поверхности, потом испуг
	var cr: WaterCritters = kit.get(&"critters")
	var crp := Vector3.INF
	cam.global_position = Vector3(beach.x + dd.x * 6.0, w.water_level() + 1.2, beach.y + dd.y * 6.0)
	await wait(1.5)
	for i in cr.count:
		if cr.kind_of(i) == &"fry":
			crp = cr.position_of(i)
			break
	check(crp != Vector3.INF, "мальки у камеры")
	if crp != Vector3.INF:
		dm.global_position = Vector3(0, -400, 0)
		await _place(crp + Vector3(dd.x * -1.2, 1.3, dd.y * -1.2), crp, false)
		await wait(0.3)
		await _shot("critters_calm")
		RenderingServer.global_shader_parameter_set(&"water_ssr_steps", 0.0)
		await wait_frames(3)
		await _shot("critters_calm_nossr")
		RenderingServer.global_shader_parameter_set(&"water_ssr_steps", 28.0)
		kit.call(&"scare", crp, 0.8)
		kit.call(&"splash", crp, 0.12, 3.0)
		await wait(0.35)
		await _shot("critters_scatter")

	# 6) отражение на глади: персонаж и столб на сухом берегу, взгляд с воды низко над гладью
	var rp := Vector3(beach.x - dd.x * 0.6, 0, beach.y - dd.y * 0.6)
	rp.y = w.height_at(rp.x, rp.z)
	dm.global_position = rp
	var pole := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.3, 3.0, 0.3)
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.9, 0.15, 0.1)
	bm.material = pm
	pole.mesh = bm
	w.add_child(pole)
	pole.global_position = rp + Vector3(side.x, 0, side.y) * 1.5 + Vector3(0, 1.5, 0)
	# разрез высот дна по линии взгляда (замечание: «стена» дна со швами у края лагуны)
	var prof := []
	for i in 30:
		var q := Vector2(beach.x, beach.y) + dd * (i * 0.5)
		prof.append("%.1f:%.2f" % [i * 0.5, w.height_at(q.x, q.y)])
	print("[probe] профиль дна от пляжа: ", " ".join(prof))
	# камера ~1,6 м над гладью, низкий скользящий взгляд на берег через воду
	var rc := Vector3(beach.x + dd.x * 12.0, 0, beach.y + dd.y * 12.0)
	rc.y = w.wave_height(rc.x, rc.z) + 1.6
	print("[probe] камера отражения y=%.2f, вода %.2f, дно %.2f" % [rc.y, w.wave_height(rc.x, rc.z), w.height_at(rc.x, rc.z)])
	await _place(rc, rp + Vector3(0, 0.9, 0))
	await _shot("reflect_lagoon_on")
	RenderingServer.global_shader_parameter_set(&"water_ssr_steps", 0.0)
	await wait_frames(3)
	await _shot("reflect_lagoon_off")
	RenderingServer.global_shader_parameter_set(&"water_ssr_steps", 28.0)
	pole.queue_free()

	# 7) шаги по мелководью → пузырьки из песка (вид из-под воды сбоку)
	var sp := Vector3(beach.x + dd.x * 4.0, 0, beach.y + dd.y * 4.0)
	for i in 10:
		var q := sp + Vector3(side.x, 0, side.y) * (i * 0.7 - 3.5)
		q.y = w.height_at(q.x, q.z)
		dm.global_position = q
		await wait_frames(4)
	# камера под водой сбоку от последнего шага, затем ещё два шага прямо перед ней
	var sb := sp + Vector3(side.x, 0, side.y) * 2.8
	var ce2 := sb + Vector3(dd.x, 0, dd.y) * 0.9
	ce2.y = w.water_level() - 0.25
	await _place(ce2, Vector3(sb.x, w.height_at(sb.x, sb.z) + 0.1, sb.z), false)
	for k in 2:
		var q2 := sb + Vector3(side.x, 0, side.y) * (k * 0.7 - 0.35)
		q2.y = w.height_at(q2.x, q2.z)
		dm.global_position = q2
		await wait_frames(4)
	dm.global_position = Vector3(0, -400, 0)
	await wait(0.25)
	await _shot("step_bubbles")

	# 8) капли с мокрых листьев (сырость 1 — после дождя): у кромки леса
	# ищем заросли (густота растительности) вглубь от пляжа
	var lp := Vector3(beach.x - dd.x * 8.0, 0, beach.y - dd.y * 8.0)
	for s3 in range(4, 60):
		var q3 := Vector3(beach.x - dd.x * s3 * 2.0, 0, beach.y - dd.y * s3 * 2.0)
		if float(w.vegetation_drag(q3.x, q3.z)) > 0.35:
			lp = q3
			break
	lp.y = w.height_at(lp.x, lp.z)
	print("[probe] заросли для капель: ", lp, " густота=", w.vegetation_drag(lp.x, lp.z))
	await _place(lp + Vector3(side.x * 1.4, 1.3, side.y * 1.4), lp + Vector3(0, 1.0, 0), false)
	for i in 3:
		kit.call(&"leaf_touch", lp + Vector3(0, 1.4, 0), 0.6, 1.0)
		await wait(0.1)
	await wait(0.12)
	await _shot("leaf_drops")
	dm.queue_free()

func _dummy(col: Color) -> Dummy:
	var d := Dummy.new()
	var mi := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.28
	cm.height = 1.75
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	cm.material = m
	mi.mesh = cm
	mi.position = Vector3(0, 0.88, 0)
	d.add_child(mi)
	d.add_to_group(&"characters")
	w.add_child(d)
	return d

func _find_lagoon() -> Array:
	# сначала — лагуна/мангры (гладь), потом любая мелкая вода у пляжа
	for strict in [true, false]:
		var a := w.arch as ArchipelagoV5
		for I in a.islands:
			var c0: Vector2 = I.center
			var r0 := float(I.radius)
			for kk in 48:
				var dd := Vector2.from_angle(kk * TAU / 48.0 + 0.2)
				var beach := Vector2.INF
				for s in 90:
					var q := c0 + dd * (r0 * 0.4 + s * 3.0)
					var hq := w.height_at(q.x, q.y)
					if hq > 0.1 and hq < 1.2:
						beach = q
					if hq < -2.5:
						break
				if beach == Vector2.INF:
					continue
				var ok := true
				for s2 in range(3, 9):
					var q3 := beach + dd * (s2 * 2.5)
					var hh := w.height_at(q3.x, q3.y)
					var zt: StringName = kit.call(&"type_at", Vector3(q3.x, 0, q3.y))
					if hh > -0.2 or hh < -2.6 or zt == &"" or (strict and zt != &"lagoon" and zt != &"mangrove"):
						ok = false
						break
				if ok:
					print("[probe] берег strict=", strict, " зона=", w.zone_at(beach.x, beach.y))
					return [beach, dd]
	return []

func _place(pos: Vector3, look: Vector3, long := true) -> void:
	cam.global_position = pos
	cam.look_at(look, Vector3.UP)
	w.terrain.focus_override = [pos] as Array[Vector3]
	await wait(3.0 if long else 0.6)
	await wait_frames(2)

func _shot(nm: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img and not img.is_empty():
		img.save_png("/mnt/user-data/outputs/v53_Q_%s.png" % nm)
		print("[shot] v53_Q_%s.png" % nm)
