extends TestCase
## v5.3 (агент P): ядро конструктора — поле взаимодействия InteractionField.
## Штампы гаснут по времени (нажим быстро, примятость долго), виды — из данных, CPU-выборка,
## автоматические источники (группа characters), глобальные параметры для шейдеров.

func _init() -> void:
	scene_path = "res://tests/empty_stage.tscn"

class Walker extends Node3D:
	var velocity := Vector3.ZERO

func run() -> void:
	var f: Node = InteractionField
	check(f != null, "автозагрузка InteractionField есть")
	f.call(&"clear")
	var kinds: Array = f.call(&"kinds")
	for k in [&"step", &"body", &"drag", &"splash", &"blast", &"fire"]:
		check(k in kinds, "вид «%s» из таблицы" % k)
	f.call(&"stamp", Vector3(2, 0, 3), -1.0, &"step", 1.0, Vector3(3, 0, 0))
	var v: Vector4 = f.call(&"sample", Vector3(2, 0, 3))
	check(v.x > 0.9, "свежий шаг — нажим ~1 (%.2f)" % v.x)
	check(v.y > 0.4, "примятость есть (%.2f)" % v.y)
	check((f.call(&"sample", Vector3(5, 0, 3)) as Vector4).x == 0.0, "вне радиуса — 0")
	# состарить: нажим гаснет за ~1.6 с, примятость держится
	for s: Array in f.get(&"stamps"):
		s[7] = 3.0
	v = f.call(&"sample", Vector3(2, 0, 3))
	check(v.x < 0.01, "через 3 с нажима нет (%.3f)" % v.x)
	check(v.y > 0.3, "через 3 с тропа ещё видна (%.2f)" % v.y)
	for s: Array in f.get(&"stamps"):
		s[7] = 40.0
	check((f.call(&"sample", Vector3(2, 0, 3)) as Vector4).y < 0.01, "через 40 с примятость прошла")
	f.call(&"clear")
	# вода и жар
	f.call(&"stamp", Vector3(0, 0, 0), -1.0, &"splash")
	f.call(&"stamp", Vector3(10, 0, 0), -1.0, &"fire")
	check((f.call(&"sample", Vector3(0, 0, 0)) as Vector4).z > 0.9, "всплеск — вода")
	check((f.call(&"sample", Vector3(10, 0, 0)) as Vector4).w > 0.9, "огонь — жар")
	# линия волока
	f.call(&"clear")
	f.call(&"stamp_line", Vector3(0, 0, 0), Vector3(6, 0, 0), 0.4, &"drag")
	check((f.get(&"stamps") as Array).size() >= 6, "волок — цепочка штампов")
	check((f.call(&"sample", Vector3(3, 0, 0)) as Vector4).y > 0.5, "середина волока примята")
	# автоматический источник: узел группы characters, идущий по земле
	f.call(&"clear")
	var cam := Camera3D.new()
	scene.add_child(cam)
	cam.global_position = Vector3(0, 10, 0)
	cam.current = true
	var walker := Walker.new()
	walker.add_to_group(&"characters")
	scene.add_child(walker)
	for i in 30:
		walker.global_position = Vector3(i * 0.3, 0, 0)
		walker.velocity = Vector3(4, 0, 0)
		await get_tree().process_frame
		await get_tree().process_frame
	var n: int = (f.get(&"stamps") as Array).size()
	check(n >= 6, "идущий персонаж оставляет след из штампов (%d)" % n)
	var best := 0.0                 # под нагрузкой кадры длинные: берём максимум по пройденному пути
	for k in 12:
		best = maxf(best, (f.call(&"sample", Vector3(3.0 + k * 0.5, 0, 0)) as Vector4).y)
	check(best > 0.2, "по пройденному месту — примятость (%.2f)" % best)
	check(bool(f.get(&"_rect_on")), "окно поля включено для шейдеров")
	var o: Vector2 = f.get(&"origin")
	check(o.x <= 0.0 and o.x > -40.0, "окно вокруг камеры (%s)" % o)
	walker.queue_free()
	cam.queue_free()
	f.call(&"clear")
