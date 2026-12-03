## test-timeout: 600
extends TestCase
## test-class: render
## Крупный план мелкой живности AmbientLife на пустой сцене (без мира): бабочки (полёт/сидит),
## кузнечик, мошка, муха, светлячок — проверка, что меши и шейдер выглядят как насекомые, а не кубики.
## Кадры: /mnt/user-data/outputs/v53_R_stage_<имя>.png. STAGE_OUT — другой каталог.

func _init() -> void:
	scene_path = "res://tests/empty_stage.tscn"
	timeout_sec = 580.0

var vp: SubViewport
var cam: Camera3D
var stage: Node3D

func run() -> void:
	await wait_frames(5)
	var AL := get_tree().root.get_node_or_null(^"AmbientLife")
	check(AL != null, "автозагрузка AmbientLife")
	if AL == null:
		return
	vp = SubViewport.new()
	vp.size = Vector2i(1280, 720)
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	(scene as Node).add_child(vp)
	stage = Node3D.new()
	vp.add_child(stage)
	cam = Camera3D.new()
	cam.fov = 35.0
	cam.near = 0.005
	cam.far = 50.0
	stage.add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_energy = 1.2
	stage.add_child(sun)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.68, 0.45)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.8, 0.85, 0.9)
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	stage.add_child(we)
	# земля-подложка
	var g := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(4, 4)
	g.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.45, 0.38, 0.25)
	g.material_override = gm
	g.position = Vector3(0, -0.06, 0)
	stage.add_child(g)

	# бабочки: 3 в полёте (разная фаза) и 2 сидят
	var bcfg: Dictionary = AL.swarm_cfg(&"butterfly")
	var bm: MultiMeshInstance3D = AL._make_mmi(bcfg)
	stage.add_child(bm)
	var poses := [
		[Vector3(-0.09, 0.03, 0.0), 0.3, 0.0, 0.0],
		[Vector3(0.0, 0.05, -0.05), -0.6, 1.7, 0.0],
		[Vector3(0.09, 0.02, 0.02), 1.4, 3.1, 0.0],
		[Vector3(-0.05, -0.04, 0.06), 0.9, 0.5, 1.0],
		[Vector3(0.06, -0.045, 0.07), -1.2, 2.2, 1.0],
	]
	var cs: Array = bcfg.get("colors", ["#ffffff"])
	var sc := float(bcfg.get("size", 0.07))
	bm.multimesh.visible_instance_count = poses.size()
	for i in poses.size():
		var p: Array = poses[i]
		bm.multimesh.set_instance_transform(i, Transform3D(Basis(Vector3.UP, p[1]).scaled(Vector3.ONE * sc), p[0]))
		bm.multimesh.set_instance_color(i, Color(String(cs[i % cs.size()])))
		bm.multimesh.set_instance_custom_data(i, Color(p[2], 0.6, 0.0, p[3]))
	cam.position = Vector3(0.0, 0.16, 0.34)
	cam.look_at(Vector3(0, 0.0, 0.01), Vector3.UP)
	await wait_frames(4)
	await _save("butterflies")
	bm.queue_free()

	# кузнечик, мошка, муха, светлячок
	var row := [[&"grasshopper", Vector3(-0.12, 0.0, 0.0), 0.0], [&"midges", Vector3(-0.03, 0.03, 0.0), 0.0],
		[&"flies", Vector3(0.04, 0.03, 0.0), 0.0], [&"firefly", Vector3(0.12, 0.03, 0.0), 1.0]]
	for r: Array in row:
		var cfg: Dictionary = AL.swarm_cfg(r[0])
		check(not cfg.is_empty(), "тип %s есть в данных" % r[0])
		if cfg.is_empty():
			continue
		var m: MultiMeshInstance3D = AL._make_mmi(cfg)
		stage.add_child(m)
		var s2 := float(cfg.get("size", 0.02)) * (1.0 if r[0] == &"grasshopper" else 1.0)
		m.multimesh.visible_instance_count = 1
		m.multimesh.set_instance_transform(0, Transform3D(Basis(Vector3.UP, 0.8).scaled(Vector3.ONE * s2), r[1]))
		var c := Color(String((cfg.get("colors", ["#333333"]) as Array)[0]))
		m.multimesh.set_instance_color(0, c)
		m.multimesh.set_instance_custom_data(0, Color(0.0, 6.0, float(r[2]), 0.0))
	cam.position = Vector3(0.0, 0.07, 0.3)
	cam.look_at(Vector3(0, 0.01, 0.0), Vector3.UP)
	await wait_frames(4)
	await _save("small")

func _save(nm: String) -> void:
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	var dir := OS.get_environment("STAGE_OUT")
	if dir == "":
		dir = "/mnt/user-data/outputs"
	if img and not img.is_empty():
		var out := "%s/v53_R_stage_%s.png" % [dir, nm]
		img.save_png(out)
		print("[test] shot ", out)
	check(img != null and not img.is_empty(), "кадр %s" % nm)
