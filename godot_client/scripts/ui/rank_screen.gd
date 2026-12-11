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


func _build() -> void:
	content.add_child(topbar(Locale.t("leaderboard.title", {}, "Ranked"), "menu"))

	var top := UI.panel(UI.PANEL_LIGHT, 14, UI.GOLD_DIM)
	var box := UI.vbox(10)
	top.add_child(box)
	var rank := Meta.current_rank()
	var rank_id := str(rank["id"])
	var tier := _pretty_rank(rank_id)
	box.add_child(UI.title(tier, UI.FS_H2, UI.GOLD))
	box.add_child(UI.label("%s %d" % [Locale.t("leaderboard.rating", {}, "Rating"), Meta.rating],
			UI.FS_BODY, UI.TEXT))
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
		bar.custom_minimum_size = Vector2(0, 14)
		bar.show_percentage = false
		box.add_child(bar)
		box.add_child(UI.label("%d → %d" % [Meta.rating, Meta.rating + delta], UI.FS_TINY, UI.TEXT_DIM))

	var stats := UI.hbox(24)
	stats.add_child(_stat(Locale.t("leaderboard.games", {}, "Games"), str(Meta.stats.get("totalMatches", 0))))
	stats.add_child(_stat(Locale.t("leaderboard.wins", {}, "Wins"), str(Meta.stats.get("winCount", 0))))
	stats.add_child(_stat(Locale.t("leaderboard.win_rate", {}, "Win rate"), "%d%%" % Meta.win_rate()))
	stats.add_child(_stat(Locale.t("leaderboard.streak", {}, "Best streak"), str(Meta.best_streak)))
	box.add_child(stats)
	content.add_child(top)

	# ── 全服排行榜 ──
	var head := UI.hbox(12)
	var online_title := UI.title(Locale.t("leaderboard.online_title", {}, "Global Leaderboard"),
			UI.FS_H3, UI.TEXT)
	online_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(online_title)
	_refresh_btn = UI.button(Locale.t("leaderboard.refresh", {}, "Refresh"), UI.FS_TINY)
	_refresh_btn.custom_minimum_size = Vector2(96, 32)
	_refresh_btn.pressed.connect(_load_online)
	head.add_child(_refresh_btn)
	content.add_child(head)

	_period_row = UI.hbox(6)
	content.add_child(_period_row)
	_metric_row = UI.hbox(6)
	content.add_child(_metric_row)
	_sync_chips()

	var online_scroll := ScrollContainer.new()
	online_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	online_scroll.custom_minimum_size = Vector2(0, 210)
	content.add_child(online_scroll)
	_online_box = UI.vbox(4)
	_online_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	online_scroll.add_child(_online_box)

	content.add_child(UI.title(Locale.t("leaderboard.hint", {}, "Recent"), UI.FS_H3, UI.TEXT))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(scroll)
	var list := UI.vbox(6)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	if Meta.history.is_empty():
		list.add_child(UI.empty_state("battle",
				Locale.t("leaderboard.empty", {}, "No games yet"),
				Locale.t("leaderboard.empty_hint", {}, "Play a match to see your record here")))
	for h in Meta.history:
		list.add_child(_history_row(h))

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
	var b := UI.button(text, UI.FS_SMALL)
	b.custom_minimum_size = Vector2(0, 36)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.toggle_mode = true
	b.button_pressed = selected
	if selected:
		b.add_theme_stylebox_override("normal", UI.stylebox(Color(UI.GOLD, 0.25), 8, UI.GOLD, 1, 10))
		b.add_theme_color_override("font_color", UI.GOLD)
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