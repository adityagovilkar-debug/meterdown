shader_type canvas_item;
// Buildings. Height above ground is in COLOR.a (×255 pixels); each point leans away from the camera
// by its height, so walls and roofs look like a city seen from straight above.
// UV.x carries a style number (×8192) plus a distance; UV.y is the other distance.

uniform vec2 cam;
uniform sampler2D noise : filter_nearest, repeat_enable;
const float EYE = 760.0;

varying vec3 base;
varying float style;
varying vec2 st;

void vertex() {
	float h = COLOR.a * 255.0;
	vec2 w = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	VERTEX += (w - cam) * (h / (EYE - h));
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
	if (k == 0 || k == 6 || k == 7) {            // flat terrace, stained by many monsoons
		c *= 0.93 + 0.14 * big.g + (n.r - 0.5) * 0.07;
		if (big.b > 0.60) c *= 0.90;
		if (k == 7 && (mod(q.x, 26.0) < 1.0 || mod(q.y, 26.0) < 1.0)) c *= 0.9;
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
	}
	COLOR = vec4(c, 1.0);
}
