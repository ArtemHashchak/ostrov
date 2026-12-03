shader_type spatial;
// Мелкие обитатели у поверхности воды (WaterKit, v5.3). Экземпляр MultiMesh — плоский квад (PlaneMesh),
// длинная ось — локальная +Z (направление движения). INSTANCE_CUSTOM.x — вид: 0 мальки, 1 морская
// водомерка/водомерка (на плёнке воды: тело + 4 ямки-лунки от лапок, светлые ободки мениска),
// .y — фаза (взмах хвоста), .z — скорость 0..1 (тянется сильнее). COLOR — окраска.
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled, specular_schlick_ggx;

varying vec3 v_c;

void vertex() {
	v_c = INSTANCE_CUSTOM.xyz;
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;          // x поперёк, y вдоль (вперёд — к -y)
	int kind = int(v_c.x + 0.5);
	float a = 0.0;
	vec3 col = COLOR.rgb;
	if (kind == 0) {
		// малёк: веретено, хвост машет, полупрозрачный, серебристый бок
		float sw = sin(TIME * 18.0 + v_c.y) * 0.18 * smoothstep(-0.2, 1.0, q.y) * (0.4 + v_c.z);
		vec2 p = vec2(q.x - sw, q.y);
		float w = 0.26 * (1.0 - p.y * p.y) * (1.0 - 0.45 * smoothstep(-0.2, 0.9, p.y));
		float body = (1.0 - smoothstep(w * 0.75, w, abs(p.x))) * step(abs(p.y), 0.98);
		float eye = 1.0 - smoothstep(0.03, 0.06, length(p - vec2(0.0, -0.72)));
		a = body * 0.85;
		col = mix(col, vec3(0.85, 0.9, 0.92), 0.35 * (1.0 - smoothstep(0.0, w, abs(p.x)))) * (1.0 - eye * 0.8);
	} else {
		// водомерка: узкое тёмное тело + 4 лапки-лунки (мениск) на плёнке
		float body = (1.0 - smoothstep(0.07, 0.1, abs(q.x))) * (1.0 - smoothstep(0.45, 0.55, abs(q.y)));
		float dim = 0.0;
		float rimv = 0.0;
		for (int i = 0; i < 4; i++) {
			vec2 c = vec2((i % 2 == 0) ? -0.78 : 0.78, (i < 2) ? -0.55 : 0.6);
			float d = length(q - c);
			dim = max(dim, 1.0 - smoothstep(0.08, 0.13, d));
			rimv = max(rimv, smoothstep(0.08, 0.13, d) * (1.0 - smoothstep(0.13, 0.19, d)));
		}
		// лапки — тонкие линии от тела к лункам
		float leg = 0.0;
		for (int i = 0; i < 4; i++) {
			vec2 c = vec2((i % 2 == 0) ? -0.78 : 0.78, (i < 2) ? -0.55 : 0.6);
			vec2 b = vec2(0.0, c.y * 0.3);
			vec2 pa = q - b;
			vec2 ba = c - b;
			float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
			leg = max(leg, 1.0 - smoothstep(0.015, 0.035, length(pa - ba * h)));
		}
		a = max(max(body, leg * 0.8), max(dim * 0.35, rimv * 0.8));
		col = mix(col, vec3(0.9, 0.95, 1.0), rimv);
	}
	if (a < 0.02) {
		discard;
	}
	ALBEDO = col;
	ROUGHNESS = 0.35;
	ALPHA = a * COLOR.a;
}
