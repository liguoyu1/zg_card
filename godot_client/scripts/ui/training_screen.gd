## 训练模式（/battle/training）
##
## 对齐 Flutter 版 TrainingScreen：顶部「基础出牌」教学入口 + 10 关训练清单（前置解锁、
## 勋章、状态徽章），点进详情看说明与奖励后开局。
## 与 Flutter 的差别：那边「开始训练」是 TODO，这里真的按训练关难度开一局，胜利即记通关并给勋章。
extends ScreenBase

var _overlay: CanvasLayer = null
var _list_box: VBoxContainer


func _build() -> void:
	content.add_child(topbar(Locale.t("training.title", {}, "Training"), "menu"))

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
	content.add_child(head)

	# 基础卡教学入口
	content.add_child(_basic_entry())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list_box = UI.vbox(8)
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list_box)
	content.add_child(scroll)

	_fill_list()


func _basic_entry() -> Control:
	var panel := UI.panel(Color("#14202e"), 12, Color("#2f4a66"))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var row := UI.hbox(14)
	panel.add_child(row)
	row.add_child(UI.badge("册", 44, Color("#2f6b73"), UI.TEXT, UI.FS_H3))
	var text := UI.vbox(2)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var t := UI.title(Locale.t("training.basic_card_title", {}, "Basic Cards"), UI.FS_H3, UI.TEXT)
	text.add_child(t)
	text.add_child(UI.label(Locale.t("training.basic_card_desc", {}, ""), UI.FS_SMALL, UI.TEXT_DIM))
	row.add_child(text)
	row.add_child(UI.label("›", UI.FS_H2, UI.GOLD))
	panel.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			Router.go("basic_card"))
	return panel


func _fill_list() -> void:
	for child in _list_box.get_children():
		child.queue_free()
	for m in TrainingData.MISSIONS:
		var id := str(m["id"])
		var status := Meta.training_status(id)
		var row := UI.panel(UI.PANEL, 10, UI.LINE)
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		var h := UI.hbox(12)
		row.add_child(h)

		# 勋章位：通关后按等级染色，未通关显示锁
		var medal_level := str(m["medal"])
		var medal_color := TrainingData.medal_color(medal_level)
		var badge_text := "★" if status == TrainingData.STATUS_COMPLETED else "锁"
		var badge_bg := medal_color if status == TrainingData.STATUS_COMPLETED else Color("#20293a")
		h.add_child(UI.badge(badge_text, 40, badge_bg, Color("#12161f"), UI.FS_BODY))

		var text := UI.vbox(2)
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var name_label := UI.label(TrainingData.mission_name(id), UI.FS_BODY, UI.TEXT)
		text.add_child(name_label)
		var desc := UI.label(TrainingData.mission_desc(id), UI.FS_SMALL, UI.TEXT_DIM)
		desc.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		text.add_child(desc)
		h.add_child(text)

		var status_label := UI.label(TrainingData.status_text(status), UI.FS_SMALL,
				TrainingData.status_color(status))
		status_label.custom_minimum_size = Vector2(80, 0)
		status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(status_label)

		if status != TrainingData.STATUS_LOCKED:
			row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			row.gui_input.connect(func(event: InputEvent) -> void:
				if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
					_open_detail(id))
		else:
			# 整行调到 0.55 会把文字和战场底图糊在一起（看不清写着什么）。
			# 改为只压暗底色与状态色，标题仍保持可读。
			row.add_theme_stylebox_override("panel", UI.stylebox(UI.SUNKEN, UI.R_MD, UI.HAIRLINE, 1, 10))
			name_label.add_theme_color_override("font_color", UI.TEXT_DIM)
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


func _make_overlay(title_text: String) -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.layer = 90
	add_child(layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(center)
	var panel := UI.panel(UI.PANEL, 16, UI.GOLD_DIM)
	panel.custom_minimum_size = Vector2(560, 0)
	center.add_child(panel)
	var body := UI.vbox(14)
	panel.add_child(body)
	body.add_child(UI.title(title_text, UI.FS_H3, UI.GOLD))
	layer.set_meta("body", body)
	return layer


func _close_overlay() -> void:
	if _overlay != null and is_instance_valid(_overlay):
		_overlay.queue_free()
	_overlay = null