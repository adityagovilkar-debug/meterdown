shader_type canvas_item;
// The painted ground. Every triangle carries a material number in UV.x (see M in _dev/build_city.py)
// and, for striped things, a running distance in UV.y.

uniform sampler2D noise : filter_nearest, repeat_enable;
// The lie of the land (_dev/terrain.py): heights in metres on a grid, and what covers the ground every 10 m.
uniform sampler2D heights : filter_linear, repeat_disable;
uniform sampler2D cover : filter_nearest, repeat_disable;
uniform vec2 height_size = vec2(1.0);
uniform float height_cell = 200.0;
uniform float cover_cell = 100.0;
uniform bool has_terrain = false;
uniform float relief = 1.0;        // how strongly hills are shaded; 0 is flat

varying vec2 wp;

vec3 speckle(vec3 c, float n, float amount) {
	return c * (1.0 + (n - 0.5) * amount);
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

float smooth_noise(vec2 x) {
	vec2 i = floor(x);
	vec2 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	float a = texture(noise, (i + 0.5) / 256.0).r;
	float b = texture(noise, (i + vec2(1.0, 0.0) + 0.5) / 256.0).r;
	float c = texture(noise, (i + vec2(0.0, 1.0) + 0.5) / 256.0).r;
	float d = texture(noise, (i + vec2(1.0, 1.0) + 0.5) / 256.0).r;
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}


// Soft patches for wide open ground, about `scale` pixels across, with a ragged one-pixel edge (nr is grain).
float blob(vec2 p, float scale, float seed, float nr) {
	return smooth_noise(p / scale + seed) * 0.75 + smooth_noise(p / (scale * 0.33) + seed * 1.7) * 0.25 + (nr - 0.5) * 0.07;
}


// The colour of material m at pixel p; a is its opacity.
vec3 paint(int m, vec2 p, vec4 n, vec4 big, float along, float t, inout float a) {
	vec3 c = vec3(1.0, 0.0, 1.0);
	if (m == 0) {            // dust
		c = mix(vec3(0.69, 0.585, 0.44), vec3(0.62, 0.56, 0.41), smoothstep(0.42, 0.6, big.g));
		c = speckle(c, n.r, 0.16);
		if (n.b > 0.64 && n.r > 0.55) c = vec3(0.50, 0.53, 0.31);
	} else if (m == 1) {     // paved yards
		c = speckle(vec3(0.63, 0.60, 0.545), n.r, 0.10);
		if (mod(p.x, 24.0) < 1.0 || mod(p.y, 24.0) < 1.0) c *= 0.9;
	} else if (m == 2) {     // grass
		c = blob(p, 50.0, 17.0, n.r) > 0.5 ? vec3(0.49, 0.56, 0.30) : vec3(0.42, 0.53, 0.27);
		c = speckle(c, n.r, 0.26);
		if (n.r > 0.93) c = vec3(0.58, 0.64, 0.34);
	} else if (m == 3) {     // playing field: red earth
		c = speckle(mix(vec3(0.68, 0.46, 0.31), vec3(0.60, 0.50, 0.31), smoothstep(0.45, 0.6, big.g)), n.r, 0.12);
	} else if (m == 4) {     // the Mutha
		float w = texture(noise, (vec2(p.x + floor(t * 5.0), p.y * 2.0 + floor(t * 2.0)) + 0.5) / 256.0).b;
		c = mix(vec3(0.27, 0.42, 0.38), vec3(0.33, 0.47, 0.40), smoothstep(0.4, 0.6, big.g));
		if (w > 0.62) c *= 1.13;
		if (big.b > 0.63 && n.r > 0.35) c = vec3(0.36, 0.52, 0.27) * (0.85 + n.r * 0.3);   // water hyacinth
	} else if (m == 5) {     // footpath blocks
		vec2 q = floor(p / vec2(4.0, 3.0));
		float chk = mod(q.x + q.y, 2.0);
		c = mix(vec3(0.71, 0.63, 0.57), vec3(0.66, 0.52, 0.46), chk);
		c = speckle(c, n.r, 0.10) * (0.94 + 0.12 * big.g);
	} else if (m == 6) {     // kerb: black and yellow
		c = mod(along, 22.0) < 11.0 ? vec3(0.90, 0.72, 0.18) : vec3(0.17, 0.16, 0.18);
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
		c = mod(along, 14.0) < 7.0 ? vec3(0.92, 0.75, 0.2) : vec3(0.16, 0.15, 0.17);
	} else if (m == 18) {    // bridge railing
		c = mod(along, 12.0) < 2.0 ? vec3(0.95) : vec3(0.74, 0.73, 0.70);
	} else if (m == 19) {    // trodden city ground: cement, dust, old paving
		c = mix(vec3(0.60, 0.555, 0.485), vec3(0.655, 0.585, 0.47), smoothstep(0.42, 0.6, big.g));
		c = speckle(c, n.r, 0.12);
		if (big.b > 0.60) c = speckle(vec3(0.56, 0.54, 0.51), n.r, 0.10);
		if (n.b > 0.72 && n.r > 0.6) c = vec3(0.48, 0.50, 0.32);
	} else if (m == 25) {    // lane edge: a plain stone gutter
		c = speckle(mod(along, 13.0) < 1.0 ? vec3(0.33, 0.31, 0.31) : vec3(0.56, 0.53, 0.50), n.r, 0.2);
	} else if (m == 20) {    // river bank
		c = speckle(mix(vec3(0.46, 0.46, 0.28), vec3(0.50, 0.43, 0.31), big.g), n.r, 0.3);
	} else if (m == 21) {    // sleepers
		c = vec3(0.35, 0.27, 0.23);
		a = mod(along, 7.0) < 3.0 ? 1.0 : 0.0;
	} else if (m == 22) {
		c = speckle(vec3(0.50, 0.485, 0.475), n.r, 0.12);
		if (mod(p.x + p.y, 30.0) < 1.0) c *= 1.1;
	} else if (m == 23) {    // tar patch
		c = speckle(vec3(0.29, 0.285, 0.305), n.r, 0.12);
		a = 0.75;
	} else if (m == 24) {    // manhole
		c = mod(p.x + p.y, 2.0) < 1.0 ? vec3(0.24) : vec3(0.31);
	} else if (m == 26) {    // hillside scrub: dry grass, stones, thorn
		c = blob(p, 60.0, 7.0, n.r) > 0.5 ? vec3(0.47, 0.49, 0.28) : vec3(0.60, 0.53, 0.33);
		c = speckle(c, n.r, 0.28);
		if (blob(p, 14.0, 41.0, n.g) > 0.62 && n.r > 0.25) c = vec3(0.36, 0.42, 0.22) * (0.85 + n.r * 0.3);
		if (n.b > 0.70 && n.r > 0.7) c = vec3(0.56, 0.52, 0.48);
	} else if (m == 27) {    // fields, ploughed in rows
		float plot = texture(noise, (floor(p / 260.0) * 37.0 + 0.5) / 256.0).r;
		float row = mod(plot > 0.5 ? p.x : p.y, 8.0);
		vec3 soil = vec3(0.45, 0.34, 0.24);
		vec3 crop = plot > 0.72 ? vec3(0.62, 0.66, 0.30) : (plot > 0.36 ? vec3(0.40, 0.55, 0.27) : vec3(0.55, 0.43, 0.29));
		c = speckle(row < 3.0 ? soil : crop, n.r, 0.22);
	} else if (m == 28) {    // dug-up ground
		c = mix(vec3(0.62, 0.45, 0.32), vec3(0.54, 0.41, 0.31), smoothstep(0.4, 0.6, big.g));
		c = speckle(c, n.r, 0.22);
		if (n.b > 0.66) c *= 0.88;
	} else if (m == 29) {    // runway
		c = speckle(vec3(0.43, 0.43, 0.45), n.r, 0.08);
		if (mod(p.x, 60.0) < 1.0 || mod(p.y, 60.0) < 1.0) c *= 0.9;
	} else if (m == 30) {    // a lawn someone is paid to water
		c = mix(vec3(0.36, 0.57, 0.25), vec3(0.41, 0.62, 0.28), step(0.5, fract((p.x + p.y) / 48.0)));
		c = speckle(c, n.r, 0.14);
	} else if (m == 31) {    // swimming pool
		float w = texture(noise, (vec2(p.x + floor(t * 8.0), p.y + floor(t * 5.0)) + 0.5) / 256.0).b;
		c = w > 0.58 ? vec3(0.52, 0.86, 0.90) : vec3(0.30, 0.72, 0.82);
	} else if (m == 32) {    // hard courts
		c = speckle(vec3(0.30, 0.48, 0.56), n.r, 0.08);
		if (big.g > 0.5) c = speckle(vec3(0.62, 0.35, 0.27), n.r, 0.08);
	} else if (m == 33) {    // concrete road, with joints
		c = mix(vec3(0.60, 0.585, 0.56), vec3(0.55, 0.54, 0.525), smoothstep(0.4, 0.62, big.g));
		c = speckle(c, n.r, 0.09);
		if (mod(p.x, 46.0) < 1.0 || mod(p.y, 46.0) < 1.0) c *= 0.88;
	} else if (m == 34) {
		c = speckle(vec3(0.82, 0.74, 0.55), n.r, 0.10);
	} else if (m == 35) {    // somebody's garden: lawn, beds, fallen flowers
		c = mix(vec3(0.39, 0.50, 0.25), vec3(0.46, 0.55, 0.29), smoothstep(0.4, 0.6, big.g));
		c = speckle(c, n.r, 0.24);
		if (big.b > 0.60) c = speckle(vec3(0.30, 0.41, 0.20), n.r, 0.35);
		if (n.r > 0.965) c = big.g > 0.5 ? vec3(0.90, 0.42, 0.50) : vec3(0.95, 0.78, 0.32);
	} else if (m == 36) {    // paving blocks, red and grey
		vec2 q = floor(p / vec2(6.0, 3.0));
		float row = mod(q.y, 2.0);
		float brick = mod(floor((p.x + row * 3.0) / 6.0) + q.y, 3.0);
		c = brick < 1.0 ? vec3(0.64, 0.47, 0.41) : vec3(0.60, 0.565, 0.53);
		c = speckle(c, n.r, 0.10) * (0.94 + 0.12 * big.g);
	} else if (m == 37) {    // swept earth, smoothed with a bucket of water every morning
		c = mix(vec3(0.71, 0.585, 0.44), vec3(0.67, 0.535, 0.395), smoothstep(0.42, 0.58, big.g));
		c = speckle(c, n.r, 0.09);
	} else if (m == 38) {    // old stone slabs
		vec2 q = floor(vec2(p.x + floor(p.y / 11.0) * 7.0, p.y) / vec2(17.0, 11.0));
		float t = texture(noise, (q + 0.5) / 256.0).r;
		c = mix(vec3(0.50, 0.49, 0.475), vec3(0.60, 0.565, 0.515), t);
		c = speckle(c, n.r, 0.10);
		if (mod(p.x + floor(p.y / 11.0) * 7.0, 17.0) < 1.0 || mod(p.y, 11.0) < 1.0) c *= 0.84;
		if (n.b > 0.70 && n.r > 0.5) c = vec3(0.44, 0.46, 0.33);
	} else if (m == 39) {    // plot edging
		c = mod(along, 9.0) < 1.0 ? vec3(0.50, 0.47, 0.43) : vec3(0.78, 0.745, 0.68);
	} else if (m == 40) {    // polished tiles, cream and slate
		vec2 q = floor(p / 8.0);
		c = mod(q.x + q.y, 2.0) < 1.0 ? vec3(0.73, 0.69, 0.61) : vec3(0.66, 0.635, 0.585);
		if (mod(q.x, 6.0) < 1.0 && mod(q.y, 6.0) < 1.0) c = vec3(0.52, 0.42, 0.38);
		c = speckle(c, n.r, 0.07);
	} else if (m == 41) {    // a green part of town: grass, with paths worn across it
		c = blob(p, 70.0, 13.0, n.r) > 0.5 ? vec3(0.585, 0.565, 0.37) : vec3(0.50, 0.545, 0.31);
		c = speckle(c, n.r, 0.22);
		if (blob(p, 30.0, 29.0, n.g) > 0.66) c = speckle(vec3(0.62, 0.55, 0.41), n.r, 0.12);
		if (n.b > 0.66 && n.r > 0.45) c = vec3(0.38, 0.47, 0.24);
	} else if (m == 42) {    // highway: newer, darker, smoother tar
		c = mix(vec3(0.27, 0.27, 0.295), vec3(0.315, 0.31, 0.33), smoothstep(0.4, 0.62, big.g));
		c = speckle(c, n.r, 0.08);
		if (big.b > 0.66 && n.g > 0.5) c *= 0.9;        // oil and tyre marks
	} else if (m == 43) {    // steel crash barrier, a post every two metres
		c = mod(along, 20.0) < 2.5 ? vec3(0.33, 0.34, 0.37) : mix(vec3(0.80, 0.82, 0.84), vec3(0.62, 0.64, 0.67), n.r * 0.6);
		if (mod(along, 160.0) < 3.0) c = vec3(0.95, 0.70, 0.15);    // a reflector
	} else if (m == 44) {    // concrete median wall: its sloping sides
		c = speckle(vec3(0.53, 0.53, 0.52), n.r, 0.08);
		if (mod(along, 36.0) < 1.0) c *= 0.8;
	} else if (m == 47) {    // and its flat top, catching the sun
		c = speckle(vec3(0.84, 0.83, 0.79), n.r, 0.06);
		if (mod(along, 36.0) < 1.0) c *= 0.85;
		if (mod(along, 180.0) < 4.0) c = vec3(0.95, 0.80, 0.20);
	} else if (m == 45) {    // fresh white edge line
		c = vec3(0.93, 0.93, 0.89);
		a = 0.95;
	} else if (m == 46) {    // under trees: leaf litter, roots, the odd fallen flower
		c = step(0.5, blob(p, 70.0, 3.0, n.r)) > 0.5 ? vec3(0.43, 0.42, 0.27) : vec3(0.35, 0.39, 0.23);
		c = speckle(c, n.r, 0.30);
		if (blob(p, 26.0, 11.0, n.g) > 0.64 && n.r > 0.4) c = vec3(0.50, 0.40, 0.27) * (0.85 + n.r * 0.3);
		if (n.r > 0.975) c = vec3(0.82, 0.38, 0.22);
	} else if (m == 48) {    // open hillside grass, gone gold after the monsoon, greener in the hollows
		c = blob(p, 80.0, 5.0, n.r) > 0.52 ? vec3(0.52, 0.53, 0.31) : vec3(0.63, 0.57, 0.37);
		c = speckle(c, n.r, 0.22);
		if (n.b > 0.70 && n.r > 0.5) c = vec3(0.42, 0.46, 0.25);                       // tussocks
		if (blob(p, 34.0, 23.0, n.g) > 0.67) c = speckle(vec3(0.67, 0.59, 0.44), n.r, 0.12);    // bare earth, cattle paths
	} else if (m == 49) {    // scrub on the hills: dry grass, stones, thorn bushes
		c = blob(p, 60.0, 7.0, n.r) > 0.5 ? vec3(0.47, 0.49, 0.28) : vec3(0.60, 0.53, 0.33);
		c = speckle(c, n.r, 0.28);
		if (blob(p, 14.0, 41.0, n.g) > 0.62 && n.r > 0.25) c = vec3(0.36, 0.42, 0.22) * (0.85 + n.r * 0.3);
		if (n.b > 0.70 && n.r > 0.7) c = vec3(0.56, 0.52, 0.48);
	}
	return c;
}


// What the satellite says covers the ground near w, with ragged edges: 1 trees, 2 scrub, 3 grass, 4 crops,
// 5 built-up, 6 bare, 7 water, 8 wetland, 0 unknown.
int cover_at(vec2 w, vec4 big) {
	// the cover map is in 10 m squares; wander its edges so they read as ground, not a grid
	vec2 q = w + (vec2(smooth_noise(w / 41.0), smooth_noise(w / 41.0 + 97.0)) - 0.5) * 110.0
		+ (vec2(smooth_noise(w / 12.0 + 31.0), smooth_noise(w / 12.0 + 61.0)) - 0.5) * 30.0;
	ivec2 at = clamp(ivec2(floor(q / cover_cell)), ivec2(0), textureSize(cover, 0) - 1);
	return int(texelFetch(cover, at, 0).r * 255.0 + 0.5);
}


float hgt(vec2 w) {
	return texture(heights, (w / height_cell + 0.5) / height_size).r;
}

void fragment() {
	int m = int(UV.x + 0.5);
	vec2 p = floor(wp);
	vec4 n = texture(noise, (p + 0.5) / 256.0);           // r: grain, g: soft blotches, b: medium
	vec4 big = texture(noise, (floor(p / 7.0) + 0.5) / 256.0);
	float a = 1.0;
	int cv = has_terrain ? cover_at(p, big) : 0;
	int use = m;
	if (m == 0) {
		// open ground: what grows on it, from the land cover
		use = cv == 1 ? 46 : (cv == 2 ? 49 : (cv == 3 ? 48 : (cv == 4 ? 27 : (cv == 7 || cv == 8 ? 20 : 0))));
	}
	vec3 c = paint(use, p, n, big, UV.y, TIME, a);
	if (cv == 1 && (m == 19 || m == 41 || m == 2)) {
		float aa = 1.0;
		c = mix(c, paint(46, p, n, big, UV.y, TIME, aa), 0.45);          // trees overhead drop their leaves here too
	}
	if (has_terrain && m != 4 && m != 31 && m != 11) {
		// hills: lit from the north-west, in a few dithered steps so it stays pixel art
		float e = height_cell;
		float h = hgt(wp);
		vec2 g = vec2(hgt(wp + vec2(e, 0.0)) - hgt(wp - vec2(e, 0.0)), hgt(wp + vec2(0.0, e)) - hgt(wp - vec2(0.0, e))) / (0.2 * e);
		float steep = length(g);
		g = sign(g) * max(abs(g) - 0.012, 0.0);
		vec3 nrm = normalize(vec3(-g * 3.5, 1.0));
		vec3 sun = normalize(vec3(-0.55, -0.55, 0.63));
		float s = 1.0 + (dot(nrm, sun) / sun.z - 1.0) * relief;
		s = floor(s * 14.0 + n.r * 0.9) / 14.0;
		c *= clamp(s, 0.55, 1.35);
		// on open ground, a faint terrace edge every 4 m of height: close together where it is steep
		bool bare = m == 0 || m == 2 || m == 26 || m == 27 || m == 28 || m == 41;
		if (bare && relief > 0.0) {
			float width = steep * 0.1 * 1.6 / 4.0;           // about a pixel and a half, whatever the slope
			float k = fract(h / 4.0);
			if (k < width && n.r < 0.82)
				c *= mix(1.0, 0.84, smoothstep(0.035, 0.07, steep));
		}
	}
	COLOR = vec4(c, a);
}
