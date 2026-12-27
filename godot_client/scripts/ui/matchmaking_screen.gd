## 联机匹配：优先走 WebSocket 实时匹配（服务端配对后主动 push，零轮询延迟）。
##
## 策略：
##   · WebSocket 在线时服务端一配对成功就推送 match.found，两台真机先后点匹配秒级进入同一房间；
##   · HTTP 每 1.2 秒 check 一次作为兜底；真人窗口放宽到 8 秒（原 3 秒 + 跨境 TLS 往返常常两台真机根本配不上，
##     双双静默掉进 AI 局，误以为「联机实时性不够 / 匹配不到人」）；
##   · 8 秒仍无真人才退队并以 AI 开局，降级局不计入 PK 榜。
extends ScreenBase

const REAL_WINDOW := 8.0
const POLL_INTERVAL := 1.2

var _hero_id: String = ""
var _hero_name: String = ""
var _status_label: Label
var _hint_label: Label
var _spinner: Control
var _cancel_btn: Button
var _searching: bool = false
var _started_at: float = 0.0
var _matched: bool = false
var _cooldown_left: int = 0
var _cooldown_timer: Timer = null


func _build() -> void:
	var payload := Router.payload
	_hero_id = str(payload.get("hero", ""))
	var hero := Database.hero(_hero_id)
	if hero == null:
		var all := Database.all_heroes()
		hero = all[0] if not all.is_empty() else null
		_hero_id = hero.id if hero != null else ""
	_hero_name = hero.name if hero != null else ""

	content.add_child(topbar(Locale.t("matchmaking.title", {}, "Matchmaking"), "hero_select"))
	content.add_child(UI.vspace(24))

	var center := UI.vbox(18)
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(center)

	_spinner = _make_spinner()
	center.add_child(_spinner)

	_status_label = UI.label(Locale.t("matchmaking.connecting", {}, "Connecting..."),
			UI.FS_H2, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	center.add_child(_status_label)

	_hint_label = UI.label(Locale.t("matchmaking.current_hero", {"name": _hero_name},
			"Hero: %s" % _hero_name), UI.FS_BODY, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER)
	center.add_child(_hint_label)

	var chip := UI.panel(UI.PANEL_LIGHT, 8, UI.GOLD_DIM)
	var chip_label := UI.label(Locale.t("matchmaking.searching_hint", {},
			"Looking for an opponent..."), UI.FS_TINY, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	chip.add_child(chip_label)
	var wrap := UI.hbox(0)
	wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	wrap.add_child(chip)
	center.add_child(wrap)

	_cancel_btn = UI.button(Locale.t("matchmaking.cancel", {}, "Cancel"), UI.FS_BODY)
	_cancel_btn.custom_minimum_size = Vector2(200, 44)
	_cancel_btn.pressed.connect(_cancel)
	var bwrap := UI.hbox(0)
	bwrap.alignment = BoxContainer.ALIGNMENT_CENTER
	bwrap.add_child(_cancel_btn)
	center.add_child(bwrap)

	_start_matching_or_cooldown()
	if not Rt.match_found.is_connected(_on_ws_match_found):
		Rt.match_found.connect(_on_ws_match_found)
	Rt.ensure_connected()


func _on_ws_match_found(data: Dictionary) -> void:
	if _matched or not _searching or not is_inside_tree():
		return
	var opp: Dictionary = data.get("opponent", {}) if data.get("opponent") is Dictionary else {}
	var mid := str(data.get("matchId", data.get("roomId", "")))
	if mid == "" or str(opp.get("odID", "")) == "":
		return
	_on_matched({
		"matched": true,
		"roomId": mid,
		"opponent": opp,
		"is_host": bool(data.get("isHost", Api.player_id < str(opp.get("odID", "")))),
	})


## 源端 `_bootMatching`：进匹配页的第一件事是查「上一局中途退出」的冷却，
## 有冷却就只倒计时、不发任何请求，归零才自动开始匹配。
func _start_matching_or_cooldown() -> void:
	_cooldown_left = Meta.abandon_cooldown_left()
	if _cooldown_left <= 0:
		_start_matching()
		return
	_show_cooldown()


func _show_cooldown() -> void:
	_searching = false
	_spinner.visible = false
	_status_label.text = Locale.t("match.penalty_title", {}, "Exit penalty")
	# 源端惩罚页在秒数下面还有一行说明（match.penalty_note）
	_hint_label.text = "%s\n%s" % [
			Locale.t("match.penalty_content", {"seconds": str(_cooldown_left)},
					"Wait %s s before matching again" % _cooldown_left),
			Locale.t("match.penalty_note", {}, "Quitting again will extend the wait.")]
	_cancel_btn.text = Locale.t("common.back", {}, "Back")
	if _cooldown_timer == null:
		_cooldown_timer = Timer.new()
		_cooldown_timer.wait_time = 1.0
		_cooldown_timer.timeout.connect(_tick_cooldown)
		add_child(_cooldown_timer)
	_cooldown_timer.start()


func _tick_cooldown() -> void:
	_cooldown_left = maxi(0, _cooldown_left - 1)
	if _cooldown_left <= 0:
		if _cooldown_timer != null:
			_cooldown_timer.stop()
		_hint_label.text = Locale.t("match.penalty_ready", {}, "Ready to match")
		_spinner.visible = true
		_start_matching()
		return
	# 源端惩罚页在秒数下面还有一行说明（match.penalty_note）
	_hint_label.text = "%s\n%s" % [
			Locale.t("match.penalty_content", {"seconds": str(_cooldown_left)},
					"Wait %s s before matching again" % _cooldown_left),
			Locale.t("match.penalty_note", {}, "Quitting again will extend the wait.")]


func _make_spinner() -> Control:
	var ring := Panel.new()
	ring.custom_minimum_size = Vector2(64, 64)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.border_color = UI.GOLD
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(32)
	ring.add_theme_stylebox_override("panel", sb)
	var holder := CenterContainer.new()
	holder.custom_minimum_size = Vector2(0, 80)
	holder.add_child(ring)
	var tween := create_tween().set_loops()
	tween.tween_property(ring, "modulate:a", 0.35, 0.6)
	tween.tween_property(ring, "modulate:a", 1.0, 0.6)
	return holder


func _start_matching() -> void:
	if _searching:
		return
	_searching = true
	_matched = false
	_started_at = Time.get_ticks_msec() / 1000.0
	Analytics.track("match_start", {"mode": "pk"})
	_status_label.text = Locale.t("matchmaking.searching", {}, "Searching for opponent...")
	_cancel_btn.disabled = false

	# 登录 → 入队；任何一步失败都直接降级打 AI，而不是把玩家挡在错误页
	var ready: bool = await Api.ensure_account()
	if not ready:
		_fallback_ai("login")
		return
	var queued: bool = await Api.match_join(_hero_id, Meta.rating)
	if not _searching or _matched:
		return
	if not queued:
		_fallback_ai("queue")
		return
	# WS 实时入队：服务端匹配到对手立即 push match.found，HTTP 轮询只作兜底
	Rt.queue_join(_hero_id, Meta.rating)
	_poll_loop()


func _poll_loop() -> void:
	while _searching and not _matched:
		await get_tree().create_timer(POLL_INTERVAL).timeout
		if not _searching or _matched:
			return
		var elapsed := Time.get_ticks_msec() / 1000.0 - _started_at
		if elapsed >= REAL_WINDOW:
			_fallback_ai("no_opponent")
			return
		var res: Dictionary = await Api.match_check(_hero_id, Meta.rating)
		if not _searching:
			return
		if bool(res.get("matched", false)):
			_on_matched(res)


func _on_matched(res: Dictionary) -> void:
	_matched = true
	_searching = false
	var opponent: Dictionary = res.get("opponent", {})
	var opp_hero_id := str(opponent.get("odHeroId", ""))
	var opp_name := str(opponent.get("odName", ""))
	var opp_id := str(opponent.get("odID", ""))
	_status_label.text = Locale.t("matchmaking.matched", {}, "Match found!")
	_hint_label.text = Locale.t("matchmaking.opponent", {"name": opp_name if opp_name != "" else
			Locale.t("matchmaking.opponent_unknown", {}, "Unknown")}, "Opponent: %s" % opp_name)
	_spinner.visible = false
	_cancel_btn.disabled = true
	# 主客机不依赖服务端标记（`/api/match/check` 并不返回 isHost），
	# 改用双方都能独立算出的一致规则：odID 字典序小的一方当 host（恒为 p1）。
	# 两端拿到的 id 相同、比较结果相同，因此不会出现「都等对方发 seed」。
	var is_host := bool(res.get("is_host", Api.player_id < opp_id))
	if opp_hero_id == "":
		_fallback_ai("bad_opponent")
		return
	Analytics.track("match_found", {
		"wait_ms": int((Time.get_ticks_msec() / 1000.0 - _started_at) * 1000.0),
		"opp_hero_id": opp_hero_id,
	})
	await get_tree().create_timer(0.4).timeout
	if not _matched or not is_inside_tree():
		return
	Router.go("battle", {
		"hero": _hero_id,
		"enemy_hero": opp_hero_id,
		"online": true,
		"is_host": is_host,
		"match_id": str(res.get("roomId", "")),
		"opp_id": opp_id,
		"pk": true,
	})


## 真人窗口耗尽：退队并以 AI 开局，界面不显示「没匹配到」
##
## 三条对齐源端 `_fallbackToAi` 的细节：
##   · 难度按战绩分四档（≤5 简单 / ≤20 普通 / ≤50 困难 / 其余极难）；
##   · 对手英雄随机取一个，让开局看起来就是一场正常对局；
##   · 走单机引擎、不上报 ELO（所以不计 PK 榜），但仍 `pk_flow`，
##     中途退出照算逃跑冷却。
func _fallback_ai(reason: String) -> void:
	_searching = false
	_matched = false
	Rt.queue_leave()
	Api.match_leave()
	Analytics.track("match_fallback_ai", {
		"reason": reason,
		"wait_ms": int((Time.get_ticks_msec() / 1000.0 - _started_at) * 1000.0),
	})
	var enemy := _pick_fallback_hero()
	Router.go("battle", {
		"hero": _hero_id,
		"enemy_hero": enemy,
		"difficulty": _adaptive_difficulty(),
		"pk_flow": true,
	})

## 降级局的难度按战绩自适应（源端 online_game_screen._loadAdaptiveDifficulty）：
## 新手打简单才可能赢，老玩家打普通以上才有紧张感。
func _adaptive_difficulty() -> int:
	var wins := int(Meta.stats.get("winCount", 0))
	if wins <= 5:
		return AiController.Difficulty.EASY
	if wins <= 20:
		return AiController.Difficulty.NORMAL
	if wins <= 50:
		return AiController.Difficulty.HARD
	return AiController.Difficulty.ABYSS


## 源端从英雄库按时间取一个当「对手」，避免永远撞同一张脸
func _pick_fallback_hero() -> String:
	var pool: Array = []
	for h in Database.all_heroes():
		if h.id != _hero_id:
			pool.append(h.id)
	if pool.is_empty():
		return ""
	var idx := int(Time.get_unix_time_from_system()) % pool.size()
	return str(pool[idx])


func _cancel() -> void:
	_searching = false
	_matched = false
	Rt.queue_leave()
	Analytics.track("match_cancel", {
		"reason": "user_cancel",
		"wait_ms": int((Time.get_ticks_msec() / 1000.0 - _started_at) * 1000.0),
	})
	Api.match_leave()
	Router.go("hero_select")


func _exit_tree() -> void:
	if Rt.match_found.is_connected(_on_ws_match_found):
		Rt.match_found.disconnect(_on_ws_match_found)
	if _cooldown_timer != null:
		_cooldown_timer.stop()
	if _searching:
		Rt.queue_leave()
		Api.match_leave()
		_searching = false