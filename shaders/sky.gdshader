// The sky: a dome that follows the viewer. Gradient of the hour, sun,
// moon, stars, and two layers of drifting clouds.
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, fog_disabled;

uniform vec3 top_color : source_color;
uniform vec3 horizon_color : source_color;
uniform vec3 cloud_lit : source_color;
uniform vec3 cloud_dark : source_color;
uniform vec3 sun_dir;
uniform vec3 sun_color : source_color;
uniform vec3 moon_dir;
uniform float night;
uniform float coverage = 0.5;
uniform vec2 drift;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;

varying vec3 ray;

float hash3(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	ray = VERTEX;
}

void fragment() {
	vec3 d = normalize(ray);
	float up = max(d.y, 0.0);
	vec3 col = mix(horizon_color, top_color, pow(up, 0.55));
	// below the horizon: the haze, a little darker
	col = mix(col, horizon_color * 0.8, smoothstep(0.0, -0.25, d.y));

	// stars, only at night and away from the horizon
	if (night > 0.05 && d.y > 0.02) {
		vec3 g = d * 190.0;
		vec3 cell = floor(g);
		float roll = hash3(cell);
		if (roll > 0.985) {
			vec3 centre = cell + 0.5;
			float spark = 1.0 - smoothstep(0.0, 0.42, length(g - centre));
			float twinkle = 0.75 + 0.25 * sin(TIME * (2.0 + roll * 40.0) + roll * 100.0);
			col += vec3(0.9, 0.95, 1.0) * spark * twinkle * night * smoothstep(0.02, 0.25, d.y) * (0.4 + 40.0 * (roll - 0.985));
		}
	}

	// the sun: a disc and its glare
	float s = dot(d, sun_dir);
	col += sun_color * (smoothstep(0.9993, 0.9996, s) * 3.0 + pow(max(s, 0.0), 180.0) * 0.6 + pow(max(s, 0.0), 12.0) * 0.18);

	// the moon: a pale disc with seas, and a halo
	float m = dot(d, moon_dir);
	if (m > 0.995) {
		vec3 side = normalize(cross(moon_dir, vec3(0.0, 1.0, 0.0)));
		vec3 over = cross(side, moon_dir);
		vec2 face = vec2(dot(d, side), dot(d, over)) / 0.028;
		float disc = 1.0 - smoothstep(0.92, 1.0, length(face));
		float seas = texture(noise, face * 0.11 + vec2(0.37, 0.61)).r;
		vec3 moon = vec3(0.92, 0.93, 0.88) * (0.62 + 0.38 * smoothstep(0.35, 0.6, seas)) * (1.0 - 0.25 * dot(face, face));
		col = mix(col, moon, disc * smoothstep(-0.05, 0.08, moon_dir.y));
	}
	col += vec3(0.55, 0.62, 0.80) * pow(max(m, 0.0), 300.0) * 0.25 * night;

	// clouds: two layers sliding over each other
	if (d.y > 0.0) {
		vec2 uv = d.xz / (d.y + 0.12);
		float a = texture(noise, uv * 0.045 + drift).r;
		float b = texture(noise, uv * 0.13 - drift * 2.3 + vec2(0.4, 0.1)).r;
		float mass = a * 0.68 + b * 0.32;
		float cloud = smoothstep(1.0 - coverage - 0.08, 1.0 - coverage + 0.22, mass) * smoothstep(0.0, 0.14, d.y);
		// thicker parts are darker; the side toward the sun or moon is lit
		float thick = smoothstep(1.0 - coverage, 1.0 - coverage + 0.45, mass);
		vec3 tint = mix(cloud_lit, cloud_dark, thick * 0.8);
		tint += sun_color * pow(max(s, 0.0), 6.0) * 0.35 * (1.0 - thick);
		tint += vec3(0.35, 0.40, 0.55) * pow(max(m, 0.0), 14.0) * 0.30 * night * (1.0 - thick);
		col = mix(col, tint, cloud * 0.92);
	}
	ALBEDO = col;
}
