extends Node

## 商店弹层：点外面要关，点面板自身空白不能关。

func _ready() -> void:
	get_window().size = Vector2i(1080, 2400)
	await get_tree().process_frame
	var inst: Control = load("res://scenes/shop.tscn").instantiate()
	add_child(inst)
	for i in 4:
		await get_tree().process_frame
	inst.call("_make_overlay", "probe")
	for i in 3:
		await get_tree().process_frame
	var layer: Control = _top(inst)
	if layer == null:
		print("SHOP FAIL: 弹层没建出来")
		get_tree().quit(0)
		return
	var body: Control = layer.get_meta("body")
	var panel_pt: Vector2 = body.get_global_rect().position + Vector2(6, 6)
	_click(panel_pt)
	for i in 3:
		await get_tree().process_frame
	print("1 点面板内空白 仍打开=", _top(inst) != null)
	var vr: Rect2 = get_viewport().get_visible_rect()
	_click(Vector2(vr.position.x + 24, vr.position.y + 24))
	for i in 4:
		await get_tree().process_frame
	print("2 点弹层外 关闭=", "OK" if _top(inst) == null else "FAIL")
	get_tree().quit(0)


func _click(pos: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	ev.position = pos
	ev.global_position = pos
	get_viewport().push_input(ev, true)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = pos
	up.global_position = pos
	get_viewport().push_input(up, true)


func _top(inst: Node) -> Control:
	var found: Control = null
	for child in inst.get_children():
		if child is Control and (child as Control).z_index >= 100:
			found = child as Control
	return found
