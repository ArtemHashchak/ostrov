// Поле взаимодействия (ядро «конструктора», v5.3). Подключение: #include "res://shaders/kit/interaction_field.gdshaderinc"
// Глобальные параметры объявлены в project.godot [shader_globals]; пишет автозагрузка InteractionField.
//   kit_field(xz)      → vec3: x нажим сейчас (0..1), y примятость (держится десятки секунд), z вода/брызги
//   kit_field_v(xz)    → vec2: скорость (м/с, x/z) того, кто давил, взвешенная нажимом
//   kit_field_heat(xz) → float: жар (огонь, взрыв)
//   kit_field_grad(xz) → vec2: градиент нажима (куда «отталкивать»: −grad — от центра давящего)
// Вне окна (~64 м вокруг камеры) всё = 0; у края окна поле плавно гаснет.
global uniform sampler2D kit_field_map : filter_linear, repeat_disable;
global uniform sampler2D kit_field_vel : filter_linear, repeat_disable;
global uniform vec4 kit_field_rect;

vec2 kit_field_uv(vec2 xz) {
	return (xz - kit_field_rect.xy) / max(kit_field_rect.z, 1e-3);
}

float kit_field_edge(vec2 uv) {
	vec2 e = min(uv, 1.0 - uv);
	return kit_field_rect.w * smoothstep(0.0, 0.06, min(e.x, e.y));
}

vec3 kit_field(vec2 xz) {
	vec2 uv = kit_field_uv(xz);
	float k = kit_field_edge(uv);
	if (k <= 0.0) { return vec3(0.0); }
	return clamp(texture(kit_field_map, uv).rgb, 0.0, 1.0) * k;
}

vec2 kit_field_v(vec2 xz) {
	vec2 uv = kit_field_uv(xz);
	float k = kit_field_edge(uv);
	if (k <= 0.0) { return vec2(0.0); }
	return (texture(kit_field_vel, uv).rg - 0.5) * 8.0 * k;
}

float kit_field_heat(vec2 xz) {
	vec2 uv = kit_field_uv(xz);
	float k = kit_field_edge(uv);
	if (k <= 0.0) { return 0.0; }
	return clamp(texture(kit_field_vel, uv).b, 0.0, 1.0) * k;
}

vec2 kit_field_grad(vec2 xz) {
	float e = kit_field_rect.z / 256.0;
	float px = kit_field(xz + vec2(e, 0.0)).x - kit_field(xz - vec2(e, 0.0)).x;
	float pz = kit_field(xz + vec2(0.0, e)).x - kit_field(xz - vec2(0.0, e)).x;
	return vec2(px, pz) / (2.0 * e);
}
