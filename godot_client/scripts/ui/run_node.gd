## 征途地图上的一个「战徽」节点。
##
## 为什么不再把整张战役卡堆进拓扑图：Slay the Spire、Hades、Darkest Dungeon
## 这类地图都是用「小徽记 + 有厚度的路径」表达分支，一屏看得到整条路；
## 卡片塞进去就只剩一堆长条叠着，读不出前置与并列。
## 所以这里只画一枚圆战徽（铜环 + 类型色内圈 + 图标），关名压在小字一行，
## 点开才在弹窗里展开那张带插画的大战役卡。
class_name RunNode
extends Control

signal tapped(node_data: Dictionary)

# 一局有 10 层，横屏 1600 宽要一屏看完整条路（含首领），
# 每个战徽就不能太胖：环 26、格 92，整条 1244 宽，留得下边距
const RING_R := 28.0
const CY := 33.0
const W := 98.0
const H := 100.0

var data: Dictionary = {}
var state: String = "locked"
var accent: Color = Color("#8f2c21")
var icon: String = "sword"
var caption: String = ""

var _glyph: Control
var _caption: Label
var _pulse := 0.0


func setup(node_data: Dictionary, node_state: String, accent_color: Color,
		icon_kind: String, caption_text: String) -> void:
	data = node_data
	state = node_state
	accent = accent_color
	icon = icon_kind
	caption = caption_text

	custom_minimum_size = Vector2(W, H)
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	tooltip_text = caption

	_glyph = UI.IconGlyph.new()
	_glyph.kind = icon
	# 关掉 auto_fill：它会在 _ready 里铺满父级，把这里给的定位覆盖掉，图标就跑到圆环外面
	_glyph.auto_fill = false
	_glyph.glyph_px = 32
	_glyph.color = _icon_color()
	_glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glyph.position = Vector2(W * 0.5 - 20.0, CY - 20.0)
	_glyph.size = Vector2(40, 40)
	add_child(_glyph)

	_caption = UI.label(caption, UI.FS_SMALL, _caption_color(),
			HORIZONTAL_ALIGNMENT_CENTER)
	_caption.clip_text = true
	_caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_caption.position = Vector2(0, CY + RING_R + 3.0)
	_caption.size = Vector2(W, 18)
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_caption.add_theme_constant_override("outline_size", 4)
	_caption.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	add_child(_caption)

	set_process(state == "available")
	queue_redraw()


func _process(delta: float) -> void:
	_pulse = fmod(_pulse + delta * 1.6, TAU)
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	var hit := false
	if event is InputEventScreenTouch:
		hit = event.pressed
	elif event is InputEventMouseButton:
		hit = event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	if hit:
		accept_event()
		tapped.emit(data)


# 路径端点直接取圆环的上下切点，弧线就不会浮在卡片外面
func top_anchor() -> Vector2:
	return get_global_position() + Vector2(size.x * 0.5, CY - RING_R)


func bottom_anchor() -> Vector2:
	return get_global_position() + Vector2(size.x * 0.5, CY + RING_R)


func left_anchor() -> Vector2:
	return get_global_position() + Vector2(size.x * 0.5 - RING_R, CY)


func right_anchor() -> Vector2:
	return get_global_position() + Vector2(size.x * 0.5 + RING_R, CY)


func _ring_color() -> Color:
	match state:
		"cleared":
			return Color(UI.GOLD, 0.92)
		"available":
			return Color(UI.GOLD_BRIGHT, 0.98)
		"missed":
			return Color(0.44, 0.42, 0.38, 0.55)
		_:
			return Color(0.50, 0.46, 0.40, 0.42)


func _icon_color() -> Color:
	match state:
		"cleared":
			return Color(UI.GOLD_BRIGHT, 0.95)
		"available":
			return Color(UI.GOLD_BRIGHT, 1.0)
		"missed":
			return Color(0.55, 0.52, 0.46, 0.45)
		_:
			return Color(0.60, 0.56, 0.48, 0.5)


func _caption_color() -> Color:
	match state:
		"cleared", "available":
			return Color(UI.GOLD_BRIGHT, 0.95)
		_:
			return Color(UI.TEXT_DIM, 0.55)


func _is_boss() -> bool:
	return str(data.get("type", "")) == "boss"


func _draw() -> void:
	var c := Vector2(size.x * 0.5, CY)
	if _is_boss():
		# 关底不跟普通战斗长得一样：外圈再套一层暗红重环，环上两道短刺
		draw_circle(c, RING_R + 9.0, Color(0.34, 0.06, 0.04, 0.55))
		draw_arc(c, RING_R + 6.0, 0.0, TAU, 64, Color(0.62, 0.16, 0.10, 0.9), 3.2, true)
		for k in 4:
			var a := TAU * float(k) / 4.0 + PI * 0.25
			var p0 := c + Vector2(cos(a), sin(a)) * (RING_R + 7.0)
			var p1 := c + Vector2(cos(a), sin(a)) * (RING_R + 13.0)
			draw_line(p0, p1, Color(0.72, 0.20, 0.12, 0.85), 2.4)
	var disc := Color(0.055, 0.048, 0.038, 0.96)
	if state == "missed":
		disc = Color(0.06, 0.058, 0.054, 0.8)

	# 可走节点：一圈很慢的呼吸光，玩家一眼就能看到「下一步在这里」
	if state == "available":
		var glow := 0.30 + 0.22 * sin(_pulse)
		draw_circle(c, RING_R + 13.0, Color(UI.GOLD_BRIGHT, 0.055 * glow))
		draw_circle(c, RING_R + 6.0, Color(UI.GOLD_BRIGHT, 0.075 * glow))

	# 底盘：外深内浅两道，做出铜环的厚度
	draw_circle(c + Vector2(0, 1.5), RING_R + 3.5, Color(0, 0, 0, 0.5))
	draw_circle(c, RING_R + 2.0, Color(0.16, 0.14, 0.11, 0.95))
	draw_circle(c, RING_R, disc)

	# 内圈薄雾 + 类型色内环：战斗朱红 / 补给青玉 / 集市青铜金，颜色就是分类
	var tint := 0.16 if state != "locked" and state != "missed" else 0.06
	draw_circle(c, RING_R - 2.0, Color(accent, tint))
	draw_circle(c + Vector2(0, -RING_R * 0.28), RING_R * 0.62,
			Color(1.0, 0.94, 0.82, 0.04 if state == "locked" else 0.085))
	draw_arc(c, RING_R - 3.5, 0.0, TAU, 48,
			Color(accent, 0.55 if state != "locked" and state != "missed" else 0.28), 1.6, true)
	# 主环 + 顶部高光，让圆看起来是实心金属而不是描边圆
	draw_arc(c, RING_R, 0.0, TAU, 64, _ring_color(), 2.6, true)
	draw_arc(c, RING_R - 0.6, PI * 1.08, PI * 1.62, 20,
			Color(1.0, 0.93, 0.76, 0.55 if state != "locked" else 0.18), 1.4, true)

	if state == "cleared":
		# 已通关：右下角一枚小勾
		var k := c + Vector2(RING_R * 0.62, RING_R * 0.62)
		draw_line(k + Vector2(-4.5, 0.5), k + Vector2(-1.0, 4.0),
				Color(UI.JADE, 0.95), 2.0)
		draw_line(k + Vector2(-1.0, 4.0), k + Vector2(5.0, -4.5),
				Color(UI.JADE, 0.95), 2.0)
	elif state == "locked":
		# 未解锁：一枚小锁扣，压在圆的下沿
		var p := c + Vector2(0, RING_R * 0.55)
		draw_rect(Rect2(p + Vector2(-4, -2), Vector2(8, 6)), Color(0.35, 0.32, 0.28, 0.8))
		draw_arc(p + Vector2(0, -2), 3.0, PI, TAU, 10, Color(0.35, 0.32, 0.28, 0.8), 1.4)