## 卡组编辑（/collection/deck-editor）
##
## 对齐 Flutter 版 DeckEditorScreen：左栏卡池（自有 + 周试用，按费用升序）、右栏 30 张卡组、
## 顶栏命名 + 费用曲线，保存时强制「名称非空 + 正好 30 张」。
## 差异只在表现层：这里额外给了「一键补满」「启用」两个按钮，落盘走 Decks。
extends ScreenBase

const MAX_CARDS := 30
const BAR_MAX_H := 56

var _name_edit: LineEdit
var _search: LineEdit
var _count_label: Label
var _auto_btn: Button = null
var _auto_pulse: Tween = null
var _pool_box: VBoxContainer
var _deck_box: VBoxContainer
var _curve_box: HBoxContainer
var _hint: Label
var _deck_bar: HBoxContainer
var _deck_scroll: ScrollContainer

var _deck_id: String = ""
var _hero_id: String = ""
var _cards: Array[String] = []
var _pool: Array[CardData] = []


func _build() -> void:
	content.add_child(topbar(Locale.t("deck_editor.title", {}, "Deck Editor"), "collection"))

	var existing := Decks.active_deck()
	if not existing.is_empty():
		_deck_id = str(existing.get("id", ""))
		_hero_id = str(existing.get("hero_id", ""))
		for id in existing.get("cards", []):
			_cards.append(str(id))
	if _hero_id == "":
		_hero_id = SaveData.last_hero()
	_pool = Decks.pool()

	# 顶部：命名 + 计数 + 费用曲线 + 动作
	var head := UI.panel(UI.SIDE, 14, UI.LINE)
	var head_v := UI.vbox(8)
	head.add_child(head_v)

	# 源端只有一套卡组（deck_editor_screen 存完即 pop，不落盘多套），这里不提供多套切换
	# 窄屏：命名框独占一行，计数与按钮放第二行。
	# 原来一行里塞 320 宽输入框 + 计数 + 4 个按钮，竖屏 540 逻辑宽下
	# 总宽超过一屏，「保存/自动填充/清空」直接被切到屏幕外点不到。
	var narrow_mode := narrow()
	var name_row: BoxContainer = UI.vbox(8) if narrow_mode else UI.hbox(10)
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = Locale.t("deck_editor.name_hint", {}, "Deck name")
	_name_edit.text = str(existing.get("name", ""))
	_name_edit.custom_minimum_size = Vector2(0 if narrow_mode else 320, 42)
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.add_theme_font_size_override("font_size", UI.FS_BODY)
	_name_edit.add_theme_color_override("font_color", UI.TEXT)
	_name_edit.add_theme_color_override("font_placeholder_color", UI.TEXT_DIM)
	_name_edit.add_theme_stylebox_override("normal", UI.stylebox(UI.SUNKEN, 8, UI.LINE, 1, 10))
	_name_edit.add_theme_stylebox_override("focus", UI.stylebox(UI.SUNKEN, 8, UI.GOLD, 1, 10))
	var btn_row: BoxContainer = UI.hbox(10) if narrow_mode else name_row
	name_row.add_child(_name_edit)

	_count_label = UI.label("", UI.FS_BODY, UI.TEXT)
	_count_label.custom_minimum_size = Vector2(90, 0)
	btn_row.add_child(_count_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_row.add_child(spacer)

	btn_row.add_child(_action(Locale.t("deck_editor.save", {}, "Save"), _on_save, true))
	_auto_btn = _action(Locale.t("deck_editor.auto_fill", {}, "Auto fill"), _on_auto_fill)
	btn_row.add_child(_auto_btn)
	btn_row.add_child(_action(Locale.t("deck_editor.clear", {}, "Clear"), _on_clear))
	if narrow_mode:
		name_row.add_child(btn_row)
	head_v.add_child(name_row)

	# 费用曲线小标：之前只有一排 0-10 数字轴，空卡组时柱高全 0，
	# 玩家看到的就是一条孤零零的数字——不知道这是什么。
	var curve_cap := UI.hbox(6)
	var curve_bar := ColorRect.new()
	curve_bar.color = Color(UI.GOLD, 0.8)
	curve_bar.custom_minimum_size = Vector2(3, 12)
	curve_cap.add_child(curve_bar)
	curve_cap.add_child(UI.label(Locale.t("deck_editor.curve_title", {}, "Mana Curve"),
			UI.FS_SMALL, UI.TEXT_DIM))
	head_v.add_child(curve_cap)
	_curve_box = UI.hbox(2)
	_curve_box.custom_minimum_size = Vector2(0, BAR_MAX_H + 30)
	head_v.add_child(_curve_box)

	_hint = UI.label("", UI.FS_SMALL, UI.TEXT_DIM)
	head_v.add_child(_hint)
	content.add_child(head)

	# 中部：卡池 | 卡组。窄屏改上下排（卡池在上、卡组在下），
	# 左右并排时两栏各只有 250 逻辑宽，卡名与按钮全被压没。
	var body: BoxContainer = UI.vbox(14) if narrow_mode else UI.hbox(14)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var pool_panel := UI.panel(UI.SIDE, 14, UI.LINE)
	pool_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 上下排时卡池必须吃掉剩余高度：否则 VBox 只给它内容最小高，
	# 列表被压成 0 高 —— 屏幕上只剩一个搜索框，一张牌都看不见。
	pool_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pool_panel.custom_minimum_size = Vector2(0, 260)
	var pool_v := UI.vbox(6)
	pool_panel.add_child(pool_v)
	pool_v.add_child(UI.label(Locale.t("deck_editor.pool_title", {}, "Card pool"), UI.FS_SMALL, UI.GOLD))
	# 搜索框（源端 deck_edit.search_hint）：196 张牌不给过滤只能靠滚
	_search = LineEdit.new()
	_search.placeholder_text = Locale.t("deck_edit.search_hint", {}, "Search cards")
	_search.custom_minimum_size = Vector2(0, 38)
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_text: String) -> void: _fill_pool())
	pool_v.add_child(_search)
	var pool_scroll := ScrollContainer.new()
	pool_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pool_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_pool_box = UI.vbox(4)
	_pool_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pool_scroll.add_child(_pool_box)
	pool_v.add_child(pool_scroll)
	body.add_child(pool_panel)

	var deck_panel := UI.panel(UI.SIDE, 14, UI.LINE)
	deck_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if narrow_mode:
		# 上下排时卡组面板不能抢走全部高度，给卡池留可视区
		deck_panel.custom_minimum_size = Vector2(0, 240)
		deck_panel.size_flags_vertical = Control.SIZE_FILL
	var deck_v := UI.vbox(6)
	deck_panel.add_child(deck_v)
	deck_v.add_child(UI.label(Locale.t("deck_editor.deck_title", {}, "My deck"), UI.FS_SMALL, UI.GOLD))
	var deck_scroll := ScrollContainer.new()
	deck_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	deck_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_deck_box = UI.vbox(4)
	_deck_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deck_scroll.add_child(_deck_box)
	deck_v.add_child(deck_scroll)
	body.add_child(deck_panel)

	content.add_child(body)

	_fill_pool()
	_refresh_deck()
	_refresh_deck_bar()


func _action(text: String, handler: Callable, primary: bool = false) -> Button:
	var b := UI.primary_button(text) if primary else UI.button(text, UI.FS_SMALL)
	b.custom_minimum_size = Vector2(0, 42)
	b.pressed.connect(handler)
	return b


# ── 卡池 ───────────────────────────────────────────────────

func _fill_pool() -> void:
	for child in _pool_box.get_children():
		child.queue_free()
	var query := _search.text.strip_edges().to_lower() if _search != null else ""
	var shown := 0
	for c in _pool:
		if query != "" and not _matches_query(c, query):
			continue
		_pool_box.add_child(_card_row(c, false))
		shown += 1
	if shown == 0:
		_pool_box.add_child(UI.label(Locale.t("deck_editor.missing_troops", {}, "No cards"),
				UI.FS_SMALL, UI.TEXT_DIM))

## 搜索匹配卡名（当前语言）+ 卡牌 id，方便按 B013 这种编号直接找
func _matches_query(c: CardData, query: String) -> bool:
	if c.base_id.to_lower().contains(query):
		return true
	return Locale.card_name(c).to_lower().contains(query)


func _card_row(c: CardData, in_deck: bool) -> Control:
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", UI.stylebox(UI.SELECTED, 8, UI.LINE, 1, 8))
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	var h := UI.hbox(10)
	row.add_child(h)

	# 卡面缩略图：列表里只给文字太干，带上 2:3 小图才像牌库
	var thumb_frame := PanelContainer.new()
	thumb_frame.clip_contents = true
	thumb_frame.custom_minimum_size = Vector2(42, 63)
	thumb_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var tint: Color = UI.class_color(c.owner)
	thumb_frame.add_theme_stylebox_override("panel",
			UI.stylebox(Color("#0b1018"), 5, Color(tint, 0.55), 1, 0))
	var thumb := TextureRect.new()
	thumb.texture = Database.card_texture(c.base_id)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	thumb_frame.add_child(thumb)
	h.add_child(thumb_frame)

	h.add_child(UI.badge(str(c.cost), 26, UI.GOLD, Color("#141005"), UI.FS_SMALL))

	var school := UI.label(Locale.class_name_of(c.owner), UI.FS_TINY, UI.class_color(c.owner))
	school.custom_minimum_size = Vector2(52, 0)
	h.add_child(school)

	# 卡名走标题字体（衬线），比正文字体更像古战棋的牌
	var name_label := UI.title(Locale.card_name(c), UI.FS_BODY, UI.TEXT)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_label.add_theme_constant_override("line_spacing", -4)
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	h.add_child(name_label)

	if c.is_minion():
		h.add_child(UI.label("⚔%d ✚%d" % [c.attack, c.health], UI.FS_TINY, UI.TEXT_DIM))
	elif c.is_spell():
		h.add_child(UI.label(Locale.t("card_library.type_spell", {}, "Spell"), UI.FS_TINY, UI.TEXT_DIM))
	else:
		h.add_child(UI.label(Locale.t("card_library.type_weapon", {}, "Weapon"), UI.FS_TINY, UI.TEXT_DIM))

	if Decks.is_trial(c.base_id) and not Decks.is_owned(c.base_id):
		h.add_child(UI.label(Locale.t("card_library.trial", {}, "Trial"), UI.FS_TINY, UI.GOLD))

	row.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if in_deck:
				_remove_card(c.base_id)
			else:
				_add_card(c.base_id))
	return row


# ── 卡组 ───────────────────────────────────────────────────

func _add_card(base_id: String) -> void:
	if _cards.size() >= MAX_CARDS:
		_show_hint(Locale.t("deck_editor.card_missing", {"count": str(_cards.size())},
				"Need 30 cards, now %d" % _cards.size()))
		return
	_cards.append(base_id)
	_refresh_deck()


func _remove_card(base_id: String) -> void:
	var idx := _cards.rfind(base_id)
	if idx >= 0:
		_cards.remove_at(idx)
		_refresh_deck()


func _refresh_deck() -> void:
	for child in _deck_box.get_children():
		child.queue_free()
	# 卡组为空时把「一键补满」点亮：新手第一次进这页不知道下一步干什么。
	# 用与筛选选中态一致的金色描边（视觉语言统一），并缓慢脉动提示；
	# 补满后立即恢复默认。只做引导，不改任何规则。
	if _auto_btn != null:
		if _cards.is_empty():
			UI.chip_selected(_auto_btn, Color(UI.GOLD, 0.25))
			if _auto_pulse == null or not _auto_pulse.is_valid():
				_auto_btn.modulate = Color(1, 1, 1)
				_auto_pulse = create_tween().set_loops()
				_auto_pulse.tween_property(_auto_btn, "modulate",
						Color(1.18, 1.10, 0.86), 0.7) 						.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
				_auto_pulse.tween_property(_auto_btn, "modulate",
						Color(1, 1, 1), 0.7) 						.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		else:
			if _auto_pulse != null and _auto_pulse.is_valid():
				_auto_pulse.kill()
			_auto_btn.modulate = Color(1, 1, 1)
			for st in ["normal", "hover", "pressed"]:
				_auto_btn.remove_theme_stylebox_override(st)
	if _cards.is_empty():
		_deck_box.add_child(UI.label(Locale.t("deck_editor.empty", {}, "Empty"), UI.FS_SMALL, UI.TEXT_DIM))
	else:
		for id in _cards:
			var c := Database.template(id)
			if c != null:
				_deck_box.add_child(_card_row(c, true))
	_count_label.text = Locale.t("deck_editor.card_count", {"count": str(_cards.size())}, "%d/30" % _cards.size())
	_count_label.add_theme_color_override("font_color",
			UI.OK_GREEN if _cards.size() == MAX_CARDS else UI.GOLD)
	_warn_invalid()
	_fill_curve()


## 卡组里混进未拥有 / 周试用已到期的卡时给一条明确提示：
## 这种卡组存得下、但开局会被拒绝并回落到预设，不提示的话玩家会一头雾水
func _warn_invalid() -> void:
	if _hint == null:
		return
	var owned := Decks.owned_ids()
	var trial := Decks.trial_ids()
	var bad := 0
	var first := ""
	for id in _cards:
		var bid := str(id)
		if owned.has(bid) or trial.has(bid):
			continue
		bad += 1
		if first == "":
			var t := Database.template(bid)
			first = Locale.card_name(t) if t != null else bid
	if bad == 0:
		return
	_hint.text = Locale.t("deck_editor.invalid_cards",
			{"count": str(bad), "name": first},
			"%d cards are not owned (%s…), replace them or buy them in the shop" % [bad, first])
	_hint.add_theme_color_override("font_color", UI.BLOOD)


func _fill_curve() -> void:
	for child in _curve_box.get_children():
		child.queue_free()
	var counts := {}
	var peak := 1
	for i in 11:
		counts[i] = 0
	for id in _cards:
		var c := Database.template(id)
		if c == null:
			continue
		var bucket := mini(c.cost, 10)
		counts[bucket] = int(counts[bucket]) + 1
		peak = maxi(peak, int(counts[bucket]))
	for i in 11:
		var n := int(counts[i])
		var col := UI.vbox(1)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.alignment = BoxContainer.ALIGNMENT_END
		var num := UI.label(str(n) if n > 0 else "", UI.FS_TINY, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
		col.add_child(num)
		var bar := ColorRect.new()
		bar.color = Color(UI.GOLD, 0.8)
		bar.custom_minimum_size = Vector2(0, float(n) / float(peak) * float(BAR_MAX_H))
		col.add_child(bar)
		col.add_child(UI.label(str(i), UI.FS_TINY, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
		_curve_box.add_child(col)


# ── 动作 ───────────────────────────────────────────────────


# 源端单卡组：不再提供多套切换/新建/复制/删除入口
func _refresh_deck_bar() -> void:
	pass

func _on_save() -> void:
	var deck_name := _name_edit.text.strip_edges()
	# 两个校验合并成一条提示：之前只报先命中的那个（空名+1张时只说名字），
	# 玩家填完名字再存又被 30 张拦一次，来回试错。
	var problems: PackedStringArray = []
	if deck_name == "":
		problems.append(Locale.t("deck_editor.name_empty", {}, "Please enter a deck name"))
	if _cards.size() != MAX_CARDS:
		problems.append(Locale.t("deck_editor.card_missing", {"count": str(_cards.size())},
				"Need 30 cards, now %d" % _cards.size()))
	if not problems.is_empty():
		_show_hint(" / ".join(problems))
		return
	var saved := Decks.save_deck(_deck_id, deck_name, _hero_id, _cards)
	if saved.is_empty():
		_show_hint(Locale.t("shop.buy_failed_generic", {}, "Failed"))
		return
	_deck_id = str(saved["id"])
	_refresh_deck_bar()
	_show_hint(Locale.t("deck_editor.saved", {}, "Deck saved"))


func _on_auto_fill() -> void:
	if _pool.is_empty():
		return
	var idx := 0
	while _cards.size() < MAX_CARDS and idx < _pool.size() * 4:
		_cards.append(_pool[idx % _pool.size()].base_id)
		idx += 1
	_refresh_deck()


func _on_clear() -> void:
	_cards.clear()
	_refresh_deck()


## 弹层：暗底 + 居中面板，返回 body 容器与关闭函数
func _modal(title_text: String, width: int = 460) -> Dictionary:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_PASS
	dim.add_child(center)
	var panel := UI.dialog_panel(float(width))
	center.add_child(panel)
	var box := UI.vbox(12)
	panel.add_child(box)
	box.add_child(UI.title(title_text, UI.FS_H3, UI.GOLD))
	var closer := func() -> void:
		dim.queue_free()
	return {"body": box, "close": closer}


func _show_hint(text: String) -> void:
	_hint.text = text
	toast(text)