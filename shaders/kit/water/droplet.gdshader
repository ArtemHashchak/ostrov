shader_type spatial;
// Капля воды/брызги (WaterKit, v5.3). Экземпляр MultiMesh = квад-билборд, вытянутый по скорости
// (INSTANCE_CUSTOM.xyz — скорость, м/с, в мире; .w — сила вытяжки). Прозрачная капля с ярким бликом
// и тёмным краем — читается и на светлом небе, и на тёмной воде. COLOR — цвет воды, .a — видимость.
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

void vertex() {
	float sc = length(MODEL_MATRIX[0].xyz);
	float dist = length((VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz);
	sc = max(sc, dist * 0.0022);   // не меньше ~2 пикселей
	vec3 vv = (VIEW_MATRIX * vec4(INSTANCE_CUSTOM.xyz, 0.0)).xyz;
	float sp = length(vv.xy);
	vec2 ax = sp > 0.05 ? vv.xy / sp : vec2(0.0, 1.0);
	vec2 px = vec2(ax.y, -ax.x);
	float stretch = 1.0 + min(sp * INSTANCE_CUSTOM.w, 4.0);
	vec4 c = VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0);
	c.xy += (VERTEX.x * px + VERTEX.y * ax * stretch) * sc;
	POSITION = PROJECTION_MATRIX * c;
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float r = length(q);
	if (r > 1.0) {
		discard;
	}
	float edge = smoothstep(0.55, 1.0, r);
	float hl = 1.0 - smoothstep(0.0, 0.45, length(q - vec2(-0.25, -0.35)));
	vec3 c = COLOR.rgb;
	ALBEDO = mix(c * 0.9, c * 0.35, edge) + vec3(hl * 0.9);
	ALPHA = clamp(0.45 + edge * 0.35 + hl * 0.4, 0.0, 1.0) * (1.0 - smoothstep(0.85, 1.0, r)) * COLOR.a;
}
