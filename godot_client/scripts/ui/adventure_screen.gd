## 冒险：章节总览（战役卡列表）+ 征途地图（战徽拓扑）+ 征途结果。
##
## 三种视图由 `_run` 是否存在 / 是否仍在进行决定：
##   1. 总览：章节主视觉横幅 + 关卡战役卡列表（点卡看简报，再开战）
##   2. 征途：顶部血量/金币/层数，中间是铺在章节地图上的战徽点位（分支拓扑），
##      点徽记展开那一关的事件与详情，再决定进不进
##   3. 结果：胜利或失败 + 征途累计金币 + 返回章节
##
## 地图为什么是「地图底 + 点位」而不是把战役卡堆进图：
## Slay the Spire / Hades / Darkest Dungeon 都是底图 + 徽记节点 + 有厚度的连线，
## 一屏能看到整条路与分叉；卡片一进图就把分支压成长条队列，读不出前置关系。
##
## 战斗不在本页打完：把 mission / enemy_hero / run_hp 交给对战场景，
## 结算通过 `Meta.pending_run_result` 回传。
extends ScreenBase

const COL_W := 960.0
# 征途地图要横着摆 10 层（每层约 130px），960 的栏里只能看到 7 层，
# 所以征途视图单独放宽栏宽，一屏看得到起点到首领
const COL_W_RUN := 1400.0
const RUN_RAIL_W := 40.0

var _chapter_idx: int = 0
var _run: RogueliteRun = null
var _service := RogueliteService.new()

var _tabs: HBoxContainer
var _status: HFlowContainer
var _body: VBoxContainer
var _col_pad: MarginContainer
var _scroll: ScrollContainer
var _edges: Array = []
var _pad_w := -1


func portrait_base() -> bool:
	return true


## 源端 adventure_screen.dart:218 有 AdBannerSlot。
func _init() -> void:
	wants_banner = true


func music_track() -> String:
	return "adventure"


func _build() -> void:
	content.add_child(topbar(Locale.t("adventure.title", {}, "Adventure"), "menu"))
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

	# 宽屏（横屏 1600 宽）不能把内容拉成一条长带：正文统一收在 960 的栏里居中
	_col_pad = MarginContainer.new()
	_col_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_col_pad)
	_body = UI.vbox(10)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_col_pad.add_child(_body)
	_col_pad.resized.connect(_sync_col_pad)
	_sync_col_pad()

	_run = Meta.saved_run()
	_consume_pending()
	_refresh()


func _sync_col_pad() -> void:
	# 改 margin 会让 _col_pad 再次 resize，不设防就会自己调自己直到爆栈
	var w := _scroll.size.x
	if int(w) == _pad_w:
		return
	_pad_w = int(w)
	var target := COL_W_RUN if _run != null and _run.is_active() else COL_W
	var side := maxi(0, int((w - target) * 0.5))
	_col_pad.add_theme_constant_override("margin_left", side)
	_col_pad.add_theme_constant_override("margin_right", side)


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

	# 战败：把刚进的那一层退回「未选」，否则失败后连重打那一关都点不进去
	_run.unresolve(_run.current_layer)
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
		end_btn.custom_minimum_size = Vector2(0, UI.touch_min_h(38))
		end_btn.pressed.connect(_confirm_end_run)
		_status.add_child(end_btn)


func _rebuild_body() -> void:
	_pad_w = -1
	_sync_col_pad()
	for c in _body.get_children():
		c.queue_free()
	_edges.clear()
	if _run == null:
		_build_overview()
	elif _run.is_active():
		_build_run_view()
	else:
		_build_result()


# ── 总览：章节横幅 + 战役卡列表 ─────────────────────────────

func _build_overview() -> void:
	var ch: Dictionary = MetaDefs.CHAPTERS[_chapter_idx]
	var cid := str(ch["id"])
	var missions: Array = ch["missions"]
	var cleared := 0
	for m in missions:
		if Meta.cleared_missions.has(str(m[0])):
			cleared += 1

	_body.add_child(_chapter_banner(cid, missions.size(), cleared))
	_body.add_child(UI.vspace(4))

	var head := UI.hbox(10)
	_body.add_child(head)
	head.add_child(UI.label(Locale.t("roguelite.missions_title", {}, "Missions"),
			UI.FS_H3, UI.GOLD))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	head.add_child(UI.label("%d / %d" % [cleared, missions.size()], UI.FS_SMALL, UI.TEXT_DIM))

	for m in missions:
		var card := LevelCard.new()
		card.setup(_mission_payload(cid, m))
		_body.add_child(card)
		var mm: Array = m
		card.activated.connect(func(_c: LevelCard) -> void: _open_briefing(mm))

	_body.add_child(UI.vspace(12))
	_body.add_child(_history_block())


## 章节横幅：章节主视觉 + 章号 + 章名 + 一句描述 + 进度 + 开始征途
func _chapter_banner(cid: String, total: int, cleared: int) -> Control:
	var host := Control.new()
	host.custom_minimum_size = Vector2(0, 248)
	host.clip_contents = true

	var art := TextureRect.new()
	art.texture = _chapter_art(cid)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.add_child(art)
	host.add_child(_scrim(Color(0.05, 0.045, 0.035, 0.90), Color(0.05, 0.045, 0.035, 0.34),
			0.62, true))
	host.add_child(_scrim(Color(0, 0, 0, 0), Color(0.03, 0.025, 0.02, 0.85), 0.55, false))

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 18)
	margin.add_theme_constant_override("margin_right", 28)
	host.add_child(margin)

	var col := UI.vbox(6)
	margin.add_child(col)

	# 章号与章名并排：省下一整行高度，底部才留得出进度条和按钮的位置
	var kicker := UI.hbox(12)
	kicker.alignment = BoxContainer.ALIGNMENT_BEGIN
	col.add_child(kicker)
	var num := UI.label("%02d" % (_chapter_idx + 1), UI.FS_H2, UI.GOLD)
	num.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	kicker.add_child(num)
	var title := UI.label(Locale.t("adventure.%s.name" % cid, {}, cid), UI.FS_H1,
			UI.GOLD_BRIGHT)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	kicker.add_child(title)
	var desc := UI.label(Locale.t("adventure.%s.desc" % cid, {}, ""), UI.FS_SMALL,
			Color(UI.TEXT_DIM, 0.95))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(560, 0)
	col.add_child(desc)

	# 文字列只负责标题与描述；进度和「开始征途」改成锚在横幅底部的一行。
	# 之前把它们塞进同一条 VBox，内容一高就被 margin 挤出 host，
	# clip_contents 直接裁掉——真机上按钮看不见也点不到。
	var foot := UI.hbox(14)
	foot.mouse_filter = Control.MOUSE_FILTER_PASS
	foot.anchor_left = 0.0
	foot.anchor_right = 1.0
	foot.anchor_top = 1.0
	foot.anchor_bottom = 1.0
	foot.offset_left = 28
	foot.offset_right = -28
	foot.offset_top = -84
	foot.offset_bottom = -16
	host.add_child(foot)
	var pcol := UI.vbox(4)
	pcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pcol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(pcol)
	pcol.add_child(UI.label(Locale.t("roguelite.missions_total",
			{"cleared": str(cleared), "total": str(total)}, "Cleared %d / %d" % [cleared, total]),
			UI.FS_TINY, Color(UI.TEXT_DIM, 0.95)))
	var track := ProgressBar.new()
	track.min_value = 0
	track.max_value = maxi(1, total)
	track.value = cleared
	track.show_percentage = false
	track.custom_minimum_size = Vector2(0, 8)
	track.custom_minimum_size = Vector2(0, 10)
	track.add_theme_stylebox_override("background",
			UI.stylebox(Color(0, 0, 0, 0.5), 5, Color(UI.GOLD, 0.28), 1, 0))
	track.add_theme_stylebox_override("fill", UI.stylebox(UI.GOLD, 4, Color(0, 0, 0, 0), 0, 0))
	pcol.add_child(track)

	var start := UI.primary_button(Locale.t("roguelite.start_run", {}, "Start Run"))
	start.custom_minimum_size = Vector2(236, UI.touch_min_h(54))
	start.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	start.pressed.connect(_pick_hero_for_run)
	foot.add_child(start)
	return host


## 关卡战役卡的数据：插画取本章主视觉的一段，右侧站本关敌将
func _mission_payload(cid: String, m: Array) -> Dictionary:
	var mid := str(m[0])
	var hero := Database.hero(str(m[1]))
	var chips: Array = []
	if hero != null:
		chips.append({"icon": "sword", "text": Locale.t("hero.%s.name" % hero.id, {},
				hero.name), "color": Color(UI.TEXT_DIM, 0.95)})
	chips.append({"icon": "coin", "text": "+%d" % int(m[4]), "color": UI.GOLD})
	var rewards: Array = m[5] if m.size() > 5 else []
	if not rewards.is_empty():
		chips.append({"icon": "card", "text": str(rewards.size()),
			"color": Color(UI.TEXT_DIM, 0.95)})

	var state := "available"
	var action := Locale.t("adventure.challenge", {}, "Fight")
	if Meta.cleared_missions.has(mid):
		state = "cleared"
		action = Locale.t("adventure.cleared", {}, "Done")

	return {
		"id": mid,
		"badge": mid,
		"title": Locale.t("mission.%s.name" % mid, {}, mid),
		"desc": _mission_desc(mid, hero, bool(m[6]) if m.size() > 6 else false),
		"art": _chapter_art(cid),
		"figure": Database.hero_cut_texture(hero.id) if hero != null else null,
		"chips": chips,
		"difficulty": int(m[2]),
		"boss": bool(m[6]) if m.size() > 6 else false,
		"state": state,
		"action": action,
		"art_focus": float(int(m[2]) + Meta.cleared_missions.size()) * 0.21 - floor(
				float(int(m[2]) + Meta.cleared_missions.size()) * 0.21),
	}


## 关卡说明：l10n 里写过就用自己的文案，没写的关按「对阵谁 + 打到哪」兜底，
## 免得卡面上出现一串空白或键名
func _mission_desc(mid: String, hero: Variant, is_boss: bool) -> String:
	var own := Locale.t("mission.%s.description" % mid, {}, "")
	if own != "":
		return own
	var hname := Locale.t("hero.%s.name" % hero.id, {}, hero.name) if hero != null else ""
	var key := "adventure.brief_boss" if is_boss else "adventure.brief_objective"
	if mid.ends_with("-1") or mid.ends_with("-2"):
		key = "adventure.brief_duel"
	return Locale.t(key, {"hero": hname}, "")


## 关卡简报：一段章节图 + 敌将立绘 + 敌方主将 + 奖励 + 开战
func _open_briefing(m: Array) -> void:
	var mid := str(m[0])
	var hero := Database.hero(str(m[1]))
	var ch: Dictionary = MetaDefs.CHAPTERS[_chapter_idx]
	var cid := str(ch["id"])
	var d := _modal(Locale.t("mission.%s.name" % mid, {}, mid), 620)
	var body: VBoxContainer = d["body"]

	var hero_host := Control.new()
	hero_host.custom_minimum_size = Vector2(0, 150)
	hero_host.clip_contents = true
	body.add_child(hero_host)
	var art := TextureRect.new()
	art.texture = _chapter_art(cid)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hero_host.add_child(art)
	hero_host.add_child(_scrim(Color(0, 0, 0, 0.08), Color(0.04, 0.035, 0.03, 0.82), 0.55, false))
	if hero != null:
		var cut := TextureRect.new()
		cut.texture = Database.hero_cut_texture(hero.id)
		cut.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		cut.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		cut.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cut.anchor_left = 1.0
		cut.anchor_right = 1.0
		cut.anchor_top = 0.0
		cut.anchor_bottom = 1.0
		cut.offset_left = -180.0
		cut.offset_right = -8.0
		cut.offset_top = 6.0
		cut.offset_bottom = 4.0
		hero_host.add_child(cut)

	var desc := UI.label(_mission_desc(str(m[0]), Database.hero(str(m[1])),
			bool(m[6]) if m.size() > 6 else false), UI.FS_SMALL,
			Color(UI.TEXT_DIM, 0.95))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(desc)

	var info := UI.hbox(12)
	body.add_child(info)
	if hero != null:
		info.add_child(UI.label("%s %s" % [Locale.t("adventure.enemy", {}, "Enemy"),
				Locale.t("hero.%s.name" % hero.id, {}, hero.name)], UI.FS_SMALL, UI.TEXT))
	info.add_child(UI.label("%s %d" % [Locale.t("adventure.difficulty", {}, "Difficulty"),
			int(m[2])], UI.FS_SMALL, UI.GOLD))
	info.add_child(UI.label("◆ +%d" % int(m[4]), UI.FS_SMALL, UI.GOLD))

	var rewards: Array = m[5] if m.size() > 5 else []
	if not rewards.is_empty():
		var names: Array = []
		for rid in rewards:
			names.append(Locale.t("card.%s.name" % str(rid), {}, str(rid)))
		body.add_child(UI.label("%s %s" % [Locale.t("adventure.rewards", {}, "Rewards"),
				", ".join(names)], UI.FS_TINY, Color(UI.TEXT_DIM, 0.9)))

	var row := UI.hbox(12)
	row.alignment = BoxContainer.ALIGNMENT_END
	body.add_child(row)
	var dd := d
	var close := UI.button(Locale.t("common.close", {}, "Close"))
	close.custom_minimum_size = Vector2(140, UI.touch_min_h(50))
	close.pressed.connect(func() -> void: dd["close"].call())
	row.add_child(close)
	var go := UI.primary_button(Locale.t("adventure.start_battle", {}, "Fight"))
	go.custom_minimum_size = Vector2(180, UI.touch_min_h(50))
	go.pressed.connect(func() -> void:
		dd["close"].call()
		_start_mission_battle(str(m[0])))
	row.add_child(go)


## 单关直接开战（不进征途）
func _start_mission_battle(mid: String) -> void:
	var m := MetaDefs.mission(mid)
	if m.is_empty():
		return
	Analytics.track("battle_start", {"mode": "adventure_mission", "difficulty": int(m[2])})
	Router.go("battle", {
		"mission": mid,
		"enemy_hero": str(m[1]),
		"difficulty": int(m[2]),
	})


func _history_block() -> Control:
	var hist := UI.bare(8)
	var hv := UI.vbox(6)
	hist.add_child(hv)
	hv.add_child(UI.label(Locale.t("roguelite.history_title", {}, "Run history"),
			UI.FS_SMALL, UI.GOLD))
	hv.add_child(_history_row(Locale.t("roguelite.chapters_cleared", {}, "Chapters cleared"),
			"%d / %d" % [int(Meta.stats.get("chaptersCleared", 0)), MetaDefs.CHAPTERS.size()]))
	hv.add_child(_history_row(Locale.t("roguelite.gold_earned_total", {}, "Gold earned (total)"),
			str(int(Meta.stats.get("totalGoldEarned", 0)))))
	return hist


func _history_row(label: String, value: String) -> Control:
	var row := UI.hbox(8)
	var l := UI.label(label, UI.FS_SMALL, UI.TEXT_DIM)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	row.add_child(UI.label(value, UI.FS_SMALL, UI.TEXT))
	return row


# ── 选择英雄：两列大卡 + 滚动 ──────────────────────────────

func _pick_hero_for_run() -> void:
	var d := _modal(Locale.t("roguelite.pick_hero", {}, "Pick a Hero"), 1000)
	var body: VBoxContainer = d["body"]

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, minf(448.0, size.y - 250.0))
	body.add_child(scroll)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)

	for h in Database.all_heroes():
		var cell := UI.card(12)
		cell.custom_minimum_size = Vector2(0, 240)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(cell)

		var inner := UI.hbox(12)
		cell.add_child(inner)
		var cut := TextureRect.new()
		cut.texture = Database.hero_cut_texture(h.id)
		cut.custom_minimum_size = Vector2(176, 224)
		cut.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		cut.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		cut.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		inner.add_child(cut)

		var info := UI.vbox(4)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		inner.add_child(info)
		info.add_child(UI.label(Locale.t("hero.%s.name" % h.id, {}, h.name),
				UI.FS_H2, UI.GOLD_BRIGHT))
		info.add_child(UI.label("%s · %s" % [
			Locale.t("owner.%s" % h.class_id, {}, h.class_id),
			Locale.t("hero.%s.kingdom" % h.id, {}, h.kingdom)], UI.FS_SMALL, UI.TEXT_DIM))
		var btn := UI.button(Locale.t("roguelite.pick_card", {}, "Select"))
		btn.custom_minimum_size = Vector2(0, UI.touch_min_h(46))
		var hero_id := h.id
		var dd := d
		btn.pressed.connect(func() -> void:
			dd["close"].call()
			_start_run(hero_id))
		info.add_child(btn)


func _start_run(hero_id: String) -> void:
	var ch: Dictionary = MetaDefs.CHAPTERS[_chapter_idx]
	_run = _service.start_run(hero_id, str(ch["id"]), 0)
	Meta.save_run(_run)
	_scroll.scroll_vertical = 0
	_refresh()


# ── 征途地图 ───────────────────────────────────────────────

func _build_run_view() -> void:
	var head := UI.hbox(10)
	_body.add_child(head)
	head.add_child(UI.label("%s · %s" % [
		Locale.t("roguelite.map", {}, "Map"),
		Locale.t("adventure.%s.name" % _run.chapter_id, {}, _run.chapter_id)],
		UI.FS_H3, UI.GOLD))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var runner := Database.hero(_run.hero_id)
	if runner != null:
		head.add_child(UI.label(Locale.t("hero.%s.name" % runner.id, {}, runner.name),
				UI.FS_SMALL, UI.TEXT_DIM))

	# 横向分支条：从左往右一层一层推进，同层多张就上下排成一条分叉。
	# 横屏 1600×720 里竖着排只能看到两三关，横过来才一屏看完整条路。
	var strip := UI.hbox(0)
	strip.alignment = BoxContainer.ALIGNMENT_CENTER
	strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	# 层数多起来（10 层 ≈ 1600px）一屏放不下，装进横向滚动：
	# 滚动条不显示，靠拖动/滚轮平移，当前层自动居中
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 250)
	scroll.add_child(strip)
	_body.add_child(scroll)

	var cols: Array = []
	for li in _run.layers.size():
		# 每列固定高：层号钉在顶部同一水平线，节点区在下面居中。
		# 单节点层（起点/首领）因此跟双节点层的中线对齐，不会一列高一列低
		var col := UI.vbox(0)
		col.custom_minimum_size = Vector2(0, 244)
		col.add_child(_layer_tag(li))
		var holder := CenterContainer.new()
		holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(holder)
		var box := UI.vbox(8)
		box.alignment = BoxContainer.ALIGNMENT_CENTER
		holder.add_child(box)
		var nodes: Array = []
		for n in _run.layers[li]:
			var nd := _run_node(n)
			nd.set_meta("node_id", str(n["id"]))
			box.add_child(nd)
			nodes.append(nd)
		cols.append({"col": col, "nodes": nodes})

	_edges.clear()
	for li in cols.size():
		if li > 0:
			var e := RunEdge.new()
			e.prev_nodes = cols[li - 1]["nodes"]
			e.cur_nodes = cols[li]["nodes"]
			e.prev_chosen = _run.chosen_id(li - 1)
			e.cur_chosen = _run.chosen_id(li)
			e.prev_active = int(li) - 1 <= _run.current_layer
			strip.add_child(e)
			_edges.append(e)
		strip.add_child(cols[li]["col"])

	_center_on_layer(scroll, cols)

	_body.add_child(UI.vspace(6))
	_body.add_child(_legend())
	_body.add_child(UI.vspace(2))
	_body.add_child(UI.label(Locale.t("roguelite.branch_hint", {},
			"One path per layer"), UI.FS_SMALL, Color(UI.TEXT_DIM, 0.8),
			HORIZONTAL_ALIGNMENT_CENTER))
	_redraw_edges_deferred()


## 布局要等两帧才稳定，之后让每条路线重画一次，
## 这样弧线端点是战徽圆环的真实切点，而不是按比例的估算位置。
func _redraw_edges_deferred() -> void:
	if _edges.is_empty():
		return
	await get_tree().process_frame
	await get_tree().process_frame
	for e in _edges:
		if is_instance_valid(e):
			e.queue_redraw()


## 把当前层推到地图正中，路走到后面也不会跑出屏幕外
func _center_on_layer(scroll: ScrollContainer, cols: Array) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_instance_valid(scroll) or cols.is_empty():
		return
	var li := clampi(_run.current_layer, 0, cols.size() - 1)
	var col: Control = cols[li]["col"]
	var c: float = col.get_global_rect().get_center().x \
			+ float(scroll.scroll_horizontal) - scroll.get_global_rect().position.x
	scroll.scroll_horizontal = int(c - scroll.size.x * 0.5)


## 图例：每个颜色对应一类节点，玩家不用点开就知道哪些是战斗、哪些是补给
func _legend() -> Control:
	var row := UI.hbox(18)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var items := [
		[UI.CRIMSON, "roguelite.node_battle", "Battle"],
		[Color("#9c5a2c"), "roguelite.node_side", "Side"],
		[UI.JADE, "roguelite.rest_title", "Rest"],
		[UI.GOLD, "roguelite.shop_title", "Shop"],
		[Color("#4f7f78"), "roguelite.node_event", "Encounter"],
		[Color("#8f2c21"), "adventure.boss", "BOSS"],
	]
	for it in items:
		var cell := UI.hbox(6)
		var dot := Panel.new()
		dot.custom_minimum_size = Vector2(10, 10)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.add_theme_stylebox_override("panel",
				UI.stylebox(it[0], 5, Color(0, 0, 0, 0.4), 1, 0))
		cell.add_child(dot)
		cell.add_child(UI.label(Locale.t(str(it[1]), {}, str(it[2])), UI.FS_TINY,
				Color(UI.TEXT_DIM, 0.9)))
		row.add_child(cell)
	return row


func _layer_tag(li: int) -> Control:
	var host := Control.new()
	host.custom_minimum_size = Vector2(0, 18)
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var is_cur := li == _run.current_layer
	var num := UI.label(str(li + 1), UI.FS_SMALL if is_cur else UI.FS_TINY,
			UI.GOLD_BRIGHT if is_cur else Color(UI.TEXT_DIM, 0.6),
			HORIZONTAL_ALIGNMENT_CENTER)
	num.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	num.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(num)
	return host


## 层与层之间的行军路线：从上一行战徽的下沿弧到下一行的上沿。
## 走过的路是铸金三层描边（外晕→内芯），可走的路是暗金细线 + 沿线流下的光点，
## 走不到的路只留一道极淡刻痕，整张地图的骨架仍然看得见。
class RunEdge extends Control:
	const SEG := 22
	var prev_nodes: Array = []
	var cur_nodes: Array = []
	var prev_chosen: String = ""
	var cur_chosen: String = ""
	var prev_active: bool = false
	var phase := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(36, 0)
		resized.connect(queue_redraw)
		set_process(true)

	func _has_open() -> bool:
		return prev_active and cur_chosen == ""

	func _process(delta: float) -> void:
		if not _has_open():
			return
		phase = fmod(phase + delta * 0.42, 1.0)
		queue_redraw()

	func _draw() -> void:
		if prev_nodes.is_empty() or cur_nodes.is_empty():
			return
		var origin := get_global_position()
		for pn in prev_nodes:
			if not is_instance_valid(pn):
				continue
			var a: Vector2 = pn.right_anchor() - origin
			for cn in cur_nodes:
				if not is_instance_valid(cn):
					continue
				var b: Vector2 = cn.left_anchor() - origin
				var taken := str(pn.get_meta("node_id", "")) == prev_chosen \
						and str(cn.get_meta("node_id", "")) == cur_chosen
				var open_path := _has_open() and (prev_chosen == "" \
						or str(pn.get_meta("node_id", "")) == prev_chosen)
				var pts := _curve(a, b)
				if taken:
					draw_polyline(pts, Color(0.02, 0.015, 0.01, 0.5), 8.5, true)
					draw_polyline(pts, Color(UI.GOLD, 0.15), 11.0, true)
					draw_polyline(pts, Color(UI.GOLD, 0.85), 2.8, true)
					draw_polyline(pts, Color(UI.GOLD_BRIGHT, 0.95), 1.1, true)
				elif open_path:
					draw_polyline(pts, Color(0.02, 0.015, 0.01, 0.45), 3.6, true)
					draw_polyline(pts, Color(UI.GOLD, 0.40), 1.6, true)
					var p := _at(pts, phase)
					draw_circle(p, 5.4, Color(0.98, 0.86, 0.55, 0.09))
					draw_circle(p, 2.2, Color(0.98, 0.88, 0.62, 0.85))
				else:
					draw_polyline(pts, Color(0.02, 0.015, 0.01, 0.32), 3.0, true)
					draw_polyline(pts, Color(0.60, 0.55, 0.46, 0.20), 1.4, true)

	## 三次贝塞尔：控制点压在水平中线上，形成一路右行的 S 弧
	func _curve(a: Vector2, b: Vector2) -> PackedVector2Array:
		var mid_x := (a.x + b.x) * 0.5
		var out := PackedVector2Array()
		for i in SEG + 1:
			var t := float(i) / float(SEG)
			out.append(_bez(a, Vector2(mid_x, a.y), Vector2(mid_x, b.y), b, t))
		return out

	func _bez(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
		var u := 1.0 - t
		return p0 * (u * u * u) + p1 * (3.0 * u * u * t) \
				+ p2 * (3.0 * u * t * t) + p3 * (t * t * t)

	func _at(pts: PackedVector2Array, t: float) -> Vector2:
		return pts[clampi(int(t * float(pts.size() - 1)), 0, pts.size() - 1)]


## 节点状态：本层已选 / 本层已选别条 / 可进 / 未解锁
func _node_state(n: Dictionary) -> String:
	var layer := int(n.get("layer", 0))
	if _run.chosen_id(layer) == str(n["id"]):
		return "cleared"
	if _run.is_resolved(layer):
		return "missed"
	return "available" if _run.can_access_node(n) else "locked"


## 战徽节点：地图上只放这枚圆牌，点开才展开大战役卡
func _run_node(n: Dictionary) -> RunNode:
	var type := str(n.get("type", RogueliteRun.TYPE_BATTLE))
	var accent := UI.CRIMSON
	var glyph := "sword"
	match type:
		RogueliteRun.TYPE_BOSS:
			accent = Color("#8f2c21")
		RogueliteRun.TYPE_REST:
			accent = UI.JADE
			glyph = "hp"
		RogueliteRun.TYPE_SHOP:
			accent = UI.GOLD
			glyph = "coin"
		RogueliteRun.TYPE_EVENT:
			accent = Color("#4f7f78")
			glyph = "gift"
		_:
			if bool(n.get("side", false)):
				accent = Color("#9c5a2c")

	var node: RunNode = RunNode.new()
	node.setup(n, _node_state(n), accent, glyph, str(n.get("title", "")))
	node.tapped.connect(_on_node_tapped)
	return node


## 点徽记先展开详情，再决定进不进
func _on_node_tapped(node: Dictionary) -> void:
	if _run == null or not _run.is_active():
		return
	_open_node_detail(node)


func _open_node_detail(n: Dictionary) -> void:
	var state := _node_state(n)
	var d := _modal(str(n.get("title", "")), 900)
	var body: VBoxContainer = d["body"]

	var card := LevelCard.new()
	# 宽度必须在 setup 之前给：setup 只会写高度，事后补 Vector2(848, 0) 会把它清零
	card.custom_minimum_size = Vector2(848, LevelCard.H_STD)
	card.setup(_node_payload(n, state))
	card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	body.add_child(card)

	var row := UI.hbox(12)
	row.alignment = BoxContainer.ALIGNMENT_END
	body.add_child(row)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)

	if state == "available":
		var type := str(n.get("type", RogueliteRun.TYPE_BATTLE))
		var label := Locale.t("adventure.start_battle", {}, "Fight")
		if type == RogueliteRun.TYPE_REST:
			label = Locale.t("roguelite.rest_title", {}, "Rest")
		elif type == RogueliteRun.TYPE_SHOP:
			label = Locale.t("roguelite.shop_title", {}, "Shop")
		elif type == RogueliteRun.TYPE_EVENT:
			label = Locale.t("roguelite.event_title", {}, "Encounter")
		var dd := d
		var go := UI.primary_button(label)
		go.custom_minimum_size = Vector2(180, UI.touch_min_h(52))
		go.pressed.connect(func() -> void:
			dd["close"].call()
			_execute_node(n))
		row.add_child(go)
	else:
		body.add_child(UI.label(Locale.t("adventure.locked" if state == "locked"
				else "roguelite.missed", {}, "Locked"), UI.FS_SMALL,
				Color(UI.TEXT_DIM, 0.8), HORIZONTAL_ALIGNMENT_RIGHT))

	var dd2 := d
	var close := UI.button(Locale.t("common.close", {}, "Close"))
	close.custom_minimum_size = Vector2(140, UI.touch_min_h(52))
	close.pressed.connect(func() -> void: dd2["close"].call())
	row.add_child(close)


## 详情弹窗里那张大战役卡的数据
func _node_payload(n: Dictionary, state: String) -> Dictionary:
	var type := str(n.get("type", RogueliteRun.TYPE_BATTLE))
	var mission_id := str(n.get("mission_id", ""))
	var m := MetaDefs.mission(mission_id)
	var chips: Array = []
	var figure: Texture2D = null
	var difficulty := -1
	if not m.is_empty():
		var hero := Database.hero(str(m[1]))
		if hero != null:
			figure = Database.hero_cut_texture(hero.id)
			chips.append({"icon": "sword", "text": Locale.t("hero.%s.name" % hero.id, {},
					hero.name), "color": Color(UI.TEXT_DIM, 0.95)})
		chips.append({"icon": "coin", "text": "+%d" % int(m[4]), "color": UI.GOLD})
		difficulty = int(m[2])
	else:
		var desc_key := "roguelite.shop_desc"
		var chip_color := UI.GOLD
		var chip_icon := "coin"
		if type == RogueliteRun.TYPE_REST:
			desc_key = "roguelite.rest_desc"
			chip_color = UI.JADE
			chip_icon = "hp"
		elif type == RogueliteRun.TYPE_EVENT:
			desc_key = "roguelite.event_desc"
			chip_color = Color("#7fb3a8")
			chip_icon = "gift"
		chips.append({"icon": chip_icon, "text": Locale.t(desc_key, {}, ""),
			"color": chip_color})
		if type == RogueliteRun.TYPE_EVENT:
			chips.append({"icon": "coin", "text": "+%d" % RogueliteService.EVENT_GOLD,
				"color": UI.GOLD})

	var accent := UI.CRIMSON
	var tag := Locale.t("roguelite.node_battle", {}, "Battle")
	var glyph := "sword"
	match type:
		RogueliteRun.TYPE_BOSS:
			accent = Color("#8f2c21")
			tag = Locale.t("adventure.boss", {}, "BOSS")
		RogueliteRun.TYPE_REST:
			accent = UI.JADE
			tag = Locale.t("roguelite.rest_title", {}, "Rest")
			glyph = "hp"
		RogueliteRun.TYPE_SHOP:
			accent = UI.GOLD
			tag = Locale.t("roguelite.shop_title", {}, "Shop")
			glyph = "coin"
		RogueliteRun.TYPE_EVENT:
			accent = Color("#4f7f78")
			tag = Locale.t("roguelite.node_event", {}, "Encounter")
			glyph = "gift"
		_:
			if bool(n.get("side", false)):
				accent = Color("#9c5a2c")
				tag = Locale.t("roguelite.node_side", {}, "Side")

	return {
		"id": str(n["id"]),
		"badge": mission_id,
		"title": str(n.get("title", "")),
		"desc": _node_desc(n),
		"art": _chapter_art(_run.chapter_id),
		"figure": figure,
		"chips": chips,
		"difficulty": difficulty,
		"boss": type == RogueliteRun.TYPE_BOSS,
		"state": state,
		"lock_hint": Locale.t("adventure.locked", {}, "Locked") if state == "locked" else "",
		"accent": accent,
		"tag": tag,
		"glyph": glyph,
		"jade": type == RogueliteRun.TYPE_REST or type == RogueliteRun.TYPE_SHOP,
		"compact": false,
		"art_focus": float(int(n.get("layer", 0)) % 4) / 3.0,
		"action": "",
		"hide_action": true,
	}


## 战斗节点没有自带说明时，用关卡本身的说明；补给/奇遇用自己的描述
func _node_desc(n: Dictionary) -> String:
	var own := str(n.get("desc", ""))
	if own != "":
		return own
	var type := str(n.get("type", RogueliteRun.TYPE_BATTLE))
	if type == RogueliteRun.TYPE_REST:
		return Locale.t("roguelite.rest_desc", {}, "")
	if type == RogueliteRun.TYPE_SHOP:
		return Locale.t("roguelite.shop_desc", {}, "")
	if type == RogueliteRun.TYPE_EVENT:
		return Locale.t("roguelite.event_desc", {}, "")
	var m := MetaDefs.mission(str(n.get("mission_id", "")))
	if m.is_empty():
		return ""
	return _mission_desc(str(m[0]), Database.hero(str(m[1])),
			bool(m[6]) if m.size() > 6 else false)


func _execute_node(node: Dictionary) -> void:
	if _run == null or not _run.is_active():
		return
	match str(node.get("type", "")):
		RogueliteRun.TYPE_REST:
			_run.enter_node(node)
			Meta.save_run(_run)
			_do_rest()
		RogueliteRun.TYPE_SHOP:
			_run.enter_node(node)
			Meta.save_run(_run)
			_show_shop()
		RogueliteRun.TYPE_EVENT:
			_run.enter_node(node)
			_run.gold += RogueliteService.EVENT_GOLD
			Meta.save_run(_run)
			_refresh()
			_show_reward_picker()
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


# ── 素材 / 遮罩 ────────────────────────────────────────────

func _chapter_art(cid: String) -> Texture2D:
	var path := "res://assets/ui/chapters/%s.webp" % cid
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


## 侧向或纵向渐变压暗
func _scrim(from: Color, to: Color, stop: float, horizontal: bool) -> TextureRect:
	var grad := Gradient.new()
	grad.colors = PackedColorArray([from, to, to])
	grad.offsets = PackedFloat32Array([0.0, stop, 1.0])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(1, 0) if horizontal else Vector2(0, 1)
	var tr := TextureRect.new()
	tr.texture = tex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return tr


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