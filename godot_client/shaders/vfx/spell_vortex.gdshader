shader_type canvas_item;
render_mode blend_add, unshaded;

// 法术漩涡 / 阴阳太极泉：全屏着色的能量爆发。
// style=0 学派色旋涡（螺旋臂 + 核心亮斑）；
// style=1 阴阳家专属：旋转太极 + 加速旋臂 + 五行水纹扩散（阴「阳」泉）。
uniform vec4 tint_a : source_color = vec4(0.66, 0.53, 0.83, 1.0);
uniform vec4 tint_b : source_color = vec4(1.0, 0.93, 0.72, 1.0);
uniform float progress = 0.0;
uniform float spin = 0.0;
uniform int style = 0;
uniform float ring_amount = 1.0;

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

vec2 rot(vec2 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(v.x * c - v.y * s, v.x * s + v.y * c);
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float p = clamp(progress, 0.0, 1.0);
	float grow = smoothstep(0.0, 0.22, p);
	float fade = 1.0 - smoothstep(0.62, 1.0, p);
	float edge = smoothstep(1.0, 0.93, r);

	// 通用旋涡：对数螺旋臂
	float ang = atan(uv.y, uv.x);
	float arms = sin(ang * 3.0 - log(r + 0.04) * 5.5 + spin * 6.2831);
	float spiral = pow(max(arms * 0.5 + 0.5, 0.0), 4.5);
	spiral *= smoothstep(0.96, 0.20, r) * smoothstep(0.02, 0.18, r);
	float swirl_n = vnoise(rot(uv, spin * 2.0) * 4.0 + vec2(0.0, p * 3.0));
	spiral *= 0.55 + 0.75 * swirl_n;
	float glow_core = exp(-r * r * 7.0) * 1.35;
	float halo = exp(-r * r * 2.2) * 0.35;

	vec3 col_a = tint_a.rgb;
	vec3 col_b = tint_b.rgb;
	float mixk = smoothstep(-0.8, 0.8, sin(ang * 2.0 + spin * 4.0));
	vec3 swirl_col = mix(col_a, col_b, mixk);

	vec3 col_total = vec3(0.0);
	float a_total = 0.0;

	if (style == 1) {
		// 阴阳泉：旋转太极（阴=紫，阳=暖金白）+ 圆外五行水纹（泉）+ 外圈柔光
		vec2 tuv = rot(uv, spin * 6.2831 * 0.9) / max(0.42 + 0.32 * grow, 0.05);
		float tr = length(tuv);
		float mask_a = 0.0;
		if (tr < 1.0) {
			float side = tuv.x < 0.0 ? 1.0 : 0.0;
			vec2 c_top = vec2(0.0, -0.5);
			vec2 c_bot = vec2(0.0, 0.5);
			if (length(tuv - c_top) < 0.5) side = 1.0;
			if (length(tuv - c_bot) < 0.5) side = 0.0;
			if (length(tuv - c_top) < 0.14) side = 0.0;
			if (length(tuv - c_bot) < 0.14) side = 1.0;
			mask_a = side;
		}
		float disc = smoothstep(1.0, 0.94, tr);
		float rim = smoothstep(0.04, 0.0, abs(tr - 1.0));
		vec3 yang = mix(col_b, vec3(1.0, 0.95, 0.82), 0.08);
		vec3 yin = col_a * 1.16;
		vec3 taiji = mix(yin, yang, mask_a);
		float taiji_glow = 0.86 + 0.06 * sin(p * 3.14159);
		col_total += taiji * disc * taiji_glow * grow;
		a_total = max(a_total, disc * 0.9);
		// 细金边
		col_total += col_b.rgb * rim * 0.55;
		a_total = max(a_total, rim * 0.45);
		// 圆盘外旋臂（不叠到主体上）
		float outside = 1.0 - disc;
		col_total += mix(col_a.rgb, col_b.rgb, 0.6) * spiral * 0.40 * outside;
		a_total = max(a_total, spiral * 0.42 * outside);
		// 五行水纹：只在圆外扩散的三道细环
		float ripples = 0.0;
		for (int i = 0; i < 3; i++) {
			float rr = fract(p * 1.2 + float(i) * 0.33);
			float lw = mix(0.014, 0.004, rr);
			ripples += smoothstep(lw, 0.0, abs(r - rr * 0.96)) * (1.0 - rr) * ring_amount
					* smoothstep(0.54, 0.76, r);
		}
		col_total += mix(col_b.rgb, vec3(0.82, 0.94, 1.0), 0.35) * ripples * 0.62;
		a_total = max(a_total, ripples * 0.7);
	} else {
		float a = (spiral * 0.85 + glow_core * 0.85 + halo * grow) * fade;
		col_total += swirl_col * (spiral * 0.95 + halo * grow);
		col_total += mix(swirl_col, vec3(1.0, 0.98, 0.9), 0.6) * glow_core * fade;
		a_total = clamp(a, 0.0, 1.0);
		// 一道金边扩散环
		float rr = mix(0.15, 0.92, p);
		float ring = smoothstep(0.035, 0.0, abs(r - rr)) * (1.0 - p) * ring_amount;
		col_total += tint_b.rgb * ring * 1.3;
		a_total = max(a_total, ring);
	}

	a_total *= fade * edge;
	// 加色混合：rgb 会被 alpha 再乘一次，所以这里不要预乘
	COLOR = vec4(col_total, a_total);
}
