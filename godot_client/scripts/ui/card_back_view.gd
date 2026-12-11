## 卡背组件：一个 Control，直接画 CardBackArt。
## 对手手牌（26×36）、商店（约 92×126）、卡组封面都能用同一份代码。
class_name CardBackView
extends Control

var back_id: String = CardBackDefs.DEFAULT_ID


func setup(id: String, sz: Vector2 = Vector2(26, 36)) -> void:
	back_id = id
	custom_minimum_size = sz
	size = sz
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()


func set_back(id: String) -> void:
	back_id = id
	queue_redraw()


func _draw() -> void:
	if size.x < 1.0 or size.y < 1.0:
		return
	CardBackArt.draw(self, Rect2(Vector2.ZERO, size), back_id)