## 菜单行：图标 + 文字，命中区整行。
##
## 图标不走 Button.icon（那只能吃位图），改成左侧一个自绘的子节点，
## 由 IconPainter 现场描线，悬停时跟着文字一起提亮。
class_name MenuRow
extends Button

var icon_kind := ""

var _glyph: Control = null
var _icon_color := Color(0, 0, 0, 0)


class _Glyph extends Control:
	var kind := ""
	var tint := Color(1, 1, 1, 1)

	func _draw() -> void:
		SilkIcon.draw(self, kind, Rect2(Vector2.ZERO, size), tint)


func _init(kind: String = "", label_text: String = "", font_size: int = 15) -> void:
	icon_kind = kind
	text = label_text
	alignment = HORIZONTAL_ALIGNMENT_LEFT
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	custom_minimum_size = Vector2(0, UI.touch_min_h(44))
	clip_text = false

	add_theme_font_size_override("font_size", font_size)
	add_theme_color_override("font_color", UI.TEXT_DIM)
	add_theme_color_override("font_hover_color", UI.TEXT)
	add_theme_color_override("font_pressed_color", UI.GOLD)

	var normal := UI.row_style(Color(0, 0, 0, 0))
	normal.content_margin_left = 50
	normal.content_margin_right = 10
	add_theme_stylebox_override("normal", normal)
	var hover := UI.row_style(Color(UI.GOLD, 0.10))
	hover.content_margin_left = 50
	hover.content_margin_right = 10
	add_theme_stylebox_override("hover", hover)
	var pressed := UI.row_style(Color(UI.GOLD, 0.20))
	pressed.content_margin_left = 50
	pressed.content_margin_right = 10
	add_theme_stylebox_override("pressed", pressed)
	add_theme_stylebox_override("disabled", normal)
	add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	UI.wire_click(self)
	_glyph = _Glyph.new()
	_glyph.kind = kind
	_glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_glyph)
	_icon_color = UI.GOLD_DIM
	_glyph.tint = _icon_color
	resized.connect(_place_glyph)
	mouse_entered.connect(_set_hover.bind(true))
	mouse_exited.connect(_set_hover.bind(false))
	_place_glyph()


func _place_glyph() -> void:
	if _glyph == null:
		return
	var side := 26.0
	_glyph.position = Vector2(13, (size.y - side) * 0.5)
	_glyph.size = Vector2(side, side)


func _set_hover(on: bool) -> void:
	_icon_color = UI.GOLD if on else UI.GOLD_DIM
	if _glyph != null:
		_glyph.tint = _icon_color
		_glyph.queue_redraw()