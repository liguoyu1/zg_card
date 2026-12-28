## 基础卡教学（/battle/training → 基础出牌）
##
## 对齐 Flutter 版 BasicCardScreen：把各英雄预设卡组里的卡去重后按费用排开，
## 可按学派筛，点卡看费用/类型/攻防/关键词/描述 —— 新手认牌面的地方。
extends ScreenBase

var _owner_filter: String = "all"
var _grid: GridContainer
var _detail: VBoxContainer
var _selected: CardData = null
var _count_label: Label


func _build() -> void:
	_render_limit = _page_size()
	content.add_child(topbar(Locale.t("basic_card.title", {}, "Basic Cards"), "training"))

	var filters := UI.responsive_row(6)
	_add_filter(filters, "all", Locale.t("card_library.all", {}, "All"))
	for owner in Enums.OWNERS:
		_add_filter(filters, owner, Locale.class_name_of(owner))
	_count_label = UI.label("", UI.FS_SMALL, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	_count_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filters.add_child(_count_label)
	content.add_child(filters)

	var narrow := get_viewport_rect().size.x < 760.0
	var body: BoxContainer = UI.vbox(12) if narrow else UI.hbox(16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_grid = GridContainer.new()
	_grid.columns = 3 if narrow else 8
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(_grid)
	body.add_child(scroll)
	# 滚到底自动追加：不再靠「加载更多」按钮，也不会一次把全部卡实例化
	_scroll = scroll
	scroll.get_v_scroll_bar().value_changed.connect(func(_v: float) -> void: _maybe_extend())

	var side := UI.panel(UI.SIDE, 14, UI.LINE)
	side.custom_minimum_size = Vector2(0 if narrow else 320, 0)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail = UI.vbox(10)
	side.add_child(_detail)
	body.add_child(side)

	content.add_child(body)

	_fill_grid()
	_fill_detail()


func _basic_cards() -> Array[CardData]:
	var seen := {}
	var out: Array[CardData] = []
	for hero in Database.all_heroes():
		for c in Database.preset_deck(hero.class_id):
			if seen.has(c.base_id):
				continue
			seen[c.base_id] = true
			var tmpl := Database.template(c.base_id)
			if tmpl != null:
				out.append(tmpl)
	out.sort_custom(func(a: CardData, b: CardData) -> bool:
		if a.cost == b.cost:
			return a.base_id < b.base_id
		return a.cost < b.cost)
	return out


func _add_filter(row: Container, owner: String, text: String) -> void:
	var b := UI.filter_chip(text, _owner_filter == owner, UI.class_color(owner))
	b.custom_minimum_size = Vector2(78, UI.touch_min_h(36))
	b.pressed.connect(func() -> void:
		_owner_filter = owner
		_rebuild_grid())
	row.add_child(b)


func _visible_cards() -> Array[CardData]:
	var out: Array[CardData] = []
	for c in _basic_cards():
		if _owner_filter != "all" and c.owner != _owner_filter:
			continue
		out.append(c)
	return out


var _scroll: ScrollContainer = null
const PAGE_SIZE_WIDE := 35
const PAGE_SIZE_NARROW := 16
var _render_limit: int = PAGE_SIZE_WIDE

## 首屏张数按方向取：桌面一行 7 列，42 张正好铺满可视区；
## 手机 4 列，24 张一屏，再多的按需追加（两者都远低于全量 196）。
func _page_size() -> int:
	return PAGE_SIZE_NARROW if narrow() else PAGE_SIZE_WIDE

func _fill_grid() -> void:
	for child in _grid.get_children():
		child.queue_free()
	var cards := _visible_cards()
	if _count_label != null:
		_count_label.text = Locale.t("card_library.all_cards_count", {"count": cards.size()},
				"%d cards" % cards.size())
	if cards.is_empty():
		_grid.add_child(UI.label(Locale.t("card_library.no_cards", {}, "No cards"),
				UI.FS_SMALL, UI.TEXT_DIM))
		return
	# 同屏上限：这个页面是 120 张卡一次铺开，实测 1174 draw calls、
	# 单帧 87ms（预算 16.7ms），手机/Web 必然卡顿。先铺 48 张，其余按需追加。
	var limit := mini(_render_limit, cards.size())
	for c in cards.slice(0, limit):
		var view := CardView.new()
		view.setup(c, "small", false)
		view.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		view.clicked.connect(_on_card_clicked)
		_grid.add_child(view)
	_update_load_more(cards.size())


func _on_card_clicked(base_id: String) -> void:
	_selected = Database.template(base_id)
	_fill_detail()


func _fill_detail() -> void:
	for child in _detail.get_children():
		child.queue_free()
	if _selected == null:
		_detail.add_child(UI.label(Locale.t("basic_card.tap_hint", {}, "Tap a card to study it"),
				UI.FS_SMALL, UI.TEXT_DIM))
		return
	var c := _selected
	_detail.add_child(UI.title(Locale.card_name(c), UI.FS_H3, UI.TEXT))
	var view := CardView.new()
	view.setup(c, "preview")
	_detail.add_child(view)
	_detail.add_child(UI.label(Locale.t("basic_card.cost_type", {
		"cost": str(c.cost), "type": _type_name(c.type)}, "Cost %d | %s" % [c.cost, _type_name(c.type)]),
		UI.FS_SMALL, UI.TEXT_DIM))
	if c.is_minion():
		_detail.add_child(UI.label(Locale.t("basic_card.attack_health", {
			"attack": str(c.attack), "health": str(c.health)}, "ATK %d | HP %d" % [c.attack, c.health]),
			UI.FS_SMALL, UI.TEXT_DIM))

	var kw_row := UI.hbox(6)
	var any_kw := false
	for key in Enums.keyword_key_list(c.keywords):
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel", UI.stylebox(Color(UI.GOLD, 0.18), 4, Color(UI.GOLD, 0.55), 1, 4))
		chip.add_child(UI.label(Locale.t("basic_card.keyword_%s" % key, {}, key.capitalize()),
				UI.FS_TINY, UI.GOLD))
		kw_row.add_child(chip)
		any_kw = true
	if any_kw:
		_detail.add_child(kw_row)

	var desc := UI.label(Locale.card_desc(c), UI.FS_SMALL, UI.TEXT)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(290, 0)
	_detail.add_child(desc)
	var flavor := UI.label(Locale.card_flavor(c), UI.FS_TINY, UI.TEXT_DIM)
	flavor.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	flavor.custom_minimum_size = Vector2(290, 0)
	_detail.add_child(flavor)


func _type_name(t: int) -> String:
	match t:
		Enums.SPELL:
			return Locale.t("card_library.type_spell", {}, "Spell")
		Enums.WEAPON:
			return Locale.t("card_library.type_weapon", {}, "Weapon")
		_:
			return Locale.t("card_library.type_minion", {}, "Minion")


func _rebuild_grid() -> void:
	for child in _grid.get_children():
		child.queue_free()
	_fill_grid()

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
