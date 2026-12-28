## 卡牌图鉴：按学派 / 类型筛选，点开看详情。
extends ScreenBase

var _owner_filter: String = "all"
## all / owned / trial / unowned —— 对齐源端 card_library 的拥有状态筛选
var _status_filter: String = "all"
var _type_filter: int = -1
## 网格里的卡面尺寸（手牌比例 126:178）
## 网格卡宽不再写死：按可用宽度反算列数与卡宽，见 _grid_metrics()。
## GRID_CARD 只作为首帧/兜底的默认值（140 宽 = 比旧的 110 大 27%，
## 玩家终于能看清卡面的立绘、名字和攻防）。
const GRID_CARD := Vector2(140, 225)
## 列宽下限：低于 140 卡面里的立绘与名字就糊成一块色斑（用户反馈「根本看不见卡图」）。
const GRID_CARD_MIN := Vector2(140, 225)
const GRID_CARD_MAX := 200.0
const GRID_GAP := 12.0
## 右侧详情的大卡面（同样比例，只是放大）
const PREVIEW_CARD := Vector2(300, 424)
var _grid: GridContainer
var _scroll: ScrollContainer
var _detail: VBoxContainer
var _side: Control
var _preview: CardView = null
var _selected: CardData = null
var _count_label: Label
## 竖屏点卡牌弹出的详情浮层（宽屏为右侧常驻详情栏，不用浮层）
var _popup: Control = null
## 筛选面板默认收起：一进卡牌库先看到完整卡队列，需要过滤时再展开
var _filters_open: bool = false
var _filter_toggle: Button = null
var _filter_details: VBoxContainer = null
var _filter_plate: PanelContainer = null
var _filter_chev: Control = null
var _filter_summary: Label = null
## 同屏渲染上限：196 张卡全部实例化时 draw calls 634、单帧 26ms，
## 手机上直接掉帧。先渲染 48 张，其余按需追加（不改任何筛选/排序规则）。
const PAGE_SIZE_WIDE := 35
const PAGE_SIZE_NARROW := 16
var _render_limit: int = PAGE_SIZE_WIDE

## 首屏张数按方向取：桌面一行 7 列，42 张正好铺满可视区；
## 手机 4 列，24 张一屏，再多的按需追加（两者都远低于全量 196）。
func _page_size() -> int:
	return PAGE_SIZE_NARROW if narrow() else PAGE_SIZE_WIDE


## 源端 card_library_screen.dart 有 3 处 AdBannerSlot（Tab 内与详情下方），Web 才有。
func _init() -> void:
	wants_banner = true


func _build() -> void:
	_render_limit = _page_size()
	var topbar_row := topbar(Locale.t("card_library.title", {}, "Card Library"))
	content.add_child(topbar_row)
	# 中等宽度（<1150，含手机竖屏 540）顶栏一行塞不下「返回 + 标题 + 英雄库 +
	# 编辑卡组 + 计数」：实测 900 宽时标题被压成「卡牌」、计数只剩「串(196)」。
	# 紧凑模式把右侧三项整体降到第二行，标题永远完整。
	var compact_top := get_viewport_rect().size.x < 1150.0
	var top_slot: BoxContainer = topbar_row
	if compact_top:
		top_slot = UI.hbox(8)
		content.add_child(top_slot)
	# 英雄库入口：英雄级信息（职阶 / 血量 / 英雄技能 / 生平）不占首页，
	# 统一收在这张图鉴里，和卡牌并列成一个子库。
	var hero_lib := UI.pill_button(Locale.t("hero_library.title", {}, "Hero Library"),
			UI.FS_SMALL)
	hero_lib.custom_minimum_size = Vector2(0, UI.touch_min_h(40))
	hero_lib.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hero_lib.pressed.connect(func() -> void: Router.go("hero_library"))
	if compact_top:
		hero_lib.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_slot.add_child(hero_lib)

	# 筛选区 + 网格 + 详情在竖屏下合计 > 960；整页纵向滚动，
	# 避免详情面板和底部操作按钮被顶出视口。
	# 宽屏不做外层 ScrollContainer：外层滚动会让内层网格/详情按最小高度算，
	# 两侧都坍成 36px 空条。宽屏只让「网格」与「详情」各自独立滚动；
	# 窄屏（上下排）才需要整页纵向滚动。
	var stacked := narrow()
	var page: Control
	var page_body: VBoxContainer
	if stacked:
		var page_scroll := ScrollContainer.new()
		page_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		page_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		page_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		content.add_child(page_scroll)
		page = page_scroll
		page_body = UI.vbox(12)
		page_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		page_scroll.add_child(page_body)
	else:
		page_body = UI.vbox(12)
		page_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		page_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
		content.add_child(page_body)
		page = page_body

	# ── 统一筛选面板（P2 重构）：三组平级过滤条件合成一块面板，
	# 只保留一个面板级标题，组内左侧固定标签 + 右侧 chip 行（无框 filter_chip）。
	# 筛选条不要整条底 + 金线：一行文字和一个箭头就够了
	var filter_panel := UI.bare(0)
	var fbox := UI.vbox(2)
	filter_panel.add_child(fbox)

	# 折叠条：一行「筛选 + 当前条件摘要 + 展开/收起」，默认收起。
	# 卡队列在 720p 下优先占满首屏，不先吃三行筛选表单。
	# 整行都是可点按钮：点「筛选」标题、摘要还是右侧箭头都能展开/收起，
	# 不再出现「点了筛选两个字没反应」的情况。
	# 折叠条不能做成一行裸文字：卡牌库首屏最上面飘着「筛选 全部」两句 12px 小字，
	# 既不像控件也不像标题。改成一条横向铜牌（和顶部「返回/编辑卡组」同族），
	# 左起「筛选」金字、中间条件摘要、右端一枚折叠箭头。
	_filter_toggle = UI.pill_button("", UI.FS_SMALL)
	# 不拉满整行：满宽铜牌横贯整屏、右边空 1200px，比原来的裸文字更难看。
	# 收成一条按内容定宽的短胶囊，和「返回」同族。
	_filter_toggle.custom_minimum_size = Vector2(230, UI.touch_min_h(40))
	_filter_toggle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var bar_row := HBoxContainer.new()
	bar_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 铜锭的内容边距只影响 Button 自己的最小尺寸，不会带着子节点一起缩：
	# 不手动让位，文字会贴着左切边、箭头压到右边缘。
	bar_row.offset_left = 20.0
	bar_row.offset_right = -18.0
	bar_row.add_theme_constant_override("separation", 8)
	bar_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bar_title := UI.label(Locale.t("card_library.filter", {}, "Filter"), UI.FS_SMALL, UI.GOLD)
	bar_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_row.add_child(bar_title)
	_filter_summary = UI.label("", UI.FS_SMALL, UI.TEXT_DIM)
	_filter_summary.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_filter_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar_row.add_child(_filter_summary)
	# 折展状态用右端一枚「chevron」表达方向：收起时指右、展开时指下。
	# （早前用 ▼/▲ 三角被否过，那两颗是文字符号，大小跟字号绑定，缩到 12px 就糊了。）
	_filter_chev = UI._Chevron.new()
	var chev := _filter_chev as UI._Chevron
	chev.custom_minimum_size = Vector2(10, 14)
	chev.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chev.color = Color(UI.GOLD, 0.72)
	chev.set_meta("chevron", true)
	bar_row.add_child(chev)
	_filter_toggle.add_child(bar_row)
	fbox.add_child(_filter_toggle)

	# 展开后的三组 chip 要落在一块深墨板上：直接飘在原画上，chip 的暗底和天空、
	# 旗帜、营帐混在一起，标签「学派 / 拥有状态 / 类型」更是读不出来。
	# 和训练清单、成就清单同一块板（list_plate + 内边距），展开时压住底下的画面。
	_filter_plate = UI.list_plate(0.94)
	# HFlowContainer 的最小宽只等于「最宽的一枚 chip」，板子跟着它就塌成一根竖条。
	# 给定宽（760 逻辑）让三组条件在板上横排，右侧留白交给占位弹簧。
	_filter_plate.custom_minimum_size = Vector2(760, 0)
	_filter_plate.size_flags_horizontal = Control.SIZE_FILL
	# 板子要「按内容宽度」（学派那一排 9 枚 chip 已经是最宽的一行），
	# 但不能直接 SHRINK_BEGIN —— 那样会被压到最小宽，HFlowContainer 只能一列纵排。
	# 用「内容板 + 右侧弹簧」的方式：板按自身最小宽（也就是最宽那行）定宽，
	# 剩下的横向空间交给一个透明占位，既不撑满整屏、也不塌成竖条。
	var plate_row := UI.hbox(0)
	plate_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var plate_spacer := Control.new()
	plate_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	plate_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dm := MarginContainer.new()
	dm.add_theme_constant_override("margin_left", 14)
	dm.add_theme_constant_override("margin_right", 14)
	dm.add_theme_constant_override("margin_top", 10)
	dm.add_theme_constant_override("margin_bottom", 12)
	_filter_plate.add_child(dm)
	_filter_details = UI.vbox(6)
	dm.add_child(_filter_details)
	plate_row.add_child(_filter_plate)
	plate_row.add_child(plate_spacer)
	fbox.add_child(plate_row)

	var class_row := _filter_row(_filter_details, Locale.t("card_library.group_class", {}, "Class"))
	_add_filter_button(class_row, "all", Locale.t("card_library.all", {}, "All"))
	for owner in Enums.OWNERS:
		_add_filter_button(class_row, owner, Locale.class_name_of(owner))

	# 拥有状态：卡池是「初始卡 + 每周试用 8 张 + 商店购买」，其余只能看不能用
	var status_row := _filter_row(_filter_details, Locale.t("card_library.group_status", {}, "Ownership"))
	_add_status_button(status_row, "all", Locale.t("card_library.all", {}, "All"))
	_add_status_button(status_row, "owned", Locale.t("card_library.owned", {}, "Owned"))
	_add_status_button(status_row, "trial", Locale.t("card_library.trial", {}, "Trial"))
	_add_status_button(status_row, "unowned", Locale.t("card_library.unowned", {}, "Not owned"))
	_add_status_button(status_row, "wishlist", Locale.t("card_library.wishlist_count",
			{"count": str(Meta.favorites.size())},
			"Wishlist (%d)" % Meta.favorites.size()))

	var type_row := _filter_row(_filter_details, Locale.t("card_library.group_type", {}, "Card Type"))
	_add_type_button(type_row, -1, Locale.t("card_library.all_cards", {}, "All Cards"))
	_add_type_button(type_row, Enums.MINION, Locale.t("card_library.type_minion", {}, "Minion"))
	_add_type_button(type_row, Enums.SPELL, Locale.t("card_library.type_spell", {}, "Spell"))
	_add_type_button(type_row, Enums.WEAPON, Locale.t("card_library.type_weapon", {}, "Weapon"))
	page_body.add_child(filter_panel)
	_filter_toggle.pressed.connect(func() -> void:
		_filters_open = not _filters_open
		_sync_filter_toggle())
	_sync_filter_toggle()

	# 编辑卡组是功能入口不是筛选器：提到 topbar 右侧（与页面标题同层）
	# 顶栏三个入口（返回 / 英雄库 / 编辑卡组）必须同一套材质：
	# 早前「编辑卡组」用 ghost（透明 + 细框），旁边「英雄库」是胶囊，
	# 一排里三种框法，看着像没做完。
	var deck_btn := UI.pill_button(Locale.t("deck_editor.title", {}, "Deck Editor"), UI.FS_SMALL)
	deck_btn.custom_minimum_size = Vector2(112, UI.touch_min_h(40))
	deck_btn.pressed.connect(func() -> void: Router.go("deck_editor"))
	if compact_top:
		deck_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_slot.add_child(deck_btn)

	# 数量文案提到顶栏右侧，与「编辑卡组」同层，省出整行高度给卡队列与详情
	_count_label = UI.label("", UI.FS_SMALL, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	_count_label.clip_text = true
	_count_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_slot.add_child(_count_label)

	# 窄屏改上下排：网格占上半屏，详情面板在下半屏。
	# 原来固定左右双栏（网格 + 352 宽的详情），竖屏 540 逻辑宽里
	# 网格被压到 3 列小卡、详情面板半截跑出屏幕，两边都不可用。
	var body: BoxContainer = UI.vbox(12) if stacked else UI.hbox(18)
	body.size_flags_vertical = Control.SIZE_SHRINK_BEGIN if stacked else Control.SIZE_EXPAND_FILL
	# 必须横向也撑满：只设纵向时 body 宽度等于「网格最小宽 + 侧栏」，
	# 1600 逻辑宽的真机上右侧会剩下 300 多逻辑像素的死白（用户看到的
	# 「卡牌列表右侧一大片空白，然后才是详情栏」就是这个）。
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var scroll := ScrollContainer.new()
	_scroll = scroll
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if stacked:
		# 窄屏只保留「整页」一个滚动：网格按已加载卡牌自然撑开，不在页面里
		# 再嵌一层可滚动区（触屏上两层滚动会互相抢手势，也会让卡牌被详情板盖住）。
		scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_grid = GridContainer.new()
	# 首帧就按方向给定列数：默认 7 列在窄屏第一帧会画到屏幕外，
	# 之后靠 resized 才纠正是「先闪一下五列被切」的来源。
	_grid.columns = 4 if narrow() else 5
	# 幂等连接：走查/热切换时可能两代页面短暂重叠或同实例重复进入 _ready，
	# 直接 connect 会报 "Signal 'size_changed' is already connected"。
	var _relayout_cb := Callable(self, "_relayout")
	if get_viewport().size_changed.is_connected(_relayout_cb):
		get_viewport().size_changed.disconnect(_relayout_cb)
	get_viewport().size_changed.connect(_relayout_cb)
	# 列数必须按网格实际可用宽度算：viewport 宽减掉导航栏和边距只是估算，
	# iOS 横屏（1560 逻辑宽）下会多算 108px，最后整列卡被右侧详情面板压掉一半
	scroll.resized.connect(_relayout)
	# 窄屏列间距收到 8：给竖向滚动条留出 8px，否则滚动条一出现整页就宽出视口
	_grid.add_theme_constant_override("h_separation", 8 if stacked else 12)
	_grid.add_theme_constant_override("v_separation", 12)
	scroll.add_child(_grid)
	# 卡面自己处理 _gui_input，默认 STOP 会吞掉拖拽 → 列表划不动、轻碰就开详情
	UI.drag_scroll(_scroll)
	body.add_child(scroll)
	# 滚到底自动追加：不再靠「加载更多」按钮，也不会一次把全部卡实例化
	scroll.get_v_scroll_bar().value_changed.connect(func(_v: float) -> void: _maybe_extend())
	if stacked:
		# 整页滚到接近底部时同样触发下一页加载
		(page as ScrollContainer).get_v_scroll_bar().value_changed.connect(
				func(_v: float) -> void: _maybe_extend())

	# 详情面板：宽屏常驻右栏；竖屏（手机）不放在页面最下面，
	# 改为点卡牌时弹出居中详情浮层（见 _open_card_popup）。
	if not stacked:
		var side := UI.bare(0)
		_side = side
		side.resized.connect(func() -> void: _fit_preview())
		# 1360 以下右栏 312：网格滚动条出现后仍能把整行收进 1280 视口
		var side_width := 312 if get_viewport_rect().size.x < 1360.0 else 360
		side.custom_minimum_size = Vector2(side_width, 0)
		# 显式撑满：HBox 里默认只按内容高度撑开，侧栏会变成矮板
		side.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_detail = UI.vbox(4)
		_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# 右栏底板：之前 alpha 0.22 的暗玻璃在深水彩背景上几乎隐形，
		# 玩家看到的是"卡牌列表右边一大片空白，然后才蹦出一些文字"——
		# 面板其实是撑满的，只是看不见边界。这里提到 0.42 并在左缘加一道
		# 发丝线：有明确的分区，但仍然是一层玻璃、不是黑框。
		var side_sb := UI.stylebox(Color(UI.SIDE, 0.42), UI.R_LG,
				Color(UI.GOLD, 0.16), 0, 14)
		side_sb.border_width_left = 1
		side_sb.border_width_right = 0
		side_sb.border_width_top = 0
		side_sb.border_width_bottom = 0
		side.add_theme_stylebox_override("panel", side_sb)
		side.add_child(_detail)
		body.add_child(side)
	page_body.add_child(body)

	_relayout()
	_fill_grid()
	_fill_detail()
	# 布局在首帧还没定量宽度，补一次延迟重排，保证列数与可视宽一致
	_relayout.call_deferred()
	_relayout_soon()
	# 窗口从启动尺寸变到真实屏尺寸（Android 2400×1080、桌面拖窗）时也要重排。
	# 之前只在 _build 之后补两帧：真机启动瞬间画布还是 1280 宽，卡按 130 排好，
	# 之后画布变成 1600 再没人重算 —— 网格一直是窄的那一版，右侧留出一大片死白，
	# 这就是「卡牌列表右边一大片空白」的真正原因。
	resized.connect(_relayout_debounced)
	get_window().size_changed.connect(_relayout_debounced)


## 尺寸变化重排要防抖：窗口拖动/旋转会连续触发几十次，每帧重建列宽会抖。
var _relayout_pending := false


func _relayout_debounced() -> void:
	if _relayout_pending:
		return
	_relayout_pending = true
	await get_tree().process_frame
	await get_tree().process_frame
	_relayout_pending = false
	_relayout()


## 更新筛选折叠态与按钮摘要（折叠时也能一眼看到正在用哪些过滤）
func _sync_filter_toggle() -> void:
	if _filter_toggle == null or _filter_details == null:
		return
	_filter_details.visible = _filters_open
	if _filter_plate != null:
		_filter_plate.visible = _filters_open
	var parts: Array[String] = []
	if _owner_filter != "all":
		parts.append(Locale.class_name_of(_owner_filter))
	if _status_filter != "all":
		parts.append(_status_filter)
	if _type_filter >= 0:
		parts.append(_type_name(_type_filter))
	var summary := " · ".join(parts)
	if summary == "":
		summary = Locale.t("card_library.all", {}, "All")
	if _filter_summary != null:
		_filter_summary.text = summary
	# 展开时标题与摘要转金色，作为"已展开"的视觉反馈（代替原来的三角箭头）
	var accent := UI.GOLD_BRIGHT if _filters_open else UI.TEXT_DIM
	if _filter_summary != null:
		_filter_summary.add_theme_color_override("font_color", accent)
	# 箭头跟着折展旋转：收起指右（还有内容可以展开），展开指下（已铺开）
	if _filter_chev != null:
		_filter_chev.pivot_offset = _filter_chev.size * 0.5
		_filter_chev.rotation = PI * 0.5 if _filters_open else 0.0


## 筛选面板内一行：左侧固定 64px 标签 + 右侧自适应 chip 网格
func _filter_row(parent: VBoxContainer, label_text: String) -> HFlowContainer:
	# 用 HFlowContainer 而不是 auto_grid：GridContainer 在父容器窄时会把
	# 列宽压到注释里的最小值 40 以下，把 44px chip 挤变形；FlowContainer
	# 保持每个 chip 的 custom_minimum_size（≥44），放不下就自动折行。
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 6)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tag := UI.label(label_text, UI.FS_SMALL, UI.TEXT_DIM)
	tag.custom_minimum_size = Vector2(64, 30)
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(tag)
	parent.add_child(row)
	return row


func _add_filter_button(row: HFlowContainer, owner: String, text: String) -> void:
	var b := UI.filter_chip(text, _owner_filter == owner, UI.class_color(owner))
	b.custom_minimum_size = Vector2(44, UI.touch_min_h(30))
	b.pressed.connect(func() -> void:
		_owner_filter = owner
		_rebuild())
	row.add_child(b)


func _add_status_button(row: HFlowContainer, status: String, text: String) -> void:
	var b := UI.filter_chip(text, _status_filter == status)
	b.custom_minimum_size = Vector2(44, UI.touch_min_h(30))
	b.pressed.connect(func() -> void:
		_status_filter = status
		_rebuild())
	row.add_child(b)


func _add_type_button(row: HFlowContainer, type_id: int, text: String) -> void:
	var b := UI.filter_chip(text, _type_filter == type_id)
	b.custom_minimum_size = Vector2(44, UI.touch_min_h(30))
	b.pressed.connect(func() -> void:
		_type_filter = type_id
		_rebuild())
	row.add_child(b)


func _visible_cards() -> Array[CardData]:
	var out: Array[CardData] = []
	var owned := Decks.owned_ids()
	var trial := Decks.trial_ids()
	for c in Database.all_cards():
		if _owner_filter != "all" and c.owner != _owner_filter:
			continue
		if _type_filter >= 0 and c.type != _type_filter:
			continue
		var is_owned := owned.has(c.base_id)
		var is_trial := trial.has(c.base_id) and not is_owned
		match _status_filter:
			"owned":
				if not is_owned:
					continue
			"trial":
				if not is_trial:
					continue
			"unowned":
				if is_owned or is_trial:
					continue
			"wishlist":
				if not Meta.is_favorite(c.base_id):
					continue
		out.append(c)
	return out


func _fill_grid() -> void:
	for child in _grid.get_children():
		child.queue_free()
	var cards := _visible_cards()
	var owned := Decks.owned_ids()
	var trial := Decks.trial_ids()
	if _count_label != null:
		# 三个数分开写：拥有多少、当周试用多少、图鉴总共多少
		# 之前只有一个「全部卡牌 (196)」，玩家会误以为这些卡自己都已经有了
		if get_viewport_rect().size.x < 1150.0:
			# 中窄宽度：三个中文词组排开会把「英雄库 / 编辑卡组」挤出顶栏
			# （实测 900 宽下标题被截成「卡」、计数只剩「串(196)」），改短格式
			_count_label.text = "%d / %d" % [owned.size(), Database.all_cards().size()]
		else:
			_count_label.text = "%s · %s %d · %s" % [
				Locale.t("card_library.owned_count", {"count": str(owned.size())},
						"Owned %d" % owned.size()),
				Locale.t("card_library.trial", {}, "Trial"), trial.size(),
				Locale.t("card_library.all_cards_count",
						{"count": str(Database.all_cards().size())},
						"All %d" % Database.all_cards().size())]
	if cards.is_empty() and _status_filter == "wishlist":
		var empty := UI.vbox(8)
		empty.custom_minimum_size = Vector2(0, 120)
		empty.add_child(UI.title(Locale.t("card_library.wishlist_empty", {},
				"Wishlist is empty"), UI.FS_H3, UI.TEXT_DIM))
		empty.add_child(UI.label(Locale.t("card_library.wishlist_hint", {},
				"Tap \"Add to wishlist\" in a card's details"), UI.FS_SMALL, UI.TEXT_DIM))
		_grid.columns = 1
		_grid.add_child(empty)
		return
	# 首次进入（或筛选后原先选中的卡已不在结果里）自动选中第一张：
	# 否则右侧预览面板只剩一行提示，玩家看到的是"预览区没画出来"。
	# 只改选中状态，不在这里渲染详情——此刻下面的卡片还没 add_child，
	# 提前渲染会错过网格的建卡流程（曾导致 collection·card:B004 被判 dead）。
	if _selected == null or not cards.any(func(c: CardData) -> bool: return c.uid == _selected.uid):
		_selected = cards[0]
	var gm := _grid_metrics()
	var gsize := Vector2(float(gm["w"]), round(float(gm["w"]) * CardView.ASPECT))
	for c in cards.slice(0, mini(_render_limit, cards.size())):
		var view := CardView.new()
		view.setup(c, "small", false)
		view.resize_to(gsize)
		view.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var is_owned := owned.has(c.base_id)
		if is_owned:
			view.badge = "owned"
		elif trial.has(c.base_id):
			view.badge = "trial"
		else:
			view.locked = true
		view.clicked.connect(func(uid: String) -> void:
			_selected = Database.template(uid)
			if narrow():
				_open_card_popup()
			else:
				_fill_detail())
		_grid.add_child(view)
	# 「加载更多」必须挂在网格外：塞进 GridContainer 会占掉一个格子，
	# 网格列宽重算后卡面被压窄、卡面内部布局错位（实测美术偏移、卡名被裁）。
	_update_load_more(cards.size())
	# 每次重建都要补一次：卡位是这里 new 出来的，不补它们按下去就不动
	UI.polish_tree(self)


## 竖屏：点卡牌弹出居中详情浮层（宽屏仍是右侧常驻详情栏）
func _open_card_popup() -> void:
	if _selected == null or not narrow():
		return
	if _popup != null and is_instance_valid(_popup):
		_fill_detail()
		return
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.z_index = 100
	add_child(dim)
	_popup = dim
	# 点暗底空白处关闭；点面板内部由面板消费，不会误关
	dim.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed:
			_close_card_popup())
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_PASS
	dim.add_child(center)
	var vp := get_viewport_rect().size
	var panel := UI.dialog_panel(minf(500.0, vp.x - 56.0))
	center.add_child(panel)
	var box := UI.vbox(8)
	panel.add_child(box)
	var head := UI.hbox(6)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var close := UI.ghost_button("✕", UI.FS_BODY)
	close.custom_minimum_size = Vector2(UI.touch_min_h(44), UI.touch_min_h(44))
	UI.set_tip(close, Locale.t("common.close", {}, "Close"))
	close.pressed.connect(func() -> void: _close_card_popup())
	head.add_child(close)
	box.add_child(head)
	_detail = UI.vbox(4)
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(_detail)
	_fill_detail()


func _close_card_popup() -> void:
	if _popup != null and is_instance_valid(_popup):
		_popup.queue_free()
	_popup = null
	_detail = null


func _fill_detail() -> void:
	if _detail == null or not is_instance_valid(_detail):
		return
	for child in _detail.get_children():
		child.queue_free()
	if _selected == null:
		_detail.add_child(UI.label(Locale.t("card_library.select_hint", {},
				"Select a card to see details"), UI.FS_SMALL, UI.TEXT_DIM))
		return
	var c := _selected
	var head := UI.vbox(2)
	head.add_child(UI.title(Locale.card_name(c), UI.FS_H3, UI.TEXT))
	var rarity_col := Enums.rarity_color(c.rarity)
	var meta_row := UI.hbox(6)
	meta_row.add_child(UI.label(Locale.class_name_of(c.owner), UI.FS_SMALL, UI.TEXT_DIM))
	meta_row.add_child(UI.label("·", UI.FS_SMALL, UI.TEXT_DIM))
	meta_row.add_child(UI.label(Locale.rarity_name(c.rarity), UI.FS_SMALL, rarity_col))
	meta_row.add_child(UI.label("·", UI.FS_SMALL, UI.TEXT_DIM))
	meta_row.add_child(UI.label(_type_name(c.type), UI.FS_SMALL, UI.TEXT_DIM))
	if c.is_minion():
		meta_row.add_child(UI.label("%d⚔%d ✚%d" % [c.cost, c.attack, c.health],
				UI.FS_SMALL, UI.TEXT_DIM))
	head.add_child(meta_row)

	var owned := Decks.owned_ids()
	var trial := Decks.trial_ids()
	var state_text := Locale.t("card_library.unowned", {}, "Not owned")
	var state_col := UI.TEXT_DIM
	if owned.has(c.base_id):
		state_text = Locale.t("card_library.owned", {}, "Owned")
		state_col = UI.OK_GREEN
	elif trial.has(c.base_id):
		state_text = Locale.t("card_library.trial", {}, "Trial")
		state_col = UI.JADE
	var state_row := UI.hbox(8)
	state_row.add_child(UI.label(state_text, UI.FS_SMALL, state_col))
	if owned.has(c.base_id):
		var counts := Meta.card_count(c.base_id)
		if counts > 1:
			state_row.add_child(UI.label(Locale.t("card_library.owned_count_x",
					{"n": str(counts)}, "Owned ×%d" % counts), UI.FS_TINY, UI.OK_GREEN))
	head.add_child(state_row)
	_detail.add_child(head)

	# 横向详情：左卡面、右描述与操作，避免纵向堆叠超出视口，
	# 用户无需在详情区上下滚动就能看到全部内容。
	var lower := UI.hbox(10)
	# 卡面用满幅立绘的 small 版式：detail 区已在右侧单独写卡名/描述，
	# 若用 preview 版式会为不画的描述预留一大块空底，卡面像没画完。
	_preview = CardView.new()
	_preview.setup(c, "small", false)
	_preview.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lower.add_child(_preview)

	var info := UI.vbox(6)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(UI.multiline_label(Locale.card_desc(c), UI.FS_SMALL, UI.TEXT))
	info.add_child(UI.multiline_label(Locale.card_flavor(c), UI.FS_TINY, UI.TEXT_DIM))

	var actions := UI.hbox(6)
	if owned.has(c.base_id) and c.rarity == Enums.COMMON:
		var dust_btn := UI.accent_button(Locale.t("card_library.dust_action", {},
				"Disenchant"), "danger", UI.FS_TINY)
		dust_btn.custom_minimum_size = Vector2(0, UI.touch_min_h(34))
		dust_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		dust_btn.pressed.connect(func() -> void: _disenchant(c))
		actions.add_child(dust_btn)
	var fav := Meta.is_favorite(c.base_id)
	var fav_btn := UI.button(Locale.t("card_library.wishlist_remove" if fav
			else "card_library.wishlist_add", {}, "Remove from wishlist" if fav
			else "Add to wishlist"), UI.FS_TINY)
	fav_btn.custom_minimum_size = Vector2(0, UI.touch_min_h(34))
	fav_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var base_id := c.base_id
	fav_btn.pressed.connect(func() -> void:
		Meta.toggle_favorite(base_id)
		_fill_detail())
	actions.add_child(fav_btn)
	if not owned.has(c.base_id):
		var go := UI.pill_button(Locale.t("shop.title", {}, "Shop"), UI.FS_TINY)
		go.custom_minimum_size = Vector2(0, UI.touch_min_h(34))
		go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		go.pressed.connect(func() -> void: Router.go("shop"))
		actions.add_child(go)
	info.add_child(actions)
	lower.add_child(info)
	_detail.add_child(lower)
	_fit_preview()
	_fit_preview_soon()
	_fit_preview.call_deferred()


## 布局还没跑完时子节点高度全是 0，等两帧再量一次，卡面尺寸才是终值
func _fit_preview_soon() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	_fit_preview()


## 卡面按「宽度」和「面板剩余高度」双向约束：2:3 比例不变，整张卡始终在面板里完整可见。
## 竖屏时面板矮，卡就跟着缩小，而不是按 300 宽画出去被裁掉下半张。
func _fit_preview() -> void:
	if _preview == null or not is_instance_valid(_preview):
		return
	var cw := 128.0
	if not narrow():
		# 之前上限 122：为了给 6 列网格腾宽把预览卡压成小图，
		# 详情栏里一张 122 宽的小卡配一栏 312 宽的文字，右侧全空。
		# 现在网格按卡宽下限反算列数，预览卡可以吃满侧栏宽度。
		var side_w := 312.0 if get_viewport_rect().size.x < 1360.0 else 360.0
		# 侧栏里除卡面还有标题/属性/状态/描述/两枚按钮，约 200 逻辑像素；
		# 用 400 扣掉这块固定高度 + 顶栏，卡面才不会顶出面板下沿
		var left_h := maxf(160.0, get_viewport_rect().size.y - 400.0)
		# 卡面与右侧描述是同一行（lower = hbox），卡面一旦吃满 side_w，
		# 描述栏只剩几十像素，中文两行就被裁在面板右缘外。
		# 按 46% 分栏：卡面 165 高 266，描述至少留 165 宽。
		cw = clampf(minf(side_w * 0.46, left_h / CardView.ASPECT), 96.0, 190.0)
	elif _popup != null and is_instance_valid(_popup):
		# 浮层内容宽约 384：左卡面 120 + 间距 + 右栏描述/操作，一屏放得下
		cw = 120.0
	_preview.resize_to(Vector2(cw, round(cw * CardView.ASPECT)))


## 列数按可用宽度算，宽屏不留大片空白，窄屏也不挤出横条
func _relayout_soon() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	_relayout()


## 网格的列数与单卡宽度：由「可用宽度 ÷ 卡宽下限」反算，而不是固定 6 列。
##
## 旧实现对 cols 做了 3~6 的硬夹、卡宽固定 110：1280 宽屏下 6×110 只占 690，
## 右边硬生生空出一大块（用户看到的就是「卡牌列表右侧一大片空白，
## 然后才是详情栏」）。现在卡宽按列数摊满可用宽，卡从 110 长到 140~170，
## 立绘、名字、攻防圈才看得清。
func _grid_metrics() -> Dictionary:
	# 只按「视口 - 左右留白 - 侧栏」推算可用宽，绝不从 content/scroll 自身取宽。
	#
	# 为什么：GridContainer 的自身最小宽 = 列数 × 卡宽，而卡宽又是按可用宽算出来的。
	# 一旦拿 content.size.x 当输入，就形成正反馈——列一多，grid 最小宽变大，
	# content 被撑得更宽，下一帧又算出更多列，直到整个内容区溢出屏幕右边界
	# （真机实测 content 被撑到 1653，视口只有 1600，侧栏直接被挤到屏幕外）。
	# 视口宽是唯一不会被内容反向影响的量，所以以它为基准。
	var vw := get_viewport_rect().size.x
	var pad_side := 150.0
	if content != null and is_instance_valid(content):
		var cx := content.global_position.x
		if cx > 0.0:
			pad_side = cx
	var side_w := 312.0 if vw < 1360.0 else 360.0
	var avail := vw - pad_side * 2.0 - side_w - 18.0 - 6.0
	if narrow():
		# 竖屏视口窄：3 列大卡比 5 列小卡好读，最多 4 列
		avail = vw - 44.0
	avail = maxf(avail, 240.0)
	var cols := int(floor((avail + GRID_GAP) / (GRID_CARD_MIN.x + GRID_GAP)))
	cols = clampi(cols, 2, 4 if narrow() else 10)
	var w := (avail - GRID_GAP * float(cols - 1)) / float(cols)
	return {"cols": cols, "w": clampf(w, GRID_CARD_MIN.x, GRID_CARD_MAX)}


func _relayout() -> void:
	# 页面重建后旧网格可能已释放，size_changed 还会回调到旧实例上
	if _grid == null or not is_instance_valid(_grid):
		return
	var m := _grid_metrics()
	var cols: int = m["cols"]
	var cw: float = m["w"]
	if _grid.columns != cols:
		_grid.columns = cols
	_grid.add_theme_constant_override("h_separation", int(GRID_GAP))
	_grid.add_theme_constant_override("v_separation", int(GRID_GAP))
	# 已建好的卡牌跟着新卡宽重排；窗口尺寸变化也走这条路径，不必整页重建
	var target := Vector2(cw, round(cw * CardView.ASPECT))
	var changed := false
	for child in _grid.get_children():
		if child is CardView:
			var v := child as CardView
			if (v.size - target).length() > 0.5:
				v.resize_to(target)
				changed = true
	if changed:
		# 改的是 custom_minimum_size，容器要重排一次才按新格宽落位
		_grid.queue_sort()


## 分解一张已拥有的普通卡：源端返 5 钻 + 1 金，然后刷新页面
func _disenchant(c: CardData) -> void:
	var res: Dictionary = await Meta.disenchant_card(c.base_id)
	if not bool(res.get("ok", false)):
		toast(Locale.t("card_library.dust_failed", {}, "Can't disenchant this card"))
		return
	if bool(res.get("pending", false)):
		# RK-19/F1：离线分解不再即时到账——服务端账本校验后幂等入账，
		# 本地不扣卡、不发钻。如实告知「待入账」。
		toast(Locale.t("card_library.dust_pending", {},
				"Disenchant queued — settles when online"))
		return
	toast(Locale.t("card_library.dust_done", {
			"gems": str(int(res.get("gems", 0))),
			"gold": str(int(res.get("gold", 0)))},
			"+%d gems, +%d gold" % [int(res.get("gems", 0)), int(res.get("gold", 0))]))
	_rebuild()


func _type_name(t: int) -> String:
	match t:
		Enums.SPELL:
			return Locale.t("card_library.type_spell", {}, "Spell")
		Enums.WEAPON:
			return Locale.t("card_library.type_weapon", {}, "Weapon")
		_:
			return Locale.t("card_library.type_minion", {}, "Minion")


func _rebuild() -> void:
	# 详情浮层挂在 self 上而不是 content 下，重建页面时要一并关掉
	_close_card_popup()
	_render_limit = _page_size()
	for child in content.get_children():
		child.queue_free()
	await get_tree().process_frame
	_build()

## 选中态筛选按钮：三个状态都要覆盖。
## 只写 normal 时，鼠标悬停/按下会回落到主题默认样式，选中的高亮会「闪掉」，
## 同类按钮之间表现也不一致。

## 「加载更多」：放在 content 末尾（网格之外）。
## 塞进 GridContainer 会占一个格子并改变列宽，卡面被压窄后内部排版错位。
var _more_btn: Button = null

func _update_load_more(total: int) -> void:
	if _more_btn == null or not is_instance_valid(_more_btn):
		_more_btn = UI.button("", UI.FS_SMALL)
		_more_btn.custom_minimum_size = Vector2(0, 40)
		_more_btn.pressed.connect(func() -> void:
			_render_limit += _page_size()
			_fill_grid())
		content.add_child(_more_btn)
	# 改为滚动自动加载，按钮常隐
	_more_btn.visible = false

## 距底部不足半屏时自动补下一页（自动折叠，无按钮）
func _maybe_extend() -> void:
	var sc = get("_scroll")
	if sc == null or not is_instance_valid(sc):
		return
	var bar: VScrollBar = (sc as ScrollContainer).get_v_scroll_bar()
	if bar == null:
		return
	if bar.value + bar.page < bar.max_value - bar.page * 0.5:
		return
	if _render_limit >= _visible_cards().size():
		return
	_render_limit += _page_size()
	_fill_grid()
