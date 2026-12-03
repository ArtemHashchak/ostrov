// Набор (docs/CORE_KIT.md, AmbientLife): светящаяся мелочь (светлячки и любые «огоньки» сеттинга —
// гнилушки, светящийся планктон над водой, искры). Одна MultiMesh на тип, билборд-квад к камере.
// Аддитивное свечение без записи глубины: яркое ядро + мягкий ореол, ореол растёт со вспышкой.
// INSTANCE_CUSTOM: x — фаза, y — частота, z — свечение 0..1 (мигание считает CPU), w — не используется.
// COLOR — цвет огонька. Масштаб инстанса — размер тела (м); ореол = размер * (1 + halo * свечение).
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform float glow_energy = 6.0;   // яркость ядра
uniform float halo = 7.0;          // во сколько раз ореол шире тела при полной вспышке
uniform float halo_strength = 0.35;

varying vec4 v_custom;
varying vec2 v_uv;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
	v_uv = UV;
	float sc = length(MODEL_MATRIX[0].xyz);
	float g = INSTANCE_CUSTOM.z;
	float s = sc * (1.0 + halo * g);
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	vec3 wp = MODEL_MATRIX[3].xyz + (right * VERTEX.x + up * VERTEX.y) * s;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(wp, 1.0)).xyz;
}

void fragment() {
	float g = v_custom.z;
	if (g < 0.002) discard;
	float r = length(v_uv * 2.0 - 1.0);
	float h = 1.0 + halo * g;               // доля ядра в квадрате = 1/h
	float core = 1.0 - smoothstep(0.6 / h, 1.0 / h, r);
	float aura = pow(max(0.0, 1.0 - r), 2.2) * halo_strength;
	float k = (core + aura) * g;
	if (k < 0.003) discard;
	// unshaded + blend_add: цвет просто прибавляется к кадру
	ALBEDO = COLOR.rgb * k * glow_energy;
}
