extends Node

## 真机视角复现「更多」菜单（手机竖屏 540×1200 设计单位）：
## 走 viewport 真实命中测试（push_input，局部坐标）验证四件事——
##   1) 点三点按钮能打开菜单
##   2) 每一行都在屏内（尤其最底下的「退出」）
##   3) 点菜单外任意位置就关掉
##   4) 点「退出」这一行能弹出确认框

const W := 1080
const H := 2400


func _ready() -> void:
	get_window().size = Vector2i(W, H)
	await get_tree().process_frame
	await get_tree().process_frame

	var inst: Control = load("res://scenes/main_menu.tscn").instantiate()
	add_child(inst)
	for i in 4:
		await get_tree().process_frame

	var vp := get_viewport()
	print("viewport=", vp.get_visible_rect().size)

	var more_btn: Button = _find_more(inst)
	if more_btn == null:
		print("RESULT FAIL: 找不到三点按钮")
		get_tree().quit(0)
		return
	var cen: Vector2 = more_btn.get_global_rect().get_center()
	_click(cen)
	for i in 3:
		await get_tree().process_frame
	var layer: Control = _overlay_of(inst)
	if layer == null:
		print("RESULT FAIL: 点三点后菜单没打开")
		get_tree().quit(0)
		return
	print("1 点三点开菜单: OK")

	var vr: Rect2 = vp.get_visible_rect()
	var exit_row: Button = null
	var out_of_screen := 0
	for b in _buttons_in(layer):
		var bb: Button = b
		var lb := _label_of(bb)
		var r: Rect2 = bb.get_global_rect()
		if r.position.y < vr.position.y or r.end.y > vr.end.y:
			out_of_screen += 1
			print("  行出界: “%s” %s" % [lb, str(r)])
		if lb.find("退出") >= 0 or lb.to_lower() == "exit":
			exit_row = bb
	print("2 出界行数=", out_of_screen, " 退出行=", "有" if exit_row != null else "没有")

	# 点面板内部空白（面板右侧、仍在面板矩形内）不该关掉菜单
	var box_rect: Rect2 = (layer.get_meta("box") as Control).get_global_rect()
	var panel_pt := Vector2(box_rect.end.x - 4, box_rect.position.y + 4)
	_click(panel_pt)
	for i in 3:
		await get_tree().process_frame
	print("3a 点面板自身空白后菜单仍在=", _overlay_of(inst) != null)

	_click(Vector2(vr.position.x + 24, vr.position.y + 24))
	for i in 4:
		await get_tree().process_frame
	print("3 点菜单外关闭: ", "OK" if _overlay_of(inst) == null else "FAIL")

	_click(cen)
	for i in 3:
		await get_tree().process_frame
	var layer2: Control = _overlay_of(inst)
	if layer2 == null:
		print("4 复开失败")
		get_tree().quit(0)
		return
	var row: Button = null
	for b in _buttons_in(layer2):
		var bb2: Button = b
		if _label_of(bb2).find("退出") >= 0:
			row = bb2
	if row == null:
		print("4 找不到退出行: FAIL")
		get_tree().quit(0)
		return
	_click(row.get_global_rect().get_center())
	for i in 4:
		await get_tree().process_frame
	var top: Control = _overlay_of(inst)
	var texts: Array = []
	if top != null:
		for b in _buttons_in(top):
			texts.append(_label_of(b))
	print("4 点退出行后的弹层按钮=", texts)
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


func _find_more(node: Node) -> Button:
	for child in node.get_children():
		if child is Button:
			for g in child.get_children():
				var k: Variant = g.get("kind")
				if k != null and str(k) == "more":
					return child as Button
		var r := _find_more(child)
		if r != null:
			return r
	return null


func _overlay_of(inst: Node) -> Control:
	var found: Control = null
	for child in inst.get_children():
		if child is Control and (child as Control).z_index >= 100:
			found = child as Control
	return found


func _buttons_in(node: Node) -> Array:
	var out := []
	for child in node.get_children():
		if child is Button:
			out.append(child)
		out.append_array(_buttons_in(child))
	return out


func _label_of(b: Button) -> String:
	for child in b.get_children():
		if child is Label:
			return (child as Label).text
		for g in child.get_children():
			if g is Label:
				return (g as Label).text
	return ""
