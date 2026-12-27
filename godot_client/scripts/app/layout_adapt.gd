## 屏幕方向自适应：把「内容缩放基准」跟着设备方向切。
##
## 为什么需要：项目设计分辨率是 1280×720（横屏）。Godot 的 canvas_items + expand
## 在竖屏设备上不会把基准翻过来，而是把 1280 宽画布按宽度缩放塞进竖屏，
## 结果是「竖屏里显示一整个横屏界面」——元素极小、排版全是宽屏的。
##
## 做法：竖屏时把 content_scale_size 改成 720×1280，UI 逻辑宽度变 720，
## 各屏既有的「逻辑宽度 < 1120 走窄屏布局」判断自然生效（无需改每个屏幕）。
extends Node

## 横屏基准（与 project.godot 的 viewport 尺寸一致）
const LANDSCAPE := Vector2i(1280, 720)
## 竖屏基准：贴近 iPhone 逻辑宽（390pt），取 420 留出侧边余量。
## 用 720 会让 15px 正文字缩到 8pt（糊成一片），用 390 又会让既有 120px 卡牌溢出版心，
## 420 是「字够大 + 三列卡牌放得下」的折中，且有探针回归兜着。
## 竖屏逻辑基准。原来是 720x1280：在 420 物理宽的手机上缩放系数只有 0.58，
## UI.FS_SMALL(13) 实际渲染成 7.6px，标题也只剩 14px —— 满屏都是看不清的小字。
## 收到 540（仍 9:16）后缩放约 0.78，字号回到可用区间；版面变窄的部分
## 由 UI.auto_grid 的自适应列数承担。
const PORTRAIT := Vector2i(540, 960)


func _ready() -> void:
	var root := get_tree().root
	if root != null and not root.size_changed.is_connected(_apply):
		root.size_changed.connect(_apply)
	_apply()


## 当前是否为竖屏（按窗口物理像素判断，不受内容缩放基准影响）
func is_portrait() -> bool:
	var win := get_window()
	if win == null:
		return false
	var px := win.size
	return px.y > px.x


## 供 ui_kit.apply_base_size 转发调用（各屏 _ready 与窗口变化时都会走这里）
func apply_now() -> void:
	_apply()


## 应用方向对应的缩放基准。窗口尺寸变化（旋转、分屏、桌面拖拽）时重入。
func _apply() -> void:
	var win := get_window()
	if win == null:
		return
	var target := PORTRAIT if is_portrait() else LANDSCAPE
	if win.content_scale_size != target:
		win.content_scale_size = target
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND


## 安全区内边距（刘海/灵动岛/底部指示条），逻辑像素；无安全区信息时返回 0。
## 用于竖屏时把顶部标题压到可用区域内，避免被灵动岛盖住。
func safe_insets() -> Dictionary:
	var out := {"top": 0.0, "bottom": 0.0, "left": 0.0, "right": 0.0}
	if not OS.has_feature("mobile"):
		return out
	var win := get_window()
	if win == null:
		return out
	var screen_rect := Rect2i(Vector2i.ZERO, DisplayServer.screen_get_size())
	var safe := DisplayServer.get_display_safe_area()
	if safe.size.x <= 0 or safe.size.y <= 0:
		return out
	var scale := 720.0 / float(maxi(1, win.size.x)) if is_portrait() \
			else 1280.0 / float(maxi(1, win.size.x))
	out["top"] = float(safe.position.y - screen_rect.position.y) * scale
	var bottom_gap := (screen_rect.size.y - (safe.position.y + safe.size.y))
	out["bottom"] = float(maxi(0, bottom_gap)) * scale
	out["left"] = float(safe.position.x) * scale
	out["right"] = float(maxi(0, screen_rect.size.x - (safe.position.x + safe.size.x))) * scale
	return out


## 真机自检截图巡览：依次切屏并把画面存到 Documents/shots/<screen>.png。
## 放在 autoload 里跑，切屏时当前场景被释放也不会中断协程。
## 只在 iOS 上由主菜单在「截图目录不存在」时调用一次，正式包用户无感。
func capture_tour(order: Array, mark_path: String = "") -> void:
	var dir := ProjectSettings.globalize_path("user://shots")
	DirAccess.make_dir_recursive_absolute(dir)
	var tree := get_tree()
	for i in order.size():
		var name := str(order[i])
		await tree.create_timer(1.6 if i == 0 else 1.1).timeout
		if i == 0:
			# 首屏落定后再 dump 一次：此时界面已完全成形，能抓到所有浮层
			dump_ui("nav_dump2.txt")
		var tex := tree.root.get_texture()
		if tex != null:
			var img := tex.get_image()
			if img != null:
				var path := "%s/%d_%s.png" % [dir, i, name]
				var err := img.save_png(path)
				print("[shot] %s err=%d %s" % [path, err, str(img.get_size())])
		if i + 1 < order.size():
			var nxt := str(order[i + 1])
			var r := tree.root.get_node_or_null("/root/Router")
			if nxt.contains("!"):
				# "menu!more"：先切到 menu，再在场景上调用 _show_more_menu 之类的动作
				var parts := nxt.split("!")
				if r != null:
					r.call("go", parts[0])
				await tree.create_timer(1.0).timeout
				# 层叠换屏后 current_scene 是常驻宿主，当前屏要从 Router 拿
				var cur: Variant = r.call("screen_node")
				if cur == null:
					cur = tree.current_scene
				if cur != null:
					cur.call("_" + parts[1])
			elif r != null:
				r.call("go", nxt)
	if mark_path != "":
		var f := FileAccess.open(mark_path, FileAccess.WRITE)
		if f != null:
			f.store_string("1")
			f.close()


## 调试用：把左上角（导航区）所有控件 dump 到 user://shots/nav_dump.txt，
## 用来定位「多出来的按钮/被压扁的 tab」到底是谁。
func dump_ui(path_name: String = "nav_dump.txt") -> void:
	var lines: Array = []
	_collect_ui(get_tree().root, lines, 0)
	var f := FileAccess.open("user://shots/" + path_name, FileAccess.WRITE)
	if f == null:
		return
	for line in lines:
		f.store_line(str(line))
	f.close()


func _collect_ui(node: Node, out: Array, depth: int) -> void:
	if depth > 12:
		return
	for child in node.get_children():
		if child is Control:
			var c := child as Control
			var r := c.get_global_rect()
			if r.position.x < 140.0 and r.position.y < 200.0:
				var text := ""
				if c is Label:
					text = (c as Label).text.substr(0, 24)
				elif c is Button:
					text = (c as Button).text.substr(0, 24)
				out.append("%s%s %s pos=%s size=%s text=%s" % ["  ".repeat(depth),
					c.get_class(), str(c.get_path()), r.position, r.size, text])
		_collect_ui(child, out, depth + 1)
