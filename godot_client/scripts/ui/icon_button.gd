## 图标按钮：自绘线条图标 + 文字，整体居中。
##
## Button.icon 只吃位图，位图缩到这个尺寸就糊；这里把图标放进一个居中的 HBox，
## Button 自己只负责底与命中区，文字用一个 Label 叠上去。
class_name IconButton
extends Button

var icon_kind := ""
var label_node: Label = null

var _glyph: Control = null
var _base_color := Color(0.93, 0.9, 0.83, 1.0)
var _hot_color := Color(0.78, 0.64, 0.36, 1.0)


class _Glyph extends Control:
	var kind := ""
	var tint := Color(1, 1, 1, 1)

	func _draw() -> void:
		IconPainter.draw_icon(self, kind, Rect2(Vector2.ZERO, size), tint, 1.9)


func _init(kind: String = "", label_text: String = "", font_size: int = 19) -> void:
	icon_kind = kind
	text = ""
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	UI.wire_click(self)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(row)

	var side := float(font_size) + 7.0
	_glyph = _Glyph.new()
	_glyph.kind = kind
	_glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glyph.custom_minimum_size = Vector2(side, side)
	_glyph.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_glyph)

	label_node = Label.new()
	label_node.text = label_text
	label_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label_node.add_theme_font_override("font", UI.title_font())
	label_node.add_theme_font_size_override("font_size", font_size)
	row.add_child(label_node)

	mouse_entered.connect(_paint.bind(true))
	mouse_exited.connect(_paint.bind(false))
	_paint(false)


## 由调用方在设置完样式后调用，让文字颜色跟主色一致
func tint(color: Color, hover: Color = Color(0, 0, 0, 0)) -> IconButton:
	_base_color = color
	_hot_color = hover if hover.a > 0.0 else color
	_paint(false)
	return self


func _paint(on: bool) -> void:
	if label_node == null or _glyph == null:
		return
	var c: Color = _hot_color if on else _base_color
	label_node.add_theme_color_override("font_color", c)
	_glyph.tint = c
	_glyph.queue_redraw()