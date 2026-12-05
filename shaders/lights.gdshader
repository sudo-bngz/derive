// The faces of towers and the neon signs of a city.
//
// alpha 1: a wall. Its windows are drawn here, from UV (metres along the
//          wall, metres up), not built: a tower 800 m tall costs the same
//          as a shed. Some are lit, more of them at night. UV2.x tells
//          one building from the next. UV2.y is the kind of wall: 0
//          masonry with windows, 1 a wall of glass (panes from floor to
//          ceiling between thin frames, reflecting the sky).
// alpha 0.3: a screen showing an advertisement: a film of 64 frames laid
//          out 8 by 8 on a sheet (assets/ads). UV is the place on the
//          screen, UV2.y which film, UV2.x where in the film it starts.
//          A tall screen is several films one above the other: UV.y
//          counts them, and each has its own film and moment.
// alpha 0: one character of a sign, taken from the atlas of glyphs.
shader_type spatial;
render_mode specular_disabled, fog_disabled;

#include "res://shaders/fog.gdshaderinc"
#include "res://shaders/detail.gdshaderinc"
#include "res://shaders/rooms.gdshaderinc"

uniform sampler2D glyphs : filter_linear_mipmap, repeat_disable;
uniform sampler2D ad_0 : filter_linear, repeat_disable;
uniform sampler2D ad_1 : filter_linear, repeat_disable;
const float AD_FPS = 8.0;
uniform float saturation = 0.72;
uniform float brightness = 0.90;

varying float world_y;

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

void vertex() {
	world_y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

void fragment() {
	vec3 base = vertex_tint(COLOR.rgb, OUTPUT_IS_SRGB);
	vec3 albedo;
	vec3 glow;
	vec2 uv_dx = dFdx(UV);
	vec2 uv_dy = dFdy(UV);
	if (COLOR.a > 0.5) {
		vec3 wall = mix(vec3(dot(base, vec3(0.299, 0.587, 0.114))), base, saturation) * brightness;
		float glassy = step(0.5, UV2.y);
		// the Low quality level reads no texture at all
		float stone = dr_detail > 0.0 ? wall_detail(UV, uv_dx, uv_dy, base) : 0.5;
		float mirror = dr_detail > 0.0 ? textureGrad(tex_glass, UV / 24.0, uv_dx / 24.0, uv_dy / 24.0).r : 0.5;
		wall = mix(with_detail(wall, stone), wall * 0.5, glassy);
		vec2 cell = UV / vec2(mix(3.2, 1.6, glassy), 3.8);
		vec2 id = floor(cell);
		vec2 f = fract(cell);
		vec4 edge = mix(vec4(0.10, 0.90, 0.26, 0.80), vec4(0.035, 0.965, 0.07, 0.93), glassy);
		float pane = step(edge.x, f.x) * step(f.x, edge.y) * step(edge.z, f.y) * step(f.y, edge.w);
		// far away the windows are smaller than a pixel: show their average
		float sharp = clamp(1.6 - 2.2 * max(fwidth(cell.x), fwidth(cell.y)), 0.0, 1.0);
		// some towers are busier than others, at night most of all
		float busy = fract(UV2.x * 7.31);
		float share = (0.10 + 0.30 * dr_night) * (0.6 + 0.8 * busy);
		// whole numbers only: a hash of anything else flickers from pixel to pixel
		vec2 key = id + vec2(floor(UV2.x * 997.0 + 0.5), floor(UV2.x * 613.0 + 0.5));
		float lit = mix(share, room_on(key, share), sharp);
		pane = mix(mix(0.43, 0.80, glassy), pane, sharp);
		vec2 inside = (f - edge.xz) / (edge.yw - edge.xz);
		vec3 lamp = room_light(hash(key.yx + 7.0), hash(key + 1.9), key) * mix(1.0, room_inside(inside, key), sharp);
		// glass takes the colour of the sky it faces, in slanting bands
		vec3 sky = mix(vec3(0.04, 0.07, 0.11), dr_fog_color.rgb * 1.12 + vec3(0.0, 0.02, 0.06), 0.38 + 0.6 * mirror) + base * 0.10;
		albedo = mix(wall, mix(wall * 0.34 + vec3(0.03, 0.04, 0.055), sky, glassy), pane);
		// too far to tell windows apart, their lights run together and carry
		float far = mix(1.5, 1.0, sharp);
		lamp = mix(vec3(0.82, 0.70, 0.58), lamp, sharp);
		glow = lamp * (pane * lit * far * (0.22 + 0.58 * dr_night));
	} else if (COLOR.a > 0.15) {
		float row = floor(UV.y);
		vec2 place = vec2(UV.x, UV.y - row);
		float frame = mod(floor(TIME * AD_FPS + UV2.x * 64.0 + row * 23.0), 64.0);
		vec2 cell = vec2(mod(frame, 8.0), floor(frame / 8.0));
		vec2 at = (cell + clamp(place, 0.012, 0.988)) / 8.0;
		vec3 film = mod(UV2.y + row, 2.0) < 0.5 ? texture(ad_0, at).rgb : texture(ad_1, at).rgb;
		// the rows of a big screen, seen from close
		float rows = 0.86 + 0.14 * step(0.5, fract(place.y * 72.0));
		albedo = vec3(0.0);
		glow = film * (rows * 1.15) + 0.02;
	} else {
		float ink = texture(glyphs, UV).r;
		// some signs breathe, a few stutter
		float beat = 1.0;
		if (UV2.x > 0.80) {
			beat = 0.72 + 0.28 * sin(TIME * 2.2 + UV2.x * 40.0);
		} else if (UV2.x < 0.08) {
			beat = step(0.25, hash(vec2(floor(TIME * 9.0), UV2.x * 300.0)));
		}
		albedo = base * 0.03;
		glow = base * (0.05 + 2.1 * ink * beat);
	}
	fog_surface(albedo, glow, length(VERTEX), world_y, 1.0, 1.0);
	ALBEDO = albedo;
	EMISSION = glow;
	ROUGHNESS = 1.0;
}
