// Shared by every shader of the outside world: the haze of the day or of
// the night, set once per frame by sky.gd through global uniforms.
//
// Fog thickens with distance, like the engine's own depth fog, with two
// differences. Things that stand very tall keep a faint outline beyond
// the range, so the towers of a city show from the countryside. And the
// sky has a ceiling: whatever rises into it fades into the clouds.

global uniform vec4 dr_fog_color : source_color;
global uniform vec4 dr_cloud_color : source_color;
global uniform vec4 dr_fog_range;      // begin, end, ceiling from, ceiling to
global uniform float dr_night;         // 0 by day, 1 at night

// Vertex colours are written as they look on screen. The Compatibility
// renderer works with such colours directly (OUTPUT_IS_SRGB); the others
// want them converted.
vec3 vertex_tint(vec3 c, bool as_is) {
	return as_is ? c : c * (c * (c * 0.305306011 + 0.682171111) + 0.012522878);
}

// x: how much of the fog colour, y: how much of the cloud colour on top
vec2 fog_amounts(float dist, float height, float tall) {
	float d = smoothstep(dr_fog_range.x, dr_fog_range.y, dist);
	d *= 1.0 - 0.32 * tall * smoothstep(200.0, 440.0, height);
	float c = 0.94 * smoothstep(dr_fog_range.z, dr_fog_range.w, height);
	return vec2(d, c);
}

// A lit surface seen through the fog: what is left of its own colour is
// lit as usual, the fog's share is added as light of its own. Lights carry
// farther than surfaces: `pierce` (0 to 1) is how much of the glow gets
// through fog that would hide the surface itself.
void fog_surface(inout vec3 albedo, inout vec3 emission, float dist, float height, float tall, float pierce) {
	vec2 f = fog_amounts(dist, height, tall);
	float keep = (1.0 - f.x) * (1.0 - f.y);
	// ...but not the low, thick haze near the ground
	float through = 0.75 * pierce * (0.35 + 0.65 * smoothstep(20.0, 320.0, height));
	float shine = (1.0 - f.x * (1.0 - through)) * (1.0 - f.y);
	vec3 veil = mix(dr_fog_color.rgb * f.x, dr_cloud_color.rgb, f.y);
	albedo *= keep;
	emission = emission * shine + veil;
}
