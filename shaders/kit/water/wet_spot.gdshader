shader_type spatial;
// Мокрое пятно от капли на земле/камне/досках (WaterKit, v5.3): плоский квад по нормали поверхности,
// умножение кадра (blend_mul) — поверхность под каплей темнеет, как настоящий мокрый песок/камень.
// Неровный край (лепестки по INSTANCE_CUSTOM.x), иногда мелкие брызги-спутники. COLOR.a — сила
// (высыхание: край сохнет первым — пятно сжимается и светлеет).
render_mode blend_mul, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform float darkness = 0.38;  // мокрый песок/камень темнее сухого на ~30 %

varying float v_seed;

void vertex() {
	v_seed = INSTANCE_CUSTOM.x;
}

float h1(float n) { return fract(sin(n * 91.345) * 43758.5453); }

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float seed = v_seed * 17.0;
	float a = atan(q.y, q.x);
	float lobes = 0.05 * sin(a * 5.0 + seed) + 0.03 * sin(a * 9.0 + seed * 2.3);
	float s = COLOR.a;
	// высыхает от края: радиус пятна уменьшается с силой
	float rad = mix(0.35, 0.78, s) * (1.0 + lobes);
	float r = length(q);
	float m = 1.0 - smoothstep(rad * 0.45, rad, r);
	// спутники — 2 мелкие капли рядом
	for (int i = 0; i < 2; i++) {
		float fi = float(i);
		vec2 c = vec2(h1(seed + fi * 3.1) - 0.5, h1(seed + fi * 7.7) - 0.5) * 1.5;
		float rs = (0.08 + 0.08 * h1(seed + fi * 5.3)) * s;
		m = max(m, (1.0 - smoothstep(rs * 0.4, rs, length(q - c))) * 0.7);
	}
	// мокрый край чуть темнее середины (вода стягивается к краю)
	float ring = smoothstep(rad * 0.45, rad * 0.85, r) * m;
	float k = clamp(m * (0.75 + 0.25 * ring) * mix(0.55, 1.0, s), 0.0, 1.0);
	ALBEDO = mix(vec3(1.0), COLOR.rgb * (1.0 - darkness), k);
	ALPHA = 1.0;
}
