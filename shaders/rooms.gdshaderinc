// The rooms behind the windows. Each window has its own life: someone
// comes in and switches the light on, leaves and switches it off, each
// window on its own clock (from 25 s to 2 min between changes). What lights
// a room varies too: bulbs, white ceiling lights, fluorescent tubes, a
// television, coloured lamps.

float room_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

// Whether the window `key` (whole numbers) is lit now, when `share` of
// the windows are lit on average. A light that has just come on may
// stutter, like a tube starting.
float room_on(vec2 key, float share) {
	float period = 25.0 + 95.0 * room_hash(key + 3.1);
	float phase = room_hash(key + 9.7) * period;
	float slot = floor((TIME + phase) / period);
	float on = step(room_hash(key + vec2(slot * 1.37, slot * 0.71) + 0.5), share);
	float before = step(room_hash(key + vec2((slot - 1.0) * 1.37, (slot - 1.0) * 0.71) + 0.5), share);
	float since = TIME + phase - slot * period;
	float stutter = step(0.45, room_hash(vec2(floor(TIME * 18.0), key.x * 0.37 + key.y)));
	// only a light that was off a moment ago
	return on * mix(stutter, 1.0, max(step(0.4, since), before));
}

// The colour of the light in a room, from two numbers between 0 and 1.
vec3 room_light(float pick, float shade, vec2 key) {
	vec3 c;
	if (pick < 0.36) {
		c = vec3(1.0, 0.66, 0.32);            // a bulb
	} else if (pick < 0.54) {
		c = vec3(1.0, 0.85, 0.64);            // a warm ceiling light
	} else if (pick < 0.68) {
		c = vec3(0.72, 0.88, 1.0);            // fluorescent tubes
	} else if (pick < 0.77) {
		// a television: its light jumps with the pictures
		float scene = room_hash(vec2(floor(TIME * 1.6), key.x + key.y * 3.0));
		c = mix(vec3(0.30, 0.48, 1.0), vec3(0.75, 0.82, 1.0), scene) * (0.55 + 0.45 * room_hash(vec2(floor(TIME * 7.0), key.y)));
	} else if (pick < 0.83) {
		c = vec3(1.0, 0.34, 0.20);            // behind red curtains
	} else if (pick < 0.88) {
		c = vec3(1.0, 0.36, 0.78);            // a pink lamp
	} else if (pick < 0.92) {
		c = vec3(0.70, 0.42, 1.0);            // violet
	} else if (pick < 0.96) {
		c = vec3(0.42, 1.0, 0.62);            // green
	} else {
		c = vec3(0.30, 0.95, 1.0);            // cyan
	}
	return c * (0.45 + 0.55 * shade);
}

// What is in the window, seen from close (u, v from 0 to 1 across the
// pane): the lamp's pool of light, and sometimes blinds or a curtain.
float room_inside(vec2 uv, vec2 key) {
	float kind = room_hash(key + 21.3);
	vec2 lamp = vec2(room_hash(key + 4.4), 0.25 + 0.5 * room_hash(key + 5.5));
	float light = mix(0.5, 1.15, 1.0 - smoothstep(0.0, 0.9, distance(uv, lamp)));
	if (kind < 0.22) {
		light *= 0.45 + 0.55 * step(0.32, fract(uv.y * 9.0));          // blinds
	} else if (kind < 0.40) {
		float drawn = 0.25 + 0.5 * room_hash(key + 6.6);              // a curtain half drawn
		light *= mix(0.25, 1.0, step(drawn, kind < 0.31 ? uv.x : 1.0 - uv.x));
	}
	return light;
}
