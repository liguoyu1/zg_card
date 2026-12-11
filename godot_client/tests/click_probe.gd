## 点击探针：在无头环境里真实触发按钮，看它到底有没有反应。
##
##   PROBE_CLICK="换将" godot --headless --path . tests/click_probe.tscn
##
## 用途：用户在界面上说「点了没反应」时，先分清是「按钮找不到」「按了没信号」
## 还是「信号发出去了但路由没动」，别靠猜。
##
## 注意：Router 切场景会 free 掉 current_scene，而探针自己就是 current_scene，
## 所以 _ready 第一件事是把 current_scene 置空，让探针以 root 子节点身份活下来。
extends Node

var _target := ""


func _ready() -> void:
	_target = OS.get_environment("PROBE_CLICK")
	if _target == "":
		_target = "换将"
	get_tree().current_scene = null
	print("[click] viewport=%s window=%s" % [
			get_viewport().get_visible_rect().size, get_window().size])

	var menu: Control = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	await _frames(8)
	var hit := _find(menu, _target)
	if hit == null:
		print("[click] 没找到按钮：%s" % _target)
		get_tree().quit()
		return
	print("[click] 命中 %s rect=%s visible=%s disabled=%s connections=%d" % [
		hit.text, hit.get_global_rect(), hit.is_visible_in_tree(), hit.disabled,
		hit.pressed.get_connections().size()])
	print("[click] hero_before=%s" % SaveData.last_hero())
	hit.emit_signal("pressed")

	await _frames(90)
	var cur := get_tree().current_scene
	print("[click] 第 1 跳 → %s" % (cur.name if cur != null else "<null>"))
	if cur == null or not str(cur.name).to_lower().contains("hero"):
		get_tree().quit()
		return

	# 选将页：找一张英雄立绘卡（196×294 的 Button），点它应当直接换将并回主页
	var hero_card := _find_card(cur.scene_file_path, cur)
	if hero_card == null:
		print("[click] 选将页没找到英雄卡（子按钮 %d 个）" % _count_buttons(cur))
		get_tree().quit()
		return
	print("[click] 点英雄卡 rect=%s 可见=%s" % [hero_card.get_global_rect(),
			hero_card.is_visible_in_tree()])
	hero_card.emit_signal("pressed")

	await _frames(90)
	cur = get_tree().current_scene
	print("[click] 第 2 跳 → %s" % (cur.name if cur != null else "<null>"))
	print("[click] hero_after=%s" % SaveData.last_hero())
	get_tree().quit()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _count_buttons(n: Node) -> int:
	var total := 1 if n is Button else 0
	for c in n.get_children():
		total += _count_buttons(c)
	return total


func _find_card(_path: String, root: Node) -> Button:
	return _scan_card(root)


func _scan_card(n: Node) -> Button:
	if n is Button:
		var sz: Vector2 = n.size
		if sz.x > 150.0 and sz.x < 240.0 and sz.y > 240.0 and sz.y < 340.0:
			return n
	for c in n.get_children():
		var r := _scan_card(c)
		if r != null:
			return r
	return null


func _chain(n: Node) -> String:
	var out: Array[String] = []
	var cur: Node = n
	while cur != null and out.size() < 8:
		out.append(cur.get_class())
		cur = cur.get_parent()
	return " < ".join(out)


func _dump(n: Node, depth: int) -> void:
	if depth > 9:
		return
	if n is Button and not str(n.text).is_empty():
		print("[node] %s%s rect=%s vis=%s" % ["  ".repeat(depth), n.text,
				n.get_global_rect(), n.is_visible_in_tree()])
	for c in n.get_children():
		_dump(c, depth + 1)


func _find(n: Node, text: String) -> Button:
	if n is Button and str(n.text).contains(text):
		return n
	for c in n.get_children():
		var r := _find(c, text)
		if r != null:
			return r
	return null