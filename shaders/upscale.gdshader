shader_type canvas_item;
// Shows the low-resolution world on the real screen. Pixels stay square and crisp, with one smooth
// screen pixel between them, so scrolling and odd window sizes do not shimmer. The world can be turned
// (the map turning with the rickshaw): it is turned here, at full screen size, so its pixels stay crisp.

uniform sampler2D world : filter_linear, repeat_disable;
uniform vec2 world_size;     // size of the low-resolution picture
uniform vec2 view_size;      // how much of it is on screen
uniform vec2 center;         // where the middle of the screen falls in the world picture
uniform float turn = 0.0;    // radians the world is turned on screen; 0 is north up
uniform float zoom = 2.0;    // screen pixels per world pixel
uniform float heat = 0.0;    // 0..1, speed-burst edge glow
uniform float grey = 0.0;
uniform float wet = 0.0;     // 0..1, rain: darker, cooler, and streaks
uniform float drowse = 0.0;  // 0..1, the 1-to-4 nap: warm and sleepy

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// Falling rain, one world pixel wide so it keeps the pixel look. Two layers at different speeds.
float rain_at(vec2 q, float speed, vec2 cell_size, float odds) {
	vec2 s = vec2(q.x + q.y * 0.22, q.y - TIME * speed);
	vec2 id = floor(s / cell_size);
	vec2 inside = fract(s / cell_size) * cell_size;
	float h = hash(id);
	float x0 = 1.0 + floor(hash(id + 3.1) * (cell_size.x - 2.0));
	return step(1.0 - odds, h) * step(abs(inside.x - x0), 0.5) * step(inside.y, 7.0 + h * 9.0);
}

void fragment() {
	vec2 s = (UV - 0.5) * view_size;
	float cs = cos(turn);
	float sn = sin(turn);
	vec2 px = center + vec2(s.x * cs - s.y * sn, s.x * sn + s.y * cs);
	vec2 cell = floor(px);
	vec2 c = fract(px) - 0.5;
	float flat_part = 0.5 - 0.5 / max(zoom, 1.0);
	vec2 f = (c - clamp(c, -flat_part, flat_part)) * zoom + 0.5;
	vec3 col = texture(world, (cell + f) / world_size).rgb;
	col = mix(col, col * vec3(1.05, 1.01, 0.93), 0.8);
	vec2 d = UV - 0.5;
	float edge = dot(d, d);
	col *= 1.0 - edge * 0.38;
	col += heat * vec3(0.55, 0.28, 0.02) * smoothstep(0.16, 0.5, edge);
	if (wet > 0.01) {
		col = mix(col, col * vec3(0.70, 0.78, 0.88) + vec3(0.015, 0.025, 0.05), wet * 0.85);
		vec2 q = floor(UV * view_size + (abs(turn) < 0.0001 ? center - view_size * 0.5 : vec2(0.0)));
		float streak = rain_at(q, 560.0, vec2(7.0, 36.0), wet * 0.5) + rain_at(q * 1.37 + 50.0, 400.0, vec2(9.0, 30.0), wet * 0.35) * 0.6;
		col = mix(col, vec3(0.82, 0.88, 0.97), clamp(streak, 0.0, 1.0) * 0.42);
	}
	if (drowse > 0.01) {
		float l = dot(col, vec3(0.3, 0.59, 0.11));
		col = mix(col, vec3(l) * vec3(1.16, 0.98, 0.74), drowse * 0.5);
		col *= 1.0 - drowse * edge * 0.6;
	}
	col = mix(col, vec3(dot(col, vec3(0.3, 0.59, 0.11))) * 0.72, grey);
	COLOR = vec4(col, 1.0);
}
