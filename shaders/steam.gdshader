// A puff of steam: a soft round sprite that always faces the viewer.
// The instance colour carries its tint and how much of it is left.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;

#include "res://shaders/fog.gdshaderinc"

varying float world_y;

void vertex() {
	world_y = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).y;
	float size = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
			INV_VIEW_MATRIX[0] * size, INV_VIEW_MATRIX[1] * size, INV_VIEW_MATRIX[2] * size, MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	float r = length(UV - vec2(0.5)) * 2.0;
	float soft = 1.0 - smoothstep(0.25, 1.0, r);
	vec2 f = fog_amounts(length(VERTEX), world_y, 0.0);
	ALBEDO = mix(vertex_tint(COLOR.rgb, OUTPUT_IS_SRGB), dr_fog_color.rgb, f.x);
	ALPHA = soft * COLOR.a * (1.0 - f.x);
}
