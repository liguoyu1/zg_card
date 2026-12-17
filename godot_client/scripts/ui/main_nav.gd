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

const RAIL_W := 96.0
const BAR_H := 62.0

## screen 键 → 图标 kind → 文案键（顺序即源端 Tab 顺序）
const TABS := [
	{"screen": "menu", "icon": "home", "label": "nav.home", "fallback": "Home"},
	{"screen": "collection", "icon": "collection", "label": "card_library.title", "fallback": "Cards"},
	{"screen": "achievements", "icon": "achievements", "label": "achievement.title", "fallback": "Achievements"},
	{"screen": "shop", "icon": "shop", "label": "shop.title_bar", "fallback": "Shop"},
]

var _current: int = 0
var _rail: bool = true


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
	# setup() 时还没进树，get_viewport() 是 null，必须等进树再连窗口尺寸信号
	var vp := get_viewport()
	if vp != null:
		vp.size_changed.connect(_on_resized)


func is_rail() -> bool:
	return _rail


func _on_resized() -> void:
	var rail := wants_rail()
	if rail == _rail:
		return
	_rail = rail
	for c in get_children():
		c.queue_free()
	_build()


func _build() -> void:
	if _rail:
		set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
		offset_right = RAIL_W
		offset_left = 0.0
	else:
		set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		offset_top = -BAR_H
		offset_bottom = 0.0

	var bg := Panel.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(UI.PANEL_DEEP, 0.96)
	if _rail:
		sb.border_width_right = 1
	else:
		sb.border_width_top = 1
	sb.border_color = Color(UI.LINE)
	bg.add_theme_stylebox_override("panel", sb)
	add_child(bg)

	var col: BoxContainer = VBoxContainer.new() if _rail else HBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.add_theme_constant_override("separation", 2)
	if _rail:
		col.add_theme_constant_override("margin_top", 10)
	else:
		col.add_theme_constant_override("margin_left", 6)
		col.add_theme_constant_override("margin_right", 6)
	add_child(col)

	for i in TABS.size():
		col.add_child(_tab_button(i))


func _tab_button(index: int) -> Button:
	var t: Dictionary = TABS[index]
	var active := index == _current
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL if not _rail else Control.SIZE_SHRINK_BEGIN
	b.custom_minimum_size = Vector2(0, 66 if _rail else BAR_H - 8)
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
	icon.color = UI.GOLD if active else UI.TEXT_DIM
	icon.custom_minimum_size = Vector2(0, 24)
	icon.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_child(icon)

	var label := UI.label(Locale.t(str(t["label"]), {}, str(t["fallback"])),
			UI.FS_SMALL, UI.GOLD if active else UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(label)
	b.add_child(inner)

	var screen := str(t["screen"])
	b.pressed.connect(func() -> void:
		if index == _current:
			return
		Router.go(screen))
	return b


func _tab_style(active: bool, hover: bool) -> StyleBoxFlat:
	var c := Color(0, 0, 0, 0)
	if active:
		c = Color(UI.GOLD, 0.16)
	elif hover:
		c = Color(UI.GOLD, 0.08)
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.corner_radius_top_left = 8
	sb.corner_radius_top_right = 8
	sb.corner_radius_bottom_left = 8
	sb.corner_radius_bottom_right = 8
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	if active and _rail:
		sb.border_width_left = 3
		sb.border_color = UI.GOLD
	return sb


## 单个导航图标：用 IconPainter 现画，避免额外 webp
class _NavIcon:
	extends Control

	var kind: String = "home"
	var color: Color = UI.TEXT_DIM

	func _draw() -> void:
		IconPainter.draw_icon(self, kind, Rect2(Vector2(0, 0), size), color, 1.7)