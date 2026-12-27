shader_type canvas_item;
render_mode blend_mix;

uniform float top_alpha    : hint_range(0.0, 1.0) = 0.32;
uniform float mid_alpha    : hint_range(0.0, 1.0) = 0.22;
uniform float bottom_alpha : hint_range(0.0, 1.0) = 0.44;
uniform float mid_point    : hint_range(0.2, 0.8) = 0.52;
uniform float edge_alpha   : hint_range(0.0, 1.0) = 0.10;
uniform float edge_width   : hint_range(0.0, 0.5) = 0.16;
uniform vec3  ink_color    : source_color = vec3(0.07, 0.09, 0.12);

void fragment() {
	float y = clamp(UV.y, 0.0, 1.0);
	float a = (y < mid_point)
		? mix(top_alpha, mid_alpha, 1.0 - smoothstep(0.0, mid_point, y))
		: mix(mid_alpha, bottom_alpha, smoothstep(mid_point, 1.0, y));
	float edge_dist = min(UV.x, 1.0 - UV.x);
	float edge = (1.0 - smoothstep(0.0, edge_width, edge_dist)) * edge_alpha;
	vec2 d = (UV - 0.5) * vec2(1.0, 0.85);
	float corner = (1.0 - (1.0 - smoothstep(0.35, 0.85, length(d)))) * 0.05;
	COLOR = vec4(ink_color, clamp(a + edge + corner, 0.0, 0.80));
}
