## 段位与战绩：ELO 1000 起，K 值 40/32/24，21 个段位阈值与 Flutter 版一致。
##
## 两段数据：
##   · 上半屏——本机权威数据（当前分段、距下一段差多少分、近 30 局）；
##   · 下半屏——正式后台的**全服排行榜**（`/api/leaderboard` + `/api/rank/{odID}`），
##     这是 Flutter 版 `BalanceService.fetchRankings` 指向的同一份数据。
##     后台不可达时整块降级成一行提示，不影响本机段位展示。
extends ScreenBase

const TIER_NAMES := ["Bronze", "Silver", "Gold", "Diamond", "Legend"]

## 周期榜单的两维切换（源端 leaderboard_screen 的 _buildPeriodSelector / _buildMetricToggle）
const PERIODS := [["day", "leaderboard.tab_day", "Daily"],
		["week", "leaderboard.tab_week", "Weekly"], ["month", "leaderboard.tab_month", "Monthly"]]
const METRICS := [["wins", "leaderboard.metric_wins", "Wins"],
		["gold", "leaderboard.metric_gold", "Gold"]]

var _online_box: VBoxContainer
var _refresh_btn: Button
var _loading := false
var _period := "week"
var _metric := "wins"
var _period_row: HBoxContainer
var _metric_row: HBoxContainer
var _view := "online"
var _online_page: VBoxContainer
var _recent_page: VBoxContainer
var _tab_online_btn: Button
var _tab_recent_btn: Button
var _tabs_row: HBoxContainer

func _switch_view(v: String) -> void:
	_view = v
	if _online_page != null:
		_online_page.visible = v == "online"
	if _recent_page != null:
		_recent_page.visible = v == "recent"
	if _tabs_row == null:
		return
	for c in _tabs_row.get_children():
		c.queue_free()
	_tab_online_btn = UI.filter_chip(Locale.t("leaderboard.online_title", {}, "Global Leaderboard"),
			_view == "online")
	_tab_online_btn.pressed.connect(func() -> void: _switch_view("online"))
	_tabs_row.add_child(_tab_online_btn)
	_tab_recent_btn = UI.filter_chip(Locale.t("leaderboard.hint", {}, "Recent"),
			_view == "recent")
	_tab_recent_btn.pressed.connect(func() -> void: _switch_view("recent"))
	_tabs_row.add_child(_tab_recent_btn)

func _build() -> void:
	content.add_child(topbar(Locale.t("leaderboard.title", {}, "Ranked"), "menu"))

	# 段位卡 + 两个榜单 + 底部提示在 720p 下合计超出视口，统一纵向滚动
	var page := ScrollContainer.new()
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	content.add_child(page)
	var body := UI.vbox(12)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(body)

	# 段位卡：统一主面板色 PANEL，不再用全站最亮的 PANEL_LIGHT + 亮描边
	var top := UI.bare(0)
	var box := UI.vbox(8)
	top.add_child(box)
	var rank := Meta.current_rank()
	var rank_id := str(rank["id"])
	var tier := _pretty_rank(rank_id)
	var title_row := UI.hbox(12)
	title_row.add_child(UI.title(tier, UI.FS_H2, UI.GOLD))
	var rating_lbl := UI.label("%s %d" % [Locale.t("leaderboard.rating", {}, "Rating"), Meta.rating],
			UI.FS_BODY, UI.TEXT)
	rating_lbl.size_flags_vertical = Control.SIZE_SHRINK_END
	title_row.add_child(rating_lbl)
	box.add_child(title_row)
	var delta := Meta.rank_next_delta()
	if delta < 0:
		box.add_child(UI.label(Locale.t("leaderboard.max_rank", {}, "Highest rank reached"),
				UI.FS_SMALL, UI.OK_GREEN))
	else:
		var base := int(rank["min"])
		var span := maxi(1, delta)
		var bar := ProgressBar.new()
		bar.min_value = 0
		bar.max_value = span
		bar.value = mini(Meta.rating - base, span)
		bar.custom_minimum_size = Vector2(0, 4)
		bar.show_percentage = false
		# 不套样式就是引擎默认的 20px 灰条，跟整页比像一块水泥
		var bg := UI.stylebox(Color(0.80, 0.82, 0.86, 0.16), 2, Color(0, 0, 0, 0), 0, 0)
		bg.content_margin_top = 0
		bg.content_margin_bottom = 0
		var fill := UI.stylebox(Color(UI.GOLD, 0.85), 2, Color(0, 0, 0, 0), 0, 0)
		fill.content_margin_top = 0
		fill.content_margin_bottom = 0
		bar.add_theme_stylebox_override("background", bg)
		bar.add_theme_stylebox_override("fill", fill)
		box.add_child(bar)
	var stats := UI.hbox(10)
	for st in [
		[Locale.t("leaderboard.games", {}, "Games"), str(Meta.stats.get("totalMatches", 0))],
		[Locale.t("leaderboard.wins", {}, "Wins"), str(Meta.stats.get("winCount", 0))],
		[Locale.t("leaderboard.win_rate", {}, "Win rate"), "%d%%" % Meta.win_rate_percent()],
		[Locale.t("leaderboard.streak", {}, "Best streak"), str(Meta.best_streak)],
	]:
		var chip := UI.stat_chip(str(st[1]), str(st[0]))
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stats.add_child(chip)
	box.add_child(stats)
	body.add_child(top)

	# 视图切换：全服榜 / 最近战绩 二选一（胶囊筛选 chip），避免三块平级列表互挤
	_tabs_row = UI.hbox(8)
	_tab_online_btn = UI.filter_chip(Locale.t("leaderboard.online_title", {}, "Global Leaderboard"),
			_view == "online")
	_tab_online_btn.pressed.connect(func() -> void: _switch_view("online"))
	_tabs_row.add_child(_tab_online_btn)
	_tab_recent_btn = UI.filter_chip(Locale.t("leaderboard.hint", {}, "Recent"),
			_view == "recent")
	_tab_recent_btn.pressed.connect(func() -> void: _switch_view("recent"))
	_tabs_row.add_child(_tab_recent_btn)
	body.add_child(_tabs_row)

	_online_page = UI.vbox(10)
	body.add_child(_online_page)
	# ── 全服排行榜 ──
	var head := UI.hbox(12)
	var sec := UI.section(Locale.t("leaderboard.online_title", {}, "Global Leaderboard"))
	sec.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sec)
	_refresh_btn = UI.ghost_button(Locale.t("leaderboard.refresh", {}, "Refresh"), UI.FS_SMALL)
	_refresh_btn.custom_minimum_size = Vector2(96, UI.touch_min_h(38))
	_refresh_btn.pressed.connect(_load_online)
	head.add_child(_refresh_btn)
	_online_page.add_child(head)

	_period_row = UI.hbox(6)
	_online_page.add_child(_period_row)
	_metric_row = UI.hbox(6)
	_online_page.add_child(_metric_row)
	_sync_chips()

	var online_scroll := ScrollContainer.new()
	online_scroll.custom_minimum_size = Vector2(0, 260)
	online_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_online_page.add_child(online_scroll)
	_online_box = UI.vbox(4)
	_online_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	online_scroll.add_child(_online_box)

	_recent_page = UI.vbox(10)
	body.add_child(_recent_page)
	_recent_page.add_child(UI.section(Locale.t("leaderboard.hint", {}, "Recent")))
	var list := UI.vbox(6)
	_recent_page.add_child(list)

	if Meta.history.is_empty():
		list.add_child(UI.empty_state("battle",
				Locale.t("leaderboard.empty", {}, "No games yet"),
				Locale.t("leaderboard.empty_hint", {}, "Play a match to see your record here")))
	for h in Meta.history:
		list.add_child(_history_row(h))

	_switch_view(_view)
	_load_online()


func _load_online() -> void:
	if _loading:
		return
	_loading = true
	_refresh_btn.disabled = true
	_fill_message(Locale.t("common.loading", {}, "Loading..."), UI.TEXT_DIM)
	var data: Dictionary = await Api.rankings(_metric, _period)
	var board: Dictionary = data.get("board", {}) if data is Dictionary else {}
	var rows: Array = board.get("list", [])
	if rows.is_empty():
		_fill_message(Locale.t("leaderboard.offline", {}, "Offline — showing local record only"), UI.TEXT_DIM)
		_loading = false
		_refresh_btn.disabled = false
		return
	for child in _online_box.get_children():
		child.queue_free()
	var header := UI.hbox(12)
	header.add_child(_cell("#", 46, UI.TEXT_DIM))
	header.add_child(_cell(Locale.t("common.name", {}, "Name"), 0, UI.TEXT_DIM, true))
	header.add_child(_cell(_unit(), 110, UI.TEXT_DIM, false, HORIZONTAL_ALIGNMENT_RIGHT))
	_online_box.add_child(header)
	for row in rows:
		var r: Dictionary = row
		var is_me := bool(r.get("isMe", false))
		var color: Color = UI.GOLD if is_me else UI.TEXT
		var name := str(r.get("name", ""))
		if name.strip_edges() == "":
			name = Locale.t("matchmaking.opponent_unknown", {}, "Unknown")
		var line := UI.hbox(12)
		line.add_child(_cell("%d" % int(r.get("rank", 0)), 46, color))
		line.add_child(_cell(name, 0, color, true))
		line.add_child(_cell(str(int(r.get("score", 0))), 110, color, false, HORIZONTAL_ALIGNMENT_RIGHT))
		_online_box.add_child(line)
	# 我的名次：没上榜也要给一行（源端 leaderboard.not_in_list）
	var my_rank := int(board.get("myRank", 0)) if board.get("myRank", null) != null else 0
	if my_rank > 0:
		_online_box.add_child(UI.label("%s: #%d — %d %s" % [
				Locale.t("leaderboard.my_rank", {}, "My rank"), my_rank,
				int(board.get("myScore", 0)), _unit()], UI.FS_SMALL, UI.GOLD))
	else:
		_online_box.add_child(UI.label(Locale.t("leaderboard.not_in_list", {},
				"Not ranked yet — play a match to enter"), UI.FS_SMALL, UI.TEXT_DIM))
	_loading = false
	_refresh_btn.disabled = false


## 当前维度用的单位名（胜场 / 金币）
func _unit() -> String:
	return Locale.t("leaderboard.wins", {}, "Wins") if _metric == "wins" \
			else Locale.t("leaderboard.gold", {}, "Gold")


## 两排切换按钮：选中态高亮，点一下重新拉榜
func _sync_chips() -> void:
	for row in [_period_row, _metric_row]:
		if row == null:
			continue
		for child in row.get_children():
			child.queue_free()
	for p in PERIODS:
		var key := str(p[0])
		var label := Locale.t(str(p[1]), {}, str(p[2]))
		_period_row.add_child(_chip(label, key == _period, func() -> void:
			if key == _period:
				return
			_period = key
			_sync_chips()
			_load_online()))
	for m in METRICS:
		var mkey := str(m[0])
		var mlabel := Locale.t(str(m[1]), {}, str(m[2]))
		_metric_row.add_child(_chip(mlabel, mkey == _metric, func() -> void:
			if mkey == _metric:
				return
			_metric = mkey
			_sync_chips()
			_load_online()))


func _chip(text: String, selected: bool, action: Callable) -> Button:
	var b := UI.filter_chip(text, selected)
	b.custom_minimum_size = Vector2(88, UI.touch_min_h(36))
	b.pressed.connect(action)
	return b


func _fill_message(text: String, color: Color) -> void:
	if _online_box == null:
		return
	for child in _online_box.get_children():
		child.queue_free()
	_online_box.add_child(UI.label(text, UI.FS_SMALL, color))


func _cell(text: String, width: int, color: Color, expand: bool = false,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Control:
	var l := UI.label(text, UI.FS_SMALL, color, align)
	if expand:
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if width > 0:
		l.custom_minimum_size = Vector2(width, 0)
	return l


func _stat(name: String, value: String) -> Control:
	var box := UI.vbox(2)
	box.add_child(UI.label(name, UI.FS_TINY, UI.TEXT_DIM))
	box.add_child(UI.label(value, UI.FS_H3, UI.TEXT))
	return box


func _history_row(h: Dictionary) -> Control:
	var won := bool(h.get("won", false))
	var row := UI.hbox(12)
	row.add_child(UI.label("W" if won else "L", UI.FS_BODY, UI.OK_GREEN if won else UI.BLOOD))
	var hero_id := str(h.get("hero", ""))
	var hero := Database.hero(hero_id)
	row.add_child(UI.label(hero.name if hero != null else hero_id, UI.FS_SMALL, UI.TEXT))
	row.add_child(UI.label("%s +%d" % [Locale.t("leaderboard.elo_pt", {}, "ELO"),
			Meta.rating], UI.FS_TINY, UI.TEXT_DIM))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	var change := int(h.get("change", 0))
	row.add_child(UI.label("%+d" % change, UI.FS_SMALL, UI.OK_GREEN if change >= 0 else UI.BLOOD))
	return row


func _pretty_rank(rank_id: String) -> String:
	# bronze5 → Bronze V
	for i in TIER_NAMES.size():
		var prefix: String = String(TIER_NAMES[i]).to_lower()
		if rank_id.begins_with(prefix):
			var rest := rank_id.substr(prefix.length())
			if rest == "":
				return TIER_NAMES[i]
			var roman := ["", "I", "II", "III", "IV", "V"]
			var idx := int(rest)
			if idx >= 0 and idx < roman.size():
				return "%s %s" % [TIER_NAMES[i], roman[idx]]
	return rank_id.capitalize()