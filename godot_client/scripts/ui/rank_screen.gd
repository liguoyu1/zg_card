## 段位与战绩：ELO 1000 起，K 值 40/32/24，21 个段位阈值与 Flutter 版一致。
##
## 两段数据：
##   · 上半屏——本机权威数据（当前分段、距下一段差多少分、近 30 局）；
##   · 下半屏——正式后台的**全服排行榜**（`/api/leaderboard` + `/api/rank/{odID}`），
##     这是 Flutter 版 `BalanceService.fetchRankings` 指向的同一份数据。
##     后台不可达时整块降级成一行提示，不影响本机段位展示。
extends ScreenBase

const TIER_NAMES := ["Bronze", "Silver", "Gold", "Diamond", "Legend"]

var _online_box: VBoxContainer
var _refresh_btn: Button
var _loading := false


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
		list.add_child(UI.label(Locale.t("leaderboard.empty", {}, "No games yet"), UI.FS_SMALL, UI.TEXT_DIM))
	for h in Meta.history:
		list.add_child(_history_row(h))

	_load_online()


func _load_online() -> void:
	if _loading:
		return
	_loading = true
	_refresh_btn.disabled = true
	_fill_message(Locale.t("common.loading", {}, "Loading..."), UI.TEXT_DIM)
	var rows: Array = await Api.leaderboard(20)
	if rows.is_empty():
		_fill_message(Locale.t("leaderboard.offline", {}, "Offline — showing local record only"), UI.TEXT_DIM)
		_loading = false
		_refresh_btn.disabled = false
		return
	var my_rank := await Api.my_rank()
	for child in _online_box.get_children():
		child.queue_free()
	var header := UI.hbox(12)
	header.add_child(_cell("#", 46, UI.TEXT_DIM))
	header.add_child(_cell(Locale.t("common.name", {}, "Name"), 0, UI.TEXT_DIM, true))
	header.add_child(_cell("ELO", 90, UI.TEXT_DIM))
	header.add_child(_cell(Locale.t("leaderboard.wins", {}, "Wins"), 70, UI.TEXT_DIM))
	_online_box.add_child(header)
	var idx := 0
	for row in rows:
		idx += 1
		var r: Dictionary = row
		var is_me := str(r.get("id", "")) == Api.player_id
		var line := UI.hbox(12)
		var name := str(r.get("name", ""))
		if name.strip_edges() == "":
			name = Locale.t("matchmaking.opponent_unknown", {}, "Unknown")
		var color: Color = UI.GOLD if is_me else UI.TEXT
		line.add_child(_cell("%d" % idx, 46, color))
		line.add_child(_cell(name, 0, color, true))
		line.add_child(_cell("%d" % int(r.get("elo", 0)), 90, color))
		line.add_child(_cell("%d" % int(r.get("wins", 0)), 70, color))
		if is_me:
			line.add_theme_constant_override("separation", 12)
		_online_box.add_child(line)
	if my_rank > 0:
		_online_box.add_child(UI.label("%s: #%d" % [
				Locale.t("leaderboard.global_rank", {}, "My Rank"), my_rank], UI.FS_SMALL, UI.GOLD))
	_loading = false
	_refresh_btn.disabled = false


func _fill_message(text: String, color: Color) -> void:
	if _online_box == null:
		return
	for child in _online_box.get_children():
		child.queue_free()
	_online_box.add_child(UI.label(text, UI.FS_SMALL, color))


func _cell(text: String, width: int, color: Color, expand: bool = false) -> Control:
	var l := UI.label(text, UI.FS_SMALL, color)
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