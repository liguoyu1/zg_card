## 冒险：章节总览 + 征途（roguelite）路径图 + 征途结果，与 Flutter `adventure_screen.dart` 同规则。
##
## 三种视图由 `_run` 是否存在 / 是否仍在进行决定：
##   1. 总览：章节描述 + 总关卡数 + 「开始征途」（先选英雄）
##   2. 征途：顶部血量/金币/层数/失败次数，中间路径图（只能走当前层或下一层）
##   3. 结果：胜利或失败 + 征途累计金币 + 返回章节
##
## 战斗不在本页打完：把 mission / enemy_hero / run_hp 交给对战场景，
## 结算通过 `Meta.pending_run_result` 回传，等价 Flutter 里 `Navigator.push(...).then()`。
extends ScreenBase

var _chapter_idx: int = 0
var _run: RogueliteRun = null
var _service := RogueliteService.new()

var _tabs: HBoxContainer
var _status: HFlowContainer
var _body: VBoxContainer
var _scroll: ScrollContainer


func portrait_base() -> bool:
	return true


## 源端 adventure_screen.dart:218 有 AdBannerSlot。
func _init() -> void:
	wants_banner = true


func _build() -> void:
	content.add_child(topbar(Locale.t("adventure.title", {}, "Adventure"), "menu"))

	# 状态条用流式布局：窄屏（390 宽）放不下一整行时自动换行，不会把「结束征途」挤出屏幕
	_status = HFlowContainer.new()
	_status.add_theme_constant_override("h_separation", 12)
	_status.add_theme_constant_override("v_separation", 6)
	content.add_child(_status)

	_tabs = UI.hbox(8)
	content.add_child(_tabs)
	content.add_child(UI.hsep())

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(_scroll)
	_body = UI.vbox(10)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_body)

	# 进页面先接上次的征途：中途退出的进度（含血量）必须还在
	_run = Meta.saved_run()
	_consume_pending()
	_refresh()


# ── 对战结算回传 ───────────────────────────────────────────

func _consume_pending() -> void:
	var p: Dictionary = Meta.pending_run_result
	if p.is_empty():
		return
	Meta.pending_run_result = {}
	if _run == null:
		return
	_handle_battle_result(bool(p.get("victory", false)), int(p.get("hp", 0)), int(p.get("gold", 0)))


func _handle_battle_result(victory: bool, hp: int, gold: int) -> void:
	var node := _run.current_node()
	var is_boss := str(node.get("type", "")) == RogueliteRun.TYPE_BOSS

	if victory:
		_run.apply_battle_result(hp, gold)
		if is_boss:
			Meta.report("boss", 1)
			_run.result = RogueliteRun.RESULT_WON
			Meta.record_run_victory(_run.chapter_id, _run.gold)
			Meta.save_run(_run)
			_refresh()
			return
		Meta.save_run(_run)
		_show_reward_picker()
		return

	# 战败：累计失败次数，三次才弹复活窗
	_run.fail_count += 1
	if _run.fail_count >= _run.max_fails:
		Meta.save_run(_run)
		_refresh()
		_show_fail_dialog()
		return
	_run.apply_battle_result(hp, 0)
	Meta.save_run(_run)
	toast(Locale.t("roguelite.fail_continue", {
		"count": str(_run.fail_count), "max": str(_run.max_fails)}, "Failed"))
	_refresh()


# ── 视图重建 ───────────────────────────────────────────────

func _refresh() -> void:
	_rebuild_tabs()
	_rebuild_status()
	_rebuild_body()


func _rebuild_tabs() -> void:
	for c in _tabs.get_children():
		c.queue_free()
	_tabs.visible = _run == null
	if _run != null:
		return
	for i in MetaDefs.CHAPTERS.size():
		var ch: Dictionary = MetaDefs.CHAPTERS[i]
		var cid := str(ch["id"])
		var btn := UI.filter_chip(Locale.t("adventure.%s.name" % cid, {}, cid), i == _chapter_idx)
		btn.custom_minimum_size = Vector2(0, UI.touch_min_h(36))
		var idx := i
		btn.pressed.connect(func() -> void:
			_chapter_idx = idx
			_refresh())
		_tabs.add_child(btn)


func _rebuild_status() -> void:
	for c in _status.get_children():
		c.queue_free()
	_status.visible = _run != null
	if _run == null:
		return

	var hp_color := UI.OK_GREEN
	var ratio := float(_run.current_hp) / float(maxi(1, _run.max_hp))
	if ratio <= 0.25:
		hp_color = UI.BLOOD
	elif ratio <= 0.5:
		hp_color = UI.GOLD

	_status.add_child(UI.label("✚ %d/%d" % [_run.current_hp, _run.max_hp], UI.FS_SMALL, hp_color))
	var bar := ProgressBar.new()
	bar.min_value = 0
	bar.max_value = maxi(1, _run.max_hp)
	bar.value = _run.current_hp
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(120, 10)
	bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_theme_stylebox_override("background",
			UI.stylebox(Color("#14100d"), 4, Color(0, 0, 0, 0), 0, 0))
	bar.add_theme_stylebox_override("fill", UI.stylebox(hp_color, 4, Color(0, 0, 0, 0), 0, 0))
	_status.add_child(bar)

	_status.add_child(UI.label("◆ %d" % _run.gold, UI.FS_SMALL, UI.GOLD))
	_status.add_child(UI.label("%s %d/%d" % [
		Locale.t("roguelite.layer", {"layer": str(_run.current_layer + 1)}, "Layer"),
		_run.current_layer + 1, _run.layers.size()], UI.FS_TINY, UI.TEXT_DIM))
	if _run.fail_count > 0:
		_status.add_child(UI.label("✗ %d/%d" % [_run.fail_count, _run.max_fails],
				UI.FS_TINY, Color("#e0a04a")))
	if _run.is_active():
		var end_btn := UI.ghost_button(Locale.t("roguelite.end_run", {}, "End Run"))
		end_btn.pressed.connect(_confirm_end_run)
		_status.add_child(end_btn)


func _rebuild_body() -> void:
	for c in _body.get_children():
		c.queue_free()
	if _run == null:
		_build_overview()
	elif _run.is_active():
		_build_run_view()
	else:
		_build_result()


# ── 总览 ───────────────────────────────────────────────────

func _build_overview() -> void:
	var ch: Dictionary = MetaDefs.CHAPTERS[_chapter_idx]
	var cid := str(ch["id"])
	var cleared := 0
	for m in ch["missions"]:
		if Meta.cleared_missions.has(str(m[0])):
			cleared += 1

	_body.add_child(UI.vspace(12))
	var desc := UI.label(Locale.t("adventure.%s.desc" % cid, {}, ""), UI.FS_BODY, UI.TEXT_DIM,
			HORIZONTAL_ALIGNMENT_CENTER)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(desc)
	_body.add_child(UI.vspace(16))
	_body.add_child(UI.label(Locale.t("roguelite.missions_total", {
		"cleared": str(cleared), "total": str(ch["missions"].size())},
		"%d/%d" % [cleared, ch["missions"].size()]),
		UI.FS_SMALL, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
	_body.add_child(UI.vspace(24))

	# 历史战绩：未开始征途时页面只有描述+进度+按钮，信息量太少。
	# 这里展示三项目前已记录的数据，不改任何规则与数值：
	# 已通关章节（stats.chaptersCleared）、累计金币（stats.totalGoldEarned）、
	# 上一轮征途结果（上一次存档的 roguelite 剩余血量/金币）。
	var hist := UI.bare(8)
	var hv := UI.vbox(6)
	hist.add_child(hv)
	hv.add_child(UI.label(Locale.t("roguelite.history_title", {}, "Run history"),
			UI.FS_SMALL, UI.GOLD))
	hv.add_child(_history_row(Locale.t("roguelite.chapters_cleared", {}, "Chapters cleared"),
			"%d / %d" % [int(Meta.stats.get("chaptersCleared", 0)), MetaDefs.CHAPTERS.size()]))
	hv.add_child(_history_row(Locale.t("roguelite.gold_earned_total", {}, "Gold earned (total)"),
			str(int(Meta.stats.get("totalGoldEarned", 0)))))
	var last_run := Meta.saved_run()
	if last_run != null:
		hv.add_child(_history_row(Locale.t("roguelite.last_run", {}, "Last run"),
				"%s · %s" % [
					Locale.t("roguelite.hp_short", {"hp": str(last_run.current_hp)}, "HP %d" % last_run.current_hp),
					Locale.t("roguelite.gold_short", {"gold": str(last_run.gold)}, "Gold %d" % last_run.gold)]))
	_body.add_child(UI.vspace(10))
	_body.add_child(hist)
	_body.add_child(UI.vspace(14))

	# 按钮不通栏：通栏大按钮把整页压成「一条横幅」，居中定宽更稳
	var start := UI.primary_button(Locale.t("roguelite.start_run", {}, "Start Run"))
	start.custom_minimum_size = Vector2(420, 56)
	start.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	start.pressed.connect(_pick_hero_for_run)
	_body.add_child(start)


## 历史战绩的一行：左侧标签、右侧值
func _history_row(label: String, value: String) -> Control:
	var row := UI.hbox(8)
	var l := UI.label(label, UI.FS_SMALL, UI.TEXT_DIM)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	row.add_child(UI.label(value, UI.FS_SMALL, UI.TEXT))
	return row


func _pick_hero_for_run() -> void:
	var modal := _modal(Locale.t("roguelite.pick_hero", {}, "Pick a Hero"), 560)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	modal["body"].add_child(grid)

	for h in Database.all_heroes():
		var row := UI.bare(6)
		var inner := UI.hbox(10)
		row.add_child(inner)
		var art := Database.hero_texture(h.id)
		if art != null:
			var tr := TextureRect.new()
			tr.texture = art
			# 立绘是 2:3 竖图，方框 COVERED 会裁掉上下各三分之一。
			# 改成竖框 + contain：整张立绘完整可见，高度仍是 48。
			tr.custom_minimum_size = Vector2(32, 48)
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			inner.add_child(tr)
		var info := UI.vbox(2)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_child(UI.label(h.name, UI.FS_SMALL, UI.TEXT))
		info.add_child(UI.label("%s · %s" % [
			Locale.t("owner.%s" % h.class_id, {}, h.class_id),
			Locale.t("hero.%s.kingdom" % h.id, {}, h.kingdom)], UI.FS_TINY, UI.TEXT_DIM))
		inner.add_child(info)
		var btn := UI.button(Locale.t("roguelite.pick_card", {}, "Select"), UI.FS_TINY)
		var hero_id := h.id
		var modal_ref := modal
		btn.pressed.connect(func() -> void:
			modal_ref["close"].call()
			_start_run(hero_id))
		inner.add_child(btn)
		grid.add_child(row)


func _start_run(hero_id: String) -> void:
	var ch: Dictionary = MetaDefs.CHAPTERS[_chapter_idx]
	_run = _service.start_run(hero_id, str(ch["id"]), 0)
	Meta.save_run(_run)
	_refresh()


# ── 征途路径图 ─────────────────────────────────────────────

func _build_run_view() -> void:
	_body.add_child(UI.vspace(8))
	for layer in _run.layers:
		var row := UI.hbox(6)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		for n in layer:
			var pn := PathNode.new()
			pn.setup(n, _run.can_access_node(n), str(n["id"]) == _run.current_node_id)
			pn.tapped.connect(_on_node_tapped)
			row.add_child(pn)
		_body.add_child(row)

	_body.add_child(UI.vspace(10))
	_body.add_child(UI.label(Locale.t("roguelite.tap_hint", {}, "Tap a node to continue"),
			UI.FS_SMALL, Color(UI.TEXT_DIM, 0.8), HORIZONTAL_ALIGNMENT_CENTER))


func _on_node_tapped(node: Dictionary) -> void:
	if _run == null or not _run.is_active():
		return
	match str(node.get("type", "")):
		RogueliteRun.TYPE_REST:
			_do_rest()
		RogueliteRun.TYPE_SHOP:
			_show_shop()
		_:
			_start_battle(node)


func _start_battle(node: Dictionary) -> void:
	var m := MetaDefs.mission(str(node.get("mission_id", "")))
	if m.is_empty():
		return
	_run.enter_node(node)
	Meta.save_run(_run)
	Analytics.track("battle_start", {
		"mode": "adventure",
		"hero_id": _run.hero_id,
		"difficulty": int(m[2]),
	})
	Router.go("battle", {
		"hero": _run.hero_id,
		"mission": str(m[0]),
		"enemy_hero": str(m[1]),
		"difficulty": int(m[2]),
		"adventure": true,
		"run_hp": _run.current_hp,
	})


func _do_rest() -> void:
	_run.rest()
	_run.current_layer += 1
	Meta.save_run(_run)
	toast("%s (%d/%d)" % [Locale.t("roguelite.restored", {}, "Restored"),
			_run.current_hp, _run.max_hp])
	_refresh()


func _show_shop() -> void:
	if _run.gold < RogueliteService.SHOP_PRICE:
		toast(Locale.t("roguelite.gold_insufficient", {}, "Not enough gold"))
		return
	var cards := _service.random_reward_cards("", 3)
	if cards.is_empty():
		return
	var modal := _modal(Locale.t("roguelite.shop_title", {}, "Shop"), 520)
	modal["body"].add_child(UI.label(
			"%s (%d)" % [Locale.t("roguelite.shop_hint", {}, "Buy a card"),
					RogueliteService.SHOP_PRICE],
			UI.FS_SMALL, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
	var row := UI.hbox(10)
	modal["body"].add_child(row)
	for c in cards:
		var col := UI.card(12)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var box := UI.vbox(4)
		col.add_child(box)
		box.add_child(UI.label(c.name, UI.FS_SMALL, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
		box.add_child(UI.label("%d / %d / %d" % [c.cost, c.attack, c.health],
				UI.FS_TINY, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
		var btn := UI.button(Locale.t("shop.confirm_purchase", {}, "Buy"), UI.FS_TINY)
		var base_id: String = str(c.base_id)
		var modal_ref := modal
		btn.pressed.connect(func() -> void:
			_run.gold -= RogueliteService.SHOP_PRICE
			_run.temp_deck.append(base_id)
			Meta.save_run(_run)
			modal_ref["close"].call()
			_refresh())
		box.add_child(btn)
		row.add_child(col)


# ── 奖励 / 复活 / 结束 ─────────────────────────────────────

func _show_reward_picker() -> void:
	var hero := Database.hero(_run.hero_id)
	var owner := hero.class_id if hero != null else ""
	var cards := _service.random_reward_cards(owner, 3)
	if cards.is_empty():
		_refresh()
		return
	var modal := _modal(Locale.t("roguelite.reward_title", {}, "Choose a Card"), 560)
	var row := UI.hbox(10)
	modal["body"].add_child(row)
	for c in cards:
		var col := UI.card(12)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var box := UI.vbox(4)
		col.add_child(box)
		box.add_child(UI.label(c.name, UI.FS_SMALL, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
		box.add_child(UI.label("%d / %d / %d" % [c.cost, c.attack, c.health],
				UI.FS_TINY, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
		var btn := UI.button(Locale.t("roguelite.pick_card", {}, "Select"), UI.FS_TINY)
		var base_id: String = str(c.base_id)
		var modal_ref := modal
		btn.pressed.connect(func() -> void:
			_run.temp_deck.append(base_id)
			Meta.save_run(_run)
			modal_ref["close"].call()
			_refresh())
		box.add_child(btn)
		row.add_child(col)
	# 不选也能继续（源实现允许直接关掉弹窗），给一个显式跳过
	var modal_skip := modal
	var skip := UI.ghost_button(Locale.t("common.close", {}, "Skip"))
	skip.pressed.connect(func() -> void:
		modal_skip["close"].call()
		_refresh())
	modal["body"].add_child(skip)


func _show_fail_dialog() -> void:
	var modal := _modal(Locale.t("adventure.fail_dialog_title", {}, "Run Failed"), 520)
	var content_label := UI.label(Locale.t("adventure.fail_dialog_content", {},
			"You failed three times."), UI.FS_SMALL, UI.TEXT_DIM,
			HORIZONTAL_ALIGNMENT_CENTER)
	content_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	modal["body"].add_child(content_label)
	var row := UI.hbox(12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	modal["body"].add_child(row)

	var modal_end := modal
	var end_btn := UI.button(Locale.t("adventure.end_run", {}, "End Run"))
	end_btn.pressed.connect(func() -> void:
		modal_end["close"].call()
		_run.result = RogueliteRun.RESULT_LOST
		Meta.save_run(_run)
		_refresh())
	row.add_child(end_btn)

	var modal_revive := modal
	var revive := UI.primary_button(Locale.t("adventure.revive", {}, "Revive"))
	revive.pressed.connect(func() -> void:
		modal_revive["close"].call()
		_run.fail_count = 0
		Meta.save_run(_run)
		toast(Locale.t("adventure.revival_success", {}, "Revived"))
		_refresh())
	row.add_child(revive)


func _confirm_end_run() -> void:
	var modal := _modal(Locale.t("roguelite.confirm_end", {}, "End Run?"), 460)
	var desc := UI.label(Locale.t("roguelite.confirm_end_desc", {}, "Progress will be lost."),
			UI.FS_SMALL, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	modal["body"].add_child(desc)
	var row := UI.hbox(12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	modal["body"].add_child(row)
	var modal_cancel := modal
	var cancel := UI.button(Locale.t("dialog.cancel", {}, "Cancel"))
	cancel.pressed.connect(func() -> void: modal_cancel["close"].call())
	row.add_child(cancel)
	var modal_ok := modal
	var ok := UI.button(Locale.t("dialog.confirm", {}, "Confirm"), UI.FS_BODY, UI.BLOOD)
	ok.pressed.connect(func() -> void:
		modal_ok["close"].call()
		_run = null
		Meta.clear_run()
		_refresh())
	row.add_child(ok)


# ── 结果页 ─────────────────────────────────────────────────

func _build_result() -> void:
	var won := _run.result == RogueliteRun.RESULT_WON
	var failed := _run.result == RogueliteRun.RESULT_LOST
	_body.add_child(UI.vspace(40))
	_body.add_child(UI.label(Locale.t("adventure.run_victory" if won else "adventure.run_defeat", {},
			"Victory" if won else "Defeat"), UI.FS_H1, UI.GOLD if won else UI.BLOOD,
			HORIZONTAL_ALIGNMENT_CENTER))
	_body.add_child(UI.vspace(8))
	_body.add_child(UI.label(Locale.t("adventure.gold_earned", {
		"gold": str(_run.gold)}, "Gold"), UI.FS_BODY, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	if failed:
		_body.add_child(UI.label(Locale.t("adventure.fail_count", {
			"count": str(_run.fail_count), "max": str(_run.max_fails)}, "Fails"),
			UI.FS_SMALL, Color("#e0a04a"), HORIZONTAL_ALIGNMENT_CENTER))
	_body.add_child(UI.vspace(28))
	var back := UI.primary_button(Locale.t("roguelite.back_to_chapter", {}, "Back to Chapters"))
	back.custom_minimum_size = Vector2(240, 50)
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back.pressed.connect(func() -> void:
		_run = null
		Meta.clear_run()
		_refresh())
	_body.add_child(back)


# ── 模态 ───────────────────────────────────────────────────

## 全屏半透明遮罩 + 居中面板。返回 {body: VBoxContainer, close: Callable}
func _modal(title_text: String, width: int = 520) -> Dictionary:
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