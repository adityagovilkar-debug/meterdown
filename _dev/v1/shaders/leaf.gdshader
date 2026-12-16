shader_type canvas_item;
// Tree crowns and other overhead things: lean like the buildings, and thin out above the player.

uniform vec2 cam;
uniform vec2 focus;
const float EYE = 760.0;
varying float near_player;

void vertex() {
	float h = COLOR.a * 255.0;
	vec2 w = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	vec2 lean = (w - cam) * (h / (EYE - h));
	VERTEX += lean;
	near_player = distance(w + lean, focus);
	COLOR.a = 1.0;
}

void fragment() {
	COLOR.a *= mix(0.28, 0.97, smoothstep(26.0, 84.0, near_player));
}
