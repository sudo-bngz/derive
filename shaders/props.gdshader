// Ground, trees, buildings, street furniture, cars and walkers: flat
// vertex colours, as before, plus light of their own.
//
// The alpha of a vertex colour says what the surface is:
//   1.00  an ordinary surface, with the texture its slope and colour call for
//   0.96  an ordinary surface without texture (cars, people)
//   0.92  foliage
//   0.75  glows at night, in its own colour (lamps, headlights)
//   0.27 to 0.58  the window of a room: its alpha numbers it, and the
//         room's light comes and goes (rooms.gdshaderinc)
//   0.60  a shop window: dark glass by day, lit in its colour at night
//   0.00  neon: always glowing
shader_type spatial;
render_mode specular_disabled, fog_disabled;

#include "res://shaders/fog.gdshaderinc"
#include "res://shaders/detail.gdshaderinc"
#include "res://shaders/rooms.gdshaderinc"

// 1 for things that can be very tall (see fog.gdshaderinc), 0 for the ground
uniform float tall = 1.0;
// the grade of the whole picture: less colour, less light
uniform float saturation = 0.72;
uniform float brightness = 0.90;
uniform vec3 glass : source_color = vec3(0.07, 0.09, 0.12);

varying float world_y;
varying vec3 world_at;
varying vec3 world_n;

void vertex() {
	world_at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	world_y = world_at.y;
}

void fragment() {
	vec3 base = vertex_tint(COLOR.rgb, OUTPUT_IS_SRGB);
	float a = COLOR.a;
	vec3 graded = mix(vec3(dot(base, vec3(0.299, 0.587, 0.114))), base, saturation) * brightness;
	if (a > 0.9 && detail * dr_detail > 0.0) {
		// where the picture is read: from above, or from the side that faces us most
		vec2 top = world_at.xz;
		vec2 side = abs(world_n.x) > abs(world_n.z) ? world_at.zy : world_at.xy;
		vec2 top_dx = dFdx(top);
		vec2 top_dy = dFdy(top);
		vec2 side_dx = dFdx(side);
		vec2 side_dy = dFdy(side);
		float grey = 0.5;
		if (a < 0.94) {
			grey = textureGrad(tex_foliage, (top + world_at.y * 0.37) / 2.0, (top_dx + dFdx(world_at.y) * 0.37) / 2.0, (top_dy + dFdy(world_at.y) * 0.37) / 2.0).r;
		} else if (a > 0.98) {
			if (tall < 0.5) {
				// the land: grass and soil, rock where it is steep
				float soil = textureGrad(tex_ground, top / 8.0, top_dx / 8.0, top_dy / 8.0).r;
				float rock = textureGrad(tex_rock, top / 8.0, top_dx / 8.0, top_dy / 8.0).r;
				grey = mix(rock, soil, smoothstep(0.70, 0.88, world_n.y));
			} else if (abs(world_n.y) > 0.6) {
				grey = floor_detail(top, top_dx, top_dy, base);
			} else {
				grey = wall_detail(side, side_dx, side_dy, base);
			}
		}
		graded = with_detail(graded, grey);
	}
	vec3 albedo = graded;
	vec3 glow = vec3(0.0);
	if (a < 0.25) {
		albedo = base * 0.15;
		glow = base;
	} else if (a < 0.62) {
		albedo = glass;
		if (a > 0.59) {
			glow = base * (0.72 * dr_night);
		} else {
			// a room: its number is in the alpha, its place tells it from
			// the rooms with the same number elsewhere
			float number = floor((a - 0.26) / 0.32 * 80.0 + 0.5);
			vec2 key = vec2(number, floor(world_at.y / 3.0) + floor(world_at.x / 97.0) * 7.0 + floor(world_at.z / 97.0) * 13.0);
			float share = 0.20 + 0.45 * dr_night;
			glow = room_light(room_hash(key.yx + 7.0), room_hash(key + 1.9), key) * (room_on(key, share) * (0.12 + 0.62 * dr_night));
		}
	} else if (a < 0.9) {
		glow = base * dr_night;
	}
	fog_surface(albedo, glow, length(VERTEX), world_y, tall, 0.5);
	ALBEDO = albedo;
	EMISSION = glow;
	ROUGHNESS = 1.0;
}
