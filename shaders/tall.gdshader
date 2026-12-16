shader_type canvas_item;
// Buildings. Height above ground is in COLOR.a (×255 pixels); each point leans away from the camera
// by its height, so walls and roofs look like a city seen from straight above.
// UV.x carries a style number (×8192) plus a distance; UV.y is the other distance.

uniform vec2 cam;
uniform vec2 focus;
uniform sampler2D noise : filter_nearest, repeat_enable;
const float EYE = 760.0;

varying vec3 base;
varying float style;
varying vec2 st;
varying vec2 foot;       // where this point stands on the ground
varying vec2 lean;       // how far it leans

void vertex() {
	float h = COLOR.a * 255.0;
	foot = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	lean = (foot - cam) * (h / (EYE - h));
	VERTEX += lean;
	style = floor(UV.x / 8192.0);
	st = vec2(mod(UV.x, 8192.0) - 4096.0, UV.y);
	base = COLOR.rgb;
}

void fragment() {
	int k = int(style + 0.5);
	vec2 q = floor(st);
	vec4 n = texture(noise, (q + 0.5) / 256.0);
	vec4 big = texture(noise, (floor(q / 5.0) + 0.5) / 256.0);
	vec3 c = base;
	if (k == 0 || k == 6 || k == 7 || k == 8 || k == 10 || k == 11) {   // flat terrace, stained by many monsoons
		c *= 0.93 + 0.14 * big.g + (n.r - 0.5) * 0.07;
		if (big.b > 0.60) c *= 0.90;
		if (k >= 7 && (mod(q.x, 26.0) < 1.0 || mod(q.y, 26.0) < 1.0)) c *= 0.92;
	} else if (k == 1) {                         // Mangalore tiles, two slopes
		c *= st.y > 0.0 ? 1.12 : 0.80;
		float row = mod(abs(st.y), 4.0);
		if (row < 1.0) c *= 0.74;
		else if (mod(q.x + floor(abs(st.y) / 4.0) * 2.0, 4.0) < 1.0) c *= 0.88;
		c *= 0.88 + 0.24 * n.b;
		if (abs(st.y) < 1.2) c = base * 1.25;
	} else if (k == 2 || k == 3) {               // corrugated sheet
		c *= mod(q.x, 4.0) < 2.0 ? 1.07 : 0.89;
		if (mod(q.y, 40.0) < 1.0) c *= 0.8;
		c = mix(c, vec3(0.50, 0.31, 0.21), smoothstep(0.55, 0.68, big.b) * 0.75);
	} else if (k == 4) {                         // fort stone
		vec2 b = vec2(mod(st.x + floor(st.y / 5.0) * 4.0, 9.0), mod(st.y, 5.0));
		c *= (b.x < 1.0 || b.y < 1.0) ? 0.78 : 0.95 + 0.14 * n.r;
	} else if (k == 5) {                         // temple
		c *= 0.94 + 0.1 * n.r;
	} else if (k == 20) {                        // walls: windows, shutters, sign boards
		float fl = floor(st.y / 18.0);
		float y = mod(st.y, 18.0);
		float bay = floor(st.x / 13.0);
		float x = mod(st.x, 13.0);
		float r = fract(sin(bay * 12.9 + fl * 78.2 + base.r * 40.0) * 4375.5);
		if (y > 16.5) c *= 0.80;
		if (fl < 1.0) {
			if (y > 12.0 && r > 0.30) c = mix(vec3(0.62, 0.58, 0.50), 0.5 + 0.4 * cos(6.283 * (vec3(0.02, 0.36, 0.62) + floor(r * 7.0) / 7.0)), 0.62) * 0.92;
			else if (y < 11.0 && x > 1.5 && x < 11.5) c = mix(vec3(0.20, 0.18, 0.19), vec3(0.42, 0.45, 0.47), step(0.6, r)) * (mod(q.y, 2.0) < 1.0 ? 0.9 : 1.0);
		} else if (x > 3.5 && x < 9.5 && y > 5.0 && y < 13.0) {
			c = r > 0.86 ? vec3(0.80, 0.70, 0.48) : mix(c, vec3(0.25, 0.29, 0.34), 0.78);
		}
		c *= 0.9 + 0.2 * n.b;
	} else if (k == 21) {                        // plain stone or plaster wall
		c *= 0.84 + 0.22 * n.b;
		if (mod(q.y, 6.0) < 1.0) c *= 0.88;
	} else if (k == 22) {                        // glass offices: bands of sky between floors
		float y = mod(st.y, 10.0);
		float bay = floor(st.x / 9.0);
		float r = fract(sin(bay * 12.9 + floor(st.y / 10.0) * 78.2 + base.g * 40.0) * 4375.5);
		c = mix(c * 0.82, c * 1.22 + 0.04, smoothstep(0.3, 0.7, big.g));
		if (r > 0.90) c = mix(c, vec3(0.93, 0.86, 0.62), 0.6);
		if (y < 2.0) c = base * 0.58;
		else if (mod(st.x, 9.0) < 1.0) c *= 0.72;
		if (st.y < 14.0) c = mix(c, vec3(0.16, 0.19, 0.22), 0.6);
	} else if (k == 23) {                        // flats: balconies, railings, washing
		float fl = floor(st.y / 13.0);
		float y = mod(st.y, 13.0);
		float bay = floor(st.x / 22.0);
		float x = mod(st.x, 22.0);
		float r = fract(sin(bay * 12.9 + fl * 78.2 + base.b * 40.0) * 4375.5);
		if (y > 11.5) c *= 0.78;
		if (mod(bay, 3.0) < 1.0) c = mix(c, vec3(0.72, 0.42, 0.30), 0.45);
		if (x > 2.0 && x < 12.0 && y < 11.0) {
			c = vec3(0.27, 0.27, 0.30);
			if (y < 4.0) c = mod(q.x, 2.0) < 1.0 ? base * 0.95 : base * 0.62;
			else if (r > 0.62 && x < 9.0 && y < 9.0) c = 0.45 + 0.4 * cos(6.283 * (vec3(0.02, 0.36, 0.62) + floor(r * 23.0 + floor(x / 2.0) * 3.0) / 7.0));
		} else if (x > 14.5 && x < 19.5 && y > 3.0 && y < 10.0) {
			c = r > 0.8 ? vec3(0.85, 0.75, 0.50) : vec3(0.28, 0.33, 0.38);
		}
		c *= 0.94 + 0.12 * n.b;
	} else if (k == 24) {                        // hoarding: a smiling face, some names, best wishes
		vec2 p = vec2(mod(st.x, 100.0), st.y);
		float who = floor(st.x / 100.0);
		c = mix(c, vec3(1.0, 0.86, 0.45), step(30.0, p.y) * 0.8);
		vec2 f = p - vec2(16.0, 13.0);
		if (length(f * vec2(1.0, 0.85)) < 10.0) c = vec3(0.72, 0.50, 0.36);
		if (length((f - vec2(0.0, 4.5)) * vec2(1.0, 1.3)) < 8.5 && f.y > 4.0) c = vec3(0.13, 0.10, 0.10);
		if (f.y < -6.0 && abs(f.x) < 11.0) c = vec3(0.96, 0.95, 0.92);
		for (int i = 0; i < 3; i++) {
			vec2 g = p - vec2(36.0 + float(i) * 9.0, 7.0);
			if (length(g) < 3.6) c = vec3(0.70, 0.48, 0.35);
			if (length(g - vec2(0.0, 1.8)) < 2.8 && g.y > 1.4) c = vec3(0.12, 0.1, 0.1);
		}
		if (p.x > 31.0 && p.x < 63.0 && p.y > 14.0 && p.y < 27.0 && mod(p.y, 6.5) < 3.6 && n.r > 0.22) c = who > 4.0 ? vec3(1.0) : vec3(0.45, 0.06, 0.06);
	} else if (k == 25) {                        // mall: panels, glass and very large sale signs
		float panel = floor(st.x / 44.0);
		float x = mod(st.x, 44.0);
		float r = fract(sin(panel * 12.9 + base.r * 40.0) * 4375.5);
		if (st.y < 16.0) c = mix(vec3(0.95, 0.85, 0.60), vec3(0.30, 0.38, 0.44), step(0.4, fract(st.x / 22.0)));
		else if (x > 4.0 && x < 40.0 && st.y > 24.0 && st.y < 60.0 && r > 0.35) {
			c = 0.5 + 0.42 * cos(6.283 * (vec3(0.02, 0.36, 0.62) + floor(r * 11.0) / 7.0));
			if (mod(st.y, 12.0) < 5.0 && x > 9.0 && x < 33.0 && n.r > 0.2) c = vec3(0.98);
		}
		if (mod(st.y, 18.0) < 1.0 || x < 1.0) c *= 0.85;
	} else if (k == 26) {                        // railway coach side
		if (st.y > 6.0 && st.y < 10.0) c = mod(q.x, 9.0) < 6.0 ? vec3(0.16, 0.18, 0.21) : c * 1.05;
		if (st.y > 10.5 && st.y < 12.0) c = vec3(0.88, 0.82, 0.62);
	} else if (k == 16) {                        // and its roof
		c *= 0.9 + 0.2 * n.b;
		if (mod(q.x, 34.0) < 5.0 && abs(st.y) < 3.0) c *= 0.7;
		if (abs(st.y) > 12.0) c *= 0.8;
	}
	// see-through where it leans over the rickshaw
	float near = distance(foot + lean, focus);
	float toward = dot(normalize(lean + vec2(0.001)), normalize(focus - foot + vec2(0.001)));
	float gone = smoothstep(0.0, 0.5, toward) * (1.0 - smoothstep(34.0, 95.0, near)) * smoothstep(6.0, 18.0, length(lean));
	COLOR = vec4(c, 1.0 - 0.8 * gone);
}
