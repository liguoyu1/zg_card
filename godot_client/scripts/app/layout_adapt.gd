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


## 安全区变化信号：左右横屏互换、竖屏/横屏切换时左右内缩会变，
## 各屏据此重排边距（不再由 Router 把整块画面裁掉一条黑边）。
signal insets_changed

## 最近一次算出的安全区内缩（逻辑像素）
var _insets := {"top": 0.0, "bottom": 0.0, "left": 0.0, "right": 0.0}
var _poll: Timer = null


func _ready() -> void:
	var root := get_tree().root
	if root != null and not root.size_changed.is_connected(_apply):
		root.size_changed.connect(_apply)
	_apply()
	# 反向横屏（挖孔从左边换到右边）时窗口像素尺寸不变，size_changed 不一定触发，
	# 所以再挂一个低频轮询兜底，安全区一变就广播。
	_poll = Timer.new()
	_poll.wait_time = 0.4
	_poll.autostart = true
	_poll.timeout.connect(refresh_insets)
	add_child(_poll)
	refresh_insets.call_deferred()


func insets() -> Dictionary:
	return _insets


func refresh_insets() -> void:
	var d := safe_insets()
	if is_equal_approx(float(d["left"]), float(_insets["left"])) \
			and is_equal_approx(float(d["right"]), float(_insets["right"])) \
			and is_equal_approx(float(d["top"]), float(_insets["top"])) \
			and is_equal_approx(float(d["bottom"]), float(_insets["bottom"])):
		return
	_insets = d
	insets_changed.emit()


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
	# 用当前的内容缩放基准换算：竖屏基准已经从 720 收到 540，
	# 再按 720 算会把刘海高度多算 33%，顶部白白空出一大条
	# 换算比 = 可见逻辑宽 / 实际窗口像素宽。竖屏用 540 基准、横屏用 1280 基准，
	# 而 stretch aspect=expand 时可见逻辑宽会被撑到 1600，直接拿 content_scale_size.x
	# 去算会把刘海/挖孔高度少算 25%（实测 132px 挖孔算成 70.4，应得 88）。
	var base_w := 0.0
	var vp := get_viewport()
	if vp != null:
		base_w = vp.get_visible_rect().size.x
	if base_w <= 0.0:
		base_w = float(win.content_scale_size.x)
	if base_w <= 0.0:
		base_w = 1280.0
	var scale := base_w / float(maxi(1, win.size.x))
	out["top"] = float(safe.position.y - screen_rect.position.y) * scale
	var bottom_gap := (screen_rect.size.y - (safe.position.y + safe.size.y))
	out["bottom"] = float(maxi(0, bottom_gap)) * scale
	out["left"] = float(safe.position.x) * scale
	out["right"] = float(maxi(0, screen_rect.size.x - (safe.position.x + safe.size.x))) * scale
	# 横屏正反两种握法：挖孔会从左跑到右，而 Android/Godot 上报的安全区在
	# 180° 翻转时不一定重新落到正确的一侧（实测翻转后仍报"左"）。
	# 所以横屏时左右取同一个值——两边都让开，正反横屏都不会有按钮压在摄像头下，
	# 画面本身仍然铺满，只是 UI 内容整体居中一点。
	if out["top"] < 0.5 and out["bottom"] < 0.5:
		var side := maxf(out["left"], out["right"])
		# 横屏左右一律对称让位（翻转后不知道挖孔在哪侧）。但真实挖孔只有
		# 132px（逻辑 88）宽、屏幕竖直中部一小段，按 88 整体缩进来会把整页
		# 内容推得很靠右，用户看画面就是"左边空一条"。这里只让到 40 逻辑：
		# 顶部行（退出/头像/货币）本来就在挖孔上方，完全不受影响；中部卡片
		# 左列最多被压十几像素，比整页右移要好得多。
		side = minf(side, 40.0)
		out["left"] = side
		out["right"] = side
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
