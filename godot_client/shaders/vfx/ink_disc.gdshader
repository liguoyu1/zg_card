shader_type canvas_item;
render_mode blend_mix, unshaded;

// 水墨圆台：写在法术中心的一块深色墨晕（不透明混合），挡住底层卡牌，
// 让上层的加色太极 / 旋涡有干净的底色，不再透出手牌与棋盘。
uniform vec4 tint : source_color = vec4(0.035, 0.026, 0.075, 0.88);
uniform float progress = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float ang = atan(uv.y, uv.x);
	float p = clamp(progress, 0.0, 1.0);
	float grow = mix(0.55, 1.0, smoothstep(0.0, 0.2, p));
	float fade = 1.0 - smoothstep(0.70, 1.0, p);
	// 不规则墨晕边缘
	float n = vnoise(vec2(ang * 2.2 + 4.0, r * 3.0 + p * 1.2));
	float edge = (0.94 - 0.06 * n) * grow;
	float a = smoothstep(edge, edge - 0.10, r) * fade * tint.a;
	// 中心更浓、边缘略透
	a *= mix(1.0, 0.82, smoothstep(0.25, 0.9, r));
	COLOR = vec4(tint.rgb, a);
}
