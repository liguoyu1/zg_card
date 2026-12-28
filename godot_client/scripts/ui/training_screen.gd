## 训练模式（/battle/training）
##
## 对齐 Flutter 版 TrainingScreen：顶部「基础出牌」教学入口 + 10 关训练清单（前置解锁、
## 勋章、状态徽章），点进详情看说明与奖励后开局。
## 与 Flutter 的差别：那边「开始训练」是 TODO，这里真的按训练关难度开一局，胜利即记通关并给勋章。
extends ScreenBase

var _overlay: Control = null
var _list_box: VBoxContainer


func _build() -> void:
	content.add_child(topbar(Locale.t("training.title", {}, "Training"), "menu"))

	# 内容列收到 1080 逻辑宽并居中：之前清单和「卡牌图鉴」通栏铺满 1600，
	# 文字全挤在左边、右边一大片空，看着像没排完。
	var col := UI.vbox(12)
	col.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.custom_minimum_size = Vector2(1080, 0)
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(col)

	# 顶栏已经写了页面标题，这里只放进度，不再重复一遍「训练模式」
	var head := UI.hbox(12)
	var done := 0
	for m in TrainingData.MISSIONS:
		if Meta.training_status(str(m["id"])) == TrainingData.STATUS_COMPLETED:
			done += 1
	head.add_child(UI.label(Locale.t("training.progress", {}, "Training progress"),
			UI.FS_SMALL, UI.TEXT_DIM))
	var progress := UI.label("%d / %d" % [done, TrainingData.MISSIONS.size()],
			UI.FS_BODY, UI.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	progress.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(progress)
	col.add_child(head)

	# 基础卡教学入口
	col.add_child(_basic_entry())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# 整张清单坐在同一块深墨底板上：行与行之间靠内嵌细线分隔，不再每行各占一块半透明色块
	# （以前二十来像素的间隙会把亮的天光漏出来，五行叠起来像被横线切断的表格）。
	var list_panel := UI.list_plate()
	list_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list_panel)
	UI.drag_scroll(scroll)
	_list_box = UI.vbox(0)
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_panel.add_child(_list_box)
	col.add_child(scroll)

	_fill_list()


func _basic_entry() -> Control:
	var panel := UI.panel(Color(UI.PANEL_LIGHT, 0.96), UI.R_MD)
	var e_sb := UI.stylebox(Color(UI.PANEL_LIGHT, 0.96), UI.R_MD, Color(0, 0, 0, 0), 0, 16)
	e_sb.border_width_left = 3
	e_sb.border_color = Color(UI.GOLD, 0.6)
	e_sb.shadow_color = Color(0, 0, 0, 0.38)
	e_sb.shadow_size = 14
	e_sb.shadow_offset = Vector2(0, 5)
	e_sb.corner_detail = 8
	panel.add_theme_stylebox_override("panel", e_sb)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var row := UI.hbox(14)
	panel.add_child(row)
	row.add_child(UI.badge("册", 44, Color("#2f6b5e"), Color(UI.GOLD, 0.35), UI.FS_H3))
	var text := UI.vbox(2)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var t := UI.title(Locale.t("training.basic_card_title", {}, "Card Compendium"), UI.FS_H3, UI.GOLD_BRIGHT)
	text.add_child(t)
	text.add_child(UI.label(Locale.t("training.basic_card_desc", {}, ""), UI.FS_SMALL, UI.TEXT_DIM))
	row.add_child(text)
	row.add_child(UI.label("›", UI.FS_H2, UI.GOLD))
	panel.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			Router.go("basic_card"))
	return panel


## 清单行底板：常态透明，悬停时提亮一档；左脊 3px 跟着状态走。
func _row_style(status: String, hover: bool) -> StyleBoxFlat:
	var locked := status == TrainingData.STATUS_LOCKED
	var bg := Color(0, 0, 0, 0)
	if locked:
		bg = Color(UI.SUNKEN, 0.42)
	if hover:
		bg = Color(UI.PANEL_LIGHT, 0.5)
	return UI.list_row_style(TrainingData.status_color(status), locked, hover)


func _fill_list() -> void:
	for child in _list_box.get_children():
		child.queue_free()
	var idx := 0
	for m in TrainingData.MISSIONS:
		var id := str(m["id"])
		var status := Meta.training_status(id)
		var clickable := status != TrainingData.STATUS_LOCKED
		# 行间内嵌细线（左右各留 16px 内缩，不做通栏切割）
		if idx > 0:
			_list_box.add_child(UI.list_divider())
		idx += 1

		var row := PanelContainer.new()
		row.add_theme_stylebox_override("panel", _row_style(status, false))
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		row.custom_minimum_size.y = 62
		var h := UI.hbox(14)
		row.add_child(h)

		# 勋章位：通关按等级染色，未通关一律锁
		var medal_level := str(m["medal"])
		var medal_color := TrainingData.medal_color(medal_level)
		var badge_text := "★" if status == TrainingData.STATUS_COMPLETED else "锁"
		var badge_bg := medal_color if status == TrainingData.STATUS_COMPLETED else Color(UI.SUNKEN, 0.9)
		h.add_child(UI.badge(badge_text, 38, badge_bg, Color(UI.GOLD, 0.3) if status == TrainingData.STATUS_COMPLETED else Color(UI.HAIRLINE, 0.6), UI.FS_SMALL))

		var text := UI.vbox(1)
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var name_label := UI.label(TrainingData.mission_name(id), UI.FS_BODY,
				UI.TEXT if clickable else UI.TEXT_DIM)
		text.add_child(name_label)
		var desc := UI.label(TrainingData.mission_desc(id), UI.FS_TINY, Color(UI.TEXT_DIM, 0.86))
		desc.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		text.add_child(desc)
		h.add_child(text)

		var status_label := UI.label(TrainingData.status_text(status), UI.FS_SMALL,
				TrainingData.status_color(status))
		status_label.custom_minimum_size = Vector2(60, 0)
		status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		status_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(status_label)

		if clickable:
			var chev := UI._Chevron.new()
			chev.color = Color(UI.GOLD, 0.6)
			chev.custom_minimum_size = Vector2(10, 18)
			chev.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			h.add_child(chev)
			row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			row.mouse_entered.connect(func() -> void:
				row.add_theme_stylebox_override("panel", _row_style(status, true)))
			row.mouse_exited.connect(func() -> void:
				row.add_theme_stylebox_override("panel", _row_style(status, false)))
			row.gui_input.connect(func(event: InputEvent) -> void:
				if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
					_open_detail(id))
		else:
			# 锁住的关只压暗底色与状态色，标题保持可读（整行 0.55 会和战场底图糊在一起）
			row.mouse_default_cursor_shape = Control.CURSOR_ARROW
		_list_box.add_child(row)


# ── 详情弹层 ───────────────────────────────────────────────

func _open_detail(training_id: String) -> void:
	var m := TrainingData.mission(training_id)
	if m.is_empty():
		return
	_overlay = _make_overlay(TrainingData.mission_name(training_id))
	var body: VBoxContainer = _overlay.get_meta("body")

	var desc := UI.label(TrainingData.mission_desc(training_id), UI.FS_BODY, UI.TEXT)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(480, 0)
	body.add_child(desc)

	body.add_child(UI.label(Locale.t("training.rewards_label", {}, "Rewards:"), UI.FS_SMALL, UI.GOLD))
	for i in int(m["rewards"]):
		body.add_child(UI.label("• " + TrainingData.reward_text(training_id, i), UI.FS_SMALL, UI.TEXT_DIM))

	var prog := Meta.training_progress(training_id)
	if int(prog.get("attempts", 0)) > 0:
		body.add_child(UI.label("%s %d · %s %d" % [
				Locale.t("training.attempts", {}, "Attempts"), int(prog.get("attempts", 0)),
				Locale.t("training.best_score", {}, "Best"), int(prog.get("best", 0))],
				UI.FS_TINY, UI.TEXT_DIM))

	var row := UI.hbox(10)
	var start := UI.primary_button(Locale.t("training.start", {}, "Start"))
	start.pressed.connect(func() -> void:
		_close_overlay()
		_start_battle(training_id))
	row.add_child(start)
	var back := UI.button(Locale.t("common.back", {}, "Back"), UI.FS_SMALL)
	back.pressed.connect(func() -> void: _close_overlay())
	row.add_child(back)
	body.add_child(row)


func _start_battle(training_id: String) -> void:
	var hero_id := SaveData.last_hero()
	if hero_id == "":
		var heroes := Database.all_heroes()
		if heroes.is_empty():
			return
		hero_id = heroes[0].id
	var m := TrainingData.mission(training_id)
	Analytics.track("battle_start", {
		"mode": "training",
		"hero_id": hero_id,
		"difficulty": int(m.get("difficulty", 0)),
	})
	Router.go("battle", {
		"hero": hero_id,
		"training": training_id,
		"difficulty": int(m.get("difficulty", 0)),
	})


func _make_overlay(title_text: String) -> Control:
	var root := UI.overlay_root(self)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var panel := UI.panel(UI.PANEL, 16, UI.GOLD_DIM)
	panel.custom_minimum_size = Vector2(560, 0)
	center.add_child(panel)
	var body := UI.vbox(14)
	panel.add_child(body)
	body.add_child(UI.title(title_text, UI.FS_H3, UI.GOLD))
	root.set_meta("body", body)
	return root


func _close_overlay() -> void:
	if _overlay != null and is_instance_valid(_overlay):
		_overlay.queue_free()
	_overlay = null