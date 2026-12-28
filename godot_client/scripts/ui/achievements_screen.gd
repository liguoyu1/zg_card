## 成就（含玩家统计）：与 Flutter `achievement_screen.dart` 同结构。
##
## 两页签：
##   1. 成就——完成度圆环 + 已解锁数 + 等级 + 称号，7 类筛选，逐条进度条
##   2. 统计——场次/伤害/金币/连胜/收藏/英雄胜场 + 最近 10 场对战
##
## 胜率类成就在样本不足 20 场时进度显示 0（源实现同样如此，避免「2 胜 2 场 = 100%」假满条）。
extends ScreenBase

## 带称号的成就（源的 titleReward 非空项）；称号文本走 achievement.<id>.reward
const TITLED := [
	"ach_50_wins", "ach_100_wins", "ach_200_wins", "ach_500_wins",
	"ach_collect_150", "ach_adventure_all",
	"ach_damage_5k", "ach_damage_10k", "ach_damage_20k",
	"ach_gold_10k", "ach_streak_10", "ach_streak_20",
	"ach_hero_sunbin_50", "ach_hero_wuqi_50", "ach_hero_lianpo_50",
	"ach_hero_suqing_50", "ach_hero_zhangyi_50", "ach_hero_guiguzi_50",
]

const CATEGORIES := ["all", "battle", "collection", "adventure", "gold", "streak", "hero"]
const CAT_MATCH := {
	"battle": ["win", "match", "damage", "winrate"],
	"collection": ["collect"],
	"adventure": ["adventure"],
	"gold": ["gold"],
	"streak": ["streak"],
	"hero": ["hero"],
}

var _tab: int = 0
var _cat: String = "all"
var _tabs: HBoxContainer
var _body: VBoxContainer
var _scroll: ScrollContainer


func portrait_base() -> bool:
	return true


## 源端 achievement_screen.dart 有 2 处 AdBannerSlot。
func _init() -> void:
	wants_banner = true


func _build() -> void:
	var bar := topbar(Locale.t("achievement.title", {}, "Achievements"), "menu")
	# 顶栏右侧两个入口，对齐 Flutter achievement_screen.dart:70-82：
	# 排行榜 + 英雄统计。之前 hero_stats 只有路由映射、全仓库没有调用点，
	# 这页成了孤岛 —— 玩家根本进不去。
	var rank_btn := UI.pill_button(Locale.t("leaderboard.title", {}, "Leaderboard"), UI.FS_SMALL)
	rank_btn.custom_minimum_size = Vector2(0, 42)
	rank_btn.pressed.connect(func() -> void: Router.go("rank"))
	bar.add_child(rank_btn)
	var hs_btn := UI.pill_button(Locale.t("hero_stats.title", {}, "Hero Stats"), UI.FS_SMALL)
	hs_btn.custom_minimum_size = Vector2(0, 42)
	hs_btn.pressed.connect(func() -> void: Router.go("hero_stats"))
	bar.add_child(hs_btn)
	content.add_child(bar)

	_tabs = UI.hbox(8)
	content.add_child(_tabs)
	# 不再在 tab 条下面压一条通栏 1px 分隔线：真机上它就是一道横贯屏幕的亮线，
	# 和用户反复指出的「多余的一条线」是同一种观感。tab 自身的选中底条已经够了。

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(_scroll)
	_body = UI.vbox(10)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_body)
	UI.drag_scroll(_scroll)

	_refresh()


func _refresh() -> void:
	_rebuild_tabs()
	_rebuild_body()


func _rebuild_tabs() -> void:
	for c in _tabs.get_children():
		c.queue_free()
	var labels := [
		Locale.t("achievement.title", {}, "Achievements"),
		Locale.t("achievement.stats_title", {}, "Stats"),
	]
	for i in labels.size():
		var btn := UI.filter_chip(labels[i], i == _tab)
		var idx := i
		btn.pressed.connect(func() -> void:
			_tab = idx
			_refresh())
		_tabs.add_child(btn)


func _rebuild_body() -> void:
	for c in _body.get_children():
		c.queue_free()
	if _tab == 0:
		_build_overview()
		_build_category_bar()
		_build_list()
	else:
		_build_stats()


# ── 成就页 ─────────────────────────────────────────────────

func _build_overview() -> void:
	var total := MetaDefs.ACHIEVEMENTS.size()
	var done := Meta.achievements.size()
	var card := UI.bare(0)
	_body.add_child(card)
	var row := UI.hbox(14)
	card.add_child(row)

	var ring := ProgressRing.new()
	ring.custom_minimum_size = Vector2(64, 64)
	ring.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ring)
	ring.set_value(0.0 if total == 0 else float(done) / float(total))

	var info := UI.vbox(4)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	info.add_child(UI.label(Locale.t("achievement.unlocked_count", {
		"unlocked": str(done), "total": str(total)}, "%d/%d" % [done, total]),
		UI.FS_H3, UI.TEXT))
	info.add_child(UI.label(Locale.t("achievement.level_label", {
		"level": str(Meta.level)}, "Level %d" % Meta.level), UI.FS_SMALL, UI.TEXT_DIM))

	var title := _current_title()
	if title != "":
		var chip := UI.bare(0)
		chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		chip.add_child(UI.label("「%s」" % title, UI.FS_TINY, UI.GOLD))
		info.add_child(chip)


## 已解锁成就里最后一条带称号的（源的取法：titles.last）
func _current_title() -> String:
	var best := ""
	for a in MetaDefs.ACHIEVEMENTS:
		var id := str(a["id"])
		if not TITLED.has(id):
			continue
		if Meta.achievements.has(id):
			best = Locale.t("achievement.%s.reward" % id, {}, "")
	if best == "":
		return ""
	return Locale.t("achievement.reward_title", {"title": best}, best)


func _build_category_bar() -> void:
	var bar := HFlowContainer.new()
	# 与卡牌库/排行榜筛选同款：左对齐、无框 chip、选中底 + 底金条
	bar.alignment = FlowContainer.ALIGNMENT_BEGIN
	bar.add_theme_constant_override("h_separation", 8)
	bar.add_theme_constant_override("v_separation", 6)
	_body.add_child(bar)
	for cat in CATEGORIES:
		var btn := UI.filter_chip(Locale.t("achievement.categories.%s" % cat, {}, cat), cat == _cat)
		btn.custom_minimum_size = Vector2(44, UI.touch_min_h(36))
		var key := str(cat)
		btn.pressed.connect(func() -> void:
			_cat = key
			_refresh())
		bar.add_child(btn)


func _matches_category(id: String) -> bool:
	if _cat == "all":
		return true
	for needle in CAT_MATCH.get(_cat, []):
		if id.find(needle) >= 0:
			return true
	return false


func _build_list() -> void:
	# 整张成就清单坐在同一块深墨底板上，行间用内缩细线分隔。
	# 之前每行是半透明色块、行与行之间留空，亮的战场原画从缝里漏出来，
	# 一屏七八条就像被几条亮横线割开（训练页同病，已一并改掉）。
	var plate := UI.list_plate()
	# 与上方筛选 chip 条同一条左边线：SHRINK_CENTER + 1080 会把板子居中，
	# 结果 chip 从 207 起、清单从 260 起，差一条肉眼可见的错位。
	plate.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := UI.vbox(0)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	plate.add_child(box)
	_body.add_child(plate)
	var shown := 0
	for a in MetaDefs.ACHIEVEMENTS:
		var id := str(a["id"])
		if not _matches_category(id):
			continue
		if shown > 0:
			box.add_child(UI.list_divider())
		shown += 1
		box.add_child(_row(a, Meta.achievements.has(id)))
	if shown == 0:
		_body.add_child(UI.label(Locale.t("achievement.filter_all", {}, "-"),
				UI.FS_SMALL, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))


func _row(a: Dictionary, unlocked: bool) -> Control:
	var id := str(a["id"])
	# 每一条是一块压铸铜边的暗玉牌：文字不再直接压在战场原画上（原画一亮就看不清），
	# 但也不做成粗黑条——半透明玉牌 + 一道铜边 + 已解锁时的左侧金脊。
	var card := PanelContainer.new()
	# 不再描一整圈 1px 铜边：长条 + 通栏边框在手机上就是「上下两条横线」，
	# 列表一屏七八条会把人眼睛割碎。改成只留底色 + 左侧一道脊线，
	# 解锁的脊线亮金、未解锁的脊线压到 0.18，层级靠亮度而不是框。
	# 行高收到 ~64：原来 9+9 的上下内边距 + 4px 行距 + 8px 进度条，一行要 100 逻辑高，
	# 一屏只放得下五条，中间还全是空——像「说明文字」而不是清单。
	var sb := UI.list_row_style(UI.GOLD, not unlocked, false, 18, 14, 5)
	sb.border_width_left = 3 if unlocked else 2
	card.add_theme_stylebox_override("panel", sb)
	var row := UI.hbox(14)
	card.add_child(row)
	# 左侧一枚徽章盘：纯文字长条在整屏里读起来像一段「说明文字」，
	# 给每行一个可视锚点，扫视时才知道「一行 = 一个成就」。
	var medal := Control.new()
	medal.custom_minimum_size = Vector2(42, 42)
	medal.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	medal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mdisc := Panel.new()
	mdisc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mdisc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mdisc.add_theme_stylebox_override("panel",
			UI.stylebox(Color(0.10, 0.082, 0.056, 0.95), 21,
					Color(UI.GOLD_DIM, 0.45 if unlocked else 0.22), 1, 0))
	medal.add_child(mdisc)
	var mg := UI.IconGlyph.new()
	mg.kind = "star"
	mg.glyph_px = 22
	mg.color = UI.GOLD if unlocked else Color(UI.GOLD_DIM, 0.55)
	mg.position = Vector2(10, 10)
	mg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	medal.add_child(mg)
	row.add_child(medal)
	var left := UI.vbox(2)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(UI.label(Locale.t("achievement.%s.name" % id, {}, id), UI.FS_BODY,
			UI.GOLD if unlocked else UI.TEXT))
	left.add_child(UI.label(Locale.t("achievement.%s.desc" % id, {}, ""), UI.FS_SMALL, UI.TEXT_DIM))

	var current := _progress_value(a)
	var target := maxi(1, int(a["target"]))
	var bar := ProgressBar.new()
	bar.min_value = 0
	bar.max_value = target
	bar.value = current
	bar.custom_minimum_size = Vector2(0, 6)
	bar.show_percentage = false
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_theme_stylebox_override("background",
			UI.stylebox(UI.PANEL_DEEP, 4, Color(0, 0, 0, 0), 0, 0))
	bar.add_theme_stylebox_override("fill",
			UI.stylebox(UI.GOLD if unlocked else UI.GOLD_DIM, 4, Color(0, 0, 0, 0), 0, 0))
	left.add_child(bar)
	row.add_child(left)

	var right := UI.vbox(0)
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	right.custom_minimum_size = Vector2(118, 0)
	right.add_child(UI.label("+%d %s" % [int(a["gold"]), Locale.t("common.gold", {}, "Gold")],
			UI.FS_SMALL, UI.GOLD))
	if unlocked:
		right.add_child(UI.label(Locale.t("achievement.unlocked", {}, "Unlocked"),
				UI.FS_TINY, UI.OK_GREEN))
	else:
		right.add_child(UI.label("%d / %d" % [current, target], UI.FS_TINY, UI.TEXT_DIM))
	row.add_child(right)
	return card


## 胜率类：样本不足 20 场时按 0 显示，避免假满条
## 「收藏家」按**实际拥有**的卡牌种类实时算：初始 20 张 + 商店购买 + 奖励。
## 周试用只是当周临时可用，不计入；也不能读 stats.cardsCollected 的缓存（买卡后不刷新）
func _progress_value(a: Dictionary) -> int:
	var stat := str(a["stat"])
	if stat == "cardsCollected":
		return Decks.owned_ids().size()
	var value := Meta.stat_value(stat)
	if stat == "winRate" and int(Meta.stats.get("totalMatches", 0)) < 20:
		return 0
	return value


# ── 统计页 ─────────────────────────────────────────────────

func _build_stats() -> void:
	var matches := int(Meta.stats.get("totalMatches", 0))
	var wins := int(Meta.stats.get("winCount", 0))
	var winrate := Meta.win_rate()

	_body.add_child(_stat_row(
			Locale.t("achievement.stats_battle", {}, "Battles"),
			Locale.t("achievement.stats_battle_format", {
				"matches": str(matches), "wins": str(wins), "winrate": str(winrate)},
				"%d / %d / %d%%" % [matches, wins, winrate])))
	_body.add_child(_stat_row(
			Locale.t("achievement.stats_damage", {}, "Damage"),
			Locale.t("achievement.stats_total_damage", {
				"value": str(Meta.stat_value("totalDamage"))}, "")))
	_body.add_child(_stat_row(
			Locale.t("achievement.stats_gold", {}, "Gold"),
			Locale.t("achievement.stats_total_gold", {
				"value": str(Meta.stat_value("totalGoldEarned"))}, "")))
	_body.add_child(_stat_row(
			Locale.t("achievement.stats_win_streak", {}, "Streak"),
			Locale.t("achievement.stats_max_streak", {
				"value": str(Meta.stat_value("maxWinStreak"))}, "")))
	_body.add_child(_stat_row(
			Locale.t("achievement.stats_collection", {}, "Collection"),
			Locale.t("achievement.stats_collection_count", {
				"value": str(Decks.owned_ids().size())}, "")))
	var hero_wins := int(Meta.stats.get("heroAnyWins", 0))
	if hero_wins > 0:
		_body.add_child(_stat_row(
				Locale.t("achievement.stats_hero", {}, "Hero"),
				Locale.t("achievement.stats_hero_wins", {"value": str(hero_wins)}, "")))

	if not Meta.history.is_empty():
		_body.add_child(UI.vspace(8))
		_body.add_child(UI.label(Locale.t("achievement.recent_matches", {}, "Recent Matches"),
				UI.FS_H3, UI.GOLD))
		var shown := 0
		# history 是「新在前」，取最近 10 条
		for rec in Meta.history:
			if shown >= 10:
				break
			shown += 1
			_body.add_child(_match_row(rec))


func _match_row(rec: Dictionary) -> Control:
	var won := bool(rec.get("won", false))
	var card := UI.bare(6)
	var row := UI.hbox(10)
	card.add_child(row)
	row.add_child(UI.label(Locale.t("achievement.match_win" if won else "achievement.match_lose", {},
			"Win" if won else "Loss"), UI.FS_SMALL, UI.OK_GREEN if won else UI.BLOOD))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	row.add_child(UI.label(Locale.t("achievement.match_duration", {
		"duration": str(int(rec.get("duration", 0)))}, "%ds" % int(rec.get("duration", 0))),
		UI.FS_TINY, UI.TEXT_DIM))
	return card


func _stat_row(label_text: String, value_text: String) -> Control:
	var card := UI.bare(6)
	var box := UI.vbox(2)
	card.add_child(box)
	box.add_child(UI.label(label_text, UI.FS_TINY, UI.TEXT_DIM))
	box.add_child(UI.label(value_text, UI.FS_BODY, UI.TEXT))
	return card