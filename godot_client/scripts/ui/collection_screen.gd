## 卡牌图鉴：按学派 / 类型筛选，点开看详情。
extends ScreenBase

var _owner_filter: String = "all"
## all / owned / trial / unowned —— 对齐源端 card_library 的拥有状态筛选
var _status_filter: String = "all"
var _type_filter: int = -1
## 网格里的卡面尺寸（手牌比例 126:178）
const GRID_CARD := Vector2(110, 155)
## 右侧详情的大卡面（同样比例，只是放大）
const PREVIEW_CARD := Vector2(300, 424)
var _grid: GridContainer
var _scroll: ScrollContainer
var _detail: VBoxContainer
var _side: Control
var _preview: CardView = null
var _selected: CardData = null
var _count_label: Label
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
	content.add_child(topbar(Locale.t("card_library.title", {}, "Card Library")))

	content.add_child(_group_caption(Locale.t("card_library.group_class", {}, "Class")))
	var filters := UI.auto_grid(76, 9, 6)
	_add_filter_button(filters, "all", Locale.t("card_library.all", {}, "All"))
	for owner in Enums.OWNERS:
		_add_filter_button(filters, owner, Locale.class_name_of(owner))
	content.add_child(filters)

	# 拥有状态：卡池是「初始卡 + 每周试用 8 张 + 商店购买」，其余只能看不能用
	content.add_child(_group_caption(Locale.t("card_library.group_status", {}, "Ownership")))
	var status_row := UI.auto_grid(88, 8, 6)
	_add_status_button(status_row, "all", Locale.t("card_library.all", {}, "All"))
	_add_status_button(status_row, "owned", Locale.t("card_library.owned", {}, "Owned"))
	_add_status_button(status_row, "trial", Locale.t("card_library.trial", {}, "Trial"))
	_add_status_button(status_row, "unowned", Locale.t("card_library.unowned", {}, "Not owned"))
	_add_status_button(status_row, "wishlist", Locale.t("card_library.wishlist_count",
			{"count": str(Meta.favorites.size())},
			"Wishlist (%d)" % Meta.favorites.size()))
	content.add_child(status_row)

	content.add_child(_group_caption(Locale.t("card_library.group_type", {}, "Card Type")))
	var type_row := UI.auto_grid(84, 8, 6)
	_add_type_button(type_row, -1, Locale.t("card_library.all_cards", {}, "All Cards"))
	_add_type_button(type_row, Enums.MINION, Locale.t("card_library.type_minion", {}, "Minion"))
	_add_type_button(type_row, Enums.SPELL, Locale.t("card_library.type_spell", {}, "Spell"))
	_add_type_button(type_row, Enums.WEAPON, Locale.t("card_library.type_weapon", {}, "Weapon"))
	content.add_child(type_row)
	# 编辑卡组是功能入口不是筛选器：从类型行移出，与数量标签合成动作行
	var deck_btn := UI.button(Locale.t("deck_editor.title", {}, "Deck Editor"), UI.FS_SMALL)
	deck_btn.custom_minimum_size = Vector2(112, 38)
	deck_btn.pressed.connect(func() -> void: Router.go("deck_editor"))
	var action_row := UI.hbox(10)
	action_row.add_child(deck_btn)
	var action_spacer := Control.new()
	action_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	action_row.add_child(action_spacer)
	# 数量文案不放进网格：网格按列宽均分，它会占掉一格把「编辑卡组」挤出行，
	# 而且窄屏下这段文字会被截断（只剩一个「已」字）。单独一行右对齐。
	_count_label = UI.label("", UI.FS_SMALL, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	_count_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	action_row.add_child(_count_label)
	content.add_child(action_row)

	# 窄屏改上下排：网格占上半屏，详情面板在下半屏。
	# 原来固定左右双栏（网格 + 352 宽的详情），竖屏 540 逻辑宽里
	# 网格被压到 3 列小卡、详情面板半截跑出屏幕，两边都不可用。
	var stacked := narrow()
	var body: BoxContainer = UI.vbox(12) if stacked else UI.hbox(18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var scroll := ScrollContainer.new()
	_scroll = scroll
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_grid = GridContainer.new()
	# 首帧就按方向给定列数：默认 7 列在窄屏第一帧会画到屏幕外，
	# 之后靠 resized 才纠正是「先闪一下五列被切」的来源。
	_grid.columns = 4 if narrow() else 7
	get_viewport().size_changed.connect(_relayout)
	# 列数必须按网格实际可用宽度算：viewport 宽减掉导航栏和边距只是估算，
	# iOS 横屏（1560 逻辑宽）下会多算 108px，最后整列卡被右侧详情面板压掉一半
	scroll.resized.connect(_relayout)
	_grid.add_theme_constant_override("h_separation", 12)
	_grid.add_theme_constant_override("v_separation", 12)
	scroll.add_child(_grid)
	body.add_child(scroll)
	# 滚到底自动追加：不再靠「加载更多」按钮，也不会一次把全部卡实例化
	scroll.get_v_scroll_bar().value_changed.connect(func(_v: float) -> void: _maybe_extend())

	var side := UI.panel(UI.SIDE, 14, UI.LINE)
	_side = side
	side.resized.connect(func() -> void: _fit_preview())
	side.custom_minimum_size = Vector2(0 if stacked else 352, 0)
	if stacked:
		# 上下排时详情不能吃满剩余高度，给网格留出可视区
		side.custom_minimum_size.y = 300
	# 必须显式撑满：HBox 里默认只按内容高度撑开，侧栏会变成 396 高的
	# 一块矮板，底下露出网格背景；卡面也因为这个错误的高度被压到最小。
	side.size_flags_vertical = Control.SIZE_EXPAND_FILL if not stacked else Control.SIZE_FILL
	# 详情里塞了大卡面，矮窗口要能滚，否则卡底被裁（又一次"显示不全"）
	var side_scroll := ScrollContainer.new()
	side_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_detail = UI.vbox(10)
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side_scroll.add_child(_detail)
	side.add_child(side_scroll)
	body.add_child(side)
	content.add_child(body)

	_relayout()
	_fill_grid()
	_fill_detail()
	# 布局在首帧还没定量宽度，补一次延迟重排，保证列数与可视宽一致
	_relayout.call_deferred()
	_relayout_soon()


## 筛选分组小标：统一走 UI.section（金杠小节头），不再自建
func _group_caption(text: String) -> Control:
	return UI.section(text)


func _add_filter_button(row: GridContainer, owner: String, text: String) -> void:
	var b := UI.button(text, UI.FS_SMALL)
	b.custom_minimum_size = Vector2(80, 38)
	if _owner_filter == owner:
		_chip_selected(b, Color(UI.class_color(owner), 0.35))
	b.pressed.connect(func() -> void:
		_owner_filter = owner
		_rebuild())
	row.add_child(b)


func _add_status_button(row: GridContainer, status: String, text: String) -> void:
	var b := UI.button(text, UI.FS_SMALL)
	b.custom_minimum_size = Vector2(88, 38)
	if _status_filter == status:
		_chip_selected(b, Color(UI.GOLD, 0.25))
	b.pressed.connect(func() -> void:
		_status_filter = status
		_rebuild())
	row.add_child(b)


func _add_type_button(row: GridContainer, type_id: int, text: String) -> void:
	var b := UI.button(text, UI.FS_SMALL)
	b.custom_minimum_size = Vector2(88, 38)
	if _type_filter == type_id:
		_chip_selected(b, Color(UI.GOLD, 0.25))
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
	for c in cards.slice(0, mini(_render_limit, cards.size())):
		var view := CardView.new()
		view.setup(c, "small", false)
		view.resize_to(GRID_CARD)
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
			_fill_detail())
		_grid.add_child(view)
	# 「加载更多」必须挂在网格外：塞进 GridContainer 会占掉一个格子，
	# 网格列宽重算后卡面被压窄、卡面内部布局错位（实测美术偏移、卡名被裁）。
	_update_load_more(cards.size())


func _fill_detail() -> void:
	for child in _detail.get_children():
		child.queue_free()
	if _selected == null:
		_detail.add_child(UI.label(Locale.t("card_library.select_hint", {},
				"Select a card to see details"), UI.FS_SMALL, UI.TEXT_DIM))
		return
	var c := _selected
	_detail.add_child(UI.title(Locale.card_name(c), UI.FS_H3, UI.TEXT))
	# 类型/稀有度 + 身材压成一行：原来占两行约 60px，
	# 而首屏总共只有 430px，卡面和描述因此被挤出可视区。
	# 稀有度单独上色（白/蓝/紫/橙），其余元信息保持暗灰——
	# 此前整行 FS_TINY 同色，稀有度这个收集信号被淹没。
	var rarity_col := Color("#b9c2cc")
	if c.rarity == Enums.RARE:
		rarity_col = Color("#4a9dd6")
	elif c.rarity == Enums.EPIC:
		rarity_col = Color("#a86fd6")
	elif c.rarity == Enums.LEGENDARY:
		rarity_col = Color("#e8a33d")
	var meta_row := UI.hbox(6)
	meta_row.add_child(UI.label(Locale.class_name_of(c.owner), UI.FS_SMALL, UI.TEXT_DIM))
	meta_row.add_child(UI.label("·", UI.FS_SMALL, UI.TEXT_DIM))
	meta_row.add_child(UI.label(Locale.rarity_name(c.rarity), UI.FS_SMALL, rarity_col))
	meta_row.add_child(UI.label("·", UI.FS_SMALL, UI.TEXT_DIM))
	meta_row.add_child(UI.label(_type_name(c.type), UI.FS_SMALL, UI.TEXT_DIM))
	if c.is_minion():
		meta_row.add_child(UI.label("%d⚔%d ✚%d" % [c.cost, c.attack, c.health],
				UI.FS_SMALL, UI.TEXT_DIM))
	_detail.add_child(meta_row)

	# 拥有状态（同一行里带上重复张数，省一行高度留给卡面）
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
	_detail.add_child(state_row)

	# 卡面：宽度跟侧栏实际宽度走，锁 2:3 并居中 —— 整张卡完整可见，
	# 不再用固定 300×424 逼玩家滚动才能看到下半张。
	var avail_w := 300.0
	if _detail != null and _detail.size.x > 1.0:
		avail_w = _detail.size.x
	elif _side != null and _side.size.x > 1.0:
		avail_w = _side.size.x - 36.0
	# 窄屏预览压到 140 宽：上下排版时详情面板只有 300 高，
	# 300 宽的大卡面（424 高）必然被裁掉下半张
	var cw := clampf(avail_w - 4.0, 120.0, 300.0 if not narrow() else 140.0)
	# 窄屏（上下排版）不画大卡面：详情面板只有 300 高，
	# 300 宽卡面 424 高必然裁掉下半张；卡名/身材/描述上面都已给出。
	if not narrow():
		_preview = CardView.new()
	# 卡面内不再重复画规则描述：详情面板上方已用文字完整给出，
	# 卡面再画一遍既重复又放不下（170 宽只有 2 行，末尾被切）。
	# 关掉后卡面只需容纳插画与攻防，才能整张放进首屏而不裁底。
		_preview.setup(c, "preview", false)
		_preview.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_detail.add_child(_preview)
		_fit_preview()
		_fit_preview_soon()

	# 规则描述：卡面已不画，这里是唯一的完整文本来源，必须可换行、不截断
	var desc_text := UI.label(Locale.card_desc(c), UI.FS_SMALL, UI.TEXT)
	desc_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.add_child(desc_text)

	var flavor := UI.label(Locale.card_flavor(c), UI.FS_TINY, UI.TEXT_DIM)
	flavor.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.add_child(flavor)

	# 动作区：看过卡面之后再决定怎么处理，所以统一压到最下面、逐行铺满
	if owned.has(c.base_id) and c.rarity == Enums.COMMON:
		var dust_btn := UI.ghost_button(Locale.t("card_library.dust_action", {},
				"Disenchant"), UI.FS_SMALL)
		dust_btn.custom_minimum_size = Vector2(0, UI.touch_min_h(38))
		dust_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		dust_btn.pressed.connect(func() -> void: _disenchant(c))
		_detail.add_child(dust_btn)

	var fav := Meta.is_favorite(c.base_id)
	var fav_btn := UI.button(Locale.t("card_library.wishlist_remove" if fav
			else "card_library.wishlist_add", {}, "Remove from wishlist" if fav
			else "Add to wishlist"), UI.FS_SMALL)
	fav_btn.custom_minimum_size = Vector2(0, UI.touch_min_h(38))
	fav_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var base_id := c.base_id
	fav_btn.pressed.connect(func() -> void:
		Meta.toggle_favorite(base_id)
		_fill_detail())
	_detail.add_child(fav_btn)

	if not owned.has(c.base_id):
		var go := UI.button(Locale.t("shop.title", {}, "Shop"), UI.FS_SMALL)
		go.custom_minimum_size = Vector2(0, UI.touch_min_h(38))
		go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		go.pressed.connect(func() -> void: Router.go("shop"))
		_detail.add_child(go)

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
	var avail_w := 300.0
	if _detail != null and is_instance_valid(_detail) and _detail.size.x > 1.0:
		avail_w = _detail.size.x
	elif _side != null and is_instance_valid(_side) and _side.size.x > 1.0:
		avail_w = _side.size.x - 36.0
	var cw := clampf(avail_w - 4.0, 150.0, 300.0)
	var others := 0.0
	var rows := 0
	if _side != null and is_instance_valid(_side) and _side.size.y > 160.0:
		# 只量卡面「上方」的内容（卡名/类型/状态）留给卡面多少空间。
		# 下方的风味与按钮在可滚动容器里，允许滚出首屏——
		# 以前把按钮也算进预留、还额外加 rows*10+20 的余量，
		# 1280 宽桌面上卡面被压到 132 宽，整栏右侧全是空白。
		if _detail != null and is_instance_valid(_detail):
			var passed := false
			for ch in _detail.get_children():
				if ch == _preview:
					passed = true
					continue
				if passed or not (ch is Control):
					continue
				others += (ch as Control).size.y
				rows += 1
		if others > 20.0:
			# 只补真实的分隔间距（每行 10），不再额外加 48 这种拍出来的余量：
			# 原来 others 被放大 98px，可用高度算成 124，而下面的下限又把它
			# 抬到 271 —— 卡面必然溢出面板，卡底攻防圈被裁掉（显示不全）。
			others += 10.0 * float(rows)
			# 卡面下方还要放「规则描述 + 风味 + 按钮」，按实际行数预留，
			# 不能再拍一个固定值（之前固定 56，实际需求 120+，卡面被裁底）。
			var below := 150.0
			var by_h := (_side.size.y - others - below) / CardView.ASPECT
			# 下限 132 → 110：110 宽时卡名仍可读（缩字号后），插画和攻防完整。
			# 原则：首屏必须是「整张卡」，宁可小也不能缺一块。
			cw = clampf(minf(cw, by_h), 110.0, 300.0)
	_preview.resize_to(Vector2(cw, round(cw * CardView.ASPECT)))


## 列数按可用宽度算，宽屏不留大片空白，窄屏也不挤出横条
func _relayout_soon() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	_relayout()


func _relayout() -> void:
	# 页面重建后旧网格可能已释放，size_changed 还会回调到旧实例上
	if _grid == null or not is_instance_valid(_grid):
		return
	var vw := get_viewport_rect().size.x
	var avail := vw - 352.0 - 18.0 - 168.0
	if _scroll != null and is_instance_valid(_scroll) and _scroll.size.x > 0.0:
		avail = _scroll.size.x
	# 网格自身宽度可能已经包含「被内容撑出去」的部分，超过视口时按视口算，
	# 否则列数会按溢出后的宽度算，最后一列永远被屏幕切掉
	if vw > 0.0 and avail > vw:
		avail = vw
	# 窄屏直接用视口宽算列数：_scroll.size.x 可能已被内容撑到画布外，
	# 按它算会多出一列、最后一列永远被屏幕切掉。
	if narrow():
		var usable := get_viewport_rect().size.x - 44.0
		var nc := clampi(int((usable + 12.0) / (GRID_CARD.x + 12.0)), 2, 6)
		if _grid.columns != nc:
			_grid.columns = nc
		return
	var cols := clampi(int((avail + 12.0) / (GRID_CARD.x + 12.0)), 3, 12)
	if _grid.columns != cols:
		_grid.columns = cols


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
	_render_limit = _page_size()
	for child in content.get_children():
		child.queue_free()
	await get_tree().process_frame
	_build()

## 选中态筛选按钮：三个状态都要覆盖。
## 只写 normal 时，鼠标悬停/按下会回落到主题默认样式，选中的高亮会「闪掉」，
## 同类按钮之间表现也不一致。
static func _chip_selected(b: Button, bg: Color) -> void:
	for st in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(st, UI.stylebox(bg, 8, UI.GOLD, 1, 10))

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
