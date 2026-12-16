shader_type canvas_item;
// Flyovers and the metro, seen from above. They lean like the buildings and turn to glass around the
// rickshaw, so the road underneath is never lost. Height is in COLOR.a (×255 pixels); UV.x is the kind
// (×8192) plus the distance from the middle; UV.y is the distance along.

uniform vec2 cam;
uniform vec2 focus;
uniform sampler2D noise : filter_nearest, repeat_enable;
uniform bool riding = false;     // the rickshaw is up on a flyover: keep the decks solid round it
const float EYE = 760.0;

varying vec3 base;
varying float style;
varying vec2 st;
varying float near_player;
varying float height;

void vertex() {
	height = COLOR.a * 255.0;
	style = floor(UV.x / 8192.0);
	vec2 w = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	// a shadow lies on the ground, cast to the south-east as far as the deck is high
	vec2 lean = style > 2.5 && style < 3.5 ? vec2(0.52, 0.40) * height : (w - cam) * (height / (EYE - height));
	VERTEX += lean;
	near_player = distance(w + lean, focus);
	st = vec2(mod(UV.x, 8192.0) - 4096.0, UV.y);
	base = COLOR.rgb;
}

void fragment() {
	int k = int(style + 0.5);
	vec2 q = floor(st);
	vec4 n = texture(noise, (q + 0.5) / 256.0);
	vec3 c = base;
	float x = abs(st.x);
	float solid = 0.92;
	if (k == 0) {                              // metro: two tracks on a concrete trough
		c = vec3(0.66, 0.65, 0.62) * (0.94 + 0.1 * n.b);
		float t = abs(x - 20.0);
		if (t < 13.0) {
			c = vec3(0.46, 0.43, 0.41) * (0.9 + 0.2 * n.r);
			if (mod(q.y, 8.0) < 3.0 && t < 10.0) c = vec3(0.60, 0.58, 0.55);
			if (abs(t - 6.5) < 0.9) c = vec3(0.80, 0.80, 0.82);
		}
		if (x > 41.0) c = vec3(0.80, 0.79, 0.75);
		if (mod(q.y, 250.0) < 1.5) c *= 0.7;
		solid = 0.80;
	} else if (k == 1) {                       // flyover: road with parapets
		float edge = fwidth(st.x);
		c = mix(vec3(0.39, 0.385, 0.40), vec3(0.43, 0.42, 0.42), smoothstep(0.4, 0.6, n.g));
		c *= 0.95 + 0.1 * n.r;
		if (x < 1.0 && mod(q.y, 62.0) < 26.0) c = vec3(0.86, 0.84, 0.77);
		solid = riding ? 0.9 : 0.62;
	} else if (k == 2) {                       // station roof
		c = mod(q.y, 46.0) < 23.0 ? vec3(0.90, 0.90, 0.88) : vec3(0.83, 0.84, 0.84);
		if (x > 78.0) c = vec3(0.46, 0.28, 0.55);
		if (x < 6.0) c = vec3(0.45, 0.62, 0.70);
		if (mod(q.y, 46.0) < 1.0) c *= 0.8;
		c *= 0.96 + 0.06 * n.b;
		solid = 0.84;
	}
	solid *= smoothstep(2.0, 16.0, height);
	float see_through = riding && k != 0 ? 1.0 : smoothstep(45.0, 150.0, near_player);
	COLOR = vec4(c, mix(0.2, solid, see_through));
	if (k == 3) {                              // a flyover's shadow
		COLOR = vec4(0.10, 0.08, 0.18, 0.34 * smoothstep(6.0, 34.0, height));
	}
}
