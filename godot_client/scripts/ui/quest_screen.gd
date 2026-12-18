## 每日任务：3 条随机任务、领取奖励、每日 1 次刷新。
##
## 进度由 Meta.report() 在对局过程中累加（出牌 / 伤害 / 抽牌 / 英雄技能 / 斩杀首领 / 胜利）。
extends ScreenBase

var _list: VBoxContainer
var _scroll: ScrollContainer


func _build() -> void:
	content.add_child(topbar(Locale.t("quest.title", {}, "Daily Quests"), "menu"))

	# 跨天后第一次打开页面也要换任务：不能等打一局才刷新
	Meta.daily_check()

	var head := UI.hbox(12)
	# 顶栏已写「每日任务」，这里只放今日进度与刷新次数，别再重复一次标题
	head.add_child(UI.label(Locale.t("quest.progress", {}, "Today's quests"),
			UI.FS_SMALL, UI.TEXT_DIM))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var remain := MetaDefs.QUEST_REFRESH_PER_DAY - Meta.quest_refresh_used
	head.add_child(UI.label(Locale.t("quest.refresh_count", {"remaining": str(maxi(0, remain))},
			"剩余刷新 %d" % maxi(0, remain)), UI.FS_SMALL, UI.TEXT_DIM))
	content.add_child(head)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	_scroll = scroll
	_list = UI.vbox(12)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)

	Meta.quests_changed.connect(_rebuild)
	_rebuild()


func _rebuild() -> void:
	if _list == null:
		return
	for c in _list.get_children():
		c.queue_free()
	if Meta.quests.is_empty():
		_list.add_child(UI.label(Locale.t("quest.empty", {}, "No quests"), UI.FS_BODY, UI.TEXT_DIM))
		return
	for i in Meta.quests.size():
		_list.add_child(_row(i, Meta.quests[i]))
	if _scroll != null:
		await get_tree().process_frame
		_scroll.scroll_vertical = 0


func _row(index: int, q: Dictionary) -> Control:
	var card := UI.panel(UI.PANEL_LIGHT if not bool(q["claimed"]) else UI.PANEL, 12, UI.LINE)
	var box := UI.vbox(8)
	card.add_child(box)

	var top := UI.hbox(10)
	top.add_child(UI.title(Meta.quest_title(q), UI.FS_H3, UI.TEXT))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(spacer)
	var reward_text := ""
	if int(q["gold"]) > 0:
		reward_text += "+%d %s" % [int(q["gold"]), Locale.t("common.gold", {}, "Gold")]
	if int(q["dust"]) > 0:
		reward_text += "  +%d %s" % [int(q["dust"]), Locale.t("shop.dust", {}, "Dust")]
	top.add_child(UI.label(reward_text, UI.FS_SMALL, UI.GOLD))
	box.add_child(top)

	box.add_child(UI.label(Meta.quest_desc(q), UI.FS_SMALL, UI.TEXT_DIM))

	var bar := ProgressBar.new()
	bar.min_value = 0
	bar.max_value = int(q["target"])
	bar.value = int(q["progress"])
	bar.custom_minimum_size = Vector2(0, 14)
	bar.show_percentage = false
	box.add_child(bar)

	var foot := UI.hbox(10)
	foot.add_child(UI.label("%d / %d" % [int(q["progress"]), int(q["target"])],
			UI.FS_SMALL, UI.TEXT_DIM))
	var spacer2 := Control.new()
	spacer2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(spacer2)

	if bool(q["claimed"]):
		foot.add_child(UI.label(Locale.t("quest.claimed", {}, "Claimed"), UI.FS_SMALL, UI.OK_GREEN))
	elif bool(q["completed"]):
		var claim := UI.primary_button(Locale.t("quest.claim", {}, "Claim"))
		claim.pressed.connect(func() -> void:
			var got := Meta.claim_quest(index)
			if not got.is_empty():
				# 领取奖励是唯一的现金流入动作，之前只有 toast 没有声音
				Audio.play_sfx("gold", 0.04)
				# RK-01/F2：金币走待入账（服务端账本入账），toast 如实标注
				toast("+%d %s · %s" % [int(got.get("gold", 0)),
						Locale.t("common.gold", {}, "Gold"),
						Locale.t("common.pending_note", {}, "pending sync")])
			_rebuild())
		foot.add_child(claim)
	else:
		var refresh := UI.button(Locale.t("quest.refresh", {}, "Refresh"), UI.FS_SMALL)
		refresh.pressed.connect(_on_refresh.bind(index))
		foot.add_child(refresh)
	box.add_child(foot)
	return card

func _on_refresh(index: int) -> void:
	if Meta.refresh_quest(index):
		_rebuild()
	else:
		toast(Locale.t("quest.refresh_count", {"remaining": "0"}, "No refresh left"))
