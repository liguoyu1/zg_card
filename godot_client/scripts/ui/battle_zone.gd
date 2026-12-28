## 战斗页战场区（上下两片）：高度只认 _layout_rows 分配的值。
## PanelContainer 默认会把子卡的最小高度传导给父 VBox，牌一多就把底部
## 「结束回合」顶出 720p 视口；这里只上报 custom_minimum_size.y 并裁剪超出部分。
extends PanelContainer

func _ready() -> void:
	clip_contents = true

func _get_minimum_size() -> Vector2:
	return Vector2(0, maxf(custom_minimum_size.y, 24.0))
