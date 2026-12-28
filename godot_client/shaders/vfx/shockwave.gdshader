shader_type canvas_item;
render_mode blend_add, unshaded;

// 冲击环：中心透明、亮环向外扩散。噪声让环边像能量而非几何圆；
// 颜色 / 粗细 / 噪声量可调，所有受击、法术爆发、英雄技能共用。
uniform vec4 tint : source_color = vec4(1.0, 0.85, 0.55, 1.0);
uniform float progress = 0.0;
uniform float thickness = 0.10;
uniform float noise_amt = 0.35;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float p = clamp(progress, 0.0, 1.0);
	float rad = mix(0.12, 0.90, p);
	float w = thickness * mix(1.15, 0.35, p);
	float band = abs(r - rad);
	float ring = smoothstep(w, 0.0, band);
	float ang = atan(uv.y, uv.x);
	float n = vnoise(vec2(ang * 2.2 + 7.0, r * 3.5 - p * 2.4));
	ring *= mix(1.0, 0.45 + 1.05 * n, noise_amt);
	// 环内侧余晖与中心柔光
	float inner = smoothstep(rad, rad * 0.30, r) * 0.28 * (1.0 - p);
	float core = exp(-r * r * 18.0) * 0.55 * (1.0 - smoothstep(0.0, 0.55, p));
	float edge = smoothstep(1.0, 0.94, r);
	float a = (ring * 0.95 + inner + core) * (1.0 - smoothstep(0.72, 1.0, p)) * edge;
	COLOR = vec4(tint.rgb, a * tint.a);
}
