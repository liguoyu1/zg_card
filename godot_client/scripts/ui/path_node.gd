## 征途路径图上的单个节点：一个圆形标记 + 标题。
##
## 圆形里的图形全部手绘，不依赖字体里的 emoji/符号字形——11 种语言的构建里
## 任何一处缺字都会变成豆腐块，而自绘的剑/星/十字/金币在任何字体下都一样。
class_name PathNode
extends VBoxContainer

signal tapped(node: Dictionary)

const DIAMETER := 56.0

var node: Dictionary = {}
var enabled: bool = true
var selected: bool = false
var _circle: Circle
var _title: Label


func setup(data: Dictionary, can_enter: bool, is_current: bool) -> void:
	node = data
	enabled = can_enter
	selected = is_current
	_circle.color = _color_for(str(data.get("type", "battle")))
	_circle.node_type = str(data.get("type", "battle"))
	_circle.enabled = can_enter
	_circle.selected = is_current
	_circle.queue_redraw()
	_title.text = str(data.get("title", ""))
	if is_current:
		_title.add_theme_color_override("font_color", UI.GOLD)
	elif can_enter:
		_title.add_theme_color_override("font_color", UI.TEXT)
	else:
		_title.add_theme_color_override("font_color", Color(UI.TEXT_DIM, 0.6))
	_title.add_theme_font_size_override("font_size", UI.FS_TINY)


func _init() -> void:
	add_theme_constant_override("separation", 4)
	alignment = BoxContainer.ALIGNMENT_CENTER
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER

	_circle = Circle.new()
	_circle.custom_minimum_size = Vector2(DIAMETER, DIAMETER)
	_circle.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_circle.gui_input.connect(_on_circle_input)
	_circle.mouse_entered.connect(func() -> void:
		if enabled:
			_circle.hovered = true
			_circle.queue_redraw())
	_circle.mouse_exited.connect(func() -> void:
		_circle.hovered = false
		_circle.queue_redraw())
	add_child(_circle)

	_title = UI.label("", UI.FS_TINY, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER)
	_title.custom_minimum_size = Vector2(78, 0)
	_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	_title.clip_text = true
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_title)


func _on_circle_input(ev: InputEvent) -> void:
	if not enabled:
		return
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		tapped.emit(node)


func _color_for(type: String) -> Color:
	match type:
		RogueliteRun.TYPE_BOSS:
			return Color("#ff4500")
		RogueliteRun.TYPE_REST:
			return Color("#27ae60")
		RogueliteRun.TYPE_SHOP:
			return Color("#8e44ad")
		_:
			return Color("#c0392b")


## 圆盘本体：底色渐变用两层同心圆近似，中央图形按节点类型手绘
class Circle extends Control:
	var color: Color = Color("#c0392b")
	var node_type: String = "battle"
	var enabled: bool = true
	var selected: bool = false
	var hovered: bool = false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 3.0
		if enabled:
			var base := color if hovered else color.darkened(0.12)
			draw_circle(c, r, Color(base, 0.92))
			draw_circle(c + Vector2(0, -r * 0.28), r * 0.62, Color(base.lightened(0.22), 0.35))
			draw_arc(c, r, 0, TAU, 48, Color(base.lightened(0.45), 0.9), 1.6)
		else:
			draw_circle(c, r, Color(0.45, 0.48, 0.52, 0.13))
			draw_arc(c, r, 0, TAU, 48, Color(0.55, 0.58, 0.62, 0.28), 1.6)
		if selected:
			draw_arc(c, r + 3.0, 0, TAU, 48, UI.GOLD, 2.4)
		_draw_glyph(c, r, Color(1, 1, 1, 0.95) if enabled else Color(0.7, 0.72, 0.75, 0.55))

	func _draw_glyph(c: Vector2, r: float, ink: Color) -> void:
		var s := r * 0.52
		match node_type:
			RogueliteRun.TYPE_BOSS:
				# 五角星
				var pts := PackedVector2Array()
				for i in 10:
					var ang := -PI / 2.0 + i * PI / 5.0
					var rad := s * (1.0 if i % 2 == 0 else 0.44)
					pts.append(c + Vector2(cos(ang), sin(ang)) * rad)
				draw_colored_polygon(pts, ink)
			RogueliteRun.TYPE_REST:
				# 十字（休息/治疗）
				var w := s * 0.42
				draw_rect(Rect2(c + Vector2(-w * 0.5, -s), Vector2(w, s * 2.0)), ink)
				draw_rect(Rect2(c + Vector2(-s, -w * 0.5), Vector2(s * 2.0, w)), ink)
			RogueliteRun.TYPE_SHOP:
				# 金币：圆盘 + 中缝
				draw_circle(c, s * 0.82, ink)
				draw_line(c + Vector2(0, -s * 0.5), c + Vector2(0, s * 0.5), color.darkened(0.45), 2.0)
			_:
				# 双剑交叉
				var d := Vector2(s, s) * 0.82
				draw_line(c - d, c + d, ink, 3.0)
				draw_line(c + Vector2(-d.x, d.y), c + Vector2(d.x, -d.y), ink, 3.0)