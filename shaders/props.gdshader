// Ground, trees, buildings, street furniture, cars and walkers: flat
// vertex colours, as before, plus light of their own.
//
// The alpha of a vertex colour says what the surface is:
//   1.00  an ordinary surface
//   0.75  glows at night, in its own colour (lamps, headlights)
//   0.50  a window: dark glass by day, lit in its colour at night
//   0.00  neon: always glowing
shader_type spatial;
render_mode specular_disabled, fog_disabled;

#include "res://shaders/fog.gdshaderinc"

// 1 for things that can be very tall (see fog.gdshaderinc), 0 for the ground
uniform float tall = 1.0;
// the grade of the whole picture: less colour, less light
uniform float saturation = 0.72;
uniform float brightness = 0.90;
uniform vec3 glass : source_color = vec3(0.07, 0.09, 0.12);

varying float world_y;

void vertex() {
	world_y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

void fragment() {
	vec3 base = vertex_tint(COLOR.rgb, OUTPUT_IS_SRGB);
	float a = COLOR.a;
	vec3 graded = mix(vec3(dot(base, vec3(0.299, 0.587, 0.114))), base, saturation) * brightness;
	vec3 albedo = graded;
	vec3 glow = vec3(0.0);
	if (a < 0.25) {
		albedo = base * 0.15;
		glow = base;
	} else if (a < 0.62) {
		albedo = glass;
		glow = base * (0.72 * dr_night);
	} else if (a < 0.9) {
		glow = base * dr_night;
	}
	fog_surface(albedo, glow, length(VERTEX), world_y, tall, 0.5);
	ALBEDO = albedo;
	EMISSION = glow;
	ROUGHNESS = 1.0;
}
