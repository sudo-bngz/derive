// The textures of the world: seven grey pictures made with alea
// (assets/textures), laid over the colours the world already has.
// Middle grey leaves a colour as it is.
//
// Nothing here has texture coordinates, so a picture is laid out from the
// position in the world: seen from above on what is flat, from the side on
// what stands. Each repeats every 2, 4 or 8 m, and the world is re-centred
// by multiples of 2048 m, so nothing jumps.

uniform sampler2D tex_ground : filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_rock : filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_asphalt : filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_paving : filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_concrete : filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_brick : filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_foliage : filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_glass : filter_linear_mipmap, repeat_enable;
// how much the pictures show: 0 not at all, 1 fully; dr_detail is the
// quality level's (perf.gd), detail the material's own
uniform float detail = 0.85;
global uniform float dr_detail;

// A wall: brick where the paint is brick red, concrete elsewhere.
// `at` is in metres along the wall and up; dx, dy are its change from one
// pixel to the next (taken before any branch, as the GPU needs).
float wall_detail(vec2 at, vec2 dx, vec2 dy, vec3 paint) {
	float lum = dot(paint, vec3(0.299, 0.587, 0.114));
	if (lum > 0.2 && paint.r > paint.b * 1.45) {
		return textureGrad(tex_brick, at / 2.0, dx / 2.0, dy / 2.0).r;
	}
	return textureGrad(tex_concrete, at / 4.0, dx / 4.0, dy / 4.0).r;
}

// What is flat and made by people: lawn, paving on what is light, asphalt.
float floor_detail(vec2 at, vec2 dx, vec2 dy, vec3 paint) {
	if (paint.g > paint.r * 1.12 && paint.g > paint.b * 1.12) {
		return textureGrad(tex_ground, at / 4.0, dx / 4.0, dy / 4.0).r;
	}
	if (dot(paint, vec3(0.299, 0.587, 0.114)) > 0.27) {
		return textureGrad(tex_paving, at / 4.0, dx / 4.0, dy / 4.0).r;
	}
	return textureGrad(tex_asphalt, at / 4.0, dx / 4.0, dy / 4.0).r;
}

vec3 with_detail(vec3 colour, float grey) {
	return colour * mix(1.0, grey * 2.0, detail * dr_detail);
}
