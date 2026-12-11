## 完成度圆环：背景暗环 + 金色进度弧 + 中心百分比。
##
## 用自绘而不是贴图，是为了任意尺寸都不糊；也不依赖 ProgressBar 的皮肤，
## 因为九宫格皮肤画出来是直角条，做不出「环」。
class_name ProgressRing
extends Control

var value: float = 0.0
var ring_color: Color = UI.GOLD
var track_color: Color = Color(0, 0, 0, 0.45)
var thickness: float = 6.0
var label_size: int = 15


func set_value(v: float) -> void:
	value = clampf(v, 0.0, 1.0)
	queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5 - thickness
	draw_arc(c, r, 0, TAU, 64, track_color, thickness, true)
	if value > 0.001:
		draw_arc(c, r, -PI / 2.0, -PI / 2.0 + TAU * value, 64, ring_color, thickness, true)

	var font := UI.title_font()
	var text := "%d%%" % int(round(value * 100.0))
	var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, label_size)
	draw_string(font, c + Vector2(-text_size.x * 0.5, text_size.y * 0.32), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, label_size, UI.GOLD)