shader_type canvas_item;
// Shows the low-resolution world on the real screen. Pixels stay square and crisp, with one smooth
// screen pixel between them, so scrolling and odd window sizes do not shimmer.

uniform sampler2D world : filter_linear, repeat_disable;
uniform vec2 world_size;     // size of the low-resolution picture
uniform vec2 view_size;      // how much of it is on screen
uniform vec2 shift;          // sub-pixel scroll
uniform float zoom = 2.0;    // screen pixels per world pixel
uniform float heat = 0.0;    // 0..1, speed-burst edge glow
uniform float grey = 0.0;

void fragment() {
	vec2 px = UV * view_size + shift;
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
	col = mix(col, vec3(dot(col, vec3(0.3, 0.59, 0.11))) * 0.72, grey);
	COLOR = vec4(col, 1.0);
}
