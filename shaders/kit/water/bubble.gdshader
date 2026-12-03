shader_type spatial;
// Пузырь воздуха в воде (WaterKit, v5.3). Экземпляр MultiMesh = квад-билборд, масштаб = диаметр.
// Под водой пузырь — «серебряное зеркало»: светлый обод полного отражения, прозрачная середина,
// блик сверху. COLOR.a — видимость (рождение/исчезновение), INSTANCE_CUSTOM.x — сплюснутость
// (крупные пузыри — «шапочки»), .y — фаза колыхания формы.
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

// 0..1: камера над водой — пузыри видны сквозь гладь слабее (их рисуют после воды)
uniform float seen_through_surface = 0.0;

varying float v_flat;
varying float v_phase;

void vertex() {
	float sc = length(MODEL_MATRIX[0].xyz);
	// не меньше ~2 пикселей на экране: сантиметровые пузыри в нескольких метрах иначе исчезают
	float dist = length((VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz);
	sc = max(sc, dist * 0.0024);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * sc, INV_VIEW_MATRIX[1] * sc,
			INV_VIEW_MATRIX[2] * sc, MODEL_MATRIX[3]);
	v_flat = INSTANCE_CUSTOM.x;
	v_phase = INSTANCE_CUSTOM.y;
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	// крупные пузыри приплюснуты и колышутся (форма «шапочки»)
	float wob = 1.0 + 0.08 * v_flat * sin(atan(q.y, q.x) * 3.0 + TIME * 9.0 + v_phase);
	q.y *= 1.0 + v_flat * 0.45;
	float r = length(q) / wob;
	if (r > 1.0) {
		discard;
	}
	float rim = smoothstep(0.55, 0.96, r) * (1.0 - smoothstep(0.96, 1.0, r));
	float hl = 1.0 - smoothstep(0.0, 0.32, length(q - vec2(-0.32, -0.36)));
	float hl2 = (1.0 - smoothstep(0.0, 0.18, length(q - vec2(0.3, 0.42)))) * 0.35;
	vec3 c = COLOR.rgb;
	ALBEDO = mix(c * 0.55, c, rim) + vec3(hl + hl2);
	ALPHA = clamp(rim * 0.85 + hl * 0.9 + hl2 + 0.06, 0.0, 1.0) * COLOR.a * (1.0 - 0.65 * seen_through_surface);
}
