shader_type canvas_item;
// The painted ground. Every triangle carries a material number in UV.x (see M in _dev/build_city.py)
// and, for striped things, a running distance in UV.y.

uniform sampler2D noise : filter_nearest, repeat_enable;

varying vec2 wp;

vec3 speckle(vec3 c, float n, float amount) {
	return c * (1.0 + (n - 0.5) * amount);
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	int m = int(UV.x + 0.5);
	vec2 p = floor(wp);
	vec4 n = texture(noise, (p + 0.5) / 256.0);           // r: grain, g: soft blotches, b: medium
	vec4 big = texture(noise, (floor(p / 7.0) + 0.5) / 256.0);
	float a = 1.0;
	vec3 c = vec3(1.0, 0.0, 1.0);
	if (m == 0) {            // dust
		c = mix(vec3(0.69, 0.585, 0.44), vec3(0.62, 0.56, 0.41), smoothstep(0.42, 0.6, big.g));
		c = speckle(c, n.r, 0.16);
		if (n.b > 0.64 && n.r > 0.55) c = vec3(0.50, 0.53, 0.31);
	} else if (m == 1) {     // paved yards
		c = speckle(vec3(0.63, 0.60, 0.545), n.r, 0.10);
		if (mod(p.x, 24.0) < 1.0 || mod(p.y, 24.0) < 1.0) c *= 0.9;
	} else if (m == 2) {     // grass
		c = mix(vec3(0.42, 0.53, 0.27), vec3(0.49, 0.56, 0.30), smoothstep(0.4, 0.6, big.g));
		c = speckle(c, n.r, 0.26);
		if (n.r > 0.93) c = vec3(0.58, 0.64, 0.34);
	} else if (m == 3) {     // playing field: red earth
		c = speckle(mix(vec3(0.68, 0.46, 0.31), vec3(0.60, 0.50, 0.31), smoothstep(0.45, 0.6, big.g)), n.r, 0.12);
	} else if (m == 4) {     // the Mutha
		float w = texture(noise, (vec2(p.x + floor(TIME * 5.0), p.y * 2.0 + floor(TIME * 2.0)) + 0.5) / 256.0).b;
		c = mix(vec3(0.27, 0.42, 0.38), vec3(0.33, 0.47, 0.40), smoothstep(0.4, 0.6, big.g));
		if (w > 0.62) c *= 1.13;
		if (big.b > 0.63 && n.r > 0.35) c = vec3(0.36, 0.52, 0.27) * (0.85 + n.r * 0.3);   // water hyacinth
	} else if (m == 5) {     // footpath blocks
		vec2 q = floor(p / vec2(4.0, 3.0));
		float chk = mod(q.x + q.y, 2.0);
		c = mix(vec3(0.71, 0.63, 0.57), vec3(0.66, 0.52, 0.46), chk);
		c = speckle(c, n.r, 0.10) * (0.94 + 0.12 * big.g);
	} else if (m == 6) {     // kerb: black and yellow
		c = mod(UV.y, 22.0) < 11.0 ? vec3(0.90, 0.72, 0.18) : vec3(0.17, 0.16, 0.18);
		c = speckle(c, n.r, 0.25);
	} else if (m == 7) {     // main road
		c = mix(vec3(0.355, 0.35, 0.375), vec3(0.40, 0.385, 0.39), smoothstep(0.38, 0.62, big.g));
		c = speckle(c, n.r, 0.13);
	} else if (m == 8) {     // small lane, older and dustier
		c = mix(vec3(0.455, 0.43, 0.42), vec3(0.53, 0.485, 0.43), smoothstep(0.4, 0.62, big.g));
		c = speckle(c, n.r, 0.15);
	} else if (m == 9) {     // worn white paint
		c = vec3(0.86, 0.84, 0.77);
		a = smoothstep(0.30, 0.46, n.g * 0.6 + n.r * 0.4) * 0.85;
	} else if (m == 10) {
		c = vec3(0.85, 0.67, 0.2);
		a = 0.8;
	} else if (m == 11) {    // shade
		c = vec3(0.11, 0.09, 0.20);
		a = 0.40;
	} else if (m == 12) {    // railway ballast
		c = speckle(vec3(0.50, 0.44, 0.40), n.r, 0.45);
	} else if (m == 13) {
		c = vec3(0.70, 0.68, 0.68);
	} else if (m == 15) {    // pothole
		c = speckle(vec3(0.23, 0.205, 0.20), n.r, 0.2);
	} else if (m == 17) {    // speed breaker
		c = mod(UV.y, 14.0) < 7.0 ? vec3(0.92, 0.75, 0.2) : vec3(0.16, 0.15, 0.17);
	} else if (m == 18) {    // bridge railing
		c = mod(UV.y, 12.0) < 2.0 ? vec3(0.95) : vec3(0.74, 0.73, 0.70);
	} else if (m == 19) {    // trodden city ground: cement, dust, old paving
		c = mix(vec3(0.60, 0.555, 0.485), vec3(0.655, 0.585, 0.47), smoothstep(0.42, 0.6, big.g));
		c = speckle(c, n.r, 0.12);
		if (big.b > 0.60) c = speckle(vec3(0.56, 0.54, 0.51), n.r, 0.10);
		if (n.b > 0.72 && n.r > 0.6) c = vec3(0.48, 0.50, 0.32);
	} else if (m == 25) {    // lane edge: a plain stone gutter
		c = speckle(mod(UV.y, 13.0) < 1.0 ? vec3(0.33, 0.31, 0.31) : vec3(0.56, 0.53, 0.50), n.r, 0.2);
	} else if (m == 20) {    // river bank
		c = speckle(mix(vec3(0.46, 0.46, 0.28), vec3(0.50, 0.43, 0.31), big.g), n.r, 0.3);
	} else if (m == 21) {    // sleepers
		c = vec3(0.35, 0.27, 0.23);
		a = mod(UV.y, 7.0) < 3.0 ? 1.0 : 0.0;
	} else if (m == 22) {
		c = speckle(vec3(0.50, 0.485, 0.475), n.r, 0.12);
		if (mod(p.x + p.y, 30.0) < 1.0) c *= 1.1;
	} else if (m == 23) {    // tar patch
		c = speckle(vec3(0.29, 0.285, 0.305), n.r, 0.12);
		a = 0.75;
	} else if (m == 24) {    // manhole
		c = mod(p.x + p.y, 2.0) < 1.0 ? vec3(0.24) : vec3(0.31);
	}
	COLOR = vec4(c, a);
}
