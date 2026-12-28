## 冒险关卡卡：一张带插画、关卡名、一句话说明、敌将、难度与奖励的横向大卡。
##
## 为什么不再用「圆点 + 12px 标题」：那一版在 390 宽的真机上只剩一排小圆点，
## 玩家看不出这一关打谁、给什么、难不难，整页像调试面板。
## 这一版把每一关当一张「战役卡」来做：
##   · 背景：章节主视觉（由 tools/regen_chapter_art.py 本地生成）
##   · 右侧：敌方主将的透明底立绘（直接取 heroes_cut，和主页立绘同一套素材）
##   · 左下：关卡号 / 关卡名 / 说明 / 敌将 / 难度 / 金币与奖励卡
##   · 右下：状态牌（可挑战 / 当前 / 已通关 / 未解锁）
##
## 两种密度：
##   standard —— 章节关卡列表，高 156（横屏宽屏下两列）
##   compact  —— 征途路径里的节点，高 104，说明压到一行
class_name LevelCard
extends Control

signal activated(card: LevelCard)

const H_STD := 156.0
const H_COMPACT := 104.0
## 征途地图节点：不横贯整屏，宽度由外部给（同层并排时窄一点），高度介于两档之间
const H_MAP := 132.0
const FIG_STD := 132.0
const FIG_COMPACT := 58.0
const FIG_MAP := 92.0
const RADIUS := 10.0

var id: String = ""
var state: String = "available"
var compact: bool = false
var map_mode: bool = false
var boss: bool = false
var lock_hint: String = ""
var difficulty: int = -1
## 节点类型色：战斗 / 补给 / 集市 / 首领各一色，左边一条竖色条 + 标题前的小牌都用它
var accent: Color = Color(0, 0, 0, 0)

var _art: TextureRect
var _tint: ColorRect
var _scrim_h: TextureRect
var _scrim_v: TextureRect
var _figure: TextureRect
var _frame: Panel
var _text_host: Control
var _col: VBoxContainer
var _title: Label
var _desc: Label
var _badge: Label
var _chips: HBoxContainer
var _pill: PanelContainer
var _pill_label: Label
var _hero_w := FIG_STD

var _hover := false
var _scale_tween: Tween


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	focus_mode = Control.FOCUS_NONE
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))
	resized.connect(_sync_masks)


# ── 构建 ───────────────────────────────────────────────────

func setup(data: Dictionary) -> void:
	id = str(data.get("id", ""))
	state = str(data.get("state", "available"))
	compact = bool(data.get("compact", false))
	boss = bool(data.get("boss", false))
	lock_hint = str(data.get("lock_hint", ""))
	difficulty = int(data.get("difficulty", -1))
	accent = data.get("accent", Color(0, 0, 0, 0))
	var jade := bool(data.get("jade", false))
	map_mode = bool(data.get("map", false))
	var tight := compact or map_mode

	custom_minimum_size = Vector2(custom_minimum_size.x,
			H_COMPACT if compact else (H_MAP if map_mode else H_STD))
	size_flags_horizontal = Control.SIZE_EXPAND_FILL \
			if not map_mode else Control.SIZE_SHRINK_CENTER
	_hero_w = FIG_COMPACT if compact else (FIG_MAP if map_mode else FIG_STD)

	_art = TextureRect.new()
	_art.texture = _focused_art(data.get("art") as Texture2D,
			float(data.get("art_focus", 0.5)))
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_art)
	_round_clip(_art)

	_tint = ColorRect.new()
	_tint.color = Color(0.06, 0.05, 0.04, 0.38)
	if jade:
		# 玉牌：底图压成青玉色，再叠一层青玉薄雾，跟战斗插画卡拉开材质
		_art.modulate = Color(0.52, 0.82, 0.78)
	_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_tint)

	# 左侧压暗要「够黑但不吃图」：0.895 起步、到 0.55 就掉到 0.36，
	# 这样正文读得清，插画在中间三分之一还能看见
	_scrim_h = _gradient(Color(0.055, 0.045, 0.03, 0.895), Color(0.055, 0.045, 0.03, 0.36),
			0.55, true)
	add_child(_scrim_h)
	# 下沿压暗必须是「上透明→下压暗」：早前写成了中间压暗、上下都透明，
	# 横屏宽卡上就出现一条横贯卡面中线的黑带，看着像两张卡拼起来
	_scrim_v = _gradient(Color(0, 0, 0, 0), Color(0.04, 0.03, 0.02, 0.72), 0.55, false, true)
	add_child(_scrim_v)

	if accent.a > 0.0:
		var bar := ColorRect.new()
		bar.color = accent
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.anchor_right = 0.0
		bar.anchor_bottom = 1.0
		bar.offset_right = 4.0 if compact else 5.0
		add_child(bar)

	if data.get("figure") != null:
		_figure = TextureRect.new()
		_figure.texture = data.get("figure") as Texture2D
		_figure.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_figure.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_figure.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_figure.anchor_left = 1.0
		_figure.anchor_right = 1.0
		_figure.anchor_top = 0.0
		_figure.anchor_bottom = 1.0
		_figure.offset_left = -(_hero_w + 10.0)
		_figure.offset_right = -6.0
		_figure.offset_top = -10.0 if not compact else -6.0
		_figure.offset_bottom = 8.0
		# 立绘压暗一点，让标题和说明读得清；boss 保留全亮做视觉焦点
		_figure.modulate = Color(1, 1, 1, 1) if boss else Color(0.92, 0.9, 0.86, 0.92)
		add_child(_figure)

	# 休整 / 集市这类补给节点没有敌将立绘，用一枚大图标占住右侧，
	# 不然卡片右半边是一块空插画，看着像素材没加载出来
	var glyph_kind := str(data.get("glyph", ""))
	if glyph_kind != "" and _figure == null:
		var g := UI.IconGlyph.new()
		g.kind = glyph_kind
		g.glyph_px = 38 if tight else 54
		g.color = Color(accent if accent.a > 0.0 else UI.GOLD, 0.42)
		g.mouse_filter = Control.MOUSE_FILTER_IGNORE
		g.anchor_left = 1.0
		g.anchor_right = 1.0
		g.anchor_top = 0.5
		g.anchor_bottom = 0.5
		g.offset_left = -78.0
		g.offset_right = -18.0
		g.offset_top = -40.0
		g.offset_bottom = 40.0
		add_child(g)

	_text_host = Control.new()
	_text_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_text_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_text_host)

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var pad_l := 16 if tight else 20
	var pad_t := 10 if tight else 14
	margin.add_theme_constant_override("margin_left", pad_l)
	margin.add_theme_constant_override("margin_top", pad_t)
	margin.add_theme_constant_override("margin_bottom", 10 if tight else 14)
	margin.add_theme_constant_override("margin_right",
			int(_hero_w) + (18 if map_mode else (24 if compact else 34)))
	_text_host.add_child(margin)

	_col = UI.vbox(3 if tight else 4)
	margin.add_child(_col)

	var head := UI.hbox(8)
	_col.add_child(head)
	_badge = UI.label(str(data.get("badge", "")), UI.FS_TINY,
			UI.GOLD_BRIGHT if boss else UI.GOLD_DIM)
	_badge.add_theme_constant_override("outline_size", 4)
	_badge.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	head.add_child(_badge)

	var tag := str(data.get("tag", ""))
	if tag != "" and accent.a > 0.0:
		var plate := PanelContainer.new()
		plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		plate.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		plate.add_theme_stylebox_override("panel",
				UI.stylebox(accent, 2, Color(0, 0, 0, 0.30), 1, 3))
		var tl := UI.label(tag, 10, Color("#141110"))
		tl.add_theme_font_size_override("font_size", 10)
		plate.add_child(tl)
		head.add_child(plate)

	_title = UI.label(str(data.get("title", "")), UI.FS_SMALL if tight else UI.FS_H3,
			UI.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_LEFT)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.clip_text = true
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title.add_theme_constant_override("outline_size", 5)
	_title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	head.add_child(_title)

	if boss:
		head.add_child(_boss_tag())

	_desc = UI.label(str(data.get("desc", "")), UI.FS_TINY if tight else UI.FS_SMALL,
			Color(UI.TEXT_DIM, 0.94), HORIZONTAL_ALIGNMENT_LEFT)
	_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc.max_lines_visible = 1 if compact else 2
	_desc.add_theme_constant_override("outline_size", 4)
	_desc.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_col.add_child(_desc)

	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_col.add_child(spacer)

	_chips = UI.hbox(9 if tight else 13)
	_col.add_child(_chips)
	var chip_list: Array = data.get("chips", [])
	var shown := 2 if compact else 3
	for i in mini(chip_list.size(), shown):
		_chips.add_child(_chip(chip_list[i]))
	if difficulty >= 0:
		_chips.add_child(_pips(difficulty))

	_frame = Panel.new()
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_frame)

	# 详情弹窗里已经有「开战」按钮，卡片自身的状态牌就不再挂一颗假按钮
	if not bool(data.get("hide_action", false)):
		_build_state(str(data.get("action", "")))
	_refresh_frame()
	_apply_state()
	_sync_masks()


func _build_state(action: String) -> void:
	var label := action
	var col := UI.JADE
	var ink := UI.INK
	match state:
		"cleared":
			label = label if label != "" else Locale.t("adventure.cleared", {}, "Cleared")
			col = UI.JADE
			ink = Color("#12201c")
		"current":
			label = label if label != "" else Locale.t("roguelite.current", {}, "Current")
			col = UI.GOLD_BRIGHT
			ink = UI.INK
		"locked":
			label = lock_hint
			col = Color("#6b6560")
			ink = Color("#131110")
		"missed":
			label = label if label != "" else Locale.t("roguelite.missed", {}, "Passed")
			col = Color("#5d5852")
			ink = Color("#141110")
		_:
			label = label if label != "" else Locale.t("adventure.challenge", {}, "Challenge")
			col = UI.GOLD
			ink = UI.INK
	if label == "":
		return

	_pill = PanelContainer.new()
	_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pill.add_theme_stylebox_override("panel", UI.stylebox(col, UI.R_PILL, Color(0, 0, 0, 0), 0,
			6 if compact else 8))
	_pill.anchor_left = 1.0
	_pill.anchor_right = 1.0
	_pill.anchor_top = 1.0
	_pill.anchor_bottom = 1.0
	_pill.offset_right = -(10 if compact else 14)
	_pill.offset_bottom = -(8 if compact else 12)
	_pill.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_pill.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_pill)

	var row := UI.hbox(4)
	_pill.add_child(row)
	if state == "locked":
		var lock := UI.IconGlyph.new()
		lock.kind = "lock"
		lock.glyph_px = 11 if compact else 13
		lock.color = ink
		lock.custom_minimum_size = Vector2(13, 13)
		lock.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(lock)
	elif state == "cleared":
		var tick := UI.IconGlyph.new()
		tick.kind = "check"
		tick.glyph_px = 11 if compact else 13
		tick.color = ink
		tick.custom_minimum_size = Vector2(13, 13)
		tick.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(tick)
	_pill_label = UI.label(label, UI.FS_TINY, ink, HORIZONTAL_ALIGNMENT_CENTER)
	row.add_child(_pill_label)


func _chip(data: Dictionary) -> Control:
	var row := UI.hbox(4)
	row.alignment = BoxContainer.ALIGNMENT_BEGIN
	var kind := str(data.get("icon", ""))
	var col: Color = data.get("color", UI.TEXT_DIM)
	if kind != "":
		var host := Control.new()
		host.mouse_filter = Control.MOUSE_FILTER_IGNORE
		host.custom_minimum_size = Vector2(13, 13)
		host.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(host)
		var g := UI.IconGlyph.new()
		g.kind = kind
		g.glyph_px = 12
		g.color = col
		host.add_child(g)
	var txt := str(data.get("text", ""))
	var l := UI.label(txt, UI.FS_TINY, col)
	l.clip_text = true
	l.add_theme_constant_override("outline_size", 3)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	# clip_text 会让 Label 的最小宽度变成 0，普通 HBox 按最小宽度排版 →
	# 文字直接被裁成空白（真机上只剩图标）。这里先把真实文本宽度钉成最小宽度。
	var f := l.get_theme_font("font")
	var fs := l.get_theme_font_size("font_size")
	if f != null:
		l.custom_minimum_size.x = f.get_string_size(
				txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 1.0
	row.add_child(l)
	return row


## 难度：四枚菱形，点亮到当前档位（difficulty 0..3）
func _pips(level: int) -> Control:
	var host := Control.new()
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.custom_minimum_size = Vector2(38, 13)
	host.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var p := Pips.new()
	p.level = level
	host.add_child(p)
	return host


func _boss_tag() -> Control:
	var plate := PanelContainer.new()
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_theme_stylebox_override("panel",
			UI.stylebox(UI.CRIMSON, 3, Color(0, 0, 0, 0.35), 1, 3))
	plate.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var l := UI.label(Locale.t("adventure.boss", {}, "BOSS"), UI.FS_TINY, Color("#1a1010"))
	l.add_theme_font_size_override("font_size", 10)
	plate.add_child(l)
	return plate


# ── 视觉状态 ───────────────────────────────────────────────

func _apply_state() -> void:
	if state == "locked":
		modulate = Color(0.72, 0.73, 0.75)
		_tint.color = Color(0.03, 0.03, 0.03, 0.55)
		mouse_default_cursor_shape = Control.CURSOR_ARROW
	else:
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if state == "cleared":
		_tint.color = Color(0.06, 0.05, 0.04, 0.46)
	if state == "missed":
		modulate = Color(0.66, 0.66, 0.66)
		_tint.color = Color(0.03, 0.03, 0.03, 0.55)
		mouse_default_cursor_shape = Control.CURSOR_ARROW
	if compact:
		_title.add_theme_font_size_override("font_size", UI.FS_SMALL)


func _refresh_frame() -> void:
	if _frame == null:
		return
	var border := Color(UI.HAIRLINE, 0.85)
	var w := 1
	var bg := Color(0.09, 0.075, 0.055, 0.55)
	match state:
		"current":
			border = UI.GOLD
			w = 2
		"cleared":
			border = Color(UI.JADE, 0.55)
		"locked":
			border = Color(0.42, 0.43, 0.45, 0.5)
		"missed":
			border = Color(0.36, 0.35, 0.33, 0.55)
		_:
			# 可进入的节点保持描金（金色=能点），类型只由左侧色条和小牌表达；
			# 早前把描边也刷成类型色，整页战斗节点全是红框，像在报错
			border = Color(UI.GOLD_DIM, 0.62)
	if _hover and state != "locked":
		border = UI.GOLD_BRIGHT
		w = maxi(w, 2)
	_frame.add_theme_stylebox_override("panel",
			UI.stylebox(bg, int(RADIUS), border, w, 0))


func _on_hover(on: bool) -> void:
	if _hover == on:
		return
	_hover = on
	_refresh_frame()
	if state != "locked" and _figure != null:
		var t := create_tween()
		t.tween_property(_figure, "modulate:a", 1.0 if on else (0.92 if not boss else 1.0),
				UI.motion_duration(UI.MOTION_TAP))


# ── 输入 ───────────────────────────────────────────────────

func _gui_input(event: InputEvent) -> void:
	if state == "locked" or state == "missed":
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_scale_to(0.985)
		else:
			_scale_to(1.0)
			if Rect2(Vector2.ZERO, size).has_point(event.position):
				Audio.play_sfx("tap", 0.02)
				activated.emit(self)
	elif event is InputEventScreenTouch:
		# 触屏没有 hover，按下直接缩小一点做反馈
		_scale_to(0.985 if event.pressed else 1.0)
		if not event.pressed:
			Audio.play_sfx("tap", 0.02)
			activated.emit(self)


func _scale_to(v: float) -> void:
	pivot_offset = size * 0.5
	if _scale_tween != null and _scale_tween.is_valid():
		_scale_tween.kill()
	_scale_tween = create_tween()
	_scale_tween.tween_property(self, "scale", Vector2(v, v),
			UI.motion_duration(UI.MOTION_TAP)).set_trans(Tween.TRANS_QUAD)


# ── 圆角裁切 / 主视觉取景 ───────────────────────────────────

func _sync_masks() -> void:
	for node in [_art, _scrim_h, _scrim_v]:
		if node == null:
			continue
		var mat := node.material as ShaderMaterial
		if mat != null:
			mat.set_shader_parameter("box", size)


## 章节主视觉按关卡序号取不同的一段：同一章 10 关共用一张图，构图不能一模一样。
## 用 AtlasTexture 裁切而不是拉大贴图——拉大会把圆角遮罩推到可视区外面。
static func _focused_art(src: Texture2D, focus: float) -> Texture2D:
	if src == null:
		return null
	var sz := src.get_size()
	if sz.x < 64.0:
		return src
	var w := sz.x * 0.7
	var x := clampf(focus, 0.0, 1.0) * (sz.x - w)
	var at := AtlasTexture.new()
	at.atlas = src
	at.region = Rect2(x, 0, w, sz.y)
	at.filter_clip = true
	return at


const ROUND_SHADER := """
shader_type canvas_item;
uniform float radius = 10.0;
uniform vec2 box = vec2(200.0, 150.0);
void fragment() {
	vec2 p = UV * box;
	vec2 h = box * 0.5;
	vec2 d = abs(p - h) - (h - vec2(radius));
	float dist = length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0) - radius;
	float a = 1.0 - smoothstep(-1.2, 1.2, dist);
	COLOR.a *= a;
}
"""

static var _round_shader_res: Shader = null


func _round_clip(node: TextureRect) -> void:
	apply_round_mask(node, RADIUS)
	node.resized.connect(func() -> void:
		var mat := node.material as ShaderMaterial
		if mat != null:
			mat.set_shader_parameter("box", node.size))


## 给任意 TextureRect 套一层圆角裁切（章节横幅也复用它，保证边角一致）
static func apply_round_mask(node: TextureRect, radius: float = RADIUS) -> void:
	if _round_shader_res == null:
		_round_shader_res = Shader.new()
		_round_shader_res.code = ROUND_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = _round_shader_res
	mat.set_shader_parameter("radius", radius)
	mat.set_shader_parameter("box", node.size)
	node.material = mat


func _gradient(from: Color, to: Color, stop: float, horizontal: bool,
		hold_end: bool = false) -> TextureRect:
	var grad := Gradient.new()
	# hold_end=true 时末段保持 to 色（下沿压暗），否则渐隐到全透明（左沿压暗）
	var tail := to if hold_end else Color(to.r, to.g, to.b, 0.0)
	grad.colors = PackedColorArray([from, to, tail])
	grad.offsets = PackedFloat32Array([0.0, stop, 1.0])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 128
	tex.height = 8
	tex.fill_from = Vector2(0, 0.5) if horizontal else Vector2(0.5, 0)
	tex.fill_to = Vector2(1, 0.5) if horizontal else Vector2(0.5, 1)
	var tr := TextureRect.new()
	tr.texture = tex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return tr


## 难度菱形
class Pips extends Control:
	var level: int = 0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _draw() -> void:
		var cy := size.y * 0.5
		var r := 4.0
		for i in 4:
			var cx := 5.0 + i * 9.0
			var pts := PackedVector2Array([
				Vector2(cx, cy - r), Vector2(cx + r, cy),
				Vector2(cx, cy + r), Vector2(cx - r, cy)])
			if i <= level:
				var col := UI.GOLD
				if level >= 3:
					col = UI.CRIMSON
				elif level == 2:
					col = UI.GOLD_BRIGHT
				draw_colored_polygon(pts, col)
			else:
				draw_polyline(PackedVector2Array([
					pts[0], pts[1], pts[2], pts[3], pts[0]]),
					Color(UI.TEXT_DIM, 0.35), 1.0)