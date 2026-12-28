class_name BattleVfx
extends RefCounted

## 战斗表现层：贴图 + Shader 级别的特效构件（全部由 tween 驱动、自清理）。
## 贴图在 res://assets/ui/vfx/（tools/make_vfx_textures.py 生成），
## Shader 在 res://shaders/vfx/。调用方传入「父 Control」与局部坐标。

const TEX_DIR := "res://assets/ui/vfx/"
const SHADER_DIR := "res://shaders/vfx/"

static var _tex: Dictionary = {}
static var _shaders: Dictionary = {}
static var _add_mat: CanvasItemMaterial = null


static func texture(tex_name: String) -> Texture2D:
	if not _tex.has(tex_name):
		var path := TEX_DIR + tex_name + ".png"
		_tex[tex_name] = load(path) if ResourceLoader.exists(path) else null
	return _tex[tex_name]


static func shader(shader_name: String) -> Shader:
	if not _shaders.has(shader_name):
		var path := SHADER_DIR + shader_name + ".gdshader"
		_shaders[shader_name] = load(path) if ResourceLoader.exists(path) else null
	return _shaders[shader_name]


static func add_material() -> CanvasItemMaterial:
	if _add_mat == null:
		_add_mat = CanvasItemMaterial.new()
		_add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return _add_mat


## 生成一个贴图精灵：白色贴图 + modulate 染色；additive 时走加色混合
static func sprite(layer: Control, tex_name: String, center: Vector2, sz: Vector2,
		tint: Color, additive: bool = true, rot: float = 0.0) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = texture(tex_name)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.size = sz
	tr.position = center - sz * 0.5
	tr.pivot_offset = sz * 0.5
	tr.rotation = rot
	tr.modulate = tint
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if additive:
		tr.material = add_material()
	layer.add_child(tr)
	return tr


## 柔光晕：从 from_size 扩散到 to_size 并淡出
static func glow(layer: Control, center: Vector2, from_size: float, to_size: float,
		tint: Color, dur: float = 0.45, delay: float = 0.0) -> void:
	var s := sprite(layer, "glow_soft", center, Vector2(from_size, from_size), tint)
	var k := to_size / maxf(from_size, 1.0)
	var tw := s.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.set_parallel(true)
	tw.tween_property(s, "scale", Vector2(k, k), dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(s, "modulate:a", 0.0, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(s.queue_free)


## 四角星芒：快速放大回弹后淡出
static func star(layer: Control, center: Vector2, size: float, tint: Color,
		dur: float = 0.34, rot: float = 0.0, delay: float = 0.0) -> void:
	var s := sprite(layer, "spark_star", center, Vector2(size * 0.6, size * 0.6), tint, true, rot)
	s.scale = Vector2(0.35, 0.35)
	s.modulate.a = 0.0
	var tw := s.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.set_parallel(true)
	tw.tween_property(s, "scale", Vector2(1.1, 1.1), dur * 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(s, "modulate:a", tint.a, dur * 0.12)
	tw.tween_property(s, "modulate:a", 0.0, dur * 0.6).set_delay(dur * 0.35)
	tw.tween_property(s, "rotation", rot + randf_range(-0.55, 0.55), dur)
	tw.chain().tween_callback(s.queue_free)


## 冲击环（Shader）：diameter 为整个效果的外径
static func shockwave(layer: Control, center: Vector2, diameter: float, tint: Color,
		dur: float = 0.46, thickness: float = 0.10, noise_amt: float = 0.35, delay: float = 0.0) -> void:
	var sh := shader("shockwave")
	if sh == null:
		return
	var rect := ColorRect.new()
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.size = Vector2(diameter, diameter)
	rect.position = center - rect.size * 0.5
	rect.pivot_offset = rect.size * 0.5
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("tint", tint)
	mat.set_shader_parameter("progress", 0.0)
	mat.set_shader_parameter("thickness", thickness)
	mat.set_shader_parameter("noise_amt", noise_amt)
	rect.material = mat
	layer.add_child(rect)
	var tw := rect.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.tween_method(func(p: float) -> void:
		if is_instance_valid(rect) and rect.material is ShaderMaterial:
			(rect.material as ShaderMaterial).set_shader_parameter("progress", p), 0.0, 1.0, dur)
	tw.tween_callback(rect.queue_free)


## 法术漩涡 / 阴阳太极泉（Shader）。style: 0=学派旋涡, 1=阴阳家太极水纹
static func vortex(layer: Control, center: Vector2, diameter: float, tint_a: Color, tint_b: Color,
		style: int = 0, dur: float = 0.95, spin_turns: float = 1.1, delay: float = 0.0) -> void:
	var sh := shader("spell_vortex")
	if sh == null:
		return
	var rect := ColorRect.new()
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.size = Vector2(diameter, diameter)
	rect.position = center - rect.size * 0.5
	rect.pivot_offset = rect.size * 0.5
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("tint_a", tint_a)
	mat.set_shader_parameter("tint_b", tint_b)
	mat.set_shader_parameter("style", style)
	mat.set_shader_parameter("progress", 0.0)
	mat.set_shader_parameter("spin", 0.0)
	mat.set_shader_parameter("ring_amount", 1.0)
	rect.material = mat
	layer.add_child(rect)
	var tw := rect.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.set_parallel(true)
	tw.tween_method(func(p: float) -> void:
		if is_instance_valid(rect) and rect.material is ShaderMaterial:
			(rect.material as ShaderMaterial).set_shader_parameter("progress", p), 0.0, 1.0, dur)
	tw.tween_method(func(v: float) -> void:
		if is_instance_valid(rect) and rect.material is ShaderMaterial:
			(rect.material as ShaderMaterial).set_shader_parameter("spin", v), 0.0, spin_turns, dur) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.chain().tween_callback(rect.queue_free)


## 水墨圆台（不透明混合）：法术中心的深色墨晕底，挡住底层卡牌
static func ink_disc(layer: Control, center: Vector2, diameter: float, tint: Color,
		dur: float = 1.05, delay: float = 0.0) -> void:
	var sh := shader("ink_disc")
	if sh == null:
		return
	var rect := ColorRect.new()
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.size = Vector2(diameter, diameter)
	rect.position = center - rect.size * 0.5
	rect.pivot_offset = rect.size * 0.5
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("tint", tint)
	mat.set_shader_parameter("progress", 0.0)
	rect.material = mat
	layer.add_child(rect)
	var tw := rect.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.tween_method(func(p: float) -> void:
		if is_instance_valid(rect) and rect.material is ShaderMaterial:
			(rect.material as ShaderMaterial).set_shader_parameter("progress", p), 0.0, 1.0, dur)
	tw.tween_callback(rect.queue_free)


## 火星/碎光：贴图光点沿放射方向飞散，带一点重力与缩小淡出
static func sparks(layer: Control, center: Vector2, color: Color, count: int = 12,
		speed: float = 160.0, size: float = 18.0, dir_angle: float = 0.0, spread: float = TAU,
		life: float = 0.55, delay: float = 0.0) -> void:
	if texture("spark_dot") == null:
		return
	for i in count:
		var ang := dir_angle + (randf_range(-spread * 0.5, spread * 0.5) if spread < TAU - 0.01 else randf_range(0.0, TAU))
		var tint := color.lerp(Color(1, 1, 1, color.a), randf_range(0.0, 0.5))
		var big := randf() < 0.22
		var sz := randf_range(size * 0.45, size) * (1.9 if big else 1.0)
		var s := sprite(layer, "spark_star" if big else "spark_dot", center, Vector2(sz, sz),
				tint, true, randf_range(-0.6, 0.6) if big else randf() * TAU)
		s.modulate.a = 0.0
		var dist := randf_range(speed * 0.4, speed)
		var target := center + Vector2(cos(ang), sin(ang)) * dist + Vector2(0.0, 26.0)
		var dur := life * randf_range(0.65, 1.2)
		var tw := s.create_tween()
		if delay > 0.0:
			tw.tween_interval(delay)
		tw.set_parallel(true)
		tw.tween_property(s, "modulate:a", tint.a, 0.05)
		tw.tween_property(s, "position", target - s.size * 0.5, dur) \
			.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		tw.tween_property(s, "scale", Vector2(0.22, 0.22), dur).set_ease(Tween.EASE_IN)
		tw.tween_property(s, "modulate:a", 0.0, dur).set_delay(dur * 0.35)
		tw.chain().tween_callback(s.queue_free)


## 上升光尘（英雄技能 / 召唤）：从中心附近向上飘并淡出
static func motes(layer: Control, center: Vector2, color: Color, count: int = 16,
		spread: float = 110.0, rise: float = 110.0, life: float = 0.95, size: float = 14.0) -> void:
	if texture("spark_dot") == null:
		return
	for i in count:
		var off := Vector2(randf_range(-spread, spread), randf_range(-14.0, 24.0))
		var sz := randf_range(size * 0.5, size)
		var tint := color.lerp(Color(1, 1, 1, color.a), randf_range(0.0, 0.4))
		var s := sprite(layer, "spark_dot", center + off, Vector2(sz, sz), tint, true)
		s.modulate.a = 0.0
		var tx := off.x * 0.5 + randf_range(-26.0, 26.0)
		var dy := rise * randf_range(0.55, 1.25)
		var dur := life * randf_range(0.7, 1.25)
		var delay := randf_range(0.0, 0.22)
		var tw := s.create_tween()
		tw.set_parallel(true)
		tw.tween_property(s, "modulate:a", tint.a, 0.12).set_delay(delay)
		tw.tween_property(s, "position", s.position + Vector2(tx, -dy), dur).set_delay(delay) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.tween_property(s, "scale", Vector2(0.25, 0.25), dur).set_delay(delay)
		tw.tween_property(s, "modulate:a", 0.0, 0.3).set_delay(delay + dur - 0.3)
		tw.chain().tween_callback(s.queue_free)


## 符阵环：旋转放大 + 淡出
static func runes(layer: Control, center: Vector2, diameter: float, tint: Color,
		dur: float = 0.85, spin_turns: float = 0.55, start_scale: float = 0.45, delay: float = 0.0) -> void:
	if texture("rune_ring") == null:
		return
	var s := sprite(layer, "rune_ring", center, Vector2(diameter, diameter), tint, true, randf_range(-0.4, 0.4))
	s.scale = Vector2(start_scale, start_scale)
	s.modulate.a = 0.0
	var tw := s.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.set_parallel(true)
	tw.tween_property(s, "scale", Vector2(1.0, 1.0), dur * 0.42) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(s, "rotation", s.rotation + spin_turns * TAU, dur) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(s, "modulate:a", tint.a, dur * 0.16)
	tw.tween_property(s, "modulate:a", 0.0, dur * 0.42).set_delay(dur * 0.58)
	tw.chain().tween_callback(s.queue_free)


## 刀光：月牙贴图朝攻击方向甩出、边甩边淡
static func slash(layer: Control, center: Vector2, angle: float, length: float, tint: Color,
		dur: float = 0.34, delay: float = 0.0) -> void:
	if texture("slash_arc") == null:
		return
	var s := sprite(layer, "slash_arc", center, Vector2(length, length * 0.5), tint, true, angle + PI * 0.5)
	s.scale = Vector2(0.55, 0.55)
	s.modulate.a = 0.0
	var tw := s.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.set_parallel(true)
	tw.tween_property(s, "scale", Vector2(1.12, 1.12), dur * 0.5) \
		.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_property(s, "rotation", angle + PI * 0.5 + 0.5, dur).set_ease(Tween.EASE_OUT)
	tw.tween_property(s, "modulate:a", tint.a, dur * 0.16)
	tw.tween_property(s, "modulate:a", 0.0, dur * 0.55).set_delay(dur * 0.38)
	tw.chain().tween_callback(s.queue_free)


## 能量光束：两点之间的拖尾（出牌 / 武器冲刺）
static func trail(layer: Control, from: Vector2, to: Vector2, tint: Color,
		width: float = 12.0, dur: float = 0.24) -> void:
	if texture("energy_streak") == null:
		return
	var d := to - from
	var length := d.length()
	if length < 4.0:
		return
	var s := sprite(layer, "energy_streak", (from + to) * 0.5, Vector2(length, width), tint, true, d.angle())
	s.scale = Vector2(0.5, 1.0)
	var tw := s.create_tween()
	tw.set_parallel(true)
	tw.tween_property(s, "scale", Vector2(1.0, 1.0), dur * 0.42) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(s, "modulate:a", 0.0, dur).set_delay(dur * 0.2)
	tw.chain().tween_callback(s.queue_free)


## 烟团/墨晕：多张噪声贴图向外扩散上升
static func smoke(layer: Control, center: Vector2, tint: Color, count: int = 5,
		radius: float = 34.0, rise: float = 24.0, life: float = 0.9, size: float = 76.0,
		additive: bool = false) -> void:
	if texture("smoke_puff") == null:
		return
	for i in count:
		var ang := TAU * float(i) / float(maxi(count, 1)) + randf_range(-0.3, 0.3)
		var off := Vector2(cos(ang), sin(ang)) * radius * randf_range(0.2, 0.75)
		var sz := size * randf_range(0.7, 1.3)
		var s := sprite(layer, "smoke_puff", center + off, Vector2(sz, sz), tint, additive, randf() * TAU)
		s.scale = Vector2(0.45, 0.45)
		s.modulate.a = 0.0
		var dur := life * randf_range(0.8, 1.15)
		var tw := s.create_tween()
		tw.set_parallel(true)
		tw.tween_property(s, "modulate:a", tint.a, 0.10)
		tw.tween_property(s, "modulate:a", 0.0, dur * 0.6).set_delay(dur * 0.4)
		tw.tween_property(s, "scale", Vector2(1.3, 1.3), dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(s, "position", s.position + Vector2(randf_range(-14, 14), -rise), dur)
		tw.tween_property(s, "rotation", s.rotation + randf_range(-0.8, 0.8), dur)
		tw.chain().tween_callback(s.queue_free)


## 水墨泼溅：一张墨斑从小炸开并淡出
static func ink(layer: Control, center: Vector2, size: float, tint: Color,
		dur: float = 0.5, additive: bool = true, rot: float = 0.0) -> void:
	if texture("ink_splash") == null:
		return
	var s := sprite(layer, "ink_splash", center, Vector2(size, size), tint, additive, rot)
	s.scale = Vector2(0.35, 0.35)
	s.modulate.a = 0.0
	var tw := s.create_tween()
	tw.set_parallel(true)
	tw.tween_property(s, "scale", Vector2(1.12, 1.12), dur * 0.45) \
		.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_property(s, "modulate:a", tint.a, dur * 0.12)
	tw.tween_property(s, "modulate:a", 0.0, dur * 0.6).set_delay(dur * 0.4)
	tw.tween_property(s, "rotation", rot + randf_range(-0.25, 0.25), dur)
	tw.chain().tween_callback(s.queue_free)
