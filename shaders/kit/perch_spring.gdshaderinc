// Набор (docs/CORE_KIT.md): пружина опоры. Когда на ветку/лист/вайю садится или с неё взлетает
// существо, эта часть кроны прогибается и коротко качается (затухающая пружина). Две одновременные
// «пружины» на всю сцену, их считает CPU (AmbientLife/PerchSpring) и пишет сюда:
//   perch_spring_a/b      — xyz: точка посадки (мир), w: радиус, в котором качается крона (0 — нет)
//   perch_spring_da/db    — xyz: смещение в точке посадки прямо сейчас (мир), w: не используется
// Любой шейдер растительности: wp — мировая позиция вершины, base — основание растения,
// flex 0..1 — гибкость вершины. Возвращает мировое смещение (затухает к краю радиуса и к стволу).
global uniform vec4 perch_spring_a;
global uniform vec4 perch_spring_b;
global uniform vec4 perch_spring_da;
global uniform vec4 perch_spring_db;

vec3 _perch_one(vec3 wp, vec3 base, vec4 s, vec4 d) {
	if (s.w <= 0.0) return vec3(0.0);
	float r = length(wp - s.xyz);
	float fall = 1.0 - smoothstep(s.w * 0.15, s.w, r);
	// у ствола/основания не качается: доля высоты над основанием относительно точки посадки
	float hb = max(wp.y - base.y, 0.0);
	float hs = max(s.y - base.y, 0.3);
	float up = clamp(hb / hs, 0.0, 1.3);
	return d.xyz * fall * up;
}

vec3 perch_spring(vec3 wp, vec3 base) {
	return _perch_one(wp, base, perch_spring_a, perch_spring_da)
		+ _perch_one(wp, base, perch_spring_b, perch_spring_db);
}
