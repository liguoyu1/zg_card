## 屏幕基类：统一背景、外边距、主题与标题栏。
class_name ScreenBase
extends Control

var content: VBoxContainer
var _margin: MarginContainer
var _nav_index: int = -1
var _nav_rail: bool = true
## 该屏是否有内嵌广告位。源端 AdBannerSlot 出现在首页、卡牌库(3)、成就(2)、
## 冒险、交易记录、法律页共 8 处；Web 端每个屏各自开关同一个 Adsterra 横幅。
var wants_banner: bool = false


## 子类返回 true 表示：竖屏窗口时用较小的逻辑基准宽度，字号才不会被压成蚂蚁；
## 默认 false，沿用工程里的 1280x720 基准。
func portrait_base() -> bool:
	return false


## 窄屏判定：按逻辑画布宽度判断（竖屏基准 540，横屏 1280）。
##
## 阈值 760：平板竖屏（768x1024 物理）在 540 基准 + EXPAND 下画布宽约 720，
## 用 700 会被判成「宽屏」走单行顶栏，而顶栏三个固定宽按钮要 690+，
## 「每日打卡」正好被切出屏幕。760 让这类尺寸走紧凑排版。
func narrow() -> bool:
	return get_viewport_rect().size.x < 760.0


## 基础边距（不含安全区），由 _ready 算好后固定；安全区变化时在它上面叠加
var _pad := {"left": 0, "right": 0, "top": 0, "bottom": 0}
var _pad_right := 30
var _pad_bottom_base := 22


## 主 Tab 的左内边距取决于主导航是否展开：
## 收起时导航只在左边缘留一条 28 宽的铜脊拉手，内容直接贴到屏幕最左
## （36 逻辑 = 拉手右侧 8px），标题、返回、头像、货币全在一条线上；
## 展开时才为 88 宽的图标栏让位。
func _compute_pad() -> void:
	# 收起态：内容贴到屏幕最左，只在拉手（28 宽）右侧留 6px 呼吸，不再吃 4% 的宽边。
	# 展开态：整块让开 88 的图标栏 + 24 间距。
	var pad_left := int(MainNav.HANDLE_W) + 8
	var pad_bottom := _pad_bottom_base
	if _nav_index >= 0:
		if _nav_rail:
			if not MainNav.collapsed:
				pad_left = int(MainNav.RAIL_W) + 26
		else:
			pad_bottom += int(MainNav.BAR_H) + 10
	_pad = {"left": pad_left, "right": _pad_right, "top": 22, "bottom": pad_bottom}


## 把安全区叠加到内容边距上：挖孔/刘海那一侧只把 UI 让开，背景仍然铺满。
func _apply_insets() -> void:
	if _margin == null:
		return
	var ins: Dictionary = Layout.insets()
	_margin.add_theme_constant_override("margin_left",
			int(_pad["left"]) + int(round(float(ins.get("left", 0.0)))))
	_margin.add_theme_constant_override("margin_right",
			int(_pad["right"]) + int(round(float(ins.get("right", 0.0)))))
	_margin.add_theme_constant_override("margin_top",
			int(_pad["top"]) + int(round(float(ins.get("top", 0.0)))))
	_margin.add_theme_constant_override("margin_bottom",
			int(_pad["bottom"]) + int(round(float(ins.get("bottom", 0.0)))))


## 本屏 BGM 曲名。子类覆盖即可（冒险用 adventure，其余默认 menu）。
## 同一首曲子在切屏时不会重启 —— Audio.play_music 对同名曲目是幂等的，
## 所以商店/卡牌库/成就这些「大厅子页」会共用一条不断流的背景乐。
func music_track() -> String:
	return "menu"


func _ready() -> void:
	theme = UI.theme()
	_apply_base_size()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	get_window().size_changed.connect(_apply_base_size)

	var bg := Backdrop.new()
	add_child(bg)

	# 经济数值变化就刷新当前页。
	#
	# 之前只有商店页和主菜单自己接了 currency_changed，别的页面（对战、通行证、
	# 交易记录）显示的余额会停在进页面那一刻——付完款回到这些页面，
	# 数据库明明已经加了，界面上还是旧数字。统一在基类接，
	# 子类只要实现 _on_currency_changed 就能跟上，漏掉也不会静默不同步。
	Meta.currency_changed.connect(_on_currency_changed)
	# 成就解锁的听觉反馈：解锁可能发生在任何页面（对局结算、购买、冒险），
	# 统一在基类接信号，避免每个页面各接一遍还漏接。
	Meta.achievement_unlocked.connect(func(_id: String, _gold: int) -> void:
		Audio.play_sfx("power", 0.03))

	# 主 Tab 屏要给常驻导航让位，边距在容器建好时就算准（运行中改 override 不会立刻重排）
	_nav_index = MainNav.tab_index_for(Router.current)
	_nav_rail = MainNav.wants_rail()
	# 安全边距：固定 30 在电视/某些移动端会贴边（overscan 会切掉 3~10%）。
	# 按视口宽的 4% 与 30 取大值，等价于 92% 标题安全区；窄屏仍是 30 不变。
	var safe := maxi(30, int(round(get_viewport_rect().size.x * 0.04)))
	_pad_right = safe
	_pad_bottom_base = maxi(22, int(round(get_viewport_rect().size.y * 0.02)))
	_compute_pad()
	_margin = MarginContainer.new()
	_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_apply_insets()
	add_child(_margin)
	if not Layout.insets_changed.is_connected(_apply_insets):
		Layout.insets_changed.connect(_apply_insets)

	content = VBoxContainer.new()
	content.add_theme_constant_override("separation", 16)
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_margin.add_child(content)

	_build()
	# 每屏自己声明 BGM：大厅子页共用 menu，冒险地图换成 adventure。
	# 放在 _build() 之后，避免刚加载大图时抢音频线程造成首帧卡顿。
	Audio.play_music(music_track())
	_mount_main_nav()
	_sync_web_banner(wants_banner)
	# 全站交互语言收口：本屏建完后，把直接 Button.new() 出来的按钮（导航 Tab、
	# 卡位、对战按钮）也补上按压缩放 / 涟漪 / 点击音，并把滚动条全部藏掉。
	# 各屏数据刷新（卡库换筛选、商店重建档位）后还要再调一次，见各自填充函数的末尾。
	UI.polish_tree(self)


## Web 端横幅总开关。网页版不挂首页/列表页广告位（用户口径：浏览器里放广告不合适）；
## 原生端 iOS/Android 走 AdMob，与本开关无关。将来要恢复只改这一个常量。
const WEB_BANNER_ENABLED := false


## 源端 Web 才渲染 Adsterra 横幅（原生端是空占位）。外壳里对应
## window.__zgBannerShow(on)：未填充时高度为 0、不占位。
func _sync_web_banner(on: bool) -> void:
	if not OS.has_feature("web"):
		return
	if not WEB_BANNER_ENABLED:
		# 仍然下发一次 false，确保外壳把已经挂上的旧横幅收掉，不留空白条
		on = false
	var win = JavaScriptBridge.get_interface("window")
	if win == null:
		return
	if win.__zgBannerShow != null:
		win.__zgBannerShow(on)


func _exit_tree() -> void:
	if wants_banner:
		_sync_web_banner(false)


## 竖屏（手机、浏览器侧栏）把逻辑基准从 1280 换成 700，
## 否则 1280 的画布被塞进 580px 窗口，字号直接缩到原来的 45%，满屏看不清。
func _apply_base_size() -> void:
	UI.apply_base_size(get_window(), portrait_base())


## 货币变动回调。默认什么都不做，需要显示余额的子类覆盖它。
## 由基类统一接线，所以子类不用再自己 connect，也不会漏。
func _on_currency_changed(_gold: int, _gems: int, _dust: int) -> void:
	pass

## 子类实现界面主体
func _build() -> void:
	pass


## 主 Tab 的四屏常驻导航（源端 ResponsiveShell）：宽屏左侧 rail，窄屏底部栏。
## 子路由（对战 / 商店子页 / 设置…）不挂，和源端一致。
func _mount_main_nav() -> void:
	if _nav_index < 0:
		return
	var nav := MainNav.new()
	nav.setup(_nav_index)
	# 展开/收起导航要立刻重排本屏左边距，否则内容会压在图标栏下面
	nav.toggled.connect(func(_collapsed: bool) -> void:
		_compute_pad()
		_apply_insets())
	# 主内容里的大块 Control（英雄台等）是 MOUSE_FILTER_PASS，会吃掉下方兄弟节点的
	# 点击；导航必须画在最上层，否则真机点侧栏没反应。
	nav.z_index = 20
	add_child(nav)


func topbar(title_text: String, back_to: String = "menu") -> HBoxContainer:
	var row := UI.hbox(18)
	var back := UI.button(Locale.t("common.back", {}, "Back"))
	back.custom_minimum_size = Vector2(132, UI.touch_min_h(46))
	# 返回箭头用剪影素材，比文字里的「‹」清晰得多，也不会随字号缩水。
	# IconGlyph 自己在 _ready 里会铺满父级并居中，所以外面套一层窄 Control 定位置，
	# 否则图标会盖在「返回」两个字上。
	var wrap := Control.new()
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.anchor_top = 0.0
	wrap.anchor_bottom = 1.0
	wrap.offset_left = 12
	wrap.offset_right = 40
	back.add_child(wrap)
	var bg := UI.IconGlyph.new()
	bg.kind = "back"
	bg.glyph_px = 22
	bg.color = UI.TEXT
	wrap.add_child(bg)
	back.pressed.connect(func() -> void: Router.go(back_to))
	row.add_child(back)
	var t := UI.title(title_text, UI.FS_H2, UI.GOLD)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 竖屏 540 逻辑宽下「返回(120) + 长标题(≥384)」会顶出屏幕；
	# 标题允许省略并按 HBox 可用宽裁切，不向父级传导最小宽。
	# 任何带右侧动作按钮的顶栏都可能挤掉标题（1024×768 横屏也会）；
	# 标题一律允许省略、不向父级传导最小宽，保证顶栏整体不撑出视口。
	t.clip_text = true
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	t.custom_minimum_size = Vector2(0, 0)
	row.add_child(t)
	return row


func toast(text: String) -> void:
	var root := UI.overlay_root(self, false)
	var box := UI.panel(UI.PANEL, 10, UI.GOLD_DIM)
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	box.position = Vector2(-140, 22)
	box.custom_minimum_size = Vector2(280, 0)
	var l := UI.label(text, UI.FS_BODY, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	box.add_child(l)
	root.add_child(box)
	var tween := create_tween()
	tween.tween_interval(UI.motion_duration(1.4))
	tween.tween_property(box, "modulate:a", 0.0, UI.motion_duration(0.4))
	tween.tween_callback(func() -> void: root.queue_free())
