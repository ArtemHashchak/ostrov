// Набор (docs/CORE_KIT.md, AmbientLife): мелкая живность одним MultiMesh на тип.
// INSTANCE_CUSTOM: x — фаза, y — частота взмахов (Гц), z — свечение 0..1 (светлячки, мигание считает CPU),
//                  w — режим крыльев: 0 — полёт (полный взмах), 1 — сидит (медленно складывает/раскрывает).
// COLOR — окраска особи. mode: 0 — точка-билборд (мошка, муха, светлячок), 1 — кузнечик (объём),
// 2 — бабочка (два крыла на шарнире вдоль тела, X — размах, Z — вдоль тела).
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, specular_disabled;

uniform int mode = 0;
uniform float alpha_soft = 1.0;   // точки: мягкий край
uniform float glow_energy = 6.0;  // светлячки: яркость свечения
// бабочки: текстура крыла из каталога сеттинга (левое крыло, тело у правого края, голова сверху; альфа — контур).
uniform bool use_wing_tex = false;
uniform sampler2D wing_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float wing_tint = 0.0;    // 0 — цвет текстуры; 1 — яркие поля крыла перекрашены в COLOR особи

varying vec4 v_custom;
varying vec2 v_uv;
varying float v_wing;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
	v_uv = UV;
	v_wing = 0.0;
	if (mode == 0) {
		// билборд: квадрат в плоскости XY поворачиваем к камере, размер — масштаб инстанса
		float sc = length(MODEL_MATRIX[0].xyz);
		vec3 right = INV_VIEW_MATRIX[0].xyz;
		vec3 up = INV_VIEW_MATRIX[1].xyz;
		vec3 wc = MODEL_MATRIX[3].xyz;
		vec3 wp = wc + (right * VERTEX.x + up * VERTEX.y) * sc;
		// крылышки мухи/мошки: лёгкое дрожание
		wp += up * sin(TIME * INSTANCE_CUSTOM.y * 0.05 + INSTANCE_CUSTOM.x) * sc * 0.08;
		VERTEX = (inverse(MODEL_MATRIX) * vec4(wp, 1.0)).xyz;
	} else if (mode == 2) {
		// крыло: вершины с |x| > 0 вращаются вокруг оси Z (тело)
		float side = sign(VERTEX.x);
		float ax = abs(VERTEX.x);
		float hz = INSTANCE_CUSTOM.y;
		float ph = INSTANCE_CUSTOM.x;
		float fly = 1.0 - INSTANCE_CUSTOM.w;
		// полёт: широкий взмах; сидит: крылья сложены вверх и медленно приоткрываются
		float a_fly = 0.15 + 0.95 * (0.5 + 0.5 * sin(TIME * hz * 6.2832 + ph));
		float a_rest = 1.25 - 0.45 * (0.5 + 0.5 * sin(TIME * 0.7 + ph));
		float a = mix(a_rest, a_fly, fly);
		// крыло или тело — по UV.x (у тела UV.x = -1, у крыла 0..1): постоянно в пределах треугольника,
		// поэтому корень крыла (x = 0) не «перетекает» в окраску тела
		v_wing = UV.x > -0.5 ? 1.0 : 0.0;
		if (v_wing > 0.5) {
			float c = cos(a), s = sin(a);
			// корень крыла в меше сдвинут на 0,5 мм в свою сторону — знак стороны есть у каждой вершины
			VERTEX = vec3(side * ax * c, VERTEX.y + ax * s, VERTEX.z);
			// нормаль поворачивается вместе с крылом
			NORMAL = normalize(vec3(-side * s, c, 0.0));
		}
	}
}

void fragment() {
	vec3 col = COLOR.rgb;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	if (mode == 0) {
		vec2 d = v_uv * 2.0 - 1.0;
		float r = length(d);
		float a = 1.0 - smoothstep(0.55 * alpha_soft, 1.0, r);
		if (a < 0.35) discard;
		ALBEDO = col;
		ROUGHNESS = 0.9;
		float g = v_custom.z;
		if (g > 0.001) {
			EMISSION = col * g * glow_energy;
			ALBEDO = mix(col * 0.25, col, g);
		}
	} else if (mode == 1) {
		ALBEDO = col * (0.75 + 0.35 * v_uv.y);
		ROUGHNESS = 0.6;
	} else {
		// бабочка: узор крыла из UV (u — от тела к краю, v — вдоль тела), тёмная кайма и пятна
		if (v_wing > 0.5 && use_wing_tex) {
			vec4 t = texture(wing_tex, vec2(1.0 - v_uv.x, v_uv.y));
			if (t.a < 0.5) discard;
			float mx = max(t.r, max(t.g, t.b));
			float sat = mx > 0.001 ? (mx - min(t.r, min(t.g, t.b))) / mx : 0.0;
			vec3 c = mix(t.rgb, col * (0.35 + 1.1 * mx), clamp(wing_tint * sat * 1.4, 0.0, 1.0));
			ALBEDO = c;
		} else if (v_wing > 0.5) {
			vec2 uv = v_uv;
			float edge = smoothstep(0.78, 0.92, uv.x) + smoothstep(0.86, 0.98, abs(uv.y * 2.0 - 1.0));
			float spot = 1.0 - smoothstep(0.05, 0.09, length(uv - vec2(0.72, 0.32)));
			spot += 1.0 - smoothstep(0.04, 0.07, length(uv - vec2(0.62, 0.7)));
			float vein = smoothstep(0.96, 1.0, abs(sin(uv.x * 18.0 + uv.y * 3.0)));
			vec3 c = col;
			c = mix(c, vec3(0.05), clamp(edge, 0.0, 1.0) * 0.85);
			c = mix(c, vec3(0.97, 0.95, 0.9), clamp(spot, 0.0, 1.0) * clamp(edge, 0.0, 1.0));
			c *= 1.0 - vein * 0.25;
			// контур крыла: скруглённый край
			float shape = length(vec2(uv.x * 1.05, (uv.y - 0.5) * 1.6));
			if (shape > 1.0) discard;
			ALBEDO = c;
		} else {
			ALBEDO = vec3(0.08, 0.07, 0.06);
		}
		ROUGHNESS = 0.7;
	}
}
