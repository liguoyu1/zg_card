extends Node

## 更多菜单探针：实例化首页 → 打开「更多」弹层 → 打印每行文字与图标状态。
## 用来判断「乱码」到底是未翻译的 key，还是缺字形，还是图标位图没加载。
func _ready() -> void:
	get_window().size = Vector2i(1080, 2400)
	var lang_env := OS.get_environment("PROBE_LANG")
	if lang_env != "":
		Locale.set_locale(lang_env)
	var packed: PackedScene = load("res://scenes/main_menu.tscn")
	var inst := packed.instantiate()
	add_child(inst)
	await get_tree().process_frame
	await get_tree().process_frame
	inst.call("_show_more_menu")
	await get_tree().process_frame
	await get_tree().process_frame
	print("=== more menu ===")
	_walk(inst, 0)
	get_tree().quit(0)


func _walk(node: Node, depth: int) -> void:
	if depth > 14:
		return
	for child in node.get_children():
		if child is Label:
			print("  ".repeat(depth), "Label: ", (child as Label).text)
		elif child is Button:
			var b := child as Button
			print("  ".repeat(depth), "Button: text=", b.text,
					" icon=", "yes" if b.icon != null else "none")
		_walk(child, depth + 1)