## 常驻主导航（对齐源端 ResponsiveShell 的 NavigationRail / BottomNavigationBar）。
##
## 源端四个主 Tab 是 `/`、`/collection`、`/progress/achievement`、`/shop/shop`，
## 桌面宽屏走左侧 NavigationRail、手机窄屏走底部栏；其余页面（对战、商店子页、
## 设置等）是子路由，不显示导航。Godot 侧此前完全没有这套外壳，进哪个屏只能
## 靠顶栏「返回」退回主菜单，跟源端的操作路径不一致。
##
## 图标不用位图：`IconPainter` 现画线条，任意 DPI 都锐利（assets/ui/icons 里也
## 没有 home 那张图）。
class_name MainNav
extends Control

const RAIL_W := 88.0
## 折叠后只在左边缘留一条铜脊拉手，宽度必须小于内容的左内边距（30），
## 这样收起状态下内容和拉手互不重叠
const HANDLE_W := 28.0
## 未选中图标色：暖铜（选中升到 UI.GOLD_BRIGHT）
const NAV_TONE := Color("#b8935c")
const BAR_H := 78.0

## screen 键 → 图标 kind → 文案键（顺序即源端 Tab 顺序）
const TABS := [
	{"screen": "menu", "icon": "home", "label": "nav.home", "fallback": "Home",
			"tone": Color("#e8c274")},
	{"screen": "collection", "icon": "collection", "label": "card_library.title",
			"fallback": "Cards", "tone": Color("#dcb377")},
	{"screen": "achievements", "icon": "achievements", "label": "achievement.title",
			"fallback": "Achievements", "tone": Color("#d3a664")},
	{"screen": "shop", "icon": "shop", "label": "shop.title_bar", "fallback": "Shop",
			"tone": Color("#e3b566")},
]

var _current: int = 0
var _rail: bool = true

## 四个大页面（主页/卡牌库/成就/商店）的主导航默认收起：
## 只留左边缘一条拉手，页面左上角的返回、头像、等级才能贴到屏幕最左。
## 状态放静态变量，切屏重建导航时保持一致。
static var collapsed := true

signal toggled(is_collapsed: bool)


## 主 Tab 的下标；-1 表示当前屏不是主 Tab（不显示导航）
static func tab_index_for(screen: String) -> int:
	for i in TABS.size():
		if str(TABS[i]["screen"]) == screen:
			return i
	return -1


static func wants_rail() -> bool:
	# 与源端断点一致：>=840 逻辑像素用左侧 rail
	return _viewport_width() >= 840.0


static func _viewport_width() -> float:
	var vp := Engine.get_main_loop() as SceneTree
	if vp == null or vp.root == null:
		return 1280.0
	return vp.root.get_visible_rect().size.x


func setup(current_index: int) -> void:
	_current = current_index
	_rail = wants_rail()
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()


func _ready() -> void:
	if not Layout.insets_changed.is_connected(_apply_nav_insets):
		Layout.insets_changed.connect(_apply_nav_insets)
	_apply_nav_insets()
	# setup() 时还没进树，get_viewport() 是 null，必须等进树再连窗口尺寸信号
	var vp := get_viewport()
	if vp != null:
		vp.size_changed.connect(_on_resized)


func is_rail() -> bool:
	return _rail


## 导航自己避让安全区：竖屏躲底部手势条，横屏躲左/右挖孔。
## 左右横屏互换时这里会自动跟着换边（挖孔在右就只加右边距，图标仍贴左）。
func _apply_nav_insets() -> void:
	var ins: Dictionary = Layout.insets()
	var l := float(ins.get("left", 0.0))
	var b := float(ins.get("bottom", 0.0))
	if _rail:
		# 收起态：拉手本来就在画面偏上，早就躲开了左缘中部的挖孔，所以不再吃
		# 那 40 的安全区，直接贴屏幕最左一道刻线；展开态图标要从 y=108 排到
		# 底部，中部会碰摄像头，仍按安全区让位。
		offset_left = 0.0 if collapsed else l
		offset_right = offset_left + (HANDLE_W if collapsed else RAIL_W)
	else:
		offset_left = 0.0
		offset_right = 0.0
		offset_top = -(BAR_H + b)
		offset_bottom = -b


func _on_resized() -> void:
	var rail := wants_rail()
	if rail == _rail:
		return
	_rail = rail
	for c in get_children():
		c.queue_free()
	_build()


func _build() -> void:
	if _rail and collapsed:
		_build_handle()
		return
	if _rail:
		set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
		offset_right = RAIL_W
		offset_left = 0.0
	else:
		set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		offset_top = -BAR_H
		offset_bottom = 0.0

	_apply_nav_insets()

	# 侧栏不再铺一条深底：图标直接浮在战场图上，整块页面看起来是一体的。
	# 窄屏底栏还得有一条极淡的底，否则沉在美术里看不清。
	if not _rail:
		var bg := Panel.new()
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(UI.INK, 0.62)
		bg.add_theme_stylebox_override("panel", sb)
		add_child(bg)

	var col: BoxContainer = VBoxContainer.new() if _rail else HBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.add_theme_constant_override("separation", 2)
	if _rail:
		# 图标组整体下移，别贴着屏幕顶边（VBox 没有 margin 常量，只能改 offset）
		col.offset_top = 108.0
	else:
		col.add_theme_constant_override("margin_left", 6)
		col.add_theme_constant_override("margin_right", 6)
	add_child(col)

	for i in TABS.size():
		col.add_child(_tab_button(i))
	if _rail:
		col.add_child(_collapse_button())


func _tab_button(index: int) -> Button:
	var t: Dictionary = TABS[index]
	var active := index == _current
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL if not _rail else Control.SIZE_SHRINK_BEGIN
	b.custom_minimum_size = Vector2(0, 70 if _rail else BAR_H - 8)
	b.text = "" if _rail else ""
	UI.set_tip(b, Locale.t(str(t["label"]), {}, str(t["fallback"])))
	b.add_theme_stylebox_override("normal", _tab_style(active, false))
	b.add_theme_stylebox_override("hover", _tab_style(active, true))
	b.add_theme_stylebox_override("pressed", _tab_style(true, true))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	UI.wire_click(b)

	var inner := VBoxContainer.new()
	inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.alignment = BoxContainer.ALIGNMENT_CENTER
	inner.add_theme_constant_override("separation", 2)

	var icon := _NavIcon.new()
	icon.kind = str(t["icon"])
	# 未选中不再用 TEXT_DIM（灰白剪影看着就是没上色的抠图）：给一档暖铜，
	# 选中才升到亮金，四个入口都带金属色，只是亮度分层。
	var tone: Color = t.get("tone", NAV_TONE)
	icon.color = Color(UI.GOLD_BRIGHT, 0.98) if active else Color(tone.darkened(0.1), 0.92)
	icon.active = active
	icon.disc = _rail
	icon.custom_minimum_size = Vector2(0, 62 if _rail else 42)
	icon.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_child(icon)

	# 只有窄屏底栏带文字（手机上没有悬停提示，看不见字就不知道是什么）；
	# 宽屏侧栏只留图标，名字走 tooltip。
	var label: Label = null
	if not _rail:
		label = UI.label(Locale.t(str(t["label"]), {}, str(t["fallback"])),
				UI.FS_TINY, UI.GOLD_BRIGHT if active else UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.add_child(label)
	b.add_child(inner)
	if active and not _rail:
		# 侧栏的选中态交给圆牌本身（金环 + 外辉），不再额外画一根贴边的竖线；
		# 底栏没有圆牌位，仍保留顶部那道短金条。
		var mark := _ActiveMark.new()
		mark.vertical = _rail
		mark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(mark)

	# 悬停同步提亮图标与文字，与菜单行一致
	b.mouse_entered.connect(func() -> void:
		if not active:
			icon.color = tone.lightened(0.16)
			if label != null:
				label.add_theme_color_override("font_color", UI.TEXT)
			icon.queue_redraw())
	b.mouse_exited.connect(func() -> void:
		if not active:
			icon.color = Color(tone.darkened(0.1), 0.92)
			if label != null:
				label.add_theme_color_override("font_color", UI.TEXT_DIM)
			icon.queue_redraw())
	UI.attach_ripple(b, Color(0.95, 0.80, 0.52, 0.28))

	var screen := str(t["screen"])
	b.pressed.connect(func() -> void:
		if index == _current:
			return
		# 切到目标页就收起：用户是来看内容/打对战的，导航留在屏幕上只会
		# 把整页往右推 88。要再切再点拉手展开即可。
		MainNav.collapsed = true
		Router.go(screen))
	return b


## 收起态：左边缘一条铜脊 + 三点，点一下展开整条导航
func _build_handle() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	offset_left = 0.0
	offset_right = HANDLE_W

	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.anchor_left = 0.0
	b.anchor_right = 1.0
	# 拉手贴左缘、放在画面偏上：横屏挖孔在左边缘竖直中部，放正中间会被
	# 摄像头压住点不到；放上部既避开挖孔，又不和顶部那行头像/货币抢位置。
	b.anchor_top = 0.0
	b.anchor_bottom = 0.0
	b.offset_top = 96.0
	b.offset_bottom = 232.0
	b.add_theme_stylebox_override("normal", _handle_style(0.16))
	b.add_theme_stylebox_override("hover", _handle_style(0.42))
	b.add_theme_stylebox_override("pressed", _handle_style(0.52))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	UI.set_tip(b, Locale.t("nav.open_menu", {}, "Menu"))
	b.pressed.connect(func() -> void:
		MainNav.collapsed = false
		toggled.emit(false)
		_rebuild())
	add_child(b)

	var dots := _HandleDots.new()
	dots.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dots.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(dots)
	UI.wire_click(b)


## 展开态底部的「收起」：一枚小箭头，不抢图标的位置
func _collapse_button() -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 44)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_stylebox_override("normal", _handle_style(0.10))
	b.add_theme_stylebox_override("hover", _handle_style(0.34))
	b.add_theme_stylebox_override("pressed", _handle_style(0.46))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	UI.set_tip(b, Locale.t("nav.close_menu", {}, "Hide"))
	b.pressed.connect(func() -> void:
		MainNav.collapsed = true
		toggled.emit(true)
		_rebuild())
	var arrow := _HandleArrow.new()
	arrow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(arrow)
	return b


func _rebuild() -> void:
	for c in get_children():
		c.queue_free()
	_build()


## 拉手与收起键的底：一块很薄的暖铜竖条，不画矩形边框
func _handle_style(alpha: float) -> StyleBoxFlat:
	# 只留极淡的一层底给点按时反馈，形状做成 3px 圆角细条（视觉上是铜脊本身），
	# 不再是一块 28x136 的深色方板——用户反复说"别到处加背景框"。
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(UI.INK, alpha * 0.35)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 1
	sb.content_margin_right = 1
	return sb


## 拉手：一条上下渐隐的铜脊 + 三点，一眼看得出「这里能点开菜单」。
## 不铺底板，脊线本身就是可点区域，贴左缘时像嵌在画面边缘的一道刻线。
class _HandleDots extends Control:
	func _draw() -> void:
		var c := Vector2(size.x * 0.5, size.y * 0.5)
		var half := minf(size.y * 0.5, 34.0)
		var seg := 10
		for i in seg:
			var t0 := float(i) / float(seg)
			var t1 := float(i + 1) / float(seg)
			var a := sin(t0 * PI)
			draw_line(Vector2(c.x, c.y - half + 2.0 * half * t0),
					Vector2(c.x, c.y - half + 2.0 * half * t1),
					Color(UI.GOLD, 0.34 * a), 1.6)
		for i in 3:
			var y := c.y + (float(i) - 1.0) * 10.0
			draw_circle(Vector2(c.x, y), 2.0, Color(UI.GOLD_BRIGHT, 0.92))
			draw_circle(Vector2(c.x, y), 4.2, Color(UI.GOLD, 0.12))


## 收起键上的向左箭头
class _HandleArrow extends Control:
	func _draw() -> void:
		var c := Vector2(size.x * 0.5, size.y * 0.5)
		var col := Color(UI.GOLD_BRIGHT, 0.85)
		draw_line(c + Vector2(4, -6), c + Vector2(-3, 0), col, 1.8)
		draw_line(c + Vector2(-3, 0), c + Vector2(4, 6), col, 1.8)


func _tab_style(active: bool, hover: bool) -> StyleBoxFlat:
	# 选中态不再有任何「框」：用户反复说「这些图标看着还是有边」，根源就是
	# 选中态用 2px 金边画了一个圆角矩形。现在底和边全透明，选中的指示交给
	# 一根贴着侧栏内沿的 3px 金脊（见 _tab_button 里的 _ActiveMark），
	# 图标本身升亮、换色相，四个入口靠颜色而不是框来区分。
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	if hover and not active:
		sb.bg_color = Color(UI.GOLD, 0.05)
		sb.set_corner_radius_all(12)
	return sb


## 选中指示：一根 3px 的金脊（侧栏贴左内沿、底栏贴上沿），不画任何矩形。
class _ActiveMark extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	var vertical: bool = true

	func _draw() -> void:
		var col := UI.GOLD_BRIGHT
		if vertical:
			var w := 3.0
			var h := minf(size.y - 14.0, 40.0)
			var r := Rect2(Vector2(0.0, (size.y - h) * 0.5), Vector2(w, h))
			draw_rect(r.grow(1.5), Color(col, 0.18))
			draw_rect(r, col)
		else:
			var w2 := minf(size.x - 16.0, 34.0)
			var r2 := Rect2(Vector2((size.x - w2) * 0.5, 0.0), Vector2(w2, 3.0))
			draw_rect(r2.grow(1.5), Color(col, 0.18))
			draw_rect(r2, col)


## 单个导航图标：用 IconPainter 现画，避免额外 webp
class _NavIcon:
	extends Control
	# 自绘图标必须 IGNORE：否则点到的正是图标本体，事件就被这个子控件吃掉，
	# 外面的 Button 永远收不到 pressed（真机表现：点图标没反应，点图标旁边的空白才行）。

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	var kind: String = "home"
	var color: Color = UI.TEXT_DIM
	var disc: bool = false
	var active: bool = false

	func _draw() -> void:
		if disc:
			_draw_disc()
		var pad := 8.0 if disc else 0.0
		SilkIcon.draw(self, kind, Rect2(Vector2(pad, pad), size - Vector2(pad, pad) * 2.0), color)

	## 青铜圆牌底座：和顶栏四个系统入口同一套材质语言，
	## 让侧栏四个 tab 看起来是「四枚挂在墙上的铜牌」，而不是四片浮在画上的剪影。
	func _draw_disc() -> void:
		var r := minf(size.x, size.y) * 0.5 - 2.0
		var c := size * 0.5
		var base := Color("#2a2115") if not active else Color("#3a2c19")
		# 投影
		draw_circle(c + Vector2(0, 2.0), r + 1.0, Color(0, 0, 0, 0.5))
		# 外圈暗铜
		draw_circle(c, r, Color("#140f09"))
		draw_circle(c, r - 1.2, base)
		# 内场竖向受光：上半提亮、下半压暗，做出球面感
		draw_circle(c - Vector2(0, r * 0.18), r * 0.82, Color(1, 0.93, 0.78, 0.05))
		draw_circle(c + Vector2(0, r * 0.34), r * 0.86, Color(0, 0, 0, 0.20))
		# 两道铜环
		var ring := Color(UI.GOLD_DIM, 0.32 if not active else 0.55)
		draw_arc(c, r - 1.6, 0.0, TAU, 40, ring, 1.2, true)
		# 顶沿受光弧
		draw_arc(c, r - 2.4, PI * 1.06, PI * 1.94, 24, Color(1, 0.95, 0.82, 0.5), 1.4, true)
		if active:
			# 选中：贴一圈金环 + 极淡外辉
			draw_circle(c, r + 3.0, Color(UI.GOLD, 0.10))
			draw_arc(c, r + 0.6, 0.0, TAU, 48, Color(UI.GOLD_BRIGHT, 0.85), 1.8, true)
